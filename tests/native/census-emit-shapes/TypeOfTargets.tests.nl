namespace NSharpLang.CensusEmitShapes.Tests

import System
import System.Collections.Generic


// Every row reads the emitted `typeof` token back and checks it against an oracle that does not use
// the token: the CLR's own full name, the type's own shape flags, or the definition reflection
// returns for a constructed type.

test "typeof of a static class names the abstract sealed type" {
    console := TypeOfTargets.ConsoleType()
    assert console.FullName == "System.Console", console.FullName
    assert console.IsAbstract && console.IsSealed
    assert TypeOfTargets.MathType().FullName == "System.Math"
    assert TypeOfTargets.EnumerableType().FullName == "System.Linq.Enumerable"
    assert TypeOfTargets.PathType().FullName == "System.IO.Path"
}

test "typeof of an enum names the enum, external or source" {
    assert TypeOfTargets.ConsoleColorType().FullName == "System.ConsoleColor"
    assert TypeOfTargets.ConsoleColorType().IsEnum
    assert TypeOfTargets.StringComparisonType().FullName == "System.StringComparison"
    assert TypeOfTargets.SourceEnumType().IsEnum
    assert TypeOfTargets.SourceEnumType().Name == "TypeOfTargetColor"
}

test "typeof of a BCL type outside the core library names that type" {
    assert TypeOfTargets.UriType().FullName == "System.Uri"
    assert TypeOfTargets.GuidType().FullName == "System.Guid"
    assert TypeOfTargets.RegexType().FullName == "System.Text.RegularExpressions.Regex"
    assert TypeOfTargets.StreamType().FullName == "System.IO.Stream"
    assert TypeOfTargets.MemoryStreamType().FullName == "System.IO.MemoryStream"
    assert TypeOfTargets.HttpClientType().FullName == "System.Net.Http.HttpClient"
    assert TypeOfTargets.StringBuilderType().FullName == "System.Text.StringBuilder"
}

test "typeof of Nullable, int?, void and nint names the runtime types" {
    assert TypeOfTargets.NullableIntType().ToString() == "System.Nullable`1[System.Int32]"
    assert TypeOfTargets.NullableIntType().GetGenericTypeDefinition() == TypeOfTargets.NullableDefinition()
    assert TypeOfTargets.QuestionIntType() == TypeOfTargets.NullableIntType()
    assert TypeOfTargets.VoidType().FullName == "System.Void"
    assert TypeOfTargets.NativeIntType().FullName == "System.IntPtr"
}

test "typeof of a delegate type names it, including a Func over a by-ref-like argument" {
    assert TypeOfTargets.DelegateType().FullName == "System.Delegate"
    assert TypeOfTargets.FuncType().ToString() == "System.Func`2[System.Uri,System.Guid]"
    assert TypeOfTargets.ActionType().ToString() == "System.Action`1[System.String]"
    assert TypeOfTargets.FuncOverSpanType().ToString() == "System.Func`1[System.Span`1[System.Int32]]"
}

test "typeof of a non-generic or generic interface names the interface" {
    assert TypeOfTargets.EnumerableInterfaceType().FullName == "System.Collections.IEnumerable"
    assert TypeOfTargets.EnumerableInterfaceType().IsInterface
    assert TypeOfTargets.DisposableType().FullName == "System.IDisposable"
    assert TypeOfTargets.ListInterfaceType().ToString() == "System.Collections.Generic.IList`1[System.Int32]"
    assert TypeOfTargets.AsyncEnumerableType().ToString() == "System.Collections.Generic.IAsyncEnumerable`1[System.Int32]"
}

test "typeof of a closed construction keeps every argument, nested tuples included" {
    nested := TypeOfTargets.NestedTupleType()
    assert nested.ToString() == "System.ValueTuple`2[System.Int32,System.ValueTuple`2[System.String,System.Boolean]]", nested.ToString()
    assert TypeOfTargets.NestedValueTupleType() == nested
    assert TypeOfTargets.DictionaryOfListsType().ToString() == "System.Collections.Generic.Dictionary`2[System.String,System.Collections.Generic.List`1[System.Nullable`1[System.Int32]]]"
    assert TypeOfTargets.SpanType().ToString() == "System.Span`1[System.Int32]"
    assert TypeOfTargets.QueueType().ToString() == "System.Collections.Generic.Queue`1[System.Int32]"
    assert TypeOfTargets.TaskOfSourceType().ToString() == "System.Threading.Tasks.Task`1[NSharpLang.CensusEmitShapes.Tests.TypeOfTargetPoint]"
}

