namespace NSharpLang.FreeFunctionOverloads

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
