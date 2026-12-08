namespace NSharpLang.CompilerSelfContracts.Tests

import System
import System.Collections.Generic
import System.Globalization
import System.IO
import System.Text
import System.Text.RegularExpressions

// Fast (<1s) source-level self-contract scanner and strict auto-shrink ratchet for `src/`.
//
// Each rule tracks exact per-file occurrence counts using `"<relativePath>|<count>"` entries so
// unrelated edits above or below a line never churn the ratchet, while:
//   - ANY new occurrence (in a new file or an existing ratcheted file) immediately fails.
//   - ANY fixed occurrence (count drops or hits 0) immediately fails with
//     `"shrunk — update ratchet!"` so technical debt strictly moves toward zero.
static class CompilerSelfContractScanner {
    static func RepositoryRoot(): string {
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

        throw new InvalidOperationException("Could not find repository root (NSharpLang.sln) above this test tree.")
    }

    static func NormalizeRelativePath(path: string): string {
        return path.Replace('\\', '/')
    }

    static func IsBuildOutputPath(relativePath: string): bool {
        normalized := NormalizeRelativePath(relativePath)
        for segment in normalized.Split('/') {
            if segment == "bin" || segment == "obj" || segment == "TestResults" {
                return true
            }
        }

        return false
    }

    static func IsProductSourceRelativePath(relativePath: string): bool {
        normalized := NormalizeRelativePath(relativePath)
        if IsBuildOutputPath(normalized) {
            return false
        }

        if !normalized.EndsWith(".nl", StringComparison.Ordinal) {
            return false
        }

        if normalized.EndsWith(".tests.nl", StringComparison.Ordinal) {
            return false
        }

        return true
    }

    // Collects all non-test product `.nl` files under `src/` whose normalized repo-relative path
    // starts with any of `relativePrefixes` (pass `["src/"]` for all of `src/`).
    static func CollectProductFiles(repositoryRoot: string, relativePrefixes: string[]): List<string> {
        srcRoot := Path.Combine(repositoryRoot, "src")
        files := new List<string>()
        for fullPath in Directory.EnumerateFiles(srcRoot, "*.nl", SearchOption.AllDirectories) {
            relative := NormalizeRelativePath(Path.GetRelativePath(repositoryRoot, fullPath))
            if !IsProductSourceRelativePath(relative) {
                continue
            }

            matched := false
            for prefix in relativePrefixes {
                if relative.StartsWith(prefix, StringComparison.Ordinal) {
                    matched = true
                    break
                }
            }

            if matched {
                files.Add(relative)
            }
        }

        files.Sort(StringComparer.Ordinal)
        return files
    }

    // Strips a trailing `// ...` line comment while respecting double-quoted strings and
    // single-quoted character literals so `"http://..."` is never truncated as a comment.
    static func StripLineComment(line: string): string {
        inDoubleQuote := false
        inSingleQuote := false
        escaped := false
        i := 0
        while i < line.Length {
            ch := line[i]
            if inDoubleQuote {
                if escaped {
                    escaped = false
                } else if ch == '\\' {
                    escaped = true
                } else if ch == '"' {
                    inDoubleQuote = false
                }
            } else if inSingleQuote {
                if escaped {
                    escaped = false
                } else if ch == '\\' {
                    escaped = true
                } else if ch == '\'' {
                    inSingleQuote = false
                }
            } else {
                if ch == '"' {
                    inDoubleQuote = true
                } else if ch == '\'' {
                    inSingleQuote = true
                } else if ch == '/' && i + 1 < line.Length && line[i + 1] == '/' {
                    return line.Substring(0, i)
                }
            }

            i = i + 1
        }

        return line
    }

    static func CountRegexMatchesInLines(lines: string[], pattern: Regex): int {
        count := 0
        i := 0
        while i < lines.Length {
            code := StripLineComment(lines[i])
            if code.Length > 0 {
                count = count + pattern.Matches(code).Count
            }

            i = i + 1
        }

        return count
    }

