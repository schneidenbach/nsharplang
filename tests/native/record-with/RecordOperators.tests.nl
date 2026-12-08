namespace NSharpLang.RecordWith.Tests

import System
import System.Collections.Generic

// #299: a record's `==` and `!=` agree with its value `Equals`, and its `ToString` prints its
// members the way C# does (`Point { X = 1, Y = 2 }`).

record OperatorPoint {
    X: int
    Y: int
}

record struct OperatorPixel {
    X: int
}

record OperatorNamed {
    Name: string
    Count: int
}

record OperatorComputed {
    X: int
    Twice: int => X * 2
}

struct OperatorMeasure {
    Value: int

    override func ToString(): string => "m" + Value.ToString()
}

record OperatorWithStruct {
    Measure: OperatorMeasure
}

record OperatorUserText {
    X: int

    override func ToString(): string => "custom"
}

record OperatorBox<T> {
    Value: T
}

record OperatorAnimal {
    Legs: int = 4
}

record OperatorDog : OperatorAnimal {
    Age: int
}

class OperatorOuter {
    record Inner {
        V: int
    }
}

test "reference record equality operators compare values" {
    a := new OperatorPoint { X: 1, Y: 2 }
    b := new OperatorPoint { X: 1, Y: 2 }
    c := a
    d := new OperatorPoint { X: 9, Y: 2 }
    assert a == b
    assert !(a != b)
    assert a == c
    assert !(a == d)
    assert a != d
    assert (a == b) == a.Equals(b)
}

func* CompareRecordsInIterator(left: OperatorPoint, right: OperatorPoint, pixel: OperatorPixel): IEnumerable<bool> {
    yield left == right
    different := left != right
    yield different
    yield pixel == new OperatorPixel { X: 1 }
}

test "iterator yields and locals use record equality operators" {
    left := new OperatorPoint { X: 1, Y: 2 }
    right := new OperatorPoint { X: 1, Y: 2 }
    results := new List<bool>()
    for result in CompareRecordsInIterator(left, right, new OperatorPixel { X: 1 }) {
        results.Add(result)
    }
    assert results.Count == 3
    assert results[0]
    assert !results[1]
    assert results[2]
}

test "reference record equality operators handle null on either side" {
    a := new OperatorPoint { X: 1, Y: 2 }
    n: OperatorPoint? = null
    assert !(n == a)
    assert !(a == n)
    assert n == null
    assert !(a == null)
    assert a != null
}

test "a base and a derived record are never equal under == in either order" {
    animal: OperatorAnimal = new OperatorAnimal { }
    dog: OperatorAnimal = new OperatorDog { Age: 3 }
    assert !(animal == dog)
    assert !(dog == animal)
    assert animal != dog
    assert dog != animal

    sameDog: OperatorAnimal = new OperatorDog { Age: 3 }
    olderDog: OperatorAnimal = new OperatorDog { Age: 4 }
    assert dog == sameDog
    assert !(dog == olderDog)
    assert animal == new OperatorAnimal { }

    concreteDog := new OperatorDog { Age: 3 }
    assert dog == concreteDog
    assert concreteDog == dog
    assert !(dog != concreteDog)
    assert animal != concreteDog
}

test "record struct equality operators compare values" {
    r1 := new OperatorPixel { X: 1 }
    r2 := new OperatorPixel { X: 1 }
    r3 := new OperatorPixel { X: 2 }
    same := r1 == r2
    assert same
    assert r1 != r3
    assert !(r1 == r3)
}

test "nested record equality operators compare values" {
    i1 := new OperatorOuter.Inner { V: 1 }
    i2 := new OperatorOuter.Inner { V: 1 }
    assert i1 == i2
    assert i1.Equals(i2)
}

test "records print their members" {
    a := new OperatorPoint { X: 1, Y: 2 }
    assert a.ToString() == "OperatorPoint { X = 1, Y = 2 }"
    assert $"{a}" == "OperatorPoint { X = 1, Y = 2 }"
    assert new OperatorPixel { X: 1 }.ToString() == "OperatorPixel { X = 1 }"
    assert new OperatorNamed { Name: "n", Count: 2 }.ToString() == "OperatorNamed { Name = n, Count = 2 }"
    assert new OperatorComputed { X: 4 }.ToString() == "OperatorComputed { X = 4, Twice = 8 }"
    assert new OperatorWithStruct { Measure: new OperatorMeasure { Value: 3 } }.ToString() == "OperatorWithStruct { Measure = m3 }"
    assert new OperatorOuter.Inner { V: 5 }.ToString() == "Inner { V = 5 }"
    assert new OperatorBox<int> { Value: 3 }.ToString() == "OperatorBox { Value = 3 }"
    assert new OperatorBox<string> { Value: "s" }.ToString() == "OperatorBox { Value = s }"
}

