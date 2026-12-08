namespace NSharpLang.LambdaDelegateBinding.Tests

import System
import System.Collections.Generic
import System.Threading
import System.Threading.Tasks

// A delegate creation expression converts its one argument to the delegate being created: a
// lambda takes the delegate's parameter types, and a method group binds the matching overload.
func isNegative(x: int): bool => x < 0

func makeFive(): int => 5

func predicateFromLambda(): Predicate<int> => new Predicate<int>(x => x < 0)

func funcFromLambda(): Func<int, int> => new Func<int, int>(x => x + 1)

func comparisonFromLambda(): Comparison<int> => new Comparison<int>((a, b) => a - b)

func parameterlessFuncFromLambda(): Func<int> => new Func<int>(() => 5)

func predicateFromMethodGroup(): Predicate<int> => new Predicate<int>(isNegative)

func funcFromMethodGroup(): Func<int> => new Func<int>(makeFive)

func actionFromBlockLambda(log: List<int>): Action<int> => new Action<int>(x => {
    log.Add(x)
})

// `Task.Run(Func<Task>)` and `Task.Run<TResult>(Func<TResult>)` both fit a parameterless lambda by
// shape; a block body returning an `int` converts only to the second.
func taskRunBlockLambda(): int {
    t := Task.Run(() => {
        return 7
    })
    return t.Result
}

func taskRunExplicitTypeArgumentBlockLambda(): int {
    t := Task.Run<int>(() => {
        return 8
    })
    return t.Result
}

async func taskRunExplicitTypeArgumentAsync(): int {
    t := Task.Run<int>(() => 11)
    return await t
}

// `Timer` has four 4-argument constructors that differ only in the period types; integer literals
// pick the `int` pair, and the lambda becomes the `TimerCallback`.
func timerCallbackFires(): bool {
    done := new ManualResetEventSlim(false)
    timer := new Timer(_ => done.Set(), null, 10, -1)
    fired := done.Wait(5000)
    timer.Dispose()
    done.Dispose()
    return fired
}

// A lambda handed to a member of a generic library type closed over a SOURCE type: `List<Thing>.Sort`
// declares `Comparison<T>`, and the lambda's parameters are `Thing` even where they are passed on to
// a function that declares a `Thing` parameter.
class Thing {
    Order: int

    constructor(order: int) {
        Order = order
    }
}

class Ranker {
    static func Rank(t: Thing): int => t.Order % 2
}

func rankThing(t: Thing): int => t.Order

func sortByStaticRank(): int {
    things := new List<Thing>()
    things.Add(new Thing(3))
    things.Add(new Thing(2))
    things.Sort((a, b) => Ranker.Rank(a).CompareTo(Ranker.Rank(b)))
    return things[0].Order
}

func sortByFreeFunction(): int {
    things := new List<Thing>()
    things.Add(new Thing(5))
    things.Add(new Thing(1))
    things.Add(new Thing(3))
    things.Sort((a, b) => rankThing(a).CompareTo(rankThing(b)))
    return things[0].Order * 100 + things[1].Order * 10 + things[2].Order
}

func findIndexByStaticRank(): int {
    things := new List<Thing>()
    things.Add(new Thing(4))
    things.Add(new Thing(7))
    return things.FindIndex(t => Ranker.Rank(t) == 1)
}

async func constructAsyncDelegate(): int {
    run := new Func<int, Task<int>>(async value => {
        await Task.Delay(1)
        return value + 1
    })
    return await run(2)
}
