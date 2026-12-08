namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.Reflection


// The SHAPE DECISIONS behind the analyzer's assignability question.
//
// `IsAssignable` itself is a dispatch over arms, and the arms are what this owner holds: which
// generic instantiations stand in a known assignable relation, which of those relations are
// covariant, which types a delegate reference conversion may cross, which types a collection
// expression may target and what element type it then demands, when an array widens to a span, and
// what expected type a bare callable reference can bind to at all.
//
// TWO OF THE ARMS DELIBERATELY DO NOT LIVE HERE, and the reason is measured rather than stylistic:
// the duck-interface arm compares member signatures through the analyzer's `ResolveType`, which
// RECORDS into the semantic model and REPORTS diagnostics, and the ActionResult arm probes the
// MetadataLoadContext through the analyzer's using-namespace state. Neither can move without taking
// the type-REFERENCE engine with it. Everything here is silent: it reports nothing, records nothing,
// and holds no state that changes after construction.
//
// THE PENDING-PAIR PROTOCOL. Two of these decisions are only partly answerable without re-entering
// assignability — the known-generic relation has to compare covariant type arguments, and a function
// type has to compare parameters and returns. Rather than call back into the analyzer, they answer
// with an `AnalyzerAssignabilityDecision`: either a DECIDED verdict, or the ORDERED list of
// target/source pairs whose assignability the caller must answer, in which case the relation holds
// exactly when every pair does. That keeps the whole classification here and leaves only the
// recursion with the root.
//
// The well-known-type bag is NULLABLE and that state is live: until the analyzer has loaded its
// MetadataLoadContext there are no metadata facts, and a runtime delegate cannot be recognized at
// all. The bag is built and torn down over an analyzer's lifetime, so this owner is REBUILT at those
// points rather than mutated.

// Either a finished assignability verdict, or the pairs that decide it. `Decided` selects: when it
// is true `Result` is the answer and the pending lists are empty; when it is false the answer is
// "every pending pair is assignable, target ← source, in order".
class AnalyzerAssignabilityDecision {
    Decided: bool
    Result: bool
    PendingTargets: List<TypeInfo>
    PendingSources: List<TypeInfo>

    constructor(decidedValue: bool, resultValue: bool, pendingTargetValues: List<TypeInfo>, pendingSourceValues: List<TypeInfo>) {
        Decided = decidedValue
        Result = resultValue
        PendingTargets = pendingTargetValues
        PendingSources = pendingSourceValues
    }

    static func Answer(value: bool): AnalyzerAssignabilityDecision {
        return new AnalyzerAssignabilityDecision(true, value, new List<TypeInfo>(), new List<TypeInfo>())
    }

    static func Pending(targets: List<TypeInfo>, sources: List<TypeInfo>): AnalyzerAssignabilityDecision {
        if targets.Count == 0 {
            return Answer(true)
        }

        return new AnalyzerAssignabilityDecision(false, false, targets, sources)
    }
}

class AnalyzerAssignabilityFacts {
    declarationContext: AnalyzerDeclarationContext
    wellKnownTypes: AnalyzerWellKnownTypes?

    constructor(context: AnalyzerDeclarationContext, wellKnown: AnalyzerWellKnownTypes?) {
        declarationContext = context
        wellKnownTypes = wellKnown
    }

