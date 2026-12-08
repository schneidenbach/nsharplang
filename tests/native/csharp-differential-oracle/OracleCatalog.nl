namespace NSharpLang.CSharpDifferentialOracle.Tests

import System.Collections.Generic
import System.Text

func CSharpOracleHelpers(): string {
    sb := new StringBuilder()
    sb.AppendLine("public struct EqStruct {")
    sb.AppendLine("    public int Value;")
    sb.AppendLine("    public static bool operator ==(EqStruct a, EqStruct b) => a.Value == b.Value;")
    sb.AppendLine("    public static bool operator !=(EqStruct a, EqStruct b) => a.Value != b.Value;")
    sb.AppendLine("    public override bool Equals(object? obj) => obj is EqStruct other && Value == other.Value;")
    sb.AppendLine("    public override int GetHashCode() => Value;")
    sb.AppendLine("}")
    sb.AppendLine("")
    sb.AppendLine("public struct NeverEqStruct {")
    sb.AppendLine("    public int Value;")
    sb.AppendLine("    public static bool operator ==(NeverEqStruct a, NeverEqStruct b) => false;")
    sb.AppendLine("    public static bool operator !=(NeverEqStruct a, NeverEqStruct b) => true;")
    sb.AppendLine("    public override bool Equals(object? obj) => false;")
    sb.AppendLine("    public override int GetHashCode() => Value;")
    sb.AppendLine("}")
    sb.AppendLine("")
    sb.AppendLine("public class CustomBox {")
    sb.AppendLine("    public int Id;")
    sb.AppendLine("    public CustomBox(int id) { Id = id; }")
    sb.AppendLine("    public static bool operator ==(CustomBox? a, CustomBox? b) {")
    sb.AppendLine("        if (ReferenceEquals(a, b)) return true;")
    sb.AppendLine("        if (a is null || b is null) return false;")
    sb.AppendLine("        return a.Id == b.Id;")
    sb.AppendLine("    }")
    sb.AppendLine("    public static bool operator !=(CustomBox? a, CustomBox? b) => !(a == b);")
    sb.AppendLine("    public override bool Equals(object? obj) => obj is CustomBox other && Id == other.Id;")
    sb.AppendLine("    public override int GetHashCode() => Id;")
    sb.AppendLine("}")
    sb.AppendLine("")
    sb.AppendLine("public static class InPicker {")
    sb.AppendLine("    public static string Pick(in int value) => \"int:\" + value.ToString();")
    sb.AppendLine("    public static string Pick(in long value) => \"long:\" + value.ToString();")
    sb.AppendLine("    public static string PickRev(in long value) => \"long:\" + value.ToString();")
    sb.AppendLine("    public static string PickRev(in int value) => \"int:\" + value.ToString();")
    sb.AppendLine("}")
    sb.AppendLine("")
    sb.AppendLine("public static class MemoryCopyHelper {")
    sb.AppendLine("    public static unsafe void CopyBytes(Span<byte> dst, ReadOnlySpan<byte> src, int len) {")
    sb.AppendLine("        fixed (byte* s = src)")
    sb.AppendLine("        fixed (byte* d = dst) {")
    sb.AppendLine("            Buffer.MemoryCopy(s, d, dst.Length, len);")
    sb.AppendLine("        }")
    sb.AppendLine("    }")
    sb.AppendLine("}")
    return sb.ToString()
}

func NSharpOracleHelpers(): string {
    sb := new StringBuilder()
    sb.AppendLine("struct EqStruct {")
    sb.AppendLine("    Value: int")
    sb.AppendLine("    static func operator ==(a: EqStruct, b: EqStruct): bool => a.Value == b.Value")
    sb.AppendLine("    static func operator !=(a: EqStruct, b: EqStruct): bool => a.Value != b.Value")
    sb.AppendLine("}")
    sb.AppendLine("")
    sb.AppendLine("struct NeverEqStruct {")
    sb.AppendLine("    Value: int")
    sb.AppendLine("    static func operator ==(_a: NeverEqStruct, _b: NeverEqStruct): bool => false")
    sb.AppendLine("    static func operator !=(_a: NeverEqStruct, _b: NeverEqStruct): bool => true")
    sb.AppendLine("}")
    sb.AppendLine("")
    sb.AppendLine("class CustomBox {")
    sb.AppendLine("    Id: int")
    sb.AppendLine("    constructor(id: int) {")
    sb.AppendLine("        Id = id")
    sb.AppendLine("    }")
    sb.AppendLine("    static func operator ==(a: CustomBox?, b: CustomBox?): bool {")
    sb.AppendLine("        if object.ReferenceEquals(a, b) { return true }")
    sb.AppendLine("        if a == null || b == null { return false }")
    sb.AppendLine("        return a.Id == b.Id")
    sb.AppendLine("    }")
    sb.AppendLine("    static func operator !=(a: CustomBox?, b: CustomBox?): bool => !(a == b)")
    sb.AppendLine("}")
    sb.AppendLine("")
    sb.AppendLine("func PickIn(in value: int): string => \"int:\" + value.ToString()")
    sb.AppendLine("func PickIn(in value: long): string => \"long:\" + value.ToString()")
    sb.AppendLine("func PickInRev(in value: long): string => \"long:\" + value.ToString()")
    sb.AppendLine("func PickInRev(in value: int): string => \"int:\" + value.ToString()")
    sb.AppendLine("")
    sb.AppendLine("func CopyBytes(dst: Span<byte>, src: ReadOnlySpan<byte>, len: int) {")
    sb.AppendLine("    unsafe {")
    sb.AppendLine("        Buffer.MemoryCopy(src.ptr, dst.ptr, dst.Length, len)")
    sb.AppendLine("    }")
    sb.AppendLine("}")
    return sb.ToString()
}

