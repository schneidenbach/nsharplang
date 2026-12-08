namespace NSharpLang.MatchPatterns.Tests

test "an is binding reads the case payload" {
    assert Radius(new Figure.Round(1)) == 1
    assert Radius(new Figure.Box(4)) == 0
}

test "an is binding payload feeds a local" {
    assert Width(new Figure.Box(4)) == "w=4"
    assert Width(new Figure.Round(2)) == "not a box"
}

test "a generic union case binding reads its closed payload" {
    assert Unwrap(new Maybe.Some<int> { value: 9 }) == 9
    assert Unwrap(new Maybe.Nothing<int>()) == -1
}

test "a bare is test on a case narrows the name to the case" {
    assert NarrowedRadius(new Figure.Round(3)) == 3
    assert NarrowedRadius(new Figure.Box(1)) == 0
}
