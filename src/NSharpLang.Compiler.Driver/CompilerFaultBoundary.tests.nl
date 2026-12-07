namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.IO
import NSharpLang.Cli.Commands
import NSharpLang.Compiler.CodeIntelligence
import NSharpLang.Compiler.Columnar


// AN EXCEPTION INSIDE A COMPILATION STAGE IS AN INTERNAL COMPILER ERROR (NL924), NOT A DECLINE.
//
// The parse, plan and emit boundaries used to reduce a caught exception to an NL103 decline carrying
// its `Message` alone ("the code generator failed on this member: Index was outside the bounds of the
// array."), blaming the code generator even for a parser fault and keeping no type and no stack. Each
// test arms a fault at one boundary through `CompilerFaultInjection`, keyed by a member name only its
// own program uses, compiles a real project, and pins the diagnostic: its code, its exact message
// (stage, member, position, exception type and message), its explanation and advice, and the stack
// the boundary kept. No test depends on a real compiler bug staying unfixed.
func FaultBoundaryProject(tag: string, source: string): string {
    root := Path.Combine(Path.GetTempPath(), "nsharp-fault-boundary-" + tag + "-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(root)
    File.WriteAllText(Path.Combine(root, "project.yml"), "name: FaultProbe\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
    File.WriteAllText(Path.Combine(root, "Probe.nl"), source)
    return root
}

// The armed member's declaration starts at line 9, column 1, after unrelated declarations, and its
// body's `{` at column `member.Length + 24`.
func FaultBoundarySource(member: string): string {
    return "namespace FaultProbe\n\nenum Shade {\n    Light,\n    Dark\n}\n\nfunc Unrelated(): int => 7\n" + "func " + member + "(value: int): int {\n    doubled := value * 2\n    return doubled + 1\n}\n\nclass Holder {\n    Count: int\n}\n"
}

func FaultBoundaryCompile(root: string, validateWithLegacyAnalysis: bool): MultiFileCompilationResult {
    config := ProjectFileParser.Parse(Path.Combine(root, "project.yml"))
    compiler := new MultiFileCompiler(root, config)
    compiler.AotMode = false
    return compiler.CompileToIlAssembly("FaultProbe", Path.Combine(root, "out", "FaultProbe.dll"), validateWithLegacyAnalysis, validateWithLegacyAnalysis)
}

test "a cached project reference failure keeps the referenced diagnostic and its stack" {
    member := "FaultDependency" + Guid.NewGuid().ToString("N")
    root := FaultBoundaryProject("reference", "func Answer(): int => 42\n")
    dependency := Path.Combine(root, "dependency")
    Directory.CreateDirectory(dependency)
    File.WriteAllText(Path.Combine(dependency, "Probe.nl"), FaultBoundarySource(member))
    File.WriteAllText(Path.Combine(dependency, "project.yml"), "name: Dependency\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
    projectPath := Path.Combine(root, "project.yml")
    File.AppendAllText(projectPath, "dependencies:\n  - project: dependency/project.yml\n")
    context := new NSharpLang.Cli.ResolutionContext(null) { CacheProjectFailures: true }
    options := new NSharpLang.Cli.ReferenceResolutionOptions() { WorkspaceContext: context }
    config := ProjectFileParser.Parse(projectPath)
    CompilerFaultInjection.Arm(CompilerFault.EmitStage, member, false)
    try {
        VerifyReferenceCompilerFault(root, config, options, member)
        CompilerFaultInjection.Disarm(member)
        VerifyReferenceCompilerFault(root, config, options, member)
    } finally {
        CompilerFaultInjection.Disarm(member)
        Directory.Delete(root, true)
    }
}

func VerifyReferenceCompilerFault(root: string, config: ProjectConfig, options: NSharpLang.Cli.ReferenceResolutionOptions, member: string): void {
    try {
        NSharpLang.Cli.CompilationReferenceResolver.AddResolvedDllReferences(root, config, options)
    } catch failure: InvalidOperationException {
        referenceFault := failure as NSharpLang.Cli.ProjectReferenceCompilerFault
        assert referenceFault != null, failure.Message
        diagnostics := (must referenceFault).Diagnostics(root)
        assert diagnostics.Count == 1
        assert diagnostics[0].Code == "NL924"
        fault := diagnostics[0].InternalError
        assert fault != null
        if fault != null {
            assert fault.MemberName == member
            assert fault.Trace.Contains("ColumnarIlEmitter.EmitBody", StringComparison.Ordinal), fault.Trace
        }
        return
    }
    throw new InvalidOperationException("Expected the project reference to report a compiler fault.")
}

func FaultBoundaryOnlyError(result: MultiFileCompilationResult): CompilerError {
    errors := CompilerErrorSeverityFilter.Filter(result.Errors, ErrorSeverity.Error)
    text := ""
    for error in result.Errors {
        text = text + error.DiagnosticId + " " + error.Message + "\n"
    }
    assert !result.Success, text
    assert errors.Count == 1, text
    return errors[0]
}

func FaultBoundaryRun(stage: string, member: string, validateWithLegacyAnalysis: bool): CompilerError {
    root := FaultBoundaryProject(stage, FaultBoundarySource(member))
    CompilerFaultInjection.Arm(stage, member, false)
    try {
        return FaultBoundaryOnlyError(FaultBoundaryCompile(root, validateWithLegacyAnalysis))
    } finally {
        CompilerFaultInjection.Disarm(member)
        Directory.Delete(root, true)
    }
}

// The plan and emit boundaries point at the BODY being compiled; the parse boundary, which has no
// body yet, at the declaration being parsed.
func FaultBoundaryColumn(stage: string, member: string): int {
    if stage == CompilerFault.ParseStage {
        return 1
    }
    return member.Length + 24
}

func AssertInternalCompilerError(error: CompilerError, stage: string, member: string, boundaryFrame: string) {
    column := FaultBoundaryColumn(stage, member)
    assert error.DiagnosticId == "NL924", error.DiagnosticId
    assert error.Message == "Internal compiler error in the " + stage + " stage while compiling '" + member + "' (Probe.nl:9:" + column.ToString() + "): System.InvalidOperationException: injected fault at the " + stage + " fault boundary", error.Message
    assert error.HumanExplanation == "This is a bug in N#, not in your code: the " + stage + " stage threw an exception it did not expect, so no assembly was produced.", error.HumanExplanation ?? ""
    assert error.Suggestion == "Report it at https://github.com/schneidenbach/nsharplang/issues/new with this output, the stack trace (set NSHARP_STACK_TRACE=1 to print it, or read it from `--json` output), `nlc --version`, and the smallest source that reproduces it.", error.Suggestion ?? ""
    assert !(error.Suggestion ?? "").Contains("Port the rejected source shape")
    assert Path.GetFileName(error.FileName ?? "") == "Probe.nl", error.FileName ?? ""
    assert error.Line == 9 && error.Column == column, error.Line.ToString() + ":" + error.Column.ToString()
    fault := error.InternalFault
    assert fault != null
    if fault != null {
        assert fault.Stage == stage, fault.Stage
        assert fault.MemberName == member, fault.MemberName
        assert fault.ExceptionType == "System.InvalidOperationException", fault.ExceptionType
        assert fault.ExceptionMessage == "injected fault at the " + stage + " fault boundary", fault.ExceptionMessage
        // The whole exception text, with the frame that threw.
        assert fault.Trace.StartsWith("System.InvalidOperationException: injected fault at the " + stage + " fault boundary", StringComparison.Ordinal), fault.Trace
        assert fault.Trace.Contains(boundaryFrame, StringComparison.Ordinal), fault.Trace
    }
}

test "an exception in the code generator is NL924 naming the emit stage, member, position, type and stack" {
    member := "FaultEmitTarget" + Guid.NewGuid().ToString("N")
    AssertInternalCompilerError(FaultBoundaryRun(CompilerFault.EmitStage, member, false), CompilerFault.EmitStage, member, "ColumnarIlEmitter.EmitBody")
}

test "an exception in a body planner is NL924 naming the plan stage, read from the exception's own stack" {
    member := "FaultPlanTarget" + Guid.NewGuid().ToString("N")
    AssertInternalCompilerError(FaultBoundaryRun(CompilerFault.PlanStage, member, false), CompilerFault.PlanStage, member, "ColumnarMethodBodyPlanner.TryPlanBody")
}

test "an exception in the columnar parse is NL924 naming the parse stage and the declaration being parsed" {
    member := "FaultParseTarget" + Guid.NewGuid().ToString("N")
    AssertInternalCompilerError(FaultBoundaryRun(CompilerFault.ParseStage, member, false), CompilerFault.ParseStage, member, "ColumnarProgramInputBuilder.TryBuildFile")
}

test "the analysed build path reports the same NL924 as the emit-only path" {
    member := "FaultAnalysedTarget" + Guid.NewGuid().ToString("N")
    AssertInternalCompilerError(FaultBoundaryRun(CompilerFault.EmitStage, member, true), CompilerFault.EmitStage, member, "ColumnarIlEmitter.EmitBody")
}

test "check reports the same NL924 through its in-memory emission validation" {
    member := "FaultCheckTarget" + Guid.NewGuid().ToString("N")
    root := FaultBoundaryProject("check", FaultBoundarySource(member))
    CompilerFaultInjection.Arm(CompilerFault.EmitStage, member, false)
    try {
        config := ProjectFileParser.Parse(Path.Combine(root, "project.yml"))
        compiler := new MultiFileCompiler(root, config)
        compiler.AotMode = false
        compiler.CompileForAnalysis()
        AssertInternalCompilerError(FaultBoundaryOnlyError(compiler.ValidateAnalyzedEmission("FaultProbe")), CompilerFault.EmitStage, member, "ColumnarIlEmitter.EmitBody")
    } finally {
        CompilerFaultInjection.Disarm(member)
        Directory.Delete(root, true)
    }
}

test "a cancellation inside a stage is not converted into a diagnostic" {
    member := "FaultCancelTarget" + Guid.NewGuid().ToString("N")
    root := FaultBoundaryProject("cancel", FaultBoundarySource(member))
    CompilerFaultInjection.Arm(CompilerFault.EmitStage, member, true)
    canceled := false
    try {
        FaultBoundaryCompile(root, false)
    } catch cancellation: OperationCanceledException {
        canceled = cancellation.Message == "injected cancellation at the emit fault boundary"
    } finally {
        CompilerFaultInjection.Disarm(member)
        Directory.Delete(root, true)
    }
    assert canceled
}

test "a cancellation inside the columnar parse is not converted into a diagnostic" {
    member := "FaultParseCancelTarget" + Guid.NewGuid().ToString("N")
    root := FaultBoundaryProject("parse-cancel", FaultBoundarySource(member))
    CompilerFaultInjection.Arm(CompilerFault.ParseStage, member, true)
    canceled := false
    try {
        FaultBoundaryCompile(root, false)
    } catch cancellation: OperationCanceledException {
        canceled = cancellation.Message == "injected cancellation at the parse fault boundary"
    } finally {
        CompilerFaultInjection.Disarm(member)
        Directory.Delete(root, true)
    }
    assert canceled
}

test "the JSON diagnostic of an internal compiler error carries its fault and whole stack trace" {
    member := "FaultJsonTarget" + Guid.NewGuid().ToString("N")
    error := FaultBoundaryRun(CompilerFault.EmitStage, member, false)
    diagnostic := CodeIntelligenceDiagnostics.FromCompilerError(error, Path.GetTempPath(), null)
    payload := OutputFormatterJsonKernels.BuildDiagnosticResult(diagnostic)
    assert (string)payload["code"] == "NL924"
    assert payload.ContainsKey("internalError")
    internalError := (Dictionary<string, object>)payload["internalError"]
    assert (string)internalError["stage"] == "emit"
    assert (string)internalError["member"] == member
    assert (string)internalError["exceptionType"] == "System.InvalidOperationException"
    assert (string)internalError["exceptionMessage"] == "injected fault at the emit fault boundary"
    stackTrace := (string)internalError["stackTrace"]
    assert stackTrace.Contains("ColumnarIlEmitter.EmitBody", StringComparison.Ordinal), stackTrace

    // Workspace checks use the project conversion, and diagnostic transforms can copy the result.
    sourceTexts := new Dictionary<string, string>()
    fileName := error.FileName ?? "Probe.nl"
    sourceTexts[Path.GetFullPath(fileName)] = FaultBoundarySource(member)
    projectDiagnostic := CodeIntelligenceDiagnostics.FromProjectError(error, Path.GetTempPath(), fileName, sourceTexts)
    projectDiagnostic = DiagnosticResultKernels.WithColumn(projectDiagnostic, projectDiagnostic.Column)
    projectPayload := OutputFormatterJsonKernels.BuildDiagnosticResult(projectDiagnostic)
    projectFault := (Dictionary<string, object>)projectPayload["internalError"]
    assert (string)projectFault["stackTrace"] == stackTrace
}

test "an ordinary diagnostic's JSON has no internalError member" {
    error := new CompilerError(ErrorCode.TypeMismatch, "mismatch", 1, 1, ErrorSeverity.Error)
    payload := OutputFormatterJsonKernels.BuildDiagnosticResult(CodeIntelligenceDiagnostics.FromCompilerError(error, Path.GetTempPath(), null))
    assert !payload.ContainsKey("internalError")
}

test "the decline log line of an internal compiler error carries its stage, type and stack" {
    fault := new CompilerFault("plan", "Owner.Member", "System.IndexOutOfRangeException", "Index was outside the bounds of the array.", "System.IndexOutOfRangeException: Index was outside the bounds of the array.\n   at Owner.Member()\n")
    reason := new ColumnarDeclineReason("internal-error.plan", "System.IndexOutOfRangeException: Index was outside the bounds of the array.", 10, 4, "Owner.Member", 0, true, fault)
    line := ColumnarDeclineReasonFacts.FormatTraceLine(reason, "Probe.nl", 3, 5)
    assert line == "decline site=internal-error.plan message=\"System.IndexOutOfRangeException: Index was outside the bounds of the array.\" span=10:4 member=\"Owner.Member\" location=Probe.nl:3:5 stage=plan exception=System.IndexOutOfRangeException\nSystem.IndexOutOfRangeException: Index was outside the bounds of the array.\n   at Owner.Member()", line
}

test "fatal and cancellation exceptions are the ones a fault boundary does not convert" {
    assert CompilerFault.IsNotConverted(new OperationCanceledException())
    assert CompilerFault.IsNotConverted(new System.Threading.Tasks.TaskCanceledException())
    assert CompilerFault.IsNotConverted(new OutOfMemoryException())
    assert CompilerFault.IsNotConverted(new System.Threading.ThreadInterruptedException())
    assert CompilerFault.IsNotConverted(new AccessViolationException())
    assert !CompilerFault.IsNotConverted(new IndexOutOfRangeException())
    assert !CompilerFault.IsNotConverted(new InvalidOperationException())
    assert !CompilerFault.IsNotConverted(new NullReferenceException())
}

// A COMMAND'S CATCH-ALL RETHROWS ONLY THE FATAL ONES. A cancellation (a package-index request that
// timed out, say) is that command's ordinary failure, never a compiler bug, so it is not fatal.
test "cancellation is not fatal: a command reports it as its own failure, not as an internal compiler error" {
    assert CompilerFault.IsCancellation(new OperationCanceledException())
    assert CompilerFault.IsCancellation(new System.Threading.Tasks.TaskCanceledException())
    assert !CompilerFault.IsCancellation(new InvalidOperationException())
    assert !CompilerFault.IsFatal(new OperationCanceledException())
    assert !CompilerFault.IsFatal(new System.Threading.Tasks.TaskCanceledException())
    assert CompilerFault.IsFatal(new OutOfMemoryException())
    assert CompilerFault.IsFatal(new System.Threading.ThreadInterruptedException())
    assert CompilerFault.IsFatal(new AccessViolationException())
    assert !CompilerFault.IsFatal(new IndexOutOfRangeException())
}

test "the stage of a fault is the planner's or the code generator's by the assembly that threw" {
    assert CompilerFault.StageOfAssembly("NSharpLang.Compiler.Plan") == "plan"
    assert CompilerFault.StageOfAssembly("NSharpLang.Compiler.Emit") == "emit"
    assert CompilerFault.StageOfAssembly("NSharpLang.Compiler.Model") == ""
    assert CompilerFault.StageOfAssembly("System.Private.CoreLib") == ""
    // An exception with no planner or emitter frame keeps the boundary's own stage.
    thrown: Exception? = null
    try {
        throw new InvalidOperationException("outside every stage")
    } catch caught: InvalidOperationException {
        thrown = caught
    }
    assert thrown != null
    if thrown != null {
        assert CompilerFault.StageFromStack(thrown, "emit") == "emit"
    }
}

// The renderers take the `NSHARP_STACK_TRACE` switch's value as an input (`Format` and
// `FormatSingleDiagnosticText` read the environment and pass it on), so these rows never write the
// process environment; the switch itself is driven end to end in a child process by
// tests/native/cli-command-contracts/InternalErrorBoundary.tests.nl.
test "an internal compiler error's stack is printed in both text renderings when asked for, and only then" {
    fault := new CompilerFault("emit", "Owner.Member", "System.IndexOutOfRangeException", "Index was outside the bounds of the array.", "System.IndexOutOfRangeException: Index was outside the bounds of the array.\n   at Owner.Member()\n")
    message := ColumnarEmissionDiagnostics.InternalCompilerErrorMessage(fault, "Probe.nl", 3, 5)
    assert message == "Internal compiler error in the emit stage while compiling 'Owner.Member' (Probe.nl:3:5): System.IndexOutOfRangeException: Index was outside the bounds of the array.", message
    error := ColumnarEmissionDiagnostics.InternalCompilerError(fault, message, "Probe.nl", 3, 5, 4)
    diagnostic := CodeIntelligenceDiagnostics.FromCompilerError(error, Path.GetTempPath(), null)
    stack := "Stack trace:\nSystem.IndexOutOfRangeException: Index was outside the bounds of the array.\n   at Owner.Member()"

    build := error.FormatText(false, false)
    check := OutputFormatterTextBuilders.FormatSingleDiagnosticText(diagnostic, false)
    assert build.Contains(message, StringComparison.Ordinal), build
    assert build.Contains("Read more: https://schneidenbach.github.io/nsharplang/docs/errors/NL924", StringComparison.Ordinal), build
    assert !build.Contains("Stack trace:", StringComparison.Ordinal), build
    assert !check.Contains("Stack trace:", StringComparison.Ordinal), check

    build = error.FormatText(false, true)
    check = OutputFormatterTextBuilders.FormatSingleDiagnosticText(diagnostic, true)
    assert build.Contains(stack, StringComparison.Ordinal), build
    assert check.Contains("Stack trace:", StringComparison.Ordinal) && check.Contains("   at Owner.Member()", StringComparison.Ordinal), check
}

test "a command's catch-all keeps its one-line message unless the stack is asked for" {
    thrown: Exception = new InvalidOperationException("placeholder")
    try {
        throw new InvalidOperationException("Invalid backend: 'jit'. Must be 'il'.")
    } catch caught: InvalidOperationException {
        thrown = caught
    }
    assert CompilerFault.CommandFailureText(thrown, false) == "Invalid backend: 'jit'. Must be 'il'."
    text := CompilerFault.CommandFailureText(thrown, true)
    assert text.StartsWith("Invalid backend: 'jit'. Must be 'il'.\nSystem.InvalidOperationException: Invalid backend: 'jit'. Must be 'il'.", StringComparison.Ordinal), text
    assert text.Contains(" at ", StringComparison.Ordinal), text
}

// AN EXCEPTION THAT OVERRIDES `ToString` STILL REPORTS ITS TYPE AND STACK. YamlDotNet's
// `YamlException` prints only its mark and message from `ToString`, so a report built on `ToString`
// carried no exception type and not one frame.
class FaultOpaqueException: Exception {
    constructor(message: string, inner: Exception?): base(message, inner) {
    }

    override func ToString(): string {
        return "(Line: 1, Col: 7) - " + Message
    }
}

func FaultThrowOpaque(): int {
    try {
        return FaultThrowInner()
    } catch inner: FormatException {
        throw new FaultOpaqueException("No node deserializer was able to deserialize the node.", inner)
    }
}

func FaultThrowInner(): int {
    throw new FormatException("unclosed flow sequence")
}

test "the exception report spells out the type, message and stack of an exception and its inner exceptions, whatever ToString says" {
    thrown: Exception = new InvalidOperationException("placeholder")
    try {
        FaultThrowOpaque()
    } catch caught: FaultOpaqueException {
        thrown = caught
    }
    raw := CompilerFault.ExceptionReport(thrown)
    report := raw.Replace("\r\n", "\n")
    assert report.StartsWith("NSharpLang.Compiler.FaultOpaqueException: No node deserializer was able to deserialize the node.\n", StringComparison.Ordinal), report
    assert report.Contains("   at ", StringComparison.Ordinal) && report.Contains("FaultThrowOpaque", StringComparison.Ordinal), report
    assert report.Contains(" ---> System.FormatException: unclosed flow sequence\n", StringComparison.Ordinal), report
    assert report.Contains("FaultThrowInner", StringComparison.Ordinal), report
    assert !report.Contains("(Line: 1, Col: 7)", StringComparison.Ordinal), report

    command := CompilerFault.CommandFailureText(thrown, true)
    assert command == thrown.Message + "\n" + raw, command
    fault := CompilerFault.FromException(CompilerFault.ParseStage, "Member", thrown)
    assert fault.ExceptionType == "NSharpLang.Compiler.FaultOpaqueException", fault.ExceptionType
    assert fault.Trace == raw, fault.Trace
}

// ── Bodies that never pass through `EmitBody` ──────────────────────────────────────────────────
//
// A generator (`func*`) and an async function or method are planned and emitted whole by
// `ColumnarIteratorRealization`, and inlined instance initializers by their own walk. Each of those
// entries is a fault boundary of its own, so a fault there names the member and the body's position
// exactly as `EmitBody`'s does, instead of reaching the emission thread after the member scope has
// been cleared and naming nothing.

// The 1-based line and column of the first `{` after `marker` in `source`: where the body starts.
func FaultBoundaryBodyPosition(source: string, marker: string): string {
    declaration := source.IndexOf(marker, StringComparison.Ordinal)
    assert declaration >= 0, marker
    brace := source.IndexOf('{', declaration)
    line := 1
    column := 1
    index := 0
    while index < brace {
        if source[index] == '\n' {
            line = line + 1
            column = 1
        } else {
            column = column + 1
        }
        index = index + 1
    }
    return line.ToString() + ":" + column.ToString()
}

func FaultBoundaryRunSource(tag: string, source: string, member: string, validateWithLegacyAnalysis: bool): CompilerError {
    root := FaultBoundaryProject(tag, source)
    CompilerFaultInjection.Arm(CompilerFault.EmitStage, member, false)
    try {
        return FaultBoundaryOnlyError(FaultBoundaryCompile(root, validateWithLegacyAnalysis))
    } finally {
        CompilerFaultInjection.Disarm(member)
        Directory.Delete(root, true)
    }
}

func AssertStateMachineFault(error: CompilerError, member: string, position: string) {
    assert error.DiagnosticId == "NL924", error.DiagnosticId + " " + error.Message
    assert error.Message == "Internal compiler error in the emit stage while compiling '" + member + "' (Probe.nl:" + position + "): System.InvalidOperationException: injected fault at the emit fault boundary", error.Message
    assert Path.GetFileName(error.FileName ?? "") == "Probe.nl", error.FileName ?? ""
    assert error.Line.ToString() + ":" + error.Column.ToString() == position, error.Line.ToString() + ":" + error.Column.ToString()
    fault := error.InternalFault
    assert fault != null
    if fault != null {
        assert fault.Stage == CompilerFault.EmitStage, fault.Stage
        assert fault.MemberName == member, fault.MemberName
        assert fault.Trace.Contains("ColumnarIlEmitter.ThrowInjectedStateMachineFault", StringComparison.Ordinal), fault.Trace
    }
}

test "an exception while realizing a generator is NL924 naming the generator and its body" {
    member := "FaultGenerator" + Guid.NewGuid().ToString("N")
    source := "namespace FaultProbe\n\nimport System.Collections.Generic\n\nfunc Unrelated(): int => 7\n\nfunc* " + member + "(): IEnumerable<int> {\n    for i := 0; i < 3; i++ {\n        yield i\n    }\n}\n\nclass Holder {\n    Count: int\n}\n"
    AssertStateMachineFault(FaultBoundaryRunSource("generator", source, member, true), member, FaultBoundaryBodyPosition(source, "func* " + member))
}

test "an exception while realizing a type's generator method is NL924 naming the method and its body" {
    member := "FaultMemberGenerator" + Guid.NewGuid().ToString("N")
    source := "namespace FaultProbe\n\nimport System.Collections.Generic\n\nfunc Unrelated(): int => 7\n\nclass Holder {\n    Count: int\n\n    func* " + member + "(): IEnumerable<int> {\n        yield Count\n        yield Count + 1\n    }\n}\n"
    AssertStateMachineFault(FaultBoundaryRunSource("member-generator", source, member, true), member, FaultBoundaryBodyPosition(source, "func* " + member))
}

test "an exception while realizing a top-level async function is NL924 naming the function and its body" {
    member := "FaultAsync" + Guid.NewGuid().ToString("N")
    source := "namespace FaultProbe\n\nimport System.Threading.Tasks\n\nfunc Unrelated(): int => 7\n\nasync func " + member + "(value: int): Task<int> {\n    await Task.Delay(1)\n    return value + 1\n}\n\nclass Holder {\n    Count: int\n}\n"
    AssertStateMachineFault(FaultBoundaryRunSource("async", source, member, true), member, FaultBoundaryBodyPosition(source, "async func " + member))
}

test "an exception while realizing an async method is NL924 naming the method and its body" {
    member := "FaultAsyncMember" + Guid.NewGuid().ToString("N")
    source := "namespace FaultProbe\n\nimport System.Threading.Tasks\n\nfunc Unrelated(): int => 7\n\nclass Holder {\n    Count: int\n\n    async func " + member + "(): Task<int> {\n        await Task.Delay(1)\n        return Count + 1\n    }\n}\n"
    AssertStateMachineFault(FaultBoundaryRunSource("async-member", source, member, true), member, FaultBoundaryBodyPosition(source, "async func " + member))
}

test "a cancellation while realizing a generator is not converted into a diagnostic" {
    member := "FaultGeneratorCancel" + Guid.NewGuid().ToString("N")
    source := "namespace FaultProbe\n\nimport System.Collections.Generic\n\nfunc Unrelated(): int => 7\n\nfunc* " + member + "(): IEnumerable<int> {\n    yield 1\n    yield 2\n}\n"
    root := FaultBoundaryProject("generator-cancel", source)
    CompilerFaultInjection.Arm(CompilerFault.EmitStage, member, true)
    canceled := false
    try {
        FaultBoundaryCompile(root, true)
    } catch cancellation: OperationCanceledException {
        canceled = cancellation.Message == "injected cancellation at the emit fault boundary"
    } finally {
        CompilerFaultInjection.Disarm(member)
        Directory.Delete(root, true)
    }
    assert canceled
}

func FaultBoundaryParseRun(tag: string, fileName: string, source: string, key: string, includeTests: bool): CompilerError {
    root := FaultBoundaryProject(tag, "namespace FaultProbe\n\nfunc Unrelated(): int => 7\n")
    File.WriteAllText(Path.Combine(root, fileName), source)
    CompilerFaultInjection.Arm(CompilerFault.ParseStage, key, false)
    try {
        config := ProjectFileParser.Parse(Path.Combine(root, "project.yml"))
        compiler := new MultiFileCompiler(root, config, null, includeTests)
        compiler.AotMode = false
        return FaultBoundaryOnlyError(compiler.CompileToIlAssembly("FaultProbe", Path.Combine(root, "out", "FaultProbe.dll"), false, false))
    } finally {
        CompilerFaultInjection.Disarm(key)
        Directory.Delete(root, true)
    }
}

// The parse stage names a member the way the emission stage's member scope does: a constructor by
// its type, a test block by `test <description>`, rather than by the keyword the declaration opens with.
test "a constructor's parse fault names its type" {
    owner := "FaultCtorOwner" + Guid.NewGuid().ToString("N")
    source := "namespace FaultProbe\n\nclass " + owner + " {\n    Count: int\n\n    constructor(count: int) {\n        Count = count\n    }\n}\n"
    error := FaultBoundaryParseRun("ctor-parse", "Owner.nl", source, owner, false)
    assert error.DiagnosticId == "NL924", error.DiagnosticId + " " + error.Message
    assert error.Message == "Internal compiler error in the parse stage while compiling '" + owner + "' (Owner.nl:6:5): System.InvalidOperationException: injected fault at the parse fault boundary", error.Message
}

test "a test block's parse fault names its description" {
    description := "fault description " + Guid.NewGuid().ToString("N")
    source := "namespace FaultProbe\n\ntest \"" + description + "\" {\n    total := 1 + 1\n    assert total == 2\n}\n"
    error := FaultBoundaryParseRun("test-parse", "Probe.tests.nl", source, description, true)
    assert error.DiagnosticId == "NL924", error.DiagnosticId + " " + error.Message
    assert error.Message == "Internal compiler error in the parse stage while compiling 'test " + description + "' (Probe.tests.nl:3:1): System.InvalidOperationException: injected fault at the parse fault boundary", error.Message
}

test "a test block's parse fault uses the decoded description" {
    key := "FaultQuoted" + Guid.NewGuid().ToString("N")
    source := "namespace FaultProbe\n\ntest \"" + key + " \\\"quoted\\\"\" {\n    assert true\n}\n"
    error := FaultBoundaryParseRun("quoted-test", "Probe.tests.nl", source, key + " \"quoted\"", true)
    assert error.DiagnosticId == "NL924", error.Message
    assert error.Message.Contains("'test " + key + " \"quoted\"' (Probe.tests.nl:3:1)", StringComparison.Ordinal), error.Message
}

// ── One member, one name, in every stage ───────────────────────────────────────────────────────
//
// A fault names the member the way the source does, whichever stage threw: a generator by the name
// after `func*`, a constructor by its type's source name (never the metadata name `App.Pair`2`), a
// property accessor by its property (never `get_Level`). Each shape is faulted at the parse seam and
// at the emit (and, where the body is planned, the plan) seam, keyed by that one name; a seam keyed
// by any other spelling would never fire and the compile would succeed.
func FaultBoundaryStageError(stage: string, tag: string, source: string, key: string): CompilerError {
    root := FaultBoundaryProject(tag, source)
    CompilerFaultInjection.Arm(stage, key, false)
    try {
        result := FaultBoundaryCompile(root, false)
        // A compile that succeeded means the seam keyed by this name never fired in this stage.
        assert !result.Success, "the " + stage + " seam keyed '" + key + "' never fired"
        return FaultBoundaryOnlyError(result)
    } finally {
        CompilerFaultInjection.Disarm(key)
        Directory.Delete(root, true)
    }
}

func AssertStagesNameMember(tag: string, source: string, member: string, stages: string[]) {
    for stage in stages {
        error := FaultBoundaryStageError(stage, tag + "-" + stage, source, member)
        assert error.DiagnosticId == "NL924", stage + ": " + error.DiagnosticId + " " + error.Message
        assert error.Message.StartsWith("Internal compiler error in the " + stage + " stage while compiling '" + member + "' (Probe.nl:", StringComparison.Ordinal), stage + ": " + error.Message
        fault := error.InternalFault
        assert fault != null
        if fault != null {
            assert fault.MemberName == member, stage + ": " + fault.MemberName
        }
    }
}

func FaultBoundaryNamingPreamble(): string {
    return "namespace FaultProbe\n\nimport System\nimport System.Collections.Generic\nimport System.Threading.Tasks\n\nenum Tint {\n    Red,\n    Blue\n}\n\nfunc Unrelated(): int => 7\n\n"
}

test "a generator is named by the name after func* in the parse and emit stages" {
    member := "FaultEach" + Guid.NewGuid().ToString("N")
    source := FaultBoundaryNamingPreamble() + "class FaultRing {\n    items: List<int> = new List<int>()\n\n    func* " + member + "(): IEnumerable<int> {\n        for item in items {\n            yield item\n        }\n    }\n}\n"
    AssertStagesNameMember("generator-name", source, member, [CompilerFault.ParseStage, CompilerFault.EmitStage])
    // The parse fault points at the declaration's `func` keyword.
    error := FaultBoundaryStageError(CompilerFault.ParseStage, "generator-position", source, member)
    declaration := source.IndexOf("func* " + member, StringComparison.Ordinal)
    line := source.Substring(0, declaration).Split('\n').Length
    column := declaration - source.LastIndexOf('\n', declaration)
    assert error.Line == line && error.Column == column, error.Line.ToString() + ":" + error.Column.ToString()
}

test "a top-level async generator is named by the name after func* in the parse and emit stages" {
    member := "FaultStream" + Guid.NewGuid().ToString("N")
    source := FaultBoundaryNamingPreamble() + "async func* " + member + "(): IAsyncEnumerable<int> {\n    await Task.Delay(1)\n    yield 1\n}\n"
    AssertStagesNameMember("async-generator-name", source, member, [CompilerFault.ParseStage, CompilerFault.EmitStage])
}

test "a generic type's constructor is named by the type's source name in every stage" {
    owner := "FaultPair" + Guid.NewGuid().ToString("N")
    source := FaultBoundaryNamingPreamble() + "class " + owner + "<A, B> {\n    left: A\n    right: B\n\n    constructor(l: A, r: B) {\n        left = l\n        right = r\n    }\n}\n"
    AssertStagesNameMember("generic-ctor-name", source, owner, [CompilerFault.ParseStage, CompilerFault.PlanStage, CompilerFault.EmitStage])
}

test "a constructor that runs field initializers is named by its type in every stage" {
    owner := "FaultInitBox" + Guid.NewGuid().ToString("N")
    source := FaultBoundaryNamingPreamble() + "class " + owner + " {\n    items: List<int> = new List<int>()\n    Count: int\n\n    constructor(count: int) {\n        Count = count\n    }\n}\n"
    AssertStagesNameMember("init-ctor-name", source, owner, [CompilerFault.ParseStage, CompilerFault.PlanStage, CompilerFault.EmitStage])
}

test "a property accessor is named by its property in every stage" {
    member := "FaultLevel" + Guid.NewGuid().ToString("N")
    source := FaultBoundaryNamingPreamble() + "class FaultGauge {\n    level: int\n\n    " + member + ": int {\n        get {\n            return level\n        }\n        set {\n            level = value\n        }\n    }\n}\n"
    AssertStagesNameMember("property-name", source, member, [CompilerFault.ParseStage, CompilerFault.PlanStage, CompilerFault.EmitStage])
}

test "a qualified method declaration fault names its source member and position" {
    typeName := "FaultContract" + Guid.NewGuid().ToString("N")
    member := typeName + ".Read"
    source := FaultBoundaryNamingPreamble() + "interface " + typeName + " {\n    func Read(): int\n}\n\nclass FaultOwner: " + typeName + " {\n    func " + member + "(): int => 5\n}\n"
    AssertStagesNameMember("explicit-name", source, member, [CompilerFault.ParseStage])
    error := FaultBoundaryStageError("declaration", "method-declaration", source, member)
    declaration := source.IndexOf("func " + member, StringComparison.Ordinal)
    line := source.Substring(0, declaration).Split('\n').Length
    assert error.DiagnosticId == "NL924", error.Message
    assert error.Line == line && error.Column == 5, error.Message
    assert error.Message.Contains("in the emit stage while compiling '" + member + "'", StringComparison.Ordinal), error.Message
}

test "a local function is named <enclosing>.<local> in the parse and emit stages" {
    outer := "FaultOuter" + Guid.NewGuid().ToString("N")
    source := FaultBoundaryNamingPreamble() + "func " + outer + "(seed: int): int {\n    func step(x: int): int {\n        return x + 1\n    }\n    return step(seed) * 2\n}\n"
    AssertStagesNameMember("local-name", source, outer + ".step", [CompilerFault.ParseStage, CompilerFault.EmitStage])
}

// `nlc test --json`: a test build that fails carries its diagnostics in the envelope, each in the
// `check --json` shape, so an NL924 there has its `internalError` and stack too.
test "a failed test build's JSON carries its diagnostics, with an internal compiler error's fault" {
    member := "FaultTestJsonTarget" + Guid.NewGuid().ToString("N")
    error := FaultBoundaryRun(CompilerFault.EmitStage, member, false)
    plain := new CompilerError(ErrorCode.TypeMismatch, "mismatch", 1, 1, ErrorSeverity.Error)
    buildErrors := new List<CompilerError>()
    buildErrors.Add(error)
    buildErrors.Add(plain)
    json := NSharpLang.Cli.TestCommandKernels.NativeTestJson(Path.GetTempPath(), false, new NSharpLang.Cli.NativeTestResult[](0), "Test build failed.", NSharpLang.Cli.NativeTestSummary.EmptyFailure, null, buildErrors)
    document := System.Text.Json.JsonDocument.Parse(json)
    root := document.RootElement
    assert root.GetProperty("error").GetString() == "Test build failed.", json
    diagnostics := root.GetProperty("diagnostics")
    assert diagnostics.GetArrayLength() == 2, json
    first := diagnostics[0]
    assert first.GetProperty("code").GetString() == "NL924", json
    internalError := first.GetProperty("internalError")
    assert internalError.GetProperty("member").GetString() == member, json
    assert (internalError.GetProperty("stackTrace").GetString() ?? "").Contains("ColumnarIlEmitter.EmitBody", StringComparison.Ordinal), json
    internalErrorOfPlain := first
    assert !diagnostics[1].TryGetProperty("internalError", out internalErrorOfPlain), json

    // A build with no diagnostics, and every other failure, keeps the envelope it always had.
    unchanged := NSharpLang.Cli.TestCommandKernels.NativeTestJson(Path.GetTempPath(), false, new NSharpLang.Cli.NativeTestResult[](0), "Test build failed.", NSharpLang.Cli.NativeTestSummary.EmptyFailure, null, new List<CompilerError>())
    assert !unchanged.Contains("\"diagnostics\"", StringComparison.Ordinal), unchanged
    document.Dispose()
}
