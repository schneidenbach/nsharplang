# Testing

## Test Suite

**Total Tests:** Do not hard-code counts here. There are two test bodies and no C# unit suite: the ESTATE (`src/NSharpLang.Compiler.Core/Model/*.tests.nl`, `src/NSharpLang.Compiler.Core/Semantics/*.tests.nl`, and the `*.tests.nl` files in `src/NSharpLang.Compiler.Syntax`, `src/NSharpLang.Compiler.Plan`, `src/NSharpLang.Compiler.Emit`, `src/NSharpLang.Compiler.CodeIntel`, `src/NSharpLang.Compiler.Tooling` and `src/NSharpLang.Compiler.Driver`, each run through its own project with `-p:NSharpExcludeTests=false`) and the NATIVE PROJECTS (`tests/native/<dir>`, each run by `nlc test`). `./scripts/dev.sh --list` names every slice; `./scripts/test-all.sh` runs the full product gate.

With Docker rows required, the one intentional skipped row in the native suite is `census-testrefs`'s
“a test whose derived fact sets Skip is reported as skipped, never run”. Its source-declared
`UnavailableFactAttribute` sets the reason `intentional skip-contract fixture: verifies an N# fact
attribute can skip its test body`. The skip is the behavior under test: xUnit must report the
generated test as skipped without running its throwing body. CI requires Docker-gated integration
rows via `NSHARP_RUN_DOCKER_INTEGRATION=1`.

## Test Organization

### By Component
- Lexer coverage
- Parser coverage
- Analyzer coverage
- Integration coverage

### Test Files

**`tests/` holds NO C#.** The last C# assertion project in the repository —
`tests/NSharpLang.IntegrationTests/` (576 lines: `ToolchainTests.cs` 337 with 12 `[DockerFact]` rows,
`ToolchainFixture.cs` 170, `DockerFactAttribute.cs` 69) — is DELETED, and its rows are
`tests/native/installed-toolchain-integration` (see "The Installed Toolchain" below). What remains is
three directories:

```
tests/
├── native/     - every N# native test project, one directory each, run by `nlc test`
├── fixtures/   - inputs and goldens the estate and the native projects read
└── scripts/    - the product gate itself, the installer smoke test and the release-workflow checks
```

**PARSING has no C# assertion layer either, as of task 020 slice 22.** `tests/ParserTests.cs` is
DELETED: its 212 `[Fact]`s and 6,130 lines migrated to the Compiler Core estate over six tranches
— the 50 DECLARATION cases in slice 17, the 23 STATEMENT + test-DSL cases in slice 18, the 46
PATTERN / parameter-modifier / operator-overload / constructor-initializer cases in slice 19, the 33
FILE-HEADER / literal and interpolation / attribute / preprocessor cases in slice 20, the 30
CALL-AND-ACCESS cases in slice 21, and the last 30 (keyword and primary expressions, lambdas, type
references, operators) in slice 22, which also took both private helpers and the file itself. The
whole error half had already moved in slice 16. The canonical contracts now live in
`ColumnarParserAst.tests.nl` plus the six tranche files beside it. See `memory/components/parser.md`.

**AST POSITION FINDING has no C# assertion layer either, as of task 020 slice 23.**
`tests/AstNodeFinderTests.cs` is DELETED and its five `[Fact]`s were SPLIT by subject, because
`src/NSharpLang.Compiler/AstNodeFinder.cs` was a fifteen-line shim whose whole body was
`AstNodeFinderCore.FindExpressionAtPosition(...) as Expression` — that shim is itself DELETED as of
task 021 slice 4, and its two LSP consumers now call `AstNodeFinderCore` directly, spelling the
`as Expression` narrowing at the call site. The finder half — 21 of the file's
30 decoded claim rows — is `AstNodeFinderCore.tests.nl` in the estate, where each of the five
fixtures is swept COLUMN BY COLUMN across its cursor line and the answers pinned run-length encoded,
so the boundary columns are stated rather than implied. The analyzer half — the 9 rows about
`Analyzer`, `SemanticModel` and `ClassTypeInfo` — is `tests/native/analyzer-identifier-binding`,
because `Analyzer` is C# in `Compiler.dll`.

**THE `on` / `off` EVENT-SUBSCRIPTION SYNTAX AND ITS DIAGNOSTICS have no C# assertion layer either,
as of task 020 slice 24.** `tests/EventSubscriptionTests.cs` is DELETED and its ten `[Fact]`s split
5 / 5 by subject, the second file this arc has split across both estates. The PARSE half — 49 of the
file's 55 decoded claim rows — is `ColumnarParserEventSubscription.tests.nl` in the estate, as WHOLE
TREE goldens, so every anchor the deleted assertions never stated is pinned: the `on` keyword the
subscription and its statement share, the DOT the event target anchors on, the `(` and `{` of the
handler. The ANALYSIS half — the 6 rows out of `Analyzer.Analyze` — is
`tests/native/analyzer-event-subscription`, and it states the WHOLE diagnostic census rather than one
code: **both rejecting fixtures report TWO errors, not one**, because `Assert.Single(errors, e =>
e.Code == X)` is silent about every row carrying another code. The second row is an `NL203` on the
handler's first lambda parameter.

**THE BINDING MAP — go-to-definition and find-all-references — has no C# assertion layer either, as
of the same slice.** `tests/AnalyzerBindingMapTests.cs` is DELETED WHOLE into
`tests/native/analyzer-binding-map`: all twelve of its `[Fact]`s needed `Analyzer` to populate the
map, so there is no estate half. Its eighteen cursor columns were runtime `FindColumn(...)`
computations and were decoded by pasting the twelve fixtures AND that helper into a generated C#
program. **The whole usage LIST is now pinned, and that mattered**: the deleted
`Assert.True(usages.Count >= 2)` was hiding a reference set of five in which three entries are the
same position.

**ERROR HANDLING — MALFORMED SOURCE, RECOVERY AND THE DIAGNOSTICS OVER IT — has no C# assertion
layer either, as of task 020 slice 25.** `tests/ErrorHandlingTests.cs` is DELETED and its 39
`[Fact]`s split 24 / 15 by subject, the third file this arc has split. **The subject test does not
follow the method NAMES**: three methods called `Parser_*` assert only over `AnalysisResult` and are
in the analyzer half. The PARSE half — 29 of the file's 57 decoded claim rows — is
`ColumnarParserErrorHandling.tests.nl` in the estate, as WHOLE-TREE goldens. **This is the first
tranche whose clean-parse pin is NON-EMPTY by design**: 13 of the 24 fixtures report 17 diagnostics
between them, every one named by code, line, column and length AND pinned whole through `PeRow`, and
the other 11 pin an EMPTY census — four of them fixtures whose names say the parser should be
complaining. The ANALYSIS half is `tests/native/analyzer-error-handling`, which also drives the
LINTER, because one deleted method drove both owners over one fixture and the PAIRING is the content.

**What the deleted file could not see, and why the split earns itself:** 21 of the 24 parse methods
asserted `Assert.NotNull(unit)` and NOTHING ELSE, so a parser returning an empty unit for all 21
passed all 21 — and one fixture (an unterminated `/* … */`) really does return an empty unit, and
reports no diagnostic about it. On the analysis side, `Assert.Contains(result.Errors, e =>
(int)e.Code >= 200 && (int)e.Code < 300)` is a claim about a NUMERIC RANGE that is silent about every
other row; two fixtures report more rows than the assertion named, and in both the extra rows are
`NL301` on the word `var`.

**THE SEMANTIC MODEL — both what analysis PUTS INTO it and the nominal source facts it records — has
no C# assertion layer at all as of task 020 slice 27, and `tests/AnalyzerSemanticModelTests.cs` IS
DELETED.** The file was 1,361 lines and the ~700-line budget could not hold it in one slice, so it
SPLIT ACROSS SLICES rather than across estates: **all 51 of its `[Fact]`s construct `new Analyzer()`,
so there was no estate half at all.** Slice 26 took the 33 that read the model through
`LookupIdentifier`, `LookupIdentifierAtPosition`, `LookupTypeAtPosition`,
`LookupTypeReferenceAtPosition`, `GetVisibleVariablesAtPosition`, `GetTypeMembers`, `Fields`,
`Properties`, `Scopes` and `ExpressionTypes` into `tests/native/analyzer-semantic-model`; slice 27
took the remaining 18 into the SAME project rather than a new sibling — same subject, same fixtures
territory, same `Analyze(unit, "test.nl", null, source)` entry point — so the native project count
did not grow. **The name split would have been wrong on seventeen of eighteen**: sixteen methods
named `Analyzer_NominalTypes_*` make no nominal-type claim at all and read only `result.Errors`,
while `Analyzer_RecordTypes_RecordStructFlagInSemanticModel`, which is not named `NominalTypes_*`,
is one of the two that DO walk the type table.

**Slice 27 also built the TypeInfo WALKER, and it is meant to be reused.** `SmTypeRuntimes`,
`SmTypeInfo`, `SmTypeFacts`, `SmTypeMemberNames`, `SmTypeMemberCount` and `SmTypeMember` read
`SemanticModel.Types[…]` — `ClassTypeInfo` / `StructTypeInfo` / `RecordTypeInfo` /
`InterfaceTypeInfo` and every field of their `DeclaredMembers` — through the same reflective member
walk the rest of the project uses, and render each census so it decodes field by field rather than
by substring search: a `TypeReference` is `ClrTypeName(ToString())`, a list is `[a,b]` so its LENGTH
is a count claim, a primary-constructor parameter is `name:ref@line:column`, and a generic
constraint is `typeParameter:specialConstraints:[constraints]`. **`<null>` and `<absent>` are
different answers and are never conflated** — `BaseClass` is `<null>` on a base-less class and
`<absent>` on a struct, which does not declare the member. The `AnalyzerTests.cs` campaign's
clean-only tranche should take this surface as it stands. Its full documentation is the header of
`tests/native/analyzer-semantic-model/AnalyzerSemanticModel.tests.nl`.

**What the deleted second half could not see:** the type table holds TWENTY types where the deleted
monster named eighteen through `Assert.IsType` — `Base` and `Marker`, the two types every other
declaration points at, were never mentioned; a `sealed class` anchors at the `class` KEYWORD (column
8) while a `duck interface` anchors at `duck` (column 1), so modifiers are skipped in one case and
not the other; `TypeMembers` and `DeclaredMembers` are DIFFERENT tables with different population
rules — a fixture declaring twenty types with thirteen members between them leaves ONE row in
`TypeMembers`; ten of the sixteen diagnostic fixtures report exactly one diagnostic and the other
six report NONE, so every `Assert.DoesNotContain` in the file was satisfied by an empty or
single-row list; and **two fixtures produce an `NL202` whose entire message is the bare words `Type
mismatch` with a NULL suggestion**, the least helpful diagnostic in the cluster and one no assertion
in the deleted file could see. Two `using`-pattern rejections that differ in shape report a message
that is equal BYTE FOR BYTE, and the static and instance readonly assignments report the same
`NL309` at the same 7:13 with different sentences — pairs no substring match could have compared.

**ASSIGNABILITY AND FLOW NARROWING — the first twelve regions of the former `tests/AnalyzerTests.cs` — have no
C# assertion layer either, as of task 020 slice 28.** That file is the campaign's last big cluster:
13,451 lines, 781 `[Fact]` + 35 `[Theory]`, ONE subject (every body funnels through a private
`Analyze(source, config)` that calls `ParseFileAst(source, null)`, `new Analyzer()`,
`LoadSystemAssemblies()` and the single-argument `Analyze(unit)`), so it is a WHOLE-FILE NATIVE move
with no estate half at all — cut into tranches rather than estates. **Slice 28 took tranche 1a: the
file's first TWELVE `#region`s, 109 `[Fact]`s and 1,584 lines, into `tests/native/analyzer-clean-source`.**

Three rules that campaign confirmed, and one it corrected:
- **The tranche is not the contiguous span.** Three un-regioned `ReflectionGenericReceiver_*` methods
  sit between region 2 and region 3 and read `result.SemanticModel.LookupIdentifier`, a surface the
  new project has no kernel for. They stayed behind, so the deletion is TWO spans. Classify by what
  the body NAMES, never by where it sits.
- **The instrument is COPIED, not shared.** `Ac*` is `analyzer-error-handling`'s `Eh*` plus
  `analyzer-semantic-model`'s count pair, renamed. Two things are new: `AcHint` (the `ContextualHint`
  field), and the NULL file name in the parse — the deleted helper passed `null` where slice 25's
  passed `"test.nl"`.
- **`[Theory]` is 0 in all 19 regions.** All 35 theories and all 100 `InlineData` rows are
  un-regioned, so `nlc test`'s table-driven syntax — which compiles in `tests/native` and not in the
  estate — still has NO consumer. Its first one is a later tranche.
- **The campaign sketch was corrected by measurement, as every campaign's has been**: 19 regions, not
  20; 53 in-body `Assert.`, not 55; 2,241 declaration lines where the sketch's 2,740 was the region
  SPAN; and NINE private assertion helpers where the sketch named four.

**What the deleted 109 could not see:** `AssertNoErrors` asserted one boolean (`HasErrors == false`)
and 75 of the 109 bodies contained nothing else, so nothing stated how many rows there were or what
they said — all 86 silent fixtures now pin an EMPTY census, a zero count and a `<no-such-error>`
sentinel, and all 109 pin an EMPTY PARSE census the deleted helper discarded outright. **The
rejected-lambda `NL202` says a value is not assignable to its own type** — `Variable 'f' is typed as
'NSharpLang.Compiler.FunctionTypeInfo', but the value is 'NSharpLang.Compiler.FunctionTypeInfo'` —
and that fixture reports TWO rows where the deleted method asked about one. A code NAMED
`NullabilityWarning` is reported at `Error` severity, twice. `null` assigns to a non-nullable
`string` and to a non-nullable class in SILENCE while `null` to `int` is rejected, so the annotation
is enforced at the DEREFERENCE and not at the assignment — both halves pinned on adjacent fixtures.
And no method in the tranche stated a line or a column: `NL202` anchors on the declared NAME,
`NL905` on the RECEIVER, `NL907` on the `must` keyword and on `Value` with the dot outside the
underline, `NL501` on `match`, and `NL412` on the callee NAME with the parentheses excluded — which
**corrects slice 25's record**, where the same code's 13-column span was read as "the whole call
including its parentheses" when 13 is the length of the name alone.

**TRANCHE 1b — the SEVEN REMAINING `#region`s — followed in slice 29, and after it
the former `tests/AnalyzerTests.cs` had NO `#region` left.** 82 `[Fact]`s, 1,193 C# lines and 22 `Assert.`
occurrences, extending `tests/native/analyzer-clean-source` rather than adding a sibling (same
subject, same fixtures territory, same entry point), so the native project count stays 39. The
regions are generic constraint validation, string-to-enum rejection, overload betterness, type-system
edge cases, impossible patterns, numeric narrowing cast suggestions and `default`/`new()` expressions.

**Its headline is that `Analyze(unit)` and `Analyze(unit, path, root, source)` ARE DIFFERENT ANSWERS,
and production calls the one 73 of the 82 deleted assertions never drove.** A repository-wide sweep
finds exactly TWO production call sites and both pass all four arguments —
`MultiFileCompiler.cs:282` (the compiler) and `DocumentManager.cs:277` (the IDE); the one-argument
overload has ZERO production callers. `AssertNoErrors`, `AssertHasError`, `AssertHasStrictError` and
`AssertNoWarning` all pass one. (`AssertHasError` is gone as of slice 32, which measured the cost of
that: 32 of its 79 message claims are false on the route production actually takes.) Over these 82
fixtures the two entry points
agree on every CODE and disagree otherwise: **22 of the 33 reporting fixtures get a different COLUMN
or LENGTH** (the plain route anchors `NL202` on the declared NAME one column wide, the production route
on the VALUE and underlines all of it; `NL506` is `is` two columns plain and `is string` nine rich);
**15 USED TO get a different MESSAGE, and the production one was WORSE** — `Variable 'c' is typed as
'Color', but the value is 'string'` collapsed to the bare `Type mismatch`. THAT WAS A DEFECT AND IT IS
FIXED: `ErrorMessageBuilder.TypeMismatch` takes the reporting site's sentence rather than writing its
own headline, so the MESSAGE column now agrees on both routes. The generic suggestion is still dropped
on the rich route, with a specific `ContextualHint` added in its place — a trade up, left alone. `ContextualHint` is non-null on 15 fixtures rich and
ZERO plain, which is why slice 28 saw `<null>` twenty-four times: the field is a property of the ENTRY
POINT, not of the fixture. `SourceSnippet` is non-null on all 33 reporting fixtures rich and ZERO
plain. Every tranche-1b contract states BOTH routes.

