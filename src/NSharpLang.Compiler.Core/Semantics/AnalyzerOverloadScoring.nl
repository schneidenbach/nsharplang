namespace NSharpLang.Compiler

import System
import System.Collections
import System.Collections.Generic
import System.Reflection
import System.Text
import NSharpLang.Compiler.Ast


// THE ANALYZER'S OVERLOAD SCORING AND APPLICABILITY KERNEL.
//
// Overload resolution in N# runs over TWO signature worlds and this owner holds the pure decision
// tables both of them consult:
//
//   * THE REFLECTION WORLD, over CLR `Type` / `ParameterInfo` / `MethodInfo` read out of a
//     MetadataLoadContext. A candidate is APPLICABLE when its arity admits the argument count
//     (`HasCompatibleReflectionArity`) and every position MATCHES — `TryMatchReflectionParameter`,
//     which is simultaneously the applicability predicate and the generic-inference walk: an
//     unbound type parameter BINDS to the argument, an already-bound one must agree. A candidate
//     that survives is RANKED by `GetReflectionMatchScore`.
//   * THE SOURCE WORLD, over `FunctionTypeInfo` built from N# declarations. Applicability is an
//     arity question answered by the params/optional tables, and ranking is `GetNSharpMatchScore`.
//
// THE TWO SCORE LADDERS ARE DELIBERATELY THE SAME SHAPE — 8 identical, 6 implicit numeric,
// 4 assignable, 2 otherwise — so a source overload and a reflected overload rank comparably. They
// are NOT the same function: the reflection ladder compares CLR types with the reflection identity
// rule (which is how the same type read through two MetadataLoadContexts compares equal), while the
// source ladder compares `TypeInfo`s, resolving declared aliases first and falling back to a
// CROSS-REPRESENTATION identity — a `SimpleTypeInfo` and a `ReflectionTypeInfo` denoting the same
// CLR type score 8, which is what stops `int` written in source from losing to `System.Int32` read
// from metadata.
//
// THE PARAMS RULES ARE THREE SEPARATE QUESTIONS and they must not be collapsed. Whether a parameter
// IS a params parameter is an attribute fact in the reflection world (`IsParamsParameter`) and a
// MODIFIER fact in the source world (`GetSyntheticParamsParameterIndex`, which additionally demands
// the modifier list be exactly as long as the signature, so a malformed signature never claims a
// params tail). What a params parameter's ELEMENT type is has its own table
// (`TryGetReflectionParamsElementType`) that accepts spans and the read-only sequence interfaces as
// well as arrays. And whether a given call EXPANDED the params tail is a third question
// (`IsExpandedReflectionParamsArgument`) answered by comparing the bound-argument's open parameter
// type against the declared one.
//
// THE RECEIVER OFFSET IS A ONE-PLACE RULE. `GetSyntheticParameterStartIndex` decides whether a
// signature's first parameter is supplied by a member-access RECEIVER rather than by the argument
// list, and every arity computation in the source world subtracts it. Getting this wrong shifts an
// entire extension call's argument-to-parameter map, so it lives here rather than being recomputed.
//
// THE FORMATTERS ARE PART OF THE KERNEL, NOT DECORATION. NL402's "no matching overload" text and its
// fix hint are how a user reads the resolution failure, so the signature renderers are pinned
// alongside the tables that produced the failure. They report nothing themselves — they return
// strings, and the reporting arms in the analyzer's walk decide what to do with them.
//
// Do not reintroduce any of this in C#. This owner reports nothing and records nothing: every member
// is a question with an answer.
class AnalyzerOverloadFacts {

    // The applicability and better-member rules use the same argument direction for source methods,
    // constructors, and reflected signatures. An omitted modifier can bind to `in`; an explicit
    // modifier must be compatible with the selected parameter direction.
    static func IsSyntheticArgumentModifierApplicable(parameterModifier: Ast.ParameterModifier, argumentModifier: ArgumentModifier): bool {
        return RefKindCompatibilityFacts.IsApplicable(parameterModifier, argumentModifier)
    }

    static func SyntheticParameterModifier(functionType: FunctionTypeInfo, parameterIndex: int): Ast.ParameterModifier {
        modifier := Ast.ParameterModifier.None
        modifiers := functionType.ParameterModifiers
        if modifiers != null && parameterIndex >= 0 && parameterIndex < modifiers.Count {
            modifier = modifiers[parameterIndex]
        }

        if modifier == Ast.ParameterModifier.None {
            parameterTypes := functionType.ParameterTypes
            if parameterTypes != null && parameterIndex >= 0 && parameterIndex < parameterTypes.Count {
                byRef := parameterTypes[parameterIndex] as ByRefTypeInfo
                if byRef != null {
                    return byRef.IsOutArgument ? Ast.ParameterModifier.Out : Ast.ParameterModifier.Ref
                }
            }
        }

        return modifier
    }

    // With no call-site modifier, a value parameter is preferred over an otherwise identical `in`
    // parameter. With `ref`, the applicable `ref` and `in` candidates have the same effective ref
    // kind under C# 12; neither receives a ref-kind preference, and the selected `in` candidate later
    // reports CS9191-equivalent advice.
    static func CompareInputParameterPreference(left: Ast.ParameterModifier, right: Ast.ParameterModifier, argument: ArgumentModifier): int {
        if argument != ArgumentModifier.None {
            return AnalyzerOverloadSpecificity.NeitherIsBetter
        }

        if left == Ast.ParameterModifier.In && right == Ast.ParameterModifier.None {
            return AnalyzerOverloadSpecificity.RightIsBetter
        }

        if right == Ast.ParameterModifier.In && left == Ast.ParameterModifier.None {
            return AnalyzerOverloadSpecificity.LeftIsBetter
        }

        return AnalyzerOverloadSpecificity.NeitherIsBetter
    }

