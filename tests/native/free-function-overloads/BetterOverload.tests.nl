namespace NSharpLang.FreeFunctionOverloads

import System.Collections.Generic

// #294: a call into a top-level overload group runs the BEST applicable overload, not the first
// declared one, wherever the call is written.

test "an exact match beats an earlier widening overload" {
    assert Widen(1) == "int"
    assert Widen(1L) == "long"
    assert Widen(1.5) == "double"
    b: byte = 3
    assert Widen(b) == "int"
}

test "a derived parameter beats an earlier base parameter" {
    assert Describe(new Square()) == "square"
    assert Describe(new BaseShape()) == "base"
}

test "a non-generic overload beats an earlier generic one, and explicit type arguments pick the generic" {
    assert Pick(1) == "int"
    assert Pick("s") == "generic"
    assert Pick<int>(2) == "generic"
}

test "named and defaulted arguments select the best overload" {
    assert Labelled(1) == "Iint1"
    assert Labelled(value: 1) == "Iint1"
    assert Labelled(prefix: "x", value: 1) == "xint1"
    assert Labelled(1L) == "Llong1"
}

// Source extensions are visible to the file that declares them, so this group lives here.
func Tagged(this _value: long): string => "long-ext"
func Tagged(this _value: int): string => "int-ext"

test "receiver-style calls compare the receiver" {
    one := 1
    two := 2L
    assert one.Tagged() == "int-ext"
    assert two.Tagged() == "long-ext"
}

class TaggedCaller {
    count: int = 1
    wide: long = 2L

    func FromField(): string => count.Tagged()
    func FromLocal(): string {
        local: long = wide
        return local.Tagged()
    }
    static func FromParameter(value: int): string => value.Tagged()
}

test "receiver-style calls into an overload group run the best overload inside class members" {
    caller := new TaggedCaller()
    assert caller.FromField() == "int-ext"
    assert caller.FromLocal() == "long-ext"
    assert TaggedCaller.FromParameter(3) == "int-ext"
}

func Marked<T>(this _value: T): string => "generic-ext"
func Marked(this _value: int): string => "int-ext"

test "a non-generic receiver-style overload beats an earlier generic one" {
    assert 1.Marked() == "int-ext"
    assert "s".Marked() == "generic-ext"
    wide := 2L
    assert wide.Marked() == "generic-ext"
}

test "member, static and iterator bodies select the best overload" {
    assert new WidenCaller().Instance() == "int"
    assert WidenCaller.Static() == "int"
    results := new List<string>()
    for item in WidenSequence() {
        results.Add(item)
    }
    assert results.Count == 2
    assert results[0] == "int"
    assert results[1] == "long"
}

test "local and method-group uses select the best overload" {
    local := Widen(1)
    assert local == "int"
    assert "w=" + Widen(1) == "w=int"
    assert ApplyWiden(Widen) == "int"
}
