namespace NSharpLang.Compiler.CodeIntelligence

import System
import System.Collections.Generic
import System.IO
import NSharpLang.Compiler
import NSharpLang.Compiler.Ast


// THE DIAGNOSTICS — every squiggle the IDE publishes and every row `nlc check` and `query
// diagnostics` print, assembled from the two INDEPENDENT sources the project has.
//
// COMPILER ERRORS COME FIRST, LINT DIAGNOSTICS SECOND, AND THE ORDER IS THE ANSWER. The list is not
// re-sorted anywhere: a consumer reading the first row is reading the first compiler error, and only
// once those run out does it reach lint.
//
// THE TWO SOURCES DISAGREE ABOUT THE DOCS URL ON PURPOSE. A compiler error carries whatever
// `DocsUrl` the error itself set — including NOTHING — while a lint diagnostic ALWAYS gets one from
// the catalog. `FromCompilerError` (the `nlc check` entry) is the third shape: it falls back to the
// catalog when the error carries no URL of its own. Three arms, three answers, and the difference
// between the first and the third is the one line that separates them.
//
// SHADOWING IS SUPPRESSED IN ONE DIRECTION ONLY. When the compiler already reported a shadowed
// declaration in a file, that file's LINT shadowing diagnostics are dropped so the same fact is not
// stated twice — but the compiler error is never dropped in favour of the lint one, and a file with
// no compiler shadowing error keeps every lint row it earned.
//
// THE DISK READ IS ORDERED BEFORE THE COMPILATION-UNIT LOOKUP AND THAT ORDER IS OBSERVABLE. A source
// file that is listed but never parsed still has its text read (and its `.editorconfig` resolved)
// before the walk discovers there is no unit to lint, so a file deleted between analysis and this
// call throws rather than being skipped.
class CodeIntelligenceDiagnostics {
    static func Build(projectRoot: string, allErrors: IReadOnlyList<CompilerError>, sourceFiles: IReadOnlyList<string>, compilationUnits: IReadOnlyDictionary<string, CompilationUnit>, sourceTexts: IReadOnlyDictionary<string, string>, fileFilter: string?): List<DiagnosticResult> {
        return BuildWithLintFiles(projectRoot, allErrors, sourceFiles, compilationUnits, sourceTexts, fileFilter, null)
    }

    static func BuildWithLintFiles(projectRoot: string, allErrors: IReadOnlyList<CompilerError>, sourceFiles: IReadOnlyList<string>, compilationUnits: IReadOnlyDictionary<string, CompilationUnit>, sourceTexts: IReadOnlyDictionary<string, string>, fileFilter: string?, sourceFilesToLint: IReadOnlyList<string>?): List<DiagnosticResult> {
        results := new List<DiagnosticResult>()
        filesWithCompilerShadowingErrors := CompilerShadowingErrorFiles(allErrors, projectRoot)

        for error in allErrors {
            errorFile := error.FileName ?? "unknown"
            if fileFilter == null || CodeIntelligenceResultKernels.MatchesFilePath(errorFile, fileFilter) {
                results.Add(FromProjectError(error, projectRoot, errorFile, sourceTexts))
            }
        }

        lintDiagnostics := LintDiagnosticsWithFiles(projectRoot, sourceFiles, compilationUnits, sourceTexts, fileFilter, sourceFilesToLint)
        if filesWithCompilerShadowingErrors.Count > 0 {
            lintDiagnostics = CodeIntelligenceResultKernels.SuppressLintShadowingDiagnosticResults(lintDiagnostics, filesWithCompilerShadowingErrors)
        }

        for lintDiagnostic in lintDiagnostics {
            results.Add(lintDiagnostic)
        }

        return CodeIntelligenceResultKernels.DeduplicateDiagnosticsPreservingOrderResults(results)
    }

