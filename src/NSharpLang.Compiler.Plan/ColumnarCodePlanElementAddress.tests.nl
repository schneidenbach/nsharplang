namespace NSharpLang.Compiler.Columnar

import System
import System.Globalization
import System.Reflection.Emit

// `ldelema` (#295): the ADDRESS of a value-type array element, which a struct method call takes as
// its `this` so `arr[0].Inc()` mutates the array's own slot instead of a copy.
func ElementAddressPlan(arrayType: Type, elementOperand: Type, consumeWithTicks: bool): ColumnarCodePlan {
    plan := new ColumnarCodePlan()
    plan.PrepareV3()
    root := plan.BeginFragment(-1, 1295, 0)
    arrayIndex := plan.AddType(arrayType)
    argument := plan.AddArgument(0, arrayIndex)
    plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), argument)
    plan.AppendInt32Instruction(ColumnarCodePlanContract.LdcI4(), plan.AddInt32(1))
    plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldelema(), plan.AddType(elementOperand))
    resultType := typeof(long)
    if consumeWithTicks {
        ticks := typeof(TimeSpan).GetProperty("Ticks")
        if ticks == null {
            throw new InvalidOperationException("TimeSpan.Ticks was not found.")
        }
        getter := ticks.GetGetMethod()
        if getter == null {
            throw new InvalidOperationException("TimeSpan.Ticks has no getter.")
        }
        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(getter))
    } else {
        plan.AppendTypeInstruction(ColumnarCodePlanContract.Ldobj(), plan.AddType(elementOperand))
        resultType = elementOperand
    }
    plan.CompleteFragment(root, resultType)
    plan.CompleteV3(resultType)
    return plan
}

func ElementAddressSetObject(values: object[], index: int, value: object) {
    values[index] = value
}

func ElementAddressRunTicks(plan: ColumnarCodePlan, spans: Array): string {
    constructorTypes := new Type[](3)
    constructorTypes[0] = typeof(string)
    constructorTypes[1] = typeof(Type)
    constructorTypes[2] = typeof(Type[])
    constructorInfo := typeof(DynamicMethod).GetConstructor(constructorTypes)
    if constructorInfo == null {
        throw new InvalidOperationException("Required DynamicMethod constructor was not found.")
    }
    parameterTypes := new Type[](1)
    parameterTypes[0] = typeof(TimeSpan[])
    constructorArguments := new object[](3)
    ElementAddressSetObject(constructorArguments, 0, "NSharpElementAddressPlan")
    ElementAddressSetObject(constructorArguments, 1, typeof(long))
    ElementAddressSetObject(constructorArguments, 2, parameterTypes)
    dynamicMethod := (DynamicMethod)constructorInfo.Invoke(constructorArguments)
    il := dynamicMethod.GetILGenerator()
    ColumnarCodePlanExecutor.Execute(plan, il)
    il.Emit(OpCodes.Ret)

    arguments := new object[](1)
    ElementAddressSetObject(arguments, 0, spans)
    target: object? = null
    result := dynamicMethod.Invoke(target, arguments)
    if result == null {
        throw new InvalidOperationException("Element-address DynamicMethod returned null unexpectedly.")
    }
    return Convert.ToString(result, CultureInfo.InvariantCulture) ?? ""
}

test "schema v3 ldelema pins the CLR opcode and addresses the array's own element" {
    assert ColumnarCodePlanContract.Ldelema() == 143
    assert ColumnarCodePlanContract.Ldelema() == OpCodes.Ldelema.Value
    plan := ElementAddressPlan(typeof(TimeSpan[]), typeof(TimeSpan), true)
    ColumnarCodePlanExecutor.Validate(plan)
    spans := Array.CreateInstance(typeof(TimeSpan), 2)
    spans.SetValue(TimeSpan.FromTicks(1295), 1)
    assert ElementAddressRunTicks(plan, spans) == "1295"
    ColumnarCodePlanExecutor.Validate(ElementAddressPlan(typeof(TimeSpan[]), typeof(TimeSpan), false))
}

test "schema v3 ldelema refuses a reference element and a mismatched element type" {
    // A reference-typed element is already shared: its address is never what a call wants.
    assert throws InvalidOperationException {
        ColumnarCodePlanExecutor.Validate(ElementAddressPlan(typeof(string[]), typeof(string), false))
    }
    // The operand must be the array's exact element type, or the address would be mistyped.
    assert throws InvalidOperationException {
        ColumnarCodePlanExecutor.Validate(ElementAddressPlan(typeof(TimeSpan[]), typeof(DateTime), false))
    }
    // An index must be an Int32: the address of an element of a non-array is not a variable.
    assert throws InvalidOperationException {
        ColumnarCodePlanExecutor.Validate(ElementAddressPlan(typeof(TimeSpan), typeof(TimeSpan), false))
    }
}
