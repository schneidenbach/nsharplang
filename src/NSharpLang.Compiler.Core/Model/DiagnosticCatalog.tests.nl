namespace NSharpLang.Compiler

import System
import System.Collections.Generic

// CONTRACTS FOR THE DIAGNOSTIC CATALOG (020 slice 8).
//
// These came out of `tests/LinterTests.cs`, which is deleted. That file was the catalog's ONLY
// assertion layer anywhere in the repo, and it SAMPLED it: one syntax row (NL109), three lint rows
// (NL001 / NL006 / NL010), the five performance rows, one duplicate census and one `NLM` sweep —
// nine of the 99 descriptors, and only two of the four BUILDERS that produce them.
//
// THE SAMPLE IS REPLACED BY THE CROSS. Every descriptor the catalog publishes is walked, and the
// builders are asserted as a PARTITION: 109 compiler + 10 linter, no row belonging to two builders
// and no row belonging to none. A rule added to `AddLinterRuleDescriptors` and forgotten in the
// partition guard now FAILS a contract instead of passing unnoticed — which is the property the
// deleted file's duplicate census could not have, because a census only sees the rows that are
// already there.
//
// THE PERFORMANCE AND AOT BUILDERS ARE GONE, AND THEIR ABSENCE IS PINNED. `NL950`-`NL954` and
// `NL960`-`NL963` were published for years with no producer anywhere in the compiler; the systems
// analyzer enforces those rules for real, as `NSYS010`/`NSYS020`/`NSYS030`/`NSYS040`/`NSYS060`.
// Both category counts are asserted at ZERO here so a row cannot creep back without a producer.
//
// AND `DocsUrlFor` NOW HAS ONE ARM. The four AOT descriptors were the only rows that ever carried
// a stored `DocsUrl`; with them retired, no descriptor stores one, so the stored-URL branch was
// deleted rather than left as an unreachable line. What is asserted is that EVERY published code -
// compiler and lint alike - answers from `DiagnosticDocs`.
func DctAllDescriptors(): List<DiagnosticDescriptor> {
    descriptors := new List<DiagnosticDescriptor>()
    for descriptorValue in DiagnosticCatalog.Descriptors {
        descriptor := descriptorValue as DiagnosticDescriptor
        if descriptor != null {
            descriptors.Add(descriptor)
        }
    }

    return descriptors
}

func DctLinterOnly(): List<DiagnosticDescriptor> {
    descriptors := new List<DiagnosticDescriptor>()
    for descriptorValue in DiagnosticCatalog.LinterDescriptors {
        descriptor := descriptorValue as DiagnosticDescriptor
        if descriptor != null {
            descriptors.Add(descriptor)
        }
    }

    return descriptors
}

func DctFind(code: string): DiagnosticDescriptor? {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    if DiagnosticCatalog.TryGetDescriptor(code, out descriptor) {
        return descriptor
    }

    return null
}

func DctCodes(): List<string> {
    codes := new List<string>()
    for descriptor in DctAllDescriptors() {
        codes.Add(descriptor.Code)
    }

    return codes
}

func DctCountBySource(source: DiagnosticSource): int {
    total := 0
    for descriptor in DctAllDescriptors() {
        if descriptor.Source == source {
            total = total + 1
        }
    }

    return total
}

func DctCountByCategory(category: DiagnosticCategory): int {
    total := 0
    for descriptor in DctAllDescriptors() {
        if descriptor.Category == category {
            total = total + 1
        }
    }

    return total
}

func DctLinterRuleCodes(): List<string> {
    codes := new List<string>()
    codes.Add("NL001")
    codes.Add("NL002")
    codes.Add("NL003")
    codes.Add("NL004")
    codes.Add("NL006")
    codes.Add("NL010")
    codes.Add("NL011")
    codes.Add("NL012")
    codes.Add("NL016")
    codes.Add("NL020")
    return codes
}

func DctIsDigits(value: string): bool {
    if value.Length == 0 {
        return false
    }

    i := 0
    while i < value.Length {
        if !char.IsDigit(value[i]) {
            return false
        }

        i = i + 1
    }

    return true
}

// ── the row the deleted file opened on ────────────────────────────────────────────────────────

