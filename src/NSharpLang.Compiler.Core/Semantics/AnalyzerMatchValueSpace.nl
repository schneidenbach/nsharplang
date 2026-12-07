namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.Globalization
import NSharpLang.Compiler.Ast


// WHETHER THE ARMS OF A `match` OVER A VALUE WITH NO DECLARED CASES COVER EVERY VALUE IT CAN HOLD.
//
// Unions, enums, anonymous unions and nullables each have a closed set of alternatives that
// `AnalyzerMatchExhaustiveness` enumerates by name. Everything else — `bool`, the integers, `char`,
// `string`, a class, a tuple of any of them — used to be "exhaustive only through a catch-all", and
// when there was no catch-all the walk said NOTHING: `match b { true => 1 }` compiled, and the program
// threw `InvalidOperationException: No matching case` the first time `b` was false. That is the hole
// this owner closes. It answers one question — is there a value no unguarded arm matches? — and, when
// there is, names one, the way `csc` does for CS8509.
//
// EVERY COLUMN IS A RANGE OF INTEGERS, which is what lets one walk answer every scrutinee type:
//
//   * `bool` is 0..1, `char` 0..65535, and each integer type its own CLR range (`ulong`, whose top
//     half does not fit a `long`, is read as an opaque column instead).
//   * An ENUM inside a tuple is 0..n-1, one integer per declared member.
//   * Every other type is OPAQUE: each distinct literal an arm writes in that column becomes one
//     integer, and one more integer stands for "every value no arm spells". Only a pattern that
//     matches everything — a binding, `_`, a type test the column's type always passes — reaches
//     that last integer, so a `string` match is never exhaustive without one, which is the truth.
//
// A pattern is read as the SET of integers it matches: a literal is a point, `< 5` a half-line, `or`
// a union, `and` an intersection, `not` a complement. A pattern the walk cannot read (a constant
// named by a dotted path, a relational pattern over `double`) matches the EMPTY set — the walk may
// then ask for a catch-all a program did not need, but it can never call a match exhaustive that is
// not. A GUARDED arm is skipped entirely, as everywhere else in exhaustiveness: its guard may be false.
//
// A TUPLE is walked column by column — the standard specialisation: split the first column at every
// boundary any arm draws there, and for each piece ask whether the arms that accept it cover the rest
// of the columns. The first piece that comes back uncovered is the witness the diagnostic prints.
class AnalyzerMatchValueSpace {
    typeResolverValue: AnalyzerTypeResolver
    assignabilityValue: AnalyzerAssignability

    constructor(typeResolver: AnalyzerTypeResolver, assignability: AnalyzerAssignability) {
        typeResolverValue = typeResolver
        assignabilityValue = assignability
    }

    // The witness of a value no unguarded arm matches, already spelled for a diagnostic, or null
    // when the arms cover the whole of `valueType`.
    func FindUncoveredValue(matchExpression: MatchExpression, valueType: TypeInfo): string? {
        patterns := new List<Pattern>()
        for matchCase in matchExpression.Cases {
            if matchCase.Guard == null {
                patterns.Add(matchCase.Pattern)
            }
        }

        return FindUncoveredValueOf(patterns, valueType)
    }

    // The same question over a list of UNGUARDED patterns the caller has already chosen — the nullable
    // walk asks it of the arms that can match a present value.
    func FindUncoveredValueOf(patterns: List<Pattern>, valueType: TypeInfo): string? {
        columnTypes := new List<TypeInfo>()
        tupleType := valueType as TupleTypeInfo
        if tupleType != null && tupleType.Elements.Count > 0 {
            for element in tupleType.Elements {
                columnTypes.Add(element.Type)
            }
        } else {
            columnTypes.Add(valueType)
        }

        rows := new List<Pattern[]>()
        for pattern in patterns {
            row := RowFor(pattern, valueType, tupleType, columnTypes.Count)
            if row != null {
                rows.Add(row)
            }
        }

        witness := new string[](columnTypes.Count)
        if IsCovered(rows, columnTypes, 0, witness) {
            return null
        }

        if tupleType == null || tupleType.Elements.Count == 0 {
            return witness[0]
        }

        return "(" + string.Join(", ", witness) + ")"
    }

