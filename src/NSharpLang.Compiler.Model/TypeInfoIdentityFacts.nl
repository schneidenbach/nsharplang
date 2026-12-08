namespace NSharpLang.Compiler

import System
import System.Globalization
import System.Reflection
import System.Reflection.Emit


// Exact semantic identity for analyzer TypeInfo values. Nominal source types are canonical
// declaration handles and therefore compare by reference; recursively composed types compare
// their shape without falling back to display-name equality for nominal leaves.
class TypeInfoIdentityFacts {
    static func AreEqual(left: TypeInfo, right: TypeInfo): bool {
        if Object.ReferenceEquals(left, right) {
            return true
        }
        leftByRef := left as ByRefTypeInfo
        rightByRef := right as ByRefTypeInfo
        if leftByRef != null && rightByRef != null {
            return AreEqual(leftByRef.InnerType, rightByRef.InnerType)
        }

        leftArray := left as ArrayTypeInfo
        rightArray := right as ArrayTypeInfo
        if leftArray != null && rightArray != null {
            return AreEqual(leftArray.ElementType, rightArray.ElementType)
        }

        leftNullable := left as NullableTypeInfo
        rightNullable := right as NullableTypeInfo
        if leftNullable != null && rightNullable != null {
            return AreEqual(leftNullable.InnerType, rightNullable.InnerType)
        }

        // AN OBLIVIOUS SHELL IS TRANSPARENT ON EITHER SIDE, NOT ONLY ON BOTH. It says the metadata
        // carried no nullability for that position — which is what an assembly compiled without the
        // nullable context says about every reference in it — and C# treats an oblivious annotation as
        // compatible with an annotated one and an unannotated one alike. The analyzer ALREADY strips
        // the shell at the top of a comparison (`ResolveDeclaredAlias` does), so it was transparent
        // for `string` and opaque one level down, and `string![]` — which is how an N#-emitted
        // `string[]` parameter reads back — refused a `string[]` argument while the same method's
        // `string` and `int[]` parameters both resolved.
        //
        // A `?` IS STILL NOT AN `!`. Unwrapping compares the shell's INNER type against the other
        // side, so `string![]` matches `string[]` and does not match `string?[]`: obliviousness is an
        // absence of information, and an explicit nullable annotation is information.
        leftOblivious := left as ObliviousTypeInfo
        rightOblivious := right as ObliviousTypeInfo
        if leftOblivious != null && rightOblivious != null {
            return AreEqual(leftOblivious.InnerType, rightOblivious.InnerType)
        }

        if leftOblivious != null {
            return AreEqual(leftOblivious.InnerType, right)
        }

        if rightOblivious != null {
            return AreEqual(left, rightOblivious.InnerType)
        }

        leftGeneric := left as GenericTypeInfo
        rightGeneric := right as GenericTypeInfo
        if leftGeneric != null && rightGeneric != null {
            if leftGeneric.TypeArguments.Count != rightGeneric.TypeArguments.Count {
                return false
            }

            leftDefinition := leftGeneric.GenericDefinition
            rightDefinition := rightGeneric.GenericDefinition
            if leftDefinition != null || rightDefinition != null {
                if leftDefinition == null || rightDefinition == null || !TypeDefinitionsEqual(leftDefinition, rightDefinition) {
                    return false
                }
            } else if !string.Equals(leftGeneric.Name, rightGeneric.Name, StringComparison.Ordinal) {
                return false
            }

            argumentIndex := 0
            while argumentIndex < leftGeneric.TypeArguments.Count {
                if !AreEqual(leftGeneric.TypeArguments[argumentIndex], rightGeneric.TypeArguments[argumentIndex]) {
                    return false
                }
                argumentIndex = argumentIndex + 1
            }
            return true
        }

        leftTuple := left as TupleTypeInfo
        rightTuple := right as TupleTypeInfo
        if leftTuple != null && rightTuple != null {
            if leftTuple.Elements.Count != rightTuple.Elements.Count {
                return false
            }
            elementIndex := 0
            while elementIndex < leftTuple.Elements.Count {
                leftElement := leftTuple.Elements[elementIndex]
                rightElement := rightTuple.Elements[elementIndex]
                if !AreEqual(leftElement.Type, rightElement.Type) {
                    return false
                }
                elementIndex = elementIndex + 1
            }
            return true
        }

        leftUnion := left as AnonymousUnionTypeInfo
        rightUnion := right as AnonymousUnionTypeInfo
        if leftUnion != null && rightUnion != null {
            if leftUnion.Arms.Count != rightUnion.Arms.Count {
                return false
            }
            armIndex := 0
            while armIndex < leftUnion.Arms.Count {
                if !AreEqual(leftUnion.Arms[armIndex], rightUnion.Arms[armIndex]) {
                    return false
                }
                armIndex = armIndex + 1
            }
            return true
        }

        // TWO ANONYMOUS OBJECTS ARE ONE TYPE when they list the same names in the same order over
        // identical property types — where each was written does not enter into it.
        leftAnonymous := left as AnonymousObjectTypeInfo
        rightAnonymous := right as AnonymousObjectTypeInfo
        if leftAnonymous != null || rightAnonymous != null {
            if leftAnonymous == null || rightAnonymous == null || leftAnonymous.Properties.Count != rightAnonymous.Properties.Count {
                return false
            }
            propertyIndex := 0
            while propertyIndex < leftAnonymous.Properties.Count {
                leftProperty := leftAnonymous.Properties[propertyIndex]
                rightProperty := rightAnonymous.Properties[propertyIndex]
                if !string.Equals(leftProperty.Name, rightProperty.Name, StringComparison.Ordinal) || !AreEqual(leftProperty.Type, rightProperty.Type) {
                    return false
                }
                propertyIndex = propertyIndex + 1
            }
            return true
        }

        leftFunction := left as FunctionTypeInfo
        rightFunction := right as FunctionTypeInfo
        if leftFunction != null && rightFunction != null {
            leftParameters := leftFunction.ParameterTypes
            rightParameters := rightFunction.ParameterTypes
            if leftParameters == null || rightParameters == null || leftParameters.Count != rightParameters.Count {
                return false
            }
            if !FunctionModifiersWellFormed(leftFunction, leftParameters.Count) || !FunctionModifiersWellFormed(rightFunction, rightParameters.Count) || leftFunction.HasParamsParameter != rightFunction.HasParamsParameter {
                return false
            }
            parameterIndex := 0
            while parameterIndex < leftParameters.Count {
                if !AreEqual(leftParameters[parameterIndex], rightParameters[parameterIndex]) || FunctionParameterModifierAt(leftFunction, parameterIndex) != FunctionParameterModifierAt(rightFunction, parameterIndex) {
                    return false
                }
                parameterIndex = parameterIndex + 1
            }
            leftReturn := leftFunction.ReturnType
            rightReturn := rightFunction.ReturnType
            return leftReturn != null && rightReturn != null && AreEqual(leftReturn, rightReturn)
        }

        leftReflection := left as ReflectionTypeInfo
        rightReflection := right as ReflectionTypeInfo
        if leftReflection != null && rightReflection != null {
            return HaveSameReflectionTypeIdentity(leftReflection.Type, rightReflection.Type)
        }

        leftSimple := left as SimpleTypeInfo
        rightSimple := right as SimpleTypeInfo
        if leftSimple != null && rightSimple != null {
            return string.Equals(leftSimple.Name, rightSimple.Name, StringComparison.Ordinal)
        }

        leftExternal := left as ExternalTypeInfo
        rightExternal := right as ExternalTypeInfo
        if leftExternal != null && rightExternal != null {
            return string.Equals(leftExternal.Name, rightExternal.Name, StringComparison.Ordinal)
        }

        leftUnknown := left as UnknownTypeInfo
        rightUnknown := right as UnknownTypeInfo
        if leftUnknown != null || rightUnknown != null {
            return leftUnknown != null && rightUnknown != null && leftUnknown.Kind == rightUnknown.Kind
        }

        leftRow := left as SoaRowTypeInfo
        rightRow := right as SoaRowTypeInfo
        if leftRow != null || rightRow != null {
            return leftRow != null && rightRow != null && Object.ReferenceEquals(leftRow.Declaration, rightRow.Declaration)
        }

        if IsNominalSourceType(left) || IsNominalSourceType(right) {
            return false
        }
        return false
    }

