namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.Reflection
import NSharpLang.Compiler.Ast


// THE TWO KINDS THE CONSTRUCTION FAMILY WALKS UNDER, AND WHY THERE ARE EXACTLY TWO.
//
// `new T(a) { M: v }` and `t with { M: v }` are the same question asked twice — what does an
// initializer entry mean against the member it names — so they are ONE owner with ONE protocol. What
// they do NOT share is the door their value walk goes through:
//
//   1  the ORDINARY walk. Every one of `new`'s seven walk sites is this: a plain expression analysis,
//      bracketed where a type is expected by the ambient slot, which THIS OWNER opens in the instant
//      the step is handed out and closes at the top of the `Supply` that consumes it. That is the
//      slice-51 bracket, and it applies because the C# bracketed a plain `AnalyzeExpression` and
//      never `AnalyzeExpressionWithExpectedType` — a slot-write has no lambda fork inside it.
//   2  the NAMED-EXPECTED-TYPE walk, which `with` and only `with` asks for. It is not kind 1 with an
//      extra argument: it forks to the lambda walk for a lambda value, which `t with { Fn: x => x }`
//      can have, so the owner cannot simulate it by writing the slot around a kind 1. This is
//      slice 52's distinction and these are the same two doors `DriveTargetTypedOperand` has.
//
// The numbering is this walk's own protocol with its own driver and starts at 1; the other walks'
// numbers mean different operations and none of them is a shared vocabulary.
class ConstructionRequest {
    Kind: int
    Node: Expression?
    ExpectedType: TypeInfo?

    constructor(kind: int, node: Expression?, expectedType: TypeInfo?) {
        Kind = kind
        Node = node
        ExpectedType = expectedType
    }
}

// THE WHOLE STATE, SUSPENDED ACROSS AS MANY STEPS AS THE CONSTRUCTION HAS OPERANDS.
//
// TWO COUNTERS RATHER THAN ONE, BECAUSE A SUSPENDED WALK MUST ANSWER TWO DIFFERENT QUESTIONS.
// `Stage` says WHERE IN THE FORM the walk is and only ever moves forward; `Phase` says WHICH STEP IS
// OUTSTANDING and returns to 0 the moment it is answered. Folding them into one number is what makes
// a resumable walk re-run a section it already finished, which is exactly the bug a `new int[n]` with
// no initializer would have hit: the length stage would have been re-entered after its own answer
// and reported the argument conflict a second time.
//
// `Stage`, for a `new`: 0 the constructor arguments, 1 the sized-array length, 2 the initializer
// entries, 3 finished. A `with` uses stage 2 alone — its target is its phase-11 step.
//
// `Phase`: 0 nothing outstanding; 1 a CONSTRUCTOR ARGUMENT (bracketed to `int` for a SoA capacity);
// 2 the SIZED-ARRAY LENGTH; 3 an INITIALIZER INDEX; 4 an INITIALIZER VALUE (bracketed when a member
// or element type was resolved for it); 11 the `with` TARGET; 12 a `with` PROPERTY INDEX; 13 a
// `with` PROPERTY VALUE; 99 finished.
//
// `ArgIndex` and `PropIndex` are the two cursors and `PropertyStarted` marks an entry whose
// once-per-entry work — the SoA shape refusal on a `with`, the index step on both — has already run.
// `PendingMemberType` and `PendingElementType` are the per-entry decisions taken BEFORE the value
// step is handed out and consumed by the `Supply` that answers it: they are how the NL202 front door
// survives suspension. `SavedExpectedType` is the ambient slot's previous value and is non-null only
// while a bracketed step is outstanding.
class ConstructionState {
    newValue: NewExpression?
    withValue: WithExpression?

    New: NewExpression? => newValue
    With: WithExpression? => withValue

    Phase: int
    Stage: int
    HeadResolved: bool
    ResultType: TypeInfo
    ConstructedType: TypeInfo
    UnionCaseName: string?
    SoaConstruction: SoaRecordTypeInfo?
    ConstructorArgumentTypes: List<TypeInfo>
    ConstructorSelectionDone: bool
    ReportedConstructorArity: bool
    HasHeadError: bool
    SelectedSourceConstructor: DeclaredMemberInfo?
    SelectedReflectedConstructor: ConstructorInfo?
    SelectedConstructorSignature: FunctionTypeInfo?
    ArgIndex: int
    PropIndex: int
    PropertyStarted: bool
    ShapeUnsupported: bool
    SavedExpectedType: TypeInfo?
    PendingMemberType: TypeInfo?
    PendingElementType: TypeInfo?
    PendingTargetKind: string
    // `new { Name: value, ... }`: the walk collects one property per entry and the result is the
    // anonymous type those properties describe, built once the last value has answered.
    IsAnonymousObject: bool
    AnonymousProperties: List<AnonymousObjectPropertyInfo>

    constructor(newExpression: NewExpression?, withExpression: WithExpression?) {
        newValue = newExpression
        withValue = withExpression
        Phase = 0
        Stage = 0
        HeadResolved = false
        ResultType = BuiltInTypes.Unknown
        ConstructedType = BuiltInTypes.Unknown
        UnionCaseName = null
        SoaConstruction = null
        ConstructorArgumentTypes = new List<TypeInfo>()
        ConstructorSelectionDone = false
        ReportedConstructorArity = false
        HasHeadError = false
        SelectedSourceConstructor = null
        SelectedReflectedConstructor = null
        SelectedConstructorSignature = null
        ArgIndex = 0
        PropIndex = 0
        PropertyStarted = false
        ShapeUnsupported = false
        SavedExpectedType = null
        PendingMemberType = null
        PendingElementType = null
        PendingTargetKind = "array"
        IsAnonymousObject = false
        AnonymousProperties = new List<AnonymousObjectPropertyInfo>()
    }
}

// The playground is an interpreter, so it cannot rediscover a reflected constructor by testing
// boxed runtime arguments. Retain the constructor the ordinary analyzer overload resolver selected
// and let the interpreter map that exact metadata member to its runtime handle.
class AnalyzerConstructionArgumentBinding {
    ArgumentIndex: int
    ParameterIndex: int
    Kind: int
    ParameterType: TypeInfo
    ConversionType: TypeInfo
    DefaultValue: object?

    constructor(argumentIndex: int, parameterIndex: int, kind: int, parameterType: TypeInfo, conversionType: TypeInfo, defaultValue: object?) {
        ArgumentIndex = argumentIndex
        ParameterIndex = parameterIndex
        Kind = kind
        ParameterType = parameterType
        ConversionType = conversionType
        DefaultValue = defaultValue
    }
}

class AnalyzerInterfaceSlotImplementation {
    SlotDeclaration: Declaration?
    RuntimeSlot: MethodInfo?
    SlotOwnerType: TypeInfo
    Implementation: Declaration

    constructor(slotDeclaration: Declaration?, runtimeSlot: MethodInfo?, slotOwnerType: TypeInfo, implementation: Declaration) {
        SlotDeclaration = slotDeclaration
        RuntimeSlot = runtimeSlot
        SlotOwnerType = slotOwnerType
        Implementation = implementation
    }
}

class AnalyzerConstructionBinding {
    ReflectedConstructor: ConstructorInfo?
    SourceConstructor: Declaration?
    ConstructedType: TypeInfo
    ParameterCount: int
    ArgumentBindings: List<AnalyzerConstructionArgumentBinding>
    InterfaceImplementations: List<AnalyzerInterfaceSlotImplementation>
    VirtualImplementations: List<AnalyzerInterfaceSlotImplementation>

    constructor(reflectedConstructor: ConstructorInfo?, sourceConstructor: Declaration?, constructedType: TypeInfo, parameterCount: int, argumentBindings: List<AnalyzerConstructionArgumentBinding>, interfaceImplementations: List<AnalyzerInterfaceSlotImplementation>, virtualImplementations: List<AnalyzerInterfaceSlotImplementation>) {
        ReflectedConstructor = reflectedConstructor
        SourceConstructor = sourceConstructor
        ConstructedType = constructedType
        ParameterCount = parameterCount
        ArgumentBindings = argumentBindings
        InterfaceImplementations = interfaceImplementations
        VirtualImplementations = virtualImplementations
    }

    func FindInterfaceImplementation(slotDeclaration: Declaration?, runtimeSlot: MethodInfo?, slotOwnerType: TypeInfo?): Declaration? {
        if slotDeclaration == null && runtimeSlot == null {
            return null
        }
        for mapping in InterfaceImplementations {
            if slotDeclaration != null && Object.ReferenceEquals(mapping.SlotDeclaration, slotDeclaration) && slotOwnerType != null && TypeInfoIdentityFacts.AreEqual(mapping.SlotOwnerType, slotOwnerType) {
                return mapping.Implementation
            }
            // Compare the closed metadata slot identity. Reflection can materialize equivalent
            // MethodInfo wrappers through different interface-closure paths, so object equality
            // alone is not a reliable key.
            if runtimeSlot != null && mapping.RuntimeSlot != null && RuntimeInterfaceSlotsMatch(mapping.RuntimeSlot, runtimeSlot) {
                return mapping.Implementation
            }
        }
        return null
    }

    func FindVirtualImplementation(slotDeclaration: Declaration?): Declaration? {
        if slotDeclaration == null {
            return null
        }
        for mapping in VirtualImplementations {
            if Object.ReferenceEquals(mapping.SlotDeclaration, slotDeclaration) {
                return mapping.Implementation
            }
        }
        return null
    }

    static func RuntimeInterfaceSlotsMatch(left: MethodInfo, right: MethodInfo): bool {
        if left == null || right == null {
            return false
        }
        if left.Equals(right) {
            return true
        }
        leftOwner := left.DeclaringType
        rightOwner := right.DeclaringType
        if leftOwner == null || rightOwner == null || !TypeInfoIdentityFacts.HaveSameRuntimeAndReferenceTypeIdentity(leftOwner, rightOwner) || left.Name != right.Name || left.IsStatic != right.IsStatic || left.IsGenericMethod != right.IsGenericMethod {
            return false
        }
        leftGenericCount := left.GetGenericArguments().Length
        rightGenericCount := right.GetGenericArguments().Length
        if leftGenericCount != rightGenericCount {
            return false
        }
        leftParameters := left.GetParameters()
        rightParameters := right.GetParameters()
        if leftParameters.Length != rightParameters.Length || !TypeInfoIdentityFacts.HaveSameRuntimeAndReferenceTypeIdentity(left.ReturnType, right.ReturnType) {
            return false
        }
        index := 0
        while index < leftParameters.Length {
            if leftParameters[index].IsOut != rightParameters[index].IsOut || leftParameters[index].IsIn != rightParameters[index].IsIn || !TypeInfoIdentityFacts.HaveSameRuntimeAndReferenceTypeIdentity(leftParameters[index].ParameterType, rightParameters[index].ParameterType) {
                return false
            }
            index += 1
        }
        return true
    }
}

// WHAT CONSTRUCTING A VALUE MEANS — the expression walk's `new` and `with` arms whole, the
// object-initializer rule they share, and the eleven refusals they own between them.
//
// THE NL202 FRONT DOOR IS THIS OWNER'S MOST IMPORTANT RESPONSIBILITY AND IT IS NOT A CONVENIENCE.
// `EmitValueCoercion` silently no-ops when it is handed a closed generic over an emitted user type,
// so nothing downstream will catch `Items: List<Rs>` stored into a `List<Pt>` field: the IL backend
// stores it unchecked and every later read is type-confused. The assignability gate on an
// initializer value — here for `new`, and again for `with` — is the ONLY guard, which is why it runs
// on every named entry whose member type resolved and why a member whose type could NOT be resolved
// reliably skips the check rather than guessing at it.
//
// WHAT IT OWNS. **NL203** (a target-typed `new` with nothing to infer from), **NL207** three times (a
// bare generic type constructed without arguments; a union case given the wrong number of type
// arguments; a generic union case given none and with no closed expected type to adopt), **NL303**
// twice in its own voice (a case the union does not declare, a property the case does not declare)
// and twice more through `AnalyzerMemberAccess`'s published rendering (an absent initializer member,
// on the open type and on the constructed one), **NL321** (a sized array that also passes
// constructor arguments, or a C#-style array initializer), **NL402** twice (a SoA table
// constructed with the wrong argument count, or with a name that is not `capacity`), **NL309**
// (a readonly field written by an initializer),
// **NL301** twice for SoA table initializer shapes and once for a SoA table member written directly,
// and **NL202** four times — a non-`int` array length, an element that does not fit its array or
// collection target, and the two initializer-value mismatches this owner exists to catch.
//
// WHAT IT DOES NOT OWN: every SoA row escape and direct-column value escape it raises is
// `AnalyzerSoaEscape`'s and is merely asked, which makes this the SIXTH consecutive family whose SoA
// reports belong elsewhere; the undefined-member RENDERING is `AnalyzerMemberAccess`'s, published in
// slice 56 for exactly these three callers.
//
// THE READONLY-FIELD FACT IS ASKED OF THE FAMILY THAT OWNS IT. It was reproduced here while
// `Analyzer.cs` still held the write-target family; that family is now `AnalyzerWriteTargets` and the
// duplicate is gone, which is the end-state the slice that reproduced it named.
class AnalyzerConstruction {
    diagnosticsValue: AnalyzerDiagnosticSink
    spansValue: AnalyzerDiagnosticSpans
    scopesValue: AnalyzerScopeStack
    declarationContextValue: AnalyzerDeclarationContext
    typeResolverValue: AnalyzerTypeResolver
    typeSubstitutionValue: AnalyzerTypeSubstitution
    projectDiscoveryValue: AnalyzerProjectTypeDiscovery
    ambientValue: AnalyzerAmbientContext
    soaEscapeValue: AnalyzerSoaEscape
    memberAccessValue: AnalyzerMemberAccess
    arrayLiteralValue: AnalyzerArrayLiteral
    constantFactsValue: AnalyzerConstantExpressionFacts
    assignabilityValue: AnalyzerAssignability
    memberResolutionValue: AnalyzerMemberResolution
    matchExhaustivenessValue: AnalyzerMatchExhaustiveness
    clrTypeConversionValue: AnalyzerClrTypeConversion
    writeTargetsValue: AnalyzerWriteTargets
    functionTypeFactoryValue: AnalyzerFunctionTypeFactory
    syntheticCallWalkValue: AnalyzerSyntheticCallWalk

    constructor(diagnostics: AnalyzerDiagnosticSink, spans: AnalyzerDiagnosticSpans, scopes: AnalyzerScopeStack, declarationContext: AnalyzerDeclarationContext, typeResolver: AnalyzerTypeResolver, typeSubstitution: AnalyzerTypeSubstitution, projectDiscovery: AnalyzerProjectTypeDiscovery, ambient: AnalyzerAmbientContext, soaEscape: AnalyzerSoaEscape, memberAccess: AnalyzerMemberAccess, arrayLiteral: AnalyzerArrayLiteral, constantFacts: AnalyzerConstantExpressionFacts, assignability: AnalyzerAssignability, memberResolution: AnalyzerMemberResolution, matchExhaustiveness: AnalyzerMatchExhaustiveness, clrTypeConversion: AnalyzerClrTypeConversion, writeTargets: AnalyzerWriteTargets, functionTypeFactory: AnalyzerFunctionTypeFactory, syntheticCallWalk: AnalyzerSyntheticCallWalk) {
        diagnosticsValue = diagnostics
        spansValue = spans
        scopesValue = scopes
        declarationContextValue = declarationContext
        typeResolverValue = typeResolver
        typeSubstitutionValue = typeSubstitution
        projectDiscoveryValue = projectDiscovery
        ambientValue = ambient
        soaEscapeValue = soaEscape
        memberAccessValue = memberAccess
        arrayLiteralValue = arrayLiteral
        constantFactsValue = constantFacts
        assignabilityValue = assignability
        memberResolutionValue = memberResolution
        matchExhaustivenessValue = matchExhaustiveness
        clrTypeConversionValue = clrTypeConversion
        writeTargetsValue = writeTargets
        functionTypeFactoryValue = functionTypeFactory
        syntheticCallWalkValue = syntheticCallWalk
    }

