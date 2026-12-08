namespace NSharpLang.ScalingAndSoundnessGuards.Tests

import System.Text

// DETERMINISTIC ASYMPTOTIC SCALING-SLOPE GUARDS & NO-CRASH/TIMEOUT GUARDS (#505).
//
// Zero wall-clock timers: every scaling guard samples deterministic thread-local managed
// allocation (`GC.GetAllocatedBytesForCurrentThread`) on input size N1 vs N2 (with the Analyzer
// already attached to SharedReferenceMetadata before the counter starts, and one warm-up call
// before measuring). Linear O(N) work on 4x input scales near ~4x (< 8.0); quadratic O(N^2) work
// scales near ~12-16x. Exponential O(2^d) work on +4/+5 depth scales >> 6.0.
//
// Exact-match debt ratcheting:
// - Active GREEN baselines (`knownDebt == ""`) MUST stay below `maxRatio`. Any regression fails immediately.
// - Ratcheted debt rows (`knownDebt != ""`) MUST stay above `maxRatio` today (exact match). The
//   moment the underlying issue is fixed and the slope drops below `maxRatio`, the test fails and
//   prompts promoting the row to an active GREEN guard (`knownDebt = ""`).

func RepeatChar(ch: string, count: int): string {
    sb := new StringBuilder(count)
    i := 0
    while i < count {
        sb.Append(ch)
        i = i + 1
    }
    return sb.ToString()
}

func GenPlainStringSource(length: int): string {
    return "func F(): string {\n    return \"" + RepeatChar("a", length) + "\"\n}\n"
}

func GenInterpolatedStringSource(length: int): string {
    return "func F(x: int): string {\n    return $\"{x}" + RepeatChar("a", length) + "\"\n}\n"
}

func GenLinearStatementsSource(count: int): string {
    sb := new StringBuilder()
    sb.Append("func F(): int {\n    acc := 0\n")
    i := 0
    while i < count {
        sb.Append("    v")
        sb.Append(i)
        sb.Append(" := acc + ")
        sb.Append(i)
        sb.Append("\n    acc = v")
        sb.Append(i)
        sb.Append("\n")
        i = i + 1
    }
    sb.Append("    return acc\n}\n")
    return sb.ToString()
}

func GenFluentChainSource(count: int): string {
    sb := new StringBuilder()
    sb.Append("import System.Text\nfunc F(): string {\n    sb := new StringBuilder()\n    sb")
    i := 0
    while i < count {
        sb.Append(".Append(\"a\")")
        i = i + 1
    }
    sb.Append("\n    return sb.ToString()\n}\n")
    return sb.ToString()
}

func GenManyClassesSource(count: int): string {
    sb := new StringBuilder()
    i := 0
    while i < count {
        sb.Append("class C")
        sb.Append(i)
        sb.Append(" {\n    Val: int\n    constructor(v: int) {\n        Val = v\n    }\n    func Get(): int {\n        return Val\n    }\n}\n")
        i = i + 1
    }
    sb.Append("func UseAll(): int {\n    total := 0\n")
    i = 0
    while i < count {
        sb.Append("    x")
        sb.Append(i)
        sb.Append(": C")
        sb.Append(i)
        sb.Append(" = new C")
        sb.Append(i)
        sb.Append("(")
        sb.Append(i)
        sb.Append(")\n    total = total + x")
        sb.Append(i)
        sb.Append(".Get()\n")
        i = i + 1
    }
    sb.Append("    return total\n}\n")
    return sb.ToString()
}

func GenManyFieldsSource(count: int): string {
    sb := new StringBuilder()
    sb.Append("class Wide {\n")
    i := 0
    while i < count {
        sb.Append("    F")
        sb.Append(i)
        sb.Append(": int\n")
        i = i + 1
    }
    sb.Append("    constructor() {\n")
    i = 0
    while i < count {
        sb.Append("        F")
        sb.Append(i)
        sb.Append(" = ")
        sb.Append(i)
        sb.Append("\n")
        i = i + 1
    }
    sb.Append("    }\n}\n")
    return sb.ToString()
}

