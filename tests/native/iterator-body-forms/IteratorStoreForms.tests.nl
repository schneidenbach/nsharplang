namespace NSharpLang.IteratorBodyForms.Tests

import System
import System.Collections.Generic


test "compound stores and steps on members, struct fields, indexers and array elements in a generator" {
    box := new StoreFormBox()
    values := new List<int>()
    values.Add(1)
    cells: int[] = [0, 2, 0]
    seen := new List<int>()
    for v in CompoundStores(box, values, cells) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "5,16,3,101,8,9"
    assert box.Total == 16
    assert box.Label == "abc"
    assert values[0] == 8
    assert cells[1] == 9
}

test "compound stores and steps on a member and a struct field in an async iterator" {
    box := new StoreFormBox()
    seen := new List<int>()
    await foreach v in CompoundStoresAsync(box) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "3,6"
    assert box.Total == 3
}

test "interpolation, checked, coalescing operands and a List literal in a generator" {
    seen := new List<string>()
    for v in ValueForms(null) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "v3,4,3,xy,3"

    named := new List<string>()
    for v in ValueForms("hello") {
        named.Add(v)
    }
    assert named[2] == "5"
    assert named[3] == "xhello"
}

test "a declaring deconstruction in a generator and an async iterator" {
    seen := new List<int>()
    for v in Deconstructs() {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "1,42"

    product := 0
    await foreach v in DeconstructsAsync() {
        product = v
    }
    assert product == 12
}

test "an awaiting compound member store evaluates the awaiting receiver once before its value" {
    box := new StoreFormBox()
    log := new List<int>()
    await StoreWithAwaitingReceiver(box, log)
    assert box.Total == 5
    assert String.Join(",", log) == "1,2"
}
