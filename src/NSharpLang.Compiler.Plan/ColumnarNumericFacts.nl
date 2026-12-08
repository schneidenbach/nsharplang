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
