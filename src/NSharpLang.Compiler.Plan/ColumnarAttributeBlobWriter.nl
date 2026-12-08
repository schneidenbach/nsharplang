namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Globalization
import System.Reflection
import System.Reflection.Emit
import System.Text
import NSharpLang.Compiler

// ONE NAMED ARGUMENT, RESOLVED. The blob writes a named argument as a member KIND, the member's own
// type, its name and the value — so the binder must have decided which member it is before a single
// byte is written, and that decision is carried here rather than re-made inside the writer.
class ColumnarAttributeNamedArgument {
    Name: string
    MemberType: Type
    IsField: bool
    Value: ColumnarAttributeArgumentNode

    constructor(name: string, memberType: Type, isField: bool, value: ColumnarAttributeArgumentNode) {
        Name = name
        MemberType = memberType
        IsField = isField
        Value = value
    }
}

// THE CUSTOM-ATTRIBUTE BLOB FOR AN ARBITRARY ARGUMENT LIST (ECMA-335 II.23.3).
//
// `ColumnarAttributeBlobs` writes the three blobs the compiler synthesizes for itself, where both
// the constructor and the values are known at the call site. This writes the blob a USER wrote, where
// neither is: the values arrive as argument syntax and the types arrive from the constructor the
// binder chose, and the encoding of a value depends entirely on the type it is filling. `1` is one
// byte in a `byte` parameter and eight in a `long` one; `Colors.Red | Colors.Blue` is an integer of
// the enum's underlying width; `typeof(int)` is a STRING; and an `object` parameter carries the
// value's own type in front of it.
//
// EVERY FAILURE IS A REFUSAL, NEVER A GUESS. A value this writer cannot encode against the type it
// was handed answers false and the attribute is declined as a whole, because a blob that is half
// right is metadata that says something the source did not.
class ColumnarAttributeBlobWriter {
    resolution: ColumnarSemanticTypeResolution

    constructor(typeResolution: ColumnarSemanticTypeResolution) {
        resolution = typeResolution
    }

    // ELEMENT TYPE CODES. Named here once rather than spelled as integers at the twelve places that
    // write them, because a wrong code produces metadata that loads and reads back as a different
    // value rather than an error anyone would see.
    static BooleanCode: int => 2
    static CharCode: int => 3
    static SByteCode: int => 4
    static ByteCode: int => 5
    static Int16Code: int => 6
    static UInt16Code: int => 7
    static Int32Code: int => 8
    static UInt32Code: int => 9
    static Int64Code: int => 10
    static UInt64Code: int => 11
    static SingleCode: int => 12
    static DoubleCode: int => 13
    static StringCode: int => 14
    static SzArrayCode: int => 29
    static TypeCode: int => 80
    static BoxedCode: int => 81
    static FieldCode: int => 83
    static PropertyCode: int => 84
    static EnumCode: int => 85

    func TryWriteBlob(fixedArguments: List<ColumnarAttributeArgumentNode>, parameterTypes: Type[], namedArguments: List<ColumnarAttributeNamedArgument>, out blob: byte[]): bool {
        blob = Array.Empty<byte>()
        if fixedArguments.Count != parameterTypes.Length {
            return false
        }

        bytes := new List<byte>()
        ColumnarAttributeBlobs.WritePrologue(bytes)
        index := 0
        while index < fixedArguments.Count {
            if !TryWriteValue(bytes, fixedArguments[index], parameterTypes[index]) {
                return false
            }

            index = index + 1
        }

        ColumnarAttributeBlobs.WriteNamedArgumentCount(bytes, namedArguments.Count)
        for named in namedArguments {
            ColumnarAttributeBlobs.Append(bytes, named.IsField ? ColumnarAttributeBlobWriter.FieldCode : ColumnarAttributeBlobWriter.PropertyCode)
            if !TryWriteMemberTypeCode(bytes, named.MemberType) {
                return false
            }

            ColumnarAttributeBlobs.WriteSerString(bytes, named.Name)
            if !TryWriteValue(bytes, named.Value, named.MemberType) {
                return false
            }
        }

        blob = bytes.ToArray()
        return true
    }

