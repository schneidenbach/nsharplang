namespace NSharpLang.Compiler.Columnar

import System
import System.Reflection
import System.Reflection.Emit

// ONE ASSIGNABLE STORAGE LOCATION, resolved before anything is emitted.
//
// Every read-modify-write form — `x += v`, `x++`, `--x`, `x ??= v`, and an assignment used as a value —
// is the same three steps over the same storage: evaluate the location's receiver and index ONCE, read
// the current value, write the new one. What differs between a local, a field, a static property, an
// array element and an indexer is only how those three steps are spelled, so the spelling is recorded
// here once and every operator reads it, instead of each operator carrying its own list of the targets
// it happens to know.
//
// `Kind` selects the spelling. A location whose write needs a receiver or an index (`ReceiverTemp`,
// `IndexTemp`, or `this`) has them evaluated into locals by the prefix step, so the read and the write
// see the same receiver and a side-effecting index runs a single time — C#'s own evaluation rule.
class ColumnarStorageTarget {
    Kind: int = 0
    ValueType: Type? = null

    // Local / Argument / Indirect (a by-reference parameter, `ref v: int`).
    Local: LocalBuilder? = null
    ParamOrdinal: int = -1

    // BoxValue: a captured or lifted variable's shared `StrongBox<T>`; the box is reached through the
    // closure field `BoxCaptureField` (on `this`) or the local `BoxLocal`.
    BoxCaptureField: FieldInfo? = null
    BoxLocal: LocalBuilder? = null

    // Fields (instance and static) and the `StrongBox<T>.Value` field of a BoxValue.
    Field: FieldInfo? = null

    // Properties (instance and static) and indexers.
    Getter: MethodInfo? = null
    Setter: MethodInfo? = null
    VirtualAccessors: bool = false

    // The receiver of an instance member: `this` (`ReceiverIsThis`), or a member-write chain whose
    // locator is evaluated into `ReceiverTemp` (an object reference, or a managed pointer for a
    // value-typed owner).
    ReceiverIsThis: bool = false
    Chain: ColumnarMemberWriteChain = new ColumnarMemberWriteChain(null, -1, null, null, null, -1, false)
    ReceiverIsAddress: bool = false

    // An array element or an indexer: the receiver and index expressions, and the temps the prefix
    // evaluates them into.
    ReceiverNode: int = -1
    IndexNode: int = -1
    ReceiverType: Type? = null
    IndexType: Type? = null
    ReceiverTemp: LocalBuilder? = null
    IndexTemp: LocalBuilder? = null

    static func LocalKind(): int => 1
    static func ArgumentKind(): int => 2
    static func IndirectKind(): int => 3
    static func BoxValueKind(): int => 4
    static func InstanceFieldKind(): int => 5
    static func StaticFieldKind(): int => 6
    static func InstancePropertyKind(): int => 7
    static func StaticPropertyKind(): int => 8
    static func ArrayElementKind(): int => 9
    static func IndexerKind(): int => 10

    // WHETHER THE WRITE TAKES ITS VALUE STRAIGHT OFF THE STACK. A local, an argument, a static field and
    // a static property store with nothing under the value; every other kind needs its receiver (and
    // index) pushed first, so the value is parked in a temp and loaded after them.
    func StoresFromStack(): bool => Kind == LocalKind() || Kind == ArgumentKind() || Kind == StaticFieldKind() || Kind == StaticPropertyKind()
}
