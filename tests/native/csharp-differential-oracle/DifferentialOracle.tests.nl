namespace NSharpLang.CSharpDifferentialOracle.Tests

import System
import System.Collections.Generic

// ─── BATCHED C# / ROSLYN DIFFERENTIAL ORACLE ──────────────────────────────────────────────────

test "batched C# differential oracle matches ground truth on every green case and tracks every known divergence" {
    cases := OracleCases()
    known := KnownDivergences()

    assert cases.Count >= 35, "Expected at least 35 differential cases, found " + cases.Count.ToString()

    execution := ExecuteBatchedOracle(cases, CSharpOracleHelpers(), NSharpOracleHelpers())
    report := VerifyOracleLedger(cases, execution.CSharpResults, execution.NSharpResults, known)

    assert report.Failures.Count == 0, "Differential oracle ledger failed (" + report.GreenCount.ToString() + " green, " + report.KnownDivergenceCount.ToString() + " known divergences, C# build=" + execution.CSharpBuildMs.ToString() + "ms run=" + execution.CSharpRunMs.ToString() + "ms, N# build=" + execution.NSharpBuildMs.ToString() + "ms run=" + execution.NSharpRunMs.ToString() + "ms):\n" + string.Join("\n", report.Failures)
    assert report.GreenCount + report.KnownDivergenceCount == cases.Count
    assert report.GreenCount > 0
}

// ─── DIVERGENCE LEDGER SELF-VERIFICATION ──────────────────────────────────────────────────────

test "ledger fails immediately on an unlisted divergence with exact CaseId | C# | N# diagnostic" {
    cases := new List<OracleCase>()
    cases.Add(new OracleCase("sample_div", "casts", "sample", "", ""))

    cs := new Dictionary<string, string>(StringComparer.Ordinal)
    cs["sample_div"] = "4294967295"
    ns := new Dictionary<string, string>(StringComparer.Ordinal)
    ns["sample_div"] = "-1"

    known := new List<KnownDivergence>()
    report := VerifyOracleLedger(cases, cs, ns, known)

    assert report.Failures.Count == 1
    assert report.Failures[0] == "sample_div | C#: 4294967295 | N#: -1", report.Failures[0]
}

test "ledger fails when a known divergence now matches C# so resolved entries are removed" {
    cases := new List<OracleCase>()
    cases.Add(new OracleCase("fixed_case", "checked", "sample", "", ""))

    cs := new Dictionary<string, string>(StringComparer.Ordinal)
    cs["fixed_case"] = "THREW:OverflowException"
    ns := new Dictionary<string, string>(StringComparer.Ordinal)
    ns["fixed_case"] = "THREW:OverflowException"

    known := new List<KnownDivergence>()
    known.Add(new KnownDivergence("fixed_case", "#304", "Previously wrapped without throwing"))

    report := VerifyOracleLedger(cases, cs, ns, known)

    assert report.Failures.Count == 1
    assert report.Failures[0] == "Known divergence 'fixed_case' (#304) now matches C# — remove it from KnownDivergences!", report.Failures[0]
}

test "ledger passes when green cases match and known divergences still diverge" {
    cases := new List<OracleCase>()
    cases.Add(new OracleCase("green_case", "casts", "matches", "", ""))
    cases.Add(new OracleCase("divergent_case", "casts", "known bug", "", ""))

    cs := new Dictionary<string, string>(StringComparer.Ordinal)
    cs["green_case"] = "42"
    cs["divergent_case"] = "4294967295"

    ns := new Dictionary<string, string>(StringComparer.Ordinal)
    ns["green_case"] = "42"
    ns["divergent_case"] = "-1"

    known := new List<KnownDivergence>()
    known.Add(new KnownDivergence("divergent_case", "#303", "Signed widening instead of zero-extension"))

    report := VerifyOracleLedger(cases, cs, ns, known)

    assert report.Failures.Count == 0
    assert report.GreenCount == 1
    assert report.KnownDivergenceCount == 1
}

test "ledger rejects stale KnownDivergences entries and missing oracle output" {
    cases := new List<OracleCase>()
    cases.Add(new OracleCase("only_case", "casts", "present", "", ""))

    cs := new Dictionary<string, string>(StringComparer.Ordinal)
    cs["only_case"] = "ok"
    ns := new Dictionary<string, string>(StringComparer.Ordinal)

    known := new List<KnownDivergence>()
    known.Add(new KnownDivergence("typo_case", "#999", "Does not exist"))

    report := VerifyOracleLedger(cases, cs, ns, known)

    assert report.Failures.Count == 2
    assert report.Failures[0].Contains("typo_case")
    assert report.Failures[1].Contains("Missing N# oracle result for case 'only_case'")
}
