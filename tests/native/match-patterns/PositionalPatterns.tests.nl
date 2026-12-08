namespace NSharpLang.MatchPatterns.Tests

test "a tuple written in the match is tested element by element" {
    assert Status(200, true) == "OK with body"
    assert Status(200, false) == "OK without body"
    assert Status(404, true) == "Not found"
    assert Status(500, false) == "Other"
}

test "element bindings are live in the arm" {
    assert Where((0, 0)) == "origin"
    assert Where((3, 0)) == "on x at 3"
    assert Where((0, 4)) == "on y at 4"
    assert Where((1, 1)) == "elsewhere"
}

test "a tuple local matches string and discard elements" {
    assert Pair(1, "a") == "one-a"
    assert Pair(2, "a") == "some-a"
    assert Pair(1, "b") == "other"
}

test "boolean elements match by value" {
    assert Flags(true, true) == "both"
    assert Flags(true, false) == "first"
    assert Flags(false, true) == "other"
}

test "a guard over element bindings compares the elements" {
    assert Diagonal((2, 2)) == "diag 2"
    assert Diagonal((2, 3)) == "sum 5"
}