    // The known generic-to-generic assignability relation: a small, deliberately CLOSED table over
    // the runtime collection interfaces. Both sides must carry the real runtime generic definition —
    // a source-declared `List<T>` of the program's own is not this `List<T>` — and the arities must
    // agree. Type arguments must be identical, except that the four covariant targets accept a
    // reference-like argument pair whose assignability the caller answers.
    func ClassifyKnownGenericAssignability(target: TypeInfo, source: TypeInfo): AnalyzerAssignabilityDecision {
        targetGeneric := target as GenericTypeInfo
        sourceGeneric := source as GenericTypeInfo
        if targetGeneric == null || sourceGeneric == null {
            return AnalyzerAssignabilityDecision.Answer(false)
        }

        if targetGeneric.TypeArguments.Count != sourceGeneric.TypeArguments.Count {
            return AnalyzerAssignabilityDecision.Answer(false)
        }

        if IsKnownGenericConversion(targetGeneric.Name, sourceGeneric.Name) {
            if !TypeInfoIdentityFacts.HasKnownRuntimeGenericDefinition(targetGeneric) || !TypeInfoIdentityFacts.HasKnownRuntimeGenericDefinition(sourceGeneric) {
                return AnalyzerAssignabilityDecision.Answer(false)
            }
        } else {
            if TypeInfoIdentityFacts.AreEqual(targetGeneric, sourceGeneric) {
                return AnalyzerAssignabilityDecision.Answer(false)
            }
            // Identity-shaped generic values succeed through TypeInfoIdentityFacts before this owner
            // is reached (an oblivious shell is transparent there too), so what arrives here under
            // the same head has DIFFERENT arguments — `List<object>` against `List<string>` or
            // `IEqualityComparer<ReferenceIdentityNode>` against `IEqualityComparer<object>` — and
            // the per-argument variance walk below answers it, but only when both sides carry the SAME
            // validated reflected runtime definition. A same-spelled source declaration never acquires
            // this compatibility path.
            targetDefinition := targetGeneric.GenericDefinition as ReflectionTypeInfo
            sourceDefinition := sourceGeneric.GenericDefinition as ReflectionTypeInfo
            if targetGeneric.Name != sourceGeneric.Name || targetDefinition == null || sourceDefinition == null || !TypeInfoIdentityFacts.TypeDefinitionsEqual(targetDefinition, sourceDefinition) {
                return AnalyzerAssignabilityDecision.Answer(false)
            }
        }

        isCovariantTarget := IsCovariantKnownGenericTarget(targetGeneric.Name)
        pendingTargets := new List<TypeInfo>()
        pendingSources := new List<TypeInfo>()
        index := 0
        while index < targetGeneric.TypeArguments.Count {
            targetArgument := targetGeneric.TypeArguments[index]
            sourceArgument := sourceGeneric.TypeArguments[index]
            if !AreKnownGenericArgumentsCompatible(targetArgument, sourceArgument) {
                variance := TargetGenericArgumentVariance(targetGeneric, index)
                isCovariantPosition := isCovariantTarget || variance == GenericParameterAttributes.Covariant
                isContravariantPosition := variance == GenericParameterAttributes.Contravariant
                if (!isCovariantPosition && !isContravariantPosition) || !IsReferenceLikeForVariance(targetArgument) || !IsReferenceLikeForVariance(sourceArgument) {
                    return AnalyzerAssignabilityDecision.Answer(false)
                }

                if isContravariantPosition {
                    pendingTargets.Add(sourceArgument)
                    pendingSources.Add(targetArgument)
                } else {
                    pendingTargets.Add(targetArgument)
                    pendingSources.Add(sourceArgument)
                }
            }

            index = index + 1
        }

        return AnalyzerAssignabilityDecision.Pending(pendingTargets, pendingSources)
    }

    static func TargetGenericArgumentVariance(genericType: GenericTypeInfo, index: int): GenericParameterAttributes {
        definition := genericType.GenericDefinition as ReflectionTypeInfo
        if definition == null || !definition.Type.IsGenericTypeDefinition {
            return GenericParameterAttributes.None
        }

        parameters := definition.Type.GetGenericArguments()
        if index < 0 || index >= parameters.Length {
            return GenericParameterAttributes.None
        }

        varianceBits := Convert.ToInt32(parameters[index].GenericParameterAttributes) & Convert.ToInt32(GenericParameterAttributes.VarianceMask)
        if varianceBits == Convert.ToInt32(GenericParameterAttributes.Covariant) {
            return GenericParameterAttributes.Covariant
        }
        if varianceBits == Convert.ToInt32(GenericParameterAttributes.Contravariant) {
            return GenericParameterAttributes.Contravariant
        }
        return GenericParameterAttributes.None
    }

