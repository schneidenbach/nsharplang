namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit
import NSharpLang.Compiler


// Live raw facts for recursive N# fragment planning. The legacy emitter may pass these existing
// maps mechanically; N# alone decides lookup order, shadowing, and which bindings E0 can own.
class ColumnarFragmentBindings {
    // Parsed interpolation holes use offsets relative to their own text.
    SiblingSourceOffset: int = 0
    ParameterOrdinals: Dictionary<string, int>
    ParameterTypes: Dictionary<string, Type>
    Locals: Dictionary<string, LocalBuilder>
    // 015-B6 — LOCALS THE *PLAN* DECLARES, WHICH `Locals` ABOVE STRUCTURALLY CANNOT HOLD. A method-body
    // plan is built with no `ILGenerator` in reach: the executor materialises each plan local with
    // `ILGenerator.DeclareLocal` at replay, in pool order, so no `LocalBuilder` exists while the body is
    // being planned. The statement loop publishes one entry here per claimed `:=`, and the sole
    // identifier owner resolves later reads of that name from here. Empty on every schema-v3 path —
    // nothing but the method-body driver ever writes it — so the visibility predicates below that
    // consult it are unchanged for the recursive expression schemas.
    PlanLocals: Dictionary<string, (Index: int, ValueType: Type)>
    Enums: Dictionary<string, ColumnarEnumDef>
    LiftedLocals: Dictionary<string, (Box: LocalBuilder, ValueType: Type)>
    BoxedCaptures: Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>
    // A DISPLAY THAT CAPTURED ITS ENCLOSING `this`, AND THE MEMBERS THAT READ THROUGH IT. A closure
    // display and an instance iterator's state machine both hold the enclosing receiver in one field
    // of their own (`<>__this`); a bare member name written inside such a body means
    // `this.<>__this.<member>` — two `ldfld`s from argument 0, the same shape a boxed capture takes
    // and a different pair of handles. The receiver field is the FIRST hop and the member field is the
    // second; both are exact live handles, so no name is resolved by reflection at emission.
    CapturedInstanceFields: Dictionary<string, (ReceiverField: FieldInfo, MemberField: FieldInfo)>
    // THE SAME RECEIVER, FOR A BARE MEMBER CALL. A captured member FIELD is one exact handle per
    // name, but a call is a selection among the declaring type's overloads, so it needs the TYPE
    // and the one hop that reaches its instance rather than a handle per method. A synthesized
    // body that holds the declaring type's `this` in a field of argument 0 — an instance iterator's
    // machine, or a display a generator lambda runs on — publishes that field here, and
    // `EnclosingTypeDefinition` is the type a bare `Label()` is then asked of. Null everywhere else:
    // an ordinary member body's receiver IS argument 0 (`CurrentInstance`).
    CapturedReceiverField: FieldInfo?
    ReceiverMembers: Dictionary<string, (ReceiverField: FieldInfo, MemberField: FieldInfo)>
    ThisIsCapturedReceiver: bool
    CurrentInstance: ColumnarCurrentInstanceFacts?
    // Exact live handles for every method/type generic parameter visible to this body. Method
    // parameters are installed first; an enclosing type parameter with the same name must never
    // replace that more-local binding.
    typeParameters: Dictionary<string, Type>
    // The interface constraints copied onto synthesized async state-machine parameters. Generic
    // parameter TypeBuilder handles cannot always answer GetGenericParameterConstraints before bake,
    // so constrained calls consume this exact owner-supplied map.
    GenericInterfaceConstraints: IReadOnlyDictionary<Type, Type[]>
    // The production emitter passes this live view. Registry aliases may expose the same
    // definition more than once, so member selection deduplicates by definition identity.
    SourceTypeDefinitions: IEnumerable<ColumnarStructDef>
    // Metadata resolution supplies an immutable exact declaration-name index so generic heads
    // and aliases do not rescan every live definition.
    ExactSourceTypes: Dictionary<string, Type>
    StructuralTypeReferences: ColumnarStructuralTypeReferenceTable
    // Unlike CurrentInstance, this remains populated in static member bodies and anchors bare
    // static method calls on the enclosing source type.
    EnclosingTypeDefinition: ColumnarStructDef?
    // Live checked/unchecked context routed mechanically from the emitter. Only checked integral
    // add/sub/mul select the overflow opcode variants; every other family ignores this flag.
    OverflowCheckingEnabled: bool
    // A `MoveNextCore` expression scope installs its active machine emitter only while appending one
    // source value. Recursive expression owners use it to lower an `await` at its written position
    // into a real state-machine suspension; ordinary method and lambda scopes leave it null.
    IteratorMoveNextEmitter: ColumnarMoveNextEmit?
    // Union aliases may likewise expose the same definition more than once. Type-expression
    // owners consume the live builders and deduplicate by base identity.
    SourceUnionDefinitions: IEnumerable<ColumnarUnionDef>
    // CLR ValueTuple erases element names; N# consumes the live per-binding name metadata.
    TupleNames: Dictionary<string, string[]>
    // Inferred element names on the indexed value of a specific local storage slot.
    IndexedTupleNames: Dictionary<LocalBuilder, string[]>?
    // Each binding's type AS WRITTEN, tuple element labels included. `TupleNames` carries only the
    // OUTERMOST names of a binding that is itself a named tuple; a receiver whose names sit one level
    // down (`rows: List<(Item: string, Count: int)>`) has them only here, which is what an element
    // read out of an INDEXER needs.
    LabeledTypes: Dictionary<string, string>
    liftedNames: IEnumerable<string>
    boxedNames: IEnumerable<string>
    enclosingNames: IEnumerable<string>
    declaredCallableNames: IEnumerable<string>
    visibleLocalCallableNames: IEnumerable<string>
    // Exact plannable facts for each top-level sibling function, keyed by name. The mechanical
    // host routes these; direct-call planning consults them to own a bare sibling invocation.
    // declaredCallableNames still carries the same name set for the callable-root guards.
    SiblingCallables: Dictionary<string, ColumnarSiblingCallFacts>
    // THE ANALYZER'S MODEL FOR THIS SOURCE FILE. Resumable call binding uses its already-resolved
    // contextual-lambda parameter types so emission does not guess between delegate overloads.
    SemanticModel: SemanticModel?
    // THE ANSWERS OF `ColumnarDirectCallPlanner.TryGetPlannableValueType` FOR THIS BINDING SET. A
    // receiver or an argument is typed in a scratch plan and then appended again for real, and that
    // append types ITS receiver the same way, so without a memo a chain `a.F().G().H()` re-typed every
    // inner link once per enclosing link: compile time doubled per link. The key carries every input
    // the scratch reads besides the node (see `ValueTypeDiscoveryKey`), so a hit is the answer the
    // scratch would have produced again.
    ValueTypeDiscoveryMemo: Dictionary<string, ColumnarValueTypeDiscovery>
    // The normal-form instance selection of each call site planned under this binding set, keyed by
    // call node and depth (see `ColumnarDirectCallPlanner.ResolveNormalRuntimeInstance`).
    RuntimeInstanceSelectionMemo: Dictionary<string, ColumnarRuntimeInstanceSelectionMemoEntry>
    // `ColumnarPrimitiveBinaryPlanner.IsAdmittedSyntax` answers, keyed by node and depth budget.
    PrimitiveBinaryAdmissionMemo: Dictionary<long, bool>
    // WHAT THE THREE MEMOS ABOVE WERE RECORDED AGAINST. Their keys name nodes, and a node index means
    // something only in one node table, so the memos are dropped whenever a binding set is asked
    // about another table or source text, or after any of its binding facts changed (see
    // `ColumnarPlanningMemoStamp`). Every reader goes through `ScopePlanningMemos` first.
    memoStamp: ColumnarPlanningMemoStamp?

