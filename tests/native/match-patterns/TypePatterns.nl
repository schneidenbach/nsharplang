namespace NSharpLang.MatchPatterns.Tests

// ISSUE #331: type patterns in a `match` arm over a wider scrutinee. `int x` over an `object` is
// the boxed-value test, `Dog d` the reference one, and a bare type name with no binding is a type
// test too — not a catch-all binding named `int`.

class Dog {
    Name: string
}

class Cat {
    Lives: int
}

interface Shape {
    func Area(): double
}

class Square: Shape {
    Side: double
    func Area(): double { return Side * Side }
}

class Circle: Shape {
    R: double
    func Area(): double { return 3.0 * R * R }
}

func DescribeValue(obj: object): string {
    return match obj {
        int x => $"Integer: {x}",
        string s => $"String: {s}",
        double d => $"Double: {d}",
        _ => "Unknown type"
    }
}

func DescribePet(obj: object): string {
    return match obj {
        Dog d => "dog " + d.Name,
        Cat c => $"cat {c.Lives}",
        _ => "other"
    }
}

func SizeOf(obj: object): string {
    return match obj {
        int i when i > 3 => $"big {i}",
        int i => $"small {i}",
        _ => "other"
    }
}

func KindOf(obj: object): string {
    return match obj {
        int => "int",
        string => "string",
        _ => "other"
    }
}

func IsSquare(shape: Shape): bool {
    return match shape {
        Square => true,
        _ => false
    }
}

func NotText(obj: object): string {
    return match obj {
        not string => "not text",
        _ => "text"
    }
}

func DescribeMaybe(obj: object?): string {
    return match obj {
        string s => "s:" + s,
        null => "null",
        _ => "other"
    }
}

// A `Nullable<T>` tested for its own `T` matches only a present value.
func PresentValue(n: int?): string {
    return match n {
        int v => $"present {v}",
        _ => "absent"
    }
}
