namespace NSharpLang.Cli

import System
import System.Collections.Generic
import System.Diagnostics
import System.IO
import NSharpLang.Cli.Daemon
import NSharpLang.Compiler

// `nlc test`, WHOLE: option parsing through the kernels, the preflight refusals, the incremental
// build, the choice of runner, and the two output shapes.
//
// Every sentence, every JSON byte, every exit code and every filter rule is decided by
// `TestCommandKernels` in Compiler.Core. This owner is the ORDER those decisions are made in, plus
// the two things only a host can do: build the project and run the emitted assembly.
//
// This assembly exists so that xunit stays BELOW the CLI. `Compiler.dll` is loaded by the MSBuild
// task host inside every `dotnet build` of every N# project, is published with the LanguageServer
// and sits in the browser-wasm trim graph; a test framework must not travel there. Only
// `src/NSharpLang.Cli` references this project.
static class TestCommandHost {
    static func TestCommand(args: string[]): int {
        testOptions := TestCommandKernels.GetOptionSummary(args)
        if testOptions.ShowHelp {
            Console.WriteLine(TestCommandKernels.GetHelpText())
            return 0
        }

        projectRoot := CommandOutputKernels.GetProjectRoot(testOptions.ProjectOption, Directory.GetCurrentDirectory())
        outputMode := CommandOutputKernels.GetOutputMode(testOptions.JsonOutput)

        // Parse timeout to milliseconds
        timeoutMs: int? = null
        if testOptions.Timeout != null {
            timeoutMs = TestCommandKernels.GetDurationMilliseconds(testOptions.Timeout)
            if timeoutMs == null {
                message := TestCommandKernels.GetInvalidTimeoutMessage(testOptions.Timeout)
                if outputMode == 1 {
                    OutputNativeTestJson(projectRoot, false, new NativeTestResult[](0), NativeTestSummary.EmptyFailure, message)
                    return 1
                }

                return CliError.Report(message)
            }
        }

        stopwatch := Stopwatch.StartNew()
        try {
            if outputMode == 2 {
                Console.WriteLine(TestCommandKernels.GetProjectStartMessage(projectRoot))
            }

            if testOptions.CollectCoverage || testOptions.CoverageReport {
                message := TestCommandKernels.GetCoverageUnsupportedMessage()
                if outputMode == 1 {
                    OutputNativeTestJson(projectRoot, false, new NativeTestResult[](0), NativeTestSummary.EmptyFailure, message)
                    return 1
                }

                return CliError.Report(message)
            }

            // Find all .tests.nl files
            testFiles := Directory.GetFiles(projectRoot, "*.tests.nl", SearchOption.AllDirectories)

            if testFiles.Length == 0 {
                if outputMode == 1 {
                    OutputNativeTestJson(projectRoot, true, new NativeTestResult[](0), new NativeTestSummary(true, 0, 0, 0, 0), null)
                    return 0
                }
                Console.WriteLine(TestCommandKernels.GetNoTestFilesMessage())
                return 0
            }

            if outputMode == 2 {
                Console.WriteLine(TestCommandKernels.GetFoundTestFilesMessage(testFiles.Length))
            }

            projectConfig := ProjectFileParser.ParseFromDirectory(projectRoot)
            CompilationBackendSelectionKernels.Validate(testOptions.BackendOption, projectConfig)

            return TestWithIlBackend(
                projectRoot,
                projectConfig,
                testOptions.Filter,
                testOptions.Verbose,
                outputMode,
                timeoutMs,
                testOptions.NoCache,
                testOptions.CollectCoverage,
                testOptions.CoverageReport,
                testOptions.Timings,
                stopwatch
            )
        } catch commandError: Exception {
            // The command's catch-all, as every other command's: a fatal exception goes on to the
            // process boundary, and anything else is this command's ordinary failure, with the
            // exception's whole report under NSHARP_STACK_TRACE=1 (`CompilerFault.CommandFailureText`).
            if CompilerFault.IsFatal(commandError) {
                throw
            }
            if outputMode == 2 {
                Console.WriteLine(TestCommandKernels.GetFailedElapsedMessage(ProgramCommandKernels.FormatElapsedMilliseconds(stopwatch.ElapsedMilliseconds)))
            }
            if outputMode == 1 {
                Console.WriteLine(TestCommandKernels.TestFailureJson(projectRoot, commandError))
                return 1
            }
            return CliError.Report(TestCommandKernels.GetFailedMessage(CompilerFault.CommandFailureText(commandError)))
        }
    }