    constructor(parameterOrdinals: Dictionary<string, int>, parameterTypes: Dictionary<string, Type>, locals: Dictionary<string, LocalBuilder>, enums: Dictionary<string, ColumnarEnumDef>, liftedNames: IEnumerable<string>, boxedNames: IEnumerable<string>, enclosingNames: IEnumerable<string>, declaredCallableNames: IEnumerable<string>, visibleLocalCallableNames: IEnumerable<string>) {
        if parameterOrdinals == null || parameterTypes == null || locals == null || enums == null || liftedNames == null || boxedNames == null || enclosingNames == null || declaredCallableNames == null || visibleLocalCallableNames == null {
            throw new InvalidOperationException("Columnar fragment binding facts cannot be null.")
        }

        ParameterOrdinals = parameterOrdinals
        ParameterTypes = parameterTypes
        Locals = locals
        PlanLocals = new Dictionary<string, (Index: int, ValueType: Type)>(StringComparer.Ordinal)
        Enums = enums
        LiftedLocals = new Dictionary<string, (Box: LocalBuilder, ValueType: Type)>(StringComparer.Ordinal)
        BoxedCaptures = new Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>(StringComparer.Ordinal)
        CapturedInstanceFields = new Dictionary<string, (ReceiverField: FieldInfo, MemberField: FieldInfo)>(StringComparer.Ordinal)
        CapturedReceiverField = null
        ReceiverMembers = new Dictionary<string, (ReceiverField: FieldInfo, MemberField: FieldInfo)>(StringComparer.Ordinal)
        ThisIsCapturedReceiver = false
        CurrentInstance = null
        typeParameters = new Dictionary<string, Type>(StringComparer.Ordinal)
        GenericInterfaceConstraints = new Dictionary<Type, Type[]>()
        SourceTypeDefinitions = new List<ColumnarStructDef>()
        ExactSourceTypes = new Dictionary<string, Type>(StringComparer.Ordinal)
        StructuralTypeReferences = new ColumnarStructuralTypeReferenceTable()
        EnclosingTypeDefinition = null
        OverflowCheckingEnabled = false
        IteratorMoveNextEmitter = null
        SourceUnionDefinitions = new List<ColumnarUnionDef>()
        TupleNames = new Dictionary<string, string[]>(StringComparer.Ordinal)
        LabeledTypes = new Dictionary<string, string>(StringComparer.Ordinal)
        this.liftedNames = liftedNames
        this.boxedNames = boxedNames
        this.enclosingNames = enclosingNames
        this.declaredCallableNames = declaredCallableNames
        this.visibleLocalCallableNames = visibleLocalCallableNames
        SiblingCallables = new Dictionary<string, ColumnarSiblingCallFacts>(StringComparer.Ordinal)
        SemanticModel = null
        ValueTypeDiscoveryMemo = new Dictionary<string, ColumnarValueTypeDiscovery>(StringComparer.Ordinal)
        RuntimeInstanceSelectionMemo = new Dictionary<string, ColumnarRuntimeInstanceSelectionMemoEntry>(StringComparer.Ordinal)
        PrimitiveBinaryAdmissionMemo = new Dictionary<long, bool>()
        memoStamp = null
    }

