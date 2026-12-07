namespace NSharpLang.MatchPatterns.Tests

// ISSUE #333: the `null` arm over a nullable reference, `object?` and a `Nullable<T>`.

func DescribeText(value: string?): string {
    return match value {
        null => "No value",
        _ => "Has value"
    }
}

func DescribeObject(value: object?): string {
    return match value {
        null => "No value",
        _ => "Has value"
    }
}

func DescribeNumber(x: int?): string {
    return match x {
        null => "none",
        _ => "some"
    }
}

// The binding arm after `null` holds the present VALUE, an `int`.
func NextNumber(x: int?): string {
    return match x {
        null => "none",
        v => $"next {v + 1}"
    }
}

func NotNull(value: string?): string {
    return match value {
        not null => "present",
        _ => "absent"
    }
}

func DescribeNullableLiteral(value: int?): string {
    return match value {
        null => "none",
        1 => "one",
        _ => "other"
    }
}
