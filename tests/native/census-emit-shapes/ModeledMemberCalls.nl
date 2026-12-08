namespace NSharpLang.CensusEmitShapes.Tests

import System
import System.Collections.Concurrent
import System.Collections.Generic
import System.Linq
import System.Text
import System.Threading
import System.Threading.Tasks

// A member call the analyzer has bound is emitted as THAT method, wherever it is written. Each
// member below makes the same framework calls (`Parallel.For` and `Parallel.Invoke` with inline
// lambdas, a PLINQ extension chain, inherited members on a value receiver) from a different
// context, because the emitter's own re-resolution used to answer differently depending on what
// surrounded the call.
class ModeledCallHost {
    total: int

    constructor() {
        q := new ConcurrentQueue<int>()
        Parallel.For(0, 4, i => q.Enqueue(i))
        total = q.Count
    }

    Total: int => total

    Accessed: int {
        get {
            q := new ConcurrentQueue<int>()
            Parallel.For(0, 3, i => q.Enqueue(i))
            return q.Count
        }
    }

    static func StaticFor(n: int): int {
        q := new ConcurrentQueue<int>()
        Parallel.For(0, n, i => q.Enqueue(i))
        return q.Count
    }

    func InstanceInvoke(): int {
        q := new ConcurrentQueue<int>()
        Parallel.Invoke(() => q.Enqueue(1), () => q.Enqueue(2), () => q.Enqueue(3))
        return q.Count
    }

    func InsideNestedLambdas(): int {
        q := new ConcurrentQueue<int>()
        outer: Action = () => {
            inner: Action = () => {
                Parallel.For(0, 5, i => q.Enqueue(i))
            }
            inner()
        }
        outer()
        return q.Count
    }

    async func AfterAwait(): Task<int> {
        q := new ConcurrentQueue<int>()
        await Task.Yield()
        Parallel.For(0, 7, i => q.Enqueue(i))
        return q.Count
    }

    static func ParallelSum(): int => Enumerable.Range(0, 100).AsParallel().Select(x => x * 2).Sum()

    static func RoundedMean(sum: double, count: int): int => (int)Math.Round(sum / count)

    static Prelude: string = "var a = 1;"

    static func Prefixed(code: string): string {
        sb := new StringBuilder()
        sb.Append(Prelude)
        return sb.Append(code).ToString()
    }
}

func TopLevelFor(n: int): int {
    q := new ConcurrentQueue<int>()
    Parallel.For(0, n, i => q.Enqueue(i))
    return q.Count
}

// Members a value type inherits from `object`/`ValueType` are called on the value itself.
func InheritedValueMembers(): string {
    x := 5
    d := new DateTime(2020, 1, 2)
    return x.GetType().Name + "|" + d.GetType().Name + "|" + x.GetHashCode().ToString() + "|" + x.Equals(5).ToString()
}

func ParallelSumFromExpression(count: int): int {
    return Enumerable.Range(0, count + 1).AsParallel().Sum()
}

async func AwaitNestedCalls(): Task<int> {
    tasks := new List<Task<int>>()
    tasks.Add(Task.Run(() => 1))
    tasks.Add(Task.Run(() => 2))
    values := await Task.WhenAll(tasks)
    return values.Sum()
}

class SpinWaitStorage {
    static Shared: SpinWait
    counter: SpinWait

    static func AdvanceShared(): int {
        answer := 1
        Shared.SpinOnce(match answer {
            1 => -1,
            _ => 5
        })
        SpinWaitStorage.Shared.SpinOnce(match answer {
            1 => -1,
            _ => 5
        })
        return Shared.Count
    }

    func AdvanceField(): int {
        answer := 1
        counter.SpinOnce(match answer {
            1 => -1,
            _ => 5
        })
        return counter.Count
    }

    static func AdvanceFrom(factory: SpinWaitStorageFactory): int {
        answer := 1
        factory.Get().counter.SpinOnce(match answer {
            1 => -1,
            _ => 5
        })
        return factory.Storage.counter.Count
    }
}

class SpinWaitStorageFactory {
    Reads: int
    Storage: SpinWaitStorage = new SpinWaitStorage()

    func Get(): SpinWaitStorage {
        Reads++
        return Storage
    }
}

func AdvanceSpinWaitLocal(): int {
    counter := new SpinWait()
    answer := 1
    counter.SpinOnce(match answer {
        1 => -1,
        _ => 5
    })
    counter.SpinOnce(match answer {
        1 => -1,
        _ => 5
    })
    return counter.Count
}

func AdvanceBorrowedSpinWait(in counter: SpinWait): int {
    answer := 1
    counter.SpinOnce(match answer {
        1 => -1,
        _ => 5
    })
    return counter.Count
}

func AdvanceReferencedSpinWait(ref counter: SpinWait): int {
    answer := 1
    counter.SpinOnce(match answer {
        1 => -1,
        _ => 5
    })
    return counter.Count
}

func* YieldTaskResults(n: int): IEnumerable<int> {
    task := Task.Run(() => n + 1)
    yield task.Result
    yield Task.Run(() => 42).Result
}
