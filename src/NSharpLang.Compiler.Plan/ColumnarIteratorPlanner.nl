namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.IO
import System.Reflection
import System.Reflection.Emit
import System.Text
import NSharpLang.Compiler
import NSharpLang.Compiler.Ast


// Sub-slice 3a: the DECISION layer of iterator state machines (`func*` and `async func*`). This planner
// owns every structural decision — element type, field layout, state numbering, member/override identities,
// dispatch shape, and the precise decline classification for shapes it cannot lower. It produces FACTS
// only; sub-slice 3b builds each member body as a schema-4 code plan against exactly these facts, and the
// C# emitter host defines and resolves handles while this N# owner applies each override at that member's
// existing attachment point.
//
// State numbering: 0 = initial (ready to start), 1..N = resume points (one per `yield return` in a sync
// iterator, or per `yield return`/`await` in an async iterator), -1 = running, -2 = done. Field layout:
// state, current, a captured instance receiver when present, captured parameters in signature order, then
// hoisted locals in first declaration order. Async machines append awaiter and completion fields.
class ColumnarIteratorOverrideDeclaration {
    MemberOrdinal: int
    DeclarationIdentity: string
    LookupName: string
    TargetKind: ColumnarIteratorOverrideTargetKind
    ResolvedTarget: MethodInfo?
    ResolvedBinding: ColumnarIteratorMemberBinding?

    constructor(memberOrdinal: int, declarationIdentity: string, lookupName: string, targetKind: ColumnarIteratorOverrideTargetKind) {
        if memberOrdinal < 0 || declarationIdentity == null || declarationIdentity.Length == 0 || lookupName == null || lookupName.Length == 0 {
            throw new InvalidOperationException("Iterator method-override declaration facts are invalid.")
        }

        MemberOrdinal = memberOrdinal
        DeclarationIdentity = declarationIdentity
        LookupName = lookupName
        TargetKind = targetKind
        ResolvedTarget = null
        ResolvedBinding = null
    }

    func Apply(context: ColumnarIteratorOverrideContext, owner: TypeBuilder, body: MethodBuilder) {
        binding := new ColumnarIteratorMemberBinding(TargetKind, LookupName, context)
        target := binding.ValidatedTarget(context.StructuralTypeReferences)
        if owner == null || body == null || target == null {
            throw new InvalidOperationException("Iterator method-override handles cannot be null.")
        }

        ResolvedBinding = binding
        ResolvedTarget = target
        owner.DefineMethodOverride(body, target)
    }
}

class ColumnarIteratorShape {
    Supported: bool
    DeclineSite: string
    DeclineMessage: string
    TypeName: string
    ElementCanonical: string
    YieldReturnCount: int
    InitialState: int
    RunningState: int
    DoneState: int
    FieldCount: int
    FieldNames: string[]
    FieldCanonicals: string[]
    FieldRoles: int[]
    // Locals proven dead before every suspension stay in the MoveNext frame instead of becoming fields.
    StackLocalNames: string[]
    MemberCount: int
    MemberNames: string[]
    MemberSignatures: string[]
    MemberOverrideRows: ColumnarIteratorOverrideDeclaration[]
    // Async-iterator classification facts (`async func*` returning IAsyncEnumerable<T>). IsAsync marks a
    // shape produced by the async classification path; AwaitResumeCount is the number of `await` suspension
    // points in the body. Each await, like each `yield return`, is a resume state — the state machine
    // resumes at its await-resume label after the awaited operation completes. The async state-machine
    // member surface (MoveNextAsync/DisposeAsync/GetAsyncEnumerator) and the awaiter/builder fields are the
    // async EMISSION slice; the classification here computes element type and resume counts only.
    IsAsync: bool
    AwaitResumeCount: int
    // Ordinary `async` functions share the await/spill/protected-region planner with async iterators,
    // but complete through an AsyncTaskMethodBuilder instead of publishing sequence values.
    IsAsyncTaskMethod: bool
    // Protected-region facts, carried from classification to emission (see `ColumnarIteratorWalkState`).
    // `ResumeRegions` is indexed by resume state (1..YieldReturnCount); index 0 is unused.
    TryRegionCount: int
    TryRegionParents: int[]
    ResumeRegions: int[]
    LoopCaptureNames: string[]

    constructor(supported: bool, declineSite: string, declineMessage: string, typeName: string, elementCanonical: string, yieldReturnCount: int, fieldCount: int, fieldNames: string[], fieldCanonicals: string[], fieldRoles: int[], memberCount: int, memberNames: string[], memberSignatures: string[], memberOverrideRows: ColumnarIteratorOverrideDeclaration[], isAsync: bool, awaitResumeCount: int, isAsyncTaskMethod: bool = false) {
        Supported = supported
        DeclineSite = declineSite
        DeclineMessage = declineMessage
        TypeName = typeName
        ElementCanonical = elementCanonical
        YieldReturnCount = yieldReturnCount
        InitialState = 0
        RunningState = -1
        DoneState = -2
        FieldCount = fieldCount
        FieldNames = fieldNames
        FieldCanonicals = fieldCanonicals
        FieldRoles = fieldRoles
        StackLocalNames = new string[](0)
        MemberCount = memberCount
        MemberNames = memberNames
        MemberSignatures = memberSignatures
        MemberOverrideRows = memberOverrideRows
        IsAsync = isAsync
        AwaitResumeCount = awaitResumeCount
        IsAsyncTaskMethod = isAsyncTaskMethod
        TryRegionCount = 0
        TryRegionParents = new int[](0)
        ResumeRegions = new int[](0)
        LoopCaptureNames = new string[](0)
    }

    // The innermost protected region resume state `state` suspends inside, or -1 when it suspends in
    // unprotected code. A shape with no regions answers -1 for every state without carrying a table.
    func ResumeRegionOf(state: int): int {
        if state < 0 || state >= ResumeRegions.Length {
            return 0 - 1
        }
        return ResumeRegions[state]
    }
}

// Mutable accumulator for the single forward body walk.
class ColumnarIteratorWalkState {
    YieldReturnCount: int
    AwaitCount: int
    // Spill fields needed by expression-level awaits. The emission walk increments this in the same
    // pre-order as classification, so both passes refer to the same generated field identities.
    SpillCount: int
    // THE SHARED SUSPENSION COUNTER, and the index `ResumeRegions` is keyed by. A synchronous
    // generator suspends only at a `yield return`, so this equals `YieldReturnCount` there; an
    // async one interleaves `yield` and `await` in walk order and numbers them with ONE counter,
    // exactly as the emission walk's `NextResume` does. Keying the region table by the yield count
    // alone recorded the wrong region for every suspension after the first await.
    ResumeCount: int
    // True while classifying an `async func*`: `await` expressions are then legal suspension points
    // (each counts an await-resume state); in a synchronous iterator an `await` declines.
    IsAsync: bool
    IsAsyncMethod: bool
    ForInCount: int
    EnumeratorCount: int
    // The `await foreach` enumerators, counted apart from the synchronous ones. They are released by
    // their own hoisted handler (an awaited `DisposeAsync()`), not by the machine's blanket
    // synchronous disposal, so they take a plain hoisted-local slot rather than the enumerator role.
    AsyncEnumeratorCount: int
    CatchCount: int
    // The `using` statements whose resource is UNBOUND (`using e { … }`). A state machine's bindings
    // are FIELDS, so even a resource nobody named needs one to be read from in the handler — and the
    // two walks number those fields in the same walk order, exactly as they number try regions.
    UsingResourceCount: int
    // PROTECTED-REGION FACTS. Every `try` in the body is one region; ordinals are assigned in walk
    // order and the emission walk assigns exactly the same ones, so the two passes agree on which
    // region a resume state suspends inside. `TryRegionParents[k]` is the enclosing region (-1 at
    // the top level) and `ResumeRegions[s]` is the innermost region resume state `s` suspends in
    // (-1 when that `yield return` is not inside any `try`). The dispatch needs this because a
    // branch INTO a protected region is illegal IL: a state suspended inside a region is reached by
    // branching to the region's entry, re-entering the `try`, and dispatching again inside it.
    TryRegionCount: int
    TryRegionParents: int[]
    ResumeRegions: int[]
    CurrentRegion: int
    LocalCount: int
    LocalNames: string[]
    LocalCanonicals: string[]
    LocalRoles: int[]
    SourceLocalBindings: bool[]
    LocalDeclarationEnds: int[]
    StackLocalNames: string[]
    StackLocalCount: int
    // The LOOP NESTING each hoisted local was declared at. Every local in a generator body lives in
    // ONE field of the machine, so a local declared inside a loop is the SAME storage on every
    // iteration. That is invisible until something captures it: a lambda created inside the loop
    // would see whatever the last iteration left, where the language promises a fresh binding per
    // iteration. The depth is what tells those two cases apart.
    LocalLoopDepths: int[]
    LoopCaptureCount: int
    LoopCaptureNames: string[]
    LoopDepth: int
    Declined: bool
    DeclineSite: string
    DeclineMessage: string
    ParamNames: string[]
    ParamCanonicals: string[]
    TypeParamNames: string[]
    // Enclosing-type member facts (instance iterators only; empty otherwise): every instance field the
    // body can name and the callable public methods of the receiver's type.
    MemberFieldNames: string[]
    MemberFieldCanonicals: string[]

    constructor(capacity: int, paramNames: string[], paramCanonicals: string[], typeParamNames: string[], memberFieldNames: string[], memberFieldCanonicals: string[], isAsync: bool) {
        YieldReturnCount = 0
        AwaitCount = 0
        SpillCount = 0
        ResumeCount = 0
        IsAsync = isAsync
        IsAsyncMethod = false
        ForInCount = 0
        EnumeratorCount = 0
        AsyncEnumeratorCount = 0
        CatchCount = 0
        UsingResourceCount = 0
        TryRegionCount = 0
        TryRegionParents = new int[](capacity)
        ResumeRegions = new int[](capacity)
        CurrentRegion = 0 - 1
        LocalCount = 0
        LocalNames = new string[](capacity)
        LocalCanonicals = new string[](capacity)
        LocalRoles = new int[](capacity)
        SourceLocalBindings = new bool[](capacity)
        LocalDeclarationEnds = new int[](capacity)
        StackLocalNames = new string[](capacity)
        StackLocalCount = 0
        LocalLoopDepths = new int[](capacity)
        LoopCaptureCount = 0
        LoopCaptureNames = new string[](capacity)
        LoopDepth = 0
        Declined = false
        DeclineSite = ""
        DeclineMessage = ""
        ParamNames = paramNames
        ParamCanonicals = paramCanonicals
        TypeParamNames = typeParamNames
        MemberFieldNames = memberFieldNames
        MemberFieldCanonicals = memberFieldCanonicals
    }

    func Decline(site: string, message: string) {
        if !Declined {
            Declined = true
            DeclineSite = site
            DeclineMessage = message
        }
    }

    // The canonical type of a bound identifier: a parameter, or a local already declared earlier in the
    // walk. Returns "" when the name is unknown.
    func LookupCanonical(name: string): string {
        i := 0
        while i < ParamNames.Length {
            if ParamNames[i] == name {
                return ParamCanonicals[i]
            }
            i = i + 1
        }
        i = 0
        while i < LocalCount {
            if LocalNames[i] == name {
                return LocalCanonicals[i]
            }
            i = i + 1
        }
        return ""
    }

    // The canonical of an enclosing-type FIELD (instance mode); "" when unknown.
    func LookupMemberFieldCanonical(name: string): string {
        i := 0
        while i < MemberFieldNames.Length {
            if MemberFieldNames[i] == name {
                return MemberFieldCanonicals[i]
            }
            i = i + 1
        }
        return ""
    }

    // Read resolution: parameters and locals first, then enclosing-type fields.
    func LookupReadCanonical(name: string): string {
        bound := LookupCanonical(name)
        if bound != "" {
            return bound
        }
        return LookupMemberFieldCanonical(name)
    }

    // The loop nesting the hoisted local `name` was declared at, or -1 when the name is not a
    // hoisted local at all (a parameter, an enclosing member, an unknown).
    func LocalLoopDepthOf(name: string): int {
        i := 0
        while i < LocalCount {
            if LocalNames[i] == name {
                return LocalLoopDepths[i]
            }
            i = i + 1
        }
        return 0 - 1
    }

    func RecordLoopCapture(name: string) {
        i := 0
        while i < LoopCaptureCount {
            if LoopCaptureNames[i] == name {
                return
            }
            i = i + 1
        }
        LoopCaptureNames[LoopCaptureCount] = name
        LoopCaptureCount = LoopCaptureCount + 1
    }

    func NameIsTypeParameter(name: string): bool {
        for typeParamName2 in TypeParamNames {
            if typeParamName2 == name {
                return true
            }
        }
        return false
    }

    func AddLocal(name: string, canonical: string) {
        AddHoistedLocal(name, canonical, ColumnarIteratorPlanner.HoistedLocalFieldRole())
    }

    func AddSourceLocal(name: string, canonical: string, declarationEnd: int) {
        AddLocal(name, canonical)
        if Declined {
            return
        }
        index := 0
        while index < LocalCount {
            if LocalNames[index] == name {
                SourceLocalBindings[index] = true
                if LocalDeclarationEnds[index] == 0 || declarationEnd < LocalDeclarationEnds[index] {
                    LocalDeclarationEnds[index] = declarationEnd
                }
                return
            }
            index += 1
        }
    }

    func IsStackLocal(name: string): bool {
        index := 0
        while index < StackLocalCount {
            if StackLocalNames[index] == name {
                return true
            }
            index += 1
        }
        return false
    }

    func HoistedLocalCount(): int {
        return LocalCount - StackLocalCount
    }

    func AddHoistedLocal(name: string, canonical: string, role: int) {
        // A local that re-declares a parameter name collides with its captured field.
        for paramName2 in ParamNames {
            if paramName2 == name {
                Decline("emit.iterator.unsupported-shape", "a hoisted local shadows an existing binding ('" + name + "'); this shape is not yet lowered")
                return
            }
        }
        l := 0
        while l < LocalCount {
            if LocalNames[l] == name {
                // A SAME-TYPED re-declaration (disjoint if/else branches both declaring `value := ...`,
                // as the covered Range shape does) reuses the hoisted slot — each declaration writes the
                // field before any use in its own scope, exactly like release-codegen slot sharing. A
                // re-declaration at a DIFFERENT type cannot share a CLR field.
                if LocalCanonicals[l] == canonical && LocalRoles[l] == role {
                    return
                }
                Decline("emit.iterator.unsupported-shape", "a hoisted local shadows an existing binding ('" + name + "'); this shape is not yet lowered")
                return
            }
            l = l + 1
        }
        LocalNames[LocalCount] = name
        LocalCanonicals[LocalCount] = canonical
        LocalRoles[LocalCount] = role
        LocalLoopDepths[LocalCount] = LoopDepth
        LocalCount = LocalCount + 1
    }
}

class ColumnarIteratorPlanner {

    // Canonicalize a resolved runtime type at the plan layer, where the semantic type resolver owns
    // the source/runtime identity bridge. Emitters consume the canonical rather than rebuilding it
    // from CLR names.
    static func TryBuildRuntimeTypeCanonical(typeResolution: ColumnarSemanticTypeResolution, valueType: Type, out canonical: string): bool {
        canonical = ""
        if typeResolution == null || valueType == null {
            return false
        }
        return typeResolution.Structs.Resolver.TryBuildValidationArgumentCanonical(valueType, out canonical)
    }

    static func InitialState(): int {
        return 0
    }
    static func RunningState(): int {
        return -1
    }
    static func DoneState(): int {
        return -2
    }

    static func StateFieldRole(): int {
        return 0
    }
    static func CurrentFieldRole(): int {
        return 1
    }
    static func CapturedParameterFieldRole(): int {
        return 2
    }
    static func HoistedLocalFieldRole(): int {
        return 3
    }
    static func HoistedEnumeratorFieldRole(): int {
        return 4
    }
    // Async-machine roles: one hoisted TaskAwaiter per await site (role 5, `<>__awaiter{k}` in walk
    // order), the per-pending-call TaskCompletionSource<bool> promise (role 6), the synchronous-step
    // result flag (role 7), and the re-drive Action the suspension path registers (role 8).
    static func AwaiterFieldRole(): int {
        return 5
    }
    static func PromiseFieldRole(): int {
        return 6
    }
    static func ResultFieldRole(): int {
        return 7
    }
    static func ContinuationFieldRole(): int {
        return 8
    }
    // The dispose-mode flag (role 9, `<>__disposing`): present only on a machine that can suspend
    // inside a protected region. `Dispose` sets it and drives `MoveNext` once, so the machine resumes
    // where it suspended, immediately leaves the region, and the runtime runs every `finally` it was
    // standing inside — the same discipline the C# compiler uses for an async iterator.
    static func DisposeModeFieldRole(): int {
        return 9
    }
    static func LoopCaptureBoxFieldRole(): int {
        return 10
    }
    static func AsyncResultFieldRole(): int {
        return 11
    }
    static func AsyncBuilderFieldRole(): int {
        return 12
    }

    // A closure box captured by an async lambda is copied into the lambda's state machine so the
    // resumed body continues to share storage with the closure and every other capture of it.
    static func AsyncClosureBoxFieldRole(): int {
        return 13
    }

    static func AsyncClosureBoxFieldName(captureName: string): string {
        return "<>__asyncClosureBox_" + captureName
    }

    static func AsyncClosureBoxCaptureName(fieldName: string): string {
        prefix := "<>__asyncClosureBox_"
        if fieldName == null || !fieldName.StartsWith(prefix, StringComparison.Ordinal) {
            return ""
        }
        return fieldName.Substring(prefix.Length)
    }

    // Keep the builder as the final shape field because task-machine realization uses that layout
    // contract. Hidden closure boxes are inserted immediately before it.
    static func AppendAsyncClosureBoxFields(shape: ColumnarIteratorShape, captureNames: string[], captureCanonicals: string[]) {
        if shape == null || captureNames == null || captureCanonicals == null || captureNames.Length != captureCanonicals.Length || captureNames.Length == 0 {
            return
        }
        oldCount := shape.FieldCount
        newCount := oldCount + captureNames.Length
        names := new string[](newCount)
        canonicals := new string[](newCount)
        roles := new int[](newCount)
        insertionIndex := oldCount - 1
        i := 0
        while i < insertionIndex {
            names[i] = shape.FieldNames[i]
            canonicals[i] = shape.FieldCanonicals[i]
            roles[i] = shape.FieldRoles[i]
            i += 1
        }
        capture := 0
        while capture < captureNames.Length {
            names[insertionIndex + capture] = AsyncClosureBoxFieldName(captureNames[capture])
            canonicals[insertionIndex + capture] = captureCanonicals[capture]
            roles[insertionIndex + capture] = AsyncClosureBoxFieldRole()
            capture += 1
        }
        while i < oldCount {
            destination := i + captureNames.Length
            names[destination] = shape.FieldNames[i]
            canonicals[destination] = shape.FieldCanonicals[i]
            roles[destination] = shape.FieldRoles[i]
            i += 1
        }
        shape.FieldCount = newCount
        shape.FieldNames = names
        shape.FieldCanonicals = canonicals
        shape.FieldRoles = roles
    }

    static func LoopCaptureBoxFieldName(name: string): string {
        return "<>__loopBox_" + name
    }

    static func LoopCaptureBoxType(valueType: Type): Type {
        definition := typeof(System.Runtime.CompilerServices.StrongBox<int>).GetGenericTypeDefinition()
        arguments := new Type[](1)
        arguments[0] = valueType
        return definition.MakeGenericType(arguments)
    }

    // Analyze a func* and produce its state-machine shape facts, or a precise decline. An INSTANCE
    // method supplies its receiver canonical plus the enclosing type's readable field and callable
    // method facts (the host decides which members a member body reaches); the receiver hoists as a
    // `<>__this` captured field so the factory (the method body) stores `ldarg.0` and the clone copies it.
    static func AnalyzeShape(nodes: ColumnarNodeTable, source: string, bodyRoot: int, funcName: string, funcOrdinal: int, returnCanonical: string, paramNames: string[], paramCanonicals: string[], typeParamNames: string[], isInstance: bool, receiverCanonical: string = "", enclosingFieldNames: string[]? = null, enclosingFieldCanonicals: string[]? = null, isAsync: bool = false): ColumnarIteratorShape {
        if isInstance && receiverCanonical == "" {
            return Declined("emit.iterator.instance-unsupported", "iterator methods with an instance receiver are not yet lowered")
        }
        // Element-type inference. A synchronous iterator returns IEnumerable<X>; an `async func*` returns
        // IAsyncEnumerable<X>. The element may be one of the function's own type parameters — the state
        // machine then becomes generic with the parameter flowing into the current/value fields (the host
        // mirrors the type-parameter list onto the SM).
        // `IEnumerable<int>?` is the same CLR return as `IEnumerable<int>`: a nullable annotation on a
        // reference type is analysis-only, and the analyzer already accepted the declaration.
        returnCanonical = WithoutReferenceNullableAnnotation(returnCanonical)
        sequenceName := SequenceNameOf(returnCanonical)
        element := SequenceElementOf(returnCanonical)
        if isAsync {
            if UnqualifiedName(sequenceName) != "IAsyncEnumerable" || element == "" {
                return Declined("emit.iterator.async-return-unsupported", "an async iterator (`async func*`) must return IAsyncEnumerable<T>, not '" + returnCanonical + "'")
            }
        } else {
            if UnqualifiedName(sequenceName) == "IAsyncEnumerable" {
                return Declined("emit.iterator.async-unsupported", "IAsyncEnumerable<T> requires the 'async' modifier on the iterator")
            }
            if element == "" || UnqualifiedName(sequenceName) != "IEnumerable" {
                return Declined("emit.iterator.return-unsupported", "only a typed IEnumerable<T> iterator return is lowered, not '" + returnCanonical + "'")
            }
        }

        capacity := nodes.Kinds.Length + 1
        state := new ColumnarIteratorWalkState(capacity, paramNames, paramCanonicals, typeParamNames, enclosingFieldNames ?? new string[](0), enclosingFieldCanonicals ?? new string[](0), isAsync)
        WalkStatement(nodes, source, bodyRoot, state)
        if state.Declined {
            return Declined(state.DeclineSite, state.DeclineMessage)
        }

        if isAsync {
            ClassifyAsyncStackLocals(nodes, source, state)
        }

        // THE DISPOSE FLAG IS A FIELD, so it is decided before either shape counts its fields — and
        // an async machine needs it for exactly the same reason a synchronous one does: a consumer
        // that abandons the sequence while the machine stands inside a `try` must still run every
        // handler it is standing in, and the machine gets back there through its own dispatch.
        if SuspendsInsideRegion(state) {
            state.AddHoistedLocal(DisposeModeFieldName(), "bool", DisposeModeFieldRole())
            if state.Declined {
                return Declined(state.DeclineSite, state.DeclineMessage)
            }
        }
        if isAsync {
            return BuildSupportedAsyncShape(funcName, funcOrdinal, element, paramNames, paramCanonicals, state, isInstance ? receiverCanonical : "")
        }
        return BuildSupportedShape(funcName, funcOrdinal, element, paramNames, paramCanonicals, state, isInstance ? receiverCanonical : "")
    }

    // Ordinary async methods use the same body walk as async iterators so awaits in expressions,
    // loops and protected regions receive the same resume and spill facts. Their return type is
    // supplied separately by realization because `returnCanonical` on a source async declaration is
    // the body result type, while the emitted kickoff signature is Task/ValueTask over that type.
    static func AnalyzeAsyncMethodShape(nodes: ColumnarNodeTable, source: string, bodyRoot: int, funcName: string, funcOrdinal: int, returnCanonical: string, paramNames: string[], paramCanonicals: string[], typeParamNames: string[], isInstance: bool, receiverCanonical: string = "", enclosingFieldNames: string[]? = null, enclosingFieldCanonicals: string[]? = null): ColumnarIteratorShape {
        if isInstance && receiverCanonical == "" {
            return Declined("emit.async.instance-unsupported", "async methods with an instance receiver need a captured receiver")
        }
        capacity := nodes.Kinds.Length + 1
        state := new ColumnarIteratorWalkState(capacity, paramNames, paramCanonicals, typeParamNames, enclosingFieldNames ?? new string[](0), enclosingFieldCanonicals ?? new string[](0), true)
        state.IsAsyncMethod = true
        if nodes.Kind(bodyRoot) == ColumnarStatementNodeKind.BlockStatement {
            WalkStatement(nodes, source, bodyRoot, state)
        } else if nodes.Kind(bodyRoot) == ColumnarStatementNodeKind.ReturnStatement && nodes.ChildCount(bodyRoot) == 1 {
            // Lambda and local-function expression bodies are represented by a value-bearing
            // ReturnStatement in the columnar tree. Walk its value as the method's result expression
            // so nested awaits reserve their resume and spill fields.
            WalkBoundValue(nodes, source, nodes.Child(bodyRoot, 0), state)
        } else {
            // Async expression-bodied lambdas have the same body result contract as a one-value
            // async function. Classify the value here so nested awaits reserve the same resume and
            // spill slots as a block-bodied body.
            WalkBoundValue(nodes, source, bodyRoot, state)
        }
        if state.Declined {
            return Declined(state.DeclineSite, state.DeclineMessage)
        }
        ClassifyAsyncStackLocals(nodes, source, state)
        return BuildSupportedAsyncMethodShape(funcName, funcOrdinal, returnCanonical, paramNames, paramCanonicals, state, isInstance ? receiverCanonical : "")
    }

    static func ClassifyAsyncStackLocals(nodes: ColumnarNodeTable, source: string, state: ColumnarIteratorWalkState) {
        // Async iterators already own a distinct resumable iterator layout whose lexical locals and
        // foreach bindings are part of its established state machine contract. This stack-local
        // optimization serves async method lowering, where dead-across-await locals must stay in the
        // kickoff frame and ref-like locals cannot be fields.
        if nodes == null || source == null || state == null || !state.IsAsyncMethod {
            return
        }

        suspensionStarts := new List<int>()
        awaitExpressionEnds := new List<int>()
        maxUseStarts := new Dictionary<string, int>(StringComparer.Ordinal)
        hasClosure := CollectAsyncLivenessFacts(nodes, source, -1, suspensionStarts, awaitExpressionEnds, maxUseStarts)
        suspensionStarts.Sort()
        awaitExpressionEnds.Sort()

        localIndex := 0
        while localIndex < state.LocalCount {
            if !state.SourceLocalBindings[localIndex] || IsLoopCapturedName(state, state.LocalNames[localIndex]) || IsUsingResourceName(nodes, source, state.LocalNames[localIndex]) {
                localIndex += 1
                continue
            }

            localName := state.LocalNames[localIndex]
            declarationEnd := state.LocalDeclarationEnds[localIndex]
            // Local-function bodies are stored in separate node tables, and a nested lambda can be
            // outside the source span of its declaration node. Keeping locals hoisted in any body
            // that declares a closure preserves the shared storage those separately planned bodies
            // need, without making the liveness walk guess at closure references by source text.
            isLiveAcrossSuspension := hasClosure
            maxUseStart := -1
            if !isLiveAcrossSuspension && maxUseStarts.TryGetValue(localName, out maxUseStart) && maxUseStart > declarationEnd {
                if HasSuspensionBetween(suspensionStarts, awaitExpressionEnds, declarationEnd, maxUseStart) {
                    isLiveAcrossSuspension = true
                }
            }

            if !isLiveAcrossSuspension {
                state.StackLocalNames[state.StackLocalCount] = localName
                state.StackLocalCount += 1
            }
            localIndex += 1
        }
    }

    static func CollectAsyncLivenessFacts(
        nodes: ColumnarNodeTable,
        source: string,
        sourceOffsetBase: int,
        suspensionStarts: List<int>,
        awaitExpressionEnds: List<int>,
        maxUseStarts: Dictionary<string, int>
    ): bool {
        hasClosure := false
        nodeIndex := 0
        while nodeIndex < nodes.Kinds.Length {
            kind := nodes.Kind(nodeIndex)
            if kind == ColumnarExpressionNodeKind.AwaitExpression {
                start := nodes.SpanStart(nodeIndex)
                length := nodes.SpanLength(nodeIndex)
                if start >= 0 && length >= 0 {
                    awaitEnd := start + length
                    if sourceOffsetBase >= 0 {
                        awaitEnd = sourceOffsetBase + awaitEnd
                    }
                    awaitExpressionEnds.Add(awaitEnd)
                }
            } else if kind == ColumnarStatementNodeKind.AwaitForeachStatement || kind == ColumnarStatementNodeKind.AwaitUsingStatement {
                start := nodes.SpanStart(nodeIndex)
                if start >= 0 {
                    suspensionStarts.Add(sourceOffsetBase >= 0 ? sourceOffsetBase + start : start)
                }
            }
            if ColumnarLambdaNodeFacts.IsLambda(kind) || kind == ColumnarStatementNodeKind.LocalFunctionDeclaration {
                hasClosure = true
            }
            if kind == ColumnarExpressionNodeKind.IdentifierExpression && nodes.ValueStart(nodeIndex) >= 0 {
                useStart := nodes.SpanStart(nodeIndex)
                if sourceOffsetBase >= 0 && useStart >= 0 {
                    useStart = sourceOffsetBase + useStart
                }
                name := nodes.Text(source, nodeIndex)
                existing := -1
                if !maxUseStarts.TryGetValue(name, out existing) || useStart > existing {
                    maxUseStarts[name] = useStart
                }
            } else if kind == ColumnarExpressionNodeKind.StringLiteralExpression {
                valueStart := nodes.ValueStart(nodeIndex)
                valueLength := nodes.ValueLengths[nodeIndex]
                if valueStart >= 0 && valueLength > 1 && valueStart + valueLength <= source.Length && source[valueStart] == '$' {
                    literal := ""
                    parts := new List<ColumnarInterpolationPart>()
                    holeNodes := new ColumnarNodeTable[](0)
                    holeSources := new string[](0)
                    holeRoots := new int[](0)
                    holeSourceOffsets := new int[](0)
                    if TryParseInterpolatedExpression(nodes, source, nodeIndex, out literal, out parts, out holeNodes, out holeSources, out holeRoots, out holeSourceOffsets) {
                        hole := 0
                        parentOffset := sourceOffsetBase >= 0 ? sourceOffsetBase + valueStart : valueStart
                        while hole < holeNodes.Length {
                            if CollectAsyncLivenessFacts(holeNodes[hole], holeSources[hole], parentOffset + holeSourceOffsets[hole], suspensionStarts, awaitExpressionEnds, maxUseStarts) {
                                hasClosure = true
                            }
                            hole += 1
                        }
                    }
                }
            }
            nodeIndex += 1
        }
        return hasClosure
    }

    static func IsUsingResourceName(nodes: ColumnarNodeTable, source: string, name: string): bool {
        nodeIndex := 0
        while nodeIndex < nodes.Kinds.Length {
            kind := nodes.Kind(nodeIndex)
            if (kind == ColumnarStatementNodeKind.UsingStatement || kind == ColumnarStatementNodeKind.AwaitUsingStatement) && nodes.ChildCount(nodeIndex) > 0 {
                resource := nodes.Child(nodeIndex, 0)
                if nodes.Kind(resource) == ColumnarStatementNodeKind.VariableDeclarationStatement && nodes.Text(source, resource) == name {
                    return true
                }
                if nodes.Kind(resource) == ColumnarStatementNodeKind.TypedLocalDeclaration && nodes.ChildCount(resource) > 0 && nodes.Text(source, nodes.Child(resource, 0)) == name {
                    return true
                }
            }
            nodeIndex += 1
        }
        return false
    }

    static func HasSuspensionBetween(suspensionStarts: List<int>, awaitExpressionEnds: List<int>, declarationEnd: int, useStart: int): bool {
        return HasPositionBetween(suspensionStarts, declarationEnd, useStart) || HasPositionBetween(awaitExpressionEnds, declarationEnd, useStart)
    }

    static func HasPositionBetween(positions: List<int>, declarationEnd: int, useStart: int): bool {
        low := 0
        high := positions.Count
        while low < high {
            middle := low + (high - low) / 2
            if positions[middle] <= declarationEnd {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < positions.Count && positions[low] < useStart
    }

    static func IsLoopCapturedName(state: ColumnarIteratorWalkState, name: string): bool {
        index := 0
        while index < state.LoopCaptureCount {
            if state.LoopCaptureNames[index] == name {
                return true
            }
            index += 1
        }
        return false
    }

    static func BuildSupportedAsyncMethodShape(funcName: string, funcOrdinal: int, resultCanonical: string, paramNames: string[], paramCanonicals: string[], state: ColumnarIteratorWalkState, receiverCanonical: string): ColumnarIteratorShape {
        receiverCount := receiverCanonical.Length > 0 ? 1 : 0
        fieldCount := 1 + receiverCount + paramNames.Length + state.HoistedLocalCount() + state.LoopCaptureCount + state.AwaitCount + 2
        fieldNames := new string[](fieldCount)
        fieldCanonicals := new string[](fieldCount)
        fieldRoles := new int[](fieldCount)
        fieldNames[0] = "<>__state"
        fieldCanonicals[0] = "int"
        fieldRoles[0] = StateFieldRole()
        cursor := 1
        if receiverCount == 1 {
            fieldNames[cursor] = "<>__this"
            fieldCanonicals[cursor] = receiverCanonical
            fieldRoles[cursor] = CapturedParameterFieldRole()
            cursor += 1
        }
        p := 0
        while p < paramNames.Length {
            fieldNames[cursor] = paramNames[p]
            fieldCanonicals[cursor] = paramCanonicals[p]
            fieldRoles[cursor] = CapturedParameterFieldRole()
            cursor += 1
            p += 1
        }
        l := 0
        while l < state.LocalCount {
            if !state.IsStackLocal(state.LocalNames[l]) {
                fieldNames[cursor] = state.LocalNames[l]
                fieldCanonicals[cursor] = state.LocalCanonicals[l]
                fieldRoles[cursor] = state.LocalRoles[l]
                cursor += 1
            }
            l += 1
        }
        capture := 0
        while capture < state.LoopCaptureCount {
            captureName := state.LoopCaptureNames[capture]
            fieldNames[cursor] = LoopCaptureBoxFieldName(captureName)
            fieldCanonicals[cursor] = state.LookupCanonical(captureName)
            fieldRoles[cursor] = LoopCaptureBoxFieldRole()
            cursor += 1
            capture += 1
        }
        a := 0
        while a < state.AwaitCount {
            fieldNames[cursor] = "<>__awaiter" + a.ToString()
            fieldCanonicals[cursor] = UnresolvedCanonical()
            fieldRoles[cursor] = AwaiterFieldRole()
            cursor += 1
            a += 1
        }
        fieldNames[cursor] = "<>__result"
        fieldCanonicals[cursor] = resultCanonical == "void" ? "bool" : resultCanonical
        fieldRoles[cursor] = AsyncResultFieldRole()
        fieldNames[cursor + 1] = "<>t__builder"
        fieldCanonicals[cursor + 1] = UnresolvedCanonical()
        fieldRoles[cursor + 1] = AsyncBuilderFieldRole()
        typeName := "<" + funcName + ">d__" + funcOrdinal.ToString()
        shape := new ColumnarIteratorShape(true, "", "", typeName, resultCanonical, 0, fieldCount, fieldNames, fieldCanonicals, fieldRoles, 0, new string[](0), new string[](0), new ColumnarIteratorOverrideDeclaration[](0), true, state.AwaitCount, true)
        shape.TryRegionCount = state.TryRegionCount
        shape.TryRegionParents = CopyInts(state.TryRegionParents, state.TryRegionCount)
        shape.ResumeRegions = CopyInts(state.ResumeRegions, state.ResumeCount + 1)
        shape.LoopCaptureNames = CopyStrings(state.LoopCaptureNames, state.LoopCaptureCount)
        shape.StackLocalNames = CopyStrings(state.StackLocalNames, state.StackLocalCount)
        return shape
    }

    static func BuildSupportedShape(funcName: string, funcOrdinal: int, element: string, paramNames: string[], paramCanonicals: string[], state: ColumnarIteratorWalkState, receiverCanonical: string): ColumnarIteratorShape {
        receiverCount := 0
        if receiverCanonical != "" {
            receiverCount = 1
        }
        fieldCount := 2 + receiverCount + paramNames.Length + state.LocalCount + state.LoopCaptureCount
        fieldNames := new string[](fieldCount)
        fieldCanonicals := new string[](fieldCount)
        fieldRoles := new int[](fieldCount)
        fieldNames[0] = "<>__state"
        fieldCanonicals[0] = "int"
        fieldRoles[0] = StateFieldRole()
        fieldNames[1] = "<>__current"
        fieldCanonicals[1] = element
        fieldRoles[1] = CurrentFieldRole()
        cursor := 2
        if receiverCount == 1 {
            // The captured receiver leads the role-2 fields, so the factory's captured-argument
            // ordinals line up with an instance method's IL arguments (`this` = arg 0, params follow).
            fieldNames[cursor] = "<>__this"
            fieldCanonicals[cursor] = receiverCanonical
            fieldRoles[cursor] = CapturedParameterFieldRole()
            cursor = cursor + 1
        }
        p := 0
        while p < paramNames.Length {
            fieldNames[cursor] = paramNames[p]
            fieldCanonicals[cursor] = paramCanonicals[p]
            fieldRoles[cursor] = CapturedParameterFieldRole()
            cursor = cursor + 1
            p = p + 1
        }
        l := 0
        while l < state.LocalCount {
            fieldNames[cursor] = state.LocalNames[l]
            fieldCanonicals[cursor] = state.LocalCanonicals[l]
            fieldRoles[cursor] = state.LocalRoles[l]
            cursor = cursor + 1
            l = l + 1
        }
        capture := 0
        while capture < state.LoopCaptureCount {
            captureName := state.LoopCaptureNames[capture]
            fieldNames[cursor] = LoopCaptureBoxFieldName(captureName)
            fieldCanonicals[cursor] = state.LookupCanonical(captureName)
            fieldRoles[cursor] = LoopCaptureBoxFieldRole()
            cursor = cursor + 1
            capture = capture + 1
        }

        typeName := "<" + funcName + ">d__" + funcOrdinal.ToString()
        memberNames := BuildMemberNames()
        memberSignatures := BuildMemberSignatures(element)
        memberOverrideRows := BuildMemberOverrideRows()

        shape := new ColumnarIteratorShape(true, "", "", typeName, element, state.YieldReturnCount, fieldCount, fieldNames, fieldCanonicals, fieldRoles, memberNames.Length, memberNames, memberSignatures, memberOverrideRows, false, 0)
        shape.TryRegionCount = state.TryRegionCount
        shape.TryRegionParents = CopyInts(state.TryRegionParents, state.TryRegionCount)
        shape.ResumeRegions = CopyInts(state.ResumeRegions, state.ResumeCount + 1)
        shape.LoopCaptureNames = CopyStrings(state.LoopCaptureNames, state.LoopCaptureCount)
        return shape
    }

    static func CopyStrings(values: string[], count: int): string[] {
        copied := new string[](count)
        i := 0
        while i < count {
            copied[i] = values[i]
            i = i + 1
        }
        return copied
    }

    static func CopyInts(values: int[], count: int): int[] {
        copied := new int[](count)
        i := 0
        while i < count {
            copied[i] = values[i]
            i = i + 1
        }
        return copied
    }

    // True when any `yield return` suspends inside a `try`: the only machines that need a dispose
    // flag, because only they can be abandoned while standing inside a handler that must still run.
    static func SuspendsInsideRegion(state: ColumnarIteratorWalkState): bool {
        s := 1
        while s <= state.ResumeCount {
            if state.ResumeRegions[s] >= 0 {
                return true
            }
            s = s + 1
        }
        return false
    }

    static func DisposeModeFieldName(): string {
        return "<>__disposing"
    }

    // The async state-machine shape (`async func*` returning IAsyncEnumerable<T>). Field layout extends
    // the synchronous hoist order — state, current, optional receiver, captured parameters, hoisted
    // locals — with the async machinery: one TaskAwaiter field per await site (walk order), then the
    // promise, the synchronous-step result flag, and the re-drive continuation. Resume states interleave:
    // the k-th `yield return` or `await` in body walk order resumes at state k+1. The body planner assigns
    // one shared counter, and MoveNextCore's dispatch treats both kinds identically.
    static func BuildSupportedAsyncShape(funcName: string, funcOrdinal: int, element: string, paramNames: string[], paramCanonicals: string[], state: ColumnarIteratorWalkState, receiverCanonical: string): ColumnarIteratorShape {
        receiverCount := receiverCanonical.Length > 0 ? 1 : 0
        fieldCount := 2 + receiverCount + paramNames.Length + state.HoistedLocalCount() + state.LoopCaptureCount + state.AwaitCount + 3
        fieldNames := new string[](fieldCount)
        fieldCanonicals := new string[](fieldCount)
        fieldRoles := new int[](fieldCount)
        fieldNames[0] = "<>__state"
        fieldCanonicals[0] = "int"
        fieldRoles[0] = StateFieldRole()
        fieldNames[1] = "<>__current"
        fieldCanonicals[1] = element
        fieldRoles[1] = CurrentFieldRole()
        cursor := 2
        if receiverCount == 1 {
            fieldNames[cursor] = "<>__this"
            fieldCanonicals[cursor] = receiverCanonical
            fieldRoles[cursor] = CapturedParameterFieldRole()
            cursor = cursor + 1
        }
        p := 0
        while p < paramNames.Length {
            fieldNames[cursor] = paramNames[p]
            fieldCanonicals[cursor] = paramCanonicals[p]
            fieldRoles[cursor] = CapturedParameterFieldRole()
            cursor = cursor + 1
            p = p + 1
        }
        l := 0
        while l < state.LocalCount {
            if !state.IsStackLocal(state.LocalNames[l]) {
                fieldNames[cursor] = state.LocalNames[l]
                fieldCanonicals[cursor] = state.LocalCanonicals[l]
                fieldRoles[cursor] = state.LocalRoles[l]
                cursor = cursor + 1
            }
            l = l + 1
        }
        capture := 0
        while capture < state.LoopCaptureCount {
            captureName := state.LoopCaptureNames[capture]
            fieldNames[cursor] = LoopCaptureBoxFieldName(captureName)
            fieldCanonicals[cursor] = state.LookupCanonical(captureName)
            fieldRoles[cursor] = LoopCaptureBoxFieldRole()
            cursor = cursor + 1
            capture = capture + 1
        }
        a := 0
        while a < state.AwaitCount {
            fieldNames[cursor] = "<>__awaiter" + a.ToString()
            // The awaiter's TYPE is whatever the awaited operand's own `GetAwaiter()` returns, and
            // that answer needs live CLR handles; the field is defined when the lowering reaches the
            // suspension point, exactly as a `:=` local's field is.
            fieldCanonicals[cursor] = UnresolvedCanonical()
            fieldRoles[cursor] = AwaiterFieldRole()
            cursor = cursor + 1
            a = a + 1
        }
        fieldNames[cursor] = "<>__promise"
        fieldCanonicals[cursor] = "TaskCompletionSource<bool>"
        fieldRoles[cursor] = PromiseFieldRole()
        fieldNames[cursor + 1] = "<>__result"
        fieldCanonicals[cursor + 1] = "bool"
        fieldRoles[cursor + 1] = ResultFieldRole()
        fieldNames[cursor + 2] = "<>__continuation"
        fieldCanonicals[cursor + 2] = "Action"
        fieldRoles[cursor + 2] = ContinuationFieldRole()

        typeName := "<" + funcName + ">d__" + funcOrdinal.ToString()
        memberNames := BuildAsyncMemberNames()
        memberSignatures := BuildAsyncMemberSignatures(element)
        memberOverrideRows := BuildAsyncMemberOverrideRows()
        shape := new ColumnarIteratorShape(true, "", "", typeName, element, state.YieldReturnCount, fieldCount, fieldNames, fieldCanonicals, fieldRoles, memberNames.Length, memberNames, memberSignatures, memberOverrideRows, true, state.AwaitCount)
        // The PROTECTED-REGION FACTS, carried exactly as the synchronous shape carries them. A
        // region is a region whichever machine writes it: the dispatch still cannot branch INTO one,
        // so a suspension that lives inside a `try` is still reached by entering at the region's own
        // entry label and asking the question again one level down.
        shape.TryRegionCount = state.TryRegionCount
        shape.TryRegionParents = CopyInts(state.TryRegionParents, state.TryRegionCount)
        shape.ResumeRegions = CopyInts(state.ResumeRegions, state.ResumeCount + 1)
        shape.LoopCaptureNames = CopyStrings(state.LoopCaptureNames, state.LoopCaptureCount)
        shape.StackLocalNames = CopyStrings(state.StackLocalNames, state.StackLocalCount)
        return shape
    }

    // The six async state-machine members. MoveNextCore is the plain synchronous-step method (no
    // override): MoveNextAsync drives it directly and the registered continuation re-drives it after an
    // incomplete awaiter completes.
    static func BuildAsyncMemberNames(): string[] {
        names := new string[](6)
        names[0] = ".ctor"
        names[1] = "MoveNextCore"
        names[2] = "MoveNextAsync"
        names[3] = "get_Current"
        names[4] = "DisposeAsync"
        names[5] = "GetAsyncEnumerator"
        return names
    }

    static func BuildAsyncMemberSignatures(element: string): string[] {
        signatures := new string[](6)
        signatures[0] = "(int):void"
        signatures[1] = "():void"
        signatures[2] = "():ValueTask<bool>"
        signatures[3] = "():" + element
        signatures[4] = "():ValueTask"
        signatures[5] = "(CancellationToken):IAsyncEnumerator<" + element + ">"
        return signatures
    }

    static func BuildAsyncMemberOverrideRows(): ColumnarIteratorOverrideDeclaration[] {
        rows := new ColumnarIteratorOverrideDeclaration[](6)
        rows[2] = new ColumnarIteratorOverrideDeclaration(2, "System.Collections.Generic.IAsyncEnumerator<T>.MoveNextAsync", "MoveNextAsync", ColumnarIteratorOverrideTargetKind.AsyncMoveNext)
        rows[3] = new ColumnarIteratorOverrideDeclaration(3, "System.Collections.Generic.IAsyncEnumerator<T>.get_Current", "Current", ColumnarIteratorOverrideTargetKind.AsyncCurrent)
        rows[4] = new ColumnarIteratorOverrideDeclaration(4, "System.IAsyncDisposable.DisposeAsync", "DisposeAsync", ColumnarIteratorOverrideTargetKind.AsyncDispose)
        rows[5] = new ColumnarIteratorOverrideDeclaration(5, "System.Collections.Generic.IAsyncEnumerable<T>.GetAsyncEnumerator", "GetAsyncEnumerator", ColumnarIteratorOverrideTargetKind.AsyncGetEnumerator)
        return rows
    }

    // The eight state-machine members plus the constructor: the fixed interface surface of every
    // synchronous iterator. `both Currents` and `both GetEnumerators` are the generic + non-generic
    // interface members.
    static func BuildMemberNames(): string[] {
        names := new string[](8)
        names[0] = ".ctor"
        names[1] = "MoveNext"
        names[2] = "get_Current"
        names[3] = "System.Collections.IEnumerator.get_Current"
        names[4] = "System.Collections.IEnumerator.Reset"
        names[5] = "System.IDisposable.Dispose"
        names[6] = "GetEnumerator"
        names[7] = "System.Collections.IEnumerable.GetEnumerator"
        return names
    }

    static func BuildMemberSignatures(element: string): string[] {
        signatures := new string[](8)
        signatures[0] = "(int):void"
        signatures[1] = "():bool"
        signatures[2] = "():" + element
        signatures[3] = "():object"
        signatures[4] = "():void"
        signatures[5] = "():void"
        signatures[6] = "():IEnumerator<" + element + ">"
        signatures[7] = "():IEnumerator"
        return signatures
    }

    static func BuildMemberOverrideRows(): ColumnarIteratorOverrideDeclaration[] {
        rows := new ColumnarIteratorOverrideDeclaration[](8)
        rows[1] = new ColumnarIteratorOverrideDeclaration(1, "System.Collections.IEnumerator.MoveNext", "MoveNext", ColumnarIteratorOverrideTargetKind.SyncMoveNext)
        rows[2] = new ColumnarIteratorOverrideDeclaration(2, "System.Collections.Generic.IEnumerator<T>.get_Current", "get_Current", ColumnarIteratorOverrideTargetKind.SyncGenericCurrent)
        rows[3] = new ColumnarIteratorOverrideDeclaration(3, "System.Collections.IEnumerator.get_Current", "Current", ColumnarIteratorOverrideTargetKind.SyncObjectCurrent)
        rows[4] = new ColumnarIteratorOverrideDeclaration(4, "System.Collections.IEnumerator.Reset", "Reset", ColumnarIteratorOverrideTargetKind.SyncReset)
        rows[5] = new ColumnarIteratorOverrideDeclaration(5, "System.IDisposable.Dispose", "Dispose", ColumnarIteratorOverrideTargetKind.SyncDispose)
        rows[6] = new ColumnarIteratorOverrideDeclaration(6, "System.Collections.Generic.IEnumerable<T>.GetEnumerator", "GetEnumerator", ColumnarIteratorOverrideTargetKind.SyncGenericGetEnumerator)
        rows[7] = new ColumnarIteratorOverrideDeclaration(7, "System.Collections.IEnumerable.GetEnumerator", "GetEnumerator", ColumnarIteratorOverrideTargetKind.SyncObjectGetEnumerator)
        return rows
    }

    static func Declined(site: string, message: string): ColumnarIteratorShape {
        return new ColumnarIteratorShape(false, site, message, "", "", 0, 0, new string[](0), new string[](0), new int[](0), 0, new string[](0), new string[](0), new ColumnarIteratorOverrideDeclaration[](0), false, 0)
    }

    // ---- body walk (single forward pass; collects locals + counts yields + classifies declines) ----

    // Walks one statement and reports whether control can FALL THROUGH to the following statement.
    // Statements after a non-falling statement in a block are dead: they are neither hoisted nor
    // counted, and the body planner drops exactly the same statements — analysis and emission stay in
    // lockstep, so every counted resume state has a reachable, marked label in the MoveNext plan.
    static func WalkStatement(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState): bool {
        if state.Declined {
            return false
        }
        kind := nodes.Kind(node)
        if kind == ColumnarStatementNodeKind.BlockStatement {
            // Block: stop at the first non-falling child (everything after it is dead code).
            return WalkBlockChildrenFrom(nodes, source, node, 0, state)
        }
        if kind == ColumnarStatementNodeKind.LocalFunctionDeclaration {
            // Local function bodies have their own method and, when async, their own state machine.
            // The enclosing body walk only needs to preserve the declaration's no-op statement slot.
            return true
        }
        if kind == ColumnarStatementNodeKind.UsingStatement || kind == ColumnarStatementNodeKind.AwaitUsingStatement {
            return WalkUsingStatement(nodes, source, node, state)
        }
        if kind == ColumnarStatementNodeKind.TypedLocalDeclaration {
            // TypedLocalDeclaration: value span = declared type canonical, child 0 = name, child 1 = init.
            declaredType := DeclaredTypeCanonical(nodes.Text(source, node))
            nameNode := nodes.Child(node, 0)
            name := nodes.Text(source, nameNode)
            if nodes.ChildCount(node) >= 2 {
                WalkBoundValue(nodes, source, nodes.Child(node, 1), state)
            }
            state.AddLocal(name, declaredType)
            return true
        }
        if kind == ColumnarStatementNodeKind.TupleDeconstructionStatement {
            // `a, b := <tuple>` / `(a, b) := <tuple>`: children = [name0 .. nameN-1, value]. Each
            // non-discard name is a fresh local exactly like a `:=` declaration, typed at emission from
            // the tuple element the planned value carries. Writing EXISTING bindings (`=`) and the
            // Go-style `v, err := call()` capture (a protected region around the value) are not
            // lowered here yet; both decline with their own reason.
            childCount := nodes.ChildCount(node)
            nameCount := childCount - 1
            if childCount < 3 {
                state.Decline("emit.iterator.unsupported-shape", "a malformed deconstruction in an iterator body")
                return false
            }
            if nodes.Text(source, node) == "=" {
                state.Decline("emit.iterator.unsupported-shape", "a deconstruction that assigns existing bindings (`a, b = ...`) is not yet lowered in an iterator body")
                return false
            }
            if AnalyzerVariableDeclaration.IsErrorCaptureForm(nameCount, nodes.Text(source, nodes.Child(node, nameCount - 1))) {
                state.Decline("emit.iterator.unsupported-shape", "the error capture `v, err := call()` is not yet lowered in an iterator body")
                return false
            }
            WalkBoundValue(nodes, source, nodes.Child(node, nameCount), state)
            if state.Declined {
                return false
            }
            deconstructionStart := nodes.SpanStart(node)
            deconstructionLength := nodes.SpanLength(node)
            deconstructionEnd := deconstructionStart >= 0 && deconstructionLength >= 0 ? deconstructionStart + deconstructionLength : nodes.SpanStart(nodes.Child(node, nameCount))
            nameIndex := 0
            while nameIndex < nameCount {
                targetName := nodes.Text(source, nodes.Child(node, nameIndex))
                if targetName != "_" {
                    state.AddSourceLocal(targetName, UnresolvedCanonical(), deconstructionEnd)
                }
                nameIndex += 1
            }
            return !state.Declined
        }
        if kind == ColumnarStatementNodeKind.VariableDeclarationStatement {
            // VariableDeclaration (`:=`): value span = name, child 0 = initializer. The local's TYPE is
            // whatever the one expression owner says its initializer is, and that answer needs live CLR
            // handles the classification pass does not have — so the hoisted field is declared with the
            // UNRESOLVED canonical and realization defines it from the planned initializer. Classification
            // still owns the field's NAME, ROLE and position, which is everything the state numbering and
            // the guarded-layout decision depend on.
            name := nodes.Text(source, node)
            if nodes.ChildCount(node) >= 1 {
                WalkBoundValue(nodes, source, nodes.Child(node, 0), state)
            }
            declarationStart := nodes.SpanStart(node)
            declarationLength := nodes.SpanLength(node)
            declarationEnd := declarationStart >= 0 && declarationLength >= 0 ? declarationStart + declarationLength : nodes.ValueStart(node) + nodes.Text(source, node).Length
            state.AddSourceLocal(name, UnresolvedCanonical(), declarationEnd)
            return true
        }
        if kind == ColumnarStatementNodeKind.ExpressionStatement {
            // ExpressionStatement: a unit `await` suspension, a postfix step, an assignment to a hoisted
            // binding, or ANY ordinary value expression whose result is discarded (a call statement is
            // the common one). The value forms are not classified here — the expression owner plans them
            // at realization and declines precisely if it cannot.
            if nodes.ChildCount(node) != 1 {
                state.Decline("emit.iterator.unsupported-shape", "unsupported expression statement in an iterator body")
                return false
            }
            inner := nodes.Child(node, 0)
            // `await <task-expr>` as a bare statement (a unit await) is a suspension point in an async
            // iterator; control falls through to the following statement at the await-resume label.
            if nodes.Kind(inner) == ColumnarExpressionNodeKind.AwaitExpression {
                if !state.IsAsync {
                    state.Decline("emit.iterator.unsupported-shape", "`await` is only valid inside an async iterator body")
                    return false
                }
                WalkAwait(nodes, source, inner, state)
                return !state.Declined
            }
            // A bare `<ident>++` / `<ident>--` statement (the classic-for increment clause parses to
            // exactly this shape) — the stepped value is discarded.
            if nodes.Kind(inner) == ColumnarExpressionNodeKind.PostfixUnary {
                // `b.V++` / `xs[i]--` as a statement: a compound store of one, owned by the store
                // planner at emission; only the target's own subexpressions need classifying here.
                if nodes.ChildCount(inner) == 1 && ColumnarStoreTargetPlanner.ClaimsTarget(nodes, nodes.Child(inner, 0)) {
                    WalkExpression(nodes, source, nodes.Child(inner, 0), state)
                    return !state.Declined
                }
                WalkPostfixStep(nodes, source, inner, state)
                return !state.Declined
            }
            if nodes.Kind(inner) == ColumnarExpressionNodeKind.AssignmentExpression {
                if nodes.ChildCount(inner) != 2 {
                    state.Decline("emit.iterator.unsupported-shape", "unsupported assignment in an iterator body")
                    return false
                }
                target := nodes.Child(inner, 0)
                if nodes.Kind(target) != ColumnarExpressionNodeKind.IdentifierExpression {
                    // A MEMBER or INDEXER target is an ordinary store — `ColumnarStoreTargetPlanner`
                    // decides which member or `set_Item` it selects, and it needs live CLR handles
                    // this pass does not have. Classification admits the shape and walks both sides
                    // for suspension points; realization answers precisely.
                    if !ColumnarStoreTargetPlanner.ClaimsTarget(nodes, target) {
                        state.Decline("emit.iterator.unsupported-shape", "an iterator assignment target must be a bound identifier, a member or an indexer")
                        return false
                    }
                    WalkExpression(nodes, source, target, state)
                    if state.Declined {
                        return false
                    }
                    if nodes.Kind(target) == ColumnarExpressionNodeKind.MemberAccessExpression && ContainsAwait(nodes, nodes.Child(inner, 1)) {
                        // What C# keeps on the stack across the value's suspension — a reference
                        // receiver, and for `op=` the member's current value — the store owner spills
                        // into fields of the machine. Reserve both; an unused spill slot costs nothing.
                        state.AddLocal(SpillFieldName(state.SpillCount), UnresolvedCanonical())
                        state.SpillCount += 1
                        state.AddLocal(SpillFieldName(state.SpillCount), UnresolvedCanonical())
                        state.SpillCount += 1
                    }
                    WalkExpression(nodes, source, nodes.Child(inner, 1), state)
                    return !state.Declined
                }
                name := nodes.Text(source, target)
                assignmentOperator := nodes.Text(source, inner)
                if name == "_" && (assignmentOperator == "=" || assignmentOperator.Length == 0) {
                    WalkBoundValue(nodes, source, nodes.Child(inner, 1), state)
                    return !state.Declined
                }
                if state.LookupCanonical(name) == "" && state.LookupMemberFieldCanonical(name) == "" {
                    state.Decline("emit.iterator.unsupported-shape", "assignment to an unbound identifier '" + name + "' with operator '" + assignmentOperator + "'")
                    return false
                }
                WalkBoundValue(nodes, source, nodes.Child(inner, 1), state)
                return true
            }
            WalkExpression(nodes, source, inner, state)
            return !state.Declined
        }
        if kind == ColumnarStatementNodeKind.WhileStatement {
            // While [condition, body]: the loop's false-condition exit edge always falls through,
            // whatever the body's own flow does — the body result only drives dead-code dropping.
            if nodes.ChildCount(node) != 2 {
                state.Decline("emit.iterator.unsupported-shape", "unsupported while statement in an iterator body")
                return false
            }
            WalkExpression(nodes, source, nodes.Child(node, 0), state)
            WalkLoopBody(nodes, source, nodes.Child(node, 1), state)
            return !state.Declined
        }
        if kind == ColumnarStatementNodeKind.IfStatement {
            // If [condition, then, else?]: falls through when either branch does (a missing else is a
            // trivially falling branch).
            childCount := nodes.ChildCount(node)
            if childCount < 2 || childCount > 3 {
                state.Decline("emit.iterator.unsupported-shape", "unsupported if statement in an iterator body")
                return false
            }
            WalkExpression(nodes, source, nodes.Child(node, 0), state)
            thenFalls := WalkStatement(nodes, source, nodes.Child(node, 1), state)
            elseFalls := true
            if childCount == 3 {
                elseFalls = WalkStatement(nodes, source, nodes.Child(node, 2), state)
            }
            if state.Declined {
                return false
            }
            return thenFalls || elseFalls
        }
        if kind == ColumnarStatementNodeKind.ForStatement {
            // For [init, cond, incr, body] — the C-style counting loop. Every clause reuses the
            // statement/expression walk unchanged: the init's local hoists like any declaration, the
            // false-condition exit edge always falls through, and the body result only drives
            // dead-code dropping (a non-falling body makes the increment dead — the emit walk skips
            // it, and no admitted increment shape carries resume points or hoists, so the two passes
            // stay in lockstep).
            if nodes.ChildCount(node) != 4 {
                state.Decline("emit.iterator.unsupported-shape", "unsupported for statement in an iterator body")
                return false
            }
            initFalls := WalkStatement(nodes, source, nodes.Child(node, 0), state)
            if state.Declined {
                return false
            }
            WalkExpression(nodes, source, nodes.Child(node, 1), state)
            incrFalls := WalkStatement(nodes, source, nodes.Child(node, 2), state)
            if state.Declined {
                return false
            }
            if !initFalls || !incrFalls {
                // A non-falling initializer or increment (e.g. a clause-slot `yield break`) would leave
                // dead rows after itself — decline the degenerate shape instead.
                state.Decline("emit.iterator.unsupported-shape", "a for initializer or increment that cannot complete is not lowered in an iterator body")
                return false
            }
            WalkLoopBody(nodes, source, nodes.Child(node, 3), state)
            return !state.Declined
        }
        if kind == ColumnarExpressionNodeKind.YieldExpression {
            // YieldStatement: 1 child = yield return (a resume state, falls through at its resume
            // label), 0 children = yield break (transfers to the shared end label — never falls).
            if nodes.ChildCount(node) == 1 {
                WalkBoundValue(nodes, source, nodes.Child(node, 0), state)
                state.YieldReturnCount = state.YieldReturnCount + 1
                state.ResumeCount = state.ResumeCount + 1
                state.ResumeRegions[state.ResumeCount] = state.CurrentRegion
                return true
            }
            return false
        }
        if kind == ColumnarStatementNodeKind.TryStatement {
            return WalkTryStatement(nodes, source, node, state)
        }
        if kind == ColumnarStatementNodeKind.LockStatement {
            if nodes.ChildCount(node) != 2 {
                state.Decline("emit.iterator.unsupported-shape", "unsupported lock statement in an iterator body")
                return false
            }
            lockExpression := nodes.Child(node, 0)
            lockBody := nodes.Child(node, 1)
            if ContainsAwait(nodes, lockBody) || ContainsYield(nodes, lockBody) {
                state.Decline("emit.iterator.lock-suspension", "a `lock` inside an iterator cannot contain `yield` or `await`; move the suspension outside the lock")
                return false
            }
            WalkExpression(nodes, source, lockExpression, state)
            WalkStatement(nodes, source, lockBody, state)
            return !state.Declined
        }
        if kind == ColumnarStatementNodeKind.ForeachStatement {
            // Foreach / `for..in` [source, body], loop-var name in the value span. A hoisted ARRAY
            // identifier lowers as an index loop over its own length; EVERY OTHER SOURCE lowers
            // through the sequence's own enumerator, hoisted into a `<>__enum{k}` field inside
            // MoveNext's fault region. The source is an ordinary expression — a call, a member read,
            // an array literal — so its element type is resolved at realization from the planned
            // value rather than guessed from a spelling here. Counters and synthetic names are
            // assigned in walk order, exactly mirrored by the emit walk.
            if nodes.ChildCount(node) != 2 {
                state.Decline("emit.iterator.for-in-unsupported", "unsupported for..in statement in an iterator body")
                return false
            }
            return WalkForIn(nodes, source, nodes.Child(node, 0), nodes.Child(node, 1), nodes.Text(source, node), "", state)
        }
        if kind == ColumnarStatementNodeKind.AwaitForeachStatement {
            // `await foreach` composes two machines. What it needs is an AWAIT INSIDE A HANDLER — the
            // inner `IAsyncEnumerator<T>` is released by awaiting its `DisposeAsync()` on the loop's
            // normal exit, on an exception passing through the body, and when a consumer abandons the
            // outer enumeration — which is exactly what the hoisted-handler region provides.
            if !state.IsAsync {
                state.Decline("emit.iterator.async-await-unsupported", "`await foreach` is only valid inside an `async func*` body")
                return false
            }
            if nodes.ChildCount(node) != 2 {
                state.Decline("emit.iterator.for-in-unsupported", "unsupported await foreach statement in an iterator body")
                return false
            }
            return WalkAwaitForIn(nodes, source, nodes.Child(node, 0), nodes.Child(node, 1), nodes.Text(source, node), state)
        }
        if kind == ColumnarStatementNodeKind.ThrowStatement {
            // Throw [exception]: the thrown value is an ordinary expression — `new T(...)` with any
            // constructor arguments, a hoisted exception binding, a factory call. ZERO children is a
            // bare `throw`, the rethrow: it has no operand to hoist and reads nothing. A throw of
            // either shape never falls through.
            if nodes.ChildCount(node) == 0 {
                return false
            }
            if nodes.ChildCount(node) != 1 {
                state.Decline("emit.iterator.unsupported-shape", "unsupported throw statement in an iterator body")
                return false
            }
            WalkExpression(nodes, source, nodes.Child(node, 0), state)
            return false
        }
        if kind == ColumnarStatementNodeKind.AssertStatement {
            childCount := nodes.ChildCount(node)
            if childCount != 1 && childCount != 2 {
                state.Decline("emit.async.assert-shape", "an assert statement must have a condition and an optional message")
                return false
            }
            child := 0
            while child < childCount {
                WalkExpression(nodes, source, nodes.Child(node, child), state)
                if state.Declined {
                    return false
                }
                child += 1
            }
            return true
        }
        if kind == ColumnarStatementNodeKind.PrintStatement {
            if nodes.ChildCount(node) != 1 {
                state.Decline("emit.print.shape", "print statement has an unsupported shape")
                return false
            }
            WalkExpression(nodes, source, nodes.Child(node, 0), state)
            return !state.Declined
        }
        if kind == ColumnarStatementNodeKind.OffStatement {
            // `off <handle>`: one expression in statement position, exactly like `throw`'s operand.
            // Nothing about it is hoisted — the handle is an ordinary value the expression owner
            // plans — so the walk only has to read it for suspension points.
            if nodes.ChildCount(node) != 1 {
                state.Decline("emit.iterator.unsupported-shape", "`off` has no subscription handle")
                return false
            }
            WalkExpression(nodes, source, nodes.Child(node, 0), state)
            return !state.Declined
        }
        if kind == ColumnarStatementNodeKind.ReturnStatement {
            if state.IsAsyncMethod {
                if nodes.ChildCount(node) > 1 {
                    state.Decline("emit.async.return-shape", "an async return has more than one value")
                    return false
                }
                if nodes.ChildCount(node) == 1 {
                    WalkBoundValue(nodes, source, nodes.Child(node, 0), state)
                    if state.Declined {
                        return false
                    }
                }
                return false
            }
            if nodes.ChildCount(node) != 0 {
                state.Decline("emit.iterator.unsupported-shape", "an iterator cannot return a value; use `yield` to produce an element")
            }
            return false
        }
        if kind == ColumnarStatementNodeKind.BreakStatement || kind == ColumnarStatementNodeKind.ContinueStatement {
            // Break / Continue: a branch to the enclosing loop's exit or step. Neither carries a
            // value, hoists a local or suspends, so the walk has nothing to record — it only has to
            // say that the path does not fall through, which is what makes the rows after it dead.
            // `LoopDepth` is the walk's own nesting count; a placement outside a loop is the
            // analyzer's NL318/NL319 to report, and the decline here is this owner's contract guard.
            if state.LoopDepth == 0 {
                state.Decline("emit.iterator.loop-branch-placement", (kind == ColumnarStatementNodeKind.BreakStatement ? "`break`" : "`continue`") + " is only valid inside a loop")
            }
            return false
        }
        if kind == ColumnarStatementNodeKind.TypedForeachStatement {
            // TypedForeach: the annotation's source span is the VALUE slot, children are
            // [name (kind 6), collection, body]. The loop variable's canonical is WRITTEN, so its
            // hoisted field is defined from the annotation rather than from the element, and each
            // element is converted to it once per iteration — exactly the ordinary form's rule.
            if nodes.ChildCount(node) != 3 || nodes.Kind(nodes.Child(node, 0)) != 6 {
                state.Decline("emit.iterator.for-in-unsupported", "unsupported for..in statement in an iterator body")
                return false
            }
            return WalkForIn(nodes, source, nodes.Child(node, 1), nodes.Child(node, 2), nodes.Text(source, nodes.Child(node, 0)), DeclaredTypeCanonical(nodes.Text(source, node)), state)
        }
        state.Decline("emit.iterator.unsupported-shape", "an iterator body statement (node kind " + kind.ToString() + ") is not yet lowered")
        return false
    }

    // THE ONE `for..in` CLASSIFICATION, WRITTEN ONCE FOR BOTH SPELLINGS. `for v in e` and
    // `for v: T in e` differ in exactly one fact — whether the loop variable's type is WRITTEN — so
    // they share this walk and `declaredCanonical` carries that one difference. An annotated variable
    // hoists at its annotation (the field's type is what the author wrote); an inferred one hoists
    // UNRESOLVED and realization defines it from the element the planned source actually produces.
    static func WalkForIn(nodes: ColumnarNodeTable, source: string, sourceNode: int, bodyNode: int, varName: string, declaredCanonical: string, state: ColumnarIteratorWalkState): bool {
        if nodes.Kind(sourceNode) == ColumnarExpressionNodeKind.IdentifierExpression {
            sourceName := nodes.Text(source, sourceNode)
            arrayElement := ArrayElementCanonicalOf(state.LookupCanonical(sourceName))
            if arrayElement != "" && IsLowerableArrayElementCanonical(arrayElement) {
                state.AddLocal("<>__index" + state.ForInCount.ToString(), "int")
                state.ForInCount = state.ForInCount + 1
                // The LOOP VARIABLE is a fresh binding per iteration in the language and one field in
                // the machine, so it is recorded at the loop's own depth.
                state.LoopDepth = state.LoopDepth + 1
                if declaredCanonical == "" {
                    declarationEnd := nodes.SpanStart(bodyNode)
                    state.AddSourceLocal(varName, arrayElement, declarationEnd)
                } else {
                    state.AddLocal(varName, declaredCanonical)
                }
                state.LoopDepth = state.LoopDepth - 1
                if state.Declined {
                    return false
                }
                // The empty-array exit edge always falls through; the body drives dead-code dropping.
                WalkLoopBody(nodes, source, bodyNode, state)
                return !state.Declined
            }
        }
        WalkExpression(nodes, source, sourceNode, state)
        if state.Declined {
            return false
        }
        state.AddHoistedLocal("<>__enum" + state.EnumeratorCount.ToString(), UnresolvedCanonical(), HoistedEnumeratorFieldRole())
        state.EnumeratorCount = state.EnumeratorCount + 1
        state.LoopDepth = state.LoopDepth + 1
        if declaredCanonical == "" {
            declarationEnd := nodes.SpanStart(bodyNode)
            state.AddSourceLocal(varName, UnresolvedCanonical(), declarationEnd)
        } else {
            state.AddLocal(varName, declaredCanonical)
        }
        state.LoopDepth = state.LoopDepth - 1
        if state.Declined {
            return false
        }
        // The exhausted-enumerator exit edge always falls through, like the array form.
        WalkLoopBody(nodes, source, bodyNode, state)
        return !state.Declined
    }

    // `await foreach x in source { … }` — A LOOP THAT IS ALSO A REGION. The enumerator is acquired
    // before the region entry (a resume branches straight to that label and must not acquire a second
    // one), the loop lives inside a protected region, and the release is the region's HOISTED handler
    // because `DisposeAsync()` has to be awaited.
    //
    // The suspension ORDER is what classification owes emission, and it is the order emission writes:
    // the loop's own `await source.MoveNextAsync()` first (its home is the loop's region), then every
    // suspension the body contains, then the release (whose home is the ENCLOSING region, because the
    // handler stands outside the region it releases).
    static func WalkAwaitForIn(nodes: ColumnarNodeTable, source: string, sourceNode: int, bodyNode: int, varName: string, state: ColumnarIteratorWalkState): bool {
        WalkExpression(nodes, source, sourceNode, state)
        if state.Declined {
            return false
        }

        state.AddLocal(AsyncEnumeratorFieldName(state.AsyncEnumeratorCount), UnresolvedCanonical())
        state.AddLocal(AsyncEnumeratorLiveFieldName(state.AsyncEnumeratorCount), UnresolvedCanonical())
        state.AsyncEnumeratorCount = state.AsyncEnumeratorCount + 1
        if state.Declined {
            return false
        }

        region := state.TryRegionCount
        state.TryRegionParents[region] = state.CurrentRegion
        state.TryRegionCount = state.TryRegionCount + 1
        if !DeclareHoistedHandlerFields(region, state) {
            return false
        }

        enclosing := state.CurrentRegion
        state.CurrentRegion = region
        state.AwaitCount = state.AwaitCount + 1
        state.ResumeCount = state.ResumeCount + 1
        state.ResumeRegions[state.ResumeCount] = region
        state.LoopDepth = state.LoopDepth + 1
        state.AddLocal(varName, UnresolvedCanonical())
        state.LoopDepth = state.LoopDepth - 1
        if state.Declined {
            return false
        }

        WalkLoopBody(nodes, source, bodyNode, state)
        state.CurrentRegion = enclosing
        if state.Declined {
            return false
        }

        WalkAwaitedRelease(true, state)
        return !state.Declined
    }

    // The field an `await foreach` enumerator lives in, numbered in walk order — the same contract
    // between the two passes every other synthesized slot has.
    static func AsyncEnumeratorFieldName(ordinal: int): string {
        return "<>__aenum" + ordinal.ToString()
    }

    // A VALUE-TYPE enumerator (the struct `ConfiguredCancelableAsyncEnumerable<T>.Enumerator`) cannot
    // be nulled out after release, so whether it still needs releasing is this flag; the field is
    // defined only for such an enumerator, and a reference enumerator keeps the null test.
    static func AsyncEnumeratorLiveFieldName(ordinal: int): string {
        return "<>__aenumLive" + ordinal.ToString()
    }

    // A `try` STATEMENT INSIDE A GENERATOR BODY — the shape C# admits, classified.
    //
    // A `yield return` may appear inside a `try` that has ONLY a `finally` (the handler runs when the
    // body completes, when an exception passes through, and when a consumer abandons the enumeration
    // and calls `Dispose`), but not inside a `try` that declares a `catch`, or inside a `catch` or
    // `finally` handler. `yield break` does not suspend and is allowed in a `try` or `catch`; it still
    // unwinds through any `finally`. The analyzer and this classification enforce those placements
    // with the same NL332 sentences.
    //
    // Each `try` takes a region ordinal in walk order. A `yield return` inside one records that
    // region as its resume home, which is what lets MoveNext dispatch to a resume point that lives
    // inside a protected region (a branch straight into a region is illegal IL). Each catch clause
    // hoists the exception it binds, exactly like every other local in the body.
    // THE BLOCK WALK, ENTERED AT AN ORDINAL. A using DECLARATION (`using x := e` with no block) guards
    // THE REST OF THE BLOCK, so reaching one means everything after it belongs inside a protected
    // region — and the region has to be opened around those statements rather than around the
    // declaration. The walk therefore hands the remainder to the using walk, which opens the region
    // and calls back in at the next ordinal; the emission walk does the identical thing, so the two
    // passes agree about which region each resume state suspends inside.
    static func WalkBlockChildrenFrom(nodes: ColumnarNodeTable, source: string, node: int, from: int, state: ColumnarIteratorWalkState): bool {
        n := from
        while n < nodes.ChildCount(node) {
            if state.Declined {
                return false
            }

            child := nodes.Child(node, n)
            if (nodes.Kind(child) == ColumnarStatementNodeKind.UsingStatement || nodes.Kind(child) == ColumnarStatementNodeKind.AwaitUsingStatement) && nodes.ChildCount(child) == 1 {
                return WalkUsingDeclarationRegion(nodes, source, node, n, state)
            }

            if !WalkStatement(nodes, source, child, state) {
                return false
            }

            n = n + 1
        }

        return true
    }

    // A `using` INSIDE A GENERATOR BODY IS A `try`/`finally` THAT WRITES ITSELF. It takes a region
    // ordinal exactly as a written `try` does, because the resume machinery cares about the region and
    // not about which keyword opened it.
    //
    // The RESOURCE is acquired OUTSIDE the region — before its entry label — so a resume, which
    // branches straight to that label, never acquires a second resource and never leaks the first.
    static func WalkUsingStatement(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState): bool {
        if nodes.ChildCount(node) != 2 {
            // A using DECLARATION reaches the block walk, which opens the region around its siblings.
            // One that reaches HERE is the brace-less body of an `if` or a loop, where the region it
            // guards is empty — a shape with no reason to exist inside a generator.
            state.Decline("emit.iterator.unsupported-shape", "a `using` declaration with no block is not lowered in this position; write `using r := … { … }` with a block")
            return false
        }

        if !BeginUsingResourceWalk(nodes, source, node, state) {
            return false
        }

        region := state.TryRegionCount
        state.TryRegionParents[region] = state.CurrentRegion
        state.TryRegionCount = state.TryRegionCount + 1
        awaited := nodes.Kind(node) == ColumnarStatementNodeKind.AwaitUsingStatement
        if awaited && !DeclareHoistedHandlerFields(region, state) {
            return false
        }
        enclosing := state.CurrentRegion
        state.CurrentRegion = region
        bodyFalls := WalkStatement(nodes, source, nodes.Child(node, 1), state)
        state.CurrentRegion = enclosing
        if state.Declined {
            return false
        }

        WalkAwaitedRelease(awaited, state)
        return bodyFalls
    }

    // THE RELEASE OF AN `await using` IS A SUSPENSION, and it is numbered like every other one: after
    // the body's, because that is where emission writes it. Its home region is the ENCLOSING one —
    // the handler stands OUTSIDE the region it releases, which is the whole of what hoisting means.
    static func WalkAwaitedRelease(awaited: bool, state: ColumnarIteratorWalkState) {
        if !awaited {
            return
        }
        state.AwaitCount = state.AwaitCount + 1
        state.ResumeCount = state.ResumeCount + 1
        state.ResumeRegions[state.ResumeCount] = state.CurrentRegion
    }

    static func WalkUsingDeclarationRegion(nodes: ColumnarNodeTable, source: string, blockNode: int, ordinal: int, state: ColumnarIteratorWalkState): bool {
        usingNode := nodes.Child(blockNode, ordinal)
        if !BeginUsingResourceWalk(nodes, source, usingNode, state) {
            return false
        }

        region := state.TryRegionCount
        state.TryRegionParents[region] = state.CurrentRegion
        state.TryRegionCount = state.TryRegionCount + 1
        awaited := nodes.Kind(usingNode) == ColumnarStatementNodeKind.AwaitUsingStatement
        if awaited && !DeclareHoistedHandlerFields(region, state) {
            return false
        }
        enclosing := state.CurrentRegion
        state.CurrentRegion = region
        restFalls := WalkBlockChildrenFrom(nodes, source, blockNode, ordinal + 1, state)
        state.CurrentRegion = enclosing
        if state.Declined {
            return false
        }

        WalkAwaitedRelease(awaited, state)
        return restFalls
    }

    // The resource, hoisted. A BOUND resource is an ordinary local declaration and is walked as one; an
    // unbound one still needs a field to be read from in the handler, so it is given a synthesized name
    // numbered in walk order.
    static func BeginUsingResourceWalk(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState): bool {
        if nodes.Kind(node) == ColumnarStatementNodeKind.AwaitUsingStatement && !state.IsAsync {
            state.Decline("emit.iterator.async-await-unsupported", "`await using` is only valid inside an `async func*` body")
            return false
        }

        resourceNode := nodes.Child(node, 0)
        resourceKind := nodes.Kind(resourceNode)
        if resourceKind == ColumnarStatementNodeKind.VariableDeclarationStatement || resourceKind == ColumnarStatementNodeKind.TypedLocalDeclaration {
            return WalkStatement(nodes, source, resourceNode, state)
        }

        WalkBoundValue(nodes, source, resourceNode, state)
        if state.Declined {
            return false
        }

        state.AddLocal(UsingResourceFieldName(state.UsingResourceCount), UnresolvedCanonical())
        state.UsingResourceCount = state.UsingResourceCount + 1
        return !state.Declined
    }

    // The field an UNBOUND `using` resource lives in. Numbered in walk order, so classification and
    // emission name the same field without either one telling the other.
    static func UsingResourceFieldName(ordinal: int): string {
        return "<>__using" + ordinal.ToString()
    }

    // THE TWO FIELDS A HOISTED HANDLER NEEDS, and why a handler that awaits needs any at all.
    //
    // A suspension has to leave the method with an EMPTY evaluation stack and come back through the
    // state dispatch — and a dispatch cannot branch INTO a protected region. So an `await` written
    // inside a `finally` can never run inside the region it guards: the handler body is HOISTED out,
    // to the ordinary code just past the region's end, which is exactly what Roslyn's
    // `AsyncMethodToStateMachineRewriter.VisitTryStatement` does.
    //
    // Hoisting costs the two things a real `finally` gave for free. The exception in flight no longer
    // survives the region on its own, so a catch-all parks it in `<>__pending{k}` (an
    // `ExceptionDispatchInfo`, so the original stack trace is preserved when it is re-raised AFTER the
    // handler has run). And a branch OUT of the statement — a `yield break`, or the unwind of an
    // abandoned machine — can no longer jump straight to the body's end label, because that would
    // skip the hoisted handler entirely; it records where it was going in `<>__branch{k}` and leaves
    // to the region end instead, and the rows after the handler take the branch.
    //
    // Both live on the state machine because the handler itself may suspend: a plan local would not
    // survive the drive that resumes inside it.
    static func PendingExceptionFieldName(region: int): string {
        return "<>__pending" + region.ToString()
    }

    static func PendingBranchFieldName(region: int): string {
        return "<>__branch" + region.ToString()
    }

    static func SpillFieldName(ordinal: int): string {
        return "<>__spill" + ordinal.ToString()
    }

    // The parser treats an interpolated literal as one token. Parse each hole through the ordinary
    // expression kernels and inherit the containing body's binding facts so holes resolve the same
    // locals, parameters and members as expressions written directly in the iterator body.
    static func TryParseInterpolatedExpression(nodes: ColumnarNodeTable, source: string, node: int, out literal: string, out parts: List<ColumnarInterpolationPart>, out holeNodes: ColumnarNodeTable[], out holeSources: string[], out holeRoots: int[]): bool {
        holeSourceOffsets := new int[](0)
        return TryParseInterpolatedExpression(nodes, source, node, out literal, out parts, out holeNodes, out holeSources, out holeRoots, out holeSourceOffsets)
    }

    static func TryParseInterpolatedExpression(nodes: ColumnarNodeTable, source: string, node: int, out literal: string, out parts: List<ColumnarInterpolationPart>, out holeNodes: ColumnarNodeTable[], out holeSources: string[], out holeRoots: int[], out holeSourceOffsets: int[]): bool {
        literal = ""
        parts = new List<ColumnarInterpolationPart>()
        holeNodes = new ColumnarNodeTable[](0)
        holeSources = new string[](0)
        holeRoots = new int[](0)
        holeSourceOffsets = new int[](0)
        if nodes == null || source == null || node < 0 || node >= nodes.Kinds.Length {
            return false
        }
        valueStart := nodes.ValueStart(node)
        valueLength := nodes.ValueLengths[node]
        // Type-reference rows share this compact node table. Their integer kind can overlap the
        // expression-kind ledger, but they have no value slice; only source-backed string tokens
        // can be interpolation candidates.
        if valueStart < 0 || valueLength < 0 || valueStart + valueLength > source.Length {
            return false
        }
        literal = source.Substring(valueStart, valueLength)
        if literal.Length == 0 || literal[0] != '$' || !ColumnarInterpolationSplitter.TrySplit(literal, parts) {
            return false
        }
        holeCount := 0
        for part in parts {
            if part.IsHole {
                holeCount += 1
            }
        }
        if holeCount == 0 {
            return false
        }
        holeNodes = new ColumnarNodeTable[](holeCount)
        holeSources = new string[](holeCount)
        holeRoots = new int[](holeCount)
        holeSourceOffsets = new int[](holeCount)
        parentSourceOffset := nodes.ValueStart(node)
        holeIndex := 0
        for part in parts {
            if !part.IsHole {
                continue
            }
            parsedNodes: ColumnarNodeTable = null
            parsedRoot := -1
            if !ColumnarProgramInputBuilder.TryBuildExpressionNodeTable(part.Text, out parsedNodes, out parsedRoot) {
                return false
            }
            holeNodes[holeIndex] = ColumnarNodeTable.InheritBindingContext(parsedNodes, nodes)
            holeSources[holeIndex] = part.Text
            holeRoots[holeIndex] = parsedRoot
            holeSourceOffsets[holeIndex] = parentSourceOffset + part.SourceOffset
            holeIndex += 1
        }
        return true
    }

    static func DeclareHoistedHandlerFields(region: int, state: ColumnarIteratorWalkState): bool {
        state.AddLocal(PendingExceptionFieldName(region), UnresolvedCanonical())
        state.AddLocal(PendingBranchFieldName(region), "int")
        return !state.Declined
    }

    static func WalkTryStatement(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState): bool {
        childCount := nodes.ChildCount(node)
        if childCount < 1 || nodes.Kind(nodes.Child(node, 0)) != 25 {
            state.Decline("emit.iterator.unsupported-shape", "unsupported try statement in an iterator body")
            return false
        }
        finallyNode := 0 - 1
        handlerEnd := childCount
        if childCount >= 2 && nodes.Kind(nodes.Child(node, childCount - 1)) == 25 {
            finallyNode = nodes.Child(node, childCount - 1)
            handlerEnd = childCount - 1
        }
        catchCount := handlerEnd - 1
        hasAwaitingCatch := false
        tryBlock := nodes.Child(node, 0)
        if ContainsYieldReturn(nodes, tryBlock) && catchCount > 0 {
            state.Decline("emit.iterator.unsupported-shape", YieldInTryWithCatchMessage())
            return false
        }
        c := 1
        while c < handlerEnd {
            if ContainsYieldReturn(nodes, nodes.Child(node, c)) {
                state.Decline("emit.iterator.unsupported-shape", YieldInHandlerMessage("catch"))
                return false
            }
            if ContainsAwait(nodes, ColumnarCatchClauseFacts.BodyNode(nodes, nodes.Child(node, c))) {
                hasAwaitingCatch = true
            }
            c = c + 1
        }
        if finallyNode >= 0 && ContainsYield(nodes, finallyNode) {
            state.Decline("emit.iterator.unsupported-shape", YieldInHandlerMessage("finally"))
            return false
        }
        hoistedFinally := finallyNode >= 0 && ContainsAwait(nodes, finallyNode)
        if hasAwaitingCatch && !state.IsAsync {
            state.Decline("emit.iterator.async-await-unsupported", "an `await` inside a `catch` handler requires an async iterator")
            return false
        }
        if hoistedFinally && !state.IsAsync {
            state.Decline("emit.iterator.async-await-unsupported", AwaitInHandlerMessage("finally"))
            return false
        }
        if catchCount == 0 && finallyNode < 0 {
            state.Decline("emit.iterator.unsupported-shape", "a `try` statement needs a `catch` or a `finally` handler")
            return false
        }

        enclosing := state.CurrentRegion
        region := state.TryRegionCount
        state.TryRegionParents[region] = enclosing
        state.TryRegionCount = state.TryRegionCount + 1
        catchRegion := enclosing
        if hasAwaitingCatch && finallyNode >= 0 {
            // The synthetic finally region surrounds the synthetic catch region. Try-body awaits
            // resume through both entries; source catch awaits resume inside only the outer region.
            catchRegion = region
            innerRegion := state.TryRegionCount
            state.TryRegionParents[innerRegion] = region
            state.TryRegionCount = state.TryRegionCount + 1
            if !DeclareHoistedHandlerFields(region, state) || !DeclareHoistedHandlerFields(innerRegion, state) {
                return false
            }
        } else if (hoistedFinally || hasAwaitingCatch) && !DeclareHoistedHandlerFields(region, state) {
            return false
        }

        bodyRegion := region
        if hasAwaitingCatch && finallyNode >= 0 {
            bodyRegion = region + 1
        }
        state.CurrentRegion = bodyRegion
        tryFalls := WalkStatement(nodes, source, tryBlock, state)
        state.CurrentRegion = catchRegion
        if state.Declined {
            state.CurrentRegion = enclosing
            return false
        }

        handlersFall := false
        c = 1
        while c < handlerEnd {
            clause := nodes.Child(node, c)
            if nodes.Kind(clause) != ColumnarStatementNodeKind.CatchClause || nodes.ChildCount(clause) < 1 {
                state.Decline("emit.iterator.unsupported-shape", "unsupported catch clause in an iterator body")
                state.CurrentRegion = enclosing
                return false
            }
            state.AddLocal(CatchBindingName(nodes, source, clause, state.CatchCount), CatchTypeCanonical(nodes, source, clause))
            state.CatchCount = state.CatchCount + 1
            if state.Declined {
                state.CurrentRegion = enclosing
                return false
            }
            if WalkStatement(nodes, source, nodes.Child(clause, nodes.ChildCount(clause) - 1), state) {
                handlersFall = true
            }
            if state.Declined {
                state.CurrentRegion = enclosing
                return false
            }
            c = c + 1
        }
        state.CurrentRegion = enclosing
        if finallyNode >= 0 {
            finallyFalls := WalkStatement(nodes, source, finallyNode, state)
            if !finallyFalls && !state.IsAsync {
                // An unconditional throw is legal in C# and ends every path through the statement.
                // Ordinary async bodies retain it in a CLR finally; an awaiting handler is emitted
                // outside the protected region, where its throw reaches the outer async exception
                // handler and replaces any exception parked for the pending exit.
                state.Decline("emit.iterator.unsupported-shape", "a `finally` handler that cannot complete is not lowered in an iterator body")
                return false
            }
            if state.Declined {
                return false
            }
        }
        return tryFalls || handlersFall
    }

    // The name the caught exception is hoisted under: the clause's own variable when it binds one,
    // and a synthesized slot otherwise — the handler still needs a typed place to put the exception
    // the runtime hands it, because a state machine's bindings are fields.
    static func CatchBindingName(nodes: ColumnarNodeTable, source: string, clause: int, ordinal: int): string {
        binding := ColumnarCatchClauseFacts.BindingNode(nodes, clause)
        if binding >= 0 {
            return nodes.Text(source, binding)
        }
        return "<>__exception" + ordinal.ToString()
    }

    // The exception type a catch clause selects. A bare `catch` selects `System.Exception`, exactly
    // as it does in an ordinary body.
    static func CatchTypeCanonical(nodes: ColumnarNodeTable, source: string, clause: int): string {
        if nodes.ValueStart(clause) >= 0 {
            return DeclaredTypeCanonical(nodes.Text(source, clause))
        }
        return "System.Exception"
    }

    // A TYPE THE AUTHOR WROTE, as the canonical every resolver reads: whitespace removed (canonicals
    // never contain spaces, so `(int, string)` would otherwise split into an element ` string`) and
    // tuple element names dropped, exactly as `ColumnarIlEmitter` canonicalizes a typed local.
    static func DeclaredTypeCanonical(written: string): string {
        return ColumnarTypeCanonicalizer.StripTupleElementNames(ColumnarTypeCanonicalizer.RemoveWhitespace(written)).Canonical
    }

    static func YieldInTryWithCatchMessage(): string {
        return "a `yield` cannot appear inside a `try` that declares a `catch`; a generator may only suspend inside a `try` whose only handler is `finally`"
    }

    static func YieldInHandlerMessage(handler: string): string {
        return "a `yield` cannot appear inside a `" + handler + "` handler"
    }

    static func AwaitInHandlerMessage(handler: string): string {
        return "an `await` inside a `" + handler + "` handler is not yet lowered: a suspension there has no resume point to return to"
    }

    // THE EXPRESSION WALK NO LONGER CLASSIFIES VALUES, AND THAT IS THE POINT OF THIS OWNER.
    //
    // An iterator body's expressions are ORDINARY expressions: a call, a `new`, an array literal, an
    // indexer, a member access, a binary. Deciding which of those a body may contain is a question with
    // exactly one owner — `ColumnarMethodBodyPlanner`'s expression door and the planners behind it —
    // and that owner needs live CLR handles this pass does not have. So classification walks an
    // expression only for the two things that are the STATE MACHINE'S own business and cannot be seen
    // later: a suspension point (`await`) that consumes a resume state, and a postfix step whose target
    // must be a writable hoisted binding. Everything else is admitted here and answered, precisely, by
    // the expression owner at realization.
    static func WalkExpression(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState) {
        if state.Declined {
            return
        }
        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.StringLiteralExpression {
            literal := ""
            parts := new List<ColumnarInterpolationPart>()
            holeNodes := new ColumnarNodeTable[](0)
            holeSources := new string[](0)
            holeRoots := new int[](0)
            holeSourceOffsets := new int[](0)
            if TryParseInterpolatedExpression(nodes, source, node, out literal, out parts, out holeNodes, out holeSources, out holeRoots, out holeSourceOffsets) {
                hasAwaitedHole := false
                hole := 0
                while hole < holeRoots.Length {
                    if ContainsAwait(holeNodes[hole], holeRoots[hole]) {
                        hasAwaitedHole = true
                    }
                    hole += 1
                }
                if hasAwaitedHole {
                    hole = 0
                    while hole < holeRoots.Length {
                        state.AddLocal(SpillFieldName(state.SpillCount), UnresolvedCanonical())
                        state.SpillCount += 1
                        hole += 1
                    }
                }
                hole = 0
                while hole < holeRoots.Length {
                    WalkExpression(holeNodes[hole], holeSources[hole], holeRoots[hole], state)
                    if state.Declined {
                        return
                    }
                    hole += 1
                }
                return
            }
        }
        if kind == ColumnarExpressionNodeKind.AwaitExpression {
            // `await` reaches WalkExpression only in a VALUE position (initializer, yield value,
            // operand); suspension points are statement-position unit awaits handled by WalkStatement.
            if !state.IsAsync {
                state.Decline("emit.iterator.unsupported-shape", "`await` is only valid inside an async iterator body")
                return
            }
            WalkAwait(nodes, source, node, state)
            return
        }
        if kind == ColumnarExpressionNodeKind.PostfixUnary {
            // postfix `++`/`--` in VALUE position (`yield i++`): pushes the pre-step value, then steps
            // the binding — the same target admission as the statement form.
            WalkPostfixStep(nodes, source, node, state)
            return
        }
        if kind == ColumnarExpressionNodeKind.CallExpression {
            hasAwaitedArgument := false
            argument := 1
            while argument < nodes.ChildCount(node) {
                if ContainsAwait(nodes, nodes.Child(node, argument)) {
                    hasAwaitedArgument = true
                    break
                }
                argument += 1
            }
            if hasAwaitedArgument {
                // Calls evaluate their receiver before arguments. Reserve a receiver slot even for
                // statically bound calls; the append owner knows whether an actual receiver is on
                // the stack and uses this prefix only when one must survive an awaited argument.
                state.AddLocal(SpillFieldName(state.SpillCount), UnresolvedCanonical())
                state.SpillCount += 1
                argument = 1
                while argument < nodes.ChildCount(node) {
                    state.AddLocal(SpillFieldName(state.SpillCount), UnresolvedCanonical())
                    state.SpillCount += 1
                    argument += 1
                }
            }
        }
        if kind == ColumnarExpressionNodeKind.ArrayLiteralExpression && ContainsAwait(nodes, node) {
            // An array literal with a suspending element holds the array in a machine field while
            // its elements are evaluated (`ColumnarConstructionPlanner.TryAppendAwaitSpilledInferredArray`).
            state.AddLocal(SpillFieldName(state.SpillCount), UnresolvedCanonical())
            state.SpillCount += 1
        }
        if kind == ColumnarExpressionNodeKind.IndexAccessExpression && nodes.ChildCount(node) == 2 && ContainsAwait(nodes, nodes.Child(node, 1)) {
            // Index evaluation follows receiver evaluation. If the selector suspends, preserve the
            // receiver in the same left-to-right order as a call receiver or earlier argument.
            state.AddLocal(SpillFieldName(state.SpillCount), UnresolvedCanonical())
            state.SpillCount += 1
        }
        if kind == ColumnarExpressionNodeKind.BinaryExpression && nodes.ChildCount(node) == 2 && !ColumnarConditionalPlanner.IsShortCircuitBinary(nodes, source, node) && !ColumnarConditionalPlanner.IsNullCoalesceBinary(nodes, source, node) && ContainsAwait(nodes, nodes.Child(node, 1)) {
            state.AddLocal(SpillFieldName(state.SpillCount), UnresolvedCanonical())
            state.SpillCount += 1
        }
        if ColumnarLambdaNodeFacts.IsLambda(kind) {
            WalkLambda(nodes, source, node, state)
            return
        }
        c := 0
        while c < nodes.ChildCount(node) {
            WalkExpression(nodes, source, nodes.Child(node, c), state)
            if state.Declined {
                return
            }
            c = c + 1
        }
    }

    // `<ident>++` / `<ident>--`: a step of a bound (writable) int binding — the only stepped canonical
    // the emitted ldc.i4 arithmetic is correct for. Enclosing member targets stay read-only, exactly
    // like the assignment rule.
    static func WalkPostfixStep(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState) {
        op := nodes.Text(source, node)
        if nodes.ChildCount(node) != 1 || (op != "++" && op != "--") {
            state.Decline("emit.iterator.unsupported-shape", "unsupported postfix mutation in an iterator body")
            return
        }
        target := nodes.Child(node, 0)
        if nodes.Kind(target) == ColumnarExpressionNodeKind.IndexAccessExpression && !ContainsAwait(nodes, target) {
            WalkExpression(nodes, source, target, state)
            return
        }
        if nodes.Kind(target) != ColumnarExpressionNodeKind.IdentifierExpression {
            state.Decline("emit.iterator.unsupported-shape", "a postfix step target must be a bound identifier in an iterator body")
            return
        }
        name := nodes.Text(source, target)
        // A binding or an enclosing member: which of the two the name means where it is written is
        // the emission's question, and both are int-stepped the same way.
        canonical := state.LookupReadCanonical(name)
        if canonical == "" {
            state.Decline("emit.iterator.unsupported-shape", "postfix step of an unbound or read-only identifier '" + name + "' in an iterator body")
            return
        }
        // A binding whose type is resolved at realization is admitted here and type-checked there,
        // against the field's exact CLR type rather than against a spelling.
        if canonical != "int" && !IsUnresolvedCanonical(canonical) {
            state.Decline("emit.iterator.unsupported-shape", "postfix step over a non-int binding ('" + name + "': '" + canonical + "') is not yet lowered in an iterator body")
        }
    }

    // A LAMBDA INSIDE A GENERATOR BODY. Outside bindings already live on the state machine,
    // including an instance generator's captured receiver in `<>__this`. A lambda using only those
    // bindings can use the machine directly as its closure owner.
    //
    // A loop-declared capture needs different storage: classification records it so realization can
    // allocate a fresh StrongBox for each iteration and snapshot that box reference into the lambda's
    // display. Locals declared outside loops remain fields on the machine and stay shared.
    static func WalkLambda(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState) {
        childCount := nodes.ChildCount(node)
        if childCount < 1 {
            state.Decline("emit.iterator.lambda-unsupported", "malformed lambda in an iterator body")
            return
        }
        bodyNode := nodes.Child(node, childCount - 1)
        RecordCapturedLoopLocals(nodes, source, node, state)
        if ColumnarLambdaNodeFacts.IsAsyncLambda(nodes.Kind(node)) {
            // Every await in this subtree belongs to the synthesized lambda method and consumes no
            // resume state from the enclosing iterator. Keep walking for captures and mutations,
            // while leaving the lambda body's own await admission to realization.
            WalkAsyncLambdaExpression(nodes, source, bodyNode, state)
            return
        }
        WalkExpression(nodes, source, bodyNode, state)
    }

    static func WalkAsyncLambdaExpression(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState) {
        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.PostfixUnary {
            WalkPostfixStep(nodes, source, node, state)
            return
        }
        if ColumnarLambdaNodeFacts.IsLambda(kind) {
            WalkLambda(nodes, source, node, state)
            return
        }
        child := 0
        while child < nodes.ChildCount(node) {
            WalkAsyncLambdaExpression(nodes, source, nodes.Child(node, child), state)
            if state.Declined {
                return
            }
            child = child + 1
        }
    }

    // Every name the lambda reads that is a hoisted local declared inside a loop. The lambda's own
    // parameters shadow the body's bindings and are skipped. Realization gives each recorded name a
    // fresh StrongBox per iteration, then snapshots those box references into the lambda display.
    static func RecordCapturedLoopLocals(nodes: ColumnarNodeTable, source: string, lambda: int, state: ColumnarIteratorWalkState) {
        childCount := nodes.ChildCount(lambda)
        parameterNames := new HashSet<string>(StringComparer.Ordinal)
        p := 0
        while p < childCount - 1 {
            parameterNames.Add(nodes.Text(source, nodes.Child(lambda, p)))
            p = p + 1
        }
        loopLocals := new HashSet<string>(StringComparer.Ordinal)
        local := 0
        while local < state.LocalCount {
            if state.LocalLoopDepths[local] > 0 {
                loopLocals.Add(state.LocalNames[local])
            }
            local = local + 1
        }
        captures := ColumnarLambdaPlacementPlanner.PlanCaptureSet(nodes, source, nodes.Child(lambda, childCount - 1), parameterNames, loopLocals)
        for capture in captures {
            state.RecordLoopCapture(capture)
        }
    }

    // A LOOP BODY, walked one nesting level deeper. The depth is what the lambda-capture rule reads:
    // a local declared here is one field re-used by every iteration, so a closure created here cannot
    // be given the fresh binding per iteration the language promises.
    static func WalkLoopBody(nodes: ColumnarNodeTable, source: string, bodyNode: int, state: ColumnarIteratorWalkState): bool {
        state.LoopDepth = state.LoopDepth + 1
        fell := WalkStatement(nodes, source, bodyNode, state)
        state.LoopDepth = state.LoopDepth - 1
        return fell
    }

    // A VALUE WHOSE RESULT IS BOUND — the initializer of a declaration, the right-hand side of an
    // assignment to a binding, the operand of a `yield`. These are the positions where an `await` can
    // be the WHOLE value, and therefore the positions where a suspension point has somewhere to put
    // its result: the awaited value lands in the storage the statement already names, so the
    // suspension needs no spill slot of its own. When an `await` is nested inside a larger expression,
    // the walk reserves spill fields for earlier values that must survive the suspension; the value
    // emitter fills and reloads those fields in written evaluation order.
    static func WalkBoundValue(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState) {
        if nodes.Kind(node) == ColumnarExpressionNodeKind.AwaitExpression {
            if !state.IsAsync {
                state.Decline("emit.iterator.unsupported-shape", "`await` is only valid inside an async iterator body")
                return
            }
            WalkAwait(nodes, source, node, state)
            return
        }
        WalkExpression(nodes, source, node, state)
    }

    // AN `await <operand>` — a suspension point that resumes at its own state, exactly like a
    // `yield return`. Classification counts it and walks the operand as the ORDINARY expression it
    // is; WHICH awaitable it names, and therefore which awaiter type the machine hoists, is a
    // question that needs live CLR handles, so the emission asks the awaitable pattern
    // (`GetAwaiter()` / `IsCompleted` / `GetResult()` / `INotifyCompletion`) of whatever the
    // operand's planned type turns out to be.
    static func WalkAwait(nodes: ColumnarNodeTable, source: string, node: int, state: ColumnarIteratorWalkState) {
        if nodes.ChildCount(node) != 1 {
            state.Decline("emit.iterator.async-await-unsupported", "malformed await expression in an async iterator body")
            return
        }
        state.AwaitCount = state.AwaitCount + 1
        state.ResumeCount = state.ResumeCount + 1
        state.ResumeRegions[state.ResumeCount] = state.CurrentRegion
        WalkExpression(nodes, source, nodes.Child(node, 0), state)
    }

    // THE MARKER FOR A HOISTED FIELD WHOSE TYPE REALIZATION RESOLVES. Classification owns a hoisted
    // field's name, role and position; its CLR TYPE is whatever the one expression owner says the
    // initializer (or the enumerated source) is, and that answer needs live handles. `?` is not a
    // spelling any source type can have, so it never collides with a written canonical.
    static func UnresolvedCanonical(): string {
        return "?"
    }

    static func IsUnresolvedCanonical(canonical: string): bool {
        return canonical == "?"
    }

    // ---- return-canonical parsing ----

    // A sequence return canonical with its trailing `?` removed. Every sequence a state machine can
    // return is an interface, so the annotation never changes the CLR type.
    static func WithoutReferenceNullableAnnotation(canonical: string): string {
        if canonical.Length > 1 && canonical[canonical.Length - 1] == '?' {
            return canonical.Substring(0, canonical.Length - 1)
        }
        return canonical
    }

    static func SequenceNameOf(sourceCanonical: string): string {
        returnCanonical := WithoutReferenceNullableAnnotation(sourceCanonical)
        openIndex := IndexOfChar(returnCanonical, '<')
        if openIndex <= 0 {
            return returnCanonical
        }
        return returnCanonical.Substring(0, openIndex)
    }

    static func SequenceElementOf(sourceCanonical: string): string {
        returnCanonical := WithoutReferenceNullableAnnotation(sourceCanonical)
        openIndex := IndexOfChar(returnCanonical, '<')
        if openIndex < 0 || returnCanonical.Length == 0 || returnCanonical[returnCanonical.Length - 1] != '>' {
            return ""
        }
        inner := returnCanonical.Substring(openIndex + 1, returnCanonical.Length - openIndex - 2)
        // A single, non-empty type argument only (multiple arguments are not a sequence element).
        if inner.Length == 0 || IndexOfTopLevelComma(inner) >= 0 {
            return ""
        }
        return inner
    }

    static func UnqualifiedName(name: string): string {
        lastDot := -1
        i := 0
        while i < name.Length {
            if name[i] == '.' {
                lastDot = i
            }
            i = i + 1
        }
        if lastDot >= 0 && lastDot + 1 < name.Length {
            return name.Substring(lastDot + 1)
        }
        return name
    }

    // The element canonical of a single-dimensional array canonical ("int[]" -> "int"); "" otherwise.
    static func ArrayElementCanonicalOf(canonical: string): string {
        if canonical.Length < 3 || canonical[canonical.Length - 2] != '[' || canonical[canonical.Length - 1] != ']' {
            return ""
        }
        return canonical.Substring(0, canonical.Length - 2)
    }

    // The element canonical of an enumerator-lowered sequence source: "IEnumerable<X>" or "List<X>"
    // (List<T> implements IEnumerable<T>, so both route through the same interface calls); "" otherwise.
    static func EnumerableElementCanonicalOf(sourceCanonical: string): string {
        canonical := WithoutReferenceNullableAnnotation(sourceCanonical)
        element := GenericArgumentCanonicalOf(canonical, "IEnumerable<")
        if element != "" {
            return element
        }
        return GenericArgumentCanonicalOf(canonical, "List<")
    }

    // The element canonical of a hoisted enumerator field canonical ("IEnumerator<X>" -> "X").
    static func EnumeratorElementCanonicalOf(canonical: string): string {
        return GenericArgumentCanonicalOf(canonical, "IEnumerator<")
    }

    static func GenericArgumentCanonicalOf(canonical: string, prefix: string): string {
        if canonical.Length <= prefix.Length + 1 || canonical.Substring(0, prefix.Length) != prefix || canonical[canonical.Length - 1] != '>' {
            return ""
        }
        inner := canonical.Substring(prefix.Length, canonical.Length - prefix.Length - 1)
        if inner.Length == 0 || IndexOfChar(inner, '<') >= 0 || IndexOfTopLevelComma(inner) >= 0 {
            return ""
        }
        return inner
    }

    // True when the body contains any yield statement (kind 72) — the structural mark of a generator
    // body, used to classify type-member generators whose modifier facts do not reach the emit host.
    static func ContainsYield(nodes: ColumnarNodeTable, node: int): bool {
        if nodes.Kind(node) == ColumnarExpressionNodeKind.YieldExpression {
            return true
        }
        c := 0
        while c < nodes.ChildCount(node) {
            if ContainsYield(nodes, nodes.Child(node, c)) {
                return true
            }
            c = c + 1
        }
        return false
    }

    // `yield break` exits synchronously and is legal in a try/catch or catch body. Only `yield
    // return` suspends there; both forms remain forbidden in a finally handler.
    static func ContainsYieldReturn(nodes: ColumnarNodeTable, node: int): bool {
        if nodes.Kind(node) == ColumnarExpressionNodeKind.YieldExpression && nodes.ChildCount(node) == 1 {
            return true
        }
        c := 0
        while c < nodes.ChildCount(node) {
            if ContainsYieldReturn(nodes, nodes.Child(node, c)) {
                return true
            }
            c = c + 1
        }
        return false
    }

    // Does this subtree contain a suspension that is an `await`? A handler position — a `catch` or a
    // `finally` body — is where the question matters: a suspension there has no resume label to come
    // back to, because resuming would re-enter the protected region the handler is unwinding.
    static func ContainsAwait(nodes: ColumnarNodeTable, node: int): bool {
        // An await in a lambda body runs only when the delegate is invoked. It is not a suspension
        // of the surrounding expression, just as the classifier treats async-lambda awaits as
        // belonging to the lambda's own state machine.
        if ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(node)) {
            return false
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.AwaitExpression {
            return true
        }
        c := 0
        while c < nodes.ChildCount(node) {
            if ContainsAwait(nodes, nodes.Child(node, c)) {
                return true
            }
            c = c + 1
        }
        return false
    }

    // Array elements the MoveNext lowering has a typed ldelem opcode for.
    static func IsLowerableArrayElementCanonical(element: string): bool {
        return element == "int" || element == "long" || element == "float" || element == "double" || element == "bool" || element == "char" || element == "string"
    }

    static func IndexOfChar(value: string, target: char): int {
        i := 0
        while i < value.Length {
            if value[i] == target {
                return i
            }
            i = i + 1
        }
        return -1
    }

    // A comma nested in a generic argument list, a tuple `(int, string)` or an array rank `[,]` is
    // part of one type, not a separator between two.
    static func IndexOfTopLevelComma(value: string): int {
        depth := 0
        i := 0
        while i < value.Length {
            ch := value[i]
            if ch == '<' || ch == '(' || ch == '[' {
                depth = depth + 1
            } else if ch == '>' || ch == ')' || ch == ']' {
                depth = depth - 1
            } else if ch == ',' && depth == 0 {
                return i
            }
            i = i + 1
        }
        return -1
    }
}

// ---- sub-slice 3b: member body-plan generation ----

// The handles the C# host passes back after defining the state-machine type, its fields, and methods
// from the 3a facts. Field handles are parallel to ColumnarIteratorShape.FieldNames (state, current, then
// captured parameters, then hoisted locals), so a body identifier resolves to a field by that name.
class ColumnarAsyncBuilderMethodBridges {
    AwaitOnCompleted: MethodInfo
    AwaitUnsafeOnCompleted: MethodInfo
    Start: MethodInfo
    Create: MethodInfo
    GetTask: MethodInfo
    SetException: MethodInfo
    SetResult: MethodInfo
    SetStateMachine: MethodInfo

    constructor(awaitOnCompleted: MethodInfo, awaitUnsafeOnCompleted: MethodInfo, start: MethodInfo, create: MethodInfo, getTask: MethodInfo, setException: MethodInfo, setResult: MethodInfo, setStateMachine: MethodInfo) {
        AwaitOnCompleted = awaitOnCompleted
        AwaitUnsafeOnCompleted = awaitUnsafeOnCompleted
        Start = start
        Create = create
        GetTask = getTask
        SetException = setException
        SetResult = setResult
        SetStateMachine = setStateMachine
    }
}

// An async lambda discovered while a state-machine body is being planned. The Plan assembly owns
// the lambda's selected method and capture handles; the Emit assembly realizes its task state machine
// after the parent body plan has registered the request.
class ColumnarIteratorAsyncLambdaRequest {
    Node: int
    Ordinal: int
    BodyNode: int
    Kickoff: MethodBuilder
    OwnerType: TypeBuilder
    OwnerIsValueType: bool
    ParameterNames: string[]
    ParameterTypes: Type[]
    ResultType: Type
    WrappedType: Type
    EnclosingFieldNames: string[]
    EnclosingFields: FieldInfo[]
    KickoffReceiverField: FieldInfo?
    AsyncClosureBoxNames: string[]
    AsyncClosureBoxFields: FieldInfo[]

    constructor(node: int, ordinal: int, bodyNode: int, kickoff: MethodBuilder, ownerType: TypeBuilder, ownerIsValueType: bool, parameterNames: string[], parameterTypes: Type[], resultType: Type, wrappedType: Type, enclosingFieldNames: string[], enclosingFields: FieldInfo[], asyncClosureBoxNames: string[], asyncClosureBoxFields: FieldInfo[], kickoffReceiverField: FieldInfo? = null) {
        Node = node
        Ordinal = ordinal
        BodyNode = bodyNode
        Kickoff = kickoff
        OwnerType = ownerType
        OwnerIsValueType = ownerIsValueType
        ParameterNames = parameterNames
        ParameterTypes = parameterTypes
        ResultType = resultType
        WrappedType = wrappedType
        EnclosingFieldNames = enclosingFieldNames
        EnclosingFields = enclosingFields
        KickoffReceiverField = kickoffReceiverField
        AsyncClosureBoxNames = asyncClosureBoxNames
        AsyncClosureBoxFields = asyncClosureBoxFields
    }
}

class ColumnarIteratorEmitContext {
    Nodes: ColumnarNodeTable
    Source: string
    BodyRoot: int
    Shape: ColumnarIteratorShape
    StateMachineType: Type
    ElementType: Type
    FieldNames: string[]
    Fields: FieldInfo[]
    DefinitionFields: FieldInfo[]
    StructuralTypeReferences: ColumnarStructuralTypeReferenceTable
    Constructor: ConstructorInfo?
    // Instance-iterator extras (empty for top-level machines): the enclosing type plus its readable
    // field / callable method handles, and the canonical->runtime-type table for sequence elements.
    EnclosingType: Type?
    EnclosingFieldNames: string[]
    EnclosingFields: FieldInfo[]
    EnclosingFieldCanonicals: string[]
    // Async-machine extra: the MoveNextCore handle MoveNextAsync's plan drives (null for sync machines).
    CoreMethod: MethodInfo?
    // The machine's own MoveNext, published once the realization has defined it. `Dispose` drives it
    // in dispose mode to unwind a machine abandoned inside a protected region; a machine that cannot
    // suspend inside one never reads it.
    MoveNextMethod: MethodInfo?
    // The body's ORDINARY-EXPRESSION scope: the state machine's name bindings expressed as the one
    // fragment-binding contract, so every value in the body reaches the single expression owner.
    Scope: ColumnarIteratorBodyScope?
    // The live machine builder and — for a generic machine — the instantiation its member handles are
    // taken on. A hoisted local's CLR type is known only once its initializer has been planned, so its
    // field is DEFINED as the lowering reaches the declaration rather than ahead of the body.
    Builder: TypeBuilder?
    GenericMemberType: Type?
    SynthesizedTypes: List<TypeBuilder>?
    TypeParameters: Dictionary<string, Type>?
    GenericSpecialConstraints: int[]
    GenericBaseConstraints: Type?[]
    GenericInterfaceConstraints: Type[][]
    GenericParameters: Type[]
    SourceFileId: int
    DeclineSite: string
    DeclineMessage: string
    AsyncResultType: Type?
    StateMachineIsValueType: bool
    AsyncBuilderBridges: ColumnarAsyncBuilderMethodBridges?
    AsyncLambdaRequests: List<ColumnarIteratorAsyncLambdaRequest>
    AsyncCaptureBoxes: Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>
    AsyncCaptureBoxDefinitions: Dictionary<string, FieldBuilder>
    AsyncLocalFunctionCaptureNames: HashSet<string>

    constructor(nodes: ColumnarNodeTable, source: string, bodyRoot: int, shape: ColumnarIteratorShape, stateMachineType: Type, elementType: Type, fieldNames: string[], fields: FieldInfo[], structuralTypeReferences: ColumnarStructuralTypeReferenceTable, smConstructor: ConstructorInfo? = null, enclosingType: Type? = null, enclosingFieldNames: string[]? = null, enclosingFields: FieldInfo[]? = null, enclosingFieldCanonicals: string[]? = null, coreMethod: MethodInfo? = null, bodyFacts: ColumnarIteratorBodyFacts? = null, builder: TypeBuilder? = null, genericMemberType: Type? = null, typeParameters: Dictionary<string, Type>? = null, definitionFields: FieldInfo[]? = null, synthesizedTypes: List<TypeBuilder>? = null, sourceFileId: int = 0, genericSpecialConstraints: int[]? = null, genericBaseConstraints: Type?[]? = null, genericInterfaceConstraints: Type[][]? = null, genericParameters: Type[]? = null, asyncResultType: Type? = null, stateMachineIsValueType: bool = false, asyncBuilderBridges: ColumnarAsyncBuilderMethodBridges? = null) {
        Nodes = nodes
        Source = source
        BodyRoot = bodyRoot
        Shape = shape
        StateMachineType = stateMachineType
        ElementType = elementType
        FieldNames = fieldNames
        Fields = fields
        DefinitionFields = definitionFields ?? fields
        StructuralTypeReferences = structuralTypeReferences
        Constructor = smConstructor
        EnclosingType = enclosingType
        EnclosingFieldNames = enclosingFieldNames ?? new string[](0)
        EnclosingFields = enclosingFields ?? new FieldInfo[](0)
        EnclosingFieldCanonicals = enclosingFieldCanonicals ?? new string[](0)
        CoreMethod = coreMethod
        MoveNextMethod = null
        Builder = builder
        GenericMemberType = genericMemberType
        SynthesizedTypes = synthesizedTypes
        TypeParameters = typeParameters
        GenericSpecialConstraints = genericSpecialConstraints ?? System.Array.Empty<int>()
        GenericBaseConstraints = genericBaseConstraints ?? System.Array.Empty<Type?>()
        GenericInterfaceConstraints = genericInterfaceConstraints ?? System.Array.Empty<Type[]>()
        GenericParameters = genericParameters ?? System.Array.Empty<Type>()
        SourceFileId = sourceFileId
        DeclineSite = ""
        DeclineMessage = ""
        AsyncResultType = asyncResultType
        StateMachineIsValueType = stateMachineIsValueType
        AsyncBuilderBridges = asyncBuilderBridges
        AsyncLambdaRequests = new List<ColumnarIteratorAsyncLambdaRequest>()
        AsyncCaptureBoxes = new Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>(StringComparer.Ordinal)
        AsyncCaptureBoxDefinitions = new Dictionary<string, FieldBuilder>(StringComparer.Ordinal)
        AsyncLocalFunctionCaptureNames = new HashSet<string>(StringComparer.Ordinal)

        // THE BODY'S NAME BINDINGS, PUBLISHED ONCE HERE. Every field the machine already has is visible
        // to the body's own code as a field of `this`; an instance machine's enclosing members are
        // visible through the captured receiver. A machine whose program facts are not supplied — a
        // contract that exercises the member bodies rather than a program — still gets a scope, with an
        // empty declaration registry, so the ONE expression owner is reachable from every context.
        scopeTable := StructuralTypeReferences
        if scopeTable == null {
            scopeTable = new ColumnarStructuralTypeReferenceTable()
        }
        bodyScope := ColumnarIteratorBodyScope.Create(stateMachineType, bodyFacts ?? ColumnarIteratorBodyFacts.Empty(scopeTable), typeParameters, new Dictionary<string, int>(StringComparer.Ordinal), new Dictionary<string, Type>(StringComparer.Ordinal), stateMachineIsValueType, GenericParameters, GenericInterfaceConstraints)
        index := 0
        while index < FieldNames.Length && index < Fields.Length {
            if Fields[index] != null {
                bodyScope.PublishField(FieldNames[index], Fields[index])
            }
            index = index + 1
        }
        for captureName in Shape.LoopCaptureNames {
            boxName := ColumnarIteratorPlanner.LoopCaptureBoxFieldName(captureName)
            boxIndex := FieldIndex(boxName)
            valueIndex := FieldIndex(captureName)
            if boxIndex >= 0 && valueIndex >= 0 && Fields[boxIndex] != null && Fields[valueIndex] != null {
                bodyScope.PublishBoxedCapture(captureName, Fields[boxIndex], Fields[valueIndex].FieldType)
            }
        }
        index = 0
        while index < Shape.FieldNames.Length && index < Fields.Length {
            if Shape.FieldRoles[index] == ColumnarIteratorPlanner.AsyncClosureBoxFieldRole() && Fields[index] != null {
                captureName := ColumnarIteratorPlanner.AsyncClosureBoxCaptureName(Shape.FieldNames[index])
                boxType := Fields[index].FieldType
                if captureName.Length > 0 && boxType.IsGenericType && boxType.GetGenericArguments().Length == 1 {
                    bodyScope.PublishBoxedCapture(captureName, Fields[index], boxType.GetGenericArguments()[0])
                }
            }
            index += 1
        }
        if bodyScope.HasField("<>__this") {
            // A parameter is in scope for the whole body, so it hides a member of its spelling from
            // the first statement on.
            parameter := 0
            while parameter < FieldNames.Length {
                if Shape.FieldRoles[parameter] == ColumnarIteratorPlanner.CapturedParameterFieldRole() && FieldNames[parameter] != "<>__this" {
                    bodyScope.HideEnclosingMember(FieldNames[parameter])
                }
                parameter = parameter + 1
            }
            bodyScope.PublishEnclosingReceiver(bodyScope.FieldHandle("<>__this"), EnclosingFieldNames, EnclosingFields)
        }
        Scope = bodyScope
    }

    // Whether `name` written at `node` means a member of the enclosing type rather than a body binding:
    // written `this.name` — which never means a binding, member or not — or a bare name no binding of
    // that spelling hides there.
    func NamesEnclosingMember(node: int, name: string): bool {
        if ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(Nodes, Source, node) {
            return true
        }
        return EnclosingFieldIndex(name) >= 0 && RequiredScope().IsEnclosingMemberVisible(name)
    }

    Declined: bool => DeclineMessage.Length > 0

    func Decline(site: string, message: string) {
        if DeclineMessage.Length == 0 {
            DeclineSite = site
            DeclineMessage = message
        }
    }

    // Whether a value of `valueType` can live in a field of `fieldType` without a conversion the store
    // itself would have to emit. Identity always; a reference widening when both handles are baked (a
    // builder-bound handle cannot answer `IsAssignableFrom` at all under persisted emit, so identity is
    // the only answer it gets).
    static func IsStorableInField(fieldType: Type, valueType: Type): bool {
        if fieldType == valueType || RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(fieldType, valueType) {
            return true
        }
        // Reflection.Emit's constructed source types throw from IsAssignableFrom, including for
        // the universally valid reference conversion to object. Keep that exact widening explicit,
        // except for open generic parameters which still require a `box` conversion.
        if fieldType == typeof(object) && valueType != null && !valueType.IsValueType && !valueType.IsGenericParameter {
            return true
        }
        // A BUILDER-BOUND handle cannot answer an assignability question at all under persisted emit —
        // `TypeBuilder` and a generic instantiation over one both throw from `IsAssignableFrom` — so
        // identity is the only answer such a pair gets.
        if fieldType == null || valueType == null || RuntimeTypeShapeFacts.ContainsBuilderBoundTypeThroughElements(fieldType) || RuntimeTypeShapeFacts.ContainsBuilderBoundTypeThroughElements(valueType) || fieldType.IsValueType || valueType.IsValueType || fieldType.IsGenericParameter || valueType.IsGenericParameter {
            return false
        }
        return fieldType.IsAssignableFrom(valueType)
    }

    func RequiredScope(): ColumnarIteratorBodyScope {
        scope := Scope
        if scope == null {
            throw new InvalidOperationException("Iterator body lowering requires an expression scope.")
        }
        return scope
    }

    // Define — or reuse — the hoisted field a declaration binds, now that its value's exact CLR type is
    // known. A re-declaration of the same name in disjoint scopes shares one slot exactly when the two
    // declarations agree on the type; disagreeing declarations cannot share a CLR field and decline.
    func TryEnsureHoistedField(name: string, fieldType: Type, out field: FieldInfo): bool {
        field = null
        if fieldType == null || fieldType.FullName == "System.Void" || fieldType.IsByRef || fieldType.IsPointer {
            return false
        }
        index := 0
        while index < FieldNames.Length {
            if FieldNames[index] == name {
                existing := Fields[index]
                if existing != null {
                    // A slot that already exists — an explicitly typed declaration, a re-declaration in a
                    // disjoint scope, or a field the host supplied — keeps ITS type, and the value must
                    // be storable in it. `v := 1` then `v := true` in disjoint branches cannot share a
                    // CLR field and declines here; a declared `x: object = ...` holding a narrower value
                    // does, exactly as an assignment to that declaration would.
                    if !IsStorableInField(existing.FieldType, fieldType) {
                        return false
                    }
                    if !TryPublishLoopCaptureBox(name, existing.FieldType) {
                        return false
                    }
                    field = existing
                    return true
                }
                builder := Builder
                if builder == null {
                    throw new InvalidOperationException("Iterator body lowering requires the state-machine builder to define a hoisted field.")
                }
                defined := builder.DefineField(name, fieldType, FieldAttributes.Public)
                handle: FieldInfo = defined
                instantiation := GenericMemberType
                if instantiation != null {
                    handle = TypeBuilder.GetField(instantiation, defined)
                }
                Fields[index] = handle
                definitionHandle: FieldInfo = defined
                DefinitionFields[index] = definitionHandle
                RequiredScope().PublishField(name, handle)
                TryPublishLoopCaptureBox(name, fieldType)
                field = handle
                return true
            }
            index = index + 1
        }
        return false
    }

    func TryDefineDisjointHoistedField(uniqueName: string, fieldType: Type, out field: FieldInfo): bool {
        field = null
        if uniqueName == null || uniqueName.Length == 0 || fieldType == null || fieldType.FullName == "System.Void" || fieldType.IsByRef || fieldType.IsPointer {
            return false
        }
        builder := Builder
        if builder == null {
            throw new InvalidOperationException("Iterator body lowering requires the state-machine builder to define a hoisted field.")
        }
        defined := builder.DefineField(uniqueName, fieldType, FieldAttributes.Public)
        handle: FieldInfo = defined
        instantiation := GenericMemberType
        if instantiation != null {
            handle = TypeBuilder.GetField(instantiation, defined)
        }
        field = handle
        return true
    }

    private func FieldIndex(name: string): int {
        index := 0
        while index < FieldNames.Length {
            if FieldNames[index] == name {
                return index
            }
            index = index + 1
        }
        return 0 - 1
    }

    func IsFieldDefined(name: string): bool {
        index := FieldIndex(name)
        return index >= 0 && Fields[index] != null
    }

    func IsLoopCaptured(name: string): bool {
        for captureName in Shape.LoopCaptureNames {
            if captureName == name {
                return true
            }
        }
        return false
    }

    private func TryPublishLoopCaptureBox(name: string, valueType: Type): bool {
        if !IsLoopCaptured(name) {
            return true
        }
        boxName := ColumnarIteratorPlanner.LoopCaptureBoxFieldName(name)
        boxIndex := FieldIndex(boxName)
        if boxIndex < 0 {
            return false
        }
        boxHandle := Fields[boxIndex]
        if boxHandle == null {
            builder := Builder
            if builder == null {
                return false
            }
            boxType := ColumnarIteratorPlanner.LoopCaptureBoxType(valueType)
            defined := builder.DefineField(boxName, boxType, FieldAttributes.Public)
            boxHandle = defined
            if GenericMemberType != null {
                boxHandle = TypeBuilder.GetField(GenericMemberType, defined)
            }
            Fields[boxIndex] = boxHandle
            definitionHandle: FieldInfo = defined
            DefinitionFields[boxIndex] = definitionHandle
            RequiredScope().PublishField(boxName, boxHandle)
        }
        RequiredScope().PublishBoxedCapture(name, boxHandle, valueType)
        return true
    }

    func TryEnsureLoopCaptureBox(name: string, valueType: Type, out field: FieldInfo): bool {
        field = null
        if !TryPublishLoopCaptureBox(name, valueType) {
            return false
        }
        field = Fields[FieldIndex(ColumnarIteratorPlanner.LoopCaptureBoxFieldName(name))]
        return field != null
    }

    // An async child machine cannot retain a pointer to the enclosing value-type machine. Move captured
    // locals into StrongBox fields so the parent body and every independent child machine share one cell.
    func TryEnsureAsyncCaptureBox(name: string, valueType: Type, out field: FieldInfo): bool {
        field = null
        if RequiredScope().Bindings.BoxedCaptures.ContainsKey(name) {
            existingBoxedCapture := RequiredScope().Bindings.BoxedCaptures[name]
            field = existingBoxedCapture.BoxField
            return field != null
        }
        let existing: (BoxField: FieldInfo, ValueType: Type) = (null, null)
        if AsyncCaptureBoxes.TryGetValue(name, out existing) {
            field = existing.BoxField
            return field != null
        }
        builder := Builder
        if builder == null || !IsFieldDefined(name) {
            return false
        }
        boxType := ColumnarIteratorPlanner.LoopCaptureBoxType(valueType)
        defined := builder.DefineField(ColumnarIteratorPlanner.AsyncClosureBoxFieldName(name), boxType, FieldAttributes.Public)
        boxHandle: FieldInfo = defined
        if GenericMemberType != null {
            boxHandle = TypeBuilder.GetField(GenericMemberType, defined)
        }
        let entry: (BoxField: FieldInfo, ValueType: Type) = (boxHandle, valueType)
        AsyncCaptureBoxes[name] = entry
        AsyncCaptureBoxDefinitions[name] = defined
        RequiredScope().HideEnclosingMember(name)
        RequiredScope().PublishBoxedCapture(name, boxHandle, valueType)
        field = boxHandle
        return true
    }

    func DefinitionFieldForName(name: string): FieldInfo {
        index := FieldIndex(name)
        if index < 0 || DefinitionFields[index] == null {
            throw new InvalidOperationException("Iterator state machine has no definition field named '" + name + "'.")
        }
        return DefinitionFields[index]
    }

    func RequiredCoreMethod(): MethodInfo {
        handle := CoreMethod
        if handle == null {
            throw new InvalidOperationException("Iterator emit context carries no MoveNextCore handle.")
        }
        return handle
    }

    func HasHoistedField(name: string): bool {
        for fieldName2 in FieldNames {
            if fieldName2 == name {
                return true
            }
        }
        return false
    }

    func IsStackLocal(name: string): bool {
        for stackName in Shape.StackLocalNames {
            if stackName == name {
                return true
            }
        }
        return false
    }

    func EnclosingFieldIndex(name: string): int {
        i := 0
        while i < EnclosingFieldNames.Length {
            if EnclosingFieldNames[i] == name {
                return i
            }
            i = i + 1
        }
        return 0 - 1
    }

    func FieldForName(name: string): FieldInfo {
        i := 0
        while i < FieldNames.Length {
            if FieldNames[i] == name {
                handle := Fields[i]
                if handle == null {
                    throw new InvalidOperationException("Iterator state-machine field '" + name + "' is read before its declaration defines it.")
                }
                return handle
            }
            i = i + 1
        }
        throw new InvalidOperationException("Iterator state machine has no field named '" + name + "'.")
    }

    func FieldCanonicalForName(name: string): string {
        i := 0
        while i < FieldNames.Length {
            if FieldNames[i] == name {
                return Shape.FieldCanonicals[i]
            }
            i = i + 1
        }
        throw new InvalidOperationException("Iterator state machine has no field named '" + name + "'.")
    }

    // The state machine's `.ctor(int)` handle — required by the clone and factory plans, optional for
    // contracts that exercise only the this-relative member bodies.
    func RequiredConstructor(): ConstructorInfo {
        handle := Constructor
        if handle == null {
            throw new InvalidOperationException("Iterator emit context carries no state-machine constructor handle.")
        }
        return handle
    }
}

class ColumnarIteratorLambdaDisplay {
    Definition: TypeBuilder
    MethodOwnerType: Type
    RuntimeOwnerType: Type
    Constructor: ConstructorInfo
    RuntimeConstructor: ConstructorInfo
    MachineField: FieldInfo
    RuntimeMachineField: FieldInfo
    CaptureNames: string[]
    CaptureFields: FieldInfo[]
    RuntimeCaptureFields: FieldInfo[]
    MachineCaptureFields: FieldInfo[]
    RuntimeMachineCaptureFields: FieldInfo[]
    EnclosingReceiverField: FieldInfo?
    RuntimeEnclosingReceiverField: FieldInfo?
    RuntimeMachineReceiverField: FieldInfo?
    TypeParameters: Dictionary<string, Type>

    constructor(definition: TypeBuilder, methodOwnerType: Type, runtimeOwnerType: Type, constructorHandle: ConstructorInfo, runtimeConstructor: ConstructorInfo, machineField: FieldInfo, runtimeMachineField: FieldInfo, captureNames: string[], captureFields: FieldInfo[], runtimeCaptureFields: FieldInfo[], machineCaptureFields: FieldInfo[], runtimeMachineCaptureFields: FieldInfo[], enclosingReceiverField: FieldInfo?, runtimeEnclosingReceiverField: FieldInfo?, runtimeMachineReceiverField: FieldInfo?, typeParameters: Dictionary<string, Type>) {
        Definition = definition
        MethodOwnerType = methodOwnerType
        RuntimeOwnerType = runtimeOwnerType
        Constructor = constructorHandle
        RuntimeConstructor = runtimeConstructor
        MachineField = machineField
        RuntimeMachineField = runtimeMachineField
        CaptureNames = captureNames
        CaptureFields = captureFields
        RuntimeCaptureFields = runtimeCaptureFields
        MachineCaptureFields = machineCaptureFields
        RuntimeMachineCaptureFields = runtimeMachineCaptureFields
        EnclosingReceiverField = enclosingReceiverField
        RuntimeEnclosingReceiverField = runtimeEnclosingReceiverField
        RuntimeMachineReceiverField = runtimeMachineReceiverField
        TypeParameters = typeParameters
    }
}

class ColumnarDelegateInvokeSignature {
    ParameterTypes: Type[]
    ReturnType: Type

    constructor(parameterTypes: Type[], returnType: Type) {
        if parameterTypes == null || returnType == null {
            throw new InvalidOperationException("A delegate Invoke signature requires its exact parameter and return types.")
        }
        ParameterTypes = parameterTypes
        ReturnType = returnType
    }
}

// Mutable state threaded through the recursive MoveNext lowering.
class ColumnarMoveNextEmit {
    Plan: ColumnarCodePlan
    Context: ColumnarIteratorEmitContext
    ThisArg: int
    StateFieldPool: int
    ResumeLabels: int[]
    EndLabel: int
    NextYield: int
    NextForIn: int
    NextEnumerator: int
    // Region mode (any hoisted enumerator): the whole dispatch+body sits inside a try/FAULT region,
    // so every suspend/finish path stores the result local and `leave`s to the ret outside the region
    // (ECMA forbids `ret` inside a protected region; per-call re-entry through the try start plus an
    // in-region dispatch branch is how the machine legally resumes inside the region).
    RegionMode: bool
    ResultLocal: int
    RegionEndLabel: int
    // FaultGuarded marks the outer try/FAULT wrapper: at depth 0 the code is already inside a
    // protected region, so every exit is a `leave`. RegionDepth counts the body's own `try`
    // statements, RegionEntryLabels[k] is the point just before region k's `try` (the only legal way
    // to reach a resume label inside it), and NextTryRegion assigns ordinals in the same walk order
    // classification used.
    FaultGuarded: bool
    RegionDepth: int
    RegionEntryLabels: int[]
    // THE HOISTED-HANDLER STACK. A region whose handler awaits does not close with a real `finally`:
    // the handler body stands just past the region end, in ordinary code, so every branch OUT of the
    // statement has to stop there on the way. `HoistedRegionEnds[d]` is the region end such a branch
    // leaves to and `HoistedBranchFields[d]` is the field it records its destination in; depth 0 means
    // no hoisted region is open and a branch to the body's end label is the plain one.
    HoistedRegionEnds: int[]
    HoistedBranchFields: string[]
    HoistedDepth: int
    // How many hoisted HANDLER BODIES the walk is writing inside. A handler is already an unwind, so
    // a suspension inside one must not re-issue the abandonment branch when it resumes: the machine
    // is standing in the very handler that branch exists to run.
    HoistedHandlerDepth: int
    NextTryRegion: int
    NextUsingResource: int
    // Async mode: yields and awaits share ONE resume-state counter (walk order), awaits number their
    // awaiter fields with NextAwait, and suspension/completion go through the promise/result fields.
    IsAsync: bool
    // THE DRIVE'S DEFERRED COMPLETION FLAG (async only). Completing the pending `MoveNextAsync`
    // RELEASES THE CONSUMER, and a released consumer immediately re-drives this same machine on
    // another thread — so the completion cannot happen while this drive still has rows to run. The
    // suspension/finish sites set this local and `leave` instead; the one completion stands past
    // every protected region, as the last thing the core does. -1 in a synchronous machine, which
    // has no promise to complete.
    AsyncCompletionLocal: int
    NextResume: int
    NextAwait: int
    NextSpill: int
    // Interpolation holes are parsed into their own node table. While one is being appended, the
    // suspension writer reads that table/source so an await's child index cannot alias the body AST.
    ExpressionNodes: ColumnarNodeTable?
    ExpressionSource: string?
    // Offsets for reparsed interpolation holes are relative to the original method source. Semantic
    // await bindings are keyed by those original positions, so retain the offset across nested holes.
    ExpressionSourceOffset: int
    // A source catch moved outside its CLR handler keeps its parked EDI available for `throw;`.
    HoistedCatchPendingField: string
    NextAsyncEnumerator: int
    NextLambda: int
    // How many `catch` HANDLER BODIES of this MoveNext the walk is writing inside. IL `rethrow` is
    // valid only there, and a state machine's handlers are real EH clauses on this same method, so
    // the counter answers the question exactly as the ordinary body emitter's does. A generator body
    // cannot open a `finally` INSIDE a `catch` (a `try` that declares a `catch` refuses to hold a
    // suspension point at all), so there is no nested-finally barrier to track alongside it.
    CatchHandlerDepth: int
    // How many `finally` HANDLER BODIES the walk is writing inside. A branch OUT of a finally is
    // illegal IL whatever it targets, so `break`/`continue` refuses to cross one — the same guard the
    // ordinary body emitter keeps, and the analyzer has already reported NL319 for the shape.
    FinallyHandlerDepth: int
    // THE ENCLOSING LOOPS' BRANCH TARGETS, innermost LAST. `break` goes to the loop's exit label and
    // `continue` to the label standing just before its step and back edge, so a counted loop's
    // increment still runs on the continue path exactly as it does on the fall-through one. Each
    // frame also records the depths the loop was OPENED at: a branch that crosses a protected region
    // must be `leave` rather than `br`, one that would leave a `finally` cannot be written at all,
    // and one that would cross a HOISTED handler (an `await`-bearing `finally`, or the region an
    // `await foreach` keeps) has a handler to run on the way out that this branch does not know how
    // to re-issue — so that frame is marked not-lowerable and declines by name instead of silently
    // skipping the handler.
    LoopBreakLabels: List<int>
    LoopContinueLabels: List<int>
    LoopRegionDepths: List<int>
    LoopFinallyDepths: List<int>
    LoopHoistedDepths: List<int>
    LoopLowerable: List<bool>
    LoopContinueUsed: List<bool>

    constructor(plan: ColumnarCodePlan, context: ColumnarIteratorEmitContext, thisArg: int, stateFieldPool: int, resumeLabels: int[], endLabel: int, regionMode: bool, resultLocal: int, regionEndLabel: int, isAsync: bool = false, faultGuarded: bool = false, regionEntryLabels: int[]? = null) {
        Plan = plan
        Context = context
        ThisArg = thisArg
        StateFieldPool = stateFieldPool
        ResumeLabels = resumeLabels
        EndLabel = endLabel
        NextYield = 0
        NextForIn = 0
        NextEnumerator = 0
        RegionMode = regionMode
        ResultLocal = resultLocal
        RegionEndLabel = regionEndLabel
        IsAsync = isAsync
        AsyncCompletionLocal = -1
        NextResume = 0
        NextAwait = 0
        NextSpill = 0
        ExpressionNodes = null
        ExpressionSource = null
        ExpressionSourceOffset = 0
        HoistedCatchPendingField = ""
        NextAsyncEnumerator = 0
        NextLambda = 0
        FaultGuarded = faultGuarded
        RegionDepth = 0
        RegionEntryLabels = regionEntryLabels ?? new int[](0)
        HoistedRegionEnds = new int[](RegionEntryLabels.Length)
        HoistedBranchFields = new string[](RegionEntryLabels.Length)
        HoistedDepth = 0
        HoistedHandlerDepth = 0
        NextTryRegion = 0
        NextUsingResource = 0
        CatchHandlerDepth = 0
        FinallyHandlerDepth = 0
        LoopBreakLabels = new List<int>()
        LoopContinueLabels = new List<int>()
        LoopRegionDepths = new List<int>()
        LoopFinallyDepths = new List<int>()
        LoopHoistedDepths = new List<int>()
        LoopLowerable = new List<bool>()
        LoopContinueUsed = new List<bool>()
    }

    // True where the plan is standing inside a protected region, which is exactly where a branch out
    // must be a `leave` and a `ret` is illegal.
    InsideRegion: bool => FaultGuarded || RegionDepth > 0

    LoopDepth: int => LoopBreakLabels.Count

    // OPEN A LOOP FRAME. `continueLabel` is where the step and the back edge stand; for a `while` it
    // is the condition itself, because there is no step to run first.
    func PushLoop(continueLabel: int, breakLabel: int, lowerable: bool) {
        LoopBreakLabels.Add(breakLabel)
        LoopContinueLabels.Add(continueLabel)
        LoopRegionDepths.Add(RegionDepth)
        LoopFinallyDepths.Add(FinallyHandlerDepth)
        LoopHoistedDepths.Add(HoistedDepth)
        LoopLowerable.Add(lowerable)
        LoopContinueUsed.Add(false)
    }

    // Whether any `continue` in the body that just closed branched to this frame — the step and back
    // edge are emitted for a body that cannot fall through only when one did.
    func PopLoop(): bool {
        last := LoopBreakLabels.Count - 1
        used := LoopContinueUsed[last]
        LoopBreakLabels.RemoveAt(last)
        LoopContinueLabels.RemoveAt(last)
        LoopRegionDepths.RemoveAt(last)
        LoopFinallyDepths.RemoveAt(last)
        LoopHoistedDepths.RemoveAt(last)
        LoopLowerable.RemoveAt(last)
        LoopContinueUsed.RemoveAt(last)
        return used
    }
}

// THE MEMBERS ONE `await foreach` CALLS, with the element type and the signature each call is
// recorded at. A source sequence whose element is a type this compilation is still building is a
// `TypeBuilderInstantiation`, whose reflection queries throw: `ForeachPatternFacts.FindAsyncPattern`
// cannot read it, so its `IAsyncEnumerable<T>` members are rebound from the open definition with
// `TypeBuilder.GetMethod` and carry their signatures explicitly, as the synchronous loop's do.
class ColumnarAsyncForeachBinding {
    GetAsyncEnumerator: MethodInfo
    GetAsyncEnumeratorParameters: Type[]
    EnumeratorType: Type
    MoveNextAsync: MethodInfo
    MoveNextAsyncReturnType: Type
    CurrentGetter: MethodInfo
    CurrentReturnType: Type
    DisposeAsync: MethodInfo?
    DisposeAsyncReturnType: Type
    ElementType: Type
    BuilderBound: bool

    constructor(getAsyncEnumerator: MethodInfo, getAsyncEnumeratorParameters: Type[], enumeratorType: Type, moveNextAsync: MethodInfo, moveNextAsyncReturnType: Type, currentGetter: MethodInfo, currentReturnType: Type, disposeAsync: MethodInfo?, disposeAsyncReturnType: Type, elementType: Type, builderBound: bool) {
        GetAsyncEnumerator = getAsyncEnumerator
        GetAsyncEnumeratorParameters = getAsyncEnumeratorParameters
        EnumeratorType = enumeratorType
        MoveNextAsync = moveNextAsync
        MoveNextAsyncReturnType = moveNextAsyncReturnType
        CurrentGetter = currentGetter
        CurrentReturnType = currentReturnType
        DisposeAsync = disposeAsync
        DisposeAsyncReturnType = disposeAsyncReturnType
        ElementType = elementType
        BuilderBound = builderBound
    }

    static func TryBind(sourceType: Type, definitions: IEnumerable<ColumnarStructDef>?, out binding: ColumnarAsyncForeachBinding?): bool {
        binding = null
        if sourceType == null || sourceType.IsByRef || sourceType.IsPointer {
            return false
        }
        sourceDefinition: ColumnarStructDef? = null
        if definitions != null && ColumnarSourceDefinitionResolver.TryResolveStruct(sourceType, definitions, out sourceDefinition) && sourceDefinition != null {
            return TryBindSource(sourceType, sourceDefinition, definitions, out binding)
        }
        if !RuntimeTypeShapeFacts.ContainsBuilderBoundType(sourceType) {
            pattern := ForeachPatternFacts.FindAsyncPattern(sourceType)
            if pattern == null {
                return false
            }
            parameters := new List<Type>()
            for parameter in pattern.GetAsyncEnumeratorMethod.GetParameters() {
                parameters.Add(parameter.ParameterType)
            }
            disposeReturn := typeof(void)
            disposeMethod := pattern.DisposeAsyncMethod
            if disposeMethod != null {
                disposeReturn = disposeMethod.ReturnType
            }
            binding = new ColumnarAsyncForeachBinding(pattern.GetAsyncEnumeratorMethod, parameters.ToArray(), pattern.EnumeratorType, pattern.MoveNextAsyncMethod, pattern.MoveNextAsyncMethod.ReturnType, pattern.CurrentGetter, pattern.CurrentGetter.ReturnType, pattern.DisposeAsyncMethod, disposeReturn, pattern.ElementType, false)
            return true
        }

        // Builder-bound: the pattern is found on the OPEN definition (which reflection can read) and
        // each member is rebound onto the closed construction, exactly as the synchronous loop's
        // `ColumnarForeachLoopPlanner.PlanExternalCollection` does for `IEnumerable<T>`.
        definition := ColumnarForeachLoopPlanner.OpenDefinitionOf(sourceType)
        if definition == sourceType {
            return false
        }
        openPattern := ForeachPatternFacts.FindAsyncPattern(definition)
        if openPattern == null {
            return false
        }
        enumeratorType := ColumnarForeachLoopPlanner.Substitute(openPattern.EnumeratorType, sourceType)
        if enumeratorType.ContainsGenericParameters {
            return false
        }
        getAsyncEnumerator := ColumnarForeachLoopPlanner.RebindMember(openPattern.GetAsyncEnumeratorMethod, sourceType)
        openParameters := openPattern.GetAsyncEnumeratorMethod.GetParameters()
        boundParameters := new Type[](openParameters.Length)
        parameterIndex := 0
        while parameterIndex < openParameters.Length {
            boundParameters[parameterIndex] = ColumnarForeachLoopPlanner.Substitute(openParameters[parameterIndex].ParameterType, sourceType)
            parameterIndex += 1
        }
        moveNextAsync := ColumnarForeachLoopPlanner.RebindMember(openPattern.MoveNextAsyncMethod, enumeratorType)
        moveNextReturn := ColumnarForeachLoopPlanner.Substitute(openPattern.MoveNextAsyncMethod.ReturnType, enumeratorType)
        currentGetter := ColumnarForeachLoopPlanner.RebindMember(openPattern.CurrentGetter, enumeratorType)
        currentReturn := ColumnarForeachLoopPlanner.Substitute(openPattern.CurrentGetter.ReturnType, enumeratorType)
        elementType := ColumnarForeachLoopPlanner.Substitute(openPattern.ElementType, enumeratorType)
        disposeAsync: MethodInfo? = null
        disposeReturn := typeof(void)
        openDispose := openPattern.DisposeAsyncMethod
        if openDispose != null {
            disposeAsync = ColumnarForeachLoopPlanner.RebindMember(openDispose, enumeratorType)
            disposeReturn = ColumnarForeachLoopPlanner.Substitute(openDispose.ReturnType, enumeratorType)
        }
        binding = new ColumnarAsyncForeachBinding(getAsyncEnumerator, boundParameters, enumeratorType, moveNextAsync, moveNextReturn, currentGetter, currentReturn, disposeAsync, disposeReturn, elementType, true)
        return true
    }

    // A SOURCE-DECLARED COLLECTION, in C#'s order: its own parameterless `GetAsyncEnumerator()` first,
    // then the `IAsyncEnumerable<T>` it implements (whose `GetAsyncEnumerator(CancellationToken)` is
    // called with the default token, as the pattern's optional parameter is). A `TypeBuilder` cannot
    // be reflected on before it is baked, so its members are read from the declaration, the same way
    // the synchronous loop's `ColumnarForeachLoopPlanner.PlanSourceCollection` reads `GetEnumerator`.
    static func TryBindSource(sourceType: Type, definition: ColumnarStructDef, definitions: IEnumerable<ColumnarStructDef>, out binding: ColumnarAsyncForeachBinding?): bool {
        binding = null
        getAsyncEnumerator := ColumnarForeachLoopPlanner.FindSourceParameterlessMethod(definition, "GetAsyncEnumerator")
        if getAsyncEnumerator != null {
            enumeratorType := typeof(object)
            if TryBindSourceMemberType(sourceType, definition, getAsyncEnumerator.ReturnType, out enumeratorType) {
                getEnumerator := BindSourceMember(sourceType, definition, getAsyncEnumerator.Builder)
                if TryBindEnumerator(getEnumerator, new Type[](0), enumeratorType, definitions, out binding) {
                    return true
                }
            }
        }
        if sourceType.IsValueType {
            return false
        }
        for candidate in definition.ExternalInterfaces {
            closedInterface := typeof(object)
            if ForeachPatternFacts.MatchesConstructedDefinition(candidate, ForeachPatternFacts.AsyncSequenceInterfaceName()) && TryBindSourceMemberType(sourceType, definition, candidate, out closedInterface) && TryBind(closedInterface, definitions, out binding) {
                return true
            }
        }
        return false
    }

    // THE ENUMERATOR HALF FOR A SOURCE-RETURNED ENUMERATOR: a declared one answers from its own
    // members (`MoveNextAsync()` awaiting to `bool`, a readable `Current`, an optional awaitable
    // `DisposeAsync()`), and a runtime one (`IAsyncEnumerator<T>`) from reflection.
    static func TryBindEnumerator(getAsyncEnumerator: MethodInfo, getAsyncEnumeratorParameters: Type[], enumeratorType: Type, definitions: IEnumerable<ColumnarStructDef>, out binding: ColumnarAsyncForeachBinding?): bool {
        binding = null
        if enumeratorType == null || enumeratorType.IsByRef || ColumnarCodePlanExecutor.IsVoidType(enumeratorType) {
            return false
        }
        enumeratorDefinition: ColumnarStructDef? = null
        if ColumnarSourceDefinitionResolver.TryResolveStruct(enumeratorType, definitions, out enumeratorDefinition) && enumeratorDefinition != null {
            declared := enumeratorDefinition
            moveNextAsync := ColumnarForeachLoopPlanner.FindSourceParameterlessMethod(declared, "MoveNextAsync")
            if moveNextAsync == null {
                return false
            }
            moveNextReturn := typeof(object)
            if !TryBindSourceMemberType(enumeratorType, declared, moveNextAsync.ReturnType, out moveNextReturn) {
                return false
            }
            declaredAwaited := ForeachPatternFacts.AwaitedResultType(moveNextReturn)
            if declaredAwaited == null || !ForeachPatternFacts.IsBoolean(must declaredAwaited) {
                return false
            }
            currentProperty: ColumnarPropertyDef? = null
            if !declared.Properties.TryGetValue("Current", out currentProperty) || currentProperty == null || currentProperty.GetterParameterCount != 0 {
                return false
            }
            disposeMethod: MethodInfo? = null
            disposeReturn := typeof(void)
            disposeAsync := ColumnarForeachLoopPlanner.FindSourceParameterlessMethod(declared, "DisposeAsync")
            if disposeAsync != null {
                candidateReturn := typeof(object)
                if TryBindSourceMemberType(enumeratorType, declared, disposeAsync.ReturnType, out candidateReturn) && ForeachPatternFacts.AwaitedResultType(candidateReturn) != null {
                    disposeMethod = BindSourceMember(enumeratorType, declared, disposeAsync.Builder)
                    disposeReturn = candidateReturn
                }
            }
            currentType := typeof(object)
            if !TryBindSourceMemberType(enumeratorType, declared, currentProperty.PropertyType, out currentType) {
                return false
            }
            elementType := currentType.IsByRef ? ColumnarRuntimeTypeFacts.RequiredElementType(currentType) : currentType
            binding = new ColumnarAsyncForeachBinding(getAsyncEnumerator, getAsyncEnumeratorParameters, enumeratorType, BindSourceMember(enumeratorType, declared, moveNextAsync.Builder), moveNextReturn, BindSourceMember(enumeratorType, declared, currentProperty.Getter), currentType, disposeMethod, disposeReturn, elementType, true)
            return true
        }
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(enumeratorType) {
            return false
        }
        moveNext := ForeachPatternFacts.FindParameterlessInstanceMethod(enumeratorType, "MoveNextAsync")
        if moveNext == null {
            return false
        }
        runtimeAwaited := ForeachPatternFacts.AwaitedResultType(moveNext.ReturnType)
        if runtimeAwaited == null || !ForeachPatternFacts.IsBoolean(must runtimeAwaited) {
            return false
        }
        currentGetter := ForeachPatternFacts.FindCurrentGetter(enumeratorType)
        if currentGetter == null {
            return false
        }
        runtimeDispose: MethodInfo? = null
        runtimeDisposeReturn := typeof(void)
        foundDispose := ForeachPatternFacts.FindParameterlessInstanceMethod(enumeratorType, "DisposeAsync")
        if foundDispose != null {
            disposeCandidate := must foundDispose
            if ForeachPatternFacts.AwaitedResultType(disposeCandidate.ReturnType) != null {
                runtimeDispose = disposeCandidate
                runtimeDisposeReturn = disposeCandidate.ReturnType
            }
        }
        elementType := currentGetter.ReturnType
        if elementType.IsByRef {
            elementType = ColumnarRuntimeTypeFacts.RequiredElementType(elementType)
        }
        binding = new ColumnarAsyncForeachBinding(getAsyncEnumerator, getAsyncEnumeratorParameters, enumeratorType, moveNext, moveNext.ReturnType, currentGetter, currentGetter.ReturnType, runtimeDispose, runtimeDisposeReturn, elementType, true)
        return true
    }

    static func BindSourceMember(owner: Type, definition: ColumnarStructDef, method: MethodInfo): MethodInfo {
        if Object.ReferenceEquals(owner, definition.Builder) {
            return method
        }
        return TypeBuilder.GetMethod(owner, method)
    }

    static func TryBindSourceMemberType(owner: Type, definition: ColumnarStructDef, memberType: Type, out closedType: Type): bool {
        if Object.ReferenceEquals(owner, definition.Builder) {
            closedType = memberType
            return true
        }
        return ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(definition.Builder.GetGenericArguments(), owner.GetGenericArguments(), memberType, out closedType)
    }
}

class ColumnarIteratorBodyPlanner {
    static func CurrentExpressionNodes(emit: ColumnarMoveNextEmit): ColumnarNodeTable {
        return emit.ExpressionNodes ?? emit.Context.Nodes
    }

    static func CurrentExpressionSource(emit: ColumnarMoveNextEmit): string {
        return emit.ExpressionSource ?? emit.Context.Source
    }

    static func ExpressionContainsAwait(emit: ColumnarMoveNextEmit, node: int): bool {
        nodes := CurrentExpressionNodes(emit)
        source := CurrentExpressionSource(emit)
        if ColumnarIteratorPlanner.ContainsAwait(nodes, node) {
            return true
        }
        if nodes.Kind(node) != ColumnarExpressionNodeKind.StringLiteralExpression {
            return false
        }
        literal := ""
        parts := new List<ColumnarInterpolationPart>()
        holeNodes := new ColumnarNodeTable[](0)
        holeSources := new string[](0)
        holeRoots := new int[](0)
        holeSourceOffsets := new int[](0)
        if !ColumnarIteratorPlanner.TryParseInterpolatedExpression(nodes, source, node, out literal, out parts, out holeNodes, out holeSources, out holeRoots, out holeSourceOffsets) {
            return false
        }
        i := 0
        while i < holeRoots.Length {
            if ColumnarIteratorPlanner.ContainsAwait(holeNodes[i], holeRoots[i]) {
                return true
            }
            i += 1
        }
        return false
    }

    // MoveNext(): the resumable state machine. A dispatch prologue routes each resume state to its
    // label; state 0 falls through to the body start (state set running = -1); every `yield return`
    // stores current, sets its resume state, returns true, then resumes by resetting to running;
    // `yield break` and the natural body end reach the shared end label that returns false.
    //
    // THREE EXIT SHAPES, ONE WALK. A body with no protected region at all returns directly. A body
    // with hoisted enumerators takes the GUARDED layout — the whole dispatch and body inside a
    // try/FAULT region that disposes live enumerators — and a body that writes its own `try`
    // statements takes the same result-local discipline without the outer wrapper. Both of the
    // latter two stash the result and branch past every region rather than returning inside one,
    // because ECMA forbids `ret` in a protected region and `leave` is its only legal exit.
    static func BuildMoveNextPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        faultGuarded := HoistedEnumeratorFieldCount(context) > 0
        regionCount := context.Shape.TryRegionCount
        exitViaResult := faultGuarded || regionCount > 0

        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        smTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.StateMachineType), context.StructuralTypeReferences)
        thisArg := plan.AddArgument(0, smTypeIdx, context.StateMachineIsValueType)
        stateFieldPool := plan.AddField(context.FieldForName("<>__state"))
        resultLocal := 0
        if exitViaResult {
            boolTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(typeof(bool)), context.StructuralTypeReferences)
            resultLocal = plan.DeclarePlanLocal(boolTypeIdx)
        }

        yieldCount := context.Shape.YieldReturnCount
        resumeLabels := new int[](yieldCount + 1)
        s := 1
        while s <= yieldCount {
            resumeLabels[s] = plan.DefineLabel()
            s = s + 1
        }
        endLabel := plan.DefineLabel()
        regionEnd := 0
        if exitViaResult {
            regionEnd = plan.DefineLabel()
        }
        regionEntryLabels := new int[](regionCount)
        k := 0
        while k < regionCount {
            regionEntryLabels[k] = plan.DefineLabel()
            k = k + 1
        }
        emit := new ColumnarMoveNextEmit(plan, context, thisArg, stateFieldPool, resumeLabels, endLabel, exitViaResult, resultLocal, regionEnd, false, faultGuarded, regionEntryLabels)

        if faultGuarded {
            plan.AppendBeginExceptionBlock(regionEnd)
        }
        AppendMoveNextDispatch(emit, yieldCount)

        EmitStatement(emit, context.BodyRoot)
        if context.Declined {
            // A declined body leaves the plan half-built on purpose: the caller reports the decline and
            // never executes it, and completing a plan whose labels and regions were abandoned mid-walk
            // would report the ABANDONMENT rather than the shape that could not be lowered.
            return plan
        }
        plan.AppendMarkLabel(endLabel)
        EmitInt(emit, 0)
        if !exitViaResult {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
            plan.CompleteMethodBody(typeof(bool))
            return plan
        }

        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), resultLocal)
        if faultGuarded {
            plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), regionEnd)
            plan.AppendBeginFaultBlock()
            AppendEnumeratorDisposals(plan, context, thisArg)
            plan.AppendEndExceptionBlock()
        } else {
            plan.AppendMarkLabel(regionEnd)
        }

        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), resultLocal)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(typeof(bool))
        return plan
    }

    // Async iterators and ordinary async methods share this protected body core. Iterators complete
    // through their MoveNextAsync promise/result pair; methods complete and fault through an async
    // task builder. Both use the same resume dispatch, awaiter pattern, expression spills and handlers.
    static func BuildAsyncMoveNextCorePlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        smTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.StateMachineType), context.StructuralTypeReferences)
        thisArg := plan.AddArgument(0, smTypeIdx, context.StateMachineIsValueType)
        stateFieldPool := plan.AddField(context.FieldForName("<>__state"))
        exTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(ExceptionRuntimeType()), context.StructuralTypeReferences)
        exLocal := plan.DeclarePlanLocal(exTypeIdx)

        resumeCount := context.Shape.YieldReturnCount + context.Shape.AwaitResumeCount
        resumeLabels := new int[](resumeCount + 1)
        s := 1
        while s <= resumeCount {
            resumeLabels[s] = plan.DefineLabel()
            s = s + 1
        }
        endLabel := plan.DefineLabel()
        regionEnd := plan.DefineLabel()
        regionCount := context.Shape.TryRegionCount
        regionEntryLabels := new int[](regionCount)
        k := 0
        while k < regionCount {
            regionEntryLabels[k] = plan.DefineLabel()
            k = k + 1
        }
        emit := new ColumnarMoveNextEmit(plan, context, thisArg, stateFieldPool, resumeLabels, endLabel, true, 0, regionEnd, true, true, regionEntryLabels)
        // The deferred-completion flag, cleared before the region opens: every suspension/finish site
        // raises it and leaves, and the single completion past the region reads it.
        boolTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(typeof(bool)), context.StructuralTypeReferences)
        completionLocal := plan.DeclarePlanLocal(boolTypeIdx)
        emit.AsyncCompletionLocal = completionLocal
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_0())
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), completionLocal)

        plan.AppendBeginExceptionBlock(regionEnd)
        AppendMoveNextDispatch(emit, resumeCount)

        if context.Shape.IsAsyncTaskMethod && context.Nodes.Kind(context.BodyRoot) != ColumnarStatementNodeKind.BlockStatement {
            expressionRoot := context.BodyRoot
            if context.Nodes.Kind(expressionRoot) == ColumnarStatementNodeKind.ReturnStatement && context.Nodes.ChildCount(expressionRoot) == 1 {
                expressionRoot = context.Nodes.Child(expressionRoot, 0)
            }
            resultType := context.AsyncResultType
            if resultType == null || ColumnarCodePlanExecutor.IsVoidType(resultType) {
                if context.Nodes.Kind(expressionRoot) == ColumnarExpressionNodeKind.AwaitExpression {
                    EmitUnitAwait(emit, expressionRoot)
                    if context.Declined {
                        return plan
                    }
                } else {
                    expressionType := VoidReturnType()
                    if !context.RequiredScope().TryAppendValue(context.Nodes, context.Source, expressionRoot, plan, out expressionType) {
                        context.Decline("emit.async.lambda-expression-body", "the expression body of an async lambda could not be lowered")
                        return plan
                    }
                    if !ColumnarCodePlanExecutor.IsVoidType(expressionType) {
                        context.Decline("emit.async.lambda-unit-body", "an async lambda returning a unit task must produce no value")
                        return plan
                    }
                }
            } else if !AppendBoundFieldStore(emit, expressionRoot, "<>__result", resultType) {
                context.Decline("emit.async.lambda-expression-body", "the expression body of an async lambda could not be converted to its task result type")
                return plan
            }
        } else {
            EmitStatement(emit, context.BodyRoot)
        }
        if context.Declined {
            // A declined body leaves the plan half-built on purpose: the caller reports the decline and
            // never executes it, and completing a plan whose labels and regions were abandoned mid-walk
            // would report the ABANDONMENT rather than the shape that could not be lowered.
            return plan
        }

        plan.AppendMarkLabel(endLabel)
        StoreState(emit, ColumnarIteratorPlanner.DoneState())
        // THE NORMAL END RELEASES WHAT THE BODY WAS ENUMERATING, and it is the same rows the
        // exceptional path below runs. `DisposeAsync` on an abandoned machine drives this core with
        // the dispose flag set, so the unwind reaches the end label too — which is exactly why the
        // disposal cannot live only in `DisposeAsync`: that method returns before an unwind that
        // suspended inside a handler has finished.
        AppendEnumeratorDisposals(plan, context, thisArg)
        EmitAsyncComplete(emit, 0)

        plan.AppendBeginCatchBlock(exTypeIdx)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), exLocal)
        // A handler that threw WHILE the drive was already leaving for its completion lands here: the
        // promise now carries the exception, so the deferred completion past the region must not also
        // set a result on it.
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_0())
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), completionLocal)
        StoreState(emit, ColumnarIteratorPlanner.DoneState())
        // The exceptional path releases whatever the body was enumerating. A synchronous machine
        // does this from a FAULT handler; the async core already has to catch — an exception has to
        // reach the pending call's promise rather than this frame's caller — so the disposal rides
        // the handler it already has.
        AppendEnumeratorDisposals(plan, context, thisArg)
        if context.Shape.IsAsyncTaskMethod {
            builderPool := FieldPool(emit, "<>t__builder")
            LoadThis(emit)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), builderPool)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), exLocal)
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(AsyncBuilderSetExceptionMethod(context)))
        } else {
            promPool := FieldPool(emit, "<>__promise")
            exViaPromise := plan.DefineLabel()
            LoadThis(emit)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promPool)
            plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), exViaPromise)
            // No pending promise: the drive was synchronous — propagate to the MoveNextAsync caller.
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), exLocal)
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Throw())
            plan.AppendMarkLabel(exViaPromise)
            LoadThis(emit)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promPool)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), exLocal)
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(PromiseSetExceptionMethod()))
        }
        // Fall into EndExceptionBlock: ILGenerator appends the implicit leave past the region (the
        // same fallthrough discipline as the sync fault handler's disposal tail).
        plan.AppendEndExceptionBlock()

        // THE ONE COMPLETION, AND IT IS THE LAST THING THIS DRIVE DOES. Everything the drive still
        // owed — the `leave` out of every protected region, and the state-guarded handlers that
        // `leave` runs on the way out — has already happened, so the consumer this releases cannot
        // observe a half-left machine, and the re-drive it issues on another thread races nothing.
        completeLabel := plan.DefineLabel()
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), completionLocal)
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), completeLabel)
        if context.Shape.IsAsyncTaskMethod {
            builderPool := FieldPool(emit, "<>t__builder")
            LoadThis(emit)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), builderPool)
            resultType := context.AsyncResultType
            if resultType == null || ColumnarCodePlanExecutor.IsVoidType(resultType) {
                plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(AsyncBuilderSetResultMethod(context, context.FieldForName("<>t__builder").FieldType, null)))
            } else {
                LoadThis(emit)
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), FieldPool(emit, "<>__result"))
                plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(AsyncBuilderSetResultMethod(context, context.FieldForName("<>t__builder").FieldType, resultType)))
            }
        } else {
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(context.FieldForName("<>__promise")))
            plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), completeLabel)
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(context.FieldForName("<>__promise")))
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(context.FieldForName("<>__result")))
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(PromiseSetResultMethod()))
        }
        plan.AppendMarkLabel(completeLabel)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(VoidReturnType())
        return plan
    }

    // MoveNextAsync(): the IAsyncEnumerator<T> surface. Guard the done state, clear any completed
    // promise, drive the step core once, then select the result: a suspension left a live promise
    // (return its pending/completed Task<bool>); a synchronous completion left the result flag.
    static func BuildMoveNextAsyncPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        smTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.StateMachineType), context.StructuralTypeReferences)
        thisArg := plan.AddArgument(0, smTypeIdx)
        statePool := plan.AddField(context.FieldForName("<>__state"))
        promPool := plan.AddField(context.FieldForName("<>__promise"))
        resPool := plan.AddField(context.FieldForName("<>__result"))
        boolCtorPool := plan.AddConstructor(ValueTaskOfBoolConstructor())
        taskCtorPool := plan.AddConstructor(ValueTaskOfTaskConstructor())
        noParams := new Type[](0)
        corePool := plan.AddMethodWithSignature(context.RequiredCoreMethod(), context.StateMachineType, noParams, VoidReturnType(), false, false)
        driveLabel := plan.DefineLabel()
        syncLabel := plan.DefineLabel()
        // if state == done: return new ValueTask<bool>(false)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), statePool)
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(ColumnarIteratorPlanner.DoneState()))
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ceq())
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), driveLabel)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_0())
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), boolCtorPool)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.AppendMarkLabel(driveLabel)
        // promise = null; MoveNextCore()
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), promPool)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), corePool)
        // pending promise -> wrap its Task<bool>; otherwise wrap the synchronous result flag
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promPool)
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), syncLabel)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promPool)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(PromiseTaskGetter()))
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), taskCtorPool)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.AppendMarkLabel(syncLabel)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), resPool)
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), boolCtorPool)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(ValueTaskOfBoolRuntimeType())
        return plan
    }

    // DisposeAsync(): release whatever the body was still enumerating, mark the machine done, and
    // complete synchronously (default ValueTask). A consumer that stops an `await foreach` part-way
    // calls this while the machine is suspended inside a loop, which is exactly when a hoisted
    // enumerator is live.
    static func BuildDisposeAsyncPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        smTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.StateMachineType), context.StructuralTypeReferences)
        thisArg := plan.AddArgument(0, smTypeIdx)
        statePool := plan.AddField(context.FieldForName("<>__state"))
        AppendPendingMoveNextGuard(plan, context, thisArg, statePool)
        AppendAsyncDisposeUnwind(plan, context, thisArg, statePool)
        AppendEnumeratorDisposals(plan, context, thisArg)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(ColumnarIteratorPlanner.DoneState()))
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), statePool)
        vtType := ValueTaskRuntimeType()
        vtTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(vtType), context.StructuralTypeReferences)
        vtLocal := plan.DeclarePlanLocal(vtTypeIdx)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), vtLocal)
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Initobj(), vtTypeIdx)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), vtLocal)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(vtType)
        return plan
    }

    // C# async iterators reject DisposeAsync while MoveNextAsync is still pending. The pending move
    // owns the state machine's continuation; starting disposal would register a second continuation
    // against the same awaiter and lose the pending move's promise. A yield suspension has already
    // completed its move promise, so ordinary early disposal at a yield remains allowed.
    static func AppendPendingMoveNextGuard(plan: ColumnarCodePlan, context: ColumnarIteratorEmitContext, thisArg: int, statePool: int) {
        doneLabel := plan.DefineLabel()
        noPromiseLabel := plan.DefineLabel()
        promiseCompletedLabel := plan.DefineLabel()
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), statePool)
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(ColumnarIteratorPlanner.DoneState()))
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ceq())
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), doneLabel)

        promisePool := plan.AddField(context.FieldForName("<>__promise"))
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promisePool)
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), noPromiseLabel)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promisePool)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(PromiseTaskGetter()))
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(TaskIsCompletedGetter()))
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), promiseCompletedLabel)

        noParameters := new Type[](0)
        constructor := typeof(NotSupportedException).GetConstructor(noParameters)
        if constructor == null {
            throw new InvalidOperationException("The parameterless NotSupportedException constructor was not found.")
        }
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), plan.AddConstructor(constructor))
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Throw())
        plan.AppendMarkLabel(noPromiseLabel)
        plan.AppendMarkLabel(promiseCompletedLabel)
        plan.AppendMarkLabel(doneLabel)
    }

    // GetAsyncEnumerator(CancellationToken): clone semantics, exactly the sync GetEnumerator discipline
    // — every call yields a FRESH machine at the initial state with captured parameters copied. The
    // token parameter is accepted (the interface signature) and unused: no admitted body reads it yet.
    static func BuildGetAsyncEnumeratorPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        AppendEnumeratorClone(plan, context)
        plan.CompleteMethodBody(AsyncEnumeratorInterfaceTypeOf(context.ElementType))
        return plan
    }

    // The state dispatch: each resume state branches to its label; any other non-zero state (running or
    // done) reaches the end label; state 0 falls through into a fresh run.
    //
    // A resume point that lives inside a `try` cannot be branched to from here — a branch INTO a
    // protected region is illegal IL — so its state branches to the ENTRY of the outermost `try` that
    // contains it. Control then enters that region normally and the region's own dispatch (emitted as
    // its first rows) repeats the question one level down, until the resume label itself is reachable
    // from inside every region it stands in.
    static func AppendMoveNextDispatch(emit: ColumnarMoveNextEmit, yieldCount: int) {
        AppendStateDispatch(emit, yieldCount, 0 - 1)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.StateFieldPool)
        if emit.Context.Shape.IsAsyncTaskMethod {
            EmitInt(emit, ColumnarIteratorPlanner.DoneState())
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ceq())
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), emit.EndLabel)
        } else {
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), emit.EndLabel)
        }
        StoreState(emit, ColumnarIteratorPlanner.RunningState())
    }

    // One dispatch level. `region` is the region the rows are being emitted inside (-1 for the method
    // prologue); every resume state whose home is that region — or any region nested inside it —
    // branches to the next hop on the way there.
    static func AppendStateDispatch(emit: ColumnarMoveNextEmit, yieldCount: int, region: int) {
        s := 1
        while s <= yieldCount {
            target := DispatchTargetFor(emit, s, region)
            if target >= 0 {
                LoadThis(emit)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.StateFieldPool)
                EmitInt(emit, s)
                emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ceq())
                emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), target)
            }
            s = s + 1
        }
    }

    // The label a dispatch emitted inside `region` must branch to so that resume state `s` is
    // reached: its own resume label when the state's home IS this region, the entry of the child
    // region on the path when it is nested deeper, and -1 when the state does not live under this
    // region at all (an enclosing dispatch already routed it, or will).
    static func DispatchTargetFor(emit: ColumnarMoveNextEmit, s: int, region: int): int {
        home := emit.Context.Shape.ResumeRegionOf(s)
        if home == region {
            return emit.ResumeLabels[s]
        }
        parents := emit.Context.Shape.TryRegionParents
        hop := home
        while hop >= 0 && hop < parents.Length {
            if parents[hop] == region {
                return emit.RegionEntryLabels[hop]
            }
            hop = parents[hop]
        }
        return 0 - 1
    }

    // EVERY SUSPENSION STATE OF THIS MACHINE. A synchronous generator suspends only at a `yield
    // return`; an async one also suspends at every `await`, and both kinds share one resume-state
    // numbering. A dispatch that asked only about the yields would never route a resume that
    // suspended at an await inside a protected region.
    static func TotalResumeCount(context: ColumnarIteratorEmitContext): int {
        return context.Shape.YieldReturnCount + context.Shape.AwaitResumeCount
    }

    static func HoistedEnumeratorFieldCount(context: ColumnarIteratorEmitContext): int {
        count := 0
        i := 0
        while i < context.Shape.FieldRoles.Length {
            if context.Shape.FieldRoles[i] == ColumnarIteratorPlanner.HoistedEnumeratorFieldRole() {
                count = count + 1
            }
            i = i + 1
        }
        return count
    }

    // THE ABANDONED-MACHINE UNWIND. A consumer that stops early calls `Dispose` while the machine is
    // suspended, and every `finally` it is standing inside still has to run. The machine already
    // knows how to get back to that exact point — its own state dispatch — so `Dispose` sets the
    // dispose flag and drives `MoveNext` once: the resume point marks the machine running, sees the
    // flag, and branches to the end label, which leaves every open region and lets the runtime run
    // each `finally` on the way out, innermost first. Only the states that suspended INSIDE a region
    // are driven; everything else has nothing to unwind.
    static func AppendDisposeModeUnwind(plan: ColumnarCodePlan, context: ColumnarIteratorEmitContext, thisArg: int, statePool: int) {
        moveNext := context.MoveNextMethod
        if moveNext == null || !context.HasHoistedField(ColumnarIteratorPlanner.DisposeModeFieldName()) {
            return
        }
        shape := context.Shape
        unwindLabel := plan.DefineLabel()
        skipLabel := plan.DefineLabel()
        driven := false
        s := 1
        while s <= TotalResumeCount(context) {
            if shape.ResumeRegionOf(s) >= 0 {
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), statePool)
                plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(s))
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ceq())
                plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), unwindLabel)
                driven = true
            }
            s = s + 1
        }
        if !driven {
            throw new InvalidOperationException("A machine with a dispose flag must suspend inside at least one protected region.")
        }
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), skipLabel)
        plan.AppendMarkLabel(unwindLabel)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(1))
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddField(context.FieldForName(ColumnarIteratorPlanner.DisposeModeFieldName())))
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(moveNext))
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
        plan.AppendMarkLabel(skipLabel)
    }

    // THE ABANDONED ASYNC MACHINE. The synchronous twin above drives `MoveNext` once and throws the
    // answer away; an async machine cannot, because a handler it is standing in may itself suspend —
    // `await using`'s release and `await foreach`'s `DisposeAsync()` are both awaits in a handler
    // position. So `DisposeAsync` drives the step core with the dispose flag set and then ASKS THE
    // PROMISE: a synchronous unwind left none (the core already reached the end label, marked the
    // machine done and released its enumerators), while a suspended one left a live promise whose
    // task completes when the continuation re-drives the core through the rest of the unwind. That
    // task IS this call's ValueTask.
    //
    // Only a state that suspended INSIDE a region is driven. Everything else has nothing to unwind,
    // and the ordinary rows after this one release the enumerators and mark the machine done.
    static func AppendAsyncDisposeUnwind(plan: ColumnarCodePlan, context: ColumnarIteratorEmitContext, thisArg: int, statePool: int) {
        if !context.HasHoistedField(ColumnarIteratorPlanner.DisposeModeFieldName()) {
            return
        }
        shape := context.Shape
        unwindLabel := plan.DefineLabel()
        skipLabel := plan.DefineLabel()
        driven := false
        s := 1
        while s <= TotalResumeCount(context) {
            if shape.ResumeRegionOf(s) >= 0 {
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), statePool)
                plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(s))
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ceq())
                plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), unwindLabel)
                driven = true
            }
            s = s + 1
        }
        if !driven {
            throw new InvalidOperationException("A machine with a dispose flag must suspend inside at least one protected region.")
        }
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), skipLabel)
        plan.AppendMarkLabel(unwindLabel)
        promPool := plan.AddField(context.FieldForName("<>__promise"))
        noParams := new Type[](0)
        corePool := plan.AddMethodWithSignature(context.RequiredCoreMethod(), context.StateMachineType, noParams, VoidReturnType(), false, false)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_1())
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddField(context.FieldForName(ColumnarIteratorPlanner.DisposeModeFieldName())))
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), promPool)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), corePool)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promPool)
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipLabel)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promPool)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(PromiseTaskGetter()))
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), plan.AddConstructor(ValueTaskFromTaskConstructor()))
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.AppendMarkLabel(skipLabel)
    }

    // Null-checked disposal (+ null-out) of every hoisted enumerator field: the fault handler's body,
    // and the suspended-machine path inside Dispose(). Fields are null until their loop starts and are
    // nulled again on the loop's normal exit, so a null check is exactly the liveness test.
    static func AppendEnumeratorDisposals(plan: ColumnarCodePlan, context: ColumnarIteratorEmitContext, thisArg: int) {
        i := 0
        while i < context.Shape.FieldRoles.Length {
            if context.Shape.FieldRoles[i] == ColumnarIteratorPlanner.HoistedEnumeratorFieldRole() {
                fieldPool := plan.AddField(context.Fields[i])
                skipLabel := plan.DefineLabel()
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
                plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipLabel)
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
                plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(DisposableDisposeMethod()))
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), fieldPool)
                plan.AppendMarkLabel(skipLabel)
            }
            i = i + 1
        }
    }

    // get_Current(): return the hoisted current field.
    static func BuildGetCurrentPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        smTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.StateMachineType), context.StructuralTypeReferences)
        thisArg := plan.AddArgument(0, smTypeIdx)
        currentPool := plan.AddField(context.FieldForName("<>__current"))
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), currentPool)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(context.ElementType)
        return plan
    }

    // System.Collections.IEnumerator.get_Current(): the object view of the hoisted current field —
    // a value-type element is boxed, a reference element returns as-is.
    static func BuildInterfaceGetCurrentPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        smTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.StateMachineType), context.StructuralTypeReferences)
        thisArg := plan.AddArgument(0, smTypeIdx)
        currentPool := plan.AddField(context.FieldForName("<>__current"))
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), currentPool)
        if context.ElementType.IsValueType || context.ElementType.IsGenericParameter {
            // A value element boxes to object; an unconstrained type parameter boxes unconditionally
            // (`box !T` is a no-op for reference instantiations).
            boxTypePool := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.ElementType), context.StructuralTypeReferences)
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Box(), boxTypePool)
        }
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(typeof(object))
        return plan
    }

    // System.IDisposable.Dispose(): dispose any live hoisted enumerator (the machine may be suspended
    // inside a guarded loop — this is the finally-equivalent path for consumer abandonment), then mark
    // the machine done.
    static func BuildDisposePlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        smTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.StateMachineType), context.StructuralTypeReferences)
        thisArg := plan.AddArgument(0, smTypeIdx)
        statePool := plan.AddField(context.FieldForName("<>__state"))
        donePool := plan.AddInt32(ColumnarIteratorPlanner.DoneState())
        AppendDisposeModeUnwind(plan, context, thisArg, statePool)
        AppendEnumeratorDisposals(plan, context, thisArg)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), donePool)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), statePool)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(VoidReturnType())
        return plan
    }

    // System.Collections.IEnumerator.Reset(): the interface contract's canonical iterator behavior —
    // throw NotSupportedException (exactly what C#-compiled iterators do).
    static func BuildResetPlan(): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        noTypes := new Type[](0)
        resetConstructor := typeof(NotSupportedException).GetConstructor(noTypes)
        if resetConstructor == null {
            throw new InvalidOperationException("The parameterless NotSupportedException constructor was not found.")
        }
        ctorPool := plan.AddConstructor(resetConstructor)
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), ctorPool)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Throw())
        plan.CompleteMethodBody(VoidReturnType())
        return plan
    }

    // GetEnumerator(): clone semantics — every call yields a FRESH machine at the initial state with the
    // captured parameters copied from the receiver; hoisted locals and current restart at default.
    static func BuildGetEnumeratorPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        AppendEnumeratorClone(plan, context)
        plan.CompleteMethodBody(EnumeratorInterfaceTypeOf(context.ElementType))
        return plan
    }

    // System.Collections.IEnumerable.GetEnumerator(): the identical clone body; only the declared result
    // view differs (the non-generic IEnumerator).
    static func BuildInterfaceGetEnumeratorPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        AppendEnumeratorClone(plan, context)
        plan.CompleteMethodBody(NonGenericEnumeratorType())
        return plan
    }

    // The FACTORY body for the original func* function: construct the machine at the initial state and
    // store each argument into its captured-parameter field (signature order = captured field order).
    static func BuildFactoryPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        AppendFactoryBody(plan, context)
        plan.CompleteMethodBody(EnumerableInterfaceTypeOf(context.ElementType))
        return plan
    }

    // The async factory: the identical construct-and-capture body; only the declared result view
    // differs (the IAsyncEnumerable<T> surface the `async func*` method returns).
    static func BuildAsyncFactoryPlan(context: ColumnarIteratorEmitContext): ColumnarCodePlan {
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        AppendFactoryBody(plan, context)
        plan.CompleteMethodBody(AsyncEnumerableInterfaceTypeOf(context.ElementType))
        return plan
    }

    static func AppendFactoryBody(plan: ColumnarCodePlan, context: ColumnarIteratorEmitContext) {
        ctorPool := AddStateMachineConstructor(plan, context)
        statePool := plan.AddInt32(ColumnarIteratorPlanner.InitialState())
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), statePool)
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), ctorPool)
        ordinal := 0
        i := 0
        while i < context.Shape.FieldRoles.Length {
            if context.Shape.FieldRoles[i] == ColumnarIteratorPlanner.CapturedParameterFieldRole() {
                fieldType := context.Fields[i].FieldType
                capturesReceiver := ordinal == 0 && context.FieldNames[i] == "<>__this"
                argumentType := fieldType
                if capturesReceiver && context.EnclosingType != null {
                    argumentType = context.EnclosingType
                }
                argTypePool := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(argumentType), context.StructuralTypeReferences)
                // A STRUCT's `this` IS AN ADDRESS, and the machine outlives the call that made it, so
                // the receiver it captures is a COPY of the value — C#'s own rule for a struct
                // iterator — never the pointer, whose bits a `stfld` of the struct type would store as
                // the struct's first field.
                capturesValueReceiver := capturesReceiver && argumentType.IsValueType
                argPool := plan.AddArgument(ordinal, argTypePool, capturesValueReceiver)
                fieldPool := plan.AddField(context.Fields[i])
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), argPool)
                if capturesValueReceiver {
                    plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldobj(), argTypePool)
                }
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), fieldPool)
                ordinal = ordinal + 1
            }
            i = i + 1
        }
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
    }

    // Shared clone body: new SM(initial) + copy each captured-parameter field from `this` to the clone.
    // The receiver argument enters the pool only when a captured field exists (pools must stay fully used).
    static func AppendEnumeratorClone(plan: ColumnarCodePlan, context: ColumnarIteratorEmitContext) {
        ctorPool := AddStateMachineConstructor(plan, context)
        statePool := plan.AddInt32(ColumnarIteratorPlanner.InitialState())
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), statePool)
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), ctorPool)
        if CapturedFieldCount(context) > 0 {
            smTypeIdx := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(context.StateMachineType), context.StructuralTypeReferences)
            thisArg := plan.AddArgument(0, smTypeIdx)
            i := 0
            while i < context.Shape.FieldRoles.Length {
                if context.Shape.FieldRoles[i] == ColumnarIteratorPlanner.CapturedParameterFieldRole() {
                    fieldPool := plan.AddField(context.Fields[i])
                    plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
                    plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), thisArg)
                    plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
                    plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), fieldPool)
                }
                i = i + 1
            }
        }
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
    }

    static func CapturedFieldCount(context: ColumnarIteratorEmitContext): int {
        count := 0
        i := 0
        while i < context.Shape.FieldRoles.Length {
            if context.Shape.FieldRoles[i] == ColumnarIteratorPlanner.CapturedParameterFieldRole() {
                count = count + 1
            }
            i = i + 1
        }
        return count
    }

    // The `.ctor(int)` pool entry. The handle is usually an unbaked ConstructorBuilder (no reflectable
    // parameter list), so the planner-owned declared signature travels with it.
    static func AddStateMachineConstructor(plan: ColumnarCodePlan, context: ColumnarIteratorEmitContext): int {
        ctorParams := new Type[](1)
        ctorParams[0] = typeof(int)
        return plan.AddConstructorWithSignature(context.RequiredConstructor(), context.StateMachineType, ctorParams)
    }

    // N# has no `typeof(void)`; resolve the void marker through the runtime type system.
    static func VoidReturnType(): Type {
        return RequiredRuntimeTypes.Get("System.Void", "System.Void was not found.")
    }

    static func EnumeratorInterfaceTypeOf(elementType: Type): Type {
        definition := RequiredRuntimeTypes.Find("System.Collections.Generic.IEnumerator`1")
        if definition == null {
            throw new InvalidOperationException("System.Collections.Generic.IEnumerator`1 was not found.")
        }
        typeArgs := new Type[](1)
        typeArgs[0] = elementType
        return definition.MakeGenericType(typeArgs)
    }

    static func EnumerableInterfaceTypeOf(elementType: Type): Type {
        definition := RequiredRuntimeTypes.Find("System.Collections.Generic.IEnumerable`1")
        if definition == null {
            throw new InvalidOperationException("System.Collections.Generic.IEnumerable`1 was not found.")
        }
        typeArgs := new Type[](1)
        typeArgs[0] = elementType
        return definition.MakeGenericType(typeArgs)
    }

    static func NonGenericEnumeratorType(): Type {
        return RequiredRuntimeTypes.Get("System.Collections.IEnumerator", "System.Collections.IEnumerator was not found.")
    }

    static func LoadThis(emit: ColumnarMoveNextEmit) {
        emit.Plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), emit.ThisArg)
    }

    static func EmitInt(emit: ColumnarMoveNextEmit, value: int) {
        idx := emit.Plan.AddInt32(value)
        emit.Plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), idx)
    }

    static func StoreState(emit: ColumnarMoveNextEmit, value: int) {
        LoadThis(emit)
        EmitInt(emit, value)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.StateFieldPool)
    }

    static func FieldPool(emit: ColumnarMoveNextEmit, name: string): int {
        return emit.Plan.AddField(emit.Context.FieldForName(name))
    }

    static func StrongBoxValueField(boxType: Type): FieldInfo {
        definition := typeof(System.Runtime.CompilerServices.StrongBox<int>).GetGenericTypeDefinition()
        openField := ColumnarRuntimeTypeFacts.RequiredField(definition, "Value")
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(boxType) {
            rebound := TypeBuilder.GetField(boxType, openField)
            if rebound == null {
                throw new InvalidOperationException("Compiler internal error: StrongBox<T>.Value could not be rebound on '" + boxType.ToString() + "'.")
            }
            return rebound
        }
        return ColumnarRuntimeTypeFacts.RequiredField(boxType, "Value")
    }

    static func StrongBoxConstructor(boxType: Type, takesValue: bool): ConstructorInfo {
        definition := typeof(System.Runtime.CompilerServices.StrongBox<int>).GetGenericTypeDefinition()
        openParameters := System.Type.EmptyTypes
        if takesValue {
            definitionParameter := definition.GetGenericArguments()[0]
            openParameters = new Type[](1)
            openParameters[0] = definitionParameter
        }
        openDisplay := takesValue ? "System.Runtime.CompilerServices.StrongBox<T>(T)" : "System.Runtime.CompilerServices.StrongBox<T>()"
        openConstructor := ColumnarRuntimeTypeFacts.RequiredConstructor(definition, openParameters, openDisplay)
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(boxType) {
            rebound := TypeBuilder.GetConstructor(boxType, openConstructor)
            if rebound == null {
                throw new InvalidOperationException("Compiler internal error: the " + openDisplay + " constructor could not be rebound on '" + boxType.ToString() + "'.")
            }
            return rebound
        }
        parameters := takesValue ? new Type[](1) : System.Type.EmptyTypes
        if takesValue {
            parameters[0] = boxType.GetGenericArguments()[0]
        }
        return ColumnarRuntimeTypeFacts.RequiredConstructor(
            boxType,
            parameters,
            "constructor on '" + boxType.ToString() + "'"
        )
    }

    static func AppendEnsureAsyncCaptureBox(emit: ColumnarMoveNextEmit, name: string): bool {
        let boxed: (BoxField: FieldInfo, ValueType: Type) = (null, null)
        if !emit.Context.AsyncCaptureBoxes.TryGetValue(name, out boxed) || boxed.BoxField == null || boxed.ValueType == null {
            emit.Context.Decline("emit.iterator.async-capture-box", "captured binding '" + name + "' has no shared storage for its async child")
            return false
        }
        sourceField := emit.Context.FieldForName(name)
        boxField := boxed.BoxField
        valueType := boxed.ValueType
        skipInitialize := emit.Plan.DefineLabel()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.Plan.AddField(boxField))
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), skipInitialize)
        LoadThis(emit)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.Plan.AddField(sourceField))
        constructor := StrongBoxConstructor(boxField.FieldType, true)
        constructorParameters := new Type[](1)
        constructorParameters[0] = valueType
        emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructorWithSignature(constructor, boxField.FieldType, constructorParameters))
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(boxField))
        emit.Plan.AppendMarkLabel(skipInitialize)
        return true
    }

    static func AppendFreshLoopCaptureBox(emit: ColumnarMoveNextEmit, name: string, valueNode: int, valueType: Type, hasValue: bool): bool {
        boxField: FieldInfo? = null
        if !emit.Context.TryEnsureLoopCaptureBox(name, valueType, out boxField) || boxField == null {
            emit.Context.Decline("emit.iterator.lambda-unsupported", "the per-iteration storage for '" + name + "' could not be defined")
            return false
        }
        LoadThis(emit)
        if hasValue && !AppendStoredValue(emit, valueNode, valueType) {
            return false
        }
        constructor := StrongBoxConstructor(boxField.FieldType, hasValue)
        constructorParameters := System.Type.EmptyTypes
        if hasValue {
            constructorParameters = new Type[](1)
            constructorParameters[0] = valueType
        }
        emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructorWithSignature(constructor, boxField.FieldType, constructorParameters))
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(boxField))
        return true
    }

    static func AppendFreshLoopCaptureBoxFromStack(emit: ColumnarMoveNextEmit, name: string, valueType: Type): bool {
        boxField: FieldInfo? = null
        if !emit.Context.TryEnsureLoopCaptureBox(name, valueType, out boxField) || boxField == null {
            emit.Context.Decline("emit.iterator.lambda-unsupported", "the per-iteration storage for '" + name + "' could not be defined")
            return false
        }
        constructor := StrongBoxConstructor(boxField.FieldType, true)
        parameterTypes := new Type[](1)
        parameterTypes[0] = valueType
        emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructorWithSignature(constructor, boxField.FieldType, parameterTypes))
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(boxField))
        return true
    }

    // A branch to a label at the BODY's own level (the shared end label). It crosses out of every
    // `try` the body wrote, so it is a `leave` exactly when one of those is open; the outer fault
    // wrapper, when there is one, encloses the end label too and is not crossed.
    static func AppendBodyExit(emit: ColumnarMoveNextEmit, label: int) {
        // A BRANCH TO THE BODY'S END CANNOT SKIP A HOISTED HANDLER. Inside a region whose handler was
        // hoisted out, the end label is no longer reachable in one hop: the exit records itself in the
        // region's branch field and leaves to that region's end, where the handler runs and the rows
        // after it re-issue the branch — in the ENCLOSING context, so a nested hoisted region repeats
        // the same hop one level out. Every other target (a plain region's own end) is unaffected.
        if label == emit.EndLabel && emit.HoistedDepth > 0 {
            depth := emit.HoistedDepth - 1
            LoadThis(emit)
            EmitInt(emit, 1)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, emit.HoistedBranchFields[depth]))
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), emit.HoistedRegionEnds[depth])
            return
        }

        emit.Plan.AppendLabelInstruction((short)(emit.RegionDepth > 0 ? ColumnarCodePlanContract.Leave() : ColumnarCodePlanContract.Br()), label)
    }

    // A branch to the label past EVERY region — where the method's single `ret` stands. It crosses
    // the outer fault wrapper as well, so any open region at all makes it a `leave`.
    static func AppendMethodExit(emit: ColumnarMoveNextEmit, label: int) {
        emit.Plan.AppendLabelInstruction((short)(emit.InsideRegion ? ColumnarCodePlanContract.Leave() : ColumnarCodePlanContract.Br()), label)
    }

    // THE ONE EXPRESSION DOOR. A value inside a `func*` body is planned by the SAME owner that plans a
    // value inside an ordinary function body — `ColumnarMethodBodyPlanner.TryAppendValue` — against
    // bindings in which this body's names resolve to the machine's fields. Nothing about a call, a
    // `new`, an array literal, an indexer or a binary is decided here.
    //
    // A decline rolls the plan back to the checkpoint so the rows this owner has already appended stay
    // well-formed, and records the failing node so the CLI can name the construct rather than the
    // sub-slice.
    static func AppendValue(emit: ColumnarMoveNextEmit, node: int, out resultType: Type): bool {
        resultType = typeof(int)
        nodes := CurrentExpressionNodes(emit)
        source := CurrentExpressionSource(emit)
        if emit.Context.Declined {
            return false
        }
        // A POSTFIX STEP IS A WRITE, and a write to a hoisted binding is the state machine's own
        // rewrite rather than an expression the value owner can plan: `i++` reads a field, steps it and
        // stores it back. Its VALUE is the pre-step field value, which is what `yield i++` produces.
        if nodes.Kind(node) == ColumnarExpressionNodeKind.PostfixUnary {
            operand := nodes.Child(node, 0)
            if nodes.Kind(operand) == ColumnarExpressionNodeKind.IndexAccessExpression {
                op := nodes.Text(source, node) == "++" ? "+" : "-"
                return ColumnarStoreTargetPlanner.TryAppendIndexStep(nodes, source, operand, op, true, emit.Context.RequiredScope().Bindings, emit.Plan)
            }
            name := nodes.Text(source, operand)
            if emit.Context.NamesEnclosingMember(operand, name) {
                memberIndex := emit.Context.EnclosingFieldIndex(name)
                if memberIndex < 0 {
                    emit.Context.Decline("emit.iterator.unsupported-shape", "a postfix step of 'this." + name + "' is not a field step in an iterator body")
                    return false
                }
                resultType = emit.Context.EnclosingFields[memberIndex].FieldType
            } else if emit.Context.HasHoistedField(name) {
                resultType = emit.Context.FieldForName(name).FieldType
            } else {
                emit.Context.Decline("emit.iterator.unsupported-shape", "a postfix step of '" + name + "' is not a hoisted binding in an iterator body")
                return false
            }
            EmitPostfixStep(emit, node, true)
            return !emit.Context.Declined
        }
        // AN `on` SUBSCRIPTION IS THE GENERATOR'S OWN SHAPE, for the same reason a lambda is: the rows
        // it needs — a delegate built over a method the machine itself carries, and a `ldvirtftn` over
        // the receiver — are appended directly here instead of delegated to the ordinary value owner.
        if nodes.Kind(node) == ColumnarExpressionNodeKind.OnSubscriptionExpression {
            return AppendOnSubscription(emit, node, out resultType)
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.StringLiteralExpression {
            literal := ""
            parts := new List<ColumnarInterpolationPart>()
            holeNodes := new ColumnarNodeTable[](0)
            holeSources := new string[](0)
            holeRoots := new int[](0)
            holeSourceOffsets := new int[](0)
            if ColumnarIteratorPlanner.TryParseInterpolatedExpression(nodes, source, node, out literal, out parts, out holeNodes, out holeSources, out holeRoots, out holeSourceOffsets) {
                return AppendIteratorInterpolatedString(emit, literal, parts, holeNodes, holeSources, holeRoots, holeSourceOffsets, out resultType)
            }
        }
        checkpoint := emit.Plan.CreateCheckpoint()
        if TryAppendScopedValue(emit, node, emit.Plan, out resultType) {
            return true
        }
        emit.Plan.Rollback(checkpoint)
        spanStart := nodes.SpanStart(node)
        spanLength := nodes.SpanLength(node)
        expressionText := ""
        if spanStart >= 0 && spanLength >= 0 && spanStart + spanLength <= source.Length {
            expressionText = source.Substring(spanStart, spanLength)
        }
        emit.Context.Decline("emit.iterator.unsupported-shape", "an iterator body expression (node kind " + nodes.Kind(node).ToString() + ") '" + expressionText + "' could not be lowered")
        return false
    }

    static func AppendIteratorInterpolatedString(emit: ColumnarMoveNextEmit, literal: string, parts: List<ColumnarInterpolationPart>, holeNodes: ColumnarNodeTable[], holeSources: string[], holeRoots: int[], holeSourceOffsets: int[], out resultType: Type): bool {
        resultType = typeof(string)
        if holeNodes.Length == 0 || holeNodes.Length != holeSources.Length || holeNodes.Length != holeRoots.Length || holeNodes.Length != holeSourceOffsets.Length {
            return false
        }
        hasAwait := false
        i := 0
        while i < holeRoots.Length {
            if ColumnarIteratorPlanner.ContainsAwait(holeNodes[i], holeRoots[i]) {
                hasAwait = true
            }
            i += 1
        }

        baseSpill := emit.NextSpill
        if hasAwait {
            emit.NextSpill += holeRoots.Length
        }
        valueTypes := new Type[](holeRoots.Length)
        valueLocals := new int[](holeRoots.Length)
        i = 0
        while i < valueLocals.Length {
            valueLocals[i] = -1
            i += 1
        }

        i = 0
        while i < holeRoots.Length {
            holeType := typeof(int)
            if !AppendIteratorInterpolationHole(emit, holeNodes[i], holeSources[i], holeRoots[i], emit.ExpressionSourceOffset + holeSourceOffsets[i], out holeType) || ColumnarCodePlanExecutor.IsVoidType(holeType) {
                emit.Context.Decline("emit.iterator.interpolation-await", "interpolation hole '" + holeSources[i] + "' could not be lowered in an async iterator")
                return false
            }
            valueTypes[i] = holeType
            if hasAwait {
                if !AppendSpillToMachineField(emit, ColumnarIteratorPlanner.SpillFieldName(baseSpill + i), holeType) {
                    return false
                }
            } else {
                valueLocals[i] = emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(holeType), emit.Context.StructuralTypeReferences))
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), valueLocals[i])
            }
            i += 1
        }

        format := new StringBuilder()
        holeIndex := 0
        for part in parts {
            if !part.IsHole {
                decoded := StringLiteralDecoder.DecodeInterpolatedText(literal, part.Text)
                AppendIteratorCompositeFormatText(format, decoded)
                continue
            }
            format.Append('{')
            format.Append(holeIndex)
            if part.Alignment != null {
                format.Append(',')
                format.Append(ParserLiteralFacts.AlignmentValue(must part.Alignment))
            }
            if part.Format != null {
                format.Append(':')
                format.Append(part.Format)
            }
            format.Append('}')
            holeIndex += 1
        }

        emit.Plan.AppendStringInstruction(ColumnarCodePlanContract.Ldstr(), emit.Plan.AddString(format.ToString()))
        emit.Plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), emit.Plan.AddInt32(holeRoots.Length))
        objectType := emit.Context.StructuralTypeReferences.SelectRuntimeType(typeof(object))
        objectTypePool := emit.Plan.AddType(objectType, emit.Context.StructuralTypeReferences)
        emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Newarr(), objectTypePool)
        i = 0
        while i < holeRoots.Length {
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
            emit.Plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), emit.Plan.AddInt32(i))
            if hasAwait {
                spillName := ColumnarIteratorPlanner.SpillFieldName(baseSpill + i)
                if !emit.Context.IsFieldDefined(spillName) {
                    return false
                }
                spillField := emit.Context.FieldForName(spillName)
                emit.Plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), emit.ThisArg)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.Plan.AddField(spillField))
            } else {
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), valueLocals[i])
            }
            valueType := valueTypes[i]
            if valueType.IsValueType || valueType.IsGenericParameter {
                valueTypePool := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(valueType), emit.Context.StructuralTypeReferences)
                emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Box(), valueTypePool)
            }
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.StelemRef())
            i += 1
        }
        formatMethod := typeof(string).GetMethod("Format", [typeof(string), typeof(object[])])
        if formatMethod == null {
            emit.Context.Decline("emit.iterator.interpolation-format", "the string.Format overload for iterator interpolation is unavailable")
            return false
        }
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), emit.Plan.AddMethod(formatMethod))
        return true
    }

    static func AppendIteratorInterpolationHole(emit: ColumnarMoveNextEmit, nodes: ColumnarNodeTable, source: string, node: int, sourceOffset: int, out resultType: Type): bool {
        resultType = typeof(void)
        scope := emit.Context.RequiredScope()
        bindings := scope.Bindings
        previous := bindings.IteratorMoveNextEmitter
        previousNodes := emit.ExpressionNodes
        previousSource := emit.ExpressionSource
        previousSourceOffset := emit.ExpressionSourceOffset
        previousSiblingOffset := bindings.SiblingSourceOffset
        bindings.IteratorMoveNextEmitter = emit
        emit.ExpressionNodes = nodes
        emit.ExpressionSource = source
        emit.ExpressionSourceOffset = sourceOffset
        bindings.SiblingSourceOffset = sourceOffset
        try {
            parentFragment := -1
            if emit.Plan.OpenFragmentCount > 0 {
                parentFragment = emit.Plan.OpenFragmentIndices[emit.Plan.OpenFragmentCount - 1]
            }
            return ColumnarRangeIndexPlanner.TryAppendConstructionValue(nodes, source, node, bindings, ColumnarRangeIndexHandles.Resolve(), emit.Plan, parentFragment, 0, out resultType)
        } finally {
            bindings.IteratorMoveNextEmitter = previous
            emit.ExpressionNodes = previousNodes
            emit.ExpressionSource = previousSource
            emit.ExpressionSourceOffset = previousSourceOffset
            bindings.SiblingSourceOffset = previousSiblingOffset
        }
    }

    static func AppendIteratorCompositeFormatText(builder: StringBuilder, text: string) {
        i := 0
        while i < text.Length {
            character := text[i]
            if character == '{' {
                builder.Append("{{")
            } else if character == '}' {
                builder.Append("}}")
            } else {
                builder.Append(character)
            }
            i += 1
        }
    }

    // A value that must arrive at a storage location of `storageType` — a hoisted field, the current
    // field a `yield` writes. The conversion is the call-argument conversion owner's, so boxing, a
    // reference upcast, a nullable lift, a constructed-generic conversion and a user-defined implicit
    // conversion all behave exactly as they do when the same value is passed to a parameter.
    static func AppendStoredValue(emit: ColumnarMoveNextEmit, node: int, storageType: Type): bool {
        nodes := CurrentExpressionNodes(emit)
        source := CurrentExpressionSource(emit)
        if emit.Context.Declined {
            return false
        }
        if ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(node)) {
            if !AppendLambda(emit, node, storageType, emit.Context.RequiredScope().Bindings, emit.Plan) {
                if !emit.Context.Declined {
                    emit.Context.Decline("emit.iterator.lambda-unsupported", "an async lambda value could not be lowered to its target delegate type")
                }
                return false
            }
            return true
        }
        // The iterator-owned value forms take the ordinary value path plus the storage conversion; only
        // target-typed forms need the position's type handed down.
        if nodes.Kind(node) == ColumnarExpressionNodeKind.OnSubscriptionExpression {
            subscriptionType := typeof(int)
            if !AppendValue(emit, node, out subscriptionType) {
                return false
            }
            if subscriptionType == storageType || storageType.IsAssignableFrom(subscriptionType) {
                return true
            }
            if !emit.Context.RequiredScope().TryAppendStorageConversion(emit.Plan, subscriptionType, storageType) {
                emit.Context.Decline("emit.iterator.unsupported-shape", "an iterator body value of type '" + subscriptionType.Name + "' cannot be stored as '" + storageType.Name + "'")
                return false
            }
            return true
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.PostfixUnary {
            steppedType := typeof(int)
            if !AppendValue(emit, node, out steppedType) {
                return false
            }
            if steppedType == storageType {
                return true
            }
            if !emit.Context.RequiredScope().TryAppendStorageConversion(emit.Plan, steppedType, storageType) {
                emit.Context.Decline("emit.iterator.unsupported-shape", "an iterator body value of type '" + steppedType.Name + "' cannot be stored as '" + storageType.Name + "'")
                return false
            }
            return true
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.StringLiteralExpression {
            literal := ""
            parts := new List<ColumnarInterpolationPart>()
            holeNodes := new ColumnarNodeTable[](0)
            holeSources := new string[](0)
            holeRoots := new int[](0)
            holeSourceOffsets := new int[](0)
            if ColumnarIteratorPlanner.TryParseInterpolatedExpression(nodes, source, node, out literal, out parts, out holeNodes, out holeSources, out holeRoots, out holeSourceOffsets) {
                interpolationType := typeof(string)
                if !AppendIteratorInterpolatedString(emit, literal, parts, holeNodes, holeSources, holeRoots, holeSourceOffsets, out interpolationType) {
                    return false
                }
                if interpolationType == storageType {
                    return true
                }
                if !emit.Context.RequiredScope().TryAppendStorageConversion(emit.Plan, interpolationType, storageType) {
                    emit.Context.Decline("emit.iterator.unsupported-shape", "an iterator body value of type '" + interpolationType.Name + "' cannot be stored as '" + storageType.Name + "'")
                    return false
                }
                return true
            }
        }
        checkpoint := emit.Plan.CreateCheckpoint()
        if TryAppendScopedTargetTypedValue(emit, node, emit.Plan, storageType) {
            return true
        }
        emit.Plan.Rollback(checkpoint)
        spanStart := nodes.SpanStart(node)
        spanLength := nodes.SpanLength(node)
        expressionText := ""
        if spanStart >= 0 && spanLength >= 0 && spanStart + spanLength <= source.Length {
            expressionText = source.Substring(spanStart, spanLength)
        }
        emit.Context.Decline("emit.iterator.unsupported-shape", "an iterator body value (node kind " + nodes.Kind(node).ToString() + ") '" + expressionText + "' could not be lowered as '" + storageType.Name + "'")
        return false
    }

    // Recursive expression planners use this machine to create delegates and lower awaits.
    // Discovery uses a scratch plan and reads delegate types without creating closures.
    static func TryAppendScopedValue(emit: ColumnarMoveNextEmit, node: int, plan: ColumnarCodePlan, out resultType: Type): bool {
        resultType = typeof(void)
        scope := emit.Context.RequiredScope()
        bindings := scope.Bindings
        previous := bindings.IteratorMoveNextEmitter
        bindings.IteratorMoveNextEmitter = emit
        try {
            parentFragment := -1
            if plan.OpenFragmentCount > 0 {
                parentFragment = plan.OpenFragmentIndices[plan.OpenFragmentCount - 1]
            }
            return ColumnarRangeIndexPlanner.TryAppendConstructionValue(CurrentExpressionNodes(emit), CurrentExpressionSource(emit), node, bindings, ColumnarRangeIndexHandles.Resolve(), plan, parentFragment, 0, out resultType)
        } finally {
            bindings.IteratorMoveNextEmitter = previous
        }
    }

    static func TryAppendScopedTargetTypedValue(emit: ColumnarMoveNextEmit, node: int, plan: ColumnarCodePlan, targetType: Type): bool {
        scope := emit.Context.RequiredScope()
        bindings := scope.Bindings
        previous := bindings.IteratorMoveNextEmitter
        bindings.IteratorMoveNextEmitter = emit
        try {
            return scope.TryAppendTargetTypedValue(CurrentExpressionNodes(emit), CurrentExpressionSource(emit), node, plan, targetType)
        } finally {
            bindings.IteratorMoveNextEmitter = previous
        }
    }

    // A VALUE STORED INTO ONE OF THE MACHINE'S FIELDS, which is the only place an `await` can be the
    // whole value. A suspension point branches out of the method, and ECMA requires an EMPTY
    // evaluation stack at a `leave` — so an awaited value cannot be produced with the receiver of its
    // own store already pushed. The await therefore runs FIRST, parks its result in a plan local, and
    // only then is `this` loaded and the field written. Every other value keeps the ordinary order:
    // receiver, value, store.
    static func AppendBoundFieldStore(emit: ColumnarMoveNextEmit, valueNode: int, fieldName: string, storageType: Type): bool {
        if ColumnarThrowExpressionPlanner.IsThrowExpression(CurrentExpressionNodes(emit), valueNode) {
            parentFragment := -1
            if emit.Plan.OpenFragmentCount > 0 {
                parentFragment = emit.Plan.OpenFragmentIndices[emit.Plan.OpenFragmentCount - 1]
            }
            bindings := emit.Context.RequiredScope().Bindings
            previousEmitter := bindings.IteratorMoveNextEmitter
            bindings.IteratorMoveNextEmitter = emit
            try {
                return ColumnarThrowExpressionPlanner.TryAppendThrow(
                    CurrentExpressionNodes(emit),
                    CurrentExpressionSource(emit),
                    valueNode,
                    bindings,
                    ColumnarRangeIndexHandles.Resolve(),
                    emit.Plan,
                    parentFragment,
                    0
                )
            } finally {
                bindings.IteratorMoveNextEmitter = previousEmitter
            }
        }
        fieldPool := FieldPool(emit, fieldName)
        // The field receiver is part of the evaluation stack until `stfld`. A nested await inside a
        // call, binary or interpolation therefore has to finish before that receiver is loaded; the
        // expression's converted value is kept in a method local until the machine field write.
        if emit.IsAsync && CurrentExpressionNodes(emit).Kind(valueNode) != ColumnarExpressionNodeKind.AwaitExpression && ExpressionContainsAwait(emit, valueNode) {
            if !AppendStoredValue(emit, valueNode, storageType) {
                if !emit.Context.Declined {
                    emit.Context.Decline("emit.iterator.async-await-unsupported", "an expression containing `await` could not be lowered before storing local '" + fieldName + "'")
                }
                return false
            }
            valueLocal := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(storageType), emit.Context.StructuralTypeReferences))
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), valueLocal)
            LoadThis(emit)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), valueLocal)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), fieldPool)
            return true
        }
        if CurrentExpressionNodes(emit).Kind(valueNode) != ColumnarExpressionNodeKind.AwaitExpression {
            LoadThis(emit)
            if !AppendStoredValue(emit, valueNode, storageType) {
                if !emit.Context.Declined {
                    emit.Context.Decline("emit.iterator.local-initializer", "the initializer for local '" + fieldName + "' could not be lowered")
                }
                return false
            }
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), fieldPool)
            return true
        }

        awaitedType := VoidReturnType()
        if !AppendAwait(emit, valueNode, out awaitedType) {
            if !emit.Context.Declined {
                emit.Context.Decline("emit.iterator.async-await-unsupported", "await in the initializer for local '" + fieldName + "' could not be lowered")
            }
            return false
        }
        if ColumnarCodePlanExecutor.IsVoidType(awaitedType) {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "this `await` produces no value to bind")
            return false
        }
        spill := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(awaitedType), emit.Context.StructuralTypeReferences))
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), spill)
        LoadThis(emit)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), spill)
        if !ColumnarTypeEquivalenceFacts.TypesEquivalent(awaitedType, storageType) && !emit.Context.RequiredScope().TryAppendStorageConversion(emit.Plan, awaitedType, storageType) {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "an awaited '" + awaitedType.Name + "' cannot be stored as '" + storageType.Name + "'")
            return false
        }
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), fieldPool)
        return true
    }

    // Move a value currently on the evaluation stack into a generated state-machine field. The plan
    // local is only a short-lived bridge to put `this` below the value for `stfld`; the field is what
    // survives the suspension that follows.
    static func AppendSpillToMachineField(emit: ColumnarMoveNextEmit, fieldName: string, valueType: Type): bool {
        field: FieldInfo? = null
        if !emit.Context.TryEnsureHoistedField(fieldName, valueType, out field) || field == null {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "an expression value of type '" + valueType.Name + "' could not be hoisted across an await")
            return false
        }
        valueLocal := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(valueType), emit.Context.StructuralTypeReferences))
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), valueLocal)
        LoadThis(emit)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), valueLocal)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(field))
        return true
    }

    static func AppendLoadFromMachineField(emit: ColumnarMoveNextEmit, fieldName: string, out valueType: Type): bool {
        valueType = typeof(int)
        if !emit.Context.IsFieldDefined(fieldName) {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "expression spill field '" + fieldName + "' was not defined by iterator classification")
            return false
        }
        field := emit.Context.FieldForName(fieldName)
        valueType = field.FieldType
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.Plan.AddField(field))
        return true
    }

    // The type a bound value produces, without appending anything that runs. An `await`'s type is what
    // its awaiter's `GetResult()` returns, which is one ordinary member lookup away from the operand's
    // own planned type.
    static func TryDiscoverBoundValueType(emit: ColumnarMoveNextEmit, node: int, out resultType: Type): bool {
        resultType = typeof(int)
        nodes := emit.Context.Nodes
        // AN `on` SUBSCRIPTION'S TYPE IS KNOWN WITHOUT PLANNING IT, and it MUST be answered that way:
        // this discovery runs the value into a plan nobody executes, and planning an `on` whose handler
        // is a lambda would define that lambda's method on the machine a second time.
        if nodes.Kind(node) == ColumnarExpressionNodeKind.OnSubscriptionExpression {
            resultType = typeof(NSharpLang.Runtime.NSharpEventSubscription)
            return true
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.AsExpression && nodes.ChildCount(node) == 2 {
            canonical := ""
            targetNode := nodes.Child(node, 1)
            if !ColumnarTypeOfPlanner.TryBuildTypeCanonical(nodes, emit.Context.Source, targetNode, 0, out canonical) || !ColumnarConstructionPlanner.TryResolveExactType(nodes, canonical, emit.Context.RequiredScope().Bindings, out resultType) {
                return false
            }
            return !ColumnarCodePlanExecutor.IsVoidType(resultType)
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.PostfixUnary {
            target := nodes.Child(node, 0)
            return TryDiscoverScopedValueType(emit, nodes, emit.Context.Source, target, out resultType) && resultType == typeof(int)
        }
        // AN INTERPOLATED STRING IS A `string` without planning it, in both machines. The live append
        // (`AppendIteratorInterpolatedString`) needs the machine's emitter for its holes, and a
        // synchronous machine's discovery pass runs without one, so asking the value owner here
        // would refuse `s := $"v{a}"` in a `func*` while the same line works in an `async func*`.
        if nodes.Kind(node) == ColumnarExpressionNodeKind.StringLiteralExpression {
            literal := ""
            parts := new List<ColumnarInterpolationPart>()
            holeNodes := new ColumnarNodeTable[](0)
            holeSources := new string[](0)
            holeRoots := new int[](0)
            holeSourceOffsets := new int[](0)
            if ColumnarIteratorPlanner.TryParseInterpolatedExpression(nodes, emit.Context.Source, node, out literal, out parts, out holeNodes, out holeSources, out holeRoots, out holeSourceOffsets) {
                resultType = typeof(string)
                return true
            }
        }
        if nodes.Kind(node) != ColumnarExpressionNodeKind.AwaitExpression {
            return TryDiscoverScopedValueType(emit, nodes, emit.Context.Source, node, out resultType)
        }
        if nodes.ChildCount(node) != 1 {
            return false
        }
        selected := SelectedAwaitablePatternForNode(emit, node)
        if selected == null || selected.ReflectedAwaiter == null && selected.SourceAwaiter == null {
            return false
        }
        if !TryResolveAwaitPatternType(emit, selected.ResultType, out resultType) || resultType == null || ColumnarCodePlanExecutor.IsVoidType(resultType) {
            return false
        }
        return true
    }

    static func SelectedAwaitablePatternForNode(emit: ColumnarMoveNextEmit, awaitNode: int): AnalyzerAwaitablePatternBinding? {
        if emit == null || awaitNode < 0 {
            return null
        }
        semanticModel := emit.Context.RequiredScope().Facts.SemanticModel
        if semanticModel == null {
            return null
        }
        nodes := CurrentExpressionNodes(emit)
        source := emit.Context.Source
        sourceFile := new ColumnarSourceFile("", source, emit.Context.SourceFileId, ColumnarEmissionPlanner.BuildLineStarts(source))
        absoluteStart := emit.ExpressionSourceOffset + nodes.SpanStart(awaitNode)
        position := ColumnarEmissionPlanner.PositionAt(sourceFile, absoluteStart)
        selected: AnalyzerAwaitablePatternBinding? = null
        return AwaitablePatternBinder.TryGetAnalyzerBindingAt(semanticModel, position.Line, position.Column, out selected) ? selected : null
    }

    // Type discovery happens before a value is appended, but nested await arguments still belong to
    // this machine. Publish the live emitter while the scratch asks the shared call planner to type
    // them, then restore the surrounding binding so speculative planning cannot leak its owner.
    static func TryDiscoverScopedValueType(emit: ColumnarMoveNextEmit, nodes: ColumnarNodeTable, source: string, node: int, out resultType: Type): bool {
        resultType = typeof(int)
        scope := emit.Context.RequiredScope()
        bindings := scope.Bindings
        previousEmitter := bindings.IteratorMoveNextEmitter
        bindings.IteratorMoveNextEmitter = emit
        try {
            return scope.TryDiscoverValueType(nodes, source, node, out resultType)
        } finally {
            bindings.IteratorMoveNextEmitter = previousEmitter
        }
    }

    // ── `on` / `off` INSIDE A GENERATOR BODY ──────────────────────────────────────────────────
    //
    // A subscription made before a `yield` and detached after it is the whole reason this belongs in a
    // generator: the handle is an ordinary local, so the machine hoists it into a field like every
    // other local, and the two halves of the feature span a suspension without knowing they did.
    //
    // THE LOWERING IS THE ORDINARY EMITTER'S, WRITTEN AS PLAN ROWS. `on` evaluates to a
    // `NSharpEventSubscription<THandler>`: attach the handler through the event's own `add_`, keep the
    // `remove_` accessor bound to this receiver as an `Action<THandler>`, and hand both to the handle.
    // A VIRTUAL remove accessor is taken with `ldvirtftn` over the receiver, so an override wins
    // exactly as it would at a call site — which is why the plan needed that row at all.
    //
    // Nothing here is an event-name table or a modelled-API list: the owner comes from ordinary scoped
    // resolution (a type name for a static event, the planned receiver's own type otherwise) and every
    // fact about the event is read off the `EventInfo` reflection already answers, or off the source
    // definition for a type this compilation is still building.
    static func AppendOnSubscription(emit: ColumnarMoveNextEmit, node: int, out resultType: Type): bool {
        resultType = typeof(int)
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        if nodes.ChildCount(node) != 2 {
            emit.Context.Decline("emit.iterator.on-shape", "`on` subscription is missing its event target or handler")
            return false
        }
        targetNode := nodes.Child(node, 0)
        handlerNode := nodes.Child(node, 1)
        eventName := ColumnarNodeTextFacts.Text(nodes, source, targetNode)
        if eventName.Length == 0 {
            emit.Context.Decline("emit.iterator.on-shape", "`on` subscription target names no event")
            return false
        }
        if nodes.Kind(targetNode) != ColumnarExpressionNodeKind.MemberAccessExpression || nodes.ChildCount(targetNode) != 1 {
            // `on base.<Event>` inside a generator reaches its enclosing instance through `<>__this`,
            // but the machine carries no handle for that instance's BASE type, so the accessors cannot
            // be found. Said by shape rather than lowered to the wrong pair.
            emit.Context.Decline("emit.iterator.on-target-shape", "an `on` subscription inside a generator body must name `<receiver>.<Event>`")
            return false
        }

        receiverNode := nodes.Child(targetNode, 0)
        let ownerType: System.Type? = null
        receiverLocal := 0 - 1
        let staticOwner: System.Type? = null
        if TryResolveIteratorEventOwnerTypeName(emit, receiverNode, out staticOwner) && IteratorEventOnChain(emit, staticOwner, eventName, true) {
            ownerType = staticOwner
        } else {
            receiverType := typeof(int)
            if !AppendValue(emit, receiverNode, out receiverType) {
                return false
            }
            if receiverType.IsValueType {
                emit.Context.Decline("emit.iterator.on-value-type-receiver", "an instance event cannot be bound through a value-type receiver")
                return false
            }
            receiverLocal = emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(receiverType), emit.Context.StructuralTypeReferences))
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), receiverLocal)
            ownerType = receiverType
        }

        // Declared with the out parameters' own types: the accessors' `true` answer writes all three.
        let handlerType: System.Type = null
        let addMethod: System.Reflection.MethodInfo = null
        let removeMethod: System.Reflection.MethodInfo = null
        if !TryResolveIteratorEventAccessors(emit, ownerType, eventName, receiverLocal < 0, out handlerType, out addMethod, out removeMethod) {
            emit.Context.Decline("emit.iterator.on-event-lookup", "no accessible event '" + eventName + "' on '" + ownerType.Name + "'")
            return false
        }
        if addMethod.IsStatic != (receiverLocal < 0) {
            emit.Context.Decline("emit.iterator.on-receiver-kind", "event '" + eventName + "' does not match the receiver it was given")
            return false
        }

        if ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(handlerNode)) {
            if !AppendLambda(emit, handlerNode, handlerType, emit.Context.RequiredScope().Bindings, emit.Plan) {
                return false
            }
        } else if !AppendSiblingMethodGroupHandler(emit, handlerNode, handlerType) && !AppendStoredValue(emit, handlerNode, handlerType) {
            return false
        }

        handlerTypeIndex := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(handlerType), emit.Context.StructuralTypeReferences)
        handlerLocal := emit.Plan.DeclarePlanLocal(handlerTypeIndex)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), handlerLocal)

        if receiverLocal >= 0 {
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
        }
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), handlerLocal)
        addOpCode := ColumnarCodePlanContract.Callvirt()
        if addMethod.IsStatic {
            addOpCode = ColumnarCodePlanContract.Call()
        }
        emit.Plan.AppendMethodInstruction(addOpCode, emit.Plan.AddMethod(addMethod))

        // THE REMOVE ACCESSOR, BOUND TO THIS RECEIVER, as the `Action<THandler>` the handle keeps. The
        // `dup` before `ldvirtftn` is load-bearing: the opcode POPS the receiver it reads the v-table
        // from, and the delegate constructor still needs that same receiver as its first argument.
        actionType := typeof(Action<int>).GetGenericTypeDefinition().MakeGenericType([handlerType])
        actionCtor := actionType.GetConstructor([typeof(object), typeof(IntPtr)])
        if actionCtor == null {
            emit.Context.Decline("emit.iterator.on-remove-delegate", "Action<T> has no (object, IntPtr) constructor")
            return false
        }
        if receiverLocal < 0 {
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
            emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Ldftn(), emit.Plan.AddMethod(removeMethod))
        } else {
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
            if removeMethod.IsVirtual && !removeMethod.IsFinal {
                emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
                emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Ldvirtftn(), emit.Plan.AddMethod(removeMethod))
            } else {
                emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Ldftn(), emit.Plan.AddMethod(removeMethod))
            }
        }
        emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructor(actionCtor))
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), handlerLocal)

        let openSubscription: System.Type? = null
        if !ColumnarTypeOfPlanner.TryResolveRuntimeGenericDefinition("NSharpLang.Runtime.NSharpEventSubscription`1", "NSharpLang.Runtime", out openSubscription) {
            emit.Context.Decline("emit.iterator.on-runtime-handle", "the N# runtime's event-subscription handle type could not be resolved")
            return false
        }
        subscriptionType := openSubscription.MakeGenericType([handlerType])
        subscriptionCtor := subscriptionType.GetConstructor([actionType, handlerType])
        if subscriptionCtor == null {
            emit.Context.Decline("emit.iterator.on-runtime-handle", "the N# runtime's event-subscription handle has no (Action<T>, T) constructor")
            return false
        }
        emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructor(subscriptionCtor))
        // THE STATIC TYPE IS THE NON-GENERIC ROOT, the same identity the ordinary emitter and the
        // analyzer both give the expression, so `off` measures against one thing everywhere.
        resultType = typeof(NSharpLang.Runtime.NSharpEventSubscription)
        return true
    }

    // A FREE FUNCTION NAMED AS THE HANDLER. `on list.CollectionChanged TallyHandler` converts a method
    // group to the event's delegate exactly as an inline lambda does, and inside a generator the group
    // is a SIBLING — a top-level `func`, which emits as a static method — so the delegate is built the
    // way a static one is: `ldnull; ldftn <m>; newobj <Delegate>..ctor`.
    //
    // The group is admitted only when its signature IS the delegate's `Invoke`, by exact parameter and
    // return identity. A near miss falls through to the ordinary value door, which reports the
    // mismatch against the target type rather than silently binding the wrong method.
    static func AppendSiblingMethodGroupHandler(emit: ColumnarMoveNextEmit, handlerNode: int, handlerType: Type): bool {
        nodes := emit.Context.Nodes
        if nodes.Kind(handlerNode) != ColumnarExpressionNodeKind.IdentifierExpression {
            return false
        }
        // A BINDING OF THAT SPELLING SHADOWS THE FREE FUNCTION, exactly as a local shadows one in an
        // ordinary body: a hoisted field of the machine (every parameter and local of the generator is
        // one), an enclosing member reached through the captured receiver, or a root binding the node
        // table records. Any of them and the ordinary value door answers instead. An enclosing member
        // also keeps the provisional plan aligned with the analyzer after NL209 has ruled out a clean
        // member/free-function collision (`ColumnarProvisionalMemberBinding`).
        name := nodes.Text(emit.Context.Source, handlerNode)
        if name.Length == 0 || emit.Context.HasHoistedField(name) || emit.Context.EnclosingFieldIndex(name) >= 0 || nodes.HasAdditionalRootBinding(name) {
            return false
        }
        let sibling: NSharpLang.Compiler.Columnar.ColumnarSiblingCallFacts? = null
        iteratorFacts := emit.Context.RequiredScope().Facts
        if !iteratorFacts.SiblingCallables.TryGetValue(name, out sibling) || ColumnarProvisionalMemberBinding.HasEnclosingMember(iteratorFacts.EnclosingTypeDefinition, name) {
            return false
        }
        if sibling.TypeParameterCount != 0 || !sibling.Method.IsStatic {
            return false
        }
        invoke := DelegateInvokeOrNull(handlerType)
        constructor := DelegateConstructorOrNull(handlerType)
        if invoke == null || constructor == null {
            return false
        }
        invokeParameters := invoke.ParameterTypes
        if invokeParameters.Length != sibling.ParameterTypes.Length || invoke.ReturnType != sibling.ReturnType {
            return false
        }
        index := 0
        while index < invokeParameters.Length {
            if invokeParameters[index] != sibling.ParameterTypes[index] || sibling.ParameterModifierKinds[index] != 0 {
                return false
            }
            index = index + 1
        }

        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Ldftn(), emit.Plan.AddMethod(sibling.Method))
        emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructor(constructor))
        return true
    }

    // `off <handle>`: the handle is an ordinary value — a hoisted field, a parameter, a call result —
    // and `Unsubscribe()` claims the remove accessor once, which is what makes a second `off` a no-op.
    static func EmitOffStatement(emit: ColumnarMoveNextEmit, node: int): bool {
        nodes := emit.Context.Nodes
        if nodes.ChildCount(node) != 1 {
            emit.Context.Decline("emit.iterator.off-shape", "`off` has no subscription handle")
            return false
        }
        handleType := typeof(int)
        if !AppendValue(emit, nodes.Child(node, 0), out handleType) {
            return false
        }
        subscriptionRoot := typeof(NSharpLang.Runtime.NSharpEventSubscription)
        if !subscriptionRoot.IsAssignableFrom(handleType) {
            emit.Context.Decline("emit.iterator.off-handle-type", "`off` needs a subscription handle, got '" + handleType.Name + "'")
            return false
        }
        unsubscribe := subscriptionRoot.GetMethod("Unsubscribe", Type.EmptyTypes)
        if unsubscribe == null {
            emit.Context.Decline("emit.iterator.off-runtime-handle", "the N# runtime's event-subscription handle has no Unsubscribe()")
            return false
        }
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), emit.Plan.AddMethod(unsubscribe))
        return true
    }

    // WHETHER THE RECEIVER CHAIN NAMES A TYPE RATHER THAN A VALUE. A hoisted binding of the machine or
    // a sibling function of the same spelling shadows a type name, exactly as a local does in an
    // ordinary body; what is left is asked of the source registry first (a type this compilation is
    // still building has no metadata) and then of the external resolver.
    static func TryResolveIteratorEventOwnerTypeName(emit: ColumnarMoveNextEmit, receiverNode: int, out ownerType: Type): bool {
        ownerType = null
        nodes := emit.Context.Nodes
        scope := ColumnarBindingScopeFacts.Of(nodes)
        ownerName := ""
        rootName := ""
        if scope == null || !ColumnarPlannerSupport.TryGetQualifiedName(nodes, emit.Context.Source, receiverNode, 0, true, out ownerName, out rootName) {
            return false
        }
        if emit.Context.HasHoistedField(rootName) || emit.Context.EnclosingFieldIndex(rootName) >= 0 || nodes.HasAdditionalRootBinding(rootName) {
            return false
        }
        facts := emit.Context.RequiredScope().Facts
        sourceOwner: Type = null
        if ownerName == rootName && facts.ExactSourceTypes.TryGetValue(rootName, out sourceOwner) {
            ownerType = sourceOwner
            return true
        }
        let resolved: System.Type? = null
        if !scope.TryResolveExternalStaticOwnerType(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out resolved) {
            return false
        }
        ownerType = resolved
        return true
    }

    // Whether an event of this name and staticness exists on the owner's chain, asked without reading
    // its accessors — the static-owner probe, which must not commit to a receiver-less shape before it
    // knows there is a static event to bind.
    static func IteratorEventOnChain(emit: ColumnarMoveNextEmit, ownerType: Type, eventName: string, staticOnly: bool): bool {
        let handlerType: System.Type? = null
        let addMethod: System.Reflection.MethodInfo? = null
        let removeMethod: System.Reflection.MethodInfo? = null
        return TryResolveIteratorEventAccessors(emit, ownerType, eventName, staticOnly, out handlerType, out addMethod, out removeMethod)
    }

    // THE EVENT, FROM WHICHEVER HALF OF THE SEARCH ANSWERS. A type this compilation declares has no
    // `EventInfo` while its builder is open, so its accessors come from the definition that made them;
    // an external one arrives as metadata. Both halves supply the same three facts.
    static func TryResolveIteratorEventAccessors(emit: ColumnarMoveNextEmit, ownerType: Type, eventName: string, staticOnly: bool, out handlerType: Type, out addMethod: MethodInfo, out removeMethod: MethodInfo): bool {
        handlerType = null
        addMethod = null
        removeMethod = null
        if ownerType == null {
            return false
        }

        sourceEvent := FindIteratorSourceEventOnChain(emit, ownerType, eventName, staticOnly)
        if sourceEvent != null {
            handlerType = sourceEvent.HandlerType
            addMethod = ColumnarSourceSelfInstantiation.BindOn(ColumnarSourceSelfInstantiation.Of(ownerType), sourceEvent.Add)
            removeMethod = ColumnarSourceSelfInstantiation.BindOn(ColumnarSourceSelfInstantiation.Of(ownerType), sourceEvent.Remove)
            return handlerType != null && addMethod != null && removeMethod != null
        }

        flags := BindingFlags.Public | BindingFlags.FlattenHierarchy
        if staticOnly {
            flags = flags | BindingFlags.Static
        } else {
            flags = flags | BindingFlags.Instance
        }
        walk: Type? = ownerType
        while walk != null {
            // A type still being BUILT answers no reflection question — `TypeBuilder.GetEvent` throws
            // rather than answering — so a source rung is skipped rather than asked.
            if walk as TypeBuilder == null && walk as EnumBuilder == null {
                candidate := walk.GetEvent(eventName, flags)
                if candidate != null {
                    candidateHandlerType := candidate.EventHandlerType
                    candidateAddMethod := candidate.GetAddMethod(false)
                    candidateRemoveMethod := candidate.GetRemoveMethod(false)
                    if candidateHandlerType == null || candidateAddMethod == null || candidateRemoveMethod == null {
                        return false
                    }
                    handlerType = candidateHandlerType
                    addMethod = candidateAddMethod
                    removeMethod = candidateRemoveMethod
                    return true
                }
            }
            walk = walk.BaseType
        }
        return false
    }

    static func FindIteratorSourceEventOnChain(emit: ColumnarMoveNextEmit, ownerType: Type, eventName: string, staticOnly: bool): ColumnarEventDef? {
        ownerBuilder := ownerType as TypeBuilder
        if ownerBuilder == null {
            return null
        }
        walk := ColumnarSourceDefinitionResolver.FindByBuilderIdentity(emit.Context.RequiredScope().Facts.StructDefinitions, ownerBuilder)
        while walk != null {
            let candidate: NSharpLang.Compiler.Columnar.ColumnarEventDef? = null
            if walk.Events.TryGetValue(eventName, out candidate) && candidate.IsStatic == staticOnly {
                return candidate
            }
            walk = walk.BaseDef
        }
        return null
    }

    static func LambdaLoopCaptureNames(emit: ColumnarMoveNextEmit, node: int): string[] {
        nodes := emit.Context.Nodes
        childCount := nodes.ChildCount(node)
        parameters := new HashSet<string>(StringComparer.Ordinal)
        p := 0
        while p < childCount - 1 {
            parameters.Add(nodes.Text(emit.Context.Source, nodes.Child(node, p)))
            p = p + 1
        }
        loopCaptures := new HashSet<string>(StringComparer.Ordinal)
        for name in emit.Context.Shape.LoopCaptureNames {
            loopCaptures.Add(name)
        }
        if childCount < 1 {
            return System.Array.Empty<string>()
        }
        captures := ColumnarLambdaPlacementPlanner.PlanCaptureSet(nodes, emit.Context.Source, nodes.Child(node, childCount - 1), parameters, loopCaptures)
        result := new string[](captures.Count)
        captures.CopyTo(result)
        System.Array.Sort(result, StringComparer.Ordinal)
        return result
    }

    // A lambda that closes over an async task machine cannot retain a pointer to its value-type
    // owner. Captured parameters and locals travel through shared StrongBox fields on the display so
    // assignments in the state machine and reads from the closure use the same storage.
    static func StateMachineLambdaCaptureNames(emit: ColumnarMoveNextEmit, node: int): string[] {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        childCount := nodes.ChildCount(node)
        if childCount < 1 {
            return System.Array.Empty<string>()
        }
        parameters := new HashSet<string>(StringComparer.Ordinal)
        parameter := 0
        while parameter < childCount - 1 {
            parameters.Add(nodes.Text(source, nodes.Child(node, parameter)))
            parameter += 1
        }
        capturable := new HashSet<string>(StringComparer.Ordinal)
        index := 0
        while index < emit.Context.FieldNames.Length && index < emit.Context.Fields.Length && index < emit.Context.Shape.FieldRoles.Length {
            role := emit.Context.Shape.FieldRoles[index]
            if emit.Context.Fields[index] != null && (role == ColumnarIteratorPlanner.CapturedParameterFieldRole() || role == ColumnarIteratorPlanner.HoistedLocalFieldRole()) {
                capturable.Add(emit.Context.FieldNames[index])
            }
            index += 1
        }
        captures := ColumnarLambdaPlacementPlanner.PlanCaptureSet(nodes, source, nodes.Child(node, childCount - 1), parameters, capturable)
        result := new string[](captures.Count)
        captureIndex := 0
        for name in captures {
            if emit.Context.IsFieldDefined(name) {
                result[captureIndex] = name
                captureIndex += 1
            }
        }
        if captureIndex == result.Length {
            System.Array.Sort(result, StringComparer.Ordinal)
            return result
        }
        filtered := new string[](captureIndex)
        index = 0
        while index < captureIndex {
            filtered[index] = result[index]
            index += 1
        }
        System.Array.Sort(filtered, StringComparer.Ordinal)
        return filtered
    }

    // A simple nested delegate can live as an instance method on its parent display only when it does
    // not need any of that method's parameters, locals, or lexical receiver. Those bindings belong to
    // the parent method's activation; this shape uses a separate closure conversion and must be
    // declined before IL is appended when it would need those values.
    static func NestedLambdaCapturesOuterBinding(nodes: ColumnarNodeTable, source: string, lambdaNode: int, bindings: ColumnarFragmentBindings): bool {
        if nodes == null || source == null || bindings == null || nodes.ChildCount(lambdaNode) < 1 {
            return true
        }
        parameterCount := nodes.ChildCount(lambdaNode) - 1
        boundNames := new HashSet<string>(StringComparer.Ordinal)
        index := 0
        while index < parameterCount {
            boundNames.Add(nodes.Text(source, nodes.Child(lambdaNode, index)))
            index += 1
        }
        body := nodes.Child(lambdaNode, parameterCount)
        return HasNestedLambdaNode(nodes, body, 0) || NestedLambdaReadsOuterBinding(nodes, source, body, boundNames, bindings, 0)
    }

    static func HasNestedLambdaNode(nodes: ColumnarNodeTable, node: int, depth: int): bool {
        if depth > NestingLimits.DescentCeiling {
            return true
        }
        if ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(node)) {
            return true
        }
        index := 0
        while index < nodes.ChildCount(node) {
            if HasNestedLambdaNode(nodes, nodes.Child(node, index), depth + 1) {
                return true
            }
            index += 1
        }
        return false
    }

    static func NestedLambdaReadsOuterBinding(nodes: ColumnarNodeTable, source: string, node: int, boundNames: HashSet<string>, bindings: ColumnarFragmentBindings, depth: int): bool {
        if depth > NestingLimits.DescentCeiling {
            return true
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.IdentifierExpression && nodes.ValueStart(node) >= 0 {
            name := nodes.Text(source, node)
            if !boundNames.Contains(name) && bindings.IsValueBinding(name) {
                return true
            }
        }
        index := 0
        while index < nodes.ChildCount(node) {
            if NestedLambdaReadsOuterBinding(nodes, source, nodes.Child(node, index), boundNames, bindings, depth + 1) {
                return true
            }
            index += 1
        }
        return false
    }

    static func NestedLambdaReferencesThis(nodes: ColumnarNodeTable, source: string, node: int, depth: int): bool {
        if depth > NestingLimits.DescentCeiling {
            return true
        }
        if ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(nodes, source, node) {
            return true
        }
        index := 0
        while index < nodes.ChildCount(node) {
            if NestedLambdaReferencesThis(nodes, source, nodes.Child(node, index), depth + 1) {
                return true
            }
            index += 1
        }
        return false
    }

    static func TryCreateLambdaDisplay(emit: ColumnarMoveNextEmit, captureNames: string[], out placement: ColumnarIteratorLambdaDisplay): bool {
        placement = null
        context := emit.Context
        builder := context.Builder
        synthesized := context.SynthesizedTypes
        if builder == null || synthesized == null {
            context.Decline("emit.iterator.lambda-unsupported", "a per-iteration lambda requires the state-machine builder and synthesized-type ledger")
            return false
        }
        displayName := context.Shape.TypeName + "<>c__Display" + emit.NextLambda.ToString()
        // A MEMBER machine is nested in its declaring type, and its display nests in the machine: the
        // lambda's body is still that member's body, reaching every member the type holds.
        display: TypeBuilder = null
        if (builder as Type).IsNested {
            display = builder.DefineNestedType(displayName, TypeAttributes.NestedAssembly | TypeAttributes.Class | TypeAttributes.Sealed)
        } else {
            moduleObject: object? = (builder as Type).Module
            module := (ModuleBuilder)moduleObject
            display = module.DefineType(displayName, TypeAttributes.NotPublic | TypeAttributes.Class | TypeAttributes.Sealed)
        }
        smParameters := context.GenericParameters
        displayParameters := System.Type.EmptyTypes
        displayTypeParameters := new Dictionary<string, Type>(StringComparer.Ordinal)
        if smParameters.Length > 0 {
            names := new string[](smParameters.Length)
            i := 0
            while i < names.Length {
                names[i] = smParameters[i].Name
                i = i + 1
            }
            displayBuilders := display.DefineGenericParameters(names)
            displayParameters = new Type[](displayBuilders.Length)
            i = 0
            while i < displayBuilders.Length {
                parameter: Type = displayBuilders[i]
                displayParameters[i] = parameter
                displayTypeParameters[names[i]] = parameter
                i = i + 1
            }
            if !CopyLambdaDisplayGenericConstraints(context, smParameters, displayBuilders, displayParameters) {
                context.Decline("emit.iterator.lambda-unsupported", "a per-iteration lambda display could not preserve its enclosing generic constraints")
                return false
            }
        }
        methodOwnerType: Type = display
        runtimeOwnerType: Type = display
        methodMachineType: Type = builder
        if displayParameters.Length > 0 {
            displayAsType: Type = display
            builderAsType: Type = builder
            methodOwnerType = displayAsType.MakeGenericType(displayParameters)
            runtimeOwnerType = displayAsType.MakeGenericType(smParameters)
            methodMachineType = builderAsType.MakeGenericType(displayParameters)
        }
        displayIdentity := context.Shape.TypeName + ".loop-display:" + emit.NextLambda.ToString()
        context.StructuralTypeReferences.RegisterSynthesizedType(context.SourceFileId, displayIdentity, emit.NextLambda, display, displayTypeParameters)
        constructor: ConstructorInfo = display.DefineDefaultConstructor(MethodAttributes.Public)
        runtimeConstructor := constructor
        if displayParameters.Length > 0 {
            runtimeConstructor = TypeBuilder.GetConstructor(runtimeOwnerType, constructor)
        }
        machineFieldBuilder := display.DefineField("<>__machine", methodMachineType, FieldAttributes.Public)
        machineField: FieldInfo = machineFieldBuilder
        runtimeMachineField: FieldInfo = machineFieldBuilder
        if displayParameters.Length > 0 {
            machineField = TypeBuilder.GetField(methodOwnerType, machineFieldBuilder)
            runtimeMachineField = TypeBuilder.GetField(runtimeOwnerType, machineFieldBuilder)
        }

        captureFields := new FieldInfo[](captureNames.Length)
        runtimeCaptureFields := new FieldInfo[](captureNames.Length)
        machineCaptureFields := new FieldInfo[](captureNames.Length)
        runtimeMachineCaptureFields := new FieldInfo[](captureNames.Length)
        capture := 0
        while capture < captureNames.Length {
            captureName := captureNames[capture]
            sourceBox: FieldInfo? = null
            valueType := context.FieldForName(captureName).FieldType
            boxDefinitionField: FieldInfo = null
            if context.IsLoopCaptured(captureName) {
                if !context.TryEnsureLoopCaptureBox(captureName, valueType, out sourceBox) || sourceBox == null {
                    return false
                }
                boxDefinitionField = context.DefinitionFieldForName(ColumnarIteratorPlanner.LoopCaptureBoxFieldName(captureName))
            } else {
                if !context.TryEnsureAsyncCaptureBox(captureName, valueType, out sourceBox) || sourceBox == null {
                    return false
                }
                boxDefinitionField = context.AsyncCaptureBoxDefinitions[captureName]
            }
            methodMachineCapture: FieldInfo = boxDefinitionField
            if displayParameters.Length > 0 {
                methodMachineCapture = TypeBuilder.GetField(methodMachineType, boxDefinitionField)
            }
            captureType := boxDefinitionField.FieldType
            if displayParameters.Length > 0 {
                let substitutedCaptureType: Type? = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(smParameters, displayParameters, captureType, out substitutedCaptureType) || substitutedCaptureType == null {
                    return false
                }
                captureType = substitutedCaptureType
            }
            captureBuilder := display.DefineField(captureName, captureType, FieldAttributes.Public)
            captureHandle: FieldInfo = captureBuilder
            if displayParameters.Length > 0 {
                captureHandle = TypeBuilder.GetField(methodOwnerType, captureBuilder)
            }
            captureFields[capture] = captureHandle
            runtimeCaptureFields[capture] = captureHandle
            if displayParameters.Length > 0 {
                runtimeCaptureFields[capture] = TypeBuilder.GetField(runtimeOwnerType, captureBuilder)
            }
            machineCaptureFields[capture] = methodMachineCapture
            runtimeMachineCaptureFields[capture] = sourceBox
            capture = capture + 1
        }

        let receiverField: FieldInfo? = null
        let runtimeReceiverField: FieldInfo? = null
        let runtimeMachineReceiver: FieldInfo? = null
        if context.HasHoistedField("<>__this") {
            machineReceiverDefinition := context.DefinitionFieldForName("<>__this")
            methodMachineReceiver: FieldInfo = machineReceiverDefinition
            if displayParameters.Length > 0 {
                methodMachineReceiver = TypeBuilder.GetField(methodMachineType, machineReceiverDefinition)
            }
            receiverBuilder := display.DefineField("<>__this", methodMachineReceiver.FieldType, FieldAttributes.Public)
            receiverHandle: FieldInfo = receiverBuilder
            if displayParameters.Length > 0 {
                receiverHandle = TypeBuilder.GetField(methodOwnerType, receiverBuilder)
            }
            receiverField = receiverHandle
            runtimeReceiverField = receiverHandle
            if displayParameters.Length > 0 {
                runtimeReceiverField = TypeBuilder.GetField(runtimeOwnerType, receiverBuilder)
            }
            runtimeMachineReceiver = context.FieldForName("<>__this")
        }
        synthesized.Add(display)
        placement = new ColumnarIteratorLambdaDisplay(display, methodOwnerType, runtimeOwnerType, constructor, runtimeConstructor, machineField, runtimeMachineField, captureNames, captureFields, runtimeCaptureFields, machineCaptureFields, runtimeMachineCaptureFields, receiverField, runtimeReceiverField, runtimeMachineReceiver, displayTypeParameters)
        return true
    }

    static func CopyLambdaDisplayGenericConstraints(context: ColumnarIteratorEmitContext, sourceParameters: Type[], destinationBuilders: GenericTypeParameterBuilder[], destinationParameters: Type[]): bool {
        if sourceParameters.Length != destinationBuilders.Length || destinationBuilders.Length != destinationParameters.Length || context.GenericSpecialConstraints.Length != destinationBuilders.Length || context.GenericBaseConstraints.Length != destinationBuilders.Length || context.GenericInterfaceConstraints.Length != destinationBuilders.Length {
            return false
        }
        index := 0
        while index < destinationBuilders.Length {
            destinationBuilders[index].SetGenericParameterAttributes((GenericParameterAttributes)ColumnarGenericConstraintPlanner.AttributeBitsFor(context.GenericSpecialConstraints[index]))
            sourceBase := context.GenericBaseConstraints[index]
            if sourceBase != null {
                let destinationBase: Type? = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(sourceParameters, destinationParameters, sourceBase, out destinationBase) || destinationBase == null {
                    return false
                }
                destinationBuilders[index].SetBaseTypeConstraint(destinationBase)
            }
            sourceInterfaces := context.GenericInterfaceConstraints[index]
            destinationInterfaces := new Type[](sourceInterfaces.Length)
            interfaceIndex := 0
            while interfaceIndex < sourceInterfaces.Length {
                let destinationInterface: Type? = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(sourceParameters, destinationParameters, sourceInterfaces[interfaceIndex], out destinationInterface) || destinationInterface == null {
                    return false
                }
                destinationInterfaces[interfaceIndex] = destinationInterface
                interfaceIndex = interfaceIndex + 1
            }
            if destinationInterfaces.Length > 0 {
                destinationBuilders[index].SetInterfaceConstraints(destinationInterfaces)
            }
            index = index + 1
        }
        return true
    }

    // A LAMBDA, AS A METHOD ON ITS EXACT CLOSURE OWNER.
    //
    // A generator has already hoisted every parameter and every local of its body into a field of its
    // own machine, so a lambda that captures only machine fields stays a private instance method on
    // that machine. A loop-declared capture instead selects a per-evaluation display that snapshots
    // the current StrongBox references and points back to the machine for ordinary outside bindings.
    //
    // The lambda's SIGNATURE is the delegate's own `Invoke`, so the target type decides the parameter
    // types and the result — the same rule an ordinary lambda conversion follows. Its body is planned
    // by the shared expression door against the selected capture scope and its own parameter slots.
    // Async wrapping is applied after selecting this owner, preserving per-iteration storage.
    static func AppendLambda(emit: ColumnarMoveNextEmit, node: int, delegateType: Type): bool {
        return AppendLambda(emit, node, delegateType, emit.Context.RequiredScope().Bindings, emit.Plan)
    }

    // Nested delegates are created in the method that owns the call site, which may be a generated
    // closure method instead of MoveNext. Keep the emitter's active plan aligned with that method
    // while appending the delegate construction.
    static func AppendLambda(emit: ColumnarMoveNextEmit, node: int, delegateType: Type, bindings: ColumnarFragmentBindings, targetPlan: ColumnarCodePlan): bool {
        if emit == null || bindings == null || targetPlan == null {
            throw new InvalidOperationException("Lambda emission requires its owning method plan and bindings.")
        }
        previousPlan := emit.Plan
        emit.Plan = targetPlan
        try {
            return AppendLambdaCore(emit, node, delegateType, bindings)
        } finally {
            emit.Plan = previousPlan
        }
    }

    static func AppendLambdaCore(emit: ColumnarMoveNextEmit, node: int, delegateType: Type, bindings: ColumnarFragmentBindings): bool {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        isAsync := ColumnarLambdaNodeFacts.IsAsyncLambda(nodes.Kind(node))
        invoke := DelegateInvokeOrNull(delegateType)
        if invoke == null {
            emit.Context.Decline("emit.iterator.lambda-unsupported", "a lambda in an iterator body needs a delegate type to convert to, not '" + delegateType.Name + "'")
            return false
        }
        constructor := DelegateConstructorOrNull(delegateType)
        if constructor == null {
            emit.Context.Decline("emit.iterator.lambda-unsupported", "'" + delegateType.Name + "' has no (object, native int) constructor to build a lambda from")
            return false
        }
        builder := emit.Context.Builder
        if builder == null {
            emit.Context.Decline("emit.iterator.lambda-unsupported", "a lambda in an iterator body requires the state-machine builder")
            return false
        }
        captureNames := LambdaLoopCaptureNames(emit, node)
        parentOwnerType: Type? = null
        currentInstance := bindings.CurrentInstance
        nestedOwner := currentInstance != null && !Object.ReferenceEquals(currentInstance.ExactType, emit.Context.StateMachineType)
        nestedOwnerBuilder: TypeBuilder? = null
        if nestedOwner {
            if currentInstance == null {
                emit.Context.Decline("emit.iterator.lambda-nested-owner", "the enclosing lambda has no instance to own a nested delegate method")
                return false
            }
            parentOwnerType = currentInstance.ExactType
            if parentOwnerType == null {
                emit.Context.Decline("emit.iterator.lambda-nested-owner", "the enclosing lambda instance has no runtime type to own a nested delegate method")
                return false
            }
            if isAsync || NestedLambdaCapturesOuterBinding(nodes, source, node, bindings) || NestedLambdaReferencesThis(nodes, source, nodes.Child(node, nodes.ChildCount(node) - 1), 0) {
                emit.Context.Decline("emit.iterator.lambda-nested-capture", "a nested lambda in an async closure may not capture its enclosing lambda's bindings or `this` yet")
                return false
            }
            nestedOwnerBuilder = parentOwnerType as TypeBuilder
            if nestedOwnerBuilder == null && parentOwnerType.IsGenericType {
                nestedOwnerBuilder = parentOwnerType.GetGenericTypeDefinition() as TypeBuilder
            }
            if nestedOwnerBuilder == null {
                emit.Context.Decline("emit.iterator.lambda-nested-owner", "the enclosing lambda type cannot own a nested delegate method")
                return false
            }
        }
        if isAsync || emit.Context.StateMachineIsValueType {
            allMachineCaptures := new SortedSet<string>(StringComparer.Ordinal)
            for loopCapture in captureNames {
                allMachineCaptures.Add(loopCapture)
            }
            for machineCapture in StateMachineLambdaCaptureNames(emit, node) {
                allMachineCaptures.Add(machineCapture)
            }
            captureNames = new string[](allMachineCaptures.Count)
            captureIndex := 0
            for machineCaptureName in allMachineCaptures {
                captureNames[captureIndex] = machineCaptureName
                captureIndex += 1
            }
        }
        if nestedOwner && captureNames.Length > 0 {
            emit.Context.Decline("emit.iterator.lambda-nested-capture", "a nested lambda in an async closure may not capture its enclosing lambda's bindings or `this` yet")
            return false
        }
        let display: ColumnarIteratorLambdaDisplay? = null
        needsDisplay := captureNames.Length > 0 || isAsync || (emit.Context.StateMachineIsValueType && !nestedOwner)
        if needsDisplay && !TryCreateLambdaDisplay(emit, captureNames, out display) {
            if !emit.Context.Declined {
                emit.Context.Decline("emit.iterator.lambda-display", "the capture display for an async lambda could not be built")
            }
            return false
        }

        invokeParameters := invoke.ParameterTypes
        childCount := nodes.ChildCount(node)
        if childCount - 1 != invokeParameters.Length {
            emit.Context.Decline("emit.iterator.lambda-unsupported", "this lambda declares " + (childCount - 1).ToString() + " parameter(s) but '" + delegateType.Name + "' takes " + invokeParameters.Length.ToString())
            return false
        }
        parameterTypes := new Type[](invokeParameters.Length)
        parameterOrdinals := new Dictionary<string, int>(StringComparer.Ordinal)
        parameterTypeMap := new Dictionary<string, Type>(StringComparer.Ordinal)
        parameterNames := new string[](invokeParameters.Length)
        ownerBuilder: TypeBuilder = builder
        if nestedOwner {
            ownerBuilder = nestedOwnerBuilder
        }
        if display != null {
            ownerBuilder = display.Definition
        }
        smParameters := emit.Context.GenericParameters
        ownerParameters := ownerBuilder.GetGenericArguments()
        p := 0
        while p < invokeParameters.Length {
            parameterType := invokeParameters[p]
            if display != null && smParameters.Length > 0 {
                substitutedParameter := parameterType
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(smParameters, ownerParameters, parameterType, out substitutedParameter) {
                    emit.Context.Decline("emit.iterator.lambda-generic-signature", "an async lambda parameter type could not be rebound to its capture display")
                    return false
                }
                parameterType = substitutedParameter
            }
            parameterTypes[p] = parameterType
            parameterName := nodes.Text(source, nodes.Child(node, p))
            parameterOrdinals[parameterName] = p + 1
            parameterTypeMap[parameterName] = parameterTypes[p]
            parameterNames[p] = parameterName
            p = p + 1
        }
        returnType: Type = invoke.ReturnType
        if display != null && smParameters.Length > 0 {
            substitutedReturn := returnType
            if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(smParameters, ownerParameters, returnType, out substitutedReturn) {
                emit.Context.Decline("emit.iterator.lambda-generic-signature", "the async lambda's return type could not be rebound to its capture display")
                return false
            }
            returnType = substitutedReturn
        }
        bodyReturnType := returnType
        if isAsync && !TryGetAsyncLambdaResultType(returnType, out bodyReturnType) {
            emit.Context.Decline("emit.iterator.lambda-async-target", "an `async` lambda inside a generator needs a delegate returning Task, Task<T>, ValueTask or ValueTask<T>")
            return false
        }

        lambdaName := "<>__lambda" + emit.NextLambda.ToString()
        emit.NextLambda = emit.NextLambda + 1
        lambdaVisibility := display == null ? MethodAttributes.Private : MethodAttributes.Assembly
        lambdaMethod := ownerBuilder.DefineMethod(lambdaName, lambdaVisibility | MethodAttributes.HideBySig, returnType, parameterTypes)
        ColumnarLambdaPlacementPlanner.DefineSourceParameterNames(lambdaMethod, parameterNames)
        lambdaScope: ColumnarIteratorBodyScope? = null
        if nestedOwner {
            lambdaScope = ColumnarIteratorBodyScope.Create(parentOwnerType, emit.Context.RequiredScope().Facts, emit.Context.TypeParameters, parameterOrdinals, parameterTypeMap, emit.Context.StateMachineIsValueType, emit.Context.GenericParameters, emit.Context.GenericInterfaceConstraints)
            lambdaScope.Bindings.IteratorMoveNextEmitter = emit
        } else {
            lambdaScope = CreateLambdaBodyScope(emit, display, parameterOrdinals, parameterTypeMap)
        }
        if lambdaScope == null {
            emit.Context.Decline("emit.iterator.lambda-scope", "the body scope for an async lambda could not be built")
            return false
        }
        if isAsync {
            if display == null {
                emit.Context.Decline("emit.iterator.lambda-async-owner", "an async lambda requires a stable closure display for its task state machine")
                return false
            }
            request := new ColumnarIteratorAsyncLambdaRequest(
                node,
                emit.NextLambda - 1,
                nodes.Child(node, childCount - 1),
                lambdaMethod,
                display.Definition,
                false,
                parameterNames,
                parameterTypes,
                bodyReturnType,
                returnType,
                new string[](0),
                new FieldInfo[](0),
                display.CaptureNames,
                display.CaptureFields,
                display.EnclosingReceiverField
            )
            emit.Context.AsyncLambdaRequests.Add(request)
        } else if !AppendLambdaBody(emit, nodes.Child(node, childCount - 1), lambdaMethod, lambdaScope, bodyReturnType, returnType) {
            if !emit.Context.Declined {
                emit.Context.Decline("emit.iterator.lambda-body", "the body of a lambda could not be lowered")
            }
            return false
        }

        lambdaHandle: MethodInfo = lambdaMethod
        instantiation := emit.Context.GenericMemberType
        if nestedOwner {
            instantiation = null
            if parentOwnerType == null {
                emit.Context.Decline("emit.iterator.lambda-nested-owner", "the enclosing lambda has no runtime type to close its nested delegate method")
                return false
            }
            if parentOwnerType.IsGenericType {
                instantiation = parentOwnerType
            }
        }
        if display != null {
            if smParameters.Length > 0 {
                lambdaHandle = TypeBuilder.GetMethod(display.RuntimeOwnerType, lambdaMethod)
            }
            for captureName in display.CaptureNames {
                if !emit.Context.IsLoopCaptured(captureName) && !AppendEnsureAsyncCaptureBox(emit, captureName) {
                    if !emit.Context.Declined {
                        emit.Context.Decline("emit.iterator.lambda-capture", "captured value '" + captureName + "' could not be moved into async lambda storage")
                    }
                    return false
                }
            }
            displayTypePool := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(display.RuntimeOwnerType), emit.Context.StructuralTypeReferences)
            displayLocal := emit.Plan.DeclarePlanLocal(displayTypePool)
            emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructorWithSignature(display.RuntimeConstructor, display.RuntimeOwnerType, System.Type.EmptyTypes))
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), displayLocal)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), displayLocal)
            LoadThis(emit)
            if emit.Context.StateMachineIsValueType {
                machineTypePool := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(emit.Context.StateMachineType), emit.Context.StructuralTypeReferences)
                emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldobj(), machineTypePool)
            }
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(display.RuntimeMachineField))
            capture := 0
            while capture < display.CaptureNames.Length {
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), displayLocal)
                LoadThis(emit)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.Plan.AddField(display.RuntimeMachineCaptureFields[capture]))
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(display.RuntimeCaptureFields[capture]))
                capture = capture + 1
            }
            if display.RuntimeEnclosingReceiverField != null && display.RuntimeMachineReceiverField != null {
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), displayLocal)
                LoadThis(emit)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.Plan.AddField(display.RuntimeMachineReceiverField))
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(display.RuntimeEnclosingReceiverField))
            }
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), displayLocal)
        } else if instantiation != null {
            lambdaHandle = TypeBuilder.GetMethod(instantiation, lambdaMethod)
            LoadThis(emit)
        } else {
            LoadThis(emit)
        }
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Ldftn(), emit.Plan.AddMethod(lambdaHandle))
        emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructor(constructor))
        return true
    }

    // The lambda's own body, planned into its selected machine or per-iteration display method.
    static func CreateLambdaBodyScope(emit: ColumnarMoveNextEmit, display: ColumnarIteratorLambdaDisplay?, parameterOrdinals: Dictionary<string, int>, parameterTypes: Dictionary<string, Type>): ColumnarIteratorBodyScope? {
        context := emit.Context
        if display == null {
            scope := ColumnarIteratorBodyScope.Create(context.StateMachineType, context.RequiredScope().Facts, context.TypeParameters, parameterOrdinals, parameterTypes, context.StateMachineIsValueType, context.GenericParameters, context.GenericInterfaceConstraints)
            scope.Bindings.IteratorMoveNextEmitter = emit
            index := 0
            while index < context.FieldNames.Length && index < context.Fields.Length {
                if context.Fields[index] != null {
                    scope.PublishField(context.FieldNames[index], context.Fields[index])
                }
                index = index + 1
            }
            // A machine lambda reads no loop-captured name (one that did would have selected a display), so
            // only the captures whose declaration the body has ALREADY lowered are published; a loop local
            // declared after this lambda has no field yet and gets its box when that declaration defines it.
            capture := 0
            while capture < context.Shape.LoopCaptureNames.Length {
                name := context.Shape.LoopCaptureNames[capture]
                boxField: FieldInfo? = null
                if context.IsFieldDefined(name) && context.TryEnsureLoopCaptureBox(name, context.FieldForName(name).FieldType, out boxField) && boxField != null {
                    scope.PublishBoxedCapture(name, boxField, context.FieldForName(name).FieldType)
                }
                capture = capture + 1
            }
            if scope.HasField("<>__this") {
                HideLambdaBindings(context, scope, parameterOrdinals)
                scope.PublishEnclosingReceiver(scope.FieldHandle("<>__this"), context.EnclosingFieldNames, context.EnclosingFields)
            }
            return scope
        }

        scope := ColumnarIteratorBodyScope.Create(display.MethodOwnerType, context.RequiredScope().Facts, display.TypeParameters, parameterOrdinals, parameterTypes, false, context.GenericParameters, context.GenericInterfaceConstraints)
        scope.Bindings.IteratorMoveNextEmitter = emit
        index := 0
        while index < context.FieldNames.Length && index < context.Fields.Length {
            definitionField := context.DefinitionFields[index]
            capturedDirectly := false
            for captureName in display.CaptureNames {
                if captureName == context.FieldNames[index] {
                    capturedDirectly = true
                }
            }
            if definitionField != null && !capturedDirectly {
                machineField := definitionField
                if display.TypeParameters.Count > 0 {
                    machineField = TypeBuilder.GetField(display.MachineField.FieldType, definitionField)
                }
                scope.PublishDisplayedMachineField(context.FieldNames[index], display.MachineField, machineField)
            }
            index = index + 1
        }
        capture := 0
        while capture < display.CaptureNames.Length {
            valueType := display.CaptureFields[capture].FieldType.GetGenericArguments()[0]
            scope.PublishBoxedCapture(display.CaptureNames[capture], display.CaptureFields[capture], valueType)
            capture = capture + 1
        }
        if display.EnclosingReceiverField != null {
            HideLambdaBindings(context, scope, parameterOrdinals)
            scope.PublishEnclosingReceiver(display.EnclosingReceiverField, context.EnclosingFieldNames, context.EnclosingFields)
        }
        return scope
    }

    // A lambda's body sees a member exactly where the lambda was written sees it, less the names its own
    // parameters take for the whole lambda.
    static func HideLambdaBindings(context: ColumnarIteratorEmitContext, scope: ColumnarIteratorBodyScope, parameterOrdinals: Dictionary<string, int>) {
        scope.HideAsIn(context.RequiredScope())
        for parameterName in parameterOrdinals.Keys {
            scope.HideEnclosingMember(parameterName)
        }
    }

    static func AppendLambdaBody(emit: ColumnarMoveNextEmit, bodyNode: int, lambdaMethod: MethodBuilder, scope: ColumnarIteratorBodyScope, bodyReturnType: Type, methodReturnType: Type): bool {
        context := emit.Context
        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        previousPlan := emit.Plan
        previousThisArg := emit.ThisArg
        emit.Plan = plan
        if HasNestedLambdaNode(context.Nodes, bodyNode, 0) {
            lambdaThisType := plan.AddType(context.StructuralTypeReferences.SelectRuntimeType(scope.StateMachineType), context.StructuralTypeReferences)
            emit.ThisArg = plan.AddArgument(0, lambdaThisType, scope.StateMachineType.IsValueType)
        }
        try {
            fallsThrough := true
            if context.Nodes.Kind(bodyNode) == ColumnarStatementNodeKind.BlockStatement {
                if !AppendLambdaBlockStatement(emit, scope, bodyNode, plan, bodyReturnType, out fallsThrough) {
                    return false
                }
                if fallsThrough && !ColumnarCodePlanExecutor.IsVoidType(bodyReturnType) {
                    context.Decline("emit.iterator.lambda-unsupported", "every path through this lambda must return a value")
                    return false
                }
            } else if ColumnarCodePlanExecutor.IsVoidType(bodyReturnType) && ColumnarExpressionSyntaxFacts.IsStatementExpression(context.Nodes, context.Source, bodyNode) {
                expressionType := typeof(int)
                if !scope.TryAppendValue(context.Nodes, context.Source, bodyNode, plan, out expressionType) {
                    context.Decline("emit.iterator.lambda-unsupported", "the statement expression in a void-returning lambda in an iterator body could not be lowered")
                    return false
                }
                if !ColumnarCodePlanExecutor.IsVoidType(expressionType) {
                    plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
                }
            } else if !scope.TryAppendTargetTypedValue(context.Nodes, context.Source, bodyNode, plan, bodyReturnType) {
                context.Decline("emit.iterator.lambda-unsupported", "the body of a lambda in an iterator body could not be lowered as '" + bodyReturnType.Name + "'")
                return false
            }
            if fallsThrough {
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
            }
            plan.CompleteMethodBody(methodReturnType)
            ColumnarCodePlanExecutor.Execute(plan, lambdaMethod.GetILGenerator(), context.RequiredScope().Facts.ModifiedMemberReferences)
            return true
        } finally {
            emit.Plan = previousPlan
            emit.ThisArg = previousThisArg
        }
    }

    static func TryGetAsyncLambdaResultType(returnType: Type, out resultType: Type): bool {
        resultType = ColumnarTypeOfPlanner.RequiredVoidType()
        if returnType == typeof(System.Threading.Tasks.Task) || returnType == typeof(System.Threading.Tasks.ValueTask) {
            return true
        }
        if !returnType.IsGenericType {
            return false
        }
        definition := returnType.GetGenericTypeDefinition()
        if definition != typeof(System.Threading.Tasks.Task<int>).GetGenericTypeDefinition() && definition != typeof(System.Threading.Tasks.ValueTask<int>).GetGenericTypeDefinition() {
            return false
        }
        resultType = returnType.GetGenericArguments()[0]
        return true
    }

    // Lambda locals use the method's local pool. Return terminates the delegate method, even when
    // that method reads its captures from the iterator.
    static func AppendLambdaBlockStatement(emit: ColumnarMoveNextEmit, scope: ColumnarIteratorBodyScope, statement: int, plan: ColumnarCodePlan, returnType: Type, out fallsThrough: bool): bool {
        fallsThrough = true
        context := emit.Context
        nodes := context.Nodes
        source := context.Source
        kind := nodes.Kind(statement)
        if kind == ColumnarStatementNodeKind.BlockStatement {
            blockMark := scope.EnterBindingScope()
            inner := 0
            while fallsThrough && inner < nodes.ChildCount(statement) {
                if !AppendLambdaBlockStatement(emit, scope, nodes.Child(statement, inner), plan, returnType, out fallsThrough) {
                    scope.ExitBindingScope(blockMark)
                    return false
                }
                inner = inner + 1
            }
            scope.ExitBindingScope(blockMark)
            return true
        }
        if kind == ColumnarStatementNodeKind.ReturnStatement {
            returnsValue := !ColumnarCodePlanExecutor.IsVoidType(returnType)
            if returnsValue && (nodes.ChildCount(statement) != 1 || !scope.TryAppendTargetTypedValue(nodes, source, nodes.Child(statement, 0), plan, returnType)) {
                context.Decline("emit.iterator.lambda-unsupported", "the returned value of a lambda in an iterator body could not be lowered as '" + returnType.Name + "'")
                return false
            }
            if !returnsValue && nodes.ChildCount(statement) != 0 {
                context.Decline("emit.iterator.lambda-unsupported", "a void-returning lambda cannot return a value")
                return false
            }
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
            fallsThrough = false
            return true
        }
        if kind == ColumnarStatementNodeKind.IfStatement {
            return AppendLambdaIf(emit, scope, statement, plan, returnType, out fallsThrough)
        }
        if kind == ColumnarStatementNodeKind.PrintStatement {
            printedType := typeof(int)
            if nodes.ChildCount(statement) != 1 || !scope.TryAppendValue(nodes, source, nodes.Child(statement, 0), plan, out printedType) || !ColumnarMethodBodyPlanner.TryAppendPrintCall(printedType, plan, context.StructuralTypeReferences) {
                context.Decline("emit.print.type", "print expression could not be lowered to a printable value")
                return false
            }
            return true
        }
        if kind == ColumnarStatementNodeKind.VariableDeclarationStatement || kind == ColumnarStatementNodeKind.TypedLocalDeclaration {
            if !ColumnarMethodBodyPlanner.TryAppendLocalDeclaration(nodes, source, statement, scope.Bindings, plan) {
                context.Decline("emit.iterator.lambda-unsupported", "a local declaration inside a block-bodied lambda in an iterator body could not be lowered")
                return false
            }
            declaredName := kind == ColumnarStatementNodeKind.VariableDeclarationStatement ? nodes.Text(source, statement) : nodes.Text(source, nodes.Child(statement, 0))
            scope.HideEnclosingMember(declaredName)
            return true
        }
        if kind != ColumnarStatementNodeKind.ExpressionStatement || nodes.ChildCount(statement) != 1 {
            context.Decline("emit.iterator.lambda-unsupported", "a statement (node kind " + kind.ToString() + ") inside a block-bodied lambda in an iterator body is not yet lowered")
            return false
        }

        inner := nodes.Child(statement, 0)
        if nodes.Kind(inner) == ColumnarExpressionNodeKind.AssignmentExpression {
            return AppendLambdaBlockAssignment(emit, scope, inner, plan)
        }

        discardedType := typeof(int)
        appendedExpression := scope.TryAppendValue(nodes, source, inner, plan, out discardedType)
        if !appendedExpression {
            expressionText := nodes.Kind(inner).ToString()
            expressionStart := nodes.SpanStart(inner)
            expressionLength := nodes.SpanLength(inner)
            if expressionStart >= 0 && expressionLength >= 0 && expressionStart + expressionLength <= source.Length {
                expressionText = source.Substring(expressionStart, expressionLength)
            }
            context.Decline("emit.iterator.lambda-unsupported", "the expression statement '" + expressionText + "' inside a block-bodied lambda in an iterator body could not be lowered")
            return false
        }
        if !ColumnarCodePlanExecutor.IsVoidType(discardedType) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
        }
        return true
    }

    static func AppendLambdaIf(emit: ColumnarMoveNextEmit, scope: ColumnarIteratorBodyScope, statement: int, plan: ColumnarCodePlan, returnType: Type, out fallsThrough: bool): bool {
        fallsThrough = true
        context := emit.Context
        nodes := context.Nodes
        if !scope.TryAppendTargetTypedValue(nodes, context.Source, nodes.Child(statement, 0), plan, typeof(bool)) {
            context.Decline("emit.iterator.lambda-unsupported", "an if condition in a lambda could not be lowered")
            return false
        }
        elseLabel := plan.DefineLabel()
        plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), elseLabel)
        thenFalls := true
        if !AppendLambdaBlockStatement(emit, scope, nodes.Child(statement, 1), plan, returnType, out thenFalls) {
            return false
        }
        if nodes.ChildCount(statement) == 2 {
            plan.AppendMarkLabel(elseLabel)
            return true
        }
        joinLabel := -1
        if thenFalls {
            joinLabel = plan.DefineLabel()
            plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), joinLabel)
        }
        plan.AppendMarkLabel(elseLabel)
        elseFalls := true
        if !AppendLambdaBlockStatement(emit, scope, nodes.Child(statement, 2), plan, returnType, out elseFalls) {
            return false
        }
        if thenFalls {
            plan.AppendMarkLabel(joinLabel)
        }
        fallsThrough = thenFalls || elseFalls
        return true
    }

    // Captured writes use the selected machine or display receiver. Allocate argument zero only
    // when it is used, sharing the identifier planner's exact argument identity and deduplication.
    static func AppendLambdaBlockAssignment(emit: ColumnarMoveNextEmit, scope: ColumnarIteratorBodyScope, assignment: int, plan: ColumnarCodePlan): bool {
        context := emit.Context
        nodes := context.Nodes
        source := context.Source
        if nodes.ChildCount(assignment) != 2 || nodes.Text(source, assignment) != "=" {
            context.Decline("emit.iterator.lambda-unsupported", "a compound assignment inside a block-bodied lambda in an iterator body is not yet lowered")
            return false
        }
        target := nodes.Child(assignment, 0)
        value := nodes.Child(assignment, 1)
        if nodes.Kind(target) == ColumnarExpressionNodeKind.IdentifierExpression {
            name := nodes.Text(source, target)
            // Written `this.member`, the target is the member whatever binding hides its bare name.
            explicitMember := ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(nodes, source, target) && scope.Bindings.ThisIsCapturedReceiver
            capturedMembers := explicitMember ? scope.Bindings.ReceiverMembers : scope.Bindings.CapturedInstanceFields
            if !explicitMember && scope.Bindings.BoxedCaptures.ContainsKey(name) {
                boxed := scope.Bindings.BoxedCaptures[name]
                boxField := boxed.Item1
                valueType := boxed.Item2
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), ColumnarBoundIdentifierPlanner.GetOrAddArgument(plan, 0, scope.StateMachineType, false))
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(boxField))
                if !scope.TryAppendTargetTypedValue(nodes, source, value, plan, valueType) {
                    context.Decline("emit.iterator.lambda-unsupported", "the value assigned to '" + name + "' inside a lambda in an iterator body could not be lowered")
                    return false
                }
                valueField := StrongBoxValueField(boxField.FieldType)
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddFieldWithSignature(valueField, boxField.FieldType, valueType, false))
                return true
            }
            if capturedMembers.ContainsKey(name) {
                captured := capturedMembers[name]
                receiverField := captured.Item1
                memberField := captured.Item2
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), ColumnarBoundIdentifierPlanner.GetOrAddArgument(plan, 0, scope.StateMachineType, false))
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(receiverField))
                if !scope.TryAppendTargetTypedValue(nodes, source, value, plan, memberField.FieldType) {
                    context.Decline("emit.iterator.lambda-unsupported", "the value assigned to '" + name + "' inside a lambda in an iterator body could not be lowered")
                    return false
                }
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddField(memberField))
                return true
            }
            if explicitMember || !scope.HasField(name) {
                context.Decline("emit.iterator.lambda-unsupported", "'" + name + "' is not a binding a lambda inside an iterator body can assign to")
                return false
            }
            field := scope.FieldHandle(name)
            receiverArgument := ColumnarBoundIdentifierPlanner.GetOrAddArgument(plan, 0, scope.StateMachineType, false)
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), receiverArgument)
            if !scope.TryAppendTargetTypedValue(nodes, source, value, plan, field.FieldType) {
                context.Decline("emit.iterator.lambda-unsupported", "the value assigned to '" + name + "' inside a lambda in an iterator body could not be lowered")
                return false
            }
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddField(field))
            return true
        }

        declineReason := ""
        if !ColumnarStoreTargetPlanner.ClaimsTarget(nodes, target) || !ColumnarStoreTargetPlanner.TryAppendStore(nodes, source, target, value, scope.Bindings, plan, out declineReason) {
            context.Decline("emit.iterator.lambda-unsupported", "an assignment inside a block-bodied lambda in an iterator body could not be lowered")
            return false
        }
        return true
    }

    // A delegate's `Invoke`, which is the signature a lambda converted to it must have.
    static func DelegateInvokeOrNull(delegateType: Type): ColumnarDelegateInvokeSignature? {
        if delegateType == null {
            return null
        }
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(delegateType) && delegateType.IsGenericType {
            definition := delegateType.GetGenericTypeDefinition()
            if Object.ReferenceEquals(delegateType, definition) {
                return null
            }
            definitionInvoke := definition.GetMethod("Invoke")
            if definitionInvoke == null {
                return null
            }
            definitionParameters := definition.GetGenericArguments()
            constructedParameters := delegateType.GetGenericArguments()
            if definitionParameters.Length != constructedParameters.Length {
                return null
            }
            definitionInvokeParameters := definitionInvoke.GetParameters()
            parameterTypes := new Type[](definitionInvokeParameters.Length)
            parameterIndex := 0
            while parameterIndex < parameterTypes.Length {
                let parameterType: Type? = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(definitionParameters, constructedParameters, definitionInvokeParameters[parameterIndex].ParameterType, out parameterType) || parameterType == null {
                    return null
                }
                parameterTypes[parameterIndex] = parameterType
                parameterIndex += 1
            }
            let returnType: Type? = null
            if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(definitionParameters, constructedParameters, definitionInvoke.ReturnType, out returnType) || returnType == null {
                return null
            }
            return new ColumnarDelegateInvokeSignature(parameterTypes, returnType)
        }
        if !typeof(Delegate).IsAssignableFrom(delegateType) {
            return null
        }
        invoke := delegateType.GetMethod("Invoke")
        if invoke == null {
            return null
        }
        reflectedParameters := invoke.GetParameters()
        parameterTypes := new Type[](reflectedParameters.Length)
        parameterIndex := 0
        while parameterIndex < parameterTypes.Length {
            parameterTypes[parameterIndex] = reflectedParameters[parameterIndex].ParameterType
            parameterIndex += 1
        }
        return new ColumnarDelegateInvokeSignature(parameterTypes, invoke.ReturnType)
    }

    // The `(object, native int)` constructor every delegate declares, which is the second half of a
    // delegate creation.
    static func DelegateConstructorOrNull(delegateType: Type): ConstructorInfo? {
        if delegateType == null {
            return null
        }
        parameters := new Type[](2)
        parameters[0] = typeof(object)
        parameters[1] = typeof(IntPtr)
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(delegateType) && delegateType.IsGenericType {
            definition := delegateType.GetGenericTypeDefinition()
            if Object.ReferenceEquals(delegateType, definition) {
                return null
            }
            openConstructor := definition.GetConstructor(parameters)
            if openConstructor == null {
                return null
            }
            return TypeBuilder.GetConstructor(delegateType, openConstructor)
        }
        if !typeof(Delegate).IsAssignableFrom(delegateType) {
            return null
        }
        return delegateType.GetConstructor(parameters)
    }

    // A condition: an ordinary value the branch rows consume as a Boolean.
    static func AppendCondition(emit: ColumnarMoveNextEmit, node: int): bool {
        conditionType := typeof(int)
        if !AppendValue(emit, node, out conditionType) {
            return false
        }
        if conditionType != typeof(bool) {
            emit.Context.Decline("emit.iterator.unsupported-shape", "an iterator body condition must be a Boolean value, not '" + conditionType.Name + "'")
            return false
        }
        return true
    }

    // `assert` is part of the native test language and is also a normal statement in async bodies.
    // It follows the same behavior as the ordinary emitter: a false condition throws an
    // InvalidOperationException with the optional message (or "Assertion failed").
    static func EmitAssertStatement(emit: ColumnarMoveNextEmit, node: int): bool {
        childCount := emit.Context.Nodes.ChildCount(node)
        if childCount != 1 && childCount != 2 {
            emit.Context.Decline("emit.async.assert-shape", "an assert statement must have a condition and an optional message")
            return false
        }
        if !AppendCondition(emit, emit.Context.Nodes.Child(node, 0)) {
            return false
        }
        passed := emit.Plan.DefineLabel()
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), passed)
        if childCount == 2 {
            messageType := typeof(int)
            if !AppendValue(emit, emit.Context.Nodes.Child(node, 1), out messageType) {
                return false
            }
            if messageType != typeof(string) {
                if messageType.IsValueType {
                    messageTypeIndex := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(messageType), emit.Context.StructuralTypeReferences)
                    emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Box(), messageTypeIndex)
                }
                toString := typeof(object).GetMethod("ToString", System.Type.EmptyTypes)
                if toString == null {
                    emit.Context.Decline("emit.async.assert-message", "the assertion message could not be converted to text")
                    return false
                }
                emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), emit.Plan.AddMethod(toString))
            }
        } else {
            emit.Plan.AppendStringInstruction(ColumnarCodePlanContract.Ldstr(), emit.Plan.AddString("Assertion failed"))
        }
        assertionConstructor := typeof(System.InvalidOperationException).GetConstructor([typeof(string)])
        if assertionConstructor == null {
            emit.Context.Decline("emit.async.assert-constructor", "InvalidOperationException(string) is unavailable for an assertion")
            return false
        }
        emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructor(assertionConstructor))
        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Throw())
        emit.Plan.AppendMarkLabel(passed)
        return true
    }

    // Emits one statement and reports whether control can FALL THROUGH past it. The rules mirror
    // WalkStatement exactly: blocks drop dead statements after a non-falling child, an if only emits
    // its join jump/label when the then-branch falls, and a while only emits its back edge when the
    // body falls — so the plan never contains an unreachable row or an unmarked label.
    static func EmitStatement(emit: ColumnarMoveNextEmit, node: int): bool {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        if emit.Context.Declined {
            return false
        }
        kind := nodes.Kind(node)
        // A block, a `using` statement and a counted `for` are LEXICAL SCOPES: a binding one of them
        // declares hides a member of its spelling only until the scope closes.
        scope := emit.Context.RequiredScope()
        if kind == ColumnarStatementNodeKind.BlockStatement {
            blockMark := scope.EnterBindingScope()
            blockFalls := EmitBlockChildrenFrom(emit, node, 0)
            scope.ExitBindingScope(blockMark)
            return blockFalls
        }
        if kind == ColumnarStatementNodeKind.LocalFunctionDeclaration {
            for captureName in emit.Context.AsyncLocalFunctionCaptureNames {
                if !emit.Context.IsFieldDefined(captureName) {
                    continue
                }
                captureType := emit.Context.FieldForName(captureName).FieldType
                boxField: FieldInfo? = null
                if !emit.Context.TryEnsureAsyncCaptureBox(captureName, captureType, out boxField) || boxField == null {
                    emit.Context.Decline("emit.iterator.async-capture-box", "captured binding '" + captureName + "' could not be moved into shared storage")
                    return false
                }
                if !AppendEnsureAsyncCaptureBox(emit, captureName) {
                    return false
                }
            }
            return true
        }
        if kind == ColumnarStatementNodeKind.UsingStatement || kind == ColumnarStatementNodeKind.AwaitUsingStatement {
            usingMark := scope.EnterBindingScope()
            usingFalls := EmitUsingStatement(emit, node)
            scope.ExitBindingScope(usingMark)
            return usingFalls
        }
        if kind == ColumnarStatementNodeKind.TypedLocalDeclaration {
            // typed local declaration: value span = type, child 0 = name, child 1 = init. The field's
            // type came from the WRITTEN canonical, so it is already defined; a declaration without an
            // initializer leaves the field at its default — nothing to store.
            typedName := nodes.Text(source, nodes.Child(node, 0))
            if nodes.ChildCount(node) >= 2 {
                fieldType := emit.Context.FieldForName(typedName).FieldType
                if emit.Context.IsLoopCaptured(typedName) {
                    if !AppendFreshLoopCaptureBox(emit, typedName, nodes.Child(node, 1), fieldType, true) {
                        return false
                    }
                } else if !AppendBoundFieldStore(emit, nodes.Child(node, 1), typedName, fieldType) {
                    if !emit.Context.Declined {
                        emit.Context.Decline("emit.iterator.local-initializer", "the initializer for local '" + typedName + "' could not be lowered")
                    }
                    return false
                }
            } else if emit.Context.IsLoopCaptured(typedName) && !AppendFreshLoopCaptureBox(emit, typedName, 0, emit.Context.FieldForName(typedName).FieldType, false) {
                return false
            }
            // In scope from the NEXT statement: its own initializer still read the member.
            scope.HideEnclosingMember(typedName)
            return true
        }
        if kind == ColumnarStatementNodeKind.TupleDeconstructionStatement {
            return EmitTupleDeconstruction(emit, scope, node)
        }
        if kind == ColumnarStatementNodeKind.VariableDeclarationStatement {
            // `:=` local declaration: value span = name, child 0 = init. The initializer's type IS the
            // local's type, so it is discovered first (by planning the value into a plan nobody runs),
            // the field is defined from it, and only then do the real rows go down in evaluation order.
            name := nodes.Text(source, node)
            initializerType := typeof(int)
            if !TryDiscoverBoundValueType(emit, nodes.Child(node, 0), out initializerType) {
                emit.Context.Decline("emit.iterator.unsupported-shape", "the initializer of local '" + name + "' could not be lowered in an iterator body")
                return false
            }
            if emit.Context.IsStackLocal(name) {
                actualType := typeof(int)
                if !AppendValue(emit, nodes.Child(node, 0), out actualType) {
                    detail := emit.Context.DeclineMessage
                    message := "the initializer of stack local '" + name + "' could not be lowered in an iterator body"
                    if detail.Length > 0 {
                        message = message + ": " + detail
                    }
                    emit.Context.Decline("emit.iterator.unsupported-shape", message)
                    return false
                }
                if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualType, initializerType) {
                    emit.Context.Decline("emit.iterator.unsupported-shape", "the initializer of stack local '" + name + "' changed type from '" + initializerType.ToString() + "' to '" + actualType.ToString() + "' while it was being lowered")
                    return false
                }
                // `initializerType` was discovered through semantic metadata; the emitted value can
                // carry its execution-context Type handle for the same CLR identity. Use the actual
                // emitted handle for the local and its subsequent member lookups so a value returned
                // by a closed awaiter stays in one reflection context throughout the state machine.
                localIndex := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(actualType), emit.Context.StructuralTypeReferences))
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), localIndex)
                scope.PublishPlanLocal(name, localIndex, actualType)
                return true
            }
            hoisted: FieldInfo? = null
            if !emit.Context.TryEnsureHoistedField(name, initializerType, out hoisted) {
                emit.Context.Decline("emit.iterator.unsupported-shape", "local '" + name + "' cannot be hoisted as '" + initializerType.Name + "' in an iterator body")
                return false
            }
            if emit.Context.IsLoopCaptured(name) {
                if !AppendFreshLoopCaptureBox(emit, name, nodes.Child(node, 0), initializerType, true) {
                    return false
                }
            } else if !AppendBoundFieldStore(emit, nodes.Child(node, 0), name, initializerType) {
                return false
            }
            scope.HideEnclosingMember(name)
            return true
        }
        if kind == ColumnarStatementNodeKind.ExpressionStatement {
            // expression statement: a unit await (async bodies), a bare postfix step (value dropped),
            // an assignment to a hoisted binding, or an ordinary value whose result is discarded.
            inner := nodes.Child(node, 0)
            if nodes.Kind(inner) == ColumnarExpressionNodeKind.AwaitExpression {
                EmitUnitAwait(emit, inner)
                return !emit.Context.Declined
            }
            if nodes.Kind(inner) == ColumnarExpressionNodeKind.PostfixUnary {
                if nodes.ChildCount(inner) == 1 && ColumnarStoreTargetPlanner.ClaimsTarget(nodes, nodes.Child(inner, 0)) {
                    stepOperator := nodes.Text(emit.Context.Source, inner) == "--" ? "-" : "+"
                    stepDecline := ""
                    if !ColumnarStoreTargetPlanner.TryAppendCompoundStore(nodes, emit.Context.Source, nodes.Child(inner, 0), stepOperator, 0 - 1, emit.Context.RequiredScope().Bindings, emit.Plan, out stepDecline) {
                        emit.Context.Decline("emit.iterator.unsupported-shape", stepDecline)
                        return false
                    }
                    return true
                }
                EmitPostfixStep(emit, inner, false)
                return !emit.Context.Declined
            }
            if nodes.Kind(inner) == ColumnarExpressionNodeKind.AssignmentExpression {
                return EmitAssignment(emit, inner)
            }
            statementType := typeof(int)
            if !AppendValue(emit, inner, out statementType) {
                return false
            }
            if !ColumnarCodePlanExecutor.IsVoidType(statementType) {
                emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
            }
            return true
        }
        if kind == ColumnarStatementNodeKind.WhileStatement {
            // while [condition, body]: the back edge only exists when the body can complete. A
            // `continue` targets the condition, which is where the loop's next iteration begins.
            condLabel := emit.Plan.DefineLabel()
            afterLabel := emit.Plan.DefineLabel()
            emit.Plan.AppendMarkLabel(condLabel)
            if !AppendCondition(emit, nodes.Child(node, 0)) {
                return false
            }
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), afterLabel)
            emit.PushLoop(condLabel, afterLabel, true)
            bodyFalls := EmitStatement(emit, nodes.Child(node, 1))
            emit.PopLoop()
            if bodyFalls {
                emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), condLabel)
            }
            emit.Plan.AppendMarkLabel(afterLabel)
            return !emit.Context.Declined
        }
        if kind == ColumnarStatementNodeKind.IfStatement {
            // if [condition, then, else?]: the join label is defined and jumped to only when the
            // then-branch falls through (otherwise the jump row would be unreachable).
            elseLabel := emit.Plan.DefineLabel()
            if !AppendCondition(emit, nodes.Child(node, 0)) {
                return false
            }
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), elseLabel)
            thenFalls := EmitStatement(emit, nodes.Child(node, 1))
            if emit.Context.Declined {
                return false
            }
            afterLabel := -1
            if thenFalls {
                afterLabel = emit.Plan.DefineLabel()
                emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), afterLabel)
            }
            emit.Plan.AppendMarkLabel(elseLabel)
            elseFalls := true
            if nodes.ChildCount(node) == 3 {
                elseFalls = EmitStatement(emit, nodes.Child(node, 2))
                if emit.Context.Declined {
                    return false
                }
            }
            if afterLabel >= 0 {
                emit.Plan.AppendMarkLabel(afterLabel)
            }
            return thenFalls || elseFalls
        }
        if kind == ColumnarExpressionNodeKind.YieldExpression {
            if nodes.ChildCount(node) == 1 {
                EmitYieldReturn(emit, nodes.Child(node, 0))
                return !emit.Context.Declined
            }
            AppendBodyExit(emit, emit.EndLabel)
            return false
        }
        if kind == ColumnarStatementNodeKind.TryStatement {
            return EmitTryStatement(emit, node)
        }
        if kind == ColumnarStatementNodeKind.LockStatement {
            return EmitLockStatement(emit, node)
        }
        if kind == ColumnarStatementNodeKind.ForStatement {
            // For [init, cond, incr, body]: `init` runs once (its local is a hoisted field), then the
            // while discipline with a trailing increment — the back edge (and the increment before it)
            // only exists when the body can complete.
            forMark := scope.EnterBindingScope()
            EmitStatement(emit, nodes.Child(node, 0))
            if emit.Context.Declined {
                return false
            }
            condLabel := emit.Plan.DefineLabel()
            stepLabel := emit.Plan.DefineLabel()
            afterLabel := emit.Plan.DefineLabel()
            emit.Plan.AppendMarkLabel(condLabel)
            if !AppendCondition(emit, nodes.Child(node, 1)) {
                return false
            }
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), afterLabel)
            // A `continue` targets the STEP, not the condition: `for i := 0; i < n; i++` must still
            // step `i` on the continue path or the loop never ends.
            emit.PushLoop(stepLabel, afterLabel, true)
            bodyFalls := EmitStatement(emit, nodes.Child(node, 3))
            continued := emit.PopLoop()
            if emit.Context.Declined {
                return false
            }
            if bodyFalls || continued {
                emit.Plan.AppendMarkLabel(stepLabel)
                EmitStatement(emit, nodes.Child(node, 2))
                if emit.Context.Declined {
                    return false
                }
                emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), condLabel)
            }
            if emit.Context.Declined {
                return false
            }
            emit.Plan.AppendMarkLabel(afterLabel)
            scope.ExitBindingScope(forMark)
            return true
        }
        if kind == ColumnarStatementNodeKind.ForeachStatement {
            // for..in [source, body]: a hoisted ARRAY field takes the index loop; every other source
            // takes the hoisted-enumerator loop — mirroring the walk.
            return EmitForIn(emit, nodes.Child(node, 0), nodes.Child(node, 1), nodes.Text(source, node))
        }
        if kind == ColumnarStatementNodeKind.AwaitForeachStatement {
            // await foreach [source, body]: the asynchronous loop, which is also a region.
            return EmitAwaitForIn(emit, nodes.Child(node, 0), nodes.Child(node, 1), nodes.Text(source, node))
        }
        if kind == ColumnarStatementNodeKind.TypedForeachStatement {
            // The ANNOTATED spelling: name in child 0, collection in child 1, body in child 2. The
            // loop variable's field was defined from the annotation, so the element is converted to
            // it — the same conversion the ordinary form performs, once per iteration.
            return EmitForIn(emit, nodes.Child(node, 1), nodes.Child(node, 2), nodes.Text(source, nodes.Child(node, 0)))
        }
        if kind == ColumnarStatementNodeKind.OffStatement {
            return EmitOffStatement(emit, node)
        }
        if kind == ColumnarStatementNodeKind.ThrowStatement {
            // throw <expression>: the ordinary value owner builds the exception, then `throw`. A bare
            // `throw` (zero children) is the RETHROW — the exception the enclosing catch handler is
            // running for, re-raised with its stack trace intact. Either shape ends its path.
            if nodes.ChildCount(node) == 0 {
                if emit.CatchHandlerDepth == 0 && emit.HoistedCatchPendingField.Length == 0 {
                    emit.Context.Decline("emit.iterator.rethrow-placement", "a bare 'throw' is only valid inside a catch handler")
                    return false
                }
                if emit.CatchHandlerDepth > 0 {
                    emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Rethrow())
                } else {
                    LoadThis(emit)
                    emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), FieldPool(emit, emit.HoistedCatchPendingField))
                    emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), emit.Plan.AddMethod(ExceptionDispatchInfoThrowMethod()))
                }
                return false
            }

            thrownType := typeof(int)
            if !AppendValue(emit, nodes.Child(node, 0), out thrownType) {
                return false
            }
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Throw())
            return false
        }
        if kind == ColumnarStatementNodeKind.AssertStatement {
            return EmitAssertStatement(emit, node)
        }
        if kind == ColumnarStatementNodeKind.PrintStatement {
            if nodes.ChildCount(node) != 1 {
                emit.Context.Decline("emit.print.shape", "print statement has an unsupported shape")
                return false
            }
            valueType := typeof(int)
            if !AppendValue(emit, nodes.Child(node, 0), out valueType) {
                return false
            }
            if !ColumnarMethodBodyPlanner.TryAppendPrintCall(valueType, emit.Plan, emit.Context.StructuralTypeReferences) {
                emit.Context.Decline("emit.print.type", "print expression type is not printable")
                return false
            }
            return true
        }
        if kind == ColumnarStatementNodeKind.ReturnStatement {
            if !emit.Context.Shape.IsAsyncTaskMethod {
                if nodes.ChildCount(node) == 0 {
                    AppendBodyExit(emit, emit.EndLabel)
                } else {
                    emit.Context.Decline("emit.iterator.unsupported-shape", "an iterator cannot return a value; use `yield` to produce an element")
                }
                return false
            }
            resultType := emit.Context.AsyncResultType
            if resultType == null {
                emit.Context.Decline("emit.async.return-shape", "the async function's result type is unavailable")
                return false
            }
            hasResult := !ColumnarCodePlanExecutor.IsVoidType(resultType)
            if hasResult {
                if nodes.ChildCount(node) != 1 {
                    emit.Context.Decline("emit.async.return-shape", "an async function returning '" + resultType.Name + "' must return a value")
                    return false
                }
                if !AppendBoundFieldStore(emit, nodes.Child(node, 0), "<>__result", resultType) {
                    return false
                }
            } else if nodes.ChildCount(node) != 0 {
                emit.Context.Decline("emit.async.return-shape", "an async function returning Task or ValueTask cannot return a value")
                return false
            }
            AppendBodyExit(emit, emit.EndLabel)
            return false
        }
        if kind == ColumnarStatementNodeKind.BreakStatement || kind == ColumnarStatementNodeKind.ContinueStatement {
            return EmitLoopBranch(emit, kind == ColumnarStatementNodeKind.BreakStatement)
        }
        emit.Context.Decline("emit.iterator.unsupported-shape", "an iterator body statement (node kind " + kind.ToString() + ") is not yet lowered")
        return false
    }

    // A `for..in` variable is in scope for the loop body alone.
    static func EmitLoopVariableBody(emit: ColumnarMoveNextEmit, bodyNode: int, varName: string): bool {
        return EmitLoopVariableBody(emit, bodyNode, varName, -1, null)
    }

    static func EmitLoopVariableBody(emit: ColumnarMoveNextEmit, bodyNode: int, varName: string, planLocalIndex: int, planLocalType: Type?): bool {
        scope := emit.Context.RequiredScope()
        mark := scope.EnterBindingScope()
        if planLocalIndex >= 0 {
            if planLocalType == null {
                throw new InvalidOperationException("A stack-local loop binding must have its exact element type.")
            }
            scope.PublishPlanLocal(varName, planLocalIndex, planLocalType)
        } else {
            scope.HideEnclosingMember(varName)
        }
        falls := EmitStatement(emit, bodyNode)
        scope.ExitBindingScope(mark)
        return falls
    }

    // `break` / `continue` INSIDE A GENERATOR BODY. Neither was lowered at all: `func*` plus a loop
    // that broke or continued declined the whole program with "an iterator body statement (node kind
    // 21/22) is not yet lowered", which took a great many ordinary sequence functions with it — a
    // directory walk that skips an unreadable directory is the shape that found it.
    //
    // The branch itself is the ordinary one: to the innermost frame's exit label for `break`, to its
    // step label for `continue` (so a counted loop's increment runs on the continue path), and
    // `leave` rather than `br` when it crosses a protected region the loop opened outside of. Two
    // placements refuse instead: out of a `finally` (illegal IL whatever the target, and NL319
    // already reports it), and across a HOISTED handler, whose body stands past the region end and
    // would be skipped by a branch that does not know to stop there.
    static func EmitLoopBranch(emit: ColumnarMoveNextEmit, isBreak: bool): bool {
        word := isBreak ? "break" : "continue"
        if emit.LoopDepth == 0 {
            emit.Context.Decline("emit.iterator.loop-branch-placement", "`" + word + "` is only valid inside a loop")
            return false
        }

        frame := emit.LoopDepth - 1
        if !emit.LoopLowerable[frame] {
            emit.Context.Decline("emit.iterator.loop-branch-placement", "a `" + word + "` out of an `await foreach` is not yet lowered in an iterator body")
            return false
        }
        if emit.FinallyHandlerDepth > emit.LoopFinallyDepths[frame] {
            emit.Context.Decline("emit.iterator.loop-branch-placement", "a `" + word + "` cannot leave a `finally` handler")
            return false
        }
        if emit.HoistedDepth > emit.LoopHoistedDepths[frame] {
            emit.Context.Decline("emit.iterator.loop-branch-placement", "a `" + word + "` out of an `await`-bearing `finally` is not yet lowered in an iterator body")
            return false
        }

        target := emit.LoopBreakLabels[frame]
        if !isBreak {
            target = emit.LoopContinueLabels[frame]
            emit.LoopContinueUsed[frame] = true
        }

        crossesRegion := emit.RegionDepth > emit.LoopRegionDepths[frame]
        emit.Plan.AppendLabelInstruction((short)(crossesRegion ? ColumnarCodePlanContract.Leave() : ColumnarCodePlanContract.Br()), target)
        return false
    }

    // The block's statement loop, entered at an ordinal — the emission mirror of
    // `WalkBlockChildrenFrom`, and it has to be the mirror: a using DECLARATION guards the REST of the
    // block in both passes, so both passes must hand the remainder to the same region.
    static func EmitBlockChildrenFrom(emit: ColumnarMoveNextEmit, node: int, from: int): bool {
        nodes := emit.Context.Nodes
        n := from
        while n < nodes.ChildCount(node) {
            child := nodes.Child(node, n)
            if (nodes.Kind(child) == ColumnarStatementNodeKind.UsingStatement || nodes.Kind(child) == ColumnarStatementNodeKind.AwaitUsingStatement) && nodes.ChildCount(child) == 1 {
                return EmitUsingDeclarationRegion(emit, node, n)
            }

            if !EmitStatement(emit, child) {
                return false
            }

            n = n + 1
        }

        return true
    }

    // A `using` STATEMENT INSIDE A GENERATOR BODY, lowered to the region the statement means.
    //
    // THE RESOURCE IS ACQUIRED BEFORE THE REGION ENTRY LABEL, which is the whole trick: a resume
    // branches to that label, so it re-enters the `try` without re-running the acquisition, and the
    // resource the suspended machine was holding is still in its field. The handler is guarded by
    // `state < 0` exactly as a written `finally` is — a `yield return` leaves the region without
    // leaving the statement, and releasing there would dispose a resource the consumer is about to
    // come back to.
    static func EmitUsingStatement(emit: ColumnarMoveNextEmit, node: int): bool {
        nodes := emit.Context.Nodes
        if nodes.ChildCount(node) != 2 {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a `using` declaration with no block is not lowered in this position; write `using r := … { … }` with a block")
            return false
        }

        resourceName := ""
        if !EmitUsingResource(emit, node, out resourceName) {
            return false
        }

        return EmitUsingRegion(emit, node, resourceName, nodes.Child(node, 1), 0 - 1, 0)
    }

    static func EmitUsingDeclarationRegion(emit: ColumnarMoveNextEmit, blockNode: int, ordinal: int): bool {
        usingNode := emit.Context.Nodes.Child(blockNode, ordinal)
        resourceName := ""
        if !EmitUsingResource(emit, usingNode, out resourceName) {
            return false
        }

        return EmitUsingRegion(emit, usingNode, resourceName, 0 - 1, blockNode, ordinal + 1)
    }

    // The resource into its field, before any region opens.
    static func EmitUsingResource(emit: ColumnarMoveNextEmit, node: int, out resourceName: string): bool {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        resourceName = ""
        resourceNode := nodes.Child(node, 0)
        resourceKind := nodes.Kind(resourceNode)
        if resourceKind == ColumnarStatementNodeKind.VariableDeclarationStatement || resourceKind == ColumnarStatementNodeKind.TypedLocalDeclaration {
            if !EmitStatement(emit, resourceNode) {
                return false
            }

            if resourceKind == ColumnarStatementNodeKind.VariableDeclarationStatement {
                resourceName = nodes.Text(source, resourceNode)
            } else {
                resourceName = nodes.Text(source, nodes.Child(resourceNode, 0))
            }

            return true
        }

        name := ColumnarIteratorPlanner.UsingResourceFieldName(emit.NextUsingResource)
        emit.NextUsingResource = emit.NextUsingResource + 1
        resourceType := typeof(int)
        if !TryDiscoverBoundValueType(emit, resourceNode, out resourceType) {
            emit.Context.Decline("emit.iterator.unsupported-shape", "the resource of a `using` statement could not be lowered in an iterator body")
            return false
        }

        hoisted: FieldInfo? = null
        if !emit.Context.TryEnsureHoistedField(name, resourceType, out hoisted) {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a `using` resource cannot be hoisted as '" + resourceType.Name + "' in an iterator body")
            return false
        }

        if !AppendBoundFieldStore(emit, resourceNode, name, resourceType) {
            return false
        }

        resourceName = name
        return true
    }

    // ONE region shape for both forms: `bodyNode >= 0` is the block form's body, and otherwise the
    // guarded statements are the remaining children of `blockNode` from `restFrom` — the using
    // DECLARATION, whose region is the rest of its block.
    static func EmitUsingRegion(emit: ColumnarMoveNextEmit, node: int, resourceName: string, bodyNode: int, blockNode: int, restFrom: int): bool {
        if emit.Context.Nodes.Kind(node) == ColumnarStatementNodeKind.AwaitUsingStatement {
            return EmitAwaitedUsingRegion(emit, resourceName, bodyNode, blockNode, restFrom)
        }

        field := emit.Context.FieldForName(resourceName)
        // AN EMITTED RESOURCE TYPE ANSWERS FROM ITS DEFINITION, NOT FROM REFLECTION — its builder has
        // not been baked while this body is planned, so `Type.GetInterfaces()` on it can answer empty
        // and a disposable source struct would look non-disposable. This is the same definition the
        // plain-body `using` consults (`ColumnarIlEmitter.PlanUsingDisposal`), reached through the
        // body scope's own live view.
        resourceDefinition: ColumnarStructDef? = null
        ColumnarSourceDefinitionResolver.TryResolveStruct(field.FieldType, emit.Context.RequiredScope().Facts.StructDefinitions, out resourceDefinition)
        disposal := ColumnarUsingResourcePlanner.Plan(field.FieldType, false, resourceDefinition)
        if disposal == null {
            emit.Context.Decline("emit.iterator.unsupported-shape", "the resource of a `using` statement has no release shape in an iterator body")
            return false
        }

        region := emit.NextTryRegion
        emit.NextTryRegion = emit.NextTryRegion + 1
        emit.Plan.AppendMarkLabel(emit.RegionEntryLabels[region])
        regionEnd := emit.Plan.DefineLabel()
        emit.Plan.AppendBeginExceptionBlock(regionEnd)
        emit.RegionDepth = emit.RegionDepth + 1
        AppendStateDispatch(emit, TotalResumeCount(emit.Context), region)

        bodyFalls := false
        if bodyNode >= 0 {
            bodyFalls = EmitStatement(emit, bodyNode)
        } else {
            bodyFalls = EmitBlockChildrenFrom(emit, blockNode, restFrom)
        }

        if emit.Context.Declined {
            return false
        }

        if bodyFalls {
            AppendBodyExit(emit, regionEnd)
        }

        emit.Plan.AppendBeginFinallyBlock()
        skipLabel := emit.Plan.DefineLabel()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.StateFieldPool)
        EmitInt(emit, 0)
        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Clt())
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipLabel)
        AppendUsingRelease(emit, disposal, resourceName)
        emit.Plan.AppendMarkLabel(skipLabel)
        emit.Plan.AppendEndExceptionBlock()
        emit.RegionDepth = emit.RegionDepth - 1
        return bodyFalls
    }

    // `await using` — THE SAME REGION, WITH A SUSPENDING RELEASE. The resource is acquired before the
    // region entry exactly as the synchronous form acquires it, the body keeps the region, and the
    // release is HOISTED to the ordinary code just past it, because `DisposeAsync()` has to be awaited
    // and an `await` cannot run inside the region it is unwinding. Everything the hoist costs — the
    // parked exception, the recorded exit — is the machinery `EmitHoistedHandlerRegion` already owns,
    // so this arm differs from a written awaiting `finally` only in WHOSE rows the handler is.
    //
    // There is no `state < 0` guard here and there is none there: a suspension inside the body leaves
    // to the METHOD's region end, not to this one, so it never reaches the handler at all.
    static func EmitAwaitedUsingRegion(emit: ColumnarMoveNextEmit, resourceName: string, bodyNode: int, blockNode: int, restFrom: int): bool {
        field := emit.Context.FieldForName(resourceName)
        resourceDefinition: ColumnarStructDef? = null
        ColumnarSourceDefinitionResolver.TryResolveStruct(field.FieldType, emit.Context.RequiredScope().Facts.StructDefinitions, out resourceDefinition)
        disposal := ColumnarUsingResourcePlanner.Plan(field.FieldType, true, resourceDefinition)
        if disposal == null {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "the resource of an `await using` statement has no asynchronous release shape in an iterator body")
            return false
        }

        region := emit.NextTryRegion
        emit.NextTryRegion = emit.NextTryRegion + 1
        pendingName := ColumnarIteratorPlanner.PendingExceptionFieldName(region)
        branchName := ColumnarIteratorPlanner.PendingBranchFieldName(region)
        if !BeginHoistedHandlerRegion(emit, region, pendingName, branchName) {
            return false
        }

        bodyFalls := false
        if bodyNode >= 0 {
            bodyFalls = EmitStatement(emit, bodyNode)
        } else {
            bodyFalls = EmitBlockChildrenFrom(emit, blockNode, restFrom)
        }

        if emit.Context.Declined {
            return false
        }

        EndHoistedHandlerRegion(emit, bodyFalls, pendingName)
        emit.HoistedHandlerDepth = emit.HoistedHandlerDepth + 1
        AppendAwaitedUsingRelease(emit, disposal, resourceName)
        emit.HoistedHandlerDepth = emit.HoistedHandlerDepth - 1
        if emit.Context.Declined {
            return false
        }

        AppendHoistedHandlerTail(emit, pendingName, branchName)
        return !emit.Context.Declined
    }

    // THE AWAITED RELEASE, in the same four shapes the synchronous one has — the difference is only
    // that `DisposeAsync()` leaves a ValueTask on the stack that has to be awaited, and that the
    // suspension needs `this` underneath the awaitable. A guard that skips the call skips the
    // suspension with it, which is legal: a resume state nothing reaches is simply never dispatched.
    static func AppendAwaitedUsingRelease(emit: ColumnarMoveNextEmit, disposal: ColumnarUsingDisposalPlan, resourceName: string) {
        fieldPool := FieldPool(emit, resourceName)
        methodPool := emit.Plan.AddMethod(disposal.Method)
        releaseType := disposal.Method.ReturnType
        if disposal.Kind == 1 || disposal.Kind == 4 {
            LoadThis(emit)
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), fieldPool)
            if disposal.Kind == 1 {
                resourceTypeIdx := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(disposal.ResourceType), emit.Context.StructuralTypeReferences)
                emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Constrained(), resourceTypeIdx)
                emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodPool)
            } else {
                emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodPool)
            }
            AppendDiscardedAwait(emit, releaseType)
            return
        }

        if disposal.Kind == 3 {
            interfaceTypeIdx := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(disposal.InterfaceType), emit.Context.StructuralTypeReferences)
            testedLocal := emit.Plan.DeclarePlanLocal(interfaceTypeIdx)
            skipRuntime := emit.Plan.DefineLabel()
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Isinst(), interfaceTypeIdx)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), testedLocal)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), testedLocal)
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipRuntime)
            LoadThis(emit)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), testedLocal)
            emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodPool)
            AppendDiscardedAwait(emit, releaseType)
            emit.Plan.AppendMarkLabel(skipRuntime)
            return
        }

        skipDispose := emit.Plan.DefineLabel()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipDispose)
        LoadThis(emit)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodPool)
        AppendDiscardedAwait(emit, releaseType)
        emit.Plan.AppendMarkLabel(skipDispose)
    }

    // A synthesized await whose result nobody binds: suspend, then drop whatever `GetResult()`
    // produced. `ValueTask.GetResult()` is void and produces nothing, but a user-written
    // `DisposeAsync()` returning a `ValueTask<T>` would, and dropping it here is the same discipline
    // a statement-position `await` follows.
    static func AppendDiscardedAwait(emit: ColumnarMoveNextEmit, awaitableType: Type) {
        resultType := VoidReturnType()
        if !AppendAwaitOfStackValue(emit, awaitableType, -1, out resultType) {
            return
        }
        if !ColumnarCodePlanExecutor.IsVoidType(resultType) {
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
        }
    }

    // The release itself, over a FIELD rather than a local: a null check then the interface call for a
    // resource whose type names the interface, a run-time test for one whose static type does not, and
    // a direct call for a declared member.
    //
    // A VALUE-TYPED RESOURCE RELEASES THROUGH ITS OWN ADDRESS, which over a hoisted field is `ldflda`
    // rather than the `ldloca` a plain body writes — the resource lives on the state machine, and the
    // machine's `this` is argument 0 of `MoveNext`. `constrained.` is what makes the following
    // `callvirt` run `Dispose` on THAT storage instead of on a box of it, which is the difference
    // between a struct observing one disposal and observing none. A value type that declares
    // `Dispose` WITHOUT the interface (kind 4) has no slot to constrain to, so the address alone is
    // the receiver of a direct call. Neither shape takes a null guard: a struct is never null.
    static func AppendUsingRelease(emit: ColumnarMoveNextEmit, disposal: ColumnarUsingDisposalPlan, resourceName: string) {
        fieldPool := FieldPool(emit, resourceName)
        methodPool := emit.Plan.AddMethod(disposal.Method)
        if disposal.Kind == 1 {
            resourceTypeIdx := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(disposal.ResourceType), emit.Context.StructuralTypeReferences)
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), fieldPool)
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Constrained(), resourceTypeIdx)
            emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodPool)
            return
        }
        if disposal.Kind == 4 {
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), fieldPool)
            emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodPool)
            return
        }
        if disposal.Kind == 3 {
            interfaceTypeIdx := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(disposal.InterfaceType), emit.Context.StructuralTypeReferences)
            testedLocal := emit.Plan.DeclarePlanLocal(interfaceTypeIdx)
            skipRuntime := emit.Plan.DefineLabel()
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Isinst(), interfaceTypeIdx)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), testedLocal)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), testedLocal)
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipRuntime)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), testedLocal)
            emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodPool)
            emit.Plan.AppendMarkLabel(skipRuntime)
            return
        }

        skipDispose := emit.Plan.DefineLabel()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipDispose)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodPool)
        emit.Plan.AppendMarkLabel(skipDispose)
    }

    // THE PROTECTED REGION A GENERATOR BODY WRITES. The `try` becomes a real EH clause whose resume
    // points live INSIDE it, so the region opens with its own state dispatch: the enclosing dispatch
    // could only branch to the region's entry, and this is the hop that finishes the journey.
    //
    // The `finally` handler is guarded by the machine's own state. A handler runs on every way out of
    // a protected region, and a `yield return` leaves one — but suspending is not leaving the
    // statement, so its handler must not run. The state says which happened: a suspension stored its
    // resume state (a positive number) just before branching out, while a normal completion, an
    // exception in flight and a dispose-driven unwind are all still marked running (-1). `state < 0`
    // is therefore exactly "this exit is final", and it is the same test the C# compiler emits.
    static func EmitTryStatement(emit: ColumnarMoveNextEmit, node: int): bool {
        nodes := emit.Context.Nodes
        childCount := nodes.ChildCount(node)
        finallyNode := 0 - 1
        handlerEnd := childCount
        if childCount >= 2 && nodes.Kind(nodes.Child(node, childCount - 1)) == 25 {
            finallyNode = nodes.Child(node, childCount - 1)
            handlerEnd = childCount - 1
        }

        awaitingCatch := false
        catchIndex := 1
        while catchIndex < handlerEnd {
            if ColumnarIteratorPlanner.ContainsAwait(nodes, ColumnarCatchClauseFacts.BodyNode(nodes, nodes.Child(node, catchIndex))) {
                awaitingCatch = true
            }
            catchIndex += 1
        }
        if awaitingCatch {
            if finallyNode >= 0 {
                return EmitHoistedAwaitCatchFinallyRegion(emit, node, finallyNode, handlerEnd)
            }
            return EmitHoistedAwaitCatchRegion(emit, node, handlerEnd)
        }

        if finallyNode >= 0 && ColumnarIteratorPlanner.ContainsAwait(nodes, finallyNode) {
            return EmitHoistedHandlerRegion(emit, node, finallyNode, handlerEnd)
        }

        region := emit.NextTryRegion
        emit.NextTryRegion = emit.NextTryRegion + 1
        emit.Plan.AppendMarkLabel(emit.RegionEntryLabels[region])
        regionEnd := emit.Plan.DefineLabel()
        emit.Plan.AppendBeginExceptionBlock(regionEnd)
        emit.RegionDepth = emit.RegionDepth + 1
        AppendStateDispatch(emit, TotalResumeCount(emit.Context), region)

        tryFalls := EmitStatement(emit, nodes.Child(node, 0))
        if emit.Context.Declined {
            return false
        }
        if tryFalls {
            AppendBodyExit(emit, regionEnd)
        }

        handlersFall := false
        catchOrdinal := 0
        c := 1
        while c < handlerEnd {
            clause := nodes.Child(node, c)
            catchFalls := false
            if !EmitCatchClause(emit, clause, catchOrdinal, regionEnd, out catchFalls) {
                return false
            }
            if catchFalls {
                handlersFall = true
            }
            catchOrdinal = catchOrdinal + 1
            c = c + 1
        }

        if finallyNode >= 0 {
            emit.Plan.AppendBeginFinallyBlock()
            skipLabel := emit.Plan.DefineLabel()
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), emit.StateFieldPool)
            EmitInt(emit, 0)
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Clt())
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipLabel)
            emit.FinallyHandlerDepth = emit.FinallyHandlerDepth + 1
            EmitStatement(emit, finallyNode)
            emit.FinallyHandlerDepth = emit.FinallyHandlerDepth - 1
            if emit.Context.Declined {
                return false
            }
            emit.Plan.AppendMarkLabel(skipLabel)
        }

        emit.Plan.AppendEndExceptionBlock()
        emit.RegionDepth = emit.RegionDepth - 1
        return tryFalls || handlersFall
    }

    // The lock expression runs before the monitor is acquired; only its synchronous body holds the
    // monitor. The semantic walk rejects suspension in that body. This emits the same
    // Monitor.Enter/try/finally/Monitor.Exit shape as an ordinary method body.
    static func EmitLockStatement(emit: ColumnarMoveNextEmit, node: int): bool {
        nodes := emit.Context.Nodes
        if nodes.ChildCount(node) != 2 {
            emit.Context.Decline("emit.iterator.unsupported-shape", "unsupported lock statement in an iterator body")
            return false
        }

        monitorEnter := typeof(System.Threading.Monitor).GetMethod("Enter", [typeof(object)])
        monitorExit := typeof(System.Threading.Monitor).GetMethod("Exit", [typeof(object)])
        if monitorEnter == null || monitorExit == null {
            emit.Context.Decline("emit.iterator.lock-monitor", "Monitor.Enter and Monitor.Exit are required to lower a lock in an iterator body")
            return false
        }

        lockType := typeof(object)
        if !AppendValue(emit, nodes.Child(node, 0), out lockType) || lockType.IsValueType || ColumnarCodePlanExecutor.IsVoidType(lockType) {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a lock in an iterator body needs a reference-type lock object")
            return false
        }
        lockLocal := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(lockType), emit.Context.StructuralTypeReferences))
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), lockLocal)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), lockLocal)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), emit.Plan.AddMethod(monitorEnter))

        regionEnd := emit.Plan.DefineLabel()
        emit.Plan.AppendBeginExceptionBlock(regionEnd)
        emit.RegionDepth += 1
        bodyFalls := EmitStatement(emit, nodes.Child(node, 1))
        if emit.Context.Declined {
            return false
        }
        if bodyFalls {
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), regionEnd)
        }
        emit.Plan.AppendBeginFinallyBlock()
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), lockLocal)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), emit.Plan.AddMethod(monitorExit))
        emit.Plan.AppendEndExceptionBlock()
        emit.RegionDepth -= 1
        return bodyFalls
    }

    // A REGION WHOSE HANDLER SUSPENDS. The handler cannot run inside the region — a suspension leaves
    // the method with an empty stack and comes back through the state dispatch, and a dispatch cannot
    // branch INTO a protected region — so the body keeps the region and the handler is emitted just
    // PAST it, in ordinary code where an `await` is an ordinary suspension:
    //
    //     entry_k:  this.<>__pending{k} = null; this.<>__branch{k} = 0
    //               try   { <dispatch for k> <body> leave end_k }
    //               catch (Exception e) { this.<>__pending{k} = ExceptionDispatchInfo.Capture(e) }
    //     end_k:    <handler body — awaits freely>
    //               if (this.<>__pending{k} != null) this.<>__pending{k}.Throw()
    //               if (this.<>__branch{k} != 0) <re-issue the exit, one level out>
    //
    // The parked exception is re-raised AFTER the handler ran, through `ExceptionDispatchInfo` so the
    // original stack trace survives — which is the observable difference between this and a plain
    // `throw e`. A suspension inside the BODY leaves to the METHOD's region end rather than this
    // region's, so it never touches the handler, exactly as a `yield` inside a real `finally`-guarded
    // region is skipped by that handler's state guard.
    //
    // This is Roslyn's `AsyncMethodToStateMachineRewriter.VisitTryStatement` lowering, and it carries
    // Roslyn's semantics with it: a handler that itself raises replaces the parked exception, which is
    // what C# does for an exception thrown from a `finally` as well.
    static func EmitHoistedHandlerRegion(emit: ColumnarMoveNextEmit, node: int, finallyNode: int, handlerEnd: int): bool {
        region := emit.NextTryRegion
        emit.NextTryRegion = emit.NextTryRegion + 1
        pendingName := ColumnarIteratorPlanner.PendingExceptionFieldName(region)
        branchName := ColumnarIteratorPlanner.PendingBranchFieldName(region)
        if !BeginHoistedHandlerRegion(emit, region, pendingName, branchName) {
            return false
        }

        bodyFalls := EmitStatement(emit, emit.Context.Nodes.Child(node, 0))
        if emit.Context.Declined {
            return false
        }

        // Keep the source catches in the protected region. The final catch-all only parks exceptions
        // that none of those clauses handled; the hoisted finally then runs for both handled and
        // unhandled exits, after which an unhandled exception is re-raised with its original stack.
        if bodyFalls {
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), emit.HoistedRegionEnds[emit.HoistedDepth - 1])
        }
        handlersFall := false
        catchOrdinal := 0
        clauseIndex := 1
        while clauseIndex < handlerEnd {
            catchFalls := false
            if !EmitCatchClause(emit, emit.Context.Nodes.Child(node, clauseIndex), catchOrdinal, emit.HoistedRegionEnds[emit.HoistedDepth - 1], out catchFalls) {
                return false
            }
            if catchFalls {
                handlersFall = true
            }
            catchOrdinal += 1
            clauseIndex += 1
        }
        EndHoistedHandlerRegion(emit, false, pendingName)
        emit.HoistedHandlerDepth = emit.HoistedHandlerDepth + 1
        finallyFalls := EmitStatement(emit, finallyNode)
        emit.HoistedHandlerDepth = emit.HoistedHandlerDepth - 1
        if emit.Context.Declined {
            return false
        }
        if !finallyFalls {
            return false
        }

        AppendHoistedHandlerTail(emit, pendingName, branchName)
        return !emit.Context.Declined && (bodyFalls || handlersFall)
    }

    // A catch body that awaits cannot remain inside a CLR catch handler: its resume label must be
    // reachable from the enclosing state dispatch. Park the original exception as EDI in a synthetic
    // catch-all, close the protected region, then perform source-order type matching and run each
    // selected body outside the handler. A handled exception clears the pending slot; an unmatched
    // one reaches the common tail and is rethrown with its original stack.
    static func EmitHoistedAwaitCatchFinallyRegion(emit: ColumnarMoveNextEmit, node: int, finallyNode: int, handlerEnd: int): bool {
        outerRegion := emit.NextTryRegion
        emit.NextTryRegion += 1
        pendingName := ColumnarIteratorPlanner.PendingExceptionFieldName(outerRegion)
        branchName := ColumnarIteratorPlanner.PendingBranchFieldName(outerRegion)
        if !BeginHoistedHandlerRegion(emit, outerRegion, pendingName, branchName) {
            return false
        }

        catchFalls := EmitHoistedAwaitCatchRegion(emit, node, handlerEnd)
        if emit.Context.Declined {
            return false
        }

        EndHoistedHandlerRegion(emit, catchFalls, pendingName)
        emit.HoistedHandlerDepth += 1
        finallyFalls := EmitStatement(emit, finallyNode)
        emit.HoistedHandlerDepth -= 1
        if emit.Context.Declined {
            return false
        }
        if !finallyFalls {
            return false
        }

        AppendHoistedHandlerTail(emit, pendingName, branchName)
        return !emit.Context.Declined && catchFalls
    }

    static func EmitHoistedAwaitCatchRegion(emit: ColumnarMoveNextEmit, node: int, handlerEnd: int): bool {
        nodes := emit.Context.Nodes
        region := emit.NextTryRegion
        emit.NextTryRegion += 1
        pendingName := ColumnarIteratorPlanner.PendingExceptionFieldName(region)
        branchName := ColumnarIteratorPlanner.PendingBranchFieldName(region)
        matchedCatchType := emit.Plan.AddType(typeof(int))
        matchedCatch := emit.Plan.DeclarePlanLocal(matchedCatchType)
        if !BeginHoistedHandlerRegion(emit, region, pendingName, branchName) {
            return false
        }
        bodyFalls := EmitStatement(emit, nodes.Child(node, 0))
        if emit.Context.Declined {
            return false
        }
        depth := emit.HoistedDepth - 1
        if bodyFalls {
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), emit.HoistedRegionEnds[depth])
        }

        anyCatchFalls := false
        catchOrdinal := 0
        clauseIndex := 1
        handledLabel := emit.Plan.DefineLabel()
        while clauseIndex < handlerEnd {
            clause := nodes.Child(node, clauseIndex)
            if nodes.Kind(clause) != ColumnarStatementNodeKind.CatchClause || nodes.ChildCount(clause) < 1 {
                emit.Context.Decline("emit.iterator.unsupported-shape", "a malformed catch clause is not supported in an async iterator")
                return false
            }
            bindingName := ColumnarIteratorPlanner.CatchBindingName(nodes, emit.Context.Source, clause, catchOrdinal)
            bindingField := emit.Context.FieldForName(bindingName)
            caughtType := bindingField.FieldType
            caughtTypePool := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(caughtType), emit.Context.StructuralTypeReferences)
            bindingNode := ColumnarCatchClauseFacts.BindingNode(nodes, clause)
            // A CLR filter belongs to the first exception pass. In particular, keeping it on this
            // synthetic catch region means nested finally handlers in the source try have not run
            // when the guard is evaluated. Unfiltered clauses use the same block with a constant true
            // guard, which preserves declaration order and leaves one final catch-all to park an
            // otherwise-unhandled exception until the hoisted finally path has had its turn.
            emit.Plan.AppendBeginExceptFilterBlock()
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Isinst(), caughtTypePool)
            matchedType := emit.Plan.DefineLabel()
            verdict := emit.Plan.DefineLabel()
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), matchedType)
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
            EmitInt(emit, 0)
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), verdict)
            emit.Plan.AppendMarkLabel(matchedType)
            if bindingNode >= 0 {
                caughtLocal := emit.Plan.DeclarePlanLocal(caughtTypePool)
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), caughtLocal)
                LoadThis(emit)
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), caughtLocal)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(bindingField))
            } else {
                emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
            }

            guard := ColumnarCatchClauseFacts.FilterGuard(nodes, clause)
            if guard >= 0 {
                scope := emit.Context.RequiredScope()
                filterMark := scope.EnterBindingScope()
                if bindingNode >= 0 {
                    scope.HideEnclosingMember(bindingName)
                }
                guardType := typeof(int)
                guardEmitted := scope.TryAppendValue(nodes, emit.Context.Source, guard, emit.Plan, out guardType) && guardType == typeof(bool)
                scope.ExitBindingScope(filterMark)
                if !guardEmitted {
                    emit.Context.Decline("emit.iterator.catch-filter", "a catch filter could not be emitted as a bool")
                    return false
                }
            } else {
                EmitInt(emit, 1)
            }
            emit.Plan.AppendMarkLabel(verdict)
            emit.Plan.AppendBeginFilteredCatchBlock()

            exceptionTypePool := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(ExceptionRuntimeType()), emit.Context.StructuralTypeReferences)
            caughtException := emit.Plan.DeclarePlanLocal(exceptionTypePool)
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Castclass(), exceptionTypePool)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), caughtException)
            LoadThis(emit)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), caughtException)
            emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), emit.Plan.AddMethod(ExceptionDispatchInfoCaptureMethod()))
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, pendingName))
            EmitInt(emit, catchOrdinal)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), matchedCatch)
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), emit.HoistedRegionEnds[depth])
            catchOrdinal += 1
            clauseIndex += 1
        }

        // Reaching this last clause means every source catch filter rejected the exception (or no
        // source catch type matched). Capturing it here lets the state machine run an awaiting
        // finally/catch continuation outside the protected region, then rethrow with its original
        // stack when no source handler accepted it.
        exceptionTypePool := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(ExceptionRuntimeType()), emit.Context.StructuralTypeReferences)
        emit.Plan.AppendBeginCatchBlock(exceptionTypePool)
        uncaughtException := emit.Plan.DeclarePlanLocal(exceptionTypePool)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), uncaughtException)
        LoadThis(emit)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), uncaughtException)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), emit.Plan.AddMethod(ExceptionDispatchInfoCaptureMethod()))
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, pendingName))
        EmitInt(emit, 0 - 1)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), matchedCatch)
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), emit.HoistedRegionEnds[depth])
        emit.Plan.AppendEndExceptionBlock()
        emit.RegionDepth = emit.RegionDepth - 1
        emit.HoistedDepth = emit.HoistedDepth - 1

        catchOrdinal = 0
        clauseIndex = 1
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), FieldPool(emit, pendingName))
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), handledLabel)
        while clauseIndex < handlerEnd {
            clause := nodes.Child(node, clauseIndex)
            bindingName := ColumnarIteratorPlanner.CatchBindingName(nodes, emit.Context.Source, clause, catchOrdinal)
            nextCatch := emit.Plan.DefineLabel()
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), matchedCatch)
            EmitInt(emit, catchOrdinal)
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ceq())
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), nextCatch)

            previousPending := emit.HoistedCatchPendingField
            emit.HoistedCatchPendingField = pendingName
            scope := emit.Context.RequiredScope()
            handlerMark := scope.EnterBindingScope()
            scope.HideEnclosingMember(bindingName)
            fell := EmitStatement(emit, ColumnarCatchClauseFacts.BodyNode(nodes, clause))
            scope.ExitBindingScope(handlerMark)
            emit.HoistedCatchPendingField = previousPending
            if emit.Context.Declined {
                return false
            }
            if fell {
                LoadThis(emit)
                emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, pendingName))
                emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), handledLabel)
                anyCatchFalls = true
            }
            emit.Plan.AppendMarkLabel(nextCatch)
            catchOrdinal += 1
            clauseIndex += 1
        }
        emit.Plan.AppendMarkLabel(handledLabel)
        AppendHoistedHandlerTail(emit, pendingName, branchName)
        return !emit.Context.Declined && (bodyFalls || anyCatchFalls)
    }

    // The region's PROLOGUE: clear both slots, open the protected region, push it on the hoisted
    // stack so every exit out of the body routes through its end, and dispatch inside it.
    static func BeginHoistedHandlerRegion(emit: ColumnarMoveNextEmit, region: int, pendingName: string, branchName: string): bool {
        pendingField: FieldInfo? = null
        if !emit.Context.TryEnsureHoistedField(pendingName, ExceptionDispatchInfoRuntimeType(), out pendingField) {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "the pending-exception slot of an awaiting handler could not be hoisted")
            return false
        }

        emit.Plan.AppendMarkLabel(emit.RegionEntryLabels[region])
        LoadThis(emit)
        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, pendingName))
        LoadThis(emit)
        EmitInt(emit, 0)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, branchName))

        regionEnd := emit.Plan.DefineLabel()
        emit.Plan.AppendBeginExceptionBlock(regionEnd)
        emit.RegionDepth = emit.RegionDepth + 1
        emit.HoistedRegionEnds[emit.HoistedDepth] = regionEnd
        emit.HoistedBranchFields[emit.HoistedDepth] = branchName
        emit.HoistedDepth = emit.HoistedDepth + 1
        AppendStateDispatch(emit, TotalResumeCount(emit.Context), region)
        return true
    }

    // The region's EPILOGUE: leave on the falling-through path, park whatever the body raised, close
    // the region and pop it off the hoisted stack. The rows the caller writes next are the HANDLER,
    // and they stand outside the region — which is what lets them suspend.
    static func EndHoistedHandlerRegion(emit: ColumnarMoveNextEmit, bodyFalls: bool, pendingName: string) {
        depth := emit.HoistedDepth - 1
        if bodyFalls {
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), emit.HoistedRegionEnds[depth])
        }

        exTypeIdx := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(ExceptionRuntimeType()), emit.Context.StructuralTypeReferences)
        emit.Plan.AppendBeginCatchBlock(exTypeIdx)
        caught := emit.Plan.DeclarePlanLocal(exTypeIdx)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), caught)
        LoadThis(emit)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), caught)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), emit.Plan.AddMethod(ExceptionDispatchInfoCaptureMethod()))
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, pendingName))
        emit.Plan.AppendEndExceptionBlock()
        emit.RegionDepth = emit.RegionDepth - 1
        emit.HoistedDepth = emit.HoistedDepth - 1
    }

    // The rows after a hoisted handler: re-raise what the region parked, then take the exit it
    // recorded. Both tests are field reads because both fields had to survive a suspension inside the
    // handler itself.
    static func AppendHoistedHandlerTail(emit: ColumnarMoveNextEmit, pendingName: string, branchName: string) {
        noPending := emit.Plan.DefineLabel()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), FieldPool(emit, pendingName))
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), noPending)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), FieldPool(emit, pendingName))
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), emit.Plan.AddMethod(ExceptionDispatchInfoThrowMethod()))
        emit.Plan.AppendMarkLabel(noPending)

        noBranch := emit.Plan.DefineLabel()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), FieldPool(emit, branchName))
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), noBranch)
        AppendBodyExit(emit, emit.EndLabel)
        emit.Plan.AppendMarkLabel(noBranch)
    }

    // One `catch` handler. The runtime hands the exception on the stack; a state machine's bindings
    // are FIELDS, so it is parked in a plan local and stored into the hoisted slot classification
    // reserved for this clause — the clause's own variable when it names one, and a synthesized slot
    // otherwise, which is what gives a bare `catch` a typed handler at all.
    static func EmitCatchClause(emit: ColumnarMoveNextEmit, clause: int, ordinal: int, regionEnd: int, out fellThrough: bool): bool {
        fellThrough = false
        nodes := emit.Context.Nodes
        if nodes.Kind(clause) != ColumnarStatementNodeKind.CatchClause || nodes.ChildCount(clause) < 1 {
            emit.Context.Decline("emit.iterator.unsupported-shape", "unsupported catch clause in an iterator body")
            return false
        }
        name := ColumnarIteratorPlanner.CatchBindingName(nodes, emit.Context.Source, clause, ordinal)
        field := emit.Context.FieldForName(name)
        exceptionType := field.FieldType
        typeIdx := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(exceptionType), emit.Context.StructuralTypeReferences)
        bindingNode := ColumnarCatchClauseFacts.BindingNode(nodes, clause)
        filterGuard := ColumnarCatchClauseFacts.FilterGuard(nodes, clause)
        if filterGuard >= 0 {
            // A filter is a CLR first-pass region. Keep it on the source exception region so it
            // runs before any nested finally has unwound, and let the runtime treat an exception
            // from the filter as false. The handler then receives the exception a second time.
            emit.Plan.AppendBeginExceptFilterBlock()
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Isinst(), typeIdx)
            matched := emit.Plan.DefineLabel()
            verdict := emit.Plan.DefineLabel()
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), matched)
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
            EmitInt(emit, 0)
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), verdict)
            emit.Plan.AppendMarkLabel(matched)
            if bindingNode >= 0 {
                filterException := emit.Plan.DeclarePlanLocal(typeIdx)
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), filterException)
                LoadThis(emit)
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), filterException)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(field))
            } else {
                emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
            }

            scope := emit.Context.RequiredScope()
            filterMark := scope.EnterBindingScope()
            if bindingNode >= 0 {
                scope.HideEnclosingMember(name)
            }
            guardType := typeof(int)
            guardEmitted := scope.TryAppendValue(nodes, emit.Context.Source, filterGuard, emit.Plan, out guardType) && guardType == typeof(bool)
            scope.ExitBindingScope(filterMark)
            if !guardEmitted {
                emit.Context.Decline("emit.iterator.catch-filter", "a catch filter could not be emitted as a bool")
                return false
            }
            emit.Plan.AppendMarkLabel(verdict)
            emit.Plan.AppendBeginFilteredCatchBlock()
        } else {
            emit.Plan.AppendBeginCatchBlock(typeIdx)
        }
        caught := emit.Plan.DeclarePlanLocal(typeIdx)
        if filterGuard >= 0 {
            // BeginCatchBlock(null) has an object-typed handler stack in Reflection.Emit's plan
            // verifier. Narrow it back to the clause type before storing the state-machine field.
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Castclass(), typeIdx)
        }
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), caught)
        LoadThis(emit)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), caught)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(field))

        emit.CatchHandlerDepth = emit.CatchHandlerDepth + 1
        // The clause's variable is in scope for its handler alone.
        scope := emit.Context.RequiredScope()
        handlerMark := scope.EnterBindingScope()
        scope.HideEnclosingMember(name)
        fell := EmitStatement(emit, nodes.Child(clause, nodes.ChildCount(clause) - 1))
        scope.ExitBindingScope(handlerMark)
        emit.CatchHandlerDepth = emit.CatchHandlerDepth - 1
        if emit.Context.Declined {
            return false
        }
        if fell {
            AppendBodyExit(emit, regionEnd)
        }
        fellThrough = fell
        return true
    }

    // `target = value` / `target op= value` where the target is a hoisted binding. The plain form is a
    // store; the compound form reads the field, applies the binary operator's own opcode selection for
    // the field's exact type, and stores back — the single arithmetic owner chooses the instruction.
    static func EmitAssignment(emit: ColumnarMoveNextEmit, node: int): bool {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        target := nodes.Child(node, 0)
        if nodes.Kind(target) != ColumnarExpressionNodeKind.IdentifierExpression {
            return EmitStoreTargetAssignment(emit, node, target)
        }
        name := nodes.Text(source, target)
        discardOperator := nodes.Text(source, node)
        if name == "_" && (discardOperator == "=" || discardOperator.Length == 0) {
            discardedType := typeof(int)
            if !AppendValue(emit, nodes.Child(node, 1), out discardedType) {
                return false
            }
            if !ColumnarCodePlanExecutor.IsVoidType(discardedType) {
                emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
            }
            return true
        }
        scopeBindings := emit.Context.RequiredScope().Bindings
        if !ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(nodes, source, target) && scopeBindings.PlanLocals.ContainsKey(name) {
            planLocal := scopeBindings.PlanLocals[name]
            localIndex := planLocal.Item1
            localType := planLocal.Item2
            assignOperator := nodes.Text(source, node)
            if assignOperator == "=" || assignOperator.Length == 0 {
                if !AppendStoredValue(emit, nodes.Child(node, 1), localType) {
                    return false
                }
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), localIndex)
                return true
            }
            if assignOperator.Length != 2 || assignOperator[1] != '=' {
                emit.Context.Decline("emit.iterator.unsupported-shape", "the assignment operator '" + assignOperator + "' is not yet lowered for stack local '" + name + "'")
                return false
            }
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), localIndex)
            if !AppendStoredValue(emit, nodes.Child(node, 1), localType) {
                return false
            }
            resultType := typeof(int)
            if !ColumnarPrimitiveBinaryPlanner.TryAppendCompoundOperator(assignOperator.Substring(0, 1), localType, scopeBindings, emit.Plan, out resultType) || resultType != localType {
                emit.Context.Decline("emit.iterator.unsupported-shape", "a compound assignment of '" + localType.Name + "' with '" + assignOperator + "' is not yet lowered for stack local '" + name + "'")
                return false
            }
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), localIndex)
            return true
        }
        if !ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(nodes, source, target) && emit.Context.RequiredScope().Bindings.BoxedCaptures.ContainsKey(name) {
            return EmitBoxedCaptureAssignment(emit, node, name)
        }
        if !emit.Context.HasHoistedField(name) || emit.Context.NamesEnclosingMember(target, name) {
            return EmitEnclosingMemberAssignment(emit, node, name)
        }
        fieldType := emit.Context.FieldForName(name).FieldType
        assignOperator := nodes.Text(source, node)
        if emit.Context.IsLoopCaptured(name) {
            boxField: FieldInfo? = null
            if !emit.Context.TryEnsureLoopCaptureBox(name, fieldType, out boxField) || boxField == null {
                return false
            }
            boxPool := emit.Plan.AddField(boxField)
            valuePool := emit.Plan.AddField(StrongBoxValueField(boxField.FieldType))
            if assignOperator == "=" || assignOperator.Length == 0 {
                LoadThis(emit)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
                if !AppendStoredValue(emit, nodes.Child(node, 1), fieldType) {
                    return false
                }
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), valuePool)
                return true
            }
            if assignOperator.Length != 2 || assignOperator[1] != '=' {
                emit.Context.Decline("emit.iterator.unsupported-shape", "the assignment operator '" + assignOperator + "' is not yet lowered in an iterator body")
                return false
            }
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), valuePool)
            if !AppendStoredValue(emit, nodes.Child(node, 1), fieldType) {
                return false
            }
            resultType := typeof(int)
            if !ColumnarPrimitiveBinaryPlanner.TryAppendCompoundOperator(assignOperator.Substring(0, 1), fieldType, emit.Context.RequiredScope().Bindings, emit.Plan, out resultType) || resultType != fieldType {
                emit.Context.Decline("emit.iterator.unsupported-shape", "a compound assignment of '" + fieldType.Name + "' with '" + assignOperator + "' is not yet lowered in an iterator body")
                return false
            }
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), valuePool)
            return true
        }
        if assignOperator == "=" || assignOperator.Length == 0 {
            return AppendBoundFieldStore(emit, nodes.Child(node, 1), name, fieldType)
        }
        if assignOperator.Length != 2 || assignOperator[1] != '=' {
            emit.Context.Decline("emit.iterator.unsupported-shape", "the assignment operator '" + assignOperator + "' is not yet lowered in an iterator body")
            return false
        }
        binaryOperator := assignOperator.Substring(0, 1)
        fieldPool := FieldPool(emit, name)
        LoadThis(emit)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
        if !AppendStoredValue(emit, nodes.Child(node, 1), fieldType) {
            return false
        }
        resultType := typeof(int)
        if !ColumnarPrimitiveBinaryPlanner.TryAppendCompoundOperator(binaryOperator, fieldType, emit.Context.RequiredScope().Bindings, emit.Plan, out resultType) || resultType != fieldType {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a compound assignment of '" + fieldType.Name + "' with '" + assignOperator + "' is not yet lowered in an iterator body")
            return false
        }
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), fieldPool)
        return true
    }

    static func EmitBoxedCaptureAssignment(emit: ColumnarMoveNextEmit, node: int, name: string): bool {
        nodes := emit.Context.Nodes
        boxed := emit.Context.RequiredScope().Bindings.BoxedCaptures[name]
        boxField := boxed.BoxField
        valueType := boxed.ValueType
        if boxField == null || valueType == null {
            emit.Context.Decline("emit.iterator.boxed-capture", "captured mutable local '" + name + "' has no shared box in this async body")
            return false
        }
        assignOperator := nodes.Text(emit.Context.Source, node)
        boxPool := emit.Plan.AddField(boxField)
        valuePool := emit.Plan.AddField(StrongBoxValueField(boxField.FieldType))
        if assignOperator == "=" || assignOperator.Length == 0 {
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
            if !AppendStoredValue(emit, nodes.Child(node, 1), valueType) {
                return false
            }
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), valuePool)
            return true
        }
        if assignOperator.Length != 2 || assignOperator[1] != '=' {
            emit.Context.Decline("emit.iterator.unsupported-shape", "the assignment operator '" + assignOperator + "' is not yet lowered for captured local '" + name + "'")
            return false
        }
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), valuePool)
        if !AppendStoredValue(emit, nodes.Child(node, 1), valueType) {
            return false
        }
        resultType := typeof(int)
        if !ColumnarPrimitiveBinaryPlanner.TryAppendCompoundOperator(assignOperator.Substring(0, 1), valueType, emit.Context.RequiredScope().Bindings, emit.Plan, out resultType) || resultType != valueType {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a compound assignment of '" + valueType.Name + "' with '" + assignOperator + "' is not yet lowered for captured local '" + name + "'")
            return false
        }
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), valuePool)
        return true
    }

    // `member = value` FROM AN INSTANCE GENERATOR, where `member` is a field of the enclosing type.
    // The machine captured its receiver as `<>__this`, so the store is the same two-hop write a
    // closure performs through the display it captured: `ldarg.0; ldfld <>__this; <value>; stfld`. The
    // READ of the same name is already the two-hop load the body scope publishes, so a write and a
    // read of one member now agree about where it lives.
    static func EmitEnclosingMemberAssignment(emit: ColumnarMoveNextEmit, node: int, name: string): bool {
        nodes := emit.Context.Nodes
        index := emit.Context.EnclosingFieldIndex(name)
        if index < 0 || !emit.Context.HasHoistedField("<>__this") {
            emit.Context.Decline("emit.iterator.unsupported-shape", "assignment to an unbound identifier '" + name + "'")
            return false
        }

        assignOperator := nodes.Text(emit.Context.Source, node)
        memberField := emit.Context.EnclosingFields[index]
        fieldType := memberField.FieldType
        if memberField.IsInitOnly || memberField.IsLiteral {
            emit.Context.Decline("emit.iterator.unsupported-shape", "'" + name + "' is read-only and cannot be assigned")
            return false
        }

        receiverPool := FieldPool(emit, "<>__this")
        memberPool := emit.Plan.AddField(memberField)
        if assignOperator.Length != 0 && assignOperator != "=" {
            if assignOperator.Length != 2 || assignOperator[1] != '=' {
                emit.Context.Decline("emit.iterator.unsupported-shape", "the assignment operator '" + assignOperator + "' is not yet lowered in an iterator body")
                return false
            }
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), receiverPool)
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), receiverPool)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), memberPool)
            if !AppendStoredValue(emit, nodes.Child(node, 1), fieldType) {
                return false
            }
            resultType := typeof(int)
            if !ColumnarPrimitiveBinaryPlanner.TryAppendCompoundOperator(assignOperator.Substring(0, 1), fieldType, emit.Context.RequiredScope().Bindings, emit.Plan, out resultType) || resultType != fieldType {
                emit.Context.Decline("emit.iterator.unsupported-shape", "a compound assignment of '" + fieldType.Name + "' with '" + assignOperator + "' is not yet lowered in an iterator body")
                return false
            }
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), memberPool)
            return true
        }

        valueNode := nodes.Child(node, 1)
        if emit.IsAsync && ExpressionContainsAwait(emit, valueNode) {
            if !AppendStoredValue(emit, valueNode, fieldType) {
                return false
            }
            valueLocal := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(fieldType), emit.Context.StructuralTypeReferences))
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), valueLocal)
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), receiverPool)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), valueLocal)
        } else {
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), receiverPool)
            if !AppendStoredValue(emit, valueNode, fieldType) {
                return false
            }
        }
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), memberPool)
        return true
    }

    // `a, b := <tuple>` INSIDE A STATE MACHINE: the tuple is planned once into a plan local and each
    // named element is stored into its binding — a stack local when the walk proved it never lives
    // across a suspension, the machine's hoisted field otherwise — exactly as a `:=` declaration of
    // that element would be. The element field is read off the tuple's own construction, rebound
    // through `TypeBuilder.GetField` when an element is a type this compilation is still building.
    static func EmitTupleDeconstruction(emit: ColumnarMoveNextEmit, scope: ColumnarIteratorBodyScope, node: int): bool {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        nameCount := nodes.ChildCount(node) - 1
        valueNode := nodes.Child(node, nameCount)
        discovered := typeof(int)
        if !TryDiscoverBoundValueType(emit, valueNode, out discovered) || !ColumnarTypeOfPlanner.IsSupportedValueTuple(discovered) || discovered.GetGenericArguments().Length != nameCount {
            emit.Context.Decline("emit.iterator.unsupported-shape", "the source of a deconstruction in an iterator body must be a tuple with one element per name")
            return false
        }
        tupleType := typeof(int)
        if !AppendValue(emit, valueNode, out tupleType) {
            if !emit.Context.Declined {
                emit.Context.Decline("emit.iterator.unsupported-shape", "the source of a deconstruction could not be lowered in an iterator body")
            }
            return false
        }
        if !ColumnarTypeOfPlanner.IsSupportedValueTuple(tupleType) || tupleType.GetGenericArguments().Length != nameCount {
            emit.Context.Decline("emit.iterator.unsupported-shape", "the source of a deconstruction changed shape while it was being lowered")
            return false
        }
        refs := emit.Context.StructuralTypeReferences
        tupleLocal := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(refs.SelectRuntimeType(tupleType), refs))
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), tupleLocal)
        elementTypes := tupleType.GetGenericArguments()
        builderBound := RuntimeTypeShapeFacts.ContainsBuilderBoundType(tupleType)
        index := 0
        while index < nameCount {
            name := nodes.Text(source, nodes.Child(node, index))
            if name == "_" {
                index += 1
                continue
            }
            elementType := elementTypes[index]
            itemName := "Item" + (index + 1).ToString()
            itemPool := 0
            if builderBound {
                openField := tupleType.GetGenericTypeDefinition().GetField(itemName)
                if openField == null {
                    emit.Context.Decline("emit.iterator.unsupported-shape", "the tuple element '" + itemName + "' could not be read in an iterator body")
                    return false
                }
                itemPool = emit.Plan.AddFieldWithSignature(TypeBuilder.GetField(tupleType, openField), tupleType, elementType, false)
            } else {
                itemField := tupleType.GetField(itemName)
                if itemField == null {
                    emit.Context.Decline("emit.iterator.unsupported-shape", "the tuple element '" + itemName + "' could not be read in an iterator body")
                    return false
                }
                itemPool = emit.Plan.AddField(itemField)
            }
            if emit.Context.IsStackLocal(name) {
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), tupleLocal)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), itemPool)
                elementLocal := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(refs.SelectRuntimeType(elementType), refs))
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), elementLocal)
                scope.PublishPlanLocal(name, elementLocal, elementType)
            } else {
                hoisted: FieldInfo? = null
                if !emit.Context.TryEnsureHoistedField(name, elementType, out hoisted) {
                    emit.Context.Decline("emit.iterator.unsupported-shape", "local '" + name + "' cannot be hoisted as '" + elementType.Name + "' in an iterator body")
                    return false
                }
                if emit.Context.IsLoopCaptured(name) {
                    emit.Context.Decline("emit.iterator.unsupported-shape", "a deconstructed local captured by a lambda inside a loop ('" + name + "') is not yet lowered in an iterator body")
                    return false
                }
                LoadThis(emit)
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), tupleLocal)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), itemPool)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, name))
                scope.HideEnclosingMember(name)
            }
            index += 1
        }
        return true
    }

    // `receiver.Member = value` / `receiver[index] = value` INSIDE A GENERATOR. The store is planned by
    // the one store owner against the machine's own bindings, so the member a name selects, the
    // `set_Item` an index list selects and the conversion the stored value takes are all the same
    // answers the identical statement gets in a plain function body. A compound form (`b.V += 1`,
    // `xs[i] *= 2`) goes to the same owner's single-evaluation read-modify-write.
    static func EmitStoreTargetAssignment(emit: ColumnarMoveNextEmit, node: int, target: int): bool {
        // The store owner plans the written value through the shared door, and an `await` in that
        // value suspends THIS machine, so the owner sees it for the duration of the store.
        bindings := emit.Context.RequiredScope().Bindings
        previousEmitter := bindings.IteratorMoveNextEmitter
        bindings.IteratorMoveNextEmitter = emit.IsAsync ? emit : null
        try {
            return EmitStoreTargetAssignmentCore(emit, node, target)
        } finally {
            bindings.IteratorMoveNextEmitter = previousEmitter
        }
    }

    static func EmitStoreTargetAssignmentCore(emit: ColumnarMoveNextEmit, node: int, target: int): bool {
        nodes := emit.Context.Nodes
        assignOperator := nodes.Text(emit.Context.Source, node)
        declineReason := ""
        if assignOperator.Length != 0 && assignOperator != "=" {
            if assignOperator.Length < 2 || assignOperator[assignOperator.Length - 1] != '=' {
                emit.Context.Decline("emit.iterator.unsupported-shape", "the assignment operator '" + assignOperator + "' is not yet lowered in an iterator body")
                return false
            }
            if !ColumnarStoreTargetPlanner.TryAppendCompoundStore(nodes, emit.Context.Source, target, assignOperator.Substring(0, assignOperator.Length - 1), nodes.Child(node, 1), emit.Context.RequiredScope().Bindings, emit.Plan, out declineReason) {
                emit.Context.Decline("emit.iterator.unsupported-shape", declineReason)
                return false
            }
            return true
        }

        if !ColumnarStoreTargetPlanner.TryAppendStore(nodes, emit.Context.Source, target, nodes.Child(node, 1), emit.Context.RequiredScope().Bindings, emit.Plan, out declineReason) {
            emit.Context.Decline("emit.iterator.unsupported-shape", declineReason)
            return false
        }
        return true
    }

    // THE ONE `for..in` EMISSION, for both spellings. A hoisted ARRAY identifier takes the index loop
    // over its own length; every other source takes the hoisted-enumerator loop. Which spelling was
    // written changes nothing here except the type the element is stored at, which the loop
    // variable's own field already records.
    static func EmitForIn(emit: ColumnarMoveNextEmit, sourceNode: int, bodyNode: int, varName: string): bool {
        nodes := emit.Context.Nodes
        if nodes.Kind(sourceNode) != ColumnarExpressionNodeKind.IdentifierExpression {
            return EmitEnumerableForIn(emit, sourceNode, bodyNode, varName)
        }
        sourceName := nodes.Text(emit.Context.Source, sourceNode)
        if !emit.Context.HasHoistedField(sourceName) || emit.Context.NamesEnclosingMember(sourceNode, sourceName) {
            return EmitEnumerableForIn(emit, sourceNode, bodyNode, varName)
        }
        // THE SAME TEST THE WALK MADE. Classification hoists an `<>__index{k}` slot only for an
        // array element the index loop can load, so the emission has to ask the identical question:
        // an array of any other element goes through its enumerator, exactly as the walk assumed.
        arrayElement := ColumnarIteratorPlanner.ArrayElementCanonicalOf(emit.Context.FieldCanonicalForName(sourceName))
        if arrayElement == "" || !ColumnarIteratorPlanner.IsLowerableArrayElementCanonical(arrayElement) {
            return EmitEnumerableForIn(emit, sourceNode, bodyNode, varName)
        }
        return EmitArrayForIn(emit, sourceName, bodyNode, varName)
    }

    // THE TYPE THE LOOP VARIABLE IS STORED AT, and the conversion the element takes to reach it. An
    // INFERRED variable's field is defined here from the element type, so there is no conversion; an
    // ANNOTATED one's field was already defined from the type the author wrote, and the element
    // converts to it the way a cast does — a downcast out of `object`, an unboxing, or a numeric
    // conversion. A conversion that does not exist is the loop's own decline, and the analyzer has
    // already reported NL330 for the same pair.
    static func TryResolveLoopVariableStorage(emit: ColumnarMoveNextEmit, varName: string, elementType: Type, out storageType: Type): bool {
        storageType = elementType
        if emit.Context.IsStackLocal(varName) {
            return true
        }
        loopField: FieldInfo? = null
        if emit.Context.TryEnsureHoistedField(varName, elementType, out loopField) {
            return true
        }
        if !emit.Context.HasHoistedField(varName) {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "the `for..in` element '" + varName + "' could not be hoisted as '" + elementType.Name + "'")
            return false
        }
        declared := emit.Context.FieldForName(varName).FieldType
        if !ColumnarCastConversionPlanner.CanAppendCast(elementType, declared) {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "a '" + elementType.Name + "' cannot be read as a '" + declared.Name + "' by the annotated loop variable '" + varName + "'")
            return false
        }
        storageType = declared
        return true
    }

    static func DeclareLoopStackLocal(emit: ColumnarMoveNextEmit, varName: string, valueType: Type): int {
        if !emit.Context.IsStackLocal(varName) {
            return -1
        }
        typeIndex := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(valueType), emit.Context.StructuralTypeReferences)
        return emit.Plan.DeclarePlanLocal(typeIndex)
    }

    static func AppendLoopVariableStore(emit: ColumnarMoveNextEmit, varName: string, storageType: Type, planLocalIndex: int): bool {
        if planLocalIndex >= 0 {
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), planLocalIndex)
            return true
        }
        if emit.Context.IsLoopCaptured(varName) {
            return AppendFreshLoopCaptureBoxFromStack(emit, varName, storageType)
        }
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, varName))
        return true
    }

    static func AppendLoopVariableConversion(emit: ColumnarMoveNextEmit, elementType: Type, storageType: Type): bool {
        if elementType == storageType {
            return true
        }
        if !ColumnarCastConversionPlanner.TryAppendCast(emit.Plan, elementType, storageType, emit.Context.StructuralTypeReferences) {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "a '" + elementType.Name + "' cannot be read as a '" + storageType.Name + "'")
            return false
        }
        return true
    }

    // for..in over a hoisted ARRAY field: the index loop over its own length, with the element load the
    // ordinary indexer owner emits.
    static func EmitArrayForIn(emit: ColumnarMoveNextEmit, sourceName: string, bodyNode: int, varName: string): bool {
        indexName := "<>__index" + emit.NextForIn.ToString()
        emit.NextForIn = emit.NextForIn + 1
        arrayPool := FieldPool(emit, sourceName)
        indexPool := FieldPool(emit, indexName)
        arrayType := emit.Context.FieldForName(sourceName).FieldType
        elementType := ColumnarRuntimeTypeFacts.RequiredElementType(arrayType)
        storageType := elementType
        if !TryResolveLoopVariableStorage(emit, varName, elementType, out storageType) {
            return false
        }
        loopLocalIndex := DeclareLoopStackLocal(emit, varName, storageType)
        // index = 0
        LoadThis(emit)
        EmitInt(emit, 0)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), indexPool)
        condLabel := emit.Plan.DefineLabel()
        afterLabel := emit.Plan.DefineLabel()
        emit.Plan.AppendMarkLabel(condLabel)
        // index < array.Length
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), indexPool)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), arrayPool)
        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldlen())
        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI4())
        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Clt())
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), afterLabel)
        // var = array[index]
        if loopLocalIndex < 0 || emit.Context.IsLoopCaptured(varName) {
            LoadThis(emit)
        }
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), arrayPool)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), indexPool)
        ColumnarRangeIndexPlanner.AppendArrayElementLoad(emit.Plan, elementType)
        if !AppendLoopVariableConversion(emit, elementType, storageType) {
            return false
        }
        if !AppendLoopVariableStore(emit, varName, storageType, loopLocalIndex) {
            return false
        }
        // A `continue` targets the index step, so the next element is read rather than the same one.
        stepLabel := emit.Plan.DefineLabel()
        emit.PushLoop(stepLabel, afterLabel, true)
        bodyFalls := EmitLoopVariableBody(emit, bodyNode, varName, loopLocalIndex, storageType)
        continued := emit.PopLoop()
        if bodyFalls || continued {
            // index = index + 1
            emit.Plan.AppendMarkLabel(stepLabel)
            LoadThis(emit)
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), indexPool)
            EmitInt(emit, 1)
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Add())
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), indexPool)
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), condLabel)
        }
        if emit.Context.Declined {
            return false
        }
        emit.Plan.AppendMarkLabel(afterLabel)
        return true
    }

    // for..in over ANY sequence source: the hoisted-enumerator loop inside the guarded region. The
    // source is an ordinary expression planned by the one expression owner; its CLR type is what names
    // the `IEnumerable<T>` the loop enumerates. `this.enumK = <source>.GetEnumerator()`, then
    // MoveNext/get_Current callvirts; the loop's normal exit disposes and nulls the enumerator inline
    // (the fault handler and Dispose() cover the exceptional and suspended-abandonment paths).
    // `await foreach` INSIDE AN ASYNC GENERATOR — two machines composed, and the composition is the
    // hoisted-handler region:
    //
    //     this.<>__aenum{k} = <source>.GetAsyncEnumerator(default)
    //     try   { <dispatch> while (await this.<>__aenum{k}.MoveNextAsync()) { x = …Current; <body> } }
    //     catch (Exception e) { this.<>__pending{k} = ExceptionDispatchInfo.Capture(e) }
    //     end:  if (this.<>__aenum{k} != null) { await this.<>__aenum{k}.DisposeAsync(); …= null }
    //           <re-raise the parked exception / take the recorded exit>
    //
    // The enumerator is acquired BEFORE the region entry label so a resume never acquires a second
    // one, and it is released by the hoisted handler on all three paths the language promises — the
    // loop's normal exit, an exception passing through the body, and a consumer that abandons the
    // OUTER enumeration (whose `DisposeAsync` drives this machine's unwind through this very
    // handler). It is deliberately NOT a `<>__enum{k}` slot: those are released by the machine's
    // blanket synchronous disposal, which is the wrong release for an `IAsyncDisposable`.
    static func EmitAwaitForIn(emit: ColumnarMoveNextEmit, sourceNode: int, bodyNode: int, varName: string): bool {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        ordinal := emit.NextAsyncEnumerator
        enumName := ColumnarIteratorPlanner.AsyncEnumeratorFieldName(ordinal)
        liveName := ColumnarIteratorPlanner.AsyncEnumeratorLiveFieldName(ordinal)
        emit.NextAsyncEnumerator = emit.NextAsyncEnumerator + 1

        sourceType := typeof(int)
        if !emit.Context.RequiredScope().TryDiscoverValueType(nodes, source, sourceNode, out sourceType) {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "the `await foreach` source could not be lowered in an iterator body")
            return false
        }
        // The enumerator is bound BY PATTERN, by the same fact the analyzer asked
        // (`ForeachPatternFacts.FindAsyncPattern`), so what check accepted is what is lowered here.
        bound: ColumnarAsyncForeachBinding? = null
        if !ColumnarAsyncForeachBinding.TryBind(sourceType, emit.Context.RequiredScope().Bindings.SourceTypeDefinitions, out bound) || bound == null {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "`await foreach` over '" + sourceType.Name + "' has no GetAsyncEnumerator()/MoveNextAsync()/Current pattern")
            return false
        }
        pattern := must bound
        elementType := pattern.ElementType
        enumeratorType := pattern.EnumeratorType
        enumeratorIsValue := enumeratorType.IsValueType
        enumeratorField: FieldInfo? = null
        if !emit.Context.TryEnsureHoistedField(enumName, enumeratorType, out enumeratorField) {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "the `await foreach` enumerator '" + enumeratorType.Name + "' could not be hoisted")
            return false
        }
        livePool := -1
        if enumeratorIsValue && pattern.DisposeAsync != null {
            liveField: FieldInfo? = null
            if !emit.Context.TryEnsureHoistedField(liveName, typeof(bool), out liveField) {
                emit.Context.Decline("emit.iterator.for-in-unsupported", "the `await foreach` enumerator's release flag could not be hoisted")
                return false
            }
            livePool = FieldPool(emit, liveName)
        }
        storageType := elementType
        let disjointLoopField: FieldInfo? = null
        let previousLoopField: FieldInfo? = null
        if !emit.Context.IsStackLocal(varName) && !emit.Context.IsLoopCaptured(varName) && emit.Context.IsFieldDefined(varName) {
            if !emit.Context.TryDefineDisjointHoistedField("<>__aenumVar" + ordinal.ToString() + "_" + varName, elementType, out disjointLoopField) {
                return false
            }
            if emit.Context.RequiredScope().HasField(varName) {
                previousLoopField = emit.Context.RequiredScope().FieldHandle(varName)
            }
        } else if !TryResolveLoopVariableStorage(emit, varName, elementType, out storageType) {
            return false
        }

        enumPool := FieldPool(emit, enumName)

        // this.aenum = <source>.GetAsyncEnumerator(<defaults>)
        LoadThis(emit)
        sequenceType := typeof(int)
        if !AppendValue(emit, sourceNode, out sequenceType) {
            return false
        }
        if sequenceType.IsValueType {
            // An instance call on a struct needs its address: park the value and call through it.
            sequenceLocal := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(sequenceType), emit.Context.StructuralTypeReferences))
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), sequenceLocal)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), sequenceLocal)
        }
        if !AppendOmittedOptionalArguments(emit, pattern) {
            return false
        }
        emit.Plan.AppendMethodInstruction(InstanceCallOpcode(emit, sequenceType), AddAsyncForeachMethod(emit, pattern, pattern.GetAsyncEnumerator, pattern.GetAsyncEnumeratorParameters, enumeratorType))
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), enumPool)
        if livePool >= 0 {
            LoadThis(emit)
            EmitInt(emit, 1)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), livePool)
        }

        region := emit.NextTryRegion
        emit.NextTryRegion = emit.NextTryRegion + 1
        pendingName := ColumnarIteratorPlanner.PendingExceptionFieldName(region)
        branchName := ColumnarIteratorPlanner.PendingBranchFieldName(region)
        if !BeginHoistedHandlerRegion(emit, region, pendingName, branchName) {
            return false
        }

        condLabel := emit.Plan.DefineLabel()
        afterLabel := emit.Plan.DefineLabel()
        emit.Plan.AppendMarkLabel(condLabel)
        LoadThis(emit)
        AppendAsyncEnumeratorReceiver(emit, enumPool, enumeratorIsValue)
        emit.Plan.AppendMethodInstruction(InstanceCallOpcode(emit, enumeratorType), AddAsyncForeachMethod(emit, pattern, pattern.MoveNextAsync, new Type[](0), pattern.MoveNextAsyncReturnType))
        movedType := VoidReturnType()
        if !AppendAwaitOfStackValue(emit, pattern.MoveNextAsyncReturnType, -1, out movedType) {
            return false
        }
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), afterLabel)
        LoadThis(emit)
        AppendAsyncEnumeratorReceiver(emit, enumPool, enumeratorIsValue)
        emit.Plan.AppendMethodInstruction(InstanceCallOpcode(emit, enumeratorType), AddAsyncForeachMethod(emit, pattern, pattern.CurrentGetter, new Type[](0), pattern.CurrentReturnType))
        if pattern.CurrentReturnType.IsByRef {
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldobj(), emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(elementType), emit.Context.StructuralTypeReferences))
        }
        if !AppendLoopVariableConversion(emit, elementType, storageType) {
            return false
        }
        if emit.Context.IsLoopCaptured(varName) {
            if !AppendFreshLoopCaptureBoxFromStack(emit, varName, storageType) {
                return false
            }
        } else if disjointLoopField != null {
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), emit.Plan.AddField(disjointLoopField))
        } else {
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, varName))
        }
        // Both branch targets stand inside this loop's hoisted-handler region. `continue` repeats
        // MoveNextAsync; `break` reaches the normal exit, after which the handler awaits
        // DisposeAsync exactly once.
        emit.PushLoop(condLabel, afterLabel, true)
        if disjointLoopField != null {
            emit.Context.RequiredScope().PublishField(varName, disjointLoopField)
        }
        bodyFalls := EmitLoopVariableBody(emit, bodyNode, varName)
        if previousLoopField != null {
            emit.Context.RequiredScope().PublishField(varName, previousLoopField)
        }
        emit.PopLoop()
        if bodyFalls {
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), condLabel)
        }
        if emit.Context.Declined {
            return false
        }
        emit.Plan.AppendMarkLabel(afterLabel)

        EndHoistedHandlerRegion(emit, true, pendingName)
        emit.HoistedHandlerDepth = emit.HoistedHandlerDepth + 1
        AppendAsyncEnumeratorRelease(emit, pattern, enumPool, livePool)
        emit.HoistedHandlerDepth = emit.HoistedHandlerDepth - 1
        if emit.Context.Declined {
            return false
        }

        AppendHoistedHandlerTail(emit, pendingName, branchName)
        return !emit.Context.Declined
    }

    // The enumerator as an instance-call receiver: the field's ADDRESS for a struct enumerator (a
    // copy would advance a temporary and lose its position), its value otherwise.
    static func AppendAsyncEnumeratorReceiver(emit: ColumnarMoveNextEmit, enumPool: int, enumeratorIsValue: bool) {
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction((short)(enumeratorIsValue ? ColumnarCodePlanContract.Ldflda() : ColumnarCodePlanContract.Ldfld()), enumPool)
    }

    // `GetAsyncEnumerator(CancellationToken = default)` called with no written arguments takes each
    // parameter's default, which for the pattern's optional parameters is `default(T)`: `initobj` on a
    // temporary for a value type, `null` for a reference. A non-default constant default is declined
    // rather than guessed.
    static func AppendOmittedOptionalArguments(emit: ColumnarMoveNextEmit, pattern: ColumnarAsyncForeachBinding): bool {
        if !pattern.BuilderBound {
            for parameter in pattern.GetAsyncEnumerator.GetParameters() {
                if parameter.HasDefaultValue && parameter.DefaultValue != null {
                    emit.Context.Decline("emit.iterator.for-in-unsupported", "`GetAsyncEnumerator` has an optional parameter '" + (parameter.Name ?? "") + "' with a non-default value")
                    return false
                }
            }
        }
        for parameterType in pattern.GetAsyncEnumeratorParameters {
            if parameterType.IsValueType {
                typeIndex := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(parameterType), emit.Context.StructuralTypeReferences)
                defaultLocal := emit.Plan.DeclarePlanLocal(typeIndex)
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), defaultLocal)
                emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Initobj(), typeIndex)
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), defaultLocal)
            } else {
                emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
            }
        }
        return true
    }

    // A pattern member as a method-pool entry: the reflected handle as it is, or a rebound one with the
    // signature it was selected at (a builder-bound sequence's members cannot report their own).
    static func AddAsyncForeachMethod(emit: ColumnarMoveNextEmit, pattern: ColumnarAsyncForeachBinding, method: MethodInfo, parameterTypes: Type[], returnType: Type): int {
        methodOwner := method.DeclaringType
        if !pattern.BuilderBound || methodOwner == null || methodOwner is TypeBuilder || !RuntimeTypeShapeFacts.ContainsBuilderBoundType(must methodOwner) {
            return emit.Plan.AddMethod(method)
        }
        // The rebound handle names its own instantiation object; a substituted twin of it is equal in
        // metadata but not by reference, and the plan checks the declared owner by reference.
        return emit.Plan.AddMethodWithSignature(method, must methodOwner, parameterTypes, returnType, false, method.IsAbstract)
    }

    // The hoisted handler's body: release the enumerator through its pattern `DisposeAsync()` and mark
    // it released, so a second pass through the handler (an abandoned machine unwinding a loop that
    // already exited) releases nothing twice. A reference enumerator is marked by nulling its field; a
    // struct one by its live flag. An enumerator with no `DisposeAsync` has nothing to release.
    static func AppendAsyncEnumeratorRelease(emit: ColumnarMoveNextEmit, pattern: ColumnarAsyncForeachBinding, enumPool: int, livePool: int) {
        disposeAsync := pattern.DisposeAsync
        if disposeAsync == null {
            // The walk reserved the release's suspension point before the pattern was bound (it reads
            // syntax only). An enumerator with nothing to release never suspends there, so the
            // reserved resume state is consumed and its label marked where the release would have
            // resumed; no path ever stores that state.
            emit.NextResume = emit.NextResume + 1
            emit.Plan.AppendMarkLabel(emit.ResumeLabels[emit.NextResume])
            return
        }
        enumeratorIsValue := pattern.EnumeratorType.IsValueType
        skipLabel := emit.Plan.DefineLabel()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), enumeratorIsValue ? livePool : enumPool)
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), skipLabel)
        if enumeratorIsValue {
            LoadThis(emit)
            EmitInt(emit, 0)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), livePool)
        }
        LoadThis(emit)
        AppendAsyncEnumeratorReceiver(emit, enumPool, enumeratorIsValue)
        emit.Plan.AppendMethodInstruction(InstanceCallOpcode(emit, pattern.EnumeratorType), AddAsyncForeachMethod(emit, pattern, must disposeAsync, new Type[](0), pattern.DisposeAsyncReturnType))
        AppendDiscardedAwait(emit, pattern.DisposeAsyncReturnType)
        if emit.Context.Declined {
            return
        }
        if !enumeratorIsValue {
            LoadThis(emit)
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), enumPool)
        }
        emit.Plan.AppendMarkLabel(skipLabel)
    }

    static func EmitEnumerableForIn(emit: ColumnarMoveNextEmit, sourceNode: int, bodyNode: int, varName: string): bool {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        enumName := "<>__enum" + emit.NextEnumerator.ToString()
        emit.NextEnumerator = emit.NextEnumerator + 1

        sourceType := typeof(int)
        if !emit.Context.RequiredScope().TryDiscoverValueType(nodes, source, sourceNode, out sourceType) {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "the `for..in` source could not be lowered in an iterator body")
            return false
        }
        elementType: Type? = null
        if !TryGetSequenceElementType(sourceType, out elementType) {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "`for..in` over '" + sourceType.Name + "' is not a sequence an iterator body can enumerate")
            return false
        }
        enumeratorType := EnumeratorInterfaceTypeOf(elementType)
        enumeratorField: FieldInfo? = null
        if !emit.Context.TryEnsureHoistedField(enumName, enumeratorType, out enumeratorField) {
            emit.Context.Decline("emit.iterator.for-in-unsupported", "the `for..in` enumerator over '" + elementType.Name + "' could not be hoisted")
            return false
        }
        storageType := elementType
        if !TryResolveLoopVariableStorage(emit, varName, elementType, out storageType) {
            return false
        }

        enumPool := FieldPool(emit, enumName)
        getEnumeratorPool := AddSequenceGetEnumerator(emit, elementType)
        moveNextPool := emit.Plan.AddMethod(EnumeratorMoveNextMethod())
        currentPool := AddSequenceCurrentGetter(emit, elementType)
        disposePool := emit.Plan.AddMethod(DisposableDisposeMethod())
        // this.enum = <source>.GetEnumerator()
        LoadThis(emit)
        sequenceType := typeof(int)
        if !AppendValue(emit, sourceNode, out sequenceType) {
            return false
        }
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), getEnumeratorPool)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), enumPool)
        loopLocalIndex := DeclareLoopStackLocal(emit, varName, storageType)
        condLabel := emit.Plan.DefineLabel()
        afterLabel := emit.Plan.DefineLabel()
        emit.Plan.AppendMarkLabel(condLabel)
        // while enum.MoveNext()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), enumPool)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), moveNextPool)
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), afterLabel)
        // var = enum.Current
        if loopLocalIndex < 0 || emit.Context.IsLoopCaptured(varName) {
            LoadThis(emit)
        }
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), enumPool)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), currentPool)
        if !AppendLoopVariableConversion(emit, elementType, storageType) {
            return false
        }
        if !AppendLoopVariableStore(emit, varName, storageType, loopLocalIndex) {
            return false
        }
        // There is no step to run, so `continue` targets the MoveNext condition. `break` targets the
        // label the enumerator is disposed at, which is what makes an early exit release it.
        emit.PushLoop(condLabel, afterLabel, true)
        bodyFalls := EmitLoopVariableBody(emit, bodyNode, varName, loopLocalIndex, storageType)
        emit.PopLoop()
        if bodyFalls {
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Br(), condLabel)
        }
        if emit.Context.Declined {
            return false
        }
        emit.Plan.AppendMarkLabel(afterLabel)
        // Normal exit: dispose and null the enumerator (leave/fault handle the other paths).
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), enumPool)
        emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), disposePool)
        LoadThis(emit)
        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), enumPool)
        return true
    }

    // THE ELEMENT OF AN ENUMERATED SOURCE, FROM THE SOURCE'S OWN CLR TYPE. A single-dimensional array
    // enumerates its element (arrays implement `IEnumerable<T>` for their element type); a type that IS
    // a constructed `IEnumerable<T>` enumerates `T`; a baked type that IMPLEMENTS exactly one
    // `IEnumerable<T>` enumerates that one. A type with two different `IEnumerable<T>` implementations
    // has no single answer and is refused rather than guessed.
    static func TryGetSequenceElementType(sourceType: Type, out elementType: Type): bool {
        elementType = null
        if sourceType == null || sourceType.IsByRef || sourceType.IsPointer {
            return false
        }
        if ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(sourceType) {
            elementType = ColumnarRuntimeTypeFacts.RequiredElementType(sourceType)
            return true
        }
        if IsConstructedEnumerable(sourceType) {
            elementType = sourceType.GetGenericArguments()[0]
            return true
        }
        if sourceType.IsGenericParameter {
            return false
        }
        // A CLOSED GENERIC ASKS ITS DEFINITION, NOT ITSELF. `List<TreeNode>` over an emitted type is a
        // generic instantiation whose `GetInterfaces()` throws under persisted emit, but its DEFINITION
        // (`List<>`) is a baked runtime type whose interface list is readable; the element is then the
        // instantiation's own argument at the position the definition's `IEnumerable<T>` names.
        if sourceType.IsGenericType && !sourceType.IsGenericTypeDefinition {
            definition := sourceType.GetGenericTypeDefinition()
            arguments := sourceType.GetGenericArguments()
            if definition != null && !(definition is TypeBuilder) {
                return TryGetEnumerableInterfaceElement(definition.GetInterfaces(), arguments, out elementType)
            }
            return false
        }
        if sourceType is TypeBuilder {
            return false
        }
        return TryGetEnumerableInterfaceElement(sourceType.GetInterfaces(), new Type[](0), out elementType)
    }

    // The single `IEnumerable<T>` an interface list names, with a definition's type PARAMETER mapped
    // back through the instantiation's arguments when one is supplied. Two different `IEnumerable<T>`
    // implementations have no single answer and are refused rather than guessed.
    static func TryGetEnumerableInterfaceElement(interfaces: Type[], arguments: Type[], out elementType: Type): bool {
        elementType = null
        found: Type? = null
        for candidate in interfaces {
            if !IsConstructedEnumerable(candidate) {
                continue
            }
            argument := ColumnarRuntimeInstanceMemberResolver.SubstituteClosedTypeArguments(candidate.GetGenericArguments()[0], arguments)
            if found != null && found != argument {
                return false
            }
            found = argument
        }
        if found == null {
            return false
        }
        elementType = found
        return true
    }

    static func IsConstructedEnumerable(candidate: Type): bool {
        if !candidate.IsGenericType || candidate.IsGenericTypeDefinition {
            return false
        }
        definition := candidate.GetGenericTypeDefinition()
        return definition.FullName == "System.Collections.Generic.IEnumerable`1"
    }

    // GetEnumerator on IEnumerable<element>: a runtime handle for baked elements, a
    // TypeBuilder.GetMethod rebinding (with the declared signature) for builder-bound elements.
    static func AddSequenceGetEnumerator(emit: ColumnarMoveNextEmit, elementType: Type): int {
        enumerableType := EnumerableInterfaceTypeOf(elementType)
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(enumerableType) {
            handle := TypeBuilder.GetMethod(enumerableType, OpenSequenceMethod("System.Collections.Generic.IEnumerable`1", "GetEnumerator"))
            noParams := new Type[](0)
            return emit.Plan.AddMethodWithSignature(handle, enumerableType, noParams, EnumeratorInterfaceTypeOf(elementType), false, true)
        }
        method := enumerableType.GetMethod("GetEnumerator")
        if method == null {
            throw new InvalidOperationException("IEnumerable<" + elementType.Name + ">.GetEnumerator was not found.")
        }
        return emit.Plan.AddMethod(method)
    }

    static func AddSequenceCurrentGetter(emit: ColumnarMoveNextEmit, elementType: Type): int {
        enumeratorType := EnumeratorInterfaceTypeOf(elementType)
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(enumeratorType) {
            handle := TypeBuilder.GetMethod(enumeratorType, OpenSequenceMethod("System.Collections.Generic.IEnumerator`1", "get_Current"))
            noParams := new Type[](0)
            return emit.Plan.AddMethodWithSignature(handle, enumeratorType, noParams, elementType, false, true)
        }
        getter := enumeratorType.GetMethod("get_Current")
        if getter == null {
            throw new InvalidOperationException("IEnumerator<" + elementType.Name + ">.get_Current was not found.")
        }
        return emit.Plan.AddMethod(getter)
    }

    static func OpenSequenceMethod(definitionName: string, methodName: string): MethodInfo {
        definition := Type.GetType(definitionName)
        if definition == null {
            throw new InvalidOperationException(definitionName + " was not found.")
        }
        method := definition.GetMethod(methodName)
        if method == null {
            throw new InvalidOperationException(definitionName + "." + methodName + " was not found.")
        }
        return method
    }

    static func EnumeratorMoveNextMethod(): MethodInfo {
        method := NonGenericEnumeratorType().GetMethod("MoveNext")
        if method == null {
            throw new InvalidOperationException("System.Collections.IEnumerator.MoveNext was not found.")
        }
        return method
    }

    static func DisposableDisposeMethod(): MethodInfo {
        disposableType := RequiredRuntimeTypes.Find("System.IDisposable")
        if disposableType == null {
            throw new InvalidOperationException("System.IDisposable was not found.")
        }
        method := disposableType.GetMethod("Dispose")
        if method == null {
            throw new InvalidOperationException("System.IDisposable.Dispose was not found.")
        }
        return method
    }

    // ---- async runtime handles (Task.Delay awaits, the promise, and the ValueTask surfaces) ----

    static func RequiredRuntimeType(name: string): Type {
        resolved := Type.GetType(name)
        if resolved == null {
            throw new InvalidOperationException(name + " was not found.")
        }
        return resolved
    }

    static func RequiredMethodOf(owner: Type, name: string): MethodInfo {
        method := owner.GetMethod(name)
        if method == null {
            throw new InvalidOperationException(owner.FullName + "." + name + " was not found.")
        }
        return method
    }

    static func BoolClosedRuntimeType(definitionName: string): Type {
        typeArgs := new Type[](1)
        typeArgs[0] = typeof(bool)
        return RequiredRuntimeType(definitionName).MakeGenericType(typeArgs)
    }

    static func ExceptionDispatchInfoRuntimeType(): Type {
        return RequiredRuntimeType("System.Runtime.ExceptionServices.ExceptionDispatchInfo")
    }

    static func ExceptionDispatchInfoCaptureMethod(): MethodInfo {
        captureTypes := new Type[](1)
        captureTypes[0] = ExceptionRuntimeType()
        method := ExceptionDispatchInfoRuntimeType().GetMethod("Capture", captureTypes)
        if method == null {
            throw new InvalidOperationException("ExceptionDispatchInfo.Capture(Exception) was not found.")
        }
        return method
    }

    static func ExceptionDispatchInfoThrowMethod(): MethodInfo {
        noTypes := new Type[](0)
        method := ExceptionDispatchInfoRuntimeType().GetMethod("Throw", noTypes)
        if method == null {
            throw new InvalidOperationException("ExceptionDispatchInfo.Throw() was not found.")
        }
        return method
    }

    static func ExceptionDispatchInfoSourceExceptionGetter(): MethodInfo {
        property := ExceptionDispatchInfoRuntimeType().GetProperty("SourceException")
        getter: MethodInfo? = null
        if property != null {
            getter = property.GetMethod
        }
        if getter == null {
            throw new InvalidOperationException("ExceptionDispatchInfo.SourceException was not found.")
        }
        return getter
    }

    static func ExceptionRuntimeType(): Type {
        return RequiredRuntimeType("System.Exception")
    }
    static func TaskAwaiterRuntimeType(): Type {
        return RequiredRuntimeType("System.Runtime.CompilerServices.TaskAwaiter")
    }
    static func ValueTaskRuntimeType(): Type {
        return RequiredRuntimeType("System.Threading.Tasks.ValueTask")
    }
    static func ValueTaskOfBoolRuntimeType(): Type {
        return BoolClosedRuntimeType("System.Threading.Tasks.ValueTask`1")
    }
    static func PromiseRuntimeType(): Type {
        return BoolClosedRuntimeType("System.Threading.Tasks.TaskCompletionSource`1")
    }

    static func AsyncEnumeratorInterfaceTypeOf(elementType: Type): Type {
        typeArgs := new Type[](1)
        typeArgs[0] = elementType
        return RequiredRuntimeType("System.Collections.Generic.IAsyncEnumerator`1").MakeGenericType(typeArgs)
    }

    static func AsyncEnumerableInterfaceTypeOf(elementType: Type): Type {
        typeArgs := new Type[](1)
        typeArgs[0] = elementType
        return RequiredRuntimeType("System.Collections.Generic.IAsyncEnumerable`1").MakeGenericType(typeArgs)
    }

    static func TaskDelayMethod(): MethodInfo {
        delayTypes := new Type[](1)
        delayTypes[0] = typeof(int)
        method := RequiredRuntimeType("System.Threading.Tasks.Task").GetMethod("Delay", delayTypes)
        if method == null {
            throw new InvalidOperationException("Task.Delay(int) was not found.")
        }
        return method
    }

    static func TaskGetAwaiterMethod(): MethodInfo {
        return RequiredMethodOf(RequiredRuntimeType("System.Threading.Tasks.Task"), "GetAwaiter")
    }

    static func AwaiterIsCompletedGetter(): MethodInfo {
        return RequiredMethodOf(TaskAwaiterRuntimeType(), "get_IsCompleted")
    }
    static func AwaiterGetResultMethod(): MethodInfo {
        return RequiredMethodOf(TaskAwaiterRuntimeType(), "GetResult")
    }
    static func AwaiterOnCompletedMethod(): MethodInfo {
        return RequiredMethodOf(TaskAwaiterRuntimeType(), "OnCompleted")
    }
    static func PromiseSetResultMethod(): MethodInfo {
        return RequiredMethodOf(PromiseRuntimeType(), "SetResult")
    }
    static func PromiseTaskGetter(): MethodInfo {
        return RequiredMethodOf(PromiseRuntimeType(), "get_Task")
    }

    static func TaskIsCompletedGetter(): MethodInfo {
        return RequiredMethodOf(RequiredRuntimeType("System.Threading.Tasks.Task"), "get_IsCompleted")
    }

    static func PromiseSetExceptionMethod(): MethodInfo {
        exTypes := new Type[](1)
        exTypes[0] = ExceptionRuntimeType()
        method := PromiseRuntimeType().GetMethod("SetException", exTypes)
        if method == null {
            throw new InvalidOperationException("TaskCompletionSource<bool>.SetException(Exception) was not found.")
        }
        return method
    }

    static func PromiseConstructor(): ConstructorInfo {
        ctorTypes := new Type[](1)
        ctorTypes[0] = RequiredRuntimeType("System.Threading.Tasks.TaskCreationOptions")
        ctor := PromiseRuntimeType().GetConstructor(ctorTypes)
        if ctor == null {
            throw new InvalidOperationException("TaskCompletionSource<bool>(TaskCreationOptions) was not found.")
        }
        return ctor
    }

    static func ValueTaskOfBoolConstructor(): ConstructorInfo {
        ctorTypes := new Type[](1)
        ctorTypes[0] = typeof(bool)
        ctor := ValueTaskOfBoolRuntimeType().GetConstructor(ctorTypes)
        if ctor == null {
            throw new InvalidOperationException("ValueTask<bool>(bool) was not found.")
        }
        return ctor
    }

    static func ValueTaskOfTaskConstructor(): ConstructorInfo {
        ctorTypes := new Type[](1)
        ctorTypes[0] = BoolClosedRuntimeType("System.Threading.Tasks.Task`1")
        ctor := ValueTaskOfBoolRuntimeType().GetConstructor(ctorTypes)
        if ctor == null {
            throw new InvalidOperationException("ValueTask<bool>(Task<bool>) was not found.")
        }
        return ctor
    }

    static func ValueTaskFromTaskConstructor(): ConstructorInfo {
        ctorTypes := new Type[](1)
        ctorTypes[0] = RequiredRuntimeType("System.Threading.Tasks.Task")
        ctor := ValueTaskRuntimeType().GetConstructor(ctorTypes)
        if ctor == null {
            throw new InvalidOperationException("ValueTask(Task) was not found.")
        }
        return ctor
    }

    // TaskCreationOptions.RunContinuationsAsynchronously: promise completions schedule the consumer's
    // continuation instead of running it inline inside the step frame.
    static func RunContinuationsAsynchronouslyFlag(): int {
        return 64
    }

    static func EmitYieldReturn(emit: ColumnarMoveNextEmit, valueNode: int) {
        if emit.IsAsync {
            EmitAsyncYieldReturn(emit, valueNode)
            return
        }
        emit.NextYield = emit.NextYield + 1
        resumeState := emit.NextYield
        currentPool := FieldPool(emit, "<>__current")
        LoadThis(emit)
        if !AppendStoredValue(emit, valueNode, emit.Context.ElementType) {
            return
        }
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), currentPool)
        StoreState(emit, resumeState)
        EmitInt(emit, 1)
        if emit.RegionMode {
            // Suspension inside a protected region: stash the result and branch to the ret outside
            // every region. A `leave` never runs a FAULT handler, so live enumerators survive the
            // suspension; a `finally` the suspension leaves behind is skipped by its own state guard,
            // because the resume state this just stored is not negative.
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), emit.ResultLocal)
            AppendMethodExit(emit, emit.RegionEndLabel)
        } else {
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        }
        emit.Plan.AppendMarkLabel(emit.ResumeLabels[resumeState])
        StoreState(emit, ColumnarIteratorPlanner.RunningState())
        AppendDisposeModeExit(emit, resumeState)
    }

    // THE ABANDONMENT PATH. A machine that suspended inside a `try` is resumed by `Dispose` with the
    // dispose flag set: it marks itself running (so every state-guarded `finally` will fire) and
    // branches straight to the end label, which crosses out of every region it was standing in and
    // makes the runtime run each `finally` on the way, innermost first. A resume point in
    // unprotected code has nothing to unwind and carries no check at all.
    static func AppendDisposeModeExit(emit: ColumnarMoveNextEmit, resumeState: int) {
        // A SUSPENSION INSIDE A HOISTED HANDLER IS ALREADY UNWINDING. The handler stands outside the
        // region it releases, so it lives in the ENCLOSING region and its resume state has that
        // region as its home — which would arm the abandonment branch and jump out of the very
        // handler the abandonment exists to run, losing the rest of the release. An awaiting
        // `finally` nested inside a plain one is the shape that measured it: abandoning there
        // observed the outer handler and never the inner one.
        if emit.HoistedHandlerDepth > 0 {
            return
        }
        if emit.Context.Shape.ResumeRegionOf(resumeState) < 0 || !emit.Context.HasHoistedField(ColumnarIteratorPlanner.DisposeModeFieldName()) {
            return
        }
        continueLabel := emit.Plan.DefineLabel()
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), FieldPool(emit, ColumnarIteratorPlanner.DisposeModeFieldName()))
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brfalse(), continueLabel)
        AppendBodyExit(emit, emit.EndLabel)
        emit.Plan.AppendMarkLabel(continueLabel)
    }

    // Async `yield return`: store current, set the yield-resume state (the SHARED resume counter),
    // complete the pending call with true, and leave the region; the next drive resumes past it.
    static func EmitAsyncYieldReturn(emit: ColumnarMoveNextEmit, valueNode: int) {
        emit.NextResume = emit.NextResume + 1
        resumeState := emit.NextResume
        if !AppendBoundFieldStore(emit, valueNode, "<>__current", emit.Context.ElementType) {
            return
        }
        StoreState(emit, resumeState)
        EmitAsyncComplete(emit, 1)
        emit.Plan.AppendMarkLabel(emit.ResumeLabels[resumeState])
        StoreState(emit, ColumnarIteratorPlanner.RunningState())
        AppendDisposeModeExit(emit, resumeState)
    }

    // ANSWER one MoveNextAsync call with `value` (1 = yielded, 0 = finished) and leave the region.
    //
    // The answer is RECORDED, not delivered: `<>__result` carries it and the drive's completion flag
    // says there is one, and the single delivery stands past every protected region at the end of the
    // core. Delivering it here would be a data race — a pending promise's `SetResult` releases the
    // consumer, whose very next act is to re-drive this machine on another thread, while THIS thread
    // still has the `leave` to run and the `leave` walks handlers that read `<>__state` to decide
    // whether the machine is merely suspended. The loser of that race runs a `finally` twice.
    //
    // A synchronous drive left no promise, and `<>__result` is exactly the flag MoveNextAsync's fast
    // path reads; the completion past the region sees no promise and delivers nothing.
    static func EmitAsyncComplete(emit: ColumnarMoveNextEmit, value: int) {
        if !emit.Context.Shape.IsAsyncTaskMethod {
            LoadThis(emit)
            EmitInt(emit, value)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), FieldPool(emit, "<>__result"))
        }
        emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_1())
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), emit.AsyncCompletionLocal)
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), emit.RegionEndLabel)
    }

    // A SUSPENSION POINT, FOR ANY AWAITABLE. The operand is an ordinary expression planned by the one
    // expression owner; the awaitable PATTERN is then asked of whatever type it produced — the same
    // four members C# asks for, resolved by ordinary CLR member lookup rather than from a table of
    // known tasks:
    //
    //     this.<>__awaiterK = <operand>.GetAwaiter()
    //     if (awaiter.IsCompleted) goto fast
    //     state = <resume>; ensure the promise; awaiter.OnCompleted(this.<>__continuation); leave
    //   resume:
    //     state = running
    //   fast:
    //     <result> = awaiter.GetResult(); reset the awaiter slot
    //
    // The promise is created with RunContinuationsAsynchronously so a completion never re-enters this
    // frame. `resultType` is what `GetResult()` returned — `System.Void` for a unit await, and the
    // awaited value for a bound one, which is left on the stack for the statement that binds it.
    static func AppendAwait(emit: ColumnarMoveNextEmit, awaitNode: int, out resultType: Type): bool {
        resultType = VoidReturnType()
        nodes := CurrentExpressionNodes(emit)
        source := CurrentExpressionSource(emit)
        operand := nodes.Child(awaitNode, 0)
        operandType := typeof(int)
        if !TryDiscoverScopedValueType(emit, nodes, source, operand, out operandType) {
            operandStart := nodes.SpanStart(operand)
            operandLength := nodes.SpanLength(operand)
            operandText := ""
            if operandStart >= 0 && operandLength >= 0 && operandStart + operandLength <= source.Length {
                operandText = source.Substring(operandStart, operandLength)
            }
            emit.Context.Decline("emit.iterator.async-await-unsupported", "the awaited operand '" + operandText + "' could not be lowered in an async iterator body")
            return false
        }

        plannedOperandType := typeof(int)
        if !AppendValue(emit, operand, out plannedOperandType) {
            return false
        }

        // Evaluate the awaitable before loading the machine receiver. The operand may itself contain
        // an await, and its suspension must see an empty evaluation stack. The temporary also makes
        // the `this, awaitable` pair explicit for the shared await-pattern writer below.
        operandLocal := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(operandType), emit.Context.StructuralTypeReferences))
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), operandLocal)
        LoadThis(emit)
        emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), operandLocal)

        return AppendAwaitOfStackValue(emit, operandType, awaitNode, out resultType)
    }

    // THE SUSPENSION ITSELF, over an awaitable ALREADY ON THE STACK. The rows above it are the
    // caller's: this owner's contract is that the plan holds `this` and then the awaitable value,
    // because the first thing a suspension does is store the awaiter into a field of the machine.
    //
    // Splitting the sequence here is what lets a SYNTHESIZED await — the `DisposeAsync()` an
    // `await using` owes its resource, the one an `await foreach` owes its enumerator — go through
    // exactly the same suspension as a written `await`, with no second copy of the awaitable pattern.
    static func AppendAwaitOfStackValue(emit: ColumnarMoveNextEmit, operandType: Type, awaitNode: int, out resultType: Type): bool {
        resultType = VoidReturnType()
        pattern: AwaitablePatternBinding? = null
        sharedBindingFound := false
        sharedBindingResolved := true
        if awaitNode >= 0 {
            sharedBindingResolved = TryBindSharedAwaitablePatternForEmit(emit, awaitNode, operandType, out sharedBindingFound, out pattern)
        }
        if sharedBindingFound && (!sharedBindingResolved || pattern == null) {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "the analyzer-selected awaitable pattern could not be mapped to emitted members")
            return false
        }
        if !sharedBindingFound && !TryBindAwaitablePatternForEmit(emit, operandType, out pattern) {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "'" + operandType.Name + "' is not awaitable: it has no `GetAwaiter()`")
            return false
        }
        if pattern == null {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "'" + operandType.Name + "' is not awaitable: it has no `GetAwaiter()`")
            return false
        }
        getAwaiter := pattern.GetAwaiter
        awaiterType := pattern.AwaiterType
        isCompleted := pattern.IsCompletedGetter
        getResult := pattern.GetResult
        onCompleted := pattern.CompletionSlot
        if getAwaiter == null || isCompleted == null || getResult == null || onCompleted == null {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "'" + awaiterType.Name + "' is not an awaiter: it needs `IsCompleted`, `GetResult()` and INotifyCompletion")
            return false
        }

        emit.NextResume = emit.NextResume + 1
        resumeState := emit.NextResume
        awaiterName := "<>__awaiter" + emit.NextAwait.ToString()
        emit.NextAwait = emit.NextAwait + 1
        awaiterField: FieldInfo? = null
        if !emit.Context.TryEnsureHoistedField(awaiterName, awaiterType, out awaiterField) {
            emit.Context.Decline("emit.iterator.async-await-unsupported", "the awaiter for '" + operandType.Name + "' could not be hoisted")
            return false
        }
        awPool := FieldPool(emit, awaiterName)
        byAddress := IsAwaitPatternValueType(emit, awaiterType)

        // this.<>__awaiterK = <operand>.GetAwaiter() — the receiver and the operand are already down.
        if !pattern.GetAwaiterIsExtension && IsAwaitPatternValueType(emit, operandType) {
            // An instance call on a STRUCT needs a managed pointer, and the operand is a value on the
            // stack; park it in a temporary and call through its address. The receiver of the store
            // (`this`) is already below it and is untouched.
            operandTemp := emit.Plan.DeclarePlanLocal(emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(operandType), emit.Context.StructuralTypeReferences))
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), operandTemp)
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), operandTemp)
        }
        getAwaiterOpcode := (short)(pattern.GetAwaiterIsExtension ? ColumnarCodePlanContract.Call() : InstanceCallOpcode(emit, operandType))
        emit.Plan.AppendMethodInstruction(getAwaiterOpcode, emit.Plan.AddMethod(getAwaiter))
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), awPool)

        fastLabel := emit.Plan.DefineLabel()
        AppendAwaiterReceiver(emit, awPool, byAddress)
        emit.Plan.AppendMethodInstruction(AwaiterCallOpcode(byAddress), emit.Plan.AddMethod(isCompleted))
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), fastLabel)
        StoreState(emit, resumeState)
        if emit.Context.Shape.IsAsyncTaskMethod {
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), FieldPool(emit, "<>t__builder"))
            AppendAwaiterReceiver(emit, awPool, true)
            LoadThis(emit)
            awaiterMethod := AsyncBuilderAwaitMethod(
                emit.Context,
                emit.Context.FieldForName("<>t__builder").FieldType,
                awaiterType,
                emit.Context.StateMachineType,
                pattern.IsCritical
            )
            emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), emit.Plan.AddMethod(awaiterMethod))
        } else {
            havePromise := emit.Plan.DefineLabel()
            promPool := FieldPool(emit, "<>__promise")
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), promPool)
            emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Brtrue(), havePromise)
            LoadThis(emit)
            EmitInt(emit, RunContinuationsAsynchronouslyFlag())
            emit.Plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), emit.Plan.AddConstructor(PromiseConstructor()))
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), promPool)
            emit.Plan.AppendMarkLabel(havePromise)
            AppendAwaiterReceiver(emit, awPool, byAddress)
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), FieldPool(emit, "<>__continuation"))
            if byAddress {
                awaiterTypeIndex := emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(awaiterType), emit.Context.StructuralTypeReferences)
                emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Constrained(), awaiterTypeIndex)
            }
            emit.Plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), emit.Plan.AddMethod(onCompleted))
        }
        emit.Plan.AppendLabelInstruction(ColumnarCodePlanContract.Leave(), emit.RegionEndLabel)
        emit.Plan.AppendMarkLabel(emit.ResumeLabels[resumeState])
        StoreState(emit, ColumnarIteratorPlanner.RunningState())
        // A CONSUMER CAN ABANDON A MACHINE THAT IS SUSPENDED AT AN `await`, not only at a `yield`,
        // and when that suspension stands inside a protected region the handlers it is standing in
        // still have to run. The check goes BEFORE `GetResult()` on purpose: the unwind is not
        // interested in the awaited value, only in leaving every region on the way out.
        AppendDisposeModeExit(emit, resumeState)
        emit.Plan.AppendMarkLabel(fastLabel)
        AppendAwaiterReceiver(emit, awPool, byAddress)
        emit.Plan.AppendMethodInstruction(AwaiterCallOpcode(byAddress), emit.Plan.AddMethod(getResult))
        resultType = AwaitPatternReturnType(awaiterType, getResult)

        // Release whatever the awaiter held: a struct awaiter is re-initialized in place, a reference
        // one is nulled out, so a completed suspension never keeps its continuation state alive.
        if byAddress {
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), awPool)
            emit.Plan.AppendTypeInstruction(ColumnarCodePlanContract.Initobj(), emit.Plan.AddType(emit.Context.StructuralTypeReferences.SelectRuntimeType(awaiterType), emit.Context.StructuralTypeReferences))
        } else {
            LoadThis(emit)
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), awPool)
        }
        return true
    }

    // A statement-position `await <operand>`: the same suspension, with a result nothing binds.
    static func EmitUnitAwait(emit: ColumnarMoveNextEmit, awaitNode: int) {
        resultType := VoidReturnType()
        if !AppendAwait(emit, awaitNode, out resultType) {
            return
        }
        if !ColumnarCodePlanExecutor.IsVoidType(resultType) {
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
        }
    }

    // The awaiter as a CALL RECEIVER: a struct awaiter is called through the address of its own
    // field (a copy would throw the continuation state away); a reference awaiter is loaded.
    static func AppendAwaiterReceiver(emit: ColumnarMoveNextEmit, awaiterPool: int, byAddress: bool) {
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction((short)(byAddress ? ColumnarCodePlanContract.Ldflda() : ColumnarCodePlanContract.Ldfld()), awaiterPool)
    }

    static func AwaiterCallOpcode(byAddress: bool): short {
        return (short)(byAddress ? ColumnarCodePlanContract.Call() : ColumnarCodePlanContract.Callvirt())
    }

    static func InstanceCallOpcode(emit: ColumnarMoveNextEmit, receiverType: Type): short {
        return (short)(IsAwaitPatternValueType(emit, receiverType) ? ColumnarCodePlanContract.Call() : ColumnarCodePlanContract.Callvirt())
    }

    // Explicit source `await` expressions consume the analyzer's selected binding. This is the
    // semantic handoff: lowering resolves declaration identities to MethodBuilder/MethodInfo
    // handles, but never repeats member-name lookup or extension ranking after analysis.
    static func TryBindSharedAwaitablePatternForEmit(emit: ColumnarMoveNextEmit, awaitNode: int, operandType: Type, out found: bool, out binding: AwaitablePatternBinding?): bool {
        found = false
        binding = null
        facts := emit.Context.RequiredScope().Facts
        selected := SelectedAwaitablePatternForNode(emit, awaitNode)
        if selected == null {
            // A written await was already bound by analysis. If its semantic handoff is absent,
            // stop here; falling back to reflection/name lookup would let lowering select a
            // different overload from the one the analyzer accepted.
            found = true
            nodes := CurrentExpressionNodes(emit)
            source := emit.Context.Source
            sourceFile := new ColumnarSourceFile("", source, emit.Context.SourceFileId, ColumnarEmissionPlanner.BuildLineStarts(source))
            absoluteStart := emit.ExpressionSourceOffset + nodes.SpanStart(awaitNode)
            position := ColumnarEmissionPlanner.PositionAt(sourceFile, absoluteStart)
            semanticModel := emit.Context.RequiredScope().Facts.SemanticModel
            recordedCount := semanticModel == null ? 0 : semanticModel.AwaitablePatterns.Count
            emit.Context.Decline("emit.iterator.async-await-binding", "the analyzer did not retain an awaitable-pattern binding for this `await` at " + position.Line.ToString() + ":" + position.Column.ToString() + " (recorded bindings: " + recordedCount.ToString() + ")")
            return false
        }
        found = true
        if selected.ReflectedAwaiter != null {
            reflected := selected.ReflectedAwaiter
            getAwaiter: MethodInfo? = null
            selectedGetAwaiter := selected.GetAwaiterMethod
            if selectedGetAwaiter == null {
                selectedGetAwaiter = reflected.GetAwaiter
            }
            if selectedGetAwaiter != null {
                closedOwner: Type? = null
                if !selected.GetAwaiterIsExtension {
                    closedOwner = operandType
                }
                if !TryResolveSelectedRuntimeMethod(selectedGetAwaiter, closedOwner, out getAwaiter) {
                    emit.Context.Decline("emit.iterator.async-await-pattern", "the selected GetAwaiter method could not be mapped from '" + selectedGetAwaiter.ToString() + "' onto emitted operand type '" + (closedOwner == null ? "static" : closedOwner.ToString()) + "' (analyzer bound '" + selected.AwaitableType.ToString() + "')")
                    return false
                }
                if selected.GetAwaiterIsExtension {
                    closedGetAwaiter: MethodInfo? = null
                    if !TryCloseSelectedAwaiterMethod(emit, selected, getAwaiter, out closedGetAwaiter) || closedGetAwaiter == null {
                        emit.Context.Decline("emit.iterator.async-await-pattern", "the selected generic GetAwaiter method could not be closed with the analyzer's inferred type arguments")
                        return false
                    }
                    getAwaiter = closedGetAwaiter
                }
            }
            if getAwaiter == null {
                if selected.GetAwaiterIsExtension {
                    if selected.GetAwaiterFunction != null && !TryResolveSelectedSourceExtension(emit, selected, out getAwaiter) {
                        emit.Context.Decline("emit.iterator.async-await-pattern", "the selected source GetAwaiter extension could not be mapped to its declaration")
                        return false
                    }
                } else if !TryResolveSelectedSourceInstanceMethod(emit, operandType, selected.GetAwaiterDeclaration, out getAwaiter) {
                    emit.Context.Decline("emit.iterator.async-await-pattern", "the selected source GetAwaiter member could not be mapped to its declaration")
                    return false
                }
            }
            if getAwaiter == null {
                emit.Context.Decline("emit.iterator.async-await-pattern", "the selected awaitable pattern has no emitted GetAwaiter method")
                return false
            }
            awaiterType := AwaitPatternReturnType(operandType, getAwaiter)
            isCompleted: MethodInfo? = null
            getResult: MethodInfo? = null
            completionSlot: MethodInfo? = null
            if !TryResolveSelectedRuntimeMethod(reflected.IsCompletedGetter, awaiterType, out isCompleted) || isCompleted == null {
                emit.Context.Decline("emit.iterator.async-await-pattern", "the selected awaiter IsCompleted getter could not be mapped from '" + (reflected.IsCompletedGetter == null ? "null" : reflected.IsCompletedGetter.ToString()) + "' onto '" + awaiterType.ToString() + "'")
                return false
            }
            if !TryResolveSelectedRuntimeMethod(reflected.GetResult, awaiterType, out getResult) || getResult == null {
                emit.Context.Decline("emit.iterator.async-await-pattern", "the selected awaiter GetResult method could not be mapped from '" + (reflected.GetResult == null ? "null" : reflected.GetResult.ToString()) + "' onto '" + awaiterType.ToString() + "'")
                return false
            }
            if !TryResolveSelectedRuntimeMethod(reflected.CompletionSlot, null, out completionSlot) || completionSlot == null {
                emit.Context.Decline("emit.iterator.async-await-pattern", "the selected completion interface slot could not be mapped from '" + (reflected.CompletionSlot == null ? "null" : reflected.CompletionSlot.ToString()) + "'")
                return false
            }
            binding = new AwaitablePatternBinding(
                operandType,
                awaiterType,
                getAwaiter,
                isCompleted,
                getResult,
                completionSlot,
                reflected.IsCritical,
                selected.GetAwaiterIsExtension
            )
            return true
        }

        sourceAwaiter := selected.SourceAwaiter
        if sourceAwaiter == null {
            return false
        }
        getAwaiter: MethodInfo? = null
        if selected.GetAwaiterIsExtension {
            if !TryResolveSelectedSourceExtension(emit, selected, out getAwaiter) {
                emit.Context.Decline("emit.iterator.async-await-pattern", "the selected source GetAwaiter extension could not be mapped to its declaration")
                return false
            }
        } else if !TryResolveSelectedSourceInstanceMethod(emit, operandType, selected.GetAwaiterDeclaration, out getAwaiter) {
            emit.Context.Decline("emit.iterator.async-await-pattern", "the selected source GetAwaiter member could not be mapped to its declaration")
            return false
        }

        let awaiterType: Type = null
        if !TryResolveSelectedSourceAwaiterType(emit, selected, out awaiterType) && !TryResolveAwaitPatternType(emit, selected.AwaiterType, out awaiterType) || awaiterType == null {
            emit.Context.Decline("emit.iterator.async-await-pattern", "the selected source awaiter type could not be resolved for emission")
            return false
        }
        let awaiterDefinition: ColumnarStructDef? = null
        if !ColumnarSourceDefinitionResolver.TryResolveStruct(awaiterType, facts.StructDefinitions, out awaiterDefinition) || awaiterDefinition == null {
            return false
        }
        isCompleted: MethodInfo? = null
        if selected.IsCompleted == null || !TryResolveSelectedSourcePropertyGetter(awaiterType, awaiterDefinition, selected.IsCompleted, out isCompleted) || isCompleted == null {
            emit.Context.Decline("emit.iterator.async-await-pattern", "the selected source IsCompleted property could not be mapped to its emitted declaration")
            return false
        }
        getResult: MethodInfo? = null
        if !TryResolveSelectedSourceInstanceMethod(emit, awaiterType, sourceAwaiter.GetResult, out getResult) {
            if !TryResolveSelectedSourceInterfaceMethod(emit, awaiterType, awaiterDefinition, sourceAwaiter.GetResult, selected.ResultType, out getResult) || getResult == null {
                emit.Context.Decline("emit.iterator.async-await-pattern", "the selected source GetResult interface slot could not be mapped to its emitted declaration")
                return false
            }
        }
        completion := sourceAwaiter.CompletionSlot
        if getAwaiter == null || isCompleted == null || getResult == null || completion == null {
            return false
        }
        binding = new AwaitablePatternBinding(operandType, awaiterType, getAwaiter, isCompleted, getResult, completion, sourceAwaiter.IsCritical, selected.GetAwaiterIsExtension)
        return true
    }

    static func TryCloseSelectedAwaiterMethod(emit: ColumnarMoveNextEmit, selected: AnalyzerAwaitablePatternBinding, method: MethodInfo?, out closedMethod: MethodInfo?): bool {
        closedMethod = method
        if method == null || !method.IsGenericMethodDefinition {
            return method != null
        }
        if selected.GetAwaiterTypeArguments == null || selected.GetAwaiterTypeArguments.Length != method.GetGenericArguments().Length {
            return false
        }
        typeArguments := new Type[selected.GetAwaiterTypeArguments.Length]
        index := 0
        while index < typeArguments.Length {
            resolvedArgument: Type = null
            if !TryResolveAwaitPatternType(emit, selected.GetAwaiterTypeArguments[index], out resolvedArgument) || resolvedArgument == null {
                return false
            }
            typeArguments[index] = resolvedArgument
            index += 1
        }
        try {
            closedMethod = method.MakeGenericMethod(typeArguments)
            return closedMethod != null
        } catch failure: ArgumentException {
            closedMethod = null
            return false
        }
    }

    static func TryResolveSelectedSourceAwaiterType(emit: ColumnarMoveNextEmit, selected: AnalyzerAwaitablePatternBinding, out runtimeType: Type): bool {
        runtimeType = null
        if emit == null || selected == null || selected.SourceAwaiterTypeName == null || selected.SourceAwaiterTypeName.Length == 0 {
            return false
        }
        facts := emit.Context.RequiredScope().Facts
        definition: ColumnarStructDef? = null
        for candidate in facts.StructDefinitions {
            if candidate.DeclaredTypeName == selected.SourceAwaiterTypeName {
                definition = candidate
                break
            }
        }
        if definition == null {
            return false
        }
        constructed := selected.AwaiterType as GenericTypeInfo
        if constructed == null || constructed.TypeArguments.Count == 0 {
            runtimeType = definition.Builder
            return true
        }
        arguments := new Type[constructed.TypeArguments.Count]
        index := 0
        while index < arguments.Length {
            resolvedArgument: Type = null
            if !TryResolveAwaitPatternType(emit, constructed.TypeArguments[index], out resolvedArgument) || resolvedArgument == null {
                return false
            }
            arguments[index] = resolvedArgument
            index += 1
        }
        try {
            runtimeType = definition.Builder.MakeGenericType(arguments)
            return runtimeType != null
        } catch failure: ArgumentException {
            return false
        }
    }

    // The shared analyzer binding may contain MethodInfo handles from its MetadataLoadContext.
    // Emission needs the corresponding runtime member, while preserving the exact MethodDef the
    // binder selected. Recover by module identity and metadata token, then close it over the runtime
    // receiver that the expression planner already resolved.
    static func TryResolveSelectedRuntimeMethod(selectedMethod: MethodInfo?, receiverType: Type?, out method: MethodInfo?): bool {
        method = null
        if selectedMethod == null || selectedMethod.DeclaringType == null {
            return false
        }

        selectedDefinition := selectedMethod
        if selectedMethod.IsGenericMethod && !selectedMethod.IsGenericMethodDefinition {
            selectedDefinition = selectedMethod.GetGenericMethodDefinition()
        }
        metadataOwner := selectedDefinition.DeclaringType
        if metadataOwner == null {
            return false
        }
        metadataDefinition := metadataOwner
        if metadataOwner.IsGenericType && !metadataOwner.IsGenericTypeDefinition {
            metadataDefinition = metadataOwner.GetGenericTypeDefinition()
        }
        runtimeDefinition: Type? = null
        if !TryResolveAwaitPatternRuntimeType(metadataDefinition, out runtimeDefinition) || runtimeDefinition == null {
            return false
        }
        runtimeDefinitionOwner := runtimeDefinition
        if runtimeDefinition.IsGenericType && !runtimeDefinition.IsGenericTypeDefinition {
            runtimeDefinitionOwner = runtimeDefinition.GetGenericTypeDefinition()
        }
        runtimeOpenMethod: MethodInfo? = null
        if !ColumnarExternalMethodDescriptor.TryRecoverOpenMethod(selectedDefinition, runtimeDefinitionOwner, out runtimeOpenMethod) || runtimeOpenMethod == null {
            if !TryFindSelectedRuntimeMethodBySignature(selectedDefinition, runtimeDefinitionOwner, out runtimeOpenMethod) || runtimeOpenMethod == null {
                return false
            }
        }

        resolvedOwner: Type? = null
        if receiverType != null {
            if !TryFindSelectedRuntimeMemberOwner(receiverType, runtimeDefinitionOwner, out resolvedOwner) || resolvedOwner == null {
                return false
            }
        } else if runtimeOpenMethod.IsStatic {
            resolvedOwner = runtimeDefinitionOwner
        } else {
            runtimeDeclaringType := runtimeOpenMethod.DeclaringType
            if runtimeDeclaringType != null && !runtimeDeclaringType.ContainsGenericParameters {
                resolvedOwner = runtimeDeclaringType
            }
        }

        resolvedMethod := runtimeOpenMethod
        if resolvedOwner != null && resolvedOwner.IsGenericType && !resolvedOwner.IsGenericTypeDefinition {
            try {
                resolvedMethod = ColumnarClosedGenericMemberResolver.ResolveMethod(resolvedOwner, runtimeOpenMethod)
            } catch failure: ArgumentException {
                return false
            } catch failure: InvalidOperationException {
                return false
            }
        }

        if selectedMethod.IsGenericMethod && !selectedMethod.IsGenericMethodDefinition {
            metadataArguments := selectedMethod.GetGenericArguments()
            runtimeArguments := new Type[metadataArguments.Length]
            index := 0
            while index < metadataArguments.Length {
                runtimeArgument: Type? = null
                if !TryResolveAwaitPatternRuntimeType(metadataArguments[index], out runtimeArgument) || runtimeArgument == null {
                    return false
                }
                runtimeArguments[index] = runtimeArgument
                index += 1
            }
            try {
                resolvedMethod = resolvedMethod.MakeGenericMethod(runtimeArguments)
            } catch failure: ArgumentException {
                return false
            }
        }
        method = resolvedMethod
        return true
    }

    static func TryFindSelectedRuntimeMethodBySignature(selectedMethod: MethodInfo, runtimeOwner: Type, out method: MethodInfo?): bool {
        method = null
        if selectedMethod == null || runtimeOwner == null {
            return false
        }
        selectedParameters := selectedMethod.GetParameters()
        selectedGenericArity := selectedMethod.IsGenericMethod ? selectedMethod.GetGenericArguments().Length : 0
        matches := new List<MethodInfo>()
        for candidate in runtimeOwner.GetMethods(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static) {
            if candidate.Name != selectedMethod.Name || candidate.IsStatic != selectedMethod.IsStatic || candidate.GetParameters().Length != selectedParameters.Length || (candidate.IsGenericMethod ? candidate.GetGenericArguments().Length : 0) != selectedGenericArity {
                continue
            }
            if !SelectedRuntimeSignatureTypeMatches(selectedMethod.ReturnType, candidate.ReturnType) {
                continue
            }
            candidateParameters := candidate.GetParameters()
            parametersMatch := true
            index := 0
            while index < selectedParameters.Length {
                if !SelectedRuntimeSignatureTypeMatches(selectedParameters[index].ParameterType, candidateParameters[index].ParameterType) {
                    parametersMatch = false
                    break
                }
                index += 1
            }
            if parametersMatch {
                matches.Add(candidate)
            }
        }
        if matches.Count != 1 {
            return false
        }
        method = matches[0]
        return true
    }

    static func SelectedRuntimeSignatureTypeMatches(selectedType: Type, runtimeType: Type): bool {
        if selectedType == null || runtimeType == null {
            return selectedType == runtimeType
        }
        if selectedType.IsGenericParameter || runtimeType.IsGenericParameter {
            return selectedType.IsGenericParameter && runtimeType.IsGenericParameter && selectedType.GenericParameterPosition == runtimeType.GenericParameterPosition && ((selectedType.DeclaringMethod == null) == (runtimeType.DeclaringMethod == null))
        }
        if selectedType.IsByRef || runtimeType.IsByRef {
            if !selectedType.IsByRef || !runtimeType.IsByRef {
                return false
            }
            selectedElement := selectedType.GetElementType()
            runtimeElement := runtimeType.GetElementType()
            return selectedElement != null && runtimeElement != null && SelectedRuntimeSignatureTypeMatches(selectedElement, runtimeElement)
        }
        if selectedType.IsArray || runtimeType.IsArray {
            if !selectedType.IsArray || !runtimeType.IsArray || selectedType.GetArrayRank() != runtimeType.GetArrayRank() {
                return false
            }
            selectedElement := selectedType.GetElementType()
            runtimeElement := runtimeType.GetElementType()
            return selectedElement != null && runtimeElement != null && SelectedRuntimeSignatureTypeMatches(selectedElement, runtimeElement)
        }
        if selectedType.IsGenericType || runtimeType.IsGenericType {
            if !selectedType.IsGenericType || !runtimeType.IsGenericType {
                return false
            }
            selectedDefinition := selectedType.GetGenericTypeDefinition()
            runtimeDefinition := runtimeType.GetGenericTypeDefinition()
            selectedRuntimeDefinition: Type? = null
            if TryResolveAwaitPatternRuntimeType(selectedDefinition, out selectedRuntimeDefinition) && selectedRuntimeDefinition != null {
                if !ColumnarTypeEquivalenceFacts.TypesEquivalent(selectedRuntimeDefinition, runtimeDefinition) {
                    return false
                }
            } else if selectedDefinition.FullName != runtimeDefinition.FullName {
                return false
            }
            selectedArguments := selectedType.GetGenericArguments()
            runtimeArguments := runtimeType.GetGenericArguments()
            if selectedArguments.Length != runtimeArguments.Length {
                return false
            }
            index := 0
            while index < selectedArguments.Length {
                if !SelectedRuntimeSignatureTypeMatches(selectedArguments[index], runtimeArguments[index]) {
                    return false
                }
                index += 1
            }
            return true
        }
        selectedRuntimeType: Type? = null
        if TryResolveAwaitPatternRuntimeType(selectedType, out selectedRuntimeType) && selectedRuntimeType != null {
            return ColumnarTypeEquivalenceFacts.TypesEquivalent(selectedRuntimeType, runtimeType)
        }
        return selectedType.FullName == runtimeType.FullName && selectedType.Assembly.GetName().Name == runtimeType.Assembly.GetName().Name
    }

    static func TryFindSelectedRuntimeMemberOwner(receiverType: Type, declaringType: Type, out owner: Type?): bool {
        owner = null
        current: Type? = receiverType
        while current != null {
            currentDefinition := current
            if current.IsGenericType && !current.IsGenericTypeDefinition {
                currentDefinition = current.GetGenericTypeDefinition()
            }
            if ColumnarTypeEquivalenceFacts.TypesEquivalent(currentDefinition, declaringType) {
                owner = current
                return true
            }
            current = current.BaseType
        }
        if receiverType.IsInterface {
            if ColumnarTypeEquivalenceFacts.TypesEquivalent(receiverType, declaringType) {
                owner = receiverType
                return true
            }
        }
        return false
    }

    static func TryResolveAwaitPatternRuntimeType(metadataType: Type, out runtimeType: Type?): bool {
        runtimeType = null
        if metadataType == null {
            return false
        }
        if metadataType is TypeBuilder || metadataType.Assembly.IsDynamic {
            runtimeType = metadataType
            return true
        }
        name := metadataType.AssemblyQualifiedName
        if name != null {
            runtimeType = Type.GetType(name, false)
            if runtimeType != null {
                return true
            }
        }
        metadataAssemblyName := metadataType.Assembly.GetName().Name
        metadataFullName := metadataType.FullName
        if metadataFullName == null {
            return false
        }
        for loadedAssembly in AppDomain.CurrentDomain.GetAssemblies() {
            if loadedAssembly.GetName().Name != metadataAssemblyName {
                continue
            }
            candidate := loadedAssembly.GetType(metadataFullName, false)
            if candidate != null {
                runtimeType = candidate
                return true
            }
        }
        return false
    }

    static func TryResolveSelectedSourceExtension(emit: ColumnarMoveNextEmit, selected: AnalyzerAwaitablePatternBinding, out method: MethodInfo?): bool {
        method = null
        function := selected.GetAwaiterFunction
        facts := emit.Context.RequiredScope().Facts
        overloads := facts.SiblingOverloads
        if function == null || overloads == null || function.SourceName == null || function.SourceFilePath == null || function.SourceLine <= 0 || function.SourceColumn <= 0 {
            return false
        }
        candidates: List<ColumnarSiblingMethodDefinition> = null
        if !overloads.TryGetValue(function.SourceName, out candidates) || candidates == null {
            return false
        }
        for candidate in candidates {
            if candidate.SourceFilePath != null && string.Equals(candidate.SourceFilePath, function.SourceFilePath, StringComparison.OrdinalIgnoreCase) && candidate.SourceLine == function.SourceLine && candidate.SourceColumn == function.SourceColumn {
                selectedMethod := candidate.Method
                if selected.GetAwaiterTypeArguments != null && selected.GetAwaiterTypeArguments.Length > 0 {
                    typeArguments := new Type[selected.GetAwaiterTypeArguments.Length]
                    index := 0
                    while index < typeArguments.Length {
                        resolvedArgument: Type = null
                        if !TryResolveAwaitPatternType(emit, selected.GetAwaiterTypeArguments[index], out resolvedArgument) || resolvedArgument == null {
                            return false
                        }
                        typeArguments[index] = resolvedArgument
                        index += 1
                    }
                    try {
                        selectedMethod = selectedMethod.MakeGenericMethod(typeArguments)
                    } catch failure: ArgumentException {
                        return false
                    }
                }
                method = selectedMethod
                return true
            }
        }
        return false
    }

    static func TryResolveSelectedSourceInstanceMethod(emit: ColumnarMoveNextEmit, ownerType: Type, declaration: FunctionDeclaration?, out method: MethodInfo?): bool {
        method = null
        if declaration == null {
            return false
        }
        facts := emit.Context.RequiredScope().Facts
        current: ColumnarStructDef? = null
        if !ColumnarSourceDefinitionResolver.TryResolveStruct(ownerType, facts.StructDefinitions, out current) || current == null {
            return false
        }
        currentType := ownerType
        while current != null {
            for overloads in current.MethodOverloads.Values {
                for candidate in overloads {
                    if candidate.SourceLine == declaration.Line && candidate.SourceColumn == declaration.Column {
                        method = BindSourceMethodToConstructedOwner(currentType, current.Builder, candidate.Builder)
                        return method != null
                    }
                }
            }
            next := current.BaseDef
            if next == null {
                break
            }
            if current.ExactBaseType != null {
                currentType = current.ExactBaseType
            } else {
                currentType = next.Builder
            }
            current = next
        }
        return false
    }

    // Source interface method rows are emitted from ColumnarInterfaceInput and do not carry the
    // concrete source span on ColumnarInstanceMethodDef. The analyzer already selected the exact
    // interface declaration; map that declaration to its emitted slot by the full zero-argument
    // signature and retain the interface MethodBuilder so the await uses callvirt on the slot.
    static func TryResolveSelectedSourceInterfaceMethod(emit: ColumnarMoveNextEmit, ownerType: Type, definition: ColumnarStructDef, declaration: FunctionDeclaration?, selectedReturnInfo: TypeInfo, out method: MethodInfo?): bool {
        method = null
        if emit == null || ownerType == null || definition == null || !definition.IsInterface || declaration == null || declaration.TypeParameters != null && declaration.TypeParameters.Count != 0 || declaration.Parameters.Count != 0 || selectedReturnInfo == null {
            return false
        }
        overloads: List<ColumnarInstanceMethodDef>? = null
        if !definition.MethodOverloads.TryGetValue(declaration.Name, out overloads) || overloads == null {
            return false
        }
        for candidate in overloads {
            genericArity := candidate == null || candidate.Generics == null ? 0 : candidate.Generics.TypeParams.Length
            if candidate == null || candidate.Builder == null || candidate.ParamTypes.Length != 0 || genericArity != 0 || candidate.Builder.IsStatic {
                continue
            }
            // The analyzer retained this exact non-generic source slot. Source interfaces cannot
            // overload methods by return type, and a generic GetResult<T>() is excluded above, so
            // the interface's ordinary zero-argument declaration is the slot selected by binding.
            method = BindSourceMethodToConstructedOwner(ownerType, definition.Builder, candidate.Builder)
            if method != null {
                return true
            }
            return false
        }
        return false
    }

    static func TryResolveSelectedSourcePropertyGetter(ownerType: Type, definition: ColumnarStructDef, selection: AnalyzerMemberSelection, out getter: MethodInfo?): bool {
        getter = null
        if ownerType == null || definition == null || selection == null || selection.Member == null || selection.FilePath == null {
            return false
        }
        current := definition
        currentType := ownerType
        while current != null {
            property: ColumnarPropertyDef? = null
            if current.IsInterface {
                current.Properties.TryGetValue(selection.Member.Name, out property)
                if property != null && property.PropertyType == typeof(bool) {
                    getter = BindSourceMethodToConstructedOwner(currentType, current.Builder, property.Getter)
                    return getter != null
                }
            }
            for candidate in current.Properties.Values {
                if candidate != null && candidate.SourceFilePath != null && string.Equals(Path.GetFullPath(candidate.SourceFilePath), Path.GetFullPath(selection.FilePath), StringComparison.OrdinalIgnoreCase) && candidate.SourceLine == selection.Line && candidate.SourceColumn == selection.Column && candidate.PropertyType == typeof(bool) {
                    property = candidate
                    break
                }
            }
            if property != null {
                getter = BindSourceMethodToConstructedOwner(currentType, current.Builder, property.Getter)
                return getter != null
            }
            next := current.BaseDef
            if next == null {
                break
            }
            if current.ExactBaseType != null {
                currentType = current.ExactBaseType
            } else {
                currentType = next.Builder
            }
            current = next
        }
        return false
    }

    static func BindSourceMethodToConstructedOwner(ownerType: Type, ownerDefinition: Type, method: MethodInfo): MethodInfo? {
        if ownerType == ownerDefinition || !ownerType.IsGenericType || ownerType.IsGenericTypeDefinition || !RuntimeTypeShapeFacts.ContainsBuilderBoundType(ownerType) {
            return method
        }
        try {
            return TypeBuilder.GetMethod(ownerType, method)
        } catch failure: ArgumentException {
            return null
        } catch failure: InvalidOperationException {
            return null
        }
    }

    static func TryResolveAwaitPatternType(emit: ColumnarMoveNextEmit, typeInfo: TypeInfo, out runtimeType: Type): bool {
        runtimeType = null
        if typeInfo == null {
            return false
        }
        // A REFLECTED TYPE IS THE ANALYZER'S METADATA COPY, and emission closes generics over the
        // runtime's own types (`int` is always the runtime's). `await` of a `ValueTask<List<int>>`
        // closed `List<>` from the metadata universe over the runtime's `int` and failed, so the
        // awaited value had no type. The runtime copy is used whenever one is loaded.
        reflected := typeInfo as ReflectionTypeInfo
        if reflected != null {
            metadataType := reflected.Type
            if metadataType == null {
                return false
            }
            loadedType: Type? = null
            if TryResolveAwaitPatternRuntimeType(metadataType, out loadedType) && loadedType != null {
                runtimeType = loadedType
                return true
            }
            runtimeType = metadataType
            return true
        }
        if typeInfo is SimpleTypeInfo && emit.Context.TypeParameters != null && emit.Context.TypeParameters.TryGetValue(typeInfo.ToString(), out runtimeType) {
            return runtimeType != null
        }
        builtInRuntimeType := AnalyzerWellKnownTypeFacts.BuiltInRuntimeClrType(typeInfo)
        if builtInRuntimeType != null {
            runtimeType = builtInRuntimeType
            return true
        }

        facts := emit.Context.RequiredScope().Facts
        constructed := typeInfo as GenericTypeInfo
        if constructed != null {
            let genericDefinition: Type = null
            definitionInfo := constructed.GenericDefinition
            if definitionInfo == null || !TryResolveAwaitPatternType(emit, definitionInfo, out genericDefinition) || genericDefinition == null || !genericDefinition.IsGenericTypeDefinition {
                return false
            }
            arguments := new Type[constructed.TypeArguments.Count]
            index := 0
            while index < arguments.Length {
                resolvedArgument: Type = null
                if !TryResolveAwaitPatternType(emit, constructed.TypeArguments[index], out resolvedArgument) || resolvedArgument == null {
                    return false
                }
                arguments[index] = resolvedArgument
                index += 1
            }
            try {
                runtimeType = genericDefinition.MakeGenericType(arguments)
                return runtimeType != null
            } catch failure: ArgumentException {
                runtimeType = null
                return false
            }
        }

        name := typeInfo.ToString()
        if facts.ExactSourceTypes.TryGetValue(name, out runtimeType) && runtimeType != null {
            return true
        }
        for definition in facts.StructDefinitions {
            if definition.DeclaredTypeName == name {
                runtimeType = definition.Builder
                return true
            }
        }
        return false
    }

    static func AwaitPatternReturnType(owner: Type, method: MethodInfo): Type {
        if owner.IsGenericType && !owner.IsGenericTypeDefinition && RuntimeTypeShapeFacts.ContainsBuilderBoundType(owner) {
            definition := owner.GetGenericTypeDefinition()
            definitionParameters := definition.GetGenericArguments()
            ownerArguments := owner.GetGenericArguments()
            substituted: Type = null
            if definitionParameters.Length == ownerArguments.Length && ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(definitionParameters, ownerArguments, method.ReturnType, out substituted) {
                return substituted
            }
        }
        return method.ReturnType
    }

    // Compiler-synthesized awaits (MoveNextAsync / DisposeAsync) have no written await node for the
    // analyzer handoff. Their return types are reflected Task-like shapes; bind them once through the
    // same Core pattern binder used by written awaits. An instance invocation that binds but returns
    // a non-awaiter must not fall through to an extension method.
    static func TryBindAwaitablePatternForEmit(emit: ColumnarMoveNextEmit, awaitableType: Type, out binding: AwaitablePatternBinding?): bool {
        binding = null
        if awaitableType == null || awaitableType is TypeBuilder || RuntimeTypeShapeFacts.ContainsBuilderBoundType(awaitableType) {
            return false
        }

        hasApplicableInstanceGetAwaiter := false
        if AwaitablePatternBinder.TryBindReflection(awaitableType, out binding, out hasApplicableInstanceGetAwaiter) {
            return binding != null
        }
        if hasApplicableInstanceGetAwaiter {
            return false
        }
        return TryBindReflectionGetAwaiterExtension(emit, awaitableType, out binding)
    }

    static func TryBindReflectionGetAwaiterExtension(emit: ColumnarMoveNextEmit, awaitableType: Type, out binding: AwaitablePatternBinding?): bool {
        binding = null
        scope := ColumnarBindingScopeFacts.Of(emit.Context.Nodes)
        if scope == null {
            return false
        }
        selection := ColumnarExtensionMethodSelection.None()
        if !scope.TryResolveExtensionMethod(awaitableType, "GetAwaiter", new Type[](0), ColumnarDirectCallArgumentFacts.Empty(0), out selection) || selection == null || !selection.IsSelected || selection.Method == null {
            return false
        }
        return AwaitablePatternBinder.TryBindReflectionGetAwaiterExtension(awaitableType, selection.Method, out binding)
    }

    static func IsAwaitPatternValueType(emit: ColumnarMoveNextEmit, candidate: Type): bool {
        let sourceDefinition: ColumnarStructDef? = null
        if ColumnarSourceDefinitionResolver.TryResolveStruct(candidate, emit.Context.RequiredScope().Facts.StructDefinitions, out sourceDefinition) && sourceDefinition != null {
            return !sourceDefinition.IsReference
        }
        if candidate is TypeBuilder {
            return RuntimeTypeShapeFacts.IsEnumType(candidate) || candidate.BaseType == typeof(ValueType)
        }
        return candidate.IsValueType
    }

    static func AsyncBuilderAwaitMethod(context: ColumnarIteratorEmitContext, builderType: Type, awaiterType: Type, stateMachineType: Type, useUnsafe: bool): MethodInfo {
        if context.AsyncBuilderBridges != null {
            bridge := useUnsafe ? context.AsyncBuilderBridges.AwaitUnsafeOnCompleted : context.AsyncBuilderBridges.AwaitOnCompleted
            resultType := context.AsyncResultType
            if resultType == null {
                throw new InvalidOperationException("An async task builder bridge requires a result type.")
            }
            return bridge.MakeGenericMethod([resultType, awaiterType, stateMachineType])
        }
        name := useUnsafe ? "AwaitUnsafeOnCompleted" : "AwaitOnCompleted"
        for candidate in builderType.GetMethods(BindingFlags.Instance | BindingFlags.Public) {
            if IsExactAsyncBuilderAwaitMethod(candidate, name, useUnsafe) {
                arguments := new Type[](2)
                arguments[0] = awaiterType
                arguments[1] = stateMachineType
                closed := candidate.MakeGenericMethod(arguments)
                // The definition was selected only after validating its two by-ref parameters
                // against the corresponding method type parameters and their exact interface
                // constraints. MakeGenericMethod substitutes those two arguments by definition;
                // comparing the closed TypeBuilder parameter objects with `==` is not reliable
                // while the async machine is still being emitted.
                if closed != null {
                    return closed
                }
            }
        }
        throw new InvalidOperationException("The async builder '" + builderType.FullName + "' has no " + name + "<TAwaiter,TStateMachine> method.")
    }

    static func IsExactAsyncBuilderAwaitMethod(candidate: MethodInfo, name: string, useUnsafe: bool): bool {
        if candidate == null || candidate.Name != name || candidate.IsStatic || !candidate.IsPublic || !candidate.IsGenericMethodDefinition || candidate.ReturnType != typeof(void) {
            return false
        }
        genericParameters := candidate.GetGenericArguments()
        parameters := candidate.GetParameters()
        if genericParameters.Length != 2 || parameters.Length != 2 || !parameters[0].ParameterType.IsByRef || !parameters[1].ParameterType.IsByRef || parameters[0].ParameterType.GetElementType() != genericParameters[0] || parameters[1].ParameterType.GetElementType() != genericParameters[1] {
            return false
        }
        if genericParameters[0].GenericParameterAttributes != GenericParameterAttributes.None || genericParameters[1].GenericParameterAttributes != GenericParameterAttributes.None {
            return false
        }
        expectedAwaiterConstraint := useUnsafe ? typeof(System.Runtime.CompilerServices.ICriticalNotifyCompletion) : typeof(System.Runtime.CompilerServices.INotifyCompletion)
        awaiterConstraints := genericParameters[0].GetGenericParameterConstraints()
        stateMachineConstraints := genericParameters[1].GetGenericParameterConstraints()
        return awaiterConstraints.Length == 1 && awaiterConstraints[0] == expectedAwaiterConstraint && stateMachineConstraints.Length == 1 && stateMachineConstraints[0] == typeof(System.Runtime.CompilerServices.IAsyncStateMachine)
    }

    static func AsyncBuilderSetExceptionMethod(context: ColumnarIteratorEmitContext): MethodInfo {
        if context.AsyncBuilderBridges != null {
            resultType := context.AsyncResultType
            if resultType == null {
                throw new InvalidOperationException("An async task builder bridge requires a result type.")
            }
            return context.AsyncBuilderBridges.SetException.MakeGenericMethod([resultType])
        }
        builderType := context.FieldForName("<>t__builder").FieldType
        method := builderType.GetMethod("SetException", [ExceptionRuntimeType()])
        if method == null {
            throw new InvalidOperationException("The async builder '" + builderType.FullName + "' has no SetException(Exception) method.")
        }
        return method
    }

    static func AsyncBuilderSetResultMethod(context: ColumnarIteratorEmitContext, builderType: Type, resultType: Type?): MethodInfo {
        if context.AsyncBuilderBridges != null {
            asyncResultType := context.AsyncResultType
            if asyncResultType == null {
                throw new InvalidOperationException("An async task builder bridge requires a result type.")
            }
            return context.AsyncBuilderBridges.SetResult.MakeGenericMethod([asyncResultType])
        }
        method: MethodInfo? = null
        if resultType == null || ColumnarCodePlanExecutor.IsVoidType(resultType) {
            method = builderType.GetMethod("SetResult", System.Type.EmptyTypes)
        } else {
            method = builderType.GetMethod("SetResult", [resultType])
        }
        if method == null {
            throw new InvalidOperationException("The async builder '" + builderType.FullName + "' has no matching SetResult method.")
        }
        return method
    }

    // A public instance method taking exactly one `System.Action`.
    static func ActionMethodOrNull(owner: Type, name: string): MethodInfo? {
        if owner == null || owner.IsGenericParameter {
            return null
        }
        actionType := typeof(Action)
        parameters := new Type[](1)
        parameters[0] = actionType
        if owner.IsGenericType && !owner.IsGenericTypeDefinition && RuntimeTypeShapeFacts.ContainsBuilderBoundType(owner) {
            definition := owner.GetGenericTypeDefinition()
            definitionMethod := definition.GetMethod(name, BindingFlags.Public | BindingFlags.Instance, null, parameters, null)
            if definitionMethod == null {
                return null
            }
            return TypeBuilder.GetMethod(owner, definitionMethod)
        }
        return owner.GetMethod(name, BindingFlags.Public | BindingFlags.Instance, null, parameters, null)
    }

    static func EmitPostfixStep(emit: ColumnarMoveNextEmit, node: int, keepValue: bool) {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        target := nodes.Child(node, 0)
        if nodes.Kind(target) == ColumnarExpressionNodeKind.IndexAccessExpression {
            op := nodes.Text(source, node) == "++" ? "+" : "-"
            if !ColumnarStoreTargetPlanner.TryAppendIndexStep(nodes, source, target, op, keepValue, emit.Context.RequiredScope().Bindings, emit.Plan) {
                emit.Context.Decline("emit.iterator.unsupported-shape", "the indexed postfix target must be writable and have type int")
            }
            return
        }
        name := nodes.Text(source, nodes.Child(node, 0))
        if emit.Context.NamesEnclosingMember(nodes.Child(node, 0), name) {
            EmitEnclosingMemberPostfixStep(emit, node, name, keepValue)
            return
        }
        scopeBindings := emit.Context.RequiredScope().Bindings
        if scopeBindings.PlanLocals.ContainsKey(name) {
            planLocal := scopeBindings.PlanLocals[name]
            localIndex := planLocal.Item1
            localType := planLocal.Item2
            if localType != typeof(int) {
                emit.Context.Decline("emit.iterator.unsupported-shape", "a postfix step over stack local '" + name + "' of type '" + localType.Name + "' is not yet lowered in an iterator body")
                return
            }
            if keepValue {
                emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), localIndex)
            }
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), localIndex)
            EmitInt(emit, 1)
            emit.Plan.AppendInstructionWithoutOperand((short)(nodes.Text(source, node) == "++" ? ColumnarCodePlanContract.Add() : ColumnarCodePlanContract.Sub()))
            emit.Plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), localIndex)
            return
        }
        if !emit.Context.HasHoistedField(name) {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a postfix step of '" + name + "' is not a hoisted binding in an iterator body")
            return
        }
        fieldType := emit.Context.FieldForName(name).FieldType
        if fieldType != typeof(int) {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a postfix step over '" + name + "' of type '" + fieldType.Name + "' is not yet lowered in an iterator body")
            return
        }
        if emit.Context.IsLoopCaptured(name) {
            boxField: FieldInfo? = null
            if !emit.Context.TryEnsureLoopCaptureBox(name, fieldType, out boxField) || boxField == null {
                return
            }
            boxPool := emit.Plan.AddField(boxField)
            valuePool := emit.Plan.AddField(StrongBoxValueField(boxField.FieldType))
            if keepValue {
                LoadThis(emit)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
                emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), valuePool)
            }
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), boxPool)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), valuePool)
            EmitInt(emit, 1)
            emit.Plan.AppendInstructionWithoutOperand((short)(nodes.Text(source, node) == "++" ? ColumnarCodePlanContract.Add() : ColumnarCodePlanContract.Sub()))
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), valuePool)
            return
        }
        fieldPool := FieldPool(emit, name)
        if keepValue {
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
        }
        LoadThis(emit)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), fieldPool)
        EmitInt(emit, 1)
        if nodes.Text(source, node) == "++" {
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Add())
        } else {
            emit.Plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Sub())
        }
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), fieldPool)
    }

    // `member++` / `member--` FROM AN INSTANCE GENERATOR: the same read-step-store the hoisted form
    // performs, through the captured receiver — `ldarg.0; ldfld <>__this` in front of each field access.
    static func EmitEnclosingMemberPostfixStep(emit: ColumnarMoveNextEmit, node: int, name: string, keepValue: bool) {
        nodes := emit.Context.Nodes
        source := emit.Context.Source
        memberIndex := emit.Context.EnclosingFieldIndex(name)
        if memberIndex < 0 || !emit.Context.HasHoistedField("<>__this") {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a postfix step of 'this." + name + "' is not a field step in an iterator body")
            return
        }
        memberField := emit.Context.EnclosingFields[memberIndex]
        if memberField.FieldType != typeof(int) {
            emit.Context.Decline("emit.iterator.unsupported-shape", "a postfix step over '" + name + "' of type '" + memberField.FieldType.Name + "' is not yet lowered in an iterator body")
            return
        }
        if memberField.IsInitOnly || memberField.IsLiteral {
            emit.Context.Decline("emit.iterator.unsupported-shape", "'" + name + "' is read-only and cannot be assigned")
            return
        }
        receiverPool := FieldPool(emit, "<>__this")
        memberPool := emit.Plan.AddField(memberField)
        if keepValue {
            LoadThis(emit)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), receiverPool)
            emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), memberPool)
        }
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), receiverPool)
        LoadThis(emit)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), receiverPool)
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), memberPool)
        EmitInt(emit, 1)
        emit.Plan.AppendInstructionWithoutOperand((short)(nodes.Text(source, node) == "++" ? ColumnarCodePlanContract.Add() : ColumnarCodePlanContract.Sub()))
        emit.Plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), memberPool)
    }
}
