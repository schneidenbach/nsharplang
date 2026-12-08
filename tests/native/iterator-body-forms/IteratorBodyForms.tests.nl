namespace NSharpLang.IteratorBodyForms.Tests

import System
import System.Collections.Generic
import System.Threading
import System.Threading.Tasks


// EXECUTED PROOFS THAT A STATE-MACHINE BODY ACCEPTS WHAT A PLAIN BODY ACCEPTS (#353, #405, #406).

func JoinInts(values: List<int>): string {
    return String.Join(",", values)
}

test "#353 a generator that prints yields every value and runs its finally" {
    seen := new List<int>()
    for v in PrintsWhileYielding() {
        seen.Add(v)
    }
    assert JoinInts(seen) == "1,2"
}

test "#406 a struct local's field is written in place across yields" {
    seen := new List<int>()
    for v in CountsThroughStructField() {
        seen.Add(v)
    }
    assert JoinInts(seen) == "1,2,3,100"
}

test "#406 a nested struct field is written through the outer struct local" {
    seen := new List<int>()
    for v in WritesNestedStructField() {
        seen.Add(v)
    }
    assert JoinInts(seen) == "40,43"
}

test "#406 an async iterator writes a struct local's field in place" {
    seen := new List<int>()
    await foreach v in CountsThroughStructFieldAsync() {
        seen.Add(v)
    }
    assert JoinInts(seen) == "1,2,3"
}

test "#406 null comparisons on a nullable reference element in a generator" {
    items: string?[] = ["ab", null, "xyz"]
    seen := new List<int>()
    for v in LengthsSkippingNulls(items) {
        seen.Add(v)
    }
    assert JoinInts(seen) == "2,3,20,30"
}

test "#406 null comparisons on a nullable reference element in an async iterator" {
    items: string?[] = ["ab", null, "xyz"]
    seen := new List<int>()
    await foreach v in LengthsSkippingNullsAsync(items) {
        seen.Add(v)
    }
    assert JoinInts(seen) == "2,3"
}

test "#406 an array literal holding null inside an async iterator" {
    seen := new List<int>()
    await foreach v in LiteralWithNullAsync() {
        seen.Add(v)
    }
    assert JoinInts(seen) == "2,3"
}

test "#406 yield null into a nullable value element" {
    seen := new List<bool>()
    for v in MaybeNumbers() {
        seen.Add(v.HasValue)
    }
    assert seen.Count == 2
    assert seen[0]
    assert !seen[1]
}

test "#406 yield null into a nullable reference element, sync and async" {
    names := ""
    for n in MaybeNames() {
        names = names + (n ?? "<null>") + ";"
    }
    assert names == "a;<null>;"

    asyncNames := ""
    await foreach n in MaybeNamesAsync() {
        asyncNames = asyncNames + (n ?? "<null>") + ";"
    }
    assert asyncNames == "<null>;b;"
}

test "#406 tuple literals yielded, stored in locals and in a list literal" {
    joined := ""
    for p in Pairs() {
        joined = joined + p.Item1.ToString() + p.Item2
    }
    assert joined == "1a2b3c"

    listed := ""
    for p in PairsFromList() {
        listed = listed + p.Item1.ToString() + p.Item2
    }
    assert listed == "4d5e"
}

test "#406 a tuple literal with a null element at a nullable tuple element" {
    joined := ""
    for p in MaybePairs() {
        joined = joined + p.Item1.ToString() + (p.Item2 ?? "<null>")
    }
    assert joined == "6<null>7g"
}

test "#406 tuple literals yielded from an async iterator" {
    joined := ""
    await foreach p in PairsAsync() {
        joined = joined + p.Item1.ToString() + p.Item2
    }
    assert joined == "1a2b"
}

test "#406 a typed lambda capturing a generator parameter" {
    seen := new List<int>()
    for v in AddsThroughLambda(5) {
        seen.Add(v)
    }
    assert JoinInts(seen) == "6,7"
}

test "#405 await foreach over ConfigureAwait(false)" {
    seen := new List<int>()
    await foreach x in Numbers().ConfigureAwait(false) {
        seen.Add(x)
    }
    assert JoinInts(seen) == "1,2,3"
}

test "#405 await foreach over WithCancellation, alone and chained with ConfigureAwait" {
    cts := new CancellationTokenSource()
    seen := new List<int>()
    await foreach x in Numbers().WithCancellation(cts.Token) {
        seen.Add(x)
    }
    await foreach y in Numbers().WithCancellation(cts.Token).ConfigureAwait(false) {
        if y == 3 {
            break
        }
        seen.Add(y * 10)
    }
    assert JoinInts(seen) == "1,2,3,10,20"
}

test "#405 await foreach over a configured sequence of a source class element" {
    seen := new List<int>()
    await foreach r in Rows() {
        seen.Add(r.N)
    }
    await foreach r in Rows().ConfigureAwait(false) {
        seen.Add(r.N + 10)
    }
    assert JoinInts(seen) == "4,5,14,15"
}

test "#405 a configured await foreach inside an async iterator disposes when the consumer leaves" {
    log := new List<string>()
    seen := new List<int>()
    await foreach v in Relay(log) {
        seen.Add(v)
        break
    }
    assert JoinInts(seen) == "100"
    assert log.Count == 1
    assert log[0] == "relay done"
}