    // ------------------------------------------------------------------
    // The reflection world: applicability, generic inference and ranking.
    // ------------------------------------------------------------------

    // The reflection score ladder. 8 identical, 6 implicit numeric widening, 4 assignable,
    // 2 otherwise — and 2 rather than "inapplicable", because applicability was already decided by
    // `TryMatchReflectionParameter`; this only ORDERS the survivors.
    static func GetReflectionMatchScore(parameterType: Type, argumentType: Type): int {
        if TypeInfoIdentityFacts.HaveSameReflectionTypeIdentity(parameterType, argumentType) {
            return 8
        }

        if AnalyzerConversionFacts.IsImplicitNumericReflectionConversion(argumentType, parameterType) {
            return 6
        }

        if AnalyzerConversionFacts.IsReflectionAssignableFrom(parameterType, argumentType) {
            return 4
        }

        return 2
    }

    // WHAT A METHOD-GROUP ARGUMENT CONTRIBUTES TO ITS CANDIDATE'S SCORE: one rung, the same for every
    // candidate that converts that argument this way.
    //
    // The inner walk that picks WHICH overload of the group to use adds one ladder value per delegate
    // parameter plus one for the return, and that sum is the right key there — every survivor matched
    // the SAME expected signature, so they all have the same number of positions. Handing the sum on
    // to the enclosing candidate is not, because it says two things at once: how well each position
    // matched, and how many positions there were. `Enumerable.Select` declares a one-parameter and a
    // two-parameter selector; a group with both arities closes both overloads, and the longer
    // signature won purely for having one more position to add up. C# does not rank a method-group
    // conversion at all — it ranks the DELEGATE PARAMETER TYPES, which is
    // `AnalyzerOverloadSpecificity`'s job — so the two overloads must TIE here and be reported.
    //
    // 6 places the conversion above a plain reference conversion (4) and below an identity (8),
    // which is where a conversion the language performs for you belongs.
    static func MethodGroupConversionScore(): int {
        return 6
    }

    // WHETHER A LAMBDA'S BODY HAS A VALUE TO GIVE, which is what decides between a delegate that keeps
    // a result and one that throws it away.
    //
    // `Task.Run(() => 42)` fits both `Run(Action)` and `Run<TResult>(Func<TResult>)` by arity alone,
    // and C# prefers the conversion that keeps the result. The SAME question has an answer for a
    // STATEMENT-bodied lambda — `Task.Run(() => { work() })` has nothing to give and `Action` is the
    // better target — and answering it only for expression bodies left that pair tied on every key,
    // which is an ambiguity report for a call C# resolves without hesitating.
    //
    // A LOCAL FUNCTION'S RETURNS ARE ITS OWN. The walk descends into every statement the lambda's own
    // body executes and stops at a nested function declaration; nested LAMBDAS are not reached at all,
    // because they live in expressions and this walk reads statements.
    static func LambdaBodyProducesValue(lambda: LambdaExpression): bool {
        if lambda.ExpressionBody != null {
            return true
        }

        return StatementReturnsValue(lambda.BlockBody)
    }

    static func StatementReturnsValue(statement: Statement?): bool {
        if statement == null {
            return false
        }

        returnStatement := statement as ReturnStatement
        if returnStatement != null {
            return returnStatement.Value != null
        }

        if statement as LocalFunctionStatement != null {
            return false
        }

        block := statement as BlockStatement
        if block != null {
            return StatementsReturnValue(block.Statements)
        }

        allocBlock := statement as AllocBlockStatement
        if allocBlock != null {
            return StatementReturnsValue(allocBlock.Body)
        }

        allowStatement := statement as AllowStatement
        if allowStatement != null {
            return StatementReturnsValue(allowStatement.Body)
        }

        unsafeBlock := statement as UnsafeBlockStatement
        if unsafeBlock != null {
            return StatementReturnsValue(unsafeBlock.Body)
        }

        ifStatement := statement as IfStatement
        if ifStatement != null {
            if StatementReturnsValue(ifStatement.ThenStatement) {
                return true
            }

            return StatementReturnsValue(ifStatement.ElseStatement)
        }

        forStatement := statement as ForStatement
        if forStatement != null {
            return StatementReturnsValue(forStatement.Body)
        }

        foreachStatement := statement as ForeachStatement
        if foreachStatement != null {
            return StatementReturnsValue(foreachStatement.Body)
        }

        awaitForeachStatement := statement as AwaitForEachStatement
        if awaitForeachStatement != null {
            return StatementReturnsValue(awaitForeachStatement.Body)
        }

        whileStatement := statement as WhileStatement
        if whileStatement != null {
            return StatementReturnsValue(whileStatement.Body)
        }

        tryStatement := statement as TryStatement
        if tryStatement != null {
            if StatementReturnsValue(tryStatement.TryBlock) {
                return true
            }

            catchClauses := tryStatement.CatchClauses
            for catchClause in catchClauses {
                if StatementReturnsValue(catchClause.Block) {
                    return true
                }
            }

            return StatementReturnsValue(tryStatement.FinallyBlock)
        }

        usingStatement := statement as UsingStatement
        if usingStatement != null {
            return StatementReturnsValue(usingStatement.Body)
        }

        lockStatement := statement as LockStatement
        if lockStatement != null {
            return StatementReturnsValue(lockStatement.Body)
        }

        switchStatement := statement as SwitchStatement
        if switchStatement != null {
            cases := switchStatement.Cases
            for caseItem in cases {
                if StatementsReturnValue(caseItem.Statements) {
                    return true
                }
            }

            return false
        }

        return false
    }

