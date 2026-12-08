namespace NSharpLang.FreeFunctionOverloads

import System
import System.Collections.Generic
import System.Threading.Tasks

// #294: a call into a top-level overload group runs the BEST applicable overload, not the first
// declared one, wherever the call is written.

test "an exact match beats an earlier widening overload" {
    assert Widen(1) == "int"
    assert Widen(1L) == "long"
    assert Widen(1.5) == "double"
    b: byte = 3
    assert Widen(b) == "int"
}

test "a derived parameter beats an earlier base parameter" {
    assert Describe(new Square()) == "square"
    assert Describe(new BaseShape()) == "base"
}

test "a non-generic overload beats an earlier generic one, and explicit type arguments pick the generic" {
    assert Pick(1) == "int"
    assert Pick("s") == "generic"
    assert Pick<int>(2) == "generic"
}

test "named and defaulted arguments select the best overload" {
    assert Labelled(1) == "Iint1"
    assert Labelled(value: 1) == "Iint1"
    assert Labelled(prefix: "x", value: 1) == "xint1"
    assert Labelled(1L) == "Llong1"
}

// Source extensions are visible to the file that declares them, so this group lives here.
func Tagged(this _value: long): string => "long-ext"
func Tagged(this _value: int): string => "int-ext"

test "receiver-style calls compare the receiver" {
    one := 1
    two := 2L
    assert one.Tagged() == "int-ext"
    assert two.Tagged() == "long-ext"
    assert one /* receiver */ . /* method.name */ Tagged() == "int-ext"
}

interface IReceiverShape {
}

class ReceiverShape : BaseShape, IReceiverShape {
}

func ShapeLabel(this _shape: BaseShape): string => "base"
func ShapeLabel(this _shape: ReceiverShape): string => "concrete"
func ReverseShapeLabel(this _shape: ReceiverShape): string => "concrete"
func ReverseShapeLabel(this _shape: BaseShape): string => "base"
func InterfaceShapeLabel(this _shape: IReceiverShape): string => "interface"
func InterfaceShapeLabel(this _shape: ReceiverShape): string => "concrete"

class ReceiverShapeCaller {
    func Label(shape: ReceiverShape): string => shape.ShapeLabel()
}

test "inherited member lookup leaves receiver overload selection to the original type" {
    concrete := new ReceiverShape()
    baseShape: BaseShape = concrete
    interfaceShape: IReceiverShape = concrete
    assert concrete.ShapeLabel() == "concrete"
    assert concrete.ReverseShapeLabel() == "concrete"
    assert baseShape.ShapeLabel() == "base"
    assert baseShape.ReverseShapeLabel() == "base"
    assert concrete.InterfaceShapeLabel() == "concrete"
    assert interfaceShape.InterfaceShapeLabel() == "interface"
    assert new ReceiverShapeCaller().Label(concrete) == "concrete"
}

class TaggedCaller {
    count: int = 1
    wide: long = 2L

    func FromField(): string => count.Tagged()
    func FromLocal(): string {
        local: long = wide
        return local.Tagged()
    }
    static func FromParameter(value: int): string => value.Tagged()
}

test "receiver-style calls into an overload group run the best overload inside class members" {
    caller := new TaggedCaller()
    assert caller.FromField() == "int-ext"
    assert caller.FromLocal() == "long-ext"
    assert TaggedCaller.FromParameter(3) == "int-ext"
}

func Marked<T>(this _value: T): string => "generic-ext"
func Marked(this _value: int): string => "int-ext"

test "a non-generic receiver-style overload beats an earlier generic one" {
    assert 1.Marked() == "int-ext"
    assert "s".Marked() == "generic-ext"
    wide := 2L
    assert wide.Marked() == "generic-ext"
}

test "member, static and iterator bodies select the best overload" {
    assert new WidenCaller().Instance() == "int"
    assert WidenCaller.Static() == "int"
    results := new List<string>()
    for item in WidenSequence() {
        results.Add(item)
    }
    assert results.Count == 2
    assert results[0] == "int"
    assert results[1] == "long"
}

test "local and method-group uses select the best overload" {
    local := Widen(1)
    assert local == "int"
    assert "w=" + Widen(1) == "w=int"
    assert ApplyWiden(Widen) == "int"
}

// Receiver-style overload groups called with a LAMBDA argument. The lambda needs its delegate type
// from the selected overload, so these calls take the emitter's contextual-delegate path, which
// must run the analyzer's choice and not the first declaration.
func AppliedBetter(this _value: long, _f: Func<long, long>): string => "long"
func AppliedBetter(this _value: int, _f: Func<int, int>): string => "int"

func Produced(this _value: long, _f: Func<int>): string => "long"
func Produced(this _value: int, _f: Func<int>): string => "int"

func Mapped<T>(this _value: T, _f: Func<T, T>): string => "generic"
func Mapped(this _value: int, _f: Func<int, int>): string => "int"

func Folded(this _value: int, _f: Func<int, int>): string => "int"
func Folded(this _value: long, _f: Func<long, long>): string => "long"

test "receiver-style overloads with a lambda argument run the best overload" {
    one := 1
    wide := 1L
    assert one.AppliedBetter(v => v + 1) == "int"
    assert wide.AppliedBetter(v => v + 1) == "long"
    assert one.Produced(() => 3) == "int"
    assert wide.Produced(() => 3) == "long"
}

test "a non-generic receiver-style overload with a lambda beats an earlier generic one" {
    one := 1
    text := "a"
    assert one.Mapped(v => v + 1) == "int"
    assert text.Mapped(v => v + "b") == "generic"
}

test "a later receiver-style overload with a lambda is reachable" {
    one := 1
    wide := 1L
    assert wide.Folded(v => v + 1) == "long"
    assert one.Folded(v => v + 1) == "int"
}

func V(_value: long): string => "long"
func V(_value: int): string => "int"

func U(value: int): int => value + 1

func* InterpolatedWidenSequence(value: int): IEnumerable<string> {
    yield $"{Widen(value)}/{V(2L)}"
}

class InterpolatingCaller {
    func Describe(value: int): string => $"{Widen(value)}-{V(value)}"
}

test "an overloaded call inside an interpolation hole runs the best overload" {
    one := 1
    assert $"{Widen(one)}" == "int"
    assert $"x{Widen(1L)}y{Widen(one)}" == "xlongyint"
    assert $"{V(one)}" == "int"
    assert $"{V(2L)}" == "long"
    assert $"{Widen(one) + "!"}" == "int!"
    assert $"{one.AppliedBetter(v => v + 1)}" == "int"
    assert new InterpolatingCaller().Describe(one) == "int-int"
    results := new List<string>()
    for item in InterpolatedWidenSequence(one) {
        results.Add(item)
    }
    assert results.Count == 1
    assert results[0] == "int/long"
}

test "a one-letter call with one argument splits as an interpolation hole" {
    one := 1
    assert $"{U(one)}" == "2"
    assert $"[{U(one)}]" == "[2]"
}


async func AwaitedWidenInput(): Task<int> {
    await Task.Yield()
    return 1
}

async func WidenAfterAwait(): Task<string> {
    input := await AwaitedWidenInput()
    first := Widen(await AwaitedWidenInput())
    return $"{first}/{Widen(input)}/{await AwaitedWidenInput()}/{Widen(2L)}"
}

test "async overload calls keep their analyzer bindings across awaits and interpolation holes" {
    result := WidenAfterAwait().GetAwaiter().GetResult()
    assert result == "int/int/1/long", result
}
