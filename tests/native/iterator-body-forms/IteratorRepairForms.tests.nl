namespace NSharpLang.IteratorBodyForms.Tests

import System
import System.Collections.Generic
import System.Threading


test "#406 null tests on an int? parameter in a generator are HasValue tests" {
    seen := new List<int>()
    for v in NullableIntTests(4) {
        seen.Add(v)
    }
    for v in NullableIntTests(null) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "4,-1"
}

test "#406 null tests on an int? parameter in an async iterator are HasValue tests" {
    seen := new List<int>()
    await foreach v in NullableIntTestsAsync(9) {
        seen.Add(v)
    }
    await foreach v in NullableIntTestsAsync(null) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "9,-1"
}

test "#406 a struct array element's field is written in place in a generator" {
    seen := new List<int>()
    for v in WritesStructArrayElements() {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "7,8"
}

test "#406 a generator may spell its sequence return as nullable" {
    numbers := MaybeRepairNumbers()
    assert numbers != null
    seen := new List<int>()
    for v in numbers {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "1,2"
}

test "#406 struct and class members assigned and compound-assigned from an await in an async function" {
    assert await AwaitsIntoMembers() == 14330
}

test "#406 struct and class members assigned from an await in an async iterator" {
    seen := new List<int>()
    await foreach v in AwaitsIntoMembersStream() {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "3,6"
}

test "#405 await foreach over an N#-declared pattern sequence without DisposeAsync" {
    assert await SumPattern(3) == 6
    assert await SumPattern(0) == 0
}

test "#405 await foreach over an N#-declared pattern sequence disposes its enumerator" {
    log := new List<string>()
    assert await JoinDisposing(log) == 3
    assert String.Join(",", log) == "1,2,disposed"
}

test "#405 an async iterator relays an N#-declared IAsyncEnumerable<int> class" {
    seen := new List<int>()
    await foreach v in RelayInterfaceSequence() {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "10,20,30"
}

test "#405 the configured wrapper forwards the caller's cancellation token to GetAsyncEnumerator" {
    using source := new CancellationTokenSource()
    assert await CountWithCancellation(source.Token) == 3
    source.Cancel()
    assert await CountWithCancellation(source.Token) == 1
}

test "bare return ends an iterator and runs its finally" {
    log := new List<int>()
    seen := new List<int>()
    for v in ReturnsEarly(log) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "1"
    assert String.Join(",", log) == "3"
}

test "bare return ends an async iterator and awaits its finally" {
    log := new List<int>()
    seen := new List<int>()
    await foreach v in ReturnsEarlyAsync(log) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "1"
    assert String.Join(",", log) == "3"
}

test "#353 a lambda in an iterator prints a captured generic value and can return early" {
    seen := new List<int>()
    for v in PrintsInLambda(7) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "1,10"
}

test "#353 a lambda in an async iterator can print and return in either branch" {
    seen := new List<int>()
    await foreach v in PrintsInLambdaAsync(8) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "2,15"
}

test "#405 generic async methods and iterators preserve the configured stream element type" {
    count := await CountConfigured<int>(RelayInterfaceSequence())
    assert count == 3
    seen := new List<int>()
    await foreach v in RelayConfigured<int>(RelayInterfaceSequence()) {
        seen.Add(v)
    }
    assert String.Join(",", seen) == "10,20,30"
}

test "#405 await foreach binds a source generic sequence and its generic enumerator" {
    values := new List<string>()
    values.Add("one")
    values.Add("two")
    sequence := new GenericPatternSequence<string> { Values: values }
    seen := new List<string>()
    await foreach item in RelayGenericPattern(sequence) {
        seen.Add(item)
    }
    assert String.Join(",", seen) == "one!,two!"
}