    static func ScanFilesWithRegex(
        repositoryRoot: string,
        relativePaths: List<string>,
        pattern: Regex
    ): Dictionary<string, int> {
        counts := new Dictionary<string, int>(StringComparer.Ordinal)
        for relative in relativePaths {
            fullPath := Path.Combine(repositoryRoot, relative)
            text := File.ReadAllText(fullPath)
            if !pattern.IsMatch(text) {
                continue
            }

            lines := File.ReadAllLines(fullPath)
            count := CountRegexMatchesInLines(lines, pattern)
            if count > 0 {
                counts[relative] = count
            }
        }

        return counts
    }

    // Rule 1 (#480): No `new CustomAttributeBuilder(` in `src/`.
    static func CustomAttributeBuilderPattern(): Regex {
        return new Regex("\\bnew\\s+(?:[A-Za-z0-9_]+\\s*\\.\\s*)*CustomAttributeBuilder\\s*\\(", RegexOptions.Compiled)
    }

    // Rule 2 (#480, #489): No runtime-only `Enum.GetUnderlyingType(`, `Enum.IsDefined(`,
    // `Enum.Parse(`, or `Nullable.GetUnderlyingType(` in Semantics/Model/Plan.
    static func RuntimeOnlyEnumOrNullablePattern(): Regex {
        return new Regex("\\b(?:Enum\\s*\\.\\s*(?:GetUnderlyingType|IsDefined|Parse)|Nullable\\s*\\.\\s*GetUnderlyingType)\\s*\\(", RegexOptions.Compiled)
    }

    // Rule 3 (#489): No `== typeof(object)` / `!= typeof(object)` / `== typeof(int)` /
    // `!= typeof(int)` identity checks in `src/NSharpLang.Compiler.Core/Semantics/`.
    static func TypeofObjectOrIntIdentityPattern(): Regex {
        return new Regex("(?:==|!=)\\s*typeof\\s*\\(\\s*(?:System\\s*\\.\\s*(?:Object|Int32)|object|int)\\s*\\)|typeof\\s*\\(\\s*(?:System\\s*\\.\\s*(?:Object|Int32)|object|int)\\s*\\)\\s*(?:==|!=)", RegexOptions.Compiled)
    }

    // Rule 5 (#486): No `new NullabilityInfoContext(` in `src/` outside a dedicated cache/factory.
    static func NewNullabilityInfoContextPattern(): Regex {
        return new Regex("\\bnew\\s+(?:[A-Za-z0-9_]+\\s*\\.\\s*)*NullabilityInfoContext\\s*\\(", RegexOptions.Compiled)
    }

    // Rule 6a (#494): No `cmd /c` shell invocation in Driver / Compiler.
    static func CmdShellInvocationPattern(): Regex {
        return new Regex("cmd(?:\\.exe)?\\s+/c|\"cmd(?:\\.exe)?\"\\s*,\\s*\"/c\\b", RegexOptions.Compiled | RegexOptions.IgnoreCase)
    }

    // Rule 6b (#493): No non-atomic `File.WriteAllText(` in Driver / Compiler.
    static func FileWriteAllTextPattern(): Regex {
        return new Regex("\\bFile\\s*\\.\\s*WriteAllText\\s*\\(", RegexOptions.Compiled)
    }

    // Rule 7b (#484): No `== 136` / `!= 136` newline-kind checks in compacted-stream kernels.
    static func NewlineKind136Pattern(): Regex {
        return new Regex("(?:==|!=)\\s*136\\b|\\b136\\s*(?:==|!=)", RegexOptions.Compiled)
    }