func OracleCases(): List<OracleCase> {
    cases := new List<OracleCase>()

    // ─── 1. UNSIGNED & SIGNED INTEGER / FLOAT CASTS (#303, #477) ──────────────────────────────
    cases.Add(new OracleCase(
        "cast_signed_int_to_long",
        "casts",
        "Baseline signed int to long widening",
        "        int v = -42;\n        return ((long)v).ToString();",
        "    v := -42\n    return ((long)v).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_signed_int_to_double",
        "casts",
        "Baseline signed int to double conversion",
        "        int v = -42;\n        return ((double)v).ToString(\"R\", CultureInfo.InvariantCulture);",
        "    v := -42\n    return ((double)v).ToString(\"R\", CultureInfo.InvariantCulture)"
    ))
    cases.Add(new OracleCase(
        "cast_double_pos_to_int",
        "casts",
        "Baseline positive double truncation to int",
        "        double d = 42.9;\n        return ((int)d).ToString();",
        "    d := 42.9\n    return ((int)d).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_double_neg_to_int",
        "casts",
        "Baseline negative double truncation to int",
        "        double d = -42.9;\n        return ((int)d).ToString();",
        "    d := -42.9\n    return ((int)d).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_int_to_byte_trunc",
        "casts",
        "Baseline unchecked int-to-byte truncation",
        "        int v = 300;\n        return unchecked((byte)v).ToString();",
        "    v := 300\n    return unchecked((byte)v).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_int_to_sbyte_trunc",
        "casts",
        "Baseline unchecked int-to-sbyte truncation",
        "        int v = 200;\n        return unchecked((sbyte)v).ToString();",
        "    v := 200\n    return unchecked((sbyte)v).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_ushort_max_to_int",
        "casts",
        "Unsigned ushort.MaxValue zero-extension to int",
        "        ushort u = ushort.MaxValue;\n        return ((int)u).ToString();",
        "    u: ushort = ushort.MaxValue\n    return ((int)u).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_byte_200_to_double",
        "casts",
        "Unsigned byte to double conversion",
        "        byte b = 200;\n        return ((double)b).ToString(\"R\", CultureInfo.InvariantCulture);",
        "    b: byte = (byte)200\n    return ((double)b).ToString(\"R\", CultureInfo.InvariantCulture)"
    ))
    cases.Add(new OracleCase(
        "cast_uint_max_to_long",
        "casts",
        "(long)uint.MaxValue must zero-extend to 4294967295 (#303)",
        "        uint u = uint.MaxValue;\n        return ((long)u).ToString();",
        "    u: uint = uint.MaxValue\n    return ((long)u).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_uint_max_to_double",
        "casts",
        "(double)uint.MaxValue must use conv.r.un (#303)",
        "        uint u = uint.MaxValue;\n        return ((double)u).ToString(\"R\", CultureInfo.InvariantCulture);",
        "    u: uint = uint.MaxValue\n    return ((double)u).ToString(\"R\", CultureInfo.InvariantCulture)"
    ))
    cases.Add(new OracleCase(
        "cast_ulong_max_to_double",
        "casts",
        "(double)ulong.MaxValue must use conv.r.un (#303)",
        "        ulong u = ulong.MaxValue;\n        return ((double)u).ToString(\"R\", CultureInfo.InvariantCulture);",
        "    u: ulong = ulong.MaxValue\n    return ((double)u).ToString(\"R\", CultureInfo.InvariantCulture)"
    ))
    cases.Add(new OracleCase(
        "cast_double_large_to_ulong",
        "casts",
        "(ulong)9.3e18 above long.MaxValue must use conv.u8 (#303)",
        "        double d = 9.3e18;\n        return ((ulong)d).ToString();",
        "    d := 9.3e18\n    return ((ulong)d).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_neg1_var_to_ulong",
        "casts",
        "(ulong)(-1) via local int must sign-extend to ulong.MaxValue (#303)",
        "        int n = -1;\n        return ((ulong)n).ToString();",
        "    n := -1\n    return ((ulong)n).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_neg1_literal_to_ulong",
        "casts",
        "(ulong)(-1) direct literal cast (#303, #477)",
        "        return unchecked((ulong)(-1)).ToString();",
        "    return ((ulong)(-1)).ToString()"
    ))
    cases.Add(new OracleCase(
        "cast_neg1_literal_to_ulong_interp",
        "casts",
        "Interpolated $\"{(ulong)(-1)}\" (#477)",
        "        return $\"{unchecked((ulong)(-1))}\";",
        "    return $\"{(ulong)(-1)}\""
    ))
    cases.Add(new OracleCase(
        "cast_neg1_var_to_ulong_interp",
        "casts",
        "Interpolated $\"{(ulong)n}\" for n = -1 (#477)",
        "        int n = -1;\n        return $\"{(ulong)n}\";",
        "    n := -1\n    return $\"{(ulong)n}\""
    ))
    cases.Add(new OracleCase(
        "cast_neg1_var_to_uint",
        "casts",
        "(uint)(-1) yields uint.MaxValue",
        "        int n = -1;\n        return ((uint)n).ToString();",
        "    n := -1\n    return ((uint)n).ToString()"
    ))

    // ─── 2. CHECKED VS UNCHECKED ARITHMETIC & CASTS (#304, #476) ──────────────────────────────
    cases.Add(new OracleCase(
        "checked_int_add_overflow",
        "checked",
        "checked(int.MaxValue + 1) throws OverflowException",
        "        int a = int.MaxValue;\n        return checked(a + 1).ToString();",
        "    a := int.MaxValue\n    return checked(a + 1).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_int_sub_overflow",
        "checked",
        "checked(int.MinValue - 1) throws OverflowException",
        "        int a = int.MinValue;\n        return checked(a - 1).ToString();",
        "    a := int.MinValue\n    return checked(a - 1).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_int_mul_overflow",
        "checked",
        "checked(100000 * 100000) throws OverflowException",
        "        int a = 100000;\n        return checked(a * a).ToString();",
        "    a := 100000\n    return checked(a * a).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_int_neg_min_overflow",
        "checked",
        "checked(-int.MinValue) throws OverflowException (#476)",
        "        int a = int.MinValue;\n        return checked(-a).ToString();",
        "    a := int.MinValue\n    return checked(-a).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_long_neg_min_overflow",
        "checked",
        "checked(-long.MinValue) throws OverflowException (#476)",
        "        long a = long.MinValue;\n        return checked(-a).ToString();",
        "    a := long.MinValue\n    return checked(-a).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_long_plus_int_overflow",
        "checked",
        "checked(long.MaxValue + 1) mixed long + int (#476)",
        "        long a = long.MaxValue;\n        int b = 1;\n        return checked(a + b).ToString();",
        "    a := long.MaxValue\n    b := 1\n    return checked(a + b).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_long_sub_int_overflow",
        "checked",
        "checked(long.MinValue - 1) mixed long - int (#476)",
        "        long a = long.MinValue;\n        int b = 1;\n        return checked(a - b).ToString();",
        "    a := long.MinValue\n    b := 1\n    return checked(a - b).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_long_mul_int_overflow",
        "checked",
        "checked(long * int) overflow (#476)",
        "        long a = long.MaxValue / 2L + 1L;\n        int b = 2;\n        return checked(a * b).ToString();",
        "    a := long.MaxValue / 2L + 1L\n    b := 2\n    return checked(a * b).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_uint_add_overflow",
        "checked",
        "checked(uint.MaxValue + 1u) throws OverflowException",
        "        uint a = uint.MaxValue;\n        uint b = 1u;\n        return checked(a + b).ToString();",
        "    a: uint = uint.MaxValue\n    b: uint = 1u\n    return checked(a + b).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_uint_sub_underflow",
        "checked",
        "checked(0u - 1u) throws OverflowException",
        "        uint a = 0u;\n        uint b = 1u;\n        return checked(a - b).ToString();",
        "    a: uint = 0u\n    b: uint = 1u\n    return checked(a - b).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_cast_int_to_byte_overflow",
        "checked",
        "checked((byte)300) throws OverflowException (#304)",
        "        int v = 300;\n        return checked((byte)v).ToString();",
        "    v := 300\n    return checked((byte)v).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_cast_long_to_int_overflow",
        "checked",
        "checked((int)3000000000L) throws OverflowException (#304)",
        "        long v = 3000000000L;\n        return checked((int)v).ToString();",
        "    v := 3000000000L\n    return checked((int)v).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_cast_neg1_to_uint_overflow",
        "checked",
        "checked((uint)(-1)) throws OverflowException (#304)",
        "        int v = -1;\n        return checked((uint)v).ToString();",
        "    v := -1\n    return checked((uint)v).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_cast_neg1_to_ulong_overflow",
        "checked",
        "checked((ulong)(-1)) throws OverflowException (#304)",
        "        int v = -1;\n        return checked((ulong)v).ToString();",
        "    v := -1\n    return checked((ulong)v).ToString()"
    ))
    cases.Add(new OracleCase(
        "checked_cast_int_to_byte_in_range",
        "checked",
        "checked((byte)200) succeeds when in range",
        "        int v = 200;\n        return checked((byte)v).ToString();",
        "    v := 200\n    return checked((byte)v).ToString()"
    ))
    cases.Add(new OracleCase(
        "unchecked_int_add_wrap",
        "checked",
        "unchecked(int.MaxValue + 1) wraps to int.MinValue",
        "        int a = int.MaxValue;\n        return unchecked(a + 1).ToString();",
        "    a := int.MaxValue\n    return unchecked(a + 1).ToString()"
    ))
    cases.Add(new OracleCase(
        "unchecked_int_sub_wrap",
        "checked",
        "unchecked(int.MinValue - 1) wraps to int.MaxValue",
        "        int a = int.MinValue;\n        return unchecked(a - 1).ToString();",
        "    a := int.MinValue\n    return unchecked(a - 1).ToString()"
    ))
    cases.Add(new OracleCase(
        "unchecked_long_add_wrap",
        "checked",
        "unchecked(long.MaxValue + 1L) wraps to long.MinValue",
        "        long a = long.MaxValue;\n        return unchecked(a + 1L).ToString();",
        "    a := long.MaxValue\n    return unchecked(a + 1L).ToString()"
    ))

    // ─── 3. NaN & UNSIGNED COMPARISONS + RELATIONAL / LIST MATCH PATTERNS (#475) ─────────────
    cases.Add(new OracleCase(
        "nan_lt_expr",
        "patterns",
        "double.NaN < 5.0 is False",
        "        double d = double.NaN;\n        return (d < 5.0).ToString();",
        "    d := double.NaN\n    return (d < 5.0).ToString()"
    ))
    cases.Add(new OracleCase(
        "nan_le_expr",
        "patterns",
        "double.NaN <= 5.0 is False",
        "        double d = double.NaN;\n        return (d <= 5.0).ToString();",
        "    d := double.NaN\n    return (d <= 5.0).ToString()"
    ))
    cases.Add(new OracleCase(
        "nan_ge_expr",
        "patterns",
        "double.NaN >= 5.0 is False",
        "        double d = double.NaN;\n        return (d >= 5.0).ToString();",
        "    d := double.NaN\n    return (d >= 5.0).ToString()"
    ))
    cases.Add(new OracleCase(
        "nan_gt_expr",
        "patterns",
        "double.NaN > 5.0 is False",
        "        double d = double.NaN;\n        return (d > 5.0).ToString();",
        "    d := double.NaN\n    return (d > 5.0).ToString()"
    ))
    cases.Add(new OracleCase(
        "nan_ne_expr",
        "patterns",
        "double.NaN != double.NaN is True",
        "        double d = double.NaN;\n        double d2 = d;\n        return (d != d2).ToString();",
        "    d := double.NaN\n    d2 := d\n    return (d != d2).ToString()"
    ))
    cases.Add(new OracleCase(
        "nan_match_le",
        "patterns",
        "double.NaN must not match relational pattern <= 5.0 (#475)",
        "        double d = double.NaN;\n        return d switch { <= 5.0 => \"le\", _ => \"other\" };",
        "    d := double.NaN\n    return match d {\n        <= 5.0 => \"le\",\n        _ => \"other\"\n    }"
    ))
    cases.Add(new OracleCase(
        "nan_match_ge",
        "patterns",
        "double.NaN must not match relational pattern >= 5.0 (#475)",
        "        double d = double.NaN;\n        return d switch { >= 5.0 => \"ge\", _ => \"other\" };",
        "    d := double.NaN\n    return match d {\n        >= 5.0 => \"ge\",\n        _ => \"other\"\n    }"
    ))
    cases.Add(new OracleCase(
        "nan_match_lt",
        "patterns",
        "double.NaN must not match relational pattern < 5.0 (#475)",
        "        double d = double.NaN;\n        return d switch { < 5.0 => \"lt\", _ => \"other\" };",
        "    d := double.NaN\n    return match d {\n        < 5.0 => \"lt\",\n        _ => \"other\"\n    }"
    ))
    cases.Add(new OracleCase(
        "nan_match_gt",
        "patterns",
        "double.NaN must not match relational pattern > 5.0 (#475)",
        "        double d = double.NaN;\n        return d switch { > 5.0 => \"gt\", _ => \"other\" };",
        "    d := double.NaN\n    return match d {\n        > 5.0 => \"gt\",\n        _ => \"other\"\n    }"
    ))
    cases.Add(new OracleCase(
        "ulong_max_lt_expr",
        "patterns",
        "ulong.MaxValue < 10UL is False",
        "        ulong u = ulong.MaxValue;\n        return (u < 10UL).ToString();",
        "    u: ulong = ulong.MaxValue\n    return (u < 10UL).ToString()"
    ))
    cases.Add(new OracleCase(
        "ulong_max_gt_expr",
        "patterns",
        "ulong.MaxValue > 0UL is True",
        "        ulong u = ulong.MaxValue;\n        return (u > 0UL).ToString();",
        "    u: ulong = ulong.MaxValue\n    return (u > 0UL).ToString()"
    ))
    cases.Add(new OracleCase(
        "ulong_max_match_lt",
        "patterns",
        "ulong.MaxValue relational pattern < 10UL must use unsigned compare (#475)",
        "        ulong u = ulong.MaxValue;\n        return u switch { < 10UL => \"small\", _ => \"big\" };",
        "    u: ulong = ulong.MaxValue\n    return match u {\n        < 10UL => \"small\",\n        _ => \"big\"\n    }"
    ))
    cases.Add(new OracleCase(
        "ulong_max_match_gt",
        "patterns",
        "ulong.MaxValue relational pattern > 0UL must use unsigned compare (#475)",
        "        ulong u = ulong.MaxValue;\n        return u switch { > 0UL => \"pos\", _ => \"nonpos\" };",
        "    u: ulong = ulong.MaxValue\n    return match u {\n        > 0UL => \"pos\",\n        _ => \"nonpos\"\n    }"
    ))
    cases.Add(new OracleCase(
        "list_pattern_null_array",
        "patterns",
        "List pattern [1, 2] on null int[] must miss without throwing (#475)",
        "        int[][] slots = new int[1][];\n        int[] arr = slots[0];\n        return arr switch { [1, 2] => \"hit\", _ => \"miss\" };",
        "    slots := new int[][](1)\n    arr := slots[0]\n    return match arr {\n        [1, 2] => \"hit\",\n        _ => \"miss\"\n    }"
    ))
    cases.Add(new OracleCase(
        "list_pattern_matching_array",
        "patterns",
        "List pattern [1, 2] on matching int[] hits",
        "        int[] arr = new int[] { 1, 2 };\n        return arr switch { [1, 2] => \"hit\", _ => \"miss\" };",
        "    arr: int[] = [1, 2]\n    return match arr {\n        [1, 2] => \"hit\",\n        _ => \"miss\"\n    }"
    ))

    // ─── 4. LIFTED NULLABLE, INTERP ==, FLOAT, SHIFTS, IN/UNION, MEMORYCOPY, BYTE ENUM ────────
    cases.Add(new OracleCase(
        "lifted_nullable_struct_eq_both_null",
        "semantics",
        "Lifted (EqStruct?)null == (EqStruct?)null with custom operator == (#477)",
        "        EqStruct? a = null;\n        EqStruct? b = null;\n        return (a == b).ToString();",
        "    a: EqStruct? = null\n    b: EqStruct? = null\n    return (a == b).ToString()"
    ))
    cases.Add(new OracleCase(
        "lifted_nullable_never_eq_both_null",
        "semantics",
        "Lifted (NeverEqStruct?)null == (NeverEqStruct?)null must return True without calling operator == (#477)",
        "        NeverEqStruct? a = null;\n        NeverEqStruct? b = null;\n        return (a == b).ToString();",
        "    a: NeverEqStruct? = null\n    b: NeverEqStruct? = null\n    return (a == b).ToString()"
    ))
    cases.Add(new OracleCase(
        "lifted_nullable_struct_eq_one_null",
        "semantics",
        "Lifted (EqStruct?)null == (EqStruct?)default is False (#477)",
        "        EqStruct? a = null;\n        EqStruct? b = new EqStruct { Value = 0 };\n        return (a == b).ToString();",
        "    a: EqStruct? = null\n    b: EqStruct? = new EqStruct { Value: 0 }\n    return (a == b).ToString()"
    ))
    cases.Add(new OracleCase(
        "lifted_nullable_struct_eq_both_value",
        "semantics",
        "Lifted EqStruct? equal non-null values",
        "        EqStruct? a = new EqStruct { Value = 7 };\n        EqStruct? b = new EqStruct { Value = 7 };\n        return (a == b).ToString();",
        "    a: EqStruct? = new EqStruct { Value: 7 }\n    b: EqStruct? = new EqStruct { Value: 7 }\n    return (a == b).ToString()"
    ))
    cases.Add(new OracleCase(
        "class_custom_eq_direct",
        "semantics",
        "Direct box1 == box2 invokes custom class operator ==",
        "        CustomBox b1 = new CustomBox(7);\n        CustomBox b2 = new CustomBox(7);\n        return (b1 == b2).ToString();",
        "    b1 := new CustomBox(7)\n    b2 := new CustomBox(7)\n    return (b1 == b2).ToString()"
    ))
    cases.Add(new OracleCase(
        "class_custom_eq_interp",
        "semantics",
        "Interpolated $\"{box1 == box2}\" invokes custom class operator == (#477)",
        "        CustomBox b1 = new CustomBox(7);\n        CustomBox b2 = new CustomBox(7);\n        return $\"{b1 == b2}\";",
        "    b1 := new CustomBox(7)\n    b2 := new CustomBox(7)\n    return $\"{b1 == b2}\""
    ))
    cases.Add(new OracleCase(
        "float_double_rounding_bits",
        "semantics",
        "Float literal parsed directly without double-rounding (#482)",
        "        float f = 1.0000000596046447753906250000001f;\n        return BitConverter.SingleToInt32Bits(f).ToString();",
        "    f := 1.0000000596046447753906250000001f\n    return BitConverter.SingleToInt32Bits(f).ToString()"
    ))
    cases.Add(new OracleCase(
        "float_exact_halfway_bits",
        "semantics",
        "Baseline exact float literal bit representation",
        "        float f = 1.5f;\n        return BitConverter.SingleToInt32Bits(f).ToString();",
        "    f := 1.5f\n    return BitConverter.SingleToInt32Bits(f).ToString()"
    ))
    cases.Add(new OracleCase(
        "shift_int_const_32",
        "semantics",
        "1 << 32 masks shift count by 0x1F (#476)",
        "        return (1 << 32).ToString();",
        "    return (1 << 32).ToString()"
    ))
    cases.Add(new OracleCase(
        "shift_int_var_32",
        "semantics",
        "int x = 1; x << 32 masks shift count by 0x1F (#476)",
        "        int x = 1;\n        int s = 32;\n        return (x << s).ToString();",
        "    x := 1\n    s := 32\n    return (x << s).ToString()"
    ))
    cases.Add(new OracleCase(
        "shift_long_const_64",
        "semantics",
        "1L << 64 masks shift count by 0x3F (#476)",
        "        return (1L << 64).ToString();",
        "    return (1L << 64).ToString()"
    ))
    cases.Add(new OracleCase(
        "shift_long_var_64",
        "semantics",
        "long x = 1L; x << 64 masks shift count by 0x3F (#476)",
        "        long x = 1L;\n        int s = 64;\n        return (x << s).ToString();",
        "    x := 1L\n    s := 64\n    return (x << s).ToString()"
    ))
    cases.Add(new OracleCase(
        "shift_int_var_33",
        "semantics",
        "int x = 1; x << 33 masks shift count by 0x1F to 2 (#476)",
        "        int x = 1;\n        int s = 33;\n        return (x << s).ToString();",
        "    x := 1\n    s := 33\n    return (x << s).ToString()"
    ))
    cases.Add(new OracleCase(
        "shift_long_var_65",
        "semantics",
        "long x = 1L; x << 65 masks shift count by 0x3F to 2 (#476)",
        "        long x = 1L;\n        int s = 65;\n        return (x << s).ToString();",
        "    x := 1L\n    s := 65\n    return (x << s).ToString()"
    ))
    cases.Add(new OracleCase(
        "shift_int_neg1",
        "semantics",
        "int x = 1; x << -1 masks shift count by 0x1F to 31 (#476)",
        "        int x = 1;\n        int s = -1;\n        return (x << s).ToString();",
        "    x := 1\n    s := -1\n    return (x << s).ToString()"
    ))
    cases.Add(new OracleCase(
        "shift_long_neg1",
        "semantics",
        "long x = 1L; x << -1 masks shift count by 0x3F to 63 (#476)",
        "        long x = 1L;\n        int s = -1;\n        return (x << s).ToString();",
        "    x := 1L\n    s := -1\n    return (x << s).ToString()"
    ))
    cases.Add(new OracleCase(
        "in_overload_pick_int_vs_long",
        "semantics",
        "Pick(in int) vs Pick(in long) called with 42 picks int (#481)",
        "        return InPicker.Pick(42);",
        "    return PickIn(42)"
    ))
    cases.Add(new OracleCase(
        "in_overload_long_first_pick_int",
        "semantics",
        "Pick(in long) declared before Pick(in int) called with 42 still picks int (#481)",
        "        return InPicker.PickRev(42);",
        "    return PickInRev(42)"
    ))
    cases.Add(new OracleCase(
        "union_object_string_match_obj_first",
        "semantics",
        "Union<object, string> active string arm matched with object arm first (#469)",
        "        Union<object, string> u = new Union<object, string>(\"hello\");\n        return u.Match(o => \"obj:\" + o.ToString(), s => \"str:\" + s);",
        "    u := new Union<object, string>(\"hello\")\n    return match u {\n        object o => \"obj:\" + o.ToString(),\n        string s => \"str:\" + s\n    }"
    ))
    cases.Add(new OracleCase(
        "union_object_string_match_str_first",
        "semantics",
        "Union<object, string> active string arm matched with string arm first",
        "        Union<object, string> u = new Union<object, string>(\"hello\");\n        return u.Match(o => \"obj:\" + o.ToString(), s => \"str:\" + s);",
        "    u := new Union<object, string>(\"hello\")\n    return match u {\n        string s => \"str:\" + s,\n        object o => \"obj:\" + o.ToString()\n    }"
    ))
    cases.Add(new OracleCase(
        "byte_enum_cast_256_truncation",
        "semantics",
        "Byte-backed enum (JsonValueKind)256 truncates to 0 (#477, #478)",
        "        int n = 256;\n        JsonValueKind k = (JsonValueKind)n;\n        return ((int)k).ToString();",
        "    n := 256\n    k := (JsonValueKind)n\n    return ((int)k).ToString()"
    ))
    cases.Add(new OracleCase(
        "byte_enum_cast_257_truncation",
        "semantics",
        "Byte-backed enum (JsonValueKind)257 truncates to 1 (#477, #478)",
        "        int n = 257;\n        JsonValueKind k = (JsonValueKind)n;\n        return ((int)k).ToString();",
        "    n := 257\n    k := (JsonValueKind)n\n    return ((int)k).ToString()"
    ))
    cases.Add(new OracleCase(
        "byte_enum_cast_256_eq_undefined",
        "semantics",
        "Byte-backed enum (JsonValueKind)256 equals JsonValueKind.Undefined (#477, #478)",
        "        int n = 256;\n        return (((JsonValueKind)n) == JsonValueKind.Undefined).ToString();",
        "    n := 256\n    return (((JsonValueKind)n) == JsonValueKind.Undefined).ToString()"
    ))
    cases.Add(new OracleCase(
        "byte_enum_literal_256_tostring",
        "semantics",
        "Byte-backed enum literal (JsonValueKind)256 formats as Undefined (#477, #478)",
        "        return unchecked((JsonValueKind)256).ToString();",
        "    return ((JsonValueKind)256).ToString()"
    ))
    cases.Add(new OracleCase(
        "buffer_memory_copy_partial",
        "semantics",
        "Buffer.MemoryCopy partial copy preserves trailing destination bytes (#478)",
        "        byte[] src = new byte[] { 10, 20, 30, 40 };\n        byte[] dst = new byte[] { 99, 99, 99, 99 };\n        MemoryCopyHelper.CopyBytes(dst, src, 2);\n        return dst[0] + \",\" + dst[1] + \",\" + dst[2] + \",\" + dst[3];",
        "    src := new byte[](4)\n    src[0] = (byte)10\n    src[1] = (byte)20\n    src[2] = (byte)30\n    src[3] = (byte)40\n    dst := new byte[](4)\n    dst[0] = (byte)99\n    dst[1] = (byte)99\n    dst[2] = (byte)99\n    dst[3] = (byte)99\n    CopyBytes(dst, src, 2)\n    return dst[0].ToString() + \",\" + dst[1].ToString() + \",\" + dst[2].ToString() + \",\" + dst[3].ToString()"
    ))
    cases.Add(new OracleCase(
        "buffer_memory_copy_bytes",
        "semantics",
        "Buffer.MemoryCopy copies exact bytes between spans (#478)",
        "        byte[] src = new byte[] { 10, 20, 30, 40 };\n        byte[] dst = new byte[4];\n        MemoryCopyHelper.CopyBytes(dst, src, 4);\n        return dst[0] + \",\" + dst[1] + \",\" + dst[2] + \",\" + dst[3];",
        "    src := new byte[](4)\n    src[0] = (byte)10\n    src[1] = (byte)20\n    src[2] = (byte)30\n    src[3] = (byte)40\n    dst := new byte[](4)\n    CopyBytes(dst, src, 4)\n    return dst[0].ToString() + \",\" + dst[1].ToString() + \",\" + dst[2].ToString() + \",\" + dst[3].ToString()"
    ))
    cases.Add(new OracleCase(
        "buffer_memory_copy_overflow_throws",
        "semantics",
        "Buffer.MemoryCopy throws ArgumentOutOfRangeException when len > dst.Length (#478)",
        "        byte[] src = new byte[] { 1, 2, 3, 4, 5, 6, 7, 8 };\n        byte[] dst = new byte[4];\n        MemoryCopyHelper.CopyBytes(dst, src, 8);\n        return \"ok\";",
        "    src := new byte[](8)\n    dst := new byte[](4)\n    CopyBytes(dst, src, 8)\n    return \"ok\""
    ))

    return cases
}

