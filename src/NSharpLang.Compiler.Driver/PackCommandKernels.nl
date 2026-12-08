namespace NSharpLang.Cli.Commands

import System.Collections.Generic
import System.IO
import System.Text
import System.Text.Json
import NSharpLang.Compiler

class PackOptionSummary {
    projectOptionValue: string?
    outputDirValue: string?
    versionOverrideValue: string?
    configurationValue: string
    includeSymbolsValue: bool
    jsonOutputValue: bool
    showHelpValue: bool

    ProjectOption: string? => projectOptionValue
    OutputDir: string? => outputDirValue
    VersionOverride: string? => versionOverrideValue
    Configuration: string => configurationValue
    IncludeSymbols: bool => includeSymbolsValue
    JsonOutput: bool => jsonOutputValue
    ShowHelp: bool => showHelpValue

    constructor(projectOption: string?, outputDir: string?, versionOverride: string?, configuration: string, includeSymbols: bool, jsonOutput: bool, showHelp: bool) {
        projectOptionValue = projectOption
        outputDirValue = outputDir
        versionOverrideValue = versionOverride
        configurationValue = configuration
        includeSymbolsValue = includeSymbols
        jsonOutputValue = jsonOutput
        showHelpValue = showHelp
    }
}

class PackTagsSummary {
    Text: string
    Count: int

    constructor(text: string, count: int) {
        Text = text
        Count = count
    }
}

class PackCommandKernels {
    static func GetOptionSummary(args: string[]): PackOptionSummary {
        projectOption: string? = null
        versionOverride: string? = null
        outputLong: string? = null
        outputShort: string? = null
        configurationLong: string? = null
        configurationShort: string? = null
        includeSymbols := false
        jsonOutput := false
        showHelp := false

        i := 0
        while i < args.Length {
            arg := args[i]
            if i == 0 && arg == "help" {
                showHelp = true
            }

            valueIndex := i + 1
            hasValue := valueIndex < args.Length

            if arg == "--project" {
                if projectOption == null && hasValue {
                    projectOption = args[valueIndex]
                }
            } else if arg == "--output" {
                if outputLong == null && hasValue {
                    outputLong = args[valueIndex]
                }
            } else if arg == "-o" {
                if outputShort == null && hasValue {
                    outputShort = args[valueIndex]
                }
            } else if arg == "--version" {
                if versionOverride == null && hasValue {
                    versionOverride = args[valueIndex]
                }
            } else if arg == "--configuration" {
                if configurationLong == null && hasValue {
                    configurationLong = args[valueIndex]
                }
            } else if arg == "-c" {
                if configurationShort == null && hasValue {
                    configurationShort = args[valueIndex]
                }
            } else if arg == "--include-symbols" {
                includeSymbols = true
            } else if arg == "--json" {
                jsonOutput = true
            } else if arg == "--help" {
                showHelp = true
            } else if arg == "-h" {
                showHelp = true
            }

            i = i + 1
        }

        outputDir := outputShort
        if outputLong != null {
            outputDir = outputLong
        }

        configuration := configurationShort
        if configurationLong != null {
            configuration = configurationLong
        }

        return new PackOptionSummary(projectOption, outputDir, versionOverride, configuration ?? "Release", includeSymbols, jsonOutput, showHelp)
    }

    static func GetProjectYmlPath(projectRoot: string): string {
        return Path.Combine(projectRoot, "project.yml")
    }

    static func GetEffectiveVersionSource(versionOverride: string?, projectVersion: string?): int {
        if versionOverride != null {
            if (versionOverride ?? "").Trim().Length == 0 {
                return 0
            }

            return 1
        }

        if (projectVersion ?? "").Trim().Length == 0 {
            return 0
        }

        return 2
    }

    static func GetEffectiveVersion(versionOverride: string?, projectVersion: string?): string? {
        source := GetEffectiveVersionSource(versionOverride, projectVersion)
        if source == 1 {
            return versionOverride
        }

        if source == 2 {
            return projectVersion
        }

        return null
    }

    static func GetBuildOutputDirectory(projectRoot: string, configuration: string, targetFramework: string): string {
        return Path.Combine(Path.Combine(Path.Combine(projectRoot, "bin"), configuration), targetFramework)
    }

    static func GetPackageOutputDirectory(projectRoot: string, configuration: string, outputDir: string?): string {
        if outputDir == null || string.IsNullOrEmpty(outputDir) {
            return Path.Combine(Path.Combine(projectRoot, "bin"), configuration)
        }

        return Path.GetFullPath(outputDir)
    }

    static func GetPackagePath(packageOutputDir: string, projectName: string, version: string): string {
        return Path.Combine(packageOutputDir, projectName + "." + version + ".nupkg")
    }

