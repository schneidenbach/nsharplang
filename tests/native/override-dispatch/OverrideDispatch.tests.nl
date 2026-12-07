namespace NSharpLang.OverrideDispatch.Tests

import System
import System.Collections.Generic

test "an override of Exception.Message is what a base-typed reference reads" {
    asBase: Exception = new AppError()
    assert asBase.Message == "overridden"
    assert asBase.StackTrace == "custom trace"
    assert asBase.ToString().Contains("overridden")
    assert new AppError().Message == "overridden"
}

test "a caught exception reports the overriding Message" {
    caught := ""
    try {
        throw new AppError()
    } catch ex: Exception {
        caught = ex.Message
    }

    assert caught == "overridden"
}

test "a block-bodied override getter replaces the slot too" {
    asBase: Exception = new BlockError()
    assert asBase.Message == "block body"
}

test "a project's virtual computed property dispatches to the override, sealed or not" {
    plain: Shape = new Shape()
    square: Shape = new Square()
    locked: Shape = new LockedSquare()
    assert plain.Name == "shape"
    assert square.Name == "square"
    assert locked.Name == "locked"
}

test "a computed getter overrides a virtual auto-property" {
    asBase: AutoBase = new ComputedDerived()
    assert asBase.Label == "computed-derived"
    assert new AutoBase().Label == "auto-base"
}

test "overridden ToString, Equals and GetHashCode are what object, interpolation and Dictionary use" {
    boxed: object = new Point(1, 2)
    assert boxed.ToString() == "(1, 2)"
    assert $"{boxed}" == "(1, 2)"
    assert boxed.Equals(new Point(1, 2))
    assert !boxed.Equals(new Point(2, 1))
    assert boxed.GetHashCode() == 33

    counts := new Dictionary<Point, int>()
    counts[new Point(1, 2)] = 1
    counts[new Point(1, 2)] = counts[new Point(1, 2)] + 1
    assert counts.Count == 1
    assert counts[new Point(1, 2)] == 2

    seen := new HashSet<object>()
    seen.Add(new Point(3, 4))
    assert seen.Contains(new Point(3, 4))
}
