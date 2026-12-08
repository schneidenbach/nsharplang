namespace NSharpLang.ValueReceiverObjectMembers.Tests

import System

// A VALUE OF A BUILT-IN VALUE TYPE HAS `System.Object`'S MEMBERS TOO.
//
// `GetType` is declared on `System.Object` and nowhere below it, so runtime member resolution asked
// of `int` itself finds nothing and `x.GetType()` declined at emit (`emit.call.instance-member-
// unmodeled`) while the same call on a reference, a source struct or the boxed value built. C#
// boxes the value and calls `object.GetType`; so does N# now. Every assertion reads the value the
// call really produced.

struct Pt {
    X: int
}

enum Shade {
    Light,
    Dark
}

func NameOfParameter(n: int): string {
    return n.GetType().Name
}

func NameOfGeneric<T>(value: T): string {
    return value.GetType().Name
}

test "GetType on a value-type local, literal and parameter boxes and answers the runtime type" {
    x := 5
    assert x.GetType().Name == "Int32"
    assert (5).GetType().Name == "Int32"
    assert NameOfParameter(3) == "Int32"
    d := 2.5
    assert d.GetType() == typeof(double)
    c := 'q'
    assert c.GetType().FullName == "System.Char"
}

test "GetType on a referenced struct value" {
    now := DateTime.UtcNow
    assert now.GetType().Name == "DateTime"
    span := TimeSpan.FromSeconds(1.0)
    assert span.GetType() == typeof(TimeSpan)
}

test "the shapes that already built still answer the same" {
    s := "abc"
    assert s.GetType().Name == "String"
    p := new Pt { X: 1 }
    assert p.GetType().Name == "Pt"
    shade := Shade.Dark
    assert shade.GetType().Name == "Shade"
    boxed: object = 7
    assert boxed.GetType().Name == "Int32"
    assert NameOfGeneric(4L) == "Int64"
}

test "members a value type declares itself still bind to its own declaration" {
    x := 42
    assert x.ToString() == "42"
    assert x.GetHashCode() == 42
    assert x.Equals(42)
    assert !x.Equals(41)
}
