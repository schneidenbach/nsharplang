namespace NSharpLang.PatternForeach.Tests

import System.Collections

func RetrofittedUnderTest(): RetrofittedSequences {
    return new RetrofittedSequences()
}

test "an unannotated MatchCollection loop variable reads Match members" {
    shapes := RetrofittedUnderTest()
    assert shapes.MatchValues("a1 b2") == "a1@0 b2@3"
    assert shapes.MatchValues("zz") == ""
    assert shapes.MissingWords(" alpha beta ", "alpha gamma beta delta") == "gamma;delta;"
}

test "a CaptureCollection loop variable reads Capture members" {
    assert RetrofittedUnderTest().CaptureLengths("ababc") == 4
}

test "a generator over a MatchCollection yields Match members" {
    total := 0
    for index in RetrofittedUnderTest().MatchIndexes("axbxx") {
        total = total * 10 + index
    }
    assert total == 134
}

test "an ArrayList still iterates as object and keeps each element's runtime type" {
    values := new ArrayList()
    values.Add("s")
    values.Add(3)
    assert RetrofittedUnderTest().ArrayListElementTypes(values) == "String Int32"
}
