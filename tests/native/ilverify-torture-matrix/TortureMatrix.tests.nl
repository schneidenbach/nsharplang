namespace NSharpLang.IlVerifyTortureMatrix.Tests

// ─── COMBINATORIAL ILVERIFY & CLR EDGE-CASE TORTURE SUITE (ISSUE #501) ────────────────────────
//
// Exercises the 5 hardest CLR contexts through the full product pipeline:
//   nlc build (IL backend) -> ilverify (0 errors required for green) -> dotnet <Probe.dll>
//
// Each category has:
//   1. A batched ACTIVE GREEN fixture covering all currently passing constructs and baselines.
//   2. Isolated KNOWN DEBT ratchet tests citing their exact GitHub issue (#NNN) and exact
//      empirically observed status (`BUILD_FAIL`, `ILVERIFY_FAIL`, or `RUNTIME_FAIL`).
//      When a compiler fix lands and a debt case passes, its ratchet fails loudly so the case
//      is immediately promoted into the category's ACTIVE GREEN fixture.

// ═════════════════════════════════════════════════════════════════════════════════════════════
// 1. GENERIC DECLARING TYPES (`class Box<T>`, `struct ValBox<T>`) — #470, #473
// ═════════════════════════════════════════════════════════════════════════════════════════════

test "category 1 green: generic class and struct members, fields, properties, events, interlocked, and async iterators" {
    source := ""
        + "import System\n"
        + "import System.Collections.Generic\n"
        + "import System.Threading\n"
        + "import System.Threading.Tasks\n"
        + "\n"
        + "class Box<T> {\n"
        + "    Value: T\n"
        + "    Count: int\n"
        + "    count: int\n"
        + "    event Changed: EventHandler\n"
        + "\n"
        + "    constructor(initial: T) {\n"
        + "        Value = initial\n"
        + "        Count = 1\n"
        + "        count = 0\n"
        + "    }\n"
        + "\n"
        + "    func SetValue(next: T) {\n"
        + "        Value = next\n"
        + "    }\n"
        + "\n"
        + "    func GetValue(): T => Value\n"
        + "    func CallImplicit(): T => GetValue()\n"
        + "    func PostfixInc(): int => count++\n"
        + "    func InterlockedInc(): int => Interlocked.Increment(ref count)\n"
        + "    func Trigger() { Changed?.Invoke(this, EventArgs.Empty) }\n"
        + "    func HasSubs(): bool => Changed != null\n"
        + "\n"
        + "    async func* Stream(): IAsyncEnumerable<T> {\n"
        + "        await Task.Yield()\n"
        + "        yield Value\n"
        + "    }\n"
        + "}\n"
        + "\n"
        + "struct ValBox<T> {\n"
        + "    item: T\n"
        + "\n"
        + "    constructor(item: T) {\n"
        + "        this.item = item\n"
        + "    }\n"
        + "\n"
        + "    func Inner(): T => item\n"
        + "    func Outer(): T => Inner()\n"
        + "}\n"
        + "\n"
        + "async func* Echo<T>(x: T): IAsyncEnumerable<T> {\n"
        + "    await Task.Yield()\n"
        + "    yield x\n"
        + "}\n"
        + "\n"
        + "async func main(): Task {\n"
        + "    bi := new Box<int>(10)\n"
        + "    bi.SetValue(42)\n"
        + "    bs := new Box<string>(\"hi\")\n"
        + "    v1 := new ValBox<int>(7)\n"
        + "    v2 := new ValBox<string>(\"ok\")\n"
        + "\n"
        + "    p1 := bi.PostfixInc()\n"
        + "    i1 := bi.InterlockedInc()\n"
        + "    p2 := bs.PostfixInc()\n"
        + "    i2 := bs.InterlockedInc()\n"
        + "    bi.Trigger()\n"
        + "    bs.Trigger()\n"
        + "\n"
        + "    s1 := \"\"\n"
        + "    await foreach x in bi.Stream() { s1 = x.ToString() }\n"
        + "    s2 := \"\"\n"
        + "    await foreach x in bs.Stream() { s2 = x }\n"
        + "    e1 := \"\"\n"
        + "    await foreach x in Echo<int>(99) { e1 = x.ToString() }\n"
        + "\n"
        + "    print $\"{bi.CallImplicit()}:{bs.CallImplicit()}:{v1.Outer()}:{v2.Outer()}:{p1}:{i1}:{p2}:{i2}:{bi.HasSubs()}:{bs.HasSubs()}:{s1}:{s2}:{e1}\"\n"
        + "}\n"

    AssertGreenProbe("gen-type.green", source, "42:hi:7:ok:0:2:0:2:False:False:42:hi:99")
}

