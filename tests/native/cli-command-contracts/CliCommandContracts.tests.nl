namespace NSharpLang.CliCommandContracts.Tests

import System
import System.Collections.Generic
import System.Diagnostics
import System.IO
import System.IO.Compression
import System.Text
import System.Text.Json


// THE SHIPPED `nlc` COMMAND CONTRACTS, PROVEN AS PROCESSES.
//
// These replace the rows of `tests/CliCommandTests.cs` that the estate CANNOT make. The mechanical
// decode of that file split its 96 bucket-(a) bodies three ways by what they READ: 70 call an
// N#-owned function with in-memory arguments and nothing else, 14 ALSO drive an N#-owned command's
// `Execute` through a console capture, and 12 mix kernel rows with rows driven by a C#-owned entry
// point. The first group went to `src/NSharpLang.Compiler.Core/*.tests.nl`. This
// project is where the second group's console rows land.
//
// WHY THE SPLIT STANDS — AND A CORRECTION TO THE REASON IT WAS FIRST GIVEN. This header used to
// say the split was FORCED, because `Console.SetOut` declined on this emit path with
// `NL103 ... emit.call.static-member-unmodeled: static call 'Console.SetOut' with 1 argument(s) is
// not modeled`. That decline is GONE: re-measured on 2026-09-14 against the tip CLI, a `.tests.nl`
// that saves `Console.Out`, swaps in a `StringWriter`, writes and restores it in a `finally` checks
// clean and passes. The old sentence is left standing nowhere — a stale "measured" claim is worse
// than no claim.
//
// The split stands on MERIT instead, which is the stronger reason anyway. Every row below is about
// something only a process can show — an exit code, or which STREAM a sentence reached — and it
// goes through the SHIPPED CLI rather than an in-process call. The deleted bodies invoked
// `TreeCommand.Execute` directly and so never proved that `nlc tree` REACHES `TreeCommand` at all;
// these rows do.
//
// THE STDERR CLAIMS ARE NOT VACUOUS HERE, AND THAT IS CHECKED. Slice 40 found that
// `nlc check --systems-report` cannot write to stderr at all, which made a whole family of
// `IsNullOrWhiteSpace(stderr)` assertions structurally unfailable. Each silence claim below is
// therefore paired with a NEIGHBOUR on the same command that DOES write to stderr — the
// missing-directory runs — so the pair proves the stream is reachable and the silence is a fact.

// ─── THE SPAWN KERNEL ─────────────────────────────────────────────────────────────────────────
class CliRun {
    ExitCode: int
    Stdout: string
    Stderr: string

    constructor(exitCode: int, stdout: string, stderr: string) {
        ExitCode = exitCode
        Stdout = stdout
        Stderr = stderr
    }
}

// Start a child process, drain BOTH pipes to completion, wait for it, and dispose it. Draining
// before waiting is what keeps a chatty child from deadlocking against a full pipe buffer, and the
// `Dispose` is what guarantees this project leaves no orphan `dotnet` process behind.
func RunProcess(fileName: string, arguments: string, workingDirectory: string): CliRun {
    return RunProcessWithEnvironment(fileName, arguments, workingDirectory, new string[](0), new string[](0))
}

// The same, with variables set in the CHILD's environment block: the one way a row may run a program
// under an environment switch, because this test process's own environment is shared by every row.
func RunProcessWithEnvironment(fileName: string, arguments: string, workingDirectory: string, names: string[], values: string[]): CliRun {
    startInfo := new ProcessStartInfo { FileName: fileName, Arguments: arguments }
    startInfo.WorkingDirectory = workingDirectory
    for index := 0; index < names.Length; index++ {
        startInfo.Environment[names[index]] = values[index]
    }
    startInfo.RedirectStandardOutput = true
    startInfo.RedirectStandardError = true
    startInfo.UseShellExecute = false

    process := new Process { StartInfo: startInfo }
    process.Start()
    stdout := process.StandardOutput.ReadToEnd()
    stderr := process.StandardError.ReadToEnd()
    process.WaitForExit()
    exitCode := process.ExitCode
    process.Dispose()
    return new CliRun(exitCode, stdout, stderr)
}

// ─── FINDING THE BUILT CLI ────────────────────────────────────────────────────────────────────

func CliRepositoryRoot(): string {
    testRootOverride := Environment.GetEnvironmentVariable("NLC_TEST_REPOSITORY_ROOT")
    if !string.IsNullOrWhiteSpace(testRootOverride) {
        directory := Path.GetFullPath(testRootOverride)
        if File.Exists(Path.Combine(directory, "NSharpLang.sln")) && Directory.Exists(Path.Combine(directory, "src")) && Directory.Exists(Path.Combine(directory, "tests")) {
            return directory
        }

        throw new InvalidOperationException("NLC_TEST_REPOSITORY_ROOT does not point to an N# repository: " + directory)
    }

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

func CliDll(): string {
    root := CliRepositoryRoot()
    binDirectory := Path.Combine(Path.Combine(Path.Combine(Path.Combine(root, "src"), "NSharpLang.Cli"), "bin"), "Debug")
    cliDll := Path.Combine(Path.Combine(binDirectory, "net10.0"), "Cli.dll")
    if !File.Exists(cliDll) {
        throw new InvalidOperationException("The built N# CLI was not found beside the repository root.")
    }

    return cliDll
}

func Nlc(arguments: string): CliRun {
    return RunProcess("dotnet", "\"" + CliDll() + "\" " + arguments, Path.GetTempPath())
}

// ─── A TEMPORARY PROJECT ON DISK ──────────────────────────────────────────────────────────────

func NewTempDirectory(prefix: string): string {
    directory := Path.Combine(Path.GetTempPath(), prefix + "-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(directory)
    return directory
}

func MissingDirectoryPath(prefix: string): string {
    return Path.Combine(Path.GetTempPath(), prefix + "-" + Guid.NewGuid().ToString("N"))
}

// ─── READING A JSON ARRAY ─────────────────────────────────────────────────────────────────────
//
// This header used to record that a `JsonElement` INDEXER declines at emit
// (`emit.local.initializer` on `root.GetProperty("a")[0]`). Re-measured on 2026-09-14 against the
// tip CLI, that shape compiles and RUNS: a `.tests.nl` reading `GetProperty("a")[0].GetInt32()`
// passes. Arrays are still walked with `EnumerateArray` below, because that is the spelling
// `tests/native/query-integration` and `tests/native/systems-proof-corpus` already use and one
// spelling across the corpus is worth keeping — but it is a consistency choice now, not a decline.
func ElementAt(items: JsonElement, wanted: int): JsonElement {
    enumerator := items.EnumerateArray()
    seen := 0
    while enumerator.MoveNext() {
        if seen == wanted {
            return enumerator.Current
        }

        seen = seen + 1
    }

    throw new InvalidOperationException("The JSON array has no element at index " + wanted.ToString() + ".")
}

func TextOf(element: JsonElement): string {
    return element.GetString() ?? ""
}

// The envelope reports the project root as a fully-resolved, forward-slashed path. The deleted C#
// compared against a private `NormalizePath` helper that did exactly this substitution.
func NormalizedFullPath(path: string): string {
    return Path.GetFullPath(path).Replace("\\", "/")
}

func EquivalentProcessPath(actual: string, expected: string): bool {
    if actual == expected {
        return true
    }

    if actual.StartsWith("/private/") && actual.Substring(8) == expected {
        return true
    }

    if expected.StartsWith("/private/") && expected.Substring(8) == actual {
        return true
    }

    return false
}

// ═══ THE HELP CONTRACT, ONE ROW PER COMMAND ═══════════════════════════════════════════════════
//
// The deleted C# made this claim once per command, always the same three assertions: exit 0, a
// silent stderr, and the command's own `Usage:` line on stdout. It made them by calling
// `XCommand.Execute(new[] { "--help" })` in process. Here they are made against the real binary,
// so the dispatch from `nlc <name>` to the command is proven too. Six commands migrate in this
// slice; `tidy` and `completion` carry the same row and stay with their still-unmigrated bodies.

test "nlc tree --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("tree --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc tree [options]")
    assert run.Stdout.Contains("N# Dependency Tree")
}

test "nlc clean --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("clean --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc clean [options]")
    assert run.Stdout.Contains("N# Clean")
}

test "nlc env --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("env --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc env [options]")
    assert run.Stdout.Contains("N# Environment Info")
}

test "nlc audit --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("audit --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc audit [options]")
    assert run.Stdout.Contains("N# Security Audit")
}

test "nlc doctor --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("doctor --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc doctor [options]")
    assert run.Stdout.Contains("N# Doctor")
}

test "nlc daemon --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("daemon --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc daemon <command> [options]")
    assert run.Stdout.Contains("N# Workspace Server")
}

// ═══ THE `nlc tree` ENVELOPE ══════════════════════════════════════════════════════════════════
//
// Three deleted bodies —`TreeCommand_ProjectYmlOnly_EmitsStableJsonEnvelope`,
// `_TextUsesOutputMode` and `_JsonError_UsesGlobalErrorEnvelope` — wrote a project.yml to a temp
// directory and read the answer back. They are reproduced whole here, against the real binary.

func WriteTreeProject(directory: string, name: string, dependencies: string) {
    File.WriteAllText(
        Path.Combine(directory, "project.yml"),
        "name: " + name + "\n" + "entry: Program.nl\n" + "outputType: exe\n" + "targetFramework: net10.0\n" + "\n" + dependencies
    )
    File.WriteAllText(Path.Combine(directory, "Program.nl"), "func Main() {\n    print \"ok\"\n}\n")
}

func TreeDependenciesBlock(): string {
    return "dependencies:\n" + "  - framework: Microsoft.AspNetCore.App\n" + "  - nuget: Serilog\n" + "    version: 3.1.1\n" + "  - nuget: serilog\n" + "    version: 9.9.9\n"
}