    // The AST represents a parenthesized pattern as a one-element positional pattern.
    static func Ungroup(pattern: Pattern): Pattern {
        while true {
            positional := pattern as PositionalPattern
            if positional == null || positional.Patterns.Count != 1 {
                return pattern
            }

            pattern = positional.Patterns[0]
        }
    }

    // ONE ARM AS A ROW OF COLUMN PATTERNS. A whole-value catch-all fills every column with `_`; a
    // tuple's positional pattern supplies one pattern per element when its arity agrees. Any other
    // arm over a tuple matches no row the walk can read, so it contributes nothing.
    func RowFor(pattern: Pattern, valueType: TypeInfo, tupleType: TupleTypeInfo?, columnCount: int): Pattern[]? {
        pattern = Ungroup(pattern)
        if tupleType == null || tupleType.Elements.Count == 0 {
            single := new Pattern[](1)
            single[0] = pattern
            return single
        }

        if IsIrrefutable(pattern, valueType) {
            // Every column of an arm that matches the whole tuple is a catch-all of its own.
            whole := new Pattern[](columnCount)
            index := 0
            while index < columnCount {
                whole[index] = new IdentifierPattern("_", pattern.Line, pattern.Column)
                index = index + 1
            }

            return whole
        }

        positional := pattern as PositionalPattern
        if positional == null || positional.Patterns.Count != columnCount {
            return null
        }

        elements := new Pattern[](columnCount)
        position := 0
        while position < columnCount {
            elements[position] = positional.Patterns[position]
            position = position + 1
        }

        return elements
    }

    // THE SPECIALISATION. `rows` are the arms still alive for the columns before `column`; this column
    // is cut at every boundary any of them draws, and each piece must be covered by the rows that
    // accept it over the remaining columns. A row set that reaches past the last column is a match.
    func IsCovered(rows: List<Pattern[]>, columnTypes: List<TypeInfo>, column: int, witness: string[]): bool {
        if column >= columnTypes.Count {
            return rows.Count > 0
        }

        if rows.Count == 0 {
            // Nothing is left to match this column or any after it: the first value of each is a
            // witness as good as any.
            fill := column
            while fill < columnTypes.Count {
                witness[fill] = AnyValueText(columnTypes[fill])
                fill = fill + 1
            }

            return false
        }

        // A ROW THAT IS A CATCH-ALL IN EVERY REMAINING COLUMN COVERS WHATEVER IS LEFT, so the walk stops
        // here rather than cutting the columns into pieces that row would accept anyway. Without this
        // a tuple match closed by `(x, y) =>` cost time cubic in its arm count.
        columnType := columnTypes[column]
        catchAllCount := 0
        rowIndex := 0
        while rowIndex < rows.Count {
            if IsIrrefutable(rows[rowIndex][column], columnType) {
                catchAllCount = catchAllCount + 1
                if IsIrrefutableFrom(rows[rowIndex], columnTypes, column + 1) {
                    return true
                }
            }

            rowIndex = rowIndex + 1
        }

        domain := DomainFor(columnType, rows, column)
        sets := new List<AnalyzerValueRangeSet>()
        cuts := new List<long>()
        cuts.Add(domain.Minimum)
        for row in rows {
            rowSet := SetFor(row[column], columnType, domain)
            sets.Add(rowSet)
            rowSet.AddBoundaries(cuts, domain.Minimum, domain.Maximum)
        }

        // Every piece that only the catch-all rows accept poses the SAME question over the remaining
        // columns, so it is answered once.
        catchAllOnlyCovered := false

        cuts.Sort()
        index := 0
        while index < cuts.Count {
            pieceLow := cuts[index]
            if index > 0 && pieceLow == cuts[index - 1] {
                index = index + 1
                continue
            }

            pieceHigh := domain.Maximum
            next := index + 1
            while next < cuts.Count && cuts[next] == pieceLow {
                next = next + 1
            }

            if next < cuts.Count {
                pieceHigh = cuts[next] - 1
            }

            accepting := new List<Pattern[]>()
            acceptingIndex := 0
            while acceptingIndex < rows.Count {
                if sets[acceptingIndex].Contains(pieceLow) {
                    accepting.Add(rows[acceptingIndex])
                }

                acceptingIndex = acceptingIndex + 1
            }

            onlyCatchAll := accepting.Count == catchAllCount
            if !(onlyCatchAll && catchAllOnlyCovered) {
                if !IsCovered(accepting, columnTypes, column + 1, witness) {
                    witness[column] = domain.ValueText(AnalyzerValueRangeSet.ClosestToZero(pieceLow, pieceHigh))
                    return false
                }

                if onlyCatchAll {
                    catchAllOnlyCovered = true
                }
            }

            index = next
        }

        return true
    }

