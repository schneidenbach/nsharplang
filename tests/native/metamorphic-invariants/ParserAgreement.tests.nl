namespace NSharpLang.MetamorphicInvariants.Tests

import System.Collections.Generic
import System.IO
import NSharpLang.Compiler.Ast
import NSharpLang.Compiler.Columnar

class CheckBuildRunOutcome {
    CheckRun: MetaProcessRun
    BuildRun: MetaProcessRun
    ExecRun: MetaProcessRun?

    constructor(checkRun: MetaProcessRun, buildRun: MetaProcessRun, execRun: MetaProcessRun?) {
        CheckRun = checkRun
        BuildRun = buildRun
        ExecRun = execRun
    }

    func Describe(): string {
        execPart := "not-run"
        if ExecRun != null {
            execPart = "exec=" + ExecRun.ExitCode.ToString() + " stdout='" + ExecRun.Stdout.Trim() + "'"
        }
        return "check=" + CheckRun.ExitCode.ToString() + ", build=" + BuildRun.ExitCode.ToString() + ", " + execPart
    }
}

func RunCheckBuildAndExecute(tag: string, source: string, runIfBuilt: bool): CheckBuildRunOutcome {
    dir := MetaNewTempDir("parser-" + tag)
    try {
        MetaWriteFile(dir, "project.yml", MetaExeProjectYml("ParserApp"))
        MetaWriteFile(dir, "Program.nl", source)

        checkRun := MetaNlc("check --text", dir)
        buildRun := MetaNlc("build", dir)
        execRun: MetaProcessRun? = null
        if runIfBuilt && buildRun.ExitCode == 0 {
            dllPath := MetaBuiltExeDll(dir, "ParserApp")
            if File.Exists(dllPath) {
                execRun = MetaDotnetApp(dllPath, dir)
            }
        }

        return new CheckBuildRunOutcome(checkRun, buildRun, execRun)
    } finally {
        MetaDeleteTempDir(dir)
    }
}

func EvaluateCheckBuildAgreement(id: string, tag: string, source: string, expectedStdout: string): MetaDebtObservation {
    outcome := RunCheckBuildAndExecute(tag, source, true)
    passed := outcome.CheckRun.ExitCode == 0 && outcome.BuildRun.ExitCode == 0 && outcome.ExecRun != null && outcome.ExecRun.ExitCode == 0 && outcome.ExecRun.Stdout.Trim() == expectedStdout
    return new MetaDebtObservation(id, passed, outcome.Describe() + " expected='" + expectedStdout + "'")
}

func EvaluateCheckBuildUnreachableAgreement(id: string, tag: string, source: string): MetaDebtObservation {
    outcome := RunCheckBuildAndExecute(tag, source, false)
    checkHasNl312 := outcome.CheckRun.ExitCode != 0 && outcome.CheckRun.CombinedOutput.Contains("NL312", System.StringComparison.Ordinal) && !outcome.CheckRun.CombinedOutput.Contains("NL102", System.StringComparison.Ordinal)
    buildHasNl312 := outcome.BuildRun.ExitCode != 0 && outcome.BuildRun.CombinedOutput.Contains("NL312", System.StringComparison.Ordinal) && !outcome.BuildRun.CombinedOutput.Contains("NL102", System.StringComparison.Ordinal)
    passed := checkHasNl312 && buildHasNl312
    return new MetaDebtObservation(id, passed, outcome.Describe() + " checkNL312=" + checkHasNl312.ToString() + " buildNL312=" + buildHasNl312.ToString())
}

// ─── ACTIVE GREEN INVARIANTS ──────────────────────────────────────────────────────────────────

test "baseline valid programs agree between nlc check, nlc build, and runtime execution" {
    source := """
class Counter {
    Value: int = 10
    Label: string = "ok"

    func Add(delta: int): int {
        Value = Value + delta
        return Value
    }
}

func Classify(n: int): string {
    return match n {
        0 => "zero",
        1 => "one",
        _ => "many"
    }
}

func main() {
    c := new Counter()
    total := c.Add(5)
    fallback: string? = null
    picked := fallback ?? c.Label
    print $"{total}:{picked}:{Classify(1)}"
}
"""
    outcome := RunCheckBuildAndExecute("baseline-valid", source, true)
    assert outcome.CheckRun.ExitCode == 0, "nlc check failed: " + outcome.CheckRun.CombinedOutput
    assert outcome.BuildRun.ExitCode == 0, "nlc build failed: " + outcome.BuildRun.CombinedOutput
    assert outcome.ExecRun != null, "built assembly was not found"
    assert outcome.ExecRun.ExitCode == 0, "program failed: " + outcome.ExecRun.CombinedOutput
    assert outcome.ExecRun.Stdout.Trim() == "15:ok:one", "unexpected stdout: " + outcome.ExecRun.Stdout
}

