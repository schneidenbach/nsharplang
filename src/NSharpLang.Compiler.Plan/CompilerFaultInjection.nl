namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Concurrent

class CompilerFaultInjectionArm {
    Stage: string
    Cancel: bool

    constructor(stage: string, cancel: bool) {
        Stage = stage
        Cancel = cancel
    }
}

// THE TEST SEAM FOR THE STAGE FAULT BOUNDARIES. An internal compiler error is a compiler bug, so the
// tests that pin how one is reported cannot wait for a real bug to stay unfixed: they arm a fault
// here, keyed by a name only their own fixture uses, and the boundary site of the armed stage throws
// it. There is no environment variable or command-line switch: only code running in the compiler's
// own process (the estate tests) can arm one, and an unarmed seam is one `IsEmpty` read per site.
//
// The SITE throws what `Fault` returns, so the exception's innermost frame is the site's own and
// `CompilerFault.StageFromStack` sees the stage a real fault there would show. A key matches a
// subject that CONTAINS it: the member being compiled for `plan` and `emit`, the function whose
// declaration is being parsed for `parse`.
class CompilerFaultInjection {
    private static readonly armed: ConcurrentDictionary<string, CompilerFaultInjectionArm> = new ConcurrentDictionary<string, CompilerFaultInjectionArm>(StringComparer.Ordinal)

    static func Arm(stage: string, subjectKey: string, cancel: bool) {
        CompilerFaultInjection.armed[subjectKey] = new CompilerFaultInjectionArm(stage, cancel)
    }

    static func Disarm(subjectKey: string) {
        removed: CompilerFaultInjectionArm = null
        CompilerFaultInjection.armed.TryRemove(subjectKey, out removed)
    }

    static func Fault(stage: string, subject: string): Exception? {
        arms := CompilerFaultInjection.armed
        if arms.IsEmpty {
            return null
        }
        for entry in arms {
            arm := entry.Value
            if arm.Stage == stage && subject.Contains(entry.Key, StringComparison.Ordinal) {
                if arm.Cancel {
                    return new OperationCanceledException("injected cancellation at the " + stage + " fault boundary")
                }
                return new InvalidOperationException("injected fault at the " + stage + " fault boundary")
            }
        }
        return null
    }
}
