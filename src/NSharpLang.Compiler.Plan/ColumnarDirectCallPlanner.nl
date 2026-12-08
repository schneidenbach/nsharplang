namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit
import System.Threading.Tasks
import NSharpLang.Compiler
import NSharpLang.Compiler.Ast
import NSharpLang.Compiler.CodeIntelligence

enum ColumnarDirectCallOwnership {
    NotOwned,
    OwnedRejected,
    Planned
}

// Direct owner for fixed-arity, non-generic source methods and the exact external call catalog.
// Receiver and argument types are discovered with callback-free scratch plans before the final
// plan is mutated, so selection never depends on partially emitted IL and every decline is atomic.
class ColumnarDirectCallPlanner {
    static func MayPlanRoot(nodes: ColumnarNodeTable, node: int): bool {
        if nodes == null || node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        return candidate >= 0 && nodes.Kind(candidate) == ColumnarExpressionNodeKind.CallExpression
    }

    static func TryEmit(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, il: ILGenerator, out nsharpOwned: bool, out legacyWholeSubtreePlanning: bool, out resultType: Type, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger? = null): bool {
        ownership := ColumnarDirectCallOwnership.NotOwned
        status := Plan(nodes, source, node, bindings, plan, out ownership, out legacyWholeSubtreePlanning, out resultType)
        ValidateOwnershipBoundary(ownership, legacyWholeSubtreePlanning)
        if status != ColumnarFragmentPlanStatus.Planned {
            nsharpOwned = ownership != ColumnarDirectCallOwnership.NotOwned
            return false
        }

        nsharpOwned = true
        ColumnarCodePlanExecutor.Execute(plan, il, modifiedMemberReferences)
        resultType = ColumnarPlannerSupport.RequiredResultType(plan, "direct call")
        return true
    }

    static func TryGetType(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out nsharpOwned: bool, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership := ColumnarDirectCallOwnership.NotOwned
        status := Plan(nodes, source, node, bindings, plan, out ownership, out legacyWholeSubtreePlanning, out resultType)
        ValidateOwnershipBoundary(ownership, legacyWholeSubtreePlanning)
        if status != ColumnarFragmentPlanStatus.Planned {
            nsharpOwned = ownership != ColumnarDirectCallOwnership.NotOwned
            return false
        }

        nsharpOwned = true
        resultType = ColumnarPlannerSupport.RequiredResultType(plan, "direct call")
        return true
    }

    static func Plan(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): ColumnarFragmentPlanStatus {
        ValidateInputs(nodes, source, node, bindings, plan)
        plan.PrepareV3()
        if !TryAppendRoot(nodes, source, node, bindings, plan, out ownership, out legacyWholeSubtreePlanning, out resultType) {
            return plan.Status
        }

        plan.CompleteV3(resultType)
        ownership = ColumnarDirectCallOwnership.Planned
        return plan.Status
    }

    // THE ROOT-APPEND SEQUENCE, OWNED ONCE (015-B7). A call root is a checkpoint, a root fragment, the
    // resolved handles, the append and the fragment's completion — the same five steps whether the plan
    // is a standalone schema-v3 expression (`Plan` wraps this between `PrepareV3` and `CompleteV3`) or
    // an open schema-v4 METHOD BODY (`ColumnarMethodBodyPlanner`'s expression door calls it directly).
    // Both callers therefore produce the SAME row sequence, which is the whole of producing the same
    // bytes: `ColumnarIlEmitter.EmitExpressionCore` reaches this owner through
    // `ColumnarRangeIndexPlanner.TryEmitFromFacts`'s SECOND cascade arm for every call root — the four
    // pre-cascade owners have no call arm and the construction owner answers only `new`/object-initializer
    // /array-literal — so byte identity for a claimed call is against one owner.
    //
    // ⚠ A VOID RESULT IS REFUSED HERE RATHER THAN THROWN AT `CompleteFragment`, AND THAT GUARD IS NEW
    // WITH THE SECOND CALLER. `CompleteFragment` admits a `System.Void` result only on a schema-v3 root
    // fragment, which is exactly what `Plan` always hands it — a statement-position `foo()` is planned
    // that way today. A METHOD BODY is neither v3 nor necessarily fragment 0, so `x := SomeVoidCall()` —
    // a shape the parser produces and the host declines at its own supported-type gate — would leave the
    // compiler through a thrown `InvalidOperationException` instead of a decline. The condition below is
    // `CompleteFragment`'s own admission rule spelled the other way round, so `Plan`'s v3 behaviour is
    // bit-for-bit unchanged and only the new caller can reach the refusal. The ownership outs are left
    // exactly as the append set them: the owner really did plan the call, and it is the PLAN that cannot
    // carry the result, so reporting `NotOwned` here would be a false statement about the owner.
    static func TryAppendRoot(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        if nodes == null || source == null || bindings == null || plan == null || node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if candidate < 0 || nodes.Kind(candidate) != ColumnarExpressionNodeKind.CallExpression {
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        try {
            fragmentParent := -1
            if plan.OpenFragmentCount > 0 {
                fragmentParent = plan.OpenFragmentIndices[plan.OpenFragmentCount - 1]
            }
            fragment := plan.BeginFragment(fragmentParent, ColumnarExpressionNodeKind.CallExpression, candidate)

            handles := ColumnarRangeIndexHandles.Resolve()
            if !TryAppendCall(nodes, source, candidate, bindings, handles, plan, fragment, 0, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }
            if IsVoidType(resultType) && !plan.IsMethodBodySchema() && (plan.SchemaVersion != ColumnarCodePlanContract.ScalarSchemaVersion() || fragment != 0) {
                plan.Rollback(checkpoint)
                return false
            }

            plan.CompleteFragment(fragment, resultType)
            return true
        } catch ex: Exception {
            plan.Rollback(checkpoint)
            throw
        }
    }

    // This flag is a whole-expression queue boundary, never a recovery route for a rejected N#
    // call. It is true only when a child expression or excluded call family belongs to a later
    // owner; every OwnedRejected result must remain terminal in N#.
    static func ValidateOwnershipBoundary(ownership: ColumnarDirectCallOwnership, legacyWholeSubtreePlanning: bool) {
        if legacyWholeSubtreePlanning && ownership != ColumnarDirectCallOwnership.NotOwned {
            throw new InvalidOperationException("Legacy whole-subtree planning requires a NotOwned direct-call result.")
        }
    }

    static func TryAppendCall(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        if nodes == null || source == null || bindings == null || handles == null || plan == null || node < 0 || node >= nodes.Kinds.Length || nodes.Kind(node) != ColumnarExpressionNodeKind.CallExpression || nodes.ChildCount(node) < 1 || depth > NestingLimits.DescentCeiling {
            return false
        }

        // 015-B6: a schema-v4 METHOD BODY is admitted alongside v3. This gate threw — a hard crash out
        // of the compiler, not a decline — on every method-body plan, and ALL NINE owners that carried
        // it were widened in ONE move because the value surface routes by operand kind: admitting a
        // subset would mean pre-scanning operands to predict which owner they reach, which is a second
        // copy of the dispatcher's own decision.
        // Its arguments recurse through the shared value dispatcher, so it could not be admitted
        // alone.
        if (plan.SchemaVersion != ColumnarCodePlanContract.ScalarSchemaVersion() && plan.SchemaVersion != ColumnarCodePlanContract.MethodBodySchemaVersion()) || plan.Status != ColumnarFragmentPlanStatus.NotOwned || plan.Lifecycle != ColumnarCodePlanLifecycle.Building {
            throw new InvalidOperationException("Direct-call append requires an open schema-v3 or method-body plan.")
        }

        // A regular lambda's parameter zero occupies the slot the surrounding instance frame uses
        // for `this`, and no state-machine append owns its delegate body. Preserve the ordinary
        // lambda route there. An async body installs its live emitter on the lambda scope, so its
        // explicit and static nested calls can be planned without confusing the receiver slot.
        if bindings.CurrentInstance != null && bindings.HasParameterOrdinal(0) && bindings.IteratorMoveNextEmitter == null {
            legacyWholeSubtreePlanning = true
            return false
        }

        callee := ColumnarPlannerSupport.UnwrapParentheses(nodes, nodes.Child(node, 0))
        if callee < 0 {
            return false
        }

        calleeKind := nodes.Kind(callee)
        if calleeKind != ColumnarExpressionNodeKind.IdentifierExpression && calleeKind != ColumnarExpressionNodeKind.MemberAccessExpression && calleeKind != ColumnarExpressionNodeKind.GenericCallee && calleeKind != ColumnarExpressionNodeKind.BaseMemberExpression {
            return false
        }

        // Callable names that are NOT plannable siblings stay legacy: visible local functions and
        // any residual declared-callable name without routed sibling facts decline here exactly as
        // before. A plannable sibling flows through to the sibling-ownership path below.
        if calleeKind == ColumnarExpressionNodeKind.IdentifierExpression && !ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(nodes, source, callee) {
            bareCallable := nodes.Text(source, callee)
            if bindings.IsCallable(bareCallable) && !bindings.HasSiblingCallable(bareCallable) {
                return false
            }
        }

        if calleeKind == ColumnarExpressionNodeKind.IdentifierExpression {
            bareName := nodes.Text(source, callee)
            explicitThis := ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(nodes, source, callee)

            currentDefinition := bindings.ImplicitInstanceDefinition()
            currentType := bindings.ImplicitInstanceType()

            argumentCount := nodes.ChildCount(node) - 1
            hasInstance := currentDefinition != null && currentType != null && (ColumnarSourceDirectCallResolver.HasInstanceDeclarationAtArity(currentDefinition, bareName, argumentCount) || HasExcludedInstanceOwnerAtArity(currentDefinition, currentType, bareName, argumentCount))

            enclosingDefinition := bindings.EnclosingTypeDefinition
            hasStatic := enclosingDefinition != null && (ColumnarSourceDirectCallResolver.HasStaticDeclarationAtArity(enclosingDefinition, bareName, argumentCount) || HasExcludedStaticOwnerAtArity(enclosingDefinition, bareName, argumentCount))

            hasSibling := bindings.HasSiblingCallable(bareName)

            // A declaration of this name that takes MORE parameters than the call wrote is not a
            // different name: its trailing defaults may be what the call leaves out, and the fill tier
            // below is what places it. Without this the gate declined `Show(a)` inside the class that
            // declares `Show(a, b = "-")` before that tier was ever asked.
            hasOptionalTail := HasBareDeclarationBeyondArity(currentDefinition, enclosingDefinition, bareName, argumentCount)

            // A bare name with no source/static/sibling tier may still bind to a method inherited
            // from an external runtime base (`Ok` -> ControllerBase.Ok). Keep those from bailing out
            // early so the inherited-external arm in TryAppendBareCall can select and plan them.
            hasInheritedExternal := currentDefinition != null && !ColumnarSourceDirectCallResolver.HasInstanceDeclaration(currentDefinition, bareName) && HasInheritedExternalInstanceMethod(currentDefinition, bareName, argumentCount)

            // A delegate-typed value with no same-named method tier is invoked through its Invoke
            // method — a local, a parameter, a lifted capture or a FIELD of the current instance
            // alike. Let those bare calls flow to the delegate-invoke owner instead of declining
            // early.
            if !explicitThis && !hasInstance && !hasStatic && !hasSibling && !hasOptionalTail && !hasInheritedExternal && !bindings.IsSiblingShadowedByValue(bareName) && !IsDelegateValueCallee(nodes, source, callee, bindings) {
                return false
            }
        }

        argumentTypes := new Type[](nodes.ChildCount(node) - 1)

        // Target-typed arguments (lambdas and method groups) need to sit directly under the call
        // while their provisional type is discovered. When the names already occupy their declared
        // positions, validate that fact against the reachable signatures and erase only those
        // information-free wrappers before asking the type oracle.
        preliminaryPlacement := new int[](0)
        if ColumnarNamedArgumentBinder.HasNamedArgument(nodes, node, 1, argumentTypes.Length) {
            TryFlattenAgreedInPositionNames(nodes, source, node, callee, calleeKind, bindings, handles, depth, plan.IsMethodBodySchema(), argumentTypes.Length, out preliminaryPlacement)
        }

        // NAMED ARGUMENTS ARE PLACED BEFORE ANYTHING ELSE LOOKS AT THEM. Every owner below this point
        // -- argument typing, overload selection, conversions, the argument walk -- reads argument `i`
        // as parameter `i`, and that is the whole reason a name is resolved here: the placement is
        // decided once, against the signatures the call could actually reach, and nothing downstream
        // learns that a name was ever written. A call whose names cannot be placed is left exactly as
        // written and declines, so a mis-placement can never reach IL.
        //
        // A placement that leaves every argument where it was written is FLATTENED into the node
        // table straight away: the wrappers then carry nothing, and a call this planner goes on to
        // decline for some unrelated reason reaches the residual emitter as the positional call it
        // is. A placement that MOVES an argument is kept here and applied to the argument rows below,
        // because only this planner can emit the move while preserving the written evaluation order.
        argumentFacts := ColumnarDirectCallArgumentFacts.Empty(argumentTypes.Length)
        argumentFacts.SourceTypeDefinitions = bindings.SourceTypeDefinitions
        argumentOwnership := ColumnarDirectCallOwnership.NotOwned
        if !TryGetArgumentTypes(nodes, source, node, bindings, handles, depth, ArgumentsAdmitPrimitiveBinary(), plan.IsMethodBodySchema(), argumentTypes, argumentFacts, out argumentOwnership) {
            if argumentOwnership == ColumnarDirectCallOwnership.OwnedRejected {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
            } else {
                legacyWholeSubtreePlanning = true
            }

            return false
        }

        // Awaited arguments require a live async state-machine body. Keep the call with the
        // surrounding emitter when no such body owns the await.
        if HasAwaitedArgument(nodes, argumentFacts) && bindings.IteratorMoveNextEmitter == null {
            legacyWholeSubtreePlanning = true
            return false
        }

        namedPlacement := new int[](0)
        if ColumnarNamedArgumentBinder.HasNamedArgument(nodes, node, 1, argumentTypes.Length) && !TryPlaceNamedCallArguments(nodes, source, node, callee, calleeKind, bindings, handles, depth, plan.IsMethodBodySchema(), argumentTypes, argumentFacts, out namedPlacement) {
            sparseCheckpoint := plan.CreateCheckpoint()
            if calleeKind == ColumnarExpressionNodeKind.GenericCallee && TryAppendExplicitGenericSourceInstanceCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                return true
            }
            plan.Rollback(sparseCheckpoint)
            sparseCheckpoint = plan.CreateCheckpoint()
            if calleeKind == ColumnarExpressionNodeKind.GenericCallee && TryAppendExplicitGenericSiblingCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                return true
            }
            plan.Rollback(sparseCheckpoint)
            sparseCheckpoint = plan.CreateCheckpoint()
            if calleeKind == ColumnarExpressionNodeKind.GenericCallee && TryAppendExplicitGenericStaticCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, sparseCheckpoint, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                return true
            }
            plan.Rollback(sparseCheckpoint)
            sparseCheckpoint = plan.CreateCheckpoint()
            if TryAppendSparseNamedSiblingCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                return true
            }
            plan.Rollback(sparseCheckpoint)
            sparseCheckpoint = plan.CreateCheckpoint()
            if TryAppendSparseNamedBareMemberCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                return true
            }
            plan.Rollback(sparseCheckpoint)
            sparseCheckpoint = plan.CreateCheckpoint()
            if TryAppendSparseNamedSourceMemberCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                return true
            }
            plan.Rollback(sparseCheckpoint)
            sparseCheckpoint = plan.CreateCheckpoint()
            if TryAppendSparseNamedRuntimeMemberCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                return true
            }
            plan.Rollback(sparseCheckpoint)
            legacyWholeSubtreePlanning = true
            return false
        }

        // BARE SOURCE MEMBER OVERLOADS WITH OPTIONAL PARAMETERS ARE ONE CANDIDATE SET. If the
        // exact-arity owner runs first, it can emit `Pick(object)` before this tier ever compares
        // `Pick(string, suffix = "")`; C# compares the conversions for the written arguments
        // first, so the string overload wins. The sparse planner already knows how to place and
        // emit both exact and default-filled declarations, and its tie-break prefers fewer omitted
        // defaults when the argument conversions are otherwise equal.
        if calleeKind == ColumnarExpressionNodeKind.IdentifierExpression {
            bareName := nodes.Text(source, callee)
            if HasBareDeclarationBeyondArity(bindings.ImplicitInstanceDefinition(), bindings.EnclosingTypeDefinition, bareName, argumentTypes.Length) {
                sparseCheckpoint := plan.CreateCheckpoint()
                if TryAppendSparseNamedBareMemberCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                    ownership = ColumnarDirectCallOwnership.Planned
                    legacyWholeSubtreePlanning = false
                    return true
                }
                plan.Rollback(sparseCheckpoint)
            }
        }

        if namedPlacement.Length == argumentTypes.Length && !ColumnarNamedArgumentBinder.ApplyPlacement(argumentTypes, argumentFacts, namedPlacement) {
            legacyWholeSubtreePlanning = true
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        if TryAppendPlacedCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType) {
            return true
        }
        if argumentFacts.RequiresEmitterByRefRvalue {
            ownership = ColumnarDirectCallOwnership.NotOwned
            legacyWholeSubtreePlanning = true
            return false
        }

        // AN OMITTED TRAILING DEFAULT IS NOT AN ARITY MISMATCH, AND A POSITIONAL CALL NEVER SAID SO.
        // The tier above selects a source declaration by EXACT parameter count, so
        // `Producer.Make("a")` against `Make(a: string, d: string? = null)` found no candidate and
        // declined — in the SAME compilation, while the identical omission through a reference
        // already bound, because the runtime resolver has carried an optional-fill tier for a while.
        // The fill itself was already written and already correct: the sparse tier below places the
        // written arguments into their slots, stores each one as it is evaluated so the WRITTEN order
        // is what runs, and asks the shared constructor-default owner for every slot the call left
        // out. It was only ever reachable behind `HasNamedArgument`, so a call that named nothing
        // could not get to it. Positional calls now reach the SAME owner, after the exact-arity tier
        // has had its say, so an exact-arity overload still wins and the decline the ordinary route
        // reported is restored untouched when no candidate can be filled.
        if !ColumnarNamedArgumentBinder.HasNamedArgument(nodes, node, 1, argumentTypes.Length) {
            declinedOwnership := ownership
            declinedLegacy := legacyWholeSubtreePlanning
            declinedResult := resultType
            fillCheckpoint := plan.CreateCheckpoint()
            if TryAppendSparseNamedSiblingCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                ownership = ColumnarDirectCallOwnership.Planned
                legacyWholeSubtreePlanning = false
                return true
            }
            plan.Rollback(fillCheckpoint)
            fillCheckpoint = plan.CreateCheckpoint()
            if TryAppendSparseNamedBareMemberCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                ownership = ColumnarDirectCallOwnership.Planned
                legacyWholeSubtreePlanning = false
                return true
            }
            plan.Rollback(fillCheckpoint)
            fillCheckpoint = plan.CreateCheckpoint()
            if TryAppendSparseNamedSourceMemberCall(nodes, source, node, callee, calleeKind, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                ownership = ColumnarDirectCallOwnership.Planned
                legacyWholeSubtreePlanning = false
                return true
            }
            plan.Rollback(fillCheckpoint)
            ownership = declinedOwnership
            legacyWholeSubtreePlanning = declinedLegacy
            resultType = declinedResult
        }

        return false
    }

    // The exact-arity dispatch, unchanged, named so the default-fill retry above can run after it.
    static func TryAppendPlacedCall(nodes: ColumnarNodeTable, source: string, node: int, callee: int, calleeKind: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, checkpoint: ColumnarCodePlanCheckpoint, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        try {
            if calleeKind == ColumnarExpressionNodeKind.IdentifierExpression {
                return TryAppendBareCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType)
            }

            if calleeKind == 38 {
                receiverNode := ColumnarGenericCalleeFacts.ReceiverNode(nodes, callee)
                memberCallee := ColumnarGenericCalleeFacts.CalleeExpressionNode(nodes, callee)
                if receiverNode < 0 && ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee) == 0 && memberCallee >= 0 && nodes.Kind(memberCallee) == ColumnarExpressionNodeKind.IdentifierExpression {
                    inferredName := nodes.Text(source, memberCallee)
                    siblingFacts: ColumnarSiblingCallFacts? = null
                    if bindings.TryGetSiblingCallableAt(inferredName, nodes.SpanStart(memberCallee), out siblingFacts) && siblingFacts != null && !bindings.IsSiblingShadowedByValue(inferredName) {
                        return TryAppendSiblingCall(nodes, source, node, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, inferredName, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType)
                    }
                    enclosing := bindings.EnclosingTypeDefinition
                    if enclosing != null {
                        if TryAppendInferredGenericSourceStaticCall(nodes, source, node, enclosing.DeclaredTypeName, inferredName, enclosing, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                            return true
                        }
                        if ownership == ColumnarDirectCallOwnership.OwnedRejected {
                            return false
                        }
                    }
                }
                if TryAppendExplicitGenericSourceInstanceCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                    return true
                }
                if ownership == ColumnarDirectCallOwnership.OwnedRejected {
                    return false
                }
                if TryAppendExplicitGenericSiblingCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                    return true
                }
                if ownership == ColumnarDirectCallOwnership.OwnedRejected {
                    return false
                }
                return TryAppendExplicitGenericStaticCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType)
            }

            if calleeKind == ColumnarExpressionNodeKind.BaseMemberExpression {
                return TryAppendBaseCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType)
            }

            return TryAppendMemberCall(nodes, source, node, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType)
        } catch ex: Exception {
            plan.Rollback(checkpoint)
            throw
        }
    }

    static func TryAppendExplicitGenericSourceInstanceCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        receiverNode := ColumnarGenericCalleeFacts.ReceiverNode(nodes, callee)
        memberCallee := ColumnarGenericCalleeFacts.CalleeExpressionNode(nodes, callee)
        if receiverNode < 0 || memberCallee < 0 || nodes.Kind(memberCallee) != ColumnarExpressionNodeKind.MemberAccessExpression || nodes.ChildCount(memberCallee) != 1 {
            return false
        }
        receiverType := typeof(object)
        receiverOwnership := ColumnarDirectCallOwnership.NotOwned
        if !TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, ArgumentsAdmitPrimitiveBinary(), plan.IsMethodBodySchema(), out receiverType, out receiverOwnership) || receiverType == null {
            return false
        }
        memberName := nodes.Text(source, memberCallee)
        definition := ColumnarNamedArgumentBinder.FindReceiverDefinition(receiverType, bindings.SourceTypeDefinitions)
        if definition == null {
            return false
        }
        candidates: List<ColumnarInstanceMethodDef>? = null
        let current: ColumnarStructDef? = definition
        while current != null && candidates == null {
            current.MethodOverloads.TryGetValue(memberName, out candidates)
            current = current.BaseDef
        }
        if candidates == null {
            return false
        }

        scope := ColumnarBindingScopeFacts.Of(nodes)
        if scope == null {
            return false
        }
        methodArguments := new Type[](ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee))
        index := 0
        while index < methodArguments.Length {
            canonical := ""
            claimed := false
            resolvedArgument := typeof(object)
            if !ColumnarTypeOfPlanner.TryBuildTypeCanonical(nodes, source, ColumnarGenericCalleeFacts.TypeArgumentNode(nodes, callee, index), 0, out canonical) || !scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, canonical, bindings, out resolvedArgument, out claimed) {
                return false
            }
            methodArguments[index] = resolvedArgument
            index += 1
        }
        ownerParameters := definition.Builder.GetGenericArguments()
        ownerArguments := new Type[](0)
        if receiverType.IsGenericType {
            ownerArguments = receiverType.GetGenericArguments()
        }

        selected: ColumnarInstanceMethodDef? = null
        selectedParameters := new Type[](0)
        selectedReturn := typeof(object)
        selectedUsesParams := false
        bestScore := -1
        tied := false
        for candidate in candidates {
            generics := candidate.Generics
            if generics == null || generics.TypeParams.Length != methodArguments.Length || candidate.ParamNames.Length != candidate.ParamTypes.Length || candidate.ParamDefaultKinds.Length != candidate.ParamTypes.Length || candidate.ParamDefaultTexts.Length != candidate.ParamTypes.Length || candidate.ParamModifierKinds.Length != candidate.ParamTypes.Length {
                continue
            }
            parameters := new Type[](candidate.ParamTypes.Length)
            valid := true
            p := 0
            while p < parameters.Length {
                closedParameter := typeof(object)
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericMemberType(ownerParameters, ownerArguments, generics.TypeParams, methodArguments, candidate.ParamTypes[p], out closedParameter) {
                    valid = false
                }
                parameters[p] = closedParameter
                p += 1
            }
            closedReturn := typeof(object)
            if !valid || !ColumnarGenericConstraintPlanner.TrySubstituteGenericMemberType(ownerParameters, ownerArguments, generics.TypeParams, methodArguments, candidate.ReturnType, out closedReturn) {
                continue
            }
            score := -1
            if !TryScoreExplicitGenericBoundArguments(nodes, source, callNode, bindings, argumentTypes, argumentFacts, parameters, candidate.ParamNames, candidate.ParamDefaultKinds, candidate.ParamDefaultTexts, candidate.ParamModifierKinds, out score) {
                continue
            }
            if score > bestScore {
                bestScore = score
                selected = candidate
                selectedParameters = parameters
                selectedReturn = closedReturn
                selectedUsesParams = HasExplicitGenericParamsTail(candidate.ParamModifierKinds)
                tied = false
            } else if score >= 0 && score == bestScore {
                candidateUsesParams := HasExplicitGenericParamsTail(candidate.ParamModifierKinds)
                tieBreak := CompareExplicitGenericBoundTie(selectedUsesParams, selectedParameters.Length, candidateUsesParams, parameters.Length, argumentTypes.Length)
                if tieBreak == AnalyzerOverloadSpecificity.RightIsBetter {
                    selected = candidate
                    selectedParameters = parameters
                    selectedReturn = closedReturn
                    selectedUsesParams = candidateUsesParams
                    tied = false
                } else if tieBreak == AnalyzerOverloadSpecificity.NeitherIsBetter {
                    tied = true
                }
            }
        }
        if selected == null || tied || !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, receiverType, definition.IsReference) {
            return false
        }
        if !TryAppendBoundArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, argumentTypes, argumentFacts, selectedParameters, selected.ParamNames, selected.ParamDefaultKinds, selected.ParamDefaultTexts, selected.ParamModifierKinds) {
            return false
        }
        selectedGenerics := selected.Generics
        sourceRegistry := new Dictionary<string, ColumnarStructDef>(StringComparer.Ordinal)
        for sourceDefinition in bindings.SourceTypeDefinitions {
            sourceRegistry[sourceDefinition.DeclaredTypeName] = sourceDefinition
        }
        if selectedGenerics == null || !ColumnarGenericConstraintPlanner.TryValidateGenericSiblingConstraints(selectedGenerics.TypeParams, selectedGenerics.SpecialConstraints, selectedGenerics.BaseConstraints, selectedGenerics.InterfaceConstraints, methodArguments, methodArguments, sourceRegistry) {
            return false
        }
        definitionMethod: MethodInfo = selected.Builder
        if receiverType.IsGenericType && !receiverType.IsGenericTypeDefinition {
            definitionMethod = ColumnarClosedGenericMemberResolver.ResolveMethod(receiverType, selected.Builder)
        }
        closedMethod := definitionMethod.MakeGenericMethod(methodArguments)
        methodIndex := plan.AddMethodWithSignature(closedMethod, receiverType, selectedParameters, selectedReturn, false, selected.Builder.IsAbstract)
        plan.AppendMethodInstruction((short)(definition.IsReference ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)
        resultType = selectedReturn
        ownership = ColumnarDirectCallOwnership.Planned
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func TryGetNamedReceiverType(name: string, bindings: ColumnarFragmentBindings, out receiverType: Type): bool {
        receiverType = typeof(object)
        if bindings.Locals.ContainsKey(name) {
            receiverType = bindings.Locals[name].LocalType
            return true
        }
        if bindings.PlanLocals.ContainsKey(name) {
            receiverType = bindings.PlanLocals[name].Item2
            return true
        }
        return bindings.ParameterTypes.TryGetValue(name, out receiverType) && !receiverType.IsByRef
    }

    static func AppendNamedReceiver(name: string, receiverType: Type, isReference: bool, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan): bool {
        if bindings.Locals.ContainsKey(name) {
            local := plan.AddAmbientLocal(bindings.Locals[name])
            plan.AppendAmbientLocalInstruction((short)(isReference ? ColumnarCodePlanContract.Ldloc() : ColumnarCodePlanContract.Ldloca()), local)
            return true
        }
        if bindings.PlanLocals.ContainsKey(name) {
            local := bindings.PlanLocals[name].Item1
            plan.AppendPlanLocalInstruction((short)(isReference ? ColumnarCodePlanContract.Ldloc() : ColumnarCodePlanContract.Ldloca()), local)
            return true
        }
        if bindings.ParameterOrdinals.ContainsKey(name) {
            ordinal := bindings.ParameterOrdinals[name]
            argumentIndex := -1
            index := 0
            while index < plan.ArgumentCount {
                if plan.ArgumentOrdinals[index] == ordinal {
                    argumentIndex = index
                    break
                }
                index += 1
            }
            if argumentIndex < 0 {
                argumentIndex = plan.AddArgument(ordinal, plan.AddType(receiverType), false)
            }
            plan.AppendArgumentInstruction((short)(isReference ? ColumnarCodePlanContract.Ldarg() : ColumnarCodePlanContract.Ldarga()), argumentIndex)
            return true
        }
        return false
    }

    static func CopyArgumentFactInto(sourceFacts: ColumnarDirectCallArgumentFacts, sourceIndex: int, targetFacts: ColumnarDirectCallArgumentFacts, targetIndex: int) {
        targetFacts.SourceTypeDefinitions = sourceFacts.SourceTypeDefinitions
        targetFacts.ArgumentNodes[targetIndex] = sourceFacts.ArgumentNodes[sourceIndex]
        targetFacts.IsUnsuffixedIntegerLiteral[targetIndex] = sourceFacts.IsUnsuffixedIntegerLiteral[sourceIndex]
        targetFacts.IsNegativeIntegerLiteral[targetIndex] = sourceFacts.IsNegativeIntegerLiteral[sourceIndex]
        targetFacts.IntegerLiteralValues[targetIndex] = sourceFacts.IntegerLiteralValues[sourceIndex]
        targetFacts.IsNullLiteral[targetIndex] = sourceFacts.IsNullLiteral[sourceIndex]
        targetFacts.IsByRefArgument[targetIndex] = sourceFacts.IsByRefArgument[sourceIndex]
        targetFacts.IsInArgument[targetIndex] = sourceFacts.IsInArgument[sourceIndex]
        targetFacts.IsOutArgument[targetIndex] = sourceFacts.IsOutArgument[sourceIndex]
        targetFacts.IsIntegerConstantArrayLiteral[targetIndex] = sourceFacts.IsIntegerConstantArrayLiteral[sourceIndex]
        targetFacts.ArrayLiteralMinimumValues[targetIndex] = sourceFacts.ArrayLiteralMinimumValues[sourceIndex]
        targetFacts.ArrayLiteralMaximumValues[targetIndex] = sourceFacts.ArrayLiteralMaximumValues[sourceIndex]
        targetFacts.IsContextualGenericUnionConstruction[targetIndex] = sourceFacts.IsContextualGenericUnionConstruction[sourceIndex]
        targetFacts.ContextualGenericUnionBases[targetIndex] = sourceFacts.ContextualGenericUnionBases[sourceIndex]
        targetFacts.IsContextualLambda[targetIndex] = sourceFacts.IsContextualLambda[sourceIndex]
        targetFacts.ContextualLambdaParameterCounts[targetIndex] = sourceFacts.ContextualLambdaParameterCounts[sourceIndex]
        targetFacts.ContextualLambdaReturnsVoid[targetIndex] = sourceFacts.ContextualLambdaReturnsVoid[sourceIndex]
        targetFacts.ContextualLambdaReturnTypes[targetIndex] = sourceFacts.ContextualLambdaReturnTypes[sourceIndex]
        targetFacts.ContextualLambdaParameterTypes[targetIndex] = sourceFacts.ContextualLambdaParameterTypes[sourceIndex]
        targetFacts.ContextualLambdaInvocationArities[targetIndex] = sourceFacts.ContextualLambdaInvocationArities[sourceIndex]
    }

    static func TryAppendSparseNamedSiblingCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, calleeKind: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        if calleeKind != ColumnarExpressionNodeKind.IdentifierExpression {
            return false
        }
        name := nodes.Text(source, callee)
        facts: ColumnarSiblingCallFacts? = null
        if !bindings.TryGetSiblingCallableAt(name, nodes.SpanStart(callee), out facts) || facts == null || facts.TypeParameterCount != 0 || facts.ParameterTypes.Length <= argumentTypes.Length || facts.ParameterNames.Length != facts.ParameterTypes.Length || facts.ParameterDefaultKinds.Length != facts.ParameterTypes.Length || facts.ParameterDefaultTexts.Length != facts.ParameterTypes.Length {
            return false
        }

        placement := new int[](0)
        claimed := new bool[](0)
        if !ColumnarNamedArgumentBinder.TryPlaceSparse(nodes, source, callNode, 1, argumentTypes.Length, facts.ParameterNames, out placement, out claimed) {
            return false
        }
        slot := 0
        while slot < claimed.Length {
            if !claimed[slot] && facts.ParameterDefaultKinds[slot] < 0 {
                return false
            }
            slot += 1
        }

        locals := new int[](facts.ParameterTypes.Length)
        Array.Fill(locals, -1)
        written := 0
        while written < argumentTypes.Length {
            parameterSlot := placement[written]
            singleTypes := new Type[](1)
            singleTypes[0] = argumentTypes[written]
            singleParameters := new Type[](1)
            singleParameters[0] = facts.ParameterTypes[parameterSlot]
            singleFacts := CopyArgumentFact(argumentFacts, written)
            if ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(singleParameters, singleTypes, singleFacts) < 0 || singleFacts.IsByRefArgument[0] || !AppendArgumentSlot(nodes, source, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), singleTypes, singleParameters, singleFacts, 0, 0) {
                return false
            }
            local := plan.DeclarePlanLocal(plan.AddType(singleParameters[0]))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), local)
            locals[parameterSlot] = local
            written += 1
        }

        slot = 0
        while slot < facts.ParameterTypes.Length {
            if locals[slot] >= 0 {
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), locals[slot])
            } else if !ColumnarConstructionPlanner.TryAppendConstructorDefault(nodes, plan, facts.ParameterTypes[slot], facts.ParameterDefaultKinds[slot], facts.ParameterDefaultTexts[slot], bindings) {
                return false
            }
            slot += 1
        }

        declaringType := facts.Method.DeclaringType
        if declaringType == null {
            return false
        }
        methodIndex := plan.AddMethodWithSignature(facts.Method, declaringType, facts.ParameterTypes, facts.ReturnType, true, false)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        resultType = facts.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func CopyArgumentFact(sourceFacts: ColumnarDirectCallArgumentFacts, index: int): ColumnarDirectCallArgumentFacts {
        copy := ColumnarDirectCallArgumentFacts.Empty(1)
        copy.SourceTypeDefinitions = sourceFacts.SourceTypeDefinitions
        copy.ArgumentNodes[0] = sourceFacts.ArgumentNodes[index]
        copy.IsUnsuffixedIntegerLiteral[0] = sourceFacts.IsUnsuffixedIntegerLiteral[index]
        copy.IsNegativeIntegerLiteral[0] = sourceFacts.IsNegativeIntegerLiteral[index]
        copy.IntegerLiteralValues[0] = sourceFacts.IntegerLiteralValues[index]
        copy.IsNullLiteral[0] = sourceFacts.IsNullLiteral[index]
        copy.IsByRefArgument[0] = sourceFacts.IsByRefArgument[index]
        copy.IsInArgument[0] = sourceFacts.IsInArgument[index]
        copy.IsOutArgument[0] = sourceFacts.IsOutArgument[index]
        copy.IsIntegerConstantArrayLiteral[0] = sourceFacts.IsIntegerConstantArrayLiteral[index]
        copy.ArrayLiteralMinimumValues[0] = sourceFacts.ArrayLiteralMinimumValues[index]
        copy.ArrayLiteralMaximumValues[0] = sourceFacts.ArrayLiteralMaximumValues[index]
        copy.IsContextualGenericUnionConstruction[0] = sourceFacts.IsContextualGenericUnionConstruction[index]
        copy.ContextualGenericUnionBases[0] = sourceFacts.ContextualGenericUnionBases[index]
        copy.IsContextualLambda[0] = sourceFacts.IsContextualLambda[index]
        copy.ContextualLambdaParameterCounts[0] = sourceFacts.ContextualLambdaParameterCounts[index]
        copy.ContextualLambdaReturnsVoid[0] = sourceFacts.ContextualLambdaReturnsVoid[index]
        copy.ContextualLambdaReturnTypes[0] = sourceFacts.ContextualLambdaReturnTypes[index]
        copy.ContextualLambdaParameterTypes[0] = sourceFacts.ContextualLambdaParameterTypes[index]
        copy.ContextualLambdaInvocationArities[0] = sourceFacts.ContextualLambdaInvocationArities[index]
        return copy
    }

    // DOES A SOURCE METHOD OF THIS NAME, DECLARED ON THE CURRENT TYPE ITSELF, TAKE MORE PARAMETERS THAN
    // THE CALL WROTE? The question the bare-call entry gate asks before the fill tier is reached: only
    // such a declaration can be completed with trailing defaults.
    static func HasBareDeclarationBeyondArity(currentDefinition: ColumnarStructDef?, enclosingDefinition: ColumnarStructDef?, memberName: string, argumentCount: int): bool {
        if currentDefinition != null {
            instances: List<ColumnarInstanceMethodDef>? = null
            if currentDefinition.MethodOverloads.TryGetValue(memberName, out instances) && instances != null {
                for instanceDefinition in instances {
                    if instanceDefinition.ParamTypes.Length > argumentCount {
                        return true
                    }
                }
            }
        }

        if enclosingDefinition != null {
            statics: List<ColumnarStaticMethodDef>? = null
            if enclosingDefinition.StaticMethods.TryGetValue(memberName, out statics) && statics != null {
                for staticMethod in statics {
                    if staticMethod.ParamTypes.Length > argumentCount {
                        return true
                    }
                }
            }
        }

        return false
    }

    // AN OMITTED DEFAULT ON A BARE CALL. `Show(a)` written inside the type that declares
    // `Show(a, b = "-")` fills `b` exactly as `Svc.Show(a)` and `svc.Show(a)` do: the same placement,
    // the same written-order evaluation through locals, and the same constructor-default owner for each
    // slot the call left out. The qualified spellings have their own tiers (`SourceMemberCall` for a
    // receiver or an owner name) and a bare name reached none of them, so it declined as
    // `emit.call.bare-unresolved` (GitHub #238).
    //
    // THE CANDIDATE SET IS THE CURRENT TYPE'S OWN. An instance method needs the implicit receiver, so it
    // is offered only where a current instance exists, and `this.Show(a)` offers no static. A name
    // declared on a BASE class only is left to the tiers that already own inherited members, as is a
    // generic, `params` or by-ref candidate. A local, parameter or sibling of the same name keeps the
    // call, since the bare name is not this member there.
    static func TryAppendSparseNamedBareMemberCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, calleeKind: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        if calleeKind != ColumnarExpressionNodeKind.IdentifierExpression || nodes.ChildCount(callee) != 0 {
            return false
        }

        memberName := nodes.Text(source, callee)
        explicitThis := ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(nodes, source, callee)
        if memberName.Length == 0 || (!explicitThis && (bindings.IsValueBinding(memberName) || bindings.HasSiblingCallable(memberName))) {
            return false
        }

        selections := new List<ColumnarSourceDirectCallSelection>()
        parameterNames := new List<string[]>()
        defaultKinds := new List<int[]>()
        defaultTexts := new List<string[]>()

        currentDefinition := bindings.ImplicitInstanceDefinition()
        currentType := bindings.ImplicitInstanceType()
        if currentDefinition != null && currentType != null && !currentDefinition.IsInterface {
            instances: List<ColumnarInstanceMethodDef>? = null
            if currentDefinition.MethodOverloads.TryGetValue(memberName, out instances) && instances != null {
                closedInstance := ColumnarSourceDirectCallResolver.ExactSourceTypeMatch(currentDefinition, currentType)
                for instanceDefinition in instances {
                    if instanceDefinition.Generics != null || ColumnarSourceDirectCallResolver.IsExcludedInstanceDefinition(instanceDefinition) || instanceDefinition.ParamTypes.Length < argumentTypes.Length || instanceDefinition.ParamNames.Length != instanceDefinition.ParamTypes.Length || instanceDefinition.ParamDefaultKinds.Length != instanceDefinition.ParamTypes.Length || instanceDefinition.ParamDefaultTexts.Length != instanceDefinition.ParamTypes.Length {
                        continue
                    }

                    parameters := ColumnarSourceDirectCallResolver.ResolveParameterTypes(instanceDefinition.ParamTypes, currentType, closedInstance)
                    selections.Add(ColumnarSourceDirectCallResolver.SelectedInstance(currentDefinition, currentDefinition, currentType, currentType, closedInstance, instanceDefinition, parameters))
                    parameterNames.Add(instanceDefinition.ParamNames)
                    defaultKinds.Add(instanceDefinition.ParamDefaultKinds)
                    defaultTexts.Add(instanceDefinition.ParamDefaultTexts)
                }
            }
        }

        enclosing := bindings.EnclosingTypeDefinition
        if !explicitThis && enclosing != null {
            statics: List<ColumnarStaticMethodDef>? = null
            if enclosing.StaticMethods.TryGetValue(memberName, out statics) && statics != null {
                enclosingType: Type = enclosing.Builder
                closedStatic := ColumnarSourceDirectCallResolver.ExactSourceTypeMatch(enclosing, enclosingType)
                for staticMethod in statics {
                    if staticMethod.Generics != null || ColumnarSourceDirectCallResolver.IsExcludedStaticDefinition(staticMethod) || staticMethod.ParamTypes.Length < argumentTypes.Length || staticMethod.ParamNames.Length != staticMethod.ParamTypes.Length || staticMethod.ParamDefaultKinds.Length != staticMethod.ParamTypes.Length || staticMethod.ParamDefaultTexts.Length != staticMethod.ParamTypes.Length {
                        continue
                    }

                    parameters := ColumnarSourceDirectCallResolver.ResolveParameterTypes(staticMethod.ParamTypes, enclosingType, closedStatic)
                    selections.Add(ColumnarSourceDirectCallResolver.SelectedStatic(enclosing, enclosing, enclosingType, closedStatic, staticMethod, parameters))
                    parameterNames.Add(staticMethod.ParamNames)
                    defaultKinds.Add(staticMethod.ParamDefaultKinds)
                    defaultTexts.Add(staticMethod.ParamDefaultTexts)
                }
            }
        }

        applicableIndexes := new List<int>()
        applicablePlacements := new List<int[]>()
        applicableClaimed := new List<bool[]>()
        candidateIndex := 0
        while candidateIndex < selections.Count {
            selection := selections[candidateIndex]
            placement := new int[](0)
            claimed := new bool[](0)
            if !ColumnarNamedArgumentBinder.TryPlaceSparse(nodes, source, callNode, 1, argumentTypes.Length, parameterNames[candidateIndex], out placement, out claimed) {
                candidateIndex += 1
                continue
            }

            fillable := true
            slot := 0
            while slot < selection.ParameterTypes.Length {
                if !claimed[slot] && !ColumnarConstructionPlanner.CanUseConstructorDefault(nodes, selection.ParameterTypes[slot], defaultKinds[candidateIndex][slot], defaultTexts[candidateIndex][slot], bindings) {
                    fillable = false
                }
                slot += 1
            }
            written := 0
            while fillable && written < argumentTypes.Length {
                expected := new Type[](1)
                expected[0] = selection.ParameterTypes[placement[written]]
                actual := new Type[](1)
                actual[0] = argumentTypes[written]
                scorePart := ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(expected, actual, CopyArgumentFact(argumentFacts, written))
                if scorePart < 0 {
                    fillable = false
                }
                written += 1
            }
            if fillable {
                applicableIndexes.Add(candidateIndex)
                applicablePlacements.Add(placement)
                applicableClaimed.Add(claimed)
            }
            candidateIndex += 1
        }

        if applicableIndexes.Count == 0 {
            return false
        }

        // BETTER FUNCTION MEMBER IS A PARTIAL ORDER: compare each written argument's conversion
        // pairwise, then apply the fewer-defaults tie-break only when neither candidate wins on
        // conversions. Summing conversion scores can incorrectly pick a candidate that wins one
        // argument and loses another, and a running winner makes that answer depend on declaration
        // order. Keep the complete applicable set and ask the shared maximal-set selector.
        selectedSparseIndex := 0
        if applicableIndexes.Count > 1 {
            comparisons := new int[applicableIndexes.Count * applicableIndexes.Count]
            comparisonRow := 0
            while comparisonRow < applicableIndexes.Count {
                comparisonColumn := 0
                while comparisonColumn < applicableIndexes.Count {
                    if comparisonRow != comparisonColumn {
                        leftCandidate := applicableIndexes[comparisonRow]
                        rightCandidate := applicableIndexes[comparisonColumn]
                        comparisons[comparisonRow * applicableIndexes.Count + comparisonColumn] = CompareSparseBareCandidates(
                            selections[leftCandidate].ParameterTypes,
                            applicablePlacements[comparisonRow],
                            applicableClaimed[comparisonRow],
                            selections[rightCandidate].ParameterTypes,
                            applicablePlacements[comparisonColumn],
                            applicableClaimed[comparisonColumn],
                            argumentTypes,
                            argumentFacts
                        )
                    }
                    comparisonColumn += 1
                }
                comparisonRow += 1
            }

            maximal := AnalyzerOverloadSpecificity.FindMaximalIndexes(comparisons, applicableIndexes.Count)
            if maximal.Count != 1 {
                return false
            }
            selectedSparseIndex = maximal[0]
        }

        selectedIndex := applicableIndexes[selectedSparseIndex]
        selectedPlacement := applicablePlacements[selectedSparseIndex]
        selectedClaimed := applicableClaimed[selectedSparseIndex]

        selected := selections[selectedIndex]
        method := selected.Method
        if method == null {
            return false
        }

        if !selected.IsStatic {
            AppendImplicitReceiver(plan, bindings, selected)
        }

        locals := new int[](selected.ParameterTypes.Length)
        Array.Fill(locals, -1)
        written := 0
        while written < argumentTypes.Length {
            slot := selectedPlacement[written]
            expected := new Type[](1)
            expected[0] = selected.ParameterTypes[slot]
            actual := new Type[](1)
            actual[0] = argumentTypes[written]
            oneFacts := CopyArgumentFact(argumentFacts, written)
            if oneFacts.IsByRefArgument[0] || !AppendArgumentSlot(nodes, source, bindings, handles, plan, callFragment, depth + 1, true, actual, expected, oneFacts, 0, 0) {
                return false
            }
            local := plan.DeclarePlanLocal(plan.AddType(expected[0]))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), local)
            locals[slot] = local
            written += 1
        }
        slot := 0
        while slot < selected.ParameterTypes.Length {
            if selectedClaimed[slot] {
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), locals[slot])
            } else if !ColumnarConstructionPlanner.TryAppendConstructorDefault(nodes, plan, selected.ParameterTypes[slot], defaultKinds[selectedIndex][slot], defaultTexts[selectedIndex][slot], bindings) {
                return false
            }
            slot += 1
        }

        methodIndex := plan.AddMethodWithSignature(method, selected.DeclaringType, selected.ParameterTypes, selected.ReturnType, selected.IsStatic, selected.IsAbstract)
        plan.AppendMethodInstruction((short)(selected.Dispatch == ColumnarSourceDirectCallDispatch.CallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)
        resultType = selected.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func TryAppendSparseNamedSourceMemberCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, calleeKind: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        if calleeKind != ColumnarExpressionNodeKind.MemberAccessExpression || nodes.ChildCount(callee) != 1 {
            return false
        }
        receiverNode := nodes.Child(callee, 0)
        ownerName := ""
        rootName := ""
        if ColumnarPlannerSupport.TryGetQualifiedName(nodes, source, receiverNode, 0, true, out ownerName, out rootName) && !bindings.IsValueBinding(rootName) && !bindings.IsCallable(rootName) {
            scope := ColumnarBindingScopeFacts.Of(nodes)
            exactOwnerName := ownerName
            ownerBlocked := false
            if scope == null || scope.TryResolveSourceStaticOwner(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out exactOwnerName, out ownerBlocked) {
                owner := FindExactSourceOwner(exactOwnerName, bindings.SourceTypeDefinitions)
                if owner != null {
                    return TryAppendSparseNamedSourceStaticCall(nodes, source, callNode, nodes.Text(source, callee), owner, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType)
                }
            }
        }
        receiverType := typeof(object)
        receiverOwnership := ColumnarDirectCallOwnership.NotOwned
        if !TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, ArgumentsAdmitPrimitiveBinary(), plan.IsMethodBodySchema(), out receiverType, out receiverOwnership) {
            return false
        }
        definition := ColumnarNamedArgumentBinder.FindReceiverDefinition(receiverType, bindings.SourceTypeDefinitions)
        if definition == null {
            return false
        }
        memberName := nodes.Text(source, callee)
        candidates := new List<ColumnarInstanceMethodDef>()
        let current: ColumnarStructDef? = definition
        while current != null {
            foundAtLevel := false
            single: ColumnarInstanceMethodDef? = null
            if current.Methods.TryGetValue(memberName, out single) && single != null {
                candidates.Add(single)
                foundAtLevel = true
            }
            overloads: List<ColumnarInstanceMethodDef>? = null
            if current.MethodOverloads.TryGetValue(memberName, out overloads) {
                for overload in overloads {
                    candidates.Add(overload)
                }
                foundAtLevel = true
            }
            // Ordinary member lookup stops at the first declaration level containing the name.
            // A base method cannot re-enter the set merely because a derived overload needs defaults.
            if foundAtLevel {
                break
            }
            current = current.BaseDef
        }

        selected: ColumnarInstanceMethodDef? = null
        selectedPlacement := new int[](0)
        selectedClaimed := new bool[](0)
        bestScore := -1
        tied := false
        for candidate in candidates {
            placement := new int[](0)
            claimed := new bool[](0)
            if candidate.Generics != null || candidate.ParamTypes.Length <= argumentTypes.Length || candidate.ParamNames.Length != candidate.ParamTypes.Length || candidate.ParamDefaultKinds.Length != candidate.ParamTypes.Length || candidate.ParamDefaultTexts.Length != candidate.ParamTypes.Length || !ColumnarNamedArgumentBinder.TryPlaceSparse(nodes, source, callNode, 1, argumentTypes.Length, candidate.ParamNames, out placement, out claimed) {
                continue
            }
            fillable := true
            score := 0
            slot := 0
            while slot < candidate.ParamTypes.Length {
                if !claimed[slot] && !ColumnarConstructionPlanner.CanUseConstructorDefault(nodes, candidate.ParamTypes[slot], candidate.ParamDefaultKinds[slot], candidate.ParamDefaultTexts[slot], bindings) {
                    fillable = false
                }
                slot += 1
            }
            written := 0
            while fillable && written < argumentTypes.Length {
                expected := new Type[](1)
                expected[0] = candidate.ParamTypes[placement[written]]
                actual := new Type[](1)
                actual[0] = argumentTypes[written]
                scorePart := ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(expected, actual, CopyArgumentFact(argumentFacts, written))
                if scorePart < 0 {
                    fillable = false
                } else {
                    score += scorePart
                }
                written += 1
            }
            if !fillable {
                continue
            }
            if score > bestScore {
                bestScore = score
                selected = candidate
                selectedPlacement = placement
                selectedClaimed = claimed
                tied = false
            } else if score == bestScore && selected != null && !Object.ReferenceEquals(selected.Builder, candidate.Builder) {
                tied = true
            }
        }
        if selected == null || tied || !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, receiverType, definition.IsReference) {
            return false
        }

        locals := new int[](selected.ParamTypes.Length)
        Array.Fill(locals, -1)
        written := 0
        while written < argumentTypes.Length {
            slot := selectedPlacement[written]
            expected := new Type[](1)
            expected[0] = selected.ParamTypes[slot]
            actual := new Type[](1)
            actual[0] = argumentTypes[written]
            oneFacts := CopyArgumentFact(argumentFacts, written)
            if oneFacts.IsByRefArgument[0] || !AppendArgumentSlot(nodes, source, bindings, handles, plan, callFragment, depth + 1, true, actual, expected, oneFacts, 0, 0) {
                return false
            }
            local := plan.DeclarePlanLocal(plan.AddType(expected[0]))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), local)
            locals[slot] = local
            written += 1
        }
        slot := 0
        while slot < selected.ParamTypes.Length {
            if selectedClaimed[slot] {
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), locals[slot])
            } else if !ColumnarConstructionPlanner.TryAppendConstructorDefault(nodes, plan, selected.ParamTypes[slot], selected.ParamDefaultKinds[slot], selected.ParamDefaultTexts[slot], bindings) {
                return false
            }
            slot += 1
        }
        declaringType := selected.Builder.DeclaringType
        if declaringType == null {
            return false
        }
        methodIndex := plan.AddMethodWithSignature(selected.Builder, declaringType, selected.ParamTypes, selected.ReturnType, false, selected.Builder.IsAbstract)
        plan.AppendMethodInstruction((short)(definition.IsReference ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)
        resultType = selected.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func TryAppendSparseNamedSourceStaticCall(nodes: ColumnarNodeTable, source: string, callNode: int, memberName: string, owner: ColumnarStructDef, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        candidates: List<ColumnarStaticMethodDef>? = null
        if !owner.StaticMethods.TryGetValue(memberName, out candidates) || candidates == null {
            return false
        }
        selected: ColumnarStaticMethodDef? = null
        selectedPlacement := new int[](0)
        selectedClaimed := new bool[](0)
        bestScore := -1
        tied := false
        for candidate in candidates {
            placement := new int[](0)
            claimed := new bool[](0)
            if candidate.Generics != null || candidate.ParamTypes.Length <= argumentTypes.Length || candidate.ParamNames.Length != candidate.ParamTypes.Length || candidate.ParamDefaultKinds.Length != candidate.ParamTypes.Length || candidate.ParamDefaultTexts.Length != candidate.ParamTypes.Length || !ColumnarNamedArgumentBinder.TryPlaceSparse(nodes, source, callNode, 1, argumentTypes.Length, candidate.ParamNames, out placement, out claimed) {
                continue
            }
            fillable := true
            score := 0
            slot := 0
            while slot < candidate.ParamTypes.Length {
                if !claimed[slot] && !ColumnarConstructionPlanner.CanUseConstructorDefault(nodes, candidate.ParamTypes[slot], candidate.ParamDefaultKinds[slot], candidate.ParamDefaultTexts[slot], bindings) {
                    fillable = false
                }
                slot += 1
            }
            written := 0
            while fillable && written < argumentTypes.Length {
                expected := new Type[](1)
                expected[0] = candidate.ParamTypes[placement[written]]
                actual := new Type[](1)
                actual[0] = argumentTypes[written]
                scorePart := ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(expected, actual, CopyArgumentFact(argumentFacts, written))
                if scorePart < 0 {
                    fillable = false
                } else {
                    score += scorePart
                }
                written += 1
            }
            if !fillable {
                continue
            }
            if score > bestScore {
                bestScore = score
                selected = candidate
                selectedPlacement = placement
                selectedClaimed = claimed
                tied = false
            } else if score == bestScore && selected != null && !Object.ReferenceEquals(selected.Builder, candidate.Builder) {
                tied = true
            }
        }
        if selected == null || tied {
            return false
        }
        locals := new int[](selected.ParamTypes.Length)
        Array.Fill(locals, -1)
        written := 0
        while written < argumentTypes.Length {
            slot := selectedPlacement[written]
            expected := new Type[](1)
            expected[0] = selected.ParamTypes[slot]
            actual := new Type[](1)
            actual[0] = argumentTypes[written]
            oneFacts := CopyArgumentFact(argumentFacts, written)
            if oneFacts.IsByRefArgument[0] || !AppendArgumentSlot(nodes, source, bindings, handles, plan, callFragment, depth + 1, true, actual, expected, oneFacts, 0, 0) {
                return false
            }
            local := plan.DeclarePlanLocal(plan.AddType(expected[0]))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), local)
            locals[slot] = local
            written += 1
        }
        slot := 0
        while slot < selected.ParamTypes.Length {
            if selectedClaimed[slot] {
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), locals[slot])
            } else if !ColumnarConstructionPlanner.TryAppendConstructorDefault(nodes, plan, selected.ParamTypes[slot], selected.ParamDefaultKinds[slot], selected.ParamDefaultTexts[slot], bindings) {
                return false
            }
            slot += 1
        }
        declaringType := selected.Builder.DeclaringType
        if declaringType == null {
            return false
        }
        methodIndex := plan.AddMethodWithSignature(selected.Builder, declaringType, selected.ParamTypes, selected.ReturnType, true, false)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        resultType = selected.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func TryAppendSparseNamedRuntimeMemberCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, calleeKind: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        if calleeKind != ColumnarExpressionNodeKind.MemberAccessExpression || nodes.ChildCount(callee) != 1 {
            return false
        }
        memberName := nodes.Text(source, callee)
        receiverNode := nodes.Child(callee, 0)
        lookupType := typeof(object)
        isStatic := false
        ownerName := ""
        rootName := ""
        scope := ColumnarBindingScopeFacts.Of(nodes)
        if ColumnarPlannerSupport.TryGetQualifiedName(nodes, source, receiverNode, 0, true, out ownerName, out rootName) && !bindings.IsValueBinding(rootName) && !bindings.IsCallable(rootName) && scope != null && scope.TryResolveExternalStaticOwnerType(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out lookupType) {
            isStatic = true
        } else {
            receiverOwnership := ColumnarDirectCallOwnership.NotOwned
            if !TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, ArgumentsAdmitPrimitiveBinary(), plan.IsMethodBodySchema(), out lookupType, out receiverOwnership) || ColumnarNamedArgumentBinder.FindReceiverDefinition(lookupType, bindings.SourceTypeDefinitions) != null {
                return false
            }
        }
        if !ColumnarNamedArgumentBinder.IsReflectable(lookupType) {
            return false
        }

        selected: MethodInfo? = null
        selectedTypes := new Type[](0)
        selectedPlacement := new int[](0)
        selectedClaimed := new bool[](0)
        bestScore := -1
        tied := false
        exactDeclaresName := false
        for declaredMethod in lookupType.GetMethods(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static | BindingFlags.DeclaredOnly) {
            if declaredMethod.Name == memberName && declaredMethod.IsStatic == isStatic {
                exactDeclaresName = true
                break
            }
        }
        for method in lookupType.GetMethods() {
            parameters := method.GetParameters()
            if method.Name != memberName || method.IsStatic != isStatic || (exactDeclaresName && method.DeclaringType != lookupType) || method.ContainsGenericParameters || parameters.Length <= argumentTypes.Length {
                continue
            }
            parameterNames := ColumnarNamedArgumentBinder.ReflectedParameterNames(method)
            parameterTypes := new Type[](parameters.Length)
            index := 0
            while index < parameters.Length {
                parameterTypes[index] = parameters[index].ParameterType
                index += 1
            }
            placement := new int[](0)
            claimed := new bool[](0)
            if !ColumnarNamedArgumentBinder.TryPlaceSparse(nodes, source, callNode, 1, argumentTypes.Length, parameterNames, out placement, out claimed) {
                continue
            }
            fillable := true
            score := 0
            slot := 0
            while slot < parameterTypes.Length {
                if !claimed[slot] && !ColumnarExtensionMethodResolver.CanFillOptional(parameters[slot], parameterTypes[slot]) {
                    fillable = false
                }
                slot += 1
            }
            written := 0
            while fillable && written < argumentTypes.Length {
                expected := new Type[](1)
                expected[0] = parameterTypes[placement[written]]
                actual := new Type[](1)
                actual[0] = argumentTypes[written]
                scorePart := ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(expected, actual, CopyArgumentFact(argumentFacts, written))
                if scorePart < 0 {
                    fillable = false
                } else {
                    score += scorePart
                }
                written += 1
            }
            if !fillable {
                continue
            }
            if score > bestScore {
                bestScore = score
                selected = method
                selectedTypes = parameterTypes
                selectedPlacement = placement
                selectedClaimed = claimed
                tied = false
            } else if score == bestScore && selected != null && !Object.ReferenceEquals(selected, method) {
                tied = true
            }
        }
        if selected == null || tied {
            return false
        }
        if !isStatic && !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, lookupType, !lookupType.IsValueType) {
            return false
        }
        locals := new int[](selectedTypes.Length)
        Array.Fill(locals, -1)
        written := 0
        while written < argumentTypes.Length {
            slot := selectedPlacement[written]
            expected := new Type[](1)
            expected[0] = selectedTypes[slot]
            actual := new Type[](1)
            actual[0] = argumentTypes[written]
            oneFacts := CopyArgumentFact(argumentFacts, written)
            if oneFacts.IsByRefArgument[0] || !AppendArgumentSlot(nodes, source, bindings, handles, plan, callFragment, depth + 1, true, actual, expected, oneFacts, 0, 0) {
                return false
            }
            local := plan.DeclarePlanLocal(plan.AddType(expected[0]))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), local)
            locals[slot] = local
            written += 1
        }
        parameters := selected.GetParameters()
        emitSlot := 0
        while emitSlot < selectedTypes.Length {
            if selectedClaimed[emitSlot] {
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), locals[emitSlot])
            } else if !ColumnarExtensionMethodResolver.TryAppendOptionalDefault(plan, parameters[emitSlot], selectedTypes[emitSlot]) {
                return false
            }
            emitSlot += 1
        }
        declaringType := selected.DeclaringType
        if declaringType == null {
            return false
        }
        methodIndex := plan.AddMethodWithSignature(selected, declaringType, selectedTypes, selected.ReturnType, isStatic, selected.IsAbstract)
        plan.AppendMethodInstruction((short)(!isStatic && !lookupType.IsValueType ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)
        resultType = selected.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func TryFlattenAgreedInPositionNames(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, calleeKind: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, depth: int, methodBodySchema: bool, arity: int, out placement: int[]): bool {
        placement = new int[](0)
        candidates := new List<string[]>()
        if calleeKind == ColumnarExpressionNodeKind.IdentifierExpression {
            bareName := nodes.Text(source, callee)
            siblingFacts: ColumnarSiblingCallFacts? = null
            if bindings.TryGetSiblingCallableAt(bareName, nodes.SpanStart(callee), out siblingFacts) && siblingFacts != null {
                ColumnarNamedArgumentBinder.AddCandidate(candidates, siblingFacts.ParameterNames, arity)
            }
            ColumnarNamedArgumentBinder.CollectSourceInstanceParameterNames(bindings.ImplicitInstanceDefinition(), bareName, arity, candidates)
            ColumnarNamedArgumentBinder.CollectSourceStaticParameterNames(bindings.EnclosingTypeDefinition, bareName, arity, candidates)
            return ColumnarNamedArgumentBinder.TryAgreedPlacement(nodes, source, callNode, 1, arity, candidates, out placement)
        }

        if calleeKind == 38 {
            genericName := nodes.Text(source, callee)
            siblingFacts: ColumnarSiblingCallFacts? = null
            if genericName.IndexOf(".", StringComparison.Ordinal) < 0 && bindings.TryGetSiblingCallableAt(genericName, GenericCalleeOffset(nodes, callee), out siblingFacts) && siblingFacts != null && siblingFacts.TypeParameterCount == ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee) {
                ColumnarNamedArgumentBinder.AddCandidate(candidates, siblingFacts.ParameterNames, arity)
            }
            return ColumnarNamedArgumentBinder.TryAgreedPlacement(nodes, source, callNode, 1, arity, candidates, out placement)
        }

        if calleeKind == ColumnarExpressionNodeKind.BaseMemberExpression {
            current := bindings.CurrentInstance
            if current != null && current.SourceDefinition != null {
                ColumnarNamedArgumentBinder.CollectSourceInstanceParameterNames(current.SourceDefinition.BaseDef, nodes.Text(source, callee), arity, candidates)
                ColumnarNamedArgumentBinder.CollectReflectedParameterNames(current.SourceDefinition.ExactBaseType, nodes.Text(source, callee), arity, false, candidates)
            }
            return ColumnarNamedArgumentBinder.TryAgreedPlacement(nodes, source, callNode, 1, arity, candidates, out placement)
        }

        if calleeKind != ColumnarExpressionNodeKind.MemberAccessExpression || nodes.ChildCount(callee) != 1 {
            return false
        }
        memberName := nodes.Text(source, callee)
        receiverNode := nodes.Child(callee, 0)
        extensionScope := ColumnarBindingScopeFacts.Of(nodes)
        if extensionScope != null {
            for extension in extensionScope.ExtensionCandidates(memberName) {
                ColumnarNamedArgumentBinder.AddCandidate(candidates, ColumnarNamedArgumentBinder.ReflectedExtensionParameterNames(extension.Method), arity)
            }
        }
        ownerName := ""
        rootName := ""
        if ColumnarPlannerSupport.TryGetQualifiedName(nodes, source, receiverNode, 0, true, out ownerName, out rootName) && !bindings.IsValueBinding(rootName) && !bindings.IsCallable(rootName) {
            scope := ColumnarBindingScopeFacts.Of(nodes)
            exactSourceOwnerName := ownerName
            sourceOwnerBlocked := false
            if scope == null || scope.TryResolveSourceStaticOwner(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out exactSourceOwnerName, out sourceOwnerBlocked) {
                ColumnarNamedArgumentBinder.CollectSourceStaticParameterNames(FindExactSourceOwner(exactSourceOwnerName, bindings.SourceTypeDefinitions), memberName, arity, candidates)
            }
            externalOwnerType := typeof(object)
            if scope != null && scope.TryResolveExternalStaticOwnerType(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out externalOwnerType) {
                ColumnarNamedArgumentBinder.CollectReflectedParameterNames(externalOwnerType, memberName, arity, true, candidates)
            }
        }
        receiverType := typeof(object)
        receiverOwnership := ColumnarDirectCallOwnership.NotOwned
        if TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, ArgumentsAdmitPrimitiveBinary(), methodBodySchema, out receiverType, out receiverOwnership) {
            ColumnarNamedArgumentBinder.CollectSourceInstanceParameterNames(ColumnarNamedArgumentBinder.FindReceiverDefinition(receiverType, bindings.SourceTypeDefinitions), memberName, arity, candidates)
            ColumnarNamedArgumentBinder.CollectReflectedParameterNames(receiverType, memberName, arity, false, candidates)
        }
        return ColumnarNamedArgumentBinder.TryAgreedPlacement(nodes, source, callNode, 1, arity, candidates, out placement)
    }

    // THE SIGNATURES A CALL'S NAMES COULD BE PLACED AGAINST, gathered from the same declaration
    // registries the arms below select from -- never from a second lookup of their own. A bare name
    // reaches a sibling free function, an instance method of the body's own type, or a static of the
    // enclosing type; a member access reaches the members of its receiver's type, source or external;
    // a `base.M(...)` reaches the base declaration. Whichever of those the call turns out to be, its
    // parameter names are in this set, and the placement is accepted only when every candidate that
    // admits the written names agrees on it.
    static func TryPlaceNamedCallArguments(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, calleeKind: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, depth: int, methodBodySchema: bool, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out placement: int[]): bool {
        placement = new int[](0)
        candidates := new List<ColumnarNamedArgumentCandidate>()
        arity := argumentTypes.Length

        if calleeKind == ColumnarExpressionNodeKind.IdentifierExpression {
            bareName := nodes.Text(source, callee)
            siblingFacts: ColumnarSiblingCallFacts? = null
            if bindings.TryGetSiblingCallableAt(bareName, nodes.SpanStart(callee), out siblingFacts) && siblingFacts != null {
                ColumnarNamedArgumentBinder.AddTypedCandidate(candidates, siblingFacts.ParameterNames, siblingFacts.ParameterTypes, arity)
            }

            ColumnarNamedArgumentBinder.CollectSourceInstanceCandidates(bindings.ImplicitInstanceDefinition(), bareName, arity, candidates)

            ColumnarNamedArgumentBinder.CollectSourceStaticCandidates(bindings.EnclosingTypeDefinition, bareName, arity, candidates)
            delegateType := typeof(object)
            if candidates.Count == 0 && ColumnarBoundIdentifierPlanner.TryGetBoundType(nodes, source, callee, bindings, out delegateType) && IsDelegateValueType(delegateType) {
                ColumnarNamedArgumentBinder.CollectReflectedCandidates(delegateType, "Invoke", arity, false, candidates)
            }
            return ColumnarNamedArgumentBinder.TryBestPlacement(nodes, source, callNode, 1, argumentTypes, argumentFacts, candidates, out placement)
        }

        if calleeKind == 38 {
            genericName := nodes.Text(source, callee)
            siblingFacts: ColumnarSiblingCallFacts? = null
            if genericName.IndexOf(".", StringComparison.Ordinal) < 0 && bindings.TryGetSiblingCallableAt(genericName, GenericCalleeOffset(nodes, callee), out siblingFacts) && siblingFacts != null && siblingFacts.TypeParameterCount == ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee) {
                ColumnarNamedArgumentBinder.AddTypedCandidate(candidates, siblingFacts.ParameterNames, siblingFacts.ParameterTypes, arity)
            }
            return ColumnarNamedArgumentBinder.TryBestPlacement(nodes, source, callNode, 1, argumentTypes, argumentFacts, candidates, out placement)
        }

        if calleeKind == ColumnarExpressionNodeKind.BaseMemberExpression {
            currentInstance := bindings.CurrentInstance
            if currentInstance != null && currentInstance.SourceDefinition != null {
                baseDefinition := currentInstance.SourceDefinition.BaseDef
                ColumnarNamedArgumentBinder.CollectSourceInstanceCandidates(baseDefinition, nodes.Text(source, callee), arity, candidates)
                ColumnarNamedArgumentBinder.CollectReflectedCandidates(currentInstance.SourceDefinition.ExactBaseType, nodes.Text(source, callee), arity, false, candidates)
            }

            return ColumnarNamedArgumentBinder.TryBestPlacement(nodes, source, callNode, 1, argumentTypes, argumentFacts, candidates, out placement)
        }

        if calleeKind != ColumnarExpressionNodeKind.MemberAccessExpression || nodes.ChildCount(callee) != 1 {
            return false
        }

        memberName := nodes.Text(source, callee)
        receiverNode := nodes.Child(callee, 0)
        extensionScope := ColumnarBindingScopeFacts.Of(nodes)
        if extensionScope != null {
            for extension in extensionScope.ExtensionCandidates(memberName) {
                ColumnarNamedArgumentBinder.AddTypedCandidate(candidates, ColumnarNamedArgumentBinder.ReflectedExtensionParameterNames(extension.Method), ColumnarNamedArgumentBinder.ReflectedExtensionParameterTypes(extension.Method), arity)
            }
        }

        // A STATIC OWNER IS A TYPE NAME, not a value, so it is spelled rather than typed. The same
        // scope facts the static arm consults answer whether the written root names a source type or
        // an external one.
        ownerName := ""
        rootName := ""
        if ColumnarPlannerSupport.TryGetQualifiedName(nodes, source, receiverNode, 0, true, out ownerName, out rootName) && !bindings.IsValueBinding(rootName) && !bindings.IsCallable(rootName) {
            scope := ColumnarBindingScopeFacts.Of(nodes)
            exactSourceOwnerName := ownerName
            sourceOwnerBlocked := false
            if scope == null || scope.TryResolveSourceStaticOwner(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out exactSourceOwnerName, out sourceOwnerBlocked) {
                ColumnarNamedArgumentBinder.CollectSourceStaticCandidates(FindExactSourceOwner(exactSourceOwnerName, bindings.SourceTypeDefinitions), memberName, arity, candidates)
            }

            externalOwnerType := typeof(object)
            if scope != null && scope.TryResolveExternalStaticOwnerType(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out externalOwnerType) {
                ColumnarNamedArgumentBinder.CollectReflectedCandidates(externalOwnerType, memberName, arity, true, candidates)
            }
        }

        // AN INSTANCE RECEIVER IS TYPED, by the same non-mutating oracle the argument rows were typed
        // with. A receiver the oracle cannot type simply contributes no candidate.
        receiverType := typeof(object)
        receiverOwnership := ColumnarDirectCallOwnership.NotOwned
        if TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, ArgumentsAdmitPrimitiveBinary(), methodBodySchema, out receiverType, out receiverOwnership) {
            ColumnarNamedArgumentBinder.CollectSourceInstanceCandidates(ColumnarNamedArgumentBinder.FindReceiverDefinition(receiverType, bindings.SourceTypeDefinitions), memberName, arity, candidates)
            ColumnarNamedArgumentBinder.CollectReflectedCandidates(receiverType, memberName, arity, false, candidates)
        }

        return ColumnarNamedArgumentBinder.TryBestPlacement(nodes, source, callNode, 1, argumentTypes, argumentFacts, candidates, out placement)
    }

    static func TryScoreExplicitGenericBoundArguments(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, parameterTypes: Type[], parameterNames: string[], defaultKinds: int[], defaultTexts: string[], modifierKinds: int[], out score: int): bool {
        score = -1
        if parameterTypes.Length != parameterNames.Length || parameterTypes.Length != defaultKinds.Length || parameterTypes.Length != defaultTexts.Length || parameterTypes.Length != modifierKinds.Length {
            return false
        }
        if TryScoreExplicitGenericParamsArguments(nodes, source, callNode, bindings, argumentTypes, argumentFacts, parameterTypes, parameterNames, defaultKinds, defaultTexts, modifierKinds, out score) {
            return true
        }
        if argumentTypes.Length == 0 && parameterTypes.Length == 0 {
            score = 0
            return true
        }

        placement := new int[](0)
        claimed := new bool[](0)
        if !ColumnarNamedArgumentBinder.TryPlaceSparse(nodes, source, callNode, 1, argumentTypes.Length, parameterNames, out placement, out claimed) {
            return false
        }
        slot := 0
        while slot < claimed.Length {
            if !claimed[slot] && !ColumnarConstructionPlanner.CanUseConstructorDefault(nodes, parameterTypes[slot], defaultKinds[slot], defaultTexts[slot], bindings) {
                return false
            }
            slot += 1
        }
        score = 0
        written := 0
        while written < argumentTypes.Length {
            expected := new Type[](1)
            expected[0] = parameterTypes[placement[written]]
            actual := new Type[](1)
            actual[0] = argumentTypes[written]
            slotModifierKinds := new int[](1)
            slotModifierKinds[0] = modifierKinds[placement[written]]
            part := ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(expected, actual, CopyArgumentFact(argumentFacts, written), slotModifierKinds)
            if part < 0 {
                score = -1
                return false
            }
            score = score + part
            written += 1
        }
        return true
    }

    static func CompareSparseBareCandidates(leftTypes: Type[], leftPlacement: int[], leftClaimed: bool[], rightTypes: Type[], rightPlacement: int[], rightClaimed: bool[], argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts): int {
        verdicts := new List<int>()
        written := 0
        while written < argumentTypes.Length {
            leftTarget := leftTypes[leftPlacement[written]]
            rightTarget := rightTypes[rightPlacement[written]]
            actualType := argumentTypes[written]
            verdicts.Add(AnalyzerOverloadSpecificity.CompareConversionTargets(
                RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(leftTarget, actualType),
                RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(rightTarget, actualType),
                ColumnarSourceDirectCallResolver.ArgumentFlowScore(rightTarget, leftTarget, argumentFacts.SourceTypeDefinitions) >= 0,
                ColumnarSourceDirectCallResolver.ArgumentFlowScore(leftTarget, rightTarget, argumentFacts.SourceTypeDefinitions) >= 0
            ))
            written += 1
        }

        conversionVerdict := AnalyzerOverloadSpecificity.FoldArgumentVerdicts(verdicts)
        if conversionVerdict != AnalyzerOverloadSpecificity.NeitherIsBetter {
            return conversionVerdict
        }

        leftDefaults := 0
        rightDefaults := 0
        slot := 0
        while slot < leftClaimed.Length {
            if !leftClaimed[slot] {
                leftDefaults += 1
            }
            slot += 1
        }
        slot = 0
        while slot < rightClaimed.Length {
            if !rightClaimed[slot] {
                rightDefaults += 1
            }
            slot += 1
        }

        if leftDefaults < rightDefaults {
            return AnalyzerOverloadSpecificity.LeftIsBetter
        }
        if leftDefaults > rightDefaults {
            return AnalyzerOverloadSpecificity.RightIsBetter
        }
        return AnalyzerOverloadSpecificity.NeitherIsBetter
    }

    static func HasExplicitGenericParamsTail(modifierKinds: int[]): bool {
        return modifierKinds.Length > 0 && modifierKinds[modifierKinds.Length - 1] == 3
    }

    // The analyzer compares applicability scores first, then prefers normal form and fewer filled
    // defaults. Generic source emission already has the same closed candidate facts here; ask the
    // shared language rule instead of turning equal written-argument scores into an ambiguity.
    static func CompareExplicitGenericBoundTie(leftUsesParams: bool, leftParameterCount: int, rightUsesParams: bool, rightParameterCount: int, argumentCount: int): int {
        return AnalyzerOverloadSpecificity.CompareTieBreaks(
            false,
            true,
            true,
            leftUsesParams,
            rightUsesParams,
            Math.Max(0, leftParameterCount - argumentCount),
            Math.Max(0, rightParameterCount - argumentCount),
            AnalyzerOverloadSpecificity.NeitherIsBetter
        )
    }

    static func TryScoreExplicitGenericParamsArguments(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, parameterTypes: Type[], parameterNames: string[], defaultKinds: int[], defaultTexts: string[], modifierKinds: int[], out score: int): bool {
        score = -1
        if parameterTypes.Length == 0 || modifierKinds[parameterTypes.Length - 1] != 3 || !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(parameterTypes[parameterTypes.Length - 1]) {
            return false
        }
        fixedCount := parameterTypes.Length - 1
        elementType := ColumnarRuntimeTypeFacts.RequiredElementType(parameterTypes[fixedCount])
        claimed := new bool[](fixedCount)
        paramsArrayClaimed := false
        expandedSeen := false
        nextFixed := 0
        score = 0
        written := 0
        while written < argumentTypes.Length {
            raw := nodes.Child(callNode, 1 + written)
            value := ColumnarNamedArgumentBinder.ArgumentValueNode(nodes, raw)
            name := ColumnarNamedArgumentBinder.ArgumentName(nodes, source, raw)
            slot := -1
            completeParamsArray := (name != null && ColumnarNamedArgumentBinder.ParameterIndexOf(parameterNames, name) == fixedCount) || nodes.Kind(value) == ColumnarExpressionNodeKind.SpreadArgumentExpression
            if completeParamsArray {
                if paramsArrayClaimed || expandedSeen {
                    score = -1
                    return false
                }
                paramsArrayClaimed = true
                slot = fixedCount
            } else if name != null {
                slot = ColumnarNamedArgumentBinder.ParameterIndexOf(parameterNames, name)
                if slot < 0 || slot >= fixedCount || claimed[slot] {
                    score = -1
                    return false
                }
                claimed[slot] = true
            } else {
                while nextFixed < fixedCount && claimed[nextFixed] {
                    nextFixed += 1
                }
                if nextFixed < fixedCount {
                    slot = nextFixed
                    claimed[slot] = true
                    nextFixed += 1
                } else {
                    if paramsArrayClaimed {
                        score = -1
                        return false
                    }
                    expandedSeen = true
                }
            }
            expected := new Type[](1)
            expected[0] = slot >= 0 ? parameterTypes[slot] : elementType
            actual := new Type[](1)
            actual[0] = argumentTypes[written]
            slotModifierKinds := new int[](1)
            slotModifierKinds[0] = slot >= 0 ? modifierKinds[slot] : 0
            part := ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(expected, actual, CopyArgumentFact(argumentFacts, written), slotModifierKinds)
            if part < 0 {
                score = -1
                return false
            }
            score = score + part
            written += 1
        }
        fixedSlot := 0
        while fixedSlot < fixedCount {
            if !claimed[fixedSlot] && !ColumnarConstructionPlanner.CanUseConstructorDefault(nodes, parameterTypes[fixedSlot], defaultKinds[fixedSlot], defaultTexts[fixedSlot], bindings) {
                score = -1
                return false
            }
            fixedSlot += 1
        }
        return true
    }

    static func TryAppendBoundArguments(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, parameterTypes: Type[], parameterNames: string[], defaultKinds: int[], defaultTexts: string[], modifierKinds: int[]): bool {
        checkpoint := plan.CreateCheckpoint()
        if TryAppendExplicitGenericParamsArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, parameterTypes, parameterNames, defaultKinds, defaultTexts, modifierKinds) {
            return true
        }
        plan.Rollback(checkpoint)
        directScore := ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(parameterTypes, argumentTypes, argumentFacts, modifierKinds)
        directPlacement := new int[](0)
        directArgumentsInOrder := argumentTypes.Length == 0 && parameterTypes.Length == 0
        if argumentTypes.Length > 0 && parameterTypes.Length == argumentTypes.Length && ColumnarNamedArgumentBinder.TryPlace(nodes, source, callNode, 1, argumentTypes.Length, parameterNames, parameterTypes.Length, out directPlacement) {
            directArgumentsInOrder = true
            directWritten := 0
            while directWritten < directPlacement.Length {
                if directPlacement[directWritten] != directWritten {
                    directArgumentsInOrder = false
                }
                directWritten += 1
            }
        }
        if (argumentFacts.RequiresReorder || directArgumentsInOrder) && directScore >= 0 && AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth, ArgumentsAdmitPrimitiveBinary(), argumentTypes, parameterTypes, argumentFacts, modifierKinds, null, false, true) {
            return true
        }
        plan.Rollback(checkpoint)

        placement := new int[](0)
        claimed := new bool[](0)
        if !ColumnarNamedArgumentBinder.TryPlaceSparse(nodes, source, callNode, 1, argumentTypes.Length, parameterNames, out placement, out claimed) {
            plan.Rollback(checkpoint)
            return false
        }
        slot := 0
        while slot < claimed.Length {
            if !claimed[slot] && !ColumnarConstructionPlanner.CanUseConstructorDefault(nodes, parameterTypes[slot], defaultKinds[slot], defaultTexts[slot], bindings) {
                plan.Rollback(checkpoint)
                return false
            }
            slot += 1
        }

        locals := new int[](parameterTypes.Length)
        Array.Fill(locals, -1)
        written := 0
        while written < argumentTypes.Length {
            parameterSlot := placement[written]
            actual := new Type[](1)
            actual[0] = argumentTypes[written]
            expected := new Type[](1)
            expected[0] = parameterTypes[parameterSlot]
            oneFacts := CopyArgumentFact(argumentFacts, written)
            slotModifierKinds := new int[](1)
            slotModifierKinds[0] = modifierKinds[parameterSlot]
            if ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(expected, actual, oneFacts, slotModifierKinds) < 0 || !AppendArgumentSlot(nodes, source, bindings, handles, plan, callFragment, depth, ArgumentsAdmitPrimitiveBinary(), actual, expected, oneFacts, 0, modifierKinds[parameterSlot]) {
                plan.Rollback(checkpoint)
                return false
            }
            local := plan.DeclarePlanLocal(plan.AddType(expected[0]))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), local)
            locals[parameterSlot] = local
            written += 1
        }
        slot = 0
        while slot < parameterTypes.Length {
            if locals[slot] >= 0 {
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), locals[slot])
            } else if !ColumnarConstructionPlanner.TryAppendConstructorDefault(nodes, plan, parameterTypes[slot], defaultKinds[slot], defaultTexts[slot], bindings) {
                plan.Rollback(checkpoint)
                return false
            }
            slot += 1
        }
        return true
    }

    // A top-level `this` function is still a sibling call: the receiver occupies its first static
    // parameter, and the written call arguments occupy the rest. The receiver's own instance and
    // imported-extension tiers run before this helper. Generic parameters are inferred receiver
    // first, then from already typed arguments, through the same unifier the explicit sibling path
    // uses; contextually typed lambdas remain with their dedicated inference path.
    //
    // A NAME CAN HAVE SEVERAL `this` FUNCTIONS, and the call means the one its receiver and arguments
    // select — never simply the one written first. Every receiver-style declaration of the name is a
    // candidate (`ColumnarSiblingCallFacts.Overloads`); a single candidate keeps the one-declaration
    // path exactly as it was, and several are ranked by `SelectReceiverStyleOverload`.
    static func TryAppendReceiverStyleSiblingCall(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, memberName: string, genericCallee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, knownReceiverType: Type?, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)

        memberCallee := nodes.Child(callNode, 0)
        if genericCallee >= 0 {
            memberCallee = ColumnarGenericCalleeFacts.CalleeExpressionNode(nodes, genericCallee)
        }
        memberOffset := -1
        if memberCallee >= 0 {
            memberOffset = MemberAccessDotOffset(nodes, source, memberCallee)
        }
        primary: ColumnarSiblingCallFacts? = null
        if !bindings.TryGetSiblingCallableAt(memberName, memberOffset, out primary) || primary == null {
            if !bindings.TryGetSiblingCallableGroup(memberName, out primary) || primary == null {
                return false
            }
        }
        candidates := ReceiverStyleCandidates(primary)
        if candidates.Count == 0 {
            return false
        }
        for candidate in candidates {
            if candidate.ParameterNames.Length != candidate.ParameterTypes.Length || candidate.ParameterDefaultKinds.Length != candidate.ParameterTypes.Length || candidate.ParameterDefaultTexts.Length != candidate.ParameterTypes.Length || candidate.Method == null || !candidate.Method.IsStatic || candidate.ParameterTypes[0] == null || candidate.ParameterTypes[0].IsByRef {
                legacyWholeSubtreePlanning = true
                return false
            }
        }

        ownership = ColumnarDirectCallOwnership.OwnedRejected
        receiverType := typeof(object)
        if knownReceiverType != null {
            receiverType = knownReceiverType
        } else {
            receiverOwnership := ColumnarDirectCallOwnership.NotOwned
            if !TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, false, plan.IsMethodBodySchema(), out receiverType, out receiverOwnership) || IsVoidType(receiverType) {
                if receiverOwnership == ColumnarDirectCallOwnership.NotOwned {
                    ownership = ColumnarDirectCallOwnership.NotOwned
                    legacyWholeSubtreePlanning = true
                }
                return false
            }
        }

        // A type-qualified receiver call reaches this helper only from the explicit generic branch.
        // Give a real instance declaration (and an imported extension candidate) its earlier tier.
        if genericCallee >= 0 {
            definition := ColumnarNamedArgumentBinder.FindReceiverDefinition(receiverType, bindings.SourceTypeDefinitions)
            if definition != null && ColumnarSourceDirectCallResolver.HasInstanceDeclaration(definition, memberName) {
                return false
            }
            if definition == null {
                runtimeCandidates := new MethodInfo[](0)
                ordinaryInstance := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithCandidateMethods(receiverType, memberName, argumentTypes, argumentFacts, false, out runtimeCandidates)
                if ordinaryInstance.IsSelected || ordinaryInstance.IsOwnedRejected {
                    return false
                }
                if runtimeCandidates.Length > 0 {
                    genericInstance := ColumnarRuntimeGenericMethodResolver.ResolveWithMethodCandidates(receiverType, memberName, argumentTypes, argumentFacts, false, runtimeCandidates)
                    if genericInstance.IsSelected {
                        return false
                    }
                }
            }
            scope := ColumnarBindingScopeFacts.Of(nodes)
            if scope != null {
                extension := ColumnarExtensionMethodSelection.None()
                if scope.TryResolveExtensionMethod(receiverType, memberName, argumentTypes, argumentFacts, out extension) && extension.IsSelected {
                    ownership = ColumnarDirectCallOwnership.NotOwned
                    legacyWholeSubtreePlanning = true
                    return false
                }
            }
        }

        if candidates.Count > 1 {
            return TryAppendReceiverStyleOverload(nodes, source, callNode, receiverNode, genericCallee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, receiverType, candidates, out ownership, out legacyWholeSubtreePlanning, out resultType)
        }

        facts := candidates[0]
        yieldsToLegacy := false
        selectedMethod: MethodInfo? = null
        closedParameterTypes := new Type[](0)
        closedReturnType := typeof(object)
        if !TryCloseReceiverStyleCandidate(nodes, source, callNode, genericCallee, receiverType, bindings, argumentTypes, argumentFacts, facts, out selectedMethod, out closedParameterTypes, out closedReturnType, out yieldsToLegacy) {
            if yieldsToLegacy {
                ownership = ColumnarDirectCallOwnership.NotOwned
                legacyWholeSubtreePlanning = true
            }
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        if !AppendSiblingSelection(nodes, source, callNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, facts, out resultType, receiverNode, receiverType, selectedMethod, closedParameterTypes, closedReturnType) {
            plan.Rollback(checkpoint)
            return false
        }

        ownership = ColumnarDirectCallOwnership.Planned
        return true
    }

    // The receiver-style declarations of a name: those whose first parameter is the `this` receiver.
    static func ReceiverStyleCandidates(primary: ColumnarSiblingCallFacts): List<ColumnarSiblingCallFacts> {
        candidates := new List<ColumnarSiblingCallFacts>()
        overloads := primary.Overloads
        if overloads == null {
            if IsReceiverStyleSibling(primary) {
                candidates.Add(primary)
            }
            return candidates
        }
        for candidate in overloads {
            if IsReceiverStyleSibling(candidate) {
                candidates.Add(candidate)
            }
        }
        return candidates
    }

    static func IsReceiverStyleSibling(facts: ColumnarSiblingCallFacts): bool {
        return facts.ParameterTypes.Length > 0 && facts.ParameterModifierKinds.Length == facts.ParameterTypes.Length && facts.ParameterModifierKinds[0] == 4
    }

    // One candidate's signature closed for this call: its type arguments (explicit or inferred from
    // the receiver and the typed arguments), validated against its constraints and substituted into
    // its parameters and return. `yieldsToLegacy` says the failure belongs to the emitter's own
    // receiver-style owner rather than being a rejection of the candidate.
    static func TryCloseReceiverStyleCandidate(nodes: ColumnarNodeTable, source: string, callNode: int, genericCallee: int, receiverType: Type, bindings: ColumnarFragmentBindings, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, facts: ColumnarSiblingCallFacts, out selectedMethod: MethodInfo?, out closedParameterTypes: Type[], out closedReturnType: Type, out yieldsToLegacy: bool): bool {
        selectedMethod = null
        closedParameterTypes = new Type[](0)
        closedReturnType = typeof(object)
        yieldsToLegacy = false

        typeParameters := facts.Method.GetGenericArguments()
        if typeParameters == null || typeParameters.Length != facts.TypeParameterCount {
            yieldsToLegacy = true
            return false
        }

        typeArguments := new Type[](typeParameters.Length)
        if genericCallee >= 0 {
            if typeArguments.Length != ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, genericCallee) {
                return false
            }
            scope := ColumnarBindingScopeFacts.Of(nodes)
            if scope == null {
                yieldsToLegacy = true
                return false
            }
            typeIndex := 0
            while typeIndex < typeArguments.Length {
                canonical := ""
                resolved := typeof(object)
                claimed := false
                if !ColumnarTypeOfPlanner.TryBuildTypeCanonical(nodes, source, ColumnarGenericCalleeFacts.TypeArgumentNode(nodes, genericCallee, typeIndex), 0, out canonical) || !scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, canonical, bindings, out resolved, out claimed) {
                    yieldsToLegacy = true
                    return false
                }
                typeArguments[typeIndex] = resolved
                typeIndex += 1
            }
        } else if typeArguments.Length > 0 && !TryInferReceiverSiblingTypeArguments(nodes, source, callNode, receiverType, bindings, argumentTypes, argumentFacts, facts, typeParameters, out typeArguments) {
            return false
        }

        if typeArguments.Length > 0 {
            sourceRegistry := new Dictionary<string, ColumnarStructDef>(StringComparer.Ordinal)
            for sourceDefinition in bindings.SourceTypeDefinitions {
                sourceRegistry[sourceDefinition.DeclaredTypeName] = sourceDefinition
            }
            if !ColumnarGenericConstraintPlanner.TryValidateGenericSiblingConstraints(typeParameters, facts.TypeParameterSpecialConstraints, facts.TypeParameterBaseConstraints, facts.TypeParameterInterfaceConstraints, typeArguments, typeArguments, sourceRegistry) {
                return false
            }
        }

        closedParameters := new Type[](facts.ParameterTypes.Length)
        parameterIndex := 0
        while parameterIndex < closedParameters.Length {
            closedParameter := typeof(object)
            if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(typeParameters, typeArguments, facts.ParameterTypes[parameterIndex], out closedParameter) {
                return false
            }
            closedParameters[parameterIndex] = closedParameter
            parameterIndex += 1
        }
        closedReturn := typeof(object)
        if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(typeParameters, typeArguments, facts.ReturnType, out closedReturn) {
            return false
        }

        method := facts.Method
        if typeArguments.Length > 0 {
            try {
                method = facts.Method.MakeGenericMethod(typeArguments)
            } catch {
                return false
            }
        }

        selectedMethod = method
        closedParameterTypes = closedParameters
        closedReturnType = closedReturn
        return true
    }

    // SEVERAL `this` FUNCTIONS OF ONE NAME: the receiver is argument zero and takes part in the
    // comparison exactly as a written argument does (website/docs/functions.md, "Which overload a call
    // means"). Candidates whose parameter count matches the call are scored on the receiver and every
    // argument; the best score wins, a tie goes to the more specific parameter list (so `this B` beats
    // `this A` for a `B`), and a tie that survives that goes to the only non-generic candidate.
    // Declaration order never decides. When no exact-count candidate applies, a candidate that the
    // call can reach only by named arguments or trailing defaults is accepted if it is the only one.
    static func TryAppendReceiverStyleOverload(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, genericCallee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, receiverType: Type, candidates: List<ColumnarSiblingCallFacts>, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.OwnedRejected
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)

        closedFacts := new List<ColumnarSiblingCallFacts>()
        closedMethods := new List<MethodInfo>()
        closedParameterLists := new List<Type[]>()
        closedReturns := new List<Type>()
        anyYieldsToLegacy := false
        for candidate in candidates {
            yieldsToLegacy := false
            selectedMethod: MethodInfo? = null
            closedParameterTypes := new Type[](0)
            closedReturnType := typeof(object)
            if !TryCloseReceiverStyleCandidate(nodes, source, callNode, genericCallee, receiverType, bindings, argumentTypes, argumentFacts, candidate, out selectedMethod, out closedParameterTypes, out closedReturnType, out yieldsToLegacy) || selectedMethod == null {
                if yieldsToLegacy {
                    anyYieldsToLegacy = true
                }
                continue
            }
            closedFacts.Add(candidate)
            closedMethods.Add(selectedMethod)
            closedParameterLists.Add(closedParameterTypes)
            closedReturns.Add(closedReturnType)
        }

        selected := SelectReceiverStyleOverload(nodes, callNode, receiverNode, receiverType, argumentTypes, argumentFacts, closedFacts, closedParameterLists)
        if selected >= 0 {
            checkpoint := plan.CreateCheckpoint()
            if !AppendSiblingSelection(nodes, source, callNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, closedFacts[selected], out resultType, receiverNode, receiverType, closedMethods[selected], closedParameterLists[selected], closedReturns[selected]) {
                plan.Rollback(checkpoint)
                return false
            }
            ownership = ColumnarDirectCallOwnership.Planned
            return true
        }

        // No exact-count candidate applied. A candidate reached through named arguments or trailing
        // defaults is admitted only when it is the single one the call can bind.
        if selected == -1 {
            reachable := -1
            index := 0
            while index < closedFacts.Count {
                if closedParameterLists[index].Length - 1 != argumentTypes.Length || ColumnarNamedArgumentBinder.HasNamedArgument(nodes, callNode, 1, argumentTypes.Length) {
                    probe := plan.CreateCheckpoint()
                    probeResult := typeof(int)
                    if AppendSiblingSelection(nodes, source, callNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, closedFacts[index], out probeResult, receiverNode, receiverType, closedMethods[index], closedParameterLists[index], closedReturns[index]) {
                        if reachable >= 0 {
                            plan.Rollback(probe)
                            return false
                        }
                        reachable = index
                    }
                    plan.Rollback(probe)
                }
                index += 1
            }
            if reachable >= 0 {
                checkpoint := plan.CreateCheckpoint()
                if !AppendSiblingSelection(nodes, source, callNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, closedFacts[reachable], out resultType, receiverNode, receiverType, closedMethods[reachable], closedParameterLists[reachable], closedReturns[reachable]) {
                    plan.Rollback(checkpoint)
                    return false
                }
                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }
        }

        if anyYieldsToLegacy {
            ownership = ColumnarDirectCallOwnership.NotOwned
            legacyWholeSubtreePlanning = true
        }
        return false
    }

    // The index of the receiver-style candidate the call selects among those whose parameter count is
    // the call's (receiver included); -1 when none applies, -2 when the best ones cannot be separated.
    static func SelectReceiverStyleOverload(nodes: ColumnarNodeTable, callNode: int, receiverNode: int, receiverType: Type, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, candidates: List<ColumnarSiblingCallFacts>, parameterLists: List<Type[]>): int {
        if ColumnarNamedArgumentBinder.HasNamedArgument(nodes, callNode, 1, argumentTypes.Length) {
            return -1
        }

        actual := new Type[](argumentTypes.Length + 1)
        actual[0] = receiverType
        combinedFacts := ColumnarDirectCallArgumentFacts.Empty(argumentTypes.Length + 1)
        combinedFacts.SourceTypeDefinitions = argumentFacts.SourceTypeDefinitions
        combinedFacts.ArgumentNodes[0] = receiverNode
        index := 0
        while index < argumentTypes.Length {
            actual[index + 1] = argumentTypes[index]
            CopyArgumentFactInto(argumentFacts, index, combinedFacts, index + 1)
            index += 1
        }

        bestScore := -1
        tiedIndexes := new List<int>()
        tiedParameters := new List<Type[]>()
        candidateIndex := 0
        while candidateIndex < candidates.Count {
            parameters := parameterLists[candidateIndex]
            modifierKinds := new int[](parameters.Length)
            modifierIndex := 1
            while modifierIndex < parameters.Length {
                modifierKinds[modifierIndex] = candidates[candidateIndex].ParameterModifierKinds[modifierIndex]
                modifierIndex += 1
            }
            score := -1
            if parameters.Length == actual.Length {
                score = ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(parameters, actual, combinedFacts, modifierKinds)
            }
            if score > bestScore {
                bestScore = score
                tiedIndexes.Clear()
                tiedParameters.Clear()
                tiedIndexes.Add(candidateIndex)
                tiedParameters.Add(parameters)
            } else if score >= 0 && score == bestScore {
                tiedIndexes.Add(candidateIndex)
                tiedParameters.Add(parameters)
            }
            candidateIndex += 1
        }

        if tiedIndexes.Count == 0 {
            return -1
        }
        if tiedIndexes.Count == 1 {
            return tiedIndexes[0]
        }

        mostSpecific := ColumnarSourceDirectCallResolver.SelectMostSpecificParameters(tiedParameters, actual, combinedFacts)
        if mostSpecific >= 0 {
            return tiedIndexes[mostSpecific]
        }

        nonGeneric := -1
        for tied in tiedIndexes {
            if candidates[tied].TypeParameterCount == 0 {
                if nonGeneric >= 0 {
                    return -2
                }
                nonGeneric = tied
            }
        }
        if nonGeneric >= 0 {
            return nonGeneric
        }
        return SelectMostSpecificOpenParameters(candidates, tiedIndexes, parameterLists)
    }

    // GENERIC CANDIDATES THAT CLOSE TO THE SAME PARAMETER TYPES are separated by the types each
    // declaration WROTE (ECMA-334 §12.6.4.3's last tie-break, `AnalyzerOpenTypeSpecificity`): for an
    // `int[]` receiver, `Pick<T>(this T[])` and `Pick<T>(this T)` both close to `(int[])`, and C# calls
    // `T[]` because it says more than a bare `T`. The rule applies only between candidates whose closed
    // lists are identical; a pair that differs after substitution was already compared by conversion
    // and stays a tie. -2 when no single candidate is the most specific.
    static func SelectMostSpecificOpenParameters(candidates: List<ColumnarSiblingCallFacts>, tiedIndexes: List<int>, parameterLists: List<Type[]>): int {
        count := tiedIndexes.Count
        comparisons := new int[count * count]
        row := 0
        while row < count {
            column := 0
            while column < count {
                if row != column {
                    left := tiedIndexes[row]
                    right := tiedIndexes[column]
                    if SameClosedParameters(parameterLists[left], parameterLists[right]) {
                        comparisons[row * count + column] = AnalyzerOpenTypeSpecificity.CompareReflectionParameterLists(candidates[left].ParameterTypes, candidates[right].ParameterTypes)
                    }
                }
                column += 1
            }
            row += 1
        }

        maximal := AnalyzerOverloadSpecificity.FindMaximalIndexes(comparisons, count)
        if maximal.Count != 1 {
            return -2
        }
        return tiedIndexes[maximal[0]]
    }

    static func SameClosedParameters(left: Type[], right: Type[]): bool {
        if left.Length != right.Length {
            return false
        }
        index := 0
        while index < left.Length {
            if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(left[index], right[index]) {
                return false
            }
            index += 1
        }
        return true
    }

    static func TryInferReceiverSiblingTypeArguments(nodes: ColumnarNodeTable, source: string, callNode: int, receiverType: Type, bindings: ColumnarFragmentBindings, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, facts: ColumnarSiblingCallFacts, typeParameters: Type[], out typeArguments: Type[]): bool {
        typeArguments = new Type[](typeParameters.Length)
        if facts.ParameterTypes.Length == 0 || facts.ParameterTypes.Length != facts.ParameterNames.Length || facts.ParameterTypes.Length != facts.ParameterModifierKinds.Length || argumentTypes.Length != argumentFacts.ArgumentNodes.Length {
            return false
        }

        if !ColumnarGenericCallBindingPlanner.TryUnifyGenericCallArgument(typeParameters, typeArguments, facts.ParameterTypes[0], receiverType) {
            // Exact generic receivers and type-parameter receivers use the generic call owner's
            // structural unifier. Only when the written receiver has a different generic head do
            // we read the closed interface or base implementation from the shared contextual
            // receiver owner, then unify that exact shape through the same generic call owner.
            receiverParameter := facts.ParameterTypes[0]
            if !receiverParameter.IsGenericType {
                return false
            }

            sourceReceiverDefinition := ColumnarNamedArgumentBinder.FindReceiverDefinition(receiverType, bindings.SourceTypeDefinitions)

            let widenedReceiver: Type? = null
            if sourceReceiverDefinition != null {
                widenedReceiver = ColumnarContextualExtensionInference.FindClosedSourceImplementation(receiverType, receiverParameter.GetGenericTypeDefinition(), sourceReceiverDefinition)
            } else {
                widenedReceiver = ColumnarContextualExtensionInference.FindClosedImplementation(receiverType, receiverParameter.GetGenericTypeDefinition())
            }
            if widenedReceiver == null {
                return false
            }

            typeArguments = new Type[](typeParameters.Length)
            if !ColumnarGenericCallBindingPlanner.TryUnifyGenericCallArgument(typeParameters, typeArguments, receiverParameter, widenedReceiver) {
                return false
            }
        }

        trailingCount := facts.ParameterTypes.Length - 1
        placement := new int[](argumentTypes.Length)
        if argumentFacts.RequiresReorder {
            index := 0
            while index < placement.Length {
                placement[index] = index
                index += 1
            }
        } else if ColumnarNamedArgumentBinder.HasNamedArgument(nodes, callNode, 1, argumentTypes.Length) {
            trailingNames := new string[](trailingCount)
            index := 0
            while index < trailingCount {
                trailingNames[index] = facts.ParameterNames[index + 1]
                index += 1
            }
            claimedSlots := new bool[](0)
            if !ColumnarNamedArgumentBinder.TryPlaceSparse(nodes, source, callNode, 1, argumentTypes.Length, trailingNames, out placement, out claimedSlots) {
                return false
            }
        } else {
            if argumentTypes.Length > trailingCount {
                return false
            }
            index := 0
            while index < placement.Length {
                placement[index] = index
                index += 1
            }
        }

        argumentIndex := 0
        while argumentIndex < argumentTypes.Length {
            slot := placement[argumentIndex] + 1
            if slot < 1 || slot >= facts.ParameterTypes.Length {
                return false
            }
            declared := facts.ParameterTypes[slot]
            if facts.ParameterModifierKinds[slot] == 3 {
                if !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(declared) {
                    return false
                }
                paramsStart := facts.ParameterTypes.Length - 1
                if slot == paramsStart && argumentTypes.Length > trailingCount {
                    declared = ColumnarRuntimeTypeFacts.RequiredElementType(declared)
                }
            }
            if declared.IsByRef {
                declared = ColumnarRuntimeTypeFacts.RequiredElementType(declared)
            } else if argumentFacts.IsByRefArgument[argumentIndex] {
                return false
            }

            if !argumentFacts.IsNullLiteral[argumentIndex] {
                expected := typeof(object)
                singleExpected := new Type[](1)
                singleActual := new Type[](1)
                singleExpected[0] = expected
                singleActual[0] = argumentTypes[argumentIndex]
                expectedKnown := ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(typeParameters, typeArguments, declared, out expected)
                if expectedKnown {
                    singleExpected[0] = expected
                    if ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(singleExpected, singleActual, CopyArgumentFact(argumentFacts, argumentIndex)) < 0 && !ColumnarGenericCallBindingPlanner.TryUnifyGenericCallArgument(typeParameters, typeArguments, declared, argumentTypes[argumentIndex]) {
                        return false
                    }
                } else if !ColumnarGenericCallBindingPlanner.TryUnifyGenericCallArgument(typeParameters, typeArguments, declared, argumentTypes[argumentIndex]) {
                    return false
                }
            }
            argumentIndex += 1
        }

        for inferred in typeArguments {
            if inferred == null {
                return false
            }
        }
        return true
    }

    static func TryAppendExplicitGenericSiblingCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        receiverNode := ColumnarGenericCalleeFacts.ReceiverNode(nodes, callee)
        if receiverNode >= 0 {
            memberCallee := ColumnarGenericCalleeFacts.CalleeExpressionNode(nodes, callee)
            if memberCallee < 0 || nodes.Kind(memberCallee) != ColumnarExpressionNodeKind.MemberAccessExpression || nodes.ChildCount(memberCallee) != 1 {
                return false
            }

            if TryAppendExplicitGenericRuntimeInstanceCall(nodes, source, callNode, callee, receiverNode, nodes.Text(source, memberCallee), bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out ownership, out resultType) {
                return true
            }

            if TryAppendExplicitGenericExtensionCall(nodes, source, callNode, callee, receiverNode, nodes.Text(source, memberCallee), bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out ownership, out resultType) {
                return true
            }

            return TryAppendReceiverStyleSiblingCall(nodes, source, callNode, receiverNode, nodes.Text(source, memberCallee), callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, null, out ownership, out legacyWholeSubtreePlanning, out resultType)
        }

        name := nodes.Text(source, callee)
        facts: ColumnarSiblingCallFacts? = null
        if name.IndexOf(".", StringComparison.Ordinal) >= 0 || !bindings.TryGetSiblingCallableAt(name, GenericCalleeOffset(nodes, callee), out facts) || facts == null || facts.TypeParameterCount != ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee) || facts.ParameterNames.Length != facts.ParameterTypes.Length || facts.ParameterDefaultKinds.Length != facts.ParameterTypes.Length || facts.ParameterDefaultTexts.Length != facts.ParameterTypes.Length || facts.ParameterModifierKinds.Length != facts.ParameterTypes.Length || bindings.IsSiblingShadowedByValue(name) {
            legacyWholeSubtreePlanning = true
            return false
        }

        scope := ColumnarBindingScopeFacts.Of(nodes)
        if scope == null {
            legacyWholeSubtreePlanning = true
            return false
        }
        typeArguments := new Type[](ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee))
        typeIndex := 0
        while typeIndex < typeArguments.Length {
            canonical := ""
            resolved := typeof(object)
            claimed := false
            if !ColumnarTypeOfPlanner.TryBuildTypeCanonical(nodes, source, ColumnarGenericCalleeFacts.TypeArgumentNode(nodes, callee, typeIndex), 0, out canonical) || !scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, canonical, bindings, out resolved, out claimed) {
                legacyWholeSubtreePlanning = true
                return false
            }
            typeArguments[typeIndex] = resolved
            typeIndex += 1
        }

        method := facts.Method
        genericParameters := method.GetGenericArguments()
        if genericParameters.Length != typeArguments.Length {
            legacyWholeSubtreePlanning = true
            return false
        }
        parameterTypes := new Type[](facts.ParameterTypes.Length)
        parameterIndex := 0
        while parameterIndex < parameterTypes.Length {
            substituted := typeof(object)
            if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(genericParameters, typeArguments, facts.ParameterTypes[parameterIndex], out substituted) {
                legacyWholeSubtreePlanning = true
                return false
            }
            parameterTypes[parameterIndex] = substituted
            parameterIndex += 1
        }
        returnType := typeof(object)
        if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(genericParameters, typeArguments, facts.ReturnType, out returnType) {
            legacyWholeSubtreePlanning = true
            return false
        }
        closedMethod := method.MakeGenericMethod(typeArguments)
        if !AppendSiblingSelection(nodes, source, callNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, facts, out resultType, -1, null, closedMethod, parameterTypes, returnType) {
            legacyWholeSubtreePlanning = true
            return false
        }
        ownership = ColumnarDirectCallOwnership.Planned
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // EXPLICIT TYPE ARGUMENTS ON AN INSTANCE METHOD FROM A REFERENCED GENERIC TYPE. The sibling
    // route above owns source declarations; this route owns a closed runtime receiver such as
    // `shelf.Echo<string>(...)`, including a generic type imported from another project. Selection
    // and argument emission use the same runtime generic resolver and call-argument owner as an
    // inferred external generic call.
    static func TryAppendExplicitGenericRuntimeInstanceCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, receiverNode: int, memberName: string, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out ownership: ColumnarDirectCallOwnership, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        resultType = typeof(int)
        receiverType := typeof(object)
        receiverOwnership := ColumnarDirectCallOwnership.NotOwned
        if !TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, ArgumentsAdmitPrimitiveBinary(), plan.IsMethodBodySchema(), out receiverType, out receiverOwnership) || receiverType == null || ColumnarNamedArgumentBinder.FindReceiverDefinition(receiverType, bindings.SourceTypeDefinitions) != null {
            return false
        }

        scope := ColumnarBindingScopeFacts.Of(nodes)
        if scope == null {
            return false
        }
        typeArguments := new Type[](ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee))
        typeIndex := 0
        while typeIndex < typeArguments.Length {
            canonical := ""
            resolved := typeof(object)
            claimed := false
            if !ColumnarTypeOfPlanner.TryBuildTypeCanonical(nodes, source, ColumnarGenericCalleeFacts.TypeArgumentNode(nodes, callee, typeIndex), 0, out canonical) || !scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, canonical, bindings, out resolved, out claimed) {
                return false
            }
            typeArguments[typeIndex] = resolved
            typeIndex += 1
        }

        selection := ColumnarExplicitRuntimeGenericMethodResolver.ResolveWithFacts(receiverType, memberName, typeArguments, argumentTypes, argumentFacts, false)
        method := selection.Method
        if !selection.IsSelected || method == null {
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        try {
            receiverIsReference := !receiverType.IsValueType
            if !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, receiverType, receiverIsReference) || !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, selection.ParameterTypes, argumentFacts, ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(method.GetParameters()), receiverType, true, receiverIsReference) {
                plan.Rollback(checkpoint)
                return false
            }

            declaringType := method.DeclaringType
            if declaringType == null {
                plan.Rollback(checkpoint)
                return false
            }
            methodIndex := plan.AddMethodWithSignature(method, declaringType, selection.ParameterTypes, selection.ReturnType, false, method.IsAbstract)
            plan.AppendMethodInstruction((short)(selection.UsesCallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)
            resultType = selection.ReturnType
            ownership = ColumnarDirectCallOwnership.Planned
            return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
        } catch ex: Exception {
            plan.Rollback(checkpoint)
            throw
        }
    }

    // Explicitly typed LINQ and imported extension calls use the receiver syntax around a static
    // generic method. Resolve the ordinary instance tier first, then this metadata-backed extension
    // tier, and append its declared receiver plus arguments into the same resumable expression plan.
    static func TryAppendExplicitGenericExtensionCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, receiverNode: int, memberName: string, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out ownership: ColumnarDirectCallOwnership, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        resultType = typeof(int)
        receiverType := typeof(object)
        receiverOwnership := ColumnarDirectCallOwnership.NotOwned
        if !TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, ArgumentsAdmitPrimitiveBinary(), plan.IsMethodBodySchema(), out receiverType, out receiverOwnership) || receiverType == null {
            return false
        }

        scope := ColumnarBindingScopeFacts.Of(nodes)
        if scope == null {
            return false
        }
        typeArguments := new Type[](ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee))
        typeIndex := 0
        while typeIndex < typeArguments.Length {
            canonical := ""
            resolved := typeof(object)
            claimed := false
            if !ColumnarTypeOfPlanner.TryBuildTypeCanonical(nodes, source, ColumnarGenericCalleeFacts.TypeArgumentNode(nodes, callee, typeIndex), 0, out canonical) || !scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, canonical, bindings, out resolved, out claimed) {
                return false
            }
            typeArguments[typeIndex] = resolved
            typeIndex += 1
        }

        selection := ColumnarExtensionMethodSelection.None()
        if !scope.TryResolveExplicitExtensionMethod(receiverType, memberName, typeArguments, argumentTypes, argumentFacts, argumentTypes.Length, out selection, null) || selection == null || !selection.IsSelected {
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        try {
            if !AppendExtensionSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, selection, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }
            ownership = ColumnarDirectCallOwnership.Planned
            return true
        } catch {
            plan.Rollback(checkpoint)
            throw
        }
    }

    // A trailing params array has three ordinary call shapes: a direct array, an omitted empty
    // array, or expanded element arguments. Named fixed arguments still use the same placement
    // rule, and every written value is parked before signature-order reload so side effects remain
    // in source order.
    static func TryAppendExplicitGenericParamsArguments(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, parameterTypes: Type[], parameterNames: string[], defaultKinds: int[], defaultTexts: string[], modifierKinds: int[]): bool {
        if parameterTypes.Length == 0 || modifierKinds[parameterTypes.Length - 1] != 3 || !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(parameterTypes[parameterTypes.Length - 1]) {
            return false
        }
        fixedCount := parameterTypes.Length - 1
        paramsSlot := fixedCount
        paramsType := parameterTypes[paramsSlot]
        elementType := ColumnarRuntimeTypeFacts.RequiredElementType(paramsType)

        fixedLocals := new int[](fixedCount)
        Array.Fill(fixedLocals, -1)
        expandedLocals := new int[](argumentTypes.Length)
        expandedCount := 0
        paramsArrayLocal := -1
        nextFixed := 0
        written := 0
        while written < argumentTypes.Length {
            raw := nodes.Child(callNode, 1 + written)
            value := ColumnarNamedArgumentBinder.ArgumentValueNode(nodes, raw)
            name := ColumnarNamedArgumentBinder.ArgumentName(nodes, source, raw)
            slot := -1
            completeParamsArray := (name != null && ColumnarNamedArgumentBinder.ParameterIndexOf(parameterNames, name) == paramsSlot) || nodes.Kind(value) == ColumnarExpressionNodeKind.SpreadArgumentExpression
            if completeParamsArray {
                if paramsArrayLocal >= 0 || expandedCount > 0 {
                    return false
                }
                slot = paramsSlot
            } else if name != null {
                slot = ColumnarNamedArgumentBinder.ParameterIndexOf(parameterNames, name)
                if slot < 0 || slot >= fixedCount || fixedLocals[slot] >= 0 {
                    return false
                }
            } else {
                while nextFixed < fixedCount && fixedLocals[nextFixed] >= 0 {
                    nextFixed += 1
                }
                if nextFixed < fixedCount {
                    slot = nextFixed
                    nextFixed += 1
                } else if paramsArrayLocal >= 0 {
                    return false
                }
            }

            expected := slot >= 0 ? parameterTypes[slot] : elementType
            actual := new Type[](1)
            actual[0] = argumentTypes[written]
            expectedArray := new Type[](1)
            expectedArray[0] = expected
            oneFacts := CopyArgumentFact(argumentFacts, written)
            if nodes.Kind(value) == ColumnarExpressionNodeKind.SpreadArgumentExpression && nodes.ChildCount(value) == 1 {
                oneFacts.ArgumentNodes[0] = nodes.Child(value, 0)
            }
            slotModifierKind := slot >= 0 ? modifierKinds[slot] : 0
            oneModifierKinds := new int[](1)
            oneModifierKinds[0] = slotModifierKind
            if ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts(expectedArray, actual, oneFacts, oneModifierKinds) < 0 || !AppendArgumentSlot(nodes, source, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), actual, expectedArray, oneFacts, 0, slotModifierKind) {
                return false
            }
            local := plan.DeclarePlanLocal(plan.AddType(expected))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), local)
            if slot == paramsSlot {
                paramsArrayLocal = local
            } else if slot >= 0 {
                fixedLocals[slot] = local
            } else {
                expandedLocals[expandedCount] = local
                expandedCount += 1
            }
            written += 1
        }

        slot := 0
        while slot < fixedCount {
            if fixedLocals[slot] >= 0 {
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), fixedLocals[slot])
            } else if !ColumnarConstructionPlanner.TryAppendConstructorDefault(nodes, plan, parameterTypes[slot], defaultKinds[slot], defaultTexts[slot], bindings) {
                return false
            }
            slot += 1
        }
        if paramsArrayLocal >= 0 {
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), paramsArrayLocal)
            return true
        }
        countIndex := plan.AddInt32(expandedCount)
        plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), countIndex)
        elementTypeIndex := plan.AddType(elementType)
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Newarr(), elementTypeIndex)
        index := 0
        while index < expandedCount {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
            arrayIndex := plan.AddInt32(index)
            plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), arrayIndex)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), expandedLocals[index])
            ColumnarConstructionPlanner.AppendArrayElementStore(plan, elementType)
            index += 1
        }
        return true
    }

    static func TryAppendExplicitGenericSourceStaticCall(nodes: ColumnarNodeTable, source: string, callNode: int, ownerName: string, memberName: string, owner: ColumnarStructDef, methodArguments: Type[], bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        candidates: List<ColumnarStaticMethodDef>? = null
        if !owner.StaticMethods.TryGetValue(memberName, out candidates) || candidates == null {
            return false
        }
        scope := ColumnarBindingScopeFacts.Of(nodes)
        if scope == null {
            return false
        }
        // The outer resolver has already selected this exact source declaration. Its live builder
        // is therefore the owner identity for a non-generic type; asking the file scope to resolve
        // the short spelling again can lose an otherwise valid source owner. A constructed generic
        // receiver still needs that scope lookup to recover its written owner arguments.
        ownerType: Type = owner.Builder
        ownerParameters := owner.Builder.GetGenericArguments()
        if ownerParameters.Length > 0 {
            ownerClaimed := false
            if !scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, ownerName, bindings, out ownerType, out ownerClaimed) {
                return false
            }
        }
        ownerArguments := ownerType.IsGenericType ? ownerType.GetGenericArguments() : new Type[](0)

        selected: ColumnarStaticMethodDef? = null
        selectedParameters := new Type[](0)
        selectedReturn := typeof(object)
        selectedUsesParams := false
        bestScore := -1
        tied := false
        for candidate in candidates {
            generics := candidate.Generics
            if generics == null || generics.TypeParams.Length != methodArguments.Length || candidate.ParamNames.Length != candidate.ParamTypes.Length || candidate.ParamDefaultKinds.Length != candidate.ParamTypes.Length || candidate.ParamDefaultTexts.Length != candidate.ParamTypes.Length || candidate.ParamModifierKinds.Length != candidate.ParamTypes.Length {
                continue
            }
            parameters := new Type[](candidate.ParamTypes.Length)
            valid := true
            index := 0
            while index < parameters.Length {
                closed := typeof(object)
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericMemberType(ownerParameters, ownerArguments, generics.TypeParams, methodArguments, candidate.ParamTypes[index], out closed) {
                    valid = false
                }
                parameters[index] = closed
                index += 1
            }
            closedReturn := typeof(object)
            if !valid || !ColumnarGenericConstraintPlanner.TrySubstituteGenericMemberType(ownerParameters, ownerArguments, generics.TypeParams, methodArguments, candidate.ReturnType, out closedReturn) {
                continue
            }
            score := -1
            if !TryScoreExplicitGenericBoundArguments(nodes, source, callNode, bindings, argumentTypes, argumentFacts, parameters, candidate.ParamNames, candidate.ParamDefaultKinds, candidate.ParamDefaultTexts, candidate.ParamModifierKinds, out score) {
                continue
            }
            if score > bestScore {
                bestScore = score
                selected = candidate
                selectedParameters = parameters
                selectedReturn = closedReturn
                selectedUsesParams = HasExplicitGenericParamsTail(candidate.ParamModifierKinds)
                tied = false
            } else if score == bestScore && selected != null && !Object.ReferenceEquals(selected.Builder, candidate.Builder) {
                candidateUsesParams := HasExplicitGenericParamsTail(candidate.ParamModifierKinds)
                tieBreak := CompareExplicitGenericBoundTie(selectedUsesParams, selectedParameters.Length, candidateUsesParams, parameters.Length, argumentTypes.Length)
                if tieBreak == AnalyzerOverloadSpecificity.RightIsBetter {
                    selected = candidate
                    selectedParameters = parameters
                    selectedReturn = closedReturn
                    selectedUsesParams = candidateUsesParams
                    tied = false
                } else if tieBreak == AnalyzerOverloadSpecificity.NeitherIsBetter {
                    tied = true
                }
            }
        }
        if selected == null || tied || !TryAppendBoundArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, argumentTypes, argumentFacts, selectedParameters, selected.ParamNames, selected.ParamDefaultKinds, selected.ParamDefaultTexts, selected.ParamModifierKinds) {
            return false
        }
        selectedGenerics := selected.Generics
        sourceRegistry := new Dictionary<string, ColumnarStructDef>(StringComparer.Ordinal)
        for sourceDefinition in bindings.SourceTypeDefinitions {
            sourceRegistry[sourceDefinition.DeclaredTypeName] = sourceDefinition
        }
        if selectedGenerics == null || !ColumnarGenericConstraintPlanner.TryValidateGenericSiblingConstraints(selectedGenerics.TypeParams, selectedGenerics.SpecialConstraints, selectedGenerics.BaseConstraints, selectedGenerics.InterfaceConstraints, methodArguments, methodArguments, sourceRegistry) {
            return false
        }
        definitionMethod: MethodInfo = selected.Builder
        if ownerType.IsGenericType && !ownerType.IsGenericTypeDefinition {
            definitionMethod = ColumnarClosedGenericMemberResolver.ResolveMethod(ownerType, selected.Builder)
        }
        closedMethod := definitionMethod.MakeGenericMethod(methodArguments)
        methodIndex := plan.AddMethodWithSignature(closedMethod, ownerType, selectedParameters, selectedReturn, true, false)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        resultType = selectedReturn
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // A SOURCE static generic method whose type arguments are inferred from its arguments. This is
    // the same inference and overload selection the bare generic sibling-call owner performs, with
    // the declaring type's generic arguments substituted before method inference and the exact
    // selected builder rebound to a constructed source owner afterward.
    static func TryAppendInferredGenericSourceStaticCall(nodes: ColumnarNodeTable, source: string, callNode: int, ownerName: string, memberName: string, owner: ColumnarStructDef, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        candidates: List<ColumnarStaticMethodDef>? = null
        if !owner.StaticMethods.TryGetValue(memberName, out candidates) || candidates == null {
            return false
        }

        ownerType: Type = owner.Builder
        ownerParameters := owner.Builder.GetGenericArguments()
        if ownerParameters.Length > 0 {
            scope := ColumnarBindingScopeFacts.Of(nodes)
            resolvedOwnerType := typeof(object)
            claimed := false
            if scope == null || !scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, ownerName, bindings, out resolvedOwnerType, out claimed) {
                return false
            }
            ownerType = resolvedOwnerType
        }
        ownerArguments := ownerType.IsGenericType ? ownerType.GetGenericArguments() : new Type[](0)

        selected: ColumnarStaticMethodDef? = null
        selectedMethod: MethodInfo? = null
        selectedParameters: Type[]? = null
        selectedReturn: Type? = null
        selectedUsesParams := false
        bestScore := -1
        tied := false
        for candidate in candidates {
            generics := candidate.Generics
            if generics == null || generics.TypeParams.Length == 0 || candidate.ParamTypes.Length != argumentTypes.Length || candidate.ParamNames.Length != candidate.ParamTypes.Length || candidate.ParamDefaultKinds.Length != candidate.ParamTypes.Length || candidate.ParamDefaultTexts.Length != candidate.ParamTypes.Length || candidate.ParamModifierKinds.Length != candidate.ParamTypes.Length {
                continue
            }

            ownership = ColumnarDirectCallOwnership.OwnedRejected
            inferenceParameters := new Type[](candidate.ParamTypes.Length)
            valid := true
            parameterIndex := 0
            while parameterIndex < inferenceParameters.Length {
                inferredParameter: Type = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericMemberType(ownerParameters, ownerArguments, generics.TypeParams, generics.TypeParams, candidate.ParamTypes[parameterIndex], out inferredParameter) {
                    valid = false
                    break
                }
                inferenceParameters[parameterIndex] = inferredParameter
                parameterIndex += 1
            }
            if !valid {
                continue
            }

            methodArguments := new Type[](generics.TypeParams.Length)
            if !TryInferBareSiblingTypeArguments(generics.TypeParams, inferenceParameters, argumentTypes, argumentFacts, methodArguments) {
                continue
            }

            sourceRegistry := new Dictionary<string, ColumnarStructDef>(StringComparer.Ordinal)
            for sourceDefinition in bindings.SourceTypeDefinitions {
                sourceRegistry[sourceDefinition.DeclaredTypeName] = sourceDefinition
            }
            if !ColumnarGenericConstraintPlanner.TryValidateGenericSiblingConstraints(generics.TypeParams, generics.SpecialConstraints, generics.BaseConstraints, generics.InterfaceConstraints, methodArguments, methodArguments, sourceRegistry) {
                continue
            }

            closedParameters := new Type[](candidate.ParamTypes.Length)
            parameterIndex = 0
            while parameterIndex < closedParameters.Length {
                closedParameter: Type = null
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericMemberType(ownerParameters, ownerArguments, generics.TypeParams, methodArguments, candidate.ParamTypes[parameterIndex], out closedParameter) {
                    valid = false
                    break
                }
                closedParameters[parameterIndex] = closedParameter
                parameterIndex += 1
            }
            closedReturn: Type = null
            if !valid || !ColumnarGenericConstraintPlanner.TrySubstituteGenericMemberType(ownerParameters, ownerArguments, generics.TypeParams, methodArguments, candidate.ReturnType, out closedReturn) {
                continue
            }

            score := -1
            if !TryScoreExplicitGenericBoundArguments(nodes, source, callNode, bindings, argumentTypes, argumentFacts, closedParameters, candidate.ParamNames, candidate.ParamDefaultKinds, candidate.ParamDefaultTexts, candidate.ParamModifierKinds, out score) {
                continue
            }
            closedMethod: MethodInfo = candidate.Builder
            if ownerType.IsGenericType && !ownerType.IsGenericTypeDefinition {
                closedMethod = ColumnarClosedGenericMemberResolver.ResolveMethod(ownerType, candidate.Builder)
            }
            try {
                closedMethod = closedMethod.MakeGenericMethod(methodArguments)
            } catch {
                continue
            }

            if score > bestScore {
                bestScore = score
                selected = candidate
                selectedMethod = closedMethod
                selectedParameters = closedParameters
                selectedReturn = closedReturn
                selectedUsesParams = HasExplicitGenericParamsTail(candidate.ParamModifierKinds)
                tied = false
            } else if score == bestScore && selected != null && !Object.ReferenceEquals(selected.Builder, candidate.Builder) {
                candidateUsesParams := HasExplicitGenericParamsTail(candidate.ParamModifierKinds)
                if selectedParameters == null {
                    continue
                }
                tieBreak := CompareExplicitGenericBoundTie(selectedUsesParams, selectedParameters.Length, candidateUsesParams, closedParameters.Length, argumentTypes.Length)
                if tieBreak == AnalyzerOverloadSpecificity.RightIsBetter {
                    selected = candidate
                    selectedMethod = closedMethod
                    selectedParameters = closedParameters
                    selectedReturn = closedReturn
                    selectedUsesParams = candidateUsesParams
                    tied = false
                } else if tieBreak == AnalyzerOverloadSpecificity.NeitherIsBetter {
                    tied = true
                }
            }
        }

        if selected == null || tied || selectedMethod == null || selectedParameters == null || selectedReturn == null || !TryAppendBoundArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, argumentTypes, argumentFacts, selectedParameters, selected.ParamNames, selected.ParamDefaultKinds, selected.ParamDefaultTexts, selected.ParamModifierKinds) {
            return false
        }
        methodIndex := plan.AddMethodWithSignature(selectedMethod, ownerType, selectedParameters, selectedReturn, true, false)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        resultType = selectedReturn
        ownership = ColumnarDirectCallOwnership.Planned
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // The explicit generic callee stores its complete dotted value name and its type-reference
    // children. Resolve those facts before consulting the exact external catalog; unsupported
    // generic callees remain outside this fixed direct-call owner with a fully rolled-back plan.
    static func TryAppendExplicitGenericStaticCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, checkpoint: ColumnarCodePlanCheckpoint, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)

        calleeName := nodes.Text(source, callee)
        separator := calleeName.LastIndexOf(".", StringComparison.Ordinal)
        if separator <= 0 || separator == calleeName.Length - 1 {
            plan.Rollback(checkpoint)
            return false
        }

        ownerName := calleeName.Substring(0, separator)
        memberName := calleeName.Substring(separator + 1)
        rootSeparator := ownerName.IndexOf(".", StringComparison.Ordinal)
        rootName := rootSeparator > 0 ? ownerName.Substring(0, rootSeparator) : ownerName
        if bindings.IsValueBinding(rootName) || bindings.IsCallable(rootName) || bindings.Enums.ContainsKey(ownerName) || bindings.Enums.ContainsKey(rootName) {
            plan.Rollback(checkpoint)
            return false
        }
        if nodes.HasAdditionalRootBinding(rootName) || ContainsName(nodes.VisibleTypeParameterNames, rootName) {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            plan.Rollback(checkpoint)
            return false
        }

        scope := ColumnarBindingScopeFacts.Of(nodes)
        if scope != null && scope.IsFileImportAliasRoot(rootName) {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }
        if scope != null && ownerName != rootName && scope.IsTypeAliasRoot(rootName) {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }
        if scope == null {
            plan.Rollback(checkpoint)
            return false
        }

        typeArguments := new Type[](ColumnarGenericCalleeFacts.TypeArgumentCount(nodes, callee))
        typeArgumentIndex := 0
        while typeArgumentIndex < typeArguments.Length {
            canonical := ""
            resolvedType := typeof(object)
            claimed := false
            if !ColumnarTypeOfPlanner.TryBuildTypeCanonical(nodes, source, ColumnarGenericCalleeFacts.TypeArgumentNode(nodes, callee, typeArgumentIndex), 0, out canonical) || !scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, canonical, bindings, out resolvedType, out claimed) {
                if claimed {
                    ownership = ColumnarDirectCallOwnership.OwnedRejected
                }
                plan.Rollback(checkpoint)
                return false
            }
            typeArguments[typeArgumentIndex] = resolvedType
            typeArgumentIndex += 1
        }

        exactSourceOwnerName := ""
        sourceOwnerBlocked := false
        sourceOwnerResolved := scope == null
        sourceOwner: ColumnarStructDef? = null
        resolvedSourceOwnerType := typeof(object)
        resolvedSourceOwnerClaimed := false
        if scope.TryResolveExactExplicitTypeInContext(nodes.EnclosingTypeName, ownerName, bindings, out resolvedSourceOwnerType, out resolvedSourceOwnerClaimed) && (ColumnarTypeOfPlanner.IsClosedSourceGeneric(resolvedSourceOwnerType) || resolvedSourceOwnerType is TypeBuilder) {
            sourceOwner = ColumnarNamedArgumentBinder.FindReceiverDefinition(resolvedSourceOwnerType, bindings.SourceTypeDefinitions)
            sourceOwnerResolved = sourceOwner != null
            sourceOwnerBlocked = true
        } else {
            sourceOwnerResolved = scope.TryResolveSourceStaticOwner(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out exactSourceOwnerName, out sourceOwnerBlocked)
        }
        if sourceOwnerResolved && sourceOwner == null {
            selectedSourceOwnerName := ownerName
            if scope != null {
                selectedSourceOwnerName = exactSourceOwnerName
            }
            sourceOwner = FindExactSourceOwner(selectedSourceOwnerName, bindings.SourceTypeDefinitions)
        }
        if sourceOwnerResolved && sourceOwner == null {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            plan.Rollback(checkpoint)
            return false
        }
        if sourceOwner != null {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            if TryAppendExplicitGenericSourceStaticCall(nodes, source, callNode, ownerName, memberName, sourceOwner, typeArguments, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }
            plan.Rollback(checkpoint)
            return false
        }
        if sourceOwnerBlocked {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            plan.Rollback(checkpoint)
            return false
        }
        arrayDeclaringTypeIdentity := ""
        if ColumnarExternalBindingPlans.TryGetArrayEmptyExplicitGenericOwner(ownerName, memberName, typeArguments.Length, argumentTypes.Length, out arrayDeclaringTypeIdentity) {
            if IsArrayEmptySourceElement(typeArguments[0], bindings.SourceTypeDefinitions) {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                arrayType := typeof(object)
                if !scope.TryResolveExternalStaticOwner(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, arrayDeclaringTypeIdentity, out arrayType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                arraySelection := ColumnarRuntimeDirectCallSelection.Empty()
                if !ColumnarRuntimeDirectCallResolver.TrySelectArrayEmpty(arrayType, typeArguments[0], out arraySelection) || !AppendRuntimeSelection(nodes, source, callNode, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, arraySelection, out resultType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }
        }

        // A method type parameter in an async state machine is owned by a generated type, so the
        // string-based external catalog cannot describe it. Keep the normal catalog as the owner
        // for closed, concrete calls; for builder-bound type arguments, select the exact reflected
        // generic method from the semantically resolved external owner and carry the open argument
        // through the emitted call signature. Closed external calls remain owned by the reviewed
        // call catalog; reflecting any generic method here would silently widen its accepted surface.
        if HasBuilderBoundTypeArgument(typeArguments, bindings) {
            if TryAppendExplicitGenericExternalStaticCall(nodes, source, callNode, rootName, ownerName, memberName, typeArguments, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            plan.Rollback(checkpoint)
            return false
        }

        externalPlan := ColumnarExternalBindingPlans.GetExplicitGenericStaticCallPlan(ownerName, memberName, TypeNames(typeArguments), TypeNames(argumentTypes))
        if !externalPlan.IsSupported {
            // A LAMBDA THE ANALYZER CONVERTED CARRIES THE ANALYZER'S DECISION. The catalog above
            // describes closed calls by argument type names and has no row for a delegate a lambda
            // became, so `Task.Run<int>(() => 11)` found nothing there. With the converted delegate as
            // the argument's type, reflected selection over the semantically resolved owner picks the
            // overload the analyzer chose, so it is not a second, independent guess.
            if HasAnalyzerConvertedLambdaArgument(nodes, callNode, argumentTypes) {
                if TryAppendExplicitGenericExternalStaticCall(nodes, source, callNode, rootName, ownerName, memberName, typeArguments, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                    ownership = ColumnarDirectCallOwnership.Planned
                    return true
                }
            }
            plan.Rollback(checkpoint)
            return false
        }

        ownership = ColumnarDirectCallOwnership.OwnedRejected
        lookupType := typeof(object)
        if !scope.TryResolveExternalStaticOwner(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, externalPlan.DeclaringTypeName, out lookupType) {
            plan.Rollback(checkpoint)
            return false
        }

        runtimeSelection := ColumnarRuntimeDirectCallSelection.Empty()
        if !ColumnarRuntimeDirectCallResolver.TrySelect(externalPlan, lookupType, true, out runtimeSelection) || !AppendRuntimeSelection(nodes, source, callNode, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, runtimeSelection, out resultType) {
            plan.Rollback(checkpoint)
            return false
        }

        ownership = ColumnarDirectCallOwnership.Planned
        return true
    }

    // THE CANDIDATES A CALL WITH AN ANALYZER-CONVERTED LAMBDA MAY BIND: the analyzer's selected
    // declaration only. A converted delegate type still converts to more than one overload —
    // `Func<Task<int>>` fits `Run(Func<Task>)` by variance, `Run<TResult>(Func<TResult>)` with
    // `TResult = Task<int>` and `Run<TResult>(Func<Task<TResult>>)` — and the analyzer already chose
    // among them by C#'s better-conversion rules. Any other call, or one whose selection matches
    // none of `candidates`, keeps the full set.
    static func AnalyzerSelectedRuntimeCandidates(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, argumentTypes: Type[], candidates: MethodInfo[]): MethodInfo[] {
        if candidates.Length < 2 || !HasAnalyzerConvertedLambdaArgument(nodes, callNode, argumentTypes) {
            return candidates
        }
        analyzerBinding: AnalyzerInvocationBinding? = null
        found := TryGetAnalyzerInvocationBinding(nodes, source, callNode, bindings, out analyzerBinding)
        if !found || analyzerBinding == null || analyzerBinding.ReflectedMethod == null {
            return candidates
        }
        selected := new List<MethodInfo>()
        for candidate in candidates {
            matches := false
            try {
                matches = ColumnarAnalyzerCallSelection.IsSameDeclaration(candidate, analyzerBinding.ReflectedMethod)
            } catch ex: NotSupportedException {
                matches = false
            } catch ex: InvalidOperationException {
                matches = false
            }
            if matches {
                selected.Add(candidate)
            }
        }
        if selected.Count == 0 {
            return candidates
        }
        return selected.ToArray()
    }

    // Whether `method` is one of `candidates` by declaration (a closed generic method is its definition).
    static func IsAmongCandidates(method: MethodInfo?, candidates: MethodInfo[]): bool {
        if method == null {
            return false
        }
        for candidate in candidates {
            matches := false
            try {
                matches = ColumnarAnalyzerCallSelection.IsSameDeclaration(method, candidate)
            } catch ex: NotSupportedException {
                matches = false
            } catch ex: InvalidOperationException {
                matches = false
            }
            if matches {
                return true
            }
        }
        return false
    }

    // Whether some written argument is a lambda that `TryGetArgumentTypes` typed as the delegate the
    // analyzer converted it to (rather than the contextual `Delegate` placeholder).
    static func HasAnalyzerConvertedLambdaArgument(nodes: ColumnarNodeTable, callNode: int, argumentTypes: Type[]): bool {
        index := 0
        while index < argumentTypes.Length && index + 1 < nodes.ChildCount(callNode) {
            argumentNode := ColumnarPlannerSupport.UnwrapParentheses(nodes, ColumnarNamedArgumentBinder.ArgumentValueNode(nodes, nodes.Child(callNode, index + 1)))
            argumentType := argumentTypes[index]
            if argumentNode >= 0 && ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(argumentNode)) && argumentType != null && argumentType != typeof(Delegate) && typeof(Delegate).IsAssignableFrom(argumentType) {
                return true
            }
            index += 1
        }
        return false
    }

    static func HasBuilderBoundTypeArgument(typeArguments: Type[], bindings: ColumnarFragmentBindings): bool {
        iteratorEmitter := bindings == null ? null : bindings.IteratorMoveNextEmitter
        if iteratorEmitter == null || !iteratorEmitter.IsAsync || iteratorEmitter.Context == null {
            return false
        }

        genericParameters := iteratorEmitter.Context.GenericParameters
        for typeArgument in typeArguments {
            if typeArgument == null || ContainsActiveStateMachineGenericParameter(typeArgument, genericParameters) {
                return true
            }
        }
        return false
    }

    static func ContainsActiveStateMachineGenericParameter(valueType: Type, genericParameters: Type[]): bool {
        if valueType == null || genericParameters == null {
            return false
        }
        for genericParameter in genericParameters {
            if Object.ReferenceEquals(valueType, genericParameter) {
                return true
            }
        }

        if ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(valueType) {
            elementType := valueType.GetElementType()
            return elementType != null && ContainsActiveStateMachineGenericParameter(elementType, genericParameters)
        }

        if !valueType.IsGenericType {
            return false
        }

        for genericArgument in valueType.GetGenericArguments() {
            if ContainsActiveStateMachineGenericParameter(genericArgument, genericParameters) {
                return true
            }
        }
        return false
    }

    static func TryAppendExplicitGenericExternalStaticCall(nodes: ColumnarNodeTable, source: string, callNode: int, rootName: string, ownerName: string, memberName: string, typeArguments: Type[], bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        checkpoint := plan.CreateCheckpoint()
        scope := ColumnarBindingScopeFacts.Of(nodes)
        ownerType := typeof(object)
        if scope == null || !scope.TryResolveExternalStaticOwnerType(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out ownerType) {
            return false
        }

        selection := ColumnarExplicitRuntimeGenericMethodResolver.ResolveWithFacts(ownerType, memberName, typeArguments, argumentTypes, argumentFacts, true)
        method := selection.Method
        declaringType := method == null ? null : method.DeclaringType
        if !selection.IsSelected || method == null || declaringType == null || method.IsAbstract {
            return false
        }

        parameters := method.GetParameters()
        if parameters == null || selection.ParameterTypes.Length != parameters.Length || argumentTypes.Length > parameters.Length {
            return false
        }
        providedTypes := new Type[](argumentTypes.Length)
        providedModifiers := new int[](argumentTypes.Length)
        parameterModifiers := ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(parameters)
        index := 0
        while index < argumentTypes.Length {
            providedTypes[index] = selection.ParameterTypes[index]
            providedModifiers[index] = parameterModifiers[index]
            index += 1
        }

        if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, providedTypes, argumentFacts, providedModifiers, null, true, false) {
            plan.Rollback(checkpoint)
            return false
        }

        index = argumentTypes.Length
        while index < parameters.Length {
            if !ColumnarExtensionMethodResolver.TryAppendOptionalDefault(plan, parameters[index], selection.ParameterTypes[index]) {
                plan.Rollback(checkpoint)
                return false
            }
            index += 1
        }

        methodIndex := plan.AddMethodWithSignature(method, declaringType, selection.ParameterTypes, selection.ReturnType, true, false)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        resultType = selection.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func IsArrayEmptySourceElement(elementType: Type, sourceDefinitions: IEnumerable<ColumnarStructDef>): bool {
        if !(elementType is TypeBuilder) {
            return false
        }

        candidate := ColumnarSourceDefinitionResolver.FindByBuilderIdentity(sourceDefinitions, elementType)
        if candidate == null || !candidate.IsReference || candidate.Builder.IsGenericTypeDefinition {
            return false
        }

        return true
    }

    // `base.M(args)` — THE MEMBER THE BASE DECLARES, DISPATCHED NON-VIRTUALLY.
    //
    // Argument zero is the receiver here exactly as it is for an implicit-`this` call, so only two
    // things differ, and both are the whole point of writing `base`:
    //
    //   * LOOKUP STARTS AT THE DIRECT BASE. An override that calls `base.M()` must reach the
    //     implementation it replaced, so the subclass's own declaration is skipped rather than
    //     preferred.
    //   * DISPATCH IS `call`, NEVER `callvirt`. A virtual dispatch would re-enter the override and
    //     recurse until the stack is gone; the whole reason the CLR has a non-virtual call on a
    //     virtual method is this one form.
    //
    // Both halves of the base surface are covered by the owners that already exist: a base being
    // emitted in this same compilation resolves through the source resolver against the recorded
    // base definition, and a runtime base through the ordinary runtime resolver. An ABSTRACT base
    // member is refused — there is no implementation to reach, and `call` on one is unverifiable IL.
    static func TryAppendBaseCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, checkpoint: ColumnarCodePlanCheckpoint, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.OwnedRejected
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        memberName := nodes.Text(source, callee)
        current := bindings.CurrentInstance
        currentDefinition: ColumnarStructDef? = null
        if current != null {
            currentDefinition = current.SourceDefinition
        }

        if nodes.ChildCount(callee) != 0 || memberName.Length == 0 || current == null || currentDefinition == null {
            plan.Rollback(checkpoint)
            return false
        }

        sourceBase := currentDefinition.BaseDef
        exactBaseType := currentDefinition.ExactBaseType
        if sourceBase != null && exactBaseType != null {
            closedBase := ColumnarSourceDirectCallResolver.ExactSourceTypeMatch(sourceBase, exactBaseType)
            // The last argument says what `base.` means to the family-receiver rule: the written
            // receiver is the base, but argument zero is `this`, so the receiver IS the accessing type.
            sourceSelection := ColumnarSourceDirectCallResolver.ResolveKnownInstance(sourceBase, exactBaseType, closedBase, memberName, argumentTypes, argumentFacts, currentDefinition, true, true)

            if sourceSelection.IsSelected && !sourceSelection.IsAbstract {
                if !AppendSourceSelection(nodes, source, callNode, -1, true, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, NonVirtualBaseSelection(sourceSelection, current.ExactType), out resultType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }

            if sourceSelection.IsSourceType && ColumnarSourceDirectCallResolver.HasInstanceDeclaration(sourceBase, memberName) {
                plan.Rollback(checkpoint)
                return false
            }
        }

        // No source base declares the name — the base is a runtime class (declared or the implicit
        // `System.Object`), and its members are ordinary runtime instance members.
        runtimeBase := ResolveExternalRuntimeBase(currentDefinition)
        if runtimeBase == null {
            runtimeBase = typeof(object)
        }

        // `base.M()` inside a derived type reaches everything the base declares protected.
        runtimeSelection := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveInheritedWithFacts(runtimeBase, memberName, argumentTypes, argumentFacts, false)

        runtimeMethod := runtimeSelection.Method
        if !runtimeSelection.IsSelected || runtimeMethod == null || runtimeMethod.IsAbstract {
            plan.Rollback(checkpoint)
            return false
        }

        receiverIndex := ColumnarBoundIdentifierPlanner.GetOrAddArgument(plan, 0, current.ExactType, false)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), receiverIndex)

        if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, runtimeSelection.ParameterTypes, argumentFacts, ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(runtimeMethod.GetParameters()), current.ExactType, true, true) {
            plan.Rollback(checkpoint)
            return false
        }

        runtimeMethodIndex := plan.AddMethodWithSignature(runtimeMethod, runtimeSelection.DeclaringType, runtimeSelection.ParameterTypes, runtimeSelection.ReturnType, false, false)

        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), runtimeMethodIndex)
        resultType = runtimeSelection.ReturnType
        if IsVoidType(resultType) && callFragment != 0 && !plan.IsMethodBodyRootFragment(callFragment) {
            plan.Rollback(checkpoint)
            return false
        }

        ownership = ColumnarDirectCallOwnership.Planned
        return true
    }

    // The base's selection, re-stated for the `base.` form: the RECEIVER is the current instance (it
    // is argument zero, whatever the base's own type is) and the dispatch is non-virtual. Everything
    // that names the member — the handle, its declaring type and its closed signature — is the base
    // selection's own.
    static func NonVirtualBaseSelection(selection: ColumnarSourceDirectCallSelection, receiverType: Type): ColumnarSourceDirectCallSelection {
        return new ColumnarSourceDirectCallSelection(
            selection.Status,
            ColumnarSourceDirectCallDispatch.Call,
            selection.SourceDefinition,
            receiverType,
            selection.DeclaringType,
            selection.Method,
            selection.ParameterTypes,
            selection.ReturnType,
            selection.ReceiverIsReference,
            selection.IsStatic,
            selection.IsAbstract,
            selection.ParameterModifierKinds
        )
    }

    static func TryAppendBareCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, checkpoint: ColumnarCodePlanCheckpoint, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        if nodes.ChildCount(callee) != 0 {
            plan.Rollback(checkpoint)
            return false
        }

        memberName := nodes.Text(source, callee)
        explicitThis := ColumnarExpressionSyntaxFacts.IsExplicitThisIdentifier(nodes, source, callee)

        if memberName.Length == 0 {
            plan.Rollback(checkpoint)
            return false
        }

        // `HasSiblingCallable` has already excluded names whose provisional analyzer binding is an
        // enclosing member (`ColumnarProvisionalMemberBinding`), so a sibling reaching this arm has
        // no colliding member. Other callable names (visible local functions and residual
        // declared-callable names) stay legacy.
        if !explicitThis && bindings.HasSiblingCallable(memberName) {
            return TryAppendSiblingCall(nodes, source, callNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, memberName, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType)
        }

        if !explicitThis && bindings.IsCallable(memberName) {
            plan.Rollback(checkpoint)
            return false
        }

        // A delegate-typed value binding (local/parameter/lifted/boxed) with no same-named method
        // tier is invoked through the delegate's Invoke method. The mechanical host's pinned
        // method-beats-value order means any instance method (at any arity) on the current type, any
        // static method at this arity on the enclosing type, or any sibling keeps the name terminal
        // for its own owner, so those cases fall through to ordinary resolution below.
        // The name must not be a METHOD's on any tier — the mechanical host's pinned
        // method-beats-value order means any instance method (at any arity) on the current type, any
        // static method at this arity on the enclosing type, or any sibling keeps the name terminal
        // for its own owner. What is left is a delegate-typed VALUE, and it no longer matters whether
        // that value shadows a sibling nor whether the receiver was written: a delegate field of the
        // current instance is as callable as a delegate local, `this.` in front of it changes
        // nothing, and all of them are `Invoke` on the value's own type.
        if !bindings.HasSiblingCallable(memberName) && !HasCurrentInstanceMethodAnyArity(bindings, memberName) && !HasEnclosingStaticMethodAtArity(bindings, memberName, argumentTypes.Length) && ((!explicitThis && bindings.IsSiblingShadowedByValue(memberName)) || IsDelegateValueCallee(nodes, source, callee, bindings)) {
            return TryAppendDelegateInvoke(nodes, source, callNode, callee, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType)
        }

        // THE IMPLICIT RECEIVER: argument 0 in an ordinary member body, or the declaring type's
        // instance a synthesized body (an instance iterator's machine) holds in a field of its own.
        // Every tier below asks the same definition and dispatches on the same exact type, and
        // `AppendImplicitReceiverLoad` is the one place that knows how the instance is reached.
        currentDefinition := bindings.ImplicitInstanceDefinition()
        currentType := bindings.ImplicitInstanceType()
        if currentDefinition == null || currentType == null {
            currentDefinition = null
        }

        if currentDefinition != null && ColumnarSourceDirectCallResolver.HasInstanceDeclarationAtArity(currentDefinition, memberName, argumentTypes.Length) {
            // A contextual lambda's first parameter temporarily occupies ordinal zero while this
            // binding still carries the enclosing instance. Explicit receiver and static calls are
            // safe in that frame, but an implicit instance call would load the lambda parameter as
            // `this`; leave just that call shape to the enclosing lambda emitter.
            if bindings.CurrentInstance != null && bindings.HasParameterOrdinal(0) {
                ownership = ColumnarDirectCallOwnership.NotOwned
                legacyWholeSubtreePlanning = true
                plan.Rollback(checkpoint)
                return false
            }
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            if !explicitThis && bindings.IsValueBinding(memberName) {
                plan.Rollback(checkpoint)
                return false
            }

            selection := ColumnarSourceDirectCallResolver.ResolveImplicitInstance(currentDefinition, currentType, memberName, argumentTypes, argumentFacts)

            if !selection.IsSelected {
                if HasExcludedInstanceOwnerAtArity(currentDefinition, currentType, memberName, argumentTypes.Length) {
                    ownership = ColumnarDirectCallOwnership.NotOwned
                    legacyWholeSubtreePlanning = true
                }

                plan.Rollback(checkpoint)
                return false
            }

            if !AppendSourceSelection(nodes, source, callNode, -1, true, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, selection, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.Planned
            return true
        }

        if currentDefinition != null && HasExcludedInstanceOwnerAtArity(currentDefinition, currentType, memberName, argumentTypes.Length) {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }

        // Implicit-`this` (bare `Ok(data)`) or explicit-`this` (`this.Ok(data)`, which the parser
        // flattens to this same leaf-identifier callee) call to a method INHERITED FROM AN EXTERNAL
        // RUNTIME BASE class (-> Microsoft.AspNetCore.Mvc.ControllerBase.Ok(object) inside a source
        // `WeatherController: ControllerBase`). A source declaration of this name at any arity hides
        // the entire external chain and was resolved above, so this branch fires only when the source
        // hierarchy declares nothing of the name; a value binding shadows the bare form but not the
        // explicit `this.` form. Selection reuses the exact runtime member-call machinery (fixed
        // arity, non-generic, ordinary parameters, conversion-admitted overload ranking, and the
        // receiver's call/callvirt instruction) applied to the recorded external base and its own
        // inherited chain, loading the current instance as the receiver. A non-selected inherited
        // shape (excluded generic/params/by-ref, arity mismatch, or ambiguous set) is not claimed.
        if currentDefinition != null && (explicitThis || !bindings.IsValueBinding(memberName)) && !ColumnarSourceDirectCallResolver.HasInstanceDeclaration(currentDefinition, memberName) {
            externalBase := ResolveExternalRuntimeBase(currentDefinition)
            // A SOURCE CLASS WITH NO `:` CLAUSE STILL HAS A BASE, AND IT IS `System.Object`. The walk
            // above reports the implicit base as NO answer because it contributes nothing BEYOND
            // object's own surface — but object's own surface is exactly what `this.GetType()` asks
            // for, and with nothing here to answer it the whole call was claimed and rejected, while
            // `(this as object).GetType()` emitted. A reference receiver is `ldarg.0` either way; a
            // value `this` is a managed pointer whose inherited dispatch needs a box, so a struct
            // keeps the existing answer.
            if externalBase == null && currentDefinition.IsReference {
                externalBase = typeof(object)
            }
            if externalBase != null {
                if bindings.CurrentInstance != null && bindings.HasParameterOrdinal(0) {
                    ownership = ColumnarDirectCallOwnership.NotOwned
                    legacyWholeSubtreePlanning = true
                    plan.Rollback(checkpoint)
                    return false
                }
                inherited := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveInheritedWithFacts(externalBase, memberName, argumentTypes, argumentFacts, false)

                if inherited.IsSelected {
                    ownership = ColumnarDirectCallOwnership.OwnedRejected
                    if !AppendInheritedImplicitSelection(nodes, source, callNode, currentType, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, inherited, out resultType) {
                        plan.Rollback(checkpoint)
                        return false
                    }

                    ownership = ColumnarDirectCallOwnership.Planned
                    return true
                }
            }
        }

        if explicitThis {
            // AN INHERITED MEMBER THIS PLANNER DOES NOT SELECT IS YIELDED, NOT REFUSED, exactly as the
            // bare spelling of the same call is. `this.Shuffle(items)` inside `class Dice: Random` names
            // a GENERIC method whose type argument the argument decides, which the fixed-shape selection
            // above excludes; the residual's inherited tier (`TryEmitInheritedExternalBareCall`) infers
            // it, and it reads `this.Shuffle` and `Shuffle` as the same name. Refusing here made the
            // bare call emit while the `this.` call declined. A name no base exposes is still refused,
            // and so is one a value binding also answers to, which the residual would read first.
            if currentDefinition != null && !bindings.IsValueBinding(memberName) && ColumnarProvisionalMemberBinding.ExposesToDerivedType(ResolveExternalRuntimeBase(currentDefinition), memberName) {
                ownership = ColumnarDirectCallOwnership.NotOwned
                legacyWholeSubtreePlanning = true
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.OwnedRejected
            plan.Rollback(checkpoint)
            return false
        }

        enclosing := bindings.EnclosingTypeDefinition
        if enclosing == null || !ColumnarSourceDirectCallResolver.HasStaticDeclarationAtArity(enclosing, memberName, argumentTypes.Length) {
            plan.Rollback(checkpoint)
            return false
        }

        // The ordinary static selector owns fixed signatures. A generic static member referenced
        // without an explicit type argument needs the same source owner with method arguments
        // inferred from the already typed call operands, including when this call is in a state
        // machine's MoveNext body.
        if TryAppendInferredGenericSourceStaticCall(nodes, source, callNode, enclosing.DeclaredTypeName, memberName, enclosing, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out ownership, out legacyWholeSubtreePlanning, out resultType) {
            return true
        }
        if ownership == ColumnarDirectCallOwnership.OwnedRejected {
            plan.Rollback(checkpoint)
            return false
        }

        ownership = ColumnarDirectCallOwnership.OwnedRejected
        if bindings.IsValueBinding(memberName) {
            plan.Rollback(checkpoint)
            return false
        }

        staticSelection := ColumnarSourceDirectCallResolver.ResolveImplicitStatic(enclosing, enclosing.Builder, memberName, argumentTypes, argumentFacts)

        if !staticSelection.IsSelected {
            if HasExcludedStaticOwnerAtArity(enclosing, memberName, argumentTypes.Length) {
                ownership = ColumnarDirectCallOwnership.NotOwned
                legacyWholeSubtreePlanning = true
            }

            plan.Rollback(checkpoint)
            return false
        }

        if !AppendSourceSelection(nodes, source, callNode, -1, false, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, staticSelection, out resultType) {
            plan.Rollback(checkpoint)
            return false
        }

        ownership = ColumnarDirectCallOwnership.Planned
        return true
    }

    // The external runtime base this definition inherits from, through the one inherited-base walk.
    // The definition is asked without an exact receiver type, so a base template written in the
    // link's own type parameters stays open — which is what a call planned against the DEFINITION
    // needs; a caller holding a closed receiver asks `ColumnarInheritedExternalBase.Resolve` with it.
    static func ResolveExternalRuntimeBase(definition: ColumnarStructDef): Type? {
        return ColumnarInheritedExternalBase.Resolve(definition, null)
    }

    // A loose existence check for the entry-gate only: does the recorded external base (or its own
    // inherited chain) declare any instance method of this name and arity that a derived type here
    // may reach? Exact overload selection and the excluded-shape fence run in the inherited-external
    // arm; this just keeps a plausible inherited call from bailing out with the other unknown bare
    // names.
    //
    // IT ASKS THE SAME CANDIDATE SET THE ARM BEHIND IT RESOLVES OVER, which it did not: the gate
    // enumerated PUBLIC methods only, so `SetItem(0, value)` inside a `Collection<T>` subclass — a
    // `protected virtual` member the arm behind this gate selects perfectly well — bailed out here
    // and declined as an unresolvable bare call, while `this.SetItem(0, value)` emitted. The two
    // spellings name the same member of the same receiver; a gate narrower than its own arm is a gap,
    // not a rule.
    static func HasInheritedExternalInstanceMethod(definition: ColumnarStructDef, memberName: string, argumentCount: int): bool {
        externalBase := ResolveExternalRuntimeBase(definition)
        if externalBase == null {
            return false
        }

        return ColumnarOrdinaryRuntimeDirectCallResolver.HasInstanceMethodAtArity(externalBase, memberName, argumentCount, true)
    }

    // Emit a bare implicit-`this` call to an inherited external-base instance method: load the
    // current instance (argument zero) as the receiver value, emit each argument on its exact
    // parameter type, and dispatch with the receiver's exact call/callvirt instruction. The
    // declaring type is the external method's real CLR owner; the loaded instance is verifiably
    // assignable to it, so no receiver cast is required.
    static func AppendInheritedImplicitSelection(nodes: ColumnarNodeTable, source: string, callNode: int, receiverType: Type, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, inferredArgumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, selection: ColumnarOrdinaryRuntimeDirectCallSelection, out resultType: Type): bool {
        resultType = typeof(int)
        method := selection.Method
        if !selection.IsSelected || method == null || selection.IsStatic {
            return false
        }

        AppendImplicitReceiverLoad(plan, bindings, receiverType, false)

        if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), inferredArgumentTypes, selection.ParameterTypes, argumentFacts, ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(method.GetParameters()), receiverType, true, !receiverType.IsValueType) {
            return false
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, selection.ParameterTypes, selection.ReturnType, false, method.IsAbstract)

        plan.AppendMethodInstruction((short)(selection.UsesCallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)

        resultType = selection.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // Emit an explicit-receiver call to an inherited external-base instance method (`this.Ok(data)`
    // or `controller.Ok(data)` where the receiver is a source type that extends a runtime base): load
    // the source receiver as a value against its own exact type, emit each argument, and dispatch the
    // inherited method. The loaded receiver is verifiably assignable to the method's declaring type.
    static func AppendInheritedExplicitSelection(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, receiverType: Type, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, inferredArgumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, selection: ColumnarOrdinaryRuntimeDirectCallSelection, out resultType: Type): bool {
        resultType = typeof(int)
        method := selection.Method
        if !selection.IsSelected || method == null || selection.IsStatic {
            return false
        }

        if !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, receiverType, true) {
            return false
        }

        if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), inferredArgumentTypes, selection.ParameterTypes, argumentFacts, ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(method.GetParameters()), receiverType, true, true) {
            return false
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, selection.ParameterTypes, selection.ReturnType, false, method.IsAbstract)

        plan.AppendMethodInstruction((short)(selection.UsesCallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)

        resultType = selection.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // A bare call to a top-level sibling function. The direct owner plans only the ordinary,
    // fixed-arity, non-generic shape the mechanical host would emit as a plain static Call; every
    // other admissible sibling shape (generic, by-ref/out/params parameters, arity mismatch, a
    // value binding that shadows the name, or an argument the planner cannot lower) yields the
    // whole subtree to the legacy sibling arm so its exact behavior is preserved. Because the name
    // is a sibling, this owner is terminal: it never falls through to the enclosing type's own
    // instance or static members, matching the host's bare-call precedence.
    static func TryAppendSiblingCall(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, memberName: string, checkpoint: ColumnarCodePlanCheckpoint, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)

        callee := nodes.Child(callNode, 0)
        calleeOffset := nodes.SpanStart(callee)
        if nodes.Kind(callee) == ColumnarExpressionNodeKind.GenericCallee {
            calleeOffset = GenericCalleeOffset(nodes, callee)
        }
        facts: ColumnarSiblingCallFacts? = null
        if !bindings.TryGetSiblingCallableAt(memberName, calleeOffset, out facts) || facts == null {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }

        // A local, parameter, lifted local, or boxed capture of the same name shadows the sibling.
        // The host then emits a delegate invoke or reports the method/value collision; keep the
        // whole subtree for that legacy path.
        if bindings.IsSiblingShadowedByValue(memberName) {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }

        // By-ref/out/params parameters and arity mismatches remain with their dedicated owner.
        // Generic sibling inference is handled here so an inline target-typed union case can be
        // closed after the other arguments have supplied its method type arguments.
        if HasNonOrdinarySiblingParameter(facts.ParameterTypes, facts.ParameterModifierKinds) || facts.ParameterTypes.Length != argumentTypes.Length {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }

        selectedMethod: MethodInfo? = null
        selectedParameterTypes: Type[]? = null
        selectedReturnType: Type? = null
        if facts.TypeParameterCount > 0 {
            genericParameters := facts.Method.GetGenericArguments()
            genericArguments := new Type[](genericParameters.Length)
            if genericParameters.Length != facts.TypeParameterCount || !TryInferBareSiblingTypeArguments(genericParameters, facts.ParameterTypes, argumentTypes, argumentFacts, genericArguments) {
                legacyWholeSubtreePlanning = true
                plan.Rollback(checkpoint)
                return false
            }

            sourceRegistry := new Dictionary<string, ColumnarStructDef>(StringComparer.Ordinal)
            for sourceDefinition in bindings.SourceTypeDefinitions {
                sourceRegistry[sourceDefinition.DeclaredTypeName] = sourceDefinition
            }
            if !ColumnarGenericConstraintPlanner.TryValidateGenericSiblingConstraints(genericParameters, facts.TypeParameterSpecialConstraints, facts.TypeParameterBaseConstraints, facts.TypeParameterInterfaceConstraints, genericArguments, genericArguments, sourceRegistry) {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }

            closedParameters := new Type[](facts.ParameterTypes.Length)
            parameterIndex := 0
            while parameterIndex < closedParameters.Length {
                closedParameter := typeof(object)
                if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(genericParameters, genericArguments, facts.ParameterTypes[parameterIndex], out closedParameter) {
                    ownership = ColumnarDirectCallOwnership.OwnedRejected
                    plan.Rollback(checkpoint)
                    return false
                }
                closedParameters[parameterIndex] = closedParameter
                parameterIndex += 1
            }
            closedReturn := typeof(object)
            if !ColumnarGenericConstraintPlanner.TrySubstituteGenericTypeArguments(genericParameters, genericArguments, facts.ReturnType, out closedReturn) {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }
            try {
                selectedMethod = facts.Method.MakeGenericMethod(genericArguments)
            } catch {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }
            selectedParameterTypes = closedParameters
            selectedReturnType = closedReturn
        }

        if !AppendSiblingSelection(nodes, source, callNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, facts, out resultType, -1, null, selectedMethod, selectedParameterTypes, selectedReturnType) {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }

        ownership = ColumnarDirectCallOwnership.Planned
        return true
    }

    // Where the analyzer records a member-access callee's binding: the `.` (or the `?` of `?.`) in
    // front of the member name, the token the member-access expression is anchored on. The node
    // keeps the member name's offset. A comment in the gap requires lexing the receiver-to-name
    // span so a dot in the comment cannot be mistaken for the separator.
    static func MemberAccessDotOffset(nodes: ColumnarNodeTable, source: string, memberAccess: int): int {
        memberStart := nodes.ValueStart(memberAccess)
        position := memberStart - 1
        while position >= 0 && Char.IsWhiteSpace(source[position]) {
            position = position - 1
        }
        if position >= 0 && source[position] == '.' {
            if position > 0 && source[position - 1] == '?' {
                return position - 1
            }
            return position
        }
        if nodes.ChildCount(memberAccess) != 1 {
            return -1
        }
        receiver := nodes.Child(memberAccess, 0)
        receiverEnd := nodes.SpanStart(receiver) + nodes.SpanLength(receiver)
        if receiverEnd < 0 || receiverEnd >= memberStart {
            return -1
        }
        between := source.Substring(receiverEnd, memberStart - receiverEnd)
        lexer := new Lexer(between)
        for token in lexer.Tokenize() {
            if token.Type == TokenType.Dot || token.Type == TokenType.QuestionDot {
                offset := 0
                if CodeIntelligenceTextUtilities.TryGetEditorOffset(between, token.Line - 1, token.Column - 1, out offset) {
                    return receiverEnd + offset
                }
            }
        }
        return -1
    }

    // Where the analyzer records a generic callee's binding: the callee EXPRESSION inside the
    // `name<...>` wrapper, the position the host's own generic sibling arm reads.
    static func GenericCalleeOffset(nodes: ColumnarNodeTable, callee: int): int {
        calleeExpression := ColumnarGenericCalleeFacts.CalleeExpressionNode(nodes, callee)
        if calleeExpression < 0 {
            return -1
        }

        return nodes.SpanStart(calleeExpression)
    }

    static func TryInferBareSiblingTypeArguments(typeParameters: Type[], parameterTypes: Type[], argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, typeArguments: Type[]): bool {
        if typeParameters == null || parameterTypes == null || argumentTypes == null || argumentFacts == null || typeArguments == null || parameterTypes.Length != argumentTypes.Length || argumentFacts.ArgumentNodes.Length != argumentTypes.Length || typeArguments.Length != typeParameters.Length {
            return false
        }

        argumentIndex := 0
        while argumentIndex < argumentTypes.Length {
            if !argumentFacts.IsContextualGenericUnionConstruction[argumentIndex] && !argumentFacts.IsNullLiteral[argumentIndex] {
                if !ColumnarGenericCallBindingPlanner.TryUnifyGenericCallArgumentLiftingToNullable(typeParameters, typeArguments, parameterTypes[argumentIndex], argumentTypes[argumentIndex]) {
                    return false
                }
            }
            argumentIndex += 1
        }

        for typeArgument in typeArguments {
            if typeArgument == null {
                return false
            }
        }
        return true
    }

    // `d(args)` — CALLING A DELEGATE-TYPED VALUE WITHOUT WRITING `.Invoke`.
    //
    // The two spellings are the same call, so this owner answers the bare one by resolving the same
    // member the dotted one resolves: `Invoke` on the delegate's own type, through the ordinary
    // runtime resolver, with the CALLEE NODE ITSELF as the receiver. Nothing about the delegate is
    // special-cased — the arguments are appended by the shared argument walk against `Invoke`'s
    // parameter types, and the dispatch is the `callvirt` any instance method of a reference type
    // gets.
    //
    // The value may be a local, a parameter, a lifted capture or a FIELD of the current instance:
    // whichever it is, `AppendExplicitReceiver` plans the identifier exactly as it would in any other
    // receiver position, so a delegate field no longer has to be copied to a local first.
    static func TryAppendDelegateInvoke(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, checkpoint: ColumnarCodePlanCheckpoint, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)

        delegateType := typeof(object)
        let hasBoundDelegateType: bool = ColumnarBoundIdentifierPlanner.TryGetBoundType(nodes, source, callee, bindings, out delegateType)
        if !hasBoundDelegateType || !IsDelegateValueType(delegateType) {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }

        calleeCandidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, callee)
        if calleeCandidate < 0 {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }

        selection := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithFacts(delegateType, "Invoke", argumentTypes, argumentFacts, false)

        ordinaryResultType := typeof(int)
        appendSucceeded := selection.IsSelected && AppendOrdinaryRuntimeSelection(nodes, source, callNode, calleeCandidate, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, selection, out ordinaryResultType)

        if !appendSucceeded {
            legacyWholeSubtreePlanning = true
            plan.Rollback(checkpoint)
            return false
        }
        resultType = ordinaryResultType

        ownership = ColumnarDirectCallOwnership.Planned
        return true
    }

    // IS THIS VALUE A DELEGATE? The question is asked of the CLR's own hierarchy rather than of a
    // list of delegate names, so a `Func`, an `Action`, an `EventHandler` and a delegate declared by
    // a referenced assembly all answer alike.
    //
    // A delegate instantiated over a type parameter of the type being emitted — `Action<T>` inside
    // `Holder<T>` — is a `TypeBuilderInstantiation`, and reflection queries THROW on one; its open
    // definition is a baked runtime type and answers for it, because closing a generic type cannot
    // change what it derives from.
    static func IsDelegateValueType(valueType: Type): bool {
        candidate := valueType
        if valueType.IsGenericType && !valueType.IsGenericTypeDefinition && RuntimeTypeShapeFacts.ContainsBuilderBoundType(valueType) {
            candidate = valueType.GetGenericTypeDefinition()
        }

        if candidate is TypeBuilder || candidate.IsGenericParameter || candidate == typeof(Delegate) || candidate == typeof(MulticastDelegate) {
            return false
        }

        try {
            if typeof(Delegate).IsAssignableFrom(candidate) {
                return true
            }
            // External overload signatures come from the compilation MetadataLoadContext. Its
            // MulticastDelegate is a distinct reflection Type from the runtime's, so CLR assignability
            // returns false even though the delegate's declared base slot is the exact framework type.
            // Compare that slot through the reference identity already used for metadata/runtime
            // member binding.
            baseType := candidate.BaseType
            return baseType != null && ExternalAssemblyScan.HasExactTypeIdentity(baseType, typeof(MulticastDelegate).AssemblyQualifiedName ?? "")
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }
    }

    // Does this bare callee name a delegate-typed value? Asked before the method tiers are consulted
    // is wrong and asked after them is right, so this is only ever a LAST classification: a method of
    // the name wins wherever one exists.
    static func IsDelegateValueCallee(nodes: ColumnarNodeTable, source: string, callee: int, bindings: ColumnarFragmentBindings): bool {
        calleeType := typeof(object)
        return ColumnarBoundIdentifierPlanner.TryGetBoundType(nodes, source, callee, bindings, out calleeType) && IsDelegateValueType(calleeType)
    }

    // A same-named instance method anywhere on the current type's hierarchy keeps a bare call
    // terminal for its own owner regardless of arity, exactly as the mechanical host's delegate
    // arm consults the method chain before invoking a value.
    static func HasCurrentInstanceMethodAnyArity(bindings: ColumnarFragmentBindings, memberName: string): bool {
        currentDefinition := bindings.ImplicitInstanceDefinition()
        return currentDefinition != null && ColumnarSourceDirectCallResolver.HasInstanceDeclaration(currentDefinition, memberName)
    }

    static func HasEnclosingStaticMethodAtArity(bindings: ColumnarFragmentBindings, memberName: string, argumentCount: int): bool {
        enclosing := bindings.EnclosingTypeDefinition
        return enclosing != null && ColumnarSourceDirectCallResolver.HasStaticDeclarationAtArity(enclosing, memberName, argumentCount)
    }

    // Every plannable sibling parameter must be an ordinary (non-by-ref) value with no ref/out/
    // params/this modifier. A by-ref parameter type or any non-None modifier kind returns true so
    // the caller yields to the legacy sibling arm.
    static func HasNonOrdinarySiblingParameter(parameterTypes: Type[], modifierKinds: int[]): bool {
        index := 0
        while index < parameterTypes.Length {
            if parameterTypes[index] == null || parameterTypes[index].IsByRef {
                return true
            }

            index += 1
        }

        index = 0
        while index < modifierKinds.Length {
            if modifierKinds[index] != 0 {
                return true
            }

            index += 1
        }

        return false
    }

    static func AppendSiblingSelection(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, inferredArgumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, facts: ColumnarSiblingCallFacts, out resultType: Type, receiverNode: int, receiverType: Type?, selectedMethod: MethodInfo?, selectedParameterTypes: Type[]?, selectedReturnType: Type?): bool {
        resultType = typeof(int)
        method := selectedMethod ?? facts.Method
        parameterTypes := selectedParameterTypes ?? facts.ParameterTypes
        returnType := selectedReturnType ?? facts.ReturnType
        if method == null || parameterTypes == null || returnType == null {
            return false
        }

        // Async local-function wrappers are instance methods on the parent state-machine struct.
        // Their source call has no receiver syntax, so the active MoveNext supplies its own `this`.
        if receiverNode < 0 && !method.IsStatic && !plan.IteratorTypeDiscovery {
            iteratorEmitter := bindings.IteratorMoveNextEmitter
            if iteratorEmitter == null {
                return false
            }
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), iteratorEmitter.ThisArg)
        }

        if receiverNode >= 0 {
            if receiverType == null || parameterTypes.Length == 0 {
                return false
            }
            // A value-type receiver, and a type-parameter one (which may be a value type once
            // instantiated), is passed exactly like a written argument, so it is boxed or converted
            // to the `this` parameter's type. Only a known reference receiver loads as it stands.
            if receiverType.IsValueType || receiverType.IsGenericParameter {
                if !AppendReceiverSiblingArgument(nodes, source, receiverNode, receiverType, parameterTypes[0], bindings, handles, plan, callFragment, depth + 1) {
                    return false
                }
            } else {
                sourceReceiverDefinition := ColumnarNamedArgumentBinder.FindReceiverDefinition(receiverType, bindings.SourceTypeDefinitions)
                if sourceReceiverDefinition != null {
                    if !AppendReceiverSiblingArgument(nodes, source, receiverNode, receiverType, parameterTypes[0], bindings, handles, plan, callFragment, depth + 1) {
                        return false
                    }
                } else if !AppendExtensionReceiver(nodes, source, receiverNode, parameterTypes[0], bindings, handles, plan, callFragment, depth + 1) {
                    return false
                }
            }

            trailingParameterTypes := new Type[](parameterTypes.Length - 1)
            trailingParameterNames := new string[](parameterTypes.Length - 1)
            trailingDefaultKinds := new int[](parameterTypes.Length - 1)
            trailingDefaultTexts := new string[](parameterTypes.Length - 1)
            trailingModifierKinds := new int[](parameterTypes.Length - 1)
            if facts.ParameterNames.Length != parameterTypes.Length || facts.ParameterDefaultKinds.Length != parameterTypes.Length || facts.ParameterDefaultTexts.Length != parameterTypes.Length || facts.ParameterModifierKinds.Length != parameterTypes.Length {
                return false
            }
            index := 0
            while index < trailingParameterTypes.Length {
                trailingParameterTypes[index] = parameterTypes[index + 1]
                trailingParameterNames[index] = facts.ParameterNames[index + 1]
                trailingDefaultKinds[index] = facts.ParameterDefaultKinds[index + 1]
                trailingDefaultTexts[index] = facts.ParameterDefaultTexts[index + 1]
                trailingModifierKinds[index] = facts.ParameterModifierKinds[index + 1]
                index += 1
            }
            if !TryAppendBoundArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, inferredArgumentTypes, argumentFacts, trailingParameterTypes, trailingParameterNames, trailingDefaultKinds, trailingDefaultTexts, trailingModifierKinds) {
                return false
            }
        } else {
            if facts.ParameterNames.Length == parameterTypes.Length && facts.ParameterDefaultKinds.Length == parameterTypes.Length && facts.ParameterDefaultTexts.Length == parameterTypes.Length && facts.ParameterModifierKinds.Length == parameterTypes.Length {
                if !TryAppendBoundArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, inferredArgumentTypes, argumentFacts, parameterTypes, facts.ParameterNames, facts.ParameterDefaultKinds, facts.ParameterDefaultTexts, facts.ParameterModifierKinds) {
                    return false
                }
            } else if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), inferredArgumentTypes, parameterTypes, argumentFacts, facts.ParameterModifierKinds, null, false, true) {
                return false
            }
        }

        declaringType := method.DeclaringType
        if declaringType == null {
            return false
        }

        methodIndex := plan.AddMethodWithSignature(method, declaringType, parameterTypes, returnType, method.IsStatic, false)

        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        resultType = returnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func AppendReceiverSiblingArgument(nodes: ColumnarNodeTable, source: string, receiverNode: int, receiverType: Type, parameterType: Type, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int): bool {
        inferredTypes := new Type[](1)
        inferredTypes[0] = receiverType
        parameterTypes := new Type[](1)
        parameterTypes[0] = parameterType
        receiverFacts := ColumnarDirectCallArgumentFacts.Empty(1)
        receiverFacts.SourceTypeDefinitions = bindings.SourceTypeDefinitions
        receiverFacts.ArgumentNodes[0] = receiverNode
        return AppendArgumentSlot(nodes, source, bindings, handles, plan, callFragment, depth, ArgumentsAdmitPrimitiveBinary(), inferredTypes, parameterTypes, receiverFacts, 0, 0)
    }

    static func TryAppendMemberCall(nodes: ColumnarNodeTable, source: string, callNode: int, callee: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, checkpoint: ColumnarCodePlanCheckpoint, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        if nodes.ChildCount(callee) != 1 {
            plan.Rollback(checkpoint)
            return false
        }

        memberName := nodes.Text(source, callee)
        receiverNode := nodes.Child(callee, 0)
        ownerName := ""
        rootName := ""
        sourceOwner: ColumnarStructDef? = null
        qualifiedOwner := ColumnarPlannerSupport.TryGetQualifiedName(nodes, source, receiverNode, 0, true, out ownerName, out rootName)

        // A CONSTRUCTED GENERIC TYPE RECEIVER — `Comparer<int>.Create(...)`. `TryGetQualifiedName`
        // cannot spell it (its walk admits a bare identifier and a dotted member access, and a kind-70
        // node is neither), so it is resolved to a CLOSED runtime type first and then goes straight to
        // the ordinary static overload resolver every other external static call reaches. There is no
        // table tier for it: a constructed generic owner has no hand-written binding plan and needs
        // none, because `ResolveWithFacts` reads the closed type's own metadata.
        if ColumnarGenericTypeReceiverFacts.IsReceiver(nodes, receiverNode) {
            constructedReceiverType := typeof(object)
            constructedClaimedBySource := false
            if !ColumnarGenericTypeReceiverFacts.TryResolveReceiverType(nodes, source, receiverNode, bindings, out constructedReceiverType, out constructedClaimedBySource) {
                if constructedClaimedBySource {
                    // A SOURCE-declared generic head — `Box<int>.Create(42)`,
                    // `Result<int, string>.Ok(42)`. The static member is declared once on the OPEN
                    // definition, so it is selected by the ordinary source static resolver against
                    // the CONSTRUCTED type: that resolver already substitutes the receiver's type
                    // arguments into the parameter and return types and rebinds the handle through
                    // `TypeBuilder.GetMethod`, which is what a member of a constructed generic
                    // `TypeBuilder` type requires. Nothing here is per-type: the definition is found
                    // by builder identity, the overload by ordinary resolution.
                    ownership = ColumnarDirectCallOwnership.OwnedRejected
                    constructedSourceType := typeof(object)
                    if ColumnarGenericTypeReceiverFacts.TryResolveSourceReceiverType(nodes, source, receiverNode, bindings, out constructedSourceType) {
                        constructedSourceOwner := ColumnarGenericTypeReceiverFacts.FindSourceDefinition(constructedSourceType, bindings.SourceTypeDefinitions)
                        if constructedSourceOwner != null {
                            constructedSourceSelection := ColumnarSourceDirectCallResolver.ResolveClassifiedStaticInCompilation(constructedSourceOwner, constructedSourceType, memberName, argumentTypes, argumentFacts, bindings.EnclosingTypeDefinition)
                            if constructedSourceSelection.IsSelected && AppendSourceSelection(nodes, source, callNode, -1, false, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, constructedSourceSelection, out resultType) {
                                ownership = ColumnarDirectCallOwnership.Planned
                                return true
                            }

                            inferredOwnership := ColumnarDirectCallOwnership.NotOwned
                            inferredLegacy := false
                            if TryAppendInferredGenericSourceStaticCall(nodes, source, callNode, ownerName, memberName, constructedSourceOwner, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out inferredOwnership, out inferredLegacy, out resultType) {
                                ownership = inferredOwnership
                                legacyWholeSubtreePlanning = inferredLegacy
                                return true
                            }
                            if inferredOwnership == ColumnarDirectCallOwnership.OwnedRejected {
                                ownership = inferredOwnership
                                plan.Rollback(checkpoint)
                                return false
                            }

                            // An EXCLUDED static shape on the constructed owner — a generic method,
                            // a params/by-ref/varargs declaration — has no fixed handle this planner
                            // can bind, exactly as on a non-constructed source owner. The inference
                            // tier above has already handled generic declarations; other excluded
                            // shapes remain with their dedicated owner.
                            if HasExcludedStaticOwnerAtArity(constructedSourceOwner, memberName, argumentTypes.Length) {
                                ownership = ColumnarDirectCallOwnership.NotOwned
                                legacyWholeSubtreePlanning = true
                            }
                        }
                    }
                }

                plan.Rollback(checkpoint)
                return false
            }

            constructedSelection := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithFacts(constructedReceiverType, memberName, argumentTypes, argumentFacts, true)
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            if !constructedSelection.IsSelected || !AppendOrdinaryRuntimeSelection(nodes, source, callNode, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, constructedSelection, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.Planned
            return true
        }

        staticSyntax := qualifiedOwner && !bindings.IsValueBinding(rootName) && !bindings.IsCallable(rootName) && !bindings.Enums.ContainsKey(ownerName) && !bindings.Enums.ContainsKey(rootName)
        scope := ColumnarBindingScopeFacts.Of(nodes)
        contextualEmitter := bindings.IteratorMoveNextEmitter
        nestedAliasValueReceiver := scope != null && ownerName != rootName && scope.IsTypeAliasRoot(rootName) && contextualEmitter != null && contextualEmitter.IsAsync
        if nestedAliasValueReceiver {
            // `Alias.Shared.Rent()` has a static value member as its receiver, so it is an ordinary
            // instance call after `Alias.Shared` is planned. A normal method body may yield the full
            // chain to its composed-expression emitter, but an async state-machine body has no
            // legacy body emitter to resume through; keep the receiver value in this owner instead.
            staticSyntax = false
        }

        if staticSyntax {

            // Sequential interface-method bindings shadow every same-spelled static root,
            // including source owners. Classify the shadow before either source or runtime
            // lookup so no later tier can reinterpret the root as a type name.
            if nodes.HasAdditionalRootBinding(rootName) || ContainsName(nodes.VisibleTypeParameterNames, rootName) {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }

            if scope != null && scope.IsFileImportAliasRoot(rootName) {

                // File-import alias calls include call-style newtype construction and other
                // alias-member forms outside fixed direct-method ownership. Preserve the entire
                // subtree for their owning lowering; never reinterpret the alias as a type. A
                // NAMESPACE alias is deliberately not here: it qualifies a type name rather than
                // binding one, and the owner resolution below expands it.
                ownership = ColumnarDirectCallOwnership.NotOwned
                legacyWholeSubtreePlanning = true
                plan.Rollback(checkpoint)
                return false
            }

            if scope != null && ownerName != rootName && scope.IsTypeAliasRoot(rootName) {

                // Direct alias owners remain eligible for exact source/runtime resolution. A
                // nested chain such as ByteArrayPool.Shared.Rent has a value-or-nested-type
                // receiver, so fixed direct-call ownership must preserve the complete subtree
                // for the composed-expression owner instead of treating the chain as a type.
                ownership = ColumnarDirectCallOwnership.NotOwned
                legacyWholeSubtreePlanning = true
                plan.Rollback(checkpoint)
                return false
            }

            exactSourceOwnerName := ownerName
            sourceOwnerBlocked := false
            sourceOwnerResolved := scope == null
            if scope != null {
                sourceOwnerResolved = scope.TryResolveSourceStaticOwner(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out exactSourceOwnerName, out sourceOwnerBlocked)
            }

            if sourceOwnerResolved {
                sourceOwner = FindExactSourceOwner(exactSourceOwnerName, bindings.SourceTypeDefinitions)
            }

            if sourceOwnerResolved && sourceOwner == null {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }

            if sourceOwner != null {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                sourceSelection := ColumnarSourceDirectCallResolver.ResolveClassifiedStaticInCompilation(sourceOwner, sourceOwner.Builder, memberName, argumentTypes, argumentFacts, bindings.EnclosingTypeDefinition)

                if !sourceSelection.IsSelected {
                    inferredOwnership := ColumnarDirectCallOwnership.NotOwned
                    inferredLegacy := false
                    if TryAppendInferredGenericSourceStaticCall(nodes, source, callNode, ownerName, memberName, sourceOwner, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out inferredOwnership, out inferredLegacy, out resultType) {
                        ownership = inferredOwnership
                        legacyWholeSubtreePlanning = inferredLegacy
                        return true
                    }
                    if inferredOwnership == ColumnarDirectCallOwnership.OwnedRejected {
                        ownership = inferredOwnership
                        plan.Rollback(checkpoint)
                        return false
                    }
                    if HasExcludedStaticOwnerAtArity(sourceOwner, memberName, argumentTypes.Length) {
                        ownership = ColumnarDirectCallOwnership.NotOwned
                        legacyWholeSubtreePlanning = true
                    }

                    plan.Rollback(checkpoint)
                    return false
                }

                if !AppendSourceSelection(nodes, source, callNode, -1, false, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, sourceSelection, out resultType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }

            if sourceOwnerBlocked {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }

            externalPlan := ColumnarExternalBindingPlans.GetStaticCallPlan(ownerName, memberName, TypeNames(argumentTypes))

            if externalPlan.IsSupported && !ContainsByRefArgument(argumentFacts) {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                lookupType := typeof(object)
                if scope == null || !scope.TryResolveExternalStaticOwner(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, externalPlan.DeclaringTypeName, out lookupType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                runtimeSelection := ColumnarRuntimeDirectCallSelection.Empty()
                if !ColumnarRuntimeDirectCallResolver.TrySelect(externalPlan, lookupType, true, out runtimeSelection) || !AppendRuntimeSelection(nodes, source, callNode, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, runtimeSelection, out resultType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }

            lookupType := typeof(object)
            if scope == null || !scope.TryResolveExternalStaticOwnerType(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out lookupType) {
                // A DOTTED RECEIVER THE SCOPE CANNOT NAME AS A TYPE IS A VALUE, NOT A DEAD END.
                // `Encoding.UTF8`, `Console.Out`, `CultureInfo.InvariantCulture` — a type name followed
                // by a static PROPERTY read — is an ordinary instance receiver, and the value-receiver
                // owner below already plans exactly that shape. Handing the whole subtree to the legacy
                // emitter arm instead meant such a call could be a STATEMENT but never an ARGUMENT: a
                // nested value is typed by PLANNING it, and there is no legacy arm inside a plan, so
                // `Convert.ToHexString(Encoding.UTF8.GetBytes(root))` declined while the identical call
                // bound to a local emitted.
                //
                // THE LEGACY HAND-OFF IS STILL THE ANSWER WHEN THE VALUE ROUTE DECLINES, and it is
                // restored verbatim rather than replaced by whatever the value route reported: a chain
                // this owner has never claimed must not start hard-declining shapes the legacy arm
                // still emits.
                plan.Rollback(checkpoint)
                chainOwnership := ColumnarDirectCallOwnership.NotOwned
                chainLegacy := false
                if TryAppendValueReceiverMemberCall(nodes, source, callNode, receiverNode, memberName, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, checkpoint, out chainOwnership, out chainLegacy, out resultType) {
                    ownership = chainOwnership
                    legacyWholeSubtreePlanning = chainLegacy
                    return true
                }

                plan.Rollback(checkpoint)
                ownership = ColumnarDirectCallOwnership.NotOwned
                legacyWholeSubtreePlanning = true
                return false
            }

            runtimeCandidates := new MethodInfo[](0)
            ordinary := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithCandidateMethods(lookupType, memberName, argumentTypes, argumentFacts, true, out runtimeCandidates)

            // Resolve every reflected declaration as an individual candidate before reducing the
            // complete applicable set. An ambiguous generic family can still contain members that
            // a non-generic overload beats, and vice versa.
            normalStatic := ordinary
            allStaticCandidates := runtimeCandidates.Length
            runtimeCandidates = AnalyzerSelectedRuntimeCandidates(nodes, source, callNode, bindings, argumentTypes, runtimeCandidates)
            if runtimeCandidates.Length != allStaticCandidates && !IsAmongCandidates(ordinary.Method, runtimeCandidates) {
                normalStatic = ColumnarOrdinaryRuntimeDirectCallResolver.Empty(ColumnarOrdinaryRuntimeDirectCallStatus.Excluded, lookupType, true)
            }
            if runtimeCandidates.Length > 0 {
                combinedStatic := ColumnarRuntimeGenericMethodResolver.ResolveCombinedWithMethodCandidates(lookupType, memberName, argumentTypes, argumentFacts, true, runtimeCandidates)
                if combinedStatic.IsSelected || combinedStatic.IsAmbiguous {
                    normalStatic = combinedStatic
                }
            }

            if normalStatic.IsAmbiguous {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }

            if normalStatic.IsSelected && !normalStatic.IsExpanded {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                if !AppendOrdinaryRuntimeSelection(nodes, source, callNode, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, normalStatic, out resultType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }

            // A TRAILING-OPTIONAL STATIC METHOD, on the same footing as the instance one below: the
            // call omitted an argument whose default the CALLER writes. It is tried even when a
            // same-named method was owned-rejected, because "a method of this name exists but no
            // overload binds at this arity" is EXACTLY the state an omitted defaulted argument
            // produces.
            optionalStatic := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveOptionalFill(lookupType, memberName, argumentTypes, argumentFacts, true)

            // THE SAME FILL FOR A GENERIC DEFINITION WHOSE TYPE ARGUMENTS THE WRITTEN ARGUMENTS
            // INFER: `JsonSerializer.Serialize(value)` omits `options = null`, which cannot bind a type
            // parameter and is filled after inference closes the method.
            chosenOptionalStatic := optionalStatic
            if runtimeCandidates.Length > 0 {
                combinedOptionalStatic := ColumnarRuntimeGenericMethodResolver.ResolveCombinedOptionalFillWithMethodCandidates(lookupType, memberName, argumentTypes, argumentFacts, true, runtimeCandidates)
                if combinedOptionalStatic.IsSelected || combinedOptionalStatic.IsAmbiguous {
                    chosenOptionalStatic = combinedOptionalStatic
                }
            }

            if chosenOptionalStatic.IsAmbiguous {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }

            if chosenOptionalStatic.IsSelected {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                if !AppendOptionalFillRuntimeSelection(nodes, source, callNode, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, chosenOptionalStatic, out resultType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }

            // THE LAST TIER: THE CALL SITE PACKS A `params` TAIL. Asked after the fixed-arity,
            // generic and trailing-optional resolvers, because each of those binds a candidate
            // applicable in its NORMAL form and C# prefers all of them to an expanded one.
            // A generic definition's tail is packed once inference has closed it, and it competes with
            // the non-generic candidate by better-function-member rules: `Task.WhenAll(first, second)`
            // over two `Task<int>` takes `WhenAll<int>(params Task<int>[])`, not
            // `WhenAll(params Task[])`.
            expandedStatic := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveExpandedWithFacts(lookupType, memberName, argumentTypes, argumentFacts, true)
            if runtimeCandidates.Length > 0 {
                combinedExpandedStatic := ColumnarRuntimeGenericMethodResolver.ResolveCombinedExpandedWithMethodCandidates(lookupType, memberName, argumentTypes, argumentFacts, true, runtimeCandidates)
                if combinedExpandedStatic.IsSelected || combinedExpandedStatic.IsAmbiguous {
                    expandedStatic = combinedExpandedStatic
                }
            }

            if expandedStatic.IsAmbiguous {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                plan.Rollback(checkpoint)
                return false
            }

            if expandedStatic.IsSelected {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                if !AppendOrdinaryRuntimeSelection(nodes, source, callNode, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, expandedStatic, out resultType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }

            if ordinary.IsOwnedRejected {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
            } else {
                legacyWholeSubtreePlanning = true
            }

            plan.Rollback(checkpoint)
            return false
        }

        return TryAppendValueReceiverMemberCall(nodes, source, callNode, receiverNode, memberName, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, checkpoint, out ownership, out legacyWholeSubtreePlanning, out resultType)
    }

    // THE RECEIVER-IS-A-VALUE HALF of a member call, reached both by an ordinary `value.Member(...)`
    // and by a dotted chain whose head the scope could not name as a type (see the static arm above).
    // THE NORMAL-FORM INSTANCE SELECTION OF ONE CALL SITE, ASKED ONCE PER RECEIVER TYPE. A call is
    // planned again each time an enclosing link of its chain types or appends it, and the overload
    // resolution below is the bulk of that work. Its inputs are the receiver type, the member name and
    // the argument types and facts — the last three a function of the call node under one binding set
    // and depth budget — so the selection recorded for the same node, depth, receiver and argument
    // types is the selection the resolvers would return again.
    static func ResolveNormalRuntimeInstance(nodes: ColumnarNodeTable, source: string, callNode: int, receiverType: Type, memberName: string, bindings: ColumnarFragmentBindings, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out runtimeCandidates: MethodInfo[], out ordinaryInstance: ColumnarOrdinaryRuntimeDirectCallSelection): ColumnarOrdinaryRuntimeDirectCallSelection {
        bindings.ScopePlanningMemos(nodes, source)
        key := callNode.ToString() + ":" + depth.ToString()
        memo := bindings.RuntimeInstanceSelectionMemo
        let cached: ColumnarRuntimeInstanceSelectionMemoEntry? = null
        if memo.TryGetValue(key, out cached) && cached != null && cached.Matches(receiverType, memberName, argumentTypes) {
            runtimeCandidates = cached.RuntimeCandidates
            ordinaryInstance = cached.OrdinarySelection
            return cached.Selection
        }

        ordinaryInstance = ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithCandidateMethods(receiverType, memberName, argumentTypes, argumentFacts, false, out runtimeCandidates)

        // A GENERIC instance method definition, closed by inference from the arguments, before the
        // fallbacks below: it is an ordinary member of the receiver's own type and must win against an
        // extension of the same name exactly as a non-generic instance member does. Generic and
        // non-generic methods are ranked together after each applicable declaration has been closed.
        normalInstance := ordinaryInstance
        allInstanceCandidates := runtimeCandidates.Length
        runtimeCandidates = AnalyzerSelectedRuntimeCandidates(nodes, source, callNode, bindings, argumentTypes, runtimeCandidates)
        if runtimeCandidates.Length != allInstanceCandidates && !IsAmongCandidates(ordinaryInstance.Method, runtimeCandidates) {
            normalInstance = ColumnarOrdinaryRuntimeDirectCallResolver.Empty(ColumnarOrdinaryRuntimeDirectCallStatus.Excluded, receiverType, false)
        }
        if runtimeCandidates.Length > 0 {
            combinedInstance := ColumnarRuntimeGenericMethodResolver.ResolveCombinedWithMethodCandidates(receiverType, memberName, argumentTypes, argumentFacts, false, runtimeCandidates)
            if combinedInstance.IsSelected || combinedInstance.IsAmbiguous {
                normalInstance = combinedInstance
            }
        }

        memo[key] = new ColumnarRuntimeInstanceSelectionMemoEntry(receiverType, memberName, argumentTypes, runtimeCandidates, ordinaryInstance, normalInstance)
        return normalInstance
    }

    static func TryAppendValueReceiverMemberCall(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, memberName: string, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, checkpoint: ColumnarCodePlanCheckpoint, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool, out resultType: Type): bool {
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = false
        resultType = typeof(int)
        scope := ColumnarBindingScopeFacts.Of(nodes)
        receiverType := typeof(int)
        receiverOwnership := ColumnarDirectCallOwnership.NotOwned
        // Method-body plans own the entire receiver expression. Standalone expression plans keep
        // their narrower claim so the host still owns their computed receivers.
        methodBody := plan.IsMethodBodySchema()
        if !TryGetPlannableValueType(nodes, source, receiverNode, bindings, handles, depth + 1, methodBody, methodBody, out receiverType, out receiverOwnership) || IsVoidType(receiverType) {
            if receiverOwnership == ColumnarDirectCallOwnership.OwnedRejected {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
            } else {
                legacyWholeSubtreePlanning = true
            }

            plan.Rollback(checkpoint)
            return false
        }

        if receiverType.IsGenericParameter {
            if TryAppendGenericParameterConstrainedCall(nodes, source, callNode, receiverNode, memberName, receiverType, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) || TryAppendGenericParameterObjectCall(nodes, source, callNode, receiverNode, memberName, receiverType, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, out resultType) {
                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }
        }

        sourceInstance := ColumnarSourceDirectCallResolver.ResolveExplicitInstanceInCompilation(receiverType, memberName, argumentTypes, bindings.SourceTypeDefinitions, argumentFacts, bindings.EnclosingTypeDefinition)

        if sourceInstance.IsSourceType {
            sourceDefinition := sourceInstance.SourceDefinition
            if sourceDefinition == null || !ColumnarSourceDirectCallResolver.HasInstanceDeclaration(sourceDefinition, memberName) {

                // The source receiver declares nothing of this name, so a same-named method may be
                // inherited from its EXTERNAL runtime base (`this.Ok`/`controller.Ok` ->
                // ControllerBase.Ok). Resolve it with the runtime member-call machinery and emit the
                // already-typed source receiver followed by the inherited dispatch, keeping the
                // explicit-receiver form consistent with the bare inherited-external call.
                if sourceDefinition != null {
                    externalBase := ResolveExternalRuntimeBase(sourceDefinition)
                    if externalBase != null {
                        inherited := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveInheritedWithFacts(externalBase, memberName, argumentTypes, argumentFacts, false)

                        if inherited.IsSelected {
                            ownership = ColumnarDirectCallOwnership.OwnedRejected
                            if !AppendInheritedExplicitSelection(nodes, source, callNode, receiverNode, receiverType, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, inherited, out resultType) {
                                plan.Rollback(checkpoint)
                                return false
                            }

                            ownership = ColumnarDirectCallOwnership.Planned
                            return true
                        }
                    }
                }

                if scope != null {
                    extension := ColumnarExtensionMethodSelection.None()
                    if scope.TryResolveExtensionMethod(receiverType, memberName, argumentTypes, argumentFacts, out extension) && extension.IsSelected {
                        ownership = ColumnarDirectCallOwnership.OwnedRejected
                        if !AppendExtensionSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, extension, out resultType) {
                            plan.Rollback(checkpoint)
                            return false
                        }

                        ownership = ColumnarDirectCallOwnership.Planned
                        return true
                    }
                }

                if TryAppendReceiverStyleSiblingCall(nodes, source, callNode, receiverNode, memberName, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, receiverType, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                    return true
                }

                siblingOwnership := ownership
                YieldAfterReceiverStyleSibling(nodes, callNode, siblingOwnership, out ownership, out legacyWholeSubtreePlanning)
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.OwnedRejected
            if !sourceInstance.IsSelected {
                // Source interface declarations merge with `object` by signature. If the source
                // overloads of this name do not accept the call, the unmatched public object member
                // remains an instance candidate and must run before extension methods.
                if sourceDefinition.IsInterface {
                    objectSelection := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithFacts(typeof(object), memberName, argumentTypes, argumentFacts, false)
                    if objectSelection.IsSelected && AppendSourceInterfaceObjectMethod(nodes, source, callNode, receiverNode, receiverType, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, objectSelection, out resultType) {
                        ownership = ColumnarDirectCallOwnership.Planned
                        return true
                    }
                }

                fallbackScope := ColumnarBindingScopeFacts.Of(nodes)
                if fallbackScope != null {
                    extension := ColumnarExtensionMethodSelection.None()
                    if fallbackScope.TryResolveExtensionMethod(receiverType, memberName, argumentTypes, argumentFacts, out extension) && extension.IsSelected {
                        if !AppendExtensionSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, extension, out resultType) {
                            plan.Rollback(checkpoint)
                            return false
                        }

                        ownership = ColumnarDirectCallOwnership.Planned
                        return true
                    }
                }

                if TryAppendReceiverStyleSiblingCall(nodes, source, callNode, receiverNode, memberName, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, receiverType, out ownership, out legacyWholeSubtreePlanning, out resultType) {
                    return true
                }

                // Preserve terminal ownership for ordinary mismatches. The emitter needs the whole
                // call only when a contextual lambda can reject the instance signature and bind to
                // an extension, or when the source declaration belongs to an excluded call shape.
                if (HasContextualLambdaArgument(nodes, callNode) || HasExcludedInstanceOwnerAtArity(sourceDefinition, receiverType, memberName, argumentTypes.Length)) {
                    ownership = ColumnarDirectCallOwnership.NotOwned
                    legacyWholeSubtreePlanning = true
                } else {
                    ownership = ColumnarDirectCallOwnership.OwnedRejected
                    legacyWholeSubtreePlanning = false
                }
                plan.Rollback(checkpoint)
                return false
            }

            if !AppendSourceSelection(nodes, source, callNode, receiverNode, false, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, sourceInstance, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.Planned
            return true
        }

        receiverName := receiverType.FullName ?? receiverType.Name
        instancePlan := ColumnarExternalBindingPlans.GetInstanceCallPlan(receiverName, memberName, TypeNames(argumentTypes))

        if instancePlan.IsSupported && !ContainsByRefArgument(argumentFacts) {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            runtimeInstance := ColumnarRuntimeDirectCallSelection.Empty()
            selectedInstance := ColumnarRuntimeDirectCallResolver.TrySelect(instancePlan, receiverType, false, out runtimeInstance)
            if !selectedInstance || !AppendRuntimeSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, runtimeInstance, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.Planned
            return true
        }

        runtimeCandidates := new MethodInfo[](0)
        ordinaryInstance := ColumnarOrdinaryRuntimeDirectCallResolver.Empty(ColumnarOrdinaryRuntimeDirectCallStatus.NotFound, receiverType, false)
        normalInstance := ResolveNormalRuntimeInstance(nodes, source, callNode, receiverType, memberName, bindings, depth, argumentTypes, argumentFacts, out runtimeCandidates, out ordinaryInstance)

        if normalInstance.IsAmbiguous {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            plan.Rollback(checkpoint)
            return false
        }

        if normalInstance.IsSelected && !normalInstance.IsExpanded {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            if !AppendOrdinaryRuntimeSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, normalInstance, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.Planned
            return true
        }

        // No applicable instance member has bound in normal form. A trailing-optional instance
        // method is tried next, followed by params expansion; both are still instance candidates and
        // therefore precede extension lookup under C# overload resolution.
        optionalInstance := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveOptionalFill(receiverType, memberName, argumentTypes, argumentFacts, false)
        chosenOptionalInstance := optionalInstance
        if runtimeCandidates.Length > 0 {
            combinedOptionalInstance := ColumnarRuntimeGenericMethodResolver.ResolveCombinedOptionalFillWithMethodCandidates(receiverType, memberName, argumentTypes, argumentFacts, false, runtimeCandidates)
            if combinedOptionalInstance.IsSelected || combinedOptionalInstance.IsAmbiguous {
                chosenOptionalInstance = combinedOptionalInstance
            }
        }

        if chosenOptionalInstance.IsAmbiguous {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            plan.Rollback(checkpoint)
            return false
        }

        if chosenOptionalInstance.IsSelected {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            if !AppendOptionalFillRuntimeSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, chosenOptionalInstance, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.Planned
            return true
        }

        // THE LAST INSTANCE TIER: the call site packs a `params` tail. It runs before extension
        // lookup, since an applicable expanded instance method still belongs to the receiver's
        // member group and wins over extensions.
        expandedInstance := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveExpandedWithFacts(receiverType, memberName, argumentTypes, argumentFacts, false)
        if runtimeCandidates.Length > 0 {
            combinedExpandedInstance := ColumnarRuntimeGenericMethodResolver.ResolveCombinedExpandedWithMethodCandidates(receiverType, memberName, argumentTypes, argumentFacts, false, runtimeCandidates)
            if combinedExpandedInstance.IsSelected || combinedExpandedInstance.IsAmbiguous {
                expandedInstance = combinedExpandedInstance
            }
        }

        if expandedInstance.IsAmbiguous {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            plan.Rollback(checkpoint)
            return false
        }

        if expandedInstance.IsSelected {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            if !AppendOrdinaryRuntimeSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, expandedInstance, out resultType) {
                plan.Rollback(checkpoint)
                return false
            }

            ownership = ColumnarDirectCallOwnership.Planned
            return true
        }

        // No applicable instance member remains. A group that exists but rejected its arguments
        // must not suppress this lookup: that is precisely when C# considers extension methods.
        // Contextual lambdas may not have a standalone argument type yet; if ordinary extension
        // resolution cannot close them here, mark the call for the emitter's contextual pass below.
        if scope != null {
            extension := ColumnarExtensionMethodSelection.None()
            if scope.TryResolveExtensionMethod(receiverType, memberName, argumentTypes, argumentFacts, out extension) && extension.IsSelected {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                if !AppendExtensionSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, extension, out resultType) {
                    plan.Rollback(checkpoint)
                    return false
                }

                ownership = ColumnarDirectCallOwnership.Planned
                return true
            }
        }

        // No instance member of this name bound at the supplied arity. The call is yielded to the
        // remaining receiver-style sibling and emitter-owned contextual tiers.

        if TryAppendReceiverStyleSiblingCall(nodes, source, callNode, receiverNode, memberName, -1, bindings, handles, plan, callFragment, depth, argumentTypes, argumentFacts, receiverType, out ownership, out legacyWholeSubtreePlanning, out resultType) {
            return true
        }

        if ordinaryInstance.IsOwnedRejected {
            if HasContextualLambdaArgument(nodes, callNode) {
                ownership = ColumnarDirectCallOwnership.NotOwned
                legacyWholeSubtreePlanning = true
            } else {
                ownership = ColumnarDirectCallOwnership.OwnedRejected
                legacyWholeSubtreePlanning = false
            }
        } else {
            siblingOwnership := ownership
            YieldAfterReceiverStyleSibling(nodes, callNode, siblingOwnership, out ownership, out legacyWholeSubtreePlanning)
        }

        plan.Rollback(checkpoint)
        return false
    }

    // WHAT A MEMBER CALL LEAVES BEHIND WHEN THE RECEIVER-STYLE SIBLING TIER DID NOT PLAN IT. That
    // tier reports `OwnedRejected` once it found receiver-style declarations of the name and chose
    // among them, and its rejection is terminal like every other N#-owned rejection: handing the call
    // to the whole-subtree queue as well would claim both outcomes at once, which
    // `ValidateOwnershipBoundary` refuses. Only a contextual lambda argument, whose type this owner
    // cannot read on its own, still goes to the emitter's contextual pass. When the tier found no
    // receiver-style declaration at all, the call was never owned and the queue takes it.
    static func YieldAfterReceiverStyleSibling(nodes: ColumnarNodeTable, callNode: int, siblingOwnership: ColumnarDirectCallOwnership, out ownership: ColumnarDirectCallOwnership, out legacyWholeSubtreePlanning: bool) {
        if siblingOwnership == ColumnarDirectCallOwnership.OwnedRejected && !HasContextualLambdaArgument(nodes, callNode) {
            ownership = ColumnarDirectCallOwnership.OwnedRejected
            legacyWholeSubtreePlanning = false
            return
        }
        ownership = ColumnarDirectCallOwnership.NotOwned
        legacyWholeSubtreePlanning = true
    }

    // A constrained type parameter exposes the instance members of each declared constraint.
    // Emit interface/base dispatch against the exact constrained storage location so struct
    // instantiations mutate the field in place and class instantiations retain virtual dispatch.
    static func TryAppendGenericParameterConstrainedCall(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, memberName: string, receiverType: Type, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        if receiverType == null || !receiverType.IsGenericParameter {
            return false
        }

        constraints := ColumnarGenericConstraintPlanner.ResolveCallConstraints(bindings.GenericInterfaceConstraints, receiverType)
        selected: ColumnarOrdinaryRuntimeDirectCallSelection? = null
        selectedConstraint: Type? = null
        for constraint in constraints {
            if constraint == null || constraint.IsGenericParameter {
                continue
            }
            candidate := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithFacts(constraint, memberName, argumentTypes, argumentFacts, false)
            if !candidate.IsSelected || candidate.Method == null {
                continue
            }
            if selected != null && !Object.ReferenceEquals(selected.Method, candidate.Method) {
                return false
            }
            selected = candidate
            selectedConstraint = constraint
        }

        if selected == null || selected.Method == null || selected.IsStatic || selected.DeclaringType == null {
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        actualReceiverType := typeof(object)
        if !ColumnarBoundIdentifierPlanner.TryAppendAddressOf(nodes, source, receiverNode, bindings, plan, out actualReceiverType) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualReceiverType, receiverType) {
            plan.Rollback(checkpoint)
            return false
        }

        method := selected.Method
        parameters := method.GetParameters()
        if parameters == null || !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, selected.ParameterTypes, argumentFacts, ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(parameters), receiverType, true, false) {
            plan.Rollback(checkpoint)
            return false
        }

        methodIndex := plan.AddMethodWithSignature(method, selected.DeclaringType, selected.ParameterTypes, selected.ReturnType, false, method.IsAbstract)
        receiverTypeIndex := plan.AddType(receiverType)
        if selectedConstraint != null {
            plan.RecordGenericParameterConstraint(receiverType, selectedConstraint)
        }
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Constrained(), receiverTypeIndex)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodIndex)
        resultType = selected.ReturnType
        return !ColumnarCodePlanExecutor.IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // A generic parameter inherits the public instance members of `object`. Keep its exact storage
    // address and use constrained. callvirt so value-type instantiations dispatch without boxing and
    // reference-type instantiations retain their ordinary virtual dispatch.
    static func TryAppendGenericParameterObjectCall(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, memberName: string, receiverType: Type, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out resultType: Type): bool {
        resultType = typeof(int)
        if receiverType == null || !receiverType.IsGenericParameter {
            return false
        }

        selection := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveWithFacts(typeof(object), memberName, argumentTypes, argumentFacts, false)
        method := selection.Method
        if !selection.IsSelected || method == null {
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        try {
            actualReceiverType := typeof(object)
            if !ColumnarBoundIdentifierPlanner.TryAppendAddressOf(nodes, source, receiverNode, bindings, plan, out actualReceiverType) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualReceiverType, receiverType) {
                plan.Rollback(checkpoint)
                return false
            }

            if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, selection.ParameterTypes, argumentFacts, ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(method.GetParameters()), receiverType, true, false) {
                plan.Rollback(checkpoint)
                return false
            }

            declaringType := selection.DeclaringType
            if declaringType == null {
                plan.Rollback(checkpoint)
                return false
            }
            methodIndex := plan.AddMethodWithSignature(method, declaringType, selection.ParameterTypes, selection.ReturnType, false, method.IsAbstract)
            receiverTypeIndex := plan.AddType(receiverType)
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Constrained(), receiverTypeIndex)
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), methodIndex)
            resultType = selection.ReturnType
            return true
        } catch ex: Exception {
            plan.Rollback(checkpoint)
            throw
        }
    }

    static func HasContextualLambdaArgument(nodes: ColumnarNodeTable, callNode: int): bool {
        argumentNode := 1
        while argumentNode < nodes.ChildCount(callNode) {
            if ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(nodes.Child(callNode, argumentNode))) {
                return true
            }
            argumentNode += 1
        }
        return false
    }

    // Emit an external extension call as an ordinary static `call` row: load the receiver as the
    // first argument, emit each explicit argument on its exact parameter type, fill every trailing
    // optional from its null metadata default, and dispatch the static method. The receiver's value
    // is verifiably assignable to the extension's declared receiver parameter, so no cast is emitted.
    static func AppendExtensionSelection(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, selection: ColumnarExtensionMethodSelection, out resultType: Type): bool {
        resultType = typeof(int)
        method := selection.Method
        if !selection.IsSelected || method == null {
            return false
        }

        parameterTypes := selection.ParameterTypes
        explicitCount := selection.ExplicitArgumentCount
        if !AppendExtensionReceiver(nodes, source, receiverNode, parameterTypes[0], bindings, handles, plan, callFragment, depth + 1) {
            return false
        }

        parameters := method.GetParameters()
        if parameters == null || parameters.Length != parameterTypes.Length {
            return false
        }
        modifierKinds := ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(parameters)

        paramsElementType := selection.ParamsElementType
        if paramsElementType != null {
            // THE SELECTED SIGNATURE IS UNCHANGED; only the arguments are shaped differently. The
            // fixed ones are emitted exactly as any call's are and the rest are stored into a fresh
            // array, which is then the last ordinary argument of the same static call.
            expandedParameterTypes := ColumnarParamsExpansion.ExpandedParameterTypesOrNull(parameters, parameterTypes, 1, explicitCount)
            fixedCount := ColumnarParamsExpansion.FixedArgumentCount(parameterTypes, 1)
            expandedModifierKinds := ColumnarParamsExpansion.ExpandedParameterModifierKindsOrNull(modifierKinds, 1, fixedCount, explicitCount)
            if expandedParameterTypes == null || expandedModifierKinds == null || !AppendExpandedArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, expandedParameterTypes, argumentFacts, fixedCount, paramsElementType, expandedModifierKinds) {
                return false
            }
        } else {
            leadingParameterTypes := ColumnarExtensionMethodResolver.ExplicitParameterTypes(parameterTypes, explicitCount)
            if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, leadingParameterTypes, argumentFacts, ParameterModifierKindSlice(modifierKinds, 1, explicitCount), parameterTypes[0], true, true) {
                return false
            }

            defaultIndex := 1 + explicitCount
            while defaultIndex < parameterTypes.Length {
                if !ColumnarExtensionMethodResolver.TryAppendOptionalDefault(plan, parameters[defaultIndex], parameterTypes[defaultIndex]) {
                    return false
                }

                defaultIndex += 1
            }
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, parameterTypes, selection.ReturnType, true, false)

        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        resultType = selection.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // Load the extension receiver as an ordinary value in the call fragment, mirroring how each call
    // argument is emitted. Only reference receivers reach this owner, so no receiver address is taken.
    static func AppendExtensionReceiver(nodes: ColumnarNodeTable, source: string, receiverNode: int, expectedType: Type, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int): bool {
        emittedType := typeof(int)
        if !TryAppendReceiverValue(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth, out emittedType) {
            return false
        }

        if IsVoidType(emittedType) || !ColumnarExtensionMethodResolver.ReferenceAssignableFrom(expectedType, emittedType) {
            return false
        }
        if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(emittedType, expectedType) {
            return true
        }

        targetIndex := plan.AddType(expectedType)
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Castclass(), targetIndex)
        return true
    }

    // Emit a trailing-optional instance/static runtime call: emit the receiver (instance only), emit
    // each explicit argument on its exact leading parameter type, fill every trailing optional from
    // its null metadata default, and dispatch with the receiver's exact call/callvirt instruction.
    static func AppendOptionalFillRuntimeSelection(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, selection: ColumnarRuntimeOptionalCallSelection, out resultType: Type): bool {
        resultType = typeof(int)
        method := selection.Method
        if !selection.IsSelected || method == null {
            return false
        }

        parameterTypes := selection.ParameterTypes
        explicitCount := selection.ExplicitArgumentCount
        if !selection.IsStatic && !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, selection.LookupType, selection.ReceiverIsReference) {
            return false
        }

        leadingParameterTypes := ExtensionLeadingTypes(parameterTypes, explicitCount)
        parameters := method.GetParameters()
        if parameters == null || parameters.Length != parameterTypes.Length || !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, leadingParameterTypes, argumentFacts, ParameterModifierKindSlice(ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(parameters), 0, explicitCount), selection.IsStatic ? null : selection.LookupType, !selection.IsStatic, selection.ReceiverIsReference) {
            return false
        }

        defaultIndex := explicitCount
        while defaultIndex < parameterTypes.Length {
            if !ColumnarExtensionMethodResolver.TryAppendOptionalDefault(plan, parameters[defaultIndex], parameterTypes[defaultIndex]) {
                return false
            }

            defaultIndex += 1
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, parameterTypes, selection.ReturnType, selection.IsStatic, method.IsAbstract)

        plan.AppendMethodInstruction((short)(selection.UsesCallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)

        resultType = selection.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func ExtensionLeadingTypes(parameterTypes: Type[], count: int): Type[] {
        result := new Type[](count)
        index := 0
        while index < count {
            result[index] = parameterTypes[index]
            index += 1
        }

        return result
    }

    static func AppendOrdinaryRuntimeSelection(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, inferredArgumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, selection: ColumnarOrdinaryRuntimeDirectCallSelection, out resultType: Type): bool {
        method := selection.Method
        if !selection.IsSelected || method == null {
            resultType = typeof(int)
            return false
        }

        if selection.IsOptionalFill {
            optionalSelection := ColumnarRuntimeOptionalCallSelection.Selected(selection.LookupType, method, selection.ParameterTypes, selection.ReturnType, selection.FixedArgumentCount, selection.IsStatic)
            return AppendOptionalFillRuntimeSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, inferredArgumentTypes, argumentFacts, optionalSelection, out resultType)
        }

        // AN EXPANDED SELECTION WRITES TWO DIFFERENT SIGNATURES AND MUST KEEP THEM APART. The method
        // ROW carries the signature the callee declares; the ARGUMENT rows carry the per-argument list
        // the call site writes, with the packing in between. The by-ref mode check below is skipped
        // for one, and skipping it is not a relaxation: it compares the written argument count against
        // the DECLARED parameter count, which an expanded call deliberately differs from, and a
        // `params` tail cannot be by-ref while a `ref` argument in a fixed slot fails its conversion.
        if selection.IsExpanded {
            expandedElementType := selection.ExpandedElementType
            if expandedElementType == null {
                resultType = typeof(int)
                return false
            }

            if !selection.IsStatic && !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, selection.LookupType, selection.ReceiverIsReference) {
                resultType = typeof(int)
                return false
            }

            declaredParameters := method.GetParameters()
            modifierKinds := declaredParameters == null ? null : ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(declaredParameters)
            expandedModifierKinds := modifierKinds == null ? null : ColumnarParamsExpansion.ExpandedParameterModifierKindsOrNull(modifierKinds, 0, selection.FixedArgumentCount, selection.ParameterTypes.Length)
            if expandedModifierKinds == null || !AppendExpandedArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), inferredArgumentTypes, selection.ParameterTypes, argumentFacts, selection.FixedArgumentCount, expandedElementType, expandedModifierKinds) {
                resultType = typeof(int)
                return false
            }

            expandedMethodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, selection.DeclaredParameterTypes, selection.ReturnType, selection.IsStatic, method.IsAbstract)
            plan.AppendMethodInstruction((short)(selection.UsesCallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), expandedMethodIndex)
            resultType = selection.ReturnType
            return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
        }

        if !ByRefArgumentModesMatch(nodes, source, callNode, argumentFacts, method) {
            resultType = typeof(int)
            return false
        }

        materialized := new ColumnarRuntimeDirectCallSelection(method, selection.LookupType, selection.DeclaringType, selection.ParameterTypes, selection.ReturnType, selection.Kind, selection.IsStatic, selection.ReceiverIsReference)

        return AppendRuntimeSelection(nodes, source, callNode, receiverNode, bindings, handles, plan, callFragment, depth, inferredArgumentTypes, argumentFacts, materialized, out resultType)
    }

    // `ref T` AND `out T` ARE NOT THE SAME PARAMETER, and reflection tells them apart only through
    // `ParameterInfo.IsOut`. The spelling has to match it in both directions at the ordinary runtime
    // boundary, because a matching managed address alone would otherwise let `ref x` bind an `out`
    // parameter — silently changing the caller's definite-assignment and write contract.
    static func ByRefArgumentModesMatch(nodes: ColumnarNodeTable, source: string, callNode: int, argumentFacts: ColumnarDirectCallArgumentFacts, method: MethodInfo): bool {
        if nodes == null || source == null || method == null || argumentFacts == null {
            return false
        }

        try {
            parameters := method.GetParameters()
            if parameters == null || parameters.Length != nodes.ChildCount(callNode) - 1 || argumentFacts.ArgumentNodes.Length != parameters.Length {
                return false
            }

            index := 0
            while index < parameters.Length {

                // The argument that landed in THIS parameter's slot -- a named argument may have been
                // written somewhere else in the list, and `ref`/`out` is matched against the parameter
                // it binds to, not the position it was typed at.
                argumentNode := argumentFacts.ArgumentNodes[index]
                candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, argumentNode)
                if candidate < 0 {
                    return false
                }

                modifier := ArgumentModifier.None
                if nodes.Kind(candidate) == ColumnarExpressionNodeKind.RefOutArgument {
                    if nodes.ChildCount(candidate) != 1 {
                        return false
                    }
                    modifierText := nodes.Text(source, candidate)
                    if modifierText == "ref" {
                        modifier = ArgumentModifier.Ref
                    } else if modifierText == "out" {
                        modifier = ArgumentModifier.Out
                    } else if modifierText == "in" {
                        modifier = ArgumentModifier.In
                    } else {
                        return false
                    }
                }

                if RefKindCompatibilityFacts.ClassifyReflectedParameter(parameters[index], modifier) == RefKindCompatibilityResult.Incompatible {
                    return false
                }

                if !parameters[index].ParameterType.IsByRef && ByRefArgumentTarget(nodes, source, argumentNode) >= 0 {
                    return false
                }

                index += 1
            }

            return true
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }
    }

    static func AppendSourceSelection(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, implicitReceiver: bool, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, inferredArgumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, selection: ColumnarSourceDirectCallSelection, out resultType: Type): bool {
        resultType = typeof(int)
        method := selection.Method
        if !selection.IsSelected || method == null {
            return false
        }

        if !selection.IsStatic {
            if implicitReceiver {
                AppendImplicitReceiver(plan, bindings, selection)
            } else if !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, selection.ReceiverType, selection.ReceiverIsReference) {
                return false
            }

            AppendInterfaceReceiverWidening(plan, selection)
        }

        if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), inferredArgumentTypes, selection.ParameterTypes, argumentFacts, selection.ParameterModifierKinds, selection.IsStatic ? null : selection.DeclaringType, !selection.IsStatic, selection.ReceiverIsReference) {
            return false
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, selection.ParameterTypes, selection.ReturnType, selection.IsStatic, selection.IsAbstract)

        opcode := (short)(selection.Dispatch == ColumnarSourceDirectCallDispatch.CallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call())

        plan.AppendMethodInstruction(opcode, methodIndex)
        resultType = selection.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    static func AppendRuntimeSelection(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, inferredArgumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, selection: ColumnarRuntimeDirectCallSelection, out resultType: Type): bool {
        resultType = typeof(int)
        method := selection.Method
        if method == null {
            return false
        }

        if !selection.IsStatic && !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, selection.LookupType, selection.ReceiverIsReference) {
            return false
        }

        if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), inferredArgumentTypes, selection.ParameterTypes, argumentFacts, ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(method.GetParameters()), selection.IsStatic ? null : selection.LookupType, !selection.IsStatic, selection.ReceiverIsReference) {
            return false
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, selection.ParameterTypes, selection.ReturnType, selection.IsStatic, method.IsAbstract)

        plan.AppendMethodInstruction((short)(selection.UsesCallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)

        resultType = selection.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // A source interface's unbaked TypeBuilder is a valid receiver for an inherited object method,
    // but the schema-v3 call validator cannot infer that interface references are object references.
    // Emit the receiver at its exact source type, then state the reference widening explicitly.
    static func AppendSourceInterfaceObjectMethod(nodes: ColumnarNodeTable, source: string, callNode: int, receiverNode: int, receiverType: Type, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, callFragment: int, depth: int, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, selection: ColumnarOrdinaryRuntimeDirectCallSelection, out resultType: Type): bool {
        resultType = typeof(int)
        method := selection.Method
        if !selection.IsSelected || method == null || selection.IsStatic || !selection.ReceiverIsReference || !AppendExplicitReceiver(nodes, source, receiverNode, bindings, handles, plan, callFragment, depth + 1, receiverType, true) {
            return false
        }

        objectTypeIndex := plan.AddType(typeof(object))
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Castclass(), objectTypeIndex)

        if !AppendArguments(nodes, source, callNode, bindings, handles, plan, callFragment, depth + 1, ArgumentsAdmitPrimitiveBinary(), argumentTypes, selection.ParameterTypes, argumentFacts, ColumnarOrdinaryRuntimeDirectCallResolver.ReflectedModifierKinds(method.GetParameters()), typeof(object), true, true) {
            return false
        }

        methodIndex := plan.AddMethodWithSignature(method, selection.DeclaringType, selection.ParameterTypes, selection.ReturnType, false, method.IsAbstract)
        plan.AppendMethodInstruction((short)(selection.UsesCallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call()), methodIndex)
        resultType = selection.ReturnType
        return !IsVoidType(resultType) || callFragment == 0 || plan.IsMethodBodyRootFragment(callFragment)
    }

    // A SLOT A **BASE** INTERFACE DECLARED, REACHED THROUGH THE DERIVED ONE.
    //
    // `interface ITestCase: INamed` makes every `ITestCase` an `INamed`, and the selection walk
    // already finds `INamed`'s declaration through `InterfaceBases` — but the receiver on the stack
    // is still spelled `ITestCase`, and the sealed plan refused it with "reference receiver for
    // 'Name' does not match its declaring type". Reflection cannot settle that: both interfaces are
    // unbaked `TypeBuilder`s, and `IsAssignableFrom` / `GetInterfaces` throw `NotSupportedException`
    // over one, so the validator has no way to know the edge the SOURCE declared.
    //
    // The widening is therefore written into the plan, which is the same answer this planner already
    // gives for an ARGUMENT flowing into a source interface (`AppendArgumentConversion`'s
    // `exactSourceInterfaceFlow` arm emits exactly this `castclass`). Stating the conversion makes
    // the receiver's stack type the declaring interface, so the plan is checkable end to end rather
    // than checked by exception.
    //
    // ONLY AN INTERFACE DECLARING TYPE, and only when it is not the receiver's own type. A base
    // CLASS slot needs nothing: `IsExactDynamicBaseUpcast` walks a builder's base chain, which
    // Reflection.Emit does answer. A value receiver is loaded as a managed ADDRESS, which a
    // `castclass` cannot consume, so it is left to the arms that own boxing.
    static func AppendInterfaceReceiverWidening(plan: ColumnarCodePlan, selection: ColumnarSourceDirectCallSelection) {
        if !selection.ReceiverIsReference || !selection.DeclaringType.IsInterface {
            return
        }

        if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(selection.ReceiverType, selection.DeclaringType) {
            return
        }

        declaringIndex := plan.AddType(selection.DeclaringType)
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Castclass(), declaringIndex)
    }

    static func AppendImplicitReceiver(plan: ColumnarCodePlan, bindings: ColumnarFragmentBindings, selection: ColumnarSourceDirectCallSelection) {
        AppendImplicitReceiverLoad(plan, bindings, selection.ReceiverType, !selection.ReceiverIsReference)
    }

    // THE IMPLICIT RECEIVER, LOADED. In an ordinary member body it is argument 0 — an address for a
    // struct, whose methods take `this` by reference. A body holding a CAPTURED receiver loads
    // argument 0, which is the machine, and then the field holding the declaring type's instance:
    // `ldfld` for a class, `ldflda` for a struct, so a struct member runs against the machine's own
    // copy exactly as `ldarg.0` hands a struct body its own storage.
    static func AppendImplicitReceiverLoad(plan: ColumnarCodePlan, bindings: ColumnarFragmentBindings, receiverType: Type, isAddress: bool) {
        captured := bindings.CapturedReceiverField
        current := bindings.CurrentInstance
        if captured == null || current == null {
            argumentIndex := ColumnarBoundIdentifierPlanner.GetOrAddArgument(plan, 0, receiverType, isAddress)

            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), argumentIndex)
            return
        }

        if captured.FieldType != receiverType {
            throw new InvalidOperationException("A captured receiver must be the instance the selected member dispatches on.")
        }

        machineIndex := ColumnarBoundIdentifierPlanner.GetOrAddArgument(plan, 0, current.ExactType, !current.IsReference)

        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), machineIndex)
        receiverFieldIndex := plan.AddField(captured)

        if isAddress {
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), receiverFieldIndex)
        } else {
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), receiverFieldIndex)
        }
    }

    static func AppendExplicitReceiver(nodes: ColumnarNodeTable, source: string, receiverNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, expectedType: Type, receiverIsReference: bool): bool {
        receiverType := typeof(int)
        directStorage := false
        byRefParameter := false
        // A VALUE-TYPE RECEIVER THAT IS A VARIABLE is called through its own address, so a mutating
        // method changes the variable; only a receiver with no storage of its own is copied below.
        if !receiverIsReference {
            addressCheckpoint := plan.CreateCheckpoint()
            storageType := typeof(int)
            if ColumnarInstanceMemberPlanner.TryAppendValueStorageAddress(nodes, source, receiverNode, bindings, handles, plan, parentFragment, depth, out storageType) {
                if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(storageType, expectedType) {
                    return true
                }
                plan.Rollback(addressCheckpoint)
            }
        }

        if ColumnarBoundIdentifierPlanner.TryGetReceiverType(nodes, source, receiverNode, bindings, out receiverType, out directStorage, out byRefParameter) {
            if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(receiverType, expectedType) {
                return false
            }

            preserveAddress := !receiverIsReference && directStorage
            isAddress := false
            if preserveAddress {
                return ColumnarBoundIdentifierPlanner.TryAppendReceiver(nodes, source, receiverNode, bindings, true, plan, out receiverType, out isAddress) && isAddress
            }

            candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, receiverNode)
            if candidate < 0 {
                return false
            }

            receiverFragment := plan.BeginFragment(parentFragment, nodes.Kind(candidate), candidate)

            if !ColumnarBoundIdentifierPlanner.TryAppendReceiver(nodes, source, receiverNode, bindings, false, plan, out receiverType, out isAddress) || isAddress || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(receiverType, expectedType) {
                return false
            }

            plan.CompleteFragment(receiverFragment, receiverType)
            if !receiverIsReference {
                ColumnarInstanceMemberPlanner.AppendTemporaryAddress(plan, receiverType)
            }

            return true
        }

        if !TryAppendReceiverValue(nodes, source, receiverNode, bindings, handles, plan, parentFragment, depth, out receiverType) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(receiverType, expectedType) {
            return false
        }

        if !receiverIsReference {
            ColumnarInstanceMemberPlanner.AppendTemporaryAddress(plan, receiverType)
        }

        return true
    }

    static func TryAppendReceiverValue(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, out resultType: Type): bool {
        nestedOwnership := ColumnarDirectCallOwnership.NotOwned
        return ColumnarRangeIndexPlanner.TryAppendPlannableValueCore(nodes, source, node, bindings, handles, plan, parentFragment, depth, plan.IsMethodBodySchema(), out resultType, out nestedOwnership)
    }

    // THE ARGUMENT VALUE SURFACE, DECIDED ONCE (015-B9).
    //
    // `allowPrimitiveBinary` selects between the dispatcher's two value surfaces: the PLAIN one and the
    // one that also admits a primitive binary and a construction. Until this slice every one of this
    // owner's eight argument sites passed a hard-coded `false`, while the CONSTRUCTION owner reached the
    // same dispatcher through `TryAppendConstructionValue` with `true` — so `new Foo(a + b)` was
    // claimable and `Foo(a + b)` was not, for no reason either owner stated. That asymmetry was an
    // owner-scope artifact of the construction slice, not a rule about calls, and it cost the live corpus
    // real bodies (`Point::GetDistance`, `return Math.Sqrt(x * x + y * y)`).
    //
    // The decision lives here rather than at the eight sites so it has ONE name, ONE home and ONE
    // mutation anchor. The TYPE side (`TryGetArgumentTypes`) and the APPEND side (`AppendArguments`) must
    // read the same answer: a type side that admitted more would defer the decline by one step, and a
    // type side that admitted less would refuse a shape the append would have planned — which is exactly
    // the bug the enclosing-frame fix above removes.
    static func ArgumentsAdmitPrimitiveBinary(): bool {
        return true
    }

    static func AppendArguments(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, allowPrimitiveBinary: bool, inferredTypes: Type[], parameterTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, parameterModifierKinds: int[]?, receiverType: Type?, receiverIsOnStack: bool, receiverIsReference: bool): bool {
        if inferredTypes.Length != parameterTypes.Length || nodes.ChildCount(callNode) - 1 != parameterTypes.Length || argumentFacts == null || argumentFacts.IsUnsuffixedIntegerLiteral.Length != parameterTypes.Length || argumentFacts.IsNegativeIntegerLiteral.Length != parameterTypes.Length || argumentFacts.IntegerLiteralValues.Length != parameterTypes.Length || argumentFacts.IsNullLiteral.Length != parameterTypes.Length || argumentFacts.IsIntegerConstantArrayLiteral.Length != parameterTypes.Length || argumentFacts.ArrayLiteralMinimumValues.Length != parameterTypes.Length || argumentFacts.ArrayLiteralMaximumValues.Length != parameterTypes.Length || argumentFacts.IsContextualLambda.Length != parameterTypes.Length || argumentFacts.ContextualLambdaParameterCounts.Length != parameterTypes.Length || argumentFacts.ContextualLambdaReturnsVoid.Length != parameterTypes.Length || argumentFacts.ContextualLambdaParameterTypes.Length != parameterTypes.Length || argumentFacts.ContextualLambdaInvocationArities.Length != parameterTypes.Length || argumentFacts.ArgumentNodes.Length != parameterTypes.Length || argumentFacts.WrittenOrderSlots.Length != parameterTypes.Length {
            return false
        }
        if parameterModifierKinds != null && parameterModifierKinds.Length != 0 && parameterModifierKinds.Length != parameterTypes.Length {
            return false
        }

        // A normal argument list leaves each result on the evaluation stack until the call. That is
        // not a legal suspension frame: earlier arguments would be lost when a later argument awaits.
        // In an async iterator, evaluate the written order into machine fields and reload in parameter
        // order after every argument has completed. The fields are classified with the call node.
        iteratorEmitter := bindings.IteratorMoveNextEmitter
        // Type-discovery plans model each await as a typed placeholder. They must not allocate the
        // live machine's spill fields or advance its spill numbering; the real append below will
        // evaluate in written order and spill the arguments across each actual suspension.
        if iteratorEmitter != null && !plan.IteratorTypeDiscovery && HasAwaitedArgument(nodes, argumentFacts) {
            return AppendAwaitSpilledArguments(nodes, source, bindings, handles, plan, parentFragment, depth, allowPrimitiveBinary, inferredTypes, parameterTypes, argumentFacts, parameterModifierKinds, iteratorEmitter, receiverType, receiverIsOnStack, receiverIsReference)
        }

        // A NAMED ARGUMENT THAT MOVED IS STILL EVALUATED WHERE IT WAS WRITTEN. `Send(body: Build(),
        // to: Lookup())` runs `Build()` first because that is the order the author wrote, and the call
        // still receives `to` first because that is the order the signature keeps -- so the written
        // order is evaluated into temporaries and the temporaries are handed over in slot order.
        // Nothing is spilled when the two orders agree, which is every call whose names were written
        // where the signature keeps them.
        if argumentFacts.RequiresReorder {
            return AppendReorderedArguments(nodes, source, bindings, handles, plan, parentFragment, depth, allowPrimitiveBinary, inferredTypes, parameterTypes, argumentFacts, parameterModifierKinds)
        }

        index := 0
        while index < parameterTypes.Length {
            modifierKind := parameterModifierKinds != null && parameterModifierKinds.Length > 0 ? parameterModifierKinds[index] : 0
            if !AppendArgumentSlot(nodes, source, bindings, handles, plan, parentFragment, depth, allowPrimitiveBinary, inferredTypes, parameterTypes, argumentFacts, index, modifierKind) {
                return false
            }

            index += 1
        }

        return true
    }

    static func HasAwaitedArgument(nodes: ColumnarNodeTable, argumentFacts: ColumnarDirectCallArgumentFacts): bool {
        if argumentFacts == null || argumentFacts.ArgumentNodes == null {
            return false
        }
        for argumentNode in argumentFacts.ArgumentNodes {
            if ColumnarIteratorPlanner.ContainsAwait(nodes, argumentNode) {
                return true
            }
        }
        return false
    }

    static func AppendAwaitSpilledArguments(nodes: ColumnarNodeTable, source: string, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, allowPrimitiveBinary: bool, inferredTypes: Type[], parameterTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, parameterModifierKinds: int[]?, iteratorEmitter: ColumnarMoveNextEmit, receiverType: Type?, receiverIsOnStack: bool, receiverIsReference: bool): bool {
        if parameterTypes.Length != argumentFacts.ArgumentNodes.Length || parameterTypes.Length != argumentFacts.WrittenOrderSlots.Length {
            return false
        }

        // Reserve a receiver prefix and every argument field before recursing. Nested awaited
        // expressions then consume the next spill identities in the same pre-order as classification.
        baseSpill := iteratorEmitter.NextSpill
        slotSpills := new int[](parameterTypes.Length)
        i := 0
        while i < parameterTypes.Length {
            slotSpills[i] = -1
            i += 1
        }
        written := 0
        while written < parameterTypes.Length {
            slot := argumentFacts.WrittenOrderSlots[written]
            if slot < 0 || slot >= parameterTypes.Length || slotSpills[slot] >= 0 {
                return false
            }
            slotSpills[slot] = baseSpill + 1 + written
            written += 1
        }
        iteratorEmitter.NextSpill += parameterTypes.Length + 1

        if receiverIsOnStack {
            if receiverType == null || receiverType.IsByRef {
                iteratorEmitter.Context.Decline("emit.iterator.await-receiver", "the receiver of a call with an awaited argument cannot be carried across suspension")
                return false
            }
            receiverFieldName := ColumnarIteratorPlanner.SpillFieldName(baseSpill)
            receiverField: FieldInfo? = null
            receiverFieldReady := iteratorEmitter.Context.TryEnsureHoistedField(receiverFieldName, receiverType, out receiverField)
            if !receiverFieldReady || receiverField == null {
                return false
            }
            if !receiverIsReference {
                receiverTypePool := plan.AddType(iteratorEmitter.Context.StructuralTypeReferences.SelectRuntimeType(receiverType), iteratorEmitter.Context.StructuralTypeReferences)
                plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldobj(), receiverTypePool)
            }
            receiverLocal := plan.DeclarePlanLocal(plan.AddType(iteratorEmitter.Context.StructuralTypeReferences.SelectRuntimeType(receiverType), iteratorEmitter.Context.StructuralTypeReferences))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), receiverLocal)
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), iteratorEmitter.ThisArg)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddField(receiverField))
        }

        written = 0
        while written < parameterTypes.Length {
            slot := argumentFacts.WrittenOrderSlots[written]
            modifierKind := parameterModifierKinds != null && parameterModifierKinds.Length > 0 ? parameterModifierKinds[slot] : 0
            if !AppendArgumentSlot(nodes, source, bindings, handles, plan, parentFragment, depth, allowPrimitiveBinary, inferredTypes, parameterTypes, argumentFacts, slot, modifierKind) {
                return false
            }
            spillName := ColumnarIteratorPlanner.SpillFieldName(slotSpills[slot])
            spillField: FieldInfo? = null
            spillFieldReady := iteratorEmitter.Context.TryEnsureHoistedField(spillName, parameterTypes[slot], out spillField)
            if !spillFieldReady || spillField == null {
                return false
            }
            valueLocal := plan.DeclarePlanLocal(plan.AddType(iteratorEmitter.Context.StructuralTypeReferences.SelectRuntimeType(parameterTypes[slot]), iteratorEmitter.Context.StructuralTypeReferences))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), valueLocal)
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), iteratorEmitter.ThisArg)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), valueLocal)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddField(spillField))
            written += 1
        }

        if receiverIsOnStack {
            receiverFieldName := ColumnarIteratorPlanner.SpillFieldName(baseSpill)
            if !iteratorEmitter.Context.IsFieldDefined(receiverFieldName) {
                return false
            }
            receiverField := iteratorEmitter.Context.FieldForName(receiverFieldName)
            if receiverIsReference {
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), iteratorEmitter.ThisArg)
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(receiverField))
            } else {
                plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), iteratorEmitter.ThisArg)
                plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), plan.AddField(receiverField))
            }
        }

        slot := 0
        while slot < parameterTypes.Length {
            if slotSpills[slot] < 0 {
                return false
            }
            spillType := typeof(int)
            spillName := ColumnarIteratorPlanner.SpillFieldName(slotSpills[slot])
            if !iteratorEmitter.Context.IsFieldDefined(spillName) {
                return false
            }
            spillField := iteratorEmitter.Context.FieldForName(spillName)
            spillType = spillField.FieldType
            if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(spillType, parameterTypes[slot]) {
                return false
            }
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), iteratorEmitter.ThisArg)
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(spillField))
            slot += 1
        }
        return true
    }

    static func ParameterModifierKindSlice(parameterModifierKinds: int[], first: int, count: int): int[] {
        if parameterModifierKinds == null || first < 0 || count < 0 || parameterModifierKinds.Length > 0 && first + count > parameterModifierKinds.Length {
            throw new InvalidOperationException("Argument modifier kinds must name a valid parameter slice.")
        }

        result := new int[](count)
        if parameterModifierKinds.Length > 0 {
            Array.Copy(parameterModifierKinds, first, result, 0, count)
        }
        return result
    }

    // THE ARGUMENTS OF A CALL WHOSE TAIL PACKS INTO A `params` ARRAY. The fixed arguments are emitted
    // exactly as any other call's are — the same slot appender, so the same conversions, the same
    // by-ref and null-literal rules — and every argument past them is stored into one fresh array
    // that becomes the call's last ordinary argument. `expandedParameterTypes` is as long as the
    // supplied arguments and already carries the element type in every packed position, so each slot
    // is emitted against the type it must actually convert to.
    //
    // EVALUATION ORDER IS THE WRITTEN ORDER, unchanged: `newarr` runs after the fixed arguments and
    // before the first element, and the elements run left to right, which is where a C# call site
    // evaluates them too.
    static func AppendExpandedArguments(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, allowPrimitiveBinary: bool, inferredTypes: Type[], expandedParameterTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, fixedCount: int, elementType: Type, parameterModifierKinds: int[]? = null): bool {
        if elementType == null || fixedCount < 0 || fixedCount > expandedParameterTypes.Length {
            return false
        }

        if inferredTypes.Length != expandedParameterTypes.Length || nodes.ChildCount(callNode) - 1 != expandedParameterTypes.Length || argumentFacts == null || argumentFacts.IsUnsuffixedIntegerLiteral.Length != expandedParameterTypes.Length || argumentFacts.IsNegativeIntegerLiteral.Length != expandedParameterTypes.Length || argumentFacts.IntegerLiteralValues.Length != expandedParameterTypes.Length || argumentFacts.IsNullLiteral.Length != expandedParameterTypes.Length || argumentFacts.IsIntegerConstantArrayLiteral.Length != expandedParameterTypes.Length || argumentFacts.ArrayLiteralMinimumValues.Length != expandedParameterTypes.Length || argumentFacts.ArrayLiteralMaximumValues.Length != expandedParameterTypes.Length || argumentFacts.ArgumentNodes.Length != expandedParameterTypes.Length || argumentFacts.WrittenOrderSlots.Length != expandedParameterTypes.Length {
            return false
        }

        // A NAMED ARGUMENT CANNOT NAME A PACKED ONE — the elements have no parameter of their own to
        // be named for — so a site whose written order and slot order disagree is left to decline
        // rather than reordered into an array whose positions are the author's.
        if argumentFacts.RequiresReorder {
            return false
        }

        index := 0
        while index < fixedCount {
            modifierKind := parameterModifierKinds != null && index < parameterModifierKinds.Length ? parameterModifierKinds[index] : 0
            if !AppendArgumentSlot(nodes, source, bindings, handles, plan, parentFragment, depth, allowPrimitiveBinary, inferredTypes, expandedParameterTypes, argumentFacts, index, modifierKind) {
                return false
            }

            index += 1
        }

        elementTypeIndex := plan.AddType(elementType)
        ColumnarParamsExpansion.AppendArrayHeader(plan, elementTypeIndex, expandedParameterTypes.Length - fixedCount)
        while index < expandedParameterTypes.Length {
            ColumnarParamsExpansion.AppendElementPrologue(plan, index - fixedCount)
            modifierKind := parameterModifierKinds != null && index < parameterModifierKinds.Length ? parameterModifierKinds[index] : 0
            if !AppendArgumentSlot(nodes, source, bindings, handles, plan, parentFragment, depth, allowPrimitiveBinary, inferredTypes, expandedParameterTypes, argumentFacts, index, modifierKind) {
                return false
            }

            ColumnarParamsExpansion.AppendElementEpilogue(plan, elementTypeIndex)
            index += 1
        }

        return true
    }

    // Evaluate the arguments in the order they were WRITTEN, each into a temporary of its parameter's
    // type, then load the temporaries in the order the signature keeps. A by-reference parameter's
    // type is itself a managed pointer, so its temporary holds the caller's ADDRESS and preserves the
    // alias across later argument evaluation; it must not copy the pointed-to value.
    static func AppendReorderedArguments(nodes: ColumnarNodeTable, source: string, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, allowPrimitiveBinary: bool, inferredTypes: Type[], parameterTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, parameterModifierKinds: int[]? = null): bool {
        slotLocals := new int[](parameterTypes.Length)
        guard := 0
        while guard < parameterTypes.Length {
            // An EXPLICIT `ref`/`out` on a by-value parameter is still refused; the reverse — a
            // by-reference parameter reached by a plain argument — is the omitted `in`, and overload
            // resolution has already proved it is one.
            if parameterTypes[guard] == null || (argumentFacts.IsByRefArgument[guard] && !parameterTypes[guard].IsByRef) {
                return false
            }

            slotLocals[guard] = -1
            guard += 1
        }

        written := 0
        while written < parameterTypes.Length {
            slot := argumentFacts.WrittenOrderSlots[written]
            modifierKind := parameterModifierKinds != null && parameterModifierKinds.Length > 0 && slot >= 0 && slot < parameterModifierKinds.Length ? parameterModifierKinds[slot] : 0
            if slot < 0 || slot >= parameterTypes.Length || slotLocals[slot] >= 0 || !AppendArgumentSlot(nodes, source, bindings, handles, plan, parentFragment, depth, allowPrimitiveBinary, inferredTypes, parameterTypes, argumentFacts, slot, modifierKind) {
                return false
            }

            localIndex := plan.DeclarePlanLocal(plan.AddType(parameterTypes[slot]))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), localIndex)
            slotLocals[slot] = localIndex
            written += 1
        }

        reload := 0
        while reload < parameterTypes.Length {
            if slotLocals[reload] < 0 {
                return false
            }

            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), slotLocals[reload])
            reload += 1
        }

        return true
    }

    // ONE argument slot: the row at `index` -- its node, its inferred type and its literal facts --
    // planned against the parameter that slot belongs to.
    static func AppendArgumentSlot(nodes: ColumnarNodeTable, source: string, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, parentFragment: int, depth: int, allowPrimitiveBinary: bool, inferredTypes: Type[], parameterTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, index: int, parameterModifierKind: int = 0): bool {

        // THE ARGUMENT THAT LANDED IN THIS SLOT, which is the call's child at this position only
        // when nothing was named: a named argument was placed by its name, and the row carrying
        // it moved with it.
        argumentNode := argumentFacts.ArgumentNodes[index]
        lambdaCandidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, argumentNode)
        if lambdaCandidate >= 0 && ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(lambdaCandidate)) {
            // Signature discovery builds a throwaway plan and must not synthesize a closure or add an
            // async-lambda request to the live owner. A delegate placeholder is enough to validate
            // the selected call in that scratch. The actual append creates the closure against the
            // selected parameter type and registers its nested state machine with the live owner.
            if plan.IteratorTypeDiscovery {
                if !IsDelegateValueType(parameterTypes[index]) {
                    return false
                }
                plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ldnull())
                return true
            }

            iteratorEmitter := bindings.IteratorMoveNextEmitter
            if iteratorEmitter == null || !Object.ReferenceEquals(nodes, iteratorEmitter.Context.Nodes) {
                return false
            }
            if !ColumnarIteratorBodyPlanner.AppendLambda(iteratorEmitter, lambdaCandidate, parameterTypes[index], bindings, plan) {
                return false
            }
            return true
        }

        // A `ref`/`out` ARGUMENT PASSES STORAGE, NOT A VALUE. The written `ref x` is a modifier
        // node over the name, and what goes on the stack is the name's managed address, so this
        // arm bypasses the value walk entirely — there is no conversion to apply and no temporary
        // to make, because either would alias something the caller cannot see.
        // AN OMITTED `in` REACHES THE SAME ARM. A by-reference parameter whose argument carries no
        // modifier word can only be an `in`: overload resolution refuses a plain argument for a `ref`
        // or an `out`, so by the time a call is being planned the pairing has already been proved. What
        // goes on the stack is the same managed address either spelling produces.
        if argumentFacts.IsByRefArgument[index] || parameterTypes[index].IsByRef {
            byRefTarget := -1
            writtenModifierKind := 0
            syntacticStorage := ColumnarByRefCallArgumentFacts.TryGetAddressableArgumentTarget(nodes, source, argumentNode, out byRefTarget, out writtenModifierKind)
            byRefElement := typeof(int)
            addressCheckpoint := plan.CreateCheckpoint()
            mayPassAddress := ColumnarByRefCallArgumentFacts.DirectionAllowsArgument(parameterModifierKind, writtenModifierKind, parameterTypes[index].IsByRef)
            hasAddress := syntacticStorage && mayPassAddress && parameterTypes[index].IsByRef && ColumnarBoundIdentifierPlanner.TryAppendAddressOf(nodes, source, byRefTarget, bindings, plan, out byRefElement)
            expectedElement := parameterTypes[index].IsByRef ? parameterTypes[index].GetElementType() : null
            if hasAddress && expectedElement != null && RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(expectedElement, byRefElement) {
                return true
            }
            plan.Rollback(addressCheckpoint)

            if ColumnarByRefCallArgumentFacts.IsBareUnmodifiedArgument(nodes, argumentNode) && parameterTypes[index].IsByRef && expectedElement != null && parameterModifierKind == 5 {
                argumentFacts.RequiresEmitterByRefRvalue = true
            }
            return false
        }

        if argumentFacts.IsNullLiteral[index] {
            candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, argumentNode)
            if candidate < 0 || !ColumnarNullableArgumentLowering.TryAppendNullArgument(plan, parentFragment, nodes.Kind(candidate), candidate, parameterTypes[index]) {
                return false
            }

            return true
        }

        if argumentFacts.IsUnsuffixedIntegerLiteral[index] {
            literalTarget := parameterTypes[index]
            liftTarget := false
            if !ColumnarSourceDirectCallResolver.CanAdoptIntegerLiteral(literalTarget, argumentFacts.IntegerLiteralValues[index], argumentFacts.IsNegativeIntegerLiteral[index]) {
                nullableElement := typeof(int)
                if ColumnarNullableArgumentLowering.TryGetSupportedNullableElement(parameterTypes[index], out nullableElement) && ColumnarSourceDirectCallResolver.CanAdoptIntegerLiteral(nullableElement, argumentFacts.IntegerLiteralValues[index], argumentFacts.IsNegativeIntegerLiteral[index]) {
                    literalTarget = nullableElement
                    liftTarget = true
                }
            }

            if ColumnarSourceDirectCallResolver.CanAdoptIntegerLiteral(literalTarget, argumentFacts.IntegerLiteralValues[index], argumentFacts.IsNegativeIntegerLiteral[index]) {
                if !TryAppendTargetTypedIntegerArgument(nodes, argumentNode, plan, parentFragment, literalTarget, argumentFacts.IntegerLiteralValues[index]) || liftTarget && !ColumnarNullableArgumentLowering.TryAppendValueLift(plan, literalTarget, parameterTypes[index]) {
                    return false
                }

                return true
            }
        }

        // AN ARRAY LITERAL WRITTEN AT AN ARRAY PARAMETER TAKES THAT PARAMETER'S ELEMENT TYPE, which
        // is what the score one owner over already admitted it on. `[0]` infers `int[]` and is not
        // an `int[]` the call converts — it is a `byte[]` the call WRITES — so it is planned
        // against the declared parameter rather than inferred and then converted.
        if argumentFacts.IsIntegerConstantArrayLiteral[index] && ColumnarSourceDirectCallResolver.CanAdoptIntegerConstantArrayLiteral(parameterTypes[index], argumentFacts.ArrayLiteralMinimumValues[index], argumentFacts.ArrayLiteralMaximumValues[index]) {
            if !ColumnarConstructionPlanner.TryAppendTargetTypedArray(nodes, source, argumentNode, bindings, handles, plan, parentFragment, depth + 1, parameterTypes[index]) {
                return false
            }

            return true
        }

        if argumentFacts.IsContextualGenericUnionConstruction[index] {
            unionBase := argumentFacts.ContextualGenericUnionBases[index]
            return unionBase != null && ColumnarConstructionPlanner.TryAppendTargetTypedGenericUnionCase(nodes, source, argumentNode, bindings, handles, plan, parentFragment, depth + 1, parameterTypes[index], unionBase)
        }

        actualType := typeof(int)
        valuePlanned := false
        if allowPrimitiveBinary {
            valuePlanned = ColumnarRangeIndexPlanner.TryAppendConstructionValue(nodes, source, argumentNode, bindings, handles, plan, parentFragment, depth, out actualType)
        } else {
            valuePlanned = ColumnarRangeIndexPlanner.TryAppendPlannableValue(nodes, source, argumentNode, bindings, handles, plan, parentFragment, depth, out actualType)
        }
        if !valuePlanned || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualType, inferredTypes[index]) || !AppendArgumentConversion(plan, actualType, parameterTypes[index], argumentFacts.SourceTypeDefinitions) {
            return false
        }

        return true
    }

    static func TryAppendTargetTypedIntegerArgument(nodes: ColumnarNodeTable, argumentNode: int, plan: ColumnarCodePlan, parentFragment: int, targetType: Type, value: long): bool {
        candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, argumentNode)
        if candidate < 0 {
            return false
        }

        fragment := plan.BeginFragment(parentFragment, nodes.Kind(candidate), candidate)

        if targetType == typeof(long) || targetType == typeof(ulong) {
            valueIndex := plan.AddInt64(value)
            plan.AppendInt64Instruction(ColumnarCodePlanContract.LdcI8(), valueIndex)
        } else {
            valueIndex := plan.AddInt32((int)value)
            plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), valueIndex)
        }

        plan.CompleteFragment(fragment, targetType)
        return true
    }

    static func AppendArgumentConversion(plan: ColumnarCodePlan, actualType: Type, parameterType: Type, sourceTypeDefinitions: System.Collections.Generic.IEnumerable<ColumnarStructDef>): bool {
        flow := ColumnarDirectCallArgumentFlow.None
        if !ColumnarSourceDirectCallResolver.TryClassifyArgumentFlow(parameterType, actualType, sourceTypeDefinitions, out flow) {
            return false
        }

        sourceInterfaceIsReference := false
        exactSourceInterfaceFlow := false
        if flow == ColumnarDirectCallArgumentFlow.Reference || flow == ColumnarDirectCallArgumentFlow.Boxing {
            exactSourceInterfaceFlow = ColumnarReferenceConversionFacts.TryClassifyExactSourceInterfaceUpcast(actualType, parameterType, sourceTypeDefinitions, out sourceInterfaceIsReference)
            if exactSourceInterfaceFlow && sourceInterfaceIsReference != (flow == ColumnarDirectCallArgumentFlow.Reference) {
                throw new InvalidOperationException("Source interface conversion flow disagrees with its declaration shape.")
            }
        }

        if flow == ColumnarDirectCallArgumentFlow.Identity {
            return true
        }

        if flow == ColumnarDirectCallArgumentFlow.Reference {
            if exactSourceInterfaceFlow {
                targetIndex := plan.AddType(parameterType)
                plan.AppendTypeInstruction(ColumnarCodePlanContract.Castclass(), targetIndex)
            }
            return true
        }

        if flow == ColumnarDirectCallArgumentFlow.Boxing {
            typeIndex := plan.AddType(actualType)
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Box(), typeIndex)
            if exactSourceInterfaceFlow {
                targetIndex := plan.AddType(parameterType)
                plan.AppendTypeInstruction(ColumnarCodePlanContract.Castclass(), targetIndex)
            }
            return true
        }

        if flow == ColumnarDirectCallArgumentFlow.Nullable {
            return ColumnarNullableArgumentLowering.TryAppendValueLift(plan, actualType, parameterType)
        }

        if flow == ColumnarDirectCallArgumentFlow.Constructed {
            return ColumnarDirectCallConstructedConversions.TryAppend(plan, parameterType, actualType)
        }

        if flow == ColumnarDirectCallArgumentFlow.UserImplicit {
            selection := ColumnarSourceImplicitConversionResolver.ResolveExact(actualType, parameterType, sourceTypeDefinitions)

            return ColumnarSourceImplicitConversionResolver.TryAppendCall(plan, selection)
        }

        if flow == ColumnarDirectCallArgumentFlow.ExternalImplicit {
            return TryAppendExternalImplicitConversion(plan, actualType, parameterType)
        }

        if flow != ColumnarDirectCallArgumentFlow.ImplicitNumeric {
            return false
        }

        if parameterType == typeof(int) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI4())
            return true
        }

        // A `uint` widens by ZERO-extension (`conv.u8`), never by sign-extension, so 4294967295 stays
        // 4294967295.
        if (parameterType == typeof(long) || parameterType == typeof(ulong)) && actualType == typeof(uint) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvU8())
            return true
        }

        if parameterType == typeof(long) || parameterType == typeof(ulong) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI8())
            return true
        }

        if (parameterType == typeof(float) || parameterType == typeof(double)) && (actualType == typeof(uint) || actualType == typeof(ulong)) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvRUn())
        }

        if parameterType == typeof(float) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvR4())
            return true
        }

        if parameterType == typeof(double) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvR8())
            return true
        }

        if parameterType == typeof(decimal) {
            return AppendDecimalImplicitConversion(plan, actualType)
        }

        return false
    }

    // THE `call op_Implicit` AN EXTERNAL TYPE'S OPERATOR NAMES. The selection is made by the SAME
    // owner the analyzer consulted, over the same two CLR types, so the method emitted here is the
    // one the front end accepted the call on. A selection that is no longer there is a decline and
    // never a guess.
    static func TryAppendExternalImplicitConversion(plan: ColumnarCodePlan, actualType: Type, parameterType: Type): bool {
        if !ColumnarSourceDirectCallResolver.HasExternalImplicitConversion(actualType, parameterType) {
            return false
        }

        selection := ExternalUserDefinedConversions.ResolveImplicit(actualType, parameterType)
        method := selection.Method
        if !selection.IsSelected || method == null {
            return false
        }

        declaringType := method.DeclaringType
        parameters := method.GetParameters()
        if declaringType == null || parameters.Length != 1 {
            return false
        }

        parameterTypes := new Type[](1)
        parameterTypes[0] = parameters[0].ParameterType
        methodIndex := plan.AddMethodWithSignature(method, declaringType, parameterTypes, method.ReturnType, true, false)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        return true
    }

    static func AppendDecimalImplicitConversion(plan: ColumnarCodePlan, actualType: Type): bool {
        conversionSource := actualType
        if actualType == typeof(byte) || actualType == typeof(sbyte) || actualType == typeof(short) || actualType == typeof(ushort) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.ConvI4())
            conversionSource = typeof(int)
        }

        parameterTypes := new Type[](1)
        parameterTypes[0] = conversionSource
        conversion := typeof(decimal).GetMethod("op_Implicit", parameterTypes)
        if conversion == null || conversion.ReturnType != typeof(decimal) || !conversion.IsStatic || conversion.IsGenericMethod {
            return false
        }

        methodIndex := plan.AddMethodWithSignature(conversion, typeof(decimal), parameterTypes, typeof(decimal), true, false)

        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), methodIndex)
        return true
    }

    // DOES ANY ARGUMENT PASS STORAGE? A modelled external binding row names a value signature and has
    // no `ref`/`out` shape to offer, so a call written with one must fall through to ordinary
    // resolution instead of being claimed here and then rejected.
    static func ContainsByRefArgument(argumentFacts: ColumnarDirectCallArgumentFacts): bool {
        if argumentFacts == null || argumentFacts.IsByRefArgument == null {
            return false
        }

        for isByRefArgumentItem2 in argumentFacts.IsByRefArgument {
            if isByRefArgumentItem2 {
                return true
            }
        }

        return false
    }

    // The lambda's body is evaluated only when its delegate is invoked, so it must not contribute
    // an ordinary value type during this call's argument walk. This shape has a well-defined natural
    // delegate type without needing overload context: an async block with no value-producing return
    // is Func<Task>. Returned-value lambdas continue through the target-type-specific lambda path.
    static func IsAsyncUnitLambda(nodes: ColumnarNodeTable, node: int): bool {
        if nodes == null || node < 0 || node >= nodes.Kinds.Length || !ColumnarLambdaNodeFacts.IsAsyncLambda(nodes.Kind(node)) || nodes.ChildCount(node) != 1 {
            return false
        }

        bodyNode := nodes.Child(node, nodes.ChildCount(node) - 1)
        return nodes.Kind(bodyNode) == ColumnarStatementNodeKind.BlockStatement && !ContainsValueReturnOutsideNestedLambdas(nodes, bodyNode, 0)
    }

    // Contextual lambdas whose parameter types were resolved by analysis must keep those types while
    // the planner ranks external overloads. Their delegate arity and return shape alone cannot
    // distinguish overloads such as `Func<HttpContext, Func<Task>, Task>` and
    // `Func<HttpContext, RequestDelegate, Task>`.
    static func ResolveContextualLambdaParameterTypes(nodes: ColumnarNodeTable, source: string, lambdaNode: int, bindings: ColumnarFragmentBindings): Type[] {
        empty := new Type[](0)
        if nodes == null || source == null || bindings == null || bindings.SemanticModel == null || lambdaNode < 0 || lambdaNode >= nodes.Kinds.Length {
            return empty
        }

        parameterCount := nodes.ChildCount(lambdaNode) - 1
        if parameterCount <= 0 {
            return empty
        }
        if !LambdaHasExplicitParameterTypes(nodes, source, lambdaNode, parameterCount) {
            return empty
        }
        bodyNode := nodes.Child(lambdaNode, parameterCount)
        position := nodes.SpanStart(bodyNode)
        if position < 0 || position > source.Length {
            return empty
        }

        line := 1
        column := 1
        offset := 0
        while offset < position {
            if source[offset] == '\n' {
                line += 1
                column = 1
            } else {
                column += 1
            }
            offset += 1
        }

        visible := bindings.SemanticModel.GetVisibleVariablesAtPosition(line, column)
        result := new Type[](parameterCount)
        index := 0
        while index < parameterCount {
            name := nodes.Text(source, nodes.Child(lambdaNode, index))
            parameterInfo: TypeInfo = null
            parameterType: Type = null
            if !visible.TryGetValue(name, out parameterInfo) || parameterInfo == null || !TryResolveContextualParameterType(bindings, parameterInfo, out parameterType) || parameterType == null {
                return empty
            }
            // An inferred lambda parameter's visible type is candidate-dependent. Keeping it here
            // would force the planner to accept the earlier candidate's view (for example
            // `Func<Task>`) even when the body invokes that parameter with an argument, which only
            // the `RequestDelegate` overload can accept. The lambda's own call-shape facts below
            // resolve that candidate without treating inferred types as written annotations.
            if parameterInfo is FunctionTypeInfo {
                return empty
            }
            result[index] = parameterType
            index += 1
        }
        return result
    }

    // A visible variable can already carry a candidate-inferred type for an implicit lambda
    // parameter. Only a type annotation written immediately after a parameter name is a fixed input
    // to overload resolution; inferred parameter types must be resolved independently for each
    // candidate.
    static func LambdaHasExplicitParameterTypes(nodes: ColumnarNodeTable, source: string, lambdaNode: int, parameterCount: int): bool {
        if nodes == null || source == null || parameterCount <= 0 || nodes.ChildCount(lambdaNode) < parameterCount + 1 {
            return false
        }
        index := 0
        while index < parameterCount {
            parameterNode := nodes.Child(lambdaNode, index)
            parameterStart := nodes.SpanStart(parameterNode)
            parameterLength := nodes.SpanLength(parameterNode)
            cursor := parameterStart + parameterLength
            if parameterStart < 0 || parameterLength < 0 || cursor > source.Length {
                return false
            }
            while cursor < source.Length && (source[cursor] == ' ' || source[cursor] == '\t' || source[cursor] == '\r' || source[cursor] == '\n') {
                cursor += 1
            }
            if cursor >= source.Length || source[cursor] != ':' {
                return false
            }
            index += 1
        }
        return true
    }

    // Encode each direct call of a lambda parameter as `(parameter index, supplied argument count)`
    // pairs. Candidate scoring uses these facts only to rule out delegate signatures the body could
    // not call. Calls within nested lambdas remain visible because captured parameters keep the
    // same contextual type; a nested declaration that shadows an outer parameter is not legal N#
    // lambda syntax and therefore needs no separate shadow table.
    static func ResolveContextualLambdaInvocationArities(nodes: ColumnarNodeTable, source: string, lambdaNode: int): int[] {
        if nodes == null || source == null || lambdaNode < 0 || lambdaNode >= nodes.Kinds.Length || !ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(lambdaNode)) {
            return new int[](0)
        }
        parameterCount := nodes.ChildCount(lambdaNode) - 1
        if parameterCount <= 0 {
            return new int[](0)
        }
        parameterNames := new string[](parameterCount)
        index := 0
        while index < parameterCount {
            parameterNames[index] = nodes.Text(source, nodes.Child(lambdaNode, index))
            index += 1
        }
        facts := new List<int>()
        CollectContextualLambdaInvocationArities(nodes, source, nodes.Child(lambdaNode, parameterCount), parameterNames, facts)
        return facts.ToArray()
    }

    static func CollectContextualLambdaInvocationArities(nodes: ColumnarNodeTable, source: string, node: int, parameterNames: string[], facts: List<int>) {
        if nodes.Kind(node) == ColumnarExpressionNodeKind.CallExpression && nodes.ChildCount(node) > 0 {
            callee := ColumnarPlannerSupport.UnwrapParentheses(nodes, nodes.Child(node, 0))
            if callee >= 0 && nodes.Kind(callee) == ColumnarExpressionNodeKind.IdentifierExpression && nodes.ChildCount(callee) == 0 {
                calleeName := nodes.Text(source, callee)
                parameterIndex := 0
                while parameterIndex < parameterNames.Length {
                    if parameterNames[parameterIndex] == calleeName {
                        facts.Add(parameterIndex)
                        facts.Add(nodes.ChildCount(node) - 1)
                        break
                    }
                    parameterIndex += 1
                }
            }
        }
        child := 0
        while child < nodes.ChildCount(node) {
            CollectContextualLambdaInvocationArities(nodes, source, nodes.Child(node, child), parameterNames, facts)
            child += 1
        }
    }

    static func TryResolveContextualParameterType(bindings: ColumnarFragmentBindings, typeInfo: TypeInfo, out runtimeType: Type): bool {
        runtimeType = null
        if bindings == null || typeInfo == null {
            return false
        }
        function := typeInfo as FunctionTypeInfo
        if function != null {
            functionParameters := function.ParameterTypes
            functionReturn := function.ReturnType
            if functionParameters == null || functionReturn == null {
                return false
            }
            runtimeParameters := new Type[](functionParameters.Count)
            parameterIndex := 0
            while parameterIndex < runtimeParameters.Length {
                parameterType: Type = null
                if !TryResolveContextualParameterType(bindings, functionParameters[parameterIndex], out parameterType) || parameterType == null {
                    return false
                }
                runtimeParameters[parameterIndex] = parameterType
                parameterIndex += 1
            }
            returnType: Type = null
            if !TryResolveContextualParameterType(bindings, functionReturn, out returnType) || returnType == null {
                return false
            }
            voidType := ColumnarTypeOfPlanner.RequiredVoidType()
            delegateName := returnType == voidType ? "System.Action`" + runtimeParameters.Length.ToString() : "System.Func`" + (runtimeParameters.Length + 1).ToString()
            if returnType == voidType && runtimeParameters.Length == 0 {
                runtimeType = typeof(Action)
                return true
            }
            delegateDefinition := typeof(Action<int>).Assembly.GetType(delegateName)
            if delegateDefinition == null || !delegateDefinition.IsGenericTypeDefinition {
                return false
            }
            if returnType == voidType {
                runtimeType = delegateDefinition.MakeGenericType(runtimeParameters)
                return runtimeType != null
            }
            delegateArguments := new Type[](runtimeParameters.Length + 1)
            Array.Copy(runtimeParameters, delegateArguments, runtimeParameters.Length)
            delegateArguments[runtimeParameters.Length] = returnType
            try {
                runtimeType = delegateDefinition.MakeGenericType(delegateArguments)
                return runtimeType != null
            } catch failure: ArgumentException {
                runtimeType = null
                return false
            }
        }
        reflected := typeInfo as ReflectionTypeInfo
        if reflected != null {
            runtimeType = reflected.Type
            return runtimeType != null
        }
        builtIn := AnalyzerWellKnownTypeFacts.BuiltInRuntimeClrType(typeInfo)
        if builtIn != null {
            runtimeType = builtIn
            return true
        }
        simple := typeInfo as SimpleTypeInfo
        if simple != null && bindings.TryGetTypeParameter(simple.Name, out runtimeType) {
            return runtimeType != null
        }
        generic := typeInfo as GenericTypeInfo
        if generic != null {
            genericDefinition: Type = null
            definitionInfo := generic.GenericDefinition
            if definitionInfo != null {
                if !TryResolveContextualParameterType(bindings, definitionInfo, out genericDefinition) {
                    return false
                }
            } else if !bindings.ExactSourceTypes.TryGetValue(generic.Name, out genericDefinition) {
                return false
            }
            if genericDefinition.IsGenericType && !genericDefinition.IsGenericTypeDefinition {
                genericDefinition = genericDefinition.GetGenericTypeDefinition()
            }
            if !genericDefinition.IsGenericTypeDefinition {
                return false
            }
            arguments := new Type[](generic.TypeArguments.Count)
            index := 0
            while index < arguments.Length {
                argumentType: Type = null
                if !TryResolveContextualParameterType(bindings, generic.TypeArguments[index], out argumentType) || argumentType == null {
                    return false
                }
                arguments[index] = argumentType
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
        array := typeInfo as ArrayTypeInfo
        if array != null {
            elementType: Type = null
            if !TryResolveContextualParameterType(bindings, array.ElementType, out elementType) || elementType == null {
                return false
            }
            runtimeType = elementType.MakeArrayType()
            return runtimeType != null
        }
        name := typeInfo.ToString()
        if bindings.ExactSourceTypes.TryGetValue(name, out runtimeType) && runtimeType != null {
            return true
        }
        for definition in bindings.SourceTypeDefinitions {
            if definition != null && definition.DeclaredTypeName == name {
                runtimeType = definition.Builder
                return runtimeType != null
            }
        }
        return false
    }

    static func ContainsValueReturnOutsideNestedLambdas(nodes: ColumnarNodeTable, node: int, depth: int): bool {
        if node < 0 || node >= nodes.Kinds.Length || depth > NestingLimits.DescentCeiling {
            return false
        }
        kind := nodes.Kind(node)
        if kind == ColumnarStatementNodeKind.ReturnStatement {
            return nodes.ChildCount(node) > 0
        }
        if ColumnarLambdaNodeFacts.IsLambda(kind) {
            return false
        }
        child := 0
        while child < nodes.ChildCount(node) {
            if ContainsValueReturnOutsideNestedLambdas(nodes, nodes.Child(node, child), depth + 1) {
                return true
            }
            child += 1
        }
        return false
    }

    // The analyzer's binding for this call. Inside a state-machine body the node table may be an
    // interpolation hole's, whose spans start at the hole; the move-next emitter knows that offset
    // and the whole file the analyzer's positions count in.
    static func TryGetAnalyzerInvocationBinding(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, out binding: AnalyzerInvocationBinding?): bool {
        binding = null
        if bindings == null || bindings.SemanticModel == null {
            return false
        }
        sourceOffset := 0
        fileSource := source
        emitter := bindings.IteratorMoveNextEmitter
        if emitter != null && emitter.ExpressionSource != null && Object.ReferenceEquals(emitter.ExpressionSource, source) {
            sourceOffset = emitter.ExpressionSourceOffset
            fileSource = emitter.Context.Source
        }
        return ColumnarAnalyzerCallSelection.TryGetInvocationBinding(bindings.SemanticModel, nodes, source, sourceOffset, fileSource, callNode, out binding)
    }

    // The runtime delegate type the analyzer converted written argument `argumentIndex` to, when it
    // has one and this compilation can name it.
    static func TryResolveAnalyzerConvertedLambdaType(bindings: ColumnarFragmentBindings, scope: ColumnarBindingScopeFacts?, binding: AnalyzerInvocationBinding?, argumentIndex: int, out runtimeType: Type): bool {
        runtimeType = typeof(int)
        converted := ColumnarAnalyzerCallSelection.ArgumentParameterType(binding, argumentIndex)
        if converted == null {
            return false
        }
        resolved: Type = null
        if !TryResolveAnalyzerRuntimeType(bindings, scope, converted, out resolved) || resolved == null || !IsDelegateValueType(resolved) || resolved.ContainsGenericParameters {
            return false
        }
        runtimeType = resolved
        return true
    }

    // An analyzer type as the runtime type the body planner binds against. The analyzer reads
    // referenced metadata through its `MetadataLoadContext`, so a `ReflectionTypeInfo` (and the
    // definition of a constructed one) can be a metadata-only copy; it is mapped to the runtime's own
    // type by assembly-qualified identity before anything is constructed over it, because a generic
    // definition from one universe cannot be closed over arguments from another. Everything else —
    // built-in, source and type-parameter types — resolves exactly as a contextual parameter does.
    static func TryResolveAnalyzerRuntimeType(bindings: ColumnarFragmentBindings, scope: ColumnarBindingScopeFacts?, typeInfo: TypeInfo, out runtimeType: Type): bool {
        runtimeType = null
        if typeInfo == null {
            return false
        }
        reflected := typeInfo as ReflectionTypeInfo
        if reflected != null {
            metadataType := reflected.Type
            if metadataType == null {
                return false
            }
            mapped := ColumnarAnalyzerCallSelection.RuntimeTypeOf(metadataType, scope)
            if mapped == null {
                return false
            }
            runtimeType = mapped
            return true
        }
        // `T?` over a reference type is the same runtime type as `T`; over a value type it is
        // `Nullable<T>`.
        nullable := typeInfo as NullableTypeInfo
        if nullable != null {
            inner: Type = null
            innerFound := TryResolveAnalyzerRuntimeType(bindings, scope, nullable.InnerType, out inner)
            if !innerFound || inner == null {
                return false
            }
            if !inner.IsValueType || inner.IsGenericParameter {
                runtimeType = inner
                return true
            }
            nullableArguments := new Type[](1)
            nullableArguments[0] = inner
            runtimeType = ColumnarTypeOfPlanner.RequiredNullableDefinition().MakeGenericType(nullableArguments)
            return true
        }
        generic := typeInfo as GenericTypeInfo
        if generic != null && generic.GenericDefinition != null {
            definition: Type = null
            definitionFound := TryResolveAnalyzerRuntimeType(bindings, scope, generic.GenericDefinition, out definition)
            if !definitionFound || definition == null {
                return false
            }
            if definition.IsGenericType && !definition.IsGenericTypeDefinition {
                definition = definition.GetGenericTypeDefinition()
            }
            if !definition.IsGenericTypeDefinition {
                return false
            }
            arguments := new Type[](generic.TypeArguments.Count)
            index := 0
            while index < arguments.Length {
                argument: Type = null
                argumentFound := TryResolveAnalyzerRuntimeType(bindings, scope, generic.TypeArguments[index], out argument)
                if !argumentFound || argument == null {
                    return false
                }
                arguments[index] = argument
                index += 1
            }
            try {
                runtimeType = definition.MakeGenericType(arguments)
                return runtimeType != null
            } catch failure: ArgumentException {
                runtimeType = null
                return false
            }
        }
        return TryResolveContextualParameterType(bindings, typeInfo, out runtimeType)
    }

    static func TryGetArgumentTypes(nodes: ColumnarNodeTable, source: string, callNode: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, depth: int, allowPrimitiveBinary: bool, methodBodySchema: bool, argumentTypes: Type[], argumentFacts: ColumnarDirectCallArgumentFacts, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        nestedOwnership = ColumnarDirectCallOwnership.NotOwned
        if argumentFacts == null || argumentFacts.IsUnsuffixedIntegerLiteral.Length != argumentTypes.Length || argumentFacts.IsNegativeIntegerLiteral.Length != argumentTypes.Length || argumentFacts.IntegerLiteralValues.Length != argumentTypes.Length || argumentFacts.IsNullLiteral.Length != argumentTypes.Length {
            throw new InvalidOperationException("Direct-call argument syntax facts must match the argument type slots.")
        }

        analyzerBinding: AnalyzerInvocationBinding? = null
        analyzerBindingRead := false
        index := 0
        while index < argumentTypes.Length {

            // A `name:` wrapper is placement, not value: the row records the argument UNDERNEATH the
            // name, and the name itself is read once, by the binder that decides which slot this row
            // ends up in.
            argumentNode := ColumnarNamedArgumentBinder.ArgumentValueNode(nodes, nodes.Child(callNode, index + 1))
            argumentFacts.ArgumentNodes[index] = argumentNode
            argumentCandidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, argumentNode)

            // A LAMBDA THE ANALYZER HAS ALREADY CONVERTED IS AN ARGUMENT OF THAT DELEGATE TYPE. The
            // analyzer chose this call's overload with the lambda's body in hand, and the delegate it
            // converted the lambda to is the whole of that decision: with it the lambda is an ordinary
            // typed argument, so the overload scorers below select the same member, method type
            // inference closes `Func<TResult>` from `Func<int>` exactly as it would for a typed local,
            // and `AppendArgumentSlot` builds the closure against the selected parameter. The
            // contextual facts below remain for a call the analyzer recorded nothing for.
            if argumentCandidate >= 0 && ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(argumentCandidate)) && bindings.IteratorMoveNextEmitter != null {
                if !analyzerBindingRead {
                    analyzerBindingRead = true
                    TryGetAnalyzerInvocationBinding(nodes, source, callNode, bindings, out analyzerBinding)
                }
                convertedType := typeof(int)
                if TryResolveAnalyzerConvertedLambdaType(bindings, ColumnarBindingScopeFacts.Of(nodes), analyzerBinding, index, out convertedType) {
                    argumentTypes[index] = convertedType
                    index += 1
                    continue
                }
            }
            if argumentCandidate >= 0 && IsAsyncUnitLambda(nodes, argumentCandidate) {
                // A block-bodied async lambda with no value return has the natural delegate shape
                // Func<Task>. Carry that shape into ordinary overload resolution so an overload
                // pair such as Action / Func<Task> selects the task-returning member. The selected
                // parameter type is still used to emit the lambda below; this provisional type is
                // solely the argument's overload-resolution input.
                argumentTypes[index] = typeof(Func<Task>)
                index += 1
                continue
            }
            if argumentCandidate >= 0 && ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(argumentCandidate)) {
                if bindings.IteratorMoveNextEmitter == null {
                    return false
                }
                // A lambda has no standalone runtime type. Carry its syntax as a contextual
                // argument so overload scoring can consider delegate parameters; the selected
                // signature supplies the real type when AppendArgumentSlot emits the closure.
                argumentTypes[index] = typeof(Delegate)
                argumentFacts.IsContextualLambda[index] = true
                argumentFacts.ContextualLambdaParameterCounts[index] = nodes.ChildCount(argumentCandidate) - 1
                argumentFacts.ContextualLambdaParameterTypes[index] = ResolveContextualLambdaParameterTypes(nodes, source, argumentCandidate, bindings)
                argumentFacts.ContextualLambdaInvocationArities[index] = ResolveContextualLambdaInvocationArities(nodes, source, argumentCandidate)
                if !ColumnarLambdaNodeFacts.IsAsyncLambda(nodes.Kind(argumentCandidate)) {
                    lambdaBody := nodes.Child(argumentCandidate, nodes.ChildCount(argumentCandidate) - 1)
                    if nodes.Kind(lambdaBody) == ColumnarStatementNodeKind.BlockStatement {
                        argumentFacts.ContextualLambdaReturnsVoid[index] = !ContainsValueReturnOutsideNestedLambdas(nodes, lambdaBody, 0)
                    } else if bindings.IteratorMoveNextEmitter != null {
                        lambdaReturnType := typeof(int)
                        scope := bindings.IteratorMoveNextEmitter.Context.RequiredScope()
                        if scope.TryDiscoverExpressionType(nodes, source, lambdaBody, out lambdaReturnType) {
                            argumentFacts.ContextualLambdaReturnsVoid[index] = IsVoidType(lambdaReturnType)
                            // Only a lambda with no parameters of its own: its body reads nothing but
                            // the enclosing scope, which is the scope that typed it.
                            if !IsVoidType(lambdaReturnType) && argumentFacts.ContextualLambdaParameterCounts[index] == 0 {
                                argumentFacts.ContextualLambdaReturnTypes[index] = lambdaReturnType
                            }
                        }
                    }
                }
                index += 1
                continue
            }
            if argumentCandidate >= 0 && nodes.Kind(argumentCandidate) == ColumnarExpressionNodeKind.NullLiteralExpression {
                argumentTypes[index] = typeof(object)
                argumentFacts.IsNullLiteral[index] = true
                index += 1
                continue
            }

            contextualUnionBase: Type? = null
            if ColumnarConstructionPlanner.TryGetContextualGenericUnionCaseBase(nodes, source, argumentNode, bindings, out contextualUnionBase) {
                argumentTypes[index] = typeof(object)
                argumentFacts.IsContextualGenericUnionConstruction[index] = true
                argumentFacts.ContextualGenericUnionBases[index] = contextualUnionBase
                index += 1
                continue
            }

            byRefTarget := ByRefArgumentTarget(nodes, source, argumentNode)
            if byRefTarget >= 0 {
                byRefStorageType := typeof(int)
                if !ColumnarBoundIdentifierPlanner.TryGetByRefTargetType(nodes, source, byRefTarget, bindings, out byRefStorageType) || IsVoidType(byRefStorageType) {
                    return false
                }

                argumentTypes[index] = byRefStorageType
                argumentFacts.IsByRefArgument[index] = true
                argumentFacts.IsInArgument[index] = IsInArgumentNode(nodes, source, argumentNode)
                argumentFacts.IsOutArgument[index] = IsOutArgumentNode(nodes, source, argumentNode)
                index += 1
                continue
            }

            valueTypeNode := argumentNode
            if nodes.Kind(argumentNode) == ColumnarExpressionNodeKind.SpreadArgumentExpression && nodes.ChildCount(argumentNode) == 1 {
                valueTypeNode = nodes.Child(argumentNode, 0)
            }
            argumentType := typeof(int)
            if !TryGetPlannableValueType(nodes, source, valueTypeNode, bindings, handles, depth + 1, allowPrimitiveBinary, methodBodySchema, out argumentType, out nestedOwnership) || IsVoidType(argumentType) {
                return false
            }

            argumentTypes[index] = argumentType
            literalValue := 0L
            literalNegative := false
            if argumentType == typeof(int) && TryGetTargetTypedIntegerArgumentValue(nodes, source, argumentNode, out literalValue, out literalNegative) {
                argumentFacts.IsUnsuffixedIntegerLiteral[index] = true
                argumentFacts.IsNegativeIntegerLiteral[index] = literalNegative
                argumentFacts.IntegerLiteralValues[index] = literalValue
            }

            minimumElement := 0L
            maximumElement := 0L
            if TryGetIntegerConstantArrayLiteralRange(nodes, source, argumentNode, out minimumElement, out maximumElement) {
                argumentFacts.IsIntegerConstantArrayLiteral[index] = true
                argumentFacts.ArrayLiteralMinimumValues[index] = minimumElement
                argumentFacts.ArrayLiteralMaximumValues[index] = maximumElement
            }

            index += 1
        }

        return true
    }

    // THE NAME UNDER A `ref x` / `out x` ARGUMENT, or -1 when the argument is not one.
    //
    // Kind 54 is the argument-modifier node: the keyword lives in its value span and it has exactly
    // one child, the storage being passed. `ref`, `out` and `in` all identify the same storage shape;
    // their applicability is carried separately to the shared ref-kind compatibility rule.
    static func ByRefArgumentTarget(nodes: ColumnarNodeTable, source: string, argumentNode: int): int {
        targetNode := -1
        modifierKind := 0
        if ColumnarByRefCallArgumentFacts.TryGetAddressableArgumentTarget(nodes, source, argumentNode, out targetNode, out modifierKind) && modifierKind != 0 {
            return targetNode
        }

        return -1
    }

    // Whether the modifier word on a by-reference argument is `in`. Direction is kept separately from
    // the storage target and is interpreted with the selected parameter by the shared rule.
    static func IsInArgumentNode(nodes: ColumnarNodeTable, source: string, argumentNode: int): bool {
        targetNode := -1
        modifierKind := 0
        return ColumnarByRefCallArgumentFacts.TryGetAddressableArgumentTarget(nodes, source, argumentNode, out targetNode, out modifierKind) && modifierKind == 5
    }

    static func IsOutArgumentNode(nodes: ColumnarNodeTable, source: string, argumentNode: int): bool {
        targetNode := -1
        modifierKind := 0
        return ColumnarByRefCallArgumentFacts.TryGetAddressableArgumentTarget(nodes, source, argumentNode, out targetNode, out modifierKind) && modifierKind == 2
    }

    static func TryGetTargetTypedIntegerArgumentValue(nodes: ColumnarNodeTable, source: string, node: int, out value: long, out isNegative: bool): bool {
        value = 0
        isNegative = false
        candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if candidate < 0 {
            return false
        }

        if nodes.Kind(candidate) == ColumnarExpressionNodeKind.UnaryExpression {
            if nodes.ChildCount(candidate) != 1 || nodes.Text(source, candidate) != "-" {
                return false
            }

            isNegative = true
            candidate = nodes.Child(candidate, 0)
            if candidate < 0 {
                return false
            }
        }

        magnitude := 0
        if nodes.Kind(candidate) != ColumnarExpressionNodeKind.IntLiteralExpression || nodes.ChildCount(candidate) != 0 || !ColumnarScalarLiteralPlanner.TryGetTargetTypedIntegerMagnitude(nodes.Text(source, candidate), out magnitude) {
            return false
        }

        value = isNegative ? -(long)magnitude : (long)magnitude
        return true
    }

    // THE WIDEST CONSTANTS AN ARRAY LITERAL WROTE, IN EACH DIRECTION, or false when the argument is not
    // an array literal of integer constants at all.
    //
    // The literal's ELEMENTS are what decide whether it fits a `byte[]` parameter, and the resolver that
    // asks is deliberately node-free — so the two endpoints travel with the argument facts instead. An
    // EMPTY literal answers false: it has no constant to carry, so its ordinary inferred type is the
    // whole answer, and claiming otherwise would make `[]` adopt every array parameter in the set at once.
    static func TryGetIntegerConstantArrayLiteralRange(nodes: ColumnarNodeTable, source: string, argumentNode: int, out minimumValue: long, out maximumValue: long): bool {
        minimumValue = 0L
        maximumValue = 0L
        literal := ColumnarPlannerSupport.UnwrapParentheses(nodes, argumentNode)
        if literal < 0 || nodes.Kind(literal) != ColumnarExpressionNodeKind.ArrayLiteralExpression {
            return false
        }

        elementCount := nodes.ChildCount(literal)
        if elementCount == 0 {
            return false
        }

        elementIndex := 0
        while elementIndex < elementCount {
            elementValue := 0L
            elementNegative := false
            if !TryGetTargetTypedIntegerArgumentValue(nodes, source, nodes.Child(literal, elementIndex), out elementValue, out elementNegative) {
                return false
            }

            if elementIndex == 0 || elementValue < minimumValue {
                minimumValue = elementValue
            }

            if elementIndex == 0 || elementValue > maximumValue {
                maximumValue = elementValue
            }

            elementIndex += 1
        }

        return true
    }

    // ⚠ THE SCRATCH TYPES A VALUE IN THE FRAME IT WILL BE APPENDED INTO, NOT AT A PLAN ROOT (015-B9).
    //
    // `enclosingNode` is the node whose fragment this value will be appended UNDER — the call that owns
    // the argument list or the receiver, the `new`/array literal that owns an element or a length — and the
    // scratch opens that node's own fragment before the value is planned. That
    // is not decoration: `ColumnarRangeIndexPlanner`'s value dispatcher decides one thing from the sign
    // of the parent fragment, `allowOrdinaryIntIndex = parentFragment >= 0`, and the rule it feeds is
    // about plan ROOTS ("an ordinary `arr[0]` at a root belongs to the host, because the facade only owns
    // an index root whose selector may produce Index/Range"). An argument is never a root — `AppendArguments`
    // always appends it under the call's fragment — so a scratch that planned it at `-1` asked about a
    // position the value can never occupy and refused `f(arr[0])` at the TYPE step while the APPEND step
    // admitted it. The two sides now ask the same question. `015-B8` measured the old refusal from the
    // outside as "the owner declines an index access in argument position"; there was never such a rule.
    //
    // THE ANSWER IS MEMOIZED PER BINDING SET. A receiver is typed here and then appended for real by
    // its call, and both the scratch append below and the real one type the receiver's OWN receiver
    // through this function again — so a call chain or a nested call `f(f(f(x)))` re-ran the scratch
    // of every inner link once per enclosing link, doubling compile time per link (#438). The scratch
    // is a pure function of the node and the inputs `ValueTypeDiscoveryKey` lists, so a repeated
    // question takes the recorded answer. In a state machine, discovery uses await placeholders
    // and does not reserve spill fields or emit suspensions; the memo is scoped to that machine.
    static func TryGetPlannableValueType(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, depth: int, allowPrimitiveBinary: bool, methodBodySchema: bool, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        if nodes == null || bindings == null {
            return TryGetPlannableValueTypeUncached(nodes, source, node, bindings, handles, depth, allowPrimitiveBinary, methodBodySchema, out resultType, out nestedOwnership)
        }

        bindings.ScopePlanningMemos(nodes, source)
        key := ValueTypeDiscoveryKey(bindings, node, depth, allowPrimitiveBinary, methodBodySchema)
        memo := bindings.ValueTypeDiscoveryMemo
        let cached: ColumnarValueTypeDiscovery? = null
        if memo.TryGetValue(key, out cached) && cached != null {
            resultType = cached.ResultType
            nestedOwnership = cached.Ownership
            return cached.Planned
        }

        revision := nodes.ChildRevision
        planned := TryGetPlannableValueTypeUncached(nodes, source, node, bindings, handles, depth, allowPrimitiveBinary, methodBodySchema, out resultType, out nestedOwnership)
        if nodes.ChildRevision != revision {
            return planned
        }
        // Only an answer the plain scratch produced may stand in for the subtree inside another
        // scratch: a branch-merge types through its own owner's scratch, whose schema rules differ.
        standsIn := planned && resultType != null && !IsVoidType(resultType) && !resultType.IsByRef && !ColumnarConditionalPlanner.IsBranchMergeValue(nodes, source, node)
        memo[key] = new ColumnarValueTypeDiscovery(planned, resultType, nestedOwnership, standsIn)
        return planned
    }

    // THE ANSWER ALREADY RECORDED for a nested value a type-discovery scratch is about to append, when
    // the scratch's own planning of that node has been asked under the same inputs. The scratch then
    // loads a typed stand-in instead of re-appending the subtree (`ColumnarCodePlan.AppendTypedStandIn`):
    // the recorded answer is what appending it in a nested-value frame produced, so the enclosing value
    // is typed exactly as before, once per node instead of once per enclosing level.
    static func TryGetDiscoveredValueType(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, depth: int, allowPrimitiveBinary: bool, methodBodySchema: bool, out discovered: ColumnarValueTypeDiscovery?): bool {
        discovered = null
        if bindings == null {
            return false
        }
        bindings.ScopePlanningMemos(nodes, source)
        let cached: ColumnarValueTypeDiscovery? = null
        if !bindings.ValueTypeDiscoveryMemo.TryGetValue(ValueTypeDiscoveryKey(bindings, node, depth, allowPrimitiveBinary, methodBodySchema), out cached) || cached == null || !cached.StandsIn {
            return false
        }
        discovered = cached
        return true
    }

    // Every input the type-discovery scratch reads that can differ between two questions about the
    // same node under one binding set: the depth budget the node is typed at, the two dispatch flags,
    // the checked context, and how many plan locals the method-body driver has published so far (the
    // scratch mirrors them).
    static func ValueTypeDiscoveryKey(bindings: ColumnarFragmentBindings, node: int, depth: int, allowPrimitiveBinary: bool, methodBodySchema: bool): string {
        flags := 0
        if allowPrimitiveBinary {
            flags = flags + 1
        }
        if methodBodySchema {
            flags = flags + 2
        }
        if bindings.OverflowCheckingEnabled {
            flags = flags + 4
        }
        return node.ToString() + ":" + depth.ToString() + ":" + flags.ToString() + ":" + bindings.PlanLocals.Count.ToString()
    }

    static func TryGetPlannableValueTypeUncached(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, depth: int, allowPrimitiveBinary: bool, methodBodySchema: bool, out resultType: Type, out nestedOwnership: ColumnarDirectCallOwnership): bool {
        resultType = typeof(int)
        nestedOwnership = ColumnarDirectCallOwnership.NotOwned
        if bindings != null && bindings.IteratorMoveNextEmitter != null && nodes != null && node >= 0 && node < nodes.Kinds.Length && nodes.Kind(node) == ColumnarExpressionNodeKind.StringLiteralExpression {
            literal := ""
            parts := new List<ColumnarInterpolationPart>()
            holeNodes := new ColumnarNodeTable[](0)
            holeSources := new string[](0)
            holeRoots := new int[](0)
            if ColumnarIteratorPlanner.TryParseInterpolatedExpression(nodes, source, node, out literal, out parts, out holeNodes, out holeSources, out holeRoots) {
                // Interpolation is always a string. Type discovery must not lower its holes into a
                // schema-v3 scratch; the live async expression planner emits them in source order.
                resultType = typeof(string)
                return true
            }
        }

        syntaxAdmitted := IsAdmittedValueSyntaxWith(nodes, source, node, depth, bindings != null && bindings.IteratorMoveNextEmitter != null)
        if allowPrimitiveBinary && !syntaxAdmitted {
            syntaxAdmitted = ColumnarPrimitiveBinaryPlanner.IsAdmittedSyntax(nodes, source, node, depth, bindings)
        }
        if allowPrimitiveBinary && !syntaxAdmitted && ColumnarConstructionPlanner.MayPlanRoot(nodes, node) {
            syntaxAdmitted = ColumnarConstructionPlanner.IsAdmittedConstructionValueSyntax(nodes, source, node, bindings, handles, depth)
        }
        if !syntaxAdmitted {
            return false
        }

        // A BRANCH-MERGE TYPES THROUGH ITS OWN OWNER'S METHOD-BODY SCRATCH, not through the schema-v3
        // one below: the reference arm of `??` appends `pop`, a method-body opcode a v3 plan THROWS on
        // rather than declining. See `ColumnarConditionalPlanner.TryGetBranchMergeValueType`.
        // ⚠ THE SCRATCH TAKES THE DESTINATION'S SCHEMA, and that is not decoration either. The
        // reference arm of `??` needs `pop`, which only a METHOD-BODY plan admits — so a v4 scratch in
        // front of a schema-v3 destination would TYPE a `list.Add(name ?? "d")` the append step then
        // declines, and a type/append disagreement in the call owner is a TERMINAL decline rather than
        // the legacy fall-back the shape deserves. `DhWriteCompanion`'s
        // `Directory.CreateDirectory(parent ?? directory)` is the shape that measured it.
        if ColumnarConditionalPlanner.IsBranchMergeValue(nodes, source, node) {
            return ColumnarConditionalPlanner.TryGetBranchMergeValueType(nodes, source, node, bindings, handles, methodBodySchema, out resultType)
        }

        // 015-B8 — THE ONE SCRATCH SITE A CLAIMED BODY ACTUALLY REACHES, MEASURED RATHER THAN ASSUMED.
        // Nine declaration-then-call probe shapes were built one at a time with the plan-local refusal
        // disabled and every scratch site tagged: EIGHT crashed and all eight crashed HERE — arguments,
        // receivers, external statics, nested calls, index and member receivers alike. The mirror is what
        // lets this scratch represent the enclosing body's slots while it types them.
        scratch := new ColumnarCodePlan()
        scratch.EnablePlanLocalMirror(bindings.PlanLocalMirrorTypes())
        scratch.EnableNestedValueFrame()
        // The argument type walk is speculative and has no state-machine frame of its own. Await
        // there only to learn the result type; the live append below performs the suspension once
        // the call has been selected.
        scratch.IteratorTypeDiscovery = true
        valuePlanned := false
        requiresMethodBodyScratch := methodBodySchema && (ContainsAsExpression(nodes, node, 0) || ContainsMustExpression(nodes, node, 0))
        if requiresMethodBodyScratch {
            scratch.PrepareMethodBody()
            fragment := scratch.BeginFragment(-1, nodes.Kind(ColumnarPlannerSupport.UnwrapParentheses(nodes, node)), ColumnarPlannerSupport.UnwrapParentheses(nodes, node))
            valuePlanned = ColumnarRangeIndexPlanner.TryAppendConstructionValue(nodes, source, node, bindings, handles, scratch, fragment, depth, out resultType, out nestedOwnership)
            if valuePlanned {
                scratch.CompleteFragment(fragment, resultType)
                scratch.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
                scratch.CompleteMethodBody(resultType)
            }
        } else {
            scratch.PrepareV3()
            if allowPrimitiveBinary {
                valuePlanned = ColumnarRangeIndexPlanner.TryAppendConstructionValue(nodes, source, node, bindings, handles, scratch, -1, depth, out resultType, out nestedOwnership)
            } else {
                valuePlanned = ColumnarRangeIndexPlanner.TryAppendPlannableValue(nodes, source, node, bindings, handles, scratch, -1, depth, out resultType, out nestedOwnership)
            }
        }
        if !valuePlanned {
            return false
        }

        if !requiresMethodBodyScratch {
            scratch.CompleteV3(resultType)
        }
        ColumnarCodePlanExecutor.Validate(scratch)
        return true
    }

    static func ContainsAsExpression(nodes: ColumnarNodeTable, node: int, depth: int): bool {
        if nodes == null || node < 0 || node >= nodes.Kinds.Length || depth > NestingLimits.DescentCeiling {
            return false
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.AsExpression {
            return true
        }
        childIndex := 0
        while childIndex < nodes.ChildCount(node) {
            if ContainsAsExpression(nodes, nodes.Child(node, childIndex), depth + 1) {
                return true
            }
            childIndex += 1
        }
        return false
    }

    static func ContainsMustExpression(nodes: ColumnarNodeTable, node: int, depth: int): bool {
        if nodes == null || node < 0 || node >= nodes.Kinds.Length || depth > NestingLimits.DescentCeiling {
            return false
        }
        if nodes.Kind(node) == ColumnarExpressionNodeKind.MustExpression {
            return true
        }
        childIndex := 0
        while childIndex < nodes.ChildCount(node) {
            if ContainsMustExpression(nodes, nodes.Child(node, childIndex), depth + 1) {
                return true
            }
            childIndex += 1
        }
        return false
    }

    // THE GATE TAKES `source` BECAUSE THREE VALUE FORMS ARE SPELLED IN THE SOURCE TEXT, NOT IN THE KIND.
    // `a && b`, `a || b` and `a ?? b` are all node kind 12 — the operator TEXT is what separates them
    // from `a + b`, and it lives in the source span, so a gate with no `source` could not tell a
    // branch-merge from an arithmetic binary and refused all of them. The ternary (kind 13) needs no
    // text, but it belongs to the same owner and is admitted beside them.
    //
    // A LAMBDA ARGUMENT IS ADMITTED INSIDE A STATE-MACHINE BODY (`admitLambdaArguments`). There the
    // call owner is the only owner — no residual emitter follows it — and it types a lambda from the
    // analyzer's conversion and builds its closure on the machine, so a call that takes one is as
    // plannable as a value as it is as a statement: `Enumerable.Range(0, 3).Select(v => v + 1).Sum()`
    // and `await source.Where(x => x > 0).ToListAsync()` have such a call as a RECEIVER. In an
    // ordinary body the residual emitter still owns those calls, so the gate stays closed there.
    static func IsAdmittedValueSyntax(nodes: ColumnarNodeTable, source: string, node: int, depth: int): bool {
        return IsAdmittedValueSyntaxWith(nodes, source, node, depth, false)
    }

    static func IsAdmittedValueSyntaxWith(nodes: ColumnarNodeTable, source: string, node: int, depth: int, admitLambdaArguments: bool): bool {
        if depth > NestingLimits.DescentCeiling || node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        kind := nodes.Kind(node)
        // A ref/out wrapper is a value-expression child only when its target is a simple lexical
        // storage binding. The ordinary external-call owner performs the exact address and mode
        // checks later; admitting the wrapper here lets a nested external call preserve normal
        // left-to-right argument evaluation without opening source/sibling byref surfaces.
        if kind == ColumnarExpressionNodeKind.RefOutArgument {
            if nodes.ChildCount(node) != 1 {
                return false
            }
            target := ColumnarPlannerSupport.UnwrapParentheses(nodes, nodes.Child(node, 0))
            return target >= 0 && nodes.Kind(target) == ColumnarExpressionNodeKind.IdentifierExpression && nodes.ChildCount(target) == 0
        }

        // Await is admitted as nested value syntax so the recursive planner can preserve it while
        // describing argument evaluation. Async bodies route the expression through the shared
        // state-machine spill planner; a synchronous body is rejected earlier by NL353.
        if kind == ColumnarExpressionNodeKind.AwaitExpression {
            return nodes.ChildCount(node) == 1 && IsAdmittedValueSyntaxWith(nodes, source, nodes.Child(node, 0), depth + 1, admitLambdaArguments)
        }

        if kind == ColumnarExpressionNodeKind.ParenthesizedExpression {
            return nodes.ChildCount(node) == 1 && IsAdmittedValueSyntaxWith(nodes, source, nodes.Child(node, 0), depth + 1, admitLambdaArguments)
        }

        if kind == ColumnarExpressionNodeKind.MustExpression {
            return nodes.ChildCount(node) == 1 && IsAdmittedValueSyntaxWith(nodes, source, nodes.Child(node, 0), depth + 1, admitLambdaArguments)
        }

        // `checked(expr)` / `unchecked(expr)` is its one child under an overflow context; the value
        // dispatcher owns the flag flip, so the preflight only has to admit the child — which is
        // almost always arithmetic, hence the wider operand question.
        if kind == ColumnarExpressionNodeKind.CheckedContextExpression {
            return nodes.ChildCount(node) == 1 && IsAdmittedBranchOperandSyntax(nodes, source, nodes.Child(node, 0), depth + 1)
        }

        if kind == ColumnarExpressionNodeKind.NewExpression || kind == ColumnarExpressionNodeKind.ObjectInitializerExpression || kind == ColumnarExpressionNodeKind.ArrayLiteralExpression {
            return ColumnarConstructionPlanner.IsAdmittedValueSyntax(nodes, source, node, depth)
        }

        // A cast's first child is a TYPE subtree in the type-kernel encoding, so only the operand
        // participates in expression-syntax admission.
        if kind == ColumnarExpressionNodeKind.CastExpression {
            return nodes.ChildCount(node) == 2 && IsAdmittedValueSyntaxWith(nodes, source, nodes.Child(node, 1), depth + 1, admitLambdaArguments)
        }

        // A safe cast's right child is a type, not an operand. The type-test planner resolves and
        // validates that target when it appends the value; admitting its value child here lets an
        // `as` expression participate in a containing equality such as `candidate as Error != null`.
        if kind == ColumnarExpressionNodeKind.AsExpression {
            return nodes.ChildCount(node) == 2 && IsAdmittedValueSyntaxWith(nodes, source, nodes.Child(node, 0), depth + 1, admitLambdaArguments)
        }

        if kind == ColumnarExpressionNodeKind.IntLiteralExpression || kind == ColumnarExpressionNodeKind.FloatLiteralExpression || kind == ColumnarExpressionNodeKind.CharLiteralExpression || kind == ColumnarExpressionNodeKind.StringLiteralExpression || kind == ColumnarExpressionNodeKind.BoolLiteralExpression || kind == ColumnarExpressionNodeKind.NullLiteralExpression || kind == ColumnarExpressionNodeKind.IdentifierExpression || kind == ColumnarExpressionNodeKind.BaseMemberExpression || kind == ColumnarExpressionNodeKind.NameOfExpression || kind == ColumnarExpressionNodeKind.TypeOfExpression || kind == ColumnarExpressionNodeKind.ThisExpression || kind == ColumnarExpressionNodeKind.RangeExpression || kind == ColumnarExpressionNodeKind.IndexAccessExpression || kind == ColumnarExpressionNodeKind.UnaryExpression || kind == ColumnarExpressionNodeKind.MemberAccessExpression {
            return true
        }

        // THE BRANCH-MERGE VALUE FORMS — the ternary and the short-circuit/null-coalescing binaries.
        // `ColumnarRangeIndexPlanner`'s value dispatcher has owned all three in every value position
        // since the conditional planner landed, but this gate — the ONE syntax preflight the call
        // owner's argument and receiver typing runs first — never admitted them, so `list.Add(flag ?
        // "a" : "b")` was refused before the dispatcher was ever asked. In an ordinary body the refusal
        // was invisible (the call fell back to the legacy emitter arm, which has its own kind-13
        // lowering); inside a `func*` there IS no legacy arm, so the same argument declined the whole
        // generator at `emit.iterator.unsupported-shape`. Admitting them here is what makes the
        // plan-side conditional owner serve call arguments too.
        //
        // A `throw` arm is deliberately NOT admitted: the type step below plans the value into a
        // schema-v3 scratch, and `ColumnarThrowExpressionPlanner.TryAppendThrow` requires a METHOD-BODY
        // schema, so a throw arm would be admitted here only to decline one step later.
        if ColumnarConditionalPlanner.IsBranchMergeValue(nodes, source, node) {
            operandIndex := 0
            while operandIndex < nodes.ChildCount(node) {
                if !IsAdmittedBranchOperandSyntax(nodes, source, nodes.Child(node, operandIndex), depth + 1) {
                    return false
                }

                operandIndex += 1
            }

            return true
        }

        if kind != ColumnarExpressionNodeKind.CallExpression || nodes.ChildCount(node) < 1 {
            return false
        }

        callee := ColumnarPlannerSupport.UnwrapParentheses(nodes, nodes.Child(node, 0))
        if callee < 0 {
            return false
        }
        calleeKind := nodes.Kind(callee)
        if calleeKind != ColumnarExpressionNodeKind.IdentifierExpression && calleeKind != ColumnarExpressionNodeKind.MemberAccessExpression && calleeKind != ColumnarExpressionNodeKind.BaseMemberExpression && calleeKind != ColumnarExpressionNodeKind.GenericCallee {
            return false
        }
        if calleeKind == ColumnarExpressionNodeKind.GenericCallee && ColumnarGenericCalleeFacts.ReceiverNode(nodes, callee) < 0 {
            return false
        }

        index := 1
        while index < nodes.ChildCount(node) {

            // A `name:` wrapper is placement rather than value syntax: what has to be admitted is the
            // argument underneath the name.
            argumentValue := ColumnarNamedArgumentBinder.ArgumentValueNode(nodes, nodes.Child(node, index))
            lambdaArgument := ColumnarPlannerSupport.UnwrapParentheses(nodes, argumentValue)
            admittedLambda := admitLambdaArguments && lambdaArgument >= 0 && ColumnarLambdaNodeFacts.IsLambda(nodes.Kind(lambdaArgument))
            if !admittedLambda && !IsAdmittedValueSyntaxWith(nodes, source, argumentValue, depth + 1, admitLambdaArguments) {
                return false
            }

            index += 1
        }

        return true
    }

    // AN OPERAND OF A BRANCH-MERGE IS ALWAYS A CONSTRUCTION VALUE, so its admission is the wider one.
    // `ColumnarConditionalPlanner`'s three arms — the ternary's condition and both arms, the
    // short-circuit operands, the `??` left and fallback — every one of them appends through
    // `ColumnarRangeIndexPlanner.TryAppendConstructionValue`, which is the `allowPrimitiveBinary = true`
    // surface. A gate that asked only the narrow question would refuse `flag && count > 0 ? a : b`
    // at the preflight while the append step would have planned it, so the two ask the same question.
    static func IsAdmittedBranchOperandSyntax(nodes: ColumnarNodeTable, source: string, node: int, depth: int): bool {
        if IsAdmittedValueSyntax(nodes, source, node, depth) {
            return true
        }

        return source != null && ColumnarPrimitiveBinaryPlanner.IsAdmittedSyntax(nodes, source, node, depth)
    }

    // Excluded declarations belong to later call owners only when the declaration set selected
    // by source hiding can bind this invocation's arity. A same-named generic or by-ref method at
    // another fixed arity must not fence an ordinary call, while params and varargs retain their
    // expanded arity. The resolver owns each declaration's excluded-shape classification; this
    // planner only follows the same hierarchy tier order used for source method selection.
    static func HasExcludedInstanceOwnerAtArity(root: ColumnarStructDef, receiverType: Type, memberName: string, argumentCount: int): bool {
        if !ColumnarSourceDirectCallResolver.HasExcludedInstanceDeclaration(root, memberName) {
            return false
        }

        hasExcluded := false
        if IsClosedSourceType(root, receiverType) {
            return TryClassifyLocalExcludedInstanceOwner(root, memberName, argumentCount, out hasExcluded) && hasExcluded
        }

        return TryClassifyExcludedInstanceOwner(root, memberName, argumentCount, out hasExcluded) && hasExcluded
    }

    static func TryClassifyExcludedInstanceOwner(current: ColumnarStructDef, memberName: string, argumentCount: int, out hasExcluded: bool): bool {
        if TryClassifyLocalExcludedInstanceOwner(current, memberName, argumentCount, out hasExcluded) {
            return true
        }

        if current.IsInterface {
            for interfaceBase2 in current.InterfaceBases {
                if TryClassifyExcludedInstanceOwner(interfaceBase2, memberName, argumentCount, out hasExcluded) {
                    return true
                }
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return TryClassifyExcludedInstanceOwner(baseDefinition, memberName, argumentCount, out hasExcluded)
        }

        hasExcluded = false
        return false
    }

    static func TryClassifyLocalExcludedInstanceOwner(current: ColumnarStructDef, memberName: string, argumentCount: int, out hasExcluded: bool): bool {
        hasExcluded = false
        overloads := new List<ColumnarInstanceMethodDef>()
        if !current.MethodOverloads.TryGetValue(memberName, out overloads) {
            return false
        }

        if overloads == null {
            throw new InvalidOperationException("Source instance-method overload facts cannot be null.")
        }

        hasRawArity := false
        for candidate in overloads {
            if candidate.ParamTypes.Length == argumentCount {
                hasRawArity = true
            }

            if ColumnarSourceDirectCallResolver.ExcludedInstanceDefinitionCanOwnArity(candidate, argumentCount) {
                hasExcluded = true
            }
        }

        return hasRawArity || hasExcluded
    }

    static func HasExcludedStaticOwnerAtArity(root: ColumnarStructDef, memberName: string, argumentCount: int): bool {
        if !ColumnarSourceDirectCallResolver.HasExcludedStaticDeclaration(root, memberName) {
            return false
        }

        hasExcluded := false
        return TryClassifyExcludedStaticOwner(root, memberName, argumentCount, out hasExcluded) && hasExcluded
    }

    static func TryClassifyExcludedStaticOwner(current: ColumnarStructDef, memberName: string, argumentCount: int, out hasExcluded: bool): bool {
        hasExcluded = false
        overloads := new List<ColumnarStaticMethodDef>()
        if current.StaticMethods.TryGetValue(memberName, out overloads) {
            if overloads == null {
                throw new InvalidOperationException("Source static-method overload facts cannot be null.")
            }

            hasRawArity := false
            for candidate in overloads {
                if candidate.ParamTypes.Length == argumentCount {
                    hasRawArity = true
                }

                if ColumnarSourceDirectCallResolver.ExcludedStaticDefinitionCanOwnArity(candidate, argumentCount) {
                    hasExcluded = true
                }
            }

            if hasRawArity || hasExcluded {
                return true
            }
        }

        baseDefinition := current.BaseDef
        if baseDefinition != null {
            return TryClassifyExcludedStaticOwner(baseDefinition, memberName, argumentCount, out hasExcluded)
        }

        return false
    }

    static func IsClosedSourceType(definition: ColumnarStructDef, receiverType: Type): bool {
        definitionType: Type = definition.Builder
        return definitionType != receiverType && receiverType.IsGenericType && !receiverType.IsGenericTypeDefinition && receiverType.GetGenericTypeDefinition() == definitionType
    }

    static func FindExactSourceOwner(ownerName: string, sourceDefinitions: System.Collections.Generic.IEnumerable<ColumnarStructDef>): ColumnarStructDef? {
        selected: ColumnarStructDef? = null
        for candidate in sourceDefinitions {
            if candidate == null || candidate.DeclaredTypeName == null {
                throw new InvalidOperationException("Direct-call source owner facts cannot be null.")
            }

            declaredName := candidate.DeclaredTypeName
            if declaredName == ownerName {
                if selected != null && selected != candidate {
                    throw new InvalidOperationException("One exact direct-call source owner cannot map to two definitions.")
                }

                selected = candidate
            }
        }

        return selected
    }

    static func TypeNames(types: Type[]): string[] {
        result := new string[](types.Length)
        index := 0
        while index < types.Length {
            result[index] = types[index].FullName ?? types[index].Name
            index += 1
        }

        return result
    }

    static func ContainsName(values: string[], name: string): bool {
        for value in values {
            if value == name {
                return true
            }
        }

        return false
    }

    // `void` is never a constructed generic, and a constructed generic over a source type builds its
    // whole name on every `FullName` read, so that shape is answered before the name is asked for.
    static func IsVoidType(valueType: Type): bool {
        return valueType != null && !valueType.IsConstructedGenericType && valueType.FullName == "System.Void"
    }

    static func ValidateInputs(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan) {
        ColumnarPlannerSupport.RequirePresent(nodes != null && source != null && bindings != null && plan != null, "Direct-call planning inputs cannot be null.")
        ColumnarPlannerSupport.RequireNodeInRange(nodes, node, "Direct-call planning received an invalid root node index.")
    }
}
