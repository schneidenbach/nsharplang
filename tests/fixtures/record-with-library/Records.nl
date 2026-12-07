namespace NSharpLang.RecordWith.Library

// Records declared in a DIFFERENT project from the code that copies them with `with`: the copy
// and the writes are decided from this assembly's metadata, not from a source definition.
record Status {
    State: string
    Gate: string?
}

record Box<T> {
    Value: T
    Label: string
}

record Reading {
    Latitude: double?
    Name: string
    Count: int
}

record struct Pair {
    Left: int
    Right: int
}

// A record whose copied members are a camelCase FIELD and an `init`-only property.
record Slot {
    size: int
    init Label: string
}

// A referenced non-record class is the negative control for record-only `with`.
class Plain {
    Value: int
}

// A static member of this project that takes a record: a `with` written as its ARGUMENT is copied
// against the parameter type read from this assembly's metadata.
class Desk {
    static func Keep(status: Status, _note: string): Status => status
}
