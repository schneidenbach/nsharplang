namespace NSharpLang.Compiler.Columnar

import System
import System.Reflection
import System.Reflection.Emit


// A TUPLE LITERAL `(e0, e1, ...)`, AS CODE-PLAN ROWS.
//
// The plan-row twin of `ColumnarIlEmitter`'s kind-17 arm and its `TryEmitTupleLiteralAsType`: each
// element is appended left to right (the constructor's argument order) and the positional
// `ValueTuple` constructor runs. Element NAMES are metadata, so a kind-43 wrapper contributes only its
// value. A state-machine body (`func*`, `async func*`, `async func`) plans every value through the
// construction cascade, so this owner is what makes `yield (1, "a")` and `pairs := [(1, "a")]` mean
// inside those bodies what they mean in a plain function.
//
// Arity 2 through 7 is built; a 1-tuple is not a tuple and a longer one needs the nested `TRest`
// form, both of which decline here exactly as they do in the IL emitter.
class ColumnarTupleLiteralPlanner {

    static func IsTupleLiteral(nodes: ColumnarNodeTable, node: int): bool {
        if nodes == null || node < 0 || node >= nodes.Kinds.Length {
            return false
        }
        return nodes.Kind(node) == ColumnarExpressionNodeKind.TupleExpression
    }

    // The VALUE of a tuple literal's element: the named wrapper's only child, or the element itself.
    static func ElementValueNode(nodes: ColumnarNodeTable, literalNode: int, index: int): int {
        elementNode := nodes.Child(literalNode, index)
        if nodes.Kind(elementNode) == ColumnarExpressionNodeKind.NamedTupleElement && nodes.ChildCount(elementNode) == 1 {
            return nodes.Child(elementNode, 0)
        }
        return elementNode
    }

    // `(e0, e1, ...)` with no type around it: every element plans as itself and the tuple is closed
    // over the element types the cascade reports.
    static func TryAppend(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, fragment: int, depth: int, out resultType: Type): bool {
        resultType = typeof(int)
        if !IsTupleLiteral(nodes, node) {
            return false
        }
        arity := nodes.ChildCount(node)
        openTuple := ColumnarTypeOfPlanner.OpenValueTupleType(arity)
        if arity < 2 || arity > 7 || openTuple == null {
            return false
        }

        elementTypes := new Type[](arity)
        index := 0
        while index < arity {
            elementType := typeof(int)
            if !ColumnarRangeIndexPlanner.TryAppendConstructionValue(nodes, source, ElementValueNode(nodes, node, index), bindings, handles, plan, fragment, depth + 1, out elementType) {
                return false
            }
            if ColumnarCodePlanExecutor.IsVoidType(elementType) || !ColumnarTypeOfPlanner.IsSupportedType(elementType) {
                return false
            }
            elementTypes[index] = elementType
            index += 1
        }

        tupleType := openTuple.MakeGenericType(elementTypes)
        if !AppendConstruction(plan, tupleType, elementTypes) {
            return false
        }
        resultType = tupleType
        return true
    }

    // `(e0, e1, ...)` at a position whose type is a `ValueTuple` of the same arity: each element is
    // appended AS its element type through the one target-typed door, so `null`, `default`, an
    // adopting integer literal and a nested literal all work in an element exactly as in an argument.
    static func TryAppendTargetTyped(nodes: ColumnarNodeTable, source: string, node: int, bindings: ColumnarFragmentBindings, handles: ColumnarRangeIndexHandles, plan: ColumnarCodePlan, fragment: int, depth: int, targetType: Type): bool {
        if !IsTupleLiteral(nodes, node) || targetType == null || !ColumnarTypeOfPlanner.IsSupportedValueTuple(targetType) {
            return false
        }
        elementTypes := targetType.GetGenericArguments()
        if elementTypes.Length != nodes.ChildCount(node) || elementTypes.Length > 7 {
            return false
        }
        index := 0
        while index < elementTypes.Length {
            if !ColumnarConstructionPlanner.TryAppendTargetTypedValue(nodes, source, ElementValueNode(nodes, node, index), bindings, handles, plan, fragment, depth + 1, elementTypes[index]) {
                return false
            }
            index += 1
        }
        return AppendConstruction(plan, targetType, elementTypes)
    }

    static func AppendConstruction(plan: ColumnarCodePlan, tupleType: Type, elementTypes: Type[]): bool {
        constructor: ConstructorInfo? = null
        if !TryResolveConstructor(tupleType, elementTypes, out constructor) || constructor == null {
            return false
        }
        if RuntimeTypeShapeFacts.ContainsBuilderBoundType(tupleType) {
            plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), plan.AddConstructorWithSignature(constructor, tupleType, elementTypes))
        } else {
            plan.AppendConstructorInstruction(ColumnarCodePlanContract.Newobj(), plan.AddConstructor(constructor))
        }
        return true
    }

    // THE POSITIONAL CONSTRUCTOR OF A CLOSED `ValueTuple`, including one closed over a type this
    // compilation is still building. Such a tuple is a `TypeBuilderInstantiation`, whose reflection
    // member queries throw, so its constructor is the OPEN definition's rebound with
    // `TypeBuilder.GetConstructor` — the construction half of the rebinding a tuple FIELD read does.
    static func TryResolveConstructor(tupleType: Type, elementTypes: Type[], out tupleConstructor: ConstructorInfo): bool {
        tupleConstructor = null
        if tupleType == null || elementTypes == null || !ColumnarTypeOfPlanner.IsSupportedValueTuple(tupleType) {
            return false
        }
        if !RuntimeTypeShapeFacts.ContainsBuilderBoundType(tupleType) {
            runtimeConstructor := tupleType.GetConstructor(elementTypes)
            if runtimeConstructor == null {
                return false
            }
            tupleConstructor = runtimeConstructor
            return true
        }
        openDefinition := tupleType.GetGenericTypeDefinition()
        openConstructor := openDefinition.GetConstructor(openDefinition.GetGenericArguments())
        if openConstructor == null {
            return false
        }
        tupleConstructor = TypeBuilder.GetConstructor(tupleType, openConstructor)
        return tupleConstructor != null
    }
}
