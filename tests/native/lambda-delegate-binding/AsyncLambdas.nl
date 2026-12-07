namespace NSharpLang.LambdaDelegateBinding.Tests

import System.Threading.Tasks

// `Task.Run` with an `async` lambda: `Run(Func<Task>)`, `Run<TResult>(Func<TResult>)` and
// `Run<TResult>(Func<Task<TResult>>)` all accept a `Func<Task<int>>` (the first by variance), and C#
// binds the last, so the task carries the body's `int` rather than a nested task or nothing.
async func work(i: int): int {
    await Task.Delay(1)
    return i
}

async func one(): int {
    await Task.Delay(1)
    return 1
}

async func word(w: string): string {
    await Task.Delay(1)
    return w
}

async func runAwaitedExpression(): int {
    return await Task.Run(async () => await work(1))
}

async func runAwaitedLibraryTask(): int {
    return await Task.Run(async () => await Task.FromResult(2))
}

async func runAwaitedOperand(): int {
    return await Task.Run(async () => (await work(1)) + 1)
}

async func runAsyncBlock(): int {
    t := Task.Run(async () => {
        x := await work(4)
        return x
    })
    return await t
}

async func runAsyncBlockLiteral(): int {
    t := Task.Run(async () => {
        return 11
    })
    return await t
}

async func runTaskReturningLambda(): int {
    t := Task.Run(() => Task.FromResult(5))
    return await t
}

func runAsyncLambdaSynchronously(): int {
    t := Task.Run(async () => {
        return 11
    })
    u := Task.Run(async () => await Task.FromResult(3))
    return t.Result + u.Result
}

// An array literal whose elements suspend holds the array across each `await`.
async func awaitedArrayLength(): int {
    xs := [await one(), await one()]
    return xs.Length
}

async func mixedAwaitedArraySum(): int {
    xs := [5, await one(), 7, await one() + 10]
    return xs[0] + xs[1] + xs[2] + xs[3]
}

async func awaitedStringArray(): string {
    ws := [await word("a"), "b", await word("c")]
    return ws[0] + ws[1] + ws[2]
}

// Trivia between the generic argument list and the call is legal and does not change binding.
async func taskRunWithComment(): int {
    t := Task.Run<int> /* (not the argument list) */ (() => { return 7 })
    return await t
}
