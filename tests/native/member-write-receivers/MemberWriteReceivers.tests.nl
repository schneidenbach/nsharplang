namespace NSharpLang.MemberWriteReceivers.Tests

import System
import System.Collections.Generic

// ---- reference-typed receivers ------------------------------------------------------------------
test "a field write through a reference-typed array element changes the shared object" {
    d := new Dog()
    roster: Dog[] = [new Dog(), d]
    RenameFirst(roster, "max")
    assert roster[0].name == "max"
    assert roster[1].name == "rex"
}

test "a field write through a reference-typed call result changes the object the call returned" {
    d := new Dog()
    RenameThroughCall(d, "bo")
    assert d.name == "bo"
}

test "a field write through a list indexer result changes the element the list holds" {
    dogs := new List<Dog>()
    dogs.Add(new Dog())
    RenameThroughList(dogs, "lulu")
    assert dogs[0].name == "lulu"
}

test "parentheses around the receiver are transparent" {
    roster: Dog[] = [new Dog()]
    RenameThroughParens(roster, "paren")
    assert roster[0].name == "paren"
}

test "a property setter runs through both receiver shapes" {
    d := new Dog()
    roster: Dog[] = [d]
    NicknameFirst(roster, "maxie")
    assert d.Nickname == "maxie"
    NicknameThroughCall(d, "bobo")
    assert d.Nickname == "bobo"
}

test "compound and postfix writes read and write the same object" {
    d := new Dog()
    roster: Dog[] = [d]
    AgeUpFirst(roster, 10)
    assert d.age == 11
    BirthdayThroughCall(d)
    assert d.age == 12
}

test "a value-typed field of a reference-typed receiver is written in place" {
    d := new Dog()
    roster: Dog[] = [d]
    MoveSpotFirst(roster, 3)
    MoveSpotThroughCall(d, 4)
    assert d.spot.X == 3
    assert d.spot.Y == 4
}

// ---- value-typed array elements -----------------------------------------------------------------

test "a field write to a value-typed array element changes the array's own slot" {
    points := new Point[](3)
    SetX(points, 1, 7)
    assert points[1].X == 7
    assert points[0].X == 0
    assert points[2].X == 0
}

test "a copy taken before the write keeps the old value" {
    points := new Point[](2)
    before := points[1]
    SetX(points, 1, 9)
    assert before.X == 0
    assert points[1].X == 9
}

test "compound and postfix writes to a value-typed array element land in the slot" {
    points := new Point[](2)
    AddToY(points, 1, 5)
    StepY(points, 1)
    assert points[1].Y == 6
}

test "a nested value-typed field of an array element is written through both addresses" {
    segments := new Segment[](2)
    SetEndX(segments, 1, 9)
    assert segments[1].End.X == 9
    assert segments[1].Start.X == 0
    assert segments[0].End.X == 0
}

test "a ref argument reaches a value-typed array element's field and a call result's field" {
    points := new Point[](1)
    BumpX(points, 0)
    assert points[0].X == 100
    d := new Dog()
    BumpAgeThroughCall(d)
    assert d.age == 101
}

test "a ref argument to a reference-typed field passes the field's slot, not the object it holds" {
    d := new Dog()
    SwapName(d)
    assert d.name == "swapped:rex"
    roster: Dog[] = [d]
    SwapNameFirst(roster)
    assert d.name == "swapped:swapped:rex"
    SwapNameThroughCall(d)
    assert d.name == "swapped:swapped:swapped:rex"
}

// ---- evaluation order ---------------------------------------------------------------------------

test "an array element's index is evaluated before the assigned value" {
    trace := new Trace()
    points := new Point[](3)
    TracedElementWrite(trace, points, 2, 11)
    assert trace.Text() == "index,value"
    assert points[2].X == 11
}

test "a call receiver is evaluated before the assigned value" {
    trace := new Trace()
    d := new Dog()
    TracedCallWrite(trace, d, 3)
    assert trace.Text() == "receiver,value"
    assert d.age == 3
}

