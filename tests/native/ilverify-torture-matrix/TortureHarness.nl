namespace NSharpLang.IlVerifyTortureMatrix.Tests

import System
import System.Collections.Generic
import System.Diagnostics
import System.IO
import System.Runtime.InteropServices

// ─── PROCESS RUNNER & TOOLCHAIN DISCOVERY ─────────────────────────────────────────────────────
//
// Every probe runs the real `Cli.dll` (`nlc build`), `ilverify` (matching `scripts/ilverify.sh`
// discovery and invocation), and `dotnet <Probe.dll>` as isolated child processes against a
// throwaway temp directory cleaned up in `finally`. Process-global state (`Environment`, cwd,
// `Console`) is never mutated; every child sets `NLC_NO_DAEMON=1` on its own `ProcessStartInfo`.

class ProcessRun {
    ExitCode: int
    Stdout: string
    Stderr: string

    constructor(exitCode: int, stdout: string, stderr: string) {
        ExitCode = exitCode
        Stdout = stdout
        Stderr = stderr
    }
}

class IlVerifyFinding {
    Code: string
    Detail: string
    RawLine: string

    constructor(code: string, detail: string, rawLine: string) {
        Code = code
        Detail = detail
        RawLine = rawLine
    }
}

class IlVerifyResult {
    VerifiedClean: bool
    ToolError: string
    CrashedException: string
    Findings: List<IlVerifyFinding>
    RawOutput: string

    constructor(verifiedClean: bool, toolError: string, crashedException: string, findings: List<IlVerifyFinding>, rawOutput: string) {
        VerifiedClean = verifiedClean
        ToolError = toolError
        CrashedException = crashedException
        Findings = findings
        RawOutput = rawOutput
    }

    func NormalizedCodes(): string {
        if CrashedException != "" {
            return "CRASH:" + CrashedException
        }
        seen := new List<string>()
        for finding in Findings {
            if !seen.Contains(finding.Code) {
                seen.Add(finding.Code)
            }
        }
        seen.Sort(StringComparer.Ordinal)
        return string.Join(",", seen)
    }
}

class ProbeResult {
    CaseId: string
    Built: bool
    BuildExitCode: int
    BuildOutput: string
    IlVerify: IlVerifyResult?
    Ran: bool
    RuntimeExitCode: int
    RuntimeOutput: string
    RuntimeError: string
    ExpectedOutput: string
    Classification: string

    constructor(
        caseId: string,
        built: bool,
        buildExitCode: int,
        buildOutput: string,
        ilVerify: IlVerifyResult?,
        ran: bool,
        runtimeExitCode: int,
        runtimeOutput: string,
        runtimeError: string,
        expectedOutput: string,
        classification: string
    ) {
        CaseId = caseId
        Built = built
        BuildExitCode = buildExitCode
        BuildOutput = buildOutput
        IlVerify = ilVerify
        Ran = ran
        RuntimeExitCode = runtimeExitCode
        RuntimeOutput = runtimeOutput
        RuntimeError = runtimeError
        ExpectedOutput = expectedOutput
        Classification = classification
    }

    func DiagnosticReport(): string {
        lines := new List<string>()
        lines.Add("Case: " + CaseId + " | Classification: " + Classification)
        lines.Add("Build: exit=" + BuildExitCode.ToString() + " built=" + Built.ToString())
        if !Built {
            lines.Add("--- Build Output ---\n" + BuildOutput.Trim())
        }
        if IlVerify != null {
            iv := IlVerify
            lines.Add("ILVerify: clean=" + iv.VerifiedClean.ToString() + " codes=[" + iv.NormalizedCodes() + "]")
            if !iv.VerifiedClean {
                lines.Add("--- ILVerify Output ---\n" + iv.RawOutput.Trim())
            }
        }
        if Ran {
            lines.Add("Runtime: exit=" + RuntimeExitCode.ToString() + " expected='" + ExpectedOutput + "' actual='" + RuntimeOutput.Trim() + "'")
            if RuntimeError.Trim() != "" {
                lines.Add("--- Runtime Stderr ---\n" + RuntimeError.Trim())
            }
        }
        return string.Join("\n", lines)
    }
}

