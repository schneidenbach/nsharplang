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
// `Stage` is `parse`, `plan` or `emit`. `Trace` is `Exception.ToString()`: type, message, inner
// exceptions and every stack frame, which is what a report needs.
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
        return new CompilerFault(stage, memberName, typeName, error.Message, error.ToString())
    }

    // NOT CONVERTED: cancellation is a request, not a fault, and a process that is out of memory, out
    // of stack, aborting a thread or reading freed memory cannot trust a diagnostic it would build.
    // A boundary that sees one of these rethrows it unchanged (bare `throw`, so the stack survives).
    static func IsFatal(error: Exception): bool {
        if error is OperationCanceledException || error is OutOfMemoryException || error is StackOverflowException {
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

    // A COMMAND'S CATCH-ALL. `build`, `run`, `check`, `lint`, `fix`, `query` and the rest report an
    // exception that escapes their work as a one-line "... failed: <message>" with exit status 1,
    // because a malformed project file or an unreadable path arrives as an exception too and is not a
    // compiler bug. The message stays the documented one; with `NSHARP_STACK_TRACE=1` it is followed
    // by the exception's whole text (type, message, inner exceptions, stack), so a failure that IS a
    // compiler bug can still be reported with a stack. Callers rethrow `IsFatal` exceptions first.
    static func CommandFailureText(error: Exception): string {
        if !CompilerFault.StackTraceRequested() {
            return error.Message
        }
        return error.Message + "\n" + error.ToString()
    }

    static func StackTraceRequested(): bool {
        return IsEnabledFlag(Environment.GetEnvironmentVariable(CompilerFault.StackTraceVariable))
    }

    static func IsEnabledFlag(value: string?): bool {
        return string.Equals(value ?? "", "1", StringComparison.Ordinal) || string.Equals(value ?? "", "true", StringComparison.OrdinalIgnoreCase)
    }
}
