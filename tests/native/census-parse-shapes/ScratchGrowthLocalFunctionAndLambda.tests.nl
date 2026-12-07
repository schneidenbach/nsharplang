namespace NSharpLang.CensusParseShapes.Tests


import System

// ISSUE #444 VARIANTS: a local function body and a lambda block body, each dense, in a function that
// dominates its file.
func localAndLambda(): int {
    func local(): int {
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
        return x
    }
    f: Func<int> = () => {
        y := 0
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        y = y + 1
        return y
    }
    return local() * 100 + f()
}

test "issue 444: dense local-function and lambda bodies run" {
    assert localAndLambda() == 3030
}
