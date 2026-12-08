---
sidebar_label: Functions
title: Functions
---

# Functions in N#

This guide covers functions, lambdas, async programming, and advanced function features in N#.

## Table of Contents

- [Basic Functions](#basic-functions)
- [Function Parameters](#function-parameters)
- [Return Types](#return-types)
- [Lambda Expressions](#lambda-expressions)
- [Async Functions](#async-functions)
- [Generic Functions](#generic-functions)
- [Expression-Bodied Members](#expression-bodied-members)
- [Local Functions](#local-functions)

## Basic Functions

Functions are declared with the `func` keyword:

```n#
func greet(name: string) {
    Console.WriteLine($"Hello, {name}!")
}

func add(a: int, b: int): int {
    return a + b
}
```

Functions that return a value must declare that return type. Omitting the return type means the function returns `void`.

### Visibility

Functions follow N#'s convention-based visibility, and the unit of privacy is the **namespace, not
the file**. A `camelCase` top-level function is visible to every file that declares the same
namespace — splitting a namespace across files is the ordinary way to write one — and to nothing
outside it. Naming it from another namespace is [NL308](errors/NL308.md), whether or not that
namespace imported yours.

```n#
// Public function (PascalCase) — visible everywhere, exported from the assembly
func ProcessData(input: string): string {
    return input.ToUpper()
}

// Namespace-private function (camelCase) — visible to every file of this namespace
func validateInput(input: string): bool {
    return !string.IsNullOrEmpty(input)
}

// Interop escape hatches when a .NET boundary really needs them
internal func InternalMethod() { }
protected func ProtectedMethod() { }

// Do not write public/private in ordinary N#; casing carries that meaning.
```

A second file of the same namespace needs no import and no qualification to call either of them:

```n#
// FILE Validate.nl
namespace App.Text

func validateInput(input: string): bool {
    return !string.IsNullOrEmpty(input)
}
```

```n#
// FILE Process.nl — same namespace, different file
namespace App.Text

import System.Collections.Generic
import System.Linq

func ProcessAll(inputs: List<string>): List<string> {
    return inputs.Where(validateInput).ToList()     // the method group resolves too
}
```

### Which namespace a free function belongs to

A top-level `func` belongs to the namespace its file declares, exactly as a `class` does. Two files
in **different** namespaces may each declare a `Helper`, and neither hides the other:

```n#
// FILE reporting.nl
namespace Reporting

func Helper(): string {
    return "reporting"
}

func Describe(): string {
    return Helper()          // Reporting.Helper
}
```

```n#
// FILE dashboard.nl
namespace Dashboard

func Helper(): string {
    return "dashboard"
}

func Describe(): string {
    return Helper()          // Dashboard.Helper — a different function
}
```

A bare call is looked up in exactly the order a bare **type** name is
([NL209](./errors/NL209.md) describes the same order):

1. the calling file's own declarations, whatever their casing;
2. the file's own namespace — whatever the casing there, too;
3. each **enclosing** namespace outward, ending at the global namespace — exported declarations only;
4. the file's `import`s, in import order — exported declarations only. Two imports that both supply
   the name is [NL209](./errors/NL209.md), and the file has to drop one of them.

A camelCase top-level function is **namespace-private**: every file that declares the same namespace
reaches it with no import and no export, and no other namespace does — the same rule a camelCase
`class` follows. A visibility word overrides the casing in both directions, as everywhere else in
N# — `public func helper()` is reachable from other namespaces and `internal func Helper()` is not.
Unlike types, a free function is *not* auto-discovered across namespaces — `import` the namespace
that declares it.

A namespace may declare a free-function overload group across all the files of a project. Each
overload must have distinct parameter types or arity; two files of `namespace Reporting` that both
declare `func Helper()` with the same signature produce [NL306](./errors/NL306.md), reported in each
file and naming the other. A caller in one file sees distinct overloads from the other files in that
namespace, and overload selection uses the same analyzer binding as calls to methods. The same
signatures in two different namespaces are separate groups, and a folder of standalone scripts with
no `project.yml` is not one program, so its files never collide.

**A referenced assembly's free functions take the same walk.** A namespace's free functions are its
members wherever they were compiled, so a library's `func Helper()` in `namespace Reporting` is
reached by a bare `Helper()` from a program that references the library — through step 3 when the
caller sits inside `Reporting`, through step 4 when it imports it, and from anywhere when the
library declares it in the global namespace. At one step a function of the program's own source
wins over a referenced one of the same name, and a referenced one at a nearer step wins over a
source one further out. Only what the library exports is reachable: a camelCase free function is
namespace-private there and invisible to every other assembly.

### A member and free function with the same bare name are ambiguous

Inside a class, struct or record, a bare name is ambiguous when both the enclosing type's member
group and a visible free-function group can serve the written position. N# reports
[NL209](./errors/NL209.md) by simple name, before checking call arguments, so overload applicability
does not choose which group the bare name means.

```n
namespace Probe

func Label(): string => "free"

class Widget {
    func Label(): string => "member"

    func Show(): string => this.Label()      // member — make the receiver explicit
    func ShowFree(): string => Probe.Label() // free function — qualify its namespace
}
```

The diagnostic names both declarations and offers both edits: `this.Label()` for the member and
`Probe.Label()` for the free function. A member group includes own and inherited members, instance
and static members, and members found in referenced base types. A visible free function may come
from the same namespace, an imported namespace, or a referenced assembly. A field or property can
compete at a call only when its type is a delegate; a non-delegate field or property leaves the free
function as the call target. A bare read of a field or property does compete with the function's
method group, as does a read of a method group. Inside lambdas and local functions written in a member
body, the enclosing type still applies.

Write positions do not compare the name with a free function: assignment and compound-assignment
targets, `++`/`--` operands, `ref`/`out` targets, and object or record initializer member names name
storage members. A local variable, parameter, or local function keeps shadowing as before.

There is no ambiguity when only one side exists, outside a type, or when a local variable, parameter
or local function shadows the name. Explicit receivers and qualification select a side directly:
`this.Label()` selects an instance member, `base.Label()` selects a base member, and
`Probe.Label()` selects the free function. A static type-qualified spelling such as
`Widget.Label()` selects that type's static member.

When the colliding free function is in the current namespace, qualify it with that namespace, such as
`Probe.Label()` from inside `Probe.Widget`. A global-namespace function uses its emitted `Program`
holder, such as `Program.Label()`.

`object`'s implicit members do not create a collision for a source type without an explicit base.

### What a free function looks like from .NET

Free functions are emitted as **static methods on a `Program` class inside their own namespace**, so
`func Helper()` in `namespace Reporting` is `Reporting.Program.Helper` and the same spelling in
`namespace Dashboard` is `Dashboard.Program.Helper`. A file that declares no namespace puts its
functions on the global `Program`. A C# consumer calls them the obvious way:

```csharp
var text = Reporting.Program.Helper();
```

Only namespaces that actually declare free functions (or whose bodies need a home for a lifted
lambda) get a holder, so a library does not grow an empty global `Program`.

**Your own `class Program` keeps its name.** If the namespace already declares a type called
`Program`, the holder yields and is spelled `<Program>` instead — a name no N# source can write, so
it is always free. Nothing is rejected, and your type's CLR name is untouched; only the place a C#
consumer reaches the free functions changes.

## Function Parameters

### Basic Parameters

```n#
func calculate(x: int, y: int, operation: string): int {
    return match operation {
        "add" => x + y,
        "subtract" => x - y,
        "multiply" => x * y,
        _ => 0
    }
}
```

A long parameter list may be wrapped one parameter per line, and any modifier (`ref`, `out`, `in`,
`params`, `this`) may start its line. Each wrapped line must be indented past the line that opened the
list, and the list takes no trailing comma. `nlc format` writes a wrapped list back in this shape, and
wraps a call's argument list the same way:

```n#
func tryTake(
    queue: Queue<int>,
    ref taken: int,
    out value: int
): bool {
    ...
}
```

### Optional Parameters

```n#
func greet(name: string, greeting: string = "Hello"): string {
    return $"{greeting}, {name}!"
}

// Usage
message1 := greet("Alice")              // "Hello, Alice!"
message2 := greet("Bob", "Hi")          // "Hi, Bob!"
```

A default is a **constant**: it is stored in the parameter's metadata and copied into every call
that leaves the argument out, exactly as C# does it. Any constant of the parameter's type works —
every integral, floating, `char`, `bool`, `string` and `decimal` literal (signed or not), `null` for a
reference or nullable parameter, and `default` for the type's zero value:

```n#
import System

func page(size: byte = 50, offset: long = 0, cursor: string? = null): string {
    from := cursor ?? "start"
    return $"{from}:{size}@{offset}"
}

func pad(text: string, fill: char = ' ', width: int = -1): string {
    return width < 0 ? text : text.PadLeft(width, fill)
}

func price(amount: decimal, rate: decimal = 0.2m): decimal {
    return amount * (1m + rate)
}

func shifted(start: DateTime = default, days: int? = null): DateTime {
    return start.AddDays(days ?? 0)
}

func main() {
    print page()                 // start:50@0
    print pad("7", width: 3)     // "  7"
    print price(10m)             // 12.0
    print shifted().Year         // 1
}
```

A literal follows the same rule as any other assignment, so `size: byte = 50` is a `byte` and
`size: byte = 300` is a type mismatch ([NL202](./errors/NL202.md)) on the default; so are
`n: int = null` (write `n: int? = null`, or `= default` for `0`) and `ratio: float = 2.5` (write
`2.5f`). An enum parameter accepts a named member of the same enum, including enums from
referenced assemblies with any CLR integer backing type. The literal `0` is every enum's zero
(`flags: Options = 0`). A value read at run time
— `DateTime.MinValue`, `TimeSpan.Zero`, a call — is not a constant and is
[NL410](./errors/NL410.md); `= default` is the constant spelling of a struct's zero value.

C# and every other .NET consumer see these defaults: each one is written as the `Constant` row C#
writes for it (`[Optional]` plus `[DecimalConstant]` for a `decimal`), so a C# caller can omit the
argument too.

Enum members are compile-time constructor defaults too. The enum owner is bound
where the constructor is declared, so imports at a call site cannot change it.

```n#
enum DeliveryMode {
    Standard,
    Express
}

class Quote {
    Mode: DeliveryMode

    constructor(mode: DeliveryMode = DeliveryMode.Standard) {
        this.Mode = mode
    }
}
```

### Params Arrays

```n#
func sum(params numbers: int[]): int {
    total := 0
    for num in numbers {
        total += num
    }
    return total
}

// Usage
result1 := sum(1, 2, 3)           // 6
result2 := sum(1, 2, 3, 4, 5)     // 15
```

### Params Collections

N# supports params with any collection type:

```n#
func process(params items: List<string>) {
    for item in items {
        Console.WriteLine(item)
    }
}

func analyze(params data: IEnumerable<int>): int {
    return data.Sum()
}
```

### Ref and Out Parameters

```n#
func tryParse(input: string, out result: int): bool {
    return int.TryParse(input, out result)
}

func increment(ref value: int) {
    value += 1
}

// Usage
x: int
if tryParse("42", out x) {
    Console.WriteLine($"Parsed: {x}")
}

count := 10
increment(ref count)
Console.WriteLine(count)  // 11
```

`value: &int` is another way to write `ref value: int`. It is the spelling [systems code](systems.md#spans-ref-struct-and-lifetimes)
uses. Both spellings are the same CLR `int&`, and they behave the same way in the body: a read gives
the caller's value and an assignment writes through to it. Either kind of parameter is passed on to
another by-reference parameter with `ref`. A bare argument is refused (NL202) and the error tells
you to write `ref` in front of it.

### `in` Parameters

`in` passes a value **by reference and read-only**. When an argument is compatible storage, the call
passes that storage's address. A bare argument that is not compatible storage — a literal, a call
result, or a value that needs conversion — is evaluated once, converted to the parameter's element
type, stored in a fresh call-site temporary, and passed by address. The callee still cannot change the
caller's value. Reach for `in` when a parameter is a large `struct` and copying it costs more than the
indirection — and only then, because for a reference type or a machine word it buys nothing.

```n#
struct Matrix {
    A: double
    B: double
    C: double
    D: double
}

func determinant(in m: Matrix): double {
    return m.A * m.D - m.B * m.C
}

// Usage — the word is OPTIONAL at the call site.
m := new Matrix { A: 1.0, B: 2.0, C: 3.0, D: 4.0 }
print determinant(m)
print determinant(in m)      // identical; the `in` just says it out loud
print determinant(new Matrix { A: 1.0, B: 2.0, C: 3.0, D: 4.0 }) // a temporary lives through this call
```

The `in` keyword on an argument requires storage: `determinant(in new Matrix { ... })` is refused
with NL103. Leave the modifier off to pass a value through a temporary. Writing `in` for a parameter
declared by value is an analysis error (NL202 for an N# source call, NL402 for a referenced call); the
diagnostic names the parameter and suggests removing `in`.

Three rules follow from "read-only":

- **The callee may not write to it.** Assigning the parameter, assigning one of its members, or
  changing one with `++`/`--` is [NL309](./errors/NL309.md). Copy it into a local if you need to
  change something.
- **It may not escape as a writable reference.** Passing an `in` parameter on as a `ref` or an `out`
  argument is the same NL309: the next callee would write storage this one promised not to.
- **It may not be captured** by a lambda or a local function, for the reason every by-reference
  parameter cannot be: the closure outlives the frame the reference points into.

`in` is not interchangeable with `out`, and it does not make a `ref` parameter optional: `ref` and
`out` must be written, and omitting either is refused. A `ref` argument can also bind to an `in`
parameter; the callee still sees it as read-only. N# reports [NL908](./errors/NL908.md), the same
advice as C# 12's CS9191, because writing `in` better describes the selected parameter. What `in` adds
is that *omitting* the modifier is fine — there is nothing for the word to warn a reader about,
because the callee cannot change what they passed.

When a call omits the modifier and both `Pick(value: T)` and `Pick(in value: T)` apply, the by-value
overload is better. Writing `in` selects the `in` overload and does not apply to a by-value parameter.
Writing `ref` makes an `in` overload applicable; when compared with a `ref` overload of the same
parameter type, both have the same effective ref-kind for better-function comparison. Constructors
follow the same applicability and better-member rules as methods:

```n#
class Choice {
    constructor(value: int) { }
    constructor(in value: int) { }
}

func Pick(value: int): int { return 1 }
func Pick(in value: int): int { return 2 }

value := 7
byValue := new Choice(value)    // constructor(value: int)
byIn := new Choice(in value)    // constructor(in value: int)
ordinary := Pick(value)         // Pick(value: int)
explicit := Pick(in value)      // Pick(in value: int)
```

In CLR metadata an `in` parameter is `&T` carrying `ParameterAttributes.In` and
`[IsReadOnlyAttribute]` — exactly what C# writes, so C# and F# consumers see an `in` parameter and not
a `ref` one. N# also reads that pair back: a referenced assembly's `in` method is callable, and hover
and signature help render it `in`.

**Current limits.** An `in` parameter on an **interface member** does not emit — which is true of
`ref` and `out` on an interface member too, so it is a by-reference limit rather than an `in` one. A
by-reference argument naming a **static field** does not emit either, for both `in` and `ref`; bind it
to a local first. An overload set that differs *only* by `in` versus by-value is not distinguishable
here, so do not write both.

#### Nullability across `out` and `ref`

The two modifiers differ in what the callee is allowed to assume, so they differ in what the caller
has to prove.

An **`out` argument's variable may have any nullability**. The callee has to assign it before it
returns and never reads what was there, so a `string?` variable is a legal `out string` argument —
and after the call the variable holds whatever the PARAMETER says it holds:

```n#
func trySplit(text: string, out head: string, out tail: string): bool { ... }

head: string? = default
tail: string? = default
if !trySplit(line, out head, out tail) {
    return head          // `string` here: the parameter is `out string`, so the callee left one
}
```

A parameter declared `out string?` leaves the variable maybe-null instead, and the caller checks it
as usual.

A **`ref` argument has to match in both directions**, because the callee can read the value as well
as write it. Passing a `string?` variable to a `ref string` parameter is an error (NL202) and so is
the reverse.

Nullability is the only thing `out` forgives. `int?` is `Nullable<int>` and `int` is not, so an
`int?` variable is not an `out int` argument in either spelling.

#### Saying more than the type can

A signature can also declare what it leaves behind, using the standard .NET nullability
postcondition attributes. N# reads them off .NET metadata and off its own declarations:

| Attribute | On | Means |
|---|---|---|
| `[NotNull]` | any parameter | the argument is not null once the call returns, on every path |
| `[MaybeNull]` | an `out`/`ref` parameter | the variable may be null afterwards |
| `[NotNullWhen(b)]` | any parameter | the argument is not null in the branch where the call returned `b` |
| `[MaybeNullWhen(b)]` | any parameter | the argument may be null in the branch where the call returned `b` |

```n#
import System.Diagnostics.CodeAnalysis

func tryLookup(entries: List<Entry>, label: string, [NotNullWhen(true)] out found: Entry?): bool {
    ...
}

found: Entry? = default
if tryLookup(entries, "alpha", out found) {
    return found.Label      // `found` is `Entry` here — the attribute said so
}
```

The branch an attribute does not name keeps whatever the declaration alone already said, which is
what makes the BCL's own spelling work: `Dictionary<K, V>.TryGetValue` declares
`[MaybeNullWhen(false)] out V value`, so the value is present in the `true` branch and maybe-null in
the `false` one. `string.IsNullOrEmpty` declares `[NotNullWhen(false)]`, so its argument is proved
non-null in the branch where it answered `false`:

```n#
func textLength(text: string?): int {
    if string.IsNullOrEmpty(text) {
        return 0
    }

    return text.Length      // `string` here
}
```

These read the same way through `&&` chains, through a negated guard (`if !tryLookup(...) { return }`)
and through a ternary, because they are ordinary flow facts once the call has produced them.

`[DoesNotReturn]` and `[DoesNotReturnIf]` are not read yet: a call to a method that never returns does
not currently end the flow that follows it.

## Return Types

### Explicit Return Types

```n#
func getAge(): int {
    return 25
}

func getName(): string {
    return "Alice"
}

func isValid(): bool {
    return true
}
```

### Void Functions

Functions without a return type implicitly return void:

```n#
func printMessage(msg: string) {
    Console.WriteLine(msg)
}
```

Returning a value from a void function is an error:

```n#
func answer() {
    return 42
}
```

Write `func answer(): int` when the function should return `42`.

### Where a body ends

A non-void function must return on every path. A loop does **not** count as returning, because it may
run zero times — so the `return` after the loop is the one that runs on the empty collection, and it is
required:

```n#
func firstOrFallback(values: List<int>): int {
    for value in values {
        return value
    }

    return -1
}
```

That shape emits: a loop body that never falls through is ordinary. So is the scan loop whose every
path either returns or `continue`s, in all four spellings (`for x in xs`, `for x in array`,
`for c in text`, and the counted `for i := 0; …`).

The one loop whose **end point is unreachable** is the endless one — a `while` whose condition is the
constant `true`, or a `for` with no condition — and only when no reachable `break` targets it. That
loop needs no return after it:

```n#
func attemptsUntil(threshold: int): int {
    attempt := 0
    while true {
        attempt = attempt + 1
        if attempt >= threshold {
            return attempt
        }
    }
}
```

### A signature that never returns

A function that always throws can say so with `[DoesNotReturn]`, and N# believes it: a call to such
a function **ends the path it is written on**, exactly as a `throw` does. The caller below needs no
`return` after the call, and a statement written after one is reported as unreachable (`NL312`).

```n#
import System
import System.Diagnostics.CodeAnalysis

[DoesNotReturn]
func fail(message: string) {
    throw new InvalidOperationException(message)
}

func pick(value: int): string {
    if value > 0 {
        return "positive"
    }

    fail("not positive")
}
```

This is stronger than C#, which reads the attribute only for its nullable analysis and still demands
a `return` after the call.

`[DoesNotReturnIf(bool)]` says the same thing about **one branch**: the call returns only when the
argument took the other value, so the code after it knows what the argument proved. It is a guard
clause the signature spells, and it narrows exactly as `assert` does.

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

Both attributes are read from a signature you declare and from one in a referenced assembly, and both
reach the emitted metadata. The annotation is a **contract**: a member that carries `[DoesNotReturn]`
and returns anyway throws an `InvalidOperationException` naming it, rather than silently falling out
of a function that promised a value.

One limit: at emission the attribute is read for members the project itself declares. A body whose
last statement is a `[DoesNotReturn]` call into a *referenced assembly* still type-checks and is
refused at emission — write a `throw` after it until that surface lands.

### Nullable Return Types

```n#
func findUser(id: int): User? {
    user := database.Find(id)
    return match user {
        null => null,
        _ => user
    }
}
```

### Multiple Return Values (Tuples)

```n#
func getDimensions(): (int, int) {
    return (1920, 1080)
}

// Usage
(width, height) := getDimensions()
Console.WriteLine($"{width}x{height}")
```

#### Named Tuple Elements

Name the elements to read them back by name instead of by position. The names are part of the
declared type, so callers can use either the names or positional deconstruction:

```n#
func minMax(values: int[]): (Min: int, Max: int) {
    low := values[0]
    high := values[0]
    for i := 1; i < values.Length; i++ {
        if values[i] < low {
            low = values[i]
        }
        if values[i] > high {
            high = values[i]
        }
    }
    return (low, high)
}

bounds := minMax([3, 1, 4])
Console.WriteLine($"{bounds.Min}..{bounds.Max}")   // by name

low, high := minMax([3, 1, 4])                     // or by position
```

Named tuple returns work the same way on free functions, static methods and instance methods:

```n#
class Sample {
    static func range(values: int[]): (Min: int, Max: int) => minMax(values)

    func shifted(values: int[], offset: int): (Min: int, Max: int) {
        bounds := minMax(values)
        return (bounds.Min + offset, bounds.Max + offset)
    }
}
```

A named tuple is a `System.ValueTuple` at the CLR level, so the underlying fields are still
`Item1` / `Item2` — `bounds.Min` and `bounds.Item1` are the same field.

#### Named Tuple Elements Across Assemblies

The names are not erased. Because a named tuple has no CLR identity of its own, every .NET language
records its element names in a `System.Runtime.CompilerServices.TupleElementNamesAttribute` on the
signature POSITION — the return parameter, a parameter, a field, a property — and N# both writes and
reads that attribute. So the names survive the assembly boundary in both directions:

- A **C# consumer of an N# library** sees `(int Min, int Max)`, not a bare `ValueTuple<int, int>`.
- **N# reading a C# library** resolves the C# side's declared names, so
  `SimdReductions.MinMaxInt32(...).Min` works as well as `.Item1` does.

The attribute is written for every position a named tuple appears in, including nested tuples and
tuples inside a generic argument, and it is omitted entirely when nothing is named:

```n#
func pair(): (Min: int, Max: int)                 // Min, Max
func nested(): (A: int, D: (B: int, C: int))      // A, D, B, C — the outer names come first
func inGeneric(): List<(Min: int, Max: int)>      // Min, Max
func positional(): (int, int)                     // no attribute at all
```

Element names are metadata, not identity — exactly as in C#. `(Min: int, Max: int)` and `(int, int)`
are the same type, a value flows freely between them, and a name mismatch is never an error:

```n#
let bounds: (int, int) = minMax([3, 1, 4])        // fine: names are not part of the type
let renamed: (Low: int, High: int) = minMax([3, 1, 4])
```

#### Naming Is Per Element

Names are chosen one element at a time, in a tuple type and in a tuple literal alike — there is no
"name all of them or none" rule:

```n#
func parsePart(parts: string[]): (string?, string, IsConstructor: bool) {
    last := parts[parts.Length - 1]
    return (null, last, IsConstructor: true)      // two positional elements, one named
}

row := parsePart(["System", "Ctor"])
Console.WriteLine($"{row.Item2} {row.IsConstructor}")
```

The `TupleElementNamesAttribute` records a positional element as an empty slot, so the shape above is
written `[null, null, "IsConstructor"]` — the same array a C# `(string?, string, bool IsConstructor)`
produces.

An element written `null` takes its type from the surrounding annotation, so the literal above is a
`(string?, string, bool)` rather than a tuple with an untyped first element. A tuple also converts to
another tuple element by element, wherever every element's conversion is one the CLR spells as
identity — names erased, and a nullable annotation over a reference type erased — so
`("a", "b", IsConstructor: true)` fits a declared `(string?, string, IsConstructor: bool)`. A
conversion that would have to rebuild the tuple (`(int, int)` to `(long, long)`, `(string, string)` to
`(object, object)`) is not performed.

A name the literal writes that the target type does not have is a label on that literal and nothing
more — the value's type is the declared one, and a mismatch is never an error, exactly as with a
mismatched variable annotation above.

#### `ValueTuple<...>` Is The Same Type

`System.ValueTuple<T1, T2>` and `(T1, T2)` are one type written two ways, exactly as in C#. Either
spelling may be used in any position, a value flows between them freely, and both answer the same
`System.ValueTuple` at the CLR level:

```n#
let written: ValueTuple<string, int> = ("a", 1)   // the ValueTuple spelling
let tupled: (string, int) = written                // the tuple spelling
let created: (string, int) = ValueTuple.Create("a", 1)
```

Element names are still an annotation on the position, so a `ValueTuple<...>` spelling simply
declares none. `ValueTuple<T>` — a one-element tuple — has no tuple syntax in N# or in C#, and keeps
its `Item1`.

The two spellings are interchangeable in **every** position, including nested inside a generic
argument and in a parameter or a return type:

```n#
func TakeRows(rows: List<ValueTuple<string, int>>): int => rows.Count

func Rows(): List<(string, int)> => new List<(string, int)>()

TakeRows(Rows())                                   // one type, two spellings
```

#### Element Names Are An Annotation, Never An Identity

Because element names have no CLR identity, two tuple types that differ **only** in their names are
one type. A value flows between them in every position — assignment, argument, return, `ref`, `out`,
and a generic argument — and each position keeps reading the names **it** declared:

```n#
func Bump(ref row: (Item: string, Count: int)) {
    row = (row.Item, row.Count + 1)
}

row: (Left: string, Right: int) = ("a", 1)
Bump(ref row)                                      // names differ; the type does not
Console.WriteLine(row.Right)                       // reads the name this position declared

groups := new Dictionary<string, (Item: string, Ranges: List<int>)>()
found: (Label: string, Lines: List<int>) = default
if groups.TryGetValue("k", out found) {
    Console.WriteLine(found.Lines.Count)           // and so does the `out` target
}
```

A tuple **literal** written without names converts to a named tuple type the same way; the names on a
literal are labels on a value, and the value's type is the declared one.

#### Where The Names Reach

A named tuple's element names follow the value wherever the declaring position can be found, not just
where the tuple is written directly:

```n#
rows: List<(Item: string, Count: int)> = new List<(Item: string, Count: int)>()
rows.Add(("c", 3))
Console.WriteLine(rows[0].Item)                   // out of an indexer

groups := new Dictionary<string, (Item: string, Ranges: List<int>)>()
Console.WriteLine(groups["k"].Ranges.Count)       // out of a dictionary's value position
Console.WriteLine(groups.Values.First().Ranges.Count)  // and through a chain that declares nothing

for group in groups.Values {                      // and onto a foreach variable
    Console.WriteLine(group.Item)
}
```

Storing a value in a **local** is not a place a name can be lost, so the same chain broken over
several statements reads exactly as the single expression does — which is what a generated or
translated body usually writes:

```n#
vals := groups.Values                             // declares no names of its own
first := vals.First()
Console.WriteLine(first.Ranges.Count)             // still the dictionary's value names
```

A **generic function's inferred return** is the argument it was inferred from, names and all, because
a tuple type includes its element names:

```n#
func Echo<T>(value: T): T => value

row: (Item: string, Count: int) = ("a", 4)
Console.WriteLine(Echo(row).Count)
```

Two parameter positions declared with the same type parameter cannot say which argument the result
came from, so such a call says nothing and the element is read positionally.

A **field** and a **property** may be declared with a tuple type, and their names are written to
metadata the same way a return's and a parameter's are:

```n#
class Holder {
    Pair: (Item: string, Count: int) = ("", 0)
    Bounds: (Min: int, Max: int) => (3, 9)
}

Console.WriteLine(holder.Pair.Item)
Console.WriteLine(holder.Bounds.Max)
```

A field or property is a **link** in the chain, not a dead end — a value read out of one carries the
names that member's written type declared:

```n#
class GroupHolder {
    Pairs: Dictionary<string, (Item: string, Ranges: List<int>)>
    Rows: (Item: string, Count: int)[]
}

Console.WriteLine(holder.Pairs["k"].Ranges.Count)
Console.WriteLine(holder.Rows[1].Item)
```

An **array** may have a tuple element type, like every other declared position, and its element names
ride on the declaring position just the same:

```n#
rows: (Item: string, Count: int)[] = [("a", 1), ("b", 5)]
rows[1] = ("cd", 7)
Console.WriteLine(rows[1].Item)
```

The one rule that decides all of this: names come from the position that DECLARED them, and a
receiver whose written type mentions the same tuple shape twice with different names cannot say which
position a value came from — that value is read positionally (`ItemN`).

#### Deconstruction

A tuple is unpacked into several names at once. `:=` DECLARES the targets; `=` writes targets that
already exist; `_` discards an element. The parenthesised and bare spellings are the same statement:

```n#
(item, count) := makeRow()        // declares item and count
item, count := makeRow()          // the same statement, written bare
(_, count) := makeRow()           // the first element is discarded

item := ""
count := 0
(item, count) = makeRow()         // writes the two names declared above
```

A type that is not a tuple deconstructs too, when it declares an accessible instance
`Deconstruct(out ...)` whose out-parameter count matches the target count — the rule C# applies. It
holds for a type from a referenced assembly and for one declared here alike, which is what makes a
dictionary walk read the way it should:

```n#
for pair in scores {
    (name, score) := pair          // KeyValuePair<string, int>.Deconstruct
    Console.WriteLine($"{name}: {score}")
}
```

A source that is neither a tuple nor deconstructable reports NL103, and so does a target count that
does not match the element count.

## Lambda Expressions

### Basic Lambda Syntax

```n#
// Single parameter
squared := numbers.Select(x => x * x)

// Multiple parameters
sum := values.Aggregate((acc, x) => acc + x)

// No parameters
getMessage := () => "Hello, World!"
```

### Lambda with Block Body

```n#
process := items.Select(item => {
    processed := item.Trim().ToUpper()
    return $"Processed: {processed}"
})
```

### A lambda's parameters keep their names

The method a lambda compiles to carries the parameter names you wrote, as C# does, so code that reads
a delegate's `Method` by reflection sees them. ASP.NET Core Minimal APIs depend on this: they bind
route values, query-string values and services to a handler's parameters **by name**.

```n#
import System
import Microsoft.AspNetCore.Builder

func routes(app: WebApplication) {
    app.MapGet("/todos/{id}", (id: int) => "todo " + id.ToString())                  // GET /todos/7
    app.MapGet("/sum/{a}/{b}", (a: int, b: int) => (a + b).ToString())                // GET /sum/2/3
    app.MapGet("/search", (term: string) => "searching " + term)                      // GET /search?term=x
}

handler: Func<int, int> = (value) => value + 1
print handler.Method.GetParameters()[0].Name    // value
```

**Where a lambda can be written directly as a handler.** `app.MapGet` and `app.MapPost` on a
`WebApplication` take a lambda with parameters as written above: the handler becomes the delegate its
written parameter types describe (`(id: int) => "…"` is a `Func<int, string>`), and a single
parameter written without a type is the request's `HttpContext`.

Other places whose parameter is typed `System.Delegate` do **not** accept a lambda literal yet:
`app.MapPut`, `app.MapDelete`, a route group's `MapGet` (`app.MapGroup("/api").MapGet(...)`), and
any other method taking `Delegate`, including one you write. For those, give the lambda a typed
`Func<>` or `Action<>` local first and pass the local — its parameter names are kept the same way:

```n#
import System
import Microsoft.AspNetCore.Builder

func moreRoutes(app: WebApplication) {
    update: Func<int, string> = (id: int) => "updated " + id.ToString()
    app.MapPut("/todos/{id}", update)                                                   // PUT /todos/3

    remove: Func<int, string> = (id: int) => "deleted " + id.ToString()
    app.MapDelete("/todos/{id}", remove)                                                // DELETE /todos/4

    api := app.MapGroup("/api")
    byId: Func<int, string> = (id: int) => "todo " + id.ToString()
    api.MapGet("/todos/{id}", byId)                                                     // GET /api/todos/5
}
```

A delegate you already hold can also be passed to `MapGet`/`MapPost` as `f as Delegate`.

### Type Inference in Lambdas

A lambda written without parameter types takes them from the delegate it is passed to. When the
method being called is generic, that delegate is itself part of what the call is inferring, and N#
resolves the two together the same way C# does — in two phases.

**Phase one fixes what the other arguments fix.** The receiver counts, and so does every argument
that already has a type of its own:

```n#
// `values` is a `List<string>`, so `Count<TSource>`'s `TSource` is `string`,
// and the predicate's parameter is a `string` before its body is read.
values.Count(value => value.Length > 0)
```

**Phase two reads each lambda whose parameter types are now known**, and that lambda's RESULT fixes
whatever type parameter stands in the delegate's return position:

```n#
// `word.Length` is an `int`, so `Select<TSource, TResult>`'s `TResult` is `int`
// and the call's own type is `IEnumerable<int>`.
words.Select(word => word.Length)
```

A lambda's result fixes the type parameter through whatever the result's type actually **is** — its
interfaces and its base chain included, and whether the type was declared in your project or read out
of a referenced assembly. A `List<TextEdit>` reaches a `Func<T, IEnumerable<TResult>>` because a
`List<T>` is an `IEnumerable<T>`:

```n#
// `Edits` may be a `List<TextEdit>`, an `IReadOnlyList<TextEdit>` or a referenced assembly's own
// collection; `TResult` is `TextEdit` either way.
allEdits := actions.SelectMany(action => action.Edits).ToList()
```

**A lambda with a BLOCK body takes part in phase two the same way**: its result is the type its
`return` statements give, so a block is never a reason to write the type argument out.

```n#
// `TResult` is `Span`, and the call is a `List<Span>` — the `return` inside the block is what
// says so.
spans := names.Select(name => {
    line0 := name.Length
    return new Span(line0, line0 + 1)
}).ToList()
```

Every `return` the block itself executes counts, wherever it is written — inside an `if`, a loop or a
`try` — and the result is the type they all reach: an identical type, the base one when a derived and
a base arm meet, and the others' type when one arm is `null`. A `return` written inside a **nested**
lambda or local function belongs to that body, not to this one. Two arms that share nothing report
the disagreement rather than picking one.

The two phases repeat until nothing changes, so one lambda may fix a type parameter that a later
lambda's parameters depend on. Each lambda folds into **its own** position — two lambdas fix two
different type parameters:

```n#
// `TKey` comes from the first lambda, `TElement` from the second:
// the result is a `Dictionary<string, int>`.
names.ToDictionary(name => name, name => name.Length)
```

A lambda whose parameter types are still unknown when the phases stop is an error
([`NL203`](./errors/NL203.md)) that names the parameter. Give it a typed home, or pass it where a
delegate type is expected:

```n#
handler: Func<int, int> = value => value + 1    // fine
stray := value => value + 1                     // ERROR NL203
```

The rules are not special to LINQ. Every generic method with a delegate parameter participates —
your own functions included — and a `Func<...>`, an `Action<...>`, a user-written delegate and an
`Expression<Func<...>>` all name the same signature:

```n#
func Apply<T, R>(items: List<T>, projection: Func<T, R>): List<R> {
    mapped := new List<R>()
    for item in items {
        mapped.Add(projection(item))
    }

    return mapped
}

lengths := Apply(words, word => word.Length)    // List<int>
```

**A method group is a lambda with its signature already written.** It folds into exactly the same
two positions, so anywhere a lambda is accepted a named function of the right shape is too:

```n#
func IsLong(value: string): bool => value.Length > 3

longOnes := words.Where(IsLong)
counted := words.Count(IsLong)
```

A method group may name a **method of the type you are writing in** — a static one from any of that
type's bodies, an instance one wherever `this` exists — and not only a top-level `func`:

```n#
class Symbols {
    static func Format(name: string): string => "<" + name + ">"

    static func FormatAll(names: List<string>): List<string> {
        return names.Select(Format).ToList()
    }
}
```

When the name has **several overloads**, the delegate the position wants picks one: exactly one
applicable method converts, and two is an ambiguity rather than a choice. A group whose parameter
admits more than the delegate's does still converts — a `func Format(name: string?)` is a
`Func<string, string?>`, because a parameter that admits null admits everything a non-null one does.

This works even when the delegate's **return** position is one of the things still being inferred.
The group's overloads are filtered by the delegate's input types — which the earlier arguments and
the receiver have already fixed — and the one survivor's return type is what the type parameter
takes:

```n#
class Widen {
    static func Of(value: int): long => value * 10
    static func Of(value: string): long => value.Length

    // `TSource` is `int` from the receiver, so `Of(int)` is the overload; its `long` return
    // is what makes the call a `long[]`.
    static func Longs(values: int[]): long[] => values.Select(Of).ToArray()
}
```

A method group may also name a **static method of any type**, including one from a referenced
assembly. The receiver there is a type rather than a value, so the delegate has no target to bind:

```n#
import System.IO

// `Directory.Exists` and `File.Exists` are method groups exactly as your own functions are.
existing := roots.Where(Directory.Exists).ToArray()
isEmpty: Func<string, bool> = String.IsNullOrEmpty
```

A group whose name is overloaded still picks the single applicable overload — `Int32.Parse` as a
`Func<string, int>` is `Parse(string)` — and a generic method (`Array.Empty<T>`) or one with a
`ref`/`out` parameter (`Int32.TryParse`) is not a method group a delegate position can take.

A method group may also be named through a **value**, and then the delegate is bound to that value:
the receiver is the delegate's target, so two receivers give two delegates, and a `virtual` method
binds the one the receiver actually has.

```n#
greeter := new Greeter("hi ")
greet: Func<string, string> = greeter.Greet    // bound to `greeter`
assert greet("bob") == "hi bob"

// Wherever a lambda is accepted, so is a receiver-bound group.
decorated := names.Select(greeter.Greet).ToList()
```

### When two arguments disagree only about `?`

A type parameter met by both `X` and `X?` is fixed to `X?`. The two are not a contradiction: `X`
converts to `X?` and `X?` does not convert back, so the nullable one is the type both arguments
reach — the same rule `flag ? value : null` uses to decide a conditional's type.

```n#
func AssertSame<T>(expected: T, actual: T) { /* ... */ }

severity: Level = Level.Error
reported: Level? = ReadSeverity()

AssertSame(severity, reported)     // T is `Level?`, and `severity` lifts into it
```

This applies wherever the type parameter is inferred, including generic methods declared in a
referenced assembly. It does not weaken the result: the position that was already nullable keeps its
nullability, and the one that was not is the one that widens.

### Any delegate type, not only `Func` and `Action`

A lambda converts to **whatever delegate type the position names**, and its `Invoke` is where that
signature is read from — the delegate's name is no part of the rule. Event-handler delegates,
`Predicate<T>`, `Comparison<T>`, `Converter<T, R>`, `EventHandler<T>` and a delegate a referenced
assembly declares all work the same way, in a declared local, at a delegate-typed parameter, and as a
constructor argument:

```n#
import System

cancelHandler: ConsoleCancelEventHandler = (sender, eventArgs) => {
    eventArgs.Cancel = true
}

ordering: Comparison<int> = (left, right) => right - left
Array.Sort(values, ordering)
Array.Sort(values, (left, right) => right - left)

longEnough: Predicate<string> = value => value.Length > 2
first := words.Find(longEnough)
```

A method group with exactly one signature also converts to a parameter typed `Delegate` or
`MulticastDelegate`, which name no signature of their own. It takes its **natural function type**, the
`Func`/`Action` its method spells (as in C# 10): `Register(Handlers.Twice)` passes a
`Func<int, int>`. An overloaded name has no natural type, and a call that has a concrete delegate
overload (such as `RequestDelegate`) still prefers it. `x as Delegate` is an ordinary reference
conversion.

A method group converts at exactly the same positions, by the same rule. N# has no `delegate`
declaration of its own: write `Func<...>` / `Action<...>` for a signature you name yourself, and use a
referenced assembly's delegate types where they are part of an API you are calling.

The type the delegate is closed over may be **one of your own**, including in a `void`-returning
position. A delegate's shape comes from its own definition, so an instantiation over a class or
struct this compilation is still writing names exactly the signature it says it does:

```n#
class PriceArgs {
    Symbol: string
    Price: int
    constructor(symbol: string, price: int) { Symbol = symbol  Price = price }
}

sink: Action<PriceArgs> = args => {
    print args.Symbol
}

expensive: Predicate<PriceArgs> = args => args.Price > 100
byPrice: Comparison<PriceArgs> = (left, right) => right.Price - left.Price
onChange: EventHandler<PriceArgs> = (sender, args) => {
    print args.Price
}
```

The element type of a library collection may be one of your own too. A lambda passed to
`List<PriceArgs>.Sort`, `Find` or `FindIndex` gets `PriceArgs` parameters, so it can pass them on to a
function that expects a `PriceArgs`:

```n#
prices.Sort((left, right) => Ranking.Score(left).CompareTo(Ranking.Score(right)))
```

#### Delegate creation expressions

A delegate creation expression `new D(...)` takes a single lambda or method group. The lambda
gets its parameter types from `D`, and the method group binds the overload that matches `D`:

```n#
func isNegative(x: int): bool => x < 0

negative := new Predicate<int>(x => x < 0)
increment := new Func<int, int>(x => x + 1)
byValue := new Comparison<int>((a, b) => a - b)
five := new Func<int>(() => 5)
fromMethod := new Predicate<int>(isNegative)
```

#### A lambda passed to an overloaded API

When a lambda is passed to an overloaded method or constructor, the analyzer decides which overload
applies, and so which delegate the lambda becomes, using the C# rules:

- The lambda must have the delegate's parameter count.
- A parameter whose type you wrote must be exactly the delegate's parameter type.
- An `async` lambda needs a delegate that returns a task.
- Every value the body returns must convert to the delegate's return type.
- Among the overloads that remain, a delegate that keeps the body's value is preferred.

A parameter declared as `System.Delegate` supplies no parameter types to a lambda. An implicitly
typed handler such as `app.MapGet("/health", async ctx => { ... })` gets `ctx` from the
`RequestDelegate` overload.

Code generation then uses that same overload. It does not make a second choice of its own:

```n#
Parallel.For(0, 10, i => queue.Enqueue(i))                  // Action<int>, the int bounds
Parallel.Invoke(() => first(), () => second())              // the params Action[] form
Enumerable.Range(0, 100).AsParallel().Select(x => x * 2)    // ParallelQuery<int>.Select
t := Task.Run(() => { return 7 })                           // Func<int>: an int is not a Task
timer := new Timer(_ => done.Set(), null, 10, -1)           // TimerCallback, the int periods
Parallel.For(0, 10, (i: long) => total.Add(i))              // Action<long>: the written type decides
```

A `params` method gets its expanded form (one lambda per array element) only when no normal form
applies. In the same way, a trailing optional parameter is filled with its default only when no
overload takes the arguments exactly as written. For example, `await query.ToListAsync()` passes the
default `CancellationToken`.

### Calling a delegate held in a member

A delegate stored in a field or a property is called through its owner exactly as a method is — the
name resolves to the delegate's value and the call is that delegate's `Invoke`:

```n#
class Handlers {
    Load: Func<int>
    Map: Func<int, int>
    Doubled: Func<int, int> => Map

    constructor(load: Func<int>, map: Func<int, int>) {
        Load = load
        Map = map
    }
}

func TotalThrough(handlers: Handlers): int {
    return handlers.Load() + handlers.Map(4) + handlers.Doubled(2)
}
```

A method of the same name wins over a field of that name, which is C#'s own member lookup. The value
read is the CURRENT one, so a handler replaced after the object was built is the handler that runs.

**A member that cannot be called does not hide a method of the same name.** `List<T>.Count` is an
`int` property and `Enumerable.Count<TSource>` is an extension method; only the second is
invocable, so both spellings mean what they say:

```n#
total := words.Count                        // the property
nonEmpty := words.Count(w => w.Length > 0)  // the extension
```

Writing `()` after a member whose value is not a delegate is [`NL413`](./errors/NL413.md).

**Any expression whose value is a delegate can be called where it stands** — a call's own result, an
element of a list, a ternary. The argument list applies to the value, not to a name:

```n#
func Make(prefix: string): Func<string, string> {
    return s => prefix + s
}

greeting := Make("hello, ")("world")   // call the delegate `Make` handed back
first := handlers[0](event)            // and the one the list holds
```

```n#
// Explicit types
convert := items.Select((string s) => int.Parse(s))
```

### Passing a lambda to a framework method

You can pass a lambda directly to a .NET method that accepts a delegate. The method's signature
provides the parameter and return types for the lambda.

```n#
import System.Collections.Concurrent
import System.Linq
import System.Threading.Tasks

func Squares(n: int): int {
    seen := new ConcurrentQueue<int>()
    Parallel.For(0, n, i => seen.Enqueue(i * i))   // Parallel.For(int, int, Action<int>)
    return seen.Count
}

func Doubled(): int => Enumerable.Range(0, 100).AsParallel().Select(x => x * 2).Sum()
```

A lambda can capture a local that holds an object and still let the enclosing body change that
object's members. Writing `job.Output = "..."` changes the object, not the variable `job`, so the
lambda and the body keep sharing the same object.

```n#
func Run(job: Job) {
    worker := Task.Run(() => Fill(job))
    worker.Wait()
    if job.Output == "" {
        job.Output = "empty"
    }
}
```

If an inline lambda in a generator or async body reports [`NL103`](./errors/NL103.md), try assigning
it to a local with an explicit delegate type before passing it. Methods that take expression trees,
such as Entity Framework's `HasKey(p => p.Id)`, require expression-tree lowering.

### Lambda Without Parentheses (Single Parameter)

```n#
// Single parameter can omit parentheses
filtered := items.Where(x => x > 10)
mapped := names.Select(name => name.ToUpper())
```

### A lambda inside a method may read the object it is written in

A lambda written inside an instance method closes over that instance, so the enclosing type's fields,
properties and methods are in scope inside it — with `this.` or without, and however the lambda's own
type came to be known:

```n#
class Holder {
    Value: int

    constructor(value: int) {
        Value = value
    }

    func Reader(): Func<int> {
        return () => this.Value      // a delegate target names the shape
    }

    func Inferred(): int {
        read := () => Value + 1      // ...and so does the lambda's own body
        return read()
    }

    func CountMatching(values: List<int>): int {
        return values.FindAll(v => v == this.Value).Count
    }
}
```

Each delegate binds to **that instance**: two `Holder`s hand out two readers that answer their own
`Value`, and a later write to `Value` is seen by a reader made before it. The compiler emits such a
lambda as a private instance method on the enclosing type and binds the delegate straight to the
receiver, so reading the object costs no closure allocation at all; a lambda that reads nothing
outside itself stays a static method, as before.

A lambda inside a **constructor body** binds the instance the same way: inside a class's own
constructor `this` IS the object being constructed, so `this.greet = () => this.Name + "!"` stores a
delegate that reads the finished object, exactly as the same line in a method does. A lambda written
directly at a constructor's ARGUMENT (`new Runner(() => "hi")`) builds its delegate there too.

A lambda inside a **`struct`'s** method or constructor cannot bind the instance — a delegate over a
value type's `this` would carry a copy with different mutation semantics — and reports
[`NL103`](./errors/NL103.md). Read what you need into a local first and capture that.

## Async Functions

### Basic Async Functions

Declare async functions with the `async` keyword:

```n#
async func fetchData(url: string): string {
    client := new HttpClient()
    result := await client.GetStringAsync(url)
    return result
}
```

### Async with Task<T>

```n#
async func processFile(path: string): Task<string> {
    content := await File.ReadAllTextAsync(path)
    return content.ToUpper()
}
```

Explicit `Task<T>` signatures use task-like async return semantics: return the `T`
value from the body and N# wraps it in `Task<T>`. Explicit `Task` signatures
are unit-returning async methods, so no `return` statement is required after the
last `await`.

The compiler emits a value-type state machine for each async method. Calling the method starts its
body immediately; when an `await` sees an incomplete awaiter, the method stores its live locals and
awaiter, registers a continuation, and returns its task. No thread stays parked while the operation
is pending. When the awaiter completes, the state machine resumes, obtains the result, and continues
from that point. A completed await stays on the current call, so an async method with no incomplete
await can finish before returning its already-completed task. Exceptions before or after suspension
fault the returned task; cancellation propagates through the task's canceled state. Task awaiters use
the current `SynchronizationContext` by default, while `ConfigureAwait(false)` opts out when the
awaitable provides that API. The synchronous CLR entry wrapper waits once for an async `main`.

```n#
async func save(path: string, content: string): Task {
    await File.WriteAllTextAsync(path, content)
}
```

### Async with ValueTask<T>

```n#
async func getValue(): ValueTask<int> {
    // ValueTask is optimized for synchronous completion
    await Task.Delay(100)
    return 42
}
```

### Bare `return` in a task-returning function

A unit `async` function (`: Task`, `: ValueTask`, or no return annotation) may leave early with a bare
`return`. The task completes with no value, enclosing `finally` blocks run, and it works before or
after the first `await`, inside loops and inside `try`:

```n#
async func work(x: int): Task {
    if x == 0 {
        return              // completes the task
    }
    await Task.Delay(1)
    print "after delay " + x.ToString()
}
```

### Generic async functions and methods

An `async func` or method may declare type parameters. The result is the project's async family over
the written result: `ValueTask<T>` by default, `Task<T>` under `language.asyncDefaultType: Task`, or
the `Task<T>` / `ValueTask<T>` family written in the signature. The state machine carries the
function's generic parameters, as C# does:

```n#
import System.Text.Json
import System.Threading.Tasks

class Rd {
    static async func Read<T>(text: string): T {
        await Task.Delay(1)
        return must JsonSerializer.Deserialize<T>(text, new JsonSerializerOptions())
    }
}

func main() {
    n := Rd.Read<int>("5").AsTask().Result       // ValueTask<int> under the default config
    s := Rd.Read<string>("\"x\"").AsTask().Result
}
```

Type arguments are inferred from arguments where they can be, a constraint (`where T : class`)
applies, a `T` local may live across an `await`, and the result may be `T`, `T[]`, a tuple, or
`Box<T>`. Generic async local functions and async lambdas also work inside generic and async owners:
their generated state machines close over the owner's type parameters and preserve their constraints.

### No `async void`

An async function always returns a task-like value. When its return type is omitted, N# uses the
project's configured default (`ValueTask` unless `language.asyncDefaultType: Task` is set). An async
lambda targeting a void-returning delegate is rejected by [`NL334`](./errors/NL334.md), so callers
always have a task through which to observe completion or failure.

```n#
async func onButtonClick() {
    await Task.Delay(1000)
    Console.WriteLine("Clicked!")
}
```

### Async Lambdas

A lambda takes the `async` keyword too, and it means the same thing it means on a function: the body
produces the **result** the target delegate's task carries, and the delegate's own signature is
unchanged.

```n#
import System
import System.Threading.Tasks

func makeLoader(): Func<string, Task<int>> {
    return async path => {
        contents := await File.ReadAllTextAsync(path)
        return contents.Length
    }
}
```

All three parameter spellings take it — `async () => …`, `async x => …`, `async (a, b) => …` — with
either an expression body or a block body, and the target may be any delegate returning `Task`,
`Task<T>`, `ValueTask` or `ValueTask<T>`. An async lambda captures like any other lambda: enclosing
locals, `this`, and a fresh copy of each loop iteration's own locals.

Its type is the **target's task family over the body's result**, so an `async` lambda decides an open
result position exactly as a plain one does:

```n#
// The body answers `int`; the lambda is a `Func<Task<int>>`, and the call is a `Task<int>`.
running := Task.Run(async () => {
    return 11
})
```

**An exception raised inside the body lands on the returned task**, not on the caller that invoked
the delegate:

```n#
failing: Func<Task<int>> = async () => {
    await Task.Delay(1)
    throw new InvalidOperationException("nope")
}

task := failing()        // returns normally
print task.IsFaulted     // True
```

A **local function** can be `async` as well. Like a top-level `async func` it declares its *inner*
type, and the method it compiles to returns the wrap:

```n#
func loadAll(paths: string[]): int {
    async func lengthOf(path: string): int {
        contents := await File.ReadAllTextAsync(path)
        return contents.Length
    }

    total := 0
    for path in paths {
        total = total + await lengthOf(path)
    }
    return total
}
```

Two diagnostics guard the keyword. Writing `async` where the target returns no task is
[`NL335`'s mirror, `NL334`](./errors/NL334.md) — there is no `async void` lambda in N#, because
N# requires async work to return an observable task. Leaving it off when the target wants a task is
[`NL335`](./errors/NL335.md); using `await` outside an async body is [`NL353`](./errors/NL353.md).

### Implicit Task Wrapping

An `async func` declares the type its `return` statements produce, and N# wraps it in a task.
By default that task is `ValueTask`:

```n#
async func getUser(id: int): User {
    // The call returns ValueTask<User>; a function with no return type returns ValueTask
    user := await database.FindAsync(id)
    return user
}
```

The wrapper is chosen in this order:

1. **A written task type is kept exactly as written.** `async func load(): Task<User>` returns
   `Task<User>`, and `: ValueTask` returns `ValueTask`, whatever the project default is.
2. **`main` returns `Task`** (or `Task<int>`), because that is the shape of a .NET async entry
   point.
3. **An `override`, or an implementation of an interface member, takes the task of the member it
   fills.** .NET matches these by their exact return type, so N# reads it from the base class or
   interface — whether that member comes from a NuGet package, the BCL or your own source:

   ```n#
   import Microsoft.Extensions.Hosting

   class Ticker: BackgroundService {
       // BackgroundService.ExecuteAsync returns Task, so this returns Task
       override async func ExecuteAsync(stoppingToken: CancellationToken) {
           while !stoppingToken.IsCancellationRequested {
               await Task.Delay(1000, stoppingToken)
           }
       }
   }

   class Lease: IAsyncDisposable {
       // IAsyncDisposable.DisposeAsync returns ValueTask, so this returns ValueTask
       async func DisposeAsync() {
           await releaseAsync()
       }
   }
   ```

   The member is found by name and parameter count. If a base declares several same-count
   overloads that disagree about the task, or the member you meant to override is not found, the
   project default applies; write the return type to say which one you mean. Writing the *other*
   family is an error ([`NL202`](./errors/NL202.md)) that names the member and the task it returns.
4. **Everything else uses the project's `language.asyncDefaultType`**, which is `ValueTask` unless
   `project.yml` says otherwise:

   ```yaml
   language:
     asyncDefaultType: Task   # or ValueTask, the default
   ```

An N# `async func` runs until it reaches an incomplete await, then returns an incomplete task and
resumes through its state machine when the awaiter completes. An already-completed await continues
inline. Exceptions before or after suspension are recorded on the returned task. The process entry
wrapper waits for a task-returning `main` once before exiting. A `ValueTask` may be awaited only
once: choose `Task` for a project whose async members are awaited more than once, stored, or handed
to APIs that expect `Task`. Pooled async builders are not currently configurable; a
`language.pooledAsync` key in `project.yml` is reported as a configuration error.

**APIs that find a method by name need the setting, not inference.** ASP.NET Core middleware is
duck-typed: the framework looks up `Invoke`/`InvokeAsync` by name at startup and requires it to
return `Task`. There is no base member for N# to read, so under the `ValueTask` default the app
fails at startup with `'Invoke' or 'InvokeAsync' does not return an object of type 'Task'`. Set
`asyncDefaultType: Task` (the simplest fix for a web project) or annotate the method:

```n#
class RequestStamp {
    next: RequestDelegate

    constructor(next: RequestDelegate) {
        this.next = next
    }

    async func InvokeAsync(context: HttpContext): Task {
        context.Response.Headers["X-Stamp"] = "1"
        await next(context)
    }
}
```

The same applies to any framework that discovers a method by name and requires it to return
`Task`: when nothing declares the member's type, the project default decides it.

### Async LINQ

```n#
async func processItems(items: List<string>): List<int> {
    results := new List<int>()
    for item in items {
        value := await fetchValueAsync(item)
        results.Add(value)
    }
    return results
}
```

### Async Streams (IAsyncEnumerable)

```n#
async func* generateNumbers(count: int): IAsyncEnumerable<int> {
    for i := 0; i < count; i += 1 {
        await Task.Delay(100)
        yield i
    }
}

// Usage
await foreach num in generateNumbers(10) {
    Console.WriteLine(num)
}
```

## Iterators (`func*`)

A generator is declared with `func*` and returns `IEnumerable<T>`. Each `yield` produces one element
and suspends; `yield break` ends the sequence. The body does not run at all until something enumerates
the result, and it resumes exactly where it paused.

```n#
import System.Collections.Generic

func* countTo(n: int): IEnumerable<int> {
    i := 0
    while i < n {
        yield i
        i = i + 1
    }
}

for value in countTo(3) {
    print value   // 0, 1, 2
}
```

### An iterator body is an ordinary function body

Everything you can write in a plain function you can write inside a `func*`. Locals live on the
generated state machine instead of the stack, and that is the only difference:

```n#
import System
import System.Collections.Generic
import System.IO

func* trimmedLines(path: string): IEnumerable<string> {
    for line in File.ReadAllLines(path) {       // a call as the sequence source
        if line.Length > 0 {                    // a member read in a condition
            yield line.Trim()                   // an instance call as the yielded value
        }
    }
}

func* doubled(count: int): IEnumerable<int> {
    values := new List<int>()                   // `new`, and a hoisted local
    for i := 0; i < count; i += 1 {
        values.Add(i * 2)                       // a call statement
        yield values[i]                         // an indexer
    }
}

func* rows(): IEnumerable<object[]> {
    yield ["symbols", 1, ["symbols", "--project"]]   // array literals, target-typed and boxed
}
```

Calls (static, instance, extension, generic), `new`, object initializers, array and collection
literals, indexers, member access, `checked`/`unchecked`, conditionals and every ordinary operator are
planned by the same owner that plans them in a plain function, so overload resolution, argument
evaluation order, conversions and exceptions behave identically. A yielded value takes the same
conversion a `return` of that value would take — boxing, a reference upcast, or the element type a
target-typed literal needs.

That includes the three **branch-merge** forms: `??`, the conditional `? :`, and `throw` written as
an expression.

```n#
import System
import System.Collections.Generic

func* resolved(names: string?[], counts: int?[]): IEnumerable<string> {
    for i := 0; i < names.Length; i += 1 {
        yield names[i] ?? "(none)"                       // reference `??`
        yield (counts[i] ?? 0).ToString()                // `Nullable<T>` `??` — worth the element type
        yield counts[i] > 0 ? "positive" : "other"       // a conditional
        yield names[i] ?? throw new InvalidOperationException("name " + i.ToString())
    }
}
```

`x ?? throw e` is worth `x` with its nullability removed, and `cond ? v : throw e` is worth `v` — the
throwing side produces no value, so the other side decides the type. The exception surfaces from the
`MoveNext` that reached it, after the elements before it have already been produced.

`for..in` inside a generator enumerates any sequence: an array, a `List<T>`, a call result, or another
generator. The enumerator is disposed when the loop ends, when the consumer stops early, and when the
sequence itself is disposed. The loop variable may carry a written type — `for v: int in objects` —
and each element is converted to it once per iteration, exactly the way a cast converts: a downcast
out of `object`, an unboxing, or a numeric conversion. An element that is not what the annotation
claimed raises `InvalidCastException` from `MoveNext`.

`break` and `continue` work inside a generator's loops exactly as they do anywhere else. `continue`
runs a counted loop's step before the next iteration, and `break` leaves the loop it is written in —
including releasing a `for..in`'s enumerator on the way out, and running the `finally` of any `try`
the branch crosses:

```n#
import System.Collections.Generic
import System.IO

func* readableDirectories(root: string): IEnumerable<string> {
    pending := new Stack<string>()
    pending.Push(root)
    while pending.Count > 0 {
        directory := pending.Pop()
        children: string[] = []
        try {
            children = Directory.GetDirectories(directory)
        } catch ex: IOException {
            continue                      // skip the one we cannot read
        }

        for child in children {
            pending.Push(child)
        }

        yield directory
    }
}
```

Two placements are refused rather than lowered: a branch out of a `finally` handler (illegal IL
whatever it targets — [`NL319`](./errors/NL319.md) reports it), and a `break` or `continue` out of an
`await foreach` inside an `async func*`, whose exit has a hoisted handler to run on the way that the
branch cannot re-issue.

A lambda inside a generator captures the body's own bindings — parameters, locals, loop variables,
and (in an instance generator) the enclosing type's members — and may be handed to anything that
takes a delegate:

```n#
import System
import System.Collections.Generic

func* matchesAtLeast(items: List<string>, minimum: int): IEnumerable<int> {
    longEnough: Predicate<string> = s => s.Length >= minimum
    matches := items.FindAll(longEnough)
    yield matches.Count
}
```

The lambda needs a delegate type to convert to — a written local type as above, a parameter whose
type names one, or the element type when it is `yield`ed (`yield () => total`). Captures declared
outside loops remain shared through the generator state machine. A loop-declared capture gets a fresh
mutable cell for each iteration, and the lambda's display retains that cell even after enumeration
moves on.

Its body may be a **block**. A block body's statements are planned into that same method: expression
statements, local declarations, assignments to a captured binding or a member, and a `return` as the
last statement.

The lambda may also be `async`. Its target delegate may return `Task`, `Task<T>`, `ValueTask` or
`ValueTask<T>`; captured values remain on the generator machine, successful results use the target's
task family, and an exception from the body faults the returned task. An `await` in that lambda belongs
to the lambda method, including in supported binary operands, call arguments and indexes, and does not suspend or
consume a resume state from the enclosing generator.

### A generator that is a member

A `func*` declared inside a class or struct is a member like any other, and its body sees the type's
members the way an ordinary member body does: a bare `Label()` and `this.Label()` call the member —
instance or static, own or inherited, `private` included — with the same overload selection, and a
member and free function with the same bare name are ambiguous here too ([A member and free function
with the same bare name are ambiguous](#a-member-and-free-function-with-the-same-bare-name-are-ambiguous)):

```n#
import System.Collections.Generic

class Report {
    Title: string

    constructor(title: string) {
        Title = title
    }

    func Heading(): string => "# " + Title
    private func line(text: string): string => "- " + text

    func* Render(items: string[]): IEnumerable<string> {
        yield Heading()
        for item in items {
            yield line(item)
        }
    }
}
```

The generator runs on the instance it was called on, and each call happens when enumeration reaches
it, so a member whose result changes between calls is read afresh on every resume. A generator
declared in a **struct** runs on a copy of the value it was called on, as in C#: writes to the
original after the call are not seen by the sequence.

Synchronous member generators also work in a generic class or struct, and an instance generator may
declare its own type parameters. The generated machine carries the declaring type's parameters first,
then the method's parameters, so captured members, parameters and yielded values keep their declared
types.

### Subscribing with `on` / `off` inside a generator

`on` and `off` work inside a `func*` exactly as they do anywhere else, and the point of writing them
there is that the subscription may **span a suspension**: the handle is an ordinary local, so the
machine hoists it into a field like every other local.

```n#
import System.Collections.Generic
import System.Collections.ObjectModel

func* watchWhileYielding(list: ObservableCollection<string>): IEnumerable<int> {
    seen := 0
    sub := on list.CollectionChanged (sender, args) => {
        seen = seen + 1
    }
    yield 1
    list.Add("during")
    yield seen          // 1 — the handler ran
    off sub
    list.Add("after")
    yield seen          // still 1 — the handler is detached
}
```

The handler may be an inline lambda (block-bodied or not), a delegate value, or a top-level `func`
named directly. The receiver is any expression whose value owns the event, or a type name for a static
one. A virtual `remove` accessor is taken over the receiver, so an event overridden by a derived type
detaches through the override — the same dispatch the subscription used.

A STATIC of a type this program declares is read and written inside a generator exactly as it is
outside one — `Counter.Total`, `Registry.Current = Registry.Current + 2` — including a static reached
through a derived type name, which binds the one declaration the base carries.

An assignment may target an indexer or a member as well as a local: `table[key] = value`,
`box.Field = value`, `builder.Length = 2`, `values[i] = v`. The member a name selects, the indexer an
index list selects and the conversion the stored value takes are the same answers the identical
statement gets outside a generator, and the store lands on the object the generator was handed — so it
is observable after the sequence has been enumerated, and not before. An instance generator may write
its enclosing type's members too.

### Cleanup: `try`/`finally` around a `yield`

A generator may suspend inside a `try` whose only handler is a `finally`, and the handler runs on
every way the enumeration can end:

```n#
import System.Collections.Generic
import System.IO

func* trimmedLines(path: string): IEnumerable<string> {
    reader := new StreamReader(path)
    try {
        line := reader.ReadLine()
        while line != null {
            yield line.Trim()
            line = reader.ReadLine()
        }
    } finally {
        reader.Dispose()
    }
}
```

The `finally` runs when the body finishes, when an exception passes through it, and when a consumer
stops enumerating part-way and disposes the enumerator — which is what `for..in` does when its body
`break`s or throws. It does **not** run when the generator merely suspends at a `yield`. Nested
regions unwind innermost first, exactly as they do in a plain function.

A resource that is only being *released* needs none of that ceremony: write
[`using`](./language-tour.md), which is this `try`/`finally` and releases on exactly the same three
paths.

```n#
func* firstTwoLines(path: string): IEnumerable<string?> {
    using reader := new StreamReader(path) {
        yield reader.ReadLine()
        yield reader.ReadLine()
    }
}
```

`catch` and `finally` handlers that contain no `yield` are ordinary protected regions and may be
written anywhere in a generator body.

A `using` resource may be a **struct** as well as a class. The machine holds the resource in one of
its own fields and releases it through that field's address with a `constrained.` call, so a struct
that counts its disposals observes exactly one — the same lowering a plain function writes over a
local.

```n#
import System
import System.Collections.Generic

struct Tick: IDisposable {
    Log: List<string>
    constructor(log: List<string>) {
        Log = log
    }
    func Dispose() {
        Log.Add("released")
    }
}

func* ticks(log: List<string>): IEnumerable<int> {
    using t := new Tick(log) {
        yield 1
        yield 2
    }
}
```

### What a generator body may not contain

- a `ref`, `out`, `in` or `&T` parameter ([NL355](./errors/NL355.md)) — the parameters move into the
  generated state machine, which outlives the caller's storage such a parameter points at. The same
  rule applies to `async func*` and `async func`.
- a return type other than `IEnumerable<T>` (`IAsyncEnumerable<T>` for `async func*`), reported as
  NL202; the nullable spelling `IEnumerable<T>?` is the same type. A `func*` is a lazy sequence; a
  function that hands back a `List<T>` is an ordinary `func` that builds and returns the list.
- `return <value>` — a generator produces values with `yield` and stops with `yield break`.
- a `yield` inside a `try` that declares a `catch`, or inside a `catch` or `finally` handler
  ([NL332](./errors/NL332.md)) — a suspension has to be resumable, and only a `finally` can be
  re-entered that way.
- a `return` anywhere but the END of a block-bodied lambda's body, and an assignment inside one whose
  target is neither a captured binding nor a member.
- non-literal unary negation in a generator lambda, such as `() => -value`.
- mutation of a generator lambda's own parameters or locals, including `x++` and `x = x + 1`.
  Reads and nonmutating computations are supported; captured generator bindings support assignment.
- `await` outside an `async func*`.
- a `yield` or `await` inside a `lock` statement ([NL351](./errors/NL351.md)); lock blocks without
  suspension are supported.
- a compound assignment on an INDEXER whose value contains an `await` (`counts[key] += await next()`);
  await into a local first. On a member it is supported in C#'s order — receiver, current value,
  awaited value, write — for a class receiver and for a struct local or a field chain over one
  (`p.X = await next()`, `box.Total += await next()`). The same statements without an `await` —
  `box.Total += n`, `counts[key] += 1`, `p.X++`, `cells[0].X = 7` on a struct array element — are
  ordinary read-modify-writes that evaluate the receiver and the index once.
- a `Span<T>`, `ReadOnlySpan<T>` or other `ref struct` parameter ([NL355](./errors/NL355.md)); pass an
  array or a `Memory<T>`/`ReadOnlyMemory<T>` and take the span inside the body.

The state-machine lowering does not yet cover every expression an ordinary function body accepts.
These shapes compile in a plain `func` but stop the build of a `func*`, `async func*` or `async func`
with [NL103](./errors/NL103.md), which names the function (it does not yet point at the line):

- an `is` pattern test, a `match` expression (including over a union or a string), and `?.`;
- an untyped lambda local (`f := (x: int) => x * 2`; give the local its delegate type), a lambda
  that returns a lambda, and block-lambda statements outside the supported set of expression
  statements, assignments, local declarations, `print`, `if` and `return`;
- a call to a local function;
- the error capture `v, err := call()` and a deconstruction that assigns existing bindings
  (`a, b = pair`); a declaring deconstruction (`a, b := pair`) is supported.

### Async generators

`async func*` returns `IAsyncEnumerable<T>` and is consumed with `await foreach`. The same
ordinary-expression surface applies.

`await foreach` binds its collection by pattern, as C# does: a parameterless `GetAsyncEnumerator()`
whose result has a readable `Current` and a `MoveNextAsync()` that awaits to `bool`, with an optional
`DisposeAsync()` called when the loop ends. Both a .NET type and a class or struct declared in N#
qualify, whether or not it implements `IAsyncEnumerable<T>`; an N# class that implements
`IAsyncEnumerable<T>` with `GetAsyncEnumerator(token)` is bound through the interface. That also
includes the BCL wrappers, alone or chained:

```n#
await foreach row in rows().WithCancellation(token).ConfigureAwait(false) {
    print row
}
```

Async iterators may be instance members and may declare method type parameters. Their state machines
capture `this`, readable enclosing fields, parameters and locals, and carry the enclosing type and
method type parameters needed by those captures. An async iterator body stays lazy until the consumer
calls `MoveNextAsync`; each `await` suspends that same machine, and each `yield` publishes one value.
`await foreach` disposes the enumerator on normal completion and early exit, so a `finally` runs when a
consumer breaks. Calling `GetAsyncEnumerator` on the same sequence creates a fresh machine, allowing
independent enumerations.

N# currently has no `[EnumeratorCancellation]` equivalent. The generated
`GetAsyncEnumerator(CancellationToken)` accepts the interface token but does not link it to a
`CancellationToken` parameter on the iterator method or pass it into the body. A method's own token
parameter can still be captured and used explicitly, but `await foreach` does not flow its consumer
token into that parameter.

An `await` inside one may be a statement, or the whole value of a declaration, an assignment or a
`yield`:

```n#
import System.Collections.Generic
import System.Threading.Tasks

async func* rows(): IAsyncEnumerable<string> {
    header := await Task.FromResult("id,name")
    yield header
    await Task.Delay(1)
    yield await Task.FromResult("1,ada")
}
```

The awaited operand may be any awaitable — a `Task`, a `Task<T>`, a `ValueTask<T>`, or a type of your
own — because the compiler asks the operand's own type for `GetAwaiter()`, and that awaiter for a
readable `bool IsCompleted`, parameterless `GetResult()` and the `INotifyCompletion` contract.
An explicit `INotifyCompletion.OnCompleted` implementation is valid; a public method with that
name does not satisfy the contract by itself. Critical awaiters use `ICriticalNotifyCompletion` and
register through `UnsafeOnCompleted`. A malformed
awaiter pattern is reported at the `await` expression. An `await` may appear inside a larger
expression. Values evaluated earlier in the expression are spilled to the iterator state machine and
reloaded after the await, preserving left-to-right evaluation order across call arguments, binary
operands, conditions and interpolation holes:

```n#
import System.Collections.Generic
import System.Threading.Tasks

async func* describe(): IAsyncEnumerable<string> {
    left := await Task.FromResult("left")
    yield $"{left}:{await Task.FromResult("right")}"
}
```

`for..in` over any sequence works inside an async generator as well, and the enumerator it opens is
released when the loop ends, when an exception passes through, and when a consumer stops the
`await foreach` part-way.

```n#
import System.Collections.Generic

async func* doubledAsync(count: int): IAsyncEnumerable<int> {
    values := new List<int>()
    for i := 0; i < count; i += 1 {
        values.Add(i * 2)
        yield values[i]
    }
}
```

#### Protected regions, `await using` and `await foreach` inside an async generator

`try`/`catch`/`finally`, `using`, `await using` and `await foreach` may all be written inside an
`async func*`. A handler runs on the same three paths a synchronous generator's does — the body
completes, an exception passes through, or a consumer abandons the `await foreach` part-way — and
the abandonment path is asynchronous too: `DisposeAsync()` drives the machine back to where it stood
and lets it leave every region, awaiting whatever those handlers await on the way out.

```n#
import System
import System.Collections.Generic
import System.Threading.Tasks

async func* relay(source: IAsyncEnumerable<int>, gate: IAsyncDisposable): IAsyncEnumerable<int> {
    await using gate {
        await foreach v in source {
            yield v * 2
        }
    }
}
```

An `await` inside a `finally` is lowered by **hoisting the handler out of the region it guards**. A
suspension has to leave the method with an empty stack and come back through the state machine's
dispatch, and a dispatch cannot branch *into* a protected region — so the body keeps the region, a
catch-all parks the exception in flight, and the handler runs just past the region end where an
`await` is an ordinary suspension. The parked exception is re-raised **after** the handler has run,
through `ExceptionDispatchInfo`, so its original stack trace survives; and a `yield break` out of the
region records itself so the handler still runs before the sequence ends.

```n#
import System.Collections.Generic
import System.Threading.Tasks

async func* guarded(source: IAsyncDisposable): IAsyncEnumerable<int> {
    try {
        yield 1
        yield 2
    } finally {
        await source.DisposeAsync()
    }
}
```

An `await` inside a `catch` is supported, including when the same `try` has a `finally` that also
awaits. The compiler parks exceptions while the `catch` body runs, then runs the `finally` before
rethrowing an unhandled or rethrown exception. The `finally` also runs on normal completion and
`yield break`. As in C#, `yield return` cannot appear anywhere inside a `try` that declares a
`catch`; `yield break` does not suspend and is allowed there. A consumer can dispose at a yield
suspension inside a surrounding `try`/`finally`, which runs that outer `finally`. Calling
`DisposeAsync()` while `MoveNextAsync()` is still pending at an `await` is unsupported and throws
`NotSupportedException`, matching C# async iterators.

Catch filters (`catch error: Error when condition`) are supported in ordinary async methods,
synchronous iterators, and async iterators, whether or not the selected catch body awaits. They run
before nested `finally` blocks, as in the filter example in
[Error Handling](./language-tour.md#exception-filters--catch--when). The filter expression must stay
synchronous; `await` there reports [`NL352`](./errors/NL352.md).

An iterator cannot use `return value`; use `yield value` to produce an element, or a bare `return` /
`yield break` to stop ([NL350](./errors/NL350.md)).

## Generic Functions

### Basic Generic Functions

```n#
func identity<T>(value: T): T {
    return value
}

func createList<T>(): List<T> {
    return new List<T>()
}
```

### Multiple Type Parameters

```n#
func pair<T, U>(first: T, second: U): (T, U) {
    return (first, second)
}

// Usage
result := pair<string, int>("age", 25)
```

### Generic Constraints

```n#
func process<T>(item: T): string where T : IFormattable {
    return item.ToString()
}

func compare<T>(a: T, b: T): bool where T : IComparable<T> {
    return a.CompareTo(b) == 0
}
```

When the type argument is a **value type** (a `struct`), calls to a constrained
interface method dispatch through a `constrained.` prefix — the receiver is **not
boxed**, so there is no heap allocation and the struct's own method is invoked
directly:

```n#
interface Shape {
    func Area(): int
}

struct Square : Shape {
    side: int
    func Area(): int => side * side
}

func totalArea<T>(s: T): int where T : Shape {
    return s.Area()   // dispatched without boxing when T is Square
}

totalArea(new Square { side: 3 })   // 9
```

This holds even when the called method is inherited from a **base interface** of
the constraint. Given `interface Shape : HasArea`, a function constrained to
`T : Shape` can still call the inherited `Area()` without boxing:

```n#
interface HasArea { func Area(): int }
interface Shape : HasArea { func Name(): string }

struct Square : Shape {
    side: int
    func Area(): int => side * side
    func Name(): string => "square"
}

func totalArea<T>(s: T): int where T : Shape => s.Area()   // resolves HasArea.Area
```

### Multiple Constraints

```n#
func serialize<T>(obj: T): string
    where T : class, ISerializable, new() {
    // Implementation
    return JsonSerializer.Serialize(obj)
}
```

## Expression-Bodied Members

### Expression-Bodied Functions

Use `=>` for single-expression functions:

```n#
func double(x: int): int => x * 2

func getFullName(first: string, last: string): string =>
    $"{first} {last}"

func isEven(n: int): bool => n % 2 == 0
```

An expression continues across a line break after `=>` or an operator that takes a right-hand side,
or before a leading `.` or `?.`. The rule applies uniformly to top-level and local functions,
methods, expression-bodied properties, and statement expressions; the continued line must remain
part of the expression.

Any other operator at the start of a line begins a new statement, so put the operator at the end
of the line you are continuing:

```n#
total := price +
    shipping        // one expression

total := price
    + shipping      // two statements: `total := price`, then `+shipping` (an error)
```

A `void` expression body **performs** its expression rather than returning it, so the expression
must itself produce nothing:

```n#
func append(sink: List<int>, value: int): void => sink.Add(value)
```

Handing a `void` expression body a value is an error (NL202) — say what the function returns, or
drop the value.

### Expression-Bodied Properties

```n#
class Person {
    FirstName: string
    LastName: string

    // Expression-bodied property
    FullName: string => $"{FirstName} {LastName}"
}
```

### Expression-Bodied with Match

```n#
func getStatus(code: int): string => match code {
    200 => "OK",
    404 => "Not Found",
    500 => "Server Error",
    _ => "Unknown"
}
```

## Local Functions

Define functions inside other functions:

```n#
func processData(input: string, label: string): string {
    // A local function that captures nothing
    func validate(s: string): bool {
        return !string.IsNullOrEmpty(s)
    }

    // A local function that CAPTURES `label` from the enclosing function
    func transform(s: string): string {
        return $"{label}: {s}"
    }

    if !validate(input) {
        return "Invalid"
    }

    return transform(input)
}
```

### Expression-Bodied Local Functions

A local function takes the same `=>` body a top-level function does, `void` bodies included:

```n#
func report(values: List<int>, label: string): string {
    func doubled(x: int): int => x * 2
    func push(x: int): void => values.Add(x)

    push(doubled(values.Count))
    return $"{label}: {values.Count}"
}
```

A `static` local function may use an expression body too.

### Async Local Functions

```n#
async func orchestrate(): Task<int> {
    async func fetchAsync(id: int): Task<string> {
        await Task.Delay(100)
        return $"Item {id}"
    }

    result1 := await fetchAsync(1)
    result2 := await fetchAsync(2)

    return result1.Length + result2.Length
}
```

### Generic Local Functions

A local function may declare its own type parameters, with constraints, exactly as a top-level `func`
does. The type argument is written out or inferred from the call:

```n#
func pick(values: List<int>): int {
    func id<T>(v: T): T {
        return v
    }

    func first<T>(items: List<T>): T where T : struct {
        return items[0]
    }

    print id<string>("hello")     // written out
    print id(42)                  // inferred
    return first(values)
}
```

The type parameters declared by the local function are its own. Enclosing type parameters also
remain in scope and may appear in the local function's signature or body:

```n#
func passThrough<T>(value: T): T {
    func choose<U>(_other: U): T {
        return value
    }

    return choose<int>(1)         // returns the enclosing T
}
```

The compiler preserves the two owners in CLR metadata: a capture-free local copies enclosing
parameters onto its synthesized static method, while a capturing local places them on its display
type. Declaring a local parameter with the same name as an enclosing parameter is still NL316; use a
distinct name such as `U`. Generic async local functions can also be nested inside generic or async
owners; their state machines close over the owner's parameters and preserve the local function's own
constraints. See [generic async functions and methods](#generic-async-functions-and-methods).

### Scope: a local function is visible in its whole block

A local function's name is in scope for the **entire block that declares it** — above its own
declaration, below it, and inside its sibling local functions. You do not have to order local
functions by who calls whom, and two of them may call each other:

```n#
func isEven(n: int): bool {
    func even(x: int): bool {
        if x == 0 {
            return true
        }
        return odd(x - 1)      // `odd` is declared below — still in scope
    }

    func odd(x: int): bool {
        if x == 0 {
            return false
        }
        return even(x - 1)
    }

    return even(n)
}
```

Because the declaration is not code that runs in the enclosing block, it may also sit **after** the
`return` that calls it — a common way to keep the interesting line at the top:

```n#
func classify(n: int): string {
    return describe(n)

    func describe(x: int): string {
        return x > 0 ? "positive" : "not positive"
    }
}
```

A local function declared inside a **nested** block belongs to that block, and is not visible
outside it:

```n#
func classify(n: int): int {
    if n > 0 {
        func inner(x: int): int {
            return x
        }
        return inner(n)
    }

    return inner(n)            // ERROR NL412: Function 'inner' not found
}
```

Calling a local function reads every variable its body reads, so those variables must already have
values **at the call** — even when the call is written above the declaration:

```n#
func total(): int {
    let seed: int
    v := scaled()              // ERROR NL304: 'seed' is read by local function 'scaled'
    seed = 5

    func scaled(): int {
        return seed * 2
    }

    return v
}
```

Move the assignment above the call — or give `seed` a value where it is declared — and the call is
fine. The rule follows calls between local functions too: if `outer` calls `inner` and `inner` reads
`seed`, calling `outer` is what gets reported.

### Capture: a local function and a lambda close over the same way

A local function may read and write the parameters and locals of the function around it. The binding
it captures is **one storage location**, not a copy: a write the local function makes is visible
afterwards, and a write made between the declaration and the call is visible inside.

```n#
func walk(items: List<string>): int {
    total := 0
    seen := new List<string>()

    func visit(value: string) {
        if seen.Contains(value) {
            return
        }

        seen.Add(value)
        total = total + value.Length          // writes the enclosing `total`
        if value.Length > 1 {
            visit(value.Substring(1))
        }
    }

    for item in items {
        visit(item)
    }

    return total                              // sees every write `visit` made
}
```

Two local functions that call each other share the same captures, so mutual recursion through
captured state works the way ordinary recursion does. The same propagation applies when the sibling
call writes explicit type arguments: if `forward<V>` calls `read<V>` and only `read` names an
enclosing value or `this`, `forward` still uses the receiver and storage that `read` requires.

**What the compiler emits.** A local function that captures nothing stays a plain private method. A
local function that captures becomes a method of one **closure object** created for the scope that
declares it — the same object a capturing lambda in that scope would use — so the two forms have one
cost model and one set of rules. Converting a capturing local function to a delegate (`let f:
Func<int, int> = add`, `return add`, or passing it as an argument) binds the delegate to that same
object, so the delegate keeps sharing the storage after the enclosing call returns.

```n#
func makeAdder(seed: int): Func<int, int> {
    offset := seed

    func add(value: int): int {
        return value + offset
    }

    return add                                // the delegate carries `offset` with it
}
```

**Capturing `this`.** Inside a method, a local function may use the enclosing object's members with
no receiver, exactly as the method body does:

```n#
class Walker {
    Count: int

    func Run(items: List<string>) {
        func bump(value: string) {
            Count = Count + value.Length
        }

        for item in items {
            bump(item)
        }
    }
}
```

A local function in a **struct** that uses `this` receives the receiver **by reference**, which is
C#'s rule: it is compiled as an instance method of the struct, so it reads the same value the caller
holds rather than a copy.

**A `ref`, `out` or `in` parameter cannot be captured.** Those are pointers into the caller's frame
and the closure object outlives them, so a local function that reads one is reported as
[`NL331`](./errors/NL331.md). Copy it into an ordinary local, capture that, and assign the result
back after the call.

**Per-iteration capture.** A binding declared inside a loop is a new binding on every iteration, so
closures created in different iterations capture different storage:

```n#
adders := new List<Func<int>>()
for i := 0; i < 3; i++ {
    step := i * 10
    adders.Add(() => step)                    // 0, 10, 20 — not 20, 20, 20
}
```

**Loop variables.** A `for x in xs` variable is declared afresh on every iteration, so each closure
sees its own value. A classic `for i := 0; i < n; i++` variable is ONE variable for the whole loop,
exactly as in C#: closures created in the loop all see its current (finally, the last) value.

```n#
fs := new List<Func<int>>()
for x in [1, 2, 3] { fs.Add(() => x) }        // 1, 2, 3
for i := 0; i < 3; i++ { fs.Add(() => i) }    // 3, 3, 3 once the loop has finished
```

An object initializer inside a capturing lambda reads captures like any other expression:
`f: Func<string, Opts> = key => new Opts { N: limit }`.

## Function Overloading

### Basic Overloading

```n#
func print(value: int) {
    Console.WriteLine($"Int: {value}")
}

func print(value: string) {
    Console.WriteLine($"String: {value}")
}

func print(value: double) {
    Console.WriteLine($"Double: {value}")
}
```

### Overloading with Different Parameter Counts

```n#
func create(name: string): User {
    return new User { Name: name }
}

func create(name: string, age: int): User {
    return new User { Name: name, Age: age }
}
```

### Which overload a call means

When more than one overload accepts a call, N# compares candidates by the quality of their argument
conversions, for overloads you declared and overloads read out of a referenced assembly alike. This
uses C#'s better-function-member rule (ECMA-334 §12.6.4.3) as a model, with the generic and optional-call
divergences described below:

> A candidate is **better** than another when, for **every** argument, its parameter is at least as
> good a conversion target, and for **at least one** argument it is strictly better.

A parameter is the better conversion target when:

1. **It is the argument's own type.** `print(value: string)` beats `print(value: object)` for a
   `string`, and a generic `T` bound to the argument's type beats a declared `object`.
2. **It is the more specific of the two.** With neither parameter being the argument's own type, the
   one that converts to the other — and not back — wins. `Shape` beats `object` for a `Square`;
   `IEnumerable<Task<int>>` beats `IEnumerable<Task>` for a `List<Task<int>>`; `int` beats `long` for
   a `short`.

Only when the conversions cannot separate two candidates do the remaining rules run, in this order: a
**non-generic** signature beats a generic one whose supplied parameter types are identical after
substitution, a call in **normal form** beats one that had to expand a `params` tail, and an exact-arity
candidate beats one that needs optional parameters filled.

For an unmodified argument, otherwise-identical by-value and `in` parameters are separated by a
by-value preference. An explicit `in` argument is applicable to an `in` parameter; it is not
applicable to a by-value parameter. An explicit `ref` argument is also applicable to an `in`
parameter and reports NL908 after selection. It is not applicable to a by-value parameter. The same
rules select constructors and methods, for source types and referenced types.

For example, given `Pick(value: string)` and `Pick(value: string, suffix: string = "")`,
`Pick("x")` selects the exact-arity overload because the supplied conversions tie and only the other
candidate needs a default. If both candidates need optional parameters filled, differing omitted
parameter types or counts do not by themselves decide the call; it remains ambiguous unless another
overload rule separates them. Omitted parameters are not conversion arguments.

```n#
import System.Collections.Generic
import System.Threading.Tasks

func awaitAll(work: List<Task<int>>): int[] {
    // `WhenAll(IEnumerable<Task>): Task` and `WhenAll<TResult>(IEnumerable<Task<TResult>>): Task<TResult[]>`
    // both accept this argument. The generic one's parameter is the more specific type, so the call
    // is `Task<int[]>` and `.Result` is an `int[]`.
    return Task.WhenAll(work).Result
}
```

Declaration order is **not** a tiebreak, and neither is the order a referenced assembly's metadata
happens to list its methods in. When two candidates remain tied and no documented generic/optional
fallback below applies, the call is ambiguous and N# reports [NL414](./errors/NL414.md) rather than
choosing for you — see that page for the three ways to say which overload you meant.

## Extension Methods

Define extension methods using static classes:

```n#
static class StringExtensions {
    func Truncate(this value: string, maxLength: int): string {
        if value.Length <= maxLength {
            return value
        }
        return value.Substring(0, maxLength) + "..."
    }
}

// Usage
text := "This is a long string"
short := text.Truncate(10)  // "This is a..."
```

### Calling an extension method

For the extension-call shapes supported below, N# uses C#-style receiver and argument inference. The
receiver's static type is converted to the `this` parameter's type by the ordinary assignability
relation, and the method's type arguments are inferred from the receiver and from the arguments. This
is why the receiver can be almost anything:

```n#
import System.Collections.Generic
import System.Linq

class Query {
    Name: string
    constructor(name: string) {
        Name = name
    }
}

func examples(items: List<Query>, words: string[], text: string, map: Dictionary<string, int>) {
    items.First().Name          // List<Query> is an IEnumerable<Query>
    words.Count()               // an array is a sequence of its element
    text.Count(c => c == 'a')   // a string is a sequence of its characters
    map.Sum(pair => pair.Value) // a dictionary is a sequence of its pairs
}
```

The element type may be a type your own project declares — `List<Query>` above is an
`IEnumerable<Query>` exactly as `List<string>` is an `IEnumerable<string>`.

When several `this` functions share a name, the receiver is **argument zero** of the call and is
compared exactly like a written argument under [Which overload a call means](#which-overload-a-call-means):

```n#
func Describe(this _value: object): string => "object"
func Describe(this _value: string): string => "string"
func Label(this _value: string, _key: int): string => "int key"
func Label(this _value: string, _key: string): string => "string key"
func Pick(this _value: object, _other: string): string => "first"
func Pick(this _value: string, _other: object): string => "second"

func examples(count: int) {
    "s".Describe()   // "string": `string` is the receiver's own type
    count.Describe() // "object": only `this object` accepts an `int`
    "s".Label(1)     // "int key": the receiver ties, the written argument decides
    // "s".Pick("t") is NL414: the receiver prefers the second, the argument the first
}
```

Two **generic** `this` functions can close to the same parameter types for one receiver. They are then
separated by the types each declaration wrote, receiver included: `T[]`, `List<T>` and
`IEnumerable<T>` each say more than a bare `T`, and `List<List<T>>` says more than `List<T>`. A generic
candidate whose inferred type arguments break its `where` constraints does not compete at all:

```n#
import System
import System.Collections.Generic

func Pick<T>(this _value: T[]): string => "array"
func Pick<T>(this _value: T): string => "any"
func Kind<T>(this _value: T): string where T: IComparable => "comparable"
func Kind(this _value: object): string => "object"

func examples(numbers: int[], items: List<int>) {
    numbers.Pick()      // "array": both close to `int[]`, and `T[]` is the more specific written type
    items.Pick()        // "any": only the bare `T` accepts a `List<int>`
    5.Kind()            // "comparable": `T` is `int`, the receiver's own type
    new Object().Kind() // "object": `object` is not `IComparable`, so the generic one does not apply
}
```

The same holds when an argument is a lambda or a method group: the receiver and the delegate
parameter select the `this` function, never the order the declarations were written in. A receiver
whose type is a type parameter `T` converts only to `object` (and to its constraints), so an
unconstrained `T` calls the `this object` overload for every instantiation, as in C#:

```n#
import System

func Apply(this x: int, f: Func<int, int>): int => f(x)
func Apply(this s: string, f: Func<string, string>): string => f(s)
func Describe(this _value: object): string => "object"
func Describe(this _value: string): string => "string"
func Use<T>(value: T): string => value.Describe()

func examples() {
    5.Apply((x) => x + 1)       // 6
    "a".Apply((s) => s + "b")   // "ab"
    Use("s")                    // "object": inside `Use`, `value` is a `T`, not a `string`
}
```

A lambda argument is typed by the selected parameter, so the compiler chooses the method first and
types the lambda afterwards when the other arguments or an explicit type-argument list identify one
candidate. Same-arity delegate targets that need the lambda body to choose between them remain
declined, as described below. A method group works where its target type identifies one candidate.

An instance method of the receiver wins over an extension of the same name **when it is applicable**.
When none of the receiver's instance overloads accepts the call, the extension methods in scope are
tried next, as in C#: `list.FindAll((value, index) => value > index)` binds an extension
`FindAll(this List<int>, Func<int, int, bool>)` even though `List<int>` declares an instance
`FindAll(Predicate<int>)`, and `app.Use(async (ctx, next) => { await next() })` on a `WebApplication`
reaches `UseExtensions.Use` although `WebApplication` declares an instance
`Use(Func<RequestDelegate, RequestDelegate>)`. The candidates are project `this` functions and
`[Extension]` methods from imported namespaces of referenced assemblies. If nothing binds,
[NL402](./errors/NL402.md) lists the instance and the extension overloads that were considered.
For a **project-declared** class's own single instance method, a written lambda's parameter count and
explicit parameter types are checked before the lambda body is target-typed; when that shape rejects
the instance method, an applicable extension is tried. For a single method or an overload group,
ordinary typed arguments also fall back to extension lookup when no instance overload applies; an
applicable instance overload keeps precedence.

### Writing the type arguments out

Some extensions declare a type argument that nothing in the call could infer — `Cast<T>` names the
type you are casting TO, and `Deserialize<T>` names the type you are parsing INTO. Write it:

```n#
import System.Collections
import System.Linq
import System.Text.Json

func typed(values: IEnumerable, element: JsonElement): int {
    names := values.Cast<string>().ToList()
    weight := element.Deserialize<int>()
    return names.Count + weight
}
```

Explicit type arguments SKIP inference: a candidate whose own type-parameter count differs from the
number you wrote is not a candidate at all, so writing too many or too few reports "no such method"
rather than closing the wrong one. The receiver may be a value type (`JsonElement` above) — an
extension's receiver is its first argument, so the struct's value is passed, never its address.

A written type argument closes a `params` tail too, so the ASP.NET registrations that pair one with
a type argument work as they do in C#. Arguments after the fixed parameters are packed into the
array, none at all is an empty array, and defaulted parameters before the tail may be left out:

```n#
import Microsoft.AspNetCore.Builder

// RequestTimer and Tagger are middleware classes; Todo is the response type.
func configure(app: WebApplication) {
    app.UseMiddleware<RequestTimer>()                 // params object?[] args — empty
    app.UseMiddleware<Tagger>("blue", 7)              // both reach Tagger's constructor
    route := app.MapGet("/todo", () => "todo")
    route.Produces<Todo>()                            // statusCode = 200, contentType = null
    route.Produces<Todo>(201, "text/plain", "application/xml")
    byId := app.MapGet("/todos/{id}", (id: int) => "todo " + id.ToString())
    byId.Produces<Todo>()                             // `{id}` binds to the lambda's `id`
}
```

### Inferred type arguments with optional and `params` parameters

Leaving the type argument to inference works when the call omits defaulted parameters or fills a
`params` tail. Only the arguments you write take part in inference:

```n#
import System.Text.Json
import Microsoft.EntityFrameworkCore

func shapes(set: DbSet<Person>, name: string) {
    json := JsonSerializer.Serialize(5)                          // Serialize<int>(5, options = null)
    q := set.FromSqlRaw("SELECT * FROM People WHERE Name = {0}", name)  // TEntity from the receiver
    all := RelationalQueryableExtensions.FromSqlRaw(set, "SELECT * FROM People")
}
```

A call whose array argument is already built passes it through unpacked, and a type parameter that only
an omitted parameter mentions cannot be inferred (write it). When generic and non-generic overloads
both apply, the compiler compares each supplied argument's conversion to the candidates' effective
parameter types. For extension calls, the reduced receiver is argument zero and its conversion to each
candidate's `this` parameter participates in the same comparison as every written argument. If the
receiver and an explicit argument favor different candidates, they are incomparable; an aggregate
conversion score cannot decide between them. A strictly better parameter list wins. When effective
parameter types and applicable parameter counts tie, the non-generic method wins. All applicable generic
and non-generic candidates are compared together: incomparable candidates remain ambiguous only when no
other candidate is better than each of them. Optional candidates with
identical supplied parameter types but different numbers of declared parameters also remain ambiguous,
matching C#'s optional-parameter tie-break. Runtime-value coverage checks that `Task.WhenAll(first, second)`
over two `Task<int>` values returns `Task<int[]>`, that `WhenAny` keeps its typed result, that
`Array.Sort(int[])` and `Array.IndexOf` choose the generic overloads, and that
`Encoding.UTF8.GetBytes(JsonSerializer.Serialize(values))` produces the expected JSON bytes.

Constraints on type parameters (`class`, `struct`, `new()`, and type constraints) are checked before
an overload is considered. A source class with a declared public parameterless constructor can satisfy
`new()` before the type is baked. A null literal contributes no inference bound; the receiver or another
argument must bind that type parameter.

Generic inference accumulates exact, lower, and upper bounds, then fixes a type argument that satisfies
all bounds and their implicit conversions. A value type and its nullable lift fix to the nullable type,
including when the value type is a source enum still being emitted. For example,
`Enumerable.Contains` can infer `object` from `IEnumerable<object>` and a `string` value. Invariant
positions still require matching exact bounds.

### Written type arguments with a lambda

When you write the type arguments, an inline lambda is bound after they are fixed: it can only convert to
a delegate parameter with the same number of parameters, which is how
`services.AddSingleton<Svc>(sp => new Svc())` chooses the factory overload over the instance one. Two
same-arity overloads such as `Action<T>` and `Func<T, int>` both accept `_ => ...`, and parameterless
`Action` and `Func<T>` both accept `() => ...`. When overloads like these differ only in what the
lambda body returns, the compiler uses the overload that analysis chose with the body's type known. So
`Task.Run<int>(() => 1)` and `Task.Run<int>(() => { return 1 })` bind `Func<int>`, not
`Func<Task<int>>`.

A public generic method inherited from an external base is callable bare, through `this`, or through an
expression receiver, with its type arguments written (`Set<Person>()` inside a `DbContext` subclass).
Source declarations are filtered by generic arity, so a derived `Set(int)` leaves an inherited
`Set<Person>()` candidate available. Protected generic methods from external bases remain unsupported.
Inherited calls inside a lambda or local function also remain unsupported because the receiver is a
closure. For explicit generic calls with an inline lambda, the written type arguments close the
candidates first and the lambda's parameter count narrows them. If more than one candidate is left,
the overload analysis selected (with the lambda body typed) is the one that is called.

### Extensions over a type parameter

A type parameter constrained to an interface IS that interface for an extension call:

```n#
import System.Collections.Generic
import System.Linq

func CountOf<T>(items: T): int where T: IEnumerable<string> {
    return items.Count()
}
```

A member the CONSTRAINT itself declares wins over an extension of the same name, which is the same
precedence an ordinary receiver keeps. The constraint types a **lambda argument** at such a call too,
because the receiver it fixes is what the call's own type parameters are inferred from:

```n#
func WidestOf<T>(items: T): int where T: IEnumerable<string> {
    return items.Max(item => item.Length)     // `item` is a `string`
}
```

**One** constraint answers. A type parameter with two of them keeps its own member surface, because
choosing between the two would be a guess; write the call on a concrete receiver, or take
`IEnumerable<string>` directly, when you need one.

### Generic receiver functions

A top-level `func` can take a `this` parameter too, and a generic one is called with receiver
syntax exactly like a generic extension. The receiver is the call's first argument, so the type
arguments are inferred from it first, then from the arguments that follow:

```n#
import System

func Tag<T>(this value: T, note: string): string => note + value.ToString()
func Echo<T>(this value: T): T => value
func Map<T, R>(this value: T, f: Func<T, R>): R => f(value)

func main() {
    Console.WriteLine(5.Tag("ok"))            // "ok5"      T is int
    Console.WriteLine("abc".Echo().Length)    // 3          the result is a string
    Console.WriteLine(5.Echo<int>() + 1)       // 6          type arguments may be explicit
    Console.WriteLine(5.Map(x => x * 2))      // 10         T from the receiver, R from the lambda
}
```

Cross-project extension lookup does not yet discover N# `this` functions declared in a referenced N#
project.

A value-type receiver closes `T` on the value type itself, so the value is passed as-is, not boxed.
Inside the function, `value` has every member `object` gives every type, plus the members of its
constraints ([Generic Constraints](#generic-constraints)).

When the `this` parameter is a constructed generic type, inference reads the receiver through that
type's matching interface or base type. Exact matches take precedence; arrays also provide their
CLR sequence interfaces. For example, `List<int>` and `int[]` both infer `T` as `int` for
`IEnumerable<T>`:

```n#
import System
import System.Collections.Generic

func Joined<T>(this items: IEnumerable<T>, seed: string): string {
    result := seed
    for item in items { result = result + item.ToString() }
    return result
}

func Head<T>(this items: List<T>): T => items[0]

func main() {
    values := new List<int>()
    values.Add(1)
    numbers := [3, 4]
    Console.WriteLine(values.Head())
    Console.WriteLine(values.Joined("list:"))
    Console.WriteLine(numbers.Joined("array:"))
}
```

If the receiver implements the same generic interface at different type arguments, it supplies no
inference bound for that interface. The function is not offered when no other written argument fixes
the type parameter. If another argument does fix it, the closed receiver parameter is checked against
the receiver's interfaces before the function is offered.

The result keeps its closed type in the surrounding expression, so receiver calls can be used in
arithmetic, comparisons, and conditions. When an instance member and a top-level `this` function
have the same name, the receiver's instance member wins; the top-level function is considered only
after instance members and imported extension methods:

```n#
func Len(this value: string): int => value.Length

func main() {
    name := "abc"
    Console.WriteLine(name.Len() + 1)       // 4
    if name.Len() > 2 {
        Console.WriteLine(name.Len() == 3)  // true
    }
}
```

## Best Practices

### 1. Use Expression-Bodied Members for Simple Functions

```n#
// Good
func double(x: int): int => x * 2

// Less concise
func double(x: int): int {
    return x * 2
}
```

### 2. Prefer Async/Await Over .ContinueWith

```n#
// Good
async func fetchAndProcess(): string {
    data := await fetchDataAsync()
    return processData(data)
}

// Avoid
func fetchAndProcess(): Task<string> {
    return fetchDataAsync().ContinueWith(t => processData(t.Result))
}
```

### 3. Use Local Functions for Helper Logic

```n#
func processOrders(orders: List<Order>): List<OrderResult> {
    func isValid(order: Order): bool {
        return order.Total > 0 && order.Items.Count > 0
    }

    return orders
        .Where(isValid)
        .Select(o => new OrderResult { Id: o.Id, Status: "Processed" })
        .ToList()
}
```

### 4. Use Pattern Matching in Functions

```n#
func getDiscount(customerType: string): double => match customerType {
    "Premium" => 0.20,
    "Gold" => 0.15,
    "Silver" => 0.10,
    _ => 0.0
}
```

## Complete Example

Here's a complete example demonstrating various function features:

```n#
import System
import System.Linq
import System.Threading.Tasks
import System.Collections.Generic

package FunctionExample

class DataProcessor {
    // Expression-bodied property
    IsReady: bool => data != null

    data: List<string>

    constructor() {
        data = new List<string>()
    }

    // Basic function
    func addItem(item: string) {
        data.Add(item)
    }

    // Function with optional parameter
    func getItems(filter: string = ""): List<string> {
        if string.IsNullOrEmpty(filter) {
            return data
        }
        return data.Where(d => d.Contains(filter)).ToList()
    }

    // Generic function
    func transform<T>(mapper: Func<string, T>): List<T> {
        return data.Select(mapper).ToList()
    }

    // Async function
    async func processAsync(): Task<int> {
        async func validateAsync(item: string): Task<bool> {
            await Task.Delay(10)
            return !string.IsNullOrEmpty(item)
        }

        count := 0
        for item in data {
            if await validateAsync(item) {
                count += 1
            }
        }
        return count
    }

    // Expression-bodied function
    func getCount(): int => data.Count
}

// Extension method
static class Extensions {
    func Double(this value: int): int => value * 2
}

func main() {
    processor := new DataProcessor()
    processor.addItem("apple")
    processor.addItem("banana")
    processor.addItem("cherry")

    // Lambda expressions
    lengths := processor.transform<int>(s => s.Length)
    Console.WriteLine($"Lengths: {string.Join(", ", lengths)}")

    // Async
    count := await processor.processAsync()
    Console.WriteLine($"Valid items: {count}")

    // Extension method
    x := 5
    doubled := x.Double()
    Console.WriteLine($"Doubled: {doubled}")
}
```

## Next Steps

- **[Types Guide](types.md)** - Learn about classes, unions, records, and interfaces
- **[Pattern Matching](pattern-matching.md)** - Deep dive into pattern matching
- **[Language Tour: Async/Await](language-tour.md#asyncawait)** - Async functions and streams
- **[Systems N#](systems.md)** - `[hot]` functions, `Result<T,E>`, and the performance lane

## Resources

- [Project README](https://github.com/schneidenbach/nsharplang/blob/main/README.md)
- [Examples](/examples/)
