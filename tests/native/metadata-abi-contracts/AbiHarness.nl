namespace NSharpLang.MetadataAbiContracts.Tests

import System
import System.Diagnostics
import System.IO
import System.Text

// ─── PROCESS & FIXTURE HARNESS ────────────────────────────────────────────────────────────────
//
// Runs `dotnet <Cli.dll> build` and `dotnet build` as isolated child processes with
// `NLC_NO_DAEMON=1` set strictly on the child `ProcessStartInfo` (never mutating process-global
// environment, working directory, or console streams). Every temp directory lives under
// `Path.GetTempPath()` and is deleted in the caller's `finally` block.

class AbiProcessRun {
    ExitCode: int
    Stdout: string
    Stderr: string

    constructor(exitCode: int, stdout: string, stderr: string) {
        ExitCode = exitCode
        Stdout = stdout
        Stderr = stderr
    }

    func CombinedOutput(): string {
        if Stderr.Length == 0 {
            return Stdout
        }
        if Stdout.Length == 0 {
            return Stderr
        }
        return Stdout + "\n" + Stderr
    }
}

class BuiltAbiLibrary {
    RootDirectory: string
    ProjectDirectory: string
    AssemblyPath: string
    BuildRun: AbiProcessRun

    constructor(rootDirectory: string, projectDirectory: string, assemblyPath: string, buildRun: AbiProcessRun) {
        RootDirectory = rootDirectory
        ProjectDirectory = projectDirectory
        AssemblyPath = assemblyPath
        BuildRun = buildRun
    }
}

