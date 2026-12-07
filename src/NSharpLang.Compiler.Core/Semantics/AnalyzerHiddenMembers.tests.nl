namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.IO
import NSharpLang.Compiler.Columnar


// A MEMBER THAT HIDES AN INHERITED VIRTUAL ONE (GitHub #302, #400). `func ToString()` without
// `override` declared a second method beside `object.ToString`, so string interpolation, `object`
// receivers and `Dictionary` hashing never reached it — silently. NL354 is the warning C# gives as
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

// A SAME-NAMED MEMBER WITHOUT `override` DOES NOT FILL AN ABSTRACT SLOT. It used to satisfy NL324,
// so `class Dog: Animal { func Speak() … }` over `abstract func Speak()` passed check with only the
// NL354 warning and died at load with `TypeLoadException: Method 'Speak' … does not have an
// implementation`. It is NL324 now, on the class, naming the missing word.
test "a member that only HIDES an abstract slot leaves it empty, and the concrete class is NL324" {
    source := "abstract class Animal {\n    abstract func Speak(): string\n}\n\nclass Dog: Animal {\n    func Speak(): string => \"woof\"\n}\n\nclass Cat: Animal {\n    override func Speak(): string => \"meow\"\n}\n"
    found := HiddenMemberDiagnostics(source)
    errors := new List<CompilerError>()
    for diagnostic in found {
        if diagnostic.Code == ErrorCode.AbstractMemberNotImplemented {
            errors.Add(diagnostic)
        }
    }

    assert errors.Count == 1
    assert errors[0].Severity == ErrorSeverity.Error
    assert errors[0].Line == 5
    assert errors[0].Column == 7
    assert errors[0].Message.Contains("'Dog' does not implement inherited abstract member 'Speak'")
    assert errors[0].Message.Contains("without 'override'")
}

test "a plain member in an ABSTRACT intermediate class does not discharge the slot for its subclass" {
    source := "abstract class Animal {\n    abstract func Speak(): string\n}\n\nabstract class Mid: Animal {\n    func Speak(): string => \"mid\"\n}\n\nclass Dog: Mid {\n}\n\nabstract class Good: Animal {\n    override func Speak(): string => \"good\"\n}\n\nclass Puppy: Good {\n}\n"
    errors := new List<CompilerError>()
    for diagnostic in HiddenMemberDiagnostics(source) {
        if diagnostic.Code == ErrorCode.AbstractMemberNotImplemented {
            errors.Add(diagnostic)
        }
    }

    assert errors.Count == 1
    assert errors[0].Line == 9
    assert errors[0].Message.Contains("'Dog' does not implement inherited abstract member 'Speak'")
}

test "a bare computed property over an abstract property is NL324, not a warning check passes" {
    source := "abstract class Shape {\n    abstract Name: string\n}\n\nclass Sq: Shape {\n    Name: string => \"sq\"\n}\n"
    errors := new List<CompilerError>()
    for diagnostic in HiddenMemberDiagnostics(source) {
        if diagnostic.Code == ErrorCode.AbstractMemberNotImplemented {
            errors.Add(diagnostic)
        }
    }

    assert errors.Count == 1
    assert errors[0].Line == 5
    assert errors[0].Message.Contains("'Sq' does not implement inherited abstract member 'Name'")
}

func OverrideTypeMismatches(source: string): List<CompilerError> {
    found := new List<CompilerError>()
    for diagnostic in HiddenMemberAllDiagnostics(source) {
        if diagnostic.Code == ErrorCode.TypeMismatch {
            found.Add(diagnostic)
        }
    }

    return found
}

// AN OVERRIDE KEEPS THE TYPE OF THE SLOT IT TAKES (#400). `override Name: int => 3` over `virtual
// Name: string` was accepted and emitted as a separate `get_Name`, so a read through the base type
// printed the base value. It is a type mismatch on the member's name now, as C#'s CS1715 / CS0508.
test "an override property whose type differs from the base property's is a type mismatch" {
    source := "class A {\n    virtual Name: string => \"A\"\n}\n\nclass B: A {\n    override Name: int => 3\n}\n"
    found := OverrideTypeMismatches(source)
    assert found.Count == 1
    assert found[0].Line == 6
    assert found[0].Column == 14
    assert found[0].Message == "'Name' has type 'int', but the base property it overrides has type 'string'"
}

test "a metadata base property (`Exception.Message`) holds an override to its type too" {
    source := "import System\n\nclass E: Exception {\n    override Message: int => 42\n}\n\nclass F: Exception {\n    override Message: string => \"ok\"\n}\n"
    found := OverrideTypeMismatches(source)
    assert found.Count == 1
    assert found[0].Line == 4
    assert found[0].Message == "'Message' has type 'int', but the base property it overrides has type 'string'"
}

test "an auto-property override and a method override are held to the slot's type as well" {
    source := "class A {\n    virtual Name: string\n\n    virtual func Label(): string => \"A\"\n\n    virtual func Touch() {\n    }\n}\n\nclass B: A {\n    override Name: int\n\n    override func Label(): int => 3\n\n    override func Touch(): int => 1\n}\n"
    found := OverrideTypeMismatches(source)
    assert found.Count == 3
    assert found[0].Line == 11
    assert found[0].Message.Contains("'Name' has type 'int'")
    assert found[1].Line == 13
    assert found[1].Message == "'Label' returns 'int', but the base method it overrides returns 'string'"
    assert found[2].Line == 15
    assert found[2].Message == "'Touch' returns 'int', but the base method it overrides returns 'void'"
}

test "matching overrides are silent, and a nullable REFERENCE annotation may differ" {
    source := "import System\n\nclass A {\n    virtual Name: string? => \"A\"\n\n    virtual Count: int => 1\n\n    virtual func Label(): string => \"A\"\n}\n\nclass B: A {\n    override Name: string => \"B\"\n\n    override Count: int => 2\n\n    override func Label(): string => \"B\"\n\n    override func ToString(): string => \"b\"\n}\n\nclass E: Exception {\n    override Message: string => \"m\"\n\n    override StackTrace: string? => \"t\"\n}\n"
    found := OverrideTypeMismatches(source)
    assert found.Count == 0
}

test "an inherited interface implementation remains valid in a concrete subclass" {
    source := "interface IWorker { func Work() }\nclass Base: IWorker { func Work() {} }\nclass Derived: Base {}\n"
    for diagnostic in HiddenMemberAllDiagnostics(source) {
        assert diagnostic.Code != ErrorCode.AbstractMemberNotImplemented
    }
}
