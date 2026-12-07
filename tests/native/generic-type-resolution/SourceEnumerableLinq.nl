namespace NSharpLang.GenericTypeResolution.SourceEnumerable

import System.Collections
import System.Collections.Generic


// THE `Bag` FROM types.md AND language-tour.md: a source class implementing `IEnumerable<string>`,
// with the non-generic slot filled explicitly.
class Bag: IEnumerable<string> {
    items: List<string> = new List<string>()

    func Add(value: string) {
        items.Add(value)
    }

    func GetEnumerator(): IEnumerator<string> {
        generic: IEnumerable<string> = items
        return generic.GetEnumerator()
    }

    func IEnumerable.GetEnumerator(): IEnumerator {
        untyped: IEnumerable = items
        return untyped.GetEnumerator()
    }
}

// A class whose `IEnumerable<string>` is its BASE's.
class SubBag: Bag {
}

class Numbers: IEnumerable<int> {
    items: List<int> = new List<int>()

    func Add(value: int) {
        items.Add(value)
    }

    func GetEnumerator(): IEnumerator<int> {
        generic: IEnumerable<int> = items
        return generic.GetEnumerator()
    }

    func IEnumerable.GetEnumerator(): IEnumerator {
        untyped: IEnumerable = items
        return untyped.GetEnumerator()
    }
}

func MakeBag(): Bag {
    bag := new Bag()
    bag.Add("a")
    bag.Add("bb")
    return bag
}

class GenericBag<T>: IEnumerable<T> {
    items: List<T> = new List<T>()

    func Add(value: T) {
        items.Add(value)
    }

    func GetEnumerator(): IEnumerator<T> {
        generic: IEnumerable<T> = items
        return generic.GetEnumerator()
    }

    func IEnumerable.GetEnumerator(): IEnumerator {
        untyped: IEnumerable = items
        return untyped.GetEnumerator()
    }
}

class BagItem {
    Value: int = 7
}
