namespace NSharpLang.Cli

import System
import NSharpLang.Compiler

// The process boundary owns unexpected failures; command-local diagnostic handling stays with
// each command. The action is the entry-point seam, not a second command dispatcher.
class InternalErrorBoundary {
    static func Execute(action: Func<int>): int {
        try {
            return action()
        } catch error: Exception {
            // A CANCELLATION IS NOT A COMPILER BUG. The command catch-alls report one as their ordinary
            // failure; one that escapes a command (a package-index request that timed out, say) is
            // reported here as what it is, with the ordinary failure status, never as NL924.
            if CompilerFault.IsCancellation(error) {
                Console.Error.WriteLine(RenderCancellation(error))
                if CompilerFault.StackTraceRequested() {
                    Console.Error.WriteLine(error.ToString())
                }
                return CancellationExitCode()
            }
            Console.Error.WriteLine(Render(error, ""))
            // The stack is for the report; it is printed only when asked for (`NSHARP_STACK_TRACE=1`).
            if CompilerFault.StackTraceRequested() {
                Console.Error.WriteLine(error.ToString())
            }
            return ExitCode()
        }
    }

    static func ExitCode(): int {
        return 2
    }

    // A canceled command failed the ordinary way: status 1, the status every command's own failure has.
    static func CancellationExitCode(): int {
        return 1
    }

    static func RenderCancellation(error: Exception): string {
        return "error: The operation was canceled: " + error.Message
    }

    // The boundary does not guess a source span. Callers with a known source file may supply it;
    // the process entry point has only arguments, so it deliberately supplies no file.
    static func Render(error: Exception, filePath: string): string {
        boxed: object = error
        exceptionType := boxed.GetType()
        headline := "error NL924: Internal compiler error."
        if filePath.Length > 0 {
            headline = filePath + ": " + headline
        }

        return headline + "\nThis is a bug in N#, not in your code.\n" + error.Message + "\nException: " + exceptionType.FullName + "\nReport this failure: " + DiagnosticDocs.UrlFor("NL924")
    }
}