test "category 1 debt (#473): external auto-property setter on closed generic class" {
    source := ""
        + "class Box<T> {\n"
        + "    Value: T\n"
        + "}\n"
        + "func main() {\n"
        + "    b := new Box<int>()\n"
        + "    b.Value = 25\n"
        + "    print b.Value\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-type.auto-property-external-set", "#473", "BUILD_FAIL", "b.Value = 25 declines at emit.statement.block-child"),
        source,
        "25"
    )
}

test "category 1 debt (#470): subscribing to event declared on generic class" {
    source := ""
        + "import System\n"
        + "class Box<T> {\n"
        + "    event Changed: EventHandler\n"
        + "    func Trigger() {\n"
        + "        Changed?.Invoke(this, EventArgs.Empty)\n"
        + "    }\n"
        + "}\n"
        + "func main() {\n"
        + "    hits := 0\n"
        + "    b := new Box<int>()\n"
        + "    sub := on b.Changed (s, e) => { hits = hits + 1 }\n"
        + "    b.Trigger()\n"
        + "    off sub\n"
        + "    b.Trigger()\n"
        + "    print hits\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-type.event-subscribe", "#470", "BUILD_FAIL", "on b.Changed on Box<T> hits emit.internal-error (Specified method is not supported)"),
        source,
        "1"
    )
}

test "category 1 debt (#473): constructor chaining ': this(...)' on generic class" {
    source := ""
        + "class Box<T> {\n"
        + "    value: T\n"
        + "    tag: int\n"
        + "    constructor(value: T, tag: int) {\n"
        + "        this.value = value\n"
        + "        this.tag = tag\n"
        + "    }\n"
        + "    constructor(value: T) : this(value, 7) {\n"
        + "    }\n"
        + "    func Summary(): string => $\"{value}:{tag}\"\n"
        + "}\n"
        + "func main() {\n"
        + "    b := new Box<string>(\"ok\")\n"
        + "    print b.Summary()\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-type.ctor-chaining", "#473", "ILVERIFY_FAIL", "emits open ConstructorBuilder (IL:CallCtor,IL:StackUnexpected,IL:ThisUninitReturn)"),
        source,
        "ok:7"
    )
}

// ═════════════════════════════════════════════════════════════════════════════════════════════
// 2. GENERIC TYPE PARAMETERS (`T`, `where T : struct`, `where T : IDisposable`) — #472
// ═════════════════════════════════════════════════════════════════════════════════════════════