class DebtEntry {
    CaseId: string
    Issue: string
    ExpectedStatus: string
    Note: string

    constructor(caseId: string, issue: string, expectedStatus: string, note: string) {
        CaseId = caseId
        Issue = issue
        ExpectedStatus = expectedStatus
        Note = note
    }
}

class TortureToolchain {
    static cached: TortureToolchain? = null

    CliDllPath: string
    IlVerifyPath: string
    DotnetRoot: string
    FrameworkRefDlls: List<string>

    constructor(cliDllPath: string, ilVerifyPath: string, dotnetRoot: string, frameworkRefDlls: List<string>) {
        CliDllPath = cliDllPath
        IlVerifyPath = ilVerifyPath
        DotnetRoot = dotnetRoot
        FrameworkRefDlls = frameworkRefDlls
    }

    static func Current(): TortureToolchain {
        existing := cached
        if existing != null {
            return existing
        }
        resolved := ResolveToolchain()
        cached = resolved
        return resolved
    }
}

func RunProcess(fileName: string, arguments: List<string>, workingDirectory: string, timeoutMilliseconds: int, dotnetRoot: string): ProcessRun {
    startInfo := new ProcessStartInfo { FileName: fileName }
    for argument in arguments {
        startInfo.ArgumentList.Add(argument)
    }
    startInfo.WorkingDirectory = workingDirectory
    startInfo.RedirectStandardOutput = true
    startInfo.RedirectStandardError = true
    startInfo.UseShellExecute = false
    startInfo.Environment["NLC_NO_DAEMON"] = "1"
    if dotnetRoot != "" {
        startInfo.Environment["DOTNET_ROOT"] = dotnetRoot
    }

    process := new Process { StartInfo: startInfo }
    process.Start()
    stdoutTask := process.StandardOutput.ReadToEndAsync()
    stderrTask := process.StandardError.ReadToEndAsync()
    if !process.WaitForExit(timeoutMilliseconds) {
        process.Kill(true)
        process.WaitForExit()
        process.Dispose()
        throw new TimeoutException("Process '" + fileName + "' did not complete within " + timeoutMilliseconds.ToString() + " ms.")
    }

    stdout := stdoutTask.Result
    stderr := stderrTask.Result
    exitCode := process.ExitCode
    process.Dispose()
    return new ProcessRun(exitCode, stdout, stderr)
}

func RepositoryRoot(): string {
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

func ResolveCliDll(): string {
    root := RepositoryRoot()
    cliDll := Path.Combine(Path.Combine(Path.Combine(Path.Combine(Path.Combine(root, "src"), "NSharpLang.Cli"), "bin"), "Debug"), Path.Combine("net10.0", "Cli.dll"))
    if !File.Exists(cliDll) {
        throw new InvalidOperationException("The built N# CLI was not found at '" + cliDll + "'.")
    }
    return cliDll
}

func IlVerifyExecutableName(): string {
    if RuntimeInformation.IsOSPlatform(OSPlatform.Windows) {
        return "ilverify.exe"
    }
    return "ilverify"
}

// Mirrors `scripts/ilverify.sh`: honor `NSHARP_ILVERIFY` first (hard error if set to a non-file),
// then PATH, then `~/.dotnet/tools/ilverify`, and fail loudly with install instructions if absent.
func ResolveIlVerifyPath(): string {
    explicitPath := Environment.GetEnvironmentVariable("NSHARP_ILVERIFY")
    if explicitPath != null && explicitPath.Trim() != "" {
        trimmed := explicitPath.Trim()
        if !File.Exists(trimmed) || Directory.Exists(trimmed) {
            throw new InvalidOperationException("NSHARP_ILVERIFY is not an executable file: '" + trimmed + "'. Install dotnet-ilverify with: dotnet tool install --global dotnet-ilverify")
        }
        return trimmed
    }

    exeName := IlVerifyExecutableName()
    pathEnv := Environment.GetEnvironmentVariable("PATH")
    if pathEnv != null && pathEnv != "" {
        for segment in pathEnv.Split(Path.PathSeparator) {
            trimmed := segment.Trim()
            if trimmed == "" {
                continue
            }
            candidate := Path.Combine(trimmed, exeName)
            if File.Exists(candidate) {
                return candidate
            }
        }
    }

    home := Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)
    if home != "" {
        toolCandidate := Path.Combine(Path.Combine(Path.Combine(home, ".dotnet"), "tools"), exeName)
        if File.Exists(toolCandidate) {
            return toolCandidate
        }
    }

    throw new InvalidOperationException("dotnet-ilverify is not installed (checked NSHARP_ILVERIFY, PATH, and ~/.dotnet/tools/" + exeName + "). Install it with: dotnet tool install --global dotnet-ilverify")
}

