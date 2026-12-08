namespace NSharpLang.Compiler.Columnar

import System
import System.Collections.Generic
import System.Reflection
import System.Reflection.Emit
import System.Runtime.InteropServices
import NSharpLang.Compiler

// Reflection.Emit translates the DllImport pseudo-attribute into an ImplMap row. Use that API
// because DefinePInvokeMethod only exposes the calling convention and character-set flags.
class ColumnarNativeMethodEmitter {
    static func TryDefine(owner: TypeBuilder, row: ColumnarPInvokeDeclaration, returnType: Type, parameterTypes: Type[], attributes: ColumnarSourceAttributeInput[]?, resolution: ColumnarSemanticTypeResolution, out method: MethodBuilder, out utf8Strings: bool): bool {
        method = null
        utf8Strings = false
        if attributes == null {
            return false
        }

        for attribute in attributes {
            kind := NativeImportAttributeNames.Kind(attribute.Name)
            if kind == 0 {
                continue
            }

            plan: ColumnarSourceAttributePlan = null
            if kind == 2 {
                if !ColumnarSourceAttributeBinder.TryPlan(attribute, resolution, out plan) {
                    return false
                }
            } else if !TryPlanLibraryImport(attribute, row, resolution, out plan, out utf8Strings) {
                return false
            }

            methodAttributes := (MethodAttributes)row.MethodAttributes
            callingConvention := (CallingConventions)row.ManagedCallingConvention
            builder := owner.DefineMethod(row.MethodName, methodAttributes, callingConvention, returnType, parameterTypes)
            builder.SetImplementationFlags((MethodImplAttributes)row.ImplementationFlagsMask)
            builder.SetCustomAttribute(plan.Constructor, plan.Blob)
            method = builder
            return true
        }

        return false
    }

    static func TryPlanLibraryImport(attribute: ColumnarSourceAttributeInput, row: ColumnarPInvokeDeclaration, resolution: ColumnarSemanticTypeResolution, out plan: ColumnarSourceAttributePlan, out utf8Strings: bool): bool {
        plan = null
        utf8Strings = false
        argumentTypes := new Type[](1)
        argumentTypes[0] = typeof(string)
        ctor := typeof(DllImportAttribute).GetConstructor(argumentTypes)
        if ctor == null {
            return false
        }

        writer := new ColumnarAttributeBlobWriter(resolution)
        charset := row.CharacterSet
        entryPoint := new ColumnarAttributeArgumentNode(ColumnarAttributeArgumentKind.StringLiteral, row.EntryPointName)
        named := new List<ColumnarAttributeNamedArgument>()
        for argument in attribute.ArgumentSyntax {
            if argument.Name == "EntryPoint" && !argument.IsConstructorNamed {
                entryPoint = argument.Value
            } else if argument.Name == "SetLastError" && !argument.IsConstructorNamed {
                named.Add(new ColumnarAttributeNamedArgument("SetLastError", typeof(bool), true, argument.Value))
            } else if argument.Name == "StringMarshalling" && !argument.IsConstructorNamed {
                bits := 0L
                if !writer.TryEvaluateInteger(argument.Value, out bits) {
                    return false
                }
                if bits == (long)StringMarshalling.Utf16 {
                    charset = (int)CharSet.Unicode
                } else if bits == (long)StringMarshalling.Utf8 {
                    utf8Strings = true
                } else {
                    return false
                }
            } else if argument.Name != null && !argument.IsConstructorNamed {
                return false
            }
        }

        named.Add(new ColumnarAttributeNamedArgument("EntryPoint", typeof(string), true, entryPoint))
        named.Add(NumericOption("CallingConvention", typeof(CallingConvention), row.UnmanagedCallingConvention))
        named.Add(NumericOption("CharSet", typeof(CharSet), charset))
        positional := new List<ColumnarAttributeArgumentNode>()
        positional.Add(new ColumnarAttributeArgumentNode(ColumnarAttributeArgumentKind.StringLiteral, row.LibraryName))
        blob := Array.Empty<byte>()
        if !writer.TryWriteBlob(positional, argumentTypes, named, out blob) {
            return false
        }

        plan = new ColumnarSourceAttributePlan(ctor, blob)
        return true
    }

    static func IsStringPosition(candidate: Type?): bool {
        if candidate == null {
            return false
        }
        if candidate.IsByRef {
            candidate = candidate.GetElementType()
        }
        return candidate != null && candidate.FullName == "System.String"
    }

    static func ApplyUtf8StringMarshalling(parameter: ParameterBuilder) {
        ctor := must typeof(MarshalAsAttribute).GetConstructor([typeof(UnmanagedType)])
        parameter.SetCustomAttribute(ctor, ColumnarAttributeBlobs.OneInt32((int)UnmanagedType.LPUTF8Str))
    }

    static func NumericOption(name: string, enumType: Type, value: int): ColumnarAttributeNamedArgument {
        node := new ColumnarAttributeArgumentNode(ColumnarAttributeArgumentKind.MetadataConstant, "")
        node.ConstantType = enumType
        node.ConstantValue = value
        return new ColumnarAttributeNamedArgument(name, enumType, true, node)
    }
}
