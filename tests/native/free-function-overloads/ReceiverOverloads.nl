namespace NSharpLang.FreeFunctionOverloads

import System
import System.Collections.Generic

// RECEIVER-STYLE OVERLOADS: two or more top-level functions that share a name and all declare a
// `this` first parameter. A call written `receiver.Name(...)` picks among them with the receiver as
// argument zero, by the same rules a bare call uses for its written arguments (#370, #371, #372).

// Same receiver, the written argument decides — in both declaration orders.
func Tagged(this _o: string, _k: int): string => "int"
func Tagged(this _o: string, _k: string): string => "str"

func TaggedFlipped(this _o: string, _k: string): string => "str"
func TaggedFlipped(this _o: string, _k: int): string => "int"

// Arity decides.
func Counted(this _o: string): string => "zero"
func Counted(this _o: string, k: int): string => $"one:{k}"

// The receiver alone decides: unrelated receivers, a reference widening, and a numeric widening.
func Kind(this _o: string): string => "str"
func Kind(this _o: int): string => "int"

func Boxed(this _o: object): string => "obj"
func Boxed(this _o: string): string => "str"

func BoxedFlipped(this _o: string): string => "str"
func BoxedFlipped(this _o: object): string => "obj"

func Widened(this _n: long): string => "long"
func Widened(this _n: int): string => "int"

class ReceiverBase { }
class ReceiverDerived: ReceiverBase { }

func Named(this _a: ReceiverBase): string => "base"
func Named(this _b: ReceiverDerived): string => "derived"

func NamedFlipped(this _b: ReceiverDerived): string => "derived"
func NamedFlipped(this _a: ReceiverBase): string => "base"

// An instance method wins over a receiver-style function only when it applies.
class ReceiverHost {
    func Show(): string => "inst"
}

func Show(this _p: ReceiverHost, k: int): string => $"ext{k}"
func Show(this _p: ReceiverHost, s: string): string => $"ext-{s}"

// A generic overload loses to a written receiver type and still serves everything else.
func Wrapped<T>(this value: T, _n: int): string => $"gen{value}"
func Wrapped(this value: string, _s: string): string => $"str{value}"

func GenericOrString<T>(this _o: T): string => "gen"
func GenericOrString(this _o: string): string => "str"

// Two GENERIC overloads that close to the same parameter types are separated by the types each one
// wrote: `T[]`, `List<T>` and `IEnumerable<T>` all say more than a bare `T`. Declaration order never
// decides. A receiver that closes them to different types is compared by conversion instead.
func ArrayOrAny<T>(this _o: T[]): string => "arr"
func ArrayOrAny<T>(this _o: T): string => "any"

func AnyOrArray<T>(this _o: T): string => "any"
func AnyOrArray<T>(this _o: T[]): string => "arr"

func ListOrAny<T>(this _o: List<T>): string => "list"
func ListOrAny<T>(this _o: T): string => "any"

func Sequence<T>(this _o: T): string => "any"
func Sequence<T>(this _o: IEnumerable<T>): string => "enum"
func Sequence<T>(this _o: List<T>): string => "list"

func Depth<T>(this _o: List<T>): string => "one"
func Depth<T>(this _o: List<List<T>>): string => "two"

func DepthFlipped<T>(this _o: List<List<T>>): string => "two"
func DepthFlipped<T>(this _o: List<T>): string => "one"

func WithItems<T>(this _o: T, _items: List<T>): string => "list-arg"
func WithItems<T>(this _o: T, _items: IEnumerable<T>): string => "enum-arg"

// A bare generic against `object`: the generic is an identity for every receiver, so it wins unless
// it closes to `object` itself, where the non-generic one is preferred. A generic whose inferred type
// argument breaks its constraint does not compete at all.
func ObjectOrGeneric(this _o: object): string => "obj"
func ObjectOrGeneric<T>(this _o: T): string => "gen"

func Comparable<T>(this _o: T): string where T: IComparable => "cmp"
func Comparable(this _o: object): string => "obj"

class ReceiverResource: IDisposable {
    func Dispose() { }
}

func Disposable<T>(this _o: T): string where T: IComparable => "cmp"
func Disposable(this _o: IDisposable): string => "disp"

