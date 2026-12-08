---
sidebar_label: Types
title: Types
---

# Types in N#

This guide covers the type system in N#, including classes, structs, records, discriminated unions, duck interfaces, and enums.

## Table of Contents

- [Basic Types](#basic-types)
- [Numeric Operators](#numeric-operators)
- [Arrays](#arrays)
- [Classes](#classes)
- [Structs](#structs)
- [Records](#records)
- [Anonymous Objects](#anonymous-objects)
- [Discriminated Unions](#discriminated-unions)
- [Duck Interfaces](#duck-interfaces)
- [Enums](#enums)
- [Interfaces](#interfaces)
- [Generics](#generics)
- [Using .NET Generic Types](#using-net-generic-types)
- [Nullable Types](#nullable-types)
- [Type Aliases](#type-aliases)
- [Newtypes (Branded Types)](#newtypes-branded-types)

## Basic Types

N# uses .NET's type system:

```n#
// Primitives
x: int = 42
y: long = 1000000
z: double = 3.14
w: decimal = 19.99
flag: bool = true
letter: char = 'A'

// String
name: string = "Alice"
message: string? = null  // Nullable string

// Arrays
numbers: int[] = [1, 2, 3, 4, 5]
names: string[] = ["Alice", "Bob", "Charlie"]
```

## Numeric Operators

### Unsuffixed integer literal types

An unsuffixed nonnegative integer literal takes the first integral type that can hold its value:
`int`, `uint`, `long`, then `ulong`. For example, `4294967295` is a `uint` and `5000000000` is a
`long`. The compiler then applies the ordinary implicit or constant conversion rules at the use site,
so this is valid:

```n#
mask: long = 4294967295
```

A suffix fixes the literal's type, as in `4294967295L` or `4294967295UL`.

Unary minus has two C# boundary cases. When an integer token with the corresponding magnitude
immediately follows `-`, `-2147483648` is an `int` with the value `int.MinValue`, and
`-9223372036854775808` is a `long` with the value `long.MinValue`. The long minimum may also be
written with an `L` suffix. The same rule applies to radix spellings such as `-0x80000000`. The
positive magnitudes by themselves still follow the first-fitting rule: `2147483648` is `uint`, and
`9223372036854775808` is `ulong`.

### Binary numeric promotion

An arithmetic, bitwise or comparison operator runs in ONE type, and which one is decided by the two
operands rather than by what the result is assigned to. Everything narrower than `int` promotes to
`int`, so `byteValue + byteValue` is an `int`; the wider types promote to the wider of the pair.

Exactly two pairs have no common type at all: `decimal` with a floating-point type, and `ulong` with
a signed integral type. No single type holds every value of either pair, so there is nothing to
compute in:

```n#
func Refused(mask: ulong, flags: int): ulong {
    return mask & flags          // NL202 — cast the signed side: mask & (ulong)flags
}
```

### Integer constants adopt the type they are written against

A CONSTANT is not subject to that refusal. An integer constant whose value fits the other operand's
type converts to it, so the ordinary bit-manipulation idioms need no ceremony:

```n#
func Masked(value: ulong): ulong {
    return value & 0xFF          // the constant is a ulong here
}

func Compared(value: ulong): bool {
    return value > 5 && value != 0
}
```

The rule is the value's, not the position's: the constant may be written on either side, in any of
`&`, `|`, `^`, the arithmetic operators, the comparisons and the compound assignments, and in any
spelling (`255`, `0xFF`, `0b1111_1111`). A **suffixed** literal carries its own type and adopts
nothing — `mask & 1L` is still a `ulong` against a `long` — and a **negative** constant adopts only a
signed target.

A non-constant operand is refused, and that is the same rule read from the other side: the compiler
cannot know a variable's value, so the conversion has to be written.

The same rule applies at an **argument**, including an argument to a referenced assembly's method,
and it applies before the overload is chosen rather than after — a candidate whose parameter takes
the constant is a candidate:

```n#
import System.Collections.Concurrent
import System.Collections.Generic
import System.IO

func Track(roots: ConcurrentDictionary<string, byte>, root: string): bool {
    return roots.TryAdd(root, 0)      // TValue is `byte`; the constant converts
}

func Note(levels: Dictionary<string, byte>) {
    levels.Add("warning", 200)
}

func Pad(stream: Stream) {
    stream.WriteByte(0)
}
```

A constant does **not** decide a generic method's type arguments — `T` is bound by the standard rules
or not at all — and an overload that takes the constant's own type still wins on identity, so `f(0)`
prefers an `int` parameter to a `byte` one. Between a `byte` parameter and a `long` one, the more
specific `byte` wins, exactly as in C#.

### Shifts

`<<` and `>>` are the one binary pair whose operands are not symmetric. The **count** on the right is
always an `int`, whatever the expression is being written into, and the **result** is the promoted
type of the left operand alone:

```n#
func SetBit(words: ulong[], index: int) {
    words[index >> 6] = words[index >> 6] | (1UL << (index & 63))
}
```

`index & 63` here is an `int` because it is a shift count, not a `ulong` because the assignment
target is one. A `>>` over an unsigned left operand is the unsigned shift — the high bit zero-fills
— and over a signed one it keeps the sign.

NEITHER operand takes the surrounding target, so a suffixless literal on the left of a shift is an
`int` like any other: `value: ulong = 1 << 40` is an `int` shift, and writing it into a `ulong`
reports a type mismatch rather than silently truncating. Write the suffix — `1UL << 40` — when the
shift is meant to run in 64 bits.

### Compound assignment, `++` and `--`

Every binary operator above has a compound form: `+= -= *= /= %= &= |= ^= <<= >>=`, plus `??=`.
`x op= y` computes `x op y` with the ordinary promotion rules and stores the result back, following
C#'s two rules:

- if the result converts implicitly to `x`'s type, it is stored as is (`total += 1` on a `long`,
  `ratio += count` on a `double` with an `int` count);
- otherwise, for a built-in numeric operator, the result is converted back explicitly when `y`
  itself converts to `x`'s type — or when the operator is a shift. `b += 1` on a `byte` is
  `b = (byte)(b + 1)` and wraps at 255; `b += n` with an `int` variable `n` is still refused,
  because `n` does not convert to `byte`.

`++` and `--` work on every numeric type (the integral types, `char`, `float`, `double` and
`decimal`) and on enums, and wrap in the operand's own type: `b++` on a `byte` holding 255 gives 0.
Both forms, and `??=`, work on any assignable location — a local, a parameter (including `ref`), a
field or property (instance or static, including a referenced assembly's, such as
`Environment.ExitCode += 1`), an array element and an indexer. The receiver and the index are
evaluated once:

```n#
import System
import System.Collections.Generic

func Bump(counts: int[], hits: Dictionary<string, int>, key: string, slot: Func<int>) {
    counts[slot()]++            // slot() runs once
    hits[key] += 2
    counts[0] <<= 3
}
```

`+=` and `-=` on a delegate combine and remove handlers, and `+=` on a `string` appends any value,
exactly as `+` does: `label += count` is `label = label + count`.

`x ??= y` stores `y` only when `x` is null, and as an expression its value is the non-null result:
for a `string?` target and a `string` value it is a `string`.

### Numeric casts

A written cast `(T)value` between numeric types converts exactly as the same C# cast does. The
source's own signedness counts, not only the target's: a `uint` widens to `long` by zero extension,
a `uint` or `ulong` becomes a `float` or `double` as an unsigned value, and a `double` converts to
`ulong` as an unsigned magnitude.

```n#
u: uint = 4294967295
print (long)u                 // 4294967295
print (double)u               // 4294967295
big: ulong = 18446744073709551615
print (double)big             // 1.8446744073709552E+19
print (ulong)9.3e18           // 9300000000000000000
```

The same holds wherever the cast is written, an interpolation hole included: `$"{(double)u}"`
prints `4294967295`.

Outside `checked`, a narrowing cast keeps the low bits (`(int)4000000000u` is `-294967296`), as in
C#. Inside `checked(...)`, a cast whose target cannot hold the value throws `OverflowException`
instead — `checked((int)4000000000u)`, `checked((uint)-1)` and `checked((int)1e10)` all throw —
while a cast that always fits (`checked((long)u)`) never does.

## Arrays

An array is written `T[]`, indexed from zero, and sized by `.Length`. A literal `[a, b, c]` builds
one; `new T[](n)` builds an empty one of a given size.

```n#
names: string[] = ["Alice", "Bob"]
empty := new int[](3)
first := names[0]
```

Arrays can also hold supported CLR structs, such as `Guid`:

```n#
import System

ids: Guid[] = [Guid.NewGuid(), Guid.Empty]
```

### Array covariance

An array of a reference type IS an array of any type its elements convert to by a reference
conversion — `string[]` is an `object[]`, and `Dog[]` is an `Animal[]`. This holds in every position:
a return value, an argument, an assignment, a `yield` value and an element of another array.

```n#
func Count(values: object[]): int => values.Length

func Names(): object[] {
    names: string[] = ["Alice", "Bob"]
    return names            // string[] -> object[]
}
```

Two rules come with it, and both are the CLR's:

- **Only reference elements.** `int[]` is not an `object[]`. The conversion is a no-op — one array
  object viewed two ways — and a value-typed element would have to be boxed into a different
  representation, which would mean copying the array. Boxing, numeric widening and your own
  `implicit` conversion operators are likewise never carried across an array: `Celsius[]` is not a
  `Fahrenheit[]` however many conversions connect the two element types.
- **Stores through the wider view are checked at run time.** Because the two names refer to the same
  object, writing through the wider one can violate the narrower one. The CLR checks every such
  store and throws `ArrayTypeMismatchException`:

```n#
names: string[] = ["Alice"]
view: object[] = names
view[0] = "Bob"            // fine — still a string
view[0] = 42               // throws ArrayTypeMismatchException
```

Reads through the wider view never throw, and covariance composes: `string[][]` is an `object[][]`.

**Nullability is covariant the same way, and in one direction.** A reference nullable annotation is
not a CLR type — `string?` and `string` are one runtime type — so a `T[]` IS a `T?[]`, the view costs
nothing, and every element read out of it is honestly typed `T?`. This is what lets an `object[]`
reach a parameter declared `object?[]?`, such as `MethodInfo.Invoke`'s second one:

```n#
names: string[] = ["Alice"]
view: string?[] = names    // string[] -> string?[]
```

The reverse is refused: a `T?[]` may already hold a null, so reading it back as a `T[]` would promise
something the array does not have. Writing `null` through the widened view is the one hazard the rule
accepts — it is the same one the element-type covariance above accepts, and C# accepts it too (with a
warning).

### Target-typed array literals

When the surrounding code names an element type, each element of a literal converts to it — boxing a
value type, widening a reference, and accepting `null` — and the literal's type is the target's,
whatever the elements happen to be:

```n#
mixed: object[] = ["a", 1, ["b", "c"], null]
```

Targets include an annotated local or field, a return value, an argument (a `params` array
included), a `yield` value, and an element of an enclosing literal that is itself a literal. A target
that may itself be null is still a target, so `object?[]?` names `object?` as its element type the
same way `object[]` names `object`.

A literal written as an argument is measured against every candidate of an **overload set** before
one is chosen, element by element, and the candidate that takes it is the one whose element type fits
best:

```n#
class Sink {
    static func Accept(values: int[]): string => "ints"
    static func Accept(values: object[]): string => "objects"
}

Sink.Accept([1, 2, 3])     // "ints"   — an exact element type wins
Sink.Accept(["a", "b"])    // "objects" — `string` reaches `object` and reaches `int` not at all
method.Invoke(null, [args])  // object?[]? — the literal takes the parameter's element type
```

A referenced assembly's parameter is a target like any other, and its element type reaches the
literal's **elements**, so an integer constant adopts it there too:

```n#
import System
import System.Security.Cryptography
import System.Text

func Decoded(): string => Encoding.UTF8.GetString([72, 105], 0, 2)   // a byte[]

func Edges(): string => Convert.ToBase64String([0, 255])             // both ends of `byte`

func Block(sha: SHA256, output: byte[]): int {
    return sha.TransformBlock([0], 0, 1, output, 0)
}
```

Every element has to convert: `[0, 300]` is not a `byte[]`, because 300 is not a `byte`.

Where no target exists, the FIRST element decides the element type and every later one must fit it:

```n#
inferred := [1, 2, 3]      // int[]
bad := [1, "a"]            // NL202: elements must be the same type
```

## Classes

### Basic Class Declaration

```n#
class Person {
    FirstName: string
    LastName: string
    Age: int

    constructor(firstName: string, lastName: string, age: int) {
        FirstName = firstName
        LastName = lastName
        Age = age
    }

    func getFullName(): string {
        return $"{FirstName} {LastName}"
    }
}
```

### A type name is declared once per namespace

A type is identified by its namespace, its name and its type-parameter count, and a namespace spans
every file that declares it. Two files of `namespace Reporting` that both declare a `Widget` — with
any of the type keywords — is [NL339](./errors/NL339.md), reported at the later declaration and
naming the first; a use of `Widget` in a third file resolves to the first declaration rather than
reporting it missing, so the one report points at the declarations. `Box` and `Box<T>` are two types
and may live in two files, and the same two declarations in two different namespaces are two types.

### Primary Constructors

```n#
class Person(firstName: string, lastName: string, age: int) {
    FirstName: string = firstName
    LastName: string = lastName
    Age: int = age

    func getFullName(): string => $"{FirstName} {LastName}"
}
```

### Properties

```n#
class Product {
    // Auto-property
    Name: string

    // Auto-property with initializer
    Price: decimal = 0.0

    // Expression-bodied property
    DisplayName: string => $"{Name} (${Price})"

    // A camelCase member is a field: the storage behind the full property below
    stock: int

    // Full property with getter and setter
    Stock: int {
        get { return stock }
        set {
            if value < 0 {
                throw new ArgumentException("Stock cannot be negative")
            }
            stock = value
        }
    }
}
```

### Fields and properties

N# has one spelling for a value member — `Name: T`, with or without `= initializer` — and the CLR has
two shapes it can take. N# picks the shape for you, by one rule: **the members other code is meant to
see are properties, and a type's own storage is a field.**

A bare member is an **auto-property** — exactly C#'s `public T Name { get; set; }` — when all of these
hold:

- it is declared in a **`class` or `record`** (not a `struct`, `record struct` or union case);
- it is an **instance** member (not `static`);
- it is not **`readonly`** or **`const`**, which are field words;
- it is **exported**: PascalCase with no visibility word, or written `public`, `protected` or
  `internal`.

Everything else is a **field**: a camelCase member or a `private` one, a `static` member, a `readonly`
or `const` member, and every member of a struct.

```n#
class Order {
    Id: int                        // property: public int Id { get; set; }
    Customer: string = ""          // property, initialized in every constructor
    protected Notes: string = ""   // property, protected accessors
    lines: List<string> = []       // field: the type's own storage
    private Total: decimal = 0.0   // field: written private
    static Count: int = 0          // field: static state
    readonly Created: DateTime = DateTime.UtcNow   // field: initonly
}

struct Point {
    X: double                      // field: struct members are storage
    Y: double
}
```

**Why it matters.** EF Core maps properties, System.Text.Json serializes properties, and ASP.NET model
binding binds properties — none of them see a field by default. A `DbContext` written
`People: DbSet<Person>`, a DTO written `Name: string`, and a `[FromBody]` request record all work
because those members are properties:

```n#
import Microsoft.EntityFrameworkCore

class AppDb: DbContext {
    People: DbSet<Person>          // a property, so EF Core populates it
}

record CreatePerson(Name: string, Age: int)   // positional members are properties too
```

A primary constructor's parameter declares a member of its own name, and that member follows the same
rule: `record Person(Name: string)` declares the property `Name`, while `class Service(logger:
ILogger)` keeps the camelCase capture `logger` a field.

**The emitted shape is C#'s.** The property row carries the member's attributes, its nullability and
its tuple element names; the storage is a `<Name>k__BackingField` stamped `[CompilerGenerated]` and
`[DebuggerBrowsable(Never)]`, and both accessors are `[CompilerGenerated]`. Reflection shows the
property and no public field:

```n#
typeof(Order).GetProperty("Customer")   // the property
typeof(Order).GetField("Customer")      // null
```

Code in the **same assembly** reads and writes the backing field directly — the instruction a JIT
makes of a trivial accessor once it inlines it — so an auto-property costs nothing over a field in
your own hot paths. (That is why the backing field is `internal` rather than C#'s `private`: nothing
outside the assembly can name it either way.) Code in another assembly goes through the accessors.
The one exception is a `virtual`, `abstract` or `override` member, below.

**Attributes.** An attribute written on an auto-property goes on the **property** when its
`[AttributeUsage]` allows properties — where serializers, ORMs and validators read it — and on the
**backing field** when it allows only fields, as C#'s `[field: NonSerialized]` does. An attribute that
allows neither is [NL933](./errors/NL933.md).

**A property is a value, not storage.** Two rules follow, and both are C#'s:

- `ref` and `out` cannot name a property. `Interlocked.Increment(ref Count)` on an auto-property is an
  error that says so; keep state you pass by reference in a camelCase, `private` or `static` member.
- Reading a struct-typed property yields a **copy**. `holder.Position.X = 1` is
  [NL322](./errors/NL322.md), and a method call that mutates the struct (`holder.Counter.Bump()`)
  mutates the copy. Keep a mutable struct you want to change in place in a camelCase field.

Compound assignment and `++`/`--` work on properties as they do on fields: `order.Id += 1` reads
through the getter and stores through the setter, evaluating `order` once.

`init Name: T` is always a property (`{ get; init; }`, see below), and a member with an explicit
accessor block or `=> expression` is always a property.

#### `virtual`, `abstract` and `override` auto-properties

Because an exported bare member of a class is an auto-property, it can take part in inheritance the
way C#'s can. Each word gives the C# shape:

| N# | C# |
|----|----|
| `virtual Name: T` | `public virtual T Name { get; set; }` |
| `abstract Name: T` | `public abstract T Name { get; set; }` |
| `override Name: T` | `public override T Name { get; set; }` |
| `sealed override Name: T` | `public sealed override T Name { get; set; }` |

The case this exists for is **EF Core's lazy-loading proxies**, which generate a subclass of your
entity at run time and override each navigation property to load it on first read. They require
every navigation to be virtual:

```n#
import System.Collections.Generic
import Microsoft.EntityFrameworkCore

class Author {
    Id: int
    Name: string = ""
    virtual Books: ICollection<Book> = new List<Book>()
}

class Book {
    Id: int
    Title: string = ""
    virtual Author: Author?          // loaded on first read through the proxy
}

class Library: DbContext {
    Authors: DbSet<Author>
    Books: DbSet<Book>

    protected override func OnConfiguring(options: DbContextOptionsBuilder) {
        options.UseLazyLoadingProxies().UseSqlite("Data Source=library.db")
    }
}
```

The same works between your own classes:

```n#
class Gauge {
    virtual Label: string = "gauge"

    func Describe(): string => "[" + Label + "]"   // dispatches: an override's value is read
}

class LoudGauge: Gauge {
    override Label: string = "LOUD"
}

abstract class Shape {
    abstract Name: string                          // a slot, no storage
    func Show(): string => "shape " + Name
}

class Square: Shape {
    override Name: string = "square"
}
```

What changes when a member is a slot:

- **Every access dispatches, including your own.** An override replaces both accessors, so the
  declaring type's methods, closures, `+=`, `++`, object initializers and `with` all go through
  them — `new LoudGauge().Describe()` is `"[LOUD]"`. That is the price C# pays for a virtual
  property too: a virtual call where a plain auto-property is a direct field access.
- **An initializer stores the backing field**, as C#'s does: it runs before the base constructor,
  so it never calls a setter an override has replaced on an object that is not constructed yet.
- **An override owns its own storage**, exactly like C#'s overriding `{ get; set; }`.
  `base.Label` reads the base's.
- **An abstract member has no storage**, so it takes no initializer, and only an abstract class may
  declare one. A concrete class that inherits it must override it ([NL324](./errors/NL324.md)).
- **`override` needs a base property with a setter.** A bare member overrides both accessors, so a
  get-only base (`Exception.Message`) cannot be overridden this way. Override its getter with a
  computed member instead — `override Message: string => "…"` — and every reader that sees the value
  as an `Exception` (a `catch`, a logger, `ToString()`) gets the override.
- **An override keeps the property's type.** `override Name: int => 3` over `virtual Name: string`
  is a type mismatch ([NL202](./errors/NL202.md), C#'s CS1715): the CLR would bind it as a separate
  property, and every read through the base type would still return the base value. Only a nullable
  reference annotation (`string` over `string?`) may differ.
- **A getter-only override of an `abstract` get/set property is refused** ([NL324](./errors/NL324.md)):
  the abstract setter would have no body. Override both accessors, or keep the class abstract.
- **An `override` with no accessibility word takes the slot's**, as a method override does: a
  `protected virtual` member's override is `protected`.
- **A `record` may declare `virtual` members.** No N# type derives from a record, but its CLR type is
  not sealed, so a runtime proxy can override them; equality and `with` keep working.

Only an auto-property has slots. A member that is a **field** — camelCase or `private`, `static`,
`readonly`, `const`, a struct's or record struct's — and an `init` member (whose declaring type
writes its storage directly) cannot carry the words: [NL311](./errors/NL311.md) says which rule made
the member storage and what to change.

### Init-only Properties

Mark a member `init` to make it settable while the object is being created and immutable
afterwards.

```n#
class Configuration {
    init AppName: string
    init Version: string
}

// Usage
config := new Configuration {
    AppName: "MyApp",
    Version: "1.0"
}

config.AppName = "NewName"      // ERROR NL343: it can only be set while the object is being created
```

An `init` member is a **property**, not a field: the CLR's only way to say "settable while the
object is being created" is a setter whose return type carries
`modreq(System.Runtime.CompilerServices.IsExternalInit)`, and a field has no setter to put it on.
The storage behind it is a private `[CompilerGenerated]` backing field, exactly as C# emits for
`public string AppName { get; init; }` — so a C# caller of your assembly is held to the same rule by
its own compiler, and a C# `init` property you consume is held to it here.

The two places an `init` member may be written are the object initializer that creates the value and
a **constructor** of the declaring type or of a type derived from it:

```n#
class Seeded {
    init Name: string

    constructor(seed: string) {
        Name = seed             // a constructor writes it
    }
}
```

The same rule applies through generics and assembly boundaries. A closed generic initializer such as
`new Box<string> { Value: "ready" }` calls the marked setter, and a derived constructor may assign an
inherited `init` member declared by a referenced `Box<T>`. The emitted call preserves the setter's
`IsExternalInit` required modifier, so the CLR binds it to the same method the declaration exposes.
The same behavior applies in an `async` function, including when initialized values remain live across
an `await`.

`init` may also be written in front of an explicit accessor pair, which puts the same marker on the
declared setter:

```n#
class Declared {
    storage: string = ""

    init Managed: string {
        get { return storage }
        set { storage = value }
    }
}
```

`static init` is refused (NL311): `init` is a promise about an object being created, and a static
member belongs to the type.

### Required Properties

Mark a member `required` and every creation of the type must set it.

```n#
class User {
    required Id: string
    required Name: string
    Email: string?  // Optional
}

// Must initialize required members
user := new User {
    Id: "u-1",
    Name: "Alice"
}

other := new User { Id: "u-2" }   // ERROR NL344: 'Name' is required and this creation never sets it
```

`required` keeps the member it was written as — a field or a property — and adds the metadata that
records the demand: `[RequiredMember]` on the member and on the type, and
`[CompilerFeatureRequired("RequiredMembers")]` on every constructor. A C# caller sees the same
demand (CS9035), and a C# type's `required` members are demanded of N# creations.

A constructor may promise to set them itself with `[SetsRequiredMembers]`, which is the one way a
creation that names nothing is still legal:

```n#
import System.Diagnostics.CodeAnalysis

class Preset {
    required Kind: string

    [SetsRequiredMembers]
    constructor(kind: string) {
        Kind = kind
    }
}

preset := new Preset("fast")
```

The two words combine — `required init Name: string` demands the creation set it and refuses every
later write — and a `required` member declared by a base type is demanded of a derived type's
creations. `static required` is refused (NL311) for the reason `static init` is.

### Members in any order

A type's members may be written in whatever order reads best — a field beside the method that uses
it, a property between two methods, an event after the code that raises it. Declaration order is
preserved where it is observable (a `[StructLayout(LayoutKind.Sequential)]` struct lays its fields
out in the order you wrote them), and means nothing where it is not:

```n#
class Counter {
    Seed: int = 3

    func Bump(): int {
        Steps = Steps + 1
        return Seed + Steps
    }

    Steps: int = 0                  // a field after the method that uses it
    Label: string => "counter"      // ...and a property after both
}
```

### Inheritance

```n#
class Animal {
    Name: string

    constructor(name: string) {
        Name = name
    }

    virtual func makeSound(): string {
        return "..."
    }
}

class Dog : Animal {
    constructor(name: string) : base(name) {
    }

    override func makeSound(): string {
        return "Woof!"
    }
}
```

`override` is what replaces the inherited slot. A method with the same name and parameters but no
`override` — most often `func ToString(): string` or `func Equals(other: object?): bool` — declares a
**second** method beside the inherited one: string interpolation, a `Dictionary` key and any call
through the base type or `object` still reach the original. N# warns about that with
[NL354](./errors/NL354.md).

### A base from a referenced assembly

The `:` clause may name a type the CLR already holds. It states a fact about your type: a `Names`
IS a `List<string>`, so every member `List<string>` declares is a member `Names` has, with the
base's type arguments already substituted.

```n#
class Names: List<string> {
    // The inherited members are in scope without a receiver, exactly as your own are.
    func Summary(): string {
        return Count.ToString() + " names"
    }
}

func use() {
    names := new Names()
    names.Add("alpha")           // Add(string), not Add(T)
    names[0] = "beta"            // the base's indexer
    print names.Count.ToString() // the base's property
    print names.Exists(name => name.Length == 4).ToString()
    lengths := names.ConvertAll(name => name.Length)   // TOutput is int, from the lambda

    sequence: IEnumerable<string> = names   // the base's interfaces are yours too
    for name in sequence {
        print name
    }
}
```

Everything a member access can name is reached this way: properties, fields, methods (including
overloads, methods taking a lambda, and generic methods), indexers, events, and static members read
through the derived type. `base.Member` reaches the base's own implementation non-virtually;
`this.Member` and the bare name dispatch virtually. The chain is followed as written, so
`class Deeper: Names` reaches `List<string>`'s members through `Names` as well.

A bare call and a `this.` call bind the same way: the base's type arguments decide the result type,
which arguments are accepted, and what a lambda's parameters are. A generic link in the chain passes
its own arguments along, and a `?` written on a type argument is part of the answer:

```n#
class Mid<U>: List<U> {
}

class Words: Mid<string> {
    func First(): string => ToArray()[0]                 // string: Mid<string> makes List<U> a List<string>
    func Lengths(): List<int> => ConvertAll(w => w.Length) // `w` is a string
    func Position(word: string): int => IndexOf(word)    // IndexOf(5) is NL402, as this.IndexOf(5) is
}

class MaybeWords: List<string?> {
    func First(): string? => ToArray()[0]                // string?, not string
}
```

`: base(...)` chains to the external base's constructor, chosen by the arguments you wrote:

```n#
class TaggedError: Exception {
    Tag: string

    constructor(tag: string, message: string): base(message) {
        Tag = tag
    }

    override func ToString(): string {
        return Tag + ":" + Message      // an inherited member, named without a receiver
    }
}
```

A `protected` member of an external base is in scope too, which is what makes the extension points
of types like `Collection<T>` usable. Every spelling reaches it, and so does every kind of member —
a method, a property, or a field, at any result type:

```n#
class Bag: Collection<string> {
    func Replace(index: int, item: string) {
        this.SetItem(index, item)      // protected virtual method, through `this`
        SetItem(index, item)           // ...the same call with no receiver written
        base.ClearItems()              // ...and non-virtually, through `base`
    }

    func Held(): int {
        return this.Items.Count        // protected property, typed IList<string>
    }
}

class Writer: StringWriter {
    func TerminatorLength(): int {
        return CoreNewLine.Length      // protected FIELD, typed char[]
    }
}
```

The rule is C#'s (§7.5.4) — the receiver has to be your type or one derived from it, and `base.` is
always allowed inside the deriving type. `private` members of a referenced base are never in reach,
and neither are its `internal` and `private protected` ones **unless that assembly has made your
project a friend** — see [Reaching a reference's internals](#reaching-a-references-internals) below.

### Reaching a reference's internals

A referenced assembly can name yours in an `InternalsVisibleTo` attribute:

```csharp
// in the referenced project, for example MyLibrary.csproj
[assembly: InternalsVisibleTo("MyLibrary.Tests")]
```

When it does, a project whose `project.yml` `name:` is `MyLibrary.Tests` sees that assembly the way
its own code does: its `internal` types are types you can spell, and the `internal` members of its
public types are members you can reach. Nothing about the call changes — the compiler emits the same
instruction it emits for a public member, and the CLR re-checks the grant when it loads your
assembly.

```n#
namespace MyLibrary.Tests

import MyLibrary.Internals

func Reads(): int {
    state := new InternalCounter(7)   // an `internal` type of the granting reference
    return state.Reading()            // ...and an `internal` member of a public one
}
```

The grant is matched on your assembly's **whole simple name**, without regard to case. A strong-name
key after a comma (`"MyLibrary.Tests, PublicKey=0024..."`) is not part of the comparison. A name
that merely resembles the granted one — `MyLibrary.Tests.Unit`, `MyLibrary.Test` — is not a friend,
and an `internal` type of an assembly that granted nobody (or granted a different name) stays
[NL301](./errors/NL301.md) or [NL201](./errors/NL201.md) exactly as before.

The **spelling does not change the rule**. A fully qualified internal name
(`My.Library.Internals.InternalCounter`) is refused with the same `NL201` the bare name gets when
no grant names your project, and accepted in exactly the same places when one does.

### Making another assembly your friend

An N# project writes its own grants in `project.yml`:

```yaml
name: MyLibrary
version: 1.0.0
outputType: library

internalsVisibleTo:
  - MyLibrary.Tests
```

Each entry becomes an `[assembly: InternalsVisibleTo("…")]` row on the assembly you build — the
same metadata a C# project produces — so a project named `MyLibrary.Tests` reads it through the
rule above. The entry is an assembly **display name**, so a strong-name key after a comma is
written through unchanged; the comparison still uses only the simple name in front of it. An entry
that names no assembly is a project-file error, and repeating the same simple name writes one row,
not two.

**What a grant exposes out of an N# assembly is exactly what that assembly did not export.** The
casing rule reaches CLR metadata, so a camelCase name is `internal` there and a friend grant is what
lifts it. Measured on an emitted assembly:

| N# declaration | CLR accessibility emitted |
| --- | --- |
| `class Ledger` (PascalCase) | `public` |
| `class ledger` (camelCase) | `assembly` — another assembly cannot name it without a grant |
| a NESTED type, by its own casing | `NestedPublic` / `NestedPrivate` — narrower than a top-level one |
| `func Exported()` (PascalCase) | `public` |
| `func unexported()` (camelCase) | `assembly` |
| an `enum`, `struct`, `record` or `union`, by its own casing | `public` / `assembly` |
| a field, whatever its casing | `public` |
| an auto-property (`Name: T` in a class or record) | its accessors by the method rule: `public`, or the written word |

So an `internalsVisibleTo:` grant admits a library's **camelCase types, functions and methods**. A
FIELD is still emitted `public`, so a grant exposes nothing extra at one — reaching a camelCase field
from another namespace is refused by the compiler's package rule, which every assembly enforces and
which a friend grant does not lift. (See [Fields and properties](#fields-and-properties) for which
bare members are fields.) Write the grant when a consumer needs the unexported surface (a
test project is the usual case); a consumer that only needs exported names never needs one.

Those `protected virtual` members are extension points, so you may **override** them, and the same
three levels are the ones you may take the slot of:

```n#
class ObservedBag: Collection<string> {
    Replacements: int = 0

    override func SetItem(index: int, item: string) {
        Replacements = Replacements + 1
        base.SetItem(index, item)
    }
}
```

**An `override` takes the accessibility of the member it overrides** when you write no accessibility
word of your own. `SetItem` above is PascalCase, which would otherwise export it — but the slot
belongs to the type that opened it, and replacing a member is not a decision to publish it, so the
override is emitted `protected` like the base member. Write a word and it is honoured:
`protected override func SetItem(...)` says the same thing out loud, and `public override func
SetItem(...)` deliberately widens, which the CLR permits (only NARROWING an override is refused).

The base may also be a generic closed over a type **you** are declaring:

```n#
class Item {
    Title: string = ""
}

class Catalogue: Collection<Item> {
    func Size(): int {
        return this.Count
    }
}
```

### Abstract Classes

```n#
abstract class Shape {
    abstract func getArea(): double
    abstract func getPerimeter(): double

    func describe() {
        Console.WriteLine($"Area: {getArea()}, Perimeter: {getPerimeter()}")
    }
}

class Circle : Shape {
    Radius: double

    constructor(radius: double) {
        Radius = radius
    }

    override func getArea(): double {
        return Math.PI * Radius * Radius
    }

    override func getPerimeter(): double {
        return 2 * Math.PI * Radius
    }
}
```

### Static Members

```n#
class MathHelper {
    static Pi: double = 3.14159

    static func square(x: double): double {
        return x * x
    }
}

// Usage
result := MathHelper.square(5)
pi := MathHelper.Pi
```

**A receiver that names a type is a static receiver, however you spell it.** The type's own name, its
namespace-qualified name, and a constructed generic head all reach the same static member, so a call
you would otherwise have to `import` for can be written out in full:

```n#
func WriteInto(path: string?) {
    System.IO.Directory.CreateDirectory(must path)          // a namespace-qualified receiver
    System.Console.WriteLine(System.String.Concat("wrote ", path))
}

func EmptyInts(): int[] {
    return System.Linq.Enumerable.ToArray<int>(System.Linq.Enumerable.Empty<int>())
}
```

The qualified spelling is a type NAME, not a value, so nothing about the receiver is loaded — and
nothing about the argument changes either. A `must` unwrap is a null assert, not a conversion: it
produces its operand's type (a `T?` value produces `T`), and that type is what chooses the overload,
so `System.Math.Max(must count, 3)` picks `Max(int, int)` exactly as the imported spelling does.

### Field initializers

A field initializer is an ordinary expression — a literal, a call, a construction, an operator
chain, anything the language admits — and it is evaluated where its kind of field is initialized.

```n#
import System.Collections.Generic
import System.Runtime.CompilerServices

class Registry {
    // Static: evaluated once, in textual order, inside the type's initializer.
    static readonly HotPath: MethodImplOptions = MethodImplOptions.AggressiveInlining | MethodImplOptions.AggressiveOptimization
    static readonly Limit: int = int.MaxValue
    static readonly Names: List<string> = new List<string>()
    static readonly Seed: int = Make(4)

    // Instance: evaluated at the start of every constructor.
    readonly Scale: int = 3 + 4
    readonly Label: string = "a" + "b"

    static func Make(value: int): int => value * 2
}
```

**Static field initializers** run once, in the order they are written, inside a synthesized type
initializer, before the first access to any of the type's static fields. An initializer may call the
type's own static methods and read a static field declared *earlier*; a static field declared *later*
still holds its default when an earlier initializer reads it, which is the same rule C# applies.
A `const` field is different: its value is metadata on the field itself, so it must be a compile-time
constant and it never runs as code. On a generic type, static storage belongs to the instantiation —
`Cache<int>` and `Cache<string>` each get their own fields and their own initializer run.

Every emitted class and struct carries the CLR `beforefieldinit` flag, exactly as a C# type with no
declared static constructor does: the runtime may run the type initializer at any point before the
first static-field access rather than exactly at it.

**Instance field initializers** run at the very start of *every* constructor that reaches the base
constructor — before the base constructor call, and before the constructor body. A constructor that
chains to another constructor of the same type (`: this(...)`) does not re-run them; the constructor
it delegates to already did. Because the object does not exist yet at that point, an initializer may
not name any part of the instance: `this`, `base`, and bare instance fields, methods and properties
of the declaring type are all [NL328](./errors/NL328.md). Assign such a field in a constructor
instead, or make what it needs `static`.

A `readonly` field with an initializer is `initonly` in metadata and assignable only from its
initializer or a constructor. A write to a member of a struct stored in a `readonly` field follows
the same rule. If the field holds a reference, the referenced object's members can still be changed.

**A struct's instance field initializers need a constructor.** A `struct` value can be produced
without running one — `default(Point)`, an array element, an uninitialized field — so the
initializers run for the values built through a constructor and the CLR zero stands for the rest. A
struct that declares no constructor at all (primary or written) would therefore never run its
initializers, and that shape is [NL329](./errors/NL329.md).

```n#
struct Point {
    X: double = 1.0

    constructor(x: double) {
        X = x
    }
}
// new Point(3.0).X is 3.0; new Point() is not a thing; default(Point).X is 0.0
```

Static field initializers on a struct are unaffected and behave exactly as a class's do.

### Literal constant fields

Classes can expose CLR literal fields with the `const` member modifier:

```n#
class Limits {
    public const SchemaVersion: int = 2
    public const MaxItems: int = 65536
}
```

The supported constant-field form currently requires an `int` field initialized with a non-negative,
unsuffixed integer literal from `0` through `2147483647`. It emits a static literal CLR field with
the declared source visibility and a metadata constant value, and the field cannot be assigned
after declaration. Other field types, suffixed or negative literals, and computed initializers are
rejected until their constant metadata contract is supported.

## Structs

Structs are value types:

```n#
struct Point {
    X: double
    Y: double

    constructor(x: double, y: double) {
        X = x
        Y = y
    }

    func distanceFrom(other: Point): double {
        dx := X - other.X
        dy := Y - other.Y
        return Math.Sqrt(dx * dx + dy * dy)
    }
}

// Usage
p1 := new Point(0, 0)
p2 := new Point(3, 4)
distance := p1.distanceFrom(p2)  // 5.0
```

### A struct method may write its own fields

A struct's method receives `this` as a pointer to the RECEIVER'S OWN storage whenever the receiver
has storage — a local, a parameter, an array element, a static field, or a field of any of those,
however deep the chain — so a field it assigns is the caller's:

```n#
struct Counter {
    value: int

    func Bump(): bool {
        value = value + 1
        return value < 3
    }
}

counter := new Counter()
counter.Bump()
counter.Bump()
print counter.value       // 2 — the caller's own variable moved

counters := [new Counter(), new Counter()]
counters[0].Bump()
print counters[0].value   // 1 — the array's own element moved
i := 0
counters[i++].Bump()      // the index is evaluated once, then the element is called
print counters[0].value   // 2

class Scoreboard {
    static home: Counter
    away: Counter
}
Scoreboard.home.Bump()
print Scoreboard.home.value   // 1 — the static field moved
board := new Scoreboard()
board.away.Bump()
print board.away.value        // 1 — the instance's field moved
```

A receiver with no storage of its own — the result of a call, a literal, a property read, a
`List<T>` indexer — is a temporary, and mutating it changes only that temporary. A `readonly` field
(static or instance) is not a variable outside its initializer, so a method called on it runs on a
copy too. That is the same rule C# applies, and it is the reason to bind such a value to a name before
calling a method that mutates it:

```n#
counterList := new List<Counter>()
counterList.Add(new Counter())
counterList[0].Bump()
print counterList[0].value   // 0 — the indexer returned a copy

first := counterList[0]
first.Bump()
counterList[0] = first       // write the changed copy back
```

Value semantics still apply everywhere else: passing a struct copies it, so a method that bumps a
struct PARAMETER moves that frame's copy and not the caller's variable.

### Writing a struct's members

An object initializer fills a struct's fields, settable properties and `init` members, and a member
assignment — `=` or a compound operator — writes the variable's own storage, whether the struct is
declared in this project or arrives from a referenced assembly or package:

```n#
counter := new Counter { Value: 10 }   // Counter may live in another project
counter.Value = 12
counter.Value += 3                     // 15
holder.Inner.Value = 7                 // a struct field of a struct variable: the same storage
```

`new T { ... }` over a struct starts from its public parameterless constructor when it declares one
and from the zeroed value otherwise; over a class, from the constructor callable with no arguments,
including one whose parameters are all optional. That is C#'s rule, so a type means the same thing
on either side of an assembly boundary. The initialized value can be passed directly as a call
argument, returned, or used inside another initializer:

```n#
func Sum(point: Point): double {
    return point.X + point.Y
}

func Origin(): Point {
    return new Point { X: 0.0, Y: 0.0 }
}

sum := Sum(new Point { X: 1.0, Y: 2.0 })
```

The same expression form works for a struct from a CLR library:

```n#
import System.Text.Json

doc := JsonDocument.Parse("{}", new JsonDocumentOptions { AllowTrailingCommas: true })
```

### Readonly Structs

```n#
readonly struct Vector3 {
    X: double
    Y: double
    Z: double

    constructor(x: double, y: double, z: double) {
        X = x
        Y = y
        Z = z
    }
}
```

## Records

Records are immutable reference types:

```n#
record Person {
    FirstName: string
    LastName: string
    Age: int
}

// Usage
person := new Person {
    FirstName: "Alice",
    LastName: "Smith",
    Age: 30
}

// With expressions (create modified copy)
older := person with { Age: 31 }
```

Records compare by value. `==` and `!=` call the record's `Equals`, so two records with the same
member values are equal even when they are different objects, and `null` compares equal only to
`null`. A record and an instance of a record derived from it are never `==`, in either order, even
when every member they share is equal. A record prints its type name and its public members, in
declaration order, the way C# does:

```n#
alice := new Person { FirstName: "Alice", LastName: "Smith", Age: 30 }
twin := new Person { FirstName: "Alice", LastName: "Smith", Age: 30 }
print alice == twin   // True
print alice           // Person { FirstName = Alice, LastName = Smith, Age = 30 }
```

The printed members are the public fields and readable properties, the base record's first.
Declaring your own parameterless `ToString()`, `==` or `!=` replaces the generated one. A record that declares its
own `Equals(other: R?)` is compared by that method: `==` and `!=` call it, and so does
`Equals(object)`, which is what `List.Contains` and dictionary keys use.

```n#
record Version {
    Major: int
    Label: string

    func Equals(other: Version?): bool => other != null && other.Major == Major
    override func GetHashCode(): int => Major
}

print new Version { Major: 1, Label: "a" } == new Version { Major: 1, Label: "b" }   // True
```

A generic record class does not yet get a member-wise `Equals`, so its `==` compares references,
just as its `Equals` does.

A `with` member is written like an object-initializer member, so `null`, a plain value for a `T?`
member, `a ?? b` over nullable values and `flag ? v : null` are all valid replacements. `with` also
works on a record declared in another N# project (a `project:` dependency), including a closed generic
N# record: a reference record is copied through its public `<Clone>$` method, while a record struct is
copied by value. A reference record may inherit from another reference record; an ordinary class and a
record class cannot inherit from each other. The named members are written through public setters
(including `init` setters) or public fields. A class without a public `<Clone>$` method gets a positioned NL202 diagnostic such as
`'Plain' is not a record: it has no '<Clone>$' copy method for 'with' to call`.
The repository has no C#-compiled record fixture, so C# record interoperability has not been verified.

### Record Structs

```n#
record struct Point {
    X: double
    Y: double
}

// Value semantics with record features
p1 := new Point { X: 1, Y: 2 }
p2 := p1 with { X: 3 }
```

### Positional Records

```n#
record Person(string FirstName, string LastName, int Age)

// Usage
person := new Person("Alice", "Smith", 30)
Console.WriteLine(person.FirstName)  // "Alice"

// Deconstruction goes through a `Deconstruct` method. N# does not synthesize one for a record, so
// declare it when callers should be able to unpack the value:
//
//   func Deconstruct(out firstName: string, out lastName: string, out age: int) {
//       firstName = FirstName
//       lastName = LastName
//       age = Age
//   }
//
//   (first, last, age) := person
```

## Anonymous Objects

An anonymous object is a value whose type is described by its properties instead of by a name.
Write `new` followed by `Name: value` pairs, and N# gives the object one read-only property per
pair, typed by the value:

```n#
func main() {
    person := new { Name: "Alice", Age: 30 }
    print person.Name           // Alice
    print person.Age + 1        // 31
    print person                // { Name = Alice, Age = 30 }
}
```

They are for values that only need a shape for a moment: a LINQ projection, a payload for a
serializer, a group key, a row of a quick report. When a shape is passed between functions or
stored in a field, declare a [record](#records) instead, because an anonymous type has no name to
write in a signature.

### Reading properties

Every property is typed by its value, and the compiler checks every read. A misspelled name is
[NL303](./errors/NL303.md) with a suggestion, hover shows `property Name: string`, and
go-to-definition lands on the name inside the `new { ... }`:

```n#
func main() {
    order := new { Id: 42, Lines: ["tea", "cake"], Customer: new { Name: "Bea" } }
    print order.Lines.Length          // 2
    print order.Customer.Name         // Bea
}
```

### Anonymous objects are read-only

The properties are fixed when the object is created. Assigning one is
[NL309](./errors/NL309.md). To change a value, make a copy with `with`, which keeps every other
property:

```n#
func main() {
    alice := new { Name: "Alice", Age: 30 }
    older := alice with { Age: 31 }
    print older                 // { Name = Alice, Age = 31 }
    print alice                 // { Name = Alice, Age = 30 }
}
```

### Equality, hashing and `ToString`

Anonymous objects compare by value, so they work as dictionary keys, with `Distinct`, `Contains`
and `GroupBy`, and in tests. Two objects are equal when every property is equal:

```n#
import System.Linq

func main() {
    a := new { Name: "Alice", Age: 30 }
    b := new { Name: "Alice", Age: 30 }
    print a.Equals(b)                               // True
    print a.GetHashCode() == b.GetHashCode()        // True
    print [a, b, new { Name: "Bob", Age: 4 }].Distinct().Count()   // 2
    print a == b                                    // False: `==` compares references
}
```

`==` on two anonymous objects compares references, as it does in C#. Use `Equals` to compare
values.

`ToString()` lists the properties in written order: `{ Name = Alice, Age = 30 }`, the same text
C# prints. `print person` and `$"{person}"` show it too, and an object with no properties,
`new { }`, prints `{ }`.

### When two anonymous objects have the same type

Two anonymous objects have the same type when they list the same property names, in the same
order, with the same property types. That is what lets them share an array, the two arms of a
conditional, or a type parameter:

```n#
func main() {
    people := [new { Name: "Alice" }, new { Name: "Bob" }]
    for person in people {
        print person.Name
    }

    adult := true
    label := adult ? new { Text: "adult" } : new { Text: "minor" }
    print label.Text
}
```

`new { Age: 30, Name: "Alice" }` is a different type from `new { Name: "Alice", Age: 30 }`,
and so is `new { Name: "Alice", Age: 30.5 }`.

### Passing anonymous objects around

An anonymous object can go anywhere an `object` or a type parameter can, and a generic call infers
the anonymous type, so nothing is lost:

```n#
import Newtonsoft.Json

func Echo<T>(value: T): T {
    return value
}

func main() {
    person := new { Name: "Alice", Age: 30 }
    same := Echo(person)
    print same.Name                                 // Alice
    print JsonConvert.SerializeObject(person)       // {"Name":"Alice","Age":30}
}
```

LINQ projections are the most common use. The element type flows through every later operator:

```n#
import System.Linq

func main() {
    words := ["apple", "avocado", "banana"]
    counts := words.GroupBy(w => w[0]).Select(g => new { Letter: g.Key, Count: g.Count() })
    for item in counts {
        print $"{item.Letter}: {item.Count}"        // a: 2, then b: 1
    }
}
```

Property patterns read anonymous objects too:

```n#
func Describe(age: int): string {
    person := new { Name: "Bea", Age: age }
    return match person {
        { Age: 30, Name: n } => n + " is thirty",
        _ => "someone else"
    }
}
```

### What a property value can be

A property takes its type from its value, so the value must have one. `null`, a lambda, a bare
function name and a call that returns nothing have no type of their own, and each is
[NL203](./errors/NL203.md). Give the value a type first:

```n#
func main() {
    nickname: string? = null
    person := new { Name: "Alice", Nickname: nickname }
    print person.Nickname ?? "(none)"
}
```

Each name can appear once. A repeated name is [NL306](./errors/NL306.md).

### `new { ... }` always creates an anonymous object

The braces alone never mean "the type this slot wants". To create a declared type, name it:

```n#
class Point {
    X: int
}

func main() {
    p := new Point { X: 1 }     // a Point
    q := new { X: 1 }           // an anonymous object with an X property
    print p.X + q.X
}
```

Writing `p: Point = new { X: 1 }` is [NL202](./errors/NL202.md), and the hint suggests
`new Point { ... }`.

### How anonymous objects compile

N# emits anonymous types the way C# does, so .NET libraries see the same shape. Each ordered list
of property names becomes one sealed, internal, generic class (`<>f__AnonymousType0<...>`), with
one read-only property per name over a read-only field and a constructor that takes every property.
Each creation closes that class over its value types, which is how a property can hold a value of a
type parameter. `Equals`, `GetHashCode` and `ToString` are overridden as described above, and the
type is marked `[CompilerGenerated]` with a `[DebuggerDisplay]` so debuggers show
`{ Name = Alice, Age = 30 }`. Serializers and other reflection-based libraries read the public
getters.

Current limits: a generator (`func*`) body cannot create an anonymous object yet, and neither can an
`IQueryable` query, because N# does not compile lambdas to expression trees yet. Both decline at
build time with [NL103](./errors/NL103.md). The browser playground does not run anonymous objects.

## Discriminated Unions

Unions are N#'s most powerful feature - they provide type-safe alternatives:

### Basic Union

```n#
union Result<T> {
    Success { value: T }
    Failure { error: string }
}

// Usage
func divide(a: double, b: double): Result<double> {
    if b == 0 {
        return new Result.Failure<double> { error: "Division by zero" }
    }
    return new Result.Success<double> { value: a / b }
}
```

### Generic union cases in typed positions

A generic union case can omit its type arguments when the surrounding expression supplies a closed
union type. This works for call and constructor arguments, returns, and collection elements:

```n#
func process(result: Result<int>): int {
    return match result {
        Result.Success { value } => value,
        Result.Failure { error } => -1
    }
}

func read(): int {
    return process(new Result.Success { value: 42 })
}
```

The expected type must name the same union and its closed type arguments. A case explicitly
constructed as a different instantiation, such as `new Result.Success<long> { value: 42L }`, is a
type mismatch when passed to a `Result<int>` parameter. When no surrounding type provides the
generic arguments, write them after the case name, as in `new Result.Success<double> { value: 1.5 }`.

### Pattern Matching with Unions

```n#
result := divide(10, 2)

message := match result {
    Result.Success { value: v } => $"Result: {v}",
    Result.Failure { error: e } => $"Error: {e}"
}
```

### Union with Multiple Fields

```n#
union HttpResponse {
    Ok { body: string, statusCode: int }
    Error { message: string, code: int }
    Redirect { url: string, permanent: bool }
}

func handleResponse(response: HttpResponse) {
    match response {
        HttpResponse.Ok { body, statusCode } => {
            Console.WriteLine($"Success ({statusCode}): {body}")
        },
        HttpResponse.Error { message, code } => {
            Console.WriteLine($"Error {code}: {message}")
        },
        HttpResponse.Redirect { url, permanent } => {
            redirectType := if permanent { "permanent" } else { "temporary" }
            Console.WriteLine($"Redirect ({redirectType}): {url}")
        }
    }
}
```

### Option Type

```n#
union Option<T> {
    Some { value: T }
    None { }
}

func findUser(id: int): Option<User> {
    user := database.Find(id)
    if user == null {
        return new Option.None
    }
    return new Option.Some<User> { value: user }
}
```

### CLR Shape of Unions

N# unions emit CLR class hierarchies. Case payload members follow N#'s naming
conventions — PascalCase exports a public CLR field, camelCase stays
assembly-internal — so name payloads PascalCase for public CLR surfaces:

```n#
union Result<T> {
    Success { Value: T }
    Failure { Error: string }
}
```

The emitted shape is an abstract union base with sealed case types and public fields for exported payload members.
Union payloads stay fields even though a class's exported members are properties (see
[Fields and properties](#fields-and-properties)): a case is a pattern-matched value whose payload the
case constructor sets, not an object a serializer or ORM fills in.

## Duck Interfaces

Duck interfaces provide structural typing - types match based on their shape:

```n#
duck interface IReader {
    func Read(): string
}

class FileReader {
    func Read(): string {
        return "file contents"
    }
}

class HttpReader {
    func Read(): string {
        return "http contents"
    }
}

func processReader(reader: IReader) {
    content := reader.Read()
    Console.WriteLine(content)
}

// Both types work - they have the right shape!
processReader(new FileReader())
processReader(new HttpReader())

readers := new System.Collections.Generic.List<IReader>()
readers.Add(new FileReader())
readers.Add(new HttpReader())
```

Satisfaction is checked when a value flows to a duck-interface target, including
function arguments, returns, fields, and generic APIs such as `List<IReader>.Add`.
The source class does not declare `: IReader`; matching the required exported
member signatures is the contract.

For a constructed generic duck interface, its type arguments close the required
signatures before the source type is checked. A class with `Read(int): int` can
therefore satisfy `IReader<int>`, while the same class must also declare a
matching `Read(string): string` to satisfy `IReader<string>`.

### Duck Interface Constraints

```n#
duck interface IProcessor<T> {
    func Process(input: T): T
}

class StringProcessor {
    func Process(input: string): string {
        return input.ToUpper()
    }
}

func execute<T>(processor: IProcessor<T>, value: T): T {
    return processor.Process(value)
}

// Usage
result := execute<string>(new StringProcessor(), "hello")
```

### How Duck Interfaces Compile

Duck interfaces use structural checking in N# source, but they are not erased.
The compiler emits an internal CLR interface and records that exact interface on
matching N# types:

```n#
duck interface IReader {
    func Read(): string
}
```

Compiles to an internal interface:

```text
internal interface IReader
{
    string Read();
}
```

For example, the emitted shape is equivalent to:

```text
// Original N#
class FileReader {
    func Read(): string { ... }
}

// CLR shape
class FileReader : IReader
{
    public string Read() { ... }
}
```

That CLR shape makes ordinary interface dispatch reliable. A matching class
flows to `IReader` by reference conversion; a matching struct is boxed when it
becomes an interface value. N# keeps the source surface structural: you do not
write an explicit implementation clause or use a cast to claim conformance.

## Enums

N# supports both string enums and numeric enums as first-class types:

```n#
enum Status: string {
    Active = "active",
    Inactive = "inactive",
    Pending = "pending"
}

enum Priority {
    Low = 0,
    Medium = 1,
    High = 2
}
```

### Using Enums

String enums can be used as parameter types, return types, and record properties — just like numeric enums:

```n#
// As a parameter type
func checkActive(status: Status): bool {
    return status == Status.Active
}

// As a return type
func getDefault(): Status {
    return Status.Pending
}

// In records
record User {
    Name: string
    CurrentStatus: Status
}

// Implicit conversion to string
name: string = Status.Active  // "active"

// Pattern matching
func describe(status: Status): string {
    return match status {
        Status.Active => "Currently active",
        Status.Inactive => "Not active",
        Status.Pending => "Awaiting activation"
    }
}
```

### How Enums Compile

String enums compile to readonly structs with implicit string conversion and JSON support:

```text
[JsonConverter(typeof(StatusJsonConverter))]
public readonly struct Status : IEquatable<Status>
{
    public static readonly Status Active = new Status("active");
    public static readonly Status Inactive = new Status("inactive");
    public static readonly Status Pending = new Status("pending");

    public string Value { get; }
    public static implicit operator string(Status value) => value.Value;
    // ... equality, JSON converter
}
```

Numeric enums emit CLR enums:

```text
public enum Priority
{
    Low = 0,
    Medium = 1,
    High = 2
}
```

### What a numeric enum inherits

A numeric enum's base type is `System.Enum`, exactly as the CLR gives it, so an enum VALUE carries
that type's instance members without your declaring anything:

```n#
func Describe(priority: Priority): string {
    name := priority.ToString()             // System.Enum.ToString() — a NON-null string
    return name.ToLower()
}

func Includes(flags: Access, flag: Access): bool => flags.HasFlag(flag)
```

`ToString()` is `System.Enum`'s override and returns a non-nullable `string`, so chaining off it needs
no null check. `HasFlag`, `CompareTo`, `GetTypeCode` and `Equals` are inherited the same way, and an
enum value satisfies a parameter typed `System.Enum`, `System.ValueType` or `object`.

The bitwise operators work over two values of one enum type and keep that type — `flags & flag`,
`flags | flag`, `flags ^ flag`, and `~flag` — so `(flags & flag) == flag` is the operator spelling of
`HasFlag` and `flags & ~flag` clears a flag.

The rest of C#'s enum operators work too, each computed in the enum's underlying type:

| Expression | Result |
|---|---|
| `a < b`, `a > b`, `a <= b`, `a >= b` (one enum type) | `bool`, ordered by the underlying values (unsigned for a `uint`- or `ulong`-backed enum) |
| `e + n`, `n + e`, `e - n` (`n` converts implicitly to the underlying type) | the enum type: `Color.Green + 1` is `Color.Blue` |
| `a - b` (one enum type) | the underlying type: the distance between two members |

`e + e` and `n - e` are not operators, exactly as in C#. Arithmetic on an enum backed by a narrower
type wraps at that width (a `byte`-backed value 255 plus 1 is 0) and throws `OverflowException`
inside `checked(...)`. All of these lift over a nullable enum: `maybe + 1` is absent when `maybe` is.

`(int)value` converts an enum to its underlying value, and `(Priority)underlying` converts back — `as`
is the null-propagating reference test, not a numeric conversion, so it is not the operator for this.

## Interfaces

### Basic Interfaces

```n#
interface ICalculator {
    func Add(a: int, b: int): int
    func Subtract(a: int, b: int): int
}

class BasicCalculator : ICalculator {
    func Add(a: int, b: int): int => a + b
    func Subtract(a: int, b: int): int => a - b
}
```

### Interface Properties

```n#
interface IEntity {
    Id: Guid { get; }
    Name: string { get; set; }
}

class User : IEntity {
    Id: Guid { get; }
    Name: string { get; set; }

    constructor() {
        Id = Guid.NewGuid()
    }
}
```

### Interface inheritance

An interface may list the interfaces it extends. A receiver typed as the derived interface reaches
every member the closure declares — value members and `func` slots alike — with no cast:

```n#
interface IIdentified {
    Key: string
    func Describe(): string
}

interface ITracked : IIdentified {
    Revision: int
}

interface IAudited {
    Auditor: string
}

interface IDocumentRecord : ITracked, IAudited {
    Path: string
}

func Summarize(entry: IDocumentRecord): string {
    // `Path` is this interface's own slot; `Revision` comes from `ITracked`, `Key` from
    // `IIdentified` above it, and `Auditor` from the second base in the written list.
    return entry.Describe() + " " + entry.Path + " r" + entry.Revision.ToString() + " " + entry.Auditor
}
```

The closure is searched depth-first in written order, and the first declaration of a name wins. Each
member is still declared exactly once — on the interface that opened it — so the call dispatches
through that interface's slot, which is what `typeof(IIdentified).GetProperty("Key")` shows and
`typeof(IDocumentRecord).GetProperty("Key")` (declared-only) does not.

An interface-typed value also has every member `object` gives every type, as in C#: `list.ToString()`,
`list.GetHashCode()`, `list.Equals(other)` and `list.GetType()` compile on an `IList<int>` (or an
`IFormattable`, where `object.ToString()` sits beside the interface's `ToString(format, provider)`)
without casting to `object` first. This holds for interfaces from referenced assemblies, for interfaces
you declare, and for a type parameter constrained to an interface.

An interface's own overload hides an `object` member only when their parameter signatures match. For
example, `interface IPrintable { func ToString(format: string): string }` still allows
`value.ToString()` through `object.ToString()` as well as `value.ToString("hex")` through the
interface slot.

### Generic Interfaces

```n#
interface IRepository<T> {
    func GetById(id: Guid): T?
    func GetAll(): List<T>
    func Add(entity: T): void
    func Delete(id: Guid): bool
}

class UserRepository : IRepository<User> {
    users: List<User> = new List<User>()

    func GetById(id: Guid): User? {
        return users.FirstOrDefault(u => u.Id == id)
    }

    func GetAll(): List<User> => users

    func Add(entity: User) {
        users.Add(entity)
    }

    func Delete(id: Guid): bool {
        user := GetById(id)
        if user != null {
            users.Remove(user)
            return true
        }
        return false
    }
}
```

### Explicit Interface Implementation

A member may name the interface whose slot it fills:

```n#
import System.Collections
import System.Collections.Generic

class Bag: IEnumerable<string> {
    items: List<string> = new List<string>()

    func Add(value: string) {
        items.Add(value)
    }

    func GetEnumerator(): IEnumerator<string> {
        generic: IEnumerable<string> = items
        return generic.GetEnumerator()
    }

    func IEnumerable.GetEnumerator(): IEnumerator {
        untyped: IEnumerable = items
        return untyped.GetEnumerator()
    }
}
```

**This is what makes `IEnumerable<T>` implementable at all.** Its two `GetEnumerator` slots differ
*only* in return type, so an ordinary member can fill one of them and nothing else could fill the
other.

The rules, which are C#'s:

- **It is reachable only through the interface.** `bag.GetEnumerator()` binds the ordinary member and
  returns `IEnumerator<string>`; `(bag as IEnumerable).GetEnumerator()` reaches the explicit one. The
  explicit member is not offered in completion on `bag`, and `bag.IEnumerable.GetEnumerator()` names
  nothing.
- **It takes no modifier word.** It is `private final virtual newslot` by construction, so there is no
  accessibility to state and nothing for `static`, `virtual`, `override`, `abstract` or `sealed` to
  change — [`NL348`](./errors/NL348.md). The casing convention does not apply to it either.
- **A generic interface is written closed**, exactly as the implements list writes it
  (`IEnumerable<string>.GetEnumerator`) — [`NL349`](./errors/NL349.md). An interface inherited into the
  list may be named too, which is how the non-generic `IEnumerable` above is reached.
- **An implicit member of the same simple name may sit beside it**, which is the whole shape above.

A **value member** takes the same qualifier:

```n#
interface ILabeled {
    Label: string
}

class Hidden: ILabeled {
    ILabeled.Label: string => "hidden"
}
```

**The emitted CLR name is the interface spelled out**, with its type arguments spelled out too — the
member above is `System.Collections.IEnumerable.GetEnumerator` in metadata, and a value member's
accessor is `Namespace.ILabeled.get_Label`. That is what a C# compiler emits, so a C# `foreach` over
your `Bag`, and any other .NET consumer, finds the member where it expects to.

Diagnostics: [`NL345`](./errors/NL345.md) (an interface the type does not implement),
[`NL346`](./errors/NL346.md) (a member the interface does not declare),
[`NL347`](./errors/NL347.md) (one slot claimed twice), [`NL348`](./errors/NL348.md) (a modifier word)
and [`NL349`](./errors/NL349.md) (a generic interface named bare).

**Not yet supported, and refused rather than mis-emitted:** an explicit implementation of a GENERIC
interface *method* (`func ILogger.Log<TState>(…)`), and an explicit *event*. N# has no `add`/`remove`
accessor syntax, so a field-like event has no explicit spelling to give.

## Generics

### Generic Classes

```n#
class Container<T> {
    value: T

    constructor(value: T) {
        this.value = value
    }

    func GetValue(): T => value
    func SetValue(newValue: T) {
        value = newValue
    }
}

// Usage
intContainer := new Container<int>(42)
stringContainer := new Container<string>("hello")
```

A value typed by a type parameter has every member `object` gives every type — `ToString()`,
`GetHashCode()`, `Equals(other)` and `GetType()` — plus the members its interface constraints
declare. One compiled body serves every type argument:

```n#
class Holder<T> {
    stored: T

    constructor(value: T) {
        stored = value
    }

    func Show(): string => stored.ToString()
}

new Holder<int>(3).Show()        // "3"
new Holder<string>("s").Show()   // "s"
```

The call runs on the receiver's own storage, exactly as C# runs it (`constrained.` over the value's
address), so a struct argument is never boxed to reach a member it implements, and a struct method
that changes the struct changes the local, parameter or field it was called on. A `readonly` field and
a call result are the exceptions: they are copied first, and the method changes the copy.

### Generic Constraints

A `where` clause constrains a type parameter, on a `class`, `struct`, `record`, `interface` or
`union` alike, and on functions. It is written after the base and interface list and before the body:

```n#
class Node<T>(id: int): Base, IPrintable where T : struct {
    Value: T
}
```

The constraint reaches CLR metadata, so a constrained type is a constrained type to C# and every
other .NET language, not only inside N#.

```n#
// Class constraint
class Repository<T> where T : class {
    items: List<T> = new List<T>()

    func Add(item: T) {
        items.Add(item)
    }
}

// Struct constraint
class ValueContainer<T> where T : struct {
    value: T?

    func HasValue(): bool => value != null
}

// Interface constraint
class Processor<T> where T : IComparable<T> {
    func GetMax(a: T, b: T): T {
        return if a.CompareTo(b) > 0 { a } else { b }
    }
}

// Constructor constraint
class Factory<T> where T : new() {
    func Create(): T {
        return new T()
    }
}
```

`new T()` needs a `new()` (or `struct`) constraint on `T` and takes no arguments; without the
constraint, or with arguments, it is [NL803](./errors/NL803.md). A class argument runs its
parameterless constructor and a struct argument is its zero value.

### Multiple Constraints

```n#
class Service<T> where T : class, IDisposable, new() {
    func CreateAndUse() {
        instance := new T()
        try {
            // Use instance
        } finally {
            instance.Dispose()
        }
    }
}
```

One clause per constrained parameter — a two-parameter type takes two:

```n#
class Map<K, V> where K : class where V : struct {
    Count: int
}
```

### What is checked, and where

A type argument is checked against its declaration's constraints when you **construct** the type:

```n#
class Box<T> where T : struct {
    Value: T
}

b := new Box<string>()   // ERROR NL208: `string` is not a non-nullable value type, but type
                         // parameter `T` of `Box` requires one (the `struct` constraint)
```

Two current limits, both being worked on:

- **A constraint naming a BCL interface does not emit yet.** `where T : IComparable<T>` and
  `where T : class, IDisposable, new()` — the `Processor` and `Service` examples above — are
  refused at build time, because the emitter's supported-type list does not yet admit those
  interfaces as constraint targets. Constraints naming your own interfaces and classes
  (`where T : IIdentifiable`, `where T : Shape`) do emit. The same limit applies to functions.
- **Only construction sites are checked.** A violating type argument written in a field,
  parameter, return type, local or base list is not yet reported; the constraint is still recorded
  in metadata, and the same argument is reported when you construct it.

## Using .NET Generic Types

A closed generic type from the BCL or from any referenced assembly is an ordinary type in N#. You
construct it, call its operators, index it and pass it to generic methods with no ceremony and no
special-casing in the compiler — `System.Collections.Generic.List<int>` and
`System.Numerics.Vector<int>` go through exactly the same paths.

### Constructing

Write `new`, the closed type, and the arguments. The constructor is selected by ordinary overload
resolution over the type's public constructors:

```n#
import System.Collections.Generic
import System.Numerics

func Load(values: int[], index: int): Vector<int> {
    block := new Vector<int>(values, index)   // the (T[], int) constructor
    broadcast := new Vector<int>(7)           // the (T) constructor: every lane is 7
    return block + broadcast
}

func Counts(): Dictionary<string, int> {
    return new Dictionary<string, int>(16, StringComparer.Ordinal)
}
```

A **value type** written with no arguments and no parameterless constructor is its zero value, the
same reading C# gives it:

```n#
empty := new Vector<int>()   // all lanes zero
```

Arguments evaluate left to right, exactly once each, and any exception the constructor raises reaches
you unchanged — `new Vector<int>(values, values.Length - 1)` raises the BCL's own
`ArgumentOutOfRangeException`.

### Operators

If the type declares operators, you write them:

```n#
func Mask(a: Vector<int>, b: Vector<int>): Vector<int> {
    return ~Vector.Equals(a, b) & a
}

func Elapsed(start: DateTime, finish: DateTime): TimeSpan {
    return finish - start
}
```

`+ - * / % & | ^ << >>`, the comparisons `== != < <= > >=`, and the unary `- + ! ~` all resolve to the
type's own `op_*` declarations, with C#'s overload rules — including the more-specific rule that
decides between two applicable operators. Compound assignment (`+=`, `-=`, `*=`, `/=`, `%=`, `&=`, `|=`,
`^=`, `<<=`, `>>=`) uses the same operators, on a local, a field, an array element or a collection indexer:

```n#
func SumBlocks(values: int[], lanes: int): int {
    accumulator := new Vector<int>(0)
    i := 0
    while i <= values.Length - lanes {
        accumulator += new Vector<int>(values, i)
        i = i + lanes
    }
    return Vector.Sum(accumulator)
}
```

The built-in numeric, `bool`, `char` and `string` operators are unaffected: `1 + 2` is still a single
IL instruction, not a method call.

`==` and `!=` between two references that no declared operator claims compare **identity**, as in
C#: the same class, a base against a derived one, an interface, or `object` against `object` — and it
does not matter whether the types were declared in your project or in a referenced assembly. A type
that declares `operator ==` keeps it; identity is never chosen over an operator the type declares.

A `?` on either side, or on both, changes neither answer. `node == other` where `node: Node?` compares
identity (so a `null` equals only `null`), and `tally == other` where `tally: Tally?` calls `Tally`'s own
`operator ==` exactly as it would for a `Tally` — the `?` says the value may be the null reference,
which is not a different type to compare. As in C#, an operator that can be handed `null` should say so
in its parameter types (`left: Tally?`) and handle it.

### Conversion operators

A conversion operator is a member like any other, so the ones a referenced assembly's type declares
are the ones you get — in an annotated local, an argument, a return, and a written cast. An argument
is the case that also decides **which overload** is called: a candidate is applicable when every
argument has an implicit conversion to its parameter, and an operator a type declares about itself is
one of those:

```n#
func Outcome(result: XElement): string? {
    attribute := result.Attribute("outcome")   // implicit operator XName(string)
    return (string?)attribute                  // explicit operator string?(XAttribute)
}
```

A user-defined conversion is ranked BELOW every conversion the language defines, so an overload
reachable without one always wins, and it never takes part in inferring a generic method's type
arguments.

```n#
import System
import System.Xml.Linq
import NSharpLang.Runtime

func Tag(): XName {
    name: XName = "entry"          // implicit operator XName(string)
    return name
}

func Moment(instant: DateTime): DateTimeOffset {
    return instant                 // implicit operator DateTimeOffset(DateTime)
}

func Arm(): Union<int, string> {
    return 5                       // implicit operator Union<T0, T1>(T0)
}

func Rounded(value: double): decimal {
    return (decimal)value          // explicit operator decimal(double) — the cast is required
}
```

The operator is found on **either end** of the conversion, on the type converted from or the type
converted to, so a wrapper's own inbound conversion works even when the other end is `int`. Selection
follows C#'s rules: a built-in conversion always wins (`decimal d = 5` is numeric widening, not
`decimal.op_Implicit`), a user-defined conversion is considered once and never chained with another,
the source may widen into the operator's parameter, and when two operators are equally good the
conversion is an **error** rather than an arbitrary pick — `Union<float, decimal> u = 5` reports a
type mismatch, because `int` reaches `float` and `decimal` equally well and neither reaches the other.

An `implicit` operator is reached without a cast and an `explicit` one only with one; a cast also
reaches the implicit operators, so `(XName)"entry"` is the same conversion written out.

A **lifted** conversion is not synthesised: `S? → T?` needs an operator that actually names the
nullable types. And a conversion declared by a generic type is only reachable once that type is
closed over real types — inside `func Wrap<T>(): Union<T, string>` the conversion from `T` does not
resolve yet.

### Writing a property

A referenced assembly's **settable instance property** is an ordinary assignment target, exactly as
your own type's is:

```n#
import System.Text

func Sized(): StringBuilder {
    builder := new StringBuilder()
    builder.Capacity = 64
    return builder
}
```

Three shapes are refused, each for a reason rather than a list: an `init`-only property is not an
assignment target outside construction; a property of a **value-type** receiver is not written
through, because the write would land on the copy the read loaded (bind the struct to a local of its
own type and write that); and a type your own project is still compiling answers through the ordinary
source path instead.

### Indexers

An indexer is an ordinary member, so `receiver[index]` works on any type that declares one, and its
bounds behaviour is the type's own:

```n#
func Lane(a: Vector<int>, index: int): int {
    return a[index]
}
```

### Generic methods

A generic method's type arguments are inferred from the arguments you pass, including from a
constructed generic argument:

```n#
func Reduce(a: Vector<int>): int {
    return Vector.Sum(a)              // Sum<T> binds T = int from Vector<int>
}

func Nearest(a: Vector<long>, b: Vector<long>): Vector<long> {
    return Vector.Min(a, b)           // Min<T> binds T = long
}

func Hash(state: byte, name: string): int {
    return HashCode.Combine(state, name)   // one type parameter per argument
}
```

A type argument may be a type parameter of the declaration you are writing it in, so the same call
works inside your own generic type — the CLR resolves it once per constructed type:

```n#
struct Outcome<TOk, TErr> {
    ok: TOk
    state: byte

    constructor(value: TOk, tag: byte) {
        ok = value
        state = tag
    }

    override func GetHashCode(): int {
        return HashCode.Combine(state, ok)   // T2 binds to TOk
    }
}
```

Inference is checked, not guessed: a type parameter two arguments would bind differently is an error
rather than a silent choice, and the inferred arguments are validated against the method's declared
constraints.

#### Writing the type arguments

When inference has nothing to go on — a method whose type parameters appear only in its RESULT, or
only in a lambda's PARAMETER and nowhere else — write the list. (A type parameter in a lambda's
RESULT does not need it: the lambda's body decides it. `values.ConvertAll(v => v.ToString())` and
`Comparer<int>.Create((a, b) => a - b)` both infer, and the lists written below are shown to
document the spelling rather than because they are required.) It works on a static method, on an
instance method, and on a method of a constructed generic receiver:

```n#
import System.Collections.Generic
import System.Text.Json
import System.Threading.Tasks
import NSharpLang.Runtime

func Ages(json: string): Dictionary<string, int> {
    // A trailing optional whose default is null is filled, so `options` need not be written.
    return JsonSerializer.Deserialize<Dictionary<string, int>>(json)
}

func Texts(values: List<int>): List<string> {
    // An INSTANCE generic method; the lambda is bound against Converter<int, string>. Written out
    // here, though the lambda's own result would infer `string` on its own.
    return values.ConvertAll<string>(v => v.ToString())
}

func Ready(value: int): Task<int> {
    return Task.FromResult<int>(value)   // written where inference would also have done
}

func Descending(): Comparer<int> {
    // A static member of a CONSTRUCTED owner: the member is chosen on Comparer<int>, so the
    // lambda takes its shape from Comparison<int>.
    return Comparer<int>.Create((left, right) => right - left)
}

func Describe(u: Union<int, string>): string {
    if u.Is<int>() {
        seen := -1
        if u.TryGet<int>(out seen) {          // an `out` parameter over the written argument
            return u.As<int>().ToString() + "/" + seen.ToString()
        }
    }

    return u.Match<string>(a => a.ToString(), b => b)
}

func Wrap(value: int): Result<int, string> {
    return ResultFactory.Ok<int, string>(value)   // a generic STATIC on an external type
}
```

**A written type argument may be a type parameter of the method you are writing it in.** The call
is then left open in the same way the declaration is, and the CLR resolves it once per instantiation:

```n#
import System.Text.Json

func Read<T>(json: string, options: JsonSerializerOptions): T? {
    return JsonSerializer.Deserialize<T>(json, options)
}

func ReadFirst<T>(json: string, options: JsonSerializerOptions): T? {
    return Read<T>(json, options)          // and it travels through your own generics
}
```

The result is the external method's own return type over your parameter, so `Deserialize<T>`'s
`TValue?` is a `T?` here. Writing it into a `T` return needs the usual null handling.

**A written type argument is a whole TYPE**, not just a name: a nullable annotation, an array, a
tuple, a nested generic and a fully qualified name all belong in the list, and so does any
combination of them.

```n#
import System.Collections.Generic
import System.Linq
import System.Threading.Tasks

func NoRows(): Task<List<int>?> {
    return Task.FromResult<List<int>?>(null)              // nullable, over a nested generic
}

func NoAge(): Task<int?> {
    return Task.FromResult<int?>(null)                    // a nullable VALUE type
}

func NoNames(): Task<string[]?> {
    return Task.FromResult<string[]?>(null)               // an array
}

func EmptyPairs(): int {
    return Enumerable.Empty<(Item: int, Label: string)>().Count()   // a named tuple
}
```

A nullable REFERENCE annotation is not a CLR type, so `Task<List<int>?>` and `Task<List<int>>` are
one constructed type; a nullable VALUE type is a real construction, and `Task<int?>` is
`Task<Nullable<int>>`.

The `<` that opens the list is told apart from a comparison the way C# tells them apart: the type
argument list is read only when its matching `>` is followed directly by a `(` — a generic call — or
by a `.` — a constructed generic type receiver such as `Comparer<int>.Create`. Everything else stays a
comparison, `a < b && c > d` and `x < y.Z` included. Two shapes sit on the boundary and behave as they
do in C#: `a < b > (c)` is read as the generic call `a<b>(c)`, and `a < (b) > (c)` is a comparison,
because a one-element parenthesised group is not a tuple type.

Names written in a tuple selector flow through subsequent sequence operations. For example, after
`rows := items.Select(x => (Name: x.Label, Count: x.Count)).ToList()`, `rows[0].Name` reads the
element the selector named `Name`.

The rest of the rules are the ones C# states, and they are the same rules your own generic methods
follow:

- The **count must match the declaration's arity**. `u.Is<int, string>()` against `Is<T>()` is
  [NL207](./errors/NL207.md), in the same words a method of your own would report.
- The written arguments are **validated against the declared constraints**, so a type argument a
  constraint refuses does not bind.
- A **trailing optional** parameter whose default is `null` is filled, which is why
  `JsonSerializer.Deserialize<T>(json)` needs no `options`.
- A **lambda argument** is bound against the SUBSTITUTED parameter type, so it knows its own
  parameter and result types; that is what makes `Match<string>(a => ..., b => ...)` and
  `Comparer<int>.Create((a, b) => a - b)` write the way they do.
- An `out` or `ref` parameter over a type parameter closes the same way: `TryGet<int>(out seen)`
  passes the address of an `int`.

Overload resolution over the written list is the ordinary one whenever the arguments have types of
their own. A call carrying a LAMBDA or a METHOD GROUP is resolved by method type inference instead:
the arguments that do have types are folded in first, each lambda is then analysed under the
parameter types that fixes, and its result closes whatever type parameter stands in the delegate's
return position (see [lambda type inference](functions.md#type-inference-in-lambdas)). Two candidates
that survive that are separated by the same tie-breaks C# uses — a candidate that would throw a
lambda's result away loses to one that keeps it (`Task.Run(() => 42)` picks `Func<TResult>` over
`Action`), between two candidates that close to the SAME signature the less generic one wins
(`Max<TSource>` over `Max<TSource, TResult>`), and last the candidate whose signature was WRITTEN
more specifically wins. That last rule is what answers `Task.Run(() => Task.FromResult(11))`:
`Run<TResult>(Func<TResult>)` and `Run<TResult>(Func<Task<TResult>>)` both close to
`Func<Task<int>>`, and `Func<Task<TResult>>` says more than `Func<TResult>`, so the call's type is
`Task<int>` rather than `Task<Task<int>>`. A lambda that EXACTLY matches one delegate also beats one
it merely converts to, which is how `Run(Func<Task>)` — a legal target for a lambda handing back a
`Task<int>` — loses to the overload that keeps the result. Anything still ambiguous is refused rather
than guessed. An `out` argument still binds only when the name leaves exactly ONE candidate at that arity.

### Over your own type parameters

Everything above holds when the type argument is a type parameter of the declaration you are writing
in. `EqualityComparer<TOk>` inside `Outcome<TOk, TErr>` is the same external type as
`EqualityComparer<int>` is outside it, so it needs no special spelling and no wrapper:

```n#
import System
import System.Collections.Generic

struct Outcome<TOk, TErr>: IEquatable<Outcome<TOk, TErr>> {
    ok: TOk
    err: TErr
    state: int

    constructor(ok: TOk, err: TErr, state: int) {
        this.ok = ok
        this.err = err
        this.state = state
    }

    func Equals(other: Outcome<TOk, TErr>): bool {
        if state != other.state {
            return false
        }
        return EqualityComparer<TOk>.Default.Equals(ok, other.ok)
    }

    override func GetHashCode(): int {
        return HashCode.Combine(state, ok)
    }
}
```

Three separate places in that declaration name an external generic over its own parameters, and each
is ordinary:

- **A static receiver.** `EqualityComparer<TOk>.Default` reads the closed type's own `Default`
  property, and `.Equals(a, b)` on the result is an ordinary instance call — the substituted member
  types come out of the closed type's metadata, not out of a table.
- **A base list.** `IEquatable<Outcome<TOk, TErr>>` names the type's own constructed self. The
  interface lands in the emitted metadata as the CONSTRUCTED interface (`GetInterfaces()` reports
  `IEquatable<Outcome<int, string>>` for `Outcome<int, string>`), and `func Equals(other: Outcome<TOk,
  TErr>)` satisfies it: the BCL's own `EqualityComparer<Outcome<int, string>>.Default` picks the
  `IEquatable<T>` comparer and calls straight into it. `class Node<T>: IComparable<Node<T>>` works
  the same way, including through `Comparer<Node<string>>.Default`.
- **Fields, parameters and returns.** `List<T>`, `Dictionary<string, T>`, `IEnumerable<T>`,
  `KeyValuePair<TKey, TValue>`, `Func<T, bool>?`, `Action<T>?` and `T[]` are all ordinary member
  types on a generic class or struct, and each instantiation carries its own closed field types.

Any external generic definition works here, not a fixed set of BCL heads: the head resolves through
ordinary scoped type resolution at the arity you wrote, and the arguments are closed with the CLR's
own construction. A wrong arity is reported as an ordinary [NL207](/docs/errors/NL207), and an
interface member you do not implement is reported as an ordinary [NL325](/docs/errors/NL325) naming
the constructed interface.


### Over your own complete types

The same three places accept an external generic closed over a COMPLETE type of your compilation —
a class, struct, record, union, nested type, an array of one, or a closed instantiation of one of
your own generics — and it does not have to be the enclosing declaration:

```n#
struct Plain: IEquatable<Plain> {
    value: int
    tag: string

    func Equals(other: Plain): bool => value == other.value
    override func GetHashCode(): int => value
}

class Item: IComparable<Item> {
    rank: int
    func CompareTo(other: Item): int => other.rank - rank
}

func Report(rows: List<Plain>, seed: IEquatable<Plain>): KeyValuePair<string, Plain> {
    matcher: Func<Plain, bool> = row => row.Value > 0
    ordered: IComparer<Item> = Comparer<Item>.Default
    byName: Dictionary<string, Plain> = new Dictionary<string, Plain>()
    ...
}
```

A nested declaration stays in scope throughout its enclosing declaration's signatures. It may be a
generic argument in a field, property, event, parameter, return, base list, constraint, local type or
explicitly typed lambda parameter, including when the generic head is another nested source type:

```n#
class SnapshotStore {
    readonly values: Dictionary<string, List<Cached>> = new Dictionary<string, List<Cached>>()
    readonly formatter: Func<Cached, string>

    constructor() {
        formatter = (value: Cached) => value.Note
    }

    private class CachedList: List<Cached> {}
    private sealed record Cached(Note: string) {}
}
```

The emitted signatures carry the exact nested CLR type. This also applies to source structs and
record structs, lifted value types such as `List<Loc?>`, arrays such as
`Dictionary<string, Cached[]>`, delegate types such as `Func<Loc, Cached>`, and a closed source
generic such as `List<Slot<Cached>>`. Resolution follows lexical ownership at every nesting depth;
the nested declaration does not need to be exported or moved to namespace scope.

- **A base list.** `struct Plain: IEquatable<Plain>` and `class Item: IComparable<Item>` land the
  CONSTRUCTED interface in the emitted metadata, and the BCL dispatches through it:
  `EqualityComparer<Plain>.Default.Equals` calls your `Equals`, and `List<Item>.Sort()` orders by
  your `CompareTo`. The same holds for a closed instantiation of your own generic —
  `EqualityComparer<Outcome<int, string>>.Default` reaches `Outcome<TOk, TErr>`'s implementation.
- **Locals, fields, parameters and returns.** `IEquatable<Plain>`, `IEquatable<Outcome<int, string>>`,
  `Comparer<Item>`, `Func<Plain, bool>`, `KeyValuePair<string, Plain>`, `IEnumerable<Plain>` and
  `Dictionary<string, Plain>` are ordinary member and local types. Assigning your value into a
  constructed interface it implements is the ordinary conversion — a class needs no instruction, a
  struct boxes.
- **Static receivers.** `EqualityComparer<Plain>.Default`, `Comparer<Item>.Default` and
  `Comparer<Outcome<int, string>>.Default` read the closed type's own member.

### Generic methods your own types declare

A `class`, `struct` or `record` may declare a generic method, whether or not the type itself is
generic. The method's type parameters are its own: they are separate from the declaring type's, they
may be constrained separately, and they reach CLR metadata as real method type parameters — the
method is a generic method to C# and every other .NET language, not only inside N#.

```n#
struct Box<T> {
    Value: T

    constructor(value: T) {
        Value = value
    }

    // The method's `U` is nothing to do with the box's `T`.
    static func Of<U>(value: U): Box<U> {
        return new Box<U>(value)
    }

    // A signature may name BOTH scopes.
    func Map<TResult>(f: Func<T, TResult>): Box<TResult> {
        return new Box<TResult>(f(Value))
    }
}

class Plain {
    func Echo<T>(value: T): T {
        return value
    }

    static func Wrap<T>(value: T): Box<T> {
        return new Box<T>(value)
    }
}
```

Call one with its type arguments written or inferred, on either kind of owner:

```n#
func Use(): int {
    box := new Box<int>(3)
    plain := new Plain()

    mapped := box.Map<string>(v => v.ToString())   // written
    echoed := plain.Echo(7)                        // inferred
    wrapped := Plain.Wrap(5)                       // inferred, static
    made := Box<int>.Of(4)                         // inferred, on a constructed owner

    return echoed + wrapped.Value + made.Value + mapped.Value.Length
}
```

A generic method on a GENERIC owner is reached through the receiver's instantiation, so a static one
needs the owner written out — `Box<int>.Of(4)` rather than `Box.Of(4)` — everywhere except inside the
declaring type's own code, where the instantiation is the type's own.

Constraints work as they do on a type: `where U : class`, `struct`, `new()`, and your own interfaces
and classes. They are validated at the call site and recorded in metadata.

```n#
class Registry {
    static func Register<T>(value: T): bool where T : class {
        return value != null
    }
}
```

Two rules the compiler enforces about the type-argument list itself:

- It is **all or nothing**. `Pick<int>(1, "a")` against `Pick<TFirst, TSecond>` is
  [NL207](./errors/NL207.md), and so is writing a list on a method that has no type parameters.
  Omitting the list entirely is always allowed where inference can close it.
- A method's type parameter may **not reuse a name its declaring type already binds**.
  `struct Box<T> { func Shadow<T>() }` is [NL316](./errors/NL316.md): inside the member both
  spellings are legal and only the inner one means anything.

### Current limits

- An **array of a constructed external value-type generic** (`Vector<int>[]`) does not emit yet.
  Arrays of your own types, of reference types, of the primitive types, of closed non-generic
  external structs (`decimal[]`, `DateTime[]`, `TimeSpan[]`, `Guid[]`) and of **tuples**
  (`(Item: string, Count: int)[]`) are unaffected. The same limit applies to an array of an external
  generic closed over your own type parameter (`List<T>[]`); `T[]` itself is unaffected.
- **Direct LINQ calls on a generic source collection** such as `Bag<T>: IEnumerable<T>`
  may fail to bind. Declare an `IEnumerable<T>` local to call LINQ through the interface.
  The same workaround applies to a class that reaches `IEnumerable<T>` through a source
  interface. A non-generic class implementing `IEnumerable<string>` directly supports calls
  such as `bag.Count()` and `bag.Where(...)`.
- **Classes nested in generic classes** currently decline during IL emission. A nested class in
  a non-generic owner compiles.
- A **generic method an `interface` declares** — `interface IHas { func Get<T>(): T }` — is not
  compiled yet. A generic method on a `class`, `struct` or `record` is unaffected.
- A **generic method declared on your own type** and called with a lambda — `holder.Match(v => ...)`
  — type-checks (its type arguments are inferred from the receiver, the other arguments and the
  lambda's body) but does not EMIT yet. A generic FREE function with a delegate parameter is
  unaffected, and so is every generic method on an external type; write the type argument out
  (`Match<string>(...)`) or move the call into a free function.
- **Null-conditional INDEXING** (`items?[0]`) is not compiled yet; `?.` on a member or a method is
  unaffected, and an explicit null check reads the element.
- An argument that must be **boxed into an `object` parameter of a GENERIC function**
  (`Wrap<int>(value, fallback)` where `Wrap` takes `o: object?`) is not converted yet. The same
  argument reaches a non-generic function's `object?` parameter without ceremony.
- A generic method written with its type arguments **directly on a call's RESULT**
  (`Make().As<int>()`) does not resolve; bind the receiver to a name first (`made := Make()` then
  `made.As<int>()`). An ordinary member off a call result (`Make().Index`) is unaffected. The
  receiver in front of a written type argument list is read name by name, so a chain of plain member
  names is fine — `map.Values.OfType<string>()` and `server.Services.GetRequiredService<ILogger>()`
  both reach their member, including through properties a referenced assembly declares — and only a
  chain that CALLS or INDEXES on the way needs the local.
- A **lambda or a method group as a CONSTRUCTOR argument** compiles (`new Lazy<int>(() => 1)`),
  including into an external generic closed over one of your own types — `new Lazy<Query>(MakeQuery)`
  and `new Lazy<Query>(() => new Query())` both work, and so does reading `.Value` off the result.
  The constructor is chosen by the arity written; two overloads at that arity that both admit the
  written arguments are refused rather than guessed, so write one of them out (a local of the
  declared delegate type, then `new T(thatLocal)`) if you hit that.
- A **fully qualified** external type reaches fewer positions than an imported one. Written out
  (`NSharpLang.Runtime.Result<int, string>`) it works in `typeof`, in a `:=` initializer, as a
  local's declared type and as the receiver of a generic or `out`-taking member, but not as a `type`
  alias target, a parameter type, an annotated local's initializer, or a `new` expression. Importing
  the namespace and using the simple name reaches all of those.
- `default` is written **bare**; the C#-style `default(T)` is not N# syntax — the parser reads it as
  the keyword followed by a call, and the analyzer reports a call on a maybe-null value. Annotate the
  target instead (`x: T = default`, `return default` on a typed function).
- A `[MethodImpl(...)]` attribute is **accepted and then dropped**: the source compiles with no
  diagnostic, and the emitted method's `GetMethodImplementationFlags()` is `0` whether the argument is
  a single `MethodImplOptions` value or a flags combination. Treat inlining hints as unavailable
  rather than applied.
- An attribute **target prefix** has no N# spelling. `[assembly: InternalsVisibleTo(...)]`,
  `[return: NotNull]` and `[field: NonSerialized]` name positions the grammar cannot write at all —
  N# writes every attribute directly on the declaration it belongs to. They report
  [`NL935`](./errors/NL935.md) at the prefix and keep parsing the declaration around it. An attribute
  on an **enum member** is no longer among them: a member becomes a literal field of the emitted enum
  and carries its attributes on that field's rows. A **positional constructor parameter** is the one
  place where a prefix would otherwise be needed and is not: the attribute's own `[AttributeUsage]`
  picks between the parameter
  and the field that parameter declares (see [Attributes](./basics.md#attributes)). Assembly-level
  attributes that the toolchain owns are written in `project.yml` rather than in source — the friend
  declarations `[assembly: InternalsVisibleTo(...)]` writes are the `internalsVisibleTo:` key (see
  [Making another assembly your friend](#making-another-assembly-your-friend)). Generic
  attributes (`class Mark<T>: Attribute`) are not supported either.
- A catch clause accepts a simple or namespace-qualified exception type, such as
  `catch ex: InvalidOperationException` or `catch ex: System.IO.IOException`. Qualified names use
  the same type-resolution rules as other type references; importing `System` still allows the
  unqualified spelling. A type used only as a catch type, only inside a `Func<…>` in a signature,
  only in an attribute or only as a type argument counts as a use of its import, so `NL010` does
  not report those.
- **Omitting a defaulted parameter** works for a function, method or constructor declared in the SAME
  project — including a call from another file — and for an external instance, static, extension or
  CONSTRUCTOR parameter, whose default the call site reads out of the callee's metadata and writes
  as a literal (`new Conn("h")` for `constructor(host: string, port: int = 8080)`; `connect("h")`;
  `c.Url()` for `func Url(scheme: string = "http")`; named arguments such as `total(1, c: 20)`
  skip the ones in between). A call written with a BARE name inside the declaring type fills its
  defaults exactly as the qualified spelling does: `Show(a)` for `static func Show(a: string,
  b: string = "-")` from a sibling method, an instance `Tag(a)` for `func Tag(a: string, suffix:
  string = ".")`, and `Many(a, c: 9)` skipping the middle default. A bare call to a method declared
  on a BASE class with an omitted default is not filled yet; write `this.` or the owner's name.
  Every constant default is filled, in your own project and from a
  referenced assembly alike: the null reference, `default`, a `Nullable<T>` with no value or with a
  constant, and every integral, floating, `char`, `bool`, `string`, `decimal` and enum constant (see
  [Optional Parameters](./functions.md#optional-parameters)). What remains:
  - A default must be a constant of the parameter's type. `DateTime.MinValue` and other values read
    at run time are [NL410](./errors/NL410.md) — `= default` is the constant zero of any struct — and
    there is no N# spelling for a non-zero `DateTime` default (C#'s `[DateTimeConstant]`).
  - A default combining enum members (`flags: Options = Options.A | Options.B`) is accepted by the
    analyzer but declines at emission with [NL103](./errors/NL103.md); write the single member, or
    `0`, and combine in the body.
  - From a referenced assembly, a parameter that is merely `[Optional]` with no constant at all (and
    a `[DateTimeConstant]` default) still declines; pass the argument explicitly.
- **Reading a member off a local initialised from an external static call** declines
  (`summary := Kernels.Summarize(args)` then `summary.ShowHelp`). The same member read works off a
  parameter of that type and off a local initialised with `new`, so binding the value differently is
  the workaround.
- A **conditional whose arms BOTH throw** (`ok ? throw new A() : throw new B()`) declines at emission
  with [NL103](./errors/NL103.md): there is nothing for the conditional to be worth, and C# refuses
  it for the same reason. Write the throw as a statement instead. A conditional with a `null`, a
  `default` or a single `throw` in any nested arm takes the type of the original target, recursively
  through nested conditionals and parentheses; see
  [target-typed conditional arms](./language-tour.md#conditional-expressions).
- A **bare `GetType()`** with no receiver at all reports [NL412](./errors/NL412.md): the members
  `object` declares and your type inherits are reached through a receiver, not through the bare name.
  `this.GetType()`, `other.GetType()` on a parameter or a local, and `(this as object).GetType()` all
  work, on a `class` and on a `record`. Inside a **`struct`**'s own method the `this.` spelling is not
  available for an inherited member either — take the value through a parameter or a local first.
- Overloaded **free functions** are not emitted: two `func Accept(...)` declarations at file scope
  with different parameter types stop the columnar backend at its declaration scan. Declare the
  overload set on a type instead. Two same-named free functions in DIFFERENT namespaces are not an
  overload set and are unaffected — they are two functions, emitted onto their own namespaces'
  `Program` holders (see [Functions](./functions.md#what-a-free-function-looks-like-from-net)).

## Nullable Types

### Nullable Reference Types

```n#
// Non-nullable (default)
name: string = "Alice"
// name = null  // Error!

// Nullable
optionalName: string? = null
optionalName = "Bob"  // OK
```

A reference `T?` is an **annotation**, not a construction: `MarkupContent?` and `MarkupContent` are
the same CLR type, and everything after the dot is whatever the class itself declares. `Value`,
`HasValue` and `GetValueOrDefault` are `Nullable<T>`'s members and exist only for a **value** `T?`;
on a reference `T?` they are ordinary names, and a class free to declare them or not.

```n#
class MarkupContent {
    Value: string
    constructor(value: string) { Value = value }
}

func Text(markup: MarkupContent?): string? {
    return markup?.Value       // string? — the CLASS's `Value`, lifted by the chain
}
```

Reading such a member is an ordinary dereference, so it follows the ordinary rules: guard it with
`?.`, a null check or `must`. `must markup` on a reference `T?` is the null assertion it always was.

### Nullability from .NET and NuGet APIs

N# reads nullable annotations from referenced .NET and NuGet assemblies and enforces them as errors.
This applies to return values, properties, parameters, generic arguments and array elements. A
maybe-null value cannot flow into a non-null position, and a value returned as nullable must be
checked before it is dereferenced.

```n#
import System

func BaseTypeName(): string {
    baseType: Type = typeof(string).BaseType       // NL202: BaseType is annotated as Type?
    return baseType.Name                           // NL905: it may be null
}

func Find(text: string?): int {
    return "N#".IndexOf(text)                      // NL202: IndexOf's parameter rejects null
}
```

The diagnostic names the .NET member, its assembly metadata contract and a suggested fix. Keep the
nullable type and handle the absent case with a guard or fallback:

```n#
func BaseTypeName(): string? {
    baseType := typeof(string).BaseType
    if baseType == null {
        return null
    }

    return baseType.Name
}

func Find(text: string?): int {
    if text == null {
        return -1
    }

    return "N#".IndexOf(text)
}
```

`must value` is available when a program invariant proves the value cannot be null; it throws if that
invariant is wrong. Do not use it to silence an API annotation without that guarantee.

An API compiled without nullable annotations has an **oblivious** signature. N# does not guess a
nullable contract for it, so a maybe-null value can still be passed to that API. Nullable metadata
is enforced whenever it is present, regardless of whether the reference comes from the .NET
framework or a NuGet package.

### Nullable Value Types

```n#
age: int? = null
age = 25

if age != null {
    // Direct null checks narrow nullable values inside this block.
    definitelyAge: int = age
    Console.WriteLine($"Age: {definitelyAge}")
}

// Null-coalescing operator
displayAge := age ?? 0
```

**Any** non-`ref struct` value type can be the `T` in a `T?`: the scalars, `bool`, `char`, `decimal`,
`DateTime`, `Guid`, a tuple, and an enum, a struct or a struct record **you declare yourself**. A
`T?` is `System.Nullable<T>` in metadata whatever `T` is, so a C# caller sees exactly the type it
expects.

A value converts into a `T?` the way it does in C# (the implicit nullable conversions), wherever a
`T?` is expected — a typed local, an argument, a return, an assignment, an object-initializer or `with`
member:

```n#
n := 5
len: long? = n                      // int widens to long, then wraps
flag := true
when: DateTime? = flag ? DateTime.UtcNow : null   // the null arm takes the DateTime? type
```

`a ?? b` follows C#'s conversion order. With a `T?` left side, a right value convertible to `T` makes
the result `T` (`int? ?? 0`); otherwise a right value convertible to `T?` keeps the result `T?`
(`long? ?? int?` is `long?`); otherwise, when `T` converts to the right side, the result has the
right side's type (`int? ?? long` is `long`, and `int? ?? long?` is `long?`). A `null` right side
keeps the left side nullable. Reference operands use the corresponding conversions with reference
nullability erased for the present value (`Base? ?? Derived` is `Base`, `Derived? ?? Base` is `Base`).
A nullable reference fallback keeps the result nullable, as in `StringBuilder? ?? StringBuilder?`.
Integer constants use value-sensitive conversion: `byte? ?? 1` is `byte` when the value fits, while
`byte? ?? 256` is `int`.
Lifted `decimal` conversion cases are outside this backend path's verified conversion matrix.

A `(string, int)` tuple converts to `(string?, int?)` element by element; tuple element conversions
that change representation are limited to a nullable wrap and numeric widening under it (`(int, int)`
converts to `(long?, int?)`, but still does not convert to `(long, long)`). The emitter rebuilds up to
seven top-level tuple elements; tuples with eight or more top-level elements remain unsupported.

`Nullable<T>`'s own surface comes with it, also whatever `T` is — `HasValue`, `Value` and both
`GetValueOrDefault` overloads:

```n#
struct Money {
    Amount: int
}

func Spend(budget: Money?, fallback: Money): int {
    if !budget.HasValue {
        return budget.GetValueOrDefault(fallback).Amount
    }

    return budget.GetValueOrDefault().Amount
}
```

`GetValueOrDefault()` answers `T`'s own `default` when the value is absent and never throws, so it
needs no guard. `Value` does throw, so the compiler warns when you read it without proving the value
is there ([NL907](./errors/NL907.md)) — `must`, a null check or `GetValueOrDefault` are the three
ways to say what you mean.

**`HasValue` is a null check.** `x.HasValue` proves exactly what `x != null` proves — the value is
there when it is true and absent when it is false — so it narrows a positive branch, a guard clause's
surviving flow, and a property path the same way the comparison does:

```n#
func ParseRequired(text: string): int {
    parsed := Parse(text)            // int?
    if !parsed.HasValue {
        throw new FormatException()
    }

    return parsed.Value + parsed     // the unwrap, then the narrowed read — no NL907
}
```

The narrowing is a fact about the value, not a new type for the name: `parsed` is still declared
`int?`, so `parsed = null` below the guard is legal and ends the narrowing, as any write does.

**A name `Nullable<T>` declares binds on the nullable; every other name binds on `T`.** The two
types share three names — `ToString`, `Equals` and `GetHashCode`, which `Nullable<T>` overrides —
and those are the nullable's, exactly as they are in C#. All three are null-safe — for an ABSENT
value `v.ToString()` is `""`, `v.GetHashCode()` is `0`, and `v.Equals(other)` is true only when
`other` is null as well; none of them throws. Nothing else is on that surface, so `v.CompareTo(3)`
reads `int`'s own overloads, and `v.GetType()` is
`object`'s — it boxes, and boxing an absent nullable produces a null reference, so the compiler
reports the dereference ([NL905](./errors/NL905.md)) the program really would hit.

```n#
func Describe(v: int?): string? {
    return v.ToString()        // Nullable<int>.ToString() — "" when absent, and never a throw
}
```

`==` and `!=` are **lifted** over a nullable value type: two absent values are equal, an absent one
differs from every present one, and the answer is a plain `bool` rather than a `bool?`. One side may
be the non-nullable type.

```n#
age: int? = null
same := age == 25          // bool — false, and false again for `age == 0`
absent := age == null      // the null comparison, unchanged

ready: bool? = TryLoad()   // a lifted boolean
if ready == true {         // true ONLY when there IS a value and it is true
    // ...
}
```

That is the spelling a lifted boolean is tested with, and it narrows exactly like the boolean it
compares: `c == true` proves what `c` proves, `c == false` proves the mirror, and the two `!=`
spellings swap the branches. When the operand crosses a `?.`, only the branch the comparison
*decided* proves anything — `map?.TryGetValue(key, out value) == true` holds only when `map` was
non-null **and** the call answered true, so that branch narrows both `map` and `value`, while its
other branch is a disjunction and proves neither.

### Lifted Operators

The arithmetic (`+ - * / %`), bitwise (`& | ^`), shift (`<< >>`), comparison (`< > <= >=`) and unary
(`- ~ !`, `++`, `--`) operators are all **lifted** over a nullable value type, following C# §12.4.8.
Wherever the operator exists for `T`, it exists for `T?`, and one side may be the plain `T`.

```n#
age: int? = LoadAge()

next := age + 1            // int?  — absent when `age` is absent
doubled := age * 2         // int?
mask := flags & 0xFF       // int?  — the bitwise family lifts too
inverted := -age           // int?  — absent in, absent out
```

Two result shapes, because C# has two:

- **Arithmetic, bitwise, shift and unary** answer the **lifted** type. `int? + int` is an `int?`, and
  it is absent exactly when an operand was absent.
- **An ordering comparison answers a plain `bool`.** `a < b` is **false** when either side is
  absent — not absent — so the comparison is always decided. That also means `!(a < b)` is *not*
  `a >= b` once either side can be absent: with an absent operand **both** are false.

Only the *presence test* is lifted, never the arithmetic. Both operands are always evaluated, left
before right — a lifted operator does not short-circuit — division by a **present** zero still throws
`DivideByZeroException`, and a lifted `+` inside `checked(...)` still throws `OverflowException` on a
present overflow. An absent operand answers before the arithmetic runs, so neither throws then.

`++`, `--` and the compound forms read and write back the same `T?` storage: stepping an absent
`int?` leaves it absent rather than making it `1`.

```n#
count: int? = LoadCount()
count++                    // still absent if it was absent
count += 5                 // int? — absent stays absent
```

User-defined operators lift the same way. `decimal?`, `TimeSpan?`, a struct **you** declare, and any
other value type that declares `op_Addition`, `op_LessThan` or `op_Equality` gets the lifted form of
each; a nullable enum lifts its bitwise operators through the underlying type and keeps the enum as
the result.

```n#
elapsed: TimeSpan? = Measure()
total := elapsed + TimeSpan.FromSeconds(1)   // TimeSpan?
access: Access? = LoadAccess()
combined := access | Access.Write            // Access?

struct Cents {
    Value: int

    static func operator +(a: Cents, b: Cents): Cents => new Cents { Value: a.Value + b.Value }
}

owed: Cents? = LoadOwed()
billed := owed + new Cents { Value: 5 }      // Cents? — absent when `owed` is absent
```

#### Three-valued `bool?` logic

`&` and `|` over `bool?` follow C# §12.14's three-valued table rather than the ordinary lift: an
absent operand does **not** make the answer absent when the other operand already decides it.

| `a` | `b` | `a & b` | `a \| b` |
| --- | --- | --- | --- |
| `true` | `true` | `true` | `true` |
| `true` | `false` | `false` | `true` |
| `true` | `null` | `null` | `true` |
| `false` | `null` | `false` | `null` |
| `null` | `null` | `null` | `null` |

`^` has no such shortcut — an exclusive-or needs both values — so it is the ordinary lift.

`&&` and `||` are **not** lifted, and C# refuses them over `bool?` for the same reason: a
short-circuiting operator has to decide whether to evaluate its right side from the left side alone,
and an absent left side cannot answer that. Say what an absent value means first — `ready == true`,
`ready != false` or `ready ?? false` — or use the non-short-circuiting `&` and `|`, which evaluate
both sides and answer from the table above.

A bare `null` operand is **not** a lift: `null + 1` needs a `T?` *type*, and the null literal has
none, so it stays an error. Nothing in the lifted family is constant-folded — `(age ?? 0) + 1`
remains the way to say "treat absent as zero".

### Null-conditional Operator

`a?.B` evaluates `a` once and reads `B` only if it is not null; if it is, the **whole chain to the
right of the `?`** is skipped and the expression is null. That is why `user?.Address.City` never
throws even when `Address` is a plain access: once `user` is null, nothing after the `?` runs.

```n#
user: User? = GetUser()
name := user?.Name           // string?  — null if user is null

// Chaining: null anywhere on the way is null at the end
city := user?.Address?.City

// Calls too
text := user?.ToString() ?? "anonymous"
```

The result is **lifted**: reading a member whose type is a value type gives you the nullable of it,
because "no value" has to be expressible.

```n#
length := user?.Name?.Length      // int?, not int
count := (user?.Name?.Length) ?? 0
```

The lift belongs to the **whole chain**, not to the link that carries the `?`. Everything written to
the right of a `?` is a continuation of the same expression: it never runs with a null receiver, so
it is not a null dereference, and it is the chain's own result that ends up lifted.

```n#
count := snapshot?.Units.Count    // int?  — `.Count` is part of the chain, not a dereference of it
total := snapshot?.Units.Count ?? 0
first := snapshot?.Units[0]       // int?  — an index continues the chain too
trimmed := snapshot?.Name.Trim()  // string? — an invocation the `?` guards is lifted as well
```

Parentheses end a chain, exactly as they read: in `(user?.Address).City` the `?` guards only the
first access, and the second one runs on whatever that produced — so the member after the
parenthesis IS an ordinary dereference of a maybe-null value, and has to be guarded on its own.

`?.` also works on a nullable value (`when?.Year` on a `DateTime?` reads `Year` off the value when
there is one) and on an unconstrained type parameter, where it means the same thing for both kinds of
instantiation — never null for a value one, a real check for a reference one:

```n#
struct Box<T> {
    Value: T

    constructor(value: T) {
        Value = value
    }

    override func ToString(): string => Value?.ToString() ?? "<none>"
}
```

Writing `?` on a plain, non-nullable value (`5?.ToString()`) is rejected: there is no null to test for.

### Null checks instead of null-forgiving

N# does not use null-forgiving `!` as an escape hatch. Prefer a direct check, `??`, or `match` so the proof stays in the code:

```n#
optionalName: string? = GetName()

if optionalName != null {
    // `optionalName` is narrowed to `string` in this block.
    name: string = optionalName
}

displayName := optionalName ?? "anonymous"
```

`null!`, `default!`, and blind `.Value` access are not N# style. Replace suppression with explicit nullable handling.

### Guard clauses narrow everything after them

A branch that the flow can never come back from hands what follows it the fact the branch it did not
take proved. `return` and `throw` do that, and so do `break` and `continue` — the branch is gone
either way, so the code after the `if` is reached only when the condition was false:

```n#
func TotalLength(items: string?[]): int {
    total := 0
    for item in items {
        if item == null {
            continue
        }

        // `item` is `string` here — the only way to reach this line is past the guard.
        total = total + item.Length
    }

    return total
}
```

The jump has to leave *this* branch, not something inside it. A `break` written inside a loop or a
`switch` that is itself inside the branch belongs to that loop or that switch, so the branch is still
there afterwards and nothing is narrowed:

```n#
if item == null {
    switch mode {
        case 1 => break     // leaves the `switch`, not the `if`
        default => break
    }
}

length := item.Length       // still an error: `item` is maybe-null
```

A `continue` in that same position *does* narrow, because it belongs to the enclosing loop, which is
outside the branch.

### `assert` narrows everything after it

An `assert` that fails throws, so the statement after it is reached only on the path where its
condition held — which is the guard clause `if !cond { throw }` written the other way round. It
proves exactly what an `if` proves in its then-branch, using the same vocabulary:

```n#
found := items.FirstOrDefault()

assert found != null            // `found` is `Query` from here on
name := found.Name

assert left != null && right != null      // an `&&` chain proves both halves
assert value is string text               // the pattern binds `text` and narrows it

found: Entry? = default
assert map.TryGetValue(key, out found)    // the call's own `[MaybeNullWhen(false)]` applies
label := found.Label
```

The assert's **message**, when it has one, is not narrowed: it is the expression evaluated when the
assert fails, which is the path where the condition did not hold.

### A call can be the guard

`[DoesNotReturnIf(bool)]` on a parameter says the call returns only when that argument took the other
value, which makes the call a guard clause the signature spells — `Debug.Assert(cond)` is
`[DoesNotReturnIf(false)] bool condition`. The statement after the call is narrowed by exactly what
the argument proved:

```n#
func require([DoesNotReturnIf(false)] condition: bool, message: string) {
    if !condition {
        throw new ArgumentException(message)
    }
}

func lengthOf(text: string?): int {
    require(text != null, "text is required")
    return text.Length          // `text` is `string` from here on
}
```

`[DoesNotReturn]` on the whole signature is the unconditional form: a call to such a member ends the
path it is written on, so a value function may end in one and a statement after one is dead code.
See [Functions](functions.md#a-signature-that-never-returns).

### A narrowed `T?` is read as its `T`

Narrowing is not only a type-check: the compiler emits `Nullable<T>.Value` at the narrowed read, so
arithmetic, a return, an argument, an annotated local and a member of a `?`-lifted tuple all run on
the unwrapped value.

```n#
func addOne(value: int?): int {
    if value == null {
        return 0
    }

    return value + 1                    // the narrowed read, as an `int`
}

func lineOf(found: (Uri: string, Line: int)?): int {
    if found == null {
        return -1
    }

    return found.Line                   // the tuple's own element, past the unwrap
}
```

Writing to the name ends the narrowing, and so does a loop body that writes it — the next iteration
sees whatever the last one left. The four shapes that lower the nullable *themselves* —
`value == null`, `value ?? 0`, `value.HasValue`, `value.Value` — keep the `Nullable<T>` and stay
legal on a narrowed name.

**A narrowed property PATH is narrowed the same way.** `h.Slot` is a nullable the flow can prove,
so past a guard the bare `h.Slot` is READ as its `int` — `h.Slot + 1`, `return h.Slot` and
`Twice(h.Slot)` all run on the unwrapped value — while `h.Slot.Value` is the unwrap and
`h.Slot.GetValueOrDefault()` is the nullable's own member, exactly as they are for a narrowed local.
`this.Slot`, `h.Next.Slot` and a struct-typed `h.Where` narrow the same way. Writing the path or any
prefix of it (`h = other`, or passing `h` by `ref`/`out`) ends it.

```n#
class Holder {
    Slot: int?
}

func slotOrMinusOne(h: Holder): int {
    if h.Slot == null {
        return -1
    }

    return h.Slot.Value + 1             // the unwrap, then the narrowed read
}

func slotPlusOne(h: Holder): int {
    if h.Slot == null {
        return 0
    }

    return h.Slot + 1                   // the bare path IS the narrowed `int`
}
```

### A generic member's nullability follows its type argument

When you read a member of a constructed generic whose declared type is a bare type parameter, the
answer's nullability is the **type argument's** — not "maybe, because a `T` could be anything":

```n#
func Describe(box: Lazy<string>, pending: Task<string>): int {
    // `Lazy<T>.Value` and `Task<T>.Result` are declared `T`, and the argument is `string`.
    return box.Value.Length + pending.Result.Length
}

func DescribeNullable(box: Lazy<string?>): int {
    // Here the argument is `string?`, so the guard is required.
    value := box.Value
    if value == null {
        return 0
    }

    return value.Length
}
```

The same rule reaches lambda parameters — the parameter of a `Predicate<string>` is `string`, so
`items.FindAll(s => s.Length > 0)` needs no check inside the lambda.

A member that annotates the position itself keeps its `?` through the substitution, however
non-nullable the argument is:

```n#
func FirstLongWord(items: List<string>): string {
    // `List<T>.Find` returns `T?`, so this needs a check even though the argument is `string`.
    found := items.Find(s => s.Length > 2)
    return found ?? ""
}
```

`Enumerable.First` follows the argument; `Enumerable.FirstOrDefault`, `Enumerable.LastOrDefault`,
`List<T>.Find` and a `Dictionary<K, V>.TryGetValue` `out` value are all annotated and stay maybe-null.

### `T?` on a type parameter is an annotation, and a value argument erases it

That `?` is a **reference** annotation. It says "may be the default", it has no runtime form, and a
value type substituting the parameter erases it — so the same `FirstOrDefault` that is maybe-null
over a `List<string>` is a plain `DateTime` over a `List<DateTime>`:

```n#
func LatestYear(moments: List<DateTime>): int {
    // `DateTime` is a value type, so the `?` is gone: there is no absent value to guard, and an
    // empty list answers `default(DateTime)`.
    return moments.LastOrDefault().Year
}

func LatestWord(words: List<string>): string {
    // `string` is a reference type, so the `?` stays and the guard is required.
    found := words.LastOrDefault()
    return found ?? ""
}
```

**Your own generic functions and types spell the same two things.** An unconstrained `T?` is that
annotation; `where T : struct` is a real `Nullable<T>`:

```n#
func FirstOrDefaultOf<T>(items: T[]): T? {
    if items.Length > 0 {
        return items[0]
    }

    return default                       // `default`, not `null` — `T` may be a value type
}

func FirstOrAbsent<T>(items: T[]): T? where T : struct {
    if items.Length > 0 {
        return items[0]
    }

    return null                          // a real `Nullable<T>`, so `null` is one of its values
}

func firstNumber(values: int[]): int {
    found := FirstOrAbsent(values)       // int? — the constraint made it a real Nullable<int>
    if found == null {
        return -1
    }

    return found.Value
}

func Count(values: int[]): int {
    return FirstOrDefaultOf(values)      // int — the annotation erased
}

func Name(names: string[]): string {
    return FirstOrDefaultOf(names) ?? "" // string? — the annotation survived
}
```

Passing `null` to an unconstrained `T?` parameter that a value argument has closed is an error, for
the same reason: the parameter is an `int`, and `null` is not one.

Inside such a declaration the parameter's own `T?` has `Nullable<T>`'s full surface, because the
`where` clause is what says it is one:

```n#
func presenceOf<T>(a: T?): bool where T : struct {
    return a.HasValue                    // and `a.GetValueOrDefault()`, and `a.Value` past a guard
}
```

## Type Aliases

Create transparent type aliases (interchangeable with the underlying type):

```n#
type UserId = int
type StringDict = Dictionary<string, string>
type Callback = Func<void>
```

Type aliases are compile-time only — they do not create a distinct runtime type.

`type` is a **contextual** keyword: it is a keyword only at the head of one of these declarations —
the word, a name, and `=` — and an ordinary identifier everywhere else, so a member, a parameter, a
local, a loop variable and a declaration may all be named `type`. See
[`type` is a contextual keyword](language-tour.md#type-is-a-contextual-keyword).

## Newtypes (Branded Types)

Create **distinct wrapper types** that prevent accidental type confusion:

```n#
type UserId = newtype int
type OrderId = newtype int
type Email = newtype string
```

Unlike type aliases, newtypes are **not interchangeable** with their underlying type:

```n#
id := UserId(42)           // Call-style construction
let other = new UserId(7)  // `new` form is equivalent
let raw: int = id.Value    // Explicit unwrapping

// These are compile errors:
// let x: int = id          // ERROR: UserId is not int
// let y: UserId = 42       // ERROR: int is not UserId
// let z: OrderId = id      // ERROR: UserId is not OrderId
```

Newtypes emit concrete `readonly record struct` wrappers for .NET interop, giving
public consumers value equality, `ToString()`, and familiar value semantics.

> **Construction:** Both the call-style shorthand `UserId(42)` and the explicit
> `new UserId(42)` are supported and produce identical IL.

## Complete Example

Here's a complete example demonstrating various type features:

```n#
import System
import System.Linq
import System.Collections.Generic

package TypesExample

// Enum
enum Status {
    Active = "active",
    Inactive = "inactive"
}

// Duck interface
duck interface IIdentifiable {
    Id: Guid { get; }
}

// Record
record Address {
    Street: string
    City: string
    State: string
    ZipCode: string
}

// Class with primary constructor
class Person(id: Guid, name: string, age: int) : IIdentifiable {
    Id: Guid = id
    Name: string = name
    Age: int = age
    Address: Address?

    func describe(): string =>
        $"{Name}, {Age} years old (ID: {Id})"
}

// Union
union Result<T> {
    Success { value: T }
    Failure { error: string }
}

// Generic class with constraints
class Repository<T> where T : IIdentifiable {
    items: List<T> = new List<T>()

    func Add(item: T) {
        items.Add(item)
    }

    func GetById(id: Guid): Result<T> {
        found := items.FirstOrDefault(i => i.Id == id)
        return match found {
            null => new Result.Failure<T> { error: "Not found" },
            _ => new Result.Success<T> { value: found }
        }
    }
}

func main() {
    // Create a repository
    repo := new Repository<Person>()

    // Create a person
    person := new Person(Guid.NewGuid(), "Alice", 30) {
        Address: new Address {
            Street: "123 Main St",
            City: "New York",
            State: "NY",
            ZipCode: "10001"
        }
    }

    // Add to repository
    repo.Add(person)

    // Retrieve and match
    result := repo.GetById(person.Id)
    match result {
        Result.Success { value: p } => {
            Console.WriteLine($"Found: {p.describe()}")
            if p.Address != null {
                Console.WriteLine($"Lives in: {p.Address.City}")
            }
        },
        Result.Failure { error: e } => {
            Console.WriteLine($"Error: {e}")
        }
    }
}
```

## Next Steps

- **[Pattern Matching](pattern-matching.md)** - Deep dive into pattern matching with unions and more
- **[Functions Guide](functions.md)** - Learn about functions, lambdas, and async

## Resources

- [Project README](https://github.com/schneidenbach/nsharplang/blob/main/README.md)
- [Examples](/examples/)
