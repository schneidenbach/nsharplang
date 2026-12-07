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

class Registry {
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
