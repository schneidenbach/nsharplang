namespace NSharpLang.NullableConversions.Tests

import System

test "a nullable coalesce into a nullable typed local keeps the nullable result" {
    assert CoalesceLocal(null, 2.5) == 2.5
    assert CoalesceLocal(1.5, 2.5) == 1.5
    assert CoalesceLocal(null, null) == null
}

test "a nullable coalesce returned from a nullable function keeps the nullable result" {
    assert CoalesceReturn(null, 2.5) == 2.5
    assert CoalesceReturn(1.5, 2.5) == 1.5
    assert CoalesceReturn(null, null) == null
}

test "a chained nullable coalesce yields the first present operand" {
    assert CoalesceChain(null, null, 3) == 3
    assert CoalesceChain(null, 2, 3) == 2
    assert CoalesceChain(1, 2, 3) == 1
    assert CoalesceChain(null, null, null) == null
}

test "an expression-bodied coalesce over DateTime? operands" {
    moment := new DateTime(2024, 1, 2)
    other := new DateTime(2025, 3, 4)
    assert CoalesceBody(null, moment) == moment
    assert CoalesceBody(other, moment) == other
    assert CoalesceBody(null, null) == null
}

test "a nullable coalesce unwrapped by a further coalesce" {
    assert CoalesceToValue(null, null) == -1.0
    assert CoalesceToValue(null, 4.0) == 4.0
    assert CoalesceToValue(2.0, 4.0) == 2.0
}

test "a coalesce with a plain right operand still unwraps" {
    assert CoalesceUnwrapped(null) == 0.5
    assert CoalesceUnwrapped(9.0) == 9.0
}

test "an int widens to long and lifts into a long? typed local" {
    assert WidenLocal(5) == 5L
    assert WidenLocal(-7) == -7L
}

test "an int widens to long and lifts on return" {
    assert WidenReturn(2147483647) == 2147483647L
}

test "an int? widens to long? preserving presence" {
    assert WidenNullable(null) == null
    assert WidenNullable(8) == 8L
}

test "an int widens to long and lifts into a long? member" {
    assert WidenField(11) == 11L
}

test "a conditional with a null arm takes the DateTime? member type" {
    moment := new DateTime(2024, 1, 2)
    assert MakeStamped(true, moment).When == moment
    assert MakeStamped(false, moment).When == null
    assert MakeStampedInverted(true, moment).When == null
    assert MakeStampedInverted(false, moment).When == moment
}

test "a conditional with a null arm assigned to a DateTime? member" {
    moment := new DateTime(2024, 1, 2)
    assert StampedByAssignment(true, moment).When == moment
    assert StampedByAssignment(false, moment).When == null
}

test "a (string, int) tuple converts to (string?, int?) element by element" {
    result := LiftedTuple()
    assert result.Item1 == "a"
    assert result.Item2 == 1
}

test "a tuple literal of plain values builds a (string?, int?) tuple" {
    result := LiftedTupleLocal("x", 7)
    assert result.Item1 == "x"
    assert result.Item2 == 7
}

test "a with replaces a nullable reference member with null" {
    named := new Airport { Latitude: 1.5, Name: "x", Opened: null }
    cleared := ClearName(named)
    assert cleared.Name == null
    assert cleared.Latitude == 1.5
    assert named.Name == "x"
}

test "a with can set a member to the nullable coalesce of two nullable values" {
    absent := new Airport { Latitude: null, Name: "a", Opened: null }
    present := new Airport { Latitude: 1.5, Name: "b", Opened: null }
    assert FillLatitude(absent, present).Latitude == 1.5
    assert FillLatitude(present, absent).Latitude == 1.5
    assert FillLatitude(absent, absent).Latitude == null
    assert FillLatitude(absent, present).Name == "a"
}

test "a with can set a nullable member from a conditional with a null arm" {
    moment := new DateTime(2024, 1, 2)
    start := new Airport { Latitude: null, Name: "a", Opened: null }
    assert SetOpened(start, true, moment).Opened == moment
    assert SetOpened(start, false, moment).Opened == null
}

test "a with lifts a plain value into a nullable member" {
    start := new Airport { Latitude: null, Name: "a", Opened: null }
    assert SetLatitude(start, 4.0).Latitude == 4.0
    assert WidenLatitude(start, 3).Latitude == 3.0
}

test "a coalesce with a null right operand stays nullable" {
    assert CoalesceNullValue(null) == null
    assert CoalesceNullValue(5) == 5
    assert CoalesceNullReference(null) == null
    assert CoalesceNullReference("s") == "s"
}