**THREE FIXTURES DO NOT PARSE AND TWO OF THEM MADE A VACUOUS CLAIM.** A bodiless positional record —
`record Person(Name: string, Age: int)` — is a PARSE ERROR in N#: `NL102 Expected '{'` plus `NL106
Missing closing '}'`, and the rest of the file is swallowed. Two of the three fixtures that spell one
are `AssertNoErrors` methods, so their `HasErrors == false` held only because the analyzer never saw
the declaration they were written to test. Slice 28's tranche had no false-clean fixture; this one has
two, and only the pinned parse census could find them.

Three more rules this tranche settled:
- **The un-regioned method rule cuts BOTH ways.** `SetupSymbols_VisibleInTestBodies` sits between two
  regions and names `AssertNoErrors` — the tranche's own shape — so it is IN, and the deletion is ONE
  contiguous span. Slice 28's three un-regioned methods named a surface with no kernel and stayed out.
  The rule is the same: classify by what the body NAMES.
- **`AssertHasStrictError` is not strict mode.** Its body is the same no-config `Analyze(source)`; the
  name describes a severity-filtered CLAIM. Zero of the 82 bodies names a `ProjectConfig`.
- **The file name is inert.** `ParseFileAst(source, null)` and `ParseFileAst(source, "test.nl")` return
  the same census and the same `Success` on all 82 fixtures, pinned in both spellings on every one.

**TRANCHE 2 — the ERROR-CODE ASSERTION FAMILY — followed in slice 30, and after it both
`AssertHasErrorCode` and `AssertNoErrorCode` are gone.** 106 methods (105 `[Fact]` + the campaign's
FIRST migrated `[Theory]`), 1,743 C# lines, 85 in-body `Assert.` occurrences and 199 decoded claim
rows, extending `tests/native/analyzer-clean-source` again, so the native project count stays 39.
The boundary is by SHAPE, not by name or region: the 88 methods that named either helper, plus the
18 direct-`Analyze` methods that read an `ErrorCode` and sit interleaved among their deletion runs
from line 9460 to the end of the file — which collapses ten runs into eight and migrates the
generic-arity subject and the WHOLE NL319 subject rather than splitting them.

**The one missing kernel was an error-CODE census read.** Both helpers select
`e.Code == code && e.Severity == ErrorSeverity.Error`, and the presence half RETURNS the matching
row; `AcCodeMatchIndex` is that selection and `AcCodeErrorCount` / `AcCodeRow` / `AcCodeAnchor` are
what it answers. `AcSuggestions` reads the PLURAL `Suggestions` list, which no contract in the arc
had touched.

**Six things the 199 deleted claims could not see:** (1) **the severity half of both helpers is
dead over this corpus** — all 82 diagnostics the 111 fixtures produce are `Error`, so slice 28's
severity-blind `AcCodeCount` and the new filtered `AcCodeErrorCount` agree on every fixture and every
code; both are pinned so the day one arrives as a Warning they separate; (2) **34 of the 35
`AssertNoErrorCode` fixtures analyse COMPLETELY SILENT**, so "this code is absent" was almost always
"every code is absent"; (3) **the one that is not silent is a FALSE CLEAN** —
`EnumValueObjectMemberAccess_Resolves` reports `NL202:TypeMismatch@10:17+1` and the deleted assertion
asked only about `UndefinedMember`; (4) **two fixtures do not parse** — a C# `switch`/`case`
statement (`NL102`, and the analysis then reports NOTHING, so its `AssertNoErrorCode` proved nothing
at all) and an enum whose members are newline- rather than comma-separated (`NL101` twice; its NL320
claim survives, but the analysis reports FOUR rows, two of them `NL903` complaining about an
identifier literally named `<error>`); (5) **`VisibilityConventionWarning` is reported at `Error`
severity**, the same shape slice 28 found in `NullabilityWarning`; (6) **the plural `Suggestions`
list is a production-only field** — null on all 82 plain rows, non-null on 5 rich ones — so the
`error.Suggestion ?? string.Join(", ", error.Suggestions ?? …)` fallback the deleted code carried was
unreachable on the route the deleted code used.

**The two-entry-point divergence reproduces on a disjoint corpus and in the same direction**: census
differs on 16 fixtures, code row on 28, code anchor on 13, error COUNT on none; production DROPS the
suggestion 15 times and gains one zero times; 37 of 82 rich rows carry a `ContextualHint` the plain
route leaves null. **Three deleted assertions were true ONLY of the entry point nothing ships and are
now true of both** — the `'Items' is typed as 'List<Pt>', but the value is 'List<Rs>'` sentence and its
two siblings used to collapse to the bare `Type mismatch` on the production route; that collapse was
the four-argument-`Analyze` defect and it is fixed.

**THE FIRST `[Theory]` LEFT THE FILE, AND THE PER-ROW PIN IMMEDIATELY FOUND A DEFECT.**
`GenericTypes_StaticMembers_ReportBeforeEmission` is a table here rather than three declarations
because BOTH its fixture and its message claim are interpolated per row, and all four C# parameters
stay load-bearing in the N# body. `nlc test` counts its three rows as three tests, so the unit suite
loses 108 cases (105 `[Fact]` + 3) and the native project gains 106 declarations that run as 108.
The three rows do NOT anchor alike: `field count` underlines `count` and `property value` underlines
`value`, but **`method mk` underlines `fu`** — column 12, length 2: the column of the `func` keyword
with the length of the member name. `nlc test`'s table syntax already had a `[Theory]` consumer in
`tests/native/parser-literal-facts`; what is new is that this is the first of `AnalyzerTests.cs`'s
35, and that per-row identity earned its keep on the first try.

**TRANCHE 3 — the WHOLE remaining direct-`Analyze` + `ErrorCode` shape plus the first 56 of the
`AnalyzeWithSource` + `ErrorCode` shape — followed in slice 31, and after it the direct-`Analyze` +
`ErrorCode` shape is at ZERO.** 80 methods (49 `[Fact]` + **31 `[Theory]`s**), 1,349 declaration
lines, 1,599 deleted C# lines, 242 in-body `Assert.` occurrences, 90 `InlineData` rows, 139 fixtures
and 570 decoded claim rows, extending `tests/native/analyzer-clean-source` again (project count
still 39). The `AnalyzeWithSource` prefix is cut at line 3353, the end of the readonly-field
subject. **This is the first tranche in which NO helper dies** — `Analyze` keeps 15 consumers plus
both `Assert*` helpers, `AnalyzeWithSource` keeps 26 plus the 33 beyond the cut — and that was
verified rather than assumed.

**THE TABLE CAPABILITY STOPPED BEING A MILESTONE.** 31 tables in one slice against slice 30's one:
31 of the residue's 34 `[Theory]`s and 90 of its 97 `InlineData` rows. Columns are deduplicated by
per-row VALUE TUPLE — two pins that vary identically share one column — and every C# parameter that
survives only inside a claim is kept load-bearing by rebuilding the deleted substring in the body
(`assert AcRow(rich, 0).Contains("'" + operandType + "'")`). The widest is
`Write_NullConditionalTarget_Error` at twelve rows.

**THE HEADLINE IS AN ANCHOR DEFECT IN THE ONE-ARGUMENT ROUTE, AND IT IS 23 ROWS WIDE.** Every one of
the 139 fixtures was analysed through BOTH entry points. Of the 148 resulting row pairs, **23 differ
in LENGTH and the plain route reports `1` in every single one of the 23** while production reports
the real token width (2, 3, 5, 6, 7). The one-argument overload is handed no source text and so
cannot measure a token; it emits a one-column underline and no caller can tell. Slice 30's anchor
audit had already recorded `NL202` anchors as "TRUNCATED … single letters" — this names the cause.
Seven SUGGESTIONS and three MESSAGES also differ, and `ContextualHint` is non-null on 11 rich rows
and 0 plain ones. Not one of the 242 deleted `Assert.` calls read a line, a column or a length, so
none of it was visible from `AnalyzerTests.cs`.

**FIVE OF THE THIRTEEN ABSENCE CLAIMS WERE VACUOUS, AND A CONTROL PROVES IT.** Three fixtures —
`GenericListOfNSharpType_CountProperty_IsNotMethodGroup`, `StackAlloc_SmallIntLengths_Accepted`,
`StackAlloc_AliasedSmallIntLength_Accepted` — report NOTHING at all. Control V2 rewrites one of
their absence claims to name two DIFFERENT absent codes and the comparator does not move; control V3
does the same edit on a discriminating fixture and loses a row; control V1 strips the empty-census
pin from the three N# contracts and loses five. The other eight absence claims are discriminating.
Unlike tranche 2, **all 139 fixtures parse cleanly** — 139 empty parse censuses, 139 successes — so
every analysis row is provably the analyzer's own.

**The same sentence can have two owners, one per route.** `Method 'X' must be called or passed to a
delegate` lives in `ErrorMessageBuilder.nl` (production route) AND in
`AnalyzerReflectionCallReporter.nl` (plain route); mutating either moves exactly 5 native contracts,
which is what pinning both routes on every fixture buys.

**TRANCHE 4 — the REST of the `AnalyzeWithSource` + `ErrorCode` shape, which goes to ZERO, plus the
WHOLE 79-method `AssertHasError` family — followed in slice 32, and `AssertHasError` died with its
last consumer.** 112 methods (111 `[Fact]` + 1 `[Theory]`), 1,515 declaration lines, 1,689 deleted
C# lines across 53 runs, 254 assert-statement instances, 114 fixtures and 282 decoded claim rows,
extending `tests/native/analyzer-clean-source` again (project count still 39). Both `ErrorCode`
shapes are now at zero and the residue is 327 methods over 4,809 declaration lines.

**THE HEADLINE IS THAT `AssertHasError` PINNED SENTENCES THE SHIPPING COMPILER DOES NOT WRITE.** The
helper reached the ONE-ARGUMENT `Analyze(unit)` overload. Running all 114 fixtures through both
entry points and re-deciding all 282 claims against each: every claim holds on its own method's
route (`0 fail`), and **40 of the 282 are FALSE on the other route** — 32 of them `AssertHasError`
message substrings that production never emits, spread over 32 of the 79 family members. Slice 31
found 2 such rows; this tranche finds 40. **And the plain route does not merely under-measure — it
points somewhere else**: over 126 row pairs, 31 LENGTH differences (all 31 with `plain = 1`, the
third tranche running), **20 COLUMN differences, all 20 with `plain < rich`** — the plain route
anchors on the start of the declaration where production anchors on the offending VALUE — and **one
LINE difference**, `VoidFunctionReturnValue_Error` at 3:17+1 plain against 2:18+9 production, the
plain route blaming the `return` and production blaming the signature with no return type. Codes,
severities and row counts agree everywhere: the routes always agree on WHAT and HOW MANY and
disagree about WHERE and WHAT IT SAYS.

**EIGHT OF THE NINE ABSENCE CLAIMS WERE VACUOUS — the worst ratio the campaign has measured.** Eight
fixtures report NOTHING AT ALL on either route, and control V2 renames five of their absence claims
to a DIFFERENT absent code without moving the comparator; V3 makes the same edit on the one
discriminating claim and loses a row; V1 strips the empty-census and zero-count pins from the eight
N# contracts and loses eight.

**TWO INSTRUMENT DEFECTS WERE FOUND IN THE DECODER BEFORE ANY NUMBER WAS TRUSTED.** Anchoring the
attribute finder with `^(\s*)\[` lets `\s` eat the preceding NEWLINE, so every method preceded by a
blank line is measured one line early — it made the residue read 7,207 declaration lines instead of
6,324. And blanking comments by looking for `//` in non-code text destroys a `//` that is TEXT
inside a raw string literal, swallowing a whole method body. Use `[ \t]*`, and identify comments
from the scanner rather than by re-scanning for the delimiter.

**AND THE `Code|Message|Suggestion|Severity` PIN ENCODING IS AMBIGUOUS.** `AcRow` joins the four
fields with a bare `|`, and the anonymous-union sentence CONTAINS one (`int | string`), so a
left-to-right split mis-reads it. Code is the first field and Severity the last; no suggestion in
the corpus carries a `|` (measured: 0 of 252 rows), so the message is everything between the first
field and the last two.

**Why the estate half is EMPTY here is itself a measurement.** `SemanticModel.nl` IS N# in the
estate and `SemanticModel.tests.nl` already owns its ALGEBRA — it constructs a model directly,
hand-records entries and pins the lookup ranking, the scope-depth rule and the inclusive bounds.
What no estate contract can reach is the POPULATION. The mutation panel measures the gap: removing
the FUNCTION rank from `LookupIdentifier` moves 3 estate contracts AND 1 native one, while deleting
the CALL-SITE `RecordExpressionType` in `Analyzer.cs` — C# inside `Compiler.dll` — moves **0 of the
6,316 estate contracts and 1 in the new native project.**

**What the deleted assertions could not see:** three of the 33 fixtures are BYTE-IDENTICAL
duplicates (33 methods, 30 distinct sources); four "clean" fixtures report diagnostics nobody asked
about (`NL903` on a leading-underscore field, `NL316` on a shadow); a function does not look up as
itself (the `Functions` table holds a `FunctionTypeInfo` whose `ToString()` is its CLR NAME, and the
LOOKUP answers the RETURN type); the flat tables COLLIDE across scopes, which is why the position
tables exist; every scope's end column is `int.MaxValue` and no scope ever ends on the fixture's own
last line; the analyzer opens **twelve scopes for two lambdas** in one LINQ chain; and
`GetVisibleVariablesAtPosition` answers FUNCTIONS as well as variables — which the perturbation
panel found by REFUSING a control whose anchor occurred zero times.

**Two emit walls were measured by bisection while writing it, and both are general.** A LOCAL whose
type is `System.Collections.IDictionary` or `System.Collections.IEnumerable` is declined at
`emit.local.unsupported-type`; an `IList` local is accepted, but a `Dictionary<,>` is not an `IList`,
so a dictionary is walked through its enumerator BY REFLECTION into an `object?[]`. And a function
whose RETURN TYPE is `IList` declines, while an `as IList` local in the same file does not.
Separately, an insertion sort over a `List<string>` whose condition calls `String.Compare` declines
in any file that also carries a reflective member walk — sorting a `string[]` and comparing character
by character emits. **`nlc check` on a `.nl` COPY is how to see any of this**: `nlc test` prints only
the HumanExplanation, with no decline site, and `nlc check` never sees a `.tests.nl`.

**THE PLAYGROUND'S DIAGNOSTIC SPANS have no C# assertion layer as of task 020 slice 37**, and the
capability that slice added is a `dll:` line: `tests/native/playground-diagnostic-spans` is the first
native project to reference `NSharpLang.Playground`, and the gate now builds that project in the same
step it builds the CLI so the dependency is DECLARED rather than a side effect of the unit-test step.
The cut is the 34 bodies of `tests/PlaygroundCompilerTests.cs` that NAME its `AssertPlaygroundSpan`
helper — 30 `[Fact]` + 4 `[Theory]` carrying 25 `InlineData` rows, 1,051 declaration lines, 113
in-body `Assert.`, 71 helper calls, 57 source fixtures, 233 decoded claim rows — and the helper dies
with them because all 71 call sites are inside the cut. The file survives at 35 methods / 745 lines
for the slice that closes it: catalog, completions, run, format, and the check bodies that read a
message rather than a span.

**THE HEADLINE IS THAT THE PARSER'S INTERNAL `<error>` PLACEHOLDER REACHES USERS TWICE OVER, AND THE
DELETED FILE WAS GUARDING AGAINST EXACTLY THAT ON TWO OTHER FIXTURES.** Seventeen pinned rows across
five migrating fixtures carry `<error>` in a MESSAGE or a SUGGESTION — `NL903 Identifier '<error>'
starts with a non-letter character`, `NL012 Parameter '<error>' in 'main' is never read`, `NL201 Type
'<error>' not found`, and two suggestions that tell the user to import `<error>`. **And the leak also
sets the diagnostic's LENGTH**: those spans are `"<error>".Length` = 7 characters wide, so of 316
pinned rows TEN run past the end of their own source line (`NL903` at 3:1+7 on the six-character line
`enum {`, `NL201` at 4:5+7 on the nine-character line `    Name:`). Two deleted methods asserted
`DoesNotContain(… Message.Contains("<error>"))`; nothing looked at the other five, and no deleted
assertion read a length it had not itself supplied.

**The `PlaygroundCompiler` route is REFLECTION-ONLY, and three emit walls were measured by bisection
while writing the kernels.** `Array.CreateInstance` DECLINES the moment its result is bound to a
LOCAL — it emits only as a RETURN VALUE — so the constructed `PlaygroundFile[]` is passed around as
`object` and its elements are written through a REFLECTED `Array.SetValue` rather than an indexer;
`record` and `file` are both reserved in local-binding position; and `typeof(IEnumerable<>)` is
rejected by the parser, so the `CheckProject` overload is found by NAME rather than by parameter
types. The models themselves are already N# — `PlaygroundFile`, `PlaygroundCheckResponse`,
`PlaygroundDiagnostic` and `PlaygroundSummary` live in `PlaygroundModels.nl`; only
`PlaygroundCompiler` and `PlaygroundRunner` are still C#.

**TASK 021 SLICE 11 SPLIT `PlaygroundRunner.cs` IN TWO AND MOVED THE HALF THAT DECIDES.** Its
execution MECHANISM — the tree walk, the scope chain, the runtime value model — stays C# and is a
`(b)`-bucket subject whose retirement is a Playground task (run emitted IL in the browser), because
a browser tab has no process to spawn and no `Reflection.Emit`. Everything it DECIDES now lives in
`src/NSharpLang.Compiler.Driver/PlaygroundRunFacts.nl` (66 `static func`s) and is pinned
by `PlaygroundRunFacts.tests.nl` (18 blocks / 143 asserts): the **37-code `PG201`–`PG237`
vocabulary** with its sentences, the three budgets (20,000 steps / 128 frames / 200 output lines),
the entry-point rule, the reserved names, union-case name matching and splitting, the division and
equality rules, the string-literal escape decoder, and every word the runner prints a value with.
`PlaygroundRunner.cs` went **966 → 939 lines** and its literal census **81 lines / 131 sites / 117
distinct → 13 / 13 / 12**; the 13 survivors are one `'\0'`, one `'.'`-free array suffix `"[]"`, and
the nine BCL member names that are the switch labels of the calls implementing them.

**THE PLAYGROUND AND `nlc run` DISAGREE ON HALF A MEASURED CORPUS, AND THAT IS A PRODUCT QUESTION.**
Fourteen analysis-clean probes driven through the shipped `RunProject` and then built with `nlc run`
diverge on **seven**: int and double division by zero (the runner answers `division by zero` and
exits 1 where the CLR throws or prints `∞`), `0.1 + 0.2 == 0.3` (the runner's `1e-7` tolerance says
true), record and union printing (`Point { X: 1, Y: 2 }` vs `P.Point`), `"n=" + 1` (the runner runs a
program `nlc` declines to emit), and a union pattern's SHORTHAND property binding (`PG208` where
`nlc run` prints the answer). The last one breaks the SHIPPED `04-unions-patterns` example, which
carries a declared `ExpectedOutput` it cannot produce. Both are filed as chips, not absorbed.

**THE WHOLE PLAYGROUND HAS NO C# ASSERTION LAYER AS OF TASK 020 SLICE 38**, which deleted
`tests/PlaygroundCompilerTests.cs` outright — 821 lines, 35 `[Fact]`s, 745 declaration lines, 191
in-body `Assert.` and 194 decoded claim rows — and split them 21 / 14 by what the bodies READ. The 21
that answer `PlaygroundCheckResponse` through `Check(source)` extended
`tests/native/playground-diagnostic-spans`; the 14 that answer the FOUR OTHER response records
(`Catalog`, `Completion`, `Run`, `Format`) went to a NEW sibling
`tests/native/playground-tooling-surfaces`, the 41st native project, because none of the 14 is
span-shaped and one of them EXECUTES the program. `AssertCompletion`, `LineNumberContaining` and
`ColumnAfter` died with their last consumers, and `tests/Tests.csproj` lost its now-dead
`ProjectReference` to `NSharpLang.Playground`.

**Two findings from that slice are product defects, not test facts.** (1) **The browser completion
list offers compiler-generated CLR accessors**: 51 of 339 pinned items are `get_`/`set_`/`add_`/
`remove_` methods — 45 of 92 on `Console.` — and on `System.String` `get_Chars` and `get_Length` are
offered beside the properties `Chars` and `Length`, so one member appears twice under two names.
(2) **The `<error>` placeholder sizes spans past the end of their own line**, again: one character
under `MaxSourceLength` the playground reports `NL101@1:1+65536` plus `NL903@1:65537+7`, where 7 is
`"<error>".Length`. A third finding is about the deleted assertions themselves: the
`DoesNotContain(Code == "PG900")` claim was STRUCTURALLY VACUOUS — `PG900` occurs in exactly one
place in the whole repository, that assertion, while the shipping playground emits `PG001`,
`PG200`–`PG237` and `PG299`.

**Two more emit walls were measured by bisection while writing those kernels, and both are general.**
`new object?[](0)` written INLINE as `MethodBase.Invoke`'s second argument DECLINES at emit — bound
to a local it emits, and the same inline expression handed to an ordinary N# function emits. And a
boxing store into an `object?[]` element declines when the source is an `int`-typed PARAMETER
(`values[index] = value`); routing it through a typed `object` local first emits. That REFINES the
older "a boxed literal into `object?[]` declines" note, which does not reproduce: an int literal and
an int local both pass through an `object?` parameter fine.

**THE EXECUTABLE SYSTEMS PROOF CORPUS HAS NO C# ASSERTION LAYER AS OF TASK 020 SLICE 40**, and the
capability that slice added is a SYNCHRONOUS PROCESS SPAWN KERNEL. `tests/native/systems-proof-corpus`
is the 43rd native project and the first that reaches its subject entirely through spawned CLI
processes — no `dll:` dependency, no reflection. Its 38 blocks replace the single 544-line `[Fact]`
`ExecutableSystemsProofProjects_CheckBuildPerfAndQueryEvidence` in `tests/SystemsNSharpTests.cs`
(212 in-body `Assert.` plus 42 rows inside `AssertSystemsProofBuildDiagnostics` and 12 inside
`AssertNativeImportHasNoManagedBody` — 266 decoded claim rows), and they cover the 21 shipped proof
projects under `docs/design/systems-samples/proofs`: 21 `nlc build --perf-report` blocks, 13
emitted-assembly RUN blocks, 2 `nlc check --systems-report` blocks and 2 `nlc query trusted` blocks.
`SystemsProofBuildResult`, `BuildSystemsProofProjects`, `BuildSystemsProofProject`,
`BuildSystemsProofPerfReportJson`, `AssertSystemsProofBuildDiagnostics`, `StripAnsi` and
`AssertNativeImportHasNoManagedBody` died with their last consumer.

**The route is stronger than the one it replaces, and the decode is why.** The deleted body never
spelled a process API — `Process`, `ProcessStartInfo`, `StandardOutput` and `WaitForExit` occur zero
times in it, and its 11 launches went through the already-N#-owned `DotnetRunner`. Its "real build"
was IN-PROCESS (`new MultiFileCompiler(...).CompileToIlAssembly(...)`), and the perf-report JSON its
25 `JsonDocument.Parse` calls read was assembled by a private helper IN THE TEST FILE, so it pinned
a test-local copy of the CLI's output rather than the CLI's output. Every block now spawns the real
command and pins the shipped envelope. **Nothing is loaded**: emitted assemblies are EXECUTED AS
PROCESSES, which is route (a) of the AOT question in
`project_aot_vs_reflection_kernel_loading` — the `AssemblyLoadContext` the C# used to read
`GetMethodBody()` bought exactly the reflection-loading debt the single-binary end state forbids.

**Two findings from that slice are product facts, not test facts.** (1) **`docs/design/systems-samples/proofs/27-c-library-cli`
could not execute**: its `[LibraryImport]` over a `ReadOnlySpan<byte>` parameter is not marshalable on
this emit path, so the CLR's interop marshaller raised `MarshalDirectiveException` at
`SystemsProofs.CLibraryCli.NativeHash.Hash64` and the process aborted at exit 134. The sample compiled
clean under `systems:strict` and the deleted C# never ran it — it only read metadata — so this was
invisible for the file's whole life. **FIXED (chip `stream/chip-libraryimport-span`)**: a generic type
can never appear in a P/Invoke signature and N# emits the P/Invoke directly (C# survives spans under
`[LibraryImport]` only via a SOURCE GENERATOR that writes a pinning wrapper), so the analyzer now
refuses a generic or tuple in a native-import signature with `NL405` naming the parameter and the
repair (`NativeImportSignatureFacts` + `AnalyzerAttributeValidator.ValidateNativeImportSignature`), and
the sample is spelled `byte[]`. Its run block now pins the STRONGER claim — the call reaches the native
LOADER (`DllNotFoundException` naming `fast_hash`), which only a genuine interop stub can do.
(2) **`nlc check --systems-report`
cannot write to stderr**: every `Console.Error` path in `CheckCommand.Execute` is gated on text mode,
which a JSON output mode never enters, so the deleted `Assert.True(string.IsNullOrWhiteSpace(stderr))`
was STRUCTURALLY VACUOUS. It is replaced by a runtime diagnostic census read out of the envelope.

