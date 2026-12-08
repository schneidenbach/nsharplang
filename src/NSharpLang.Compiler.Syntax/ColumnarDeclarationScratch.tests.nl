namespace NSharpLang.Compiler.Columnar

import System
import NSharpLang.Compiler


// THE CONTRACTS FOR `ColumnarDeclarationTokenEnd` AND `ColumnarDeclarationScratchCapacity`.
//
// A per-declaration kernel's scratch is sized by the declaration's extent, so an extent that ends
// SHORT is an index-out-of-range inside the parser and an extent that runs LONG is only a larger
// allocation. Every row below therefore pins where an extent ends against the token that must be
// the first one outside it, on the shapes that could cut it short: a multi-line signature, a `?[`
// that is one token, the modifiers ahead of `func`, a local function, an expression body holding
// braces, a bodiless member and a table-driven test.
class DeclarationScratchTokens {
    Source: string
    Kinds: int[]
    Starts: int[]
    ValueLengths: int[]
    Count: int
    constructor(source: string, kinds: int[], starts: int[], valueLengths: int[], count: int) {
        Source = source
        Kinds = kinds
        Starts = starts
        ValueLengths = valueLengths
        Count = count
    }

    // The index of the `occurrence`-th token (0-based) whose text is `spelling`.
    func IndexOf(spelling: string, occurrence: int): int {
        seen := 0
        i := 0
        while i < Count {
            if ValueLengths[i] == spelling.Length && string.CompareOrdinal(Source, Starts[i], spelling, 0, spelling.Length) == 0 {
                if seen == occurrence {
                    return i
                }
                seen = seen + 1
            }
            i = i + 1
        }

        return -1
    }
}

func DeclarationScratchTokenize(source: string): DeclarationScratchTokens {
    capacity := 3 * (source.Length + 1) + 8
    rawKinds := new int[](capacity)
    rawStarts := new int[](capacity)
    rawValueLengths := new int[](capacity)
    kinds := new int[](capacity)
    starts := new int[](capacity)
    valueLengths := new int[](capacity)
    counts := new int[](2)
    count := TokenizeColumnarSourceInto(source, rawKinds, rawStarts, rawValueLengths, kinds, starts, valueLengths, counts)
    return new DeclarationScratchTokens(source, kinds, starts, valueLengths, count)
}

func DeclarationScratchClassSource(): string {
    return "class Emitter {\n" + "    private static func Multi(\n" + "        items: Type?[],\n" + "        lookup: Dictionary<string, Type>[]\n" + "    ): bool {\n" + "        first := items?[0]\n" + "        func local(): int {\n" + "            return 1\n" + "        }\n" + "        return first != null\n" + "    }\n" + "\n" + "    func Shape(): Point => new Point { X: 1, Y: 2 }\n" + "\n" + "    Name: string\n" + "\n" + "    abstract func Slot(): int\n" + "}\n" + "\n" + "func after() {\n" + "}\n"
}

test "a block-bodied function ends at its matching brace, through a multi-line signature, a `?[` and a local function" {
    tokens := DeclarationScratchTokenize(DeclarationScratchClassSource())
    funcIndex := tokens.IndexOf("func", 0)
    closing := tokens.IndexOf("}", 1)
    assert funcIndex > 0
    assert tokens.Kinds[tokens.IndexOf("?[", 0)] == ColumnarTokenKindFacts.QuestionBracketKind
    assert ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, funcIndex) == closing + 1

    // The modifiers ahead of `func` are the head of the same declaration, not the end of one.
    privateIndex := tokens.IndexOf("private", 0)
    assert ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, privateIndex) == closing + 1

    // A body's own `{` starts the same extent.
    bodyBrace := tokens.IndexOf("{", 1)
    assert ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, bodyBrace) == closing + 1

    // And the signature kernel, whose scratch is now that extent's, still finds the body.
    declarationTokens := new ParserDeclarationTokenTable(tokens.Kinds, tokens.Starts, tokens.ValueLengths)
    assert ParseDeclarationFunctionSignatureEndCore(tokens.Source, declarationTokens, tokens.Count, funcIndex) == bodyBrace
}

test "an expression body runs to the next depth-0 `func`, over the braces of an object initializer" {
    tokens := DeclarationScratchTokenize(DeclarationScratchClassSource())
    shape := tokens.IndexOf("func", 2)
    slot := tokens.IndexOf("func", 3)
    assert ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, shape) == slot

    arrow := tokens.IndexOf("=>", 0)
    assert ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, arrow) == slot
}

