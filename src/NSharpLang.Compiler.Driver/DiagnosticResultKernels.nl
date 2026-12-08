namespace NSharpLang.Compiler.CodeIntelligence

class DiagnosticResultKernels {
    static func WithColumn(result: DiagnosticResult, column: int): DiagnosticResult {
        return WithCodeColumnMessage(result, result.Code, column, result.Message)
    }

    static func WithCodeColumnMessage(result: DiagnosticResult, code: string, column: int, message: string): DiagnosticResult {
        updated := new DiagnosticResult(code, result.Severity, message, result.File, result.Line, column, result.Length, result.SourceSnippet, result.Explanation, result.Suggestion, result.Hint, result.ExpectedType, result.ActualType, result.DocsUrl)
        updated.InternalError = result.InternalError
        return updated
    }
}