    static func StatementsReturnValue(statements: List<Statement>): bool {
        for statement in statements {
            if StatementReturnsValue(statement) {
                return true
            }
        }

        return false
    }

    // Applicability AND inference in one walk. `bindings` accumulates the type-parameter bindings the
    // match implies, so calling this over a parameter list in order is the inference algorithm: the
    // FIRST position that mentions a type parameter binds it, and every later position must agree
    // with the binding (identically, by assignability, or by an implicit numeric widening).
    //
    // A by-ref shell is stripped before anything else, an open ARRAY descends into its element, and
    // an open GENERIC descends pairwise — after `TryFindCompatibleGenericType` has re-expressed the
    // argument as the parameter's own generic definition, which is what lets a `List<int>` argument
    // match an `IEnumerable<T>` parameter. A closed parameter is a plain assignability question. An
    // open parameter that is NEITHER array nor generic (a generic pointer or function-pointer shell)
    // matches unconditionally rather than failing, so an exotic signature cannot silently drop a
    // candidate.
    static func TryMatchReflectionParameter(parameterType: Type, argumentType: Type, bindings: Dictionary<Type, Type>, allowsLift: bool): bool {
        effectiveParameterType := parameterType
        if effectiveParameterType.IsByRef {
            byRefElement := effectiveParameterType.GetElementType()
            if byRefElement != null {
                effectiveParameterType = byRefElement
            }
        }

        if effectiveParameterType.IsGenericParameter {
            existingBinding: Type = typeof(object)
            if bindings.TryGetValue(effectiveParameterType, out existingBinding) {
                if TypeInfoIdentityFacts.HaveSameReflectionTypeIdentity(existingBinding, argumentType) {
                    return true
                }

                // A LATER BOUND THAT IS THE EARLIER ONE'S NULLABLE LIFT WIDENS THE BINDING. Every
                // other agreement here is absorbed into the bound already recorded, because the
                // argument converts to it; this is the one pair where the conversion runs the other
                // way, so keeping the first bound would refuse a call C# accepts. See
                // `AnalyzerConversionFacts.IsNullableLiftOf`.
                //
                // `allowsLift` IS THE BOUND'S DIRECTION. A `ref`/`out` position makes an EXACT
                // inference (ECMA-334 §12.6.3.2) because it is written through as well as read, so a
                // bound that merely converts to the declared one is not a bound at all there.
                if allowsLift && AnalyzerConversionFacts.IsNullableLiftOf(argumentType, existingBinding) {
                    bindings[effectiveParameterType] = argumentType
                    return true
                }

                if AnalyzerConversionFacts.IsReflectionAssignableFrom(existingBinding, argumentType) {
                    return true
                }

                return AnalyzerConversionFacts.IsImplicitNumericReflectionConversion(argumentType, existingBinding)
            }

            bindings[effectiveParameterType] = argumentType
            return true
        }

        if !effectiveParameterType.ContainsGenericParameters {
            if AnalyzerConversionFacts.IsReflectionAssignableFrom(effectiveParameterType, argumentType) {
                return true
            }

            return AnalyzerConversionFacts.IsImplicitNumericReflectionConversion(argumentType, effectiveParameterType)
        }

        if effectiveParameterType.IsArray {
            if !argumentType.IsArray {
                return false
            }

            parameterElement := effectiveParameterType.GetElementType()
            argumentElement := argumentType.GetElementType()
            if parameterElement == null || argumentElement == null {
                return false
            }

            return TryMatchReflectionParameter(parameterElement, argumentElement, bindings, allowsLift)
        }

        if !effectiveParameterType.IsGenericType {
            return true
        }

        comparisonType := argumentType
        compatibleType: Type? = null
        if TryFindCompatibleGenericType(effectiveParameterType, argumentType, out compatibleType) {
            if compatibleType != null {
                comparisonType = compatibleType
            }
        } else {
            if !argumentType.IsGenericType {
                return false
            }

            if !TypeInfoIdentityFacts.HaveSameReflectionTypeIdentity(argumentType.GetGenericTypeDefinition(), effectiveParameterType.GetGenericTypeDefinition()) {
                return false
            }
        }

        parameterArguments := effectiveParameterType.GetGenericArguments()
        comparisonArguments := comparisonType.GetGenericArguments()
        if parameterArguments.Length != comparisonArguments.Length {
            return false
        }

        index := 0
        while index < parameterArguments.Length {
            if !TryMatchReflectionParameter(parameterArguments[index], comparisonArguments[index], bindings, allowsLift) {
                return false
            }

            index = index + 1
        }

        return true
    }

    // Re-expresses `actualType` as an instantiation of the parameter's own generic DEFINITION. The
    // search order is the type itself, then its interfaces, then its base chain — the interface pass
    // comes first because that is the case the argument-binding walk actually needs (`List<int>`
    // against `IEnumerable<T>`), and a type cannot implement the same definition twice with
    // different arguments.
    static func TryFindCompatibleGenericType(parameterType: Type, actualType: Type, out compatibleType: Type?): bool {
        compatibleType = null

        if !parameterType.IsGenericType {
            return false
        }

        genericDefinition := parameterType.GetGenericTypeDefinition()

        if actualType.IsGenericType && actualType.GetGenericTypeDefinition() == genericDefinition {
            compatibleType = actualType
            return true
        }

        compatibleType = AnalyzerReflectionArgumentBinder.FindOpenImplementation(actualType, genericDefinition)
        return compatibleType != null
    }