test "category 2 green: generic identity, Object methods, interface constraints, and struct constraint" {
    source := ""
        + "interface ICounter {\n"
        + "    func Bump(): int\n"
        + "}\n"
        + "struct StructCounter: ICounter {\n"
        + "    n: int\n"
        + "    func Bump(): int {\n"
        + "        n = n + 1\n"
        + "        return n\n"
        + "    }\n"
        + "}\n"
        + "class ClassCounter: ICounter {\n"
        + "    n: int\n"
        + "    func Bump(): int {\n"
        + "        n = n + 1\n"
        + "        return n\n"
        + "    }\n"
        + "}\n"
        + "func Id<T>(x: T): T => x\n"
        + "func ShowText<T>(x: T): string => x.ToString()\n"
        + "func Same<T>(a: T, b: T): bool => a.Equals(b)\n"
        + "func BumpTwice<T>(c: T): int where T: ICounter {\n"
        + "    c.Bump()\n"
        + "    return c.Bump()\n"
        + "}\n"
        + "func StructId<T>(x: T): T where T: struct => x\n"
        + "func main() {\n"
        + "    sc := new StructCounter()\n"
        + "    cc := new ClassCounter()\n"
        + "    print $\"{Id<int>(5)}:{Id<string>(\"a\")}:{ShowText<int>(9)}:{Same<int>(3, 3)}:{BumpTwice<StructCounter>(sc)}:{BumpTwice<ClassCounter>(cc)}:{StructId<int>(11)}\"\n"
        + "}\n"

    AssertGreenProbe("gen-param.green", source, "5:a:9:True:2:2:11")
}

test "category 2 debt (#472): 'print x' on unconstrained generic parameter T" {
    source := ""
        + "func Show<T>(x: T) {\n"
        + "    print x\n"
        + "}\n"
        + "func main() {\n"
        + "    Show<int>(42)\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-param.print-t", "#472", "ILVERIFY_FAIL", "Console.WriteLine(object) called without box !T (IL:StackUnexpected + InvalidProgramException)"),
        source,
        "42"
    )
}

test "category 2 debt (#472): 'assert ok, msg' where message has generic type T" {
    source := ""
        + "func Check<T>(ok: bool, msg: T) {\n"
        + "    assert ok, msg\n"
        + "}\n"
        + "func main() {\n"
        + "    Check<int>(true, 99)\n"
        + "    print \"ok\"\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-param.assert-message-t", "#472", "ILVERIFY_FAIL", "assert message calls object::ToString() without box !T (IL:StackUnexpected)"),
        source,
        "ok"
    )
}

test "category 2 debt (#472): 'must x' on unconstrained generic parameter T" {
    source := ""
        + "func Unwrap<T>(x: T): T => must x\n"
        + "func main() {\n"
        + "    print Unwrap<int>(7)\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-param.must-t", "#472", "ILVERIFY_FAIL", "must emits dup; brtrue directly on unboxed !T (IL:StackUnexpected)"),
        source,
        "7"
    )
}

test "category 2 debt (#472): 'using r := x' where T : IDisposable" {
    source := ""
        + "import System\n"
        + "class Res: IDisposable {\n"
        + "    Disposed: bool\n"
        + "    func Dispose() { Disposed = true }\n"
        + "}\n"
        + "func Use<T>(r: T) where T: IDisposable {\n"
        + "    using x := r {\n"
        + "    }\n"
        + "}\n"
        + "func main() {\n"
        + "    r := new Res()\n"
        + "    Use<Res>(r)\n"
        + "    print r.Disposed\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-param.using-disposable-t", "#472", "BUILD_FAIL", "analyzer rejects T : IDisposable in using with NL333"),
        source,
        "True"
    )
}

test "category 2 debt (#472): boxing T to object inside sync iterator func*" {
    source := ""
        + "import System.Collections.Generic\n"
        + "func* BoxAll<T>(items: IEnumerable<T>): IEnumerable<object> {\n"
        + "    for x: object in items {\n"
        + "        yield x\n"
        + "    }\n"
        + "}\n"
        + "func main() {\n"
        + "    arr := [10, 20]\n"
        + "    total := \"\"\n"
        + "    for item in BoxAll<int>(arr) {\n"
        + "        total = total + item.ToString() + \",\"\n"
        + "    }\n"
        + "    print total\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-param.cast-object-in-iterator", "#472", "ILVERIFY_FAIL", "omits box !T when converting T to object in iterator (IL:StackObjRef + runtime crash)"),
        source,
        "10,20,"
    )
}

