namespace NSharpLang.LambdaDelegateBinding.Tests

import System.Collections.Concurrent
import System.Collections.Generic
import System.Linq
import System.Threading.Tasks

// Bodies that make the lowerings face a lambda passed to an overloaded library API. Each one is a
// shape whose delegate type used to be decided twice — once by the analyzer, once by a lowering —
// and declined or bound differently where the two disagreed. They are async so the call sits in a
// state-machine body, the planner path that used to have the weakest model of a lambda.

// `Task.Run` has `Func<TResult>`, `Func<Task>`, `Func<Task<TResult>>` and `Action` overloads; an
// expression lambda answering an `int` binds `Func<int>` and the task carries the int.
async func taskRunExpression(): int {
    t := Task.Run(() => 11)
    return await t
}

// A member read straight off an awaited value, as a statement argument and as an initializer.
async func awaitedReceiverLength(): int {
    t := Task.FromResult("abc")
    n := (await t).Length
    return n
}

async func awaitedReceiverInExpression(): int {
    t := Task.FromResult("abcd")
    return (await t).Length + 0
}

// `Parallel.For` has `Action<int>` and `Action<long>` overloads; integer bounds pick `Action<int>`.
func parallelForCount(): int {
    q := new ConcurrentQueue<int>()
    Parallel.For(0, 10, i => q.Enqueue(i))
    return q.Count
}

async func parallelForCountAsync(): int {
    await Task.Delay(1)
    q := new ConcurrentQueue<int>()
    Parallel.For(0, 10, i => q.Enqueue(i))
    return q.Count
}

// A WRITTEN PARAMETER TYPE CHOOSES THE OVERLOAD: an explicitly typed lambda converts only to a
// delegate with exactly those parameter types, so `(i: long)` binds `Action<long>` even though the
// `int` bounds alone prefer `Action<int>`.
func parallelForLongSum(): long {
    q := new ConcurrentQueue<long>()
    Parallel.For(0, 4, (i: long) => q.Enqueue(i * 10))
    total: long = 0
    for value in q {
        total += value
    }
    return total
}

async func parallelForLongSumAsync(): long {
    await Task.Delay(1)
    q := new ConcurrentQueue<long>()
    Parallel.For(0, 4, (i: long) => q.Enqueue(i * 10))
    total: long = 0
    for value in q {
        total += value
    }
    return total
}

// `Parallel.Invoke(params Action[])`: lambdas in the params position use the expanded form.
func parallelInvokeCount(): int {
    q := new ConcurrentQueue<int>()
    Parallel.Invoke(() => q.Enqueue(1), () => q.Enqueue(2), () => q.Enqueue(3))
    return q.Count
}

// PLINQ `Select` overloads `Func<T, TResult>` and `Func<T, int, TResult>` on `ParallelQuery<T>`.
func plinqSum(): int {
    return Enumerable.Range(0, 100).AsParallel().Select(x => x * 2).Sum()
}

// `Parallel.ForEachAsync` takes `Func<T, CancellationToken, ValueTask>`; the async lambda binds it.
async func parallelForEachAsyncCount(): int {
    q := new ConcurrentQueue<int>()
    await Parallel.ForEachAsync(Enumerable.Range(0, 10), async (i, ct) => {
        await Task.Delay(1)
        q.Enqueue(i)
    })
    return q.Count
}

async func* numbers(n: int): IAsyncEnumerable<int> {
    for i := 0; i < n; i++ {
        await Task.Delay(1)
        yield i
    }
}

// `ToListAsync` has an optional `CancellationToken`; the omitted default is supplied.
async func asyncWhereToListCount(): int {
    xs := await numbers(5).Where(x => x % 2 == 0).ToListAsync()
    return xs.Count
}

// A lambda-bearing receiver chain in a state-machine body.
async func selectSumAfterAwait(): int {
    await Task.Delay(1)
    return Enumerable.Range(0, 3).Select(v => v + 1).Sum()
}