    // Construction expressions are visited in source order, while a duck-interface slot can be
    // selected by a later function body. Complete each source object's dispatch facts after the
    // declaration walk, when all analyzer-selected slots are available.
    func FinalizeDuckInterfaceImplementationMaps(semanticModel: SemanticModel) {
        if semanticModel == null {
            return
        }
        for binding in semanticModel.ConstructionBindings.Values {
            if binding == null {
                continue
            }
            sourceDefinition := declarationContextValue.ResolveDeclaredAlias(binding.ConstructedType)
            constructedSource := sourceDefinition as GenericTypeInfo
            if constructedSource != null && constructedSource.GenericDefinition != null {
                sourceDefinition = constructedSource.GenericDefinition
            }
            if sourceDefinition as ClassTypeInfo != null || sourceDefinition as StructTypeInfo != null || sourceDefinition as RecordTypeInfo != null {
                AwaitablePatternBinder.AddSelectedSourceDuckInterfaceImplementations(binding.ConstructedType, declarationContextValue, semanticModel, binding.InterfaceImplementations)
            }
        }
    }

    // THE `new` DOOR.
    func Begin(expression: Expression): ConstructionState {
        node := expression as NewExpression
        state := new ConstructionState(node, null)
        if node == null {
            state.Phase = 99
        }

        return state
    }

    // THE `with` DOOR. Its first step is the target, and it is handed out immediately: unlike `new`
    // there is nothing to decide before the target has answered.
    func BeginWith(expression: Expression): ConstructionState {
        node := expression as WithExpression
        state := new ConstructionState(null, node)
        if node == null {
            state.Phase = 99
            return state
        }

        state.Phase = 11
        return state
    }

    // THE NEXT STEP THE DRIVER MUST PERFORM, or null when this walk is finished.
    //
    // Every bracket opens HERE, in the same instant the step is handed out, and closes at the top of
    // the `Supply` that consumes its answer — an owner that opened it earlier would leave the slot
    // written across a gap the C# never had.
    func NextStep(state: ConstructionState): ConstructionRequest? {
        if state.Phase == 99 {
            return null
        }

        if state.With != null {
            return NextWithStep(state)
        }

        node := state.New
        if node == null {
            state.Phase = 99
            return null
        }

        if !state.HeadResolved {
            state.HeadResolved = true
            ResolveConstructedType(state, node)
        }

        if state.Stage == 0 {
            argumentStep := NextConstructorArgumentStep(state, node)
            if argumentStep != null {
                return argumentStep
            }

            SelectConstructorAndReportRequiredMembers(state, node)
            ValidateSoaRecordConstructionIfNeeded(state, node)
            state.Stage = 1
        }

        if state.Stage == 1 {
            state.Stage = 2
            lengthStep := NextArrayLengthStep(state, node)
            if lengthStep != null {
                return lengthStep
            }
        }

        return NextInitializerStep(state, node)
    }

    // THE ANSWER TO THE OUTSTANDING STEP. A null answer is `unknown` rather than a missing one — the
    // analyzer's expression walk never answers null, and a walk that saw one would carry it into a
    // report.
    func Supply(state: ConstructionState, answer: TypeInfo?) {
        answered: TypeInfo = BuiltInTypes.Unknown
        if answer != null {
            answered = answer
        }

        if state.Phase == 1 {
            ConstructorArgumentAnswered(state, answered)
            return
        }

        if state.Phase == 2 {
            ArrayLengthAnswered(state, answered)
            return
        }

        if state.Phase == 3 {
            InitializerIndexAnswered(state, answered)
            return
        }

        if state.Phase == 4 {
            InitializerValueAnswered(state, answered)
            return
        }

        if state.Phase == 11 {
            WithTargetAnswered(state, answered)
            return
        }

        if state.Phase == 12 {
            WithIndexAnswered(state, answered)
            return
        }

        if state.Phase == 13 {
            WithValueAnswered(state, answered)
        }
    }

    func Result(state: ConstructionState): TypeInfo {
        return state.ResultType
    }

    // Freeze the constructor decision and its argument conversions while the analyzer still owns
    // the selected overload. The playground consumes this result directly; it does not repeat
    // parameter-name, params-tail, default-value, or conversion-target matching at runtime.
    func CreateSemanticBinding(state: ConstructionState, semanticModel: SemanticModel): AnalyzerConstructionBinding? {
        if state == null || state.New == null || semanticModel == null {
            return null
        }
        signature := state.SelectedConstructorSignature
        constructorNode := state.New
        argumentBindings := new List<AnalyzerConstructionArgumentBinding>()
        parameterCount := 0
        if signature != null && signature.ParameterTypes != null {
            parameterCount = signature.ParameterTypes.Count
            call := ConstructorCall(constructorNode)
            placements := AnalyzerSyntheticCallFacts.BindFunctionArguments(signature, ".ctor", call, 0)
            comparisons := syntheticCallWalkValue.GetCallArgumentComparisons(signature, call, state.ConstructorArgumentTypes, null)
            paramsIndex := AnalyzerOverloadFacts.GetSyntheticParamsParameterIndex(signature, parameterCount)
            selectedConstructor := state.SelectedReflectedConstructor
            if paramsIndex < 0 && selectedConstructor != null {
                reflectedParameters := selectedConstructor.GetParameters()
                if reflectedParameters.Length == parameterCount && parameterCount > 0 && AnalyzerOverloadFacts.IsParamsParameter(reflectedParameters[parameterCount - 1]) {
                    paramsIndex = parameterCount - 1
                }
            }
            assigned := new bool[](parameterCount)
            argumentIndex := 0
            while argumentIndex < constructorNode.ConstructorArguments.Count {
                parameterIndex := placements.ParameterIndexByArgument[argumentIndex]
                comparison := comparisons[argumentIndex]
                if parameterIndex < 0 || parameterIndex >= parameterCount || comparison == null {
                    return null
                }
                parameterType := signature.ParameterTypes[parameterIndex]
                conversionType := comparison.ExpectedType
                if conversionType == null {
                    conversionType = parameterType
                }
                kind := 0
                if parameterIndex == paramsIndex && !TypeInfoIdentityFacts.AreEqual(conversionType, parameterType) {
                    kind = 1
                }
                argumentBindings.Add(new AnalyzerConstructionArgumentBinding(argumentIndex, parameterIndex, kind, parameterType, conversionType, null))
                assigned[parameterIndex] = true
                argumentIndex += 1
            }

            if selectedConstructor != null {
                reflectedParameters := selectedConstructor.GetParameters()
                parameterIndex := 0
                while parameterIndex < parameterCount && parameterIndex < reflectedParameters.Length {
                    if !assigned[parameterIndex] {
                        parameterType := signature.ParameterTypes[parameterIndex]
                        if parameterIndex == paramsIndex {
                            elementType := ConstructionParamsElementType(parameterType)
                            if elementType == null {
                                return null
                            }
                            argumentBindings.Add(new AnalyzerConstructionArgumentBinding(-1, parameterIndex, 1, parameterType, elementType, null))
                        } else if reflectedParameters[parameterIndex].IsOptional {
                            argumentBindings.Add(new AnalyzerConstructionArgumentBinding(-1, parameterIndex, 2, parameterType, parameterType, reflectedParameters[parameterIndex].RawDefaultValue))
                        } else {
                            return null
                        }
                    }
                    parameterIndex += 1
                }
            }
        }

        sourceConstructor := state.SelectedSourceConstructor == null ? null : state.SelectedSourceConstructor.SourceConstructor
        interfaceMap := new List<AnalyzerInterfaceSlotImplementation>()
        virtualMap := new List<AnalyzerInterfaceSlotImplementation>()
        sourceDefinition := declarationContextValue.ResolveDeclaredAlias(state.ConstructedType)
        constructedSource := sourceDefinition as GenericTypeInfo
        if constructedSource != null && constructedSource.GenericDefinition != null {
            sourceDefinition = constructedSource.GenericDefinition
        }
        if sourceDefinition as ClassTypeInfo != null || sourceDefinition as StructTypeInfo != null || sourceDefinition as RecordTypeInfo != null {
            interfaceMap = AwaitablePatternBinder.BuildSourceInterfaceImplementationMap(state.ConstructedType, declarationContextValue, semanticModel)
            virtualMap = AwaitablePatternBinder.BuildSourceVirtualImplementationMap(state.ConstructedType, declarationContextValue, semanticModel)
        }
        return new AnalyzerConstructionBinding(state.SelectedReflectedConstructor, sourceConstructor, state.ConstructedType, parameterCount, argumentBindings, interfaceMap, virtualMap)
    }

    static func ConstructionParamsElementType(parameterType: TypeInfo): TypeInfo? {
        oblivious := parameterType as ObliviousTypeInfo
        if oblivious != null {
            return ConstructionParamsElementType(oblivious.InnerType)
        }
        nullable := parameterType as NullableTypeInfo
        if nullable != null {
            return ConstructionParamsElementType(nullable.InnerType)
        }
        array := parameterType as ArrayTypeInfo
        if array != null {
            return array.ElementType
        }
        reflection := parameterType as ReflectionTypeInfo
        if reflection != null && reflection.Type.IsArray {
            element := reflection.Type.GetElementType()
            if element != null {
                return new ReflectionTypeInfo(element)
            }
        }
        return null
    }

    // ------------------------------------------------------------------------------------------
    // THE `new` HEAD: WHAT TYPE IS BEING CONSTRUCTED.
    // ------------------------------------------------------------------------------------------

    // A target-typed `new` adopts the ambient expected type and is refused when there is none.
    //
    // AN ANONYMOUS OBJECT IS NEVER TARGET-TYPED. `new { Name: value }` always creates the anonymous
    // type its entries describe, whatever slot it is written into — which is what the backend builds
    // and what C# means by the same braces. A slot that wants a declared type gets the ordinary NL202
    // against that anonymous type, with the spelling that names the type in the hint.
    func ResolveConstructedType(state: ConstructionState, node: NewExpression) {
        errorsBefore := diagnosticsValue.ErrorCount
        state.UnionCaseName = null
        if IsAnonymousObjectCreation(node) {
            state.IsAnonymousObject = true
            state.ConstructedType = BuiltInTypes.Unknown
            state.ResultType = BuiltInTypes.Unknown
            return
        }

        if node.Type == null {
            expected := ambientValue.CurrentExpectedType
            if expected == null {
                ReportCannotInferTargetTypedNew(node)
                state.ConstructedType = BuiltInTypes.Unknown
            } else {
                state.ConstructedType = expected
                ReportAbstractInstantiationIfNeeded(state, node)
                ReportConstructionConstraintViolationsIfNeeded(state, node)
            }
        } else {
            state.ConstructedType = typeResolverValue.ResolveDeclaredType(node.Type)
            ReportBareGenericConstructionIfNeeded(state, node)
            ReportAbstractInstantiationIfNeeded(state, node)
            ReportTypeParameterConstructionIfNeeded(state, node)
            ReportConstructionConstraintViolationsIfNeeded(state, node)
            ResolveUnionCaseConstruction(state, node)
        }

        state.SoaConstruction = declarationContextValue.ResolveDeclaredAlias(NonNullableType(state.ConstructedType)) as SoaRecordTypeInfo
        if !BuiltInTypes.IsUnknown(state.ConstructedType) {
            ReportConstructorArityIfNeeded(state, node)
        }

        if diagnosticsValue.ErrorCount > errorsBefore {
            state.HasHeadError = true
        }

        state.ResultType = state.ConstructedType
    }

    // ------------------------------------------------------------------------------------------
    // NL344 — A `required` MEMBER THE CREATION NEVER SETS.
    // ------------------------------------------------------------------------------------------
    //
    // `required Id: Guid` IS A DEMAND MADE OF EVERY CALLER, and the whole value of the word is that
    // the demand is checked. A creation satisfies it by naming the member in its object initializer;
    // a CONSTRUCTOR satisfies it by carrying `[SetsRequiredMembers]`, which is the promise "I set them
    // myself" — the same two ways out C# gives (CS9035).
    //
    // The constructor decision needs the analysed argument types, so it runs as soon as the argument
    // walk finishes and before the initializer's values are walked. A creation that is already
    // missing a member still says so at the `new`, before every value it did write is type-checked.
    func SelectConstructorAndReportRequiredMembers(state: ConstructionState, node: NewExpression) {
        if state.ConstructorSelectionDone {
            return
        }

        state.ConstructorSelectionDone = true
        SelectConstructor(state, node)
        ReportRefArgumentToInConstructorWarnings(state, node)
        ReportMissingRequiredMembersIfNeeded(state, node)
    }

    func ReportRefArgumentToInConstructorWarnings(state: ConstructionState, node: NewExpression) {
        signature := state.SelectedConstructorSignature
        if signature == null || signature.ParameterTypes == null {
            return
        }

        call := ConstructorCall(node)
        placement := AnalyzerSyntheticCallFacts.BindFunctionArguments(signature, ".ctor", call, 0)
        index := 0
        while index < node.ConstructorArguments.Count {
            parameterIndex := placement.ParameterIndexByArgument[index]
            if parameterIndex >= 0 && parameterIndex < signature.ParameterTypes.Count {
                parameterModifier := AnalyzerOverloadFacts.SyntheticParameterModifier(signature, parameterIndex)
                AnalyzerRefKindWarningReporter.ReportIfNeeded(diagnosticsValue, spansValue, parameterModifier, node.ConstructorArguments[index], index)
            }
            index += 1
        }
    }

    func ReportMissingRequiredMembersIfNeeded(state: ConstructionState, node: NewExpression) {
        if node.ArrayLengthExpression != null || state.UnionCaseName != null || state.SoaConstruction != null {
            return
        }

        constructedType := NonNullableType(state.ConstructedType)
        requiredNames := writeTargetsValue.RequiredMemberNames(constructedType)
        if requiredNames.Count == 0 {
            return
        }

        if SelectedConstructorSetsRequiredMembers(state) {
            return
        }

        missing := new List<string>()
        for requiredName in requiredNames {
            if !CreationInitializerNamesMember(node, requiredName) {
                missing.Add(requiredName)
            }
        }

        if missing.Count == 0 {
            return
        }

        typeDisplay := TypeText(constructedType)
        span := CreationTypeNameDiagnosticSpan(node)
        subject := "'" + missing[0] + "' is required by '" + typeDisplay + "', and this creation never sets it"
        if missing.Count > 1 {
            subject = JoinQuoted(missing) + " are required by '" + typeDisplay + "', and this creation never sets them"
        }

        diagnosticsValue.Report(ErrorCode.RequiredMemberNotSet, subject, span.Line, span.Column, "Name " + JoinQuoted(missing) + " in the object initializer — 'new " + typeDisplay + " { " + missing[0] + ": … }' — or mark the constructor '[SetsRequiredMembers]' if it sets them itself.", span.Length)
    }

    // THE SQUIGGLE GOES ON THE TYPE NAME THE CREATION WROTE, which is the thing the reader has to look
    // at to see what it demands. A target-typed `new` has no written name, so it keeps the `new`.
    func CreationTypeNameDiagnosticSpan(node: NewExpression): DiagnosticSpan {
        simpleReference := node.Type as SimpleTypeReference
        if simpleReference != null {
            return spansValue.GetTypeNameDiagnosticSpan(simpleReference.Name, simpleReference.Line, simpleReference.Column)
        }

        genericReference := node.Type as GenericTypeReference
        if genericReference != null {
            return spansValue.GetTypeNameDiagnosticSpan(genericReference.Name, genericReference.Line, genericReference.Column)
        }

        return spansValue.GetExpressionDiagnosticSpan(node)
    }

