namespace NSharpLang.ScalingAndSoundnessGuards.Tests

// ADVERSARIAL MUST-REJECT TYPE-SYSTEM, CONTROL-FLOW & SYSTEMS N# SOUNDNESS SUITE (#505).
//
// Drives `Analyzer` (and `SystemsAnalyzer` in `profile: systems, mode: strict`) directly in-process
// over invalid programs that `nlc check` MUST reject with a semantic or NSYS error diagnostic
// (zero reliance on NL103 from the emitter!).
//
// Every fixture MUST parse with ZERO syntax errors (`ParseErrorSummary == ""`), proving that any
// rejection comes from semantic/systems analysis rather than a syntax typo.
//
// Exact-match debt ratcheting:
// - Active GREEN rows (`knownDebt == ""`) MUST produce >= 1 semantic/NSYS error.
// - Ratcheted debt rows (`knownDebt != ""`) MUST currently be accepted (0 semantic/NSYS errors).
//   The instant a fix lands on `main`, the corresponding row fails and tells the author to promote
//   it to an active GREEN guard (`knownDebt = ""`).

func AssertSemanticMustReject(label: string, source: string, knownDebt: string) {
    outcome := GuardAnalyzeSemantic(source)
    assert outcome.ParseErrorSummary == "", label + " had parse errors (fix fixture syntax!): " + outcome.ParseErrorSummary
    if knownDebt == "" {
        assert outcome.ErrorCount > 0, label + " MUST be rejected by Analyzer, but produced 0 errors."
        return
    }

    assert outcome.ErrorCount == 0, label + " (" + knownDebt + ") is now rejected (" + outcome.DiagnosticSummary + ")! Promote to green by clearing knownDebt."
}

func AssertSystemsMustReject(label: string, source: string, stackBudgetBytes: int, allowHotSidecars: bool, sidecarJson: string?, knownDebt: string) {
    outcome := GuardAnalyzeSystems(source, stackBudgetBytes, allowHotSidecars, sidecarJson)
    assert outcome.ParseErrorSummary == "", label + " had parse errors (fix fixture syntax!): " + outcome.ParseErrorSummary
    if knownDebt == "" {
        assert outcome.ErrorCount > 0, label + " MUST be rejected by Analyzer/SystemsAnalyzer, but produced 0 errors."
        return
    }

    assert outcome.ErrorCount == 0, label + " (" + knownDebt + ") is now rejected (" + outcome.DiagnosticSummary + ")! Promote to green by clearing knownDebt."
}

// ─── ACTIVE GREEN MUST-REJECT BASELINES ────────────────────────────────────────────────────────

test "soundness [green]: string assigned to int is rejected" {
    AssertSemanticMustReject("basic-int-string", "func F() {\n    x: int = \"str\"\n}\n", "")
}

test "soundness [green]: unassigned local read is rejected (NL304)" {
    AssertSemanticMustReject("basic-unassigned-local", "func F(): int {\n    let x: int\n    return x\n}\n", "")
}

test "soundness [green]: missing return path is rejected (NL305)" {
    AssertSemanticMustReject("basic-missing-return", "func F(c: bool): int {\n    if c {\n        return 1\n    }\n}\n", "")
}

test "soundness [green]: [hot] direct new List<int>() is rejected (NSYS010)" {
    AssertSystemsMustReject("basic-hot-alloc", "import System.Collections.Generic\n[hot]\nfunc F(): int {\n    xs := new List<int>()\n    return xs.Count\n}\n", 0, false, null, "")
}

test "soundness [green]: stackalloc direct var escape is rejected (NSYS080)" {
    AssertSystemsMustReject("basic-stackalloc-escape", "import System\nfunc F(): Span<byte> {\n    buf := stackalloc byte[16]\n    return buf\n}\n", 0, false, null, "")
}

test "soundness [green]: basic null dereference is rejected (NL905)" {
    AssertSemanticMustReject("basic-null-deref", "func F(s: string?): int {\n    return s.Length\n}\n", "")
}

// ─── TYPE-SYSTEM ADVERSARIAL CASES (#487) ──────────────────────────────────────────────────────

test "soundness [green] (#487): T[] assigned to List<int>" {
    AssertSemanticMustReject("array-to-list", "import System.Collections.Generic\nfunc F() {\n    a: int[] = [1, 2]\n    b: List<int> = a\n}\n", "")
}

test "soundness [green] (#487): T[] assigned to HashSet<object>" {
    AssertSemanticMustReject("array-to-hashset", "import System.Collections.Generic\nfunc F() {\n    a: string[] = [\"x\"]\n    b: HashSet<object> = a\n}\n", "")
}

test "soundness [green] (#487): new Point(\"not an int\") mismatched constructor argument" {
    AssertSemanticMustReject("ctor-arg-mismatch", "class Point {\n    X: int\n    constructor(x: int) {\n        X = x\n    }\n}\nfunc F() {\n    p := new Point(\"not an int\")\n}\n", "")
}