    // Whether an extension method's RECEIVER parameter accepts a receiver of this CLR type. A closed
    // receiver is plain CLR assignability; an open one only has to be re-expressible over the
    // receiver, because the type arguments are inferred later by the argument walk.
    static func IsExtensionParameterCompatible(parameterType: Type, targetClrType: Type): bool {
        if !parameterType.ContainsGenericParameters {
            return parameterType.IsAssignableFrom(targetClrType)
        }

        ignored: Type? = null
        return TryFindCompatibleGenericType(parameterType, targetClrType, out ignored)
    }

    // The attribute test by FULL NAME rather than by type identity: the attribute is read through a
    // MetadataLoadContext, where the compiler's own `ExtensionAttribute` is a different type object.
    static func HasExtensionAttribute(method: MethodInfo): bool {
        return HasAttributeNamed(method.GetCustomAttributesData(), "System.Runtime.CompilerServices.ExtensionAttribute")
    }

    // Same full-name discipline, for the params tail.
    static func IsParamsParameter(parameter: ParameterInfo): bool {
        return HasAttributeNamed(parameter.GetCustomAttributesData(), "System.ParamArrayAttribute")
    }

    // The count comes through `object` deliberately: a generic `IList<T>` does not cast to the
    // non-generic `IList` on the columnar surface, but an `object` does.
    static func SequenceCount(sequence: object): int {
        list := (IList)sequence
        return list.Count
    }

    static func HasAttributeNamed(attributes: IList<CustomAttributeData>, fullName: string): bool {
        count := SequenceCount(attributes)
        index := 0
        while index < count {
            attribute := attributes.get_Item(index)
            attributeType := attribute.AttributeType
            if attributeType.FullName == fullName {
                return true
            }

            index = index + 1
        }

        return false
    }

    // The reflection arity filter. `parameterOffset` skips an extension method's receiver. Optional
    // and params parameters are not REQUIRED, and a params tail removes the upper bound entirely.
    static func HasCompatibleReflectionArity(parameters: ParameterInfo[], parameterOffset: int, argumentCount: int): bool {
        firstIndex := parameterOffset
        if firstIndex < 0 {
            firstIndex = 0
        }

        effectiveCount := parameters.Length - firstIndex
        if effectiveCount < 0 {
            effectiveCount = 0
        }

        hasParams := false
        if effectiveCount > 0 {
            hasParams = IsParamsParameter(parameters[parameters.Length - 1])
        }

        requiredParameters := 0
        index := firstIndex
        while index < parameters.Length {
            parameter := parameters[index]
            if !parameter.IsOptional && !IsParamsParameter(parameter) {
                requiredParameters = requiredParameters + 1
            }

            index = index + 1
        }

        if argumentCount < requiredParameters {
            return false
        }

        if !hasParams && argumentCount > effectiveCount {
            return false
        }

        return true
    }

    // A by-ref parameter's underlying type; everything else is itself.
    static func GetByRefElementType(clrType: Type): Type {
        if !clrType.IsByRef {
            return clrType
        }

        element := clrType.GetElementType()
        if element == null {
            return clrType
        }

        return element
    }

    // What a params parameter binds ELEMENT-wise. Arrays answer their element type; the span and
    // read-only sequence shapes answer their single type argument, which is how a `params
    // ReadOnlySpan<T>` overload accepts a loose argument list. Anything else answers false — and
    // still writes `object`, because the caller uses the element type either way.
    static func TryGetReflectionParamsElementType(paramsParameterType: Type, out elementType: Type): bool {
        elementType = typeof(object)

        if paramsParameterType.IsArray {
            arrayElement := paramsParameterType.GetElementType()
            if arrayElement != null {
                elementType = arrayElement
                return true
            }
        }

        if paramsParameterType.IsGenericType {
            genericDefinitionName := paramsParameterType.GetGenericTypeDefinition().FullName
            if genericDefinitionName == "System.ReadOnlySpan`1" || genericDefinitionName == "System.Span`1" || genericDefinitionName == "System.Collections.Generic.IEnumerable`1" || genericDefinitionName == "System.Collections.Generic.IReadOnlyList`1" || genericDefinitionName == "System.Collections.Generic.IReadOnlyCollection`1" {
                elementType = paramsParameterType.GetGenericArguments()[0]
                return true
            }
        }

        elementType = typeof(object)
        return false
    }

    // The delegate a lambda argument is really being matched against: the by-ref shell comes off, and
    // an expression tree unwraps to the delegate it encodes.
    static func GetDelegateParameterTypeForLambdaTarget(parameterType: Type): Type {
        effectiveType := GetByRefElementType(parameterType)
        expressionDelegateType: Type = typeof(object)
        if AnalyzerFunctionTypeFactory.TryGetExpressionTreeDelegateType(effectiveType, out expressionDelegateType) {
            return expressionDelegateType
        }

        return effectiveType
    }

    // A call written as `receiver.Method(...)` against a method carrying the extension attribute.
    // The two arities differ in whether the RECEIVER is also checked: the bare form is the syntactic
    // question the signature formatter asks, the receiver form is the applicability question.
    static func IsExtensionMethodCall(method: MethodInfo, call: CallExpression): bool {
        memberAccess := call.Callee as MemberAccessExpression
        if memberAccess == null {
            return false
        }

        return HasExtensionAttribute(method)
    }