    // Metadata declaration passes need exact source/runtime type identity without value-flow
    // bindings. Keep that mechanical bridge narrow: only semantic type facts enter, and every
    // parameter/local/capture/callable/tuple map is created empty.
    static func CreateTypeResolutionBindings(enums: Dictionary<string, ColumnarEnumDef>, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>, sourceUnionDefinitions: IEnumerable<ColumnarUnionDef>, typeParameters: Dictionary<string, Type>): ColumnarFragmentBindings {
        if enums == null || sourceTypeDefinitions == null || sourceUnionDefinitions == null || typeParameters == null {
            throw new InvalidOperationException("Columnar type-resolution binding collections cannot be null.")
        }

        emptyNames := new string[](0)
        result := new ColumnarFragmentBindings(new Dictionary<string, int>(StringComparer.Ordinal), new Dictionary<string, Type>(StringComparer.Ordinal), new Dictionary<string, LocalBuilder>(StringComparer.Ordinal), enums, emptyNames, emptyNames, emptyNames, emptyNames, emptyNames)

        for pair in typeParameters {
            ValidateTypeParameter(pair.Key, pair.Value)
        }

        for pair in typeParameters {
            result.typeParameters.Add(pair.Key, pair.Value)
        }

        result.SourceTypeDefinitions = sourceTypeDefinitions
        result.SourceUnionDefinitions = sourceUnionDefinitions
        return result
    }

    static func CreateTypeResolutionBindings(enums: Dictionary<string, ColumnarEnumDef>, sourceTypeDefinitions: Dictionary<string, ColumnarStructDef>, sourceUnionDefinitions: Dictionary<string, ColumnarUnionDef>, typeParameters: Dictionary<string, Type>): ColumnarFragmentBindings {
        structs := new ColumnarStructDef[](sourceTypeDefinitions.Count)
        structIndex := 0
        for pair in sourceTypeDefinitions {
            structs[structIndex] = pair.Value
            structIndex += 1
        }
        unions := new ColumnarUnionDef[](sourceUnionDefinitions.Count)
        unionIndex := 0
        for pair in sourceUnionDefinitions {
            unions[unionIndex] = pair.Value
            unionIndex += 1
        }
        return CreateTypeResolutionBindings(enums, structs, unions, typeParameters)
    }

    // Erased source types (notably string-backed enums) cannot be distinguished by CLR Type.
    // Exact-scope consumers can probe one semantic enum definition at a time without exposing
    // or reconstructing this binding set's live type-parameter handles.
    func CreateSingleEnumTypeResolutionBindings(definition: ColumnarEnumDef): ColumnarFragmentBindings {
        if definition == null || definition.DeclaredTypeName == null || definition.DeclaredTypeName.Length == 0 {
            throw new InvalidOperationException("Exact enum-definition selection requires a declared type name.")
        }
        enums := new Dictionary<string, ColumnarEnumDef>(StringComparer.Ordinal)
        enums[definition.DeclaredTypeName] = definition
        copiedTypeParameters := new Dictionary<string, Type>(StringComparer.Ordinal)
        for pair in typeParameters {
            copiedTypeParameters[pair.Key] = pair.Value
        }
        return CreateTypeResolutionBindings(enums, new ColumnarStructDef[](0), new ColumnarUnionDef[](0), copiedTypeParameters)
    }

    func CreateEmptySourceTypeResolutionBindings(): ColumnarFragmentBindings {
        copiedTypeParameters := new Dictionary<string, Type>(StringComparer.Ordinal)
        for pair in typeParameters {
            copiedTypeParameters[pair.Key] = pair.Value
        }
        return CreateTypeResolutionBindings(new Dictionary<string, ColumnarEnumDef>(StringComparer.Ordinal), new ColumnarStructDef[](0), new ColumnarUnionDef[](0), copiedTypeParameters)
    }

    static func FromRawFacts(parameterOrdinals: Dictionary<string, int>, parameterTypes: Dictionary<string, Type>, locals: Dictionary<string, LocalBuilder>, enums: Dictionary<string, ColumnarEnumDef>, liftedLocals: Dictionary<string, (Box: LocalBuilder, ValueType: Type)>, boxedCaptures: Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>?, currentInstance: ColumnarStructDef?, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>, sourceUnionDefinitions: IEnumerable<ColumnarUnionDef>, tupleNames: Dictionary<string, string[]>, labeledTypes: Dictionary<string, string>, enclosingNames: IEnumerable<string>, declaredCallableNames: IEnumerable<string>, visibleLocalCallableNames: IEnumerable<string>, typeParameters: Dictionary<string, Type>, structuralTypeReferences: ColumnarStructuralTypeReferenceTable? = null): ColumnarFragmentBindings {
        emptyNames := new string[](0)
        result := new ColumnarFragmentBindings(parameterOrdinals, parameterTypes, locals, enums, emptyNames, emptyNames, enclosingNames, declaredCallableNames, visibleLocalCallableNames)

        if liftedLocals == null || sourceTypeDefinitions == null || sourceUnionDefinitions == null || tupleNames == null || typeParameters == null {
            throw new InvalidOperationException("Columnar recursive binding collections cannot be null.")
        }

        result.LiftedLocals = liftedLocals
        if boxedCaptures != null {
            result.BoxedCaptures = boxedCaptures
        }

        if currentInstance != null {
            result.CurrentInstance = ColumnarCurrentInstanceFacts.FromSourceDefinition(currentInstance)
        }

        for pair in typeParameters {
            ValidateTypeParameter(pair.Key, pair.Value)
        }

        for pair in typeParameters {
            result.typeParameters.Add(pair.Key, pair.Value)
        }

        result.SourceTypeDefinitions = sourceTypeDefinitions
        result.SourceUnionDefinitions = sourceUnionDefinitions
        result.TupleNames = tupleNames
        if labeledTypes != null {
            result.LabeledTypes = labeledTypes
        }
        if structuralTypeReferences != null {
            result.StructuralTypeReferences = structuralTypeReferences
        }
        return result
    }

