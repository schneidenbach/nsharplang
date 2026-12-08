namespace NSharpLang.Compiler.Columnar

import System
import System.Reflection
import System.Reflection.Emit


// A declared indexer can be selected while its owner is still a TypeBuilder. The CLR signature
// types for a closed receiver come from substituting the receiver's arguments into the declaration.
class ColumnarSourceIndexerAccess {
    Owner: Type
    IndexType: Type
    ValueType: Type
    Getter: MethodInfo
    Setter: MethodInfo?

    constructor(owner: Type, indexType: Type, valueType: Type, getter: MethodInfo, setter: MethodInfo?) {
        Owner = owner
        IndexType = indexType
        ValueType = valueType
        Getter = getter
        Setter = setter
    }

    static func Select(receiverType: Type, bindings: ColumnarFragmentBindings): ColumnarSourceIndexerAccess? {
        definition: ColumnarStructDef? = null
        if !ColumnarSourceDefinitionResolver.TryResolveStruct(receiverType, bindings.SourceTypeDefinitions, out definition) || definition == null {
            return null
        }
        declared := definition.Indexer
        if declared == null {
            return null
        }
        indexType := declared.IndexParameterTypes[0]
        valueType := declared.PropertyType
        getter: MethodInfo = declared.Getter
        setter: MethodInfo? = declared.Setter
        if ColumnarTypeOfPlanner.IsClosedSourceGeneric(receiverType) {
            arguments := receiverType.GetGenericArguments()
            indexType = ColumnarRuntimeInstanceMemberResolver.SubstituteClosedTypeArguments(indexType, arguments)
            valueType = ColumnarRuntimeInstanceMemberResolver.SubstituteClosedTypeArguments(valueType, arguments)
            getter = TypeBuilder.GetMethod(receiverType, declared.Getter)
            if declared.Setter != null {
                setter = TypeBuilder.GetMethod(receiverType, declared.Setter)
            }
        }
        return new ColumnarSourceIndexerAccess(receiverType, indexType, valueType, getter, setter)
    }
}

// THE WRITE TWIN OF THE MEMBER AND INDEX READS, AS CODE-PLAN ROWS.
//
// `receiver.Member = value` and `receiver[index] = value` are the same question the READ owners
// already answer — which member does this name select on this receiver, which `set_Item` does this
// index list select — asked once more with the value flowing the other way. This owner asks exactly
// those owners (`ColumnarInstanceMemberPlanner.TrySelect` for a member,
// `ColumnarOrdinaryRuntimeDirectCallResolver` for an indexer) and stores the value through the ONE
// target-typed value door, so a write behaves precisely like the call it is: a store into the field
// the read would have loaded, a `set_X` paired with the `get_X` the read selected, a `set_Item` taken
// from the same overload set, with the conversion a call argument at that type would take.
//
// What it refuses is what a store cannot mean. A VALUE-TYPE receiver reached as a value (a call
// result, a property read, an element of a `List<T>`) is a COPY, so writing through it would compile
// to a store nothing can observe; a read-only field and a property with no setter are refused for the
// same reason. Declining is the honest answer to all three.
class ColumnarStoreTargetPlanner {

    // The two target shapes this owner claims. An identifier target is a plain binding and belongs to
    // whoever owns that binding's storage; nothing else is an assignment target at all.
    static func ClaimsTarget(nodes: ColumnarNodeTable, node: int): bool {
        if nodes == null || node < 0 || node >= nodes.Kinds.Length {
            return false
        }

        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.MemberAccessExpression {
            return nodes.ChildCount(node) == 1
        }
        return kind == ColumnarExpressionNodeKind.IndexAccessExpression && nodes.ChildCount(node) == 2
    }