    static func TestWithIlBackend(
        projectRoot: string,
        projectConfig: ProjectConfig?,
        filter: string?,
        verbose: bool,
        outputMode: int,
        timeoutMs: int?,
        noCache: bool,
        collectCoverage: bool,
        coverageReport: bool,
        timings: bool,
        stopwatch: Stopwatch
    ): int {
        projectYmlPath := TestCommandKernels.GetProjectYmlPath(projectRoot)
        if !File.Exists(projectYmlPath) {
            missingProjectMessage := TestCommandKernels.GetMissingProjectFileMessage()
            if TestCommandKernels.IsJsonOutputMode(outputMode) {
                OutputNativeTestJson(projectRoot, false, new NativeTestResult[](0), NativeTestSummary.EmptyFailure, missingProjectMessage)
                return TestCommandKernels.GetExitCode(false)
            }

            return CliError.Report(missingProjectMessage)
        }

        if collectCoverage || coverageReport {
            coverageMessage := TestCommandKernels.GetCoverageUnsupportedMessage()
            if TestCommandKernels.IsJsonOutputMode(outputMode) {
                OutputNativeTestJson(projectRoot, false, new NativeTestResult[](0), NativeTestSummary.EmptyFailure, coverageMessage)
                return TestCommandKernels.GetExitCode(false)
            }

            return CliError.Report(coverageMessage)
        }

        resolvedConfig := projectConfig ?? ProjectFileParser.Parse(projectYmlPath)
        testOutputDir := TestCommandKernels.GetTestOutputDirectory(projectRoot, resolvedConfig.TargetFramework)

        // `--no-cache` IS the whole cache story: deleting the test output directory is what stops
        // the incremental IL build from reusing it.
        if noCache && Directory.Exists(testOutputDir) {
            Directory.Delete(testOutputDir, true)
        }

        try {
            buildStarted := stopwatch.ElapsedMilliseconds
            // The build's diagnostics go to stderr as text either way; JSON output carries them too.
            buildErrors := new List<CompilerError>()
            outputPath := CliIlBackend.BuildProjectWithIlBackendForCommand(
                projectRoot,
                resolvedConfig,
                TestCommandKernels.GetTestBuildConfiguration(),
                testOutputDir,
                true,
                verbose,
                false,
                buildErrors
            )
            buildMilliseconds := stopwatch.ElapsedMilliseconds - buildStarted

            if outputPath == null {
                buildFailedMessage := TestCommandKernels.GetBuildFailedMessage()
                buildFailedTimings := RequestedTimings(timings, buildMilliseconds, 0, stopwatch)
                if TestCommandKernels.IsJsonOutputMode(outputMode) {
                    Console.WriteLine(TestCommandKernels.NativeTestJson(projectRoot, false, new NativeTestResult[](0), buildFailedMessage, NativeTestSummary.EmptyFailure, buildFailedTimings, buildErrors))
                    return TestCommandKernels.GetExitCode(false)
                }

                ReportTimings(buildFailedTimings)
                return CliError.Report(buildFailedMessage)
            }

            // The build referenced these framework directories; the run has to bind against them too.
            frameworkDirectories := CompilationReferenceResolver.ResolveFrameworkReferenceDirectories(projectRoot, resolvedConfig)
            runStarted := stopwatch.ElapsedMilliseconds
            testRun := RunSelectedRunner(resolvedConfig, outputPath, frameworkDirectories, filter, verbose, outputMode, timeoutMs)
            summary := TestCommandKernels.SummarizeNativeTestRun(testRun)
            runTimings := RequestedTimings(timings, buildMilliseconds, stopwatch.ElapsedMilliseconds - runStarted, stopwatch)

            if TestCommandKernels.IsJsonOutputMode(outputMode) {
                OutputNativeTestJson(projectRoot, summary.Ok, testRun.Results, summary, null, runTimings)
            } else {
                failureReport := TestCommandKernels.GetFailureReport(testRun.Results)
                if failureReport != null {
                    Console.WriteLine(failureReport)
                }

                Console.WriteLine(TestCommandKernels.GetSummaryMessage(summary.Passed, summary.Failed, summary.Skipped, summary.Total))
                Console.WriteLine(TestCommandKernels.GetCompletedElapsedMessage(ProgramCommandKernels.FormatElapsedMilliseconds(stopwatch.ElapsedMilliseconds)))
                ReportTimings(runTimings)
            }

            return TestCommandKernels.GetExitCode(summary.Ok)
        } catch runError: Exception {
            if CompilerFault.IsFatal(runError) {
                throw
            }
            if TestCommandKernels.IsTextOutputMode(outputMode) {
                Console.WriteLine(TestCommandKernels.GetFailedElapsedMessage(ProgramCommandKernels.FormatElapsedMilliseconds(stopwatch.ElapsedMilliseconds)))
            }

            if TestCommandKernels.IsJsonOutputMode(outputMode) {
                Console.WriteLine(TestCommandKernels.TestFailureJson(projectRoot, runError))
                return TestCommandKernels.GetExitCode(false)
            }

            return CliError.Report(TestCommandKernels.GetFailedMessage(CompilerFault.CommandFailureText(runError)))
        }
    }

