namespace NSharpLang.Compiler

import System
import System.Collections.Generic
import System.Reflection
import NSharpLang.Compiler.Ast
import NSharpLang.Compiler.Columnar


// WHAT A `[LibraryImport]` SIGNATURE MAY SPELL, AND WHY THE ANSWER IS NARROWER THAN THE LANGUAGE'S.
//
// A native import is not a method the compiler emits a body for. It is a P/Invoke stub, and the CLR's
// INTEROP MARSHALLER — not the emitter, not the analyzer — decides at the first CALL whether the
// signature it was handed can be marshalled at all. When it cannot, the marshaller raises
// `System.Runtime.InteropServices.MarshalDirectiveException` and the process aborts, at the call
// site, before the native library is even looked for. Nothing in a build says a word about it.
//
// CLR signatures cannot contain generic types, including tuples, delegates with type arguments and
// Nullable<T>. The written shape identifies some cases immediately. Resolved types establish what
// aliases, nullable positions and fields of a declared value type actually contribute to the ABI.
class NativeImportSignatureFacts {

    // `[LibraryImport]`, `[LibraryImportAttribute]` and the fully-qualified spellings are one
    // attribute, exactly as everywhere else in the analyzer. `DllImport` is admitted by the same
    // door: it is the same P/Invoke stub with an older spelling and the same marshaller.
    static func IsNativeImportAttribute(attribute: AttributeNode): bool {
        return NativeImportAttributeNames.Kind(attribute.Name) != 0
    }

    static func HasNativeImportAttribute(attributes: List<AttributeNode>?): bool {
        if attributes == null {
            return false
        }

        for attribute in attributes {
            if IsNativeImportAttribute(attribute) {
                return true
            }
        }

        return false
    }

    static func IsMarshalableType(typeRef: TypeReference?): bool {
        return DescribeRefusal(typeRef) == null
    }

    // The clause that names WHAT the marshaller refuses about this written type, or null when the
    // spelling settles nothing against it. A `void` return (a null reference) is marshalable.
    static func DescribeRefusal(typeRef: TypeReference?): string? {
        if typeRef == null {
            return null
        }

        byRef := typeRef as ByRefTypeReference
        if byRef != null {
            return DescribeRefusal(byRef.InnerType)
        }
        array := typeRef as ArrayTypeReference
        if array != null {
            return DescribeRefusal(array.ElementType)
        }
        nullable := typeRef as NullableTypeReference
        if nullable != null {
            return DescribeRefusal(nullable.InnerType)
        }

        function := typeRef as FunctionTypeReference
        if function != null {
            simpleReturn := function.ReturnType as SimpleTypeReference
            if function.ParameterTypes.Count > 0 || simpleReturn == null || simpleReturn.Name != "void" {
                return "'" + TypeReferenceFacts.GetDisplayName(typeRef) + "' requires a generic delegate, which the CLR's interop marshaller refuses in a native-import signature"
            }
        }
        if typeRef is UnionTypeReference {
            return "'" + TypeReferenceFacts.GetDisplayName(typeRef) + "' is a union and has no native import representation"
        }

        generic := typeRef as GenericTypeReference
        if generic != null {
            return "'" + TypeReferenceFacts.GetDisplayName(typeRef) + "' is a generic type, and the CLR's interop marshaller refuses generic types in a native-import signature"
        }

        tuple := typeRef as TupleTypeReference
        if tuple != null {
            return "'" + TypeReferenceFacts.GetDisplayName(typeRef) + "' is a tuple, which is the generic type 'ValueTuple' in metadata, and the CLR's interop marshaller refuses generic types in a native-import signature"
        }

        return null
    }

