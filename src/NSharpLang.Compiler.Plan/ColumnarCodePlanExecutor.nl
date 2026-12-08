namespace NSharpLang.Compiler.Columnar

import System
import System.Reflection
import System.Reflection.Emit

class ColumnarCodePlanStackValueKind {
    static func Exact(): int {
        return 0
    }
    static func LiteralI4(): int {
        return 1
    }
    static func NativeUnsigned(): int {
        return 2
    }
    static func I8Slot(): int {
        return 3
    }
    static func BoxedExact(): int {
        return 4
    }
    static func NullReference(): int {
        return 5
    }
    static func UnassignedPlanLocalAddress(): int {
        return 6
    }
}

class ColumnarCodePlanReflectionContract {

    // System.Reflection.CallingConventions.VarArgs has the stable CLR metadata flag value 2.
    static func VarArgsCallingConventionFlag(): int {
        return 2
    }
}

// Evaluation-stack nodes are immutable and persistent. Straight-line validation moves a state
// without copying its stack, fragment entry facts retain a node identity, and branches share their
// common tail. Only a genuinely divergent merge walks and rebuilds the divergent prefix.
class ColumnarCodePlanStackNode {
    ValueType: Type
    IsAddress: bool
    ValueKind: int
    LiteralKnown: bool
    LiteralValue: int
    Previous: ColumnarCodePlanStackNode?
    DuplicateOf: ColumnarCodePlanStackNode?
    PlanLocalAddressIndex: int

    constructor(valueType: Type, isAddress: bool, valueKind: int, literalKnown: bool, literalValue: int, previous: ColumnarCodePlanStackNode?) {
        ValueType = valueType
        IsAddress = isAddress
        ValueKind = valueKind
        LiteralKnown = literalKnown
        LiteralValue = literalValue
        Previous = previous
        DuplicateOf = null
        PlanLocalAddressIndex = -1
    }
}

class ColumnarCodePlanStackState {
    Head: ColumnarCodePlanStackNode?
    AssignedPlanLocalWords: ulong[]
    PlanLocalPointerKinds: int[]
    PlanLocalPointerAddressIndices: int[]
    Count: int

    constructor(planLocalCount: int) {
        Head = null
        AssignedPlanLocalWords = new ulong[]((planLocalCount + 63) >> 6)
        PlanLocalPointerKinds = new int[](planLocalCount)
        PlanLocalPointerAddressIndices = new int[](planLocalCount)
        pointerIndex := 0
        while pointerIndex < planLocalCount {
            PlanLocalPointerKinds[pointerIndex] = -1
            PlanLocalPointerAddressIndices[pointerIndex] = -1
            pointerIndex += 1
        }
        Count = 0
    }

    func Copy(): ColumnarCodePlanStackState {
        result := new ColumnarCodePlanStackState(PlanLocalPointerKinds.Length)
        result.Head = Head
        result.Count = Count
        i := 0
        while i < AssignedPlanLocalWords.Length {
            result.AssignedPlanLocalWords[i] = AssignedPlanLocalWords[i]
            i += 1
        }
        i = 0
        while i < PlanLocalPointerKinds.Length {
            result.PlanLocalPointerKinds[i] = PlanLocalPointerKinds[i]
            result.PlanLocalPointerAddressIndices[i] = PlanLocalPointerAddressIndices[i]
            i += 1
        }
        return result
    }

    func Push(valueType: Type, isAddress: bool, valueKind: int, literalKnown: bool, literalValue: int) {
        Head = new ColumnarCodePlanStackNode(valueType, isAddress, valueKind, literalKnown, literalValue, Head)
        Count = Count + 1
    }

    func PushPlanLocalAddress(valueType: Type, valueKind: int, literalKnown: bool, literalValue: int, planLocalAddressIndex: int) {
        node := new ColumnarCodePlanStackNode(valueType, true, valueKind, literalKnown, literalValue, Head)
        node.PlanLocalAddressIndex = planLocalAddressIndex
        Head = node
        Count = Count + 1
    }

    func PushDuplicate(value: ColumnarCodePlanStackNode) {
        if value != Head {
            throw new InvalidOperationException("Columnar code-plan dup origin must be the current stack head.")
        }
        duplicate := new ColumnarCodePlanStackNode(value.ValueType, value.IsAddress, value.ValueKind, value.LiteralKnown, value.LiteralValue, Head)
        duplicate.DuplicateOf = value
        Head = duplicate
        Count = Count + 1
    }

    func Pop(): ColumnarCodePlanStackNode {
        value := Head
        if value == null {
            throw new InvalidOperationException("Columnar code-plan evaluation stack underflowed.")
        }
        Head = value.Previous
        Count = Count - 1
        return value
    }

    func RefineTop(valueType: Type) {
        value := Head
        if value == null {
            throw new InvalidOperationException("Columnar code-plan evaluation stack underflowed.")
        }
        refined := new ColumnarCodePlanStackNode(valueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, value.Previous)
        // A child fragment is a semantic type boundary, not a new evaluation-stack value.
        // Preserve dup provenance across the refinement so initializer stores can still prove
        // that their receiver is the duplicate of the enclosing construction result.
        refined.DuplicateOf = value.DuplicateOf
        Head = refined
    }

    func IsPlanLocalAssigned(localIndex: int): bool {
        wordIndex := localIndex >> 6
        bitIndex := localIndex & 63
        mask := (ulong)1 << bitIndex
        return (AssignedPlanLocalWords[wordIndex] & mask) != (ulong)0
    }

    func MarkPlanLocalAssigned(localIndex: int) {
        wordIndex := localIndex >> 6
        bitIndex := localIndex & 63
        mask := (ulong)1 << bitIndex
        AssignedPlanLocalWords[wordIndex] = AssignedPlanLocalWords[wordIndex] | mask
    }

    func RecordPlanLocalPointer(localIndex: int, valueKind: int, addressIndex: int) {
        PlanLocalPointerKinds[localIndex] = valueKind
        PlanLocalPointerAddressIndices[localIndex] = addressIndex
    }
}

// Recursive-plan validation is deliberately split from execution. Every structural, reflection,
// control-flow, pool-usage, and stack-type fact is proven before the first ILGenerator call.
// Execution then uses a closed, explicit opcode mapping; it never reflects over OpCodes and never
// calls back into the legacy emitter.
class ColumnarCodePlanExecutor {
    static func Execute(plan: ColumnarCodePlan, il: ILGenerator) {
        Execute(plan, il, null)
    }

    static func Execute(plan: ColumnarCodePlan, il: ILGenerator, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger?) {
        Validate(plan)
        if il == null {
            throw new InvalidOperationException("Columnar code-plan IL generator cannot be null.")
        }
        // 015-B8 — A MIRRORED PLAN IS VOCABULARY, NOT STORAGE, SO IT CAN NEVER BE REPLAYED. Both replay
        // paths call `il.DeclareLocal` once per pool entry, in pool order, which is precisely what makes
        // "pool index i is slot i" true for a body the driver claims end to end. A mirror would declare a
        // slot the body never uses and break that identity silently. Every scratch that arms a mirror is
        // validated-or-inspected and thrown away, so this bar costs nothing and closes the one way a
        // typing convenience could reach emitted IL.
        if plan.HasPlanLocalMirror() || plan.HasTypedStandIn() {
            throw new InvalidOperationException("A code plan that mirrors plan locals or holds a typed stand-in is a type-discovery scratch and cannot be executed.")
        }

        if plan.SchemaVersion == ColumnarCodePlanContract.CurrentSchemaVersion() {
            ExecuteV1(plan, il)
            return
        }
        if plan.SchemaVersion == ColumnarCodePlanContract.RecursiveSchemaVersion() {
            ExecuteV2(plan, il, modifiedMemberReferences)
            return
        }
        if plan.SchemaVersion == ColumnarCodePlanContract.MethodBodySchemaVersion() {
            ExecuteMethodBody(plan, il, modifiedMemberReferences)
            return
        }
        ExecuteV3(plan, il, modifiedMemberReferences)
    }

    static func Validate(plan: ColumnarCodePlan) {
        if plan == null {
            throw new InvalidOperationException("Columnar code plan cannot be null.")
        }

        plan.ValidateSealedStructure()
        if plan.SchemaVersion == ColumnarCodePlanContract.RecursiveSchemaVersion() {
            ValidateV2Semantics(plan)
        } else if plan.SchemaVersion == ColumnarCodePlanContract.ScalarSchemaVersion() {
            ValidateV3Semantics(plan)
        } else if plan.SchemaVersion == ColumnarCodePlanContract.MethodBodySchemaVersion() {
            ValidateMethodBodySemantics(plan)
        }
    }

    static func ExecuteMethodBody(plan: ColumnarCodePlan, il: ILGenerator) {
        ExecuteMethodBody(plan, il, null)
    }

    static func ExecuteMethodBody(plan: ColumnarCodePlan, il: ILGenerator, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger?) {
        // Consume at the same pre-emission boundary as the recursive schemas: a failed declaration or
        // emit must never leave a method body replayable.
        plan.ConsumeMethodBody()
        ExecuteMethodBodyRows(plan, il, modifiedMemberReferences)
    }

    // Replay a flat method body. Labels are pre-declared so both forward and backward branches resolve;
    // the structured region operations map to the ILGenerator region calls, with BeginExceptionBlock's
    // returned end label written into its operand slot so `leave` rows can target it.
    static func ExecuteMethodBodyRows(plan: ColumnarCodePlan, il: ILGenerator, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger?) {
        planLocals := new LocalBuilder[](plan.PlanLocalCount)
        i := 0
        while i < plan.PlanLocalCount {
            planLocals[i] = il.DeclareLocal(plan.Types[plan.PlanLocalTypeIndices[i]])
            i += 1
        }

        labels := new Label[](plan.LabelCount)
        i = 0
        while i < plan.LabelCount {
            labels[i] = il.DefineLabel()
            i += 1
        }

        i = 0
        while i < plan.OperationCount {
            operationKind := plan.OperationKinds[i]
            if operationKind == ColumnarCodePlanContract.MarkLabelOperation() {
                il.MarkLabel(labels[plan.OperandIndices[i]])
            } else if operationKind == ColumnarCodePlanContract.BeginExceptionBlockOperation() {
                labels[plan.OperandIndices[i]] = il.BeginExceptionBlock()
            } else if operationKind == ColumnarCodePlanContract.BeginFinallyBlockOperation() {
                il.BeginFinallyBlock()
            } else if operationKind == ColumnarCodePlanContract.BeginFaultBlockOperation() {
                il.BeginFaultBlock()
            } else if operationKind == ColumnarCodePlanContract.BeginCatchBlockOperation() {
                il.BeginCatchBlock(plan.Types[plan.OperandIndices[i]])
            } else if operationKind == ColumnarCodePlanContract.BeginExceptFilterBlockOperation() {
                il.BeginExceptFilterBlock()
            } else if operationKind == ColumnarCodePlanContract.BeginFilteredCatchBlockOperation() {
                il.BeginCatchBlock(null)
            } else if operationKind == ColumnarCodePlanContract.EndExceptionBlockOperation() {
                il.EndExceptionBlock()
            } else {
                EmitInstruction(plan, il, planLocals, labels, i, modifiedMemberReferences)
            }
            i += 1
        }
    }