test "a nullable left coalesces with a wider right operand to the wider type" {
    assert CoalesceWidenToRight(null, 9000000000L) == 9000000000L
    assert CoalesceWidenToRight(5, 9000000000L) == 5L
    assert CoalesceWidenToNullableRight(null, null) == null
    assert CoalesceWidenToNullableRight(null, 6L) == 6L
    assert CoalesceWidenToNullableRight(4, 6L) == 4L
    assert CoalesceNullableRightWidensToLeft(null, 6) == 6L
    assert CoalesceNullableRightWidensToLeft(4L, 6) == 4L
    assert CoalesceByteConstant(null) == 1
    assert CoalesceByteConstant(5) == 5
    assert CoalesceByteUnderscoredConstant(null) == 10
    assert CoalesceByteUnderscoredConstant(5) == 5
    assert CoalesceByteConstantWidens(null) == 256
    assert CoalesceByteConstantWidens(5) == 5
    assert CoalesceNullableToObject(null, "fallback").Equals("fallback")
    assert CoalesceNullableToObject(4, "fallback").Equals(4)
    assert CoalesceObjectToBoxedValue(null, 5).Equals(5)
    value := new object()
    assert Object.ReferenceEquals(CoalesceObjectToBoxedValue(value, 5), value)
    assert CoalesceRightWidens(null, 3) == 3L
    assert CoalesceRightWidens(8L, 3) == 8L
    assert CoalesceDoubleRight(null, 2) == 2.0
    assert CoalesceDoubleRight(1.5, 2) == 1.5
    assert CoalesceIntToDouble(null, 2.5) == 2.5
    assert CoalesceIntToDouble(7, 2.5) == 7.0
}

test "a reference coalesce converts whichever side is the derived one" {
    dog := new Dog()
    other := new Animal()
    assert Object.ReferenceEquals(CoalesceBaseDerived(null, dog), dog)
    assert Object.ReferenceEquals(CoalesceBaseDerived(other, dog), other)
    assert Object.ReferenceEquals(CoalesceDerivedBase(null, other), other)
    assert Object.ReferenceEquals(CoalesceDerivedBase(dog, other), dog)
}

test "widening under the nullable wrap covers char, int, short and long" {
    assert LiftChar('A') == 65
    assert LiftInt(3) == 3.0
    assert LiftShort(-2) == -2.0f
    assert LiftLong(9000000000L) == 9000000000.0
    assert LiftNullableInt(null) == null
    assert LiftNullableInt(4) == 4.0
    assert LiftConditional(true, -3) == -3.0f
    assert LiftConditional(false, 5) == null
}

test "a tuple converts element by element through null, widening and nesting" {
    withNull := TupleNullElement()
    assert withNull.Item1 == null
    assert withNull.Item2 == 1

    widened := TupleWidening()
    assert widened.Item1 == 7L
    assert widened.Item2 == "x"

    nested := TupleNested()
    assert nested.Item1.Item1 == 1
    assert nested.Item1.Item2 == "n"
    assert nested.Item2 == 2

    nestedWidened := TupleNestedWidened()
    assert nestedWidened.Item1.Item1 == 3L
    assert nestedWidened.Item1.Item2 == "m"
    assert nestedWidened.Item2 == 4

    lifted := TupleNullableWidened()
    assert lifted.Item1 == 5L
    assert lifted.Item2 == 6
}

test "a null match arm takes the reference type the other arms agree on" {
    assert ShadeName(Shade.Mid) == "mid"
    assert ShadeName(Shade.Dark) == null
    assert ShadeSwatch(Shade.Light) == null
    assert ShadeSwatch(Shade.Mid)?.Name == "m"
    assert ShadeSwatch(Shade.Dark) == null
}

test "a cast of null or default is the literal written as the cast's type" {
    a := (Swatch?)null
    b := (string?)null
    c := (int?)null
    d := (int)default
    assert a == null
    assert b == null
    assert !c.HasValue
    assert d == 0
}

test "null and int literals stored through a collection indexer take the element type" {
    names := new System.Collections.Generic.List<string?>()
    names.Add("x")
    names[0] = null
    assert names[0] == null
    longs := new System.Collections.Generic.List<long>()
    longs.Add(1)
    longs[0] = 5
    assert longs[0] == 5
    byKey := new System.Collections.Generic.Dictionary<string, Swatch?>()
    byKey["k"] = new Swatch("s")
    assert byKey["k"]?.Name == "s"
    byKey["k"] = null
    assert byKey["k"] == null
    counts := new System.Collections.Generic.Dictionary<int, int?>()
    counts[1] = null
    counts[2] = 3
    assert counts[1] == null
    assert counts[2] == 3
}

test "a cast of null or default in an async body is the literal written as the cast's type" {
    assert AsyncNullCast().Result == null
    assert AsyncDefaultCast().Result == 1
}

test "null and default stored through an indexer in an async body take the element type" {
    assert AsyncIndexerStores().Result == 0
}

test "a cast of null or default in an iterator body is the literal written as the cast's type" {
    steps := new System.Collections.Generic.List<int?>(NullableSteps())
    assert steps.Count == 3
    assert !steps[0].HasValue
    assert !steps[1].HasValue
    assert steps[2] == 4
    locals := new System.Collections.Generic.List<long>(CastLocals())
    assert locals.Count == 2
    assert locals[0] == 1L
    assert locals[1] == 0L
}

test "a match whose every arm is null takes the type of the position it is written to" {
    assert NothingFor(3) == null
    assert TypedLocalAllNull(1) == null
    assert TypedLocalAllNull(2) == null
}

test "a null arm and a null cast of a class-constrained type parameter are the null reference" {
    assert PickOrNull(1, "a") == "a"
    assert PickOrNull(2, "b") == null
    assert NullOf<string>() == null
}

test "a null cast to a class-constrained type parameter works in iterators and async functions" {
    values := new System.Collections.Generic.List<string?>(NullStep("value"))
    assert values.Count == 2
    assert values[0] == "value"
    assert values[1] == null
    assert NullLater<string>().Result == null
}

test "a tuple literal with a null element takes the key and argument element types" {
    assert TupleKeyLookups() == "True/5/False"
}