    static func HaveSameReflectionTypeIdentity(left: Type, right: Type): bool {
        if Object.ReferenceEquals(left, right) {
            return true
        }
        if IsBuilderBound(left) || IsBuilderBound(right) {
            return false
        }

        if left.IsGenericParameter || right.IsGenericParameter {
            return HaveSameGenericParameterIdentity(left, right)
        }

        if left.IsByRef || right.IsByRef {
            if !left.IsByRef || !right.IsByRef {
                return false
            }
            leftElement := left.GetElementType()
            rightElement := right.GetElementType()
            return leftElement != null && rightElement != null && HaveSameReflectionTypeIdentity(leftElement, rightElement)
        }

        if left.IsArray || right.IsArray {
            if !left.IsArray || !right.IsArray || left.GetArrayRank() != right.GetArrayRank() || ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(left) != ColumnarTypeEquivalenceFacts.IsSafeSzArrayType(right) {
                return false
            }
            leftElement := left.GetElementType()
            rightElement := right.GetElementType()
            return leftElement != null && rightElement != null && HaveSameReflectionTypeIdentity(leftElement, rightElement)
        }

        if left.IsGenericType || right.IsGenericType {
            if !left.IsGenericType || !right.IsGenericType {
                return false
            }

            leftDefinition := left
            if !left.IsGenericTypeDefinition {
                leftDefinition = left.GetGenericTypeDefinition()
            }
            rightDefinition := right
            if !right.IsGenericTypeDefinition {
                rightDefinition = right.GetGenericTypeDefinition()
            }
            if !HaveSameNonConstructedReflectionTypeIdentity(leftDefinition, rightDefinition) {
                return false
            }

            if left.IsGenericTypeDefinition || right.IsGenericTypeDefinition {
                return left.IsGenericTypeDefinition && right.IsGenericTypeDefinition
            }

            leftArguments := left.GetGenericArguments()
            rightArguments := right.GetGenericArguments()
            if leftArguments.Length != rightArguments.Length {
                return false
            }
            argumentIndex := 0
            while argumentIndex < leftArguments.Length {
                if !HaveSameReflectionTypeIdentity(leftArguments[argumentIndex], rightArguments[argumentIndex]) {
                    return false
                }
                argumentIndex = argumentIndex + 1
            }
            return true
        }

        return HaveSameNonConstructedReflectionTypeIdentity(left, right)
    }

