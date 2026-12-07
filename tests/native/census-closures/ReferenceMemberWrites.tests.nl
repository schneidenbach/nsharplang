namespace NSharpLang.CensusClosures.Tests

test "a lambda passed to a framework call captures a reference whose member the body writes" {
    outcome := new Outcome()
    (new Worker()).Run(outcome)
    assert outcome.Text == "done 500"
}

test "a member written after the capture is seen through the captured reference" {
    assert ReadAfterMemberWrite(new Outcome()) == "written"
}

test "a captured with expression keeps the record and its replacement bindings distinct" {
    assert CopyCapturedRecord() == "original|copy"
}
