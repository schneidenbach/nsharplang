namespace NSharpLang.CensusParseShapes.Tests


// ISSUE #444 VARIANTS: the same overflow in every other body the emit-side parse reads -- a class
// method, a constructor and a property getter -- in a class that dominates its file.
class MemberBodies {
    Total: int

    constructor() {
        x := 0
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        Total = x
    }

    func Method(): int {
        x := 0
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        x = x + 1
        return x
    }

    Getter: int {
        get {
            x := 0
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            x = x + 1
            return x
        }
    }
}

test "issue 444: forty reassignments in a constructor, a method and a property getter run" {
    bodies := new MemberBodies()
    assert bodies.Total == 40
    assert bodies.Method() == 40
    assert bodies.Getter == 40
}