    func SetGenericInterfaceConstraints(parameters: Type[], constraints: Type[][]) {
        if parameters == null || constraints == null {
            throw new InvalidOperationException("Generic interface constraints require the parameter and constraint rows.")
        }
        GenericInterfaceConstraints = ColumnarGenericConstraintPlanner.BuildGenericInterfaceConstraintMap(
            parameters,
            constraints,
            new Dictionary<Type, Type[]>()
        )
    }

    func SetEnclosingTypeDefinition(enclosingTypeDefinition: ColumnarStructDef?) {
        if enclosingTypeDefinition != null {
            enclosingTypeParameters := enclosingTypeDefinition.GenericParameters
            if enclosingTypeParameters != null {
                for pair in enclosingTypeParameters {
                    ValidateTypeParameter(pair.Key, pair.Value)
                }

                for pair in enclosingTypeParameters {
                    if !typeParameters.ContainsKey(pair.Key) {
                        typeParameters.Add(pair.Key, pair.Value)
                    }
                }
            }
        }

        EnclosingTypeDefinition = enclosingTypeDefinition
    }

    // Publish the field of argument 0 that holds the declaring type's instance. Only a SYNTHESIZED
    // body has one: its current instance is runtime facts with no source definition of its own, so
    // a bare member name has nowhere to be asked but the declaring type. The field must be typed by
    // that type, or a bare call would dispatch on an object the source did not write it about.
    func SetCapturedReceiver(receiverField: FieldInfo) {
        current := CurrentInstance
        enclosing := EnclosingTypeDefinition
        if receiverField == null || receiverField.IsStatic || current == null || current.SourceDefinition != null || enclosing == null {
            throw new InvalidOperationException("A captured receiver requires a synthesized current instance, an instance field on it and the declaring type it holds.")
        }

        enclosingType: Type = enclosing.Builder
        if receiverField.FieldType != enclosingType {
            throw new InvalidOperationException("A captured receiver must be typed by the declaring type it holds.")
        }

        CapturedReceiverField = receiverField
    }

    // THE SOURCE TYPE A BARE INSTANCE-MEMBER NAME IS ASKED OF, AND THE EXACT TYPE OF THE INSTANCE IT
    // DISPATCHES ON. An ordinary member body answers with its own definition and argument 0; a body
    // holding a captured receiver answers with the declaring type and that field's type. A closure
    // display answers with the DISPLAY, whose bare member calls stay with the emitter's
    // captured-enclosing arm.
    func ImplicitInstanceDefinition(): ColumnarStructDef? {
        if CapturedReceiverField != null {
            return EnclosingTypeDefinition
        }

        current := CurrentInstance
        if current == null {
            return null
        }

        return current.SourceDefinition
    }

    func ImplicitInstanceType(): Type? {
        captured := CapturedReceiverField
        if captured != null {
            return captured.FieldType
        }

        current := CurrentInstance
        if current == null || current.SourceDefinition == null {
            return null
        }

        return current.ExactType
    }

    func TryGetTypeParameter(name: string, out parameterType: Type): bool {
        if name == null {
            throw new InvalidOperationException("Columnar type-parameter lookup name cannot be null.")
        }

        parameterType = typeof(object)
        return typeParameters.TryGetValue(name, out parameterType)
    }

    // The binding scope selects one semantic source declaration before this live-handle bridge
    // runs. Registry aliases may repeat that declaration, so identity deduplication is required.
    // Only the selected exact declaration name may participate; short CLR/display-name bridges
    // are not semantic identity.
    func TryResolveSelectedSourceType(exactName: string, declarationName: string, out selectedType: Type): bool {
        if exactName == null || exactName.Length == 0 || declarationName == null || declarationName.Length == 0 || Enums == null || SourceTypeDefinitions == null || SourceUnionDefinitions == null || ExactSourceTypes == null {
            throw new InvalidOperationException("Selected source-type lookup facts cannot be null or empty.")
        }

        selectedType = typeof(object)
        if ExactSourceTypes.TryGetValue(exactName, out selectedType) {
            return true
        }

        identities := new List<object>()
        types := new List<Type>()
        CollectSelectedDeclaredTypeCandidates(exactName, identities, types)

        if identities.Count != 1 {
            return false
        }

        selectedType = types[0]
        return true
    }

    func CollectSelectedDeclaredTypeCandidates(name: string, identities: List<object>, types: List<Type>) {
        for pair in Enums {
            definition := pair.Value
            if definition == null {
                throw new InvalidOperationException("Selected source enum facts cannot contain null definitions.")
            }

            if definition.DeclaredTypeName == name {
                AddDistinctSourceTypeCandidate(definition, definition.EnumType, identities, types)
            }
        }

        for definition in SourceTypeDefinitions {
            if definition == null {
                throw new InvalidOperationException("Selected source type facts cannot contain null definitions.")
            }

            if definition.DeclaredTypeName == name {
                AddDistinctSourceTypeCandidate(definition, definition.Builder, identities, types)
            }
        }

        for definition in SourceUnionDefinitions {
            if definition == null {
                throw new InvalidOperationException("Selected source union facts cannot contain null definitions.")
            }

            if definition.DeclaredTypeName == name {
                AddDistinctSourceTypeCandidate(definition, definition.Base, identities, types)
            }
        }
    }

