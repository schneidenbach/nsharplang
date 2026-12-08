namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import NSharpLang.Compiler.Ast


// WHAT THE ANALYZER BELIEVES ABOUT NULL AT A POINT IN THE PROGRAM — the null-state authority, the
// flow type it induces, and the NL905 report.
//
// SIX QUESTIONS AND ONE DIAGNOSTIC, and they compose in exactly one direction. What is this
// expression's null state? — the syntax answers it outright for a literal, a `new`, an array, a
// lambda and an interpolation, a null-conditional access answers MAYBE-NULL whatever its receiver
// says, and everything else falls back to the recorded fact for its stable path and then to the
// TYPE's default. What is a type's default null state? — `null` is null, a nullable is maybe-null,
// an unknown is unknown, and a REFLECTED type splits on whether the CLR calls it a value type. Is a
// state unsafe to dereference? — null and maybe-null are, oblivious is not. What TYPE does the flow
// state induce? — a not-null nullable reads as its inner type, and nothing else changes. And what
// does an assignment do to the fact? — it invalidates everything derived from the path and records
// the value's own state, defaulting to the TARGET's type when the value's state is unknown. And what
// does an UNWRAP leave behind? — `must e` and `e ?? throw` both prove `e` was not null on the path
// that survived them, recorded against `e`'s stable path exactly as a guard clause's fact is.
//
// THE SUPPRESSION FLAG IS PART OF THIS OWNER, NOT OF ITS CALLER. Two places analyse an expression
// while deliberately NOT collapsing a not-null nullable to its inner type — the semantic-model
// preserving read, and an assignment TARGET, which must keep its declared nullability so the
// assignment's own conversion check sees the real type. Both save and restore it around one call,
// so it is ambient state with a stack discipline, and it lives beside the one member that reads it.
//
// THE REPORT LOG IS DELIBERATELY NOT REBUILT WITH THE TOOLSET, for the same reason the callable
// reference log is not: a log rebuilt with its reader would forget what it had already said and
// squiggle the same dereference twice. It is cleared once per analysis, from the same reset block
// that clears the error list.
//
// THIS OWNER RE-ENTERS NOTHING EITHER. It reads the AST and five already-N# collaborators — the
// scope stack's null facts, the declaration context's alias resolution, the span calculator, the
// stable-path facts and the diagnostic sink — and it never asks what an expression's type is. The
// TYPE is always handed in by the caller that already computed it.
class AnalyzerNullFlow {
    diagnosticsValue: AnalyzerDiagnosticSink
    spansValue: AnalyzerDiagnosticSpans
    scopesValue: AnalyzerScopeStack
    declarationContextValue: AnalyzerDeclarationContext
    reportedDiagnostics: HashSet<ValueTuple<int, int, string, string>>
    narrowedNullableOrigins: Dictionary<object, NullableTypeInfo>
    hasValueTestPaths: Dictionary<object, string>
    suppressedFlowTypeNodeValue: Expression?

    constructor(diagnostics: AnalyzerDiagnosticSink, spans: AnalyzerDiagnosticSpans, scopes: AnalyzerScopeStack, declarationContext: AnalyzerDeclarationContext) {
        diagnosticsValue = diagnostics
        spansValue = spans
        scopesValue = scopes
        declarationContextValue = declarationContext
        reportedDiagnostics = new HashSet<ValueTuple<int, int, string, string>>()
        narrowedNullableOrigins = new Dictionary<object, NullableTypeInfo>()
        hasValueTestPaths = new Dictionary<object, string>()
        suppressedFlowTypeNodeValue = null
    }

    // THE ONE EXPRESSION WHOSE NOT-NULL NULLABLE MUST NOT COLLAPSE. Its two setters — the left
    // operand of `??` and the target of an assignment — save the previous node and restore it when
    // their walk answers, so this is a stack discipline expressed as a property rather than a field
    // the analyzer reaches into.
    //
    // IT IS A NODE AND NOT A FLAG, because what is being preserved is the type of THAT expression and
    // of nothing inside it. `??` asks whether its left side can be null, and a target names a storage
    // location whose declared type is what is written to; both are questions about the operand
    // itself. Everything NESTED in it — a call argument, a receiver, an index — is an ordinary read
    // and reads as narrowly as the flow has proved. A flag in force for the whole walk refused
    // `Take(n) ?? ""` inside `if n != null` with an NL202 that called `n` a `B?`, and did the same to
    // `arr[Index(n)] = 1`.
    SuppressedFlowTypeNode: Expression? => suppressedFlowTypeNodeValue

