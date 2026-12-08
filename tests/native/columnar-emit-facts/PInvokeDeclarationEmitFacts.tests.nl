namespace NSharpLang.ColumnarEmitFacts.Tests

import System
import System.Runtime.InteropServices

static class PInvokeDeclarationNative {
    [LibraryImport("c", EntryPoint = "abs")]
    static func Abs(value: int = 9): int

    [Obsolete("Use Abs.")]
    [LibraryImport("nsharp-pinvoke-metadata-only", EntryPoint = "Shapes")]
    static func Shapes(out result: int, flag: bool = true, text: string = "hello", nil: string? = null): int
}

test "PInvoke integer optional parameter preserves metadata and executes through libc" {
    method := typeof(PInvokeDeclarationNative).GetMethod("Abs")
    if method == null {
        throw new InvalidOperationException("Native method metadata missing.")
    }
    parameters := method.GetParameters()
    assert parameters.Length == 1
    valueParameter := parameters[0]
    assert valueParameter.get_Name() == "value"
    assert valueParameter.get_Position() == 0
    assert valueParameter.get_IsOptional()
    assert valueParameter.get_HasDefaultValue()
    assert Convert.ToInt32(valueParameter.get_RawDefaultValue()) == 9
    assert Convert.ToInt32(method.get_Attributes()) == 8342
    assert Convert.ToInt32(method.GetMethodImplementationFlags()) == 128
    assert method.GetMethodBody() == null
    // libc is the executable witness on Unix; the metadata assertions above are platform-independent.
    if !OperatingSystem.IsWindows() {
        assert PInvokeDeclarationNative.Abs(-9) == 9
    }
}

test "PInvoke out and bool string null defaults preserve parameter rows" {
    method := typeof(PInvokeDeclarationNative).GetMethod("Shapes")
    if method == null {
        throw new InvalidOperationException("Native method metadata missing.")
    }
    parameters := method.GetParameters()
    assert parameters.Length == 4
    outParameter := parameters[0]
    boolParameter := parameters[1]
    textParameter := parameters[2]
    nullParameter := parameters[3]
    assert outParameter.get_IsOut()
    assert !outParameter.get_IsOptional()
    assert !outParameter.get_HasDefaultValue()
    assert Convert.ToInt32(outParameter.get_Attributes()) == 2
    assert boolParameter.get_IsOptional()
    assert Convert.ToInt32(boolParameter.get_Attributes()) == 4112
    assert Convert.ToBoolean(boolParameter.get_RawDefaultValue())
    assert Convert.ToString(textParameter.get_RawDefaultValue()) == "hello"
    assert nullParameter.get_HasDefaultValue()
    assert nullParameter.get_RawDefaultValue() == null
}

struct DefaultNativeLayout {
    Left: int
    Right: int
}

[StructLayout(LayoutKind.Auto)]
struct ExplicitAutoNativeLayout {
    Left: int
    Right: int
}

test "structs default to sequential layout and explicit layout still overrides" {
    assert typeof(DefaultNativeLayout).IsLayoutSequential
    assert Marshal.SizeOf<DefaultNativeLayout>() == 8
    assert typeof(ExplicitAutoNativeLayout).IsAutoLayout
}

test "a native method retains ordinary custom attributes" {
    method := must typeof(PInvokeDeclarationNative).GetMethod("Shapes")
    found := method.GetCustomAttributes(typeof(ObsoleteAttribute), false)
    assert found.Length == 1
    obsolete := must (found[0] as ObsoleteAttribute)
    assert obsolete.Message == "Use Abs."
}

static class NativeImportOptions {
    [System.Runtime.InteropServices.DllImportAttribute("c", SetLastError = true, CharSet = CharSet.Unicode, CallingConvention = CallingConvention.StdCall, EntryPoint = "abs", ExactSpelling = true)]
    [Obsolete("metadata probe")]
    static func WindowsOptions(value: int): int

    [LibraryImport("c", StringMarshalling = StringMarshalling.Utf16, EntryPoint = "strlen", SetLastError = true)]
    static func Utf16Length(value: string): UIntPtr

    [LibraryImport("nsharp-pinvoke-metadata-only", EntryPoint = System.Net.Mime.MediaTypeNames.Text.Plain)]
    static func ConstantEntryPoint(): int
}

[LibraryImportAttribute("c", EntryPoint = "abs", SetLastError = true)]
static func TopLevelNativeAbs(value: int): int

test "DllImport flags and stacked attributes survive emitted metadata" {
    method := must typeof(NativeImportOptions).GetMethod("WindowsOptions")
    importData := method.GetCustomAttribute(typeof(DllImportAttribute), false) as DllImportAttribute
    assert importData.EntryPoint == "abs"
    assert importData.SetLastError
    assert importData.CharSet == CharSet.Unicode
    assert importData.CallingConvention == CallingConvention.StdCall
    assert importData.ExactSpelling
    assert method.GetCustomAttributes(typeof(ObsoleteAttribute), false).Length == 1
}

test "LibraryImport maps UTF16 and SetLastError to the CLR import" {
    method := must typeof(NativeImportOptions).GetMethod("Utf16Length")
    importData := method.GetCustomAttribute(typeof(DllImportAttribute), false) as DllImportAttribute
    assert importData.CharSet == CharSet.Unicode
    assert importData.SetLastError
}

test "LibraryImport preserves a referenced string constant as its entry point" {
    method := must typeof(NativeImportOptions).GetMethod("ConstantEntryPoint")
    importData := method.GetCustomAttribute(typeof(DllImportAttribute), false) as DllImportAttribute
    assert importData.EntryPoint == "text/plain"
}

test "a top-level LibraryImport is callable on Unix" {
    if !OperatingSystem.IsWindows() {
        assert TopLevelNativeAbs(-19) == 19
    }
}

static class NativeUtf8Import {
    [LibraryImport("c", StringMarshalling = StringMarshalling.Utf8, EntryPoint = "strlen")]
    static func Count(value: string): UIntPtr
}

test "UTF8 string marshalling records the explicit native string type" {
    method := must typeof(NativeUtf8Import).GetMethod("Count")
    parameter := method.GetParameters()[0]
    marshalAs := parameter.GetCustomAttribute(typeof(MarshalAsAttribute), false) as MarshalAsAttribute
    assert marshalAs.Value == UnmanagedType.LPUTF8Str
    if !OperatingSystem.IsWindows() {
        assert NativeUtf8Import.Count("é").ToUInt64() == 2UL
    }
}