    // Rule 4 (#470, #473): Detect raw `FieldBuilder` / `MethodBuilder` / `ConstructorBuilder`
    // (or unbound raw field-builder array/slot carriers like `fields[0]` / `continuationField`)
    // passed directly to `il.Emit(OpCodes.Stfld|Stsfld|Ldfld|Ldflda|Ldsfld|Ldsflda|Call|Callvirt|Newobj|Ldftn, ...)`.
    static func CountRawBuilderTokenEmits(lines: string[]): int {
        funcHeaderPattern := new Regex("^\\s*(?:pub\\s+|internal\\s+|private\\s+|static\\s+|override\\s+|virtual\\s+|async\\s+)*func\\b", RegexOptions.None)
        builderDeclPattern := new Regex("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*:\\s*(?:FieldBuilder|MethodBuilder|ConstructorBuilder)\\b", RegexOptions.None)
        defineBuilderPattern := new Regex("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*:=\\s*[^\\r\\n]*\\.\\s*Define(?:Field|Method|Constructor)\\s*\\(", RegexOptions.None)
        boundAssignPattern := new Regex("\\b([A-Za-z_][A-Za-z0-9_]*)\\s*(?::=|=)\\s*[^\\r\\n]*(?:BindField|BindMethod|BindConstructor|TypeBuilder\\s*\\.\\s*Get(?:Field|Method|Constructor)|memberFields)\\b", RegexOptions.None)
        emitPrefixPattern := new Regex("\\.\\s*Emit\\s*\\(\\s*OpCodes\\s*\\.\\s*(Stfld|Stsfld|Ldfld|Ldflda|Ldsfld|Ldsflda|Call|Callvirt|Newobj|Ldftn)\\s*,", RegexOptions.None)
        rawFieldArrayPattern := new Regex("^(?:fields|fieldBuilders)\\s*\\[", RegexOptions.None)
        boundCallPattern := new Regex("\\b(?:BindField|BindMethod|BindConstructor|TypeBuilder\\s*\\.\\s*Get(?:Field|Method|Constructor))\\s*\\(", RegexOptions.None)

        rawBuilders := new HashSet<string>(StringComparer.Ordinal)
        boundVars := new HashSet<string>(StringComparer.Ordinal)
        count := 0

        i := 0
        while i < lines.Length {
            code := StripLineComment(lines[i])
            if code.Length == 0 {
                i = i + 1
                continue
            }

            if funcHeaderPattern.IsMatch(code) {
                rawBuilders.Clear()
                boundVars.Clear()
            }

            builderMatches := builderDeclPattern.Matches(code)
            mi := 0
            while mi < builderMatches.Count {
                matchItem := builderMatches[mi]
                group := matchItem.Groups[1]
                name := group.Value
                rawBuilders.Add(name)
                boundVars.Remove(name)
                mi = mi + 1
            }

            defineMatches := defineBuilderPattern.Matches(code)
            mi = 0
            while mi < defineMatches.Count {
                matchItem := defineMatches[mi]
                group := matchItem.Groups[1]
                name := group.Value
                rawBuilders.Add(name)
                boundVars.Remove(name)
                mi = mi + 1
            }

            boundMatches := boundAssignPattern.Matches(code)
            mi = 0
            while mi < boundMatches.Count {
                matchItem := boundMatches[mi]
                group := matchItem.Groups[1]
                name := group.Value
                boundVars.Add(name)
                rawBuilders.Remove(name)
                mi = mi + 1
            }

            emitMatches := emitPrefixPattern.Matches(code)
            mi = 0
            while mi < emitMatches.Count {
                matchItem := emitMatches[mi]
                opcodeGroup := matchItem.Groups[1]
                opcode := opcodeGroup.Value
                argStart := matchItem.Index + matchItem.Length
                arg := ExtractCallArgumentUntilClosingParen(code, argStart).Trim()
                mi = mi + 1
                if arg.Length == 0 {
                    continue
                }

                if boundCallPattern.IsMatch(arg) {
                    continue
                }

                isViolation := false
                if rawBuilders.Contains(arg) {
                    isViolation = true
                } else if IsFieldTokenOpcode(opcode) {
                    if rawFieldArrayPattern.IsMatch(arg) {
                        isViolation = true
                    } else if arg == "continuationField" && !boundVars.Contains("continuationField") {
                        isViolation = true
                    }
                }

                if isViolation {
                    count = count + 1
                }
            }

            i = i + 1
        }

        return count
    }

    static func IsFieldTokenOpcode(opcode: string): bool {
        return opcode == "Stfld" || opcode == "Stsfld" || opcode == "Ldfld" || opcode == "Ldflda" || opcode == "Ldsfld" || opcode == "Ldsflda"
    }