test "nlc tree --json over a project.yml emits the versioned envelope and deduplicates dependencies" {
    directory := NewTempDirectory("nsharp-tree")
    try {
        WriteTreeProject(directory, "TreeContract", TreeDependenciesBlock())

        run := Nlc("tree --project \"" + directory + "\" --json")
        assert run.ExitCode == 0
        assert run.Stderr.Trim().Length == 0

        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 2
        assert TextOf(root.GetProperty("command")) == "tree"
        assert root.GetProperty("ok").GetBoolean()
        assert TextOf(root.GetProperty("projectRoot")) == NormalizedFullPath(directory)
        assert TextOf(root.GetProperty("project").GetProperty("source")) == "project.yml"
        assert !root.GetProperty("capabilities").GetProperty("transitiveNuGetDependencies").GetBoolean()

        dependencies := root.GetProperty("dependencies")
        assert dependencies.GetArrayLength() == 2
        first := ElementAt(dependencies, 0)
        second := ElementAt(dependencies, 1)
        assert TextOf(first.GetProperty("kind")) == "framework"
        assert TextOf(first.GetProperty("name")) == "Microsoft.AspNetCore.App"
        assert TextOf(second.GetProperty("kind")) == "nuget"
        assert TextOf(second.GetProperty("name")) == "Serilog"
        assert TextOf(second.GetProperty("version")) == "3.1.1"

        assert root.GetProperty("transitiveDependencies").GetArrayLength() == 0
        assert root.GetProperty("summary").GetProperty("direct").GetInt32() == 2
        limitation := TextOf(ElementAt(root.GetProperty("limitations"), 0))
        assert limitation.Contains("direct runtime dependencies")
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc tree takes the LAST parseable --depth, and a depth of zero empties the tree" {
    directory := NewTempDirectory("nsharp-tree-depth")
    try {
        WriteTreeProject(directory, "TreeContract", TreeDependenciesBlock())

        run := Nlc("tree --project \"" + directory + "\" --depth bad --depth 0 --json")
        assert run.ExitCode == 0
        assert run.Stderr.Trim().Length == 0

        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("maxDepth").GetInt32() == 0
        assert root.GetProperty("dependencies").GetArrayLength() == 0
        assert root.GetProperty("summary").GetProperty("direct").GetInt32() == 0
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc tree without --json renders text and emits no JSON envelope at all" {
    directory := NewTempDirectory("nsharp-tree-text")
    try {
        WriteTreeProject(directory, "TreeText", "dependencies:\n  - nuget: Serilog\n    version: 3.1.1\n")

        run := Nlc("tree --project \"" + directory + "\"")
        assert run.ExitCode == 0
        assert run.Stderr.Trim().Length == 0
        assert run.Stdout.Contains("TreeText (net10.0)")
        assert run.Stdout.Contains("Serilog@3.1.1 [nuget]")
        assert !run.Stdout.Contains("\"command\"")
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc tree --json over a missing directory uses the global error envelope and exits 1" {
    missing := MissingDirectoryPath("nsharp-tree-missing")

    run := Nlc("tree --project \"" + missing + "\" --json")
    assert run.ExitCode == 1
    assert run.Stderr.Trim().Length == 0

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("schemaVersion").GetInt32() == 1
    assert TextOf(root.GetProperty("command")) == "tree"
    assert !root.GetProperty("ok").GetBoolean()
    assert TextOf(root.GetProperty("projectRoot")) == NormalizedFullPath(missing)
    errorMessage := TextOf(root.GetProperty("error").GetProperty("message"))
    assert errorMessage.Contains("Project directory not found")
    document.Dispose()
}

// ═══ THE `nlc env` ENVELOPE ═══════════════════════════════════════════════════════════════════

test "nlc env renders text by default and names both versions it reports" {
    run := Nlc("env")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("nlc version:")
    assert run.Stdout.Contains("dotnet version:")
    assert !run.Stdout.Contains("\"command\"")
}

test "nlc env --json emits the versioned envelope with all eight reported facts present" {
    run := Nlc("env --json")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("schemaVersion").GetInt32() == 2
    assert TextOf(root.GetProperty("command")) == "env"
    assert root.GetProperty("ok").GetBoolean()

    // The deleted C# asked `TryGetProperty(name, out _)` eight times and threw the value away.
    // Asking for the property outright is the same claim with a better failure: a missing key
    // names itself instead of failing an anonymous boolean.
    assert root.GetProperty("nlcVersion").ValueKind == JsonValueKind.String
    assert root.GetProperty("dotnetVersion").ValueKind == JsonValueKind.String
    assert root.GetProperty("runtime").ValueKind == JsonValueKind.String
    assert root.GetProperty("os").ValueKind == JsonValueKind.String
    assert root.GetProperty("arch").ValueKind == JsonValueKind.String
    assert root.GetProperty("nugetCachePath").ValueKind == JsonValueKind.String
    assert root.GetProperty("nsharpBinPath").ValueKind == JsonValueKind.String
    assert root.GetProperty("nsharpPackageCachePath").ValueKind == JsonValueKind.String
    document.Dispose()
}

// ═══ THE STDERR ROUTES, WHICH ARE ALSO THE ANTI-VACUITY CONTROLS ══════════════════════════════
//
// Every `err=0` row above is only meaningful if this command family CAN write to stderr. These
// four rows are the proof that it can, and they are the whole of two deleted bodies —
// `AuditCommand_MissingProjectDirectory_ReturnsHelpfulMessage` and
// `AuditCommand_NoCsproj_ReturnsHelpfulMessage` — plus the two `nlc clean` runs the deleted
// `CleanCommandKernels_SummarizesOptions` made at its tail.

test "nlc audit over a missing directory writes its remedy to STDERR, leaves stdout empty, exits 1" {
    missing := MissingDirectoryPath("nsharp-audit-missing")

    run := Nlc("audit --project \"" + missing + "\"")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Project directory not found: " + missing)
}

test "nlc audit over a directory with no csproj writes its remedy to STDERR and exits 1" {
    directory := NewTempDirectory("nsharp-audit-no-csproj")
    try {
        run := Nlc("audit --project \"" + directory + "\"")

        assert run.ExitCode == 1
        assert run.Stdout.Trim().Length == 0
        assert run.Stderr.Contains("No .csproj file found. Run 'nlc init' to create one.")
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc clean over a missing directory writes its remedy to STDERR and exits 1" {
    missing := MissingDirectoryPath("nsharp-clean-missing")

    run := Nlc("clean --project \"" + missing + "\"")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Project directory not found: " + missing)
}

test "nlc clean over an artifact-free directory reports so on STDOUT and exits 0" {
    directory := NewTempDirectory("nsharp-clean-empty")
    try {
        run := Nlc("clean --project \"" + directory + "\"")

        assert run.ExitCode == 0
        assert run.Stderr.Trim().Length == 0
        assert run.Stdout.Contains("No build artifacts found under " + directory + ".")
    } finally {
        Directory.Delete(directory, true)
    }
}

// ═══ THE TOP-LEVEL DISPATCH ═══════════════════════════════════════════════════════════════════
//
// The tail of `ProgramCommandKernels_SummarizesTopLevelCommands`. The deleted body reached
// `NSharpLang.Cli.Program.Execute` BY REFLECTION — `GetMethod("Execute", Static | Public |
// NonPublic).Invoke(...)` — which is exactly the reflective binding the AOT single-binary end
// state forbids. Spawning the binary answers the same questions without it.

test "nlc help exits 0 and writes a version-stamped header to stdout" {
    run := Nlc("help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.StartsWith("N# Compiler (nlc) ")
    assert run.Stdout.Contains("Usage: nlc <command> [options]")
    assert run.Stdout.Contains("Build & Run:")
    assert run.Stdout.Contains("Common Workflows:")
}

test "nlc --version writes one line whose text nlc help repeats in its header" {
    versionRun := Nlc("--version")

    assert versionRun.ExitCode == 0
    assert versionRun.Stderr.Trim().Length == 0
    assert versionRun.Stdout.StartsWith("nlc ")

    version := versionRun.Stdout.Trim().Substring(4)
    assert version.Length > 0

    helpRun := Nlc("help")
    assert helpRun.Stdout.StartsWith("N# Compiler (nlc) " + version)
}

test "an UPPERCASE command still dispatches, so the command name is case-insensitive" {
    run := Nlc("BUILD --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc build")
}

test "an unknown command exits 1 and writes one Error: line to STDERR, lowercased" {
    // The deleted body pinned the lowercasing implicitly, by comparing against the kernel called
    // with `"frobnicate"` while passing `"FROBNICATE"` on the command line. It is explicit here.
    run := Nlc("FROBNICATE")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Trim() == "Error: Unknown command: frobnicate. Run 'nlc help' to see available commands."
}

test "nlc query help exits 0, and an unknown query subcommand exits 1 through stderr" {
    helpRun := Nlc("query help")
    assert helpRun.ExitCode == 0
    assert helpRun.Stderr.Trim().Length == 0
    assert helpRun.Stdout.Contains("Usage: nlc query <command> [options]")

    unknownRun := Nlc("query wat")
    assert unknownRun.ExitCode == 1
    assert unknownRun.Stdout.Trim().Length == 0
    assert unknownRun.Stderr.Trim() == "Error: Unknown query subcommand: wat. Run 'nlc query help' for usage."
}

// ═══ SLICE 43: SEVEN MORE COMMANDS' HELP CONTRACTS ════════════════════════════════════════════
//
// The same three claims per command — exit 0, a silent stderr, the command's own `Usage:` line on
// stdout — for the seven whose kernel bodies migrate to the estate this slice. SIX of the seven
// were previously proven by an IN-PROCESS `XCommand.Execute(["--help"])` call, and THREE of those
// six still reach commands that are `.cs` files in `src/NSharpLang.Cli/Commands/` — `LintCommand`,
// `WatchCommand` and `DocCommand`; `CheckCommand`, `FixCommand` and `TidyCommand` are now
// N#-owned. So these rows are the only thing in the repository that proves `nlc check` dispatches
// to its N# owner at all. The seventh, `format`, had no command wrapper in the deleted body at all
// — it went through the top-level dispatcher.

test "nlc check --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("check --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc check [options] [project-dir]")
    assert run.Stdout.Contains("N# Type Check")
    assert run.Stdout.Contains("--json")
    assert run.Stdout.Contains("--text")
    assert run.Stdout.Contains("--backend")
    assert run.Stdout.Contains("Compilation backend: il")
    assert run.Stdout.Contains("--project")
    assert run.Stdout.Contains("--help")
}

test "nlc check -h and check help both reach the help route" {
    shortRun := Nlc("check -h")
    wordRun := Nlc("check help")

    assert shortRun.ExitCode == 0
    assert shortRun.Stderr.Trim().Length == 0
    assert shortRun.Stdout.Contains("Usage: nlc check [options] [project-dir]")
    assert wordRun.ExitCode == 0
    assert wordRun.Stderr.Trim().Length == 0
    assert wordRun.Stdout.Contains("Usage: nlc check [options] [project-dir]")
}

test "nlc fix --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("fix --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc fix [options] [project-dir]")
    assert run.Stdout.Contains("N# Auto-Fix")
}

// ═══ THE N# FIX OWNER, PROVEN THROUGH THE SHIPPED PROCESS ═════════════════════════════════════
//
// These process rows replace every assertion in `tests/FixCommandTests.cs`. The deleted file
// called `FixCommand.Execute` behind Console.SetOut/SetError, which could neither prove CLI
// dispatch nor observe the emitted streams on the IL path. Each successor below invokes the
// shipped `nlc fix`, checks the exit code and the stream bytes, and inspects the same JSON/edit
// fields before removing its temporary project.
//
// Mapping: the first row covers ShortHelpFlag_ShowsHelp, HelpSubcommand_ShowsHelp,
// Help_DocumentsAllOptions and Help_DocumentsIncludeReviewNeeded; the empty/dry/apply rows cover
// DryRun_EmptyProject_ExitCodeZero, DryRun_WithFixes_ExitCodeOneAndOkFalse,
// DryRun_DoesNotModifyFiles, Apply_ModifiesFiles and Apply_JsonEnvelope_ReportsFixesApplied;
// targeting/error/text/multi-file rows cover the corresponding FileFlag, MissingProject and text
// tests; the envelope/edit/safety rows cover the structure, CRLF, safety and text-skipped tests;
// the final exact-edit row covers all four coordinate helpers and the last-line preflight.

test "nlc fix help routes preserve the documented options and help stream" {
    shortRun := Nlc("fix -h")
    wordRun := Nlc("fix help")
    longRun := Nlc("fix --help")

    assert shortRun.ExitCode == 0
    assert wordRun.ExitCode == 0
    assert longRun.ExitCode == 0
    assert shortRun.Stderr.Length == 0
    assert wordRun.Stderr.Length == 0
    assert longRun.Stderr.Length == 0
    assert shortRun.Stdout.Contains("Usage: nlc fix [options] [project-dir]")
    assert wordRun.Stdout.Contains("Usage: nlc fix [options] [project-dir]")
    assert longRun.Stdout.Contains("N# Auto-Fix")
    assert longRun.Stdout.Contains("--json")
    assert longRun.Stdout.Contains("--text")
    assert longRun.Stdout.Contains("--project")
    assert longRun.Stdout.Contains("--file")
    assert longRun.Stdout.Contains("--dry-run")
    assert longRun.Stdout.Contains("--include-review-needed")
    assert longRun.Stdout.EndsWith(Environment.NewLine)
}

test "nlc fix reports both NL209 alternatives as non-applying suggestions" {
    directory := NewTempDirectory("nlc-fix-ambiguous-bare-name")
    source := "namespace Probe\n\nfunc Foo(): string => \"free\"\n\nclass Widget {\n    func Foo(): string => \"member\"\n    func Run(): string => Foo()\n}\n"
    path := Path.Combine(directory, "Program.nl")
    File.WriteAllText(Path.Combine(directory, "project.yml"), "name: AmbiguousBareName\nversion: 1.0.0\noutputType: library\ntargetFramework: net10.0\n")
    File.WriteAllText(path, source)
    try {
        run := NlcIn(directory, "fix --dry-run")

        assert run.ExitCode == 0
        assert run.Stderr.Length == 0
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("dryRun").GetBoolean()
        assert root.GetProperty("filesModified").GetInt32() == 0
        assert root.GetProperty("results").GetArrayLength() == 2
        assert root.GetProperty("fixesApplied").GetArrayLength() == 0

        results := root.GetProperty("results")
        memberFix := ElementAt(results, 0)
        freeFix := ElementAt(results, 1)
        assert TextOf(memberFix.GetProperty("diagnostic")) == "NL209"
        assert TextOf(memberFix.GetProperty("title")) == "Call the member with this.Foo(...)"
        assert TextOf(memberFix.GetProperty("safety")) == "suggestionOnly"
        assert TextOf(ElementAt(memberFix.GetProperty("edits"), 0).GetProperty("newText")) == "this."
        assert TextOf(freeFix.GetProperty("diagnostic")) == "NL209"
        assert TextOf(freeFix.GetProperty("title")) == "Call the free function with Probe.Foo(...)"
        assert TextOf(freeFix.GetProperty("safety")) == "suggestionOnly"
        assert TextOf(ElementAt(freeFix.GetProperty("edits"), 0).GetProperty("newText")) == "Probe.Foo"
        document.Dispose()
        assert File.ReadAllText(path) == source

        qualifiedSource := "namespace Probe\n\nfunc Foo(): string => \"free\"\n\nclass Widget {\n    func Foo(): string => \"member\"\n    func Member(): string => this.Foo()\n    func Free(): string => Probe.Foo()\n}\n"
        File.WriteAllText(path, qualifiedSource)
        check := NlcIn(directory, "check --json")
        assert check.ExitCode == 0
        assert check.Stderr.Length == 0
        checkDocument := JsonDocument.Parse(check.Stdout)
        assert checkDocument.RootElement.GetProperty("ok").GetBoolean()
        assert checkDocument.RootElement.GetProperty("results").GetArrayLength() == 0
        checkDocument.Dispose()
        assert File.ReadAllText(path) == qualifiedSource

        globalSource := "func Foo(): string => \"free\"\n\nclass Widget {\n    func Foo(): string => \"member\"\n    func Run(): string => Foo()\n}\n"
        File.WriteAllText(path, globalSource)
        globalFix := NlcIn(directory, "fix --dry-run")
        assert globalFix.ExitCode == 0
        assert globalFix.Stderr.Length == 0
        globalDocument := JsonDocument.Parse(globalFix.Stdout)
        globalResults := globalDocument.RootElement.GetProperty("results")
        assert globalResults.GetArrayLength() == 2
        assert TextOf(ElementAt(globalResults, 1).GetProperty("title")) == "Call the free function with Program.Foo(...)"
        assert TextOf(ElementAt(globalResults, 1).GetProperty("edits")[0].GetProperty("newText")) == "Program.Foo"
        globalDocument.Dispose()

        globallyQualifiedSource := "func Foo(): string => \"free\"\n\nclass Widget {\n    func Foo(): string => \"member\"\n    func Member(): string => this.Foo()\n    func Free(): string => Program.Foo()\n}\n"
        File.WriteAllText(path, globallyQualifiedSource)
        globalCheck := NlcIn(directory, "check --json")
        assert globalCheck.ExitCode == 0
        assert globalCheck.Stderr.Length == 0
        globalCheckDocument := JsonDocument.Parse(globalCheck.Stdout)
        assert globalCheckDocument.RootElement.GetProperty("ok").GetBoolean()
        globalCheckDocument.Dispose()
        globalBuild := NlcIn(directory, "build")
        assert globalBuild.ExitCode == 0, globalBuild.Stdout + globalBuild.Stderr
        assert globalBuild.Stderr.Length == 0

        staticSource := "namespace Probe\n\nfunc Foo(): string => \"free\"\n\nclass Widget {\n    static func Foo(): string => \"member\"\n    static func Run(): string => Foo()\n}\n"
        File.WriteAllText(path, staticSource)
        staticFix := NlcIn(directory, "fix --dry-run")
        assert staticFix.ExitCode == 0
        assert staticFix.Stderr.Length == 0
        staticDocument := JsonDocument.Parse(staticFix.Stdout)
        staticResults := staticDocument.RootElement.GetProperty("results")
        assert staticResults.GetArrayLength() == 2
        assert TextOf(ElementAt(staticResults, 0).GetProperty("title")) == "Call the member with Probe.Widget.Foo(...)"
        assert TextOf(ElementAt(staticResults, 0).GetProperty("edits")[0].GetProperty("newText")) == "Probe.Widget.Foo"
        staticDocument.Dispose()

        staticQualifiedSource := "namespace Probe\n\nfunc Foo(): string => \"free\"\n\nclass Widget {\n    static func Foo(): string => \"member\"\n    static func Run(): string => Probe.Widget.Foo()\n}\n"
        File.WriteAllText(path, staticQualifiedSource)
        staticCheck := NlcIn(directory, "check --json")
        assert staticCheck.ExitCode == 0
        assert staticCheck.Stderr.Length == 0
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc fix uses value spellings for a bare field read collision" {
    directory := NewTempDirectory("nlc-fix-ambiguous-field-read")
    source := "namespace Probe\n\nfunc Foo(): string => \"free\"\n\nclass Widget {\n    Foo: string = \"member\"\n    func Read(): string {\n        value := Foo\n        return value\n    }\n}\n"
    path := Path.Combine(directory, "Program.nl")
    File.WriteAllText(Path.Combine(directory, "project.yml"), "name: AmbiguousFieldRead\nversion: 1.0.0\noutputType: library\ntargetFramework: net10.0\n")
    File.WriteAllText(path, source)
    try {
        run := NlcIn(directory, "fix --dry-run")
        assert run.ExitCode == 0
        assert run.Stderr.Length == 0
        document := JsonDocument.Parse(run.Stdout)
        results := document.RootElement.GetProperty("results")
        assert results.GetArrayLength() == 2
        memberFix := ElementAt(results, 0)
        freeFix := ElementAt(results, 1)
        assert TextOf(memberFix.GetProperty("title")) == "Use the member this.Foo"
        assert TextOf(ElementAt(memberFix.GetProperty("edits"), 0).GetProperty("newText")) == "this."
        assert TextOf(freeFix.GetProperty("title")) == "Use the free-function group Probe.Foo"
        assert TextOf(ElementAt(freeFix.GetProperty("edits"), 0).GetProperty("newText")) == "Probe.Foo"
        document.Dispose()
        assert File.ReadAllText(path) == source
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc fix empty dry run emits the versioned zero-work JSON envelope" {
    directory := NewTempDirectory("nlc-fix-empty")
    try {
        run := NlcIn(directory, "fix --dry-run")

        assert run.ExitCode == 0
        assert run.Stderr.Length == 0
        assert !run.Stdout.EndsWith(Environment.NewLine)
        assert run.Stdout.StartsWith("{\n  \"schemaVersion\": 2,\n  \"command\": \"fix\",\n  \"projectRoot\": \"")
        assert run.Stdout.Contains("\",\n  \"dryRun\": true,\n  \"includeReviewNeeded\": false,\n  \"ok\": true,\n  \"filesModified\": 0,\n  \"results\": [],\n  \"fixesApplied\": []\n}")
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 2
        assert TextOf(root.GetProperty("command")) == "fix"
        assert EquivalentProcessPath(TextOf(root.GetProperty("projectRoot")), NormalizedFullPath(directory))
        assert root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("dryRun").GetBoolean()
        assert root.GetProperty("filesModified").GetInt32() == 0
        assert root.GetProperty("results").GetArrayLength() == 0
        assert root.GetProperty("fixesApplied").GetArrayLength() == 0
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc fix dry run discovers fixes without writing and apply commits them atomically" {
    directory := NewTempDirectory("nlc-fix-apply")
    try {
        source := "func Main() {\n    sb := new StringBuilder()\n}\n"
        path := Path.Combine(directory, "Program.nl")
        File.WriteAllText(path, source)

        dryRun := NlcIn(directory, "fix --dry-run")
        assert dryRun.ExitCode == 1
        assert dryRun.Stderr.Length == 0
        assert !dryRun.Stdout.EndsWith(Environment.NewLine)
        dryDocument := JsonDocument.Parse(dryRun.Stdout)
        dryRoot := dryDocument.RootElement
        assert !dryRoot.GetProperty("ok").GetBoolean()
        assert dryRoot.GetProperty("dryRun").GetBoolean()
        assert dryRoot.GetProperty("filesModified").GetInt32() > 0
        assert dryRoot.GetProperty("fixesApplied").GetArrayLength() > 0
        dryDocument.Dispose()
        assert File.ReadAllText(path) == source

        applied := NlcIn(directory, "fix")
        assert applied.ExitCode == 0
        assert applied.Stderr.Length == 0
        assert !applied.Stdout.EndsWith(Environment.NewLine)
        appliedDocument := JsonDocument.Parse(applied.Stdout)
        appliedRoot := appliedDocument.RootElement
        assert TextOf(appliedRoot.GetProperty("command")) == "fix"
        assert appliedRoot.GetProperty("ok").GetBoolean()
        assert appliedRoot.GetProperty("fixesApplied").GetArrayLength() > 0
        appliedDocument.Dispose()
        assert File.ReadAllText(path) != source
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc fix file targeting, missing files and missing projects preserve JSON and text errors" {
    directory := NewTempDirectory("nlc-fix-target")
    try {
        File.WriteAllText(Path.Combine(directory, "A.nl"), "func A() {\n    x := new StringBuilder()\n}\n")
        File.WriteAllText(Path.Combine(directory, "B.nl"), "func B() {\n    y := new StringBuilder()\n}\n")

        targeted := NlcIn(directory, "fix --file A.nl --dry-run")
        assert targeted.ExitCode == 1
        targetDocument := JsonDocument.Parse(targeted.Stdout)
        targetFixes := targetDocument.RootElement.GetProperty("fixesApplied")
        assert targetFixes.GetArrayLength() > 0
        targetEnumerator := targetFixes.EnumerateArray()
        while targetEnumerator.MoveNext() {
            assert TextOf(targetEnumerator.Current.GetProperty("file")) == "A.nl"
        }
        targetDocument.Dispose()

        missingFile := NlcIn(directory, "fix --file DoesNotExist.nl")
        assert missingFile.ExitCode == 1
        assert missingFile.Stderr.Length == 0
        missingFileDocument := JsonDocument.Parse(missingFile.Stdout)
        assert !missingFileDocument.RootElement.GetProperty("ok").GetBoolean()
        assert TextOf(missingFileDocument.RootElement.GetProperty("error").GetProperty("message")).Contains("File not found")
        missingFileDocument.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }

    projectDirectory := NewTempDirectory("nlc-fix-project-file")
    sourceDirectory := Path.Combine(projectDirectory, "src")
    Directory.CreateDirectory(sourceDirectory)
    try {
        File.WriteAllText(Path.Combine(sourceDirectory, "Program.nl"), "func Main() {\n    sb := new StringBuilder()\n}\n")
        run := Nlc("fix --project \"" + projectDirectory + "\" --file src/Program.nl --dry-run")

        assert run.ExitCode == 1, run.Stdout + run.Stderr
        assert run.Stderr.Length == 0, run.Stderr
        assert !run.Stdout.EndsWith(Environment.NewLine), run.Stdout
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert EquivalentProcessPath(TextOf(root.GetProperty("projectRoot")), NormalizedFullPath(projectDirectory))
        assert root.GetProperty("filesModified").GetInt32() == 1
        assert root.GetProperty("results").GetArrayLength() == 1
        assert root.GetProperty("fixesApplied").GetArrayLength() == 1
        assert TextOf(ElementAt(root.GetProperty("fixesApplied"), 0).GetProperty("file")) == "src/Program.nl"
        document.Dispose()
    } finally {
        Directory.Delete(projectDirectory, true)
    }

    missing := MissingDirectoryPath("nlc-fix-missing")
    jsonError := Nlc("fix --project \"" + missing + "\"")
    assert jsonError.ExitCode == 1
    assert jsonError.Stderr.Length == 0
    assert !jsonError.Stdout.EndsWith(Environment.NewLine)
    errorDocument := JsonDocument.Parse(jsonError.Stdout)
    assert !errorDocument.RootElement.GetProperty("ok").GetBoolean()
    assert EquivalentProcessPath(TextOf(errorDocument.RootElement.GetProperty("projectRoot")), NormalizedFullPath(missing))
    assert TextOf(errorDocument.RootElement.GetProperty("error").GetProperty("message")).Contains("Directory not found")
    errorDocument.Dispose()

    textError := Nlc("fix --project \"" + missing + "\" --text")
    assert textError.ExitCode == 1
    assert textError.Stdout.Length == 0
    assert textError.Stderr.Contains("Directory not found: " + missing)
    assert textError.Stderr.EndsWith(Environment.NewLine)
}

test "nlc fix text mode, multi-file output and edit details retain their contracts" {
    empty := NewTempDirectory("nlc-fix-text-empty")
    try {
        noFiles := NlcIn(empty, "fix --text")
        assert noFiles.ExitCode == 0
        assert noFiles.Stdout.Length == 0
        assert noFiles.Stderr.Contains("No .nl files found.")
        assert noFiles.Stderr.EndsWith(Environment.NewLine)
    } finally {
        Directory.Delete(empty, true)
    }

    directory := NewTempDirectory("nlc-fix-text")
    try {
        source := "func Main() {\n    sb := new StringBuilder()\n}\n"
        File.WriteAllText(Path.Combine(directory, "A.nl"), source)
        File.WriteAllText(Path.Combine(directory, "B.nl"), source.Replace("Main", "Other"))

        dryText := NlcIn(directory, "fix --dry-run --text")
        assert dryText.ExitCode == 1
        assert dryText.Stdout.Length == 0
        assert dryText.Stderr.Contains("Would fix")
        assert dryText.Stderr.EndsWith(Environment.NewLine)

        applyText := NlcIn(directory, "fix --text")
        assert applyText.ExitCode == 0
        assert applyText.Stdout.Length == 0
        assert applyText.Stderr.Contains("Fixed")
        assert applyText.Stderr.EndsWith(Environment.NewLine)
    } finally {
        Directory.Delete(directory, true)
    }

    multi := NewTempDirectory("nlc-fix-multi")
    try {
        source := "func Main() {\n    sb := new StringBuilder()\n}\n"
        File.WriteAllText(Path.Combine(multi, "A.nl"), source)
        File.WriteAllText(Path.Combine(multi, "B.nl"), source.Replace("Main", "Other"))
        run := NlcIn(multi, "fix --dry-run")
        assert run.ExitCode == 1
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert TextOf(root.GetProperty("projectRoot")).Contains("/")
        assert !TextOf(root.GetProperty("projectRoot")).Contains("\\")
        fixes := root.GetProperty("fixesApplied")
        assert fixes.GetArrayLength() >= 2
        distinctFiles := new List<string>()
        enumerator := fixes.EnumerateArray()
        while enumerator.MoveNext() {
            entry := enumerator.Current
            fileValue := entry.GetProperty("file")
            assert entry.GetProperty("diagnostic").ValueKind == JsonValueKind.String
            assert entry.GetProperty("title").ValueKind == JsonValueKind.String
            edits := entry.GetProperty("edits")
            assert edits.GetArrayLength() > 0
            if !distinctFiles.Contains(TextOf(fileValue)) {
                distinctFiles.Add(TextOf(fileValue))
            }

            editEnumerator := edits.EnumerateArray()
            assert editEnumerator.MoveNext()
            edit := editEnumerator.Current
            assert edit.GetProperty("startLine").ValueKind == JsonValueKind.Number
            assert edit.GetProperty("startColumn").ValueKind == JsonValueKind.Number
            assert edit.GetProperty("endLine").ValueKind == JsonValueKind.Number
            assert edit.GetProperty("endColumn").ValueKind == JsonValueKind.Number
            assert edit.GetProperty("newText").ValueKind == JsonValueKind.String
        }
        assert distinctFiles.Count >= 2
        document.Dispose()
    } finally {
        Directory.Delete(multi, true)
    }
}

test "nlc fix safety filtering reports every class and only applies allowed fixes" {
    directory := NewTempDirectory("nlc-fix-safety")
    try {
        source := "import System.IO\n\nfunc Main() {\n    let unused = 42\n    if 1 != null {\n        print 1\n    }\n}\n"
        path := Path.Combine(directory, "Program.nl")
        File.WriteAllText(path, source)

        defaultRun := NlcIn(directory, "fix --dry-run")
        assert defaultRun.ExitCode == 1
        defaultDocument := JsonDocument.Parse(defaultRun.Stdout)
        defaultRoot := defaultDocument.RootElement
        results := defaultRoot.GetProperty("results")
        applied := defaultRoot.GetProperty("fixesApplied")
        assert results.GetArrayLength() > applied.GetArrayLength()
        assert results.GetRawText() != applied.GetRawText()
        resultEnumerator := results.EnumerateArray()
        while resultEnumerator.MoveNext() {
            result := resultEnumerator.Current
            safetyName := TextOf(result.GetProperty("safety"))
            assert safetyName == "safe" || safetyName == "reviewNeeded" || safetyName == "suggestionOnly"
        }
        appliedEnumerator := applied.EnumerateArray()
        while appliedEnumerator.MoveNext() {
            assert TextOf(appliedEnumerator.Current.GetProperty("safety")) == "safe"
        }
        defaultDocument.Dispose()

        includeRun := NlcIn(directory, "fix --dry-run --include-review-needed")
        includeDocument := JsonDocument.Parse(includeRun.Stdout)
        includeRoot := includeDocument.RootElement
        assert includeRoot.GetProperty("includeReviewNeeded").GetBoolean()
        includeApplied := includeRoot.GetProperty("fixesApplied")
        includeEnumerator := includeApplied.EnumerateArray()
        sawReview := false
        while includeEnumerator.MoveNext() {
            safetyName := TextOf(includeEnumerator.Current.GetProperty("safety"))
            assert safetyName != "suggestionOnly"
            if safetyName == "reviewNeeded" {
                sawReview = true
            }
        }
        assert sawReview
        includeDocument.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }

    suggestionDirectory := NewTempDirectory("nlc-fix-suggestion")
    try {
        File.WriteAllText(Path.Combine(suggestionDirectory, "Program.nl"), "func Main() {\n    let name = \"world\"\n    let greeting = \"hello \" + name\n    print greeting\n}\n")
        suggestionRun := NlcIn(suggestionDirectory, "fix --dry-run --include-review-needed")
        suggestionDocument := JsonDocument.Parse(suggestionRun.Stdout)
        suggestionApplied := suggestionDocument.RootElement.GetProperty("fixesApplied")
        suggestionEnumerator := suggestionApplied.EnumerateArray()
        while suggestionEnumerator.MoveNext() {
            assert TextOf(suggestionEnumerator.Current.GetProperty("safety")) != "suggestionOnly"
        }
        suggestionDocument.Dispose()
    } finally {
        Directory.Delete(suggestionDirectory, true)
    }

    skippedDirectory := NewTempDirectory("nlc-fix-skipped")
    try {
        skippedSource := "import System.IO\n\nfunc Main() {\n    let unused = 42\n}\n"
        File.WriteAllText(Path.Combine(skippedDirectory, "Program.nl"), skippedSource)
        skippedRun := NlcIn(skippedDirectory, "fix --text")
        assert skippedRun.ExitCode == 0
        assert skippedRun.Stdout.Length == 0
        assert skippedRun.Stderr.Contains("Skipped")
        assert skippedRun.Stderr.Contains("--include-review-needed")
    } finally {
        Directory.Delete(skippedDirectory, true)
    }
}

test "nlc fix reports the exact edit coordinates for CR, CRLF, predicates and last-line deletion" {
    crlf := NewTempDirectory("nlc-fix-crlf")
    try {
        crlfSource := "func main() {\r\n    try {\r\n    } catch {\r\n    }\r\n}"
        crlfPath := Path.Combine(crlf, "Program.nl")
        File.WriteAllText(crlfPath, crlfSource)
        run := NlcIn(crlf, "fix --dry-run")
        assert run.ExitCode == 1
        document := JsonDocument.Parse(run.Stdout)
        fixes := document.RootElement.GetProperty("fixesApplied")
        enumerator := fixes.EnumerateArray()
        found := false
        while enumerator.MoveNext() {
            if TextOf(enumerator.Current.GetProperty("diagnostic")) == "NL011" {
                edits := enumerator.Current.GetProperty("edits")
                editEnumerator := edits.EnumerateArray()
                assert editEnumerator.MoveNext()
                edit := editEnumerator.Current
                assert edit.GetProperty("startLine").GetInt32() == 3
                assert edit.GetProperty("startColumn").GetInt32() == 13
                assert edit.GetProperty("endLine").GetInt32() == 3
                assert edit.GetProperty("endColumn").GetInt32() == 13
                found = true
            }
        }
        assert found
        document.Dispose()
        assert File.ReadAllText(crlfPath) == crlfSource
    } finally {
        Directory.Delete(crlf, true)
    }

    cr := NewTempDirectory("nlc-fix-cr")
    try {
        crSource := "func main() {\r    try {\r    } catch {\r    }\r}\r"
        crPath := Path.Combine(cr, "Program.nl")
        File.WriteAllText(crPath, crSource)
        run := NlcIn(cr, "fix --dry-run")
        assert run.ExitCode == 1
        document := JsonDocument.Parse(run.Stdout)
        fixes := document.RootElement.GetProperty("fixesApplied")
        enumerator := fixes.EnumerateArray()
        found := false
        while enumerator.MoveNext() {
            if TextOf(enumerator.Current.GetProperty("diagnostic")) == "NL011" {
                edit := ElementAt(enumerator.Current.GetProperty("edits"), 0)
                assert edit.GetProperty("startLine").GetInt32() == 3
                assert edit.GetProperty("startColumn").GetInt32() == 13
                found = true
            }
        }
        assert found
        document.Dispose()
        assert File.ReadAllText(crPath) == crSource
    } finally {
        Directory.Delete(cr, true)
    }

    predicate := NewTempDirectory("nlc-fix-predicate")
    try {
        predicateSource := "func Main() {\n    if 1 != null {\n        print 1\n    }\n}\n"
        predicatePath := Path.Combine(predicate, "Program.nl")
        File.WriteAllText(predicatePath, predicateSource)
        run := NlcIn(predicate, "fix --dry-run")
        assert run.ExitCode == 1
        document := JsonDocument.Parse(run.Stdout)
        edit := ElementAt(ElementAt(document.RootElement.GetProperty("fixesApplied"), 0).GetProperty("edits"), 0)
        assert TextOf(ElementAt(document.RootElement.GetProperty("fixesApplied"), 0).GetProperty("diagnostic")) == "NL003"
        assert edit.GetProperty("startLine").GetInt32() == 2
        assert edit.GetProperty("startColumn").GetInt32() == 7
        assert edit.GetProperty("endLine").GetInt32() == 2
        assert edit.GetProperty("endColumn").GetInt32() == 16
        assert TextOf(edit.GetProperty("newText")) == "true"
        document.Dispose()
        assert File.ReadAllText(predicatePath) == predicateSource
    } finally {
        Directory.Delete(predicate, true)
    }

    lastLine := NewTempDirectory("nlc-fix-last-line")
    try {
        path := Path.Combine(lastLine, "Program.nl")
        File.WriteAllText(path, "import System.IO")
        run := NlcIn(lastLine, "fix --file Program.nl --dry-run --include-review-needed")
        assert run.ExitCode == 1
        assert run.Stderr.Length == 0
        assert File.ReadAllText(path) == "import System.IO"
        document := JsonDocument.Parse(run.Stdout)
        fix := ElementAt(document.RootElement.GetProperty("fixesApplied"), 0)
        assert TextOf(fix.GetProperty("diagnostic")) == "NL010"
        edit := ElementAt(fix.GetProperty("edits"), 0)
        assert edit.GetProperty("startLine").GetInt32() == 1
        assert edit.GetProperty("startColumn").GetInt32() == 0
        assert edit.GetProperty("endLine").GetInt32() == 2
        assert edit.GetProperty("endColumn").GetInt32() == 0
        document.Dispose()
    } finally {
        Directory.Delete(lastLine, true)
    }
}

test "nlc lint --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("lint --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc lint [options] [files...]")
    assert run.Stdout.Contains("N# Lint")
}

test "nlc watch --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("watch --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc watch <check|build|test|lint|format>")
    assert run.Stdout.Contains("N# Watch")
}

test "nlc format --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("format --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc format [options] [files...]")
    assert run.Stdout.Contains("N# Format")
}

test "nlc tidy --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("tidy --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc tidy [options]")
    assert run.Stdout.Contains("N# Tidy")
}

test "nlc doc --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("doc --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc doc [options]")
    assert run.Stdout.Contains("N# API Documentation")
}

// ═══ SLICE 43: THE MISSING-DIRECTORY ROUTES ═══════════════════════════════════════════════════
//
// These are the anti-vacuity controls for the seven silences above: each of these five commands
// DOES write to stderr, so a `Stderr.Trim().Length == 0` claim on the same binary is a
// measurement rather than a structural fact. They also pin which stream the sentence reaches —
// the deleted C# asserted an EMPTY STDOUT beside each one, and that half is kept.
//
// THE TWO SENTENCE FAMILIES DIFFER AND THE DIFFERENCE IS PINNED: `check`, `fix` and `lint` say
// `Directory not found:`; `doc` and `watch` say `Project directory not found:`.

test "nlc check over a missing project writes Directory not found to STDERR and exits 1" {
    missingDirectory := MissingDirectoryPath("nsharp-check-missing")

    run := Nlc("check --project \"" + missingDirectory + "\" --text")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Directory not found: " + missingDirectory)
}

// ═══ THE N# CHECK OWNER, PROVEN THROUGH THE SHIPPED PROCESS ═══════════════════════════════════
//
// The kernel tests above pin the small argument and sentence facts. These rows exercise the
// complete N# owner: project loading, semantic diagnostics, automatic IL verification, both
// output streams, the versioned envelopes and the command exit code. In particular, NL103 below
// can only come from the second compilation pass: semantic analysis accepts the source first, and
// the IL verifier then reports the deliberately unsupported static call.

test "nlc check on a clean project emits a versioned success envelope after IL verification" {
    directory := NewTempDirectory("nlc-check-ilverify-success")
    try {
        WriteCheckProject(directory, "CheckIlVerifySuccess", "func main() {\n    print \"ok\"\n}\n")

        run := NlcIn(directory, "check")

        assert run.ExitCode == 0
        assert run.Stderr.Trim().Length == 0
        assert !run.Stdout.EndsWith(Environment.NewLine)
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 1
        assert TextOf(root.GetProperty("command")) == "check"
        assert EquivalentProcessPath(TextOf(root.GetProperty("projectRoot")), NormalizedFullPath(directory))
        assert root.GetProperty("checkedFiles").GetInt32() == 1
        assert root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("results").GetArrayLength() == 0
        assert root.GetProperty("summary").GetProperty("errors").GetInt32() == 0
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// THE FIXTURE MUST BE A WRITTEN-DOWN LIMIT, NOT MERELY AN UNREACHED SHAPE. This row pins the SHAPE OF
// THE REPORT a columnar decline produces once semantic analysis has already passed — exit code, clean
// stderr, the JSON envelope, and the one NL103 result with its file and line. It therefore needs some
// source the backend refuses, and `Array.AsReadOnly(values)` stopped being one as ordinary external
// member resolution grew. `lanes: Vector<int>[]` is a DOCUMENTED remaining limit — an array of a
// constructed external value-type generic, the first bullet under "Current limits" in
// `website/docs/types.md` — so it cannot start compiling without that page changing too.
test "nlc check reports an IL verification decline after semantic analysis succeeds" {
    directory := NewTempDirectory("nlc-check-ilverify-failure")
    try {
        WriteCheckProject(
            directory,
            "CheckIlVerifyFailure",
            "import System.Numerics\n\nfunc main() {\n    lanes: Vector<int>[] = []\n    print lanes.Length\n}\n"
        )

        run := NlcIn(directory, "check")

        assert run.ExitCode == 1
        assert run.Stderr.Trim().Length == 0
        assert !run.Stdout.EndsWith(Environment.NewLine)
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 1
        assert TextOf(root.GetProperty("command")) == "check"
        assert EquivalentProcessPath(TextOf(root.GetProperty("projectRoot")), NormalizedFullPath(directory))
        assert root.GetProperty("checkedFiles").GetInt32() == 1
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("results").GetArrayLength() == 1
        result := ElementAt(root.GetProperty("results"), 0)
        assert TextOf(result.GetProperty("code")) == "NL103"
        assert TextOf(result.GetProperty("message")).Contains("Columnar emission is required")
        assert TextOf(result.GetProperty("message")).Contains("Declined at emit.typed-local.unsupported-type")
        assert TextOf(result.GetProperty("message")).Contains("Vector<int>[]")
        assert result.GetProperty("line").GetInt32() == 4
        assert root.GetProperty("summary").GetProperty("errors").GetInt32() == 1
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check text mode reports a clean project on STDERR and keeps STDOUT empty" {
    directory := NewTempDirectory("nlc-check-text")
    try {
        WriteCheckProject(directory, "CheckText", "func main() {\n    print \"ok\"\n}\n")

        run := NlcIn(directory, "check --text")

        assert run.ExitCode == 0
        assert run.Stdout.Trim().Length == 0
        assert run.Stderr.EndsWith(Environment.NewLine)
        assert run.Stderr.Contains("Checked 1 file — no errors.")
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check emits the structured error envelope for a missing project" {
    missingDirectory := MissingDirectoryPath("nsharp-check-json-missing")

    run := Nlc("check --project \"" + missingDirectory + "\"")

    assert run.ExitCode == 1
    assert run.Stderr.Trim().Length == 0
    assert !run.Stdout.EndsWith(Environment.NewLine)
    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("schemaVersion").GetInt32() == 1
    assert TextOf(root.GetProperty("command")) == "check"
    assert !root.GetProperty("ok").GetBoolean()
    assert EquivalentProcessPath(TextOf(root.GetProperty("projectRoot")), NormalizedFullPath(missingDirectory))
    assert TextOf(root.GetProperty("error").GetProperty("message")) == "Directory not found: " + missingDirectory
    document.Dispose()
}

test "nlc check rejects systems report beside text through the text error route" {
    directory := NewTempDirectory("nlc-check-systems-text")
    try {
        WriteCheckProject(directory, "CheckSystemsText", "func main() {\n    print \"ok\"\n}\n")

        run := NlcIn(directory, "check --systems-report --text")

        assert run.ExitCode == 1
        assert run.Stdout.Trim().Length == 0
        assert run.Stderr.Trim() == "--systems-report is only available as JSON output."
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check keeps framework referenced JSON clean and warning free" {
    project := CheckExampleProject("14-minimal-api")
    run := Nlc("check --project \"" + project + "\"")

    assert run.ExitCode == 0
    assert run.Stderr.Length == 0
    assert !run.Stdout.EndsWith(Environment.NewLine)
    document := JsonDocument.Parse(run.Stdout)
    assert document.RootElement.GetProperty("ok").GetBoolean()
    document.Dispose()
}

test "nlc check exposes semantic diagnostic fields in JSON and preserves the raw envelope" {
    directory := NewTempDirectory("nlc-check-diagnostic-json")
    try {
        WriteUnresolvedCheckProject(directory, "CheckDiagnosticJson")
        run := NlcIn(directory, "check")

        assert run.ExitCode == 1
        assert run.Stderr.Length == 0
        assert !run.Stdout.EndsWith(Environment.NewLine)
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert TextOf(root.GetProperty("command")) == "check"
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("results").GetArrayLength() > 0
        first := ElementAt(root.GetProperty("results"), 0)
        assert first.GetProperty("code").ValueKind != JsonValueKind.Undefined
        assert first.GetProperty("severity").ValueKind != JsonValueKind.Undefined
        assert first.GetProperty("message").ValueKind != JsonValueKind.Undefined
        assert first.GetProperty("file").ValueKind != JsonValueKind.Undefined
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check text errors preserve diagnostics, the blank separator, and the final newline" {
    directory := NewTempDirectory("nlc-check-diagnostic-text")
    try {
        WriteUnresolvedCheckProject(directory, "CheckDiagnosticText")
        run := NlcIn(directory, "check --text")

        assert run.ExitCode == 1
        assert run.Stdout.Length == 0
        assert run.Stderr.Contains("See: https://schneidenbach.github.io/nsharplang/docs/errors/NL301")
        assert run.Stderr.Contains("https://schneidenbach.github.io/nsharplang/docs/errors/NL301" + Environment.NewLine + Environment.NewLine + Environment.NewLine + "Found 1 error.")
        assert run.Stderr.EndsWith(Environment.NewLine)
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check lists extension overloads after every instance overload rejects the call" {
    directory := NewTempDirectory("nlc-check-extension-overloads")
    try {
        WriteCheckProject(
            directory,
            "CheckExtensionOverloads",
            "import System.Collections.Generic\nimport System.Linq\n\nfunc Invalid(values: List<int>): bool => values.Contains(20, EqualityComparer<string>.Default)\n"
        )

        run := NlcIn(directory, "check --text")

        assert run.ExitCode == 1
        assert run.Stdout.Trim().Length == 0
        assert run.Stderr.Contains("NL402")
        assert run.Stderr.Contains("Available overloads:")
        assert run.Stderr.Contains("Contains(int item): bool")
        assert run.Stderr.Contains("IEqualityComparer<TSource")
        assert run.Stderr.EndsWith(Environment.NewLine)
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check accepts an empty project and the positional project argument" {
    emptyDirectory := NewTempDirectory("nlc-check-empty")
    try {
        emptyRun := NlcIn(emptyDirectory, "check")

        assert emptyRun.ExitCode == 0
        assert emptyRun.Stderr.Length == 0
        assert !emptyRun.Stdout.EndsWith(Environment.NewLine)
        emptyDocument := JsonDocument.Parse(emptyRun.Stdout)
        assert emptyDocument.RootElement.GetProperty("ok").GetBoolean()
        emptyDocument.Dispose()
    } finally {
        Directory.Delete(emptyDirectory, true)
    }

    project := CheckExampleProject("01-hello-world")
    positionalRun := Nlc("check \"" + project + "\"")
    assert positionalRun.ExitCode == 0
    assert positionalRun.Stderr.Length == 0
    positionalDocument := JsonDocument.Parse(positionalRun.Stdout)
    positionalRoot := positionalDocument.RootElement
    assert positionalRoot.GetProperty("ok").GetBoolean()
    assert EquivalentProcessPath(TextOf(positionalRoot.GetProperty("projectRoot")), NormalizedFullPath(project))
    positionalDocument.Dispose()
}

test "nlc check backend option remains an option before the project directory" {
    project := CheckExampleProject("01-hello-world")
    run := Nlc("check --backend il \"" + project + "\"")

    assert run.ExitCode == 0
    assert run.Stderr.Length == 0
    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("ok").GetBoolean()
    assert EquivalentProcessPath(TextOf(root.GetProperty("projectRoot")), NormalizedFullPath(project))
    document.Dispose()
}

test "nlc check sorts diagnostics by file and line" {
    directory := NewTempDirectory("nlc-check-sorted-diagnostics")
    try {
        WriteProjectYml(directory, "name: CheckSortedDiagnostics\nversion: 0.1.0\noutputType: exe\ntargetFramework: net10.0\n")
        sourceDirectory := Path.Combine(directory, "src")
        Directory.CreateDirectory(sourceDirectory)
        File.WriteAllText(Path.Combine(sourceDirectory, "B.nl"), "func B() {\n    x := undefinedThing\n}\n")
        File.WriteAllText(Path.Combine(sourceDirectory, "A.nl"), "func A() {\n    y := undefinedThing\n}\n")

        run := NlcIn(directory, "check")
        assert run.ExitCode == 1
        document := JsonDocument.Parse(run.Stdout)
        results := document.RootElement.GetProperty("results")
        assert results.GetArrayLength() >= 2

        index := 0
        while index + 1 < results.GetArrayLength() {
            first := ElementAt(results, index)
            second := ElementAt(results, index + 1)
            firstFile := TextOf(first.GetProperty("file"))
            secondFile := TextOf(second.GetProperty("file"))
            comparison := String.Compare(firstFile, secondFile, StringComparison.Ordinal)
            firstLine := first.GetProperty("line").GetInt32()
            secondLine := second.GetProperty("line").GetInt32()
            assert comparison < 0 || (comparison == 0 && firstLine <= secondLine), run.Stdout
            index = index + 1
        }

        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check accepts a supported async iterator loop branch for AOT" {
    directory := NewTempDirectory("nlc-check-aot")
    try {
        WriteProjectYml(directory, "name: AotCheckRequiresColumnar\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Program.nl"),
            "import System.Collections.Generic\n\nasync func* Pending(items: IAsyncEnumerable<int>): IAsyncEnumerable<int> {\n    await foreach item in items {\n        break\n    }\n}\n"
        )

        run := NlcIn(directory, "check --aot")
        assert run.ExitCode == 0, run.Stdout + run.Stderr
        assert run.Stderr.Length == 0
        assert !run.Stdout.EndsWith(Environment.NewLine)
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("ok").GetBoolean(), run.Stdout
        assert root.GetProperty("summary").GetProperty("errors").GetInt32() == 0, run.Stdout
        assert root.GetProperty("results").GetArrayLength() == 0, run.Stdout
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check accepts supported async iterator branches through AOT project references" {
    directory := NewTempDirectory("nlc-check-aot-project-reference")
    try {
        sharedDirectory := Path.Combine(directory, "Shared")
        Directory.CreateDirectory(sharedDirectory)
        WriteProjectYml(sharedDirectory, "name: SharedLib\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(sharedDirectory, "Shared.nl"),
            "import System.Collections.Generic\n\nasync func* Pending(items: IAsyncEnumerable<int>): IAsyncEnumerable<int> {\n    await foreach item in items {\n        break\n    }\n}\n"
        )
        WriteProjectYml(
            directory,
            "name: App\noutputType: library\ntargetFramework: net10.0\ndependencies:\n  - project: Shared/project.yml\n"
        )
        File.WriteAllText(Path.Combine(directory, "Program.nl"), "func Root(): int {\n    return 1\n}\n")

        run := Nlc("check --project \"" + directory + "\" --aot")
        assert run.ExitCode == 0, run.Stdout + run.Stderr
        assert run.Stderr.Length == 0, run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 2
        assert root.GetProperty("ok").GetBoolean(), run.Stdout
        appRoot := NormalizedFullPath(directory)
        sharedRoot := NormalizedFullPath(sharedDirectory)
        appProjectFound := false
        sharedProjectFound := false
        for project in root.GetProperty("projects").EnumerateArray() {
            projectRoot := TextOf(project.GetProperty("projectRoot"))
            if EquivalentProcessPath(projectRoot, appRoot) {
                appProjectFound = true
                assert project.GetProperty("ok").GetBoolean(), run.Stdout
                assert project.GetProperty("results").GetArrayLength() == 0, run.Stdout
            }
            if EquivalentProcessPath(projectRoot, sharedRoot) {
                sharedProjectFound = true
                assert project.GetProperty("ok").GetBoolean(), run.Stdout
                assert project.GetProperty("results").GetArrayLength() == 0, run.Stdout
            }
        }
        assert appProjectFound
        assert sharedProjectFound
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check uses a native project yml without generating a csproj" {
    directory := NewTempDirectory("nlc-check-native-project")
    try {
        WriteCheckProject(directory, "CheckNative", "func main() {\n    print \"check\"\n}\n")
        run := NlcIn(directory, "check")

        assert run.ExitCode == 0
        assert run.Stderr.Length == 0
        document := JsonDocument.Parse(run.Stdout)
        assert document.RootElement.GetProperty("ok").GetBoolean()
        document.Dispose()
        assert Directory.GetFiles(directory, "*.g.csproj", SearchOption.TopDirectoryOnly).Length == 0
    } finally {
        Directory.Delete(directory, true)
    }
}

// This fixture once declined at IL verification (NL103) and the row pinned that `check` reported it
// rather than crashing. The generic receiver-style call now binds at its call site, so `check` passes
// it clean; the NL103 envelope itself stays pinned by the rows above.
test "nlc check passes a generic receiver-style call clean" {
    directory := NewTempDirectory("nlc-check-receiver-generic")
    try {
        WriteProjectYml(directory, "name: ReceiverGenericCheck\noutputType: exe\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Program.nl"),
            "namespace W\n\nimport System\n\nfunc Tag<T>(this value: T, note: string): string { return note + value.ToString() }\nfunc main() { Console.WriteLine(5.Tag(\"ok\")) }\n"
        )

        run := NlcIn(directory, "check")
        assert run.ExitCode == 0, run.Stdout
        assert run.Stderr.Length == 0
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        errorProperty := new JsonElement()
        assert !root.TryGetProperty("error", out errorProperty)
        assert root.GetProperty("ok").GetBoolean(), run.Stdout
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check skips IL verification when semantic analysis already has errors" {
    directory := NewTempDirectory("nlc-check-analysis-errors")
    try {
        WriteUnresolvedCheckProject(directory, "CheckAnalysisErrors")
        run := NlcIn(directory, "check")

        assert run.ExitCode == 1
        assert run.Stderr.Length == 0
        assert run.Stdout.Contains("NL301")
        assert !run.Stdout.Contains("NL103")
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc fix over a missing project writes Directory not found to STDERR and exits 1" {
    missingDirectory := MissingDirectoryPath("nsharp-fix-missing")

    run := Nlc("fix --project \"" + missingDirectory + "\" --text")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Directory not found: " + missingDirectory)
}

test "nlc lint over a missing project writes Directory not found to STDERR and exits 1" {
    missingDirectory := MissingDirectoryPath("nsharp-lint-missing")

    run := Nlc("lint --project \"" + missingDirectory + "\" --text")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Directory not found: " + missingDirectory)
}

// ═══ `nlc lint` REPORTS THE BINDING RULES, BECAUSE IT ANALYSES BEFORE IT LINTS ════════════════
//
// `nlc lint` used to PARSE each file and lint the parsed tree, and two rules are not answerable that
// way at all: NL010 ("this import is not used") and NL002 ("this name has no import") are read off
// what a file BOUND. So `nlc check` printed two NL010 errors for a file with two dead imports while
// `nlc lint --text` on the SAME file printed "Linted 1 file — no issues" and exited 0. These rows
// spawn the shipped binary, so they hold whatever implements the command.

func WriteLintProject(directory: string, fileName: string, source: string) {
    WriteProjectYml(directory, "name: LintContract\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
    File.WriteAllText(Path.Combine(directory, fileName), source)
}

test "nlc lint reports the unused-import rule that only binding facts can answer" {
    directory := NewTempDirectory("nlc-lint-nl010")
    try {
        WriteLintProject(directory, "Program.nl", "namespace LintContract\n\nimport System\nimport System.Text\n\nclass Widget {\n    static func Describe(): string {\n        return \"widget\"\n    }\n}\n")

        run := NlcIn(directory, "lint --json")

        assert run.ExitCode == 1, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 1
        assert TextOf(root.GetProperty("command")) == "lint"
        assert root.GetProperty("lintedFiles").GetInt32() == 1
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("summary").GetProperty("errors").GetInt32() == 2

        // BOTH dead imports are reported, and the row carries the catalog docs URL `nlc check`
        // prints for the same rule — the two commands answer with one row shape.
        first := ElementAt(root.GetProperty("results"), 0)
        assert TextOf(first.GetProperty("code")) == "NL010"
        assert TextOf(first.GetProperty("severity")) == "error"
        assert TextOf(first.GetProperty("file")) == "Program.nl"
        assert first.GetProperty("line").GetInt32() == 3
        assert TextOf(first.GetProperty("docsUrl")).Contains("NL010")
        assert TextOf(ElementAt(root.GetProperty("results"), 1).GetProperty("code")) == "NL010"
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc lint reports the missing-import rule, and agrees with nlc check on the same project" {
    directory := NewTempDirectory("nlc-lint-nl002")
    try {
        WriteLintProject(directory, "Program.nl", "namespace LintContract\n\nclass Widget {\n    static func Describe(): string {\n        builder := new StringBuilder()\n        builder.Append(\"widget\")\n        return builder.ToString()\n    }\n}\n")

        lintRun := NlcIn(directory, "lint --json")
        assert lintRun.ExitCode == 1, lintRun.Stdout + lintRun.Stderr
        lintDocument := JsonDocument.Parse(lintRun.Stdout)
        lintResult := ElementAt(lintDocument.RootElement.GetProperty("results"), 0)
        assert TextOf(lintResult.GetProperty("code")) == "NL002"
        lintLine := lintResult.GetProperty("line").GetInt32()
        lintDocument.Dispose()

        checkRun := NlcIn(directory, "check --json")
        checkDocument := JsonDocument.Parse(checkRun.Stdout)
        checkResult := ElementAt(checkDocument.RootElement.GetProperty("results"), 0)
        assert TextOf(checkResult.GetProperty("code")) == "NL002"
        assert checkResult.GetProperty("line").GetInt32() == lintLine
        checkDocument.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc lint on a clean project lints every source file and exits 0" {
    directory := NewTempDirectory("nlc-lint-clean")
    try {
        WriteLintProject(directory, "Program.nl", "namespace LintContract\n\nclass Widget {\n    static func Describe(): string {\n        return \"widget\"\n    }\n}\n")

        run := NlcIn(directory, "lint --json")

        assert run.ExitCode == 0, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("lintedFiles").GetInt32() == 1
        assert root.GetProperty("summary").GetProperty("errors").GetInt32() == 0
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "a file nlc lint cannot read is a LINT row with no position, not a crash" {
    directory := NewTempDirectory("nlc-lint-missing-file")
    try {
        WriteLintProject(directory, "Program.nl", "namespace LintContract\n\nclass Widget {\n}\n")

        run := NlcIn(directory, "lint Missing.nl")

        assert run.ExitCode == 1, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("lintedFiles").GetInt32() == 0
        result := ElementAt(root.GetProperty("results"), 0)
        assert TextOf(result.GetProperty("code")) == "LINT"
        assert TextOf(result.GetProperty("severity")) == "error"
        assert TextOf(result.GetProperty("message")) == "File not found: Missing.nl"
        assert result.GetProperty("line").GetInt32() == 0
        assert result.GetProperty("column").GetInt32() == 0
        assert result.GetProperty("length").GetInt32() == 0
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc doc over a missing project writes Project directory not found to STDERR and exits 1" {
    missingDirectory := MissingDirectoryPath("nsharp-doc-missing")

    run := Nlc("doc --project \"" + missingDirectory + "\"")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Project directory not found: " + missingDirectory)
}

test "nlc watch over a missing project writes Project directory not found to STDERR and exits 1" {
    missingDirectory := MissingDirectoryPath("nsharp-watch-missing")

    run := Nlc("watch check --project \"" + missingDirectory + "\"")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Project directory not found: " + missingDirectory)
}

// ═══ SLICE 43: THE ARGUMENT-REFUSAL ROUTES ════════════════════════════════════════════════════
//
// Three refusals that never reach a project at all. Each proves that the kernel sentence the
// estate pins is the sentence the SHIPPED binary writes, and that it goes to stderr with an exit
// of 1 — and, for `watch`, that the target word is lowercased on the way.

test "nlc watch refuses an unsupported target, lowercasing it in the sentence, and exits 1" {
    // The command line says `SERVE`; the sentence says `'serve'`. The deleted C# passed
    // `["SERVE", ...]` and asserted a substring of the lowercased message, so the lowercasing was
    // implied rather than stated.
    run := Nlc("watch SERVE --max-runs 1")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Unsupported watch target 'serve'. Expected check, build, test, lint, or format.")
}

test "nlc watch refuses a zero debounce through stderr and exits 1" {
    run := Nlc("watch check --debounce-ms 0")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("--debounce-ms expects a positive integer.")
}

test "nlc format refuses --stdin beside a file argument through stderr and exits 1" {
    run := Nlc("format --stdin Program.nl")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Cannot combine --stdin with file arguments.")
}

// ═══ `nlc test --json` IS ONE JSON DOCUMENT, OR IT IS NOTHING ════════════════════════════════
//
// A caller reading `--json` parses it STRICTLY, so anything on stdout that is not the document makes
// the whole run unreadable — and a reader that falls back to scraping the summary with a regex has
// stopped reading a schema. Two facts are pinned here, and the second one is a DEFECT stated as it
// behaves today so that fixing it fails this row rather than passing silently.

test "a test name carrying quotes and backslashes round-trips through a STRICT parser" {
    // The writer is `TestCommandKernels.NativeTestJson`, and it escapes per RFC 8259 because it goes
    // through `JsonSerializer` rather than building the document by hand. That is worth pinning: the
    // name is the one field in the envelope taken verbatim from user source, and a hand-rolled writer
    // here would make every test name a possible injection into the schema.
    directory := NewTempDirectory("nlc-test-json-quoted")
    try {
        WriteProjectYml(directory, "name: QuotedNames\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Quoted.tests.nl"),
            "namespace QuotedNames\n\ntest \"a \\\"quoted\\\" word and a backslash \\\\ survive\" {\n    assert 1 == 1\n}\n"
        )

        run := NlcIn(directory, "test --no-cache --json")

        assert run.ExitCode == 0, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 1
        assert TextOf(root.GetProperty("command")) == "test"
        assert root.GetProperty("summary").GetProperty("total").GetInt32() == 1
        result := ElementAt(root.GetProperty("results"), 0)

        // The value comes back with its quotes and its backslash INTACT, which is the whole point:
        // the escaping is the transport's, not a change to the name.
        assert TextOf(result.GetProperty("displayName")) == "a \"quoted\" word and a backslash \\ survive"
        assert TextOf(result.GetProperty("nsharpDescription")) == "a \"quoted\" word and a backslash \\ survive"
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "a test that writes to stdout leaves the envelope alone: its output goes to stderr" {
    // A native test runs IN PROCESS. In `--json` mode the command redirects `Console.Out` to stderr
    // around the run, so the document is alone on stdout and a strict parser reads the whole
    // stream; the test's own line is still visible, on stderr. (TOOL3 pinned the old corruption.)
    directory := NewTempDirectory("nlc-test-json-stdout")
    try {
        WriteProjectYml(directory, "name: PrintingTest\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Printing.tests.nl"),
            "namespace PrintingTest\n\nimport System\n\ntest \"prints while it runs\" {\n    Console.WriteLine(\"stray output\")\n    assert 1 == 1\n}\n"
        )

        run := NlcIn(directory, "test --no-cache --json")

        assert run.ExitCode == 0, run.Stdout + run.Stderr
        assert run.Stdout.TrimStart().StartsWith("{"), run.Stdout
        assert !run.Stdout.Contains("stray output"), run.Stdout
        assert run.Stderr.Contains("stray output"), run.Stderr

        document := JsonDocument.Parse(run.Stdout)
        assert document.RootElement.GetProperty("summary").GetProperty("passed").GetInt32() == 1
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// ═══ SLICE 43: THE `nlc test` TIMEOUT REFUSAL, ON BOTH OUTPUT ROUTES ═══════════════════════════
//
// The one place in this slice where the SAME refusal is proven on two routes, which is what the
// deleted `TestCommandKernels_ParsesTimeoutDurations` did in its second half. The text route puts
// the sentence on stderr behind an `Error: ` prefix; the JSON route puts it INSIDE the envelope
// on stdout and leaves stderr empty. The pair is its own anti-vacuity control: the same binary,
// the same arguments plus `--json`, and the stream that was loud goes silent.

test "nlc test refuses an overflowing timeout on stderr, with the Error prefix, and exits 1" {
    run := Nlc("test --timeout 2147484s")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Invalid timeout format '2147484s'")
    assert run.Stderr.Trim().StartsWith("Error: ")
}

test "nlc test --json puts the same refusal in the envelope and says nothing on stderr" {
    run := Nlc("test --timeout 2147484s --json")

    assert run.ExitCode == 1
    assert run.Stderr.Trim().Length == 0

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement

    assert TextOf(root.GetProperty("command")) == "test"
    assert !root.GetProperty("ok").GetBoolean()
    assert TextOf(root.GetProperty("error")).Contains("Invalid timeout format '2147484s'")
    // The envelope is the versioned one every other JSON route uses — a control the deleted body
    // did not have, which is what keeps a bare `{"error": ...}` from passing.
    assert root.GetProperty("schemaVersion").GetInt32() == 1
    document.Dispose()
}

// ═══ SLICE 44: THE `nlc query batch` ENVELOPE ═════════════════════════════════════════════════
//
// SIX deleted bodies wrote a requests file to a temporary directory and read the batch envelope
// back through a console capture of `QueryCommand.Execute`:
// `BatchCommand_UsesStableEnvelopeAndPerItemResponses`, `..._DocMissUsesQueryMessageKernel`,
// `BatchQueryRunner_LoadRequestsErrorsUseMessageKernels`,
// `..._DuplicateRequestIds_AreRejectedInOrdinalOrder`, `..._InvalidRequestsUseMessageKernels` and
// `..._PositionParsingUsesQueryKernelSemantics`. Their kernel rows are in
// `src/NSharpLang.Compiler.Core/BatchQueryKernels.tests.nl`; their ENVELOPE rows are
// here, against the real binary.
//
// FOURTEEN OF THEIR 62 ASSERTIONS WERE TAUTOLOGIES AND ARE NOT REPRODUCED AS SUCH. Each compared
// an envelope's message against a LIVE CALL to the kernel that produced it, so the two sides
// agreed by construction and neither ever said what the sentence is. Every one is a LITERAL here,
// and the same literal is pinned in the estate — so a change to either side now breaks something.
//
// AND THREE OF THEM ASSERTED SOMETHING NO USER CAN SEE. `BatchQueryRunner_LoadRequestsErrorsUse
// MessageKernels` called `BatchQueryRunner.LoadRequests` directly and asserted the EXCEPTION TYPES
// `FileNotFoundException` and `InvalidDataException`. `BatchQueryRunner` is `internal` in
// `src/NSharpLang.Cli/`, and the shipped behaviour is not an exception at all: all four load
// failures surface as exit 1 with a top-level `invalidRequestsFile` error envelope naming the
// requests path. That is what is pinned below — measured, not assumed.

func WriteRequests(directory: string, payload: string): string {
    requestsPath := Path.Combine(directory, "requests.json")
    File.WriteAllText(requestsPath, payload)
    return requestsPath
}

func IssueTrackerFixture(): string {
    return Path.Combine(Path.Combine(Path.Combine(CliRepositoryRoot(), "tests"), "fixtures"), "issue-tracker")
}

func NlcBatch(requestsPath: string): CliRun {
    return Nlc("query batch --project \"" + IssueTrackerFixture() + "\" --requests \"" + requestsPath + "\"")
}

test "nlc query batch answers one result per request, in order, and exits 1 when any item failed" {
    directory := NewTempDirectory("nsharp-batch")
    try {
        requestsPath := WriteRequests(
            directory,
            "[\n" + "  { \"command\": \"inspect\", \"file\": \"Service.nl\", \"pos\": \"11:5\", \"compact\": true },\n" + "  { \"command\": \"diagnostics\", \"clusters\": true },\n" + "  { \"command\": \"doc\", \"query\": \"Console.WriteLine\" },\n" + "  { \"command\": \"type\", \"file\": \"Program.nl\", \"pos\": \"1:1\" }\n" + "]\n"
        )

        run := NlcBatch(requestsPath)
        assert run.ExitCode == 1
        assert run.Stderr.Trim().Length == 0

        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 1
        assert TextOf(root.GetProperty("command")) == "batch"
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("requestCount").GetInt32() == 4
        assert root.GetProperty("successCount").GetInt32() == 3
        assert root.GetProperty("failureCount").GetInt32() == 1

        results := root.GetProperty("results")
        assert results.GetArrayLength() == 4

        // the REQUEST is echoed back beside the response, flags included
        first := ElementAt(results, 0)
        assert TextOf(first.GetProperty("request").GetProperty("command")) == "inspect"
        assert first.GetProperty("request").GetProperty("compact").GetBoolean()
        assert first.GetProperty("ok").GetBoolean()
        assert first.GetProperty("response").GetProperty("summary").ValueKind != JsonValueKind.Undefined

        // `--clusters` changes the RESPONSE's own command name, which is the sharpest row here
        second := ElementAt(results, 1)
        assert TextOf(second.GetProperty("request").GetProperty("command")) == "diagnostics"
        assert second.GetProperty("request").GetProperty("clusters").GetBoolean()
        assert second.GetProperty("ok").GetBoolean()
        assert TextOf(second.GetProperty("response").GetProperty("command")) == "diagnostics.clusters"

        third := ElementAt(results, 2)
        assert TextOf(third.GetProperty("request").GetProperty("command")) == "doc"
        assert third.GetProperty("ok").GetBoolean()
        assert TextOf(third.GetProperty("response").GetProperty("command")) == "doc"

        fourth := ElementAt(results, 3)
        assert TextOf(fourth.GetProperty("request").GetProperty("command")) == "type"
        assert !fourth.GetProperty("ok").GetBoolean()
        assert TextOf(fourth.GetProperty("response").GetProperty("error").GetProperty("code")) == "noSymbol"
        // THE LITERAL, not a live call to the kernel that produced it
        assert TextOf(fourth.GetProperty("response").GetProperty("error").GetProperty("message")) == "No symbol found at Program.nl:1:1"
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "every per-item response carries its OWN versioned envelope, not just the outer one" {
    // A CONTROL THE DELETED BODIES DID NOT HAVE. They read `command`, `ok` and `error` out of the
    // per-item responses and never checked that each one is itself a schema-versioned envelope, so
    // a runner that inlined bare payloads would have passed every row they wrote.
    directory := NewTempDirectory("nsharp-batch-envelopes")
    try {
        requestsPath := WriteRequests(
            directory,
            "[\n" + "  { \"command\": \"doc\", \"query\": \"Console.WriteLine\" },\n" + "  { \"command\": \"type\", \"file\": \"Program.nl\", \"pos\": \"1:1\" }\n" + "]\n"
        )

        run := NlcBatch(requestsPath)
        document := JsonDocument.Parse(run.Stdout)
        results := document.RootElement.GetProperty("results")

        enumerator := results.EnumerateArray()
        seen := 0
        while enumerator.MoveNext() {
            response := enumerator.Current.GetProperty("response")
            assert response.GetProperty("schemaVersion").GetInt32() == 1
            assert response.GetProperty("command").ValueKind == JsonValueKind.String
            seen = seen + 1
        }

        assert seen == 2
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "a documentation miss is a per-item failure whose sentence names the query" {
    directory := NewTempDirectory("nsharp-batch-doc-miss")
    try {
        requestsPath := WriteRequests(
            directory,
            "[\n  { \"command\": \"doc\", \"query\": \"__DefinitelyMissingBatchDocType__\" }\n]\n"
        )

        run := NlcBatch(requestsPath)
        assert run.ExitCode == 1
        assert run.Stderr.Trim().Length == 0

        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert TextOf(root.GetProperty("command")) == "batch"
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("failureCount").GetInt32() == 1
        assert root.GetProperty("results").GetArrayLength() == 1

        only := ElementAt(root.GetProperty("results"), 0)
        assert TextOf(only.GetProperty("request").GetProperty("command")) == "doc"
        assert !only.GetProperty("ok").GetBoolean()
        assert TextOf(only.GetProperty("response").GetProperty("error").GetProperty("message")) == "No documentation found for '__DefinitelyMissingBatchDocType__'."
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "every per-request validation refusal reaches the envelope with its own code and sentence" {
    directory := NewTempDirectory("nsharp-batch-invalid")
    try {
        requestsPath := WriteRequests(
            directory,
            "[\n" + "  { \"command\": \"outline\" },\n" + "  { \"command\": \"doc\" },\n" + "  { \"command\": \"type\", \"file\": \"Program.nl\" },\n" + "  { \"command\": \"definition\", \"file\": \"Program.nl\", \"pos\": \"bad\" },\n" + "  { \"command\": \"unknown\" }\n" + "]\n"
        )

        run := NlcBatch(requestsPath)
        assert run.ExitCode == 1
        assert run.Stderr.Trim().Length == 0

        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("failureCount").GetInt32() == 5
        assert root.GetProperty("successCount").GetInt32() == 0

        results := root.GetProperty("results")
        assert TextOf(ElementAt(results, 0).GetProperty("response").GetProperty("error").GetProperty("message")) == "file is required for outline requests."
        assert TextOf(ElementAt(results, 1).GetProperty("response").GetProperty("error").GetProperty("message")) == "query is required for doc requests."
        assert TextOf(ElementAt(results, 2).GetProperty("response").GetProperty("error").GetProperty("message")) == "file and pos are required."
        assert TextOf(ElementAt(results, 3).GetProperty("response").GetProperty("error").GetProperty("message")) == "Invalid position format 'bad'. Expected <line>:<col>."
        assert TextOf(ElementAt(results, 4).GetProperty("response").GetProperty("error").GetProperty("message")) == "Unsupported batch query command 'unknown'."

        // THE ERROR CODES, WHICH THE DELETED BODY NEVER READ ON THIS PATH. Four of the five are
        // `invalidRequest`; the unknown command gets its own.
        assert TextOf(ElementAt(results, 0).GetProperty("response").GetProperty("error").GetProperty("code")) == "invalidRequest"
        assert TextOf(ElementAt(results, 3).GetProperty("response").GetProperty("error").GetProperty("code")) == "invalidRequest"
        assert TextOf(ElementAt(results, 4).GetProperty("response").GetProperty("error").GetProperty("code")) == "unsupportedCommand"
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "a position batch requests parses is answered, and two it refuses are refused differently" {
    // THE ROW THAT SHOWS WHY THIS FAMILY EXISTS. ` +1 : +1 ` is ACCEPTED as 1:1 — signs and
    // surrounding spaces and all — and fails only because there is no symbol there. `2147483648:1`
    // overflows and `1_000:2` uses a digit separator, and both are refused as malformed.
    directory := NewTempDirectory("nsharp-batch-position")
    try {
        requestsPath := WriteRequests(
            directory,
            "[\n" + "  { \"command\": \"type\", \"file\": \"Program.nl\", \"pos\": \" +1 : +1 \" },\n" + "  { \"command\": \"type\", \"file\": \"Program.nl\", \"pos\": \"2147483648:1\" },\n" + "  { \"command\": \"type\", \"file\": \"Program.nl\", \"pos\": \"1_000:2\" }\n" + "]\n"
        )

        run := NlcBatch(requestsPath)
        assert run.ExitCode == 1
        assert run.Stderr.Trim().Length == 0

        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("requestCount").GetInt32() == 3
        assert root.GetProperty("successCount").GetInt32() == 0
        assert root.GetProperty("failureCount").GetInt32() == 3

        results := root.GetProperty("results")
        firstError := ElementAt(results, 0).GetProperty("response").GetProperty("error")
        assert TextOf(firstError.GetProperty("code")) == "noSymbol"
        assert TextOf(firstError.GetProperty("message")) == "No symbol found at Program.nl:1:1"

        overflowError := ElementAt(results, 1).GetProperty("response").GetProperty("error")
        assert TextOf(overflowError.GetProperty("code")) == "invalidRequest"
        assert TextOf(overflowError.GetProperty("message")) == "Invalid position format '2147483648:1'. Expected <line>:<col>."

        separatorError := ElementAt(results, 2).GetProperty("response").GetProperty("error")
        assert TextOf(separatorError.GetProperty("code")) == "invalidRequest"
        assert TextOf(separatorError.GetProperty("message")) == "Invalid position format '1_000:2'. Expected <line>:<col>."
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "duplicate request ids abort the WHOLE run with a top-level invalidRequestsFile envelope" {
    // THE ROW THE DELETED BODY COULD NOT MAKE. It called `BatchQueryRunner.LoadRequests` directly
    // and asserted an `InvalidDataException`. What a user actually gets is exit 1, a silent
    // stderr, and a top-level error envelope with NO `results` array at all — the run does not
    // start. The ids are reported ordinal-sorted, which is what makes the sentence stable.
    directory := NewTempDirectory("nsharp-batch-duplicates")
    try {
        requestsPath := WriteRequests(
            directory,
            "[\n" + "  { \"id\": \"zeta\", \"command\": \"doc\", \"query\": \"Console.WriteLine\" },\n" + "  { \"id\": \"alpha\", \"command\": \"doc\", \"query\": \"String\" },\n" + "  { \"id\": \" \", \"command\": \"doc\", \"query\": \"Int32\" },\n" + "  { \"id\": \"zeta\", \"command\": \"diagnostics\" },\n" + "  { \"id\": \"Alpha\", \"command\": \"doc\", \"query\": \"Console\" },\n" + "  { \"id\": \"alpha\", \"command\": \"symbols\" }\n" + "]\n"
        )

        run := NlcBatch(requestsPath)
        assert run.ExitCode == 1
        assert run.Stderr.Trim().Length == 0

        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 1
        assert TextOf(root.GetProperty("command")) == "batch"
        assert !root.GetProperty("ok").GetBoolean()
        assert TextOf(root.GetProperty("error").GetProperty("code")) == "invalidRequestsFile"
        assert TextOf(root.GetProperty("error").GetProperty("message")) == "Duplicate batch request ids are not allowed: alpha, zeta"
        assert TextOf(root.GetProperty("error").GetProperty("details").GetProperty("requests")) == requestsPath
        // NO results array, and no counts: the run never began. (`out _` is not a spelling this
        // emit path accepts, so the absence is read off the emitted JSON text, which is exact.)
        assert !run.Stdout.Contains("\"results\"")
        assert !run.Stdout.Contains("\"requestCount\"")
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "all THREE remaining requests-file failures use the same envelope and name the path" {
    // THE OTHER THREE ROWS OF THE `Assert.Throws` BODY, ON THE ROUTE A USER TRAVELS. A missing
    // file, a payload that is neither an array nor a `requests` object, and an array element that
    // is not an object all answer exit 1 and `invalidRequestsFile` — the exception TYPES the
    // deleted body distinguished (`FileNotFoundException` versus `InvalidDataException`) are not
    // observable anywhere in the shipped output.
    directory := NewTempDirectory("nsharp-batch-load-errors")
    try {
        missingPath := Path.Combine(directory, "missing.json")
        missingRun := NlcBatch(missingPath)
        assert missingRun.ExitCode == 1
        missingDocument := JsonDocument.Parse(missingRun.Stdout)
        assert TextOf(missingDocument.RootElement.GetProperty("error").GetProperty("code")) == "invalidRequestsFile"
        assert TextOf(missingDocument.RootElement.GetProperty("error").GetProperty("message")) == "Requests file not found: " + missingPath
        missingDocument.Dispose()

        payloadPath := Path.Combine(directory, "payload.json")
        File.WriteAllText(payloadPath, "{}")
        payloadRun := NlcBatch(payloadPath)
        assert payloadRun.ExitCode == 1
        payloadDocument := JsonDocument.Parse(payloadRun.Stdout)
        assert TextOf(payloadDocument.RootElement.GetProperty("error").GetProperty("code")) == "invalidRequestsFile"
        assert TextOf(payloadDocument.RootElement.GetProperty("error").GetProperty("message")) == "Batch requests must be a JSON array or an object with a 'requests' array."
        payloadDocument.Dispose()

        itemPath := Path.Combine(directory, "item.json")
        File.WriteAllText(itemPath, "[1]")
        itemRun := NlcBatch(itemPath)
        assert itemRun.ExitCode == 1
        itemDocument := JsonDocument.Parse(itemRun.Stdout)
        assert TextOf(itemDocument.RootElement.GetProperty("error").GetProperty("code")) == "invalidRequestsFile"
        assert TextOf(itemDocument.RootElement.GetProperty("error").GetProperty("message")) == "Each batch request must be a JSON object."
        itemDocument.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// ═══ SLICE 44: THE `nlc completion` CONTRACT ══════════════════════════════════════════════════
//
// The console rows of `CompletionCommandKernels_SummarizesOptions`; its kernel rows are in
// `src/NSharpLang.Compiler.Core/CompletionCommandKernels.tests.nl`. The deleted body
// called `CompletionCommand.Execute` in process, so it never proved that `nlc completion` reaches
// it — these do.

test "nlc completion --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("completion --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Usage: nlc completion <bash|zsh|fish>")
    assert run.Stdout.Contains("N# Shell Completion")
}

test "nlc completion with an unknown shell exits 1, and the sentence goes to STDERR" {
    // The pair below is its own anti-vacuity control: the row above proves stdout is reachable and
    // stderr silent; this one proves the reverse on the same command.
    run := Nlc("completion PowerShell")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Unknown shell 'powershell'. Expected bash, zsh, or fish.")
}

test "nlc completion lowercases the shell name it reports, which the estate row cannot show" {
    // The kernel is handed the name as typed; the COMMAND lowercases it before the sentence. The
    // deleted body passed `PowerShell` and expected `'powershell'` and never said which layer did
    // it — the estate row asks the kernel for `"powershell"` directly, so only this row proves the
    // command performs the fold.
    run := Nlc("completion POWERSHELL")

    assert run.ExitCode == 1
    assert run.Stderr.Contains("Unknown shell 'powershell'.")
}

// ═══ SLICE 44: THE COMMAND REGISTRY STAYS IN SYNC ═════════════════════════════════════════════
//
// The console-and-docs half of `CliCommandRegistry_StaysInSyncWithHelpCompletionsAndDocs`. The
// registry's own CONTENT is pinned as literals in
// `src/NSharpLang.Compiler.Core/CommandRegistry.tests.nl`; the same literals are
// pinned here, against `nlc help`, `nlc query help`, the generated zsh script and
// `website/docs/cli-reference.md`.
//
// THE DELETED BODY LOOPED OVER WHATEVER THE REGISTRY HAPPENED TO CONTAIN. A registry that silently
// lost a command would have passed it — one fewer iteration, every remaining assertion still true.
// Both sides are literal now, so a drift in either direction fails something.

func TopLevelCommandNames(): string[] {
    return [
        "build",
        "run",
        "new",
        "init",
        "test",
        "format",
        "lint",
        "clean",
        "watch",
        "doc",
        "completion",
        "check",
        "fix",
        "query",
        "daemon",
        "add",
        "tidy",
        "remove",
        "update",
        "publish",
        "tree",
        "audit",
        "env",
        "doctor",
        "restore",
        "pack",
        "help"
    ]
}

func QueryCommandNames(): string[] {
    return [
        "batch",
        "symbols",
        "outline",
        "ast",
        "diagnostics",
        "type",
        "inspect",
        "definition",
        "def",
        "references",
        "refs",
        "completions",
        "doc",
        "hover",
        "call-graph",
        "implementors",
        "perf",
        "trusted",
        "help"
    ]
}

func CliReferenceDocs(): string {
    return File.ReadAllText(Path.Combine(Path.Combine(Path.Combine(CliRepositoryRoot(), "website"), "docs"), "cli-reference.md"))
}

test "every one of the 27 top-level commands is in nlc help, the zsh script AND the docs" {
    help := Nlc("help")
    assert help.ExitCode == 0
    assert help.Stderr.Trim().Length == 0

    zsh := Nlc("completion zsh")
    assert zsh.ExitCode == 0
    assert zsh.Stderr.Trim().Length == 0

    docs := CliReferenceDocs()
    names := TopLevelCommandNames()
    assert names.Length == 27

    i := 0
    while i < names.Length {
        assert help.Stdout.Contains(names[i])
        assert zsh.Stdout.Contains(names[i])
        assert docs.Contains("nlc " + names[i])
        i = i + 1
    }
}

test "every one of the 19 query subcommands is in nlc query help, the zsh script AND the docs" {
    queryHelp := Nlc("query help")
    assert queryHelp.ExitCode == 0
    assert queryHelp.Stderr.Trim().Length == 0

    zsh := Nlc("completion zsh")
    docs := CliReferenceDocs()
    names := QueryCommandNames()
    assert names.Length == 19

    i := 0
    while i < names.Length {
        assert queryHelp.Stdout.Contains(names[i])
        assert zsh.Stdout.Contains(names[i])
        assert docs.Contains("nlc query " + names[i])
        i = i + 1
    }
}

test "the retired idiom command is absent from help, the zsh script and the docs" {
    help := Nlc("help")
    zsh := Nlc("completion zsh")

    assert !help.Stdout.Contains("nlc idiom")
    assert !zsh.Stdout.Contains("nlc idiom")
    assert !CliReferenceDocs().Contains("nlc idiom")
}

// ═══ SLICE 45: THE SIX DEPENDENCY AND HOUSEKEEPING COMMANDS, PROVEN AS PROCESSES ══════════════
//
// These blocks replace the 21 console-reading bodies deleted from `tests/CliParityAuditTests.cs`
// that drove `AddCommand`, `TidyCommand`, `UpdateCommand`, `RemoveCommand`, `CleanCommand` and
// `CompletionCommand`. All six subjects are `.nl` files in
// `src/NSharpLang.Compiler.Core/` with NO C# counterpart, and all six deleted bodies
// called `XCommand.Execute(...)` IN PROCESS through a console capture — so none of them proved that
// `nlc <name>` reaches the command at all, and none could observe an exit code.
//
// THE ESTATE ALREADY STATES EVERY SENTENCE THESE BLOCKS OBSERVE. `AddCommandKernels.tests.nl`,
// `UpdateCommandKernels.tests.nl`, `RemoveCommandKernels.tests.nl`, `TidyCommandKernels.tests.nl`,
// `CleanCommandKernels.tests.nl` and `CompletionCommandKernels.tests.nl` pin each message as a
// LITERAL. What is missing there, and supplied here, is which STREAM the sentence reaches, what
// EXIT CODE the process returns, and what the command left on disk. Each claim is therefore made
// once on each side, and neither side can drift into agreement with a wrong answer.
//
// FOUR CROSS-COMMAND FACTS ARE STATED HERE FOR THE FIRST TIME, because each needs two commands or
// two arms side by side and every deleted body saw only one:
//   * the three missing-project sentences are NOT the same, and only `add` tells the user how to fix
//   * `update` and `remove` share their missing-package sentence WORD FOR WORD
//   * `add`'s failure usage and its `--help` usage differ, and only the latter mentions `--path`
//   * `add`'s two duplicate-dependency arms differ, and only the package arm offers a remedy

// ── running a command in a project directory ──────────────────────────────────
//
// `update`, `remove` and `add` take no `--project`: they read the CURRENT DIRECTORY. The deleted
// bodies simulated that with `Directory.SetCurrentDirectory`, which mutates process-global state
// and is why that whole file carried `[Collection("ProcessState")]`. A child process needs no such
// thing — its working directory is its own.

func NlcIn(workingDirectory: string, arguments: string): CliRun {
    return RunProcess("dotnet", "\"" + CliDll() + "\" " + arguments, workingDirectory)
}

func WriteProjectYml(directory: string, text: string) {
    File.WriteAllText(Path.Combine(directory, "project.yml"), text)
}

func ProjectWithNuGetDependency(prefix: string, name: string): string {
    directory := NewTempDirectory(prefix)
    WriteProjectYml(
        directory,
        "name: " + name + "\n" + "version: 1.0.0\n" + "backend: il\n" + "targetFramework: net10.0\n" + "\n" + "dependencies:\n" + "  - YamlDotNet@16.3.0\n"
    )
    return directory
}

// ═══ `nlc clean` ══════════════════════════════════════════════════════════════════════════════

test "nlc clean removes the three artifact directories, names them, and says nothing on stderr" {
    directory := NewTempDirectory("nlc-clean-artifacts")
    Directory.CreateDirectory(Path.Combine(directory, "bin"))
    Directory.CreateDirectory(Path.Combine(directory, "obj"))
    Directory.CreateDirectory(Path.Combine(directory, ".nlc"))

    run := Nlc("clean --project \"" + directory + "\"")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Removed 3 build artifact directories:")
    assert !Directory.Exists(Path.Combine(directory, "bin"))
    assert !Directory.Exists(Path.Combine(directory, "obj"))
    assert !Directory.Exists(Path.Combine(directory, ".nlc"))

    // THE LISTING IS ORDERED, WHICH THE DELETED BODY NEVER READ. It asserted the count sentence and
    // the three absences and stopped; a command that removed the right directories while printing
    // the wrong names would have passed it.
    dotNlcIndex := run.Stdout.IndexOf(".nlc", 0, StringComparison.Ordinal)
    binIndex := run.Stdout.IndexOf("bin", 0, StringComparison.Ordinal)
    objIndex := run.Stdout.IndexOf("obj", 0, StringComparison.Ordinal)
    assert dotNlcIndex >= 0
    assert binIndex > dotNlcIndex
    assert objIndex > binIndex

    Directory.Delete(directory, true)
}

test "nlc clean on a directory with nothing to remove still exits 0" {
    // THE CONTROL FOR THE COUNT SENTENCE: the number in `Removed 3 …` is a fact about this run and
    // not a constant, so a clean tree must not report it.
    directory := NewTempDirectory("nlc-clean-empty")

    run := Nlc("clean --project \"" + directory + "\"")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert !run.Stdout.Contains("Removed 3 build artifact")

    Directory.Delete(directory, true)
}

// ═══ `nlc completion` ═════════════════════════════════════════════════════════════════════════

test "nlc completion bash emits a bash script naming every top-level command" {
    run := Nlc("completion bash")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("clean")
    assert run.Stdout.Contains("watch")
    assert run.Stdout.Contains("doc")
    assert run.Stdout.Contains("completion")

    // AND IT IS A BASH SCRIPT, not a bare word list — which is the part the deleted body's four
    // `Contains` rows could not distinguish from any output containing those four words.
    assert run.Stdout.Contains("_nlc_commands=")
    assert run.Stdout.Contains("complete -F _nlc nlc")
    assert run.Stdout.Contains("COMPREPLY=(")

    // the same registry the estate pins, reached through the real binary
    names := TopLevelCommandNames()
    i := 0
    while i < names.Length {
        assert run.Stdout.Contains(names[i])
        i = i + 1
    }
}

test "nlc completion bash carries the three nested command lists too" {
    run := Nlc("completion bash")

    assert run.Stdout.Contains("_nlc_query_commands=")
    assert run.Stdout.Contains("_nlc_daemon_commands=")
    assert run.Stdout.Contains("_nlc_watch_commands=")
}

// ═══ `nlc update` ═════════════════════════════════════════════════════════════════════════════

test "nlc update --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("update --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("N# Update Dependencies")
    assert run.Stdout.Contains("Usage: nlc update [package] [options]")
}

test "nlc update with no project.yml exits 1 and writes to STDERR, leaving stdout silent" {
    directory := NewTempDirectory("nlc-update-noproject")

    run := NlcIn(directory, "update")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("No project.yml found.")

    Directory.Delete(directory, true)
}

test "nlc update with only a framework dependency exits 0 and writes to STDOUT" {
    // THE STREAM SPLIT IS THE CLAIM. This is a SUCCESS, so the sentence goes to stdout and stderr
    // stays silent — the exact mirror of the block above. The deleted bodies asserted each half in
    // isolation and never put the pair together.
    directory := NewTempDirectory("nlc-update-frameworkonly")
    WriteProjectYml(
        directory,
        "name: UpdateDemo\nversion: 1.0.0\nbackend: il\ntargetFramework: net10.0\n\ndependencies:\n  - framework: Microsoft.AspNetCore.App\n"
    )

    run := NlcIn(directory, "update")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("No NuGet dependencies to update.")

    Directory.Delete(directory, true)
}

test "nlc update names a package that is not in dependencies and exits 1" {
    directory := ProjectWithNuGetDependency("nlc-update-missingtarget", "UpdateDemo")

    run := NlcIn(directory, "update Serilog")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Package 'Serilog' not found in dependencies.")

    Directory.Delete(directory, true)
}

// ═══ `nlc remove` ═════════════════════════════════════════════════════════════════════════════

test "nlc remove --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("remove --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("N# Remove Dependency")
    assert run.Stdout.Contains("Usage: nlc remove <package>")
}

test "nlc remove with no arguments exits 1 and puts its usage on STDERR, not stdout" {
    // THE SAME SENTENCE REACHES A DIFFERENT STREAM depending on whether it was asked for. The
    // `--help` block above finds `Usage: nlc remove <package>` on STDOUT; here it is a failure.
    run := Nlc("remove")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Usage: nlc remove <package>")
}

test "nlc remove with no project.yml exits 1 and writes to stderr" {
    directory := NewTempDirectory("nlc-remove-noproject")

    run := NlcIn(directory, "remove Serilog")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("No project.yml found.")

    Directory.Delete(directory, true)
}

test "nlc remove names a package that is not in dependencies and exits 1" {
    directory := ProjectWithNuGetDependency("nlc-remove-missingdep", "RemoveDemo")

    run := NlcIn(directory, "remove Serilog")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Package 'Serilog' not found in dependencies.")

    Directory.Delete(directory, true)
}

// ═══ `nlc tidy` ═══════════════════════════════════════════════════════════════════════════════

func WriteTidyProject(directory: string, name: string, dependencies: string, program: string) {
    WriteProjectYml(
        directory,
        "name: " + name + "\n" + "entry: Program.nl\n" + "outputType: exe\n" + "targetFramework: net10.0\n" + "\n" + "dependencies:\n" + dependencies
    )
    File.WriteAllText(Path.Combine(directory, "Program.nl"), program)
}

func TidyStatusOf(payload: JsonElement, wanted: string): string {
    enumerator := payload.GetProperty("dependencies").EnumerateArray()
    while enumerator.MoveNext() {
        entry := enumerator.Current
        if TextOf(entry.GetProperty("name")) == wanted {
            return TextOf(entry.GetProperty("status"))
        }
    }

    throw new InvalidOperationException("The tidy envelope has no dependency named '" + wanted + "'.")
}

// `nlc tidy --help` is ALREADY pinned above, in the help-contract family, with exactly the rows
// `TidyCommand_Help_ShowsUsage` made — exit 0, a silent stderr, `Usage: nlc tidy [options]` and
// `N# Tidy`. Writing it a second time here was caught by the perturbation matrix, which reported
// 27 red blocks against 26 inverted ones because the two titles mangle to one test method name.
// The migration for that body is the inherited block; what is new is the row it never made.
test "nlc tidy --help documents the three dependency STATUSES the command can report" {
    run := Nlc("tidy --help")

    assert run.ExitCode == 0
    // THE DELETED BODY ASKED ONLY FOR `Contains("tidy")` AND `Contains("Usage")`, which any help
    // text for any command containing the word would satisfy. The help actually documents the
    // classification vocabulary, and it is the same three words the JSON envelope uses.
    assert run.Stdout.Contains("used")
    assert run.Stdout.Contains("possibly-unused")
    assert run.Stdout.Contains("unknown")
    assert run.Stdout.Contains("--fix")
    assert run.Stdout.Contains("schemaVersion")
}

test "nlc tidy with no project.yml exits 1 and writes the ERROR-PREFIXED sentence to stderr" {
    // THE LITERAL, NOT A KERNEL CALL. The deleted body compared this stream against a live call to
    // `ProgramCommandKernels.GetErrorLine(TidyCommandKernels.GetMissingProjectFileTextMessage())`,
    // so both sides were computed by the kernels and agreed by construction. The kernels' own text
    // is pinned in `TidyCommandKernels.tests.nl`; the sentence a user sees is pinned here.
    directory := NewTempDirectory("nlc-tidy-noproject")

    run := Nlc("tidy --project \"" + directory + "\"")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Trim() == "Error: No project.yml found. Run 'nlc new <name>' or 'nlc init' to create a project."

    Directory.Delete(directory, true)
}

test "nlc tidy --json uses a DIFFERENT missing-project sentence than the text arm does" {
    // THE DELETED BODY ASKED ONLY FOR `Contains("No project.yml")`, WHICH BOTH SENTENCES SATISFY,
    // so it could not see that the two arms differ. They do, and deliberately: the JSON arm names
    // "the specified directory" because a machine reader has no current directory to reason about.
    directory := NewTempDirectory("nlc-tidy-jsonnoproject")

    run := Nlc("tidy --project \"" + directory + "\" --json")

    assert run.ExitCode == 1
    assert run.Stderr.Trim().Length == 0

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("schemaVersion").GetInt32() == 1
    assert TextOf(root.GetProperty("command")) == "tidy"
    assert !root.GetProperty("ok").GetBoolean()
    assert TextOf(root.GetProperty("error").GetProperty("message")) == "No project.yml found in the specified directory."
    document.Dispose()

    // …and the text arm's sentence is genuinely a different string
    textRun := Nlc("tidy --project \"" + directory + "\"")
    assert !textRun.Stderr.Contains("No project.yml found in the specified directory.")

    Directory.Delete(directory, true)
}

test "nlc tidy --json classifies each dependency as used, possibly-unused or unknown" {
    directory := NewTempDirectory("nlc-tidy-json")
    WriteTidyProject(
        directory,
        "TidyClassification",
        "  - nuget: Newtonsoft.Json\n    version: 13.0.3\n" + "  - nuget: Serilog.Sinks.Console\n    version: 5.0.1\n" + "  - nuget: Polly\n    version: 8.0.0\n",
        "  import  Newtonsoft.Json.Linq // used by tidy import extraction\n\nfunc Main() {\n    print \"ok\"\n}\n"
    )

    run := Nlc("tidy --project \"" + directory + "\" --json")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert TidyStatusOf(root, "Newtonsoft.Json") == "used"
    assert TidyStatusOf(root, "Serilog.Sinks.Console") == "possibly-unused"
    assert TidyStatusOf(root, "Polly") == "unknown"

    // EVERY ROW CARRIES A REASON, which the deleted body never read — and the three reasons are
    // different sentences, so the status field is not the only thing an LLM consumer can act on.
    enumerator := root.GetProperty("dependencies").EnumerateArray()
    reasons := 0
    while enumerator.MoveNext() {
        assert TextOf(enumerator.Current.GetProperty("reason")).Length > 0
        reasons = reasons + 1
    }
    assert reasons == 3
    document.Dispose()

    Directory.Delete(directory, true)
}

test "the tidy envelope's ok field reports CLEANLINESS, not success, and exit 0 can carry ok:false" {
    // A PRODUCT FINDING, MEASURED AND RECORDED RATHER THAN FIXED. Everywhere else in `nlc` — `check`
    // with 246 errors, `tidy` with no project.yml — `ok:false` accompanies a failure. In `tidy`'s
    // success path it means "no possibly-unused dependency was found", so a consumer reading `ok`
    // alone cannot tell "your project has an unused dependency" from "the command failed"; only the
    // exit code separates them. The deleted body asserted `Assert.Equal(0, exitCode)` and read the
    // `dependencies` array, and never read `ok` on this path at all.
    unclean := NewTempDirectory("nlc-tidy-ok-unclean")
    WriteTidyProject(
        unclean,
        "TidyUnclean",
        "  - nuget: Serilog.Sinks.Console\n    version: 5.0.1\n",
        "func Main() {\n    print \"ok\"\n}\n"
    )

    clean := NewTempDirectory("nlc-tidy-ok-clean")
    WriteTidyProject(
        clean,
        "TidyClean",
        "  - nuget: Newtonsoft.Json\n    version: 13.0.3\n",
        "import Newtonsoft.Json.Linq\n\nfunc Main() {\n    print \"ok\"\n}\n"
    )

    uncleanRun := Nlc("tidy --project \"" + unclean + "\" --json")
    cleanRun := Nlc("tidy --project \"" + clean + "\" --json")

    assert uncleanRun.ExitCode == 0
    assert cleanRun.ExitCode == 0

    uncleanDocument := JsonDocument.Parse(uncleanRun.Stdout)
    cleanDocument := JsonDocument.Parse(cleanRun.Stdout)

    // SAME EXIT CODE, OPPOSITE `ok`.
    assert !uncleanDocument.RootElement.GetProperty("ok").GetBoolean()
    assert cleanDocument.RootElement.GetProperty("ok").GetBoolean()

    uncleanDocument.Dispose()
    cleanDocument.Dispose()

    Directory.Delete(unclean, true)
    Directory.Delete(clean, true)
}

test "nlc tidy without --json prints a table and no JSON at all" {
    directory := NewTempDirectory("nlc-tidy-text")
    WriteTidyProject(
        directory,
        "TidyTextClassification",
        "  - nuget: Serilog.Sinks.Console\n    version: 5.0.1\n",
        "func Main() {\n    print \"ok\"\n}\n"
    )

    run := Nlc("tidy --project \"" + directory + "\"")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Package")
    assert run.Stdout.Contains("Serilog.Sinks.Console")
    assert run.Stdout.Contains("possibly-unused")
    assert !run.Stdout.Contains("\"command\"")

    // AND IT TELLS THE USER WHAT TO DO NEXT, which the deleted body did not read.
    assert run.Stdout.Contains("Status")
    assert run.Stdout.Contains("Reason")
    assert run.Stdout.Contains("Run 'nlc tidy --fix' to remove them.")

    Directory.Delete(directory, true)
}

test "nlc tidy --fix rewrites project.yml removing ONLY the package it named" {
    // THE DATA-LOSS DEFECT, END TO END — THE ONE ARM NO KERNEL BLOCK CAN MAKE, because the loss is
    // a FILE, not a return value. `nlc tidy --fix` rewrites `project.yml` from a line filter whose
    // package match used to be a BARE PREFIX. On exactly this project the report named ONE
    // dependency and the file lost THREE lines: `Serilog.Sinks` (correctly) plus
    // `Serilog.SinksExtra` and `Serilog.Sinks.Console` — different packages, sitting in a
    // `testDependencies:` section `TidyCommand` never classified and the table never printed.
    //
    // The count in the message and the count of vanished lines are read TOGETHER here, which is
    // what makes the row able to fail: a filter that over-deletes still prints "Removed 1".
    directory := NewTempDirectory("nlc-tidy-fix")
    WriteProjectYml(
        directory,
        "name: TidyFix\n" + "entry: Program.nl\n" + "outputType: exe\n" + "targetFramework: net10.0\n" + "\n" + "dependencies:\n" + "  - Serilog.Sinks@1.0.0\n" + "  - Newtonsoft.Json@13.0.3\n" + "\n" + "testDependencies:\n" + "  - Serilog.SinksExtra@2.0.0\n" + "  - Serilog.Sinks.Console@5.0.1\n"
    )
    File.WriteAllText(
        Path.Combine(directory, "Program.nl"),
        "import Newtonsoft.Json.Linq\n\nfunc Main() {\n    print \"ok\"\n}\n"
    )

    projectPath := Path.Combine(directory, "project.yml")
    before := File.ReadAllLines(projectPath).Length

    run := Nlc("tidy --fix --project \"" + directory + "\"")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Removed 1 possibly-unused dependency.")

    rewritten := File.ReadAllText(projectPath)
    // THE NEGATIVE HALF: the one package the report named is gone.
    assert !rewritten.Contains("Serilog.Sinks@1.0.0")
    // THE POSITIVE HALF: everything the report did NOT name survives, prefix or not.
    assert rewritten.Contains("  - Newtonsoft.Json@13.0.3")
    assert rewritten.Contains("  - Serilog.SinksExtra@2.0.0")
    assert rewritten.Contains("  - Serilog.Sinks.Console@5.0.1")
    assert rewritten.Contains("testDependencies:")
    // ONE line left, not three.
    assert File.ReadAllLines(projectPath).Length == before - 1

    // IDEMPOTENCE: a second `--fix` finds nothing to remove and leaves the file exactly as it was.
    second := Nlc("tidy --fix --project \"" + directory + "\"")

    assert second.ExitCode == 0
    assert second.Stdout.Contains("Nothing to remove.")
    assert File.ReadAllText(projectPath) == rewritten

    Directory.Delete(directory, true)
}

// ═══ `nlc add` ════════════════════════════════════════════════════════════════════════════════

test "nlc add --help exits 0 and documents the --path option" {
    run := Nlc("add --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("--path")
    assert run.Stdout.Contains("N# Add Dependency")
    assert run.Stdout.Contains("Usage: nlc add <package> [options]")
}

test "nlc add with no arguments exits 1 and its FAILURE usage omits --path entirely" {
    // A FINDING NEITHER DELETED BODY COULD REACH. `AddCommand_Help_ShowsPathOption` read `--path`
    // off the help text and `AddCommand_NoArgs_ReturnsUsage` read a `Usage:` line off stderr; the
    // two lived in different bodies, so nothing compared them. They are DIFFERENT usage texts, and
    // the one a user actually hits on failure does not mention the option at all.
    run := Nlc("add")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Usage: nlc add <package> [--version <ver>]")
    assert run.Stderr.Contains("nlc add <package>@<version>")
    assert !run.Stderr.Contains("--path")

    // …while the help text, on stdout, spells all three forms
    help := Nlc("add --help")
    assert help.Stdout.Contains("Usage: nlc add <package> [options]")
    assert help.Stdout.Contains("nlc add --path <local-project>")
}

test "nlc add with no project.yml exits 1 and is the ONLY one of the three that says how to fix it" {
    // THE THREE COMMANDS DO NOT SHARE THIS SENTENCE. `update` and `remove` both stop at
    // "No project.yml found."; only `add` continues into a remedy. Each deleted body asserted its
    // own command's `Contains` and could never have noticed.
    addDirectory := NewTempDirectory("nlc-add-noproject")
    updateDirectory := NewTempDirectory("nlc-update-noproject-cmp")
    removeDirectory := NewTempDirectory("nlc-remove-noproject-cmp")

    addRun := NlcIn(addDirectory, "add Serilog@3.1.0")
    updateRun := NlcIn(updateDirectory, "update")
    removeRun := NlcIn(removeDirectory, "remove Serilog")

    assert addRun.ExitCode == 1
    assert addRun.Stdout.Trim().Length == 0
    assert addRun.Stderr.Trim() == "No project.yml found. Run 'nlc new <name>' or 'nlc init' to create a project."

    assert updateRun.Stderr.Trim() == "No project.yml found."
    assert removeRun.Stderr.Trim() == "No project.yml found."
    assert !updateRun.Stderr.Contains("nlc init")
    assert !removeRun.Stderr.Contains("nlc init")

    Directory.Delete(addDirectory, true)
    Directory.Delete(updateDirectory, true)
    Directory.Delete(removeDirectory, true)
}

test "nlc add inserts a package INSIDE the dependencies block, before the next top-level key" {
    directory := NewTempDirectory("nlc-add-inline")
    WriteProjectYml(
        directory,
        "name: AddDemo\nversion: 1.0.0\nbackend: il\n\ndependencies:\n  - Newtonsoft.Json@13.0.3\ntargetFramework: net10.0\n"
    )

    run := NlcIn(directory, "add Serilog@3.1.0")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("Added Serilog@3.1.0 to project.yml")

    projectYaml := File.ReadAllText(Path.Combine(directory, "project.yml"))
    addedIndex := projectYaml.IndexOf("Serilog@3.1.0", 0, StringComparison.Ordinal)
    existingIndex := projectYaml.IndexOf("Newtonsoft.Json@13.0.3", 0, StringComparison.Ordinal)
    nextTopLevelIndex := projectYaml.IndexOf("targetFramework: net10.0", 0, StringComparison.Ordinal)

    assert existingIndex >= 0
    assert addedIndex > existingIndex
    assert nextTopLevelIndex > addedIndex

    // THE INDENTATION IS THE POINT AND THE DELETED BODY NEVER READ IT: a line inserted at the wrong
    // indent is still "before targetFramework" and still passes an index comparison, while
    // producing a project.yml that no longer parses.
    assert projectYaml.Contains("  - Serilog@3.1.0\n")

    // and the generated props are refreshed by the same run
    assert File.Exists(Path.Combine(Path.Combine(directory, "obj"), "project.g.props"))

    Directory.Delete(directory, true)
}

test "nlc add rejects a duplicate package case-insensitively and leaves project.yml untouched" {
    directory := NewTempDirectory("nlc-add-duppackage")
    WriteProjectYml(
        directory,
        "name: AddDuplicatePackageDemo\nversion: 1.0.0\nbackend: il\ntargetFramework: net10.0\n\ndependencies:\n  - Newtonsoft.Json@13.0.3\n"
    )
    before := File.ReadAllText(Path.Combine(directory, "project.yml"))

    run := NlcIn(directory, "add newtonsoft.json@14.0.0")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("already in dependencies")

    // THE SENTENCE ECHOES THE USER'S CASING, NOT THE STORED CASING — measured, and a detail the
    // deleted body's `Contains("already in dependencies")` could not see.
    assert run.Stderr.Contains("'newtonsoft.json' is already in dependencies.")
    assert run.Stderr.Contains("Use 'nlc update' to change the version.")

    // THE FILE IS BYTE-IDENTICAL. The deleted body checked that `13.0.3` survived and that `14.0.0`
    // was absent, which a command that rewrote the file some other way could still satisfy.
    assert File.ReadAllText(Path.Combine(directory, "project.yml")) == before

    Directory.Delete(directory, true)
}

test "nlc add rejects a duplicate project reference, and that arm offers NO remedy" {
    // THE TWO DUPLICATE ARMS ARE DIFFERENT ANSWERS. Both end in "already in dependencies", which is
    // all the deleted bodies asserted — but only the package arm tells the user about `nlc update`,
    // and there is no equivalent for a project reference.
    directory := NewTempDirectory("nlc-add-dupproject")
    Directory.CreateDirectory(Path.Combine(directory, "Shared"))
    File.WriteAllText(
        Path.Combine(Path.Combine(directory, "Shared"), "project.yml"),
        "name: Shared\nversion: 1.0.0\ntargetFramework: net10.0\noutputType: library\n"
    )
    WriteProjectYml(
        directory,
        "name: AddDuplicateProjectDemo\nversion: 1.0.0\nbackend: il\ntargetFramework: net10.0\n\ndependencies:\n  - project: Shared/project.yml\n"
    )
    before := File.ReadAllText(Path.Combine(directory, "project.yml"))

    run := NlcIn(directory, "add --path shared/PROJECT.yml")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0
    assert run.Stderr.Contains("Project reference 'shared/PROJECT.yml' is already in dependencies.")
    assert !run.Stderr.Contains("Use 'nlc update' to change the version.")

    assert File.ReadAllText(Path.Combine(directory, "project.yml")) == before

    Directory.Delete(directory, true)
}

test "nlc add --path with a directory writes the project.yml inside it, and that entry builds" {
    // `nlc add --path ../MathLib` is the example `nlc add --help` prints, and it used to write
    // `project: ../MathLib` verbatim -- an entry every later `nlc build` refused with "Project file
    // not found". The written entry is the file now, and the proof is that the consumer builds.
    root := NewTempDirectory("nlc-add-path-directory")
    library := Path.Combine(root, "MathLib")
    app := Path.Combine(root, "App")
    Directory.CreateDirectory(library)
    Directory.CreateDirectory(app)
    WriteProjectYml(library, "name: MathLib\nversion: 1.0.0\ntargetFramework: net10.0\noutputType: library\n")
    File.WriteAllText(Path.Combine(library, "Calc.nl"), "namespace MathLib\n\nclass Calc {\n    static func Add(a: int, b: int): int {\n        return a + b\n    }\n}\n")
    WriteProjectYml(app, "name: App\nversion: 1.0.0\ntargetFramework: net10.0\nentry: main.nl\noutputType: exe\n")
    File.WriteAllText(Path.Combine(app, "main.nl"), "import MathLib\n\nfunc main() {\n    print Calc.Add(2, 3).ToString()\n}\n")

    added := NlcIn(app, "add --path ../MathLib/")

    assert added.ExitCode == 0, added.Stderr
    assert added.Stdout.Contains("Added project reference '../MathLib/project.yml' to project.yml")
    assert File.ReadAllText(Path.Combine(app, "project.yml")).Contains("  - project: ../MathLib/project.yml\n")

    // The same project in three other spellings is one reference, decided by its full path.
    for spelling in ["../MathLib", "../MathLib/./project.yml", "\"" + Path.Combine(library, "project.yml") + "\""] {
        again := NlcIn(app, "add --path " + spelling)
        assert again.ExitCode == 1, spelling + ": " + again.Stdout
        assert again.Stderr.Contains("is already in dependencies."), spelling + ": " + again.Stderr
    }

    run := NlcIn(app, "run")
    assert run.ExitCode == 0, run.Stdout + run.Stderr
    assert run.Stdout.Contains("5")

    Directory.Delete(root, true)
}

test "nlc add --path refuses a missing path, a directory with no project.yml and a csproj, and writes nothing" {
    root := NewTempDirectory("nlc-add-path-refused")
    app := Path.Combine(root, "App")
    Directory.CreateDirectory(app)
    Directory.CreateDirectory(Path.Combine(root, "Empty"))
    WriteProjectYml(app, "name: App\nversion: 1.0.0\ntargetFramework: net10.0\noutputType: exe\n")
    before := File.ReadAllText(Path.Combine(app, "project.yml"))

    missing := NlcIn(app, "add --path ../Missing")
    assert missing.ExitCode == 1
    assert missing.Stdout.Trim().Length == 0
    assert missing.Stderr.Contains("Project reference '../Missing' not found (resolved to ")
    assert missing.Stderr.Contains("Pass a project.yml file or a directory that contains one.")

    empty := NlcIn(app, "add --path ../Empty")
    assert empty.ExitCode == 1
    assert empty.Stderr.Contains("'../Empty' is a directory with no project.yml in it.")

    // A .csproj is not an N# project: `nlc build` could not build the entry, so it is not written.
    File.WriteAllText(Path.Combine(Path.Combine(root, "Empty"), "Lib.csproj"), "<Project Sdk=\"Microsoft.NET.Sdk\" />\n")
    csproj := NlcIn(app, "add --path ../Empty/Lib.csproj")
    assert csproj.ExitCode == 1
    assert csproj.Stderr.Contains("'../Empty/Lib.csproj' is not an N# project.")

    assert File.ReadAllText(Path.Combine(app, "project.yml")) == before

    Directory.Delete(root, true)
}

// ═══ THE TWO CROSS-COMMAND SENTENCES ══════════════════════════════════════════════════════════

test "nlc update and nlc remove share their missing-package sentence WORD FOR WORD" {
    // Two commands, two `.nl` owners, ONE sentence. The two deleted bodies each asserted the same
    // string in isolation, so neither said the commands agree — and neither would have noticed if
    // one of them drifted.
    updateDirectory := ProjectWithNuGetDependency("nlc-shared-update", "UpdateDemo")
    removeDirectory := ProjectWithNuGetDependency("nlc-shared-remove", "RemoveDemo")

    updateRun := NlcIn(updateDirectory, "update Serilog")
    removeRun := NlcIn(removeDirectory, "remove Serilog")

    assert updateRun.Stderr.Trim() == "Package 'Serilog' not found in dependencies."
    assert updateRun.Stderr.Trim() == removeRun.Stderr.Trim()
    assert updateRun.ExitCode == removeRun.ExitCode
    assert updateRun.ExitCode == 1

    Directory.Delete(updateDirectory, true)
    Directory.Delete(removeDirectory, true)
}

test "every one of the six commands reaches its N#-owned implementation through nlc dispatch" {
    // THE CLAIM NO DELETED BODY COULD MAKE AT ALL. All 21 of them called `XCommand.Execute(...)` in
    // process, so a registry that lost the mapping from `nlc add` to `AddCommand` would have left
    // every one of them green while the shipped CLI reported an unknown command.
    add := Nlc("add --help")
    tidy := Nlc("tidy --help")
    update := Nlc("update --help")
    remove := Nlc("remove --help")
    clean := Nlc("clean --help")
    completion := Nlc("completion --help")

    assert add.ExitCode == 0
    assert tidy.ExitCode == 0
    assert update.ExitCode == 0
    assert remove.ExitCode == 0
    assert clean.ExitCode == 0
    assert completion.ExitCode == 0

    assert add.Stdout.Contains("N# Add Dependency")
    assert tidy.Stdout.Contains("N# Tidy")
    assert update.Stdout.Contains("N# Update Dependencies")
    assert remove.Stdout.Contains("N# Remove Dependency")
    assert clean.Stdout.Contains("N# Clean")
    assert completion.Stdout.Contains("completion")

    // …and the negative control: a name the registry does NOT carry fails
    unknown := Nlc("addd --help")
    assert unknown.ExitCode != 0
}

// ═══ THE TWO DECISIONS THAT RETIRE WITH A C# SUBJECT ══════════════════════════════════════════
//
// `Commands/QueryCommand.cs:108` and `Program.cs:581/:584/:633` are the closeout inventory's
// `(b)` bucket: residues that are not moved to an N# owner because the file holding them is itself
// scheduled for deletion. That is a reason not to MOVE them. It is not a reason to let them retire
// UNOBSERVED — a deletion that silently changes the order of an LLM-facing array, or the labels on a
// diff a human is about to apply, is exactly the kind of regression the campaign exists to prevent.
//
// The blocks below observe the SHIPPED BINARY, so they outlive whatever implements it. When
// `QueryCommand.cs` and `Program.cs` are deleted, these rows keep asking the same questions of
// whatever answers in their place, and a changed answer fails by name.

// ── `nlc query ast` — the compilation-unit ORDER ──────────────────────────────────────────────

func WriteOrderingProject(directory: string) {
    WriteProjectYml(
        directory,
        "name: AstOrdering\n" + "entry: Program.nl\n" + "outputType: exe\n" + "targetFramework: net10.0\n"
    )
    File.WriteAllText(Path.Combine(directory, "Program.nl"), "func Main() {\n    print \"ok\"\n}\n")
    File.WriteAllText(Path.Combine(directory, "Zeta.nl"), "func Zed(): int {\n    return 1\n}\n")
    File.WriteAllText(Path.Combine(directory, "Beta.nl"), "func Bet(): int {\n    return 2\n}\n")
    File.WriteAllText(Path.Combine(directory, "alpha.nl"), "func Alp(): int {\n    return 3\n}\n")
}

func AstFileNameAt(payload: JsonElement, index: int): string {
    return Path.GetFileName(TextOf(ElementAt(payload.GetProperty("files"), index).GetProperty("file"))) ?? ""
}

test "nlc query ast orders its files ORDINALLY, so every capital sorts before every lowercase" {
    // THE DECISION: `QueryCommand.cs:108` sorts the compilation units with `StringComparer.Ordinal`.
    // Nothing anywhere asserted that before this block — no estate contract reads the order of the
    // `files` array, and the two `.tests.nl` comments that mention `CompilationUnits` are epitaphs
    // for deleted bodies. The choice is observable and consequential: an LLM diffing two `ast` runs
    // sees a reordered array as a change.
    //
    // `Beta.nl`, `Program.nl`, `Zeta.nl`, `alpha.nl` is the ORDINAL order. Under
    // `OrdinalIgnoreCase` — the other comparer a maintainer would reach for — `alpha.nl` would come
    // FIRST, so this fixture separates the two rather than merely agreeing with both.
    directory := NewTempDirectory("nlc-ast-order")
    WriteOrderingProject(directory)

    run := Nlc("query ast --project \"" + directory + "\"")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("ok").GetBoolean()
    assert root.GetProperty("files").GetArrayLength() == 4

    assert AstFileNameAt(root, 0) == "Beta.nl"
    assert AstFileNameAt(root, 1) == "Program.nl"
    assert AstFileNameAt(root, 2) == "Zeta.nl"
    assert AstFileNameAt(root, 3) == "alpha.nl"
    document.Dispose()

    Directory.Delete(directory, true)
}

test "the ast order is STABLE across runs, so a consumer can diff two envelopes" {
    // The order above could be an accident of dictionary iteration rather than a sort. Two runs of
    // the same project answering the same sequence is what makes it a contract.
    directory := NewTempDirectory("nlc-ast-order-stable")
    WriteOrderingProject(directory)

    first := Nlc("query ast --project \"" + directory + "\"")
    second := Nlc("query ast --project \"" + directory + "\"")

    assert first.ExitCode == 0
    assert second.ExitCode == 0

    firstDocument := JsonDocument.Parse(first.Stdout)
    secondDocument := JsonDocument.Parse(second.Stdout)
    assert AstFileNameAt(firstDocument.RootElement, 0) == AstFileNameAt(secondDocument.RootElement, 0)
    assert AstFileNameAt(firstDocument.RootElement, 3) == AstFileNameAt(secondDocument.RootElement, 3)
    firstDocument.Dispose()
    secondDocument.Dispose()

    Directory.Delete(directory, true)
}

// ── `nlc format --diff` — the unified-diff LABELS ─────────────────────────────────────────────

func WriteMisformattedFile(path: string) {
    File.WriteAllText(path, "func  Main( ) {\n        print \"x\"\n}\n")
}

test "nlc format --diff labels the two sides a/PATH and b/PATH, git-style" {
    // THE DECISION: `Program.cs:633` composes `$"a/{relativePath}"` and `$"b/{relativePath}"`. The
    // RENDERER is already N# — `UnifiedDiff.nl` owns the `--- ` and `+++ ` prefixes — but
    // `UnifiedDiff.tests.nl` states outright that "a label is never inspected", so the N# side is
    // PROVEN INDIFFERENT to exactly the text C# decides. Nothing else observed it.
    //
    // The prefixes are what let the output be piped into `git apply` / `patch -p1`, so they are a
    // compatibility contract, not decoration.
    directory := NewTempDirectory("nlc-format-diff")
    WriteProjectYml(directory, "name: FormatDiff\nentry: messy.nl\noutputType: exe\ntargetFramework: net10.0\n")
    WriteMisformattedFile(Path.Combine(directory, "messy.nl"))

    run := Nlc("format --project \"" + directory + "\" --diff messy.nl")

    assert run.ExitCode == 0
    assert run.Stdout.Contains("--- a/messy.nl")
    assert run.Stdout.Contains("+++ b/messy.nl")

    // …and the before label really precedes the after label, which a pair of `Contains` cannot say.
    assert run.Stdout.IndexOf("--- a/messy.nl") < run.Stdout.IndexOf("+++ b/messy.nl")

    // A CONTROL: the label carries the PATH, not a fixed word. A file in a subdirectory proves the
    // relative path reaches the label instead of just its file name.
    nested := Path.Combine(directory, "sub")
    Directory.CreateDirectory(nested)
    WriteMisformattedFile(Path.Combine(nested, "deep.nl"))

    nestedRun := Nlc("format --project \"" + directory + "\" --diff sub/deep.nl")
    assert nestedRun.ExitCode == 0
    assert nestedRun.Stdout.Contains("--- a/sub/deep.nl")
    assert nestedRun.Stdout.Contains("+++ b/sub/deep.nl")

    Directory.Delete(directory, true)
}

test "nlc format --diff writes NOTHING for a file that is already formatted" {
    // The negative half of the same claim: the labels appear because a diff exists, not on every
    // run. Without this row the block above could pass against a command that always printed a
    // header.
    directory := NewTempDirectory("nlc-format-diff-clean")
    WriteProjectYml(directory, "name: FormatDiffClean\nentry: tidy.nl\noutputType: exe\ntargetFramework: net10.0\n")
    File.WriteAllText(Path.Combine(directory, "tidy.nl"), "func Main() {\n    print \"x\"\n}\n")

    run := Nlc("format --project \"" + directory + "\" --diff tidy.nl")

    assert run.ExitCode == 0
    assert !run.Stdout.Contains("--- a/")
    assert !run.Stdout.Contains("+++ b/")

    Directory.Delete(directory, true)
}

test "nlc format preserves explicit private field metadata through the compiled output" {
    directory := NewTempDirectory("nlc-format-private-fields")
    try {
        WriteProjectYml(
            directory,
            "name: FormatterFieldVisibilityProbe\nbackend: il\noutputType: exe\ntargetFramework: net10.0\n"
        )
        sourcePath := Path.Combine(directory, "Program.nl")
        File.WriteAllText(
            sourcePath,
            "namespace FormatterFieldVisibilityProbe\n\nimport System.Reflection\n\nclass State {\nprivate id: int = 1\nprivate _state: string = \"ready\"\nprivate readonly _stamp: int = 2\n\nstatic func Observe(): string {\nflags := BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.DeclaredOnly\nidField := typeof(State).GetField(\"id\", flags)\nstateField := typeof(State).GetField(\"_state\", flags)\nstampField := typeof(State).GetField(\"_stamp\", flags)\nif idField == null || stateField == null || stampField == null {\nreturn \"missing\"\n}\nreturn idField.get_IsPrivate().ToString() + \"|\" + stateField.get_IsPrivate().ToString() + \"|\" + stampField.get_IsPrivate().ToString() + \"|\" + stampField.get_IsInitOnly().ToString()\n}\n}\n\nfunc main() {\nprint State.Observe()\n}\n"
        )

        formattedRun := Nlc("format --project \"" + directory + "\" Program.nl")
        assert formattedRun.ExitCode == 0, formattedRun.Stdout + formattedRun.Stderr
        formatted := File.ReadAllText(sourcePath)
        assert formatted.Contains("    private id: int = 1")
        assert formatted.Contains("    private _state: string = \"ready\"")
        assert formatted.Contains("    private readonly _stamp: int = 2")

        build := Nlc("build --project \"" + directory + "\"")
        assert build.ExitCode == 0, build.Stdout + build.Stderr
        assemblyPath := Path.Combine(directory, "bin/Debug/net10.0/FormatterFieldVisibilityProbe.dll")
        execution := RunProcess("dotnet", "\"" + assemblyPath + "\"", directory)
        assert execution.ExitCode == 0, execution.Stdout + execution.Stderr
        assert execution.Stdout == "True|True|True|True" + Environment.NewLine, execution.Stdout
        assert execution.Stderr == "", execution.Stderr
    } finally {
        Directory.Delete(directory, true)
    }
}

// A CHILD THAT IS FED ON STDIN — AND WHY IT GOES THROUGH A SHELL.
//
// The portable spelling is `RedirectStandardInput = true` followed by
// `process.StandardInput.Write(text)`. IT DOES NOT EMIT, and the measurement is narrower than that:
// a project whose ONLY unusual line is `startInfo.RedirectStandardInput = true` declines, while the
// same project with `RedirectStandardOutput` builds. The unmodeled member is the
// `ProcessStartInfo.RedirectStandardInput` SETTER, not `Process.StandardInput` — which is why
// `RunProcess` above can drain both output pipes and still not feed one.
// The recovery is not a weakening — a shell redirect is how a user actually reaches
// `--stdin` (`cat file.nl | nlc format --stdin`), so the route below is the documented one rather
// than a test-only harness trick. The source is written to a file first so no quoting of N# source
// has to survive two layers of shell.
func NlcWithStdinFile(arguments: string, inputPath: string): CliRun {
    command := "exec dotnet '" + CliDll() + "' " + arguments + " < '" + inputPath + "'"
    return RunProcess("/bin/sh", "-c \"" + command + "\"", Path.GetTempPath())
}

func WriteStdinSource(directory: string): string {
    path := Path.Combine(directory, "piped-source.nl")
    File.WriteAllText(path, "func  Main( ) {\n        print \"x\"\n}\n")
    return path
}

test "nlc format --stdin --diff calls the anonymous input stdin.nl on BOTH sides of the diff" {
    // THE DECISION: `Program.cs:581` names the piped source `stdin.nl` and `:584` labels the two
    // sides `a/stdin.nl` / `b/stdin.nl`. There is no file on disk, so the name is INVENTED — the
    // purest product decision in this bucket — and nothing observed it before this block.
    //
    // The name is not private: the formatter reports parse errors against it, and the diff is meant
    // to be applicable, so `stdin.nl` is what a user reads and what a tool matches on.
    directory := NewTempDirectory("nlc-format-stdin")
    source := WriteStdinSource(directory)

    run := NlcWithStdinFile("format --stdin --diff", source)

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("--- a/stdin.nl")
    assert run.Stdout.Contains("+++ b/stdin.nl")
    assert run.Stdout.IndexOf("--- a/stdin.nl") < run.Stdout.IndexOf("+++ b/stdin.nl")

    // The diff is real, not just a header: the formatter's answer is in the body.
    assert run.Stdout.Contains("-func  Main( ) {")
    assert run.Stdout.Contains("+func Main() {")

    Directory.Delete(directory, true)
}

test "nlc format --stdin without --diff writes the formatted source and never names stdin.nl" {
    // The control for the block above: `stdin.nl` belongs to the DIFF arm. On the plain arm the
    // invented name never reaches the user, so a build that leaked it everywhere fails here.
    directory := NewTempDirectory("nlc-format-stdin-plain")
    source := WriteStdinSource(directory)

    run := NlcWithStdinFile("format --stdin", source)

    assert run.ExitCode == 0
    assert run.Stdout == "func Main() {\n    print \"x\"\n}\n"
    assert !run.Stdout.Contains("stdin.nl")

    Directory.Delete(directory, true)
}

// ═══ THE DOCUMENTED TEST-DSL SURFACE IS EXACTLY WHAT THE RUNNER ACCEPTS ═══════════════════════
//
// PRODUCT DEFECT, PINNED AND FIXED HERE: "the documented `skip` form fails to emit".
// `website/docs` published `test "desc" skip "reason" { }` — the `cli-reference` comparison table
// even scored it 5 — and the form could not be built. `nlc test` answered with one sentence,
// `This product path requires successful N# columnar emission after analysis passes.`: NO code, NO
// line, NO column, NO reason. The whole FILE declined, so every PASSING test beside it was lost too.
//
// The skip CAPABILITY stays declined — 020 slice 2 measured it (zero consumers across 2,818
// attributed test methods) and nothing below builds, emits or reports a skipped test. What these
// rows pin is the other half: the refusal now reaches the developer as `NL323` with a position and
// a suggestion, and the DOCS no longer promise a form the runner refuses. Both halves must hold:
// a precise diagnostic with lying docs is still a defect, and honest docs with a bare decline is
// still one.

func WriteSkipFormTestProject(directory: string) {
    File.WriteAllText(
        Path.Combine(directory, "project.yml"),
        "name: SkipForm.Tests\n" + "version: 1.0.0\n" + "backend: il\n" + "outputType: library\n" + "targetFramework: net10.0\n"
    )

    // Line 3 is the passing test and line 7 is the documented skip form, EXACTLY as
    // `website/docs/for-go-developers.md` used to publish it.
    File.WriteAllText(
        Path.Combine(directory, "Probe.tests.nl"),
        "namespace SkipForm\n" + "\n" + "test \"plain baseline\" {\n" + "    assert 1 + 1 == 2\n" + "}\n" + "\n" + "test \"needs network\" skip \"CI has no network\" {\n" + "    // skipped\n" + "}\n"
    )
}

test "the documented skip form is refused as NL323 at its own line, not as a bare emit decline" {
    directory := NewTempDirectory("nlc-test-skip-form")
    try {
        WriteSkipFormTestProject(directory)

        run := Nlc("test --project \"" + directory + "\" --no-cache")

        assert run.ExitCode == 1

        // THE CODE, THE POSITION AND THE REASON — the three things the old decline had none of.
        assert run.Stderr.Contains("NL323")
        assert run.Stderr.Contains("test 'needs network' declares 'skip', which is parsed for forward compatibility but is not compiled by 'nlc test'")
        // The file, the LINE and the COLUMN. The name is matched without its directory because
        // `Path.GetTempPath()` and the path the CLI prints differ by the `/private` symlink on macOS.
        assert run.Stderr.Contains("Probe.tests.nl:7:1")
        assert run.Stderr.Contains("Delete the skip clause and its reason")

        // AND NOT the sentence the defect was filed for.
        assert !run.Stderr.Contains("This product path requires successful N# columnar emission after analysis passes.")
        assert !run.Stdout.Contains("This product path requires successful N# columnar emission after analysis passes.")
        assert !run.Stderr.Contains("parse.declaration-scan")
    } finally {
        Directory.Delete(directory, true)
    }
}

test "deleting ONLY the skip clause makes the same file build and run — the refusal is the clause's" {
    // The control. Without it the row above would pass just as well against a runner that refused
    // every test file, and the claim "the clause is what is refused" would be untested.
    directory := NewTempDirectory("nlc-test-skip-form-control")
    try {
        WriteSkipFormTestProject(directory)
        File.WriteAllText(
            Path.Combine(directory, "Probe.tests.nl"),
            "namespace SkipForm\n" + "\n" + "test \"plain baseline\" {\n" + "    assert 1 + 1 == 2\n" + "}\n" + "\n" + "test \"needs network\" {\n" + "    // skipped\n" + "}\n"
        )

        run := Nlc("test --project \"" + directory + "\" --no-cache --json")

        assert run.ExitCode == 0
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("summary").GetProperty("total").GetInt32() == 2
        assert root.GetProperty("summary").GetProperty("passed").GetInt32() == 2
        assert root.GetProperty("summary").GetProperty("skipped").GetInt32() == 0
    } finally {
        Directory.Delete(directory, true)
    }
}

func TestDslDocPages(): string[] {
    return ["language-tour.md", "for-go-developers.md", "cli-reference.md"]
}

func DocPageText(fileName: string): string {
    return File.ReadAllText(Path.Combine(Path.Combine(Path.Combine(CliRepositoryRoot(), "website"), "docs"), fileName))
}

test "no published N# example spells a skip clause the runner refuses" {
    // THE DOCS-SIDE HALF OF THE CONTRACT. A `skip` clause inside an ```n# block is an example a
    // reader copies and a build the reader cannot make; prose about the refusal is not. The scan is
    // deliberately over-broad — any line that opens a `test "…"` declaration and also carries the
    // word `skip` — so a re-introduced example fails here whatever its wording. Both fence spellings
    // in use (```n# and ```nsharp) open a scanned block.
    pages := TestDslDocPages()
    pageIndex := 0
    while pageIndex < pages.Length {
        lines := DocPageText(pages[pageIndex]).Split('\n')
        inNSharpBlock := false
        lineIndex := 0
        while lineIndex < lines.Length {
            line := lines[lineIndex].Trim()
            if line == "```n#" || line == "```nsharp" {
                inNSharpBlock = true
            } else if line == "```" {
                inNSharpBlock = false
            } else if inNSharpBlock && line.StartsWith("test \"") {
                assert !line.Contains(" skip ")
            }

            lineIndex = lineIndex + 1
        }

        pageIndex = pageIndex + 1
    }
}

// UPDATED: the CLAUSE is still refused and the CAPABILITY now exists. `skip "reason"` written after a
// test's description is still parsed for forward compatibility and still reported as `NL323` — no
// backend emits it. What changed is that a skipped test is now expressible and runnable: an attribute
// deriving from `FactAttribute` whose constructor sets `Skip`, written above the `test` block. So the
// pages must say BOTH, and the comparison row may no longer score the feature absent.
test "the docs refuse the skip CLAUSE and publish the attribute that skips a test" {
    tour := DocPageText("language-tour.md")
    reference := DocPageText("cli-reference.md")
    goGuide := DocPageText("for-go-developers.md")

    // The tour explains the clause's refusal and quotes the code the runner actually reports.
    assert tour.Contains("There is no runnable skip.")
    assert tour.Contains("NL323")

    // And it publishes the form that DOES skip a test, with the property xunit reads.
    assert tour.Contains("FactAttribute")
    assert tour.Contains("Skip = ")

    // The Go/Rust comparison row no longer scores the capability absent, and still does not claim the
    // clause ships.
    assert !reference.Contains("| Test skip | `t.Skip()` | `#[ignore]` | None |")
    assert !reference.Contains("| Test skip | `t.Skip()` | `#[ignore]` | `5` |")
    assert reference.Contains("| Test skip | `t.Skip()` | `#[ignore]` | `4` |")
    assert reference.Contains("NL323")

    // The Go guide names the clause as the wrong door and the attribute as the right one.
    assert !goGuide.Contains("no equivalent of `t.Skip()`")
    assert goGuide.Contains("NL323")
    assert goGuide.Contains("FactAttribute")
}

// ─── THE EMITTED TEST NAME IS ASCII ON EVERY MACHINE ──────────────────────────────────────────
//
// `nlc test --json` reports the name of the METHOD the compiler emitted, and that name is built by
// PascalCasing the words of the `test "..."` description. The emitter folded the first letter of
// each word with `char.ToUpper` — the CURRENT culture — so under `LC_ALL=tr_TR.UTF-8` every word
// beginning with `i` was emitted with a DOTTED capital I instead of an ASCII `I`. The emitted
// assembly's method names, and therefore this envelope and any `--filter` written against it, then
// depended on the machine's locale. Measured: under tr-TR the estate's own xunit names came back
// spelled with the dotted letter, and `AnUnknownCommandExits1And...Lowercased` below went red.

func WriteAsciiNameProject(directory: string) {
    File.WriteAllText(
        Path.Combine(directory, "project.yml"),
        "name: NSharpLang.InvariantTestName.Fixture\n" + "version: 1.0.0\n" + "backend: il\n" + "outputType: library\n" + "targetFramework: net10.0\n"
    )
    File.WriteAllText(
        Path.Combine(directory, "InvariantName.tests.nl"),
        "namespace NSharpLang.InvariantTestName.Fixture\n" + "\n" + "test \"invariant identifier is pinned\" {\n" + "    assert 1 == 1\n" + "}\n"
    )
}

test "the test-method name nlc test reports is PascalCased INVARIANTLY, never with the machine's letters" {
    directory := NewTempDirectory("nlc-invariant-test-name")
    WriteAsciiNameProject(directory)

    run := Nlc("test --project \"" + directory + "\" --no-cache --json")

    assert run.ExitCode == 0

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement

    assert root.GetProperty("schemaVersion").GetInt32() == 1
    assert TextOf(root.GetProperty("command")) == "test"
    assert root.GetProperty("ok").GetBoolean()
    assert root.GetProperty("summary").GetProperty("total").GetInt32() == 1
    assert root.GetProperty("summary").GetProperty("passed").GetInt32() == 1

    // Three of the description's four words begin with `i`, so a culture-sensitive fold would put
    // three dotted capitals in this name and the ORDINAL comparison would refuse it.
    first := ElementAt(root.GetProperty("results"), 0)
    assert TextOf(first.GetProperty("name")).EndsWith("InvariantIdentifierIsPinned", StringComparison.Ordinal)
    assert TextOf(first.GetProperty("outcome")) == "passed"

    document.Dispose()
    Directory.Delete(directory, true)
}

// ═══ COLOURED DIAGNOSTICS, READ AS BYTES ══════════════════════════════════════════════════════
//
// THE DEFECT THESE ROWS EXIST FOR: `nlc build` and `nlc run` wrote the LITERAL CHARACTERS
// `\` `x` `1` `b` `[` `1` `;` `3` `1` `m` on every coloured line, because N#'s escape table had no
// `\x` and the tolerant decoder passed the unrecognised escape through as text. Every gate was
// green while it did so — a rendered-string assertion cannot tell ESC from a backslash and an `x`,
// which is exactly why these rows read CODE UNITS and never compare display text.
//
// EVERY SEQUENCE BELOW IS BUILT FROM `(char)27`, NEVER FROM A `\x1b` LITERAL. This file is compiled
// by the SDK PACKAGE's compiler, not this tree's, so a literal here would decode with the packaged
// escape table and the contract would assert the defect it is meant to catch. The same reasoning is
// why `CompilerError.nl` spells ESC the same way.
//
// THE SILENCE CLAIMS ARE NOT VACUOUS, and the pairing is deliberate: every "no colour" row has a
// neighbour that forces colour out of the SAME command in the same file, so a run that had stopped
// colouring altogether would fail the pair rather than passing both halves.

func Esc(): string {
    return ((char)27).ToString()
}

func EscapeCount(text: string): int {
    count := 0
    i := 0
    while i < text.Length {
        if (int)text[i] == 27 {
            count = count + 1
        }

        i = i + 1
    }

    return count
}

// The four characters the defect wrote where one ESC belonged.
func LiteralEscapeCount(text: string): int {
    count := 0
    i := 0
    while i + 3 < text.Length {
        if text[i] == '\\' && text[i + 1] == 'x' && text[i + 2] == '1' && text[i + 3] == 'b' {
            count = count + 1
        }

        i = i + 1
    }

    return count
}

func WriteFailingProject(directory: string, name: string) {
    WriteProjectYml(directory, "name: " + name + "\n" + "version: 0.1.0\n" + "outputType: exe\n" + "targetFramework: net10.0\n")
    File.WriteAllText(Path.Combine(directory, "Program.nl"), "func main() {\n    x := undefinedThing\n    print x\n}\n")
}

func WriteCheckProject(directory: string, name: string, source: string) {
    WriteProjectYml(directory, "name: " + name + "\n" + "version: 0.1.0\n" + "outputType: exe\n" + "targetFramework: net10.0\n")
    File.WriteAllText(Path.Combine(directory, "Program.nl"), source)
}

func WriteUnresolvedCheckProject(directory: string, name: string) {
    WriteCheckProject(directory, name, "func main() {\n    x := undefinedThing\n    print x\n}\n")
}

func CheckExampleProject(name: string): string {
    return Path.Combine(Path.Combine(CliRepositoryRoot(), "examples"), name)
}

test "nlc build --color=always writes a REAL escape byte, and never the literal characters" {
    directory := NewTempDirectory("nsharp-color")
    try {
        WriteFailingProject(directory, "ColorContract")
        run := NlcIn(directory, "build --color=always")

        assert run.ExitCode == 1

        // The diagnostic is there at all.
        assert run.Stderr.Contains("NAMING ERROR")

        // THE BYTE. Code unit 27, not a backslash followed by an `x`.
        assert EscapeCount(run.Stderr) > 0
        assert LiteralEscapeCount(run.Stderr) == 0

        // A real SGR sequence: ESC, then `[`, then the parameters the Elm renderer emits.
        assert run.Stderr.Contains(Esc() + "[2m")
        assert run.Stderr.Contains(Esc() + "[1;36m")
        assert run.Stderr.Contains(Esc() + "[0m")

        // Every escape introduces a sequence — no bare ESC is left stranded at the end.
        assert run.Stderr.IndexOf(Esc()) >= 0
        assert run.Stderr.Contains(Esc() + "[")
    } finally {
        Directory.Delete(directory, true)
    }
}

test "a REDIRECTED nlc build is plain by default, and the same command forced is not" {
    directory := NewTempDirectory("nsharp-color")
    try {
        WriteFailingProject(directory, "ColorContract")

        // This test's own stderr IS redirected — `RunProcess` sets RedirectStandardError — so the
        // default is the redirected one, and that is the whole point: a build teed into a log file
        // or piped through grep must not carry SGR sequences.
        plain := NlcIn(directory, "build")
        assert plain.ExitCode == 1
        assert plain.Stderr.Contains("NAMING ERROR")
        assert EscapeCount(plain.Stderr) == 0
        assert LiteralEscapeCount(plain.Stderr) == 0

        // The neighbour that makes the silence a fact rather than a broken command.
        forced := NlcIn(directory, "build --color=always")
        assert EscapeCount(forced.Stderr) > 0
    } finally {
        Directory.Delete(directory, true)
    }
}

test "--color=never wins over an earlier --color=always, because the LAST flag is the one meant" {
    directory := NewTempDirectory("nsharp-color")
    try {
        WriteFailingProject(directory, "ColorContract")

        assert EscapeCount(NlcIn(directory, "build --color=always --color=never").Stderr) == 0
        assert EscapeCount(NlcIn(directory, "build --color=never --color=always").Stderr) > 0

        // `--no-color` is the same answer spelled the way people type it.
        assert EscapeCount(NlcIn(directory, "build --color=always --no-color").Stderr) == 0
    } finally {
        Directory.Delete(directory, true)
    }
}

test "a colour flag is an option, not the source file to build or run" {
    directory := NewTempDirectory("nsharp-color")
    try {
        WriteFailingProject(directory, "ColorContract")

        // Before the flag existed, `build --color=always` answered `File not found: --color=always`
        // because an unrecognised argument is read as the single file to compile.
        run := NlcIn(directory, "build --color=always")
        assert !run.Stderr.Contains("File not found")
        assert !run.Stdout.Contains("File not found")

        runRun := NlcIn(directory, "run --color=never")
        assert !runRun.Stderr.Contains("File not found")
        assert !runRun.Stdout.Contains("File not found")
    } finally {
        Directory.Delete(directory, true)
    }
}

test "the JSON surface stays plain while the human surface beside it is forced to colour" {
    directory := NewTempDirectory("nsharp-color")
    try {
        WriteFailingProject(directory, "ColorContract")

        // `nlc check` is the machine-readable surface and must never colour, whatever is asked.
        checkRun := NlcIn(directory, "check")
        assert EscapeCount(checkRun.Stdout) == 0
        assert EscapeCount(checkRun.Stderr) == 0
        assert LiteralEscapeCount(checkRun.Stdout) == 0

        // It really did produce the report — a silent command would pass the rows above for free.
        document := JsonDocument.Parse(checkRun.Stdout)
        root := document.RootElement
        assert TextOf(root.GetProperty("command")) == "check"
        assert !root.GetProperty("ok").GetBoolean()
        document.Dispose()

        // And colour IS reachable from this directory in this run.
        assert EscapeCount(NlcIn(directory, "build --color=always").Stderr) > 0
    } finally {
        Directory.Delete(directory, true)
    }
}

// ═══ NL208 AT A TYPE-ARGUMENT SITE, THROUGH THE SHIPPED CLI ═══════════════════════════════════
//
// `new Box<string>()` under `class Box<T> where T : struct` was ACCEPTED IN SILENCE for as long as
// generic types have existed. NL208 was reported at CALL sites and nowhere else, because the
// predicates and the sentence lived inside the call validator where only a `CallExpression` could
// reach them — the same class of hole the arity check closed when a wrong type-argument COUNT used
// to produce an unloadable assembly.
//
// These rows drive the real `nlc check`, so they prove the diagnostic reaches a USER rather than
// that a predicate returns true. Every violation is paired with the SATISFYING argument, because a
// checker that refused everything would pass the violation rows on its own.

func WriteConstraintProject(directory: string, source: string) {
    WriteProjectYml(directory, "name: ConstraintContract\n" + "version: 0.1.0\n" + "outputType: exe\n" + "targetFramework: net10.0\n")
    File.WriteAllText(Path.Combine(directory, "Program.nl"), source)
}

func ConstraintCheckOutput(source: string): string {
    directory := NewTempDirectory("nsharp-constraint")
    // The value is captured and returned AFTER the handler: a `return` inside a `try` with a
    // `finally` is not a returning path here and reports NL305 at the signature.
    output := ""
    try {
        WriteConstraintProject(directory, source)
        run := NlcIn(directory, "check")
        output = run.Stdout
    } finally {
        Directory.Delete(directory, true)
    }

    return output
}

test "nlc check reports NL208 when a type argument violates its declaration's `struct` constraint" {
    violation := ConstraintCheckOutput("class Box<T> where T : struct {\n    Value: T\n}\n\nfunc main() {\n    b := new Box<string>()\n    ok := b != null\n    print ok\n}\n")
    assert violation.Contains("NL208"), violation
    assert violation.Contains("is not a non-nullable value type"), violation
    assert violation.Contains("of \\u0060Box\\u0060"), violation

    satisfied := ConstraintCheckOutput("class Box<T> where T : struct {\n    Value: T\n}\n\nfunc main() {\n    b := new Box<int>()\n    ok := b != null\n    print ok\n}\n")
    assert !satisfied.Contains("NL208"), satisfied
}

test "nlc check reports NL208 for a violated `class` constraint, and accepts a reference type" {
    violation := ConstraintCheckOutput("class Ref<T> where T : class {\n    Value: T\n}\n\nfunc main() {\n    b := new Ref<int>()\n    ok := b != null\n    print ok\n}\n")
    assert violation.Contains("NL208"), violation
    assert violation.Contains("is a value type, but type parameter"), violation

    satisfied := ConstraintCheckOutput("class Ref<T> where T : class {\n    Value: T\n}\n\nfunc main() {\n    b := new Ref<string>()\n    ok := b != null\n    print ok\n}\n")
    assert !satisfied.Contains("NL208"), satisfied
}

test "nlc check reports NL208 for a violated INTERFACE constraint, and accepts an implementor" {
    violation := ConstraintCheckOutput("interface Marker {\n    func Mark(): int\n}\n\nclass Bounded<T> where T : Marker {\n    Count: int\n}\n\nfunc main() {\n    b := new Bounded<int>()\n    ok := b != null\n    print ok\n}\n")
    assert violation.Contains("NL208"), violation
    assert violation.Contains("does not implement"), violation

    satisfied := ConstraintCheckOutput("interface Marker {\n    func Mark(): int\n}\n\nclass Impl: Marker {\n    func Mark(): int {\n        return 1\n    }\n}\n\nclass Bounded<T> where T : Marker {\n    Count: int\n}\n\nfunc main() {\n    b := new Bounded<Impl>()\n    ok := b != null\n    print ok\n}\n")
    assert !satisfied.Contains("NL208"), satisfied
}

test "an UNCONSTRAINED generic type accepts every argument, so the checker is not merely refusing" {
    output := ConstraintCheckOutput("class Any<T> {\n    Value: T\n}\n\nfunc main() {\n    a := new Any<string>()\n    b := new Any<int>()\n    ok := a != null && b != null\n    print ok\n}\n")
    assert !output.Contains("NL208"), output
}

// ═══ `nlc check` READS `*.tests.nl` ════════════════════════════════════════════════════════════
//
// A `.tests.nl` file is N# source that happens to declare `test` blocks, and `nlc test` compiles it
// with the rest of the project. `check` used to skip those files entirely: a project made of test
// files answered `checkedFiles: 0` with `ok: true` while `nlc test` on the SAME directory stopped at
// the first lint error in them. The two commands now read one file list, so `check` is an honest
// answer about the program that gets built rather than about a subset of it.
//
// NOTHING IN THE ENVELOPE MOVES FOR THIS. The test files are counted in the existing `checkedFiles`
// and their diagnostics arrive in the existing `results`, so `schemaVersion` stays 1.

func CountFilesEndingWith(directory: string, suffix: string): int {
    files := Directory.GetFiles(directory, "*.nl", SearchOption.AllDirectories)
    seen := 0
    index := 0
    while index < files.Length {
        if files[index].EndsWith(suffix, StringComparison.OrdinalIgnoreCase) {
            seen = seen + 1
        }

        index = index + 1
    }

    return seen
}

test "nlc check counts every .nl file in a native test project, tests included" {
    project := Path.Combine(Path.Combine(CliRepositoryRoot(), "tests"), Path.Combine("native", "census-flow-rules"))
    allFiles := Directory.GetFiles(project, "*.nl", SearchOption.AllDirectories).Length
    testFiles := CountFilesEndingWith(project, ".tests.nl")

    // The fixture is only interesting while it HAS test files and non-test files both.
    assert testFiles > 0
    assert allFiles > testFiles

    run := NlcIn(project, "check")

    assert run.ExitCode == 0, run.Stdout + run.Stderr
    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("schemaVersion").GetInt32() == 1
    assert root.GetProperty("checkedFiles").GetInt32() == allFiles, run.Stdout
    assert root.GetProperty("ok").GetBoolean(), run.Stdout
    document.Dispose()
}

test "nlc check reports a lint error that lives only in a .tests.nl file" {
    directory := NewTempDirectory("nlc-check-tests-nl")
    try {
        WriteProjectYml(directory, "name: CheckTestsOnly\nversion: 0.1.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Probe.tests.nl"),
            "namespace CheckTestsOnly\n\nimport System.Text\n\ntest \"arithmetic holds\" {\n    assert 1 + 1 == 2\n}\n"
        )

        run := NlcIn(directory, "check")

        assert run.ExitCode == 1, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("checkedFiles").GetInt32() == 1, run.Stdout
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("results").GetArrayLength() == 1, run.Stdout
        result := ElementAt(root.GetProperty("results"), 0)
        assert TextOf(result.GetProperty("code")) == "NL010"
        assert TextOf(result.GetProperty("file")) == "Probe.tests.nl"
        assert result.GetProperty("line").GetInt32() == 3
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc check and nlc test read the same file list, so a clean test file keeps both green" {
    directory := NewTempDirectory("nlc-check-tests-agree")
    try {
        WriteProjectYml(directory, "name: CheckTestsAgree\nversion: 0.1.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(Path.Combine(directory, "Math.nl"), "namespace CheckTestsAgree\n\nfunc Twice(value: int): int {\n    return value * 2\n}\n")
        File.WriteAllText(
            Path.Combine(directory, "Math.tests.nl"),
            "namespace CheckTestsAgree\n\ntest \"Twice doubles\" {\n    assert Twice(3) == 6\n}\n"
        )

        checkRun := NlcIn(directory, "check")
        assert checkRun.ExitCode == 0, checkRun.Stdout + checkRun.Stderr
        document := JsonDocument.Parse(checkRun.Stdout)
        assert document.RootElement.GetProperty("checkedFiles").GetInt32() == 2, checkRun.Stdout
        document.Dispose()

        testRun := NlcIn(directory, "test")
        assert testRun.ExitCode == 0, testRun.Stdout + testRun.Stderr
    } finally {
        Directory.Delete(directory, true)
    }
}

// A RED TEXT RUN NAMES ITS FAILURES. CI run 36165060886 printed `Passed: 27, Failed: 1, Skipped: 0,
// Total: 28` and nothing else, so the log a reader had was the one place the failed row could not be
// learned from. The default route now names each failed row and its message before the summary; the
// JSON route is the control that the facts are the same ones the envelope already carried, and the
// passing row is the control that only failures are named.
test "a failing nlc test run names each failed test and its message on the default route, and the envelope agrees" {
    directory := NewTempDirectory("nlc-test-names-failures")
    try {
        WriteProjectYml(directory, "name: NamedFailures\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Suite.tests.nl"),
            "namespace NamedFailures\n\ntest \"one plus one is two\" {\n    assert 1 + 1 == 2\n}\n\ntest \"two plus two is five\" {\n    assert 2 + 2 == 5, \"arithmetic said 4\"\n}\n\ntest \"a bare assert still names itself\" {\n    assert 1 == 2\n}\n"
        )

        text := NlcIn(directory, "test --no-cache")
        assert text.ExitCode == 1, text.Stdout + text.Stderr
        assert text.Stdout.Contains("Failed tests (2):"), text.Stdout
        assert text.Stdout.Contains(". two plus two is five\n"), text.Stdout
        assert text.Stdout.Contains("     arithmetic said 4\n"), text.Stdout
        assert text.Stdout.Contains(". a bare assert still names itself\n"), text.Stdout
        assert text.Stdout.Contains("     Assertion failed\n"), text.Stdout
        assert !text.Stdout.Contains("one plus one is two"), text.Stdout
        // The report precedes the summary, so the summary is still the last thing a script reads.
        assert text.Stdout.IndexOf("Failed tests (2):") < text.Stdout.IndexOf("Passed: 1, Failed: 2, Skipped: 0, Total: 3"), text.Stdout

        json := NlcIn(directory, "test --no-cache --json")
        assert json.ExitCode == 1, json.Stdout + json.Stderr
        assert !json.Stdout.Contains("Failed tests ("), json.Stdout
        document := JsonDocument.Parse(json.Stdout)
        root := document.RootElement
        assert root.GetProperty("schemaVersion").GetInt32() == 1, json.Stdout
        assert root.GetProperty("summary").GetProperty("failed").GetInt32() == 2, json.Stdout
        namedFailures := 0
        for result in root.GetProperty("results").EnumerateArray() {
            if TextOf(result.GetProperty("outcome")) == "failed" {
                assert text.Stdout.Contains(". " + TextOf(result.GetProperty("displayName")) + "\n"), text.Stdout
                assert text.Stdout.Contains("     " + TextOf(result.GetProperty("errorMessage")) + "\n"), text.Stdout
                namedFailures = namedFailures + 1
            }
        }
        assert namedFailures == 2, json.Stdout
        document.Dispose()

        // A green run prints no report at all.
        File.WriteAllText(Path.Combine(directory, "Suite.tests.nl"), "namespace NamedFailures\n\ntest \"one plus one is two\" {\n    assert 1 + 1 == 2\n}\n")
        green := NlcIn(directory, "test --no-cache")
        assert green.ExitCode == 0, green.Stdout + green.Stderr
        assert !green.Stdout.Contains("Failed tests ("), green.Stdout
    } finally {
        Directory.Delete(directory, true)
    }
}

// ═══ NL111: A DEEPLY NESTED EXPRESSION IS REFUSED, NOT A CRASH ════════════════════════════════
//
// Measured at 0bd1cf46d: a generated source of 2,000 nested parentheses killed `nlc check`,
// `nlc build`, `nlc lint` and `nlc format` with a bare `Stack overflow.` and exit status 134 — no
// code, no file name, no line, and no way for a developer to know what happened. 2,000 nested
// lambdas did the same, and an 8,000-term `||` chain killed the downstream walkers even though this
// parser folds such a chain iteratively and survived it itself.
//
// These rows are the bound stated as a process fact, over all three shapes and all four commands.
// They also PIN THE PAGE: `website/docs/errors/NL111.md` is exempt from the source-repro rule in
// `tests/native/error-docs-contract` precisely because its reproducer has to be generated, and this
// is where that exemption is discharged — the limit the page publishes and the sentence it quotes
// are read back out of the shipped compiler.
//
// THE EXACT BOUNDARY, MEASURED: `return` plus 510 parentheses compiles and 511 does not, because a
// function's body is level 1 and the expression its statement starts with is level 2 (`NestingLimits`).
// The rows below generate four times the limit, so they state the RULE rather than the boundary; the
// boundary of every construct is pinned in `src/NSharpLang.Compiler.Syntax/ColumnarParserNestingLimit.tests.nl`
// and run end to end by the #442 rows further down.

func NestingLimit(): int {
    return 512
}

func RepeatText(unit: string, times: int): string {
    builder := new StringBuilder()
    index := 0
    while index < times {
        builder.Append(unit)
        index = index + 1
    }

    return builder.ToString()
}

// The three shapes the brief names, each generated past the limit. `levels` counts written nesting,
// not the compiler's own count: the parser's counter is an upper bound on tree depth (see
// `NestingLimits.MaxDepth`), so a source written this deep is always
// refused and never merely close.
func DeepParenSource(levels: int): string {
    return "namespace DeepProbe\n\nfunc Deep(): int {\n    return " + RepeatText("(", levels) + "1" + RepeatText(")", levels) + "\n}\n"
}

func DeepLambdaSource(levels: int): string {
    return "namespace DeepProbe\n\nfunc Deep(): int {\n    f := " + RepeatText("x => (", levels) + "1" + RepeatText(")", levels) + "\n    return 0\n}\n"
}

func DeepChainSource(terms: int): string {
    builder := new StringBuilder()
    builder.Append("namespace DeepProbe\n\nfunc Deep(): bool {\n    w := \"x\"\n    return w == \"a0\"")
    index := 1
    while index < terms {
        builder.Append(" || w == \"a")
        builder.Append(index.ToString())
        builder.Append("\"")
        index = index + 1
    }

    builder.Append("\n}\n")
    return builder.ToString()
}

func WriteDeepProject(directory: string, source: string) {
    WriteProjectYml(directory, "name: DeepProbe\nversion: 0.1.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
    File.WriteAllText(Path.Combine(directory, "Deep.nl"), source)
}

// The sentence the page publishes, built from the limit the page publishes.
func NestingMessage(): string {
    return "Expression nested more than " + NestingLimit().ToString() + " levels deep"
}

test "a generated deep expression is refused by nlc check with NL111, not a stack overflow" {
    directory := NewTempDirectory("nlc-deep-check")
    try {
        WriteDeepProject(directory, DeepParenSource(NestingLimit() * 4))

        run := NlcIn(directory, "check")

        // 134 is the shell's report of SIGABRT, which is how a .NET stack overflow ends a process.
        assert run.ExitCode == 1, "exit " + run.ExitCode.ToString() + " :: " + run.Stdout + run.Stderr
        assert !run.Stdout.Contains("Stack overflow"), run.Stdout
        assert !run.Stderr.Contains("Stack overflow"), run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("checkedFiles").GetInt32() == 1
        assert !root.GetProperty("ok").GetBoolean()
        result := ElementAt(root.GetProperty("results"), 0)
        assert TextOf(result.GetProperty("code")) == "NL111", run.Stdout
        assert TextOf(result.GetProperty("message")) == NestingMessage(), run.Stdout
        assert result.GetProperty("line").GetInt32() == 4
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc build, lint and format all refuse a generated deep expression by name" {
    directory := NewTempDirectory("nlc-deep-commands")
    try {
        WriteDeepProject(directory, DeepParenSource(NestingLimit() * 4))

        buildRun := NlcIn(directory, "build")
        assert buildRun.ExitCode == 1, buildRun.Stdout + buildRun.Stderr
        assert buildRun.Stderr.Contains(NestingMessage()), buildRun.Stderr
        assert !buildRun.Stdout.Contains("Stack overflow")
        assert !buildRun.Stderr.Contains("Stack overflow")

        lintRun := NlcIn(directory, "lint --text")
        assert lintRun.ExitCode == 1, lintRun.Stdout + lintRun.Stderr
        assert (lintRun.Stdout + lintRun.Stderr).Contains(NestingMessage()), lintRun.Stdout + lintRun.Stderr
        assert !(lintRun.Stdout + lintRun.Stderr).Contains("Stack overflow")

        formatRun := NlcIn(directory, "format --check")
        assert formatRun.ExitCode == 1, formatRun.Stdout + formatRun.Stderr
        assert (formatRun.Stdout + formatRun.Stderr).Contains(NestingMessage()), formatRun.Stdout + formatRun.Stderr
        assert !(formatRun.Stdout + formatRun.Stderr).Contains("Stack overflow")
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nested lambdas and a long operator chain reach the same bound as nested parentheses" {
    lambdaDirectory := NewTempDirectory("nlc-deep-lambda")
    try {
        WriteDeepProject(lambdaDirectory, DeepLambdaSource(NestingLimit() * 4))
        run := NlcIn(lambdaDirectory, "check")
        assert run.ExitCode == 1, run.Stdout + run.Stderr
        assert !run.Stdout.Contains("Stack overflow")
        assert run.Stdout.Contains("NL111"), run.Stdout
    } finally {
        Directory.Delete(lambdaDirectory, true)
    }

    chainDirectory := NewTempDirectory("nlc-deep-chain")
    try {
        // The chain the parser folds ITERATIVELY: it never overflowed here, and it killed the
        // linter, the formatter and the analyzer, all of which walk the resulting tree recursively.
        WriteDeepProject(chainDirectory, DeepChainSource(NestingLimit() * 4))
        run := NlcIn(chainDirectory, "check")
        assert run.ExitCode == 1, run.Stdout + run.Stderr
        assert !run.Stdout.Contains("Stack overflow")
        assert run.Stdout.Contains("NL111"), run.Stdout
    } finally {
        Directory.Delete(chainDirectory, true)
    }
}

// THE BOUND IS A BOUND AND NOT A BAN. The deepest expression measured in the compiler's own 412,000
// lines is 8 levels and the deepest in a large machine-converted corpus is 70, so ordinary source is
// nowhere near this. A hundred levels — more than any measured real source — still compiles.
test "an expression far deeper than any real source, but under the bound, still compiles" {
    directory := NewTempDirectory("nlc-deep-ok")
    try {
        WriteDeepProject(directory, DeepParenSource(100))

        run := NlcIn(directory, "check")

        assert run.ExitCode == 0, run.Stdout + run.Stderr
        assert !run.Stdout.Contains("NL111"), run.Stdout
    } finally {
        Directory.Delete(directory, true)
    }
}

// ═══ ONE LIMIT FOR EVERY CONSTRUCT, AND THE EMIT SIDE AGREES WITH IT (#440, #442) ═══════════════
//
// #442: an else-if chain of 199 arms, 100 nested ifs, 200 nested blocks or 201 prefix operators was
// accepted by `nlc check` and then refused by the emit side with an NL103 `parse.function` decline at
// 1:1, because the emit-side kernels carried their own, much lower, cutoff. #440: past those depths
// `nlc check` itself died with a stack overflow. `NestingLimits.MaxDepth` is now the one bound; the
// analyzer-side parser is the only stage that refuses, every other stage's guard is sized above it,
// and an else-if chain is a list of siblings that is not nesting at all.
//
// The rows below RUN each construct at the deepest nesting the parser admits — so `build` and the IL
// it emits are exercised, not just `check` — and assert the value the program prints. The levels are
// the parser's own count (`ColumnarParserNestingLimit.tests.nl` pins the boundary of each one): a
// function body is level 1, each block, braceless body, expression, parenthesis, prefix operator,
// call argument, array element, `match` and extra chain operand is one more, a lambda argument is two.

func NestedProgramOutput(source: string): string {
    directory := NewTempDirectory("nlc-nesting-run")
    try {
        WriteProjectYml(directory, "name: NestingProbe\nversion: 0.1.0\nentry: Program.nl\noutputType: exe\ntargetFramework: net10.0\n")
        File.WriteAllText(Path.Combine(directory, "Program.nl"), source)
        run := NlcIn(directory, "run")
        if run.ExitCode != 0 {
            return "<exit " + run.ExitCode.ToString() + "> " + run.Stdout + run.Stderr
        }
        lines := run.Stdout.Replace("\r", "").Split('\n', StringSplitOptions.RemoveEmptyEntries)
        if lines.Length == 0 {
            return "<no output>"
        }
        return lines[lines.Length - 1]
    } finally {
        Directory.Delete(directory, true)
    }
}

func NestedCheckCensus(source: string): string {
    directory := NewTempDirectory("nlc-nesting-check")
    try {
        WriteDeepProject(directory, source)
        run := NlcIn(directory, "check")
        if run.Stdout.Contains("Stack overflow") || run.Stderr.Contains("Stack overflow") {
            return "<stack overflow>"
        }
        document := JsonDocument.Parse(run.Stdout)
        results := document.RootElement.GetProperty("results")
        builder := new StringBuilder()
        index := 0
        while index < results.GetArrayLength() {
            result := ElementAt(results, index)
            builder.Append(TextOf(result.GetProperty("code")))
            builder.Append("@")
            builder.Append(result.GetProperty("line").GetInt32().ToString())
            builder.Append(":")
            builder.Append(result.GetProperty("column").GetInt32().ToString())
            builder.Append(" ")
            builder.Append(TextOf(result.GetProperty("message")))
            builder.Append(";")
            index = index + 1
        }
        document.Dispose()
        return builder.ToString()
    } finally {
        Directory.Delete(directory, true)
    }
}

func NestedElseIfProgram(arms: int, selected: int): string {
    builder := new StringBuilder()
    builder.Append("func main() {\n    a := " + selected.ToString() + "\n    if a == 0 {\n        print 0\n    }")
    index := 1
    while index < arms {
        builder.Append(" else if a == " + index.ToString() + " {\n        print " + index.ToString() + "\n    }")
        index = index + 1
    }
    builder.Append(" else {\n        print -1\n    }\n}")
    return builder.ToString()
}

test "#442: every construct nested to the deepest level the parser admits compiles, runs and prints its value" {
    assert NestedProgramOutput("func main() {\n" + RepeatText("{ ", 510) + "print 1" + RepeatText(" }", 510) + "\n}") == "1"
    assert NestedProgramOutput("func main() {\n" + RepeatText("if true { ", 510) + "print 1" + RepeatText(" }", 510) + "\n}") == "1"
    assert NestedProgramOutput("func main() {\n    i := 0\n" + RepeatText("while i < 1 { ", 508) + "i = i + 1" + RepeatText(" }", 508) + "\n    print i\n}") == "1"
    assert NestedProgramOutput("func main() {\n    x := " + RepeatText("(", 510) + "1" + RepeatText(")", 510) + "\n    print x\n}") == "1"
    assert NestedProgramOutput("func main() {\n    x := " + RepeatText("- ", 509) + "1\n    print x\n}") == "-1"
    assert NestedProgramOutput("func main() {\n    a := 1\n    x := a" + RepeatText(" + a", 510) + "\n    print x\n}") == "511"
    assert NestedProgramOutput("func main() {\n    a := false\n    x := " + RepeatText("a || ", 510) + "true\n    print x\n}") == "True"
    assert NestedProgramOutput("import System\n\nfunc run(f: Func<int>): int {\n    return f() + 1\n}\n\nfunc main() {\n    x := " + RepeatText("run(() => ", 255) + "0" + RepeatText(")", 255) + "\n    print x\n}") == "255"
    assert NestedProgramOutput("import System.Collections.Generic\n\nfunc main() {\n    x := new " + RepeatText("List<", 509) + "int" + RepeatText(">", 509) + "()\n    print x.Count\n}") == "0"
    assert NestedProgramOutput("func main() {\n    a := 1\n    x := " + RepeatText("match a { 0 => 0, _ => ", 510) + "7" + RepeatText(" }", 510) + "\n    print x\n}") == "7"
}

test "#442: an else-if chain is not nesting — 199, 1,000 and 3,000 arms compile and take the right arm" {
    assert NestedProgramOutput(NestedElseIfProgram(199, 198)) == "198"
    assert NestedProgramOutput(NestedElseIfProgram(1000, 777)) == "777"
    assert NestedProgramOutput(NestedElseIfProgram(3000, 2999)) == "2999"
    assert NestedProgramOutput(NestedElseIfProgram(3000, 5000)) == "-1"
}

test "#440: one level past the limit is ONE NL111 at the construct that went too deep, whatever the construct and however deep the source" {
    // Blocks with nothing in them: the `{` that opens level 513.
    assert NestedCheckCensus("namespace DeepProbe\n\nfunc Deep() {\n" + RepeatText("{ ", 512) + RepeatText("} ", 512) + "\n}\n") == "NL111@4:1023 Block nested more than 512 levels deep;"
    assert NestedCheckCensus("namespace DeepProbe\n\nfunc Deep() {\n" + RepeatText("{ ", 100000) + RepeatText("} ", 100000) + "\n}\n") == "NL111@4:1023 Block nested more than 512 levels deep;"
    // Nested ifs: the condition of the 512th `if`, at 10,000 deep as at 512.
    assert NestedCheckCensus("namespace DeepProbe\n\nfunc Deep() {\n" + RepeatText("if true { ", 10000) + "return" + RepeatText(" }", 10000) + "\n}\n") == "NL111@4:5114 Expression nested more than 512 levels deep;"
    // Prefix operators: the operator that would be level 513.
    assert NestedCheckCensus("namespace DeepProbe\n\nfunc Deep(): int {\n    return " + RepeatText("- ", 10000) + "1\n}\n") == "NL111@4:1032 Expression nested more than 512 levels deep;"
    // A type argument, refused as a type, and with no second diagnostic about the arity of the
    // generic it was the argument of.
    assert NestedCheckCensus("namespace DeepProbe\n\nimport System.Collections.Generic\n\nfunc Deep(): int {\n    x := new " + RepeatText("List<", 600) + "int" + RepeatText(">", 600) + "()\n    return x.Count\n}\n") == "NL111@6:2564 Type nested more than 512 levels deep;"
}

// The page and the compiler agree on the number, which is what makes the source-repro exemption in
// `tests/native/error-docs-contract` honest rather than a hole.
test "the NL111 page publishes the limit and the sentence the compiler prints" {
    page := Path.Combine(Path.Combine(Path.Combine(Path.Combine(CliRepositoryRoot(), "website"), "docs"), "errors"), "NL111.md")
    assert File.Exists(page), page
    text := File.ReadAllText(page)
    assert text.Contains("**" + NestingLimit().ToString() + " levels deep**"), text
    assert text.Contains(NestingMessage()), text
}

// ═══ THE TEST-FRAMEWORK REFERENCE SET, AS THE SHIPPED COMMANDS SEE IT ══════════════════════════
//
// Two census findings meet in one fixture, and both are about a project that WRITES TESTS:
//
//   * `nlc check` warned NL923 "Reference assembly 'xunit' could not be loaded or fully inspected"
//     at the first line of a `.tests.nl` file. `xunit` is a METAPACKAGE that ships no dll, so the
//     by-name load could only ever fail — and the sentence named a package as an unreadable
//     assembly, which is a thing it could never have been.
//   * A source attribute deriving from `Xunit.FactAttribute`, declared in one `.tests.nl` file and
//     written in another, reported NL201 "Attribute type 'SlowFact' not found".
//
// These are proved through the shipped binary because the reference set is resolved by the COMMAND:
// an in-process call would inherit whatever the estate's own host already had loaded.

func TestRefsProjectYml(): string {
    return "name: CliTestRefsFixture\n" + "version: 1.0.0\n" + "backend: il\n" + "outputType: library\n" + "targetFramework: net10.0\n"
}

// The attribute family, declared in its OWN file — which is what makes the cross-file rule the thing
// under test rather than an accident of ordering.
func TestRefsAttributeSource(): string {
    return "namespace CliTestRefsFixture\n" + "\n" + "import Xunit\n" + "\n" + "sealed class SlowFactAttribute: FactAttribute {\n" + "    public constructor() {\n" + "    }\n" + "}\n" + "\n" + "sealed class UnavailableFactAttribute: FactAttribute {\n" + "    public constructor() {\n" + "        Skip = \"prerequisite unavailable\"\n" + "    }\n" + "}\n"
}

func TestRefsTestSource(): string {
    return "namespace CliTestRefsFixture\n" + "\n" + "test \"a plain test runs\" {\n" + "    assert 1 == 1\n" + "}\n" + "\n" + "[SlowFact]\n" + "test \"a derived fact runs\" {\n" + "    assert 2 == 2\n" + "}\n" + "\n" + "[UnavailableFact]\n" + "test \"a derived fact with a skip reason is skipped\" {\n" + "    assert 3 == 4\n" + "}\n"
}

func WriteTestRefsFixture(directory: string) {
    WriteProjectYml(directory, TestRefsProjectYml())
    File.WriteAllText(Path.Combine(directory, "FactAttributes.tests.nl"), TestRefsAttributeSource())
    File.WriteAllText(Path.Combine(directory, "Suite.tests.nl"), TestRefsTestSource())
}

test "nlc check on a project that writes tests reports neither a metapackage nor an unbound attribute" {
    directory := NewTempDirectory("nlc-testrefs-check")
    try {
        WriteTestRefsFixture(directory)

        run := NlcIn(directory, "check --text")

        assert run.ExitCode == 0, run.Stdout + run.Stderr

        // NEITHER SENTENCE MAY APPEAR. `xunit` is a package, not an assembly, so nothing may report
        // it as one; and `SlowFact` is declared one file away, which is a place the attribute door
        // could not previously look.
        assert !run.Stdout.Contains("NL923"), run.Stdout
        assert !run.Stdout.Contains("'xunit'"), run.Stdout
        assert !run.Stdout.Contains("NL201"), run.Stdout
    } finally {
        Directory.Delete(directory, true)
    }
}

test "nlc test discovers a test carrying a derived fact attribute and honours its Skip" {
    directory := NewTempDirectory("nlc-testrefs-test")
    try {
        WriteTestRefsFixture(directory)

        run := NlcIn(directory, "test --no-cache --json")

        assert run.ExitCode == 0, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        summary := root.GetProperty("summary")

        // THREE TESTS, NOT TWO. A method carrying BOTH a synthesized `[Fact]` and an author's
        // fact-derived attribute is a discovery error in xunit ("has multiple [Fact]-derived
        // attributes"), which would drop the derived row from the run rather than fail it — so the
        // total is what proves the synthesized one was withheld.
        assert summary.GetProperty("total").GetInt32() == 3, run.Stdout
        assert summary.GetProperty("passed").GetInt32() == 2, run.Stdout
        assert summary.GetProperty("failed").GetInt32() == 0, run.Stdout

        // xunit reads `Skip` off the FactAttribute the method carries, and the one it carries here is
        // the attribute the fixture declared — whose constructor wrote a property its EXTERNAL base
        // declares.
        assert summary.GetProperty("skipped").GetInt32() == 1, run.Stdout

        results := root.GetProperty("results")
        skippedSeen := false
        resultEnumerator := results.EnumerateArray()
        while resultEnumerator.MoveNext() {
            row := resultEnumerator.Current
            if TextOf(row.GetProperty("outcome")) == "skipped" {
                skippedSeen = true
                assert TextOf(row.GetProperty("displayName")) == "a derived fact with a skip reason is skipped", run.Stdout
                assert TextOf(row.GetProperty("errorMessage")) == "prerequisite unavailable", run.Stdout
            }
        }

        assert skippedSeen, run.Stdout
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// ═══ `nlc pack` ═══════════════════════════════════════════════════════════════════════════════
//
// `nlc pack`'s whole route — read project.yml, build through the shared IL backend, write the
// archive — moved from C# to `src/NSharpLang.Compiler/PackCommand.nl`. `tests/native/
// compilation-backend` already proves the SUCCESS path lays the assembly into `lib/<tfm>/`. These
// rows are about what that project does not read: the two output modes and which STREAM each one
// reaches, the versioned envelope's own keys, and the metadata the archive carries.
//
// The stdout/stderr silence claims are paired the way this file requires: the `--help` row claims
// stderr is silent, and the two missing-project rows on the SAME command prove stderr is reachable.

func PkProject(prefix: string): string {
    directory := NewTempDirectory(prefix)
    WriteProjectYml(
        directory,
        "name: Packy\n" + "version: 1.0.0\n" + "backend: il\n" + "outputType: library\n" + "targetFramework: net10.0\n" + "\n" + "package:\n" + "  id: Packy\n" + "  author: Test Author\n" + "  description: A packed thing\n" + "  license: MIT\n" + "  repository: https://example.invalid/packy\n" + "  icon: logo.png\n" + "  tags:\n" + "    - alpha\n" + "    - beta\n"
    )
    File.WriteAllText(Path.Combine(directory, "Program.nl"), "namespace Packy\n\nclass Greeter {\n    static func Greet(): string {\n        return \"hi\"\n    }\n}\n")
    File.WriteAllText(Path.Combine(directory, "logo.png"), "PNGSTUB")
    return directory
}

// Every entry name in a .nupkg, comma-joined in ORDINAL order — `List<string>.Sort()` is
// culture-aware and would order these differently on another machine's locale.
func PkArchiveEntries(archivePath: string): string {
    names := new List<string>()
    using archive := ZipFile.OpenRead(archivePath)
    entries := archive.Entries
    index := 0
    while index < entries.Count {
        names.Add(entries[index].FullName)
        index = index + 1
    }

    names.Sort(StringComparer.Ordinal)
    return string.Join(",", names)
}

func PkArchiveText(archivePath: string, entryName: string): string {
    using archive := ZipFile.OpenRead(archivePath)
    entry := archive.GetEntry(entryName)
    if entry == null {
        return ""
    }

    using reader := new StreamReader(entry.Open())
    return reader.ReadToEnd()
}

test "nlc pack --help exits 0, writes its usage to stdout, and says nothing on stderr" {
    run := Nlc("pack --help")

    assert run.ExitCode == 0
    assert run.Stderr.Trim().Length == 0
    assert run.Stdout.Contains("N# Pack"), run.Stdout
    assert run.Stdout.Contains("Usage: nlc pack [options]"), run.Stdout
}

test "nlc pack with no project.yml exits 1 and puts its two-line refusal on STDERR" {
    directory := NewTempDirectory("nlc-pack-noproject")

    run := NlcIn(directory, "pack")

    assert run.ExitCode == 1
    assert run.Stdout.Trim().Length == 0, run.Stdout
    assert run.Stderr.Contains("Error: No project.yml found in current directory."), run.Stderr
    assert run.Stderr.Contains("Run 'nlc new <name>' to create a project."), run.Stderr

    Directory.Delete(directory, true)
}

test "nlc pack --json with no project.yml exits 1 and puts the error envelope on STDOUT" {
    // THE SAME FAILURE, THE OTHER STREAM. The text arm above writes two lines to stderr and
    // nothing to stdout; the JSON arm writes one envelope to stdout and nothing to stderr, and the
    // sentence inside it is the JSON one, which is NOT the text one.
    directory := NewTempDirectory("nlc-pack-nojson")

    run := NlcIn(directory, "pack --json")

    assert run.ExitCode == 1
    assert run.Stderr.Trim().Length == 0, run.Stderr

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("schemaVersion").GetInt32() == 1, run.Stdout
    assert TextOf(root.GetProperty("command")) == "pack", run.Stdout
    assert !root.GetProperty("ok").GetBoolean(), run.Stdout
    assert TextOf(root.GetProperty("error").GetProperty("message")) == "No project.yml found. Run 'nlc new <name>' to create a project.", run.Stdout
    document.Dispose()

    Directory.Delete(directory, true)
}

test "nlc pack --json answers the versioned success envelope and the .nupkg it names exists" {
    directory := PkProject("nlc-pack-jsonok")

    run := NlcIn(directory, "pack --json")

    assert run.ExitCode == 0, run.Stdout + run.Stderr

    document := JsonDocument.Parse(run.Stdout)
    root := document.RootElement
    assert root.GetProperty("schemaVersion").GetInt32() == 1, run.Stdout
    assert TextOf(root.GetProperty("command")) == "pack", run.Stdout
    assert root.GetProperty("ok").GetBoolean(), run.Stdout
    assert TextOf(root.GetProperty("name")) == "Packy", run.Stdout
    assert TextOf(root.GetProperty("version")) == "1.0.0", run.Stdout

    packagePath := TextOf(root.GetProperty("packagePath"))
    document.Dispose()

    assert packagePath.EndsWith("Packy.1.0.0.nupkg"), packagePath
    assert File.Exists(packagePath), packagePath

    Directory.Delete(directory, true)
}

test "nlc pack writes the declared metadata into the nuspec and the declared icon into the archive" {
    directory := PkProject("nlc-pack-metadata")

    run := NlcIn(directory, "pack")

    assert run.ExitCode == 0, run.Stdout + run.Stderr
    assert run.Stdout.Contains("Packing Packy 1.0.0..."), run.Stdout
    assert run.Stdout.Contains("Pack successful!"), run.Stdout

    packagePath := Path.Combine(Path.Combine(Path.Combine(directory, "bin"), "Release"), "Packy.1.0.0.nupkg")
    assert File.Exists(packagePath), packagePath

    // The icon is a package entry at the archive ROOT, not under lib/.
    assert PkArchiveEntries(packagePath) == "Packy.nuspec,lib/net10.0/Packy.dll,logo.png", PkArchiveEntries(packagePath)

    nuspec := PkArchiveText(packagePath, "Packy.nuspec")
    assert nuspec.Contains("<id>Packy</id>"), nuspec
    assert nuspec.Contains("<version>1.0.0</version>"), nuspec
    assert nuspec.Contains("<authors>Test Author</authors>"), nuspec
    assert nuspec.Contains("<description>A packed thing</description>"), nuspec
    // Two declared tags arrive space-joined, in declaration order.
    assert nuspec.Contains("<tags>alpha beta</tags>"), nuspec
    assert nuspec.Contains("<license type=\"expression\">MIT</license>"), nuspec
    assert nuspec.Contains("<repository type=\"git\" url=\"https://example.invalid/packy\" />"), nuspec

    Directory.Delete(directory, true)
}

test "nlc pack --version overrides the project version in the package name and the nuspec" {
    directory := PkProject("nlc-pack-versionoverride")

    run := NlcIn(directory, "pack --version 9.9.9")

    assert run.ExitCode == 0, run.Stdout + run.Stderr
    // The START line reports the version project.yml declares; the PACKAGE carries the override.
    assert run.Stdout.Contains("Packing Packy 1.0.0..."), run.Stdout

    overriddenPath := Path.Combine(Path.Combine(Path.Combine(directory, "bin"), "Release"), "Packy.9.9.9.nupkg")
    assert File.Exists(overriddenPath), overriddenPath
    assert PkArchiveText(overriddenPath, "Packy.nuspec").Contains("<version>9.9.9</version>"), PkArchiveText(overriddenPath, "Packy.nuspec")

    Directory.Delete(directory, true)
}

// ═══ THE TEST-RUNNER HOST, PROVEN THROUGH THE SHIPPED PROCESS ═════════════════════════════════
//
// `nlc test`'s whole runner — discovery, load-context isolation, the xunit front controller and its
// message sinks, the filters, the result shapes and the exit codes — moved from
// `src/NSharpLang.Cli/Program.Testing.cs` into `src/NSharpLang.TestHost`, a dedicated N# assembly
// the CLI references and nothing else does. The rows above already cover the xunit route's envelope,
// its timeout refusal and its derived-fact skip. What had no row at all was the SECOND runner: the
// reflection route `testFramework: nunit` selects, which is the isolated one.
//
// Every row below drives the shipped `nlc`, because the claims are about a process: which load
// context the emitted assembly lands in, which exception text reaches the reader after reflection
// has wrapped it, and whether the lifecycle ran.

func ReflectionRunnerProject(prefix: string, suite: string): string {
    directory := NewTempDirectory(prefix)
    WriteProjectYml(
        directory,
        "name: ReflectionRunnerFixture\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\ntestFramework: nunit\n\nlanguage:\n  asyncDefaultType: ValueTask\n"
    )
    File.WriteAllText(Path.Combine(directory, "Suite.tests.nl"), suite)
    return directory
}

func ResultNamed(root: JsonElement, displayName: string): JsonElement {
    resultEnumerator := root.GetProperty("results").EnumerateArray()
    while resultEnumerator.MoveNext() {
        if TextOf(resultEnumerator.Current.GetProperty("displayName")) == displayName {
            return resultEnumerator.Current
        }
    }

    throw new InvalidOperationException("The run reported no result named '" + displayName + "'.")
}

// THE ISOLATION CLAIM, OBSERVED FROM INSIDE THE RUN. The reflection runner loads the emitted
// assembly into a PRIVATE collectible `NativeTestLoadContext` and unloads it in a `finally`; the
// xunit runner hands the path to `XunitFrontController` and the assembly lands in the DEFAULT,
// non-collectible context. `tests/native/test-assembly-load-contexts` records the second half
// against its own assembly. This row records the FIRST half, and it can only be seen from a test
// the reflection runner is running — so the fixture asks the CLR where it is.
test "the reflection runner loads the emitted assembly into a private collectible context" {
    suite := "namespace ReflectionRunnerFixture\n" + "\n" + "import System\n" + "import System.Runtime.Loader\n" + "\n" + "class NSharpTests {\n" + "    func RunsInACollectibleNonDefaultContext() {\n" + "        context := AssemblyLoadContext.GetLoadContext(typeof(NSharpTests).Assembly)\n" + "        if context == null {\n" + "            throw new InvalidOperationException(\"no load context\")\n" + "        }\n" + "        if !(must context).IsCollectible {\n" + "            throw new InvalidOperationException(\"context is not collectible\")\n" + "        }\n" + "        if Object.ReferenceEquals(context, AssemblyLoadContext.Default) {\n" + "            throw new InvalidOperationException(\"context is the default one\")\n" + "        }\n" + "        if (must context).Name != \"NativeTestLoadContext\" {\n" + "            throw new InvalidOperationException(\"unexpected context name: \" + ((must context).Name ?? \"<null>\"))\n" + "        }\n" + "    }\n" + "}\n"
    directory := ReflectionRunnerProject("nlc-test-reflection-alc", suite)
    try {
        run := NlcIn(directory, "test --no-cache --json")

        assert run.ExitCode == 0, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("summary").GetProperty("total").GetInt32() == 1, run.Stdout
        assert root.GetProperty("summary").GetProperty("passed").GetInt32() == 1, run.Stdout
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// A `framework:` REFERENCE RESOLVES INSIDE THE PRIVATE CONTEXT TOO. The build references
// `shared/Microsoft.AspNetCore.App/<version>/` but never copies it, and the CLI's own host bound
// only `Microsoft.NETCore.App`, so before `NativeTestLoadContext` probed the project's framework
// directories this run died with `Could not load file or assembly 'Microsoft.Extensions.Hosting.
// Abstractions'`. The framework assembly lands in the SAME collectible context as the emitted one,
// so it is unloaded with the run. The xunit route is `tests/native/aspnetcore-hosted-services`.
test "the reflection runner runs a BackgroundService from a framework reference in its private context" {
    directory := NewTempDirectory("nlc-test-reflection-framework")
    WriteProjectYml(
        directory,
        "name: ReflectionRunnerFixture\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\ntestFramework: nunit\n\ndependencies:\n  - framework: Microsoft.AspNetCore.App\n"
    )
    File.WriteAllText(Path.Combine(directory, "Worker.nl"), "namespace ReflectionRunnerFixture\n" + "\n" + "import System.Threading\n" + "import System.Threading.Tasks\n" + "import Microsoft.Extensions.Hosting\n" + "\n" + "class SignallingWorker: BackgroundService {\n" + "    Ran: TaskCompletionSource<bool>\n" + "\n" + "    constructor() {\n" + "        Ran = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously)\n" + "    }\n" + "\n" + "    protected override async func ExecuteAsync(stoppingToken: CancellationToken): Task {\n" + "        Ran.TrySetResult(!stoppingToken.IsCancellationRequested)\n" + "        await Task.CompletedTask\n" + "    }\n" + "}\n")
    File.WriteAllText(Path.Combine(directory, "Suite.tests.nl"), "namespace ReflectionRunnerFixture\n" + "\n" + "import System\n" + "import System.Runtime.Loader\n" + "import System.Threading\n" + "import System.Threading.Tasks\n" + "import Microsoft.Extensions.Hosting\n" + "\n" + "class NSharpTests {\n" + "    async func RunsABackgroundServiceFromThePrivateContext(): Task {\n" + "        worker := new SignallingWorker()\n" + "        await worker.StartAsync(CancellationToken.None)\n" + "        ran := await worker.Ran.Task.WaitAsync(TimeSpan.FromSeconds(10))\n" + "        await worker.StopAsync(CancellationToken.None)\n" + "        if !ran {\n" + "            throw new InvalidOperationException(\"the worker ran after its stop\")\n" + "        }\n" + "        frameworkContext := AssemblyLoadContext.GetLoadContext(typeof(BackgroundService).Assembly)\n" + "        testContext := AssemblyLoadContext.GetLoadContext(typeof(NSharpTests).Assembly)\n" + "        if !Object.ReferenceEquals(frameworkContext, testContext) {\n" + "            throw new InvalidOperationException(\"the framework assembly is not in the run's own context\")\n" + "        }\n" + "    }\n" + "}\n")
    try {
        run := NlcIn(directory, "test --no-cache --json")

        assert run.ExitCode == 0, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert root.GetProperty("summary").GetProperty("total").GetInt32() == 1, run.Stdout
        assert root.GetProperty("summary").GetProperty("passed").GetInt32() == 1, run.Stdout
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// DISCOVERY, THE LIFECYCLE ORDER, THE TWO AWAITABLE SHAPES, `[Ignore]` AND THE UNWRAP, IN ONE RUN.
//
// The four lifecycle names and `Dispose` are excluded from discovery and invoked by the runner
// instead, `[Ignore("…")]` becomes a skipped row carrying its reason, a `ValueTask` and a `Task`
// result are both awaited before the row is scored, and a body that throws reaches the reader as
// ITS OWN exception rather than the `TargetInvocationException` reflection wrapped it in.
test "the reflection runner honours lifecycle names, Ignore, both awaitables and the invocation unwrap" {
    suite := "namespace ReflectionRunnerFixture\n" + "\n" + "import System\n" + "import System.Threading.Tasks\n" + "import NUnit.Framework\n" + "\n" + "class NSharpTests {\n" + "    Log: string\n" + "\n" + "    constructor() {\n" + "        Log = \"\"\n" + "    }\n" + "\n" + "    func Setup() {\n" + "        Log = \"setup\"\n" + "    }\n" + "\n" + "    async func AwaitsAValueTask() {\n" + "        await Task.Delay(1)\n" + "        if Log != \"setup\" {\n" + "            throw new InvalidOperationException(\"Setup did not run before the test body\")\n" + "        }\n" + "    }\n" + "\n" + "    async func AwaitsATask(): Task {\n" + "        await Task.Delay(1)\n" + "    }\n" + "\n" + "    [Ignore(\"prerequisite unavailable\")]\n" + "    func IsIgnored() {\n" + "        throw new InvalidOperationException(\"an ignored body must never run\")\n" + "    }\n" + "\n" + "    func ThrowsItsOwnException() {\n" + "        throw new InvalidOperationException(\"the reader's own sentence\")\n" + "    }\n" + "\n" + "    func Teardown() {\n" + "        Log = \"\"\n" + "    }\n" + "}\n"
    directory := ReflectionRunnerProject("nlc-test-reflection-suite", suite)
    try {
        run := NlcIn(directory, "test --no-cache --json")

        // One failing row, so the run fails: the exit code is the summary's, not the runner's mood.
        assert run.ExitCode == 1, run.Stdout + run.Stderr
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        summary := root.GetProperty("summary")

        // FOUR rows, not seven: `Setup`, `Teardown` and the constructor are not tests.
        assert summary.GetProperty("total").GetInt32() == 4, run.Stdout
        assert summary.GetProperty("passed").GetInt32() == 2, run.Stdout
        assert summary.GetProperty("failed").GetInt32() == 1, run.Stdout
        assert summary.GetProperty("skipped").GetInt32() == 1, run.Stdout

        ignored := ResultNamed(root, "IsIgnored")
        assert TextOf(ignored.GetProperty("outcome")) == "skipped", run.Stdout
        assert TextOf(ignored.GetProperty("errorMessage")) == "prerequisite unavailable", run.Stdout
        assert TextOf(ignored.GetProperty("duration")) == "0.000s", run.Stdout

        // The unwrap: `TargetInvocationException`'s own message would be "Exception has been thrown
        // by the target of an invocation." — the reader must see theirs instead.
        failed := ResultNamed(root, "ThrowsItsOwnException")
        assert TextOf(failed.GetProperty("outcome")) == "failed", run.Stdout
        assert TextOf(failed.GetProperty("errorMessage")) == "the reader's own sentence", run.Stdout

        // The fully-qualified name is the declaring type plus the method, and the display name is
        // the method: a reflection-discovered test has no `NSharpDescription` sentence to prefer.
        assert TextOf(failed.GetProperty("name")) == "ReflectionRunnerFixture.NSharpTests.ThrowsItsOwnException", run.Stdout
        assert TextOf(failed.GetProperty("nsharpDescription")) == "ThrowsItsOwnException", run.Stdout

        assert TextOf(ResultNamed(root, "AwaitsAValueTask").GetProperty("outcome")) == "passed", run.Stdout
        assert TextOf(ResultNamed(root, "AwaitsATask").GetProperty("outcome")) == "passed", run.Stdout
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// THE FILTER REACHES BOTH RUNNERS, AND ZERO DISCOVERED TESTS IS A FAILURE.
//
// `TestCommandKernels.SummarizeNativeTestRun` requires a POSITIVE outcome count for `ok`, so a
// filter that admits nothing exits 1 rather than reporting a green empty run. That rule is the same
// on both routes, and it is the one a caller is most likely to hit by typo.
test "a filter that admits nothing fails on the reflection route as it does on the xunit route" {
    suite := "namespace ReflectionRunnerFixture\n" + "\n" + "class NSharpTests {\n" + "    func AlphaPasses() {\n" + "    }\n" + "\n" + "    func BetaPasses() {\n" + "    }\n" + "}\n"
    directory := ReflectionRunnerProject("nlc-test-reflection-filter", suite)
    try {
        matched := NlcIn(directory, "test --no-cache --json --filter Alpha")
        assert matched.ExitCode == 0, matched.Stdout + matched.Stderr
        matchedDocument := JsonDocument.Parse(matched.Stdout)
        assert matchedDocument.RootElement.GetProperty("summary").GetProperty("total").GetInt32() == 1, matched.Stdout
        assert TextOf(ResultNamed(matchedDocument.RootElement, "AlphaPasses").GetProperty("outcome")) == "passed", matched.Stdout
        matchedDocument.Dispose()

        // The fully-qualified name is the OTHER form the filter reads, and it matches too.
        qualified := NlcIn(directory, "test --no-cache --json --filter NSharpTests.BetaPasses")
        assert qualified.ExitCode == 0, qualified.Stdout + qualified.Stderr
        qualifiedDocument := JsonDocument.Parse(qualified.Stdout)
        assert qualifiedDocument.RootElement.GetProperty("summary").GetProperty("total").GetInt32() == 1, qualified.Stdout
        qualifiedDocument.Dispose()

        empty := NlcIn(directory, "test --no-cache --json --filter no-such-name")
        assert empty.ExitCode == 1, empty.Stdout + empty.Stderr
        emptyDocument := JsonDocument.Parse(empty.Stdout)
        emptyRoot := emptyDocument.RootElement
        assert !emptyRoot.GetProperty("ok").GetBoolean(), empty.Stdout
        assert emptyRoot.GetProperty("summary").GetProperty("total").GetInt32() == 0, empty.Stdout
        emptyDocument.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// `--verbose` IS THE RUNNER'S OWN NARRATION, AND IN JSON MODE IT MUST NOT REACH STDOUT.
//
// Both runners write a line per test when `--verbose` is set. In JSON mode the run's writer is
// swapped to STDERR for the duration and restored before the envelope is printed, so the document
// stays alone on stdout and the narration is still readable beside it. A single `Console.SetOut`
// that was never restored — or one that was restored too late — breaks exactly this pair.
test "verbose narration reaches stdout in text mode and stderr in JSON mode, leaving the envelope alone" {
    directory := NewTempDirectory("nlc-test-verbose-streams")
    try {
        WriteProjectYml(directory, "name: VerboseStreams\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Suite.tests.nl"),
            "namespace VerboseStreams\n\ntest \"alpha narrates\" {\n    assert 1 == 1\n}\n"
        )

        text := NlcIn(directory, "test --no-cache --verbose")
        assert text.ExitCode == 0, text.Stdout + text.Stderr
        assert text.Stdout.Contains("Passed alpha narrates"), text.Stdout

        json := NlcIn(directory, "test --no-cache --verbose --json")
        assert json.ExitCode == 0, json.Stdout + json.Stderr
        // STDOUT is the document and nothing else — a strict parse is the assertion.
        assert !json.Stdout.Contains("Passed alpha narrates"), json.Stdout
        verboseDocument := JsonDocument.Parse(json.Stdout)
        assert verboseDocument.RootElement.GetProperty("summary").GetProperty("passed").GetInt32() == 1, json.Stdout
        verboseDocument.Dispose()
        assert json.Stderr.Contains("Passed alpha narrates"), json.Stderr
    } finally {
        Directory.Delete(directory, true)
    }
}

// `--timings` SAYS WHERE A RUN SPENT ITS TIME, AND ONLY WHEN ASKED.
//
// The gate's native sweep records each project's build and run split from this object, so its
// shape is a contract: three non-negative integer milliseconds, a total that covers the other two,
// in the envelope on the JSON route and on STDERR on the text route - exactly where
// `nlc build --timings` puts its own block. Without the flag neither appears, so every envelope a
// caller already reads is unchanged: the anti-vacuity control is the same run minus the flag.
test "--timings reports the build, run and total time in the JSON envelope and on stderr, and nothing without it" {
    directory := NewTempDirectory("nlc-test-timings")
    try {
        WriteProjectYml(directory, "name: TimingsFixture\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Suite.tests.nl"),
            "namespace TimingsFixture\n\ntest \"alpha is timed\" {\n    assert 1 == 1\n}\n"
        )

        timed := NlcIn(directory, "test --no-cache --json --timings")
        assert timed.ExitCode == 0, timed.Stdout + timed.Stderr
        timedDocument := JsonDocument.Parse(timed.Stdout)
        timings := timedDocument.RootElement.GetProperty("timings")
        buildMs := timings.GetProperty("buildMs").GetInt64()
        runMs := timings.GetProperty("runMs").GetInt64()
        totalMs := timings.GetProperty("totalMs").GetInt64()
        assert buildMs > 0, timed.Stdout
        assert runMs >= 0, timed.Stdout
        assert totalMs >= buildMs + runMs, timed.Stdout
        assert timedDocument.RootElement.GetProperty("summary").GetProperty("passed").GetInt32() == 1, timed.Stdout
        timedDocument.Dispose()
        assert !timed.Stderr.Contains("Test timings:"), timed.Stderr

        untimed := NlcIn(directory, "test --no-cache --json")
        assert untimed.ExitCode == 0, untimed.Stdout + untimed.Stderr
        untimedDocument := JsonDocument.Parse(untimed.Stdout)
        timingsElement := new JsonElement()
        assert !untimedDocument.RootElement.TryGetProperty("timings", out timingsElement), untimed.Stdout
        untimedDocument.Dispose()

        text := NlcIn(directory, "test --no-cache --timings")
        assert text.ExitCode == 0, text.Stdout + text.Stderr
        assert text.Stderr.Contains("Test timings:\n  Build:      "), text.Stderr
        assert text.Stderr.Contains("\n  Run:        "), text.Stderr
        assert text.Stderr.Contains("\n  Total:      "), text.Stderr
        assert !text.Stdout.Contains("Test timings:"), text.Stdout

        plain := NlcIn(directory, "test --no-cache")
        assert plain.ExitCode == 0, plain.Stdout + plain.Stderr
        assert !plain.Stderr.Contains("Test timings:"), plain.Stderr
    } finally {
        Directory.Delete(directory, true)
    }
}

// `--no-cache` IS THE WHOLE CACHE STORY, AND A WARM RUN MUST STILL REPORT THE SAME RESULTS.
//
// The flag deletes `<root>/bin/Debug/<tfm>/tests` so the incremental IL build cannot reuse it.
// Nothing else in `nlc test` caches, so the two runs' envelopes must agree on everything but timing.
test "a warm nlc test run reports the same results as the cold one it followed" {
    directory := NewTempDirectory("nlc-test-cache")
    try {
        WriteProjectYml(directory, "name: CacheFixture\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Suite.tests.nl"),
            "namespace CacheFixture\n\ntest \"alpha adds\" {\n    assert 1 + 1 == 2\n}\n\ntest \"beta concatenates\" {\n    assert \"a\" + \"b\" == \"ab\"\n}\n"
        )

        testOutput := Path.Combine(Path.Combine(Path.Combine(Path.Combine(directory, "bin"), "Debug"), "net10.0"), "tests")

        cold := NlcIn(directory, "test --no-cache --json")
        assert cold.ExitCode == 0, cold.Stdout + cold.Stderr
        assert Directory.Exists(testOutput), testOutput

        warm := NlcIn(directory, "test --json")
        assert warm.ExitCode == 0, warm.Stdout + warm.Stderr

        coldDocument := JsonDocument.Parse(cold.Stdout)
        warmDocument := JsonDocument.Parse(warm.Stdout)
        coldSummary := coldDocument.RootElement.GetProperty("summary")
        warmSummary := warmDocument.RootElement.GetProperty("summary")
        assert warmSummary.GetProperty("total").GetInt32() == coldSummary.GetProperty("total").GetInt32(), warm.Stdout
        assert warmSummary.GetProperty("passed").GetInt32() == coldSummary.GetProperty("passed").GetInt32(), warm.Stdout
        assert TextOf(ResultNamed(warmDocument.RootElement, "alpha adds").GetProperty("outcome")) == "passed", warm.Stdout
        assert TextOf(ResultNamed(warmDocument.RootElement, "beta concatenates").GetProperty("outcome")) == "passed", warm.Stdout
        coldDocument.Dispose()
        warmDocument.Dispose()

        // `--no-cache` removes that directory before the build: the next cold run rebuilds it.
        recold := NlcIn(directory, "test --no-cache --json")
        assert recold.ExitCode == 0, recold.Stdout + recold.Stderr
        assert Directory.Exists(testOutput), testOutput
    } finally {
        Directory.Delete(directory, true)
    }
}

// A BUILD THAT FAILS IS REPORTED AS A BUILD FAILURE, ON BOTH ROUTES, AND THE COMPILER'S OWN
// DIAGNOSTIC REACHES STDERR WHILE THE ENVELOPE STAYS ON STDOUT.
test "a test project that does not compile reports the build failure through both output modes" {
    directory := NewTempDirectory("nlc-test-buildfail")
    try {
        WriteProjectYml(directory, "name: BuildFailFixture\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Suite.tests.nl"),
            "namespace BuildFailFixture\n\ntest \"this does not parse\" {\n    assert 1 ===== 2\n}\n"
        )

        text := NlcIn(directory, "test --no-cache")
        assert text.ExitCode == 1, text.Stdout + text.Stderr
        assert text.Stderr.Contains("Test build failed."), text.Stderr

        json := NlcIn(directory, "test --no-cache --json")
        assert json.ExitCode == 1, json.Stdout + json.Stderr
        failureDocument := JsonDocument.Parse(json.Stdout)
        failureRoot := failureDocument.RootElement
        assert !failureRoot.GetProperty("ok").GetBoolean(), json.Stdout
        assert TextOf(failureRoot.GetProperty("error")) == "Test build failed.", json.Stdout
        assert failureRoot.GetProperty("summary").GetProperty("total").GetInt32() == 0, json.Stdout
        failureDocument.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// NO `*.tests.nl` AT ALL IS A GREEN, EMPTY RUN — and a project.yml that is MISSING is not.
test "no test files is a green empty run, and a missing project.yml is a named refusal" {
    empty := NewTempDirectory("nlc-test-emptyproject")
    orphan := NewTempDirectory("nlc-test-noyml")
    try {
        WriteProjectYml(empty, "name: EmptyFixture\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(Path.Combine(empty, "Program.nl"), "namespace EmptyFixture\n\nclass Marker {\n}\n")

        emptyText := NlcIn(empty, "test")
        assert emptyText.ExitCode == 0, emptyText.Stdout + emptyText.Stderr
        assert emptyText.Stdout.Contains("No test files (*.tests.nl) found."), emptyText.Stdout

        emptyJson := NlcIn(empty, "test --json")
        assert emptyJson.ExitCode == 0, emptyJson.Stdout + emptyJson.Stderr
        emptyDocument := JsonDocument.Parse(emptyJson.Stdout)
        assert emptyDocument.RootElement.GetProperty("ok").GetBoolean(), emptyJson.Stdout
        assert emptyDocument.RootElement.GetProperty("summary").GetProperty("total").GetInt32() == 0, emptyJson.Stdout
        emptyDocument.Dispose()

        File.WriteAllText(
            Path.Combine(orphan, "Suite.tests.nl"),
            "namespace Orphan\n\ntest \"alpha adds\" {\n    assert 1 + 1 == 2\n}\n"
        )
        orphanText := NlcIn(orphan, "test")
        assert orphanText.ExitCode == 1, orphanText.Stdout + orphanText.Stderr
        assert orphanText.Stderr.Contains("IL-backed test runs require a project.yml file."), orphanText.Stderr

        orphanJson := NlcIn(orphan, "test --json")
        assert orphanJson.ExitCode == 1, orphanJson.Stdout + orphanJson.Stderr
        orphanDocument := JsonDocument.Parse(orphanJson.Stdout)
        assert !orphanDocument.RootElement.GetProperty("ok").GetBoolean(), orphanJson.Stdout
        orphanDocument.Dispose()
    } finally {
        Directory.Delete(empty, true)
        Directory.Delete(orphan, true)
    }
}

// COVERAGE IS REFUSED HONESTLY RATHER THAN SILENTLY IGNORED, ON BOTH OUTPUT ROUTES.
test "nlc test refuses coverage collection on both output routes and exits 1" {
    directory := NewTempDirectory("nlc-test-coverage")
    try {
        WriteProjectYml(directory, "name: CoverageFixture\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n")
        File.WriteAllText(
            Path.Combine(directory, "Suite.tests.nl"),
            "namespace CoverageFixture\n\ntest \"alpha adds\" {\n    assert 1 + 1 == 2\n}\n"
        )

        text := NlcIn(directory, "test --coverage")
        assert text.ExitCode == 1, text.Stdout + text.Stderr
        assert text.Stderr.Contains("Coverage collection is not available in nlc test yet."), text.Stderr
        assert text.Stdout.Length == 0 || !text.Stdout.Contains("schemaVersion"), text.Stdout

        json := NlcIn(directory, "test --coverage-report --json")
        assert json.ExitCode == 1, json.Stdout + json.Stderr
        coverageDocument := JsonDocument.Parse(json.Stdout)
        coverageRoot := coverageDocument.RootElement
        assert !coverageRoot.GetProperty("ok").GetBoolean(), json.Stdout
        assert TextOf(coverageRoot.GetProperty("error")).Contains("Coverage collection is not available in nlc test yet."), json.Stdout
        coverageDocument.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// A DUPLICATE SIGNATURE, at the product surface. Each declaration reports NL306 naming the other;
// the call in Main also reports NL414 because both identical signatures match it.
test "nlc check reports duplicate free-function signatures and their ambiguous call" {
    directory := NewTempDirectory("nlc-check-function-twin")
    try {
        WriteProjectYml(directory, "name: FunctionTwin\nversion: 0.1.0\noutputType: exe\ntargetFramework: net10.0\n")
        File.WriteAllText(Path.Combine(directory, "A.nl"), "namespace X\n\nfunc Helper(): string {\n    return \"A\"\n}\n")
        File.WriteAllText(Path.Combine(directory, "B.nl"), "namespace X\n\nfunc Helper(): string {\n    return \"B\"\n}\n")
        File.WriteAllText(Path.Combine(directory, "Main.nl"), "namespace X\n\nfunc main() {\n    print Helper()\n}\n")

        run := NlcIn(directory, "check")

        assert run.ExitCode == 1
        assert run.Stderr.Trim().Length == 0
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("summary").GetProperty("errors").GetInt32() == 3
        results := root.GetProperty("results")
        assert results.GetArrayLength() == 3
        sawA := false
        sawB := false
        sawMain := false
        resultEnumerator := results.EnumerateArray()
        while resultEnumerator.MoveNext() {
            result := resultEnumerator.Current
            resultFile := TextOf(result.GetProperty("file"))
            message := TextOf(result.GetProperty("message"))
            if resultFile == "A.nl" {
                sawA = true
                assert TextOf(result.GetProperty("code")) == "NL306"
                assert result.GetProperty("line").GetInt32() == 3
                assert result.GetProperty("column").GetInt32() == 6
                assert message.Contains("'Helper' has the same parameter signature in namespace 'X' as B.nl:3")
            } else if resultFile == "B.nl" {
                sawB = true
                assert TextOf(result.GetProperty("code")) == "NL306"
                assert result.GetProperty("line").GetInt32() == 3
                assert result.GetProperty("column").GetInt32() == 6
                assert message.Contains("'Helper' has the same parameter signature in namespace 'X' as A.nl:3")
            } else {
                sawMain = true
                assert resultFile == "Main.nl"
                assert TextOf(result.GetProperty("code")) == "NL414"
                assert result.GetProperty("line").GetInt32() == 4
                assert result.GetProperty("column").GetInt32() == 11
                assert message.Contains("The call to 'Helper' is ambiguous")
            }
        }
        assert sawA
        assert sawB
        assert sawMain
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}

// ONE TYPE IDENTITY PER NAMESPACE, ACROSS FILES, at the product surface — and the use site. NL339
// owns the duplicate: one result, at the later declaration, naming the first. Measured on 353fb69f7:
// the same project ALSO reported NL201 "Type 'Widget' not found" at the use in Main.nl, because the
// namespace walk refused the second claim instead of picking one. Now the use resolves to the first
// declaration, so the JSON carries exactly the one NL339 and nothing names Main.nl.
test "nlc check reports one NL339 for a type declared in two files of one namespace, and its use resolves" {
    directory := NewTempDirectory("nlc-check-type-twin")
    try {
        WriteProjectYml(directory, "name: TypeTwin\nversion: 0.1.0\noutputType: exe\ntargetFramework: net10.0\n")
        File.WriteAllText(Path.Combine(directory, "A.nl"), "namespace X\n\nclass Widget {\n    Tag: string = \"A\"\n}\n")
        File.WriteAllText(Path.Combine(directory, "B.nl"), "namespace X\n\nclass Widget {\n    Tag: string = \"B\"\n}\n")
        File.WriteAllText(Path.Combine(directory, "Main.nl"), "namespace X\n\nfunc main() {\n    w := new Widget()\n    print w.Tag\n}\n")

        run := NlcIn(directory, "check")

        assert run.ExitCode == 1
        assert run.Stderr.Trim().Length == 0
        document := JsonDocument.Parse(run.Stdout)
        root := document.RootElement
        assert !root.GetProperty("ok").GetBoolean()
        assert root.GetProperty("summary").GetProperty("errors").GetInt32() == 1, run.Stdout
        results := root.GetProperty("results")
        assert results.GetArrayLength() == 1, run.Stdout
        resultEnumerator := results.EnumerateArray()
        assert resultEnumerator.MoveNext()
        result := resultEnumerator.Current
        assert TextOf(result.GetProperty("code")) == "NL339", run.Stdout
        assert TextOf(result.GetProperty("file")) == "B.nl", run.Stdout
        assert result.GetProperty("line").GetInt32() == 3
        assert result.GetProperty("column").GetInt32() == 7
        assert TextOf(result.GetProperty("message")).Contains("A type named 'Widget' is already declared in this namespace, at A.nl:3"), run.Stdout
        document.Dispose()
    } finally {
        Directory.Delete(directory, true)
    }
}