    // Two type arguments are compatible when they are the SAME type. Identity already sees through
    // an oblivious shell on either side (an external signature's `string!` is source `string`) and
    // keeps a nullable shell distinct, so there is exactly one answer to ask for.
    static func AreKnownGenericArgumentsCompatible(target: TypeInfo, source: TypeInfo): bool {
        return TypeInfoIdentityFacts.AreEqual(target, source)
    }

    static func UnwrapOblivious(candidate: TypeInfo): TypeInfo {
        current := candidate
        oblivious := current as ObliviousTypeInfo
        while oblivious != null {
            current = oblivious.InnerType
            oblivious = current as ObliviousTypeInfo
        }

        return current
    }

    // Array metadata can carry an oblivious shell around the array itself and/or around its
    // element.  Treat those shells as absent for array identity, while keeping nullable shells
    // distinct.  This is the array counterpart of the known-generic compatibility rule above: it
    // repairs an imported method signature whose nullable metadata is unavailable without
    // weakening nominal identity or accepting a nullable element as a non-null element.
    static func AreArrayTypesCompatible(target: TypeInfo, source: TypeInfo): bool {
        targetArray := UnwrapOblivious(target) as ArrayTypeInfo
        sourceArray := UnwrapOblivious(source) as ArrayTypeInfo
        if targetArray == null || sourceArray == null {
            return false
        }

        return AreKnownGenericArgumentsCompatible(targetArray.ElementType, sourceArray.ElementType)
    }

    // THE ARRAY-CONVERSION SHAPE, WITHOUT THE ELEMENT QUESTION. Both sides must be arrays once their
    // oblivious shells are off — those shells are metadata written without a nullable context and say
    // nothing about the array — and what comes back is the pair of element types whose relation
    // decides the conversion. The relation itself is NOT here: array covariance needs an implicit
    // REFERENCE conversion between the elements, which re-enters the assignability engine, so the
    // root answers it and this owner only states the shape.
    static func TryGetArrayConversionElements(target: TypeInfo, source: TypeInfo, out targetElement: TypeInfo, out sourceElement: TypeInfo): bool {
        targetElement = BuiltInTypes.Unknown
        sourceElement = BuiltInTypes.Unknown

        targetArray := UnwrapOblivious(target) as ArrayTypeInfo
        sourceArray := UnwrapOblivious(source) as ArrayTypeInfo
        if targetArray == null || sourceArray == null {
            return false
        }

        targetElement = targetArray.ElementType
        sourceElement = sourceArray.ElementType
        return true
    }

    // Structural function-type assignability. Parameter counts must agree exactly; an INFERRED
    // (unknown) source parameter is accepted without a check rather than rejected, because a lambda
    // whose parameter types are still being inferred must not be pre-judged. Note the directions:
    // a parameter pair is checked source ← target (the target's parameter must be acceptable where
    // the source's is expected) while the return pair is checked target ← source.
    func ClassifyFunctionTypeAssignability(source: FunctionTypeInfo, target: FunctionTypeInfo): AnalyzerAssignabilityDecision {
        sourceParameters := source.ParameterTypes
        targetParameters := target.ParameterTypes
        sourceParameterCount := 0
        if sourceParameters != null {
            sourceParameterCount = sourceParameters.Count
        }

        targetParameterCount := 0
        if targetParameters != null {
            targetParameterCount = targetParameters.Count
        }

        if sourceParameterCount != targetParameterCount {
            return AnalyzerAssignabilityDecision.Answer(false)
        }

        pendingTargets := new List<TypeInfo>()
        pendingSources := new List<TypeInfo>()
        index := 0
        while index < targetParameterCount {
            // A positive count can only come from a present parameter list. Keep the runtime guard
            // here so a broken mutable model object cannot turn a nullable field into an index fault.
            if sourceParameters == null || targetParameters == null {
                return AnalyzerAssignabilityDecision.Answer(false)
            }

            sourceParameter := sourceParameters[index]
            targetParameter := targetParameters[index]
            if !BuiltInTypes.IsUnknown(sourceParameter) {
                pendingTargets.Add(sourceParameter)
                pendingSources.Add(targetParameter)
            }

            index = index + 1
        }

        sourceReturn := source.ReturnType
        targetReturn := target.ReturnType
        if sourceReturn != null && targetReturn != null && !BuiltInTypes.IsUnknown(sourceReturn) {
            pendingTargets.Add(targetReturn)
            pendingSources.Add(sourceReturn)
        }

        return AnalyzerAssignabilityDecision.Pending(pendingTargets, pendingSources)
    }