    static func CreationInitializerNamesMember(node: NewExpression, memberName: string): bool {
        if node.Initializer == null {
            return false
        }

        properties := node.Initializer.Properties
        for property in properties {
            if property.Name == memberName {
                return true
            }
        }

        return false
    }

    func SelectConstructor(state: ConstructionState, node: NewExpression) {
        if node.ArrayLengthExpression != null || state.UnionCaseName != null || state.SoaConstruction != null {
            return
        }

        if IsDelegateCreation(state.ConstructedType) {
            ValidateDelegateCreation(state, node)
            return
        }

        // An earlier expression diagnostic owns an unknown argument. Every overload remains
        // provisionally applicable to it, so asking the ordinary binder to choose would manufacture
        // NL414 from missing evidence. Keep the constructor unset: required-member checking then
        // cannot accept a SetsRequiredMembers promise from a constructor that was never selected.
        for argumentType in state.ConstructorArgumentTypes {
            if BuiltInTypes.IsUnknown(argumentType) {
                return
            }
        }

        constructedType := NonNullableType(state.ConstructedType)
        opened := declarationContextValue.ResolveDeclaredAlias(constructedType)
        generic := opened as GenericTypeInfo
        declarationOwner := constructedType
        sourceSubstitution: Dictionary<string, TypeInfo>? = null
        if generic != null && generic.GenericDefinition != null {
            opened = generic.GenericDefinition
            sourceSubstitution = declarationContextValue.CreateGenericSubstitution(opened, generic.TypeArguments)
        }

        openedTypeParameters: TypeParameter[] = new TypeParameter[](0)
        members: DeclaredMemberInfo[] = new DeclaredMemberInfo[](0)
        primaryConstructorParameters: ParameterDeclarationInfo[] = new ParameterDeclarationInfo[](0)
        _ = TryGetDeclaredTypeShape(opened, out openedTypeParameters, out members, out primaryConstructorParameters)
        sourceConstructors := ConstructorsFromMembers(members)
        if sourceConstructors.Count > 0 {
            signatures := new List<FunctionTypeInfo>()
            index := 0
            while index < sourceConstructors.Count {
                signatures.Add(functionTypeFactoryValue.CreateFromDeclaredMember(sourceConstructors[index], sourceSubstitution, declarationOwner))
                index = index + 1
            }

            if primaryConstructorParameters.Length > 0 {
                signatures.Add(CreatePrimaryConstructorSignature(primaryConstructorParameters, sourceSubstitution, declarationOwner))
            }

            call := ConstructorCall(node)
            selected := syntheticCallWalkValue.BindNSharpCall(signatures, call, state.ConstructorArgumentTypes, null)
            if selected == null {
                selected = syntheticCallWalkValue.BindNSharpCall(signatures, call, EraseOuterReferenceNullability(state.ConstructorArgumentTypes), null)
            }
            if selected != null {
                index = 0
                while index < sourceConstructors.Count {
                    if Object.ReferenceEquals(signatures[index], selected) {
                        state.SelectedSourceConstructor = sourceConstructors[index]
                        state.SelectedConstructorSignature = selected
                        return
                    }
                    index = index + 1
                }
                return
            }

            if !state.ReportedConstructorArity && !state.HasHeadError && node.ConstructorArguments.Count > 0 {
                ReportConstructorArgumentMismatch(node, constructedType)
            }
            return
        }

        normalized := writeTargetsValue.NormalizeReflectionOwner(opened) as ReflectionTypeInfo
        if normalized == null || AnalyzerWriteTargets.IsTypeBuilder(normalized.Type) {
            return
        }

        reflectedConstructors := AnalyzerReflectionMemberProbe.ConstructorsOrEmpty(normalized.Type)
        reflectedSignatures := new List<FunctionTypeInfo>()
        reflectedCandidates := new List<ConstructorInfo>()
        reflectedOverrides := ReflectionConstructorTypeOverrides(constructedType, normalized.Type)
        for constructorInfo in reflectedConstructors {
            signature := AnalyzerFunctionTypeFactory.CreateFromReflectionConstructor(constructorInfo, reflectedOverrides)
            if signature != null {
                reflectedCandidates.Add(constructorInfo)
                reflectedSignatures.Add(signature)
            }
        }

        reflectedCall := ConstructorCall(node)
        reflectedSelected := syntheticCallWalkValue.BindNSharpCall(reflectedSignatures, reflectedCall, state.ConstructorArgumentTypes, null)
        if reflectedSelected == null {
            reflectedSelected = syntheticCallWalkValue.BindNSharpCall(reflectedSignatures, reflectedCall, EraseOuterReferenceNullability(state.ConstructorArgumentTypes), null)
        }
        if reflectedSelected == null {
            if !state.ReportedConstructorArity && !state.HasHeadError && reflectedSignatures.Count > 0 && node.ConstructorArguments.Count > 0 {
                ReportConstructorArgumentMismatch(node, constructedType)
            }
            return
        }

        reflectedIndex := 0
        while reflectedIndex < reflectedSignatures.Count {
            if Object.ReferenceEquals(reflectedSignatures[reflectedIndex], reflectedSelected) {
                state.SelectedReflectedConstructor = reflectedCandidates[reflectedIndex]
                state.SelectedConstructorSignature = reflectedSelected
                return
            }
            reflectedIndex = reflectedIndex + 1
        }
    }

    func CreatePrimaryConstructorSignature(parameters: ParameterDeclarationInfo[], substitution: Dictionary<string, TypeInfo>?, declarationOwner: TypeInfo?): FunctionTypeInfo {
        names := new List<string>()
        types := new List<TypeInfo>()
        modifiers := new List<Ast.ParameterModifier>()
        for parameter in parameters {
            names.Add(parameter.Name)
            if declarationOwner == null {
                types.Add(typeSubstitutionValue.ResolveTypeWithSubstitution(parameter.Type, substitution))
            } else {
                types.Add(typeSubstitutionValue.ResolveTypeForSourceOwner(parameter.Type, declarationOwner, substitution))
            }
            modifiers.Add(Ast.ParameterModifier.None)
        }

        signature := new FunctionTypeInfo()
        signature.SyntheticName = ".ctor"
        signature.SourceName = ".ctor"
        signature.SourceParameterCount = parameters.Length
        signature.ParameterNames = names
        signature.ParameterTypes = types
        signature.ParameterModifiers = modifiers
        // Primary constructor parameters may carry defaults not recorded on ParameterDeclarationInfo;
        // allowing omitted defaults lets BindNSharpCall still validate every supplied argument's name and type.
        signature.RequiredParameterCount = 0
        signature.HasParamsParameter = false
        signature.ReturnType = BuiltInTypes.Void
        return signature
    }

    static func EraseOuterReferenceNullability(argumentTypes: List<TypeInfo>): List<TypeInfo> {
        erased := new List<TypeInfo>(argumentTypes.Count)
        for argumentType in argumentTypes {
            nullable := argumentType as NullableTypeInfo
            if nullable != null && AnalyzerConversionFacts.IsReferenceType(nullable.InnerType) {
                erased.Add(nullable.InnerType)
            } else {
                erased.Add(argumentType)
            }
        }
        return erased
    }

    func ReportConstructorArgumentMismatch(node: NewExpression, constructedType: TypeInfo) {
        span := CreationTypeNameDiagnosticSpan(node)
        diagnosticsValue.Report(ErrorCode.NoMatchingOverload, "No constructor of '" + TypeText(constructedType) + "' accepts " + ArgumentWord(node.ConstructorArguments.Count) + " with these types", span.Line, span.Column, "Check the constructor parameter types on '" + TypeText(constructedType) + "'.", span.Length)
    }

    func ValidateDelegateCreation(state: ConstructionState, node: NewExpression) {
        target := state.ConstructedType
        if state.ConstructorArgumentTypes.Count != 1 {
            span := CreationTypeNameDiagnosticSpan(node)
            diagnosticsValue.Report(ErrorCode.ConstructorError, "Creating a '" + TypeText(target) + "' delegate takes one argument", span.Line, span.Column, "Supply a lambda or method group that matches the delegate's signature.", span.Length)
            return
        }

        actual := state.ConstructorArgumentTypes[0]
        if BuiltInTypes.IsUnknown(actual) || assignabilityValue.IsAssignable(target, actual) {
            return
        }

        argument := node.ConstructorArguments[0].Value
        span := spansValue.GetExpressionDiagnosticSpan(argument)
        diagnosticsValue.Report(ErrorCode.TypeMismatch, "Cannot create a '" + TypeText(target) + "' delegate from '" + TypeText(actual) + "'", span.Line, span.Column, "Supply a lambda or method group that matches the delegate's signature.", span.Length)
    }

    static func ReflectionConstructorTypeOverrides(constructedType: TypeInfo, reflectedOwner: Type): Dictionary<Type, TypeInfo>? {
        constructedGeneric := constructedType as GenericTypeInfo
        if constructedGeneric == null || !reflectedOwner.IsGenericTypeDefinition {
            return null
        }

        openArguments := reflectedOwner.GetGenericArguments()
        if openArguments.Length != constructedGeneric.TypeArguments.Count {
            return null
        }

        overrides := new Dictionary<Type, TypeInfo>()
        index := 0
        while index < openArguments.Length {
            overrides[openArguments[index]] = constructedGeneric.TypeArguments[index]
            index = index + 1
        }
        return overrides
    }

    static func ConstructorCall(node: NewExpression): CallExpression {
        return new CallExpression(new IdentifierExpression(".ctor", node.Line, node.Column), node.ConstructorArguments, null, node.Line, node.Column)
    }

    static func SelectedConstructorSetsRequiredMembers(state: ConstructionState): bool {
        source := state.SelectedSourceConstructor
        if source != null {
            return source.HasSetsRequiredMembersAttribute
        }

        reflected := state.SelectedReflectedConstructor
        return reflected != null && AnalyzerWriteTargets.ConstructorCarriesSetsRequiredMembers(reflected.GetCustomAttributesData())
    }

    static func DeclaredMembers(typeInfo: TypeInfo): DeclaredMemberInfo[] {
        classType := typeInfo as ClassTypeInfo
        if classType != null {
            return classType.DeclaredMembers
        }
        structType := typeInfo as StructTypeInfo
        if structType != null {
            return structType.DeclaredMembers
        }
        recordType := typeInfo as RecordTypeInfo
        if recordType != null {
            return recordType.DeclaredMembers
        }
        return new DeclaredMemberInfo[](0)
    }

    static func ConstructorsFromMembers(members: DeclaredMemberInfo[]): List<DeclaredMemberInfo> {
        constructors := new List<DeclaredMemberInfo>()
        for member in members {
            if member.Kind == DeclaredMemberKind.Constructor {
                constructors.Add(member)
            }
        }
        return constructors
    }

    static func JoinQuoted(names: List<string>): string {
        rendered := ""
        index := 0
        while index < names.Count {
            if index > 0 {
                if index == names.Count - 1 {
                    rendered = rendered + " and "
                } else {
                    rendered = rendered + ", "
                }
            }

            rendered = rendered + "'" + names[index] + "'"
            index = index + 1
        }

        return rendered
    }

    // `new Point(1, 2)` OVER `class Point { constructor(x: int) }` REACHED THE EMITTER AND DIED THERE
    // as an NL103 columnar decline naming a `return expression`. NL806 has been in the catalog since
    // the codes were written and nothing reported it, so the plainest constructor mistake there is —
    // passing the wrong number of arguments — was answered by a sentence about the backend.
    //
    // THE QUESTION IS ARITY AND NOTHING ELSE. Argument TYPES are the assignability walk's business and
    // it already reports them; what was missing is the count, which decides whether there is a
    // constructor to check the types against at all.
    //
    // FIVE SHAPES ARE NOT ASKED, each because the answer would be a guess:
    //   * a sized array — `new Shape[](4)` calls no constructor;
    //   * a union case — `ResolveUnionCaseConstruction` owns its own arity;
    //   * a SoA table — `NL321` already owns its one capacity argument;
    //   * an EXTERNAL type, whose constructor set is the overload resolver's, not this walk's;
    //   * a class with a PRIMARY CONSTRUCTOR, because `ParameterDeclarationInfo` does not carry
    //     parameter DEFAULTS, so its legal arity is a range this walk cannot compute. Reporting from
    //     half the model would accuse correct programs; the shape is left silent deliberately.
    func ReportConstructorArityIfNeeded(state: ConstructionState, node: NewExpression) {
        if node.ArrayLengthExpression != null || state.UnionCaseName != null || state.SoaConstruction != null {
            return
        }

        opened := NonNullableType(state.ConstructedType)
        generic := opened as GenericTypeInfo
        if generic != null {
            definition := generic.GenericDefinition
            if definition == null {
                return
            }

            opened = definition
        }

        classType := opened as ClassTypeInfo
        if classType == null || classType.PrimaryConstructorParameters.Length > 0 {
            return
        }

        constructors := DeclaredConstructors(classType)
        argumentCount := node.ConstructorArguments.Count
        if AcceptsConstructorArity(constructors, argumentCount) {
            return
        }

        writtenName := classType.Name
        line := node.Line
        column := node.Column
        length := MaxSpanLength(writtenName)
        simpleReference := node.Type as SimpleTypeReference
        if simpleReference != null {
            line = simpleReference.Line
            column = simpleReference.Column
            length = MaxSpanLength(simpleReference.Name)
            writtenName = simpleReference.Name
        } else {
            genericReference := node.Type as GenericTypeReference
            if genericReference != null {
                line = genericReference.Line
                column = genericReference.Column
                length = MaxSpanLength(genericReference.Name)
                writtenName = genericReference.Name
            }
        }

        message := "'" + writtenName + "' has no constructor taking " + ArgumentWord(argumentCount)
        if constructors.Count == 0 {
            message = "'" + writtenName + "' declares no constructor, so it takes no arguments — " + ArgumentWord(argumentCount) + " passed"
        }

        state.ReportedConstructorArity = true
        diagnosticsValue.Report(ErrorCode.ConstructorError, message, line, column, ConstructorAritySuggestion(constructors, writtenName, argumentCount), length)
    }

