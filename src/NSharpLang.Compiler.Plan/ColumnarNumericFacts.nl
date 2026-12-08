namespace NSharpLang.Compiler.Columnar

import System

class ColumnarNumericFacts {
    static func IsIntPromotable(t: Type): bool {
        return t == typeof(int) || t == typeof(char) || t == typeof(byte) || t == typeof(sbyte) || t == typeof(short) || t == typeof(ushort)
    }

    // THE IL-PRIMITIVE NUMERIC SCALARS: every type binary and unary numeric promotion is defined
    // over. `decimal` is numeric but not an IL primitive (its operators are `op_*` calls), and `bool`
    // is an IL primitive but not numeric, so neither is here.
    static func IsPrimitiveNumeric(t: Type): bool {
        return IsIntPromotable(t) || t == typeof(uint) || t == typeof(long) || t == typeof(ulong) || t == typeof(float) || t == typeof(double)
    }

    // The integral types whose values are never negative. Their widening zero-extends (`conv.u8`),
    // their conversion to floating point goes through `conv.r.un`, and their division, remainder,
    // right shift and ordering take the `.un` instruction forms.
    static func IsUnsignedIntegral(t: Type): bool {
        return t == typeof(byte) || t == typeof(ushort) || t == typeof(char) || t == typeof(uint) || t == typeof(ulong)
    }

    // ECMA-334 §10.2.3, THE IMPLICIT NUMERIC CONVERSIONS, in full. The analyzer admits every one of
    // these at an assignment, a return, an argument and an operand, so the emitter must be able to
    // produce each of them; a row missing here is a program `check` accepts and `build` refuses
    // (`l: long = u` with `u: uint`, `x: uint = s` with `s: ushort`). Identity is not a conversion
    // and answers false.
    static func IsImplicitNumericConversion(source: Type, target: Type): bool {
        if source == null || target == null || source == target {
            return false
        }
        if target == typeof(decimal) {
            return IsPrimitiveNumeric(source) && source != typeof(float) && source != typeof(double)
        }
        if target == typeof(double) {
            return IsPrimitiveNumeric(source)
        }
        if target == typeof(float) {
            return IsPrimitiveNumeric(source) && source != typeof(double)
        }
        if target == typeof(long) {
            return IsIntPromotable(source) || source == typeof(uint)
        }
        if target == typeof(ulong) {
            return source == typeof(byte) || source == typeof(ushort) || source == typeof(char) || source == typeof(uint)
        }
        if target == typeof(int) {
            return IsIntPromotable(source)
        }
        if target == typeof(uint) {
            return source == typeof(byte) || source == typeof(ushort) || source == typeof(char)
        }
        if target == typeof(short) {
            return source == typeof(sbyte) || source == typeof(byte)
        }
        if target == typeof(ushort) {
            return source == typeof(byte) || source == typeof(char)
        }
        return false
    }

    // ECMA-334 §12.4.7.3, BINARY NUMERIC PROMOTION, over the IL-primitive scalars: the ONE type an
    // arithmetic, bitwise or comparison operator over this pair runs in. It is the analyzer's
    // `WiderType` read on CLR types, row for row: everything narrower than `int` promotes to `int`,
    // `uint` against a signed type meets it in `long`, and `ulong` against a signed type has no
    // common type at all (the analyzer reports NL202 for that pair, so it never reaches emission).
    static func TrySelectBinaryPromotion(left: Type, right: Type, out common: Type): bool {
        common = null
        if !IsPrimitiveNumeric(left) || !IsPrimitiveNumeric(right) {
            return false
        }
        if left == typeof(double) || right == typeof(double) {
            common = typeof(double)
            return true
        }
        if left == typeof(float) || right == typeof(float) {
            common = typeof(float)
            return true
        }
        if left == typeof(ulong) || right == typeof(ulong) {
            other := left == typeof(ulong) ? right : left
            if !IsUnsignedIntegral(other) {
                return false
            }
            common = typeof(ulong)
            return true
        }
        if left == typeof(long) || right == typeof(long) {
            common = typeof(long)
            return true
        }
        if left == typeof(uint) || right == typeof(uint) {
            other := left == typeof(uint) ? right : left
            common = IsUnsignedIntegral(other) ? typeof(uint) : typeof(long)
            return true
        }
        common = typeof(int)
        return true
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
        return BitwiseEnumUnderlyingType(t) != null
    }

    // The underlying integral type of an enum `IsBitwiseEnum` admits, or null for anything else. The
    // enum operators C# defines beyond the bitwise three -- ordering, `E + U`, `E - U` and `E - E` --
    // are all defined over this type: ordering is signed or unsigned as IT is, and the arithmetic
    // wraps (or, checked, overflows) at ITS width, not at the width of the Int32 stack slot.
    static func BitwiseEnumUnderlyingType(t: Type): Type? {
        if t == null {
            return null
        }

        isEnum := false
        try {
            isEnum = t.IsEnum
        } catch ex: NotSupportedException {
            return null
        } catch ex: NotImplementedException {
            return null
        }

        if !isEnum {
            return null
        }

        underlying: Type? = null
        try {
            underlying = t.GetEnumUnderlyingType()
        } catch ex: NotSupportedException {
            return null
        } catch ex: NotImplementedException {
            return null
        }

        if underlying == null {
            return null
        }

        if IsIntPromotable(underlying) || underlying == typeof(long) || underlying == typeof(ulong) || underlying == typeof(uint) {
            return underlying
        }
        return null
    }
}
