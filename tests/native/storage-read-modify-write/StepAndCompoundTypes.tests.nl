namespace NSharpLang.StorageReadModifyWrite.Tests

test "narrow integer locals step and wrap like their C# counterparts" {
    assert StepNarrowIntegers() == "0 0 4294967295 -128 65535"
}

test "a char and an enum step through their underlying value" {
    assert StepCharAndEnum() == "b Green"
}

test "floating point and decimal targets step by one" {
    assert StepFloatingAndDecimal() == "2.5 -0.75 3.5"
}

test "a nullable target steps when present and stays absent when absent" {
    assert StepNullable(4) == "5"
    assert StepNullable(null) == "null"
}

test "a narrow step inside checked throws on overflow" {
    assert StepOverflowsWhenChecked()
}

test "a compound assignment widens a narrower right-hand side to the target" {
    assert CompoundWidening(7) == "8.5 3 17 8.25 7.5"
}

test "a compound assignment narrows its result back to a byte, short or char target" {
    assert CompoundNarrowTargets() == "4 21 b"
}

test "remainder, bitwise and shift compound assignments combine like their binary operators" {
    assert RemainingCompoundOperators() == "2 8 15 6 48 -8"
}

test "the remaining compound operators over long, ulong, uint and double" {
    assert CompoundOperatorsOnWideAndUnsigned() == "1099511627776 15 15 1.5"
}

test "boolean compound assignments are the logical operators without short-circuit" {
    assert CompoundBooleans(true, false) == "False True True"
    assert CompoundBooleans(true, true) == "True True False"
}

test "the remaining compound operators reach array and list elements" {
    assert CompoundOperatorsOnElements() == "8 15 2 8"
}

test "a flags enum field and an int field combine with |= and ^=" {
    h := new Holder()
    assert h.Grant(Access.Read) == Access.Read
    assert h.Grant(Access.Write) == (Access.Read | Access.Write)
    assert h.Toggle(3) == 6
}

test "delegate += combines and -= removes, on a field and on a local" {
    assert new Handlers().Attach() == "ab"
    assert CombineDelegates() == "12313"
}

test "a string concatenates any value on either side of + and +=" {
    assert ConcatenateValues(2, true, 0.5, null) == "k=2;True0.5c12"
    assert ConcatenateValues(3, false, 1.0, 9) == "k=3;False1c912"
}

test "string addition and compound assignment treat a null literal as empty" {
    value := "abc" + null
    value += null
    assert value == "abc"
    assert null + value == "abc"
}

test "a nullable long's compound shift keeps the count as int" {
    value: long? = 1
    value <<= 3
    assert value == 8L
}
