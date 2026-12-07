namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.IO
import NSharpLang.Compiler.Columnar


// A MEMBER THAT HIDES AN INHERITED VIRTUAL ONE (GitHub #302, #400). `func ToString()` without
// `override` declared a second method beside `object.ToString`, so string interpolation, `object`
// receivers and `Dictionary` hashing never reached it — silently. NL353 is the warning C# gives as
// CS0114, and a getter-only override of an abstract get/set property is NL324, as C#'s CS0534.
func HiddenMemberDiagnostics(source: string): List<CompilerError> {
    projectRoot := Path.Combine(Path.GetTempPath(), "nsharp-hidden-member-" + Guid.NewGuid().ToString("N"))
    filePath := Path.Combine(projectRoot, "Probe.nl")
    parsed := ColumnarParserRecovery.ParseFileAst(source, filePath)
    assert parsed.Errors.Count == 0
    unit := parsed.CompilationUnit
    assert unit != null
    analyzer := new Analyzer()
    analyzer.LoadSystemAssemblies()
    Directory.CreateDirectory(projectRoot)
    found := new List<CompilerError>()
    try {
        result := analyzer.Analyze(unit, filePath, projectRoot, source)
        for error in result.Errors {
            if error.Code == ErrorCode.HidesInheritedMember || error.Code == ErrorCode.AbstractMemberNotImplemented {
                found.Add(error)
            }
        }
    } finally {
        Directory.Delete(projectRoot, true)
    }

    return found
}

func HiddenMemberAllDiagnostics(source: string): List<CompilerError> {
    projectRoot := Path.Combine(Path.GetTempPath(), "nsharp-hidden-member-" + Guid.NewGuid().ToString("N"))
    filePath := Path.Combine(projectRoot, "Probe.nl")
    parsed := ColumnarParserRecovery.ParseFileAst(source, filePath)
    assert parsed.Errors.Count == 0
    unit := parsed.CompilationUnit
    assert unit != null
    analyzer := new Analyzer()
    analyzer.LoadSystemAssemblies()
    Directory.CreateDirectory(projectRoot)
    found := new List<CompilerError>()
    try {
        result := analyzer.Analyze(unit, filePath, projectRoot, source)
        found.AddRange(result.Errors)
    } finally {
        Directory.Delete(projectRoot, true)
    }

    return found
}

test "the three `object` slots written without `override` each WARN, at the member's name" {
    source := "class Point {\n    X: int\n\n    func ToString(): string => \"p\"\n\n    func Equals(other: object?): bool => other != null\n\n    func GetHashCode(): int => X\n}\n"
    found := HiddenMemberDiagnostics(source)
    assert found.Count == 3
    for diagnostic in found {
        assert diagnostic.Code == ErrorCode.HidesInheritedMember
        assert diagnostic.Severity == ErrorSeverity.Warning
        assert diagnostic.Column == 10
    }

    assert found[0].Line == 4
    assert found[0].Message.Contains("'object.ToString()'")
    assert found[1].Message.Contains("'object.Equals(object?)'")
    suggestion: string = found[0].Suggestion ?? ""
    assert suggestion.Contains("override func ToString")
}

test "`override`, a different signature, a static member and an interface member are all silent" {
    source := "interface IShow {\n    func ToString(): string\n}\n\nstruct Money {\n    Cents: int\n\n    override func ToString(): string => Cents.ToString()\n\n    func Equals(other: Money): bool => Cents == other.Cents\n\n    func ToString(format: string): string => Cents.ToString(format)\n\n    static func GetHashCode(seed: int): int => seed\n}\n"
    assert HiddenMemberDiagnostics(source).Count == 0
}

test "implementing an interface named FIRST after `:` hides nothing" {
    // The parser puts the first `:` entry in the base-class slot even when it is an interface.
    source := "import System\n\nclass Comparer: IComparable {\n    func CompareTo(obj: object?): int => 0\n}\n\ninterface IShape {\n    func Area(): int\n}\n\nclass Box: IShape {\n    func Area(): int => 4\n}\n"
    assert HiddenMemberDiagnostics(source).Count == 0
}

test "a source base's virtual method is hidden only by the SAME parameter list" {
    source := "class Animal {\n    virtual func Speak(times: int): string => times.ToString()\n}\n\nclass Dog: Animal {\n    func Speak(times: int): string => \"woof\" + times.ToString()\n\n    func Speak(word: string): string => word\n}\n"
    found := HiddenMemberDiagnostics(source)
    assert found.Count == 1
    assert found[0].Line == 6
    assert found[0].Message.Contains("'Animal.Speak(int)'")
}

test "a bare `Message` on an Exception subclass hides the virtual property and WARNS" {
    source := "import System\n\nclass AppError: Exception {\n    Message: string => \"custom\"\n}\n\nclass Overridden: Exception {\n    override Message: string => \"custom\"\n}\n"
    found := HiddenMemberDiagnostics(source)
    assert found.Count == 1
    assert found[0].Code == ErrorCode.HidesInheritedMember
    assert found[0].Line == 4
    assert found[0].Message.Contains("'Message'")
}

test "a getter-only override of an abstract get/set property is NL324, unless the class is abstract too" {
    source := "abstract class Shape {\n    abstract Name: string\n}\n\nclass Square: Shape {\n    override Name: string => \"square\"\n}\n\nabstract class Partial: Shape {\n    override Name: string => \"partial\"\n}\n\nclass Full: Shape {\n    override Name: string\n}\n"
    found := HiddenMemberDiagnostics(source)
    assert found.Count == 1
    assert found[0].Code == ErrorCode.AbstractMemberNotImplemented
    assert found[0].Line == 6
    assert found[0].Column == 14
    assert found[0].Message.Contains("only the getter")
}

test "the hide check reads a NESTED type as the nested type, never as a metadata type of the same name" {
    // `RuntimeEnvironment` is also a type in System.Runtime.InteropServices. Resolving a parameter
    // before the nested types are declared would bind that one and record an import the file lacks.
    source := "import System\n\nclass Runner {\n    func Run(environment: RuntimeEnvironment): string => environment.Name\n\n    private sealed class RuntimeEnvironment {\n        private parent: RuntimeEnvironment?\n\n        Name: string => \"env\"\n\n        constructor(parentEnvironment: RuntimeEnvironment?) {\n            parent = parentEnvironment\n        }\n\n        func Parent(): RuntimeEnvironment? => parent\n    }\n}\n"
    all := HiddenMemberAllDiagnostics(source)
    text := ""
    for diagnostic in all {
        text = text + Convert.ToInt32(diagnostic.Code).ToString() + " " + diagnostic.Line.ToString() + ":" + diagnostic.Column.ToString() + " " + diagnostic.Message + "\n"
    }

    assert all.Count == 0, text
}