    // WHERE THE TESTS RUN. In the user's own `nlc test` process they run right here. When the
    // workspace server is running this command they run in an isolated test worker instead
    // (`TestWorkerHost`), so a test that kills or poisons its process takes nothing shared with it.
    static func RunSelectedRunner(
        projectConfig: ProjectConfig,
        outputPath: string,
        frameworkDirectories: IReadOnlyList<string>,
        filter: string?,
        verbose: bool,
        outputMode: int,
        timeoutMs: int?
    ): NativeTestRun {
        if CliInvocationContext.IsRemoteInvocation() {
            return TestWorkerHost.RunIsolated(projectConfig.TestFramework, outputPath, frameworkDirectories, filter, verbose, outputMode, timeoutMs)
        }

        return RunRunnerInProcess(projectConfig.TestFramework, outputPath, frameworkDirectories, filter, verbose, outputMode, timeoutMs)
    }

    // WHICH RUNNER, AND WHOSE STDOUT. In JSON mode the document has to be alone on stdout, so the
    // run itself writes to stderr and the original writer is restored BEFORE the envelope is
    // printed — a test's own `print` goes to stderr, the envelope goes to stdout, and a throwing
    // run still restores.
    //
    // WHAT THE TESTS SEE. For the length of the run `NLC_DAEMON_CHILD` is set, so an `nlc` the tests
    // start runs in-process: it never starts a workspace server that would outlive the test, and never
    // queues behind the very request that is running it. The marker is set on BOTH routes, so a test
    // observes the same environment whichever process runs it.
    static func RunRunnerInProcess(
        testFramework: string?,
        outputPath: string,
        frameworkDirectories: IReadOnlyList<string>,
        filter: string?,
        verbose: bool,
        outputMode: int,
        timeoutMs: int?
    ): NativeTestRun {
        stdout := Console.Out
        if TestCommandKernels.IsJsonOutputMode(outputMode) {
            Console.SetOut(Console.Error)
        }

        markerName := DaemonExecKernels.GetDaemonChildEnvironmentVariable()
        previousMarker := Environment.GetEnvironmentVariable(markerName)
        Environment.SetEnvironmentVariable(markerName, "1")
        // A test output that hosts applications in-process (`WebApplicationFactory`) is run as `dotnet
        // test` runs it: from its own directory, and with `AppContext.BaseDirectory` pointing there,
        // which is where the factory looks for `<app>.deps.json` and `MvcTestingAppManifest.json`.
        // BOTH ARE PROCESS-GLOBAL. That is safe because a process runs one test project at a time:
        // `nlc test` is one project per process and the workspace server runs each request in its own
        // test worker (`TestWorkerHost`), so nothing reads either value concurrently.
        outputDirectory := Path.GetDirectoryName(outputPath) ?? ""
        hostsApplications := TestCommandKernels.HostsApplications(outputDirectory)
        previousDirectory := Directory.GetCurrentDirectory()
        previousBaseDirectory := AppContext.GetData("APP_CONTEXT_BASE_DIRECTORY")
        try {
            if hostsApplications {
                Directory.SetCurrentDirectory(outputDirectory)
                AppContext.SetData("APP_CONTEXT_BASE_DIRECTORY", outputDirectory + Path.DirectorySeparatorChar.ToString())
            }

            if TestCommandKernels.ShouldRunNUnit(testFramework) {
                return ReflectionTestRunner.Run(outputPath, frameworkDirectories, filter, verbose, timeoutMs)
            }

            return XunitTestRunner.Run(outputPath, frameworkDirectories, filter, verbose, timeoutMs)
        } finally {
            if hostsApplications {
                AppContext.SetData("APP_CONTEXT_BASE_DIRECTORY", previousBaseDirectory)
                Directory.SetCurrentDirectory(previousDirectory)
            }
            Environment.SetEnvironmentVariable(markerName, previousMarker)
            Console.SetOut(stdout)
        }
    }

