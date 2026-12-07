namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit
import System.Text
import NSharpLang.Compiler

// THE OVERLOAD A CALL WITH A LAMBDA ARGUMENT BINDS IS DECIDED ONCE, BY THE ANALYZER.
//
// A lambda has no type of its own: which delegate it becomes depends on which overload is chosen,
// and which overload is chosen depends on what the lambda's body does with the delegate's inputs.
// The analyzer answers that question with the C# rules (exact parameter count and ref-kind,
// inferred return type, an `async` lambda preferring a task-returning delegate, better conversion
// from expression) and records the answer at the call's `(` position as an
// `AnalyzerInvocationBinding`. The lowerings used to answer it a second time, each with its own
// partial model of a lambda — the IL emitter's contextual tier, the state-machine body planner's
// argument facts — and wherever their models were weaker the call was declined (`Parallel.For`
// with an `Action<int>` and an `Action<long>` overload) or bound differently from the analyzer.
//
// This owner is the hand-off: it finds the analyzer's binding for a columnar call node, says
// whether a reflected candidate IS the analyzer's selection (by its declaration, which is the same
// across a `MetadataLoadContext`, a reference assembly and the runtime's own copy), and gives the
// delegate type each lambda argument was converted to. A lowering that has the analyzer's answer
// follows it; one that has none (a compilation without a semantic model) keeps its own resolution.
class ColumnarAnalyzerCallSelection {

    // The analyzer's binding for the call whose columnar node is `callNode`. The analyzer keys a call
    // by its `(` token, and the columnar call node's span is its callee's, so the parenthesis is
    // found by scanning forward from the callee over whitespace and a balanced type-argument list.
    // `sourceOffset` is where `nodes`' spans start in the file `source` belongs to: zero for a
    // whole-file table.
    static func TryGetInvocationBinding(semanticModel: SemanticModel?, nodes: ColumnarNodeTable, source: string, sourceOffset: int, fileSource: string, callNode: int, out binding: AnalyzerInvocationBinding?): bool {
        binding = null
        if semanticModel == null || nodes == null || source == null || fileSource == null || callNode < 0 || callNode >= nodes.Kinds.Length || nodes.ChildCount(callNode) < 1 {
            return false
        }

        callee := nodes.Child(callNode, 0)
        calleeEnd := nodes.SpanStart(callee) + nodes.SpanLength(callee)
        parenthesis := FindArgumentListStart(source, calleeEnd)
        if parenthesis < 0 {
            return false
        }

        sourceFile := new ColumnarSourceFile("", fileSource, 0, ColumnarEmissionPlanner.BuildLineStarts(fileSource))
        position := ColumnarEmissionPlanner.PositionAt(sourceFile, sourceOffset + parenthesis)
        line: int = position.Line
        column: int = position.Column
        selected: AnalyzerInvocationBinding? = null
        if AnalyzerInvocationBindings.TryGetAt(semanticModel, line, column, out selected) {
            binding = selected
            return true
        }
        return false
    }

    // The `(` that opens a call's argument list, scanning from the end of its callee. Only
    // whitespace and one `<...>` type-argument list may stand between them; anything else means the
    // node is not a parenthesised call and there is no position to ask about.
    static func FindArgumentListStart(source: string, start: int): int {
        if start < 0 {
            return -1
        }

        depth := 0
        index := start
        while index < source.Length {
            character := source[index]
            if character == '<' {
                depth += 1
            } else if character == '>' {
                depth -= 1
                if depth < 0 {
                    return -1
                }
            } else if character == '(' && depth == 0 {
                return index
            } else if depth == 0 && !Char.IsWhiteSpace(character) {
                return -1
            }
            index += 1
        }

        return -1
    }

    // Whether `candidate` is the method the analyzer selected, compared by DECLARATION: the declaring
    // type's definition, the name, the generic arity and every parameter written in terms of the
    // declaration's own type parameters. A closed instantiation and its open definition are the
    // same declaration, which is what lets a candidate the lowering has not closed yet be matched.
    static func IsSameDeclaration(candidate: MethodInfo?, selected: MethodInfo?): bool {
        if candidate == null || selected == null {
            return false
        }

        return DeclarationKey(candidate) == DeclarationKey(selected)
    }