    static func AddDistinctSourceTypeCandidate(identity: object, candidateType: Type, identities: List<object>, types: List<Type>) {
        for identityItem in identities {
            if Object.ReferenceEquals(identityItem, identity) {
                return
            }
        }

        identities.Add(identity)
        types.Add(candidateType)
    }

    static func ValidateTypeParameter(name: string, parameterType: Type) {
        if name == null || name.Length == 0 || parameterType == null || !parameterType.IsGenericParameter || parameterType.Name != name {
            throw new InvalidOperationException("Columnar type-parameter facts must map each non-empty name to its exact generic parameter handle.")
        }
    }

    func IsBlocked(name: string): bool {
        return LiftedLocals.ContainsKey(name) || BoxedCaptures.ContainsKey(name) || CapturedInstanceFields.ContainsKey(name) || ContainsName(liftedNames, name) || ContainsName(boxedNames, name) || ContainsName(enclosingNames, name)
    }

    func IsCallable(name: string): bool {
        return (ContainsName(declaredCallableNames, name) && !IsSiblingBlockedByMemberBinding(name)) || ContainsName(visibleLocalCallableNames, name)
    }

    // A visible local function stays on the legacy delegate/closure tier; direct-call planning
    // never owns it and must decline so the mechanical host can plan it.
    func IsVisibleLocalCallable(name: string): bool {
        return ContainsName(visibleLocalCallableNames, name)
    }

    // A top-level sibling function with routed plannable facts. Only these participate in the
    // direct-call planner's sibling-ownership path. When a name collides with an enclosing member,
    // preserve the analyzer's provisional member binding after the NL209 diagnostic.
    func HasSiblingCallable(name: string): bool {
        return SiblingCallables.ContainsKey(name) && !IsSiblingBlockedByMemberBinding(name)
    }

    // THE ONE READ OF A SIBLING'S FACTS BY NAME. Every owner that selects a sibling for a bare callee
    // asks here rather than indexing `SiblingCallables`, so a colliding sibling stays unavailable to
    // all provisional member-binding paths at once.
    //
    // AN OVERLOADED NAME ANSWERS ONLY FOR A CALL SITE. Which declaration `w(1)` calls is the analyzer's
    // decision at that callee, so the caller passes the callee's source offset and the facts are the
    // selected declaration's. Without an offset — or for a site the analyzer bound nothing at — an
    // overloaded name has no facts, and the owner yields rather than planning the first declaration.
    func TryGetSiblingCallable(name: string, out facts: ColumnarSiblingCallFacts?): bool {
        return TryGetSiblingCallableAt(name, -1, out facts)
    }

    func TryGetSiblingCallableAt(name: string, calleeOffset: int, out facts: ColumnarSiblingCallFacts?): bool {
        facts = null
        if !SiblingCallables.TryGetValue(name, out facts) || IsSiblingBlockedByMemberBinding(name) || facts == null {
            facts = null
            return false
        }

        selector := facts.OverloadSelector
        if selector == null {
            return true
        }

        selectedFacts: ColumnarSiblingCallFacts? = null
        if calleeOffset < 0 || !selector.TrySelect(SiblingSourceOffset + calleeOffset, out selectedFacts) || selectedFacts == null {
            facts = null
            return false
        }

        facts = selectedFacts
        return true
    }

    // The primary facts carrying the full overload group (`Overloads`), used by receiver-style
    // overload ranking when no analyzer call-site binding was recorded.
    func TryGetSiblingCallableGroup(name: string, out primary: ColumnarSiblingCallFacts?): bool {
        primary = null
        if !SiblingCallables.TryGetValue(name, out primary) || IsSiblingBlockedByMemberBinding(name) || primary == null {
            primary = null
            return false
        }
        return true
    }

    // Preserve the analyzer's provisional member binding after its NL209 name-collision check.
    // `EnclosingTypeDefinition` is the anchor rather than `CurrentInstance`, because static members
    // take part in the same collision check as instance members.
    func IsSiblingBlockedByMemberBinding(name: string): bool {
        return ColumnarProvisionalMemberBinding.HasEnclosingMember(EnclosingTypeDefinition, name)
    }

    // A value binding of the same name shadows the sibling. The mechanical host's bare-call arm
    // matches exactly this set (locals, parameters, lifted locals, boxed captures) before it emits
    // a delegate invoke or reports the ambiguous method/value collision, so the direct-call planner
    // must yield the whole subtree for that legacy handling.
    func IsSiblingShadowedByValue(name: string): bool {
        return Locals.ContainsKey(name) || PlanLocals.ContainsKey(name) || ParameterOrdinals.ContainsKey(name) || LiftedLocals.ContainsKey(name) || BoxedCaptures.ContainsKey(name)
    }

    // 015-B6 — EVERY NAME A BODY'S OWN CODE CAN SEE, INCLUDING THE ONES THE PLAN ITSELF DECLARED. This
    // is the N# counterpart of the emitter's `IsVisibleBindingName`, with the plan-local tier added:
    // the statement loop asks it before it declares a `:=`, because re-binding a visible name is the
    // pipeline's NL316 and the driver must decline rather than shadow.
    func IsVisibleBindingName(name: string): bool {
        return Locals.ContainsKey(name) || PlanLocals.ContainsKey(name) || ParameterOrdinals.ContainsKey(name) || LiftedLocals.ContainsKey(name) || BoxedCaptures.ContainsKey(name) || ContainsName(enclosingNames, name)
    }

    func TypeParameterCount(): int {
        return typeParameters.Count
    }

