namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.IO
import System.Reflection
import NSharpLang.Compiler.Ast

// Native contracts for the exhaustiveness DECISION.
//
// Every member under test was `private` in Analyzer.cs and every one of them REPORTS, so what was
// pinned before was the message text at the end of a whole compilation — never the decision that
// produced it. These contracts go at the decision: which of the five questions a scrutinee's type
// selects, what each question counts as coverage, and — the two facts the measurement showed the
// corpus cannot reach at all — the NULLABLE and ANONYMOUS-UNION questions, which fired ZERO times
// across all 71 corpus targets, and the nested partial-coverage HINT, which fired zero times too.
//
// EXHAUSTIVENESS IS AN AST WRITE, so every contract that expects coverage asserts
// `IsExhaustive` rather than merely "no diagnostic": a walk that silently declined to decide would
// pass the second check and fail the first.
class MatchExhaustivenessHarness {
    Exhaustiveness: AnalyzerMatchExhaustiveness
    Errors: List<CompilerError>
    Scopes: AnalyzerScopeStack
    Context: AnalyzerDeclarationContext

    constructor(
        exhaustiveness: AnalyzerMatchExhaustiveness,
        errors: List<CompilerError>,
        scopes: AnalyzerScopeStack,
        context: AnalyzerDeclarationContext
    ) {
        Exhaustiveness = exhaustiveness
        Errors = errors
        Scopes = scopes
        Context = context
    }
}

func MatchExhaustivenessDefault(): MatchExhaustivenessHarness {
    context := new AnalyzerDeclarationContext()
    context.Reset(Path.GetFullPath("."), new List<Assembly>())
    scopes := new AnalyzerScopeStack()
    scopes.Push(new SemanticModel(), new Scope(ScopeKind.Global), 1, 1)
    provider := new AnalyzerProjectSourceProvider()
    discovery := new AnalyzerProjectTypeDiscovery(
        provider,
        context,
        new List<string>(),
        new Dictionary<string, string>(StringComparer.Ordinal)
    )
    probe := new AnalyzerExternalTypeProbe(new List<Assembly>(), new List<string>())
    errors := new List<CompilerError>()
    diagnostics := new AnalyzerDiagnosticSink(errors, provider)
    resolver := new AnalyzerTypeResolver(
        scopes,
        context,
        discovery,
        probe,
        diagnostics,
        new Dictionary<string, string>(StringComparer.Ordinal),
        new Dictionary<string, Dictionary<string, TypeInfo>>(StringComparer.Ordinal),
        new Dictionary<string, Dictionary<string, SymbolDeclaration>>(StringComparer.Ordinal),
        new SemanticModel(),
        new BindingMap()
    )
    substitution := new AnalyzerTypeSubstitution(scopes, context, resolver)
    facts := new AnalyzerAssignabilityFacts(context, null)
    structural := new AnalyzerStructuralAssignability(resolver, probe)
    clrConversion := new AnalyzerClrTypeConversion(context, null)
    guard := new AnalyzerImplicitConversionGuard()
    assignability := new AnalyzerAssignability(context, facts, structural, substitution, clrConversion, guard)

    return new MatchExhaustivenessHarness(
        new AnalyzerMatchExhaustiveness(diagnostics, substitution, assignability, resolver),
        errors,
        scopes,
        context
    )
}

func MatchArmBody(): Expression {
    return new IntLiteralExpression("0", 1, 1)
}

func MatchArm(pattern: Pattern): MatchCase {
    return new MatchCase(pattern, null, MatchArmBody())
}

func MatchGuardedArm(pattern: Pattern): MatchCase {
    return new MatchCase(pattern, new BoolLiteralExpression(true, 1, 1), MatchArmBody())
}

func MatchOf(cases: List<MatchCase>): MatchExpression {
    return new MatchExpression(new IdentifierExpression("scrutinee", 1, 1), cases, 4, 12)
}

func MatchArms1(a: MatchCase): List<MatchCase> {
    result := new List<MatchCase>()
    result.Add(a)
    return result
}

func MatchArms2(a: MatchCase, b: MatchCase): List<MatchCase> {
    result := MatchArms1(a)
    result.Add(b)
    return result
}

func MatchArms3(a: MatchCase, b: MatchCase, c: MatchCase): List<MatchCase> {
    result := MatchArms2(a, b)
    result.Add(c)
    return result
}

func MatchIdent(name: string): Pattern {
    return new IdentifierPattern(name, 1, 1)
}

func MatchCasePattern(caseName: string, properties: List<PropertyPattern>?): Pattern {
    return new UnionCasePattern(caseName, properties, 1, 1)
}

func MatchPropertyList(name: string, nested: Pattern?): List<PropertyPattern> {
    result := new List<PropertyPattern>()
    result.Add(new PropertyPattern(name, nested, null, 1, 1))
    return result
}

func MatchUnionCase(name: string): UnionCase {
    return new UnionCase(name, null, 1, 1)
}

func MatchUnionCaseWith(name: string, propertyName: string, propertyTypeName: string): UnionCase {
    properties := new List<UnionCaseProperty>()
    properties.Add(new UnionCaseProperty(propertyName, new SimpleTypeReference(propertyTypeName, 1, 1)))
    return new UnionCase(name, properties, 1, 1)
}

func MatchUnionOf(declaredName: string, cases: List<UnionCase>): UnionTypeInfo {
    return new UnionTypeInfo(new UnionDeclarationInfo(declaredName, null, cases, 1, 1))
}

func MatchCaseList2(a: UnionCase, b: UnionCase): List<UnionCase> {
    result := new List<UnionCase>()
    result.Add(a)
    result.Add(b)
    return result
}

func MatchCaseList3(a: UnionCase, b: UnionCase, c: UnionCase): List<UnionCase> {
    result := MatchCaseList2(a, b)
    result.Add(c)
    return result
}

func MatchEnumOf(declaredName: string, members: List<EnumMemberInfo>): EnumTypeInfo {
    return new EnumTypeInfo(new EnumDeclarationInfo(declaredName, members, EnumType.Int, 1, 1))
}

func MatchEnumMembers2(a: EnumMemberInfo, b: EnumMemberInfo): List<EnumMemberInfo> {
    result := new List<EnumMemberInfo>()
    result.Add(a)
    result.Add(b)
    return result
}

func MatchIntMember(name: string, value: string): EnumMemberInfo {
    return new EnumMemberInfo(name, 1, 1, EnumMemberValueKind.Integer, value)
}