    static func GetSymbolsPackagePath(packageOutputDir: string, projectName: string, version: string): string {
        return Path.Combine(packageOutputDir, projectName + "." + version + ".snupkg")
    }

    static func GetNuspecEntryName(projectName: string): string {
        return projectName + ".nuspec"
    }

    static func GetPackageAssemblyEntryPath(targetFramework: string, assemblyPath: string): string {
        return "lib/" + targetFramework + "/" + (Path.GetFileName(assemblyPath) ?? "")
    }

    static func GetRuntimeConfigPath(assemblyPath: string): string? {
        return Path.ChangeExtension(assemblyPath, ".runtimeconfig.json")
    }

    static func GetRuntimeConfigEntryPath(targetFramework: string, runtimeConfigPath: string): string {
        return "lib/" + targetFramework + "/" + (Path.GetFileName(runtimeConfigPath) ?? "")
    }

    static func GetEffectivePackageId(packageId: string?, projectName: string): string {
        if HasText(packageId ?? "") {
            return (packageId ?? "").Trim()
        }

        return projectName
    }

    static func GetIconSourcePath(projectRoot: string, iconPath: string): string {
        return Path.GetFullPath(Path.Combine(projectRoot, iconPath))
    }

    static func GetIconPackageEntryName(iconPath: string): string {
        return SanitizeRootPackageEntryName(iconPath)
    }

    static func GetReadmeSourcePath(projectRoot: string, readmePath: string): string {
        return Path.GetFullPath(Path.Combine(projectRoot, readmePath))
    }

    static func GetReadmePackageEntryName(readmePath: string): string {
        return SanitizeRootPackageEntryName(readmePath)
    }

    static func SanitizeRootPackageEntryName(pathValue: string): string {
        normalized := pathValue.Replace('\\', '/')
        return Path.GetFileName(normalized) ?? ""
    }

    static func GetSymbolsPdbPath(assemblyPath: string): string? {
        return Path.ChangeExtension(assemblyPath, ".pdb")
    }

    static func GetSymbolsPdbEntryPath(pdbPath: string): string {
        return "lib/" + (Path.GetFileName(pdbPath) ?? "")
    }

    static func GetPackageTags(tags: IReadOnlyList<string>?): PackTagsSummary {
        if tags == null || tags.Count == 0 {
            return new PackTagsSummary("", 0)
        }

        builder := new StringBuilder()
        index := 0
        while index < tags.Count {
            if index > 0 {
                builder.Append(" ")
            }

            builder.Append(tags[index])
            index = index + 1
        }

        return new PackTagsSummary(builder.ToString(), tags.Count)
    }

    static func GetHelpText(): string {
        builder := new StringBuilder()
        CommandOutputKernels.AppendLine(builder, "N# Pack")
        CommandOutputKernels.AppendLine(builder, "")
        CommandOutputKernels.AppendLine(builder, "Usage: nlc pack [options]")
        CommandOutputKernels.AppendLine(builder, "")
        CommandOutputKernels.AppendLine(builder, "Generate a NuGet package from the current N# project.")
        CommandOutputKernels.AppendLine(builder, "")
        CommandOutputKernels.AppendLine(builder, "Reads package metadata from the 'package' section of project.yml and packs")
        CommandOutputKernels.AppendLine(builder, "the native nlc IL build output. The package section is optional but")
        CommandOutputKernels.AppendLine(builder, "recommended for library projects intended for distribution.")
        CommandOutputKernels.AppendLine(builder, "")
        CommandOutputKernels.AppendLine(builder, "project.yml example:")
        CommandOutputKernels.AppendLine(builder, "  name: MyLibrary")
        CommandOutputKernels.AppendLine(builder, "  version: 1.2.0")
        CommandOutputKernels.AppendLine(builder, "  outputType: library")
        CommandOutputKernels.AppendLine(builder, "  package:")
        CommandOutputKernels.AppendLine(builder, "    author: Your Name")
        CommandOutputKernels.AppendLine(builder, "    description: A concise description of your library")
        CommandOutputKernels.AppendLine(builder, "    license: MIT")
        CommandOutputKernels.AppendLine(builder, "    repository: https://github.com/you/MyLibrary")
        CommandOutputKernels.AppendLine(builder, "    tags:")
        CommandOutputKernels.AppendLine(builder, "      - dotnet")
        CommandOutputKernels.AppendLine(builder, "      - nsharp")
        CommandOutputKernels.AppendLine(builder, "")
        CommandOutputKernels.AppendLine(builder, "Options:")
        CommandOutputKernels.AppendLine(builder, "  --output <dir>          Output directory for the .nupkg file")
        CommandOutputKernels.AppendLine(builder, "  --version <ver>         Override the version from project.yml")
        CommandOutputKernels.AppendLine(builder, "  --configuration <cfg>   Build configuration (default: Release)")
        CommandOutputKernels.AppendLine(builder, "  --include-symbols       Also produce a .snupkg symbols package")
        CommandOutputKernels.AppendLine(builder, "  --project <dir>         Project root directory (default: current directory)")
        CommandOutputKernels.AppendLine(builder, "  --json                  Output structured JSON (schemaVersion 1 envelope)")
        CommandOutputKernels.AppendLine(builder, "  --help, -h              Show this help text")
        CommandOutputKernels.AppendLine(builder, "")
        CommandOutputKernels.AppendLine(builder, "Examples:")
        CommandOutputKernels.AppendLine(builder, "  nlc pack")
        CommandOutputKernels.AppendLine(builder, "  nlc pack --output ./artifacts")
        CommandOutputKernels.AppendLine(builder, "  nlc pack --version 2.0.0-beta.1")
        CommandOutputKernels.AppendLine(builder, "  nlc pack --include-symbols")
        CommandOutputKernels.AppendLine(builder, "  nlc pack --json")
        CommandOutputKernels.AppendLine(builder, "")
        CommandOutputKernels.AppendLine(builder, "Exit codes:")
        CommandOutputKernels.AppendLine(builder, "  0  Pack succeeded")
        builder.Append("  1  Pack failed")
        return builder.ToString()
    }

