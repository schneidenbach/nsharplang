namespace NSharpLang.StorageReadModifyWrite.Tests

test "??= on locals assigns only when the local holds no value" {
    assert CoalesceLocals(null, null) == "dflt 9"
    assert CoalesceLocals("have", 4) == "have 4"
}

test "??= on a field evaluates its right-hand side only while the field is empty" {
    cache := new LazyCache()
    assert cache.Get() == "loaded"
    assert cache.Get() == "loaded"
    assert cache.Loads == 1
}

test "??= reaches array elements and dictionary indexers" {
    assert CoalesceElements() == "filled kept x"
}

test "??= used as a value over int? is the int the storage ends up holding" {
    assert CoalesceValue(null) == 10
    assert CoalesceValue(1) == 2
}

test "a static property of a referenced type is assigned and combined" {
    assert SetAndReadExitCode(3) == 4
}

test "mixed-width integral operators and small-type unary operators promote like C#" {
    assert MixedWidthOperators() == "2 1099511627781 80 -5 -6 -3"
}

test "uint and ushort widen implicitly without sign-extension" {
    assert UnsignedWidening() == "4294967295 4294967295 4294967295 65535 4294967295 4294967295 4294967295 4294967295 65536"
}

test "async bodies store external static properties and promote operands before concatenation" {
    result := await ReadAfterAsyncStaticStoreAndPromotion(1, 5)
    assert result == "value=-4, code=7"
}
