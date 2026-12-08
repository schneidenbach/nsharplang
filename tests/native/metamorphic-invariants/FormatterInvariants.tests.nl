namespace NSharpLang.MetamorphicInvariants.Tests

import System
import System.Collections.Generic
import System.IO
import System.Text
import NSharpLang.Compiler
import NSharpLang.Compiler.Columnar

class FormatInvariantCheck {
    Success: bool
    Formatted: string
    AstPreserved: bool
    Idempotent: bool
    Detail: string

    constructor(success: bool, formatted: string, astPreserved: bool, idempotent: bool, detail: string) {
        Success = success
        Formatted = formatted
        AstPreserved = astPreserved
        Idempotent = idempotent
        Detail = detail
    }
}

func RunFormatSemanticCheck(source: string): FormatInvariantCheck {
    lexer1 := new Lexer(source, "sample.nl")
    lexer1.Tokenize()
    parse1 := ColumnarParserRecovery.ParseFileAst(source, "sample.nl")
    if MetaHasParseErrors(parse1.Errors) || parse1.CompilationUnit == null {
        return new FormatInvariantCheck(false, source, false, false, "initial parse failed: " + MetaFormatErrorSummary(parse1.Errors))
    }

    beforeFp := MetaAstFingerprint(parse1.CompilationUnit)
    formatter1 := new Formatter(null)
    result1 := formatter1.FormatSafe(source, parse1.CompilationUnit, lexer1.Comments, "sample.nl")
    if !result1.Success {
        return new FormatInvariantCheck(false, result1.Text, false, false, "FormatSafe failed: " + string.Join("; ", result1.Warnings))
    }

    formatted := result1.Text
    lexer2 := new Lexer(formatted, "sample.nl")
    lexer2.Tokenize()
    parse2 := ColumnarParserRecovery.ParseFileAst(formatted, "sample.nl")
    if MetaHasParseErrors(parse2.Errors) || parse2.CompilationUnit == null {
        return new FormatInvariantCheck(false, formatted, false, false, "reparse failed: " + MetaFormatErrorSummary(parse2.Errors))
    }

    afterFp := MetaAstFingerprint(parse2.CompilationUnit)
    astPreserved := string.Equals(beforeFp, afterFp, StringComparison.Ordinal)

    formatter2 := new Formatter(null)
    result2 := formatter2.FormatSafe(formatted, parse2.CompilationUnit, lexer2.Comments, "sample.nl")
    idempotent := result2.Success && string.Equals(formatted, result2.Text, StringComparison.Ordinal)

    detail := "ok"
    if !astPreserved {
        detail = "AST mismatch after formatting"
    } else if !idempotent {
        detail = "not idempotent"
    }
    return new FormatInvariantCheck(true, formatted, astPreserved, idempotent, detail)
}

// ─── ACTIVE GREEN INVARIANTS ──────────────────────────────────────────────────────────────────

test "formatter preserves structural AST and idempotence on standard classes, methods, functions, and control flow" {
    sources := [
        "class Point {\n    X: int\n    Y: int\n    constructor(x: int, y: int) {\n        X = x\n        Y = y\n    }\n    func Sum(): int {\n        return X + Y\n    }\n}\n",
        "func ControlFlow(items: int[]): int {\n    total := 0\n    for item in items {\n        if item > 0 {\n            total = total + item\n        } else {\n            total = total - item\n        }\n    }\n    i := 0\n    while i < 3 {\n        total = total + i\n        i = i + 1\n    }\n    return total\n}\n",
        "import System\n\nfunc SafeDivide(a: int, b: int): int {\n    try {\n        if b == 0 {\n            throw new InvalidOperationException(\"div0\")\n        }\n        return a / b\n    } catch ex: InvalidOperationException {\n        return 0\n    } finally {\n        _ := a\n    }\n}\n",
        "record Person(Name: string, Age: int) {}\n\nfunc Greet(p: Person): string {\n    return $\"Hello {p.Name} ({p.Age})\"\n}\n"
    ]

    i := 0
    while i < sources.Length {
        check := RunFormatSemanticCheck(sources[i])
        assert check.Success, "case " + i.ToString() + ": " + check.Detail
        assert check.AstPreserved, "case " + i.ToString() + ": AST(format(x)) != AST(x)"
        assert check.Idempotent, "case " + i.ToString() + ": format(format(x)) != format(x)"
        i = i + 1
    }
}