    static func IsExtensionMethodCallOnReceiver(method: MethodInfo, call: CallExpression, receiverClrType: Type?): bool {
        if !IsExtensionMethodCall(method, call) {
            return false
        }

        if receiverClrType == null {
            return false
        }

        parameters := method.GetParameters()
        if parameters.Length == 0 {
            return false
        }

        return IsExtensionParameterCompatible(parameters[0].ParameterType, receiverClrType)
    }

    // Whether a bound argument landed in an EXPANDED params tail. The bound argument records the OPEN
    // parameter type it was matched against; when the tail was expanded that is the ELEMENT type and
    // therefore differs from the declared parameter type, and when the whole array was passed
    // directly the two are the same type. The question is asked of the BOUND ARGUMENT rather than of
    // a loose type, because that recorded type is the only evidence the expansion ever happened.
    static func IsExpandedReflectionParamsArgument(bound: SuppliedReflectionBoundArgument, parameter: ParameterInfo): bool {
        if !IsParamsParameter(parameter) {
            return false
        }

        return !TypeInfoIdentityFacts.HaveSameReflectionTypeIdentity(bound.OpenParameterType, GetByRefElementType(parameter.ParameterType))
    }

    // Whether a user-defined operator's CLR parameter accepts this operand.
    //
    // A NULL operand type is INCOMPATIBLE, deliberately. The operand's CLR type is unknown, so the
    // operator cannot be proven to apply and the IL backend would not bind it either — it resolves
    // against concrete argument types. Answering true here would let an unrelated operand piggy-back
    // on a vector or struct operator (`Vector<int> + SomeUserType`) and swallow a real type mismatch.
    static func IsRuntimeOperatorParameterCompatible(parameterType: Type, argumentType: Type?): bool {
        if argumentType == null {
            return false
        }

        if parameterType.IsAssignableFrom(argumentType) {
            return true
        }

        if parameterType == argumentType {
            return true
        }

        if !parameterType.IsByRef {
            return false
        }

        return parameterType.GetElementType() == argumentType
    }

    // ------------------------------------------------------------------
    // The source world: the arity, params and receiver-offset tables.
    // ------------------------------------------------------------------

    // The index of a source signature's params parameter, or -1. The modifier list must be exactly as
    // long as the signature and its LAST entry must carry the modifier: a signature whose modifier
    // list disagrees with its parameter list is treated as having no params tail rather than being
    // indexed into.
    static func GetSyntheticParamsParameterIndex(functionType: FunctionTypeInfo, expectedCount: int): int {
        if !functionType.HasParamsParameter || expectedCount == 0 {
            return -1
        }

        parameterModifiers := functionType.ParameterModifiers
        if parameterModifiers == null {
            return -1
        }

        if parameterModifiers.Count != expectedCount {
            return -1
        }

        if parameterModifiers[expectedCount - 1] != Ast.ParameterModifier.Params {
            return -1
        }

        return expectedCount - 1
    }

    // How many of a source signature's parameters have no default. A count outside the signature is
    // ignored rather than trusted.
    static func GetSyntheticRequiredParameterCount(functionType: FunctionTypeInfo, expectedCount: int): int {
        requiredCount := expectedCount
        declaredRequiredCount: int? = functionType.RequiredParameterCount
        if declaredRequiredCount.HasValue {
            requiredCount = declaredRequiredCount.Value
        }

        if requiredCount < 0 || requiredCount > expectedCount {
            return expectedCount
        }

        return requiredCount
    }

    // The same count as the CALLER must supply — the receiver offset comes off.
    static func GetSyntheticRequiredArgumentCount(functionType: FunctionTypeInfo, expectedCount: int, parameterStartIndex: int): int {
        requiredCount := GetSyntheticRequiredParameterCount(functionType, expectedCount)
        clampedStart := parameterStartIndex
        if clampedStart < 0 {
            clampedStart = 0
        }

        if clampedStart > expectedCount {
            clampedStart = expectedCount
        }

        difference := requiredCount - clampedStart
        if difference < 0 {
            return 0
        }

        return difference
    }

    // 1 when the signature's first parameter is supplied by a member-access RECEIVER instead of by
    // the argument list, else 0. Both halves are required: a receiver-style signature invoked
    // WITHOUT a member access (a bare call to an extension by its declared name) supplies every
    // parameter positionally.
    static func GetSyntheticParameterStartIndex(functionType: FunctionTypeInfo, call: CallExpression): int {
        if !functionType.SourceHasReceiverParameter {
            return 0
        }

        memberAccess := call.Callee as MemberAccessExpression
        if memberAccess == null {
            return 0
        }

        return 1
    }

    // Whether a parameter is written as a BARE type-parameter name. This is the specificity signal
    // the source tie-break uses: an overload that matched by binding a type parameter is less
    // specific than one that matched a written type.
    static func IsDirectFunctionTypeParameterReference(typeReference: TypeReference, typeParameters: List<TypeParameter>): bool {
        simple := typeReference as SimpleTypeReference
        if simple == null {
            return false
        }

        for typeParameter in typeParameters {
            if typeParameter.Name == simple.Name {
                return true
            }
        }

        return false
    }

    // The type reference generic inference should read for a params parameter — its ELEMENT, so
    // `params xs: T[]` infers `T` from an argument rather than from the array.
    static func GetParamsInferenceTypeReference(paramsTypeRef: TypeReference): TypeReference {
        array := paramsTypeRef as ArrayTypeReference
        if array != null {
            return array.ElementType
        }

        generic := paramsTypeRef as GenericTypeReference
        if generic != null && generic.TypeArguments.Count == 1 {
            return generic.TypeArguments[0]
        }

        return paramsTypeRef
    }

