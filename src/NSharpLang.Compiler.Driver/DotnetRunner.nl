namespace NSharpLang.Cli

import System
import System.Diagnostics
import System.IO
import NSharpLang.Compiler

class DotnetRunResult {
    ExitCode: int
    Stdout: string
    Stderr: string

    constructor(exitCode: int, stdout: string, stderr: string) {
        ExitCode = exitCode
        Stdout = stdout
        Stderr = stderr
    }
}

class DotnetRunner {
    static DefaultTimeout: TimeSpan => TimeSpan.FromMinutes(5)

    static func Run(arguments: string, workingDirectory: string? = null, captureOutput: bool = true, timeout: TimeSpan? = null): DotnetRunResult {
        return RunProcessCore("dotnet", arguments, workingDirectory, captureOutput, timeout)
    }

    static func RunArguments(arguments: string[], workingDirectory: string? = null, captureOutput: bool = true, timeout: TimeSpan? = null): DotnetRunResult {
        return RunProcessArgumentsCore("dotnet", arguments, workingDirectory, captureOutput, timeout)
    }

    // A program that inherits the console runs where the console IS: when a workspace server is
    // executing this command, the client process owns the user's terminal, so the client starts it.
    static func RunPassthrough(arguments: string[], workingDirectory: string? = null): int {
        remoteExitCode := 0
        if CliInvocationContext.TryLaunchPassthrough(arguments, workingDirectory, out remoteExitCode) {
            return remoteExitCode
        }

        psi := BuildPsiWithArguments("dotnet", arguments, workingDirectory)
        psi.RedirectStandardOutput = false
        psi.RedirectStandardError = false
        psi.UseShellExecute = false

        process := new Process { StartInfo: psi }
        process.Start()
        CompilerWorkCounters.Shared.CountProcessSpawned()
        process.WaitForExit()
        exitCode := process.ExitCode
        process.Dispose()
        return exitCode
    }

    // THE SHAPE THAT INHERITS THIS PROCESS'S DIRECTORY AND TAKES THE DEFAULT TIMEOUT, DECLARED AT ITS
    // OWN ARITY. An N#-emitted assembly writes no nullability metadata and a defaulted parameter
    // cannot be omitted at a call site yet, so a CALLER IN ANOTHER ASSEMBLY cannot reach the four-
    // parameter declaration below at all — neither by omitting the tail nor by passing `null` for it.
    // The two-argument call every such caller wants is therefore a declaration rather than a default.
    static func RunProcess(fileName: string, arguments: string): DotnetRunResult {
        return RunProcessCore(fileName, arguments, null, true, null)
    }

    static func RunProcess(fileName: string, arguments: string, workingDirectory: string? = null, timeout: TimeSpan? = null): DotnetRunResult {
        return RunProcessCore(fileName, arguments, workingDirectory, true, timeout)
    }

    static func RunProcessArguments(fileName: string, arguments: string[]): DotnetRunResult {
        return RunProcessArgumentsCore(fileName, arguments, null, true, null)
    }

    static func RunProcessArguments(fileName: string, arguments: string[], workingDirectory: string? = null, timeout: TimeSpan? = null): DotnetRunResult {
        return RunProcessArgumentsCore(fileName, arguments, workingDirectory, true, timeout)
    }

    static func RunProcessCore(fileName: string, arguments: string, workingDirectory: string?, captureOutput: bool, timeout: TimeSpan?): DotnetRunResult {
        psi := BuildPsi(fileName, arguments, workingDirectory)
        return RunProcessWithPsi(psi, fileName + " " + arguments, captureOutput, timeout)
    }

    static func RunProcessArgumentsCore(fileName: string, arguments: string[], workingDirectory: string?, captureOutput: bool, timeout: TimeSpan?): DotnetRunResult {
        psi := BuildPsiWithArguments(fileName, arguments, workingDirectory)
        return RunProcessWithPsi(psi, fileName + " " + string.Join(" ", arguments), captureOutput, timeout)
    }

    static func RunProcessWithPsi(psi: ProcessStartInfo, displayCommand: string, captureOutput: bool, timeout: TimeSpan?): DotnetRunResult {
        psi.RedirectStandardOutput = captureOutput
        psi.RedirectStandardError = captureOutput
        psi.UseShellExecute = false

        process := new Process { StartInfo: psi }
        process.Start()
        CompilerWorkCounters.Shared.CountProcessSpawned()

        if !captureOutput {
            process.WaitForExit()
            result := new DotnetRunResult(process.ExitCode, "", "")
            process.Dispose()
            return result
        }

        stdoutTask := process.StandardOutput.ReadToEndAsync()
        stderrTask := process.StandardError.ReadToEndAsync()

        effectiveTimeout := DotnetRunner.DefaultTimeout
        if timeout.HasValue {
            effectiveTimeout = timeout.Value
        }

        exited := process.WaitForExit((int)effectiveTimeout.TotalMilliseconds)
        if !exited {
            // A kill that fails (the process exited between the wait and the kill, or cannot be
            // signalled) rides on the timeout as its inner exception rather than replacing it.
            killFailure: Exception? = null
            try {
                process.Kill(true)
            } catch error: Exception {
                killFailure = error
            }

            process.Dispose()
            throw new TimeoutException($"Process '{displayCommand}' did not complete within {effectiveTimeout}.", killFailure)
        }

        process.WaitForExit()

        result := new DotnetRunResult(process.ExitCode, stdoutTask.Result, stderrTask.Result)
        process.Dispose()
        return result
    }

    // The argument vector goes to the OS as given (`ArgumentList`), so a program argument with a
    // quote, a trailing backslash, spaces or nothing at all arrives exactly as the user typed it.
    static func BuildPsiWithArguments(fileName: string, arguments: string[], workingDirectory: string?): ProcessStartInfo {
        psi := BuildPsi(fileName, "", workingDirectory)
        for argument in arguments {
            psi.ArgumentList.Add(argument)
        }

        return psi
    }

    static func BuildPsi(fileName: string, arguments: string, workingDirectory: string?): ProcessStartInfo {
        psi := new ProcessStartInfo { FileName: fileName, Arguments: arguments }

        if workingDirectory != null {
            psi.WorkingDirectory = Path.GetFullPath(workingDirectory ?? "")
        }

        return psi
    }
}
