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
    Registry.Reset()
    Registry.tally.Inc()
    Registry.tally.Add(2)
    assert Registry.tally.count == 3
}

test "a mutating method on a nested field of a static field changes the field" {
    Registry.Reset()
    Registry.pair.left.Inc()
    Registry.holder.tally.Add(6)
    assert Registry.pair.left.count == 1
    assert Registry.holder.tally.count == 6
}

test "bare static names inside the owning type are mutated in place" {
    Registry.Reset()
    Registry.BumpBare()
    assert Registry.tally.count == 1
    assert Registry.pair.left.count == 1
    assert Registry.pair.right.count == 42
    assert Registry.holder.pair.left.count == 1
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
    Registry.frozen.Inc()
    assert Registry.frozen.count == 5
    assert Registry.BumpFrozenInside() == 5
}

test "a copy taken before the call keeps the old value" {
    tallies := [new Tally()]
    before := tallies[0]
    tallies[0].Inc()
    assert before.count == 0
    assert tallies[0].count == 1
}
