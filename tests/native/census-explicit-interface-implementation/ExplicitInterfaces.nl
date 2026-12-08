namespace NSharpLang.CensusExplicitInterfaceImplementation.Tests

import System
import System.Collections
import System.Collections.Generic


// THE TYPES THE ROWS BESIDE THIS FILE EXERCISE.
//
// `Bag` IS THE ACCEPTANCE CASE and it is not an invented one: `IEnumerable<T>` inherits the
// non-generic `IEnumerable`, their two `GetEnumerator` slots differ ONLY in return type, and an
// ordinary member can fill exactly one of them. Before explicit implementation existed, no N# type
// could implement `IEnumerable<T>` at all — which is why a collection type written in N# could not be
// used in a `for … in`, could not be passed to LINQ, and could not be consumed by C#.
class Bag: IEnumerable<string> {
    items: List<string> = new List<string>()

    func Add(value: string) {
        items.Add(value)
    }

    // THE IMPLICIT MEMBER. It is a member of `Bag` AND it fills `IEnumerable<string>`'s slot, which is
    // the ordinary way a type implements an interface.
    func GetEnumerator(): IEnumerator<string> {
        generic: IEnumerable<string> = items
        return generic.GetEnumerator()
    }

    // THE EXPLICIT ONE, of the SAME simple name. Its key in every member table is the qualified
    // spelling, so it does not collide with the member above and is not reachable through `Bag`.
    func IEnumerable.GetEnumerator(): IEnumerator {
        untyped: IEnumerable = items
        return untyped.GetEnumerator()
    }
}

// TWO INTERFACES THAT DECLARE THE SAME MEMBER NAME, which is the other shape the feature is for: one
// type, two slots, two bodies, and no way to spell the second without a qualifier.
interface IReader {
    func Read(): string
}

interface IScanner {
    func Read(): string
}

class Duplex: IReader, IScanner {
    func IReader.Read(): string => "reader"

    func IScanner.Read(): string => "scanner"
}

// A VALUE MEMBER takes the same qualifier. Its accessor is named inside the qualification —
// `…ILabeled.get_Label` — which is what a C# compiler emits and what a C# consumer looks for.
interface ILabeled {
    Label: string
}

class Hidden: ILabeled {
    ILabeled.Label: string => "hidden"
}

// A GENERIC SOURCE INTERFACE, written CLOSED exactly as the implements list writes it.
interface IBox<T> {
    Item: T

    func Unwrap(): T
}

class StringBox: IBox<string> {
    IBox<string>.Item: string => "boxed"

    func IBox<string>.Unwrap(): string => "unwrapped"
}

// A TYPE WITH AN EXPLICIT MEMBER AND NOTHING ELSE OF THAT NAME. The interface reaches it; the type
// does not expose it. This is the control for the reachability rule.
interface ICounter {
    func Tick(): int
}

class Silent: ICounter {
    func ICounter.Tick(): int => 7

    func Describe(): string => "silent"
}

// AN INHERITED SOURCE INTERFACE NAMED BY THE QUALIFIER (#341). `Relay` lists only `IRelayDerived`;
// `IRelayBase` and `IRelayMid` are reached through its bases, so their slots are found in their own
// declarations rather than asked of an unbaked builder. `IRelayBase.Ping` also has an ordinary
// `Ping` beside it, which is the type's own member.
interface IRelayBase {
    Tag: string

    func Ping(): int
}

interface IRelayMid: IRelayBase {
    func Mid(): int
}

interface IRelayDerived: IRelayMid {
    func Pong(): int
}

class Relay: IRelayDerived {
    IRelayBase.Tag: string => "base-tag"

    func IRelayBase.Ping(): int => 1

    func IRelayMid.Mid(): int => 10

    func IRelayDerived.Pong(): int => 2

    func Ping(): int => 100
}

// AN EXPLICIT MEMBER BESIDE AN IMPLICIT ONE OF THE SAME SIGNATURE (#341). The interface dispatches to
// the explicit member; the type's own surface keeps the ordinary one. The explicit member is declared
// FIRST in `Shadowed` and LAST in `ShadowedLate`, because declaration order must not decide it.
interface IShadow {
    func Go(): string
}

interface IShadowOther {
    func Go(): string
}

class Shadowed: IShadow {
    func IShadow.Go(): string => "explicit"

    func Go(): string => "own"
}

class ShadowedLate: IShadow, IShadowOther {
    func Go(): string => "own"

    func IShadow.Go(): string => "first"

    func IShadowOther.Go(): string => "second"
}

// The same pair over a CLOSED generic source interface and over an external one: neither slot handle
// is shared between the two declarations that match it, so the slot is compared by what it is.
class ShadowedBox: IBox<string> {
    IBox<string>.Item: string => "boxed"

    func IBox<string>.Unwrap(): string => "explicit"

    func Unwrap(): string => "own"
}

class ShadowedComparable: IComparable<int> {
    func CompareTo(other: int): int => other + 1

    func IComparable<int>.CompareTo(other: int): int => other - 1
}
