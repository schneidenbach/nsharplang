namespace NSharpLang.MatchValueSpace.Tests

import System

test "relational arms that tile an int's range select the right arm at every boundary" {
    assert bracket(Int32.MinValue) == "child"
    assert bracket(12) == "child"
    assert bracket(13) == "teen"
    assert bracket(19) == "teen"
    assert bracket(20) == "adult"
    assert bracket(64) == "adult"
    assert bracket(65) == "senior"
    assert bracket(Int32.MaxValue) == "senior"
}

test "a bool matched by `true` and `false` needs no wildcard" {
    assert flag(true) == 1
    assert flag(false) == 0
}

test "relational and literal arms around zero cover an int, including its extremes" {
    assert sign(Int32.MinValue) == "neg"
    assert sign(-1) == "neg"
    assert sign(0) == "zero"
    assert sign(1) == "pos"
    assert sign(Int32.MaxValue) == "pos"
}

test "`not 0` and `0` cover an int between them" {
    assert zeroOrNot(0) == "z"
    assert zeroOrNot(7) == "nz"
    assert zeroOrNot(-7) == "nz"
}

test "a long and a char are covered by relational arms" {
    assert smallOrLarge(Int64.MinValue) == "small"
    assert smallOrLarge(100L) == "small"
    assert smallOrLarge(101L) == "large"
    assert letterClass('A') == "before"
    assert letterClass('m') == "lower"
    assert letterClass('~') == "after"
}

test "an enum matched member by member needs no wildcard" {
    assert next(Light.Red) == Light.Green
    assert next(Light.Green) == Light.Amber
    assert next(Light.Amber) == Light.Red
}

test "a guarded arm is tried first but never counted; the unguarded arms cover the rest" {
    assert guardedThenTotal(500) == "big"
    assert guardedThenTotal(50) == "nonneg"
    assert guardedThenTotal(-5) == "neg"
}
