namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.IO
import System.Text
import System.Threading

func ParserAgreementRepository(): string {
    current: string? = AppContext.BaseDirectory
    while current != null {
        if Directory.Exists(Path.Combine(current, "examples")) && Directory.Exists(Path.Combine(current, "tests", "native")) {
            return current
        }
        current = Path.GetDirectoryName(current)
    }
    throw new InvalidOperationException("Could not find the examples and native test corpus from " + AppContext.BaseDirectory)
}

func ParserAgreementSources(directory: string, files: List<string>) {
    for path in Directory.GetFiles(directory, "*.nl") {
        files.Add(path)
    }
    for subdirectory in Directory.GetDirectories(directory) {
        name := Path.GetFileName(subdirectory)
        if name != null && name != "bin" && name != "obj" && !name.StartsWith(".", StringComparison.Ordinal) {
            ParserAgreementSources(subdirectory, files)
        }
    }
}

func VerifyParserAgreement(source: string, path: string, root: string, expectValid: bool = true) {
    recovered := ColumnarParserRecovery.ParseFileAst(source, path)
    sources := new List<string>()
    sources.Add(source)
    paths := new List<string>()
    paths.Add(path)
    ColumnarDeclineTrace.Reset()
    program: ColumnarProgramInput = null
    emitted := ColumnarProgramInputBuilder.TryBuildMultiFile(sources, paths, root, out program, 1)
    recoveryAccepted := recovered.Errors.Count == 0
    if recoveryAccepted != expectValid || emitted != expectValid {
        reasons := new StringBuilder()
        for error in recovered.Errors {
            reasons.Append(" recovery: ")
            reasons.Append(error.Message)
        }
        for decline in ColumnarDeclineTrace.Snapshot() {
            reasons.Append(" emit: ")
            reasons.Append(decline.SiteId)
        }
        throw new InvalidOperationException(path + " expected both parser verdicts to be " + expectValid.ToString() + ", got recovering=" + recoveryAccepted.ToString() + " and emit=" + emitted.ToString() + "." + reasons.ToString())
    }
}

test "the recovering and emit parsers both accept every example and native test source file" {
    root := ParserAgreementRepository()
    examples := new List<string>()
    ParserAgreementSources(Path.Combine(root, "examples"), examples)
    assert examples.Count > 0
    nativeTests := new List<string>()
    ParserAgreementSources(Path.Combine(root, "tests", "native"), nativeTests)
    assert nativeTests.Count > 0
    for path in examples {
        VerifyParserAgreement(File.ReadAllText(path), path, root)
    }
    for path in nativeTests {
        VerifyParserAgreement(File.ReadAllText(path), path, root)
    }
}

test "the recovering and emit parsers agree on generated wide and deeply nested valid source" {
    root := ParserAgreementRepository()
    failure: Exception? = null
    work: ThreadStart = () => {
        try {
            directory := Path.Combine(root, "tests", "native")
            repeated := new StringBuilder("func main() {\n    x := 0\n")
            chain := new StringBuilder("func main() {\n    x := 1\n    if x == 0 { print 0 }")
            nested := new StringBuilder("func main() {\n    print ")
            index := 0
            while index < 1000 {
                repeated.Append("    x = x + 1\n")
                chain.Append(" else if x == " + (index + 1).ToString() + " { print 1 }")
                index = index + 1
            }
            index = 0
            while index < 510 {
                nested.Append("(")
                index = index + 1
            }
            nested.Append("1")
            index = 0
            while index < 510 {
                nested.Append(")")
                index = index + 1
            }
            VerifyParserAgreement(repeated.Append("    print x\n}").ToString(), Path.Combine(directory, "RepeatedAssignments.nl"), root)
            VerifyParserAgreement(chain.Append("\n}").ToString(), Path.Combine(directory, "ElseIfChain.nl"), root)
            VerifyParserAgreement(nested.Append("\n}").ToString(), Path.Combine(directory, "NestedExpressions.nl"), root)
        } catch ex: Exception {
            failure = ex
        }
    }
    worker := new Thread(work, 64 * 1024 * 1024)
    worker.Start()
    worker.Join()
    if failure != null {
        throw failure
    }
}


test "the recovering and emit parsers both reject a dangling operator and an incomplete signature" {
    root := ParserAgreementRepository()
    VerifyParserAgreement("func main() { print 1 + }", Path.Combine(root, "DanglingOperator.nl"), root, false)
    VerifyParserAgreement("func main( {\n", Path.Combine(root, "BadSignature.nl"), root, false)
}