    // The suppression list is built from EVERY compiler error, not the filtered ones: a `--file`
    // query still suppresses using the whole project's shadowing errors.
    static func CompilerShadowingErrorFiles(allErrors: IReadOnlyList<CompilerError>, projectRoot: string): List<string> {
        files := new List<string>()

        for error in allErrors {
            errorFileName := error.FileName
            if error.Code == ErrorCode.ShadowedDeclaration && errorFileName != null && !String.IsNullOrWhiteSpace(errorFileName) {
                files.Add(CodeIntelligenceSourceDoor.RelativePath(projectRoot, errorFileName))
            }
        }

        return files
    }

    // ── The three DiagnosticResult shapes ───────────────────────────────

    // A PROJECT error, as `GetDiagnostics` reports it: the snippet falls back to the source line
    // through the FULL-PATH source-text door (which reads from disk when the text is not cached), and
    // the docs URL is whatever the error carried — `null` included.
    static func FromProjectError(error: CompilerError, projectRoot: string, errorFile: string, sourceTexts: IReadOnlyDictionary<string, string>): DiagnosticResult {
        snippet := error.SourceSnippet
        if String.IsNullOrWhiteSpace(snippet) && error.Line > 0 {
            snippet = CodeIntelligenceSourceDoor.SourceLine(CodeIntelligenceSourceDoor.SourceText(sourceTexts, errorFile), error.Line)
        }

        result := new DiagnosticResult(error.DiagnosticId, SeverityText(error.Severity), error.Message, CodeIntelligenceSourceDoor.RelativePath(projectRoot, errorFile), error.Line, error.Column, error.Length, snippet, error.HumanExplanation, error.Suggestion ?? CodeIntelligenceDisplayText.FormatSuggestions(error.Suggestions), error.ContextualHint, error.ExpectedType, error.ActualType, error.DocsUrl)
        result.InternalError = error.InternalFault
        return result
    }

    // A LINT diagnostic. Its length is never zero — a zero-width span is widened to one column so the
    // squiggle is visible — it carries no explanation, hint or type pair at all, and its docs URL
    // always comes from the catalog.
    static func FromLintDiagnostic(diagnostic: Diagnostic, projectRoot: string, sourceFile: string, source: string?): DiagnosticResult {
        return new DiagnosticResult(diagnostic.Code, LintSeverityText(diagnostic.Severity), diagnostic.Message, CodeIntelligenceSourceDoor.RelativePath(projectRoot, sourceFile), diagnostic.Location.Line, diagnostic.Location.Column, Math.Max(diagnostic.Length, 1), CodeIntelligenceSourceDoor.SourceLine(source, diagnostic.Location.Line), null, diagnostic.Suggestion, null, null, null, DiagnosticCatalog.DocsUrlFor(diagnostic.Code))
    }

    // ── The lint walk ───────────────────────────────────────────────────
    static func LintDiagnostics(projectRoot: string, sourceFiles: IReadOnlyList<string>, compilationUnits: IReadOnlyDictionary<string, CompilationUnit>, sourceTexts: IReadOnlyDictionary<string, string>, fileFilter: string?): List<DiagnosticResult> {
        return LintDiagnosticsWithFiles(projectRoot, sourceFiles, compilationUnits, sourceTexts, fileFilter, null)
    }

