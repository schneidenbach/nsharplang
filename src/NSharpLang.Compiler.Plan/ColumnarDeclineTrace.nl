namespace NSharpLang.Compiler.Columnar

import System.Collections.Generic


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

    static func Reset() {
        ColumnarDeclineTrace.Records = null
        ColumnarDeclineTrace.SourceFileId = null
        ColumnarDeclineTrace.MemberName = null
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