// Empirically verified ledger of known C# vs N# runtime divergences.
// Every entry MUST currently diverge from C#; the moment a fix lands and N# matches C#,
// VerifyOracleLedger fails with a prompt to remove the resolved entry.
func KnownDivergences(): List<KnownDivergence> {
    known := new List<KnownDivergence>()

    // 1. Unsigned & signed integer / float casts (#303, #477)
    known.Add(new KnownDivergence("cast_uint_max_to_long", "#303", "(long)uint.MaxValue sign-extends to -1 instead of zero-extending to 4294967295"))
    known.Add(new KnownDivergence("cast_uint_max_to_double", "#303", "(double)uint.MaxValue emits signed conv.r8 (-1) instead of conv.r.un; conv.r8"))
    known.Add(new KnownDivergence("cast_ulong_max_to_double", "#303", "(double)ulong.MaxValue emits signed conv.r8 (-1) instead of conv.r.un; conv.r8"))
    known.Add(new KnownDivergence("cast_double_large_to_ulong", "#303", "(ulong)9.3e18 saturates to long.MaxValue instead of converting via conv.u8"))
    known.Add(new KnownDivergence("cast_neg1_var_to_ulong_interp", "#477", "Interpolated (ulong)n for n = -1 zero-extends to 4294967295 instead of 18446744073709551615"))

    // 2. Checked arithmetic & casts (#304, #476)
    known.Add(new KnownDivergence("checked_long_plus_int_overflow", "#476", "checked(long.MaxValue + int) misses add.ovf on mixed long + int and wraps"))
    known.Add(new KnownDivergence("checked_long_sub_int_overflow", "#476", "checked(long.MinValue - int) misses sub.ovf on mixed long - int and wraps"))
    known.Add(new KnownDivergence("checked_long_mul_int_overflow", "#476", "checked(long * int) misses mul.ovf on mixed long * int and wraps"))
    known.Add(new KnownDivergence("checked_cast_int_to_byte_overflow", "#304", "checked((byte)300) emits unchecked conv.u1 (44) instead of conv.ovf.u1"))
    known.Add(new KnownDivergence("checked_cast_long_to_int_overflow", "#304", "checked((int)3000000000L) emits unchecked conv.i4 instead of conv.ovf.i4"))
    known.Add(new KnownDivergence("checked_cast_neg1_to_uint_overflow", "#304", "checked((uint)(-1)) emits unchecked conv.u4 instead of conv.ovf.u4"))
    known.Add(new KnownDivergence("checked_cast_neg1_to_ulong_overflow", "#304", "checked((ulong)(-1)) emits unchecked conversion instead of conv.ovf.u8"))

    // 3. NaN & unsigned comparisons + relational / list match patterns (#475)
    known.Add(new KnownDivergence("nan_match_le", "#475", "Relational match pattern <= 5.0 erroneously matches double.NaN"))
    known.Add(new KnownDivergence("nan_match_ge", "#475", "Relational match pattern >= 5.0 erroneously matches double.NaN"))
    known.Add(new KnownDivergence("ulong_max_match_lt", "#475", "Relational match pattern < 10UL uses signed compare on ulong.MaxValue"))
    known.Add(new KnownDivergence("ulong_max_match_gt", "#475", "Relational match pattern > 0UL uses signed compare on ulong.MaxValue"))
    known.Add(new KnownDivergence("list_pattern_null_array", "#475", "List pattern [1, 2] on null array throws NullReferenceException instead of missing"))

    // 4. Lifted nullable, interpolation ==, float precision, Union match, byte enum, Buffer.MemoryCopy
    known.Add(new KnownDivergence("lifted_nullable_never_eq_both_null", "#477", "Lifted (NeverEqStruct?)null == (NeverEqStruct?)null calls operator == instead of returning True"))
    known.Add(new KnownDivergence("class_custom_eq_interp", "#477", "Interpolated b1 == b2 on class with custom operator == uses reference equality instead of op_Equality"))
    known.Add(new KnownDivergence("float_double_rounding_bits", "#482", "Float literal suffers double-rounding through double (1065353216 vs 1065353217)"))
    known.Add(new KnownDivergence("union_object_string_match_obj_first", "#469", "Union<object, string> active string arm matches earlier object arm via Is<object>()"))
    known.Add(new KnownDivergence("byte_enum_cast_256_eq_undefined", "#477/#478", "Casting int 256 to byte-backed JsonValueKind skips byte truncation before equality"))
    known.Add(new KnownDivergence("buffer_memory_copy_overflow_throws", "#478", "Buffer.MemoryCopy with len > dst.Length throws ArgumentException instead of ArgumentOutOfRangeException"))

    return known
}
