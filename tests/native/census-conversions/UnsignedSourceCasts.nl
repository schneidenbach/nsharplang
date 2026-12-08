namespace NSharpLang.CensusConversions.Tests

import System.Collections.Generic

// AN EXPLICIT CONVERSION OUT OF `uint` OR `ulong` READS THE SOURCE AS UNSIGNED (issue #303).
//
// The evaluation stack has no unsigned types: a `uint` travels as an int32 slot and a `ulong` as an
// int64 slot. The cast owners used to pick the `conv.*` opcode from the TARGET alone, so `conv.i8`
// sign-extended `4294967295u` to -1, `conv.r8` read a `ulong`'s high bit as a sign, and `conv.i8`
// saturated a `double` above 2^63 on its way to `ulong`. C# selects by the source's signedness too
// (`conv.u8`, `conv.r.un`), and so does every owner now: the cast expression, a planned cast
// fragment, and an annotated `foreach` element in an ordinary body and in an iterator body.
//
// The functions are compiled by the tip compiler and EXECUTED by the tests beside them, because
// the wrong opcode compiles cleanly and only the values tell it apart.

func UIntToLong(u: uint): long {
    return (long)u
}

func UIntToULong(u: uint): ulong {
    return (ulong)u
}

func UIntToDouble(u: uint): double {
    return (double)u
}

func UIntToFloat(u: uint): float {
    return (float)u
}

func ULongToDouble(u: ulong): double {
    return (double)u
}

func ULongToFloat(u: ulong): float {
    return (float)u
}

func ULongToLong(u: ulong): long {
    return (long)u
}

func DoubleToULong(d: double): ulong {
    return (ulong)d
}

func FloatToULong(f: float): ulong {
    return (ulong)f
}

func DoubleToLong(d: double): long {
    return (long)d
}

func IntToULong(n: int): ulong {
    return (ulong)n
}

func UShortToDouble(u: ushort): double {
    return (double)u
}

func ConstantUIntToLong(): long {
    return (long)4294967295u
}

func ConstantUIntToDouble(): double {
    return (double)4294967295u
}

func UIntElementsAsDouble(values: uint[]): double {
    total := 0.0
    for value: double in values {
        total = total + value
    }
    return total
}

func UIntElementsAsLong(values: uint[]): long {
    total := 0L
    for value: long in values {
        total = total + value
    }
    return total
}

func* UIntElementsAsDoubleSequence(values: uint[]): IEnumerable<double> {
    for value: double in values {
        yield value
    }
}

func* ULongElementsAsDoubleSequence(values: ulong[]): IEnumerable<double> {
    for value: double in values {
        yield value
    }
}

// Inside `checked(...)` a conversion that can lose the value throws, and the check reads an
// unsigned source as unsigned (`conv.ovf.*.un`).
func CheckedUIntToInt(u: uint): int {
    return checked((int)u)
}

func CheckedULongToLong(u: ulong): long {
    return checked((long)u)
}

func CheckedIntToUInt(n: int): uint {
    return checked((uint)n)
}

func CheckedIntToULong(n: int): ulong {
    return checked((ulong)n)
}

func CheckedIntToByte(n: int): byte {
    return checked((byte)n)
}

func CheckedDoubleToInt(d: double): int {
    return checked((int)d)
}

func CheckedUIntToLong(u: uint): long {
    return checked((long)u)
}

func CheckedUIntToULong(u: uint): ulong {
    return checked((ulong)u)
}

// A CAST INSIDE AN INTERPOLATION HOLE is the same conversion: the hole's cast goes through the one
// cast owner, so `{(double)u}` reads a uint's slot as unsigned rather than printing -1.
func InterpolatedUIntCasts(u: uint): string {
    return $"{(double)u}|{(long)u}|{(float)u}|{(ulong)u}|{(int)u}"
}

func InterpolatedULongCasts(ul: ulong): string {
    return $"{(double)ul}|{(float)ul}|{(long)ul}"
}

func InterpolatedSignedCasts(n: int, d: double): string {
    return $"{(uint)n}|{(ulong)n}|{(ulong)d}|{(short)n}"
}

class UnsignedHolder {
    u: uint

    constructor(u: uint) {
        this.u = u
    }

    func Describe(): string {
        return $"v={(long)u}"
    }
}