    // THE DELEGATE THIS CONSTRUCTOR POSITION EXPECTS, when every constructor that could take this
    // call agrees on one — and null otherwise.
    //
    // A CONSTRUCTOR ARGUMENT IS AN ARGUMENT. `new Lazy<Type>(makeType)` is the same
    // method-group-to-delegate conversion `Register(makeType)` is, and `new Lazy<Type>(() => ...)`
    // is the same contextual lambda; both were reported as NL411 or left untyped only because this
    // walk handed every constructor argument an EMPTY expected type. The delegate the position wants
    // is read from the constructors themselves — external ones through CLR metadata, declared ones
    // through their written parameter types — so nothing about any particular type is written down.
    //
    // THE READ IS DELIBERATELY NARROW: only a position every arity-compatible constructor spells
    // with the SAME delegate type answers. Two constructors that disagree there is an overload
    // question this walk does not own, and a non-delegate position is left exactly as it was, so no
    // ordinary argument changes its meaning.
    func DelegateConstructorParameterType(state: ConstructionState, node: NewExpression, index: int): TypeInfo? {
        if node.ArrayLengthExpression != null || state.UnionCaseName != null || state.SoaConstruction != null {
            return null
        }

        argumentCount := node.ConstructorArguments.Count

        // A DELEGATE CREATION EXPRESSION CONVERTS ITS ONE ARGUMENT TO THE DELEGATE BEING CREATED
        // (ECMA-334 §12.8.17.6). `new Predicate<int>(x => x < 0)` and `new Func<int>(MakeInt)` have no
        // constructor to read a position from — a delegate's metadata constructor is the runtime's
        // `(object, IntPtr)` pair — so the constructed delegate type itself is the argument's target.
        if argumentCount == 1 && index == 0 && IsDelegateCreation(state.ConstructedType) {
            return state.ConstructedType
        }

        agreed: TypeInfo? = null
        found := false

        constructedClrType := clrTypeConversionValue.TryConvertTypeInfoToClrType(state.ConstructedType)
        if constructedClrType != null {
            reflectedConstructors := AnalyzerReflectionMemberProbe.ConstructorsOrEmpty(constructedClrType)
            for reflectedConstructor in reflectedConstructors {
                // A constructor whose signature mentions a type the reference set cannot resolve is
                // read as "no delegate here" rather than throwing out of the whole analysis.
                parameterTypes := AnalyzerReflectionMemberProbe.ParameterTypesOrNull(reflectedConstructor)
                if parameterTypes != null && parameterTypes.Length == argumentCount && index < parameterTypes.Length {
                    candidate := AnalyzerReflectionTypeConversion.ConvertReflectionType(parameterTypes[index])
                    if AnalyzerCallableReferenceFacts.IsInvocableMemberType(candidate) {
                        if !found {
                            agreed = candidate
                            found = true
                        } else if agreed == null || !TypeInfoIdentityFacts.AreEqual(agreed, candidate) {
                            return null
                        }
                    }
                }
            }

            return agreed
        }

        opened := NonNullableType(state.ConstructedType)
        generic := opened as GenericTypeInfo
        if generic != null {
            definition := generic.GenericDefinition
            if definition == null {
                return null
            }

            // AN EXTERNAL GENERIC CLOSED OVER A TYPE THIS COMPILATION IS WRITING. `Lazy<Query>` for a
            // source class `Query` converts to no CLR type at all while `Query` is still a builder, so
            // the reflected arm above answered nothing and `new Lazy<Query>(MakeQuery)` reported NL411
            // "must be called or passed to a delegate" — while `new Lazy<int>(MakeInt)` worked.
            //
            // `Lazy<T>` ITSELF is a complete reflected shape, and this instantiation supplies `T`. The
            // definition's constructors are read and their parameter positions rewritten in this
            // instantiation's vocabulary, which is the same substitution the assignability walk uses
            // for an external definition's base chain. Nothing consults a name, so a referenced
            // assembly's own generic answers exactly as `Lazy` does.
            externalDefinition := definition as ReflectionTypeInfo
            if externalDefinition != null {
                return ExternalGenericDelegateConstructorParameterType(externalDefinition.Type, generic, argumentCount, index)
            }

            opened = definition
        }

        classType := opened as ClassTypeInfo
        if classType == null {
            return null
        }

        // A DECLARED CONSTRUCTOR'S PARAMETER TYPE IS WRITTEN IN THE FILE THAT DECLARES THE CLASS, AND
        // IT IS READ THERE. `constructor.ParameterTypes[index]` is a `TypeReference` out of ANOTHER
        // file's syntax tree: its spelling is scoped by that file's namespace and imports, and its
        // line and column are positions in that file. Handing it to the CURRENT file's resolver got
        // both wrong at once — a bare `SymbolKind` written in `Models.nl` was looked up through the
        // imports of the file doing the `new`, so a namespace only the CONSUMER imported could claim
        // it, and the NL209 that followed was stamped at `Models.nl`'s line and column against the
        // consumer's path, pointing into the middle of an unrelated line that never spells the name.
        // `TryResolveTypeForOwner` is the owner-scoped read the rest of the declared-member family
        // already uses (`TryResolveDeclaredValueMember`, `TryResolvePrimaryParameter`): the declaring
        // file's scope, the owner's open type parameters, and no diagnostic of its own.
        declared := DeclaredConstructors(classType)
        substitution := DeclaredConstructorSubstitution(generic, classType)
        for constructor in declared {
            if constructor.ParameterCount == argumentCount && index < constructor.ParameterTypes.Length {
                candidate := BuiltInTypes.Unknown as TypeInfo
                if declarationContextValue.TryResolveTypeForOwner(constructor.ParameterTypes[index], classType, substitution, out candidate) {
                    if AnalyzerCallableReferenceFacts.IsInvocableMemberType(candidate) {
                        if !found {
                            agreed = candidate
                            found = true
                        } else if agreed == null || !TypeInfoIdentityFacts.AreEqual(agreed, candidate) {
                            return null
                        }
                    }
                }
            }
        }

        return agreed
    }

    static func IsDelegateCreation(constructedType: TypeInfo?): bool {
        if constructedType == null || AnalyzerCallableReferenceFacts.IsMethodGroupReferenceType(constructedType) {
            return false
        }

        return AnalyzerCallableReferenceFacts.IsInvocableMemberType(constructedType)
    }

    // THE INSTANTIATION'S VOCABULARY FOR A SOURCE GENERIC. `Box<T>`'s constructors are written in
    // `Box`'s own file, where a parameter reads `Action<T>`; the type arguments THIS `new` supplies
    // are what turn that into `Action<int>`. A non-generic construction has nothing to substitute and
    // answers null — the owner-scoped resolver then reads the declaration exactly as it is written.
    func DeclaredConstructorSubstitution(generic: GenericTypeInfo?, classType: ClassTypeInfo): Dictionary<string, TypeInfo>? {
        if generic == null {
            return null
        }

        return declarationContextValue.CreateGenericSubstitution(classType, generic.TypeArguments)
    }

    // The delegate position an EXTERNAL generic's constructors agree on, read through the definition
    // and substituted into this instantiation. The agreement rule is the reflected arm's, exactly:
    // one delegate position that every arity-compatible constructor spells the same way, or nothing.
    func ExternalGenericDelegateConstructorParameterType(definitionType: Type, generic: GenericTypeInfo, argumentCount: int, index: int): TypeInfo? {
        definition := definitionType
        if !definition.IsGenericTypeDefinition {
            if !definition.IsGenericType {
                return null
            }

            definition = definition.GetGenericTypeDefinition()
        }

        if definition.GetGenericArguments().Length != generic.TypeArguments.Count {
            return null
        }

        typeOverride := AnalyzerReflectionTypeOverride.ForGenericArguments(definition, generic)
        constructors := AnalyzerReflectionMemberProbe.ConstructorsOrEmpty(definition)
        agreed: TypeInfo? = null
        found := false
        for constructor in constructors {
            parameterTypes := AnalyzerReflectionMemberProbe.ParameterTypesOrNull(constructor)
            if parameterTypes != null && parameterTypes.Length == argumentCount && index < parameterTypes.Length {
                candidate := NullabilityMetadataReflection.ConvertReflectedType(parameterTypes[index], null, typeOverride)
                if AnalyzerCallableReferenceFacts.IsInvocableMemberType(candidate) {
                    if !found {
                        agreed = candidate
                        found = true
                    } else if agreed == null || !TypeInfoIdentityFacts.AreEqual(agreed, candidate) {
                        return null
                    }
                }
            }
        }

        return agreed
    }

    static func DeclaredConstructors(classType: ClassTypeInfo): List<DeclaredMemberInfo> {
        constructors := new List<DeclaredMemberInfo>()
        members := classType.DeclaredMembers
        for member in members {
            if member.Kind == DeclaredMemberKind.Constructor {
                constructors.Add(member)
            }
        }

        return constructors
    }

    // A CLASS THAT DECLARES NO CONSTRUCTOR HAS EXACTLY ONE, TAKING NOTHING — the implicit
    // parameterless one the CLR synthesises. Otherwise a call fits if it fits ANY declared
    // constructor: at least the required count, and at most the written count unless the last
    // parameter is `params`, which has no upper bound.
    static func AcceptsConstructorArity(constructors: List<DeclaredMemberInfo>, argumentCount: int): bool {
        if constructors.Count == 0 {
            return argumentCount == 0
        }

        for candidate in constructors {
            if argumentCount >= candidate.RequiredParameterCount {
                if candidate.HasParamsParameter || argumentCount <= candidate.ParameterCount {
                    return true
                }
            }
        }

        return false
    }

    // THE WAY OUT NAMES THE CONSTRUCTORS THAT EXIST, spelled the way the reader would write them, so
    // the fix is a comparison rather than a hunt through the declaration.
    static func ConstructorAritySuggestion(constructors: List<DeclaredMemberInfo>, writtenName: string, argumentCount: int): string {
        if constructors.Count == 0 {
            return "Write `new " + writtenName + "()`, or declare `constructor(...)` on '" + writtenName + "' if it is meant to take arguments."
        }

        signatures := ""
        index := 0
        while index < constructors.Count {
            if index > 0 {
                signatures = signatures + ", "
            }

            signatures = signatures + "`" + ConstructorSignatureText(constructors[index]) + "`"
            index = index + 1
        }

        if constructors.Count == 1 {
            return "'" + writtenName + "' declares one constructor: " + signatures + ". Match it, or add a constructor taking " + ArgumentWord(argumentCount) + "."
        }

        return "'" + writtenName + "' declares " + constructors.Count.ToString() + " constructors: " + signatures + ". Match one of them, or add a constructor taking " + ArgumentWord(argumentCount) + "."
    }

    static func ConstructorSignatureText(constructor: DeclaredMemberInfo): string {
        text := "constructor("
        names := constructor.ParameterNames
        types := constructor.ParameterTypes
        index := 0
        while index < names.Length {
            if index > 0 {
                text = text + ", "
            }

            text = text + names[index]
            if index < types.Length {
                text = text + ": " + TypeReferenceFacts.GetDisplayName(types[index])
            }

            index = index + 1
        }

        return text + ")"
    }

    // "1 argument" / "2 arguments" — the singular is not a truncated plural.
    static func ArgumentWord(count: int): string {
        if count == 1 {
            return "1 argument"
        }

        return count.ToString() + " arguments"
    }

    // A LOCALLY-DECLARED GENERIC TYPE CONSTRUCTED WITHOUT TYPE ARGUMENTS used to emit an open-type
    // token and throw `BadImageFormatException` at run time. N# does not infer a class's type
    // arguments from its constructor arguments — they are written or they are missing.
    func ReportBareGenericConstructionIfNeeded(state: ConstructionState, node: NewExpression) {
        bareTypeReference := node.Type as SimpleTypeReference
        if bareTypeReference == null || bareTypeReference.Name.Contains('.') {
            return
        }

        requiredCount := AnalyzerTypeReferenceFacts.GenericHeadArity(state.ConstructedType)
        if requiredCount <= 0 {
            return
        }

        diagnosticsValue.Report(ErrorCode.InvalidTypeArgument, "Generic type '" + bareTypeReference.Name + "' requires " + requiredCount.ToString() + " type argument(s)", bareTypeReference.Line, bareTypeReference.Column, "Specify them explicitly: 'new " + bareTypeReference.Name + "<...>(...)'", bareTypeReference.Name.Length)
    }

    // `new Box<string>()` UNDER `class Box<T> where T : struct` WAS ACCEPTED IN SILENCE. NL208 was
    // reported at call sites and nowhere else, so a type argument that violated its own declaration's
    // `where` clause reached the emitter unchallenged. The predicates and the sentence are shared with
    // the call-site reporter (`AnalyzerGenericConstraintChecks`); only the suggestion differs, because
    // nothing is being passed here.
    func ReportConstructionConstraintViolationsIfNeeded(state: ConstructionState, node: NewExpression) {
        generic := NonNullableType(state.ConstructedType) as GenericTypeInfo
        if generic == null {
            return
        }

        definition := generic.GenericDefinition
        if definition == null {
            return
        }

        constraints := AnalyzerGenericConstraintChecks.ConstraintsOf(definition)
        if constraints.Length == 0 {
            return
        }

        substitution := declarationContextValue.CreateGenericSubstitution(definition, generic.TypeArguments)
        // Anchored on the written type reference, the way the bare-generic report above is, so the
        // marker sits under `Box<string>` rather than under the whole `new` expression.
        line := node.Line
        column := node.Column
        genericReference := node.Type as GenericTypeReference
        if genericReference != null {
            line = genericReference.Line
            column = genericReference.Column
        }

        AnalyzerGenericConstraintChecks.ReportTypeArgumentViolations(constraints, substitution, generic.Name, typeResolverValue, assignabilityValue, diagnosticsValue, line, column, MaxSpanLength(generic.Name))
    }

    // `new Shape()` ON AN `abstract class Shape` WAS ACCEPTED IN SILENCE. NL803 has been in the
    // catalog since the codes were first written and nothing ever reported it: a project could
    // construct a type that, by its own declaration, has no direct instances, and `nlc check`
    // answered `ok: true`. The CLR refuses the `newobj` at run time, so what the reader got instead
    // of a diagnostic was either a `MemberAccessException` or — for the shapes the columnar backend
    // declines — an NL103 naming the backend rather than the mistake.
    //
    // THE RULE IS ABOUT INSTANCES, NOT ABOUT CLASSES. Three declared shapes have no direct instance
    // and each one is named as what it is, because "abstract" is a word the reader did not write for
    // two of them: an `abstract class`, an `interface`, and a static class (`abstract sealed` in
    // metadata, which is how the BCL spells `Console` and `Math`).
    //
    // AN ARRAY IS NOT AN INSTANCE OF ITS ELEMENT TYPE. `new Shape[](4)` creates four empty slots and
    // is perfectly legal over an abstract element type, so a written array length ends the question
    // before it is asked.
    func ReportAbstractInstantiationIfNeeded(state: ConstructionState, node: NewExpression) {
        if node.ArrayLengthExpression != null {
            return
        }

        constructed := NonNullableType(state.ConstructedType)
        kind := UninstantiableKind(constructed)
        if kind.Length == 0 {
            return
        }

        line := node.Line
        column := node.Column
        length := 3
        writtenName := TypeText(constructed)
        simpleReference := node.Type as SimpleTypeReference
        if simpleReference != null {
            line = simpleReference.Line
            column = simpleReference.Column
            length = MaxSpanLength(simpleReference.Name)
            writtenName = simpleReference.Name
        } else {
            genericReference := node.Type as GenericTypeReference
            if genericReference != null {
                line = genericReference.Line
                column = genericReference.Column
                length = MaxSpanLength(genericReference.Name)
                writtenName = genericReference.Name
            }
        }

        diagnosticsValue.Report(ErrorCode.AbstractInstantiation, "Cannot create an instance of " + kind + " '" + writtenName + "'", line, column, UninstantiableSuggestion(kind, writtenName), length)
    }

    // `new T()` OVER A TYPE PARAMETER. Only a `new()` or `struct` constraint promises `T` a public
    // parameterless constructor, so any other `T` cannot be constructed (C# CS0304); and that promise
    // covers exactly the parameterless constructor, so no arguments may be written (C# CS0417).
    func ReportTypeParameterConstructionIfNeeded(state: ConstructionState, node: NewExpression) {
        if node.ArrayLengthExpression != null {
            return
        }

        simpleReference := node.Type as SimpleTypeReference
        typeParameter := state.ConstructedType as SimpleTypeInfo
        if simpleReference == null || typeParameter == null || typeParameter.Name != simpleReference.Name || !scopesValue.IsTypeParameterInScope(simpleReference.Name) {
            return
        }

        name := simpleReference.Name
        if !scopesValue.IsConstructibleTypeParameter(name) {
            diagnosticsValue.Report(ErrorCode.AbstractInstantiation, "Cannot create an instance of type parameter '" + name + "' because it does not have the `new()` constraint", simpleReference.Line, simpleReference.Column, "Add `where " + name + " : new()` to the declaration that introduces '" + name + "'", MaxSpanLength(name))
            return
        }

        if node.ConstructorArguments != null && node.ConstructorArguments.Count > 0 {
            diagnosticsValue.Report(ErrorCode.AbstractInstantiation, "Cannot pass arguments when creating an instance of type parameter '" + name + "': the `new()` constraint promises only a parameterless constructor", simpleReference.Line, simpleReference.Column, "Write `new " + name + "()` and set the value afterwards, or take a factory such as `Func<" + name + ">`", MaxSpanLength(name))
        }
    }

