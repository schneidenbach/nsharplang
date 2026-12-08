namespace NSharpLang.GenericTypeResolution.SourceNames

import System
import System.Collections.Generic


// SOURCE GENERICS SPELLED LIKE IMPORTED BCL COLLECTIONS.
//
// Each class below shares its name AND arity with a type `import System.Collections.Generic`
// brings in. C# looks a type name up by name and arity, and a type declared in the compilation's
// own namespace hides a using-imported one, so every `Stack<X>` written in this namespace is the
// source `Stack<T>`. The analyzer has always bound it that way; the emitter used to decline every
// such construction over a METHOD type parameter (`Stack<R>`) with NL103 because two allow-lists
// treated a source declaration named List/Dictionary/HashSet/SortedSet/Stack as poison.
class Stack<T> {
    items: List<T> = new List<T>()

    func Push(x: T) {
        items.Add(x)
    }

    func Count(): int => items.Count

    func At(i: int): T => items[i]

    func Map<R>(f: Func<T, R>): Stack<R> {
        s := new Stack<R>()
        for i in items {
            s.Push(f(i))
        }
        return s
    }
}

class SortedSet<T> {
    items: List<T> = new List<T>()

    func Add(x: T) {
        items.Add(x)
    }

    func Count(): int => items.Count

    func Map<R>(f: Func<T, R>): SortedSet<R> {
        s := new SortedSet<R>()
        for i in items {
            s.Add(f(i))
        }
        return s
    }
}

class HashSet<T> {
    items: List<T> = new List<T>()

    func Add(x: T) {
        items.Add(x)
    }

    func First(): T => items[0]

    static func Of<R>(x: R): HashSet<R> {
        s := new HashSet<R>()
        s.Add(x)
        return s
    }
}

class Dictionary<K, V> {
    keys: List<K> = new List<K>()
    values: List<V> = new List<V>()

    func Put(k: K, v: V) {
        keys.Add(k)
        values.Add(v)
    }

    func Size(): int => keys.Count

    func Swap<A, B>(a: A, b: B): Dictionary<B, A> {
        d := new Dictionary<B, A>()
        d.Put(b, a)
        return d
    }
}

func Wrap<R>(x: R): Stack<R> {
    s := new Stack<R>()
    s.Push(x)
    return s
}

func WrapAll<R>(xs: R[]): Stack<R>[] {
    result := new Stack<R>[](xs.Length)
    for i := 0; i < xs.Length; i++ {
        result[i] = Wrap(xs[i])
    }
    return result
}