test "category 2 debt (#472): default(T) via Go-style error capture on generic return" {
    source := ""
        + "import System\n"
        + "func ThrowOrReturn<T>(shouldThrow: bool, value: T): T {\n"
        + "    if shouldThrow {\n"
        + "        throw new InvalidOperationException(\"boom\")\n"
        + "    }\n"
        + "    return value\n"
        + "}\n"
        + "func CatchGeneric<T>(shouldThrow: bool, value: T): string {\n"
        + "    res, err := ThrowOrReturn<T>(shouldThrow, value)\n"
        + "    if err != null {\n"
        + "        return \"err\"\n"
        + "    }\n"
        + "    return \"ok:\" + res.ToString()\n"
        + "}\n"
        + "func main() {\n"
        + "    print CatchGeneric<int>(true, 42) + \":\" + CatchGeneric<int>(false, 42)\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-param.default-t-error-capture", "#472", "ILVERIFY_FAIL", "TryEmitDefaultValue emits ldnull instead of initobj !T (IL:StackUnexpected)"),
        source,
        "err:ok:42"
    )
}

test "category 2 debt (#472): ternary 'flag ? null : x' merging null with generic T" {
    source := ""
        + "func Pick<T>(flag: bool, x: T): T? {\n"
        + "    return flag ? null : x\n"
        + "}\n"
        + "func main() {\n"
        + "    print Pick<string>(false, \"hi\")\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("gen-param.ternary-null-t", "#472", "ILVERIFY_FAIL", "merges ldnull with !T on evaluation stack (IL:PathStackUnexpected,IL:StackUnexpected)"),
        source,
        "hi"
    )
}

// ═════════════════════════════════════════════════════════════════════════════════════════════
// 3. ASYNC & ITERATOR STATE MACHINES — #474, #479
// ═════════════════════════════════════════════════════════════════════════════════════════════

test "category 3 green: async Task main, sync iterator, async iterator, explicit-long bitand, and capturing lambda" {
    source := ""
        + "import System\n"
        + "import System.Collections.Generic\n"
        + "import System.Threading.Tasks\n"
        + "\n"
        + "func* SyncNums(): IEnumerable<int> {\n"
        + "    yield 1\n"
        + "    yield 2\n"
        + "    yield 3\n"
        + "}\n"
        + "\n"
        + "func GetMask(): Task<long> => Task.FromResult(0x1234L)\n"
        + "\n"
        + "async func* AsyncNums(): IAsyncEnumerable<int> {\n"
        + "    await Task.Yield()\n"
        + "    yield 10\n"
        + "    await Task.Yield()\n"
        + "    yield 20\n"
        + "}\n"
        + "\n"
        + "async func* MaskedStream(): IAsyncEnumerable<long> {\n"
        + "    masked := 0xFFL & await GetMask()\n"
        + "    yield masked\n"
        + "}\n"
        + "\n"
        + "async func main(): Task {\n"
        + "    await Task.Yield()\n"
        + "    syncSum := 0\n"
        + "    for n in SyncNums() {\n"
        + "        syncSum = syncSum + n\n"
        + "    }\n"
        + "    asyncSum := 0\n"
        + "    add: Action<int> = x => { asyncSum = asyncSum + x }\n"
        + "    await foreach n in AsyncNums() {\n"
        + "        add(n)\n"
        + "    }\n"
        + "    maskedVal := 0L\n"
        + "    await foreach m in MaskedStream() {\n"
        + "        maskedVal = m\n"
        + "    }\n"
        + "    print $\"{syncSum}:{asyncSum}:{maskedVal}\"\n"
        + "}\n"

    AssertGreenProbe("async-iter.green", source, "6:30:52")
}

test "category 3 debt (#474): async func main(): ValueTask entry-point wrapper" {
    source := ""
        + "import System.Threading.Tasks\n"
        + "async func main(): ValueTask {\n"
        + "    await Task.Yield()\n"
        + "    print \"vt-ok\"\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("async-iter.async-main-valuetask", "#474", "ILVERIFY_FAIL", "calls ValueTask::GetAwaiter on by-value struct without ldloca (IL:StackUnexpected + runtime crash)"),
        source,
        "vt-ok"
    )
}

