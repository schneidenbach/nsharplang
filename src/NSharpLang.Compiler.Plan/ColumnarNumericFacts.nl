namespace NSharpLang.Compiler.Columnar

import System

class ColumnarNumericFacts {
    static func IsIntPromotable(t: Type): bool {
        return t == typeof(int) || t == typeof(char) || t == typeof(byte) || t == typeof(sbyte) || t == typeof(short) || t == typeof(ushort)
    }

    static func IsCastableScalar(t: Type): bool {
        return t == typeof(int) || t == typeof(long) || t == typeof(char) || t == typeof(double) || t == typeof(float) || t == typeof(byte) || t == typeof(sbyte) || t == typeof(short) || t == typeof(ushort) || t == typeof(uint) || t == typeof(ulong) || t == typeof(decimal)
    }

    // THE SOURCE'S SIGNEDNESS PICKS THE OPCODE, NOT ONLY THE TARGET. The evaluation stack has no
    // unsigned types: a `uint` is an int32 slot and a `ulong` an int64 slot, so `conv.r8` and
    // `conv.i8` read their high bit as a sign and `(double)4294967295u` came out as -1. C# (and
    // Roslyn's conversion emitter) selects by source signedness; every owner that lowers a numeric
    // conversion asks these questions so the cast expression, a planned cast fragment and an
    // annotated `foreach` element all convert identically.
    //
    // A uint or ulong read as a floating type goes through `conv.r.un` first, which reads the slot
    // as unsigned; the float/double conversion after it then only rounds. The smaller unsigned
    // types (byte, ushort, char) are already zero-extended into a non-negative int32 and need nothing.
    static func NeedsUnsignedToFloating(source: Type, target: Type): bool {
        return (source == typeof(uint) || source == typeof(ulong)) && (target == typeof(double) || target == typeof(float))
    }

    // Whether a conversion to a 64-bit integer must ZERO-extend (`conv.u8`) rather than sign-extend
    // (`conv.i8`): a `uint` source widens by zero extension to either `long` or `ulong`, and a
    // floating source converts to `ulong` as an unsigned magnitude (`conv.u8` on a float reads the
    // full 0..2^64 range, where `conv.i8` saturates at 2^63 - 1).
    static func ConvertsToInt64Unsigned(source: Type, target: Type): bool {
        if target != typeof(long) && target != typeof(ulong) {
            return false
        }
        if source == typeof(uint) {
            return true
        }
        return target == typeof(ulong) && (source == typeof(double) || source == typeof(float))
    }

    // THE CHECKED CONVERSIONS (`checked((int)u)`). A conversion to an integral target that cannot
    // hold every value of the source is `conv.ovf.<target>` — `.un` when the source is an unsigned
    // integral, because the check has to read the slot the way the source means it — and throws
    // `OverflowException` instead of truncating. A conversion whose target holds the whole source
    // range (`int` to `long`, `uint` to `ulong`) cannot overflow and keeps its unchecked opcode, and
    // a conversion to a floating target never checks. That is C#'s rule (§12.8.20) and Roslyn's IL.
    static func CheckedConversionCanOverflow(source: Type, target: Type): bool {
        if !IsIntegral(target) || source == target {
            return false
        }
        if source == typeof(double) || source == typeof(float) {
            return true
        }
        if !IsIntegral(source) {
            return false
        }
        sourceBits := IntegralBits(source)
        targetBits := IntegralBits(target)
        if IsUnsignedIntegral(source) {
            // An unsigned range fits an unsigned target as wide, or a signed target strictly wider.
            return IsUnsignedIntegral(target) ? targetBits < sourceBits : targetBits <= sourceBits
        }
        // A signed source never fits an unsigned target (its negatives), and fits a signed one as wide.
        return IsUnsignedIntegral(target) || targetBits < sourceBits
    }

    static func IsIntegral(t: Type): bool {
        return IntegralBits(t) > 0
    }

    static func IsUnsignedIntegral(t: Type): bool {
        return t == typeof(byte) || t == typeof(ushort) || t == typeof(char) || t == typeof(uint) || t == typeof(ulong)
    }

    static func IntegralBits(t: Type): int {
        if t == typeof(sbyte) || t == typeof(byte) {
            return 8
        }
        if t == typeof(short) || t == typeof(ushort) || t == typeof(char) {
            return 16
        }
        if t == typeof(int) || t == typeof(uint) {
            return 32
        }
        if t == typeof(long) || t == typeof(ulong) {
            return 64
        }
        return 0
    }

    // Whether a type is an enum the bitwise family (and/or/xor) may run over.
    //
    // The CLR carries an enum on the evaluation stack as its UNDERLYING integral type, so a bitwise
    // operator over one enum is that underlying type's own opcode with no conversion. What makes an
    // enum different from another row in the promotable table is the RESULT TYPE: the operation
    // keeps the ENUM (`Public | Instance` is a `BindingFlags`, not an `int`), while an
    // int-promotable pair promotes to `int`.
    //
    // The admitted underlying set is EXACTLY the set the family already runs over plain operands, so
    // an enum never reaches an opcode a value of its underlying type could not. A string-backed
    // source enum is not a CLR enum and is refused; so is a builder-backed type that cannot answer
    // either question, which leaves it exactly where it was before this rule existed.
    //
    // This is stated ONCE because both the planner that selects the opcode and the executor that
    // validates the resulting stack shape must agree on it.
    static func IsBitwiseEnum(t: Type): bool {
        if t == null {
            return false
        }

        isEnum := false
        try {
            isEnum = t.IsEnum
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }

        if !isEnum {
            return false
        }

        underlying: Type? = null
        try {
            underlying = t.GetEnumUnderlyingType()
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }

        if underlying == null {
            return false
        }

        return IsIntPromotable(underlying) || underlying == typeof(long) || underlying == typeof(ulong) || underlying == typeof(uint)
    }
}
