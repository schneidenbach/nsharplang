import System
import NSharpLang.Compiler


// THE SCRATCH ONE DECLARATION'S PARSE NEEDS IS ESTIMATED FROM THAT DECLARATION, AND GROWN WHEN THE
// ESTIMATE IS SHORT.
//
// Every per-declaration kernel -- a function's signature and body, a member's signature end, a
// struct's member scan, a test's body -- writes its rows into scratch columns before the caller
// trims them. Those columns used to be sized `count + 1`, the WHOLE FILE's token count, and that was
// paid once per DECLARATION: a file of `m` methods and `n` tokens allocated about sixty `n`-sized
// arrays per method, so the parse was O(m * n) in memory traffic. `ColumnarIlEmitter.nl` -- one
// 30,800-line class, 585 functions, 191,000 tokens -- allocated 57 GB to parse, almost all of it
// large-object-heap arrays that forced a gen-2 collection every dozen methods, and every emit of
// Compiler.Emit paid it (1.1 GB with the windowed capacity; Compiler.Core 29.5 GB -> 4.8 GB).
//
// So a declaration's scratch is sized from its own extent. But NO token count is an upper bound on
// the rows a parse writes: a parse produces MORE rows than tokens -- synthesized nodes, a block per
// branch, a statement wrapping each expression (`x = x + 1` is five tokens and six nodes) -- and a
// rewound speculative parse leaves its rows behind. `min(4 * (extent + 1) + 64, count + 1)` was
// treated as a bound and written without checks, so when the whole-file term won for a small file
// nine reassignments in `main` wrote past the node table (#444). Every capacity in the columnar
// parse is therefore an ESTIMATE, and correctness comes from three rules instead:
//   * Every write into a scratch column goes through `ColumnarScratch.Write`, and every up-front
//     room check through `ColumnarScratch.Require`. A row past a column's end is refused with
//     `ColumnarScratchExhaustedException` -- never an IndexOutOfRange, never a silent "not parsed"
//     that would surface as NL103 for a program the analyzer accepted.
//   * Every scratch column is sized through `ColumnarScratch.Capacity` (the declaration estimate
//     below applies it), which multiplies the estimate by the parsing thread's GROWTH SCALE.
//   * The owner of a parse -- one source file's program-input build, one interpolation hole --
//     opens a growth scope, catches the exhaustion, doubles the scale and parses again from the
//     start. Because every column of the parse grows with the one scale, each retry makes progress,
//     and a parse that terminates always fits after finitely many doublings. An estimate that is
//     right the first time (the overwhelmingly common case) costs one comparison per write.

// A parse wrote, or asked for room for, a row past the end of a scratch column. Thrown only by
// `ColumnarScratch`; caught only by the owner of the parse, which grows the scale and parses again.
class ColumnarScratchExhaustedException: Exception {
    Capacity: int
    Row: int

    constructor(capacity: int, row: int): base("Columnar parse scratch exhausted: row " + row.ToString() + " of a column of " + capacity.ToString() + " rows.") {
        Capacity = capacity
        Row = row
    }
}

class ColumnarScratch {

    // The multiplier every scratch capacity on this thread is scaled by; 0 reads as 1. Thread-local
    // because the per-file parses run on parallel workers, each the owner of its own retries.
    [System.ThreadStatic]
    private static GrowthScale: int

    // The one checked write into a scratch column.
    static func Write<T>(column: T[], row: int, value: T) {
        if row < 0 || row >= column.Length {
            ColumnarScratch.Refuse(column.Length, row)
        }
        column[row] = value
    }

    // A kernel that writes a run of rows checks the run's room once, before its first write.
    static func Require<T>(column: T[], rows: int) {
        if rows > column.Length {
            ColumnarScratch.Refuse(column.Length, rows - 1)
        }
    }

    // A scratch column's capacity: the estimate, scaled by the current growth scale.
    static func Capacity(estimate: int): int {
        scale := ColumnarScratch.CurrentScale()
        if scale == 1 {
            return estimate
        }
        if estimate > Int32.MaxValue / scale {
            throw new InvalidOperationException("Columnar parse scratch cannot grow past " + Int32.MaxValue.ToString() + " rows (estimate " + estimate.ToString() + ", scale " + scale.ToString() + ").")
        }
        return estimate * scale
    }

    // An owner opens a scope before its first attempt, keeping the scale it must restore: an owner
    // nested in another one's attempt starts from, and returns, the enclosing scale.
    static func OpenGrowthScope(): int {
        return ColumnarScratch.CurrentScale()
    }

    // After an exhaustion the owner doubles the scale and parses again from the start.
    static func Grow() {
        scale := ColumnarScratch.CurrentScale()
        if scale > Int32.MaxValue / 2 {
            throw new InvalidOperationException("Columnar parse scratch scale cannot grow past " + scale.ToString() + ".")
        }
        ColumnarScratch.GrowthScale = scale * 2
    }