func MatchStringMember(name: string, value: string): EnumMemberInfo {
    return new EnumMemberInfo(name, 1, 1, EnumMemberValueKind.String, value)
}

func MatchTypeArguments(first: TypeInfo): List<TypeInfo> {
    result := new List<TypeInfo>()
    result.Add(first)
    return result
}

func MatchTypeArguments2(first: TypeInfo, second: TypeInfo): List<TypeInfo> {
    result := MatchTypeArguments(first)
    result.Add(second)
    return result
}

func MatchOnlyMessage(errors: List<CompilerError>): string {
    if errors.Count != 1 {
        return "expected exactly one report, saw " + errors.Count.ToString()
    }

    return errors[0].Message
}

test "a union covered by unguarded case arms is exhaustive and silent" {
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList2(MatchUnionCase("Circle"), MatchUnionCase("Square")))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(MatchCasePattern("Shape.Circle", null)),
        MatchArm(MatchCasePattern("Shape.Square", null))
    ))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "a union missing one case reports it, in DECLARATION order" {
    // The missing list is produced by walking the DECLARATION, so the message names cases in the
    // order the union declares them rather than the order the arms happen to appear.
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList3(
        MatchUnionCase("Circle"),
        MatchUnionCase("Square"),
        MatchUnionCase("Tri")
    ))
    matchExpression := MatchOf(MatchArms1(MatchArm(MatchCasePattern("Shape.Square", null))))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert !matchExpression.IsExhaustive
    assert harness.Errors.Count == 1
    assert harness.Errors[0].Code == ErrorCode.NonExhaustiveMatch
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all cases — missing: Circle, Tri"
}

test "an unguarded wildcard makes a union exhaustive and stops the walk" {
    // The wildcard RETURNS rather than setting a flag, so the arms after it are never examined —
    // which is why a later malformed arm cannot change the verdict.
    //
    // AND THE LATER ARM IS EXACTLY WHAT `NL502` EXISTS TO NAME. This fixture's own subject is an arm
    // written below a catch-all; before the reachability rule landed it asserted SILENCE about it,
    // which was the hole. The claim it was making — that the union walk stops and says nothing about
    // coverage — is now stated precisely: the ONE row is the unreachable arm, and there is no
    // `NL501` beside it.
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList2(MatchUnionCase("Circle"), MatchUnionCase("Square")))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(MatchIdent("_")),
        MatchArm(MatchCasePattern("Other.Nonsense", null))
    ))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 1
    assert harness.Errors[0].Code == ErrorCode.UnreachablePattern
}

test "an undotted binding arm covers a union exactly like the wildcard" {
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList2(MatchUnionCase("Circle"), MatchUnionCase("Square")))
    matchExpression := MatchOf(MatchArms1(MatchArm(MatchIdent("other"))))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "ONE branch answers `_` and a catch-all binding, and a DOTTED arm never reaches it" {
    // THE WILDCARD HAS NO ARM OF ITS OWN. `_` carries no dot, so the undotted branch that treats
    // `other =>` as a catch-all already answers for it; an explicit `_` arm ahead of that branch was
    // dead code and was deleted (020/34's M7 broke 0 of 755 native and 0 of 6,316 estate tests; M7b,
    // which neutralised the surviving branch too, broke 4 and 1). This contract is what M7b measured,
    // written down: the two undotted spellings must both be exhaustive, and the branch must NOT be
    // wide enough to swallow a DOTTED arm — a qualified case name covers ITS case and nothing else.
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList2(MatchUnionCase("Circle"), MatchUnionCase("Square")))

    wildcard := MatchOf(MatchArms1(MatchArm(MatchIdent("_"))))
    harness.Exhaustiveness.Check(wildcard, unionType)
    assert wildcard.IsExhaustive

    binding := MatchOf(MatchArms1(MatchArm(MatchIdent("other"))))
    harness.Exhaustiveness.Check(binding, unionType)
    assert binding.IsExhaustive
    assert harness.Errors.Count == 0

    dotted := MatchOf(MatchArms1(MatchArm(MatchIdent("Shape.Circle"))))
    harness.Exhaustiveness.Check(dotted, unionType)
    assert !dotted.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all cases — missing: Square"
}

test "a GUARDED arm never covers — not even a guarded wildcard" {
    // A guard may be false at run time, so a guarded arm contributes nothing to coverage. This is
    // uniform across all five questions and is checked BEFORE the pattern is looked at.
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList2(MatchUnionCase("Circle"), MatchUnionCase("Square")))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(MatchCasePattern("Shape.Circle", null)),
        MatchGuardedArm(MatchIdent("_"))
    ))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all cases — missing: Square"
}

test "a qualified identifier arm covers its case without a property list" {
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList2(MatchUnionCase("Circle"), MatchUnionCase("Square")))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(MatchIdent("Shape.Circle")),
        MatchArm(MatchIdent("Shape.Square"))
    ))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "an arm qualified by a FOREIGN type covers nothing" {
    // `Other.Circle` names a case this union declares, but through the wrong qualifier. The
    // coverage walk must not credit it — the corpus never produces this shape, so only a contract
    // holds the line.
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList2(MatchUnionCase("Circle"), MatchUnionCase("Square")))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(MatchIdent("Other.Circle")),
        MatchArm(MatchCasePattern("Shape.Square", null))
    ))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all cases — missing: Circle"
}

test "a constrained arm partially covers its case and names the missing nested arm" {
    // THE HINT PATH. `Bad { kind: Kind.Io }` does not cover `Bad`, but the walk sees that the
    // constraint ranges over a nested union and says exactly which nested arm would close it. Zero
    // corpus targets reach this; the whole behaviour rests here and on the fixture set.
    harness := MatchExhaustivenessDefault()
    kind := MatchUnionOf("Kind", MatchCaseList2(MatchUnionCase("Io"), MatchUnionCase("Parse")))
    harness.Scopes.DeclareNestedTypeIfAbsent("Kind", kind)

    outcome := MatchUnionOf("Outcome", MatchCaseList2(
        MatchUnionCase("Ok"),
        MatchUnionCaseWith("Bad", "kind", "Kind")
    ))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(MatchCasePattern("Outcome.Ok", null)),
        MatchArm(MatchCasePattern("Outcome.Bad", MatchPropertyList("kind", MatchIdent("Kind.Io"))))
    ))

    harness.Exhaustiveness.Check(matchExpression, outcome)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all cases — partially covered: Bad (missing nested arm: Outcome.Bad { kind: Kind.Parse }). add 'Outcome.Bad { kind: Kind.Parse }', an unconstrained 'Outcome.Bad' arm, or a wildcard '_' arm."
}