func ParseVersionTuple(versionText: string): int[] {
    core := versionText
    dashIdx := core.IndexOf('-')
    if dashIdx >= 0 {
        core = core.Substring(0, dashIdx)
    }
    parts := core.Split('.')
    result := [0, 0, 0]
    for i := 0; i < parts.Length && i < 3; i++ {
        parsed := 0
        if int.TryParse(parts[i], out parsed) {
            result[i] = parsed
        }
    }
    return result
}

func IsNewerVersion(candidate: string, currentBest: string): bool {
    if currentBest == "" {
        return true
    }
    a := ParseVersionTuple(candidate)
    b := ParseVersionTuple(currentBest)
    for i := 0; i < 3; i++ {
        if a[i] != b[i] {
            return a[i] > b[i]
        }
    }
    return string.CompareOrdinal(candidate, currentBest) > 0
}

func PickLatestRuntimeDirectory(listRuntimesOutput: string, familyName: string): string {
    bestVersion := ""
    bestDir := ""
    for rawLine in listRuntimesOutput.Split('\n') {
        line := rawLine.Trim()
        if !line.StartsWith(familyName + " ") {
            continue
        }
        openBracket := line.IndexOf('[')
        closeBracket := line.LastIndexOf(']')
        if openBracket < 0 || closeBracket <= openBracket {
            continue
        }
        prefix := line.Substring(0, openBracket).Trim()
        spaceIdx := prefix.IndexOf(' ')
        if spaceIdx < 0 {
            continue
        }
        version := prefix.Substring(spaceIdx + 1).Trim()
        baseDir := line.Substring(openBracket + 1, closeBracket - openBracket - 1).Trim()
        versionDir := Path.Combine(baseDir, version)
        if !Directory.Exists(versionDir) {
            continue
        }
        if IsNewerVersion(version, bestVersion) {
            bestVersion = version
            bestDir = versionDir
        }
    }
    return bestDir
}

func ResolveToolchain(): TortureToolchain {
    cliDll := ResolveCliDll()
    ilVerify := ResolveIlVerifyPath()

    listArgs := new List<string>()
    listArgs.Add("--list-runtimes")
    runtimesRun := RunProcess("dotnet", listArgs, RepositoryRoot(), 30000, "")
    if runtimesRun.ExitCode != 0 {
        throw new InvalidOperationException("Failed to run 'dotnet --list-runtimes': " + runtimesRun.Stderr)
    }

    netcoreDir := PickLatestRuntimeDirectory(runtimesRun.Stdout, "Microsoft.NETCore.App")
    if netcoreDir == "" || !Directory.Exists(netcoreDir) {
        throw new InvalidOperationException("No Microsoft.NETCore.App shared framework found via 'dotnet --list-runtimes'.")
    }
    aspnetDir := PickLatestRuntimeDirectory(runtimesRun.Stdout, "Microsoft.AspNetCore.App")

    dotnetRoot := Environment.GetEnvironmentVariable("DOTNET_ROOT") ?? ""
    if dotnetRoot == "" {
        dotnetRoot = Path.GetFullPath(Path.Combine(Path.Combine(Path.Combine(netcoreDir, ".."), ".."), ".."))
    }

    refs := new List<string>()
    for dll in Directory.GetFiles(netcoreDir, "*.dll", SearchOption.TopDirectoryOnly) {
        refs.Add(dll)
    }
    if aspnetDir != "" && Directory.Exists(aspnetDir) {
        for dll in Directory.GetFiles(aspnetDir, "*.dll", SearchOption.TopDirectoryOnly) {
            refs.Add(dll)
        }
    }
    refs.Sort(StringComparer.Ordinal)

    return new TortureToolchain(cliDll, ilVerify, dotnetRoot, refs)
}

