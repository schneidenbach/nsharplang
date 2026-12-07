namespace NSharpLang.MemberWriteReceivers.Tests

import System.Collections.Generic

// A MEMBER WRITE WHOSE RECEIVER IS NOT A NAME. C#'s rule, which N# keeps: a member write needs
// storage to land in. A REFERENCE-typed receiver — an array element, a call result, an indexer
// result — yields an object, and the object IS the storage, so `roster[0].name = v` and
// `Pick(d).name = v` write the shared object. A VALUE-typed ARRAY ELEMENT is storage too: the write
// goes through the element's address and changes the array's own slot. A value-typed call or indexer
// result is a temporary copy with nowhere to write back to, and the analyzer rejects it as NL322.
struct Point {
    X: int
    Y: int
}

struct Segment {
    Start: Point
    End: Point
}

class Dog {
    // camelCase, so FIELDS: these members are what the `ref` and through-receiver writes below
    // store into, and an exported bare member of a class would be an auto-property with no storage
    // of its own to hand out (`MemberStorageRules`).
    name: string = "rex"
    age: int = 1
    spot: Point
    nickname: string = "none"

    Nickname: string {
        get {
            return nickname
        }
        set {
            nickname = value
        }
    }
}

// Records the order the parts of a write are evaluated in.
class Trace {
    Steps: List<string> = new List<string>()

    func Pick(dog: Dog): Dog {
        Steps.Add("receiver")
        return dog
    }

    func Index(i: int): int {
        Steps.Add("index")
        return i
    }

    func Value(v: int): int {
        Steps.Add("value")
        return v
    }

    func Text(): string {
        return string.Join(",", Steps)
    }
}

func Pick(dog: Dog): Dog {
    return dog
}

func Bump(ref n: int) {
    n = n + 100
}

func Swap(ref text: string) {
    text = "swapped:" + text
}

// ---- reference-typed receivers ------------------------------------------------------------------

func RenameFirst(roster: Dog[], name: string) {
    roster[0].name = name
}

func RenameThroughCall(dog: Dog, name: string) {
    Pick(dog).name = name
}

func RenameThroughList(dogs: List<Dog>, name: string) {
    dogs[0].name = name
}

func RenameThroughParens(roster: Dog[], name: string) {
    (roster[0]).name = name
}

func NicknameFirst(roster: Dog[], name: string) {
    roster[0].Nickname = name
}

func NicknameThroughCall(dog: Dog, name: string) {
    Pick(dog).Nickname = name
}

func AgeUpFirst(roster: Dog[], years: int) {
    roster[0].age += years
}

func BirthdayThroughCall(dog: Dog) {
    Pick(dog).age++
}

// A value-typed FIELD of a reference-typed receiver is written in place through its address.
func MoveSpotFirst(roster: Dog[], x: int) {
    roster[0].spot.X = x
}

func MoveSpotThroughCall(dog: Dog, y: int) {
    Pick(dog).spot.Y = y
}

// ---- value-typed array elements -----------------------------------------------------------------

func SetX(points: Point[], i: int, x: int) {
    points[i].X = x
}

func AddToY(points: Point[], i: int, delta: int) {
    points[i].Y += delta
}

func StepY(points: Point[], i: int) {
    points[i].Y++
}

func SetEndX(segments: Segment[], i: int, x: int) {
    segments[i].End.X = x
}

func BumpX(points: Point[], i: int) {
    Bump(ref points[i].X)
}

func BumpAgeThroughCall(dog: Dog) {
    Bump(ref Pick(dog).age)
}

// A `ref` to a REFERENCE-typed field passes the field's slot, so the callee's store replaces what
// the field holds.
func SwapName(dog: Dog) {
    Swap(ref dog.name)
}

func SwapNameFirst(roster: Dog[]) {
    Swap(ref roster[0].name)
}

func SwapNameThroughCall(dog: Dog) {
    Swap(ref Pick(dog).name)
}

// ---- evaluation order ---------------------------------------------------------------------------

func TracedElementWrite(trace: Trace, points: Point[], i: int, x: int) {
    points[trace.Index(i)].X = trace.Value(x)
}

func TracedCallWrite(trace: Trace, dog: Dog, age: int) {
    trace.Pick(dog).age = trace.Value(age)
}

func TracedCallCompound(trace: Trace, dog: Dog, years: int) {
    trace.Pick(dog).age += trace.Value(years)
}

func TracedNullElementWrite(trace: Trace, roster: Dog[], age: int) {
    roster[0].age = trace.Value(age)
}

// ---- receivers rooted at the instance's own fields ---------------------------------------------

class Kennel {
    dogs: Dog[] = [new Dog(), new Dog()]
    spots: Point[] = new Point[](2)

    func Rename(i: int, name: string) {
        dogs[i].name = name
    }

    func RenameExplicit(i: int, name: string) {
        this.dogs[i].name = name
    }

