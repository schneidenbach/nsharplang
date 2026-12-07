namespace NSharpLang.MatchPatterns.Tests

// ISSUE #332: positional patterns over tuples — literal, binding and discard elements, over a tuple
// local and over a tuple written in the `match` itself.

func Status(statusCode: int, hasBody: bool): string {
    return match (statusCode, hasBody) {
        (200, true) => "OK with body",
        (200, false) => "OK without body",
        (404, _) => "Not found",
        _ => "Other"
    }
}

func Where(point: (int, int)): string {
    return match point {
        (0, 0) => "origin",
        (x, 0) => $"on x at {x}",
        (0, y) => $"on y at {y}",
        _ => "elsewhere"
    }
}

func Pair(n: int, s: string): string {
    t := (n, s)
    return match t {
        (1, "a") => "one-a",
        (_, "a") => "some-a",
        _ => "other"
    }
}

func Flags(a: bool, b: bool): string {
    return match (a, b) {
        (true, true) => "both",
        (true, false) => "first",
        _ => "other"
    }
}

// The guard sees each element at its own type, so `x == y` compares two ints.
func Diagonal(p: (int, int)): string {
    return match p {
        (x, y) when x == y => $"diag {x}",
        (x, y) => $"sum {x + y}"
    }
}
