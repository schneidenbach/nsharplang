namespace NSharpLang.IlShapeContracts.Tests

import System

// Deterministic zero-allocation measurement & contract assertion helpers.
class AllocProbe {
    static func MeasureTotalBytes(action: Action, warmup: int, iterations: int): long {
        i := 0
        while i < warmup {
            action()
            i += 1
        }
        before := GC.GetAllocatedBytesForCurrentThread()
        j := 0
        while j < iterations {
            action()
            j += 1
        }
        after := GC.GetAllocatedBytesForCurrentThread()
        return after - before
    }

    static func MeasureBytesPerCall(action: Action, warmup: int, iterations: int): long {
        total := MeasureTotalBytes(action, warmup, iterations)
        return total / (long)iterations
    }
}

class ContractAssert {
    static func Require(condition: bool, message: string) {
        if !condition {
            throw new InvalidOperationException(message)
        }
    }

    static func RequireIl(condition: bool, message: string, disasm: IlDisassembly) {
        if !condition {
            throw new InvalidOperationException(message + "\n" + disasm.Dump())
        }
    }

    // Strict ratchet for a known compiler debt item.
    // - If `isCleanNow` becomes true, the bug is FIXED — fail immediately with a promotion message!
    // - If `matchesPinnedDebt` is false, the broken IL/alloc shape changed unexpectedly — fail so we inspect!
    static func RatchetDebtIl(debtId: string, issueNumber: int, isCleanNow: bool, matchesPinnedDebt: bool, pinnedDescription: string, disasm: IlDisassembly) {
        if isCleanNow {
            throw new InvalidOperationException("Debt '" + debtId + "' (#" + issueNumber.ToString() + ") now PASSES — promote to active green contract!\n" + disasm.Dump())
        }
        if !matchesPinnedDebt {
            throw new InvalidOperationException("Debt '" + debtId + "' (#" + issueNumber.ToString() + ") changed shape without becoming clean; expected pinned debt: " + pinnedDescription + "\n" + disasm.Dump())
        }
    }

    static func RatchetDebtAlloc(debtId: string, issueNumber: int, totalBytes: long, iterations: int, expectedMinBytes: long, pinnedDescription: string) {
        if totalBytes == 0L {
            throw new InvalidOperationException("Debt '" + debtId + "' (#" + issueNumber.ToString() + ") now PASSES — promote to active green contract! (allocated 0 bytes over " + iterations.ToString() + " iterations)")
        }
        if totalBytes < expectedMinBytes {
            throw new InvalidOperationException("Debt '" + debtId + "' (#" + issueNumber.ToString() + ") changed allocation shape (got " + totalBytes.ToString() + " bytes over " + iterations.ToString() + " iterations, expected >= " + expectedMinBytes.ToString() + " for: " + pinnedDescription + ")")
        }
    }
}
