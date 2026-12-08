namespace NSharpLang.LambdaDelegateBinding.Tests

import System.Threading.Tasks

// RUNTIME contracts for a lambda passed to an overloaded library API: the analyzer decides which
// overload (and so which delegate type) a lambda binds, and every lowering follows that one
// decision. Each assertion runs the emitted IL and checks the value the chosen overload produced.

test "Task.Run with an expression lambda binds Func<int> and the task carries the int (#429)" {
    assert await taskRunExpression() == 11
}

test "Task.Run with an expression lambda in a test body binds Func<int> (#429)" {
    t := Task.Run(() => 11)
    assert await t == 11
}

test "a member read off a parenthesised await is a receiver like any other (#429)" {
    assert await awaitedReceiverLength() == 3
    assert await awaitedReceiverInExpression() == 4

    t := Task.FromResult("abcde")
    assert (await t).Length == 5
}

test "Parallel.For with an int-bounded lambda binds Action<int> (#410)" {
    assert parallelForCount() == 10
    assert await parallelForCountAsync() == 10
}

test "a written lambda parameter type selects the delegate overload with that type" {
    assert parallelForLongSum() == 60
    assert await parallelForLongSumAsync() == 60
}

test "Parallel.Invoke packs lambdas into its params Action array (#410)" {
    assert parallelInvokeCount() == 3
}

test "PLINQ Select binds the element selector over ParallelQuery (#410)" {
    assert plinqSum() == 9900
}

test "Parallel.ForEachAsync binds an async lambda to its ValueTask-returning body (#410)" {
    assert await parallelForEachAsyncCount() == 10
}

test "an async-stream Where lambda then ToListAsync with its optional token omitted (#410)" {
    assert await asyncWhereToListCount() == 3
}

test "a lambda-bearing receiver chain after an await in a state-machine body" {
    assert await selectSumAfterAwait() == 6
}
