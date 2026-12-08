namespace NSharpLang.GenericTypeResolution.NullableInference


// #338: A PLAIN VALUE PASSED TO A `T?` PARAMETER BINDS `T`.
//
// C# infers `T = int` from `SameOptional(1, absent)` over `SameOptional<T>(a: T?, b: T?)`: a lower
// bound from a non-nullable value type to `V1?` is a bound on `V1`, and the argument converts to
// `int?`. The analyzer accepted the call; the emitter's unification compared `int` with
// `Nullable<T>` structurally and declined (NL103) whenever the plain value came first.

func SameOptional<T>(a: T?, b: T?): bool where T : struct => a == b
func Pick<T>(a: T?, fallback: T): T where T : struct => a ?? fallback
func HasValue<T>(a: T?): bool where T : struct => a.HasValue
func Wrap<T>(a: T?): T? where T : struct => a

class Cmp {
    func Same<T>(a: T?, b: T?): bool where T : struct => a == b
    static func SameS<T>(a: T?, b: T?): bool where T : struct => a == b
}

class Keyed<K> {
    func Has<T>(_key: K, a: T?): bool where T : struct => a.HasValue
}

test "a plain value before an absent optional (issue #338 repro)" {
    absent: int? = null
    assert SameOptional(1, absent) == false
}

test "free generic function over T? in every argument order" {
    absent: int? = null
    present: int? = 1
    assert SameOptional(absent, 1) == false
    assert SameOptional(1, 1)
    assert SameOptional(1, present)
    assert SameOptional(absent, absent)
    assert SameOptional(true, false) == false
    assert SameOptional<long>(1, 1)
    assert HasValue(3)
    assert HasValue(absent) == false
}

test "a T? parameter beside a plain T parameter" {
    absent: int? = null
    present: int? = 1
    assert Pick(absent, 7) == 7
    assert Pick(present, 7) == 1
    assert Pick<int>(absent, 9) == 9
    wrapped := Wrap(2.5) ?? 0.0
    assert wrapped == 2.5
}

test "instance and static generic methods over T?" {
    absent: int? = null
    c := new Cmp()
    assert c.Same(1, absent) == false
    assert c.Same(absent, 1) == false
    assert c.Same(2, 2)
    assert Cmp.SameS(1, absent) == false
    assert Cmp.SameS(absent, 1) == false
    assert Cmp.SameS(5, 5)
    assert Cmp.SameS<int>(1, absent) == false
    k := new Keyed<string>()
    assert k.Has("k", 5)
    assert k.Has("k", absent) == false
}