test "a bodiless member ends at the brace that closes the type enclosing it" {
    tokens := DeclarationScratchTokenize(DeclarationScratchClassSource())
    slot := tokens.IndexOf("func", 3)
    classClosing := tokens.IndexOf("}", 3)
    assert ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, slot) == classClosing

    // And the type itself ends at that brace.
    assert ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, tokens.IndexOf("class", 0)) == classClosing + 1
}

test "a table-driven test's extent runs from its keyword through its rows to the end of its body" {
    source := "test \"adds\" with (a: int, b: int) [\n" + "    (1, 2),\n" + "    (3, 4)\n" + "] {\n" + "    assert a < b\n" + "}\n" + "\n" + "func after() {\n" + "}\n"
    tokens := DeclarationScratchTokenize(source)
    testIndex := tokens.IndexOf("test", 0)
    bodyClosing := tokens.IndexOf("}", 0)
    assert ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, testIndex) == bodyClosing + 1
}

test "the scratch estimate is four rows per token of the extent, and never more than the whole file's" {
    tokens := DeclarationScratchTokenize(DeclarationScratchClassSource())
    funcIndex := tokens.IndexOf("func", 0)
    extent := ColumnarDeclarationTokenEnd(tokens.Kinds, tokens.Count, funcIndex) - funcIndex
    capacity := ColumnarDeclarationScratchCapacity(tokens.Kinds, tokens.Count, funcIndex)
    assert capacity == 4 * (extent + 1) + 64 || capacity == tokens.Count + 1
    assert capacity <= tokens.Count + 1

    // The whole-file term is an ESTIMATE, not a bound: a body writes more rows than it has tokens
    // (`x = x + 1` is five tokens, six nodes), so nine reassignments in a small file's `main` need
    // more than it (#444). The parse's owner grows the scale and parses again -- the growth test
    // below and tests/native/census-parse-shapes run that shape end to end.
    small := DeclarationScratchTokenize("func main() {\n    x := 0\n    x = x + 1\n    x = x + 1\n    print x\n}\n")
    mainIndex := small.IndexOf("func", 0)
    assert ColumnarDeclarationScratchCapacity(small.Kinds, small.Count, mainIndex) == small.Count + 1

    // An extent that cannot be measured falls back to the whole file.
    assert ColumnarDeclarationScratchCapacity(tokens.Kinds, tokens.Count, -1) == tokens.Count + 1
    assert ColumnarDeclarationScratchCapacity(tokens.Kinds, tokens.Count, tokens.Count) == tokens.Count + 1

    // In a large file the windowed capacity is the declaration's, not the file's.
    builder := new System.Text.StringBuilder()
    builder.Append("func first() {\n    x := 1\n}\n")
    index := 0
    while index < 400 {
        builder.Append("func filler" + index.ToString() + "(): int {\n    return " + index.ToString() + "\n}\n")
        index = index + 1
    }
    large := DeclarationScratchTokenize(builder.ToString())
    firstCapacity := ColumnarDeclarationScratchCapacity(large.Kinds, large.Count, large.IndexOf("func", 0))
    assert firstCapacity < 200, firstCapacity.ToString()
    assert firstCapacity < large.Count / 10, firstCapacity.ToString() + " of " + large.Count.ToString()
}

test "scratch shared across declarations is the largest one's, and rows accumulated across them their sum within the old bound" {
    tokens := DeclarationScratchTokenize(DeclarationScratchClassSource())
    starts := new int[](4)
    starts[0] = tokens.IndexOf("func", 0)
    starts[1] = tokens.IndexOf("func", 2)
    starts[2] = tokens.IndexOf("func", 3)
    starts[3] = tokens.IndexOf("func", 4)
    largest := ColumnarLargestDeclarationScratchCapacity(tokens.Kinds, tokens.Count, starts, 4)
    index := 0
    while index < 4 {
        assert largest >= ColumnarDeclarationScratchCapacity(tokens.Kinds, tokens.Count, starts[index])
        index = index + 1
    }

    accumulated := ColumnarAccumulatedDeclarationScratchCapacity(tokens.Kinds, tokens.Count, starts, 4, (tokens.Count + 1) * 4)
    assert accumulated <= (tokens.Count + 1) * 4
    assert accumulated >= largest
}