    static func DeclarationKey(method: MethodInfo): string {
        definition := DeclarationOf(method)
        builder := new StringBuilder()
        declaringType := definition.DeclaringType
        if declaringType != null {
            builder.Append(TypeKey(GenericDefinitionOf(declaringType)))
        }
        builder.Append("::")
        builder.Append(definition.Name)
        builder.Append("`")
        builder.Append(definition.IsGenericMethod ? definition.GetGenericArguments().Length : 0)
        builder.Append("(")
        parameters := definition.GetParameters()
        index := 0
        while index < parameters.Length {
            if index > 0 {
                builder.Append(",")
            }
            builder.Append(TypeKey(parameters[index].ParameterType))
            index += 1
        }
        builder.Append(")")
        return builder.ToString()
    }

    // The method as declared: a closed generic method answers its generic method definition, and a
    // member of a constructed generic type answers the same member on the type's definition (found by
    // metadata token, which is stable within one loaded assembly).
    static func DeclarationOf(method: MethodInfo): MethodInfo {
        definition := method
        if definition.IsGenericMethod && !definition.IsGenericMethodDefinition {
            definition = definition.GetGenericMethodDefinition()
        }

        declaringType := definition.DeclaringType
        if declaringType == null || !declaringType.IsGenericType || declaringType.IsGenericTypeDefinition {
            return definition
        }

        openType := declaringType.GetGenericTypeDefinition()
        try {
            for openMethod in openType.GetMethods(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static | BindingFlags.DeclaredOnly) {
                if openMethod.MetadataToken == definition.MetadataToken && openMethod.Name == definition.Name {
                    return openMethod
                }
            }
        } catch {
            return definition
        }

        return definition
    }

    static func GenericDefinitionOf(type: Type): Type {
        if type.IsGenericType && !type.IsGenericTypeDefinition {
            return type.GetGenericTypeDefinition()
        }

        return type
    }

    // A load-context-independent spelling of a declared parameter type. A type parameter is named by
    // its owner and position (`!0` for the type's, `!!0` for the method's), so the spelling does not
    // depend on which instantiation the candidate came from.
    static func TypeKey(type: Type): string {
        if type.IsGenericParameter {
            if type.DeclaringMethod != null {
                return "!!" + type.GenericParameterPosition.ToString()
            }
            return "!" + type.GenericParameterPosition.ToString()
        }
        if type.IsByRef {
            return TypeKey(type.GetElementType()) + "&"
        }
        if type.IsPointer {
            return TypeKey(type.GetElementType()) + "*"
        }
        if type.IsArray {
            rank := type.GetArrayRank()
            if rank == 1 && type.Name.EndsWith("[]") {
                return TypeKey(type.GetElementType()) + "[]"
            }
            return TypeKey(type.GetElementType()) + "[" + rank.ToString() + "]"
        }
        if type.IsGenericType && !type.IsGenericTypeDefinition {
            builder := new StringBuilder()
            builder.Append(TypeKey(type.GetGenericTypeDefinition()))
            builder.Append("<")
            arguments := type.GetGenericArguments()
            index := 0
            while index < arguments.Length {
                if index > 0 {
                    builder.Append(",")
                }
                builder.Append(TypeKey(arguments[index]))
                index += 1
            }
            builder.Append(">")
            return builder.ToString()
        }

        return type.FullName ?? (type.Namespace + "." + type.Name)
    }

    // The runtime's own copy of a type the analyzer read through its `MetadataLoadContext`, found by
    // assembly-qualified identity (or, for an assembly loaded under another version, by simple
    // assembly name and full type name). A type already in the runtime or being built is itself.
    static func RuntimeTypeOf(metadataType: Type): Type? {
        if metadataType is TypeBuilder || metadataType.Assembly.IsDynamic {
            return metadataType
        }
        qualifiedName := metadataType.AssemblyQualifiedName
        if qualifiedName != null {
            loaded := Type.GetType(qualifiedName, false)
            if loaded != null {
                return loaded
            }
        }
        fullName := metadataType.FullName
        if fullName == null {
            return null
        }
        assemblyName := metadataType.Assembly.GetName().Name
        for loadedAssembly in AppDomain.CurrentDomain.GetAssemblies() {
            if loadedAssembly.GetName().Name != assemblyName {
                continue
            }
            candidate := loadedAssembly.GetType(fullName, false)
            if candidate != null {
                return candidate
            }
        }
        return null
    }

    // The type the analyzer converted written argument `argumentIndex` to, or null.
    static func ArgumentParameterType(binding: AnalyzerInvocationBinding?, argumentIndex: int): TypeInfo? {
        if binding == null {
            return null
        }

        types := binding.ArgumentParameterTypes
        if types == null || argumentIndex < 0 || argumentIndex >= types.Length {
            return null
        }

        return types[argumentIndex]
    }
}
