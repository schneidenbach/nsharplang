namespace NSharpLang.MatchPatterns.Tests

// ISSUE #335: the payload of a union case read through an `is` binding.

union Figure {
    Round { r: int }
    Box { w: int }
}

union Maybe<T> {
    Some { value: T }
    Nothing
}

func Radius(s: Figure): int {
    if s is Figure.Round c {
        return c.r
    }
    return 0
}

func Width(s: Figure): string {
    if s is Figure.Box b {
        w := b.w
        return $"w={w}"
    }
    return "not a box"
}

func Unwrap(m: Maybe<int>): int {
    if m is Maybe.Some some {
        return some.value
    }
    return -1
}

// A bare `is` on a case narrows the name to the case, so its payload reads directly.
func NarrowedRadius(s: Figure): int {
    if s is Figure.Round {
        return s.r
    }
    return 0
}