    // Reference-pack assemblies may define a framework contract in System.Runtime while the
    // executing runtime defines the same contract in System.Private.CoreLib. Treat those two CLR
    // identities as equivalent only when their full type names and exact framework contract /
    // implementation assembly identities match. Same-spelled user types from other assemblies
    // remain distinct.
    static func HaveSameRuntimeAndReferenceTypeIdentity(referenceType: Type, runtimeType: Type): bool {
        if HaveSameReflectionTypeIdentity(referenceType, runtimeType) {
            return true
        }
        if referenceType == null || runtimeType == null || !string.Equals(referenceType.FullName, runtimeType.FullName, StringComparison.Ordinal) {
            return false
        }

        referenceAssembly := referenceType.Assembly.GetName()
        runtimeAssembly := runtimeType.Assembly.GetName()
        if !string.Equals(referenceAssembly.Name, "System.Runtime", StringComparison.Ordinal) || !string.Equals(runtimeAssembly.Name, "System.Private.CoreLib", StringComparison.Ordinal) {
            return false
        }

        referenceToken := referenceAssembly.GetPublicKeyToken()
        runtimeToken := runtimeAssembly.GetPublicKeyToken()
        return referenceToken != null && runtimeToken != null && Convert.ToHexString(referenceToken) == "B03F5F7F11D50A3A" && Convert.ToHexString(runtimeToken) == "7CEC85D7BEA7798E"
    }

