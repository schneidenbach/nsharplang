namespace NSharpLang.MemberWriteReceivers.Tests

import System.Collections.Generic

test "a mutating method on a value-typed array element changes the array's slot" {
    tallies := [new Tally(), new Tally()]
    tallies[0].Inc()
    tallies[0].Inc()
    tallies[1].Add(7)
    assert tallies[0].count == 2
    assert tallies[1].count == 7
}

test "a mutating method on an array element with a computed index changes that slot" {
    tallies := [new Tally(), new Tally(), new Tally()]
    i := 1
    tallies[i + 1].Add(3)
    IncEveryElement(tallies)
    assert tallies[0].count == 1
    assert tallies[1].count == 1
    assert tallies[2].count == 4
}

test "a mutating method on an array element inside a lambda changes the array's slot" {
    tallies := [new Tally()]
    IncFirstInLambda(tallies)
    assert tallies[0].count == 2
}

test "a mutating method on a nested field of an array element changes the slot" {
    pairs := [new TallyPair()]
    pairs[0].left.Inc()
    pairs[0].right.Add(4)
    assert pairs[0].left.count == 1
    assert pairs[0].right.count == 4
}

test "a mutating method on a static field changes the field" {
    MutatingRegistry.Reset()
    MutatingRegistry.tally.Inc()
    MutatingRegistry.tally.Add(2)
    assert MutatingRegistry.tally.count == 3
}

test "a mutating method on a nested field of a static field changes the field" {
    MutatingRegistry.Reset()
    MutatingRegistry.pair.left.Inc()
    MutatingRegistry.holder.tally.Add(6)
    assert MutatingRegistry.pair.left.count == 1
    assert MutatingRegistry.holder.tally.count == 6
}

test "bare static names inside the owning type are mutated in place" {
    MutatingRegistry.Reset()
    MutatingRegistry.BumpBare()
    assert MutatingRegistry.tally.count == 1
    assert MutatingRegistry.pair.left.count == 1
    assert MutatingRegistry.pair.right.count == 42
    assert MutatingRegistry.holder.pair.left.count == 1
}

test "a mutating method on a field chain through a class instance changes the field" {
    h := new TallyHolder()
    h.pair.left.Inc()
    h.pair.left.Inc()
    h.tally.Add(9)
    assert h.pair.left.count == 2
    assert h.tally.count == 9
}

test "a ref argument to an array element passes the slot" {
    tallies := [new Tally()]
    IncTwice(ref tallies[0])
    assert tallies[0].count == 2
}

test "a List indexer result is a value, so a mutating call runs on a copy as in C#" {
    tallies := new List<Tally>()
    tallies.Add(new Tally())
    tallies[0].Inc()
    assert tallies[0].count == 0
}

test "a readonly static is not a variable, so a mutating call runs on a copy as in C#" {
    MutatingRegistry.frozen.Inc()
    assert MutatingRegistry.frozen.count == 5
    assert MutatingRegistry.BumpFrozenInside() == 5
}

test "a copy taken before the call keeps the old value" {
    tallies := [new Tally()]
    before := tallies[0]
    tallies[0].Inc()
    assert before.count == 0
    assert tallies[0].count == 1
}

test "a from-end index names the element itself" {
    tallies := [new Tally(), new Tally(), new Tally()]
    tallies[^1].Inc()
    tallies[^1].Inc()
    i := 3
    tallies[^i].Add(5)
    assert tallies[0].count == 5
    assert tallies[1].count == 0
    assert tallies[2].count == 2
}

test "a readonly instance field is a copy through an array element, a static and a local" {
    holders := [new FrozenHolder()]
    assert holders[0].tally.count == 2
    holders[0].tally.Inc()
    assert holders[0].tally.count == 2

    wrappers := [new FrozenWrapper(1)]
    wrappers[0].tally.Inc()
    assert wrappers[0].tally.count == 1

    FrozenRegistry.wrapper.tally.Inc()
    assert FrozenRegistry.wrapper.tally.count == 1

    holder := new FrozenHolder()
    holder.tally.Inc()
    assert holder.tally.count == 2

    wrapper := new FrozenWrapper(3)
    wrapper.tally.Inc()
    assert wrapper.tally.count == 3
}

