namespace NSharpLang.CliCommandContracts.Tests

import System
import System.IO


// Run the installed boundary in a separate process so both streams and the real process status
// are observed. The fixture references the built product assemblies; no fault-injection switch
// or synthetic exception lives in production code.
func InternalBoundaryProbe(source: string): CliRun {
    return InternalBoundaryProbeWith(source, new string[](0), new string[](0), new string[](0))
}

// A probe that also compiles a project in-process needs the compiler's third-party dependencies
// (`project.yml` parsing, the MSBuild reference resolver) beside it.
// The probe runs with the daemon off, in its own environment block: `NLC_NO_DAEMON` and any switch
// the row names are set for the child, never in this test process.
func InternalCompilingBoundaryProbe(source: string, names: string[], values: string[]): CliRun {
    return InternalBoundaryProbeWith(source, ["YamlDotNet.dll", "Microsoft.Build.Framework.dll", "Microsoft.Build.Utilities.Core.dll", "Microsoft.NET.StringTools.dll", "System.Reflection.MetadataLoadContext.dll"], names, values)
}

func InternalBoundaryProbeWith(source: string, extraDependencies: string[], names: string[], values: string[]): CliRun {
    directory := NewTempDirectory("nlc-internal-boundary")
    result := new CliRun(99, "", "")
    try {
        cliDirectory := Path.GetDirectoryName(CliDll()) ?? ""
        // The CLI's whole dependency closure, because this probe hosts `Cli.dll` OUTSIDE its own
        // output directory: the JIT resolves every type `Program.Execute` names as it compiles that
        // method, and `NSharpLang.TestHost.dll` is one of them — it owns `nlc test`, `nlc watch` and
        // the dispatch pipeline. The compiler is several assemblies now: Driver on top, Tooling
        // beneath it, then CodeIntel, then Emit, then Plan, then Core, then Syntax, then Model.
        project := "name: InternalBoundaryProbe\nbackend: il\noutputType: exe\ntargetFramework: net10.0\ndependencies:\n  - dll: " + CliDll() + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.Compiler.Model.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.Compiler.Syntax.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.Compiler.Core.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.Compiler.Plan.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.Compiler.Emit.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.Compiler.CodeIntel.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.Compiler.Tooling.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.Compiler.Driver.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "Compiler.dll") + "\n  - dll: " + Path.Combine(cliDirectory, "NSharpLang.TestHost.dll") + "\n"
        for extra in extraDependencies {
            project = project + "  - dll: " + Path.Combine(cliDirectory, extra) + "\n"
        }
        File.WriteAllText(Path.Combine(directory, "project.yml"), project)
        File.WriteAllText(Path.Combine(directory, "Program.nl"), source)
        build := Nlc("build --project \"" + directory + "\"")
        assert build.ExitCode == 0, build.Stdout + build.Stderr
        assembly := Path.Combine(directory, "bin/Debug/net10.0/InternalBoundaryProbe.dll")
        childNames := new string[](names.Length + 1)
        childValues := new string[](values.Length + 1)
        childNames[0] = "NLC_NO_DAEMON"
        childValues[0] = "1"
        for index := 0; index < names.Length; index++ {
            childNames[index + 1] = names[index]
            childValues[index + 1] = values[index]
        }
        result = RunProcessWithEnvironment("dotnet", "\"" + assembly + "\"", directory, childNames, childValues)
    } finally {
        Directory.Delete(directory, true)
    }

    return result
}

func InternalDocumentedOutput(): string {
    page := File.ReadAllText(Path.Combine(CliRepositoryRoot(), "website/docs/errors/NL924.md")).Replace("\r\n", "\n")
    fence := "```text title=\"NL924 boundary output\"\n"
    start := page.IndexOf(fence, StringComparison.Ordinal)
    assert start >= 0, "NL924 must retain its contracted output example."
    remaining := page.Substring(start + fence.Length)
    end := remaining.IndexOf("```", StringComparison.Ordinal)
    assert end >= 0, "NL924's output example must close its fence."
    return remaining.Substring(0, end)
}

test "NL924 process boundary renders synthetic invariant failure exactly as its documentation" {
    source := "import System\nimport NSharpLang.Cli\nfunc main(): int {\n    action: Func<int> = () => FailInvariant()\n    return InternalErrorBoundary.Execute(action)\n}\nfunc FailInvariant(): int {\n    throw new InvalidOperationException(\"AnalyzerScopeStack requires a non-empty scope stack before Peek.\")\n}\n"
    run := InternalBoundaryProbe(source)
    expected := "error NL924: Internal compiler error.\nThis is a bug in N#, not in your code.\nAnalyzerScopeStack requires a non-empty scope stack before Peek.\nException: System.InvalidOperationException\nReport this failure: https://schneidenbach.github.io/nsharplang/docs/errors/NL924" + Environment.NewLine
    assert run.ExitCode == 2
    assert run.Stdout == "", run.Stdout
    assert run.Stderr == expected, run.Stderr
    assert InternalDocumentedOutput() == expected.Replace("\r\n", "\n")
}

