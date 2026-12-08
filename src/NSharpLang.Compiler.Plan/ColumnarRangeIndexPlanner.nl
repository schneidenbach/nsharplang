namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit
import NSharpLang.Compiler


// Callback-free owner for System.Index/System.Range construction and Index/Range reads over
// strings and SZ arrays. Every accepted child is represented by its own schema-v3 fragment;
// failure rolls the complete candidate back to an empty, NotOwned plan.
class ColumnarRangeIndexPlanner {

    // Production-facing seam: the mechanical host passes only its existing live fact collections.
    // N# gates syntax/type shape before allocating bindings or resolving any reflection handle.
    static func TryEmitFromFacts(nodes: ColumnarNodeTable, source: string, node: int, parameterOrdinals: Dictionary<string, int>, parameterTypes: Dictionary<string, Type>, locals: Dictionary<string, LocalBuilder>, enums: Dictionary<string, ColumnarEnumDef>, liftedLocals: Dictionary<string, (Box: LocalBuilder, ValueType: Type)>, boxedCaptures: Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>?, currentInstance: ColumnarStructDef?, enclosingTypeDefinition: ColumnarStructDef?, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>, sourceUnionDefinitions: IEnumerable<ColumnarUnionDef>, tupleNames: Dictionary<string, string[]>, labeledTypes: Dictionary<string, string>, enclosingNames: IEnumerable<string>, siblingNames: IEnumerable<string>, visibleLocalFunctionNames: IEnumerable<string>, plan: ColumnarCodePlan, il: ILGenerator, out nsharpOwned: bool, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        typeParameters := new Dictionary<string, Type>(StringComparer.Ordinal)
        return TryEmitFromFacts(nodes, source, node, parameterOrdinals, parameterTypes, locals, enums, liftedLocals, boxedCaptures, currentInstance, enclosingTypeDefinition, sourceTypeDefinitions, sourceUnionDefinitions, tupleNames, labeledTypes, enclosingNames, siblingNames, visibleLocalFunctionNames, typeParameters, new Dictionary<string, Type>(StringComparer.Ordinal), false, new Dictionary<string, ColumnarSiblingCallFacts>(StringComparer.Ordinal), plan, il, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType, null, null, null)
    }

    static func TryEmitFromFacts(nodes: ColumnarNodeTable, source: string, node: int, parameterOrdinals: Dictionary<string, int>, parameterTypes: Dictionary<string, Type>, locals: Dictionary<string, LocalBuilder>, enums: Dictionary<string, ColumnarEnumDef>, liftedLocals: Dictionary<string, (Box: LocalBuilder, ValueType: Type)>, boxedCaptures: Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>?, currentInstance: ColumnarStructDef?, enclosingTypeDefinition: ColumnarStructDef?, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>, sourceUnionDefinitions: IEnumerable<ColumnarUnionDef>, tupleNames: Dictionary<string, string[]>, labeledTypes: Dictionary<string, string>, enclosingNames: IEnumerable<string>, siblingNames: IEnumerable<string>, visibleLocalFunctionNames: IEnumerable<string>, typeParameters: Dictionary<string, Type>, exactSourceTypes: Dictionary<string, Type>, overflowCheckingEnabled: bool, siblingCallables: Dictionary<string, ColumnarSiblingCallFacts>, plan: ColumnarCodePlan, il: ILGenerator, out nsharpOwned: bool, out legacyWholeSubtreePlanning: bool, out resultType: Type, structuralTypeReferences: ColumnarStructuralTypeReferenceTable? = null, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger? = null, indexedTupleNames: Dictionary<LocalBuilder, string[]>? = null): bool {
        ValidateFacadeRootInputs(nodes, source, node, plan)
        nsharpOwned = false
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        if !FacadeRootMayNeedFacts(nodes, source, node) {
            plan.PrepareV3()
            return false
        }

        bindings := ColumnarFragmentBindings.FromRawFacts(parameterOrdinals, parameterTypes, locals, enums, liftedLocals, boxedCaptures, currentInstance, sourceTypeDefinitions, sourceUnionDefinitions, tupleNames, labeledTypes, enclosingNames, siblingNames, visibleLocalFunctionNames, typeParameters, structuralTypeReferences)
        bindings.IndexedTupleNames = indexedTupleNames
        bindings.ExactSourceTypes = exactSourceTypes
        bindings.OverflowCheckingEnabled = overflowCheckingEnabled
        if siblingCallables != null {
            bindings.SiblingCallables = siblingCallables
        }

        bindings.SetEnclosingTypeDefinition(enclosingTypeDefinition)
        if ColumnarConstructionPlanner.MayPlanRoot(nodes, node) {
            return ColumnarConstructionPlanner.TryEmit(nodes, source, node, bindings, plan, il, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType, modifiedMemberReferences)
        }
        if ColumnarDirectCallPlanner.MayPlanRoot(nodes, node) {
            return ColumnarDirectCallPlanner.TryEmit(nodes, source, node, bindings, plan, il, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType, modifiedMemberReferences)
        }
        if ColumnarPrimitiveBinaryPlanner.MayPlanRoot(nodes, source, node) {
            handles := ColumnarRangeIndexHandles.Resolve()
            return ColumnarPrimitiveBinaryPlanner.TryEmitRoot(nodes, source, node, bindings, handles, plan, il, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType)
        }
        if ColumnarConditionalPlanner.MayPlanRoot(nodes, source, node) {
            handles := ColumnarRangeIndexHandles.Resolve()
            return ColumnarConditionalPlanner.TryEmitRoot(nodes, source, node, bindings, handles, plan, il, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType)
        }

        if ColumnarTypeOfPlanner.MayPlanRoot(nodes, node) {
            nsharpOwned = true
            return ColumnarTypeOfPlanner.TryEmit(nodes, source, node, bindings, plan, il, out resultType)
        }

        if ColumnarThisExpressionPlanner.MayPlanRoot(nodes, node) {
            nsharpOwned = true
            return ColumnarThisExpressionPlanner.TryEmit(nodes, source, node, bindings, plan, il, out resultType)
        }

        if ColumnarBoundIdentifierPlanner.MayPlanRoot(nodes, node) {
            nsharpOwned = ColumnarBoundIdentifierPlanner.ClaimsRoot(nodes, source, node, bindings)

            return ColumnarBoundIdentifierPlanner.TryEmit(nodes, source, node, bindings, plan, il, out resultType)
        }

        if ColumnarExternalStaticMemberPlanner.MayPlanRoot(nodes, node) {
            if ColumnarExternalStaticMemberPlanner.TryEmit(nodes, source, node, bindings, plan, il, out resultType) {
                return true
            }
        }

        if ColumnarInstanceMemberPlanner.MayPlanRoot(nodes, node) {
            nsharpOwned = ColumnarInstanceMemberPlanner.ClaimsRoot(nodes, source, node, bindings)

            if nsharpOwned {
                return ColumnarInstanceMemberPlanner.TryEmit(nodes, source, node, bindings, plan, il, out resultType)
            }
        }

        if !FacadeRootMayBeOwned(nodes, source, node, bindings) {
            plan.PrepareV3()
            return false
        }

        handles := ColumnarRangeIndexHandles.Resolve()
        return TryEmit(nodes, source, node, bindings, handles, plan, il, out resultType)
    }

    static func TryGetTypeFromFacts(nodes: ColumnarNodeTable, source: string, node: int, parameterOrdinals: Dictionary<string, int>, parameterTypes: Dictionary<string, Type>, locals: Dictionary<string, LocalBuilder>, enums: Dictionary<string, ColumnarEnumDef>, liftedLocals: Dictionary<string, (Box: LocalBuilder, ValueType: Type)>, boxedCaptures: Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>?, currentInstance: ColumnarStructDef?, enclosingTypeDefinition: ColumnarStructDef?, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>, sourceUnionDefinitions: IEnumerable<ColumnarUnionDef>, tupleNames: Dictionary<string, string[]>, labeledTypes: Dictionary<string, string>, enclosingNames: IEnumerable<string>, siblingNames: IEnumerable<string>, visibleLocalFunctionNames: IEnumerable<string>, plan: ColumnarCodePlan, out nsharpOwned: bool, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        typeParameters := new Dictionary<string, Type>(StringComparer.Ordinal)
        return TryGetTypeFromFacts(nodes, source, node, parameterOrdinals, parameterTypes, locals, enums, liftedLocals, boxedCaptures, currentInstance, enclosingTypeDefinition, sourceTypeDefinitions, sourceUnionDefinitions, tupleNames, labeledTypes, enclosingNames, siblingNames, visibleLocalFunctionNames, typeParameters, new Dictionary<string, Type>(StringComparer.Ordinal), false, new Dictionary<string, ColumnarSiblingCallFacts>(StringComparer.Ordinal), plan, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType, null, null)
    }