    // The N# outcome summary is REQUIRED, and the SIGNATURE is what requires it — not a sentence.
    static func OutputNativeTestJson(
        projectRoot: string,
        ok: bool,
        testResults: IReadOnlyList<NativeTestResult>,
        summary: NativeTestSummary,
        errorMessage: string?
    ) {
        OutputNativeTestJson(projectRoot, ok, testResults, summary, errorMessage, null)
    }

    static func OutputNativeTestJson(
        projectRoot: string,
        ok: bool,
        testResults: IReadOnlyList<NativeTestResult>,
        summary: NativeTestSummary,
        errorMessage: string?,
        timings: NativeTestTimings?
    ) {
        Console.WriteLine(TestCommandKernels.NativeTestJson(projectRoot, ok, testResults, errorMessage, summary, timings))
    }

    // `--timings` is the only thing that makes these exist, so a run that did not ask pays nothing
    // and prints nothing new.
    static func RequestedTimings(requested: bool, buildMilliseconds: long, runMilliseconds: long, stopwatch: Stopwatch): NativeTestTimings? {
        if !requested {
            return null
        }

        return new NativeTestTimings(buildMilliseconds, runMilliseconds, stopwatch.ElapsedMilliseconds)
    }

    // Text mode puts the block on STDERR, exactly where `nlc build --timings` puts its own, so the
    // run's stdout reads the same with or without the flag.
    static func ReportTimings(timings: NativeTestTimings?) {
        if timings == null {
            return
        }

        Console.Error.WriteLine(TestCommandKernels.GetTimingsMessage(
            ProgramCommandKernels.FormatElapsedMilliseconds(timings.BuildMilliseconds),
            ProgramCommandKernels.FormatElapsedMilliseconds(timings.RunMilliseconds),
            ProgramCommandKernels.FormatElapsedMilliseconds(timings.TotalMilliseconds)
        ))
    }
}