test "the real CLI Main routes an escaping exception through NL924" {
    // Reflection supplies null arguments that the operating system cannot supply. This exercises
    // the real private entry point without a production fault switch. Before the seam existed,
    // reflection rethrew TargetInvocationException and the child aborted with a stack trace.
    source := "import System\nimport System.Reflection\nfunc main(): int {\n    owner := Type.GetType(\"NSharpLang.Cli.Program, Cli\")\n    if owner == null { return 98 }\n    entry := owner.GetMethod(\"Main\", BindingFlags.NonPublic | BindingFlags.Static)\n    if entry == null { return 99 }\n    arguments := new object?[](1)\n    returned := entry.Invoke(null, arguments)\n    return Convert.ToInt32(returned)\n}\n"
    run := InternalBoundaryProbe(source)
    expected := "error NL924: Internal compiler error.\nThis is a bug in N#, not in your code.\nObject reference not set to an instance of an object.\nException: System.NullReferenceException\nReport this failure: https://schneidenbach.github.io/nsharplang/docs/errors/NL924" + Environment.NewLine
    assert run.ExitCode == 2
    assert run.Stdout == "", run.Stdout
    assert run.Stderr == expected, run.Stderr
}

test "NL924 leaves existing stdout bytes intact and emits no invented JSON envelope" {
    source := "import System\nimport NSharpLang.Cli\nfunc main(): int {\n    action: Func<int> = () => WriteThenFail()\n    return InternalErrorBoundary.Execute(action)\n}\nfunc WriteThenFail(): int {\n    Console.WriteLine(\"{\\\"schemaVersion\\\":1}\")\n    throw new InvalidOperationException(\"SyntheticCommand requires its output operation to complete.\")\n}\n"
    run := InternalBoundaryProbe(source)
    assert run.ExitCode == 2
    assert run.Stdout == "{\"schemaVersion\":1}" + Environment.NewLine, run.Stdout
    assert run.Stderr == "error NL924: Internal compiler error.\nThis is a bug in N#, not in your code.\nSyntheticCommand requires its output operation to complete.\nException: System.InvalidOperationException\nReport this failure: https://schneidenbach.github.io/nsharplang/docs/errors/NL924" + Environment.NewLine, run.Stderr
}

test "the process boundary preserves ordinary return codes and keeps stderr empty" {
    source := "import NSharpLang.Cli\nfunc main(): int {\n    action: Func<int> = () => 17\n    return InternalErrorBoundary.Execute(action)\n}\n"
    run := InternalBoundaryProbe(source)
    assert run.ExitCode == 17
    assert run.Stdout == "", run.Stdout
    assert run.Stderr == "", run.Stderr
}

test "nlc run preserves a user program's exit 2 without reporting NL924" {
    directory := NewTempDirectory("nlc-child-exit-two")
    try {
        File.WriteAllText(Path.Combine(directory, "project.yml"), "name: ChildExitTwo\noutputType: exe\ntargetFramework: net10.0\n")
        sourcePath := Path.Combine(directory, "Program.nl")
        File.WriteAllText(sourcePath, "func main(): int {\n    return 2\n}\n")
        run := Nlc("run \"" + sourcePath + "\"")
        assert run.ExitCode == 2
        assert run.Stderr == "", run.Stderr
        assert !run.Stdout.Contains("NL924"), run.Stdout
    } finally {
        Directory.Delete(directory, true)
    }
}

test "NSHARP_STACK_TRACE=1 adds the exception's full text after the NL924 boundary report" {
    source := "import System\nimport NSharpLang.Cli\nfunc main(): int {\n    action: Func<int> = () => FailInvariant()\n    return InternalErrorBoundary.Execute(action)\n}\nfunc FailInvariant(): int {\n    throw new InvalidOperationException(\"AnalyzerScopeStack requires a non-empty scope stack before Peek.\")\n}\n"
    run := InternalBoundaryProbeWith(source, new string[](0), ["NSHARP_STACK_TRACE"], ["1"])
    report := "error NL924: Internal compiler error.\nThis is a bug in N#, not in your code.\nAnalyzerScopeStack requires a non-empty scope stack before Peek.\nException: System.InvalidOperationException\nReport this failure: https://schneidenbach.github.io/nsharplang/docs/errors/NL924" + Environment.NewLine
    assert run.ExitCode == 2
    assert run.Stdout == "", run.Stdout
    assert run.Stderr.StartsWith(report + "System.InvalidOperationException: AnalyzerScopeStack requires a non-empty scope stack before Peek.", StringComparison.Ordinal), run.Stderr
    assert run.Stderr.Contains("at Program.FailInvariant()", StringComparison.Ordinal), run.Stderr
}