    // ONE VALUE, AGAINST THE TYPE IT FILLS. The seven arms are the seven shapes attribute metadata
    // admits and they are asked in the order that makes each one decidable: `object` first because it
    // is the only arm that must look at the VALUE to choose an encoding, then array, then the two
    // reference shapes, then enum, and only then the primitives.
    func TryWriteValue(bytes: List<byte>, node: ColumnarAttributeArgumentNode, targetType: Type): bool {
        if IsObjectType(targetType) {
            return TryWriteBoxedValue(bytes, node)
        }

        if targetType.IsArray {
            return TryWriteArrayValue(bytes, node, targetType)
        }

        if IsTypeHandleType(targetType) {
            return TryWriteTypeValue(bytes, node)
        }

        if IsStringType(targetType) {
            return TryWriteStringValue(bytes, node)
        }

        if IsEnumType(targetType) {
            underlying: Type = targetType
            if !TryGetEnumUnderlyingType(targetType, out underlying) {
                return false
            }

            naturalType: Type = underlying
            if !TryGetNaturalType(node, out naturalType) {
                return false
            }
            if naturalType.FullName != targetType.FullName && naturalType.FullName != underlying.FullName {
                return false
            }
            bits := 0L
            if !TryEvaluateInteger(node, out bits) {
                return false
            }
            WriteIntegerBytes(bytes, bits, IntegerWidth(underlying.FullName ?? ""))
            return true
        }

        if IsUnbakedBuilderType(targetType) {
            return false
        }

        return TryWritePrimitiveValue(bytes, node, targetType)
    }

    // AN `object` PARAMETER CARRIES THE VALUE'S OWN TYPE IN FRONT OF THE VALUE (II.23.3: "if the
    // parameter kind is System.Object, the value is preceded by the FieldOrPropType of its actual
    // type"), so the value has to be classified before it can be written. THE `ELEMENT_TYPE_BOXED`
    // BYTE IS NOT WRITTEN HERE — 0x51 is a FieldOrPropType, the answer to "what type is this NAMED
    // member", not a prefix on the value; writing it made every reader raise
    // `CustomAttributeFormatException`. A `null` has no type and is written as a null STRING, which is
    // what the C# compiler writes and what every `CustomAttributeData` reader decodes as `null`.
    func TryWriteBoxedValue(bytes: List<byte>, node: ColumnarAttributeArgumentNode): bool {
        if node.Kind == ColumnarAttributeArgumentKind.NullLiteral {
            ColumnarAttributeBlobs.Append(bytes, ColumnarAttributeBlobWriter.StringCode)
            ColumnarAttributeBlobs.WriteSerString(bytes, null)
            return true
        }

        naturalType: Type = typeof(object)
        if !TryGetNaturalType(node, out naturalType) || IsObjectType(naturalType) {
            return false
        }

        if !TryWriteMemberTypeCode(bytes, naturalType) {
            return false
        }

        return TryWriteValue(bytes, node, naturalType)
    }

    func TryWriteArrayValue(bytes: List<byte>, node: ColumnarAttributeArgumentNode, arrayType: Type): bool {
        elementCandidate := arrayType.GetElementType()
        if elementCandidate == null {
            return false
        }

        elementType: Type = elementCandidate
        if node.Kind == ColumnarAttributeArgumentKind.NullLiteral {
            // A null array is encoded with the sentinel length 0xFFFFFFFF.
            ColumnarAttributeBlobs.WriteUInt32(bytes, -1)
            return true
        }

        if node.Kind != ColumnarAttributeArgumentKind.ArrayLiteral {
            return false
        }

        ColumnarAttributeBlobs.WriteUInt32(bytes, node.Children.Count)
        for element in node.Children {
            if !TryWriteValue(bytes, element, elementType) {
                return false
            }
        }

        return true
    }

    // A `Type` ARGUMENT IS A STRING IN METADATA — the type's name, not a handle — and the name is
    // assembly-qualified for everything the emitted assembly does not itself define. A type being
    // BUILT has no assembly-qualified name to ask for, and needs none: an unqualified name resolves
    // against the attribute's own assembly first.
    func TryWriteTypeValue(bytes: List<byte>, node: ColumnarAttributeArgumentNode): bool {
        if node.Kind == ColumnarAttributeArgumentKind.NullLiteral {
            ColumnarAttributeBlobs.WriteSerString(bytes, null)
            return true
        }

        if node.Kind != ColumnarAttributeArgumentKind.TypeOf {
            return false
        }

        operandType: Type = typeof(object)
        if !TryResolveWrittenType(node.Text, out operandType) {
            return false
        }

        typeName := ""
        if !TryGetMetadataTypeName(operandType, out typeName) {
            return false
        }

        ColumnarAttributeBlobs.WriteSerString(bytes, typeName)
        return true
    }