    func SetSuppressedFlowTypeNode(node: Expression?) {
        suppressedFlowTypeNodeValue = node
    }

    // WHETHER `expr` IS THE SUPPRESSED NODE, looking through the parentheses around it: `(x) ?? y`
    // asks the same question of `x` that `x ?? y` does, and the parenthesized node's own answer is
    // built from its inner one. THE ANSWER IS BY IDENTITY, not by position or text — the same
    // substitution `RecordNarrowedNullableOrigin` makes, for the same reason.
    func IsFlowTypeSuppressed(expr: Expression): bool {
        candidate := suppressedFlowTypeNodeValue
        while candidate != null {
            if Object.ReferenceEquals(candidate, expr) {
                return true
            }

            parenthesized := candidate as ParenthesizedExpression
            if parenthesized == null {
                return false
            }

            candidate = parenthesized.Inner
        }

        return false
    }

    // One call per analysis, from the same reset block that clears the error list.
    func BeginAnalysis() {
        suppressedFlowTypeNodeValue = null
        reportedDiagnostics.Clear()
        narrowedNullableOrigins.Clear()
        hasValueTestPaths.Clear()
    }

    // `Nullable<T>.HasValue` IS A NULL TEST, WRITTEN DOWN WHERE THE BINDER DECIDED IT WAS ONE.
    //
    // `x.HasValue` proves exactly what `x != null` proves — not-null when true, null when false — and
    // it proves it about the same stable PATH, so a local, a parameter and a member path like
    // `h.Slot` are all narrowed by it the way the comparison narrows them. Whether a `.HasValue` IS
    // that test is a binding question, not a spelling one: a reference `T?` is an annotation, and a
    // class that declares its own `HasValue` proves nothing about its receiver. So the member-access
    // arm records the node when — and only when — it bound the name to `Nullable<T>`'s own member,
    // and the narrowing writer reads the verdict back when it meets the same node in a condition,
    // the same gap a call's conditional postconditions bridge.
    //
    // A `?.` link is not recorded: `x?.HasValue` and `a?.B.HasValue` test a receiver the chain may
    // never have reached, so their result is a lifted `bool?` and not this test.
    func RecordNullableHasValueTest(member: MemberAccessExpression) {
        if member.IsNullConditional || AnalyzerNullConditionalChainFacts.IsMemberContinuation(member) {
            return
        }

        path := AnalyzerDiagnosticSpanFacts.TryGetStableNullPath(member.Object)
        if path == null {
            return
        }

        hasValueTestPaths[member] = path
    }

    // The receiver path a recorded `HasValue` test narrows, and null for every other member access.
    func NullableHasValueTestPath(member: MemberAccessExpression): string? {
        path: string? = null
        if hasValueTestPaths.TryGetValue(member, out path) {
            return path
        }

        return null
    }

    // WHAT THE COLLAPSE COLLAPSED, WRITTEN DOWN AT THE ONE POINT BOTH TYPES EXIST.
    //
    // `ApplyNullabilityFlowType` is the only place a proved-not-null `T?` becomes its `T`, and after
    // it has run the narrower type is all a later reader has. A reader that needs to know it is
    // looking at a NULLABLE — `.Value` is the unwrap and not a member of `int`, `.GetValueOrDefault`
    // is declared on `Nullable<int>` and not on `int` — therefore cannot reconstruct the question
    // from the type alone, so the collapse records its own input.
    //
    // THIS IS THE MEMBER-PATH HALF OF THE NARROWED-ORIGIN RULE, and it exists because a member path
    // is narrowed differently from a local. A local is narrowed in the SYMBOL TABLE — the branch
    // scope rebinds the name to the inner type — so nothing collapses at the read and the
    // declaration is found by walking out of the scopes. `h.Slot`'s declared member type belongs to
    // `Holder` and is not the scope's to rebind, so a path is narrowed by a null FACT alone and the
    // collapse at the read is the only trace of what it used to be.
    //
    // THE KEY IS THE NODE'S IDENTITY, not its position: a line and column are not unique across the
    // files of one analysis, and an AST node is. No AST type overrides `Equals`, so `object`'s
    // reference identity is what the dictionary calls — the same substitution `LinterWalk`'s
    // recursion guard makes for the same reason.
    func RecordNarrowedNullableOrigin(expr: Expression, declaredType: TypeInfo, flowType: TypeInfo) {
        declaredNullable := declaredType as NullableTypeInfo
        if declaredNullable == null || Object.ReferenceEquals(declaredType, flowType) {
            return
        }

        narrowedNullableOrigins[expr] = declaredNullable
    }