    // THE GATE ABOVE `IsKnownGenericConversion`, AND THE TABLE IS THE ADMISSION ITSELF. A known
    // generic conversion is only consulted once BOTH sides carry a definition this table names, so a
    // conversion row published without its identity rows is dead: that is exactly how finding 97.6
    // survived the emitter's `Dictionary`/`SortedDictionary` -> `IReadOnlyDictionary` upcast row and
    // the analyser's matching `IsKnownGenericConversion` row — both were in place, and every
    // spelling still reported `NL202`, because the two-argument dictionary heads were absent HERE.
    // The three added rows are exactly the heads those two published rows name, and no more: the
    // read-only dictionary's KEY stays invariant (it is deliberately not a covariant target), so the
    // argument comparison the caller runs is unchanged.
    static func HasKnownRuntimeGenericDefinition(typeInfo: GenericTypeInfo): bool {
        definition := typeInfo.GenericDefinition as ReflectionTypeInfo
        if definition == null {
            return false
        }

        expectedIdentity := ""
        name := UnqualifiedTypeName(typeInfo.Name)
        if name == "IEnumerable" {
            expectedIdentity = "System.Collections.Generic.IEnumerable`1, System.Private.CoreLib"
        } else if name == "IQueryable" {
            expectedIdentity = "System.Linq.IQueryable`1, System.Linq.Expressions"
        } else if name == "ICollection" {
            expectedIdentity = "System.Collections.Generic.ICollection`1, System.Private.CoreLib"
        } else if name == "IList" {
            expectedIdentity = "System.Collections.Generic.IList`1, System.Private.CoreLib"
        } else if name == "IReadOnlyCollection" {
            expectedIdentity = "System.Collections.Generic.IReadOnlyCollection`1, System.Private.CoreLib"
        } else if name == "IReadOnlyList" {
            expectedIdentity = "System.Collections.Generic.IReadOnlyList`1, System.Private.CoreLib"
        } else if name == "List" {
            expectedIdentity = "System.Collections.Generic.List`1, System.Private.CoreLib"
        } else if name == "HashSet" {
            expectedIdentity = "System.Collections.Generic.HashSet`1, System.Private.CoreLib"
        } else if name == "Queue" {
            expectedIdentity = "System.Collections.Generic.Queue`1, System.Private.CoreLib"
        } else if name == "Stack" {
            expectedIdentity = "System.Collections.Generic.Stack`1, System.Collections"
        } else if name == "LinkedList" {
            expectedIdentity = "System.Collections.Generic.LinkedList`1, System.Collections"
        } else if name == "ISet" {
            expectedIdentity = "System.Collections.Generic.ISet`1, System.Private.CoreLib"
        } else if name == "SortedSet" {
            expectedIdentity = "System.Collections.Generic.SortedSet`1, System.Collections"
        } else if name == "Collection" {
            expectedIdentity = "System.Collections.ObjectModel.Collection`1, System.Private.CoreLib"
        } else if name == "ObservableCollection" {
            expectedIdentity = "System.Collections.ObjectModel.ObservableCollection`1, System.ObjectModel"
        } else if name == "Dictionary" {
            expectedIdentity = "System.Collections.Generic.Dictionary`2, System.Private.CoreLib"
        } else if name == "SortedDictionary" {
            expectedIdentity = "System.Collections.Generic.SortedDictionary`2, System.Collections"
        } else if name == "IReadOnlyDictionary" {
            expectedIdentity = "System.Collections.Generic.IReadOnlyDictionary`2, System.Private.CoreLib"
        } else {
            return false
        }

        expected := Type.GetType(expectedIdentity)
        return expected != null && HaveSameReflectionTypeIdentity(definition.Type, expected)
    }

