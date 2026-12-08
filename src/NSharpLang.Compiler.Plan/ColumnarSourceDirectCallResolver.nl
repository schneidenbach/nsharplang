namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit


// Source classification is deliberately part of the result. Once an explicit receiver or
// owner is known to be a source type, a missing or unusable source method is terminal: runtime
// reflection must not bind a same-spelled external member through that source shadow.
enum ColumnarSourceDirectCallStatus {
    NotSourceType,
    Rejected,
    Selected
}

enum ColumnarSourceDirectCallDispatch {
    None,
    Call,
    CallVirtual
}

enum ColumnarDirectCallArgumentFlow {
    None,
    Identity,
    ImplicitNumeric,
    Reference,
    Boxing,
    Null,
    Nullable,
    Constructed,
    UserImplicit,
    ExternalImplicit
}

// Syntax-sensitive facts that cannot be reconstructed from a CLR Type alone. In particular,
// an unsuffixed integer constant may adopt a small/unsigned declaration target while an int
// variable with the same runtime value may not. Arrays are positional and always match the
// argument-type array supplied to selection.
class ColumnarDirectCallArgumentFacts {
    IsUnsuffixedIntegerLiteral: bool[]
    IsNegativeIntegerLiteral: bool[]
    IntegerLiteralValues: long[]
    IsNullLiteral: bool[]

    // WHETHER THE ARGUMENT WAS WRITTEN WITH `ref`, `out` OR `in`. It is a SYNTAX fact like the others
    // here: the recorded `argumentTypes` entry stays the ELEMENT type (the storage's own type), because
    // that is what a selected by-reference parameter's element type is compared against.
    IsByRefArgument: bool[]

    // WHETHER THAT WORD WAS `in`. It is a separate column because the three directions are not
    // interchangeable at a call site. `IsOutArgument` keeps the third spelling distinct so the shared
    // `RefKindCompatibilityFacts` rule can classify each parameter/argument pair.
    IsInArgument: bool[]
    IsOutArgument: bool[]

    // AN ARRAY LITERAL WHOSE ELEMENTS ARE ALL UNSUFFIXED INTEGER CONSTANTS, and the widest constant it
    // wrote in each direction. `[0]` has the provisional type `int[]` and no element of its own that a
    // TYPE-to-TYPE score can look at, so `sha.TransformBlock([0], 0, 1, null, 0)` scored -1 against
    // `byte[]` and the only overload there is was rejected. The ENDPOINTS are the whole test because
    // every integral target is an interval: a literal converts at every element exactly when its
    // largest and smallest constants both convert, which is the same §10.2.11 question the scalar facts
    // beside these already ask, asked once per direction instead of once per element.
    IsIntegerConstantArrayLiteral: bool[]
    ArrayLiteralMinimumValues: long[]
    ArrayLiteralMaximumValues: long[]
    IsContextualGenericUnionConstruction: bool[]
    ContextualGenericUnionBases: Type?[]
    // A lambda gets its type from the selected delegate parameter. Calls inside a resumable body
    // cannot defer that choice to the ordinary expression emitter, so candidate scoring carries a
    // syntax marker until `AppendArgumentSlot` has the selected parameter type.
    IsContextualLambda: bool[]
    ContextualLambdaParameterCounts: int[]
    ContextualLambdaReturnsVoid: bool[]
    // THE TYPE A ZERO-PARAMETER, NON-ASYNC EXPRESSION LAMBDA'S BODY PRODUCES, or null when it is not
    // known. It is the lambda's OUTPUT for type inference (ECMA-334 §12.6.3.7): `Task.Run(() => 1)`
    // fixes `TResult` from it, which the lambda's `Delegate` placeholder cannot.
    ContextualLambdaReturnTypes: Type?[]
    ContextualLambdaParameterTypes: Type[][]
    ContextualLambdaInvocationArities: int[][]
    SourceTypeDefinitions: IEnumerable<ColumnarStructDef>

    // THE EXPRESSION NODE THAT SUPPLIES EACH SLOT, with a `name:` wrapper already removed. Every other
    // column here is indexed by the same slot, and a call with NAMED arguments is bound by moving the
    // whole row -- node, type and literal facts together -- into the slot its parameter occupies. A
    // planner reads the argument to emit from here rather than from the call's child run, because
    // after that move the two orders differ.
    ArgumentNodes: int[]

    // THE SLOT EACH WRITTEN ARGUMENT WAS BOUND TO, in the order the arguments were WRITTEN. It is the
    // identity for a call with no named arguments, and it is what keeps evaluation order the written
    // order when a named argument moved: the arguments are evaluated along this list and the values
    // are handed to the call in slot order.
    WrittenOrderSlots: int[]

    // Whether WrittenOrderSlots is anything but the identity -- i.e. whether a named argument moved
    // an argument away from the position it was written at, so that evaluating in slot order would
    // run the written expressions out of order.
    RequiresReorder: bool

    // A read-only-reference rvalue belongs to the emitter's declared-argument owner. Set while a
    // candidate is being appended so the call boundary can return it to that owner atomically.
    RequiresEmitterByRefRvalue: bool

    constructor(isUnsuffixedIntegerLiteral: bool[], isNegativeIntegerLiteral: bool[], integerLiteralValues: long[]) {
        if isUnsuffixedIntegerLiteral == null || isNegativeIntegerLiteral == null || integerLiteralValues == null || isUnsuffixedIntegerLiteral.Length != isNegativeIntegerLiteral.Length || isUnsuffixedIntegerLiteral.Length != integerLiteralValues.Length {
            throw new InvalidOperationException("Direct-call argument syntax facts must be non-null and positional.")
        }

        IsUnsuffixedIntegerLiteral = isUnsuffixedIntegerLiteral
        IsNegativeIntegerLiteral = isNegativeIntegerLiteral
        IntegerLiteralValues = integerLiteralValues
        IsNullLiteral = new bool[](isUnsuffixedIntegerLiteral.Length)
        IsByRefArgument = new bool[](isUnsuffixedIntegerLiteral.Length)
        IsInArgument = new bool[](isUnsuffixedIntegerLiteral.Length)
        IsOutArgument = new bool[](isUnsuffixedIntegerLiteral.Length)
        IsIntegerConstantArrayLiteral = new bool[](isUnsuffixedIntegerLiteral.Length)
        ArrayLiteralMinimumValues = new long[](isUnsuffixedIntegerLiteral.Length)
        ArrayLiteralMaximumValues = new long[](isUnsuffixedIntegerLiteral.Length)
        IsContextualGenericUnionConstruction = new bool[](isUnsuffixedIntegerLiteral.Length)
        ContextualGenericUnionBases = new Type?[](isUnsuffixedIntegerLiteral.Length)
        IsContextualLambda = new bool[](isUnsuffixedIntegerLiteral.Length)
        ContextualLambdaParameterCounts = new int[](isUnsuffixedIntegerLiteral.Length)
        ContextualLambdaReturnsVoid = new bool[](isUnsuffixedIntegerLiteral.Length)
        ContextualLambdaReturnTypes = new Type?[](isUnsuffixedIntegerLiteral.Length)
        ContextualLambdaParameterTypes = new Type[][](isUnsuffixedIntegerLiteral.Length)
        ContextualLambdaInvocationArities = new int[][](isUnsuffixedIntegerLiteral.Length)
        Array.Fill(ContextualLambdaParameterCounts, -1)
        SourceTypeDefinitions = new List<ColumnarStructDef>()
        ArgumentNodes = new int[](isUnsuffixedIntegerLiteral.Length)
        WrittenOrderSlots = new int[](isUnsuffixedIntegerLiteral.Length)
        RequiresReorder = false
        RequiresEmitterByRefRvalue = false
        slot := 0
        while slot < isUnsuffixedIntegerLiteral.Length {
            ArgumentNodes[slot] = -1
            WrittenOrderSlots[slot] = slot
            ContextualLambdaParameterTypes[slot] = new Type[](0)
            ContextualLambdaInvocationArities[slot] = new int[](0)
            slot = slot + 1
        }
    }

    static func Empty(argumentCount: int): ColumnarDirectCallArgumentFacts {
        if argumentCount < 0 {
            throw new InvalidOperationException("Direct-call argument fact count cannot be negative.")
        }

        return new ColumnarDirectCallArgumentFacts(new bool[](argumentCount), new bool[](argumentCount), new long[](argumentCount))
    }
}

// An immutable-by-convention snapshot of one exact source method selection. ParameterTypes is
// copied from declaration facts (and closed when required), so later declaration-map mutations
// cannot silently change the signature that a planner selected.
class ColumnarSourceDirectCallSelection {
    Status: ColumnarSourceDirectCallStatus
    Dispatch: ColumnarSourceDirectCallDispatch
    SourceDefinition: ColumnarStructDef?
    ReceiverType: Type
    DeclaringType: Type
    Method: MethodInfo?
    ParameterTypes: Type[]
    ParameterModifierKinds: int[]
    ReturnType: Type
    ReceiverIsReference: bool
    IsStatic: bool
    IsAbstract: bool

    IsSourceType: bool => Status != ColumnarSourceDirectCallStatus.NotSourceType
    IsSelected: bool => Status == ColumnarSourceDirectCallStatus.Selected

    constructor(status: ColumnarSourceDirectCallStatus, dispatch: ColumnarSourceDirectCallDispatch, sourceDefinition: ColumnarStructDef?, receiverType: Type, declaringType: Type, method: MethodInfo?, parameterTypes: Type[], returnType: Type, receiverIsReference: bool, isStatic: bool, isAbstract: bool, parameterModifierKinds: int[]? = null) {
        if receiverType == null || declaringType == null || parameterTypes == null || returnType == null {
            throw new InvalidOperationException("Source direct-call selection facts cannot be null.")
        }

        if status == ColumnarSourceDirectCallStatus.Selected {
            if sourceDefinition == null || method == null || dispatch == ColumnarSourceDirectCallDispatch.None {
                throw new InvalidOperationException("A selected source direct call requires exact source, method, and dispatch facts.")
            }
        } else if method != null || dispatch != ColumnarSourceDirectCallDispatch.None {
            throw new InvalidOperationException("An unselected source direct call cannot carry executable method facts.")
        }

        Status = status
        Dispatch = dispatch
        SourceDefinition = sourceDefinition
        ReceiverType = receiverType
        DeclaringType = declaringType
        Method = method
        ParameterTypes = parameterTypes
        ParameterModifierKinds = parameterModifierKinds ?? new int[](0)
        ReturnType = returnType
        ReceiverIsReference = receiverIsReference
        IsStatic = isStatic
        IsAbstract = isAbstract
    }
}

// Pure method selection for fixed-arity, non-generic source calls. This layer does not inspect
// syntax, emit arguments, mutate a code plan, or fall back to runtime members. Its only job is to
// classify a source receiver/owner and select one exact MethodBuilder identity and closed
// signature according to the legacy source hiding order.
class ColumnarSourceDirectCallResolver {

    // Visibility is intentionally separate from callability. A private, generic, params,
    // ref/out, varargs, abstract-invalid, or type-incompatible declaration still occupies this
    // source name/arity and therefore remains terminal for later planner ownership.
    static func HasInstanceDeclarationAtArity(root: ColumnarStructDef, memberName: string, argumentCount: int): bool {
        ValidateDeclarationQuery(root, memberName, argumentCount)
        ValidateDefinitionGraph(root)
        if memberName.Length == 0 {
            return false
        }

        return HasInstanceDeclarationInChain(root, memberName, argumentCount)
    }

    // Explicit generic lookup asks whether the source hierarchy declares this name at the WRITTEN
    // generic arity. A non-generic `Set(int)` does not hide an inherited `Set<T>()` from
    // `Set<Person>()`; the member lookup filters candidates by method arity before overload binding.
    static func HasInstanceDeclarationAtGenericArity(root: ColumnarStructDef, memberName: string, genericArity: int): bool {
        ValidateDeclarationQuery(root, memberName, 0)
        ValidateDefinitionGraph(root)
        if memberName.Length == 0 || genericArity < 0 {
            return false
        }

        return HasInstanceDeclarationAtGenericArityInChain(root, memberName, genericArity)
    }

    // Extension fallback remains available only when the source hierarchy has no declaration
    // with this name. A same-named source declaration at another arity still owns the lookup
    // tier and must not leak into runtime/extension binding.
    static func HasInstanceDeclaration(root: ColumnarStructDef, memberName: string): bool {
        ValidateDeclarationQuery(root, memberName, 0)
        ValidateDefinitionGraph(root)
        if memberName.Length == 0 {
            return false
        }

        return HasInstanceDeclarationInChain(root, memberName)
    }