func GenManyOverloadsSource(count: int): string {
    sb := new StringBuilder()
    i := 0
    while i < count {
        sb.Append("class Tag")
        sb.Append(i)
        sb.Append(" { }\n")
        i = i + 1
    }
    sb.Append("class Host {\n")
    i = 0
    while i < count {
        sb.Append("    static func Over(x: Tag")
        sb.Append(i)
        sb.Append("): int { return ")
        sb.Append(i)
        sb.Append(" }\n")
        i = i + 1
    }
    sb.Append("}\nfunc Caller(): int {\n    total := 0\n")
    i = 0
    while i < count {
        sb.Append("    total = total + Host.Over(new Tag")
        sb.Append(i)
        sb.Append("())\n")
        i = i + 1
    }
    sb.Append("    return total\n}\n")
    return sb.ToString()
}

func GenNestedMathMaxSource(depth: int): string {
    sb := new StringBuilder()
    sb.Append("import System\nfunc F(a: int, b: int): int {\n    return ")
    i := 0
    while i < depth {
        sb.Append("Math.Max(a, ")
        i = i + 1
    }
    sb.Append("b")
    i = 0
    while i < depth {
        sb.Append(")")
        i = i + 1
    }
    sb.Append("\n}\n")
    return sb.ToString()
}

func GenInterfaceConstraintDagSource(depth: int): string {
    sb := new StringBuilder()
    sb.Append("interface A0 { }\ninterface B0 { }\n")
    i := 1
    while i <= depth {
        sb.Append("interface A")
        sb.Append(i)
        sb.Append(" : A")
        sb.Append(i - 1)
        sb.Append(", B")
        sb.Append(i - 1)
        sb.Append(" { }\ninterface B")
        sb.Append(i)
        sb.Append(" : A")
        sb.Append(i - 1)
        sb.Append(", B")
        sb.Append(i - 1)
        sb.Append(" { }\n")
        i = i + 1
    }
    sb.Append("func Use(x: A")
    sb.Append(depth)
    sb.Append(") {\n    x.Missing()\n}\n")
    return sb.ToString()
}

func MeasureSlope(srcSmall: string, srcLarge: string, parseOnly: bool): double {
    // Warm up JIT and lazy tables on the small fixture first so measurement is purely steady-state.
    if parseOnly {
        _ = GuardMeasureParseOnlyBytes(srcSmall)
        b1 := GuardMeasureParseOnlyBytes(srcSmall)
        b2 := GuardMeasureParseOnlyBytes(srcLarge)
        return (double)b2 / (double)b1
    }

    _ = GuardMeasureParseAndAnalyzeBytes(srcSmall)
    b1 := GuardMeasureParseAndAnalyzeBytes(srcSmall)
    b2 := GuardMeasureParseAndAnalyzeBytes(srcLarge)
    return (double)b2 / (double)b1
}

func AssertSlopeGuard(label: string, ratio: double, maxRatio: double, knownDebt: string) {
    exceeds := ratio >= maxRatio
    if knownDebt == "" {
        assert !exceeds, label + " scaling regression: ratio=" + ratio.ToString("F2") + "x >= threshold " + maxRatio.ToString("F2") + "x"
        return
    }

    assert exceeds, label + " (" + knownDebt + ") now meets scaling target (ratio=" + ratio.ToString("F2") + "x < " + maxRatio.ToString("F2") + "x)! Promote to green by clearing knownDebt."
}

func MeasureEmitSlope(srcSmall: string, srcLarge: string): double {
    _ = GuardMeasureEmitValidationBytes(srcSmall)
    b1 := GuardMeasureEmitValidationBytes(srcSmall)
    b2 := GuardMeasureEmitValidationBytes(srcLarge)
    return (double)b2 / (double)b1
}

// ─── GREEN BASELINES ───────────────────────────────────────────────────────────────────────────

test "scaling guard [green]: plain string literal 4000 vs 16000 scales linearly" {
    ratio := MeasureSlope(GenPlainStringSource(4000), GenPlainStringSource(16000), true)
    AssertSlopeGuard("plain-string-literal", ratio, 8.0, "")
}

test "scaling guard [green]: linear statement sequence 25 vs 100 scales linearly" {
    ratio := MeasureSlope(GenLinearStatementsSource(25), GenLinearStatementsSource(100), false)
    AssertSlopeGuard("linear-statements", ratio, 8.0, "")
}

test "scaling guard [green]: fluent receiver chain sb.Append 25 vs 100 scales linearly" {
    ratio := MeasureSlope(GenFluentChainSource(25), GenFluentChainSource(100), false)
    AssertSlopeGuard("fluent-receiver-chain", ratio, 8.0, "")
}