// The same overload groups called from a class member, an iterator and a lambda body.
class ReceiverCaller {
    func Run(): string => "s".Tagged("t") + "s".Tagged(1)
}

func* ReceiverCollect(): IEnumerable<string> {
    yield "s".Tagged("t")
    yield "s".Tagged(2)
}

// The calls themselves live beside the declarations: a receiver-style call resolves against
// functions declared earlier in the same file.
func ArgumentSelected(): string {
    return "s".Tagged("t") + "," + "s".Tagged(1) + "," + "s".TaggedFlipped("t") + "," + "s".TaggedFlipped(1) + "," + "s".Counted() + "," + "s".Counted(4)
}

func ReceiverSelected(): string {
    n := 5
    big: long = 7
    return "s".Kind() + "," + 5.Kind() + "," + "s".Boxed() + "," + "s".BoxedFlipped() + "," + n.Boxed() + "," + n.BoxedFlipped() + "," + Boxed("s") + "," + n.Widened() + "," + big.Widened()
}

func HierarchySelected(): string {
    derived := new ReceiverDerived()
    baseValue := new ReceiverBase()
    upcast: ReceiverBase = new ReceiverDerived()
    return derived.Named() + "," + baseValue.Named() + "," + upcast.Named() + "," + derived.NamedFlipped() + "," + baseValue.NamedFlipped() + "," + upcast.NamedFlipped()
}

func InstanceAndReceiverSelected(): string {
    host := new ReceiverHost()
    result := host.Show(4)
    return host.Show() + "," + host.Show(3) + "," + host.Show("x") + "," + result
}

func GenericSelected(): string {
    return "x".Wrapped(1) + "," + "y".Wrapped("z") + "," + 7.Wrapped(2) + "," + "s".GenericOrString() + "," + 4.GenericOrString()
}

func LambdaSelected(): string {
    tagged := (value: string) => value.Tagged("q")
    counted := (value: string) => value.Counted(9)
    return tagged("z") + "," + counted("z")
}

func GenericPairSelected(): string {
    numbers := new int[](2)
    items := new List<int>()
    sequence: IEnumerable<int> = items
    return numbers.ArrayOrAny() + "," + 3.ArrayOrAny() + "," + numbers.AnyOrArray() + "," + 3.AnyOrArray() + "," + items.ListOrAny() + "," + 3.ListOrAny() + "," + items.Sequence() + "," + sequence.Sequence() + "," + 3.Sequence() + "," + 1.WithItems(items) + "," + 1.WithItems(sequence)
}

func DepthSelected(): string {
    nested := new List<List<int>>()
    flat := new List<int>()
    return nested.Depth() + "," + flat.Depth() + "," + nested.DepthFlipped() + "," + flat.DepthFlipped()
}

// The checker and the code generator must mean the same overload: with return types that differ,
// a mismatch would not type-check (`Length` on an `int`) rather than merely print the wrong text.
func Measure<T>(this _o: T): int => 1
func Measure<T>(this _o: T[]): string => "array"

func SequenceLength<T>(this _o: IEnumerable<T>): int => 2
func SequenceLength<T>(this _o: List<T>): string => "list"

func ConstrainedLength<T>(this _o: T): int where T: IComparable => 3
func ConstrainedLength(this _o: object): string => "plain-object"

func ArrayOrAnyResult(): string {
    numbers := new int[](2)
    selected := numbers.ArrayOrAny()
    return selected
}

func ReturnTypesAgree(): int {
    numbers := new int[](2)
    items := new List<int>()
    return numbers.Measure().Length + items.SequenceLength().Length + new Object().ConstrainedLength().Length + 5.ConstrainedLength()
}

func ObjectAndConstraintSelected(): string {
    return 5.ObjectOrGeneric() + "," + new Object().ObjectOrGeneric() + "," + 5.Comparable() + "," + new Object().Comparable() + "," + "s".Comparable() + "," + new ReceiverResource().Disposable() + "," + 4.Disposable()
}

// A LAMBDA OR METHOD-GROUP ARGUMENT does not change the rule: every receiver-style declaration of
// the name competes, and declaration order never decides. The delegate parameter, the receiver and
// the typed arguments select among them.
func Mapped(this _s: string, k: int): int => k
func Mapped(this s: string, f: Func<string, int>): int => f(s)