test "NL109 is a build-blocking compiler SYNTAX error" {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    assert DiagnosticCatalog.TryGetDescriptor("NL109", out descriptor)
    assert descriptor.Source == DiagnosticSource.Compiler
    assert descriptor.Category == DiagnosticCategory.Syntax
    assert descriptor.DefaultSeverity == DiagnosticSeverity.Error
    assert descriptor.BlocksBuildByDefault
    // The title comes from the enum member name through `ToTitle`, which is the only place the
    // catalog turns an identifier into prose. The C# never looked at it.
    assert descriptor.Title == "Reserved Keyword As Name"
}

test "NL352 is a build-blocking compiler diagnostic for await in catch filters" {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    assert DiagnosticCatalog.TryGetDescriptor("NL352", out descriptor)
    assert descriptor.Source == DiagnosticSource.Compiler
    assert descriptor.Category == DiagnosticCategory.Semantic
    assert descriptor.DefaultSeverity == DiagnosticSeverity.Error
    assert descriptor.BlocksBuildByDefault
}

test "NL353 is a build-blocking semantic diagnostic for await outside async" {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    assert DiagnosticCatalog.TryGetDescriptor("NL353", out descriptor)
    assert descriptor.Source == DiagnosticSource.Compiler
    assert descriptor.Category == DiagnosticCategory.Semantic
    assert descriptor.DefaultSeverity == DiagnosticSeverity.Error
    assert descriptor.BlocksBuildByDefault
}

test "NL355 is a build-blocking semantic diagnostic for a by-reference parameter on a state machine" {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    assert DiagnosticCatalog.TryGetDescriptor("NL355", out descriptor)
    assert descriptor.Source == DiagnosticSource.Compiler
    assert descriptor.Category == DiagnosticCategory.Semantic
    assert descriptor.DefaultSeverity == DiagnosticSeverity.Error
    assert descriptor.BlocksBuildByDefault
}

test "NL908 is a non-blocking function warning for ref applied to an in parameter" {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    assert DiagnosticCatalog.TryGetDescriptor("NL908", out descriptor)
    assert descriptor.Source == DiagnosticSource.Compiler
    assert descriptor.Category == DiagnosticCategory.Function
    assert descriptor.DefaultSeverity == DiagnosticSeverity.Warning
    assert !descriptor.BlocksBuildByDefault
}

test "NL354 is a NON-blocking compiler warning, as C#'s CS0114 is" {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    assert DiagnosticCatalog.TryGetDescriptor("NL354", out descriptor)
    assert descriptor.Source == DiagnosticSource.Compiler
    assert descriptor.Category == DiagnosticCategory.Semantic
    assert descriptor.DefaultSeverity == DiagnosticSeverity.Warning
    assert !descriptor.BlocksBuildByDefault
    assert descriptor.Title == "Hides Inherited Member"
}

test "NL416 is a build-blocking compiler FUNCTION error for an entry point the runtime refuses" {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    assert DiagnosticCatalog.TryGetDescriptor("NL416", out descriptor)
    assert descriptor.Source == DiagnosticSource.Compiler
    assert descriptor.Category == DiagnosticCategory.Function
    assert descriptor.DefaultSeverity == DiagnosticSeverity.Error
    assert descriptor.BlocksBuildByDefault
    assert descriptor.Title == "Invalid Entry Point"
}

// ── the docs URL, on BOTH its arms ────────────────────────────────────────────────────────────

test "DocsUrlFor SYNTHESIZES a public docs URL, and it is the ONLY thing it does" {
    assert DiagnosticCatalog.DocsUrlFor("NL9999") == "https://schneidenbach.github.io/nsharplang/docs/errors/NL9999"
    // The synthesis is not reserved for codes outside the catalog: every compiler and lint row is
    // registered WITHOUT a DocsUrl, so they take the same one arm.
    assert DiagnosticCatalog.DocsUrlFor("NL001") == "https://schneidenbach.github.io/nsharplang/docs/errors/NL001"
    assert DiagnosticCatalog.DocsUrlFor("NL109") == "https://schneidenbach.github.io/nsharplang/docs/errors/NL109"
    assert DiagnosticCatalog.DocsUrlFor("NL903") == "https://schneidenbach.github.io/nsharplang/docs/errors/NL903"
}

test "NO descriptor stores a docs URL, so the deleted stored-URL arm cannot come back unnoticed" {
    stored := 0
    for descriptor in DctAllDescriptors() {
        if descriptor.DocsUrl != null {
            stored = stored + 1
        }

        assert DiagnosticCatalog.DocsUrlFor(descriptor.Code) == DiagnosticDocs.UrlFor(descriptor.Code)
    }

    assert stored == 0
}

