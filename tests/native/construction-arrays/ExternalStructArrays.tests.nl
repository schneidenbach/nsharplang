namespace NSharpLang.ConstructionArrays.Tests

test "a decimal array literal, new decimal[n] and decimal[] locals hold their values" {
    assert DecimalLiteralLength() == 2
    assert DecimalNewArray() == 4.25m
    assert DecimalTypedLocals() == "1.5 9 4.0 4.0 2.5"
}

test "decimal[] parameters, params, fields, record members and jagged arrays work" {
    assert DecimalParams(1m, 2m, 3m) == 3
    assert DecimalMembers() == "7.5 2 5"
}

test "DateTime and TimeSpan arrays hold their values" {
    assert DateAndSpanArrays() == "2020 3 2021 1"
}