    // WHICH UNINSTANTIABLE SHAPE THIS IS, or "" for every type that may have a direct instance.
    // A closed generic is opened first, because `Box<int>` is instantiable exactly when `Box<T>` is.
    static func UninstantiableKind(candidate: TypeInfo): string {
        opened := candidate
        generic := candidate as GenericTypeInfo
        if generic != null {
            definition := generic.GenericDefinition
            if definition == null {
                return ""
            }

            opened = definition
        }

        classType := opened as ClassTypeInfo
        if classType != null {
            if classType.IsAbstract {
                return "abstract class"
            }

            return ""
        }

        if (opened as InterfaceTypeInfo) != null {
            return "interface"
        }

        reflectionType := opened as ReflectionTypeInfo
        if reflectionType == null {
            return ""
        }

        clrType := reflectionType.Type
        if clrType.IsInterface {
            return "interface"
        }

        if !clrType.IsAbstract {
            return ""
        }

        if clrType.IsSealed {
            return "static class"
        }

        return "abstract class"
    }

    // THE WAY OUT, AND IT MUST COMPILE. Each arm names a spelling the reader can paste: a concrete
    // subclass for an abstract class, a concrete implementer for an interface, and — for a static
    // class, which can never have one — the member call the writer almost certainly meant.
    static func UninstantiableSuggestion(kind: string, writtenName: string): string {
        if kind == "interface" {
            return "Construct a class that implements it — `class My" + writtenName + " : " + writtenName + " { ... }` — and write `new My" + writtenName + "()` here."
        }

        if kind == "static class" {
            return "`" + writtenName + "` is a static class and has no instances. Call its members directly, as `" + writtenName + ".Member(...)`."
        }

        return "Construct a concrete subclass — `class Concrete" + writtenName + " : " + writtenName + " { ... }` — and write `new Concrete" + writtenName + "()` here, or remove `abstract` from `" + writtenName + "` if it is meant to be constructed directly."
    }

    static func MaxSpanLength(name: string): int {
        if name.Length < 1 {
            return 1
        }

        return name.Length
    }

    // A QUALIFIED NAME MAY BE A UNION CASE (`new Result.Success<int> { ... }`), and the union it names
    // may live in another file with no import — project auto-discovery resolves it exactly as a bare
    // type reference would. Constructing a case the union does not declare used to surface as an
    // internal emit failure; it is reported here the way the pattern path reports it.
    func ResolveUnionCaseConstruction(state: ConstructionState, node: NewExpression) {
        qualifiedCaseName: string? = null
        caseTypeArguments: List<TypeReference>? = null
        simpleCaseRef := node.Type as SimpleTypeReference
        if simpleCaseRef != null && simpleCaseRef.Name.Contains('.') {
            qualifiedCaseName = simpleCaseRef.Name
        } else {
            genericCaseRef := node.Type as GenericTypeReference
            if genericCaseRef != null && genericCaseRef.Name.Contains('.') {
                qualifiedCaseName = genericCaseRef.Name
                caseTypeArguments = genericCaseRef.TypeArguments
            }
        }

        if qualifiedCaseName == null {
            return
        }

        parts := qualifiedCaseName.Split('.')
        if parts.Length != 2 {
            return
        }

        unionBase: UnionTypeInfo? = scopesValue.LookupType(parts[0]) as UnionTypeInfo
        if unionBase == null {
            unionBase = LookupProjectUnion(node, parts[0])
        }

        // The expected generic instantiation itself carries its declaration. Calls analysed from a
        // separate test/source unit can have that closed signature in hand even when this unit's
        // local scope has no direct union entry; use the carried declaration as the semantic lookup
        // source rather than losing the target and later reporting the open case as a mismatch.
        if unionBase == null {
            expectedGeneric := ambientValue.CurrentExpectedType as GenericTypeInfo
            if expectedGeneric != null && expectedGeneric.Name == parts[0] {
                unionBase = expectedGeneric.GenericDefinition as UnionTypeInfo
            }
        }

        if unionBase == null {
            return
        }

        if AnalyzerExhaustivenessSelector.FindUnionCaseForPattern(unionBase, qualifiedCaseName) != null {
            state.ConstructedType = ResolveUnionCaseConstructionType(node, unionBase, parts[0], qualifiedCaseName, caseTypeArguments)
            state.UnionCaseName = qualifiedCaseName
            return
        }

        ReportUndeclaredUnionCase(node, unionBase, parts[0], parts[1], qualifiedCaseName)
        state.ConstructedType = unionBase
    }

    // The union may be declared in a file this one never imported. An INACCESSIBLE one is reported
    // once and marked, so the type resolver does not accuse the same name a second time.
    func LookupProjectUnion(node: NewExpression, unionName: string): UnionTypeInfo? {
        candidate: TypeInfo = BuiltInTypes.Unknown
        declaration: SymbolDeclaration? = null
        inaccessibleFile: string? = null
        if projectDiscoveryValue.ResolveVisibleProjectType(unionName, memberAccessValue.UnitNamespace(), node.Line > 0, out candidate, out declaration, out inaccessibleFile) {
            return candidate as UnionTypeInfo
        }

        if inaccessibleFile != null {
            diagnosticsValue.ReportInaccessibleMember(unionName, inaccessibleFile, node.Line, node.Column)
            typeResolverValue.MarkUnresolvedTypeReported(unionName, node.Line, node.Column)
        }

        return null
    }

    // THE WRITTEN TYPE REFERENCE'S SPAN. A target-typed `new` has no type reference at all, so the
    // fallback underlines the `new` keyword — the only thing the developer wrote.
    func TypeReferenceSpan(node: NewExpression): SourceSpan {
        typeReference := node.Type
        if typeReference == null {
            return SourceSpan.FromStartAndLength(node.Line, node.Column, 3)
        }

        return TypeReferenceFacts.GetStartSpan(typeReference)
    }

    // NL303 in this arm's own voice: the receiver is a UNION and the missing name is a CASE, so the
    // did-you-mean list is drawn from the union's cases and the suggestion is written qualified.
    func ReportUndeclaredUnionCase(node: NewExpression, unionBase: UnionTypeInfo, unionName: string, caseName: string, qualifiedCaseName: string) {
        caseNames := new List<string>()
        for unionCase in unionBase.Declaration.Cases {
            caseNames.Add(unionCase.Name)
        }

        suggestion: string? = null
        if caseNames.Count > 0 {
            // The suggester is a LOCAL and the call is a second statement: a call chained straight
            // off a `new` expression is not a shape the columnar front end parses.
            caseSuggester := new SmartSuggester(caseNames)
            similarCases := caseSuggester.SuggestSimilarNames(caseName, 3)
            if similarCases.Count > 0 {
                suggestion = "Did you mean '" + unionName + "." + similarCases[0] + "'?"
            }
        }

        caseSpan := TypeReferenceSpan(node)
        diagnosticsValue.Report(ErrorCode.UndefinedMember, "'" + caseName + "' is not a case of union '" + unionName + "' — check the union definition for available cases", caseSpan.StartLine, caseSpan.StartColumn, suggestion, qualifiedCaseName.Length)
    }

    // THE STATIC TYPE OF A UNION CASE CONSTRUCTION. For a non-generic union that is the union itself;
    // for a generic one the arguments come after the CASE name (`new Result.Success<int> { ... }`) or
    // are adopted from a closed expected type (`return new Option.None` inside `Option<User>`), and
    // the answer is the closed instantiation so it lines up with the annotation.
    func ResolveUnionCaseConstructionType(node: NewExpression, unionType: UnionTypeInfo, unionName: string, qualifiedCaseName: string, typeArguments: List<TypeReference>?): TypeInfo {
        typeParameters := unionType.Declaration.TypeParameters
        arity := 0
        if typeParameters != null {
            arity = typeParameters.Count
        }

        typeRefSpan := TypeReferenceSpan(node)
        if typeArguments != null && typeArguments.Count > 0 {
            resolvedArguments := new List<TypeInfo>()
            for typeArgument in typeArguments {
                resolvedArguments.Add(typeResolverValue.ResolveType(typeArgument))
            }

            if resolvedArguments.Count != arity {
                message := "Generic union '" + unionName + "' takes " + arity.ToString() + " type argument(s), but " + resolvedArguments.Count.ToString() + " were provided"
                suggestion := "Write '" + TypeArityNames.WrittenForm(unionName, arity) + "'"
                if arity == 0 {
                    message = "Union '" + unionName + "' is not generic, but " + resolvedArguments.Count.ToString() + " type argument(s) were provided"
                    suggestion = "Remove the type arguments: 'new " + qualifiedCaseName + " { ... }'"
                }

                diagnosticsValue.Report(ErrorCode.InvalidTypeArgument, message, typeRefSpan.StartLine, typeRefSpan.StartColumn, suggestion, qualifiedCaseName.Length)
                return unionType
            }

            return new GenericTypeInfo(unionName, resolvedArguments, unionType)
        }

        if arity == 0 {
            return unionType
        }

        expected := ambientValue.CurrentExpectedType as GenericTypeInfo
        if expected != null && expected.Name == unionName && expected.TypeArguments.Count == arity {
            return expected
        }

        diagnosticsValue.Report(ErrorCode.InvalidTypeArgument, "Generic union '" + unionName + "' requires " + arity.ToString() + " type argument(s)", typeRefSpan.StartLine, typeRefSpan.StartColumn, "Specify them after the case name: 'new " + qualifiedCaseName + "<...> { ... }'", qualifiedCaseName.Length)
        return unionType
    }

    // AN ANONYMOUS OBJECT IS A TYPELESS `new` WITH NO ARGUMENT LIST WHOSE ENTRIES ARE ALL NAMED —
    // `new { Name: value }`. `new() { Name: value }` writes the parentheses and is target-typed.
    static func IsAnonymousObjectCreation(node: NewExpression): bool {
        if node.Type != null || node.HasArgumentList || node.ConstructorArguments.Count != 0 || node.Initializer == null {
            return false
        }

        for property in node.Initializer.Properties {
            if property.Name == null || property.IndexExpression != null {
                return false
            }
        }

        return true
    }

    // NL203. The shape is echoed back with the parentheses the developer actually wrote.
    func ReportCannotInferTargetTypedNew(node: NewExpression) {
        shape := "new(...)"
        if node.ConstructorArguments.Count == 0 {
            shape = "new()"
        }

        diagnosticsValue.Report(ErrorCode.CannotInferType, "I can't figure out what type '" + shape + "' should create here — add a type annotation or write the type after 'new'", node.Line, node.Column, "For example, use `value: Person = new()` when the target type is clear, or `new Person()` when it is not.", 3)
    }

    // ------------------------------------------------------------------------------------------
    // THE `new` OPERANDS: CONSTRUCTOR ARGUMENTS, SIZED-ARRAY LENGTH, INITIALIZER ENTRIES.
    // ------------------------------------------------------------------------------------------

    // A SoA table's SINGLE argument is its capacity and is walked expecting an `int`; every other
    // constructor argument is walked with the slot exactly as it was found.
    func NextConstructorArgumentStep(state: ConstructionState, node: NewExpression): ConstructionRequest? {
        if state.ArgIndex >= node.ConstructorArguments.Count {
            return null
        }

        argument := node.ConstructorArguments[state.ArgIndex]
        expectedArgumentType: TypeInfo? = null
        if state.SoaConstruction != null && node.ConstructorArguments.Count == 1 && state.ArgIndex == 0 {
            expectedArgumentType = BuiltInTypes.Int
        }

        if expectedArgumentType == null {
            expectedArgumentType = UnionCasePositionalArgumentType(state, node, state.ArgIndex)
        }

        if expectedArgumentType == null {
            expectedArgumentType = DelegateConstructorParameterType(state, node, state.ArgIndex)
        }

        if expectedArgumentType == null {
            expectedArgumentType = DeclaredConstructorParameterType(state, node, state.ArgIndex)
        }

        state.Phase = 1
        state.SavedExpectedType = ambientValue.EnterExpectedTypeIfProvided(expectedArgumentType)
        return new ConstructionRequest(1, argument.Value, null)
    }

    // Positional union construction follows the case's declared payload order. Reading that member
    // type under the closed union substitution gives nested generic cases the same expected type as
    // their named object-initializer counterparts.
    func UnionCasePositionalArgumentType(state: ConstructionState, node: NewExpression, index: int): TypeInfo? {
        unionCaseName := state.UnionCaseName
        if unionCaseName == null || node.ConstructorArguments.Count == 0 {
            return null
        }

        unionSubstitution: Dictionary<string, TypeInfo>? = null
        unionType := matchExhaustivenessValue.ResolveDeclaredUnionType(state.ConstructedType, out unionSubstitution)
        if unionType == null {
            return null
        }

        unionCase := AnalyzerExhaustivenessSelector.FindUnionCaseForPattern(unionType, unionCaseName)
        if unionCase == null || unionCase.Properties == null || index >= unionCase.Properties.Count {
            return null
        }

        property := unionCase.Properties[index]
        return typeSubstitutionValue.ResolveTypeForSourceOwner(property.Type, unionType, unionSubstitution)
    }

    // A constructor's declared parameter is an expected type for its argument, just like a function
    // parameter is. Keep this lookup conservative around overloads: only use a position when every
    // source constructor that accepts this arity agrees on the same closed parameter type. That lets
    // target-typed generic union cases resolve before constructor overload validation without
    // guessing between different constructor signatures.
    func DeclaredConstructorParameterType(state: ConstructionState, node: NewExpression, index: int): TypeInfo? {
        if node.ArrayLengthExpression != null || state.UnionCaseName != null || state.SoaConstruction != null {
            return null
        }

        constructedType := NonNullableType(state.ConstructedType)
        opened := declarationContextValue.ResolveDeclaredAlias(constructedType)
        generic := opened as GenericTypeInfo
        declarationOwner := constructedType
        sourceSubstitution: Dictionary<string, TypeInfo>? = null
        if generic != null {
            if generic.GenericDefinition == null {
                return null
            }

            opened = generic.GenericDefinition
            sourceSubstitution = declarationContextValue.CreateGenericSubstitution(opened, generic.TypeArguments)
        }

        argument := node.ConstructorArguments[index]
        argumentName := argument.Name
        isArrayLiteral := argument.Value is ArrayLiteralExpression

        constructors := ConstructorsFromMembers(DeclaredMembers(opened))
        if constructors.Count == 0 {
            normalized := writeTargetsValue.NormalizeReflectionOwner(opened) as ReflectionTypeInfo
            if normalized == null || AnalyzerWriteTargets.IsTypeBuilder(normalized.Type) {
                return null
            }

            reflectedOverrides := ReflectionConstructorTypeOverrides(constructedType, normalized.Type)
            reflectedConstructors := AnalyzerReflectionMemberProbe.ConstructorsOrEmpty(normalized.Type)
            reflectedAgreed: TypeInfo? = null
            reflectedFound := false
            argumentCount := node.ConstructorArguments.Count
            for reflectedConstructor in reflectedConstructors {
                signature := AnalyzerFunctionTypeFactory.CreateFromReflectionConstructor(reflectedConstructor, reflectedOverrides)
                if signature == null || signature.ParameterTypes == null || argumentCount < signature.RequiredParameterCount || (!signature.HasParamsParameter && argumentCount > signature.ParameterTypes.Count) {
                    continue
                }

                parameterIndex := index
                if argumentName != null {
                    parameterIndex = FindConstructorParameterIndex(signature.ParameterNames, argumentName)
                    if parameterIndex < 0 {
                        continue
                    }
                }
                if parameterIndex >= signature.ParameterTypes.Count {
                    continue
                }

                parameterType := signature.ParameterTypes[parameterIndex]
                if BuiltInTypes.IsUnknown(parameterType) {
                    continue
                }
                if isArrayLiteral && !IsArrayLiteralExpectedTarget(parameterType) {
                    continue
                }
                if !reflectedFound {
                    reflectedAgreed = parameterType
                    reflectedFound = true
                } else if reflectedAgreed == null || !TypeInfoIdentityFacts.AreEqual(reflectedAgreed, parameterType) {
                    return null
                }
            }
            return reflectedAgreed
        }

        argumentCount := node.ConstructorArguments.Count
        agreed: TypeInfo? = null
        found := false
        for constructor in constructors {
            if argumentCount < constructor.RequiredParameterCount || (!constructor.HasParamsParameter && argumentCount > constructor.ParameterCount) {
                continue
            }

            parameterIndex := index
            if argumentName != null {
                parameterIndex = FindDeclaredParameterIndex(constructor.ParameterNames, argumentName)
                if parameterIndex < 0 {
                    continue
                }
            }
            if parameterIndex >= constructor.ParameterCount {
                continue
            }

            signature := functionTypeFactoryValue.CreateFromDeclaredMember(constructor, sourceSubstitution, declarationOwner)
            signatureParameterTypes := signature.ParameterTypes
            if signatureParameterTypes == null || parameterIndex >= signatureParameterTypes.Count {
                continue
            }

            parameterType := signatureParameterTypes[parameterIndex]
            if BuiltInTypes.IsUnknown(parameterType) {
                continue
            }
            if isArrayLiteral && !IsArrayLiteralExpectedTarget(parameterType) {
                continue
            }

            if !found {
                agreed = parameterType
                found = true
            } else if agreed == null || !TypeInfoIdentityFacts.AreEqual(agreed, parameterType) {
                return null
            }
        }

        return agreed
    }

