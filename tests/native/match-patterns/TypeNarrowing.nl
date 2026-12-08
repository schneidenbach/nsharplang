namespace NSharpLang.MatchPatterns.Tests

// ISSUE #328: `value is T` with no binding narrows `value` to `T` where the test has proved true —
// the analyzer types the reads as `T`, so they must run as `T`.

func Shout(value: object): string {
    if value is string {
        return value.ToUpperInvariant()
    }
    return "?"
}

func LengthOf(value: object): int {
    if value is string {
        return value.Length
    }
    return -1
}

func Twice(value: object): int {
    if value is int {
        return value + value
    }
    return 0
}

func PetName(value: object): string {
    if value is Dog {
        return value.Name
    }
    return "?"
}

func IsAbc(value: object): bool {
    return value is string && value.ToUpperInvariant() == "ABC"
}

func ShoutAfterGuard(value: object): string {
    if !(value is string) {
        return "?"
    }
    return value.ToUpperInvariant()
}

func ShoutAfterElse(value: object): string {
    if value is string {
        print "text"
    } else {
        return "?"
    }
    return value.ToUpperInvariant()
}

func LengthOrZero(value: object): int {
    return (value is string) ? value.Length : 0
}

class NarrowedCall {
    static func Join(value: object): string {
        if !(value is string) {
            return "?"
        }
        return AppendMarker(value)
    }

    static func AppendMarker(value: object): string {
        return "!" + value
    }
}
