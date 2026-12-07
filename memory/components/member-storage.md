# Member storage: when a bare `Name: T` is a property and when it is a field

**Decided 2026-10-15 (issue schneidenbach/nsharplang#197).** The owner chose to make the language
emit auto-properties, not to document fields, because EF Core, System.Text.Json and ASP.NET model
binding all read properties and none of them see a field by default.

User-facing statement: `website/docs/types.md` → "Fields and properties".

## The rule

A bare value member `Name: T` (with or without `= initializer`, with or without `required`) is a
**get/set auto-property** — C#'s `public T Name { get; set; }` — when all of these hold:

1. it is declared in a **reference** `class` or `record` (not `struct`, `record struct`, `ref struct`,
   union case, soa record, newtype, interface);
2. it is an **instance** member;
3. it is not `readonly`, `const` or an `event`;
4. it is **exported**: PascalCase with no visibility word, or written `public`/`protected`/`internal`
   (`private protected` counts; plain `private` does not).

Everything else stays a field. `init Name: T` is always a property (`{ get; init; }`, unchanged). A
primary-constructor parameter declares a member of its own name that follows the same rule, so
`record Person(Name: string)` declares a property and `class Service(logger: ILogger)` a field.

**One owner:** `MemberStorageRules` (`src/NSharpLang.Compiler.Model/MemberStorageRules.nl`). The
analyzer's member model (`NominalTypeInfoFactory.CreateDeclaredMemberInfo` → `Kind = Property`,
`HasSetter`, `IsAutoProperty`), the emitter's field rows (`ColumnarDeclarationPlanner.FieldIsAutoPropertyAt`
→ `ColumnarFieldRows.FieldIsAutoProperty`), the attribute validator, hover, document symbols and the
editor symbol table all ask it. Never re-derive the rule at a call site.

## Why each exclusion

- **Structs stay fields.** A struct is a storage layout first: `[StructLayout]`, P/Invoke, `ldflda`
  through `holder.Inner.X`, and mutating struct methods all need fields. C#'s own precedent
  (`System.Numerics.Vector3`, `ValueTuple`) is public fields. A struct that needs a property writes
  `init` or explicit accessors.
- **Statics stay fields.** `[ThreadStatic]` exists only on fields, `Interlocked.Increment(ref Count)` /
  `Volatile` / `LazyInitializer.EnsureInitialized(ref …)` need an address, and no serializer, ORM or
  binder reads statics.
- **`readonly` / `const` stay fields.** Both are CLR field words (`initonly`, literal); the author
  spelled a storage modifier.
- **camelCase / `private` stay fields.** That is the type's own storage — C#'s `private int _stock;`
  behind a full property, as in the types.md `Product` example.
- **Union payloads stay fields.** A case is a pattern-matched value whose payload the case constructor
  sets; the documented CLR shape is fields. (Revisit only as its own decision.)
- **Compiler-synthesized fields** (closure displays, state machines, event backing fields) are not
  `ColumnarStructInput` field rows and never reach the rule.

## Emission shape (`ColumnarAutoPropertyEmitter`)

C#'s rows: `<Name>k__BackingField` with `[CompilerGenerated]` and `[DebuggerBrowsable(Never)]`,
`get_Name`/`set_Name` with `[CompilerGenerated]`, a `PropertyInfo` row carrying nullability, tuple
names and the member's attributes. One deliberate difference: a get/set property's backing field is
**`assembly`**, not `private`, and it is registered in `ColumnarStructDef.Fields` under the
**member's own name** (the property fact is in `SettableAutoProperties`, never also in `Properties` —
`ColumnarInstanceMemberPlanner` refuses a name declared twice). So every in-assembly body — field
initializers and primary-constructor stores that run before the base constructor (where a setter
call would be unverifiable), methods, closures on `Program`, object initializers, `with`, record
equality, `+=`, `++` — keeps emitting `ldfld`/`stfld` on the storage, which is also the perf answer
(no accessor call in Debug/tier-0). Only other assemblies go through the accessors. The `init` shape
keeps C#'s `private` backing field registered under `<Name>k__BackingField`.

## Semantics that change because a property is a value

- `ref`/`out` of an auto-property (bare `Count`, `this.Count`, `obj.Count`) is refused:
  `'Count' is a property, so it has no storage to pass as the 'ref' argument` (NL103, with a repair
  naming camelCase/`private`/`static` storage). `AnalyzerWriteTargets.NamesCurrentTypeProperty` covers
  bare names, which previously were always "addressable".
