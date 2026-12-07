namespace NSharpLang.GenericTypeResolution.LambdaTupleNames

import System.Collections.Generic
import System.Linq


// #325: A LAMBDA PARAMETER BOUND TO A NAMED TUPLE READS ITS ELEMENTS BY NAME.
//
// Element names live only in written spellings. `people.Where(t => t.Age > 1)` types `t` from the
// receiver's `List<(Name: string, Age: int)>`, and a selector that BUILDS a named tuple
// (`xs.Select(x => (Name: "n", Age: x))`) names the elements of the sequence it returns, so every
// later hop of the same chain, a `for` over it, and a local bound from it read the same names.
// The analyzer accepted all of these; the emitter used to decline them with NL103.

test "Where over a List of named tuples reads an element by name (issue #325 repro)" {
    people := new List<(Name: string, Age: int)>()
    people.Add(("a", 5))
    people.Add(("b", 0))
    assert people.Where(t => t.Age > 1).Count() == 1
    assert people.Where(t => t.Item2 > 1).Count() == 1
    assert people.Where(t => t.Age > 1).First().Name == "a"
    assert Enumerable.Count(people, p => p.Age == 0) == 1
    assert people.Select(p => p.Name + p.Age.ToString()).First() == "a5"
}

test "an explicitly typed named-tuple lambda parameter" {
    people := new List<(Name: string, Age: int)>()
    people.Add(("a", 5))
    people.Add(("b", 0))
    assert people.Where((t: (Name: string, Age: int)) => t.Age > 1).Count() == 1
}

test "names a selector spelled flow to later hops of the chain" {
    xs := new List<int>()
    xs.Add(1)
    xs.Add(2)
    xs.Add(3)
    assert xs.Select(x => (Name: "n", Age: x)).Where(t => t.Age > 1).Count() == 2
    assert xs.Select(x => (Name: "n", Age: x)).Where(t => t.Item2 > 1).Count() == 2
    assert xs.Select(x => (Name: "n", Age: x)).Select(t => t.Name).Count() == 3
    assert xs.Select(x => (Name: "n" + x.ToString(), Age: x)).OrderBy(t => -t.Age).First().Name == "n3"
    assert xs.Where(x => x > 1).Select(x => (Name: "n", Age: x)).Count() == 2
    assert xs.Select(p => (A: p, B: p * 10)).Select(t => (C: t.B, D: t.A)).Last().C == 30
}

test "a selector that renames and reorders elements" {
    people := new List<(Name: string, Age: int)>()
    people.Add(("a", 5))
    people.Add(("b", 0))
    swapped := people.Select(p => (Years: p.Age, Who: p.Name)).Where(s => s.Years > 1).First()
    assert swapped.Who == "a"
    assert swapped.Years == 5
}

test "for over a selector-named sequence reads the loop variable by name" {
    xs := new List<int>()
    xs.Add(1)
    xs.Add(2)
    total := 0
    names := ""
    for t in xs.Select(x => (Name: "n" + x.ToString(), Age: x)) {
        total = total + t.Age
        names = names + t.Name
    }
    assert total == 3
    assert names == "n1n2"
}

test "a local bound from a selector-named chain keeps the names" {
    xs := new List<int>()
    xs.Add(1)
    xs.Add(2)
    q := xs.Select(x => (Name: "n" + x.ToString(), Age: x))
    assert q.First().Name == "n1"
    assert q.Where(t => t.Age == 2).First().Name == "n2"
    l := q.ToList()
    assert l.First().Name == "n1"
    e := l[1]
    assert e.Age == 2
    assert e.Name == "n2"
}

class Row {
    Code: string = ""
    Line: int = 0
}

test "GroupBy on a lambda-named key reads Key by name" {
    rows := new List<Row>()
    rows.Add(new Row { Code: "a", Line: 1 })
    rows.Add(new Row { Code: "a", Line: 1 })
    rows.Add(new Row { Code: "b", Line: 2 })
    seen := ""
    for g in rows.GroupBy(r => (Code: r.Code, Line: r.Line)) {
        seen = seen + g.Key.Code + g.Count().ToString()
    }
    assert seen == "a2b1"
    groups := rows.GroupBy(r => (Code: r.Code, Line: r.Line))
    lines := 0
    for g2 in groups {
        lines = lines + g2.Key.Line
    }
    assert lines == 3
}

test "an unnamed selector ends the name search at that hop" {
    xs := new List<int>()
    xs.Add(4)
    assert xs.Select(x => (A: x, B: x + 1)).Select(t => (t.B, t.A)).First().Item1 == 5
}