test "scaling guard [green]: N classes in one file (analyze) 25 vs 100 scales linearly" {
    ratio := MeasureSlope(GenManyClassesSource(25), GenManyClassesSource(100), false)
    AssertSlopeGuard("n-classes-one-file-analyze", ratio, 8.0, "")
}

test "scaling guard [green]: N fields in one class (emit) 50 vs 200 scales linearly" {
    ratio := MeasureEmitSlope(GenManyFieldsSource(50), GenManyFieldsSource(200))
    AssertSlopeGuard("n-fields-one-class-emit", ratio, 8.0, "")
}

// ─── TRACKED SUPERLINEAR SCALING DEBT (CALIBRATED LIVE AGAINST CURRENT MAIN) ───────────────────

test "scaling guard [#445/#486]: N classes in one file (emit) 75 vs 300" {
    ratio := MeasureEmitSlope(GenManyClassesSource(75), GenManyClassesSource(300))
    AssertSlopeGuard("n-classes-one-file-emit", ratio, 8.0, "#445/#486")
}

test "scaling guard [#445]: N overloads of one name 25 vs 100" {
    ratio := MeasureSlope(GenManyOverloadsSource(25), GenManyOverloadsSource(100), false)
    AssertSlopeGuard("n-overloads-one-name", ratio, 8.0, "#445")
}

test "scaling guard [#436]: long interpolated string 4000 vs 16000" {
    ratio := MeasureSlope(GenInterpolatedStringSource(4000), GenInterpolatedStringSource(16000), true)
    AssertSlopeGuard("long-interpolated-string", ratio, 8.0, "#436")
}

test "scaling guard [#438/#488]: nested reflected calls Math.Max depth 4 vs 8" {
    ratio := MeasureSlope(GenNestedMathMaxSource(4), GenNestedMathMaxSource(8), false)
    AssertSlopeGuard("nested-math-max", ratio, 6.0, "#438/#488")
}

test "scaling guard [green] (#490): interface/generic constraint DAG depth 5 vs 10" {
    ratio := MeasureSlope(GenInterfaceConstraintDagSource(5), GenInterfaceConstraintDagSource(10), false)
    AssertSlopeGuard("constraint-dag", ratio, 6.0, "")
}

// ─── HARD TIMEOUT / NO-CRASH CHILD `nlc check` GUARDS (5s TIMEOUT) ─────────────────────────────

func AssertNoCrashGuard(label: string, source: string, knownCrashIssue: string) {
    outcome := GuardRunNlcCheck(source, 5000)
    crashed := outcome.CrashedOrTimedOut()
    detail := "timedOut=" + outcome.TimedOut.ToString() + ", exitCode=" + outcome.ExitCode.ToString() + ", stderr=" + outcome.Stderr
    if knownCrashIssue == "" {
        assert !crashed, label + " crashed or timed out: " + detail
        return
    }

    assert crashed, label + " (" + knownCrashIssue + ") no longer crashes/times out (" + detail + ")! Promote to green by clearing knownCrashIssue."
}

test "no-crash guard [green]: simple invalid program exits cleanly within 5s" {
    AssertNoCrashGuard("clean-invalid-baseline", "func F() {\n    x: int = \"bad\"\n}\n", "")
}

test "no-crash guard [green]: Enum.Parse<string>(\"A\") exits cleanly within 5s (#487)" {
    AssertNoCrashGuard("enum-parse-string", "import System\nfunc F(): string {\n    return Enum.Parse<string>(\"A\")\n}\n", "")
}

test "no-crash guard [green]: [StructLayout(0)] exits cleanly within 5s (#489)" {
    AssertNoCrashGuard("struct-layout-zero", "import System.Runtime.InteropServices\n[StructLayout(0)]\nstruct S {\n    X: int\n}\n", "")
}

test "no-crash guard [green] (#488/#490): cyclic interface inheritance A : B, B : A" {
    AssertNoCrashGuard("cyclic-interface-inheritance", "interface A : B { }\ninterface B : A { }\nfunc F(a: A) {\n    a.Missing()\n}\n", "")
}

test "no-crash guard [green] (#488/#490): cyclic class inheritance A : B, B : A" {
    AssertNoCrashGuard("cyclic-class-inheritance", "class A : B { }\nclass B : A { }\nfunc F(a: A) {\n    a.Missing()\n}\n", "")
}
