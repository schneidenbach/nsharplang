namespace NSharpLang.Compiler.Columnar

import System
import System.IO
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
    // by its `(` token. The columnar parser anchors `nodes.ValueStart(callNode)` directly at `(`; if
    // a synthetic or hand-built node does not carry that anchor, scan forward from the callee over
    // trivia and a balanced type-argument list. `sourceOffset` is where `nodes`' spans start in
    // `fileSource`: zero for a whole-file table.
    static func TryGetInvocationBinding(semanticModel: SemanticModel?, nodes: ColumnarNodeTable, source: string, sourceOffset: int, fileSource: string, callNode: int, out binding: AnalyzerInvocationBinding?): bool {
        binding = null
        if semanticModel == null || nodes == null || source == null || fileSource == null || callNode < 0 || callNode >= nodes.Kinds.Length || nodes.ChildCount(callNode) < 1 {
            return false
        }

        parenthesis := CallOpenParenOffset(nodes, source, callNode)
        if parenthesis < 0 {
            callee := nodes.Child(callNode, 0)
            calleeEnd := nodes.SpanStart(callee) + nodes.SpanLength(callee)
            parenthesis = FindArgumentListStart(source, calleeEnd)
        }
        if parenthesis < 0 {
            return false
        }

        sourceFile := new ColumnarSourceFile("", fileSource, 0, ColumnarEmissionPlanner.BuildLineStarts(fileSource))
        position := ColumnarEmissionPlanner.PositionAt(sourceFile, sourceOffset + parenthesis)
        line: int = position.Line
        column: int = position.Column
        selected: AnalyzerInvocationBinding? = null
        if semanticModel.TryGetInvocationBindingAt(line, column, out selected) {
            binding = selected
            return true
        }
        return false
    }

    // Both parsers anchor an invocation at its opening parenthesis.
    static func CallOpenParenOffset(nodes: ColumnarNodeTable, source: string, callIdx: int): int {
        offset := nodes.ValueStart(callIdx)
        if offset < 0 || offset >= source.Length || source[offset] != '(' {
            return -1
        }
        return offset
    }

    // The reflected method the analyzer bound the call at `callIdx` to when its name matches and
    // its arguments are positional (including a `params` tail; for a reduced extension, the receiver
    // fills parameter 0).
    static func TryGetBoundReflectedMethod(model: SemanticModel?, nodes: ColumnarNodeTable, source: string, callIdx: int, memberName: string, out method: MethodInfo?, out isExtension: bool): bool {
        method = null
        isExtension = false
        let binding: AnalyzerInvocationBinding? = null
        if !TryGetInvocationBinding(model, nodes, source, 0, source, callIdx, out binding) || binding == null {
            return false
        }

        reflected := binding.ReflectedMethod
        if reflected == null || reflected.Name != memberName {
            return false
        }

        if binding.IsExtension {
            if !IsPositional(binding.ParameterIndexByArgument, 0) && !IsPositional(binding.ParameterIndexByArgument, 1) {
                return false
            }
        } else if !IsPositional(binding.ParameterIndexByArgument, 0) {
            return false
        }

        method = reflected
        isExtension = binding.IsExtension
        return true
    }

    // Arguments written in parameter order, permitting a `params` tail that packs trailing arguments
    // into one parameter slot.
    static func IsPositional(parameterIndexByArgument: int[]?, offset: int): bool {
        if parameterIndexByArgument == null {
            return true
        }

        tailSlot := -1
        index := 0
        while index < parameterIndexByArgument.Length {
            placed := parameterIndexByArgument[index]
            if placed >= 0 && placed != index + offset {
                if tailSlot < 0 && placed < index + offset && index > 0 && parameterIndexByArgument[index - 1] == placed {
                    tailSlot = placed
                } else if placed != tailSlot {
                    return false
                }
            } else if placed >= 0 && tailSlot >= 0 {
                return false
            }

            index = index + 1
        }

        return true
    }

    // The analyzer's binding for the `new` expression whose columnar node is `newNode`, keyed by the
    // `new` keyword, which is where the node's span starts.
    static func TryGetConstructionBinding(semanticModel: SemanticModel?, nodes: ColumnarNodeTable, sourceOffset: int, fileSource: string, newNode: int, out binding: AnalyzerConstructionBinding?): bool {
        binding = null
        if semanticModel == null || nodes == null || fileSource == null || newNode < 0 || newNode >= nodes.Kinds.Length {
            return false
        }

        sourceFile := new ColumnarSourceFile("", fileSource, 0, ColumnarEmissionPlanner.BuildLineStarts(fileSource))
        position := ColumnarEmissionPlanner.PositionAt(sourceFile, sourceOffset + nodes.SpanStart(newNode))
        line: int = position.Line
        column: int = position.Column
        selected: AnalyzerConstructionBinding? = null
        if semanticModel.TryGetConstructionBindingAt(line, column, out selected) {
            binding = selected
            return true
        }
        return false
    }

    // Whether `candidate` is the constructor the analyzer selected, by declaration: the declaring
    // type's definition and every parameter as the definition spells it.
    static func IsSameConstructorDeclaration(candidate: ConstructorInfo?, selected: ConstructorInfo?): bool {
        if candidate == null || selected == null {
            return false
        }

        return ConstructorDeclarationKey(candidate) == ConstructorDeclarationKey(selected)
    }

    static func ConstructorDeclarationKey(constructor: ConstructorInfo): string {
        definition := constructor
        declaringType := constructor.DeclaringType
        if declaringType != null && declaringType.IsGenericType && !declaringType.IsGenericTypeDefinition {
            openType := declaringType.GetGenericTypeDefinition()
            for openConstructor in openType.GetConstructors(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance) {
                if openConstructor.MetadataToken == constructor.MetadataToken {
                    definition = openConstructor
                }
            }
        }

        builder := new StringBuilder()
        definitionType := definition.DeclaringType
        if definitionType != null {
            builder.Append(TypeKey(GenericDefinitionOf(definitionType)))
        }
        builder.Append("::.ctor(")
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

    // The `(` that opens a call's argument list, scanning from the end of its callee. Only
    // trivia and one `<...>` type-argument list may stand between them; anything else means the
    // node is not a parenthesised call and there is no position to ask about.
    static func FindArgumentListStart(source: string, start: int): int {
        if start < 0 {
            return -1
        }

        depth := 0
        index := start
        while index < source.Length {
            character := source[index]
            if character == '/' && index + 1 < source.Length {
                if source[index + 1] == '*' {
                    end := source.IndexOf("*/", index + 2, StringComparison.Ordinal)
                    if end < 0 {
                        return -1
                    }
                    index = end + 2
                    continue
                }
                if source[index + 1] == '/' {
                    index += 2
                    while index < source.Length && source[index] != '\n' && source[index] != '\r' {
                        index += 1
                    }
                    continue
                }
            }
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
        left := DeclarationKey(candidate)
        if left == null {
            return false
        }

        right := DeclarationKey(selected)
        return right != null && left == right
    }

    // THE DECLARATION A METHOD HANDLE NAMES, as text that is equal across load contexts
    // (`Declaring.Type.FullName::Name`arity(param, param)`). Null when the handle cannot be read
    // (for example a builder-bound instantiation that answers no metadata queries).
    static func DeclarationKey(method: MethodInfo?): string? {
        if method == null {
            return null
        }

        try {
            definition := DeclarationOf(method)
            declaringType := definition.DeclaringType
            if declaringType == null {
                return null
            }

            builder := new StringBuilder()
            builder.Append(TypeKey(GenericDefinitionOf(declaringType)))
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
        } catch ex: NotSupportedException {
            return null
        } catch ex: NotImplementedException {
            return null
        } catch ex: InvalidOperationException {
            return null
        } catch ex: ArgumentException {
            return null
        } catch ex: TypeLoadException {
            return null
        }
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
        element := type.GetElementType()
        if element != null {
            if type.IsByRef {
                return TypeKey(element) + "&"
            }
            if type.IsPointer {
                return TypeKey(element) + "*"
            }
            if type.IsArray {
                rank := type.GetArrayRank()
                if rank == 1 && ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(type) {
                    return TypeKey(element) + "[]"
                }
                return TypeKey(element) + "[" + new string(',', rank - 1) + "]"
            }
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

    // The runtime's own copy of a type the analyzer read through its `MetadataLoadContext`. A named
    // type is first looked up in THIS compilation's reference scan (`scope`), because the process can
    // hold the same assembly in several load contexts (other workspace members, the compiler's own
    // dependencies) and only the scan's copy is the one emission binds against. Without a scope, or on
    // a miss, it is found by assembly-qualified identity, then by simple assembly name and full type
    // name. A constructed generic, an array and a by-ref are mapped part by part. A type already in the
    // runtime or being built is itself.
    static func RuntimeTypeOf(metadataType: Type): Type? {
        return RuntimeTypeOf(metadataType, null)
    }

    static func RuntimeTypeOf(metadataType: Type, scope: ColumnarBindingScopeFacts?): Type? {
        if metadataType is TypeBuilder || metadataType.Assembly.IsDynamic {
            return metadataType
        }
        element := metadataType.GetElementType()
        if element != null && (metadataType.IsArray || metadataType.IsByRef) {
            mappedElement := RuntimeTypeOf(element, scope)
            if mappedElement == null {
                return null
            }
            if metadataType.IsByRef {
                return mappedElement.MakeByRefType()
            }
            if metadataType.Name.EndsWith("[]") {
                return mappedElement.MakeArrayType()
            }
            return mappedElement.MakeArrayType(metadataType.GetArrayRank())
        }
        if metadataType.IsGenericType && !metadataType.IsGenericTypeDefinition {
            mappedDefinition := RuntimeTypeOf(metadataType.GetGenericTypeDefinition(), scope)
            if mappedDefinition == null {
                return null
            }
            metadataArguments := metadataType.GetGenericArguments()
            arguments := new Type[](metadataArguments.Length)
            index := 0
            while index < metadataArguments.Length {
                mappedArgument := RuntimeTypeOf(metadataArguments[index], scope)
                if mappedArgument == null {
                    return null
                }
                arguments[index] = mappedArgument
                index += 1
            }
            try {
                return mappedDefinition.MakeGenericType(arguments)
            } catch failure: ArgumentException {
                return null
            }
        }
        if scope != null {
            scanned := typeof(object)
            if scope.TryResolveScannedRuntimeType(metadataType, out scanned) {
                return scanned
            }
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

    // An analyzer type as a runtime type, for the shapes that need no lowering context: a reflected
    // type (mapped out of the metadata load context), a built-in, `T?`, and a construction over a
    // definition of those shapes. Anything else (a source type, a type parameter) answers false.
    static func TryResolveRuntimeType(typeInfo: TypeInfo?, scope: ColumnarBindingScopeFacts?, out runtimeType: Type?): bool {
        runtimeType = null
        if typeInfo == null {
            return false
        }

        reflected := typeInfo as ReflectionTypeInfo
        if reflected != null {
            metadataType := reflected.Type
            if metadataType == null {
                return false
            }
            mapped := RuntimeTypeOf(metadataType, scope)
            runtimeType = mapped
            return mapped != null
        }

        builtIn := AnalyzerWellKnownTypeFacts.BuiltInRuntimeClrType(typeInfo)
        if builtIn != null {
            runtimeType = builtIn
            return true
        }

        nullable := typeInfo as NullableTypeInfo
        if nullable != null {
            inner: Type? = null
            innerFound := TryResolveRuntimeType(nullable.InnerType, scope, out inner)
            if !innerFound || inner == null {
                return false
            }
            if !inner.IsValueType {
                runtimeType = inner
                return true
            }
            nullableArguments := new Type[](1)
            nullableArguments[0] = inner
            runtimeType = ColumnarTypeOfPlanner.RequiredNullableDefinition().MakeGenericType(nullableArguments)
            return true
        }

        generic := typeInfo as GenericTypeInfo
        if generic == null || generic.GenericDefinition == null {
            return false
        }
        definition: Type? = null
        definitionFound := TryResolveRuntimeType(generic.GenericDefinition, scope, out definition)
        if !definitionFound || definition == null {
            return false
        }
        openDefinition: Type = definition
        if definition.IsGenericType && !definition.IsGenericTypeDefinition {
            openDefinition = definition.GetGenericTypeDefinition()
        }
        if !openDefinition.IsGenericTypeDefinition || openDefinition.GetGenericArguments().Length != generic.TypeArguments.Count {
            return false
        }
        arguments := new Type[](generic.TypeArguments.Count)
        index := 0
        while index < arguments.Length {
            argument: Type? = null
            argumentFound := TryResolveRuntimeType(generic.TypeArguments[index], scope, out argument)
            if !argumentFound || argument == null {
                return false
            }
            arguments[index] = argument
            index += 1
        }
        try {
            closed := openDefinition.MakeGenericType(arguments)
            runtimeType = closed
            return closed != null
        } catch failure: ArgumentException {
            return false
        }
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

    // THE ANALYZER'S TYPE ARGUMENTS, APPLIED TO THE EMITTER'S DECLARATION. Only shared-framework
    // types are carried across by assembly-qualified identity; application references stay with
    // the emitter's own resolution.
    static func TryCloseLikeAnalyzer(analyzerMethod: MethodInfo?, runtimeDefinition: MethodInfo?, out closed: MethodInfo?): bool {
        closed = null
        if analyzerMethod == null || runtimeDefinition == null || !runtimeDefinition.IsGenericMethodDefinition || !analyzerMethod.IsGenericMethod || analyzerMethod.IsGenericMethodDefinition {
            return false
        }

        analyzerArguments := analyzerMethod.GetGenericArguments()
        if analyzerArguments.Length != runtimeDefinition.GetGenericArguments().Length {
            return false
        }

        runtimeArguments := new Type[](analyzerArguments.Length)
        index := 0
        while index < analyzerArguments.Length {
            let mapped: Type? = null
            if !TryGetFrameworkRuntimeType(analyzerArguments[index], out mapped) || mapped == null {
                return false
            }

            runtimeArguments[index] = mapped
            index = index + 1
        }

        let made: MethodInfo? = null
        try {
            made = runtimeDefinition.MakeGenericMethod(runtimeArguments)
        } catch ex: ArgumentException {
            made = null
        }

        closed = made
        return made != null
    }

    private static func TryGetFrameworkRuntimeType(shape: Type, out runtimeType: Type?): bool {
        runtimeType = null
        if shape == null || shape.IsGenericParameter || shape.IsPointer || shape.IsByRef {
            return false
        }

        if shape.IsArray {
            let element: Type? = null
            if !TryGetFrameworkRuntimeType(RequiredElement(shape), out element) || element == null {
                return false
            }

            if ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(shape) {
                runtimeType = element.MakeArrayType()
            } else {
                runtimeType = element.MakeArrayType(shape.GetArrayRank())
            }

            return true
        }

        if shape.IsGenericType && !shape.IsGenericTypeDefinition {
            let definition: Type? = null
            if !TryGetFrameworkRuntimeType(shape.GetGenericTypeDefinition(), out definition) || definition == null {
                return false
            }

            arguments := shape.GetGenericArguments()
            runtimeArguments := new Type[](arguments.Length)
            index := 0
            while index < arguments.Length {
                let argument: Type? = null
                if !TryGetFrameworkRuntimeType(arguments[index], out argument) || argument == null {
                    return false
                }

                runtimeArguments[index] = argument
                index = index + 1
            }

            runtimeType = definition.MakeGenericType(runtimeArguments)
            return true
        }

        qualifiedName := shape.AssemblyQualifiedName
        if qualifiedName == null {
            return false
        }

        let resolved: Type? = null
        try {
            resolved = Type.GetType(qualifiedName, false)
        } catch ex: IOException {
            resolved = null
        } catch ex: BadImageFormatException {
            resolved = null
        }

        if resolved == null || !IsSharedFrameworkAssembly(resolved.Assembly) {
            return false
        }

        runtimeType = resolved
        return true
    }

    private static func IsSharedFrameworkAssembly(assembly: Assembly): bool {
        location := assembly.Location
        coreLocation := typeof(object).Assembly.Location
        if location == null || location.Length == 0 || coreLocation == null || coreLocation.Length == 0 {
            return false
        }

        return String.Equals(System.IO.Path.GetDirectoryName(location), System.IO.Path.GetDirectoryName(coreLocation), StringComparison.Ordinal)
    }

    private static func RequiredElement(shape: Type): Type {
        element := shape.GetElementType()
        if element == null {
            throw new InvalidOperationException("An array, pointer or by-ref type has no element type.")
        }

        return element
    }
}

// THE ANALYZER'S CHOICE, FOUND ON THE EMITTER'S OWN TYPES AND NOT YET WRITTEN.
//
// Choosing and writing are two steps so that preflight can ask for the result type before any
// instruction exists. Exactly one of `Ordinary` and `Contextual` is set.
class ColumnarAnalyzerBoundCallSelection {
    Ordinary: ColumnarOrdinaryRuntimeDirectCallSelection?
    Contextual: ColumnarExtensionMethodCandidate?
    IsExtension: bool
    IsStatic: bool
    ReturnType: Type

    constructor(ordinary: ColumnarOrdinaryRuntimeDirectCallSelection?, contextual: ColumnarExtensionMethodCandidate?, isExtension: bool, isStatic: bool, returnType: Type) {
        Ordinary = ordinary
        Contextual = contextual
        IsExtension = isExtension
        IsStatic = isStatic
        ReturnType = returnType
    }
}