    func Place(i: int, x: int) {
        spots[i].X = x
        this.spots[i].Y += x
    }

    func First(): Dog {
        return dogs[0]
    }

    func RenameFirstThroughCall(name: string) {
        First().name = name
    }

    func NameAt(i: int): string {
        return dogs[i].name
    }

    func SpotAt(i: int): Point {
        return spots[i]
    }
}

// A MEMBER WRITE WHOSE ROOT IS THE CURRENT INSTANCE'S OWN FIELD OR PROPERTY, named bare. `state` in
// `state.Depth = v` is `this.state`: a reference-typed expression whose object is the storage. It used
// to decline as `emit.statement.block-child` (node kind 23) while `this.state.Depth = v` emitted.
class WalkState {
    Depth: int
    name: string = ""
}

class Walker {
    state: WalkState
    Current: WalkState {
        get { return state }
    }

    constructor() {
        state = new WalkState()
    }

    func Step(): string {
        state.Depth = 3
        state.name = "n"
        Current.Depth = Current.Depth + 1
        state.Depth = state.Depth * 10
        return state.name + state.Depth.ToString()
    }

    func Shadowed(): int {
        state := new WalkState()
        state.Depth = 99
        return this.state.Depth
    }
}

// A WRITE TO A MEMBER OF A CLOSED INSTANTIATION OF A SOURCE GENERIC TYPE — `Box<int>` here, `Box<T>`
// inside a generic body. Reads of `b.Value` emitted; the write declined until the member was found on
// the open definition and rebound onto the instantiation.
class GenericBox<T> {
    Value: T
    count: int
}

func FillBox<T>(v: T): GenericBox<T> {
    b := new GenericBox<T>()
    b.Value = v
    b.count = 1
    return b
}

// A WRITE INTO A VALUE-TYPED FIELD OF `this`, named bare or as `this.pos`. The root is `this` (argument
// 0) and the field is the first hop, so the write lands in the instance's own field through its
// address, as `local.pos.X = v` lands in a local's. Both spellings declined at
// `emit.statement.block-child` (node kind 23). `this.pos` also no longer resolves to a LOCAL named
// `pos`: it wrote the local and left the field unchanged.
struct Spot {
    X: int
    Y: int
}

class Pen {
    pos: Spot
    state: WalkState = new WalkState()

    func MoveBare(x: int) {
        pos.X = x
    }

    func MoveExplicit(y: int) {
        this.pos.Y = y
    }

    func ShadowedExplicit(): int {
        state := new WalkState()
        state.Depth = 2
        this.state.Depth = 3
        return state.Depth * 100 + this.state.Depth
    }
}

struct Frame {
    origin: Spot
    constructor(x: int) {
        origin.X = x
        this.origin.Y = x + 1
    }

    func Shift(): int {
        origin.X = origin.X + 10
        return origin.X
    }
}

class GenericPen<T> {
    pos: Spot
    tag: T

    constructor(tag: T) {
        this.tag = tag
    }

    func Move(x: int): int {
        pos.X = x
        this.pos.Y = x * 2
        return pos.X + pos.Y
    }
}

// A WRITE THROUGH A STATIC FIELD, bare in a static method or qualified by the type. The receiver's value
// is the object that is the storage. Both declined.
class Registry {
    static current: WalkState = new WalkState()

    static func SetBare(d: int) {
        current.Depth = d
    }

    static func SetQualified(d: int) {
        Registry.current.Depth = d + 1
    }
}

// A WRITE WHOSE RECEIVER IS REACHED THROUGH A PROPERTY (`o.Inner.Value`) or a member of a closed
// generic (`outer.Value.Value`): the receiver is a reference, so it is evaluated once and written
// through. Both declined. A property SETTER on a generic STRUCT is called on the struct's address.
class NestedBoxes<T> {
    Inner: GenericBox<T> = new GenericBox<T>()
}

func FillNested<T>(v: T): NestedBoxes<T> {
    o := new NestedBoxes<T>()
    o.Inner.Value = v
    return o
}

func WrapTwice<T>(v: T): GenericBox<GenericBox<T>> {
    outer := new GenericBox<GenericBox<T>>()
    outer.Value = new GenericBox<T>()
    outer.Value.Value = v
    return outer
}

struct ValueBox<T> {
    v: T
    Value: T {
        get { return v }
        set { v = value }
    }
}

func FillValueBox<T>(x: T): ValueBox<T> {
    b := new ValueBox<T>()
    b.Value = x
    return b
}

// An EXTERNAL type's property set through a bare class field (#276), the case the field root fixed.
class Address {
    builder: System.UriBuilder = new System.UriBuilder("http://example.invalid/")

    func Configure(): string {
        builder.Port = 8080
        builder.Host = "h"
        return builder.Port.ToString() + builder.Host
    }
}
