namespace NSharpLang.Compiler.Columnar

import System.Collections.Generic
import NSharpLang.Compiler


// THE DECLARATION THE COLUMNAR PARSE IS INSIDE: its keyword's span in the file and its name. The
// parse has no member scope of its own (the emitter's opens later), so without this a parse-stage
// fault could name only its file.
class ColumnarParseDeclaration {
    Start: int
    Length: int
    Name: string

    constructor(start: int, length: int, name: string) {
        Start = start
        Length = length
        Name = name
    }
}

// A MEMBER SCOPE AS IT WAS, for a scope opened inside another one to put back on the way out
// (`ColumnarDeclineTrace.SaveScope` / `RestoreScope`).
class ColumnarDeclineScope {
    SourceFileId: int?
    MemberName: string?

    constructor(sourceFileId: int?, memberName: string?) {
        SourceFileId = sourceFileId
        MemberName = memberName
    }
}

// Thread-local trace for columnar backend declines. Records append from the deepest failing site
// outward as false returns unwind; the first record is normally the most specific cause, and the
// last record can carry enclosing-member context.
class ColumnarDeclineTrace {
    [System.ThreadStatic]
    private static Records: List<ColumnarDeclineReason>?

    [System.ThreadStatic]
    private static SourceFileId: int?

    // THE MEMBER WHOSE BODY IS BEING EMITTED RIGHT NOW, for the one record that cannot name a member
    // for itself. A decline is written at the site that refused and carries the member from there; an
    // emitter FAULT is written by the driver after the walk has already unwound, with nothing left of
    // where it happened. The member scope is opened at the same eleven places the source file is,
    // because they are the same scope: one member's body, on the emission thread.
    [System.ThreadStatic]
    private static MemberName: string?

    [System.ThreadStatic]
    private static ParseDeclaration: ColumnarParseDeclaration?

    // The innermost declaration whose parse an exception left. Each declaration scope's `finally`
    // closes it while the exception is still unwinding, before the file's fault boundary runs, so the
    // scope notes itself here on the way out (`NoteParseFault`) and the boundary reads this instead.
    [System.ThreadStatic]
    private static FaultedParseDeclaration: ColumnarParseDeclaration?

    static func Reset() {
        ColumnarDeclineTrace.Records = null
        ColumnarDeclineTrace.SourceFileId = null
        ColumnarDeclineTrace.MemberName = null
        ColumnarDeclineTrace.ParseDeclaration = null
        ColumnarDeclineTrace.FaultedParseDeclaration = null
    }

    // Opens a declaration's parse and returns the one it was nested in (a local function's parse runs
    // inside its enclosing function's), for `LeaveParseDeclaration` to put back.
    static func EnterParseDeclaration(start: int, length: int, name: string): ColumnarParseDeclaration? {
        previous := ColumnarDeclineTrace.ParseDeclaration
        ColumnarDeclineTrace.ParseDeclaration = new ColumnarParseDeclaration(start, length, name)
        return previous
    }

    static func LeaveParseDeclaration(previous: ColumnarParseDeclaration?) {
        ColumnarDeclineTrace.ParseDeclaration = previous
    }

    static func CurrentParseDeclaration(): ColumnarParseDeclaration? => ColumnarDeclineTrace.ParseDeclaration

    // Called by a declaration scope an exception is leaving; only the innermost one is kept.
    static func NoteParseFault() {
        if ColumnarDeclineTrace.FaultedParseDeclaration == null {
            ColumnarDeclineTrace.FaultedParseDeclaration = ColumnarDeclineTrace.ParseDeclaration
        }
    }

    // The declaration a parse fault came out of, cleared as it is read.
    static func TakeFaultedParseDeclaration(): ColumnarParseDeclaration? {
        faulted := ColumnarDeclineTrace.FaultedParseDeclaration
        ColumnarDeclineTrace.FaultedParseDeclaration = null
        return faulted
    }

    static func SetSourceFileId(sourceFileId: int) {
        ColumnarDeclineTrace.SourceFileId = sourceFileId
        ColumnarDeclineTrace.MemberName = null
    }

    static func SetSourceFileId(sourceFileId: int, memberName: string) {
        ColumnarDeclineTrace.SourceFileId = sourceFileId
        if memberName.Length == 0 {
            ColumnarDeclineTrace.MemberName = null
        } else {
            ColumnarDeclineTrace.MemberName = memberName
        }
    }

