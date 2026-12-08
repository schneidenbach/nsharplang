namespace NSharpLang.GenericTypeResolution.Enumerators

import System.Collections.Generic


// #327: AN EXTERNAL GENERIC STRUCT CLOSED OVER A SOURCE TYPE IS AN ORDINARY EXTERNAL RECEIVER.
//
// `List<Item>.Enumerator` is the BCL's struct closed over a class this compilation writes. Its
// getters are reached through the definition and `TypeBuilder.GetMethod`, exactly as a class
// receiver such as `Lazy<Item>` already was; the value-receiver arm used to refuse it outright, so
// `e.MoveNext()` built and `e.Current` declined (NL103) only when the element was a source type.

class Item {
    Name: string = "x"
}

record Rec {
    V: int
}

struct Pt {
    X: int
}

test "Current on List<SourceClass>.Enumerator reads the element (issue #327 repro)" {
    items := new List<Item>()
    items.Add(new Item { Name: "a" })
    items.Add(new Item { Name: "b" })
    e := items.GetEnumerator()
    names := ""
    while e.MoveNext() {
        c := e.Current
        names = names + c.Name
    }
    assert names == "ab"
}

test "Current into a typed local and read through a member chain" {
    items := new List<Item>()
    items.Add(new Item { Name: "q" })
    e := items.GetEnumerator()
    assert e.MoveNext()
    c: Item = e.Current
    assert c.Name == "q"
    assert e.Current.Name == "q"
    assert !e.MoveNext()
}

test "Current over a source record and a source struct element" {
    recs := new List<Rec>()
    recs.Add(new Rec { V: 5 })
    r := recs.GetEnumerator()
    assert r.MoveNext()
    assert r.Current.V == 5

    pts := new List<Pt>()
    pts.Add(new Pt { X: 9 })
    pts.Add(new Pt { X: 4 })
    p := pts.GetEnumerator()
    total := 0
    while p.MoveNext() {
        total += p.Current.X
    }
    assert total == 13
}

test "Current on Dictionary and HashSet enumerators over a source value" {
    d := new Dictionary<string, Item>()
    d["k"] = new Item { Name: "v" }
    de := d.GetEnumerator()
    assert de.MoveNext()
    assert de.Current.Key == "k"
    assert de.Current.Value.Name == "v"

    hs := new HashSet<Item>()
    hs.Add(new Item { Name: "h" })
    he := hs.GetEnumerator()
    assert he.MoveNext()
    assert he.Current.Name == "h"
}

test "control: the interface enumerator over the same list" {
    items := new List<Item>()
    items.Add(new Item { Name: "i" })
    seq: IEnumerable<Item> = items
    se := seq.GetEnumerator()
    assert se.MoveNext()
    assert se.Current.Name == "i"
}