**Two emit walls were measured by bisection while writing it.** `nuget:`-sourced types are
reflection-only on this emit path: with `System.Reflection.Metadata` declared as a dependency the
namespace resolves, but `new PEReader(stream)` declines at `emit.local.initializer`, both
`PEStreamOptions` arities decline identically, and even `(int)PEStreamOptions.PrefetchEntireImage`
declines at `emit.return.expression`. And `foreach` over a `JsonElement.ArrayEnumerator` is refused
by NL202 — the explicit `MoveNext()` / `.Current` walk the estate already uses is the working
spelling.

**`tests/SystemsNSharpTests.cs` IS DELETED AS OF TASK 020 SLICE 41, AND THE SYSTEMS PROFILE HAS NO C#
ASSERTION LAYER AT ALL.** The whole remainder — 60 methods, 1,226 declaration lines, 163 in-body
`Assert.` and 205 decoded claim rows — became two native projects, split by what the bodies READ.
`tests/native/systems-analysis-census` (the 44th) takes the 52 SYSTEMS-ANALYSIS methods and the 4
CLI-IN-PROCESS ones as 58 blocks, and it answers them through a SPAWNED
`nlc check --project … --systems-report` rather than through `MultiFileCompiler.CompileForAnalysis()`:
every mutation the deleted `Analyze` helper made to a `ProjectConfig` has a project.yml spelling
(`language.profile`, `language.systems.mode`, `.stackBudgetBytes`, `.warmup`, `.hotSummaryFiles`,
`.allowHotSidecars`), so the fixture now goes through the YAML parser a user's project goes through,
and the pin is the versioned envelope rather than an in-memory object. It declares NO dependencies
and loads no assembly. `tests/native/systems-gauntlet-facts` (the 45th) takes the ten
`tests/fixtures/systems-gauntlet` cases, the two lifetime-syntax methods and the `Result<T, E>` ABI
method as 13 blocks, because those three families read what no `nlc` surface exposes — return
lifetimes, `scoped` parameters, ref-struct-ness, type-reference text — and two of the ten gauntlet
cases carry exactly those keys. All 109 run-expanded analysis claim rows and all 135 gauntlet claim
rows were evaluated against the new routes BEFORE the migration was written, and all of them hold.

**One product finding came out of it: twenty of the 54 analysis fixtures do not compile clean.** They
carry 22 non-systems ERROR rows the deleted assertions could not see, because those assertions read
only `report.Findings`. Two of the twenty undermine the claim their own method was making —
`SystemsStrict_DisposeCallSatisfiesObviousResourceOwnership` proved that a `Dispose()` call satisfies
NSYS090 while the analyzer reports `NL303: Member 'Dispose' not found on type 'FileStream'`, and
`PoolRent_MustBeReturnedOnObviousLexicalPath` proved the pool rule over a receiver reported as
`NL301: Variable 'ArrayPool' not found`. Every one of those rows is now pinned as a diagnostic census
beside the systems report.

**And the carried stderr-vacuity prediction was HALF right, measured.** `nlc check --systems-report`
truly cannot write to standard error — a project that does not exist at all still answers with an
empty stderr — so that deleted claim was structurally vacuous and is replaced by the diagnostic
census. `nlc query perf` is NOT vacuous: it writes 138 bytes on a missing project and 70 on a
malformed `--pos`, so its silence is kept as a claim.

**Four emit walls were measured by bisection while writing these two projects, all minimised out of
repo.** (1) The two-argument `string.IndexOf(value, startIndex)` DECLINES; the three-argument
`(value, startIndex, StringComparison)` form compiles, which is the spelling
`tests/native/systems-proof-corpus` already uses. (2) EVERY `System.Type` BOOLEAN property —
`IsValueType`, `IsClass`, `IsGenericType`, `IsAbstract` — declines in every spelling tried (returned
directly, bound to a local, or `.ToString()`-chained); `valueType.IsAssignableFrom(ownerType)` is the
working route. (3) A `??`-coalesced RECEIVER (`(owner ?? "").GetType()`) declines, while the same call
on a non-null `object` parameter compiles. (4) An `out` argument on the `Result<T, E>` `TryGet*` pair
declines; `GetMethod(name, [typeof(int).MakeByRefType()])` plus `Invoke` reads the same fact.

**The `nlc` command surface is being taken next, and task 020 slice 42 took the first 35 bodies of
it.** `tests/CliCommandTests.cs` is 5,482 → 4,274 lines and 135 → 100 test methods. The mechanical
decode that opened it OVERTURNED the census slice 41 recorded: the file holds 135 test methods, not
114, and **96** of them are canonical over an N#-owned subject, not 82 — because an instrument that
looks for the string `Kernels` cannot see `TreeCommand`, `EnvCommand`, `AuditCommand`,
`RestoreCommand`, `CleanArtifactDirectoryOrderer`, `UpdateDependencyFilter`,
`CompilerErrorSeverityFilter`, `QuerySymbolNameFilter`, `CommandRegistry` or `CompletionCommand`,
all of which are `.nl` files in `src/NSharpLang.Compiler.Core`. The classifier now
builds the set of every type name declared in a production `.nl` (1,094 of them) and asks which
bodies name one.

**The route split between the estate and `tests/native` is forced by a measured emit wall, not
chosen.** A `.tests.nl` in the estate can call `TreeCommand.Execute(...)` — same assembly — but it
can never see what that call printed: **`Console.SetOut` declines at
`emit.call.static-member-unmodeled`**, and so does `Console.SetOut(Console.Out)`. So every exit-code
row, every `IsNullOrWhiteSpace(stderr)` row and every stdout row has to leave the estate, and they
land in `tests/native/cli-command-contracts` (the 46th native project), which SPAWNS the real `nlc`.
That is strictly stronger than the C# was: the deleted bodies called `TreeCommand.Execute` directly
and never proved that `nlc tree` reaches `TreeCommand` at all. A second wall was re-measured on the
same route — a `JsonElement` INDEXER declines at `emit.local.initializer`, so arrays are walked with
`EnumerateArray`, as `tests/native/query-integration` already records.

**One product finding came out of it: `nlc clean` deletes in PATH-LENGTH order, not depth order.**
`CleanArtifactDirectoryOrderer.Order` runs a selection sort on `selected[i].Length` and consults
`GetArtifactDirectoryKindRank` only as a `rank > 0` filter — the three nonzero ranks are never
compared with one another, so the `.nlc`-before-`bin` ordering the deleted expectation appears to
pin is a coincidence of name lengths. The order is nevertheless SOUND for the job, because a nested
path is always strictly longer than the ancestor it nests under, which is the only pair where
deletion order matters.

**Slice 43 took the next 44 bodies, and `tests/CliCommandTests.cs` is now 2,805 lines / 56 test
methods.** The tranche is every remaining `*CommandKernels` family that is pure-kernel-plus-help-
contract: the nine `CompilationReferenceResolverKernels` bodies, the five `TestCommandKernels` ones,
and the `Watch`/`Tidy`/`Doc`/`Fix`/`FixCommandArgument`/`Lint`/`Format`/`Restore`/`Check` families.
It lands as **117 blocks in nine NEW estate `.tests.nl` files, 13 more in `TestCommandKernels
.tests.nl`, and 17 more in `tests/native/cli-command-contracts`** — 147 blocks replacing 44 bodies.
Nine of the 44 also read a console capture. Seven drove an `XCommand.Execute` IN PROCESS and two
drove the top-level dispatcher; command ownership was MEASURED, and six of those seven reach a
command that is still a `.cs` file in `src/NSharpLang.Cli/Commands/` — `CheckCommand`, `FixCommand`,
`LintCommand`, `WatchCommand` (twice) and `DocCommand`, with only `TidyCommand` N#-owned. So the
spawned successors are the only thing in the repository that proves `nlc check` dispatches to
`CheckCommand` at all.

**The product finding of slice 43 is a data-loss defect in `nlc tidy --fix`: the removal filter
matches a package name by BARE PREFIX.** `TidyCommandKernels.RemovalLineStartsWithPackage` compares
`packageName.Length` characters and checks nothing after them, and `TidyCommand.RemoveDependencies`
feeds it exactly the possibly-unused names — so a user whose `project.yml` carries both `Serilog`
(unused) and `SerilogExtra` (used) loses BOTH lines when the command rewrites the file. The deleted
C# had `  - SerilogExtra` in its fixture and in its expected removal, but the fact was invisible
inside a nine-element array comparison; it is now its own block with a control on the other side of
the rule. `FilterRemovalLines` has exactly ONE production caller and the estate is its only
coverage: under a mutation that adds the missing delimiter check, the whole C# unit suite is 653
green while the estate is red on 2.

**One more reserved-word position was measured: `file` is reserved in the PARAMETER-NAME position.**
A free function `func Entry(file: string, ...)` declines at `parse.function`; `filePath` compiles.

**Slice 44 is the task-020 finisher: bucket (a) is EMPTY in both surviving C# test files, and the
runner's last three policy decisions move into N#.** `tests/CliCommandTests.cs` drops its final 17
canonical bodies (947 declaration lines, 265 `Assert.`) to **1,810 lines / 39 test methods**, and
`tests/DaemonCommandTests.cs` drops two (45 lines, 27 `Assert.`) to **764 lines / 29**. The
successors are **132 blocks in ten NEW estate `.tests.nl` files, 11 more appended to
`BatchQueryKernels.tests.nl` and `TestCommandKernels.tests.nl`, and 13 more in
`tests/native/cli-command-contracts`** — 156 blocks and 662 assert rows replacing 19 bodies and 292
assert rows. Both files now hold ONLY bucket-(b) bodies, which retire with `CheckCommand.cs`,
`FixCommand.cs`, `QueryCommand.cs`, `Program.cs`, `DaemonCommand.cs`, `DaemonClient.cs`,
`DaemonServer.cs` and `DaemonProtocol.cs` under 021/015.

**Slice 45 CLOSES TASK 020: the ownership classifier reports bucket (a) = 0 across ALL 24
`tests/*.cs`.** Slice 44's closing pass found 30 more bucket-(a) bodies in four files it had never
measured; slice 45 re-verified them with a SHARPENED classifier that adds a reachability rule — the
N#-owned type must not only be CALLED, its value must REACH an assertion — and the census corrected
itself to **29**. `DotnetBuild_ResolvesRuntimeForAnonymousUnionAndProjectReferences` calls
`RestoreCommand.Restore` only as SETUP; its three assertions are a `dotnet build` exit code, a
`dotnet run` exit code and that run's stdout, so its subject is MSBuild, not N#. It is bucket (c),
and it stays.

`tests/CliParityAuditTests.cs` drops 24 bodies to **1,194 lines / 49 tests**,
`tests/IlSdkToolchainTests.cs` drops 2 to **282 / 5**, `tests/ErrorRecoveryPipelineTests.cs` drops
1 to **455 / 11**, and `tests/AstChildrenTests.cs` is DELETED WHOLE (147 lines, its only test).
The 29th body — `PackCommand_NoProjectYml_Fails` — is DE-TAUTOLOGISED IN PLACE rather than
migrated, because the command it drives is still C#-owned: it compared stderr against a live call to
`ProgramCommandKernels.GetErrorLine(PackCommandKernels.GetMissingProjectFileTextMessage())`, so both
sides agreed by construction. It now asserts the literal sentence, and the kernels' own text is
pinned independently in the new `PackCommandKernels.tests.nl`.

The successors are **60 blocks in five NEW estate `.tests.nl` files** (`UnifiedDiff`,
`NSharpInstallRoot`, `ProjectReferenceResolver`, `AstChildrenCore`, `PackCommandKernels`), **9 more
appended to `Linter.tests.nl` and `ColumnarParserRecovery.tests.nl`**, and **26 more in
`tests/native/cli-command-contracts`** — 95 blocks and 297 assert rows replacing 28 bodies and 95
assert rows.

**One body could not be ported and was RE-FORMULATED into something stronger.**
`EveryExpressionTypedSlot_OfEveryExpressionNode_IsEnumerated` enumerated AST node types with
`typeof(Expression).Assembly.GetTypes()`, which DECLINES at
`emit.local.initializer` — measured on a probe. It does not need reflection: every Expression node
is declared in ONE file (`Expressions.nl`) and `AstChildrenCore.Of` is a string-dispatch table whose
arms name their slots as string literals. `AstChildrenCore.tests.nl` reads both sources and checks
the containment IN BOTH DIRECTIONS — every node has an arm or is a declared leaf, every
Expression-typed slot is named by its arm, no arm names a slot the node does not declare — and pairs
that with runtime blocks over the two slots that historically shipped unvisited. The C# could only
check nodes its reflective kit could CONSTRUCT; the source census checks nodes no constructor
reaches, and catches the reverse error (a renamed slot leaving an arm that walks nothing) that the
C# could not see at all.

**Slice 45's product finding is in the parser's error recovery, and the deleted body could not see
it.** `Parser_AlwaysProducesCompilationUnit_EvenWithErrors` asserted only `CompilationUnit != null`
for five malformed sources. Measured against the real recovery: `@@`, `!!` and `%%` each report TWO
errors alone, but `##` parses as a PREPROCESSOR declaration and reports **NONE** — and a `##`
earlier in the file **SWALLOWS every diagnostic after it**. `"!! %%"` reports 4 errors;
`"## !! %%"` reports **0**. The five-source file the C# used reports 2 of its 6, and recovers
THREE invented declarations. Recorded, pinned, not fixed. A second finding is in the `nlc tidy`
JSON envelope: `ok` reports CLEANLINESS, not success, so `exit 0` can carry `ok:false` — the only
`nlc` envelope where the two disagree.

**Two of slice 43's route predictions were overturned by measurement, both in the cheaper
direction.** `CompilationBackendSelectionKernels_ValidatesEffectiveBackend` was flagged as possibly
unmigratable because it needs a `ProjectConfig`; in fact `new ProjectConfig()` with a property set
emits fine in the estate, and the whole policy sits behind one pure two-string function,
`EffectiveBackendKind`. `RestoreCommand_Deduplicates…` was predicted to want the native route
because it writes files; `RestoreCommand` is N#-owned and in the same assembly, and the whole
`Directory.CreateDirectory` / `File.WriteAllText` / `File.ReadAllText` path emits in the estate,
with no process to spawn.

**The product finding of slice 44 is that three deleted assertions pinned something no user can
observe.** `BatchQueryRunner_LoadRequestsErrorsUseMessageKernels` asserted
`Assert.Throws<FileNotFoundException>` and `Assert.Throws<InvalidDataException>` against
`BatchQueryRunner.LoadRequests`, which is `internal` in `src/NSharpLang.Cli/`. The shipped behaviour
distinguishes neither: all four requests-file failures — missing file, non-array payload, non-object
element, duplicate ids — exit 1 with a top-level `invalidRequestsFile` error envelope naming the
requests path, and the duplicate case emits NO `results` array and NO counts at all, because the run
never begins. The successors pin the observable envelope instead.

**Fourteen more deleted assertions were tautologies, and both sides are literal now.** Each batch
body compared an envelope's message against a LIVE call to the kernel that produced it, so the pair
agreed by construction and neither side ever said what the sentence is. The same pattern held for
the two surviving `DaemonServer` bodies, which are kept and de-tautologised in place: they assert
the literal wire message, and the kernel's own text is pinned independently in
`src/NSharpLang.Compiler.Driver/DaemonServerAndClientKernels.tests.nl`.

**Two emit walls and one parser limit were measured this slice.** A widening ARRAY STORE of a user
reference type into `object[]` declines (`emit.statement.block-child`), and so does an array
LITERAL of user types passed to an `IReadOnlyList<object>` parameter (`emit.local.initializer`); a
`List<object>` built with `.Add` works and is the spelling to use. Passing an `IReadOnlyList<T>`
static PROPERTY straight into an `IEnumerable<T>` parameter declines at
`emit.call.static-user-argument`; the backing array widens cleanly. And the vacuity instrument found
a parser limit rather than a vacuous block: **inverting SIX asserts as `!( … )` across THREE locals
in one `test` block declines at `parse.test`** — each shape parses alone, and the `(X) == false`
spelling carries the same inversion, which is what the matrix used.

**The `nlc test` runner's timeout classification and arity policy are now N#-owned, which
discharges task 020's condition (2).** `Program.Testing.cs` shrinks 618 → **617** and no longer
spells any of the three: `TestCommandKernels.GetRunTimedOutMessage`, `GetTestTimedOutMessage`,
`IsSupportedTestMethodArity`, `GetUnsupportedTestArityMessage` and `GetTestFullName` own them, and a
grep confirms zero copies of `Test run timed out.`, `Test timed out.`, `takes none` or the
`GetParameters().Length != 0` predicate remain anywhere in C#. Three mutations of those kernels each
move exactly one estate block.

**The runner's remaining VOCABULARY is N#-owned as of task 021 slice 6, and `Program.Testing.cs`'s
literal census is now exactly its three surviving invariant sentences.** Slice 42's partition named
four residues; a full literal/ordinal census at slice 6's tip found TWELVE, and all twelve moved:
the outcome words `passed`/`skipped`/`failed` (`GetPassedOutcome`/`GetSkippedOutcome`/
`GetFailedOutcome`, which `GetNativeTestOutcomeRank` is now DEFINED FROM), the `F3` JSON duration
and the `F0` verbose elapsed number (`FormatTestDurationSeconds`, `GetZeroTestDuration`,
`FormatTestElapsedMilliseconds`), the verbose classification (`GetVerboseMessage`), the lifecycle
names AND their order (`GetPreTestLifecycleMethodNames`/`GetPostTestLifecycleMethodNames`, which
`IsLifecycleMethodName` is now defined from), the xUnit runner-error row's identity
(`GetXunitRunnerErrorName`/`…DisplayName`), the display-name preference
(`GetPreferredDisplayName`), the failure-message join (`JoinFailureMessages`), the test build
configuration (`GetTestBuildConfiguration`, which `GetTestOutputDirectory` now reads), the
output-mode ordinals (`IsJsonOutputMode`/`IsTextOutputMode`, defined from `GetOutputMode`), the four
bare `return 1`s (`GetExitCode(false)`) and two re-implementations of `GetTestFullName`.
**NONE OF THE OUTCOME VOCABULARY HAD EVER BEEN PINNED**: before this slice no contract anywhere
asserted a native `nlc test` outcome value, so the three words that decide the command's exit code
could have been renamed freely. `TestCommandKernels.tests.nl` now pins them, including the
consequence — an unknown outcome word ranks 0 and FAILS the run. **One deliberate behaviour change**:
the JSON `duration` field was built with `$"{…:F3}s"`, which reads the CURRENT culture; it is now
`CultureInfo.InvariantCulture`, so the versioned envelope cannot print a comma decimal.

**The `nlc test` runner seam is the instrument for that slice** — `nlc test` driven six ways
(`--json`, `--verbose`, plain text, `--filter`, and `--coverage` on both routes) over a fixture
carrying a passing and a deliberately failing test, with every duration and elapsed number
canonicalised to its SHAPE rather than its value. Before and after are byte-identical at 130 lines,
and the after reproduces byte-identical across a restore-and-rebuild.

Tokenization has no C# assertion layer: the lexer's canonical contracts are N#, in
`src/NSharpLang.Compiler.Syntax/Lexer.tests.nl`, and they run in Compiler.Syntax's own
estate rather than in `tests/Tests.csproj`. See `memory/components/lexer.md`.

Linting has no C# assertion layer either. The linter's canonical contracts are N# and live beside
their subjects in the same estate: `Linter.tests.nl` (the declaration walk, and the end-to-end rule
contracts for NL001/NL002/NL003/NL004/NL006/NL010/NL011/NL012/NL016/NL020, suppression and resolved
spans), `DiagnosticCatalog.tests.nl` (all 99 descriptors), `LinterConfig.tests.nl` (severities,
overrides and `.editorconfig`) and `LinterBindingUsageCore.tests.nl` (the unused-binding policy).
Formatting has no C# assertion layer either. The formatter's canonical contracts are N# and live
beside their subjects in the same estate: `Formatter.tests.nl` (the nineteen declaration arms, one
at a time, against hand-built AST nodes, plus the two `FormatSafe` gates), `FormatterWalk.tests.nl`,
`FormatterWalkState.tests.nl` and `FormatterSyntaxText.tests.nl` (the body walk, the state carrier
and the leaf text), `FormatterSourceText.tests.nl` (the front door — source text in, canonical
source text out, with idempotence and the reparse round trip) and `FormatterConfig.tests.nl`
(`FormatterConfig`, `.editorconfig` reading and the `FormatterConfigKernels` int parser).