    // THE NULLABLE A RECEIVER WAS DECLARED WITH, WHEN THE FLOW IS READING IT NARROWER — asked two
    // ways, because a narrowed LOCAL and a narrowed member PATH are narrowed by different machinery
    // and leave their evidence in different places.
    //
    // A LOCAL is narrowed in the SYMBOL TABLE: the branch scope rebinds the name to the inner type,
    // so the read collapses nothing and the DECLARATION has to be walked out to. A scope that binds
    // the name to something not nullable does not stop that walk — that binding IS the narrowing,
    // and what is wanted is what was narrowed.
    //
    // A MEMBER PATH is not the scope's to rebind, so it carries a null FACT instead and the flow
    // type collapses at the read; the collapse recorded what it collapsed, and that is the trace
    // read back here. Without the second way `h.Slot.Value` inside `if h.Slot != null` reported
    // NL303 "Member 'Value' not found on type 'int'" for the same `.Value` a narrowed local
    // answered, and `h.Slot.GetValueOrDefault()` reported it for a member `int` never declares.
    //
    // EITHER WAY THE ANSWER IS CHECKED BY TYPE IDENTITY WITH THE ORIGIN'S INNER TYPE, and not by the
    // receiver belonging to some family of types: this receiver IS the narrowed form of that
    // nullable, whatever family it is in. A narrowed `(Uri: string, Line: int)?` is a `TupleTypeInfo`
    // and is not "primitive-like", and its `.Value` means the unwrap exactly as an `int?`'s does.
    func NarrowedNullableOrigin(receiver: Expression?, receiverType: TypeInfo): NullableTypeInfo? {
        if receiver == null {
            return null
        }

        identifier := receiver as IdentifierExpression
        if identifier != null {
            declared := scopesValue.FindEnclosingNullableSymbol(identifier.Name)
            if declared != null && TypeInfoIdentityFacts.AreEqual(declared.InnerType, receiverType) {
                return declared
            }

            return null
        }

        collapsed: NullableTypeInfo? = null
        if !narrowedNullableOrigins.TryGetValue(receiver, out collapsed) || collapsed == null {
            return null
        }

        if !TypeInfoIdentityFacts.AreEqual(collapsed.InnerType, receiverType) {
            return null
        }

        return collapsed
    }

    // THE FLOW TYPE. A nullable the flow has proved not-null reads as its inner type; everything
    // else reads as itself. The suppressed node alone keeps its nullable — its descendants do not.
    //
    // `Analyzer.cs` took the EXPRESSION here and never read it, because its suppression was a flag
    // over the whole walk. It is read now: the expression is how the suppressed operand is told
    // apart from the reads nested inside it.
    func ApplyNullabilityFlowType(expr: Expression, expressionType: TypeInfo, nullState: NullState): TypeInfo {
        if IsFlowTypeSuppressed(expr) {
            return expressionType
        }

        nullable := expressionType as NullableTypeInfo
        if nullState == NullState.NotNull && nullable != null {
            return NullabilityMetadataCore.TransferReferencedNullabilityOrigins(expressionType, nullable.InnerType)
        }

        return expressionType
    }

    // THE STATE OF ONE EXPRESSION. The syntactic answers come first and they are unconditional —
    // what a `null` literal or a `new` evaluates to does not depend on any recorded fact. Only after
    // those does the recorded fact for the expression's STABLE PATH get a say, and only after that
    // the type's own default.
    func GetExpressionNullState(expr: Expression, expressionType: TypeInfo): NullState {
        nullLiteral := expr as NullLiteralExpression
        if nullLiteral != null {
            return NullState.Null
        }

        if (expr as DefaultExpression) != null {
            resolved := declarationContextValue.ResolveDeclaredAlias(expressionType)
            if (resolved as NullableTypeInfo) != null || BuiltInTypes.Is(resolved, BuiltInTypes.Null) || AnalyzerConversionFacts.IsDefinitelyReferenceType(resolved) {
                return NullState.Null
            }
        }

        newExpression := expr as NewExpression
        arrayLiteral := expr as ArrayLiteralExpression
        lambda := expr as LambdaExpression
        interpolated := expr as InterpolatedStringExpression
        if newExpression != null || arrayLiteral != null || lambda != null || interpolated != null {
            return NullState.NotNull
        }

        stringLiteral := expr as StringLiteralExpression
        intLiteral := expr as IntLiteralExpression
        floatLiteral := expr as FloatLiteralExpression
        charLiteral := expr as CharLiteralExpression
        boolLiteral := expr as BoolLiteralExpression
        typeOfExpression := expr as TypeOfExpression
        nameofExpression := expr as NameofExpression
        if stringLiteral != null || intLiteral != null || floatLiteral != null || charLiteral != null || boolLiteral != null || typeOfExpression != null || nameofExpression != null {
            return NullState.NotNull
        }

        parenthesized := expr as ParenthesizedExpression
        if parenthesized != null {
            return GetExpressionNullState(parenthesized.Inner, expressionType)
        }

        memberAccess := expr as MemberAccessExpression
        if memberAccess != null && memberAccess.IsNullConditional {
            return NullState.MaybeNull
        }

        indexAccess := expr as IndexAccessExpression
        if indexAccess != null && indexAccess.IsNullConditional {
            return NullState.MaybeNull
        }

        path := AnalyzerDiagnosticSpanFacts.TryGetStableNullPath(expr)
        if path != null && scopesValue.HasNullState(path) {
            return scopesValue.NullStateOrUnknown(path)
        }

        return GetDefaultNullState(expressionType)
    }