    // A `ref`/`out` source parameter's type is a by-ref type. Idempotent: a signature that already
    // carries the shell is left alone.
    static func ApplySyntheticParameterModifier(functionType: FunctionTypeInfo, parameterIndex: int, parameterType: TypeInfo): TypeInfo {
        modifiers := functionType.ParameterModifiers
        if modifiers == null || parameterIndex < 0 || parameterIndex >= modifiers.Count {
            return parameterType
        }

        modifier := modifiers[parameterIndex]
        if modifier == Ast.ParameterModifier.In {
            alreadyByRef := parameterType as ByRefTypeInfo
            if alreadyByRef != null {
                return alreadyByRef.InnerType
            }

            return parameterType
        }

        if modifier != Ast.ParameterModifier.Ref && modifier != Ast.ParameterModifier.Out {
            return parameterType
        }

        alreadyByRef := parameterType as ByRefTypeInfo
        if alreadyByRef != null {
            return parameterType
        }

        return new ByRefTypeInfo(parameterType)
    }

    // Apply a written argument direction to its value type for the shared overload comparison. The
    // syntax remains on the Argument for diagnostics and emission; the type shell exists only so
    // ref/out candidates compare with their by-ref parameters. In arguments keep the value shape.
    static func ApplySyntheticArgumentModifier(modifier: ArgumentModifier, argumentType: TypeInfo): TypeInfo {
        if modifier == ArgumentModifier.In {
            alreadyByRef := argumentType as ByRefTypeInfo
            if alreadyByRef != null {
                return alreadyByRef.InnerType
            }

            return argumentType
        }

        if modifier != ArgumentModifier.Ref && modifier != ArgumentModifier.Out {
            return argumentType
        }

        alreadyByRef := argumentType as ByRefTypeInfo
        if alreadyByRef != null {
            return argumentType
        }

        return new ByRefTypeInfo(argumentType, modifier == ArgumentModifier.Out)
    }

    // Whether a generic name written in a parameter denotes the same type as one read from metadata,
    // when exactly one of the two is namespace-qualified.
    static func GenericNamesMatch(refName: string, infoName: string): bool {
        if refName == infoName {
            return true
        }

        if infoName.Contains(".") {
            return infoName.EndsWith("." + refName)
        }

        if refName.Contains(".") {
            return refName.EndsWith("." + infoName)
        }

        return false
    }

    // ------------------------------------------------------------------
    // The signature renderers NL402 reads.
    // ------------------------------------------------------------------

    // A reflected candidate's signature. A receiver-style extension call drops the receiver
    // parameter, so the rendered signature is the one the user actually wrote the call against.
    static func FormatReflectionMethodSignature(method: MethodInfo, call: CallExpression): string {
        parameters := method.GetParameters()
        startIndex := 0
        if IsExtensionMethodCall(method, call) {
            startIndex = 1
        }

        builder := new StringBuilder()
        builder.Append(method.Name)
        builder.Append("(")
        index := startIndex
        while index < parameters.Length {
            if index > startIndex {
                builder.Append(", ")
            }

            builder.Append(NullabilityMetadataReflection.FormatParameter(parameters[index]))
            index = index + 1
        }

        builder.Append("): ")
        builder.Append(NullabilityMetadataReflection.FormatReturnType(method))
        return builder.ToString()
    }

    // A source candidate's signature, as the NL402 fix hint renders it. The receiver offset is
    // clamped rather than trusted, so a malformed offset renders the whole signature instead of
    // indexing out of it.
    static func FormatSyntheticFunctionSignature(functionType: FunctionTypeInfo, functionName: string, parameterStartIndex: int): string {
        parameterCount := 0
        parameterTypes := functionType.ParameterTypes
        if parameterTypes != null {
            parameterCount = parameterTypes.Count
        }

        clampedStart := parameterStartIndex
        if clampedStart < 0 {
            clampedStart = 0
        }

        if clampedStart > parameterCount {
            clampedStart = parameterCount
        }

        builder := new StringBuilder()
        builder.Append(functionName)

        typeParameters := functionType.TypeParameters
        if typeParameters != null && typeParameters.Count > 0 {
            builder.Append("<")
            typeParameterIndex := 0
            while typeParameterIndex < typeParameters.Count {
                if typeParameterIndex > 0 {
                    builder.Append(", ")
                }

                builder.Append(typeParameters[typeParameterIndex].Name)
                typeParameterIndex = typeParameterIndex + 1
            }

            builder.Append(">")
        }

        builder.Append("(")
        index := clampedStart
        while index < parameterCount {
            if index > clampedStart {
                builder.Append(", ")
            }

            builder.Append(FormatSyntheticParameterSignature(functionType, index))
            index = index + 1
        }

        builder.Append(")")

        returnType := functionType.ReturnType
        if returnType != null {
            returnTypeObject := returnType as object
            builder.Append(": ")
            builder.Append(returnTypeObject.ToString())
        }

        return builder.ToString()
    }

