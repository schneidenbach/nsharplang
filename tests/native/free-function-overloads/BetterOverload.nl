namespace NSharpLang.FreeFunctionOverloads

import System
import System.Collections.Generic

// Overload groups whose FIRST declaration is applicable but is not the best match (#294). The
// declaration order is deliberate: each group puts the less specific overload first, so a binder
// that takes the first applicable overload calls the wrong one.

func Widen(_value: long): string => "long"
func Widen(_value: int): string => "int"
func Widen(_value: double): string => "double"

class BaseShape {
}

class Square: BaseShape {
}

func Describe(_shape: BaseShape): string => "base"
func Describe(_shape: Square): string => "square"

func Pick<T>(_value: T): string => "generic"
func Pick(_value: int): string => "int"

func Labelled(value: long, prefix: string = "L"): string => prefix + "long" + value.ToString()
func Labelled(value: int, prefix: string = "I"): string => prefix + "int" + value.ToString()

class WidenCaller {
    func Instance(): string => Widen(1)
    static func Static(): string => Widen(1)
}

func* WidenSequence(): IEnumerable<string> {
    yield Widen(1)
    yield Widen(1L)
}

func ApplyWiden(formatter: Func<int, string>): string => formatter(2)