    static func FindConstructorParameterIndex(parameterNames: List<string>?, argumentName: string): int {
        if parameterNames == null {
            return -1
        }
        i := 0
        while i < parameterNames.Count {
            if parameterNames[i] == argumentName {
                return i
            }
            i = i + 1
        }
        return -1
    }

    static func FindDeclaredParameterIndex(parameterNames: string[], argumentName: string): int {
        i := 0
        while i < parameterNames.Length {
            if parameterNames[i] == argumentName {
                return i
            }
            i = i + 1
        }
        return -1
    }

    static func IsArrayLiteralExpectedTarget(parameterType: TypeInfo): bool {
        unwrapped := parameterType
        nullable := unwrapped as NullableTypeInfo
        if nullable != null {
            unwrapped = nullable.InnerType
        }
        if unwrapped is ArrayTypeInfo {
            return true
        }
        genericTarget := unwrapped as GenericTypeInfo
        if genericTarget != null {
            return genericTarget.Name == "Span" || genericTarget.Name == "ReadOnlySpan" || genericTarget.Name == "IEnumerable" || genericTarget.Name == "IReadOnlyList" || genericTarget.Name == "IReadOnlyCollection" || genericTarget.Name == "IList" || genericTarget.Name == "ICollection" || genericTarget.Name == "List"
        }
        return false
    }

    func ConstructorArgumentAnswered(state: ConstructionState, argumentType: TypeInfo) {
        ambientValue.ExitExpectedType(state.SavedExpectedType)
        state.SavedExpectedType = null

        node := state.New
        if node == null {
            state.Phase = 99
            return
        }

        argument := node.ConstructorArguments[state.ArgIndex]
        recordedType := argumentType
        if argument.Modifier == ArgumentModifier.Ref || argument.Modifier == ArgumentModifier.Out {
            referenced := recordedType
            alreadyByRef := recordedType as ByRefTypeInfo
            if alreadyByRef != null {
                referenced = alreadyByRef.InnerType
            }
            recordedType = new ByRefTypeInfo(referenced, argument.Modifier == ArgumentModifier.Out)
        }
        state.ConstructorArgumentTypes.Add(recordedType)
        state.ArgIndex = state.ArgIndex + 1
        state.Phase = 0
        soaEscapeValue.ReportSoaRowEscapeIfNeeded(argument.Value, argumentType, "passed as a constructor argument")
        soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(argument.Value, "passed as a constructor argument")
    }

    // A SIZED ARRAY (`new int[n]`) TAKES NO CONSTRUCTOR ARGUMENTS, and its length is an `int`. A SoA
    // escape on the length is a MORE useful diagnostic than the generic mismatch, so it suppresses it
    // — and the two escape questions short-circuit exactly as the C#'s `||` did.
    func NextArrayLengthStep(state: ConstructionState, node: NewExpression): ConstructionRequest? {
        ReportArrayInitializerIfNeeded(node)
        if node.ArrayLengthExpression == null {
            return null
        }

        if node.ConstructorArguments.Count != 0 {
            // THE SUGGESTED SPELLINGS ARE THE ONES THE COMPILER ACCEPTS. This used to offer
            // `new T[] { ... }`, which parses and then stops the build at NL103
            // `parse.function` — the columnar front end declines the whole enclosing function for it.
            // A suggestion the compiler refuses is worse than none: it costs the reader the edit and
            // then blames them for taking it. `[1, 2, 3]` is the array literal N# actually has.
            diagnosticsValue.Report(ErrorCode.InvalidSizedArrayConstructorArguments, "Sized array allocation cannot also pass constructor arguments", node.Line, node.Column, "Use 'new T[n]' for a zero-initialized array, or write the elements as a list — 'values := [1, 2, 3]'.", 3)
        }

        state.Phase = 2
        return new ConstructionRequest(1, node.ArrayLengthExpression, null)
    }

    // `new byte[] { 1, 2 }` AND `new byte[2] { 1, 2 }` — C#'s array initializer. N# has no such form: an
    // array's elements are written as the list literal `[1, 2]`, and `new T[n]` allocates `n` zeroed
    // ones. The parser accepts the braces as a collection initializer, and the backend then declines
    // the WHOLE enclosing function without saying which construct it refused, so the refusal is
    // made here, on the `{` that opens the initializer. A `new` of any other type keeps its braces.
    func ReportArrayInitializerIfNeeded(node: NewExpression) {
        initializer := node.Initializer
        if initializer == null {
            return
        }

        arrayType := node.Type as ArrayTypeReference
        isArrayCreation := node.ArrayLengthExpression != null || arrayType != null
        if !isArrayCreation {
            return
        }

        diagnosticsValue.Report(ErrorCode.InvalidSizedArrayConstructorArguments, "N# has no array initializer syntax; write the elements as a list, '[1, 2]'", initializer.Line, initializer.Column, "'new T[] { ... }' is C# syntax. Write the elements as a list — 'values := [1, 2]' — or use 'new T[n]' for a zero-initialized array of length n.", 1)
    }

    func ArrayLengthAnswered(state: ConstructionState, lengthType: TypeInfo) {
        node := state.New
        if node == null || node.ArrayLengthExpression == null {
            state.Phase = 99
            return
        }

        lengthExpression := node.ArrayLengthExpression
        state.Phase = 0
        if soaEscapeValue.ReportSoaRowEscapeIfNeeded(lengthExpression, lengthType, "used as an array length") {
            return
        }

        if soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(lengthExpression, "used as an array length") {
            return
        }

        if BuiltInTypes.IsNot(lengthType, BuiltInTypes.Int) {
            diagnosticsValue.Report(ErrorCode.TypeMismatch, "Array length must be an int, not '" + TypeText(lengthType) + "'", lengthExpression.Line, lengthExpression.Column, null, 0)
        }
    }

    // THE INITIALIZER CURSOR. An indexer entry's index is walked first and separately, then the
    // entry's value goes through the object-initializer rule.
    func NextInitializerStep(state: ConstructionState, node: NewExpression): ConstructionRequest? {
        if node.Initializer == null {
            state.Phase = 99
            return null
        }

        properties := node.Initializer.Properties
        if state.PropIndex >= properties.Count {
            if state.IsAnonymousObject {
                state.ResultType = new AnonymousObjectTypeInfo(state.AnonymousProperties, diagnosticsValue.CurrentFilePath, node.Line, node.Column)
            }

            state.Phase = 99
            return null
        }

        property := properties[state.PropIndex]
        if !state.PropertyStarted {
            state.PropertyStarted = true
            if property.IndexExpression != null {
                state.Phase = 3
                return new ConstructionRequest(1, property.IndexExpression, null)
            }
        }

        return BeginInitializerValueStep(state, property)
    }

    func InitializerIndexAnswered(state: ConstructionState, indexType: TypeInfo) {
        node := state.New
        if node == null || node.Initializer == null {
            state.Phase = 99
            return
        }

        state.Phase = 0
        property := node.Initializer.Properties[state.PropIndex]
        indexExpression := property.IndexExpression
        if indexExpression == null {
            return
        }

        soaEscapeValue.ReportSoaRowEscapeIfNeeded(indexExpression, indexType, "used as an initializer index")
        soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(indexExpression, "used as an initializer index")
    }

    // ONE OBJECT-INITIALIZER ENTRY, UP TO THE POINT ITS VALUE MUST BE WALKED. Everything decided here
    // — whether the entry is a named member write at all, whether the member exists, what its
    // declared type is, and therefore whether the NL202 gate applies — is decided BEFORE the value is
    // handed out, because the walk suspends across it.
    func BeginInitializerValueStep(state: ConstructionState, property: PropertyInitializer): ConstructionRequest? {
        state.Phase = 4
        state.PendingMemberType = null
        state.PendingElementType = null
        state.PendingTargetKind = "array"

        // AN ANONYMOUS PROPERTY'S VALUE HAS NO TARGET. Its type is whatever the value produces, so the
        // slot the whole `new` was written into must not leak into it: `x: Person = new { P: new() }`
        // gives the inner `new()` nothing to adopt.
        if state.IsAnonymousObject {
            state.SavedExpectedType = ambientValue.EnterExpectedType(null)
            return new ConstructionRequest(1, property.Value, null)
        }

        constructedType := state.ConstructedType
        if property.Name == null || property.IndexExpression != null {
            ReportUnsupportedSoaTableInitializerShapeIfNeeded(constructedType, property, "object-initializer")
            if property.Name == null && property.IndexExpression == null {
                expectedElement: TypeInfo = BuiltInTypes.Unknown
                resolvedTargetKind := "array"
                if arrayLiteralValue.TryGetExpectedElementType(constructedType, out expectedElement, out resolvedTargetKind) {
                    state.PendingElementType = expectedElement
                    state.PendingTargetKind = resolvedTargetKind
                }
            }

            state.SavedExpectedType = ambientValue.EnterExpectedTypeIfProvided(state.PendingElementType)
            return new ConstructionRequest(1, property.Value, null)
        }

        nameLine := property.Value.Line
        nameColumn := property.Value.Column
        if property.NameLine > 0 {
            nameLine = property.NameLine
            nameColumn = property.NameColumn
        }

        if ReportSoaTableNamedInitializerIfNeeded(constructedType, property.Name, nameLine, nameColumn) {
            return new ConstructionRequest(1, property.Value, null)
        }

        CheckReadonlyObjectInitializerField(constructedType, property.Name, nameLine, nameColumn)

        memberType: TypeInfo = BuiltInTypes.Unknown
        if !TryResolveObjectInitializerMemberType(constructedType, state.UnionCaseName, property.Name, nameLine, nameColumn, out memberType) {
            return new ConstructionRequest(1, property.Value, null)
        }

        // The member's declared type is the expected type for the value — target-typed `new`, integer
        // literal sizing, lambda inference and generic union case inference all read it.
        state.PendingMemberType = memberType
        state.SavedExpectedType = ambientValue.EnterExpectedType(memberType)
        return new ConstructionRequest(1, property.Value, null)
    }

    // THE ENTRY'S VALUE HAS ANSWERED. The bracket closes FIRST, before any report runs, because every
    // one of these reports ran with the slot already restored.
    func InitializerValueAnswered(state: ConstructionState, valueType: TypeInfo) {
        ambientValue.ExitExpectedType(state.SavedExpectedType)
        state.SavedExpectedType = null

        node := state.New
        if node == null || node.Initializer == null {
            state.Phase = 99
            return
        }

        property := node.Initializer.Properties[state.PropIndex]
        state.PropIndex = state.PropIndex + 1
        state.PropertyStarted = false
        state.Phase = 0

        if state.IsAnonymousObject {
            AnonymousPropertyAnswered(state, property, valueType)
            return
        }

        if property.Name == null || property.IndexExpression != null {
            ElementEntryAnswered(state, property, valueType)
            return
        }

        if state.PendingMemberType == null {
            return
        }

        memberType := state.PendingMemberType
        if valueType as SoaRowTypeInfo != null {
            soaEscapeValue.ReportSoaRowEscape(property.Value, "stored in an object initializer")
        } else {
            soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(property.Value, "stored in an object initializer")
        }

        // THE NL202 FRONT DOOR. Nothing downstream repeats this check.
        if assignabilityValue.IsAssignable(memberType, valueType) {
            return
        }

        ReportInitializerMemberMismatch(property, memberType, valueType)
    }

    // ONE ANONYMOUS PROPERTY HAS ANSWERED. Its type is the value's own, so a value that HAS no type of
    // its own — `null`, a lambda, a bare method name, a call that returns nothing — cannot be a
    // property (C# CS0828), and a name written twice cannot name two (CS0833). Both are reported here,
    // because the backend has no way to build either.
    func AnonymousPropertyAnswered(state: ConstructionState, property: PropertyInitializer, valueType: TypeInfo) {
        name := property.Name ?? ""
        nameLine := property.Value.Line
        nameColumn := property.Value.Column
        if property.NameLine > 0 {
            nameLine = property.NameLine
            nameColumn = property.NameColumn
        }

        soaEscapeValue.ReportSoaRowEscapeIfNeeded(property.Value, valueType, "stored in an anonymous object")
        soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(property.Value, "stored in an anonymous object")

        for existing in state.AnonymousProperties {
            if existing.Name == name {
                diagnosticsValue.Report(ErrorCode.DuplicateDeclaration, "This anonymous object already has a property named '" + name + "'", nameLine, nameColumn, "Give each property its own name, for example '" + name + "2: ...'.", name.Length)
                return
            }
        }

        propertyType := valueType
        untypedValue := AnonymousPropertyUntypedValueDescription(property.Value, valueType)
        if untypedValue != null {
            span := spansValue.GetExpressionDiagnosticSpan(property.Value)
            diagnosticsValue.Report(ErrorCode.CannotInferType, "I can't figure out the type of anonymous-object property '" + name + "' from " + untypedValue + " — an anonymous property takes its type from its value", span.Line, span.Column, AnonymousPropertyUntypedValueHint(untypedValue, name), span.Length)
            propertyType = BuiltInTypes.Unknown
        }

        state.AnonymousProperties.Add(new AnonymousObjectPropertyInfo(name, propertyType, nameLine, nameColumn))
        memberAccessValue.RecordAnonymousPropertyDeclaration(name, nameLine, nameColumn, propertyType)
    }

    // What a value with no type of its own IS, in the words the diagnostic uses, or null for a value
    // that has a type. An already-unknown value reported its own error upstream and is left alone.
    static func AnonymousPropertyUntypedValueDescription(value: Expression, valueType: TypeInfo): string? {
        if value as LambdaExpression != null {
            return "a lambda"
        }

        if BuiltInTypes.Is(valueType, BuiltInTypes.Null) {
            return "'null'"
        }

        if BuiltInTypes.Is(valueType, BuiltInTypes.Void) {
            return "a call that returns nothing"
        }

        if BuiltInTypes.Is(valueType, BuiltInTypes.Never) {
            return "an expression that never produces a value"
        }

        if valueType as NSharpMethodGroupInfo != null || AnalyzerCallableReferenceFacts.IsMethodGroupReferenceType(valueType) {
            return "a method name"
        }

        function := valueType as FunctionTypeInfo
        if function != null && AnalyzerCallableReferenceFacts.HasSourceFunctionIdentity(function) {
            return "a method name"
        }

        return null
    }

    static func AnonymousPropertyUntypedValueHint(untypedValue: string, name: string): string {
        if untypedValue == "'null'" {
            return "Give the value a type first, for example 'missing: string? = null', then write '" + name + ": missing'."
        }

        if untypedValue == "a lambda" || untypedValue == "a method name" {
            return "Store it in a typed local first, for example 'handler: Func<int, int> = ...', then write '" + name + ": handler'."
        }

        return "Write a value that produces a result, or leave the property out."
    }

