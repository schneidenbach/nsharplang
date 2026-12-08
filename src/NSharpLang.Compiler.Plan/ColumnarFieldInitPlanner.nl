namespace NSharpLang.Compiler.Columnar

import System


// The resolved placement of a reference type's instance field initializers. A class/record field
// initializer (`readonly Pi: double = 3.14159`) is parsed into a synthesized zero-parameter initializer
// constructor whose body is a list of top-level `field = value` assignments, and EVERY one of those
// stores is emitted INLINE, in each base-reaching constructor, ahead of the base constructor call.
// Two CLR rules decide that and neither leaves a choice: an initonly instance field may be stored only
// inside a constructor of its declaring type, and an instance method may not be called on `this` before
// the base constructor has run. So a shared `<InitializeFields>$` helper cannot hold a readonly store
// (ILVerify IL:InitOnly) and cannot be CALLED at the point C# runs the initializers. C#'s own lowering
// is the same one: it repeats the initializers in every constructor that does not chain to `this(...)`.
//
// The emitter consumes the block-child ordinals in source order.
class ColumnarFieldInitPlan {
    InlineOrdinals: int[]

    constructor(inlineOrdinals: int[]) {
        if inlineOrdinals == null {
            throw new InvalidOperationException("A field-initialization plan requires its resolved ordinals.")
        }
        InlineOrdinals = inlineOrdinals
    }
}

class ColumnarFieldInitPlanner {
    static func PlanFieldInitialization(body: ColumnarFunctionInput): ColumnarFieldInitPlan {
        if body == null {
            throw new InvalidOperationException("Field-initialization planning requires the initializer body.")
        }

        nodes := body.BodyNodes
        root := body.BodyRoot
        if root < 0 || nodes.Kind(root) != ColumnarStatementNodeKind.BlockStatement {
            return new ColumnarFieldInitPlan(new int[](0))
        }

        ordinals := new int[](nodes.ChildCount(root))
        ordinal := 0
        while ordinal < ordinals.Length {
            ordinals[ordinal] = ordinal
            ordinal += 1
        }
        return new ColumnarFieldInitPlan(ordinals)
    }
}
