namespace NSharpLang.NullableConversions.Tests

import System
import System.Collections.Generic
import System.Threading.Tasks

record Stamped {
    When: DateTime?
}

// `??` over two nullable operands is itself nullable (C#: the right operand's type is `T?`, so the
// result is `T?`, not the unwrapped `T`).
func CoalesceLocal(a: double?, b: double?): double? {
    c: double? = a ?? b
    return c
}

func CoalesceReturn(a: double?, b: double?): double? {
    return a ?? b
}

func CoalesceChain(a: int?, b: int?, c: int?): int? => a ?? b ?? c

func CoalesceBody(a: DateTime?, b: DateTime?): DateTime? => a ?? b

func CoalesceToValue(a: double?, b: double?): double {
    return (a ?? b) ?? -1.0
}

// The control: a non-nullable right operand still unwraps.
func CoalesceUnwrapped(a: double?): double => a ?? 0.5

// `int` widens to `long` and then lifts: C# "implicit nullable conversion".
func WidenLocal(n: int): long? {
    len: long? = n
    return len
}

func WidenReturn(n: int): long? {
    return n
}

func WidenNullable(n: int?): long? {
    return n
}

func WidenField(n: int): long? {
    box := new Widened { Value: n }
    return box.Value
}

class Widened {
    Value: long?
}

// A conditional whose other arm is `null` takes the nullable member type.
func MakeStamped(flag: bool, utc: DateTime): Stamped {
    return new Stamped { When: flag ? utc : null }
}

func MakeStampedInverted(flag: bool, utc: DateTime): Stamped {
    return new Stamped { When: flag ? null : utc }
}

func StampedByAssignment(flag: bool, utc: DateTime): Stamped {
    s := new Stamped { When: null }
    s.When = flag ? utc : null
    return s
}

// An implicit tuple conversion converts element by element.
func LiftedTuple(): (string?, int?) {
    let t: (string, int) = ("a", 1)
    return t
}

func LiftedTupleLocal(name: string, count: int): (string?, int?) {
    let pair: (string?, int?) = (name, count)
    return pair
}

// `with` replacements are written like object-initializer members.
record Airport {
    Latitude: double?
    Name: string?
    Opened: DateTime?
}

func ClearName(source: Airport): Airport {
    return source with { Name: null }
}

func FillLatitude(a: Airport, b: Airport): Airport {
    return a with { Latitude: a.Latitude ?? b.Latitude }
}

func SetOpened(source: Airport, flag: bool, utc: DateTime): Airport {
    return source with { Opened: flag ? utc : null }
}

func SetLatitude(source: Airport, value: double): Airport {
    return source with { Latitude: value }
}

func WidenLatitude(source: Airport, whole: int): Airport {
    return source with { Latitude: whole }
}

// ---- `??` typing: null, widening and reference conversions ----
func CoalesceNullValue(a: int?): int? => a ?? null

func CoalesceNullReference(s: string?): string? => s ?? null

func CoalesceWidenToRight(a: int?, b: long): long => a ?? b

func CoalesceWidenToNullableRight(a: int?, b: long?): long? => a ?? b

func CoalesceNullableToObject(a: int?, fallback: object): object => a ?? fallback

func CoalesceObjectToBoxedValue(a: object?, fallback: int): object => a ?? fallback

// The right nullable value converts to the left nullable type, so the result stays `long?`.
func CoalesceNullableRightWidensToLeft(a: long?, b: int?): long? => a ?? b

// Integer constants take C#'s value-sensitive conversion path when they fit the underlying type.
func CoalesceByteConstant(a: byte?): byte => a ?? 1

func CoalesceByteUnderscoredConstant(a: byte?): byte => a ?? 1_0

func CoalesceByteConstantWidens(a: byte?): int => a ?? 256

func CoalesceRightWidens(a: long?, b: int): long => a ?? b

func CoalesceDoubleRight(a: double?, b: int): double => a ?? b

func CoalesceIntToDouble(a: int?, b: double): double => a ?? b

class Animal {
    Name: string = "animal"
}

class Dog: Animal {
}

func CoalesceBaseDerived(a: Animal?, b: Dog): Animal => a ?? b

func CoalesceDerivedBase(a: Dog?, b: Animal): Animal => a ?? b

// ---- the lifted matrix: widening under the nullable wrap ----
func LiftChar(c: char): int? {
    r: int? = c
    return r
}

func LiftInt(n: int): double? {
    r: double? = n
    return r
}

func LiftShort(n: short): float? {
    r: float? = n
    return r
}

func LiftLong(n: long): double? {
    r: double? = n
    return r
}

