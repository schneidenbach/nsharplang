namespace NSharpLang.MatchPatterns.Tests

test "a bare is test narrows the tested name inside the branch" {
    assert Shout("abc") == "ABC"
    assert Shout(1) == "?"
}

test "a narrowed name reads members of the tested type" {
    assert LengthOf("abcd") == 4
    assert LengthOf(3) == -1
    assert PetName(new Dog { Name: "rex" }) == "rex"
    assert PetName(1) == "?"
}

test "a name narrowed to a value type is read unboxed" {
    assert Twice(21) == 42
    assert Twice("x") == 0
}

test "the right operand of && reads what the left proved" {
    assert IsAbc("abc")
    assert !IsAbc("x")
    assert !IsAbc(1)
}

test "a guard clause narrows the flow that survives it" {
    assert ShoutAfterGuard("abc") == "ABC"
    assert ShoutAfterGuard(1) == "?"
    assert ShoutAfterElse("def") == "DEF"
    assert ShoutAfterElse(2) == "?"
}

test "a conditional arm reads what its condition proved" {
    assert LengthOrZero("abc") == 3
    assert LengthOrZero(2) == 0
}

test "type-narrowed values can reach an enclosing static method expecting their declared type" {
    assert NarrowedCall.Join("text") == "!text"
    assert NarrowedCall.Join(5) == "?"
}