Four more subjects moved out of `tests/Tests.csproj` in 020 slice 12 and now have no C# assertion
layer at all. `NullabilityMetadataCore.tests.nl` states the CLR↔N# built-in maps as one sixteen-row
table read two ways, the 3 × 3 nullability wrapping table, and the reference-nullability eligibility
partition, beside `NullabilityTypeDisplay`'s sixteen display arms. `StringLiteralDecoder.tests.nl`
crosses all eleven escapes through the scalar seam and pins the divergence between the strict and
tolerant decoders. `OutputFormatterDiagnosticClusterKernels.tests.nl` states the diagnostic-cluster
triage layer — both tiers of the category classifier, all nine source constructs, the message
pattern, the cluster id and the escaped next command — with the serialised payload beside the other
envelopes in `OutputFormatterJsonKernels.tests.nl`. The local-function parser arms are whole-tree
goldens in `ColumnarParserAst.tests.nl` — whose `AstEq` reflective comparator and `Golden.*` builders
are shared by `ColumnarParserDeclarations.tests.nl` (the declaration family, 020 slice 17),
`ColumnarParserStatements.tests.nl` (statements and the test DSL, slice 18) and
`ColumnarParserPatterns.tests.nl` (patterns/`match`, parameter and argument modifiers, operator and
conversion overloads and constructor initializers, slice 19) — and the four cases that were written against the
since-deleted `ColumnarCompiler.TryEmitProgram` wrapper are real source shapes in
`tests/native/columnar-emit-facts`. The production emit path is
`MultiFileCompiler.TryEmitWithColumnarBackend`.

Run them with `dotnet test src/NSharpLang.Compiler.Core -c Release -p:NSharpExcludeTests=false`
(restore with `-p:NSharpExcludeTests=false --force-evaluate` first).

## Testing Strategy

### 1. No Mocks
Tests use real components, not mocks. This ensures:
- Real-world behavior validation
- Integration coverage where feasible
- Simpler test code

### 2. Focused Tests
Each test validates one specific feature:
```text
[Fact]
public void TestVariableDeclaration()
{
    var source = "let x := 42";
    var tokens = new Lexer(source, "test").Tokenize();
    var parser = new Parser(tokens, "test");
    var ast = parser.ParseCompilationUnit();

    var stmt = ast.Statements[0] as VariableDeclarationStatement;
    Assert.NotNull(stmt);
    Assert.Equal("x", stmt.Name);
}
```

### 3. End-to-End Validation
Integration tests validate full pipeline:
```text
[Fact]
public void TestFullCompilation()
{
    var source = "let x := 42";

    // Lex
    var tokens = new Lexer(source, "test").Tokenize();

    // Parse
    var ast = new Parser(tokens, "test").ParseCompilationUnit();

    // Analyze
    var result = new Analyzer().Analyze(ast, "test", "/");
    Assert.Empty(result.Errors);

    // Compile/analyze through the current backend under test
    Assert.Empty(result.Errors);
}
```

### 4. Emitted Assemblies Load Into Collectible Scopes
Never `Assembly.Load(bytes)` or `Assembly.LoadFile(path)` from a test that reflects over or invokes
an emitted assembly: each call pins the assembly in a fresh NON-collectible AssemblyLoadContext for
the host's lifetime. Load it into a collectible `AssemblyLoadContext` and `Unload()` it instead,
keeping every `Type`/`MethodInfo`/delegate obtained from it inside that scope.

WHAT THE RULE'S HOST WAS, AND WHERE IT STANDS NOW. The rule was written for the xunit process that
ran `tests/Tests.csproj`, where the parity suite loaded hundreds of emitted assemblies per run and
the pinned pile intermittently OOM-crashed it ("Test host process crashed : Out of memory"). Its
helper, `tests/CollectibleAssemblyScope.cs`, was retired with that project: every suite that used it
had already migrated to N#, so the last thing standing was the helper itself.

`tests/native/test-assembly-load-contexts` now holds the three claims that mattered — a context
created `isCollectible: true` is collectible and is not the default one, an unloaded one becomes
reclaimable, and no C# under `tests/` calls a static `Assembly.Load*` — plus a row the C# never had,
which proves the guard's own regex still matches the banned shapes. It also RECORDS a measurement
worth knowing: `nlc test`'s default xunit runner leaves the emitted test assembly in the DEFAULT,
non-collectible context (only its NUnit-shaped reflection runner uses a collectible one). That is
not today's leak, because the gate runs one `nlc test --project <dir>` process per project and the
single pin dies with the process — but it is the thing to fix before several projects ever share one
process.
- The compiler side holds the matching guarantee: external-type/doc resolution enumerates loaded
  assemblies through the N# `ExternalAssemblyScan.Loaded()` owner
  (`src/NSharpLang.Compiler.Model/ExternalAssemblyScan.nl`),
  which skips dynamic and collectible assemblies — so a briefly-loaded emitted assembly can no longer
  hijack a concurrent in-process compile's bare-name lookup (the "MemoryCopy not found on type Buffer"
  flake). Never resolve external types via a raw `AppDomain.CurrentDomain.GetAssemblies()` scan.

### 4a. Estate Rows Never Rewrite Process-Global State
The compiler-service estate is ONE xunit process whose test classes (one per `.tests.nl` file) run
IN PARALLEL. An environment variable, the current directory or any other process-global setting a
row rewrites — even inside `try`/`finally` — is visible to every row running beside it. MEASURED
(2026-09-23): two `CompilationReferenceResolver.tests.nl` rows pointed `NUGET_PACKAGES` at a
temporary fixture cache, and `ExternalAssemblyRuntimePairing.tests.nl`'s NuGet lookups running at
the same moment threw `DirectoryNotFoundException` on `<temp>/packages/microsoft.build.framework`:
1 estate run in 10 under load, 35 in 40 with the two classes alone, and one failed VS-enabled gate.
Give the code under test the value as an input instead — the resolver's packages folder is now
`ReferenceResolutionOptions.PackagesFolder` / `ResolutionContext(packagesFolder)`, decided once per
resolution. The same held for `NSHARP_EXPERIMENTAL_SOA` (the SoA rows in
`AnalyzerTypeResolver.tests.nl` / `AnalyzerTypeDeclarations.tests.nl` flipped the gate every other
analyzer row reads): it is now `Analyzer.SoaEnabled` / `MultiFileCompiler.SoaEnabled`, read from the
variable ONCE when the owner is built and carried on `AnalyzerDeclarationContext`, and the decline
trace is `MultiFileCompiler.ColumnarDeclineLog` (a `TextWriter`) instead of the variable plus a
`Console.SetError` swap.

A NATIVE PROJECT IS NOT AN ESCAPE HATCH. `nlc test` runs it in one process through the same xunit
front controller, and every `.tests.nl` file there is its own test class too
(`ColumnarTestTypeNames`), so its files run in parallel exactly like the estate's. A row whose claim
is about an environment variable proves it in a CHILD process whose `ProcessStartInfo.Environment`
alone carries the value (`startInfo.Environment[name] = value`, and `Remove` for "unset"; `.Add`
declines at emit), and the product reads the variable once at its entry point.
`tests/native/process-global-state-guard` scans every `src/**/*.tests.nl` and every `.nl` a native
test process compiles and fails on `Environment.SetEnvironmentVariable`,
`Directory.SetCurrentDirectory`, an `Environment.CurrentDirectory` assignment and
`Console.SetOut`/`SetError`/`SetIn` outside a `//` comment.

The repository tree is process-global too. A native fixture that needs a private SDK feed and was not
handed one (`NSHARP_SDK_PROJECT_REFERENCE_FEED`) packs a COPY - the Runtime's sources, the SDK's
project and `Sdk/` tree, and Build.Tasks' Release output as the `tools/` payload, under the system
temp root, the SDK copy packed with `NoBuild` - once per process under a lock
(`sdk-project-reference-boundary`, `sdk-reference-incrementality`). Packing in place wrote
`src/NSharpLang.Runtime/bin`, which any concurrent Runtime build also writes, and the unlocked
"once per process" cache let two parallel test classes pack at once: 1 `dev.sh` run in 3 failed
before, 10/10 at 29/29 after with 119 `--no-incremental` Runtime builds running beside them.

