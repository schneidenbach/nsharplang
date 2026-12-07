namespace NSharpLang.Compiler

import System
import System.Diagnostics
import System.Threading

// AN INTERNAL COMPILER ERROR, AS THE FAULT BOUNDARY THAT CAUGHT IT RECORDS IT.
//
// A compilation stage that throws has a bug in it; it has not found a shape the program may not
// use. The stage boundaries (the per-file parse in `ColumnarProgramInputBuilder`, the per-member
// body in `ColumnarIlEmitter.EmitBody`, and the emission thread in `MultiFileCompiler`) used to turn
// such an exception into an ordinary NL103 decline carrying `ex.Message` alone, so a report of
// "Index was outside the bounds of the array." arrived with no exception type, no stack and a stage
// that was sometimes wrong, and could not be located without attaching a first-chance-exception
// hook to the process. The boundary now keeps the whole exception here, and the driver reports it
// as NL924 (`ColumnarEmissionDiagnostics.InternalCompilerError`) — a compiler bug, never advice to
// change the source.
//
// `Stage` is `parse`, `plan` or `emit`. `Trace` is `ExceptionReport`: type, message and every stack
// frame, then the same for each inner exception, which is what a report needs.
class CompilerFault {
    stageValue: string
    memberNameValue: string
    exceptionTypeValue: string
    exceptionMessageValue: string
    traceValue: string

    Stage: string => stageValue
    MemberName: string => memberNameValue
    ExceptionType: string => exceptionTypeValue
    ExceptionMessage: string => exceptionMessageValue
    Trace: string => traceValue

    constructor(stage: string, memberName: string, exceptionType: string, exceptionMessage: string, trace: string) {
        stageValue = stage
        memberNameValue = memberName
        exceptionTypeValue = exceptionType
        exceptionMessageValue = exceptionMessage
        traceValue = trace
    }

    static ParseStage: string => "parse"
    static PlanStage: string => "plan"
    static EmitStage: string => "emit"

    // The environment switch that prints the stack trace of an internal compiler error in TEXT output.
    // JSON output and the decline/debug logs always carry it.
    static StackTraceVariable: string => "NSHARP_STACK_TRACE"

    static func FromException(stage: string, memberName: string, error: Exception): CompilerFault {
        boxed: object = error
        errorType := boxed.GetType()
        typeName := errorType.FullName ?? errorType.Name
        return new CompilerFault(stage, memberName, typeName, error.Message, CompilerFault.ExceptionReport(error))
    }

    // NOT CONVERTED AT A STAGE BOUNDARY: a stage fault boundary turns every other exception into an
    // NL924, and rethrows these unchanged (bare `throw`, so the stack survives). Cancellation is a
    // request, not a fault, so it leaves the compilation the way it came in; a fatal exception means
    // the process cannot trust a diagnostic it would build.
    static func IsNotConverted(error: Exception): bool {
        return CompilerFault.IsCancellation(error) || CompilerFault.IsFatal(error)
    }

    // CANCELLATION (`OperationCanceledException`, and `TaskCanceledException`, which derives from it):
    // a caller asked the work to stop, or a timeout did (an HTTP request to a package index). It is
    // never an internal compiler error. A command's catch-all reports it as that command's ordinary
    // failure ("Build failed: The operation was canceled."), and the process boundary reports one that
    // reaches it as a cancellation, not as NL924.
    static func IsCancellation(error: Exception): bool {
        return error is OperationCanceledException
    }

    // FATAL: a process that is out of memory, out of stack, aborting or interrupting a thread or
    // reading freed memory cannot trust a diagnostic it would build. Every catch-all rethrows these:
    // the stage boundaries, the command catch-alls and the process boundary.
    static func IsFatal(error: Exception): bool {
        if error is OutOfMemoryException || error is StackOverflowException {
            return true
        }
        return error is ThreadAbortException || error is ThreadInterruptedException || error is AccessViolationException
    }

