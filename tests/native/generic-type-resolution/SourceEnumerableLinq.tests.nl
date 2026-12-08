namespace NSharpLang.GenericTypeResolution.SourceEnumerable

import System.Collections
import System.Collections.Generic
import System.Linq


// #326: A LINQ EXTENSION CALLED ON A SOURCE CLASS THAT IMPLEMENTS `IEnumerable<T>`.
//
// The extension's receiver slot is `IEnumerable<TSource>`, and inference reads the receiver's
// interface list to close it. A `TypeBuilder` throws from `GetInterfaces()` until it is baked, so the
// source receiver looked as if it implemented nothing and the call declined (NL103) although the
// analyzer had bound `Enumerable.Count<string>`. The declaration pass records every interface row it
// writes, and that record answers instead.

test "bag.Count() binds Enumerable.Count<string> (issue #326 repro)" {
    assert MakeBag().Count() == 2
}

test "Where, ToList, First, Any and Select over the source receiver" {
    bag := MakeBag()
    assert bag.Where(s => s == "a").Count() == 1
    assert bag.ToList().Count == 2
    assert bag.First() == "a"
    assert bag.Any()
    assert bag.Select(s => s.Length).Sum() == 3
    assert bag.Last() == "bb"
}

test "controls: the static spelling and the interface-typed local" {
    bag := MakeBag()
    assert Enumerable.Count<string>(bag) == 2
    seq: IEnumerable<string> = bag
    assert seq.Count() == 2
    assert (bag as IEnumerable<string>).Count() == 2
    assert new List<string>().Count() == 0
}

test "a class inheriting the interface from its source base reaches LINQ too" {
    sub := new SubBag()
    sub.Add("z")
    sub.Add("y")
    assert sub.Count() == 2
    assert sub.OrderBy(s => s).First() == "y"
}

test "a value-type element closes the slot as well" {
    numbers := new Numbers()
    numbers.Add(4)
    numbers.Add(6)
    assert numbers.Sum() == 10
    assert numbers.Max() == 6
    assert numbers.Where(n => n > 5).Count() == 1
}

test "a constructed generic class fulfills both sequence interfaces with its own element type" {
    bag := new GenericBag<BagItem>()
    bag.Add(new BagItem())
    typed: IEnumerable<BagItem> = bag
    assert typed.First().Value == 7
    untyped: IEnumerable = bag
    e := untyped.GetEnumerator()
    assert e.MoveNext()
    assert ((BagItem)e.Current).Value == 7
}
