namespace NSharpLang.MetamorphicInvariants.Tests

import System
import System.Collections.Generic
import System.IO

func WriteTwoProjectWorkspace(root: string, includeB: bool) {
    MetaWriteFile(root, Path.Combine("A", "project.yml"), MetaLibProjectYml("ProjectA"))
    MetaWriteFile(root, Path.Combine("A", "Clean.nl"), "namespace ProjectA\n\nclass Clean {\n    func Value(): int => 42\n}\n")

    if includeB {
        MetaWriteFile(root, Path.Combine("B", "project.yml"), MetaLibProjectYml("ProjectB"))
        MetaWriteFile(root, Path.Combine("B", "Broken.nl"), "namespace ProjectB\n\nclass Broken {\n    func Bad(): int {\n        x: int = \"wrong-type\"\n        return x\n    }\n}\n")
    }
}

// ─── ACTIVE GREEN INVARIANTS ──────────────────────────────────────────────────────────────────

test "clean single-project incremental check matches cold check across edits" {
    warmDir := MetaNewTempDir("cache-single-warm")
    coldDir := MetaNewTempDir("cache-single-cold")
    try {
        v1 := "namespace Single\n\nclass Calc {\n    func Double(x: int): int => x * 2\n}\n"
        v2Err := "namespace Single\n\nclass Calc {\n    func Double(x: int): int => \"not-an-int\"\n}\n"
        v3 := "namespace Single\n\nclass Calc {\n    func Double(x: int): int => x + x\n}\n"

        MetaWriteFile(warmDir, "project.yml", MetaLibProjectYml("Single"))
        MetaWriteFile(warmDir, "Calc.nl", v1)
        MetaWriteFile(coldDir, "project.yml", MetaLibProjectYml("Single"))
        MetaWriteFile(coldDir, "Calc.nl", v1)

        warm1 := MetaNlc("check --text", warmDir)
        warm1Repeat := MetaNlc("check --text", warmDir)
        cold1 := MetaNlc("check --text", coldDir)
        assert warm1.ExitCode == 0 && warm1Repeat.ExitCode == 0 && cold1.ExitCode == 0, "clean check failed"

        // Introduce an error in warm dir and compare with a cold copy.
        MetaWriteFile(warmDir, "Calc.nl", v2Err)
        coldErrDir := MetaNewTempDir("cache-single-cold-err")
        try {
            MetaWriteFile(coldErrDir, "project.yml", MetaLibProjectYml("Single"))
            MetaWriteFile(coldErrDir, "Calc.nl", v2Err)
            warm2 := MetaNlc("check --text", warmDir)
            cold2 := MetaNlc("check --text", coldErrDir)
            assert warm2.ExitCode != 0 && cold2.ExitCode != 0, "warm vs cold edit-to-error diverged: warm=" + warm2.ExitCode.ToString() + " cold=" + cold2.ExitCode.ToString()
        } finally {
            MetaDeleteTempDir(coldErrDir)
        }

        // Fix the error and confirm warm check recovers to clean.
        MetaWriteFile(warmDir, "Calc.nl", v3)
        warm3 := MetaNlc("check --text", warmDir)
        assert warm3.ExitCode == 0, "warm check failed to recover after fix: " + warm3.CombinedOutput
    } finally {
        MetaDeleteTempDir(warmDir)
        MetaDeleteTempDir(coldDir)
    }
}

test "clean single-project incremental build matches cold build and runtime output" {
    warmDir := MetaNewTempDir("cache-build-warm")
    coldDir := MetaNewTempDir("cache-build-cold")
    try {
        v1 := "func main() {\n    print \"v1\"\n}\n"
        v2 := "func main() {\n    print \"v2\"\n}\n"

        MetaWriteFile(warmDir, "project.yml", MetaExeProjectYml("BuildApp"))
        MetaWriteFile(warmDir, "Program.nl", v1)
        MetaWriteFile(coldDir, "project.yml", MetaExeProjectYml("BuildApp"))
        MetaWriteFile(coldDir, "Program.nl", v2)

        assert MetaNlc("build", warmDir).ExitCode == 0
        run1 := MetaDotnetApp(MetaBuiltExeDll(warmDir, "BuildApp"), warmDir)
        assert run1.ExitCode == 0 && run1.Stdout.Trim() == "v1"

        // Repeat warm build without changes.
        assert MetaNlc("build", warmDir).ExitCode == 0
        run1Repeat := MetaDotnetApp(MetaBuiltExeDll(warmDir, "BuildApp"), warmDir)
        assert run1Repeat.ExitCode == 0 && run1Repeat.Stdout.Trim() == "v1"

        // Edit and rebuild incrementally; compare with fresh cold build of v2.
        MetaWriteFile(warmDir, "Program.nl", v2)
        assert MetaNlc("build", warmDir).ExitCode == 0
        assert MetaNlc("build", coldDir).ExitCode == 0
        warmRun2 := MetaDotnetApp(MetaBuiltExeDll(warmDir, "BuildApp"), warmDir)
        coldRun2 := MetaDotnetApp(MetaBuiltExeDll(coldDir, "BuildApp"), coldDir)
        assert warmRun2.ExitCode == coldRun2.ExitCode && warmRun2.Stdout.Trim() == coldRun2.Stdout.Trim() && warmRun2.Stdout.Trim() == "v2"
    } finally {
        MetaDeleteTempDir(warmDir)
        MetaDeleteTempDir(coldDir)
    }
}

