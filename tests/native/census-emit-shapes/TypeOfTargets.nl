namespace NSharpLang.CensusEmitShapes.Tests

import System
import System.Collections
import System.Collections.Generic
import System.IO
import System.Linq
import System.Net.Http
import System.Text
import System.Text.RegularExpressions
import System.Threading.Tasks


// `typeof(T)` IS `ldtoken T; call Type.GetTypeFromHandle` FOR EVERY TYPE THE ANALYZER RESOLVES.
//
// The target of a `typeof` is a metadata token, not a value, so nothing about it depends on whether a
// local could hold the type. Every shape below was once declined at emit (issue #467 and
// `systems-language-closeout/STATUS.md` §2.1) or, for the unbound generic names, did not parse:
// static classes, enums, BCL types outside the core library, `Nullable<T>`, delegates, non-generic
// and generic interfaces, constructions over any arguments, generic DEFINITIONS (`List<>`,
// `Dictionary<,>`), arrays, nested types, and every kind of declaration a project can write. Each is
// returned from an ordinary static function so the tests beside it read the emitted token back.

class TypeOfTargetWidget {
    Name: string
}

struct TypeOfTargetPoint {
    X: int
}

record TypeOfTargetNote {
    Text: string
}

union TypeOfTargetShape {
    Circle { radius: double }
    Square { side: double }
}

enum TypeOfTargetColor {
    Red,
    Green
}

interface ITypeOfTargetThing {
    func Describe(): string
}

class TypeOfTargetBox<T> {
    Value: T
}

class TypeOfTargetPair<A, B> {
    First: A
    Second: B
}

class TypeOfTargets {
    // Static (`abstract sealed`) classes.
    static func ConsoleType(): Type {
        return typeof(Console)
    }

    static func MathType(): Type {
        return typeof(Math)
    }

    static func EnumerableType(): Type {
        return typeof(Enumerable)
    }

    static func PathType(): Type {
        return typeof(Path)
    }

    // Enums, external and source.
    static func ConsoleColorType(): Type {
        return typeof(ConsoleColor)
    }

    static func StringComparisonType(): Type {
        return typeof(StringComparison)
    }

    static func SourceEnumType(): Type {
        return typeof(TypeOfTargetColor)
    }

    // BCL types outside the core library, and one written unqualified that used to need qualifying.
    static func UriType(): Type {
        return typeof(Uri)
    }

    static func GuidType(): Type {
        return typeof(Guid)
    }

    static func RegexType(): Type {
        return typeof(Regex)
    }

    static func StreamType(): Type {
        return typeof(Stream)
    }

    static func MemoryStreamType(): Type {
        return typeof(MemoryStream)
    }

    static func HttpClientType(): Type {
        return typeof(HttpClient)
    }

    static func StringBuilderType(): Type {
        return typeof(StringBuilder)
    }

    // `Nullable<T>`, both spellings, and `void`.
    static func NullableIntType(): Type {
        return typeof(Nullable<int>)
    }

    static func QuestionIntType(): Type {
        return typeof(int?)
    }

    static func VoidType(): Type {
        return typeof(void)
    }

    // `nint` is the built-in spelling of `System.IntPtr`.
    static func NativeIntType(): Type {
        return typeof(nint)
    }

    // Delegates.
    static func DelegateType(): Type {
        return typeof(Delegate)
    }

    static func FuncType(): Type {
        return typeof(Func<Uri, Guid>)
    }

    static func ActionType(): Type {
        return typeof(Action<string>)
    }

    // A `Func` over a by-ref-like argument is legal: its parameters say `allows ref struct`.
    static func FuncOverSpanType(): Type {
        return typeof(Func<Span<int>>)
    }

    // Interfaces, non-generic and generic.
    static func EnumerableInterfaceType(): Type {
        return typeof(IEnumerable)
    }

    static func DisposableType(): Type {
        return typeof(IDisposable)
    }

    static func ListInterfaceType(): Type {
        return typeof(IList<int>)
    }

    static func AsyncEnumerableType(): Type {
        return typeof(IAsyncEnumerable<int>)
    }

    // Constructions over any arguments, including a nested tuple and both tuple spellings.
    static func NestedTupleType(): Type {
        return typeof((int, (string, bool)))
    }

    static func NestedValueTupleType(): Type {
        return typeof(ValueTuple<int, ValueTuple<string, bool>>)
    }

    static func DictionaryOfListsType(): Type {
        return typeof(Dictionary<string, List<int?>>)
    }

    static func SpanType(): Type {
        return typeof(Span<int>)
    }

    static func QueueType(): Type {
        return typeof(Queue<int>)
    }

    static func TaskOfSourceType(): Type {
        return typeof(Task<TypeOfTargetPoint>)
    }

    // Generic DEFINITIONS: the unbound generic names.
    static func ListDefinition(): Type {
        return typeof(List<>)
    }

    static func DictionaryDefinition(): Type {
        return typeof(Dictionary<,>)
    }

    static func FuncDefinition(): Type {
        return typeof(Func<,>)
    }

    static func NullableDefinition(): Type {
        return typeof(Nullable<>)
    }

    static func QualifiedListDefinition(): Type {
        return typeof(System.Collections.Generic.List<>)
    }

    static func SourceBoxDefinition(): Type {
        return typeof(TypeOfTargetBox<>)
    }

    static func SourcePairDefinition(): Type {
        return typeof(TypeOfTargetPair<,>)
    }

    // Arrays.
    static func JaggedStringArrayType(): Type {
        return typeof(string[][])
    }

    static func UriArrayType(): Type {
        return typeof(Uri[])
    }

    static func SourceStructArrayType(): Type {
        return typeof(TypeOfTargetPoint[])
    }

    // A nested type.
    static func SpecialFolderType(): Type {
        return typeof(Environment.SpecialFolder)
    }

    // Every kind of project declaration, generic ones included.
    static func SourceClassType(): Type {
        return typeof(TypeOfTargetWidget)
    }

    static func SourceStructType(): Type {
        return typeof(TypeOfTargetPoint)
    }

    static func SourceRecordType(): Type {
        return typeof(TypeOfTargetNote)
    }

    static func SourceUnionType(): Type {
        return typeof(TypeOfTargetShape)
    }

    static func SourceInterfaceType(): Type {
        return typeof(ITypeOfTargetThing)
    }

    static func SourceBoxOfWidgetType(): Type {
        return typeof(TypeOfTargetBox<TypeOfTargetWidget>)
    }

    static func SourcePairType(): Type {
        return typeof(TypeOfTargetPair<string, Uri>)
    }

    // The same token in other positions: a static call argument, a receiver, a comparison operand, a
    // lambda body and an instance method.
    static func NameOf(candidate: Type): string {
        return candidate.Name
    }

    static func DictionaryDefinitionNameAsArgument(): string {
        return TypeOfTargets.NameOf(typeof(Dictionary<,>))
    }

    static func ConsoleNameAsReceiver(): string {
        return typeof(Console).Name
    }

    static func IsListDefinition(candidate: Type): bool {
        return candidate == typeof(List<>)
    }

    static func FromLambda(): Type {
        produce := () => typeof(Regex)
        return produce()
    }

    func FromInstance(): Type {
        return typeof(Math)
    }

    static func Of<T>(): Type {
        return typeof(List<T>)
    }

    static async func FromAsync(): Task<Type> {
        await Task.Yield()
        return typeof(Dictionary<,>)
    }
}