    // AN UNNAMED OR INDEXED ENTRY IS A COLLECTION/ARRAY ELEMENT, not a member write, so it is held to
    // the target's ELEMENT type and scolded with the word that names the target it missed.
    func ElementEntryAnswered(state: ConstructionState, property: PropertyInitializer, valueType: TypeInfo) {
        soaEscapeValue.ReportSoaRowEscapeIfNeeded(property.Value, valueType, "stored in an initializer")
        soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(property.Value, "stored in an initializer")
        if state.PendingElementType == null {
            return
        }

        expectedElementType := state.PendingElementType
        if assignabilityValue.IsAssignable(expectedElementType, valueType) {
            return
        }

        elementLabel := "Array initializer element"
        if state.PendingTargetKind == "collection" {
            elementLabel = "Collection initializer element"
        }

        span := spansValue.GetExpressionDiagnosticSpan(property.Value)
        message := elementLabel + " is '" + TypeText(valueType) + "', but the target " + state.PendingTargetKind + " expects '" + TypeText(expectedElementType) + "'"
        suggestion: string? = null
        metadataContext := NullabilityMetadataCore.ReferencedNullabilityContext(valueType)
        if metadataContext != null {
            message = message + ". " + metadataContext
            suggestion = AnalyzerDiagnosticSpanFacts.ReferencedNullabilityHint(property.Value)
        }
        diagnosticsValue.Report(ErrorCode.TypeMismatch, message, span.Line, span.Column, suggestion, span.Length)
    }

    // NL202, IN TWO RENDERINGS, AND THE RICH ONE IS PREFERRED. A diagnostic with a source line to
    // underline gets the full cluster rendering; one without a file or a snippet — a synthesized node,
    // or a unit with no path — carries the same sentence without the snippet. BOTH NAME THE MEMBER,
    // THE MEMBER TYPE AND THE VALUE TYPE: the cluster fields are added to that sentence, never in
    // place of it.
    func ReportInitializerMemberMismatch(property: PropertyInitializer, memberType: TypeInfo, valueType: TypeInfo) {
        span := spansValue.GetExpressionDiagnosticSpan(property.Value)
        sourceSnippet := diagnosticsValue.SourceSnippet(span.Line)
        currentFilePath := diagnosticsValue.CurrentFilePath
        // Rendered as a PAIR, so a member and the value written for it never both print as the same
        // simple name while naming two different types. See `TypeMismatchDisplay`.
        valueText := ""
        memberText := ""
        TypeMismatchDisplay.Pair(declarationContextValue, valueType, memberType, out valueText, out memberText)
        message := "'" + property.Name + "' is typed as '" + memberText + "', but the value is '" + valueText + "'"
        metadataContext: string? = null
        metadataHint: string? = null
        metadataContext = NullabilityMetadataCore.ReferencedNullabilityContext(valueType)
        if metadataContext != null {
            metadataHint = AnalyzerDiagnosticSpanFacts.ReferencedNullabilityHint(property.Value)
            message = message + ". " + metadataContext
        }
        if sourceSnippet != null && currentFilePath != null {
            diagnosticsValue.ReportBuilt(ErrorMessageBuilder.TypeMismatch(currentFilePath, span.Line, span.Column, sourceSnippet, span.Length, valueText, memberText, message, metadataContext, metadataHint))
            return
        }

        diagnosticsValue.Report(ErrorCode.TypeMismatch, message, span.Line, span.Column, metadataHint, span.Length)
    }

    // ------------------------------------------------------------------------------------------
    // THE `with` FORM: THE SAME INITIALIZER RULE OVER AN EXISTING VALUE.
    // ------------------------------------------------------------------------------------------

    func NextWithStep(state: ConstructionState): ConstructionRequest? {
        node := state.With
        if node == null {
            state.Phase = 99
            return null
        }

        if state.Phase == 11 {
            return new ConstructionRequest(1, node.Target, null)
        }

        if state.PropIndex >= node.Properties.Count {
            state.Phase = 99
            return null
        }

        property := node.Properties[state.PropIndex]
        if !state.PropertyStarted {
            state.PropertyStarted = true
            // THE SHAPE REFUSAL IS ASKED BEFORE THE INDEX IS WALKED, which is the order the C# asked
            // it in and therefore the order the developer reads the two diagnostics in.
            state.ShapeUnsupported = ReportUnsupportedSoaTableInitializerShapeIfNeeded(state.ConstructedType, property, "`with`")
            if property.IndexExpression != null {
                state.Phase = 12
                return new ConstructionRequest(1, property.IndexExpression, null)
            }
        }

        return BeginWithValueStep(state, property)
    }

    // THE TARGET HAS ANSWERED. A SoA row view or a direct column cannot be `with`-ed at all, and when
    // either escapes the target type is degraded to `unknown` so no member is then accused of a
    // mismatch it never had a chance at.
    func WithTargetAnswered(state: ConstructionState, targetType: TypeInfo) {
        node := state.With
        if node == null {
            state.Phase = 99
            return
        }

        state.Phase = 0
        targetIsSoaRow := soaEscapeValue.ReportSoaRowEscapeIfNeeded(node.Target, targetType, "used as a with target")
        targetIsSoaDirectColumn := soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(node.Target, "used as a with target")
        if targetIsSoaRow || targetIsSoaDirectColumn {
            state.ConstructedType = BuiltInTypes.Unknown
            state.ResultType = BuiltInTypes.Unknown
            return
        }

        state.ConstructedType = targetType
        state.ResultType = targetType
        if ReportNonRecordWithTargetIfNeeded(node.Target, targetType) {
            // This is a conclusive target-shape error. Stop before walking replacement members so
            // their diagnostics cannot cascade from a `with` that has no record copy operation.
            state.ConstructedType = BuiltInTypes.Unknown
            state.ResultType = BuiltInTypes.Unknown
            state.Phase = 99
        }
    }

    // REFERENCE `with` REQUIRES A RECORD COPY CONTRACT. Source records have their own TypeInfo
    // shape; a referenced N# record exposes its public `<Clone>$()` method in metadata. Ordinary
    // classes and reflected reference types without that method are rejected here, before emission,
    // so users see the actionable reason at the receiver instead of a generic backend decline.
    func ReportNonRecordWithTargetIfNeeded(target: Expression, targetType: TypeInfo): bool {
        if !IsKnownNonRecordWithReferenceType(targetType) {
            return false
        }

        resolved := declarationContextValue.ResolveDeclaredAlias(NonNullableType(targetType))
        span := spansValue.GetExpressionDiagnosticSpan(target)
        diagnosticsValue.Report(
            ErrorCode.TypeMismatch,
            "'" + TypeText(resolved) + "' is not a record: it has no '<Clone>$' copy method for 'with' to call",
            span.Line,
            span.Column,
            "Use a record or record struct for this `with` expression, or construct a separate value with an object initializer.",
            span.Length
        )
        return true
    }

    // This predicate is deliberately conservative for type shapes the analyzer cannot classify. A
    // source class is known not to be a record, a source record keeps its dedicated model, and a
    // reflected/generic reference type is a record for this emitter only when its public metadata
    // supplies the same clone contract the emitter calls.
    func IsKnownNonRecordWithReferenceType(candidate: TypeInfo): bool {
        if candidate == null || BuiltInTypes.IsUnknown(candidate) {
            return false
        }

        resolved := declarationContextValue.ResolveDeclaredAlias(NonNullableType(candidate))
        if resolved as RecordTypeInfo != null || resolved as StructTypeInfo != null {
            return false
        }

        if resolved as ClassTypeInfo != null {
            return true
        }

        generic := resolved as GenericTypeInfo
        if generic != null {
            if generic.GenericDefinition == null {
                return false
            }

            return IsKnownNonRecordWithReferenceType(generic.GenericDefinition)
        }

        reflection := resolved as ReflectionTypeInfo
        if reflection != null {
            receiverType := reflection.Type
            if receiverType == null || receiverType.IsValueType || receiverType.IsGenericParameter {
                return false
            }

            for method in receiverType.GetMethods(BindingFlags.Public | BindingFlags.Instance) {
                if method.Name != "<Clone>$" || method.GetParameters().Length != 0 {
                    continue
                }

                if method.ReturnType == receiverType {
                    return false
                }

                if receiverType.IsGenericType && method.ReturnType.IsGenericType && method.ReturnType.GetGenericTypeDefinition() == receiverType.GetGenericTypeDefinition() {
                    return false
                }
            }

            return true
        }

        if BuiltInTypes.Is(resolved, BuiltInTypes.String) || BuiltInTypes.Is(resolved, BuiltInTypes.Object) {
            return true
        }

        return false
    }

    func WithIndexAnswered(state: ConstructionState, indexType: TypeInfo) {
        node := state.With
        if node == null {
            state.Phase = 99
            return
        }

        state.Phase = 0
        property := node.Properties[state.PropIndex]
        indexExpression := property.IndexExpression
        if indexExpression == null {
            return
        }

        soaEscapeValue.ReportSoaRowEscapeIfNeeded(indexExpression, indexType, "used as a with initializer index")
        soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(indexExpression, "used as a with initializer index")
    }

    // ONE `with` ENTRY. The SoA shape refusal is asked FIRST and its answer GATES the member lookup —
    // a refused shape is not then also accused of naming a member that does not exist. The value goes
    // through kind 2 when a member type resolved, because a `with` value may be a lambda.
    func BeginWithValueStep(state: ConstructionState, property: PropertyInitializer): ConstructionRequest? {
        state.Phase = 13
        state.PendingMemberType = null

        targetType := state.ConstructedType
        if !state.ShapeUnsupported && property.Name != null && property.IndexExpression == null {
            nameLine := property.Value.Line
            nameColumn := property.Value.Column
            if property.NameLine > 0 {
                nameLine = property.NameLine
                nameColumn = property.NameColumn
            }

            anonymousTarget := declarationContextValue.ResolveDeclaredAlias(NonNullableType(targetType)) as AnonymousObjectTypeInfo
            if anonymousTarget != null {
                state.PendingMemberType = ResolveAnonymousWithPropertyType(state, anonymousTarget, property, nameLine, nameColumn)
            } else if !ReportSoaTableNamedInitializerIfNeeded(targetType, property.Name, nameLine, nameColumn) {
                resolvedMemberType: TypeInfo = BuiltInTypes.Unknown
                if TryResolveObjectInitializerMemberType(targetType, null, property.Name, nameLine, nameColumn, out resolvedMemberType) {
                    state.PendingMemberType = resolvedMemberType
                }
            }
        }

        if state.PendingMemberType == null {
            return new ConstructionRequest(1, property.Value, null)
        }

        return new ConstructionRequest(2, property.Value, state.PendingMemberType)
    }

    // `anonymous with { Name: value }` — C#'s non-destructive copy of an anonymous object. Each named
    // property must be one the object has, and may be named once; the copy is the same anonymous type,
    // so the value is held to the property's own type. Null when the entry cannot be checked.
    func ResolveAnonymousWithPropertyType(state: ConstructionState, anonymousTarget: AnonymousObjectTypeInfo, property: PropertyInitializer, nameLine: int, nameColumn: int): TypeInfo? {
        name := property.Name ?? ""
        node := state.With
        if node != null {
            for earlier in node.Properties {
                if Object.ReferenceEquals(earlier, property) {
                    break
                }

                if earlier.Name == name {
                    diagnosticsValue.Report(ErrorCode.DuplicateDeclaration, "This `with` already sets '" + name + "'", nameLine, nameColumn, "Set each property once.", name.Length)
                    return null
                }
            }
        }

        anonymousProperty := anonymousTarget.FindProperty(name)
        if anonymousProperty == null {
            memberAccessValue.ReportUndefinedMemberAt(anonymousTarget, name, nameLine, nameColumn, false, null)
            return null
        }

        memberAccessValue.RecordAnonymousPropertyUse(anonymousTarget, anonymousProperty, nameLine, nameColumn)
        return anonymousProperty.Type
    }

    // THE `with` VALUE HAS ANSWERED. Unlike the object-initializer form the mismatch is suppressed
    // when the value itself escaped — a SoA escape has already been reported about it and a second
    // report on the same expression helps nobody.
    func WithValueAnswered(state: ConstructionState, valueType: TypeInfo) {
        node := state.With
        if node == null {
            state.Phase = 99
            return
        }

        property := node.Properties[state.PropIndex]
        state.PropIndex = state.PropIndex + 1
        state.PropertyStarted = false
        state.Phase = 0

        valueIsSoaRow := soaEscapeValue.ReportSoaRowEscapeIfNeeded(property.Value, valueType, "stored in a with expression")
        valueIsSoaDirectColumn := soaEscapeValue.ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded(property.Value, "stored in a with expression")
        if state.PendingMemberType == null || valueIsSoaRow || valueIsSoaDirectColumn {
            return
        }

        memberType := state.PendingMemberType
        // THE NL202 FRONT DOOR, AGAIN. A `with` writes the same fields an initializer does.
        if assignabilityValue.IsAssignable(memberType, valueType) {
            return
        }

        span := spansValue.GetExpressionDiagnosticSpan(property.Value)
        message := "'" + property.Name + "' is typed as '" + TypeText(memberType) + "', but the value is '" + TypeText(valueType) + "'"
        suggestion: string? = null
        metadataContext := NullabilityMetadataCore.ReferencedNullabilityContext(valueType)
        if metadataContext != null {
            message = message + ". " + metadataContext
            suggestion = AnalyzerDiagnosticSpanFacts.ReferencedNullabilityHint(property.Value)
        }
        diagnosticsValue.Report(ErrorCode.TypeMismatch, message, span.Line, span.Column, suggestion, span.Length)
    }

    // ------------------------------------------------------------------------------------------
    // THE RULE BOTH FORMS SHARE: WHAT A NAMED INITIALIZER ENTRY'S MEMBER TYPE IS.
    // ------------------------------------------------------------------------------------------

    // Returns false when the member's type cannot be determined RELIABLY — an unknown or
    // non-member-bearing receiver, a member inherited past an open generic declaration, a method
    // group — so the caller skips the assignability check instead of guessing. When the member is
    // CONCLUSIVELY absent it reports NL303 through the member arm's published rendering; that case
    // used to surface as an internal emit failure.
    func TryResolveObjectInitializerMemberType(constructedType: TypeInfo, unionCaseName: string?, memberName: string, nameLine: int, nameColumn: int, out memberType: TypeInfo): bool {
        memberType = BuiltInTypes.Unknown

        // A union case construction's members live on the CASE, typed under the closed
        // instantiation's substitution. Checked before the generic branch — a generic union
        // construction is itself a `GenericTypeInfo` over the union's name.
        if unionCaseName != null {
            return TryResolveUnionCaseMemberType(constructedType, unionCaseName, memberName, nameLine, nameColumn, out memberType)
        }

        generic := constructedType as GenericTypeInfo
        if generic != null {
            return TryResolveGenericMemberType(generic, memberName, nameLine, nameColumn, out memberType)
        }

        // Other receiver kinds (enums, tuples, newtypes, ...) have no assignable members, and
        // `ResolveMember`'s fallbacks for them do not model member-assignment semantics.
        if !IsMemberBearingReceiver(constructedType) {
            return false
        }

        resolved := memberResolutionValue.ResolveMember(constructedType, memberName, false, ambientValue.CurrentTypeName)
        if BuiltInTypes.IsUnknown(resolved) {
            if memberAccessValue.ShouldReportUndefinedMember(constructedType, memberName, false) {
                memberAccessValue.ReportUndefinedMemberAt(constructedType, memberName, nameLine, nameColumn, false, null)
            }

            return false
        }

        if IsNonAssignableMemberResult(resolved) {
            return false
        }

        memberType = resolved
        return true
    }