test "baseline invalid programs are rejected by both nlc check and nlc build" {
    typeMismatch := """
func main() {
    x: int = "not-an-int"
    print x
}
"""
    typeOutcome := RunCheckBuildAndExecute("baseline-invalid-type", typeMismatch, false)
    assert typeOutcome.CheckRun.ExitCode != 0, "expected nlc check to reject type mismatch"
    assert typeOutcome.BuildRun.ExitCode != 0, "expected nlc build to reject type mismatch"

    undefSymbol := """
func main() {
    print TotallyUndefinedIdentifier123
}
"""
    undefOutcome := RunCheckBuildAndExecute("baseline-invalid-undef", undefSymbol, false)
    assert undefOutcome.CheckRun.ExitCode != 0, "expected nlc check to reject undefined identifier"
    assert undefOutcome.BuildRun.ExitCode != 0, "expected nlc build to reject undefined identifier"
}

test "baseline preprocessor #if/#else/#endif agrees between nlc check, nlc build, and runtime" {
    source := """
func Pick(): string {
#if NEVER_DEFINED_META_FLAG
    return "wrong"
#else
    return "right"
#endif
}

func main() {
    print Pick()
}
"""
    outcome := RunCheckBuildAndExecute("baseline-preproc", source, true)
    assert outcome.CheckRun.ExitCode == 0, "nlc check failed: " + outcome.CheckRun.CombinedOutput
    assert outcome.BuildRun.ExitCode == 0, "nlc build failed: " + outcome.BuildRun.CombinedOutput
    assert outcome.ExecRun != null && outcome.ExecRun.ExitCode == 0 && outcome.ExecRun.Stdout.Trim() == "right", outcome.Describe()
}

// ─── METAMORPHIC AGREEMENT & PREPROCESSOR DEBT RATCHET ────────────────────────────────────────

func EvaluateNullCoalesceRightAssociativity(): MetaDebtObservation {
    id := "#485: ?? right-associativity in AST and evaluation"
    source := """
func Pick(a: int?, b: int?, c: int): int {
    return a ?? b ?? c
}

func main() {
    print Pick(null, null, 9)
}
"""
    // 1. Check parser AST associativity directly: `a ?? b ?? c` must parse as `a ?? (b ?? c)`.
    parseResult := ColumnarParserRecovery.ParseFileAst(source, "coalesce.nl")
    astRightAssoc := false
    astNote := "no-ast"
    if !MetaHasParseErrors(parseResult.Errors) && parseResult.CompilationUnit != null {
        for decl in parseResult.CompilationUnit.Declarations {
            fn := decl as FunctionDeclaration
            if fn != null && fn.Name == "Pick" && fn.Body != null && fn.Body.Statements.Count == 1 {
                ret := fn.Body.Statements[0] as ReturnStatement
                if ret != null && ret.Value != null {
                    outer := ret.Value as BinaryExpression
                    if outer != null && outer.Operator == BinaryOperator.NullCoalesce {
                        rightBin := outer.Right as BinaryExpression
                        leftBin := outer.Left as BinaryExpression
                        if rightBin != null && rightBin.Operator == BinaryOperator.NullCoalesce && leftBin == null {
                            astRightAssoc = true
                            astNote = "ast=right-assoc"
                        } else if leftBin != null && leftBin.Operator == BinaryOperator.NullCoalesce {
                            astNote = "ast=left-assoc"
                        } else {
                            astNote = "ast=other-binary"
                        }
                    } else {
                        astNote = "ast=not-coalesce"
                    }
                }
            }
        }
    } else {
        astNote = "parse-errors=" + MetaFormatErrorSummary(parseResult.Errors)
    }

    // 2. Also verify check, build, and runtime agree.
    outcome := RunCheckBuildAndExecute("coalesce-right-assoc", source, true)
    cliOk := outcome.CheckRun.ExitCode == 0 && outcome.BuildRun.ExitCode == 0 && outcome.ExecRun != null && outcome.ExecRun.ExitCode == 0 && outcome.ExecRun.Stdout.Trim() == "9"
    return new MetaDebtObservation(id, astRightAssoc && cliOk, astNote + "; " + outcome.Describe())
}