test "formatter preserves standard comments on functions, classes, and statements" {
    source := """
// File header comment
class Widget {
    // Field comment
    Value: int = 1

    // Method comment
    func Compute(x: int): int {
        // Statement comment
        return x + Value
    }
}
"""
    check := RunFormatSemanticCheck(source)
    assert check.Success && check.AstPreserved && check.Idempotent, check.Detail
    assert check.Formatted.Contains("// File header comment", StringComparison.Ordinal)
    assert check.Formatted.Contains("// Field comment", StringComparison.Ordinal)
    assert check.Formatted.Contains("// Method comment", StringComparison.Ordinal)
    assert check.Formatted.Contains("// Statement comment", StringComparison.Ordinal)
}

// ─── METAMORPHIC FORMATTER PRESERVATION DEBT RATCHET ──────────────────────────────────────────

func CheckCommentPreservedBefore(id: string, source: string, marker: string, targetToken: string): MetaDebtObservation {
    check := RunFormatSemanticCheck(source)
    markerIndex := check.Formatted.IndexOf(marker, StringComparison.Ordinal)
    targetIndex := check.Formatted.IndexOf(targetToken, StringComparison.Ordinal)
    placedBeforeTarget := markerIndex >= 0 && targetIndex >= 0 && markerIndex < targetIndex
    passed := check.Success && check.AstPreserved && check.Idempotent && placedBeforeTarget
    detail := check.Detail + ", markerIndex=" + markerIndex.ToString() + ", targetIndex=" + targetIndex.ToString()
    return new MetaDebtObservation(id, passed, detail)
}

func CheckIgnoreAttachmentAcrossImportSort(): MetaDebtObservation {
    id := "#312: // nlc:ignore stays attached to its import across import sorting"
    source := "// nlc:ignore NL010\nimport System.Text\nimport System\n\nfunc main() {\n    print \"hi\"\n}\n"
    check := RunFormatSemanticCheck(source)
    if !check.Success {
        return new MetaDebtObservation(id, false, check.Detail)
    }

    lines := MetaNormalizeLines(check.Formatted).Split('\n')
    ignoreLine := -1
    textImportLine := -1
    sysImportLine := -1
    i := 0
    while i < lines.Length {
        trimmed := lines[i].Trim()
        if trimmed == "// nlc:ignore NL010" {
            ignoreLine = i
        } else if trimmed == "import System.Text" {
            textImportLine = i
        } else if trimmed == "import System" {
            sysImportLine = i
        }
        i = i + 1
    }

    attached := ignoreLine >= 0 && textImportLine == ignoreLine + 1
    detail := "ignoreLine=" + ignoreLine.ToString() + ", sysImportLine=" + sysImportLine.ToString() + ", textImportLine=" + textImportLine.ToString()
    return new MetaDebtObservation(id, attached, detail)
}

func CheckUnaryMinusSpacing(): MetaDebtObservation {
    id := "#399: unary minus spacing - -b not rewritten to --b"
    source := "func DoubleNeg(b: int): int {\n    return - -b\n}\n"
    check := RunFormatSemanticCheck(source)
    hasDoubleDash := check.Formatted.Contains("--b", StringComparison.Ordinal)
    passed := check.Success && check.AstPreserved && check.Idempotent && !hasDoubleDash
    detail := check.Detail + ", hasDoubleDash=" + hasDoubleDash.ToString() + ", text=" + MetaNormalizeLines(check.Formatted).Replace("\n", "\\n")
    return new MetaDebtObservation(id, passed, detail)
}

