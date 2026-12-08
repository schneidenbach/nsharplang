namespace NSharpLang.PrimitiveBinary.Tests

import System.Text.Json

import System.Collections.Generic

test "a flag is cleared with p & ~flag in a local, an assignment, a print operand and a parameter" {
    assert EnumOpClearInLocal() == EnumOpPerm.Write
    assert EnumOpClearByAssignment() == (EnumOpPerm.Read | EnumOpPerm.Exec)
    assert EnumOpClearAsText() == "Write"
    assert EnumOpClear(EnumOpPerm.Read | EnumOpPerm.Exec, EnumOpPerm.Exec) == EnumOpPerm.Read
}

test "two values of one enum order by their underlying values" {
    assert EnumOpOrdering() == "True True False True"
}

test "an enum adds and subtracts an integral value and keeps its type" {
    assert EnumOpNext(EnumOpColor.Red) == EnumOpColor.Green
    assert EnumOpPrevious(EnumOpColor.Blue) == EnumOpColor.Green
    assert EnumOpIntFirst(EnumOpColor.Green) == EnumOpColor.Blue
    assert EnumOpByteOperand(EnumOpColor.Red, (byte)2) == EnumOpColor.Blue
    assert (EnumOpColor.Green + 1).ToString() == "Blue"
}

test "the difference of two values of one enum is the underlying type" {
    assert EnumOpGap(EnumOpLevel.High, EnumOpLevel.Low) == 9
    assert EnumOpGap(EnumOpLevel.Low, EnumOpLevel.High) == -9
}

test "a referenced enum takes the same operators" {
    assert EnumOpExternal() == "True Wednesday 5"
}

test "a byte-backed enum's arithmetic wraps and overflows at byte width" {
    assert EnumOpByteBackedWrap() == 0
    assert EnumOpByteBackedChecked() == "overflow"
    assert EnumOpByteBackedDistance() == 241
}

test "a uint-backed enum orders unsigned and a long-backed enum computes in 64 bits" {
    assert EnumOpUIntBacked() == "True True 1610612736 536870913"
    assert EnumOpLongBacked() == "AbsorbRouterAlert 2550136838 -5"
}

test "enum operators lift over a nullable enum" {
    assert EnumOpLifted() == "Blue True True False"
}

test "an int-backed enum's checked addition overflows" {
    assert EnumOpCheckedInt() == "overflow"
}

test "enum operators lower in iterator and async bodies" {
    walked := new List<int>()
    for value in EnumOpWalk() {
        walked.Add(value)
    }
    assert walked.Count == 2
    assert walked[0] == 0
    assert walked[1] == 1
    assert EnumOpAsyncGap(EnumOpColor.Blue).Result == 2
    assert EnumOpAsyncAfter(EnumOpColor.Red).Result
}

test "a byte enum complement narrows before the surrounding comparison" {
    assert ~JsonValueKind.Undefined > JsonValueKind.Null
    assert checked(~JsonValueKind.Undefined) > JsonValueKind.Null
}