    // THE STATE A TYPE IMPLIES WITH NO FLOW FACT AT ALL. The reflected arm is the interesting one:
    // a CLR value type that is not `Nullable<T>` can never be null and is NOT-NULL, while every
    // other reflected type is OBLIVIOUS rather than not-null — external metadata the analyzer has
    // not been told the nullability of must not produce a confident answer in either direction.
    func GetDefaultNullState(typeInfo: TypeInfo): NullState {
        return NullStateFacts.DefaultFor(declarationContextValue.ResolveDeclaredAlias(typeInfo))
    }

    // UNSAFE means "dereferencing this may throw". OBLIVIOUS is not unsafe: it is the analyzer
    // saying it does not know, and NL905 must never be a guess.
    static func IsUnsafeNullState(state: NullState): bool {
        return state == NullState.Null || state == NullState.MaybeNull
    }

    // AN UNWRAP THAT WOULD HAVE THROWN IS A PROOF THAT IT DID NOT.
    //
    // `must x.P` evaluates `x.P`, throws when it is null, and answers the unwrapped value. Code that
    // runs AFTER it therefore runs in a world where `x.P` was not null — the same shape a guard
    // clause has, stated by an expression instead of by an `if`. `x.P ?? throw …` says the identical
    // thing: the fallback arm leaves the method, so the only surviving path is the one where the
    // left operand had a value. Neither had been a flow fact, so `(must doc.Error).Code` followed by
    // `doc.Error.Message` reported NL905 on a dereference the program had already made safe.
    //
    // THE FACT IS ABOUT THE PATH, NOT ABOUT A LOCAL. A stable path is exactly what `TryGetStableNullPath`
    // answers — a name, `this`, and dotted member reads over those — so `must doc.Error` narrows the
    // member path and `must doc` narrows the receiver, with no separate rule for either.
    //
    // AN UNSTABLE OPERAND PROVES NOTHING. `must Load()` and `must rows[i]` unwrap a value that a
    // second read could produce differently, and a fact filed against them would not survive to the
    // next statement — so none is filed, and the surviving flow keeps the declared answer.
    func RecordAssertedNonNullPath(expr: Expression) {
        operand := AssertedNonNullOperand(expr)
        if operand == null {
            return
        }

        path := AnalyzerDiagnosticSpanFacts.TryGetStableNullPath(operand)
        if path == null {
            return
        }

        scopesValue.SetNullStateInCurrentScope(path, NullState.NotNull)
    }

    // THE OPERAND AN EXPRESSION ASSERTS IS NOT NULL, or null when it asserts nothing. Two shapes
    // qualify and they are recognised SYNTACTICALLY: `must e`, and `e ?? throw …` — the second only
    // when the fallback really is a `throw`, because `e ?? other` proves nothing about `e` at all.
    // A parenthesised `throw` counts, for the same reason a parenthesised condition narrows.
    static func AssertedNonNullOperand(expr: Expression): Expression? {
        unwrap := expr as MustExpression
        if unwrap != null {
            return unwrap.Expression
        }

        coalesce := expr as BinaryExpression
        if coalesce == null || coalesce.Operator != BinaryOperator.NullCoalesce {
            return null
        }

        if !IsThrowFallback(coalesce.Right) {
            return null
        }

        return coalesce.Left
    }