    func TypeParameterMap(): object {
        return typeParameters
    }

    // Drops every planning memo unless it was recorded against this node table, this source text and
    // the binding facts as they stand now. It runs on every memo read, so the comparison allocates
    // nothing unless the memos really are dropped.
    func ScopePlanningMemos(nodes: ColumnarNodeTable, source: string) {
        stamp := memoStamp
        if stamp != null && stamp.Matches(this, nodes, source) {
            return
        }
        ValueTypeDiscoveryMemo.Clear()
        RuntimeInstanceSelectionMemo.Clear()
        PrimitiveBinaryAdmissionMemo.Clear()
        memoStamp = new ColumnarPlanningMemoStamp(this, nodes, source)
    }

    // Publish one plan-declared local. The pool index and the value type are the plan's own facts; the
    // name is the source binding. Refusing an overlap here rather than overwriting is deliberate — a
    // second binding of a visible name is a DRIVER defect, not a shadowing rule to model.
    func DeclarePlanLocal(name: string, index: int, valueType: Type) {
        if name == null || name.Length == 0 || index < 0 || valueType == null {
            throw new InvalidOperationException("A plan-declared local requires a non-empty name, a pool index and a value type.")
        }
        if IsVisibleBindingName(name) {
            throw new InvalidOperationException("A plan-declared local cannot rebind a name the body can already see.")
        }
        PlanLocals[name] = (Index: index, ValueType: valueType)
    }

    // 015-B8 — THE LOCAL VOCABULARY A TYPE-DISCOVERY SCRATCH CARRIES, INDEXED BY THE ENCLOSING PLAN'S POOL
    // INDEX. A scratch plan discovers an expression's type by appending it into a fresh plan; when that
    // expression reads one of these names, the sole identifier owner appends `ldloc <Index>`, so the
    // scratch must be able to REPRESENT that index and its type. It never stores into the slot and never
    // replays it — see `ColumnarCodePlan.EnablePlanLocalMirror`.
    //
    // The array is sized by the HIGHEST published index rather than by the entry count, so it is indexable
    // by pool index directly. A gap can only exist if some slot was declared without publishing a name,
    // and no name can reach an unpublished slot — nothing can spell it — so the filler type is
    // unreferenceable by construction and the mirror rule exempts it from the all-used check.
    //
    // EMPTY ON EVERY PATH BUT THE METHOD-BODY DOOR: `DeclarePlanLocal` above has exactly one production
    // caller, so every schema-v3 expression path arms a zero-length vocabulary and declares no mirror at
    // all.
    func PlanLocalMirrorTypes(): Type[] {
        highest := -1
        for pair in PlanLocals {
            entry := pair.Value
            index := entry.Item1
            if index > highest {
                highest = index
            }
        }
        vocabulary := new Type[](highest + 1)
        i := 0
        while i < vocabulary.Length {
            vocabulary[i] = typeof(int)
            i = i + 1
        }
        for pair in PlanLocals {
            slot := pair.Value
            slotIndex := slot.Item1
            vocabulary[slotIndex] = slot.Item2
        }
        return vocabulary
    }

    func HasParameterOrdinal(ordinal: int): bool {
        for pair in ParameterOrdinals {
            if pair.Value == ordinal {
                return true
            }
        }

        return false
    }

    func IsValueBinding(name: string): bool {
        return Locals.ContainsKey(name) || PlanLocals.ContainsKey(name) || ParameterOrdinals.ContainsKey(name) || ParameterTypes.ContainsKey(name) || IsBlocked(name) || HasCurrentInstanceValue(name) || HasEnclosingStaticValue(name)
    }

    // A STATIC MEMBER OF THE ENCLOSING TYPE IS A VALUE, EXACTLY AS AN INSTANCE MEMBER IS.
    //
    // `HasCurrentInstanceValue` above answers the same question for an instance member, and its
    // absence for statics is what made `Entries.Add(name)` — inside the type that declares
    // `static Entries: List<string>` — read as a call on a TYPE named `Entries`: the static-syntax
    // test found no value binding, no type of that name existed, and the whole statement declined,
    // while the bare `Entries` read and `local := Entries` then `local.Add(name)` both emitted.
    //
    // The anchor is `EnclosingTypeDefinition` rather than `CurrentInstance` for the reason that field
    // exists: a static member belongs to the TYPE, so it is a value in every body the type owns —
    // static methods, instance methods and accessors alike.
    func HasEnclosingStaticValue(name: string): bool {
        if EnclosingTypeDefinition == null {
            return false
        }

        staticField: FieldBuilder? = null
        if ColumnarSourceMemberChainResolver.TryFindStaticFieldOnChain(EnclosingTypeDefinition, name, out staticField) {
            return true
        }

        staticProperty: ColumnarPropertyDef? = null
        if ColumnarSourceMemberChainResolver.TryFindStaticPropertyOnChain(EnclosingTypeDefinition, name, out staticProperty) {
            return true
        }

        // And the static surface an EXTERNAL base declares: inside `class Mine: Registry`, where
        // `Registry` is a referenced assembly's, `Names.Add(x)` is a call on `Registry.Names`.
        inheritedField: FieldInfo? = null
        inheritedGetter: MethodInfo? = null
        inheritedType: Type? = null
        return ColumnarInheritedExternalBase.TryResolveStaticMember(EnclosingTypeDefinition, name, out inheritedField, out inheritedGetter, out inheritedType)
    }

