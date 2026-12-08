namespace NSharpLang.Compiler

class ColumnarDeclineDiagnostic {
    detailValue: string?
    fileNameValue: string?
    lineValue: int
    columnValue: int
    spanLengthValue: int
    faultValue: CompilerFault?

    Detail: string? => detailValue
    FileName: string? => fileNameValue
    Line: int => lineValue
    Column: int => columnValue
    SpanLength: int => spanLengthValue
    // Non-null when the emission stopped on an internal compiler error rather than a decline.
    Fault: CompilerFault? => faultValue

    static Empty: ColumnarDeclineDiagnostic => new ColumnarDeclineDiagnostic(null, null, 0, 0, 1)

    constructor(detail: string?, fileName: string?, line: int, column: int, spanLength: int, fault: CompilerFault? = null) {
        detailValue = detail
        fileNameValue = fileName
        lineValue = line
        columnValue = column
        spanLengthValue = spanLength
        faultValue = fault
    }
}
