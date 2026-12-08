namespace NSharpLang.GenericTypeResolution.QualifiedBcl

import System


// A QUALIFIED BCL NAME BESIDE A SOURCE TYPE WITH THE SAME SHORT NAME.
//
// `class List<T>` below hides the BCL `List<T>` for every BARE spelling in this namespace, but
// `System.Collections.Generic.List<T>` still names the BCL type. The canonical resolver used to drop
// the qualification (and, when validating a runtime family, re-spell the type by its bare head), so
// the field below silently became a SOURCE `List<T>` and a read of `.Count` on it declined.
class List<T> {
    items: System.Collections.Generic.List<T> = new System.Collections.Generic.List<T>()

    func Push(x: T) {
        items.Add(x)
    }

    func Map<R>(f: Func<T, R>): List<R> {
        mapped := new List<R>()
        for item in items {
            mapped.Push(f(item))
        }
        return mapped
    }
}

class Holder {
    values: System.Collections.Generic.List<int> = new System.Collections.Generic.List<int>()
}

func Wrap<R>(x: R): List<R> {
    wrapped := new List<R>()
    wrapped.Push(x)
    return wrapped
}