    func IsIrrefutableFrom(row: Pattern[], columnTypes: List<TypeInfo>, column: int): bool {
        index := column
        while index < columnTypes.Count {
            if !IsIrrefutable(row[index], columnTypes[index]) {
                return false
            }

            index = index + 1
        }

        return true
    }

    // THE INTEGER RANGE A COLUMN'S VALUES ARE NUMBERED IN. An opaque column numbers the distinct
    // literals its live arms spell, in arm order, and reserves the next integer for everything else.
    func DomainFor(columnType: TypeInfo, rows: List<Pattern[]>, column: int): AnalyzerValueDomain {
        typeName := ScalarName(columnType)
        if typeName == "bool" {
            return AnalyzerValueDomain.Boolean()
        }

        if typeName == "char" {
            return AnalyzerValueDomain.Character()
        }

        if typeName == "sbyte" {
            return AnalyzerValueDomain.Integral(Convert.ToInt64(SByte.MinValue), Convert.ToInt64(SByte.MaxValue))
        }

        if typeName == "byte" {
            return AnalyzerValueDomain.Integral(Convert.ToInt64(Byte.MinValue), Convert.ToInt64(Byte.MaxValue))
        }

        if typeName == "short" {
            return AnalyzerValueDomain.Integral(Convert.ToInt64(Int16.MinValue), Convert.ToInt64(Int16.MaxValue))
        }

        if typeName == "ushort" {
            return AnalyzerValueDomain.Integral(Convert.ToInt64(UInt16.MinValue), Convert.ToInt64(UInt16.MaxValue))
        }

        if typeName == "int" {
            return AnalyzerValueDomain.Integral(Convert.ToInt64(Int32.MinValue), Convert.ToInt64(Int32.MaxValue))
        }

        if typeName == "uint" {
            return AnalyzerValueDomain.Integral(Convert.ToInt64(UInt32.MinValue), Convert.ToInt64(UInt32.MaxValue))
        }

        if typeName == "long" {
            return AnalyzerValueDomain.Integral(Int64.MinValue, Int64.MaxValue)
        }

        enumType := columnType as EnumTypeInfo
        if enumType != null && enumType.Declaration.Members.Count > 0 {
            names := new List<string>()
            for member in enumType.Declaration.Members {
                names.Add(member.Name)
            }

            return AnalyzerValueDomain.Enumeration(enumType.Declaration.Name, names)
        }

        literals := new List<string>()
        for row in rows {
            CollectLiteralKeys(row[column], literals)
        }

        return AnalyzerValueDomain.Opaque(literals)
    }

    static func CollectLiteralKeys(pattern: Pattern, keys: List<string>) {
        pattern = Ungroup(pattern)
        literal := pattern as LiteralPattern
        if literal != null {
            key := LiteralKey(literal.Literal)
            if key != null && !keys.Contains(key) {
                keys.Add(key)
            }

            return
        }

        either := pattern as OrPattern
        if either != null {
            CollectLiteralKeys(either.Left, keys)
            CollectLiteralKeys(either.Right, keys)
            return
        }

        both := pattern as AndPattern
        if both != null {
            CollectLiteralKeys(both.Left, keys)
            CollectLiteralKeys(both.Right, keys)
            return
        }

        negated := pattern as NotPattern
        if negated != null {
            CollectLiteralKeys(negated.Pattern, keys)
        }
    }

    // THE SET OF COLUMN INTEGERS ONE PATTERN MATCHES. An unreadable pattern matches nothing, which
    // is the safe direction for every combinator except `not`; `not` of an unreadable pattern is
    // therefore unreadable too rather than "everything".
    func SetFor(pattern: Pattern, columnType: TypeInfo, domain: AnalyzerValueDomain): AnalyzerValueRangeSet {
        readable := TrySetFor(pattern, columnType, domain)
        if readable == null {
            return AnalyzerValueRangeSet.Empty()
        }

        return readable
    }