    static func ExecuteV1(plan: ColumnarCodePlan, il: ILGenerator) {
        opCodeValue := plan.OpCodeValues[0]
        if opCodeValue == ColumnarCodePlanContract.LdcI4_0() {
            il.Emit(OpCodes.Ldc_I4_0)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_1() {
            il.Emit(OpCodes.Ldc_I4_1)
        }
    }

    static func ExecuteV2(plan: ColumnarCodePlan, il: ILGenerator, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger?) {
        // Trusted execution-context boundary: argument ordinals/types and ambient LocalBuilders
        // are captured by the N# planner from this same live method emitter. Public
        // Reflection.Emit exposes neither an ILGenerator target signature nor a LocalBuilder owner,
        // so those two associations cannot be rediscovered here. The plan is exclusively owned by
        // this compiler pipeline from validation through emission; concurrent mutation/replay is
        // outside this internal contract until schema ownership gains a first-class method context.
        // Validation has already completed. Consume before the first ILGenerator mutation so a
        // declaration or emission failure can never make this plan replayable.
        plan.ConsumeV2()
        ExecuteRecursiveRows(plan, il, modifiedMemberReferences)
    }

    static func ExecuteV3(plan: ColumnarCodePlan, il: ILGenerator, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger?) {
        // Consume at the same pre-emission boundary as schema v2. A failed declaration or emit
        // must never leave a scalar plan replayable.
        plan.ConsumeV3()
        ExecuteRecursiveRows(plan, il, modifiedMemberReferences)
    }

    static func ExecuteRecursiveRows(plan: ColumnarCodePlan, il: ILGenerator, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger?) {
        planLocals := new LocalBuilder[](plan.PlanLocalCount)
        i := 0
        while i < plan.PlanLocalCount {
            planLocals[i] = il.DeclareLocal(plan.Types[plan.PlanLocalTypeIndices[i]])
            i += 1
        }

        labels := new Label[](plan.LabelCount)
        i = 0
        while i < plan.LabelCount {
            labels[i] = il.DefineLabel()
            i += 1
        }

        i = 0
        while i < plan.OperationCount {
            if plan.OperationKinds[i] == ColumnarCodePlanContract.MarkLabelOperation() {
                il.MarkLabel(labels[plan.OperandIndices[i]])
            } else {
                EmitInstruction(plan, il, planLocals, labels, i, modifiedMemberReferences)
            }
            i += 1
        }
    }

    static func EmitInstruction(plan: ColumnarCodePlan, il: ILGenerator, planLocals: LocalBuilder[], labels: Label[], operationIndex: int, modifiedMemberReferences: ColumnarModifiedMemberReferenceLedger?) {
        opCodeValue := plan.OpCodeValues[operationIndex]
        operandKind := plan.OperandKinds[operationIndex]
        operandIndex := plan.OperandIndices[operationIndex]

        if operandKind == ColumnarCodePlanContract.NoOperand() {
            EmitWithoutOperand(il, opCodeValue)
        } else if operandKind == ColumnarCodePlanContract.Int32Operand() {
            il.Emit(OpCodes.Ldc_I4, plan.Int32Values[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.Int64Operand() {
            il.Emit(OpCodes.Ldc_I8, plan.Int64Values[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.SingleOperand() {
            il.Emit(OpCodes.Ldc_R4, plan.SingleValues[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.DoubleOperand() {
            il.Emit(OpCodes.Ldc_R8, plan.DoubleValues[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.StringOperand() {
            il.Emit(OpCodes.Ldstr, plan.StringValues[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.ArgumentOperand() {
            EmitArgument(il, opCodeValue, plan.ArgumentOrdinals[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.AmbientLocalOperand() {
            EmitLocal(il, opCodeValue, plan.AmbientLocals[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.PlanLocalOperand() {
            EmitLocal(il, opCodeValue, planLocals[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.MethodOperand() {
            signatureSource := plan.MethodModifiedSignatureSources[operandIndex]
            if signatureSource != null {
                if modifiedMemberReferences == null {
                    throw new InvalidOperationException("A modified MemberRef method requires an emission ledger.")
                }
                modifiedMemberReferences.Record(
                    plan.MethodDeclaringTypes[operandIndex],
                    plan.Methods[operandIndex],
                    signatureSource,
                    plan.MethodParameterTypes[operandIndex],
                    plan.MethodReturnTypes[operandIndex]
                )
            }
            if opCodeValue == ColumnarCodePlanContract.Call() {
                il.Emit(OpCodes.Call, plan.Methods[operandIndex])
            } else if opCodeValue == ColumnarCodePlanContract.Ldftn() {
                il.Emit(OpCodes.Ldftn, plan.Methods[operandIndex])
            } else if opCodeValue == ColumnarCodePlanContract.Ldvirtftn() {
                il.Emit(OpCodes.Ldvirtftn, plan.Methods[operandIndex])
            } else {
                il.Emit(OpCodes.Callvirt, plan.Methods[operandIndex])
            }
        } else if operandKind == ColumnarCodePlanContract.ConstructorOperand() {
            il.Emit(OpCodes.Newobj, plan.Constructors[operandIndex])
        } else if operandKind == ColumnarCodePlanContract.FieldOperand() {
            if opCodeValue == ColumnarCodePlanContract.Ldsfld() {
                il.Emit(OpCodes.Ldsfld, plan.Fields[operandIndex])
            } else if opCodeValue == ColumnarCodePlanContract.Ldsflda() {
                il.Emit(OpCodes.Ldsflda, plan.Fields[operandIndex])
            } else if opCodeValue == ColumnarCodePlanContract.Stsfld() {
                il.Emit(OpCodes.Stsfld, plan.Fields[operandIndex])
            } else if opCodeValue == ColumnarCodePlanContract.Ldflda() {
                il.Emit(OpCodes.Ldflda, plan.Fields[operandIndex])
            } else if opCodeValue == ColumnarCodePlanContract.Stfld() {
                il.Emit(OpCodes.Stfld, plan.Fields[operandIndex])
            } else {
                il.Emit(OpCodes.Ldfld, plan.Fields[operandIndex])
            }
        } else if operandKind == ColumnarCodePlanContract.LabelOperand() {
            if opCodeValue == ColumnarCodePlanContract.Br() {
                il.Emit(OpCodes.Br, labels[operandIndex])
            } else if opCodeValue == ColumnarCodePlanContract.Brtrue() {
                il.Emit(OpCodes.Brtrue, labels[operandIndex])
            } else if opCodeValue == ColumnarCodePlanContract.Leave() {
                il.Emit(OpCodes.Leave, labels[operandIndex])
            } else {
                il.Emit(OpCodes.Brfalse, labels[operandIndex])
            }
        } else if operandKind == ColumnarCodePlanContract.TypeOperand() {
            operandType := plan.ValidatedTypeAt(operandIndex)
            if opCodeValue == ColumnarCodePlanContract.Ldtoken() {
                il.Emit(OpCodes.Ldtoken, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Box() {
                il.Emit(OpCodes.Box, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Castclass() {
                il.Emit(OpCodes.Castclass, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Isinst() {
                il.Emit(OpCodes.Isinst, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.UnboxAny() {
                il.Emit(OpCodes.Unbox_Any, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Constrained() {
                il.Emit(OpCodes.Constrained, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Initobj() {
                il.Emit(OpCodes.Initobj, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Ldobj() {
                il.Emit(OpCodes.Ldobj, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Stobj() {
                il.Emit(OpCodes.Stobj, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Ldelema() {
                il.Emit(OpCodes.Ldelema, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Newarr() {
                il.Emit(OpCodes.Newarr, operandType)
            } else if opCodeValue == ColumnarCodePlanContract.Stelem() {
                il.Emit(OpCodes.Stelem, operandType)
            } else {
                il.Emit(OpCodes.Ldelem, operandType)
            }
        }
    }

    // THE ARGUMENT ROW IS ONE ROW AND FOUR ENCODINGS. `Emit(OpCode, LocalBuilder)` narrows locals to
    // their short forms by itself, so a plan's local rows already match hand-written IL byte for byte —
    // but `Emit(OpCode, short)` does NOT narrow `Ldarg`: it writes the two-byte `0xFE 0x09` form
    // verbatim. Narrowing is therefore an EXECUTOR concern here exactly as it is an ILGenerator concern
    // for locals, and the plan row stays `Ldarg` with an ArgumentOperand — no new row constant exists
    // for the short forms, because the row's IDENTITY did not change, only its encoding.
    //
    // Ordinals 4..255 keep the long form in this code-plan executor. The external binding surface now
    // carries `Ldarg_S` plus its byte operand for the separately owned argument-instruction helper,
    // while this row still identifies `Ldarg` and preserves its established plan encoding. A planned
    // body with four or more argument slots is therefore two bytes per load larger than the hand-written
    // IL it replaces — correct, and unchanged by that prerequisite.
    //
    // `Ldarga` also keeps the plan row's long form regardless of ordinal; the newly admitted
    // `Ldarga_S` belongs to the separately owned direct argument helper.
    static func EmitArgument(il: ILGenerator, opCodeValue: short, ordinal: int) {
        if opCodeValue == ColumnarCodePlanContract.Ldarga() {
            il.Emit(OpCodes.Ldarga, (short)ordinal)
        } else if ordinal == 0 {
            il.Emit(OpCodes.Ldarg_0)
        } else if ordinal == 1 {
            il.Emit(OpCodes.Ldarg_1)
        } else if ordinal == 2 {
            il.Emit(OpCodes.Ldarg_2)
        } else if ordinal == 3 {
            il.Emit(OpCodes.Ldarg_3)
        } else {
            il.Emit(OpCodes.Ldarg, (short)ordinal)
        }
    }

    static func EmitWithoutOperand(il: ILGenerator, opCodeValue: short) {
        if opCodeValue == ColumnarCodePlanContract.Ldnull() {
            il.Emit(OpCodes.Ldnull)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_M1() {
            il.Emit(OpCodes.Ldc_I4_M1)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_0() {
            il.Emit(OpCodes.Ldc_I4_0)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_1() {
            il.Emit(OpCodes.Ldc_I4_1)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_2() {
            il.Emit(OpCodes.Ldc_I4_2)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_3() {
            il.Emit(OpCodes.Ldc_I4_3)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_4() {
            il.Emit(OpCodes.Ldc_I4_4)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_5() {
            il.Emit(OpCodes.Ldc_I4_5)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_6() {
            il.Emit(OpCodes.Ldc_I4_6)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_7() {
            il.Emit(OpCodes.Ldc_I4_7)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4_8() {
            il.Emit(OpCodes.Ldc_I4_8)
        } else if opCodeValue == ColumnarCodePlanContract.Dup() {
            il.Emit(OpCodes.Dup)
        } else if opCodeValue == ColumnarCodePlanContract.Add() {
            il.Emit(OpCodes.Add)
        } else if opCodeValue == ColumnarCodePlanContract.Sub() {
            il.Emit(OpCodes.Sub)
        } else if opCodeValue == ColumnarCodePlanContract.Mul() {
            il.Emit(OpCodes.Mul)
        } else if opCodeValue == ColumnarCodePlanContract.Div() {
            il.Emit(OpCodes.Div)
        } else if opCodeValue == ColumnarCodePlanContract.DivUn() {
            il.Emit(OpCodes.Div_Un)
        } else if opCodeValue == ColumnarCodePlanContract.Rem() {
            il.Emit(OpCodes.Rem)
        } else if opCodeValue == ColumnarCodePlanContract.RemUn() {
            il.Emit(OpCodes.Rem_Un)
        } else if opCodeValue == ColumnarCodePlanContract.And() {
            il.Emit(OpCodes.And)
        } else if opCodeValue == ColumnarCodePlanContract.Or() {
            il.Emit(OpCodes.Or)
        } else if opCodeValue == ColumnarCodePlanContract.Xor() {
            il.Emit(OpCodes.Xor)
        } else if opCodeValue == ColumnarCodePlanContract.Shl() {
            il.Emit(OpCodes.Shl)
        } else if opCodeValue == ColumnarCodePlanContract.Shr() {
            il.Emit(OpCodes.Shr)
        } else if opCodeValue == ColumnarCodePlanContract.ShrUn() {
            il.Emit(OpCodes.Shr_Un)
        } else if opCodeValue == ColumnarCodePlanContract.AddOvf() {
            il.Emit(OpCodes.Add_Ovf)
        } else if opCodeValue == ColumnarCodePlanContract.AddOvfUn() {
            il.Emit(OpCodes.Add_Ovf_Un)
        } else if opCodeValue == ColumnarCodePlanContract.MulOvf() {
            il.Emit(OpCodes.Mul_Ovf)
        } else if opCodeValue == ColumnarCodePlanContract.MulOvfUn() {
            il.Emit(OpCodes.Mul_Ovf_Un)
        } else if opCodeValue == ColumnarCodePlanContract.SubOvf() {
            il.Emit(OpCodes.Sub_Ovf)
        } else if opCodeValue == ColumnarCodePlanContract.SubOvfUn() {
            il.Emit(OpCodes.Sub_Ovf_Un)
        } else if opCodeValue == ColumnarCodePlanContract.Cgt() {
            il.Emit(OpCodes.Cgt)
        } else if opCodeValue == ColumnarCodePlanContract.CgtUn() {
            il.Emit(OpCodes.Cgt_Un)
        } else if opCodeValue == ColumnarCodePlanContract.Clt() {
            il.Emit(OpCodes.Clt)
        } else if opCodeValue == ColumnarCodePlanContract.CltUn() {
            il.Emit(OpCodes.Clt_Un)
        } else if opCodeValue == ColumnarCodePlanContract.Neg() {
            il.Emit(OpCodes.Neg)
        } else if opCodeValue == ColumnarCodePlanContract.Not() {
            il.Emit(OpCodes.Not)
        } else if opCodeValue == ColumnarCodePlanContract.Ceq() {
            il.Emit(OpCodes.Ceq)
        } else if opCodeValue == ColumnarCodePlanContract.LdindRef() {
            il.Emit(OpCodes.Ldind_Ref)
        } else if opCodeValue == ColumnarCodePlanContract.LdindI1() {
            il.Emit(OpCodes.Ldind_I1)
        } else if opCodeValue == ColumnarCodePlanContract.LdindU1() {
            il.Emit(OpCodes.Ldind_U1)
        } else if opCodeValue == ColumnarCodePlanContract.LdindI2() {
            il.Emit(OpCodes.Ldind_I2)
        } else if opCodeValue == ColumnarCodePlanContract.LdindU2() {
            il.Emit(OpCodes.Ldind_U2)
        } else if opCodeValue == ColumnarCodePlanContract.LdindI4() {
            il.Emit(OpCodes.Ldind_I4)
        } else if opCodeValue == ColumnarCodePlanContract.LdindU4() {
            il.Emit(OpCodes.Ldind_U4)
        } else if opCodeValue == ColumnarCodePlanContract.LdindI8() {
            il.Emit(OpCodes.Ldind_I8)
        } else if opCodeValue == ColumnarCodePlanContract.LdindR4() {
            il.Emit(OpCodes.Ldind_R4)
        } else if opCodeValue == ColumnarCodePlanContract.LdindR8() {
            il.Emit(OpCodes.Ldind_R8)
        } else if opCodeValue == ColumnarCodePlanContract.ConvI4() {
            il.Emit(OpCodes.Conv_I4)
        } else if opCodeValue == ColumnarCodePlanContract.ConvI8() {
            il.Emit(OpCodes.Conv_I8)
        } else if opCodeValue == ColumnarCodePlanContract.ConvR4() {
            il.Emit(OpCodes.Conv_R4)
        } else if opCodeValue == ColumnarCodePlanContract.ConvR8() {
            il.Emit(OpCodes.Conv_R8)
        } else if opCodeValue == ColumnarCodePlanContract.ConvI1() {
            il.Emit(OpCodes.Conv_I1)
        } else if opCodeValue == ColumnarCodePlanContract.ConvI2() {
            il.Emit(OpCodes.Conv_I2)
        } else if opCodeValue == ColumnarCodePlanContract.ConvU1() {
            il.Emit(OpCodes.Conv_U1)
        } else if opCodeValue == ColumnarCodePlanContract.ConvU2() {
            il.Emit(OpCodes.Conv_U2)
        } else if opCodeValue == ColumnarCodePlanContract.ConvU4() {
            il.Emit(OpCodes.Conv_U4)
        } else if opCodeValue == ColumnarCodePlanContract.ConvU8() {
            il.Emit(OpCodes.Conv_U8)
        } else if opCodeValue == ColumnarCodePlanContract.ConvRUn() {
            il.Emit(OpCodes.Conv_R_Un)
        } else if opCodeValue == ColumnarCodePlanContract.Ldlen() {
            il.Emit(OpCodes.Ldlen)
        } else if opCodeValue == ColumnarCodePlanContract.LdelemU1() {
            il.Emit(OpCodes.Ldelem_U1)
        } else if opCodeValue == ColumnarCodePlanContract.LdelemU2() {
            il.Emit(OpCodes.Ldelem_U2)
        } else if opCodeValue == ColumnarCodePlanContract.LdelemI4() {
            il.Emit(OpCodes.Ldelem_I4)
        } else if opCodeValue == ColumnarCodePlanContract.LdelemU4() {
            il.Emit(OpCodes.Ldelem_U4)
        } else if opCodeValue == ColumnarCodePlanContract.LdelemI8() {
            il.Emit(OpCodes.Ldelem_I8)
        } else if opCodeValue == ColumnarCodePlanContract.LdelemR4() {
            il.Emit(OpCodes.Ldelem_R4)
        } else if opCodeValue == ColumnarCodePlanContract.LdelemR8() {
            il.Emit(OpCodes.Ldelem_R8)
        } else if opCodeValue == ColumnarCodePlanContract.LdelemRef() {
            il.Emit(OpCodes.Ldelem_Ref)
        } else if opCodeValue == ColumnarCodePlanContract.StelemI1() {
            il.Emit(OpCodes.Stelem_I1)
        } else if opCodeValue == ColumnarCodePlanContract.StelemI2() {
            il.Emit(OpCodes.Stelem_I2)
        } else if opCodeValue == ColumnarCodePlanContract.StelemI4() {
            il.Emit(OpCodes.Stelem_I4)
        } else if opCodeValue == ColumnarCodePlanContract.StelemI8() {
            il.Emit(OpCodes.Stelem_I8)
        } else if opCodeValue == ColumnarCodePlanContract.StelemR4() {
            il.Emit(OpCodes.Stelem_R4)
        } else if opCodeValue == ColumnarCodePlanContract.StelemR8() {
            il.Emit(OpCodes.Stelem_R8)
        } else if opCodeValue == ColumnarCodePlanContract.StelemRef() {
            il.Emit(OpCodes.Stelem_Ref)
        } else if opCodeValue == ColumnarCodePlanContract.Ret() {
            il.Emit(OpCodes.Ret)
        } else if opCodeValue == ColumnarCodePlanContract.Throw() {
            il.Emit(OpCodes.Throw)
        } else if opCodeValue == ColumnarCodePlanContract.Rethrow() {
            il.Emit(OpCodes.Rethrow)
        } else if opCodeValue == ColumnarCodePlanContract.Pop() {
            il.Emit(OpCodes.Pop)
        }
    }

    static func EmitLocal(il: ILGenerator, opCodeValue: short, local: LocalBuilder) {
        if opCodeValue == ColumnarCodePlanContract.Ldloc() {
            il.Emit(OpCodes.Ldloc, local)
        } else if opCodeValue == ColumnarCodePlanContract.Ldloca() {
            il.Emit(OpCodes.Ldloca, local)
        } else {
            il.Emit(OpCodes.Stloc, local)
        }
    }

    static func ValidateV2Semantics(plan: ColumnarCodePlan) {
        ValidateRecursiveSemantics(plan, false)
    }

    static func ValidateV3Semantics(plan: ColumnarCodePlan) {
        ValidateRecursiveSemantics(plan, true)
    }

    // Method-body (schema v4) validation. Unlike the expression schemas, a method body is a flat stream
    // that terminates on every reachable path (ret/throw/leave), permits backward branches (loops), and
    // carries balanced exception regions. The pool checks are shared; control flow and stack discipline
    // are proven by a stack-height fixpoint over a label/region pre-pass.
    static func ValidateMethodBodySemantics(plan: ColumnarCodePlan) {
        schemaName := "Schema-v4"
        ValidateValuePools(plan, schemaName, true)

        n := plan.OperationCount
        if plan.LabelCount > n {
            throw new InvalidOperationException(schemaName + " label count exceeds its operation-row bound.")
        }

        labelMarkIndex := new int[](plan.LabelCount)
        labelLeaveTarget := new int[](plan.LabelCount)
        insideRegion := new bool[](n)
        k := 0
        while k < plan.LabelCount {
            labelMarkIndex[k] = -1
            labelLeaveTarget[k] = -1
            k += 1
        }

        usedTypes := new bool[](plan.TypeCount)
        usedInt32 := new bool[](plan.Int32Count)
        usedInt64 := new bool[](plan.Int64Count)
        usedSingle := new bool[](plan.SingleCount)
        usedDouble := new bool[](plan.DoubleCount)
        usedStrings := new bool[](plan.StringCount)
        usedArguments := new bool[](plan.ArgumentCount)
        usedAmbientLocals := new bool[](plan.AmbientLocalCount)
        usedMethods := new bool[](plan.MethodCount)
        usedConstructors := new bool[](plan.ConstructorCount)
        usedFields := new bool[](plan.FieldCount)
        usedPlanLocals := new bool[](plan.PlanLocalCount)
        k = 0
        while k < plan.ArgumentCount {
            usedTypes[plan.ArgumentTypeIndices[k]] = true
            k += 1
        }
        k = 0
        while k < plan.PlanLocalCount {
            usedTypes[plan.PlanLocalTypeIndices[k]] = true
            k += 1
        }

        // Label classification + exception-region matching. Each label is either marked once by a
        // MarkLabel row or bound once as the end label of a BeginExceptionBlock (leave targets it). A
        // region's begin/handler/end must nest in balance, and every op between a begin and its end is
        // "inside a protected region" (ret is invalid there; leave is the only exit).
        regionLabelStack := new int[](n + 1)
        regionHandlerStarted := new bool[](n + 1)
        regionTerminalHandler := new bool[](n + 1)
        regionFilterOpen := new bool[](n + 1)
        regionTop := 0
        depth := 0
        i := 0
        while i < n {
            insideRegion[i] = depth > 0
            operationKind := plan.OperationKinds[i]
            operandKind := plan.OperandKinds[i]
            operandIndex := plan.OperandIndices[i]

            if operandKind == ColumnarCodePlanContract.TypeOperand() {
                usedTypes[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.Int32Operand() {
                usedInt32[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.Int64Operand() {
                usedInt64[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.SingleOperand() {
                usedSingle[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.DoubleOperand() {
                usedDouble[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.StringOperand() {
                usedStrings[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.ArgumentOperand() {
                usedArguments[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.AmbientLocalOperand() {
                usedAmbientLocals[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.MethodOperand() {
                usedMethods[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.ConstructorOperand() {
                usedConstructors[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.FieldOperand() {
                usedFields[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.PlanLocalOperand() {
                usedPlanLocals[operandIndex] = true
            }

            if operationKind == ColumnarCodePlanContract.MarkLabelOperation() {
                if labelMarkIndex[operandIndex] >= 0 || labelLeaveTarget[operandIndex] >= 0 {
                    throw new InvalidOperationException(schemaName + " label must be marked or region-bound at most once.")
                }
                labelMarkIndex[operandIndex] = i
            } else if operationKind == ColumnarCodePlanContract.BeginExceptionBlockOperation() {
                if labelMarkIndex[operandIndex] >= 0 || labelLeaveTarget[operandIndex] >= 0 {
                    throw new InvalidOperationException(schemaName + " exception-block end label must be bound once.")
                }
                regionLabelStack[regionTop] = operandIndex
                regionHandlerStarted[regionTop] = false
                regionTerminalHandler[regionTop] = false
                regionFilterOpen[regionTop] = false
                regionTop += 1
                depth += 1
            } else if operationKind == ColumnarCodePlanContract.BeginCatchBlockOperation() {
                // A region may declare SEVERAL catch handlers, and a `finally` may follow them; what
                // it may not do is declare a handler after the terminal one, because `finally`/`fault`
                // close the region's handler list.
                if regionTop == 0 || regionTerminalHandler[regionTop - 1] || regionFilterOpen[regionTop - 1] {
                    throw new InvalidOperationException(schemaName + " a catch handler must open one enclosing try region that has no finally or fault handler yet.")
                }
                regionHandlerStarted[regionTop - 1] = true
            } else if operationKind == ColumnarCodePlanContract.BeginExceptFilterBlockOperation() {
                if regionTop == 0 || regionTerminalHandler[regionTop - 1] || regionFilterOpen[regionTop - 1] {
                    throw new InvalidOperationException(schemaName + " an exception filter must open one enclosing try region with no active filter or terminal handler.")
                }
                regionHandlerStarted[regionTop - 1] = true
                regionFilterOpen[regionTop - 1] = true
            } else if operationKind == ColumnarCodePlanContract.BeginFilteredCatchBlockOperation() {
                if regionTop == 0 || !regionFilterOpen[regionTop - 1] {
                    throw new InvalidOperationException(schemaName + " a filtered catch handler must close an open exception filter.")
                }
                regionFilterOpen[regionTop - 1] = false
            } else if operationKind == ColumnarCodePlanContract.BeginFinallyBlockOperation() || operationKind == ColumnarCodePlanContract.BeginFaultBlockOperation() {
                if regionTop == 0 || regionTerminalHandler[regionTop - 1] || regionFilterOpen[regionTop - 1] {
                    throw new InvalidOperationException(schemaName + " a finally or fault handler must open one enclosing try region and be its last handler.")
                }
                regionHandlerStarted[regionTop - 1] = true
                regionTerminalHandler[regionTop - 1] = true
            } else if operationKind == ColumnarCodePlanContract.EndExceptionBlockOperation() {
                if regionTop == 0 || !regionHandlerStarted[regionTop - 1] || regionFilterOpen[regionTop - 1] {
                    throw new InvalidOperationException(schemaName + " exception region must open a handler before it ends.")
                }
                regionTop -= 1
                depth -= 1
                labelLeaveTarget[regionLabelStack[regionTop]] = i + 1
            }
            i += 1
        }

        if regionTop != 0 || depth != 0 {
            throw new InvalidOperationException(schemaName + " exception regions are unbalanced.")
        }

        k = 0
        while k < plan.LabelCount {
            if labelMarkIndex[k] < 0 && labelLeaveTarget[k] < 0 {
                throw new InvalidOperationException(schemaName + " label is never marked or region-bound.")
            }
            k += 1
        }

        ValidateAllUsed(usedTypes, "type", schemaName)
        ValidateAllUsed(usedInt32, "Int32", schemaName)
        ValidateAllUsed(usedInt64, "Int64", schemaName)
        ValidateAllUsed(usedSingle, "Single", schemaName)
        ValidateAllUsed(usedDouble, "Double", schemaName)
        ValidateAllUsed(usedStrings, "String", schemaName)
        ValidateAllUsed(usedArguments, "argument", schemaName)
        ValidateAllUsed(usedAmbientLocals, "ambient local", schemaName)
        ValidateAllUsed(usedMethods, "method", schemaName)
        ValidateAllUsed(usedConstructors, "constructor", schemaName)
        ValidateAllUsed(usedFields, "field", schemaName)
        ValidatePlanLocalsUsed(plan, usedPlanLocals, schemaName)

        ValidateMethodBodyStack(plan, schemaName, labelMarkIndex, labelLeaveTarget, insideRegion)
    }

    // Stack-height dataflow to a fixpoint. Heights are set once per operation and merged across every
    // control-flow edge (forward and backward); a disagreement is a plan bug. Terminators (ret/throw)
    // end a path; leave empties the stack and branches; region boundaries require an empty stack. Every
    // operation must be reachable and no path may fall off the final instruction.
    static func ValidateMethodBodyStack(plan: ColumnarCodePlan, schemaName: string, labelMarkIndex: int[], labelLeaveTarget: int[], insideRegion: bool[]) {
        n := plan.OperationCount
        heights := new int[](n + 1)
        i := 0
        while i <= n {
            heights[i] = -1
            i += 1
        }
        heights[0] = 0
        // A finally/fault handler is entered by the runtime (on exception, or when a `leave` exits the
        // protected try), not by static fall-through — its try body may exit via `leave` and never reach
        // the handler op in the flat stream. Seed each handler start as a reachable entry at empty stack.
        //
        // A REGION END IS SEEDED FOR THE SAME REASON AND IT IS NOT THE SAME FACT. `EndExceptionBlock`
        // writes no instruction of its own: it closes the clause and marks the region's end label,
        // which every `leave` out of the region targets DIRECTLY (the leave merges into the row AFTER
        // this one). So a region whose last handler ends in `throw` — or in `rethrow` — leaves this row
        // with nothing falling into it, and calling that "unreachable code" would refuse a perfectly
        // ordinary `catch { throw }`. The empty-stack requirement below still applies wherever a path
        // does fall into it.
        i = 0
        while i < n {
            if (plan.OperationKinds[i] == ColumnarCodePlanContract.BeginFinallyBlockOperation() || plan.OperationKinds[i] == ColumnarCodePlanContract.BeginFaultBlockOperation()) || plan.OperationKinds[i] == ColumnarCodePlanContract.BeginCatchBlockOperation() || plan.OperationKinds[i] == ColumnarCodePlanContract.BeginExceptFilterBlockOperation() || plan.OperationKinds[i] == ColumnarCodePlanContract.EndExceptionBlockOperation() {
                heights[i] = 0
            }
            i += 1
        }

        voidReturn := IsVoidType(plan.ResultType)
        changed := true
        while changed {
            changed = false
            i = 0
            while i < n {
                if heights[i] != -1 {
                    h := heights[i]
                    operationKind := plan.OperationKinds[i]
                    opCodeValue := plan.OpCodeValues[i]
                    operandIndex := plan.OperandIndices[i]

                    if operationKind == ColumnarCodePlanContract.MarkLabelOperation() {
                        changed = MergeMethodBodyHeight(heights, i + 1, h, schemaName) || changed
                    } else if operationKind == ColumnarCodePlanContract.BeginCatchBlockOperation() {
                        // The runtime enters a catch handler with the exception reference on the stack.
                        if h != 0 {
                            throw new InvalidOperationException(schemaName + " evaluation stack must be empty at an exception-region boundary.")
                        }
                        changed = MergeMethodBodyHeight(heights, i + 1, 1, schemaName) || changed
                    } else if operationKind == ColumnarCodePlanContract.BeginExceptFilterBlockOperation() {
                        if h != 0 {
                            throw new InvalidOperationException(schemaName + " evaluation stack must be empty at an exception-filter boundary.")
                        }
                        changed = MergeMethodBodyHeight(heights, i + 1, 1, schemaName) || changed
                    } else if operationKind == ColumnarCodePlanContract.BeginFilteredCatchBlockOperation() {
                        if h != 1 {
                            throw new InvalidOperationException(schemaName + " an exception filter must leave exactly one boolean result.")
                        }
                        changed = MergeMethodBodyHeight(heights, i + 1, 1, schemaName) || changed
                    } else if operationKind == ColumnarCodePlanContract.BeginExceptionBlockOperation() || operationKind == ColumnarCodePlanContract.BeginFinallyBlockOperation() || operationKind == ColumnarCodePlanContract.BeginFaultBlockOperation() || operationKind == ColumnarCodePlanContract.EndExceptionBlockOperation() {
                        if h != 0 {
                            throw new InvalidOperationException(schemaName + " evaluation stack must be empty at an exception-region boundary.")
                        }
                        changed = MergeMethodBodyHeight(heights, i + 1, 0, schemaName) || changed
                    } else if opCodeValue == ColumnarCodePlanContract.Ret() {
                        if insideRegion[i] {
                            throw new InvalidOperationException(schemaName + " `ret` cannot appear inside a protected region; use `leave`.")
                        }
                        expected := voidReturn ? 0 : 1
                        if h != expected {
                            throw new InvalidOperationException(schemaName + " `ret` leaves the wrong stack height for the return type.")
                        }
                    } else if opCodeValue == ColumnarCodePlanContract.Throw() {
                        if h < 1 {
                            throw new InvalidOperationException(schemaName + " `throw` requires an exception reference on the stack.")
                        }
                    } else if opCodeValue == ColumnarCodePlanContract.Rethrow() {
                        // `rethrow` reads nothing from the evaluation stack, and the CLR requires the
                        // stack to be empty where it stands — the exception it re-raises belongs to
                        // the handler's frame, not to any value the body computed.
                        if h != 0 {
                            throw new InvalidOperationException(schemaName + " evaluation stack must be empty at a `rethrow`.")
                        }
                    } else if opCodeValue == ColumnarCodePlanContract.Leave() {
                        if h != 0 {
                            throw new InvalidOperationException(schemaName + " evaluation stack must be empty before a `leave`.")
                        }
                        target := MethodBodyLabelTarget(labelMarkIndex, labelLeaveTarget, operandIndex, schemaName)
                        changed = MergeMethodBodyHeight(heights, target, 0, schemaName) || changed
                    } else if opCodeValue == ColumnarCodePlanContract.Br() {
                        target := MethodBodyLabelTarget(labelMarkIndex, labelLeaveTarget, operandIndex, schemaName)
                        changed = MergeMethodBodyHeight(heights, target, h, schemaName) || changed
                    } else if opCodeValue == ColumnarCodePlanContract.Brtrue() || opCodeValue == ColumnarCodePlanContract.Brfalse() {
                        if h < 1 {
                            throw new InvalidOperationException(schemaName + " conditional branch requires a value on the stack.")
                        }
                        target := MethodBodyLabelTarget(labelMarkIndex, labelLeaveTarget, operandIndex, schemaName)
                        changed = MergeMethodBodyHeight(heights, target, h - 1, schemaName) || changed
                        changed = MergeMethodBodyHeight(heights, i + 1, h - 1, schemaName) || changed
                    } else {
                        delta := MethodBodyStackDelta(plan, i)
                        next := h + delta
                        if next < 0 {
                            throw new InvalidOperationException(schemaName + " instruction underflows the evaluation stack.")
                        }
                        changed = MergeMethodBodyHeight(heights, i + 1, next, schemaName) || changed
                    }
                }
                i += 1
            }
        }

        if heights[n] != -1 {
            throw new InvalidOperationException(schemaName + " method body must not fall through its final instruction; end every path with ret/throw/leave.")
        }
        i = 0
        while i < n {
            if heights[i] == -1 {
                throw new InvalidOperationException(schemaName + " method body contains unreachable instructions.")
            }
            i += 1
        }
    }

    static func MergeMethodBodyHeight(heights: int[], target: int, height: int, schemaName: string): bool {
        if target < 0 || target >= heights.Length {
            throw new InvalidOperationException(schemaName + " branch targets an unmarked label.")
        }
        if heights[target] == -1 {
            heights[target] = height
            return true
        }
        if heights[target] != height {
            throw new InvalidOperationException(schemaName + " control-flow stack heights do not merge.")
        }
        return false
    }

    static func MethodBodyLabelTarget(labelMarkIndex: int[], labelLeaveTarget: int[], labelIndex: int, schemaName: string): int {
        if labelMarkIndex[labelIndex] >= 0 {
            return labelMarkIndex[labelIndex]
        }
        if labelLeaveTarget[labelIndex] >= 0 {
            return labelLeaveTarget[labelIndex]
        }
        throw new InvalidOperationException(schemaName + " branch targets an unmarked label.")
    }

    // Net evaluation-stack change of an ordinary value instruction (never a terminator, branch, or region
    // marker — those are handled by the caller). Calls and object creation read their arity from the
    // declared signature when present, otherwise from the live handle.
    static func MethodBodyStackDelta(plan: ColumnarCodePlan, i: int): int {
        opCodeValue := plan.OpCodeValues[i]
        operandKind := plan.OperandKinds[i]
        operandIndex := plan.OperandIndices[i]

        if operandKind == ColumnarCodePlanContract.Int32Operand() || operandKind == ColumnarCodePlanContract.Int64Operand() || operandKind == ColumnarCodePlanContract.SingleOperand() || operandKind == ColumnarCodePlanContract.DoubleOperand() || operandKind == ColumnarCodePlanContract.StringOperand() || operandKind == ColumnarCodePlanContract.ArgumentOperand() {
            return 1
        }
        if operandKind == ColumnarCodePlanContract.PlanLocalOperand() || operandKind == ColumnarCodePlanContract.AmbientLocalOperand() {
            if opCodeValue == ColumnarCodePlanContract.Stloc() {
                return -1
            }
            return 1
        }
        if operandKind == ColumnarCodePlanContract.FieldOperand() {
            if opCodeValue == ColumnarCodePlanContract.Ldsfld() || opCodeValue == ColumnarCodePlanContract.Ldsflda() {
                return 1
            }
            if opCodeValue == ColumnarCodePlanContract.Stsfld() {
                return -1
            }
            if opCodeValue == ColumnarCodePlanContract.Stfld() {
                return -2
            }
            return 0
        }
        if operandKind == ColumnarCodePlanContract.TypeOperand() {
            if opCodeValue == ColumnarCodePlanContract.Ldtoken() {
                return 1
            }
            // unbox.any pops the boxed reference and pushes the typed value: net zero. The fallback
            // below would give zero anyway, but a delta that is right only because it fell off the end
            // of a chain is not pinned, so it is stated.
            if opCodeValue == ColumnarCodePlanContract.UnboxAny() {
                return 0
            }
            // ldobj pops the address and pushes the value it addresses: net zero, stated for the same
            // reason.
            if opCodeValue == ColumnarCodePlanContract.Ldobj() {
                return 0
            }
            if opCodeValue == ColumnarCodePlanContract.Stobj() {
                return -2
            }
            if opCodeValue == ColumnarCodePlanContract.Initobj() {
                return -1
            }
            if opCodeValue == ColumnarCodePlanContract.Ldelem() || opCodeValue == ColumnarCodePlanContract.Ldelema() {
                return -1
            }
            if opCodeValue == ColumnarCodePlanContract.Stelem() {
                return -3
            }
            return 0
        }
        if operandKind == ColumnarCodePlanContract.MethodOperand() {
            // `ldftn` names a method without calling it: it reads no argument and leaves one value.
            if opCodeValue == ColumnarCodePlanContract.Ldftn() {
                return 1
            }
            // `ldvirtftn` reads the RECEIVER it selects the override from and leaves the pointer, so
            // the net effect on the stack is nothing.
            if opCodeValue == ColumnarCodePlanContract.Ldvirtftn() {
                return 0
            }
            return MethodBodyMethodDelta(plan, operandIndex)
        }
        if operandKind == ColumnarCodePlanContract.ConstructorOperand() {
            return MethodBodyConstructorDelta(plan, operandIndex)
        }
        return MethodBodyNoOperandDelta(opCodeValue)
    }

    static func MethodBodyMethodDelta(plan: ColumnarCodePlan, methodIndex: int): int {
        argCount := 0
        isStatic := false
        returnsVoid := true
        if plan.MethodUsesDeclaredSignature[methodIndex] {
            argCount = plan.MethodParameterTypes[methodIndex].Length
            isStatic = plan.MethodIsStatic[methodIndex]
            returnsVoid = IsVoidType(plan.MethodReturnTypes[methodIndex])
        } else {
            method := plan.Methods[methodIndex]
            argCount = method.GetParameters().Length
            isStatic = method.IsStatic
            returnsVoid = IsVoidType(method.ReturnType)
        }
        instanceCount := isStatic ? 0 : 1
        returnCount := returnsVoid ? 0 : 1
        return returnCount - argCount - instanceCount
    }

    static func MethodBodyConstructorDelta(plan: ColumnarCodePlan, constructorIndex: int): int {
        argCount := 0
        if plan.ConstructorUsesDeclaredSignature[constructorIndex] {
            argCount = plan.ConstructorParameterTypes[constructorIndex].Length
        } else {
            argCount = plan.Constructors[constructorIndex].GetParameters().Length
        }
        return 1 - argCount
    }

    static func MethodBodyNoOperandDelta(opCodeValue: short): int {
        if opCodeValue == ColumnarCodePlanContract.Ldnull() || opCodeValue == ColumnarCodePlanContract.Dup() || (opCodeValue >= ColumnarCodePlanContract.LdcI4_M1() && opCodeValue <= ColumnarCodePlanContract.LdcI4_8()) {
            return 1
        }
        if (opCodeValue >= ColumnarCodePlanContract.Add() && opCodeValue <= ColumnarCodePlanContract.ShrUn()) || (opCodeValue >= ColumnarCodePlanContract.AddOvf() && opCodeValue <= ColumnarCodePlanContract.SubOvfUn()) || opCodeValue == ColumnarCodePlanContract.Ceq() || opCodeValue == ColumnarCodePlanContract.Cgt() || opCodeValue == ColumnarCodePlanContract.CgtUn() || opCodeValue == ColumnarCodePlanContract.Clt() || opCodeValue == ColumnarCodePlanContract.CltUn() {
            return -1
        }
        if (opCodeValue >= ColumnarCodePlanContract.LdelemU1() && opCodeValue <= ColumnarCodePlanContract.LdelemRef()) {
            return -1
        }
        if (opCodeValue >= ColumnarCodePlanContract.StelemI1() && opCodeValue <= ColumnarCodePlanContract.StelemRef()) {
            return -3
        }
        // `pop` sits between dup and call in the single-byte encoding and belongs to no arithmetic
        // range, so it needs its own row: discarding a value is the only pop-one push-nothing shape.
        if opCodeValue == ColumnarCodePlanContract.Pop() {
            return -1
        }
        // Neg/Not, the conversion family, the typed byref loads, and ldlen are all pop-one push-one.
        return 0
    }

    static func ValidateRecursiveSemantics(plan: ColumnarCodePlan, scalarSchema: bool) {
        schemaName := scalarSchema ? "Schema-v3" : "Schema-v2"
        schemaNameLower := scalarSchema ? "schema-v3" : "schema-v2"
        ValidateValuePools(plan, schemaName, scalarSchema)
        // Labels have no backing schema column. Prove their maximum count before allocating any
        // label-indexed validation state: each valid label consumes one mark row and at least one
        // distinct branch row.
        if plan.LabelCount > plan.OperationCount / 2 {
            throw new InvalidOperationException(schemaName + " label count exceeds its operation-row bound.")
        }

        usedTypes := new bool[](plan.TypeCount)
        usedInt32 := new bool[](plan.Int32Count)
        usedInt64 := new bool[](scalarSchema ? plan.Int64Count : 0)
        usedSingle := new bool[](scalarSchema ? plan.SingleCount : 0)
        usedDouble := new bool[](scalarSchema ? plan.DoubleCount : 0)
        usedStrings := new bool[](scalarSchema ? plan.StringCount : 0)
        usedArguments := new bool[](plan.ArgumentCount)
        usedAmbientLocals := new bool[](plan.AmbientLocalCount)
        usedMethods := new bool[](plan.MethodCount)
        usedConstructors := new bool[](plan.ConstructorCount)
        usedFields := new bool[](plan.FieldCount)
        usedPlanLocals := new bool[](plan.PlanLocalCount)
        labelMarkIndices := new int[](plan.LabelCount)
        labelMarkOwners := new int[](plan.LabelCount)
        labelReferenced := new bool[](plan.LabelCount)

        i := 0
        while i < plan.LabelCount {
            labelMarkIndices[i] = -1
            labelMarkOwners[i] = -1
            i += 1
        }
        i = 0
        while i < plan.ArgumentCount {
            usedTypes[plan.ArgumentTypeIndices[i]] = true
            i += 1
        }
        i = 0
        while i < plan.PlanLocalCount {
            usedTypes[plan.PlanLocalTypeIndices[i]] = true
            i += 1
        }

        i = 0
        while i < plan.OperationCount {
            operandKind := plan.OperandKinds[i]
            operandIndex := plan.OperandIndices[i]
            if operandKind == ColumnarCodePlanContract.TypeOperand() {
                usedTypes[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.Int32Operand() {
                usedInt32[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.Int64Operand() {
                usedInt64[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.SingleOperand() {
                usedSingle[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.DoubleOperand() {
                usedDouble[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.StringOperand() {
                usedStrings[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.ArgumentOperand() {
                usedArguments[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.AmbientLocalOperand() {
                usedAmbientLocals[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.MethodOperand() {
                usedMethods[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.ConstructorOperand() {
                usedConstructors[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.FieldOperand() {
                usedFields[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.PlanLocalOperand() {
                usedPlanLocals[operandIndex] = true
            } else if operandKind == ColumnarCodePlanContract.LabelOperand() {
                if plan.OperationKinds[i] == ColumnarCodePlanContract.MarkLabelOperation() {
                    if labelMarkIndices[operandIndex] >= 0 {
                        throw new InvalidOperationException("A " + schemaNameLower + " label must be marked exactly once.")
                    }
                    labelMarkIndices[operandIndex] = i
                    labelMarkOwners[operandIndex] = plan.OperationOwnerFragmentIndices[i]
                } else {
                    labelReferenced[operandIndex] = true
                }
            }
            i += 1
        }

        i = 0
        while i < plan.OperationCount {
            if plan.OperandKinds[i] == ColumnarCodePlanContract.LabelOperand() && plan.OperationKinds[i] == ColumnarCodePlanContract.EmitInstructionOperation() {
                labelIndex := plan.OperandIndices[i]
                if labelMarkIndices[labelIndex] <= i {
                    throw new InvalidOperationException(schemaName + " branches must target a forward label.")
                }
                if labelMarkOwners[labelIndex] != plan.OperationOwnerFragmentIndices[i] {
                    throw new InvalidOperationException(schemaName + " branches and labels must have the same fragment owner.")
                }
            }
            i += 1
        }

        ValidateAllUsed(usedTypes, "type", schemaName)
        ValidateAllUsed(usedInt32, "Int32", schemaName)
        ValidateAllUsed(usedInt64, "Int64", schemaName)
        ValidateAllUsed(usedSingle, "Single", schemaName)
        ValidateAllUsed(usedDouble, "Double", schemaName)
        ValidateAllUsed(usedStrings, "String", schemaName)
        ValidateAllUsed(usedArguments, "argument", schemaName)
        ValidateAllUsed(usedAmbientLocals, "ambient local", schemaName)
        ValidateAllUsed(usedMethods, "method", schemaName)
        ValidateAllUsed(usedConstructors, "constructor", schemaName)
        ValidateAllUsed(usedFields, "field", schemaName)
        ValidatePlanLocalsUsed(plan, usedPlanLocals, schemaName)
        i = 0
        while i < plan.LabelCount {
            if labelMarkIndices[i] < 0 || !labelReferenced[i] {
                throw new InvalidOperationException("Every " + schemaNameLower + " label must be marked once and referenced by a branch.")
            }
            i += 1
        }

        ValidateControlFlowAndFragments(plan, labelMarkIndices, schemaName, schemaNameLower)
    }

    static func ValidateValuePools(plan: ColumnarCodePlan, schemaName: string, allowVoidMethodReturns: bool) {
        metadataOnlyTypes := MetadataOnlyTypePoolRows(plan)
        i := 0
        while i < plan.TypeCount {
            if IsManagedPointerPlanLocalTypeRow(plan, i) {
                ValidatePlanLocalType(plan.ValidatedTypeAt(i), schemaName)
            } else if metadataOnlyTypes[i] {
                ValidateMetadataReferenceType(plan.ValidatedTypeAt(i), "type pool", schemaName)
            } else {
                ValidateStorableType(plan.ValidatedTypeAt(i), "type pool", schemaName)
            }
            i += 1
        }

        maximumArgumentOrdinal := -1
        i = 0
        while i < plan.ArgumentCount {
            if plan.ArgumentOrdinals[i] > maximumArgumentOrdinal {
                maximumArgumentOrdinal = plan.ArgumentOrdinals[i]
            }
            i += 1
        }
        usedArgumentOrdinals := new bool[](maximumArgumentOrdinal + 1)
        i = 0
        while i < plan.ArgumentCount {
            argumentType := plan.ValidatedTypeAt(plan.ArgumentTypeIndices[i])
            ValidateStorableType(argumentType, "argument", schemaName)
            ordinal := plan.ArgumentOrdinals[i]
            if usedArgumentOrdinals[ordinal] {
                throw new InvalidOperationException(schemaName + " argument ordinals must be unique.")
            }
            usedArgumentOrdinals[ordinal] = true
            i += 1
        }

        i = 0
        while i < plan.AmbientLocalCount {
            localType := plan.AmbientLocals[i].LocalType
            ValidateStorableType(localType, "ambient local", schemaName)
            i += 1
        }

        i = 0
        while i < plan.PlanLocalCount {
            ValidatePlanLocalType(plan.ValidatedTypeAt(plan.PlanLocalTypeIndices[i]), schemaName)
            i += 1
        }

        i = 0
        while i < plan.MethodCount {
            ValidateMethod(plan, i, schemaName, allowVoidMethodReturns)
            i += 1
        }
        i = 0
        while i < plan.ConstructorCount {
            ValidateConstructor(plan, i, schemaName)
            i += 1
        }
        i = 0
        while i < plan.FieldCount {
            ValidateField(plan, i, schemaName)
            i += 1
        }
        // A VOID FRAGMENT RESULT NAMES A STATEMENT. One expression plan has exactly one such position —
        // its root — while a METHOD BODY has one root fragment per statement tree, and a call statement's
        // tree is void by construction. Anything NESTED still needs a value to hand its parent, on every
        // schema.
        i = 0
        while i < plan.FragmentCount {
            if IsVoidType(plan.FragmentResultTypes[i]) {
                if !allowVoidMethodReturns && !plan.IsMethodBodyRootFragment(i) {
                    throw new InvalidOperationException(schemaName + " only permits void on the root fragment result.")
                }
                if allowVoidMethodReturns && i != 0 && !plan.IsMethodBodyRootFragment(i) {
                    throw new InvalidOperationException(schemaName + " only permits void on the root fragment result.")
                }
            } else {
                ValidateStorableType(plan.FragmentResultTypes[i], "fragment result", schemaName)
            }
            i += 1
        }
    }

    static func ValidateMethod(plan: ColumnarCodePlan, methodIndex: int, schemaName: string, allowVoidReturn: bool) {
        method := plan.Methods[methodIndex]
        if method.IsGenericMethodDefinition {
            throw new InvalidOperationException(schemaName + " method handles cannot be generic method definitions.")
        }
        if (((int)method.CallingConvention) & ColumnarCodePlanReflectionContract.VarArgsCallingConventionFlag()) != 0 {
            throw new InvalidOperationException(schemaName + " method handles cannot use the VarArgs calling convention.")
        }
        declaringType := method.DeclaringType
        if declaringType == null {
            throw new InvalidOperationException(schemaName + " methods must have an exact declaring type.")
        }
        if plan.MethodUsesDeclaredSignature[methodIndex] {
            declaredType := plan.MethodDeclaringTypes[methodIndex]
            if declaringType != declaredType || method.IsStatic != plan.MethodIsStatic[methodIndex] || method.IsAbstract != plan.MethodIsAbstract[methodIndex] {
                throw new InvalidOperationException(schemaName + " declared method identity does not match its handle.")
            }
            ValidateStorableType(declaredType, "method receiver", schemaName)
            ValidateMethodReturnType(plan.MethodReturnTypes[methodIndex], schemaName, allowVoidReturn)
            declaredParameters := plan.MethodParameterTypes[methodIndex]
            for declaredParameter in declaredParameters {
                ValidateParameterType(declaredParameter, "method argument", schemaName)
            }
            ValidateDeclaredMethodSignatureIfAvailable(plan, methodIndex, method, schemaName)
            return
        }
        ValidateStorableType(declaringType, "method receiver", schemaName)
        signatureMethod := GetMethodSignatureDefinition(method, schemaName)
        declaringArguments := DeclaringTypeArguments(declaringType)
        methodParameterDefinitions := signatureMethod.GetGenericArguments()
        genericArguments := method.GetGenericArguments()
        returnType := ResolveMemberSignatureType(signatureMethod.ReturnType, declaringArguments, methodParameterDefinitions, genericArguments, schemaName)
        ValidateMethodReturnType(returnType, schemaName, allowVoidReturn)
        parameters := signatureMethod.GetParameters()
        for parameter in parameters {
            parameterType := ResolveMemberSignatureType(parameter.ParameterType, declaringArguments, methodParameterDefinitions, genericArguments, schemaName)
            ValidateParameterType(parameterType, "method argument", schemaName)
        }
    }

    static func ValidateConstructor(plan: ColumnarCodePlan, constructorIndex: int, schemaName: string) {
        constructorInfo := plan.Constructors[constructorIndex]
        declaringType := constructorInfo.DeclaringType
        if declaringType == null || constructorInfo.IsStatic || declaringType.IsAbstract {
            throw new InvalidOperationException(schemaName + " constructors must be instance constructors with an exact declaring type.")
        }
        if (((int)constructorInfo.CallingConvention) & ColumnarCodePlanReflectionContract.VarArgsCallingConventionFlag()) != 0 {
            throw new InvalidOperationException(schemaName + " constructors cannot use the VarArgs calling convention.")
        }

        if plan.ConstructorUsesDeclaredSignature[constructorIndex] {
            declaredType := plan.ConstructorDeclaringTypes[constructorIndex]
            if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(declaringType, declaredType) {
                throw new InvalidOperationException(schemaName + " declared constructor identity does not match its handle.")
            }
            ValidateStorableType(declaredType, "constructor result", schemaName)
            declaredParameters := plan.ConstructorParameterTypes[constructorIndex]
            declaredOutFlags := plan.ConstructorParameterOutFlags[constructorIndex]
            parameterIndex := 0
            while parameterIndex < declaredParameters.Length {
                ValidateParameterType(declaredParameters[parameterIndex], "constructor argument", schemaName)
                if declaredOutFlags[parameterIndex] && !declaredParameters[parameterIndex].IsByRef {
                    throw new InvalidOperationException(schemaName + " declared constructor out fact requires a byref parameter.")
                }
                parameterIndex += 1
            }
            ValidateDeclaredConstructorSignatureIfAvailable(constructorInfo, declaredType, declaredParameters, declaredOutFlags, schemaName)
            return
        }

        ValidateStorableType(declaringType, "constructor result", schemaName)
        parameters := constructorInfo.GetParameters()
        for parameterItem in parameters {
            ValidateParameterType(parameterItem.ParameterType, "constructor argument", schemaName)
        }
    }

    static func ValidateDeclaredConstructorSignatureIfAvailable(constructorInfo: ConstructorInfo, declaringType: Type, declaredParameters: Type[], declaredOutFlags: bool[], schemaName: string) {
        try {
            actualParameters := constructorInfo.GetParameters()
            if actualParameters.Length != declaredParameters.Length {
                throw new InvalidOperationException(schemaName + " declared constructor arity does not match its inspectable handle.")
            }
            declaringArguments := DeclaringTypeArguments(declaringType)
            noMethodArguments := new Type[](0)
            i := 0
            while i < actualParameters.Length {
                actualParameter := ResolveMemberSignatureType(actualParameters[i].ParameterType, declaringArguments, noMethodArguments, noMethodArguments, schemaName)
                if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualParameter, declaredParameters[i]) {
                    throw new InvalidOperationException(schemaName + " declared constructor parameter does not match its inspectable handle.")
                }
                if actualParameters[i].IsOut != declaredOutFlags[i] {
                    throw new InvalidOperationException(schemaName + " declared constructor out fact does not match its inspectable handle.")
                }
                i += 1
            }
        } catch ex: NotSupportedException {
            // TypeBuilder.GetConstructor and unbaked ConstructorBuilder handles may expose no
            // parameter list. The planner-owned declaration is the exact available signature.
            return
        } catch ex: NotImplementedException {
            return
        }
    }

    static func ValidateDeclaredMethodSignatureIfAvailable(plan: ColumnarCodePlan, methodIndex: int, method: MethodInfo, schemaName: string) {
        // ReturnType is available on both an unbaked MethodBuilder and its exact
        // TypeBuilder.GetMethod wrapper. Validate it before GetParameters reaches the
        // documented unbaked reflection boundary, so that boundary can never hide a lie.
        signatureMethod := GetMethodSignatureDefinition(method, schemaName)
        declaringType := method.DeclaringType
        if declaringType == null {
            throw new InvalidOperationException(schemaName + " declared method has no declaring type.")
        }
        declaringArguments := DeclaringTypeArguments(declaringType)
        methodParameterDefinitions := signatureMethod.GetGenericArguments()
        genericArguments := method.GetGenericArguments()
        actualReturn := ResolveMemberSignatureType(signatureMethod.ReturnType, declaringArguments, methodParameterDefinitions, genericArguments, schemaName)
        if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualReturn, plan.MethodReturnTypes[methodIndex]) {
            throw new InvalidOperationException(schemaName + " declared method return does not match its inspectable handle.")
        }
        try {
            actualParameters := signatureMethod.GetParameters()
            declaredParameters := plan.MethodParameterTypes[methodIndex]
            if actualParameters.Length != declaredParameters.Length {
                throw new InvalidOperationException(schemaName + " declared method arity does not match its inspectable handle.")
            }
            i := 0
            while i < actualParameters.Length {
                actualParameter := ResolveMemberSignatureType(actualParameters[i].ParameterType, declaringArguments, methodParameterDefinitions, genericArguments, schemaName)
                if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualParameter, declaredParameters[i]) {
                    throw new InvalidOperationException(schemaName + " declared method parameter does not match its inspectable handle.")
                }
                i += 1
            }
        } catch ex: NotSupportedException {
            // An unbaked MethodBuilder has exact identity but exposes no reflection signature.
            // Its planner-owned declaration is the only available signature source.
            return
        } catch ex: NotImplementedException {
            // Some Reflection.Emit implementations report the same unbaked limitation here.
            return
        }
    }

    static func ValidateField(plan: ColumnarCodePlan, fieldIndex: int, schemaName: string) {
        field := plan.Fields[fieldIndex]
        if field.IsLiteral {
            throw new InvalidOperationException(schemaName + " field handles cannot name literal fields without storage.")
        }
        declaringType := field.DeclaringType
        if declaringType == null {
            throw new InvalidOperationException(schemaName + " field handles must have an exact declaring type.")
        }
        if plan.FieldUsesDeclaredSignature[fieldIndex] {
            declaredType := plan.FieldDeclaringTypes[fieldIndex]
            declaredValueType := plan.FieldValueTypes[fieldIndex]
            if declaringType != declaredType || field.IsStatic != plan.FieldIsStatic[fieldIndex] {
                throw new InvalidOperationException(schemaName + " declared field identity does not match its handle.")
            }
            ValidateStorableType(declaredType, "field receiver", schemaName)
            ValidateStorableType(declaredValueType, "field result", schemaName)
            noMethodArguments := new Type[](0)
            actualValueType := ResolveMemberSignatureType(field.FieldType, DeclaringTypeArguments(declaredType), noMethodArguments, noMethodArguments, schemaName)
            if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(actualValueType, declaredValueType) {
                throw new InvalidOperationException(schemaName + " declared field result does not match its inspectable handle.")
            }
            return
        }
        ValidateStorableType(declaringType, "field receiver", schemaName)
        ValidateStorableType(field.FieldType, "field result", schemaName)
    }

    // A PARAMETER may be `ref`/`out` — it names the caller's storage rather than a value — and what it
    // may be a reference TO is exactly what any other slot may hold. Every other role stays storable.
    static func ValidateParameterType(parameterType: Type, role: string, schemaName: string) {
        if parameterType == null {
            throw new InvalidOperationException(schemaName + " " + role + " types cannot be null.")
        }

        if !parameterType.IsByRef {
            ValidateStorableType(parameterType, role, schemaName)
            return
        }

        elementType := parameterType.GetElementType()
        if elementType == null || elementType.IsByRef {
            throw new InvalidOperationException(schemaName + " by-reference " + role + "s must reference a storable type.")
        }

        ValidateStorableType(elementType, role, schemaName)
    }

    // A spill local may hold a managed pointer while preserving written argument evaluation order.
    // Its element obeys the ordinary storage rules; nested managed pointers remain invalid.
    static func ValidatePlanLocalType(localType: Type, schemaName: string) {
        if !localType.IsByRef {
            ValidateStorableType(localType, "plan local", schemaName)
            return
        }
        elementType := localType.GetElementType()
        if elementType == null || elementType.IsByRef {
            throw new InvalidOperationException(schemaName + " managed-pointer plan locals must reference a storable type.")
        }
        ValidateStorableType(elementType, "managed-pointer plan local element", schemaName)
    }

    static func IsManagedPointerPlanLocalTypeRow(plan: ColumnarCodePlan, typeIndex: int): bool {
        if !plan.ValidatedTypeAt(typeIndex).IsByRef {
            return false
        }
        isLocal := false
        index := 0
        while index < plan.PlanLocalCount {
            if plan.PlanLocalTypeIndices[index] == typeIndex {
                isLocal = true
            }
            index += 1
        }
        if !isLocal {
            return false
        }
        index = 0
        while index < plan.OperationCount {
            if plan.OperandKinds[index] == ColumnarCodePlanContract.TypeOperand() && plan.OperandIndices[index] == typeIndex {
                return false
            }
            index += 1
        }
        return true
    }

    // ── THE ONE POOL ROW THAT NAMES METADATA RATHER THAN STORAGE ───────────────────────────────
    //
    // Every type-pool row is a STORAGE type — the element `newarr` allocates, the type `box`/`isinst`
    // /`castclass`/`unbox.any` names, the operand of `initobj` — except when the ONLY instruction that
    // reads it is `ldtoken`. `ldtoken` pushes a `RuntimeTypeHandle`; its operand is a metadata token
    // and nothing is ever stored in it.
    //
    // That distinction is the reason `typeof(void)` is a legal expression while `x: void` is not.
    // C# §12.8.18 permits `void` as the type argument of `typeof` and nowhere else, and the CLR
    // lowering is the ordinary `ldtoken void; call Type.GetTypeFromHandle` pair. Refusing `System.Void`
    // in EVERY pool row refused the expression along with the storage, so the void rule moves to the
    // storage half of the split and this half keeps the rest of it (a by-ref type still names no
    // metadata a token can carry).
    //
    // The same split admits a GENERIC TYPE DEFINITION. `typeof(List<>)` and `typeof(Dictionary<,>)`
    // are the C# unbound generic names (§12.8.18), and their lowering is `ldtoken` of the definition's
    // own TypeDef/TypeRef token. A baked definition stays refused in every storage row below, where it
    // would mean a plan that lost its type arguments; as a token operand it is exactly what was written.
    //
    // A row is metadata-only when NO argument slot, plan local or non-`ldtoken` instruction references
    // it; a row shared by a `ldtoken` and a `newarr` stays storable, so the relaxation can never widen
    // beyond the token itself.
    static func MetadataOnlyTypePoolRows(plan: ColumnarCodePlan): bool[] {
        metadataOnly := new bool[](plan.TypeCount)
        i := 0
        while i < plan.TypeCount {
            metadataOnly[i] = true
            i += 1
        }
        i = 0
        while i < plan.ArgumentCount {
            metadataOnly[plan.ArgumentTypeIndices[i]] = false
            i += 1
        }
        i = 0
        while i < plan.PlanLocalCount {
            metadataOnly[plan.PlanLocalTypeIndices[i]] = false
            i += 1
        }
        i = 0
        while i < plan.OperationCount {
            if plan.OperandKinds[i] == ColumnarCodePlanContract.TypeOperand() && plan.OpCodeValues[i] != ColumnarCodePlanContract.Ldtoken() {
                metadataOnly[plan.OperandIndices[i]] = false
            }
            i += 1
        }
        return metadataOnly
    }

    static func ValidateMetadataReferenceType(valueType: Type, role: string, schemaName: string) {
        if valueType.IsByRef {
            throw new InvalidOperationException(schemaName + " " + role + " types cannot be null, void, or by-reference.")
        }
    }

    static func ValidateStorableType(valueType: Type, role: string, schemaName: string) {
        if IsVoidType(valueType) {
            throw new InvalidOperationException(schemaName + " " + role + " types cannot be void.")
        }
        if valueType.IsByRef {
            throw new InvalidOperationException(schemaName + " " + role + " types cannot be null, void, or by-reference.")
        }
        // A BAKED generic type definition — `typeof(ValueTuple<,>)` — names no value and no storage, so
        // a plan carrying one is a plan that lost its type arguments. A `TypeBuilder` one is the
        // opposite: inside the body of `G<T>` the CURRENT INSTANTIATION *is* the open builder, which
        // is how Reflection.Emit spells `this`, `G<T>` return types and calls to the type's own
        // members from its own code (the token it writes is a def, which the CLR reads as the
        // enclosing instantiation). Refusing that shape refused every bare call inside a generic
        // type's own body.
        if valueType.IsGenericTypeDefinition && !(valueType is TypeBuilder) {
            throw new InvalidOperationException(schemaName + " " + role + " types cannot be generic type definitions.")
        }
    }

    static func ValidateMethodReturnType(valueType: Type, schemaName: string, allowVoidReturn: bool) {
        if IsVoidType(valueType) {
            if !allowVoidReturn {
                throw new InvalidOperationException(schemaName + " method return types cannot be void.")
            }
            return
        }
        if valueType.IsByRef {
            elementType := valueType.GetElementType()
            if elementType == null || elementType.IsByRef || elementType.IsPointer {
                throw new InvalidOperationException(schemaName + " method ref returns must address a supported storage type.")
            }
            ValidateStorableType(elementType, "method ref-return element", schemaName)
            return
        }
        ValidateStorableType(valueType, "method return", schemaName)
    }

    // `void` is never a constructed generic, and a constructed generic over a source type builds its
    // whole name on every `FullName` read, so that shape is answered before the name is asked for.
    static func IsVoidType(valueType: Type): bool {
        return !valueType.IsConstructedGenericType && valueType.FullName == "System.Void"
    }

    static func ValidateAllUsed(used: bool[], poolName: string, schemaName: string) {
        for usedItem in used {
            if !usedItem {
                throw new InvalidOperationException(schemaName + " " + poolName + " pool contains hidden unused state.")
            }
        }
    }

    // 015-B8 — THE ONE POOL THAT CAN HOLD A NON-STORAGE ENTRY, AND THE DIFFERENCE THE VALIDATOR HAS TO
    // KNOW. `ValidateAllUsed` above keeps its exact rule, unchanged, for the other ELEVEN pools: an entry
    // nothing references is hidden unused state and a real defect. The plan-local pool is the only one a
    // type-discovery scratch can populate with VOCABULARY — mirrors of the enclosing body's slots, carried
    // so the scratch's rows can name a local by that body's pool index while the scratch types it.
    //
    // A DEAD entry and a MIRROR are still separated, and that separation is the whole contract: a mirror is
    // exempt because it is declared vocabulary the plan never claimed to store, while an ordinary declared
    // slot no row touches remains exactly the defect it always was.
    static func ValidatePlanLocalsUsed(plan: ColumnarCodePlan, used: bool[], schemaName: string) {
        i := 0
        while i < used.Length {
            if !used[i] && !plan.PlanLocalIsMirror[i] {
                throw new InvalidOperationException(schemaName + " plan local pool contains hidden unused state.")
            }
            i += 1
        }
    }

    // A mirror enters the plan ALREADY ASSIGNED, and that is a fact the enclosing body proves rather than a
    // convenience: the statement loop appends `stloc <slot>` BEFORE it publishes the name
    // (`ColumnarMethodBodyPlanner`'s declaration arm), so a name is only ever visible to a later expression
    // after the outer plan has stored it. Seeding the entry state is therefore the honest model, and it
    // leaves the definite-assignment rule itself untouched for every slot the plan actually owns.
    static func SeedMirrorAssignments(plan: ColumnarCodePlan, state: ColumnarCodePlanStackState) {
        i := 0
        while i < plan.PlanLocalCount {
            if plan.PlanLocalIsMirror[i] {
                state.MarkPlanLocalAssigned(i)
            }
            i += 1
        }
    }

    static func ValidateControlFlowAndFragments(plan: ColumnarCodePlan, labelMarkIndices: int[], schemaName: string, schemaNameLower: string) {
        stateCapacity := plan.OperationCount + 1
        states := new ColumnarCodePlanStackState[](stateCapacity)
        states[0] = new ColumnarCodePlanStackState(plan.PlanLocalCount)
        SeedMirrorAssignments(plan, states[0])
        startingFragmentHeads := new int[](stateCapacity)
        startingFragmentNext := new int[](plan.FragmentCount)
        endingFragmentHeads := new int[](stateCapacity)
        endingFragmentNext := new int[](plan.FragmentCount)
        fragmentEntryHeads := new ColumnarCodePlanStackNode?[](plan.FragmentCount)
        fragmentEntryCounts := new int[](plan.FragmentCount)
        fragmentEntryCaptured := new bool[](plan.FragmentCount)

        i := 0
        while i < stateCapacity {
            startingFragmentHeads[i] = -1
            endingFragmentHeads[i] = -1
            i += 1
        }
        i = 0
        while i < plan.FragmentCount {
            fragmentStart := plan.FragmentOperationStarts[i]
            fragmentEnd := plan.FragmentOperationStarts[i] + plan.FragmentOperationCounts[i]
            startingFragmentNext[i] = startingFragmentHeads[fragmentStart]
            startingFragmentHeads[fragmentStart] = i
            endingFragmentNext[i] = endingFragmentHeads[fragmentEnd]
            endingFragmentHeads[fragmentEnd] = i
            i += 1
        }

        i = 0
        while i < plan.OperationCount {
            input := states[i]
            if input == null {
                throw new InvalidOperationException(schemaName + " operation stream contains unreachable instructions.")
            }
            ValidateAndRefineEndingFragments(plan, states, endingFragmentHeads, endingFragmentNext, fragmentEntryHeads, fragmentEntryCounts, fragmentEntryCaptured, i, schemaNameLower)
            CaptureStartingFragments(input, startingFragmentHeads, startingFragmentNext, fragmentEntryHeads, fragmentEntryCounts, fragmentEntryCaptured, i)

            output := input
            if plan.OperationKinds[i] == ColumnarCodePlanContract.EmitInstructionOperation() {
                ApplyInstruction(plan, i, output, schemaName)
            }

            opCodeValue := plan.OpCodeValues[i]
            if opCodeValue == ColumnarCodePlanContract.Br() {
                labelIndex := plan.OperandIndices[i]
                MergeState(states, labelMarkIndices[labelIndex], output, schemaName)
            } else if opCodeValue == ColumnarCodePlanContract.Brfalse() || opCodeValue == ColumnarCodePlanContract.Brtrue() {
                labelIndex := plan.OperandIndices[i]
                MergeState(states, labelMarkIndices[labelIndex], output.Copy(), schemaName)
                MergeState(states, i + 1, output, schemaName)
            } else {
                MergeState(states, i + 1, output, schemaName)
            }
            i += 1
        }

        if states[plan.OperationCount] == null {
            throw new InvalidOperationException(schemaName + " operation stream has no reachable result.")
        }
        ValidateAndRefineEndingFragments(plan, states, endingFragmentHeads, endingFragmentNext, fragmentEntryHeads, fragmentEntryCounts, fragmentEntryCaptured, plan.OperationCount, schemaNameLower)

        rootExit := states[plan.OperationCount]
        if IsVoidType(plan.ResultType) {
            if rootExit.Count != 0 || rootExit.Head != null {
                throw new InvalidOperationException(schemaName + " void root execution must leave an empty stack.")
            }
            return
        }

        rootValue := rootExit.Head
        if rootExit.Count != 1 || rootValue == null || rootValue.IsAddress || !IsStackCompatible(plan.ResultType, rootValue.ValueType, rootValue.ValueKind, rootValue.LiteralKnown, rootValue.LiteralValue) {
            throw new InvalidOperationException(schemaName + " root execution must leave exactly its declared result.")
        }
    }

    static func CaptureStartingFragments(state: ColumnarCodePlanStackState, startingFragmentHeads: int[], startingFragmentNext: int[], fragmentEntryHeads: ColumnarCodePlanStackNode?[], fragmentEntryCounts: int[], fragmentEntryCaptured: bool[], boundaryIndex: int) {
        fragmentIndex := startingFragmentHeads[boundaryIndex]
        while fragmentIndex >= 0 {
            fragmentEntryHeads[fragmentIndex] = state.Head
            fragmentEntryCounts[fragmentIndex] = state.Count
            fragmentEntryCaptured[fragmentIndex] = true
            fragmentIndex = startingFragmentNext[fragmentIndex]
        }
    }

    static func ValidateAndRefineEndingFragments(plan: ColumnarCodePlan, states: ColumnarCodePlanStackState[], endingFragmentHeads: int[], endingFragmentNext: int[], fragmentEntryHeads: ColumnarCodePlanStackNode?[], fragmentEntryCounts: int[], fragmentEntryCaptured: bool[], boundaryIndex: int, schemaNameLower: string) {
        fragmentIndex := endingFragmentHeads[boundaryIndex]
        while fragmentIndex >= 0 {
            exitState := states[boundaryIndex]
            if exitState == null {
                throw new InvalidOperationException("Every " + schemaNameLower + " fragment must have a reachable exit.")
            }
            entryCount := fragmentEntryCounts[fragmentIndex]
            resultValue := exitState.Head
            resultType := plan.FragmentResultTypes[fragmentIndex]
            if IsVoidType(resultType) {
                if fragmentIndex != 0 || !fragmentEntryCaptured[fragmentIndex] || exitState.Count != entryCount || resultValue != fragmentEntryHeads[fragmentIndex] {
                    throw new InvalidOperationException("A " + schemaNameLower + " void root fragment must add no stack values.")
                }
                fragmentIndex = endingFragmentNext[fragmentIndex]
                continue
            }
            if !fragmentEntryCaptured[fragmentIndex] || resultValue == null || exitState.Count != entryCount + 1 || resultValue.Previous != fragmentEntryHeads[fragmentIndex] {
                throw new InvalidOperationException("Every " + schemaNameLower + " fragment must add exactly one reachable stack value.")
            }
            if resultValue.IsAddress || !IsStackCompatible(resultType, resultValue.ValueType, resultValue.ValueKind, resultValue.LiteralKnown, resultValue.LiteralValue) {
                throw new InvalidOperationException("A " + schemaNameLower + " fragment result does not match its declared type.")
            }
            // Fragment metadata is the semantic type boundary for literal-I4 values and
            // reference upcasts. Parent operations consume the declared type, never a raw
            // verification-stack category left behind by a child.
            exitState.RefineTop(resultType)
            fragmentIndex = endingFragmentNext[fragmentIndex]
        }
    }

    static func MergeState(states: ColumnarCodePlanStackState[], targetIndex: int, incoming: ColumnarCodePlanStackState, schemaName: string) {
        existing := states[targetIndex]
        if existing == null {
            states[targetIndex] = incoming
            return
        }
        if existing.Count != incoming.Count {
            throw new InvalidOperationException(schemaName + " control-flow stack depths do not merge.")
        }
        MergeStack(existing, incoming, schemaName)

        i := 0
        while i < existing.PlanLocalPointerKinds.Length {
            leftKind := existing.PlanLocalPointerKinds[i]
            leftAddress := existing.PlanLocalPointerAddressIndices[i]
            if leftKind == ColumnarCodePlanStackValueKind.UnassignedPlanLocalAddress() && leftAddress >= 0 && existing.IsPlanLocalAssigned(leftAddress) {
                leftKind = ColumnarCodePlanStackValueKind.Exact()
            }
            rightKind := incoming.PlanLocalPointerKinds[i]
            rightAddress := incoming.PlanLocalPointerAddressIndices[i]
            if rightKind == ColumnarCodePlanStackValueKind.UnassignedPlanLocalAddress() && rightAddress >= 0 && incoming.IsPlanLocalAssigned(rightAddress) {
                rightKind = ColumnarCodePlanStackValueKind.Exact()
            }
            if existing.IsPlanLocalAssigned(i) && incoming.IsPlanLocalAssigned(i) && (leftKind != rightKind || leftAddress != rightAddress) {
                existing.PlanLocalPointerKinds[i] = -2
                existing.PlanLocalPointerAddressIndices[i] = -1
            } else {
                existing.PlanLocalPointerKinds[i] = leftKind
            }
            i += 1
        }
        i = 0
        while i < existing.AssignedPlanLocalWords.Length {
            existing.AssignedPlanLocalWords[i] = existing.AssignedPlanLocalWords[i] & incoming.AssignedPlanLocalWords[i]
            i += 1
        }
    }

    static func MergeStack(target: ColumnarCodePlanStackState, incoming: ColumnarCodePlanStackState, schemaName: string) {
        if target.Head == incoming.Head {
            return
        }

        divergentCount := 0
        left := target.Head
        right := incoming.Head
        while left != right {
            if left == null || right == null {
                throw new InvalidOperationException(schemaName + " control-flow stack shapes do not merge.")
            }
            divergentCount += 1
            left = left.Previous
            right = right.Previous
        }

        mergedSlots := new ColumnarCodePlanStackNode[](divergentCount)
        left = target.Head
        right = incoming.Head
        slotIndex := 0
        while slotIndex < divergentCount {
            if left == null || right == null {
                throw new InvalidOperationException(schemaName + " control-flow stack shapes do not merge.")
            }
            mergedSlots[slotIndex] = MergeStackSlot(left, right, schemaName)
            left = left.Previous
            right = right.Previous
            slotIndex += 1
        }

        mergedHead := left
        slotIndex = divergentCount - 1
        while slotIndex >= 0 {
            slot := mergedSlots[slotIndex]
            mergedHead = new ColumnarCodePlanStackNode(slot.ValueType, slot.IsAddress, slot.ValueKind, slot.LiteralKnown, slot.LiteralValue, mergedHead)
            slotIndex -= 1
        }
        target.Head = mergedHead
    }

    static func MergeStackSlot(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode, schemaName: string): ColumnarCodePlanStackNode {
        if left.IsAddress != right.IsAddress {
            throw new InvalidOperationException(schemaName + " control-flow address states do not merge.")
        }
        if left.IsAddress {
            if left.ValueKind != ColumnarCodePlanStackValueKind.Exact() || right.ValueKind != ColumnarCodePlanStackValueKind.Exact() || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(left.ValueType, right.ValueType) {
                throw new InvalidOperationException(schemaName + " control-flow address types do not merge.")
            }
            return new ColumnarCodePlanStackNode(left.ValueType, true, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }

        if left.ValueKind == ColumnarCodePlanStackValueKind.NullReference() && right.ValueKind == ColumnarCodePlanStackValueKind.Exact() && !right.ValueType.IsValueType && !right.ValueType.IsGenericParameter {
            return new ColumnarCodePlanStackNode(right.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }
        if right.ValueKind == ColumnarCodePlanStackValueKind.NullReference() && left.ValueKind == ColumnarCodePlanStackValueKind.Exact() && !left.ValueType.IsValueType && !left.ValueType.IsGenericParameter {
            return new ColumnarCodePlanStackNode(left.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }

        if left.ValueKind == right.ValueKind {
            if left.ValueKind == ColumnarCodePlanStackValueKind.Exact() {
                return new ColumnarCodePlanStackNode(MergeExactStackType(left.ValueType, right.ValueType, schemaName), false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
            }
            if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(left.ValueType, right.ValueType) {
                throw new InvalidOperationException(schemaName + " control-flow stack categories do not merge.")
            }
            literalKnown := left.LiteralKnown && right.LiteralKnown && left.LiteralValue == right.LiteralValue
            literalValue := literalKnown ? left.LiteralValue : 0
            return new ColumnarCodePlanStackNode(left.ValueType, false, left.ValueKind, literalKnown, literalValue, null)
        }

        if left.ValueKind == ColumnarCodePlanStackValueKind.BoxedExact() && right.ValueKind == ColumnarCodePlanStackValueKind.Exact() && !right.ValueType.IsValueType && IsStackCompatible(right.ValueType, left.ValueType, left.ValueKind, false, 0) {
            return new ColumnarCodePlanStackNode(right.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }
        if right.ValueKind == ColumnarCodePlanStackValueKind.BoxedExact() && left.ValueKind == ColumnarCodePlanStackValueKind.Exact() && !left.ValueType.IsValueType && IsStackCompatible(left.ValueType, right.ValueType, right.ValueKind, false, 0) {
            return new ColumnarCodePlanStackNode(left.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }

        if left.ValueKind == ColumnarCodePlanStackValueKind.I8Slot() && right.ValueKind == ColumnarCodePlanStackValueKind.Exact() && IsI8Destination(right.ValueType) {
            return new ColumnarCodePlanStackNode(right.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }
        if right.ValueKind == ColumnarCodePlanStackValueKind.I8Slot() && left.ValueKind == ColumnarCodePlanStackValueKind.Exact() && IsI8Destination(left.ValueType) {
            return new ColumnarCodePlanStackNode(left.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }

        if left.ValueKind == ColumnarCodePlanStackValueKind.LiteralI4() && right.ValueKind == ColumnarCodePlanStackValueKind.Exact() && IsLiteralI4Destination(right.ValueType, left.LiteralKnown, left.LiteralValue) {
            return new ColumnarCodePlanStackNode(right.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }
        if right.ValueKind == ColumnarCodePlanStackValueKind.LiteralI4() && left.ValueKind == ColumnarCodePlanStackValueKind.Exact() && IsLiteralI4Destination(left.ValueType, right.LiteralKnown, right.LiteralValue) {
            return new ColumnarCodePlanStackNode(left.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0, null)
        }
        throw new InvalidOperationException(schemaName + " control-flow stack categories do not merge.")
    }

    static func MergeExactStackType(left: Type, right: Type, schemaName: string): Type {
        if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(left, right) {
            return left
        }
        if !left.IsValueType && !right.IsValueType {
            if ReferenceAssignableFrom(left, right) {
                return left
            }
            if ReferenceAssignableFrom(right, left) {
                return right
            }
        }
        throw new InvalidOperationException(schemaName + " control-flow value types do not merge.")
    }

    static func ApplyInstruction(plan: ColumnarCodePlan, operationIndex: int, state: ColumnarCodePlanStackState, schemaName: string) {
        opCodeValue := plan.OpCodeValues[operationIndex]
        operandIndex := plan.OperandIndices[operationIndex]

        if opCodeValue == ColumnarCodePlanContract.Constrained() {
            nextIndex := operationIndex + 1
            if nextIndex >= plan.OperationCount || plan.OperationKinds[nextIndex] != ColumnarCodePlanContract.EmitInstructionOperation() || plan.OpCodeValues[nextIndex] != ColumnarCodePlanContract.Callvirt() || plan.OperandKinds[nextIndex] != ColumnarCodePlanContract.MethodOperand() {
                throw new InvalidOperationException(schemaName + " constrained prefix must immediately precede callvirt.")
            }
        }

        if opCodeValue >= ColumnarCodePlanContract.LdcI4_M1() && opCodeValue <= ColumnarCodePlanContract.LdcI4_8() {
            literalValue := -1
            if opCodeValue != ColumnarCodePlanContract.LdcI4_M1() {
                literalValue = (int)opCodeValue - (int)ColumnarCodePlanContract.LdcI4_0()
            }
            state.Push(typeof(int), false, ColumnarCodePlanStackValueKind.LiteralI4(), true, literalValue)
        } else if opCodeValue == ColumnarCodePlanContract.Ldnull() {
            state.Push(typeof(object), false, ColumnarCodePlanStackValueKind.NullReference(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.LdcI4() {
            state.Push(typeof(int), false, ColumnarCodePlanStackValueKind.LiteralI4(), true, plan.Int32Values[operandIndex])
        } else if opCodeValue == ColumnarCodePlanContract.LdcI8() {
            state.Push(typeof(long), false, ColumnarCodePlanStackValueKind.I8Slot(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.LdcR4() {
            state.Push(typeof(float), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.LdcR8() {
            state.Push(typeof(double), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Ldstr() {
            state.Push(typeof(string), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Dup() {
            // Do not pop and recreate the original. The duplicate points at the existing head,
            // preserving the persistent tail identity captured by an enclosing fragment.
            value := state.Head
            if value == null {
                throw new InvalidOperationException(schemaName + " dup requires one evaluation-stack value.")
            }
            state.PushDuplicate(value)
        } else if opCodeValue == ColumnarCodePlanContract.Ldarg() || opCodeValue == ColumnarCodePlanContract.Ldarga() {
            argumentType := plan.Types[plan.ArgumentTypeIndices[operandIndex]]
            if opCodeValue == ColumnarCodePlanContract.Ldarga() && plan.ArgumentIsAddress[operandIndex] {
                throw new InvalidOperationException(schemaName + " ldarga cannot take the address of a by-reference argument slot.")
            }
            isAddress := opCodeValue == ColumnarCodePlanContract.Ldarga() || plan.ArgumentIsAddress[operandIndex]
            state.Push(argumentType, isAddress, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if ColumnarCodePlanContract.IsLocalOpcode(opCodeValue) {
            localType := LocalType(plan, operationIndex)
            ApplyLocal(plan, operationIndex, opCodeValue, localType, state, schemaName)
        } else if opCodeValue == ColumnarCodePlanContract.Ldftn() {
            // The function pointer a delegate is built from. `native int` is what the delegate
            // constructor declares as its second parameter, so `IntPtr` is the exact stack type the
            // following `newobj` has to match, not an approximation of one.
            state.Push(typeof(IntPtr), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Ldvirtftn() {
            // The same pointer, selected through the receiver this pops. The receiver is a reference —
            // a virtual slot cannot be reached through anything else — and the pointer that replaces
            // it is the delegate constructor's `native int`.
            state.Pop()
            state.Push(typeof(IntPtr), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Call() || opCodeValue == ColumnarCodePlanContract.Callvirt() {
            ApplyMethodCall(plan, operationIndex, operandIndex, opCodeValue, state, schemaName)
        } else if opCodeValue == ColumnarCodePlanContract.Newobj() {
            ApplyConstructor(plan, operandIndex, state, schemaName)
        } else if opCodeValue == ColumnarCodePlanContract.Ldfld() || opCodeValue == ColumnarCodePlanContract.Ldflda() {
            ApplyField(plan, operandIndex, opCodeValue == ColumnarCodePlanContract.Ldflda(), state, schemaName)
        } else if opCodeValue == ColumnarCodePlanContract.Stfld() {
            ApplyFieldStore(plan, operandIndex, state, schemaName)
        } else if opCodeValue == ColumnarCodePlanContract.Ldsfld() || opCodeValue == ColumnarCodePlanContract.Ldsflda() {
            ApplyStaticField(plan, operandIndex, opCodeValue == ColumnarCodePlanContract.Ldsflda(), state, schemaName)
        } else if opCodeValue == ColumnarCodePlanContract.Ldtoken() {
            state.Push(typeof(RuntimeTypeHandle), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Box() {
            targetType := plan.Types[operandIndex]
            value := state.Pop()
            if (!targetType.IsValueType && !targetType.IsGenericParameter) || value.IsAddress || !IsStackCompatible(targetType, value.ValueType, value.ValueKind, value.LiteralKnown, value.LiteralValue) {
                throw new InvalidOperationException(schemaName + " box requires a compatible value and an exact value-type operand.")
            }
            state.Push(targetType, false, ColumnarCodePlanStackValueKind.BoxedExact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Castclass() {
            targetType := plan.Types[operandIndex]
            value := state.Pop()
            isReferenceValue := value.ValueKind == ColumnarCodePlanStackValueKind.Exact() && !value.ValueType.IsValueType && !value.ValueType.IsGenericParameter && !value.ValueType.IsPointer && !value.ValueType.IsFunctionPointer || value.ValueKind == ColumnarCodePlanStackValueKind.BoxedExact() || value.ValueKind == ColumnarCodePlanStackValueKind.NullReference()
            if targetType.IsValueType || targetType.IsGenericParameter || targetType.IsByRef || targetType.IsPointer || targetType.IsFunctionPointer || targetType.IsGenericTypeDefinition || value.IsAddress || !isReferenceValue {
                throw new InvalidOperationException(schemaName + " castclass requires exact reference source and target types.")
            }
            state.Push(targetType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Initobj() {
            targetType := plan.Types[operandIndex]
            address := state.Pop()
            if !targetType.IsValueType || targetType.IsGenericTypeDefinition || !address.IsAddress || (address.ValueKind != ColumnarCodePlanStackValueKind.Exact() && address.ValueKind != ColumnarCodePlanStackValueKind.UnassignedPlanLocalAddress()) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(targetType, address.ValueType) {
                throw new InvalidOperationException(schemaName + " initobj requires an exact managed address to its value type.")
            }
            localIndex := address.PlanLocalAddressIndex
            if localIndex < 0 || localIndex >= plan.PlanLocalCount {
                throw new InvalidOperationException(schemaName + " initobj addresses must originate from an exact plan local.")
            }
            if address.ValueKind == ColumnarCodePlanStackValueKind.UnassignedPlanLocalAddress() {
                state.MarkPlanLocalAssigned(localIndex)
            }
        } else if opCodeValue == ColumnarCodePlanContract.Ldelema() {
            // The address of a VALUE-TYPE element of an exact single-dimension array, typed by the
            // element so the struct call or field address that consumes it is checked against it.
            elementType := plan.Types[operandIndex]
            indexValue := state.Pop()
            if indexValue.IsAddress || !IsArrayIndex(indexValue.ValueType, indexValue.ValueKind, indexValue.LiteralKnown) {
                throw new InvalidOperationException(schemaName + " ldelema requires an exact Int32 or literal I4 index.")
            }
            arrayValue := state.Pop()
            arrayElementType := RequireSzArray(arrayValue.ValueType, arrayValue.IsAddress, schemaName)
            if !elementType.IsValueType || elementType.IsGenericParameter || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(elementType, arrayElementType) {
                throw new InvalidOperationException(schemaName + " ldelema type operands must be the array's exact value-type element type.")
            }
            state.Push(elementType, true, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Ldobj() {
            targetType := plan.Types[operandIndex]
            address := state.Pop()
            if !targetType.IsValueType || targetType.IsGenericTypeDefinition || !address.IsAddress || address.ValueKind != ColumnarCodePlanStackValueKind.Exact() || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(targetType, address.ValueType) {
                throw new InvalidOperationException(schemaName + " ldobj requires an exact managed address to its value type.")
            }
            state.Push(targetType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Stobj() {
            targetType := plan.Types[operandIndex]
            value := state.Pop()
            address := state.Pop()
            if targetType.IsByRef || targetType.FullName == "System.Void" || targetType.IsGenericTypeDefinition || value.IsAddress || !IsStackCompatible(targetType, value.ValueType, value.ValueKind, value.LiteralKnown, value.LiteralValue) || !address.IsAddress || address.ValueKind != ColumnarCodePlanStackValueKind.Exact() || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(targetType, address.ValueType) {
                throw new InvalidOperationException(schemaName + " stobj requires a compatible value and an exact managed address to its storage type.")
            }
        } else if opCodeValue == ColumnarCodePlanContract.Br() {
            return
        } else if opCodeValue == ColumnarCodePlanContract.Brfalse() {
            value := state.Pop()
            if value.IsAddress || !IsBranchCondition(value.ValueType, value.ValueKind, value.LiteralKnown, value.LiteralValue) {
                throw new InvalidOperationException(schemaName + " brfalse requires a Boolean condition, a literal I4 or an object reference.")
            }
        } else if opCodeValue == ColumnarCodePlanContract.Brtrue() {
            value := state.Pop()
            if value.IsAddress || !IsBranchCondition(value.ValueType, value.ValueKind, value.LiteralKnown, value.LiteralValue) {
                throw new InvalidOperationException(schemaName + " brtrue requires a Boolean condition, a literal I4 or an object reference.")
            }
        } else if opCodeValue == ColumnarCodePlanContract.Add() {
            right := state.Pop()
            left := state.Pop()
            resultType := typeof(int)
            if IsIntPromotableAddOperand(left) && IsIntPromotableAddOperand(right) {
                resultType = typeof(int)
            } else if IsExactPrimitiveAddOperand(left, typeof(long)) && IsExactPrimitiveAddOperand(right, typeof(long)) {
                resultType = typeof(long)
            } else if IsExactPrimitiveAddOperand(left, typeof(uint)) && IsExactPrimitiveAddOperand(right, typeof(uint)) {
                resultType = typeof(uint)
            } else if IsExactPrimitiveAddOperand(left, typeof(ulong)) && IsExactPrimitiveAddOperand(right, typeof(ulong)) {
                resultType = typeof(ulong)
            } else if IsExactPrimitiveAddOperand(left, typeof(float)) && IsExactPrimitiveAddOperand(right, typeof(float)) {
                resultType = typeof(float)
            } else if IsExactPrimitiveAddOperand(left, typeof(double)) && IsExactPrimitiveAddOperand(right, typeof(double)) {
                resultType = typeof(double)
            } else {
                enumSum := EnumArithmeticResultType(left, right, true, 0)
                if enumSum == null {
                    throw new InvalidOperationException(schemaName + " add requires an Int32-promotable pair or exact matching " + "Int64, UInt32, UInt64, Single, or Double operands.")
                }
                resultType = enumSum
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Sub() || opCodeValue == ColumnarCodePlanContract.Mul() {
            right := state.Pop()
            left := state.Pop()
            resultType := BinaryArithmeticResultType(left, right)
            if resultType == null && opCodeValue == ColumnarCodePlanContract.Sub() {
                resultType = EnumArithmeticResultType(left, right, false, 0)
            }
            if resultType == null {
                throw new InvalidOperationException(schemaName + " sub/mul requires an Int32-promotable pair or exact matching " + "Int64, UInt32, UInt64, Single, or Double operands.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Div() || opCodeValue == ColumnarCodePlanContract.Rem() {
            right := state.Pop()
            left := state.Pop()
            resultType := BinarySignedDivResultType(left, right)
            if resultType == null {
                throw new InvalidOperationException(schemaName + " div/rem requires an Int32-promotable pair or exact matching " + "Int64, Single, or Double operands; use div.un/rem.un for unsigned " + "integers.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.DivUn() || opCodeValue == ColumnarCodePlanContract.RemUn() {
            right := state.Pop()
            left := state.Pop()
            resultType := BinaryUnsignedDivResultType(left, right)
            if resultType == null {
                throw new InvalidOperationException(schemaName + " div.un/rem.un requires an exact matching UInt32 or UInt64 pair.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.And() || opCodeValue == ColumnarCodePlanContract.Or() || opCodeValue == ColumnarCodePlanContract.Xor() {
            right := state.Pop()
            left := state.Pop()
            resultType := BinaryBitwiseResultType(left, right)
            if resultType == null {
                throw new InvalidOperationException(schemaName + " and/or/xor requires an Int32-promotable pair, an exact matching " + "Int64, UInt32, or UInt64 pair, or an exact Boolean pair.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Shl() {
            right := state.Pop()
            left := state.Pop()
            if !IsIntPromotableAddOperand(right) {
                throw new InvalidOperationException(schemaName + " shl requires an Int32 shift-count operand.")
            }
            resultType := ShiftLeftResultType(left, true, true)
            if resultType == null {
                throw new InvalidOperationException(schemaName + " shl requires an Int32, Int64, UInt32, or UInt64 left operand.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Shr() {
            right := state.Pop()
            left := state.Pop()
            if !IsIntPromotableAddOperand(right) {
                throw new InvalidOperationException(schemaName + " shr requires an Int32 shift-count operand.")
            }
            resultType := ShiftLeftResultType(left, true, false)
            if resultType == null {
                throw new InvalidOperationException(schemaName + " shr requires a signed Int32 or Int64 left operand.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.ShrUn() {
            right := state.Pop()
            left := state.Pop()
            if !IsIntPromotableAddOperand(right) {
                throw new InvalidOperationException(schemaName + " shr.un requires an Int32 shift-count operand.")
            }
            resultType := ShiftLeftResultType(left, false, true)
            if resultType == null {
                throw new InvalidOperationException(schemaName + " shr.un requires an unsigned UInt32 or UInt64 left operand.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.AddOvf() || opCodeValue == ColumnarCodePlanContract.SubOvf() || opCodeValue == ColumnarCodePlanContract.MulOvf() {
            right := state.Pop()
            left := state.Pop()
            resultType := BinarySignedOverflowResultType(left, right)
            if resultType == null && opCodeValue != ColumnarCodePlanContract.MulOvf() {
                resultType = EnumArithmeticResultType(left, right, opCodeValue == ColumnarCodePlanContract.AddOvf(), 1)
            }
            if resultType == null {
                throw new InvalidOperationException(schemaName + " checked signed arithmetic requires an Int32-promotable pair or an " + "exact matching Int64 pair.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.AddOvfUn() || opCodeValue == ColumnarCodePlanContract.SubOvfUn() || opCodeValue == ColumnarCodePlanContract.MulOvfUn() {
            right := state.Pop()
            left := state.Pop()
            resultType := BinaryUnsignedOverflowResultType(left, right)
            if resultType == null && opCodeValue != ColumnarCodePlanContract.MulOvfUn() {
                resultType = EnumArithmeticResultType(left, right, opCodeValue == ColumnarCodePlanContract.AddOvfUn(), 2)
            }
            if resultType == null {
                throw new InvalidOperationException(schemaName + " checked unsigned arithmetic requires an exact matching UInt32 or " + "UInt64 pair.")
            }
            state.Push(resultType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Cgt() || opCodeValue == ColumnarCodePlanContract.Clt() {
            right := state.Pop()
            left := state.Pop()
            if !IsSignedComparablePair(left, right) {
                throw new InvalidOperationException(schemaName + " cgt/clt requires an Int32-promotable pair or exact matching " + "Int64, Single, or Double operands.")
            }
            state.Push(typeof(bool), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.CgtUn() || opCodeValue == ColumnarCodePlanContract.CltUn() {
            right := state.Pop()
            left := state.Pop()
            // cgt.un/clt.un serve two roles: the unsigned ordering forms for `>`/`<` on UInt32 or
            // UInt64, and the UNORDERED float complement forms that `<=`/`>=` lower to on Single or
            // Double so a NaN operand yields false. Both are valid IL producing a Boolean.
            if !IsUnsignedComparablePair(left, right) && !IsExactPrimitivePair(left, right, typeof(float)) && !IsExactPrimitivePair(left, right, typeof(double)) {
                throw new InvalidOperationException(schemaName + " cgt.un/clt.un requires an exact matching UInt32 or UInt64 pair, or " + "an exact matching Single or Double pair for the unordered complement.")
            }
            state.Push(typeof(bool), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Neg() {
            value := state.Pop()
            if value.IsAddress || value.ValueKind != ColumnarCodePlanStackValueKind.Exact() || (value.ValueType != typeof(int) && value.ValueType != typeof(long) && value.ValueType != typeof(float) && value.ValueType != typeof(double)) {
                throw new InvalidOperationException(schemaName + " neg requires an exact signed numeric scalar.")
            }
            state.Push(value.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Not() {
            value := state.Pop()
            if value.IsAddress || value.ValueKind != ColumnarCodePlanStackValueKind.Exact() || (value.ValueType != typeof(int) && value.ValueType != typeof(long) && value.ValueType != typeof(ulong)) {
                throw new InvalidOperationException(schemaName + " not requires an exact integral scalar.")
            }
            state.Push(value.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Ceq() {
            right := state.Pop()
            left := state.Pop()
            boolZero := !left.IsAddress && !right.IsAddress && left.ValueKind == ColumnarCodePlanStackValueKind.Exact() && left.ValueType == typeof(bool) && right.ValueKind == ColumnarCodePlanStackValueKind.LiteralI4() && right.LiteralKnown && right.LiteralValue == 0
            if !boolZero && !IsEqualityComparablePair(left, right) {
                throw new InvalidOperationException(schemaName + " ceq requires exact Boolean and literal zero operands, an " + "Int32-promotable, Int64, UInt32, UInt64, Single, or Double pair, or an exact enum pair.")
            }
            state.Push(typeof(bool), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.LdindRef() {
            value := state.Pop()
            if !value.IsAddress || value.ValueKind != ColumnarCodePlanStackValueKind.Exact() || value.ValueType.IsValueType || value.ValueType.IsGenericParameter {
                throw new InvalidOperationException(schemaName + " ldind.ref requires an exact managed address to a reference slot.")
            }
            state.Push(value.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if IsScalarIndirectLoadOpcode(opCodeValue) {
            ApplyScalarIndirectLoad(opCodeValue, state, schemaName)
        } else if opCodeValue == ColumnarCodePlanContract.ConvI4() {
            value := state.Pop()
            if value.IsAddress || !CanConvertToI4(value.ValueType, value.ValueKind, value.LiteralKnown) {
                throw new InvalidOperationException(schemaName + " conv.i4 requires literal I4, native length, or exact Int32.")
            }
            state.Push(typeof(int), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.ConvI8() {
            value := state.Pop()
            if value.IsAddress || !CanWidenToI8(value.ValueType, value.ValueKind) {
                throw new InvalidOperationException(schemaName + " conv.i8 requires an exact int-promotable scalar.")
            }
            // conv.i8 produces an int64 stack slot whose signedness is contextual, exactly like
            // ldc.i8: the consuming fragment boundary refines it to its declared long or ulong.
            state.Push(typeof(long), false, ColumnarCodePlanStackValueKind.I8Slot(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.ConvR4() {
            value := state.Pop()
            if value.IsAddress || !CanWidenToR4(value.ValueType, value.ValueKind) {
                throw new InvalidOperationException(schemaName + " conv.r4 requires an exact int-promotable or Int64 scalar.")
            }
            state.Push(typeof(float), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.ConvRUn() {
            // conv.r.un reads only an integer slot, and only the unsigned ones mean anything else
            // under it: a signed source would change value, so the schema admits uint and ulong.
            value := state.Pop()
            if value.IsAddress || value.ValueKind != ColumnarCodePlanStackValueKind.Exact() || (value.ValueType != typeof(uint) && value.ValueType != typeof(ulong)) {
                throw new InvalidOperationException(schemaName + " conv.r.un requires an exact UInt32 or UInt64 scalar.")
            }
            state.Push(typeof(double), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.ConvR8() {
            value := state.Pop()
            if value.IsAddress || !CanWidenToR8(value.ValueType, value.ValueKind) {
                throw new InvalidOperationException(schemaName + " conv.r8 requires an exact int-promotable, Int64, or Single scalar.")
            }
            state.Push(typeof(double), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.ConvI1() {
            PushCastConversion(state, schemaName, "conv.i1", typeof(sbyte))
        } else if opCodeValue == ColumnarCodePlanContract.ConvI2() {
            PushCastConversion(state, schemaName, "conv.i2", typeof(short))
        } else if opCodeValue == ColumnarCodePlanContract.ConvU1() {
            PushCastConversion(state, schemaName, "conv.u1", typeof(byte))
        } else if opCodeValue == ColumnarCodePlanContract.ConvU2() {
            // conv.u2 lowers both `(char)` and `(ushort)` truncations. Both are Int32-promotable
            // and IL-identical; the exact declared target flows through the planner's result type.
            PushCastConversion(state, schemaName, "conv.u2", typeof(char))
        } else if opCodeValue == ColumnarCodePlanContract.ConvU4() {
            PushCastConversion(state, schemaName, "conv.u4", typeof(uint))
        } else if opCodeValue == ColumnarCodePlanContract.ConvU8() {
            value := state.Pop()
            if value.IsAddress || !CanConvertCastScalar(value.ValueType, value.ValueKind, value.LiteralKnown) {
                throw new InvalidOperationException(schemaName + " conv.u8 requires an exact numeric scalar operand.")
            }
            // conv.u8 produces an int64 stack slot whose signedness is contextual, exactly like
            // ldc.i8: the consuming fragment boundary refines it to its declared long or ulong.
            state.Push(typeof(long), false, ColumnarCodePlanStackValueKind.I8Slot(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Ldlen() {
            arrayValue := state.Pop()
            RequireSzArray(arrayValue.ValueType, arrayValue.IsAddress, schemaName)
            state.Push(typeof(int), false, ColumnarCodePlanStackValueKind.NativeUnsigned(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Newarr() {
            lengthValue := state.Pop()
            if lengthValue.IsAddress || !IsArrayIndex(lengthValue.ValueType, lengthValue.ValueKind, lengthValue.LiteralKnown) {
                throw new InvalidOperationException(schemaName + " newarr requires an exact Int32 or literal I4 length.")
            }
            elementType := plan.Types[operandIndex]
            state.Push(elementType.MakeArrayType(), false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
        } else if opCodeValue == ColumnarCodePlanContract.Ldelem() || opCodeValue == ColumnarCodePlanContract.LdelemU1() || opCodeValue == ColumnarCodePlanContract.LdelemU2() || opCodeValue == ColumnarCodePlanContract.LdelemI4() || opCodeValue == ColumnarCodePlanContract.LdelemU4() || opCodeValue == ColumnarCodePlanContract.LdelemI8() || opCodeValue == ColumnarCodePlanContract.LdelemR4() || opCodeValue == ColumnarCodePlanContract.LdelemR8() || opCodeValue == ColumnarCodePlanContract.LdelemRef() {
            if opCodeValue == ColumnarCodePlanContract.Ldelem() {
                ApplyArrayElementLoad(opCodeValue, plan.Types[operandIndex], true, state, schemaName)
            } else {
                ApplyArrayElementLoad(opCodeValue, typeof(object), false, state, schemaName)
            }
        } else if opCodeValue == ColumnarCodePlanContract.Stelem() || opCodeValue == ColumnarCodePlanContract.StelemI1() || opCodeValue == ColumnarCodePlanContract.StelemI2() || opCodeValue == ColumnarCodePlanContract.StelemI4() || opCodeValue == ColumnarCodePlanContract.StelemI8() || opCodeValue == ColumnarCodePlanContract.StelemR4() || opCodeValue == ColumnarCodePlanContract.StelemR8() || opCodeValue == ColumnarCodePlanContract.StelemRef() {
            if opCodeValue == ColumnarCodePlanContract.Stelem() {
                ApplyArrayElementStore(opCodeValue, plan.Types[operandIndex], true, state, schemaName)
            } else {
                ApplyArrayElementStore(opCodeValue, typeof(object), false, state, schemaName)
            }
        }
    }

    static func LocalType(plan: ColumnarCodePlan, operationIndex: int): Type {
        operandIndex := plan.OperandIndices[operationIndex]
        if plan.OperandKinds[operationIndex] == ColumnarCodePlanContract.AmbientLocalOperand() {
            return plan.AmbientLocals[operandIndex].LocalType
        }
        return plan.Types[plan.PlanLocalTypeIndices[operandIndex]]
    }

    static func ApplyLocal(plan: ColumnarCodePlan, operationIndex: int, opCodeValue: short, localType: Type, state: ColumnarCodePlanStackState, schemaName: string) {
        isPlanLocal := plan.OperandKinds[operationIndex] == ColumnarCodePlanContract.PlanLocalOperand()
        localIndex := plan.OperandIndices[operationIndex]
        if opCodeValue == ColumnarCodePlanContract.Ldloc() {
            if isPlanLocal && !state.IsPlanLocalAssigned(localIndex) {
                throw new InvalidOperationException(schemaName + " plan locals must be assigned before ldloc.")
            }
            if localType.IsByRef {
                elementType := localType.GetElementType()
                if elementType == null {
                    throw new InvalidOperationException(schemaName + " managed-pointer plan local has no element type.")
                }
                if !isPlanLocal {
                    state.Push(elementType, true, ColumnarCodePlanStackValueKind.Exact(), false, 0)
                    return
                }
                pointerKind := state.PlanLocalPointerKinds[localIndex]
                pointerAddressIndex := state.PlanLocalPointerAddressIndices[localIndex]
                if pointerKind < 0 {
                    throw new InvalidOperationException(schemaName + " managed-pointer plan local has no stable address provenance.")
                }
                if pointerKind == ColumnarCodePlanStackValueKind.UnassignedPlanLocalAddress() && pointerAddressIndex >= 0 && state.IsPlanLocalAssigned(pointerAddressIndex) {
                    pointerKind = ColumnarCodePlanStackValueKind.Exact()
                }
                state.PushPlanLocalAddress(elementType, pointerKind, false, 0, pointerAddressIndex)
            } else {
                state.Push(localType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
            }
        } else if opCodeValue == ColumnarCodePlanContract.Ldloca() {
            if localType.IsByRef {
                throw new InvalidOperationException(schemaName + " cannot take the address of a managed-pointer local.")
            }
            if isPlanLocal && !state.IsPlanLocalAssigned(localIndex) {
                state.PushPlanLocalAddress(localType, ColumnarCodePlanStackValueKind.UnassignedPlanLocalAddress(), false, localIndex, localIndex)
                return
            }
            if isPlanLocal {
                state.PushPlanLocalAddress(localType, ColumnarCodePlanStackValueKind.Exact(), false, 0, localIndex)
            } else {
                state.Push(localType, true, ColumnarCodePlanStackValueKind.Exact(), false, 0)
            }
        } else {
            value := state.Pop()
            storesManagedPointer := false
            if localType.IsByRef && value.IsAddress {
                storesManagedPointer = RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(
                    ColumnarRuntimeTypeFacts.RequiredElementType(localType),
                    value.ValueType
                )
            }
            if !storesManagedPointer && (value.IsAddress || !IsStackCompatible(localType, value.ValueType, value.ValueKind, value.LiteralKnown, value.LiteralValue)) {
                throw new InvalidOperationException(schemaName + " stloc value does not match its local type.")
            }
            if isPlanLocal {
                state.MarkPlanLocalAssigned(localIndex)
                if storesManagedPointer {
                    state.RecordPlanLocalPointer(localIndex, value.ValueKind, value.PlanLocalAddressIndex)
                }
            }
        }
    }

    static func ApplyMethodCall(plan: ColumnarCodePlan, operationIndex: int, methodIndex: int, opCodeValue: short, state: ColumnarCodePlanStackState, schemaName: string) {
        method := plan.Methods[methodIndex]
        usesDeclaredSignature := plan.MethodUsesDeclaredSignature[methodIndex]
        isStatic := usesDeclaredSignature ? plan.MethodIsStatic[methodIndex] : method.IsStatic
        declaringType := usesDeclaredSignature ? plan.MethodDeclaringTypes[methodIndex] : method.DeclaringType
        if declaringType == null {
            throw new InvalidOperationException(schemaName + " call method has no declaring type.")
        }
        if opCodeValue == ColumnarCodePlanContract.Callvirt() && (isStatic || declaringType.IsValueType) {
            throw new InvalidOperationException(schemaName + " callvirt requires a reference-type instance method.")
        }
        isAbstract := usesDeclaredSignature ? plan.MethodIsAbstract[methodIndex] : method.IsAbstract
        if opCodeValue == ColumnarCodePlanContract.Call() && isAbstract {
            throw new InvalidOperationException(schemaName + " call cannot target an abstract method.")
        }
        receiver: ColumnarCodePlanStackNode? = null
        constrainedReceiverType: Type? = null
        if operationIndex > 0 && plan.OperationKinds[operationIndex - 1] == ColumnarCodePlanContract.EmitInstructionOperation() && plan.OpCodeValues[operationIndex - 1] == ColumnarCodePlanContract.Constrained() && plan.OperandKinds[operationIndex - 1] == ColumnarCodePlanContract.TypeOperand() {
            constrainedReceiverType = plan.Types[plan.OperandIndices[operationIndex - 1]]
        }

        if usesDeclaredSignature {
            parameters := plan.MethodParameterTypes[methodIndex]
            parameterIndex := parameters.Length - 1
            while parameterIndex >= 0 {
                value := state.Pop()
                parameterType := parameters[parameterIndex]
                ValidateCallArgument(parameterType, value, parameterIndex, method.Name, IsOutParameter(method, parameterIndex), state, schemaName)
                parameterIndex -= 1
            }

            if !isStatic {
                selectedReceiver := state.Pop()
                receiver = selectedReceiver
                if constrainedReceiverType != null {
                    ValidateConstrainedReceiver(plan, declaringType, constrainedReceiverType, selectedReceiver.ValueType, selectedReceiver.IsAddress, selectedReceiver.ValueKind, method.Name, opCodeValue, schemaName)
                } else {
                    ValidateReceiver(declaringType, selectedReceiver.ValueType, selectedReceiver.IsAddress, selectedReceiver.ValueKind, method.Name, schemaName)
                }
            }
            declaredReturnType := plan.MethodReturnTypes[methodIndex]
            ApplyMethodReturn(plan, operationIndex, declaredReturnType, isStatic, method.Name, parameters.Length, method.IsSpecialName, receiver, state, schemaName)
            return
        }

        signatureMethod := GetMethodSignatureDefinition(method, schemaName)
        declaringArguments := DeclaringTypeArguments(declaringType)
        methodParameterDefinitions := signatureMethod.GetGenericArguments()
        genericArguments := method.GetGenericArguments()
        parameters := signatureMethod.GetParameters()
        parameterIndex := parameters.Length - 1
        while parameterIndex >= 0 {
            value := state.Pop()
            parameterType := ResolveMemberSignatureType(parameters[parameterIndex].ParameterType, declaringArguments, methodParameterDefinitions, genericArguments, schemaName)
            ValidateCallArgument(parameterType, value, parameterIndex, method.Name, parameters[parameterIndex].IsOut, state, schemaName)
            parameterIndex -= 1
        }

        if !isStatic {
            selectedReceiver := state.Pop()
            receiver = selectedReceiver
            if constrainedReceiverType != null {
                ValidateConstrainedReceiver(plan, declaringType, constrainedReceiverType, selectedReceiver.ValueType, selectedReceiver.IsAddress, selectedReceiver.ValueKind, method.Name, opCodeValue, schemaName)
            } else {
                ValidateReceiver(declaringType, selectedReceiver.ValueType, selectedReceiver.IsAddress, selectedReceiver.ValueKind, method.Name, schemaName)
            }
        }
        returnType := ResolveMemberSignatureType(signatureMethod.ReturnType, declaringArguments, methodParameterDefinitions, genericArguments, schemaName)
        ApplyMethodReturn(plan, operationIndex, returnType, isStatic, method.Name, parameters.Length, method.IsSpecialName, receiver, state, schemaName)
    }

    // ONE ARGUMENT AGAINST ONE PARAMETER, and the by-ref case is the reason this is its own owner.
    //
    // An ordinary parameter takes a VALUE and an address is a category error there; a `ref`/`out`
    // parameter is the exact mirror — it takes a MANAGED ADDRESS of the parameter's element type and
    // nothing else. Both arms are exact: neither admits a conversion, because a by-ref argument
    // aliases the caller's storage and a conversion would alias a temporary instead.
    // A `ref`/`out` ARGUMENT IS AN ADDRESS, and `out` is the one spelling that may pass the address of
    // storage NOTHING HAS WRITTEN YET — that is what `out` means, and the callee's assignment is what
    // makes the local definitely assigned afterwards, which is recorded here. A `ref` argument has no
    // such licence and still requires storage the plan has already established.
    static func ValidateCallArgument(parameterType: Type, value: ColumnarCodePlanStackNode, parameterIndex: int, methodName: string, isOut: bool, state: ColumnarCodePlanStackState, schemaName: string) {
        if parameterType.IsByRef {
            elementType := parameterType.GetElementType()
            if elementType == null {
                throw new InvalidOperationException(schemaName + " by-reference parameter " + parameterIndex.ToString() + " for '" + methodName + "' has no element type.")
            }

            unassignedOut := isOut && value.ValueKind == ColumnarCodePlanStackValueKind.UnassignedPlanLocalAddress()
            if !value.IsAddress || (value.ValueKind != ColumnarCodePlanStackValueKind.Exact() && !unassignedOut) || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(elementType, value.ValueType) {
                throw new InvalidOperationException(schemaName + " call argument " + parameterIndex.ToString() + " for '" + methodName + "' requires an exact managed address of '" + elementType.ToString() + "' (found '" + value.ValueType.ToString() + "', address " + value.IsAddress.ToString() + ", stack kind " + value.ValueKind.ToString() + ").")
            }

            if unassignedOut && value.PlanLocalAddressIndex >= 0 {
                state.MarkPlanLocalAssigned(value.PlanLocalAddressIndex)
            }

            return
        }

        if value.IsAddress || !IsStackCompatible(parameterType, value.ValueType, value.ValueKind, value.LiteralKnown, value.LiteralValue) {
            throw new InvalidOperationException(schemaName + " call argument " + parameterIndex.ToString() + " for '" + methodName + "' does not match its exact parameter type (expected '" + parameterType.ToString() + "', found '" + value.ValueType.ToString() + "', stack kind " + value.ValueKind.ToString() + ").")
        }
    }

    static func ApplyMethodReturn(plan: ColumnarCodePlan, operationIndex: int, returnType: Type, isStatic: bool, methodName: string, parameterCount: int, isSpecialName: bool, receiver: ColumnarCodePlanStackNode?, state: ColumnarCodePlanStackState, schemaName: string) {
        if IsVoidType(returnType) {
            ownerFragment := plan.OperationOwnerFragmentIndices[operationIndex]
            // A VALUE TYPE'S OBJECT INITIALIZER WRITES THROUGH THE TEMP'S ADDRESS, not through a
            // duplicated object reference: there is no reference to duplicate. The setter is called
            // on the SAME plan-local address the `initobj` beside it established, which is exactly
            // the shape the value-type `stfld` rule already admits for a field member — and an
            // `init` member is never a field, so without this an init-only member could not be set
            // on a value type at all.
            if !isStatic && receiver != null && receiver.IsAddress && receiver.ValueKind == ColumnarCodePlanStackValueKind.Exact() && receiver.PlanLocalAddressIndex >= 0 && receiver.PlanLocalAddressIndex < plan.PlanLocalCount && isSpecialName && parameterCount == 1 && methodName.StartsWith("set_", StringComparison.Ordinal) {
                return
            }

            preserved := state.Head
            if preserved != null {
                if isStatic || receiver == null || receiver.IsAddress || receiver.ValueKind != ColumnarCodePlanStackValueKind.Exact() || receiver.DuplicateOf != preserved || !isSpecialName || parameterCount != 1 || !methodName.StartsWith("set_", StringComparison.Ordinal) {
                    throw new InvalidOperationException(schemaName + " residual void calls require an instance setter on an exact duplicated receiver.")
                }
                return
            }

            if ownerFragment != 0 || !IsVoidType(plan.FragmentResultTypes[ownerFragment]) {
                throw new InvalidOperationException(schemaName + " void calls must be the root result or preserve an enclosing value.")
            }
            return
        }
        if returnType.IsByRef {
            elementType := returnType.GetElementType()
            if elementType == null || elementType.IsByRef || elementType.IsPointer {
                throw new InvalidOperationException(schemaName + " method ref return must address a supported storage type.")
            }
            state.Push(elementType, true, ColumnarCodePlanStackValueKind.Exact(), false, 0)
            return
        }
        state.Push(returnType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
    }

    static func GetMethodSignatureDefinition(method: MethodInfo, schemaName: string): MethodInfo {
        if !method.IsGenericMethod {
            return method
        }
        definition := method.GetGenericMethodDefinition()
        definitionArguments := definition.GetGenericArguments()
        constructedArguments := method.GetGenericArguments()
        if !definition.IsGenericMethodDefinition || definitionArguments.Length != constructedArguments.Length {
            throw new InvalidOperationException(schemaName + " constructed generic method identity is invalid.")
        }
        return definition
    }

    static func DeclaringTypeArguments(declaringType: Type): Type[] {
        if !declaringType.IsGenericType {
            return new Type[](0)
        }
        return declaringType.GetGenericArguments()
    }

    // Reflection.Emit constructed member wrappers can expose the generic definition's raw
    // declaring-type and method-type parameters. Rebuild the exact selected signature from
    // both argument sets so stack validation never depends on wrapper reflection identity.
    // An open definition standing in for its own instantiation is substitutable exactly when every
    // one of its arguments is a generic parameter this member's argument sets cover. `TypeBuilder`
    // definitions never are: inside `G<T>`'s own body the open builder IS the current instantiation,
    // which is how Reflection.Emit spells it, so substituting there would rewrite a correct token.
    static func IsSubstitutableOpenDefinition(signatureType: Type, declaringArguments: Type[], methodParameterDefinitions: Type[], methodArguments: Type[]): bool {
        if signatureType is TypeBuilder {
            return false
        }
        arguments := signatureType.GetGenericArguments()
        for argument in arguments {
            if !argument.IsGenericParameter {
                return false
            }
            isMethodParameter := GenericParameterIdentityIndex(methodParameterDefinitions, argument) >= 0 || argument.DeclaringMethod != null
            available := isMethodParameter ? methodArguments : declaringArguments
            position := argument.GenericParameterPosition
            if position < 0 || position >= available.Length {
                return false
            }
        }
        return arguments.Length > 0
    }

    static func GenericParameterIdentityIndex(definitions: Type[], candidate: Type): int {
        index := 0
        while index < definitions.Length {
            if Object.ReferenceEquals(definitions[index], candidate) {
                return index
            }
            index += 1
        }
        return -1
    }

    static func ResolveMemberSignatureType(signatureType: Type, declaringArguments: Type[], methodParameterDefinitions: Type[], methodArguments: Type[], schemaName: string): Type {
        if signatureType.IsGenericParameter {
            position := signatureType.GenericParameterPosition
            methodIdentityPosition := GenericParameterIdentityIndex(methodParameterDefinitions, signatureType)
            // GenericParameterBuilder can report no DeclaringMethod before its owner is baked, so
            // its exact definition identity is the authoritative MVAR/VAR distinction.
            if methodIdentityPosition >= 0 || signatureType.DeclaringMethod != null {
                if methodIdentityPosition >= 0 {
                    position = methodIdentityPosition
                }
                if position < 0 || position >= methodArguments.Length {
                    throw new InvalidOperationException(schemaName + " method generic parameter position is invalid.")
                }
                return methodArguments[position]
            }
            if position < 0 || position >= declaringArguments.Length {
                throw new InvalidOperationException(schemaName + " declaring-type generic parameter position is invalid.")
            }
            return declaringArguments[position]
        }
        // A GENERIC managed reference can answer the defensive SZ-array probe while its owner is
        // still unbaked. Preserve its actual element shape before asking the array question.
        if signatureType.IsByRef {

            // `ref T` / `out T`. Substituting THROUGH the reference is the whole point — a generic
            // method closed over `T` has `T&` in its raw signature, and the closed shape is a reference
            // to the substituted element. Without this arm the raw `T&` reached the compound refusal
            // below and every closed by-ref signature was rejected.
            byRefElement := signatureType.GetElementType()
            if byRefElement == null {
                throw new InvalidOperationException(schemaName + " by-reference method signature has no element type.")
            }

            return ResolveMemberSignatureType(byRefElement, declaringArguments, methodParameterDefinitions, methodArguments, schemaName).MakeByRefType()
        }
        if ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(signatureType) {
            elementType := signatureType.GetElementType()
            if elementType == null {
                throw new InvalidOperationException(schemaName + " method array signature has no element type.")
            }
            return ResolveMemberSignatureType(elementType, declaringArguments, methodParameterDefinitions, methodArguments, schemaName).MakeArrayType()
        }
        // A GENERIC TYPE DEFINITION in an open signature is substituted like any other generic
        // shape: `EqualityComparer<T>.Default` is typed `EqualityComparer<T>`, which the CLR spells
        // as the definition itself, and the selected signature for a closed instantiation is
        // `EqualityComparer<int>`. Skipping definitions compared a closed declaration against an
        // open handle and reported a mismatch.
        if signatureType.IsGenericType && (!signatureType.IsGenericTypeDefinition || IsSubstitutableOpenDefinition(signatureType, declaringArguments, methodParameterDefinitions, methodArguments)) {
            definition := signatureType.IsGenericTypeDefinition ? signatureType : signatureType.GetGenericTypeDefinition()
            signatureArguments := signatureType.GetGenericArguments()
            resolvedArguments := new Type[](signatureArguments.Length)
            i := 0
            while i < signatureArguments.Length {
                resolvedArguments[i] = ResolveMemberSignatureType(signatureArguments[i], declaringArguments, methodParameterDefinitions, methodArguments, schemaName)
                i += 1
            }
            return definition.MakeGenericType(resolvedArguments)
        }
        if signatureType.HasElementType {
            compoundElement := signatureType.GetElementType()
            if compoundElement == null {
                throw new InvalidOperationException(schemaName + " compound method signature has no element type.")
            }
            resolvedElement := ResolveMemberSignatureType(compoundElement, declaringArguments, methodParameterDefinitions, methodArguments, schemaName)
            if signatureType.IsByRef {
                return resolvedElement.MakeByRefType()
            }
            if !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(compoundElement, resolvedElement) {
                throw new InvalidOperationException(schemaName + " cannot substitute this compound method signature shape.")
            }
        }
        return signatureType
    }

    static func ApplyConstructor(plan: ColumnarCodePlan, constructorIndex: int, state: ColumnarCodePlanStackState, schemaName: string) {
        constructorInfo := plan.Constructors[constructorIndex]
        usesDeclaredSignature := plan.ConstructorUsesDeclaredSignature[constructorIndex]
        parameterTypes := usesDeclaredSignature ? plan.ConstructorParameterTypes[constructorIndex] : ConstructorParameterTypes(constructorInfo)
        parameterIndex := parameterTypes.Length - 1
        while parameterIndex >= 0 {
            value := state.Pop()
            parameterType := parameterTypes[parameterIndex]
            isOut := usesDeclaredSignature ? plan.ConstructorParameterOutFlags[constructorIndex][parameterIndex] : ConstructorParameterIsOut(constructorInfo, parameterIndex)
            ValidateCallArgument(parameterType, value, parameterIndex, ".ctor", isOut, state, schemaName)
            parameterIndex -= 1
        }
        declaringType := usesDeclaredSignature ? plan.ConstructorDeclaringTypes[constructorIndex] : constructorInfo.DeclaringType
        if declaringType == null {
            throw new InvalidOperationException(schemaName + " constructor has no declaring type.")
        }
        state.Push(declaringType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
    }

    static func ConstructorParameterIsOut(constructorInfo: ConstructorInfo, parameterIndex: int): bool {
        try {
            parameters := constructorInfo.GetParameters()
            return parameterIndex >= 0 && parameterIndex < parameters.Length && parameters[parameterIndex].IsOut
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }
    }

    static func ConstructorParameterTypes(constructorInfo: ConstructorInfo): Type[] {
        parameters := constructorInfo.GetParameters()
        result := new Type[](parameters.Length)
        i := 0
        while i < parameters.Length {
            result[i] = parameters[i].ParameterType
            i += 1
        }
        return result
    }

    static func ApplyField(plan: ColumnarCodePlan, fieldIndex: int, loadAddress: bool, state: ColumnarCodePlanStackState, schemaName: string) {
        field := plan.Fields[fieldIndex]
        usesDeclaredSignature := plan.FieldUsesDeclaredSignature[fieldIndex]
        isStatic := usesDeclaredSignature ? plan.FieldIsStatic[fieldIndex] : field.IsStatic
        if isStatic {
            throw new InvalidOperationException(schemaName + " ldfld handles must name instance fields.")
        }
        receiver := state.Pop()
        declaringType := usesDeclaredSignature ? plan.FieldDeclaringTypes[fieldIndex] : field.DeclaringType
        if declaringType == null {
            throw new InvalidOperationException(schemaName + " field has no declaring type.")
        }
        ValidateReceiver(declaringType, receiver.ValueType, receiver.IsAddress, receiver.ValueKind, "field", schemaName)
        state.Push(usesDeclaredSignature ? plan.FieldValueTypes[fieldIndex] : field.FieldType, loadAddress, ColumnarCodePlanStackValueKind.Exact(), false, 0)
    }

    // `loadAddress` is the `ldsflda` half. An init-only static has storage a constructor writes, so
    // taking its address in an ordinary body would hand out a writable reference to a field the
    // language calls readonly; that is refused here rather than at the planner, so no caller can
    // reach it. A literal has no storage at all and neither row may name one.
    static func ApplyStaticField(plan: ColumnarCodePlan, fieldIndex: int, loadAddress: bool, state: ColumnarCodePlanStackState, schemaName: string) {
        field := plan.Fields[fieldIndex]
        usesDeclaredSignature := plan.FieldUsesDeclaredSignature[fieldIndex]
        isStatic := usesDeclaredSignature ? plan.FieldIsStatic[fieldIndex] : field.IsStatic
        if !isStatic || field.IsLiteral {
            throw new InvalidOperationException(schemaName + " ldsfld handles must name non-literal static fields.")
        }
        if loadAddress && field.IsInitOnly {
            throw new InvalidOperationException(schemaName + " ldsflda handles cannot name init-only fields.")
        }
        state.Push(usesDeclaredSignature ? plan.FieldValueTypes[fieldIndex] : field.FieldType, loadAddress, ColumnarCodePlanStackValueKind.Exact(), false, 0)
    }

    static func ApplyFieldStore(plan: ColumnarCodePlan, fieldIndex: int, state: ColumnarCodePlanStackState, schemaName: string) {
        field := plan.Fields[fieldIndex]
        if field.IsInitOnly {
            throw new InvalidOperationException(schemaName + " stfld handles cannot name init-only fields.")
        }
        usesDeclaredSignature := plan.FieldUsesDeclaredSignature[fieldIndex]
        isStatic := usesDeclaredSignature ? plan.FieldIsStatic[fieldIndex] : field.IsStatic
        if isStatic {
            throw new InvalidOperationException(schemaName + " stfld handles must name instance fields.")
        }

        expectedValueType := usesDeclaredSignature ? plan.FieldValueTypes[fieldIndex] : field.FieldType
        value := state.Pop()
        if value.IsAddress || !IsStackCompatible(expectedValueType, value.ValueType, value.ValueKind, value.LiteralKnown, value.LiteralValue) {
            throw new InvalidOperationException(schemaName + " stfld value does not match its exact field type.")
        }

        declaringType := usesDeclaredSignature ? plan.FieldDeclaringTypes[fieldIndex] : field.DeclaringType
        if declaringType == null {
            throw new InvalidOperationException(schemaName + " stfld field has no declaring type.")
        }
        receiver := state.Pop()
        ValidateReceiver(declaringType, receiver.ValueType, receiver.IsAddress, receiver.ValueKind, "field", schemaName)
        if declaringType.IsValueType {
            if receiver.PlanLocalAddressIndex < 0 || receiver.PlanLocalAddressIndex >= plan.PlanLocalCount {
                throw new InvalidOperationException(schemaName + " value-type stfld receivers must originate from an exact plan-local address.")
            }
            return
        }

        preserved := state.Head
        if preserved == null || receiver.DuplicateOf != preserved {
            throw new InvalidOperationException(schemaName + " reference stfld receivers must duplicate the preserved object-initializer result.")
        }
    }

    static func ValidateReceiver(expectedType: Type, actualType: Type, isAddress: bool, actualKind: int, memberName: string, schemaName: string) {
        if actualKind != ColumnarCodePlanStackValueKind.Exact() && actualKind != ColumnarCodePlanStackValueKind.BoxedExact() {
            throw new InvalidOperationException(schemaName + " receiver for '" + memberName + "' must have an exact semantic type.")
        }
        if expectedType.IsValueType {
            if actualKind != ColumnarCodePlanStackValueKind.Exact() || !isAddress || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(expectedType, actualType) {
                throw new InvalidOperationException(schemaName + " value-type receiver for '" + memberName + "' requires an exact managed address.")
            }
        } else if isAddress || !IsStackCompatible(expectedType, actualType, actualKind, false, 0) {
            throw new InvalidOperationException(schemaName + " reference receiver for '" + memberName + "' does not match its declaring type.")
        }
    }

    // constrained. callvirt receives the address of the exact type named by the prefix. The
    // declaring type remains the selected method's owner (for example System.Object), while the
    // generic receiver's constraints prove that the selected owner is available on that type.
    static func ValidateConstrainedReceiver(plan: ColumnarCodePlan, expectedType: Type, constrainedType: Type, actualType: Type, isAddress: bool, actualKind: int, memberName: string, opCodeValue: short, schemaName: string) {
        ownerAvailable := expectedType == typeof(object) || ReferenceAssignableFrom(expectedType, constrainedType) || DeclaredConstraintProvides(plan, constrainedType, expectedType)
        if opCodeValue != ColumnarCodePlanContract.Callvirt() || actualKind != ColumnarCodePlanStackValueKind.Exact() || !isAddress || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(constrainedType, actualType) || !ownerAvailable {
            throw new InvalidOperationException(schemaName + " constrained receiver for '" + memberName + "' must be an exact managed address whose constraints provide the method's declaring type.")
        }
    }

    // While the generic parameter is still a builder, reflection cannot walk its constraints, so the
    // owner check uses the declared constraints the planner recorded for it: the method's declaring
    // type must be one of them, or a type that one of them converts to.
    static func DeclaredConstraintProvides(plan: ColumnarCodePlan, constrainedType: Type, expectedType: Type): bool {
        if !constrainedType.IsGenericParameter {
            return false
        }
        index := 0
        while index < plan.ConstraintProofCount {
            if Object.ReferenceEquals(plan.ConstraintProofParameters[index], constrainedType) {
                constraint := plan.ConstraintProofConstraints[index]
                if ReferenceAssignableFrom(expectedType, constraint) || ColumnarReferenceConversionFacts.RuntimeInterfaceEqualsOrExtends(constraint, expectedType) {
                    return true
                }
            }
            index += 1
        }
        return false
    }

    static func ApplyArrayElementLoad(opCodeValue: short, requestedType: Type, hasRequestedType: bool, state: ColumnarCodePlanStackState, schemaName: string) {
        indexValue := state.Pop()
        if indexValue.IsAddress || !IsArrayIndex(indexValue.ValueType, indexValue.ValueKind, indexValue.LiteralKnown) {
            throw new InvalidOperationException(schemaName + " array element loads require exact Int32 or literal I4 index.")
        }
        arrayValue := state.Pop()
        arrayType := arrayValue.ValueType
        elementType := RequireSzArray(arrayType, arrayValue.IsAddress, schemaName)

        if opCodeValue == ColumnarCodePlanContract.Ldelem() {
            if !hasRequestedType || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(requestedType, elementType) {
                throw new InvalidOperationException(schemaName + " ldelem type operands must exactly match the array element type.")
            }
        } else if !TypedElementOpcodeMatches(opCodeValue, elementType) {
            throw new InvalidOperationException(schemaName + " typed ldelem opcode does not match the array element type.")
        }
        state.Push(elementType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
    }

    static func ApplyArrayElementStore(opCodeValue: short, requestedType: Type, hasRequestedType: bool, state: ColumnarCodePlanStackState, schemaName: string) {
        value := state.Pop()
        indexValue := state.Pop()
        arrayValue := state.Pop()

        if indexValue.IsAddress || !IsArrayIndex(indexValue.ValueType, indexValue.ValueKind, indexValue.LiteralKnown) {
            throw new InvalidOperationException(schemaName + " array element stores require exact Int32 or literal I4 index.")
        }
        elementType := RequireSzArray(arrayValue.ValueType, arrayValue.IsAddress, schemaName)

        if opCodeValue == ColumnarCodePlanContract.Stelem() {
            if !hasRequestedType || !RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(requestedType, elementType) {
                throw new InvalidOperationException(schemaName + " stelem type operands must exactly match the array element type.")
            }
        } else if !TypedStoreOpcodeMatches(opCodeValue, elementType) {
            throw new InvalidOperationException(schemaName + " typed stelem opcode does not match the array element type.")
        }

        if value.IsAddress || !IsStackCompatible(elementType, value.ValueType, value.ValueKind, value.LiteralKnown, value.LiteralValue) {
            throw new InvalidOperationException(schemaName + " stelem value does not match the array element type.")
        }

        preserved := state.Head
        if preserved == null || arrayValue.DuplicateOf != preserved {
            throw new InvalidOperationException(schemaName + " stelem arrays must duplicate the preserved array-construction result.")
        }
    }

    static func RequireSzArray(arrayType: Type, isAddress: bool, schemaName: string): Type {
        if isAddress || arrayType == null || !ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(arrayType) {
            throw new InvalidOperationException(schemaName + " array operations require a single-dimensional zero-based array value.")
        }
        elementType := arrayType.GetElementType()
        if elementType == null {
            throw new InvalidOperationException(schemaName + " array type has no element type.")
        }
        ValidateStorableType(elementType, "array element", schemaName)
        return elementType
    }

    static func TypedElementOpcodeMatches(opCodeValue: short, elementType: Type): bool {
        if opCodeValue == ColumnarCodePlanContract.LdelemU1() {
            return elementType == typeof(bool)
        }
        if opCodeValue == ColumnarCodePlanContract.LdelemU2() {
            return elementType == typeof(char)
        }
        if opCodeValue == ColumnarCodePlanContract.LdelemI4() {
            return elementType == typeof(int)
        }
        if opCodeValue == ColumnarCodePlanContract.LdelemU4() {
            return elementType == typeof(uint)
        }
        if opCodeValue == ColumnarCodePlanContract.LdelemI8() {
            return elementType == typeof(long) || elementType == typeof(ulong)
        }
        if opCodeValue == ColumnarCodePlanContract.LdelemR4() {
            return elementType == typeof(float)
        }
        if opCodeValue == ColumnarCodePlanContract.LdelemR8() {
            return elementType == typeof(double)
        }
        if opCodeValue == ColumnarCodePlanContract.LdelemRef() {
            return !elementType.IsValueType && !elementType.IsGenericParameter
        }
        return false
    }

    // The typed byref-dereference family (ldind.i1..ldind.r8). Each opcode pops one managed address
    // to its specific primitive slot and pushes that slot's value, exactly as ldind.ref pops a
    // reference address and pushes the reference — ldind.ref is validated on its own arm because its
    // element must be a reference type, whereas these validate the exact element primitive.
    static func IsScalarIndirectLoadOpcode(opCodeValue: short): bool {
        return opCodeValue == ColumnarCodePlanContract.LdindI1() || opCodeValue == ColumnarCodePlanContract.LdindU1() || opCodeValue == ColumnarCodePlanContract.LdindI2() || opCodeValue == ColumnarCodePlanContract.LdindU2() || opCodeValue == ColumnarCodePlanContract.LdindI4() || opCodeValue == ColumnarCodePlanContract.LdindU4() || opCodeValue == ColumnarCodePlanContract.LdindI8() || opCodeValue == ColumnarCodePlanContract.LdindR4() || opCodeValue == ColumnarCodePlanContract.LdindR8()
    }

    static func ApplyScalarIndirectLoad(opCodeValue: short, state: ColumnarCodePlanStackState, schemaName: string) {
        value := state.Pop()
        if !value.IsAddress || value.ValueKind != ColumnarCodePlanStackValueKind.Exact() || !TypedIndirectOpcodeMatches(opCodeValue, value.ValueType) {
            throw new InvalidOperationException(schemaName + " a typed ldind opcode requires an exact managed address to its " + "element type.")
        }
        // Push the loaded slot's declared element type as an exact value, exactly like ldloc of a
        // local of that type: a small-int element (sbyte/byte/short/ushort/char) promotes at the
        // consuming operation, and an Int64/UInt64 element is a known exact slot, not a contextual
        // I8Slot, because the address pins the element's signedness.
        state.Push(value.ValueType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
    }

    static func TypedIndirectOpcodeMatches(opCodeValue: short, elementType: Type): bool {
        if opCodeValue == ColumnarCodePlanContract.LdindI1() {
            return elementType == typeof(sbyte)
        }
        if opCodeValue == ColumnarCodePlanContract.LdindU1() {
            return elementType == typeof(byte) || elementType == typeof(bool)
        }
        if opCodeValue == ColumnarCodePlanContract.LdindI2() {
            return elementType == typeof(short)
        }
        if opCodeValue == ColumnarCodePlanContract.LdindU2() {
            return elementType == typeof(char) || elementType == typeof(ushort)
        }
        if opCodeValue == ColumnarCodePlanContract.LdindI4() {
            return elementType == typeof(int)
        }
        if opCodeValue == ColumnarCodePlanContract.LdindU4() {
            return elementType == typeof(uint)
        }
        if opCodeValue == ColumnarCodePlanContract.LdindI8() {
            return elementType == typeof(long) || elementType == typeof(ulong)
        }
        if opCodeValue == ColumnarCodePlanContract.LdindR4() {
            return elementType == typeof(float)
        }
        if opCodeValue == ColumnarCodePlanContract.LdindR8() {
            return elementType == typeof(double)
        }
        return false
    }

    static func TypedStoreOpcodeMatches(opCodeValue: short, elementType: Type): bool {
        if opCodeValue == ColumnarCodePlanContract.StelemI1() {
            return elementType == typeof(bool)
        }
        if opCodeValue == ColumnarCodePlanContract.StelemI2() {
            return elementType == typeof(char)
        }
        if opCodeValue == ColumnarCodePlanContract.StelemI4() {
            return elementType == typeof(int) || elementType == typeof(uint)
        }
        if opCodeValue == ColumnarCodePlanContract.StelemI8() {
            return elementType == typeof(long) || elementType == typeof(ulong)
        }
        if opCodeValue == ColumnarCodePlanContract.StelemR4() {
            return elementType == typeof(float)
        }
        if opCodeValue == ColumnarCodePlanContract.StelemR8() {
            return elementType == typeof(double)
        }
        if opCodeValue == ColumnarCodePlanContract.StelemRef() {
            return !elementType.IsValueType && !elementType.IsGenericParameter
        }
        return false
    }

    static func IsStackCompatible(expectedType: Type?, actualType: Type, actualKind: int, literalKnown: bool, literalValue: int): bool {
        if expectedType == null {
            return false
        }
        if actualKind == ColumnarCodePlanStackValueKind.LiteralI4() {
            return IsLiteralI4Destination(expectedType, literalKnown, literalValue)
        }
        if actualKind == ColumnarCodePlanStackValueKind.I8Slot() {
            return IsI8Destination(expectedType)
        }
        if actualKind == ColumnarCodePlanStackValueKind.NullReference() {
            return !expectedType.IsValueType && !expectedType.IsGenericParameter
        }
        if actualKind == ColumnarCodePlanStackValueKind.BoxedExact() {
            if expectedType.IsValueType || expectedType.IsGenericParameter {
                return false
            }
            if expectedType == typeof(object) {
                return true
            }
            return ReferenceAssignableFrom(expectedType, actualType)
        }
        if actualKind != ColumnarCodePlanStackValueKind.Exact() {
            return false
        }
        if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(expectedType, actualType) {
            return true
        }
        return !expectedType.IsValueType && !actualType.IsValueType && ReferenceAssignableFrom(expectedType, actualType)
    }

    static func IsOutParameter(method: MethodInfo, parameterIndex: int): bool {
        try {
            parameters := method.GetParameters()
            return parameters != null && parameterIndex >= 0 && parameterIndex < parameters.Length && parameters[parameterIndex].IsOut
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }
    }

    static func IsExactPrimitiveAddOperand(value: ColumnarCodePlanStackNode, expectedType: Type): bool {
        return !value.IsAddress && value.ValueType == expectedType && value.ValueKind == ColumnarCodePlanStackValueKind.Exact()
    }

    static func IsIntPromotableAddOperand(value: ColumnarCodePlanStackNode): bool {
        if value.IsAddress {
            return false
        }
        if value.ValueKind == ColumnarCodePlanStackValueKind.Exact() {
            return ColumnarNumericFacts.IsIntPromotable(value.ValueType)
        }
        return value.ValueType == typeof(int) && value.ValueKind == ColumnarCodePlanStackValueKind.LiteralI4() && value.LiteralKnown
    }

    static func IsIntPromotablePair(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): bool {
        return IsIntPromotableAddOperand(left) && IsIntPromotableAddOperand(right)
    }

    static func IsExactPrimitivePair(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode, expectedType: Type): bool {
        return IsExactPrimitiveAddOperand(left, expectedType) && IsExactPrimitiveAddOperand(right, expectedType)
    }

    // Add/Sub/Mul admit an Int32-promotable pair or an exact matching wider primitive pair.
    static func BinaryArithmeticResultType(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): Type? {
        if IsIntPromotablePair(left, right) {
            return typeof(int)
        }
        if IsExactPrimitivePair(left, right, typeof(long)) {
            return typeof(long)
        }
        if IsExactPrimitivePair(left, right, typeof(uint)) {
            return typeof(uint)
        }
        if IsExactPrimitivePair(left, right, typeof(ulong)) {
            return typeof(ulong)
        }
        if IsExactPrimitivePair(left, right, typeof(float)) {
            return typeof(float)
        }
        if IsExactPrimitivePair(left, right, typeof(double)) {
            return typeof(double)
        }
        return null
    }

    // Signed div/rem admit an Int32-promotable pair or an exact long/float/double pair only;
    // unsigned integer division must route through div.un/rem.un instead.
    static func BinarySignedDivResultType(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): Type? {
        if IsIntPromotablePair(left, right) {
            return typeof(int)
        }
        if IsExactPrimitivePair(left, right, typeof(long)) {
            return typeof(long)
        }
        if IsExactPrimitivePair(left, right, typeof(float)) {
            return typeof(float)
        }
        if IsExactPrimitivePair(left, right, typeof(double)) {
            return typeof(double)
        }
        return null
    }

    // Unsigned div.un/rem.un admit only an exact matching UInt32 or UInt64 pair.
    static func BinaryUnsignedDivResultType(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): Type? {
        if IsExactPrimitivePair(left, right, typeof(uint)) {
            return typeof(uint)
        }
        if IsExactPrimitivePair(left, right, typeof(ulong)) {
            return typeof(ulong)
        }
        return null
    }

    // And/Or/Xor admit an Int32-promotable pair, an exact long/uint/ulong pair, or a
    // non-short-circuit logical Boolean pair over the shared Int32 slot.
    static func BinaryBitwiseResultType(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): Type? {
        if IsIntPromotablePair(left, right) {
            return typeof(int)
        }
        if IsExactPrimitivePair(left, right, typeof(long)) {
            return typeof(long)
        }
        if IsExactPrimitivePair(left, right, typeof(uint)) {
            return typeof(uint)
        }
        if IsExactPrimitivePair(left, right, typeof(ulong)) {
            return typeof(ulong)
        }
        if IsExactPrimitivePair(left, right, typeof(bool)) {
            return typeof(bool)
        }
        // ONE enum, on both sides. The stack form is the enum's underlying integral type, so the
        // opcode is already the right one; the result keeps the ENUM type rather than promoting.
        // A mixed enum pair is not this shape and stays refused.
        if IsExactBitwiseEnumPair(left, right) {
            return left.ValueType
        }
        return null
    }

    // Both operands are the exact same bitwise-admitted enum value. An address slot, a literal slot
    // and a mismatched pair are all refused, so this widens nothing but the one shape the primitive
    // binary planner now selects and/or/xor for.
    static func IsExactBitwiseEnumPair(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): bool {
        if left.IsAddress || right.IsAddress {
            return false
        }
        if left.ValueKind != ColumnarCodePlanStackValueKind.Exact() || right.ValueKind != ColumnarCodePlanStackValueKind.Exact() {
            return false
        }
        if left.ValueType != right.ValueType {
            return false
        }
        return ColumnarNumericFacts.IsBitwiseEnum(left.ValueType)
    }

    // C#'S ENUM ADDITION AND SUBTRACTION, AS STACK SHAPES: `E + U` and `U + E` leave an E, `E - U`
    // leaves an E, and `E - E` leaves U. The CLR carries an enum as its underlying value, so the
    // instruction is the underlying type's own and only the RESULT type reads through the enum. Only
    // the 32- and 64-bit underlying types are shapes: a narrower one must be brought back to its own
    // width after the instruction, which a plan cannot express while keeping the enum type, so the
    // primitive binary planner never selects it. `sign` is 1 when the instruction is a checked SIGNED
    // one and 2 when it is a checked UNSIGNED one, and the underlying type must agree; 0 admits both.
    static func EnumArithmeticResultType(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode, isAdd: bool, sign: int): Type? {
        leftUnderlying := StackEnumUnderlyingType(left)
        rightUnderlying := StackEnumUnderlyingType(right)
        underlying := leftUnderlying
        if underlying == null {
            underlying = rightUnderlying
        }
        if underlying == null {
            return null
        }
        unsigned := underlying == typeof(uint) || underlying == typeof(ulong)
        if (sign == 1 && unsigned) || (sign == 2 && !unsigned) {
            return null
        }
        if leftUnderlying != null && rightUnderlying != null {
            if isAdd || !IsExactBitwiseEnumPair(left, right) {
                return null
            }
            return underlying
        }
        if leftUnderlying != null {
            if !IsEnumStackOperand(right, underlying) {
                return null
            }
            return left.ValueType
        }
        if !isAdd || !IsEnumStackOperand(left, underlying) {
            return null
        }
        return right.ValueType
    }

    // An exact enum value whose underlying type is one the planner computes enum arithmetic in.
    static func StackEnumUnderlyingType(value: ColumnarCodePlanStackNode): Type? {
        if value.IsAddress || value.ValueKind != ColumnarCodePlanStackValueKind.Exact() {
            return null
        }
        underlying := ColumnarNumericFacts.BitwiseEnumUnderlyingType(value.ValueType)
        if underlying == typeof(int) || underlying == typeof(uint) || underlying == typeof(long) || underlying == typeof(ulong) {
            return underlying
        }
        return null
    }

    // The integral side of enum arithmetic, already in the enum's stack form.
    static func IsEnumStackOperand(value: ColumnarCodePlanStackNode, underlying: Type): bool {
        if value.IsAddress {
            return false
        }
        if underlying == typeof(int) || underlying == typeof(uint) {
            return IsIntPromotableAddOperand(value) || IsExactPrimitiveAddOperand(value, typeof(uint))
        }
        return (value.ValueType == typeof(long) || value.ValueType == typeof(ulong)) && (value.ValueKind == ColumnarCodePlanStackValueKind.Exact() || value.ValueKind == ColumnarCodePlanStackValueKind.I8Slot())
    }

    // Checked signed add/sub/mul overflow admit an Int32-promotable pair or an exact Int64 pair.
    static func BinarySignedOverflowResultType(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): Type? {
        if IsIntPromotablePair(left, right) {
            return typeof(int)
        }
        if IsExactPrimitivePair(left, right, typeof(long)) {
            return typeof(long)
        }
        return null
    }

    // Checked unsigned add/sub/mul overflow admit only an exact UInt32 or UInt64 pair.
    static func BinaryUnsignedOverflowResultType(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): Type? {
        if IsExactPrimitivePair(left, right, typeof(uint)) {
            return typeof(uint)
        }
        if IsExactPrimitivePair(left, right, typeof(ulong)) {
            return typeof(ulong)
        }
        return null
    }

    // A shift's left operand keeps its own type; an Int32-promotable slot counts as Int32. shr
    // requires a signed left operand and shr.un requires an unsigned one, so the caller selects
    // which families it admits.
    static func ShiftLeftResultType(left: ColumnarCodePlanStackNode, allowSigned: bool, allowUnsigned: bool): Type? {
        if allowSigned && IsIntPromotableAddOperand(left) {
            return typeof(int)
        }
        if allowSigned && IsExactPrimitiveAddOperand(left, typeof(long)) {
            return typeof(long)
        }
        if allowUnsigned && IsExactPrimitiveAddOperand(left, typeof(uint)) {
            return typeof(uint)
        }
        if allowUnsigned && IsExactPrimitiveAddOperand(left, typeof(ulong)) {
            return typeof(ulong)
        }
        return null
    }

    // Signed cgt/clt admit an Int32-promotable pair or an exact long/float/double pair.
    static func IsSignedComparablePair(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): bool {
        return IsIntPromotablePair(left, right) || IsExactPrimitivePair(left, right, typeof(long)) || IsExactPrimitivePair(left, right, typeof(float)) || IsExactPrimitivePair(left, right, typeof(double)) || IsExactOrderedEnumPair(left, right, false)
    }

    // Unsigned cgt.un/clt.un admit only an exact matching UInt32 or UInt64 pair, or one enum whose
    // underlying type is one of those two.
    static func IsUnsignedComparablePair(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): bool {
        return IsExactPrimitivePair(left, right, typeof(uint)) || IsExactPrimitivePair(left, right, typeof(ulong)) || IsExactOrderedEnumPair(left, right, true)
    }

    // One enum on both sides, ordered by the instruction its UNDERLYING type orders with: the
    // primitive binary planner selects cgt/clt for a signed underlying type and cgt.un/clt.un for
    // `uint`/`ulong`, and this is the stack-shape half of that same choice.
    static func IsExactOrderedEnumPair(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode, unsigned: bool): bool {
        if !IsExactBitwiseEnumPair(left, right) {
            return false
        }
        underlying := ColumnarNumericFacts.BitwiseEnumUnderlyingType(left.ValueType)
        unsignedUnderlying := underlying == typeof(uint) || underlying == typeof(ulong)
        return unsignedUnderlying == unsigned
    }

    // ceq admits an Int32-promotable pair, an exact matching long/uint/ulong/float/double pair, an
    // exact enum pair, or an exact Boolean pair (`a == b` over two Booleans compares their shared
    // Int32 slot), in addition to exact reference pairs, which include a target-typed null comparison.
    static func IsEqualityComparablePair(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): bool {
        referencePair := !left.IsAddress && !right.IsAddress && left.ValueKind == ColumnarCodePlanStackValueKind.Exact() && right.ValueKind == ColumnarCodePlanStackValueKind.Exact() && !left.ValueType.IsValueType && !right.ValueType.IsValueType && left.ValueType != typeof(string) && right.ValueType != typeof(string) && !left.ValueType.IsGenericParameter && !right.ValueType.IsGenericParameter && RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(left.ValueType, right.ValueType)
        return referencePair || IsIntPromotablePair(left, right) || IsExactPrimitivePair(left, right, typeof(long)) || IsExactPrimitivePair(left, right, typeof(uint)) || IsExactPrimitivePair(left, right, typeof(ulong)) || IsExactPrimitivePair(left, right, typeof(float)) || IsExactPrimitivePair(left, right, typeof(double)) || IsExactPrimitivePair(left, right, typeof(bool)) || IsExactEnumPair(left, right)
    }

    static func IsExactEnumPair(left: ColumnarCodePlanStackNode, right: ColumnarCodePlanStackNode): bool {
        return !left.IsAddress && !right.IsAddress && left.ValueKind == ColumnarCodePlanStackValueKind.Exact() && right.ValueKind == ColumnarCodePlanStackValueKind.Exact() && RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(left.ValueType, right.ValueType) && RuntimeTypeShapeFacts.IsEnumType(left.ValueType)
    }

    // An Int64 slot's signedness is decided by where it lands: a `long`, a `ulong`, or an enum backed
    // by one of them, which the CLR carries as exactly that slot (`IOControlCode.AbsorbRouterAlert` is
    // an `ldc.i8`), just as a literal I4 lands in an `int`-backed enum.
    static func IsI8Destination(expectedType: Type): bool {
        if ColumnarAttributeBlobWriter.IsUnbakedBuilderType(expectedType) {
            return false
        }
        storage := TypeInfoIdentityFacts.RuntimeEnumUnderlyingType(expectedType) ?? expectedType
        return storage.FullName == "System.Int64" || storage.FullName == "System.UInt64"
    }

    // Reflection.Emit creates fresh SymbolType and TypeBuilderInstantiation wrappers
    // around the same unbaked generic arguments. Wrapper shells compare structurally;
    // ordinary types and the generic arguments themselves retain exact identity.
    static func ReferenceAssignableFrom(expectedType: Type, actualType: Type): bool {
        if RuntimeTypeShapeFacts.ExactTypeShapeMatchesWithGenericParameterIdentity(expectedType, actualType) {
            return true
        }

        if ColumnarReferenceConversionFacts.IsExactKnownUpcast(actualType, expectedType) {
            return true
        }

        try {
            return expectedType.IsAssignableFrom(actualType)
        } catch ex: NotSupportedException {
            return false
        } catch ex: NotImplementedException {
            return false
        }
    }

    static func IsArrayIndex(valueType: Type, valueKind: int, literalKnown: bool): bool {
        return (valueKind == ColumnarCodePlanStackValueKind.LiteralI4() && literalKnown) || (valueKind == ColumnarCodePlanStackValueKind.Exact() && valueType == typeof(int))
    }

    static func IsBooleanCondition(valueType: Type, valueKind: int, literalKnown: bool, literalValue: int): bool {
        return (valueKind == ColumnarCodePlanStackValueKind.LiteralI4() && literalKnown && (literalValue == 0 || literalValue == 1)) || (valueKind == ColumnarCodePlanStackValueKind.Exact() && valueType == typeof(bool))
    }

    // WHAT `brtrue`/`brfalse` MAY TEST. The Boolean condition above, and — because ECMA-335 III.3.17
    // says so — an OBJECT REFERENCE, which those two opcodes test against null.
    //
    // The v3 model used to be narrower than the CIL it writes, and the narrowness was invisible
    // because the method-body schema has its own structural validation and never runs this walk. So
    // `ColumnarConditionalPlanner`'s reference `??` arm — `dup; brtrue; pop; <fallback>` — emitted
    // inside a body and had no v3 spelling at all, which is what made a reference `??` untypable in a
    // call's ARGUMENT (see that owner for what it cost). A managed ADDRESS is still refused, by the
    // `IsAddress` test at each call site, and so is every value type: `brtrue` over an unboxed struct
    // is not a null test and never was.
    static func IsBranchCondition(valueType: Type, valueKind: int, literalKnown: bool, literalValue: int): bool {
        if IsBooleanCondition(valueType, valueKind, literalKnown, literalValue) {
            return true
        }
        if valueKind == ColumnarCodePlanStackValueKind.NullReference() || valueKind == ColumnarCodePlanStackValueKind.BoxedExact() {
            return true
        }
        return valueKind == ColumnarCodePlanStackValueKind.Exact() && !valueType.IsValueType && !valueType.IsGenericParameter && !valueType.IsPointer && !valueType.IsFunctionPointer && !valueType.IsByRef
    }

    // Pop one castable scalar and push the exact narrowing/reinterpreting target of a conv opcode.
    static func PushCastConversion(state: ColumnarCodePlanStackState, schemaName: string, opcodeName: string, targetType: Type) {
        value := state.Pop()
        if value.IsAddress || !CanConvertCastScalar(value.ValueType, value.ValueKind, value.LiteralKnown) {
            throw new InvalidOperationException(schemaName + " " + opcodeName + " requires an exact numeric scalar operand.")
        }
        state.Push(targetType, false, ColumnarCodePlanStackValueKind.Exact(), false, 0)
    }

    // conv.i4 consumes any numeric scalar on the CIL stack. The range/index owner only ever feeds
    // the i4-slot set; the explicit-cast owner also narrows Int64/UInt64/Single/Double down to Int32.
    static func CanConvertToI4(valueType: Type, valueKind: int, literalKnown: bool): bool {
        return (valueKind == ColumnarCodePlanStackValueKind.LiteralI4() && literalKnown) || valueKind == ColumnarCodePlanStackValueKind.NativeUnsigned() || (valueKind == ColumnarCodePlanStackValueKind.Exact() && (IsCastableScalarStackType(valueType) || (valueType.IsEnum && valueType.GetEnumUnderlyingType() == typeof(int))))
    }

    static func CanWidenToI8(valueType: Type, valueKind: int): bool {
        return valueKind == ColumnarCodePlanStackValueKind.LiteralI4() || (valueKind == ColumnarCodePlanStackValueKind.Exact() && IsCastableScalarStackType(valueType))
    }

    static func CanWidenToR4(valueType: Type, valueKind: int): bool {
        return valueKind == ColumnarCodePlanStackValueKind.LiteralI4() || (valueKind == ColumnarCodePlanStackValueKind.Exact() && IsCastableScalarStackType(valueType))
    }

    static func CanWidenToR8(valueType: Type, valueKind: int): bool {
        return valueKind == ColumnarCodePlanStackValueKind.LiteralI4() || (valueKind == ColumnarCodePlanStackValueKind.Exact() && IsCastableScalarStackType(valueType))
    }

    // The exact numeric scalars an explicit-cast conversion opcode may consume. decimal never
    // reaches a conv opcode: it converts through its System.Decimal operator statics instead.
    static func IsCastableScalarStackType(valueType: Type): bool {
        return valueType == typeof(int) || valueType == typeof(long) || valueType == typeof(uint) || valueType == typeof(ulong) || valueType == typeof(short) || valueType == typeof(ushort) || valueType == typeof(byte) || valueType == typeof(sbyte) || valueType == typeof(char) || valueType == typeof(float) || valueType == typeof(double)
    }

    // A conv arm accepts a literal I4, a native length, or an exact numeric scalar (or an
    // i4-underlying enum, whose stack value is its Int32). decimal is excluded by design.
    static func CanConvertCastScalar(valueType: Type, valueKind: int, literalKnown: bool): bool {
        return (valueKind == ColumnarCodePlanStackValueKind.LiteralI4() && literalKnown) || valueKind == ColumnarCodePlanStackValueKind.NativeUnsigned() || (valueKind == ColumnarCodePlanStackValueKind.Exact() && (IsCastableScalarStackType(valueType) || (valueType.IsEnum && valueType.GetEnumUnderlyingType() == typeof(int))))
    }

    static func IsLiteralI4Destination(valueType: Type, literalKnown: bool, literalValue: int): bool {
        if valueType == typeof(int) || valueType == typeof(uint) {
            return true
        }
        if valueType.IsEnum {
            return IsLiteralI4Destination(valueType.GetEnumUnderlyingType(), literalKnown, literalValue)
        }
        if !literalKnown {
            return false
        }
        if valueType == typeof(bool) {
            return literalValue == 0 || literalValue == 1
        }
        if valueType == typeof(byte) {
            return literalValue >= 0 && literalValue <= 255
        }
        if valueType == typeof(sbyte) {
            return literalValue >= -128 && literalValue <= 127
        }
        if valueType == typeof(short) {
            return literalValue >= -32768 && literalValue <= 32767
        }
        if valueType == typeof(ushort) || valueType == typeof(char) {
            return literalValue >= 0 && literalValue <= 65535
        }
        return false
    }
}
