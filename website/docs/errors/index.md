---
sidebar_label: All error codes
sidebar_position: 0
title: "N# error reference"
---

# N# error reference

Every diagnostic `nlc` prints carries a code, and every code has a page here. The compiler prints
the page's address on the last line of the diagnostic:

```text
error NL324: `Circle` does not implement 2 inherited abstract members: `Perimeter`, `Name`
  --> shapes.nl:7, column 7

Read more: https://schneidenbach.github.io/nsharplang/docs/errors/NL324
```

There are eighty **active `NL` codes** (retired numbers, including `NL904`, stay retired), produced by the compiler and the linter, and nineteen **`NSYS`
codes**, produced by the systems analyzer when a project opts into a systems policy. The compiler
codes are grouped by the stage that reports them: the first digit tells you how far your program
got before something went wrong.

| Band | Reported by | What it means |
|---|---|---|
| `NL0xx` | the linter | The program compiles; something in it is dead, missing, or hiding a bug. |
| `NL1xx` | the parser | The text is not N#. Nothing else has run yet. |
| `NL2xx` | the type system | A type could not be found, inferred, or reconciled. |
| `NL3xx` | semantic analysis | The names and the control flow do not hold together. |
| `NL4xx` | call binding | A call does not match anything callable. |
| `NL5xx` | pattern matching | A `match` is incomplete, impossible, or ill-typed. |
| `NL6xx` | operator declarations | An `operator` overload is not a legal one. |
| `NL7xx` | imports | An `import` cannot be resolved, or resolves to two things. |
| `NL8xx` | type declarations | A class, struct or record declares an impossible shape. |
| `NL9xx` | the compiler | Convention, nullability, and the state of your references. |
| `NSYSxxx` | the systems analyzer | A systems policy — `[hot]`, `alloc(none)`, `[boundary]`, an `aotTarget` — was violated. |

Severity is policy, not code range: N# is **near-zero-warnings**, so almost every code in this
reference is a build-blocking error. The deliberate exceptions are noted on their own pages.

## Lint rules — `NL0xx`

The linter runs on every `nlc check`, `nlc build` and `nlc test`, and its findings block the build.
These are not style rules; style is `nlc format`'s job and produces no diagnostics at all.

| Code | Rule |
|---|---|
| [`NL001`](./NL001.md) | A local is declared and never read. |
| [`NL002`](./NL002.md) | A name resolves to nothing, and an import would fix it. |
| [`NL003`](./NL003.md) | A null check on an expression that cannot be null. |
| [`NL004`](./NL004.md) | An `async` function that never awaits. |
| [`NL006`](./NL006.md) | A statement that cannot be reached. |
| [`NL010`](./NL010.md) | An `import` nothing in the file uses. |
| [`NL011`](./NL011.md) | A `catch` block with an empty body. |
| [`NL012`](./NL012.md) | A parameter the function never reads. |
| [`NL016`](./NL016.md) | A redundant null check — the value was already narrowed. |
| [`NL020`](./NL020.md) | A local that shadows a name from an enclosing scope. |

## Syntax — `NL1xx`

| Code | Rule |
|---|---|
| [`NL101`](./NL101.md) | A token the parser did not expect here. |
| [`NL102`](./NL102.md) | A token the parser required and did not find. |
| [`NL103`](./NL103.md) | A construct the compiler cannot represent or emit. |
| [`NL104`](./NL104.md) | The file ended while something was still open. |
| [`NL105`](./NL105.md) | A literal the compiler cannot read as a literal. |
| [`NL106`](./NL106.md) | A `{` with no `}`. |
| [`NL107`](./NL107.md) | A `(` with no `)`. |
| [`NL108`](./NL108.md) | A `[` with no `]`. |
| [`NL109`](./NL109.md) | A reserved word used as a name. |
| [`NL110`](./NL110.md) | A preprocessor directive N# does not have. |
| [`NL111`](./NL111.md) | An expression nested more than 512 levels deep. |

## Types — `NL2xx`

| Code | Rule |
|---|---|
| [`NL201`](./NL201.md) | A written type name resolves to nothing. |
| [`NL202`](./NL202.md) | A value of one type is used where another is required. |
| [`NL203`](./NL203.md) | A `:=` whose right-hand side has no inferable type. |
| `NL204` | A cast or `as` between types with no conversion. |
| [`NL207`](./NL207.md) | A type argument that is not a legal argument here. |
| [`NL208`](./NL208.md) | A type argument that violates the parameter's constraints. |
| [`NL209`](./NL209.md) | A bare name has more than one visible declaration. |

