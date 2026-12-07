namespace NSharpLang.Cli

import System
import NSharpLang.Compiler

test "internal errors preserve the invariant sentence and the concrete exception type without a guessed span" {
    error := new InvalidOperationException("AnalyzerScopeStack requires a non-empty scope stack before Peek.")
    expected := "error NL924: Internal compiler error.\nThis is a bug in N#, not in your code.\nAnalyzerScopeStack requires a non-empty scope stack before Peek.\nException: System.InvalidOperationException\nReport this failure: https://schneidenbach.github.io/nsharplang/docs/errors/NL924"
    assert InternalErrorBoundary.Render(error, "") == expected
    assert InternalErrorBoundary.Render(error, "src/Example.nl") == "src/Example.nl: " + expected
    assert InternalErrorBoundary.ExitCode() == 2
}

test "the internal error boundary preserves a command's successful or diagnostic exit status" {
    assert InternalErrorBoundary.Execute(() => 0) == 0
    assert InternalErrorBoundary.Execute(() => 1) == 1
    assert InternalErrorBoundary.Execute(() => 17) == 17
}

test "NL924 is a non-configurable build-blocking compiler diagnostic" {
    descriptor := new DiagnosticDescriptor("", "", DiagnosticSource.Compiler, DiagnosticCategory.Semantic, DiagnosticSeverity.Warning, false)
    assert DiagnosticCatalog.TryGetDescriptor("NL924", out descriptor)
    assert descriptor.Title == "Internal Compiler Error"
    assert descriptor.DefaultSeverity == DiagnosticSeverity.Error
    assert descriptor.BlocksBuildByDefault
    assert !descriptor.IsConfigurable
    assert DiagnosticCatalog.DocsUrlFor("NL924") == "https://schneidenbach.github.io/nsharplang/docs/errors/NL924"
}

// A CANCELLATION THAT REACHES THE PROCESS BOUNDARY IS NOT A COMPILER BUG: it is reported as a
// cancellation, with the ordinary failure status, and never as NL924.
test "the process boundary reports a cancellation as a cancellation with status 1, not as NL924" {
    canceled := new OperationCanceledException("The operation was canceled.")
    assert InternalErrorBoundary.RenderCancellation(canceled) == "error: The operation was canceled: The operation was canceled."
    assert InternalErrorBoundary.CancellationExitCode() == 1
    originalError := Console.Error
    captured := new System.IO.StringWriter()
    try {
        Console.SetError(captured)
        assert InternalErrorBoundary.Execute(() => ThrowCancellation()) == 1
    } finally {
        Console.SetError(originalError)
    }
    text := captured.ToString()
    assert text.StartsWith("error: The operation was canceled: The request timed out.", StringComparison.Ordinal), text
    assert !text.Contains("NL924", StringComparison.Ordinal), text
}

func ThrowCancellation(): int {
    throw new System.Threading.Tasks.TaskCanceledException("The request timed out.")
}
