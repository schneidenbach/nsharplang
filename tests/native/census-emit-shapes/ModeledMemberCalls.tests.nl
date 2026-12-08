namespace NSharpLang.CensusEmitShapes.Tests

import System.Linq

test "a bound framework call with an inline lambda runs from a top-level function" {
    assert TopLevelFor(10) == 10
}

test "a bound framework call with an inline lambda runs from a constructor and an accessor" {
    host := new ModeledCallHost()
    assert host.Total == 4
    assert host.Accessed == 3
}

test "a bound framework call with an inline lambda runs from static and instance methods" {
    assert ModeledCallHost.StaticFor(6) == 6
    assert (new ModeledCallHost()).InstanceInvoke() == 3
}

test "a bound framework call with an inline lambda runs inside nested lambdas" {
    assert (new ModeledCallHost()).InsideNestedLambdas() == 5
}

test "a bound framework call with an inline lambda runs after an await" {
    assert (new ModeledCallHost()).AfterAwait().Result == 7
}

test "a bound extension chain over a lambda emits the method the analyzer chose" {
    assert ModeledCallHost.ParallelSum() == 9900
}

test "a bound static framework call and a bound instance call in a class body" {
    assert ModeledCallHost.RoundedMean(5.5, 2) == 3
    assert ModeledCallHost.Prefixed("a + 2") == "var a = 1;a + 2"
}

test "members a value type inherits are called on the value" {
    assert InheritedValueMembers() == "Int32|DateTime|5|True"
}

test "arithmetic in a receiver chain leaves extension dispatch intact" {
    assert ParallelSumFromExpression(3) == 6
}

test "async call arguments can contain calls taking an inline lambda" {
    assert AwaitNestedCalls().Result == 3
}

test "value receiver calls mutate the local and field they were called on" {
    assert AdvanceSpinWaitLocal() == 2
    storage := new SpinWaitStorage()
    assert storage.AdvanceField() == 1
    assert storage.AdvanceField() == 2
    assert SpinWaitStorage.AdvanceShared() == 2
}

test "a receiver expression is evaluated once and its field is mutated in place" {
    factory := new SpinWaitStorageFactory()
    assert SpinWaitStorage.AdvanceFrom(factory) == 1
    assert factory.Reads == 1
}

test "only a writable by-reference receiver carries a mutation to the caller" {
    counter := new System.Threading.SpinWait()
    assert AdvanceBorrowedSpinWait(in counter) == 0
    assert counter.Count == 0
    assert AdvanceReferencedSpinWait(ref counter) == 1
    assert counter.Count == 1
}

test "a generator infers delegate results for calls with inline lambdas" {
    values := YieldTaskResults(10).ToArray()
    assert values.Length == 2
    assert values[0] == 11
    assert values[1] == 42
}
