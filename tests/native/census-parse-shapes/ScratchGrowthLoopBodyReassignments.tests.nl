namespace NSharpLang.CensusParseShapes.Tests


// ISSUE #444 VARIANT: the reassignments inside a `while` body, and a parameter copy reassigned.
func loopBodyReassignments(seed: int): int {
    x := seed
    i := 0
    while i < 2 {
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
        i = i + 1
    }
    return x
}

test "issue 444: thirty reassignments in a loop body that runs twice, from a parameter copy" {
    assert loopBodyReassignments(5) == 65
}
