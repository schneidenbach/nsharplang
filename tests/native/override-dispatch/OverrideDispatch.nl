namespace NSharpLang.OverrideDispatch.Tests

import System

// AN `override` MEMBER REPLACES THE INHERITED SLOT, SO A CALLER THAT ONLY KNOWS THE BASE TYPE STILL
// REACHES IT. A computed `override` property used to be emitted as a fresh non-virtual getter beside
// the base one (GitHub #400), and every logger, `catch` handler and `ToString()` that read
// `Exception.Message` saw the base text. The `object` slots are the same story for GitHub #302.

class AppError: Exception {
    constructor(): base("base message") {
    }

    override Message: string => "overridden"

    override StackTrace: string? => "custom trace"
}

class BlockError: Exception {
    constructor(): base("base message") {
    }

    override Message: string {
        get {
            return "block body"
        }
    }
}

class Shape {
    virtual Name: string => "shape"
}

class Square: Shape {
    override Name: string => "square"
}

class LockedSquare: Square {
    sealed override Name: string => "locked"
}

class AutoBase {
    virtual Label: string = "auto-base"
}

class ComputedDerived: AutoBase {
    override Label: string => "computed-derived"
}

class Point {
    X: int
    Y: int

    constructor(x: int, y: int) {
        X = x
        Y = y
    }

    override func ToString(): string => "(" + X.ToString() + ", " + Y.ToString() + ")"

    override func Equals(other: object?): bool {
        if other is Point {
            that := other as Point
            return that != null && that.X == X && that.Y == Y
        }

        return false
    }

    override func GetHashCode(): int => X * 31 + Y
}
