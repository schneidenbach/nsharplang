namespace NSharpLang.MetamorphicInvariants.Tests

import System
import System.Collections
import System.Collections.Generic
import System.Diagnostics
import System.Globalization
import System.IO
import System.Reflection
import System.Text
import NSharpLang.Compiler
import NSharpLang.Compiler.Ast

class MetaProcessRun {
    ExitCode: int
    Stdout: string
    Stderr: string

    constructor(exitCode: int, stdout: string, stderr: string) {
        ExitCode = exitCode
        Stdout = stdout
        Stderr = stderr
    }

    CombinedOutput: string => Stdout + "\n" + Stderr
}

class MetaDebtObservation {
    Id: string
    Passed: bool
    Detail: string

    constructor(id: string, passed: bool, detail: string) {
        Id = id
        Passed = passed
        Detail = detail
    }
}

class MetaAstMember {
    Token: int
    Name: string
    Value: object?

    constructor(token: int, name: string, value: object?) {
        Token = token
        Name = name
        Value = value
    }
}

func MetaRunProcess(fileName: string, arguments: string, workingDirectory: string, timeoutMilliseconds: int): MetaProcessRun {
    startInfo := new ProcessStartInfo { FileName: fileName, Arguments: arguments }
    startInfo.WorkingDirectory = workingDirectory
    startInfo.RedirectStandardOutput = true
    startInfo.RedirectStandardError = true
    startInfo.UseShellExecute = false
    startInfo.Environment["NLC_NO_DAEMON"] = "1"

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
    process.Dispose()
    return new MetaProcessRun(exitCode, stdout, stderr)
}

func MetaRepositoryRoot(): string {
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

    throw new InvalidOperationException("Could not locate repository root above this test tree.")
}

func MetaCliDll(): string {
    root := MetaRepositoryRoot()
    cliDll := Path.Combine(
        Path.Combine(Path.Combine(Path.Combine(Path.Combine(root, "src"), "NSharpLang.Cli"), "bin"), "Debug"),
        Path.Combine("net10.0", "Cli.dll")
    )
    if !File.Exists(cliDll) {
        throw new InvalidOperationException("Built N# CLI not found at: " + cliDll)
    }

    return cliDll
}

func MetaQuote(value: string): string {
    return "\"" + value + "\""
}

func MetaNlc(arguments: string, workingDirectory: string): MetaProcessRun {
    return MetaRunProcess("dotnet", MetaQuote(MetaCliDll()) + " " + arguments, workingDirectory, 120000)
}

func MetaDotnetApp(assemblyPath: string, workingDirectory: string): MetaProcessRun {
    return MetaRunProcess("dotnet", MetaQuote(assemblyPath), workingDirectory, 120000)
}

func MetaNewTempDir(tag: string): string {
    directory := Path.Combine(Path.GetTempPath(), "nsharp-meta-" + tag + "-" + Guid.NewGuid().ToString("N"))
    Directory.CreateDirectory(directory)
    return directory
}

func MetaDeleteTempDir(directory: string) {
    if Directory.Exists(directory) {
        Directory.Delete(directory, true)
    }
}

func MetaWriteFile(directory: string, relativePath: string, contents: string): string {
    fullPath := Path.Combine(directory, relativePath)
    parent := Path.GetDirectoryName(fullPath)
    if parent != null && parent.Length > 0 {
        Directory.CreateDirectory(parent)
    }
    File.WriteAllText(fullPath, contents)
    return fullPath
}

func MetaExeProjectYml(name: string): string {
    return "name: " + name + "\nversion: 1.0.0\nbackend: il\noutputType: exe\ntargetFramework: net10.0\n"
}

func MetaLibProjectYml(name: string): string {
    return "name: " + name + "\nversion: 1.0.0\nbackend: il\noutputType: library\ntargetFramework: net10.0\n"
}

func MetaBuiltExeDll(projectDir: string, assemblyName: string): string {
    return Path.Combine(Path.Combine(Path.Combine(Path.Combine(projectDir, "bin"), "Debug"), "net10.0"), assemblyName + ".dll")
}

// Exact-match auto-shrink debt ratchet.
//
// Every entry in `expectedDebt` must be failing today, and every failing observation must be listed
// in `expectedDebt`. If a new bug appears, the ratchet fails immediately. If a tracked bug is
// fixed, the ratchet ALSO fails with an instruction to remove the entry and promote the invariant
// to an active green test so the debt table can only ever shrink.
func AssertExactDebtRatchet(suiteName: string, expectedDebt: string[], observations: List<MetaDebtObservation>) {
    expectedSet := new HashSet<string>(StringComparer.Ordinal)
    for id in expectedDebt {
        expectedSet.Add(id)
    }

    observedFailed := new HashSet<string>(StringComparer.Ordinal)
    detailById := new Dictionary<string, string>(StringComparer.Ordinal)
    for obs in observations {
        detailById[obs.Id] = obs.Detail
        if !obs.Passed {
            observedFailed.Add(obs.Id)
        }
    }

    unexpectedFailures := new List<string>()
    for obs in observations {
        if !obs.Passed && !expectedSet.Contains(obs.Id) {
            unexpectedFailures.Add("  + " + obs.Id + " (" + obs.Detail + ")")
        }
    }

    fixedDebt := new List<string>()
    for id in expectedDebt {
        if !observedFailed.Contains(id) {
            detail := ""
            detailById.TryGetValue(id, out detail)
            fixedDebt.Add("  - " + id + " (" + detail + ")")
        }
    }

    if unexpectedFailures.Count > 0 || fixedDebt.Count > 0 {
        builder := new StringBuilder()
        builder.Append(suiteName)
        builder.Append(" debt ratchet mismatch:\n")
        if unexpectedFailures.Count > 0 {
            builder.Append("NEW FAILURES not in KnownDebt:\n")
            for item in unexpectedFailures {
                builder.Append(item)
                builder.Append("\n")
            }
        }
        if fixedDebt.Count > 0 {
            builder.Append("FIXED DEBT — remove from KnownDebt and promote to active green test:\n")
            for item in fixedDebt {
                builder.Append(item)
                builder.Append("\n")
            }
        }
        assert false, builder.ToString()
    }
}