func CheckCrlfPreservationViaCli(): MetaDebtObservation {
    id := "#497: nlc format preserves CRLF line endings"
    dir := MetaNewTempDir("fmt-crlf")
    try {
        filePath := MetaWriteFile(dir, "Sample.nl", "func Add(a: int, b: int): int {\r\n    return a+b\r\n}\r\n")
        run := MetaNlc("format " + MetaQuote(filePath), dir)
        after := File.ReadAllText(filePath)
        hasCrlf := after.Contains("\r\n", StringComparison.Ordinal)
        stripped := after.Replace("\r\n", "")
        hasBareLf := stripped.Contains("\n", StringComparison.Ordinal)
        passed := run.ExitCode == 0 && hasCrlf && !hasBareLf
        detail := "exit=" + run.ExitCode.ToString() + ", hasCrlf=" + hasCrlf.ToString() + ", hasBareLf=" + hasBareLf.ToString()
        return new MetaDebtObservation(id, passed, detail)
    } finally {
        MetaDeleteTempDir(dir)
    }
}

func CheckUtf8BomPreservationViaCli(): MetaDebtObservation {
    id := "#497: nlc format preserves UTF-8 BOM"
    dir := MetaNewTempDir("fmt-bom")
    try {
        filePath := Path.Combine(dir, "Sample.nl")
        utf8WithBom := new UTF8Encoding(true)
        File.WriteAllText(filePath, "func Add(a: int, b: int): int {\n    return a+b\n}\n", utf8WithBom)
        run := MetaNlc("format " + MetaQuote(filePath), dir)
        bytes := File.ReadAllBytes(filePath)
        hasBom := bytes.Length >= 3 && bytes[0] == 239 && bytes[1] == 187 && bytes[2] == 191
        passed := run.ExitCode == 0 && hasBom
        detail := "exit=" + run.ExitCode.ToString() + ", hasBom=" + hasBom.ToString() + ", len=" + bytes.Length.ToString()
        return new MetaDebtObservation(id, passed, detail)
    } finally {
        MetaDeleteTempDir(dir)
    }
}

test "formatter semantic, comment, and encoding preservation debt ratchet" {
    observations := new List<MetaDebtObservation>()

    observations.Add(CheckCommentPreservedBefore(
        "#310/#311: comments preserved inside enum",
        "enum Color {\n    // primary red\n    Red,\n    // primary blue\n    Blue\n}\n",
        "// primary red",
        "Red"
    ))

    observations.Add(CheckCommentPreservedBefore(
        "#310/#311: comments preserved inside union",
        "union Shape {\n    // round shape\n    Circle { radius: double }\n    // square shape\n    Square { side: double }\n}\n",
        "// round shape",
        "Circle"
    ))

    observations.Add(CheckCommentPreservedBefore(
        "#310/#311: comments preserved inside match",
        "func Describe(x: int): string {\n    return match x {\n        // first arm\n        1 => \"one\",\n        _ => \"other\"\n    }\n}\n",
        "// first arm",
        "1 =>"
    ))

    observations.Add(CheckCommentPreservedBefore(
        "#310/#311: comments preserved inside switch",
        "func DescribeSwitch(x: int): string {\n    switch x {\n        // case one\n        case 1 => {\n            return \"one\"\n        }\n        default => {\n            return \"other\"\n        }\n    }\n}\n",
        "// case one",
        "case 1 =>"
    ))

    observations.Add(CheckIgnoreAttachmentAcrossImportSort())
    observations.Add(CheckUnaryMinusSpacing())
    observations.Add(CheckCrlfPreservationViaCli())
    observations.Add(CheckUtf8BomPreservationViaCli())

    // Exact-match auto-shrink debt ratchet: every entry fails today against Formatter / Cli.dll.
    // Fixing any item fails this test until the item is removed here and promoted to a green test.
    expectedDebt: string[] = [
        "#310/#311: comments preserved inside enum",
        "#310/#311: comments preserved inside union",
        "#310/#311: comments preserved inside match",
        "#310/#311: comments preserved inside switch",
        "#312: // nlc:ignore stays attached to its import across import sorting",
        "#399: unary minus spacing - -b not rewritten to --b",
        "#497: nlc format preserves CRLF line endings",
        "#497: nlc format preserves UTF-8 BOM"
    ]
    AssertExactDebtRatchet("FormatterInvariants", expectedDebt, observations)
}
