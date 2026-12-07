namespace NSharpLang.CensusEmitShapes.Tests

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