- NL322 applies to writes through a struct-typed auto-property (`holder.Pos.X = 1`), as C#'s CS1612.
- A mutating call on a struct-typed auto-property (`holder.Counter.Bump()`) mutates a **copy**, in
  this assembly as in any other: `ColumnarAutoPropertyEmitter.IsBackingField` makes the storage
  non-addressable in `ColumnarBoundIdentifierPlanner.TryGetReceiverType` and
  `ColumnarInstanceMemberPlanner.TryAppendAddressableValueReceiver`.
- `virtual`/`abstract`/`override` make an auto-property a SLOT, and then in-assembly code may no
  longer read the storage — see "Dispatched auto-properties" below.

## Dispatched auto-properties (`virtual` / `abstract` / `override` / `sealed override`)

**Added 2026-10-16** for EF Core lazy-loading proxies, which subclass entities at run time and require
virtual navigations. C#'s shapes: `public virtual|abstract|override|sealed override T Name { get; set; }`.

- **Analyzer** (`AnalyzerTypeDeclarations.ValidateFieldInheritanceModifiers`): the words are accepted
  exactly when `MemberStorageRules` makes the member an auto-property and it is not `init` (an init
  property's in-type writes store the field, which an override could not intercept — refused, a
  possible later feature). Every field shape gets its own NL311 sentence (`ReportFieldWithNoSlot`).
  `abstract` needs an abstract class and no initializer; a record class may declare `virtual` (its
  CLR type is unsealed, so proxies can override) but not `abstract`; `override` needs a base property
  with a setter (`ClassifyOverridePropertySetter`, C#'s CS0546); `sealed` needs `override`. A bare
  auto-property counts as a property for NL324 (`CollectDeclaredMemberNames`).
- **Emitter** (`ColumnarAutoPropertyEmitter.Define`, inheritance kind 1–4): the storage is C#'s
  `private` field registered ONLY under `<Name>k__BackingField` (plus `AutoPropertyBackingFields`),
  and the member is in `Properties` like a written property — never in `Fields` under its name. So
  every in-assembly read, write, `+=`, `++` (`TryEmitCurrentInstancePropertyStep`), closure
  (`BodyReferencesEnclosingChain` now counts properties), object initializer and `with`
  (`ColumnarRecordWithPlan.Setters`) goes through `callvirt`. The ONE direct store is the member's
  own initializer in the synthesized initializer body (`TryFindOwnAutoPropertyBackingField`), which
  runs before the base constructor, as C#'s does. Record equality compares the backing field. An
  abstract property has no field. `override` proves its base slot first
  (`ColumnarPropertyOverrideMatch`: getter AND setter virtual, not final, same type) and adopts the
  slot's accessibility when no word is written; the shadowing pass (`IsOverridingPropertySlot`) and
  the member planner (`ReusesSlot`) treat an override as the same member, not a shadow.
- `sealed` reaches the emitter as field-word bit 14 (`FieldSealedFlags`).

Known gap, separate from this: a WRITTEN-accessor property (`virtual X: T => …`, `{ get … set … }`)
ignores `virtual`/`override` in emission — its accessors are emitted non-virtual — so such an
override does not dispatch. The column `ColumnarPropertyInput` carries no modifier flags.

## Emitter support added alongside

Because cross-assembly consumers of an N# library now reach these members through accessors:
compound assignment and `++`/`--` on reflected properties and on source explicit properties
(`TryEmitPropertyReadModifyWrite`), and `Count += n` / `this.Count += n` on the current instance
(`TryEmitCurrentInstanceCompound`, which also closed a pre-existing gap for plain fields).

## Mutating struct calls through storage (#295)

A struct method's receiver is passed by ADDRESS whenever it is a variable, the C# rule. Both
owners agree:

- Plan: `ColumnarDirectCallPlanner.AppendExplicitReceiver` asks
  `ColumnarInstanceMemberPlanner.TryAppendValueStorageAddress`, which walks a local/param
  (`ldloca`/`ldarga`), a bare or qualified static (`ldsflda`) -- a static of a CONSTRUCTED source
  generic class too (`G<int>.shared`, rebound through
  `ColumnarExternalStaticMemberPlanner.TryFindConstructedSourceGenericStaticField`), an sz-array
  element (`ldelema`, the `ColumnarCodePlanContract.Ldelema()` row the executor validates against
  the exact element type; a from-end `System.Index` is resolved first by
  `ColumnarRangeIndexPlanner.AppendArrayIndexOffset`, the same offset an element read takes) and
  instance field hops (`ldflda`, or the object reference for a class owner). On failure it rolls
  back to its checkpoint and the old copy-receiver path runs.
- A `T[]` element receiver of a type-parameter call (`xs[0].Bump()` with `T : IBump`) is emitted by
  `ColumnarIlEmitter.TryEmitGenericParameterElementStorageCall` as Roslyn does:
  `readonly. ldelema !!T` then `constrained. !!T callvirt`.
- IL emitter: `TryGetAddressableTargetType`/`EmitAddressOfByRefTarget` cover bare statics
  (`TryFindBareStaticStorageField`), array elements and member chains; `TryResolveMemberWriteChain`
  accepts a bare static ROOT (`RootElementAddress` on an identifier root means `ldsflda`).
- Those emitter arms decide addressability BEFORE emitting, from preflight types, and preflight
  cannot type every index or array expression (`arr[i++]`, `arr[match m { ... }]`,
  `(t ? a : b)[0]`). For a call receiver `obj[index]` that preflight leaves untyped,
  `TryEmitBclMethodCall` decides by EMITTING instead (`IsElementReceiverAddressedByEmission`): the
  indexed value, then `EmitIndexedElement(..., elementAddress: true)` -- the shared element read of
  the IndexAccess arm -- which leaves `ldelema` for a value-type sz-array element and the element
  value for anything else (a list, a dictionary, a string). It must never fall back to the copy for
  an sz-array element: that was the silent miscompile.
- A call on a readonly value-type field uses a defensive copy. A reference read from a readonly
  field still points to the original object, including when the reference is nested in a readonly
  struct. Bare statics follow the same rule as qualified statics. Call results, `List<T>` indexers
  and properties yield values, so calls on the structs they return also use a copy.
- Known gap (pre-existing, baseline identical): a bare or `this.`-qualified readonly field of the
  CURRENT instance in an ordinary method (`s.Bump()` inside the declaring class) is still addressed;
  the fragment bindings do not know whether the body is a constructor, which is where that address
  is legal.

Tests: `tests/native/member-write-receivers/MutatingReceivers.tests.nl`,
`ColumnarCodePlanElementAddress.tests.nl`.

## Captured structs changed in place (#296)

A lambda snapshots a capture by value unless something writes it. A struct is also written by a call
on it or a member write through it, so `ColumnarClosureBindingPlanner.ComputeValueMutationLiftCandidates`
nominates captured names that are call receivers (`IsNameCallReceiver`) or structurally written; the
emitter lifts them into `StrongBox<T>` only when the declared type is an in-place-mutable struct
(`ShouldLiftCapture` / `IsInPlaceMutableValueType`: not a class, primitive, enum or generic parameter).
Source structs are liftable (`IsLiftableValueType` no longer refuses type builders), closed source
generics (`P<string>`, a `TypeBuilderInstantiation`) included: every type question on the lift path
goes through the builder-safe facts (`RuntimeTypeShapeFacts.IsEnumType`), because `Type.IsEnum`
throws on an instantiation. A store into a box (`p = ...` on either side of the lambda) takes the
same value seam a local store does (`TryEmitAssignableValue`), so a fresh `Box<string>`
instantiation object, a struct into its nullable and an `int` into a `long` box all store. Calls address the
box's `Value` (`ColumnarBoundIdentifierPlanner.TryAppendCapturedValueAddress`; the emitter's
`EmitAddressOfByRefTarget`), and member writes take a captured root in `TryResolveMemberWriteChain`.
An unlifted struct that a call changes still declines at capture rather than snapshot.
Known decline (pre-existing): a lambda that both captures a lifted local and calls a struct method on
a field of `this`. Tests: `tests/native/census-closures/MutatedStructCaptures.tests.nl`,
`ColumnarClosureValueMutation.tests.nl`.

## Attribute placement

N# has no `[field:]`/`[property:]` prefix, so `[AttributeUsage]` decides
(`ColumnarSourceAttributeQueue.QueueAutoProperty`, `AnalyzerAttributeUsageFacts.AutoPropertyDeclarationTargets`):
property when allowed, else the backing field (e.g. `[NonSerialized]`). A positional parameter:
parameter when allowed, else property, else backing field.

## Self-hosting note

The compiler's own assemblies are built by the pinned stage-0 seed, so their own PascalCase members
stay fields until the next reseed. On reseed expect: AST-JSON key order (sorted by metadata token)
and incremental-build stamps to change once, and any C# consumer of the self-compiled assemblies to
see properties. Build every C# consumer (`Cli`, `Build.Tasks`, `LanguageServer`, `Playground`)
against the new seed before believing it.

Tests: `tests/native/auto-properties` (rule, metadata, STJ, EF Core `DbSet` population, copy
semantics, compound/step; `VirtualAutoProperties.tests.nl`: dispatch and real EF Core lazy-loading
proxies), `ColumnarSourceAttributeEmission.tests.nl` (row-for-row shape),
`census-source-attributes` (attribute routing).