    func HasCurrentInstanceValue(name: string): bool {
        if CurrentInstance == null {
            return false
        }

        field: FieldInfo? = null
        declaringType := typeof(object)
        if ColumnarCurrentInstanceFacts.TryFindField(CurrentInstance, name, out field, out declaringType) {
            return true
        }

        getter: MethodInfo? = null
        propertyType := typeof(object)
        if ColumnarCurrentInstanceFacts.TryFindProperty(CurrentInstance, name, out getter, out propertyType, out declaringType) {
            return true
        }

        // A MEMBER INHERITED FROM A BASE THIS COMPILATION DID NOT WRITE IS A VALUE OF THIS INSTANCE,
        // and saying otherwise is how `Count.ToString()` inside `class Names: List<string>` was read
        // as a call on a TYPE named `Count`. That reading is what the static-syntax test above this
        // answer decides, so the bare `Count` resolved as a value everywhere EXCEPT in receiver
        // position, where it declined as an unresolvable static owner.
        if !CurrentInstance.IsReference {
            return false
        }

        inheritedBase := ColumnarInheritedExternalBase.Resolve(CurrentInstance.SourceDefinition, CurrentInstance.ExactType)
        if inheritedBase == null {
            return false
        }

        inheritedSelection := ColumnarRuntimeInstanceMemberSelection.Empty()
        return ColumnarRuntimeInstanceMemberResolver.TrySelect(inheritedBase, name, true, out inheritedSelection)
    }

    // A set built on ordinal string equality answers the same question in constant time; the
    // emitter hands one in for a body's sibling names (`ColumnarSiblingViewProjections.NamesFor`),
    // which hold every free function the body's file can see.
    static func ContainsName(values: IEnumerable<string>, name: string): bool {
        names := values as HashSet<string>
        if names != null && (Object.ReferenceEquals(names.Comparer, StringComparer.Ordinal) || Object.ReferenceEquals(names.Comparer, EqualityComparer<string>.Default)) {
            return names.Contains(name)
        }

        for value in values {
            if String.Equals(value, name, StringComparison.Ordinal) {
                return true
            }
        }

        return false
    }
}

// One recorded answer of `ColumnarDirectCallPlanner.TryGetPlannableValueType`.
sealed class ColumnarValueTypeDiscovery {
    Planned: bool
    ResultType: Type
    Ownership: ColumnarDirectCallOwnership
    // Whether a scratch may load a typed stand-in for this node instead of appending it again (see
    // `ColumnarDirectCallPlanner.TryGetDiscoveredValueType`).
    StandsIn: bool

    constructor(planned: bool, resultType: Type, ownership: ColumnarDirectCallOwnership, standsIn: bool) {
        Planned = planned
        ResultType = resultType
        Ownership = ownership
        StandsIn = standsIn
    }
}

// One recorded normal-form instance selection (the plain resolver's answer and the answer after
// generic candidates are ranked in), with the exact receiver and argument types it was
// selected for: a lookup under any other types is a miss.
sealed class ColumnarRuntimeInstanceSelectionMemoEntry {
    ReceiverType: Type
    MemberName: string
    ArgumentTypes: Type[]
    RuntimeCandidates: MethodInfo[]
    OrdinarySelection: ColumnarOrdinaryRuntimeDirectCallSelection
    Selection: ColumnarOrdinaryRuntimeDirectCallSelection

    constructor(receiverType: Type, memberName: string, argumentTypes: Type[], runtimeCandidates: MethodInfo[], ordinarySelection: ColumnarOrdinaryRuntimeDirectCallSelection, selection: ColumnarOrdinaryRuntimeDirectCallSelection) {
        ReceiverType = receiverType
        MemberName = memberName
        argumentCopy := new Type[](argumentTypes.Length)
        i := 0
        while i < argumentTypes.Length {
            argumentCopy[i] = argumentTypes[i]
            i = i + 1
        }
        ArgumentTypes = argumentCopy
        RuntimeCandidates = runtimeCandidates
        OrdinarySelection = ordinarySelection
        Selection = selection
    }

    func Matches(receiverType: Type, memberName: string, argumentTypes: Type[]): bool {
        if !Object.ReferenceEquals(ReceiverType, receiverType) || MemberName != memberName || ArgumentTypes.Length != argumentTypes.Length {
            return false
        }
        i := 0
        while i < argumentTypes.Length {
            if !Object.ReferenceEquals(ArgumentTypes[i], argumentTypes[i]) {
                return false
            }
            i = i + 1
        }
        return true
    }
}

// THE BINDING FACTS A PLANNING MEMO WAS RECORDED AGAINST. Every map a planning answer can read is held
// by identity, so a map swapped for another shows, and by size, because the maps only grow or shrink
// while a body is planned (a declared local, a captured name); the views and scope flags are held as
// they are. Identity is reference identity, not a hash, so two different states never compare equal.
sealed class ColumnarPlanningMemoStamp {
    Nodes: ColumnarNodeTable
    NodeRevision: int
    Source: string
    Maps: object?[]
    Counts: int[]
    Flags: int

    constructor(bindings: ColumnarFragmentBindings, nodes: ColumnarNodeTable, source: string) {
        Nodes = nodes
        NodeRevision = nodes.ChildRevision
        Source = source
        Maps = MapsOf(bindings)
        Counts = CountsOf(bindings)
        Flags = FlagsOf(bindings)
    }