    func TrySetFor(pattern: Pattern, columnType: TypeInfo, domain: AnalyzerValueDomain): AnalyzerValueRangeSet? {
        pattern = Ungroup(pattern)
        if IsIrrefutable(pattern, columnType) {
            return AnalyzerValueRangeSet.Range(domain.Minimum, domain.Maximum)
        }

        literal := pattern as LiteralPattern
        if literal != null {
            if literal.Literal is NullLiteralExpression && !(columnType is NullableTypeInfo) {
                return AnalyzerValueRangeSet.Empty()
            }

            point: long = 0
            if domain.TryLiteralValue(literal.Literal, out point) {
                return AnalyzerValueRangeSet.Range(point, point)
            }

            return null
        }

        identifier := pattern as IdentifierPattern
        if identifier != null {
            member: long = 0
            if domain.TryQualifiedMember(identifier.Name, out member) {
                return AnalyzerValueRangeSet.Range(member, member)
            }

            return null
        }

        relational := pattern as RelationalPattern
        if relational != null && domain.IsOrdered {
            bound: long = 0
            if !domain.TryLiteralValue(relational.Value, out bound) {
                return null
            }

            return RelationalSet(relational.Operator, bound, domain)
        }

        either := pattern as OrPattern
        if either != null {
            leftSet := TrySetFor(either.Left, columnType, domain)
            rightSet := TrySetFor(either.Right, columnType, domain)
            if leftSet == null || rightSet == null {
                return null
            }

            return leftSet.Union(rightSet)
        }

        both := pattern as AndPattern
        if both != null {
            leftPart := TrySetFor(both.Left, columnType, domain)
            rightPart := TrySetFor(both.Right, columnType, domain)
            if leftPart == null || rightPart == null {
                return null
            }

            return leftPart.Intersect(rightPart)
        }

        negated := pattern as NotPattern
        if negated != null {
            inner := TrySetFor(negated.Pattern, columnType, domain)
            if inner == null {
                return null
            }

            return inner.Complement(domain.Minimum, domain.Maximum)
        }

        return null
    }

    static func RelationalSet(operatorText: string, bound: long, domain: AnalyzerValueDomain): AnalyzerValueRangeSet? {
        if operatorText == "<" {
            if bound <= domain.Minimum {
                return AnalyzerValueRangeSet.Empty()
            }

            return AnalyzerValueRangeSet.Range(domain.Minimum, Math.Min(bound - 1, domain.Maximum))
        }

        if operatorText == "<=" {
            return AnalyzerValueRangeSet.Range(domain.Minimum, Math.Min(bound, domain.Maximum))
        }

        if operatorText == ">" {
            if bound >= domain.Maximum {
                return AnalyzerValueRangeSet.Empty()
            }

            return AnalyzerValueRangeSet.Range(Math.Max(bound + 1, domain.Minimum), domain.Maximum)
        }

        if operatorText == ">=" {
            return AnalyzerValueRangeSet.Range(Math.Max(bound, domain.Minimum), domain.Maximum)
        }

        return null
    }

    // A PATTERN THAT MATCHES EVERY VALUE OF THE TYPE: an undotted binding or `_`; a type test the
    // type always passes; a positional or property pattern whose every part is itself a catch-all;
    // either side of an `or` that is one.
    func IsIrrefutable(pattern: Pattern, valueType: TypeInfo): bool {
        pattern = Ungroup(pattern)
        identifier := pattern as IdentifierPattern
        if identifier != null {
            return identifier.Name == "_" || !identifier.Name.Contains('.')
        }

        typePattern := pattern as TypePattern
        if typePattern != null {
            patternType := typeResolverValue.ResolveType(typePattern.Type)
            if BuiltInTypes.IsUnknown(patternType) || BuiltInTypes.IsUnknown(valueType) {
                return false
            }

            return assignabilityValue.IsAssignable(patternType, valueType)
        }

        positional := pattern as PositionalPattern
        if positional != null {
            tupleType := valueType as TupleTypeInfo
            if tupleType == null || tupleType.Elements.Count != positional.Patterns.Count {
                return false
            }

            index := 0
            while index < positional.Patterns.Count {
                if !IsIrrefutable(positional.Patterns[index], tupleType.Elements[index].Type) {
                    return false
                }

                index = index + 1
            }

            return true
        }

        objectPattern := pattern as ObjectPattern
        if objectPattern != null {
            for property in objectPattern.Properties {
                nested := property.Pattern
                if nested != null {
                    nestedIdentifier := nested as IdentifierPattern
                    if nestedIdentifier == null || nestedIdentifier.Name.Contains('.') {
                        return false
                    }
                }
            }

            return true
        }

        either := pattern as OrPattern
        if either != null {
            return IsIrrefutable(either.Left, valueType) || IsIrrefutable(either.Right, valueType)
        }

        // `not null` matches every value the walk is asked about, on the same footing as a type test
        // the type always passes (which also refuses null): a nullable scrutinee's null is settled
        // before this walk sees its present values, and C# likewise treats `not null` as total over a
        // non-nullable type.
        negated := pattern as NotPattern
        if negated != null {
            negatedLiteral := negated.Pattern as LiteralPattern
            return !(valueType is NullableTypeInfo) && negatedLiteral != null && negatedLiteral.Literal is NullLiteralExpression
        }

        // `[..]` (or `[..rest]`) matches every list, whatever its length.
        listPattern := pattern as ListPattern
        if listPattern != null {
            return listPattern.Elements.Count == 1 && listPattern.Elements[0] is SlicePattern
        }

        return false
    }