    // Which types a collection expression may be assigned to, and the element type it then demands.
    // The generic arm is nominal: the instantiation must carry the real runtime definition, so a
    // program's own `List<T>` does not silently accept `[1, 2, 3]`. The reflection arm matches the
    // metadata name and is deliberately NARROWER — the three read-only/sorted spellings the generic
    // arm accepts have no reflection counterpart here.
    func TryGetCollectionElementType(candidate: TypeInfo, out elementType: TypeInfo): bool {
        elementType = BuiltInTypes.Unknown

        genericType := candidate as GenericTypeInfo
        if genericType != null {
            if TypeInfoIdentityFacts.HasKnownRuntimeGenericDefinition(genericType) && IsCollectionGenericName(genericType.Name) && genericType.TypeArguments.Count > 0 {
                elementType = genericType.TypeArguments[0]
                return true
            }
        }

        reflectionType := candidate as ReflectionTypeInfo
        if reflectionType != null {
            reflected := reflectionType.Type
            // `IsGenericType && !IsGenericTypeDefinition` IS `IsConstructedGenericType`, and that
            // distinction is load-bearing: an OPEN definition such as `List<>` names no element
            // type, so it must answer nothing rather than answer with a type parameter.
            if IsCollectionReflectionName(reflected.Name) && reflected.IsGenericType && !reflected.IsGenericTypeDefinition {
                arguments := reflected.GetGenericArguments()
                if arguments.Length > 0 {
                    firstArgument := arguments[0]
                    elementType = new ReflectionTypeInfo(firstArgument)
                    return true
                }
            }
        }

        return false
    }

    // `T[]` → `Span<T>` / `ReadOnlySpan<T>`. Nominal on both halves: the target must be the real
    // runtime span definition (a same-named source type does not qualify) and the element types must
    // be identical after alias resolution — a span is not variant.
    func IsArrayToSpanAssignable(target: TypeInfo, source: TypeInfo): bool {
        array := source as ArrayTypeInfo
        targetGeneric := target as GenericTypeInfo
        if array == null || targetGeneric == null {
            return false
        }

        if targetGeneric.TypeArguments.Count != 1 {
            return false
        }

        if !AnalyzerConversionFacts.IsSpanTypeName(targetGeneric.Name) {
            return false
        }

        spanDefinition := targetGeneric.GenericDefinition as ReflectionTypeInfo
        if spanDefinition == null {
            return false
        }

        runtimeSpan := RequiredRuntimeTypes.Find("System.Span`1, System.Private.CoreLib")
        runtimeReadOnlySpan := RequiredRuntimeTypes.Find("System.ReadOnlySpan`1, System.Private.CoreLib")
        isSpanDefinition := runtimeSpan != null && TypeInfoIdentityFacts.HaveSameReflectionTypeIdentity(spanDefinition.Type, runtimeSpan)
        isReadOnlySpanDefinition := runtimeReadOnlySpan != null && TypeInfoIdentityFacts.HaveSameReflectionTypeIdentity(spanDefinition.Type, runtimeReadOnlySpan)
        if !isSpanDefinition && !isReadOnlySpanDefinition {
            return false
        }

        return TypeInfoIdentityFacts.AreEqual(declarationContext.ResolveDeclaredAlias(targetGeneric.TypeArguments[0]), declarationContext.ResolveDeclaredAlias(array.ElementType))
    }

