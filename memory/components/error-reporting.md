# Error Reporting Component

**Owner:** `src/NSharpLang.Compiler.Model/CompilerError.nl`, `ErrorCode.nl`,
`ErrorSeverity.nl`, `ErrorMessageBuilder.nl`, `ErrorSuggestions.nl`, `ErrorSuggestionHelpers.nl` (N#).
The former C# `src/NSharpLang.Compiler/ErrorReporting.cs` was deleted with `Parser.cs` (task 016);
the `ParseResult` record it held retired with the C# parser.

## Responsibility

Elm-level error messages with rich context, source snippets, type information, and actionable suggestions.

## Architecture

### Two-Tier Error Reporting

1. **Rich errors (via `ErrorMessageBuilder`)** — Elm-style with `HumanExplanation`, `ContextualHint`, type info, and docs URLs. Used for common errors.
2. **Simple errors (via `Analyzer.Error()`)** — Rust-style with source snippet and caret. Used for less common errors.

Rich errors automatically get Elm-style formatting. Simple errors get Rust-style formatting.

### Key Classes

- **`CompilerError`** — Record with rich context fields (`HumanExplanation`, `ActualType`, `ExpectedType`, `ContextualHint`, `Suggestions`, `DocsUrl`)
- **`DiagnosticCatalog`** — Central policy for diagnostic metadata, default severities, categories, and build-blocking behavior across compiler, linter, CLI, MSBuild, and LSP surfaces.
- **`ErrorMessageBuilder`** — Static factory methods that create Elm-style errors: `TypeMismatch`, `ReturnValueRequiresReturnType`, `ReturnValueInVoidFunction`, `ReturnTypeMismatch`, `UndefinedVariable`, `UndefinedFunction`, `UndefinedType`, `NonExhaustiveMatch`, `WrongArgumentCount`, `WrongArgumentType`, `ImportNotFound`, `UnexpectedToken`, `MissingReturn`, `DuplicateDeclaration`, `UndefinedMember`, `ControlTransferOutOfFinally`, `LockRequiresReferenceType`
- **`TypeConversionSuggester`** — Context-aware hints for type mismatches (string↔int, nullable, arrays)
- **`SmartSuggester`** — Typo detection via Levenshtein distance with scoring

### Formatting Paths

| Method | Used By | Colors | "Hint:" prefix |
|--------|---------|--------|---------------|
| `Format()` → `FormatElmStyle()` | `nlc build`, `nlc run`, `nlc test` (stderr) | ANSI | Yes |
| `Format()` → `FormatRustStyle()` | Same commands, for an error with no HumanExplanation | ANSI | No (uses "help:") |
| `FormatForTooling()` | LSP, MSBuild task | No | No (raw text) |
| `FormatForMsBuild()` | MSBuild single-line | No | No (inline) |
| `OutputFormatter.DiagnosticsToText()` | CLI `--text` | No | Yes |
| `OutputFormatter.DiagnosticsToJson()` | CLI JSON (default) | No | Raw field |

**`FormatElmStyle` and `OutputFormatter.DiagnosticsToText` render the same body.** Both open with the
diagnostic's `Message` — the INSTANCE of the failure, which names the assembly, the member or the
columnar decline site — and follow it with `HumanExplanation`, the sentence that is the same for
every instance of that code. `FormatElmStyle` used to print only the explanation, so `nlc build`
reported a columnar decline as `-- ERROR --- Probe.nl` plus one generic sentence while
`nlc check --text` on the same source named `Declined at parse.interface: … (Probe.nl:3:1)`. It also
dropped the singular `Suggestion` and printed `Read more:` only when the error carried an explicit
`DocsUrl`; both now match the `--text` rendering, with the docs URL resolved from the catalog exactly
as `CodeIntelligenceDiagnostics.FromCompilerError` resolves it. The two surfaces still differ in
their HEADER — `-- ERROR ---  file` against `── [NL103] ERROR ─── file:line:col ──` — and in the
`Read more:` / `See:` label; nothing else.

**Important:** `ContextualHint` values must NOT include "Hint: " prefix — formatters add it when needed.

### Tooling Span Contract

- Compiler diagnostics carry authoritative `Line`, `Column`, and `Length` through `CompilerError`; LSP and Playground markers use those exact spans.
- Linter diagnostics carry `Location` plus `Length`; VS Code, `nlc check`, `nlc lint`, and Playground markers must use the stored linter span instead of re-searching message text in the source line.
- Shorthand declarations such as `message := "hi"` store the identifier column, so identifier-anchored diagnostics (including hygiene diagnostics like `NL001` unused-variable) underline `message`, not the `:=` operator or the tail of the identifier.
- Name lookup diagnostics should underline the unresolved name itself: missing variables (`NL301`) and missing bare call targets (`NL412`) underline the identifier being resolved, while missing members (`NL303`) underline the requested member name, including symbols requested through file-import aliases such as `Lib.MissingThing`, unknown object-initializer member names (`new H { Itmes: ... }` — also covers closed generic instantiations, union case properties, and reliable BCL receivers, each with did-you-mean suggestions), and a union case construction naming a case the union doesn't declare (`new Result.Sucess<int>` underlines the qualified case reference).
- File-import diagnostics (`NL701`, `NL702`, `NL703`, and file-import `NL010`) underline the quoted path token that the developer must edit; import collisions point at the later duplicate import path rather than `(0,0)` or the `import` keyword.
- Semantic diagnostics should mark the smallest useful token or expression: wrong argument type (`NL202`) underlines the offending argument expression, wrong argument count (`NL401`) underlines the callable name, and possible null access (`NL905`) underlines the nullable receiver path instead of punctuation such as `.` or `(`.
- No matching overload diagnostics (`NL402`) underline the callable name for both CLR/reflection and N# overload groups, and should include available candidate signatures when the compiler has them.
- General type mismatch diagnostics (`NL202`) should underline the value that has the wrong type, including local/field/assignment values, enum member initializer values, object-initializer member values (`new T { Member: value }` — the member's declared type is the expected type, with closed-generic members like `Items: List<Pt>`, `Item: T` on `Box<Pt>`, and union case properties resolved under the instantiation's substitution), expression-bodied function/property values, non-boolean `if`/`while`/`for`/ternary conditions, mismatched array elements, mismatched match arm values, assigned void calls, and invalid returned values.
- `stackalloc` lengths get full semantic analysis in every systems policy (including `[boundary]`/audit where `NSYS080` is only a warning): a non-int length (anything that doesn't widen implicitly from `byte`/`sbyte`/`short`/`ushort`/`char`) and a constant negative length are `NL202` at the length expression, and an undefined name inside the length is a normal `NL301`.
- Operator type diagnostics (`NL202`) underline the single bad operand when only one side violates the operator contract, and underline the operator token when both sides make the operator itself the smallest useful location.
- Operator declaration diagnostics underline the operator syntax, not the declaration fallback: missing `static` on an overload underlines the visible `operator` keyword, while unsupported operators and parameter-count errors underline the operator symbol/name such as `%` or `true`.
- Missing required expressions after visible statement keywords (`if`, `while`, `assert`, `print`, `throw`, `yield`, `using`, `lock`, `switch`, and `in`) underline the owning keyword so VS Code shows a visible squiggle on the actionable keyword. Missing initializer or assignment values underline the owning variable or assignment target when available instead of a one-character `:=` or `=` token.
- Diagnostic spans should prefer full visible tokens over single-character whitespace insertion slots. If a visible owning identifier or keyword exists, underline that token so IDE squiggles are easy to see.
- Missing closing brace diagnostics underline the visible owner token when available, such as a function/type name or a control-flow keyword, instead of the one-character opening brace.
- Missing closing parenthesis diagnostics underline the visible owner token when available, such as the callable name in `print("hello"` or the function name in `func main(`, instead of an invisible end-of-line insertion slot.
- Missing closing bracket diagnostics underline the visible owner token when available, such as the assigned variable in `nums := [1, 2` or the indexed receiver in `nums[0`, instead of the one-character opening bracket.
- Invalid `using let` tuple deconstruction diagnostics underline the tuple pattern, such as `(left, right)` in `using let (left, right) := getPair()`, instead of the following block opener or a synthetic `<error>` variable.
- Parser, analyzer, and linter diagnostics that do not pass an explicit span length infer the full visible token from the source line before publishing to CLI, LSP, or Playground. Explicit one-character spans are reserved for true insertion points or single-character punctuation diagnostics.
- Missing parameter separators such as `func greet(name string)`, member separators such as `Name string`, and function return separators such as `func answer() int` underline the owning parameter, field, or function name, not the whitespace insertion slot or following type token.
- Malformed parameter lists underline the visible token or range the developer needs to fix: `func main(: string)` underlines `string`, `func main(name:)` underlines `name`, `func main(name: string, )` underlines `name: string,`, and empty generic slots such as `<T,>` or `<>` underline the visible generic parameter list instead of a one-character `:`, `)`, or `>`.
- Missing field types, including `Name:` before another field declaration, empty generic type arguments, incomplete `new` expressions, and object initializer members missing `:` underline the field name, generic type expression, `new` keyword, or initializer member name that owns the missing syntax.
- Other parser recovery diagnostics avoid punctuation-only markers: missing control-flow bodies underline the owning `if`/`for`/`while` keyword, unsupported prefix `+` underlines the visible `+ value` segment, leading member access such as `.Name` underlines `.Name`, missing `await`/`must` operands underline the keyword, and missing lambda or ternary bodies underline the visible lambda/ternary header.
- Incomplete member access diagnostics underline the visible receiver token whenever no member name follows, including same-line continuations such as `name.()` or `name. }`, so the IDE marker is on `name` instead of a one-character `.` or `?.`.
- Parser diagnostics for invalid generic constraints underline the offending constraint token: `where T : class, struct` underlines the later `struct`, and `where T : struct, new()` underlines the redundant `new()`.
- Control-flow placement diagnostics underline the full invalid control keyword (`break`, `continue`, or `return`) when the keyword appears in a context where it cannot run.
- Unreachable-statement diagnostics underline the first unreachable statement token, so keyword-led statements such as `print`, `return`, or `throw` get full-keyword squiggles instead of a one-character marker.
- Target-typed expression diagnostics underline the expression that needs type context; targetless `default` underlines the full `default` keyword.
- Pattern diagnostics should underline the invalid pattern part, not the whole match arm: unknown union cases underline the qualified case name, missing property patterns underline the property name, and list-pattern type mismatches underline the list pattern on the first line when available.
- Declaration diagnostics should underline the duplicate or invalid declaration token, not a one-character fallback: duplicate symbols/types/cases/members underline the duplicate name, duplicate test lifecycle blocks underline the full `setup` or `teardown` keyword, invalid local variable declarations such as `const answer: int` or `let value` underline the full variable name, `params` ordering/type errors underline the params parameter name, required-after-optional errors underline the required parameter name, and invalid default values underline the default expression.
- Missing declaration names underline the visible declaration keyword, such as `func`, `class`, `struct`, `record`, `interface`, `union`, `enum`, or `type`, instead of punctuation like `(`, `{`, or `=`.
- Assignment diagnostics should underline the target or value token that must change: readonly field reassignment (`NL309`) underlines the assigned field name, whether the assignment is direct (`id = ...`) or qualified (`this.id = ...`).
- Shadowing diagnostics (`NL316`) underline the shadowing declaration's NAME (the inner local/parameter), not the `:=`/`let` keyword. Definite-assignment diagnostics for locals (`NL304`) underline the READ of the unassigned variable, not its declaration.

## Error Codes

### Lint Diagnostics (001-099)

N# is near-zero-warnings. Correctness/safety/hygiene lint rules are build-blocking errors; pure-style rules have been deleted and folded into the formatter.

**Active linter rules (all build-blocking errors):**
- `NL001`: Unused variable (prefix intentional unused locals with `_`)
- `NL002`: Missing import
- `NL003`: Unnecessary null check (null check on a value-type literal)
- `NL004`: Async without await
- `NL006`: Unreachable code
- `NL010`: Unused import
- `NL011`: Empty catch (silently swallows exceptions)
- `NL012`: Unused parameter
- `NL016`: Redundant null check (null-equality check on an always-non-null expression)
- `NL020`: Shadowed variable (local shadows an outer-scope variable)

**Deleted pure-style rules** (no longer diagnostics; layout is owned by `nlc format`): `NL005` (use-pattern-matching), `NL008` (camel-case-local), `NL013` (prefer-interpolation), `NL014` (unnecessary-type-annotation), `NL015` (prefer-const), `NL018` (prefer-readonly), `NL019` (empty-block).

Targeted suppression is available via `// nlc:ignore <code>` and `.editorconfig` overrides for configurable rules; the default posture is strict.

### Syntax Errors (100-199)
- `NL101`: UnexpectedToken
- `NL102`: ExpectedToken
- `NL103`: InvalidSyntax. For required columnar-emission failures, the diagnostic keeps the stable first sentence
  `Columnar emission is required for '<assembly>', but the columnar backend declined.` and appends a decline reason
  sentence with the deepest stable site id, human-readable reason, enclosing member when known, and mapped
  file/line/column. The `CompilerError.FileName`, `Line`, `Column`, and `Length` fields point at the declined source
  span when the backend can map it. Set `NSHARP_COLUMNAR_DECLINE_LOG=1` to dump the full columnar decline trace to
  stderr; `NSHARP_DEBUG_LOG=1` also mirrors the trace into `compile-debug.log`.
  **An exception inside a stage is not an NL103.** The parse, plan and emit fault boundaries record a `CompilerFault`
  (stage, member, exception type and message, and `CompilerFault.ExceptionReport`: type, message and stack of the exception and each inner one, spelled out rather than `ToString()`, which a type may override), and the driver reports it as **NL924**
  (`ColumnarEmissionDiagnostics.InternalCompilerError`), outranking every decline in the trace. It used to be an NL103
  `emit.internal-error` carrying `ex.Message` alone, which blamed the code generator even for a parser fault (#444)
  and kept no type or stack (#464). See `memory/components/cli-toolchain.md` "Stage fault boundaries".
  **The SUBJECT of a call decline is the member, not the chain that reaches it.** A callee written with explicit type
  arguments carries its whole dotted spelling as its text, so `emit.call.generic-unresolved` and
  `emit.call.generic-shadowed` used to print the entire receiver where the reader looks for a name — about 1,400
  characters for the language-server conversion's 27-link `WithHandler` chain. `ColumnarDeclineReasonFacts.CalledMemberName`
  is the one rule (everything up to and including the last `.` is the receiver); the chain stays the LOCATION the
  decline points at. Pinned in `ColumnarDeclineReasonFacts.tests.nl`.
- `NL104`: UnexpectedEndOfFile — emitted when `Consume`/`ConsumeIdentifier` reach EOF while a token is still required (e.g. `func`, `class Foo`, or a trailing `<expected>` with no body). The span anchors on the last visible owner token (the keyword/identifier), never on the empty EOF position, and the message reads "...but reached the end of the file" instead of exposing the empty `''` token.
- `NL105`: InvalidLiteral, including unterminated string, character, triple-quoted, and interpolated raw string literals with spans on the literal opener/token
- `NL106-108`: Missing closing brace/paren/bracket, with line-break and empty-list recovery pointing at visible owner tokens when available
- `NL109`: ReservedKeywordAsName — a reserved N# keyword (e.g. `base`, `this`, `new`) used where an identifier is required (field, parameter, variable, or member name after `.`). The diagnostic names the offending keyword ("'base' is a reserved keyword in N#…"), suggests concrete non-keyword renames, and the parser **consumes** the keyword so recovery doesn't re-parse it as an expression and cascade. Note: `value`/`method`/`get`/`set` etc. are NOT N# keywords — they are valid identifiers (only reserved in ILAsm textual syntax, not CLR metadata) and parse/emit cleanly. Emitted by `ConsumeIdentifier` and the member-access-after-dot path in `ParsePostfixExpression`.
- Required-expression `NL102` diagnostics after `:=`, `=`, `print`, `throw`, `if`, `while`, `foreach in`, `await`, `must`, `=>`, ternary `?`/`:`, and similar anchors recover without consuming the next statement, including statements that VS Code auto-indents after a dangling anchor. Declaration and assignment value gaps underline the variable/target name when available; keyword anchors underline the visible keyword; binary operator operand gaps underline the incomplete expression segment such as `1 +` instead of a one-character operator. Parser-recovery placeholders for missing boolean conditions must not cascade into semantic `NL202` diagnostics on whitespace.
- Object initializer members with missing values (`new User { Name: }`) report `NL102` on the property name, not the closing brace.
- Return-value diagnostics for functions with omitted return types underline the function name, because the missing annotation is fixed at the signature rather than at a one-character returned literal.

### Type Errors (200-299)
- `NL201`: TypeNotFound — emitted at declared-type positions (parameter/return/field/property/variable annotations, type aliases, `new` expressions, generic type arguments) when a simple type name resolves through no channel (built-ins, declarations/scopes incl. generic type parameters, using aliases, MLC external types, project symbols, compiler-known generics like `Result`/`Task`/`Func` with the CLR arity-suffix probe). Includes a nearest-in-scope "Did you mean 'X'?" suggestion (Levenshtein ≤ 2). Deliberately lenient cases that do NOT report: dotted/qualified names (namespace-qualified externals, `new Union.Case`), pass-1 signature collection, and lazy cross-file member resolution (no generic type parameters in scope there). Visibility-blocked cross-file types report NL201 (they are not findable from that file); enriching that to an "exists but file-private" message is a known follow-up. Before this check, typos and missing references silently reached IL emission and crashed with a raw `InvalidOperationException`.
- `NL202`: TypeMismatch (assignment, return, argument; return diagnostics distinguish omitted return type, explicit void, and wrong non-void return type)
- `NL203`: CannotInferType
- `NL204`, `NL207`, `NL208`: InvalidCast, InvalidTypeArgument, GenericConstraintViolation

### Semantic Errors (300-399)
- `NL301`: UndefinedVariable
- `NL303`: UndefinedMember
- `NL304`: DefiniteAssignmentError — covers constructor fields, locals AND `out` parameters. A local declared without an initializer (`let x: int`) that is read before it is definitely assigned on every path that reaches the read is an error; the squiggle underlines the offending READ of the variable. An `out` parameter is checked at every EXIT rather than at a read: each `return`, and falling off the end of the body (where the squiggle goes on the parameter that was never filled). A path that `throw`s owes nothing. The caller's half was always modelled — an `out` ARGUMENT marks its target assigned after the call — and the callee's half landed on the soundness arc.
- `NL305`: MissingReturn
- `NL306`: DuplicateDeclaration
- `NL307-310`: CircularDependency, InaccessibleMember, ReadonlyAssignment, ConstantRequired
- `NL311`: InvalidModifier — the inheritance-modifier rule, in three parts. (1) A member declared `override` must have a base member of that name, and that base member must be `virtual`, `abstract`, or a non-`sealed` `override`; the two faults get two sentences ("has no base member of that name" / "is not marked 'virtual', 'abstract' or 'override'") and the span underlines the member NAME. The walk is CONSERVATIVE and silence is its default: it answers only over a source shape it can read, a CLR type it can reflect over, or the implicit `object` at the end of a source chain, and a base that resolves to nothing — or a `:` clause it could not resolve — reports nothing at all. `override func ToString()` on a class with no `:` clause is therefore silent (it takes `object.ToString`'s slot), while `override func GetType()` is an error because `object.GetType` is not virtual. (2) The same two sentences cover an `override` PROPERTY, through a separate pair of classifiers: the source one matches property members only (a base method of that name is not a property slot, and vice versa), and the metadata one walks `GetProperties` and tests the ACCESSORS for `IsVirtual && !IsFinal` — the method classifier structurally cannot answer, because it skips every `IsSpecialName` and a property accessor is one. So `override Message: string => …` on a `class : Exception` is silent while `override HResult: int => …` is an error. (3) A BARE member declared `virtual`, `abstract` or `override` is accepted exactly when `MemberStorageRules` makes it an auto-property (an exported instance member of a class or record class) and it is not `init` — C#'s `public virtual T Name { get; set; }`, for EF Core lazy-loading proxies (2026-10-16; see components/member-storage.md "Dispatched auto-properties"). Every other bare member is a FIELD and gets a sentence naming why (`ReportFieldWithNoSlot`): camelCase/`private` storage, `static`, `readonly`/`const`, `init`, a struct/record struct/union, an interface's value member. Further sentences: a sealed class; `abstract` with an initializer (no storage), outside an abstract class, or in a record; `sealed` without `override`; and `override` over a base property with no setter (a bare member overrides both accessors — C#'s CS0546). `static`, `readonly` and `required` on their own are untouched. (4) IFACE added the `abstract`-owner rule (`ReportAbstractMemberFault`), which returns whether it reported so the override walk beside it does not add a second sentence about one declaration. Two faults, measured at 836aac8af: `class Widget { abstract func Touch() }` reached `TypeBuilder.CreateType` and the whole check printed `Type must be declared abstract if any of its methods are abstract.` with no file, line or column; and `abstract func Touch() { … }` inside an ABSTRACT class was accepted in SILENCE and emitted as a slot, so the body never ran. The verdicts, in order: an INTERFACE member is a slot already; `static abstract` has no slot to dispatch through; an abstract member SUPPLIES NO BODY (checked before the owner, because the body is the more local wrong thing and the dropped-body case is the worse bug); a SEALED class has no derived type to fill the slot; and any other non-`abstract class` owner names itself, with a form-aware suggestion (a plain class becomes `abstract class`; a struct or record struct is sealed by the CLR, so the member must move). A PROPERTY with accessors always has a body, so its body sentence names the body-less spelling — the bare `abstract Name: <type>`, a get/set slot — beside the two get-only ones (an `abstract func`, or an interface's value member) rather than telling the reader to remove a body they cannot remove. (5) IFACE also added the NARROWING-OVERRIDE rule (`ValidateOverrideAccessibility`): `public virtual func Speak()` overridden by `protected override func Speak()` compiled, verified and threw `System.TypeLoadException: … cannot reduce access.` at the first call with no diagnostic. The slot's accessibility is found by the walk `ClassifyOverrideTarget` makes (source members from `DeclaredModifiers`, CLR members from `MethodInfo`, a property's from its getter), reduced to ECMA-335's `MemberAccess` ladder — 1 private, 2 private protected, 3 internal, 4 protected, 5 protected internal, 6 public — and the declared side reads the CASING convention when no visibility word is written, or every unannotated member would look private. Only NARROWING is reported: widening loads and runs, so the CLR is the arbiter here rather than C#'s stricter `CS0507`.
- `NL342`: InterfaceValueMemberWrite — a write through an interface-typed receiver to a member the interface declares as a VALUE. An interface's value member is a GET-ONLY slot (N# has no body-less accessor with which to spell a settable one), so the store has nothing to go into; it used to reach the emitter and decline as an unmodelled statement (`emit.statement.block-child`, node kind 23), which said nothing about the member. Reported from `AnalyzerWriteTargets.ReportReadOnlyPropertyWriteTargetIfNeeded` — ahead of rule 4, and sharing its operator fork, so `=`, `++`, `--` and the compound forms each name what the reader wrote. Only a MEMBER ACCESS answers, and only over a SOURCE interface: an external interface's property carries its own `set` accessor in metadata, which rule 4 already reads.
- `NL324`: AbstractMemberNotImplemented — a CONCRETE class must supply every `abstract` member it inherits. One diagnostic names every missing member (`'Circle' does not implement 2 inherited abstract members: 'Perimeter', 'Name'`), because a half-written subclass is a single mistake with a list attached; the singular sentence is separate so it does not read as a truncated plural, and the span underlines the CLASS name. Matching is by NAME and KIND — a function answers a function, a property answers a property, and a field named `Area` does not implement `abstract func Area()`. The base chain is walked nearest-first so an intermediate concrete override discharges the obligation; a CLR base is settled by one `GetMethods`/`GetProperties` pair, which already returns the most-derived implementation of each slot (so `class X : Stream` names all ten, and `class X : Exception` is silent). Exempt outright: no written base, an `abstract` class, any non-class form, and an unresolved base clause. The walk is STRICTER than NL311's about not guessing — if any link in the chain cannot be opened it abandons the whole report rather than issuing the members it did see.
- `NL325`: InterfaceMemberNotImplemented — a CONCRETE class, struct or record must implement every member of every interface it declares. Same one-diagnostic-with-a-list shape as NL324, same TYPE-name span, its own sentence (`'English' declares an interface but does not implement 2 of its members: 'Farewell', 'Name'`). Three things this rule had to get right that NL324 did not. (1) WHERE THE INTERFACES ARE IS A SYNTACTIC ACCIDENT: the parser splits a class's `: A, B, C` by POSITION — `[0]` to `BaseClass`, the rest to `Interfaces` — so `class R : IDisposable` carries its interface in the base-CLASS slot; both slots are read and each kept only if it RESOLVES to an interface, and NL324 now steps aside when the base-class slot holds one. (2) A MEMBER WITH A BODY IS A DEFAULT IMPLEMENTATION and requires nothing — `DeclaredMemberInfo.HasBody` (defaulted trailing parameter, so no call site moved) is what tells a slot from a default. (3) A CLOSED GENERIC IS A WRAPPER: `IComparable<Version2>` resolves to a `GenericTypeInfo` and every question here is answered by NAME, so the wrapper is opened to its definition once. Supply includes everything inherited from the base-CLASS chain, with a CLR base settled by one `GetMethods`/`GetProperties` pair that excludes abstract members. Functions and VALUE members (fields and properties together — N# writes an interface's value member bare) are matched in separate sets. Exempt: no declared interface, an `abstract` class, an interface declaration, an unresolved or non-interface base entry. Overloads are not distinguished — a name with any concrete overload counts as supplied, the under-reporting direction, and unreachable from N# source, which cannot spell overloads in a class body.
- `NL312`: UnreachableStatement (code after return/throw/exhaustive branches)
- `NL313`: InvalidExpressionStatement (value/member expression written as a statement with no side effect)
- `NL314`: UnverifiedErrorResult (error-tuple result used before the paired error is proven null)
- `NL315`: DiscardedMustUseResult (bare call to a `[MustUse]`-annotated function/method whose result is silently discarded; use the value or discard explicitly with `_ = call()`). Span underlines the callee name.
- `NL316`: ShadowedDeclaration — a local or parameter that shadows a local/parameter from an enclosing function/block scope is a hard, build-blocking error. This compiler check is authoritative: when it fires the file has a compiler error, which suppresses the linter's `NL020` for that file, so the user sees exactly one diagnostic. Shadowing a class member (field/property) is allowed, as are discards/underscore-prefixed names and sibling blocks that reuse a name without nesting.
- `NL317`: EventRequiresOnOff — a .NET event used with `+=`/`-=`/`=` or as a bare value; events are used exclusively through `on`/`off`.
- `NL318`: InvalidEventSubscription — `off` applied to something that is not a subscription returned by `on`, `on` pointed at something that is not a .NET event, or an `on` handler whose delegate type is not the event's.
- `NL319`: ControlTransferOutOfFinally — the CS0157 analog. A `return` anywhere inside a `finally` block (depth-based: a return inside a try/lock/using nested in the finally still counts), or a `break`/`continue` whose target loop/switch was entered at a SHALLOWER finally depth, is an error — ECMA-335 forbids leaving a finally handler, and the emitted `leave` is invalid IL. Legal: `throw`, loops opened inside the finally, and returns inside lambdas/local functions declared in the finally (the analyzer's finally context resets at nested-body boundaries). The span underlines the full control keyword.
- `NL320`: LockRequiresReferenceType — a `lock` whose lockee is a KNOWN value type (numeric/bool/char builtins, struct, enum, record struct, tuple, `T?` over a value type, reflection `IsValueType`) is an error: Monitor locks on object identity. An unconstrained/non-reference-constrained `T` lockee is also rejected with a constraint-specific hint (`where T: class`), because a boxed lock never provides mutual exclusion. The predicate is deliberately conservative — Unknown/External/`GenericTypeInfo` stay silent (never reuse `!IsReferenceType(...)` raw; it answers "can this be null" and would false-positive on external reference types). The span underlines the lockee expression.
- `NL322`: MemberWriteThroughValueCopy — the CS1612 analog. A member WRITE (plain or compound) whose receiver chain passes through a VALUE-typed hop must be rooted in real storage: a local/parameter/`this` (or a bare field of one), a FIELD chain over one of those, or an ARRAY element. Any other value-typed receiver — a List indexer result, a call result, a property result — is a temporary copy: the store would land in the copy and be silently discarded. CONSERVATIVE by design: hops whose types/members cannot be resolved here (unknown generics, unresolved externals) never fire. Reference-typed receivers are storage handles — every expression shape is assignable through them. The span underlines the offending receiver expression.
- `NL323`: FeatureNotImplemented — a language feature is syntactically recognized and represented in the AST, but is intentionally blocked from production builds until its implementation and verification gates land. Current use: non-generic `soa record` declarations for the compiler table-model port; `NSHARP_EXPERIMENTAL_SOA=1` enables only the temporary compiler table-migration proof slice.

### Function/Method Errors (400-499)
- `NL401`: WrongArgumentCount
- `NL402`: NoMatchingOverload
- `NL405`, `NL407`, `NL409`, `NL410`: parameter errors (invalid parameter, `params` not last, a required parameter after an optional one, an invalid default value)
- `NL411`: MethodGroupUsedAsValue (bare method reference used where a value is required; call it or pass it to a delegate parameter)
- `NL412`: UndefinedFunction (bare call target cannot be resolved as a function, method, or callable value)

### Pattern Matching Errors (500-599)
- `NL501`: NonExhaustiveMatch
- `NL502-505`: UnreachablePattern, InvalidPattern, PatternTypeMismatch, GuardNotBoolean
- `NL506`: ImpossiblePattern

### Operator Errors (600-699)
- `NL601`: InvalidOperatorOverload, including operator overload declarations missing required `static`
- `NL602`: OperatorParameterCount

### Import/Using Errors (700-799)
- `NL701`: ImportNotFound
- `NL702-704`: ImportCollision, CircularImport, NamespaceNotFound

### Compiler Diagnostics (900-999)

Under the near-zero-warnings policy these are build-blocking **errors**, not warnings:
- `NL908`: RefArgumentForInWarning — the one active warning in this range; a `ref` argument for an `in` parameter is accepted under C# 12 rules, and the call reports the warning after overload selection. `NL904` remains retired as ObsoleteUsage and is never reused.
- `NL903`: VisibilityConvention (promoted from warning to error)
- `NL905`: PossibleNullAccess — flow-based; unguarded nullable dereference/index/call is an error. Emitted from semantic analysis (visible through `nlc check`, `nlc query diagnostics`, and LSP), not the linter.
- `NL907`: Nullability — nullability mismatch (promoted from warning to error)
- `NL923`: ReferenceLoadFailure — **advisory warning, never build-blocking** (the one deliberate exception to the errors-only policy in this range). Emitted when a reference assembly failed to load or be fully inspected AND the same analysis produced unresolved-name/type errors, so a broken reference can't masquerade as a plain "not found". Healthy compilations stay quiet even if a best-effort probe failed.
- `NL936`: NoSourcesToBuild — `nlc build` has no non-test source to compile (the project holds only `*.tests.nl` files, or no `.nl` file at all). Raised by `MultiFileCompiler.ReportNoBuildableSources` before any code generation, so it never surfaces as an NL103 "columnar backend declined". Doc page is output-example exempt (no source reproducer), pinned by `tests/native/cli-command-contracts/TestSourceContracts.tests.nl`.

**Removed:** `NL906` (UnnecessaryTypeAnnotation) is deleted — redundant type annotations are pure style, handled by the formatter rather than a diagnostic. The `NL906` slot is retired and not reused.

**Retired, 2026-09-03 — twenty-three codes with no producer.** A code the catalog published but
nothing in the compiler ever reported is a promise of a diagnostic that cannot arrive, and each one
carried a "Read more" link to a page that could not be written. Each was retired naming the code
that actually enforces the rule:

| Retired | Enforced instead by |
|---|---|
| `NL205` AmbiguousType | `NL303` (undefined member) / `NL704` (namespace not found) |
| `NL206` CannotResolveType | `NL201` — it never had a builder at all |
| `NL302` UndefinedType | `NL201` for a written type, `NL301` for a name in expression position; `ErrorMessageBuilder.UndefinedType` was called only by its own tests |
| `NL403` MissingRequiredParameter | `NL401` (wrong argument count) |
| `NL404` DuplicateParameter | `NL306` (duplicate declaration) |
| `NL406` RefOutMismatch | `NL202` (type mismatch) |
| `NL408` MultipleParams | `NL407` (`params` not last) |
| `NL603` ComparisonOperatorPair, `NL604` ConversionOperatorInvalid | nothing — no rule was ever written |
| `NL804` InterfaceImplementationMissing | `NL325` (interface member not implemented) |
| `NL805` DuckInterfaceMismatch | `NL202`, at the argument that does not satisfy the duck interface |
| `NL901` UnusedVariable | `NL001` (linter, build-blocking) |
| `NL902` UnreachableCode | `NL006` (linter, build-blocking) |
| `NL904` ObsoleteUsage | nothing — N# has no obsolete-member rule |
| `NL950-954`, `NL960-963` | the systems analyzer: `NSYS010`/`NSYS020`/`NSYS030`/`NSYS040`/`NSYS060` |

`tests/native/error-docs-contract` now refuses a catalog code that has no page, and
`DiagnosticCatalog.tests.nl` pins the partition at 70 compiler + 10 linter with the Performance and
AOT categories asserted at ZERO, so a row cannot come back without a producer.

## Severity Policy

N# is **near-zero-warnings**. The single rule: correctness/safety/hygiene issues are build-blocking errors; pure style is handled by `nlc format`, not by diagnostics. There is intentionally no large tier of ignorable warnings.

`DiagnosticCatalog` (`src/NSharpLang.Compiler.Model/DiagnosticCatalog.nl`) is the authoritative policy surface — default severity, category, and build-blocking behavior for every code across compiler, linter, CLI, MSBuild, and LSP.

### New strict checks

- **Strict null-flow:** an unguarded nullable dereference/index/call is an error (`NL905`). Narrowing via `if x != null`, `?.`, or `??` clears it. Null safety is flow-based, not syntactic.
- **Unused-result enforcement:** a must-use or error-returning result must be used or explicitly discarded with `_ =`; silently dropping it is an error.
- **Shadowing is a compiler error** (linter `NL020`): a local may not shadow a name in an enclosing scope.
- **Definite-assignment hardening:** non-nullable fields must be assigned on every path before use (`NL304`); gaps are errors. **`out` PARAMETERS ARE NOT COVERED** — measured 2026-09-03 by probe: a function with an `out value: int` that assigns on only one branch checks clean. This line previously claimed they were; it was never true. Fields and locals are enforced, `out` parameters are a hole.

### Docs sync — affected NL codes

Per-error docs pages live in-repo at `website/docs/errors/<code>.md`, and the sidebar's "Error
Reference" category is AUTOGENERATED from that directory (`website/sidebars.js`), so a new page is
reachable the moment it lands. `NL324` is the template; a new diagnostic ships its page in the same
slice, and `tests/native/error-docs-contract` fails the build if it does not.

Keep the `website/docs/errors/<code>.md` pages (published at `DiagnosticDocs.Base` + `<code>`) aligned with these changes:

| Code | Source | Change | New severity |
|------|--------|--------|--------------|
| `NL903` VisibilityConvention | compiler | promoted | Error |
| `NL905` PossibleNullAccess | compiler | promoted + now flow-based | Error |
| `NL907` Nullability | compiler | promoted | Error |
| `NL906` UnnecessaryTypeAnnotation | compiler | **deleted** (folded into formatter) | — |
| `NL003` unnecessary-null-check | linter | promoted | Error |
| `NL004` async-without-await | linter | promoted | Error |
| `NL011` empty-catch | linter | promoted | Error |
| `NL012` unused-parameter | linter | promoted | Error |
| `NL016` redundant-null-check | linter | promoted | Error |
| `NL020` shadowed-variable | linter | promoted | Error |
| `NL005` use-pattern-matching | linter | **deleted** (formatter) | — |
| `NL008` camel-case-local | linter | **deleted** (formatter) | — |
| `NL013` prefer-interpolation | linter | **deleted** (formatter) | — |
| `NL014` unnecessary-type-annotation | linter | **deleted** (formatter) | — |
| `NL015` prefer-const | linter | **deleted** (formatter) | — |
| `NL018` prefer-readonly | linter | **deleted** (formatter) | — |
| `NL019` empty-block | linter | **deleted** (formatter) | — |

Deleted code slots are retired and not reused, so existing error-page URLs can 410/redirect rather than describe a live rule.

## Example Output (Elm-style)

```
── [NL305] ERROR ───────────────────────────── Program.nl:7:1 ──

    7 | func GetName(): string {
      | ^^^^^^^^^^^^

Not all code paths return a value of type 'string'

This function is declared to return `string`, but not all code paths return a value:

Expected: `string`

Hint: Every code path through this function must end with a `return` statement that
provides a `string` value. If you don't need to return anything, change the
return type to `void`.

Suggestion: Add a `return` statement, or change the return type to `void`

See: https://schneidenbach.github.io/nsharplang/docs/errors/NL305
```

## Testing

Error reporting has no C# assertion layer. Its canonical contracts are N# and live beside their
subjects in `src/NSharpLang.Compiler.Core` — `CompilerError.tests.nl`,
`ErrorSuggestions.tests.nl`, `ErrorSuggestionHelpers.tests.nl` and `ErrorMessageBuilder.tests.nl` —
covering:
- Error code formatting and DiagnosticId
- Source snippet rendering with caret markers
- All formatting paths (Elm, Rust, Tooling, MSBuild)
- ErrorSuggestions, SmartSuggester, TypeConversionSuggester
- Levenshtein distance accuracy
- ANSI color codes