test "a static of a constructed generic class is that instantiation's storage" {
    PerType<int>.tally.Inc()
    PerType<int>.tally.Inc()
    PerType<string>.tally.Inc()
    assert PerType<int>.tally.count == 2
    assert PerType<string>.tally.count == 1
}

test "a T[] element is called through its own slot" {
    tallies := [new BumpTally(), new BumpTally()]
    BumpFirstOf(tallies)
    BumpAt(tallies, 1)
    BumpAt(tallies, 1)
    assert tallies[0].count == 10
    assert tallies[1].count == 20

    boxes := [new BumpBox()]
    BumpFirstOf(boxes)
    assert boxes[0].count == 1
}

test "a postfix-increment index addresses the element and steps the index once" {
    tallies := [new Tally(), new Tally()]
    i := 0
    tallies[i++].Inc()
    assert tallies[0].count == 1
    assert tallies[1].count == 0
    assert i == 1
    tallies[i++].Add(5)
    assert tallies[1].count == 5
    assert i == 2
}

test "a postfix-decrement index addresses the element it read" {
    tallies := [new Tally(), new Tally(), new Tally()]
    i := 2
    tallies[i--].Inc()
    assert tallies[2].count == 1
    assert tallies[1].count == 0
    assert i == 1
}

test "a postfix index on a class instance's array field addresses the field's element" {
    shelf := new TallyShelf()
    p := 0
    shelf.items[p++].Inc()
    shelf.items[p++].Inc()
    shelf.items[p - 1].Inc()
    assert shelf.items[0].count == 1
    assert shelf.items[1].count == 2
    assert p == 2
}

test "a match index addresses the element it selects" {
    tallies := [new Tally(), new Tally()]
    m := 3
    tallies[match m { 3 => 1, _ => 0 }].Inc()
    assert tallies[0].count == 0
    assert tallies[1].count == 1
}

test "a conditional array addresses the element of the array it chose" {
    a := [new Tally()]
    b := [new Tally()]
    t := true
    (t ? a : b)[0].Inc()
    assert a[0].count == 1
    assert b[0].count == 0
    t = false
    q := 0
    (t ? a : b)[q++].Add(5)
    assert a[0].count == 1
    assert b[0].count == 5
    assert q == 1
}

test "a conditional between lists still calls on the indexer's copy as in C#" {
    la := new List<Tally>()
    la.Add(new Tally())
    lb := new List<Tally>()
    lb.Add(new Tally())
    t := false
    (t ? la : lb)[0].Inc()
    assert la[0].count == 0
    assert lb[0].count == 0
}

test "a conditional between class arrays calls the chosen object" {
    ca := [new Clicker()]
    cb := [new Clicker()]
    t := false
    k := 0
    (t ? ca : cb)[k++].Click()
    assert ca[0].clicks == 0
    assert cb[0].clicks == 1
    assert k == 1
}

test "a call through a postfix index returns the method's value and keeps the write" {
    tallies := [new Tally { count: 2 }]
    assert AddAndRead(tallies, 3) == 51
    assert tallies[0].count == 5
}

test "a postfix index inside a lambda addresses each element in turn" {
    tallies := [new Tally(), new Tally()]
    i := 0
    bump := () => tallies[i++].Inc()
    bump()
    bump()
    assert tallies[0].count == 1
    assert tallies[1].count == 1
    assert i == 2
}

test "a CLR value-type element read through a postfix index is its value" {
    nums := [41, 7]
    z := 0
    assert nums[z++].CompareTo(40) == 1
    assert nums[z++].ToString() == "7"
    assert z == 2
}

test "bare readonly statics still reach a referenced object's storage" {
    assert ReadonlyTallyRegistry.BumpThroughReferences() == 250
}

test "a field in an array element keeps its address through a computed index" {
    a := [new TallyPair(), new TallyPair()]
    b := [new TallyPair(), new TallyPair()]
    i := 0
    a[i++].left.Inc()
    a[match i { 1 => 1, _ => 0 }].left.Add(3)
    (i == 1 ? b : a)[i++].right.Add(5)
    assert a[0].left.count == 1
    assert a[1].left.count == 3
    assert b[1].right.count == 5
    assert i == 2
}
