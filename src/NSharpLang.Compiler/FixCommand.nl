namespace NSharpLang.Cli.Commands

import System
import System.Collections.Generic
import System.IO
import NSharpLang.Cli
import NSharpLang.Compiler
import NSharpLang.Compiler.Ast
import NSharpLang.Compiler.CodeIntelligence

// The fix command owns the complete discovery -> analysis -> safety -> write -> output route.
// Command-specific policy stays in FixCommandKernels; this owner only coordinates the existing
// compiler-service and edit engines, prevalidating every file before each atomic write.
class FixCommand {
    static func Execute(args: string[]): int {
        arguments := FixCommandArgumentKernels.GetArgumentSummary(args)
        if arguments.ShowHelp {
            Console.WriteLine(FixCommandKernels.GetHelpText())
            return 0
        }

        dryRun := arguments.DryRun
        useText := FixCommandArgumentKernels.GetEffectiveOutputMode(arguments.UseText) == 2
        includeReviewNeeded := arguments.IncludeReviewNeeded
        fileArg := arguments.FileOption
        projectDir := FixCommandKernels.GetProjectDirectory(
            arguments.ProjectOption,
            arguments.PositionalProject,
            Directory.GetCurrentDirectory()
        )

        if !Directory.Exists(projectDir) {
            return EmitError(useText, FixCommandKernels.GetProjectDirectoryNotFoundMessage(projectDir), projectDir)
        }

        try {
            // `*.tests.nl` is N# source like any other: `nlc test` compiles it and reports its
            // diagnostics (an unused import is NL010 there too), so the fixes `nlc check` reports
            // for a test file are applied here instead of being left to hand edits.
            files := new List<string>()
            if fileArg != null {
                fullPath := FixCommandKernels.ResolveFilePath(projectDir, fileArg)
                if !File.Exists(fullPath) {
                    return EmitError(useText, FixCommandKernels.GetFileNotFoundMessage(fullPath), projectDir)
                }

                files.Add(fullPath)
            } else {
                config := ProjectFileParser.ParseFromDirectory(projectDir)
                if config == null {
                    defaultConfig := ProjectFileParser.CreateDefault(null)
                    sourceFiles := defaultConfig.GetSourceFiles(projectDir, true)
                    for sourceFile in sourceFiles {
                        files.Add(FixCommandKernels.GetSourceFilePath(sourceFile))
                    }
                } else {
                    sourceFiles := config.GetSourceFiles(projectDir, true)
                    for sourceFile in sourceFiles {
                        files.Add(FixCommandKernels.GetSourceFilePath(sourceFile))
                    }
                }
            }

            if files.Count == 0 {
                if useText {
                    Console.Error.WriteLine(FixCommandKernels.GetNoFilesFoundMessage())
                } else {
                    Console.Write(FixCommandKernels.ResultJson(
                        projectDir,
                        dryRun,
                        includeReviewNeeded,
                        new List<FixEntry>(),
                        new List<FixEntry>(),
                        0
                    ))
                }

                return 0
            }

            allResults := new List<FixEntry>()
            allApplied := new List<FixEntry>()
            pendingWrites := new List<FixPendingWrite>()
            filesModified := 0

            // THE PROJECT IS ANALYSED ONCE, BEFORE ANY FILE IS FIXED, AND TWO RULES DEPEND ON IT.
            // NL010 ("this import is not used") and NL002 ("this name has no import") are answered by
            // what a file BOUND, so a unit that was only parsed carries no answer for either — and
            // those two are exactly the fixes that delete and add import lines. Loading the project
            // here costs what `nlc check` costs and makes `nlc fix` offer the same set `nlc check`
            // reports, rather than a strictly smaller one.
            analyzedSnapshot := AnalyzedSnapshotFor(projectDir)

            for filePath in files {
                source := File.ReadAllText(filePath)
                fixes := FixApplicator.GetFixesForFile(filePath, source, AnalyzedUnitFor(analyzedSnapshot, filePath), CompilerErrorsFor(analyzedSnapshot))
                if fixes.Count == 0 {
                    continue
                }

                relativeFile := FixCommandKernels.GetRelativeFile(projectDir, filePath)
                safeActions := FixCommandKernels.FilterBySafety(fixes, includeReviewNeeded)

                for fix in fixes {
                    allResults.Add(FixCommandKernels.ToFixEntry(relativeFile, fix))
                }

                fileApplied := new List<FixEntry>(safeActions.Count)
                for fix in safeActions {
                    fileApplied.Add(FixCommandKernels.ToFixEntry(relativeFile, fix))
                }
                allApplied.AddRange(fileApplied)

                if fileApplied.Count > 0 {
                    allEdits := new List<TextEdit>()
                    for fix in safeActions {
                        for edit in fix.Edits {
                            allEdits.Add(edit)
                        }
                    }

                    FixApplicatorCore.ValidateAndSortEdits(source, allEdits)
                    if dryRun {
                        filesModified = filesModified + 1
                    } else {
                        fixedSource := FixApplicatorCore.ApplyEdits(source, allEdits)
                        if fixedSource != source {
                            pendingWrites.Add(new FixPendingWrite(filePath, fixedSource))
                            filesModified = filesModified + 1
                        }
                    }
                }
            }

            if !dryRun {
                for pending in pendingWrites {
                    WriteAllTextAtomic(pending.File, pending.FixedSource)
                }
            }

            if useText {
                writer := Console.Error
                writer.Write(FixCommandKernels.ResultText(
                    allResults,
                    allApplied,
                    filesModified,
                    dryRun,
                    includeReviewNeeded
                ))
            } else {
                Console.Write(FixCommandKernels.ResultJson(
                    projectDir,
                    dryRun,
                    includeReviewNeeded,
                    allResults,
                    allApplied,
                    filesModified
                ))
            }

            return FixCommandKernels.GetExitCode(dryRun, filesModified)
        } catch ex: Exception {
            if CompilerFault.IsFatal(ex) {
                throw
            }
            return EmitError(useText, FixCommandKernels.GetFailedMessage(CompilerFault.CommandFailureText(ex)), projectDir)
        }
    }