test "typeof of an unbound generic name is the generic type definition" {
    list := TypeOfTargets.ListDefinition()
    assert list.IsGenericTypeDefinition
    assert list == new List<int>().GetType().GetGenericTypeDefinition()
    assert list.ToString() == "System.Collections.Generic.List`1[T]"

    dictionary := TypeOfTargets.DictionaryDefinition()
    assert dictionary.IsGenericTypeDefinition
    assert dictionary == new Dictionary<string, int>().GetType().GetGenericTypeDefinition()
    assert dictionary.GetGenericArguments().Length == 2

    assert TypeOfTargets.FuncDefinition().ToString() == "System.Func`2[T,TResult]"
    assert TypeOfTargets.NullableDefinition().ToString() == "System.Nullable`1[T]"
    assert TypeOfTargets.QualifiedListDefinition() == list
}

test "typeof of an unbound source generic name is the declared definition" {
    box := TypeOfTargets.SourceBoxDefinition()
    assert box.IsGenericTypeDefinition
    assert box.Name == "TypeOfTargetBox`1"
    assert box == TypeOfTargets.SourceBoxOfWidgetType().GetGenericTypeDefinition()

    pair := TypeOfTargets.SourcePairDefinition()
    assert pair.IsGenericTypeDefinition
    assert pair.GetGenericArguments().Length == 2
    assert pair == TypeOfTargets.SourcePairType().GetGenericTypeDefinition()
}

test "typeof of an array names the array type" {
    assert TypeOfTargets.JaggedStringArrayType().FullName == "System.String[][]"
    assert TypeOfTargets.UriArrayType().FullName == "System.Uri[]"
    assert TypeOfTargets.SourceStructArrayType().Name == "TypeOfTargetPoint[]"
}

test "typeof of a nested type names the nested type" {
    folder := TypeOfTargets.SpecialFolderType()
    assert folder.FullName == "System.Environment+SpecialFolder", folder.FullName
    assert folder.IsNested
    assert folder.IsEnum
}

test "typeof of every kind of project declaration names that declaration" {
    assert TypeOfTargets.SourceClassType().Name == "TypeOfTargetWidget"
    assert TypeOfTargets.SourceClassType().IsClass
    assert TypeOfTargets.SourceStructType().Name == "TypeOfTargetPoint"
    assert TypeOfTargets.SourceStructType().IsValueType
    assert TypeOfTargets.SourceRecordType().Name == "TypeOfTargetNote"
    assert TypeOfTargets.SourceUnionType().Name == "TypeOfTargetShape"
    assert TypeOfTargets.SourceInterfaceType().Name == "ITypeOfTargetThing"
    assert TypeOfTargets.SourceInterfaceType().IsInterface
    assert TypeOfTargets.SourceBoxOfWidgetType().GetGenericArguments()[0] == TypeOfTargets.SourceClassType()
    assert TypeOfTargets.SourcePairType().GetGenericArguments()[1].FullName == "System.Uri"
}

test "typeof emits the same token as an argument, a receiver, an operand, in a lambda, an instance, a generic and an async method" {
    assert TypeOfTargets.DictionaryDefinitionNameAsArgument() == "Dictionary`2"
    assert TypeOfTargets.ConsoleNameAsReceiver() == "Console"
    assert TypeOfTargets.IsListDefinition(TypeOfTargets.ListDefinition())
    assert !TypeOfTargets.IsListDefinition(TypeOfTargets.QueueType())
    assert TypeOfTargets.FromLambda() == TypeOfTargets.RegexType()
    assert new TypeOfTargets().FromInstance() == TypeOfTargets.MathType()
    assert TypeOfTargets.Of<Uri>().ToString() == "System.Collections.Generic.List`1[System.Uri]"
    assert TypeOfTargets.FromAsync().Result == TypeOfTargets.DictionaryDefinition()
}
