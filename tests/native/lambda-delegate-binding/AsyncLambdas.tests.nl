namespace NSharpLang.LambdaDelegateBinding.Tests

test "Task.Run with an expression-bodied async lambda binds Func<Task<int>> (#404)" {
    assert await runAwaitedExpression() == 1
    assert await runAwaitedLibraryTask() == 2
    assert await runAwaitedOperand() == 2
}

test "Task.Run with a block-bodied async lambda binds Func<Task<int>> (#404, #429)" {
    assert await runAsyncBlock() == 4
    assert await runAsyncBlockLiteral() == 11
}

test "Task.Run with a lambda returning Task<int> unwraps to Task<int> (#429)" {
    assert await runTaskReturningLambda() == 5
}

test "Task.Run with async lambdas in a synchronous body (#404)" {
    assert runAsyncLambdaSynchronously() == 14
}

test "an array literal of awaited elements in an async body (#429)" {
    assert await awaitedArrayLength() == 2
    assert await mixedAwaitedArraySum() == 24
    assert await awaitedStringArray() == "abc"
}

test "a comment before an argument list preserves the selected overload (#321)" {
    assert await taskRunWithComment() == 7
}