// ── the whole catalog, as a partition ─────────────────────────────────────────────────────────

test "EVERY code is distinct, and the catalog is exactly its two builders" {
    codes := DctCodes()
    // 123 active diagnostics include NL354 for hidden virtual members, NL355 for by-reference or
    // ref-like parameters on a `func*`, `async func*` or `async func`, and NL416 for invalid entry points.
    // NL111 (an expression nested past what the toolchain reads), NL413 (a member that
    // must be called or passed as a delegate), NL414 (a call two overloads match equally well), NL415
    // (a type named bare before `(`, where N# wants `new`), NL328
    // (a field initializer reaching the instance), NL329 (a struct field initializer with no
    // constructor to run in), NL330 (a loop variable annotated with a type its elements cannot become),
    // NL331 (a local function reading the enclosing function's `ref`, `out` or `in` parameter), NL332
    // (a `yield` inside a protected region that cannot resume), NL333 (a `using` resource with no way
    // to be released), NL334 (an `async` lambda whose target delegate returns no task to wrap its value
    // in), NL335 (its mirror — a lambda whose target DOES return a task and whose body is missing the
    // keyword), NL336 (a bare `throw` with no `catch` handler to re-throw from), NL337 (an event a
    // source type declared, touched from outside that type), NL338 (an event over a type that is not a
    // delegate), NL339 (one type name declared in two files of one namespace), NL340 (a `throw` written as a
    // value where nothing can say what the expression is worth), NL341 (a direct call to the runtime's
    // finalizer slot), NL342 (a write to an interface's value
    // member, which is a read slot), NL343 (a write to an init-only member after creation), NL344 (a
    // creation that omits a required member), NL345-NL349 (the five explicit-interface-implementation
    // reports: an interface the type does not implement, a member the interface does not declare, one
    // slot claimed twice, a modifier word on a member that has no accessibility to state, and a
    // generic interface named without the arguments the implements list writes), NL933 (an attribute
    // outside its AttributeUsage targets), NL934 (an attribute repeated without AllowMultiple) and
    // NL935 (an attribute at a position N# has none — a target prefix) and NL936 (a project with no
    // non-test source file to build).
    if codes.Count != 123 {
        throw new InvalidOperationException("Expected 123 catalog codes, found " + codes.Count.ToString())
    }

    duplicates := 0
    outer := 0
    while outer < codes.Count {
        inner := outer + 1
        while inner < codes.Count {
            if codes[outer] == codes[inner] {
                duplicates = duplicates + 1
            }

            inner = inner + 1
        }

        outer = outer + 1
    }

    assert duplicates == 0

    // The builders, counted where they are OBSERVABLE: the linter rows are the ones sourced to the
    // linter, the rest are the compiler's. 113 + 10 = 123, so nothing is uncounted or double-counted.
    //
    // The performance and AOT categories are asserted at ZERO, not omitted. A row in either one is
    // a row for a rule this compiler does not produce - that is exactly how NL950-954 and NL960-963
    // survived for years - so the partition refuses one until a producer exists.
    linterRows := DctCountBySource(DiagnosticSource.Linter)
    performanceRows := DctCountByCategory(DiagnosticCategory.Performance)
    aotRows := DctCountByCategory(DiagnosticCategory.Aot)
    compilerRows := DctCountBySource(DiagnosticSource.Compiler)
    if linterRows != 10 || performanceRows != 0 || aotRows != 0 || compilerRows != 113 || compilerRows + linterRows != codes.Count {
        throw new InvalidOperationException("Catalog ownership counts were compiler=" + compilerRows.ToString() + ", linter=" + linterRows.ToString() + ", performance=" + performanceRows.ToString() + ", aot=" + aotRows.ToString() + ", total=" + codes.Count.ToString())
    }
}

test "EVERY code is well formed: 'NL' and at least three digits, and never a migration code" {
    for code in DctCodes() {
        assert code.StartsWith("NL", StringComparison.Ordinal)
        assert !code.StartsWith("NLM", StringComparison.Ordinal)
        assert code.Length >= 5
        assert DctIsDigits(code.Substring(2))
    }
}

test "EVERY descriptor carries a title, and TryGetDescriptor finds every one of them" {
    for descriptor in DctAllDescriptors() {
        assert !String.IsNullOrWhiteSpace(descriptor.Title)
        found := DctFind(descriptor.Code)
        assert found != null
        if found != null {
            assert found.Code == descriptor.Code
            assert found.Title == descriptor.Title
            assert found.DefaultSeverity == descriptor.DefaultSeverity
        }
    }
}