test "constrained arms that between them cover every nested case DO cover the outer case" {
    // Two constrained arms are exhaustive over the nested union, so the outer case is covered
    // outright — the one shape in which a case with no total arm is still not missing.
    harness := MatchExhaustivenessDefault()
    kind := MatchUnionOf("Kind", MatchCaseList2(MatchUnionCase("Io"), MatchUnionCase("Parse")))
    harness.Scopes.DeclareNestedTypeIfAbsent("Kind", kind)

    outcome := MatchUnionOf("Outcome", MatchCaseList2(
        MatchUnionCase("Ok"),
        MatchUnionCaseWith("Bad", "kind", "Kind")
    ))
    matchExpression := MatchOf(MatchArms3(
        MatchArm(MatchCasePattern("Outcome.Ok", null)),
        MatchArm(MatchCasePattern("Outcome.Bad", MatchPropertyList("kind", MatchIdent("Kind.Io")))),
        MatchArm(MatchCasePattern("Outcome.Bad", MatchPropertyList("kind", MatchIdent("Kind.Parse"))))
    ))

    harness.Exhaustiveness.Check(matchExpression, outcome)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "a never-covered case and a partially covered one compose ONE message, missing first" {
    harness := MatchExhaustivenessDefault()
    kind := MatchUnionOf("Kind", MatchCaseList2(MatchUnionCase("Io"), MatchUnionCase("Parse")))
    harness.Scopes.DeclareNestedTypeIfAbsent("Kind", kind)

    outcome := MatchUnionOf("Outcome", MatchCaseList3(
        MatchUnionCase("Ok"),
        MatchUnionCaseWith("Bad", "kind", "Kind"),
        MatchUnionCase("Skipped")
    ))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(MatchCasePattern("Outcome.Ok", null)),
        MatchArm(MatchCasePattern("Outcome.Bad", MatchPropertyList("kind", MatchIdent("Kind.Io"))))
    ))

    harness.Exhaustiveness.Check(matchExpression, outcome)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all cases — missing: Skipped; partially covered: Bad (missing nested arm: Outcome.Bad { kind: Kind.Parse }). add 'Outcome.Bad { kind: Kind.Parse }', an unconstrained 'Outcome.Bad' arm, or a wildcard '_' arm."
}

test "a total arm anywhere in the group settles the case, whatever the constrained ones say" {
    harness := MatchExhaustivenessDefault()
    kind := MatchUnionOf("Kind", MatchCaseList2(MatchUnionCase("Io"), MatchUnionCase("Parse")))
    harness.Scopes.DeclareNestedTypeIfAbsent("Kind", kind)

    outcome := MatchUnionOf("Outcome", MatchCaseList2(
        MatchUnionCase("Ok"),
        MatchUnionCaseWith("Bad", "kind", "Kind")
    ))
    matchExpression := MatchOf(MatchArms3(
        MatchArm(MatchCasePattern("Outcome.Ok", null)),
        MatchArm(MatchCasePattern("Outcome.Bad", MatchPropertyList("kind", MatchIdent("Kind.Io")))),
        MatchArm(MatchCasePattern("Outcome.Bad", MatchPropertyList("kind", MatchIdent("k"))))
    ))

    harness.Exhaustiveness.Check(matchExpression, outcome)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "a GENERIC union instantiation resolves to its definition and is asked the union question" {
    // A closed `Box<int>` is a GenericTypeInfo, not a UnionTypeInfo, so the dispatch reaches it only
    // through the definition lookup — and the substitution it produces is what lets nested case
    // property types close.
    harness := MatchExhaustivenessDefault()
    parameters := new List<TypeParameter>()
    parameters.Add(new TypeParameter("T"))
    generic := new GenericTypeInfo(
        "Box",
        MatchTypeArguments(BuiltInTypes.Int),
        new UnionTypeInfo(new UnionDeclarationInfo(
            "Box",
            parameters,
            MatchCaseList2(MatchUnionCase("Full"), MatchUnionCase("Empty")),
            1,
            1
        ))
    )

    matchExpression := MatchOf(MatchArms1(MatchArm(MatchCasePattern("Box.Full", null))))

    harness.Exhaustiveness.Check(matchExpression, generic)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all cases — missing: Empty"
}

test "a generic instantiation whose ARGUMENT COUNT disagrees is not a union at all" {
    // A definition with one parameter and an instantiation with two is a mismatch, and the answer is
    // "not a union" rather than a partially-bound one — so the match falls through to the
    // catch-all question instead of reporting missing cases.
    harness := MatchExhaustivenessDefault()
    parameters := new List<TypeParameter>()
    parameters.Add(new TypeParameter("T"))
    generic := new GenericTypeInfo(
        "Box",
        MatchTypeArguments2(BuiltInTypes.Int, BuiltInTypes.String),
        new UnionTypeInfo(new UnionDeclarationInfo(
            "Box",
            parameters,
            MatchCaseList2(MatchUnionCase("Full"), MatchUnionCase("Empty")),
            1,
            1
        ))
    )

    matchExpression := MatchOf(MatchArms1(MatchArm(MatchIdent("anything"))))

    harness.Exhaustiveness.Check(matchExpression, generic)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "an enum is covered by qualified member names and reports the rest in declaration order" {
    harness := MatchExhaustivenessDefault()
    enumType := MatchEnumOf("Status", MatchEnumMembers2(
        MatchIntMember("Pending", "0"),
        MatchIntMember("Active", "1")
    ))
    matchExpression := MatchOf(MatchArms1(MatchArm(MatchIdent("Status.Active"))))

    harness.Exhaustiveness.Check(matchExpression, enumType)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all enum members — missing: Pending"
}

test "an enum member qualified by a FOREIGN type covers nothing" {
    // The enum question compares the qualifier to the DECLARED NAME exactly — unlike the union
    // question's three-way lenient match. The asymmetry is deliberate and this pins it.
    harness := MatchExhaustivenessDefault()
    enumType := MatchEnumOf("Status", MatchEnumMembers2(
        MatchIntMember("Pending", "0"),
        MatchIntMember("Active", "1")
    ))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(MatchIdent("Status.Pending")),
        MatchArm(MatchIdent("Other.Active"))
    ))

    harness.Exhaustiveness.Check(matchExpression, enumType)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all enum members — missing: Active"
}