    // One rendered parameter. The SOURCE type reference is preferred over the resolved `TypeInfo`, so
    // the hint echoes what the user wrote; a parameter past the required count renders ` = ...`
    // unless it is the params tail, which has no default.
    static func FormatSyntheticParameterSignature(functionType: FunctionTypeInfo, index: int): string {
        name := "arg" + (index + 1).ToString()
        names := functionType.ParameterNames
        if names != null && index < names.Count {
            declaredName := names[index]
            if declaredName != null {
                name = declaredName
            }
        }

        typeName := "unknown"
        sourceTypes := functionType.SourceParameterTypes
        resolvedTypes := functionType.ParameterTypes
        if sourceTypes != null && index < sourceTypes.Count {
            typeName = TypeReferenceFacts.GetDisplayName(sourceTypes[index])
        } else {
            if resolvedTypes != null && index < resolvedTypes.Count {
                resolvedTypeObject := resolvedTypes[index] as object
                typeName = resolvedTypeObject.ToString() ?? "<unknown>"
            }
        }

        modifiers := functionType.ParameterModifiers
        modifierText := ""
        if modifiers != null && index < modifiers.Count {
            modifier := modifiers[index]
            if modifier == Ast.ParameterModifier.Ref {
                modifierText = "ref "
            }

            if modifier == Ast.ParameterModifier.Out {
                modifierText = "out "
            }

            if modifier == Ast.ParameterModifier.Params {
                modifierText = "params "
            }
        }

        requiredCount := 0
        if resolvedTypes != null {
            requiredCount = resolvedTypes.Count
        }

        declaredRequiredCount: int? = functionType.RequiredParameterCount
        if declaredRequiredCount.HasValue {
            requiredCount = declaredRequiredCount.Value
        }

        defaultValue := ""
        if index >= requiredCount && modifiers != null {
            if index >= modifiers.Count || modifiers[index] != Ast.ParameterModifier.Params {
                defaultValue = " = ..."
            }
        }

        return modifierText + name + ": " + typeName + defaultValue
    }
}

// The half of the scoring kernel that needs the analyzer's own collaborators — the declaration
// context (for alias resolution), the CLR conversion funnel, the assignability SCC, the well-known
// type bag and the type resolver. All five are already N#.
//
// This owner is REBUILT wherever the well-known-type bag is built or torn down, because two of its
// collaborators are: an owner's fields never change after construction.
class AnalyzerOverloadScoring {
    declarationContext: AnalyzerDeclarationContext
    clrTypeConversion: AnalyzerClrTypeConversion
    assignability: AnalyzerAssignability
    typeResolver: AnalyzerTypeResolver
    wellKnownTypes: AnalyzerWellKnownTypes?

    constructor(context: AnalyzerDeclarationContext, conversion: AnalyzerClrTypeConversion, assignabilityOwner: AnalyzerAssignability, resolver: AnalyzerTypeResolver, wellKnown: AnalyzerWellKnownTypes?) {
        declarationContext = context
        clrTypeConversion = conversion
        assignability = assignabilityOwner
        typeResolver = resolver
        wellKnownTypes = wellKnown
    }

    // The source score ladder — the same 8/6/4/2 shape as the reflection one, over `TypeInfo`.
    //
    // TWO identity rules answer 8, and the second is load-bearing. Declared aliases resolve first, so
    // `type Meters = int` scores against `int`. Then reference identity. Then the CROSS-REPRESENTATION
    // rule: two `TypeInfo`s that convert to the SAME CLR type are identical even when one came from
    // source and the other from metadata, which is what stops `int` losing to `System.Int32`.
    func GetNSharpMatchScore(parameterType: TypeInfo, argumentType: TypeInfo): int {
        resolvedParam := declarationContext.ResolveDeclaredAlias(parameterType)
        resolvedArg := declarationContext.ResolveDeclaredAlias(argumentType)

        if IsResolvedIdentity(resolvedParam, resolvedArg) {
            return 8
        }

        if AnalyzerConversionFacts.IsImplicitNumericConversion(resolvedArg, resolvedParam) {
            return 6
        }

        if assignability.IsAssignable(resolvedParam, resolvedArg) {
            return 4
        }

        return 2
    }

    // WHETHER AN ARGUMENT REACHES A PARAMETER BY IDENTITY, with declared aliases resolved first —
    // the question `GetNSharpMatchScore` rates highest. The spellings differ more than the types do:
    // a `new Object()` receiver and an `object` parameter are one type.
    func IsIdentityConversion(parameterType: TypeInfo, argumentType: TypeInfo): bool {
        return IsResolvedIdentity(declarationContext.ResolveDeclaredAlias(parameterType), declarationContext.ResolveDeclaredAlias(argumentType))
    }

    func IsResolvedIdentity(resolvedParam: TypeInfo, resolvedArg: TypeInfo): bool {
        if Object.ReferenceEquals(resolvedParam, resolvedArg) {
            return true
        }

        // EXACT TYPE IDENTITY IS THE BEST MATCH WHETHER OR NOT THE CLR HAS A NAME FOR IT. The CLR
        // comparison below cannot see an N#-declared type -- a constructed source generic converts to
        // nothing -- so a parameter of exactly the argument's own type used to score the same 4 as a
        // plain `object` parameter, and `obj is Outcome<TOk, TErr> other && Equals(other)` reported an
        // ambiguity between `Equals(Outcome<TOk, TErr>)` and `Equals(object?)` that C# resolves without
        // hesitating.
        if TypeInfoIdentityFacts.AreEqual(resolvedParam, resolvedArg) {
            return true
        }

        paramClr := clrTypeConversion.TryConvertTypeInfoToClrType(resolvedParam)
        argClr := clrTypeConversion.TryConvertTypeInfoToClrType(resolvedArg)
        return paramClr != null && argClr != null && paramClr == argClr
    }

