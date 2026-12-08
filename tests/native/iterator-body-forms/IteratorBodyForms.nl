namespace NSharpLang.IteratorBodyForms.Tests

import System
import System.Collections.Generic
import System.Threading.Tasks


// A STATE-MACHINE BODY MEANS WHAT THE SAME STATEMENTS MEAN IN A PLAIN FUNCTION.
//
// `func*` and `async func*` bodies are lowered through the iterator planner rather than the direct
// emitter, so every shape below once had to be taught twice and some were declined inside a state
// machine while a plain `func` accepted them (#353, #405, #406). Each generator is enumerated beside
// this file and its yielded values asserted, so the lowering is observed rather than inspected.

struct BodyFormPoint {
    X: int
    Y: int
}

struct BodyFormSegment {
    Start: BodyFormPoint
    Length: int
}

class BodyFormRow {
    N: int

    constructor(n: int) {
        N = n
    }
}

// #353: `print` is an ordinary statement in a generator, before and inside a region.
func* PrintsWhileYielding(): IEnumerable<int> {
    print "body-forms: start"
    yield 1
    try {
        yield 2
    } finally {
        print "body-forms: cleanup"
    }
}

// #406: a field of a struct LOCAL is written in place, across yields, so the next read sees it.
func* CountsThroughStructField(): IEnumerable<int> {
    p := new BodyFormPoint { X: 0, Y: 100 }
    for i := 0; i < 3; i += 1 {
        p.X = p.X + 1
        yield p.X
    }
    yield p.Y
}

// #406: a field of a struct nested in a struct local, written through the outer variable.
func* WritesNestedStructField(): IEnumerable<int> {
    s := new BodyFormSegment { Start: new BodyFormPoint { X: 1, Y: 2 }, Length: 3 }
    s.Start.X = 40
    s.Length = s.Length + s.Start.X
    yield s.Start.X
    yield s.Length
}

async func* CountsThroughStructFieldAsync(): IAsyncEnumerable<int> {
    p := new BodyFormPoint { X: 0, Y: 0 }
    for i := 0; i < 3; i += 1 {
        await Task.Delay(1)
        p.X = p.X + 1
        yield p.X
    }
}

// #406: `== null` and `!= null` on a nullable reference element, in both machines.
func* LengthsSkippingNulls(items: string?[]): IEnumerable<int> {
    for s in items {
        if s == null {
            continue
        }
        yield s.Length
    }
    for s in items {
        if s != null {
            yield s.Length * 10
        }
    }
}

async func* LengthsSkippingNullsAsync(items: string?[]): IAsyncEnumerable<int> {
    for s in items {
        await Task.Delay(1)
        if s != null {
            yield s.Length
        }
    }
}

// #406: an array literal holding `null` inside an async body (the target-typed null door).
async func* LiteralWithNullAsync(): IAsyncEnumerable<int> {
    await Task.Delay(1)
    local: string?[] = ["ab", null, "xyz"]
    for s in local {
        if s != null {
            yield s.Length
        }
    }
}

// #406: `yield null` into a nullable value element and a nullable reference element.
func* MaybeNumbers(): IEnumerable<int?> {
    yield 1
    yield null
}

func* MaybeNames(): IEnumerable<string?> {
    yield "a"
    yield null
}

async func* MaybeNamesAsync(): IAsyncEnumerable<string?> {
    await Task.Delay(1)
    yield null
    yield "b"
}

// #406: tuple literals as yielded values, as locals and as list elements.
func* Pairs(): IEnumerable<(int, string)> {
    yield (1, "a")
    pair := (2, "b")
    yield pair
    named: (int, string) = (3, "c")
    yield named
}

func* PairsFromList(): IEnumerable<(int, string)> {
    pairs: List<(int, string)> = [(4, "d"), (5, "e")]
    for p in pairs {
        yield p
    }
}

func* MaybePairs(): IEnumerable<(int, string?)> {
    yield (6, null)
    yield (7, "g")
}

async func* PairsAsync(): IAsyncEnumerable<(int, string)> {
    await Task.Delay(1)
    yield (1, "a")
    yield (2, "b")
}

// #406: a typed lambda capturing a parameter.
func* AddsThroughLambda(n: int): IEnumerable<int> {
    f: Func<int, int> = x => x + n
    yield f(1)
    yield f(2)
}

// #405: an async iterator consumed through the configured and cancelable wrappers.
async func* Numbers(): IAsyncEnumerable<int> {
    await Task.Delay(1)
    yield 1
    yield 2
    yield 3
}

async func* Rows(): IAsyncEnumerable<BodyFormRow> {
    await Task.Delay(1)
    yield new BodyFormRow(4)
    yield new BodyFormRow(5)
}

// #405: an `await foreach` over a configured sequence INSIDE an async iterator, left early by the
// consumer so the inner enumerator's `DisposeAsync` and the `finally` both run.
async func* Relay(log: List<string>): IAsyncEnumerable<int> {
    try {
        await foreach x in Numbers().ConfigureAwait(false) {
            yield x * 100
        }
    } finally {
        log.Add("relay done")
    }
}
