namespace NSharpLang.GenericTypeResolution.TupleReturns

import System.Collections.Generic


// #366: A GENERIC FUNCTION OR METHOD MAY RETURN A TUPLE THAT MENTIONS ITS TYPE PARAMETERS.
//
// `func pair<A, B>(a: A, b: B): (A, B)` (the "Multiple Type Parameters" example in functions.md)
// used to decline at its `return` (NL103). Every shape from the issue's Variants table is pinned
// here by the values it produces.

func pair<A, B>(a: A, b: B): (A, B) {
    return (a, b)
}

func pairDocs<T, U>(first: T, second: U): (T, U) {
    return (first, second)
}

func pairExpression<A, B>(a: A, b: B): (A, B) => (a, b)
func named<A, B>(a: A, b: B): (first: A, second: B) => (a, b)
func dup<A>(a: A): (A, A) => (a, a)
func tagged<A>(a: A): (A, int) => (a, 1)

func viaLocal<A, B>(a: A, b: B): (A, B) {
    t := (a, b)
    return t
}

func wrap<A>(a: A): List<(A, int)> {
    l := new List<(A, int)>()
    l.Add((a, 2))
    return l
}

class Box<T> {
    V: T
    func Pair(): (T, int) => (V, 3)
}

test "a generic function returns a tuple of its type parameters (issue #366 repro)" {
    p := pair(1, "x")
    assert p.Item1 == 1
    assert p.Item2 == "x"
}

test "the functions.md example with explicit type arguments" {
    p := pairDocs<string, int>("age", 25)
    assert p.Item1 == "age"
    assert p.Item2 == 25
}

test "expression bodies, named elements, repeated and mixed parameters" {
    assert pairExpression(1, "x").Item2 == "x"
    assert named(4, "y").first == 4
    assert named(4, "y").second == "y"
    assert dup(5).Item2 == 5
    assert tagged("z").Item1 == "z"
    assert tagged("z").Item2 == 1
}

test "a tuple local inside the generic body and destructuring at the call" {
    assert viaLocal(6, 7).Item2 == 7
    x, y := pair(8, "w")
    assert x == 8
    assert y == "w"
}

test "a generic container of tuples and a generic class method" {
    assert wrap("q")[0].Item1 == "q"
    assert wrap("q")[0].Item2 == 2
    b := new Box<string> { V: "bv" }
    assert b.Pair().Item1 == "bv"
    assert b.Pair().Item2 == 3
}
