namespace NSharpLang.CensusParseShapes.Tests


// ISSUE #444: A DECLARATION THAT IS MOST OF ITS FILE WRITES MORE PARSE ROWS THAN THE FILE HAS TOKENS.
//
// `x = x + 1` is five tokens and six nodes, and the emit-side parse used to cap a declaration's node
// table at the file's token count plus one, so a file this function dominates overflowed the table
// and the build failed with NL103 `emit.internal-error` ("Index was outside the bounds of the
// array") after `nlc check` had passed. Each file in this project keeps ONE declaration dominant on
// purpose -- the shape only reproduces when the rest of the file is small -- and asserts the value
// the declaration computes when it runs.
func reassignedSixtyTimes(): int {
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

test "issue 444: sixty reassignments of one local in a top-level function run" {
    assert reassignedSixtyTimes() == 60
}
