namespace NSharpLang.ScalingAndSoundnessGuards.Tests

import System
import System.Collections.Generic
import System.Diagnostics
import System.IO
import System.Text
import NSharpLang.Compiler
import NSharpLang.Compiler.Ast
import NSharpLang.Compiler.Columnar
import NSharpLang.Compiler.Performance

// Shared in-process compiler & child-process harness for issue #505 guards.
//
// In-process analysis reuses a single SharedReferenceMetadata snapshot across all tests so
// semantic + systems checks finish in milliseconds and allocation measurements isolate parse +
// analyze work instead of repeated reference-assembly loading.
class SharedGuardState {
    private static readonly s_lock: object = new object()
    private static s_seedAnalyzer: Analyzer? = null
    private static s_metadata: SharedReferenceMetadata? = null

    static func Metadata(): SharedReferenceMetadata {
        lock s_lock {
            if s_metadata == null {
                seed := new Analyzer()
                seed.LoadSystemAssemblies()
                s_seedAnalyzer = seed
                s_metadata = seed.ReferenceMetadata
            }

            meta := s_metadata
            if meta == null {
                throw new InvalidOperationException("Failed to initialize SharedReferenceMetadata.")
            }

            return meta
        }
    }
}

class GuardAnalysisOutcome {
    ParseErrorSummary: string
    DiagnosticSummary: string
    ErrorCount: int

    constructor(parseErrorSummary: string, diagnosticSummary: string, errorCount: int) {
        ParseErrorSummary = parseErrorSummary
        DiagnosticSummary = diagnosticSummary
        ErrorCount = errorCount
    }
}

class ChildCheckOutcome {
    TimedOut: bool
    ExitCode: int
    Stdout: string
    Stderr: string

    constructor(timedOut: bool, exitCode: int, stdout: string, stderr: string) {
        TimedOut = timedOut
        ExitCode = exitCode
        Stdout = stdout
        Stderr = stderr
    }

    func CrashedOrTimedOut(): bool {
        if TimedOut {
            return true
        }

        if ExitCode != 0 && ExitCode != 1 {
            return true
        }

        combined := Stdout + "\n" + Stderr
        if combined.Contains("Unhandled exception", StringComparison.OrdinalIgnoreCase) {
            return true
        }

        if combined.Contains("Stack overflow", StringComparison.OrdinalIgnoreCase) {
            return true
        }

        if combined.Contains("Fatal error", StringComparison.OrdinalIgnoreCase) {
            return true
        }

        return false
    }
}

func GuardCreateAnalyzer(): Analyzer {
    analyzer := new Analyzer()
    analyzer.LoadSystemAssemblies(SharedGuardState.Metadata())
    return analyzer
}

func GuardFormatParseErrors(parsed: FileParseAst): string {
    if parsed.Errors.Count == 0 {
        return ""
    }

    sb := new StringBuilder()
    for err in parsed.Errors {
        if sb.Length > 0 {
            sb.Append("; ")
        }
        sb.Append(err.DiagnosticId)
        sb.Append("@")
        sb.Append(err.Line)
        sb.Append(":")
        sb.Append(err.Column)
        sb.Append(" ")
        sb.Append(err.Message)
    }

    return sb.ToString()
}

func GuardAnalyzeSemantic(source: string): GuardAnalysisOutcome {
    parsed := ColumnarParserRecovery.ParseFileAst(source, "guard.nl")
    parseSummary := GuardFormatParseErrors(parsed)
    unit := parsed.CompilationUnit
    if unit == null {
        return new GuardAnalysisOutcome(parseSummary, "<null-unit>", 0)
    }

    analyzer := GuardCreateAnalyzer()
    try {
        result := analyzer.Analyze(unit, "guard.nl", null, source)
        sb := new StringBuilder()
        errorCount := 0
        for err in result.Errors {
            if err.Severity == ErrorSeverity.Error {
                errorCount = errorCount + 1
                if sb.Length > 0 {
                    sb.Append(" | ")
                }
                sb.Append(err.DiagnosticId)
                sb.Append(": ")
                sb.Append(err.Message)
            }
        }

        return new GuardAnalysisOutcome(parseSummary, sb.ToString(), errorCount)
    } finally {
        analyzer.Dispose()
    }
}