test "parser agreement and preprocessor metamorphic debt ratchet" {
    observations := new List<MetaDebtObservation>()

    // 1. Expr-bodied property followed by field initializers (#484)
    observations.Add(EvaluateCheckBuildAgreement(
        "#484: expr-bodied property followed by field initializers",
        "expr-prop-fields",
        "class Foo {\n    A: int => 1\n    B: int = 42\n    Name: string = \"hi\"\n}\n\nfunc main() {\n    f := new Foo()\n    print $\"{f.A}:{f.B}:{f.Name}\"\n}\n",
        "1:42:hi"
    ))

    // 2. is/as precedence vs + (#484)
    observations.Add(EvaluateCheckBuildAgreement(
        "#484: is/as precedence vs + agrees between check and build",
        "is-as-plus-prec",
        "func main() {\n    x := 5\n    ok := x + 1 is int\n    boxed := x + 1 as object\n    print $\"{ok}:{boxed}\"\n}\n",
        "True:6"
    ))

    // 3. Bare return followed by statement on next line (#484 — both check and build parse as bare return + separate statement, rejecting with NL312 unreachable code rather than swallowing the next line)
    observations.Add(EvaluateCheckBuildUnreachableAgreement(
        "#484: bare return followed by next-line statement",
        "bare-return-nextline",
        "func Early(flag: bool): void {\n    if flag {\n        return\n        x := 1\n    }\n}\n\nfunc main() {\n    Early(true)\n    print \"returned\"\n}\n"
    ))

    // 4. Bare throw followed by statement on next line (#484 — both check and build parse as bare throw + separate statement, rejecting with NL312 unreachable code rather than swallowing the next line)
    observations.Add(EvaluateCheckBuildUnreachableAgreement(
        "#484: bare throw followed by next-line statement",
        "bare-throw-nextline",
        "import System\n\nfunc Rethrow(): void {\n    try {\n        throw new InvalidOperationException(\"boom\")\n    } catch ex: InvalidOperationException {\n        throw\n        y := 2\n    }\n}\n\nfunc main() {\n    try {\n        Rethrow()\n        print \"missed\"\n    } catch ex: InvalidOperationException {\n        print ex.Message\n    }\n}\n"
    ))

    // 5. #if FALSE inside block comment (#484)
    observations.Add(EvaluateCheckBuildAgreement(
        "#484: #if FALSE inside block comment",
        "preproc-block-comment",
        "/*\n#if FALSE\n*/\nfunc main() {\n    print \"comment-ok\"\n}\n",
        "comment-ok"
    ))

    // 6. #if FALSE inside raw string literal (#484)
    observations.Add(EvaluateCheckBuildAgreement(
        "#484: #if FALSE inside raw string literal",
        "preproc-raw-string",
        "func main() {\n    s := \"\"\"\n#if FALSE\nhello\n\"\"\"\n    print s.Contains(\"hello\")\n}\n",
        "True"
    ))

    // 7. ?? right-associativity (#485)
    observations.Add(EvaluateNullCoalesceRightAssociativity())

    // 8. Negative and float match patterns (#485)
    observations.Add(EvaluateCheckBuildAgreement(
        "#485: negative integer and float match patterns",
        "neg-float-match",
        "func ClassifyInt(n: int): string {\n    return match n {\n        -1 => \"neg\",\n        0 => \"zero\",\n        _ => \"other\"\n    }\n}\n\nfunc ClassifyFloat(d: double): string {\n    return match d {\n        -1.5 => \"negf\",\n        2.5 => \"posf\",\n        _ => \"otherf\"\n    }\n}\n\nfunc main() {\n    print $\"{ClassifyInt(-1)}:{ClassifyFloat(-1.5)}:{ClassifyFloat(2.5)}\"\n}\n",
        "neg:negf:posf"
    ))

    // Exact-match auto-shrink debt ratchet: all #484 items are now active GREEN checks;
    // only #485 items remain pinned in expectedDebt.
    expectedDebt: string[] = [
        "#485: ?? right-associativity in AST and evaluation",
        "#485: negative integer and float match patterns"
    ]
    AssertExactDebtRatchet("ParserAgreement", expectedDebt, observations)
}