    static func CloseGrowthScope(openedScale: int) {
        ColumnarScratch.GrowthScale = openedScale
    }

    static func CurrentScale(): int {
        scale := ColumnarScratch.GrowthScale
        if scale < 1 {
            return 1
        }
        return scale
    }

    private static func Refuse(capacity: int, row: int) {
        if row < 0 {
            throw new InvalidOperationException("Columnar parse wrote a negative scratch row " + row.ToString() + ".")
        }
        throw new ColumnarScratchExhaustedException(capacity, row)
    }
}

// Where the declaration that begins at `start` ends: the index one past its last token, or `count`
// when that cannot be decided. The three bracket pairs are balanced from `start` on.
//   * A block body -- the first depth-0 `{` not preceded by a depth-0 `=>` -- ends at its matching
//     `}`. A signature's own parentheses, brackets, defaults and constraints sit at depth > 0 or
//     before the `{`.
//   * An expression body or a bodiless member ends where the next depth-0 `func` begins, or at the
//     `}` that closes the body enclosing it. No expression contains a depth-0 `func` (a local
//     function is a statement, inside a block), so the answer is never short; it may run over
//     fields and properties that follow, which only makes the window larger. A `func` still in the
//     declaration's HEAD -- before its first bracket or `=>`, as when `start` is the `private` of
//     `private func F()` -- is the declaration's own.
//   * An unbalanced closer before any of that is the enclosing body's end.
func ColumnarDeclarationTokenEnd(tokenKinds: int[], count: int, start: int): int {
    if start < 0 || start >= count {
        return count
    }

    depth := 0
    blockBody := false
    sawArrow := false
    inHead := true
    i := start
    while i < count {
        kind := tokenKinds[i]
        if ColumnarTokenKindFacts.IsOpeningBracketKind(kind) {
            if depth == 0 && kind == ColumnarTokenKindFacts.LeftBraceKind && !sawArrow {
                blockBody = true
            }
            depth = depth + 1
            inHead = false
        } else if ColumnarTokenKindFacts.IsClosingBracketKind(kind) {
            depth = depth - 1
            if depth < 0 {
                return i
            }
            if depth == 0 && blockBody {
                return i + 1
            }
        } else if depth == 0 {
            if kind == ColumnarTokenKindFacts.FuncKind && !inHead {
                return i
            }
            if kind == ColumnarTokenKindFacts.ArrowKind {
                sawArrow = true
                inHead = false
            }
        }
        i = i + 1
    }

    return count
}

// The scratch-column capacity for a kernel that parses the declaration beginning at `start`: four
// rows per token of its extent plus a constant, or the whole file's token count when that is
// smaller, scaled by the growth scale. An estimate (see the header), never a bound: the owner grows
// the scale when a parse exhausts it.
//   * The extent term keeps a file of many declarations linear: each pays for its own tokens.
//   * The whole-file term keeps a declaration that IS most of the file -- a type whose members are
//     the file -- from paying four times the file per column. It is short only for a small, dense
//     body (#444's nine reassignments in `main`), and one growth retry of that small file covers it;
//     dropping it instead made Compiler.Model's emit parse allocate 12% more on every build.
func ColumnarDeclarationScratchCapacity(tokenKinds: int[], count: int, start: int): int {
    if start < 0 || start >= count {
        return ColumnarScratch.Capacity(count + 1)
    }

    extent := ColumnarDeclarationTokenEnd(tokenKinds, count, start) - start
    windowed := 4 * (extent + 1) + 64
    if windowed > count + 1 {
        return ColumnarScratch.Capacity(count + 1)
    }
    return ColumnarScratch.Capacity(windowed)
}

// Scratch SHARED by consecutive parses of several declarations -- one struct's methods, parsed one
// after another into the same columns -- needs the largest one's capacity.
func ColumnarLargestDeclarationScratchCapacity(tokenKinds: int[], count: int, starts: int[], declarationCount: int): int {
    largest := 1
    i := 0
    while i < declarationCount {
        capacity := ColumnarDeclarationScratchCapacity(tokenKinds, count, starts[i])
        if capacity > largest {
            largest = capacity
        }
        i = i + 1
    }

    return largest
}

// Rows ACCUMULATED across several declarations -- every method's parameter types, end to end --
// need the sum of their capacities, and never more than `limit`. A declaration's parameters are
// among its own tokens, so the caller's limit -- the whole file's token count, scaled -- bounds the
// sum the rows can reach.
func ColumnarAccumulatedDeclarationScratchCapacity(tokenKinds: int[], count: int, starts: int[], declarationCount: int, limit: int): int {
    total := 1
    i := 0
    while i < declarationCount && total < limit {
        total = total + ColumnarDeclarationScratchCapacity(tokenKinds, count, starts[i])
        i = i + 1
    }

    if total < limit {
        return total
    }

    return limit
}