    // The scalar spelling of a type, whether the analyzer holds it as a built-in or as the CLR type a
    // reference produced. Anything without one answers "".
    static func ScalarName(candidate: TypeInfo): string {
        simple := candidate as SimpleTypeInfo
        if simple != null {
            return simple.Name
        }

        reflected := candidate as ReflectionTypeInfo
        if reflected != null {
            fullName := reflected.Type.FullName
            if fullName == "System.Boolean" {
                return "bool"
            }

            if fullName == "System.Char" {
                return "char"
            }

            if fullName == "System.SByte" {
                return "sbyte"
            }

            if fullName == "System.Byte" {
                return "byte"
            }

            if fullName == "System.Int16" {
                return "short"
            }

            if fullName == "System.UInt16" {
                return "ushort"
            }

            if fullName == "System.Int32" {
                return "int"
            }

            if fullName == "System.UInt32" {
                return "uint"
            }

            if fullName == "System.Int64" {
                return "long"
            }
        }

        return ""
    }

    // THE TEXT THAT IDENTIFIES A LITERAL IN AN OPAQUE COLUMN. Two arms spelling the same literal share
    // a number; a literal kind the walk does not know is not given one.
    static func LiteralKey(literal: Expression): string? {
        text := literal as StringLiteralExpression
        if text != null {
            return "\"" + text.Value + "\""
        }

        integer := literal as IntLiteralExpression
        if integer != null {
            return integer.Value
        }

        character := literal as CharLiteralExpression
        if character != null {
            return character.Value
        }

        flag := literal as BoolLiteralExpression
        if flag != null {
            return flag.Value ? "true" : "false"
        }

        nullLiteral := literal as NullLiteralExpression
        if nullLiteral != null {
            return "null"
        }

        floating := literal as FloatLiteralExpression
        if floating != null {
            return floating.Value
        }

        negation := literal as UnaryExpression
        if negation != null && negation.Operator == UnaryOperator.Negate {
            operand := LiteralKey(negation.Operand)
            if operand != null {
                return "-" + operand
            }
        }

        return null
    }

    // What to print for a column no live arm reaches at all.
    static func AnyValueText(columnType: TypeInfo): string {
        name := ScalarName(columnType)
        if name == "bool" {
            return "false"
        }

        if name != "" && name != "char" {
            return "0"
        }

        return "_"
    }
}

// ONE COLUMN'S VALUES, NUMBERED. `Minimum..Maximum` is the whole column; `ValueText` spells one of
// its integers back in source form for the diagnostic, and the two `Try…` readers turn a literal or a
// qualified enum member into its integer.
class AnalyzerValueDomain {
    kindValue: int
    minimumValue: long
    maximumValue: long
    namesValue: List<string>
    enumNameValue: string

    Minimum: long => minimumValue
    Maximum: long => maximumValue

    // Whether `<` and `>` mean something on this column's numbering.
    IsOrdered: bool => kindValue == 1 || kindValue == 2

    constructor(kind: int, minimum: long, maximum: long, names: List<string>, enumName: string) {
        kindValue = kind
        minimumValue = minimum
        maximumValue = maximum
        namesValue = names
        enumNameValue = enumName
    }