    // Delegate definitions can arrive either from the runtime load context or from the
    // analyzer's MetadataLoadContext. Runtime Type.IsAssignableFrom cannot compare those
    // two universes, so classify the exact generic definition through its canonical CLR
    // MulticastDelegate base identity instead of through host-runtime Type objects.
    static func IsRuntimeDelegateDefinition(typeInfo: GenericTypeInfo): bool {
        reflection := typeInfo.GenericDefinition as ReflectionTypeInfo
        if reflection == null {
            return false
        }

        definition := reflection.Type
        if !definition.IsGenericType {
            return false
        }
        if !definition.IsGenericTypeDefinition {
            definition = definition.GetGenericTypeDefinition()
        }
        if definition.GetGenericArguments().Length != typeInfo.TypeArguments.Count {
            return false
        }

        baseType := definition.BaseType
        multicastDelegate := RequiredRuntimeTypes.Find("System.MulticastDelegate, System.Private.CoreLib")
        return baseType != null && multicastDelegate != null && HaveSameReflectionTypeIdentity(baseType, multicastDelegate)
    }

    // Span<T> has a single standard widening conversion to ReadOnlySpan<T>. Keep
    // this nominal: same-spelled source types and mismatched element identities
    // must not acquire the runtime conversion accidentally.
    static func IsRuntimeSpanToReadOnlySpanConversion(target: TypeInfo, source: TypeInfo): bool {
        targetGeneric := target as GenericTypeInfo
        sourceGeneric := source as GenericTypeInfo
        if targetGeneric == null || sourceGeneric == null || targetGeneric.TypeArguments.Count != 1 || sourceGeneric.TypeArguments.Count != 1 {
            return false
        }

        targetDefinition := targetGeneric.GenericDefinition as ReflectionTypeInfo
        sourceDefinition := sourceGeneric.GenericDefinition as ReflectionTypeInfo
        if targetDefinition == null || sourceDefinition == null {
            return false
        }

        runtimeSpan := RequiredRuntimeTypes.Find("System.Span`1, System.Private.CoreLib")
        runtimeReadOnlySpan := RequiredRuntimeTypes.Find("System.ReadOnlySpan`1, System.Private.CoreLib")
        return runtimeSpan != null && runtimeReadOnlySpan != null && HaveSameReflectionTypeIdentity(sourceDefinition.Type, runtimeSpan) && HaveSameReflectionTypeIdentity(targetDefinition.Type, runtimeReadOnlySpan) && AreEqual(targetGeneric.TypeArguments[0], sourceGeneric.TypeArguments[0])
    }

    static func IsInt32BackedRuntimeEnum(valueType: Type): bool {
        underlying := RuntimeEnumUnderlyingType(valueType)
        return underlying != null && underlying.FullName == "System.Int32"
    }

    // WHETHER AN ENUM DECLARES A MEMBER, asked of the two enum worlds the analyzer knows. Both are
    // shared between the ATTRIBUTE-ARGUMENT rule and the DEFAULT-PARAMETER rule, which ask the same
    // question for the same reason: an enum member read is the one non-literal constant that CLR
    // metadata admits, and it is only a constant when the member actually exists.
    static func HasSourceEnumMember(enumType: EnumTypeInfo, memberName: string): bool {
        for member in enumType.Declaration.Members {
            if string.Equals(member.Name, memberName, StringComparison.Ordinal) {
                return true
            }
        }

        return false
    }

    static func RuntimeEnumUnderlyingType(enumType: Type): Type? {
        if !enumType.IsEnum {
            baseType := enumType.BaseType
            if baseType == null || baseType.FullName != "System.Enum" {
                return null
            }
        }

        field := enumType.GetField("value__", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance)
        if field == null {
            return null
        }
        return field.FieldType
    }