test "category 3 debt (#479): async func* mutating struct local across await" {
    source := ""
        + "import System.Collections.Generic\n"
        + "import System.Threading.Tasks\n"
        + "struct Accum {\n"
        + "    Total: int\n"
        + "    func Add(delta: int) {\n"
        + "        Total = Total + delta\n"
        + "    }\n"
        + "}\n"
        + "async func GetDelta(): Task<int> {\n"
        + "    await Task.Yield()\n"
        + "    return 5\n"
        + "}\n"
        + "async func* Run(): IAsyncEnumerable<int> {\n"
        + "    acc := new Accum()\n"
        + "    acc.Add(await GetDelta())\n"
        + "    acc.Add(await GetDelta())\n"
        + "    yield acc.Total\n"
        + "}\n"
        + "async func main(): Task {\n"
        + "    await foreach v in Run() {\n"
        + "        print v\n"
        + "    }\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("async-iter.struct-mutation-across-await", "#479", "RUNTIME_FAIL", "AppendAwaitSpilledArguments copies receiver struct to spill field, silently losing mutations (outputs 0 instead of 10)"),
        source,
        "10"
    )
}

test "category 3 debt (#479): async func* with adopted int literal '0xFF & await GetMask()'" {
    source := ""
        + "import System.Collections.Generic\n"
        + "import System.Threading.Tasks\n"
        + "async func GetMask(): Task<long> {\n"
        + "    await Task.Yield()\n"
        + "    return 0x1234L\n"
        + "}\n"
        + "async func* MaskStream(): IAsyncEnumerable<long> {\n"
        + "    masked := 0xFF & await GetMask()\n"
        + "    yield masked\n"
        + "}\n"
        + "async func main(): Task {\n"
        + "    await foreach v in MaskStream() {\n"
        + "        print v\n"
        + "    }\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("async-iter.adopted-literal-across-await", "#479", "BUILD_FAIL", "TryReplanWithAdoptedLeftLiteral drops spillLeftAcrossAwait and declines at emit.iterator.async-await-unsupported"),
        source,
        "52"
    )
}

// ═════════════════════════════════════════════════════════════════════════════════════════════
// 4. VALUE-TYPE RECEIVERS & PATTERNS — #475, #478
// ═════════════════════════════════════════════════════════════════════════════════════════════

test "category 4 green: struct methods, readonly struct, record struct with 'in' param, and ImmutableArray.Sort" {
    source := ""
        + "import System.Collections.Immutable\n"
        + "struct Counter {\n"
        + "    Value: int\n"
        + "    func Inc(): int {\n"
        + "        Value = Value + 1\n"
        + "        return Value\n"
        + "    }\n"
        + "}\n"
        + "readonly struct Point {\n"
        + "    readonly X: int\n"
        + "    readonly Y: int\n"
        + "    constructor(x: int, y: int) {\n"
        + "        X = x\n"
        + "        Y = y\n"
        + "    }\n"
        + "    func Sum(): int => X + Y\n"
        + "}\n"
        + "record struct Pair {\n"
        + "    Left: int\n"
        + "    Right: int\n"
        + "}\n"
        + "func SumIn(in p: Pair): int => p.Left + p.Right\n"
        + "func main() {\n"
        + "    c := new Counter()\n"
        + "    a := c.Inc()\n"
        + "    b := c.Inc()\n"
        + "    p := new Point(3, 4)\n"
        + "    pair := new Pair { Left: 6, Right: 7 }\n"
        + "    sorted := ImmutableArray.Create(3, 1, 2).Sort((x, y) => x.CompareTo(y))\n"
        + "    print $\"{a}:{b}:{p.Sum()}:{SumIn(in pair)}:{sorted[0]}\"\n"
        + "}\n"

    AssertGreenProbe("val-recv.green", source, "1:2:7:13:1")
}

