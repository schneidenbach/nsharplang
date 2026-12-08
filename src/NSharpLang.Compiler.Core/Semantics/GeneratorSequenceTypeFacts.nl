namespace NSharpLang.Compiler

class GeneratorSequenceTypeFacts {
    static func IsSequenceReturnType(typeInfo: TypeInfo, isAsyncGenerator: bool): bool {
        generic := typeInfo as GenericTypeInfo
        if generic == null {
            return false
        }

        definition := generic.GenericDefinition
        if definition != null && LoopSequenceTypeFacts.IsDeclaredShape(definition) {
            return false
        }
        return IsGeneratorSequenceTypeName(generic.Name, generic.TypeArguments.Count, isAsyncGenerator)
    }

    static func IsGeneratorSequenceTypeName(name: string, arity: int, isAsyncGenerator: bool): bool {
        if arity != 1 {
            return false
        }

        unqualifiedName := StripGenericArity(UnqualifiedTypeName(name))

        if isAsyncGenerator {
            return unqualifiedName == "IAsyncEnumerable"
        }

        // A `func*` IS the lazy sequence, so it returns the sequence interface and nothing that
        // would promise more than a lazy machine can give (a `Count`, an indexer, `Add`). C# refuses
        // `List<T>` and the collection interfaces as iterator returns too (CS1624).
        return unqualifiedName == "IEnumerable"
    }

    static func ExpectedSequenceKind(isAsyncGenerator: bool): string {
        if isAsyncGenerator {
            return "`IAsyncEnumerable<T>`"
        }

        return "`IEnumerable<T>`"
    }

    static func ReturnTypeSuggestion(isAsyncGenerator: bool): string {
        if isAsyncGenerator {
            return "Use `IAsyncEnumerable<T>` for `async func*`."
        }

        return "Use `IEnumerable<T>` for `func*`; to hand back a materialized list, write an ordinary `func` that builds and returns it."
    }

    static func UnqualifiedTypeName(value: string): string {
        lastDot := -1
        index := 0
        while index < value.Length {
            if value[index] == '.' {
                lastDot = index
            }

            index = index + 1
        }

        if lastDot >= 0 && lastDot + 1 < value.Length {
            return value.Substring(lastDot + 1)
        }

        return value
    }

    static func StripGenericArity(value: string): string {
        index := 0
        while index < value.Length {
            if value[index] == '`' {
                return value.Substring(0, index)
            }

            index = index + 1
        }

        return value
    }
}
