namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.IO
import NSharpLang.Compiler.Columnar


// THE ENTRY POINT'S SIGNATURE, pinned at the analyzer's public entry point (GitHub #441). Every
// refused shape used to pass `nlc check` and `nlc build` and die at start-up with
// `MethodAccessException: Main method for type 'Program' has invalid signature`.
func EntryPointDiagnostics(outputType: string, source: string, expectValidSyntax: bool = true): List<CompilerError> {
    projectRoot := Path.Combine(Path.GetTempPath(), "nsharp-entry-point-" + Guid.NewGuid().ToString("N"))
    filePath := Path.Combine(projectRoot, "Program.nl")
    parsed := ColumnarParserRecovery.ParseFileAst(source, filePath)
    assert (parsed.Errors.Count == 0) == expectValidSyntax
    unit := parsed.CompilationUnit
    assert unit != null
    analyzer := new Analyzer()
    analyzer.LoadSystemAssemblies()
    config := ProjectFileParser.CreateDefault("EntryPointProbe")
    config.OutputType = outputType
    analyzer.ApplyLanguageSettings(config)
    Directory.CreateDirectory(projectRoot)
    found := new List<CompilerError>()
    try {
        result := analyzer.Analyze(unit, filePath, projectRoot, source)
        for error in result.Errors {
            if error.Code == ErrorCode.InvalidEntryPoint {
                found.Add(error)
            }
        }
    } finally {
        Directory.Delete(projectRoot, true)
    }

    return found
}

test "the four shapes the runtime accepts as `main` are silent" {
    assert EntryPointDiagnostics("exe", "func main() {\n}\n").Count == 0
    assert EntryPointDiagnostics("exe", "func main(): int {\n    return 0\n}\n").Count == 0
    assert EntryPointDiagnostics("exe", "func main(args: string[]) {\n    print args.Length\n}\n").Count == 0
    assert EntryPointDiagnostics("exe", "func main(args: string[]): int {\n    return args.Length\n}\n").Count == 0
}

test "a `main` with a non-`string[]` parameter is refused ON ITS NAME, naming the allowed shapes" {
    errors := EntryPointDiagnostics("exe", "func main(x: int) {\n    print x\n}\n")
    assert errors.Count == 1
    assert errors[0].Line == 1
    assert errors[0].Column == 6
    assert errors[0].Message.Contains("'main'")
    assert errors[0].Message.Contains("args: string[]")
    suggestion: string = errors[0].Suggestion ?? ""
    assert suggestion.Contains("func main()")
}

test "a generic `main`, a two-parameter `main` and a non-array parameter are each refused" {
    assert EntryPointDiagnostics("exe", "func main<T>() {\n}\n").Count == 1
    assert EntryPointDiagnostics("exe", "func main<T>() {\n}\n")[0].Message.Contains("generic")
    assert EntryPointDiagnostics("exe", "func main(args: string[], n: int) {\n    print args.Length + n\n}\n").Count == 1
    assert EntryPointDiagnostics("exe", "import System.Collections.Generic\n\nfunc main(args: List<string>) {\n    print args.Count\n}\n").Count == 1
}

test "a `main` that returns anything but nothing or `int` is refused, and an async one is not" {
    errors := EntryPointDiagnostics("exe", "func main(): string {\n    return \"x\"\n}\n")
    assert errors.Count == 1
    assert errors[0].Message.Contains("'string'")
    assert EntryPointDiagnostics("exe", "import System.Threading.Tasks\n\nasync func main(args: string[]) {\n    await Task.Delay(1)\n    print args.Length\n}\n").Count == 0
    assert EntryPointDiagnostics("exe", "import System.Threading.Tasks\n\nasync func main(x: int) {\n    await Task.Delay(x)\n}\n").Count == 1
}

test "a LIBRARY has no entry point, so its `main` may take any shape" {
    assert EntryPointDiagnostics("library", "func main(x: int): string {\n    return x.ToString()\n}\n").Count == 0
}

test "`string[]` spelled with nullable annotations or through an alias is the same entry point" {
    // C# accepts `string[]? args` and `string?[] args`; the annotations are not in the CLR signature.
    assert EntryPointDiagnostics("exe", "func main(args: string[]?) {\n    print \"ok\"\n}\n").Count == 0
    assert EntryPointDiagnostics("exe", "func main(args: string?[]) {\n    print args.Length\n}\n").Count == 0
    assert EntryPointDiagnostics("exe", "type Args = string[]\n\nfunc main(args: Args) {\n    print args.Length\n}\n").Count == 0
    assert EntryPointDiagnostics("exe", "type Count = int\n\nfunc main(args: Count) {\n    print args\n}\n").Count == 1
    assert EntryPointDiagnostics("exe", "func main(args: int?) {\n    print \"x\"\n}\n").Count == 1
}

test "an async `main` completes with nothing or an `int` exit code, as C#'s CS5001 requires" {
    assert EntryPointDiagnostics("exe", "import System.Threading.Tasks\n\nasync func main(): Task {\n    await Task.Delay(1)\n}\n").Count == 0
    assert EntryPointDiagnostics("exe", "import System.Threading.Tasks\n\nasync func main(args: string[]): Task<int> {\n    await Task.Delay(1)\n    return args.Length\n}\n").Count == 0
    errors := EntryPointDiagnostics("exe", "import System.Threading.Tasks\n\nasync func main(): Task<string> {\n    await Task.Delay(1)\n    return \"x\"\n}\n")
    assert errors.Count == 1
    assert errors[0].Line == 3
    assert errors[0].Column == 12
    assert errors[0].Message.Contains("not 'string'")
    assert EntryPointDiagnostics("library", "import System.Threading.Tasks\n\nasync func main(): Task<string> {\n    await Task.Delay(1)\n    return \"x\"\n}\n").Count == 0
}


test "entry-point validation defers to syntax errors on recovered signatures" {
    assert EntryPointDiagnostics("exe", "func main(: string) { }\n", false).Count == 0
    assert EntryPointDiagnostics("exe", "func main(name:) { }\n", false).Count == 0
    assert EntryPointDiagnostics("exe", "func main(name: string, ) { }\n", false).Count == 0
    assert EntryPointDiagnostics("exe", "func main<T,>() { }\n", false).Count == 0
}