test "category 4 debt (#475): property pattern on BCL struct JsonElement.ValueKind" {
    source := ""
        + "import System.Text.Json\n"
        + "func Check(el: JsonElement): int {\n"
        + "    return match el {\n"
        + "        { ValueKind: JsonValueKind.Number } => 1,\n"
        + "        _ => 0\n"
        + "    }\n"
        + "}\n"
        + "func main() {\n"
        + "    using doc := JsonDocument.Parse(\"42\") {\n"
        + "        print Check(doc.RootElement)\n"
        + "    }\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("val-recv.json-element-property-pattern", "#475", "BUILD_FAIL", "property pattern on JsonElement.ValueKind declines at emit.return.expression"),
        source,
        "1"
    )
}

test "category 4 debt (#478): ImmutableArray<T> contextual lambda call via LINQ Where" {
    source := ""
        + "import System.Collections.Immutable\n"
        + "import System.Linq\n"
        + "func main() {\n"
        + "    cnt := ImmutableArray.Create(1, 2, 3).Where(x => x > 1).Count()\n"
        + "    print cnt\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("val-recv.immutable-array-linq-where", "#478", "ILVERIFY_FAIL", "emits invalid call on by-value ImmutableArray struct receiver (IL:StackUnexpected + InvalidProgramException)"),
        source,
        "2"
    )
}

test "category 4 debt (#478): ImmutableArray<T>.FindIndex with predicate lambda" {
    source := ""
        + "import System.Collections.Immutable\n"
        + "func main() {\n"
        + "    idx := ImmutableArray.Create(1, 2, 3).FindIndex(x => x == 2)\n"
        + "    print idx\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("val-recv.immutable-array-findindex", "#478", "BUILD_FAIL", "ImmutableArray<T>.FindIndex fails member resolution with NL303"),
        source,
        "1"
    )
}

test "category 4 debt (#475): relational patterns on double.NaN and ulong.MaxValue" {
    source := ""
        + "func main() {\n"
        + "    r1 := match double.NaN {\n"
        + "        <= 5.0 => \"WRONG\",\n"
        + "        _ => \"ok\"\n"
        + "    }\n"
        + "    r2 := match ulong.MaxValue {\n"
        + "        < 10UL => \"WRONG\",\n"
        + "        _ => \"ok\"\n"
        + "    }\n"
        + "    print $\"{r1}:{r2}\"\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("val-recv.relational-pattern-nan-ulong", "#475", "RUNTIME_FAIL", "emits signed ordered clt/cgt so NaN matches <= 5.0 and ulong.MaxValue matches < 10UL"),
        source,
        "ok:ok"
    )
}

// ═════════════════════════════════════════════════════════════════════════════════════════════
// 5. NON-INT ENUMS, NULLABLE<MYSTRUCT>, VALUETUPLE<MYCLASS, INT>, SPAN<MYSTRUCT> — #477, #478
// ═════════════════════════════════════════════════════════════════════════════════════════════

test "category 5 green: int-backed enum, Span<int>, int?, and primitive ValueTuple deconstruction" {
    source := ""
        + "import System\n"
        + "enum Color {\n"
        + "    Red = 0,\n"
        + "    Green = 1,\n"
        + "    Blue = 2\n"
        + "}\n"
        + "func MakePair(): (int, string) => (7, \"ok\")\n"
        + "func TakeColor(c: Color): int => (int)c\n"
        + "func main() {\n"
        + "    c := (Color)2\n"
        + "    z := (Color)0\n"
        + "    arr := [10, 20, 30]\n"
        + "    sp: Span<int> = arr.AsSpan()\n"
        + "    maybe: int? = null\n"
        + "    val := maybe ?? 5\n"
        + "    (n, s) := MakePair()\n"
        + "    print $\"{(int)c}:{(int)z}:{TakeColor(Color.Red)}:{sp.Length}:{val}:{n}:{s}\"\n"
        + "}\n"

    AssertGreenProbe("clr-types.green", source, "2:0:0:3:5:7:ok")
}