    func TryResolveUnionCaseMemberType(constructedType: TypeInfo, unionCaseName: string, memberName: string, nameLine: int, nameColumn: int, out memberType: TypeInfo): bool {
        memberType = BuiltInTypes.Unknown
        unionSubstitution: Dictionary<string, TypeInfo>? = null
        unionType := matchExhaustivenessValue.ResolveDeclaredUnionType(constructedType, out unionSubstitution)
        if unionType == null {
            return false
        }

        unionCase := AnalyzerExhaustivenessSelector.FindUnionCaseForPattern(unionType, unionCaseName)
        if unionCase == null {
            return false
        }

        caseProperty := FindUnionCaseProperty(unionCase, memberName)
        if caseProperty == null {
            ReportUndeclaredUnionCaseProperty(unionCase, unionCaseName, memberName, nameLine, nameColumn)
            return false
        }

        memberType = typeSubstitutionValue.ResolveTypeForSourceOwner(caseProperty.Type, unionType, unionSubstitution)
        return !BuiltInTypes.IsUnknown(memberType)
    }

    static func FindUnionCaseProperty(unionCase: UnionCase, memberName: string): UnionCaseProperty? {
        properties := unionCase.Properties
        if properties == null {
            return null
        }

        for caseProperty in properties {
            if caseProperty.Name == memberName {
                return caseProperty
            }
        }

        return null
    }

    // NL303 in this arm's second voice: the receiver is a union CASE and the missing name is one of
    // its properties.
    func ReportUndeclaredUnionCaseProperty(unionCase: UnionCase, unionCaseName: string, memberName: string, nameLine: int, nameColumn: int) {
        caseDisplayName := AnalyzerExhaustivenessSelector.GetUnionCaseName(unionCaseName)
        casePropertyNames := new List<string>()
        properties := unionCase.Properties
        if properties != null {
            for caseProperty in properties {
                casePropertyNames.Add(caseProperty.Name)
            }
        }

        suggestion: string? = null
        if casePropertyNames.Count > 0 {
            propertySuggester := new SmartSuggester(casePropertyNames)
            similarProperties := propertySuggester.SuggestSimilarNames(memberName, 3)
            if similarProperties.Count > 0 {
                suggestion = "Did you mean '" + similarProperties[0] + "'?"
            }
        }

        diagnosticsValue.Report(ErrorCode.UndefinedMember, "Union case '" + caseDisplayName + "' doesn't have a property named '" + memberName + "' — check the case definition for available properties", nameLine, nameColumn, suggestion, Math.Max(1, memberName.Length))
    }

    // A CLOSED GENERIC INSTANTIATION OF A DECLARED TYPE (`new Box<Pt> { Item: ... }`): the member's
    // declared type reference is resolved under the type-argument substitution, so `Item: T` on
    // `Box<Pt>` expects `Pt`. Only a CONCLUSIVELY absent member reports — same-named functions,
    // generated members and inherited members all resolve on the open type, and a base class would
    // need its own substitution chain, so its presence suppresses the report instead.
    func TryResolveGenericMemberType(generic: GenericTypeInfo, memberName: string, nameLine: int, nameColumn: int, out memberType: TypeInfo): bool {
        memberType = BuiltInTypes.Unknown
        openType := typeSubstitutionValue.ResolveGenericDefinition(generic)
        if openType == null {
            return false
        }

        typeParameters := new TypeParameter[](0)
        members := new DeclaredMemberInfo[](0)
        primaryParameters := new ParameterDeclarationInfo[](0)
        if !TryGetDeclaredTypeShape(openType, out typeParameters, out members, out primaryParameters) {
            return false
        }

        substitution: Dictionary<string, TypeInfo>? = null
        if typeParameters.Length > 0 {
            if typeParameters.Length != generic.TypeArguments.Count {
                return false
            }

            built := new Dictionary<string, TypeInfo>(StringComparer.Ordinal)
            index := 0
            while index < typeParameters.Length {
                built[typeParameters[index].Name] = generic.TypeArguments[index]
                index = index + 1
            }

            substitution = built
        }

        memberTypeReference := FindDeclaredMemberTypeReference(members, primaryParameters, memberName)
        if memberTypeReference == null {
            ReportAbsentGenericMemberIfNeeded(generic, openType, memberName, nameLine, nameColumn)
            return false
        }

        memberType = typeSubstitutionValue.ResolveTypeForSourceOwner(memberTypeReference, openType, substitution)
        return !BuiltInTypes.IsUnknown(memberType)
    }

    // The report names the type the DEVELOPER WROTE (`Box<Pt>`), not the open definition it was
    // resolved through.
    func ReportAbsentGenericMemberIfNeeded(generic: GenericTypeInfo, openType: TypeInfo, memberName: string, nameLine: int, nameColumn: int) {
        openClassType := openType as ClassTypeInfo
        if openClassType != null && openClassType.BaseClass != null {
            return
        }

        if !BuiltInTypes.IsUnknown(memberResolutionValue.ResolveMember(openType, memberName, false, ambientValue.CurrentTypeName)) {
            return
        }

        if !memberAccessValue.ShouldReportUndefinedMember(openType, memberName, false) {
            return
        }

        memberAccessValue.ReportUndefinedMemberAt(openType, memberName, nameLine, nameColumn, false, NullabilityMetadataReflection.FormatTypeInfo(generic))
    }

    // The declaration shape of a declared class, struct or record: its type parameters, its declared
    // member facts and its primary-constructor parameters.
    static func TryGetDeclaredTypeShape(candidate: TypeInfo, out typeParameters: TypeParameter[], out members: DeclaredMemberInfo[], out primaryConstructorParameters: ParameterDeclarationInfo[]): bool {
        classInfo := candidate as ClassTypeInfo
        if classInfo != null {
            typeParameters = classInfo.TypeParameters
            members = classInfo.DeclaredMembers
            primaryConstructorParameters = classInfo.PrimaryConstructorParameters
            return true
        }

        structInfo := candidate as StructTypeInfo
        if structInfo != null {
            typeParameters = structInfo.TypeParameters
            members = structInfo.DeclaredMembers
            primaryConstructorParameters = structInfo.PrimaryConstructorParameters
            return true
        }

        recordInfo := candidate as RecordTypeInfo
        if recordInfo != null {
            typeParameters = recordInfo.TypeParameters
            members = recordInfo.DeclaredMembers
            primaryConstructorParameters = recordInfo.PrimaryConstructorParameters
            return true
        }

        typeParameters = new TypeParameter[](0)
        members = new DeclaredMemberInfo[](0)
        primaryConstructorParameters = new ParameterDeclarationInfo[](0)
        return false
    }

    // The declared type reference of a field, property or primary-constructor parameter, on the
    // type's OWN members. There is no base walk: a base member of a generic declaration would need
    // its own substitution chain.
    static func FindDeclaredMemberTypeReference(members: DeclaredMemberInfo[], primaryConstructorParameters: ParameterDeclarationInfo[], memberName: string): TypeReference? {
        for member in members {
            if member.Name == memberName && (member.Kind == DeclaredMemberKind.Field || member.Kind == DeclaredMemberKind.Property) {
                return member.Type
            }
        }

        for parameter in primaryConstructorParameters {
            if parameter.Name == memberName {
                return parameter.Type
            }
        }

        return null
    }

    static func IsMemberBearingReceiver(candidate: TypeInfo): bool {
        return candidate as ClassTypeInfo != null || candidate as StructTypeInfo != null || candidate as RecordTypeInfo != null || candidate as ReflectionTypeInfo != null
    }

    // A METHOD GROUP, A REFLECTED METHOD OR EVENT, AND A FUNCTION VALUE WITH SOURCE IDENTITY are all
    // members you cannot assign to, so the gate declines rather than accusing the value.
    static func IsNonAssignableMemberResult(resolved: TypeInfo): bool {
        if resolved as NSharpMethodGroupInfo != null || resolved as ReflectionMethodGroupInfo != null || resolved as ReflectionMethodInfo != null || resolved as ReflectionEventInfo != null {
            return true
        }

        functionType := resolved as FunctionTypeInfo
        if functionType != null {
            return AnalyzerCallableReferenceFacts.HasSourceFunctionIdentity(functionType)
        }

        return false
    }

    // ------------------------------------------------------------------------------------------
    // THE TWO SoA INITIALIZER REFUSALS BOTH FORMS SHARE.
    // ------------------------------------------------------------------------------------------

    // NL301. A SoA table is a column-of-arrays view: an indexer entry and a collection entry are
    // shapes its lowering has no meaning for, whichever syntax asked for them.
    func ReportUnsupportedSoaTableInitializerShapeIfNeeded(targetType: TypeInfo, property: PropertyInitializer, initializerKind: string): bool {
        if declarationContextValue.ResolveDeclaredAlias(NonNullableType(targetType)) as SoaRecordTypeInfo == null {
            return false
        }

        if property.Name != null && property.IndexExpression == null {
            return false
        }

        diagnosticTarget := property.Value
        initializerShape := "collection initializer entries"
        if property.IndexExpression != null {
            diagnosticTarget = property.IndexExpression
            initializerShape = "indexer initializers"
        }

        span := spansValue.GetExpressionDiagnosticSpan(diagnosticTarget)
        diagnosticsValue.Report(ErrorCode.InvalidSyntax, "SoA tables cannot use " + initializerKind + " " + initializerShape, span.Line, span.Column, "Construct the table with new Table(capacity) or Table.wrap(...), then write individual columns with table[index].column.", span.Length)
        return true
    }

    // A NAMED ENTRY ON A SoA TABLE IS ALWAYS REFUSED, and which of the two refusals it gets depends on
    // whether the name is real: a COLUMN or a bookkeeping field is refused as a direct member write,
    // and anything else is simply not a member of the table at all.
    func ReportSoaTableNamedInitializerIfNeeded(constructedType: TypeInfo, memberName: string, nameLine: int, nameColumn: int): bool {
        soaRecordType := declarationContextValue.ResolveDeclaredAlias(NonNullableType(constructedType)) as SoaRecordTypeInfo
        if soaRecordType == null {
            return false
        }

        isColumn := AnalyzerMemberResolution.TryGetSoaColumn(soaRecordType.Declaration, memberName) != null
        isBookkeepingField := memberName == "length" || memberName == "capacity"
        if isColumn || isBookkeepingField {
            ReportSoaTableMemberInitializer(memberName, nameLine, nameColumn, isColumn)
        } else if memberAccessValue.ShouldReportUndefinedMember(soaRecordType, memberName, false) {
            memberAccessValue.ReportUndefinedMemberAt(soaRecordType, memberName, nameLine, nameColumn, false, null)
        }

        return true
    }

    func ReportSoaTableMemberInitializer(memberName: string, line: int, column: int, isColumn: bool) {
        suggestion := "Use new Table(capacity), add, clear, ensureCapacity, or copyRow so length and capacity stay consistent with the columns."
        if isColumn {
            suggestion = "Write individual rows with table[index].column, or construct/wrap the table with the desired column arrays."
        }

        diagnosticsValue.Report(ErrorCode.InvalidSyntax, "SoA table member '" + memberName + "' cannot be initialized directly", line, column, suggestion, Math.Max(1, memberName.Length))
    }

    // ------------------------------------------------------------------------------------------
    // THE SoA TABLE CONSTRUCTION RULE: `new Table(capacity)` AND NOTHING ELSE.
    // ------------------------------------------------------------------------------------------

    func ValidateSoaRecordConstructionIfNeeded(state: ConstructionState, node: NewExpression) {
        if state.SoaConstruction == null {
            return
        }

        ValidateSoaRecordConstruction(node, state.SoaConstruction, state.ConstructorArgumentTypes)
    }

    // FOUR ORDERED REFUSALS, each of which ENDS the validation: the wrong argument count, a named
    // argument that is not `capacity`, a capacity that is not an `int`, and a capacity that is a
    // negative constant. A row-typed or unknown capacity is left alone — it has already been accused.
    func ValidateSoaRecordConstruction(node: NewExpression, soaRecordType: SoaRecordTypeInfo, constructorArgumentTypes: List<TypeInfo>) {
        expectedShape := "new " + soaRecordType.Declaration.Name + "(capacity)"
        if node.ConstructorArguments.Count != 1 {
            diagnosticsValue.Report(ErrorCode.NoMatchingOverload, "SoA table '" + soaRecordType.Declaration.Name + "' construction expects exactly one int capacity argument, but " + node.ConstructorArguments.Count.ToString() + " were provided", node.Line, node.Column, "Use '" + expectedShape + "' with a non-negative int capacity.", 3)
            return
        }

        capacityArgument := node.ConstructorArguments[0]
        argumentName := capacityArgument.Name
        if argumentName != null && argumentName != "capacity" {
            span := spansValue.GetExpressionDiagnosticSpan(capacityArgument.Value)
            diagnosticsValue.Report(ErrorCode.NoMatchingOverload, "SoA table '" + soaRecordType.Declaration.Name + "' construction has no parameter named '" + argumentName + "'", span.Line, span.Column, "Use '" + expectedShape + "', or rename the argument to 'capacity'.", span.Length)
            return
        }

        capacityType := declarationContextValue.ResolveDeclaredAlias(constructorArgumentTypes[0])
        if capacityType as SoaRowTypeInfo != null || BuiltInTypes.IsUnknown(capacityType) {
            return
        }

        if !assignabilityValue.IsAssignable(BuiltInTypes.Int, capacityType) {
            span := spansValue.GetExpressionDiagnosticSpan(capacityArgument.Value)
            diagnosticsValue.Report(ErrorCode.TypeMismatch, "SoA table capacity must be int, but this argument has type '" + TypeText(capacityType) + "'", span.Line, span.Column, "Use '" + expectedShape + "' with an int capacity.", span.Length)
            return
        }

        if constantFactsValue.IsConstantNegative(capacityArgument.Value) {
            span := spansValue.GetExpressionDiagnosticSpan(capacityArgument.Value)
            diagnosticsValue.Report(ErrorCode.TypeMismatch, "SoA table capacity must not be negative", span.Line, span.Column, "Use zero or a positive capacity; the table can grow later with add or ensureCapacity.", span.Length)
        }
    }

    // ------------------------------------------------------------------------------------------
    // THE READONLY-FIELD REFUSAL, ASKED OF THE FAMILY THAT OWNS THE FACT.
    // ------------------------------------------------------------------------------------------

    // NL309. An object initializer is not a constructor, so a `readonly` field written by one is
    // refused with the same words the assignment arm uses.
    func CheckReadonlyObjectInitializerField(constructedType: TypeInfo, memberName: string, line: int, column: int) {
        resolvedFieldName := ""
        if !writeTargetsValue.TryFindReadonlyInstanceField(NonNullableType(constructedType), memberName, out resolvedFieldName) {
            return
        }

        diagnosticsValue.Report(ErrorCode.ReadonlyAssignment, "Field '" + resolvedFieldName + "' is readonly — it can only be assigned in a constructor", line, column, "Move this assignment into a constructor, or remove `readonly` if the field needs to change later.", Math.Max(1, memberName.Length))
    }

    // ------------------------------------------------------------------------------------------
    // TWO REPRODUCED FACTS.
    // ------------------------------------------------------------------------------------------

    // The nullable unwrap `Analyzer.cs` performs before every structural question. Its C# original has
    // twelve other callers and therefore could not move.
    func NonNullableType(candidate: TypeInfo): TypeInfo {
        nullable := declarationContextValue.ResolveDeclaredAlias(candidate) as NullableTypeInfo
        if nullable != null {
            return NullabilityMetadataCore.TransferReferencedNullabilityOrigins(candidate, nullable.InnerType)
        }

        return candidate
    }

    // A type's display text. `TypeInfo.ToString()` is not a modeled instance call; the estate reads it
    // through `object`.
    static func TypeText(candidate: TypeInfo): string {
        boxed := candidate as object
        rendered := boxed.ToString()
        if rendered != null {
            return rendered
        }

        return ""
    }
}