    static func GetMissingProjectFileJsonMessage(): string {
        return "No project.yml found. Run 'nlc new <name>' to create a project."
    }

    static func GetMissingProjectFileTextMessage(): string {
        return "No project.yml found in current directory." + ((char)10).ToString() + "Run 'nlc new <name>' to create a project."
    }

    static func GetParseFailedJsonMessage(message: string): string {
        return "Failed to parse project.yml: " + message
    }

    static func GetParseFailedTextMessage(message: string): string {
        return "Failed to parse project.yml: " + message
    }

    static func GetStartMessage(name: string, version: string?): string {
        versionText := "(no version)"
        if version != null {
            versionText = version ?? ""
        }

        return "Packing " + name + " " + versionText + "..."
    }

    static func GetMissingVersionJsonMessage(): string {
        return "Package version is required. Set version in project.yml or pass --version."
    }

    static func GetMissingVersionTextMessage(): string {
        return "Package version is required. Set version in project.yml or pass --version."
    }

    static func GetBuildFailedJsonMessage(): string {
        return "Pack build failed."
    }

    static func GetBuildFailedTextMessage(): string {
        return "Pack build failed."
    }

    static func GetSuccessMessage(): string {
        return "Pack successful!"
    }

    static func GetPackagePathLine(packagePath: string): string {
        return "  Package: " + packagePath
    }

    static func GetFailedJsonMessage(message: string): string {
        return "Pack failed: " + message
    }

    static func GetFailedTextMessage(message: string): string {
        return "Pack failed: " + message
    }

    static func SuccessJson(projectRoot: string, projectName: string, version: string, packagePath: string): string {
        envelope := new Dictionary<string, object>()
        envelope["schemaVersion"] = 1
        envelope["command"] = "pack"
        envelope["ok"] = true
        envelope["projectRoot"] = projectRoot
        envelope["name"] = projectName
        envelope["version"] = version
        envelope["packagePath"] = packagePath
        return JsonSerializer.Serialize(envelope, CommandOutputKernels.CreateWriteIndentedOptions())
    }

    static func ErrorJson(message: string): string {
        error := new Dictionary<string, object>()
        error["message"] = message

        envelope := new Dictionary<string, object>()
        envelope["schemaVersion"] = 1
        envelope["command"] = "pack"
        envelope["ok"] = false
        envelope["error"] = error
        return JsonSerializer.Serialize(envelope, CommandOutputKernels.CreateWriteIndentedOptions())
    }

    static func GetNuspecText(projectName: string, version: string, packageAuthor: string, packageDescription: string, packageTags: string, packageTagsCount: int, packageLicense: string, packageRepository: string, packageIcon: string): string {
        return GetNuspecText(projectName, version, packageAuthor, packageDescription, packageTags, packageTagsCount, packageLicense, packageRepository, packageIcon, "", "", null)
    }

