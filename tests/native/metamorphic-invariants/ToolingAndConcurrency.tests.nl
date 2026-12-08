namespace NSharpLang.MetamorphicInvariants.Tests

import System
import System.Collections.Concurrent
import System.Collections.Generic
import System.IO
import System.Threading
import NSharpLang.Compiler
import NSharpLang.Compiler.CodeIntelligence
import NSharpLang.Compiler.Columnar

class ParseFormatWorker {
    WorkerId: int
    Samples: string[]
    ExpectedFormatted: string[]
    ExpectedFingerprints: string[]
    Errors: ConcurrentBag<string>

    constructor(workerId: int, samples: string[], expectedFormatted: string[], expectedFingerprints: string[], errors: ConcurrentBag<string>) {
        WorkerId = workerId
        Samples = samples
        ExpectedFormatted = expectedFormatted
        ExpectedFingerprints = expectedFingerprints
        Errors = errors
    }

    func Run(): void {
        iter := 0
        while iter < 15 {
            idx := (WorkerId + iter) % Samples.Length
            src := Samples[idx]
            try {
                lx := new Lexer(src, "w.nl")
                lx.Tokenize()
                pr := ColumnarParserRecovery.ParseFileAst(src, "w.nl")
                if MetaHasParseErrors(pr.Errors) || pr.CompilationUnit == null {
                    Errors.Add("parse failure in worker " + WorkerId.ToString())
                } else {
                    fp := MetaAstFingerprint(pr.CompilationUnit)
                    if fp != ExpectedFingerprints[idx] {
                        Errors.Add("AST fingerprint mismatch in worker " + WorkerId.ToString())
                    }
                    fmt := new Formatter(null).FormatSafe(src, pr.CompilationUnit, lx.Comments, "w.nl")
                    if !fmt.Success || fmt.Text != ExpectedFormatted[idx] {
                        Errors.Add("formatter mismatch in worker " + WorkerId.ToString())
                    }
                }
            } catch ex: Exception {
                Errors.Add("exception in worker " + WorkerId.ToString() + ": " + ex.Message)
            }
            iter = iter + 1
        }
    }
}

class ToolingStressWorker {
    WorkerId: int
    Source: string
    Errors: ConcurrentBag<string>

    constructor(workerId: int, source: string, errors: ConcurrentBag<string>) {
        WorkerId = workerId
        Source = source
        Errors = errors
    }

    func Run(): void {
        service := new CodeFixService()
        iter := 0
        while iter < 40 {
            try {
                word := CodeIntelligenceTextUtilities.GetEditorWordAtPosition(Source, 0, 12)
                if word != "name" {
                    Errors.Add("word mismatch: " + word)
                }

                inString := CodeIntelligenceTextUtilities.IsEditorPositionInsideStringLiteral(Source, 1, 14)
                if !inString {
                    Errors.Add("expected inside string literal")
                }

                path := EditorWorkspaceFacts.UriToFilePath("file:///tmp/my%20project/App.nl")
                if path != "/tmp/my project/App.nl" {
                    Errors.Add("uri mismatch: " + path)
                }

                diag := new Diagnostic(
                    "NL011",
                    "Empty catch block",
                    new Location(2, 1, null),
                    DiagnosticSeverity.Warning,
                    null,
                    1
                )
                actions := service.GetCodeActions(diag, new object(), "try {\n} catch ex: Exception {\n}\n")
                if actions.Count == 0 {
                    Errors.Add("expected NL011 code action")
                }
            } catch ex: Exception {
                Errors.Add("worker " + WorkerId.ToString() + " threw: " + ex.Message)
            }
            iter = iter + 1
        }
    }
}

// ─── ACTIVE GREEN INVARIANTS ──────────────────────────────────────────────────────────────────

test "concurrent parsing, formatting, and AST fingerprinting across threads is deterministic and race-free" {
    samples := [
        "namespace Alpha\n\nclass Box<T> {\n    Item: T\n    constructor(item: T) {\n        Item = item\n    }\n}\n",
        "func Sum(n: int): int {\n    acc := 0\n    i := 0\n    while i < n {\n        acc = acc + i\n        i = i + 1\n    }\n    return acc\n}\n",
        "record Pair(Left: int, Right: string) {}\n\nfunc FormatPair(p: Pair): string {\n    return $\"{p.Left}:{p.Right}\"\n}\n"
    ]

    expectedFormatted := new string[](samples.Length)
    expectedFingerprints := new string[](samples.Length)
    s := 0
    while s < samples.Length {
        lexer := new Lexer(samples[s], "baseline.nl")
        lexer.Tokenize()
        parsed := ColumnarParserRecovery.ParseFileAst(samples[s], "baseline.nl")
        assert !MetaHasParseErrors(parsed.Errors) && parsed.CompilationUnit != null
        res := new Formatter(null).FormatSafe(samples[s], parsed.CompilationUnit, lexer.Comments, "baseline.nl")
        assert res.Success
        expectedFormatted[s] = res.Text
        expectedFingerprints[s] = MetaAstFingerprint(parsed.CompilationUnit)
        s = s + 1
    }

    errors := new ConcurrentBag<string>()
    workers := new Thread[](6)
    w := 0
    while w < workers.Length {
        runner := new ParseFormatWorker(w, samples, expectedFormatted, expectedFingerprints, errors)
        entryPoint: ThreadStart = () => { runner.Run() }
        worker := new Thread(entryPoint)
        worker.IsBackground = true
        worker.Start()
        workers[w] = worker
        w = w + 1
    }

    j := 0
    while j < workers.Length {
        workers[j].Join()
        j = j + 1
    }
    assert errors.IsEmpty, "Concurrent parser/formatter failures:\n" + string.Join("\n", errors)
}

