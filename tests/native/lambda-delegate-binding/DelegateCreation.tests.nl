namespace NSharpLang.LambdaDelegateBinding.Tests

import System.Collections.Generic

test "new Predicate<int>(lambda) types the lambda from the delegate being created (#320)" {
    negative := predicateFromLambda()
    assert negative(-1)
    assert !negative(1)
}

test "new Func, Comparison and Action over lambdas (#320)" {
    increment := funcFromLambda()
    assert increment(1) == 2

    compare := comparisonFromLambda()
    assert compare(5, 2) == 3

    five := parameterlessFuncFromLambda()
    assert five() == 5

    log := new List<int>()
    appendToLog := actionFromBlockLambda(log)
    appendToLog(3)
    assert log.Count == 1
    assert log[0] == 3
}

test "a method group in a delegate creation expression binds to the delegate (#320)" {
    negative := predicateFromMethodGroup()
    assert negative(-4)
    assert !negative(4)

    five := funcFromMethodGroup()
    assert five() == 5
}

test "Task.Run with a block lambda returning int binds Func<int> (#321)" {
    assert taskRunBlockLambda() == 7
    assert taskRunExplicitTypeArgumentBlockLambda() == 8
}

test "Task.Run<int> with a lambda in a state-machine body (#429)" {
    assert await taskRunExplicitTypeArgumentAsync() == 11
}

test "new Timer binds the lambda to TimerCallback and the int period overload (#410)" {
    assert timerCallbackFires()
}

test "a Comparison lambda over List<SourceType> types its parameters as the element (#275)" {
    assert sortByStaticRank() == 2
    assert sortByFreeFunction() == 135
    assert findIndexByStaticRank() == 1
}

test "delegate creation in an async body targets the lambda (#320)" {
    assert await constructAsyncDelegate() == 3
}
