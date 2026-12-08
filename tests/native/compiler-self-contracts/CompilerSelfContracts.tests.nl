namespace NSharpLang.CompilerSelfContracts.Tests

import System
import System.Collections.Generic
import System.IO

// Compiler Source Self-Contract & Forbidden-Pattern Guard (GitHub #499).
//
// Enforces 7 structural footgun contracts across product `.nl` sources under `src/` using
// exact per-file auto-shrink ratchets (`"<relativePath>|<count>"`). Any new violation fails
// immediately; any fixed violation fails with `"shrunk — update ratchet!"` so technical debt
// strictly decreases over time.

test "Rule 1 (#480): no new CustomAttributeBuilder in src/" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    files := CompilerSelfContractScanner.CollectProductFiles(root, ["src/"])
    assert files.Count >= 500, "Expected >= 500 product .nl files under src/, found " + files.Count.ToString()

    observed := CompilerSelfContractScanner.ScanFilesWithRegex(
        root,
        files,
        CompilerSelfContractScanner.CustomAttributeBuilderPattern()
    )

    ratchet := [
        "src/NSharpLang.Compiler.Plan/ColumnarParameterDefaultEmitter.nl|1",
        "src/NSharpLang.Compiler.Plan/ColumnarParameterDefaultValue.nl|1"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R1-no-custom-attribute-builder",
        "CustomAttributeBuilder crashes under NativeAOT (#480); emit raw attribute blobs via ColumnarAttributeBlobs instead.",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

test "Rule 2 (#480, #489): no runtime-only Enum/Nullable reflection APIs in Semantics, Model, or Plan" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    files := CompilerSelfContractScanner.CollectProductFiles(root, [
        "src/NSharpLang.Compiler.Core/Semantics/",
        "src/NSharpLang.Compiler.Model/",
        "src/NSharpLang.Compiler.Plan/"
    ])
    assert files.Count >= 100, "Expected >= 100 product .nl files in Semantics/Model/Plan, found " + files.Count.ToString()

    observed := CompilerSelfContractScanner.ScanFilesWithRegex(
        root,
        files,
        CompilerSelfContractScanner.RuntimeOnlyEnumOrNullablePattern()
    )

    ratchet := [
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerAssignment.nl|1",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerAttributeValidator.nl|2",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerLiteralExpressions.nl|1",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerLoopSequence.nl|1",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerOperatorExpressions.nl|2",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerPassThroughOperands.nl|1",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerPatternShapes.nl|2",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerVariableDeclaration.nl|1",
        "src/NSharpLang.Compiler.Model/AnalyzerConversionFacts.nl|1",
        "src/NSharpLang.Compiler.Model/NullState.nl|1",
        "src/NSharpLang.Compiler.Model/TypeInfoIdentityFacts.nl|1",
        "src/NSharpLang.Compiler.Plan/ColumnarConstructionPlanner.nl|3",
        "src/NSharpLang.Compiler.Plan/ColumnarDefinitions.nl|2",
        "src/NSharpLang.Compiler.Plan/ColumnarGenericConstraintPlanner.nl|1",
        "src/NSharpLang.Compiler.Plan/ColumnarParameterDefaultEmitter.nl|6",
        "src/NSharpLang.Compiler.Plan/ColumnarParameterDefaultValue.nl|1",
        "src/NSharpLang.Compiler.Plan/ColumnarRuntimeGenericMethodResolver.nl|1"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R2-no-runtime-enum-or-nullable-reflection",
        "Enum.GetUnderlyingType/IsDefined/Parse and Nullable.GetUnderlyingType throw on MetadataLoadContext RoType (#480, #489).",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

test "Rule 3 (#489): no == or != typeof(object|int) identity comparisons in Semantics" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    files := CompilerSelfContractScanner.CollectProductFiles(root, [
        "src/NSharpLang.Compiler.Core/Semantics/"
    ])
    assert files.Count >= 30, "Expected >= 30 product .nl files in Semantics, found " + files.Count.ToString()

    observed := CompilerSelfContractScanner.ScanFilesWithRegex(
        root,
        files,
        CompilerSelfContractScanner.TypeofObjectOrIntIdentityPattern()
    )

    ratchet := [
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerArrayLiteral.nl|1",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerAttributeValidator.nl|1",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerMemberAccess.nl|1",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerOperatorExpressions.nl|1",
        "src/NSharpLang.Compiler.Core/Semantics/AnalyzerPatternShapes.nl|3"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R3-no-typeof-object-or-int-identity-in-semantics",
        "Comparing MetadataLoadContext RoType against typeof(object)/typeof(int) fails reference identity (#489); compare FullName or type facts instead.",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

test "Rule 4 (#470, #473): no raw FieldBuilder/MethodBuilder/ConstructorBuilder passed directly to field/member IL emits" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    targets := [
        "src/NSharpLang.Compiler.Emit/ColumnarEventMemberEmitter.nl",
        "src/NSharpLang.Compiler.Emit/ColumnarIteratorRealization.nl",
        "src/NSharpLang.Compiler.Plan/ColumnarAutoPropertyEmitter.nl"
    ]

    observed := new Dictionary<string, int>(StringComparer.Ordinal)
    for relative in targets {
        fullPath := Path.Combine(root, relative)
        assert File.Exists(fullPath), "Expected target file to exist: " + relative
        lines := File.ReadAllLines(fullPath)
        count := CompilerSelfContractScanner.CountRawBuilderTokenEmits(lines)
        if count > 0 {
            observed[relative] = count
        }
    }

    ratchet := [
        "src/NSharpLang.Compiler.Emit/ColumnarEventMemberEmitter.nl|4",
        "src/NSharpLang.Compiler.Emit/ColumnarIteratorRealization.nl|2",
        "src/NSharpLang.Compiler.Plan/ColumnarAutoPropertyEmitter.nl|4"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R4-no-raw-builder-token-emit",
        "Bind open-generic FieldBuilder/MethodBuilder/ConstructorBuilder via ColumnarSourceSelfInstantiation.BindField or TypeBuilder.GetField before emitting IL (#470, #473).",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

test "Rule 5 (#486): no new NullabilityInfoContext outside dedicated cache/factory in src/" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    files := CompilerSelfContractScanner.CollectProductFiles(root, ["src/"])
    assert files.Count >= 500, "Expected >= 500 product .nl files under src/, found " + files.Count.ToString()

    observed := CompilerSelfContractScanner.ScanFilesWithRegex(
        root,
        files,
        CompilerSelfContractScanner.NewNullabilityInfoContextPattern()
    )

    ratchet := [
        "src/NSharpLang.Compiler.Model/NullabilityMetadataReflection.nl|1"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R5-no-new-nullability-info-context",
        "Do not instantiate NullabilityInfoContext per call site (#486); route through a dedicated cache/factory.",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

test "Rule 6a (#494): no cmd /c shell invocations in Driver or Compiler" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    files := CompilerSelfContractScanner.CollectProductFiles(root, [
        "src/NSharpLang.Compiler.Driver/",
        "src/NSharpLang.Compiler/"
    ])
    assert files.Count >= 30, "Expected >= 30 product .nl files in Driver/Compiler, found " + files.Count.ToString()

    observed := CompilerSelfContractScanner.ScanFilesWithRegex(
        root,
        files,
        CompilerSelfContractScanner.CmdShellInvocationPattern()
    )

    ratchet := [
        "src/NSharpLang.Compiler.Driver/CleanCommand.nl|1",
        "src/NSharpLang.Compiler.Driver/DocCommandKernels.nl|1"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R6a-no-cmd-shell-invocation",
        "Avoid spawning cmd /c (OS command injection hazard, #494); use managed APIs or ProcessStartInfo.ArgumentList.",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

test "Rule 6b (#493): no non-atomic File.WriteAllText in Driver or Compiler" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    files := CompilerSelfContractScanner.CollectProductFiles(root, [
        "src/NSharpLang.Compiler.Driver/",
        "src/NSharpLang.Compiler/"
    ])
    assert files.Count >= 30, "Expected >= 30 product .nl files in Driver/Compiler, found " + files.Count.ToString()

    observed := CompilerSelfContractScanner.ScanFilesWithRegex(
        root,
        files,
        CompilerSelfContractScanner.FileWriteAllTextPattern()
    )

    ratchet := [
        "src/NSharpLang.Compiler.Driver/AddCommand.nl|1",
        "src/NSharpLang.Compiler.Driver/CompilationReferenceResolver.nl|1",
        "src/NSharpLang.Compiler.Driver/DaemonClient.nl|1",
        "src/NSharpLang.Compiler.Driver/DaemonExecClient.nl|2",
        "src/NSharpLang.Compiler.Driver/DaemonProtocolKernels.nl|1",
        "src/NSharpLang.Compiler.Driver/DaemonServer.nl|1",
        "src/NSharpLang.Compiler.Driver/DaemonWarmup.nl|1",
        "src/NSharpLang.Compiler.Driver/DependencyManifestWriter.nl|1",
        "src/NSharpLang.Compiler.Driver/InitCommand.nl|3",
        "src/NSharpLang.Compiler.Driver/RemoveCommand.nl|1",
        "src/NSharpLang.Compiler.Driver/RestoreCommand.nl|1",
        "src/NSharpLang.Compiler.Driver/TidyCommand.nl|1",
        "src/NSharpLang.Compiler.Driver/UpdateCommand.nl|1",
        "src/NSharpLang.Compiler/DocCommand.nl|2",
        "src/NSharpLang.Compiler/FixCommand.nl|1",
        "src/NSharpLang.Compiler/ProgramCommands.nl|7"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R6b-no-non-atomic-file-write-all-text",
        "Use atomic temp-file + move writes instead of direct File.WriteAllText (#493).",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

test "Rule 7a (#484): no 6-argument new ParserState omitting source in src/" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    files := CompilerSelfContractScanner.CollectProductFiles(root, ["src/"])
    assert files.Count >= 500, "Expected >= 500 product .nl files under src/, found " + files.Count.ToString()

    observed := CompilerSelfContractScanner.ScanFilesForSixArgParserState(root, files)

    ratchet := [
        "src/NSharpLang.Compiler.Syntax/ColumnarParserColumnarFunctionKernels.nl|2",
        "src/NSharpLang.Compiler.Syntax/ColumnarParserColumnarNominalKernels.nl|1",
        "src/NSharpLang.Compiler.Syntax/ColumnarParserColumnarStructKernels.nl|1",
        "src/NSharpLang.Compiler.Syntax/ColumnarParserMemberKernels.nl|1",
        "src/NSharpLang.Compiler.Syntax/ColumnarParserSignatureKernels.nl|3",
        "src/NSharpLang.Compiler.Syntax/ColumnarParserTypeBodyKernels.nl|1"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R7a-no-six-arg-parser-state",
        "Pass the 7th `source` argument to new ParserState(...) so compacted-stream newline checks have source text (#484).",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

test "Rule 7b (#484): no == 136 or != 136 newline-kind checks in compacted-stream kernels" {
    root := CompilerSelfContractScanner.RepositoryRoot()
    targets := new List<string>()
    targets.Add("src/NSharpLang.Compiler.Syntax/ColumnarParserColumnarFunctionKernels.nl")
    targets.Add("src/NSharpLang.Compiler.Syntax/ColumnarParserStatementKernels.nl")

    for relative in targets {
        assert File.Exists(Path.Combine(root, relative)), "Expected compacted-stream kernel file to exist: " + relative
    }

    observed := CompilerSelfContractScanner.ScanFilesWithRegex(
        root,
        targets,
        CompilerSelfContractScanner.NewlineKind136Pattern()
    )

    ratchet := [
        "src/NSharpLang.Compiler.Syntax/ColumnarParserColumnarFunctionKernels.nl|2",
        "src/NSharpLang.Compiler.Syntax/ColumnarParserStatementKernels.nl|6"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R7b-no-newline-kind-136-in-compacted-stream-kernels",
        "Compacted token streams strip newline tokens (kind 136); check line breaks via source spans instead (#484).",
        observed,
        ratchet
    )
    assert failures.Count == 0, string.Join("\n", failures)
}

// --- Self-tests of the scanner and auto-shrink ratchet machinery ---

test "self-test: unlisted violation fails with file, count, and rule id" {
    observed := new Dictionary<string, int>(StringComparer.Ordinal)
    observed["src/NSharpLang.Compiler.Plan/NewOffender.nl"] = 2

    ratchet := [
        "src/NSharpLang.Compiler.Plan/Existing.nl|1"
    ]
    observed["src/NSharpLang.Compiler.Plan/Existing.nl"] = 1

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R1-test-rule",
        "Banned API.",
        observed,
        ratchet
    )
    assert failures.Count == 1, "Expected 1 failure, got " + failures.Count.ToString()
    message := failures[0]
    assert message.Contains("R1-test-rule"), message
    assert message.Contains("src/NSharpLang.Compiler.Plan/NewOffender.nl"), message
    assert message.Contains("observed 2"), message
}

test "self-test: increased count in a ratcheted file fails as a regression" {
    observed := new Dictionary<string, int>(StringComparer.Ordinal)
    observed["src/NSharpLang.Compiler.Plan/Existing.nl"] = 3

    ratchet := [
        "src/NSharpLang.Compiler.Plan/Existing.nl|2"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R2-test-rule",
        "Banned API.",
        observed,
        ratchet
    )
    assert failures.Count == 1, "Expected 1 failure, got " + failures.Count.ToString()
    message := failures[0]
    assert message.Contains("R2-test-rule"), message
    assert message.Contains("REGRESSION"), message
    assert message.Contains("src/NSharpLang.Compiler.Plan/Existing.nl"), message
    assert message.Contains("observed 3"), message
}

test "self-test: fixed violation (partial drop or drop to zero) fails with shrunk — update ratchet!" {
    observed := new Dictionary<string, int>(StringComparer.Ordinal)
    observed["src/NSharpLang.Compiler.Plan/PartialFix.nl"] = 1

    ratchet := [
        "src/NSharpLang.Compiler.Plan/PartialFix.nl|3",
        "src/NSharpLang.Compiler.Plan/FullyFixed.nl|2"
    ]

    failures := CompilerSelfContractScanner.EvaluateRatchet(
        "R3-test-rule",
        "Banned API.",
        observed,
        ratchet
    )
    assert failures.Count == 2, "Expected 2 shrink failures, got " + failures.Count.ToString()
    assert failures[0].Contains("PartialFix.nl"), failures[0]
    assert failures[0].Contains("shrunk — update ratchet!"), failures[0]
    assert failures[1].Contains("FullyFixed.nl"), failures[1]
    assert failures[1].Contains("shrunk — update ratchet!"), failures[1]
}

test "self-test: comments mentioning banned APIs are ignored while live code and strings with // are scanned" {
    lines := [
        "// Never call new CustomAttributeBuilder(ctor, args) because NativeAOT crashes",
        "   // Enum.GetUnderlyingType(t) and Nullable.GetUnderlyingType(t) and File.WriteAllText(p, s)",
        "url := \"https://example.com\" // new CustomAttributeBuilder(ctor, args)",
        "x := \"http://ok\"; File.WriteAllText(path, x) // trailing comment with File.WriteAllText(a, b)"
    ]

    assert CompilerSelfContractScanner.CountRegexMatchesInLines(lines, CompilerSelfContractScanner.CustomAttributeBuilderPattern()) == 0
    assert CompilerSelfContractScanner.CountRegexMatchesInLines(lines, CompilerSelfContractScanner.RuntimeOnlyEnumOrNullablePattern()) == 0
    assert CompilerSelfContractScanner.CountRegexMatchesInLines(lines, CompilerSelfContractScanner.FileWriteAllTextPattern()) == 1
}

test "self-test: ParserState counter flags 6-arg calls (single and multi-line) and ignores 7-arg calls and comments" {
    lines := [
        "// st := new ParserState(0, 0, 0, 0, 0, 0)",
        "st1 := new ParserState(a + 1, 0, 0, 0, 0, 0)",
        "st2 := new ParserState(",
        "    scan, nodeCursor, childCursor,",
        "    0, 0, 0",
        ")",
        "st3 := new ParserState(start, 0, 0, 0, 0, 0, source)",
        "st4 := new ParserState(Foo(1, 2), bar[0], 0, 0, 0, 0, source)"
    ]

    assert CompilerSelfContractScanner.CountSixArgParserStateCalls(lines) == 2
}

test "self-test: raw builder token emit detector catches raw FieldBuilder/fields[0]/continuationField and allows BindField/memberFields" {
    lines := [
        "static func BadProp(il: ILGenerator, backingField: FieldBuilder) {",
        "    // il.Emit(OpCodes.Ldfld, backingField)",
        "    il.Emit(OpCodes.Ldfld, backingField)",
        "    il.Emit(OpCodes.Stfld, ColumnarSourceSelfInstantiation.BindField(backingField))",
        "}",
        "static func GoodProp(il: ILGenerator, backingField: FieldBuilder) {",
        "    bound := ColumnarSourceSelfInstantiation.BindField(backingField)",
        "    il.Emit(OpCodes.Ldfld, bound)",
        "}",
        "static func IteratorBody(ctorIl: ILGenerator) {",
        "    ctorIl.Emit(OpCodes.Stfld, memberFields[0])",
        "    ctorIl.Emit(OpCodes.Stfld, fields[0])",
        "    ctorIl.Emit(OpCodes.Stfld, continuationField)",
        "}"
    ]

    assert CompilerSelfContractScanner.CountRawBuilderTokenEmits(lines) == 3
}