func GuardAnalyzeSystems(source: string, stackBudgetBytes: int, allowHotSidecars: bool, sidecarJson: string?): GuardAnalysisOutcome {
    parsed := ColumnarParserRecovery.ParseFileAst(source, "guard.nl")
    parseSummary := GuardFormatParseErrors(parsed)
    unit := parsed.CompilationUnit
    if unit == null {
        return new GuardAnalysisOutcome(parseSummary, "<null-unit>", 0)
    }

    tempDir := Path.Combine(Path.GetTempPath(), "nsharp-guard-sys-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(tempDir)
    analyzer := GuardCreateAnalyzer()
    try {
        filePath := Path.Combine(tempDir, "Program.nl")
        analysis := analyzer.Analyze(unit, filePath, tempDir, source)

        config := ProjectFileParser.CreateDefault("SystemsGuard")
        config.Language.Profile = "systems"
        config.Language.Systems.Mode = "strict"
        config.Language.Systems.AllowHotSidecars = allowHotSidecars
        if stackBudgetBytes > 0 {
            config.Language.Systems.StackBudgetBytes = stackBudgetBytes
        }

        if sidecarJson != null {
            sidecarName := "sidecar.hotsummary.json"
            File.WriteAllText(Path.Combine(tempDir, sidecarName), sidecarJson)
            config.Language.Systems.HotSummaryFiles.Add(sidecarName)
        }

        units := new Dictionary<string, CompilationUnit>()
        units[filePath] = unit
        models := new Dictionary<string, SemanticModel>()
        models[filePath] = analysis.SemanticModel

        systems := new SystemsAnalyzer(tempDir, config)
        report := systems.Analyze(units, null, models, false)

        sb := new StringBuilder()
        errorCount := 0
        for err in analysis.Errors {
            if err.Severity == ErrorSeverity.Error {
                errorCount = errorCount + 1
                if sb.Length > 0 {
                    sb.Append(" | ")
                }
                sb.Append(err.DiagnosticId)
                sb.Append(": ")
                sb.Append(err.Message)
            }
        }

        for finding in report.Findings {
            if string.Equals(finding.Severity, "error", StringComparison.OrdinalIgnoreCase) {
                errorCount = errorCount + 1
                if sb.Length > 0 {
                    sb.Append(" | ")
                }
                sb.Append(finding.Code)
                sb.Append(": ")
                sb.Append(finding.Message)
            }
        }

        return new GuardAnalysisOutcome(parseSummary, sb.ToString(), errorCount)
    } finally {
        analyzer.Dispose()
        if Directory.Exists(tempDir) {
            Directory.Delete(tempDir, true)
        }
    }
}

func GuardRepositoryRoot(): string {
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

func GuardCliDll(): string {
    root := GuardRepositoryRoot()
    cliDll := Path.Combine(Path.Combine(Path.Combine(Path.Combine(Path.Combine(root, "src"), "NSharpLang.Cli"), "bin"), "Debug"), Path.Combine("net10.0", "Cli.dll"))
    if !File.Exists(cliDll) {
        throw new InvalidOperationException("Built Cli.dll not found at: " + cliDll)
    }

    return cliDll
}

func GuardRunNlcCheck(source: string, timeoutMs: int): ChildCheckOutcome {
    tempDir := Path.Combine(Path.GetTempPath(), "nsharp-guard-cli-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(tempDir)
    try {
        projectYml := "name: GuardProbe\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n"
        File.WriteAllText(Path.Combine(tempDir, "project.yml"), projectYml)
        File.WriteAllText(Path.Combine(tempDir, "Program.nl"), source)

        cliDll := GuardCliDll()
        startInfo := new ProcessStartInfo {
            FileName: "dotnet",
            Arguments: "\"" + cliDll + "\" check --project \"" + tempDir + "\""
        }
        startInfo.WorkingDirectory = tempDir
        startInfo.RedirectStandardOutput = true
        startInfo.RedirectStandardError = true
        startInfo.UseShellExecute = false
        startInfo.Environment["NLC_NO_DAEMON"] = "1"

        process := new Process { StartInfo: startInfo }
        process.Start()
        stdoutTask := process.StandardOutput.ReadToEndAsync()
        stderrTask := process.StandardError.ReadToEndAsync()
        if !process.WaitForExit(timeoutMs) {
            process.Kill(true)
            process.WaitForExit()
            process.Dispose()
            return new ChildCheckOutcome(true, -1, "", "Timed out after " + timeoutMs.ToString() + " ms")
        }

        stdout := stdoutTask.Result
        stderr := stderrTask.Result
        exitCode := process.ExitCode
        process.Dispose()
        return new ChildCheckOutcome(false, exitCode, stdout, stderr)
    } finally {
        if Directory.Exists(tempDir) {
            Directory.Delete(tempDir, true)
        }
    }
}

// Measure deterministic managed bytes allocated on the current thread for parsing + analyzing
// `source`. The Analyzer is constructed and attached to SharedReferenceMetadata BEFORE sampling
// so constant metadata-attachment overhead does not flatten asymptotic scaling slopes.
func GuardMeasureParseAndAnalyzeBytes(source: string): long {
    analyzer := GuardCreateAnalyzer()
    try {
        before := GC.GetAllocatedBytesForCurrentThread()
        parsed := ColumnarParserRecovery.ParseFileAst(source, "bench.nl")
        unit := parsed.CompilationUnit
        if unit != null {
            _ = analyzer.Analyze(unit, "bench.nl", null, source)
        }
        after := GC.GetAllocatedBytesForCurrentThread()
        return after - before
    } finally {
        analyzer.Dispose()
    }
}

func GuardMeasureParseOnlyBytes(source: string): long {
    before := GC.GetAllocatedBytesForCurrentThread()
    parsed := ColumnarParserRecovery.ParseFileAst(source, "bench.nl")
    _ = parsed.CompilationUnit
    after := GC.GetAllocatedBytesForCurrentThread()
    return after - before
}

// Measure deterministic managed bytes allocated on the current thread during columnar plan + IL
// emission (`ColumnarProgramInputBuilder.TryBuildMultiFile` + `ColumnarIlEmitter.TryEmitColumnarAssembly`)
// with `workers = 1` so all work executes synchronously on the sampled thread.
func GuardMeasureEmitValidationBytes(source: string): long {
    parsed := ColumnarParserRecovery.ParseFileAst(source, "bench.nl")
    unit := parsed.CompilationUnit
    analyzer := GuardCreateAnalyzer()
    try {
        semanticModel: SemanticModel? = null
        if unit != null {
            analysis := analyzer.Analyze(unit, "bench.nl", null, source)
            semanticModel = analysis.SemanticModel
        }

        sources := new List<string>()
        sources.Add(source)
        fileNames := new List<string>()
        fileNames.Add("bench.nl")
        refs := new List<string>()

        before := GC.GetAllocatedBytesForCurrentThread()
        let program: ColumnarProgramInput = null
        built := ColumnarProgramInputBuilder.TryBuildMultiFile(sources, fileNames, Path.GetTempPath(), out program, 1, null)
        if !built {
            throw new InvalidOperationException("ColumnarProgramInputBuilder.TryBuildMultiFile failed during emit scaling measurement.")
        }
        program.ReferenceMetadata = SharedGuardState.Metadata()
        if semanticModel != null {
            program.SetSemanticModelForFileId(0, semanticModel)
        }
        let assembly: byte[] = null
        emitted := ColumnarIlEmitter.TryEmitColumnarAssembly("GuardEmitBench", "Program", program, false, out assembly, null, refs)
        if !emitted {
            throw new InvalidOperationException("ColumnarIlEmitter.TryEmitColumnarAssembly declined during emit scaling measurement.")
        }
        after := GC.GetAllocatedBytesForCurrentThread()
        return after - before
    } finally {
        analyzer.Dispose()
    }
}
