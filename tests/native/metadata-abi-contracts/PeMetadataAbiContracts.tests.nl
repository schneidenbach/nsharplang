namespace NSharpLang.MetadataAbiContracts.Tests

import System
import System.IO

// ─── RAW PE METADATA & COLLECTIBLE-ALC NULLABILITY CONTRACTS (ISSUE #503) ─────────────────────
//
// Builds the Rich N# Library Fixture via `dotnet <Cli.dll> build` into a disposable temp
// directory (cleaned up in `finally`), inspects its raw PE tables with `PEReader`/`MetadataReader`
// AND loads it in a collectible `AssemblyLoadContext` to inspect `NullabilityInfoContext` and
// reflection metadata. Every check uses a strict exact-match auto-shrink ratchet: green baselines
// fail immediately on regression, and known-debt rows cite `#NNN` and FAIL the moment they start
// producing the ideal answer so debt shrinks cleanly.

test "PE metadata and collectible-ALC NullabilityInfoContext enforce ABI contracts and ratchet known debt" {
    root := AbiNewTempDirectory("pe-abi")
    try {
        built := BuildRichAbiLibrary(root)
        pe := PeInspectAssembly(built.AssemblyPath)
        refl := CollectibleReflectionInspector.Inspect(built.AssemblyPath)

        // Collectible ALC hygiene: the inspector must never pin emitted assemblies in Default ALC.
        AssertGreen("CollectibleALC.IsCollectible", refl.WasCollectibleContext.ToString(), "True")

        // ── 1. NULLABILITY METADATA (PE NullableAttribute + NullabilityInfoContext) ──────────
        nullType := pe.RequireType("AbiFixture.NullabilitySurface")

        getStrList := must nullType.FindMethod("GetStrList")
        AssertGreen("Nullability.GetStrList.PE", getStrList.ReturnNullableFlags(), "[1, 2]")
        AssertGreen("Nullability.GetStrList.NIC", refl.ReturnState("GetStrList"), "!<?>")

        getNullableStr := must nullType.FindMethod("GetNullableString")
        AssertGreen("Nullability.GetNullableString.PE", getNullableStr.ReturnNullableFlags(), "[2]")
        AssertGreen("Nullability.GetNullableString.NIC", refl.ReturnState("GetNullableString"), "?")

        getNonNullStr := must nullType.FindMethod("GetNonNullString")
        AssertGreen("Nullability.GetNonNullString.PE", getNonNullStr.ReturnNullableFlags(), "[1]")
        AssertGreen("Nullability.GetNonNullString.NIC", refl.ReturnState("GetNonNullString"), "!")

        // #480: Nullable<T> value types do not consume a NullableAttribute flag slot in ECMA-335 /
        // Roslyn; emitting `0` for `int?` shifts `Dictionary<int?, string?>`'s value flag to oblivious.
        getDict := must nullType.FindMethod("GetDict")
        AssertKnownDebt("#480", "Nullability.GetDict.PE", getDict.ReturnNullableFlags(), "[1, 0, 2]", "[1, 2]")
        AssertKnownDebt("#480", "Nullability.GetDict.NIC", refl.ReturnState("GetDict"), "!<?,oblivious>", "!<?,?>")

        getList := must nullType.FindMethod("GetList")
        AssertKnownDebt("#480", "Nullability.GetList.PE", getList.ReturnNullableFlags(), "[1, 0]", "[1]")
        AssertGreen("Nullability.GetList.NIC", refl.ReturnState("GetList"), "!<?>")

        // ── 2. VISIBILITY METADATA (MethodAttributes / TypeAttributes) ───────────────────────
        visType := pe.RequireType("AbiFixture.VisibilitySurface")

        getPublicLabel := must visType.FindMethod("get_PublicLabel")
        AssertGreen("Visibility.PublicLabel", getPublicLabel.VisibilityName(), "Public")
        AssertGreen("Visibility.IPublicApi", pe.RequireType("AbiFixture.IPublicApi").VisibilityName(), "Public")
        AssertGreen("Visibility.PublicStatus", pe.RequireType("AbiFixture.PublicStatus").VisibilityName(), "Public")

        // #482: Explicit `private`/`internal` modifiers on properties and top-level interfaces/enums
        // currently emit as `Public` in PE metadata.
        getToken := must visType.FindMethod("get_Token")
        AssertKnownDebt("#482", "Visibility.get_Token", getToken.VisibilityName(), "Public", "Private")

        getHelper := must visType.FindMethod("get_helper")
        AssertKnownDebt("#482", "Visibility.get_helper", getHelper.VisibilityName(), "Public", "Assembly")

        AssertKnownDebt("#482", "Visibility.IInternalApi", pe.RequireType("AbiFixture.IInternalApi").VisibilityName(), "Public", "NotPublic")
        AssertKnownDebt("#482", "Visibility.InternalStatus", pe.RequireType("AbiFixture.InternalStatus").VisibilityName(), "Public", "NotPublic")

        // ── 3. STRUCT LAYOUT (TypeAttributes.LayoutMask) ─────────────────────────────────────
        AssertGreen("StructLayout.ExplicitPoint", pe.RequireType("AbiFixture.ExplicitPoint").LayoutName(), "SequentialLayout")
        // #382: Plain N# structs emit AutoLayout instead of SequentialLayout (ECMA-335 / C# default).
        AssertKnownDebt("#382", "StructLayout.BlittablePoint", pe.RequireType("AbiFixture.BlittablePoint").LayoutName(), "AutoLayout", "SequentialLayout")

        // ── 4. ATTRIBUTES & P/INVOKE ─────────────────────────────────────────────────────────
        sepFlags := pe.RequireType("AbiFixture.SeparateFlags")
        AssertGreen("Attributes.SeparateFlags.Flags", sepFlags.HasAttribute("System.FlagsAttribute").ToString(), "True")
        AssertGreen("Attributes.SeparateFlags.Obsolete", sepFlags.HasAttribute("System.ObsoleteAttribute").ToString(), "True")

        // #480: Boxed float literal `1.5f` passed to an `object` attribute parameter is encoded as
        // `ELEMENT_TYPE_R8` (`System.Double`) instead of `ELEMENT_TYPE_R4` (`System.Single`).
        carrier := pe.RequireType("AbiFixture.BoxedFloatCarrier")
        payloadAttr := must carrier.FindAttribute("AbiFixture.PayloadAttribute")
        AssertKnownDebt("#480", "Attributes.BoxedFloat.PETag", PeDecodeBoxedObjectArgTag(payloadAttr.BlobBytes), "ELEMENT_TYPE_R8", "ELEMENT_TYPE_R4")
        AssertKnownDebt("#480", "Attributes.BoxedFloat.RuntimeType", refl.BoxedFloatRuntimeArgType, "System.Double", "System.Single")

        // Green baseline: `[LibraryImport("c", EntryPoint = "abs")]` without `[SuppressGCTransition]`.
        nativeType := pe.RequireType("AbiFixture.NativeImports")
        plainAbs := must nativeType.FindMethod("PlainAbs")
        AssertGreen("PInvoke.PlainAbs.Metadata", "pinvoke=" + plainAbs.IsPinvokeImpl.ToString() + ",module=" + plainAbs.PinvokeModule + ",entry=" + plainAbs.PinvokeEntryPoint, "pinvoke=True,module=c,entry=abs")

        // ── 5. SIGNATURES (params, in, extension, record struct IEquatable<T>) ───────────────
        sigType := pe.RequireType("AbiFixture.SignatureSurface")

        // Green baseline: `in` parameter carries `[IsReadOnlyAttribute]`.
        readPoint := must sigType.FindMethod("ReadPoint")
        readPointParam := must readPoint.ParameterAt(1)
        AssertGreen("Signature.InParam.IsReadOnly", readPointParam.HasAttribute("System.Runtime.CompilerServices.IsReadOnlyAttribute").ToString(), "True")

        // #316: `params` parameter is missing `[ParamArrayAttribute]`.
        sumMethod := must sigType.FindMethod("Sum")
        sumParam := must sumMethod.ParameterAt(1)
        AssertKnownDebt("#316", "Signature.Params.ParamArrayAttribute", sumParam.HasAttribute("System.ParamArrayAttribute").ToString(), "False", "True")

        // #317: Extension method is missing `[ExtensionAttribute]` on assembly, static class, and method.
        extType := pe.RequireType("AbiFixture.StringExtensions")
        shoutMethod := must extType.FindMethod("Shout")
        extState :=
            "asm=" + pe.HasAssemblyAttribute("System.Runtime.CompilerServices.ExtensionAttribute").ToString() +
            ",type=" + extType.HasAttribute("System.Runtime.CompilerServices.ExtensionAttribute").ToString() +
            ",method=" + shoutMethod.HasAttribute("System.Runtime.CompilerServices.ExtensionAttribute").ToString()
        AssertKnownDebt("#317", "Signature.Extension.ExtensionAttribute", extState, "asm=False,type=False,method=False", "asm=True,type=True,method=True")

        // #447: `record struct` does not emit `IEquatable<T>` interface implementation.
        metricType := pe.RequireType("AbiFixture.MetricRecord")
        AssertKnownDebt("#447", "Signature.RecordStruct.PE.IEquatable", metricType.HasInterfaceContaining("System.IEquatable`1").ToString(), "False", "True")
        AssertKnownDebt("#447", "Signature.RecordStruct.Reflection.IEquatable", refl.MetricRecordImplementsIEquatable.ToString(), "False", "True")

        // ── 6. ASSEMBLY REFERENCE TABLE (#315) ───────────────────────────────────────────────
        asmRefState :=
            "System.Runtime=" + pe.HasAssemblyReference("System.Runtime").ToString() +
            ",System.Private.CoreLib=" + pe.HasAssemblyReference("System.Private.CoreLib").ToString()
        AssertKnownDebt("#315", "AssemblyRefs.CoreLibVsRuntime", asmRefState, "System.Runtime=False,System.Private.CoreLib=True", "System.Runtime=True,System.Private.CoreLib=False")
    } finally {
        AbiDeleteTempDirectory(root)
    }
}

