namespace NSharpLang.Compiler

import System

class NativeImportAttributeNames {
    static func Kind(name: string): int {
        prefix := "System.Runtime.InteropServices."
        if name.StartsWith(prefix, StringComparison.Ordinal) {
            name = name.Substring(prefix.Length)
        }

        if name == "LibraryImport" || name == "LibraryImportAttribute" {
            return 1
        }
        if name == "DllImport" || name == "DllImportAttribute" {
            return 2
        }
        return 0
    }
}
