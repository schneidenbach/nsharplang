namespace NSharpLang.MatchPatterns.Tests

test "a value type pattern over object unboxes the matched value" {
    assert DescribeValue(5) == "Integer: 5"
    assert DescribeValue("hi") == "String: hi"
    assert DescribeValue(1.5) == "Double: 1.5"
    assert DescribeValue(true) == "Unknown type"
}

test "a class type pattern over object binds the instance" {
    assert DescribePet(new Dog { Name: "rex" }) == "dog rex"
    assert DescribePet(new Cat { Lives: 9 }) == "cat 9"
    assert DescribePet(3) == "other"
}

test "a guarded type pattern falls through to the next arm when the guard is false" {
    assert SizeOf(5) == "big 5"
    assert SizeOf(2) == "small 2"
    assert SizeOf("x") == "other"
}

test "a bare type name is a type test, not a catch-all binding" {
    assert KindOf(1) == "int"
    assert KindOf("s") == "string"
    assert KindOf(1.5) == "other"
}

test "a bare class name tests an interface-typed value" {
    assert IsSquare(new Square { Side: 2.0 })
    assert !IsSquare(new Circle { R: 1.0 })
}

test "a bare type name composes under not" {
    assert NotText(4) == "not text"
    assert NotText("t") == "text"
}

test "a type pattern does not match null and a null arm does" {
    assert DescribeMaybe(null) == "null"
    assert DescribeMaybe("a") == "s:a"
    assert DescribeMaybe(4) == "other"
}

test "a nullable value tested for its own type matches only when present" {
    assert PresentValue(7) == "present 7"
    assert PresentValue(null) == "absent"
}