    // 0 bool · 1 integer · 2 char · 3 enum · 4 opaque.
    static func Boolean(): AnalyzerValueDomain {
        return new AnalyzerValueDomain(0, 0L, 1L, new List<string>(), "")
    }

    static func Integral(minimum: long, maximum: long): AnalyzerValueDomain {
        return new AnalyzerValueDomain(1, minimum, maximum, new List<string>(), "")
    }

    static func Character(): AnalyzerValueDomain {
        return new AnalyzerValueDomain(2, 0L, 65535L, new List<string>(), "")
    }

    static func Enumeration(enumName: string, memberNames: List<string>): AnalyzerValueDomain {
        return new AnalyzerValueDomain(3, 0L, Convert.ToInt64(memberNames.Count - 1), memberNames, enumName)
    }

    static func Opaque(literalKeys: List<string>): AnalyzerValueDomain {
        return new AnalyzerValueDomain(4, 0L, Convert.ToInt64(literalKeys.Count), literalKeys, "")
    }

    func TryLiteralValue(literal: Expression, out value: long): bool {
        value = 0L
        if kindValue == 4 {
            key := AnalyzerMatchValueSpace.LiteralKey(literal)
            if key == null {
                return false
            }

            index := namesValue.IndexOf(key)
            if index < 0 {
                return false
            }

            value = Convert.ToInt64(index)
            return true
        }

        if kindValue == 0 {
            flag := literal as BoolLiteralExpression
            if flag == null {
                return false
            }

            value = flag.Value ? 1L : 0L
            return true
        }

        if kindValue == 2 {
            character := literal as CharLiteralExpression
            if character == null {
                return false
            }

            // The node holds the SOURCE spelling, quotes and escapes included (`'a'`, `'\n'`), so it
            // is decoded by the one table the emitter also reads.
            body := character.Value
            if body.Length >= 2 && body[0] == '\'' && body[body.Length - 1] == '\'' {
                body = body.Substring(1, body.Length - 2)
            }

            decoded := StringLiteralDecoder.DecodeCharacterBody(body)
            if decoded < 0 {
                return false
            }

            value = Convert.ToInt64(decoded)
            return true
        }

        if kindValue == 1 {
            return TryIntegerValue(literal, out value)
        }

        return false
    }

    static func TryIntegerValue(literal: Expression, out value: long): bool {
        value = 0L
        negation := literal as UnaryExpression
        if negation != null {
            if negation.Operator != UnaryOperator.Negate {
                return false
            }

            positive := 0L
            if !TryIntegerValue(negation.Operand, out positive) {
                return false
            }

            value = 0L - positive
            return true
        }

        integer := literal as IntLiteralExpression
        if integer == null {
            return false
        }

        literalKind := 0
        magnitude := 0UL
        if !NumericLiteralFacts.TryParseIntegerLiteral(integer.Value, out literalKind, out magnitude) {
            return false
        }

        if magnitude > 9223372036854775807UL {
            return false
        }

        value = Convert.ToInt64(magnitude)
        return true
    }

    // `Color.Red` names member `Red` of this enum; any other qualifier names nothing here.
    func TryQualifiedMember(name: string, out value: long): bool {
        value = 0L
        if kindValue != 3 {
            return false
        }

        dot := name.LastIndexOf('.')
        if dot <= 0 || name.Substring(0, dot) != enumNameValue {
            return false
        }

        index := namesValue.IndexOf(name.Substring(dot + 1))
        if index < 0 {
            return false
        }

        value = Convert.ToInt64(index)
        return true
    }

    func ValueText(value: long): string {
        if kindValue == 0 {
            return value == 0L ? "false" : "true"
        }

        if kindValue == 1 {
            return value.ToString(CultureInfo.InvariantCulture)
        }

        if kindValue == 2 {
            code := Convert.ToInt32(value)
            if code >= 32 && code < 127 && code != 39 && code != 92 {
                return "'" + Convert.ToChar(code).ToString() + "'"
            }

            return "'\\u" + code.ToString("x4", CultureInfo.InvariantCulture) + "'"
        }

        index := Convert.ToInt32(value)
        if kindValue == 3 {
            return enumNameValue + "." + namesValue[index]
        }

        if index < namesValue.Count {
            return namesValue[index]
        }

        return "_"
    }
}

// A SET OF INTEGERS AS SORTED, DISJOINT, NON-ADJACENT CLOSED RANGES. Every operation returns a new
// set in that normal form, so `Contains` and the boundary walk never see two ranges that touch.
class AnalyzerValueRangeSet {
    lowsValue: List<long>
    highsValue: List<long>