// ─── STRUCTURAL AST FINGERPRINT (SPAN-AGNOSTIC) ──────────────────────────────────────────────
//
// Compares parsed syntax trees ignoring source positions (`Line`, `Column`, `EndLine`,
// `ParameterListEndLine`, `ImportUsage`) so formatter semantic preservation can assert
// `AST(format(x)) == AST(x)` rather than merely checking that formatting re-parses.
func MetaHasParseErrors(errors: List<CompilerError>): bool {
    for err in errors {
        if err.Severity == ErrorSeverity.Error {
            return true
        }
    }
    return false
}

func MetaFormatErrorSummary(errors: List<CompilerError>): string {
    parts := new List<string>()
    for err in errors {
        if err.Severity == ErrorSeverity.Error {
            parts.Add(err.Message)
        }
    }
    return string.Join("; ", parts)
}

func MetaAstFingerprint(unit: CompilationUnit): string {
    builder := new StringBuilder()
    MetaAppendAstValue(builder, unit)
    return builder.ToString()
}

func MetaIsPositionMemberName(name: string): bool {
    return name == "Line" || name == "Column" || name == "EndLine" || name == "ParameterListEndLine" || name == "ImportUsage" || name == "Span" || name == "SourceSpan"
}

func MetaCollectStructuralMembers(nodeType: Type, instance: object): List<MetaAstMember> {
    members := new List<MetaAstMember>()
    seen := new HashSet<string>(StringComparer.Ordinal)

    for field in nodeType.GetFields(BindingFlags.Public | BindingFlags.Instance) {
        if MetaIsPositionMemberName(field.Name) || field.FieldType == typeof(SourceSpan) || !seen.Add(field.Name) {
            continue
        }
        members.Add(new MetaAstMember(field.MetadataToken, field.Name, field.GetValue(instance)))
    }

    for prop in nodeType.GetProperties(BindingFlags.Public | BindingFlags.Instance) {
        if !prop.CanRead || prop.GetIndexParameters().Length > 0 {
            continue
        }
        if MetaIsPositionMemberName(prop.Name) || prop.PropertyType == typeof(SourceSpan) || !seen.Add(prop.Name) {
            continue
        }
        members.Add(new MetaAstMember(prop.MetadataToken, prop.Name, prop.GetValue(instance)))
    }

    // Insertion sort by Name for deterministic cross-run canonical ordering.
    i := 1
    while i < members.Count {
        current := members[i]
        j := i - 1
        while j >= 0 && StringComparer.Ordinal.Compare(members[j].Name, current.Name) > 0 {
            members[j + 1] = members[j]
            j = j - 1
        }
        members[j + 1] = current
        i = i + 1
    }

    return members
}

func MetaAppendAstValue(builder: StringBuilder, value: object?) {
    if value == null {
        builder.Append("null")
        return
    }

    text := value as string
    if text != null {
        builder.Append('"')
        builder.Append(text.Replace("\\", "\\\\").Replace("\n", "\\n").Replace("\r", "\\r").Replace("\"", "\\\""))
        builder.Append('"')
        return
    }

    valueType := value.GetType()
    if valueType == typeof(bool) || valueType == typeof(int) || valueType == typeof(long) || valueType == typeof(double) || valueType.IsEnum {
        builder.Append(Convert.ToString(value, CultureInfo.InvariantCulture) ?? "")
        return
    }

    if valueType == typeof(char) || valueType.IsPrimitive {
        builder.Append(Convert.ToString(value, CultureInfo.InvariantCulture) ?? "")
        return
    }

    list := value as IList
    if list != null {
        builder.Append('[')
        i := 0
        while i < list.Count {
            if i > 0 {
                builder.Append(',')
            }
            MetaAppendAstValue(builder, list[i])
            i = i + 1
        }
        builder.Append(']')
        return
    }

    builder.Append(valueType.Name)
    builder.Append('{')
    members := MetaCollectStructuralMembers(valueType, value)
    i := 0
    while i < members.Count {
        if i > 0 {
            builder.Append(',')
        }
        builder.Append(members[i].Name)
        builder.Append('=')
        MetaAppendAstValue(builder, members[i].Value)
        i = i + 1
    }
    builder.Append('}')
}

func MetaNormalizeLines(text: string): string {
    return text.Replace("\r\n", "\n")
}
