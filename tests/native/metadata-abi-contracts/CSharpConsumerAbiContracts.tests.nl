namespace NSharpLang.MetadataAbiContracts.Tests

// ─── REAL C# CONSUMER ABI SUITE (ISSUE #503) ──────────────────────────────────────────────────
//
// Compiles real C# projects (`<Nullable>enable</Nullable>`, `<TreatWarningsAsErrors>true</TreatWarningsAsErrors>`)
// via `dotnet build` referencing the freshly built N# `AbiFixture.dll` via `<Reference Include="..." />`.
//
// 1. An unmodified standard .NET 10 SDK C# consumer pins #315 directly (`CS0012` missing
//    `System.Private.CoreLib`).
// 2. CoreLib-bridged C# consumers isolate every other C# ABI surface from #315 so green interop
//    contracts compile with 0 warnings / 0 errors right now, and known-debt C# consumer gaps
//    (#316, #317, #480, #447, #482) are ratcheted with exact Roslyn diagnostic codes.

test "real C# consumer compiles green interop surfaces with warnings-as-errors and ratchets #315/#316/#317/#447/#480/#482" {
    root := AbiNewTempDirectory("cs-abi")
    try {
        built := BuildRichAbiLibrary(root)

        // Shared green consumer source exercising every working interop surface.
        greenSurfaceCs :=
            "using System;\n" +
            "using System.Collections.Generic;\n" +
            "using AbiFixture;\n" +
            "namespace Consumer {\n" +
            "    public static class GreenConsumer {\n" +
            "        public static int Exercise(IPublicApi api) {\n" +
            "            var ns = new NullabilitySurface();\n" +
            "            List<string?> strList = ns.GetStrList();\n" +
            "            string? maybeStr = ns.GetNullableString();\n" +
            "            string nonNullStr = ns.GetNonNullString();\n" +
            "            int len = nonNullStr.Length + strList.Count + (maybeStr?.Length ?? 0);\n" +
            "            var vis = new VisibilitySurface();\n" +
            "            len += vis.PublicLabel.Length + api.Pong();\n" +
            "            PublicStatus ps = PublicStatus.Ready;\n" +
            "            var pt = new ExplicitPoint { X = 3, Y = 4 };\n" +
            "            var sig = new SignatureSurface();\n" +
            "            len += sig.ReadPoint(in pt);\n" +
            "            len += sig.Sum(new int[] { 1, 2, 3 });\n" +
            "            len += StringExtensions.Shout(\"hi\").Length;\n" +
            "            var mr = new MetricRecord(1, 2.5);\n" +
            "            return len + (int)ps + mr.Id;\n" +
            "        }\n" +
            "    }\n" +
            "}\n"

        // ── 1. UNMODIFIED STANDARD C# CONSUMER (#315) ────────────────────────────────────────
        // Standard `Microsoft.NET.Sdk` `net10.0` compiles against `System.Runtime`; referencing an
        // N# DLL that binds against `System.Private.CoreLib` fails with CS0012 until #315 is fixed.
        standardRun := BuildCSharpConsumer(root, "StandardNet10Consumer", built.AssemblyPath, greenSurfaceCs, false)
        AssertKnownDebt("#315", "CSharp.StandardReference.CoreLibMismatch", ClassifyCSharpOutcome(standardRun, "CS0012"), "CS0012", "ok")

        // ── 2. GREEN C# INTEROP BASELINES (BRIDGED PAST #315) ────────────────────────────────
        // All green interop surfaces must compile cleanly with `<Nullable>enable</Nullable>` and
        // `<TreatWarningsAsErrors>true</TreatWarningsAsErrors>` (0 warnings, 0 errors).
        greenRun := BuildCSharpConsumer(root, "BridgedGreenConsumer", built.AssemblyPath, greenSurfaceCs, true)
        AssertGreen("CSharp.GreenInterop.Build", ClassifyCSharpOutcome(greenRun, "NONE"), "ok")

        // Green nullability enforcement: `List<string?>` element dereference must fail with CS8602.
        greenNullCs :=
            "using System.Collections.Generic;\n" +
            "using AbiFixture;\n" +
            "namespace Consumer {\n" +
            "    public static class Probe {\n" +
            "        public static int Deref() {\n" +
            "            List<string?> s = new NullabilitySurface().GetStrList();\n" +
            "            return s[0].Length;\n" +
            "        }\n" +
            "    }\n" +
            "}\n"
        greenNullRun := BuildCSharpConsumer(root, "GreenNullabilityCs8602", built.AssemblyPath, greenNullCs, true)
        AssertGreen("CSharp.GreenNullability.ListNullableString.CS8602", ClassifyCSharpOutcome(greenNullRun, "CS8602"), "CS8602")

        // Green `[Obsolete("old")]` enforcement: referencing `SeparateFlags` must fail with CS0618
        // under `<TreatWarningsAsErrors>true</TreatWarningsAsErrors>`.
        greenObsoleteCs :=
            "using AbiFixture;\n" +
            "namespace Consumer {\n" +
            "    public static class Probe {\n" +
            "        public static SeparateFlags Use() => SeparateFlags.Read | SeparateFlags.Write;\n" +
            "    }\n" +
            "}\n"
        greenObsoleteRun := BuildCSharpConsumer(root, "GreenObsoleteCs0618", built.AssemblyPath, greenObsoleteCs, true)
        AssertGreen("CSharp.GreenObsolete.SeparateFlags.CS0618", ClassifyCSharpOutcome(greenObsoleteRun, "CS0618"), "CS0618")

        // ── 3. KNOWN-DEBT C# CONSUMER PROBES (EXACT-MATCH AUTO-SHRINK RATCHET) ───────────────

        // #316: Missing `[ParamArrayAttribute]` prevents C# `params` call syntax (`CS1501`).
        paramsCs :=
            "using AbiFixture;\n" +
            "namespace Consumer {\n" +
            "    public static class Probe {\n" +
            "        public static int Call() => new SignatureSurface().Sum(1, 2, 3);\n" +
            "    }\n" +
            "}\n"
        paramsRun := BuildCSharpConsumer(root, "DebtParams316", built.AssemblyPath, paramsCs, true)
        AssertKnownDebt("#316", "CSharp.ParamsCall", ClassifyCSharpOutcome(paramsRun, "CS1501"), "CS1501", "ok")

        // #317: Missing `[ExtensionAttribute]` prevents C# extension method syntax (`CS1061`).
        extCs :=
            "using AbiFixture;\n" +
            "namespace Consumer {\n" +
            "    public static class Probe {\n" +
            "        public static string Call() => \"hello\".Shout();\n" +
            "    }\n" +
            "}\n"
        extRun := BuildCSharpConsumer(root, "DebtExtension317", built.AssemblyPath, extCs, true)
        AssertKnownDebt("#317", "CSharp.ExtensionMethodCall", ClassifyCSharpOutcome(extRun, "CS1061"), "CS1061", "ok")

        // #480: Extra `0` flag in `Dictionary<int?, string?>` `NullableAttribute` turns `string?`
        // oblivious so Roslyn silently allows `d[1].Length` instead of failing with `CS8602`.
        dictNullCs :=
            "using System.Collections.Generic;\n" +
            "using AbiFixture;\n" +
            "namespace Consumer {\n" +
            "    public static class Probe {\n" +
            "        public static int Deref() {\n" +
            "            var d = new NullabilitySurface().GetDict();\n" +
            "            return d[1].Length;\n" +
            "        }\n" +
            "    }\n" +
            "}\n"
        dictNullRun := BuildCSharpConsumer(root, "DebtDictNull480", built.AssemblyPath, dictNullCs, true)
        AssertKnownDebt("#480", "CSharp.DictNullableValue.CS8602", ClassifyCSharpOutcome(dictNullRun, "CS8602"), "ok", "CS8602")

        // #447: `record struct MetricRecord` does not implement `IEquatable<MetricRecord>` (`CS0029`).
        eqCs :=
            "using System;\n" +
            "using AbiFixture;\n" +
            "namespace Consumer {\n" +
            "    public static class Probe {\n" +
            "        public static bool Call() {\n" +
            "            IEquatable<MetricRecord> a = new MetricRecord(1, 2.5);\n" +
            "            return a.Equals(new MetricRecord(1, 2.5));\n" +
            "        }\n" +
            "    }\n" +
            "}\n"
        eqRun := BuildCSharpConsumer(root, "DebtIEquatable447", built.AssemblyPath, eqCs, true)
        AssertKnownDebt("#447", "CSharp.RecordStruct.IEquatable", ClassifyCSharpOutcome(eqRun, "CS0029"), "CS0029", "ok")

        // #482: `private`/`internal` members and types leak as `Public`, so an external C# assembly
        // compiles against them instead of failing with `CS0122` (inaccessible due to protection level).
        visLeakCs :=
            "using AbiFixture;\n" +
            "namespace Consumer {\n" +
            "    public static class Probe {\n" +
            "        public static int Leak(IInternalApi api) {\n" +
            "            var v = new VisibilitySurface();\n" +
            "            return v.Token.Length + v.helper + (int)InternalStatus.Ok + api.Ping();\n" +
            "        }\n" +
            "    }\n" +
            "}\n"
        visLeakRun := BuildCSharpConsumer(root, "DebtVisibility482", built.AssemblyPath, visLeakCs, true)
        AssertKnownDebt("#482", "CSharp.VisibilityIsolation.CS0122", ClassifyCSharpOutcome(visLeakRun, "CS0122"), "ok", "CS0122")
    } finally {
        AbiDeleteTempDirectory(root)
    }
}