    static func ClearSourceFileId() {
        ColumnarDeclineTrace.SourceFileId = null
        ColumnarDeclineTrace.MemberName = null
    }

    // A scope opened INSIDE another member's (the instance initializers a constructor runs inline)
    // saves the enclosing one and restores it when it closes, instead of clearing it: clearing left the
    // rest of the constructor's body emitting with no member, so a fault there named nothing.
    static func SaveScope(): ColumnarDeclineScope {
        return new ColumnarDeclineScope(ColumnarDeclineTrace.SourceFileId, ColumnarDeclineTrace.MemberName)
    }

    static func RestoreScope(scope: ColumnarDeclineScope) {
        ColumnarDeclineTrace.SourceFileId = scope.SourceFileId
        ColumnarDeclineTrace.MemberName = scope.MemberName
    }

    // THE MEMBER THE EMISSION THREAD WAS INSIDE, or the empty string when it was between members.
    static func CurrentMemberName(): string {
        memberName := ColumnarDeclineTrace.MemberName
        if memberName == null {
            return ""
        }
        return memberName
    }

    static func Record(siteId: string, message: string, spanStart: int, spanLength: int, memberName: string) {
        records := ColumnarDeclineTrace.Records
        if records == null {
            records = new List<ColumnarDeclineReason>()
            ColumnarDeclineTrace.Records = records
        }

        sourceFileId := ColumnarDeclineTrace.SourceFileId
        if sourceFileId.HasValue {
            records.Add(new ColumnarDeclineReason(siteId, message, spanStart, spanLength, memberName, sourceFileId.Value, true))
        } else {
            records.Add(new ColumnarDeclineReason(siteId, message, spanStart, spanLength, memberName))
        }
    }

    // AN INTERNAL COMPILER ERROR, recorded by a stage fault boundary in place of a decline. The record
    // keeps the whole exception (`CompilerFault`), and the driver reports it as NL924 ahead of every
    // ordinary decline in the trace. The caller has already rethrown fatal and cancellation
    // exceptions (`CompilerFault.IsNotConverted`); nothing else reaches here.
    static func RecordFault(fault: CompilerFault, spanStart: int, spanLength: int) {
        records := ColumnarDeclineTrace.Records
        if records == null {
            records = new List<ColumnarDeclineReason>()
            ColumnarDeclineTrace.Records = records
        }

        siteId := "internal-error." + fault.Stage
        message := fault.ExceptionType + ": " + fault.ExceptionMessage
        sourceFileId := ColumnarDeclineTrace.SourceFileId
        if sourceFileId.HasValue {
            records.Add(new ColumnarDeclineReason(siteId, message, spanStart, spanLength, fault.MemberName, sourceFileId.Value, true, fault))
        } else {
            records.Add(new ColumnarDeclineReason(siteId, message, spanStart, spanLength, fault.MemberName, 0, false, fault))
        }
    }

    // Records another thread made, appended to this thread's trace in their order -- how a phase that
    // fans out (the per-file parse) hands its workers' declines back to the emission thread, file by
    // file, so the trace reads exactly as a serial walk would have left it.
    static func Append(records: IReadOnlyList<ColumnarDeclineReason>) {
        if records.Count == 0 {
            return
        }

        existing := ColumnarDeclineTrace.Records
        if existing == null {
            existing = new List<ColumnarDeclineReason>()
            ColumnarDeclineTrace.Records = existing
        }
        for reason in records {
            existing.Add(reason)
        }
    }

    // A position in this thread's trace, and the rollback to it: an owner that abandons an attempt
    // (a parse that exhausted its scratch and runs again) drops the records the attempt made, so the
    // retry's records are not reported twice.
    static func Mark(): int {
        records := ColumnarDeclineTrace.Records
        if records == null {
            return 0
        }
        return records.Count
    }

    static func RollbackTo(mark: int) {
        records := ColumnarDeclineTrace.Records
        if records != null && records.Count > mark {
            records.RemoveRange(mark, records.Count - mark)
        }
    }

    static func Snapshot(): IReadOnlyList<ColumnarDeclineReason> {
        records := ColumnarDeclineTrace.Records
        if records == null {
            return System.Array.Empty<ColumnarDeclineReason>()
        }
        return records.ToArray()
    }
}