test "a compound write evaluates its call receiver exactly once" {
    trace := new Trace()
    d := new Dog()
    TracedCallCompound(trace, d, 4)
    assert trace.Text() == "receiver,value"
    assert d.age == 5
}

test "an out-of-range element index throws before the assigned value is evaluated" {
    trace := new Trace()
    points := new Point[](1)
    assert throws IndexOutOfRangeException {
        TracedElementWrite(trace, points, 5, 1)
    }
    assert trace.Text() == "index"
}

test "a null reference-typed element throws after the assigned value is evaluated, as in C#" {
    trace := new Trace()
    roster := new Dog[](1)
    assert throws NullReferenceException {
        TracedNullElementWrite(trace, roster, 1)
    }
    assert trace.Text() == "value"
}

// ---- receivers rooted at the instance's own fields ---------------------------------------------

test "an element of the instance's own array field is written through both spellings" {
    kennel := new Kennel()
    kennel.Rename(1, "bo")
    kennel.RenameExplicit(0, "max")
    assert kennel.NameAt(0) == "max"
    assert kennel.NameAt(1) == "bo"
}

test "a value-typed element of the instance's own array field is written in place" {
    kennel := new Kennel()
    kennel.Place(1, 40)
    kennel.Place(1, 2)
    assert kennel.SpotAt(1).X == 2
    assert kennel.SpotAt(1).Y == 42
}

test "a field write through an instance method's call result changes the returned object" {
    kennel := new Kennel()
    kennel.RenameFirstThroughCall("first")
    assert kennel.NameAt(0) == "first"
}

// ---- ROOTS THAT ARE THE CURRENT INSTANCE'S MEMBERS, AND CLOSED SOURCE GENERICS (#468) -------------
test "a member write through a bare field or property of this writes the shared object" {
    w := new Walker()
    assert w.Step() == "n40"
    assert w.Current.Depth == 40
}

test "a local that shadows the field takes the write, and the field is untouched" {
    w := new Walker()
    w.Step()
    assert w.Shadowed() == 40
}

test "a property and a field of a closed source generic are written outside and inside a generic body" {
    b := new GenericBox<int>()
    b.Value = 4
    b.count = 2
    assert b.Value + b.count == 6
    s := FillBox("x")
    assert s.Value == "x"
    assert s.count == 1
    assert FillBox(7).Value == 7
}

// ---- ROOTS AT `this` FOR VALUE-TYPED FIELDS, STATIC ROOTS AND PROPERTY HOPS (#468) ----------------
test "a value-typed field of this is written in place, bare and through this" {
    p := new Pen()
    p.MoveBare(4)
    p.MoveExplicit(9)
    assert p.pos.X == 4
    assert p.pos.Y == 9
}

test "this.name writes the field even when a local has the same name" {
    assert new Pen().ShadowedExplicit() == 203
}

test "a struct writes its own value-typed field's members in a constructor and a method" {
    f := new Frame(5)
    assert f.origin.X == 5
    assert f.origin.Y == 6
    assert f.Shift() == 15
}

test "a generic class writes its own value-typed field's members" {
    g := new GenericPen<string>("t")
    assert g.Move(3) == 9
    assert g.pos.Y == 6
}

test "a member write through a static field reaches the shared object" {
    Registry.SetBare(7)
    assert Registry.current.Depth == 7
    Registry.SetQualified(7)
    assert Registry.current.Depth == 8
}

test "a member write through a property hop or a nested closed generic reaches the object" {
    assert FillNested("x").Inner.Value == "x"
    assert FillNested(3).Inner.Value == 3
    assert WrapTwice(9).Value.Value == 9
}

test "a property setter on a generic struct writes the local it is called on" {
    assert FillValueBox(5).Value == 5
    assert FillValueBox("s").Value == "s"
}

test "an external type's property is set through a bare class field" {
    assert new Address().Configure() == "8080h"
}