    // Variance is only offered where a CLR reference conversion could carry it, so the nullable and
    // oblivious shells are transparent and everything else defers to the delegate-reference rule.
    func IsReferenceLikeForVariance(candidate: TypeInfo): bool {
        resolved := declarationContext.ResolveDeclaredAlias(candidate)

        nullableType := resolved as NullableTypeInfo
        if nullableType != null {
            return IsReferenceLikeForVariance(nullableType.InnerType)
        }

        obliviousType := resolved as ObliviousTypeInfo
        if obliviousType != null {
            return IsReferenceLikeForVariance(obliviousType.InnerType)
        }

        return MayUseDelegateReferenceConversion(resolved)
    }

    // Whether a delegate signature position may be crossed by a reference conversion at all. A
    // generic instantiation qualifies — it is a reference type unless it is the one value-typed
    // shape spelled generically, `Nullable<T>` — and anything else answers the reference-type rule.
    func MayUseDelegateReferenceConversion(candidate: TypeInfo): bool {
        resolved := declarationContext.ResolveDeclaredAlias(candidate)

        genericType := resolved as GenericTypeInfo
        if genericType != null {
            return genericType.Name != "Nullable"
        }

        return AnalyzerConversionFacts.IsReferenceType(resolved)
    }

    // The expected types a bare callable reference (a method group, a lambda) can bind to: a source
    // function type, the two compiler-known delegate generics by NAME, or a real runtime delegate.
    // The nullable and oblivious shells are transparent; every other expected type rejects it, which
    // is what turns `x := SomeMethod` into a diagnostic rather than a value.
    func CanBindCallableReferenceToExpectedType(expectedType: TypeInfo): bool {
        resolvedExpected := declarationContext.ResolveDeclaredAlias(expectedType)

        functionType := resolvedExpected as FunctionTypeInfo
        if functionType != null {
            return true
        }

        // A CONSTRUCTED GENERIC DELEGATE, BY WHAT IT IS as well as by what it is CALLED. The name test
        // alone said `Predicate<string>`, `Comparison<int>`, `Converter<T, R>` and `EventHandler<T>`
        // could not take a method group, so naming one there reported NL411 "must be called or passed
        // to a delegate" — about a position that is exactly a delegate. The definition's base type
        // answers for every one of them.
        //
        // THE TWO NAMES REMAIN, and not as a shortcut: `Func` and `Action` are the two spellings the
        // analyzer also builds WITHOUT a reflected definition behind them (the same reason
        // `IsLambdaAssignableToDelegate` reads their type arguments positionally), and such a
        // spelling has no base type to consult.
        genericType := resolvedExpected as GenericTypeInfo
        if genericType != null {
            return genericType.Name == "Func" || genericType.Name == "Action" || TypeInfoIdentityFacts.IsRuntimeDelegateDefinition(genericType)
        }

        reflectionType := resolvedExpected as ReflectionTypeInfo
        if reflectionType != null {
            // THE METADATA SPELLING IS THE THIRD ANSWER, and leaving it out made this question depend on
            // WHICH ASSEMBLY THE DELEGATE CAME FROM. `IsDelegateType` asks the well-known `Delegate`
            // and `IsRuntimeDelegateType` asks the core library's, and both compare by CLR identity —
            // so a delegate loaded into a `MetadataLoadContext`, which is every delegate a reference
            // assembly declares, answered NO to a question about its own kind. Naming a method where
            // `NotifyCollectionChangedEventHandler` or `ConsoleCancelEventHandler` was expected then
            // reported NL411 "must be called or passed to a delegate" at a position that IS one.
            return IsDelegateType(reflectionType.Type) || AnalyzerCallableReferenceFacts.IsRuntimeDelegateType(reflectionType.Type) || AnalyzerCallableReferenceFacts.IsMetadataDelegateType(reflectionType.Type)
        }

        obliviousType := resolvedExpected as ObliviousTypeInfo
        if obliviousType != null {
            return CanBindCallableReferenceToExpectedType(obliviousType.InnerType)
        }

        nullableType := resolvedExpected as NullableTypeInfo
        if nullableType != null {
            return CanBindCallableReferenceToExpectedType(nullableType.InnerType)
        }

        return false
    }

