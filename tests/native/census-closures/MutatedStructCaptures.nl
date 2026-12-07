namespace NSharpLang.CensusClosures.Tests

import System
import System.Collections.Generic
import System.Threading.Tasks

// A CAPTURED STRUCT THAT CHANGES IN PLACE (#296). C# hoists every captured local into shared
// storage, so a lambda and its enclosing body see ONE variable. N# snapshots a capture nothing
// changes, and shares a `StrongBox<T>` for one that is changed -- by a bare assignment, and for a
// struct also by a method called on it (`p.Inc()`) or a member written through it (`p.X = 5`),
// on either side of the lambda.
struct Meter {
    reading: int

    func Tick() {
        reading = reading + 1
    }
}

struct Gauge {
    meter: Meter
}

class Plain {
    value: int
}

func AddHundred(ref n: int) {
    n = n + 100
}

func TickInLambda(): int {
    m := new Meter { reading: 1 }
    tick: Action = () => { m.Tick() }
    tick()
    tick()
    return m.reading
}

func WriteMemberInLambda(): int {
    m := new Meter { reading: 1 }
    set: Action = () => { m.reading = 50 }
    set()
    return m.reading
}

func ReadAfterOuterChange(): string {
    m := new Meter()
    read: Func<int> = () => m.reading
    m.reading = 7
    afterWrite := read()
    m.Tick()
    return afterWrite.ToString() + "," + read().ToString()
}

func NestedChainInLambda(): int {
    g := new Gauge()
    change: Action = () => {
        g.meter.Tick()
        g.meter.reading += 10
        g.meter.reading++
    }
    change()
    return g.meter.reading
}

func RefMemberInLambda(): int {
    m := new Meter()
    add: Action = () => { AddHundred(ref m.reading) }
    add()
    return m.reading
}

func TickCapturedParameter(m: Meter): int {
    tick: Action = () => { m.Tick() }
    tick()
    return m.reading
}

func TickInNestedLambda(): int {
    m := new Meter()
    outer: Action = () => {
        inner: Action = () => { m.Tick() }
        inner()
        inner()
    }
    outer()
    return m.reading
}

func TickInLocalFunction(): int {
    m := new Meter()
    func Step() {
        m.Tick()
    }
    Step()
    Step()
    return m.reading
}

func LoopIterationsKeepTheirOwnVariable(): string {
    readers := new List<Func<int>>()
    for i := 0; i < 3; i++ {
        m := new Meter { reading: i * 10 }
        m.Tick()
        readers.Add(() => m.reading)
    }
    return readers[0]().ToString() + "," + readers[1]().ToString() + "," + readers[2]().ToString()
}

func ReassignSourceStructInLambda(): int {
    m := new Meter { reading: 1 }
    replace: Action = () => { m = new Meter { reading: 9 } }
    replace()
    return m.reading
}

func ReassignClassInLambda(): int {
    p := new Plain { value: 1 }
    replace: Action = () => { p = new Plain { value: 2 } }
    replace()
    return p.value
}

func AdvanceBclEnumeratorInLambda(): int {
    values := new List<int>()
    values.Add(42)
    e := values.GetEnumerator()
    advance: Func<bool> = () => e.MoveNext()
    advance()
    return e.Current
}

func* TickInGenerator(): IEnumerable<int> {
    m := new Meter()
    tick: Action = () => { m.Tick() }
    tick()
    yield m.reading
    tick()
    yield m.reading
}

async func TickInAsync(): Task<int> {
    m := new Meter()
    tick: Action = () => { m.Tick() }
    await Task.Yield()
    tick()
    return m.reading
}

func ReadOnlyCaptureStillSnapshots(): int {
    m := new Meter { reading: 3 }
    read: Func<int> = () => m.reading
    return read()
}

// A GENERIC SOURCE struct is shared the same way: `TaggedMeter<string>` is a closed instantiation
// of a type this compilation is still writing, and its box is `StrongBox<TaggedMeter<string>>`.
struct TaggedMeter<T> {
    reading: int
    tag: T

    func Tick() {
        reading = reading + 1
    }
}

func TickGenericInLambda(): int {
    m := new TaggedMeter<string> { reading: 1, tag: "a" }
    tick: Action = () => { m.Tick() }
    tick()
    m.Tick()
    tick()
    return m.reading
}

func TickGenericValueTagInLambda(): int {
    m := new TaggedMeter<int> { reading: 0, tag: 7 }
    tick: Func<int> = () => {
        m.Tick()
        return m.reading + m.tag
    }
    tick()
    return tick() * 100 + m.reading
}

// A STORE INTO A SHARED BOX takes the same value seam a local's store takes: a closed source
// generic is a fresh instantiation object per mention, a struct converts into its nullable, and an
// `int` widens into a `long` box.
class TaggedBox<T> {
    value: int
    tag: T
}

func ReassignGenericStructInLambda(): int {
    m := new TaggedMeter<string> { reading: 1, tag: "a" }
    bump: Action = () => { m = new TaggedMeter<string> { reading: m.reading + 10, tag: "b" } }
    bump()
    m = new TaggedMeter<string> { reading: m.reading + 100, tag: "c" }
    bump()
    return m.reading
}

func ReassignGenericClassAfterCapture(): int {
    b := new TaggedBox<string> { value: 1, tag: "a" }
    read: Func<int> = () => b.value
    b = new TaggedBox<string> { value: 5, tag: "b" }
    return read()
}

func ReassignNullableStructInLambda(): int {
    m: Meter? = new Meter { reading: 1 }
    bump: Action = () => { m = new Meter { reading: (m ?? new Meter()).reading + 1 } }
    bump()
    bump()
    return (m ?? new Meter()).reading
}

func WidenIntoCapturedLong(): long {
    total: long = 0
    add: Action = () => { total = total + 5 }
    add()
    total = 7
    add()
    return total
}
