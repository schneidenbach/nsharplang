namespace NSharpLang.Compiler.Columnar

import System
import System.Reflection
import System.Reflection.Emit
import System.Runtime.CompilerServices

class ColumnarExtensionMetadata {
    static func HasExtensions(program: ColumnarProgramInput): bool {
        for function in program.Functions {
            if function.IsExtensionMethod {
                return true
            }
        }
        for declaration in program.Structs {
            if HasExtensionMembers(declaration) {
                return true
            }
        }
        return false
    }

    static func HasExtensionMembers(declaration: ColumnarStructInput): bool {
        for method in declaration.Methods {
            if method.IsStatic && method.IsExtensionMethod {
                return true
            }
        }
        return false
    }

    static func AttributeConstructor(): ConstructorInfo {
        return must typeof(ExtensionAttribute).GetConstructor(Type.EmptyTypes)
    }

    static func ApplyToAssembly(assembly: PersistedAssemblyBuilder) {
        assembly.SetCustomAttribute(AttributeConstructor(), ColumnarAttributeBlobs.NoArgument())
    }

    static func ApplyToType(owner: TypeBuilder) {
        owner.SetCustomAttribute(AttributeConstructor(), ColumnarAttributeBlobs.NoArgument())
    }

    static func ApplyToMethod(method: MethodBuilder) {
        method.SetCustomAttribute(AttributeConstructor(), ColumnarAttributeBlobs.NoArgument())
    }
}
