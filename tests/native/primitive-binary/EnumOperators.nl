namespace NSharpLang.PrimitiveBinary.Tests

import System
import System.Collections.Generic
import System.Net.Sockets
import System.Reflection.PortableExecutable
import System.Security.AccessControl
import System.Threading.Tasks

// C#'s enum operator set (ECMA-334 §12.10.5, §12.10.6, §12.12.6, §12.13.3): bitwise over one enum,
// ordering over one enum, `E + U`, `U + E`, `E - U` and `E - E`, each at the enum's underlying type.

[Flags]
enum EnumOpPerm {
    None = 0,
    Read = 1,
    Write = 2,
    Exec = 4
}

enum EnumOpColor {
    Red,
    Green,
    Blue
}

enum EnumOpLevel {
    Low = 1,
    Mid = 5,
    High = 10
}

func EnumOpClear(p: EnumOpPerm, flag: EnumOpPerm): EnumOpPerm => p & ~flag

func EnumOpClearInLocal(): EnumOpPerm {
    p := EnumOpPerm.Read | EnumOpPerm.Write
    q := p & ~EnumOpPerm.Read
    return q
}

func EnumOpClearByAssignment(): EnumOpPerm {
    r := EnumOpPerm.Read | EnumOpPerm.Write | EnumOpPerm.Exec
    r = r & ~EnumOpPerm.Write
    return r
}

func EnumOpClearAsText(): string {
    p := EnumOpPerm.Read | EnumOpPerm.Write
    return (p & ~EnumOpPerm.Read).ToString()
}

func EnumOpOrdering(): string {
    return (EnumOpColor.Green < EnumOpColor.Blue).ToString() + " " + (EnumOpLevel.High > EnumOpLevel.Low).ToString() + " " + (EnumOpLevel.High <= EnumOpLevel.Mid).ToString() + " " + (EnumOpLevel.Mid >= EnumOpLevel.Mid).ToString()
}

func EnumOpNext(c: EnumOpColor): EnumOpColor => c + 1

func EnumOpPrevious(c: EnumOpColor): EnumOpColor => c - 1

func EnumOpIntFirst(c: EnumOpColor): EnumOpColor => 1 + c

func EnumOpGap(a: EnumOpLevel, b: EnumOpLevel): int => a - b

func EnumOpByteOperand(c: EnumOpColor, step: byte): EnumOpColor => c + step

func EnumOpExternal(): string {
    return (DayOfWeek.Friday > DayOfWeek.Monday).ToString() + " " + (DayOfWeek.Monday + 2).ToString() + " " + (DayOfWeek.Saturday - DayOfWeek.Monday).ToString()
}

// A `byte`-backed enum adds and subtracts AS a byte: 255 + 1 wraps to 0, and a checked body throws.
func EnumOpByteBackedWrap(): int {
    top: AceFlags = (AceFlags)255
    return (int)unchecked(top + 1)
}

func EnumOpByteBackedChecked(): string {
    top: AceFlags = (AceFlags)255
    try {
        return checked(top + 1).ToString()
    } catch ex: OverflowException {
        return "overflow"
    }
}

func EnumOpByteBackedDistance(): int => (int)(AceFlags.ObjectInherit - AceFlags.Inherited)

// A `uint`-backed enum orders UNSIGNED: 0x80000000 is greater than 0x20000000.
func EnumOpUIntBacked(): string {
    execute := SectionCharacteristics.MemExecute
    write := SectionCharacteristics.MemWrite
    return (write > execute).ToString() + " " + (execute < write).ToString() + " " + (write - execute).ToString() + " " + ((uint)(execute + 1u)).ToString()
}

// A `long`-backed enum's members load as `ldc.i8` and its arithmetic is 64-bit.
func EnumOpLongBacked(): string {
    alert := IOControlCode.AbsorbRouterAlert
    return alert.ToString() + " " + ((long)(alert + 1)).ToString() + " " + (alert - IOControlCode.AddMulticastGroupOnInterface).ToString()
}

func EnumOpLifted(): string {
    present: EnumOpColor? = EnumOpColor.Green
    absent: EnumOpColor? = null
    return (present + 1).ToString() + " " + (present < EnumOpColor.Blue).ToString() + " " + (absent + 1 == null).ToString() + " " + (absent < EnumOpColor.Blue).ToString()
}

func EnumOpCheckedInt(): string {
    big: EnumOpColor = (EnumOpColor)2147483647
    try {
        return checked(big + 1).ToString()
    } catch ex: OverflowException {
        return "overflow"
    }
}

// Iterator and async bodies lower through the code plan rather than the residual emitter, and the
// same operators hold there.
func* EnumOpWalk(): IEnumerable<int> {
    c := EnumOpColor.Red
    while c < EnumOpColor.Blue {
        yield (int)c
        c = c + 1
    }
}

async func EnumOpAsyncGap(c: EnumOpColor): Task<int> {
    await Task.Yield()
    return c - EnumOpColor.Red
}

async func EnumOpAsyncAfter(c: EnumOpColor): Task<bool> {
    await Task.Yield()
    later := c + 1
    return later > c && later - 1 == c
}
