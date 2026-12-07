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
    assert CompilerFault.IsFatal(new OperationCanceledException())
    assert CompilerFault.IsFatal(new System.Threading.Tasks.TaskCanceledException())
    assert CompilerFault.IsFatal(new OutOfMemoryException())
    assert CompilerFault.IsFatal(new System.Threading.ThreadInterruptedException())
    assert CompilerFault.IsFatal(new AccessViolationException())
    assert !CompilerFault.IsFatal(new IndexOutOfRangeException())
    assert !CompilerFault.IsFatal(new InvalidOperationException())
    assert !CompilerFault.IsFatal(new NullReferenceException())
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

test "NSHARP_STACK_TRACE=1 prints an internal compiler error's stack in both text renderings, and only then" {
    fault := new CompilerFault("emit", "Owner.Member", "System.IndexOutOfRangeException", "Index was outside the bounds of the array.", "System.IndexOutOfRangeException: Index was outside the bounds of the array.\n   at Owner.Member()\n")
    message := ColumnarEmissionDiagnostics.InternalCompilerErrorMessage(fault, "Probe.nl", 3, 5)
    assert message == "Internal compiler error in the emit stage while compiling 'Owner.Member' (Probe.nl:3:5): System.IndexOutOfRangeException: Index was outside the bounds of the array.", message
    error := ColumnarEmissionDiagnostics.InternalCompilerError(fault, message, "Probe.nl", 3, 5, 4)
    diagnostic := CodeIntelligenceDiagnostics.FromCompilerError(error, Path.GetTempPath(), null)
    stack := "Stack trace:\nSystem.IndexOutOfRangeException: Index was outside the bounds of the array.\n   at Owner.Member()"
    previous := Environment.GetEnvironmentVariable(CompilerFault.StackTraceVariable)
    try {
        Environment.SetEnvironmentVariable(CompilerFault.StackTraceVariable, null)
        build := error.Format(false)
        check := OutputFormatterTextBuilders.FormatSingleDiagnosticText(diagnostic)
        assert build.Contains(message, StringComparison.Ordinal), build
        assert build.Contains("Read more: https://schneidenbach.github.io/nsharplang/docs/errors/NL924", StringComparison.Ordinal), build
        assert !build.Contains("Stack trace:", StringComparison.Ordinal), build
        assert !check.Contains("Stack trace:", StringComparison.Ordinal), check

        Environment.SetEnvironmentVariable(CompilerFault.StackTraceVariable, "1")
        build = error.Format(false)
        check = OutputFormatterTextBuilders.FormatSingleDiagnosticText(diagnostic)
        assert build.Contains(stack, StringComparison.Ordinal), build
        assert check.Contains("Stack trace:", StringComparison.Ordinal) && check.Contains("   at Owner.Member()", StringComparison.Ordinal), check
    } finally {
        Environment.SetEnvironmentVariable(CompilerFault.StackTraceVariable, previous)
    }
}

test "a command's catch-all keeps its one-line message unless NSHARP_STACK_TRACE=1 asks for the exception" {
    thrown: Exception = new InvalidOperationException("placeholder")
    try {
        throw new InvalidOperationException("Invalid backend: 'jit'. Must be 'il'.")
    } catch caught: InvalidOperationException {
        thrown = caught
    }
    previous := Environment.GetEnvironmentVariable(CompilerFault.StackTraceVariable)
    try {
        Environment.SetEnvironmentVariable(CompilerFault.StackTraceVariable, null)
        assert CompilerFault.CommandFailureText(thrown) == "Invalid backend: 'jit'. Must be 'il'."
        Environment.SetEnvironmentVariable(CompilerFault.StackTraceVariable, "true")
        text := CompilerFault.CommandFailureText(thrown)
        assert text.StartsWith("Invalid backend: 'jit'. Must be 'il'.\nSystem.InvalidOperationException: Invalid backend: 'jit'. Must be 'il'.", StringComparison.Ordinal), text
        assert text.Contains(" at ", StringComparison.Ordinal), text
    } finally {
        Environment.SetEnvironmentVariable(CompilerFault.StackTraceVariable, previous)
    }
}