    // WHICH STAGE THREW, read from the exception's own stack: the innermost frame that belongs to the
    // planner or the code generator decides, because the emitter calls the planners inline and a
    // fault in a planner reached through `EmitBody` is a planning fault. Frames in the runtime,
    // Reflection.Emit or the shared Model/Core helpers are skipped; a stack with no planner or
    // emitter frame keeps the boundary's own stage.
    static func StageFromStack(error: Exception, boundaryStage: string): string {
        frames := new StackTrace(error, false).GetFrames()
        for frame in frames {
            method := frame.GetMethod()
            if method == null {
                continue
            }
            declaringType := method.DeclaringType
            if declaringType == null {
                continue
            }
            stage := StageOfAssembly(declaringType.Assembly.GetName().Name ?? "")
            if stage.Length > 0 {
                return stage
            }
        }
        return boundaryStage
    }

    static func StageOfAssembly(assemblyName: string): string {
        if assemblyName == "NSharpLang.Compiler.Plan" {
            return CompilerFault.PlanStage
        }
        if assemblyName == "NSharpLang.Compiler.Emit" {
            return CompilerFault.EmitStage
        }
        return ""
    }

    // A COMMAND'S CATCH-ALL. `build`, `run`, `check`, `lint`, `fix`, `query`, `test` and the rest
    // report an exception that escapes their work as a one-line "... failed: <message>" with exit
    // status 1, because a malformed project file or an unreadable path arrives as an exception too and
    // is not a compiler bug. The message stays the documented one; with `NSHARP_STACK_TRACE=1` it is
    // followed by the exception's whole report (`ExceptionReport`), so a failure that IS a compiler
    // bug can still be reported with a stack. Callers rethrow `IsFatal` exceptions first; a
    // cancellation stays here and is reported as the command's ordinary failure.
    static func CommandFailureText(error: Exception): string {
        return CompilerFault.CommandFailureText(error, CompilerFault.StackTraceRequested())
    }

    // The same, with the switch's value supplied by the caller instead of read from the process
    // environment.
    static func CommandFailureText(error: Exception, includeStackTrace: bool): string {
        if !includeStackTrace {
            return error.Message
        }
        return error.Message + "\n" + CompilerFault.ExceptionReport(error)
    }

    // THE WHOLE EXCEPTION, SPELLED OUT RATHER THAN `ToString()`. An exception type may override
    // `ToString` (YamlDotNet's `YamlException` prints its mark and message and nothing else), and a
    // report built on it then carries no exception type and no stack. This writes, for the exception
    // and then each inner exception in turn (every one of an `AggregateException`'s): its full type
    // name and message on one line, then its stack frames.
    static func ExceptionReport(error: Exception): string {
        builder := new System.Text.StringBuilder()
        CompilerFault.AppendExceptionReport(builder, error, 0)
        return builder.ToString().TrimEnd()
    }

    private static func AppendExceptionReport(builder: System.Text.StringBuilder, error: Exception, depth: int) {
        boxed: object = error
        errorType := boxed.GetType()
        if depth > 0 {
            builder.Append(" ---> ")
        }
        builder.Append(errorType.FullName ?? errorType.Name)
        builder.Append(": ")
        builder.AppendLine(error.Message)
        stackTrace := error.StackTrace
        if stackTrace != null && stackTrace.Length > 0 {
            builder.AppendLine(stackTrace.TrimEnd())
        }
        if error is AggregateException {
            aggregate := (AggregateException)boxed
            for aggregated in aggregate.InnerExceptions {
                CompilerFault.AppendExceptionReport(builder, aggregated, depth + 1)
            }
            return
        }
        innerException := error.InnerException
        if innerException != null {
            CompilerFault.AppendExceptionReport(builder, innerException, depth + 1)
        }
    }

    static func StackTraceRequested(): bool {
        return IsEnabledFlag(Environment.GetEnvironmentVariable(CompilerFault.StackTraceVariable))
    }

    static func IsEnabledFlag(value: string?): bool {
        return string.Equals(value ?? "", "1", StringComparison.Ordinal) || string.Equals(value ?? "", "true", StringComparison.OrdinalIgnoreCase)
    }
}
