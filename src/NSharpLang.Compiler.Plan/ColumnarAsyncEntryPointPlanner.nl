namespace NSharpLang.Compiler.Columnar

import System
import System.Reflection


// The synthesized `__NSharpEntryPoint` wrapper an ASYNC `main` needs: the CLR entry point cannot be
// `async`, so the emitted program gets a synchronous static shim that calls the async main, blocks on
// its awaiter, and forwards (or discards) the result.
//
// THIS IS THE PLAN-ROW IR's FIRST NON-ITERATOR METHOD BODY, AND THAT IS THE POINT. Every earlier
// schema-v4 body is an iterator or async-iterator state-machine member, where a body local is a
// HOISTED FIELD on the closure class because it must survive a suspend — the specialisation that made
// "locals as IL locals" look like a missing mode. This body has no state machine and nothing to hoist
// onto: its awaiter is an ORDINARY IL LOCAL, declared by the plan through `DeclarePlanLocal` and
// materialised by the executor's `ILGenerator.DeclareLocal`, addressed through `PlanLocalOperand`
// rows. It is also STATIC, so it has no `this` to load: an async `main(args: string[])` gives the
// wrapper the same one parameter, forwarded with a plain argument row.
//
// The shape is total by construction: the wrapper is SYNTHESIZED rather than parsed, so there is no
// user syntax to decline and the planner claims the whole body or nothing. The analyzer admits only
// the CLR's entry-point parameter lists (none, or one `string[]`), so those are all this sees.
class ColumnarAsyncEntryPointPlanner {

    // The wrapper's own return type. An async main whose inner result is an exit CODE forwards it;
    // everything else (including a `Task<string>`) becomes a void entry point and the value is popped.
    // The rule lives here rather than at the DefineMethod call so the signature and the body that has
    // to satisfy it cannot drift apart.
    static func WrapperReturnType(innerReturnType: Type): Type {
        if innerReturnType == typeof(int) || innerReturnType == typeof(uint) {
            return innerReturnType
        }
        return RequiredVoidType()
    }

    // `call main(); [call|callvirt] GetAwaiter(); stloc awaiter; ldloca awaiter; call GetResult();
    // [pop]; ret`.
    //
    // `entryPoint` is a MethodBuilder whose reflection surface cannot be read back, so it enters the
    // method pool through the DECLARED-SIGNATURE overload — the same treatment the member pools give
    // every other builder handle.
    static func BuildWrapperPlan(
        entryPoint: MethodInfo,
        entryPointDeclaringType: Type,
        wrappedReturnType: Type,
        innerReturnType: Type,
        typeResolutionCatalog: ColumnarSemanticTypeResolutionCatalog
    ): ColumnarCodePlan {
        noParameters := new Type[](0)
        return BuildWrapperPlan(entryPoint, entryPointDeclaringType, wrappedReturnType, innerReturnType, typeResolutionCatalog, noParameters)
    }

    // The same body for an entry point that takes parameters: each is loaded in order and handed on.
    static func BuildWrapperPlan(
        entryPoint: MethodInfo,
        entryPointDeclaringType: Type,
        wrappedReturnType: Type,
        innerReturnType: Type,
        typeResolutionCatalog: ColumnarSemanticTypeResolutionCatalog,
        parameterTypes: Type[]
    ): ColumnarCodePlan {
        if entryPoint == null || entryPointDeclaringType == null || wrappedReturnType == null || innerReturnType == null {
            throw new InvalidOperationException("An async entry-point wrapper plan needs its entry point and both return types.")
        }
        getAwaiter := RequiredParameterlessMethod(wrappedReturnType, "GetAwaiter")
        awaiterType := getAwaiter.ReturnType
        getResult := RequiredParameterlessMethod(awaiterType, "GetResult")
        wrapperReturnType := WrapperReturnType(innerReturnType)

        plan := new ColumnarCodePlan()
        plan.PrepareMethodBody()
        entryPointPool := plan.AddMethodWithSignature(entryPoint, entryPointDeclaringType, parameterTypes, wrappedReturnType, true, false)
        table := typeResolutionCatalog.StructuralTypeReferences
        wrappedLocal := -1
        if wrappedReturnType.IsValueType {
            wrappedLocal = plan.DeclarePlanLocal(plan.AddType(table.SelectRuntimeType(wrappedReturnType), table))
        }
        awaiterLocal := plan.DeclarePlanLocal(plan.AddType(table.SelectRuntimeType(awaiterType), table))

        ordinal := 0
        while ordinal < parameterTypes.Length {
            argument := plan.AddArgument(ordinal, plan.AddType(table.SelectRuntimeType(parameterTypes[ordinal]), table))
            plan.AppendArgumentInstruction(ColumnarCodePlanContract.Ldarg(), argument)
            ordinal = ordinal + 1
        }

        plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), entryPointPool)
        if wrappedReturnType.IsValueType {
            // A value-typed task (`ValueTask`, `ValueTask<T>`) must be spilled to a local so
            // `GetAwaiter()` receives a managed pointer (`&ValueTask`), not a bare value on the stack.
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), wrappedLocal)
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), wrappedLocal)
        }
        // A virtual GetAwaiter is dispatched virtually; Task/ValueTask expose it non-virtually and take
        // the direct call. The awaiter is then stored in a local so a value-typed awaiter can pass its
        // managed pointer to GetResult and a reference-typed awaiter can dispatch virtually.
        plan.AppendMethodInstruction(AwaiterCallOpCode(getAwaiter), plan.AddMethod(getAwaiter))
        plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Stloc(), awaiterLocal)
        if awaiterType.IsValueType {
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloca(), awaiterLocal)
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Call(), plan.AddMethod(getResult))
        } else {
            plan.AppendPlanLocalInstruction(ColumnarCodePlanContract.Ldloc(), awaiterLocal)
            plan.AppendMethodInstruction(ColumnarCodePlanContract.Callvirt(), plan.AddMethod(getResult))
        }
        if ColumnarCodePlanExecutor.IsVoidType(wrapperReturnType) && !ColumnarCodePlanExecutor.IsVoidType(innerReturnType) {
            plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Pop())
        }
        plan.AppendInstructionWithoutOperand(ColumnarCodePlanContract.Ret())
        plan.CompleteMethodBody(wrapperReturnType)
        return plan
    }

    static func AwaiterCallOpCode(getAwaiter: MethodInfo): short {
        if getAwaiter.IsVirtual {
            return ColumnarCodePlanContract.Callvirt()
        }
        return ColumnarCodePlanContract.Call()
    }

    static func RequiredParameterlessMethod(owner: Type, name: string): MethodInfo {
        noParameters := new Type[](0)
        method := owner.GetMethod(name, noParameters)
        if method == null {
            throw new InvalidOperationException("The awaited entry-point type '" + owner.FullName + "' exposes no parameterless " + name + "().")
        }
        return method
    }

    // N# has no `typeof(void)`; the void marker is resolved through the runtime type system, the same
    // idiom the iterator and construction planners use.
    static func RequiredVoidType(): Type {
        return RequiredRuntimeTypes.Get("System.Void", "System.Void was not found.")
    }
}