    // Read the Constant row directly. Enum.Parse and Enum.IsDefined require runtime types,
    // whereas GetRawConstantValue works for a type opened in a MetadataLoadContext as well.
    static func TryGetRuntimeEnumConstant(enumType: Type, memberName: string, out value: object?): bool {
        value = null
        if !enumType.IsEnum {
            return false
        }

        field := enumType.GetField(memberName, BindingFlags.Public | BindingFlags.Static)
        if field == null || !field.IsLiteral {
            return false
        }
        value = field.GetRawConstantValue()
        return value != null
    }

    static func HasRuntimeEnumMember(enumType: Type, memberName: string): bool {
        value: object? = null
        return TryGetRuntimeEnumConstant(enumType, memberName, out value)
    }

    static func FunctionModifiersWellFormed(function: FunctionTypeInfo, parameterCount: int): bool {
        modifiers := function.ParameterModifiers
        return modifiers == null || modifiers.Count == parameterCount
    }

    static func UnqualifiedTypeName(name: string): string {
        lastDot := name.LastIndexOf(".", StringComparison.Ordinal)
        if lastDot < 0 {
            return name
        }
        return name.Substring(lastDot + 1)
    }

    static func FunctionParameterModifierAt(function: FunctionTypeInfo, parameterIndex: int): Ast.ParameterModifier {
        modifiers := function.ParameterModifiers
        if modifiers == null {
            return Ast.ParameterModifier.None
        }
        return modifiers[parameterIndex]
    }

    static func HaveSameGenericParameterIdentity(left: Type, right: Type): bool {
        if !left.IsGenericParameter || !right.IsGenericParameter || left.GenericParameterPosition != right.GenericParameterPosition {
            return false
        }
        leftMethod := left.DeclaringMethod
        rightMethod := right.DeclaringMethod
        if leftMethod != null || rightMethod != null {
            return leftMethod != null && rightMethod != null && leftMethod.Equals(rightMethod)
        }
        leftOwner := left.DeclaringType
        rightOwner := right.DeclaringType
        return leftOwner != null && rightOwner != null && HaveSameReflectionTypeIdentity(leftOwner, rightOwner)
    }

    static func IsNominalSourceType(typeInfo: TypeInfo): bool {
        return typeInfo as ClassTypeInfo != null || typeInfo as StructTypeInfo != null || typeInfo as RecordTypeInfo != null || typeInfo as SoaRecordTypeInfo != null || typeInfo as SoaRowTypeInfo != null || typeInfo as InterfaceTypeInfo != null || typeInfo as UnionTypeInfo != null || typeInfo as EnumTypeInfo != null || typeInfo as NewtypeInfo != null
    }

    static func TypeDefinitionsEqual(left: TypeInfo, right: TypeInfo): bool {
        if Object.ReferenceEquals(left, right) {
            return true
        }
        leftReflection := left as ReflectionTypeInfo
        rightReflection := right as ReflectionTypeInfo
        return leftReflection != null && rightReflection != null && HaveSameReflectionTypeIdentity(leftReflection.Type, rightReflection.Type)
    }

    static func HaveSameNonConstructedReflectionTypeIdentity(left: Type, right: Type): bool {
        if IsBuilderBound(left) || IsBuilderBound(right) {
            return false
        }
        return string.Equals(left.FullName, right.FullName, StringComparison.Ordinal) && string.Equals(left.Assembly.GetName().FullName, right.Assembly.GetName().FullName, StringComparison.Ordinal)
    }

    static func IsBuilderBound(valueType: Type): bool {
        return valueType is TypeBuilder || valueType is GenericTypeParameterBuilder || valueType.Assembly.IsDynamic || valueType.GetType().FullName == "System.Reflection.Emit.EnumBuilder"
    }
}
