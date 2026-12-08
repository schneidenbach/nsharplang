namespace NSharpLang.AnalyzerReferencedMembers.Tests

import System
import System.IO

// A SOURCE CLASS IMPLEMENTING A REFERENCED C# INTERFACE NEED NOT IMPLEMENT ITS DEFAULT MEMBERS (#356).
// Only an ABSTRACT slot demands an implementation; a default method, a default property and a
// non-abstract static member carry their own bodies. A member the class DOES declare still overrides
// the default, and a default inherited through a derived interface runs too.
func RmdRunDefaultInterfaceMembers(): RmdRun {
    directory := Path.Combine(Path.GetTempPath(), "nsharp-default-interface-members-" + Guid.NewGuid().ToString("N"))
    libraryDirectory := Path.Combine(directory, "cslib")
    libraryOutput := Path.Combine(libraryDirectory, "bin")
    appDirectory := Path.Combine(directory, "app")
    Directory.CreateDirectory(libraryDirectory)
    Directory.CreateDirectory(appDirectory)
    try {
        libraryProject := "<Project Sdk=\"Microsoft.NET.Sdk\">\n  <PropertyGroup>\n    <TargetFramework>net10.0</TargetFramework>\n    <Nullable>enable</Nullable>\n    <AssemblyName>DimLib</AssemblyName>\n  </PropertyGroup>\n</Project>\n"
        librarySource := "namespace DimLib;\n\npublic interface IDef {\n    string Name { get; }\n    string Hi() => \"Hi \" + Name;\n    string Shout => Name.ToUpperInvariant();\n    int Twice(int x) => x * 2;\n    static string Describe(IDef d) => \"static \" + d.Name;\n}\n\npublic interface IDerivedDef : IDef {\n    string Bye() => \"Bye \" + Name;\n}\n\npublic static class Callers {\n    public static string CallHi(IDef d) => d.Hi();\n}\n"
        libraryProjectPath := Path.Combine(libraryDirectory, "DimLib.csproj")
        File.WriteAllText(libraryProjectPath, libraryProject)
        File.WriteAllText(Path.Combine(libraryDirectory, "Lib.cs"), librarySource)
        libraryBuild := RmdRunDotnet("build \"" + libraryProjectPath + "\" --output \"" + libraryOutput + "\" --disable-build-servers -nr:false -v q", directory)
        if libraryBuild.ExitCode != 0 {
            return libraryBuild
        }

        appProject := "name: DimApp\nversion: 1.0.0\nbackend: il\noutputType: exe\nentry: Program.nl\ntargetFramework: net10.0\ndependencies:\n  - dll: ../cslib/bin/DimLib.dll\n"
        appSource := "import DimLib\n\nclass Plain: IDef {\n    Name: string => \"dn\"\n    func Describe(d: IDef): string => \"instance \" + d.Name\n}\n\nclass Overrider: IDef {\n    Name: string => \"ov\"\n\n    func Hi(): string {\n        return \"custom \" + Name\n    }\n}\n\nclass Derived: IDerivedDef {\n    Name: string => \"dv\"\n}\n\nfunc main() {\n    concrete := new Plain()\n    plain: IDef = concrete\n    print concrete.Describe(plain)\n    print plain.Hi() + \"|\" + plain.Shout + \"|\" + plain.Twice(21).ToString() + \"|\" + Callers.CallHi(plain)\n    overrider: IDef = new Overrider()\n    print overrider.Hi() + \"|\" + Callers.CallHi(overrider)\n    derived: IDerivedDef = new Derived()\n    print derived.Bye() + \"|\" + derived.Hi()\n}\n"
        File.WriteAllText(Path.Combine(appDirectory, "project.yml"), appProject)
        File.WriteAllText(Path.Combine(appDirectory, "Program.nl"), appSource)
        return RmdRunCli("run", appDirectory)
    } finally {
        Directory.Delete(directory, true)
    }
}

test "a source class runs a referenced interface's default members it does not declare" {
    run := RmdRunDefaultInterfaceMembers()
    assert run.ExitCode == 0, run.Stdout + run.Stderr
    output := run.Stdout.Replace("\r\n", "\n")
    assert output.Contains("instance dn\n", StringComparison.Ordinal), output
    assert output.Contains("Hi dn|DN|42|Hi dn\n", StringComparison.Ordinal), output
    assert output.Contains("custom ov|custom ov\n", StringComparison.Ordinal), output
    assert output.Contains("Bye dv|Hi dv\n", StringComparison.Ordinal), output
    assert !output.Contains("NL103", StringComparison.Ordinal), output
}