    static func TryGetTypeFromFacts(nodes: ColumnarNodeTable, source: string, node: int, parameterOrdinals: Dictionary<string, int>, parameterTypes: Dictionary<string, Type>, locals: Dictionary<string, LocalBuilder>, enums: Dictionary<string, ColumnarEnumDef>, liftedLocals: Dictionary<string, (Box: LocalBuilder, ValueType: Type)>, boxedCaptures: Dictionary<string, (BoxField: FieldInfo, ValueType: Type)>?, currentInstance: ColumnarStructDef?, enclosingTypeDefinition: ColumnarStructDef?, sourceTypeDefinitions: IEnumerable<ColumnarStructDef>, sourceUnionDefinitions: IEnumerable<ColumnarUnionDef>, tupleNames: Dictionary<string, string[]>, labeledTypes: Dictionary<string, string>, enclosingNames: IEnumerable<string>, siblingNames: IEnumerable<string>, visibleLocalFunctionNames: IEnumerable<string>, typeParameters: Dictionary<string, Type>, exactSourceTypes: Dictionary<string, Type>, overflowCheckingEnabled: bool, siblingCallables: Dictionary<string, ColumnarSiblingCallFacts>, plan: ColumnarCodePlan, out nsharpOwned: bool, out legacyWholeSubtreePlanning: bool, out resultType: Type, structuralTypeReferences: ColumnarStructuralTypeReferenceTable? = null, indexedTupleNames: Dictionary<LocalBuilder, string[]>? = null): bool {
        ValidateFacadeRootInputs(nodes, source, node, plan)
        nsharpOwned = false
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        if !FacadeRootMayNeedFacts(nodes, source, node) {
            plan.PrepareV3()
            return false
        }

        bindings := ColumnarFragmentBindings.FromRawFacts(parameterOrdinals, parameterTypes, locals, enums, liftedLocals, boxedCaptures, currentInstance, sourceTypeDefinitions, sourceUnionDefinitions, tupleNames, labeledTypes, enclosingNames, siblingNames, visibleLocalFunctionNames, typeParameters, structuralTypeReferences)
        bindings.IndexedTupleNames = indexedTupleNames
        bindings.ExactSourceTypes = exactSourceTypes
        bindings.OverflowCheckingEnabled = overflowCheckingEnabled
        if siblingCallables != null {
            bindings.SiblingCallables = siblingCallables
        }

        bindings.SetEnclosingTypeDefinition(enclosingTypeDefinition)
        if ColumnarConstructionPlanner.MayPlanRoot(nodes, node) {
            return ColumnarConstructionPlanner.TryGetType(nodes, source, node, bindings, plan, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType)
        }
        if ColumnarDirectCallPlanner.MayPlanRoot(nodes, node) {
            return ColumnarDirectCallPlanner.TryGetType(nodes, source, node, bindings, plan, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType)
        }
        if ColumnarPrimitiveBinaryPlanner.MayPlanRoot(nodes, source, node) {
            handles := ColumnarRangeIndexHandles.Resolve()
            return ColumnarPrimitiveBinaryPlanner.TryGetTypeRoot(nodes, source, node, bindings, handles, plan, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType)
        }
        if ColumnarConditionalPlanner.MayPlanRoot(nodes, source, node) {
            handles := ColumnarRangeIndexHandles.Resolve()
            return ColumnarConditionalPlanner.TryGetTypeRoot(nodes, source, node, bindings, handles, plan, out nsharpOwned, out legacyWholeSubtreePlanning, out resultType)
        }

        if ColumnarTypeOfPlanner.MayPlanRoot(nodes, node) {
            nsharpOwned = true
            return ColumnarTypeOfPlanner.TryGetType(nodes, source, node, bindings, plan, out resultType)
        }

        if ColumnarThisExpressionPlanner.MayPlanRoot(nodes, node) {
            nsharpOwned = true
            return ColumnarThisExpressionPlanner.TryGetType(nodes, source, node, bindings, plan, out resultType)
        }

        if ColumnarBoundIdentifierPlanner.MayPlanRoot(nodes, node) {
            nsharpOwned = ColumnarBoundIdentifierPlanner.ClaimsRoot(nodes, source, node, bindings)

            return ColumnarBoundIdentifierPlanner.TryGetType(nodes, source, node, bindings, plan, out resultType)
        }

        if ColumnarExternalStaticMemberPlanner.MayPlanRoot(nodes, node) {
            if ColumnarExternalStaticMemberPlanner.TryGetType(nodes, source, node, bindings, plan, out resultType) {
                return true
            }
        }

        if ColumnarInstanceMemberPlanner.MayPlanRoot(nodes, node) {
            nsharpOwned = ColumnarInstanceMemberPlanner.ClaimsRoot(nodes, source, node, bindings)

            if nsharpOwned {
                return ColumnarInstanceMemberPlanner.TryGetType(nodes, source, node, bindings, plan, out resultType)
            }
        }

        if !FacadeRootMayBeOwned(nodes, source, node, bindings) {
            plan.PrepareV3()
            return false
        }

        handles := ColumnarRangeIndexHandles.Resolve()
        return TryGetType(nodes, source, node, bindings, handles, plan, out resultType)
    }

    static func TryEmit(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, il: ILGenerator, out resultType: Type): bool {
        if Plan(nodes, source, node, bindings, handles, plan) != ColumnarFragmentPlanStatus.Planned {
            resultType = typeof(int)
            return false
        }

        ColumnarCodePlanExecutor.Execute(plan, il)
        resultType = ColumnarPlannerSupport.RequiredResultType(plan, "range/index expression")
        return true
    }

    static func TryGetType(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, out resultType: Type): bool {
        if Plan(nodes, source, node, bindings, handles, plan) != ColumnarFragmentPlanStatus.Planned {
            resultType = typeof(int)
            return false
        }

        resultType = ColumnarPlannerSupport.RequiredResultType(plan, "range/index expression")
        return true
    }

    static func Plan(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan): ColumnarFragmentPlanStatus {
        if nodes == null || source == null || bindings == null || handles == null || plan == null {
            throw new InvalidOperationException("Range/index planning inputs cannot be null.")
        }

        if node < 0 || node >= nodes.Kinds.Length {
            throw new InvalidOperationException("Range/index planning received an invalid root node index.")
        }

        plan.PrepareV3()
        candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if candidate < 0 || !IsRootCandidate(nodes, source, candidate) {
            return plan.Status
        }

        checkpoint := plan.CreateCheckpoint()
        try {
            resultType := typeof(int)
            if !TryAppendPlannableValue(nodes, source, candidate, bindings, handles, plan, -1, 0, out resultType) || !RootResultMatches(nodes, source, candidate, resultType) {
                plan.Rollback(checkpoint)
                return plan.Status
            }

            plan.CompleteV3(resultType)
            return plan.Status
        } catch ex: Exception {
            plan.Rollback(checkpoint)
            throw
        }
    }

    static func ValidateFacadeRootInputs(nodes: ColumnarNodeTable, source: string, node: int, plan: ColumnarCodePlan) {
        if nodes == null || source == null || plan == null {
            throw new InvalidOperationException("Range/index raw planning inputs cannot be null.")
        }

        if node < 0 || node >= nodes.Kinds.Length {
            throw new InvalidOperationException("Range/index raw planning received an invalid root node index.")
        }
    }

    static func FacadeRootMayNeedFacts(nodes: ColumnarNodeTable, source: string, node: int): bool {
        node = ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        if ColumnarConditionalPlanner.MayPlanRoot(nodes, source, node) {
            return true
        }

        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.NewExpression || kind == ColumnarExpressionNodeKind.ObjectInitializerExpression || kind == ColumnarExpressionNodeKind.ArrayLiteralExpression {
            return true
        }
        if kind == ColumnarExpressionNodeKind.CallExpression {
            return true
        }

        if kind == ColumnarExpressionNodeKind.RangeExpression {
            return true
        }

        if kind == ColumnarExpressionNodeKind.UnaryExpression {
            return nodes.ChildCount(node) == 1 && (nodes.Text(source, node) == "^" || ColumnarConditionalPlanner.IsBooleanNot(nodes, source, node))
        }

        if kind == ColumnarExpressionNodeKind.MemberAccessExpression {
            return true
        }

        if kind == ColumnarExpressionNodeKind.TypeOfExpression || kind == ColumnarExpressionNodeKind.ThisExpression {
            return true
        }

        if kind == ColumnarExpressionNodeKind.IdentifierExpression || kind == ColumnarExpressionNodeKind.BaseMemberExpression {
            return true
        }

        if kind == ColumnarExpressionNodeKind.BinaryExpression {
            return ColumnarPrimitiveBinaryPlanner.MayPlanRoot(nodes, source, node)
        }

        if kind != ColumnarExpressionNodeKind.IndexAccessExpression || nodes.ChildCount(node) != 2 {
            return false
        }

        return FacadeSelectorMayNeedFacts(nodes, source, nodes.Child(node, 1), 0)
    }

