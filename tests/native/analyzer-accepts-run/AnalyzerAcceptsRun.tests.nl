namespace NSharpLang.AnalyzerAcceptsRun.Tests

import System
import System.Diagnostics
import System.IO

// PROGRAMS THE ANALYZER USED TO ACCEPT AND THE RUNTIME THEN REFUSED OR MISREAD (GitHub #302, #305,
// #400, #441), run end to end through the built CLI. A program `nlc check` accepts must build and
// print the right thing; one it refuses must be refused by `nlc run` too, with the analyzer's code
// rather than a load-time exception. Each program is written to a fresh temp directory and run as an
// executable, which no library test project can be.

class AarRun {
    ExitCode: int
    Output: string

    constructor(exitCode: int, output: string) {
        ExitCode = exitCode
        Output = output
    }
}

func AarRepositoryRoot(): string {
    current: string? = AppContext.BaseDirectory
    while current != null {
        directory := current ?? ""
        if File.Exists(Path.Combine(directory, "NSharpLang.sln")) && Directory.Exists(Path.Combine(directory, "src")) && Directory.Exists(Path.Combine(directory, "tests")) {
            return directory
        }

        parent := Path.GetDirectoryName(directory)
        if parent == null || parent == "" || parent == directory {
            current = null
        } else {
            current = parent
        }
    }

    throw new InvalidOperationException("Could not locate the repository root above this test tree.")
}

func AarCliDll(): string {
    cliDll := Path.Combine(Path.Combine(Path.Combine(Path.Combine(Path.Combine(AarRepositoryRoot(), "src"), "NSharpLang.Cli"), "bin"), "Debug"), "net10.0")
    cliDll = Path.Combine(cliDll, "Cli.dll")
    if !File.Exists(cliDll) {
        throw new InvalidOperationException("The built N# CLI was not found beside the repository root.")
    }

    return cliDll
}

