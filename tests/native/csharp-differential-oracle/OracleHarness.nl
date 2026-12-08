namespace NSharpLang.CSharpDifferentialOracle.Tests

import System
import System.Collections.Generic
import System.Diagnostics
import System.IO
import System.Text

// ─── PROCESS & PATH HARNESS ───────────────────────────────────────────────────────────────────

class OracleProcessRun {
    ExitCode: int
    Stdout: string
    Stderr: string
    ElapsedMs: long

    constructor(exitCode: int, stdout: string, stderr: string, elapsedMs: long) {
        ExitCode = exitCode
        Stdout = stdout
        Stderr = stderr
        ElapsedMs = elapsedMs
    }
}

func RunOracleProcess(fileName: string, arguments: string, workingDirectory: string, timeoutMilliseconds: int): OracleProcessRun {
    startInfo := new ProcessStartInfo { FileName: fileName, Arguments: arguments }
    startInfo.WorkingDirectory = workingDirectory
    startInfo.RedirectStandardOutput = true
    startInfo.RedirectStandardError = true
    startInfo.UseShellExecute = false
    startInfo.Environment["NLC_NO_DAEMON"] = "1"
    startInfo.Environment["DOTNET_CLI_TELEMETRY_OPTOUT"] = "1"
    startInfo.Environment["DOTNET_NOLOGO"] = "1"

    stopwatch := Stopwatch.StartNew()
    process := new Process { StartInfo: startInfo }
    process.Start()
    stdoutTask := process.StandardOutput.ReadToEndAsync()
    stderrTask := process.StandardError.ReadToEndAsync()
    if !process.WaitForExit(timeoutMilliseconds) {
        process.Kill(true)
        process.WaitForExit()
        process.Dispose()
        throw new TimeoutException("Process '" + fileName + " " + arguments + "' timed out after " + timeoutMilliseconds.ToString() + " ms.")
    }

    stdout := stdoutTask.Result
    stderr := stderrTask.Result
    exitCode := process.ExitCode
    elapsed := stopwatch.ElapsedMilliseconds
    process.Dispose()
    return new OracleProcessRun(exitCode, stdout, stderr, elapsed)
}

