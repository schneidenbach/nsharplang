namespace NSharpLang.CensusParseShapes.Tests


// ISSUE #444 VARIANTS: the other reassignment spellings, a second local and a string local, each in a
// function that dominates its file.
func compoundReassignments(): string {
    x := 1
    y := 0
    s := ""
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x = x * 2
    x += 1
    x += 1
    x += 1
    x += 1
    x += 1
    x += 1
    x += 1
    x += 1
    x += 1
    x += 1
    x += 1
    x += 1
    y++
    y++
    y++
    y++
    y++
    y++
    y++
    y++
    y++
    y++
    y++
    y++
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    s = s + "a"
    return x.ToString() + "/" + y.ToString() + "/" + s
}

test "issue 444: multiply, compound-add, increment and string reassignments in one function run" {
    assert compoundReassignments() == "4108/12/aaaaaaaaaaaa"
}