// THE CHECKED WRITE AND THE GROWTH SCALE (`ColumnarScratch`): a row past a column's end is refused with
// `ColumnarScratchExhaustedException` -- never IndexOutOfRange -- and an owner's retry scales every
// capacity of the parse.
func DeclarationScratchWriteRefusal(column: int[], row: int): string {
    outcome := "written"
    try {
        ColumnarScratch.Write(column, row, 7)
    } catch exhausted: ColumnarScratchExhaustedException {
        outcome = "exhausted " + exhausted.Capacity.ToString() + " " + exhausted.Row.ToString()
    } catch error: Exception {
        outcome = error.GetType().Name
    }
    return outcome
}

func DeclarationScratchRequireRefusal(column: int[], rows: int): string {
    outcome := "room"
    try {
        ColumnarScratch.Require(column, rows)
    } catch exhausted: ColumnarScratchExhaustedException {
        outcome = "exhausted " + exhausted.Capacity.ToString() + " " + exhausted.Row.ToString()
    }
    return outcome
}

test "a scratch write inside the column lands, and one past its end is refused as exhaustion" {
    column := new int[](3)
    assert DeclarationScratchWriteRefusal(column, 2) == "written"
    assert column[2] == 7
    assert DeclarationScratchWriteRefusal(column, 3) == "exhausted 3 3"
    assert DeclarationScratchWriteRefusal(column, 1000) == "exhausted 3 1000"
    assert DeclarationScratchWriteRefusal(column, -1) == "InvalidOperationException"

    texts := new string[](1)
    ColumnarScratch.Write(texts, 0, "kept")
    assert texts[0] == "kept"
}

test "a scratch room check refuses a run that does not fit, and admits one that does" {
    column := new int[](4)
    assert DeclarationScratchRequireRefusal(column, 4) == "room"
    assert DeclarationScratchRequireRefusal(column, 0) == "room"
    assert DeclarationScratchRequireRefusal(column, -1) == "room"
    assert DeclarationScratchRequireRefusal(column, 5) == "exhausted 4 4"
}

test "a growth scope scales every scratch capacity and restores the enclosing scale" {
    tokens := DeclarationScratchTokenize(DeclarationScratchClassSource())
    funcIndex := tokens.IndexOf("func", 0)
    unscaled := ColumnarDeclarationScratchCapacity(tokens.Kinds, tokens.Count, funcIndex)
    assert ColumnarScratch.Capacity(10) == 10

    outer := ColumnarScratch.OpenGrowthScope()
    ColumnarScratch.Grow()
    assert ColumnarScratch.Capacity(10) == 20
    assert ColumnarDeclarationScratchCapacity(tokens.Kinds, tokens.Count, funcIndex) == unscaled * 2

    // An owner nested in another's attempt starts from the enclosing scale and gives it back.
    inner := ColumnarScratch.OpenGrowthScope()
    ColumnarScratch.Grow()
    assert ColumnarScratch.Capacity(10) == 40
    ColumnarScratch.CloseGrowthScope(inner)
    assert ColumnarScratch.Capacity(10) == 20

    ColumnarScratch.CloseGrowthScope(outer)
    assert ColumnarScratch.Capacity(10) == 10
    assert ColumnarDeclarationScratchCapacity(tokens.Kinds, tokens.Count, funcIndex) == unscaled
}

// A body kernel handed columns too small for the body refuses with exhaustion -- the signal its
// owner grows on -- where it used to throw IndexOutOfRange from the node writer (#444).
func DeclarationScratchUndersizedBodyParse(source: string, rows: int): string {
    tokens := DeclarationScratchTokenize(source)
    outcome := "exhausted"
    try {
        count := ParseColumnarExpressionInto(source, tokens.Kinds, tokens.Starts, tokens.ValueLengths, tokens.Count, new int[](rows), new int[](rows), new int[](rows), new int[](rows), new int[](rows), new int[](rows), new int[](rows), new int[](rows), new int[](3))
        outcome = "parsed " + count.ToString()
    } catch exhausted: ColumnarScratchExhaustedException {
        outcome = "exhausted"
    }
    return outcome
}

test "an expression parse into columns that are too small is refused as exhaustion, and fits when they grow" {
    source := "a + b * c - d"
    assert DeclarationScratchUndersizedBodyParse(source, 3) == "exhausted"
    assert DeclarationScratchUndersizedBodyParse(source, 64) == "parsed 7"
}