// A CANCELLATION INSIDE `nlc build` OR `nlc check` IS THE COMMAND'S ORDINARY FAILURE. The stage
// boundaries do not convert it, so it leaves the compiler; the command's catch-all reports it as
// "Build failed: ..." / "Check failed: ..." with status 1, as it reports any other non-compiler
// failure, and it never reaches the process boundary as an NL924. The probe arms the cancellation
// through the in-process test seam and runs the real pipeline inside the real process boundary.
func CancellationProbeSource(command: string): string {
    return FaultSeamProbeSource(command, true)
}

// The probe program: a real project whose `CancelSeamTarget` body throws at the emit fault boundary
// (a cancellation, or an ordinary exception the boundary reports as NL924), compiled by the real
// command inside the real process boundary.
func FaultSeamProbeSource(command: string, cancel: bool): string {
    armCancel := cancel ? "true" : "false"
    return "import System\nimport System.IO\nimport NSharpLang.Cli\nimport NSharpLang.Compiler.Columnar\nfunc main(): int {\n    root := Path.Combine(Path.GetTempPath(), \"nlc-cancel-target-\" + Guid.NewGuid().ToString(\"N\"))\n    Directory.CreateDirectory(root)\n    File.WriteAllText(Path.Combine(root, \"project.yml\"), \"name: CancelTarget\\nversion: 1.0.0\\nbackend: il\\noutputType: library\\ntargetFramework: net10.0\\n\")\n    File.WriteAllText(Path.Combine(root, \"Lib.nl\"), \"namespace CancelTarget\\n\\nfunc Unrelated(): int => 7\\n\\nfunc CancelSeamTarget(v: int): int {\\n    d := v * 2\\n    return d + 1\\n}\\n\")\n    CompilerFaultInjection.Arm(\"emit\", \"CancelSeamTarget\", " + armCancel + ")\n    try {\n        action: Func<int> = () => CliPipeline.Execute([" + command + ", \"--project\", root], \"probe\")\n        return InternalErrorBoundary.Execute(action)\n    } finally {\n        CompilerFaultInjection.Disarm(\"CancelSeamTarget\")\n        Directory.Delete(root, true)\n    }\n}\n"
}

test "a cancellation inside nlc build is the build's ordinary failure, not NL924" {
    run := InternalCompilingBoundaryProbe(CancellationProbeSource("\"build\""), new string[](0), new string[](0))
    output := run.Stdout + run.Stderr
    assert run.ExitCode == 1, output
    assert output.Contains("Build failed: injected cancellation at the emit fault boundary", StringComparison.Ordinal), output
    assert !output.Contains("NL924", StringComparison.Ordinal), output
    assert !output.Contains("Internal compiler error", StringComparison.Ordinal), output
}

test "a cancellation inside nlc check is the check's ordinary failure, not NL924" {
    run := InternalCompilingBoundaryProbe(CancellationProbeSource("\"check\", \"--json\""), new string[](0), new string[](0))
    output := run.Stdout + run.Stderr
    assert run.ExitCode == 1, output
    assert output.Contains("injected cancellation at the emit fault boundary", StringComparison.Ordinal), output
    assert !output.Contains("NL924", StringComparison.Ordinal), output
    assert !output.Contains("Internal compiler error", StringComparison.Ordinal), output
}

test "a cancellation that reaches the process boundary is reported as a cancellation with status 1" {
    source := "import System\nimport NSharpLang.Cli\nfunc main(): int {\n    action: Func<int> = () => Cancel()\n    return InternalErrorBoundary.Execute(action)\n}\nfunc Cancel(): int {\n    throw new OperationCanceledException(\"The package index request timed out.\")\n}\n"
    run := InternalBoundaryProbe(source)
    assert run.ExitCode == 1
    assert run.Stdout == "", run.Stdout
    assert run.Stderr == "error: The operation was canceled: The package index request timed out." + Environment.NewLine, run.Stderr
}

// THE SWITCH, END TO END. A stage NL924 from `nlc build` prints its stack only when the CHILD runs
// with NSHARP_STACK_TRACE=1; the variable is set in the child's environment block.
test "nlc build prints a stage NL924's stack trace only under NSHARP_STACK_TRACE=1" {
    plain := InternalCompilingBoundaryProbe(FaultSeamProbeSource("\"build\"", false), new string[](0), new string[](0))
    plainOutput := plain.Stdout + plain.Stderr
    assert plain.ExitCode == 1, plainOutput
    assert plainOutput.Contains("Internal compiler error in the emit stage while compiling 'CancelSeamTarget'", StringComparison.Ordinal), plainOutput
    assert !plainOutput.Contains("Stack trace:", StringComparison.Ordinal), plainOutput

    traced := InternalCompilingBoundaryProbe(FaultSeamProbeSource("\"build\"", false), ["NSHARP_STACK_TRACE"], ["1"])
    tracedOutput := traced.Stdout + traced.Stderr
    assert traced.ExitCode == 1, tracedOutput
    assert tracedOutput.Contains("Stack trace:\nSystem.InvalidOperationException: injected fault at the emit fault boundary", StringComparison.Ordinal), tracedOutput
    assert tracedOutput.Contains("ColumnarIlEmitter.EmitBody", StringComparison.Ordinal), tracedOutput
}