## Semantics — `NL3xx`

| Code | Rule |
|---|---|
| [`NL301`](./NL301.md) | A variable used before it is declared, or never declared. |
| [`NL303`](./NL303.md) | A member that the receiver's type does not have. |
| [`NL304`](./NL304.md) | A read of something not assigned on every path. |
| [`NL305`](./NL305.md) | A path out of a value-returning function with no `return`. |
| [`NL306`](./NL306.md) | Two declarations of the same name in one scope, or of one free-function name in one namespace. |
| `NL307` | A dependency that closes a cycle. |
| [`NL308`](./NL308.md) | A member the calling code is not allowed to see — not exported from its package, or kept in by a written `private`/`protected`/`internal`. |
| [`NL309`](./NL309.md) | A write to a `readonly` field outside its constructor. |
| [`NL310`](./NL310.md) | An expression that must be a compile-time constant and is not. |
| [`NL311`](./NL311.md) | A modifier that is not legal on this declaration. |
| [`NL312`](./NL312.md) | A statement after control has already left. |
| [`NL313`](./NL313.md) | An expression evaluated as a statement, with its value dropped. |
| [`NL314`](./NL314.md) | An error-returning result used without being verified. |
| [`NL315`](./NL315.md) | A must-use result discarded. |
| [`NL316`](./NL316.md) | A declaration that shadows an enclosing one. |
| [`NL317`](./NL317.md) | An event subscribed without `on`/`off`. |
| [`NL318`](./NL318.md) | An event subscription that is not a legal one. |
| [`NL319`](./NL319.md) | Control leaving a `finally` block. |
| [`NL320`](./NL320.md) | A `lock` on a value type. |
| [`NL321`](./NL321.md) | An array allocation with constructor arguments or a C#-style initializer. |
| [`NL322`](./NL322.md) | A member write through a copy of a value, which would be discarded. |
| [`NL323`](./NL323.md) | A feature that parses but is deliberately not available in production builds. |
| [`NL324`](./NL324.md) | An inherited `abstract` member with no implementation. |
| [`NL325`](./NL325.md) | A declared interface the type does not fully implement. |
| [`NL326`](./NL326.md) | A mutable instance field in a `readonly struct`. |
| [`NL327`](./NL327.md) | `this` or `base` where there is no current instance. |
| [`NL328`](./NL328.md) | A field initializer that reaches the instance being built. |
| [`NL329`](./NL329.md) | A struct field initializer with no constructor to run in. |
| [`NL330`](./NL330.md) | A loop variable annotated with a type its elements cannot become. |
| [`NL331`](./NL331.md) | A local function reading the enclosing function's `ref`, `out` or `in` parameter. |
| [`NL332`](./NL332.md) | A `yield` inside a protected region that cannot resume. |
| [`NL333`](./NL333.md) | A `using` resource with no way to be released. |
| [`NL334`](./NL334.md) | An `async` lambda whose target delegate returns no task. |
| [`NL335`](./NL335.md) | A lambda whose body is missing the `async` keyword. |
| [`NL336`](./NL336.md) | A bare `throw` with no `catch` handler to re-throw from. |
| [`NL337`](./NL337.md) | An event a type declared, read, raised or assigned from outside that type. |
| [`NL338`](./NL338.md) | An event declared over a type that is not a delegate. |
| [`NL339`](./NL339.md) | One type name declared in two files of one namespace. |
| [`NL340`](./NL340.md) | A `throw` written as a value where nothing can say what the expression is worth. |
| [`NL341`](./NL341.md) | A direct call to the runtime's finalizer slot. |
| [`NL342`](./NL342.md) | A write to an interface's value member, which is a read slot. |
| [`NL343`](./NL343.md) | A write to an `init` member after the object exists. |
| [`NL344`](./NL344.md) | A creation that does not set a `required` member. |
| [`NL345`](./NL345.md) | An explicit implementation of an interface the type does not implement. |
| [`NL346`](./NL346.md) | An explicit implementation of a member the interface does not declare. |
| [`NL347`](./NL347.md) | One interface slot implemented explicitly twice. |
| [`NL348`](./NL348.md) | A modifier word on an explicit interface implementation. |
| [`NL349`](./NL349.md) | A generic interface named without the arguments it is implemented with. |
| [`NL350`](./NL350.md) | A value returned from an iterator. |
| [`NL351`](./NL351.md) | A `yield` or `await` inside a `lock` statement. |
| [`NL352`](./NL352.md) | An `await` inside a catch filter. |
| [`NL353`](./NL353.md) | An `await` outside an async function or lambda. |
| [`NL354`](./NL354.md) | A member that hides an inherited virtual member instead of overriding it (warning). |
| [`NL355`](./NL355.md) | A `ref`, `out`, `in` or `&T` parameter, or a `Span<T>`/`ref struct` parameter, on a `func*`, `async func*` or `async func`. |

