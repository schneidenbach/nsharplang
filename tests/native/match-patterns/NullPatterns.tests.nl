namespace NSharpLang.MatchPatterns.Tests

test "a null arm matches a null string and not a present one" {
    assert DescribeText(null) == "No value"
    assert DescribeText("x") == "Has value"
}

test "a null arm over object" {
    assert DescribeObject(null) == "No value"
    assert DescribeObject(3) == "Has value"
}

test "a null arm over a nullable value type tests HasValue" {
    assert DescribeNumber(null) == "none"
    assert DescribeNumber(5) == "some"
}

test "a binding after the null arm holds the unwrapped value" {
    assert NextNumber(null) == "none"
    assert NextNumber(41) == "next 42"
}

test "not null is the presence test" {
    assert NotNull("a") == "present"
    assert NotNull(null) == "absent"
}

test "null and literal arms distinguish absent and present nullable values" {
    assert DescribeNullableLiteral(null) == "none"
    assert DescribeNullableLiteral(1) == "one"
    assert DescribeNullableLiteral(2) == "other"
}