    // Every file of the project, analysed, keyed by full path. A project that cannot be loaded at all
    // answers with nothing, and the two import rules are then silent for every file — the same answer
    // a unit with no binding facts already gives, rather than a guess.
    private static func AnalyzedSnapshotFor(projectDir: string): ProjectSnapshot? {
        try {
            projectConfig := ProjectFileParser.ParseFromDirectory(projectDir)
            if projectConfig != null {
                CompilationReferenceResolver.AddResolvedDllReferences(projectDir, projectConfig, new ReferenceResolutionOptions("Debug", true, true, true, false))
            }

            service := new CodeIntelligenceService()
            snapshot := service.LoadProjectIncludingTests(projectDir, projectConfig, null)
            return snapshot
        } catch {
            return null
        }
    }

    private static func AnalyzedUnitFor(snapshot: ProjectSnapshot?, filePath: string): CompilationUnit? {
        projectSnapshot := snapshot
        if projectSnapshot == null {
            return null
        }

        table := projectSnapshot.CompilationUnits
        if table == null {
            return null
        }

        return LookupAnalyzedUnit(table, filePath)
    }

    private static func CompilerErrorsFor(snapshot: ProjectSnapshot?): IReadOnlyList<CompilerError>? {
        projectSnapshot := snapshot
        if projectSnapshot == null {
            return null
        }

        return projectSnapshot.AllErrors
    }

    private static func LookupAnalyzedUnit(units: IReadOnlyDictionary<string, CompilationUnit>, filePath: string): CompilationUnit? {
        let found: CompilationUnit? = null
        if units.TryGetValue(Path.GetFullPath(filePath), out found) {
            return found
        }

        return null
    }

    private static func EmitError(useText: bool, message: string, projectRoot: string?): int {
        if useText {
            Console.Error.WriteLine(message)
        } else {
            Console.Write(OutputFormatter.ErrorToJson("fix", message, projectRoot, null, null))
        }

        return 1
    }

    private static func WriteAllTextAtomic(path: string, contents: string) {
        tempPath := FixCommandKernels.GetAtomicTempPath(
            path,
            Directory.GetCurrentDirectory(),
            Guid.NewGuid().ToString("N")
        )

        try {
            File.WriteAllText(tempPath, contents)
            if !OperatingSystem.IsWindows() && File.Exists(path) {
                File.SetUnixFileMode(tempPath, File.GetUnixFileMode(path))
            }

            File.Move(tempPath, path, true)
        } finally {
            if File.Exists(tempPath) {
                File.Delete(tempPath)
            }
        }
    }
}

internal class FixPendingWrite {
    File: string
    FixedSource: string

    constructor(fileValue: string, fixedSource: string) {
        File = fileValue
        FixedSource = fixedSource
    }
}