## Calls — `NL4xx`

| Code | Rule |
|---|---|
| [`NL401`](./NL401.md) | A call with the wrong number of arguments. |
| [`NL402`](./NL402.md) | A call that matches no overload. |
| [`NL405`](./NL405.md) | A parameter declaration that is not legal. |
| [`NL407`](./NL407.md) | A `params` parameter that is not last. |
| [`NL409`](./NL409.md) | A required parameter after an optional one. |
| [`NL410`](./NL410.md) | A default value that is not legal for the parameter. |
| [`NL411`](./NL411.md) | A method named but not called, where a value is required. |
| [`NL412`](./NL412.md) | A call target that is not a function, method or callable value. |
| [`NL413`](./NL413.md) | A member, local or parameter named before `(` whose value is not a delegate. |
| [`NL414`](./NL414.md) | A call that two overloads match equally well. |
| [`NL415`](./NL415.md) | A type named before `(` like a function, where N# wants `new`. |
| [`NL416`](./NL416.md) | A `main` whose signature the runtime cannot use as an entry point. |

## Patterns — `NL5xx`

| Code | Rule |
|---|---|
| [`NL501`](./NL501.md) | A `match` that does not cover every case. |
| `NL502` | An arm no value can reach, because an earlier arm covers it. |
| [`NL503`](./NL503.md) | A pattern that is not a legal pattern. |
| [`NL504`](./NL504.md) | A pattern that cannot match the type being matched. |
| [`NL505`](./NL505.md) | A `when` guard that is not boolean. |
| [`NL506`](./NL506.md) | A pattern that can never match anything. |

## Operators — `NL6xx`

| Code | Rule |
|---|---|
| [`NL601`](./NL601.md) | An `operator` declaration that is not a legal overload. |
| [`NL602`](./NL602.md) | An `operator` with the wrong number of parameters. |

## Imports — `NL7xx`

| Code | Rule |
|---|---|
| [`NL701`](./NL701.md) | An `import` that resolves to nothing. |
| [`NL702`](./NL702.md) | Two imports that bring in the same name. |
| [`NL703`](./NL703.md) | An import cycle. |
| [`NL704`](./NL704.md) | A namespace that does not exist. |

## Type declarations — `NL8xx`

| Code | Rule |
|---|---|
| `NL801` | More than one base class. |
| `NL802` | A base class declared `sealed`. |
| `NL803` | `new` on an `abstract` type. |
| `NL806` | A constructor declaration or call that is not legal. |

## Compiler diagnostics — `NL9xx`

| Code | Rule |
|---|---|
| [`NL903`](./NL903.md) | A name whose casing contradicts N#'s visibility convention. |
| [`NL908`](./NL908.md) | `ref` was used for an `in` parameter; `in` makes the read-only reference explicit. **Warning** — the call is valid. |
| [`NL905`](./NL905.md) | A nullable value dereferenced, indexed or called without a guard. |
| [`NL907`](./NL907.md) | A nullable unwrap that can fail, or was not needed (warning). |
| [`NL923`](./NL923.md) | A referenced assembly failed to load, and names went unresolved because of it. **Advisory warning** — the one code in this range that never blocks a build. |
| [`NL930`](./NL930.md) | `[MethodImpl]` on a declaration that has no implementation flags to set. |
| [`NL931`](./NL931.md) | A `[MethodImpl]` value with a bit no `MethodImplOptions` member defines. |
| [`NL932`](./NL932.md) | A `MethodImplOptions` combination the CLR's type loader will refuse for this member. |
| [`NL933`](./NL933.md) | An attribute applied to a declaration its `[AttributeUsage]` excludes. |
| [`NL934`](./NL934.md) | An attribute applied twice where its `[AttributeUsage]` allows only one. |
| [`NL935`](./NL935.md) | An attribute written at a position N# has none — a target prefix. |
| [`NL936`](./NL936.md) | `nlc build` found no source file to compile — the project has only test files, or no `.nl` files at all. |