    static func HasStaticDeclarationAtArity(root: ColumnarStructDef, memberName: string, argumentCount: int): bool {
        ValidateDeclarationQuery(root, memberName, argumentCount)
        ValidateDefinitionGraph(root)
        if memberName.Length == 0 {
            return false
        }

        return HasStaticDeclarationInChain(root, memberName, argumentCount)
    }

    // These declarations belong to later call owners. Their presence must keep the planner from
    // turning a valid generic, params, ref/out, extension, or varargs call into a terminal reject.
    static func HasExcludedInstanceDeclaration(root: ColumnarStructDef, memberName: string): bool {
        ValidateDeclarationQuery(root, memberName, 0)
        ValidateDefinitionGraph(root)
        if memberName.Length == 0 {
            return false
        }

        return HasExcludedInstanceDeclarationInChain(root, memberName)
    }

    static func HasExcludedStaticDeclaration(root: ColumnarStructDef, memberName: string): bool {
        ValidateDeclarationQuery(root, memberName, 0)
        ValidateDefinitionGraph(root)
        if memberName.Length == 0 {
            return false
        }

        return HasExcludedStaticDeclarationInChain(root, memberName)
    }

    static func IsExcludedInstanceDefinition(definition: ColumnarInstanceMethodDef): bool {
        if definition == null {
            throw new InvalidOperationException("Excluded source instance-method facts cannot be null.")
        }

        return IsExcludedInstanceMethod(definition)
    }

    static func IsExcludedStaticDefinition(definition: ColumnarStaticMethodDef): bool {
        if definition == null {
            throw new InvalidOperationException("Excluded source static-method facts cannot be null.")
        }

        return IsExcludedStaticMethod(definition)
    }

    static func ExcludedInstanceDefinitionCanOwnArity(definition: ColumnarInstanceMethodDef, argumentCount: int): bool {
        if definition == null || argumentCount < 0 {
            throw new InvalidOperationException("Excluded source instance-method arity facts must be valid.")
        }

        return IsExcludedInstanceMethod(definition) && ExcludedShapeCanOwnArity(definition.Builder, definition.ParamTypes, definition.ParamModifierKinds, argumentCount)
    }

    static func ExcludedStaticDefinitionCanOwnArity(definition: ColumnarStaticMethodDef, argumentCount: int): bool {
        if definition == null || argumentCount < 0 {
            throw new InvalidOperationException("Excluded source static-method arity facts must be valid.")
        }

        return IsExcludedStaticMethod(definition) && ExcludedShapeCanOwnArity(definition.Builder, definition.ParamTypes, definition.ParamModifierKinds, argumentCount)
    }

    static func ResolveExplicitInstance(receiverType: Type, memberName: string, argumentTypes: Type[], sourceDefinitions: IEnumerable<ColumnarStructDef>): ColumnarSourceDirectCallSelection {
        return ResolveExplicitInstance(receiverType, memberName, argumentTypes, sourceDefinitions, ColumnarDirectCallArgumentFacts.Empty(argumentTypes.Length))
    }

    static func ResolveExplicitInstance(receiverType: Type, memberName: string, argumentTypes: Type[], sourceDefinitions: IEnumerable<ColumnarStructDef>, argumentFacts: ColumnarDirectCallArgumentFacts?): ColumnarSourceDirectCallSelection {
        ValidateExplicitInputs(receiverType, memberName, argumentTypes, sourceDefinitions)
        facts := NormalizeArgumentFacts(argumentTypes, argumentFacts)

        definition: ColumnarStructDef? = null
        closed := false
        if !TryClassifySourceType(receiverType, sourceDefinitions, out definition, out closed) || definition == null {
            return NotSource()
        }

        return ResolveKnownInstance(definition, receiverType, closed, memberName, argumentTypes, facts, null, false, false)
    }

    // Direct planning inside the assembly carries the accessing source declaration separately
    // from the receiver. That distinction is observable for private and protected members; the
    // ordinary overload above deliberately retains its public-only boundary for external callers.
    static func ResolveExplicitInstanceInCompilation(receiverType: Type, memberName: string, argumentTypes: Type[], sourceDefinitions: IEnumerable<ColumnarStructDef>, argumentFacts: ColumnarDirectCallArgumentFacts?, accessingDefinition: ColumnarStructDef?): ColumnarSourceDirectCallSelection {
        ValidateExplicitInputs(receiverType, memberName, argumentTypes, sourceDefinitions)
        facts := NormalizeArgumentFacts(argumentTypes, argumentFacts)
        if accessingDefinition != null {
            ValidateDefinitionGraph(accessingDefinition)
        }

        definition: ColumnarStructDef? = null
        closed := false
        if !TryClassifySourceType(receiverType, sourceDefinitions, out definition, out closed) || definition == null {
            return NotSource()
        }

        return ResolveKnownInstance(definition, receiverType, closed, memberName, argumentTypes, facts, accessingDefinition, true, false)
    }

    static func ResolveImplicitInstance(currentDefinition: ColumnarStructDef?, receiverType: Type, memberName: string, argumentTypes: Type[]): ColumnarSourceDirectCallSelection {
        return ResolveImplicitInstance(currentDefinition, receiverType, memberName, argumentTypes, ColumnarDirectCallArgumentFacts.Empty(argumentTypes.Length))
    }

    static func ResolveImplicitInstance(currentDefinition: ColumnarStructDef?, receiverType: Type, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts?): ColumnarSourceDirectCallSelection {
        ValidateKnownInputs(receiverType, memberName, argumentTypes)
        facts := NormalizeArgumentFacts(argumentTypes, argumentFacts)
        if currentDefinition == null {
            return NotSource()
        }

        closed := ExactSourceTypeMatch(currentDefinition, receiverType)
        declaredType: Type = currentDefinition.Builder
        if declaredType != receiverType {
            if !closed {
                throw new InvalidOperationException("Implicit source instance facts do not match the exact receiver type.")
            }
        }

        return ResolveKnownInstance(currentDefinition, receiverType, closed, memberName, argumentTypes, facts, currentDefinition, true, false)
    }

    static func ResolveExplicitStatic(ownerType: Type, memberName: string, argumentTypes: Type[], sourceDefinitions: IEnumerable<ColumnarStructDef>): ColumnarSourceDirectCallSelection {
        return ResolveExplicitStatic(ownerType, memberName, argumentTypes, sourceDefinitions, ColumnarDirectCallArgumentFacts.Empty(argumentTypes.Length))
    }

    static func ResolveExplicitStatic(ownerType: Type, memberName: string, argumentTypes: Type[], sourceDefinitions: IEnumerable<ColumnarStructDef>, argumentFacts: ColumnarDirectCallArgumentFacts?): ColumnarSourceDirectCallSelection {
        ValidateExplicitInputs(ownerType, memberName, argumentTypes, sourceDefinitions)
        facts := NormalizeArgumentFacts(argumentTypes, argumentFacts)

        definition: ColumnarStructDef? = null
        closed := false
        if !TryClassifySourceType(ownerType, sourceDefinitions, out definition, out closed) || definition == null {
            return NotSource()
        }

        return ResolveKnownStatic(definition, ownerType, closed, memberName, argumentTypes, facts, null, false)
    }

    // Explicit static syntax must classify its source spelling before resolving a runtime type.
    // A keyed binding layer supplies that already-classified definition here; null means that the
    // spelling was not a source owner. This keeps source aliases and same-named BCL types from
    // being reconstructed from CLR Type.Name.
    static func ResolveClassifiedStatic(sourceDefinition: ColumnarStructDef?, ownerType: Type, memberName: string, argumentTypes: Type[]): ColumnarSourceDirectCallSelection {
        return ResolveClassifiedStatic(sourceDefinition, ownerType, memberName, argumentTypes, ColumnarDirectCallArgumentFacts.Empty(argumentTypes.Length))
    }

    static func ResolveClassifiedStatic(sourceDefinition: ColumnarStructDef?, ownerType: Type, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts?): ColumnarSourceDirectCallSelection {
        ValidateKnownInputs(ownerType, memberName, argumentTypes)
        facts := NormalizeArgumentFacts(argumentTypes, argumentFacts)
        if sourceDefinition == null {
            return NotSource()
        }

        closed := ExactSourceTypeMatch(sourceDefinition, ownerType)
        declaredType: Type = sourceDefinition.Builder
        if declaredType != ownerType {
            if !closed {
                throw new InvalidOperationException("Classified source static facts do not match the exact owner type.")
            }
        }

        return ResolveKnownStatic(sourceDefinition, ownerType, closed, memberName, argumentTypes, facts, null, false)
    }

    static func ResolveClassifiedStaticInCompilation(sourceDefinition: ColumnarStructDef?, ownerType: Type, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts?, accessingDefinition: ColumnarStructDef?): ColumnarSourceDirectCallSelection {
        ValidateKnownInputs(ownerType, memberName, argumentTypes)
        facts := NormalizeArgumentFacts(argumentTypes, argumentFacts)
        if sourceDefinition == null {
            return NotSource()
        }
        if accessingDefinition != null {
            ValidateDefinitionGraph(accessingDefinition)
        }

        closed := ExactSourceTypeMatch(sourceDefinition, ownerType)
        declaredType: Type = sourceDefinition.Builder
        if declaredType != ownerType {
            if !closed {
                throw new InvalidOperationException("Classified source static facts do not match the exact owner type.")
            }
        }

        return ResolveKnownStatic(sourceDefinition, ownerType, closed, memberName, argumentTypes, facts, accessingDefinition, true)
    }

    static func ResolveImplicitStatic(enclosingDefinition: ColumnarStructDef?, ownerType: Type, memberName: string, argumentTypes: Type[]): ColumnarSourceDirectCallSelection {
        return ResolveImplicitStatic(enclosingDefinition, ownerType, memberName, argumentTypes, ColumnarDirectCallArgumentFacts.Empty(argumentTypes.Length))
    }

    static func ResolveImplicitStatic(enclosingDefinition: ColumnarStructDef?, ownerType: Type, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts?): ColumnarSourceDirectCallSelection {
        return ResolveClassifiedStaticInCompilation(enclosingDefinition, ownerType, memberName, argumentTypes, argumentFacts, enclosingDefinition)
    }

    static func ResolveKnownInstance(root: ColumnarStructDef, receiverType: Type, closed: bool, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, accessingDefinition: ColumnarStructDef?, sameAssembly: bool, receiverIsAccessingInstance: bool): ColumnarSourceDirectCallSelection {
        ValidateDefinitionGraph(root)
        ValidateReceiverShape(root, receiverType)
        if memberName.Length == 0 {
            return Rejected(root, receiverType, false)
        }

        selected := closed ? SelectLocalInstance(root, root, receiverType, receiverType, true, memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly, receiverIsAccessingInstance) : SelectInstanceChain(root, root, receiverType, receiverType, memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly, receiverIsAccessingInstance)

        if selected.Status == ColumnarSourceDirectCallStatus.NotSourceType {
            return Rejected(root, receiverType, false)
        }

        return selected
    }

    static func ResolveKnownStatic(root: ColumnarStructDef, ownerType: Type, closed: bool, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, accessingDefinition: ColumnarStructDef?, sameAssembly: bool): ColumnarSourceDirectCallSelection {
        ValidateDefinitionGraph(root)
        ValidateReceiverShape(root, ownerType)
        if memberName.Length == 0 {
            return Rejected(root, ownerType, true)
        }

        selected := closed ? SelectLocalStatic(root, root, ownerType, true, memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly) : SelectStaticChain(root, root, ownerType, ownerType, memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly)

        if selected.Status == ColumnarSourceDirectCallStatus.NotSourceType {
            return Rejected(root, ownerType, true)
        }

        return selected
    }