    static func FacadeSelectorMayNeedFacts(nodes: ColumnarNodeTable, source: string, node: int, depth: int): bool {
        if depth > NestingLimits.DescentCeiling {
            return false
        }

        node = ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.RangeExpression {
            return true
        }

        if kind == ColumnarExpressionNodeKind.UnaryExpression {
            return nodes.ChildCount(node) == 1 && nodes.Text(source, node) == "^"
        }

        if kind == ColumnarExpressionNodeKind.IdentifierExpression {
            return nodes.ChildCount(node) == 0
        }

        if kind == ColumnarExpressionNodeKind.MemberAccessExpression {
            return nodes.ChildCount(node) == 1
        }

        if kind == ColumnarExpressionNodeKind.TernaryExpression && nodes.ChildCount(node) == 3 {
            return FacadeSelectorMayNeedFacts(nodes, source, nodes.Child(node, 1), depth + 1) && FacadeSelectorMayNeedFacts(nodes, source, nodes.Child(node, 2), depth + 1)
        }

        return false
    }

    static func FacadeRootMayBeOwned(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings): bool {
        node = ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.RangeExpression {
            return true
        }

        if kind == ColumnarExpressionNodeKind.UnaryExpression {
            return nodes.ChildCount(node) == 1 && nodes.Text(source, node) == "^"
        }

        if kind != ColumnarExpressionNodeKind.IndexAccessExpression || nodes.ChildCount(node) != 2 {
            return false
        }

        return FacadeSelectorMayProduceIndexOrRange(nodes, source, nodes.Child(node, 1), bindings, 0)
    }

    static func FacadeSelectorMayProduceIndexOrRange(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, depth: int): bool {
        if depth > NestingLimits.DescentCeiling {
            return false
        }

        node = ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.RangeExpression {
            return true
        }

        if kind == ColumnarExpressionNodeKind.UnaryExpression {
            return nodes.ChildCount(node) == 1 && nodes.Text(source, node) == "^"
        }

        if kind == ColumnarExpressionNodeKind.IdentifierExpression {
            resultType := typeof(int)
            return ColumnarBoundIdentifierPlanner.TryGetBoundType(nodes, source, node, bindings, out resultType) && (resultType == typeof(Index) || resultType == typeof(Range))
        }

        if kind == ColumnarExpressionNodeKind.MemberAccessExpression && nodes.ChildCount(node) == 1 {
            // 015-B8 — the FOURTH type-discovery scratch, which the B8 brief's census of three did not
            // name. It never prepares its own plan (`ColumnarInstanceMemberPlanner.Plan` does), so it too
            // arms the mirror at construction. Inert at this tip and armed for the same reason as the
            // other two inert sites.
            memberPlan := new ColumnarCodePlan()
            memberPlan.EnablePlanLocalMirror(bindings.PlanLocalMirrorTypes())
            memberType := typeof(int)
            return ColumnarInstanceMemberPlanner.ClaimsRoot(nodes, source, node, bindings) && ColumnarInstanceMemberPlanner.TryGetType(nodes, source, node, bindings, memberPlan, out memberType) && (memberType == typeof(Index) || memberType == typeof(Range))
        }

        if kind == ColumnarExpressionNodeKind.TernaryExpression && nodes.ChildCount(node) == 3 {
            return FacadeSelectorMayProduceIndexOrRange(nodes, source, nodes.Child(node, 1), bindings, depth + 1) && FacadeSelectorMayProduceIndexOrRange(nodes, source, nodes.Child(node, 2), bindings, depth + 1)
        }

        return false
    }

    static func IsRootCandidate(nodes: ColumnarNodeTable, source: string, node: int): bool {
        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.RangeExpression || kind == ColumnarExpressionNodeKind.IndexAccessExpression {
            return true
        }

        return kind == ColumnarExpressionNodeKind.UnaryExpression && nodes.ChildCount(node) == 1 && nodes.Text(source, node) == "^"
    }

    static func RootResultMatches(nodes: ColumnarNodeTable, source: string, node: int, resultType: Type): bool {
        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.UnaryExpression && nodes.Text(source, node) == "^" {
            return resultType == typeof(Index)
        }

        if kind == ColumnarExpressionNodeKind.RangeExpression {
            return resultType == typeof(Range)
        }

        return kind == ColumnarExpressionNodeKind.IndexAccessExpression
    }

    // THE INHERITED VALUE SURFACE (015-B10).
    //
    // This owner has TWO named value surfaces — the PLAIN one and the one that also admits a primitive
    // binary — and a caller picks whichever its own position allows. The surface is a property of the
    // POSITION the whole expression occupies, so every value this owner appends INSIDE an expression it
    // is already planning inherits it: an index receiver and selector, a numeric cast's operand, a `^`
    // operand, and both range endpoints. Until `015-B10` all six of those appends were hard-coded to the
    // plain surface, so `Callee(arr[s.Length - 4])` declined inside an index the owner otherwise claimed
    // while `Callee(arr[0])` did not — the same shape of gap `015-B9` removed twice in the call owner
    // (an argument surface narrower than the construction owner's; a type side narrower than its own
    // append side), in the one owner that slice left alone.
    //
    // `Plan`'s TRUE ROOT (`:200`) is the one append that stays PLAIN, and that is not an oversight: a
    // root has no enclosing position to inherit from, exactly as it has no parent fragment to point at.
    static func TryAppendPlannableValue(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, out resultType: Type): bool {
        nestedOwnership := ColumnarDirectCallOwnership.NotOwned
        return TryAppendPlannableValue(nodes, source, node, bindings, handles, plan, parentFragment, depth, out resultType, out nestedOwnership)
    }

    static func TryAppendPlannableValue(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        return TryAppendPlannableValueCore(nodes, source, node, bindings, handles, plan, parentFragment, depth, false, out resultType, out nestedOwnership)
    }

    static func TryAppendConstructionValue(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, out resultType: Type): bool {
        nestedOwnership := ColumnarDirectCallOwnership.NotOwned
        return TryAppendConstructionValue(nodes, source, node, bindings, handles, plan, parentFragment, depth, out resultType, out nestedOwnership)
    }

    static func TryAppendConstructionValue(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        return TryAppendPlannableValueCore(nodes, source, node, bindings, handles, plan, parentFragment, depth, true, out resultType, out nestedOwnership)
    }