    static func ExtractCallArgumentUntilClosingParen(text: string, startIndex: int): string {
        depth := 1
        inDoubleQuote := false
        inSingleQuote := false
        escaped := false
        i := startIndex
        while i < text.Length {
            ch := text[i]
            if inDoubleQuote {
                if escaped {
                    escaped = false
                } else if ch == '\\' {
                    escaped = true
                } else if ch == '"' {
                    inDoubleQuote = false
                }
            } else if inSingleQuote {
                if escaped {
                    escaped = false
                } else if ch == '\\' {
                    escaped = true
                } else if ch == '\'' {
                    inSingleQuote = false
                }
            } else {
                if ch == '"' {
                    inDoubleQuote = true
                } else if ch == '\'' {
                    inSingleQuote = true
                } else if ch == '(' {
                    depth = depth + 1
                } else if ch == ')' {
                    depth = depth - 1
                    if depth == 0 {
                        return text.Substring(startIndex, i - startIndex)
                    }
                }
            }

            i = i + 1
        }

        return text.Substring(startIndex)
    }

    // Rule 7a (#484): Count `new ParserState(...)` calls with exactly 6 arguments (omitting `source`).
    // Operates across comment-stripped joined text so both single-line and multi-line calls are handled.
    static func ParserStateNewPattern(): Regex {
        return new Regex("\\bnew\\s+(?:[A-Za-z0-9_]+\\s*\\.\\s*)*ParserState\\s*\\(", RegexOptions.Compiled)
    }

    static func CountSixArgParserStateCalls(lines: string[]): int {
        return CountSixArgParserStateCallsWithPattern(lines, ParserStateNewPattern())
    }

    static func CountSixArgParserStateCallsWithPattern(lines: string[], pattern: Regex): int {
        builder := new StringBuilder()
        i := 0
        while i < lines.Length {
            builder.Append(StripLineComment(lines[i]))
            builder.Append('\n')
            i = i + 1
        }

        code := builder.ToString()
        count := 0
        matches := pattern.Matches(code)
        mi := 0
        while mi < matches.Count {
            matchItem := matches[mi]
            argCount := CountTopLevelCallArguments(code, matchItem.Index + matchItem.Length)
            if argCount == 6 {
                count = count + 1
            }

            mi = mi + 1
        }

        return count
    }

    static func ScanFilesForSixArgParserState(repositoryRoot: string, relativePaths: List<string>): Dictionary<string, int> {
        pattern := ParserStateNewPattern()
        counts := new Dictionary<string, int>(StringComparer.Ordinal)
        for relative in relativePaths {
            fullPath := Path.Combine(repositoryRoot, relative)
            text := File.ReadAllText(fullPath)
            if text.IndexOf("ParserState", StringComparison.Ordinal) < 0 {
                continue
            }

            lines := File.ReadAllLines(fullPath)
            count := CountSixArgParserStateCallsWithPattern(lines, pattern)
            if count > 0 {
                counts[relative] = count
            }
        }

        return counts
    }

    static func CountTopLevelCallArguments(text: string, startIndex: int): int {
        parenDepth := 1
        bracketDepth := 0
        inDoubleQuote := false
        inSingleQuote := false
        escaped := false
        hasNonWhitespace := false
        commas := 0

        i := startIndex
        while i < text.Length {
            ch := text[i]
            if inDoubleQuote {
                if escaped {
                    escaped = false
                } else if ch == '\\' {
                    escaped = true
                } else if ch == '"' {
                    inDoubleQuote = false
                }
            } else if inSingleQuote {
                if escaped {
                    escaped = false
                } else if ch == '\\' {
                    escaped = true
                } else if ch == '\'' {
                    inSingleQuote = false
                }
            } else {
                if ch == '"' {
                    inDoubleQuote = true
                    hasNonWhitespace = true
                } else if ch == '\'' {
                    inSingleQuote = true
                    hasNonWhitespace = true
                } else if ch == '(' {
                    parenDepth = parenDepth + 1
                    hasNonWhitespace = true
                } else if ch == ')' {
                    parenDepth = parenDepth - 1
                    if parenDepth == 0 {
                        if !hasNonWhitespace {
                            return 0
                        }

                        return commas + 1
                    }
                } else if ch == '[' {
                    bracketDepth = bracketDepth + 1
                    hasNonWhitespace = true
                } else if ch == ']' {
                    if bracketDepth > 0 {
                        bracketDepth = bracketDepth - 1
                    }
                } else if ch == ',' && parenDepth == 1 && bracketDepth == 0 {
                    commas = commas + 1
                } else if !char.IsWhiteSpace(ch) {
                    hasNonWhitespace = true
                }
            }

            i = i + 1
        }

        return -1
    }