## Systems policy — `NSYSxxx`

These are reported only where a project opts in: `language.systems` in `project.yml`, a `[hot]` or
`[boundary]` function, an `alloc(none)` block, or an `aotTarget`. See
[Systems Programming](../systems.md).

| Code | Rule |
|---|---|
| [`NSYS001`](./NSYS001.md) | A heap allocation in systems-strict code that is not marked `alloc`. |
| [`NSYS010`](./NSYS010.md) | An allocation on a `[hot]` or `alloc(none)` path. |
| [`NSYS020`](./NSYS020.md) | A boxing conversion on a hot path. |
| [`NSYS030`](./NSYS030.md) | A delegate or closure constructed on a hot path. |
| [`NSYS040`](./NSYS040.md) | Runtime dispatch on a hot path. |
| [`NSYS050`](./NSYS050.md) | A call to an external function with no systems summary. |
| [`NSYS060`](./NSYS060.md) | A call that blocks AOT or trimming for the declared target. |
| [`NSYS070`](./NSYS070.md) | A systems-hostile type on a `[hot]` or `[boundary]` signature. |
| [`NSYS080`](./NSYS080.md) | A `stackalloc` or ref-like value whose lifetime cannot be proven. |
| [`NSYS090`](./NSYS090.md) | A disposable resource with no obvious disposal path. |
| [`NSYS100`](./NSYS100.md) | A memory-safety operation outside an `unsafe` block. |
| [`NSYS110`](./NSYS110.md) | A `[hot]` use of something that needs warmup first. |
| [`NSYS120`](./NSYS120.md) | An unguarded trap — a throw or an unbounded index — on a hot path. |
| [`NSYS130`](./NSYS130.md) | A pooled buffer rented and not returned. |
| [`NSYS140`](./NSYS140.md) | A concurrency primitive with no systems semantics. |
| [`NSYS150`](./NSYS150.md) | A sidecar `HotSummary` that cannot be audited for drift. |
| [`NSYS160`](./NSYS160.md) | A `Result` returned by a call and ignored. |
| [`NSYS170`](./NSYS170.md) | A `Result` ABI a systems surface cannot carry. |
| [`NSYS180`](./NSYS180.md) | An `[allow]` waiver with no `reason`. |

## Codes that were retired

A diagnostic code is a promise: spell this mistake and the compiler will name it. Twenty-three codes
were published for years without a single place in the compiler that could report them, so the
promise could not be kept and no honest page could be written for them. They were retired on
2026-09-03, each one naming the code that enforces the rule instead.

| Retired | What reports the rule now |
|---|---|
| `NL205` ambiguous type | `NL303`, [`NL704`](./NL704.md) |
| `NL206` cannot resolve type | [`NL201`](./NL201.md) |
| `NL302` undefined type | `NL201` for a type name, `NL301` for a name in expression position |
| `NL403` missing required parameter | [`NL401`](./NL401.md) |
| `NL404` duplicate parameter | [`NL306`](./NL306.md) |
| `NL406` ref/out mismatch | [`NL202`](./NL202.md) |
| `NL408` multiple `params` | [`NL407`](./NL407.md) |
| `NL603` comparison operator pair | nothing — the rule was never written |
| `NL604` conversion operator invalid | nothing — the rule was never written |
| `NL804` interface implementation missing | [`NL325`](./NL325.md) |
| `NL805` duck interface mismatch | `NL202`, at the argument that does not satisfy the interface |
| `NL901` unused variable | [`NL001`](./NL001.md) |
| `NL902` unreachable code | [`NL006`](./NL006.md) |
| `NL904` obsolete usage | nothing — N# has no obsolete-member rule |
| `NL950`–`NL954` allocation, boxing, dispatch | `NSYS010`, `NSYS020`, `NSYS030`, [`NSYS040`](./NSYS040.md) |
| `NL960`–`NL963` AOT | [`NSYS060`](./NSYS060.md) |

These numbers are **retired, not reused**. `NL906` was retired earlier for the same reason, and the
slot was not reused either.