    static func GetNuspecText(
        packageId: string,
        version: string,
        packageAuthor: string,
        packageDescription: string,
        packageTags: string,
        packageTagsCount: int,
        packageLicense: string,
        packageRepository: string,
        packageIcon: string,
        packageReadme: string,
        targetFramework: string,
        dependencies: IReadOnlyList<Reference>?
    ): string {
        authors := "NSharp"
        if HasText(packageAuthor) {
            authors = packageAuthor
        }

        description := packageId + " N# package"
        if HasText(packageDescription) {
            description = packageDescription
        }

        builder := new StringBuilder()
        AppendXmlDeclaration(builder)
        AppendPackageOpen(builder)
        CommandOutputKernels.AppendLine(builder, "  <metadata>")
        AppendElement(builder, "id", packageId)
        AppendElement(builder, "version", version)
        AppendElement(builder, "authors", authors)
        AppendElement(builder, "description", description)

        if packageTagsCount > 0 {
            AppendElement(builder, "tags", packageTags)
        }

        if HasText(packageLicense) {
            builder.Append("    <license type=")
            AppendQuoted(builder, "expression")
            builder.Append(">")
            builder.Append(CommandOutputKernels.XmlEscape(packageLicense))
            CommandOutputKernels.AppendLine(builder, "</license>")
        }

        if HasText(packageRepository) {
            builder.Append("    <repository type=")
            AppendQuoted(builder, "git")
            builder.Append(" url=")
            AppendQuoted(builder, CommandOutputKernels.XmlEscape(packageRepository))
            CommandOutputKernels.AppendLine(builder, " />")
        }

        sanitizedIcon := GetIconPackageEntryName(packageIcon)
        if HasText(sanitizedIcon) {
            AppendElement(builder, "icon", sanitizedIcon)
        }

        sanitizedReadme := GetReadmePackageEntryName(packageReadme)
        if HasText(sanitizedReadme) {
            AppendElement(builder, "readme", sanitizedReadme)
        }

        if HasText(targetFramework) {
            nugetDependencies := new List<Reference>()
            if dependencies != null {
                for dependency in dependencies {
                    if dependency.Type == ReferenceType.NuGet && HasText(dependency.Nuget ?? "") {
                        nugetDependencies.Add(dependency)
                    }
                }
            }

            CommandOutputKernels.AppendLine(builder, "    <dependencies>")
            if nugetDependencies.Count == 0 {
                builder.Append("      <group targetFramework=")
                AppendQuoted(builder, CommandOutputKernels.XmlEscape(targetFramework))
                CommandOutputKernels.AppendLine(builder, " />")
            } else {
                builder.Append("      <group targetFramework=")
                AppendQuoted(builder, CommandOutputKernels.XmlEscape(targetFramework))
                CommandOutputKernels.AppendLine(builder, ">")
                for nugetDep in nugetDependencies {
                    builder.Append("        <dependency id=")
                    AppendQuoted(builder, CommandOutputKernels.XmlEscape(nugetDep.Nuget ?? ""))
                    builder.Append(" version=")
                    AppendQuoted(builder, CommandOutputKernels.XmlEscape(nugetDep.Version ?? ""))
                    CommandOutputKernels.AppendLine(builder, " />")
                }
                CommandOutputKernels.AppendLine(builder, "      </group>")
            }
            CommandOutputKernels.AppendLine(builder, "    </dependencies>")
        }

        CommandOutputKernels.AppendLine(builder, "  </metadata>")
        CommandOutputKernels.AppendLine(builder, "</package>")
        return builder.ToString()
    }

    static func GetSymbolsNuspecText(projectName: string, version: string): string {
        builder := new StringBuilder()
        AppendXmlDeclaration(builder)
        AppendPackageOpen(builder)
        CommandOutputKernels.AppendLine(builder, "  <metadata>")
        AppendElement(builder, "id", projectName)
        AppendElement(builder, "version", version)
        AppendElement(builder, "authors", "NSharp")
        AppendElement(builder, "description", "Symbols for " + projectName + ".")
        CommandOutputKernels.AppendLine(builder, "  </metadata>")
        CommandOutputKernels.AppendLine(builder, "</package>")
        return builder.ToString()
    }

    static func AppendXmlDeclaration(builder: StringBuilder) {
        builder.Append("<?xml version=")
        AppendQuoted(builder, "1.0")
        builder.Append(" encoding=")
        AppendQuoted(builder, "utf-8")
        CommandOutputKernels.AppendLine(builder, "?>")
    }

    static func AppendPackageOpen(builder: StringBuilder) {
        builder.Append("<package xmlns=")
        AppendQuoted(builder, "http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd")
        CommandOutputKernels.AppendLine(builder, ">")
    }

    static func AppendElement(builder: StringBuilder, name: string, value: string) {
        builder.Append("    <")
        builder.Append(name)
        builder.Append(">")
        builder.Append(CommandOutputKernels.XmlEscape(value))
        builder.Append("</")
        builder.Append(name)
        CommandOutputKernels.AppendLine(builder, ">")
    }

    static func AppendQuoted(builder: StringBuilder, value: string) {
        builder.Append('"')
        builder.Append(value)
        builder.Append('"')
    }

    static func HasText(value: string): bool {
        return value.Trim().Length > 0
    }
}