test "category 5 debt (#477): long-backed enum EventKeywords cast '(EventKeywords)0'" {
    source := ""
        + "import System.Diagnostics.Tracing\n"
        + "func main() {\n"
        + "    k0: EventKeywords = (EventKeywords)0\n"
        + "    print k0\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("clr-types.eventkeywords-long-enum-cast", "#477", "ILVERIFY_FAIL", "cast to long-backed EventKeywords leaves int32 on stack without conv.i8 (IL:StackUnexpected)"),
        source,
        "None"
    )
}

test "category 5 debt (#477): long-backed enum EventKeywords zero-literal adoption" {
    source := ""
        + "import System.Diagnostics.Tracing\n"
        + "func Take(k: EventKeywords): string => k.ToString()\n"
        + "func main() {\n"
        + "    print Take(0)\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("clr-types.eventkeywords-long-enum-zero", "#477", "ILVERIFY_FAIL", "TryEmitIntLiteralAsType emits ldc.i4.0 instead of ldc.i8 for long-backed EventKeywords (IL:StackUnexpected)"),
        source,
        "None"
    )
}

test "category 5 debt (#477): byte-backed enum JsonValueKind cast '(JsonValueKind)256' truncation" {
    source := ""
        + "import System.Text.Json\n"
        + "func main() {\n"
        + "    n := (int)(JsonValueKind)256\n"
        + "    eq := ((JsonValueKind)256) == JsonValueKind.Undefined\n"
        + "    print $\"{eq}:{n}\"\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("clr-types.jsonvaluekind-byte-enum-cast", "#477", "RUNTIME_FAIL", "omits conv.u1 so (JsonValueKind)256 stays 256 instead of truncating to 0/Undefined"),
        source,
        "True:0"
    )
}

test "category 5 debt (#478): null-conditional lifting project struct 'holder?.MyStructField'" {
    source := ""
        + "struct MyVal {\n"
        + "    X: int\n"
        + "    constructor(x: int) { X = x }\n"
        + "}\n"
        + "class Holder {\n"
        + "    MyStructField: MyVal\n"
        + "    constructor(x: int) { MyStructField = new MyVal(x) }\n"
        + "}\n"
        + "func Read(h: Holder?): MyVal? => h?.MyStructField\n"
        + "func main() {\n"
        + "    h := new Holder(42)\n"
        + "    r := Read(h)\n"
        + "    print r.HasValue\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("clr-types.null-cond-mystruct-field", "#478", "BUILD_FAIL", "EmitNullConditionalChain calls GetConstructor on TypeBuilderInstantiation Nullable<MyVal>"),
        source,
        "True"
    )
}

test "category 5 debt (#478): Span<MyStruct>.Length on project struct" {
    source := ""
        + "import System\n"
        + "struct MyItem {\n"
        + "    Id: int\n"
        + "}\n"
        + "func main() {\n"
        + "    arr := new MyItem[3]\n"
        + "    len := new Span<MyItem>(arr).Length\n"
        + "    print len\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("clr-types.span-mystruct-length", "#478", "BUILD_FAIL", "Span<MyItem>.Length declines on TypeBuilderInstantiation"),
        source,
        "3"
    )
}

test "category 5 debt (#478): ValueTuple<MyClass, int> deconstruction on project class" {
    source := ""
        + "class MyBox {\n"
        + "    Name: string\n"
        + "    constructor(name: string) { Name = name }\n"
        + "}\n"
        + "func Make(): (MyBox, int) {\n"
        + "    return (new MyBox(\"alpha\"), 9)\n"
        + "}\n"
        + "func main() {\n"
        + "    (box, num) := Make()\n"
        + "    print $\"{box.Name}:{num}\"\n"
        + "}\n"

    AssertKnownDebtRatchet(
        new DebtEntry("clr-types.valuetuple-myclass-deconstruct", "#478", "BUILD_FAIL", "TupleDeconstructionStatement calls GetField on TypeBuilderInstantiation ValueTuple<MyBox, int>"),
        source,
        "alpha:9"
    )
}