    static func TryAppendPlannableValueCore(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, allowPrimitiveBinary: bool, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        resultType = typeof(int)
        nestedOwnership = ColumnarDirectCallOwnership.NotOwned
        if depth > NestingLimits.DescentCeiling {
            return false
        }

        // INSIDE A TYPE-DISCOVERY SCRATCH, A NESTED VALUE ALREADY TYPED UNDER THE SAME INPUTS IS NOT
        // APPENDED AGAIN. The scratch types a receiver or an argument only after the same binding set
        // typed that value's own receiver or argument, and appending the whole subtree here repeated
        // that work at every enclosing level: one scratch per link, each as long as the chain below it
        // (#438, #439). The value is loaded as a typed stand-in instead.
        if parentFragment >= 0 && plan.HasNestedValueFrame() {
            let discovered: ColumnarValueTypeDiscovery? = null
            if ColumnarDirectCallPlanner.TryGetDiscoveredValueType(nodes, source, node, bindings, depth, allowPrimitiveBinary, plan.IsMethodBodySchema(), out discovered) && discovered != null {
                standInNode := ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
                if standInNode >= 0 && standInNode < nodes.Kinds.Length {
                    standInFragment := plan.BeginFragment(parentFragment, nodes.Kind(standInNode), standInNode)
                    plan.AppendTypedStandIn(discovered.ResultType)
                    plan.CompleteFragment(standInFragment, discovered.ResultType)
                    resultType = discovered.ResultType
                    nestedOwnership = discovered.Ownership
                    return true
                }
            }
        }

        node = ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        // `checked(expr)` / `unchecked(expr)` in a VALUE position: the method-body door's
        // `TryAppendCheckedContext`, for every nested position — flip the one overflow flag the
        // arithmetic owner reads, plan the child through this same dispatcher, put the flag back. Like
        // parentheses it adds no rows of its own, so it opens no fragment: a fragment spanning exactly
        // its one child's rows is an invalid payload.
        if nodes.Kind(node) == ColumnarExpressionNodeKind.CheckedContextExpression {
            if nodes.ChildCount(node) != 1 || nodes.ValueStart(node) < 0 || nodes.ValueLengths[node] <= 0 || nodes.ValueStart(node) + nodes.ValueLengths[node] > source.Length {
                return false
            }
            keyword := nodes.Text(source, node)
            if keyword != "checked" && keyword != "unchecked" {
                return false
            }
            previousChecking := bindings.OverflowCheckingEnabled
            bindings.OverflowCheckingEnabled = keyword == "checked"
            try {
                return TryAppendPlannableValueCore(nodes, source, nodes.Child(node, 0), bindings, handles, plan, parentFragment, depth + 1, allowPrimitiveBinary, out resultType, out nestedOwnership)
            } finally {
                bindings.OverflowCheckingEnabled = previousChecking
            }
        }

        checkpoint := plan.CreateCheckpoint()
        kind := nodes.Kind(node)
        fragment := plan.BeginFragment(parentFragment, kind, node)
        planned := false

        if kind == ColumnarExpressionNodeKind.IntLiteralExpression || kind == ColumnarExpressionNodeKind.FloatLiteralExpression || kind == ColumnarExpressionNodeKind.CharLiteralExpression || kind == ColumnarExpressionNodeKind.StringLiteralExpression {
            iteratorEmitter := bindings.IteratorMoveNextEmitter
            if kind == ColumnarExpressionNodeKind.StringLiteralExpression && iteratorEmitter != null {
                literal := ""
                parts := new List<ColumnarInterpolationPart>()
                holeNodes := new ColumnarNodeTable[](0)
                holeSources := new string[](0)
                holeRoots := new int[](0)
                holeSourceOffsets := new int[](0)
                if ColumnarIteratorPlanner.TryParseInterpolatedExpression(nodes, source, node, out literal, out parts, out holeNodes, out holeSources, out holeRoots, out holeSourceOffsets) {
                    if plan.IteratorTypeDiscovery {
                        // This plan is thrown away after call binding. Keep its stack shape and type
                        // without evaluating interpolation holes; the selected live call emits them.
                        resultType = typeof(string)
                        plan.AppendStringInstruction(ColumnarCodePlanContract.Ldstr(), plan.AddString(""))
                        planned = true
                    } else {
                        planned = ColumnarIteratorBodyPlanner.AppendIteratorInterpolatedString(iteratorEmitter, literal, parts, holeNodes, holeSources, holeRoots, holeSourceOffsets, out resultType)
                    }
                } else {
                    planned = ColumnarScalarLiteralPlanner.TryAppendLiteral(nodes, source, node, plan, out resultType)
                }
            } else {
                planned = ColumnarScalarLiteralPlanner.TryAppendLiteral(nodes, source, node, plan, out resultType)
            }
        } else if kind == ColumnarExpressionNodeKind.NameOfExpression {
            planned = ColumnarNameOfPlanner.TryAppendNameOf(nodes, source, node, plan, out resultType)
        } else if kind == ColumnarExpressionNodeKind.TypeOfExpression {
            planned = ColumnarTypeOfPlanner.TryAppendTypeOf(nodes, source, node, bindings, plan, out resultType)
        } else if kind == ColumnarExpressionNodeKind.BoolLiteralExpression {
            planned = TryPlanBooleanLiteral(nodes, source, node, plan, out resultType)
        } else if kind == ColumnarExpressionNodeKind.IdentifierExpression || kind == ColumnarExpressionNodeKind.BaseMemberExpression {
            planned = ColumnarBoundIdentifierPlanner.TryAppend(nodes, source, node, bindings, plan, out resultType)
        } else if kind == ColumnarExpressionNodeKind.ThisExpression {
            planned = ColumnarThisExpressionPlanner.TryAppend(nodes, node, bindings, plan, out resultType)
        } else if kind == ColumnarExpressionNodeKind.MemberAccessExpression {
            planned = TryPlanEnumMember(nodes, source, node, bindings, plan, out resultType)
            if !planned {
                planned = ColumnarExternalStaticMemberPlanner.TryAppendStaticMember(nodes, source, node, bindings, plan, out resultType)
            }

            // A STATIC OF A TYPE THIS COMPILATION DECLARES, asked after the external owner for the
            // same reason the enum arm comes first: the nearer the declaration, the earlier the
            // question. The external owner answers only names its scope resolves to a REFERENCED
            // type, so the two never both claim one receiver.
            if !planned {
                planned = ColumnarSourceStaticMemberPlanner.TryAppendStaticMember(nodes, source, node, bindings, plan, out resultType)
            }

            if !planned {
                planned = ColumnarInstanceMemberPlanner.TryAppend(nodes, source, node, bindings, plan, fragment, allowPrimitiveBinary, out resultType)
            }
        } else if kind == ColumnarExpressionNodeKind.CallExpression {
            ownership := ColumnarDirectCallOwnership.NotOwned
            _legacyWholeSubtreePlanning := false
            planned = ColumnarDirectCallPlanner.TryAppendCall(nodes, source, node, bindings, handles, plan, fragment, depth, out ownership, out _legacyWholeSubtreePlanning, out resultType)

            if !planned && ownership == ColumnarDirectCallOwnership.OwnedRejected {
                nestedOwnership = ColumnarDirectCallOwnership.OwnedRejected
            }
        } else if kind == ColumnarExpressionNodeKind.AwaitExpression && nodes.ChildCount(node) == 1 {
            iteratorEmitter := bindings.IteratorMoveNextEmitter
            if iteratorEmitter != null && !plan.IteratorTypeDiscovery {
                planned = ColumnarIteratorBodyPlanner.AppendAwait(iteratorEmitter, node, out resultType)
            } else if plan.IteratorTypeDiscovery {
                awaitableType := typeof(object)
                planned = TryAppendPlannableValueCore(nodes, source, nodes.Child(node, 0), bindings, handles, plan, fragment, depth + 1, allowPrimitiveBinary, out awaitableType, out nestedOwnership)
                if planned {
                    planned = AppendAwaitTypeDiscoveryResult(nodes, source, node, bindings, plan, awaitableType, out resultType)
                }
            }
        } else if kind == ColumnarExpressionNodeKind.BinaryExpression {
            // Short-circuit `&&`/`||` is a Boolean control-flow form owned by the conditional
            // planner in every value position; the remaining primitive binaries stay gated to the
            // construction-argument surface that admits them.
            if ColumnarConditionalPlanner.IsShortCircuitBinary(nodes, source, node) {
                planned = ColumnarConditionalPlanner.TryPlanShortCircuit(nodes, source, node, bindings, handles, plan, fragment, depth, out resultType, out nestedOwnership)
            } else if ColumnarConditionalPlanner.IsNullCoalesceBinary(nodes, source, node) {
                // `??` IS A BRANCH-MERGE, NOT AN ARITHMETIC BINARY, so it takes the conditional
                // owner's route in every value position exactly as `&&`/`||` do — and for the same
                // reason: its right operand is evaluated only on one of the two paths.
                planned = ColumnarConditionalPlanner.TryPlanNullCoalesce(nodes, source, node, bindings, handles, plan, fragment, depth, out resultType, out nestedOwnership)
            } else if allowPrimitiveBinary {
                planned = ColumnarPrimitiveBinaryPlanner.TryAppend(nodes, source, node, bindings, handles, plan, fragment, depth, out resultType, out nestedOwnership)
            }
        } else if kind == ColumnarExpressionNodeKind.NewExpression || kind == ColumnarExpressionNodeKind.ObjectInitializerExpression || kind == ColumnarExpressionNodeKind.ArrayLiteralExpression {
            ownership := ColumnarDirectCallOwnership.NotOwned
            _legacyWholeSubtreePlanning := false
            planned = ColumnarConstructionPlanner.TryAppend(nodes, source, node, bindings, handles, plan, fragment, depth, out ownership, out _legacyWholeSubtreePlanning, out resultType)
            if !planned && ownership == ColumnarDirectCallOwnership.OwnedRejected {
                nestedOwnership = ColumnarDirectCallOwnership.OwnedRejected
            }
        } else if kind == ColumnarExpressionNodeKind.UnaryExpression {
            planned = ColumnarUnaryLiteralPlanner.TryAppendUnaryLiteral(nodes, source, node, plan, fragment, out resultType)

            if !planned {
                planned = ColumnarUnaryOperatorPlanner.TryAppend(nodes, source, node, bindings, handles, plan, fragment, depth, allowPrimitiveBinary, out resultType, out nestedOwnership)
            }

            if !planned && ColumnarConditionalPlanner.IsBooleanNot(nodes, source, node) {
                planned = ColumnarConditionalPlanner.TryPlanBooleanNot(nodes, source, node, bindings, handles, plan, fragment, depth, out resultType, out nestedOwnership)
            }

            if !planned {
                planned = TryPlanFromEnd(nodes, source, node, bindings, handles, plan, fragment, depth, allowPrimitiveBinary, out resultType, out nestedOwnership)
            }
        } else if kind == ColumnarExpressionNodeKind.CastExpression && IsTypelessCastOperand(nodes, node) {
            planned = TryPlanTypelessCast(nodes, source, node, bindings, plan, out resultType)
        } else if kind == ColumnarExpressionNodeKind.CastExpression {
            planned = TryPlanNumericCast(nodes, source, node, bindings, handles, plan, fragment, depth, allowPrimitiveBinary, out resultType, out nestedOwnership)
        } else if kind == ColumnarExpressionNodeKind.AsExpression {
            planned = ColumnarTypeTestPlanner.TryAppendAs(nodes, source, node, bindings, handles, plan, fragment, depth, allowPrimitiveBinary, out resultType, out nestedOwnership)
        } else if kind == ColumnarExpressionNodeKind.MustExpression {
            planned = ColumnarMustExpressionPlanner.TryAppend(nodes, source, node, bindings, handles, plan, fragment, depth, allowPrimitiveBinary, out resultType, out nestedOwnership)
        } else if kind == ColumnarExpressionNodeKind.RangeExpression {
            planned = TryPlanRange(nodes, source, node, bindings, handles, plan, fragment, depth, allowPrimitiveBinary, out resultType, out nestedOwnership)
        } else if kind == ColumnarExpressionNodeKind.TupleExpression {
            planned = ColumnarTupleLiteralPlanner.TryAppend(nodes, source, node, bindings, handles, plan, fragment, depth, out resultType)
        } else if kind == ColumnarExpressionNodeKind.TernaryExpression {
            planned = ColumnarConditionalPlanner.TryPlanTernary(nodes, source, node, bindings, handles, plan, fragment, depth, out resultType, out nestedOwnership)
        } else if kind == ColumnarExpressionNodeKind.IndexAccessExpression {
            // ORDINARY `arr[0]` IS A NON-ROOT CLAIM, AND `parentFragment >= 0` IS HOW A REAL PLAN SAYS SO.
            // A type-discovery SCRATCH has no parent to point at even when the value it types is destined
            // for one, so it declares the frame instead — see `ColumnarCodePlan.EnableNestedValueFrame`.
            // Only a scratch ever arms that, so an emitted plan still answers this question by position.
            //
            // A METHOD BODY answers it by construction instead. Its fragments are STATEMENT TREES, and an
            // index access is never a statement: every `arr[i]` a body contains is consumed by the thing
            // that asked for it — a store, a condition, an argument, a yielded value — so the claim is a
            // non-root claim at every position the body can put it in.
            planned = TryPlanIndexAccess(nodes, source, node, bindings, handles, plan, fragment, depth, parentFragment >= 0 || plan.IsMethodBodySchema() || plan.HasNestedValueFrame(), allowPrimitiveBinary, out resultType, out nestedOwnership)
        }

        if !planned {
            plan.Rollback(checkpoint)
            return false
        }

        plan.CompleteFragment(fragment, resultType)
        return true
    }

