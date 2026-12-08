namespace NSharpLang.Cli.Commands

import System
import System.IO
import System.Text
import NSharpLang.Compiler

class UpdateCommand {
    static func Execute(args: string[]): int {
        arguments := UpdateCommandKernels.GetArgumentSummary(args)
        if arguments.ShowHelp {
            print UpdateCommandKernels.GetHelpText()
            return 0
        }

        projectRoot := Environment.CurrentDirectory
        projectYml := Path.Combine(projectRoot, "project.yml")
        dryRun := arguments.DryRun

        if !File.Exists(projectYml) {
            return CommandOutputKernels.Error(UpdateCommandKernels.GetMissingProjectFileMessage())
        }

        targetPackage := arguments.TargetPackage

        try {
            config := ProjectFileParser.Parse(projectYml)
            allNuGetDeps := UpdateDependencyFilter.FilterAllNuGetDependencies(config.Dependencies)

            if allNuGetDeps.Count == 0 {
                print UpdateCommandKernels.GetNoNuGetDependenciesMessage()
                return 0
            }

            nugetDeps := allNuGetDeps
            if targetPackage != null {
                targetValue := targetPackage ?? ""
                nugetDeps = UpdateDependencyFilter.FilterTargetNuGetDependencies(allNuGetDeps, targetValue)
                if nugetDeps.Count == 0 {
                    return CommandOutputKernels.Error(UpdateCommandKernels.GetPackageNotFoundMessage(targetValue))
                }
            }

            lines := File.ReadAllLines(projectYml)
            updated := 0

            depIndex := 0
            while depIndex < nugetDeps.Count {
                dep := nugetDeps[depIndex]
                packageName := dep.Nuget ?? ""
                latest := AddCommand.ResolveLatestVersion(packageName, false)
                if latest == null {
                    Console.Error.WriteLine(UpdateCommandKernels.GetResolveLatestFailureMessage(packageName))
                    depIndex = depIndex + 1
                    continue
                }

                latestValue := latest ?? ""
                currentVersion := dep.Version ?? ""
                if currentVersion == latestValue {
                    if dryRun || targetPackage != null {
                        print UpdateCommandKernels.GetPackageUpToDateMessage(packageName, currentVersion)
                    }

                    depIndex = depIndex + 1
                    continue
                }

                print UpdateCommandKernels.GetPackageUpdateMessage(packageName, currentVersion, latestValue)

                if !dryRun {
                    ApplyPackageUpdate(lines, packageName, latestValue)
                    updated = updated + 1
                }

                depIndex = depIndex + 1
            }

            if !dryRun && updated > 0 {
                WriteProjectLines(projectYml, lines)
                RestoreCommand.Restore(projectRoot, true)
                print UpdateCommandKernels.GetUpdatedPackagesMessage(updated)
            } else if dryRun {
                print UpdateCommandKernels.GetDryRunMessage()
            } else {
                print UpdateCommandKernels.GetAllPackagesUpToDateMessage()
            }

            return 0
        } catch ex: Exception {
            if CompilerFault.IsFatal(ex) {
                throw
            }
            return CommandOutputKernels.Error(UpdateCommandKernels.GetFailedMessage(CompilerFault.CommandFailureText(ex)))
        }
    }

