namespace NSharpLang.StorageReadModifyWrite.Tests

import System

enum Colour {
    Red,
    Green,
    Blue
}

[Flags]
enum Access {
    None = 0,
    Read = 1,
    Write = 2,
    Delete = 4
}

class Holder {
    access: Access = Access.None
    flags: int = 5

    func Grant(extra: Access): Access {
        access |= extra
        return access
    }

    func Toggle(mask: int): int {
        flags ^= mask
        return flags
    }
}

// `++`/`--` OVER EVERY NUMERIC TYPE AND AN ENUM, with C#'s wrap-around for the narrow integers.
func StepNarrowIntegers(): string {
    b: byte = 254
    b++
    b++
    s: short = -1
    s++
    u: uint = 0
    u--
    sb: sbyte = 127
    sb++
    us: ushort = 0
    us--
    return b.ToString() + " " + s.ToString() + " " + u.ToString() + " " + sb.ToString() + " " + us.ToString()
}

func StepCharAndEnum(): string {
    c := 'a'
    c++
    colour := Colour.Red
    colour++
    colour++
    colour--
    return c.ToString() + " " + colour.ToString()
}

func StepFloatingAndDecimal(): string {
    d := 1.5
    d++
    f: float = 0.25f
    f--
    m: decimal = 2.5m
    m++
    return d.ToString() + " " + f.ToString() + " " + m.ToString()
}

func StepNullable(value: int?): string {
    value++
    return value == null ? "null" : (value ?? 0).ToString()
}

func StepOverflowsWhenChecked(): bool {
    b: byte = 255
    try {
        stepped := checked(++b)
        return stepped == 0
    } catch e: OverflowException {
        return true
    }
}

// COMPOUND ASSIGNMENT WITH A RIGHT-HAND SIDE OF ANOTHER NUMERIC TYPE: the value widens to the
// target (`double += int`), or — C#'s second rule — the result is narrowed back to the target when
// the right-hand side itself converts to it (`byte += 1`).
func CompoundWidening(n: int): string {
    total: double = 1.5
    total += n
    scale := 1.5
    scale *= 2
    big: long = 10
    big += n
    money: decimal = 1.25m
    money += n
    single: float = 0.5f
    single += n
    return total.ToString() + " " + scale.ToString() + " " + big.ToString() + " " + money.ToString() + " " + single.ToString()
}

func CompoundNarrowTargets(): string {
    b: byte = 250
    b += 10
    s: short = 7
    s *= 3
    c := 'a'
    one: char = (char)1
    c += one
    return b.ToString() + " " + s.ToString() + " " + c.ToString()
}

// ISSUE #360: `%=`, `&=`, `|=`, `^=`, `<<=`, `>>=`.
func RemainingCompoundOperators(): string {
    m := 17
    m %= 5
    a := 12
    a &= 10
    o := 12
    o |= 3
    x := 12
    x ^= 10
    l := 3
    l <<= 4
    r := -64
    r >>= 3
    return m.ToString() + " " + a.ToString() + " " + o.ToString() + " " + x.ToString() + " " + l.ToString() + " " + r.ToString()
}

func CompoundOperatorsOnWideAndUnsigned(): string {
    big: long = 1
    big <<= 40
    mask: ulong = 0xF0
    mask |= 0x0F
    mask >>= 4
    unsignedShift: uint = 4294967295
    unsignedShift >>= 28
    rem := 7.5
    rem %= 2
    return big.ToString() + " " + mask.ToString() + " " + unsignedShift.ToString() + " " + rem.ToString()
}

func CompoundBooleans(a: bool, b: bool): string {
    both := a
    both &= b
    either := a
    either |= b
    differ := a
    differ ^= b
    return both.ToString() + " " + either.ToString() + " " + differ.ToString()
}

func CompoundOperatorsOnElements(): string {
    values := [12, 12, 12]
    values[0] &= 10
    values[1] |= 3
    values[2] %= 5
    list := new System.Collections.Generic.List<int>()
    list.Add(1)
    list[0] <<= 3
    return values[0].ToString() + " " + values[1].ToString() + " " + values[2].ToString() + " " + list[0].ToString()
}

// DELEGATE COMBINATION: `+=` is `Delegate.Combine` and `-=` is `Delegate.Remove`, on a local, a field
// and with a lambda written in place.
class Handlers {
    log: string = ""
    callback: Action? = null

    func Attach(): string {
        callback += () => {
            log += "a"
        }
        callback += () => {
            log += "b"
        }
        callback?.Invoke()
        return log
    }
}

func CombineDelegates(): string {
    log := new System.Text.StringBuilder()
    first: Action = () => {
        log.Append("1")
    }
    second: Action = () => {
        log.Append("2")
    }
    combined := first
    combined += second
    combined += () => {
        log.Append("3")
    }
    combined()
    combined -= second
    combined()
    return log.ToString()
}

// ISSUE #358: `string + non-string` and `string += non-string` concatenate, as in C#.
func ConcatenateValues(k: int, flag: bool, ratio: double, o: object?): string {
    label := "k=" + k
    label += ";" + flag
    label += ratio
    label += 'c'
    label += o
    return label + 1 + 2
}
