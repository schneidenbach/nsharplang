namespace NSharpLang.IteratorBodyForms.Tests

import System.Collections.Generic
import System.Threading
import System.Threading.Tasks


// FORMS A STATE-MACHINE BODY LOWERS AFTER THE ITERATOR REPAIR ROUND (#405, #406).
//
// Each declined the whole body before (`emit.iterator.unsupported-shape` / `emit.async.*`) while the
// same line compiled in a plain function. The tests beside this file enumerate or await each one.

struct RepairPoint {
    X: int
}

class RepairBox {
    T: int
}

// `x != null` / `x == null` on an `int?` parameter: a `HasValue` test, not a reference compare.
func* NullableIntTests(x: int?): IEnumerable<int> {
    if x != null {
        yield x.Value
    }
    if x == null {
        yield -1
    }
}

async func* NullableIntTestsAsync(x: int?): IAsyncEnumerable<int> {
    await Task.Yield()
    if x != null {
        yield x.Value
    }
    if x == null {
        yield -1
    }
}

// A field of a struct ARRAY ELEMENT is written in place (`ldelema`), not on a copy.
func* WritesStructArrayElements(): IEnumerable<int> {
    cells := new RepairPoint[2]
    cells[0].X = 7
    cells[1].X = cells[0].X + 1
    yield cells[0].X
    yield cells[1].X
}

// A nullable-annotated sequence return is the same iterator.
func* MaybeRepairNumbers(): IEnumerable<int>? {
    yield 1
    yield 2
}

async func RepairValue(v: int): Task<int> {
    await Task.Delay(1)
    return v
}

// `p.X = await ...` and `p.X += await ...` on a struct local and a class local: the receiver is
// evaluated first, the member's current value is kept across the suspension, then the write.
async func AwaitsIntoMembers(): Task<int> {
    p := new RepairPoint { X: 1 }
    p.X = await RepairValue(4)
    p.X += await RepairValue(10)
    b := new RepairBox { T: 2 }
    b.T = await RepairValue(30)
    b.T += await RepairValue(300)
    return p.X * 1000 + b.T
}

async func* AwaitsIntoMembersStream(): IAsyncEnumerable<int> {
    p := new RepairPoint { X: 1 }
    p.X += await RepairValue(2)
    yield p.X
    b := new RepairBox { T: 5 }
    b.T = await RepairValue(6)
    yield b.T
}

// `await foreach` over an N#-declared PATTERN sequence (no interface): `GetAsyncEnumerator()` whose
// enumerator answers `MoveNextAsync()` and `Current`, with and without `DisposeAsync()`.
class RepairPatternEnumerator {
    I: int
    Limit: int
    Current: int => I

    func MoveNextAsync(): ValueTask<bool> {
        I = I + 1
        return new ValueTask<bool>(I <= Limit)
    }
}

class RepairPatternSequence {
    Limit: int

    func GetAsyncEnumerator(): RepairPatternEnumerator {
        return new RepairPatternEnumerator { Limit: Limit }
    }
}

class RepairDisposingEnumerator {
    I: int
    Log: List<string>
    Current: int => I

    func MoveNextAsync(): ValueTask<bool> {
        I = I + 1
        return new ValueTask<bool>(I <= 2)
    }

    func DisposeAsync(): ValueTask {
        Log.Add("disposed")
        return new ValueTask()
    }
}

class RepairDisposingSequence {
    Log: List<string>

    func GetAsyncEnumerator(): RepairDisposingEnumerator {
        return new RepairDisposingEnumerator { Log: Log }
    }
}

// An N#-declared class that implements `IAsyncEnumerable<int>` itself.
class RepairInterfaceEnumerator : IAsyncEnumerator<int> {
    I: int
    Limit: int
    Current: int => I

    func MoveNextAsync(): ValueTask<bool> {
        I = I + 1
        return new ValueTask<bool>(I <= Limit)
    }

    func DisposeAsync(): ValueTask {
        return new ValueTask()
    }
}

class RepairInterfaceSequence : IAsyncEnumerable<int> {
    func GetAsyncEnumerator(token: CancellationToken): IAsyncEnumerator<int> {
        if token.IsCancellationRequested {
            return new RepairInterfaceEnumerator { Limit: 1 }
        }
        return new RepairInterfaceEnumerator { Limit: 3 }
    }
}

async func SumPattern(limit: int): Task<int> {
    total := 0
    sequence := new RepairPatternSequence { Limit: limit }
    await foreach v in sequence {
        total += v
    }
    return total
}

async func JoinDisposing(log: List<string>): Task<int> {
    total := 0
    sequence := new RepairDisposingSequence { Log: log }
    await foreach v in sequence {
        log.Add(v.ToString())
        total += v
    }
    return total
}

async func* RelayInterfaceSequence(): IAsyncEnumerable<int> {
    sequence := new RepairInterfaceSequence()
    await foreach v in sequence {
        yield v * 10
    }
}

async func CountWithCancellation(token: CancellationToken): Task<int> {
    source: IAsyncEnumerable<int> = new RepairInterfaceSequence()
    count := 0
    await foreach value in source.WithCancellation(token).ConfigureAwait(false) {
        count += 1
    }
    return count
}

func* ReturnsEarly(log: List<int>): IEnumerable<int> {
    try {
        yield 1
        if log.Count == 0 {
            return
        }
        yield 2
    } finally {
        log.Add(3)
    }
}

async func* ReturnsEarlyAsync(log: List<int>): IAsyncEnumerable<int> {
    try {
        yield 1
        if await RepairValue(log.Count) == 0 {
            return
        }
        yield 2
    } finally {
        log.Add(await RepairValue(3))
    }
}

func* PrintsInLambda<T>(value: T): IEnumerable<int> {
    choose: Func<int, int> = x => {
        if x < 0 {
            print value
            return 1
        } else {
            print x
        }
        return x * 2
    }
    yield choose(-1)
    yield choose(5)
}

async func* PrintsInLambdaAsync(value: int): IAsyncEnumerable<int> {
    await Task.Yield()
    choose: Func<int, int> = x => {
        if x < 0 {
            print value
            return 2
        } else {
            print x
            return x * 3
        }
    }
    yield choose(-1)
    yield choose(5)
}

async func CountConfigured<T>(source: IAsyncEnumerable<T>): Task<int> {
    count := 0
    await foreach value in source.ConfigureAwait(false) {
        count += 1
    }
    return count
}

async func* RelayConfigured<T>(source: IAsyncEnumerable<T>): IAsyncEnumerable<T> {
    await foreach value in source.ConfigureAwait(false) {
        yield value
    }
}

class GenericPatternSequence<T> {
    Values: List<T>

    func GetAsyncEnumerator(): GenericPatternEnumerator<T> {
        return new GenericPatternEnumerator<T> { Values: Values }
    }
}

class GenericPatternEnumerator<T> {
    Values: List<T>
    Position: int
    Current: T => Values[Position - 1]

    func MoveNextAsync(): ValueTask<bool> {
        Position += 1
        return new ValueTask<bool>(Position <= Values.Count)
    }
}

async func* RelayGenericPattern(sequence: GenericPatternSequence<string>): IAsyncEnumerable<string> {
    await foreach value in sequence {
        yield value + "!"
    }
}