    constructor(lows: List<long>, highs: List<long>) {
        lowsValue = lows
        highsValue = highs
    }

    static func Empty(): AnalyzerValueRangeSet {
        return new AnalyzerValueRangeSet(new List<long>(), new List<long>())
    }

    static func Range(low: long, high: long): AnalyzerValueRangeSet {
        result := Empty()
        if low <= high {
            result.lowsValue.Add(low)
            result.highsValue.Add(high)
        }

        return result
    }

    func Contains(value: long): bool {
        index := 0
        while index < lowsValue.Count {
            if value >= lowsValue[index] && value <= highsValue[index] {
                return true
            }

            index = index + 1
        }

        return false
    }

    // Every place this set starts or stops inside the domain, as the first integer of a new piece.
    func AddBoundaries(cuts: List<long>, minimum: long, maximum: long) {
        index := 0
        while index < lowsValue.Count {
            if lowsValue[index] > minimum {
                cuts.Add(lowsValue[index])
            }

            if highsValue[index] < maximum {
                cuts.Add(highsValue[index] + 1)
            }

            index = index + 1
        }
    }

    func Union(other: AnalyzerValueRangeSet): AnalyzerValueRangeSet {
        lows := new List<long>(lowsValue)
        highs := new List<long>(highsValue)
        index := 0
        while index < other.lowsValue.Count {
            lows.Add(other.lowsValue[index])
            highs.Add(other.highsValue[index])
            index = index + 1
        }

        return Normalize(lows, highs)
    }

    func Intersect(other: AnalyzerValueRangeSet): AnalyzerValueRangeSet {
        lows := new List<long>()
        highs := new List<long>()
        mine := 0
        while mine < lowsValue.Count {
            theirs := 0
            while theirs < other.lowsValue.Count {
                low := Math.Max(lowsValue[mine], other.lowsValue[theirs])
                high := Math.Min(highsValue[mine], other.highsValue[theirs])
                if low <= high {
                    lows.Add(low)
                    highs.Add(high)
                }

                theirs = theirs + 1
            }

            mine = mine + 1
        }

        return Normalize(lows, highs)
    }

    func Complement(minimum: long, maximum: long): AnalyzerValueRangeSet {
        lows := new List<long>()
        highs := new List<long>()
        cursor := minimum
        open := true
        index := 0
        while index < lowsValue.Count && open {
            if lowsValue[index] > cursor {
                lows.Add(cursor)
                highs.Add(Math.Min(lowsValue[index] - 1, maximum))
            }

            if highsValue[index] >= maximum {
                open = false
            } else {
                cursor = Math.Max(cursor, highsValue[index] + 1)
            }

            index = index + 1
        }

        if open && cursor <= maximum {
            lows.Add(cursor)
            highs.Add(maximum)
        }

        return Normalize(lows, highs)
    }

    // Sort by start and merge every pair that overlaps or touches.
    static func Normalize(lows: List<long>, highs: List<long>): AnalyzerValueRangeSet {
        count := lows.Count
        order := new int[](count)
        index := 0
        while index < count {
            order[index] = index
            index = index + 1
        }

        // Insertion sort: the sets are as small as the arms that drew them.
        outer := 1
        while outer < count {
            current := order[outer]
            inner := outer - 1
            while inner >= 0 && lows[order[inner]] > lows[current] {
                order[inner + 1] = order[inner]
                inner = inner - 1
            }

            order[inner + 1] = current
            outer = outer + 1
        }

        result := Empty()
        position := 0
        while position < count {
            low := lows[order[position]]
            high := highs[order[position]]
            last := result.lowsValue.Count - 1
            if last >= 0 && (result.highsValue[last] == Int64.MaxValue || low <= result.highsValue[last] + 1) {
                if high > result.highsValue[last] {
                    result.highsValue[last] = high
                }
            } else {
                result.lowsValue.Add(low)
                result.highsValue.Add(high)
            }

            position = position + 1
        }

        return result
    }

    // The member of `low..high` nearest zero: the value a reader is most likely to recognise.
    static func ClosestToZero(low: long, high: long): long {
        if low <= 0L && high >= 0L {
            return 0L
        }

        if low > 0L {
            return low
        }

        return high
    }
}