    // The final per-argument check a bound reflection call makes, with ONE relaxation over plain
    // assignability: a nullable REFERENCE-typed argument may satisfy a parameter its inner type
    // satisfies. Nullable value types are excluded — unwrapping one is a real conversion, not an
    // annotation.
    func IsAssignableReflectionArgument(expectedType: TypeInfo, argumentType: TypeInfo): bool {
        if assignability.IsAssignable(expectedType, argumentType) {
            return true
        }

        // A referenced argument with nullable metadata can still be the CLR-shaped overload
        // candidate. Keep its original type for the post-selection NL202, where the analyzer can
        // point at the member that supplied the maybe-null value.
        if NullabilityMetadataCore.ReferencedNullabilityContext(argumentType) != null {
            erasedArgumentType := NullabilityMetadataCore.EraseNullableAnnotations(argumentType)
            if assignability.IsAssignable(expectedType, erasedArgumentType) {
                return true
            }
        }

        resolvedArgument := declarationContext.ResolveDeclaredAlias(argumentType)
        nullableArgument := resolvedArgument as NullableTypeInfo
        if nullableArgument == null {
            return false
        }

        if !AnalyzerConversionFacts.IsReferenceType(declarationContext.ResolveDeclaredAlias(nullableArgument.InnerType)) {
            return false
        }

        return assignability.IsAssignable(expectedType, nullableArgument.InnerType)
    }

    // A source params parameter's element type: an array's element, or a single-argument generic's
    // argument (which is how `params xs: ReadOnlySpan<T>` answers). Null means the parameter is not a
    // sequence at all, and the caller treats the call as unexpandable.
    func GetNSharpParamsElementType(paramsType: TypeInfo): TypeInfo? {
        resolved := declarationContext.ResolveDeclaredAlias(paramsType)

        array := resolved as ArrayTypeInfo
        if array != null {
            return array.ElementType
        }

        generic := resolved as GenericTypeInfo
        if generic != null && generic.TypeArguments.Count == 1 {
            return generic.TypeArguments[0]
        }

        return null
    }

    // Whether this argument passes the params ARRAY itself rather than one expanded element. A
    // positional direct array is the one trailing argument. A NAMED argument already names the
    // params parameter itself, so it is direct wherever it was written; placement separately
    // guarantees that only one argument claims that parameter.
    func IsDirectNSharpParamsArrayArgument(argumentIndex: int, regularParamCount: int, arguments: IReadOnlyList<Argument>, argTypes: IReadOnlyList<TypeInfo>, paramsArrayType: TypeInfo): bool {
        if argumentIndex < 0 || argumentIndex >= arguments.Count || argumentIndex >= argTypes.Count {
            return false
        }

        argument := arguments[argumentIndex]
        if argument.Name == null && (argTypes.Count != regularParamCount + 1 || argumentIndex != regularParamCount) {
            return false
        }

        spread := argument.Value as SpreadExpression
        if spread != null {
            return false
        }

        return assignability.IsAssignable(paramsArrayType, argTypes[argumentIndex])
    }

    // What generic inference should read from a params ARGUMENT: a spread of an array contributes its
    // ELEMENT type, so `f(...xs)` infers the same `T` a loose list would.
    func GetParamsInferenceArgumentType(argument: Argument, argumentType: TypeInfo): TypeInfo {
        spread := argument.Value as SpreadExpression
        if spread == null {
            return argumentType
        }

        resolved := declarationContext.ResolveDeclaredAlias(argumentType)
        array := resolved as ArrayTypeInfo
        if array == null {
            return argumentType
        }

        return declarationContext.ResolveDeclaredAlias(array.ElementType)
    }

    // `System.Delegate` / `System.MulticastDelegate` themselves — a parameter that accepts ANY
    // delegate rather than one shape. Without a well-known-type bag there are no metadata facts yet
    // and the answer is false.
    func IsBroadDelegateType(clrType: Type): bool {
        if wellKnownTypes == null {
            return false
        }

        effectiveType := AnalyzerOverloadFacts.GetDelegateParameterTypeForLambdaTarget(clrType)
        if effectiveType == wellKnownTypes.Delegate {
            return true
        }

        return AnalyzerCallableReferenceFacts.IsBroadDelegateRootType(effectiveType)
    }

    // A lambda may be matched against a BROAD delegate parameter only when it annotates every
    // parameter: there is no delegate shape to infer them from, so an un-annotated (or `var`)
    // parameter has no type at all.
    func CanInferBroadDelegateLambda(openDelegateType: Type, clrBindings: Dictionary<Type, Type>, lambda: LambdaExpression): bool {
        if !IsBroadDelegateType(AnalyzerReflectionTypeConversion.ApplyReflectionBindings(openDelegateType, clrBindings)) {
            return false
        }

        for parameter2 in lambda.Parameters {
            parameterTypeReference: TypeReference? = parameter2.Type
            if parameterTypeReference == null {
                return false
            }

            simple := parameterTypeReference as SimpleTypeReference
            if simple != null && simple.Name == "var" {
                return false
            }
        }

        return true
    }

    // The signature such a lambda contributes: its own annotated parameters, no modifiers, and NO
    // return type — the delegate is broad, so nothing constrains the result.
    func CreateBroadDelegateSignatureForLambda(openDelegateType: Type, clrBindings: Dictionary<Type, Type>, lambda: LambdaExpression): FunctionTypeInfo? {
        if !CanInferBroadDelegateLambda(openDelegateType, clrBindings, lambda) {
            return null
        }

        parameterTypes := new List<TypeInfo>()
        parameterModifiers := new List<Ast.ParameterModifier>()
        for parameter2 in lambda.Parameters {
            parameterTypes.Add(typeResolver.ResolveType(parameter2.Type))
            parameterModifiers.Add(Ast.ParameterModifier.None)
        }

        signature := new FunctionTypeInfo()
        signature.ParameterTypes = parameterTypes
        signature.ParameterModifiers = parameterModifiers
        signature.ReturnType = null
        return signature
    }
}