    static func LintDiagnosticsWithFiles(projectRoot: string, sourceFiles: IReadOnlyList<string>, compilationUnits: IReadOnlyDictionary<string, CompilationUnit>, sourceTexts: IReadOnlyDictionary<string, string>, fileFilter: string?, sourceFilesToLint: IReadOnlyList<string>?): List<DiagnosticResult> {
        results := new List<DiagnosticResult>()

        fileIndex := 0
        while fileIndex < sourceFiles.Count {
            sourceFile := sourceFiles[fileIndex]
            fileIndex = fileIndex + 1

            fullPath := Path.GetFullPath(sourceFile)
            if sourceFilesToLint != null && !ContainsFullPath(sourceFilesToLint, fullPath) {
                continue
            }
            if fileFilter != null && !CodeIntelligenceResultKernels.MatchesFilePath(fullPath, fileFilter) {
                continue
            }

            source := ""
            if !sourceTexts.TryGetValue(fullPath, out source) || source == null {
                source = File.ReadAllText(fullPath)
            }

            // The linter's configuration is per FILE, not per project: each file resolves the
            // `.editorconfig` nearest its own directory, and the project root is only the fallback
            // for a path with no directory at all.
            fileDir := Path.GetDirectoryName(fullPath) ?? projectRoot
            linter := new Linter(LinterConfig.FromEditorConfig(fileDir))

            // The presence test and the read are separate on purpose: a `TryGetValue` out local stays
            // nullable to the checker on the true arm, and the linter's parameter is not.
            if !compilationUnits.ContainsKey(fullPath) {
                continue
            }

            diagnostics := linter.Lint(compilationUnits[fullPath], fullPath, source)
            diagnosticIndex := 0
            while diagnosticIndex < diagnostics.Count {
                results.Add(FromLintDiagnostic(diagnostics[diagnosticIndex], projectRoot, fullPath, source))
                diagnosticIndex = diagnosticIndex + 1
            }
        }

        return results
    }

    private static func ContainsFullPath(sourceFiles: IReadOnlyList<string>, fullPath: string): bool {
        for sourceFile in sourceFiles {
            if string.Equals(Path.GetFullPath(sourceFile), fullPath, StringComparison.OrdinalIgnoreCase) {
                return true
            }
        }
        return false
    }

    // `nlc check`'s OWN entry, and the third of the three DiagnosticResult shapes. It differs from
    // `FromProjectError` in exactly two places, and both are contracts: the snippet is looked up on
    // the error's RAW file string rather than through the full-path door (so a relative error file
    // finds nothing rather than reading from disk), and the docs URL FALLS BACK to the catalog when
    // the error carries none. A NULL dictionary is not an empty one: it skips the lookup entirely,
    // which leaves a blank-but-present snippet UNTOUCHED where an empty dictionary would blank it.
    static func FromCompilerError(error: CompilerError, projectRoot: string, sourceTexts: IReadOnlyDictionary<string, string>?): DiagnosticResult {
        errorFile := error.FileName ?? "unknown"
        snippet := error.SourceSnippet
        if String.IsNullOrWhiteSpace(snippet) && error.Line > 0 && sourceTexts != null {
            errorSource := ""
            sourceTexts.TryGetValue(errorFile, out errorSource)
            snippet = CodeIntelligenceSourceDoor.SourceLine(errorSource, error.Line)
        }

        result := new DiagnosticResult(error.DiagnosticId, SeverityText(error.Severity), error.Message, CodeIntelligenceSourceDoor.RelativePath(projectRoot, errorFile), error.Line, error.Column, error.Length, snippet, error.HumanExplanation, error.Suggestion ?? CodeIntelligenceDisplayText.FormatSuggestions(error.Suggestions), error.ContextualHint, error.ExpectedType, error.ActualType, error.DocsUrl ?? DiagnosticCatalog.DocsUrlFor(error.DiagnosticId))
        result.InternalError = error.InternalFault
        return result
    }

    // ── The two severity renderings, which are NOT the same map ─────────
    // A compiler error has two levels and anything that is not an error is a warning; a lint
    // diagnostic has three, and its third is `info`. The strings are the JSON contract.
    static func SeverityText(severity: ErrorSeverity): string {
        if severity == ErrorSeverity.Error {
            return "error"
        }
        if severity == ErrorSeverity.Warning {
            return "warning"
        }
        return "info"
    }

    static func LintSeverityText(severity: DiagnosticSeverity): string {
        if severity == DiagnosticSeverity.Error {
            return "error"
        }
        if severity == DiagnosticSeverity.Warning {
            return "warning"
        }
        return "info"
    }
}
