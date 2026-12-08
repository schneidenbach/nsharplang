namespace NSharpLang.UserGenericMethods.Tests

import System

// `new T()` UNDER `where T : new()`, the documented "Constructor constraint" example.
//
// The analyzer accepted it and the columnar backend declined it at `emit.return.expression`, in a
// class method, a local initializer and a generic free function alike. It is built the way C#
// builds it, through `Activator.CreateInstance<T>()` closed over the type parameter, so a class
// argument runs its constructor (field initializers included) and a value-type argument is zeroed.

class Factory<T> where T : new() {
    func Create(): T {
        return new T()
    }

    func CreateThroughLocal(): T {
        made := new T()
        return made
    }
}

class ReferenceFactory<T> where T : class, new() {
    func Create(): T {
        return new T()
    }
}

class Widget {
    Id: int = 5
    Label: string = "w"
}

struct Cell {
    V: int
}

func MakeOf<T>(): T where T : new() {
    return new T()
}

func ZeroOf<T>(): T where T : struct {
    return new T()
}

test "new T() in a generic class method runs the argument's constructor" {
    factory := new Factory<Widget>()
    first := factory.Create()
    assert first.Id == 5
    assert first.Label == "w"
    second := factory.CreateThroughLocal()
    assert second.Id == 5
    // Each call constructs a fresh instance.
    assert !Object.ReferenceEquals(first, second)
}

test "new T() under `class, new()` and in a generic free function" {
    assert new ReferenceFactory<Widget>().Create().Id == 5
    assert MakeOf<Widget>().Label == "w"
}

test "new T() over a value-type argument is its zeroed value" {
    assert MakeOf<Cell>().V == 0
    assert MakeOf<int>() == 0
    assert new Factory<Cell>().Create().V == 0
    assert ZeroOf<long>() == 0L
}