func LiftNullableInt(n: int?): double? {
    r: double? = n
    return r
}

func LiftConditional(flag: bool, n: short): float? {
    result: float? = flag ? n : null
    return result
}

// ---- tuples ----
func TupleNullElement(): (string?, int?) {
    let t: (string?, int) = (null, 1)
    return t
}

func TupleWidening(): (long?, string) {
    let t: (int, string) = (7, "x")
    return t
}

func TupleNested(): ((int, string?), int?) {
    let t: ((int, string), int) = ((1, "n"), 2)
    return t
}

func TupleNestedWidened(): ((long?, string?), int?) {
    let t: ((int, string), int) = ((3, "m"), 4)
    return t
}

func TupleNullableWidened(): (long?, int?) {
    let t: (int, int) = (5, 6)
    return t
}

// TYPELESS `null` IN THREE POSITIONS THAT HAVE A TYPE TO GIVE IT (#468). A match arm's `null` takes
// the type the other arms agree on; `(T?)null` and `(T)default` are the literal written AS the cast's
// type; a `null` stored through a collection indexer takes the element type. Each declined as
// `emit.expression.unhandled-kind` (node kind 5).
enum Shade {
    Light,
    Mid,
    Dark
}

class Swatch {
    Name: string
    constructor(name: string) {
        Name = name
    }
}

func ShadeName(s: Shade): string? {
    return match s {
        Shade.Mid => "mid",
        _ => null
    }
}

func ShadeSwatch(s: Shade): Swatch? {
    picked := match s {
        Shade.Light => null,
        Shade.Mid => new Swatch("m"),
        _ => null
    }
    return picked
}

// THE SAME TYPELESS `null` / `default` POSITIONS IN ASYNC AND ITERATOR BODIES (#468). Those bodies are
// lowered by the state-machine planner, not the method-body emitter, and every one of these declined
// at `emit.iterator.unsupported-shape` after `nlc check` passed: a cast local, a `default` cast, and a
// `null` or `default` stored through an indexer.
async func AsyncNullCast(): Task<string?> {
    await Task.Yield()
    x := (string?)null
    return x
}

async func AsyncDefaultCast(): Task<int> {
    await Task.Yield()
    n := (int)default
    return n + 1
}

async func AsyncIndexerStores(): Task<int> {
    await Task.Yield()
    names := new Dictionary<string, string?>()
    names["a"] = "x"
    names["a"] = null
    counts := new Dictionary<string, int>()
    counts["c"] = 9
    counts["c"] = default
    slots := new string?[](1)
    slots[0] = "y"
    slots[0] = null
    if names["a"] != null {
        return 1
    }
    if slots[0] != null {
        return 2
    }
    return counts["c"]
}

func* NullableSteps(): IEnumerable<int?> {
    yield (int?)null
    yield (int?)default
    yield 4
}

func* CastLocals(): IEnumerable<long> {
    x := (string?)null
    if x == null {
        yield 1
    }
    n := (long)default
    yield n
}

// A MATCH WHOSE EVERY ARM IS `null` TAKES THE TYPE OF THE POSITION IT IS WRITTEN TO, as a lone `null`
// does; and a `null` arm or cast whose type is a `class`-constrained type parameter is the null
// reference (C# accepts both; `nlc check` did, and emission declined).
func NothingFor(k: int): string? {
    return match k {
        _ => null
    }
}

func TypedLocalAllNull(k: int): Swatch? {
    s: Swatch? = match k {
        1 => null,
        _ => null
    }
    return s
}

func PickOrNull<T>(k: int, v: T): T? where T: class {
    return match k {
        1 => v,
        _ => null
    }
}

func NullOf<T>(): T? where T: class {
    return (T?)null
}

func* NullStep<T>(value: T): IEnumerable<T?> where T: class {
    yield value
    yield (T?)null
}

async func NullLater<T>(): Task<T?> where T: class {
    await Task.Yield()
    return (T?)null
}

// A TUPLE LITERAL WITH A `null` ELEMENT AT A TYPED POSITION — a dictionary key, a call argument — takes
// the position's element types, as it already did as a return value. It declined at
// `emit.expression.unhandled-kind` (node kind 5).
func TupleKeyLookups(): string {
    seen := new Dictionary<(File: string?, Line: int), int>()
    seen[(File: null, Line: 1)] = 5
    seen[(File: "a.nl", Line: 2)] = 6
    return seen.ContainsKey((File: null, Line: 1)).ToString() + "/" + seen[(File: null, Line: 1)].ToString() + "/" + seen.ContainsKey((File: null, Line: 2)).ToString()
}