    func TryWriteStringValue(bytes: List<byte>, node: ColumnarAttributeArgumentNode): bool {
        if node.Kind == ColumnarAttributeArgumentKind.NullLiteral {
            ColumnarAttributeBlobs.WriteSerString(bytes, null)
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.StringLiteral {
            ColumnarAttributeBlobs.WriteSerString(bytes, node.Text)
            return true
        }

        constantValue: object? = null
        if TryReadConstant(node, out constantValue) {
            text := constantValue as string
            if text != null || constantValue == null {
                ColumnarAttributeBlobs.WriteSerString(bytes, text)
                return true
            }
        }

        return false
    }

    func TryWritePrimitiveValue(bytes: List<byte>, node: ColumnarAttributeArgumentNode, targetType: Type): bool {
        fullName := targetType.FullName
        if fullName == null {
            return false
        }

        if fullName == "System.Boolean" {
            value := false
            if !TryEvaluateBool(node, out value) {
                return false
            }

            ColumnarAttributeBlobs.Append(bytes, value ? 1 : 0)
            return true
        }

        naturalType: Type = targetType
        if !TryGetNaturalType(node, out naturalType) {
            return false
        }
        naturalName := naturalType.FullName
        if fullName == "System.Single" {
            if naturalName != fullName && !AnalyzerAttributeValidator.IsIntegralClrType(naturalType) {
                return false
            }
            single := 0.0
            if !TryEvaluateFloating(node, out single) {
                return false
            }

            WriteIntegerBytes(bytes, (long)BitConverter.SingleToInt32Bits((float)single), 4)
            return true
        }

        if fullName == "System.Double" {
            if naturalName != fullName && naturalName != "System.Single" && !AnalyzerAttributeValidator.IsIntegralClrType(naturalType) {
                return false
            }
            value := 0.0
            if !TryEvaluateFloating(node, out value) {
                return false
            }

            WriteIntegerBytes(bytes, BitConverter.DoubleToInt64Bits(value), 8)
            return true
        }

        width := IntegerWidth(fullName)
        if width == 0 || !AnalyzerAttributeValidator.IsIntegralClrType(naturalType) {
            return false
        }

        bits := 0L
        if !TryEvaluateInteger(node, out bits) {
            return false
        }

        negative := bits < 0L && naturalName != "System.UInt64"
        magnitude := negative ? 0UL - (ulong)bits : (ulong)bits
        if !AnalyzerAttributeValidator.ConstantFitsNumericType(targetType, magnitude, negative) {
            return false
        }

        WriteIntegerBytes(bytes, bits, width)
        return true
    }

    // THE BYTE WIDTH OF AN INTEGRAL TYPE, or zero for anything that is not one. `char` is here
    // because its metadata encoding is a two-byte integer, not because it is a number.
    static func IntegerWidth(fullName: string): int {
        if fullName == "System.SByte" || fullName == "System.Byte" {
            return 1
        }

        if fullName == "System.Int16" || fullName == "System.UInt16" || fullName == "System.Char" {
            return 2
        }

        if fullName == "System.Int32" || fullName == "System.UInt32" {
            return 4
        }

        if fullName == "System.Int64" || fullName == "System.UInt64" {
            return 8
        }

        return 0
    }

    // LITTLE-ENDIAN, AND THE MASK RATHER THAN THE SHIFT'S SIGN DECIDES EACH BYTE, so a negative value
    // writes its two's-complement pattern at every width without a separate signed path.
    static func WriteIntegerBytes(bytes: List<byte>, bits: long, byteCount: int) {
        value := bits
        index := 0
        while index < byteCount {
            ColumnarAttributeBlobs.Append(bytes, (int)(value & 255L))
            value = value >> 8
            index = index + 1
        }
    }

    // THE TYPE CODE THAT PRECEDES A NAMED ARGUMENT'S NAME, and the same codes an `object`-typed
    // argument writes in front of its value. An enum carries its TYPE NAME, which is why this cannot
    // be a lookup table over primitives alone.
    func TryWriteMemberTypeCode(bytes: List<byte>, memberType: Type): bool {
        if memberType.IsArray {
            elementCandidate := memberType.GetElementType()
            if elementCandidate == null {
                return false
            }

            ColumnarAttributeBlobs.Append(bytes, ColumnarAttributeBlobWriter.SzArrayCode)
            elementType: Type = elementCandidate
            return TryWriteMemberTypeCode(bytes, elementType)
        }

        if IsEnumType(memberType) {
            typeName := ""
            if !TryGetMetadataTypeName(memberType, out typeName) {
                return false
            }

            ColumnarAttributeBlobs.Append(bytes, ColumnarAttributeBlobWriter.EnumCode)
            ColumnarAttributeBlobs.WriteSerString(bytes, typeName)
            return true
        }

        if IsTypeHandleType(memberType) {
            ColumnarAttributeBlobs.Append(bytes, ColumnarAttributeBlobWriter.TypeCode)
            return true
        }

        if IsObjectType(memberType) {
            ColumnarAttributeBlobs.Append(bytes, ColumnarAttributeBlobWriter.BoxedCode)
            return true
        }

        code := PrimitiveTypeCode(memberType.FullName)
        if code == 0 {
            return false
        }

        ColumnarAttributeBlobs.Append(bytes, code)
        return true
    }

    static func PrimitiveTypeCode(fullName: string?): int {
        if fullName == null {
            return 0
        }

        if fullName == "System.Boolean" {
            return ColumnarAttributeBlobWriter.BooleanCode
        }
        if fullName == "System.Char" {
            return ColumnarAttributeBlobWriter.CharCode
        }
        if fullName == "System.SByte" {
            return ColumnarAttributeBlobWriter.SByteCode
        }
        if fullName == "System.Byte" {
            return ColumnarAttributeBlobWriter.ByteCode
        }
        if fullName == "System.Int16" {
            return ColumnarAttributeBlobWriter.Int16Code
        }
        if fullName == "System.UInt16" {
            return ColumnarAttributeBlobWriter.UInt16Code
        }
        if fullName == "System.Int32" {
            return ColumnarAttributeBlobWriter.Int32Code
        }
        if fullName == "System.UInt32" {
            return ColumnarAttributeBlobWriter.UInt32Code
        }
        if fullName == "System.Int64" {
            return ColumnarAttributeBlobWriter.Int64Code
        }
        if fullName == "System.UInt64" {
            return ColumnarAttributeBlobWriter.UInt64Code
        }
        if fullName == "System.Single" {
            return ColumnarAttributeBlobWriter.SingleCode
        }
        if fullName == "System.Double" {
            return ColumnarAttributeBlobWriter.DoubleCode
        }
        if fullName == "System.String" {
            return ColumnarAttributeBlobWriter.StringCode
        }

        return 0
    }

    // ------------------------------------------------------------------------------------------
    // EVALUATION. The three value families an argument can reduce to, each asked only by the arm
    // whose target type wants it — a `bool` parameter never asks the integer question, so `1` in a
    // `bool` parameter is a refusal rather than `true`.
    // ------------------------------------------------------------------------------------------

    func TryEvaluateBool(node: ColumnarAttributeArgumentNode, out value: bool): bool {
        value = false
        if node.Kind == ColumnarAttributeArgumentKind.BoolLiteral {
            value = node.Text == "true"
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.LogicalNot {
            operand := false
            if !TryEvaluateBool(node.Children[0], out operand) {
                return false
            }

            value = !operand
            return true
        }

        constantValue: object? = null
        if TryReadConstant(node, out constantValue) && constantValue != null && typeof(bool).IsInstanceOfType(constantValue) {
            value = Convert.ToBoolean(constantValue)
            return true
        }

        return false
    }

    func TryEvaluateSingle(node: ColumnarAttributeArgumentNode, out value: float): bool {
        value = 0.0f
        if node.Kind == ColumnarAttributeArgumentKind.FloatLiteral {
            return TryParseSingleLiteral(node.Text, out value)
        }

        if node.Kind == ColumnarAttributeArgumentKind.Negate {
            operand := 0.0f
            if !TryEvaluateSingle(node.Children[0], out operand) {
                return false
            }

            value = 0.0f - operand
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.IntLiteral {
            bits := 0L
            if !TryEvaluateInteger(node, out bits) {
                return false
            }

            value = (float)bits
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.MemberPath {
            constantValue: object? = null
            if TryResolveConstantMember(node.Text, out constantValue) && constantValue != null {
                boxedValue := constantValue as object
                if typeof(float).IsInstanceOfType(boxedValue) {
                    value = Convert.ToSingle(boxedValue)
                    return true
                }
                if typeof(double).IsInstanceOfType(boxedValue) {
                    value = (float)Convert.ToDouble(boxedValue)
                    return true
                }
            }
        }

        return false
    }

    static func TryParseSingleLiteral(text: string, out value: float): bool {
        value = 0.0f
        if text.Length == 0 {
            return false
        }

        last := text[text.Length - 1]
        if last == 'm' || last == 'M' {
            return false
        }

        body := text
        if last == 'f' || last == 'F' || last == 'd' || last == 'D' {
            body = body.Substring(0, body.Length - 1)
        }

        body = body.Replace("_", "")
        return Single.TryParse(body, CultureInfo.InvariantCulture, out value)
    }

    func TryEvaluateFloating(node: ColumnarAttributeArgumentNode, out value: double): bool {
        value = 0.0
        if node.Kind == ColumnarAttributeArgumentKind.FloatLiteral {
            return TryParseFloatingLiteral(node.Text, out value)
        }

        if node.Kind == ColumnarAttributeArgumentKind.Negate {
            operand := 0.0
            if !TryEvaluateFloating(node.Children[0], out operand) {
                return false
            }

            value = -operand
            return true
        }

        constantValue: object? = null
        if TryReadConstant(node, out constantValue) && constantValue != null {
            if typeof(double).IsInstanceOfType(constantValue) || typeof(float).IsInstanceOfType(constantValue) {
                value = Convert.ToDouble(constantValue)
                return true
            }
        }

        naturalType: Type = typeof(object)
        bits := 0L
        if !TryGetNaturalType(node, out naturalType) || !TryEvaluateInteger(node, out bits) {
            return false
        }

        if naturalType.FullName == "System.UInt64" {
            unsignedValue := (ulong)bits
            value = Convert.ToDouble(unsignedValue)
        } else {
            value = (double)bits
        }
        return true
    }

    // `f`/`F`/`d`/`D` suffixes and digit separators are the literal's spelling, not its value. `m` is
    // refused: a decimal is not a metadata constant at all.
    static func TryParseFloatingLiteral(text: string, out value: double): bool {
        value = 0.0
        if text.Length == 0 {
            return false
        }

        last := text[text.Length - 1]
        if last == 'm' || last == 'M' {
            return false
        }

        body := text
        if last == 'f' || last == 'F' || last == 'd' || last == 'D' {
            body = body.Substring(0, body.Length - 1)
        }

        body = body.Replace("_", "")
        if last == 'f' || last == 'F' {
            singleValue: float = 0.0f
            if !Single.TryParse(body, CultureInfo.InvariantCulture, out singleValue) {
                return false
            }
            value = (double)singleValue
            return true
        }
        return Double.TryParse(body, CultureInfo.InvariantCulture, out value)
    }

    // THE 64-BIT TWO'S-COMPLEMENT PATTERN AN INTEGER EXPRESSION REDUCES TO. Every integral target
    // width takes its low bytes from this one value, which is what makes `Colors.Red | Colors.Blue`
    // and `1 | 2` the same computation over two different enum widths.
    func TryEvaluateInteger(node: ColumnarAttributeArgumentNode, out bits: long): bool {
        bits = 0L
        if node.Kind == ColumnarAttributeArgumentKind.IntLiteral {
            literalKind := 0
            magnitude := 0UL
            if !NumericLiteralFacts.TryParseIntegerLiteral(node.Text, out literalKind, out magnitude) {
                return false
            }

            bits = UnsignedToBits(magnitude)
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.CharLiteral {
            if node.Text.Length < 2 || node.Text[0] != '\'' || node.Text[node.Text.Length - 1] != '\'' {
                return false
            }

            decoded := StringLiteralDecoder.DecodeCharacterBody(node.Text.Substring(1, node.Text.Length - 2))
            if decoded < 0 {
                return false
            }

            bits = (long)decoded
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.Negate {
            operand := 0L
            if !TryEvaluateInteger(node.Children[0], out operand) {
                return false
            }

            bits = 0L - operand
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.BitwiseNot {
            operand := 0L
            if !TryEvaluateInteger(node.Children[0], out operand) {
                return false
            }

            bits = -1L - operand
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.BitwiseOr || node.Kind == ColumnarAttributeArgumentKind.BitwiseAnd || node.Kind == ColumnarAttributeArgumentKind.BitwiseXor {
            left := 0L
            right := 0L
            if !TryEvaluateInteger(node.Children[0], out left) || !TryEvaluateInteger(node.Children[1], out right) {
                return false
            }

            if node.Kind == ColumnarAttributeArgumentKind.BitwiseOr {
                bits = left | right
                return true
            }

            if node.Kind == ColumnarAttributeArgumentKind.BitwiseAnd {
                bits = left & right
                return true
            }

            bits = left ^ right
            return true
        }

        constantValue: object? = null
        if TryReadConstant(node, out constantValue) && constantValue != null {
            return TryConstantToBits(constantValue, out bits)
        }

        return false
    }

    static func UnsignedToBits(magnitude: ulong): long {
        if magnitude <= 9223372036854775807UL {
            return (long)magnitude
        }

        distanceFromMaximum := 18446744073709551615UL - magnitude
        return -1L - (long)distanceFromMaximum
    }

    // A METADATA CONSTANT ARRIVES BOXED AND ITS RUNTIME TYPE DECIDES HOW TO READ IT. `ulong` is asked
    // first and separately: `Convert.ToInt64` throws on a `ulong` above `long.MaxValue`, which is
    // exactly the value a flags enum's top bit produces.
    static func TryConstantToBits(constantValue: object, out bits: long): bool {
        bits = 0L
        if typeof(ulong).IsInstanceOfType(constantValue) {
            bits = UnsignedToBits(Convert.ToUInt64(constantValue))
            return true
        }

        if typeof(char).IsInstanceOfType(constantValue) {
            bits = (long)Convert.ToInt32(constantValue)
            return true
        }

        if typeof(sbyte).IsInstanceOfType(constantValue) || typeof(byte).IsInstanceOfType(constantValue) || typeof(short).IsInstanceOfType(constantValue) || typeof(ushort).IsInstanceOfType(constantValue) || typeof(int).IsInstanceOfType(constantValue) || typeof(uint).IsInstanceOfType(constantValue) || typeof(long).IsInstanceOfType(constantValue) {
            bits = Convert.ToInt64(constantValue)
            return true
        }

        return false
    }

    // WHICH TYPE A VALUE HAS WHEN NOTHING ASKED IT TO HAVE ONE — the natural type an `object`
    // parameter records in front of the value. An integer literal is `int` and a floating literal is
    // `double`, exactly as they are in an ordinary expression.
    func TryGetNaturalType(node: ColumnarAttributeArgumentNode, out naturalType: Type): bool {
        naturalType = typeof(object)
        if node.Kind == ColumnarAttributeArgumentKind.StringLiteral {
            naturalType = typeof(string)
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.BoolLiteral || node.Kind == ColumnarAttributeArgumentKind.LogicalNot {
            naturalType = typeof(bool)
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.CharLiteral {
            naturalType = typeof(char)
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.FloatLiteral {
            floatType := NumericLiteralFacts.GetFloatLiteralTypeInfo(node.Text)
            if BuiltInTypes.Is(floatType, BuiltInTypes.Decimal) {
                return false
            }
            naturalType = BuiltInTypes.Is(floatType, BuiltInTypes.Float) ? typeof(float) : typeof(double)
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.TypeOf {
            naturalType = typeof(Type)
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.IntLiteral {
            literalKind := 0
            magnitude := 0UL
            if !NumericLiteralFacts.TryParseIntegerLiteral(node.Text, out literalKind, out magnitude) {
                return false
            }

            naturalType = IntegerLiteralType(literalKind, magnitude)
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.Negate {
            operand := node.Children[0]
            if operand.Kind == ColumnarAttributeArgumentKind.IntLiteral {
                if NumericLiteralFacts.IsNegatedIntMinimumLiteral(operand.Text) {
                    naturalType = typeof(int)
                    return true
                }
                if NumericLiteralFacts.IsNegatedLongMinimumLiteral(operand.Text) {
                    naturalType = typeof(long)
                    return true
                }
            }
            if !TryGetNaturalType(operand, out naturalType) {
                return false
            }
            if naturalType.FullName == "System.UInt32" {
                naturalType = typeof(long)
            }
            return naturalType.FullName != "System.UInt64"
        }

        if node.Kind == ColumnarAttributeArgumentKind.BitwiseNot {
            return TryGetNaturalType(node.Children[0], out naturalType)
        }

        if node.Kind == ColumnarAttributeArgumentKind.BitwiseOr || node.Kind == ColumnarAttributeArgumentKind.BitwiseAnd || node.Kind == ColumnarAttributeArgumentKind.BitwiseXor {
            return TryGetNaturalType(node.Children[0], out naturalType)
        }

        if node.Kind == ColumnarAttributeArgumentKind.MetadataConstant && node.ConstantType != null {
            naturalType = must node.ConstantType
            return true
        }

        if node.Kind == ColumnarAttributeArgumentKind.MemberPath {
            constantValue: object? = null
            return TryResolveConstantMember(node.Text, out constantValue, out naturalType)
        }

        // AN ARRAY LITERAL IN AN `object` POSITION takes its element type from its FIRST element, which
        // is the only element whose type C# would infer it from. An empty one has no element type and
        // is refused rather than guessed as `object[]`.
        if node.Kind == ColumnarAttributeArgumentKind.ArrayLiteral && node.Children.Count > 0 {
            elementType: Type = typeof(object)
            if !TryGetNaturalType(node.Children[0], out elementType) {
                return false
            }

            naturalType = elementType.MakeArrayType()
            return true
        }

        return false
    }

    static func IntegerLiteralType(literalKind: int, magnitude: ulong): Type {
        if literalKind == 2 || magnitude > 9223372036854775807UL {
            return typeof(ulong)
        }
        if literalKind == 1 || magnitude > 4294967295UL {
            return typeof(long)
        }
        if literalKind == 3 || magnitude > 2147483647UL {
            return typeof(uint)
        }
        return typeof(int)
    }

    func TryReadConstant(node: ColumnarAttributeArgumentNode, out constantValue: object?): bool {
        constantValue = node.ConstantValue
        if node.Kind == ColumnarAttributeArgumentKind.MetadataConstant {
            return true
        }
        if node.Kind != ColumnarAttributeArgumentKind.MemberPath {
            return false
        }

        memberType: Type = typeof(object)
        return TryResolveConstantMember(node.Text, out constantValue, out memberType)
    }

    // Source definitions retain constants during emission because their builders cannot be read by
    // reflection. Referenced assemblies expose the same value and type through their literal field.
    func TryResolveConstantMember(path: string, out constantValue: object?, out memberType: Type): bool {
        constantValue = null
        memberType = typeof(object)
        separator := path.LastIndexOf(".", StringComparison.Ordinal)
        if separator <= 0 || separator + 1 >= path.Length {
            return false
        }

        containerSpelling := path.Substring(0, separator)
        memberName := path.Substring(separator + 1)
        definition: ColumnarStructDef = null
        value := 0
        if resolution.Structs.TryGetValue(containerSpelling, out definition) && definition != null && definition.StaticIntConstants.TryGetValue(memberName, out value) {
            constantValue = value
            memberType = typeof(int)
            return true
        }

        enumDefinition: ColumnarEnumDef = null
        if resolution.Enums.TryGetValue(containerSpelling, out enumDefinition) && enumDefinition != null && !enumDefinition.IsStringBacked && enumDefinition.Constants.TryGetValue(memberName, out value) {
            constantValue = value
            memberType = enumDefinition.EnumType
            return true
        }

        containerType: Type = typeof(object)
        if !TryResolveWrittenType(containerSpelling, out containerType) || IsUnbakedBuilderType(containerType) {
            return false
        }

        field := containerType.GetField(memberName, BindingFlags.Public | BindingFlags.Static | BindingFlags.FlattenHierarchy)
        if field == null || !field.IsLiteral {
            return false
        }

        constantValue = field.GetRawConstantValue()
        memberType = field.FieldType
        return true
    }

    func TryResolveWrittenType(spelling: string, out resolvedType: Type): bool {
        resolvedType = typeof(object)
        // `[Mark(typeof(Dictionary<,>))]` carries the generic DEFINITION, exactly as the same `typeof`
        // in a body does; its metadata name is the definition's own (``Dictionary`2``). The structural
        // walk below closes every generic it builds, so the unbound spelling goes to the explicit-type
        // resolver that reads it.
        unbound := UnboundGenericSpelling(spelling)
        if unbound.Length > 0 {
            definition := typeof(object)
            definitionClaimed := false
            if !resolution.Structs.Resolver.TryResolveExactExplicitType(unbound, out definition, out definitionClaimed) || definition == null || !definition.IsGenericTypeDefinition {
                return false
            }
            resolvedType = definition
            return true
        }

        candidate: Type = null
        if !ColumnarCanonicalTypeResolver.TryResolveType(spelling.Trim(), resolution.Enums, resolution.Structs, resolution.Unions, out candidate) || candidate == null {
            return false
        }

        resolvedType = candidate
        return true
    }

    // The written operand with its whitespace removed when it is an unbound generic name — a dotted
    // name, `<`, nothing but commas, `>` — and the empty string otherwise.
    static func UnboundGenericSpelling(spelling: string): string {
        compact := new StringBuilder()
        for c in spelling {
            if !char.IsWhiteSpace(c) {
                compact.Append(c)
            }
        }
        text := compact.ToString()
        angle := text.IndexOf("<", StringComparison.Ordinal)
        if angle <= 0 || text[text.Length - 1] != '>' {
            return ""
        }
        i := angle + 1
        while i < text.Length - 1 {
            if text[i] != ',' {
                return ""
            }
            i += 1
        }
        i = 0
        while i < angle {
            if !char.IsLetterOrDigit(text[i]) && text[i] != '_' && text[i] != '.' {
                return ""
            }
            i += 1
        }
        return text
    }

    // THE NAME A `Type` ARGUMENT OR AN ENUM'S TYPE CODE CARRIES. A type still being built answers its
    // plain full name — it lives in the assembly the blob is going into — and everything else answers
    // the assembly-qualified name a reader outside that assembly needs.
    static func TryGetMetadataTypeName(clrType: Type, out typeName: string): bool {
        typeName = ""
        fullName := clrType.FullName
        if fullName == null {
            return false
        }

        if IsUnbakedBuilderType(clrType) {
            typeName = fullName
            return true
        }

        qualified := clrType.AssemblyQualifiedName
        if qualified == null {
            typeName = fullName
            return true
        }

        typeName = qualified
        return true
    }

    // ------------------------------------------------------------------------------------------
    // TYPE QUESTIONS. Asked by FULL NAME rather than by identity because an emitted assembly's
    // `System.Type` and a reference-loaded one are different `Type` instances for the same type.
    // ------------------------------------------------------------------------------------------

    static func IsObjectType(clrType: Type): bool {
        return clrType.FullName == "System.Object"
    }

    static func IsStringType(clrType: Type): bool {
        return clrType.FullName == "System.String"
    }

    static func IsTypeHandleType(clrType: Type): bool {
        return clrType.FullName == "System.Type"
    }

    static func IsEnumType(clrType: Type): bool {
        baseType := clrType.BaseType
        if baseType != null && baseType.FullName == "System.Enum" {
            return true
        }

        if IsUnbakedBuilderType(clrType) {
            return false
        }

        return clrType.IsEnum
    }

    // AN ENUM'S UNDERLYING TYPE IS THE TYPE OF ITS `value__` FIELD — for every enum that came from
    // metadata. `Enum.GetUnderlyingType` is not the door because it needs a runtime type and a
    // reference-loaded enum is not one.
    //
    // A SOURCE ENUM IS NOT ASKED AT ALL. It is a `TypeBuilder` for the whole emission — created only
    // after the attribute queue flushes — and a builder throws rather than answering `GetField`. Its
    // underlying type is a declaration fact: the emitter's enum pass gives every source enum an
    // `int` `value__`.
    func TryGetEnumUnderlyingType(enumType: Type, out underlyingType: Type): bool {
        underlyingType = typeof(int)
        if IsSourceEnumType(enumType) {
            return true
        }

        if IsUnbakedBuilderType(enumType) {
            return false
        }

        storage := TypeInfoIdentityFacts.RuntimeEnumUnderlyingType(enumType)
        if storage == null {
            return false
        }

        underlyingType = storage
        return true
    }

    func IsSourceEnumType(candidate: Type): bool {
        for definition in resolution.Enums.Values {
            if definition != null && !definition.IsStringBacked && definition.EnumType == candidate {
                return true
            }
        }

        return false
    }

    // A TYPE STILL BEING BUILT ANSWERS ALMOST NO REFLECTION QUESTION. `TypeBuilder` throws
    // `NotSupportedException: This non-CLS method is not implemented.` from `GetField`, `GetProperty`,
    // `GetConstructors` and `AssemblyQualifiedName`, and a persisted `EnumBuilder`'s CREATED type is
    // still one of these. Every reflection call in this owner is guarded by this question.
    static func IsUnbakedBuilderType(candidate: Type): bool {
        return typeof(TypeBuilder).IsInstanceOfType(candidate) || typeof(EnumBuilder).IsInstanceOfType(candidate) || typeof(GenericTypeParameterBuilder).IsInstanceOfType(candidate)
    }
}