    // A SOURCE FUNCTION NAMED WHERE `System.Delegate` OR `System.MulticastDelegate` IS EXPECTED. The two
    // roots name no signature, so `CanBindCallableReferenceToExpectedType` refuses them; but a method
    // with ONE declaration has a NATURAL FUNCTION TYPE (C# 10) -- the `Func`/`Action` its signature
    // spells -- and that converts to them by reference. The candidate decides, not the expected type
    // alone: an overloaded group is not a `FunctionTypeInfo` and never reaches here, and a signature
    // no `Func`/`Action` can spell (`ref`/`out`, generic, more than 16 parameters) has no natural type.
    // The event slot (`event E: Delegate`) keeps asking the narrower question and keeps its error.
    func CanBindCallableReferenceToBroadDelegate(expectedType: TypeInfo, candidate: TypeInfo): bool {
        resolvedExpected := declarationContext.ResolveDeclaredAlias(expectedType)

        obliviousType := resolvedExpected as ObliviousTypeInfo
        if obliviousType != null {
            return CanBindCallableReferenceToBroadDelegate(obliviousType.InnerType, candidate)
        }

        nullableType := resolvedExpected as NullableTypeInfo
        if nullableType != null {
            return CanBindCallableReferenceToBroadDelegate(nullableType.InnerType, candidate)
        }

        reflectionType := resolvedExpected as ReflectionTypeInfo
        if reflectionType == null || !AnalyzerCallableReferenceFacts.IsBroadDelegateRootType(reflectionType.Type) {
            return false
        }

        resolvedCandidate := declarationContext.ResolveDeclaredAlias(candidate)
        return AnalyzerCallableReferenceFacts.HasNaturalCallableReferenceType(resolvedCandidate)
    }

    // An untyped lambda may arrive here with unknown parameter or return types after NL203 has already
    // explained why `Delegate` cannot supply its signature. Defer this one assignment check so that
    // diagnostic does not cascade into a second, less useful type-mismatch error. Declared method groups
    // and lambdas with a complete signature still use the ordinary conversion rules above.
    func CanDeferUnresolvedLambdaToBroadDelegate(expectedType: TypeInfo, candidate: TypeInfo): bool {
        resolvedExpected := declarationContext.ResolveDeclaredAlias(expectedType)

        obliviousType := resolvedExpected as ObliviousTypeInfo
        if obliviousType != null {
            return CanDeferUnresolvedLambdaToBroadDelegate(obliviousType.InnerType, candidate)
        }

        nullableType := resolvedExpected as NullableTypeInfo
        if nullableType != null {
            return CanDeferUnresolvedLambdaToBroadDelegate(nullableType.InnerType, candidate)
        }

        reflectionType := resolvedExpected as ReflectionTypeInfo
        if reflectionType == null || !AnalyzerCallableReferenceFacts.IsBroadDelegateRootType(reflectionType.Type) {
            return false
        }

        resolvedCandidate := declarationContext.ResolveDeclaredAlias(candidate)
        functionType := resolvedCandidate as FunctionTypeInfo
        if functionType == null || AnalyzerCallableReferenceFacts.HasSourceFunctionIdentity(functionType) {
            return false
        }

        let candidateReturnType: TypeInfo? = functionType.ReturnType
        if candidateReturnType == null || BuiltInTypes.IsUnknown(candidateReturnType) {
            return true
        }

        parameterTypes := functionType.ParameterTypes
        if parameterTypes != null {
            for parameterType in parameterTypes {
                if BuiltInTypes.IsUnknown(parameterType) {
                    return true
                }
            }
        }

        return false
    }