    func Matches(bindings: ColumnarFragmentBindings, nodes: ColumnarNodeTable, source: string): bool {
        if !Object.ReferenceEquals(Nodes, nodes) || NodeRevision != nodes.ChildRevision || !Object.ReferenceEquals(Source, source) || Flags != FlagsOf(bindings) {
            return false
        }
        return Counts[0] == bindings.ParameterOrdinals.Count &&
            Counts[1] == bindings.ParameterTypes.Count &&
            Counts[2] == bindings.Locals.Count &&
            Counts[3] == bindings.PlanLocals.Count &&
            Counts[4] == bindings.LiftedLocals.Count &&
            Counts[5] == bindings.BoxedCaptures.Count &&
            Counts[6] == bindings.CapturedInstanceFields.Count &&
            Counts[7] == bindings.ReceiverMembers.Count &&
            Counts[8] == bindings.TypeParameterCount() &&
            Counts[9] == bindings.TupleNames.Count &&
            Counts[10] == bindings.LabeledTypes.Count &&
            Counts[11] == bindings.SiblingCallables.Count &&
            Counts[12] == bindings.ExactSourceTypes.Count &&
            Counts[13] == bindings.Enums.Count &&
            Object.ReferenceEquals(Maps[0], bindings.ParameterOrdinals) &&
            Object.ReferenceEquals(Maps[1], bindings.ParameterTypes) &&
            Object.ReferenceEquals(Maps[2], bindings.Locals) &&
            Object.ReferenceEquals(Maps[3], bindings.PlanLocals) &&
            Object.ReferenceEquals(Maps[4], bindings.LiftedLocals) &&
            Object.ReferenceEquals(Maps[5], bindings.BoxedCaptures) &&
            Object.ReferenceEquals(Maps[6], bindings.CapturedInstanceFields) &&
            Object.ReferenceEquals(Maps[7], bindings.ReceiverMembers) &&
            Object.ReferenceEquals(Maps[8], bindings.TupleNames) &&
            Object.ReferenceEquals(Maps[9], bindings.LabeledTypes) &&
            Object.ReferenceEquals(Maps[10], bindings.SiblingCallables) &&
            Object.ReferenceEquals(Maps[11], bindings.ExactSourceTypes) &&
            Object.ReferenceEquals(Maps[12], (object)bindings.SourceTypeDefinitions) &&
            Object.ReferenceEquals(Maps[13], (object)bindings.SourceUnionDefinitions) &&
            Object.ReferenceEquals(Maps[14], bindings.CapturedReceiverField) &&
            Object.ReferenceEquals(Maps[15], bindings.CurrentInstance) &&
            Object.ReferenceEquals(Maps[16], bindings.EnclosingTypeDefinition) &&
            Object.ReferenceEquals(Maps[17], bindings.TypeParameterMap()) &&
            Object.ReferenceEquals(Maps[18], bindings.Enums) &&
            Object.ReferenceEquals(Maps[19], bindings.StructuralTypeReferences) &&
            Object.ReferenceEquals(Maps[20], bindings.IteratorMoveNextEmitter) &&
            Object.ReferenceEquals(Maps[21], bindings.SemanticModel) &&
            Object.ReferenceEquals(Maps[22], (object)bindings.GenericInterfaceConstraints) &&
            Counts[14] == bindings.GenericInterfaceConstraints.Count
    }

    static func MapsOf(bindings: ColumnarFragmentBindings): object?[] {
        maps := new object?[](23)
        maps[0] = bindings.ParameterOrdinals
        maps[1] = bindings.ParameterTypes
        maps[2] = bindings.Locals
        maps[3] = bindings.PlanLocals
        maps[4] = bindings.LiftedLocals
        maps[5] = bindings.BoxedCaptures
        maps[6] = bindings.CapturedInstanceFields
        maps[7] = bindings.ReceiverMembers
        maps[8] = bindings.TupleNames
        maps[9] = bindings.LabeledTypes
        maps[10] = bindings.SiblingCallables
        maps[11] = bindings.ExactSourceTypes
        maps[12] = bindings.SourceTypeDefinitions
        maps[13] = bindings.SourceUnionDefinitions
        maps[14] = bindings.CapturedReceiverField
        maps[15] = bindings.CurrentInstance
        maps[16] = bindings.EnclosingTypeDefinition
        maps[17] = bindings.TypeParameterMap()
        maps[18] = bindings.Enums
        maps[19] = bindings.StructuralTypeReferences
        maps[20] = bindings.IteratorMoveNextEmitter
        maps[21] = bindings.SemanticModel
        maps[22] = bindings.GenericInterfaceConstraints
        return maps
    }

    static func CountsOf(bindings: ColumnarFragmentBindings): int[] {
        counts := new int[](15)
        counts[0] = bindings.ParameterOrdinals.Count
        counts[1] = bindings.ParameterTypes.Count
        counts[2] = bindings.Locals.Count
        counts[3] = bindings.PlanLocals.Count
        counts[4] = bindings.LiftedLocals.Count
        counts[5] = bindings.BoxedCaptures.Count
        counts[6] = bindings.CapturedInstanceFields.Count
        counts[7] = bindings.ReceiverMembers.Count
        counts[8] = bindings.TypeParameterCount()
        counts[9] = bindings.TupleNames.Count
        counts[10] = bindings.LabeledTypes.Count
        counts[11] = bindings.SiblingCallables.Count
        counts[12] = bindings.ExactSourceTypes.Count
        counts[13] = bindings.Enums.Count
        counts[14] = bindings.GenericInterfaceConstraints.Count
        return counts
    }

    static func FlagsOf(bindings: ColumnarFragmentBindings): int {
        flags := 0
        if bindings.ThisIsCapturedReceiver {
            flags = flags + 1
        }
        if bindings.OverflowCheckingEnabled {
            flags = flags + 2
        }
        return flags
    }
}