// `nlc <command> <Program.nl | .> [-- arguments]` over `source`, with stdout and stderr together.
func AarRun(command: string, source: string, programArguments: string[]): AarRun {
    directory := Path.Combine(Path.GetTempPath(), "nsharp-analyzer-accepts-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(directory)
    try {
        File.WriteAllText(Path.Combine(directory, "Program.nl"), source)
        // `check` reads the directory as a project; `run` and `build` take the file.
        target := "Program.nl"
        if command == "check" {
            target = "."
        }

        startInfo := new ProcessStartInfo { FileName: "dotnet" }
        startInfo.ArgumentList.Add(AarCliDll())
        startInfo.ArgumentList.Add(command)
        startInfo.ArgumentList.Add(target)
        if programArguments.Length > 0 {
            startInfo.ArgumentList.Add("--")
            for argument in programArguments {
                startInfo.ArgumentList.Add(argument)
            }
        }
        startInfo.WorkingDirectory = directory
        startInfo.RedirectStandardOutput = true
        startInfo.RedirectStandardError = true
        startInfo.UseShellExecute = false
        startInfo.EnvironmentVariables["NLC_NO_DAEMON"] = "1"
        process := new Process { StartInfo: startInfo }
        process.Start()
        try {
            stdout := process.StandardOutput.ReadToEndAsync()
            stderr := process.StandardError.ReadToEndAsync()
            if !process.WaitForExit(60000) {
                process.Kill(true)
                process.WaitForExit()
                throw new TimeoutException("Timed out running nlc " + command)
            }

            return new AarRun(process.ExitCode, stdout.GetAwaiter().GetResult() + stderr.GetAwaiter().GetResult())
        } finally {
            process.Dispose()
        }
    } finally {
        Directory.Delete(directory, true)
    }
}

// A few unrelated declarations, so a one-function program never meets the parser's node-table cap.
func AarPadding(): string {
    return "\nenum PadKind { A, B }\n\nclass PadBox {\n    Value: int\n}\n\nfunc padHelper(): int {\n    return 1\n}\n"
}

func AarRefused(source: string, code: string): bool {
    checkRun := AarRun("check", source, new string[](0))
    ran := AarRun("run", source, new string[](0))
    return checkRun.ExitCode != 0 && checkRun.Output.Contains(code) && ran.ExitCode != 0 && ran.Output.Contains(code) && !ran.Output.Contains("TypeLoadException") && !ran.Output.Contains("NL103")
}

test "an async main forwards its arguments and its int exit code (#441)" {
    source := "import System.Threading.Tasks\n\nasync func main(args: string[]): Task<int> {\n    await Task.Delay(1)\n    print \"n=\" + args.Length.ToString() + \" first=\" + args[0] + \" second=\" + args[1]\n    return args.Length + 1\n}\n" + AarPadding()
    run := AarRun("run", source, ["one", "two words", "three"])
    assert run.Output.Contains("n=3 first=one second=two words"), run.Output
    assert run.ExitCode == 4, run.Output
}

test "string[] spelled `string[]?`, `string?[]` or through an alias is an entry point (#441)" {
    nullableArray := AarRun("run", "func main(args: string[]?) {\n    print \"count \" + (args?.Length ?? -1).ToString()\n}\n" + AarPadding(), ["a", "b"])
    assert nullableArray.ExitCode == 0, nullableArray.Output
    assert nullableArray.Output.Contains("count 2"), nullableArray.Output

    nullableElements := AarRun("run", "func main(args: string?[]) {\n    print \"count \" + args.Length.ToString()\n}\n" + AarPadding(), ["a", "b", "c"])
    assert nullableElements.ExitCode == 0, nullableElements.Output
    assert nullableElements.Output.Contains("count 3"), nullableElements.Output

    aliased := AarRun("run", "type Args = string[]\n\nfunc main(args: Args) {\n    print \"count \" + args.Length.ToString()\n}\n" + AarPadding(), ["x"])
    assert aliased.ExitCode == 0, aliased.Output
    assert aliased.Output.Contains("count 1"), aliased.Output
}

test "the selected entry point accepts an exit-code alias and validates uppercase Main (#441)" {
    result := AarRun("run", "type ExitCode = int\n\nfunc main(args: string[]): ExitCode { return args.Length }\n" + AarPadding(), ["a", "b"])
    assert result.ExitCode == 2, result.Output
    assert AarRefused("func Main(x: int) { print x }\n" + AarPadding(), "NL416")
}

test "an async main whose task carries a non-int result is NL416 in check and run (#441)" {
    source := "import System.Threading.Tasks\n\nasync func main(): Task<string> {\n    await Task.Delay(1)\n    return \"x\"\n}\n" + AarPadding()
    assert AarRefused(source, "NL416")
}

test "a member that hides an abstract one without `override` is NL324, not a load failure (#302)" {
    source := "abstract class Animal {\n    abstract func Speak(): string\n}\n\nclass Dog: Animal {\n    func Speak(): string => \"woof\"\n}\n\nfunc main() {\n    a: Animal = new Dog()\n    print a.Speak()\n}\n" + AarPadding()
    assert AarRefused(source, "NL324")

    property := "abstract class Shape {\n    abstract Name: string\n}\n\nclass Sq: Shape {\n    Name: string => \"sq\"\n}\n\nfunc main() {\n    s: Shape = new Sq()\n    print s.Name\n}\n" + AarPadding()
    assert AarRefused(property, "NL324")

    intermediate := "abstract class A { abstract func Get(): string }\nabstract class B: A { virtual func Get(): string => \"B\" }\nclass C: B { override func Get(): string => \"C\" }\nfunc main() { print new C().Get() }\n" + AarPadding()
    assert AarRefused(intermediate, "NL324")

    fixedSource := "abstract class Animal {\n    abstract func Speak(): string\n}\n\nclass Dog: Animal {\n    override func Speak(): string => \"woof\"\n}\n\nfunc main() {\n    a: Animal = new Dog()\n    print a.Speak()\n}\n" + AarPadding()
    fixedRun := AarRun("run", fixedSource, new string[](0))
    assert fixedRun.ExitCode == 0, fixedRun.Output
    assert fixedRun.Output.Contains("woof"), fixedRun.Output
}

test "an override whose type differs from the slot's is a type mismatch, not a silent new member (#400)" {
    property := "class A {\n    virtual Name: string => \"A\"\n}\n\nclass B: A {\n    override Name: int => 3\n}\n\nfunc main() {\n    a: A = new B()\n    print a.Name\n}\n" + AarPadding()
    assert AarRefused(property, "NL202")

    exceptionMessage := "import System\n\nclass E: Exception {\n    override Message: int => 42\n}\n\nfunc main() {\n    e: Exception = new E()\n    print e.Message\n}\n" + AarPadding()
    assert AarRefused(exceptionMessage, "NL202")

    autoProperty := "class A {\n    virtual Name: string\n}\n\nclass B: A {\n    override Name: int\n}\n\nfunc main() {\n    a: A = new B()\n    print a.Name\n}\n" + AarPadding()
    assert AarRefused(autoProperty, "NL202")

    method := "class A {\n    virtual func Name(): string => \"A\"\n}\n\nclass B: A {\n    override func Name(): int => 3\n}\n\nfunc main() {\n    a: A = new B()\n    print a.Name()\n}\n" + AarPadding()
    assert AarRefused(method, "NL202")

    closedGeneric := "class A<T> { virtual Name: T => default }\nclass B: A<string> { override Name: int => 3 }\nfunc main() { print new B().Name }\n" + AarPadding()
    assert AarRefused(closedGeneric, "NL202")

    widened := "class A {\n    virtual Name: string? => \"A\"\n}\n\nclass B: A {\n    override Name: string => \"B\"\n}\n\nfunc main() {\n    a: A = new B()\n    print a.Name ?? \"none\"\n}\n" + AarPadding()
    widenedRun := AarRun("run", widened, new string[](0))
    assert widenedRun.ExitCode == 0, widenedRun.Output
    assert widenedRun.Output.Contains("B"), widenedRun.Output
}

test "a nullable scrutinee's present half is checked like the inner type (#305)" {
    tuple := "func f(p: (int, int)?): int {\n    return match p { null => 0, (1, _) => 1 }\n}\n\nfunc main() {\n    print f(null).ToString()\n}\n" + AarPadding()
    assert AarRefused(tuple, "NL501")

    // (A `match` over a nullable scrutinee does not emit yet, whatever its arms, so only the refusals
    // are run here; the accepted shapes are pinned in the analyzer estate.)
    missingFalse := "func f(b: bool?): string {\n    return match b { null => \"none\", true => \"yes\" }\n}\n\nfunc main() {\n    print f(false)\n}\n" + AarPadding()
    assert AarRefused(missingFalse, "NL501")

    gap := "func f(n: int?): string {\n    return match n { null => \"none\", 0 => \"zero\" }\n}\n\nfunc main() {\n    print f(1)\n}\n" + AarPadding()
    assert AarRefused(gap, "NL501")
}
