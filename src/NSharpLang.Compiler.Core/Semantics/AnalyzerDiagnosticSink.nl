namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import NSharpLang.Compiler.CodeIntelligence


// The analyzer's diagnostic sink: the single authority for turning a semantic finding into a
// `CompilerError` and appending it to the analysis's error list.
//
// The list is handed in by ARGUMENT rather than owned, exactly as `BindingMap` and `SemanticModel`
// are. That matters for ORDER: `_errors` is one list whose order IS the reported order, and every
// producer — the semantic walks that have moved to N# and the shell members that have not yet —
// appends to the same instance, so a report's position among its neighbours is unchanged by which
// side of the boundary produced it.
//
// The snippet is resolved the same way for every diagnostic: the analysed file's own source text
// when the caller supplied one, and otherwise the project snapshot's copy of the current file (the
// unsaved-editor-buffer path). A diagnostic with no text and a diagnostic at line 0 both carry no
// snippet, which is what makes `AnalyzerDiagnostics.Create` fall back to the detail-only shape.
class AnalyzerDiagnosticSink {
    errorsValue: List<CompilerError>
    projectSourcesValue: AnalyzerProjectSourceProvider
    currentFilePathValue: string?
    sourceTextValue: string?
    // NL010's ledger, for the one report that is also a USE: a name a namespace declared and refused.
    importUsageCreditValue: AnalyzerImportUsageCredit?
    // The reports that are a `return` value failing to convert to the enclosing body's return type.
    // Held by identity: a withdrawn report is never in the list again, so a stale entry matches nothing.
    returnConversionFailuresValue: List<CompilerError>

    CurrentFilePath: string? => currentFilePathValue

    // HOW MANY DIAGNOSTICS HAVE BEEN REPORTED SO FAR. The statement-level expression family compares
    // this against the count it captured before an expression walk ran, so that anything the walk
    // itself reported silences the statement's own later reports — a bare call that failed to
    // resolve must not ALSO be told it "has no effect". The sink owns the list, so the count is its
    // own answer rather than something a driver has to carry across the boundary.
    ErrorCount: int => errorsValue.Count

    constructor(errors: List<CompilerError>, projectSources: AnalyzerProjectSourceProvider) {
        errorsValue = errors
        projectSourcesValue = projectSources
        currentFilePathValue = null
        sourceTextValue = null
        importUsageCreditValue = null
        returnConversionFailuresValue = new List<CompilerError>()
    }

    func SetImportUsageCredit(credit: AnalyzerImportUsageCredit?) {
        importUsageCreditValue = credit
    }

    // One call per analysis, from the same reset block that sets the analyzer's current file.
    func BeginAnalysis(filePath: string?, sourceText: string?) {
        currentFilePathValue = filePath
        sourceTextValue = sourceText
    }

    // THE ANALYSED FILE'S TEXT, resolved once and the same way for every reader: the caller's own
    // text when it supplied one, otherwise the project snapshot's copy of the current file (the
    // unsaved-editor-buffer path). `AnalyzerDiagnosticSpans` reads it through this door so that a
    // diagnostic's SPAN and its rendered SNIPPET are computed against the same snapshot — two
    // resolutions could drift and underline the wrong characters.
    func ResolvedSourceText(): string? {
        if sourceTextValue != null {
            return sourceTextValue
        }

        return projectSourcesValue.TryGetProjectSourceText(currentFilePathValue)
    }

    func SourceSnippet(line: int): string? {
        resolved := ""
        fromProject := ResolvedSourceText()
        if fromProject != null {
            resolved = fromProject
        }

        if resolved.Length == 0 || line <= 0 {
            return null
        }

        return CodeIntelligenceTextUtilities.GetSourceLine(resolved, line)
    }

    // A REPORT WHOSE SENTENCE WOULD CARRY THE PARSER'S `<error>` PLACEHOLDER IS A CASCADE AND IS NOT
    // MADE. The rule and why it is safe are stated on `DiagnosticPlaceholderGuard`; the doors are
    // where it is enforced, because any of the hundreds of sites that quote a name can be handed one.
    func Report(code: ErrorCode, message: string, line: int, column: int, suggestion: string?, length: int) {
        if DiagnosticPlaceholderGuard.TextCarriesPlaceholder(message) || DiagnosticPlaceholderGuard.TextCarriesPlaceholder(suggestion) {
            return
        }

        errorsValue.Add(AnalyzerDiagnostics.Create(code, message, currentFilePathValue, line, column, SourceSnippet(line), suggestion, length, ErrorSeverity.Error))
    }