    // `<target> = <value>`. Rows are appended in source order — receiver, then index, then value —
    // which is both the evaluation order the language promises and the order the read path uses. A
    // decline rolls the plan back, so a caller never sees half a store.
    static func TryAppendStore(nodes: ColumnarNodeTable, source: string, targetNode: int, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out declineReason: string): bool {
        declineReason = "the assignment target is not a member or an indexer"
        if nodes == null || source == null || bindings == null || plan == null || !ClaimsTarget(nodes, targetNode) {
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        stored := false
        if nodes.Kind(targetNode) == ColumnarExpressionNodeKind.MemberAccessExpression {
            stored = TryAppendMemberStore(nodes, source, targetNode, valueNode, bindings, plan, out declineReason)
        } else {
            stored = TryAppendIndexStore(nodes, source, targetNode, valueNode, bindings, plan, out declineReason)
        }
        if !stored {
            plan.Rollback(checkpoint)
        }
        return stored
    }

    // `<target> op= <value>`, and `<target>++` / `<target>--` (a `valueNode` below zero steps by one).
    // The receiver and the index are evaluated ONCE, as C# does: a member target duplicates its
    // receiver (an address for struct storage, a reference otherwise), and an indexed target parks the
    // receiver and the index in plan locals and reads them twice. The current value is read through
    // the same member or `get_Item` a read selects, combined by the compound operator owner, and
    // written back through the same field, setter or `set_Item` a plain store uses.
    //
    // A value that AWAITS cannot use the duplicated receiver, which would sit on the evaluation stack
    // across the suspension: a member target spills instead (`TryAppendAwaitingCompoundMemberStore`),
    // and an indexed target is refused.
    static func TryAppendCompoundStore(nodes: ColumnarNodeTable, source: string, targetNode: int, operatorText: string, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out declineReason: string): bool {
        declineReason = "the compound assignment target is not a member or an indexer"
        if nodes == null || source == null || bindings == null || plan == null || !ClaimsTarget(nodes, targetNode) {
            return false
        }
        awaitsValue := valueNode >= 0 && ContainsAwait(nodes, valueNode)
        if awaitsValue && nodes.Kind(targetNode) != ColumnarExpressionNodeKind.MemberAccessExpression {
            declineReason = "a compound assignment to an indexer cannot await its value; compute the value into a local first"
            return false
        }

        checkpoint := plan.CreateCheckpoint()
        stored := false
        if awaitsValue {
            stored = TryAppendAwaitingCompoundMemberStore(nodes, source, targetNode, operatorText, valueNode, bindings, plan, out declineReason)
        } else if nodes.Kind(targetNode) == ColumnarExpressionNodeKind.MemberAccessExpression {
            stored = TryAppendCompoundMemberStore(nodes, source, targetNode, operatorText, valueNode, bindings, plan, out declineReason)
        } else {
            stored = TryAppendCompoundIndexStore(nodes, source, targetNode, operatorText, valueNode, bindings, plan, out declineReason)
        }
        if !stored {
            plan.Rollback(checkpoint)
        }
        return stored
    }

    // The right operand and the operator: the written value at the target's type, or the one a step
    // adds, then the compound operator owner, whose result must be the target's own type.
    static func TryAppendCompoundTail(nodes: ColumnarNodeTable, source: string, operatorText: string, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, targetType: Type, out declineReason: string): bool {
        declineReason = ""
        if valueNode < 0 {
            if targetType == typeof(long) || targetType == typeof(ulong) {
                plan.AppendInt64Instruction(ColumnarCodePlanContract.LdcI8(), plan.AddInt64((long)1))
            } else if targetType == typeof(int) || targetType == typeof(uint) {
                plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(1))
            } else {
                declineReason = "a step of a '" + targetType.Name + "' member or element is not yet lowered"
                return false
            }
        } else if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, targetType, out declineReason) {
            return false
        }
        resultType := typeof(int)
        if !ColumnarPrimitiveBinaryPlanner.TryAppendCompoundOperator(operatorText, targetType, bindings, plan, out resultType) || resultType != targetType {
            declineReason = "a compound assignment of '" + targetType.Name + "' with '" + operatorText + "=' is not yet lowered"
            return false
        }
        return true
    }

    static func TryAppendCompoundMemberStore(nodes: ColumnarNodeTable, source: string, targetNode: int, operatorText: string, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out declineReason: string): bool {
        declineReason = ""
        memberName := nodes.Text(source, targetNode)
        receiverNode := nodes.Child(targetNode, 0)
        if ColumnarSourceStaticMemberPlanner.MayPlanRoot(nodes, source, targetNode, bindings) {
            declineReason = "a compound assignment to the static member '" + memberName + "' is not yet lowered; write the plain form"
            return false
        }

        receiverType := typeof(int)
        if !TryDiscoverType(nodes, source, receiverNode, bindings, out receiverType) {
            declineReason = "the assignment target's receiver could not be planned"
            return false
        }
        receiverIsAddress := receiverType.IsValueType && !receiverType.IsGenericParameter && IsAddressableReceiver(nodes, source, receiverNode, bindings, receiverType)
        if !receiverIsAddress && !IsObservableWriteReceiver(receiverType) {
            declineReason = "a write through a '" + receiverType.Name + "' value would be lost; only a reference receiver or a struct variable can be assigned through"
            return false
        }

        selection := ColumnarInstanceMemberPlanner.EmptySelection()
        if !ColumnarInstanceMemberPlanner.TrySelect(receiverType, memberName, bindings, out selection) {
            declineReason = "'" + receiverType.Name + "' has no member named '" + memberName + "' to assign"
            return false
        }
        field := selection.Field
        getter := selection.Getter
        setter: MethodInfo? = null
        if selection.Kind == ColumnarInstanceMemberKind.Field {
            if field == null || field.IsInitOnly || field.IsLiteral {
                declineReason = "'" + memberName + "' is read-only and cannot be assigned"
                return false
            }
        } else if selection.Kind == ColumnarInstanceMemberKind.Property {
            setter = SetterFor(selection)
            if setter == null || getter == null {
                declineReason = "the property '" + memberName + "' is not both readable and writable"
                return false
            }
        } else {
            declineReason = "'" + memberName + "' is not an assignable member"
            return false
        }

        if receiverIsAddress {
            addressType := typeof(int)
            if !TryAppendReceiverAddress(nodes, source, receiverNode, bindings, plan, out addressType) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(addressType, receiverType) {
                declineReason = "the assignment target's struct storage could not be addressed"
                return false
            }
        } else {
            planned := typeof(int)
            if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out planned) {
                declineReason = "the assignment target's receiver could not be planned"
                return false
            }
        }
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())

        accessorOpcode := (short)(receiverIsAddress ? ColumnarCodePlanContract.Call() : ColumnarCodePlanContract.Callvirt())
        if selection.Kind == ColumnarInstanceMemberKind.Field {
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddFieldWithSignature(field, selection.DeclaringType, selection.ResultType, false))
        } else {
            plan.AppendMethodInstruction(accessorOpcode, plan.AddMethod(must getter))
        }
        if !TryAppendCompoundTail(nodes, source, operatorText, valueNode, bindings, plan, selection.ResultType, out declineReason) {
            return false
        }
        if selection.Kind == ColumnarInstanceMemberKind.Field {
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddFieldWithSignature(field, selection.DeclaringType, selection.ResultType, false))
        } else {
            plan.AppendMethodInstruction(accessorOpcode, plan.AddMethod(must setter))
        }
        return true
    }

    // `<receiver>.<member> op= <value that awaits>`, in C#'s order: the receiver, then the member's
    // CURRENT value, then the awaited value, then the write. Nothing can stay on the evaluation stack
    // across the suspension, so what C# keeps there is spilled into fields of the state machine —
    // the current value always, and a reference receiver too (a later write to the variable that
    // held it must not redirect the store). A struct receiver is a variable chain whose address is
    // simply taken again after the await, the same rule the plain store follows.
    static func TryAppendAwaitingCompoundMemberStore(nodes: ColumnarNodeTable, source: string, targetNode: int, operatorText: string, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out declineReason: string): bool {
        declineReason = "a compound assignment whose value awaits needs a state machine to spill into"
        emitter := bindings.IteratorMoveNextEmitter
        if emitter == null {
            return false
        }
        memberName := nodes.Text(source, targetNode)
        receiverNode := nodes.Child(targetNode, 0)
        if ColumnarSourceStaticMemberPlanner.MayPlanRoot(nodes, source, targetNode, bindings) {
            declineReason = "a compound assignment to the static member '" + memberName + "' is not yet lowered; write the plain form"
            return false
        }
        receiverType := typeof(int)
        if !TryDiscoverType(nodes, source, receiverNode, bindings, out receiverType) {
            declineReason = "the assignment target's receiver could not be planned"
            return false
        }
        receiverIsAddress := receiverType.IsValueType && !receiverType.IsGenericParameter && IsAddressableReceiver(nodes, source, receiverNode, bindings, receiverType)
        if receiverIsAddress && !IsStorageVariableChain(nodes, receiverNode) {
            declineReason = "a struct element whose receiver has its own evaluation cannot be assigned from a value that awaits; compute the value into a local first"
            return false
        }
        if !receiverIsAddress && !IsObservableWriteReceiver(receiverType) {
            declineReason = "a write through a '" + receiverType.Name + "' value would be lost; only a reference receiver or a struct variable can be assigned through"
            return false
        }
        selection := ColumnarInstanceMemberPlanner.EmptySelection()
        if !ColumnarInstanceMemberPlanner.TrySelect(receiverType, memberName, bindings, out selection) {
            declineReason = "'" + receiverType.Name + "' has no member named '" + memberName + "' to assign"
            return false
        }
        field := selection.Field
        getter := selection.Getter
        setter: MethodInfo? = null
        if selection.Kind == ColumnarInstanceMemberKind.Field {
            if field == null || field.IsInitOnly || field.IsLiteral {
                declineReason = "'" + memberName + "' is read-only and cannot be assigned"
                return false
            }
        } else if selection.Kind == ColumnarInstanceMemberKind.Property {
            setter = SetterFor(selection)
            if setter == null || getter == null {
                declineReason = "the property '" + memberName + "' is not both readable and writable"
                return false
            }
        } else {
            declineReason = "'" + memberName + "' is not an assignable member"
            return false
        }
        accessorOpcode := (short)(receiverIsAddress ? ColumnarCodePlanContract.Call() : ColumnarCodePlanContract.Callvirt())

        // The receiver and the member's current value.
        receiverSpill := ""
        if receiverIsAddress {
            addressType := typeof(int)
            if !TryAppendReceiverAddress(nodes, source, receiverNode, bindings, plan, out addressType) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(addressType, receiverType) {
                declineReason = "the assignment target's struct storage could not be addressed"
                return false
            }
        } else {
            planned := typeof(int)
            if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out planned) || !TryAppendSpillStore(emitter, plan, receiverType, out receiverSpill) {
                declineReason = "the assignment target's receiver could not be planned"
                return false
            }
            AppendSpillLoad(emitter, plan, receiverSpill)
        }
        if selection.Kind == ColumnarInstanceMemberKind.Field {
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddFieldWithSignature(field, selection.DeclaringType, selection.ResultType, false))
        } else {
            plan.AppendMethodInstruction(accessorOpcode, plan.AddMethod(must getter))
        }
        currentSpill := ""
        if !TryAppendSpillStore(emitter, plan, selection.ResultType, out currentSpill) {
            declineReason = "the member's current value could not be kept across the await"
            return false
        }

        // The awaited value, parked once it has resumed.
        if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, selection.ResultType, out declineReason) {
            return false
        }
        parkedValue := plan.DeclarePlanLocal(plan.AddType(selection.ResultType))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), parkedValue)

        // The receiver again, the combined value, the write.
        if receiverIsAddress {
            addressAfterAwait := typeof(int)
            if !TryAppendReceiverAddress(nodes, source, receiverNode, bindings, plan, out addressAfterAwait) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(addressAfterAwait, receiverType) {
                declineReason = "the assignment target's struct storage could not be addressed"
                return false
            }
        } else {
            AppendSpillLoad(emitter, plan, receiverSpill)
        }
        AppendSpillLoad(emitter, plan, currentSpill)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), parkedValue)
        resultType := typeof(int)
        if !ColumnarPrimitiveBinaryPlanner.TryAppendCompoundOperator(operatorText, selection.ResultType, bindings, plan, out resultType) || resultType != selection.ResultType {
            declineReason = "a compound assignment of '" + selection.ResultType.Name + "' with '" + operatorText + "=' is not yet lowered"
            return false
        }
        if selection.Kind == ColumnarInstanceMemberKind.Field {
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddFieldWithSignature(field, selection.DeclaringType, selection.ResultType, false))
        } else {
            plan.AppendMethodInstruction(accessorOpcode, plan.AddMethod(must setter))
        }
        return true
    }

    // THE VALUE ON TOP OF THE STACK, MOVED INTO A FRESH SPILL FIELD OF THE STATE MACHINE (through a
    // plan local, because the machine receiver has to go underneath it). The same spill fields the
    // binary owner uses when its right operand awaits.
    static func TryAppendSpillStore(emitter: ColumnarMoveNextEmit, plan: ColumnarCodePlan, valueType: Type, out spillName: string): bool {
        spillName = ColumnarIteratorPlanner.SpillFieldName(emitter.NextSpill)
        emitter.NextSpill += 1
        spillField: FieldInfo? = null
        if !emitter.Context.TryEnsureHoistedField(spillName, valueType, out spillField) || spillField == null {
            return false
        }
        parked := plan.DeclarePlanLocal(plan.AddType(emitter.Context.StructuralTypeReferences.SelectRuntimeType(valueType), emitter.Context.StructuralTypeReferences))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), parked)
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), emitter.ThisArg)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), parked)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddField(spillField))
        return true
    }

    static func AppendSpillLoad(emitter: ColumnarMoveNextEmit, plan: ColumnarCodePlan, spillName: string) {
        plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), emitter.ThisArg)
        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldfld(), plan.AddField(emitter.Context.FieldForName(spillName)))
    }

    // A RECEIVER THAT ONLY NAMES STORAGE: a local, a parameter, `this`, or a field chain over one.
    // Evaluating it has no effect, so when it is evaluated cannot be observed.
    static func IsStorageVariableChain(nodes: ColumnarNodeTable, node: int): bool {
        candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if candidate < 0 {
            return false
        }
        kind := nodes.Kind(candidate)
        if kind == ColumnarExpressionNodeKind.IdentifierExpression || kind == ColumnarExpressionNodeKind.ThisExpression {
            return nodes.ChildCount(candidate) == 0
        }
        if kind == ColumnarExpressionNodeKind.MemberAccessExpression && nodes.ChildCount(candidate) == 1 {
            return IsStorageVariableChain(nodes, nodes.Child(candidate, 0))
        }
        return false
    }

    static func TryAppendCompoundIndexStore(nodes: ColumnarNodeTable, source: string, targetNode: int, operatorText: string, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out declineReason: string): bool {
        declineReason = ""
        receiverNode := nodes.Child(targetNode, 0)
        indexNode := nodes.Child(targetNode, 1)
        receiverType := typeof(int)
        if !TryDiscoverType(nodes, source, receiverNode, bindings, out receiverType) {
            declineReason = "the indexed target's receiver could not be planned"
            return false
        }
        if !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(receiverType) && !IsObservableWriteReceiver(receiverType) {
            declineReason = "a compound assignment through a '" + receiverType.Name + "' indexer is not yet lowered; only an array or a reference receiver can be indexed into"
            return false
        }

        // The receiver and the index, each evaluated once and parked.
        planned := typeof(int)
        if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out planned) {
            declineReason = "the indexed target's receiver could not be planned"
            return false
        }
        receiverLocal := plan.DeclarePlanLocal(plan.AddType(receiverType))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), receiverLocal)
        indexType := typeof(int)
        if !TryAppendValue(nodes, source, indexNode, bindings, plan, out indexType) {
            declineReason = "the indexed target's index could not be planned"
            return false
        }

        if ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(receiverType) {
            if indexType != typeof(int) {
                declineReason = "an array index must be an `int`"
                return false
            }
            elementType := ColumnarRuntimeTypeFacts.RequiredElementType(receiverType)
            indexLocal := plan.DeclarePlanLocal(plan.AddType(indexType))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), indexLocal)
            elementTypeIndex := plan.AddType(elementType)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), indexLocal)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), indexLocal)
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldelem(), elementTypeIndex)
            if !TryAppendCompoundTail(nodes, source, operatorText, valueNode, bindings, plan, elementType, out declineReason) {
                return false
            }
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Stelem(), elementTypeIndex)
            return true
        }

        getterArguments := new Type[](1)
        getterArguments[0] = indexType
        getterSelection := ColumnarOrdinaryRuntimeDirectCallResolver.Resolve(receiverType, "get_Item", getterArguments, false)
        if !getterSelection.IsSelected || getterSelection.Method == null || getterSelection.ReturnType.IsByRef {
            declineReason = "'" + receiverType.Name + "' has no readable indexer for a '" + indexType.Name + "' index"
            return false
        }
        elementType := getterSelection.ReturnType
        setterArguments := new Type[](2)
        setterArguments[0] = getterSelection.ParameterTypes[0]
        setterArguments[1] = elementType
        setterSelection := ColumnarOrdinaryRuntimeDirectCallResolver.Resolve(receiverType, "set_Item", setterArguments, false)
        if !setterSelection.IsSelected || setterSelection.Method == null {
            declineReason = "'" + receiverType.Name + "' has no indexer that writes back a '" + elementType.Name + "'"
            return false
        }
        if indexType != getterSelection.ParameterTypes[0] && !ColumnarDirectCallPlanner.AppendArgumentConversion(plan, indexType, getterSelection.ParameterTypes[0], bindings.SourceTypeDefinitions) {
            declineReason = "the index could not be converted to the indexer's '" + getterSelection.ParameterTypes[0].Name + "'"
            return false
        }
        indexLocal := plan.DeclarePlanLocal(plan.AddType(getterSelection.ParameterTypes[0]))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), indexLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), indexLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), indexLocal)
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(getterSelection.Method))
        if !TryAppendCompoundTail(nodes, source, operatorText, valueNode, bindings, plan, elementType, out declineReason) {
            return false
        }
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(setterSelection.Method))
        return true
    }

    // `<receiver>.<member> = <value>`. The member is selected by the READ owner, so a source field, an
    // inherited source field, a reflected field and a settable property all resolve exactly as they do
    // on the right-hand side; only the direction of the last row differs.
    static func TryAppendMemberStore(nodes: ColumnarNodeTable, source: string, targetNode: int, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out declineReason: string): bool {
        declineReason = ""
        memberName := nodes.Text(source, targetNode)
        receiverNode := nodes.Child(targetNode, 0)

        // A STATIC TARGET HAS NO RECEIVER TO EVALUATE, so it is answered before the receiver is
        // planned rather than after: `Counter.Total = …` names a type, and asking that type for its
        // own VALUE is the question that used to decline the whole body.
        if ColumnarSourceStaticMemberPlanner.MayPlanRoot(nodes, source, targetNode, bindings) {
            return TryAppendSourceStaticStore(nodes, source, targetNode, valueNode, bindings, plan, memberName, out declineReason)
        }

        declaringType := typeof(object)
        if TryResolveExternalStaticTarget(nodes, source, receiverNode, bindings, out declaringType) {
            return TryAppendExternalStaticStore(nodes, source, valueNode, bindings, plan, declaringType, memberName, out declineReason)
        }

        receiverType := typeof(int)
        if !TryDiscoverType(nodes, source, receiverNode, bindings, out receiverType) {
            declineReason = "the assignment target's receiver could not be planned"
            return false
        }
        // A VALUE-TYPE receiver is written through its STORAGE, as C# does: `p.X = v` on a struct
        // local, parameter, field or hoisted state-machine field stores into that variable's own
        // field through its address. Only a value with no storage (a call result, a property read)
        // is a copy, and that stays refused below.
        receiverIsAddress := receiverType.IsValueType && !receiverType.IsGenericParameter && IsAddressableReceiver(nodes, source, receiverNode, bindings, receiverType)
        if !receiverIsAddress && !IsObservableWriteReceiver(receiverType) {
            declineReason = "a write through a '" + receiverType.Name + "' value would be lost; only a reference receiver or a struct variable can be assigned through"
            return false
        }
        // A STRUCT RECEIVER'S ADDRESS CANNOT SIT ON THE STACK ACROSS A SUSPENSION, so a value that awaits
        // is evaluated FIRST and parked, and the address is taken after it resumes. For a receiver that
        // is a variable chain (`p.X`, `this.p.X`, `p.Inner.X`) the order is unobservable: naming a
        // variable has no effect. A receiver with its own evaluation (`arr[i()].X`) is refused.
        awaitsIntoStruct := receiverIsAddress && ContainsAwait(nodes, valueNode)
        if awaitsIntoStruct && !IsStorageVariableChain(nodes, receiverNode) {
            declineReason = "a struct element whose receiver has its own evaluation cannot be assigned from a value that awaits; compute the value into a local first"
            return false
        }

        selection := ColumnarInstanceMemberPlanner.EmptySelection()
        if !ColumnarInstanceMemberPlanner.TrySelect(receiverType, memberName, bindings, out selection) {
            declineReason = "'" + receiverType.Name + "' has no member named '" + memberName + "' to assign"
            return false
        }

        field := selection.Field
        setter: MethodInfo? = null
        if selection.Kind == ColumnarInstanceMemberKind.Field {
            if field == null || field.IsInitOnly || field.IsLiteral {
                declineReason = "'" + memberName + "' is read-only and cannot be assigned"
                return false
            }
        } else if selection.Kind == ColumnarInstanceMemberKind.Property {
            setter = SetterFor(selection)
            if setter == null {
                declineReason = "the property '" + memberName + "' has no setter"
                return false
            }
        } else {
            declineReason = "'" + memberName + "' is not an assignable member"
            return false
        }

        // A REFERENCE receiver is evaluated first, as C# does, and kept in a spill field across the
        // suspension rather than on the stack.
        awaitsIntoReference := !receiverIsAddress && ContainsAwait(nodes, valueNode)
        if awaitsIntoReference {
            emitter := bindings.IteratorMoveNextEmitter
            if emitter == null {
                declineReason = "an assignment whose value awaits needs a state machine to spill into"
                return false
            }
            plannedReceiver := typeof(int)
            receiverSpill := ""
            if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out plannedReceiver) || !TryAppendSpillStore(emitter, plan, receiverType, out receiverSpill) {
                declineReason = "the assignment target's receiver could not be planned"
                return false
            }
            if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, selection.ResultType, out declineReason) {
                return false
            }
            parkedReferenceValue := plan.DeclarePlanLocal(plan.AddType(selection.ResultType))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), parkedReferenceValue)
            AppendSpillLoad(emitter, plan, receiverSpill)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), parkedReferenceValue)
        } else if awaitsIntoStruct {
            if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, selection.ResultType, out declineReason) {
                return false
            }
            parkedValue := plan.DeclarePlanLocal(plan.AddType(selection.ResultType))
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), parkedValue)
            addressAfterAwait := typeof(int)
            if !TryAppendReceiverAddress(nodes, source, receiverNode, bindings, plan, out addressAfterAwait) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(addressAfterAwait, receiverType) {
                declineReason = "the assignment target's struct storage could not be addressed"
                return false
            }
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), parkedValue)
        } else {
            if receiverIsAddress {
                addressType := typeof(int)
                if !TryAppendReceiverAddress(nodes, source, receiverNode, bindings, plan, out addressType) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(addressType, receiverType) {
                    declineReason = "the assignment target's struct storage could not be addressed"
                    return false
                }
            } else {
                planned := typeof(int)
                if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out planned) {
                    declineReason = "the assignment target's receiver could not be planned"
                    return false
                }
            }
            if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, selection.ResultType, out declineReason) {
                return false
            }
        }

        if receiverIsAddress && selection.Kind == ColumnarInstanceMemberKind.Property {
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(must setter))
            return true
        }

        if selection.Kind == ColumnarInstanceMemberKind.Field {
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Stfld(), plan.AddFieldWithSignature(field, selection.DeclaringType, selection.ResultType, false))
            return true
        }

        // Not a field, so a property whose setter the selection above already required.
        storeSetter := must setter
        setterParameters := new Type[](1)
        setterParameters[0] = selection.ResultType
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethodWithSignature(storeSetter, selection.DeclaringType, setterParameters, ColumnarTypeOfPlanner.RequiredVoidType(), false, storeSetter.IsAbstract))
        return true
    }

    // `<SourceType>.<static> = <value>`. There is no receiver row at all: the value is appended at the
    // storage type and the store is the `stsfld` or the static `set_X` the definition names.
    static func TryAppendSourceStaticStore(nodes: ColumnarNodeTable, source: string, targetNode: int, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, memberName: string, out declineReason: string): bool {
        declineReason = ""
        storageType := typeof(int)
        if !ColumnarSourceStaticMemberPlanner.TryGetStaticStorageType(nodes, source, targetNode, bindings, out storageType) {
            declineReason = "'" + memberName + "' is not an assignable static member"
            return false
        }
        if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, storageType, out declineReason) {
            return false
        }

        return ColumnarSourceStaticMemberPlanner.TryAppendStaticStoreRow(nodes, source, targetNode, bindings, plan)
    }

    static func TryResolveExternalStaticTarget(nodes: ColumnarNodeTable, source: string, receiverNode: int, bindings: ColumnarFragmentBindings, out owner: Type): bool {
        owner = typeof(object)
        ownerName := ""
        rootName := ""
        scope := ColumnarBindingScopeFacts.Of(nodes)
        if scope == null || !ColumnarPlannerSupport.TryGetQualifiedName(nodes, source, receiverNode, 0, true, out ownerName, out rootName)
            || nodes.HasAdditionalRootBinding(rootName) || bindings.IsValueBinding(rootName) || bindings.IsCallable(rootName) {
            return false
        }
        return scope.TryResolveExternalStaticOwnerType(nodes.EnclosingTypeName, nodes.VisibleTypeParameterNames, rootName, ownerName, out owner)
    }

    static func TryAppendExternalStaticStore(nodes: ColumnarNodeTable, source: string, value: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, owner: Type, name: string, out declineReason: string): bool {
        flags := BindingFlags.Public | BindingFlags.Static | BindingFlags.FlattenHierarchy
        field := owner.GetField(name, flags)
        if field != null && !field.IsInitOnly && !field.IsLiteral {
            if !TryAppendStoredValue(nodes, source, value, bindings, plan, field.FieldType, out declineReason) {
                return false
            }
            plan.AppendFieldInstruction(ColumnarCodePlanContract.Stsfld(), plan.AddField(field))
            return true
        }

        declineReason = "the external static member '" + name + "' is not writable"
        property := ReflectedMemberLookup.FindProperty(owner, name, flags)
        if property == null || property.GetIndexParameters().Length != 0 {
            return false
        }
        setter := property.GetSetMethod()
        if setter == null || setter.ReturnParameter.GetRequiredCustomModifiers().Length != 0 || setter.ReturnParameter.GetOptionalCustomModifiers().Length != 0 {
            return false
        }
        if !TryAppendStoredValue(nodes, source, value, bindings, plan, property.PropertyType, out declineReason) {
            return false
        }
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(setter))
        return true
    }

    // `<receiver>[<index>] = <value>`. An ARRAY stores through `stelem` with the element conversion an
    // assignment takes; every other receiver stores through the `set_Item` its own overload set
    // selects for the written index and value types — the same resolution `get_Item` takes on a read.
    static func TryAppendIndexStore(nodes: ColumnarNodeTable, source: string, targetNode: int, valueNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out declineReason: string): bool {
        declineReason = ""
        receiverNode := nodes.Child(targetNode, 0)
        indexNode := nodes.Child(targetNode, 1)
        receiverType := typeof(int)
        if !TryDiscoverType(nodes, source, receiverNode, bindings, out receiverType) {
            declineReason = "the indexed target's receiver could not be planned"
            return false
        }

        if ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(receiverType) {
            elementType := ColumnarRuntimeTypeFacts.RequiredElementType(receiverType)
            planned := typeof(int)
            if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out planned) {
                declineReason = "the indexed target's receiver could not be planned"
                return false
            }
            indexType := typeof(int)
            if !TryAppendValue(nodes, source, indexNode, bindings, plan, out indexType) || indexType != typeof(int) {
                declineReason = "an array index must be an `int`"
                return false
            }
            if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, elementType, out declineReason) {
                return false
            }
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Stelem(), plan.AddType(elementType))
            return true
        }

        if !IsObservableWriteReceiver(receiverType) && !RuntimeTypeShapeFacts.IsByRefLike(receiverType) {
            declineReason = "a write through a '" + receiverType.Name + "' value would be lost; only a reference receiver can be indexed into"
            return false
        }

        sourceIndexer := ColumnarSourceIndexerAccess.Select(receiverType, bindings)
        if sourceIndexer != null {
            setter := sourceIndexer.Setter
            if setter == null {
                declineReason = "the indexed target has no setter"
                return false
            }
            if !TryAppendIndexStoreReceiver(nodes, source, receiverNode, bindings, plan, receiverType, out declineReason)
                || !TryAppendStoredValue(nodes, source, indexNode, bindings, plan, sourceIndexer.IndexType, out declineReason)
                || !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, sourceIndexer.ValueType, out declineReason) {
                return false
            }
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethodWithSignature(setter, sourceIndexer.Owner, [sourceIndexer.IndexType, sourceIndexer.ValueType], ColumnarTypeOfPlanner.RequiredVoidType(), false, false))
            return true
        }

        indexType := typeof(int)
        valueType := typeof(int)
        if !TryDiscoverType(nodes, source, indexNode, bindings, out indexType) {
            declineReason = "the indexed target's index could not be planned"
            return false
        }
        // A `null` or `default` VALUE HAS NO TYPE OF ITS OWN: the indexer's element type is what it is
        // stored as, the same as any other assignment. That type is the one the indexer's getter reads
        // for this index; the setter below is then selected for it exactly as for a typed value.
        if IsTypelessValue(nodes, valueNode) {
            if !TryDiscoverIndexerElementType(receiverType, indexType, out valueType) {
                declineReason = "'" + receiverType.Name + "' has no indexer that reads a '" + indexType.Name + "' index"
                return false
            }
        } else if !TryDiscoverType(nodes, source, valueNode, bindings, out valueType) {
            declineReason = "the indexed target's value could not be planned"
            return false
        }

        getterArgumentTypes := new Type[](1)
        getterArgumentTypes[0] = indexType
        getterSelection := ColumnarOrdinaryRuntimeDirectCallResolver.ResolveByRefReturn(receiverType, "get_Item", getterArgumentTypes)
        if getterSelection.IsSelected && getterSelection.Method != null && getterSelection.ReturnType.IsByRef && IsWritableByRefReturn(getterSelection.Method) {
            elementType := getterSelection.ReturnType.GetElementType()
            if elementType == null || elementType.IsByRef || elementType.IsPointer {
                declineReason = "the indexed target returns a ref with an unsupported storage type"
                return false
            }
            if ContainsAwait(nodes, valueNode) {
                declineReason = "a writable ref-return index cannot remain live while its value awaits"
                return false
            }
            if !TryAppendIndexStoreReceiver(nodes, source, receiverNode, bindings, plan, receiverType, out declineReason) {
                return false
            }
            if !TryAppendStoredValue(nodes, source, indexNode, bindings, plan, getterSelection.ParameterTypes[0], out declineReason) {
                return false
            }
            callOpcode := (short)(getterSelection.UsesCallVirtual ? ColumnarCodePlanContract.Callvirt() : ColumnarCodePlanContract.Call())
            plan.AppendMethodInstruction(callOpcode, plan.AddMethod(getterSelection.Method))
            if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, elementType, out declineReason) {
                return false
            }
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Stobj(), plan.AddType(elementType))
            return true
        }

        argumentTypes := new Type[](2)
        argumentTypes[0] = indexType
        argumentTypes[1] = valueType
        selection := ColumnarOrdinaryRuntimeDirectCallResolver.Resolve(receiverType, "set_Item", argumentTypes, false)
        if !selection.IsSelected || selection.Method == null {
            declineReason = "'" + receiverType.Name + "' has no indexer that accepts a '" + indexType.Name + "' index and a '" + valueType.Name + "' value"
            return false
        }

        if !TryAppendIndexStoreReceiver(nodes, source, receiverNode, bindings, plan, receiverType, out declineReason) {
            return false
        }
        if !TryAppendStoredValue(nodes, source, indexNode, bindings, plan, selection.ParameterTypes[0], out declineReason) {
            return false
        }
        if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, selection.ParameterTypes[1], out declineReason) {
            return false
        }
        callOpcode := (short)(receiverType.IsValueType ? ColumnarCodePlanContract.Call() : ColumnarCodePlanContract.Callvirt())
        plan.AppendMethodInstruction(callOpcode, plan.AddMethod(selection.Method))
        return true
    }

    static func TryAppendIndexStep(nodes: ColumnarNodeTable, source: string, targetNode: int, op: string, keepValue: bool, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan): bool {
        return TryAppendIndexedMutation(nodes, source, targetNode, -1, op, keepValue, bindings, plan)
    }

    static func TryAppendIndexedMutation(nodes: ColumnarNodeTable, source: string, targetNode: int, valueNode: int, op: string, keepValue: bool, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan): bool {
        checkpoint := plan.CreateCheckpoint()
        if TryAppendIndexedMutationCore(nodes, source, targetNode, valueNode, op, keepValue, bindings, plan) {
            return true
        }
        plan.Rollback(checkpoint)
        return false
    }

    static func TryAppendIndexedMutationCore(nodes: ColumnarNodeTable, source: string, targetNode: int, valueNode: int, op: string, keepValue: bool, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan): bool {
        receiverNode := nodes.Child(targetNode, 0)
        indexNode := nodes.Child(targetNode, 1)
        receiverType := typeof(int)
        argumentType := typeof(int)
        if !TryDiscoverType(nodes, source, receiverNode, bindings, out receiverType)
            || !TryDiscoverType(nodes, source, indexNode, bindings, out argumentType) {
            return false
        }
        arrayTarget := ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(receiverType)
        indexType := typeof(int)
        getterPool := -1
        setterPool := -1
        if arrayTarget {
            if ColumnarRuntimeTypeFacts.RequiredElementType(receiverType) != typeof(int) {
                return false
            }
        } else {
            if !IsObservableWriteReceiver(receiverType) {
                return false
            }
            sourceIndexer := ColumnarSourceIndexerAccess.Select(receiverType, bindings)
            if sourceIndexer != null {
                setter := sourceIndexer.Setter
                if setter == null || sourceIndexer.ValueType != typeof(int) {
                    return false
                }
                indexType = sourceIndexer.IndexType
                getterPool = plan.AddMethodWithSignature(sourceIndexer.Getter, sourceIndexer.Owner, [indexType], typeof(int), false, false)
                setterPool = plan.AddMethodWithSignature(setter, sourceIndexer.Owner, [indexType, typeof(int)], ColumnarTypeOfPlanner.RequiredVoidType(), false, false)
            } else {
                lookup := ColumnarInheritedExternalBase.ResolveForReceiver(receiverType, bindings.SourceTypeDefinitions) ?? receiverType
                getter := ColumnarOrdinaryRuntimeDirectCallResolver.Resolve(lookup, "get_Item", [argumentType], false)
                if !getter.IsSelected || getter.Method == null || getter.ReturnType != typeof(int) {
                    return false
                }
                indexType = getter.ParameterTypes[0]
                setter := ColumnarOrdinaryRuntimeDirectCallResolver.Resolve(lookup, "set_Item", [indexType, typeof(int)], false)
                if !setter.IsSelected || setter.Method == null || setter.ParameterTypes[0] != indexType || setter.ParameterTypes[1] != typeof(int) {
                    return false
                }
                getterPool = plan.AddMethodWithSignature(getter.Method, getter.DeclaringType, getter.ParameterTypes, getter.ReturnType, false, getter.IsAbstract)
                setterPool = plan.AddMethodWithSignature(setter.Method, setter.DeclaringType, setter.ParameterTypes, setter.ReturnType, false, setter.IsAbstract)
            }
        }

        plannedReceiver := typeof(int)
        if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out plannedReceiver) {
            return false
        }
        receiverLocal := plan.DeclarePlanLocal(plan.AddType(receiverType))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), receiverLocal)
        reason := ""
        if !TryAppendStoredValue(nodes, source, indexNode, bindings, plan, indexType, out reason) {
            return false
        }
        indexLocal := plan.DeclarePlanLocal(plan.AddType(indexType))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), indexLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), indexLocal)
        if arrayTarget {
            element := typeof(int)
            if !ColumnarRangeIndexPlanner.PlanArrayOrdinaryIndex(plan, receiverType, out element) {
                return false
            }
        } else {
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), getterPool)
        }

        oldValue := -1
        if keepValue {
            oldValue = plan.DeclarePlanLocal(plan.AddType(typeof(int)))
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Dup())
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), oldValue)
        }
        if valueNode < 0 {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.LdcI4_1())
        } else if !TryAppendStoredValue(nodes, source, valueNode, bindings, plan, typeof(int), out reason) {
            return false
        }
        resultType := typeof(int)
        if !ColumnarPrimitiveBinaryPlanner.TryAppendArithmeticOperator(op, typeof(int), bindings, plan, out resultType) {
            return false
        }
        newValue := plan.DeclarePlanLocal(plan.AddType(typeof(int)))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), newValue)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), receiverLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), indexLocal)
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), newValue)
        if arrayTarget {
            plan.AppendTypeInstruction(ColumnarCodePlanContract.Stelem(), plan.AddType(typeof(int)))
        } else {
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), setterPool)
        }
        if keepValue {
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), oldValue)
        }
        return true
    }

    static func TryAppendIndexStoreReceiver(nodes: ColumnarNodeTable, source: string, receiverNode: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, receiverType: Type, out declineReason: string): bool {
        declineReason = ""
        if receiverType.IsValueType {
            addressType := typeof(object)
            if ColumnarBoundIdentifierPlanner.TryAppendAddressOf(nodes, source, receiverNode, bindings, plan, out addressType) {
                if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(addressType, receiverType) {
                    declineReason = "the indexed target's storage address has a different value type"
                    return false
                }
                return true
            }
            if RuntimeTypeShapeFacts.IsByRefLike(receiverType) {
                planned := typeof(int)
                if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out planned) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(planned, receiverType) {
                    declineReason = "the indexed target's value receiver could not be planned"
                    return false
                }
                receiverLocal := plan.DeclarePlanLocal(plan.AddType(receiverType))
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), receiverLocal)
                plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), receiverLocal)
                return true
            }
            declineReason = "a write through a value-type receiver requires addressable storage"
            return false
        }

        planned := typeof(int)
        if !TryAppendValue(nodes, source, receiverNode, bindings, plan, out planned) {
            declineReason = "the indexed target's receiver could not be planned"
            return false
        }
        return true
    }

    // WHETHER A VALUE-TYPE RECEIVER NAMES STORAGE. Decided by planning its address into a plan nobody
    // executes, so the answer is exactly what `TryAppendReceiverAddress` will do.
    static func IsAddressableReceiver(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, receiverType: Type): bool {
        scratch := new ColumnarCodePlan()
        scratch.EnablePlanLocalMirror(bindings.PlanLocalMirrorTypes())
        scratch.PrepareMethodBody()
        scratch.IteratorTypeDiscovery = true
        addressType := typeof(int)
        return TryAppendReceiverAddress(nodes, source, node, bindings, scratch, out addressType) && RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(addressType, receiverType)
    }

    // THE ADDRESS OF A STRUCT VARIABLE: a local, a parameter, a field of the current instance or a
    // hoisted state-machine field (`ColumnarBoundIdentifierPlanner.TryAppendAddressOf`), or a struct
    // FIELD of such storage or of a reference, reached one `ldflda` at a time (`a.Inner.X = v`).
    static func TryAppendReceiverAddress(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out elementType: Type): bool {
        elementType = typeof(int)
        candidate := ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if candidate < 0 {
            return false
        }
        if ColumnarBoundIdentifierPlanner.TryAppendAddressOf(nodes, source, candidate, bindings, plan, out elementType) {
            return true
        }
        if nodes.Kind(candidate) == ColumnarExpressionNodeKind.IndexAccessExpression {
            return TryAppendArrayElementAddress(nodes, source, candidate, bindings, plan, out elementType)
        }
        if nodes.Kind(candidate) != ColumnarExpressionNodeKind.MemberAccessExpression || nodes.ChildCount(candidate) != 1 {
            return false
        }

        ownerNode := nodes.Child(candidate, 0)
        ownerType := typeof(int)
        if !TryDiscoverType(nodes, source, ownerNode, bindings, out ownerType) {
            return false
        }
        selection := ColumnarInstanceMemberPlanner.EmptySelection()
        if !ColumnarInstanceMemberPlanner.TrySelect(ownerType, nodes.Text(source, candidate), bindings, out selection) || selection.Kind != ColumnarInstanceMemberKind.Field {
            return false
        }
        field := selection.Field
        if field == null || field.IsInitOnly || field.IsLiteral || !selection.ResultType.IsValueType {
            return false
        }

        if ownerType.IsValueType {
            ownerAddress := typeof(int)
            if !TryAppendReceiverAddress(nodes, source, ownerNode, bindings, plan, out ownerAddress) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(ownerAddress, ownerType) {
                return false
            }
        } else if IsObservableWriteReceiver(ownerType) {
            planned := typeof(int)
            if !TryAppendValue(nodes, source, ownerNode, bindings, plan, out planned) {
                return false
            }
        } else {
            return false
        }

        plan.AppendFieldInstruction(ColumnarCodePlanContract.Ldflda(), plan.AddFieldWithSignature(field, selection.DeclaringType, selection.ResultType, false))
        elementType = selection.ResultType
        return true
    }

    // AN SZ-ARRAY ELEMENT IS STORAGE. `arr[i].X = v` writes the element in place through `ldelema`,
    // as C# does; only an INDEXER result (`list[i].X`) is a copy, and that stays refused because no
    // address exists for it.
    static func TryAppendArrayElementAddress(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out elementType: Type): bool {
        elementType = typeof(int)
        if nodes.ChildCount(node) != 2 {
            return false
        }
        arrayNode := nodes.Child(node, 0)
        indexNode := nodes.Child(node, 1)
        arrayType := typeof(int)
        if !TryDiscoverType(nodes, source, arrayNode, bindings, out arrayType) || !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(arrayType) {
            return false
        }
        addressedType := ColumnarRuntimeTypeFacts.RequiredElementType(arrayType)
        if !addressedType.IsValueType || addressedType.IsGenericParameter {
            return false
        }
        plannedArray := typeof(int)
        if !TryAppendValue(nodes, source, arrayNode, bindings, plan, out plannedArray) {
            return false
        }
        indexType := typeof(int)
        if !TryAppendValue(nodes, source, indexNode, bindings, plan, out indexType) || indexType != typeof(int) {
            return false
        }
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldelema(), plan.AddType(addressedType))
        elementType = addressedType
        return true
    }

    static func IsWritableByRefReturn(method: MethodInfo): bool {
        if method == null || !method.ReturnType.IsByRef {
            return false
        }
        returnParameter := method.ReturnParameter
        if returnParameter == null || returnParameter.IsIn || returnParameter.IsOut {
            return false
        }
        for modifier in returnParameter.GetRequiredCustomModifiers() {
            if modifier.FullName == "System.Runtime.CompilerServices.IsReadOnlyAttribute" || modifier.FullName == "System.Runtime.CompilerServices.InAttribute" {
                return false
            }
        }
        for modifier in returnParameter.GetOptionalCustomModifiers() {
            if modifier.FullName == "System.Runtime.CompilerServices.IsReadOnlyAttribute" || modifier.FullName == "System.Runtime.CompilerServices.InAttribute" {
                return false
            }
        }
        return true
    }

    static func ContainsAwait(nodes: ColumnarNodeTable, node: int): bool {
        if nodes == null || node < 0 {
            return false
        }
        kind := nodes.Kind(node)
        if kind == ColumnarExpressionNodeKind.AwaitExpression {
            return true
        }
        childIndex := 0
        while childIndex < nodes.ChildCount(node) {
            if ContainsAwait(nodes, nodes.Child(node, childIndex)) {
                return true
            }
            childIndex += 1
        }
        return false
    }

    // A receiver a store can be OBSERVED through. A class instance is one; a struct reached as a value
    // is a copy, and so is a type parameter that might be instantiated with one.
    static func IsObservableWriteReceiver(receiverType: Type): bool {
        if receiverType == null {
            return false
        }
        return !receiverType.IsValueType && !receiverType.IsByRef && !receiverType.IsPointer && !receiverType.IsGenericParameter && !receiverType.IsArray
    }

    // The `set_X` paired with the `get_X` the read owner selected, taken from the SAME declaring type
    // so an inherited property resolves against the declaration that actually has the accessor. A
    // still-being-emitted type cannot answer a reflection query at all, and a source declaration's
    // computed members are read-only anyway, so a builder-bound owner declines here.
    static func SetterFor(selection: ColumnarInstanceMemberSelection): MethodInfo? {
        getter := selection.Getter
        if getter == null || ColumnarRuntimeInstanceMemberResolver.IsSourceBuilderShape(selection.DeclaringType) {
            return null
        }

        name := getter.Name
        if !name.StartsWith("get_", StringComparison.Ordinal) {
            return null
        }

        parameters := new Type[](1)
        parameters[0] = selection.ResultType
        return selection.DeclaringType.GetMethod("set_" + name.Substring(4), BindingFlags.Public | BindingFlags.Instance, null, parameters, null)
    }

    // THE TYPE OF A VALUE, DISCOVERED BY PLANNING IT INTO A PLAN NOBODY EXECUTES. `set_Item` overload
    // selection needs the written index and value types before any row goes down, exactly as the read
    // path needs a receiver's type before it appends a receiver it cannot reach again.
    // A `null`, or a bare `default`: a value with no type of its own, which takes its storage's type.
    static func IsTypelessValue(nodes: ColumnarNodeTable, node: int): bool {
        valueNode := ColumnarPlannerSupport.UnwrapParentheses(nodes, node)
        if valueNode < 0 || valueNode >= nodes.Kinds.Length {
            return false
        }
        kind := nodes.Kind(valueNode)
        return kind == ColumnarExpressionNodeKind.NullLiteralExpression || (kind == ColumnarExpressionNodeKind.DefaultExpression && nodes.ChildCount(valueNode) == 0)
    }

    // The element type of the indexer `receiverType[index]` for an index of `indexType`: the type its
    // getter reads, which is the type its setter stores.
    static func TryDiscoverIndexerElementType(receiverType: Type, indexType: Type, out elementType: Type): bool {
        elementType = typeof(int)
        getterArgumentTypes := new Type[](1)
        getterArgumentTypes[0] = indexType
        getter := ColumnarOrdinaryRuntimeDirectCallResolver.Resolve(receiverType, "get_Item", getterArgumentTypes, false)
        if !getter.IsSelected || getter.Method == null || getter.ReturnType.IsByRef || ColumnarCodePlanExecutor.IsVoidType(getter.ReturnType) {
            return false
        }
        elementType = getter.ReturnType
        return true
    }

    static func TryDiscoverType(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, out resultType: Type): bool {
        resultType = typeof(int)
        scratch := new ColumnarCodePlan()
        scratch.EnablePlanLocalMirror(bindings.PlanLocalMirrorTypes())
        scratch.PrepareMethodBody()
        scratch.IteratorTypeDiscovery = true
        return TryAppendValue(nodes, source, node, bindings, scratch, out resultType) && !ColumnarCodePlanExecutor.IsVoidType(resultType)
    }

    static func TryAppendValue(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, out resultType: Type): bool {
        return ColumnarRangeIndexPlanner.TryAppendConstructionValue(nodes, source, node, bindings, ColumnarRangeIndexHandles.Resolve(), plan, 0 - 1, 0, out resultType)
    }

    // A value that must arrive at a known storage type: the ONE target-typed door, which plans a
    // target-typed form against that type and everything else through the ordinary cascade plus the
    // conversion a call argument at that type would take.
    static func TryAppendStoredValue(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, plan: ColumnarCodePlan, targetType: Type, out declineReason: string): bool {
        declineReason = ""
        checkpoint := plan.CreateCheckpoint()
        if ColumnarConstructionPlanner.TryAppendTargetTypedValue(nodes, source, node, bindings, ColumnarRangeIndexHandles.Resolve(), plan, 0 - 1, 0, targetType) {
            return true
        }

        plan.Rollback(checkpoint)
        declineReason = "the assigned value could not be stored as a '" + targetType.Name + "'"
        return false
    }
}