func AbiRunProcess(fileName: string, arguments: string, workingDirectory: string, timeoutMilliseconds: int): AbiProcessRun {
    startInfo := new ProcessStartInfo { FileName: fileName, Arguments: arguments }
    startInfo.WorkingDirectory = workingDirectory
    startInfo.RedirectStandardOutput = true
    startInfo.RedirectStandardError = true
    startInfo.UseShellExecute = false
    startInfo.Environment["NLC_NO_DAEMON"] = "1"
    startInfo.Environment["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
    startInfo.Environment["DOTNET_NOLOGO"] = "1"

    process := new Process { StartInfo: startInfo }
    process.Start()
    stdoutTask := process.StandardOutput.ReadToEndAsync()
    stderrTask := process.StandardError.ReadToEndAsync()
    if !process.WaitForExit(timeoutMilliseconds) {
        process.Kill(true)
        process.WaitForExit()
        process.Dispose()
        throw new TimeoutException("Process '" + fileName + " " + arguments + "' did not complete within " + timeoutMilliseconds.ToString() + " ms.")
    }

    stdout := stdoutTask.Result
    stderr := stderrTask.Result
    exitCode := process.ExitCode
    process.Dispose()
    return new AbiProcessRun(exitCode, stdout, stderr)
}

func AbiRepositoryRoot(): string {
    current: string? = AppContext.BaseDirectory
    while current != null {
        directory := current ?? ""
        if File.Exists(Path.Combine(directory, "NSharpLang.sln")) && Directory.Exists(Path.Combine(directory, "src")) && Directory.Exists(Path.Combine(directory, "tests")) {
            return directory
        }

        parent := Path.GetDirectoryName(directory)
        if parent == null || parent == "" || parent == directory {
            current = null
        } else {
            current = parent
        }
    }

    throw new InvalidOperationException("Could not locate the repository root above this test tree.")
}

func AbiCliDll(): string {
    root := AbiRepositoryRoot()
    cliDll := Path.Combine(Path.Combine(Path.Combine(Path.Combine(Path.Combine(root, "src"), "NSharpLang.Cli"), "bin"), "Debug"), Path.Combine("net10.0", "Cli.dll"))
    if !File.Exists(cliDll) {
        throw new InvalidOperationException("The built N# CLI was not found at " + cliDll)
    }

    return cliDll
}

func AbiQuote(value: string): string {
    return "\"" + value + "\""
}

func AbiNewTempDirectory(label: string): string {
    directory := Path.Combine(Path.GetTempPath(), "nsharp-abi-contracts-" + label + "-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(directory)
    return directory
}

func AbiDeleteTempDirectory(directory: string) {
    if Directory.Exists(directory) {
        Directory.Delete(directory, true)
    }
}

func AbiFindBuiltDll(projectDirectory: string, assemblyName: string): string {
    binRoot := Path.Combine(projectDirectory, "bin")
    if Directory.Exists(binRoot) {
        matches := Directory.GetFiles(binRoot, assemblyName + ".dll", SearchOption.AllDirectories)
        if matches.Length > 0 {
            return matches[0]
        }
    }

    direct := Path.Combine(projectDirectory, assemblyName + ".dll")
    if File.Exists(direct) {
        return direct
    }

    throw new FileNotFoundException("Could not locate built assembly '" + assemblyName + ".dll' under " + projectDirectory)
}

// ─── RICH N# ABI LIBRARY FIXTURE ──────────────────────────────────────────────────────────────
//
// Exposes every .NET ABI and PE metadata surface tracked by issue #503 in one compiled N# library:
//   1. Nullability: Dictionary<int?, string?>, List<int?>, List<string?>, string?, string
//   2. Visibility: private Token, internal helper, public PublicLabel, internal/public interfaces & enums
//   3. Struct layout: plain struct BlittablePoint (#382) vs [StructLayout(LayoutKind.Sequential)] ExplicitPoint
//   4. Attributes: separate [Flags]/[Obsolete("old")] baseline, custom attribute taking object invoked with 1.5f (#480),
//      [LibraryImport("c", EntryPoint = "abs")] baseline (comma-separated [Flags, Obsolete("old")] (#482) and
//      [LibraryImport] + [SuppressGCTransition] (#492) are probed in dedicated N# builds because they fail compilation today)
//   5. Signatures: params (#316), in parameter ([IsReadOnly]), extension method (#317),
//      record struct implementing IEquatable<T> (#447)

func RichAbiLibrarySource(): string {
    lines := new StringBuilder()
    lines.Append("namespace AbiFixture\n\n")
    lines.Append("import System\n")
    lines.Append("import System.Collections.Generic\n")
    lines.Append("import System.Runtime.InteropServices\n\n")

    // 1. Nullability surface
    lines.Append("public class NullabilitySurface {\n")
    lines.Append("    public func GetDict(): Dictionary<int?, string?> {\n")
    lines.Append("        return new Dictionary<int?, string?>()\n")
    lines.Append("    }\n\n")
    lines.Append("    public func GetList(): List<int?> {\n")
    lines.Append("        return new List<int?>()\n")
    lines.Append("    }\n\n")
    lines.Append("    public func GetStrList(): List<string?> {\n")
    lines.Append("        return new List<string?>()\n")
    lines.Append("    }\n\n")
    lines.Append("    public func GetNullableString(): string? {\n")
    lines.Append("        return null\n")
    lines.Append("    }\n\n")
    lines.Append("    public func GetNonNullString(): string {\n")
    lines.Append("        return \"ok\"\n")
    lines.Append("    }\n")
    lines.Append("}\n\n")

    // 2. Visibility surface
    lines.Append("public class VisibilitySurface {\n")
    lines.Append("    private Token: string => \"secret\"\n")
    lines.Append("    internal helper: int => 1\n")
    lines.Append("    public PublicLabel: string => \"public\"\n")
    lines.Append("}\n\n")
    lines.Append("internal interface IInternalApi {\n")
    lines.Append("    func Ping(): int\n")
    lines.Append("}\n\n")
    lines.Append("internal enum InternalStatus {\n")
    lines.Append("    Ok = 1\n")
    lines.Append("}\n\n")
    lines.Append("public interface IPublicApi {\n")
    lines.Append("    func Pong(): int\n")
    lines.Append("}\n\n")
    lines.Append("public enum PublicStatus {\n")
    lines.Append("    Ready = 1\n")
    lines.Append("}\n\n")

    // 3. Struct layout surface
    lines.Append("public struct BlittablePoint {\n")
    lines.Append("    X: int\n")
    lines.Append("    Y: int\n")
    lines.Append("}\n\n")
    lines.Append("[StructLayout(LayoutKind.Sequential)]\n")
    lines.Append("public struct ExplicitPoint {\n")
    lines.Append("    X: int\n")
    lines.Append("    Y: int\n")
    lines.Append("}\n\n")

    // 4. Attributes surface
    lines.Append("[Flags]\n")
    lines.Append("[Obsolete(\"old\")]\n")
    lines.Append("public enum SeparateFlags {\n")
    lines.Append("    None = 0,\n")
    lines.Append("    Read = 1,\n")
    lines.Append("    Write = 2\n")
    lines.Append("}\n\n")
    lines.Append("public class PayloadAttribute: Attribute {\n")
    lines.Append("    Value: object\n\n")
    lines.Append("    constructor(value: object) {\n")
    lines.Append("        Value = value\n")
    lines.Append("    }\n")
    lines.Append("}\n\n")
    lines.Append("[Payload(1.5f)]\n")
    lines.Append("public class BoxedFloatCarrier {\n")
    lines.Append("}\n\n")
    lines.Append("static class NativeImports {\n")
    lines.Append("    [LibraryImport(\"c\", EntryPoint = \"abs\")]\n")
    lines.Append("    static func PlainAbs(value: int): int\n")
    lines.Append("}\n\n")

    // 5. Signatures surface
    lines.Append("public class SignatureSurface {\n")
    lines.Append("    public func Sum(params xs: int[]): int {\n")
    lines.Append("        total := 0\n")
    lines.Append("        for x in xs {\n")
    lines.Append("            total = total + x\n")
    lines.Append("        }\n")
    lines.Append("        return total\n")
    lines.Append("    }\n\n")
    lines.Append("    public func ReadPoint(in point: ExplicitPoint): int {\n")
    lines.Append("        return point.X + point.Y\n")
    lines.Append("    }\n")
    lines.Append("}\n\n")
    lines.Append("static class StringExtensions {\n")
    lines.Append("    static func Shout(this text: string): string {\n")
    lines.Append("        return text.ToUpperInvariant()\n")
    lines.Append("    }\n")
    lines.Append("}\n\n")
    lines.Append("public record struct MetricRecord(Id: int, Score: double) {\n")
    lines.Append("}\n")

    return lines.ToString()
}

func BuildNSharpLibrary(rootDirectory: string, projectName: string, source: string): AbiProcessRun {
    projectDirectory := Path.Combine(rootDirectory, projectName)
    Directory.CreateDirectory(projectDirectory)

    projectYml := "name: " + projectName + "\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n"
    File.WriteAllText(Path.Combine(projectDirectory, "project.yml"), projectYml)
    File.WriteAllText(Path.Combine(projectDirectory, projectName + ".nl"), source)

    return AbiRunProcess("dotnet", AbiQuote(AbiCliDll()) + " build", projectDirectory, 180000)
}

func BuildRichAbiLibrary(rootDirectory: string): BuiltAbiLibrary {
    run := BuildNSharpLibrary(rootDirectory, "AbiFixture", RichAbiLibrarySource())
    projectDirectory := Path.Combine(rootDirectory, "AbiFixture")
    if run.ExitCode != 0 {
        throw new InvalidOperationException("Failed to build RichAbiLibrary (exit " + run.ExitCode.ToString() + "):\n" + run.CombinedOutput())
    }

    assemblyPath := AbiFindBuiltDll(projectDirectory, "AbiFixture")
    return new BuiltAbiLibrary(rootDirectory, projectDirectory, assemblyPath, run)
}

// Builds a real C# consumer project with `<Nullable>enable</Nullable>` and
// `<TreatWarningsAsErrors>true</TreatWarningsAsErrors>` referencing the built N# DLL.
//
// When `bridgePrivateCoreLib` is false, this is an unmodified standard .NET 10 SDK project
// (which currently hits #315 `CS0012` because the N# implementation DLL references
// `System.Private.CoreLib` instead of `System.Runtime`).
//
// When `bridgePrivateCoreLib` is true, `<DisableImplicitFrameworkReferences>true</DisableImplicitFrameworkReferences>`
// plus a non-copied reference to the runtime `System.Private.CoreLib.dll` isolates every OTHER
// C# consumer ABI contract (nullability, obsolete, params, extensions, IEquatable, visibility)
// from #315 so green regressions are enforced immediately while #315 is tracked independently.
func BuildCSharpConsumer(rootDirectory: string, projectName: string, libraryDllPath: string, csharpSource: string, bridgePrivateCoreLib: bool): AbiProcessRun {
    consumerDirectory := Path.Combine(rootDirectory, projectName)
    Directory.CreateDirectory(consumerDirectory)

    coreLibPath := typeof(object).Assembly.Location
    csproj := new StringBuilder()
    csproj.Append("<Project Sdk=\"Microsoft.NET.Sdk\">\n")
    csproj.Append("  <PropertyGroup>\n")
    csproj.Append("    <TargetFramework>net10.0</TargetFramework>\n")
    csproj.Append("    <OutputType>Library</OutputType>\n")
    csproj.Append("    <Nullable>enable</Nullable>\n")
    csproj.Append("    <TreatWarningsAsErrors>true</TreatWarningsAsErrors>\n")
    csproj.Append("    <ImplicitUsings>disable</ImplicitUsings>\n")
    csproj.Append("    <EnableDefaultCompileItems>false</EnableDefaultCompileItems>\n")
    if bridgePrivateCoreLib {
        csproj.Append("    <DisableImplicitFrameworkReferences>true</DisableImplicitFrameworkReferences>\n")
        csproj.Append("    <GenerateTargetFrameworkAttribute>false</GenerateTargetFrameworkAttribute>\n")
        csproj.Append("    <GenerateAssemblyInfo>false</GenerateAssemblyInfo>\n")
    }
    csproj.Append("  </PropertyGroup>\n")
    csproj.Append("  <ItemGroup>\n")
    csproj.Append("    <Compile Include=\"Consumer.cs\" />\n")
    csproj.Append("    <Reference Include=\"AbiFixture\">\n")
    csproj.Append("      <HintPath>" + libraryDllPath + "</HintPath>\n")
    csproj.Append("    </Reference>\n")
    if bridgePrivateCoreLib {
        csproj.Append("    <Reference Include=\"System.Private.CoreLib\">\n")
        csproj.Append("      <HintPath>" + coreLibPath + "</HintPath>\n")
        csproj.Append("      <Private>false</Private>\n")
        csproj.Append("    </Reference>\n")
    }
    csproj.Append("  </ItemGroup>\n")
    csproj.Append("</Project>\n")

    File.WriteAllText(Path.Combine(consumerDirectory, projectName + ".csproj"), csproj.ToString())
    File.WriteAllText(Path.Combine(consumerDirectory, "Consumer.cs"), csharpSource)

    return AbiRunProcess("dotnet", "build " + AbiQuote(Path.Combine(consumerDirectory, projectName + ".csproj")) + " -v minimal", consumerDirectory, 180000)
}

func ClassifyCSharpOutcome(run: AbiProcessRun, probeCode: string): string {
    if run.ExitCode == 0 {
        return "ok"
    }
    output := run.CombinedOutput()
    if output.Contains("error " + probeCode + ":", StringComparison.Ordinal) {
        return probeCode
    }
    return "failed-other(exit=" + run.ExitCode.ToString() + "):" + TruncateDiagnostic(output)
}

func TruncateDiagnostic(text: string): string {
    compact := text.Replace("\r", " ").Replace("\n", " | ")
    if compact.Length <= 240 {
        return compact
    }
    return compact.Substring(0, 240)
}

// ─── STRICT EXACT-MATCH AUTO-SHRINK RATCHET ───────────────────────────────────────────────────
//
// Green checks enforce zero regressions immediately. Known-debt checks pin the exact current
// broken behavior alongside the ideal target and FAIL if the behavior either drifts OR starts
// matching the ideal (forcing debt to be promoted to green immediately).

func AssertGreen(checkName: string, actual: string, expected: string) {
    assert actual == expected, "GREEN REGRESSION [" + checkName + "]: expected '" + expected + "', got '" + actual + "'."
}

func AssertKnownDebt(issueRef: string, checkName: string, actual: string, knownActual: string, idealExpected: string) {
    assert actual != idealExpected, "AUTO-SHRINK (" + issueRef + ") [" + checkName + "]: now produces ideal '" + idealExpected + "'! Promote from AssertKnownDebt to AssertGreen."
    assert actual == knownActual, "DEBT DRIFT (" + issueRef + ") [" + checkName + "]: expected pinned debt '" + knownActual + "', got '" + actual + "' (ideal: '" + idealExpected + "')."
}