A ROW'S PACKAGE CACHE IS HANDED TO ITS CHILDREN, NOT ONLY WRITTEN INTO ITS `NuGet.config`. Every
SDK-path row writes a scratch `NuGet.config` whose `globalPackagesFolder` is its own throwaway
folder, but `NUGET_PACKAGES` OUTRANKS that setting - and the product gate always sets it
(`tests/scripts/test-all.sh`). So whenever it was set, every row's restore extracted the SAME private
`NSharpLang.Sdk` version (one per process, or the gate's one per sweep) into ONE shared folder while
the other test classes did the same, and a restore that met another's half-done extraction failed
"Package restore was successful but a package with the ID of NSharpLang.Sdk was not installed" -
and the disposable version landed in a real cache besides. MEASURED (2026-09-24,
`sdk-reference-incrementality`, `NUGET_PACKAGES=~/.nuget/packages`): 2 runs in 3 failed before,
each leaving its `0.1.0-refincr…` SDK in `~/.nuget/packages`; 10/10 at 7/7 after, 3/3 with the
variable unset, and not one version leaked. Each fixture now launches a `dotnet` child that evaluates a row's project through
a `…RunInCache` runner that sets the child's `startInfo.Environment["NUGET_PACKAGES"]` to that same
folder (`sdk-reference-incrementality`, `sdk-project-reference-boundary`, `sdk-emit-path-parity`,
`sdk-pack-symbol-contract`; `nuget-resolution-fidelity` already did). The feed pack, running a built
assembly and the standalone `nlc` - which reads `NUGET_PACKAGES` itself and never a `NuGet.config` -
keep the inherited environment. `ScopeWriteResolution` still reads this process's `NUGET_PACKAGES`,
as a read-only package SOURCE.

### 4b. Estate Rows Take Their Host's Layout From the Seed, Not From Arithmetic
The estate host is built by the SEED's SDK, so a layout change in `src/NSharpLang.Sdk` reaches it only
with the next reseed. MEASURED (2026-09-23, ninth reseed, step 8): five `ExternalAssembly*` rows
counted three directories up from the host to name `obj/<configuration>/<tfm>/refint/`; the new seed
runs the tested project from `bin/tests-included/...`, so the arithmetic named `bin/obj/...` and every
row failed, while under the old seed the same arithmetic had silently read a PRODUCT build's `refint`.
The product pairing (`ExternalAssemblyScan.ProjectOutputRuntimePath`) had the same fixed-depth
assumption and could not pair the tested project's own image. Rows now read the host's project and
reference image through `ExternalHostProjectDirectory()` / `ExternalHostReferenceImagePath()`, and
`tests/native/sdk-reference-incrementality/TestsIncludedReferencePairing.tests.nl` builds a library
both ways with THIS tree's SDK and pairs each image, so the next layout change fails there, before any
reseed.

### 4c. A Consumer Sits Beside Its Library, Never Above It
A project compiles every `.nl` file under its root, including a directory holding ANOTHER project's
`project.yml`. An estate row that emits a library into `<root>/library` and compiles a consumer at
`<root>` compiles the library's source into the consumer too, so every "referenced-assembly" type it
asserts on is a source type and the cross-assembly path never runs. MEASURED (2026-09-24, an audit of
every root `ProjectConfig.GetSourceFiles` enumerated across the estate and the native sweep):
`Driver/ExternalLexicalLookup` and `Driver/AnalyzerImportAmbiguity` (16 roots) were laid out that way;
moving `ExternalLexicalLookup`'s consumer beside the library turned one row red on a real emitter gap
(a class base settled before the references were scanned). Write `<workspace>/library` and
`<workspace>/consumer`, and call `AssertCompilesOnlyItsOwnSources(root)`
(`src/NSharpLang.Compiler.Driver/NestedProjectLayout.tests.nl`) before compiling a consumer. The same audit found the
SDK project-reference fixtures in `tests/native/compilation-backend` and `tests/native/reference-resolution`
nest `Shared/project.yml` inside the app that depends on it, so the app compiles `Shared.nl` as source
as well as referencing it — a product question (does a nested project.yml bound the enclosing
project's sources?), not a fixture one.

### 5. The Product Gate Skips Steps With Unchanged Inputs
Within a plain fresh isolated `./scripts/test-all.sh` development run, a gate step is skipped when
its ENTIRE input set is byte-identical to inputs that previously PASSED that step on the same
toolchain and environment (validated per-step cache in `tests/scripts/test-all-core.sh`; markers
written only on success). Input sets are over-inclusive — `src/**` and the gate scripts invalidate
everything, and UNIT includes `docs/` and `website/docs/` wholesale because unit tests
golden-compare and parity-check repo documentation (cli-reference.md, the diagnostic-clusters
sample, the systems audit). There are three sets: UNIT (the `unit-tests` and `native-nsharp-tests`
steps), EXAMPLES (`templates-examples-ilverify`), and BENCH — `src/` plus
`benchmarks/native-comparison/` plus the common gate files (both gate scripts, `global.json`,
`Directory.Build.props`, `Directory.Build.targets`, `NuGet.config`, `NSharpLang.sln`) — which keys
the `systems-throughput` step of Step 2c. Step keys are also salted with the behavior-changing
environment (the same env_names as the whole-gate signature, including `NSHARP_EXPERIMENTAL_SOA`
and `SYSTEMS_BENCH`) and the installed dotnet-ilverify tool
version. Practical effect for local development: docs-only changes re-run unit
tests (~1m36s) but still skip benchmarks, interop, and the example chain; tests-only changes skip
benchmarks and the example chain. Do NOT "optimize" docs changes back out of UNIT — that exact gap
let a red docs-parity test pass the step cache during finding F9. `--commit`, `--release`,
`--fresh`, `--no-cache`, and `--clean` disable skipping and run every step. The isolated run always unsets
`NSHARP_UPDATE_DIAGNOSTIC_GOLDENS` (golden regeneration inside the discarded copy is
self-satisfying); regenerate goldens with plain `dotnet test` in the working tree. When adding a
gate step, pointing one at new input paths, or making a test read a new repo file, update the
input-set prefixes next to the step wrappers in test-all-core.sh —
`tests/native/gate-script-contracts/GateStepInputSets.tests.nl` (the N# replacement for the deleted
`tests/GateStepInputSetGuardTests.cs`) enforces coverage of repo files tests read, the env-list
sync between the two scripts, and the hash-step behavior itself.

### 6. Step 2c: The Systems Throughput Gate
Step 2c runs immediately after compiler build and formatting, before the prolonged self-host, native
N#, and VS Code phases. Step 2c builds the N#-owned native-comparison runner
(`dotnet "$CLI_DLL" build --project benchmarks/native-comparison/runner`) and runs it in `gate`
mode against the repo root.

**The gate measures its own reference (changed 2026-09-23).** Every one of the twelve cells (six
kernels x sizes 64 and 4096) is measured TWICE in one process, interleaved: once as the live kernel
in `benchmarks/native-comparison/nsharp-kernels/Kernels.nl`, and once as `ControlKernels.nl` — a
frozen transcription of the same six bodies, the reference the 2026-09-01 medians were taken from.
The two settle the JIT together, alternating until each has had >=500 ms and >=40 invocations; both
carry the same per-trial warmup and the same port-matched iteration count; each repetition runs one
trial of each, live-first on even repetitions and control-first on odd ones. The gate takes **31
repetitions per side** (`--trials` overrides), not the ports' 15/21 — `compare` mirrors the ports
because its question is nanoseconds beside Rust and C; the gate's question is a ratio, and 31 is what
kept the noise out of it. The cell's verdict is the **median of the per-repetition ratios**, not the
quotient of the two medians: a measured window is ~10 ms, the same order as a scheduler quantum, so a
contended machine costs whole windows and two independently-taken medians drift apart by up to 24%
with nothing regressed, while samples measured milliseconds apart share the contention that then
cancels. A cell fails above 1.20x, and any failing cell fails the step. The step costs ~105 s.

**Why it stopped comparing stored nanoseconds.** The old form divided each measured median by a
number taken once, on 2026-09-01, on an idle Apple M4 — a measurement of one machine in one state,
asked to judge whatever machine was free. `count-transitions` failed at 1.20x-1.75x whenever another
build was running and passed at 0.95x-1.06x on a quiet box; one run under load average 25 failed all
twelve cells at 1.63x-4.04x with nothing regressed. That was the single largest source of false gate
failures in this campaign. Widening the tolerance would have traded false alarms for blindness;
measuring the reference in the same minutes on the same machine removes the variable, because load
multiplies both medians and divides out of their ratio. **Step 2c is no longer a reason to pause
other lanes, and a busy box is no longer a reason to doubt its verdict.** Measured immunity
(2026-09-23, this change's own evidence) is recorded with the change itself; the short form is that
three runs on a quiet box and three under six spinning `yes` processes all PASSed with every cell
inside noise, while the informational drift row rose under the load.

**What the control cannot see.** Control and live are compiled by the same `nlc`, so a compiler
change that de-vectorizes the shape they share slows both equally and the ratio does not move. That
is the 2-6x regression this lane exists for, so the gate now checks it DIRECTLY: a second run with
`--il-shape` reads out of the emitted IL which `SimdReductions` helper each kernel calls, on both
sides, and fails any answer that is not the one `ExpectedSimdHelper` names in
`SystemsThroughputBaseline.nl`. That is a fact, not a statistic — it needs no quiet machine and
admits no tolerance. The paired mode also refuses to report timings at all if the control and the
live kernel ever compute different answers.

**The drift table is informational and never gates.** After the verdict table the gate prints this
run's control median over the stored 2026-09-01 median, per cell, plus a
`DRIFT (informational, never gating)` summary. It is the one thing a same-run ratio cannot see — the
machine and the toolchain moving under both sides at once. Near 1.0x on a quiet box; 2x-4x under a
concurrent build, which is the load reporting itself. It never touches the exit status. Reset its
origin (optional housekeeping, changes no verdict) with `gate --print-baseline` on an idle machine,
pasting the printed CONTROL block into `SystemsThroughputBaseline.nl`.

Median, not mean, on both sides, because the old BenchmarkDotNet gate compared means and flaked under
thermal load — a handful of throttled iterations drags a mean up while the median holds. 20 percent
because it is wide enough to absorb the run-to-run spread between two interleaved medians and tight
enough to catch a kernel that got materially slower than the reference it is supposed to match.

`SYSTEMS_BENCH=skip` still skips the step. A skip is neither a pass nor a failure — it stores no
step-cache marker, so the next unskipped run still has to earn one — and `SYSTEMS_BENCH` salts every
step key and the whole-gate signature, so a skipped run can never satisfy an unskipped one. Reach for
it now only to save the ~100 s the step costs, not to dodge a load-related failure.

The shape of what this step prints — the six-column table, the `live / control` ratio, the drift
summary, the IL-shape verdict, the cell-count verdict line — is pinned by
`tests/native/gate-script-contracts/SystemsThroughputGate.tests.nl`, which reads the runner as text
and never runs the gate.

### 7. Gate Profiling And Slicing Guidance
Current gate profiling must be refreshed: the old BenchmarkDotNet wall-clock
lane was removed, and a throughput lane returned as Step 2c above. Use a fresh
`VSCODE_TESTS=skip ./scripts/test-all.sh --commit` run when updating this
section.

Per-test TRX profiling from the same pass showed the unit bucket is dominated by
SDK/toolchain subprocess tests and a few full IL execution cases. Those sums
exceed wall time because xUnit runs collections concurrently; the critical path
is still the slow `dotnet build`/`dotnet test` subprocess tests.

Do not pay the full gate during normal edit loops. Use:

```bash
./scripts/dev.sh --since
./scripts/dev.sh Columnar
./scripts/dev.sh 'FullyQualifiedName~SomeTest&Category!=Slow'
```

`dev.sh --since` is intentionally fail-safe: central compiler, SDK/runtime,
build, fixture, or unmapped changes run the full unit suite rather than silently
narrowing. A Compiler.Core change maps by its SLICE DIRECTORY: the carved
`src/NSharpLang.Compiler.Syntax/` (product and rows; its `project.yml`, csproj and `global.json`
run everything), the carved `src/NSharpLang.Compiler.Plan/` and `src/NSharpLang.Compiler.Emit/` select
the estate's `Columnar` rows and the columnar native projects, `Semantics/` the `Analyzer` ones, the carved
`src/NSharpLang.Compiler.CodeIntel/` the completion/query/doc/LanguageServer ones, the carved `src/NSharpLang.Compiler.Driver/` the
cli/daemon ones and the carved `src/NSharpLang.Compiler.Tooling/` the whole estate (each carved
project's `project.yml`, csproj and `global.json` run everything), and `src/NSharpLang.Compiler.Model/` (the carved
project holding the AST and shared model every slice reads), Core's `Model/`
directory (Model's estate, which stays in Core until its rows stop reaching up)
or any Core file outside a slice directory runs everything.
`tests/native/gate-script-contracts/DevScript.tests.nl` pins each mapping. For
backend-only commit verification, the required final command is still:

```bash
VSCODE_TESTS=skip ./scripts/test-all.sh --commit
```

The full gate avoids one known duplicate-work trap: Step 8/9 build the
example/fixture surface, then Step 10b passes the exact emitted assemblies to
`scripts/ilverify.sh --built-dirs-file` and adds `--build-native-tests` for the
selected direct-call, construction/array, erased-enum, iterator, and async state-machine regression assemblies.
The built-dirs mode never rebuilds examples or fixtures. Copied package and DLL
runtime assets remain verifier references rather than being mistaken for N#
outputs. The async state-machine project is selected so its generated async
types, builders, and continuations are verified at integration checkpoints.
Standalone `scripts/ilverify.sh` and CI build the product surface and selected
native regression assemblies themselves before verification.

`scripts/ilverify.sh` resolves the verifier as `NSHARP_ILVERIFY` (an explicit
executable path; anything else is a hard error), then `ilverify` on PATH, then
`~/.dotnet/tools/ilverify`, and exits 2 with install instructions when none
exists. Because the full gate runs with HOME swapped for an isolated run home,
`tests/scripts/test-all.sh` resolves the invoking user's tool the same way
before the swap and hands it in as `NSHARP_ILVERIFY`, so a global tool that is
installed but off PATH still runs in Step 10b.

### 7a. The Slice Edit -> Test Cycle
The completed Compiler.Core split makes one slice's edit -> test cycle fast. The measurement is
`./scripts/dev.sh --estate <Rows>` after a warm run: a one-line body edit (a comment inside the first
function body of the file) and its revert, each timed. The files and rows are the ones each carve
recorded: Emit `ColumnarIlEmitter.nl` / `ColumnarLambdaStatementBodyTests`, Model
`AnalyzerConversionFacts.nl` / `AnalyzerConversionFactsTests`, Syntax `Lexer.nl` / `LexerTests`, CodeIntel
`UnifiedDiff.nl` / `UnifiedDiffTests`, Tooling `FormatterConfig.nl` / `FormatterConfigTests`, Driver
`RunCommandKernels.nl` / `RunCommandKernelsTests`. Both columns with private
`NUGET_PACKAGES` (2026-09-27, `census/slice-cycle` on `d304a764f`, 10 cores, other sessions' builds on
the box). The Plan and Core rows are the Plan carve's (2026-09-27, `census/carve-plan`): `ColumnarTypeOfPlanner.nl` /
`ColumnarTypeOfPlannerTests` and `Semantics/AnalyzerDeclarationContext.nl` / `AnalyzerDeclarationContextTests`,
before on the pre-carve tree (`efee4818f`) and its committed seed, after on the carve and a scratch seed
packed from it:

| slice | before: `d304a764f` dev.sh + the committed seed | after: this dev.sh + a scratch seed packed from it |
|---|---:|---:|
| Emit | 73 / 75 s (load 5.5) | **7 / 8 s** (load 6.0); 16 / 15 s at load 13 |
| Model | 30 / 27 s (load 6.9) | **7 / 5 s** (load 10.8) |
| Syntax | 45 / 37 s (load 9.9) | **8 / 10 s** (load 9.1) |
| CodeIntel | 44 / 47 s (load 6.0) | **9 / 9 s** (load 7.8) |
| Tooling | 36 / 30 s (load 6.3) | **5 / 5 s** (load 6.9) |
| Driver | 52 / 78 s (load 9-15) | **10 / 9 s** (load 7.5) |
| Plan | 37 / 36 s (load 6) | **16 / 17 s** (load 4.3) |
| Core (Semantics) | 36 / 36 s (load 6) | **28 / 32 s** (load 5.5-8) |

The committed seed at `d304a764f` compiles Emit emit-only, so its 73 / 75 s replaces the Emit carve's
295 / 262 s (which compiled Emit WITH analysis). The same series on the pre-rebase base (`7578872a1`
with scratch seeds on both sides) gave 76/83 -> 7/8, 30/29 -> 7/6, 57/77 -> 9/8, 42/36 -> 12/11,
33/28 -> 6/6 and 45/39 -> 9/9 s.

Where the Emit cycle went before (MSBuild binlog replayed with `-clp:PerformanceSummary`, stack samples
with `dotnet-stack`):

1. **dev.sh built the whole CLI first** -- 32 s, 28 s of it Emit re-emitted PRODUCT-ONLY -- and then the
   estate re-emitted Emit TESTS-INCLUDED (38 s). No estate row runs `nlc`, so an estate-only selection
   no longer builds the CLI.
2. **dev.sh visited all six estate projects**: a restore, a graph build and a test-host start each, ~3 s
   apiece for "no row matches". A filter now runs only the projects whose row names can contain it
   (`estate_filter_projects`; fail-safe: expressions, odd `test` lines and filters matching nothing run
   every project; checked against all 9,675 real row names, zero under-selections).
3. **The columnar parse was O(declarations x file tokens)**: every per-declaration kernel sized its
   scratch by the WHOLE FILE. `ColumnarIlEmitter.nl` (585 functions, 191,000 tokens) allocated 57 GB to
   parse, mostly large-object-heap arrays. Scratch is now sized by the declaration's own extent
   (`ColumnarDeclarationScratchCapacity`): 1.1 GB. That extent is an ESTIMATE, not a bound (a parse
   writes more rows than tokens: #444), so every scratch write is checked (`ColumnarScratch.Write`)
   and a short estimate is grown by the parse's owner -- see `memory/components/parser.md`.
4. **Type-name misses asked every reference**: `ExternalAssemblyScan.FindExactType` asked each of ~180
   catalog entries in turn, and a `MetadataLoadContext` miss costs ~6 us (it builds and discards a
   `TypeLoadException`), so a name no reference declares cost ~1 ms -- ~60% of the remaining emit. Each
   entry now answers "not here" from its own definition and forwarder tables.

Items 3 and 4 run in the SEED's SDK task, so the loop sees them only on a seed packed from a tree that
has them. Separated on the Emit cycle (load ~5): the new dev.sh on the old seed 26 / 30 s; the old
dev.sh on the new seed 33 / 34 s; both 7 / 8 s. Emit's tests-included emit alone: 39 s -> 7.6 s; the
two-stage scratch reseed (pack, clean rebuild, repack, clean rebuild, estate) takes 5 m 39 s.

**The reference-assembly work (R1-R3) was already in place and working** -- `Sdk.targets` reads
`@(ReferencePathWithRefAssemblies)`, the MVID is a content hash, and `ColumnarReferenceAssemblyWriter`
writes a metadata-only surface. After an Emit body edit `obj/.../ref/NSharpLang.Compiler.Emit.dll`
kept its bytes and timestamp and CodeIntel, Tooling and Driver skipped `EmitNSharpIlAssembly`. The carve
record that blamed the 94 s on missing R1-R3 was wrong; `tests/native/sdk-reference-incrementality`
now pins the reference assembly's bytes and timestamp across a body-only edit, not only the dependent's
skip.

What remains: a cold MSBuild process JITs the compiler on every emit (~2 s of Emit's ~5 s), and the
two biggest slices' tests-included emits: since the Plan carve Core's is 24.9 s (~55 s before) and
Plan's 18.2 s (`EmitIlAssembly`, load ~7) -- the S2/S3 sub-splits' job.

### 8. The Compile-Time Gate And Benchmark (`tests/native/compile-time-bench`)

The compile-time and agent-loop gates are N#-owned blocks in the native project
`tests/native/compile-time-bench`. Step 3a discovers the project and runs it serially so the paired
measurements do not compete with sibling gate processes. This project selects the sequential N#
reflection test runner as well: its compile-time and agent-loop gates live in separate test classes,
and the default xUnit runner would execute those machine-sensitive gates concurrently. The compiler
performance logic stays in N#; the shell gate only carries artifacts out of its isolated tree.

CI assigns this project once to the ordinary discovery-driven test shards. It runs every harness
unit and contract test plus the exact Core and agent-loop structural-counter checks in the explicit
`NSHARP_COMPILER_PERF_MODE=structural` mode. The dedicated `compiler-performance` matrix runs the
paired Core-scale gate, the small/medium check, build and test groups, and separate medium/large LSP
groups; each matrix job keeps its head and base compiler on the same runner and uploads its own ratio
report. The CLI groups cover all eleven scenarios exactly once per size: four checks (including
unchanged-check replay), four builds and three `nlc test` rows (no-op, body edit and test-file edit).
The LSP groups cover all four measured operations exactly once for each project size. These
partition contracts reject missing or duplicate rows. Each CLI group retains its full paired sample
count and both cold and daemon-warm rows; LSP rows retain the paired sign-test plus the additional
row-median ratio and slowdown rule. This split is CI-only: the
local product gate does not set the mode, so its serial Step 3a run still performs the full timing
comparison when compiler product inputs changed and keeps the same structural evidence otherwise.

**Structural behavior is the primary gate.** `tests/fixtures/compile-time/bootstrap-build-baseline.golden.json`
pins the stage, phase diagnostic contract, expected exit and `--stats` `CompilerWorkCounters` for
the current Core build and a deterministic Core-scale project that reaches IL emission. The current
head builds Core through emit; its base predecessor can still stop before emit when Core has
diagnostics. Core's stage and counters are checked on the head build. The generated
80,960-line/160-file project covers the emit path. Counter checks are exact and machine-independent.
A `referenceAssembliesLoaded` event counts compiler-owned package, project and explicit reference
images. Paths under the installed shared-framework and targeting-pack roots are excluded: those
facades are supplied by the host SDK/runtime and their inventory varies across supported machines.
A decrease must be reviewed and ratcheted; an increase is a regression to fix. (A new source file in
the Core build's closure is not a regression: `speed/agent-loop-2` added `SharedReferenceMetadata.nl`
to Model and moved Core's files parsed/emit-parsed/analysed 468/278/278 -> 469/279/279 in the same
commit that took its reference images 479 -> 129 and the Core-scale emit's 141 -> 36. The batch-3
integration run measured the current Core counters at 471/280/280; issue #199 then added
`AsyncTaskFamily.nl` (Model), `AnalyzerAsyncReturnFamily.nl` (Core) and
`ColumnarAsyncWrapperSelection.nl` (Plan) to the closure, moving them to 474/282/282. Issue #253 then
added `AtomicFile.nl` (Model), moving them to 479/284/284, which is the checked-in structural baseline.

The 2026-10-19 wave-2 clean-copy measurement kept Core at 484 files parsed, 287 emit parses,
287 files analyzed and 3 assemblies emitted. The dependency-resolution work raised the compiler-owned
reference-image count from 28 to 30. The generated Core-scale emit remained at 161 files parsed,
160 emit parses, 160 files analyzed, 1 assembly and 0 compiler-owned reference images; all other
counters remained zero.

**Exact structural behavior is always gated; timing runs only when product inputs changed.** Both
relative gates run `git diff base..head` and time only if it touches a compiler/runtime/CLI product
input. The source set is explicit: `.nl`, `.cs` and `project.yml` inputs under the compiler slice
roots `src/NSharpLang.Compiler.*` and `src/NSharpLang.Compiler/`; those source/config inputs under
`src/NSharpLang.Cli/`, `src/NSharpLang.TestHost/`, `src/NSharpLang.LanguageServer/`,
`src/NSharpLang.Runtime/` and `src/NSharpLang.Build.Tasks/`; and `.props`/`.targets` under
`src/NSharpLang.Sdk/Sdk/`. The
classifier also accepts `.props`/`.targets` within those project roots. Benchmark harness files,
`.tests.nl`, documentation and `.csproj` files are excluded. In particular, adding a project
reference to `Cli.csproj` to make a clean base launcher load its compiler is not a compiler behavior
change. An unavailable or failed Git diff fails closed.

When no listed product input changed, the artifact says **`timing: not compared (no compiler
change)`**, skips the base build and timing commands, and passes only if the head's exact counters
and Core phase contract still match. When a product input changed, the CLI already built by the gate
is the head side; the harness builds the base compiler into a temporary, commit-keyed cache. It
discards one interleaved warm-up pair per row, alternates base/head order inside measured pairs, and
takes at least nine measured pairs. Each row continues until the paired commands have accumulated
350 ms of wall time, with an odd-count cap of 17 pairs. Core-scale emit uses the same nine-pair
minimum, 350 ms work target and 17-pair cap. The first base build archives and builds the base CLI
and compiler project graph in about **38 seconds** on the measured M4; repeated runs reuse the
commit-keyed cache. The C# CLI project declares Compiler.Model and Runtime references and a Mono.Cecil
package reference so its clean runtime dependency closure includes the N# entry point, runtime and
emitter. The cached base CLI keeps its base-built `NSharpLang.*` assemblies and `Compiler.dll` (the command
layer: copying the head's paired head commands with base slices) while refreshing its
`.deps.json` and package DLLs from the head CLI output, so both sides resolve the same runtime package
closure.

Timing fails only when the exact two-sided sign-test 95% confidence interval's lower bound for the
median per-pair head/base ratio is strictly above **1.20×**, and the median paired slowdown is at
least **30 ms per command**. At nine samples the conservative exact interval uses the second-lowest
ratio as its lower bound (96.1% coverage), so one noisy high or low pair cannot determine the
verdict. The absolute floor prevents a short command's large percentage from failing over a few
milliseconds. Agent-loop rows under 100 ms use CPU time only when the timed child reports a median
base CPU of at least 30 ms and CPU's paired-ratio median absolute deviation is lower than wall's;
otherwise they use wall time. Both measures are retained in the paired artifact for review.
The through-emit head Core build can have a different stage and exit code from its base predecessor;
never divide those Core build times. Core stage, diagnostics, exit and counters are checked on head.
The paired ratio uses a separate identical generated 80,960-line project, which both base and head
must build through emit with exit 0. The diagnostic phase canary is another two-file fixture and is
checked against the same current phase contract for each CLI. A missing or failing timed pair is a
gate failure, never a skipped comparison.

Base selection is deterministic: if `HEAD` is ahead of `origin/systems-language`, use
`git merge-base HEAD origin/systems-language`; when `HEAD` is at the origin tip, use `HEAD~1` (or
another explicitly selected predecessor that last changed compiler sources). Absolute medians,
machine, one-minute load and commit are written under `artifacts/compile-time/` as trend data. They
never gate. Load is read for the record only: there is no quiet-machine requirement, load threshold,
load-based skip or load-based run-count shortcut.

A native test must keep stdout and stderr free of benchmark text because Step 3a parses the test
output as one JSON envelope. The test writes the verdict and ratio table to
`artifacts/compile-time/relative-gate.md` and `last-gate-run.txt`; `tests/scripts/test-all.sh` copies
those records out before deleting its isolated tree, including when a later step fails.

The same project also contains a corpus harness. It measures the 217 distinct projects with
`project.yml` under `examples/`, `tests/` and `templates/` (21 examples, 190 test and fixture
projects, and 6 templates; the benchmark harness's own project is excluded). This count was measured
from the merged wave-2 tree, not derived by adding per-issue project totals. The eleven nested
projects under `examples/11-advanced-features/` and all six template projects are discovered
individually; projects holding only `.tests.nl` are reported as "no non-test sources". It also
measures Compiler Core. It writes `runs.csv`, `compile-time.csv` and
`compile-time.md` with source lines, resolve/emit split, check diagnostics and absolute trend values
to `artifacts/compile-time/<date>/`. Those corpus reports are informational and do not replace the
paired Core-scale gate. Options include `--only <substring>`, `--scope corpus|bootstrap|all`,
`--cli <Cli.dll>` and `--out <dir>`.

The 2026-10-19 wave-2 integration census pins 255 repository member roots (including the repository
root) and 2,107 checked `.nl` files. A fresh Debug CLI `nlc check --project . --json --stats=...`
after building the Language Server, Playground and Build Tasks projects returned `ok: true`, zero
errors and zero project failures. It measured 1,171 parse events under the strict cap of three per
checked file (6,321 maximum) and 327 reference-image opens against the dependency-derived budget; the
run also measured 679 emit parses, 679 files analyzed, 9 assemblies emitted and zero framework bytes
hashed or processes spawned. The 160 warnings are part of the workspace's checked diagnostics and do
not mark member projects as failed. Wall time is record-only: this correctness test has no absolute
timing budget. The reference-image maximum remains dependency-derived from the discovered member
inventory and resolved reference closure; the contract verifies it on every run.

The September 2026 absolute wall/RSS baselines remain historical measurements only; their machine,
load and phase context is retained in the measurement verdicts. They are no longer a pass/fail
budget.

### 8a. The Agent-Loop Latency Benchmark And Gate (`--agent-loop`, same project)

An N# editing loop repeats checks, builds and tests, so this benchmark covers small, medium and
large versions of those scenarios. `nlc test` has no-op, production-body-edit and test-file-edit
rows; `check` and `build` also have signature and new-file rows.
Sizes are `small` (the issue-tracker fixture, 448 non-test lines), `medium` (10,640 generated lines,
40 files) and `large` (80,960 generated lines, 160 files). A sample primes a fresh copy, applies an
edit, then measures the cold command and an unchanged warm command. Daemon-warm rows measure the
second request after the edit with an `nlc daemon` serving the workspace.

`--stats` provides exact structural rows for files parsed, emit parses, files analyzed, assemblies
emitted, reference assemblies loaded, bytes hashed from installed framework references and
processes spawned. `frameworkReferenceBytesHashed` must be zero on every no-op build row. The baseline
`tests/fixtures/agent-loop/agent-loop-baseline.golden.json` contains only these counters; wall, CPU,
RSS, machine and load fields are not baselined.

The `nlc test` edit scenarios use `--scenario test` to select all three rows together. The test-file
edit changes an assertion in `Synth.tests.nl` (or the fixture's `Service.tests.nl`), then measures
`nlc test` cold, warm and daemon-warm with the same `--stats` counters as the other CLI rows. No-op
test has seven zero counters; a body edit and a test-file edit both rebuild the project test inputs.

The harness also drives the built `LanguageServer.dll` directly over stdio LSP; no VS Code client
participates. It records four operations on the medium and large synthetic projects: full-text
`didChange` through the matching `publishDiagnostics`, completion response after an edit and its
diagnostics have finished, hover response under the same setup, and opening unchanged workspace
content after the initialized workspace scan. Each timing sample is a wall-clock interval around the
named client operation. LSP structural rows in baseline schema 5 count project snapshot builds,
target-document updates and diagnostics publications, compiler-side source parses, per-file
semantic analyses and reused analyses, project snapshot cache hits and full project source-stamp
scans, per-document analysis and cache reuse, and whether a fresh diagnostic response was verified.
Completion and hover counters cover only the request interval. Unchanged `didOpen` rows require zero
project snapshot builds and zero full project source-stamp scans. Open editor buffers are protected
from document-cache eviction, so an unsaved body edit remains part of later project snapshots.

LSP timings follow the same paired base/head policy as CLI timings: exact structural counters always,
paired timing only when classified compiler, CLI or Language Server inputs change, at least nine
interleaved pairs after one discarded warm-up pair per operation, a 350 ms accumulated-work target
and a 17-pair cap. LSP timing rows use the same
exact two-sided sign-test 95% lower confidence bound and fail only above 1.20× with at least 30 ms
median paired slowdown. `--base-language-server` supplies the base-side server beside `--base-cli`;
the base build retains its base `NSharpLang.*` slices and uses the matching non-product package
closure. `--lsp-only` runs the complete medium/large LSP matrix without the unrelated CLI timing
rows.

**Measured counter rows at the integrated baseline** (`320cd5f92`). Counter order below is
filesParsed / emitParses / filesAnalyzed / assembliesEmitted / referenceAssembliesLoaded /
frameworkReferenceBytesHashed / processesSpawned; `—` means all seven counters are zero.

| Scenario | Small, 448 lines / 8 files | Medium, 10,640 lines / 41 files |
|---|---:|---:|
| No-op `check`, cold in-process | `8 / 8 / 8 / 1 / 501 / 0 / 0` | `41 / 41 / 41 / 1 / 77 / 0 / 0` |
| No-op `build` or `test`, cold / warm / daemon-warm | — | — |
| Body-edit `build`, cold; next unchanged warm build | `8 / 7 / 7 / 1 / 493 / 0 / 0`; then — | `41 / 40 / 40 / 1 / 69 / 0 / 0`; then — |
| Body-edit `check`, daemon-warm second request | `0 / 8 / 0 / 1 / 178 / 0 / 0` | `0 / 41 / 0 / 1 / 37 / 0 / 0` |
| New-file `check`, cold in-process | `9 / 9 / 9 / 1 / 501 / 0 / 0` | `42 / 42 / 42 / 1 / 77 / 0 / 0` |

The large fixture is **80,960 lines / 160 files** and remains outside the timing gate's small/medium
matrix. Parallel analysis raised its reference-image rows (**77 → 151** for a large check, **69 →
141** for a large build), while halving parses and reducing recorded wall time **13.0 s → 3.5 s**;
the owner accepted the per-worker reference-load increase and ratcheted the large counter rows at
`320cd5f92`. The
initial absolute wall timings are not comparable: `7e60b1487` recorded load **9.49 → 12.31**, with
peaks near **44**, and marked timing unjudgeable. Current paired timing policy is in §8.

On changed product inputs, the gate runs every small and medium scenario. It discards one warm-up
pair per cold and daemon-warm row, alternates which compiler runs first, takes at least nine
measured pairs, continues to a 350 ms paired-command work target, and caps each row at 17 pairs.
When the base CLI supports `--stats`, both sides collect stats so counter serialization cost is
paired equally. Structural counters must match their committed rows exactly, and counter variation
across repeated identical inputs fails. On harness-only changes, timing is skipped with
`timing: not compared (no compiler change)` while the head counter matrix still runs. Absolute
medians, confidence bounds, selected metric, machine, load and commit are retained in
`artifacts/agent-loop/relative-gate.md` and `last-gate-run.txt` as trend data. The sensitivity table
reports the zero-noise minimum detectable slowdown by size and mode (cold and daemon-warm) as
`max(30 ms, ceil(1.201 × baseline median) − baseline median)`; observed noise raises that minimum.
The paired timing table also records base and head median peak RSS from `/usr/bin/time -l` on macOS
or `/usr/bin/time -v` on Linux; RSS is for review and does not affect the timing verdict.

Developers can compare an explicit base CLI locally. Build the benchmark assembly and pass
`--base-cli`:

```bash
dotnet src/NSharpLang.Cli/bin/Debug/net10.0/Cli.dll build --project tests/native/compile-time-bench
dotnet tests/native/compile-time-bench/bin/Debug/net10.0/tests/NSharpLang.CompileTimeBench.dll \
  --agent-loop --base-cli /path/to/base/src/NSharpLang.Cli/bin/Debug/net10.0/Cli.dll
```

`--sizes small,medium,large|all`, `--runs <n>` (default 3), `--cli <Cli.dll>`, `--base-cli <Cli.dll>`,
`--language-server <LanguageServer.dll>`, `--base-language-server <LanguageServer.dll>`,
`--scenario <exact-id|test>`, `--judge`, and `--ratchet` are supported. For example,
`--scenario "no-op build"` isolates the cold and daemon-warm no-op build rows and `--scenario test`
selects all three `nlc test` rows. Without `--base-cli`, `--write-baseline` and `--ratchet` collect
structural rows only. A
decrease is reviewed and ratcheted with
`--agent-loop --sizes all --ratchet`; a counter increase refuses the update. Load remains report
metadata and does not change the sample count.

**Measured on `speed/agent-loop-2` (2026-10-06, `--runs 3`, base `28dfd91b2` against head, load ~4-5
on 10 cores; wall ms, in-process CPU ms, reference images).** Body edit; daemon rows are the first
request after the edit (`--daemon` "cold") and the same request again (`daemon-warm`):

| size | check cold | build cold | daemon check after edit | daemon check again | daemon build after edit |
|---|---|---|---|---|---|
| small | 765 / 740 / 501 -> 754 / 730 / 323 | 764 / 730 / 493 -> 752 / 720 / 319 | 152 -> 133 | 140 -> 71 | 149 -> 134 |
| medium | 762 / 730 / 77 -> 719 / 700 / 40 | 749 / 720 / 69 -> 705 / 680 / 36 | 287 -> 206 | 276 -> 86 | 285 -> 195 |
| large | 3,520 / 5,160 / 151 -> 2,360 / 3,760 / 40 | 3,645 / 5,220 / 141 -> 2,330 / 3,540 / 36 | 2,169 -> 821 | 2,126 -> 206 | 2,297 -> 735 |

A check now emits nothing (`assembliesEmitted` 0), daemon-warm checks parse nothing for the back end
(`emitParses` 0) and open no reference image. The paired gate (small and medium) passed against the
same base. What moved each row is in the five commits' messages: in-memory check validation, the IL
walk's rescans, one reference metadata context per compilation, the incremental back end with the
grouped binding-map merge, and the language server's reference reload.

**New measured rows on `72cd2ae60` (2026-10-09, `--runs 3`, M4 arm64, .NET SDK 10.0.105,
10 cores; load 4.64–5.50).** Cold `nlc test` medians are wall milliseconds; counter order is
filesParsed / emitParses / filesAnalyzed / assembliesEmitted / referenceAssembliesLoaded /
frameworkReferenceBytesHashed / processesSpawned. Warm and daemon-warm counters are all zero for
these three rows at every size.

| size | no-op test cold | body-edit test cold | test-file-edit test cold |
|---|---|---|---|
| small, 448 lines | 156 ms; `0 / 0 / 0 / 0 / 0 / 0 / 0` | 840 ms; `8 / 8 / 8 / 1 / 324 / 0 / 0` | 875 ms; `8 / 8 / 8 / 1 / 324 / 0 / 0` |
| medium, 10,640 lines | 198 ms; `0 / 0 / 0 / 0 / 0 / 0 / 0` | 841 ms; `41 / 41 / 41 / 1 / 41 / 0 / 0` | 802 ms; `41 / 41 / 41 / 1 / 41 / 0 / 0` |
| large, 80,960 lines | 168 ms; `0 / 0 / 0 / 0 / 0 / 0 / 0` | 2,609 ms; `161 / 161 / 161 / 1 / 41 / 0 / 0` | 2,752 ms; `161 / 161 / 161 / 1 / 41 / 0 / 0` |

The real stdio LSP run recorded `didChange` → diagnostics / completion after edit / hover /
unchanged `didOpen` at **1 / 24 / 13 / 1 ms** on medium and **749 / 6 / 50 / 1 ms** on
large. These are medians of three real client sessions per operation; the helper rounds positive
intervals up to whole milliseconds. For each size, the four exact
counter triples in operation order were `0/1/1`, `0/0/0`, `0/0/0`, and `0/1/1` for project
snapshots built / documents updated / diagnostics published. The large unchanged `didOpen` therefore
reused the workspace without building a project snapshot.

**Incremental LSP latency follow-up on `perf/lsp-edit-to-diagnostics` (2026-10-09).** A fresh
17-pair run used base `cd35b9064` (verified `nlc` identity
`cd35b9064441f16be303f76f0f4de97b2e98e3ec`), head `e953e4dc3` plus working changes, and load
4.93 → 3.89 on 10 cores. The paired timing gate passed. Each didChange sample now waits for the
exact unique unresolved-name diagnostic created by that edit; the client drains queued workspace
notifications through an LSP request/response barrier before every sample. This proves the former
1 ms medium base result did not recompute or publish a fresh diagnostic. On unchanged-open rows,
the prior client likewise accepted an already-queued workspace diagnostic; after the drain barrier,
exact-base opens measure 15/12 ms.

The 9/36 ms head unchanged-open regression came from the previous didOpen path always calling
`UpdateDocument` even when workspace discovery had already analyzed identical text. That reparsed
the target document, reran its per-document analyzer, linter and symbol projections, then entered
`GetDiagnosticsToPublish` → `SynchronizedProjectSnapshot`, whose cache validation still stamps all
project source files. The fast path now reuses the tracked document or restores it from the existing
`IncrementalProjectSession`, then publishes just that URI from the valid snapshot. The exact LSP
rows record `documentAnalysisRuns=0`, `documentCacheReuses=1`, `projectSnapshotCacheHits=1` and
`projectDiskStampScans=0` on unchanged didOpen.

The head structural tuple below is project snapshots built / documents updated / diagnostics
published; files parsed / files reanalyzed / files reused. A body edit parses two passes for the
changed file, builds one snapshot, semantically analyzes one file, reuses the other 39 or 159 file
analyses, and publishes the edited file before other open files. An unchanged open uses a cached
document and project snapshot with zero source-stamp scans and zero per-document analysis.

| size | operation | base median ms | head median ms | head structural tuple |
|---|---|---:|---:|---|
| medium, 10,640 lines | `didChange` → diagnostics | 103 | 14 | `1 / 1 / 1; 2 / 1 / 39` |
| medium, 10,640 lines | completion after edit | 3 | 3 | `0 / 0 / 0; 0 / 0 / 0` |
| medium, 10,640 lines | hover | 9 | 3 | `0 / 0 / 0; 0 / 0 / 0` |
| medium, 10,640 lines | unchanged `didOpen` | 15 | 1 | `0 / 1 / 1; 0 / 0 / 0` |
| large, 80,960 lines | `didChange` → diagnostics | 622 | 26 | `1 / 1 / 1; 2 / 1 / 159` |
| large, 80,960 lines | completion after edit | 3 | 3 | `0 / 0 / 0; 0 / 0 / 0` |
| large, 80,960 lines | hover | 90 | 3 | `0 / 0 / 0; 0 / 0 / 0` |
| large, 80,960 lines | unchanged `didOpen` | 12 | 1 | `0 / 1 / 1; 0 / 0 / 0` |

For didChange, `freshDiagnosticsVerified=1` means the exact new marker appeared in the edited URI's
publish notification. For unchanged didOpen, it means a target-URI publish arrived after the drain
barrier. The paired report is `/tmp/nsharp-lsp-followup-cd35-paired/agent-loop.md`; the committed
golden structural rows were re-recorded from a separate real three-run head-only LSP run. The gate
now rejects any LSP row whose row-median ratio exceeds 1.20× and whose row-median slowdown is at
least 30 ms, even when paired ordering/noise hides that slowdown from the paired median. A test
reproduces the old 1 → 36 ms row with a near-zero paired median and requires rejection. The old
gate passed the 1 → 36 ms unchanged-open row because its only timing condition required both a
95% sign-test lower bound above 1.20× and paired median slowdown at least 30 ms; that run's paired
median was 29 ms and its lower bound was 1.0×, despite a 35 ms row-median regression.

**Cold-check startup and JIT/R2R attribution.** The measurement-only check used the same generated
40-file/10,640-line and 160-file/80,960-line projects. EventPipe (`dotnet-trace`, runtime JIT and
ReadyToRun method events) was collected from process launch; `nlc --stats` supplied phase timings
from the same traced command. The standalone `nlc --version` process median was 24 ms across seven
fresh processes. In the table, “unphased” is command wall time minus the sum of compiler phase wall
times; JIT/R2R are unions of runtime event intervals. `NSharpLang JIT` is the subset attributable to
the compiler's own managed methods and gives an upper-bound signal for AOT work removed. “Phase
remainder” subtracts the traced runtime intervals from the gross compiler phase sum to estimate
non-JIT compiler work.

| size | traced `nlc check` wall | gross compiler phases | unphased startup/CLI | all JIT | `NSharpLang.*` JIT | ReadyToRun | estimated phase remainder |
|---|---:|---:|---:|---:|---:|---:|---:|
| medium | 808 ms | 718 ms | 90 ms | 376 ms | 257 ms | 48 ms | 294 ms |
| large | 2,186 ms | 2,045 ms | 141 ms | 870 ms | 602 ms | 47 ms | 1,129 ms |

The decomposition is an attribution estimate: the phase remainder is gross phase time less the
whole-process JIT/R2R event union, so runtime events that fall outside a compiler phase can shift
the split. The gross phase totals already include JIT/R2R time and must not be added to those event
columns. The directly measured `NSharpLang.*` JIT interval was 257 ms on medium and 602 ms on large;
that is the current evidence for how much full-compiler NativeAOT could remove from a cold check.
It is not a NativeAOT benchmark, and it excludes runtime, framework, GC, and startup behavior that
would still exist in an AOT process.
**Measured cold check-result stamp (2026-10-09, 9 paired runs per row, base `72cd2ae60`, arm64
Darwin 24.6.0, 10 cores).** Each value is the median wall time in milliseconds, base → head; ratios
are the median of paired head/base ratios. No-op checks parse zero files on all three sizes. The
no-op-build column is the paired median supplied by the task, for the 1.2× target comparison.

| size | no-op check, base → head | ratio | no-op build | check/build | body check, base → head | ratio |
|---|---:|---:|---:|---:|---:|---:|
| small | 777 → 110 ms | 0.138× | 134 ms | 0.82× | 818 → 842 ms | 1.024× |
| medium | 1,243 → 180 ms | 0.145× | 153 ms | 1.18× | 760 → 741 ms | 1.008× |
| large | 2,548 → 121 ms | 0.048× | 172 ms | 0.70× | 2,604 → 2,636 ms | 1.010× |

The no-op relative gate's 95% lower ratio bounds were 0.126×, 0.140× and 0.042× for small,
medium and large. The head no-op structural rows were re-recorded from these real agent-loop runs in
`tests/fixtures/agent-loop/agent-loop-baseline.golden.json`.

**Persisted cold body-edit check (2026-10-12, nine alternating pairs per row, base `99d7b725b`,
arm64 Darwin 24.6.0, 10 cores).** A clean check stamp now carries per-file summaries and analysis
records. With an unchanged declaration surface, a cold body edit analyzes exactly one file and
reuses the other files' diagnostics. The large check improved from 2,369 ms to 489 ms; it remains
89 ms above the approximate 400 ms target. No-op checks remained between 102 and 118 ms, with paired
head slowdowns of at most 12 ms.

| size | cold body check, base → head | paired ratio | analyzed files | cold no-op check, base → head | paired ratio |
|---|---:|---:|---:|---:|---:|
| small | 796 → 555 ms | 0.697× | 1 | 105 → 106 ms | 1.009× |
| medium | 735 → 410 ms | 0.559× | 1 | 100 → 102 ms | 1.020× |
| large | 2,369 → 489 ms | 0.212× | 1 | 106 → 118 ms | 1.104× |

The head no-op checks parsed zero files at every size. Their paired median slowdowns were 1, 2 and
12 ms, below the benchmark's 30 ms minimum slowdown threshold. The fresh Language Server structural
run also recorded one parsed file for medium and large `didChange` rows, with one file analyzed and
39/159 reused. These measurements and the exact structural counters came from the real agent-loop
harness; the counters are pinned in `tests/fixtures/agent-loop/agent-loop-baseline.golden.json`.

### 9. The Installed Toolchain (`tests/native/installed-toolchain-integration`)

**This is the only place anything asserts what a USER's first command does.** Every other project in
the estate runs against this checkout's build output: a `Cli.dll` under `src/`, templates read out of
`templates/`, references resolved from a feed the test packed. A reader who installs N# has none of
that. So this project packs the checkout, publishes the toolset, stages both into a Docker image that
holds only `mcr.microsoft.com/dotnet/sdk:10.0`, and then runs `dotnet new`, `nlc` and the launchers
**inside** it.

It replaces `tests/NSharpLang.IntegrationTests/` — the last C# assertion project in the repository.
`Dockerfile.toolchain` is kept byte-for-byte and now lives beside the rows; the twelve `[DockerFact]`
rows moved whole, and the fixture's pack-once contract moved with them.

**Two halves, and only one of them needs a daemon.**

| half | rows | what it proves |
|---|---|---|
| `InstalledToolchain.tests.nl` | 13, all `[DockerFact]` | the twelve ported rows — template listing, the canonical csproj-free shape, `nlc new`/`dotnet new` parity, console scaffold/build/run, library build, `nlc test` of the test template, the web API build, every `templates/README.md` quickstart replayed, `nlc --version`, and `nsharp-lsp` on PATH — plus the fixture's own pack-and-publish step, which needs no container and is what CI run 35806417973 failed |
| `ToolchainCommandContracts.tests.nl` | 15, ungated | every `docker` argv, the pack/build command lines against the release path's own dry run, the release set against the compiler's `project:` graph, the `publish-toolset.sh` flags, the Dockerfile's description of the fresh machine, the quickstart document's parse and rewrites, and the gate's own three-state decision |
| `DockerIsolation.tests.nl` | 8, ungated | the per-run identity (two fixtures in one process get distinct names and labels), teardown of the container AND the image on a timed-out build, on a failed start and on a clean finish (once, and quietly when the daemon is gone), a failed start not retried by the rows behind it, the stale-leftover reclaim rule against a recording host (a live owner's objects are never touched), owner liveness by pid and start time, and a killed command's report naming the command, its last build step and its output tail |

**The conversion fixed a defect the C# fixture carried, and the fix is held by a row.** Direct N# IL
emission writes no `.pdb`, the base SDK defaults `DebugType` to `portable`, and pack then demands the
file — NU5026. `scripts/lib/packages.sh`, the release path CI's `pack-nuget.sh` runs, passes
`-p:DebugSymbols=false -p:DebugType=None` for **every N# project it packs** (`nsharp_package_emits_no_symbols`:
the project's directory holds `project.yml` — the facade and each slice carved out of Core). `ToolchainFixture.cs` passed
them for `NSharpLang.Compiler.Core` and **not** for `NSharpLang.Compiler`, which is the whole of CI run
35806417973: `error NU5026 ... Compiler.pdb`, thrown before any row ran, taking all twelve with it. The
N# fixture packs **the release set itself**: `NSHARP_PACKAGE_SPECS` in `scripts/lib/packages.sh` is the
one list, the fixture reads it, and the ungated row runs the release path with `DRY_RUN=1` and requires
every `dotnet pack` it prints — project and repair — to be one this fixture runs, and nothing more. The
fixture once kept its own list; after the Model and Syntax carves it still packed only Core and
Compiler, and the gated row failed `no NSharpLang.Compiler.Model package` the first time a daemon
answered — a feed in which `NSharpLang.Compiler` (nuspec -> Core -> Syntax -> Model) cannot restore.
**The carve guard:** `the release package set ships every compiler slice the compiler package depends
on` walks `src/NSharpLang.Compiler/project.yml`'s `project:` closure and requires each project in
`NSHARP_PACKAGE_SPECS`, each `ExternalAssemblyScan.CompilerSliceAssemblyNames` entry to be a shipped
package id, and `scripts/verify-release.py`'s expected set to equal the shipped ids — so the next carve
that adds a `project:` edge fails there, with no Docker, until the release set ships it. The gated row
additionally requires the staged feed to be CLOSED under every `NSharpLang.*` nuspec dependency. Nothing is hidden: `tests/native/sdk-pack-symbol-contract`
still packs N#-SDK projects with a bare `dotnet pack`, and still holds the missing declaration.

**The second half is why a skipped run is honest rather than empty.** A project whose whole content is
skippable says nothing on most machines. Everything about the Docker half that is *not* the daemon —
including the `-p:DebugSymbols=false -p:DebugType=None` repair, which exactly the N# packages get and
the SDK, runtime and templates do not — is held to a row that runs everywhere.

**The gate's three states** (`DockerGate.tests.nl`, a `Xunit.FactAttribute` subclass whose constructor
sets `Skip`; see `memory/components/cli-toolchain.md`, "A `test` block may carry attributes"):

- `NSHARP_RUN_DOCKER_INTEGRATION=1` (or `true`) ⇒ **required**. No skip is set, so a missing daemon is
  a FAILURE. Both `.github/workflows/build.yml` and `publish.yml` set this on the
  `Installed toolchain integration tests` step, which is what stops that step passing by skipping.
- unset, and `docker info` answers within ten seconds ⇒ the rows run.
- unset, and no daemon ⇒ each row is reported `skipped` with a reason naming which prerequisite was
  missing and how to demand the row anyway. The skip is COUNTED in the `nlc test` summary and carried
  in `results[].errorMessage`; it is never a silently absent row.

**A developer with Docker running pays for these rows in the local gate.** That is the deleted
attribute's semantics, unchanged, and it is deliberate: the alternative is evidence nobody ever sees
outside CI. The project is in the native sweep's SERIAL group
(`native_requires_serial_run` in `tests/scripts/test-all-core.sh`) because it packs into the shared
`src/*/obj` and `src/*/bin`.

**Every run owns its own image and container.** Runs of this project overlap on one machine — a
product gate in its isolated `/tmp` tree beside an agent's sweep, or two gates — and one daemon serves
them all. Until 2026-09-25 they shared ONE tag and ONE container name: the second run's pre-start
`rm --force` killed the first run's container mid-row, and a gate at b75070d46 had its `docker build`
time out (exit 124, both streams empty) with every Docker row failing. Now the tag and the name are
`nsharp-installed-toolchain-integration-<pid>-<utc>-<random>` (`:local` for the image), and both carry
the labels `nsharp.test=installed-toolchain-integration`, `nsharp.test.run`, `nsharp.test.owner-pid`,
`nsharp.test.owner-started` (the owner's start time, so a recycled pid does not read as the owner),
`nsharp.test.owner-host` and `nsharp.test.created`. `docker ps --filter
label=nsharp.test=installed-toolchain-integration` lists every leftover and says whose it is.

**Teardown is owned.** A `test` block has no per-project teardown hook, so the fixture registers one on
`AppDomain.ProcessExit` and on its own load context's `Unloading`; either removes the container and
then the image, and a build or start that fails removes them on the spot (and the failure is
remembered, so the rows behind it fail at once instead of each rebuilding for thirty minutes). The
staged build context is removed at exit too. What a SIGKILL leaves is bounded twice: the container
runs `--rm` with `--entrypoint sleep 7200` (the image's `tail -f /dev/null` entrypoint took a trailing
`sleep 7200` as more files to follow, so the old "bounded" container never ended), and the next run's
reclaim removes this project's labelled leftovers whose owner is provably gone — a same-host owner pid
that is no longer the process that labelled it, or anything older than a day — and never a live run's.

**A killed command says where it stopped.** Both pipes are drained line by line as they arrive, so a
command the ceiling kills keeps what it printed; its report names the command line, the last build
step it started and the last 40 lines in arrival order.

**Either builder.** `docker build` is BuildKit only when the CLI finds its buildx plugin under
`~/.docker/cli-plugins`; the product gate runs with HOME pointed at a throwaway directory, so there it
is the legacy builder. The build argv therefore carries only flags both builders accept (a
`--progress plain` made the legacy builder refuse the command, exit 125, and failed every Docker row
of the gate at 62bc87159); BuildKit's plain progress is requested through `BUILDKIT_PROGRESS=plain`
in the launch environment instead, and the step reader understands both `#7 [4/5] RUN …` and
`Step 4/5 : RUN …`.


### 10. Compiler Throughput: Phase Profile, Fixes and Parallelism (2026-10-05)

Measured on `speed/compile-throughput` (base `50816f3c8`), Apple M4, 10 cores, private
`NUGET_PACKAGES`, the worktree-built Debug CLI. The machine was shared with four other agents, so
every claim below is a PAIRED A/B (before and after CLIs alternated) and quotes instructions retired
and process CPU beside wall clock; wall numbers name their one-minute load.

**How to measure.**

- `nlc build --timings` prints, after `Build timings:`, a `Phase timings:` block: one row per compiled
  project (project references included) and phase -- `load-references`, `parse`, `import-graph`,
  `analysis`, `systems-policy`, `lint`, `emit.parse`, `emit.codegen`, `emit.write` -- with wall ms,
  process CPU ms (all threads: CPU above wall is that phase's parallelism) and allocation MB
  (`CompilerPhaseTimings`, Compiler.Model).
- The synthetic user project: `dotnet tests/native/compile-time-bench/bin/Debug/net10.0/NSharpLang.CompileTimeBench.dll --synthetic <dir>`
  (default shape `10x10x6`: 80,009 lines, 101 files, no diagnostics; byte-identical on every machine).
- `NSHARP_COMPILER_WORKERS=1` forces the serial path; `/usr/bin/time -l` gives instructions retired,
  which is far less load-sensitive than wall or CPU time.
- **EventPipe's sample profiler is biased** toward GC-poll sites (it suspends threads at safepoints),
  so its exclusive attribution pointed at innocent loops (`CandidateNamespaces`, `IsSafeSzArrayType`)
  and hid the two largest hotspots. Unbiased CPU: run the build with
  `DOTNET_EnableEventPipe=1 DOTNET_EventPipeConfig='Microsoft-Windows-DotNETRuntime:0x18:5'` (JIT and
  loader method-load events only), sample it natively with `/usr/bin/sample <pid> <secs> 1 -mayDie`,
  and map the `???  [0x…]` frames to methods through the `MethodLoadVerbose`/rundown address ranges.
  EventPipe's `GCAllocationTick` (keyword `0x1`, verbose) is unbiased and reliable for allocation.

**Phase profile (serial, `NSHARP_COMPILER_WORKERS=1` for the "after" column; wall / CPU ms / alloc MB).**

| Core build phase | before (`4bad0247f`: base + timings, load 4.6) | after (`be9f86fa0`, load 7.5) |
|---|---:|---:|
| Model analysis | 3,257 / 3,515 / 948 | 918 / 923 / 336 |
| Model emit.parse + codegen | 1,712 / 1,737 / 1,172 | 1,509 / 1,522 / 1,114 |
| Syntax analysis | 2,351 / 3,285 / 1,050 | 1,350 / 1,874 / 452 |
| Syntax emit.parse + codegen | 1,726 / 2,187 / 1,264 | 1,643 / 2,025 / 1,185 |
| Core parse | 618 / 761 / 151 | 487 / 513 / 151 |
| Core analysis | 8,908 / 11,082 / 3,731 | 3,926 / 4,757 / 1,373 |
| Core lint + systems policy | 188 / 236 / 85 | 144 / 144 / 85 |
| process total | 19.2 s wall, 22.7 s user, 256 G instr | 10.5 s wall, 12.0 s user, 83.5 G instr |

| synthetic 80k phase | before (load 8.1) | after (load 8.0) |
|---|---:|---:|
| parse | 487 / 569 / 132 | 323 / 412 / 132 |
| analysis | 83,300 / 86,207 / 3,871 | 2,731 / 3,639 / 986 |
| lint + systems policy | 213 / 213 / 103 | 236 / 224 / 103 |
| emit.parse | 1,324 / 1,779 / 2,512 | 841 / 1,121 / 2,509 |
| emit.codegen | 8,349 / 11,772 / 4,191 | 4,105 / 4,961 / 1,334 |
| process total | 93.9 s wall, 99.1 s user, 494 G instr | 8.4 s wall, 10.3 s user, 87.4 G instr |

Reference loading (`load-references`) is 5-40 ms and `emit.write` under 1 ms in every case; the CLI's
own start, JIT and project-reference resolution are the ~0.5-1 s outside the phase rows.

**Throughput.** Paired default-policy runs at load 2.7-4.9: the Core build 16.8 / 20.6 / 21.3 s
before against 5.7 / 6.6 / 6.8 s after (median 20.6 -> 6.6 s: Core's 82,749 lines at 4,000 -> 12,500
lines/s, 3.1x; all 141,700 lines it compiles, Model and Syntax included, 6,900 -> 21,500 lines/s);
the synthetic 80k project 71.0 / 79.0 s against 6.6 / 7.8 s (1,070 -> 11,100 lines/s, 10x -- its
"before" was dominated by a quadratic). Instructions retired: Core 265 -> 97 G, synthetic 498 -> 111 G.

**What was fixed** (each its own commit, with its paired numbers in the message):

1. Metadata type-name misses (`AssemblyTypeNameIndex`): `Assembly.GetType` misses on a
   `MetadataLoadContext` build and discard a `TypeLoadException` under the context's lock; the
   analyzer's probes missed for every candidate namespace of every spelling. A per-assembly index of
   the definition and exported-type tables answers a proven miss. Synthetic analysis 30-42 -> 8 s CPU.
2. `BindingMap` keyed by `BindingPositionKey` instead of a string spelling (1.17 GB of strings), and
   its fuzzy reference-bucket fallback indexed per (line, column) instead of a scan of every bucket
   (quadratic); `FilesMatch` memoised per pair.
3. The project's disk view held across one compilation's analyses (`HoldProjectDiskView`), the
   driver's parses handed to every analyzer (`SeedProjectParses`, unit and errors, since
   `speed/integration` also the file-import parse cache) instead of a second parse of the project per
   analyzer.
4. `CodeIntelligenceTextUtilities.TryGetSourceLineRange` walked the source from its start for every
   recorded name span (16% of Core's CPU): line starts are indexed once per large source.
5. The external extension-method scan walked every type of every reference per member-name fallback
   (22%): only static hosts are kept, and answers are memoised per (name, receiver) while the file's
   imports hold.
6. Emit: `getcwd` per binding view; constant `Type.GetType` names parsed once
   (`RequiredRuntimeTypes`); exported source names indexed by unqualified spelling (1.7 GB of
   substrings); sibling call facts and overload groups built once per sibling view instead of per
   body; implicit-conversion source definitions found by index instead of a registry scan per
   argument per overload.
7. The analyzer's exported-name scan indexed (built once per assembly list) and each type's methods read once per binding flags (`ReflectedMethodCache`).
8. Tiered PGO off for the CLI (`Cli.csproj`): its instrumented tier cost 15-25% of a build's CPU.

**Parallelism and its threading model.** Two phases fan out per file, bounded by
`CompilerParallelism.WorkerCount` (one worker per 500,000 characters, at most `min(cores, 4)`;
`NSHARP_COMPILER_WORKERS` or `MultiFileCompiler.Workers` override):

- *Analysis.* Worker 0 is the shared analyzer; every other worker builds its own `Analyzer` the one
  way (`CreateAnalyzer`), so no analyzer or analyzer cache is shared. Since `speed/agent-loop-2` the
  METADATA LOAD CONTEXT is: a worker's analyzer attaches to the shared analyzer's context
  (`SharedReferenceMetadata`, `AnalyzerMetadataLoadSurface.Attach`) instead of re-reading the whole
  reference closure, keeping its own registry (so it resolves against exactly the assemblies its own
  loads registered, in their order) and its own failure table; every load, resolver probe and write to
  the context's directories, pins and resolver failures goes through the context's gate, and the
  `MetadataLoadContext` itself is concurrent by construction (`ConcurrentDictionary` load/bind tables
  filled with `GetOrAdd`, volatile lazies on its type objects, immutable metadata readers; it calls the
  resolver without holding a lock). The IL back end's external type scan attaches to the same context
  when it already holds every file the scan wants from exactly that path
  (`ExternalAssemblyScan.OpenWithReferences`), and opens its own otherwise. Reference images opened per
  agent-loop row: large check 151 -> 40, medium 77 -> 40, small (ASP.NET) 501 -> 323; daemon-warm rows
  open none (the scan reads the retained analyzer's context). Pinned by the compile-time-bench row "parallel analysis workers open no reference image beyond the
  serial compilation's" (two CLI processes, one and four workers; the process-wide counter cannot be
  read reliably from an estate row, whose classes run concurrently), the committed agent-loop counter
  baseline (the back end's half: a medium check opens 40 images, not 77) and the Driver row "eight
  workers sharing one reference context reproduce the serial compilation every time". Workers take file
  indices from a FIFO queue in increasing order and, before each file, replay the import-triggered
  assembly loads of every earlier file they skipped (`Analyzer.PreloadImportedAssemblies`), so each
  file is analysed against the serial run's loaded-assembly list. The driver's parsed units are shared
  READ-ONLY: an analysis writes only its own unit (`ImportUsage`, `IsResultFactory`, `IsExhaustive`) and
  no analysis reads those facts. (A fourth write -- a body's nullable-return provenance on
  `FunctionDeclaration` -- WAS read by other files' call signatures; on this branch alone that made a
  later file's NL202 text depend on analysis order and, in parallel, on timing. `speed/integration`
  moved it into a per-analysis table, `AnalyzerFunctionTypeFactory.RecordBodyReturnType`, pinned by
  the Driver row "a callee body's nullability provenance reaches same-file callers only, at every
  worker count".) Files an incremental plan reuses are not queued; workers still replay their import
  loads. A workspace `nlc check` analyses each member on one worker (it already runs members
  concurrently; nesting the pools opened 548 more reference images on the repository root for no
  wall gain). Outcomes are merged in FILE ORDER through the serial merge; a throwing
  file rethrows after the files before it merge.
- *The IL back end's per-file parse* (`ColumnarProgramInputBuilder.TryBuildMultiFile`). Workers on
  64 MB stacks; each resets the thread-local decline trace per file and keeps that file's records; the
  emission thread appends them in file order and stops at the first decline -- the serial trace.
- Process-wide caches touched by workers are thread-safe by construction: `ConditionalWeakTable` /
  `ConcurrentDictionary` (`AssemblyTypeNameIndex`, `ReflectedMethodCache`, `RequiredRuntimeTypes`,
  `SourceLineIndex`, `FilesMatch`, `CompilerPhaseTimings`).

Determinism evidence: Driver estate rows (`MultiFileCompilerParallelAnalysis.tests.nl`) compile a
10-file project at 1/2/3/4/8 workers and compare diagnostics and IL bytes, and make a late file refuse
columnar emission and compare the NL103 (a mutation that drops the trace replay fails it); serial vs 8
workers over Compiler.Core (64 diagnostics, Model.dll and Syntax.dll) and the synthetic project is
byte-identical, and every optimisation commit compared its before/after DLLs byte for byte.

**Next hotspots** (native-stack profile of the "after" build): IL codegen is now the largest serial
phase (Model 1.1 s, Syntax 1.3 s, synthetic 4.1 s) -- its remaining linear registry scans by builder
identity (`ColumnarSourceDefinitionResolver.TryFindByBuilderIdentity`,
`ColumnarSourceDirectCallResolver.TryClassifySourceType`, `ColumnarInstanceMemberPlanner.TrySelect`,
`IsKnownEnumType`) and `IsBuilderBound`'s `Assembly.IsDynamic` read per type comparison; `emit.parse`
re-tokenises every file (`CollectSourceNames`) with 3x-length scratch arrays (0.8 GB per 30k lines);
GC is ~25% of samples (allocation still ~5 GB per Core build); a parallel worker's warm-up (its own
reference load and lazily built caches, ~0.5-1 s) caps analysis parallelism. The incremental stamp
at `82368f499` now answers unchanged Model and Syntax project-reference builds from their
content-hashed outputs; source or dependency changes still rebuild the required slice.

## Test Categories

### Lexer Tests
- Keyword recognition
- Operator tokenization
- String interpolation
- Numeric literals
- Comments
- Error handling

### Parser Tests
- Statement parsing (if, for, while, etc.)
- Expression parsing (binary, unary, calls, etc.)
- Declaration parsing (class, func, record, etc.)
- Operator precedence
- Pattern parsing
- Error recovery

### Analyzer Tests
- Type inference
- Type checking
- Name resolution
- Scope management
- External type resolution
- Pattern exhaustiveness
- Definite assignment
- Duck interface validation
- Error detection

### Language Server Tests
- Completion (member access, namespace, N# types)
- Hover (type info display)
- Go-to-definition
- Rename (with interpolation awareness)
- FindAllReferences
- Headless VS Code extension-host smoke tests live under `editors/vscode/src/test`
- `./scripts/test-vscode-headless.sh` builds the release server, launches VS Code in extension-host mode, exercises diagnostics/completions/hover/definition/references/code actions, and writes `.context/vscode-headless-report.json`; the implementation lives under `tests/scripts/`
- Headed visual scenarios live under `editors/vscode/test/visual` and use the integration suite's shared helpers.
- `./scripts/vscode-visual-scenario.sh <scenario> [--hold-seconds N] [--workspace DIR]` packages the extension from the current tree, then uses `@vscode/test-electron` 3.1.0 and the pinned `config.vscodeTestVersion` to launch an isolated headed test instance. It copies the selected workspace to a temporary directory before a scenario edits files.
- Supported scenarios: `rename`, `hover`, `definition`, `references`, `diagnostics`, `completion`, and `code-action`. Each asserts the provider result and leaves a visible editor state. Rename saves changes in the disposable copy, places `Service.nl` and `Endpoints.nl` side by side, selects the new name, and writes a JSON report with files, ranges, and before/after text.
- The runner prints the test VS Code PID, window title, report path, and a sentinel path. The window remains open until the requested number of seconds elapses or the sentinel file is touched, then closes through the VS Code command API. Reports live under `.context/vscode-visual-scenarios/`.
- Visual verification uses the test window only. Agents inspect it with computer-use clicks and screenshots; they do not type into editors or send keystrokes to the user's VS Code. Humans can use the same command.

VS Code integration, headless, and visual test launches share `editors/vscode/test/launchPolicy.ts`.
It pins the VS Code version from `editors/vscode/package.json`, creates isolated user data and
extension directories, and disables updates, release notes, extension update checks, telemetry,
workspace trust prompts, and the startup editor. On macOS it removes `com.apple.quarantine` from the
downloaded app before launch and passes `--use-mock-keychain`; on Linux it uses
`--password-store=basic`. Five no-GUI Node contract tests guard this shared launch policy and run
from `npm run test:smoke` and the shell integration harness. Never reuse the developer's installed
VS Code binary or profile for test runs.

### Code Intelligence Tests (CLI Toolchain)
- **`tests/native/query-integration`** — the `nlc query` toolchain has no C# assertion layer as of
  task 020 slice 39: `tests/QueryIntegrationTests.cs` is DELETED and all 65 of its cases are N#
  contracts in that project, reaching `CodeIntelligenceService`, `CompletionEngine` and
  `OutputFormatter` IN PROCESS by reflection. It runs against the same REAL projects:
  - `examples/01-hello-world` — single file, functions, variables
  - `examples/06-classes-and-records` — records, members, methods
  - `examples/12-multi-file-projects/MultiFileProject` — cross-file imports, namespaces
  - `examples/05-unions` — unions, error handling
  - `tests/fixtures/issue-tracker` — multi-file API: unions, duck interfaces, records
- Contracts: symbols (filters, members, casing-visibility), outline, diagnostics, definition,
  references (cross-file, contexts), completions, BindingMap, the versioned JSON envelopes, the
  shipped `docs/examples/diagnostic-clusters.sample.json` golden document, and unhappy paths
- **CodeIntelligenceTests** — one case only: the unknown-severity invariant fallback, which is
  non-vacuous only under a Turkish ambient culture and therefore cannot move (N# reaches
  `CultureInfo` in neither direction). The other 44 cases are N# contracts in the Compiler Core
  estate — `OutputFormatterJsonKernels.tests.nl` (the versioned JSON envelopes and their exact root
  keys), `OutputFormatterTextBuilders.tests.nl` (every `--text` answer, stated as whole texts) and
  `OutputFormatterDiagnosticKernels.tests.nl` (severity arithmetic, reference deduplication, and the
  two end-to-end `CodeIntelligenceQueries.Diagnostics` contracts)
- **Completion engine** has no C# assertion layer: `CompletionEngine`'s contracts are N# in
  `tests/native/completion-engine`, a native project that drives the production `CompletionEngine`
  and `CodeIntelligenceService.LoadProject` BY REFLECTION — the route `tests/native/query-completions`
  established, and the only one available, because the engine's inputs need the C# `Analyzer` that
  lives in the assembly which DEPENDS on Compiler Core
- **Error reporting** has no C# assertion layer: the diagnostic record, the suggestion tables and the
  Elm-style builders are stated in N#, beside their subjects in the same estate —
  `CompilerError.tests.nl` (the rust-style, tooling and MSBuild renderers as WHOLE texts, the
  diagnostic-id derivation and its override, the seven-heading Elm severity table, the inline-text
  folder), `ErrorSuggestions.tests.nl` (the whole code-to-suggestion table, the typo probe and the
  Levenshtein kernel), `ErrorSuggestionHelpers.tests.nl` (`SmartSuggester`'s RANKED answers and
  `TypeConversionSuggester`'s ordered rule table) and `ErrorMessageBuilder.tests.nl` (the docs-URL
  table, the similar-names switch and the three list renderers)
- **Code fixes** have no C# assertion layer: `CodeFixService`, its six providers and
  `CodeFixActionHelpers` are stated in `CodeFix.tests.nl` in the same estate, where every edit is
  proved by APPLYING it through `FixApplicatorCore.ApplyEdits` and re-parsing the result
- **The fix applicator** has no C# assertion layer: the four owners are stated one file each in the
  same estate — `FixApplicatorCore.tests.nl` (applied source as WHOLE text, and every rejection as
  its whole message rather than a substring, so the blamed edit is named),
  `FixApplicatorTextEditOrderer.tests.nl` (each of the five ordering keys in isolation plus a
  200-list differential sweep against an independently written oracle, over an N#-owned generator
  because `System.Random` cannot be constructed in this estate),
  `FixApplicatorValidationMessages.tests.nl` (the five rejection sentences and the index clamp) and
  `FixApplicatorEditEngine.tests.nl` (the raw return codes, the error slots, the three line-ending
  arms and the malformed-call guard)
- **The unused-binding rules** are stated end to end in `Linter.tests.nl`, where every "this
  variable is NOT reported" claim carries a control — the same source with the read removed, or with
  an unused sibling added — so a linter that reported nothing could not pass. This replaced a C#
  file in which seventeen of nineteen negative cases ran against an entirely empty diagnostic list
- **The top-25 diagnostic golden suite** has no C# assertion layer: `DiagnosticGoldenSuite.tests.nl`
  holds the curated corpus and pins it against `tests/fixtures/diagnostics/`, calling
  `OutputFormatterTextBuilders.DiagnosticsToText` directly instead of through the C# `OutputFormatter`
  forwarder. **It also records that the suite is misnamed: it holds TWENTY-FOUR diagnostics.** The
  fixtures stay covered by the validated per-step cache without a gate-script change, because the
  `native-nsharp-tests` step is keyed on `UNIT_INPUTS_HASH` and the UNIT input set already covers
  `tests/` wholesale
- **`project.yml`** has no C# assertion layer: the four owners are stated one file each in the same
  estate — `ProjectFileParser.tests.nl` (whole documents in, every field read back, and all NINE
  validation refusals plus the four `FileNotFoundException` sentences as whole messages, where the
  deleted C# reached three refusals and produced no file-not-found at all),
  `ProjectConfigModels.tests.nl` (the defaults and the source walk, with all TWELVE skipped
  directory names one at a time plus four kept neighbours as controls),
  `ProjectSourceFileFilter.tests.nl` (the glob engine arm by arm — and it records that `**/name`
  does NOT match a root-level `name/`, unlike MSBuild) and `Reference.tests.nl` (the four kinds,
  their precedence, and `Validate`, which had no direct coverage at all). `AssemblyVersionUtilities
  .tests.nl` states the package-version kernel as a TABLE rather than as a differential sweep
  against `int.TryParse`, because `CultureInfo` cannot be reached from this estate in either
  direction
- **The shipped `examples/` corpus** has no C# assertion layer: `ExampleProjectCorpus.tests.nl`
  walks nineteen required example directory entries through the compiler's OWN discovery
  (`MultiFileCompilerInputBuilder.BuildFromProject`), parser and linter, pinning 80 discovered files,
  zero parse errors and an empty lint census. **It REQUIRES every directory to exist**, which the
  deleted C# theories did not — each opened with `if (!Directory.Exists(…)) return;`. The
  `11-advanced-features` entry aggregates its eleven nested source files for this in-memory census;
  product gate Step 10 now recursively enumerates `project.yml` under `examples/` and checks all
  eleven configured child projects with the real `nlc check` command, alongside every other
  configured example and template project.

### Known Testing Limitation
Raw filtered `dotnet test --filter` invocations can hang in this project because of the
assembly-loading test topology. Use `./scripts/dev.sh <pattern>` for focused work and
`./scripts/dev.sh --estate` for the whole compiler-service estate.

## Running Tests

### Everything the gate's test steps run
```bash
./scripts/dev.sh --since          # or, for the real backstop:
VSCODE_TESTS=skip ./scripts/test-all.sh --commit
```

### One native project
```bash
./scripts/dev.sh Columnar         # every native project whose directory name matches
./scripts/dev.sh --list           # every slice name
```

#### Expression emission shape census (2026-10-18)
`tests/native/census-emit-shapes` owns runtime contracts for small legal expression shapes that the
columnar emitter must preserve: nested call arguments, mixed numeric types, interpolation-hole
expressions, bitwise operators, external struct arrays, and struct initializer temporaries. Run the
native project alone with `./scripts/dev.sh --no-estate census-emit-shapes`; `--no-estate` matters
because the slice name is a native project, not a compiler-service estate row. The slice's owner facts
remain focused separately with `./scripts/dev.sh --estate AnalyzerLiteralExpressions`,
`./scripts/dev.sh --estate ConstantConversionFacts`,
`./scripts/dev.sh --estate ColumnarScalarLiteralPlanner`,
`./scripts/dev.sh --estate ColumnarCatalogReferenceArrayControls`, and
`./scripts/dev.sh --estate ColumnarInstanceMemberPlanner`, plus
`./scripts/dev.sh --estate ColumnarCodePlanExecutor` for struct-initializer temporary validation.
Unary-minus boundary coverage is owned by `NumericLiteralFacts`, `AnalyzerOperatorExpressions`,
`ColumnarUnaryLiteralPlanner`, and the same native project. Its contracts pin the exact integer
tokens, inferred signed types, runtime minimum values, target-typed `int` assignment, neighboring
values, and `int` versus `long` overload selection. Run those focused rows through
`~/code/nsharplang-wt/bin/mnw-slot build` with the private `NUGET_PACKAGES` directory before the
fresh heavy integration gate.

### The compiler-service estate
```bash
./scripts/dev.sh --estate             # all ~9,200 rows
./scripts/dev.sh --estate Columnar    # only the rows whose name matches
```

### With Detailed Output
```bash
dotnet test -v detailed
```

## Test Examples

### Example 1: Lexer Test
```text
[Fact]
public void TestStringInterpolation()
{
    var source = "$\"Hello {name}\"";
    var lexer = new Lexer(source, "test");
    var tokens = lexer.Tokenize();

    Assert.Single(tokens);
    Assert.Equal(TokenType.StringLiteral, tokens[0].Type);
    Assert.Equal("$\"Hello {name}\"", tokens[0].Value);
}
```

### Example 2: Parser Test
```text
[Fact]
public void TestMatchExpression()
{
    var source = "result := match value { 0 => \"zero\", _ => \"other\" }";
    var tokens = new Lexer(source, "test").Tokenize();
    var parser = new Parser(tokens, "test");
    var ast = parser.ParseCompilationUnit();

    var stmt = ast.Statements[0] as VariableDeclarationStatement;
    var match = stmt.Initializer as MatchExpression;
    Assert.NotNull(match);
    Assert.Equal(2, match.Cases.Count);
}
```

### Example 3: Analyzer Test
```text
[Fact]
public void TestTypeMismatchError()
{
    var source = "let x: int = \"hello\"";
    var tokens = new Lexer(source, "test").Tokenize();
    var ast = new Parser(tokens, "test").ParseCompilationUnit();
    var result = new Analyzer().Analyze(ast, "test", "/");

    Assert.NotEmpty(result.Errors);
    Assert.Contains("Type mismatch", result.Errors[0].Message);
}
```

## Test Coverage

### Features Tested
- ✅ All statement types
- ✅ All expression types
- ✅ All declaration types
- ✅ Type inference
- ✅ Type checking
- ✅ Pattern matching
- ✅ External types
- ✅ Duck interfaces
- ✅ Unions and enums
- ✅ Async/await
- ✅ Iterators
- ✅ Error handling
- ✅ String interpolation
- ✅ Operator overloading
- ✅ Conversion operators
- ✅ Params collections
- ✅ List patterns
- ✅ And much more...

## N# Test Files (.tests.nl)

N# native tests use top-level `test` declarations and `assert` statements:

```
// example.tests.nl
namespace Example

test "adds two values" {
    result := Add(2, 3)
    assert result == 5
}
```

Run with:
```bash
nlc test --project <project-directory>
```

Table-driven tests are live too, and each ROW is an independent test:

```
test "adds" with (a: int, b: int, sum: int) [
    (1, 2, 3),
    (2, 3, 5)
] {
    assert a + b == sum
}
```

N# lowers every row into its own test declaration before emit — the row's values are bound as typed
locals of the declared parameter types — so each row emits its own method and reports under its own
name, `adds (1, 2, 3)`. Row values must be literals (`NL310` otherwise), and a row's value count
must match the parameter count (`NL202` otherwise).

`skip`, `setup` and `teardown` parse and are understood by the editor tooling, but `nlc test` still
refuses a file containing one. **`skip` is a REFUSAL, not a gap**: the capability was measured and
declined, so `AnalyzerDeclarationWalkers.ReportUnsupportedSkipClause` reports `NL323` at the test
declaration and the docs promise nothing — it no longer reaches the emit scan, and the whole-file
`parse.declaration-scan` decline it used to produce is unreachable from a `skip` clause. `setup`
fails earlier still, in the analyser (see the table below). Do not rely on `setup`/`teardown` yet.

**Which runner capability comes next is decided by MEASURED demand, not by the task file's order.**
The close-out contract forbids shipping runner infrastructure with no consumer, so before building
one, sweep the C# test estate for tests that actually need it. The sweep taken at
`tests/native/parser-literal-facts`'s slice, over **2,818 attributed test methods in 279 classes**:

| capability | C# tests that need it | measured runner state (probed against a freshly built tip CLI) |
|---|---|---|
| table-driven cases | shipped, consumed twice | live |
| **skip** | **0 in C#, and 13 rows in N#.** The sweep's finding stands for the C# estate: no `[Fact(Skip=…)]`, no `SkipException`, no `[ConditionalFact]`, no trait filters. The one `Skip=` it found — `DockerFactAttribute`, in the Testcontainers `IntegrationTests` project the gate never ran — is now `tests/native/installed-toolchain-integration/DockerGate.tests.nl`, an N# `FactAttribute` subclass whose constructor sets `Skip`, carried by 13 rows the gate DOES run. The 6 `if (!Directory.Exists(…)) return;` guards that used to live in `ExampleLintTests.cs` — the original finding here — **are gone: that file is deleted and its successor `ExampleProjectCorpus.tests.nl` REQUIRES all nineteen example directories, so an absent corpus now fails instead of silently passing** | **REFUSED BY NAME at the declaration**: `NL323` from `AnalyzerDeclarationWalkers.ReportUnsupportedSkipClause`, with the file, line, column and a suggestion. It used to decline the WHOLE FILE at `parse.declaration-scan` with no code, no line and no reason, taking every passing test in the file with it. **The `skip` CLAUSE still has no consumer and is still refused.** A conditional row is expressed the way the shipped compiler already supports it — a `[Fact]`-derived attribute that sets `Skip`, which xunit honors and `nlc test` reports as `skipped` with the reason in `results[].errorMessage` — never as a runtime emulation inside a test body |
| setup/teardown | 3 classes with a real ctor+`IDisposable` pair, all LSP or Docker fixtures | fails EARLIER than skip, in the **analyser**: a `setup { seed := 7 }` binding is not visible to the test body, so `NL001 Variable 'seed' is declared but never read` |
| **async `Task`** | **134** | **ALREADY SERVED.** A plain `test` body may `await`; an assertion that fails after an await FAILS, and an exception thrown inside awaited work is REPORTED with its message (probe: 3 declarations → 1 passed / 2 failed, each named). Only the `async test "…"` DECLARATION form is missing (`NL101`), and no C# test needs it |
| async `ValueTask` | 0 | same path |
| structured failure JSON | — | already in the envelope: `errorMessage` carries the failure text |
| whole-run timeout | **1 cluster, measured in 020 slice 16** — `tests/ParserErrorTests.cs`'s `Parser_MalformedTableDrivenTest_TerminatesWithErrors` bounded each of its three malformed parses with `Task.Run(...)` + `Wait(TimeSpan.FromSeconds(10))`, so a lost no-progress guard in `ParseTestDeclaration` failed FAST instead of hanging the host. That is a PER-PARSE bound inside a test body, not a per-assembly one | the per-assembly flag exists (`nlc test --timeout <duration>`, "Test timeout per assembly"), but **no in-body bound is expressible in the Compiler Core estate: `Task.Run` declines at `emit.local.initializer`, an inline lambda in its overload set declines at `emit.body`, `System.Diagnostics.Stopwatch` is an unsupported local type, and `Environment.TickCount64` declines at `emit.typed-local.initializer` — all four measured by execution at that slice's tip.** The lambda itself is innocent: bound to an explicit `Func<int>` local it emits and invokes. The three rows migrated with their exact diagnostic censuses; the fail-fast property did not |

**So most of the remaining order is already served or unwanted, and the real remaining work in the
native-runner close-out is MIGRATION, not capability.** Note also that the gate's Step 3a validator
ALREADY accepts skips at `schemaVersion` 1 — it cross-checks `passed + failed + skipped == total` and
`outcome_counts["skipped"] == summary.skipped` — and the runner already maps xUnit's `ITestSkipped`
to a `skipped` outcome with its reason.

### Which native estate a migrated cluster belongs in

Step 3a runs **two** native estates, and they have different capability ceilings. Choose by the
ARGUMENT TYPES the cluster's subject calls take — measured by probe, not assumed:

| the cluster's subject calls take… | estate | why |
|---|---|---|
| `string` / `int` / `bool` / arrays / literals, answering primitives | **`tests/native/<name>/`**, subject reached as a `dll:` dependency, run by the LIVE CLI | tables (`with (…) […]`) are available here, so each row reports as its own test |
| an ENUM member, a CONSTRUCTED object, or anything else the emitter must resolve in the dependency assembly | **`src/NSharpLang.Compiler.Core/<Subject>.tests.nl`**, same assembly, compiled by the PINNED toolset | a dependency-assembly enum member declines at `emit.typed-local.initializer` (and `emit.call.static-member-unmodeled` in argument position), and `new <dependency type>(…)` declines at `emit.local.initializer`; in a table row the enum member is refused earlier still, by `NL310` |
| a subject that lives ABOVE the estate (in `Compiler.dll`), whose values are not primitives | **`tests/native/<name>/`**, subject reached BY REFLECTION through `object` | this is the `tests/native/query-completions` / `completion-engine` / `analyzer-identifier-binding` / `analyzer-event-subscription` route |

**A file can have TWO subjects, and then it splits.** Membership is decided per CLUSTER, not per
file: `tests/AstNodeFinderTests.cs` (slice 23) had a finder subject in the estate and an analyzer
subject above it, `tests/EventSubscriptionTests.cs` (slice 24) had a parser subject in the estate
and an analyzer subject above it, and `tests/ErrorHandlingTests.cs` (slice 25) had the same pair.
All three were split rather than forced whole through the weaker route. **A file with ONE subject
that is too big for the budget splits ACROSS SLICES instead**: `tests/AnalyzerSemanticModelTests.cs`
was 1,361 lines and 51 `[Fact]`s that ALL construct `new Analyzer()`, so its cut was by INSTRUMENT —
the model's query surface in slice 26, the `TypeInfo` source-fact walker and the diagnostics it
drives in slice 27. Its ratchet row SHRANK exact-match at the first cut and flipped to `removed` at
the second, which is the shape a cross-slice split always takes. **Decide membership by
decoding what each method CALLS, never by its name** — slice 25's file has three methods named
`Parser_*` whose only claims are over `AnalysisResult`, and they belong in the native half.
**And a subject the estate CAN reach may still belong in the native half**: slice 25's `Linter` rows
are native, because the one deleted method that drove both owners drove them over ONE fixture and the
pairing is what states the finding — that on one input the analyzer reports and the linter does not.
Each native project carries its OWN reflection plumbing — `SetCompletionObject` / `SetDocQueryObject`
/ `SetEventObject` are the same idiom written per project — so a NEW subject gets a NEW sibling
project named for it rather than a second tenancy in one named for something else. **The converse
holds too, and slice 27 is the case**: the SECOND half of a cross-slice split is the SAME subject, so
it EXTENDS the project the first half created rather than adding a sibling — same fixtures territory,
same entry point, and the existing plumbing already covers it. The native project count does not
grow when a slice takes a second tranche of a subject it already owns.

**A `project:` reference would not change that second row, and 020 slice 23 measured why.** The
decline is in the emitter's TYPE RESOLUTION, not in how the assembly arrives: naming a referenced
assembly's type in a local, an argument or a `new` declines for a C# type in `Compiler.dll`
(`new Analyzer()`), for an N# type in the estate's own compiled assembly
(`ColumnarParserRecovery.ParseFileAst(...)` bound to a `FileParseAst` local, which reports
`emit.local.unsupported-type` naming the type) AND for a `nuget:` type (`new SerializerBuilder()`) —
three routes, one decline. Static entry points whose values are ALL primitives bind by name with no
reflection at all, which is why `tests/native/parser-literal-facts` calls its owner directly.
Separately, `project:` in `project.yml` resolves only through
`ProjectReferenceResolver.ResolveNSharpProjectRoot`, which requires a `project.yml`: a C# `.csproj`
cannot be a project reference at all, and the resolver says so in its own message.

The pinned toolset predates table-driven lowering, so the Compiler Core estate takes plain `test`
declarations with `assert` lines — which is also why its contract count moves by exactly the number
of DECLARATIONS added. Its reported total runs ~22 above a `grep -c '^test "'` census (5,071 vs 5,093
at the `OperatorFacts` slice), so measure the estate with `dotnet test` before and after and diff;
never quote the grep as the contract count.

## Installer package iteration

As of 2026-09-16, the installer package loops read the quoted `NSHARP_PACKAGE_SPECS` array
synchronously, avoiding the reproduced Bash 3.2 async-producer SIGCHLD/pipe-write failure; the
original incident cause remains inferred. The `SetupLocalScripts` probe compares the full argv trace
(runtime first, restore/build, package order, compiler-only PDB flags, spaced dry-run, no `dotnet`
PATH). `nsharp_each_package_spec` remains for `scripts/publish-packages.sh`.

## Validation cadence

Use the narrowest relevant inner loop while editing:

```bash
./scripts/dev.sh <pattern>
./scripts/dev.sh --since
```

Commit a coherent compiler slice after its focused evidence is green. Do not run the full
product gate between every small backend commit.

At integration checkpoints—before push/handoff, after SDK/runtime/build-script/package changes,
after broad shared compiler changes, or when focused evidence is ambiguous—run a fresh
non-VS-Code product gate:

```bash
VSCODE_TESTS=skip ./scripts/test-all.sh --commit
```

Add `SYSTEMS_BENCH=skip` to that line only to save the ~100 s the Step 2c throughput gate costs. Since
2026-09-23 it measures its own reference in the same run and its verdict is load-immune, so a busy
machine is no longer a reason to skip it (section 6).

For Language Server, LSP, extension, or other IDE-affecting work, do not skip VS Code tests:

```bash
./scripts/test-all.sh --commit
./scripts/vscode-visual-scenario.sh rename --hold-seconds 30
```

Use computer-use to find the headed test window from its printed PID and title, then capture a
screenshot that shows the scenario result. The visual runner rebuilds/packages this worktree's
extension and leaves the user's installed VS Code window and profile untouched. `AGENTS.md` is
authoritative for the exact gate boundary.

The product-gate entrypoint runs from an isolated temporary copy of the
repository with separate HOME, temp, NuGet, and npm state. Successful isolated
runs write a content-addressed cache manifest that includes source content,
test arguments, selected environment, tool versions, and platform data; when all
of those inputs still match, follow-up invocations validate the manifest and
return the recorded green result quickly. Plain `./scripts/test-all.sh` may use
that cache for development feedback. Integration and release evidence uses
`--commit` (or `--release`) so cached results are not accepted.

Any number of gates, at any mix of commits, may run on one machine at once. Each run restores
into its OWN `NUGET_PACKAGES` under its temporary root, because a run mutates that folder (its
first restore extracts the seed, Step 4b deletes the NSharpLang packages and later steps restore
the SDK the run just packed under the same version). The stage-0 seed therefore always comes from
the copied tree's `bootstrap/` — verified against its `SHA256SUMS` after the copy — and never from
the user's global cache or another gate. What runs share is the NuGet store at
`<cache root>/nuget-store/v1/<id>/<version>/<sha512 of the .nupkg>/`: nuget.org packages only
(never an NSharpLang identity, never a local-feed package), each published once by a verified
staging copy and a single atomic `rename` whose loser discards its copy, and never modified after.
A run starts from a copy-on-write clone of the entries its dependency key recorded last time
(`dependencies/<key>/nuget-store-index.txt`), about half a second warm; `nlc` reads
`NUGET_PACKAGES` directly, which is why the store is cloned rather than used as a NuGet fallback
folder. `tests/native/gate-script-contracts/NuGetStore.tests.nl` races the shipped store program.

The full isolated run:
1. Runs all unit tests (`dotnet test`)
2. Runs compiler-service `.tests.nl` contracts plus every `.tests.nl` project under
   `examples/` and `tests/`; template-native suites join this gate with their N# lowering owners.
   The gate requires a positive executed-test count and reconciles every native JSON outcome
   before it may cache the step, so empty or internally inconsistent runs are failures.
3. Rebuilds the compiler and SDK
4. Installs the latest SDK to local NuGet feed
5. Tests `dotnet new` template creation
6. Builds ALL example projects with `dotnet build`
7. Validates everything works end-to-end

Do not use a cached gate result as integration-checkpoint evidence.

## Continuous Testing

Tests run on:
- Every commit (CI/CD)
- Before releases
- During development (watch mode)

## Test Quality Standards

1. **One assertion per test** (when possible)
2. **Descriptive test names** (TestFeature_Scenario_ExpectedBehavior)
3. **Arrange-Act-Assert pattern**
4. **No test interdependencies**
5. **Fast focused execution** (keep individual facts small; broad integration suites may be slower)
