import System
import System.Collections.Generic
import System.Linq

// Interpolation holes hold whole expressions, parsed by the same expression parser as a body, plus
// the C# `,alignment` and `:format` clauses. Each row compares against the text C# produces.

class Holder {
    Values: int[] = [7, 8, 9]
    Width: int = 3

    func Padded(): string => $"[{Width,4}|{this.Width:D2}|{Width * 2,-3}]"

    override func ToString(): string => "holder"
}

func twice(x: int): int => x * 2

func addBoth(x: int, y: int): int => x + y

func* stamps(): IEnumerable<string> {
    for i in [0, 1] {
        yield $"<{i,3}:{i * 10,-4:D3}>"
    }
}

test "comparison and logical holes" {
    n := 5
    a := 6
    assert $"{n == 5}" == "True"
    assert $"{n != 5}" == "False"
    assert $"{n < a}" == "True"
    assert $"{n >= a}" == "False"
    assert $"{n == 5 && a == 6}" == "True"
    assert $"{a ^ 3}" == "5"
}

test "parenthesized and conditional holes" {
    n := 5
    flag := false
    assert $"{(n)}" == "5"
    assert $"{(n > 3 ? "big" : "small")}" == "big"
    assert $"{(flag ? 1 : 2):D2}" == "02"
}

test "indexer, call, construction and string-literal holes" {
    holder := new Holder()
    items := [1, 2, 3]
    table := new Dictionary<string, int>()
    table["a"] = 9
    assert $"{holder.Values[0]}" == "7"
    assert $"{items[1] + items[2]}" == "5"
    assert $"{table["a"]}" == "9"
    assert $"{twice(4)}" == "8"
    assert $"{addBoth(1, 2)}" == "3"
    assert $"{Math.Max(5, 50)}" == "50"
    assert $"{new Holder()}" == "holder"
    assert $"{"a}b"}" == "a}b"
    assert $"{"x".Length}" == "1"
    assert $"{items.Where(x => x > 1).Count()}" == "2"
    assert $"{$"in{items[0]}"}" == "in1"
}

test "null-conditional and coalesce holes" {
    name: string? = "Ann"
    missing: string? = null
    other: string? = null
    assert $"{name?.Length}" == "3"
    assert $"{missing?.Length ?? 0}" == "0"
    assert $"{missing ?? other ?? "none"}" == "none"
}

test "format clauses" {
    n := 42
    assert $"{3.14159:F2}" == 3.14159.ToString("F2")
    assert $"{n:D4}" == "0042"
    assert $"{n * 2:D4}" == "0084"
    assert $"{n:X}" == "2A"
}

test "alignment clauses pad like string.Format" {
    n := 5
    name := "Ann"
    assert $"[{name,-8}]" == "[Ann     ]"
    assert $"[{name,6}]" == "[   Ann]"
    assert $"[{n,4}]" == "[   5]"
    assert $"[{n, 4}]" == "[   5]"
    assert $"[{n,6:D3}]" == "[   005]"
    assert $"[{42,-5:X}]" == "[2A   ]"
    assert $"[{addBoth(1, 2),5}]" == "[    3]"
    assert $"[{n,4}]" == String.Format("[{0,4}]", n)
    assert $"""[{n,3}]""" == "[  5]"
}

test "alignment inside a method and an iterator" {
    assert new Holder().Padded() == "[   3|03|6  ]"
    assert String.Join(",", stamps()) == "<  0:000 >,<  1:010 >"
}

test "interpolation types a conditional whose comparison promotes an operand" {
    value := 3.14159
    assert $"{(value > 3 ? value : 0.0):F2}" == "3.14"
    assert $"{value > 3 ? 1.5 : 0.5}" == "1.5"
}