    static func ParseRatchetEntries(ruleId: string, ratchetEntries: string[]): Dictionary<string, int> {
        expected := new Dictionary<string, int>(StringComparer.Ordinal)
        for entry in ratchetEntries {
            separator := entry.LastIndexOf('|')
            if separator <= 0 || separator >= entry.Length - 1 {
                throw new InvalidOperationException("[" + ruleId + "] Malformed ratchet entry (expected '<path>|<count>'): " + entry)
            }

            path := NormalizeRelativePath(entry.Substring(0, separator))
            countText := entry.Substring(separator + 1)
            parsedCount := int.Parse(countText, CultureInfo.InvariantCulture)
            if parsedCount <= 0 {
                throw new InvalidOperationException("[" + ruleId + "] Ratchet entry must have positive count (>0): " + entry)
            }

            if expected.ContainsKey(path) {
                throw new InvalidOperationException("[" + ruleId + "] Duplicate ratchet entry for path: " + path)
            }

            expected[path] = parsedCount
        }

        return expected
    }

    // Strict exact-match auto-shrink ratchet evaluator.
    // Returns an empty list iff every observed file count matches its ratcheted count exactly.
    static func EvaluateRatchet(
        ruleId: string,
        ruleSummary: string,
        observedCounts: Dictionary<string, int>,
        ratchetEntries: string[]
    ): List<string> {
        expected := ParseRatchetEntries(ruleId, ratchetEntries)
        failures := new List<string>()

        observedPaths := new List<string>()
        for key in observedCounts.Keys {
            observedPaths.Add(key)
        }
        observedPaths.Sort(StringComparer.Ordinal)

        for rawPath in observedPaths {
            observed := observedCounts[rawPath]
            if observed <= 0 {
                continue
            }

            path := NormalizeRelativePath(rawPath)
            if !expected.ContainsKey(path) {
                failures.Add("[" + ruleId + "] NEW violation in " + path + ": observed " + observed.ToString(CultureInfo.InvariantCulture) + " (unlisted in ratchet; expected 0). " + ruleSummary)
                continue
            }

            expectedCount := expected[path]
            if observed > expectedCount {
                delta := observed - expectedCount
                failures.Add("[" + ruleId + "] REGRESSION in " + path + ": observed " + observed.ToString(CultureInfo.InvariantCulture) + ", ratchet allows " + expectedCount.ToString(CultureInfo.InvariantCulture) + " (+" + delta.ToString(CultureInfo.InvariantCulture) + "). " + ruleSummary)
            } else if observed < expectedCount {
                delta := expectedCount - observed
                failures.Add("[" + ruleId + "] " + path + " shrunk — update ratchet! observed " + observed.ToString(CultureInfo.InvariantCulture) + ", ratchet still lists " + expectedCount.ToString(CultureInfo.InvariantCulture) + " (-" + delta.ToString(CultureInfo.InvariantCulture) + ").")
            }
        }

        expectedPaths := new List<string>()
        for key in expected.Keys {
            expectedPaths.Add(key)
        }
        expectedPaths.Sort(StringComparer.Ordinal)

        for path in expectedPaths {
            expectedCount := expected[path]
            observed := 0
            if observedCounts.ContainsKey(path) {
                observed = observedCounts[path]
            }

            if observed <= 0 {
                failures.Add("[" + ruleId + "] " + path + " shrunk — update ratchet! observed 0, ratchet still lists " + expectedCount.ToString(CultureInfo.InvariantCulture) + " (remove entry).")
            }
        }

        return failures
    }
}
