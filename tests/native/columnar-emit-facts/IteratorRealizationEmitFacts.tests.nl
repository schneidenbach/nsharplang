namespace NSharpLang.ColumnarEmitFacts.Tests

import System
import System.Collections.Generic
import System.Threading.Tasks

// The binding controls inspect the VAR/MVAR map. These runtime controls also read both scalar
// and array captures from closed iterator machines after suspension.
func* IteratorRealizationGenericValue<T>(value: T): IEnumerable<T> {
    yield value
}

func* IteratorRealizationGenericArray<T>(value: T, tail: T[]): IEnumerable<T> {
    yield value
    for item in tail {
        yield item
    }
}

// The two async shapes differ only after the shared first awaited yield. The completed twin proves
// the regular completion tail remains admitted; the faulting shape exposes actual prior consumer
// progress before its second await routes the exception to the caller.
async func* IteratorRealizationCompletedAfterAwait(): IAsyncEnumerable<int> {
    await Task.Delay(1)
    yield 7
    await Task.Delay(1)
    yield 8
}

async func* IteratorRealizationFaultAfterAwait(): IAsyncEnumerable<int> {
    await Task.Delay(1)
    yield 7
    await Task.Delay(1)
    throw new InvalidOperationException("Iterator realization fault")
}

class IteratorRealizationProgress {
    Value: int

    constructor() {
        Value = 0
    }
}

async func IteratorRealizationConsumeCompleted(progress: IteratorRealizationProgress): Task<int> {
    await foreach value in IteratorRealizationCompletedAfterAwait() {
        progress.Value = progress.Value * 10 + value
    }

    return progress.Value
}

async func IteratorRealizationConsumeFault(progress: IteratorRealizationProgress): Task<int> {
    await foreach value in IteratorRealizationFaultAfterAwait() {
        progress.Value = progress.Value * 10 + value
    }

    return progress.Value
}

test "a generic iterator realizes scalar and array captures over the machine's type parameter" {
    intSequence := IteratorRealizationGenericValue(1)
    intPattern := 0
    for value in intSequence {
        intPattern = intPattern * 10 + value
    }
    assert intPattern == 1

    stringSequence := IteratorRealizationGenericValue("alpha")
    joined := ""
    for value in stringSequence {
        joined = joined + "|" + value
    }
    assert joined == "|alpha"

    ints := new List<int>(IteratorRealizationGenericArray(1, [2, 3]))
    assert ints.Count == 3
    assert ints[0] == 1
    assert ints[1] == 2
    assert ints[2] == 3

    words := new List<string>(IteratorRealizationGenericArray("alpha", ["beta"]))
    assert words.Count == 2
    assert words[0] == "alpha"
    assert words[1] == "beta"

    arrayPattern := 0
    for number in IteratorRealizationGenericArray(1, [2, 3]) {
        arrayPattern = arrayPattern * 10 + number
    }
    assert arrayPattern == 123

    joinedArray := ""
    for word in IteratorRealizationGenericArray("one", ["two", "three"]) {
        joinedArray = joinedArray + "|" + word
    }
    assert joinedArray == "|one|two|three"
}

test "an async iterator preserves earlier yielded progress before a post-await fault" {
    completed := new IteratorRealizationProgress()
    assert await IteratorRealizationConsumeCompleted(completed) == 78
    assert completed.Value == 78

    faulted := new IteratorRealizationProgress()
    caught := false
    try {
        _ = await IteratorRealizationConsumeFault(faulted)
    } catch error: InvalidOperationException {
        caught = true
        _ = error
    }
    assert caught
    assert faulted.Value == 7
}
