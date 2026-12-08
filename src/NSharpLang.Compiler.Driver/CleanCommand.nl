namespace NSharpLang.Cli.Commands

import System
import System.Collections.Generic
import System.IO
import NSharpLang.Cli
import NSharpLang.Compiler

class CleanCommand {
    static func Execute(args: string[]): int {
        options := CleanCommandKernels.GetOptionSummary(args)
        if options.ShowHelp {
            print CleanCommandKernels.GetHelpText()
            return 0
        }

        projectRoot := Path.GetFullPath(options.ProjectOption ?? Environment.CurrentDirectory)
        cleanAll := options.CleanAll

        if !Directory.Exists(projectRoot) {
            return CommandOutputKernels.Error(CommandOutputKernels.GetProjectDirectoryNotFoundMessage(projectRoot))
        }

        try {
            removed := RemoveArtifacts(projectRoot)

            if cleanAll {
                cacheExitCode := ClearNuGetCaches()
                if cacheExitCode != 0 {
                    return cacheExitCode
                }
            }

            if removed.Count == 0 {
                print CleanCommandKernels.GetNoArtifactsFoundMessage(projectRoot)
            } else {
                print CleanCommandKernels.GetRemovedArtifactsHeader(removed.Count)
                for removedItem in removed {
                    print CleanCommandKernels.GetRemovedArtifactLine(removedItem)
                }
            }

            if cleanAll {
                print CleanCommandKernels.GetClearedNuGetCachesMessage()
            }

            return 0
        } catch ex: Exception {
            if CompilerFault.IsFatal(ex) {
                throw
            }
            return CommandOutputKernels.Error(CleanCommandKernels.GetCleanFailedMessage(CompilerFault.CommandFailureText(ex)))
        }
    }

    static func RemoveArtifacts(projectRoot: string): List<string> {
        candidates := new List<string>()
        AddArtifactCandidates(projectRoot, candidates)
        ordered := CleanArtifactDirectoryOrderer.Order(candidates)

        removed := new List<string>()
        for dir in ordered {
            if Directory.Exists(dir) {
                DeleteDirectoryTree(dir)
                removed.Add(CommandOutputKernels.NormalizePath(Path.GetRelativePath(projectRoot, dir)))
            }
        }

        array := removed.ToArray()
        Array.Sort(array, 0, array.Length, StringComparer.Ordinal)

        sorted := new List<string>()
        for arrayItem in array {
            sorted.Add(arrayItem)
        }

        return sorted
    }

    static func AddArtifactCandidates(projectRoot: string, candidates: List<string>) {
        AddIfExists(candidates, Path.Combine(projectRoot, "bin"))
        AddIfExists(candidates, Path.Combine(projectRoot, "obj"))
        AddIfExists(candidates, Path.Combine(projectRoot, ".nlc"))
        AddArtifactCandidatesRecursive(projectRoot, candidates)
    }

    static func AddArtifactCandidatesRecursive(directory: string, candidates: List<string>) {
        subdirectories := new string[](0)
        try {
            subdirectories = Directory.GetDirectories(directory, "*", SearchOption.TopDirectoryOnly)
        } catch {
            return
        }

        for subdirectory in subdirectories {
            AddIfExists(candidates, subdirectory)

            directoryName := Path.GetFileName(subdirectory) ?? ""
            if String.Compare(directoryName, "node_modules", StringComparison.OrdinalIgnoreCase) != 0 {
                AddArtifactCandidatesRecursive(subdirectory, candidates)
            }
        }
    }

    static func AddIfExists(candidates: List<string>, directory: string) {
        if Directory.Exists(directory) {
            candidates.Add(directory)
        }
    }

    static func DeleteDirectoryTree(directory: string) {
        if !Directory.Exists(directory) {
            return
        }

        try {
            Directory.Delete(directory, true)
        } catch ex: UnauthorizedAccessException {
            ClearReadOnlyAttributes(directory)
            Directory.Delete(directory, true)
        } catch ex: IOException {
            ClearReadOnlyAttributes(directory)
            Directory.Delete(directory, true)
        }
    }

    static func ClearReadOnlyAttributes(directory: string) {
        if !Directory.Exists(directory) {
            return
        }

        try {
            dirInfo := new DirectoryInfo(directory)
            if dirInfo.Attributes.HasFlag(FileAttributes.ReadOnly) {
                dirInfo.Attributes = FileAttributes.Normal
            }
            // nlc:ignore NL011
        } catch {
            // Best effort before retry; Directory.Delete will report any remaining permission failure.
        }

        files := new string[](0)
        try {
            files = Directory.GetFiles(directory, "*", SearchOption.TopDirectoryOnly)
        } catch {
            files = new string[](0)
        }

        for file in files {
            try {
                fileInfo := new FileInfo(file)
                if fileInfo.IsReadOnly {
                    fileInfo.IsReadOnly = false
                }
                // nlc:ignore NL011
            } catch {
                // Best effort before retry.
            }
        }

        subdirectories := new string[](0)
        try {
            subdirectories = Directory.GetDirectories(directory, "*", SearchOption.TopDirectoryOnly)
        } catch {
            subdirectories = new string[](0)
        }

        for subdirectory in subdirectories {
            ClearReadOnlyAttributes(subdirectory)
        }
    }

    static func ClearNuGetCaches(): int {
        result := DotnetRunner.RunArguments(["nuget", "locals", "all", "--clear"], null, true, null)

        if result.ExitCode == 0 {
            return 0
        }

        return CommandOutputKernels.Error(CleanCommandKernels.GetClearNuGetCachesFailedMessage((result.Stderr + result.Stdout).Trim()))
    }
}