test "soundness [green] (#487): target-typed s: Shape = new() on abstract class" {
    AssertSemanticMustReject("target-typed-abstract-new", "abstract class Shape {\n    abstract func Area(): int\n}\nfunc F() {\n    s: Shape = new()\n}\n", "")
}

test "soundness [green] (#487): target-typed b: Box<string> = new() without parameterless constructor" {
    AssertSemanticMustReject("target-typed-missing-ctor", "class Box<T> {\n    Value: T\n    constructor(v: T) {\n        Value = v\n    }\n}\nfunc F() {\n    b: Box<string> = new()\n}\n", "")
}

test "soundness [green] (#487): (string?, int) assigned to (string, int)" {
    AssertSemanticMustReject("nullable-tuple-element", "func F(p: (string?, int)): (string, int) {\n    q: (string, int) = p\n    return q\n}\n", "")
}

test "soundness [#487]: StringBuilder? assigned to StringBuilder" {
    AssertSemanticMustReject("nullable-stringbuilder-assign", "import System.Text\nfunc F(sb: StringBuilder?): StringBuilder {\n    outSb: StringBuilder = sb\n    return outSb\n}\n", "#487")
}

test "soundness [#487]: string? assigned to object" {
    AssertSemanticMustReject("nullable-string-to-object", "func F(s: string?): object {\n    o: object = s\n    return o\n}\n", "#487")
}

test "soundness [#487]: where T : struct passed to where U : class" {
    AssertSemanticMustReject("struct-to-class-constraint", "func NeedClass<U>(x: U) where U : class {\n}\nfunc Caller<T>(x: T) where T : struct {\n    NeedClass<T>(x)\n}\n", "#487")
}

test "soundness [#487]: where T : struct assigned null" {
    AssertSemanticMustReject("struct-constraint-null", "func F<T>(): T where T : struct {\n    x: T = null\n    return x\n}\n", "#487")
}

test "soundness [green] (#487): Enum.Parse<string>(\"A\") violates struct/enum constraint" {
    AssertSemanticMustReject("enum-parse-string", "import System\nfunc F(): string {\n    return Enum.Parse<string>(\"A\")\n}\n", "")
}

test "soundness [green] (#487): params xs: ReadOnlySpan<int> called with \"wrong\"" {
    AssertSemanticMustReject("params-span-wrong-arg", "import System\nfunc Sum(params xs: ReadOnlySpan<int>): int {\n    return xs.Length\n}\nfunc F(): int {\n    return Sum(\"wrong\")\n}\n", "")
}

// ─── CONTROL-FLOW & DEFINITE-ASSIGNMENT ADVERSARIAL CASES (#489) ───────────────────────────────

test "soundness [green] (#489): switch with break skips unassigned local check (NL304)" {
    AssertSemanticMustReject("switch-break-nl304", "func F(flag: bool, k: int): int {\n    let x: int\n    while flag {\n        switch k {\n            case 1 => {\n                x = 1\n                break\n            }\n            default => {\n                break\n            }\n        }\n        return x\n    }\n    return 0\n}\n", "")
}

test "soundness [green] (#489): switch with break skips out parameter assignment check" {
    AssertSemanticMustReject("switch-break-out-param", "func F(flag: bool, k: int, out x: int) {\n    while flag {\n        switch k {\n            case 1 => {\n                x = 1\n                break\n            }\n            default => {\n                break\n            }\n        }\n        return\n    }\n    x = 0\n}\n", "")
}

test "soundness [green] (#489): MatchExpression reading unassigned local" {
    AssertSemanticMustReject("match-expr-unassigned", "func F(k: int): int {\n    let x: int\n    return match k {\n        1 => x,\n        _ => 0\n    }\n}\n", "")
}

test "soundness [green] (#489): match arm widening string + string? laundered as string" {
    AssertSemanticMustReject("match-nullable-laundering", "func F(k: int, maybe: string?): string {\n    s: string = match k {\n        1 => \"ok\",\n        _ => maybe\n    }\n    return s\n}\n", "")
}

test "soundness [green] (#489): local function missing return (NL305)" {
    AssertSemanticMustReject("local-func-missing-return", "func Outer(c: bool): int {\n    func Inner(flag: bool): int {\n        if flag {\n            return 1\n        }\n    }\n    return Inner(c)\n}\n", "")
}

test "soundness [green] (#489): property getter missing return (NL305)" {
    AssertSemanticMustReject("getter-missing-return", "class Box {\n    Flag: bool\n    Value: int {\n        get {\n            if Flag {\n                return 1\n            }\n        }\n    }\n}\n", "")
}

test "soundness [green] (#489): block lambda missing return (NL305)" {
    AssertSemanticMustReject("block-lambda-missing-return", "import System\nfunc Outer(): Func<bool, int> {\n    return (flag: bool) => {\n        if flag {\n            return 1\n        }\n    }\n}\n", "")
}