test "compile-blocked ABI attribute surfaces ratchet comma-separated attributes (#482) and SuppressGCTransition (#492)" {
    root := AbiNewTempDirectory("pe-probes")
    try {
        // #482: Comma-separated `[Flags, Obsolete("old")]` currently fails parsing with NL102.
        // As soon as parsing succeeds, this probe immediately inspects emitted PE metadata and
        // triggers auto-shrink once both attributes are present.
        commaSource :=
            "namespace CommaAttrProbe\n\n" +
            "import System\n\n" +
            "[Flags, Obsolete(\"old\")]\n" +
            "public enum LegacyFlags {\n" +
            "    None = 0,\n" +
            "    Read = 1,\n" +
            "    Write = 2\n" +
            "}\n"
        commaRun := BuildNSharpLibrary(root, "CommaAttrProbe", commaSource)
        commaState := ""
        if commaRun.ExitCode == 0 {
            commaDll := AbiFindBuiltDll(Path.Combine(root, "CommaAttrProbe"), "CommaAttrProbe")
            commaPe := PeInspectAssembly(commaDll)
            legacy := commaPe.RequireType("CommaAttrProbe.LegacyFlags")
            commaState = "compiled:Flags=" + legacy.HasAttribute("System.FlagsAttribute").ToString() + ",Obsolete=" + legacy.HasAttribute("System.ObsoleteAttribute").ToString()
        } else if commaRun.CombinedOutput().Contains("NL102", StringComparison.Ordinal) {
            commaState = "parse-error:NL102"
        } else {
            commaState = "failed:exit=" + commaRun.ExitCode.ToString()
        }
        AssertKnownDebt("#482", "Attributes.CommaSeparated.FlagsObsolete", commaState, "parse-error:NL102", "compiled:Flags=True,Obsolete=True")

        // #492: `[LibraryImport("c")]` combined with `[SuppressGCTransition]` currently declines
        // in columnar lowering (`NL103` at `parse.struct`). As soon as it compiles, this probe
        // verifies both P/Invoke metadata and `SuppressGCTransitionAttribute` in the emitted PE.
        suppressSource :=
            "namespace SuppressGcProbe\n\n" +
            "import System.Runtime.InteropServices\n\n" +
            "static class NativeFast {\n" +
            "    [LibraryImport(\"c\", EntryPoint = \"abs\")]\n" +
            "    [SuppressGCTransition]\n" +
            "    static func FastAbs(value: int): int\n" +
            "}\n"
        suppressRun := BuildNSharpLibrary(root, "SuppressGcProbe", suppressSource)
        suppressState := ""
        if suppressRun.ExitCode == 0 {
            suppressDll := AbiFindBuiltDll(Path.Combine(root, "SuppressGcProbe"), "SuppressGcProbe")
            suppressPe := PeInspectAssembly(suppressDll)
            fastType := suppressPe.RequireType("SuppressGcProbe.NativeFast")
            fastAbs := must fastType.FindMethod("FastAbs")
            suppressState = "compiled:Pinvoke=" + fastAbs.IsPinvokeImpl.ToString() + ",SuppressGCTransition=" + fastAbs.HasAttribute("System.Runtime.InteropServices.SuppressGCTransitionAttribute").ToString()
        } else if suppressRun.CombinedOutput().Contains("NL103", StringComparison.Ordinal) {
            suppressState = "columnar-decline:NL103"
        } else {
            suppressState = "failed:exit=" + suppressRun.ExitCode.ToString()
        }
        AssertKnownDebt("#492", "PInvoke.SuppressGCTransition", suppressState, "columnar-decline:NL103", "compiled:Pinvoke=True,SuppressGCTransition=True")
    } finally {
        AbiDeleteTempDirectory(root)
    }
}
