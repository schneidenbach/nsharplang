namespace NSharpLang.CensusClosures.Tests

import System.Collections.Generic

test "a struct method called in a lambda changes the captured local" {
    assert TickInLambda() == 3
}

test "a member written in a lambda changes the captured local" {
    assert WriteMemberInLambda() == 50
}

test "a lambda reads the captured struct after the enclosing body changes it" {
    assert ReadAfterOuterChange() == "7,8"
}

test "calls, compound writes and increments through a nested field reach the captured local" {
    assert NestedChainInLambda() == 12
}

test "a ref argument to a captured struct's field writes the captured local" {
    assert RefMemberInLambda() == 100
}

test "a captured struct parameter is shared with the lambda" {
    assert TickCapturedParameter(new Meter { reading: 4 }) == 5
}

test "a struct captured through two lambda levels is one variable" {
    assert TickInNestedLambda() == 2
}

test "a local function's struct call changes the enclosing local" {
    assert TickInLocalFunction() == 2
}

test "a struct declared inside a loop is a fresh variable for each iteration's lambda" {
    assert LoopIterationsKeepTheirOwnVariable() == "1,11,21"
}

test "a lambda reassigning a captured source struct or class changes the local" {
    assert ReassignSourceStructInLambda() == 9
    assert ReassignClassInLambda() == 2
}

test "a BCL struct advanced in a lambda is the captured enumerator" {
    assert AdvanceBclEnumeratorInLambda() == 42
}

test "a generator body shares its captured struct with the lambda" {
    seen := new List<int>()
    for v in TickInGenerator() {
        seen.Add(v)
    }
    assert seen.Count == 2
    assert seen[0] == 1
    assert seen[1] == 2
}

test "an async body shares its captured struct with the lambda" {
    assert TickInAsync().Result == 1
}

test "a capture nothing changes still reads its value" {
    assert ReadOnlyCaptureStillSnapshots() == 3
}

test "a captured generic source struct is shared with the lambda" {
    assert TickGenericInLambda() == 4
    assert TickGenericValueTagInLambda() == 902
}

test "a store into a shared box converts the value the way a local store does" {
    assert ReassignGenericStructInLambda() == 121
    assert ReassignGenericClassAfterCapture() == 5
    assert ReassignNullableStructInLambda() == 3
    assert WidenIntoCapturedLong() == 12L
}