    // Instance declarations hide by invocation arity. Once a definition has a same-arity fixed
    // declaration, or an excluded params/varargs shape that can accept this argument count, an
    // inaccessible, excluded, type-incompatible, or ambiguous local set blocks every base match.
    //
    // `ownerType` is how the RECEIVER sees `current`: the receiver type itself at the root, and at
    // every base link the base as that link declared it, closed over the receiver's arguments
    // (`ColumnarInheritedOwner`). A link reached through a constructed generic base is bound on that
    // instantiation — `class IntHolder: Holder<int>` calls `Holder<int>::Describe`, never the open
    // `Holder<T>` definition, which the CLR cannot execute and the plan executor refuses as a receiver
    // mismatch.
    static func SelectInstanceChain(root: ColumnarStructDef, current: ColumnarStructDef, receiverType: Type, ownerType: Type, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, accessingDefinition: ColumnarStructDef?, sameAssembly: bool, receiverIsAccessingInstance: bool): ColumnarSourceDirectCallSelection {
        local := SelectLocalInstance(root, current, receiverType, ownerType, ColumnarInheritedOwner.IsConstructedLink(current, ownerType), memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly, receiverIsAccessingInstance)

        if local.Status != ColumnarSourceDirectCallStatus.NotSourceType {
            return local
        }

        if current.IsInterface {
            for interfaceBase2 in current.InterfaceBases {
                inherited := SelectInstanceChain(root, interfaceBase2, receiverType, interfaceBase2.Builder, memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly, receiverIsAccessingInstance)

                if inherited.Status != ColumnarSourceDirectCallStatus.NotSourceType {
                    return inherited
                }
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return SelectInstanceChain(root, baseDefinition, receiverType, ColumnarInheritedOwner.BaseOwner(current, ownerType, baseDefinition), memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly, receiverIsAccessingInstance)
        }

        return NoDeclaration()
    }

    static func SelectLocalInstance(root: ColumnarStructDef, owner: ColumnarStructDef, receiverType: Type, ownerType: Type, closed: bool, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, accessingDefinition: ColumnarStructDef?, sameAssembly: bool, receiverIsAccessingInstance: bool): ColumnarSourceDirectCallSelection {
        overloads := new List<ColumnarInstanceMethodDef>()
        if !owner.MethodOverloads.TryGetValue(memberName, out overloads) {
            return NoDeclaration()
        }

        if overloads == null {
            throw new InvalidOperationException("Source instance-method overload facts cannot be null.")
        }

        hadArityMatch := false
        hadExcludedShape := false
        compatibleCount := 0
        bestScore := -1
        selected: ColumnarInstanceMethodDef? = null
        selectedParameters := new Type[](0)
        tiedInstanceCandidates := new List<ColumnarInstanceMethodDef>()
        tiedParameters := new List<Type[]>()
        for candidate in overloads {
            ValidateInstanceMethodFact(owner, memberName, candidate)
            if IsExcludedInstanceMethod(candidate) && ExcludedShapeCanOwnArity(candidate.Builder, candidate.ParamTypes, candidate.ParamModifierKinds, argumentTypes.Length) {
                hadExcludedShape = true
            }

            if candidate.ParamTypes.Length == argumentTypes.Length {
                hadArityMatch = true
                if IsCallableInstanceMethod(root, owner, accessingDefinition, sameAssembly, candidate, receiverIsAccessingInstance) {
                    parameters := ResolveParameterTypes(candidate.ParamTypes, ownerType, closed)

                    score := ArgumentsScoreWithFacts(parameters, argumentTypes, argumentFacts, candidate.ParamModifierKinds)
                    if score > bestScore {
                        bestScore = score
                        compatibleCount = 1
                        selected = candidate
                        selectedParameters = parameters
                        tiedInstanceCandidates.Clear()
                        tiedInstanceCandidates.Add(candidate)
                        tiedParameters.Clear()
                        tiedParameters.Add(parameters)
                    } else if score >= 0 && score == bestScore {
                        compatibleCount += 1
                        tiedInstanceCandidates.Add(candidate)
                        tiedParameters.Add(parameters)
                    }
                }
            }
        }

        // THE SCORE LADDER RATES TWO CANDIDATES THE SAME WHENEVER NEITHER IS THE ARGUMENT'S OWN TYPE,
        // and the language has one more rule for exactly that case: the more SPECIFIC parameter wins
        // (ECMA-334 §12.6.4.3, `AnalyzerOverloadSpecificity`). `Accept(object)` and `Accept(Shape)` both
        // score 4 for a `Square`, and declining the call there would refuse a program the analyzer
        // accepts. Asked only on a tie, so nothing the ladder already separated is revisited.
        mostSpecific := SelectMostSpecificParameters(tiedParameters, argumentTypes, argumentFacts)
        if compatibleCount > 1 && mostSpecific >= 0 {
            compatibleCount = 1
            selected = tiedInstanceCandidates[mostSpecific]
            selectedParameters = tiedParameters[mostSpecific]
        }

        // Params expansion and varargs can own this invocation even though their raw CLR
        // parameter count differs. Keep that nearer declaration set terminal instead of
        // leaking through to a fixed base overload.
        if !hadArityMatch && hadExcludedShape {
            return Rejected(owner, receiverType, false)
        }

        if !hadArityMatch {
            return NoDeclaration()
        }

        // An exact non-generic match wins the legacy mixed set. At every weaker tier an
        // excluded generic/params/by-ref/varargs candidate may bind more specifically, so leave
        // the whole set to its later owner instead of guessing from the fixed candidates alone.
        if compatibleCount != 1 || selected == null || hadExcludedShape && bestScore < argumentTypes.Length * 8 {
            return Rejected(owner, receiverType, false)
        }

        return SelectedInstance(root, owner, receiverType, ownerType, closed, selected, selectedParameters)
    }

    // Static lookup preserves the legacy distinction: a nearer same-name set that cannot accept
    // this argument count does not hide a matching base overload, but a nearer fixed or excluded
    // declaration that can own the invocation is terminal.
    //
    // `currentOwnerType` follows the base chain exactly as the instance walk's does: a static declared
    // on `Holder<T>` and reached from `class IntHolder: Holder<int>` belongs to `Holder<int>`, and that
    // is the instantiation its handle and its signature are closed over.
    static func SelectStaticChain(root: ColumnarStructDef, current: ColumnarStructDef, ownerType: Type, currentOwnerType: Type, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, accessingDefinition: ColumnarStructDef?, sameAssembly: bool): ColumnarSourceDirectCallSelection {
        constructedLink := ColumnarInheritedOwner.IsConstructedLink(current, currentOwnerType)
        local := SelectLocalStatic(root, current, constructedLink ? currentOwnerType : ownerType, constructedLink, memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly)

        if local.Status != ColumnarSourceDirectCallStatus.NotSourceType {
            return local
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return SelectStaticChain(root, baseDefinition, ownerType, ColumnarInheritedOwner.BaseOwner(current, currentOwnerType, baseDefinition), memberName, argumentTypes, argumentFacts, accessingDefinition, sameAssembly)
        }

        return NoDeclaration()
    }

    static func SelectLocalStatic(root: ColumnarStructDef, owner: ColumnarStructDef, ownerType: Type, closed: bool, memberName: string, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, accessingDefinition: ColumnarStructDef?, sameAssembly: bool): ColumnarSourceDirectCallSelection {
        overloads := new List<ColumnarStaticMethodDef>()
        if !owner.StaticMethods.TryGetValue(memberName, out overloads) {
            return NoDeclaration()
        }

        if overloads == null {
            throw new InvalidOperationException("Source static-method overload facts cannot be null.")
        }

        hadArityMatch := false
        hadExcludedShape := false
        compatibleCount := 0
        bestScore := -1
        selected: ColumnarStaticMethodDef? = null
        selectedParameters := new Type[](0)
        tiedStaticCandidates := new List<ColumnarStaticMethodDef>()
        tiedParameters := new List<Type[]>()
        for candidate in overloads {
            ValidateStaticMethodFact(owner, memberName, candidate)
            if IsExcludedStaticMethod(candidate) && ExcludedShapeCanOwnArity(candidate.Builder, candidate.ParamTypes, candidate.ParamModifierKinds, argumentTypes.Length) {
                hadExcludedShape = true
            }

            if candidate.ParamTypes.Length == argumentTypes.Length {
                hadArityMatch = true
                if IsCallableStaticMethod(owner, accessingDefinition, sameAssembly, candidate) {
                    parameters := ResolveParameterTypes(candidate.ParamTypes, ownerType, closed)

                    score := ArgumentsScoreWithFacts(parameters, argumentTypes, argumentFacts, candidate.ParamModifierKinds)
                    if score > bestScore {
                        bestScore = score
                        compatibleCount = 1
                        selected = candidate
                        selectedParameters = parameters
                        tiedStaticCandidates.Clear()
                        tiedStaticCandidates.Add(candidate)
                        tiedParameters.Clear()
                        tiedParameters.Add(parameters)
                    } else if score >= 0 && score == bestScore {
                        compatibleCount += 1
                        tiedStaticCandidates.Add(candidate)
                        tiedParameters.Add(parameters)
                    }
                }
            }
        }

        // The same specificity tie-break the instance selector applies, for the same reason.
        mostSpecific := SelectMostSpecificParameters(tiedParameters, argumentTypes, argumentFacts)
        if compatibleCount > 1 && mostSpecific >= 0 {
            compatibleCount = 1
            selected = tiedStaticCandidates[mostSpecific]
            selectedParameters = tiedParameters[mostSpecific]
        }

        // Params expansion and varargs can own this invocation even though their raw CLR
        // parameter count differs. Keep that nearer declaration set terminal instead of
        // leaking through to a fixed base overload.
        if !hadArityMatch && hadExcludedShape {
            return Rejected(owner, ownerType, true)
        }

        if !hadArityMatch {
            return NoDeclaration()
        }

        if compatibleCount != 1 || selected == null || hadExcludedShape && bestScore < argumentTypes.Length * 8 {
            return Rejected(owner, ownerType, true)
        }

        return SelectedStatic(root, owner, ownerType, closed, selected, selectedParameters)
    }

    // `ownerType` names the declaring owner as the receiver sees it. It is the receiver itself when the
    // method is the receiver's own, and the constructed base (`Holder<int>`) when the method was
    // inherited through one; `closed` says it is an instantiation the handle must be rebound onto.
    static func SelectedInstance(root: ColumnarStructDef, owner: ColumnarStructDef, receiverType: Type, ownerType: Type, closed: bool, definition: ColumnarInstanceMethodDef, parameterTypes: Type[]): ColumnarSourceDirectCallSelection {
        // As in `SelectedStatic`: a generic definition's own code names its own methods through the
        // current instantiation, never through a bare method-definition token.
        declaringType: Type = ColumnarSourceSelfInstantiation.Of(owner.Builder)
        method: MethodInfo = ColumnarSourceSelfInstantiation.BindOn(declaringType, definition.Builder)
        // THE RECEIVER IS NAMED THE SAME WAY THE METHOD IS. `this` inside a GENERIC definition is a
        // value of the CURRENT INSTANTIATION, not of the open definition, and the plan records both the
        // receiver's semantic type and the method's declaring type: naming the receiver by the open
        // builder while the handle names the instantiation made them disagree, and the plan executor
        // threw ("value-type receiver for 'X' requires an exact managed address" / "reference receiver
        // for 'X' does not match its declaring type") rather than declining — a crash out of the
        // compiler for source as ordinary as a generic struct whose property getter calls one of its own
        // methods. `Of` is the identity on every non-generic owner, so nothing else moves.
        receiverType = ColumnarSourceSelfInstantiation.Of(receiverType)
        returnType := definition.ReturnType
        if closed {
            rebound := TypeBuilder.GetMethod(ownerType, definition.Builder)
            if rebound == null {
                throw new InvalidOperationException("TypeBuilder.GetMethod returned no exact closed source instance method.")
            }

            method = rebound
            declaringType = ownerType
            returnType = SubstituteTypeArguments(definition.ReturnType, ownerType.GetGenericArguments())
        }

        return new ColumnarSourceDirectCallSelection(ColumnarSourceDirectCallStatus.Selected, root.IsReference ? ColumnarSourceDirectCallDispatch.CallVirtual : ColumnarSourceDirectCallDispatch.Call, owner, receiverType, declaringType, method, parameterTypes, returnType, root.IsReference, false, method.IsAbstract, definition.ParamModifierKinds)
    }

    static func SelectedStatic(root: ColumnarStructDef, owner: ColumnarStructDef, ownerType: Type, closed: bool, definition: ColumnarStaticMethodDef, parameterTypes: Type[]): ColumnarSourceDirectCallSelection {
        // A member of a generic definition reached WITHOUT an instantiation is the type's own code
        // naming itself: the handle must still go through the CURRENT INSTANTIATION, because a raw
        // method-definition token names the open type and the CLR refuses to execute one.
        declaringType: Type = ColumnarSourceSelfInstantiation.Of(owner.Builder)
        method: MethodInfo = ColumnarSourceSelfInstantiation.BindOn(declaringType, definition.Builder)
        returnType := definition.ReturnType
        if closed {
            rebound := TypeBuilder.GetMethod(ownerType, definition.Builder)
            if rebound == null {
                throw new InvalidOperationException("TypeBuilder.GetMethod returned no exact closed source static method.")
            }

            method = rebound
            declaringType = ownerType
            returnType = SubstituteTypeArguments(definition.ReturnType, ownerType.GetGenericArguments())
        }

        return new ColumnarSourceDirectCallSelection(ColumnarSourceDirectCallStatus.Selected, ColumnarSourceDirectCallDispatch.Call, owner, ownerType, declaringType, method, parameterTypes, returnType, root.IsReference, true, false, definition.ParamModifierKinds)
    }

    static func IsCallableInstanceMethod(receiverDefinition: ColumnarStructDef, declaringDefinition: ColumnarStructDef, accessingDefinition: ColumnarStructDef?, sameAssembly: bool, definition: ColumnarInstanceMethodDef, receiverIsAccessingInstance: bool): bool {
        method: MethodInfo = definition.Builder
        accessAttributes := (int)method.Attributes & 7
        if !CanAccessSourceInstanceMethod(receiverDefinition, declaringDefinition, accessingDefinition, sameAssembly, accessAttributes, receiverIsAccessingInstance) || method.IsGenericMethod || IsVarArgs(method) || method.IsAbstract && !receiverDefinition.IsReference || HasUnsupportedModifiers(definition.ParamModifierKinds) || !HasSupportedSignature(definition.ParamTypes, definition.ReturnType, definition.ParamModifierKinds) {
            return false
        }

        return true
    }

    // Family access through an INSTANCE has one constraint beyond the caller's ancestry: when
    // access relies on the family relationship, the written receiver must be the accessing type or
    // one of its derived types. Assembly access is an independent alternative for FamORAssem, so a
    // same-assembly call through a base-typed receiver remains valid. Static methods have no
    // receiver and continue through CanAccessSourceMethod directly.
    static func CanAccessSourceInstanceMethod(receiverDefinition: ColumnarStructDef, declaringDefinition: ColumnarStructDef, accessingDefinition: ColumnarStructDef?, sameAssembly: bool, accessAttributes: int, receiverIsAccessingInstance: bool): bool {
        if !CanAccessSourceMethod(declaringDefinition, accessingDefinition, sameAssembly, accessAttributes) {
            return false
        }

        usesFamilyAccess := accessAttributes == 4 || accessAttributes == 2 || accessAttributes == 5 && !sameAssembly
        if !usesFamilyAccess {
            return true
        }
        if accessingDefinition == null {
            return false
        }

        // `base.M()` SATISFIES THE FAMILY-RECEIVER CONSTRAINT BY CONSTRUCTION. The written receiver is
        // the BASE — the one receiver type that is never the accessing type or derived from it — but
        // the value passed as argument zero is `this`, so the constraint the rule actually states
        // ("the receiver is an instance of the accessing type") holds. C# spells this out as its own
        // case (§7.6.8) and so does this; without it `base.ProtectedMember()` was unreachable.
        if receiverIsAccessingInstance {
            return true
        }

        return IsSameOrDerivedSourceType(receiverDefinition, accessingDefinition)
    }

    static func IsCallableStaticMethod(declaringDefinition: ColumnarStructDef, accessingDefinition: ColumnarStructDef?, sameAssembly: bool, definition: ColumnarStaticMethodDef): bool {
        method: MethodInfo = definition.Builder
        accessAttributes := (int)method.Attributes & 7
        if !CanAccessSourceMethod(declaringDefinition, accessingDefinition, sameAssembly, accessAttributes) || method.IsAbstract || method.IsGenericMethod || IsVarArgs(method) || HasUnsupportedModifiers(definition.ParamModifierKinds) || !HasSupportedSignature(definition.ParamTypes, definition.ReturnType, definition.ParamModifierKinds) {
            return false
        }

        return true
    }

    static func CanAccessSourceMethod(declaringDefinition: ColumnarStructDef, accessingDefinition: ColumnarStructDef?, sameAssembly: bool, accessAttributes: int): bool {
        if accessAttributes == 6 {
            return true
        }
        if accessAttributes == 3 {
            return sameAssembly
        }
        if accessAttributes == 5 {
            return sameAssembly || IsSameOrDerivedSourceType(accessingDefinition, declaringDefinition)
        }
        if accessAttributes == 2 {
            return sameAssembly && IsSameOrDerivedSourceType(accessingDefinition, declaringDefinition)
        }
        if accessAttributes == 4 {
            return IsSameOrDerivedSourceType(accessingDefinition, declaringDefinition)
        }
        if accessAttributes == 1 {
            return accessingDefinition != null && Object.ReferenceEquals(accessingDefinition, declaringDefinition)
        }
        return false
    }

    static func IsSameOrDerivedSourceType(candidate: ColumnarStructDef?, expectedBase: ColumnarStructDef): bool {
        current := candidate
        while current != null {
            if Object.ReferenceEquals(current, expectedBase) {
                return true
            }
            current = current.BaseDef
        }
        return false
    }

    // `in` IS NOT AN UNSUPPORTED MODIFIER. This gate exists to keep shapes the ordinary resolver has no
    // lowering for out of it; a read-only by-reference parameter has one — the same address load an
    // ordinary `ref` argument uses — so excluding it would make every `in` overload invisible for no
    // reason, which is the defect `ColumnarOrdinaryRuntimeDirectCallResolver` already records about
    // asking one predicate two questions.
    static func HasUnsupportedModifiers(modifierKinds: int[]): bool {
        for modifierKind in modifierKinds {
            if modifierKind != 0 && modifierKind != 5 {
                return true
            }
        }

        return false
    }

    static func HasSupportedSignature(parameterTypes: Type[], returnType: Type, parameterModifierKinds: int[]): bool {
        if parameterModifierKinds == null || parameterModifierKinds.Length != 0 && parameterModifierKinds.Length != parameterTypes.Length || returnType.IsByRef || returnType.IsGenericTypeDefinition {
            return false
        }

        index := 0
        while index < parameterTypes.Length {
            parameterType := parameterTypes[index]
            modifierKind := index < parameterModifierKinds.Length ? parameterModifierKinds[index] : 0
            if parameterType.IsByRef {
                element := parameterType.GetElementType()
                if modifierKind != 5 || element == null || element.IsByRef || element.IsGenericTypeDefinition {
                    return false
                }
            } else if modifierKind != 0 && modifierKind != 3 && modifierKind != 4 || parameterType.IsGenericTypeDefinition {
                return false
            }
            index += 1
        }

        return true
    }

    static func IsVarArgs(method: MethodInfo): bool {
        callingConvention := (int)method.CallingConvention
        return (callingConvention & ColumnarCodePlanReflectionContract.VarArgsCallingConventionFlag()) != 0
    }

    static func HasInstanceDeclarationInChain(current: ColumnarStructDef, memberName: string, argumentCount: int): bool {
        overloads := new List<ColumnarInstanceMethodDef>()
        if current.MethodOverloads.TryGetValue(memberName, out overloads) {
            if overloads == null {
                throw new InvalidOperationException("Source instance-method overload facts cannot be null.")
            }

            for candidate in overloads {
                ValidateInstanceMethodFact(current, memberName, candidate)
                if candidate.ParamTypes.Length == argumentCount {
                    return true
                }
            }
        }

        if current.IsInterface {
            for interfaceBase2 in current.InterfaceBases {
                if HasInstanceDeclarationInChain(interfaceBase2, memberName, argumentCount) {
                    return true
                }
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return HasInstanceDeclarationInChain(baseDefinition, memberName, argumentCount)
        }

        return false
    }

    static func HasInstanceDeclarationInChain(current: ColumnarStructDef, memberName: string): bool {
        overloads := new List<ColumnarInstanceMethodDef>()
        if current.MethodOverloads.TryGetValue(memberName, out overloads) {
            if overloads == null {
                throw new InvalidOperationException("Source instance-method overload facts cannot be null.")
            }

            for overloadItem in overloads {
                ValidateInstanceMethodFact(current, memberName, overloadItem)
            }

            if overloads.Count != 0 {
                return true
            }
        }

        if current.IsInterface {
            for interfaceBase2 in current.InterfaceBases {
                if HasInstanceDeclarationInChain(interfaceBase2, memberName) {
                    return true
                }
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return HasInstanceDeclarationInChain(baseDefinition, memberName)
        }

        return false
    }

    static func HasInstanceDeclarationAtGenericArityInChain(current: ColumnarStructDef, memberName: string, genericArity: int): bool {
        overloads := new List<ColumnarInstanceMethodDef>()
        if current.MethodOverloads.TryGetValue(memberName, out overloads) {
            if overloads == null {
                throw new InvalidOperationException("Source instance-method overload facts cannot be null.")
            }

            for candidate in overloads {
                ValidateInstanceMethodFact(current, memberName, candidate)
                generics := candidate.Generics
                candidateArity := generics == null ? 0 : generics.TypeParams.Length
                if candidateArity == genericArity {
                    return true
                }
            }
        }

        if current.IsInterface {
            for interfaceBase2 in current.InterfaceBases {
                if HasInstanceDeclarationAtGenericArityInChain(interfaceBase2, memberName, genericArity) {
                    return true
                }
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return HasInstanceDeclarationAtGenericArityInChain(baseDefinition, memberName, genericArity)
        }

        return false
    }

    static func HasStaticDeclarationInChain(current: ColumnarStructDef, memberName: string, argumentCount: int): bool {
        overloads := new List<ColumnarStaticMethodDef>()
        if current.StaticMethods.TryGetValue(memberName, out overloads) {
            if overloads == null {
                throw new InvalidOperationException("Source static-method overload facts cannot be null.")
            }

            for candidate in overloads {
                ValidateStaticMethodFact(current, memberName, candidate)
                if candidate.ParamTypes.Length == argumentCount {
                    return true
                }
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return HasStaticDeclarationInChain(baseDefinition, memberName, argumentCount)
        }

        return false
    }

    static func HasExcludedInstanceDeclarationInChain(current: ColumnarStructDef, memberName: string): bool {
        overloads := new List<ColumnarInstanceMethodDef>()
        if current.MethodOverloads.TryGetValue(memberName, out overloads) {
            if overloads == null {
                throw new InvalidOperationException("Source instance-method overload facts cannot be null.")
            }

            for candidate in overloads {
                ValidateInstanceMethodFact(current, memberName, candidate)
                if IsExcludedInstanceMethod(candidate) {
                    return true
                }
            }
        }

        if current.IsInterface {
            for interfaceBase2 in current.InterfaceBases {
                if HasExcludedInstanceDeclarationInChain(interfaceBase2, memberName) {
                    return true
                }
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return HasExcludedInstanceDeclarationInChain(baseDefinition, memberName)
        }

        return false
    }

    static func HasExcludedStaticDeclarationInChain(current: ColumnarStructDef, memberName: string): bool {
        overloads := new List<ColumnarStaticMethodDef>()
        if current.StaticMethods.TryGetValue(memberName, out overloads) {
            if overloads == null {
                throw new InvalidOperationException("Source static-method overload facts cannot be null.")
            }

            for candidate in overloads {
                ValidateStaticMethodFact(current, memberName, candidate)
                if IsExcludedStaticMethod(candidate) {
                    return true
                }
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return HasExcludedStaticDeclarationInChain(baseDefinition, memberName)
        }

        return false
    }

    static func IsExcludedInstanceMethod(definition: ColumnarInstanceMethodDef): bool {
        method: MethodInfo = definition.Builder
        return method.IsGenericMethod || IsVarArgs(method) || HasUnsupportedModifiers(definition.ParamModifierKinds) || HasByRefSignature(definition.ParamTypes, definition.ReturnType, definition.ParamModifierKinds)
    }

    static func IsExcludedStaticMethod(definition: ColumnarStaticMethodDef): bool {
        method: MethodInfo = definition.Builder
        return method.IsGenericMethod || IsVarArgs(method) || HasUnsupportedModifiers(definition.ParamModifierKinds) || HasByRefSignature(definition.ParamTypes, definition.ReturnType, definition.ParamModifierKinds)
    }

    // Excluded declarations compete only when the legacy call owner could bind the current
    // argument count. Params and varargs accept expansion; generic and by-ref declarations
    // otherwise retain fixed CLR arity. This mirrors ordinary runtime-call classification.
    static func ExcludedShapeCanOwnArity(method: MethodInfo, parameterTypes: Type[], modifierKinds: int[], argumentCount: int): bool {
        if HasParamsModifier(modifierKinds) {
            return argumentCount >= parameterTypes.Length - 1
        }

        if IsVarArgs(method) {
            return argumentCount >= parameterTypes.Length
        }

        return argumentCount == parameterTypes.Length
    }

    static func HasParamsModifier(modifierKinds: int[]): bool {
        for modifierKind in modifierKinds {
            if modifierKind == 3 {
                return true
            }
        }

        return false
    }

    static func HasByRefSignature(parameterTypes: Type[], returnType: Type, parameterModifierKinds: int[]? = null): bool {
        if returnType.IsByRef {
            return true
        }

        index := 0
        while index < parameterTypes.Length {
            if parameterTypes[index].IsByRef && (parameterModifierKinds == null || index >= parameterModifierKinds.Length || parameterModifierKinds[index] != 5) {
                return true
            }
            index += 1
        }

        return false
    }

    // WHICH OF SEVERAL EQUALLY-SCORED PARAMETER LISTS IS THE MOST SPECIFIC, or -1 when the language
    // cannot say. The rule and the fold are `AnalyzerOverloadSpecificity`'s — the same owner the
    // analyzer's two worlds use — and only the conversion oracle is this world's: identity is
    // `ExactTypeShapeMatches` and "an implicit conversion exists" is `ArgumentFlowScore` answering at
    // all, so the emitter agrees with the analyzer about which overload a call means.
    //
    // -1 covers BOTH "several are maximal" and "none is" (a cycle in the verdicts). Either way the
    // caller keeps its tie and declines, which is the answer it had before this rule existed.
    static func SelectMostSpecificParameters(tiedParameters: List<Type[]>, actual: Type[], argumentFacts: ColumnarDirectCallArgumentFacts): int {
        count := tiedParameters.Count
        if count < 2 {
            return -1
        }

        comparisons := new int[count * count]
        row := 0
        while row < count {
            column := 0
            while column < count {
                if row != column {
                    comparisons[row * count + column] = CompareParameterSpecificity(tiedParameters[row], tiedParameters[column], actual, argumentFacts)
                }

                column += 1
            }

            row += 1
        }

        maximal := AnalyzerOverloadSpecificity.FindMaximalIndexes(comparisons, count)
        if maximal.Count != 1 {
            return -1
        }

        return maximal[0]
    }

    static func CompareParameterSpecificity(left: Type[], right: Type[], actual: Type[], argumentFacts: ColumnarDirectCallArgumentFacts): int {
        verdicts := new List<int>()
        index := 0
        while index < left.Length && index < right.Length && index < actual.Length {
            leftType := left[index]
            rightType := right[index]
            actualType := actual[index]
            // The argument row uses object as a placeholder for a null literal.
            hasArgumentType := !argumentFacts.IsNullLiteral[index]
            index += 1

            leftIdentity := hasArgumentType && RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(leftType, actualType)
            rightIdentity := hasArgumentType && RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(rightType, actualType)
            comparison := 0
            if hasArgumentType {
                leftQuality := ImplicitConversionQuality(actualType, leftType, argumentFacts.SourceTypeDefinitions)
                rightQuality := ImplicitConversionQuality(actualType, rightType, argumentFacts.SourceTypeDefinitions)
                if leftQuality >= 0 && rightQuality >= 0 && leftQuality != rightQuality {
                    comparison = leftQuality < rightQuality ? AnalyzerOverloadSpecificity.LeftIsBetter : AnalyzerOverloadSpecificity.RightIsBetter
                }
            }
            if comparison == 0 && argumentFacts.IsContextualLambda[index - 1] {
                comparison = CompareContextualLambdaTargets(leftType, rightType, argumentFacts.ContextualLambdaReturnTypes[index - 1])
            }
            if comparison == 0 {
                comparison = AnalyzerOverloadSpecificity.CompareConversionTargets(
                    leftIdentity,
                    rightIdentity,
                    ArgumentFlowScore(rightType, leftType, argumentFacts.SourceTypeDefinitions) >= 0,
                    ArgumentFlowScore(leftType, rightType, argumentFacts.SourceTypeDefinitions) >= 0
                )
            }
            verdicts.Add(comparison)
        }

        return AnalyzerOverloadSpecificity.FoldArgumentVerdicts(verdicts)
    }

    // BETTER CONVERSION FROM A LAMBDA (ECMA-334 §12.6.4.5), for a lambda whose output is known. Its
    // placeholder type says nothing, so the targets are compared by what the lambda PRODUCES: a
    // delegate that keeps the result beats one that discards it (`Run<int>(Func<int>)` over
    // `Run(Action)` for `() => 1`), and between two that keep it, the return type the output reaches
    // by identity beats one it reaches only by a conversion. A lambda whose output is not known, or a
    // target the planner cannot read, gives no verdict and leaves the call to the rules below.
    static func CompareContextualLambdaTargets(left: Type, right: Type, output: Type?): int {
        if output == null {
            return AnalyzerOverloadSpecificity.NeitherIsBetter
        }
        leftReturn := ContextualDelegateReturnOrNull(left)
        rightReturn := ContextualDelegateReturnOrNull(right)
        if leftReturn == null || rightReturn == null {
            return AnalyzerOverloadSpecificity.NeitherIsBetter
        }
        voidType := ColumnarTypeOfPlanner.RequiredVoidType()
        leftVoid := leftReturn == voidType
        rightVoid := rightReturn == voidType
        if leftVoid != rightVoid {
            return leftVoid ? AnalyzerOverloadSpecificity.RightIsBetter : AnalyzerOverloadSpecificity.LeftIsBetter
        }
        if leftVoid {
            return AnalyzerOverloadSpecificity.NeitherIsBetter
        }
        leftIdentity := RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(leftReturn, output)
        rightIdentity := RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(rightReturn, output)
        if leftIdentity != rightIdentity {
            return leftIdentity ? AnalyzerOverloadSpecificity.LeftIsBetter : AnalyzerOverloadSpecificity.RightIsBetter
        }
        return AnalyzerOverloadSpecificity.NeitherIsBetter
    }

    // A delegate type's return, read from its `Invoke`. A delegate this compilation declares (or one
    // constructed over a type it declares) cannot answer reflection questions yet, and answers null.
    static func ContextualDelegateReturnOrNull(target: Type): Type? {
        if target == null || target.IsByRef || target.IsGenericParameter || target is TypeBuilder {
            return null
        }
        try {
            if target.IsGenericType && !target.IsGenericTypeDefinition && target.GetGenericTypeDefinition() is TypeBuilder {
                return null
            }
            if !typeof(Delegate).IsAssignableFrom(target) {
                return null
            }
            invoke := target.GetMethod("Invoke", BindingFlags.Public | BindingFlags.Instance)
            if invoke == null {
                return null
            }
            return invoke.ReturnType
        } catch ex: NotSupportedException {
            return null
        }
    }

    // Better-conversion-from-expression first prefers an identity conversion, then compares the
    // conversion kinds before falling back to better-conversion-target. In particular, a standard
    // reference conversion beats a user-defined conversion even when their target types are
    // otherwise unrelated (`Task<int>[]` to `IEnumerable<Task<int>>` beats the operator conversion
    // to `ReadOnlySpan<Task>`). The numeric score used for applicability intentionally merges these
    // categories, so overload ranking needs this separate semantic classification.
    static func ImplicitConversionQuality(actualType: Type, expectedType: Type, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>): int {
        if actualType == null || expectedType == null || sourceTypeDefinitions == null {
            return -1
        }
        if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualType, expectedType) {
            return 0
        }
        if actualType.IsByRef || expectedType.IsByRef {
            return -1
        }
        if IsImplicitNumericFlow(actualType, expectedType) || ColumnarNullableArgumentLowering.CanLiftValue(actualType, expectedType) || ColumnarDirectCallConstructedConversions.CanConvert(expectedType, actualType) {
            return 1
        }
        referenceFlow := ColumnarDirectCallArgumentFlow.None
        if TryClassifyBuiltInReferenceFlow(expectedType, actualType, sourceTypeDefinitions, out referenceFlow) {
            return 1
        }
        sourceConversion := ColumnarSourceImplicitConversionResolver.ResolveExact(actualType, expectedType, sourceTypeDefinitions)
        if sourceConversion.IsSelected || HasExternalImplicitConversion(actualType, expectedType) {
            return 2
        }
        return -1
    }

    static func ArgumentsScore(expected: Type[], actual: Type[]): int {
        return ArgumentsScoreWithFacts(expected, actual, ColumnarDirectCallArgumentFacts.Empty(actual.Length))
    }

    static func ArgumentsScoreWithFacts(expected: Type[], actual: Type[], argumentFacts: ColumnarDirectCallArgumentFacts): int {
        return ArgumentsScoreWithFacts(expected, actual, argumentFacts, new int[](0))
    }

    // `expectedModifierKinds` IS WHAT SEPARATES `in` FROM `ref`, AND NOTHING ELSE CAN. Both are `&T` in
    // the signature, so a scorer given only types cannot tell a read-only reference from a writable
    // one — and the call-site rule differs: `ref`/`out` must be written at the call, `in` must not be
    // required there. An EMPTY column means "ask the types alone", which is what every caller that has
    // no declaration behind it passes, so no candidate that scores today scores differently.
    static func ArgumentsScoreWithFacts(expected: Type[], actual: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, expectedModifierKinds: int[]): int {
        if expected.Length != actual.Length {
            return -1
        }

        ValidateArgumentFacts(actual, argumentFacts)

        score := 0
        index := 0
        while index < expected.Length {
            if argumentFacts.IsContextualLambda[index] {
                if argumentFacts.IsByRefArgument[index] || expected[index].IsByRef || !IsContextualLambdaTarget(expected[index], argumentFacts.ContextualLambdaParameterCounts[index], argumentFacts.ContextualLambdaReturnsVoid[index], argumentFacts.ContextualLambdaParameterTypes[index], argumentFacts.ContextualLambdaInvocationArities[index]) {
                    return -1
                }
                // The lambda is checked against this exact signature when it is appended. Equal
                // delegate conversions stay tied here, leaving overload selection to its body.
                score += argumentFacts.ContextualLambdaReturnsVoid[index] ? 8 : 4
                index += 1
                continue
            }

            parameterModifierKind := index < expectedModifierKinds.Length ? expectedModifierKinds[index] : (expected[index].IsByRef ? 1 : 0)
            argumentModifierKind := 0
            if argumentFacts.IsByRefArgument[index] {
                argumentModifierKind = 1
                if argumentFacts.IsInArgument[index] {
                    argumentModifierKind = 5
                } else if argumentFacts.IsOutArgument[index] {
                    argumentModifierKind = 2
                }
            }
            if RefKindCompatibilityFacts.ClassifyColumnarDirection(parameterModifierKind, argumentModifierKind, expected[index].IsByRef) == RefKindCompatibilityResult.Incompatible {
                return -1
            }

            // A BY-REFERENCE POSITION ON EITHER SIDE MAKES THIS A BY-REFERENCE MATCH. The argument
            // aliases the caller's storage, so there is no conversion to make: the parameter's element
            // type has to BE the storage's type. A `ref`/`out`/`in` ARGUMENT never binds a by-value
            // parameter — `f(ref x)` may not bind an ordinary one — and the three directions' own
            // call-site rules are read immediately below, because they are not the same rule.
            expectsReadOnlyByRef := parameterModifierKind == 5
            if expected[index].IsByRef && expectsReadOnlyByRef && !argumentFacts.IsByRefArgument[index] {
                // Bare `in` arguments are values first. An exact storage location can be passed
                // directly, while every other expression converts to the parameter element and is
                // spilled by the argument planner. Keep the exact bare-in score below a by-value
                // identity overload; converted values use the ordinary conversion rank.
                byRefElement := expected[index].GetElementType()
                if byRefElement == null {
                    return -1
                }
                if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(byRefElement, actual[index]) {
                    score += 7
                    index += 1
                    continue
                }

                argumentScore := argumentFacts.IsNullLiteral[index] ? (ColumnarNullableArgumentLowering.CanAdoptNull(byRefElement) ? 4 : -1) : ArgumentFlowScore(byRefElement, actual[index], argumentFacts.SourceTypeDefinitions)
                if argumentScore < 0 && argumentFacts.IsUnsuffixedIntegerLiteral[index] && CanAdoptIntegerLiteralArgument(byRefElement, argumentFacts.IntegerLiteralValues[index], argumentFacts.IsNegativeIntegerLiteral[index]) {
                    argumentScore = 2
                }
                if argumentScore < 0 && argumentFacts.IsIntegerConstantArrayLiteral[index] && CanAdoptIntegerConstantArrayLiteral(byRefElement, argumentFacts.ArrayLiteralMinimumValues[index], argumentFacts.ArrayLiteralMaximumValues[index]) {
                    argumentScore = 2
                }
                if argumentScore < 0 {
                    return -1
                }
                score += argumentScore
                index += 1
                continue
            }

            if expected[index].IsByRef || argumentFacts.IsByRefArgument[index] {
                if !expected[index].IsByRef {
                    return -1
                }

                byRefElement := expected[index].GetElementType()
                if byRefElement == null || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(byRefElement, actual[index]) {
                    return -1
                }

                // A WRITTEN by-reference argument receives the exact address. A bare argument to
                // `in` remains the lower-ranked temporary/address case above.
                if argumentFacts.IsByRefArgument[index] {
                    score += 8
                } else {
                    score += 7
                }

                index += 1
                continue
            }

            if argumentFacts.IsContextualGenericUnionConstruction[index] {
                unionBase := argumentFacts.ContextualGenericUnionBases[index]
                if unionBase == null || !ColumnarConstructionPlanner.CanAdoptGenericUnionCase(unionBase, expected[index]) {
                    return -1
                }
                score += 8
                index += 1
                continue
            }

            argumentScore := argumentFacts.IsNullLiteral[index] ? (ColumnarNullableArgumentLowering.CanAdoptNull(expected[index]) ? 4 : -1) : ArgumentFlowScore(expected[index], actual[index], argumentFacts.SourceTypeDefinitions)

            if argumentScore < 0 && argumentFacts.IsUnsuffixedIntegerLiteral[index] && CanAdoptIntegerLiteralArgument(expected[index], argumentFacts.IntegerLiteralValues[index], argumentFacts.IsNegativeIntegerLiteral[index]) {

                // Constant adoption is viable for a sole small/unsigned declaration, but it
                // must rank below the raw Int32 identity so Pick(int) beats Pick(byte) for 1.
                argumentScore = 2
            }

            // AN ARRAY LITERAL ADOPTS THE PARAMETER'S ELEMENT TYPE, exactly as a scalar literal adopts
            // the parameter's own. `[0]` is provisionally `int[]` and scores nothing against `byte[]`,
            // which is what rejected `sha.TransformBlock([0], 0, 1, null, 0)` against the only
            // `TransformBlock` there is. It ranks with constant adoption (2) and for the same reason:
            // the raw `int[]` identity must still win for a parameter that takes one.
            if argumentScore < 0 && argumentFacts.IsIntegerConstantArrayLiteral[index] && CanAdoptIntegerConstantArrayLiteral(expected[index], argumentFacts.ArrayLiteralMinimumValues[index], argumentFacts.ArrayLiteralMaximumValues[index]) {
                argumentScore = 2
            }

            if argumentScore < 0 {
                return -1
            }

            score += argumentScore
            index += 1
        }

        return score
    }

    // WHETHER EVERY CONSTANT AN ARRAY LITERAL WROTE FITS THIS PARAMETER'S ELEMENT TYPE.
    //
    // Only the two extremes are asked, because every integral target is an interval: a value between
    // two that both fit also fits. A multidimensional or by-ref array is not an adoption target — the
    // literal emits as a vector — and a parameter that is not an array at all answers false.
    static func CanAdoptIntegerConstantArrayLiteral(targetType: Type, minimumValue: long, maximumValue: long): bool {
        if targetType == null || targetType.IsByRef || !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(targetType) {
            return false
        }

        elementType := targetType.GetElementType()
        if elementType == null {
            return false
        }

        return CanAdoptIntegerLiteralArgument(elementType, minimumValue, minimumValue < 0) && CanAdoptIntegerLiteralArgument(elementType, maximumValue, maximumValue < 0)
    }

    static func CanAdoptIntegerLiteralArgument(targetType: Type, value: long, negative: bool): bool {
        if CanAdoptIntegerLiteral(targetType, value, negative) {
            return true
        }

        nullableElement := typeof(int)
        return ColumnarNullableArgumentLowering.TryGetSupportedNullableElement(targetType, out nullableElement) && CanAdoptIntegerLiteral(nullableElement, value, negative)
    }

    static func NormalizeArgumentFacts(argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts?): ColumnarDirectCallArgumentFacts {
        facts := argumentFacts ?? ColumnarDirectCallArgumentFacts.Empty(argumentTypes.Length)
        ValidateArgumentFacts(argumentTypes, facts)
        return facts
    }

    static func ValidateArgumentFacts(argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts) {
        if argumentTypes == null || argumentFacts == null || argumentFacts.IsUnsuffixedIntegerLiteral == null || argumentFacts.IsNegativeIntegerLiteral == null || argumentFacts.IntegerLiteralValues == null || argumentFacts.IsNullLiteral == null || argumentFacts.IsByRefArgument == null || argumentFacts.IsInArgument == null || argumentFacts.IsOutArgument == null || argumentFacts.IsIntegerConstantArrayLiteral == null || argumentFacts.ArrayLiteralMinimumValues == null || argumentFacts.ArrayLiteralMaximumValues == null || argumentFacts.IsContextualGenericUnionConstruction == null || argumentFacts.ContextualGenericUnionBases == null || argumentFacts.IsContextualLambda == null || argumentFacts.ContextualLambdaParameterCounts == null || argumentFacts.ContextualLambdaReturnsVoid == null || argumentFacts.ContextualLambdaReturnTypes == null || argumentFacts.ContextualLambdaParameterTypes == null || argumentFacts.ContextualLambdaInvocationArities == null || argumentFacts.SourceTypeDefinitions == null || argumentFacts.ArgumentNodes == null || argumentFacts.WrittenOrderSlots == null || argumentFacts.ArgumentNodes.Length != argumentTypes.Length || argumentFacts.WrittenOrderSlots.Length != argumentTypes.Length || argumentFacts.IsUnsuffixedIntegerLiteral.Length != argumentTypes.Length || argumentFacts.IsNegativeIntegerLiteral.Length != argumentTypes.Length || argumentFacts.IntegerLiteralValues.Length != argumentTypes.Length || argumentFacts.IsNullLiteral.Length != argumentTypes.Length || argumentFacts.IsByRefArgument.Length != argumentTypes.Length || argumentFacts.IsInArgument.Length != argumentTypes.Length || argumentFacts.IsOutArgument.Length != argumentTypes.Length || argumentFacts.IsIntegerConstantArrayLiteral.Length != argumentTypes.Length || argumentFacts.ArrayLiteralMinimumValues.Length != argumentTypes.Length || argumentFacts.ArrayLiteralMaximumValues.Length != argumentTypes.Length || argumentFacts.IsContextualGenericUnionConstruction.Length != argumentTypes.Length || argumentFacts.ContextualGenericUnionBases.Length != argumentTypes.Length || argumentFacts.IsContextualLambda.Length != argumentTypes.Length || argumentFacts.ContextualLambdaParameterCounts.Length != argumentTypes.Length || argumentFacts.ContextualLambdaReturnsVoid.Length != argumentTypes.Length || argumentFacts.ContextualLambdaReturnTypes.Length != argumentTypes.Length || argumentFacts.ContextualLambdaParameterTypes.Length != argumentTypes.Length || argumentFacts.ContextualLambdaInvocationArities.Length != argumentTypes.Length {
            throw new InvalidOperationException("Direct-call argument syntax facts must match the argument types.")
        }

        index := 0
        while index < argumentTypes.Length {
            if argumentFacts.IsUnsuffixedIntegerLiteral[index] && (argumentTypes[index] != typeof(int) || argumentFacts.IntegerLiteralValues[index] < -2147483647 || argumentFacts.IntegerLiteralValues[index] > 2147483647) {
                throw new InvalidOperationException("An unsuffixed direct-call integer fact must describe an Int32 literal.")
            }

            if argumentFacts.IsNegativeIntegerLiteral[index] && !argumentFacts.IsUnsuffixedIntegerLiteral[index] {
                throw new InvalidOperationException("A negative direct-call integer fact must describe an integer literal.")
            }

            if argumentFacts.IsUnsuffixedIntegerLiteral[index] && ((argumentFacts.IsNegativeIntegerLiteral[index] && argumentFacts.IntegerLiteralValues[index] > 0) || (!argumentFacts.IsNegativeIntegerLiteral[index] && argumentFacts.IntegerLiteralValues[index] < 0)) {
                throw new InvalidOperationException("Direct-call integer literal signs must match their values.")
            }

            if argumentFacts.IsNullLiteral[index] && (argumentFacts.IsUnsuffixedIntegerLiteral[index] || argumentFacts.IsNegativeIntegerLiteral[index]) {
                throw new InvalidOperationException("A direct-call argument cannot be both null and an integer literal.")
            }

            if argumentFacts.IsContextualLambda[index] != (argumentFacts.ContextualLambdaParameterCounts[index] >= 0) {
                throw new InvalidOperationException("A contextual lambda argument must carry its declared parameter count.")
            }

            contextualParameterTypes := argumentFacts.ContextualLambdaParameterTypes[index]
            if contextualParameterTypes == null || (!argumentFacts.IsContextualLambda[index] && contextualParameterTypes.Length != 0) || (contextualParameterTypes.Length != 0 && contextualParameterTypes.Length != argumentFacts.ContextualLambdaParameterCounts[index]) {
                throw new InvalidOperationException("Contextual lambda parameter types must match the declared lambda shape.")
            }
            contextualParameterIndex := 0
            while contextualParameterIndex < contextualParameterTypes.Length {
                if contextualParameterTypes[contextualParameterIndex] == null {
                    throw new InvalidOperationException("A resolved contextual lambda parameter type cannot be null.")
                }
                contextualParameterIndex += 1
            }

            invocationArities := argumentFacts.ContextualLambdaInvocationArities[index]
            if invocationArities == null || invocationArities.Length % 2 != 0 || (!argumentFacts.IsContextualLambda[index] && invocationArities.Length != 0) {
                throw new InvalidOperationException("Contextual lambda invocation facts must be parameter-index/arity pairs.")
            }
            invocationIndex := 0
            while invocationIndex < invocationArities.Length {
                if invocationArities[invocationIndex] < 0 || invocationArities[invocationIndex] >= argumentFacts.ContextualLambdaParameterCounts[index] || invocationArities[invocationIndex + 1] < 0 {
                    throw new InvalidOperationException("Contextual lambda invocation facts must name a valid parameter and argument count.")
                }
                invocationIndex += 2
            }

            if argumentFacts.ContextualLambdaReturnsVoid[index] && !argumentFacts.IsContextualLambda[index] {
                throw new InvalidOperationException("A contextual lambda return fact must describe a contextual lambda argument.")
            }

            if argumentFacts.IsByRefArgument[index] && (argumentFacts.IsNullLiteral[index] || argumentFacts.IsUnsuffixedIntegerLiteral[index] || argumentFacts.IsNegativeIntegerLiteral[index]) {
                throw new InvalidOperationException("A by-reference direct-call argument names storage, so it cannot also be a literal.")
            }

            if argumentFacts.IsIntegerConstantArrayLiteral[index] {
                if argumentFacts.IsNullLiteral[index] || argumentFacts.IsUnsuffixedIntegerLiteral[index] || argumentFacts.IsByRefArgument[index] {
                    throw new InvalidOperationException("A direct-call array literal cannot also be a scalar literal or by-reference storage.")
                }

                if argumentFacts.ArrayLiteralMinimumValues[index] > argumentFacts.ArrayLiteralMaximumValues[index] {
                    throw new InvalidOperationException("A direct-call array literal's constant range cannot be inverted.")
                }
            }

            index += 1
        }
    }

    static func IsContextualLambdaTarget(targetType: Type, parameterCount: int, returnsVoid: bool, writtenParameterTypes: Type[]? = null, invocationArities: int[]? = null): bool {
        if targetType == null || targetType.IsByRef || targetType.IsGenericParameter || targetType == typeof(Delegate) || targetType == typeof(MulticastDelegate) {
            return false
        }
        candidate := targetType
        try {
            if candidate.IsGenericType && !candidate.IsGenericTypeDefinition && RuntimeTypeShapeFacts.ContainsBuilderBoundType(candidate) {
                candidate = candidate.GetGenericTypeDefinition()
            }
            if candidate is TypeBuilder {
                return candidate.BaseType != null && typeof(Delegate).IsAssignableFrom(candidate.BaseType)
            }
            if !typeof(Delegate).IsAssignableFrom(candidate) {
                return false
            }
            invoke := candidate.GetMethod("Invoke", BindingFlags.Public | BindingFlags.Instance)
            if invoke == null || invoke.GetParameters().Length != parameterCount || (returnsVoid && invoke.ReturnType != ColumnarTypeOfPlanner.RequiredVoidType()) {
                return false
            }
            if invocationArities != null && !ContextualLambdaInvocationsMatch(invoke.GetParameters(), invocationArities) {
                return false
            }
            if writtenParameterTypes != null && writtenParameterTypes.Length > 0 {
                invokeParameters := invoke.GetParameters()
                if invokeParameters.Length != writtenParameterTypes.Length {
                    return false
                }
                index := 0
                while index < invokeParameters.Length {
                    if writtenParameterTypes[index] == null || !ColumnarLambdaPlacementPlanner.IsBindableLambdaParameterType(writtenParameterTypes[index], invokeParameters[index].ParameterType) {
                        return false
                    }
                    index += 1
                }
            }
            return true
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }
    }

    // A delegate-valued lambda parameter must support each call shape the body writes against it.
    // This lets overload resolution reject a `Func<Task>` candidate for `next(context)` even when an
    // untyped lambda parameter's visible-variable fact reflects an earlier provisional candidate.
    static func ContextualLambdaInvocationsMatch(lambdaParameters: ParameterInfo[], invocationArities: int[]): bool {
        if lambdaParameters == null || invocationArities == null || invocationArities.Length % 2 != 0 {
            return false
        }
        index := 0
        while index < invocationArities.Length {
            parameterIndex := invocationArities[index]
            suppliedCount := invocationArities[index + 1]
            if parameterIndex < 0 || parameterIndex >= lambdaParameters.Length || suppliedCount < 0 {
                return false
            }
            delegateType := lambdaParameters[parameterIndex].ParameterType
            if delegateType == null || delegateType.IsByRef {
                return false
            }
            try {
                candidate := delegateType
                if candidate.IsGenericType && !candidate.IsGenericTypeDefinition && RuntimeTypeShapeFacts.ContainsBuilderBoundType(candidate) {
                    candidate = candidate.GetGenericTypeDefinition()
                }
                invoke := candidate.GetMethod("Invoke", BindingFlags.Public | BindingFlags.Instance)
                if invoke == null || !ContextualDelegateCallArityMatches(invoke.GetParameters(), suppliedCount) {
                    return false
                }
            } catch ex: NotSupportedException {
                return false
            } catch ex: NotImplementedException {
                return false
            }
            index += 2
        }
        return true
    }

    static func ContextualDelegateCallArityMatches(parameters: ParameterInfo[], suppliedCount: int): bool {
        if parameters == null || suppliedCount < 0 {
            return false
        }
        if suppliedCount < parameters.Length {
            index := suppliedCount
            while index < parameters.Length {
                if !parameters[index].IsOptional {
                    return false
                }
                index += 1
            }
            return true
        }
        if suppliedCount == parameters.Length {
            return true
        }
        return parameters.Length > 0 && ColumnarExtensionMethodResolver.IsParamsParameter(parameters[parameters.Length - 1]) && suppliedCount >= parameters.Length - 1
    }

    static func CanAdoptIntegerLiteral(targetType: Type, value: long): bool {
        return CanAdoptIntegerLiteral(targetType, value, false)
    }

    static func CanAdoptIntegerLiteral(targetType: Type, value: long, isNegative: bool): bool {
        if targetType == null {
            throw new InvalidOperationException("Direct-call integer literal target cannot be null.")
        }

        if isNegative || value < 0 {
            if targetType == typeof(byte) || targetType == typeof(ushort) || targetType == typeof(uint) || targetType == typeof(ulong) {
                return false
            }

            if targetType == typeof(sbyte) {
                return value >= -127
            }

            if targetType == typeof(short) {
                return value >= -32767
            }

            return targetType == typeof(long) && value >= -2147483647
        }

        if targetType == typeof(byte) {
            return value <= 255
        }

        if targetType == typeof(sbyte) {
            return value <= 127
        }

        if targetType == typeof(short) {
            return value <= 32767
        }

        if targetType == typeof(ushort) {
            return value <= 65535
        }

        if targetType == typeof(uint) || targetType == typeof(long) || targetType == typeof(ulong) {
            return value <= 2147483647
        }

        return false
    }

    static func CanArgumentFlow(expectedType: Type, actualType: Type): bool {
        return ArgumentFlowScore(expectedType, actualType) >= 0
    }

    static func TryClassifyArgumentFlow(expectedType: Type, actualType: Type, out flow: ColumnarDirectCallArgumentFlow): bool {
        return TryClassifyArgumentFlow(expectedType, actualType, new List<ColumnarStructDef>(), out flow)
    }

    static func TryClassifyArgumentFlow(expectedType: Type, actualType: Type, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>, out flow: ColumnarDirectCallArgumentFlow): bool {
        score := ArgumentFlowScore(expectedType, actualType, sourceTypeDefinitions)

        if score == 8 {
            flow = ColumnarDirectCallArgumentFlow.Identity
            return true
        }

        if score == 6 {
            flow = ColumnarDirectCallArgumentFlow.ImplicitNumeric
            return true
        }

        if ColumnarNullableArgumentLowering.CanLiftValue(actualType, expectedType) {
            flow = ColumnarDirectCallArgumentFlow.Nullable
            return true
        }

        if ColumnarDirectCallConstructedConversions.CanConvert(expectedType, actualType) {
            flow = ColumnarDirectCallArgumentFlow.Constructed
            return true
        }

        referenceFlow := ColumnarDirectCallArgumentFlow.None
        if TryClassifyBuiltInReferenceFlow(expectedType, actualType, sourceTypeDefinitions, out referenceFlow) {
            flow = referenceFlow
            return true
        }

        implicitConversion := ColumnarSourceImplicitConversionResolver.ResolveExact(actualType, expectedType, sourceTypeDefinitions)

        if implicitConversion.IsSelected {
            flow = ColumnarDirectCallArgumentFlow.UserImplicit
            return true
        }

        // AN OPERATOR DECLARED BY A REFERENCED ASSEMBLY IS THE SAME CONVERSION, READ FROM METADATA.
        // `element.Attribute("outcome")` passes a `string` where `XName` is expected and reaches
        // `XName::op_Implicit(String)`; the resolver beside this one can only see operators this
        // COMPILATION declares, so an external one had no owner and the call declined. This asks the
        // SAME owner the analyzer asks, which is what keeps a program the front end accepted from
        // dying here.
        if HasExternalImplicitConversion(actualType, expectedType) {
            flow = ColumnarDirectCallArgumentFlow.ExternalImplicit
            return true
        }

        flow = ColumnarDirectCallArgumentFlow.None
        return false
    }

    // C#'s BETTER FUNCTION MEMBER tie-break (§12.6.4.3), reduced to the part that decides between two
    // parameter lists the flow score already ranked EQUAL. A tie is not an ambiguity when one list's
    // parameter type is a strictly better conversion target: `IDictionary<K,V>` converts to
    // `IEnumerable<KeyValuePair<K,V>>` and not back, so a dictionary argument that fits BOTH
    // `Dictionary<K,V>(IDictionary<K,V>)` and `Dictionary<K,V>(IEnumerable<KeyValuePair<K,V>>)` picks the
    // dictionary parameter, exactly as C# does. Without this, every external overload set whose
    // parameters sit on one conversion chain would decline as ambiguous.
    //
    // The rule is the conservative half of the C# rule: better in at least one position and worse in
    // none. Two lists that each win a position stay ambiguous, which is also what C# reports.
    static func IsBetterParameterList(candidate: Type[], other: Type[], sourceTypeDefinitions: IEnumerable<ColumnarStructDef>): bool {
        if candidate == null || other == null || candidate.Length != other.Length {
            return false
        }

        anyBetter := false
        index := 0
        while index < candidate.Length {
            comparison := CompareConversionTargets(candidate[index], other[index], sourceTypeDefinitions)
            if comparison < 0 {
                return false
            }
            if comparison > 0 {
                anyBetter = true
            }
            index += 1
        }

        return anyBetter
    }

    // 1 when `candidateType` is the better conversion target, -1 when `otherType` is, 0 when neither is
    // more specific than the other (identical shapes, or a pair with conversions in both directions).
    static func CompareConversionTargets(candidateType: Type, otherType: Type, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>): int {
        if candidateType == null || otherType == null || RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(candidateType, otherType) {
            return 0
        }

        candidateToOther := ArgumentFlowScore(otherType, candidateType, sourceTypeDefinitions) >= 0
        otherToCandidate := ArgumentFlowScore(candidateType, otherType, sourceTypeDefinitions) >= 0
        if candidateToOther && !otherToCandidate {
            return 1
        }
        if otherToCandidate && !candidateToOther {
            return -1
        }
        return 0
    }

    static func ArgumentFlowScore(expectedType: Type, actualType: Type): int {
        return ArgumentFlowScore(expectedType, actualType, new List<ColumnarStructDef>())
    }

    static func ArgumentFlowScore(expectedType: Type, actualType: Type, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>): int {
        if expectedType == null || actualType == null {
            throw new InvalidOperationException("Source direct-call argument flow types cannot be null.")
        }

        if sourceTypeDefinitions == null {
            throw new InvalidOperationException("Source direct-call conversion definitions cannot be null.")
        }

        if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(expectedType, actualType) {
            return 8
        }

        if expectedType.IsByRef || actualType.IsByRef {
            return -1
        }

        if IsImplicitNumericFlow(actualType, expectedType) {
            return 6
        }

        if ColumnarNullableArgumentLowering.CanLiftValue(actualType, expectedType) || ColumnarDirectCallConstructedConversions.CanConvert(expectedType, actualType) {
            return 4
        }

        referenceFlow := ColumnarDirectCallArgumentFlow.None
        if TryClassifyBuiltInReferenceFlow(expectedType, actualType, sourceTypeDefinitions, out referenceFlow) {
            return 4
        }

        implicitConversion := ColumnarSourceImplicitConversionResolver.ResolveExact(actualType, expectedType, sourceTypeDefinitions)

        if implicitConversion.IsSelected {
            return 4
        }

        // A user-defined operator an EXTERNAL type declares ranks exactly where a source-declared one
        // does: below identity and implicit numeric widening, beside reference and boxing
        // compatibility — and, like the source one, only after every built-in relation has declined.
        if HasExternalImplicitConversion(actualType, expectedType) {
            return 4
        }

        return -1
    }

    // THE EXTERNAL CONVERSION QUESTION IS ONLY ASKED OF TYPES WHOSE METADATA CAN BE READ.
    //
    // Selecting a user-defined operator means enumerating both ends' members and asking standard
    // conversions between them, and an UNBAKED `TypeBuilder` answers neither: reading its interface
    // list throws `NotSupportedException`, which arrives at a `nlc test` run as the bare sentence
    // "Specified method is not supported." with no source position at all. A type this compilation
    // is still emitting declares its operators in the SOURCE registry beside this one, which the
    // arm above already asked, so nothing is lost by refusing the metadata question here — the same
    // rule the built-in reference flow states one branch up.
    static func HasExternalImplicitConversion(actualType: Type, expectedType: Type): bool {
        // A constructed runtime type that contains an unbaked source declaration is not safe to
        // hand to reflection's assignability walk: TypeBuilderInstantiation.GetInterfaces throws.
        // Source-declared conversions have already been checked against the compilation registry,
        // and built-in reference flow has its own structural path, so external operator discovery
        // cannot add a valid answer for this shape.
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(actualType) || RuntimeTypeShapeFacts.ContainsBuilderBoundType(expectedType) {
            return false
        }

        if ColumnarReferenceConversionFacts.IsDynamicDeclarationType(actualType) {
            return false
        }

        if ColumnarReferenceConversionFacts.IsDynamicDeclarationType(expectedType) {
            return false
        }

        return ExternalUserDefinedConversions.ResolveImplicit(actualType, expectedType).IsSelected
    }

    // Built-in reference and boxing conversions are authoritative over a same-ranked
    // user-defined operator. Keep their classification separate from the numeric score so a
    // score of four cannot accidentally erase an op_Implicit call from the persisted plan.
    static func TryClassifyBuiltInReferenceFlow(expectedType: Type, actualType: Type, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>, out flow: ColumnarDirectCallArgumentFlow): bool {
        flow = ColumnarDirectCallArgumentFlow.None

        if expectedType == typeof(object) && actualType.FullName != "System.Void" {
            flow = actualType.IsValueType || actualType.IsGenericParameter ? ColumnarDirectCallArgumentFlow.Boxing : ColumnarDirectCallArgumentFlow.Reference
            return true
        }

        sourceIsReference := false
        if ColumnarReferenceConversionFacts.TryClassifyExactSourceInterfaceUpcast(actualType, expectedType, sourceTypeDefinitions, out sourceIsReference) {
            flow = sourceIsReference ? ColumnarDirectCallArgumentFlow.Reference : ColumnarDirectCallArgumentFlow.Boxing
            return true
        }

        // Mutable Reflection.Emit metadata is not a semantic fallback for source interfaces.
        // Every TypeBuilder-backed interface edge must come from the exact declaration registry;
        // otherwise a partially populated or same-spelled builder can become assignable at a
        // different phase and make selection disagree with persisted-plan emission.
        if ColumnarReferenceConversionFacts.IsDynamicDeclarationType(actualType) && expectedType.IsInterface {
            return false
        }

        if actualType.IsValueType || actualType.IsGenericParameter {
            if !expectedType.IsValueType && RuntimeAssignableFrom(expectedType, actualType) {
                flow = ColumnarDirectCallArgumentFlow.Boxing
                return true
            }
            return false
        }

        if expectedType.IsValueType {
            return false
        }

        if RuntimeAssignableFrom(expectedType, actualType) || ColumnarReferenceConversionFacts.IsExactKnownUpcast(actualType, expectedType) {
            flow = ColumnarDirectCallArgumentFlow.Reference
            return true
        }

        return false
    }

    // AN ARGUMENT'S IMPLICIT NUMERIC CONVERSION, from the one table every owner reads
    // (`ColumnarNumericFacts.IsImplicitNumericConversion`). One corner of that table is left to
    // the emitter's own argument path: a widening into another 32-bit slot (`short`, `ushort`,
    // `uint`), whose argument the plan would have to re-type without an instruction.
    static func IsImplicitNumericFlow(actualType: Type, expectedType: Type): bool {
        if !ColumnarNumericFacts.IsImplicitNumericConversion(actualType, expectedType) {
            return false
        }
        return expectedType != typeof(short) && expectedType != typeof(ushort) && expectedType != typeof(uint)
    }

    static func RuntimeAssignableFrom(expectedType: Type, actualType: Type): bool {
        try {
            return expectedType.IsAssignableFrom(actualType)
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }
    }

    static func ResolveParameterTypes(parameterTypes: Type[], receiverType: Type, closed: bool): Type[] {
        resolved := new Type[](parameterTypes.Length)
        arguments := closed ? receiverType.GetGenericArguments() : new Type[](0)

        index := 0
        while index < parameterTypes.Length {
            resolved[index] = closed ? SubstituteTypeArguments(parameterTypes[index], arguments) : parameterTypes[index]

            index += 1
        }

        return resolved
    }

    static func SubstituteTypeArguments(signatureType: Type, arguments: Type[]): Type {
        if signatureType.IsGenericParameter && signatureType.DeclaringMethod == null {
            position := signatureType.GenericParameterPosition
            if position < 0 || position >= arguments.Length {
                throw new InvalidOperationException("Source direct-call generic parameter position is invalid.")
            }

            return arguments[position]
        }

        if ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(signatureType) {
            element := signatureType.GetElementType()
            if element == null {
                throw new InvalidOperationException("Source direct-call array signature has no element type.")
            }

            return SubstituteTypeArguments(element, arguments).MakeArrayType()
        }

        if signatureType.IsGenericType && !signatureType.IsGenericTypeDefinition {
            definition := signatureType.GetGenericTypeDefinition()
            rawArguments := signatureType.GetGenericArguments()
            resolved := new Type[](rawArguments.Length)
            index := 0
            while index < rawArguments.Length {
                resolved[index] = SubstituteTypeArguments(rawArguments[index], arguments)

                index += 1
            }

            return definition.MakeGenericType(resolved)
        }

        if signatureType.HasElementType {
            element := signatureType.GetElementType()
            if element == null {
                throw new InvalidOperationException("Source direct-call compound signature has no element type.")
            }

            if SubstituteTypeArguments(element, arguments) != element {
                throw new InvalidOperationException("Source direct-call compound signature substitution is unsupported.")
            }
        }

        return signatureType
    }

    static func ValidateInstanceMethodFact(owner: ColumnarStructDef, memberName: string, definition: ColumnarInstanceMethodDef) {
        if definition == null || definition.Builder == null || definition.ParamTypes == null || definition.ParamModifierKinds == null || definition.ReturnType == null {
            throw new InvalidOperationException("Source instance-method definition facts cannot be null.")
        }

        ValidateModifierFacts(definition.ParamTypes, definition.ParamModifierKinds, false)

        method: MethodInfo = definition.Builder
        ownerType: Type = owner.Builder
        if method.IsAbstract && !ownerType.IsAbstract {
            throw new InvalidOperationException("An abstract source instance method requires an abstract declaring type.")
        }

        if method.IsStatic || method.Name != memberName || method.DeclaringType != ownerType || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(method.ReturnType, definition.ReturnType) {
            throw new InvalidOperationException("Source instance-method facts do not identify an exact instance declaration.")
        }
    }

    static func ValidateStaticMethodFact(owner: ColumnarStructDef, memberName: string, definition: ColumnarStaticMethodDef) {
        if definition == null || definition.Builder == null || definition.ParamTypes == null || definition.ParamModifierKinds == null || definition.ReturnType == null {
            throw new InvalidOperationException("Source static-method definition facts cannot be null.")
        }

        ValidateModifierFacts(definition.ParamTypes, definition.ParamModifierKinds, true)

        method: MethodInfo = definition.Builder
        ownerType: Type = owner.Builder
        if method.IsAbstract && !ownerType.IsAbstract {
            throw new InvalidOperationException("An abstract source static method requires an abstract declaring type.")
        }

        if !method.IsStatic || method.Name != memberName || method.DeclaringType != ownerType || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(method.ReturnType, definition.ReturnType) {
            throw new InvalidOperationException("Source static-method facts do not identify an exact static declaration.")
        }
    }

    static func ValidateModifierFacts(parameterTypes: Type[], modifierKinds: int[], isStatic: bool) {
        if modifierKinds.Length != 0 && modifierKinds.Length != parameterTypes.Length {
            throw new InvalidOperationException("Source direct-call modifier facts must be empty or match the parameter count.")
        }

        index := 0
        while index < parameterTypes.Length {
            if parameterTypes[index] == null {
                throw new InvalidOperationException("Source direct-call parameter types cannot be null.")
            }

            if modifierKinds.Length != 0 {
                // 0 none, 1 ref, 2 out, 3 params, 4 the extension `this`, 5 `in`.
                modifier := modifierKinds[index]
                if modifier < 0 || modifier > 5 {
                    throw new InvalidOperationException("Source direct-call parameter modifier fact is invalid.")
                }

                if modifier == 5 && !parameterTypes[index].IsByRef {
                    throw new InvalidOperationException("An in source-call fact must describe a by-reference parameter.")
                }

                if modifier == 3 && (index != parameterTypes.Length - 1 || !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(parameterTypes[index])) {
                    throw new InvalidOperationException("A params source-call fact must describe the final array parameter.")
                }

                if modifier == 4 && (!isStatic || index != 0) {
                    throw new InvalidOperationException("A this source-call fact must describe the first static parameter.")
                }
            }

            index += 1
        }
    }

    static func TryClassifySourceType(receiverType: Type, sourceDefinitions: IEnumerable<ColumnarStructDef>, out definition: ColumnarStructDef?, out closed: bool): bool {
        definition = null
        closed = false
        for candidate in sourceDefinitions {
            if candidate == null || candidate.Builder == null {
                throw new InvalidOperationException("Source direct-call type definitions cannot be null.")
            }

            candidateClosed := ExactSourceTypeMatch(candidate, receiverType)
            candidateType: Type = candidate.Builder
            if candidateType == receiverType || candidateClosed {
                if definition != null && definition != candidate {
                    throw new InvalidOperationException("One exact call receiver type cannot map to two source definitions.")
                }

                definition = candidate
                closed = candidateClosed
            }
        }

        return definition != null
    }

    static func ExactSourceTypeMatch(definition: ColumnarStructDef, receiverType: Type): bool {
        definitionType: Type = definition.Builder
        if definitionType.IsInterface != definition.IsInterface {
            throw new InvalidOperationException("Source direct-call interface facts do not match the source type.")
        }

        return receiverType.IsGenericType && !receiverType.IsGenericTypeDefinition && receiverType.GetGenericTypeDefinition() == definitionType
    }

    static func ValidateDefinitionGraph(root: ColumnarStructDef) {
        // The dogfood emitter intentionally does not admit BCL generic containers closed over
        // source types in public IL signatures yet. Object-keyed sets preserve exact reference
        // identity here without widening this resolver's product surface.
        active := new HashSet<object>()
        complete := new HashSet<object>()
        VisitDefinition(root, active, complete)
    }

    static func VisitDefinition(definition: ColumnarStructDef, active: HashSet<object>, complete: HashSet<object>) {
        if definition == null || definition.Builder == null || definition.DeclaredTypeName == null || definition.MethodOverloads == null || definition.StaticMethods == null || definition.InterfaceBases == null {
            throw new InvalidOperationException("Source direct-call type facts cannot be null.")
        }

        if complete.Contains(definition) {
            return
        }

        if active.Contains(definition) {
            throw new InvalidOperationException("Source direct-call type hierarchy contains a cycle.")
        }

        definitionType: Type = definition.Builder
        if definitionType.IsValueType == definition.IsReference || definition.IsInterface && !definition.IsReference {
            throw new InvalidOperationException("Source direct-call reference facts do not match the source type.")
        }

        if !definition.IsInterface && definition.InterfaceBases.Count != 0 {
            throw new InvalidOperationException("Only source interfaces may carry interface-base call facts.")
        }

        active.Add(definition)
        baseDefinition := definition.BaseDef
        if baseDefinition != null {
            VisitDefinition(baseDefinition, active, complete)
        }

        for interfaceBase in definition.InterfaceBases {
            if interfaceBase == null || !interfaceBase.IsInterface {
                throw new InvalidOperationException("Source direct-call interface-base facts are invalid.")
            }

            VisitDefinition(interfaceBase, active, complete)
        }

        active.Remove(definition)
        complete.Add(definition)
    }

    static func ValidateReceiverShape(definition: ColumnarStructDef, receiverType: Type) {
        if receiverType.IsValueType == definition.IsReference {
            throw new InvalidOperationException("Source direct-call receiver shape does not match its source definition.")
        }
    }

    static func ValidateExplicitInputs(receiverType: Type, memberName: string, argumentTypes: Type[], sourceDefinitions: IEnumerable<ColumnarStructDef>) {
        if sourceDefinitions == null {
            throw new InvalidOperationException("Source direct-call definition registry cannot be null.")
        }

        ValidateKnownInputs(receiverType, memberName, argumentTypes)
    }

    static func ValidateDeclarationQuery(root: ColumnarStructDef, memberName: string, argumentCount: int) {
        if root == null || memberName == null || argumentCount < 0 {
            throw new InvalidOperationException("Source direct-call declaration query inputs are invalid.")
        }
    }

    static func ValidateKnownInputs(receiverType: Type, memberName: string, argumentTypes: Type[]) {
        if receiverType == null || memberName == null || argumentTypes == null {
            throw new InvalidOperationException("Source direct-call inputs cannot be null.")
        }

        for argumentType in argumentTypes {
            if argumentType == null {
                throw new InvalidOperationException("Source direct-call argument types cannot be null.")
            }
        }
    }

    static func NotSource(): ColumnarSourceDirectCallSelection {
        return new ColumnarSourceDirectCallSelection(ColumnarSourceDirectCallStatus.NotSourceType, ColumnarSourceDirectCallDispatch.None, null, typeof(object), typeof(object), null, new Type[](0), typeof(object), false, false, false)
    }

    static func NoDeclaration(): ColumnarSourceDirectCallSelection {
        return NotSource()
    }

    static func Rejected(definition: ColumnarStructDef, receiverType: Type, isStatic: bool): ColumnarSourceDirectCallSelection {
        return new ColumnarSourceDirectCallSelection(ColumnarSourceDirectCallStatus.Rejected, ColumnarSourceDirectCallDispatch.None, definition, receiverType, definition.Builder, null, new Type[](0), typeof(object), definition.IsReference, isStatic, false)
    }
}