test "soundness [green] (#489): Derived : Base constructor : base(x) leaving non-null Name: string unassigned" {
    AssertSemanticMustReject("derived-base-ctor-unassigned-nonnull", "class Base {\n    Id: int\n    constructor(id: int) {\n        Id = id\n    }\n}\nclass Derived : Base {\n    Name: string\n    constructor(id: int) : base(id) {\n    }\n}\n", "")
}

// ─── SYSTEMS N# ADVERSARIAL CASES (#491) ───────────────────────────────────────────────────────

test "soundness [green] (#491): stackalloc direct return => stackalloc byte[16]" {
    AssertSystemsMustReject("stackalloc-expr-body-return", "import System\nfunc Escape(): Span<byte> => stackalloc byte[16]\n", 0, false, null, "")
}

test "soundness [green] (#491): stackalloc slice escape" {
    AssertSystemsMustReject("stackalloc-slice-escape", "import System\nfunc Escape(): Span<byte> {\n    buf := stackalloc byte[16]\n    sub := buf.Slice(0, 8)\n    return sub\n}\n", 0, false, null, "")
}

test "soundness [green] (#491): stackalloc inside loop" {
    AssertSystemsMustReject("stackalloc-in-loop", "import System\nfunc InLoop(n: int): int {\n    total := 0\n    i := 0\n    while i < n {\n        buf := stackalloc byte[16]\n        total = total + buf.Length\n        i = i + 1\n    }\n    return total\n}\n", 0, false, null, "")
}

test "soundness [green] (#491): cumulative stackalloc exceeds configured budget" {
    AssertSystemsMustReject("stackalloc-cumulative-budget", "import System\nfunc Scratch(): int {\n    a := stackalloc byte[40]\n    b := stackalloc byte[40]\n    return a.Length + b.Length\n}\n", 64, false, null, "")
}

test "soundness [green] (#491): ref struct declaration-order race" {
    AssertSystemsMustReject("ref-struct-decl-order-race", "import System\nstruct BadHolder {\n    R: LaterRef\n}\nref struct LaterRef {\n    Data: Span<byte>\n}\n", 0, false, null, "")
}

test "soundness [green] (#491): static Span<int> inside ref struct" {
    AssertSystemsMustReject("static-span-in-ref-struct", "import System\nref struct BadRef {\n    static Shared: Span<int>\n}\n", 0, false, null, "")
}

test "soundness [green] (#491): in parameter nested field mutation o.In.X = 10" {
    AssertSystemsMustReject("in-param-nested-assign", "struct Inner {\n    X: int\n}\nstruct Outer {\n    In: Inner\n}\nfunc Mutate(in o: Outer) {\n    o.In.X = 10\n}\n", 0, false, null, "")
}

test "soundness [green] (#491): in parameter nested ref mutation Bump(ref o.In.X)" {
    AssertSystemsMustReject("in-param-nested-ref", "struct Inner {\n    X: int\n}\nstruct Outer {\n    In: Inner\n}\nfunc Bump(ref v: int) {\n    v = v + 1\n}\nfunc Mutate(in o: Outer) {\n    Bump(ref o.In.X)\n}\n", 0, false, null, "")
}

test "soundness [green] (#491): [hot] mutated bounds guard a = empty; a[3]" {
    AssertSystemsMustReject("hot-mutated-bounds-guard", "[hot]\nfunc ReadMutated(a: int[], empty: int[]): int {\n    if a.Length < 4 {\n        return 0\n    }\n    a = empty\n    return a[3]\n}\n", 0, false, null, "")
}

test "soundness [green] (#491): [hot] leaked foreach guard" {
    AssertSystemsMustReject("hot-leaked-foreach-guard", "[hot]\nfunc ReadLeaked(items: int[], a: int[]): int {\n    foreach item in items {\n        if a.Length < 4 {\n            break\n        }\n    }\n    return a[3]\n}\n", 0, false, null, "")
}

test "soundness [#491]: HotSummary sidecar spoofing source as compiler" {
    spoofJson := "{\n  \"schemaVersion\": 1,\n  \"entries\": [\n    {\n      \"schemaVersion\": 1,\n      \"assemblyIdentity\": \"External\",\n      \"targetFramework\": \"*\",\n      \"method\": \"External.Fast\",\n      \"source\": \"compiler\",\n      \"effects\": {\n        \"aotSafe\": true,\n        \"trimSafe\": true\n      },\n      \"bodyIdentity\": \"spoofed\"\n    }\n  ]\n}"
    AssertSystemsMustReject("hot-summary-sidecar-spoof", "class External {\n    static func Fast(): int { return 1 }\n}\n[hot]\nfunc Run(): int {\n    return External.Fast()\n}\n", 0, false, spoofJson, "#491")
}

test "soundness [green] (#491): [hot] Func<int, int> hostile surface parameter" {
    AssertSystemsMustReject("hot-func-delegate-surface", "import System\n[hot]\nfunc AcceptDelegate(f: Func<int, int>, x: int): int {\n    return x\n}\n", 0, false, null, "")
}
