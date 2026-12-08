namespace NSharpLang.GenericTypeResolution.SourceNames


// #345: the source generic wins over the imported BCL type of the same name and arity, in every
// position the emitter resolves a type: a generic METHOD's return, a generic FREE FUNCTION's return,
// a `new` over a method type parameter, an array of the construction, and a static generic factory.

test "a generic method returning the source Stack<R> runs (issue #345 repro)" {
    s := new Stack<int>()
    s.Push(1)
    mapped := s.Map<string>(x => x.ToString())
    assert mapped.Count() == 1
    assert mapped.At(0) == "1"
    assert (mapped.GetType().get_Namespace() ?? "") == "NSharpLang.GenericTypeResolution.SourceNames"
}

test "a generic free function returning the source Stack<R> runs" {
    w := Wrap("a")
    assert w.Count() == 1
    assert w.At(0) == "a"
}

test "an array of the source construction over a method type parameter runs" {
    xs := new int[](3)
    xs[0] = 4
    xs[1] = 5
    xs[2] = 6
    all := WrapAll(xs)
    assert all.Length == 3
    assert all[2].At(0) == 6
}

test "SortedSet and HashSet spelled by source generics resolve to the source types" {
    s := new SortedSet<int>()
    s.Add(3)
    s.Add(1)
    assert s.Map<string>(x => "v" + x.ToString()).Count() == 2
    h := HashSet<int>.Of<string>("h")
    assert h.First() == "h"
    assert (h.GetType().get_Namespace() ?? "") == "NSharpLang.GenericTypeResolution.SourceNames"
}

test "a two-parameter source Dictionary closed over method type parameters runs" {
    d := new Dictionary<string, int>()
    swapped := d.Swap<int, string>(7, "seven")
    assert swapped.Size() == 1
    assert swapped.keys[0] == "seven"
    assert swapped.values[0] == 7
}