// ─── ILVERIFY EXECUTION & OUTPUT PARSING ──────────────────────────────────────────────────────

func ExtractBracketValue(line: string, marker: string): string {
    markerIdx := line.IndexOf(marker)
    if markerIdx < 0 {
        return ""
    }
    start := markerIdx + marker.Length
    end := line.IndexOf(']', start)
    if end <= start {
        return ""
    }
    return line.Substring(start, end - start).Trim()
}

func ExtractExceptionName(text: string): string {
    for rawLine in text.Split('\n') {
        line := rawLine.Trim()
        if line == "" {
            continue
        }
        excIdx := line.IndexOf("Exception")
        if excIdx > 0 {
            end := excIdx + 9
            start := excIdx
            while start > 0 {
                ch := line[start - 1]
                if char.IsLetterOrDigit(ch) || ch == '.' || ch == '_' {
                    start = start - 1
                } else {
                    break
                }
            }
            return line.Substring(start, end - start)
        }
    }
    return "UnknownException"
}

func RunIlVerify(toolchain: TortureToolchain, targetDll: string, workingDirectory: string): IlVerifyResult {
    args := new List<string>()
    args.Add(targetDll)
    args.Add("-s")
    args.Add("System.Private.CoreLib")
    for fwRef in toolchain.FrameworkRefDlls {
        args.Add("-r")
        args.Add(fwRef)
    }

    targetDir := Path.GetDirectoryName(targetDll) ?? workingDirectory
    targetFull := Path.GetFullPath(targetDll)
    for sibling in Directory.GetFiles(targetDir, "*.dll", SearchOption.TopDirectoryOnly) {
        if string.Equals(Path.GetFullPath(sibling), targetFull, StringComparison.OrdinalIgnoreCase) {
            continue
        }
        args.Add("-r")
        args.Add(sibling)
    }

    run := RunProcess(toolchain.IlVerifyPath, args, workingDirectory, 60000, toolchain.DotnetRoot)
    combined := run.Stdout + "\n" + run.Stderr

    hasSummary := combined.Contains("Error(s) Verifying") || (combined.Contains("Classes and Methods in ") && combined.Contains(" Verified."))
    findings := new List<IlVerifyFinding>()

    if !hasSummary {
        if combined.Contains("at ILVerify.") || combined.Contains("at Internal.IL.") {
            crashName := ExtractExceptionName(combined)
            return new IlVerifyResult(false, "", crashName, findings, combined)
        }
        return new IlVerifyResult(false, "ilverify failed to run on " + targetDll + ":\n" + combined, "", findings, combined)
    }

    for rawLine in combined.Split('\n') {
        line := rawLine.Trim()
        if line.Contains("[IL]: Error [") {
            code := ExtractBracketValue(line, "[IL]: Error [")
            findings.Add(new IlVerifyFinding("IL:" + code, line, line))
        } else if line.Contains("[MD]: Error:") {
            detailIdx := line.IndexOf("[MD]: Error:")
            detail := line.Substring(detailIdx + 12).Trim()
            findings.Add(new IlVerifyFinding("MD", detail, line))
        }
    }

    verifiedClean := findings.Count == 0 && combined.Contains(" Verified.")
    return new IlVerifyResult(verifiedClean, "", "", findings, combined)
}

// ─── MICRO-PROJECT PROBE EXECUTION & RATCHET ASSERTIONS ───────────────────────────────────────