func MappedFlipped(this s: string, f: Func<string, int>): int => f(s)
func MappedFlipped(this _s: string, k: int): int => k

func Applied(this x: int, f: Func<int, int>): int => f(x)
func Applied(this s: string, f: Func<string, string>): string => f(s)

func AppliedFlipped(this s: string, f: Func<string, string>): string => f(s)
func AppliedFlipped(this x: int, f: Func<int, int>): int => f(x)

func Fed(this _o: object, f: Func<int, int>): string => "obj" + f(1).ToString()
func Fed(this _s: string, f: Func<int, int>): string => "str" + f(1).ToString()

func Folded<T>(this value: T, f: Func<T, T>): string => "gen:" + f(value).ToString()
func Folded(this s: string, f: Func<string, string>): string => "str:" + f(s)

func Exclaim(s: string): string => s + "!"
func Increment(x: int): int => x + 1

func LambdaArgumentSelected(): string {
    return "abc".Mapped(7).ToString() + "," + "abc".Mapped((t) => t.Length).ToString() + "," + "abc".MappedFlipped(7).ToString() + "," + "abc".MappedFlipped((t) => t.Length).ToString()
}

func LambdaReceiverSelected(): string {
    typed: Func<string, string> = (s) => s + "b"
    return 5.Applied((x) => x + 1).ToString() + "," + "a".Applied((s) => s + "b") + "," + 5.AppliedFlipped((x) => x + 1).ToString() + "," + "a".AppliedFlipped((s) => s + "b") + "," + "a".Applied((s: string) => s + "c") + "," + "a".AppliedFlipped((s: string) => s + "c") + "," + "a".Applied(typed)
}

func LambdaMethodGroupSelected(): string {
    return "a".Applied(Exclaim) + "," + 5.Applied(Increment).ToString() + "," + "a".AppliedFlipped(Exclaim) + "," + 5.AppliedFlipped(Increment).ToString()
}

func LambdaSpecificitySelected(): string {
    return "s".Fed((x) => x + 1) + "," + 5.Fed((x) => x + 2) + "," + "a".Folded((s) => s + "!") + "," + 5.Folded((x) => x + 1)
}

// A TYPE-PARAMETER RECEIVER converts to `object` only, so an unconstrained `T` calls the `object`
// overload for every instantiation, `T` itself boxed when it is a value type — what C# binds.
func Described(this _o: object): string => "obj"
func Described(this _o: string): string => "str"

func DescribedOnce(this _o: object): string => "once"

func Shown<U>(this _u: U): string => "gen"
func Shown(this _s: string): string => "str"

func Wrapped2(this o: object, f: Func<string, string>): string => f(o.ToString() ?? "")

func DescribeAny<T>(x: T): string => x.Described()
func DescribeAnyOnce<T>(x: T): string {
    described := x.DescribedOnce()
    return described
}
func DescribeReference<T>(x: T): string where T: class => x.Described()
func ShowAny<T>(x: T): string => x.Shown()
func WrapAny<T>(x: T): string => x.Wrapped2((s) => s + "?")

class GenericDescriber<T> {
    func Describe(value: T): string => value.Described()
}

func TypeParameterReceiverSelected(): string {
    return DescribeAny("s") + "," + DescribeAny(5) + "," + DescribeAnyOnce(5) + "," + DescribeReference("r") + "," + ShowAny("s") + "," + ShowAny(5) + "," + WrapAny(5) + "," + new GenericDescriber<int>().Describe(3)
}

func NullPick(this _s: string, _value: string?): int => 20
func NullPick(this _s: string, _value: object?): string => "object"

func NullPickFlipped(this _s: string, _value: object?): string => "object"
func NullPickFlipped(this _s: string, _value: int[]?): string => "array"

func NullMap(this _s: string, _value: object?, f: Func<int, int>): int => f(10)
func NullMap(this _s: string, _value: string?, f: Func<int, int>): int => f(20)

func NullArgumentSelected(): string {
    picked: int = "s".NullPick(null)
    typedObject: object? = null
    return picked.ToString() + "," + "s".NullPick(typedObject) + "," + "s".NullPickFlipped(null)
}

func NullWithLambdaSelected(): int => "s".NullMap(null, (n) => n + 1)