// ─── METAMORPHIC WORKSPACE CACHE EQUIVALENCE DEBT RATCHET (#493) ──────────────────────────────

func CheckWorkspaceThenProjectA(): MetaDebtObservation {
    id := "#493: workspace check followed by --project A matches cold --project A"
    warmRoot := MetaNewTempDir("cache-ws-then-a-warm")
    coldRoot := MetaNewTempDir("cache-ws-then-a-cold")
    try {
        WriteTwoProjectWorkspace(warmRoot, true)
        WriteTwoProjectWorkspace(coldRoot, true)

        coldA := MetaNlc("check --text --project A", coldRoot)
        warmWs := MetaNlc("check --text", warmRoot)
        warmA := MetaNlc("check --text --project A", warmRoot)

        leaksB := warmA.CombinedOutput.Contains("Broken.nl", StringComparison.Ordinal)
        passed := coldA.ExitCode == 0 && warmWs.ExitCode != 0 && warmA.ExitCode == coldA.ExitCode && !leaksB
        detail := "coldA=" + coldA.ExitCode.ToString() + ", warmWs=" + warmWs.ExitCode.ToString() + ", warmA=" + warmA.ExitCode.ToString() + ", leaksB=" + leaksB.ToString()
        return new MetaDebtObservation(id, passed, detail)
    } finally {
        MetaDeleteTempDir(warmRoot)
        MetaDeleteTempDir(coldRoot)
    }
}

func CheckProjectsAThenBThenWorkspace(): MetaDebtObservation {
    id := "#493: single-project checks A and B followed by workspace check matches cold workspace check"
    warmRoot := MetaNewTempDir("cache-ab-then-ws-warm")
    coldRoot := MetaNewTempDir("cache-ab-then-ws-cold")
    try {
        WriteTwoProjectWorkspace(warmRoot, true)
        WriteTwoProjectWorkspace(coldRoot, true)

        coldWs := MetaNlc("check --text", coldRoot)
        warmA := MetaNlc("check --text --project A", warmRoot)
        warmB := MetaNlc("check --text --project B", warmRoot)
        warmWs := MetaNlc("check --text", warmRoot)

        warmReportsB := warmWs.CombinedOutput.Contains("Broken.nl", StringComparison.Ordinal)
        coldReportsB := coldWs.CombinedOutput.Contains("Broken.nl", StringComparison.Ordinal)
        passed := coldWs.ExitCode != 0 && coldReportsB && warmA.ExitCode == 0 && warmB.ExitCode != 0 && warmWs.ExitCode == coldWs.ExitCode && warmReportsB
        detail := "coldWs=" + coldWs.ExitCode.ToString() + ", warmA=" + warmA.ExitCode.ToString() + ", warmB=" + warmB.ExitCode.ToString() + ", warmWs=" + warmWs.ExitCode.ToString() + ", warmReportsB=" + warmReportsB.ToString()
        return new MetaDebtObservation(id, passed, detail)
    } finally {
        MetaDeleteTempDir(warmRoot)
        MetaDeleteTempDir(coldRoot)
    }
}

func CheckDeleteMemberBThenWorkspace(): MetaDebtObservation {
    id := "#493: deleting member B and re-running workspace check matches cold check of A alone"
    warmRoot := MetaNewTempDir("cache-del-b-warm")
    coldRoot := MetaNewTempDir("cache-del-b-cold")
    try {
        WriteTwoProjectWorkspace(warmRoot, true)
        WriteTwoProjectWorkspace(coldRoot, false)

        coldAfter := MetaNlc("check --text", coldRoot)
        warmBefore := MetaNlc("check --text", warmRoot)
        Directory.Delete(Path.Combine(warmRoot, "B"), true)
        warmAfter := MetaNlc("check --text", warmRoot)

        reportsDeletedB := warmAfter.CombinedOutput.Contains("Broken.nl", StringComparison.Ordinal)
        passed := coldAfter.ExitCode == 0 && warmBefore.ExitCode != 0 && warmAfter.ExitCode == coldAfter.ExitCode && !reportsDeletedB
        detail := "coldAfter=" + coldAfter.ExitCode.ToString() + ", warmBefore=" + warmBefore.ExitCode.ToString() + ", warmAfter=" + warmAfter.ExitCode.ToString() + ", reportsDeletedB=" + reportsDeletedB.ToString()
        return new MetaDebtObservation(id, passed, detail)
    } finally {
        MetaDeleteTempDir(warmRoot)
        MetaDeleteTempDir(coldRoot)
    }
}

test "workspace cache metamorphic equivalence debt ratchet" {
    observations := new List<MetaDebtObservation>()
    observations.Add(CheckWorkspaceThenProjectA())
    observations.Add(CheckProjectsAThenBThenWorkspace())
    observations.Add(CheckDeleteMemberBThenWorkspace())

    // Exact-match auto-shrink debt ratchet: every entry fails today against Cli.dll (#493).
    // Fixing any item fails this test until the item is removed here and promoted to a green test.
    expectedDebt: string[] = [
        "#493: workspace check followed by --project A matches cold --project A",
        "#493: single-project checks A and B followed by workspace check matches cold workspace check",
        "#493: deleting member B and re-running workspace check matches cold check of A alone"
    ]
    AssertExactDebtRatchet("CacheEquivalence", expectedDebt, observations)
}