test "a user ToString is kept" {
    assert new OperatorUserText { X: 1 }.ToString() == "custom"
}

test "records carry public static equality operators" {
    owners: List<Type> = [typeof(OperatorPoint), typeof(OperatorPixel)]
    names: List<string> = ["op_Equality", "op_Inequality"]
    for owner in owners {
        for name in names {
            parameters := new Type[](2)
            parameters[0] = owner
            parameters[1] = owner
            method := owner.GetMethod(name, parameters)
            if method == null {
                throw new InvalidOperationException("Missing record operator '" + name + "' on " + owner.Name + ".")
            }
            assert method.IsStatic
            assert method.IsPublic
            assert method.IsSpecialName
            assert method.ReturnType == typeof(bool)
        }
    }
}

record OperatorGenericBase<T> {
    V: T
}

record OperatorClosedDerived : OperatorGenericBase<int> {
    W: int
}

record OperatorPermutedDerived<U, W> : OperatorGenericBase<W> {
    X: U
}

record OperatorTransitiveDerived : OperatorPermutedDerived<string, int> {
    Y: int
}

test "a record derived from a generic base record prints the base members closed over its arguments" {
    assert new OperatorClosedDerived { W: 2 }.ToString() == "OperatorClosedDerived { V = 0, W = 2 }"
    assert new OperatorPermutedDerived<string, int> { X: "x" }.ToString() == "OperatorPermutedDerived { V = 0, X = x }"
    assert new OperatorPermutedDerived<int, string> { X: 4 }.ToString() == "OperatorPermutedDerived { V = , X = 4 }"
    assert new OperatorTransitiveDerived { Y: 2 }.ToString() == "OperatorTransitiveDerived { V = 0, X = , Y = 2 }"
}

record OperatorTextOverload {
    X: int

    func ToString(_prefix: string): string => _prefix + X.ToString()
}

test "a ToString overload coexists with the generated record override" {
    value := new OperatorTextOverload { X: 2 }
    assert value.ToString() == "OperatorTextOverload { X = 2 }"
    assert $"{value}" == "OperatorTextOverload { X = 2 }"
    assert value.ToString("x=") == "x=2"
}

record OperatorCustomEquals {
    X: int
    Y: int

    func Equals(other: OperatorCustomEquals?): bool => other != null && other.X == X
    override func GetHashCode(): int => X
}

record struct OperatorCustomStructEquals {
    X: int
    Y: int

    func Equals(other: OperatorCustomStructEquals): bool => other.X == X
    override func GetHashCode(): int => X
}

test "== and != on a record with its own typed Equals call that Equals" {
    c1 := new OperatorCustomEquals { X: 1, Y: 1 }
    c2 := new OperatorCustomEquals { X: 1, Y: 2 }
    c3 := new OperatorCustomEquals { X: 2, Y: 1 }
    n: OperatorCustomEquals? = null
    assert c1.Equals(c2)
    assert c1 == c2
    assert !(c1 != c2)
    assert !(c1 == c3)
    assert c1 != c3
    assert !(c1 == n)
    assert !(n == c1)
    assert n == null
}

test "a record with its own typed Equals answers Equals(object) with it" {
    c1 := new OperatorCustomEquals { X: 1, Y: 1 }
    c2 := new OperatorCustomEquals { X: 1, Y: 2 }
    assert Object.Equals(c1, c2)
    items := new List<OperatorCustomEquals>()
    items.Add(c2)
    assert items.Contains(c1)
    assert !Object.Equals(c1, "text")
}

test "== on a record struct with its own typed Equals calls that Equals" {
    s1 := new OperatorCustomStructEquals { X: 1, Y: 1 }
    s2 := new OperatorCustomStructEquals { X: 1, Y: 2 }
    s3 := new OperatorCustomStructEquals { X: 3, Y: 2 }
    assert s1 == s2
    assert s1 != s3
    assert Object.Equals(s1, s2)
}

record struct OperatorGenericPair<T> {
    A: T
    B: T
}

test "generic record struct equality operators compare values" {
    p := new OperatorGenericPair<int> { A: 1, B: 2 }
    q := new OperatorGenericPair<int> { A: 1, B: 2 }
    r := new OperatorGenericPair<int> { A: 1, B: 3 }
    assert p == q
    assert !(p != q)
    assert p != r
}
