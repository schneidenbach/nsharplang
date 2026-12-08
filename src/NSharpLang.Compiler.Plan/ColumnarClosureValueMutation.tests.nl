namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic

// #296: a captured local that a CALL or MEMBER WRITE changes in place is nominated for a shared box.

// `() => name.Value` then `name.Tick()` (or, with `callInsideLambda`, `(lambdaParameter) => name.Tick()`).
func ClosureValueMutationCallTree(name: string, lambdaParameter: string, callInsideLambda: bool): ColumnarRangePlannerTestTree {
    builder := new ColumnarRangePlannerNodeBuilder()
    readReceiver := builder.AddLeaf(ColumnarExpressionNodeKind.IdentifierExpression, name)
    readMemberStart := builder.AddToken("Value")
    readChildren := new int[](1)
    readChildren[0] = readReceiver
    read := builder.AddNode(ColumnarExpressionNodeKind.MemberAccessExpression, readMemberStart, 5, 0, builder.Source.Length, readChildren)

    callReceiver := builder.AddLeaf(ColumnarExpressionNodeKind.IdentifierExpression, name)
    calleeStart := builder.AddToken("Tick")
    calleeChildren := new int[](1)
    calleeChildren[0] = callReceiver
    callee := builder.AddNode(ColumnarExpressionNodeKind.MemberAccessExpression, calleeStart, 4, 0, builder.Source.Length, calleeChildren)
    callChildren := new int[](1)
    callChildren[0] = callee
    call := builder.AddNode(ColumnarExpressionNodeKind.CallExpression, -1, 0, 0, builder.Source.Length, callChildren)

    lambdaChildren := new List<int>()
    if lambdaParameter.Length > 0 {
        lambdaChildren.Add(builder.AddLeaf(ColumnarExpressionNodeKind.IdentifierExpression, lambdaParameter))
    }
    lambdaChildren.Add(callInsideLambda ? call : read)
    lambda := builder.AddNode(39, -1, 0, 0, builder.Source.Length, lambdaChildren.ToArray())

    rootChildren := new int[](2)
    rootChildren[0] = lambda
    rootChildren[1] = callInsideLambda ? read : call
    root := builder.AddNode(25, -1, 0, 0, builder.Source.Length, rootChildren)
    return builder.Build(root)
}

test "a captured local called on outside or inside the lambda is a value-mutation lift candidate" {
    outside := ClosureValueMutationCallTree("meter", "", false)
    candidates: HashSet<string>? = null
    ColumnarClosureBindingPlanner.ComputeValueMutationLiftCandidates(outside.Nodes, outside.Source, outside.Root, ref candidates)
    assert candidates != null
    assert candidates.Count == 1
    assert candidates.Contains("meter")

    inside := ClosureValueMutationCallTree("meter", "", true)
    insideCandidates: HashSet<string>? = null
    ColumnarClosureBindingPlanner.ComputeValueMutationLiftCandidates(inside.Nodes, inside.Source, inside.Root, ref insideCandidates)
    assert insideCandidates != null
    assert insideCandidates.Contains("meter")

    names := new SortedSet<string>(StringComparer.Ordinal)
    names.Add("meter")
    assert ColumnarClosureBindingPlanner.IsNameCallReceiver(inside.Nodes, inside.Source, inside.Root, names)
    other := new SortedSet<string>(StringComparer.Ordinal)
    other.Add("other")
    assert !ColumnarClosureBindingPlanner.IsNameCallReceiver(inside.Nodes, inside.Source, inside.Root, other)

    // A bare assignment is not a call: the existing lift rule owns it.
    bare := ClosureBindingControlsBareCaptureWriteTree("value")
    bareCandidates: HashSet<string>? = null
    ColumnarClosureBindingPlanner.ComputeValueMutationLiftCandidates(bare.Nodes, bare.Source, bare.Root, ref bareCandidates)
    assert bareCandidates == null
}

test "a lambda parameter shadowing the name is not the captured local's call" {
    // `(meter) => meter.Tick()` calls the PARAMETER; the outer `meter` is only read.
    shadowed := ClosureValueMutationCallTree("meter", "meter", true)
    names := new SortedSet<string>(StringComparer.Ordinal)
    names.Add("meter")
    assert !ColumnarClosureBindingPlanner.IsNameCallReceiver(shadowed.Nodes, shadowed.Source, shadowed.Root, names)
}

test "a member write on a captured local is a value-mutation lift candidate" {
    structural := ClosureBindingControlsStructuralCaptureWriteTree("cell")
    candidates: HashSet<string>? = null
    ColumnarClosureBindingPlanner.ComputeValueMutationLiftCandidates(structural.Nodes, structural.Source, structural.Root, ref candidates)
    assert candidates != null
    assert candidates.Contains("cell")
}

test "a source type builder is a liftable capture type" {
    builder := TypeOfCreateBuilder("ClosureValueMutationSource", "ColumnarClosureValueMutationTests.ClosureValueMutationSource", 0)
    assert ColumnarClosureBindingPlanner.IsLiftableValueType(builder)
}