    // A diagnostic the RICH builders already constructed, appended to the SAME list `Report` writes
    // to. The two shapes differ only in how much explanation they carry — a report that has a
    // snippet and a docs link is still one report, in one position, among its neighbours — so they
    // must not reach the list by different doors.
    func ReportBuilt(error: CompilerError) {
        if DiagnosticPlaceholderGuard.CarriesPlaceholder(error) {
            return
        }

        errorsValue.Add(error)
    }

    // EVERY DIAGNOSTIC REPORTED SINCE A REMEMBERED COUNT, WITHDRAWN.
    //
    // This is the SPECULATIVE reporter's door and it exists for exactly one caller: overload
    // resolution over a reflected method GROUP finalises candidates in preference order, and a
    // candidate that fails may have reported before it failed. Those reports belong to a candidate
    // the user never named, so they are withdrawn before the next candidate is tried — and the ones
    // that survive are the LAST candidate's, which is why the candidate ORDER is user-visible.
    //
    // It is deliberately a ROLLBACK TO A MARK rather than a remove-by-identity: a report is
    // identified by its POSITION in the one ordered list, exactly as `ErrorCount` identifies the
    // mark, and nothing else in the analyzer may un-report anything.
    // It removes from the END rather than by range, and that is a language wall routed around rather
    // than a preference: `List<T>.RemoveRange` is not in the columnar backend's catalog, and
    // `RemoveAt` is. Removing the last element repeatedly is the same list, one allocation-free step
    // at a time, and it cannot shift an element it is not about to drop.
    func RollbackErrorsTo(count: int) {
        if count < 0 {
            return
        }

        while errorsValue.Count > count {
            errorsValue.RemoveAt(errorsValue.Count - 1)
        }
    }

    // THE REPORTS SINCE A MARK ARE A `return` WHOSE VALUE DOES NOT CONVERT. The return-statement
    // check calls this right after it reports, so a lambda analysed against one candidate delegate
    // can be told apart from one whose body has some unrelated error.
    func MarkReturnConversionFailuresSince(count: int) {
        index := count
        if index < 0 {
            index = 0
        }

        while index < errorsValue.Count {
            returnConversionFailuresValue.Add(errorsValue[index])
            index += 1
        }
    }

    func IsReturnConversionFailure(error: CompilerError): bool {
        for marked in returnConversionFailuresValue {
            if Object.ReferenceEquals(marked, error) {
                return true
            }
        }

        return false
    }

    // WHETHER A TARGET-TYPED LAMBDA MADE AN INNER INVOCATION INAPPLICABLE FOR ONE REFLECTED
    // OVERLOAD. The candidate walk asks this immediately after that lambda is analysed: invocation
    // binding failures can disqualify the candidate and allow another delegate overload to bind,
    // while warnings and body diagnostics such as NL309/NL323 stay attached to the selected lambda.
    // The caller captures the mark at the lambda boundary, so sibling arguments do not participate.
    func HasLambdaInvocationBindingFailureSince(count: int): bool {
        index := count
        if index < 0 {
            index = 0
        }

        while index < errorsValue.Count {
            error := errorsValue[index]
            if error.Severity == ErrorSeverity.Error {
                code := error.Code
                if code == ErrorCode.WrongArgumentCount || code == ErrorCode.NoMatchingOverload || code == ErrorCode.MemberNotCallable || code == ErrorCode.AmbiguousCall || code == ErrorCode.TypeNotCallable {
                    return true
                }

                // A RETURNED VALUE THAT DOES NOT CONVERT TO THE DELEGATE'S RETURN TYPE means the lambda
                // is not convertible to that delegate at all (ECMA-334 §10.7.1), so the candidate is
                // not applicable: `Task.Run(() => { return 7 })` is not a `Func<Task>`.
                if IsReturnConversionFailure(error) {
                    return true
                }
            }
            index = index + 1
        }

        return false
    }

    // A reflected overload candidate can be withdrawn because its target-typed lambda body did not
    // bind. Preserve that candidate's diagnostics before rollback so a later generic no-overload
    // report cannot erase the unresolved name or the inner invocation that explains the failure.
    func CandidateDiagnosticsSince(count: int): List<CompilerError> {
        result := new List<CompilerError>()
        index := count
        if index < 0 {
            index = 0
        }
        while index < errorsValue.Count {
            error := errorsValue[index]
            if error.Severity == ErrorSeverity.Error {
                result.Add(error)
            }
            index += 1
        }
        return result
    }

