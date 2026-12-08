namespace NSharpLang.StorageReadModifyWrite.Tests

// ISSUE #359: `++`/`--` and compound assignment on every assignable target, not only locals.
test "array elements step and combine in place" {
    assert StepArrayElements() == "11 3 2"
}

test "List and Dictionary indexers step and combine through get_Item and set_Item" {
    assert StepListAndDictionaryElements() == "18 -8"
}

test "a static field steps inside a static body of its own type" {
    Counter.Calls = 0
    assert Counter.BumpFromStaticBody() == 3
}

test "static fields and static properties step, combine and coalesce from outside the type" {
    assert StepStaticMembersFromOutside() == "5 8 xy"
}

test "an instance method steps, combines and coalesces its own fields and properties" {
    c := new Counter()
    assert c.BumpOwnMembers() == "10 2 first"
}

test "a struct local's field and a struct array element's field are written in place" {
    assert StepStructStorage() == "11 -4 6"
}

test "a by-reference parameter is stepped through the reference" {
    assert StepThroughReference(4) == 10
}

test "a captured local is stepped through its shared box" {
    assert StepCapturedLocal() == "3 6"
}

test "the receiver and the index of a read-modify-write are evaluated once" {
    assert ReceiverAndIndexEvaluations() == "1 2 3 5 2"
}

test "steps and assignments used as values answer C#'s value" {
    assert StepsAsValues() == "7 7 9 9 1 3 2"
}

test "a declared indexer has readable and writable storage and a single getter per step" {
    grid := new IndexedGrid()
    grid["score"] = 42
    assert grid.Advance("score") == 42
    assert grid["score"] == 43
    assert grid.Reads() == 2
}

test "get-only indexers work on a fieldless struct and a positional record" {
    scale := new IndexedScale()
    row := new IndexedRecord(5)
    assert scale[2] == 6
    assert row[2] == 10
}

test "a value-type indexer setter updates the original receiver" {
    counter := new IndexedCounter()
    counter[2] = 10
    assert counter.Count == 8
    assert counter[2]++ == 10
    assert counter[2] == 11
}

test "a constructed generic indexer substitutes its value type" {
    slot := new IndexedSlot<string>()
    slot[0] = "hello"
    assert slot[0].Length == 5
}

test "indexed postfix steps survive async state-machine lowering" {
    result := await StepIndexesAcrossAwait()
    assert result == "42 43 2 9 18 11 12"
}