func ExecuteProbe(caseId: string, source: string, expectedOutput: string): ProbeResult {
    toolchain := TortureToolchain.Current()
    tempDir := Path.Combine(Path.GetTempPath(), "nsharp-ilv-matrix-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(tempDir)
    try {
        File.WriteAllText(
            Path.Combine(tempDir, "project.yml"),
            "name: Probe\nversion: 1.0.0\nbackend: il\noutputType: exe\ntargetFramework: net10.0\n"
        )
        File.WriteAllText(Path.Combine(tempDir, "Program.nl"), source)

        outDir := Path.Combine(tempDir, "out")
        buildArgs := new List<string>()
        buildArgs.Add(toolchain.CliDllPath)
        buildArgs.Add("build")
        buildArgs.Add("-o")
        buildArgs.Add(outDir)

        buildRun := RunProcess("dotnet", buildArgs, tempDir, 120000, toolchain.DotnetRoot)
        buildCombined := buildRun.Stdout + "\n" + buildRun.Stderr
        probeDll := Path.Combine(outDir, "Probe.dll")

        if buildRun.ExitCode != 0 || !File.Exists(probeDll) {
            return new ProbeResult(caseId, false, buildRun.ExitCode, buildCombined, null, false, -1, "", "", expectedOutput, "BUILD_FAIL")
        }

        ilv := RunIlVerify(toolchain, probeDll, tempDir)
        if ilv.ToolError != "" {
            throw new InvalidOperationException("ilverify misconfiguration for case '" + caseId + "': " + ilv.ToolError)
        }

        runArgs := new List<string>()
        runArgs.Add(probeDll)
        execRun := RunProcess("dotnet", runArgs, tempDir, 60000, toolchain.DotnetRoot)

        runtimeOk := execRun.ExitCode == 0 && execRun.Stdout.Trim() == expectedOutput
        classification := "PASS"
        if !ilv.VerifiedClean {
            classification = "ILVERIFY_FAIL"
        } else if !runtimeOk {
            classification = "RUNTIME_FAIL"
        }

        return new ProbeResult(
            caseId,
            true,
            buildRun.ExitCode,
            buildCombined,
            ilv,
            true,
            execRun.ExitCode,
            execRun.Stdout,
            execRun.Stderr,
            expectedOutput,
            classification
        )
    } finally {
        if Directory.Exists(tempDir) {
            Directory.Delete(tempDir, true)
        }
    }
}

// ACTIVE GREEN contract: must build cleanly, pass `ilverify` with zero findings, and execute
// cleanly with the exact expected output.
func AssertGreenProbe(caseId: string, source: string, expectedOutput: string) {
    result := ExecuteProbe(caseId, source, expectedOutput)
    assert result.Classification == "PASS", "ACTIVE GREEN probe failed!\n" + result.DiagnosticReport()
}

// KNOWN DEBT exact-match ratchet: pins the exact observed failure mode (`BUILD_FAIL`,
// `ILVERIFY_FAIL`, or `RUNTIME_FAIL`) citing its tracking issue. Fails loudly if a case starts
// passing (prompting immediate promotion to ACTIVE GREEN) or changes failure class.
func AssertKnownDebtRatchet(entry: DebtEntry, source: string, expectedOutput: string) {
    result := ExecuteProbe(entry.CaseId, source, expectedOutput)
    if result.Classification == "PASS" {
        assert false, "DEBT PAID! Case '" + entry.CaseId + "' (" + entry.Issue + ") now passes build + ilverify + execution (was '" + entry.ExpectedStatus + "'). Remove it from KnownDebt and promote it to ACTIVE GREEN!\n" + result.DiagnosticReport()
    }
    assert result.Classification == entry.ExpectedStatus, "DEBT RATCHET MISMATCH for '" + entry.CaseId + "' (" + entry.Issue + "): expected '" + entry.ExpectedStatus + "', observed '" + result.Classification + "' (" + entry.Note + ").\n" + result.DiagnosticReport()
}