test "an enum is covered by LITERALS in its declared value kind, and only that kind" {
    // An int-valued member is covered by an int literal equal to its value; a string literal of the
    // same text is a different kind and covers nothing.
    harness := MatchExhaustivenessDefault()
    enumType := MatchEnumOf("Status", MatchEnumMembers2(
        MatchIntMember("Pending", "0"),
        MatchIntMember("Active", "1")
    ))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(new LiteralPattern(new IntLiteralExpression("0", 1, 1), 1, 1)),
        MatchArm(new LiteralPattern(new StringLiteralExpression("1", 1, 1), 1, 1))
    ))

    harness.Exhaustiveness.Check(matchExpression, enumType)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all enum members — missing: Active"
}

test "a STRING enum is covered by string literals equal to its declared text" {
    harness := MatchExhaustivenessDefault()
    enumType := MatchEnumOf("Status", MatchEnumMembers2(
        MatchStringMember("Pending", "pending"),
        MatchStringMember("Active", "active")
    ))
    matchExpression := MatchOf(MatchArms2(
        MatchArm(new LiteralPattern(new StringLiteralExpression("pending", 1, 1), 1, 1)),
        MatchArm(new LiteralPattern(new StringLiteralExpression("active", 1, 1), 1, 1))
    ))

    harness.Exhaustiveness.Check(matchExpression, enumType)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "an enum catch-all binding covers everything, an enum wildcard too" {
    harness := MatchExhaustivenessDefault()
    enumType := MatchEnumOf("Status", MatchEnumMembers2(
        MatchIntMember("Pending", "0"),
        MatchIntMember("Active", "1")
    ))

    binding := MatchOf(MatchArms1(MatchArm(MatchIdent("other"))))
    harness.Exhaustiveness.Check(binding, enumType)
    assert binding.IsExhaustive

    wildcard := MatchOf(MatchArms1(MatchArm(MatchIdent("_"))))
    harness.Exhaustiveness.Check(wildcard, enumType)
    assert wildcard.IsExhaustive

    assert harness.Errors.Count == 0
}

test "the ENUM walk answers `_` and a binding through ONE branch too, and not a dotted arm" {
    // The enum walk carried the same dead `_` arm the union walk did, shadowed by the same undotted
    // branch below it, and it was deleted with it. The third arm is the negative half: a qualified
    // member name must still be measured member-by-member rather than read as a catch-all.
    harness := MatchExhaustivenessDefault()
    enumType := MatchEnumOf("Status", MatchEnumMembers2(
        MatchIntMember("Pending", "0"),
        MatchIntMember("Active", "1")
    ))

    wildcard := MatchOf(MatchArms1(MatchArm(MatchIdent("_"))))
    harness.Exhaustiveness.Check(wildcard, enumType)
    assert wildcard.IsExhaustive

    binding := MatchOf(MatchArms1(MatchArm(MatchIdent("anything"))))
    harness.Exhaustiveness.Check(binding, enumType)
    assert binding.IsExhaustive
    assert harness.Errors.Count == 0

    dotted := MatchOf(MatchArms1(MatchArm(MatchIdent("Status.Pending"))))
    harness.Exhaustiveness.Check(dotted, enumType)
    assert !dotted.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all enum members — missing: Active"
}

test "a NULLABLE match needs both the absent and the present arm — the corpus reaches neither" {
    // Zero of the 71 corpus targets ever asked this question. All three missing shapes are pinned
    // here, and the message names the INNER type for the present half.
    harness := MatchExhaustivenessDefault()
    nullableType := new NullableTypeInfo(BuiltInTypes.String)

    presentOnly := MatchOf(MatchArms1(MatchArm(MatchIdent("value"))))
    harness.Exhaustiveness.Check(presentOnly, nullableType)
    assert !presentOnly.IsExhaustive
    assert harness.Errors[0].Message == "This nullable match doesn't cover null — handle both 'null' and a non-null value arm"

    nullOnly := MatchOf(MatchArms1(
        MatchArm(new LiteralPattern(new NullLiteralExpression(1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(nullOnly, nullableType)
    assert !nullOnly.IsExhaustive
    assert harness.Errors[1].Message == "This nullable match doesn't cover present string — handle both 'null' and a non-null value arm"

    neither := MatchOf(MatchArms1(
        MatchArm(new LiteralPattern(new StringLiteralExpression("x", 1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(neither, nullableType)
    assert !neither.IsExhaustive
    assert harness.Errors[2].Message == "This nullable match doesn't cover null and present string — handle both 'null' and a non-null value arm"

    assert harness.Errors.Count == 3
}

test "the PRESENT half of a nullable is covered by any arm that matches every present value" {
    // A binding, a type test the inner type always passes, an empty object pattern, `not null` and
    // `[..]` each match every non-null value, so any of them pairs with a `null` arm.
    harness := MatchExhaustivenessDefault()
    nullableType := new NullableTypeInfo(BuiltInTypes.String)
    nullArm := MatchArm(new LiteralPattern(new NullLiteralExpression(1, 1), 1, 1))

    typeTest := MatchOf(MatchArms2(
        nullArm,
        MatchArm(new TypePattern(new SimpleTypeReference("string", 1, 1), "s", 1, 1))
    ))
    harness.Exhaustiveness.Check(typeTest, nullableType)
    assert typeTest.IsExhaustive

    objectShape := MatchOf(MatchArms2(
        nullArm,
        MatchArm(new ObjectPattern(new List<PropertyPattern>(), 1, 1))
    ))
    harness.Exhaustiveness.Check(objectShape, nullableType)
    assert objectShape.IsExhaustive

    notNull := MatchOf(MatchArms2(
        nullArm,
        MatchArm(new NotPattern(new LiteralPattern(new NullLiteralExpression(1, 1), 1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(notNull, nullableType)
    assert notNull.IsExhaustive

    sliceElements := new List<Pattern>()
    sliceElements.Add(new SlicePattern(null, 1, 1))
    anyList := MatchOf(MatchArms2(
        nullArm,
        MatchArm(new ListPattern(sliceElements, 1, 1))
    ))
    harness.Exhaustiveness.Check(anyList, new NullableTypeInfo(new ArrayTypeInfo(BuiltInTypes.Int)))
    assert anyList.IsExhaustive

    assert harness.Errors.Count == 0
}

test "a present-value arm that matches only SOME values does not cover the present half" {
    // The old reading counted any positional, list or type pattern as "present", so `{ null, (1, _) }`
    // over `(int, int)?` passed check and could fall through at run time. The present half is now the
    // inner type's own value-space question.
    harness := MatchExhaustivenessDefault()
    nullArm := MatchArm(new LiteralPattern(new NullLiteralExpression(1, 1), 1, 1))
    pairType := new NullableTypeInfo(MatchTupleType2(BuiltInTypes.Int, BuiltInTypes.Int))

    oneRow := new List<Pattern>()
    oneRow.Add(new LiteralPattern(new IntLiteralExpression("1", 1, 1), 1, 1))
    oneRow.Add(MatchIdent("_"))
    oneArm := MatchOf(MatchArms2(nullArm, MatchArm(new PositionalPattern(oneRow, 1, 1))))
    harness.Exhaustiveness.Check(oneArm, pairType)
    assert !oneArm.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This nullable match doesn't cover present (int, int) (such as (0, 0)) — handle both 'null' and a non-null value arm"

    bothBound := new List<Pattern>()
    bothBound.Add(MatchIdent("x"))
    bothBound.Add(MatchIdent("y"))
    total := MatchOf(MatchArms3(nullArm, MatchArm(new PositionalPattern(oneRow, 1, 1)), MatchArm(new PositionalPattern(bothBound, 1, 1))))
    harness.Exhaustiveness.Check(total, pairType)
    assert total.IsExhaustive

    // An empty list pattern matches only the empty list.
    emptyList := MatchOf(MatchArms2(nullArm, MatchArm(new ListPattern(new List<Pattern>(), 1, 1))))
    harness.Exhaustiveness.Check(emptyList, new NullableTypeInfo(new ArrayTypeInfo(BuiltInTypes.Int)))
    assert !emptyList.IsExhaustive

    assert harness.Errors.Count == 2
}

test "a nullable scalar's present half is measured like the scalar itself" {
    harness := MatchExhaustivenessDefault()
    nullArm := MatchArm(new LiteralPattern(new NullLiteralExpression(1, 1), 1, 1))
    nullableInt := new NullableTypeInfo(BuiltInTypes.Int)

    tiled := MatchOf(MatchArms3(
        nullArm,
        MatchArm(new RelationalPattern("<", new IntLiteralExpression("0", 1, 1), 1, 1)),
        MatchArm(new RelationalPattern(">=", new IntLiteralExpression("0", 1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(tiled, nullableInt)
    assert tiled.IsExhaustive
    assert harness.Errors.Count == 0

    gap := MatchOf(MatchArms2(nullArm, MatchArm(new RelationalPattern("<", new IntLiteralExpression("0", 1, 1), 1, 1))))
    harness.Exhaustiveness.Check(gap, nullableInt)
    assert !gap.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This nullable match doesn't cover present int (such as 0) — handle both 'null' and a non-null value arm"
}

test "grouping separates relational patterns without changing coverage" {
    harness := MatchExhaustivenessDefault()
    positive := new RelationalPattern(">", new IntLiteralExpression("0", 1, 1), 1, 1)
    group := new List<Pattern>()
    group.Add(positive)
    grouped := new PositionalPattern(group, 1, 1)
    matchExpression := MatchOf(MatchArms2(MatchArm(grouped), MatchArm(new NotPattern(grouped, 1, 1))))
    harness.Exhaustiveness.Check(matchExpression, BuiltInTypes.Int)
    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "a nullable bool can cover null in an or-pattern" {
    harness := MatchExhaustivenessDefault()
    absent := new LiteralPattern(new NullLiteralExpression(1, 1), 1, 1)
    yes := new LiteralPattern(new BoolLiteralExpression(true, 1, 1), 1, 1)
    no := new LiteralPattern(new BoolLiteralExpression(false, 1, 1), 1, 1)
    matchExpression := MatchOf(MatchArms2(MatchArm(new OrPattern(absent, yes, 1, 1)), MatchArm(no)))
    harness.Exhaustiveness.Check(matchExpression, new NullableTypeInfo(BuiltInTypes.Bool))
    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

func MatchTupleType2(first: TypeInfo, second: TypeInfo): TupleTypeInfo {
    elements := new List<TupleTypeElementInfo>()
    elements.Add(new TupleTypeElementInfo(null, first))
    elements.Add(new TupleTypeElementInfo(null, second))
    return new TupleTypeInfo(elements)
}

test "a DOTTED identifier covers neither half of a nullable" {
    // In the nullable question a dotted identifier is a qualified name, not a binding, so it is not
    // the present half — and it is not `_`, so it is not both halves either.
    harness := MatchExhaustivenessDefault()
    nullableType := new NullableTypeInfo(BuiltInTypes.String)
    matchExpression := MatchOf(MatchArms2(
        MatchArm(new LiteralPattern(new NullLiteralExpression(1, 1), 1, 1)),
        MatchArm(MatchIdent("Status.Active"))
    ))

    harness.Exhaustiveness.Check(matchExpression, nullableType)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This nullable match doesn't cover present string — handle both 'null' and a non-null value arm"
}

test "an ANONYMOUS UNION is covered by ASSIGNABILITY, so one pattern can cover several arms" {
    // The other question the corpus never asks. `object` is assignable-from every arm, so a single
    // type pattern covers a two-arm union — a name-matched walk could not produce that.
    harness := MatchExhaustivenessDefault()
    arms := new List<TypeInfo>()
    arms.Add(BuiltInTypes.String)
    arms.Add(BuiltInTypes.Int)
    unionType := new AnonymousUnionTypeInfo(arms)

    matchExpression := MatchOf(MatchArms1(
        MatchArm(new TypePattern(new SimpleTypeReference("object", 1, 1), "o", 1, 1))
    ))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
}

test "an anonymous union names its UNCOVERED arms, in arm order" {
    harness := MatchExhaustivenessDefault()
    arms := new List<TypeInfo>()
    arms.Add(BuiltInTypes.Int)
    arms.Add(BuiltInTypes.String)
    unionType := new AnonymousUnionTypeInfo(arms)

    matchExpression := MatchOf(MatchArms1(
        MatchArm(new TypePattern(new SimpleTypeReference("int", 1, 1), "i", 1, 1))
    ))

    harness.Exhaustiveness.Check(matchExpression, unionType)

    assert !matchExpression.IsExhaustive
    assert MatchOnlyMessage(harness.Errors) == "This match doesn't cover all anonymous union arms — missing: string"
}

test "an anonymous union's catch-all binding covers it, and a guarded type test does not" {
    harness := MatchExhaustivenessDefault()
    arms := new List<TypeInfo>()
    arms.Add(BuiltInTypes.Int)
    arms.Add(BuiltInTypes.String)

    covered := MatchOf(MatchArms1(MatchArm(MatchIdent("anything"))))
    harness.Exhaustiveness.Check(covered, new AnonymousUnionTypeInfo(arms))
    assert covered.IsExhaustive
    assert harness.Errors.Count == 0

    guarded := MatchOf(MatchArms2(
        MatchArm(new TypePattern(new SimpleTypeReference("int", 1, 1), "i", 1, 1)),
        MatchGuardedArm(new TypePattern(new SimpleTypeReference("string", 1, 1), "s", 1, 1))
    ))
    harness.Exhaustiveness.Check(guarded, new AnonymousUnionTypeInfo(arms))
    assert !guarded.IsExhaustive
    assert harness.Errors.Count == 1
}

test "a bare name that names a type reads as a type test, and any other name stays a binding" {
    // `int => ...` is a type test with no binding, not a catch-all named `int`. Reading it as a
    // binding made every later arm unreachable (NL502).
    harness := MatchExhaustivenessDefault()
    matchExpression := MatchOf(MatchArms3(
        MatchArm(MatchIdent("int")),
        MatchArm(new PositionalPattern(MatchPatternList2(MatchIdent("string"), MatchIdent("rest")), 1, 1)),
        MatchArm(MatchIdent("other"))
    ))

    harness.Exhaustiveness.ReadTypeNamePatterns(matchExpression)

    typeArm := matchExpression.Cases[0].Pattern as TypePattern
    assert typeArm != null
    assert typeArm.BindingName == null
    simpleType := typeArm.Type as SimpleTypeReference
    assert simpleType != null
    assert simpleType.Name == "int"

    positional := matchExpression.Cases[1].Pattern as PositionalPattern
    assert positional != null
    assert positional.Patterns[0] is TypePattern
    assert positional.Patterns[1] is IdentifierPattern

    assert matchExpression.Cases[2].Pattern is IdentifierPattern
    assert MatchExhaustivenessHasCatchAll(harness, matchExpression)
    assert harness.Errors.Count == 0
}

func MatchPatternList2(a: Pattern, b: Pattern): List<Pattern> {
    result := new List<Pattern>()
    result.Add(a)
    result.Add(b)
    return result
}

func MatchExhaustivenessHasCatchAll(harness: MatchExhaustivenessHarness, matchExpression: MatchExpression): bool {
    harness.Exhaustiveness.Check(matchExpression, BuiltInTypes.Object)
    return matchExpression.IsExhaustive
}

test "a scalar scrutinee is exhaustive through a catch-all, and REPORTS a value no arm covers" {
    // The fifth question. A catch-all settles it; without one, the value space is measured and a
    // value no unguarded arm matches is named. This was silent before (GitHub #305): an `int` or
    // `bool` match with a gap compiled and threw "No matching case" at run time.
    harness := MatchExhaustivenessDefault()

    withCatchAll := MatchOf(MatchArms2(
        MatchArm(new LiteralPattern(new IntLiteralExpression("1", 1, 1), 1, 1)),
        MatchArm(MatchIdent("rest"))
    ))
    harness.Exhaustiveness.Check(withCatchAll, BuiltInTypes.Int)
    assert withCatchAll.IsExhaustive
    assert harness.Errors.Count == 0

    without := MatchOf(MatchArms1(
        MatchArm(new LiteralPattern(new IntLiteralExpression("1", 1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(without, BuiltInTypes.Int)
    assert !without.IsExhaustive
    assert harness.Errors.Count == 1
    assert harness.Errors[0].Code == ErrorCode.NonExhaustiveMatch
    assert harness.Errors[0].Message.Contains("missing: 0")
}

test "a GUARDED catch-all never covers a scalar, so the match is reported" {
    harness := MatchExhaustivenessDefault()
    guardedOnly := MatchOf(MatchArms1(MatchGuardedArm(MatchIdent("_"))))
    harness.Exhaustiveness.Check(guardedOnly, BuiltInTypes.Int)
    assert !guardedOnly.IsExhaustive
    assert harness.Errors.Count == 1
    assert harness.Errors[0].Code == ErrorCode.NonExhaustiveMatch
    assert harness.Errors[0].Suggestion != null
    suggestion: string = harness.Errors[0].Suggestion ?? ""
    assert suggestion.Contains("never counts toward coverage")
}

test "a bool is covered by `true` and `false`, and a missing one is NAMED" {
    harness := MatchExhaustivenessDefault()
    both := MatchOf(MatchArms2(
        MatchArm(new LiteralPattern(new BoolLiteralExpression(true, 1, 1), 1, 1)),
        MatchArm(new LiteralPattern(new BoolLiteralExpression(false, 1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(both, BuiltInTypes.Bool)
    assert both.IsExhaustive
    assert harness.Errors.Count == 0

    onlyTrue := MatchOf(MatchArms1(MatchArm(new LiteralPattern(new BoolLiteralExpression(true, 1, 1), 1, 1))))
    harness.Exhaustiveness.Check(onlyTrue, BuiltInTypes.Bool)
    assert !onlyTrue.IsExhaustive
    assert MatchOnlyMessage(harness.Errors).Contains("missing: false")
}

test "relational arms that tile an int's range ARE exhaustive, and a gap between them is named" {
    harness := MatchExhaustivenessDefault()
    tiled := MatchOf(MatchArms3(
        MatchArm(new RelationalPattern("<", new IntLiteralExpression("0", 1, 1), 1, 1)),
        MatchArm(new LiteralPattern(new IntLiteralExpression("0", 1, 1), 1, 1)),
        MatchArm(new RelationalPattern(">", new IntLiteralExpression("0", 1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(tiled, BuiltInTypes.Int)
    assert tiled.IsExhaustive
    assert harness.Errors.Count == 0

    gap := MatchOf(MatchArms2(
        MatchArm(new RelationalPattern("<", new IntLiteralExpression("0", 1, 1), 1, 1)),
        MatchArm(new RelationalPattern(">", new IntLiteralExpression("0", 1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(gap, BuiltInTypes.Int)
    assert !gap.IsExhaustive
    assert MatchOnlyMessage(harness.Errors).Contains("missing: 0")
}

test "`not 0` and `0` cover an int between them" {
    harness := MatchExhaustivenessDefault()
    complement := MatchOf(MatchArms2(
        MatchArm(new NotPattern(new LiteralPattern(new IntLiteralExpression("0", 1, 1), 1, 1), 1, 1)),
        MatchArm(new LiteralPattern(new IntLiteralExpression("0", 1, 1), 1, 1))
    ))
    harness.Exhaustiveness.Check(complement, BuiltInTypes.Int)
    assert complement.IsExhaustive
    assert harness.Errors.Count == 0
}

test "a tuple match closed by an all-binding arm is settled without cutting every column" {
    // 1,500 `(i, _)` arms, 1,500 `(_, j)` arms and a final `(x, y)`: the walk used to cut both columns
    // at every literal and cost time cubic in the arm count (about 3 minutes at 3,200 of each).
    harness := MatchExhaustivenessDefault()
    cases := new List<MatchCase>()
    index := 0
    while index < 1500 {
        left := new List<Pattern>()
        left.Add(new LiteralPattern(new IntLiteralExpression(index.ToString(), 1, 1), 1, 1))
        left.Add(MatchIdent("_"))
        cases.Add(MatchArm(new PositionalPattern(left, 1, 1)))
        index = index + 1
    }

    index = 0
    while index < 1500 {
        right := new List<Pattern>()
        right.Add(MatchIdent("_"))
        right.Add(new LiteralPattern(new IntLiteralExpression(index.ToString(), 1, 1), 1, 1))
        cases.Add(MatchArm(new PositionalPattern(right, 1, 1)))
        index = index + 1
    }

    closing := new List<Pattern>()
    closing.Add(MatchIdent("x"))
    closing.Add(new LiteralPattern(new IntLiteralExpression("7", 1, 1), 1, 1))
    cases.Add(MatchArm(new PositionalPattern(closing, 1, 1)))
    catchAll := new List<Pattern>()
    catchAll.Add(MatchIdent("x"))
    catchAll.Add(MatchIdent("y"))
    cases.Add(MatchArm(new PositionalPattern(catchAll, 1, 1)))

    started := DateTime.UtcNow
    matchExpression := MatchOf(cases)
    harness.Exhaustiveness.Check(matchExpression, MatchTupleType2(BuiltInTypes.Int, BuiltInTypes.Int))
    elapsed := DateTime.UtcNow - started
    assert matchExpression.IsExhaustive
    assert harness.Errors.Count == 0
    assert elapsed.TotalSeconds < 5.0, "tuple walk took " + elapsed.TotalSeconds.ToString() + "s"

    // The same arms WITHOUT the closing catch-all still leave a gap, and it is still named.
    cases.RemoveAt(cases.Count - 1)
    gapMatch := MatchOf(cases)
    harness.Exhaustiveness.Check(gapMatch, MatchTupleType2(BuiltInTypes.Int, BuiltInTypes.Int))
    assert !gapMatch.IsExhaustive
    assert MatchOnlyMessage(harness.Errors).Contains("missing: (-1, -1)")
}

test "a string has no enumerable value space, so only a catch-all covers it" {
    harness := MatchExhaustivenessDefault()
    literalOnly := MatchOf(MatchArms1(MatchArm(new LiteralPattern(new StringLiteralExpression("a", 1, 1), 1, 1))))
    harness.Exhaustiveness.Check(literalOnly, BuiltInTypes.String)
    assert !literalOnly.IsExhaustive
    assert MatchOnlyMessage(harness.Errors).Contains("a value none of its arms names")
}

test "the declared-union resolution answers a bare union under NO substitution" {
    harness := MatchExhaustivenessDefault()
    unionType := MatchUnionOf("Shape", MatchCaseList2(MatchUnionCase("Circle"), MatchUnionCase("Square")))

    substitution: Dictionary<string, TypeInfo>? = null
    resolved := harness.Exhaustiveness.ResolveDeclaredUnionType(unionType, out substitution)

    assert resolved != null
    assert resolved.Declaration.Name == "Shape"
    assert substitution == null
}

test "the declared-union resolution binds a generic instantiation's arguments by parameter name" {
    // The substitution is what a nested case property type is resolved under, so its KEYS must be
    // the definition's parameter names and its values the instantiation's arguments, in order.
    harness := MatchExhaustivenessDefault()
    parameters := new List<TypeParameter>()
    parameters.Add(new TypeParameter("T"))
    generic := new GenericTypeInfo(
        "Box",
        MatchTypeArguments(BuiltInTypes.Int),
        new UnionTypeInfo(new UnionDeclarationInfo(
            "Box",
            parameters,
            MatchCaseList2(MatchUnionCase("Full"), MatchUnionCase("Empty")),
            1,
            1
        ))
    )

    substitution: Dictionary<string, TypeInfo>? = null
    resolved := harness.Exhaustiveness.ResolveDeclaredUnionType(generic, out substitution)

    assert resolved != null
    assert resolved.Declaration.Name == "Box"
    assert substitution != null
    assert substitution.Count == 1
    bound: TypeInfo = BuiltInTypes.Unknown
    assert substitution.TryGetValue("T", out bound)
    assert BuiltInTypes.Is(bound, BuiltInTypes.Int)
}

test "a non-union type resolves to no declared union" {
    harness := MatchExhaustivenessDefault()
    substitution: Dictionary<string, TypeInfo>? = null
    assert harness.Exhaustiveness.ResolveDeclaredUnionType(BuiltInTypes.Int, out substitution) == null
    assert substitution == null
}

// ---------------------------------------------------------------------------------------------
// AN ARM WRITTEN AFTER A CATCH-ALL (`NL502`)
//
//     match n {
//         _ => "any",
//         1 => "one"     // never runs, and `nlc check` said nothing at all
//     }
//
// The reordering mistake is the commonest way to break a `match`, and it compiled to a program that
// quietly ignored an arm its author believed in. NL502 was in the catalog the whole time with
// nothing reporting it.
//
// THE TEST IS SYNTACTIC AND TOTAL, which is why it needs no types and cannot be wrong: an UNGUARDED
// undotted binding matches every value of every type. It is the same predicate `Check`'s own
// catch-all tail uses to declare a match exhaustive, read here for the opposite purpose.
// ---------------------------------------------------------------------------------------------

func MatchIdentAt(name: string, line: int, column: int): Pattern {
    return new IdentifierPattern(name, line, column)
}

func MatchArmAt(pattern: Pattern): MatchCase {
    return new MatchCase(pattern, null, MatchArmBody())
}

func MatchGuardedArmAt(pattern: Pattern): MatchCase {
    return new MatchCase(pattern, new BoolLiteralExpression(true, 1, 1), MatchArmBody())
}

func MatchReachabilityCodes(errors: List<CompilerError>): string {
    joined := ""
    index := 0
    while index < errors.Count {
        if index > 0 {
            joined = joined + ","
        }

        codeValue: int = (int)errors[index].Code
        joined = joined + codeValue.ToString() + "@" + errors[index].Line.ToString()
        index = index + 1
    }

    return joined
}

test "an arm after an unguarded WILDCARD is refused, naming the line that already covers it" {
    harness := MatchExhaustivenessDefault()
    arms := MatchArms2(MatchArmAt(MatchIdentAt("_", 3, 9)), MatchArmAt(MatchIdentAt("one", 4, 9)))
    harness.Exhaustiveness.Check(MatchOf(arms), BuiltInTypes.Int)

    assert harness.Errors.Count == 1
    assert harness.Errors[0].Code == ErrorCode.UnreachablePattern
    assert harness.Errors[0].Message == "This arm can never be reached — the '_' arm on line 3 already matches every value"
    assert harness.Errors[0].Suggestion == "Move this arm ABOVE the '_' arm on line 3, or delete it. A catch-all belongs last."
    // The squiggle is on the DEAD arm's own pattern, not on the `match` keyword.
    assert harness.Errors[0].Line == 4
    assert harness.Errors[0].Column == 9
    assert harness.Errors[0].Length == 3
}

// ONE REPORT PER DEAD ARM, which is the shape `csc` produces for the same program (CS8510, once per
// unreachable arm). A single report naming the first would leave the reader to find the rest.
test "EVERY arm below the catch-all is reported, and all of them name the same dominating line" {
    harness := MatchExhaustivenessDefault()
    arms := MatchArms3(MatchArmAt(MatchIdentAt("_", 3, 9)), MatchArmAt(MatchIdentAt("one", 4, 9)), MatchArmAt(MatchIdentAt("two", 5, 9)))
    harness.Exhaustiveness.Check(MatchOf(arms), BuiltInTypes.Int)

    assert MatchReachabilityCodes(harness.Errors) == "502@4,502@5"
}

// A PLAIN BINDING IS A CATCH-ALL TOO. `n => ...` matches every value exactly as `_` does, and the
// message names what the reader wrote rather than normalising it to `_`.
test "a NAMED binding dominates as surely as `_`, and is named as it was written" {
    harness := MatchExhaustivenessDefault()
    arms := MatchArms2(MatchArmAt(MatchIdentAt("other", 3, 9)), MatchArmAt(MatchIdentAt("one", 4, 9)))
    harness.Exhaustiveness.Check(MatchOf(arms), BuiltInTypes.Int)

    assert harness.Errors.Count == 1
    assert harness.Errors[0].Message == "This arm can never be reached — the 'other' arm on line 3 already matches every value"
}

// A LITERAL ARM IS THE NON-TOTAL ONE, AND SPELLING IT AS AN IDENTIFIER IS A DIFFERENT PROGRAM.
// `1 => "one"` parses to a `LiteralPattern`; an `IdentifierPattern` NAMED "one" is a BINDING, which
// matches every value. This fixture's first draft used the latter to stand for the former and
// therefore built `one => ..., _ => ...` — two catch-alls, the second unreachable — and the rule
// reported it. The rule was right; the fixture was a different program.
func MatchLiteralAt(value: string, line: int, column: int): Pattern {
    literal: Expression = new IntLiteralExpression(value, line, column)
    pattern: Pattern = new LiteralPattern(literal, line, column)
    return pattern
}

test "the legal orders stay SILENT" {
    // A catch-all LAST is the ordinary shape.
    last := MatchExhaustivenessDefault()
    last.Exhaustiveness.Check(MatchOf(MatchArms2(MatchArmAt(MatchLiteralAt("1", 3, 9)), MatchArmAt(MatchIdentAt("_", 4, 9)))), BuiltInTypes.Int)
    assert last.Errors.Count == 0

    // A GUARD makes an arm conditional, so a guarded catch-all dominates nothing.
    // The match is not exhaustive (no unguarded arm covers anything but `1`), so NL501 is the only
    // report — never NL502 for the literal below the guarded binding.
    guarded := MatchExhaustivenessDefault()
    guarded.Exhaustiveness.Check(MatchOf(MatchArms2(MatchGuardedArmAt(MatchIdentAt("big", 3, 9)), MatchArmAt(MatchLiteralAt("1", 4, 9)))), BuiltInTypes.Int)
    assert guarded.Errors.Count == 1
    assert guarded.Errors[0].Code == ErrorCode.NonExhaustiveMatch

    // A DOTTED name is a union case, not a binding, and covers only itself — again a gap, never a
    // dominated arm.
    dotted := MatchExhaustivenessDefault()
    dotted.Exhaustiveness.Check(MatchOf(MatchArms2(MatchArmAt(MatchIdentAt("Result.Success", 3, 9)), MatchArmAt(MatchLiteralAt("1", 4, 9)))), BuiltInTypes.Int)
    assert dotted.Errors.Count == 1
    assert dotted.Errors[0].Code == ErrorCode.NonExhaustiveMatch

    // A single arm has nothing below it.
    single := MatchExhaustivenessDefault()
    single.Exhaustiveness.Check(MatchOf(MatchArms1(MatchArmAt(MatchIdentAt("_", 3, 9)))), BuiltInTypes.Int)
    assert single.Errors.Count == 0
}

// The squiggle width comes from the node alone, and a shape whose written width cannot be measured
// underlines one character rather than guessing a width the source may not have.
test "the arm's squiggle is as wide as the pattern the reader wrote, or one character" {
    assert AnalyzerMatchExhaustiveness.PatternSpanLength(MatchIdentAt("_", 1, 1)) == 1
    assert AnalyzerMatchExhaustiveness.PatternSpanLength(MatchIdentAt("other", 1, 1)) == 5
    assert AnalyzerMatchExhaustiveness.PatternSpanLength(MatchCasePattern("Success", null)) == 7

    literal: Pattern = new LiteralPattern(new IntLiteralExpression("1", 1, 1), 1, 1)
    assert AnalyzerMatchExhaustiveness.PatternSpanLength(literal) == 1
}