test "LinterDescriptors is EXACTLY the linter-sourced subset of Descriptors" {
    linterDescriptors := DctLinterOnly()
    assert linterDescriptors.Count == 10

    for descriptor in linterDescriptors {
        assert descriptor.Source == DiagnosticSource.Linter
    }

    // …and nothing sourced to the linter is missing from it.
    seen := 0
    for descriptor in DctAllDescriptors() {
        if descriptor.Source == DiagnosticSource.Linter {
            matched := false
            for linterDescriptor in linterDescriptors {
                if linterDescriptor.Code == descriptor.Code {
                    matched = true
                }
            }

            assert matched
            seen = seen + 1
        }
    }

    assert seen == linterDescriptors.Count
}

// ── the lint rules, crossed where the C# sampled three ────────────────────────────────────────

test "ALL TEN lint rules are build-blocking errors sourced to the linter" {
    codes := DctLinterRuleCodes()
    assert codes.Count == 10

    for code in codes {
        descriptor := DctFind(code)
        assert descriptor != null
        if descriptor != null {
            assert descriptor.Source == DiagnosticSource.Linter
            assert descriptor.DefaultSeverity == DiagnosticSeverity.Error
            assert descriptor.BlocksBuildByDefault
            assert descriptor.IsConfigurable
            assert !String.IsNullOrWhiteSpace(descriptor.Title)
            assert DiagnosticCatalog.GetDefaultSeverity(code) == DiagnosticSeverity.Error
        }
    }
}

test "each lint rule's TITLE and CATEGORY are the ones the catalog publishes" {
    titles := new List<string>()
    titles.Add("Unused variable")
    titles.Add("Missing import")
    titles.Add("Unnecessary null check")
    titles.Add("Async without await")
    titles.Add("Unreachable code")
    titles.Add("Unused import")
    titles.Add("Empty catch")
    titles.Add("Unused parameter")
    titles.Add("Redundant null check")
    titles.Add("Shadowed variable")

    codes := DctLinterRuleCodes()
    i := 0
    while i < codes.Count {
        descriptor := DctFind(codes[i])
        assert descriptor != null
        if descriptor != null {
            assert descriptor.Title == titles[i]
        }

        i = i + 1
    }

    // NL002 and NL010 are the import rules; NL006 is semantic; the other seven are hygiene.
    importDescriptor := DctFind("NL002")
    unusedImportDescriptor := DctFind("NL010")
    unreachableDescriptor := DctFind("NL006")
    unusedVariableDescriptor := DctFind("NL001")
    assert importDescriptor != null
    assert unusedImportDescriptor != null
    assert unreachableDescriptor != null
    assert unusedVariableDescriptor != null
    if importDescriptor != null {
        assert importDescriptor.Category == DiagnosticCategory.Import
    }

    if unusedImportDescriptor != null {
        assert unusedImportDescriptor.Category == DiagnosticCategory.Import
    }

    if unreachableDescriptor != null {
        assert unreachableDescriptor.Category == DiagnosticCategory.Semantic
    }

    if unusedVariableDescriptor != null {
        assert unusedVariableDescriptor.Category == DiagnosticCategory.Hygiene
    }
}

// ── the misses ────────────────────────────────────────────────────────────────────────────────

test "an UNKNOWN code is not found, and the out parameter is left EMPTY rather than stale" {
    descriptor := DiagnosticCatalog.EmptyDescriptor()
    assert DiagnosticCatalog.TryGetDescriptor("NL001", out descriptor)
    assert descriptor.Code == "NL001"

    // The same variable, asked again for a code that does not exist: it must be overwritten with
    // the empty descriptor and not left holding NL001.
    assert !DiagnosticCatalog.TryGetDescriptor("NL9999", out descriptor)
    assert descriptor.Code == ""
    assert descriptor.Title == ""

    assert DiagnosticCatalog.GetDefaultSeverity("NL9999") == DiagnosticSeverity.Warning
    assert DiagnosticCatalog.GetDefaultSeverity("NL9999", DiagnosticSeverity.Error) == DiagnosticSeverity.Error
    // A code that IS in the catalog ignores the fallback.
    assert DiagnosticCatalog.GetDefaultSeverity("NL001", DiagnosticSeverity.Info) == DiagnosticSeverity.Error
}
