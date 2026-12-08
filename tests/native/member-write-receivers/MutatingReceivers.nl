namespace NSharpLang.MemberWriteReceivers.Tests

// A MUTATING STRUCT METHOD CALLED THROUGH STORAGE (#295). C# passes a struct method's receiver by
// address whenever the receiver is a VARIABLE: a local, a parameter, an array element, a static
// field, or a field of any of those. `arr[0].Inc()`, `Registry.counter.Inc()` and `h.o.c.Inc()` must
// therefore change the element or field itself. A receiver that is a VALUE -- a call result, a
// `List<T>` indexer result, a `readonly` field -- has no storage to write to, and the call runs on a
// copy, exactly as in C#.
struct Tally {
    count: int

    func Inc() {
        count = count + 1
    }

    func Add(n: int) {
        count = count + n
    }
}

struct TallyPair {
    left: Tally
    right: Tally
}

class TallyHolder {
    pair: TallyPair
    tally: Tally
}

class MutatingRegistry {
    static tally: Tally
    static pair: TallyPair
    static holder: TallyHolder = new TallyHolder()
    static readonly frozen: Tally = new Tally { count: 5 }

    static func Reset() {
        tally = new Tally()
        pair = new TallyPair()
        holder = new TallyHolder()
    }

    // Bare names inside the type that owns the statics.
    static func BumpBare() {
        tally.Inc()
        pair.left.Inc()
        pair.right.count = 40
        pair.right.Add(2)
        holder.pair.left.Inc()
    }

    static func BumpFrozenInside(): int {
        frozen.Inc()
        return frozen.count
    }
}

func IncTwice(ref t: Tally) {
    t.Inc()
    t.Inc()
}

func IncEveryElement(tallies: Tally[]) {
    for i := 0; i < tallies.Length; i++ {
        tallies[i].Inc()
    }
}

func IncFirstInLambda(tallies: Tally[]) {
    bump := () => tallies[0].Inc()
    bump()
    bump()
}

// A `readonly` INSTANCE field is not a variable outside its constructor either, wherever its owner
// lives -- a local, an array element, a static field: a mutating call on it runs on C#'s defensive
// copy. The constructor itself may still change it.
class FrozenHolder {
    readonly tally: Tally

    constructor() {
        tally = new Tally { count: 1 }
        tally.Inc()
    }
}

struct FrozenWrapper {
    readonly tally: Tally

    constructor(count: int) {
        tally = new Tally { count: count }
    }
}

class FrozenRegistry {
    static wrapper: FrozenWrapper = new FrozenWrapper(1)
}

// A static of a CONSTRUCTED generic class is storage of that instantiation: `PerType<int>.tally`
// and `PerType<string>.tally` are two slots.
class PerType<T> {
    static tally: Tally
}

interface IBumpable {
    func Bump()
}

struct BumpTally : IBumpable {
    count: int

    func Bump() {
        count = count + 10
    }
}

// An element of a `T[]` is storage too: with `T` a struct, `xs[0].Bump()` bumps the element
// (`readonly. ldelema !!T` then `constrained.`), and with `T` a class it calls the object.
func BumpFirstOf<T>(xs: T[]) where T : IBumpable {
    xs[0].Bump()
}

func BumpAt<T>(xs: T[], i: int) where T : IBumpable {
    xs[i].Bump()
}

class BumpBox : IBumpable {
    count: int

    func Bump() {
        count = count + 1
    }
}

// An element is storage WHATEVER SPELLS ITS ARRAY OR ITS INDEX: a postfix step, a `match`, a
// conditional choosing between arrays. The index is evaluated once, before the call.
class TallyShelf {
    items: Tally[] = [new Tally(), new Tally(), new Tally()]
}

class Clicker {
    clicks: int

    func Click() {
        clicks = clicks + 1
    }
}

func AddAndRead(tallies: Tally[], n: int): int {
    i := 0
    tallies[i++].Add(n)
    return tallies[0].count * 10 + i
}

struct TallyHolderLink {
    holder: TallyHolder
}

class ReadonlyTallyRegistry {
    static readonly holder: TallyHolder = new TallyHolder()
    static readonly link: TallyHolderLink = new TallyHolderLink { holder: new TallyHolder() }
    static readonly pair: TallyPair = new TallyPair()

    static func BumpThroughReferences(): int {
        holder.tally.count = 0
        holder.tally.Inc()
        holder.tally.Inc()
        link.holder.tally.count = 0
        link.holder.tally.Add(5)
        pair.left.Inc()
        return holder.tally.count * 100 + link.holder.tally.count * 10 + pair.left.count
    }
}