    // A CONCRETE delegate type in the load context: something that derives from `System.Delegate`
    // without BEING one of the two abstract roots, since neither root names a callable signature.
    // Without metadata facts nothing is a delegate.
    func IsDelegateType(candidate: Type): bool {
        facts := wellKnownTypes
        if facts == null {
            return false
        }

        if !facts.Delegate.IsAssignableFrom(candidate) {
            return false
        }

        return !AnalyzerCallableReferenceFacts.IsBroadDelegateRootType(candidate)
    }

    // The known generic-to-generic relation, stated once. Read as "a source on the right is
    // assignable to a target on the left".
    static func IsKnownGenericConversion(targetName: string, sourceName: string): bool {
        if targetName == "IEnumerable" {
            return sourceName == "IEnumerable" || sourceName == "List" || sourceName == "ICollection" || sourceName == "IList" || sourceName == "HashSet" || sourceName == "Queue" || sourceName == "IReadOnlyList"
        }

        if targetName == "IQueryable" {
            return sourceName == "IQueryable"
        }

        if targetName == "ICollection" {
            return sourceName == "List" || sourceName == "IList" || sourceName == "HashSet"
        }

        if targetName == "IList" {
            return sourceName == "List"
        }

        if targetName == "IReadOnlyCollection" {
            return sourceName == "List" || sourceName == "IReadOnlyList" || sourceName == "HashSet" || sourceName == "Queue"
        }

        if targetName == "IReadOnlyList" {
            return sourceName == "List"
        }

        // The two-argument mirror of the row above, and the analyser half of the columnar catalog's
        // `Dictionary`/`SortedDictionary` -> `IReadOnlyDictionary` upcast. It is deliberately absent
        // from `IsCovariantKnownGenericTarget`: the read-only dictionary is covariant in its VALUE
        // only, and its KEY is invariant, so both arguments must match exactly — which is the same
        // rule the emitter's conversion row enforces.
        if targetName == "IReadOnlyDictionary" {
            return sourceName == "Dictionary" || sourceName == "SortedDictionary"
        }

        return false
    }

    // The four read-only/streaming targets whose type argument is covariant. The mutable ones are
    // NOT: `ICollection<Animal>` must not accept an `ICollection<Dog>`, or a caller could add a cat.
    static func IsCovariantKnownGenericTarget(name: string): bool {
        return name == "IEnumerable" || name == "IQueryable" || name == "IReadOnlyCollection" || name == "IReadOnlyList"
    }

    static func IsCollectionGenericName(name: string): bool {
        return name == "List" || name == "HashSet" || name == "IList" || name == "ICollection" || name == "IEnumerable" || name == "IQueryable" || name == "ISet" || name == "Queue" || name == "Stack" || name == "LinkedList" || name == "Collection" || name == "ObservableCollection" || name == "SortedSet" || name == "IReadOnlyList" || name == "IReadOnlyCollection"
    }

    static func IsCollectionReflectionName(name: string): bool {
        return name.StartsWith("List`") || name.StartsWith("HashSet`") || name.StartsWith("IList`") || name.StartsWith("ICollection`") || name.StartsWith("IEnumerable`") || name.StartsWith("IQueryable`") || name.StartsWith("ISet`") || name.StartsWith("Queue`") || name.StartsWith("Stack`") || name.StartsWith("LinkedList`") || name.StartsWith("Collection`") || name.StartsWith("ObservableCollection`")
    }
}