    static func IsThrowFallback(fallback: Expression): bool {
        parenthesized := fallback as ParenthesizedExpression
        if parenthesized != null {
            return IsThrowFallback(parenthesized.Inner)
        }

        return fallback as ThrowExpression != null
    }

    // THE NL905 REPORT, for a dereference, an index or a call through a receiver the flow says may
    // be null. A null-conditional access is silent by construction — that IS the guard. The log
    // keys on the site AND the path AND the operation, so a chain that dereferences twice at the
    // same position still reports for each distinct path.
    func ReportPossibleNullAccess(receiver: Expression, receiverType: TypeInfo, line: int, column: int, operation: string, isNullConditional: bool) {
        if isNullConditional {
            return
        }

        nullState := GetExpressionNullState(receiver, receiverType)
        if !IsUnsafeNullState(nullState) {
            return
        }

        resolvedPath := AnalyzerDiagnosticSpanFacts.TryGetStableNullPath(receiver)
        path := "this value"
        if resolvedPath != null {
            path = resolvedPath
        }

        key := new ValueTuple<int, int, string, string>(line, column, path, operation)
        if !reportedDiagnostics.Add(key) {
            return
        }

        stateLabel := NullStateFacts.GetDiagnosticText(nullState)
        message := "Possible null " + operation + ": `" + path + "` is " + stateLabel
        if operation == "call" {
            message = "Possible null call: `" + path + "` is " + stateLabel
        }

        suggestion := "Guard with 'if " + path + " == null { return }' or add a fallback before using '" + path + "'."
        if operation == "dereference" {
            suggestion = "Use '?.', add a '??' fallback, guard with 'if " + path + " == null { return }', or explicitly assert after proving '" + path + "' is not null."
        } else if operation == "index" {
            suggestion = "Use '?[', add a '??' fallback, guard with 'if " + path + " == null { return }', or explicitly assert after proving '" + path + "' is not null."
        } else if operation == "call" {
            suggestion = "Guard with 'if " + path + " == null { return }', use '?.' when calling through a member, or explicitly assert " + "after proving '" + path + "' is not null."
        }

        metadataContext := NullabilityMetadataCore.ReferencedNullabilityContext(receiverType)
        if metadataContext != null {
            message = message + ". " + metadataContext
            suggestion = AnalyzerDiagnosticSpanFacts.ReferencedNullabilityHint(receiver)
        }

        span := spansValue.GetNullReceiverDiagnosticSpan(receiver, path, line, column)
        diagnosticsValue.Report(ErrorCode.PossibleNullAccess, message, span.Line, span.Column, suggestion, span.Length)
    }

    // WHAT AN ASSIGNMENT DOES TO THE FACT. Only a stable path can carry one at all. Everything
    // derived from that path is invalidated first — `a.b.c` stops being known when `a.b` is
    // rewritten — and then the target records the VALUE's state, falling back to the TARGET type's
    // default when the value's own state is unknown.
    func UpdateNullStateAfterAssignment(target: Expression, value: Expression, targetType: TypeInfo, valueType: TypeInfo, operatorKind: AssignmentOperator, oldTarget: NullState) {
        path := AnalyzerDiagnosticSpanFacts.TryGetStableNullPath(target)
        if path == null {
            return
        }

        scopesValue.InvalidateNullFactsForAssignment(path)

        valueState := GetExpressionNullState(value, valueType)
        if operatorKind == AssignmentOperator.NullCoalesceAssign {
            if oldTarget == NullState.NotNull || valueState == NullState.NotNull {
                valueState = NullState.NotNull
            } else if oldTarget != NullState.Null {
                valueState = NullState.MaybeNull
            }
        } else if operatorKind != AssignmentOperator.Assign {
            nullable := declarationContextValue.ResolveDeclaredAlias(targetType) as NullableTypeInfo
            if nullable != null && AnalyzerConversionFacts.IsDefinitelyNonNullableValueType(nullable.InnerType) {
                if oldTarget == NullState.Null || valueState == NullState.Null {
                    valueState = NullState.Null
                } else if oldTarget != NullState.NotNull || valueState != NullState.NotNull {
                    valueState = NullState.MaybeNull
                }
            }
        }
        if valueState == NullState.Unknown {
            valueState = GetDefaultNullState(targetType)
        }

        identifier := target as IdentifierExpression
        if identifier != null {
            NullabilityMetadataCore.TransferReferencedNullabilityOrigins(valueType, targetType)
        }

        scopesValue.SetNullStateInCurrentScope(path, valueState)
    }
}
