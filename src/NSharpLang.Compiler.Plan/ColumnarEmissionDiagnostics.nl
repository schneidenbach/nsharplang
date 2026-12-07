namespace NSharpLang.Compiler

import System

class ColumnarEmissionDiagnostics {
    static func RequiredAotEmissionError(assemblyName: string, detail: string? = null, fileName: string? = null, line: int = 0, column: int = 0, spanLength: int = 1): CompilerError {
        return new CompilerError(ErrorCode.InvalidSyntax, AddDetail("Columnar AOT emission is required for '" + assemblyName + "', but the columnar backend declined.", detail), line, column, ErrorSeverity.Error) {
            FileName: fileName,
            Length: spanLength,
            HumanExplanation: "AOT builds require successful N# columnar emission after analysis passes.",
            Suggestion: "Port the rejected source shape to the columnar backend, or build without --aot while the compiler surface converges."
        }
    }

    static func RequiredEmissionError(assemblyName: string, detail: string? = null, fileName: string? = null, line: int = 0, column: int = 0, spanLength: int = 1): CompilerError {
        return new CompilerError(ErrorCode.InvalidSyntax, AddDetail("Columnar emission is required for '" + assemblyName + "', but the columnar backend declined.", detail), line, column, ErrorSeverity.Error) {
            FileName: fileName,
            Length: spanLength,
            HumanExplanation: "This product path requires successful N# columnar emission after analysis passes.",
            Suggestion: "Port the rejected source shape to the columnar backend before using this product path."
        }
    }

    static func RequiredEmitOnlyEmissionError(assemblyName: string, detail: string? = null, fileName: string? = null, line: int = 0, column: int = 0, spanLength: int = 1): CompilerError {
        return new CompilerError(ErrorCode.InvalidSyntax, AddDetail("Columnar emission is required for '" + assemblyName + "', but the columnar backend declined.", detail), line, column, ErrorSeverity.Error) {
            FileName: fileName,
            Length: spanLength,
            HumanExplanation: "This emit-only path bypasses the legacy C# AST/Analyzer and requires successful N# columnar emission.",
            Suggestion: "Port the rejected source shape to the columnar backend before using this product path."
        }
    }

    static func RequiredSoaEmissionError(assemblyName: string, detail: string? = null, fileName: string? = null, line: int = 0, column: int = 0, spanLength: int = 1): CompilerError {
        return new CompilerError(ErrorCode.InvalidSyntax, AddDetail("Columnar SoA emission is required for '" + assemblyName + "', but the columnar backend declined.", detail), line, column, ErrorSeverity.Error) {
            FileName: fileName,
            Length: spanLength,
            HumanExplanation: "Experimental SoA records are the compiler table migration path and require successful N# columnar emission.",
            Suggestion: "Port the rejected table shape to the columnar backend, or disable NSHARP_EXPERIMENTAL_SOA until that shape is supported."
        }
    }

    static func RequiredEmissionErrorFor(assemblyName: string, aotMode: bool, requiresSoaEmission: bool, emitOnly: bool, detail: string? = null, fileName: string? = null, line: int = 0, column: int = 0, spanLength: int = 1, fault: CompilerFault? = null): CompilerError {
        if fault != null {
            return InternalCompilerError(fault, detail ?? "", fileName, line, column, spanLength)
        }

        if emitOnly {
            return RequiredEmitOnlyEmissionError(assemblyName, detail, fileName, line, column, spanLength)
        }

        if aotMode {
            return RequiredAotEmissionError(assemblyName, detail, fileName, line, column, spanLength)
        }

        if requiresSoaEmission {
            return RequiredSoaEmissionError(assemblyName, detail, fileName, line, column, spanLength)
        }

        return RequiredEmissionError(assemblyName, detail, fileName, line, column, spanLength)
    }

    // NL924 FROM A STAGE FAULT BOUNDARY. The exception a parse, plan or emit boundary caught is a bug in
    // the compiler, so it is not an NL103 decline and carries none of a decline's advice to change the
    // source: the message names the stage, the member and position being compiled, and the exception's
    // type and message; the explanation says it is a compiler bug; the suggestion says how to report it
    // and how to print the stack trace, which `InternalFault` carries for JSON and the logs.
    static func InternalCompilerError(fault: CompilerFault, message: string, fileName: string? = null, line: int = 0, column: int = 0, spanLength: int = 1): CompilerError {
        return new CompilerError(ErrorCode.InternalCompilerError, message, line, column, ErrorSeverity.Error) {
            FileName: fileName,
            Length: Math.Max(1, spanLength),
            HumanExplanation: "This is a bug in N#, not in your code: the " + fault.Stage + " stage threw an exception it did not expect, so no assembly was produced.",
            Suggestion: InternalCompilerErrorSuggestion(),
            InternalFault: fault
        }
    }

    static func InternalCompilerErrorMessage(fault: CompilerFault, fileName: string?, line: int, column: int): string {
        text := "Internal compiler error in the " + fault.Stage + " stage"
        if fault.MemberName.Length > 0 {
            text = text + " while compiling '" + fault.MemberName + "'"
        }
        if fileName != null && fileName.Length > 0 {
            if line > 0 && column > 0 {
                text = text + " (" + fileName + ":" + line.ToString() + ":" + column.ToString() + ")"
            } else {
                text = text + " (" + fileName + ")"
            }
        }
        return text + ": " + fault.ExceptionType + ": " + fault.ExceptionMessage
    }

    static func InternalCompilerErrorSuggestion(): string {
        return "Report it at https://github.com/schneidenbach/nsharplang/issues/new with this output, the stack trace (set " + CompilerFault.StackTraceVariable + "=1 to print it, or read it from `--json` output), `nlc --version`, and the smallest source that reproduces it."
    }

    static func AddDetail(message: string, detail: string?): string {
        if detail == null || detail.Length == 0 {
            return message
        }

        return message + " " + detail
    }
}
