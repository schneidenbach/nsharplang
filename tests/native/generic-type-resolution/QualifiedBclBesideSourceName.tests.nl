namespace NSharpLang.GenericTypeResolution.QualifiedBcl


test "a qualified BCL List field inside a source List<T> stays the BCL type" {
    s := new List<int>()
    s.Push(1)
    s.Push(2)
    assert s.items.Count == 2
    o: object = s.items
    assert o.GetType().Namespace == "System.Collections.Generic"
    own: object = s
    assert own.GetType().Name == "List`1"
    assert own.GetType().Namespace == "NSharpLang.GenericTypeResolution.QualifiedBcl"
}

test "a qualified BCL List field on a non-generic class" {
    h := new Holder()
    h.values.Add(5)
    assert h.values[0] == 5
    assert h.values.Count == 1
}

test "source List<R> over a method type parameter beside the qualified BCL field" {
    s := new List<int>()
    s.Push(1)
    assert s.Map<string>(x => x.ToString()).items[0] == "1"
    assert Wrap("a").items[0] == "a"
}