    static func ApplyPackageUpdate(lines: string[], packageName: string, latest: string) {
        i := 0
        while i < lines.Length {
            trimmed := lines[i].Trim()

            if IsShorthandPackageLine(trimmed, packageName) {
                atIndex := lines[i].IndexOf('@')
                if atIndex > 0 {
                    afterAt := lines[i].Substring(atIndex + 1)
                    quoteSuffix := ""
                    trimmedAfter := afterAt.TrimEnd()
                    if trimmedAfter.Length > 0 && (trimmedAfter[trimmedAfter.Length - 1] == '"' || trimmedAfter[trimmedAfter.Length - 1] == '\'') {
                        quoteSuffix = trimmedAfter[trimmedAfter.Length - 1].ToString()
                    }
                    lines[i] = lines[i].Substring(0, atIndex + 1) + latest + quoteSuffix
                }

                return
            }

            if IsNuGetMappingPackageLine(trimmed, packageName) {
                j := i + 1
                limit := i + 3
                while j < lines.Length && j <= limit {
                    versionIndex := FirstNonWhitespaceIndex(lines[j])
                    if StartsWithAt(lines[j], versionIndex, "version:") {
                        indent := ""
                        if versionIndex > 0 {
                            indent = lines[j].Substring(0, versionIndex)
                        }

                        lines[j] = indent + "version: " + latest
                        return
                    }

                    j = j + 1
                }

                return
            }

            i = i + 1
        }
    }

    static func IsShorthandPackageLine(trimmed: string, packageName: string): bool {
        if !trimmed.StartsWith("- ", StringComparison.Ordinal) {
            return false
        }

        entry := trimmed.Substring(2).TrimStart()
        entry = StripInlineComment(entry).Trim()
        entry = UnquoteYamlScalar(entry)
        atIndex := entry.IndexOf('@')
        if atIndex <= 0 {
            return false
        }

        candidate := entry.Substring(0, atIndex).Trim()
        return String.Compare(candidate, packageName, StringComparison.OrdinalIgnoreCase) == 0
    }

    static func IsNuGetMappingPackageLine(trimmed: string, packageName: string): bool {
        entry := trimmed
        if entry.StartsWith("- ", StringComparison.Ordinal) {
            entry = entry.Substring(2).TrimStart()
        }

        if entry.Length < 6 || String.Compare(entry, 0, "nuget:", 0, 6, StringComparison.OrdinalIgnoreCase) != 0 {
            return false
        }

        remainder := entry.Substring(6).Trim()
        remainder = StripInlineComment(remainder).Trim()
        remainder = UnquoteYamlScalar(remainder)
        return String.Compare(remainder, packageName, StringComparison.OrdinalIgnoreCase) == 0
    }

    static func StripInlineComment(text: string): string {
        inSingle := false
        inDouble := false
        i := 0
        while i < text.Length {
            ch := text[i]
            if ch == '\'' && !inDouble {
                inSingle = !inSingle
            } else if ch == '"' && !inSingle {
                inDouble = !inDouble
            } else if ch == '#' && !inSingle && !inDouble {
                if i == 0 || char.IsWhiteSpace(text[i - 1]) {
                    return text.Substring(0, i)
                }
            }
            i = i + 1
        }
        return text
    }

    static func UnquoteYamlScalar(text: string): string {
        if text.Length >= 2 {
            first := text[0]
            last := text[text.Length - 1]
            if (first == '"' && last == '"') || (first == '\'' && last == '\'') {
                return text.Substring(1, text.Length - 2).Trim()
            }
        }
        return text
    }

    static func ContainsIgnoreCase(text: string, value: string): bool {
        if value.Length == 0 {
            return true
        }

        limit := text.Length - value.Length
        index := 0
        while index <= limit {
            if String.Compare(text, index, value, 0, value.Length, StringComparison.OrdinalIgnoreCase) == 0 {
                return true
            }

            index = index + 1
        }

        return false
    }

    static func FirstNonWhitespaceIndex(text: string): int {
        index := 0
        while index < text.Length && char.IsWhiteSpace(text[index]) {
            index = index + 1
        }

        return index
    }

    static func StartsWithAt(text: string, start: int, value: string): bool {
        if start < 0 || start + value.Length > text.Length {
            return false
        }

        index := 0
        while index < value.Length {
            if text[start + index] != value[index] {
                return false
            }

            index = index + 1
        }

        return true
    }

    static func WriteProjectLines(projectYml: string, lines: string[]) {
        builder := new StringBuilder()

        for line in lines {
            builder.AppendLine(line)
        }

        File.WriteAllText(projectYml, builder.ToString())
    }
}
