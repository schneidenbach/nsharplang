namespace NSharpLang.IteratorBodyForms.Tests

import System.Collections.Generic
import System.Threading.Tasks


// READ-MODIFY-WRITE AND VALUE FORMS A STATE MACHINE NOW LOWERS THROUGH THE SHARED OWNERS.
//
// Each of these declined the whole body before (`emit.iterator.unsupported-shape`) while the same line
// compiled in a plain function. The generators below are enumerated by the tests beside this file.

class StoreFormBox {
    Total: int
    Label: string

    constructor() {
        Total = 1
        Label = "a"
    }
}

struct StoreFormPoint {
    X: int
    Y: int
}

// `+=`, `*=`, `++`, `--` and string `+=` on a class member, a struct local's field, a List indexer and
// an array element; each receiver and index is evaluated once.
func* CompoundStores(box: StoreFormBox, values: List<int>, cells: int[]): IEnumerable<int> {
    box.Total += 4
    yield box.Total
    box.Total *= 3
    box.Total++
    yield box.Total
    box.Label += "bc"
    yield box.Label.Length
    p := new StoreFormPoint { X: 1, Y: 2 }
    p.X += 9
    p.Y--
    yield p.X * 10 + p.Y
    values[0] += 6
    values[0]++
    yield values[0]
    cells[1] *= 5
    cells[1]--
    yield cells[1]
}

async func* CompoundStoresAsync(box: StoreFormBox): IAsyncEnumerable<int> {
    await Task.Delay(1)
    box.Total += 2
    yield box.Total
    p := new StoreFormPoint { X: 5, Y: 0 }
    await Task.Delay(1)
    p.X++
    yield p.X
}

// An interpolated string as a declared local (typed without the async machine's emitter), a
// `checked(...)` call receiver, a member of a parenthesized `??`, a `??` operand of `+`, and a collection
// literal at a `List<T>` local.
func* ValueForms(name: string?): IEnumerable<string> {
    n := 3
    label := $"v{n}"
    yield label
    yield checked(n + 1).ToString()
    yield (name ?? "abc").Length.ToString()
    yield "x" + (name ?? "y")
    numbers: List<int> = [1, 2, 3]
    yield numbers.Count.ToString()
}

// A declaring deconstruction, with a discard, whose names live across a yield.
func* Deconstructs(): IEnumerable<int> {
    (a, b) := (1, 2)
    yield a
    c, _, d := (10, 20, 30)
    yield b + c + d
}

async func* DeconstructsAsync(): IAsyncEnumerable<int> {
    (a, b) := (3, 4)
    await Task.Delay(1)
    yield a * b
}

async func StoreReceiver(box: StoreFormBox, log: List<int>): Task<StoreFormBox> {
    log.Add(1)
    await Task.Yield()
    return box
}

async func StoreValue(log: List<int>): Task<int> {
    log.Add(2)
    await Task.Yield()
    return 4
}

async func StoreWithAwaitingReceiver(box: StoreFormBox, log: List<int>): Task {
    (await StoreReceiver(box, log)).Total += await StoreValue(log)
}