test "concurrent EditorWorkspaceFacts, CodeIntelligenceTextUtilities, and CodeFixService calls are thread-safe" {
    source := "func Greet(name: string): string {\n    return $\"hello {name}\"\n}\n"
    expectedWord := CodeIntelligenceTextUtilities.GetEditorWordAtPosition(source, 0, 12)
    assert expectedWord == "name", "unexpected baseline word: " + expectedWord

    errors := new ConcurrentBag<string>()
    workers := new Thread[](6)
    w := 0
    while w < workers.Length {
        runner := new ToolingStressWorker(w, source, errors)
        entryPoint: ThreadStart = () => { runner.Run() }
        worker := new Thread(entryPoint)
        worker.IsBackground = true
        worker.Start()
        workers[w] = worker
        w = w + 1
    }

    j := 0
    while j < workers.Length {
        workers[j].Join()
        j = j + 1
    }
    assert errors.IsEmpty, "Concurrent tooling failures:\n" + string.Join("\n", errors)
}

test "project directory containing spaces checks, builds, runs, and tests cleanly" {
    outer := MetaNewTempDir("spaces")
    try {
        dir := Path.Combine(outer, "my project")
        Directory.CreateDirectory(dir)
        MetaWriteFile(dir, "project.yml", MetaExeProjectYml("SpaceApp"))
        MetaWriteFile(dir, "Program.nl", "func main() {\n    print \"space-ok\"\n}\n")

        checkRun := MetaNlc("check --text --project " + MetaQuote(dir), outer)
        assert checkRun.ExitCode == 0, "check failed on path with spaces: " + checkRun.CombinedOutput

        buildRun := MetaNlc("build --project " + MetaQuote(dir), outer)
        assert buildRun.ExitCode == 0, "build failed on path with spaces: " + buildRun.CombinedOutput

        dll := MetaBuiltExeDll(dir, "SpaceApp")
        assert File.Exists(dll), "missing built dll at " + dll
        execRun := MetaDotnetApp(dll, dir)
        assert execRun.ExitCode == 0 && execRun.Stdout.Trim() == "space-ok", "exec failed: " + execRun.CombinedOutput

        testDir := Path.Combine(outer, "my test project")
        Directory.CreateDirectory(testDir)
        MetaWriteFile(testDir, "project.yml", MetaLibProjectYml("SpaceTests"))
        MetaWriteFile(testDir, "Smoke.tests.nl", "test \"path with spaces works\" {\n    assert 1 + 1 == 2\n}\n")
        testRun := MetaNlc("test --project " + MetaQuote(testDir), outer)
        assert testRun.ExitCode == 0, "nlc test failed on path with spaces: " + testRun.CombinedOutput
    } finally {
        MetaDeleteTempDir(outer)
    }
}

// ─── TOOLING, TESTHOST, PATH & LSP UTILITY DEBT RATCHET ───────────────────────────────────────

func HasGuardInIfStatement(source: string, guardCall: string): bool {
    for line in MetaNormalizeLines(source).Split('\n') {
        trimmed := line.Trim()
        if trimmed.StartsWith("if ", StringComparison.Ordinal) && trimmed.Contains(guardCall, StringComparison.Ordinal) {
            return true
        }
    }
    return false
}