    // Type-only await planning is used in speculative expression plans. The live MoveNext plan owns
    // suspension; its speculative siblings only need a correctly typed placeholder result so overload
    // selection and plan validation can proceed without emitting a second await.
    static func AppendAwaitTypeDiscoveryResult(nodes: ColumnarNodeTable, source: string, awaitNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, awaitableType: Type, out resultType: Type): bool {
        resultType = typeof(object)
        if nodes == null || source == null || bindings == null || bindings.SemanticModel == null || plan == null || awaitableType == null || awaitableType.IsGenericParameter || awaitableType.IsByRef || awaitableType.IsPointer {
            return false
        }
        emitter := bindings.IteratorMoveNextEmitter
        if emitter == null {
            return false
        }
        selected := ColumnarIteratorBodyPlanner.SelectedAwaitablePatternForNode(emitter, awaitNode)
        if selected == null {
            return false
        }
        if !ColumnarIteratorBodyPlanner.TryResolveAwaitPatternType(emitter, selected.ResultType, out resultType) {
            // A source result's short name may not identify its emitted type. The selected
            // GetResult handle carries that identity without looking up the short name again.
            found := false
            binding: AwaitablePatternBinding? = null
            if !ColumnarIteratorBodyPlanner.TryBindSharedAwaitablePatternForEmit(emitter, awaitNode, awaitableType, out found, out binding) || binding == null {
                return false
            }
            resultType = ColumnarIteratorBodyPlanner.AwaitPatternReturnType(binding.AwaiterType, binding.GetResult)
        }
        if resultType == null || resultType.IsByRef || resultType.IsPointer {
            return false
        }
        awaitableLocal := plan.DeclarePlanLocal(plan.AddType(awaitableType))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), awaitableLocal)
        if resultType == typeof(void) {
            return true
        }
        if resultType.IsValueType || resultType.IsGenericParameter {
            local := plan.DeclarePlanLocal(plan.AddType(resultType))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), local)
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Initobj(), plan.AddType(resultType))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), local)
        } else {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
        }
        return true
    }

    static func TryPlanBooleanLiteral(nodes: ColumnarNodeTable, source: string, node: int, plan: ColumnarCodePlan, out resultType: Type): bool {
        resultType = typeof(bool)
        if nodes.ChildCount(node) != 0 {
            return false
        }

        text := nodes.Text(source, node)
        if text == "true" {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_1())
            return true
        }

        if text == "false" {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_0())
            return true
        }

        return false
    }

    static func TryPlanEnumMember(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out resultType: Type): bool {
        resultType = typeof(int)
        if nodes.ChildCount(node) != 1 {
            return false
        }

        qualifiedOwner := ""
        rootName := ""
        if !ColumnarPlannerSupport.TryGetQualifiedName(nodes, source, nodes.Child(node, 0), 0, false, out qualifiedOwner, out rootName) || bindings.IsValueBinding(rootName) || bindings.IsCallable(rootName) || !bindings.Enums.ContainsKey(qualifiedOwner) {
            return false
        }

        enumDefinition := bindings.Enums[qualifiedOwner]
        memberName := nodes.Text(source, node)
        if enumDefinition == null || enumDefinition.IsStringBacked || !enumDefinition.Constants.ContainsKey(memberName) {
            return false
        }

        enumType := enumDefinition.EnumType
        if enumType == null {
            throw new InvalidOperationException("Range/index enum binding type cannot be null.")
        }

        valueIndex := plan.AddInt32(enumDefinition.Constants[memberName])
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), valueIndex)
        resultType = enumType
        return true
    }

    // Explicit numeric cast `(<builtin>) operand` — the Conv-opcode slice of the legacy case-16
    // table. Children are [typeRoot, operand]; the type root must be a Simple type reference whose
    // name is one of the eleven castable numeric builtins (decimal stays legacy-owned: it converts
    // through System.Decimal operator statics, not conv opcodes, exactly like enum, user-defined,
    // reference, and interface casts). The opcode is TARGET-driven and mirrors the legacy emitter
    // exactly. Its i4-slot no-ops (an int/uint target over an i4-slot source) are claimable for
    // int/char literal operands, whose known value the fragment boundary refines, and — per the
    // family-f ruling below — for exact int/uint and known int-backed enum sources, which plan an
    // explicit conv.i4/conv.u4 (a verifiable i4-slot identity, never an empty fragment). Every other
    // exact-typed i4-slot source (short/byte/char/ushort/sbyte, non-int-backed enums) still declines.
    static func TryPlanNumericCast(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, fragment: int, depth: int, allowPrimitiveBinary: bool, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        resultType = typeof(int)
        nestedOwnership = ColumnarDirectCallOwnership.NotOwned
        if nodes.ChildCount(node) != 2 {
            return false
        }

        typeNode := nodes.Child(node, 0)
        // Type-reference nodes use the type-kernel encoding: 0 = SimpleTypeReference. Generic,
        // array, nullable, and every other type form stays with the legacy cast owner.
        if typeNode < 0 || typeNode >= nodes.Kinds.Length || nodes.Kind(typeNode) != ColumnarExpressionNodeKind.IntLiteralExpression {
            return false
        }

        targetType := typeof(int)
        if !TryResolveNumericCastTarget(nodes.Text(source, typeNode), out targetType) {
            return false
        }

        operandNode := ColumnarPlannerSupport.UnwrapParentheses(nodes, nodes.Child(node, 1))
        if operandNode < 0 || operandNode >= nodes.Kinds.Length {
            return false
        }

        // The i4-slot no-op branch: an int/uint target over an int or char literal emits only the
        // literal itself. Plan the literal directly into this open cast fragment so its known
        // Int32 value survives to the fragment boundary, which refines it to the declared target.
        if (targetType == typeof(int) || targetType == typeof(uint)) && IsI4LiteralOperand(nodes, source, operandNode) {
            operandType := typeof(int)
            if !ColumnarScalarLiteralPlanner.TryAppendLiteral(nodes, source, operandNode, plan, out operandType) {
                return false
            }
            if operandType != typeof(int) && operandType != typeof(char) {
                return false
            }
            resultType = targetType
            return true
        }

        // A ushort target shares conv.u2 with char, whose validation-stack model the schema pins
        // to char, so only the KNOWN-literal form is claimable: an in-range magnitude rides the
        // same literal no-op branch (the boundary refines the known Int32 value to ushort), and
        // every out-of-range magnitude stays with the legacy conv.u2 truncation owner.
        if targetType == typeof(ushort) && IsI4LiteralOperand(nodes, source, operandNode) {
            if nodes.Kind(operandNode) == ColumnarExpressionNodeKind.IntLiteralExpression {
                magnitude := 0UL
                if !NumericLiteralFacts.TryParseUnsignedIntegerMagnitude(nodes.Text(source, operandNode), out magnitude) || magnitude > 65535UL {
                    return false
                }
            }
            operandType := typeof(int)
            if !ColumnarScalarLiteralPlanner.TryAppendLiteral(nodes, source, operandNode, plan, out operandType) {
                return false
            }
            if operandType != typeof(int) && operandType != typeof(char) {
                return false
            }
            resultType = targetType
            return true
        }

        operandType := typeof(int)
        if !TryAppendPlannableValueCore(nodes, source, operandNode, bindings, handles, plan, fragment, depth + 1, allowPrimitiveBinary, out operandType, out nestedOwnership) {
            return false
        }

        // A checked conversion that can lose the value is `conv.ovf.*`, which this table does not
        // model: it stays with the emitter's cast owner, which selects it by source signedness.
        if bindings != null && bindings.OverflowCheckingEnabled && ColumnarNumericFacts.CheckedConversionCanOverflow(operandType, targetType) {
            return false
        }

        // RULING (task 006, family f): a non-literal cast of an exact int/uint source, or of a known
        // int-backed enum source, to int/uint is an i4-slot reinterpretation the legacy case-16 arm
        // emits as a NO-OP (enum->int and int<->uint share the Int32 stack slot). A no-op would seal
        // this cast fragment over exactly its operand child's rows — the empty-fragment shape the plan
        // schema forbids — so those forms declined. The ruling: plan an EXPLICIT conv.i4 (int target)
        // or conv.u4 (uint target). Both are verifiable IL, both are the identity function over an
        // i4-slot value (so the executed result is bit-identical to the legacy no-op), and the cast
        // fragment is non-empty. The executor's CanConvertToI4/CanConvertCastScalar already admit
        // exact int/uint and i4-underlying enum stack sources, so no executor change is required. An
        // identity target (`(int)intValue`) still declines here: it needs no reinterpretation and
        // rides no branch, and its empty fragment stays with the legacy owner.
        if (targetType == typeof(int) || targetType == typeof(uint)) && operandType != targetType && (operandType == typeof(int) || operandType == typeof(uint) || (operandType.IsEnum && operandType.GetEnumUnderlyingType() == typeof(int))) {
            if targetType == typeof(uint) {
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvU4())
            } else {
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI4())
            }
            resultType = targetType
            return true
        }

        if !ColumnarNumericFacts.IsCastableScalar(operandType) || operandType == typeof(decimal) {
            return false
        }

        // An identity cast emits nothing, which would seal this cast fragment over exactly its
        // operand child fragment's rows — a shape the plan schema forbids. Identity casts over
        // literal operands ride the direct-literal path above; every other identity stays with
        // the legacy owner.
        if operandType == targetType {
            return false
        }

        // The legacy target-driven opcode table. A non-identity ushort target shares conv.u2 with
        // char but the validation stack models conv.u2 as char, so that form stays legacy-owned.
        // The SOURCE's signedness selects too (`ColumnarNumericFacts`): a uint/ulong is read as
        // unsigned before it becomes floating, and a uint widens to 64 bits by zero extension.
        if ColumnarNumericFacts.NeedsUnsignedToFloating(operandType, targetType) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvRUn())
        }
        if targetType == typeof(double) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvR8())
        } else if targetType == typeof(float) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvR4())
        } else if targetType == typeof(long) || targetType == typeof(ulong) {
            // N# unchecked: a signed source sign-extends, a uint zero-extends, and a floating
            // source converts to ulong as an unsigned magnitude.
            if ColumnarNumericFacts.ConvertsToInt64Unsigned(operandType, targetType) {
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvU8())
            } else {
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI8())
            }
        } else if targetType == typeof(char) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvU2())
        } else if targetType == typeof(byte) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvU1())
        } else if targetType == typeof(sbyte) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI1())
        } else if targetType == typeof(short) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI2())
        } else if (targetType == typeof(int) || targetType == typeof(uint)) && (operandType == typeof(long) || operandType == typeof(ulong) || operandType == typeof(double) || operandType == typeof(float)) {
            if targetType == typeof(uint) {
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvU4())
            } else {
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI4())
            }
        } else {
            // int/uint targets over exact i4-slot sources are the legacy no-op branch (no opcode,
            // reinterpreted slot); without a known literal the fragment boundary cannot prove the
            // reinterpretation, so the whole cast stays legacy-owned.
            return false
        }

        resultType = targetType
        return true
    }

    // `(T?)null` / `(T)default`: the operand is a typeless literal, so the cast IS its type, exactly as C#
    // reads it. The literal is written directly AS the target type: the null reference for a reference
    // type (or a type parameter constrained to one), and the all-zero value otherwise.
    static func IsTypelessCastOperand(nodes: ColumnarNodeTable, node: int): bool {
        if nodes.ChildCount(node) != 2 {
            return false
        }
        operandNode := ColumnarPlannerSupport.UnwrapParentheses(nodes, nodes.Child(node, 1))
        if operandNode < 0 || operandNode >= nodes.Kinds.Length {
            return false
        }
        operandKind := nodes.Kind(operandNode)
        return operandKind == ColumnarExpressionNodeKind.NullLiteralExpression || (operandKind == ColumnarExpressionNodeKind.DefaultExpression && nodes.ChildCount(operandNode) == 0)
    }

    static func TryPlanTypelessCast(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out resultType: Type): bool {
        resultType = typeof(int)
        canonical := ""
        if !ColumnarTypeOfPlanner.TryBuildTypeCanonical(nodes, source, nodes.Child(node, 0), 0, out canonical) {
            return false
        }
        targetType := typeof(object)
        if !ColumnarConstructionPlanner.TryResolveExactType(nodes, canonical, bindings, out targetType) || targetType == null || targetType.IsByRef || targetType.IsPointer || ColumnarCodePlanExecutor.IsVoidType(targetType) {
            return false
        }
        operandNode := ColumnarPlannerSupport.UnwrapParentheses(nodes, nodes.Child(node, 1))
        isNull := nodes.Kind(operandNode) == ColumnarExpressionNodeKind.NullLiteralExpression
        // A reference-constrained parameter's default value is null. Use the typed local
        // emitted by AppendDefaultValue, so the verification stack sees an exact T.
        if isNull && !ColumnarNullableArgumentLowering.CanAdoptNull(targetType) && !IsReferenceConstrainedCastTarget(targetType) {
            return false
        }
        if !ColumnarNullableArgumentLowering.AppendDefaultValue(plan, targetType) {
            return false
        }
        resultType = targetType
        return true
    }

    static func IsReferenceConstrainedCastTarget(targetType: Type): bool {
        if !targetType.IsGenericParameter {
            return false
        }
        try {
            return ColumnarRuntimeGenericMethodResolver.HasReferenceTypeGuarantee(targetType)
        } catch ex: NotSupportedException {
            return false
        }
    }

    // The eleven builtin numeric cast targets the Conv-opcode table serves. decimal is excluded
    // by scope ruling; bool, string, object, and every non-numeric builtin never reach this arm.
    static func TryResolveNumericCastTarget(name: string, out targetType: Type): bool {
        targetType = typeof(int)
        if name == "int" {
            targetType = typeof(int)
        } else if name == "long" {
            targetType = typeof(long)
        } else if name == "uint" {
            targetType = typeof(uint)
        } else if name == "ulong" {
            targetType = typeof(ulong)
        } else if name == "short" {
            targetType = typeof(short)
        } else if name == "ushort" {
            targetType = typeof(ushort)
        } else if name == "byte" {
            targetType = typeof(byte)
        } else if name == "sbyte" {
            targetType = typeof(sbyte)
        } else if name == "char" {
            targetType = typeof(char)
        } else if name == "float" {
            targetType = typeof(float)
        } else if name == "double" {
            targetType = typeof(double)
        } else {
            return false
        }
        return true
    }

    // An operand whose literal lowering is a single known Int32 stack value: a char literal, or an
    // int literal with no suffix (an l/u/m suffix selects the Int64, UInt64, or Decimal lowering).
    static func IsI4LiteralOperand(nodes: ColumnarNodeTable, source: string, node: int): bool {
        kind := nodes.Kind(node)
        if nodes.ChildCount(node) != 0 {
            return false
        }
        if kind == ColumnarExpressionNodeKind.CharLiteralExpression {
            return true
        }
        if kind != ColumnarExpressionNodeKind.IntLiteralExpression {
            return false
        }
        text := nodes.Text(source, node)
        if text.Length == 0 {
            return false
        }
        last := text[text.Length - 1]
        return last != 'l' && last != 'L' && last != 'u' && last != 'U' && last != 'm' && last != 'M'
    }

    static func TryPlanFromEnd(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, fragment: int, depth: int, allowPrimitiveBinary: bool, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        resultType = typeof(Index)
        nestedOwnership = ColumnarDirectCallOwnership.NotOwned
        if nodes.ChildCount(node) != 1 || nodes.Text(source, node) != "^" {
            return false
        }

        operandType := typeof(int)
        if !TryAppendPlannableValueCore(nodes, source, nodes.Child(node, 0), bindings, handles, plan, fragment, depth + 1, allowPrimitiveBinary, out operandType, out nestedOwnership) || !ConvertIndexOperand(plan, operandType) {
            return false
        }

        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_1())
        constructorIndex := plan.AddConstructor(handles.IndexConstructor)
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), constructorIndex)
        return true
    }

    static func TryPlanRange(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, fragment: int, depth: int, allowPrimitiveBinary: bool, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        resultType = typeof(Range)
        nestedOwnership = ColumnarDirectCallOwnership.NotOwned
        startNode := -1
        endNode := -1
        if !TryGetRangeEndpoints(nodes, node, out startNode, out endNode) {
            return false
        }

        if startNode < 0 {
            EmitDefaultIndex(plan, handles, false)
        } else if !TryPlanIndexValue(nodes, source, startNode, bindings, handles, plan, fragment, depth + 1, allowPrimitiveBinary, out nestedOwnership) {
            return false
        }

        if endNode < 0 {
            EmitDefaultIndex(plan, handles, true)
        } else if !TryPlanIndexValue(nodes, source, endNode, bindings, handles, plan, fragment, depth + 1, allowPrimitiveBinary, out nestedOwnership) {
            return false
        }

        constructorIndex := plan.AddConstructor(handles.RangeConstructor)
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), constructorIndex)
        return true
    }

    static func TryPlanIndexValue(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, allowPrimitiveBinary: bool, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        nestedOwnership = ColumnarDirectCallOwnership.NotOwned
        valueType := typeof(int)
        if !TryAppendPlannableValueCore(nodes, source, node, bindings, handles, plan, parentFragment, depth, allowPrimitiveBinary, out valueType, out nestedOwnership) {
            return false
        }

        if valueType == typeof(Index) {
            return true
        }

        if !ConvertIndexOperand(plan, valueType) {
            return false
        }

        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_0())
        constructorIndex := plan.AddConstructor(handles.IndexConstructor)
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), constructorIndex)
        return true
    }

    static func ConvertIndexOperand(plan: ColumnarCodePlan, operandType: Type): bool {
        if operandType == typeof(int) {
            return true
        }

        if !ColumnarNumericFacts.IsIntPromotable(operandType) && (!operandType.IsEnum || operandType.GetEnumUnderlyingType() != typeof(int)) {
            return false
        }

        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI4())
        return true
    }

    static func EmitDefaultIndex(plan: ColumnarCodePlan, handles: ColumnarRangeIndexHandles, fromEnd: bool) {
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_0())
        if fromEnd {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_1())
        } else {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_0())
        }

        constructorIndex := plan.AddConstructor(handles.IndexConstructor)
        plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), constructorIndex)
    }

    static func TryPlanIndexAccess(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, fragment: int, depth: int, allowOrdinaryIntIndex: bool, allowPrimitiveBinary: bool, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        resultType = typeof(int)
        nestedOwnership = ColumnarDirectCallOwnership.NotOwned
        if nodes.ChildCount(node) != 2 {
            return false
        }

        iteratorEmitter := bindings.IteratorMoveNextEmitter
        spillReceiverFieldName := ""
        if iteratorEmitter != null && !plan.IteratorTypeDiscovery && ColumnarIteratorPlanner.ContainsAwait(nodes, nodes.Child(node, 1)) {
            spillReceiverFieldName = ColumnarIteratorPlanner.SpillFieldName(iteratorEmitter.NextSpill)
            iteratorEmitter.NextSpill += 1
        }

        indexedType := typeof(int)
        if !TryAppendPlannableValueCore(nodes, source, nodes.Child(node, 0), bindings, handles, plan, fragment, depth + 1, allowPrimitiveBinary, out indexedType, out nestedOwnership) {
            return false
        }
        if spillReceiverFieldName != "" {
            if iteratorEmitter == null || !ColumnarIteratorBodyPlanner.AppendSpillToMachineField(iteratorEmitter, spillReceiverFieldName, indexedType) {
                return false
            }
        }

        isString := indexedType == typeof(string)
        indexerParameterType := typeof(int)
        isIndexedCollection := TryGetOrdinaryIndexerParameterType(indexedType, out indexerParameterType)
        isRuntimeIndexer := !isString && !isIndexedCollection && !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(indexedType)
        if isRuntimeIndexer && (!allowOrdinaryIntIndex || !CanPlanRuntimeIndexerReceiver(indexedType)) {
            return false
        }

        accessType := typeof(int)
        if !TryAppendPlannableValueCore(nodes, source, nodes.Child(node, 1), bindings, handles, plan, fragment, depth + 1, allowPrimitiveBinary, out accessType, out nestedOwnership) {
            return false
        }
        if spillReceiverFieldName != "" {
            if iteratorEmitter == null {
                return false
            }
            accessLocal := plan.DeclarePlanLocal(plan.AddType(iteratorEmitter.Context.StructuralTypeReferences.SelectRuntimeType(accessType), iteratorEmitter.Context.StructuralTypeReferences))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), accessLocal)
            receiverType := typeof(int)
            if !ColumnarIteratorBodyPlanner.AppendLoadFromMachineField(iteratorEmitter, spillReceiverFieldName, out receiverType) {
                return false
            }
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), accessLocal)
        }

        if isRuntimeIndexer {
            return PlanRuntimeIndexerRead(plan, indexedType, accessType, bindings, out resultType)
        }

        // An indexed COLLECTION exposes only its ordinary `get_Item` indexer — it has no Index/Range
        // form — so the selector must be exactly that indexer's parameter type (`int` for a list, the
        // KEY for a dictionary), and any other selector stays with its existing owner.
        if isIndexedCollection {
            if !ColumnarTypeEquivalenceFacts.TypesEquivalent(accessType, indexerParameterType) || !allowOrdinaryIntIndex {
                return false
            }

            return PlanCollectionOrdinaryIndex(plan, indexedType, indexerParameterType, out resultType)
        }

        if accessType == typeof(int) {
            if !allowOrdinaryIntIndex {
                return false
            }

            if isString {
                return PlanStringOrdinaryIndex(plan, handles, out resultType)
            }

            return PlanArrayOrdinaryIndex(plan, indexedType, out resultType)
        }

        if accessType != typeof(Index) && accessType != typeof(Range) {
            return false
        }

        if isString {
            if accessType == typeof(Index) {
                return PlanStringIndex(plan, handles, out resultType)
            }

            return PlanStringRange(plan, handles, out resultType)
        }

        if accessType == typeof(Index) {
            return PlanArrayIndex(plan, handles, indexedType, out resultType)
        }

        return PlanArrayRange(plan, handles, indexedType, out resultType)
    }

    // THE ORDINARY-INDEXER SURFACE THE DIRECT EMITTER ALREADY READS: a closed admitted collection
    // whose `get_Item` takes one argument — `int` for a list, the KEY type for any dictionary head.
    // The open definition, every other collection and every non-collection stay with their existing
    // owners. This exists so a plan-side value (a constructor argument, an array element) reads an
    // indexer exactly where a direct-emitted statement does; a narrower plan-side list would make
    // `new KeyValuePair<string, int>(key, index[key])` decline while `v := index[key]` emits.
    static func TryGetOrdinaryIndexerParameterType(candidate: Type, out parameterType: Type): bool {
        parameterType = typeof(int)
        if candidate == null || candidate is TypeBuilder || !candidate.IsGenericType || candidate.IsGenericTypeDefinition || !ColumnarTypeOfPlanner.IsSupportedCollectionType(candidate) {
            return false
        }

        definition := candidate.GetGenericTypeDefinition()
        if definition == typeof(List<int>).GetGenericTypeDefinition() {
            return true
        }
        if ColumnarGenericCallBindingPlanner.IsAnyDictionaryCollectionDefinition(definition) {
            parameterType = candidate.GetGenericArguments()[0]
            return true
        }
        return false
    }

    // `list[i]` / `map[key]` lowers to `callvirt get_Item(...)` on the closed collection, returning
    // the exact element type. The ordinary runtime resolver rebinds the getter for a source-builder
    // element (its return type is substituted to the closed element), matching the legacy emission.
    static func PlanCollectionOrdinaryIndex(plan: ColumnarCodePlan, collectionType: Type, indexerParameterType: Type, out resultType: Type): bool {
        resultType = typeof(int)
        indexerArguments := new Type[](1)
        indexerArguments[0] = indexerParameterType
        selection := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithFacts(collectionType, "get_Item", indexerArguments, ColumnarDirectCallArgumentFacts.Empty(1), false)
        if !selection.IsSelected {
            return false
        }

        method := selection.Method
        if method == null {
            return false
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, selection.ParameterTypes, selection.ReturnType, false, selection.IsAbstract)
        if selection.ReceiverIsReference {
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodIndex)
        } else {
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        }

        resultType = selection.ReturnType
        return true
    }

    // AN INDEXER DECLARED BY AN EXTERNAL TYPE — `match.Groups["id"]`, `v[i]` on `Vector<int>` — read
    // as the ordinary instance call `get_Item` it is, the plan-side twin of the emitter's
    // `TryEmitRuntimeIndexerRead`. Without it a call ARGUMENT or member RECEIVER written through such
    // an indexer could not be typed here, so every call taking one fell out of this planner:
    // `Console.WriteLine(m.Groups["id"].Success)` declined while the same read bound to a local
    // first emitted. The shapes this planner already lowers by name (string, the admitted
    // collections, arrays) never reach it, and neither does a `Span<T>`-family receiver, whose
    // `get_Item` returns a reference the emitter owns the lowering of.
    static func CanPlanRuntimeIndexerReceiver(receiverType: Type): bool {
        return receiverType != null && !receiverType.IsArray && !receiverType.IsByRef && !receiverType.IsPointer && !receiverType.IsGenericParameter && !ColumnarTypeOfPlanner.IsSupportedSpanLikeType(receiverType)
    }

    // The receiver and the selector are already on the stack, in written order. The selector is
    // converted to the parameter the selected `get_Item` declares; a VALUE receiver is then parked
    // behind it and re-loaded by address, because an instance member of a struct takes a managed
    // pointer — the selector is spilled first so the written left-to-right order is the one that ran.
    static func PlanRuntimeIndexerRead(plan: ColumnarCodePlan, receiverType: Type, selectorType: Type, bindings: ColumnarFragmentBindings, out resultType: Type): bool {
        resultType = typeof(int)
        sourceIndexer := ColumnarSourceIndexerAccess.Select(receiverType, bindings)
        if sourceIndexer != null {
            if receiverType.IsValueType || !ColumnarDirectCallPlanner.AppendArgumentConversion(plan, selectorType, sourceIndexer.IndexType, bindings.SourceTypeDefinitions) {
                return false
            }
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethodWithSignature(sourceIndexer.Getter, sourceIndexer.Owner, [sourceIndexer.IndexType], sourceIndexer.ValueType, false, false))
            resultType = sourceIndexer.ValueType
            return true
        }

        lookupType := ColumnarInheritedExternalBase.ResolveForReceiver(receiverType, bindings.SourceTypeDefinitions) ?? receiverType
        if lookupType is TypeBuilder {
            return false
        }

        indexerArguments := new Type[](1)
        indexerArguments[0] = selectorType
        selection := ColumnarOrdinaryRuntimeDirectCallResolver.Resolve(lookupType, "get_Item", indexerArguments, false)
        method := selection.Method
        if !selection.IsSelected || method == null || selection.ReturnType.IsByRef || selection.ReturnType.IsPointer || selection.ReturnType == typeof(void) {
            return false
        }

        parameterType := selection.ParameterTypes[0]
        if !ColumnarDirectCallPlanner.AppendArgumentConversion(plan, selectorType, parameterType, bindings.SourceTypeDefinitions) {
            return false
        }

        if !selection.ReceiverIsReference {
            selectorLocal := DeclarePlanLocal(plan, parameterType)
            receiverLocal := DeclarePlanLocal(plan, receiverType)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), selectorLocal)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), receiverLocal)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), receiverLocal)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), selectorLocal)
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, selection.ParameterTypes, selection.ReturnType, false, selection.IsAbstract)
        if selection.UsesCallVirtual {
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodIndex)
        } else {
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        }

        resultType = selection.ReturnType
        return true
    }

    static func PlanStringOrdinaryIndex(plan: ColumnarCodePlan, handles: ColumnarRangeIndexHandles, out resultType: Type): bool {
        charsGetter := plan.AddMethod(handles.StringCharsGetter)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), charsGetter)
        resultType = typeof(char)
        return true
    }

    static func PlanArrayOrdinaryIndex(plan: ColumnarCodePlan, arrayType: Type, out resultType: Type): bool {
        elementType := arrayType.GetElementType()
        if elementType == null {
            resultType = typeof(int)
            return false
        }

        AppendArrayElementLoad(plan, elementType)
        resultType = elementType
        return true
    }

    static func PlanStringIndex(plan: ColumnarCodePlan, handles: ColumnarRangeIndexHandles, out resultType: Type): bool {
        indexLocal := DeclarePlanLocal(plan, typeof(Index))
        stringLocal := DeclarePlanLocal(plan, typeof(string))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), indexLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), stringLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), stringLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), indexLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), stringLocal)
        lengthGetter := plan.AddMethod(handles.StringLengthGetter)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), lengthGetter)
        getOffset := plan.AddMethod(handles.IndexGetOffset)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), getOffset)
        charsGetter := plan.AddMethod(handles.StringCharsGetter)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), charsGetter)
        resultType = typeof(char)
        return true
    }

    static func PlanStringRange(plan: ColumnarCodePlan, handles: ColumnarRangeIndexHandles, out resultType: Type): bool {
        tupleType := typeof(ValueTuple<int, int>)
        rangeLocal := DeclarePlanLocal(plan, typeof(Range))
        stringLocal := DeclarePlanLocal(plan, typeof(string))
        offsetsLocal := DeclarePlanLocal(plan, tupleType)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), rangeLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), stringLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), rangeLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), stringLocal)
        lengthGetter := plan.AddMethod(handles.StringLengthGetter)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), lengthGetter)
        offsetsMethod := plan.AddMethod(handles.RangeGetOffsetAndLength)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), offsetsMethod)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), offsetsLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), stringLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), offsetsLocal)
        item1 := plan.AddField(handles.TupleItem1)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), item1)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), offsetsLocal)
        item2 := plan.AddField(handles.TupleItem2)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), item2)
        substring := plan.AddMethod(handles.StringSubstring)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), substring)
        resultType = typeof(string)
        return true
    }

    static func PlanArrayIndex(plan: ColumnarCodePlan, handles: ColumnarRangeIndexHandles, arrayType: Type, out resultType: Type): bool {
        elementType := arrayType.GetElementType()
        if elementType == null {
            resultType = typeof(int)
            return false
        }

        AppendArrayIndexOffset(plan, handles, arrayType)
        AppendArrayElementLoad(plan, elementType)
        resultType = elementType
        return true
    }

    // `array, index` (a `System.Index`) on the stack becomes `array, offset`: the array is evaluated
    // once and the offset is `index.GetOffset(array.Length)`, so `^1` names the last element. The
    // element load (`PlanArrayIndex`) and the element ADDRESS a struct call takes share it.
    static func AppendArrayIndexOffset(plan: ColumnarCodePlan, handles: ColumnarRangeIndexHandles, arrayType: Type) {
        indexLocal := DeclarePlanLocal(plan, typeof(Index))
        arrayLocal := DeclarePlanLocal(plan, arrayType)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), indexLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), arrayLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), arrayLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), indexLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), arrayLocal)
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldlen())
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI4())
        getOffset := plan.AddMethod(handles.IndexGetOffset)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), getOffset)
    }

    static func PlanArrayRange(plan: ColumnarCodePlan, handles: ColumnarRangeIndexHandles, arrayType: Type, out resultType: Type): bool {
        elementType := arrayType.GetElementType()
        if elementType == null {
            resultType = typeof(int)
            return false
        }

        method := handles.CloseGetSubArray(elementType)
        methodIndex := plan.AddMethod(method)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        resultType = arrayType
        return true
    }

    static func AppendArrayElementLoad(plan: ColumnarCodePlan, elementType: Type) {
        if elementType == typeof(bool) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdelemU1())
        } else if elementType == typeof(char) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdelemU2())
        } else if elementType == typeof(int) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdelemI4())
        } else if elementType == typeof(uint) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdelemU4())
        } else if elementType == typeof(long) || elementType == typeof(ulong) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdelemI8())
        } else if elementType == typeof(float) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdelemR4())
        } else if elementType == typeof(double) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdelemR8())
        } else if !elementType.IsValueType && !elementType.IsGenericParameter {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdelemRef())
        } else {
            typeIndex := plan.AddType(elementType)
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldelem(), typeIndex)
        }
    }

    static func DeclarePlanLocal(plan: ColumnarCodePlan, localType: Type): int {
        typeIndex := plan.AddType(localType)
        return plan.DeclarePlanLocal(typeIndex)
    }

    static func TryGetRangeEndpoints(nodes: ColumnarNodeTable, node: int, out startNode: int, out endNode: int): bool {
        startNode = -1
        endNode = -1
        childCount := nodes.ChildCount(node)
        if childCount == 0 {
            return true
        }

        if childCount == 1 {
            onlyChild := nodes.Child(node, 0)
            if onlyChild < 0 || onlyChild >= nodes.Kinds.Length {
                return false
            }

            if nodes.SpanStart(onlyChild) < nodes.ValueStart(node) {
                startNode = onlyChild
            } else {
                endNode = onlyChild
            }

            return true
        }

        if childCount == 2 {
            startNode = nodes.Child(node, 0)
            endNode = nodes.Child(node, 1)
            return startNode >= 0 && startNode < nodes.Kinds.Length && endNode >= 0 && endNode < nodes.Kinds.Length
        }

        return false
    }
}