func OracleRepositoryRoot(): string {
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

func OracleCliDll(): string {
    root := OracleRepositoryRoot()
    cliDll := Path.Combine(Path.Combine(Path.Combine(Path.Combine(Path.Combine(root, "src"), "NSharpLang.Cli"), "bin"), "Debug"), Path.Combine("net10.0", "Cli.dll"))
    if !File.Exists(cliDll) {
        throw new InvalidOperationException("The built N# CLI was not found at: " + cliDll)
    }

    return cliDll
}

func OracleRuntimeDll(): string {
    cliDir := Path.GetDirectoryName(OracleCliDll()) ?? ""
    besideCli := Path.Combine(cliDir, "NSharpLang.Runtime.dll")
    if File.Exists(besideCli) {
        return besideCli
    }

    root := OracleRepositoryRoot()
    runtimeDll := Path.Combine(Path.Combine(Path.Combine(Path.Combine(Path.Combine(root, "src"), "NSharpLang.Runtime"), "bin"), "Debug"), Path.Combine("net10.0", "NSharpLang.Runtime.dll"))
    if !File.Exists(runtimeDll) {
        throw new InvalidOperationException("The built NSharpLang.Runtime.dll was not found at: " + runtimeDll)
    }

    return runtimeDll
}

func OracleQuote(value: string): string {
    return "\"" + value + "\""
}

func NewOracleTempDirectory(): string {
    directory := Path.Combine(Path.GetTempPath(), "nsharp-csharp-oracle-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(directory)
    return directory
}

func DeleteOracleTempDirectory(directory: string) {
    if Directory.Exists(directory) {
        Directory.Delete(directory, true)
    }
}

func WriteOracleFile(directory: string, name: string, contents: string) {
    File.WriteAllText(Path.Combine(directory, name), contents)
}

// ─── CASE & LEDGER MODELS ─────────────────────────────────────────────────────────────────────

class OracleCase {
    Id: string
    Category: string
    Description: string
    CSharpBody: string
    NSharpBody: string

    constructor(id: string, category: string, description: string, csharpBody: string, nsharpBody: string) {
        Id = id
        Category = category
        Description = description
        CSharpBody = csharpBody
        NSharpBody = nsharpBody
    }
}

class KnownDivergence {
    CaseId: string
    IssueRef: string
    Reason: string

    constructor(caseId: string, issueRef: string, reason: string) {
        CaseId = caseId
        IssueRef = issueRef
        Reason = reason
    }
}

class OracleBatchExecution {
    CSharpResults: Dictionary<string, string>
    NSharpResults: Dictionary<string, string>
    CSharpBuildMs: long
    NSharpBuildMs: long
    CSharpRunMs: long
    NSharpRunMs: long

    constructor(
        csharpResults: Dictionary<string, string>,
        nsharpResults: Dictionary<string, string>,
        csharpBuildMs: long,
        nsharpBuildMs: long,
        csharpRunMs: long,
        nsharpRunMs: long
    ) {
        CSharpResults = csharpResults
        NSharpResults = nsharpResults
        CSharpBuildMs = csharpBuildMs
        NSharpBuildMs = nsharpBuildMs
        CSharpRunMs = csharpRunMs
        NSharpRunMs = nsharpRunMs
    }
}

class LedgerReport {
    GreenCount: int
    KnownDivergenceCount: int
    Failures: List<string>

    constructor(greenCount: int, knownDivergenceCount: int, failures: List<string>) {
        GreenCount = greenCount
        KnownDivergenceCount = knownDivergenceCount
        Failures = failures
    }
}

// ─── CODE GENERATION FOR BATCHED ORACLE PROGRAMS ──────────────────────────────────────────────

func GenerateCSharpCsproj(runtimeDllPath: string): string {
    escapedPath := runtimeDllPath.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;")
    sb := new StringBuilder()
    sb.AppendLine("<Project Sdk=\"Microsoft.NET.Sdk\">")
    sb.AppendLine("  <PropertyGroup>")
    sb.AppendLine("    <OutputType>Exe</OutputType>")
    sb.AppendLine("    <TargetFramework>net10.0</TargetFramework>")
    sb.AppendLine("    <Nullable>enable</Nullable>")
    sb.AppendLine("    <ImplicitUsings>disable</ImplicitUsings>")
    sb.AppendLine("    <AllowUnsafeBlocks>true</AllowUnsafeBlocks>")
    sb.AppendLine("    <CheckForOverflowUnderflow>false</CheckForOverflowUnderflow>")
    sb.AppendLine("  </PropertyGroup>")
    sb.AppendLine("  <ItemGroup>")
    sb.AppendLine("    <Reference Include=\"NSharpLang.Runtime\">")
    sb.AppendLine("      <HintPath>" + escapedPath + "</HintPath>")
    sb.AppendLine("    </Reference>")
    sb.AppendLine("  </ItemGroup>")
    sb.AppendLine("</Project>")
    return sb.ToString()
}

func GenerateCSharpProgram(cases: List<OracleCase>, helperDeclarations: string): string {
    sb := new StringBuilder()
    sb.AppendLine("using System;")
    sb.AppendLine("using System.Globalization;")
    sb.AppendLine("using System.Text.Json;")
    sb.AppendLine("using NSharpLang.Runtime;")
    sb.AppendLine("")
    sb.AppendLine(helperDeclarations)
    sb.AppendLine("")
    sb.AppendLine("public static class OracleProgram {")
    sb.AppendLine("    private static void Emit(string id, Func<string> body) {")
    sb.AppendLine("        try {")
    sb.AppendLine("            string value = body();")
    sb.AppendLine("            value = value.Replace(\"\\r\", \"\\\\r\").Replace(\"\\n\", \"\\\\n\");")
    sb.AppendLine("            Console.WriteLine(id + \"=\" + value);")
    sb.AppendLine("        } catch (Exception ex) {")
    sb.AppendLine("            Console.WriteLine(id + \"=THREW:\" + ex.GetType().Name);")
    sb.AppendLine("        }")
    sb.AppendLine("    }")
    sb.AppendLine("")

    for item in cases {
        sb.AppendLine("    private static string Case_" + item.Id + "() {")
        sb.AppendLine(item.CSharpBody)
        sb.AppendLine("    }")
        sb.AppendLine("")
    }

    sb.AppendLine("    public static void Main() {")
    for item in cases {
        sb.AppendLine("        Emit(\"" + item.Id + "\", Case_" + item.Id + ");")
    }
    sb.AppendLine("    }")
    sb.AppendLine("}")
    return sb.ToString()
}

func GenerateNSharpProjectYml(runtimeDllPath: string): string {
    return "name: OracleNSharp\nversion: 1.0.0\nbackend: il\noutputType: exe\ntargetFramework: net10.0\ndependencies:\n  - dll: " + runtimeDllPath + "\n"
}

func GenerateNSharpProgram(cases: List<OracleCase>, helperDeclarations: string): string {
    sb := new StringBuilder()
    sb.AppendLine("import System")
    sb.AppendLine("import System.Globalization")
    sb.AppendLine("import System.Text.Json")
    sb.AppendLine("import NSharpLang.Runtime")
    sb.AppendLine("")
    sb.AppendLine(helperDeclarations)
    sb.AppendLine("")

    for item in cases {
        sb.AppendLine("func Case_" + item.Id + "(): string {")
        sb.AppendLine(item.NSharpBody)
        sb.AppendLine("}")
        sb.AppendLine("")
    }

    sb.AppendLine("func EmitCase(id: string, value: string) {")
    sb.AppendLine("    normalized := value.Replace(\"\\r\", \"\\\\r\").Replace(\"\\n\", \"\\\\n\")")
    sb.AppendLine("    Console.WriteLine(id + \"=\" + normalized)")
    sb.AppendLine("}")
    sb.AppendLine("")

    sb.AppendLine("func Main() {")
    for item in cases {
        sb.AppendLine("    try {")
        sb.AppendLine("        EmitCase(\"" + item.Id + "\", Case_" + item.Id + "())")
        sb.AppendLine("    } catch ex: Exception {")
        sb.AppendLine("        Console.WriteLine(\"" + item.Id + "=THREW:\" + ex.GetType().Name)")
        sb.AppendLine("    }")
    }
    sb.AppendLine("}")
    return sb.ToString()
}

func ParseOracleOutput(stdout: string): Dictionary<string, string> {
    results := new Dictionary<string, string>(StringComparer.Ordinal)
    normalized := stdout.Replace("\r\n", "\n")
    for rawLine in normalized.Split('\n') {
        if rawLine.Length == 0 {
            continue
        }
        eqIndex := rawLine.IndexOf('=')
        if eqIndex <= 0 {
            continue
        }
        caseId := rawLine.Substring(0, eqIndex)
        caseValue := rawLine.Substring(eqIndex + 1)
        results[caseId] = caseValue
    }
    return results
}

func ExecuteBatchedOracle(cases: List<OracleCase>, csharpHelpers: string, nsharpHelpers: string): OracleBatchExecution {
    tempRoot := NewOracleTempDirectory()
    try {
        csharpDir := Path.Combine(tempRoot, "csharp")
        nsharpDir := Path.Combine(tempRoot, "nsharp")
        csharpOut := Path.Combine(tempRoot, "csharp-out")
        nsharpOut := Path.Combine(tempRoot, "nsharp-out")
        Directory.CreateDirectory(csharpDir)
        Directory.CreateDirectory(nsharpDir)
        Directory.CreateDirectory(csharpOut)
        Directory.CreateDirectory(nsharpOut)

        runtimeDll := OracleRuntimeDll()
        WriteOracleFile(csharpDir, "OracleCSharp.csproj", GenerateCSharpCsproj(runtimeDll))
        WriteOracleFile(csharpDir, "Program.cs", GenerateCSharpProgram(cases, csharpHelpers))

        WriteOracleFile(nsharpDir, "project.yml", GenerateNSharpProjectYml(runtimeDll))
        WriteOracleFile(nsharpDir, "Program.nl", GenerateNSharpProgram(cases, nsharpHelpers))

        csharpBuild := RunOracleProcess(
            "dotnet",
            "build " + OracleQuote(Path.Combine(csharpDir, "OracleCSharp.csproj")) + " -c Release --nologo -v q -o " + OracleQuote(csharpOut),
            csharpDir,
            120000
        )
        if csharpBuild.ExitCode != 0 {
            throw new InvalidOperationException("C# oracle build failed (exit " + csharpBuild.ExitCode.ToString() + "):\nSTDOUT:\n" + csharpBuild.Stdout + "\nSTDERR:\n" + csharpBuild.Stderr)
        }

        nsharpBuild := RunOracleProcess(
            "dotnet",
            OracleQuote(OracleCliDll()) + " build -o " + OracleQuote(nsharpOut),
            nsharpDir,
            120000
        )
        if nsharpBuild.ExitCode != 0 {
            throw new InvalidOperationException("N# oracle build failed (exit " + nsharpBuild.ExitCode.ToString() + "):\nSTDOUT:\n" + nsharpBuild.Stdout + "\nSTDERR:\n" + nsharpBuild.Stderr)
        }

        csharpAssembly := Path.Combine(csharpOut, "OracleCSharp.dll")
        nsharpAssembly := Path.Combine(nsharpOut, "OracleNSharp.dll")

        csharpRun := RunOracleProcess("dotnet", OracleQuote(csharpAssembly), csharpOut, 60000)
        if csharpRun.ExitCode != 0 {
            throw new InvalidOperationException("C# oracle execution failed (exit " + csharpRun.ExitCode.ToString() + "):\nSTDOUT:\n" + csharpRun.Stdout + "\nSTDERR:\n" + csharpRun.Stderr)
        }

        nsharpRun := RunOracleProcess("dotnet", OracleQuote(nsharpAssembly), nsharpOut, 60000)
        if nsharpRun.ExitCode != 0 {
            throw new InvalidOperationException("N# oracle execution failed (exit " + nsharpRun.ExitCode.ToString() + "):\nSTDOUT:\n" + nsharpRun.Stdout + "\nSTDERR:\n" + nsharpRun.Stderr)
        }

        return new OracleBatchExecution(
            ParseOracleOutput(csharpRun.Stdout),
            ParseOracleOutput(nsharpRun.Stdout),
            csharpBuild.ElapsedMs,
            nsharpBuild.ElapsedMs,
            csharpRun.ElapsedMs,
            nsharpRun.ElapsedMs
        )
    } finally {
        DeleteOracleTempDirectory(tempRoot)
    }
}

// ─── EXACT-MATCH DIVERGENCE LEDGER ────────────────────────────────────────────────────────────

func VerifyOracleLedger(
    cases: List<OracleCase>,
    csharpResults: Dictionary<string, string>,
    nsharpResults: Dictionary<string, string>,
    knownDivergences: List<KnownDivergence>
): LedgerReport {
    knownById := new Dictionary<string, KnownDivergence>(StringComparer.Ordinal)
    caseIds := new HashSet<string>(StringComparer.Ordinal)
    failures := new List<string>()

    for item in cases {
        if !caseIds.Add(item.Id) {
            failures.Add("Duplicate oracle case id: " + item.Id)
        }
    }

    for known in knownDivergences {
        if !caseIds.Contains(known.CaseId) {
            failures.Add("KnownDivergences entry '" + known.CaseId + "' (" + known.IssueRef + ") does not match any case in OracleCatalog.")
        }
        if knownById.ContainsKey(known.CaseId) {
            failures.Add("Duplicate KnownDivergences entry: " + known.CaseId)
        } else {
            knownById[known.CaseId] = known
        }
    }

    greenCount := 0
    knownDivergenceCount := 0

    for item in cases {
        let expected: string? = null
        let actual: string? = null
        hasExpected := csharpResults.TryGetValue(item.Id, out expected)
        hasActual := nsharpResults.TryGetValue(item.Id, out actual)

        if !hasExpected || expected == null {
            failures.Add("Missing C# oracle result for case '" + item.Id + "'.")
            continue
        }
        if !hasActual || actual == null {
            failures.Add("Missing N# oracle result for case '" + item.Id + "'.")
            continue
        }

        let knownEntry: KnownDivergence? = null
        isKnown := knownById.TryGetValue(item.Id, out knownEntry)

        if actual != expected {
            if isKnown {
                knownDivergenceCount = knownDivergenceCount + 1
            } else {
                failures.Add(item.Id + " | C#: " + expected + " | N#: " + actual)
            }
        } else {
            if isKnown && knownEntry != null {
                failures.Add("Known divergence '" + item.Id + "' (" + knownEntry.IssueRef + ") now matches C# — remove it from KnownDivergences!")
            } else {
                greenCount = greenCount + 1
            }
        }
    }

    return new LedgerReport(greenCount, knownDivergenceCount, failures)
}
