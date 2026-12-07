namespace NSharpLang.StorageReadModifyWrite.Tests

import System.Collections.Generic
import System.Threading.Tasks

// THE TARGETS A READ-MODIFY-WRITE REACHES. Every shape here is a storage location a plain `=` can
// write, and each of `++`, `--`, `op=` and `??=` must reach it too — the operator does not get to
// choose a smaller set of targets than assignment has.

class Counter {
    static Calls: int
    static total: int
    static Total: int {
        get { return total }
        set { total = value }
    }
    static label: string?
    static Label: string? {
        get { return label }
        set { label = value }
    }

    hits: int
    Count: int
    Name: string?

    static func BumpFromStaticBody(): int {
        Calls++
        Calls += 2
        return Calls
    }

    func BumpOwnMembers(): string {
        hits++
        hits *= 10
        Count += 3
        Count--
        Name ??= "first"
        Name ??= "second"
        return hits.ToString() + " " + Count.ToString() + " " + (Name ?? "")
    }
}

struct Point {
    X: int
    Y: int
}

class Probe {
    static reads: int
    static box: Counter = new Counter()
    static func Target(): Counter {
        reads++
        return box
    }
    static func Index(): int {
        reads++
        return 1
    }
    static func Key(): string {
        reads++
        return "k"
    }
}

func StepArrayElements(): string {
    values := [1, 2, 3]
    values[1]++
    values[2]--
    values[0] += 10
    return values[0].ToString() + " " + values[1].ToString() + " " + values[2].ToString()
}

func StepListAndDictionaryElements(): string {
    list := new List<int>()
    list.Add(5)
    list[0]++
    list[0] *= 3
    map := new Dictionary<string, int>()
    map["a"] = 1
    map["a"]++
    map["a"] -= 10
    return list[0].ToString() + " " + map["a"].ToString()
}

func StepStaticMembersFromOutside(): string {
    Counter.Calls = 0
    Counter.Calls++
    Counter.Calls += 4
    Counter.Total = 1
    Counter.Total++
    Counter.Total <<= 2
    Counter.Label = null
    Counter.Label ??= "x"
    Counter.Label += "y"
    return Counter.Calls.ToString() + " " + Counter.Total.ToString() + " " + (Counter.Label ?? "")
}

func StepStructStorage(): string {
    p := new Point()
    p.X = 10
    p.X++
    p.Y -= 4
    points := new Point[](2)
    points[1].X += 7
    points[1].X--
    return p.X.ToString() + " " + p.Y.ToString() + " " + points[1].X.ToString()
}

func Bump(ref value: int) {
    value++
    value *= 2
}

func StepThroughReference(start: int): int {
    local := start
    Bump(ref local)
    return local
}

func StepCapturedLocal(): string {
    count := 0
    total: long = 0
    add: System.Action = () => {
        count++
        total += count
    }
    add()
    add()
    add()
    return count.ToString() + " " + total.ToString()
}

// THE RECEIVER AND THE INDEX ARE EVALUATED ONCE: `Target().Count++` calls `Target` one time, and
// `values[Index()] += 1` reads `Index` one time, although each is both read and written.
func ReceiverAndIndexEvaluations(): string {
    Probe.reads = 0
    Probe.Target().Count++
    afterMember := Probe.reads
    values := [0, 0, 0]
    values[Probe.Index()] += 5
    afterArray := Probe.reads
    map := new Dictionary<string, int>()
    map["k"] = 1
    map[Probe.Key()]++
    return afterMember.ToString() + " " + afterArray.ToString() + " " + Probe.reads.ToString() + " " + values[1].ToString() + " " + map["k"].ToString()
}

// AN ASSIGNMENT OR A STEP USED AS A VALUE: postfix is the value before, prefix and `op=` the value
// after, and `??=` whatever the storage ends up holding.
func StepsAsValues(): string {
    x := 5
    sum := (x += 2)
    before := x++
    after := ++x
    values := [1, 2]
    postElement := values[0]++
    preElement := ++values[1]
    return sum.ToString() + " " + before.ToString() + " " + after.ToString() + " " + x.ToString() + " " + postElement.ToString() + " " + preElement.ToString() + " " + values[0].ToString()
}

class IndexedGrid {
    storage: Dictionary<string, int> = new()
    reads: int

    func this[key: string]: int {
        get {
            reads++
            return storage[key]
        }
        set { storage[key] = value }
    }

    func Advance(key: string): int {
        return this[key]++
    }

    func Reads(): int => reads
}

struct IndexedScale {
    func this[index: int]: int { get { return index * 3 } }
}

record IndexedRecord(Factor: int) {
    func this[index: int]: int { get { return index * Factor } }
}

struct IndexedCounter {
    Count: int

    func this[index: int]: int {
        get { return Count + index }
        set { Count = value - index }
    }
}

class IndexedSlot<T> {
    stored: T

    func this[index: int]: T {
        get { return stored }
        set { stored = value }
    }
}

async func StepIndexesAcrossAwait(): Task<string> {
    grid := new IndexedGrid()
    grid["score"] = 42
    items := [8, 9]
    list := new List<int>()
    list.Add(11)
    await Task.Yield()

    oldScore := grid["score"]++
    oldItem := items[1]--
    items[1] += 10
    oldList := list[0]++
    return $"{oldScore} {grid["score"]} {grid.Reads()} {oldItem} {items[1]} {oldList} {list[0]}"
}