func CheckCodeFixPreservesRightHandGuard(): MetaDebtObservation {
    id := "#497: NL003 code fix / nlc fix must not delete && isAuthorized() in unnecessary null check"
    source := "func isAuthorized(): bool {\n    return false\n}\n\nfunc deleteAll(): void {\n}\n\nfunc Run(x: int): void {\n    if x != null && isAuthorized() {\n        deleteAll()\n    }\n}\n"

    // 1. Direct CodeFixService + FixApplicatorCore (what `nlc fix` and VS Code quick-fix apply for NL003).
    parsed := ColumnarParserRecovery.ParseFileAst(source, "Guard.nl")
    diag := new Diagnostic(
        "NL003",
        "This null check is unnecessary — 'int' is a value type and can never be null",
        new Location(9, 8, null),
        DiagnosticSeverity.Error,
        "You can safely remove this null check",
        1
    )
    fixes := new CodeFixService().GetCodeActions(diag, parsed.CompilationUnit ?? new object(), source)
    codeFixKeepsGuard := true
    appliedPreview := source
    if fixes.Count > 0 {
        appliedPreview = FixApplicatorCore.ApplyEdits(source, fixes[0].Edits)
        codeFixKeepsGuard = HasGuardInIfStatement(appliedPreview, "isAuthorized()")
    }

    // 2. End-to-end `nlc fix --text` on disk must also never delete `isAuthorized()` from the `if` condition.
    dir := MetaNewTempDir("fix-guard")
    try {
        MetaWriteFile(dir, "project.yml", MetaLibProjectYml("FixGuard"))
        filePath := MetaWriteFile(dir, "Guard.nl", source)

        run := MetaNlc("fix --text", dir)
        afterDisk := File.ReadAllText(filePath)
        cliKeepsGuard := run.ExitCode == 0 && HasGuardInIfStatement(afterDisk, "isAuthorized()")
        passed := codeFixKeepsGuard && cliKeepsGuard
        detail := "codeFixKeepsGuard=" + codeFixKeepsGuard.ToString() + ", cliKeepsGuard=" + cliKeepsGuard.ToString() + ", applied=" + MetaNormalizeLines(appliedPreview).Replace("\n", "\\n")
        return new MetaDebtObservation(id, passed, detail)
    } finally {
        MetaDeleteTempDir(dir)
    }
}

func CheckFailingValueTaskIntTestReportsFailed(): MetaDebtObservation {
    id := "#497: nlc test on failing ValueTask<int> test reports Failed"
    dir := MetaNewTempDir("valuetask-fail")
    try {
        projectYml := "name: ValueTaskFailFixture\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\ntestFramework: nunit\n"
        source := "import System\nimport System.Threading.Tasks\n\nclass NSharpTests {\n    async func FailingValueTaskInt(): ValueTask<int> {\n        await Task.Yield()\n        throw new InvalidOperationException(\"expected-valuetask-failure\")\n    }\n}\n"
        MetaWriteFile(dir, "project.yml", projectYml)
        MetaWriteFile(dir, "Fail.tests.nl", source)

        run := MetaNlc("test --project " + MetaQuote(dir), dir)
        passed := run.ExitCode != 0
        detail := "exit=" + run.ExitCode.ToString() + ", out=" + MetaNormalizeLines(run.CombinedOutput).Trim().Replace("\n", " | ")
        return new MetaDebtObservation(id, passed, detail)
    } finally {
        MetaDeleteTempDir(dir)
    }
}

func CheckPercentEncodedWindowsDriveUri(): MetaDebtObservation {
    id := "#496: EditorWorkspaceFacts.UriToFilePath decodes file:///c%3A/foo/bar.nl without leading slash"
    actual := EditorWorkspaceFacts.UriToFilePath("file:///c%3A/foo/bar.nl")
    passed := actual == "c:/foo/bar.nl" || actual == "c:\\foo\\bar.nl"
    return new MetaDebtObservation(id, passed, "actual='" + actual + "'")
}

func CheckCrlfEolIdentifierLookup(): MetaDebtObservation {
    id := "#496: CodeIntelligenceTextUtilities CRLF EOL identifier lookup matches LF"
    lfWord := CodeIntelligenceTextUtilities.GetEditorWordAtPosition("foo\nbar\n", 0, 3)
    crlfWord := CodeIntelligenceTextUtilities.GetEditorWordAtPosition("foo\r\nbar\r\n", 0, 3)
    passed := lfWord == "foo" && crlfWord == lfWord
    return new MetaDebtObservation(id, passed, "lf='" + lfWord + "', crlf='" + crlfWord + "'")
}

test "tooling, test host, path, and LSP utility debt ratchet" {
    observations := new List<MetaDebtObservation>()
    observations.Add(CheckCodeFixPreservesRightHandGuard())
    observations.Add(CheckFailingValueTaskIntTestReportsFailed())
    observations.Add(CheckPercentEncodedWindowsDriveUri())
    observations.Add(CheckCrlfEolIdentifierLookup())

    // Exact-match auto-shrink debt ratchet: every entry fails today against Cli.dll / Compiler.CodeIntel.
    // Fixing any item fails this test until the item is removed here and promoted to a green test.
    expectedDebt: string[] = [
        "#497: NL003 code fix / nlc fix must not delete && isAuthorized() in unnecessary null check",
        "#497: nlc test on failing ValueTask<int> test reports Failed",
        "#496: EditorWorkspaceFacts.UriToFilePath decodes file:///c%3A/foo/bar.nl without leading slash",
        "#496: CodeIntelligenceTextUtilities CRLF EOL identifier lookup matches LF"
    ]
    AssertExactDebtRatchet("ToolingAndConcurrency", expectedDebt, observations)
}
