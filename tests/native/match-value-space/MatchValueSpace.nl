namespace NSharpLang.MatchValueSpace.Tests

// A `match` WITHOUT A WILDCARD IS EXHAUSTIVE WHEN ITS UNGUARDED ARMS COVER THE SCRUTINEE'S WHOLE
// VALUE SPACE (GitHub #305). Each function below has no `_` arm and must compile; a gap in any of
// them is NL501 at build time rather than "No matching case in match expression" at run time.

enum Light { Red, Amber, Green }

func bracket(age: int): string {
    return match age {
        < 13 => "child",
        < 20 => "teen",
        < 65 => "adult",
        >= 65 => "senior"
    }
}

func flag(value: bool): int {
    return match value {
        true => 1,
        false => 0
    }
}

func sign(n: int): string {
    return match n {
        < 0 => "neg",
        0 => "zero",
        > 0 => "pos"
    }
}

func zeroOrNot(n: int): string {
    return match n {
        not 0 => "nz",
        0 => "z"
    }
}

func smallOrLarge(n: long): string {
    return match n {
        <= 100L => "small",
        > 100L => "large"
    }
}

func letterClass(c: char): string {
    return match c {
        < 'a' => "before",
        >= 'a' and <= 'z' => "lower",
        > 'z' => "after"
    }
}

func next(light: Light): Light {
    return match light {
        Light.Red => Light.Green,
        Light.Green => Light.Amber,
        Light.Amber => Light.Red
    }
}

func guardedThenTotal(n: int): string {
    return match n {
        x when x > 100 => "big",
        < 0 => "neg",
        >= 0 => "nonneg"
    }
}