    static func DescribeResolvedRefusal(candidate: TypeInfo, declarations: AnalyzerDeclarationContext, visited: HashSet<object>, isField: bool = false): string? {
        resolved := declarations.ResolveDeclaredAlias(candidate)
        if BuiltInTypes.IsUnknown(resolved) {
            return null
        }

        nullable := resolved as NullableTypeInfo
        if nullable != null {
            inner := declarations.ResolveDeclaredAlias(nullable.InnerType)
            if !BuiltInTypes.IsUnknown(inner) && !AnalyzerConversionFacts.IsReferenceType(inner) {
                return "'" + DisplayType(resolved) + "' is Nullable<T>, which the CLR's interop marshaller refuses in a native-import signature"
            }
            return DescribeResolvedRefusal(inner, declarations, visited, isField)
        }
        byRef := resolved as ByRefTypeInfo
        if byRef != null {
            return DescribeResolvedRefusal(byRef.InnerType, declarations, visited, isField)
        }
        array := resolved as ArrayTypeInfo
        if array != null {
            return DescribeResolvedRefusal(array.ElementType, declarations, visited, isField)
        }
        oblivious := resolved as ObliviousTypeInfo
        if oblivious != null {
            return DescribeResolvedRefusal(oblivious.InnerType, declarations, visited, isField)
        }
        function := resolved as FunctionTypeInfo
        if function != null {
            parameters := function.ParameterTypes
            returnType := function.ReturnType
            if (parameters != null && parameters.Count > 0) || (returnType != null && !BuiltInTypes.Is(returnType, BuiltInTypes.Void)) {
                return "'" + DisplayType(resolved) + "' requires a generic delegate, which the marshaller refuses"
            }
        }
        if resolved is GenericTypeInfo || resolved is TupleTypeInfo {
            return "'" + DisplayType(resolved) + "' has a generic CLR representation, which the marshaller refuses"
        }
        if resolved is UnionTypeInfo {
            return "'" + DisplayType(resolved) + "' is a union and has no native import representation"
        }
        if isField && BuiltInTypes.Is(resolved, BuiltInTypes.Object) {
            return "'object' has no portable native field representation"
        }
        reflected := resolved as ReflectionTypeInfo
        if reflected != null {
            return DescribeReflectedRefusal(reflected.Type, visited, isField)
        }

        recordType := resolved as RecordTypeInfo
        if !(resolved is StructTypeInfo) && (recordType == null || !recordType.IsStruct) {
            return null
        }
        if !visited.Add(resolved) {
            return null
        }

        shape := new AnalyzerSourceMemberShape()
        if declarations.TryGetSourceMemberShape(resolved, null, out shape) {
            for member in shape.DeclaredMembers {
                written := member.Type
                if member.IsStatic || written == null || (member.Kind != DeclaredMemberKind.Field && !member.IsAutoProperty) {
                    continue
                }
                refusal := DescribeSourceFieldRefusal(resolved, member.Name, written, declarations, visited)
                if refusal != null {
                    return refusal
                }
            }
            for parameter in shape.PrimaryParameters {
                refusal := DescribeSourceFieldRefusal(resolved, parameter.Name, parameter.Type, declarations, visited)
                if refusal != null {
                    return refusal
                }
            }
        }
        return null
    }

    static func DescribeSourceFieldRefusal(owner: TypeInfo, fieldName: string, written: TypeReference, declarations: AnalyzerDeclarationContext, visited: HashSet<object>): string? {
        refusal := DescribeRefusal(written)
        if refusal == null {
            fieldType: TypeInfo = BuiltInTypes.Unknown
            if declarations.TryResolveTypeForOwner(written, owner, null, out fieldType) {
                refusal = DescribeResolvedRefusal(fieldType, declarations, visited, true)
            }
        }
        return DescribeField(owner, fieldName, refusal)
    }

    static func DescribeReflectedRefusal(candidate: Type, visited: HashSet<object>, isField: bool): string? {
        if candidate.IsArray || candidate.IsByRef {
            element := candidate.GetElementType()
            if element != null {
                return DescribeReflectedRefusal(element, visited, isField)
            }
        }
        if candidate.IsGenericType || candidate.IsGenericParameter {
            return "'" + candidate.ToString() + "' is a generic CLR type, which the marshaller refuses"
        }
        if RuntimeTypeShapeFacts.IsByRefLike(candidate) {
            return "'" + candidate.ToString() + "' is a byref-like CLR type, which the marshaller refuses"
        }
        if isField && candidate.FullName == "System.Object" {
            return "'object' has no portable native field representation"
        }
        if !candidate.IsValueType || candidate.IsEnum || candidate.IsPrimitive || !visited.Add(candidate) {
            return null
        }
        for field in candidate.GetFields(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance) {
            refusal := DescribeReflectedRefusal(field.FieldType, visited, true)
            if refusal != null {
                return "field '" + candidate.ToString() + "." + field.Name + "' cannot be marshalled because " + refusal
            }
        }
        return null
    }

    static func DisplayType(candidate: TypeInfo): string {
        known := candidate as object
        return known.ToString() ?? ""
    }

    static func DescribeField(owner: TypeInfo, fieldName: string, refusal: string?): string? {
        if refusal == null {
            return null
        }
        return "field '" + DisplayType(owner) + "." + fieldName + "' cannot be marshalled because " + refusal
    }

    // The repair, and it is written for the type the author actually wrote. A span's repair is its
    // own element array, which marshals as a pinned pointer with no wrapper; everything else is told
    // the family of types the marshaller does accept.
    static func DescribeRepair(typeRef: TypeReference): string {
        generic := typeRef as GenericTypeReference
        if generic != null && generic.TypeArguments.Count == 1 {
            if generic.Name == "Span" || generic.Name == "ReadOnlySpan" {
                elementName := TypeReferenceFacts.GetDisplayName(generic.TypeArguments[0])
                return "Declare it as '" + elementName + "[]' — an array marshals as a pinned pointer. Spans are not marshalled on this emit path: N# emits the P/Invoke directly, with no source-generated pinning wrapper."
            }
        }

        return "Use a non-generic type the marshaller accepts — a primitive, an enum, a struct of blittable fields, an array of those, 'string', or 'nint' for a raw pointer."
    }
}