    // HAS THIS EXACT REPORT ALREADY BEEN MADE? Identity is code + line + column + message, and
    // deliberately NOT severity: the one caller — the expression-tree validator — asks so that a
    // lambda reached twice (once through the dispatch arm and once through a target-typed door)
    // says its one sentence once, and a warning that happened to carry the same code, position and
    // words would be the same sentence to the reader.
    //
    // It is a door on the sink rather than a list the caller reads, because the list is the sink's:
    // nothing outside may scan the reported diagnostics, exactly as nothing outside may un-report
    // one. The scan is linear over an already-short list and runs only when a report is about to be
    // made — never on the silent path.
    func HasReported(code: ErrorCode, message: string, line: int, column: int): bool {
        for reported in errorsValue {
            if reported.Code == code && reported.Line == line && reported.Column == column && reported.Message == message {
                return true
            }
        }

        return false
    }

    // DID THIS ANALYSIS FAIL TO RESOLVE A TYPE OR A NAME? Four codes count, and they are the four a
    // failed reference load can CAUSE: a type that was not found, one that could not be resolved, an
    // undefined type and an undefined variable. Warnings never count, however they are coded — the
    // question is whether the compilation actually broke.
    //
    // It is a door on the sink rather than a list the caller reads, for the same reason `HasReported`
    // is: the ordered list is the sink's, and nothing outside may scan it. The one caller is
    // `AnalyzerReferenceLoadReport`, which asks once, at the end of an analysis, and only when it
    // already holds at least one load failure worth reporting.
    func HasUnresolvedTypeError(): bool {
        for reported in errorsValue {
            if reported.Severity == ErrorSeverity.Error {
                code := reported.Code
                if code == ErrorCode.TypeNotFound || code == ErrorCode.UndefinedVariable {
                    return true
                }
            }
        }

        return false
    }

    func Warn(code: ErrorCode, message: string, line: int, column: int, suggestion: string?, length: int) {
        if DiagnosticPlaceholderGuard.TextCarriesPlaceholder(message) || DiagnosticPlaceholderGuard.TextCarriesPlaceholder(suggestion) {
            return
        }

        errorsValue.Add(AnalyzerDiagnostics.Create(code, message, currentFilePathValue, line, column, SourceSnippet(line), suggestion, length, ErrorSeverity.Warning))
    }

    // NL308. The declaring namespace is read from DISK through the project source provider (the
    // file's own `namespace` header), so a file the current snapshot has never seen still names its
    // namespace correctly; a file that declares none reports the global namespace as `<global>`.
    func ReportInaccessibleMember(memberName: string, declarationFile: string?, line: int, column: int): bool {
        declaringNamespace := projectSourcesValue.GetNamespaceForFile(declarationFile)

        // NL010: A NAME THAT WAS REFUSED IS STILL A NAME THIS FILE ASKED THAT NAMESPACE FOR. The
        // import supplied the declaration; accessibility is a second question asked after it. Without
        // this credit a file whose only use of `import X` was a name `X` declines to export was told
        // its import was dead as well — two diagnostics for one mistake, and the second one wrong.
        credit := importUsageCreditValue
        if credit != null {
            credit.CreditNamespaceSupplier(declaringNamespace)
        }

        if declaringNamespace == null {
            declaringNamespace = "<global>"
        }

        Report(ErrorCode.InaccessibleMember, "'" + memberName + "' is not exported from package/namespace '" + declaringNamespace + "' — use PascalCase for cross-package visibility or keep camelCase members inside the declaring package", line, column, null, Math.Max(1, memberName.Length))
        return true
    }

    // NL308, THE OTHER HALF. The package rule above is about a NAME's casing; this is about a
    // written accessibility WORD, and the two failures need different sentences because they have
    // different fixes. This one names three facts the developer has to act on: the word, the type
    // that declared it, and where the access was written from — "from outside every type" when it
    // was written at namespace scope, which is the shape that reads as a bare mistake otherwise.
    func ReportInaccessibleDeclaredMember(memberName: string, declaringTypeName: string, level: int, accessingTypeName: string?, line: int, column: int, length: int): bool {
        word := MemberAccessibility.LevelWord(level)
        fromPhrase := "from outside every type"
        if accessingTypeName != null && accessingTypeName.Length > 0 {
            fromPhrase = "from '" + accessingTypeName + "'"
        }

        message := "'" + memberName + "' is declared '" + word + "' on '" + declaringTypeName + "', so " + MemberAccessibility.AllowedFromPhrase(level, declaringTypeName) + " — this reads it " + fromPhrase
        Report(ErrorCode.InaccessibleMember, message, line, column, DeclaredAccessibilitySuggestion(memberName, declaringTypeName, level), Math.Max(1, length))
        return true
    }

    func DeclaredAccessibilitySuggestion(memberName: string, declaringTypeName: string, level: int): string {
        if level == MemberAccessibility.Private {
            return "Move the access inside '" + declaringTypeName + "', expose '" + memberName + "' through a member that is not private, or drop 'private' so the package can read it."
        }

        if level == MemberAccessibility.Assembly {
            return "'" + memberName + "' is internal to the assembly that declares '" + declaringTypeName + "'. Use a public member of '" + declaringTypeName + "' instead."
        }

        return "Write the access inside a type that derives from '" + declaringTypeName + "' and read it through 'this' or a receiver of that derived type, or drop '" + MemberAccessibility.LevelWord(level) + "' from '" + memberName + "'."
    }

    // NL209. TWO IMPORTS SUPPLY THIS NAME AND NEITHER IS CLOSER, so the compiler will not pick one:
    // whichever `import` happens to be written first is not what the developer meant to select. The
    // message names BOTH candidates in full, because the fix is to write one of them — and the
    // qualification it suggests is the FIRST, which is the one the old first-import-wins order would
    // silently have chosen.
    func ReportAmbiguousTypeReference(name: string, firstCandidate: string, secondCandidate: string, line: int, column: int): bool {
        CreditAmbiguousCandidates(firstCandidate, secondCandidate)
        ReportBuilt(ErrorMessageBuilder.AmbiguousTypeReference(currentFilePathValue, line, column, SourceSnippet(line), Math.Max(1, name.Length), name, firstCandidate, secondCandidate))
        return true
    }

    func ReportAmbiguousFunctionReference(name: string, firstCandidate: string, secondCandidate: string, line: int, column: int): bool {
        CreditAmbiguousCandidates(firstCandidate, secondCandidate)
        ReportBuilt(ErrorMessageBuilder.AmbiguousFunctionReference(currentFilePathValue, line, column, SourceSnippet(line), Math.Max(1, name.Length), name, firstCandidate, secondCandidate))
        return true
    }

    func ReportAmbiguousBareName(name: string, memberCandidate: string, functionCandidate: string, suggestion: string, line: int, column: int): bool {
        ReportBuilt(ErrorMessageBuilder.AmbiguousBareName(currentFilePathValue, line, column, SourceSnippet(line), Math.Max(1, name.Length), name, memberCandidate, functionCandidate, suggestion))
        return true
    }

    // NL413, FROM BOTH OF ITS DOORS: a bare callee (`Label()`, the identifier rule) and a member access
    // (`box.Size()`, the member-access arm). One builder behind both is what keeps the two spellings of
    // one mistake reading as one mistake.
    func ReportValueNotCallable(name: string, kind: string?, valueType: string, owner: string?, receiverWritten: bool, line: int, column: int) {
        ReportBuilt(ErrorMessageBuilder.ValueNotCallable(currentFilePathValue, line, column, SourceSnippet(line), Math.Max(1, name.Length), name, kind, valueType, owner, receiverWritten))
    }

    // NL010: BOTH CANDIDATES SUPPLIED THE NAME, WHICH IS WHY THIS IS A TIE. The name does not
    // resolve, so nothing else credits either import — and without this the file would be told that
    // both of the imports the tie is ABOUT are also dead, each with a fix that deletes one of the two
    // lines the report names.
    func CreditAmbiguousCandidates(firstCandidate: string, secondCandidate: string) {
        credit := importUsageCreditValue
        if credit != null {
            credit.CreditQualifiedCandidate(firstCandidate)
            credit.CreditQualifiedCandidate(secondCandidate)
        }
    }

    // THE VALUE COULD BE CONVERTED TWO WAYS AND NEITHER IS BETTER. Every position that is
    // about to report NL202 asks this first, because a tie is a DIFFERENT failure from "these types
    // are not compatible": the types are perfectly compatible, twice over, and naming the two
    // operators is the only thing that tells a reader what to write instead. Answers false — and
    // reports nothing — whenever the conversion is not a tie, so the caller's own report proceeds.
    func ReportAmbiguousUserDefinedConversion(selection: ExternalConversionSelection, sourceType: string, targetType: string, line: int, column: int, length: int): bool {
        if !selection.IsAmbiguous {
            return false
        }

        ReportBuilt(ErrorMessageBuilder.AmbiguousUserDefinedConversion(currentFilePathValue, line, column, SourceSnippet(line), Math.Max(1, length), sourceType, targetType, selection.SelectedText, selection.CompetingText))
        return true
    }
}
