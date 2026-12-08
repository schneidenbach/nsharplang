# Systems-language closeout — STATUS

Ledger of the C#→N# compiler and tooling closeout (`tasks/README.md` is the queue). Compressed on
2026-09-01 at `40e0cc20e` from a 75,634-line / 6.4 MB per-slice proof archive into a file future work can
read. Nothing was lost: the full pre-compression text is in git history —

```bash
git show 40e0cc20e:systems-language-closeout/STATUS.md
```

— and every slice's proof summary is in its commit message (`git log --format=%B <hash>`).

## 0. How to read and maintain this file

- **§1 Cursor** is the only operative section: where the work is, what the next slice is, the baselines a slice
  must re-measure, the verification bar, the harness state, and the two procedures (toolset republish, ratchet
  repin). Read it first; keep it current **in place**.
- **§2 Walls and gotchas** is the deduplicated, categorised list harvested from every slice. Check it before
  writing `.nl`, before running the estate, and before trusting an instrument.
- **§3 Architecture facts** are the structural findings future engineers must know that the code does not say.
- **§4 Arc records** hold one table row per slice per task (001–021), newest first within an arc, plus the
  arc's durable findings. **§5** holds remediations and corrections.
- **Recording discipline (binding for every future slice):**
  1. Do not prepend a "Last updated" paragraph. Update §1 in place (tip, active slice, next brief, baselines).
  2. Append ONE row to the arc's table in §4 (`| slice | commit | what moved | durable finding | numbers |`)
     and at most ~10 finding bullets under the arc. A slice record is ≤ ~60 lines total.
  3. A new wall or lesson goes to §2 under its category, one line, deduplicated against what is there.
  4. Proof narratives (control walks, probe tables, corpus md5s, gate timings) go in the commit message and the
     slice's scratch tree, not here. Here you write the verdict and the headline numbers.
  5. Never replace this file wholesale. `tasks/README.md` is touched only by a measured box-checking slice.

## 1. Cursor

### Census wave 21 — current closeout cursor (2026-10-09)

**Tip.** `b30cbefac` on `systems-language`. Agent-loop part 2 and the workspace-reference
determinism work are landed. The current front-door check and latest non-VS gate are recorded below;
do not carry forward the superseded wave-20 cursor.

| Current item | State at `b30cbefac` | Receipt |
|---|---|---|
| Agent-loop part 2 | **DONE**; check without emit, incremental emit, and stale-library handling landed; no-op fingerprint fix included | `c28638de6`; agent-loop part 2 commits |
| Workspace reference behavior | **DONE**; workspace reference isolation and deterministic results landed | `b6d1b0300..b30cbefac` |
| Self-host front door | **0 diagnostics across all eleven checked projects** | `b30cbefac`; `tests/scripts/test-all-core.sh` Step 2d |
| Latest gate | non-VS **PASS**, **155 native projects / 5,392 tests, 0 failed, 1 skipped** | latest non-VS gate at `b30cbefac` |
| `origin/claude/*` refs | **DONE**; 16 refs deleted with owner approval | owner-approved cleanup |
| Ownership audit | **26/26** | `tests/native/ownership-audit` |

**Still owed before `main`:** Language Server reference-resolution fix on
`fix/lsp-aspnet-extension-members` and its VS Code-enabled gate; a visual VS Code pass including
end-to-end rename; and the NL103 re-census of examples.

**Next after merge:** full-compiler NativeAOT. The compiler emission path must move off live runtime
types before that work is complete.

### Census wave 19 — superseded cursor (2026-09-24 → 2026-10-05)

**Tip.** Product history `bea64ac92..9721a02a0` (tip dated 2026-09-30); this cursor is dated
2026-10-05. The Compiler.Core split is **DONE**: Model, Syntax, Driver, Tooling, CodeIntel, Emit and
Plan are separate projects; Core remains the Semantics façade (D-B), and the compile-time benchmark
continues to measure that façade. Per-slice carve ranges, reseed receipts and edit→test measurements
are recorded in §4.13 and `memory/architecture.md` / `memory/testing.md` §7a.

| Item at wave-19 tip | State at `9721a02a0` | Receipt |
|---|---|---|
| Compiler.Core split | **DONE**; every carved project has its own `nlc check --use-built-references` front door | §4.13; `tests/scripts/test-all-core.sh` Step 2d |
| Core front door | **355 / 355 at ceiling**, still owed to zero | `combined-9721a02a0/gate-nonvs.log` |
| Other Step 2d ceilings | Model 0; Syntax 0; Plan 0; Emit 0; CodeIntel 0; Tooling 0; Driver 0; Compiler 5; Playground 0; Build.Tasks 0 | same Step 2d log |
| Compiler-service estate | **9,977 passed, 0 failed** | `combined-9721a02a0/gate-nonvs.log`; `combined-a409c9400/gate-nonvs.log` |
| Native sweep | **152 projects; 5,305 tests: 5,304 passed, 0 failed, 1 skipped** | `Native sweep record` in both combined gate directories |
| Gate result | `9721a02a0` non-VS **PASS**; `a409c9400` non-VS and VS **PASS**; all present logs say `GATE EXIT 0` | `/Users/spencer/repos/nsharp-worktrees/evidence/combined-{9721a02a0,a409c9400}/` (`9721a02a0` contains only `gate-nonvs.log`) |
| Ownership audit | **25/25** in the recorded gates; rerun after the doc edits, last | `tests/native/ownership-audit`; both combined gate logs |
| Compile-time benchmark | Core Semantics façade baseline **124 s → 15.2 s** | `9721a02a0` |

**Split and language work now landed.** BCL/referenced nullability is enforced as errors across the
Model/Core/Driver/Plan/Emit path; the opt-in switch was removed after phases 1–3. Bare member/free
function ambiguity now reports position-aware NL209 instead of silently preferring a member. NL413,
NL415 and NL339 are scoped to one program. `x as T` yields `T?`; `&T` parameters read as their storage
type and forward with `ref`; `HasValue`, short-circuit paths and loop bodies contribute narrowing;
read-only `in` calls materialize rvalues and reject explicit `in` at by-value parameters. Generic
receiver functions, overloaded free functions, source indexers, iterators and generic source members
are supported. Workspace-root `nlc check` returns grouped JSON schema v2, and the source declaration
index avoids repeated declaration walks. Commit receipts are summarized in `tasks/TOOLCHAIN-NATIVE.md`.

**Gate, CI and daemon hardening.** Linux CI now reuses the compiler-referenced identity handle;
installed-toolchain tests pack the release set, isolate every Docker run and use flags accepted by both
builders; `nlc test` names failed rows. Each gate has a private NuGet packages directory over an
immutable shared store. NL010 fixture resolution uses the shared framework, and daemon readiness now
waits for listen completion so startup probes cannot unlink a live socket.

**C# still in the product hosts, remeasured with the repository's `find … -name '*.cs' … | xargs wc -l` method:**

| Project | C# lines | Files |
|---|---:|---:|
| `src/NSharpLang.Runtime` | 861 | 4 |
| `src/NSharpLang.Playground.Wasm` | 71 | 2 |
| `src/NSharpLang.Cli` | 25 | 1 |
| **Compiler/toolchain total** | **957** | **7** |
| `editors/visualstudio` (separate IDE host) | 359 | 4 |
| **All four listed owners** | **1,316** | **11** |

**Process.** Development was delegated to Codex CLI (`gpt-6-luna`, xhigh) under
`~/.claude/CLAUDE.md`; this wave landed in four integration batches of session work.

**Still owed.** Rendered visual VS Code proof remains absent because computer-use attempts were
unavailable or timed out; headless VS smoke does not discharge it. The Runtime / Playground.Wasm
ownership-boundary decision remains with the owner. Deletion of the landed `origin/claude/*` branches
awaits the owner (16 remote refs remain). Core's front door must go from 355 to 0.

### Census wave 18 — superseded cursor (2026-09-23)

**Tip.** `5a869e9db` on `census/merge`. **Forty-one commits** since the wave-17 docs tip
`59c965af0` (`git log 59c965af0..HEAD --stat`). The checkout is clean. **Two bootstrap seeds were
published this wave** — the **seventh** (`03f02b764`, packed source `eed29c71c`) and the **eighth**
(`bea64ac92`, packed source `9ef0f5b32`). Lineage since the eighth seed:
`bea64ac92` → `94142e947` (the wave-18 docs commit, and what was pushed) → `ea15221fd` … →
`738996c29` (**compression PR B**, six commits, rebased) → `c44d6206e` (**the throughput gate's
same-run control**, rebased, landed FIRST on purpose) → `1f8ba2f3b` … → `5a869e9db` (**compression
PR C**, five commits, rebased). **The gates at `5a869e9db` are RUNNING in an isolated copy as this
cursor is written, and NOTHING is claimed for them.**

**THE HEADLINE: GITHUB ACTIONS `Build` IS GREEN AGAIN, AND IT HAD BEEN RED SINCE `e9ca730b6` ON
2026-09-11.** Run **`35829299886`** at **`03f02b764`** is the first green — twelve days and roughly
twenty red runs after the last one. Run **`35843843835`** at **`9ef0f5b32`** is green too, and so is
the **push** run **`35843838914`** at the same sha. The `Installed toolchain integration tests` step
that had been failing NU5026 now runs `tests/native/installed-toolchain-integration` through
`nlc test`, with `NSHARP_RUN_DOCKER_INTEGRATION=1` making the Docker rows REQUIRED rather than
skippable. **It has stayed green**: push run **`35855288410`** and PR run **`35855294276`**, both at
**`94142e947`**, are green too — with `unofficial-release` **skipped** on the push arm and **run** on
the PR arm, which is exactly the split `345e7899a` designed.

**Correction to a claim that was circulating.** `35843843835` is **not** "the first run on the new
`systems-language` PR trigger". PR **#190's base is `main`**, so every PR run in the listing —
including `35829299886` — already fired under the old `main`-only filter. What `dc2c7cdd1` actually
added is coverage for **pushes to `systems-language`** and for **PRs whose base is
`systems-language`** (the split lanes, e.g. #191). The first run under the genuinely new trigger is
therefore the **push** run **`35843838914`**, not the PR run.

**The release job's per-PR pre-release is PRE-EXISTING and DELIBERATELY KEPT.** A same-repo PR still
publishes `Unofficial pr-190 (<sha>)`; that is the behaviour the campaign has relied on since
2026-09-10. What `345e7899a` changed is the PUSH arm only: `channel` falls back to `main` for any
push, so once `systems-language` became a push trigger a push to it would have created an
`unofficial-main-*` release named for a branch it did not come from. The ref check therefore guards
the push arm alone — **push runs publish only from `main`** — and leaves the PR arm untouched.

| Required step | State | Receipt |
|---|---|---|
| CLI / TestHost / LanguageServer conversion | **UNCHANGED — all three COMPLETE** (wave 16) | `c1edbad92`, `0ddb69807` |
| Playground / Runtime / Wasm-hosting | **STILL NOT STARTED**; open user decision | `FABLE-REMAINING-OWNERS-ASSESSMENT.md` (untracked) |
| Compiler.Core cleanup A (PR #191) | **LANDED** by rebase + fast-forward, `4098492f6..327b8ef03`; PR closed with a landing note | `gh pr view 191` |
| Gate-speed levers L11, L1, L2, L4, L3 | **ALL FIVE LANDED** | `37115240`…`6e40ac705`, `94c7f4953` |
| NU5026 | **ROOT-CAUSED AND FIXED**, both halves | `e85a4fc2d` (SDK), `f8deff31a` (fixture) |
| Last C# assertion project | **DELETED** — 576 lines of `.cs` → an N# native project | `f8deff31a` |
| CI on `systems-language` itself | **LANDED** — push **and** PR both listed | `dc2c7cdd1`, `345e7899a` |
| Language slices (user decisions 2026-09-22) | **SIX LANDED** | `c308ef4a4`, `f661a127a`, `129430505`, `e86630495`, `9ef0f5b32` |
| Gates at `eed29c71c` | **both PASS**, first try (non-VS **21m48s**, VS **24m45s**) | `evidence/combined-eed29c71c/` |
| Seventh reseed (packed source `eed29c71c`) | **SUCCESS** | `evidence/reseed-eed29c71c/reseed.log` |
| Gates on seed commit `03f02b764` | **both PASS** (non-VS 22m44s, VS 22m04s); pushed | `evidence/seed-03f02b764/` |
| Actions `35829299886` at `03f02b764` | **GREEN — first green since 2026-09-11** | `gh run view 35829299886` |
| Gate at `345e7899a`, non-VS | **FAILED — throughput ONLY**, at load 5.09; folded into the next gate | `evidence/combined-345e7899a/product-non-vscode.FAILED-throughput-under-load.log` |
| Gates at `9ef0f5b32` | **non-VS PASS first try (19m11s); VS PASS on the SECOND attempt (23m19s)** | `evidence/combined-9ef0f5b32/` |
| Actions `35843843835` + push `35843838914` at `9ef0f5b32` | **both GREEN** | `gh run view 35843843835` |
| Eighth reseed (packed source `9ef0f5b32`) | **SUCCESS** | `evidence/reseed-9ef0f5b32/reseed.log` |
| Gates on seed commit `bea64ac92` | **1st non-VS FAILED throughput ONLY** (concurrent build); **rerun both PASS** (non-VS 22m49s, VS 20m37s, 36 smoke) | `evidence/seed-bea64ac92/` |
| Push of the seed + wave-18 docs as `94142e947` | **DONE** | `git log -1 94142e947` |
| Actions push `35855288410` + PR `35855294276` at `94142e947` | **both GREEN**; release job skipped on push, run on PR — as designed | `gh run view 35855288410` |
| **Compression PR B (audit PRs 5–7)** | **LANDED** on `systems-language` at `738996c29` — six commits, rebased | `git log 94142e947..738996c29 --stat` |
| Gates at `738996c29` | **both PASS** (non-VS **18m28s**, VS **19m40s** — fastest pair in `evidence/`) | `evidence/combined-738996c29/` |
| **Throughput gate — same-run control** | **LANDED**, rebased as `c44d6206e`, ahead of PR C on purpose. Step 2c is load-immune | `evidence/throughput-c44d6206e/` (9 logs) |
| **Compression PR C (audit PRs 8–10)** | **LANDED** at `5a869e9db` — five commits, rebased | `git log c44d6206e..5a869e9db --stat` |
| **Gates at `5a869e9db`** | **PENDING — running as this was written; NOTHING claimed** | none yet |
| `Compiler.Core` split S0–S7 | **DESIGNED AND MEASURED, NOT STARTED**; R1–R3 in flight on `census/sdk-incr`; D-A and D-B open | `FABLE-CORE-SPLIT-DESIGN.md` (untracked) |
| Rendered visual IDE proof | **STILL OWED** | never produced |

**Compiler.Core cleanup A, `4098492f6..327b8ef03`.** `132 files changed, +2,013 / −2,797`, matching
`gh pr view 191` exactly. Three things, each measured: **net product N# −906 lines** from the
`CommandOutputKernels` (−580), `ColumnarPlannerSupport` (−275) and
`RuntimeTypeShapeFacts`/`WellKnownTypeCatalog` (−165) extractions, with CLI output byte-identical
across 116 captured runs; **estate selection FIXED** — the rows were namespaced, so
`dev.sh --estate Columnar` selects **3,142 rows instead of 53** (and `Analyzer` 3,079 instead of 38),
which means every `--estate` run before this one was filtering against a name almost nothing carried;
and the **front door 1,340 → 1,318**, ceiling ratcheted down the established way.

**Compression PR B (audit PRs 5–7), `94142e947..738996c29`.** Six commits, rebased. Verdict and
headline numbers only; the proofs are in the commit messages.

| commit | what moved | verdict |
|---|---|---|
| `ea15221fd` | `ColumnarEmitContext` — 13 emitter construction sites stop re-threading 14 arguments; two helpers go 14→5 and 17→7 params | **Landed for the SEAM, not the size.** The audit's **−3,600 did NOT survive measurement**: `ColumnarIlEmitter.nl` holds ~**1,040** argument-continuation lines in total, so this is −204 / +191, near line-neutral |
| `1dc98d69d` + `d4608620c` | index loops → `for … in`: **340** array/string, then **502** list/read-only-view, **842 total**, split bisectably because a list walks through `GetEnumerator` and an array does not | Rejections are **named, not totalled**: 255 use the index for more than `xs[index]`, 32 write through the element, 52 reuse the index after the loop, 152 list loops still want it |
| `ff65e73e4` | **618** of 1,355 raw-literal kind comparisons named via a new `ColumnarNodeKinds.nl`; `ColumnarStatementNodeKind` is NEW — the statement ledger the compiler had been spelling in integers | **The `match` half was REFUSED, and the refusal is the finding.** `EmitExpressionCore`'s 3,183 lines are separate `if`s that each `return` — **no cascade to remove**, so the audit's −1,500 does not exist; and no `match` with a statement-block arm exists anywhere in 300k lines of N# |
| `cbbd2e96e` + `738996c29` | front door **1,318 → 1,317**, then the ownership repin it forced | Zero diagnostic additions, **one removal** (NL905 on `initCtor`, a dereference the context made single). `test-all-core.sh` is a reviewed DELIVERY row, so its row AND the head moved in both keys → `head-v2:7dd64f554797cce6`; audit **25/25** |

**Measured at `738996c29`.** `Compiler.Core` source **300,695 → 298,189 (−2,506)** — confirmed
independently against the tree (`git archive` line count over `src/NSharpLang.Compiler.Core`:
**538,961 → 536,455**, the same **−2,506**). Estate **9,621 / 0**. Front door **1,317 (at the
ceiling)**, Build.Tasks **0**. Step 3a **135 projects** (11 serial, then 124 under up to 6 workers);
`tests/native` holds **129** project directories, which is the "129/129" the commit messages quote —
**the two censuses are not the same number.** IL verification **83 N# assemblies**. VS smoke **36**.
**Running total of the compression campaign: PR A −906, PR B −2,506.**

**Two circulating numbers did NOT survive the evidence.** (1) *"120/140 corpus assemblies
byte-identical, one non-identical."* The commits say the corpus is **120 assemblies** and **all 120**
are byte-identical outside the PE timestamp and checksum; **no 140-assembly corpus and no
non-identical assembly is recorded anywhere** (the `140` in the gate logs is a test-row count).
(2) *"842 of 2,019 loops, 385 rejected."* **2,019 and 385 appear nowhere** — the audit's W4 census is
**1,787**, and the named rejections are the 255 / 32 / 52 / 152 above.

**THE THROUGHPUT GATE NOW MEASURES ITS OWN CONTROL — `c44d6206e`, and it landed BEFORE PR C on
purpose** (integration rule: a lane that changes the gate itself lands first, so the lanes gated after
it run under the new rules). Step 2c's verdict used to be a median measured here divided by a number
taken once, on 2026-09-01, on an idle Apple M4 (`8cf40128a`). What replaced it:

- **`ControlKernels.nl`**, a **frozen N# transcription of the six kernels those medians came from**. It
  is a transcription, not a reference, because **the C# ancestor was deleted at `a50cb4000`** ("Remove
  C# export command and transpiler") — there is nothing left to point at.
- **A `--paired` protocol.** Both sides settle the JIT together, alternating until **each** has had
  **≥ 500 ms and ≥ 40 invocations**; then **31 repetitions** per cell, one trial of each side per
  repetition, **live-first on even repetitions, control-first on odd**. The verdict is the **median of
  the per-repetition `live / control` ratios** at the **unchanged 1.20x** — deliberately *not* the
  quotient of the two medians, which under load drifts by up to 24% (a measured window is ~10 ms and a
  contended machine costs whole windows). `compare` keeps the ports' 15 / 21 trials; only the gate takes 31.
- **The stored 2026-09-01 numbers are demoted to an informational drift table**, printed after the
  verdict and **never part of the exit status** — a machine or toolchain moving under *both* sides at
  once is the one thing a same-run ratio cannot see.
- **A new `--il-shape` check on both sides.** The gate reads back **out of the emitted IL** which
  `SimdReductions` helper each of the twelve kernels calls and fails an answer `ExpectedSimdHelper` does
  not name — the vectorizer-fallback regression a shared-compiler ratio is blind to, checked directly
  instead of statistically. The paired mode also **refuses to report any timing** if the two sides ever
  compute different answers.
- **Contracts:** `tests/native/gate-script-contracts/SystemsThroughputGate.tests.nl`, new, 182 lines,
  pinning the six columns, the paired verdict, the drift table's never-gating status, the IL-shape check
  and the control's six kernels, reading the runner as text.
- **A latent `RunProcess` pipe deadlock, fixed on the way.** stdout was drained to the end before stderr
  was touched, which deadlocks against a full 64 KiB pipe; the kernel project's systems-audit warnings
  are **68 KiB** and the gate hung until killed.

| run (`evidence/throughput-c44d6206e/`) | verdict | cell range | informational drift |
|---|---|---|---|
| `quiet-1/2/3` | **PASS** 12/12 | **0.98x–1.02x** | median 0.95x–0.96x |
| `loaded-1/2/3`, six bounded `yes` spinners | **PASS** 12/12 | **0.84x–1.08x** | median **1.33x–1.38x**, worst cell 1.57x |
| `regression`, a deliberately slowed `parse-eight-digits` | **FAIL** 2/12 | **6.52x** and **6.42x**; other ten 0.98x–1.01x | median 0.96x |
| `product-non-vscode.PASSED.log`, the **full non-VS gate** | **PASS**, **25m10s** (Step 2c 2m11s) | all twelve **0.95x–1.01x** at one-minute load **11.17** on 10 cores | median **1.98x**, range 0.87x–2.43x |

**Two figures written down before this evidence landed do not match it.** `tasks/TOOLCHAIN-NATIVE.md`'s
*Lanes in flight* said the loaded runs were "every cell 0.95x-1.06x" with the drift row "2x-4x". The
logs say **0.84x–1.08x** and drift medians **1.33x–1.38x**; the only run whose drift approaches 2x is the
full gate at load 11.17 (median 1.98x, worst 2.43x), and **no log reaches 4x**. Corrected in both docs.

**THE CONSEQUENCE, which is why the change was made: gates no longer require pausing lanes.** The full
non-VS gate above passed at a one-minute load of **11.17 on a 10-core box**, and the gate log prints its
own note that the load exceeds the core count and the verdict is unaffected. **The one remaining
load-sensitive judgement is the compile-time bench's TIMING verdict**, which still needs load < 2 to be
judged and is informational when it is not.

**COMPRESSION PR C (audit PRs 8–10), `c44d6206e..5a869e9db`.** Five commits, rebased onto the throughput
control. Verdicts and headline numbers; the proofs are in the commit messages.

| commit | what moved | verdict |
|---|---|---|
| `1f8ba2f3b` | `get_X()` → property: **3,658** external-member reads measured, **3,544 converted**. The tell was the tree reading the same members both ways (`FullName` 125 accessor vs 23 property; `ReturnType` 130 vs 3) | **`Compiler.Core.dll` is BYTE-IDENTICAL** to the base build outside the PE timestamp, checksum and MVID — **24 masked bytes in 4,473,856**. Pure substitution, re-derived line by line over all 2,674 changed line pairs. **114 kept**, each family a FILED compiler gap: **CORE-C-1** (blocker) struct enumerator over a source element type declines at `emit.local.initializer` (87); **CORE-C-2** (not a blocker) value-type receiver takes a defensive copy (27) — **keeping the accessor there is what makes the byte-identity true rather than nearly true**. Core **298,189, unchanged** — same line either way. Core's own 1,390 estate accessor calls untouched: the estate is the oracle |
| `61959279a` | **`GrowArray<T>` 16 → 1** and **`AddAll<T>` 6 → 1** — **the FIRST generic functions in this compiler's own source** (2 generic classes and 0 generic functions in 298k lines), so the shape was **probed against the pinned seed BEFORE the sweep**. Plus eight copies of one 25-line O(n²) span scan → one `ParserDeclarationNameSpansDistinct`, and three byte-identical 20-line functions → one | **−434.** And the audit's W7 **−3,500 to −5,300 does not survive reading the bodies**: its 67 functions are dominated by `ParseStructDeclarationCore` at 564 lines, **which is not a copy of anything** — the family is a NAME shape, not a BODY shape. Name- and type-erased body hashing finds 1,689 redundant lines total, most of it not generic-shaped either |
| `46aa8e7c8` | `ColumnarParserKernels.nl` **16,902 lines → twelve files by concern** (1,548 … 1,013). Its first 2,061 lines were fifteen files **mechanically concatenated** behind `// ---- X.nl ----` markers, tables hoisted, functions in a 14,800-line tail — **a bootstrap artifact, not a design** | **A PURE MOVE, CHECKED NOT CLAIMED.** Against the old 16,896 body lines the twelve bodies are the **same multiset**: zero lines invented; only the fifteen markers and five formatter-collapsed blanks are not carried. Boundaries are **anchor strings, not line numbers**, so it survived a tree PRs 8–9 had edited. **`nlc query ast --json` over all 150 projects is byte-identical: 51,237,009 bytes.** **+69 lines** — twelve headers for one. `ColumnarParserKernels.tests.nl` deliberately keeps its name |
| `7b327f479` + `5a869e9db` | front door **1,317 → 1,314**, then the ownership repin | Zero additions, **three removals — two of them FALSE POSITIVES THE OLD IDIOM MANUFACTURED**: the NL905s sat under a guard the source already had, and `property.get_SetMethod() == null` **narrowed nothing**, because flow narrowing tracks a member read and cannot track a call. NL905 423 → 421, NL002 239 → 238; NL202/NL010/NL012/NL011/NL304 unmoved; 278 files carry a diagnostic, down from 279. `test-all-core.sh` is a reviewed DELIVERY row, so its row (**1,262 / 1,147 / `text-v1:e55605418fbdf21b`**) and the head moved in **both** keys → **`head-v2:e160ad289069605b`**; audit **25/25**. Both this edit and `c44d6206e`'s are **disjoint regions that survive the rebase**, so the row was measured at THIS tree |

**Measured at `5a869e9db`.** `Compiler.Core` **298,189 → 297,824**, net **−365** (−0 / −434 / +69). Front
door **1,314** — **strictly quieter across three PRs without adding a diagnostic or hiding one**. Estate
**9,621 / 0** and **129 native projects** as each commit reports them; `format --check` over Core clean.
**Nothing whole-gate (135 projects, IL verification, VS smoke) has been re-measured at this tip — the
gates are PENDING.**

**THE CAMPAIGN TOTAL, AND WHAT IT SAYS ABOUT THE AUDIT.** **PR A −906 · PR B −2,506 · PR C −365 =
`−3,777`** for audit PRs 1–10. **The audit estimated `≈20,400–24,800` lines overall and `~−18,000` for
PRs 1–10 alone.** Record it plainly: **the audit's line estimates were UPPER BOUNDS**, sized from name
shapes and census counts rather than from bodies. **W5, W6 and W7 were each re-measured and refused with
numbers** — W7 above; W1's `match` rewrite already declined in PR B (no `} else if` cascade in
`EmitExpressionCore`, and no statement-block `match` arm exists in 300k lines of N#); W6 (~−2,300) and W5
(~−600) are unstarted and should be read the same way. **What the idiom work bought is real and is not a
line count**: properties with a byte-identical assembly proving the equivalence and two gaps filed, the
first generic functions in the compiler, named node kinds, `for … in` over 842 loops, and a parser front
end that is twelve files instead of one concatenation. **THE SPEED LEVER IS THE SPLIT, NOT THE
COMPRESSION** — PR C is where that stopped being an opinion and became arithmetic.

**Also corrected here, and one conflict left OPEN.** (1) Both docs have said PR C converts `get_X()` at
**3,708** sites; **3,708 is the audit's W3 census** — measured 3,658, converted 3,544. (2) The PR B
record above says flatly *"no 140-assembly corpus"* and that the `140` in gate logs is a test-row count.
**PR C's commits name 140** ("the 140 assemblies of the examples and `tests/native` corpus are emitted
byte for byte as before") alongside the 150-project parse corpus. **Both cannot be right and this was not
resolved by rebuilding** (the tree is under gate): treat 120-vs-140 as **OPEN**, and have the next lane
print the count rather than inherit either number.

**THE `Compiler.Core` SPLIT — DESIGNED AND MEASURED, NOT STARTED.**
`census-briefs/FABLE-CORE-SPLIT-DESIGN.md` (untracked) extracted the graph from the tree rather than
assuming it.

- **Eight slices S0–S7 with sizes:** S0 `.Model` 88 files / 23,492 lines · S1 `.Syntax` 15 / 31,221 ·
  S2 `.Semantics` 144 / 79,062 · S3 `.Backend.Plan` 112 / 75,962 · S4 `.Backend.Emit` 11 / 33,135 ·
  S5 `.CodeIntel` 76 / 20,631 · S6 `.Tooling` 32 / 12,115 · S7 `.Driver` 87 / 23,136. **S2 and S3 must
  sub-split.**
- **The audit's cycle claim is wrong as stated.** It says the only genuine cycle is emitter ↔ planners.
  Under its own bucketing **fourteen of the fifteen subsystems are ONE SCC today** — only `formatter` is
  outside. At file level, 9 non-trivial SCCs, the largest **155 files / 129,989 lines (43.5% of Core)**.
- **But a file cycle only blocks the split when it crosses a slice boundary.** Buckets mapped 1:1 leave
  **601 upward refs (2.04%) in 110 pairs**; **51 file re-bucketings** take that to **69 refs (0.23%) in
  33 pairs**, each listed with a fix. A brute-force search over all 8! orderings confirms S0 → … → S7.
- **`internalsVisibleTo:` costs ZERO** — no slice needs it for another.
- **Predicted cycles: ≈13–14 s for the four leaves (S4–S7), ≈36–38 s for S2/S3, against ~2m 35s today**
  (`STREAM-DEV-EVIDENCE.md:13`, a filter matching nothing — build only). **`ColumnarIlEmitter.nl`, the
  heaviest file in the compiler at 30,528 lines, is in S4 — a leaf.**
- **The L7 prerequisite was verified from the targets and the emit task and it FAILS — twice.** (1) A
  reference assembly *is* produced but **is not one**: `SynchronizeReferenceAssembly` Cecil-rescopes the
  *implementation* assembly, stripping **no** method bodies and removing **no** non-visible members (the
  96 KB delta is the rewritten reference table, 2.2% of the file), degenerating to `File.Copy` when there
  are no reference owners. (2) Even a perfect one would not help: **`Sdk.targets:172`'s `Inputs` uses
  `@(ReferencePath)`**, whose identity for a project reference is the **implementation** assembly in
  `bin/`; `@(ReferencePathWithRefAssemblies)` is what C#'s `CoreCompile` uses and the N# task does not. A
  third, supporting finding: the **MVID is non-deterministic** (`deterministicIdProvider: null`), so
  `CopyRefAssembly` has nothing stable to compare.
- **The user therefore sanctioned R1–R3 FIRST** — reference-assembly-aware `Inputs`, deterministic MVID,
  a real reference assembly — **in flight on `census/sdk-incr`**. Also sanctioned: **compress first, then
  split** (why PRs 1–10 ran ahead of any carving); **a slower COLD build is accepted** (serial full build
  **53.5 s → 81.8 s**, eight MSBuild floors replacing one, parallel wall time ~60 s and roughly
  unchanged — **the split buys nothing on full builds and everything on the inner loop**); and the
  throughput control, which is done.
- **TWO OPEN USER DECISIONS, and nothing should be carved before they are answered.** **D-A** — DocQuery
  and Linter below or above CodeIntel (13 of the 33 residual references are this one question). **D-B** —
  what the compile-time bench measures after the split: keep a façade as the subject, or repin the corpus
  onto a named slice.

**The five gate-speed levers, and what each one actually bought.** From
`census-briefs/FABLE-TEST-SPEED-ANALYSIS.md`, in the order they landed:

- **L11** (`37115240`) — per-project timings in Step 3a. Free, and the prerequisite for judging L3.
- **L1** (`5438bde28`) — the compile-time bench ran three `nlc build`s of Compiler.Core (**382,887 ms**
  in the last recorded in-gate run) for a median the block then **refused to read**, because Step 3a's
  own load had already declined the judgement. `BenchGateRunCount` turns that one load reading into
  the run count: three when the timing half will be judged, **one** when it will not.
- **L2** (`c74158fa3`) — `src/NSharpLang.Compiler` and `src/NSharpLang.Playground` carry the ceiling
  `-1` (BLOCKED) and were each being **fully front-end compiled — all 551 Core files, about 4m14s of
  an 11m50s step — to produce a number the step does not count**, because `check` builds Core from
  source first and that build cannot succeed while Core reports 1,318. The block is now read off
  Core's own count in the same run and **no doomed build is started**. The day Core reaches 0 the
  guard stops firing on its own.
- **L4** (`1428e94b5`) — product-only and tests-included builds shared one `obj`, so each one's emit
  stamp evicted the other's and every flip cost a full re-emit (**133.07 s and 273.27 s** where a
  rebuild that finds its own stamp costs **0.58 s**). `NSharpExcludeTests=false` now writes to
  `obj/tests-included/`. **Caveat, carried from `643717ef0`: the gate and `dev.sh` build Core through
  the SEED SDK, so this bought nothing until the seventh reseed shipped it.**
- **L3** (`6e40ac705`, hardened by `94c7f4953`) — Step 3a's ~129 whole `nlc test` processes ran
  strictly one at a time. They now run under capped workers with a **pinned serial group that runs
  first**, each member for a named reason, replayed by the parent in **discovery order** so two runs
  still diff cleanly. Measured on the 10-core M4 in `9c0a12082`: **three parallel sweeps at 339 s,
  377 s and 486 s against a ~14m18s serial native half**, all three with identical counts.
  `94c7f4953` is the flake this exposed and fixed — `sdk-project-reference-boundary` failed 27/28
  because its per-row `dotnet pack` writes the SHARED `src/*/obj` and `src/*/bin`, so packs from
  three different projects overlapped; the feed is now packed **once per run, in the parent, before
  any worker exists**.

**Measured gate totals, and they are honest about the load.** At `eed29c71c`: non-VS **21m48s**, VS
**24m45s**. At `9ef0f5b32`: non-VS **19m11s**, VS **23m19s**. Against the **~33m / ~34m** pairs this
campaign was running at `0188fb5ef`, and the **42m40s / 37m58s** at `59c965af0`. Step 2d fell from
about 10m to **7m45s** and Step 3a to **8m30s**.

**Two throughput trips, recorded because they happened.** Step 2c compares against a baseline
measured **on an idle M4** and this box was building concurrently:

| gate | load at Step 2c | cells failed | worst |
|---|---|---|---|
| `345e7899a` non-VS | `{ 5.09 4.69 4.67 }` | 2 of 12 | `count-transitions` 64 **1.47×**, 4096 **1.40×** |
| `9ef0f5b32` VS, 1st | `{ 5.22 5.55 4.65 }` | 3 of 12 | `count-transitions` 4096 **1.44×**, 64 1.25×, `rolling-hash` 64 1.20× |
| `9ef0f5b32` VS, rerun | `{ 3.08 4.06 5.81 }` | **0 of 12** | `count-transitions` 4096 **1.00×** |
| `bea64ac92` non-VS, 1st | `{ 5.77 4.67 4.99 }` | 4 of 12 | `min-max-delta` 64 **1.45×**, 4096 1.35×; `parse-eight-digits` 64 1.42×, 4096 1.25× |
| `bea64ac92` non-VS, rerun | one-minute **1.92** before the gate | **0 of 12** | — |

**Three trips now, all Step 2c, all under a concurrent build — the instrument is the thing that keeps
failing, not the tree.** *(Superseded: this cursor previously recorded the same-run control as an OPEN
USER DECISION, "proposed and NOT done". It was sanctioned and **landed as `c44d6206e`**; the table above
is history, not a standing risk. See* The throughput gate now measures its own control.*)*

The `345e7899a` trip was **not rerun on its own**; it was folded into the `9ef0f5b32` gate, which
covers the same tree plus two commits. The VS rerun's own `load-before-vscode-rerun.txt` reads
**1.87** one-minute; the gate's Step 2c, a few minutes later, printed **3.08**. Both are written down
because the one-minute number before the gate is not the number the gate judged on.

**NU5026 had TWO causes and both are fixed.** (1) **The SDK's own default.** `EmitNSharpIlAssembly`
has no symbol writer, so an N#-SDK project's output holds a `.dll` and **no `.pdb`** — but
`Microsoft.NET.Sdk.props` defaults `DebugType` to `portable`, the common targets put the `.pdb` into
`@(DebugSymbolsProjectOutputGroupOutput)`, and NuGet hands it to `PackTask`, which fails for a file
the compiler never claimed to write. `dotnet pack` of any N#-SDK project therefore worked **only when
the caller repaired the project's declaration from the command line**. `e85a4fc2d` (equivalent to
`census/ci2`'s `46f8644e9`) makes the project declare the truth: `DebugType` is read during
EVALUATION, so it is set in `Sdk.props` **before** the base SDK import, with a `debugType:` key in
`project.yml` for the day the emitter gains a symbol writer. (2) **The C# fixture.**
`scripts/lib/packages.sh` passes `-p:DebugSymbols=false -p:DebugType=None` for **both** compiler
packages; `tests/NSharpLang.IntegrationTests` passed them for `Compiler.Core` and **not** for
`Compiler`, and that one plain `dotnet pack` is where CI stopped.

**The last C# assertion project is gone (`f8deff31a`).** `tests/NSharpLang.IntegrationTests` —
**576 lines across 3 `.cs` files** (`ToolchainTests.cs` 337, `ToolchainFixture.cs` 170,
`DockerFactAttribute.cs` 69) — is deleted, its sln entry with it, and
`tests/native/installed-toolchain-integration` replaces it. **`tests/` holds no C# at all.**

**The new project's row split, MEASURED, because the number in circulation was the OLD project's.**
The gate prints `Passed: 14, Failed: 0, Skipped: 13, Total: 27`. That is **27 rows = 13 Docker-gated
+ 14 ungated**, not "12 + 15": the C# `ToolchainTests.cs` carried **12** `[DockerFact]` rows and
`InstalledToolchain.tests.nl` carries **13**, while `ToolchainCommandContracts.tests.nl`'s **14**
ungated rows hold everything about the Docker half that is not the daemon — the argv of every
`docker` invocation, the pack/publish command lines and the Dockerfile's own staging.

**Six language slices landed, all under the standing rule "no compatibility shims".**

| decision | spelling | commit |
|---|---|---|
| D5 exception filters | `catch e: T when cond`, a **real CLR filter** — the guard runs before the stack unwinds | `c308ef4a4` |
| D3 `in` parameters | large struct passed by read-only reference instead of copied | `f661a127a` |
| `file` REMOVED | gone from the lexer in both directions; `Modifiers.File` (32768) **deleted**, not left set by nothing | `129430505` |
| D11 camelCase types package-private | a top-level camelCase type is now emitted `assembly`, the way nested types and members already were | `129430505` |
| `type` demoted to CONTEXTUAL | a keyword at exactly one production (`type Name = Underlying`), an ordinary identifier everywhere else | `e86630495` |
| D1 explicit interface implementation | `func IEnumerable.GetEnumerator(): IEnumerator`; **NL345–NL349**; catalog 108 → 113 codes | `9ef0f5b32` |

**Language gaps that remain, each REFUSED with a named decline rather than mis-emitted.** A **generic
interface METHOD** (a generic slot's MethodImpl bits are decided from name and arity before the
signature exists), an **explicit EVENT** (the grammar has no `add`/`remove` accessors), and a
**`static` member** (no virtual slot to name). Separately, **EXT-SOURCERECV**: an extension-method
call whose receiver is a SOURCE type — `bag.Count()` — does not bind, while the static spelling
`Enumerable.Count<string>(bag)` does. `FindClosedImplementation` reads the receiver's interfaces by
reflection and a `TypeBuilder` answers nothing before `CreateType`. Same family as the wave-12
`OfType`/`Cast` finding; filed in `census-briefs/CLI2-COMPILER-BLOCKERS.md` with the measured
declines and a minimal repro, and it needs its own pass.

**Seed fingerprints.**

| seed commit | packed source | Sdk | Runtime | ownership head |
|---|---|---|---|---|
| `03f02b764` (seventh) | `eed29c71c` | `39e0ecd0…` | `a8d30e07…` | 25/25 |
| `bea64ac92` (eighth) | `9ef0f5b32` | `d8b6e1c2e9bf4e3f313be645462fb50cd9f72b8a990c8649f6d5bafe111d5cc4` | `32fa51c71279e0fe24e55e56f4791ee33c8f956a56d43ea545562bc331fb69de` | `head-v2:48628c3d8a182bcb` (25/25) |

**Measured at the `9ef0f5b32` gate.** Estate **9,621 rows, 0 failed**. Front door **1,318 diagnostics
(at the ceiling)**, Build.Tasks **0**, both BLOCKED projects reported without the build. Step 3a
**135 projects** (11 serial, then 124 under up to 6 workers) / **4,867 rows** — 4,853 passed, 0
failed, 14 skipped, of which 13 are the Docker rows. IL verification **83 N# assemblies**, no new
errors against the baseline. *(The `9ef0f5b32` commit message's "129 projects / 4,821 rows" and
"ilverify 107 assemblies" were measured on that lane's own base, not on this combined tree; the
combined gate logs are the numbers above, and the `ilverify` line reads 83 here and 82 at
`eed29c71c`.)*

**Remaining production C#, re-measured in this worktree at `bea64ac92`** with
`find <project> -name '*.cs' -not -path '*/obj/*' -not -path '*/bin/*' | xargs wc -l`:

| Project | C# lines | Files |
|---|---:|---:|
| `src/NSharpLang.Runtime` | 861 | 4 |
| `src/NSharpLang.Playground.Wasm` | 71 | 2 |
| `src/NSharpLang.Cli` | 25 | 1 |
| `src/NSharpLang.TestHost` · `.LanguageServer` | **0** | **0** |
| `tests/` (all) | **0** | **0** |
| **total (production)** | **957** | **7** |

**Unchanged at 957.** Runtime: SimdReductions 472 · Result 187 · Union 149 ·
NSharpEventSubscription 53. Wasm: PlaygroundExports 62 · Program 9. Cli: `Program.cs` alone.
*(`editors/visualstudio/` holds a further 359 lines of C# across 4 files — a VS extension host, not
part of the compiler or toolchain floor, and never counted in the 957.)*

**Lanes in flight.** `census/core-b` is **DONE** — its PRs 5–7 are compression PR B above.
`census/core-c` is **DONE** — its PRs 8–10 are compression PR C above, landed at `5a869e9db`.
`census/throughput` is **DONE** — the same-run control, landed first as `c44d6206e`.
`census/sdk-incr` carries **R1–R3** from the split design's §3.4 — the prerequisites the user
sanctioned before any slice is carved. **Building as this was written; nothing is claimed for it.**
*(Superseded note, kept because the numbers travelled: this paragraph used to say `census/core-c` was
building and converted `get_X()` at 3,708 sites. 3,708 is the audit's census; measured 3,658,
converted 3,544.)*

**Still OWED at `5a869e9db`.** (1) **Gates at this tip** — **PENDING**, running in an isolated copy as
this was written; until they are in, the throughput control and PR C are *landed on the branch* and
*not gate-verified together*. (2) **Rendered visual IDE verification** — unchanged, five waves old;
the only successful extension reload remains the PRE-FLIP one at `2b9271828`, which built a C#
server. (3) **The rest of the `Compiler.Core` compression** — PRs 1–10 have **all** landed (A, B, C)
for a measured **−3,777**; **W6 (`Try/out`, ~−2,300) and W5 (bidirectional tables, ~−600) are
unstarted**, L5–L10 with them, and the `match` rewrite is **declined with a reason**, not pending.
**Every remaining audit line estimate is an upper bound** — that is what A, B and C measured.
(4) **The `Compiler.Core` split** — designed and measured, **not started**; **R1–R3 must land first**
(in flight) and **D-A / D-B are open user decisions**. (5) **Runtime / Playground.Wasm / the Cli
floor** — still open user decisions: **Cli 25, Runtime 861, Playground.Wasm 71** (957, unchanged),
plus **`editors/visualstudio/` 359** across 4 files, never inside the 957 and the **lowest priority of
anything here**. (6) **The 120-vs-140 corpus-assembly count** — OPEN; print it, do not inherit it.
(7) ~~**The throughput gate's baseline**~~ — **DONE**, landed as `c44d6206e`. *(The previous list's
item 2, gates on the eighth seed, is DISCHARGED — see the table above.)*

**Nothing in this wave completes the migration, and this cursor makes no such claim.** What is now
true that was not true at `59c965af0`: CI is green and has stayed green, the last C# test project is
gone, the gate runs in roughly half the time (**18m28s / 19m40s** against **42m40s / 37m58s**), six
language slices the audit asked for have landed, **three compression PRs have taken a measured
`−3,777` lines out of `Compiler.Core` and in doing so established that the audit's 20–25k estimate was
an upper bound and the split is the real speed lever**, and **the throughput gate measures its own
control, so gates no longer require pausing lanes** — only the compile-time bench's timing verdict
still needs load < 2 to be judged. **The toolchain floor has not moved, the split has not started, the
gates at this tip are still running, and the visual IDE proof is still owed.**

### Census wave 17 — superseded cursor (2026-09-22)

**Tip.** Wave 17 is integrated, **pushed, gated and reseeded twice** through `59c965af0` on
`census/merge`, which **equals `origin/systems-language`**. **Nine commits** since the wave-16 docs
tip `9a513d053`; whole-range diff **207 files, +1,152 / −16,507**, of which 170 files and 16,342
deleted lines are the evidence prune — the **product** delta is **37 files, +1,152 / −165**. The
integration checkout is clean. **TWO bootstrap seeds were published**: `6cab15e2f` (packed source
`0188fb5ef`) and `59c965af0` (packed source `f3b4884ad`).

**THE HEADLINE: GITHUB ACTIONS `Build` HAD BEEN RED SINCE 2026-09-13 AND NOTHING LOCAL COULD SEE
IT.** Last green `e9ca730b6`, 2026-09-11. Culprit `cf9e0a7ab` (Playground converted to N#): `Sdk.props`
defaulted `OutputType=Exe` whenever `obj/project.g.props` was absent — which is always on a clean
checkout — so `dotnet workload restore src/NSharpLang.Playground.Wasm/...` hit **NETSDK1150** before
a single N# file compiled. **Root missed it for eleven days for two reasons, both ours: no local gate
builds `Playground.Wasm` (`test-all-core.sh` builds `NSharpLang.Playground`, not `.Wasm`), and
nobody looked at Actions after a push.** Fixed at `246b53db9`.

**No toolchain floor moved this wave.** CLI 25, Runtime 861, Playground.Wasm 71 — **957 lines,
unchanged.** The **rendered visual IDE proof is still owed**; the only successful extension reload
remains the PRE-FLIP one at `2b9271828`.

| Required step | State | Receipt |
|---|---|---|
| CLI / TestHost / LanguageServer conversion | **UNCHANGED — all three COMPLETE** (wave 16) | `c1edbad92`, `0ddb69807` |
| Playground / Runtime / Wasm-hosting | **STILL NOT STARTED**; open user decision | `FABLE-REMAINING-OWNERS-ASSESSMENT.md` (untracked) |
| Compiler blockers, round 13 | **4 LANDED** | `273941c7c`, `83ed2402b`, `383be97f8`, `d87083943` |
| Gates at `0188fb5ef` | **both PASS**, first try (32m58s / 34m05s); pushed | `evidence/combined-0188fb5ef/` |
| Fifth reseed (packed source `0188fb5ef`) | **SUCCESS** — estate 9,584/0 | `evidence/reseed-0188fb5ef/reseed.log` |
| Gates on seed commit `6cab15e2f` | **both PASS** (32m52s / **39m39s**); pushed after transient GitHub timeouts | `evidence/seed-6cab15e2f/` |
| CI root-cause + fix | **LANDED** — evaluation-time `outputType` read + offline contract test | `246b53db9` |
| Evidence prune | **LANDED** — 170 files, 16,342 text lines + 52 PNGs | `f3b4884ad`; archive `evidence/pruned-from-repo-6cab15e2f/` |
| Gate at `f3b4884ad`, non-VS | **PASS** 43m41s under load | `evidence/combined-f3b4884ad/product-non-vscode.log` |
| Gate at `f3b4884ad`, VS | **FAILED — throughput ONLY** at load 5.52; 36 smoke passing | `evidence/combined-f3b4884ad/product-vscode.FAILED-throughput-under-load.log` |
| Sixth reseed (packed source `f3b4884ad`) | **SUCCESS** — estate 9,584/0; CI step reproduced locally | `evidence/reseed-f3b4884ad/` |
| Gates on seed commit `59c965af0` | **both PASS** (42m40s / 37m58s); pushed | `evidence/seed-59c965af0/` |
| Actions run `35806417973` | **STILL RED** — 9 steps green, NU5026 at the integration tests | `gh run view 35806417973` |
| Rendered visual IDE proof | **STILL OWED** | never produced |

**Round 13, four commits.** `273941c7c` is **lsflip-1**: `ColumnarLambdaPlacementPlanner`'s two doors
onto the same static-lambda placement disagreed about `CurrentStructForBody`, so a static helper body
carried an instance-context marker and `ColumnarDirectCallPlanner.TryEmit` read the pair as the
contextual-lambda preflight frame and yielded the whole call to the legacy residual; now one arm over
`enclosing ?? staticOwner`. `83ed2402b` adds **analyzer NL308** for a non-friend touching a
reference's `internal` member, asked after resolution MISSES and before NL303, with the emit-time
`NL103` backstop now **asserted** because `<Project Sdk="NSharpLang.Sdk" />` runs no analysis at all.
`383be97f8` makes `for type in values` report **one** NL109 naming the reserved keyword instead of
fifteen cascading diagnostics. `d87083943` adds `tests/native/template-project-smoke` — every
`templates/*/` project **and** every `nlc new` scaffold built, because `templates/` and
`NewCommandKernels` are two different bodies of truth; it caught a wrong package-version rule;
**corpus pin 153 → 154**. `0188fb5ef` corrects a marker rather than a defect: the inlined
`configureServer` body now emits for every line but
`initializedServer.TextDocument.PublishDiagnostics(...)`, which is a **different** defect, filed
**lsflip-6**.

**Seed fingerprints.**

| seed commit | packed source | Sdk | Runtime | ownership head |
|---|---|---|---|---|
| `6cab15e2f` | `0188fb5ef` | `2962f090…` | `d8e09b15…` | `head-v2:08bae52e0067962f` (25/25) |
| `59c965af0` | `f3b4884ad` | `86e0d74e…` | `23f95c37…` | `head-v2:36fb118ce3eaba38` (25/25) |

**The prune, `f3b4884ad`.** `artifacts/` (81 force-added files) and
`systems-language-closeout/decodes/` (89 dated records) are evidence, not product; **nothing in the
build, the gate or any test read them** — `test-all.sh` excludes `artifacts/` from the isolated tree
in both its rsync and its tar arm, and a per-file grep over all 81 paths found zero code readers.
**104 markdown links across 11 files** were de-linked to backticked filenames, preserving every name.
**`ownership-audit` 25/25 with NO repin, by construction**: `artifacts` is a `ShouldSkipDirectory` and
`.md` hits `Classify`'s `Ignored()` arm, so every touched path was outside the audited set;
`codeEpochFileCount` stays 223. All 170 files archived to `evidence/pruned-from-repo-6cab15e2f/`
**before** deletion.

**The VS gate failure at `f3b4884ad` was the throughput gate and nothing else.** Step 2c printed
`load average { 5.52 5.35 4.97 }, 10 cores`; **9 of 12 cells** failed a 1.20× tolerance (worst 1.45×,
`count-transitions` 4096) against a baseline measured **on an idle M4**. Everything downstream was
green in the same run — estate 9,584/0, **36 VS Code smoke passing (41s)**, 80/80 assemblies
IL-clean. Pushed on the non-VS pass because the change is file deletion and markdown editing and
cannot move a throughput number.

**CI state at the tip.** `35806417973` at `59c965af0`: workload restore, build, formatting, native
tests, ownership audit and the whole `ilverify` job **PASS**; it fails at **`Installed toolchain
integration tests`** with `NU5026 … Compiler.pdb … not found on disk` — `dotnet pack` of the N#-SDK
projects emits no PDB. A fix is in flight on `census/ci2` and **needs a SEVENTH reseed to reach CI**,
because the behaviour lives in the packaged SDK. **And `Build` triggers only on push/PR to `main`
(`on: push: branches: [main]`, `pull_request: branches: [main]`) — every run in the listing is PR
#190. A PR targeting `systems-language` gets NO CI**, which collides directly with the decision below
to split #190 into PRs against `systems-language`.

**PR #190's size, measured at `59c965af0`.** `gh pr view 190`: **+749,132 / −227,571 over 2,672
files**, base `main`, opened 2026-08-22. *(A +765k/−228k / 2,841-file figure was circulating; it
predates the prune.)* `Compiler.Core` is **299k source (220k code)** + **237k estate tests** replacing
**81k C#**. `census-briefs/FABLE-COMPILER-CORE-AUDIT.md` attributes the 2.7× to **~52%
architecture/redundancy, ~35% verbosity, ~10% migrated, ~5% new capability**, finds **near-zero use of
`match`, interfaces, generics, unions and lambdas**, and names **five compression levers ≈20–25k
lines**. `census-briefs/FABLE-TEST-SPEED-ANALYSIS.md`: **the gate compiles `Compiler.Core` seven
times = 69% of wall**, while **the 9,584-row estate runs in 15 s**; levers L1/L2/L3/L4/L7.

**User decisions, 2026-09-22.** Process: **split PR #190 by worktree into PRs targeting
`systems-language`**; remove `artifacts`/`decodes` (done); make `Compiler.Core` **idiomatic N# and
compress it**; **fast, independently testable slices** only. Language, under the standing rule
**"existing code doesn't matter, not in production — no compatibility shims"**: **D1 explicit
interface implementation ADDED** (`func IEnumerable.GetEnumerator(): IEnumerator`); **the `file`
keyword REMOVED entirely** and **`type` demoted to contextual**; **D3 `in` parameters ADDED**; **D5
exception filters ADDED**; **D4 `volatile` NOT added**; **D6 attribute targets and generic attributes
NOT added**; **D11 camelCase TYPE names are package-private (the Go rule), emitted `assembly`**.

**Lanes in flight.** `census/lang` (the language features), `census/speed` (the gate levers),
`census/ci2` (NU5026), and **PR #191** (`census/core-a`): estate row namespacing + three owner
extractions, **net product N# −906 lines**, front door **1,340 → 1,318**, rows 9,584 → 9,591,
**awaiting its gate**.

**Remaining C#, and the project the docs had never counted is GONE.** Production is unchanged at
**957 lines** — Runtime 861, Playground.Wasm 71, Cli 25. The CI step `Installed toolchain integration
tests` used to run **`tests/NSharpLang.IntegrationTests/IntegrationTests.csproj`**, a **C#** xUnit
project of **576 lines across 3 `.cs` files** (`ToolchainTests.cs` 337 with 12 `[DockerFact]` rows,
`ToolchainFixture.cs` 170, `DockerFactAttribute.cs` 69) plus `Dockerfile.toolchain`. That project is
**deleted**, its sln entry with it, and both workflows now run
**`tests/native/installed-toolchain-integration`** through `nlc test`. `tests/` holds **no C# at
all**. The conversion also fixed the NU5026 this step was failing on: the C# fixture repaired only
one of the two compiler packages, while `scripts/lib/packages.sh` repairs both.

**Still OWED at `59c965af0`.** (1) **Rendered visual IDE verification** — unchanged, four waves old;
the only successful reload was at `2b9271828`, which built a **C#** server. (2) **A green Actions
run** — needs the NU5026 fix and a seventh reseed. (3) **CI on `systems-language` itself**, or the
split PRs merge blind. (4) **The `Compiler.Core` compression** — audit written, one slice open, four
levers unstarted. (5) **Runtime / Playground.Wasm / the Cli floor** — still open user decisions.

**Nothing in this wave completes the migration, and this cursor makes no such claim.**

### Census wave 16 — superseded cursor (2026-09-22)

**Tip.** Wave 16 is integrated, **pushed, gated and reseeded** through `5723c1002` on `census/merge`,
which **equals `origin/systems-language`** (pushed 2026-09-22 11:17:53 −0500, per
`git reflog show origin/systems-language`). **Twenty commits** since the wave-15 docs tip
`eadb060a8`; whole-range diff **148 files, +8,467 / −4,823**. The integration checkout is clean.
**A new bootstrap seed WAS published** — `2b9271828` republishes the two-pass seed packed at source
`72d33fb49`, superseding `407b43f9b`.

**THE HEADLINE: `src/NSharpLang.LanguageServer` IS AN N#-SDK PROJECT WITH ZERO C#.** `0ddb69807`
turned 31 `.cs` files (4,321 lines) into 31 `.nl` files (4,244 lines at the tip); the csproj is the
single line `<Project Sdk="NSharpLang.Sdk" />`.

| Required step | State | Receipt |
|---|---|---|
| CLI owner conversion | **COMPLETE to its floor** — 1 file, 25 lines (`Main` + `GetVersion`) | wave 15: `c1edbad92`, `dc3085766` |
| TestHost | **COMPLETE** — N#-SDK, 6 `.nl` / 1,184 lines / **0 C#**, CLI-only reference | wave 15: `c1edbad92` |
| **LanguageServer conversion** | **COMPLETE — 31 `.cs` → 31 `.nl`, ZERO C#** | **`0ddb69807`**, markers `6ff883278` |
| LanguageServer lane 6 (pre-flip) | **LANDED** — C# 4,356 → 4,321 | `ca5689f61`, `88b15c3f2` |
| Compiler blockers, rounds 8–12 | **12 LANDED**; round 10 diagnosed then **reverted, net zero** | `1e1c4c787` … `5723c1002`; tag `archive/census/blockers10` |
| Playground / Runtime / Wasm-hosting | **NOT STARTED**; assessed, scope is an open user decision | `FABLE-REMAINING-OWNERS-ASSESSMENT.md` (untracked, and two waves stale) |
| Gates at `ac12d9302` | **both PASS**, VS on the **second** attempt (throughput) ; pushed | `evidence/combined-ac12d9302/` |
| Gates at `b4c9ae356` | **both PASS**, first try; pushed | `evidence/combined-b4c9ae356/` |
| Gate at `3383679ee` | **FAILED** — `sdk-emit-path-parity`, a **test-isolation** defect | `evidence/combined-3383679ee/product-non-vscode.FAILED-parity-isolation-at-3383679ee.log` |
| Gates at `72d33fb49` | **both PASS** after the isolation fix; pushed | `evidence/combined-3383679ee/at-72d33fb49/` |
| Fourth real reseed (packed source `72d33fb49`) | **SUCCESS, first try** | `evidence/reseed-72d33fb49/reseed.log` |
| Gates on seed commit `2b9271828` | **both PASS**, first try; pushed | `evidence/seed-2b9271828/` |
| Gates at `6ff883278` | **both PASS**, VS on the **second** attempt (throughput); pushed | `evidence/combined-6ff883278/` |
| Gates at `5723c1002` | **both PASS**, first try; pushed | `evidence/combined-5723c1002/` |
| Extension reload | **SUCCEEDED at `2b9271828` — which is PRE-FLIP (built a `.cs` LanguageServer)** | `evidence/seed-2b9271828/reload-extension.log` |
| VS Code smoke on the flipped server | **36 passing**, at `6ff883278` and `5723c1002` | `evidence/combined-{6ff883278,5723c1002}/product-vscode.log` |
| Rendered visual IDE proof | **STILL OWED** | never produced |
| Converter census at the new tip | DONE | `evidence/combined-5723c1002/converter/RECEIPT.md` |

**What IS complete, stated plainly.** The CLI is N# except a **25-line `Main`/`GetVersion` entry
point**; **TestHost is N#** (6 `.nl`, 1,184 lines, 0 C#); **the LanguageServer is an N#-SDK project
with zero C#**. Those three were the campaign's named toolchain targets and they are done.

**NO COMPLETION CLAIM for the overall migration.** **957 lines of production C# remain**, measured
in the worktree at `5723c1002` with
`find <project> -name '*.cs' -not -path '*/obj/*' -not -path '*/bin/*' | xargs wc -l`:

| Project | C# lines | Files | at `f59f486a8` |
|---|---:|---:|---|
| `src/NSharpLang.LanguageServer` | **0** | **0** | 4,356 / 31 |
| `src/NSharpLang.Runtime` | 861 | 4 | 861 / 4 |
| `src/NSharpLang.Playground.Wasm` | 71 | 2 | 71 / 2 |
| `src/NSharpLang.Cli` | 25 | 1 | 25 / 1 |
| `src/NSharpLang.TestHost` | **0** | **0** | 0 / 0 |
| `.Playground`, `.Compiler`, `.Compiler.Core`, `.Build.Tasks`, `.Sdk` | 0 | 0 | 0 |
| **total** | **957** | **7** | 5,313 / 38 |

LanguageServer is now **31 `.nl` / 4,244 lines**. Runtime: SimdReductions 472 · Result 187 · Union
149 · NSharpEventSubscription 53. Wasm: PlaygroundExports 62 · Program 9. Cli: `Program.cs` alone.
**Each of the three surviving corpora is blocked on a USER DECISION, not on the compiler** — the
ratchet's `separate-campaign` marking, the `[JSExport]` source-generator boundary, and the
`typeof(Program).Assembly` constraint respectively.

**The flip (`0ddb69807`) — 77 files, +4,516 / −4,591, a net deletion.** `project.yml` carries the
two package references at the versions the csproj pinned (`OmniSharp.Extensions.LanguageServer
0.19.9`, `Serilog.Extensions.Logging.File 3.0.0`), the `project:` reference to the compiler, the
package metadata and `internalsVisibleTo: [Tests]`. **No packaging change was needed**: the project
still produces `LanguageServer.dll` at the same path, so the VS Code packaging step,
`scripts/reload-vscode-extension.sh`, the gate's Step 2, the three native projects with a `dll:`
reference and the toolset publish are all unchanged — **re-measured independently** during the
converter census, whose `convert-all.sh` passes that exact directory as a `--ref` and emitted no
missing-root warning for it. **THE WIRE IS THE CONTRACT:** the 46-request-shape LSP stdio probe plus
the `initialize` capabilities, run 3× against each server, **all six payloads hashing `db439003…`
after ONE normalisation** — the order of per-document groups in a `workspace/symbol` answer, read
off a `ConcurrentDictionary` and varying run-to-run **on both servers** (2 of 3 C# runs agree with
2 of 3 N# runs; the odd ones out are one of each). No row, range, kind, sort text or diagnostic
differs. **The friend-grant fixture's subject was REWRITTEN, not weakened** — N# emits every type
and field CLR-public, so the three C# subjects assert nothing; the new subject is the one shape an
N# grant does withhold, **`WorkspaceSymbolHandler.matchesQuery`** (camelCase → CLR `assembly`, on a
public type), with `SemanticTokensHandler.legendIndex` beside it so the fixture is about the rule.
All **27 rows keep their meaning**, 27/27 at the tip, exactly one `InternalsVisibleTo("Tests")` row
emitted. Ownership head repinned **`ddb7556f3b6dd32a` → `314c6dd166f22229`**, audit 25/25.
**Two figures do NOT belong to this flip**: there is **no 500-cycle stress run and no RSS
comparison** for it — 500× is `census-async-lambdas` (blockers12) and the 8 MB/12 MB RSS is the
TestHost lane's. The flip lane has no stress or memory measurement at all.

**Compiler blockers, rounds 8–12 — twelve landed, one round reverted.** `1e1c4c787` **a generic
interface METHOD can be implemented implicitly** (`ILogger.Log<TState>`) by unifying the two
type-parameter lists **by position** — and **ARITY IS NOW PART OF THE MATCH, unchecked before**: a
slot `void Ping<T>()` and a declaration `func Ping()` agreed on everything comparable, so a
MethodImpl row was written naming a method the class does not have and the type **emitted then
failed to LOAD** (new `census-generic-interface-method`, 6; **this closes what wave 15 called the
newest and narrowest open blocker**); `4180f4498` **the formatter keeps `{{` literal** — it could
not round-trip `$"a {{b}} c"`, turning a printable brace into a HOLE, and **a formatter may not
change what a program means** (the estate row asserting the old output **replaced, not relaxed**);
`f598dbd50` **a reference `??` inside an argument gets a type** — `hash.Add(text ?? "")` declined
while `hash.Add(text)` emitted, and **the argument had no TYPE**, because the v3 conditional arm was
written `dup; brtrue; pop; …` and `pop` is an opcode a v3 plan throws on; it also widened the v3
validator, which **was narrower than the CIL it writes** (ECMA-335 III.3.17: `brtrue`/`brfalse`
test an object reference against null too); `7bb100ee7` **a `test` block lowers against the
framework the project chose** — `testFramework: nunit` plus one `test` block **could not build**
(new `census-nunit-test-blocks`, 3; corpus pin 147→148); `92575231d` **12 N# files outside the
gate's four format scopes brought to canonical form**, closing that standing item; `6900281ac`
splits the generic interface-slot estate row; `ac12d9302` asks the typed table whether it holds the
name rather than `must`-unwrapping a nullable kind; `7b11fff2e` **a two-deep property read in an
argument** (`hash.Add(p.StartInfo.FileName)`); `c8dd1aa69` **a referenced static called in a
lambda** (`Math.Clamp(Width(v), 0, ceiling)`); `b4c9ae356` **NL907 stops advising a change that
declines the build** — the analyzer was the half that was right, **measured, not assumed**;
`3383679ee` **one owner for what a reference path loads**; `72d33fb49` makes the new parity row's
restore hermetic; `20cc1d84e` + `5723c1002` **NuGet resolution**; `4a778ae47` **a lambda in a static
body gets the type it was written in**.

**Round 10 was REVERTED — net zero, and the diagnosis is the durable part.** Tag
`archive/census/blockers10` holds three commits off `b4c9ae356` (`271630d5c`, `5b7b472da`,
`997b74645`); the third reverts the first two, **the tag's diff against its base is empty**, and the
branch is **not an ancestor of the tip**. Reason, from the revert: *the load-context parity fix
breaks the seed self-host.* **A green revert is a result; do not treat the round as wasted.**

**Round 11's finding — `nlc build` and `dotnet build` gave two answers from the same bits.**
`builder.AddFile(logPath)` emitted through one door and declined as unmodeled through the other.
**The reference set was never the subject: what divided them is which LOAD CONTEXT each reference
landed in, and the direction is the opposite of the obvious one.** `TryLoadExactIdentityAssembly`
called `Assembly.LoadFrom`, which **places** an assembly in the default context. Under MSBuild a
package whose simple name the host also carries (`Microsoft.Extensions.Logging`) is refused there on
identity and lands in the compiler's owned context — consistent with the project; a package whose
simple name the host does **not** carry (`Serilog.Extensions.Logging.File`,
`OmniSharp.Extensions.LanguageServer`) is **TAKEN** by the default context and resolves its
dependencies from MSBuild's own 10.0.0 build of every shared name. So `AddFile`'s `this` was the
**host's** `ILoggingBuilder` while the receiver was the project's. Under the standalone CLI the
default context carries only the compiler, so everything was consistent. The rule is now in one
place: **THE DEFAULT CONTEXT IS CONSULTED ONLY FOR AN IDENTITY IT ALREADY ANSWERS FOR, AND IS NEVER
ASKED TO TAKE THE PROJECT'S FILE.** New `tests/native/sdk-emit-path-parity` — the
**sdk-emit-path-parity contract** — compiles one project through both doors and compares.

**Round 12's finding — a rule got wrong, then measured.** `20cc1d84e` implemented **nearest-wins**
(order of the list had been deciding the answer). `5723c1002` found that wrong, and **the
`nsharp-webapi` template is what said so** (`AddSwaggerGen` not modeled). Measured against the
10.0.105 SDK: two transitive occurrences of `Microsoft.OpenApi` at depths 3 and 2 resolve to
**1.6.22** (the higher), while adding a **direct** 1.6.17 resolves to **1.6.17 with NU1605**. So
**distance decides nothing between transitives — a declared dependency version is a MINIMUM, so
satisfying every edge means taking the HIGHEST; distance decides only DIRECT-ness, and a direct
reference wins even when it is a downgrade.** `tests/native/nuget-resolution-fidelity` pins all four
propositions **each measured against `dotnet restore`**, including the **install-markers** row:
NuGet looks for install markers beside the content, and a directory holding only extracted files is
**invisible** to `dotnet restore`, which answers NU1101.

**The CS0436 fix is in and the warning is still 2, by design.** `4a778ae47` closed the door that
created `NSharpLang.Cli.Program` and `NSharpLang.Cli.Commands.Program` in the emitted `Compiler`
assembly — each declaring two `<Lambda>_N` methods and nothing else, and **two referenced assemblies
in that state make the name unusable outright (CS0433)**. But `Compiler` is built by the **pinned
bootstrap SDK**, so **the warning clears only against a republished seed**. Measured at this tip
during the converter census: still **2 CS0436**, at `Program.cs(19,23)` and `(22,23)`. **Do not
record this closed until a post-`4a778ae47` seed measures 0.**

**Gate history — six rounds, four failures, all diagnosed.** `ac12d9302` non-VS PASS
(`EXIT=0`, 37m35s, cache `6d94e09ac0f8b0c9`), VS **FAILED** `EXIT=1` at throughput load
`{ 4.23 4.51 3.99 }` — `FAIL: 12 cells, 2 failed`: `count-transitions`/4096 **1.21x** and
`parse-eight-digits`/64 **1.23x** (`count-transitions`/64 was 1.17x and passed) — rerun clean
(`EXIT=0`, 34m35s, cache `7f0077b2b1a9c8b9`, `count-transitions` 0.95x/1.01x); pushed 19:13:19.
`b4c9ae356` both PASS first try (33m16s / 34m02s, caches `b3368207806bf445` / `7807315791e65e53`);
pushed 00:43:55. **`3383679ee` non-VS FAILED, `EXIT=1` — a REAL defect, and not in the compiler**:
the brand-new `tests/native/sdk-emit-path-parity` row **1 total / 0 passed / 1 failed** with
`restore of the parity sample failed with exit 1: … error NU1101: Unable to find package
Microsoft.Extensions.Logging`. **The fixture, not the product, was wrong** — it assumed the
repository already references everything the sample names, which held in a developer worktree only
because `NUGET_PACKAGES` was unset and `~/.nuget/packages` had accumulated every version anyone ever
restored; the gate's own cache holds exactly what `dotnet restore` of this repository resolves, and
**nothing here references `Microsoft.Extensions.Logging` directly — the language server reaches it
through OmniSharp and Serilog**. `72d33fb49` made it hermetic, both gates PASS (33m47s / 35m02s);
pushed 05:07:58. `2b9271828` (seed) both PASS first try (32m20s / 33m17s); pushed 06:40:33 — **and
unlike the previous seed it broke nothing.** `6ff883278` non-VS PASS, VS **FAILED** at load
`{ 3.72 3.97 3.81 }` — `FAIL: 12 cells, 3 failed`: `count-transitions`/64 **1.24x**, /4096
**1.26x**, `min-max-delta`/4096 **1.22x** — rerun clean (33m54s, **same cache key**
`34ccd6280142ac5d`, 0.95x/1.01x); pushed 10:08:31. `5723c1002` both PASS first try; pushed 11:17:53.

**On the throughput cell — state it precisely.** Three VS-enabled failures across this wave and the
last were all the Systems Throughput Gate, `count-transitions` implicated in two of three. **Load
alone does NOT predict it:** `6ff883278` failed at 3.72 while the seed gate **passed at 3.93**, and
the cell measures 0.95x / 1.00–1.01x dead flat in every clean run. The honest statement is **not**
"it trips above load N" but: **this is a wall-clock measurement with a 1.20x tolerance against a
baseline taken on an idle Apple M4, and it is not robust to concurrent work.** Every failure cleared
on rerun with an unchanged tree — once reusing the same cache key, which is the tree saying so.
**Do not run other work during a gate.**

**Fourth real reseed — SUCCESS first try**, `evidence/reseed-72d33fb49/reseed.log`, `EXIT=0` (the
identical log is also filed at `evidence/seed-2b9271828/reseed.log`). Both stages **Build succeeded,
0 Warning(s), 0 Error(s)** (52.94s, 53.36s); `Pinned bootstrap SDK and runtime verified` at **both**
stages; estate **`Failed: 0, Passed: 9568, Skipped: 0, Total: 9568`**, 15 s. Published seed hashes
(`bootstrap/SHA256SUMS`, unchanged at the tip): Sdk
`09f1577b8a029c26f873d40d1a863794aa8b3b8b880a0aec1076b1d1b86902e9`, Runtime
`6893afd456e34834669c1704f85a4537132cbd3f7eda039230c859dd759032e1`. `2b9271828` is **five files, six
lines**, repinning the head to `head-v2:ddb7556f3b6dd32a`, ownership-audit 25/25.
**A recording correction:** wave 15 wrote that `reseed.sh` "SHA-256-compares … and aborts if they
differ. It did not abort." That remains a fair reading of the *absence* of an abort, but **the log
prints no positive comparison line** — only two `Verifying restored seed package bytes` headers that
emit nothing and two re-pin listings. **The evidence is an absence, not an assertion.** (Stage-1 and
stage-2 digests differ from each other, which is **expected** in a two-pass reseed — stage 1 is
built by the outgoing seed. Only stage 2 is published. Do not read that as a failure.)

**Gates at `5723c1002` — stage numbers as the logs print them.** `evidence/combined-5723c1002/`;
`load-before-gate.txt` = `load averages: 1.50 2.42 2.43` at 10:11. non-VS **PASS `EXIT=0`, 32m44s,
cache `7b3b3ac6e0a8359d`** (1964s); VS **PASS `EXIT=0`, 33m39s, cache `5fe49b04023c02ca`** (2019s).
Compiler-service estate **`Failed: 0, Passed: 9575, Skipped: 0, Total: 9575`** (15 s / 14 s) — was
9,520 at `f59f486a8` and 9,568 at the seed. Native N# tests: **129 stage rows** = 1 estate +
**128 per-project**; per-project **4,754 passed / 0 failed / 1 skipped / 4,755 total**; with the
estate row, **14,329 / 0 / 1 / 14,330** — identical in both logs. The one skip is `census-testrefs`
**7/0/1/8**, as at every prior checkpoint. The flip's own projects: `language-server-handlers`
**144/144**, `language-server-diagnostics` **137/137**, `lsp-lifetime` **11/11**,
`census-internals-visible-to` **27/27**. This wave's new projects:
`census-generic-interface-method` **6/6**, `census-nunit-test-blocks` **3/3**,
`nuget-resolution-fidelity` **4/4**, `sdk-emit-path-parity` **1/1**. `cli-command-contracts`
**213**, `sdk-project-reference-boundary` **27**, `daemon-command` **32**, `ownership-audit`
**25/25**, `compile-time-bench` **74/74** (**still no timing verdict, no load and no ms printed for
that row**; the logs emit no "functional/judged/unjudged" vocabulary — do not attribute it to them).
Throughput `PASS: 12 cells, 0 failed, tolerance 1.20x`, baseline unchanged (2026-09-01, idle Apple
M4, `8cf40128a`); non-VS load `{ 1.53 2.15 2.32 }`, VS `{ 3.50 2.88 2.35 }`, 10 cores;
`count-transitions` **0.95x/1.01x** non-VS, **0.95x/1.00x** VS; worst cell `rolling-hash`/64 at
**1.04x**. Self-host front door: `Compiler.Core: 1340 diagnostics (at the ceiling)`,
`Build.Tasks: 0`, **`Compiler` and `Playground` BLOCKED behind Compiler.Core's own front door —
"not counted yet"**; 11m46s both. IL verification **80 N# assemblies**, 19 s both. Examples: Step 8
**26** projects, Step 9 **38** single-file, Step 10 `nlc check` over **26** directories. Format
contract gate PASSED. VS Code smoke **36 passing**, 0 failing, 0 pending/skipped, 42 s.
**The flip added 4,244 lines of N# to the product without moving Compiler.Core's own ceiling.**

**Extension reload — SUCCEEDED, but PRE-FLIP. Read carefully; this is not a discharge.**
`evidence/seed-2b9271828/reload-extension.log`: `nsharp-0.6.0.vsix` packaged (**300 files,
4.93 MB**), `Extension 'nsharp-0.6.0.vsix' was successfully installed.`, sample project opened,
server recorded as **`LanguageServer.dll` pid 94942 (child of plugin host 94931), started Tue Sep 22
06:41:45 2026**. **But `2b9271828` is one commit BEFORE the flip**: that log's build step is
`dotnet publish … LanguageServer.csproj` and it emits `warning CS8601` at
`Handlers/DidChangeWatchedFilesHandler.cs(99,35)` — **a C# file**. **The reload has NOT been run
against the N# server.** What HAS exercised the flipped server is the **VS Code smoke suite, 36
passing, twice** (`6ff883278`, `5723c1002`) — real coverage of extension, diagnostics, hover and
completion, and the strongest editor-side evidence this wave has. **No rendered observation has ever
been made in this campaign**, and the debt is now the whole language server.

**Converter census at the new tip** — `evidence/combined-5723c1002/converter/RECEIPT.md`, converter
`b9a49e0` unchanged, `convert-all.sh` **exit 0**, census **exit 0**, worktree **clean before and
after**. **10 files / 50 diagnostics / 1 stub** against **41 / 58 / 1** at `f59f486a8`: runtime 0→0,
**languageserver 8→0 over 31→0 files**, cli 0→0, playground-wasm 22→22, tests 28→28; mapped
constructs **11,432 → 3,557**, the **−7,875 exactly the LanguageServer's previous contribution, to
the unit**. **Every number that moved is that one row, and it moved by deletion of the input.** The
−8 are NL010 ×4 + NL402 ×4 — **the one converter defect this series ever found**, identical at
three consecutive censuses, now **unobservable rather than resolved**. Two non-delta findings: the
CLI was **stale** (`Cli.dll` reported `72d33fb49`, four commits behind — a rebuild was required,
unlike the last two censuses), and **the N#-SDK LanguageServer builds 0/0 and emits to the same
`bin/Debug/net10.0` path its csproj did**, which is why `convert-all.sh` needed no adaptation for
its `--ref` — **the sdk-emit-path-parity contract measured by a consumer that predates it**.
**The series has bottomed out**: three projects at a floor by decision, one empty, and **46 of the
50 surviving diagnostics (92%) are one stale `--ref`** at `tests/bin/Debug/net10.0`, deleted from
the product waves ago. **Retire or repoint it.** (The receipt also corrects the prior one's
arithmetic: 45 rows / 78% was quoted; its own constituents 22 + 18 + 6 sum to **46**.)

**Open decisions — NINE, and they belong to the user.** (1) **Runtime scope** — does
`src/NSharpLang.Runtime` convert inside this closeout at all, given the ratchet marks all four files
`separate-campaign`? *Rec: no, defer to its own campaign.* (2) **Does nullability metadata gate
Runtime**, or is a shipped-package annotation regression acceptable? *Rec: gate* — **premise stale
since `867f8d8a5`; re-measure.** (3) **Wasm permanence** — is `Playground.Wasm` a PERMANENT
mechanical host boundary? *Rec: permanent, with a size ceiling.* (4) **The `TestHost` name and its
precedent** — should it be `NSharpLang.Cli.Core`? *The assessment declines to recommend; a root
call.* (5) **Portable PDB scheduling** — *Rec: fix the emit path*; **now affects a shipped LSP
server as well as the CLI.** (6) **`file`/`type` as hard keywords** — the last open *language*
decision. *Rec: demote `file` to contextual.* (7) **Explicit-interface-implementation syntax**;
round 7's proposal is **`func IEnumerable.GetEnumerator(): IEnumerator`**. **Round 8 closed the
implicit half, so this is now the whole of what remains.** (8) **`volatile`** — no modifier;
`Volatile.Read`/`Write` over a `ref` instance field is the route. (9) **Exception filters**
(`catch (T) when (cond)`) — **the converter census's one remaining `// CONVERT:` stub, for four
censuses.** Also live: **may `GetVersion` use `Assembly.GetEntryAssembly()`?** *Rec: yes, after one
measurement under both `dotnet Cli.dll` and the apphost.* **Until that measurement exists the CLI
stays at 25 lines** — that one decision is the whole of the CLI's remaining C#.

**Still open (compiler) — READ THE PROVENANCE, AND NOTE THE HAZARD REPEATED.** The blocker files are
in **`/Users/spencer/repos/nsharp-worktrees/census-briefs/`** — a sibling plain directory, **not in
this repository and not tracked by any git repo** (earlier waves wrote `census-briefs/…` as if
in-tree; it never was). Newest pass **blockers12**, based at `2b9271828`, re-measured at
`36677f59b`/`9102e633d`. **Those and two others it cites are pre-rebase and NOT ancestors of this
tip:** `418506181`→`20cc1d84e`, `a67c40a80`→`4a778ae47`, `36677f59b`→`4a778ae47`,
`9102e633d`→`5723c1002`. **This is the same substitution wave 15 did for round 5, owed again and not
yet made.** **No date appears in either file's blockers12 section**; the honest timestamps are the
mtime (2026-09-22 09:17) and the cited commits' dates.
**Closed this wave:** the generic interface method (`1e1c4c787`), the formatter's `{{`
(`4180f4498`), a reference `??` in an argument (`f598dbd50`), NUnit `test` blocks (`7bb100ee7`), the
12 out-of-scope `format --check` failures (`92575231d`), a two-deep property read in an argument
(`7b11fff2e`), a referenced static in a lambda (`c8dd1aa69`), NL907's false advice (`b4c9ae356`),
the two-door load-context split (`3383679ee`), NuGet direct-wins/highest-wins + install markers
(`20cc1d84e`, `5723c1002`).
**New this wave — the flip's five `lsflip` entries.** **`lsflip-1`**: an external extension call
inside a lambda nested in a **capturing** lambda declines
(`emit.call.instance-member-unmodeled`, `ILogger`1.LogInformation`); routed around by making
`Program.configureServer` a named function capturing nothing. **The brief recommends it as the next
lane's FIRST item**; not taken because it touches the closure/display path and round 12 already
carried a central lambda-placement change. **`lsflip-2`**: a non-trivial **argument or initializer
value must be hoisted** — a `new`, a cast, a conditional member read or a nested call declines, and
binding to a local first emits; **the single most frequent thing the conversion had to do** (five
hoists marked at `6ff883278`; the brief counts six sites). **Same family `7b11fff2e` and
`c8dd1aa69` each reached one cell of** — the brief asks for one pass after the family rather than
another cell. **`lsflip-3`**: an unambiguous external enum member in return position
(`DocumentSymbolHandler.toSymbolKind`) declines at `emit.return.expression`; **NOT ISOLATED** —
three reductions all emit, nothing to take. **`lsflip-4`**: a non-friend's call to an N#-emitted
**unexported** member is reported **only at EMIT** (NL103) — `nlc check` is clean, so **it tells a
non-friend author the wrong thing at the wrong stage**; the rewritten friend fixture depends on it.
**A good second item.** **`lsflip-5`**: `for type in values` cascades NL101 → NL109 → `NL102
Expected ':' or ':=' after field name. Got '.'` pointing at the **loop expression**; same family as
ls5's `for file in`. Diagnostic quality, not blocking.
**Still open, carried forward:** explicit interface implementation has no N# spelling (decision 7);
a kernel call nested in another call's argument list declines, recorded **not reducible**; **the
narrowed receiver an UNNAMED `is T` leaves — open, and the decline MOVED** to
`emit.call.instance-member-unmodeled` (was `emit.print.expression`), with `(value as string)`
building, so **the gap is the narrowed name as a call RECEIVER, not the narrowing**;
`new Thread(<lambda>)` at `emit.local.initializer`; **no `volatile`** (decision 8); **no exception
filter** (decision 9, and the census's one stub); an iterator over a directory stack
(`emit.iterator.unsupported-shape`); **`LoggerFactory.Create(configure)`** — named by wave 15 as
something "the LS flip still needs", and **the flip landed anyway, so re-measure before quoting it
as a blocker**; **1-arg `JsonSerializer.Serialize(x)`** at `emit.call.static-member-unmodeled` (also
**8 of `playground-wasm`'s 22** census rows) and 0-arg `JsonElement.Deserialize<T>()`;
**`ldelema`/`ref arr[i]`** — `Interlocked.Increment(ref values[1])` at
`emit.expression-statement.call`; **`in` parameters — open, and a PARSER gap, not an emit one**
(`func Read(value: in int)` is NL109/NL101; `in` is not a modifier the parser accepts, so **there is
no emit decline to read**, and the census entry calling it an emit gap is wrong — blockers12 raises
correcting it as a root decision); `System.Threading.Tasks.Parallel` (NL301/NL203); **the three
superseded external-name tables — NOT ATTEMPTED and still present**
(`ColumnarCanonicalTypeResolver`/`ColumnarTypeOfPlanner.TryResolveSpecialKnownType`, the two
~18-name copies, plus `ColumnarExternalBindingPlans.TryGetRuntimeTypeName` and
`ColumnarTypeOfPlanner.TryResolveKnownExternalType`), believed-dead but blocked because they are
consulted from a second entry point with no file context and the table has an *admission*-answering
twin, while `IsSupportedExternalType`'s namespace allowlist is **load-bearing for the AspNet corpus
examples**; `file`/`type` as hard keywords (decision 6); the **seven shapes the COMMITTED SEED
declines**, none of which blocked any lane; **portable PDB / NU5026 — N# emits NO PDB of any kind**,
assessed not implemented; **`CS0436` still 2**, measured at this tip, clearing only against a
post-`4a778ae47` seed; IVT2's three leftovers (the member refusal is `lsflip-4`; `query def` on a
metadata member → `noSymbol`; free functions of a referenced N# assembly unreachable); **a fidelity
difference left open, measured** — `ZipFile.ExtractToDirectory` keeps `_rels/`, `package/`,
`[Content_Types].xml` and in-package nuspec casing NuGet drops or lowercases, **benign only on a
case-insensitive filesystem**. **And the ambiguous entry, still ambiguous:** "the self-host front
door is compiled by the seeded bootstrap SDK, not HEAD" — **nothing records it as closed**, and this
wave supplies a second instance of exactly that lag (the CS0436 warning). Treat them together.

**The remaining-owners assessment is now two waves stale.** Measured at `977d336cf`; its CLI figures
describe **three files that no longer exist**, and its two nullability arguments were invalidated by
`867f8d8a5`. Its Runtime and Wasm reasoning is still the best material for decisions 1–3, but
**every number in it must be re-measured before it is quoted.**

**Lessons (also filed in §2).** **A report can name the wrong subject entirely** — a call declining
as "member unmodeled" three separate times this wave was really an *argument* that could not be
typed; ask whether the arguments have types before asking whether the callee is modeled. **A
diagnostic that breaks the build it is given about is worse than no diagnostic** — and fixing it
means deciding which half was right, by measurement. **Implement the rule the tool actually
implements, then measure it** — nearest-wins was a reasonable reading and a template broke; the
correction came from running `dotnet restore` on the real graphs. **A fix that lands in the compiler
does not land in the product until the seed moves** — CS0436 is still 2 by design. **A green revert
is a result** — round 10 was right about the diagnosis and wrong about the mechanism. **A fixture
can pass only because a developer machine is dirty** — hermeticity is not "it passed on my machine
twice." **A throughput gate measures the machine, not only the code** — and load does not predict
it; a run passed at 3.93 that failed at 3.72. **Say which server you tested** — the reload log that
succeeded is pre-flip and built a `.cs` file. **A number from a neighbouring lane will attach itself
to the interesting lane if you let it** — the 500× and the RSS figures are not the flip's. **Check
where a file actually lives before citing it as a repository path.**

**NO COMPLETION CLAIM for the overall migration. 957 lines of production C# remain.**

### Census wave 15 — superseded cursor (2026-09-21)

**Tip.** Wave 15 is integrated, **pushed, gated and reseeded** through `f59f486a8` on `census/merge`,
which **equals `origin/systems-language`** (pushed 2026-09-21 13:44:48 −0500, per
`git reflog show origin/systems-language`). **Twenty-four commits** since the wave-14 docs tip
`07c0a0af4`; whole-range diff **125 files, +10,287 / −3,207**. The integration checkout is clean.
**A new bootstrap seed WAS published** — `407b43f9b` republishes the two-pass seed packed at source
`c79137bc4`, superseding `977d336cf`.

| Required step | State | Receipt |
|---|---|---|
| CLI owner conversion | **AT ITS FLOOR** — 1 file, 25 lines (`Main` + `GetVersion`) | `c1edbad92`, `dc3085766` |
| TestHost ROOT DECISION | **RECORDED AND IMPLEMENTED** — N#-SDK assembly, CLI-only reference | `c1edbad92`, `b00b45a87` |
| LanguageServer conversion, lanes 4–5 | **PARTIAL** — C# **5,738 → 4,356** (−1,382, −24%); 31 files throughout | `4ddea0530`, `377d8e529`, `7e650b212`, `a4e5900ee` |
| Compiler blockers, rounds 4–7 | **10 LANDED** + 2 measurement repairs | `867f8d8a5` … `003c5b935` |
| Playground / Runtime / Wasm-hosting | **NOT STARTED**; assessed, scope is an open user decision | `census-briefs/FABLE-REMAINING-OWNERS-ASSESSMENT.md` (untracked) |
| Gates at `f0da9f94f` | **both PASS**; pushed | `evidence/combined-f0da9f94f/` |
| Gates at `47189f761` | **both PASS**; pushed | `evidence/combined-47189f761/` |
| Third real reseed (packed source `c79137bc4`) | **SUCCESS, first try** | `evidence/reseed-c79137bc4/reseed.log` |
| First gate on seed commit `407b43f9b` | **FAILED** — `daemon-command` NL402 ×4, an honest consequence of the seed | `evidence/seed-407b43f9b/product-non-vscode.FAILED-daemon-harness-at-407b43f9b.log` |
| Gates at `f59f486a8` | **both PASS** | `evidence/seed-407b43f9b/at-f59f486a8/` |
| Push to `origin/systems-language` | DONE 2026-09-21 | `f59f486a8` |
| Extension reload | **SUCCEEDED**, at this tip | `evidence/seed-407b43f9b/reload-extension.log` |
| Rendered visual IDE proof | **STILL OWED** | never produced |
| Converter census at the new tip | DONE | `evidence/seed-407b43f9b/converter/RECEIPT.md` |

**Not a completion claim.** The managed-toolchain production migration is NOT complete. Measured in
the worktree at `f59f486a8` with
`find <project> -name '*.cs' -not -path '*/obj/*' -not -path '*/bin/*' | xargs wc -l`:

| Project | C# lines | Files | at `977d336cf` |
|---|---:|---:|---|
| `src/NSharpLang.LanguageServer` | **4,356** | 31 | 5,738 / 31 |
| `src/NSharpLang.Runtime` | 861 | 4 | 861 / 4 |
| `src/NSharpLang.Playground.Wasm` | 71 | 2 | 71 / 2 |
| `src/NSharpLang.Cli` | **25** | **1** | 932 / 3 |
| `src/NSharpLang.TestHost` | **0** | **0** | did not exist |
| `.Playground`, `.Compiler`, `.Compiler.Core`, `.Build.Tasks`, `.Sdk` | 0 | 0 | 0 |

`src/NSharpLang.Cli` is `Program.cs` alone. `src/NSharpLang.TestHost` is **6 `.nl` files / 1,184
lines / zero C#**: ReflectionTestRunner 321 · XunitTestRunner 247 · TestCommandHost 230 ·
WatchCommandHost 216 · CliPipeline 132 · NativeTestLoadContext 38. Runtime: SimdReductions 472 ·
Result 187 · Union 149 · NSharpEventSubscription 53. Wasm: PlaygroundExports 62 · Program 9.

**Compiler blockers, rounds 4–7 — ten landed.** `867f8d8a5` **reference-type nullability written
into emitted metadata** (new `ColumnarNullableMetadata.nl` 270 + `ColumnarSignatureMetadataEmitter`
+139; new `census-nullable-metadata`) — the widest CLI2 defect, **closed**; `5d71175ab`
`Exception.Data` / `AggregateException.InnerExceptions`, by gating an admitted property on the
backend's own type question (new `census-exception-members`); `30b7188d3` a value stored into a
**`Nullable<T>` member of a referenced assembly**, all three write doors through
`TryEmitAssignableValue` (new `census-external-nullable-members`, 8); `d5faf8e37` a **type forwarder
lands when the back end resolves a name**, which is what put **`System.Uri`** in reach —
`ColumnarCatalogTypeAdmission` flips Missing → Found with identity `System.Private.Uri`, typeof
catalog `Uri|System|1` → `Uri|System|0` (new `census-external-type-reach`), with `f0da9f94f` saying
what an unlistable forward-target directory means; `d8076b5f7` a **sibling static inside a lambda**,
all four lambda-body emitters reading `_enclosingType` from one lexical-owner helper (new
`census-closures/LexicalStatics.nl`, 4); `ffc4558c1` **shared params expansion** — a params tail
packed at the call site, a nullable default filled (new `ColumnarParamsExpansion.nl` 133; new
`census-params-expansion`); `d62f68fd5` the **kind-38 generic-callee receiver shape**, a *parser node
shape change* (callee expression becomes child 0, type arguments from child 1) which is what makes
**chained generic calls** work, deleting `ColumnarGenericExtensionReceiverChain` outright, plus the
**ordinary** static/instance door wired to params expansion (`IsIntrinsicExcludedShape` had refused
every params parameter, so `string.Join(sep,a,b,c)` was "not modeled") and **external interface value
members + NL103 detail** — 22 files, **+1,231/−315**, the largest compiler commit in the range;
`c79137bc4` orders the expanded params tier **by conversion, not by position** (C# conversion-first)
and says what an interface left empty, naming type + slot instead of a bare `false` and walking the
inherited interface closure; `003c5b935` **`unbox.any` for a boxed external value type**, closing
census blocker 28 (new `census-conversions/BoxedValueTypes.nl`).

**Durable finding — an unsummarised test project is not a green one.** `84006a77e` and `baf0b4eed`
repaired `sdk-project-reference-boundary` rows, and `84006a77e`'s message states why nobody noticed:
that project **produces no summary at all until `src/NSharpLang.Build.Tasks` has been built**, so
**every ad-hoc sweep since reference-type nullability reached emitted metadata silently skipped it**.
It is 27/27 with Build.Tasks, LanguageServer and Playground built. `baf0b4eed` was found the same
way — a scratch republish surfaced 2 failures out of 9,429 under a tip-built seed. **Check a sweep's
row count against expectation before reading its verdict.**

**LS lanes 4–5 — 5,738 → 4,356, no file deleted, no C# file grew.** Totals are summed `currentLines`
for `src/NSharpLang.LanguageServer/**/*.cs` in `non-nsharp-growth-ratchet.v2.json` at each commit:
`4ddea0530` symbol tables + completion menu (`EditorSymbolTableFacts` +925, `EditorCompletionMenuFacts`
+558; DocumentManager 1,449→923, CompletionHandler 620→376) → **4,968**; `377d8e529` project map,
paint tables, workspace search (`EditorWorkspaceFacts` +353, `EditorSemanticTokenFacts` +161,
`EditorWorkspaceSymbolFacts` +128; DocumentManager 923→702, SemanticTokensHandler 260→141,
WorkspaceSymbolHandler 179→102) → **4,551**; `7e650b212` squiggle, rename guard, code-fix diagnostic,
highlight (four new fact owners; LspDiagnosticConverter 100→60, PrepareRenameHandler 171→135,
DocumentHighlightHandler 142→100, CodeActionHandler 217→203) → **4,416**; `a4e5900ee` both
call-hierarchy groupings + the bound model's completions (`EditorCallHierarchyFacts` +155;
CallHierarchyHandler 399→379, CompletionHandler 376→336) → **4,356**. `47189f761` then dropped the
rename guard owner's unused import. `4ddea0530` is verified by a **45-request-shape LSP stdio probe
diffing byte-identical**. New estate rows 25 + 30 + 25 + 10 = **90**; estate 9,443 → **9,520**.

**Recording gap, stated not papered over: there is NO prose owners list for the LS lanes.** The only
Markdown owners table written in the range is the CLI/TestHost one (`b00b45a87`,
`memory/components/cli-toolchain.md`). LS ownership moves are recorded **machine-readably only** —
two lines each in `tests/native/ownership-audit/OwnershipAudit.nl` plus the ratchet repin. The list
above is assembled from commit stats, not quoted. **Writing a real one is a followup.**

**TestHost ROOT DECISION — recorded.** The `nlc test` runner went into a **new N#-SDK assembly
`src/NSharpLang.TestHost`** (`TestHost.csproj` is exactly `<Project Sdk="NSharpLang.Sdk" />`),
referenced by **the CLI and nothing else** — explicitly **not** `Compiler.dll`, which the MSBuild
task host loads inside every `dotnet build` of every N# project, which is published with the
LanguageServer, and which sits in the browser-wasm trim graph; `xunit.runner.utility` moved out of
`Cli.csproj` into `TestHost.csproj`. `c1edbad92` deleted **`Program.Testing.cs` (614)** and took
`Program.cs` 163 → 74; `dc3085766` deleted **`Commands/WatchCommand.cs` (155)** and took `Program.cs`
74 → **25** (**the 163 → 25 figure is two commits, not one**). What remains is `Main` + `GetVersion`,
**irreducible** while `nlc --version` must report `Cli.dll`'s own `AssemblyInformationalVersion` —
the gate greps it for build provenance — and `typeof(Program).Assembly` is the only spelling naming
`Cli.dll` from inside it; the version is now a **parameter** carried into a watched re-entry.
**Tool package gains exactly four files and loses nothing.** `cli-command-contracts` **205 → 213**
(eight new rows, all on the reflection route, which had none) and holds at 213; byte-compare matrix
**43 → 87 cases**, byte-identical stdout/stderr/exit against a CLI built from `f0da9f94f`; native
sweep 113 projects / 4,651 / 0 / 1; estate **9,455/0**; ownership **25/25**; TestHost.dll passes IL
verification; `CS0436` **3 → 2**.

**On "stress 440/440" — quote it correctly.** The lane's recorded result is **220 repeated `nlc test`
processes on each of the two routes under CPU contention — 440 in all — 0 failures, 0 hangs**, plus
60 reflection-route runs in one host process showing 8 MB RSS growth after warm-up vs the baseline's
12 MB (so nothing stopped unloading). **No log under `evidence/` prints a "440/440" line and no
`tests/native` stress project exists.** It is the lane's own verification restated as a total, not a
gate stage.

**The three `// SEED:` workarounds collapsed at `f59f486a8`.** An N#-SDK project is compiled by the
COMMITTED seed, not HEAD, so the TestHost lane routed around three shapes until the seed moved. Each
maps 1:1 onto a round 4–7 fix now ancestral to the seed: a referenced assembly's `Nullable<T>`
property → `30b7188d3` (filed then as `4d4f8b8a6`); `AggregateException.InnerExceptions` →
`5d71175ab` (filed then as `910218d2d`); an `object` holding a `ValueTask`, blocker 28 →
`003c5b935`. `f59f486a8` is **3 files, +20/−51 — a net deletion** — and `nlc test` output over a
passing, a failing and a skipped case is **byte-identical** across the collapse in text and JSON,
plain and `--verbose`. At the collapse: `daemon-command` 32, `cli-command-contracts` 213,
`test-assembly-load-contexts` 5, `query-integration` 87, `cli-parity-audit` 53.

**Gate history — two clean pairs, a seed, a real failure, then a clean pair. Honestly, in order.**

1. **`f0da9f94f` — both PASS, pushed 03:50:58.** `evidence/combined-f0da9f94f/`,
   `load averages: 1.97 2.92 3.36` at 02:44. non-VS `EXIT=0` **32m40s cache `58d319bcbdeea52a`**
   (1961s); VS `EXIT=0` **33m19s cache `61cd99afe9b28862`** (1999s).
2. **`47189f761` — both PASS, pushed 09:01:21.** `evidence/combined-47189f761/`,
   `load averages: 1.95 3.74 4.43` at 07:54. non-VS `EXIT=0` **33m01s cache `db3d583c62efcede`**
   (1982s); VS `EXIT=0` **33m46s cache `a7810e902312041f`** (2027s).
3. **`407b43f9b` non-VS FAILED (`EXIT=1`)** on `tests/native/daemon-command` — **four NL402
   function-call errors** in `DaemonCommand.tests.nl`. **An honest consequence of the seed, not a
   regression.** `DaemonHarness.nl` spelled `QueryParameters` and `FilePositionParameters` as
   `Dictionary<string, object>`, a workaround that only compiled because the *old* seed emitted no
   reference-type nullability; the new seed carries `867f8d8a5`, so four call sites correctly stopped
   matching `Dictionary<string, object?>`. **`2a4a418be` restored the honest `object?` value slot**
   (1 file, +4/−8); `daemon-command` 32 passed, 0 failed. **A seed that starts emitting real metadata
   breaks the workarounds that existed because it did not — budget for that on every reseed.**
4. **`f59f486a8` — both PASS.** `evidence/seed-407b43f9b/at-f59f486a8/`, both logs verify against
   `SHA256SUMS`; `load averages: 1.90 2.62 2.87` at 12:36.

**Third real reseed — SUCCESS on the first try** (`evidence/reseed-c79137bc4/reseed.log`, `EXIT=0`),
at packed source `c79137bc4`. Stage 1 and stage 2 clean self-rebuilds of `Compiler.Core` after
`rm -rf obj bin` + `--force-evaluate` restore: **0 Error(s)** both. **Exact byte equality both
stages** — `reseed.sh` SHA-256-compares the restored NuGet-cache package against the verified
bootstrap package and aborts with `Error: restored NuGet cache package differs from verified
bootstrap`; it did not abort, and `verify-bootstrap.py` printed `Pinned bootstrap SDK and runtime
verified` at both stages. Estate against the new seed **9,520 / 0 / 0** in 17s. Published hashes: Sdk
`80c7b9ef99e05bab507272052a6280d83cf2b47a9ff2ba36f9a15dfe898343bf`, Runtime
`b65260863effaa092d41b0a8dbb70a5bca2538075d420f73f26bd09861f2fbaa` (previous seed: `59627b7d…` /
`b6fb63a5…`). Seed commit **`407b43f9b`**, ownership head **`head-v2:f5da8a1a06f01fed`**, **audit
25/25**; whole diff five files, six lines (Sdk nupkg 1,803,735 → 1,882,439 bytes).

**Gate pair at `f59f486a8` — both PASS.** Both runs were cache **misses** that then stored a result
(`Fresh isolated test run required: pre-commit verification`). non-VS **`EXIT=0`, 33m34s, cache
`296c64f4ba7693ec`** (2015s); VS-enabled **`EXIT=0`, 34m35s, cache `5192549b44040569`** (2075s);
DepKey `889b02b8a0bcd2a1` in both. VS Code smoke **36 passing, 0 failing, 0 pending/skipped** in 42s
(stage 0m52s); non-VS prints `Skipping VS Code tests (VSCODE_TESTS=skip)`. Stages, exactly as the
logs print them — **the two runs agree on every figure except the two noted**:

- **Estate:** `Failed: 0, Passed: 9520, Skipped: 0, Total: 9520` — **9,520 / 0**. 17s non-VS, 15s VS.
- **Native:** **122 stage rows** = 1 estate row + **121 per-project rows**. Per-project **4,717
  passed / 0 failed / 1 skipped / 4,718 total**; grand total including the estate row **14,237 / 0 /
  1 / 14,238**. Identical in both logs. The one skip is the same intentional `census-testrefs`
  **7/0/1/8**.
- **Contracts — there is no single "contracts" stage.** Four contract-named units: compiler-service
  contracts **9,520**, `cli-command-contracts` **213**, `gate-script-contracts` **38**,
  `error-docs-contract` **13**.
- **Ownership audit:** `tests/native/ownership-audit` **25 / 0 / 0 / 25**.
- **Throughput:** `PASS: 12 cells, 0 failed, tolerance 1.20x`, baseline unchanged (2026-09-01, idle
  Apple M4, `8cf40128a`). **Worst ratio 1.06x in BOTH runs but on a different cell**: non-VS
  `rolling-hash`/**64** (42.249 → 44.955 ns) at **load { 4.51 3.32 3.11 }**; VS
  `rolling-hash`/**4096** (4765.592 → 5038.510 ns) at **load { 5.15 4.17 3.72 }**. 10 cores both.
- **Self-host front door:** `Compiler.Core: 1340 diagnostics (at the ceiling)`; `Build.Tasks: 0
  diagnostics (at the ceiling)`; **`Compiler` and `Playground` BLOCKED behind Compiler.Core's own
  front door, "not counted yet"**. 11m51s non-VS / 11m55s VS.
- **IL:** `All 80 N# assemblies pass IL verification (no new errors vs baseline)`, 19s / 20s.
- **Examples:** Step 8 **26** example projects, Step 9 **38** single-file examples, Step 10 `nlc
  check` over **26** example directories — all PASSED. **Format contract gate** PASSED.

**TWO CORRECTIONS to how earlier waves quoted these logs — binding.**
(1) **The native row count was under-reported.** Earlier waves quoted "115 rows / 4,651", the
per-project figure for a different row set. These logs print **122 stage rows**, per-project
**4,717 / 0 / 1 / 4,718**, grand total **14,237 / 0 / 1 / 14,238**. Say which of the three you mean.
(2) **There is no "functional / judged / unjudged" split in these logs.** `grep -i -E
"judg|unjudg|functional"` returns **zero matches in both**. The compile-time stage is an ordinary
native test project reporting **74 / 74**. Earlier waves' "74 functional pass, timing STILL
UNJUDGED" describes a real state of affairs — no timing verdict, no load and no ms is printed for
that row — but **is not a quotation of anything these logs emit**. Do not attribute it to them.

**Extension reload SUCCEEDED at this tip; rendered visual IDE proof STILL OWED.**
`evidence/seed-407b43f9b/reload-extension.log`: `nsharp-0.6.0.vsix` packaged (**300 files, 4.92 MB**),
`Extension 'nsharp-0.6.0.vsix' was successfully installed.`, sample project opened,
**`LanguageServer.dll` pid 46453 (child of plugin host 46448) started Mon Sep 21 13:45:00 2026** —
twelve seconds after the `f59f486a8` push, so the installed extension is built from this tip.
**That closes the reload debt and nothing else.** No rendered observation has ever been made in this
campaign, and the debt now also covers lanes 4–5's editor work (symbol tables, completion menu,
project map, paint tables, workspace search, squiggle, rename guard, code-fix diagnostic, document
highlight, both call-hierarchy groupings) on top of wave 14's nine handlers and wave 13's unseen
signature help and hover accessibility marker.

**Converter census at the new tip** (`evidence/seed-407b43f9b/converter/RECEIPT.md`; converter
unchanged at `b9a49e0`, `convert-all.sh` exit 0, census exit 0, `census-merge` clean before and
after): **41 files / 58 diagnostics / 1 stub** against **43 / 62 / 2** at `977d336cf` — runtime 0 (0),
languageserver **8** (8), cli **0** (4), playground-wasm 22 (22), tests 28 (28); mapped constructs
**17,534 → 11,432**. **The −4 is entirely DELETION** — NL907 ×3 and NL301 ×1, all attached to CLI C#
that no longer exists; **NL907 is now 0**, from 31 two censuses ago. **The LanguageServer row is the
cleanest control reading in the series: 1,382 lines of C# left — 24% — and the census did not move
at all** (8 → 8, same codes, same kinds, one first-site line shifted 73:34 → 79:34).
`runtime`/`playground-wasm`/`tests` are identical row-for-row, code-for-code, construct-for-construct
and first-site-for-first-site. **The CLI row is at its floor** (25 lines / 1 file / 31 constructs / 0
diagnostics / 0 stubs) — stop quoting CLI deltas as progress. **The one converter defect this series
found is still open and unmoved**: NL402 ×4 + NL010 ×4 against the LS glue handlers, three censuses,
identical each time. Reference-root noise unchanged at **45 rows (78%)**, none of it language. The
three rebuilt projects: Runtime 0/0, **LanguageServer 0 warnings / 0 errors for the first time in
this campaign** (the 5 CS86xx nullable warnings went with the code lanes 4–5 moved), Cli 0 errors /
**2** CS0436.

**Remaining-owners assessment — recorded, NOT decided.**
`census-briefs/FABLE-REMAINING-OWNERS-ASSESSMENT.md` is untracked working material **measured at
`977d336cf`, not at this tip**. For **`src/NSharpLang.Runtime`** it recommends **"KEEP C# for this
closeout; convert as its own staged campaign afterwards"**, because (a) the ratchet already marks all
four files `campaignScope: "separate-campaign"`, so converting inside the closeout contradicts the
repo's own ratchet; (b) Runtime is the one assembly every N# program references, so emitting its
surface without `NullableAttribute`/`NullableContextAttribute` would be a **public API contract
regression on the most-referenced package in the product**; (c) lost named tuple element names would
hit `MinMaxInt32`/`CountTransitionsInt32` and the PDB gap would ship nlc's runtime dependency without
symbols; (d) **the throughput risk is unmeasured** — `SimdReductions` is the compiler's own
vectorizer lowering target and the N# port turns Roslyn's unrolled `for` headers into `while` loops,
same semantics and different IL shape, and **nothing in the repository measures this today**; and (e)
**the language is explicitly NOT the blocker** — ~828 lines of N# owner plus ~3,150 lines of
assertion already exist for all 861 lines, so conversion is mostly a *move*. It proposes a staged
S0–S5 plan and is explicit that (b)–(d) argue for converting *later*, not never. For
**`src/NSharpLang.Playground.Wasm`** it recommends **"KEEP C#, and declare it the documented
mechanical host boundary"**: 71 lines of which 9 are an empty `Main` and ~50 are one-line delegations
to `PlaygroundCompiler`, which is already an N#-SDK project; **`[JSExport]` is a source-generator
contract, not an attribute** — the .NET JS-interop **Roslyn generator** writes the marshalling stubs
and runs inside `CoreCompile`, which the N# SDK skips entirely, so this is a dependency on a Roslyn
generator, not a translation gap a compiler slice closes; `browser-wasm` is RID-specific, trimmed and
AOT-adjacent while the N# `PersistedAssemblyBuilder` path emits a plain managed assembly with no PDB.
Its concrete ask: record `PlaygroundExports.cs`, `Program.cs` and `main.js` in the ratchet as a
**permanent mechanical host boundary** rather than `existing-debt`, with the generator dependency as
the stated reason **and a size ceiling so the shim cannot grow logic**. **The NETSDK1150 error
reported earlier has its exact text recorded NOWHERE** in this repo or in `census-briefs/` — it must
be re-measured, not carried forward as if its meaning were known.

**TWO OF THE ASSESSMENT'S ARGUMENTS ARE STALE.** Measured a wave ago, it still treats "no nullability
metadata" as open, citing a line range that points at an older pass's "did not reach" list.
**Reference-type nullability is written into emitted metadata as of `867f8d8a5`, in this wave**, and
its tuple-element-names argument is stale for the same reason. Re-measure both premises before acting
on the Runtime recommendations.

**OPEN DECISIONS — the user's. Seven, not two.** A recommendation is not an answer.
(1) **Runtime scope** — does `src/NSharpLang.Runtime` convert inside this closeout at all, given the
ratchet marks it `separate-campaign`? *Rec: no, defer to its own campaign.*
(2) **Does the nullability-metadata question gate Runtime**, or is a shipped-package annotation
regression acceptable? *Rec: gate* — **but the premise is stale, see above.**
(3) **Wasm permanence** — is `Playground.Wasm` a PERMANENT mechanical host boundary, or does the
`[JSExport]` generator dependency get solved someday? *Rec: permanent; move it out of
`existing-debt` into a boundary state with a size ceiling.*
(4) **The `TestHost` NAME and the precedent it sets** — does the earlier CLI-boundary correction
still stand, was `Cli.Core` rejected on its merits or only on that lane's implementation, and should
TestHost be spelled `NSharpLang.Cli.Core` as that boundary's first tenant? *The assessment declines
to recommend and calls it a root call.* Nothing behavioural turns on it; the name and the precedent
do.
(5) **Portable PDB scheduling** — is shipping `nlc` (and eventually Runtime) without PDBs an
acceptable interim, or does the emit path get fixed first? *Rec: fix the emit path* — two shipped
packages already pack `DebugSymbols=false` and a third makes it policy by accident. This plus the
`packAsTool`/`toolCommandName`/`copyLocalLockFileAssemblies` project.yml keys is all that stands
between `src/NSharpLang.Cli` and csproj-free.
(6) **`file`/`type` as hard keywords** — still deferred by an earlier root decision; the last
recorded open *language* decision. *Rec carried forward: demote `file` to contextual.*
(7) **Explicit-interface-implementation syntax — round 7 DID propose one.**
`IReadOnlyCollection<T>` and anything inheriting `IEnumerable<T>` need it; the two `GetEnumerator`
slots differ **only in return type, and N# has no spelling for the second**. Filed as a root decision
and called a **language-surface slice, not a backend one**. It lives in
`census-briefs/CLI2-COMPILER-BLOCKERS.md`, **not** in the assessment, which predates it.
Also live: **may `GetVersion` switch to `Assembly.GetEntryAssembly()`?** The gate's provenance grep
depends on it. *Rec: yes, after one measurement under both `dotnet Cli.dll` and the apphost* — it
would differ only under a host that loads `Cli.dll` as a library, and nothing does that today. Until
that measurement exists, `typeof(Program).Assembly` stays and the CLI stays at 25 lines.

**Still open (compiler) — READ THE PROVENANCE FIRST.** The blocker files
(`census-briefs/{CLI2,LS2}-COMPILER-BLOCKERS.md`, untracked) have their newest recorded pass
**measured at `6bee3fb89`, a commit NOT in this published range and not an ancestor of `f59f486a8`**;
neither file mentions `f59f486a8`. The list is "open as of `6bee3fb89`."
**Closed this wave:** nullability metadata emission (`867f8d8a5`, **the widest CLI2 defect**),
`System.Uri` reach (`d5faf8e37`), `Exception.Data`/`InnerExceptions` (`5d71175ab`), cross-assembly
`Nullable<T>` writes (`30b7188d3`), sibling statics in lambdas (`d8076b5f7`), shared params expansion
incl. the ordinary door (`ffc4558c1`, `d62f68fd5`, `c79137bc4`), chained generic calls via the kind-38
receiver shape (`d62f68fd5`), external interface value members + NL103 detail, blocker 28's
`unbox.any` (`003c5b935`); on the LS side **all five original `BLOCK-n` and all five `ls4` entries**.
**Still open:** a **generic interface METHOD cannot be implemented implicitly** (`ILogger.Log<TState>`
— slot and impl `TState` are different `GenericTypeParameterBuilder`s compared by identity; the
remaining half of external-interface implementation, the other half landed at `57ee38341`);
**explicit interface implementation has no N# spelling** (decision 7); **a kernel call nested in
another call's argument list declines** (`emit.call.static-member-unmodeled`/`emit.return.expression`)
— recorded **not reducible**, hit five times in the TestHost lane alone; **the narrowed receiver an
UNNAMED `is T` leaves** (`if x is ValueTask { x.AsTask() }` looks up `Object.AsTask`; only the
named-binding form emits — **reported, not fixed**, and why the TestHost's `ValueTask` arm is spelled
with a binding); `new Thread(<lambda>)`/`new Thread(<method group>)`; no `volatile` modifier; **no
exception filter** (`catch (T) when (cond)`) — which is exactly the converter census's one remaining
`// CONVERT:` stub; an iterator over a directory stack (`emit.iterator.unsupported-shape`);
**`LoggerFactory.Create(configure)`** (a static call whose argument is a delegate-typed local),
named in "what the LS flip still needs"; 1-arg `JsonSerializer.Serialize(x)` and 0-arg
`JsonElement.Deserialize<T>()`; `ldelema`/`ref arr[i]` and `in` arguments; `nlc format` not
round-tripping `{{` plus the **12 out-of-gate-scope `format --check` failures** (11 under
`tests/native` + `src/NSharpLang.Playground/PlaygroundCompiler.nl`; `tests/native` is not in the
gate's format step, which is why the gate is green — carried unbroken since blockers4, **not
re-measured at this tip**); `file`/`type` as hard keywords (decision 6); **seven shapes the COMMITTED
SEED declines** when compiling Compiler.Core (`String.TrimEnd(char,char)`,
`HashCode.Add(value,comparer)`, a coalescing arg to `HashCode.Add`, `Math.Max` with a nested
struct-property arg, a free function with a nullable reference parameter, a member access on a call
result inside `assert`, a typed local from a static property returning a derived type) plus
`for file in …` reporting `parse.struct` at the class's line tens of lines above — **none blocked any
lane**, all have workarounds, all seed-path only, reported not fixed; **portable PDB / NU5026 — N#
emits NO PDB of any kind**, recorded **assessed, not implemented**; **`CS0436` duplicate-`Program`
warnings now 2**, both in the 25-line `Program.cs`, irreducible until decision 7's measurement exists
— do not silence with `NoWarn`; the **IVT metadata-grant test needs a new subject when LS flips**;
and IVT2's three original leftovers (non-friend MEMBER refusals still emit-time `NL103`; `query def`
on a metadata member → `noSymbol`; free functions of a referenced N# assembly unreachable).
**One entry is ambiguous — re-read it, do not assume it closed:** "the self-host front door is
compiled by the seeded bootstrap SDK, not HEAD." blockers5 grouped it as open; blockers6 and 7
silently narrowed the grouping so it dropped out. **Nothing records it as closed.**

**Census-briefs bookkeeping.** Round 5's verification tables cited **pre-rebase** SHAs. All **11
occurrences** across `CLI2-COMPILER-BLOCKERS.md` and `LS2-COMPILER-BLOCKERS.md` (and no other file in
`census-briefs/`) were substituted: `94c2ce813` → `84006a77e` (2), `4d4f8b8a6` → `30b7188d3` (4),
`b242332a2` → `d5faf8e37` (1), `efd5c9f41` → `f0da9f94f` (3, one a 40-character form). Every site was
a verification table, a verification heading or a commit-provenance line — **none a historical
narrative where the pre-rebase SHA is the correct record**. Corroboration: `f0da9f94f` was already
recorded in both files as round 6's and the TestHost lane's *base* while `efd5c9f41` was round 5's
*tip*, so the rename makes base and tip line up, which they did not before. Those files are untracked;
nothing there is committed.

**Lessons (also filed in §2).** An **unsummarised test project is not a green one** — check a sweep's
row count against expectation before reading its verdict. **A seed that starts emitting real metadata
breaks the workarounds that existed because it did not** — budget a failure per reseed. **A `// SEED:`
marker is a debt with a known payoff date**, and its collapse should be a net deletion verified by
byte-identical output, not by re-reasoning. **Quote a log; do not paraphrase one into a number** —
two figures this campaign kept repeating (the native row count, the compile-time "functional/judged"
split) do not survive contact with the logs. **Check whether the artifact you cite is newer or older
than your tip** — the blocker files are measured at a commit outside this range and the
remaining-owners assessment argues from a defect since fixed. **Say when a record does not exist** —
there is no prose owners list for the LS lanes and no "440/440" line in any log.

**NO COMPLETION CLAIM.**

### Census wave 14 — superseded cursor (2026-09-20)

*Superseded by the wave-15 cursor above. Retained as written.*

**Tip.** Wave 14 is integrated, **pushed, gated and reseeded** through `977d336cf` on `census/merge`,
which **equals `origin/systems-language`** (pushed 2026-09-20). Nineteen commits since the wave-13
docs tip `ec3bb3050`. The integration checkout is clean. **A new bootstrap seed WAS published** —
`977d336cf` republishes the two-pass seed packed at source `ebaf2eb1d`, superseding `6a50c373e`.

| Required step | State | Receipt |
|---|---|---|
| CLI owner conversion, lane 4 | **PARTIAL** — 4 owners moved; blocked on a **user decision** | `3195323f8`, `c8484368a`, `c61df0392` |
| LanguageServer owner conversion, lane 3 | **PARTIAL** — nine handlers → protocol glue | `f250f9773`, `fec639eb5`, `23c6c650e` |
| Compiler blockers, rounds 2–3 | **9 LANDED**; LS2 BLOCK-1's mechanism CORRECTED | `7336b2d48` … `77215f1fe` |
| Async-iterator completion race | **FIXED**, pre-existing | `ebaf2eb1d` |
| Playground / Runtime / Wasm-hosting | **NOT STARTED** | — |
| Gates at `23c6c650e` | non-VS **FAILED** (cross-lane fixture break) | `evidence/combined-23c6c650e/` |
| Gates at `11197708d` | non-VS **PASS** / VS **FAILED** (the async race) | `evidence/combined-11197708d/` |
| Gates at `ebaf2eb1d` | **both PASS**; pushed | `evidence/combined-ebaf2eb1d/` |
| Second real reseed (packed source `ebaf2eb1d`) | **SUCCESS, first try** | `evidence/reseed-ebaf2eb1d/reseed.log` |
| Gates on seed commit `977d336cf` | **both PASS** | `evidence/seed-977d336cf/` |
| Push to `origin/systems-language` | DONE 2026-09-20 | `977d336cf` |
| Extension reload | **SUCCEEDED** | `evidence/seed-977d336cf/reload-extension.log` |
| Rendered visual IDE proof | **STILL OWED** | never produced |
| Converter census at the new seed | DONE | `evidence/seed-977d336cf/converter/RECEIPT.md` |

**Not a completion claim.** The managed-toolchain production migration is NOT complete. Measured at
`977d336cf` with `find <project> -name '*.cs' -not -path '*/obj/*' -not -path '*/bin/*' | xargs wc -l`:

| Project | C# lines | Files | at `d57586f54` |
|---|---:|---:|---|
| `src/NSharpLang.LanguageServer` | **5,738** | 31 | 8,167 / 31 |
| `src/NSharpLang.Cli` | **932** | 3 | 3,335 / 6 |
| `src/NSharpLang.Runtime` | 861 | 4 | 861 / 4 |
| `src/NSharpLang.Playground.Wasm` | 71 | 2 | 71 / 2 |
| `src/NSharpLang.Playground` | 0 | 0 | 0 |
| `.Compiler`, `.Compiler.Core`, `.Build.Tasks`, `.Sdk` | 0 | 0 | 0 |

Remaining CLI C#: `Program.Testing.cs` 614 · `Program.cs` 163 · `Commands/WatchCommand.cs` 155.
Largest LanguageServer survivors: `DocumentManager.cs` 1,449 · `CompletionHandler.cs` 620 ·
`CallHierarchyHandler.cs` 399 · `SemanticTokensHandler.cs` 260 · `TypeHierarchyHandler.cs` 231 ·
`CodeActionHandler.cs` 217.

**What moved — CLI lane 4.** `3195323f8` daemon server + `nlc daemon` → `DaemonServer.nl` (760) and
`DaemonCommand.nl` (91), `Daemon/DaemonServer.cs` (632) and `Commands/DaemonCommand.cs` (96) both
**deleted**; `c8484368a` `nlc query` → `QueryCommand.nl` (1,401), `Commands/QueryCommand.cs` (1,081)
**deleted**; `c61df0392` `build`/`run`/`publish`/`new`/`format` → `ProgramCommands.nl` (592),
`Program.cs` **757 → 163**; `b5429fe99` reads a perf fact's path from `filePath` so an N# type can
carry it. All four owners land in `src/NSharpLang.Compiler`, not in the Cli project.

**What moved — LS lane 3.** `f250f9773` moved seven handlers' decisions into N# `Editor*Facts`
owners (on-type formatting 221→85, document link 186→77, go-to-implementation 272→104, document
symbol 262→99, inlay hint 373→81, type hierarchy 402→231, selection range 552→79); `fec639eb5` two
more (call hierarchy 734→399 `EditorCallHierarchyFacts`, semantic tokens 842→260
`EditorSemanticTokenFacts`); `23c6c650e` added five glue-level rows estate rows structurally cannot
reach (`System.Uri` canonicalisation, a link on the third line of a block comment, every document
symbol's range containing its own selection range at every depth, selection-range parents ending at
the whole file, the closing-brace edit replacing its whole line) — `language-server-handlers`
139 → 144 — and bound seven inline nullable dereferences to asserted locals, taking Core's front
door **back to 1,340 exactly**. Findings recorded rather than papered over: the inlay hint's type
text **really is nullable** (the C# declared `string` while returning it), so the owner says
`string?`; the selection-range walk's threaded target COLUMN was never supplied by any caller and is
gone, with a row saying so; the call-hierarchy outgoing walk's reach is **partial and always was**
(`for` header, `try`, `switch`, `using`, `lock` unsearched) and now says so.

**Compiler blockers, rounds 2–3 — nine landed.** `7336b2d48` a `catch` clause's type resolved in the
compilation's own type universe (new `census-catch-types` 10); `ff9c7351c` `Process`'s whole
instance surface + a struct's defaulted optional (new `census-process-members` 8); `a249df6c2` an
inherited interface member through a source-typed generic receiver (new
`census-source-typed-generic-receiver` 6); `22844df87` `System.IO.Pipelines` in the one
common-assembly table (new `census-pipelines` 3); `fb7e5e473` enumerator-protocol import repair;
`179023f47` a **compiler-owned `AssemblyLoadContext`** for package references; `c44be120b` a
by-reference argument may name a static field (`Ldsflda`; new `census-static-field-references` 8);
`d556db18c` a quoted region inside an interpolation hole is opaque; `77215f1fe` declared variance
read when a constructed generic upcasts.

**LS2 BLOCK-1's reported mechanism was WRONG — durable finding.** `nlc restore` was not the defect:
`Sdk.targets` runs `LoadProjectReferences` before `_GenerateRestoreProjectSpec`, so a `project.yml`
`nuget:` dependency already becomes a real `PackageReference`, restores, and arrives in
`@(ReferencePath)`. Writing the same items into the generated props as well would only produce
**NU1504 duplicates — measured.** The real defect was assembly **identity**: `Assembly.LoadFrom`
binds into the DEFAULT context, which holds one assembly per simple name, so inside MSBuild the
SDK's own `Microsoft.Extensions.Logging.Abstractions` answered instead of the project's 9.0.0
package; `TryLoadExactRuntimeAssembly` rightly refused the mismatched identity and the reference
stayed metadata-only, declining every signature naming one of its types at
`emit.declaration.field-type`. `ExternalAssemblyScan` now owns one load context and consults it only
after the default context fails to answer with the exact identity. **Re-measure a reported mechanism
before building on it.**

**Async-iterator completion race — `ebaf2eb1d`, pre-existing, not a regression.** An `async func*`
drive completed its pending `MoveNextAsync` from inside the body's protected regions and only then
ran the `leave`. `SetResult` releases the consumer, and the promise is built
`RunContinuationsAsynchronously` so resumption runs **beside** the frame; the `leave` and the
state-guarded handlers it walks all read `<>__state`, which the re-drive's dispatch writes first —
lose the race and a handler runs the `finally` twice. **Measured pre-existing: 35/5000 at the parent
and 37/5000 at the published base `ec3bb3050`, where `EmitAsyncComplete` is byte-identical.** After
the fix **0/5000**: relay stress 5000/5000 idle and 5000/5000 under 8-way contention (load ~11), the
named test 200/200 idle and 150/150 contended. The completion is now **recorded rather than
delivered** — stored in `<>__result`, the one `SetResult` standing past the last `EndExceptionBlock`
as the last thing `MoveNextCore` does — and the regression reads that ordering off the realized plan
rows, so it is a **deterministic fact, not a race that has to be provoked**.

**Gate history — two failures, then a clean pair, then the seed. Honestly, in order.**

1. **`23c6c650e` non-VS FAILED (`EXIT=1`, 32m41s)** on `census-internals-visible-to`. A
   **cross-lane fixture break, not a product defect**: the friend-grant fixture stood on
   `SemanticTokenLocation`, an internal record struct the LS ownership lane moved into
   `EditorSemanticTokenFacts` and deleted; 27 rows went red. `load averages: 1.90 2.50 2.86`.
2. **`11197708d`** re-points the fixture at internals the lanes **produce**: the positive arm on
   `NSharpLang.LanguageServer.Program` (named in full, because N# puts this file's free functions in
   `Tests.Program`; constructed with `newobj` on a non-public type, passed across two call
   signatures and read back through `typeof`, so the CLR re-checks the grant at run time), the
   refusal arm on `CallHierarchyProtocol`. Its **non-VS gate PASSED** (`EXIT=0`, 32m43s, cache
   `5e47abbf6cfc310c`); its **VS-enabled gate FAILED** (`EXIT=1`, 33m34s) on `census-iterators` —
   the async race above, surfacing under the VS run's higher load.
3. **`ebaf2eb1d` — both PASS** (`evidence/combined-ebaf2eb1d/`, `load averages: 1.90 2.76 3.37`):
   non-VS `EXIT=0` **32m38s cache `a53a7509754f0d53`** (1958s); VS-enabled `EXIT=0` **33m40s cache
   `7f6b99bc8493c148`** (2020s). Pushed, and the packed source for the reseed.

**Second real reseed — SUCCESS on the first try** (`evidence/reseed-ebaf2eb1d/reseed.log`, `EXIT=0`;
byte-identical to `evidence/seed-977d336cf/reseed.log`). Contrast 2026-09-19, which needed four
attempts. Stage 1 and stage 2 clean self-rebuilds of `Compiler.Core` after `rm -rf obj bin` +
`--force-evaluate` restore: **0 Warning(s), 0 Error(s)** both, 1m07.89s and 1m08.32s. **Exact byte
equality both stages** — `reseed.sh` SHA-256-compares the restored NuGet-cache package against the
verified bootstrap package and aborts with `Error: restored NuGet cache package differs from
verified bootstrap` if they differ; it did not abort, and `verify-bootstrap.py` printed
`Pinned bootstrap SDK and runtime verified` at both stages. Estate against the new seed
**9,418 / 0 / 0** in 17s. Published hashes: Sdk
`59627b7d892ed9e9c19d0a94d3f900c7a7998c97faa8fc15219a8d8f6252b9f6`, Runtime
`b6fb63a56874a534fb3546618745c2732495819f17da98d5a886efc68fca5098` (previous seed: `bf4a1f9c…` /
`35f1a227…`). Seed commit **`977d336cf`**, packed source `ebaf2eb1d`, ownership head
**`head-v2:1b2165aa23326dff`**, **audit 25/25**; the commit's whole diff is five files, six lines.

**Gate pair on the seed commit `977d336cf` — both PASS** (`evidence/seed-977d336cf/`, pinned in
`SHA256SUMS`; `load-before-gate.txt` records `load averages: 1.94 2.82 2.91` at 20:37): non-VS
**PASS `EXIT=0`, 32m37s, cache `89e9ee3b0f336d6d`** (1957s); VS-enabled **PASS `EXIT=0`, 33m40s,
cache `c8bb9fd0492ef697`** (2020s) with **36 VS Code smoke passing, 0 pending/skipped** in 42s.
Stages exactly as the non-VS log prints them:

- **Format contract gate** PASSED — `All files are properly formatted.` ×4.
- **Throughput:** `PASS: 12 cells, 0 failed, tolerance 1.20x`; **worst 1.01x**
  (`count-transitions`/4096, 583.086 → 587.840 ns); **load average { 2.98 2.86 2.91 }**, 10 cores;
  baseline unchanged (2026-09-01, idle Apple M4, `8cf40128a`). 0m32s. VS run: **worst 1.04x**
  (`rolling-hash`, both sizes, 42.249 → 44.103 and 4765.592 → 4962.264) at **load { 4.37 3.99
  3.65 }**.
- **Self-host front door:** `Compiler.Core: 1340 diagnostics (at the ceiling)`; `Build.Tasks: 0
  diagnostics (at the ceiling)`; **`Compiler` and `Playground` BLOCKED behind Compiler.Core, NOT
  COUNTED**. 11m31s.
- **Estate:** `Failed: 0, Passed: 9418, Skipped: 0, Total: 9418`, 14s (VS run 16s).
- **Native:** **115 rows, 4,651 passed, 0 failed, 1 skipped, 4,652 total**, 17m05s. Within it:
  **gate-script contracts 38/38 MEASURED**; **ownership audit 25/25**; **compile-time bench 74
  functional pass, timing STILL UNJUDGED** — no verdict, no load and no ms printed for that row.
  Do not claim it judged.
- **`nlc check`:** 26 example directories, all PASSED. **IL:** `All 80 N# assemblies pass IL
  verification (no new errors vs baseline)`, 19s.
- **Row delta fully accounted:** 110 → **115** rows (+5, all new projects); 4,593 → **4,651**
  (**+58**) = five new blocker regressions **+35** (`census-catch-types` 10,
  `census-process-members` 8, `census-static-field-references` 8,
  `census-source-typed-generic-receiver` 6, `census-pipelines` 3) plus six existing projects **+23**
  (`language-server-handlers` 139→144, `census-emit-shapes` 100→104, `cli-command-contracts`
  201→205, `daemon-command` 28→32, `readonly-dictionary-widening` 10→14,
  `sdk-project-reference-boundary` 25→27). The one skip is the same intentional
  `census-testrefs` 7/0/1/8. Estate **9,326 → 9,418 (+92)**.

**Extension reload SUCCEEDED; rendered visual IDE proof STILL OWED.**
`evidence/seed-977d336cf/reload-extension.log`: `nsharp-0.6.0.vsix` packaged (300 files, 4.87 MB),
`Extension 'nsharp-0.6.0.vsix' was successfully installed.`, sample project opened, **`LanguageServer.dll`
pid 19822 (child of plugin host 19809) started Sun Sep 20 21:45:30 2026**. The two prior waves'
"VS Code would not quit" blocker is **gone**, and the installed extension now matches `977d336cf`.
**That closes the reload debt and nothing else.** No rendered observation has ever been made, and
the debt now covers this wave's nine migrated handlers' user-visible behaviour on top of wave 13's
still-unseen signature help and hover accessibility marker.

**Converter census at the new seed** (`evidence/seed-977d336cf/converter/RECEIPT.md`; converter
unchanged at `b9a49e0`, `convert-all.sh` exit 0, `census-merge` clean before and after):
**43 files / 62 diagnostics / 2 stubs** against **51 / 86 / 11** at `d932566aa` — runtime 0 (0),
languageserver **8** (10), cli **4** (26), playground-wasm 22 (22), tests 28 (28); mapped constructs
32,591 → 17,534. **Read the delta as DELETION, not fixing:** the CLI corpus went 11 converted files
→ 3, and 22 of the CLI's 24 lost diagnostics were attached to files that no longer exist.
`runtime`/`playground-wasm`/`tests` are the control group — C# unchanged, identical row-for-row,
code-for-code and first-site-for-first-site. **Two rows moved the WRONG way: NL402 +4 and NL010 +2**,
new converter debt created by this round's own N# lanes (calls into the new `Editor*Facts` owners
and the imports around them are not yet taught).

**OPEN DECISIONS — the user's, and the CLI lane is blocked on the first.**
(1) **Test-runner host: `Compiler.dll` or a new assembly?** `Program.Testing.cs` (614 lines) holds
the xunit and reflection runners; `Compiler.csproj` does not and must not reference xunit, and
`NativeTestLoadContext` derives from `AssemblyLoadContext`. `Execute` cannot move while `nlc test`
is C#; `WatchCommand.cs` re-enters `Program.Execute`; `GetVersion` must keep reading `Cli.dll`'s
assembly or `nlc --version` starts lying. **Architectural, not a compiler defect.**
(2) **Ship the CLI as an N#-SDK project symbol-less until a portable PDB exists?**

**Still open (compiler).** Nullability metadata across the assembly boundary (the widest CLI2
defect); `System.Uri` unmodeled — which is exactly why document-link canonicalisation stayed in C#;
`JsonSerializer` 1-arg `Serialize` and `Deserialize<T>`; `OfType` on a **call receiver**
(`MakeList().OfType<T>()`; `b73d55d41` answered only the non-generic extension SLOT);
`ldelema` / `in` arguments; `nlc format` does not round-trip `{{`; **12 out-of-gate-scope
`format --check` failures** (11 under `tests/native` + `src/NSharpLang.Playground/PlaygroundCompiler.nl`
— `tests/native` is not in the gate's format step, which is why the gate is green while these stand;
carried from the dispatch brief, **not re-measured at this tip**); **3 `CS0436` duplicate-`Program`
warnings** in the Cli build, now at `Commands/WatchCommand.cs(129,20)`, `Program.cs(156,23)`,
`Program.cs(159,23)` (line numbers moved with `c61df0392`) — do not silence with `NoWarn`; and the
**IVT metadata-grant test will need a new subject when LS/Cli flip** — `11197708d` says so itself:
when `LanguageServer.Program` or `CallHierarchyProtocol` goes, `LanguageServer.dll` and its
`InternalsVisibleTo("Tests")` grant go with it and the fixture is rewritten whole. IVT2's three
original leftovers are unchanged (non-friend MEMBER refusals still emit-time `NL103`; `query def` on
a metadata member → `noSymbol`; free functions of a referenced N# assembly unreachable).

**Lessons (also filed in §2):** a conversion lane deleting a type can break another lane's fixture —
pick subjects the lanes **produce**, not ones they remove; a load-sensitive race hides in the
cheaper gate (non-VS passed and VS failed at the same commit) — never read one green gate as
covering the pair; measure "pre-existing" before calling it pre-existing (harness at the parent AND
at the published base, plus a byte-identical-emitter check); convert an ordering race into a
plan-row assertion so the regression is deterministic; a reported blocker's mechanism can be wrong
(LS2 BLOCK-1 named `nlc restore`; the defect was assembly identity in the default load context).

**NO COMPLETION CLAIM.**

### Census wave 13 — superseded cursor (2026-09-20)

*Superseded by the wave-14 cursor above. Retained as written.*

**Tip.** Wave 13 is integrated, **pushed and gated** through `d57586f54` on `census/merge`, which
**equals `origin/systems-language`** (pushed 2026-09-20). Sixteen commits since the wave-12 tip
`01f10ddfd`. The integration checkout is clean. The five lane worktrees — `ivt2`, `cli2`, `cli3`,
`ls2`, `blockers` — were **retired after ancestry and cleanliness checks**. **No new bootstrap seed
was published**; the seed is still `6a50c373e` and the compiler has changed since.

| Required step | State | Receipt |
|---|---|---|
| IVT2 | **LANDED**, three gaps open | `d6a1b2684`, `881d330f2`, `02b879b7e` |
| SIGHELP — N# overload-signature owner | **LANDED** | `750e10a28`; `evidence/ls2-sighelp/` |
| CLI owner conversion | **PARTIAL** — 5 owners, 6 C# files left | `5b69d1646` … `68f1b4c8e` |
| LanguageServer owner conversion | **BLOCKED**, flip reverted | `census-briefs/LS2-COMPILER-BLOCKERS.md` |
| Playground / Runtime / Wasm-hosting | **NOT STARTED** | — |
| Non-VS gate at `d57586f54` | **PASS on rerun**, after 1 load-caused FAIL | `evidence/combined-d57586f54/` |
| VS-enabled gate at `d57586f54` | **PASS** | `evidence/combined-d57586f54/product-vscode.log` |
| Push to `origin/systems-language` | DONE 2026-09-20 | `d57586f54` |
| Lane retirement (5) | DONE | ancestry + clean checks |
| Rendered visual IDE proof | **OWED** | never produced |
| Extension reload | **OWED** | VS Code would not quit |
| New seed / reseed | **NOT DONE**, decision deferred | scratch validation only, `combined-e5ce20f39/` |

**Not a completion claim.** The managed-toolchain production migration is NOT complete. Measured at
`d57586f54` with `find <project> -name '*.cs' -not -path '*/obj/*' -not -path '*/bin/*' | xargs wc -l`:

| Project | C# lines | Files |
|---|---:|---:|
| `src/NSharpLang.LanguageServer` | 8,167 | 31 |
| `src/NSharpLang.Cli` | 3,335 | 6 |
| `src/NSharpLang.Runtime` | 861 | 4 |
| `src/NSharpLang.Playground.Wasm` | 71 | 2 |
| `src/NSharpLang.Playground` | 0 | 0 |
| `.Compiler`, `.Compiler.Core`, `.Build.Tasks`, `.Sdk` | 0 | 0 |

Remaining CLI C#: `QueryCommand.cs` 1,081 · `Program.cs` 757 (down from 786) · `DaemonServer.cs` 632
· `Program.Testing.cs` 614 · `WatchCommand.cs` 155 · `DaemonCommand.cs` 96. Largest LanguageServer
survivors: `DocumentManager.cs` 1,449 · `SemanticTokensHandler.cs` 842 · `CallHierarchyHandler.cs`
734 · `CompletionHandler.cs` 620 · `SelectionRangeHandler.cs` 552.

**What moved.** IVT2: qualified-internal refusal `NL201` (`d6a1b2684`); `internalsVisibleTo:` emitted
from `project.yml` via the new `ColumnarInternalsVisibleToEmitter.nl` (`881d330f2`); `internal` said
in hover and reachable from `query` (`02b879b7e`); `census-internals-visible-to` **14 → 27** (the
dispatch brief's "10" is wrong — 14 is what `evidence/seed-6a50c373e/product-non-vscode.log` prints).
CLI: `Program.Backends.cs` (366) → `CliIlBackend.nl` (346); `PackCommand.cs` (204); `DaemonProtocol.cs`
(100); `DaemonClient.cs` (233) → `DaemonClient.nl` (258); `BatchQueryRunner.cs` (505) →
`BatchQueryRunner.nl` (703) — all five C# files **deleted**. LanguageServer: signature help resolved
through the **project snapshot** in N# (`SignatureHelpOverloadFacts.nl` 429 + `SignatureHelpEngine.nl`),
`SignatureHelpHandler.cs` **382 → 151**, `language-server-handlers` **132 → 139**; folding →
`EditorFoldingFacts.nl`, `FoldingRangeHandler.cs` **299 → 81**; a declaration's source is now read
only when its doc comment is wanted (`c7333e15a`).

**Compiler blockers fixed on merge** (the `a2b98cd11`-equivalents): declared parameterless ctor bound
for object initializers (`c8f0ddec9`); a positional call may omit a defaulted parameter **in its own
compilation** (`90e2f21f3`); a call whose receiver is a **static-member read** can be an argument
(`e5ce20f39`).

**Still open.** IVT2: non-friend **member** refusals still arrive as emit-time `NL103`; `query def`
on a metadata member returns `noSymbol`; free functions of a referenced N# assembly are unreachable.
CLI2 defects 3–8 (`SHA256.HashData`/`ComputeHash` unmodeled; string literal in an interpolation hole;
`catch` of a type not in the core assembly; `Interlocked.Increment(ref <static field>)`;
`Process.MainModule`; **N#-emitted metadata carries no nullability across the assembly boundary**).
LS2 BLOCK-1 … BLOCK-5 (`nlc restore` writes no `PackageReference`; instance call through an
`External<SourceType>` receiver; `System.IO.Pipelines`; Serilog `AddFile`; `Process.WaitForExitAsync`).

**Gate history — three failures before the accepted pair, recorded honestly.**

1. **`e5ce20f39` non-VS FAILED (`EXIT=1`)** at the self-host front door:
   `Compiler.Core: 1351 diagnostics, ceiling 1342 — the compiler's own source got WORSE through its
   own front door` — nine new diagnostics from the round's own new N#.
2. **`c751edd7e`** took the front door back under its ceiling at **1,340** (including a checker
   false-positive fix adding `System.Reflection.Emit` to `ExternalAssemblyScan.CommonAssemblyNames`)
   and **ratcheted the ceiling DOWN to 1340** — then its own non-VS gate **FAILED (`EXIT=1`)** on
   `ownership-audit` `OWN005 [tests/scripts/test-all-core.sh]: reviewed delivery snapshot drift;
   expected text-v1:d2b8de9771eb4ebf; observed text-v1:919e5bfcaac33f8c at lines=1019, nonblank=916`.
3. **`d57586f54`** repins that row (ownership head **`head-v2:9754bd17b78a7d95`**). Its **first**
   non-VS run **FAILED (`EXIT=1`, 36m38s)** on throughput —
   `count-transitions | 4096 | 583.086 | 718.006 | 1.23x | FAIL`, `load average { 5.53 5.08 4.75 }`,
   10 cores — caused by a **leaked subagent spin-loop shell, not a product change**; the log is
   retained as `product-non-vscode.FAILED-throughput-under-load.log`.

**Accepted gate pair at `d57586f54`** (`evidence/combined-d57586f54/`, pinned in `SHA256SUMS`;
`load-before-gate.txt` records `load averages: 1.71 2.61 2.82`): non-VS **PASS `EXIT=0`, 32m11s,
cache `71aa565f2527174a`** (1931s); VS-enabled **PASS `EXIT=0`, 33m09s, cache `f1aad93e8d2e9483`**
(1989s) with **36 VS Code smoke passing, 0 pending/skipped** in 42s. Stage numbers exactly as the
non-VS log prints them:

- **Format contract gate** PASSED.
- **Throughput:** `PASS: 12 cells, 0 failed, tolerance 1.20x`; **worst 1.01x** (`count-transitions`/4096,
  583.086 → 588.018 ns); **load average { 2.81 2.76 2.86 }**, 10 cores; baseline unchanged
  (2026-09-01, idle Apple M4, `8cf40128a`). VS run: **worst 1.05x** (`rolling-hash`, both sizes) at
  **load { 4.17 4.10 3.83 }**.
- **Self-host front door:** `Compiler.Core: 1340 diagnostics (at the ceiling)`; `Build.Tasks: 0
  diagnostics (at the ceiling)`; **`Compiler` and `Playground` BLOCKED behind Compiler.Core, not
  counted**. 11m19s.
- **Estate:** `Failed: 0, Passed: 9326, Skipped: 0, Total: 9326`, 17s (VS run 15s).
- **Native:** **110 rows, 4,593 passed, 0 failed, 1 skipped, 4,594 total**, 16m55s. Within it:
  **gate-script contracts 38/38 — MEASURED at this tip**, closing the "no contracts row printed" gap
  carried from `d932566aa`; **ownership audit 25/25**; **compile-time bench 74 functional pass with
  the timing still UNJUDGED** — the log prints no verdict, no load and no ms for that row.
- **`nlc check`:** 26 example directories, all PASSED. **IL:** `All 80 N# assemblies pass IL
  verification (no new errors vs baseline)`.
- **Row delta fully accounted:** 110 rows both runs (no new project); 4,552 → 4,593 (+41) =
  `census-internals-visible-to` +13, `language-server-handlers` +7, `census-named-arguments` +7,
  `cli-command-contracts` +6, `construction-arrays` +6, `census-emit-shapes` +2. The one skip is the
  same intentional `census-testrefs` 7/0/1/8. Estate 9,295 → 9,326 (+31).

**Scratch self-host at `e5ce20f39`** (`combined-e5ce20f39/scratch-selfhost.log`): both stages clean,
`RESEED_EXIT=0`, estate against the new scratch seed **9,325 / 0 / 0** in 18s. The two
`RESULT … FAILED` lines in that log are `MSB1009: Project file does not exist` for the retired
`NSharpLang.Cli.csproj` / `NSharpLang.LanguageServer.csproj` names — **not build failures**; the real
`Cli.csproj` and `LanguageServer.csproj` both built OK in the same log. **Nothing was published.**

**OWED, and now larger:** the **extension reload** still fails because **VS Code would not quit**, so
the installed extension predates this wave; the **rendered visual IDE proof** has never been produced
and must now **also cover the new signature help and the new hover accessibility marker**.

**Lessons (also filed in §2):** no spin-wait loops in agents — one cost a 36-minute gate; measure the
front door before reporting done; re-run the ownership audit **last** after any tracked non-N# edit;
clean stale `obj/` before a scratch reseed; the Cli build emits **3 `CS0436` duplicate-`Program`
warnings** from the `Compiler` assembly (`Program.cs:750`, `Program.cs:753`,
`Commands/WatchCommand.cs:129`) — followup, not a gate failure.

### Census wave 12 — superseded cursor (2026-09-19)

*Superseded by the wave-13 cursor above. Retained as written.*

**Tip.** Wave 12 is integrated, **pushed, reseeded and gated** through
`d932566aae5fc9522b558941704292f415c1b5e9` on `census/merge`, which **equals
`origin/systems-language`**. The integration checkout is clean. Two pushes landed on 2026-09-19:
`9b4c46174` (the docs closeout at `c6ab6f2e7`) and then `d932566aa`. **19 census worktrees and
branches plus `codex/toolchain-integration` have been retired**; three stale lanes and
`census/lsconvert-source-wip` were archived by tag. The post-seed converter census has run and
measured **zero movement**.

| Required step | State | Receipt |
|---|---|---|
| Pre-seed gates (non-VS, VS Code) | DONE | `c6ab6f2e7` sections below |
| Pre-seed extension reload | DONE | `astra-c6ab6f2e/` |
| Rendered visual IDE proof | **OWED** | never produced |
| Docs, review, push | DONE | `9b4c46174` → `d932566aa` on `origin/systems-language` |
| Retirement (19 + 1) | DONE | below |
| Two-pass reseed | DONE after 3 failures | `evidence/reseed-*`, `seed-6a50c373e/reseed.log` |
| Repin + seed commit | DONE | `6a50c373e` from packed source `5d9e2de4b` |
| Post-seed gates | DONE, both PASS at `d932566aa` | `evidence/seed-6a50c373e/` |
| Post-seed converter rerun | DONE, zero delta | `seed-6a50c373e/converter/RECEIPT.md` |
| Post-seed extension reload | **FAILED, owed** | `reload-extension.log` |
| IVT2 · SIGHELP · owner conversion | **OPEN** | not started |

**Ownership rule (supersedes every earlier assignment in this file).** Root (Fable) plans, reviews,
integrates, runs shared builds and the product gates, performs extension reload and visual IDE
verification, owns the bootstrap seed, package publication, the shared caches and the worktree/branch
lifecycle, and makes every commit and push. **Implementation is delegated to Opus** in bounded
worktrees from the accepted tip; workers run no shared builds, product gates, cache operations or
commits. The Luna Max, Sol, Terra and GLM-CLI implementation assignments recorded throughout this file
and in `tasks/TOOLCHAIN-NATIVE.md` are **historical** and no longer in force.

**Not a completion claim.** The managed-toolchain production migration is NOT complete. CLI,
LanguageServer, Playground, Runtime and Wasm-hosting owners and their assertions are still
outstanding. The seed block is gone — the seed is published and gated — but **nothing was converted
against it**, which is exactly why the post-seed census moved by zero. No Runtime C# source changed
in this wave.

#### The push, the retirement, the reseed and the seed (2026-09-19)

**Push.** `9b4c46174` then `d932566aa`, both to `origin/systems-language`. The seven commits between
them are the reseed repairs and their consequences: `b73d55d41`, `f369e5d22`, `ca8381cdb`,
`23ed2f0bc`, `5d9e2de4b`, `6a50c373e`, `d932566aa`. Six of the seven exist because the reseed or the
post-seed gate found a defect.

**Retirement.** Run after the push, with every row re-checked against the **actual pushed ref**
(`git -C <worktree> status --porcelain=v1`, `git merge-base --is-ancestor <tip> <pushed ref>`, and a
cwd-in-use check). **19 census worktrees and branches removed, plus `codex/toolchain-integration`**
(`5ebd18b72`, fully absorbed). Three stale lanes — `codex/check-remaining-assertions`,
`codex/cli-native-owner`, `codex/runtime-owner` — had their **worktrees removed but their branches
kept and tagged `archive/<branch>`**. **`census/lsconvert-source-wip` was kept and tagged
`archive/census/lsconvert-source-wip`**: it is the **sole copy of the non-compiling full
LanguageServer conversion** and must not be deleted before the post-seed LS reconversion gives it a
documented disposition. `census/merge` is preserved.

**Reseed — three failures, then success.**

| attempt | outcome | defect → fix |
|---|---|---|
| `reseed-9b4c46174` | **FAILED** stage-1 self-rebuild | `NL103` on `OfType`: no receiver relation for a **non-generic** extension slot → **`b73d55d41`** |
| `reseed-b73d55d41` | **FAILED** estate, **2 of 9,295** | duplicate MSBuild attribute written twice → **`f369e5d22`** |
| scratch validation | **FAILED** the CLI build | empty public `Program` holders for types-only namespaces colliding as **`CS0433`** → **`ca8381cdb`** |
| — | — | bench corpus repin **`23ed2f0bc`** (134 → its real **135**); runbook note **`5d9e2de4b`** |
| `reseed-5d9e2de4b` | **SUCCESS**, EXIT 0 | both stages **0 warnings / 0 errors**; tests-enabled estate **9,295 passed / 0 failed / 0 skipped**; **exact hash equality bootstrap == stage-2 == restored cache** |

Pinned seed: `NSharpLang.Sdk.0.1.0.nupkg`
**`bf4a1f9c663aa1343306137adb761c440b767ba7aa02115e9e4f6fc24a0154c4`**,
`NSharpLang.Runtime.0.1.0.nupkg`
**`35f1a2271f2498fbaf79bd2cfc088ed025bd4836c28d592c661cbc6bdd3ad9f6`**. **Seed commit `6a50c373e`**
commits both `.nupkg` files and `SHA256SUMS` together; the **packed source is `5d9e2de4b`**.
Ownership head **`head-v2:5ce298ee5fe53bf8`**, ownership audit **25/25**.

#### Post-seed product gates at `d932566aa` — both PASS

**The first non-VS gate on the seed itself FAILED.** At `6a50c373e`: **EXIT 1, FAILURES: 1**, 31m49s,
cache not updated. The one failing row was `tests/native/census-duplicate-declarations`, which had
**pinned the old empty `Catalog.Program` holder** that `ca8381cdb` stopped emitting — the test
asserted the defect. Corrected by **`d932566aa`**; nothing was relaxed.

| Stage | non-VS at `d932566aa` | VS Code-enabled at `d932566aa` |
|---|---|---|
| Result | **EXIT 0**, **31m39s**, cache **`e0e1da00c8cb7ec0`** (1899s) | **EXIT 0**, **32m30s**, cache **`d6778e34d329aa6c`** (1950s) |
| Systems throughput | **12 cells, 0 failed**, tolerance 1.20x, worst **1.04x** (`rolling-hash`), load `{ 3.61 3.87 3.82 }` / 10 cores, baseline unchanged | identical 12/12 |
| Self-host front door | `Compiler.Core` **1342** *(ceiling)*, `Build.Tasks` **0**; `Compiler`/`Playground` BLOCKED, uncounted — 11m14s | identical — 11m11s |
| Compiler-service estate | **Failed 0 / Passed 9295 / Skipped 0 / Total 9295** (15s) | identical |
| Native sweep | **110 rows, 4,552 passed, 0 failed, 1 skipped**; the skip is `census-testrefs` (7/1/8) | identical |
| — ownership audit | **25 passed, 0 failed, 0 skipped** | identical |
| — compile-time bench | **74 passed, 0 failed, 0 skipped** — functional only | identical |
| VS Code smoke | skipped (`VSCODE_TESTS=skip`) | **36 passing (42s)**, 0 pending/skipped |
| `nlc check` examples · IL | 26 dirs pass · **80 assemblies**, no new errors | 26 dirs pass · 80 assemblies, no new errors |

**109 → 110 rows, 4,536 → 4,552 passed (+16), fully accounted:** the one new project is
`tests/native/source-typed-explicit-generic-extension` (**9 passed**, from `b73d55d41`);
`sdk-project-reference-boundary` 20 → 25 (`f369e5d22` added its regression inside the existing
project, registering no new one); `census-free-function-identity` 18 → 20 (`ca8381cdb`). No other
row moved.

**Two things these logs do NOT say.** (1) **No gate-script-contracts row is printed** by either log,
so 38/38 is carried from `c6ab6f2e7` and is **unmeasured at this tip**. (2) **Compile-time timing was
not judged** — the benchmark appears only as the 74-pass native row, with no timing verdict, no load
reading and no millisecond figure anywhere in either log. The single `load average` line belongs to
the throughput gate. Record 74 functional pass, timing **not judged**.

#### Post-seed converter census at `d932566aa` — zero delta

`ROOT=…/census-merge ./convert-all.sh` (exit 0) plus `run.sh census` (exit 0), 2026-09-19, converter
`b9a49e0` with `nlc 0.1.0+d932566aa`. The worktree `Cli.dll` was stale at `+6a50c373e` and was
rebuilt first (Cli and Runtime 0W/0E; LanguageServer 0 errors, 7 pre-existing CS86xx warnings).
Receipt: `evidence/seed-6a50c373e/converter/RECEIPT.md`.

**51 files, 86 diagnostics, 11 `// CONVERT:` stubs** — runtime **0**, languageserver **10**, cli
**26**, playground-wasm **22**, tests **28**. **The delta against the pre-seed census is zero on
every row**, and the per-code histogram matches code-for-code and count-for-count (NL907 31, NL412
26, NL201 18, NL202 3, NL301 2, NL010 2, NL002 1, NL303 1, NL402 1, NL905 1) down to the first-site
line and column; mapped constructs 32,591 in both.

**Zero is expected and is not progress.** No C# file under the five converted projects changed
between `c6ab6f2e7` and `d932566aa`, so byte-identical output is what correctness demands — and the
converter repo's `git status` and `git diff --stat` are byte-identical before and after the run. It
establishes that the reseed perturbed neither conversion nor diagnosis. It establishes **no**
migration: the two censuses measure the same unconverted corpus twice. The converter repo stays
dirty at the same 22 paths it started with (prior regenerated output, never committed); nothing was
committed or pushed there.

#### Still OWED after the seed

**The post-seed extension reload FAILED** — *"VS Code is still running after 30s"*
(`seed-6a50c373e/reload-extension.log`). **The installed extension is still the 13:01 build from
`c6ab6f2e7`**, so it carries a pre-seed language server and no IDE observation made now describes
the reseeded tip. **The rendered visual IDE proof remains owed** and has never been produced. The
user directed on 2026-09-19 to proceed with other work rather than block on flaky VS Code;
proceeding is sanctioned and both debts stay open.

#### Lessons (2026-09-19) — binding for the next reseed

- **Gates cannot see seed-hidden defects.** Estate probes are compiled *by the seed*, so a defect
  baked into the seed is invisible to the estate the seed compiles. All three reseed failures were
  found by the reseed, never by a passing gate. A green gate says nothing about whether that tip can
  reseed.
- **A test can pin the defect.** `census-duplicate-declarations` asserted the empty `Catalog.Program`
  holder and failed the moment it was fixed. Re-read the covering tests before calling a post-fix
  gate failure a regression.
- **Reseed scratch mode requires temporarily repointing the root `NuGet.config` feed** — undocumented,
  found by debugging. Filed as a runbook/script fix (§1 pending, `census-briefs/FOLLOWUPS.md`).
- **Two declines re-confirmed on the emit-only columnar path:** `this` as a value declines at
  `parse.struct`; a call-expression receiver `MakeList().OfType<T>()` still declines, since
  `b73d55d41` fixed only the non-generic extension-slot receiver relation. Both in
  `census-briefs/FOLLOWUPS.md`.

#### Pre-seed history: the `c6ab6f2e7` cursor

The four subsections that follow — the two `c6ab6f2e7` gate receipts, the pre-seed extension-reload
note and the pre-seed converter census — plus the retirement precheck describe the **pre-seed** tip
and were superseded on 2026-09-19 by everything above. Retained as the record of how the pre-seed
tip was validated; do not quote their numbers as current (their sweep is 109 rows / 4,536 passed and
their estate 9,291, against 110 / 4,552 / 9,295 now).

#### First valid fresh non-VS product gate — PASSED at `c6ab6f2e7`

`NSHARP_TEST_KEEP_RUN=1 VSCODE_TESTS=skip ./scripts/test-all.sh --commit` finished **EXIT 0 in 36m36s
(2,196s)**; a full-log audit found zero `FAILED:` markers and zero JSON `"failed": [1-9]` rows. Durable
evidence copy: `/Users/spencer/repos/nsharp-worktrees/evidence/astra-c6ab6f2e/`
(`astra-c6ab6f2e-product-non-vscode.log`, with `SHA256SUMS`).

| Stage | Result |
|---|---|
| Build, format | pass |
| Systems throughput | **12/12**, max ratio 1.06, baseline and ×1.20 tolerance unchanged |
| Self-host front door (Step 2d) | pass at the immutable Core ceiling **1,342**; `Build.Tasks` 0; `Compiler`/`Playground` remain the known blocked (-1) rows |
| Compiler-service estate | **9,291/9,291**, zero skips |
| Native sweep | **109 rows, 4,536 passed, 0 failed, 1 intentional skip** |
| Gate-script contracts | **38/38** |
| Ownership audit | **25/25** (both reviewed heads `head-v2:5ce298ee5fe53bf8`) |
| Pack, templates, example build, check | pass |
| IL verification | **80 assemblies, no new errors** against the unchanged baseline |
| Compile-time benchmark | **74 functional pass; timing UNJUDGED** |

**Do not call the compile-time stage a timing pass.** Its timing was not judged: load 3.43 (threshold
2), runs 144,486 / 147,030 / 145,668 ms, median 145,668 ms — numerically under the 185,827 ms budget,
but skipped-by-load is not green.

**The judged timing evidence is separate and earlier** (standalone, not a gate, at `edcd6294`): the
root-only idle five-build baseline measured 125,410 / 123,533 / 123,885 / 123,124 / 126,452 ms — median
**123,885 ms**, median RSS 1,521,696,768 bytes, 526 non-test files / 288,658 lines, idle load 1.91
(`artifacts/astra-build-baseline-measurement`). The full 74-test benchmark then passed 74/74 with 0
failed and 0 skipped and its verdict **was judged ok** at load 1.89: runs 126,462 / 141,056 /
148,862 ms, median 141,056 ms against baseline 123,885 ms and the ×1.5 limit 185,827 ms. Keep the two
apart in every future record.

**Seven prior full-gate attempts failed or were aborted** before this one — the analyzer-clean-source
EF fixture, repeated Systems throughput cells, a stale delivery fingerprint, and an intermittent
`setup-local.sh` dry-run row traced to a Bash 3.2 `EINTR` silent-helper failure. None is a receipt.
All were fixed in `8f4fd091`, `fc2ae92a`, `d8553f18`, `2602fa07` and `c6ab6f2e` with no baseline,
tolerance, ceiling or allowlist relaxed.

#### Fresh VS Code-enabled product gate — PASSED at `c6ab6f2e7`, 2026-09-19

`./scripts/test-all.sh --commit` with the VS Code stage **enabled** (no `VSCODE_TESTS=skip`), run
fresh at `c6ab6f2e7` on 2026-09-19, finished **EXIT 0**. Forced-fresh isolated run; it stored the
validated isolated cache result **`37b5ea361a7805a7` (1858s)**, and the gate's own timing summary
totals **30m57s**. Full-log audit: **zero `FAILED:` markers**, zero JSON `"failed": [1-9]` rows.
Evidence: `evidence/astra-c6ab6f2e/product-vscode-20260919.log` with its `SHA256SUMS` entry.

| Stage | Result (VS Code enabled) |
|---|---|
| Clean, build, format | pass (incremental clean; build 1m08s) |
| Systems throughput | **12 cells, 0 failed**, tolerance **1.20x**, worst ratio **1.03x** (`rolling-hash` 64), load average `{ 2.11 2.21 1.79 }` / 10 cores, baseline unchanged (2026-09-01, `8cf40128a`) |
| Self-host front door | pass, 11m14s — `Compiler.Core` **1342** *(at the ceiling)*, `Build.Tasks` **0**; `Compiler` / `Playground` BLOCKED behind `Compiler.Core` and not counted |
| Compiler-service estate | **Passed 9291 / Failed 0 / Skipped 0 / Total 9291** (17s) |
| Native sweep | **109 rows, 4,536 passed, 0 failed, 1 skipped, 4,537 total**; the one skip is `tests/native/census-testrefs` (7/1/8) |
| Gate-script contracts | **38 passed, 0 failed, 0 skipped** |
| Ownership audit | **25 passed, 0 failed, 0 skipped** |
| Compile-time benchmark | `tests/native/compile-time-bench` **74 passed, 0 failed, 0 skipped** — functional only, see below |
| VS Code integration smoke | **36 passing (42s)**, 0 pending/skipped (extension, diagnostics, hover, completion) |
| Pack, templates, template project, examples, `nlc check` (26 dirs) | pass |
| IL verification | **80 assemblies pass, no new errors** vs baseline |

**This log judges nothing about compile-time timing.** The benchmark appears only as the native row
above: 74 passed, 0 failed, 0 skipped. There is **no timing verdict, no load reading and no
millisecond figure** for it anywhere in the log — so record 74 functional pass, timing **not judged**,
never a timing pass. The single `load average` line in the log belongs to the Systems throughput
gate, which passed its own tolerance check.

#### Extension reload — DONE; visual IDE proof — STILL OWED

The extension was rebuilt and reinstalled on 2026-09-19 via `./scripts/reload-vscode-extension.sh`
(`nsharp-0.6.0.vsix` from this worktree at `c6ab6f2e7`, installed to
`~/.vscode/extensions/nsharp.nsharp-0.6.0`, VS Code 1.137.0, language-server process confirmed
running).

**No screenshots were taken and no rendered UI was observed** — computer-use access to VS Code was
unavailable. The visual IDE proof **remains owed**. Only protocol-level evidence exists
(`evidence/astra-c6ab6f2e/visual-ide-20260919/RECEIPT.md`): `NL202` published on a deliberate error
with correct range and severity; **0** diagnostics on the clean hello-world; hover **4/4** correct;
completion **39** `string` members after `greeting.`; output channel and server log free of
exceptions, crashes and `[ERR]` entries.

Signature help works for same-document user functions but returns **null** for external/BCL members
and for cross-file N# types. This is **pre-existing, not a regression** — identical on `systems-language`
`9faf75a1c` — and is tracked as **SIGHELP** in `census-briefs/FOLLOWUPS.md`: the C#
`SignatureHelpHandler` reads only the current document's `SymbolsInfo`. Fix it in the LanguageServer
N# conversion as a project-snapshot-driven overload-signature owner; do not grow the C# handler.

The user explicitly directed on 2026-09-19 to proceed with other work rather than block on flaky VS
Code computer-use. Proceeding is sanctioned; the visual proof stays an open debt.

**History, superseded:** an earlier VS Code-enabled attempt at `c6ab6f2e7` was interrupted by the user
at the throughput stage and terminated with exit 143 (`astra-c6ab6f2e-product-vscode.log`). An
interrupted gate is neither a pass nor a failure receipt; it is kept here as history only and no
longer describes the current state.

#### Converter census at `c6ab6f2e7` — a pre-seed census, not proof of migration

`ROOT=/Users/spencer/repos/nsharp-worktrees/census-merge ./convert-all.sh` (exit 0) plus `run.sh census`,
2026-09-19, converter `b9a49e0` with `nlc 0.1.0+c6ab6f2e7` (the stale `88cf7534c` CLI binary was
rebuilt first). Receipt: `evidence/astra-c6ab6f2e/converter-20260919/RECEIPT.md`.

**51 files, 86 diagnostics, 11 `// CONVERT:` stubs** — runtime **0**, languageserver **10**, cli **26**,
playground-wasm **22**, tests **28** — against **109** on 2026-09-14. It measures converter output
against the pre-seed compiler and **closes nothing**: 45 of the 86 rows are missing-reference-root
artifacts rather than language gaps, and the `tests` row is not comparable to 2026-09-14 because the
C# unit suite was deleted (19 files → 3). `census-merge` was clean before and after; nothing was
committed. The post-push and post-seed converter reruns remain outstanding.

#### Retirement precheck — read-only; nothing retired

`census-briefs/FABLE-RETIREMENT-AND-STALE-LANES-REVIEW.md` (2026-09-19) checked all 19 manifest
candidates against `c6ab6f2e7`: **19/19 clean**, **19/19 ancestors**, 0 unique commits each, no
process holding a cwd in any of them. Four stale codex lanes are recommended for retirement —
`codex/toolchain-integration` (`5ebd18b72`), `codex/check-remaining-assertions` (`537e248ac`, tag
first), `codex/cli-native-owner` (`89ed8508f`), `codex/runtime-owner` (`0e61b67fe`). `census-merge`
and the unmerged `census/lsconvert-source-wip` (`f81e37df2`) are must-preserve. **Nothing has been
retired**; every row is re-checked against the actual pushed ref before removal.

#### Wave-12 stream classification

**Rows updated 2026-09-19 for `d932566aa`.** These five supersede their namesakes in the table that
follows; every other row there stands and is re-validated by the post-seed gates.

| Stream | State at `d932566aa` | Receipt |
|---|---|---|
| RESEED | **DONE** after three failures | `b73d55d41` (NL103 `OfType`), `f369e5d22` (2/9295 duplicate MSBuild attribute), `ca8381cdb` (CS0433 empty `Program` holders, found in scratch validation), `23ed2f0bc` (corpus 134 → 135), `5d9e2de4b` (runbook). `reseed-5d9e2de4b` SUCCESS: both stages 0W/0E, estate 9295/0/0, exact bootstrap == stage2 == restored-cache hash equality. Seed `6a50c373e`, packed source `5d9e2de4b`. |
| SEED-HIDDEN DEFECTS | **New durable finding** | Three defects passed a green gate and were caught only by the reseed, because estate probes are seed-compiled. One of them was *pinned* by `census-duplicate-declarations`, which then failed when it was fixed → `d932566aa`. |
| RETIREMENT | **DONE** | 19 census worktrees/branches + `codex/toolchain-integration` removed against the pushed ref. Three stale lanes: worktrees removed, branches kept as `archive/<branch>`. `census/lsconvert-source-wip` kept and tagged — sole copy of the non-compiling full LS conversion. |
| PUSH / POST-SEED GATES | **DONE** | `9b4c46174` → `d932566aa` on `origin/systems-language`. Gate at the seed `6a50c373e` FAILED 1; both gates PASS at `d932566aa` (exit 0, 31m39s `e0e1da00c8cb7ec0` and 32m30s `d6778e34d329aa6c`, 36 VS Code smoke). |
| CONVERTER CENSUS | **Post-seed run DONE; reconversion OPEN** | 51 / 86 / 11 at `nlc +d932566aa`, **zero delta**. No C# input changed; a reproducibility and no-seed-regression result, not migration. |
| EXTENSION RELOAD / VISUAL IDE | **OWED** | Post-seed reload FAILED; installed extension still the 13:01 `c6ab6f2e7` build. No rendered UI ever observed. |

The historical wave-12 table follows, retained as written at `c6ab6f2e7`.

| Stream | Classification | Evidence / next required action |
|---|---|---|
| CLICONVERT | Accepted checkpoint | N# `DocCommand` owns project loading, symbol ordering, HTML/JSON/text results and browser launch. Rerun CLI and LanguageServer conversion from the published seed. |
| ENUMATTR | Accepted historical implementation | Preserve the enum declaration/member attribute evidence; revalidate through the gates and conversion results. |
| SELFHOST | Accepted repair; front door still a backlog | `88cf7534` set the ceiling to 1,342 after a 946-file report (1,329 errors, 13 warnings), zero stable-identity additions and 32 removals versus the fixed 1,374 baseline; the gate re-proved 1,342 at `c6ab6f2e7`. The ceiling is a backlog to drive to zero and must never be raised. |
| TESTSCONVERT / DEV-EVIDENCE | Accepted migration / checkpoint | Native N# tests own the migrated C# unit coverage; the estate wrapper rejects zero-executed, unmatched, skipped-only, split and mixed-failure output. Contracts 38/38 at this tip. |
| GENERICSIG | Accepted checkpoint (`580c4347`) | Retain the generic-signature, typed-lambda and lexical-owner evidence. |
| COMPLETION / EDITOR PROJECTIONS | Accepted checkpoints with read-only visual evidence | Inherited `Name: string` / CLR `Count: int`, `required init User: string` and lambda `value: int` with zero Problems. Repeat the affected-editor proof with the IDE gate. |
| INITREQ | Accepted checkpoint (`2db3c5f0`) | Metadata and method-owned generic initializer repair; ancestor of `c6ab6f2e7`. |
| STATICRECV | Accepted checkpoint (`96c51cef`) | Qualified static receivers, `must` rollback, real OmniSharp delegate initialization. |
| NAMEDARGS | Accepted checkpoint (`b21fd876`) | Final placement and source-owner repair; qualified `second: int` / `first: U` signature help proven read-only. |
| CAPTURE3 | Accepted implementation checkpoint | Generic-local `e75764af`, async `2a28e38e`, sibling `1550db30`, loop `f0c0aa55`, ledger `fd08ab819` — all ancestors of `c6ab6f2e7`. `ColumnarModifiedMemberReferenceLedger` is the one assembly-local ledger, carried through `BodyFacts`, forwarding ordinary async DirectCall, expanding no public host signature. Postfix mutation of a lambda's own parameter or local stays a documented refusal in sync and async. |
| BENCHMARK STAGE / BASELINE / WARMUP / ORDER | Accepted checkpoints | Schema-2 phase guard `602da978` (73/73, BUILD canary 0.183s, schema-1 baseline intentionally refused before timing); measured baseline `edcd6294`; warmup coverage `fc2ae92a`; stage reordering that runs throughput after build+format and before the long self-host/native stages `d8553f18`; reviewed delivery and head repin `2602fa07`. |
| INSTALLER ITERATION | Accepted checkpoint (`c6ab6f2e7`) | `packages.sh` and `setup-local.sh` package loops moved to synchronous array iteration after a proven Bash 3.2 `EINTR` silent-helper failure. Contracts 38/38, ownership 25/25; packages delivery `text-v1:ef8f2afcc9069810` (138/115), setup delivery `text-v1:4b95c568a243574b4` (401/352). |
| RESEED CACHE VERIFICATION | Script contract accepted; actual reseed OPEN | `46e22009` fail-closes on missing, mismatched or invalid hash evidence and compares restored SDK/runtime cache nupkgs against bootstrap bytes before each build. No bootstrap seed, shared cache or actual reseed has been touched. |
| IVT2 | OPEN — only after the actual reseed | No IVT2 validation is recorded; COMPLETION's historical IVT 14 evidence does not substitute for it. |
| CLI / LanguageServer / Playground / Runtime / Wasm-hosting conversion | OPEN | Owner and assertion conversion unfinished. Preserve `census/lsconvert-source-wip` (`f81e37df2`, no registered worktree, **not** an ancestor of `c6ab6f2e7`) until post-seed reconversion documents its disposition. |
| SIGHELP | OPEN — pre-existing, fix in the LS conversion | `textDocument/signatureHelp` returns null for external/BCL members and cross-file N# types; the C# handler reads only the current document's `SymbolsInfo`. Identical on `9faf75a1c`, so not a regression. Fix as an N# overload-signature owner over the project snapshot with native regressions; do not grow the C# handler. |
| CONVERTER CENSUS | Pre-seed census taken; reruns OPEN | 2026-09-19 at `c6ab6f2e7`, converter `b9a49e0`: 51 files / 86 diagnostics / 11 stubs versus 109 on 2026-09-14. A census, not a migration proof. |
| RETIREMENT PRECHECK | Precheck done; retirement OPEN | 19/19 clean ancestors, 0 unique commits each; four stale codex lanes recommended for retirement; `census/lsconvert-source-wip` preserved. Nothing removed. |
| FINAL GATES / PUSH / RETIREMENT | Gates PASSED; visual proof, push and retirement OPEN | Both required fresh gates have passed at `c6ab6f2e7` — the non-VS gate and the VS Code-enabled gate of 2026-09-19. The visual IDE proof is still owed; nothing has been pushed, reseeded, reconverted or retired. Follow the sequence below exactly. |

#### Accounting — the repin is now unblocked and still owed

Checkpoint accounting carried from `88cf7534`: catalog 108 (98 compiler plus 10 linter), 103 native
projects, corpus pin 134, and a net 10,919 C# lines removed versus `systems-language`; no Runtime source
changed. **Two of those numbers have since moved.** The `c6ab6f2e7` gate reported **109 native rows**
and the post-seed gates report **110** — the added project is
`tests/native/source-typed-explicit-generic-extension` (`b73d55d41`). The compile-time bench corpus
pin was corrected by `23ed2f0bc` from **134** to its real **135**, because that same new project had
been added without moving the pin, so the row whose job is to notice a corpus change was the one
thing the change did not reach. The reseed has now happened, so re-measure and repin catalog,
native-project, corpus, line-delta and ownership facts. Do not infer a Runtime conversion or a
completed production migration from these numbers.

#### Required closeout sequence — steps 1 and 3–8 have receipts; 2, 9, 10, 11 do not

**Updated 2026-09-19.** Steps 3–8 have executed. What remains is step 2's visual proof, the failed
post-seed reload, and steps 9–11, none of which has started.

1. ~~**Fresh VS Code-enabled gate** at the accepted tip.~~ **DONE 2026-09-19** — EXIT 0, isolated cache
   result `37b5ea361a7805a7` (1858s); receipt above. Its compile-time timing was **not judged** and must
   not be restated as a timing pass. Superseded by the post-seed gates at `d932566aa`.
2. **Extension reload and visual IDE verification** — ~~pre-seed rebuild and reinstall (DONE
   2026-09-19, `nsharp-0.6.0.vsix` via `./scripts/reload-vscode-extension.sh`)~~; **the post-seed
   reload FAILED** (VS Code would not exit within 30s) so the installed extension is still the 13:01
   `c6ab6f2e7` build and must be reloaded again. **Visual verification still OWED**: observe the
   affected completion, hover, signature-help and diagnostic behavior in the real rendered editor and
   capture screenshots — after a successful reload, so that what is observed is the reseeded build.
   Protocol-level probes do not discharge this.
3. ~~**Tracked closeout documents**, reviewed root commit, push the first finalized integration ref.~~
   **DONE 2026-09-19** — `9b4c46174` then `d932566aa` on `origin/systems-language`.
4. ~~**Converter rerun after each push**
   (`ROOT=/Users/spencer/repos/nsharp-worktrees/census-merge ./convert-all.sh`).~~ **DONE 2026-09-19
   at `d932566aa`** — 51 / 86 / 11, zero delta. The formerly dirty `out/languageserver/project.yml`
   was absorbed by the pre-seed run and no longer appears. **This did not close LS/CLI
   reconversion**: nothing was converted, so nothing moved.
5. ~~**Worktree retirement — 19 candidates**, re-checked per row against the actual pushed ref.~~
   **DONE 2026-09-19** — 19 + `codex/toolchain-integration` removed; three stale lanes and
   `census/lsconvert-source-wip` kept as `archive/` tags; `census/merge` preserved.
6. ~~**Actual two-pass reseed** (`./scripts/reseed.sh`), root alone.~~ **DONE 2026-09-19 at
   `5d9e2de4b`, after three failed attempts** — both stages 0W/0E, estate 9,295/0/0, exact hash
   equality across bootstrap, stage-2 and restored cache. **Next time:** scratch mode requires
   temporarily repointing the root `NuGet.config` feed — undocumented; filed as a runbook/script fix.
7. ~~**Repin** bootstrap fingerprints and the ownership head; commit packed source, `.nupkg` files and
   `SHA256SUMS` together.~~ **DONE** — seed `6a50c373e` from packed source `5d9e2de4b`; Sdk
   `bf4a1f9c…0154c4`, Runtime `35f1a227…3ad9f6`; ownership head `head-v2:5ce298ee5fe53bf8`, audit
   25/25.
8. ~~**Post-seed gates** on the bootstrap commit, then push and rerun the converter.~~ **DONE
   2026-09-19** — the first non-VS gate on the seed FAILED 1 and produced `d932566aa`; both gates
   then passed at `d932566aa`, the ref was pushed and the converter was rerun. **The reload and
   visual IDE proof this step also required did NOT happen** — see step 2.
9. **IVT2** in an isolated worktree from the accepted tip: resolve actual accessibility by reflection,
   preserve the semantic non-friend refusal, cover source grants, the metadata attribute and
   editor/query behavior, keep one `InternalsVisibleToGrants` owner.
10. **Remaining CLI, LanguageServer, Playground, Runtime and Wasm-hosting owner and assertion
    conversion** from the exact tip with explicit `ROOT` and serialized converter ownership. Compiler
    defects either worker finds go to root for exclusive ownership; the workers must not edit shared
    compiler sources concurrently. No legacy fallback, no C# or allowlist growth, no boundary-only slice
    that leaves the old owner required. Dispose of `census/lsconvert-source-wip` only after its
    documented post-seed disposition.
11. **SIGHELP**, inside step 10's LanguageServer conversion: an N# overload-signature owner returning
    per-overload parameter rows from the project snapshot, the C# `SymbolsInfo` path deleted, and native
    regressions in `tests/native/language-server-handlers` for external instance and static members,
    overloads, active parameter and cross-file types. Fix `website/docs/getting-started.md:165` with it.

#### Evidence — filled receipts and the placeholders still open

- **FILLED — fresh VS Code-enabled gate:** `c6ab6f2e7`, 2026-09-19, EXIT 0, `37b5ea361a7805a7` (1858s),
  30m57s; throughput 12/12 at worst 1.03x; self-host 1342/0; estate 9291/9291; native 109 rows /
  4,536 / 0 / 1 skip; contracts 38/38; ownership 25/25; VS Code smoke 36 passing; IL 80 assemblies;
  compile-time 74 functional pass with **no timing verdict emitted**. `product-vscode-20260919.log` +
  `SHA256SUMS`.
- **PARTIALLY FILLED — reload done, visual IDE proof OWED:** `nsharp-0.6.0.vsix` rebuilt and reinstalled
  2026-09-19; protocol-level evidence only in `visual-ide-20260919/RECEIPT.md`. **No rendered UI was
  observed and no screenshots exist.**
- **FILLED — pre-seed converter census:** converter `b9a49e0` + `nlc +c6ab6f2e7`, 51 files / 86
  diagnostics / 11 stubs (0 / 10 / 26 / 22 / 28) versus 109 on 2026-09-14 —
  `converter-20260919/RECEIPT.md`. A census, **not** proof of migration.
- **FILLED — retirement precheck only:** 19/19 clean ancestors, four stale codex lanes recommended for
  retirement, `census/lsconvert-source-wip` preserved. **Nothing retired.**
- **FILLED 2026-09-19 — push:** `9b4c46174` then `d932566aa` on `origin/systems-language`.
- **FILLED 2026-09-19 — retirement against the pushed ref:** 19 census worktrees/branches plus
  `codex/toolchain-integration` removed after per-row clean, ancestry and in-use checks; three stale
  lanes' branches and `census/lsconvert-source-wip` kept as `archive/` tags; `census/merge` preserved.
- **FILLED 2026-09-19 — reseed:** three failures (`NL103` `OfType` → `b73d55d41`; estate 2/9295
  duplicate MSBuild attribute → `f369e5d22`; scratch `CS0433` empty `Program` holders → `ca8381cdb`),
  then `reseed-5d9e2de4b` SUCCESS — both stages 0W/0E, tests-enabled estate **9,295 / 0 / 0**, exact
  hash equality bootstrap == stage-2 == restored cache.
- **FILLED 2026-09-19 — bootstrap fingerprint, ownership-head repin and packed source:** packed
  source **`5d9e2de4b`**, seed commit **`6a50c373e`**; Sdk
  `bf4a1f9c663aa1343306137adb761c440b767ba7aa02115e9e4f6fc24a0154c4`, Runtime
  `35f1a2271f2498fbaf79bd2cfc088ed025bd4836c28d592c661cbc6bdd3ad9f6`, committed with `SHA256SUMS`;
  ownership head `head-v2:5ce298ee5fe53bf8`, audit **25/25**.
- **FILLED 2026-09-19 — post-seed gates and push:** seed gate at `6a50c373e` FAILED 1
  (`census-duplicate-declarations` pinned the old empty `Catalog.Program` holder) → `d932566aa`;
  then non-VS **PASS exit 0, 31m39s, `e0e1da00c8cb7ec0`** and VS-enabled **PASS exit 0, 32m30s,
  `d6778e34d329aa6c`**, 36 VS Code smoke passing; estate 9,295/0/0; native 110 rows / 4,552 / 0 / 1;
  ownership 25/25; IL 80; compile-time 74 functional, **timing not judged**; **no contracts row
  printed**. **Excludes the visual IDE proof this step also required.**
- **FILLED 2026-09-19 — post-seed converter rerun:** converter `b9a49e0` with `nlc +d932566aa`
  (stale `+6a50c373e` binary rebuilt first), 51 / 86 / 11 — **zero delta** on every row and code.
  Reproducibility and no-seed-regression, **not** migration.
- **OWED — post-seed extension reload FAILED:** VS Code would not exit within 30s; the installed
  extension is still the 13:01 `c6ab6f2e7` build.
- [PLACEHOLDER: rendered-editor visual IDE proof with screenshots, against a successfully reloaded
  post-seed extension.]
- [PLACEHOLDER: IVT2 result.]
- [PLACEHOLDER: SIGHELP — the N# overload-signature owner, the deleted C# `SymbolsInfo` path, and its
  native regressions.]
- [PLACEHOLDER: final CLI/LanguageServer/Playground/Runtime/Wasm-hosting conversion results, remaining
  diagnostics or stubs, and the `census/lsconvert-source-wip` disposition.]

#### Remaining pending (2026-09-19) — nothing here is claimed complete

| Pending | Why it is open |
|---|---|
| **Rendered visual IDE proof** | Never produced; no screenshot has ever been taken in this closeout. |
| **Post-seed extension reload** | FAILED; the installed extension is still the 13:01 `c6ab6f2e7` build, so the visual proof cannot be meaningful until the reload succeeds. |
| **IVT2** | Not started; unblocked now that the reseed has happened. |
| **SIGHELP — N# overload-signature owner** | Not started; belongs inside the LS conversion. |
| **CLI / LanguageServer / Playground / Runtime / Wasm-hosting owner and assertion conversion** | Not started. The post-seed census measured zero movement precisely because none of it has happened. |
| **Runbook/script fix: reseed scratch mode and the root `NuGet.config` feed** | Scratch mode requires temporarily repointing the root `NuGet.config` feed. Undocumented, found by debugging; write it into the runbook or automate it in `scripts/reseed.sh`. |
| **`this` as a value declines at `parse.struct`** | Emit-only columnar path; filed in `census-briefs/FOLLOWUPS.md`. |
| **Call-expression receiver `MakeList().OfType<T>()` declines** | `b73d55d41` fixed only the non-generic extension-slot receiver relation; filed in `census-briefs/FOLLOWUPS.md`. |
| **Gate-script contracts unmeasured at `d932566aa`** | Neither post-seed log prints a contracts row; 38/38 is carried from `c6ab6f2e7`. Re-measure at the next gate. |
| **Accounting repin** | Catalog, native-project count, corpus, line delta and ownership facts still carry `88cf7534` numbers. |

### Historical cursor records

The census wave-11 and earlier entries below are historical proof. Their text, commit references, gate
timings and owner names are preserved exactly as written and are no longer the operative state; the
wave-12 cursor above supersedes them. The standing subsections that follow them — queue state, the
verification bar, baselines, harness state, toolset republish and the growth-ratchet repin — remain
operative procedure.

**Active follow-on, 2026-09-09 (historical):** [managed toolchain conversion](../tasks/TOOLCHAIN-NATIVE.md)
was authorized. Astra integrated and Luna Max implemented complete owners and N# assertions.
Facade and MSBuild task lanes ran from `06186dc6d`; CLI/LSP/Playground/Runtime/Wasm followed.
Visual Studio was deferred; the compiler completion and rename evidence below remains accepted.
Shared compiler prerequisites, seeds and integration gates remain root-owned.

**Census wave 11 integrating, 2026-09-14** (systems-language `5e547f458` → this push): eight streams merged in landing order
onto `census/merge` — ITER3, ATTR3, TOOL4 (`nlc lint` moved to N#, `LintCommand.cs` deleted), NULLABLE4, EMIT5, IFACE2,
CAPTURE2, ITER4 (launched mid-wave for the slice ITER3 did not take: awaits in handler positions) — rows in
tasks/TOOLCHAIN-NATIVE.md "Census wave 3"; corpus pin 120 (CAPTURE2's census-closures), 92 native projects, catalog unchanged at 105 codes / 95 compiler rows (no new error code this wave; no new node kind). The census
that seeded the wave (converter 9b38b64 against a FRESH build — the main checkout's bin was stale and reported three
false NL301 rows): runtime 0, cli 37 (35 warnings), tests 31 (29 warnings), languageserver 41 (16 warnings) — the 22 NL311
rows were one compiler bug (an override of a cross-assembly `protected internal` slot must be `protected`, C# CS0507;
IFACE2), the rest true positives or converter residue. Root fixes at the merges: EMIT5's deletion of the hand-written
`string.IndexOf` emitter arm taken over NULLABLE4's arity-1 tweak; types.md "Current limits" reconciled (collection
expressions against source overloads and the null-arm conditional both lifted). Language widening accepted in this
wave: `==`/`!=` over two operands of the same OPEN type parameter (`EqualityComparer<T>.Default`; C# CS0019), and a
cross-assembly `protected internal override` stays accepted because the CLR loads it (measured; CS0507 divergence in
NL311.md). Converter 1ed0e9c imports the namespace of a type it spells for a `var` local (tests 31 → 30).
Root verification at `a6d6c69a2` (ITER4's sentinel move: the three C# strings in tests/CompilationBackendTests.cs now hold `yield async () => 42` in a `func*`, ratchet fingerprint + head repinned): native sweep 91 projects 0 bad (3911/3912; the Build.Tasks/Playground/LanguageServer csprojs must be rebuilt first — TOOL4's PlaygroundCompiler change made 30 stale failures otherwise), sdk-project-reference-boundary 20/20 alone, estate 9175, unit 335, ilverify 101.
Fresh gates at `a6d6c69a2`: `VSCODE_TESTS=skip` 18m44s and VS Code-enabled 19m35s (smoke 36 passing), both ALL TESTS PASSED; pushed as systems-language `a6d6c69a2`+docs → this commit.
Owed: the visual VS Code pass (now also IFACE2 base-interface completions, TOOL4 internals/other-namespace completions);
the LSP identifier completion path is C#-owned (`CompletionHandler.AddSemanticCompletionItems`) so cross-namespace
auto-import reaches the CLI only; enum-MEMBER attributes need an emitter type-model slice (token ordering);
overloaded FREE functions remain a documented limit (language decision); the stage-0 seed republish (IVT emit,
>12-param ctors, static field runtime writes) is scheduled for the gap between waves.

**Census wave 10 integrated, 2026-09-14** (systems-language `836aac8af` → `5e547f458`): six streams merged in landing order
onto `census/merge` — THROWEXPR (kind 83, NL340), NULLABLE3, LAMBDA5, IFACE (NL342), IVT, LOCALFN3 (a HIGH silent-codegen
bug THROWEXPR's probe found: an expression-bodied function returning an async lambda left `async` pending in the
declaration scan and the NEXT top-level function wore it — its `throw` became a faulted task nobody awaited, and `check`,
`build` and the analyzer were all clean; arrow-bodied local functions). Two root fixes at the merge: LOCALFN3's preamble
measure read `=> items[0]`'s `]` as an attribute close (the GenericMethods example stopped building — caught by ilverify's
example build, which agents' sweeps never cover) and its `void`-arrow expression-statement lowering declined THROWEXPR's
`func F() => throw e` (a throw body keeps the return lowering) — rows in tasks/TOOLCHAIN-NATIVE.md "Census wave 3";
corpus pin 119, 91 native projects, catalog 105 codes / 95 compiler rows. Root C# slice: `nlc test --json` keeps stdout
for the document alone (`Program.Testing.cs` redirects `Console.Out` for the run; ratchet repinned). Root sweep over
`90c86840f`: 90 projects (boundary run alone, 20/20) 0 bad; estate 9128, unit 335, ilverify 101. Converter at 9b38b64: record
parameter attributes marked `Unmapped` instead of dropped, protected test-base members written `public`, `Tests` project
name for InternalsVisibleTo; census against `4efe494c3`: runtime 0, cli 38 (35 warnings), tests 49 (24 rows closed by IVT
once reconverted), languageserver 19 (16 warnings).
Fresh gates at `90c86840f`: `VSCODE_TESTS=skip` 18m32s and VS Code-enabled 19m16s (smoke 36 passing), both ALL TESTS PASSED; pushed as systems-language `90c86840f`+docs → this commit.
Owed: the visual VS Code pass (now also IFACE, NULLABLE3, IVT member-level completion); ITER3 (`??`/ternary in
iterator plan-IR), ATTR3 (record-parameter attributes), interface base-member reach through a derived interface, a
seed republish for the stage-0 walls.

**Census wave 9 integrated, 2026-09-13** (systems-language `8daf279f7` → `836aac8af`): eight streams merged in landing order
onto `census/merge` — CONV3, FLOW6, NULLABLE2, INHERIT2, LAMBDA4, EVENTS3, FLOW7 (a root-found if-join gap, launched
mid-wave), TOOL3 — rows in tasks/TOOLCHAIN-NATIVE.md "Census wave 3"; corpus pin 117, 90 native projects, catalog 103
codes / 93 compiler rows (NL339 duplicate type declarations); node kinds unchanged. TOOL3's binding-based NL002 caught
three fixtures of sibling streams using `System` types without the import (fixed at the merge). Converter: `x is A or B`
written as two type tests; census at converter 04d51f0 against this tip: runtime 0, cli 37 (35 warnings), tests 1,
languageserver 19 (16 warnings) — the real rows are the corpus's own CS8603, a property pattern, a `ToString()`
override annotation and two true-positive dead imports. TOOL3's rules also fixed five examples, the benchmark runner and a fixture (missing `import System`, two dead imports)
and gave ten single-file examples their own namespaces (each re-declared a sibling file's type — two CLR types before).
Fresh gates at `404218806`: `VSCODE_TESTS=skip` 17m49s and VS Code-enabled 18m44s (smoke 16/16, extension 36 passing), both ALL TESTS PASSED; pushed as systems-language `404218806`+docs → this commit.
Owed: the visual VS Code pass (INHERIT2 completion, TOOL3 per-keystroke NL010/NL002, EVENTS3 hover); root C# task:
`Program.Testing.cs` must redirect `Console.Out` in JSON mode.

**Census wave 8 integrated, 2026-09-13** (systems-language `17d626dca` → `8daf279f7`): nine streams merged in landing order
onto `census/merge` — EMIT4, LIFT, EVENTS, AMBIG, ACCESS, USING, OVERLOAD, TOOL2 (its agent died silently; root merged
its four commits), ASYNC (its agent did the integration merge: NL333→NL336, kinds 77 `using` / 78 async lambda / 79 `on` /
80 `off` / 81 `await using`), EVENTS2 (source-declared events, kind 82 bare `this`, NL337/NL338) — rows in
tasks/TOOLCHAIN-NATIVE.md "Census wave 3"; corpus pin 115, 87 native projects, catalog 102 codes / 92 compiler rows; the C# "declining shape" sentinels moved to `await foreach` inside a generator
(962 lines kept, ratchet repinned thrice: C# row, two ilverify.sh delivery rows). Root fixes on the way: the metadata
probe answers only visible types (`System.TokenType` is internal). Converter (nsharp-cs2nl) now writes anonymous objects
as named tuples, type-pattern switch arms as `match`, the `using` statement/declaration, `async` lambdas, the bare
rethrow, `+=`/`-=` as `on`/`off`, collection initializers as sequence constructors, C# ImplicitUsings as imports, and
qualifies a simple name only when two PUBLIC types supply it. Converted census at converter `396d94e` / CLI `fa8da2296`: runtime 0, cli 15 (12 warnings), tests 1,
languageserver 26 (13 warnings) — every remaining error is a filed compiler gap in census-briefs/FOLLOWUPS.md. Fresh gates at `15512b517`: `VSCODE_TESTS=skip` 13m06s and VS Code-enabled 13m53s (smoke 16/16, extension 36 passing), both ALL TESTS PASSED; pushed as systems-language `15512b517`+docs → this commit.

**Census waves 6 and 7 integrated, 2026-09-13** (systems-language `a755caeea` → `17d626dca`): ITER2, EMIT3 (its
holder-name fix), INHERIT, LAMBDA3, TUPLE3, TESTREFS and FLOW5 merged in landing order onto `census/merge` (rows in
tasks/TOOLCHAIN-NATIVE.md "Census wave 3"; corpus pin 107, 79 native projects). Converter gained the `using`-declaration
throw lowering and writes a type name in full when two imports supply the same simple name (TUPLE3's finding: N# binds
it by import order and says nothing — NL209 for external types is an open item). Converted census at `e6f200491`: runtime 0,
cli 23 (12 warnings), tests 53 (20 warnings), languageserver 44 (13 warnings). TOOL2 still running. Fresh gates at
`e6f200491`: `VSCODE_TESTS=skip` 12m22s and VS Code-enabled 13m05s (smoke 16/16, extension 36 passing), both ALL TESTS PASSED; pushed as systems-language `e6f200491`+docs → this commit.

**Census wave 5 integrating, 2026-09-13** (systems-language `ee1b12a65` → pending push): LAMBDA2, LOCALFN2, VIS,
FLOW4, EMIT2 and ATTR2 merged in landing order onto `census/merge` (`ad8e92c8a`: estate 8,741/8,741, catalog 94 codes,
corpus pin 105, ownership audit green after the C# sentinel fixtures moved within their immutable ceiling). Converted
census at the LAMBDA2 tip: runtime 0, cli 28 (12 warnings), tests 79 (20 warnings), languageserver 52 (13 warnings).
Two silent defects surfaced and are in flight as EMIT3 (same-named free functions across namespaces collide) and
INHERIT (a source class cannot see its external base's members). Fresh gates at `a4945e330` (twenty-six merges, incl. EMIT3's namespace-keyed free functions and the FLOW4 `[DoesNotReturn]` fix to the benchmark runner): `VSCODE_TESTS=skip` 12m18s and VS Code-enabled 12m47s (smoke 16/16), both ALL TESTS PASSED; pushed as systems-language `ee1b12a65` → this commit.

**Census waves 3 and 4 integrated, 2026-09-13** (systems-language `755e53a14` → see the push line below):
seventeen converter-census streams merged in landing order onto `census/merge` — CONV, FLOW2, TOOL, ENUM, PARSE2,
LAMBDA (+ its load-tolerant reflection fix), INIT, ATTR, EXT, FLOW3, CONV2, LOCALFN (+ its postcondition/assert fix),
ENUM2, ITER, TUPLE2 — each verified with its native project(s) and the estate at every merge (final estate 8,679/8,679,
75 native projects, ownership audit green, corpus pin 103, catalog 92 codes). Records: tasks/TOOLCHAIN-NATIVE.md
"Census wave 3". Converted-project census (nsharp-cs2nl) at the eleven-stream tip: cli 46→32, languageserver 121→61,
tests 92→70, runtime 0 (FLOW3's measurement); the converter itself gained twelve mappings. Gate runner fix
`5b1ea322d` (stdout-only JSON parse) after NL907 became a warning. Fresh gates at `400a94818`: `VSCODE_TESTS=skip` 13m58s and VS Code-enabled 13m00s (smoke 16/16), both ALL TESTS PASSED; pushed as systems-language `755e53a14` → this commit.

**Toolchain candidate reconnected and the compiler seed republished, 2026-09-12** (systems-language
`e9ca730b6` → `a0bd6fd1e`): the Codex managed-toolchain candidate (`codex/toolchain-integration` `5ebd18b72`, 68
commits: N# facade, Build.Tasks, CheckCommand/FixCommand, Playground) merged with the capability-gap arc; the
candidate's self-host blocker fixed at its root (`efc20ae33`: a reference contract's runtime handle is the one the
compiler's own binder answers, not a load-context object comparison — `ITaskItem[]` inside MSBuild); the ordinary
runtime call tier refuses source owners (`c654d08ad`); ONE simple-name precedence rule for the analyzer and the
binding scope — enclosing namespaces, then explicit imports (NL209 on a tie), then auto-discovery
(`41413e325`..`c3b14fd66`, 153 estate sites qualified); Playground SDK pin; `Result.Equals` value-type `is` fix and
documented-limit decline fixtures (`a39e4a255`, `acfb44700`). Seed: `bootstrap/` repacked from `a268185de` by a TWO-stage
bootstrap (the old seed compiles Core; that Core recompiles itself so its `[Output]` task metadata is real; then the
new targets load every task from Core), forced clean self-rebuild and estate 8,408/8,408 under the new seed
(`3e0afb64e`). Ratchet: code rows keep immutable ceilings (epoch E1, `codeEpochFileCount` 223), config/MSBuild/shell
rows are exact-match reviewed rows, delivery blind spot closed (`c9f874451`, `a553c96b6`, `a0bd6fd1e`). Fresh gates at
`a0bd6fd1e`: `VSCODE_TESTS=skip` 10m35s and VS Code-enabled 11m32s, both ALL TESTS PASSED. Converter census slices
(`nlc check` exponential fluent-chain walk → linear; try/finally return, break/continue narrowing, cross-assembly
`Nullable<T>`/array identity, defaulted arguments, `object[]` stores, array-literal casts) landed as `census/merge`
at `0bd1cf46d`: estate 8,415/8,415, `tests/native/census-flow-rules` 25, corpus pin 94, fresh gates
`VSCODE_TESTS=skip` and VS Code-enabled 11m33s both ALL TESTS PASSED; record in tasks/TOOLCHAIN-NATIVE.md
"Converter-driven census slices". Two contracts repinned to the receiver-once call walk (lambda scope census
15→7 / 7→5) and the known-generic owner's oblivious unwrapping deleted in favour of identity (`0bd1cf46d`).

**Capability-gap arc integrated, 2026-09-10** (readonly structs, static members on generic types,
type identity by arity, constructed external generics; see
[tasks/TOOLCHAIN-NATIVE.md](../tasks/TOOLCHAIN-NATIVE.md) "Compiler capability gaps for the Runtime
conversion"). Integrated tip: `b6a574bd9` plus this record. Estate 8,339/8,339; 66 native projects all
executing green; 399 C#; format and ilverify clean. Corpus pin 93. Visual VS Code click-through owed (the
computer-use grant was denied at verification time); the rebuilt extension, the LSP-driven native suites
and the VS Code-enabled gate are the IDE evidence. Fresh gates at `5ca1a5110`: `VSCODE_TESTS=skip ./scripts/test-all.sh --commit` 706s (all steps,
12 throughput cells, templates/examples, IL verification) and the VS Code-enabled `./scripts/test-all.sh
--commit` 673s (smoke: extension, diagnostics, hover, completion); both ALL TESTS PASSED, logs at
`/Users/spencer/repos/nsharp-worktrees/gap-briefs/gate-final-*-5ca1a5110.log`. This record is the only
change after those gates.

**Compiler-only objective complete, 2026-09-09.** Final source/assertion audits find no surviving
C# compiler-core owner or in-scope canonical assertion. The exact receiver-generic correction and
all handoffs are integrated. Fresh final gate at `0cc84110` passes562s:399 C#/8017 N#, all56 native
entries (columnar198),12 throughput cells, templates/examples and68 IL assemblies, without SDK
overrides. Installed SDK self-host and package/metadata/IL checks are accepted below.
Final completion and evidence (`2026-09-09-compiler-only-ownership-complete.md`).
All completed implementation worktrees are retired; held CLI/editor/runtime/AOT/writer backlog and
verification snapshots remain separate. Earlier pending cursor entries below are historical and
superseded by their acceptance records and this final verdict.

**Accepted post-completion cleanup, 2026-09-09:** the compiler project and assembly are now
`NSharpLang.Compiler.Core` (`b3a954257`), with all live SDK, native-test and editor references updated.
The ownership ratchet preserves all381 logical-row ceilings across two path remaps (`b22bafc15`).
Fresh VS Code-enabled gate passes711s:399 integration/8017 N# canonical/56 native project entries,
36 editor smoke tests,12 throughput cells and68 IL assemblies. Installed SDK self-host8017, six
native families427, exact package/cache/CLI/LSP/VSIX identity checks, unfiltered compiler IL checks,
and real-editor hover/completion/diagnostic/undo verification pass. No old assembly alias remains.
The verified source is pushed; rename worktree/branch and installed verification registration are
retired. Only four held backlog worktrees remain alongside the main checkout. Historical identities
and evidence snapshots are preserved. Rename acceptance (`2026-09-09-compiler-core-name.md`).

**Active compiler-only contract (2026-09-06):** [tasks/README.md](../tasks/README.md) supersedes
historical smallest-slice/one-turn/line-budget and mandatory writer-first instructions. Move complete
production method groups with helpers/state and canonical N# assertions; Astra integrates, Sol Max
or Terra Max implement. [Broader branch backlog](../tasks/BRANCH-BACKLOG.md) preserves CLI/editor,
runtime, NativeAOT and conditional metadata-writer initiatives separately. Accepted work and valid
baseline evidence remain; no active verification was running at the clean `6e270ff2a` start.

**Accepted area, complete interface realization:** `0713f4f6e` moves all four depth, duck-registration,
completeness and ordered-finalization passes plus six helpers into N#. Thirteen direct C# call sites
pass existing state mechanically; no replaced decision or fallback owner survives. Three full-program
C# tests moved to N#; seven direct controls and 37 relevant native cases pass.
Boundary and evidence (`2026-09-06-interface-realization-ownership.md`), evidence
`/private/tmp/nsharp-interface-realization-ownership-20260906`.

The prerequisite seed moves complete reference conversion and KeyValuePair recognition into N#
and admits only the demonstrated typed key/view/enumerator shapes. Seed fresh gate 449s and normal
packaged probe 4/4 pass; SDK SHA `9deb7b3f33b01cf7811449cc6bd8f4d12d6a1c9c91a1fb459b741fd3a4000ddd`.
Final fresh integration gate at `f30bffe2` passes in 448s: 587 unit / 7,884 canonical / 52 native
projects / 12 throughput / 68 IL assemblies. Both feeds and twelve cache files remain verified.
Emitter 17,860→17,530 lines / 16,982→16,668 nonblank; C# tests shrink by three complete methods
and thirteen markers. Exactly two ratchet rows changed, 379 other rows and every epoch unchanged;
ratchet `head-v1:e326de01418ad1cf`, audit18/18. Root emitted-IL review confirms evaluation,
enumeration/disposal, type identity, partial mutation and failure ordering.

**Accepted compiler-only area, complete SystemsAnalyzer class:** `946821316` deletes the entire
1,156-line C# owner, including its five nested state types. Production and canonical lookups bind
directly to N#. Private-helper visibility and explicit sealed metadata are preserved; no adapter,
decision callback or fallback remains. `d8120962` retires one ratchet row, with 380 other rows and
all epochs unchanged; current head `head-v1:130fb0badc59fc18`, audit 18/18.

The fresh backend gate at `3617a809a` passes in 474s: 574 unit / 7,940 N# canonical / 53 native
projects / 12 throughput / 68 IL assemblies. Final focused evidence: dev 12/12, systems 123/123,
lifecycle 24/24, reflection-bootstrap 37/37. Official SDK setup and ordinary package probe 11/11
pass; both feeds, ten Release payloads and twelve loaded cache files match. SDK SHA256
`b8aea5469c99f281ecacf34c5f5117521bd95baf13d45db90dc809be7a8d2aee`. The installed SDK freshly
self-hosts and passes 7,940/7,940 canonical assertions with no overrides. Installed owner metadata
matches the reviewed source. Boundary and acceptance (`2026-09-07-complete-systems-analyzer-ownership.md`),
evidence `/private/tmp/nsharp-systems-analyzer-owner-20260907`.

**Accepted compiler-only area, complete ColumnarProgramInputBuilder:** `c2379140a` and `7f747d76a`
replace all 17 methods and migrate eight canonical lookups; all 1,033 C# lines are deleted. The
existing MultiFileCompiler caller binds directly to N#. The public static entry and private constructor
are the reviewed mechanical boundary; sixteen helpers remain private. Partial out state, declaration
and allocation/copy order, sentinel trimming, and decline source-file cleanup are preserved.
`2ea07788e` supplies the demonstrated Array.Empty<int> prerequisite; constructor visibility flows
through the existing N# parser/input/declaration owners. No C# behavior, callback or fallback added.
An invalid first-generation out-argument field store was rejected; a local alias retains assignment
and failure timing and passes IL verification. Exactly one ratchet row retired, 380 other rows and
all epochs unchanged; head `head-v1:c15834f9d1324493`, audit18/18.

Fresh backend gate at `d3e6fb20` passes in 480s: 574 unit / 7,943 N# canonical / 53 native projects /
12 throughput / 68 IL assemblies. Focused dev12, columnar126, reflection39, parser2 and owner IL18
pass. Official setup and ordinary package probe15/15 pass; both feeds, ten Release payloads and
twelve cache files match. SDK SHA256 `eae880bee83e67cd6613b544f4d77d28e80ca309339cb12884449a891a2ba979`.
The installed SDK freshly self-hosts and passes 7,943/7,943 canonical tests without SDK-path overrides.
Boundary and acceptance (`2026-09-07-complete-columnar-input-builder-ownership.md`), evidence
`/private/tmp/nsharp-columnar-input-builder-owner-20260907`.

**Accepted compiler-only area, complete ColumnarIlEmitter:** `773dbf1ff` deletes all 16,635 C# lines;
`8ec52542b` is the final formatted N# owner. The sole direct production route targets BootstrapServices.
All 62 runtime fields remain private (14 static, 51 readonly); the private constructor has 33
arguments and the sole public entry has seven. Five private integer constants are inlined at their
resolved reads. The connected 53 C# canonical cases move to N#; eight reflection lookups name the
new owner. Exact 87 passes; all-method IL verification covers BSS 1,231/10,849 and Compiler 8/109.
Four ratchet rows retire/shrink, epochs remain fixed, audit 18/18.

`6d8970fd5` fixes the necessary N# formatter dependency: explicit private fields survive formatting.
The rejected public-field candidate is not published. Final owner IL equals the accepted private
candidate. Fresh IDE-enabled gate 595s passes 521 C# / 7,968 N# canonicals / 47 native-project entries
/ 36 VS Code / 12 throughput / 68 IL assemblies. Installed SDK self-host freshly emits 805 N# files
and passes 7,968/7,968 without SDK-path overrides; installed exact 87 and formatter metadata pass.
Both feeds, ten Release payloads and twelve cache entries match. SDK SHA256
`526b67ff70309c649a1df435d470c36a0e736935f5f2a67eee26f6901c865d1a`.
Reinstalled VS Code visibly retains three private fields, preserves readonly, shows zero diagnostics,
and leaves the source unchanged on a second formatting pass.
Boundary and acceptance (`2026-09-08-complete-columnar-emitter-ownership.md`).

**Accepted compiler-only area, complete MultiFileCompiler:** `51fded82` deletes the entire 663-line
C# owner and moves all constructors, state and connected compilation methods into N#.
`a32bfdb9` removes the entire ten-case C# recovery test file: nine canonicals execute in BSS and one
in native query integration. Seven native lookups name the sole N# owner. The sole-caller SoA loop
moves with its caller. Private thread-state metadata, evaluation/disposal order, diagnostic and failure
behavior are preserved. Two ratchet rows retire in `2813fd92`; all epochs remain fixed, audit18/18.
Final formatting is `7a3579e5`; focused dev5, native194/query76 and unfiltered IL1234/10901 +5/58 pass.

Fresh IDE-enabled gate passes in 625s: 511 C# /7,985 N# canonicals /54 native-project entries /
36 VS Code /12 throughput /68 IL assemblies. Earlier formatting and loaded-throughput failures are
not accepted as gates. Reinstalled VS Code visibly verifies unsaved diagnostics, cross-file definition
navigation despite another file's parse error, unchanged disk content and diagnostic removal on revert.
Official setup and clean installed-SDK self-host pass 7,985 canonicals; installed native194/query76,
public/private metadata and unfiltered IL pass. Both feeds, ten Release payloads and twelve cache files
match SDK SHA `705b8c9625689e1ccd6e6326c3b427a1c41b73b530192fbb71caad8f066cfb17`.
Boundary and acceptance (`2026-09-08-complete-multifile-compiler-ownership.md`).

Compiler-wide ownership remains open. **Accepted: complete CompilationReferenceResolver** at
`a20dc98af`. All thirteen callers bind directly to its sole N# owner; the 497-line C# class is deleted.
Seven direct plus four command N# canonicals are integrated. All82 compiler-bearing diagnostic
methods formerly in LanguageServerDiagnosticsTests are also N#-owned; ten synthetic conversion-only
methods remain separately scoped. Current ratchet head is `head-v1:ef4637f5572e3a45`.

The corrected fresh backend gate passes560s:408C#/7999compiler/allnative/12throughput/68IL.
Official installed SDK self-host passes7999; installed native47/196/76/4/82, sole-owner metadata,
unfiltered IL and package/feed/cache identities pass. The initial stale75-project census failure
and installed-host repository-discovery failure are retained as failed evidence, both resolved.
Complete resolver acceptance (`2026-09-08-complete-reference-resolver-ownership.md`).

**Accepted complete EmitIlAssembly at `b13cc7622`.** Fresh gate562s passes399 C#/8017 N#,
all56 native entries,12 throughput cells, templates/examples and68 IL assemblies. Official installed
SDK self-host8017 and native47/197/78/4/88/12 pass; unfiltered BSS1236/10977, Compiler5/58 and
Build.Tasks3/33 pass. Sole N# task metadata and all4feed/10Release/12cache payloads match.
Acceptance (`2026-09-09-complete-sdk-emit-task-ownership.md`). The earlier failed gate and
private-candidate status below are historical, superseded by this acceptance. Final compiler audit
is complete after the final assertion inventory and fresh integration checkpoint above. `aa26a7695`
restores the exact receiver-generic executable fixture, total diagnostic cardinality and contiguous
message assertion; root verified both original byte strings, focused1/1 and native198/198 pass.
`e437e91f` removes only stale facade commentary and documents the reviewed surviving boundaries;
one ratchet row shrinks eight lines, all epochs and380 other rows fixed, head `head-v1:e00b4b68668caa8b`,
audit18/18. No compiler/IDE production behavior changes in this final audit sequence.

**SDK implementation history.** `d0dc69536` integrates the
demonstrated MSBuild/Cecil/Required-property prerequisites, `acffa5abb` their canonical tests,
`e7e8dc035` the complete N# owner/direct SDK routing and303-line C# deletion, and `4d7bdbef3` the
eleven owner canonicals. Candidate r7 passes11/11, self-host and unfiltered IL; the combined root CLI
build and focused tests pass. Root ownership audit18/18 retires the owner and updates only its
project/SDK routing rows;378 other rows and all epochs unchanged, head `head-v1:f52710cd6734b730`.
Root targeted binding canonicals pass20/20 and the Build.Tasks host builds0/0 using a private
bootstrap cache. The clean native fixture must reference the actual Build.Tasks output and build it
before native tests; the later production rebuild before SDK packaging remains necessary. That
verification-only shell command adds one line, with unchanged original epochs and no C# growth;
its reviewed ratchet is `head-v1:b93261b5b83f1fee`, audit18/18.

The second-generation direct-owner self-host failure at `DeserializerBuilder.WithTypeConverter`
is fixed by `645cdfed0`: exact runtime identity collisions prefer handles from the compiler assembly's
load context. Metadata reference order and the original loaded-assembly snapshot remain unchanged.
Actual generation-two and generation-three builds pass0/0; both pass unfiltered IL (BSS1235/10951,
Compiler5/58). `518744372` supplies two passing N# collision/identity regressions. Required/parser
and receiver negatives below are complete; final product and installed verification are accepted above. The clean
combined native SDK suite passes12/12, including private current-source SDK pack/restore/build/run
and all eleven owner cases; evidence `integration-r1/whole12-r1.json` under
`/private/tmp/nsharp-sdk-reference-ownership-tests-20260908` (SHA256
`ede4eee06d3d8a012c8abe2693c066fbbb84b0c5c2cbab323256afaf8d036d60`). This combined-suite result alone was not publication evidence; final acceptance is recorded above. Root evidence:
`/private/tmp/nsharp-sdk-owner-root-integration-20260909`; failing second-generation log:
`/private/tmp/nsharp-sdk-reference-ownership-tests-20260908/integration-r1/dev-stage2-direct-owner-r1.log`.

`287c361e0` integrates exact Required-property parser/input/declaration/emission canonicals and
external receiver identity controls (worker3/3, root focused4/4). Root native reflection emission
passes47/47 with `--no-cache`. `593fbc383` strengthens the wrong-assembly receiver fixture with
an exact real method signature (focused1/1); `db311514b` adds an emitted, baked and invoked external
interface upcast canonical with wrong-assembly rejection (focused1/1, existing coercion4/4).
The diagnostic-only MetadataLoadContext ItemSpec concern is closed without a production change:
the sole selector caller supplies paired executable runtime types; source/IL hashes were reviewed.
Receipt `mlc-item-spec-followup/final-receipt-r1.json` under the SDK owner evidence directory.

Fresh backend gate at `d1f582ea3` fails one generated Web API template build. All399 C# tests,
8011 N# compiler-service tests,56 native pass entries,12 throughput cells and68 IL assemblies pass.
The template command suppressed diagnostics; replaying tracked template bytes with the same
retained dependency cache passes, which does not convert the original failure into acceptance.
Receipt `integrated-backend-gate-r1-receipt.json` in root evidence records the failed3902s run.
Rerun fresh after final integration with `NSHARP_TEST_KEEP_RUN=1` to preserve the isolated workspace.

`b00e24c75` migrates the remaining define-flag compiler-result group from C# to N#. Root independently
verified exact project/source/raw-flag bytes. Native exact1/1, conditional family3/3 and retained CLI
envelope1/1 pass. Four C# assertion markers and six lines retire; only its ratchet row changes,
380 other rows and all epochs remain fixed, head `head-v1:45eb8fe43538f8d4`, audit18/18.
Evidence: `/private/tmp/nsharp-preprocessor-define-canonicals-20260909/final-receipt-r1.json`
and `root-review-r1.json` there. CLI help/argument precedence remains separate policy.

`23973f636` fixes stage-0 SDK cache preparation to honor `NUGET_PACKAGES`; private-cache and
unset fallback dry runs plus nine existing setup tests pass. One shell fingerprint changes with all
metrics/epochs and380 other rows unchanged; current ratchet `head-v1:f25041c58bd80bc8`, audit18/18.
Implementation and regression receipts are retained under `with-type-converter-generation2/` in SDK
owner evidence and `/private/tmp/nsharp-runtime-assembly-pairing-tests-20260909`, respectively.

Canonical commits
`6d046bef2` (six workspace/import methods) and `aa841ec15` (remaining command compiler assertions)
are integrated after the published resolver checkpoint. Root native diagnostics88/88 and query78/78
pass. Five reviewed C# rows are lowered;376 other rows and all epochs stay fixed, audit18/18,
The CLI parity diagnostic cleanup is integrated in `c5144b9ea` and `69f0797fa`. Its exact N#
successor selects exactly one NL001 from the original source and projects the original snippet;
focused successor1/1 and retained CLI53/53 pass. One further C# row is lowered with380 other rows
and all epochs unchanged; current head `head-v1:73547736476f9f2d`, audit18/18. Evidence:
`/private/tmp/nsharp-cli-parity-diagnostic-cleanup-20260908` (root-ownership-r3.json).
The fresh backend integration gate at `ff4f6b3c` passes557s:399C#/8000N# compiler assertions,
all native projects,12throughput cells and68IL assemblies. Workspace diagnostics88 and query78
also pass in that isolated tree. Receipt: `root-canonical-integration-gate-r1-receipt.json` in the
same evidence directory. This test-only checkpoint does not publish another SDK seed or cover the
unfinished SDK owner. Broader sibling tasks remain held in the separate backlog.
After that published checkpoint, `54c1dd09c` removes the unused playground CompilerError converter
and its two sole-use helpers (31 C# lines). Live DiagnosticResult/Diagnostic routes are unchanged.
Existing native diagnostics116/116 and tooling33/33 pass; root ownership audit18/18 passes with only
the playground row lowered,380 other rows and all epochs unchanged. Current head:
`head-v1:651b8bb6b87968ce`. Evidence: `/private/tmp/nsharp-playground-dead-diagnostics-20260908`.
This deletion awaits the next integration checkpoint; the complete SDK task remains active.
CodeIntelligenceService's project-loading/property-copy boundary is mechanical; completion,
fix-command and output presentation policy remain separately scoped.

Its connected compiler prerequisites are integrated in `9dedb3c76`, `caf5d1fff` and `cfbc80bfe`:
inherited read-only dictionary Count, complete constructor-chain expressions and ThreadStart with
captured compiler instances. The fresh IDE-enabled gate at `cfbc80bfe` passes 521 C# tests, 7,976 N#
assertions, 53 native project entries, 36 VS Code tests, 12 throughput cells and 68 IL assemblies.
The reinstalled extension visibly shows the thread-capture fixture without diagnostics. Installed
SDK self-host passes 7,976 assertions; targeted dictionary/reflection/lambda/columnar suites pass
10/45/10/190. Unfiltered installed BSS verification covers all 1,231 types and 10,859 methods.
Both feeds, ten Release payloads and twelve SDK cache entries match after explicit feed synchronization.
SDK SHA256 `e8da3c44e99ef1d7a56efe8ec470a6f51bff37d85546b680f98d991e7a3e01b0`.
Evidence: `/private/tmp/nsharp-multifile-assessment/prerequisite-installed-verification/final-receipt.json`.
The accepted complete-owner checkpoint above supersedes this prerequisite SDK; its evidence remains valid.

**Accepted compiler-only area, complete Analyzer class:** `ec8814c01` moves the entire Analyzer,
including all lifetime state, factories, public entry points, recursive drivers and metadata
load/disposal, into N#. All 2,357 C# lines are deleted; thirteen fixture lookups route directly to
BootstrapServices (`fa79a93b3`). Four complete canonical C# cases migrate with original assertions;
three lifecycle controls cover reset, aliasing and copy isolation. Public API/87-field metadata
parity passes; no Analyzer wrapper, forwarder, decision callback or fallback remains. Existing
Compiler/Build.Tasks consumers bind directly to N#, with mechanical SDK item transport.

Final fresh backend gate at `d4dac34b6` passes in 481s: 574 C# / 7,928 N# canonical / 53 native
projects / 12 throughput / 68 IL assemblies. Official final SDK setup and ordinary package probe
6/6 pass; SDK SHA256 `d43d021038063adf04322c9964cfec81d50a22593b903a5abf78541d15416430` matches
both feeds and twelve loaded cache files. The installed SDK freshly self-hosts the complete compiler
and canonical estate, 7,928/7,928; production dev checks pass 12/12 and native Analyzer corpus
1,088/1,088 with exact metadata parity. The two import-driver calls bind explicitly (`317beb1af`);
Runtime's real NuGet dependency and removal of its SDK asset exclusion (`ef8502db8`) preserve exact
types and both native/MSBuild build paths. No runtime reimplementation was added.

Across the area, 2,498 C# lines / 2,340 nonblank are removed. Exactly six ratchet rows change; all
375 other rows and every epoch remain fixed. That checkpoint's head was `head-v1:ecbbc4855234c4dc`, audit 18/18.
Boundary and acceptance (`2026-09-06-complete-analyzer-ownership.md`), evidence
`/private/tmp/nsharp-analyzer-owner-20260906`. Compiler-wide ownership remains open. Next coherent
candidate: the complete remaining SystemsAnalyzer state, recursive traversal and summary/report
orchestration, including its nested state types; retain the already accepted N# policies. CLI,
editor and older SDK branches remain separately recorded and are not restarted by this acceptance.

**Accepted area, constructor declaration, validation and chain emission:** `79af30753` moves the
complete Pass 0c/0d declaration/state/job phase, eight validation/chain helpers, three argument
operations, shared node text and the complete decline trace into N#. The C# declaration phase,
twelve helper methods and trace class are removed. Five complete canonical programs and fifteen
assertions migrate (`f774570b3`); ten direct controls (`1eebebfc9`) preserve state/order, failure
timing, snapshots and thread isolation. Native trace fixture transport is corrected in `34f03ba37`;
its 121 tests remain green and use the exact N# owner.
Boundary and evidence (`2026-09-06-constructor-declaration-ownership.md`), evidence
`/private/tmp/nsharp-constructor-declaration-ownership-20260906`. Fresh final backend gate at
`d07e17d8a` passes in 450s: 578 unit / 7,918 N# canonical / 52 native projects / 12 throughput / 68 IL assemblies.
Root focused checks pass: direct 10/10, Columnar 12/12 and ownership 18/18. Exactly four ratchet rows
change, with all other rows and epochs preserved; head `head-v1:9512ee02e95ca2c8`.
Grouped opcode/field-column/private-ThreadStatic/source-array prerequisites pass a separate fresh
seed gate (460s) and ordinary installed-package probe 8/8. Accepted SDK SHA256
`357ad95faf90a34f7ce7be426be4600bd89b48d87f7607aa725e752813877724`; both feeds and twelve cache
payloads remain verified. General recursive body emission/Pass 2 orchestration and the remaining
field declaration phase stay explicit C# compiler debt. Compiler-wide ownership remains active.

**Accepted area, closure binding and mutation analysis:** complete binding visibility/collection,
capture/mutation scans, lifted-state computation, StrongBox metadata and necessary source-member
chain lookups are solely N#-owned (`22bc5991b`). Twenty-two C# definitions disappear and sixty-six
sites route directly to N#. Two complete canonical programs and their six assertions migrate to N#;
seven direct controls and three focused runtime regressions preserve meaningful positive/negative
behavior. Emitter shrinks by 432 lines, C# tests by 118 lines/eight markers. Exactly two ratchet rows
change; 379 other rows and all epochs remain fixed, head `head-v1:f71fdf545a0d283a`.
Fresh final backend gate at `92d7093be` passes in 449s: 583 unit / 7,897 canonical / 52 native
projects / 12 throughput / 68 IL assemblies. Necessary N# collection prerequisite SDK
`66215414a61939140ef0fd429c54d23f53380415eed893104d812ba21fd30872` passes its separate fresh
seed gate and ordinary packaged probe 6/6; both feeds and twelve cache payloads remain verified.
Boundary and evidence (`2026-09-06-closure-analysis-ownership.md`), evidence
`/private/tmp/nsharp-closure-analysis-ownership-20260906`. Remaining recursive lambda body and
display-class lowering are explicit C# compiler debt. Compiler-wide ownership remains active.

**Accepted area, reference coercion and boxing:** seven complete source/external interface and
object conversion/boxing methods are solely N#-owned (`3b998bf50`); the C# lookup forwarder is gone.
Sixty-eight coercion sites route directly to N# and twenty-two remaining lookup callers route to
the existing N# resolver. Original repeated lookups, enumeration/disposal, boxing and failure order
are preserved by source and emitted-IL review. Two complete C# programs and six assertions migrate
to N# (`553621fba`, `7e247040e`); four new direct controls (`241b4f489`) pass. Emitter shrinks by
115 lines, C# tests by 151 lines/eight markers. Exactly two ratchet rows change; epochs remain fixed.
Fresh backend gate at `242cfabde` passes in 449s: 585 unit / 7,888 canonical / 52 native projects /
12 throughput / 68 IL assemblies. No new seed; both feeds and twelve cache files remain verified.
Boundary and evidence (`2026-09-06-reference-coercion-ownership.md`), evidence
`/private/tmp/nsharp-reference-coercion-ownership-20260906`. Compiler-wide ownership remains active.

**Accepted area, compiler reference type resolution:** integrated `c938be178` and `f3fabaacf`
replace all five complete test-framework, referenced-type, loaded-external, ASP.NET reference and
HttpContext resolution methods. Fourteen production sites route directly to N#; all old C# definitions
are gone. N# owns filtering, enumeration/disposal, ordered load/name tiers, catches and failure/out
states. The remaining C# boundary passes original reference paths, names and out slots mechanically.
Four canonical N# controls pass; native xUnit example 6/6 and ASP.NET build pass. Independent emitted
IL review preserves enumeration and short-circuit behavior and confirms exact CLR catch-all handlers.
Boundary and evidence (`2026-09-06-compiler-reference-ownership.md`).

The demonstrated catch-all prerequisite `2aca8ca55` moves complete bare-versus-typed catch selection
into N#, preserving typed exception rules. Its fresh 445s gate and normal packaged probe 2/2 pass;
Object/Exception/ArgumentException handler types are asserted in N#. The identical regression fails
against the preserved baseline and passes against the candidate. Accepted SDK SHA
`a817ac58eb2b51c692ab6624e7dc9194088e449b8df55dd010a774891e82fbe8`; both feeds and all
12 cache payloads remain verified after the final gate.

Cumulative emitter 18,001→17,860 lines / 17,113→16,982 nonblank, all 380 other rows and epochs
unchanged. Ratchet `head-v1:d8969a2f61263284`, audit 18/18. Final fresh backend gate at `8ec4b0781`
passes in 452s: 590 unit / 7,873 canonical / 52 native projects / 12 throughput / 68 IL; SDK/templates/
examples green. Compiler-wide ownership remains open. Next coherent area to assess: structural
interface conformance and complete duck-interface registration, including its async return-shape
dependency; do not extract only a matching helper while C# retains the registration decision.

**Accepted area, parameter metadata and constructor defaults:** integrated `05aa07853` replaces
all eight complete metadata/default-presence/constant-setting/enum-resolution and constructor-default
eligibility/emission methods. Thirteen production sites route directly to N#; the old C# methods and
shared constant are removed. Metadata ordering/partial mutation, exact primitive/null/string behavior,
source-enum precedence and runtime reflection/read order remain intact. Seven new canonical controls
plus three existing selected controls pass 10/10; native declarations 121/121 and constructors 7/7 match
verified unchanged baseline sources. Boundary and evidence (`2026-09-06-parameter-default-ownership.md`).
Emitter 18,213→18,001 lines and 17,308→17,113 nonblank; all 380 other rows and epoch ceilings unchanged.
Ratchet head `head-v1:52dd4405924e3517`; audit 18/18. Fresh final backend gate at `565bd331`
passed in 446s: 590 unit / 7,868 canonical / 52 native projects / 12 throughput / 68 IL; SDK/templates/examples green.
The single proved styled-Int32 prerequisite seed `f95d8ad14` separately passed its 449s gate and normal
packaged probe 2/2; all 12 live SDK/cache payloads remain unchanged. Compiler-wide ownership remains
open. Next coherent area to assess: compiler reference and loaded-assembly type resolution, including
test-framework attribute lookup and the ASP.NET reference/context resolution callers.

**Accepted area, complete static-field initializer emission:** integrated `a81ec8de9` removes the
C# `.cctor` driver and seven connected helper decisions, including the identifier predicate’s
receiver-chain callback. Three production calls route directly to N#. Pending initializer and sibling
signature state is N#-owned; the remaining C# producer/parameter changes are mechanical. Literal
semantics, owner identity, lazy creation, declaration/load/store order, lookup/failure phases and
exact BCL calls are preserved. Six direct canonical controls pass; three native runtime/metadata
contracts close the historical coverage gap, with identical baseline/candidate selected 6/6.
Emitter 18,447→18,213 lines and 17,532→17,308 nonblank; 380 other rows and all epoch ceilings unchanged.
Ratchet head `head-v1:109c7a7ac6bb731e`; ownership audit 18/18. Fresh final backend gate at
`c0aaf154` passed in 447s: 590 unit / 7,860 canonical / 52 native projects / 12 throughput / 68 IL; 121 native
declaration controls, SDK/templates/examples green. Boundary and evidence (`2026-09-06-static-initializer-ownership.md`).
Proven prerequisite seed `9b01b93bf` separately passed its 449s fresh gate and normal package probe 3/3;
all 12 live SDK/cache payloads remain unchanged after owner integration. The compiler-only goal remains
active. Next substantial area to assess: complete method/constructor parameter metadata emission,
including optional/default flags, constant assignment and source/external enum-default resolution.

**Accepted area, generic-call binding and return substitution:** moved complete `TryUnifyTypeParam`,
`TryUnifyGenericCallArgument`, `TryUnifyGenericContainer`, `TrySubstituteReturnType` and their
`IsDictionaryLikeCollectionDefinition`, `IsReadOnlyDictionaryCollectionDefinition`,
`IsAnyDictionaryCollectionDefinition` dependencies. All callers of the collection helpers route
directly too; no C# forwarding wrappers remain for these seven decisions. Preserve mutable binding
writes on later failure, identity versus equality, reflection read/failure order and the deliberately
narrower return substitution semantics. The expression/IL-emission callers hold separate emitter
state and remain open compiler debt; this boundary owns complete data/type decision methods.
Sol Max implements and Terra Max owns canonical controls; Astra reviews, integrates and gates.
Baseline is clean/pushed `c3f7b5109`, with the previous fresh accepted gate and verified immutable
CLI preserved in `/private/tmp/nsharp-generic-binding-ownership-20260906/baseline.json`.
Boundary and evidence (`2026-09-06-generic-binding-ownership.md`). Integrated owner `3949eb515` removes all seven methods with fifteen direct N# routes;
canonical `6/6` passes after fresh emission. Native migration `14f6c4f3b` deletes three C# methods
and preserves their exact source/success/exit/stdout assertions in N#: baseline and candidate `7/7`.
Native declarations `118/118` retain identical baseline names/outcomes, audit `18/18`. Emitter
18,621→18,447 lines; C# tests 4,330→4,178, assertion markers 404→392. All 379 other ratchet
rows/epoch ceilings are unchanged. Complete proposed source compiles with accepted SDK; no seed
update. Fresh backend gate passed at `5386e603` in 448s: 590 unit, 7,849 canonical, 52 native
projects, 12 throughput cells and 68 IL assemblies; SDK/templates/examples green. All 12 live
seed payloads remain unchanged. Compiler-wide ownership remains open.
Next substantial area to assess: the complete static-field initializer emission group, including
parameterless-call parsing, literal emission, floating parsing and the identifier predicate’s other
receiver-chain caller; preserve the sibling-method state and eliminate callback ownership together.

**Accepted area, sibling-call constraint validation:** moved the complete
`TryValidateGenericSiblingConstraints`, `HasPublicParameterlessConstructorForConstraint`,
`BoundSatisfiesBaseConstraint`, `BoundSatisfiesInterfaceConstraint`,
`TrySubstituteGenericTypeArguments`, `InterfaceEqualsOrExtends` and
`AnyInterfaceEqualsOrExtends` decision group. Use the existing N# definition resolver lazily;
its surviving C# forwarding wrapper is mechanical and not an alternate decision owner. Preserve
callee positional rows, first-hit source identities, recursive substitution, reflection/lookup
failure phases and source interface inheritance scans. Sol Max implements in an isolated worktree;
Terra Max supplies canonical N# controls. Root integrates, owns ratchet/seed/gates and pushes.
Actual explicit-enumerator source proved one necessary seed dependency: closed genuine BCL
`List<T>.Enumerator` over an admitted source-builder element. Runtime `List<Type>.Enumerator`
already compiles with unboxed state/finally. Prerequisite `7f929aeb2` adds only the N# admission,
with canonical 2/2 and candidate native 118/118 plus addressed IL/finally/no-box evidence. Fresh
seed gate passed at `dd4d945e` in 452s (593 unit / 7,835 canonical / 52 native projects / 68 IL).
Setup and packaged verification passed 4/4, with all 12 SDK/cache payloads matching the Release
build; receipt `/private/tmp/nsharp-sibling-constraint-ownership-20260906/seed/acceptance.json`.
The full seven-method owner is integrated at `244c0998a`: seven C# decision methods disappear,
six production routes call N# directly, and no C# behavior/test/helper is added. Canonical controls
pass 9/9 (eight new) and the related family 65/65. Integrated CLI build is green; native declarations
pass 118/118 with identical baseline names/outcomes, ownership audit 18/18. Emitter 18,776→18,621
lines, 17,844→17,699 nonblank; all 380 other ratchet rows and epoch ceilings are unchanged.
Fresh backend gate passed at `0bf7d65c` in 449s: 593 unit, 7,843 canonical, 52 native
projects, 12 throughput cells and 68 IL assemblies; SDK/template/examples green. All 12 live SDK
payloads still match. Acceptance (`2026-09-06-sibling-constraint-ownership.md`).
Next: assess the connected generic-call inference and return-substitution group with its complete
callers and collection-definition dependencies; compiler-wide ownership remains open.
Baseline: clean/pushed `087d6d9e1`, verified prior gate and immutable CLI receipt
`/private/tmp/nsharp-sibling-constraint-ownership-20260906/baseline.json`. The independent editor
checkpoint is ready and isolated in the broader backlog; its gate and visual evidence are preserved.

**Last verified area, generic-constraint application at `be3defa12`:** generic-constraint declaration/application plus consumed-map
construction: `TryApplyGenericParameterConstraints`, `TryApplyDeclaredTypeConstraints` and
`BuildGenericInterfaceConstraintMap`, including necessary dependencies, move to N# with direct
production calls and canonical assertions. This replaces the map-only next cut; preserve attribute,
base/interface application order, partial outputs/mutations, lazy map allocation and shared identity.
The actual proposed source proved one seed dependency: `GenericTypeParameterBuilder.SetInterfaceConstraints(Type[])`.
Attribute and base setters already compile using local receivers at the original read phase; no rows
are added for them. The single N# binding admission has positive canonical and native invocation
controls. Prerequisite `eb750c4fa` passed fresh backend gate
`/private/tmp/gate-20260906-constraint-seed-r1` (593 unit, 7,822 canonical, 52 native projects,
68 IL assemblies). Setup and both-feed publication passed; the packaged SDK passed 9/9 direct
setter/integer controls with all 12 package/cache payloads matching the Release build. Receipt:
`/private/tmp/nsharp-constraint-ownership-20260906/seed-acceptance.json`. The complete proposed
production owner is integrated: four C# methods removed, fourteen direct N# routes, emitter −107
lines. Fresh main canonical controls pass 56/56, existing native declarations 115/115 with baseline
outcomes unchanged, ownership audit 18/18. Fresh backend gate passed in 468s: 593 unit,
7,833 canonical, 52 native projects, 12 throughput cells and 68 IL assemblies; SDK/template/examples
green. Acceptance (`2026-09-06-generic-constraint-ownership.md`). The live seed remains verified.
The selected sibling validation area above supersedes this prior next-area cursor. After its
checkpoint, assess the connected generic-call inference and return-substitution group with its
production callers and dependencies. Task 015 remains open.

**Error-docs arc:** MERGED at `08ec08a82` (branch tip `706d37c9f`), gated green in r19 as part of `af07060ac`. See §4.11.

**Takeover integration (2026-09-04):** started at clean/pushed `6ea697316` on `systems-language`.
The diagnostic-honesty slice is merged at `f83bf86e2`, the N# NL924 boundary at `16784b0e1`, scoped
`typeof` admission from `629c727a5`, and proven S2.1(f) plus its shared-empty correction at `dd4853044`.
The editor correction is merged at `1527e823` and visually verified after reinstall. **Product tip
`a0380b68` passed fresh VS Code-enabled gate r26 in 8m20s: unit 593, estate 7,650, VS Code 36,
all native suites and IL verification of 68 assemblies.** Log: `/private/tmp/gate-20260904-takeover-r26/gate.log`.
The final documentation checkpoint is verified by a consecutive fresh gate recorded at
`/private/tmp/gate-20260904-takeover-r27/gate.log`; inspect its source SHA and verdict before push.
The r25 retry exposed missing bootstrap versions in a partially populated dependency cache;
reseeding now runs even when the package-ID directory exists. The first run (r24, `242e401d`) had one installer dry-run unit failure;
the exact test and complete compiled unit suite then passed. The gate now retains assertion details;
no installer test was weakened and the initial failure remains unexplained.
Verification record (`2026-09-04-takeover-verification.md`). The earlier r23 tip was `1cd8ec19c`
(unit 593, estate 7,630, VS Code smoke green); log `/private/tmp/gate-163317/gate.log`.
A focused slice result is not a new full-gate verdict.

### Queue state (`tasks/README.md`)

| task | state |
|---|---|
| 001–014 | accepted, boxes checked (acceptance commits in §4) |
| 015 | **box UNCHECKED — reopened at `6fcb41f64`**; the `015-A` arc closed at `87afbcb39`; B1–B16 landed, B17 waits on the writer/type-universe prerequisites below |
| 016 | complete — `Parser.cs` deleted; box checked; one optional bookkeeping follow-on (see §4) |
| 017 | complete — entire Analyzer class solely N#-owned and C# owner deleted; box checked |
| 018 | complete — systems-analyzer policy N#-owned; box checked |
| 019 | complete — `DocQuery.cs` deleted at `dc2c4ae20`; box checked |
| 020 | complete at `530bfbc85` (45 slices); box checked |
| 021 | audit complete at `6fcb41f64`; **box deliberately unchecked**. Compiler-only completion follows the active contract above. The historical writer/type-universe/NativeAOT route remains a separate branch backlog; writer work requires a demonstrated ownership dependency |
| 022 | slices 2a–2e, 3a and 3b landed; the `MetadataLoadContext` surface is N#-owned and `Analyzer.cs` is 2,357 lines. Slice 4's `EditorTypeCatalog` and `TypeResolver.cs` shrink (373 → 61) are merged `f8993ab0c` and gated r22; **4d package/catalog-growth, completion acceptance and lifetime checks passed visually during takeover; the discovered missing import edit is fixed at `1527e823`**. 2f-b catalog-based type admission is merged (38 shapes: 37 pass / 1 catalog miss); slice 5 waits for 023/3 — §4.11 |
| 023 | S2.2(a)–(l) and recorded prerequisites landed. Complete entry-point selection/wrapper owner is N#; C# −40 lines, awaiter keyed. Fresh backend gate at `efa3a8cab`: 593 unit /7,821 canonical /115 declarations; fixed 94-image corpus and strict 258/435 unchanged. Current area: complete generic-constraint application, declared-owner lifting, map production and safe-array dependency. — §4.12 |

### Visual IDE verification — DISCHARGED 2026-09-02; D1–D4 FIXED, merged and RE-VERIFIED VISUALLY at `529ad23bf`

Verified against `d26460045` with VSIX 0.6.0 (sha256 `853abbfc…8568`, LanguageServer.dll 10:58) in VS Code 1.134 on
`examples/12-multi-file-projects/WeatherDemo` and a systems probe; record, 21 screenshots, the `nlc --systems-report`
comparison and the language-server log are at `artifacts/ide-verification/2026-09/README.md` (branch
`verify/ide-2026-09`, commit `94884528f`, merged). Computer-use was user-approved on 2026-09-02; VS Code is click-tier
(no typing), so nothing was verified by keystroke workaround. **PASS**: syntax highlighting; live NL202 with the
full-sentence headline and Elm body, squiggle exactly on the offending token, cleared on revert (the four-arg Analyze
fix, in the editor); the parser cast-lookahead fix (`print(x)` then `sum := 0` — no false NL101/NL301/NL001, `sum` hovers
as a local int); hover on user functions and record members; go-to-definition and find-references across files;
the NL002 auto-import quick fix offered and applied; NSYS010/NSYS050/NL001 identical to `nlc check --systems-report`.
**BLOCKED (tier)**: rename — the widget opens with the right placeholder but cannot be typed into or confirmed.
**Re-verified 2026-09-02 evening at `529ad23bf`** (VSIX sha256 `2499bb3b…5bea`, LanguageServer.dll 20:39, VS Code 1.136, a
server process started after the install; record, 24 screenshots, the format probe sources and the server log at
`artifacts/ide-verification/2026-09-02b/README.md`, branch `verify/ide-2026-09-02b`, commit `b00eeef4d`, merged
`f9ad44dda`). **ALL SIX PASS**: (1) D3 member completion after a trailing `.` — properties/methods only, no scope names,
keywords or accessors; (2) format-on-save — the hand-wrapped call one argument per line with the closer alone, the long
single-line call untouched, the hugged lambda kept, the multi-line `[trusted(reason:, owner:, review:)]` and the `"""`
raw string byte-identical; (3) D1 `{forecast.TemperatureC}` hovers `int`; D2 BCL hover carries signature, declaring type
AND the reference-pack summary (`AddDays`, `Now`, `Length`, `ToArray`, `ToUpper`), controls unchanged; (4) D4 NL002
squiggles on `StringBuilder`, the import fix offered at the first, middle and last column of the name and not on `new`,
applied after the last import, diagnostics cleared; (5) summaries under every BCL signature, first metadata hover ≤1.2 s,
later ones immediate; (6) `Next(-20, 55)` → `int Next(int minValue, int maxValue)`, `Next(summaries.Length)` →
`int Next(int maxValue)`, no overload suffix.
**Three observations filed as chips (not failures):** O1 — completion lists identical duplicate rows per overload
(`Split` ×9, `IndexOf` ×6) with properties after all methods (would fail the May headless `duplicateLabels` check);
O2 — `service.` offers the file-private camelCase field `summaries` from ANOTHER file (a visibility leak: file-private
members must not be offered across files); O3 — `[trusted]` without `review:` plus `[memory(safe)]` reports two
NSYS100. **Harness finding:** `reload-vscode-extension.sh`'s kill step (`killall … || true`) silently failed three
times while VS Code was self-updating, so the window kept a stale extension host and the first verdicts were taken
against the old server (kept under `stale-385b7e8d1/` as evidence only, then re-run) — the script must wait for
`pgrep -x Code` to be empty and print the new server's start time.
- **D3 — FIXED, merged `87ec6b9d1`; D2 — FIXED, merged `26592a954`; D1 — FIXED with D2; D4 — FIXED, merged `ef0a5bf65`.**
  The decodes are in §4.10; the visual proof is the record above.

### Takeover checkpoint and next ownership slices

The coordinator owns this cursor and landing order. Implementation worktrees are durable under
`/private/tmp/nsharp-agent-wt/`; each owner commits focused-green slices and pauses clean before the
fresh integration gate. No agent republishes the SDK or runs an independent product gate.

| stream | integrated result | evidence and remaining boundary |
|---|---|---|
| writer / `stream/023-s2-writer` | S2.1(f), `dc3131202`, plus shared empty row `08c67e468`; merge `dd4853044` | Pre/pre, pre/historical, pre/cache and historical/cache each compare 94 assemblies with zero IL/output-set/outcome differences; 73/75 projects and 2,117 native tests per arm. The two identical NL402 template declines remain. One-byte mutation changes the predicted assembly and stdout. Proof (`2026-09-04-s21f-parity-proof.md`) |
| type rules / `stream/022-s3b2-load-surface` | 2f-b `629c727a5`: scoped source/catalog/alias resolution and exact external identity admission | 38-row matrix **16 pass / 22 decline → 37 pass / 1 decline**. `Uri` is missing from the product catalog; the handoff's 22/22 catalog claim used a different probe. Source-builder generic lowerings retained after a real audit regression. No C# or SDK change |
| internal errors / `stream/invariant-diagnostics` | N# boundary `e885d7926`, merge `16784b0e1`; portable newline contracts `35ee5d396` | Escaping CLI exception renders NL924 on stderr and exits 2; synthetic exact output plus production Main invocation tested. `nlc run` still forwards child exit 2 without inventing NL924. Full Execute migration remains blocked by the measured dependency/mixed-language boundary; C# dispatcher ownership is not claimed retired. Decode (`invariant-diagnostics-boundary.md`) |
| diagnostic honesty / `stream/diag-honesty` | NL002 import-hygiene wording, merge `f83bf86e2` | Child exit status and complete error output replace the inherited weak failed-build comparison; unsupported “and run” claims removed. Admission reconciliation `a810444c9`, merge `27f06a531`, verifies all fifteen parameter-and-boxing pairs build both ways |
| editor acceptance / `codex/ide-auto-import` | `c370be48f`, merge `1527e823`: completion now supplies its required import | N# placement shared with NL002 quick fix; C# scope policy removed, host 638 → 620 lines. Native wire 11/11 over 15 applied/check fixtures. Rebuilt/reinstalled editor: package import accepted, interior suffix replaced, multiline header/docs preserved, NL002 quick fix applied; final workspace No Problems. Fresh server 1684 exited on window close |

**Integration procedure:** build the merged CLI and pre-check affected native projects. Derive every
ownership repin from the OBSERVED merged tree, on both keys, without increasing a ceiling. Root format
check before each commit. Pause all implementation and sweep work, require clean committed worktrees,
then byte-copy with `.claude/worktrees` and `artifacts/from-worktrees` excluded. Backend-only writer
checkpoints use a fresh `VSCODE_TESTS=skip ./scripts/test-all.sh --commit`; IDE-affecting slices require
VS Code enabled plus extension reload and visual verification. The completed takeover wave used that
IDE-enabled procedure. Log outside the copy, check for another gate first, never kill the gate driver,
and push only the exact gated source revision. SDK/feed publication is coordinator-only at a committed,
gated prerequisite boundary before the estate consumes newly admitted shapes.

**Superseded map-only brief (expanded to the active area above):** S2.2(m): constrained-call map production (`2026-09-06-s22m-constraint-map-next-cut.md`).
S2.2(l) is accepted: the complete assembly entry-point selection/wrapper driver now lives in N#,
with one mechanical C# forward and the reached awaiter local keyed through the existing catalog.
Remaining call/type/local/maxstack work, S2.3–S2.6, 022/5 NativeAOT and final ownership audit stay open.

**Goal checkpoint (2026-09-06):** S2.2(l), product `070ad0a49a08715fb9274c71a77f260f6aae1c6d` (Sol `e339f954d`),
tested source **`efa3a8cabdd75eb5f49cf97d40eab07c1d14f67e`**. Emitter **18,883 lines /17,947 nonblank /983,112 bytes**
(−40 /−37 /−2,422); AddType **36 /12 files /22 keyed /14 handle-only**.
The measured ownership audit is 17/18 before repin and 18/18 after; all 381 rows remain, other 380 unchanged.
Head `head-v1:da11bbd5a730b7f2`; no epoch ceiling grows.

Producer 14/14 and independent realization controls 4/4 preserve live indexed reads, static first hit,
partial output, wrapper declaration/plan/GetIL timing and the actual consumed keyed awaiter pair.
Fixed f543 corpus: **75 targets /73 successes /94 normalized images /2,184 native passes per arm**,
zero image/set/outcome differences and the same two NL402 template refusals. Current native declarations
**115/115** through both immutable compilers, normalized whole images equal. Strict same-source stdout
is byte-identical: **258 findings across 435 production files**, with baseline rows retained.

Fresh backend gate at `efa3a8cab` passes in **461s**:
**593 unit /7,821 canonical /115 declarations /7 Reflection.Emit /15 records /18 audit**,
52 native projects and 68 IL assemblies. VS Code was skipped for this emission ownership move;
k's IDE evidence remains separate. Benchmark correctness passes; front-end timing was unjudged under host load.
All 12 verified l1 SDK payloads remain unchanged; no republish is needed for this ownership-only slice.
Proof (`2026-09-06-s22l-parity-proof.md`); gate, documentation and exact-push receipts at
`/private/tmp/gate-20260906-goal-s22l-r1/`. Legacy validation remains bootstrap debt. Tasks 015/021/022/023 stay open;
Astra plans/reviews/integrates, Sol/Terra execute.

**Next independent type slice:** 022/2f-b2 extends the existing static-call route. At `5ac4faa79`,
`TryEmitStaticCall` already calls the N# planner; its 865-line method includes source dispatch and an
822-line external fallback with 63 top-level conditions. It cannot be deleted by adding routing that
already exists. The first candidate is trailing null-reference optional arguments through existing
`ResolveOptionalFill` / `AppendOptionalFillRuntimeSelection`, replacing the two exception-helper arms.
Before deletion, prove contextual-lambda and unplannable-argument coverage, source shadowing, overload
ties and runtime/MLC defaults. Read-only decode (`2026-09-04-static-call-next-cut.md`).
Coordinate exclusive emitter ownership with the writer. Then 2f-b3 construction,
2f-c declaration-name rows (re-measure the count), 2f-d duplicate runtime type
predicates and 2f-e estate deletions. Stop at a committed/gated SDK republish before estate code uses
newly admitted shapes. 022/5 NativeAOT and 015-B17 remain parked; 021 is re-audited after 022/023 land.

**Remaining follow-ups:** estate import hygiene through semantic lint (306 test files and 215 literal
`import System` lines at `5ac4faa79`, not an unused-import count) plus gate-lint consistency;
installer dry-run Bash SIGCHLD/printf race hypothesis and inherited install-directory override
(see the S2.2(b) proof; twenty traced dry runs passed, cause unconfirmed);
external-call constant conversion at the call site;
isolated gate commit stamping (`cliCommit` currently unavailable inside its inner copy).
Source chips to re-measure: qualified static receivers, `DateTime.TryParse`, `default`, dotted unresolved
types reported as NL103, NL312/NL006 duplicate reporting, bare-statement `new Box()`, and top-level
same-name arity. Tooling chips: `query symbols` field/property names, `Id: Guid { get; }` parsing,
struct-field writes/union-payload reads, `query hover` daemon support, and SignatureHelp text scanning.
The self-hosting decode (`2026-09-04-self-hosting-next-cuts.md`) revalidates 52 lint findings plus
208 analysis findings at `5ac4faa79`; it identifies twelve proven production import removals, the
qualified-static-receiver cause of all sixteen NL301 rows, and the separate expected-type leakage
behind five reflected NL402 rows. These are execution candidates, not completed fixes.
Quiet-box compile-time evidence is **complete at `1527e823`**: load 1.71/10 cores, five-run
front-end build median **8,098 ms** within the unchanged **11,802 ms** limit; check median 28,415 ms.
Both commands still exit 1 on strict compiler sources. The verification decode (`2026-09-04-takeover-verification.md`) records the scope and raw logs; no baseline was changed. Current corpus census is **75 tracked projects**,
with **74 in the compile-time pin** because it excludes its own project, and 46 native projects.

**Owner choices preserved:** docs retain `https://schneidenbach.github.io/nsharplang/docs/errors/<code>`;
`docs.n-sharp.dev` has not been provisioned. Existing orphan servers (1007 and 37105 measured at takeover)
and the owner's three nested `.claude/worktrees` sessions were left untouched. The completed
`stream/soundness-rules` branch was safely deleted after its merge ancestry was verified. Check current
branches/worktrees before another diagnostic-fixture regeneration; the separate golden-fixture session
mentioned in the handoff has no new landing claimed here.

### `015-B16` — door kind 7 (Parenthesized) and door kind 55 (`typeof`) — LANDED (record; numbers in §4.1)

Decode tip `8cf40128a`; ZERO C#. Four files: `ColumnarMethodBodyPlanner.nl`, `ColumnarTypeOfPlanner.nl`,
`ColumnarMethodBodyFacts.tests.nl`, `columnar-emit-facts/DeclarationAndLiteralEmitFacts.tests.nl`. Every
proof in the bar ran green; the numbers are in §4.1 and the coordinator commits.

- **The brief's kind-7 basis is OVERTURNED, and the code says so.** `FacadeRootMayNeedFacts` and ALL EIGHT
  cascade owners' `MayPlanRoot` open with `UnwrapParentheses` — TEN copies of that helper exist, one per
  owner — so for nine inner kinds the host never reaches `case 7`: the OWNER claims the OUTER node. Every
  owner's `TryAppendRoot` unwraps too, so ONE child recursion reproduces BOTH host routes.
- **CORRECTION 1 — the pin count is EIGHT, not seven.** The source-text census found seven; the eighth was
  the ledger block's `assert claimed == 13`, a COUNT assertion no textual census can see.
- **CORRECTION 2 — the estate baseline at this tip is 7,192, not the inherited 7,190.** `577d756ad` (the
  raw-interpolation removal) landed between B15's `40e0cc20e` and this tip and carries +2.
- **CORRECTION 3 — the kind-7 arm WIDENS NOTHING; it inherits the child's claim class exactly.** Predicted
  25 probe movers, measured 24: `return (!flag)` does NOT move, because the door's kind-11 arm claims only
  a unary over a LITERAL. The door was right and the prediction was wrong.
- **CORRECTION 4 — the child-count guard is LOAD-BEARING.** Removing it is not an equivalent mutant: it
  gives UNBOUNDED `TryAppendValue` recursion and a test-host STACK OVERFLOW, isolated to one block.
- The hazard held in bytes on BOTH CLIs: `return -5` is `1f fb 2a` (adopted, pre-negated) and `return (-5)`
  is `1b 65 2a`. `IsHostAdoptedReturnShape` must NOT unwrap — control C3 proves it by breaking that pin.
- `return (null)` fails to compile on BOTH CLIs, identically: the kind-5 refusal stands.
- Kind 55 is the cascade's FIFTH and ONLY UNCONDITIONAL arm, so a door decline can only narrow the BODY.

### Next briefs (in order)

Use the active-slice and landing tables above. Task 023's writer is the dependency path to retiring
Reflection.Emit and the C# emitter; task 022's catalog work proceeds independently until its writer boundary.
The composed receiver (015-B17), remaining B-arc coverage and real async lowering (015-D) remain open.
Task 021 is re-decided by measured ownership and product evidence after the writer and type universe land.
The earlier Reflection.Emit-only plan is historical and was withdrawn by the decision below.

Decided (2026-09-01/02, the owner choosing "whatever is best long-term for the language"):
- File task 022; the formatter wraps gofmt-style (author-preserving). The 2026-09-02 morning ruling "shelve the
  `MetadataBuilder` writer, port 015-E on Reflection.Emit" is WITHDRAWN the same evening by 022/2h's measurement
  (`decodes/2026-09-02-universe-a-viability-decode.md`): `PersistedAssemblyBuilder` cannot reach one type universe —
  `MakeGenericType` refuses a `TypeBuilder` argument whatever the builder's core, `MakeGenericSignatureType` reaches
  no member, and every hybrid writes a second corelib `AssemblyRef` and does not bind. **Decided: task 023 — the
  ECMA-335 writer as the SECOND executor over the same plan rows, spelled from N# (slice 1 is the spelling-gap decode
  and the language slices it names), then the one universe through it, then Reflection.Emit and `ColumnarIlEmitter.cs`
  deleted.** Task 022 slice 2 closes at 2e (ref-pack coring, the Cecil corelib→contract rewrite deleted) plus the
  loader retirements that survive; its slices 3a/3b/4 (the analyzer's and editor's universe) are independent and
  proceed; slice 5 (the native `nlc`) waits for 023 slice 3.
- **`MEASUREMENT-VERDICT-2026-09.md` §7 → option (b), as a RE-AIM, not an abandonment.** `ColumnarIlEmitter.cs`
  is declared a reviewed mechanical host: non-growing under the ratchet, its user-facing sentences pinned by
  native contracts, the door keeping everything it has claimed. The ownership END STATE stands; what changes is
  the route and the order. 015's next slices, in order:
  1. **Emit-path regression** — DONE `e531353f0` (8.4×: `ColumnarExternalTypeCatalog.TryGet` built and disposed a full
     `ExternalAssemblyScan` per cache miss, 2,952 per emit; it now retains Prepare's scan). Shipped in the 0.1.0 SDK
     packed from `385b7e8d1`.
  2. **Self-hosting**: make `nlc build` and `nlc check` pass on the compiler's own sources (the 45 strict-lint
     findings, then the 198 MLC-type-model analysis errors), so the gate covers emit and the by-name SDK
     exception dies.
  3. **The native-kernel June gap**: measure the columnar port's emitted IL around the vectorizer helpers and its
     scalar codegen against the ILCompiler's.
  4. **Task 022** slice 1 onward — IN PROGRESS (`stream/022-s1-aot-floor`; §4.11).
  5. **An incremental skip in the SDK build** — DONE (`Sdk.targets` stamp-keyed `Inputs`/`Outputs` on `EmitNSharpIlAssembly`;
     no-op product build 0.93 s through the shipped SDK; the commit gate 28 m 44 s → ~15 min).
  6. Ownership resumes through **task 023, the ECMA-335 metadata writer** — SUPERSEDING the 2026-09-02 "015-E on
     Reflection.Emit" re-aim (decided below, 2026-09-02 evening) — then the B-arc's remaining door kinds as coverage;
     B17 (the composed receiver) stays parked.
  021's closing contract refused a documented C# exception; the owner's decision supersedes that refusal for the
  emitter, and 021's box is re-decided by a measured slice once items 1–2 land.

### Baselines (dated gate evidence and current ownership; re-measure at your tip)

| measure | value |
|---|---|
| unit suite (`tests/Tests.csproj`) | **593/593** in the fresh S2.1(g) gate at `54faf94a`; current checkpoint source/verdict is recorded in the S2.1(h) gate directory above |
| BootstrapServices estate (`.tests.nl` blocks) | **7,666/7,666** in the complete focused run at `0cde66a0`; prior fresh gate `54faf94a` had 7,658. Current checkpoint gate source/verdict is recorded above |
| native projects | 46 `project.yml` under `tests/native`; 75 tracked corpus projects, with pin 74 excluding the compile-time benchmark itself |
| live-tree strict `nlc check` on BootstrapServices | `0cde66a0`: 425 files / 259 results, exit 1; both compilers/current source arrays match exactly. All baseline findings remain; four ColumnarInputs rows move +9 lines with two matching explanation-line changes. `1527e823` was 425 / 260 and takeover `6ea697316` was 423 / 261. Raw comparisons `/private/tmp/nsharp-s21h-check-*.json`, prior `/private/tmp/nsharp-s21g-check-*.json` and `/private/tmp/nsharp-takeover-live-check/`; self-hosting remains open |
| `ColumnarIlEmitter.cs` | 20714 lines / 19703 non-blank after S2.1(h), `0cde66a0`; `Analyzer.cs` 2357 (2,798 before 3b; 3b removed 441 lines) |
| compiler C# files (`src/NSharpLang.Compiler`, excl. obj/bin) | 10 |
| growth-ratchet head (BOTH keys: manifest header AND `OwnershipAudit.nl`) | `head-v1:1a04757c9e9e81ad` (observed on integrated S2.1(h), `0cde66a0`; when two streams repin, keep per row the side that SHRANK the file — ceilings never rise — then `OWN008` prints the observed head; derive the repin LAST, at the commit's own tree, never carry it through a rebase) |
| ratchet epoch triple (immutable) | 381 / `pathset-v1:8a26e1529863444b` / `epochfacts-v1:1b3090747e517fc1` |
| ratchet manifest | 391 lines, no BOM |
| corpus IL harness | 68 projects / 64 built / 3,669 rows / 3,590 keys / door-marker floor 461 keys (B16 re-measure: mirrored paths + a tip-built dep snapshot; the 4 misses are 2 pre-existing NL402 template declines and 2 needing a Playground dll) |
| packaged SDK 0.1.0 in both feeds | packed from `27a6d24f6` on 2026-09-03 ~13:00 (the fourth republish; BootstrapServices.dll md5 `bc9b6e0a…` staging == installed; estate 7,514 through the packaged SDK; probes: construction 42/True/True/outer, override admission `class LengthComparer: StringComparer` prints 2). Earlier packs: `94ff758b5` 2026-09-02 21:15, `71bec2dcb`, `385b7e8d1`. A slice that makes the ESTATE use a shape this package has not admitted is a two-stage boundary — stop before the estate-side step and report. |
| gate | `./scripts/test-all.sh --commit` VS Code-ENABLED (auto) → 132 steps (the `lsp-lifetime` native project joined), `GATE EXIT 0`, **7 m 17 s** at `5f0cae400` (6 m 33 s at `3ba9d6b13` (28 m 44 s skip-VS-Code at wave-3 start; the incremental emit + emit-path fix did it). Steps 3c/allocation stay load-sensitive |

### The verification bar (every B-arc slice; the accumulated standard)

1. **Decode first, in this file, before any production edit.** Every B-slice so far has overturned or
   re-shaped its brief. Write predictions (which bodies move, by name) before running mutations.
2. **Tip bytes read before the edit:** the probe set compiled by a pristine tip CLI and again by the slice CLI;
   `IL_DIFFS=0` (MVID-free SRM body dumps); normalisers proven non-vacuous by a one-character perturbation.
3. **Corpus IL byte comparison, control-first:** ctlA vs ctlB `IL_DIFFS=0` BEFORE ctlA vs slice; KEY-based
   comparison, never raw `diff` (mis-reported by two rows at 320 changes in B12); `nlc test` for `.tests.nl`
   projects (`nlc build` silently under-measures them); the harness must not copy `bin/obj` and must not
   flatten the copy (repo-relative `dll:` deps break).
4. **Liveness:** the door-marker mutation (two markers) — claim rows and live corpus bodies, both predicted
   by name; byte identity alone cannot distinguish a claim from a decline.
5. **Control walk, pristine-bracketed:** compile-checked mutations, predictions written first, single-block
   isolations, captured-bytes restores behind sha256 with the CLI rebuilt inside each restore; an equivalent
   mutant is proven and replaced with an observable variant; a zero-test / no-`Total` run is a NON-VERDICT.
6. **Estate count-diff exact** (tip re-measured in a pristine worktree, which needs a `-c Debug` build first).
7. **Live-tree row-for-row walk** (`nlc check --json` on the same tree with both CLIs, and tip-tree vs
   slice-tree): LOAD-BEARING — it alone caught B10's three new NL011s past a green estate, a green native gate
   and `IL_DIFFS=0`. Never skip it.
8. **Ratchet:** if any C# row moves, the two-key repin is taken LAST (procedure below); otherwise confirm both
   keys unchanged.
9. **Gate:** fresh isolated `VSCODE_TESTS=skip ./scripts/test-all.sh --commit` from a `/tmp` byte-copy that
   excludes nested `.claude/worktrees`, log OUTSIDE the copy, launched detached, `pgrep test-all-core.sh`
   empty first; NEVER signal a gate (its EXIT trap deletes the tree under the live core). Read the verdict from
   the log's `GATE EXIT` line; a log's filename is part of its identity.
10. **Agent hygiene:** progress line every few minutes (the 600 s stream watchdog kills silent waits); never
    `git add -A`; stage only your files; commit coherent slices after focused tests and root format checks;
    agents record §4, while the coordinator owns §1 and `tasks/*`.

### Harness state (inherit exactly)

- Corpus harness: fixed in B15 (no flattening); 68 / 59 / 3,463 / floor 445. Key-based comparison.
- Census regex: three blind spots fixed — `func operator ==(` (B13), conversion operators have no `func`
  keyword (B14), local functions were skipped by `i = j` (B10). `this.count` is a kind-6 identifier the door
  has claimed since B5 (the parser flattens it). Expression-bodied members are NOT claimable bodies
  (`=> a + b` declines while its block twin claims) — census them out.
- Estate runner: the `tail` fix (never pipe a walk through `tail`); restore with
  `-p:NSharpExcludeTests=false --force-evaluate` after ANY other build; exit-0-with-zero-output is a failure.
- Fragment-kind instrument: extend its owner list when a new owner lands; do not re-census.
- Tagged-CLI reachability for the four type-discovery scratch sites: S1 (B8), S2 (B10), S3 (B14) reached;
  S4 unreached as of B15.

### Toolset republish (coordinator only, at a two-stage boundary, from a COMMITTED tip)

1. `git worktree add` a clean tree at the tip; `source scripts/lib/common.sh scripts/lib/packages.sh`;
   `nsharp_pack_package_set "$STAGING" minimal`.
2. Verify `Mono.Cecil.dll` inside the Sdk nupkg; UTF-16-LE scan of the packed
   `tools/NSharpLang.Compiler.BootstrapServices.dll` for the new literals (ASCII `strings` is a false
   negative — .NET literals are UTF-16 in the `#US` heap).
3. Copy all nupkgs to BOTH feeds (`~/.nuget/local-feed` — the one actually consulted — and
   `~/.nsharp/packages`); `rm -rf ~/.nuget/packages/nsharplang.*`.
4. Estate `dotnet restore -p:NSharpExcludeTests=false --force-evaluate` + `dotnet test` with the fresh emit
   confirmed in-log; extracted dll md5 == staging dll md5.
5. A spelled probe project through the PACKAGED SDK: a bare-int control plus the previously-declining shape
   (the CALL, not a bare declaration). Probe gotchas: `import`, not `use`; interpolation call-holes decline
   (`emit.interpolation.split`) — use locals + `Console.WriteLine`.
6. Never pack feeds mid-slice; a mid-slice pack poisons the feed.

### Growth-ratchet repin (taken LAST; two row classes since E1)

`tests/native/ownership-audit/non-nsharp-growth-ratchet.v2.json` (400 lines, no BOM, `schemaVersion` 2)
+ the `ReviewedHeadFingerprint` constant in `OwnershipAudit.nl` — TWO keys, both updated on every repin.
Walks are validated pristine-first (text fingerprints count UTF-16 code units, not codepoints; the pathset
is a sorted newline join). `audit --verbose` prints the observed values to paste; run the project, record
the count before the repin and after it.

**CODE rows** (csharp, typescript, javascript, python, java, native, rust, go, gradle-kotlin — every
implementation language) keep the growth ratchet: immutable epoch ceilings, exact current facts, rows only
removed (`0/0/0/0, text-v1:removed`) or exact-shrunk, and a frozen path set. A new code file is `OWN003`
and cannot be repinned in — admitting one takes a NEW epoch, which is root's call, not a repin.

**DELIVERY rows** (product-config, yaml-config, json-config, msbuild, shell, powershell, policy-data,
gradle-config and every binary language) are reviewed, not ratcheted: the row carries an exact-match
fingerprint plus the line counts the report quotes, `state` is `reviewed`, and it may not spell a ceiling
at all (`epochLines`/`epochNonBlankLines`/`epochAssertionMarkers`/`epochBytes`/`currentAssertionMarkers` on
a delivery row are `OWN001`). Any drift is ALWAYS `OWN005` — review the change, then repin the row's
fingerprint and counts. A NEW delivery file is admitted by adding its row in the repin; until then it is
`OWN003`, never implicit.

The epoch triple (`codeEpochFileCount`, `codeEpochPathFingerprint`, `codeEpochFactFingerprint`) is computed
over CODE rows only, so a delivery repin never moves it; the reviewed head covers every row of both classes.
**E1** is the epoch taken at the bootstrap seed boundary (`c9f87445`): 223 code rows (135 live, 88 removed),
167 delivery rows, `pathset-v2:fbda7fc3d5053525` / `epochfacts-v2:05f608333cab8ef7` /
`head-v2:1b4771b7b5425f11`. E1 recomputed the per-row code ceilings from the tree, so the banked shrink is
locked (live C# epoch lines 38839 → 26376) and most rows now have zero headroom. A `schemaVersion` 1
manifest is refused by one precise `OWN001`. OWN003 also = a gate log inside the byte-copy;
OWN009 = leftover `TestResults/.trx`.

### Product-defect chips (15 filed; state at `ef3ff87c3`, 2026-09-01)

Fixed and merged (see §5 for each decode row): four-arg `Analyze` degraded diagnostics · dead `match`
wildcard arm + missing override-virtual check (now NL311) · `LibraryImport` span marshalling (now NL405) ·
systems policy accepting unresolved members · `nlc tidy` bare-prefix deletion · false NL001 on `off` reads ·
parse failure after bare member access (the trigger was the CAST lookahead crossing a line) · documented `skip`
form failing to emit (two defects: the runner's unlocated one-sentence refusal is now NL323 at the declaration; the docs
no longer promise the form at parity) · NL309 coverage (the filed defect did not exist — the estate had no contract for the
arm; three real holes fixed: struct/record bare-name writes to their own `readonly` fields were silent, the constructor
exemption leaked into nested bodies, and a shadowing local was accused of the field's write). Fixed earlier:
raw-interpolation `:` swallow (`e6aa8c88b`). WITHDRAWN with proof: undefined type names silent at declaration
sites (every probe spelled `Missing`, a real BCL type; two smaller real holes it hid are fixed).

Format non-idempotence + the `.tests.nl` gate gap: CLOSED — the idempotence rule `24befbd97`, gofmt-style wrapping
`8707f046e`, discovery widening `35f2c1fd7`, the 286-file estate reformat `17aa99e58` (fixed point; `nlc check --json`
byte-identical over 26 projects; the reformat drops redundant `public` — the documented modifier rule).
`stream/chip-format-idempotence` and its worktree are deleted (its 233-file reformat `fd13f0d67` never merged). All
fifteen filed chips are closed: locale-sensitive estate blocks (7 defects, 4 of them product: the lint-config severity fold,
two suggestion folds, the CLI's unknown-command echo, and the emitter writing a Turkish İ into CLR method names — the estate
is identical under en-US/de-DE/tr-TR) · playground union shorthand (the runner was a third spelling of `BindingName ?? Name`,
the only wrong one — routed to `AnalyzerPropertyPatternBinding.BoundName`) · playground vs `nlc run` divergences (5 fixed;
`"n=" + 1` is a compiler gap in the primitive-binary `+` arm, filed).

**Wave 3, first slice — the gate-speed slice: DONE as measured.** The gate was emit-bound (8 N# emits per gate), not
unit-suite-bound as first planned; the stamp-keyed incremental emit in `Sdk.targets` plus the emit-path fix took the
commit gate 28 m 44 s → ~15 min. Still open from the original plan: splitting the subprocess-spawning unit tests out,
running independent gate steps in parallel (ratchet line-pinned scripts → a measured repin), and making CI carry the full
gate so no local session waits on another's.

Wave-3 DONE: the gate-speed slice (incremental emit + the emit-path regression; ~15 min gate), D3, D2, D1, the formatter
rule + wrapping + widening + reformat. IN PROGRESS: the formatter data-loss family (`stream/format-rawstring-reparse`: raw
`"""` delimiters dropped by `Lexer.ReadTripleQuoteString`, `let` unspellable, digit separators dropped by `ReadNumber`;
the parser's `CanStartExpression` missing `TripleQuoteStringLiteral` so `return """abc"""` reported NL305/NL312/NL006;
`EndLine` under-reported for multi-line raw literals; 15 `AllocExpression` formatter declines; `--check` returning before
its report on a decline). Wave-3 candidates, remaining: **every printed "Read more" link 404s** — measured 2026-09-02 by the error-docs decode: the
catalog publishes 101 codes (pinned) and `website/docs/errors/` holds FIVE pages (NL105, NL319, NL320, NL324, NL325; NL924's
page lands with 2b-ii-b), the 19 NSYS codes have none, and the host itself — `docs.n-sharp.dev` — is NXDOMAIN (the site
deploys to `https://schneidenbach.github.io/nsharplang/`); the golden suite pins `errors/<category>/<code>` while production
builds `errors/<code>`; three of the five pages are not in the sidebar; 26 of 91 `ErrorCode` members have no production
reporting site (9 dead perf/AOT rows NL950–954/NL960–963 documented in cli-reference as "emitted by the optimizer", 3
lint duplicates NL901/902/904, 14 undecided incl. soundness-shaped ones such as `new AbstractShape()` NL803 and a sealed
base NL802). DONE on `stream/error-docs-pages` (merged `08ec08a82`, row §4.11): one URL constant at the published base (a domain
is still the owner's call), 23 dead rows retired (catalog 101 → 78 = 68 compiler + 10 linter; NL805 by probe, NL302 by call-site
sweep), autogenerated sidebar, contract A (a code without a page cannot be added) and contract B (every page's example is
EXECUTED through the shipped `nlc check`; it caught three shipped-broken examples and five new ones, and grew multi-file,
fence-`title=` and multi-code marker forms because pages could not otherwise be honest), 90 pages, 78/78, the new native
project `tests/native/error-docs-contract` (corpus pin 73). Product defects the page-writing surfaced, QUEUED: the
`<error>` placeholder cascade · NL701's inverted hint · NL321/NL702 suggesting fixes that do not compile · NL001/NL012
counting a write as a use; and a corrected fact: `out` parameters are NOT covered by definite assignment (the old claim in
`memory/components/error-reporting.md` is gone); the analyzer's twelve `InvalidOperationException` internal-invariant throw sites become NL924-class diagnostics; **language gaps found by the page writers (measured by probe):** `default` is unusable in either spelling (`v := default` is NL203; `v: int = default`, the form the message recommends, is an NL103 parse decline) — the message recommends a form the parser refuses; a DOTTED unresolved type (`Sales.Buyer`) is not checked by NL201 and surfaces as an NL103 field-type decline; NL206 and NL302 have no production reporter (an unresolved expression name reports NL301) and join the retirements; `out`-parameter definite assignment is NOT enforced (a `func TryGet(found: bool, out value: int)` assigning on one branch checks clean — NL304 covers fields and locals only; the soundness stream); NL312 and the linter's NL006 double-report the plainest unreachable statement (the O3 class); `new Box()` as a bare statement declines as NL103 although NL313's own hint lists construction as a legal statement; same-name top-level functions of different arity decline as NL103 at the declaration scan (no top-level overloads — either a rule or a diagnostic is owed); an obvious NL304 fix (`let label: string` then assigned on both `if`/`else` branches) declines at emit; **linter defects measured by the lint-page writer:** NL001/NL012 count a WRITE as a use (`total := 0; total = 5` with no read is accepted although the message says "never read"); NL010 is blind to `catch` clause types; NL011's suggestion is misleading (a comment-only catch still reports); NL003 matches literals only; NL020 is mostly shadowed by NL316; NL002's import suggestion is a 25-name whitelist that says nothing for an unlisted name; NL006 never fires alone (`LinterWalk.IsFlowTerminator` accepts a subset of `AnalyzerStatementTermination.AlwaysReturns`, so every NL006 co-fires with NL312 at the same line — one owner should decide); **a door-coverage decode for the 015 B-arc** (measured by the constraints stream at twenty build cycles): the SAME call emits from `AnalyzerConstruction` and declines from `AnalyzerTypeResolver` — the calling class is the variable; a `Dictionary<string, TypeInfo>` declines as a local-initializer VALUE while a constructed one emits; a nine-argument call carrying `AnalyzerAssignability` + `AnalyzerDiagnosticSink` declines same-file; a bool-returning same-file static with `(TypeInfo, List<TypeInfo>, Dictionary<string, TypeInfo>)` arguments declines as a local initializer; a cross-class static returning a user class declines as a local initializer; a `TypeInfo` read from a `List<TypeInfo>` INDEX cannot be passed as a `TypeInfo` argument while one from an `out` parameter can — so the substitution map and the by-index read, the only two ways to reach a bound type, are both shut, and BOTH constraint families stay at the `new` site (2b) until the door admits these shapes; the full record-and-drain attempt, NL924 and the `BeginAnalysis` invariant are preserved at the coordinator scratchpad `2bii-*-attempt.nl.txt` and need only a door that admits them (NL924 is NOT in the tree); **a soundness-rules stream** — seven codes exist in the catalog for rules nothing enforces, measured by probe: `v as string` on an `int` (NL204), a wildcard arm before a live arm (NL502), inheriting a sealed class (NL802), `new AbstractShape()` (NL803), circular inheritance / multiple inheritance / a wrong-arity constructor (NL307/NL801/NL806 reach emit and fail as an NL103 decline); NL010 falsely reports `import System` unused in a file with 105 `Type` references (`ColumnarConstructionPlanner.tests.nl`); `nlc check` never looks at `.tests.nl` while `nlc test` lints them build-blocking (NL002/NL010) and the SDK path lints them not at all — two bars; **206 of 296 `.tests.nl` carry a dead `import System`** (`Type`, `InvalidOperationException` and `typeof` resolve without it), a backlog no gate sees — an estate import-hygiene slice (`nlc fix` across the estate, then a gate step that lints the estate at the `nlc test` bar); the external-call ARGUMENT position for constant conversions (`TryMatchReflectionParameter`, eight call sites) stays unthreaded — a slice of its own; the `compile-time-bench` timing gate must be load-aware — **DONE, §4.10: it reads the one-minute load before its runs and refuses to judge the median at or above 0.2 × logical cores, recording SKIPPED-BY-LOAD with every number; the correctness half still gates**; `nlc query symbols` calls a bare `Name: Type` member a property while the AST, the factories and the metadata call it a field; the documented interface-property form `Id: Guid { get; }` does not parse; `IsSupportedRuntimeTypeName`'s 32-row closed list and `ColumnarTypeOfPlanner.IsSupportedType`'s closed list retired for "a catalog-resolvable type is supported" (2f); a fully-qualified static receiver does not bind without the import; `DateTime.TryParse(s, out d)` is static-member-unmodeled; a field write on a generic struct local and a union case's payload read decline at `emit.local.initializer`; D4 NL002 anchor (DONE); `nlc query type` renders methods as a
`Name(...)` placeholder; hover declines XML doc summaries; call-site overload preference in hover; `"n=" + 1`
primitive-binary `+`; then those found by the chips: `unsafe`/`alloc`/`allow` block bodies unwalked by the linter (NL001
fail-open) · `TypePattern` type references untracked (false NL010) · `nlc tidy --fix` corrupts the mapping
dependency form · tidy's removal filter not scoped to a dependency section (decision) · `where` clauses on
TYPE declarations do not parse · `override` PROPERTIES unchecked · tuple-deconstruction scan crossing lines
(invalid source only) · coloured `nlc` diagnostics write the LITERAL bytes `\x1b[1;31m` instead of ESC (every colourised
line; pre-existing) · the formatter argument-list wrapping policy (decided: gofmt-style, author-preserving — build it before
the `.tests.nl` reformat).

CLOSED: **the documented `skip` form fails to emit** — the defect REPRODUCED on both halves and both are
fixed. The skip CAPABILITY stays declined (§3.7 is unchanged and must not be re-litigated): the form is now
REFUSED by name as `NL323` at the declaration, and the docs no longer publish it. See §5.

## 2. Walls and gotchas

Deduplicated from every slice record in the arc (1,888 raw lines). Check `lang` before writing `.nl`,
`build` before running the estate or a gate, `instrument` before trusting a zero, `process` before
touching git or launching anything long. Attribution is the first finder plus the re-confirmations that
matter; an entry that a later slice OVERTURNED keeps the overturn.

### 2.1 `lang` — shapes the N# toolchain rejects, and the spelling that works

- **FIXED (verified at `cfa0e36a0`, #468 triage F-private-field).** Explicit `private` on fields is metadata-bearing even for lowercase/underscore names. Preserve it
  during formatting; casing-based export equivalence alone does not preserve field CLR visibility.

- **FIXED (verified at `cfa0e36a0`, #468 triage S-for-early-return-dispose).** **Enumerator early-exit lowering (sibling constraints, 2026-09-06):** compiled `for` over the two concrete Lists and an `IEnumerable<ColumnarStructDef>` calls Dispose only after exhaustion, without a protected finally; early return skips it. Actual r4 IL is preserved under `/private/tmp/nsharp-sibling-constraint-ownership-20260906/proposed-owner.il`. The ownership move must use verified explicit enumerator/try/finally source. Correcting general loop lowering remains compiler debt; source `for` alone does not prove disposal parity.

- **FIXED (verified at `cfa0e36a0`, #468 triage S-typeof-void, S-typeof-IDisposable, S-typeof-IEnumerator, S-typeof-IEnumerable, S-typeof-IList).** **Pinned stage-0 fixture types (023/S2.1i):** typeof(void), IDisposable, IEnumerator, IEnumerable and IList<int> decline; use ExecutorVoidType or the existing runtime-Type helpers (generic definition plus MakeGenericType). typeof(Type[]) works. These operand declines did not prove the suspected custom-return limitation: direct typed Complete calls pass. Executed matrix (`2026-09-04-s21i-parity-proof.md`).

- **FIXED (verified at `cfa0e36a0`, #468 triage P-namespaced-call-global-helper).** A namespaced call to a global free helper can emit under stage-0 yet fail strict analysis with NL412. S2.1(h) moved the shared native-flag bodies onto the existing named `ColumnarFunctionInput`, deleted the global helpers and updated callers; keep strict-source comparison beside compiled tests.

**Reserved words.** A reserved word used as a local, parameter or `out` name declines the WHOLE enclosing
declaration and the position is reported at the CLASS or `test` header, naming nothing about the identifier.
The full list is one function, `Lexer.KeywordTypeForText` (85 keywords):

- **PARTLY FIXED (#468 triage S-rw-*, verified at `cfa0e36a0`):** `type`, `file`, `on` and `throws` are now usable names; `partial` and `explicit` give exactly one NL109 at the identifier (reserved by design, #460); every other word here still reports NL109 at the identifier buried under 6-20 cascade diagnostics (#432; ledger F.11). `type` (017/1, the family's first; again 017/9, 20B, 45, 58; 020/41), `newtype` (017/4, 12B, 64),
  `record` (017/5, 18, 53; 019/10; 020/37), `partial` (017/7, 17, 25; 020/11), `record` as an IDENTIFIER (a local named `record` declines the
  whole declaration — chips), `file` (017/9; 018/4;
  019/5, 14, 15, 21; 020/10, 43; 021/3 — a THIRD and FOURTH victim), `union` (017/10, 29, 48, 63; 019/18),
  `match` (017/25; 019/21; 020/13), `must` (017/27), `nameof` (017/50), `base` (017/42, 59), `allow`
  (018/7; 019/18), `alloc` (017/33, 34), `throws` (017/41), `params` (017/62; 016 N+1c/4), `scoped`
  (020/5 — declines at a bare `parse.test` with NO detail; four bisecting rounds), `required` (020/41),
  `on` (017/62 — contextual, so `constructor(on: …)` parses as an `on` statement and dies on the next `=`).
- Usable despite looking reserved: `test`, `field`, `property` (017/64). `.Type` is a legal MEMBER name
  even though `type` is a reserved parameter name (017/3).
- `throw` and `alloc` are keywords in ATTRIBUTE-ARGUMENT-NAME position, so `[allow(throw, reason: "x")]`
  and `[allow(alloc: pooled)]` do not parse while the block form `allow(throw, reason: "x") { }` does —
  the function-level waiver is unwritable in N# source (018/7, 018/8).
- `base` is reserved as a union-case property binding: `case Triangle { base } =>` is NL109 (017/42).
- The mechanical rule: extract the keyword list from `Lexer.nl` and intersect it with every identifier a
  new `.nl` introduces BEFORE the first build (019/18, 019/21). The estate's emit-only path replaces the
  precise `NL109` with a useless `NL103 parse.function`/`parse.struct`, so bisect in a throwaway project
  (019/5; 021/3).

**typeof / GetType surface.** The bullets below record the original reproductions for issue #467.

- **Issue #467 typeof operands.** `typeof(T)` uses `ldtoken T` and `Type.GetTypeFromHandle`.
  The target predicate checks CLR type shape. The native tests cover static classes, enums, non-core
  BCL types, `Nullable<T>`, `void`, delegates, interfaces, tuples, arrays, nested types and source
  declarations. Unbound `List<>` and `Dictionary<,>` parse when the whole argument list is omitted
  and produce generic type definitions, including in attributes. The analyzer resolves operand
  names and reports NL201 for unknown types and NL207 for bad arity, ref-like array elements and
  ref-like arguments to generic parameters that lack `allows ref struct`. Attribute operands also
  credit their imports. `typeof(nint)` resolves to `IntPtr`.
  Tests live in `census-emit-shapes`, `analyzer-error-handling` and `census-source-attributes`.
  A lambda inside a generic method can still decline when its operand uses the method's type
  parameter, and there is no syntax for `Dictionary<,>.KeyCollection`. The compiler's existing
  runtime name lookups remain compatible with the pinned seed.

- `typeof` of an OPEN generic does not PARSE and takes the enclosing class with it (019/2).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-typeof-Console).** `typeof` of a STATIC class does not emit — `Console`, `Enumerable`, `Math` — it is the `abstract sealed`
  SHAPE, not the assembly (019/2, 019/22-2, 017/23, 017/55).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-typeof-Uri and the rest of that list).** `typeof` of a type outside the core library does not emit: `Uri`, `ConsoleColor`, `Guid`, `Regex`,
  `HttpClient`, `JsonSerializer`, `Path`, `File`, `Environment`, `MemoryStream`, `Stream`, `FileStream`,
  `TextWriter`, `StreamWriter`, `StringBuilder` unless fully qualified, `StringComparison` and every enum type,
  `Nullable<T>`, `void`, `Delegate`/`MulticastDelegate`, `IEnumerable` (non-generic), `IAsyncEnumerable<T>`,
  `ICollection<int>`, `IList<int>`, `HashSet<int>`, `Queue<int>`, `SortedSet<int>`, `Span<int>`,
  `ValueTuple<…nested…>` (017/2, 2, 6, 13, 26, 28, 30, 32, 36, 41, 56, 59; 019/2, 6; 020/11, 12; 015-A0,
  A1, A3+A4, B11). `object`, `string`, `int`, `int[]`, `DateTime`, `Task`, `List<int>`, `IEnumerable<int>`,
  `StringComparer`, `Process`, `Type`, `Version`, `Exception` DO bind.
- The door is `Type.GetType("<metadata name>")` (assembly-qualified only where the type is neither core nor
  forwarded — ``Stack`1`` needs `, System.Collections`, ``Queue`1``/``HashSet`1`` do not), then
  `MakeGenericType`; `typeof(object).get_Assembly().GetType(...)` is the compiler's own spelling
  (017/2, 3, 23, 36; 019/22-2 — proved reference-identical 9/9).
- **OVERTURNED 2026-09-03 (022/2f matrix, 38 shapes through the branch CLI): `HashSet<int>` PASSES.**
- **OVERTURNED 2026-09-03 (same matrix): `StringBuilder` PASSES, and needs no qualification.**
- **FIXED (verified at `cfa0e36a0`, #468 triage S-typeof-MemoryStream, S-typeof-FileStream, S-typeof-StreamWriter).** **OVERTURNED 2026-09-03 (same matrix): `Stream` PASSES** — `FileStream`, `MemoryStream` and `StreamWriter` still decline.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-typeof-arg-array, S-typeof-arg-nullable, S-typeof-arg-ext-enum, S-typeof-arg-attribute).** `typeof(X)` as a static-call ARGUMENT is narrower still: arrays, nullables and external enum/attribute
  types decline at `emit.call.static-user-argument` while primitives and `typeof(Type)`/`typeof(object)`
  bind (017/13, 64). **The decline SITE moves with the position and does not identify the cause**: the same
  refused `typeof` reads `emit.call.static-user-argument` inline and `emit.local.initializer` once bound to
  a local, so "it declines as an argument" is a wrong diagnosis to draw from the site alone — bind it to a
  local and re-read before concluding, or route the type through `Type.GetType` (022/3a).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-gettype-typed-receiver).** `GetType()` on a TYPED receiver declines at `emit.statement.block-child` (node kind 48) and the error
  names the ENCLOSING METHOD; cast the receiver to `object` first (019/11; 016 N+1c/10). It IS spellable
  when the receiver arrives as `object?` out of an `IList` indexer (020/33).
- `SymbolType.IsSZArray` is TRUE for a POINTER and for a BY-REF on BOTH `RuntimeTypeBuilder` and
  `TypeBuilderImpl` — the landmine at the centre of the type-admissibility family. Guard
  `!IsPointer && !IsByRef` FIRST, in the HEAD, not the arm (015-A6).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-type-bool-properties).** `System.Type`'s boolean properties do not read as properties anywhere — `IsEnum`, `IsClass`,
  `IsValueType`, `IsGenericType`, `IsAbstract`, `IsArray`, `IsInterface`, `IsGenericParameter`,
  `GenericTypeArguments` — the ACCESSOR spelling `get_IsEnum()` binds (019/6, 13; 017/18, 36, 41, 55, 56,
  60; 020/41). The same holds for every reflection property: `get_Name()`, `get_Assembly()`,
  `get_Namespace()`, `get_ParameterType()`, `get_IsStatic()`, `get_GetMethod()`.

**Receivers and chaining.** Every instance call needs a NAMED receiver.

- **Partial, issue #467 member calls.** The regular emitter can use the analyzer's reflected method
  binding to select and type calls including expanded parameters, defaults, runtime generics and
  reduced extensions. It preserves addressable struct receivers and evaluates field receivers once.
  The async and iterator planner can infer generic arguments from parameterless expression lambdas.
  State-machine calls still have their own selection path. Expression-tree arguments such as
  EF Core's `HasKey(p => p.Id)` and constructor arguments such as `new Timer(_ => ..., ...)` still
  decline. The regression tests cover `Parallel.For` (#410), PLINQ chains, a referenced record's
  `with` expression as an argument (#277), and capturing a reference whose member is written (#285).

- **FIXED (verified at `cfa0e36a0`, #468 triage S-chain-member-access, S-chain-index, S-chain-three-deep).** A chained call on a CALL RESULT, on a member-access, or on an ARRAY/LIST INDEX declines
  (`emit.call.instance-member-unmodeled` / `emit.return.expression`); bind the receiver to a local
  (017/5, 6, 20B, 26, 56; 019/2, 6). A three-deep chain `type.get_Assembly().GetName().Name` declines on
  SHAPE, not on member (019/2). SCOPE CORRECTED 2026-09-02 (task 023 slice 1 probes at `94ff758b5`): a chained
  call on a CALL RESULT of an external member now PASSES and runs, as does an instance call on an external
  STRUCT receiver (`OpCodes.Ret.get_Name()`) and an external struct in a plain local — re-measure before
  binding a receiver to a local; the member-access, index and three-deep shapes were not re-probed.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-length-of-call).** `.Length` read off a CALL RESULT declines at `emit.statement.block-child`, while `.Count` off a call
  result and `.DiagnosticId` off a static call both emit — it is `.Length` specifically (020/13).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-prop-of-call).** A property READ chained onto a call result must be bound first (`Only(sink).Severity`, 018/4; 017/16).
- **PARTLY FIXED (#468).** The four index/chain shapes were verified at `cfa0e36a0` (triage S-set-list-index-field, S-set-peek-index, S-set-index-prop-prop). A property SET through a FIELD works on a local or parameter root (`10bf708f0`, S-set-through-field), on a bare or `this.`-qualified field root, a struct field by address, a static field and a nested call result (`17208a654`). An explicit `this.state.N = v` used to store into a same-named LOCAL; `17208a654` fixed that. It STILL declines through a field whose type is a generic parameter (`state: T` where `T: State`; ledger F.R2-generic-field-root). Assignment targets are receivers too: a property SET whose receiver is a FIELD declines where the same
  write through a local compiles (019/19); `list[i].Field = value` (019/10), `state.Depth = state.Depth+1`
  (019/12), `harness.Scopes.Peek().Types[k] = v` (017/63) and `elements[0].Type.Span = …` (016 N+1c/5) all
  decline; a chained property assignment declines where the same chained READ emits (018/1).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-two-hop-external-prop).** A two-hop instance PROPERTY chain on an admitted external type declines (`element.Name.LocalName`),
  because `ColumnarInstanceMemberPlanner.TryGetComposedReceiverType` routes a member-access receiver
  through the STATIC member planner (019/22-1). Method chains are not subject to it —
  `root.GetProperty("a").GetProperty("b").GetInt32()` in one expression emits (020/10-2).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-coalesce-receiver).** A `??`-coalesced receiver declines; `(owner ?? "").GetType()` fails where `owner.GetType()` on a
  non-null `object` parameter compiles (020/41).
- `(p).V` parses as `MemberAccess[Parenthesized[Identifier]]`, not `Parenthesized[MemberAccess]`: a
  parenthesised RECEIVER is claimed, a parenthesised ROOT is not (015-B14).
- `this.count` / `this.Count` are kind-6 IDENTIFIERS, not member accesses — the columnar parser flattens
  them, and `ColumnarExpressionSyntaxFacts`'s own header says so (015-B14).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-chain-off-new).** A call chained straight off a `new` declines (017/57); `new X().Method(...)` declines in
  expression-statement position while the same expression inside an `assert` is fine (017/8).

**FIXED (verified at `cfa0e36a0`, #468 triage S-interp-literal-hole, S-interp-call-hole, S-interp-raw-colon).** **Interpolation.** An interpolation hole containing a string literal or a call declines at
`emit.interpolation.split`, and the decline names the ENCLOSING FUNCTION, not the hole (019/7, 10; the
probe-project gotcha in the toolset-republish procedure). Bind the value to a local and interpolate the
local, or concatenate. `$"…{expr}…"` is ONE literal to a scanner, a defect that recurred in three freshly
built instruments (020/42, 43, 44). In a RAW interpolated string a `:` followed by optional whitespace
SWALLOWS the next brace group into the literal text run instead of opening a hole (020/20, pinned as
measured; ruled a defect and fixed on a concurrent branch — see §5).

**Generics, tuples, spans.**
- **FIXED (verified at `cfa0e36a0`, #468 triage S-generic-method-on-class).** A GENERIC METHOD on a class declines at `parse.struct` naming the class header — a missing language
  construct, not a catalog gap, so NO repin (019/9). Explicit type arguments at a CALL site parse as a
  comparison (`G.Echo<int>(…)` → NL202 + NL411) (019/9).
- **PARTLY FIXED (#468).** A BCL-interface constraint emits on the class and function paths (`c7d7947da`, triage S-bcl-interface-constraint, S-generic-func-constraint), and constraint calls inside async and iterator bodies load (`395168e23`). `List<List<T>>` was verified at `cfa0e36a0` (S-nested-generic-shift). STILL declining: a constraint call inside a lambda in a generic body, on an indexed element (`items[i].CompareTo`), on an inherited interface member, through `IDisposable`, and through a SOURCE interface constraint inside an iterator (ledger F.R2-constraint-*). ~~Classes do not take `where` (016 slice 6)~~ **OVERTURNED (chips 2a/2d/2d-ii)**: `where` parses,
  formats, reaches `nlc query ast` and reaches CLR metadata on `class`, `struct`, `record`,
  `interface` and `union`. A union is TWO owners — base and every case — and the CLR refuses a case
  less constrained than its base. A BCL-interface constraint still declines at
  `emit.type.generic-constraint` (`ColumnarTypeOfPlanner.IsSupportedType` is a closed list), and the
  FUNCTION path declines it identically. Nested-generic `List<List<T>>` trips the `>>` tokenizer —
  write `List<List<T> >` with a space; it emits the identical closed type (016 N+1c/3).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-generic-static-member, N-generic-static-member-call).** A generic static member access does not parse: `ArrayPool<byte>.Shared`, `Result<T,E>.Ok(v)` are NL102 —
  use a closed-generic type alias, and the Result factories are the bare `Ok(...)`/`Err(...)`
  (018/6, 018/8; 015-B7).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-func-over-emitted-type).** A closed `Func<...>` over an EMITTED type is off the parameter surface (`Func<Type,TypeInfo>?` declines,
  `Func<Type,object>?` binds) — it is the type ARGUMENT that is refused (017/12B).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-emitted-type-dict-key, S-tuple-hashset).** An EMITTED type cannot KEY a dictionary (`Dictionary<TypeInfo,…>` declines as field and as parameter;
  `Dictionary<Type,TypeInfo>` is fine) (017/12C). A tuple-keyed `HashSet` is off the surface while a
  tuple-keyed `Dictionary` is on it (017/10).
- **FIXED (#468: the local annotation and nested named tuple were verified at `cfa0e36a0`, triage S-tuple-local-annotation, S-tuple-nested-named; a `null` element worked only in a local initializer there and works as a call ARGUMENT and store value since `fb74867a4`, S-tuple-null-element).** A tuple-typed local needs `let`, a `(`-led type annotation does not parse in local position (tuple type
  references parse only as parameter or return types), a NESTED named tuple is not emittable, and a `null`
  ELEMENT inside a tuple literal declines at `emit.expression.unhandled-kind` (017/51; 020/5, 11).
- **PARTLY FIXED (#468, triage S-tuple-dict-entry-element).** Verified at `cfa0e36a0` over a dictionary declared in SOURCE. Over a dictionary property of a REFERENCED assembly (`PerformanceFactStore.All`), `entry.Key.Line` STILL declines at `emit.if.condition`, while `entry.Key.Item2` emits (ledger F.R2-dep-tuple-names). Reading a NAMED TUPLE ELEMENT off a walked dictionary entry declines at `emit.if.condition` while the
  walk itself emits (020/5).
- TWO span heads, not one: `ReadOnlySpan<T>` and `Span<T>` must stay separate — a folded head differs on
  588 of 20,164 ordered span pairs, including `ReadOnlySpan<int> → Span<int>`, for which no CLR conversion
  exists (015-A3+A4).

**Literals and widening.**
- **PARTLY FIXED (#468, verified at `cfa0e36a0`):** the `long` literal, `ulong == 255` and `long[]` element shapes work (triage S-long-literal-widen, S-ulong-compare-literal, S-long-array-int-literal); the implicit `uint → ulong` widening still declines (S-uint-to-ulong, #363). An UNSUFFIXED integer literal always types as `int` and never widens by magnitude: `let x: long =
  3000000000` declines while `3000000000L` emits, and `someUlong == 255` is NL202 at EVERY magnitude while
  `255UL` passes (020/11; 017/18 `ulong != 0`). An `int` literal into a `long[]` element needs `0L`
  (021/9). An implicit `uint → ulong` widening declines at emit even though the ANALYSER admits it (020/11).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-enum-cast-paren, S-enum-getnames-indexof, S-enum-hasflag):** `(int)c`, `(Color)2`, `Array.IndexOf(Enum.GetNames(…))` and `HasFlag` run; `int(x)`, `Color(78)` and `enum == 78` are not N# (one NL415/NL202 with a hint). Enum → int is `Convert.ToInt32(enumValue)` and nothing else: `x as int`, `int(x)`, `TokenType(78)`,
  `enum == 78` and `Array.IndexOf(Enum.GetNames(typeof(T)), …)` all decline or fail analysis — verified by
  RUNNING the probe (021/2). `Modifiers.HasFlag` does not emit; the route is
  `Convert.ToInt32(a) & Convert.ToInt32(b)` (020/12; 019/13; 016 N+1c/4).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-enum-flag-typed-local).** An enum-flag `|` in a typed-local initializer declines (017/18); a bitwise OR over two enum operands
  declined UNIFORMLY until 017/14 fixed it N#-side through `ColumnarNumericFacts.IsBitwiseEnum` — and an
  enum is NOT another promotable row, the result must keep the ENUM type.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-int-to-nullable-field, S-nullable-compare-assert).** Assigning an `int` to an `int?` FIELD declines; route through an `int?` local. Comparing an `int?`
  against a literal is NL202 inside an `assert` (017/12C, 18; 019/1; 020/43; 021/6).
- Every literal AST node carries its value as a `string`: `new IntLiteralExpression("1", …)`; the type is
  `IntLiteralExpression`, not `IntegerLiteralExpression` (017/30; 019/16; 020/24).
- **FIXED (#468):** a `"`/`\` in a test description now works (verified at `cfa0e36a0`, triage T-test-desc-backslash). Preserving whitespace in raw strings is covered by the parser contract and documented in the language tour (S-raw-string-indent). An N# raw string literal keeps its own indentation — C#'s closing-delimiter indent-stripping rule does
  NOT apply (020/20). A raw `"` or `\` inside a hand-written test DESCRIPTION terminates the literal and
  turns the rest of the file into garbage reported as one `parse.declaration-scan` at `1:1` (020/20).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-empty-array-literal, S-array-size-ctor).** `= []` is not an empty array literal; the estate spells it `new X[](0)`, and array creation is
  `new T[](count)`, not `new T[count]` (017/53, 57).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-maxvalue).** `uint.MaxValue`/`long.MaxValue` are not spelled anywhere in the repository — write `4294967295UL` /
  `9223372036854775807UL`; `2147483647` stands in for `int.MaxValue` (017/8, 49).

**Statements and declarations.**
- `switch`'s case label is `case X => …`, never `case X:`; the colon form gives NL102 and swallows the
  whole switch, so a C#-muscle-memory fixture reaches its arm ZERO times while looking like coverage
  (017/37, 42, 45). A braced case body is FLATTENED into the case's statement list. A C#-shaped
  `switch i { case 2: … }` source does not parse at all (020/30).
- `match` arms are COMMA-separated with no `case` keyword, the guard keyword is `when`, and a
  bare-identifier guard parses as a LAMBDA (`n when n => "x"` reads as `n when (n => "x")`); the type
  pattern is `TypeName binding`, not `binding: TypeName` (017/27, 39, 59).
- **PARTLY FIXED (verified at `cfa0e36a0`, #468 triage S-catch-two-clauses, S-bare-rethrow):** two typed `catch` clauses and a bare `throw` work; `catch ex: T` remains the syntax. `catch` binds with a type annotation — `catch ex: Exception {`, not `catch ex {` — and the toolset takes
  ONE `catch` clause per `try`; a bare `throw` is not a language form, so a non-matching arm must rethrow
  `ex` and resets the stack trace (017/3, 43, 65; 019/22-2).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-return-in-try-finally).** A `return` inside a `try` with a `finally` is NOT a returning path (NL305 at the member's signature
  line); assign to a local and return after the handler (017/10; 020/36).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-while-true-return, S-throw-first-in-block).** `while true` whose only exit is a `return` inside the loop declines at `emit.body`; the working shape is
  a `searching := true` flag (017/32; 018/1). A `throw` as the FIRST statement of a block makes the rest
  unreachable and declines the whole ASSEMBLY at `emit.statement.unreachable-after-transfer` — which is
  also why an inserted `return 1` is not a valid mutation (017/21; 020/9, 16).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-using-new-expression).** `using` is `using name := expr { … }`; the EXPRESSION form is unreachable when the resource starts with
  an identifier, and `using new MemoryStream() { … }` parses the `{` as an object initializer (017/37, 41).
- `for i in 0..n` is NL202 (the collection is a `Range`) — use `while` (020/43). `await foreach x in e`,
  never `await for` (which parses as an `await` expression plus a plain `for` and SILENTLY reaches the
  sync arm) (017/38).
- A `record` declaration REQUIRES a body block, even empty; a bodiless positional record is a parse error
  (018/1; 020/29). A local declaration with an annotation and no initializer needs `let` (017/31).
- The operator-overload spelling is `static func operator +(…)`; the short form parses as a FIELD
  declaration and reports NL109 about the wrong construct (017/46).
- **PARTLY FIXED (#468, verified at `cfa0e36a0`):** block-bodied getters, class-level `const` and mutable static fields work (triage C-getter-expression-property, S-class-const, S-mutable-static-field); a SET-only property still declines at `parse.struct` (S-set-only-property, ledger F.5). No block-bodied properties; a lazy C# property becomes a METHOD (017/3). A SET-only property declines at
  parse (019/2). No class-level `const` and no `null!` — a shared constant is a `static func` (017/25).
  ANY mutable static FIELD declines at columnar emit (020/39; 017/37).
- The postfix null-forgiving `!` is not an N# shape and declines the whole class (017/57).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-free-func-overload, P-same-free-func-two-files, P-same-type-name-two-namespaces).** Free functions do NOT overload, not within a file and not across files, and a free function's name must
  be unique ASSEMBLY-WIDE: a `.tests.nl` helper named `One`/`Names` made an UNRELATED production file
  decline at a site naming something else (017/8, 20B; 018/7, 8; 019/16; 020/8). A NEW N# TYPE NAME must
  also be unique assembly-wide — `class DiagnosticSpan` collided with a dead `struct DiagnosticSpan` and
  the backend declined at `emit.declaration.method-return` on an unrelated member. The arc's costliest
  gotcha; grep the name first (017/16).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-free-func-after-class).** A free function declared AFTER a `class` in the same file cannot be called at all (019/4); a file with no
  namespace emits its free functions onto a class called `Program` (019/9).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-class-overloaded-methods).** A class with OVERLOADED methods declines wholesale at `parse.struct` naming the CLASS (017/27).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-omit-default-free-instance-static, S-omit-default-ctor-local).** Omitting a DEFAULTED parameter declines — on free functions, on instance methods and on STATIC methods
  (re-learned 2026-09-02 as a build failure at `ColumnarParserKernels.nl:8517`, `emit.local.initializer`); pass every
  defaulted argument explicitly there. SCOPE CORRECTED 2026-09-02 (measured at `7af97ac86`, three call positions): a
  CONSTRUCTOR with a defaulted trailing parameter DOES accept an N# caller that omits it, so a defaulted trailing
  constructor parameter is the right way to widen an AST node without moving its hand-built contracts. The decline was recorded by 017/5, 55, 57, 66; 019/1, 10, 20;
  020/6, 9, 18. The converse is fine: an N#-emitted optional parameter IS optional to C# (019/20).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-interface-local, S-readonly-interface-local).** A local of an INTERFACE type declines at `emit.local.unsupported-type` (`IDisposable`, `IEnumerable`,
  `IDictionary`, `Array`); a TYPED local of a read-only interface declines at
  `emit.typed-local.unsupported-type` (`IReadOnlyList`, `IReadOnlyDictionary`) — two site names for two
  spellings of one wall (019/15-2; 020/23, 26, 27). `as IList` is the estate's established idiom.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-narrow-continue, S-narrow-repair-assign, S-narrow-out, S-narrow-isnullorempty, S-narrow-assert, S-narrow-or-guard).** NULL NARROWING survives `return` and `||` but NOT `continue`, NOT a repairing assignment, NOT `out`, NOT
  `IsNullOrEmpty`, NOT `assert x != null`, and NOT a `||`-joined guard; only the POSITIVE `if x != null`
  narrows, and only `nlc check` says so (017/17, 20A, 29, 30, 31, 43, 53, 58, 64, 65, 66; 018/5; 019/10,
  14, 20). `.Value` on a nullable is NL907; `.Value` on a nullable-ANNOTATED receiver is read as the
  language's nullable unwrap and SHADOWS a real `.Value` member (019/22-2).
- `object.ToString()` is typed `string?`, and the columnar backend accepts the un-narrowed form SILENTLY —
  only the analyzer finds it (017/18).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-ref-decimal).** `decimal` is EXCLUDED from the primitive relational domain and still compares, because the OVERLOAD is
  consulted FIRST and `System.Decimal` declares `op_GreaterThanOrEqual`; `bool < bool` is the shape really
  refused (017/53). Separately, the door's `ByRefParameter` claim class carries a recorded `ref decimal`
  DECLINE, kept as a measured limitation rather than widened — the ledger states it only as 015-B6's C10
  back-reference to "the same class of honesty `015-B5` applied to its `ref decimal` decline", so the
  shape's exact site is not written down anywhere in the archive.

**Collections and BCL types.**
- **PARTLY FIXED (#468, verified at `cfa0e36a0`):** `dict.Keys` and `dict.Values` work as values (triage S-dict-keys-values); a `Dictionary<K,V>.KeyCollection` annotation still does not parse (S-keycollection-type, #350). Iterate a dictionary DIRECTLY (`for entry in dict` with `.Key`/`.Value`); `dict.Keys`, `dict.Values` and
  `Dictionary<K,V>.KeyCollection` all decline as values (017/55; 018/5; 019/4, 6, 22-2; 020/10-2). The
  `for kvp in dict` blocker recorded by 019/4 was REFUTED by execution and had the shape backwards.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-dict-to-readonly-dict).** `Dictionary<K,V>` does NOT widen to `IReadOnlyDictionary<K,V>` in any position while `List<T>` widens to
  `IReadOnlyList<T>` in all of them: a read-only dictionary can be RECEIVED by N# and never CREATED by it.
  That asymmetry is what kept `ProjectSnapshot` out of reach of `.tests.nl` (019/21). Root-caused in
  020/10-1: the missing half was a GATE ABOVE an already-published row —
  `TypeInfoIdentityFacts.HasKnownRuntimeGenericDefinition` listed fifteen ONE-argument heads and no
  two-argument one; the wall had been CONTRACT-PINNED as a wall.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-ireadonlyset-count).** `IReadOnlyDictionary`/`IReadOnlySet`'s `.Count` still reports NL303 (019/15-2; 020/10-1).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-ilist-count-foreach, S-interface-to-interface-cast).** An INTERFACE RECEIVER sees only its own members: `IList<T>.get_Item` binds, `get_Count` does not
  (declared on `ICollection<T>`), `foreach` over `IList<T>` declines, and interface-to-interface casts
  decline — route through `object` then the non-generic `IList` (017/12A, 13). Interface member lookup
  ignores BASE INTERFACES on both the analyzer and `ColumnarOrdinaryRuntimeDirectCallResolver` (017/12A).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-derived-into-base-slot).** A derived value does not widen into a base-typed slot: array element stores, `List<Base>.Add` inside a
  call's argument, and `:=` inference all need an explicitly BASE-typed local first (017/11, 14, 36, 58,
  59). A heterogeneous or constructed-element array literal declines at `emit.local.initializer`; the
  estate builds object arrays with `new T[](n)` plus index assignment, an idiom that is LOAD-BEARING, not
  stylistic (020/4; 019/16).
- **FIXED (verified at `cfa0e36a0`, #468 triage P-new-referenced-type).** Constructing any type that lives in a REFERENCED assembly declines at `emit.local.initializer` — the
  reason every native project reaches production types by reflection (020/10-1, 23). A type on the TYPE
  surface is not automatically CONSTRUCTIBLE: `new` is a separate hard-coded C# name table in the emitter;
  use the reflected constructor with an `object?[]` argument array (017/12A).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-unbox-cast, S-tostring-user-class).** A boxed value cannot be UNBOXED by cast, `as` or `is` — compare with `Equals` against a boxed constant
  (017/12A). `.ToString()` on a user N# class or a `TypeInfo`-typed receiver declines; the idiom is
  `boxed := x as object` then `boxed.ToString()`, now in six owners (017/4, 11, 13, 31, 34, 56, 64;
  019/14). An enum's `ToString()` is not in the catalog — write the mapping out (017/47, 64).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-reference-equals, S-assembly-version-eq).** `Object.ReferenceEquals` (capital O) is the reference-identity route and `object.ReferenceEquals` is not
  bound; both operands must be `object`-typed locals, and over a USER type or with a static-property
  argument it declines anyway (017/7, 11, 27, 31, 55, 67; 019/12; 020/12, 45). `==` between two
  differently-typed `TypeInfo` expressions, two `Assembly` references or two `Version` references declines
  (017/4; 020/15; 021/9b).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-xelement-param).** `System.Xml.Linq` is a TOTAL wall at the DECLARATION boundary — `XElement` cannot even be a parameter
  type — so the tempting "C# loads, N# traverses" split does not exist (019/6). Published in 019/22-1.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-bcl-* and the `MetadataLoadContext.CoreAssembly` probe using the cached DLL).** Not modeled at emit: `File.AppendAllText`, `Console.SetOut` (so a `.tests.nl` can CALL a command's
  `Execute` and never SEE what it printed), `CultureInfo` in both directions except
  `CultureInfo.InvariantCulture`, `Regex` construction and static `IsMatch` (only `Escape` compiles),
  `Activator.CreateInstance`, `Task.Run`, `Stopwatch`, `Environment.TickCount64`, `Double.Epsilon`,
  `Math.Abs(double)`, `string.CompareOrdinal`, `StringComparer.Ordinal.Compare`, two-argument
  `string.IndexOf`, `Array.Sort` with a comparer, `List<T>.RemoveRange`, `new Dictionary<K,V>(other)`,
  `new HashSet<T>(source, comparer)`, `Directory.CreateTempSubdirectory`, `Directory.GetParent`,
  `Assembly.GetTypes`, `Assembly.get_FullName`/`AssemblyName.get_Name` (OVERTURNED — both ARE on the
  surface, proved by execution in 017/65), `Type.GetMethod(string, BindingFlags)`,
  `Type.GetFields(BindingFlags)` (OVERTURNED — published, 019/2), `MetadataLoadContext.CoreAssembly`,
  `SearchOption.AllDirectories`, `System.Random`, `System.Text.Json.Nodes` construction, `JsonElement`
  enumeration and indexing, `ProcessStartInfo.RedirectStandardInput`, `System.Reflection.Metadata` in
  every spelling (LIFTED by 023/1b -- the assembly is the 28th `CommonAssemblyNames` entry and the
  writer's classes and 31 handle structs are admitted; the SRM ENCODER structs are refused by design) (017/3, 7, 13, 14, 21, 22, 30, 32, 36, 37, 48, 62, 66; 019/5, 6; 020/10-2, 14, 16, 39,
  40, 41, 42; 021/6, 9, 11). `Enum.Parse` and `System.Text.Json` cannot COEXIST in one compilation unit,
  and splitting into two `.tests.nl` does not isolate it — a native project compiles as ONE unit (020/39).
- **The columnar surface binds the CULTURE-SENSITIVE overloads by default and says nothing.** A bare
  `.ToLower()`, `.ToUpper()`, `.StartsWith(s)`, `.EndsWith(s)` or `.ToString()` on a numeric value needs no
  `CultureInfo` argument, so it compiles everywhere and reads `CurrentCulture` at run time — 021/6's
  "the compiler is a stronger guarantee than a contract" holds only where `CultureInfo` is SPELLED. The
  spellings that work and are invariant: `.ToLowerInvariant()`, `.ToUpperInvariant()`,
  `Char.ToLowerInvariant`/`ToUpperInvariant`, `Convert.ToString(x, CultureInfo.InvariantCulture)`,
  `String.Compare(a, b, StringComparison.Ordinal)`, `StartsWith`/`EndsWith` with an explicit
  `StringComparison`, and `Double`/`Decimal.TryParse(text, CultureInfo.InvariantCulture, out v)`
  (locale chip; 018/70.4).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-unicode-escape).** A `\uXXXX` escape in a `.nl` string literal is NOT decoded anywhere in the pipeline — it stays six
  literal characters. Write the character, or avoid needing it (locale chip).
- `NL103 reports only the FIRST decline in an assembly`, so an early decline MASKS every later one and
  each gotcha costs one build (017/12C, 14, 26; 020/3). The bare `nlc build` decline sentence carries no
  code and no line; `NSHARP_COLUMNAR_DECLINE_LOG=1` is the only way to locate the expression (021/11).
  Where a decline names a whole function or a bare node kind, check the CALLEE's arity first — a
  nonexistent constructor overload declines at the enclosing statement (017/24, 28, 35, 47).

**The PER-CLASS MEMBER-FUNCTION CEILING below is FIXED (verified at `cfa0e36a0`, #468 triage S-member-ceiling-1500, S-member-ceiling-heavy).** **Toolset-pinned limits (these lift at an SDK repack, not by editing `.nl`).** `BootstrapServices` is
`<Project Sdk="NSharpLang.Sdk" />` and compiles under the PACKAGED SDK from `~/.nuget/local-feed`, so a
widened allowlist, catalog row or opcode name is INERT inside it until the coordinator repacks — that is
the two-stage boundary, and a probe against the branch's freshly built CLI answers the wrong question
(015-B1, B2-1, B10, B11; 017/12A, 14, 19, 20A, 36; 019/15-1, 22-1; 020/10-1). Walls that a repack has
since lifted and that should NOT be re-priced: `char.IsLower` (017/48), the `BindingFlags`
`GetStaticMemberPlan` row (017/20A), enum bitwise `|`/`&`/`^` (017/14), and `System.Reflection.Module` +
`get_Module` (015-B11; the 0.1.0 SDK packed from `b57c661a0` carries them). The columnar front end also
has a PER-CLASS MEMBER-FUNCTION CEILING: at the ceiling, adding ANY member function declines the whole
class at `parse.struct` regardless of name or body — inline the helper; fields do not count (016 N+1c/10,
11). Raising it is a kernel change, i.e. the two-stage wall.

- **FIXED (verified at `cfa0e36a0`, #468 triage S-mutable-static-field, S-static-anchor-appdomain).** **There is NO process-wide slot in N#**: a mutable static FIELD declines the whole assembly at emit (re-probed 2026-09-02) and
  `AppDomain` is `emit.local.unsupported-type`, so any per-process memo must hang off a long-lived INSTANCE — `ProjectSnapshot`
  is the only one the LSP and the daemon both hold. Found by chips A/B/C (§4.10).
- **Four recorded receiver walls are SUPERSEDED for these shapes (023/1, measured and RUN):** an instance
  call on an external STRUCT receiver (`op := OpCodes.Ret; op.get_Name()`), an external struct in a PLAIN
  local, a struct returned by value from a CALL into a local, and a CHAINED call on a call result
  (`typeof(int).get_Name().ToUpperInvariant()`) all emit. The 2026-09-01 "no plan can describe a VALUE
  receiver" verdict does not hold for them.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-fq-static-receiver).** **A fully-qualified STATIC RECEIVER does not bind at all**: `System.Reflection.Metadata.Ecma335.MetadataTokens.X`
  is `Variable 'System' not found`, while a fully-qualified `new` and a fully-qualified PARAMETER type both
  reach emit. An import is mandatory for any static call, so an unscanned assembly cannot be reached by
  qualifying around it (023/1).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-implicit-conversion-user).** **No user-defined implicit conversion is ever applied** -- not at a typed local (`i: Index = 3`) and not
  at an argument (`Take(3)` where `Take(i: Index)`); the argument form is `NL402` naming the one overload.
  Handle-style APIs must be spelled through an exact overload (023/1).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-zero-to-ext-enum, S-byte-array-int-literal).** **The literal `0` does not convert to an external enum** and an in-range int literal does not STORE into a
  `byte[]` element (`b[0] = 65` declines at `emit.statement.block-child`), though `v: byte = 65`,
  `Convert.ToByte(65)` and an int literal passed to a `byte` PARAMETER all work. Two different C# rules
  (ECMA-334 §10.2.4 and §10.2.11); both FILED with probes, neither landed (023/1).
- **External ENUM MEMBERS are no longer an allow-list** (023/1a): every public static literal field of any
  external enum whose backing fits int32 binds, in a local and in an argument position, with no row and
  without its TYPE being on `IsSupportedRuntimeTypeName`. `SearchOption.AllDirectories` and every
  `MethodAttributes`/`CallingConventions` member recorded above as declining now emit.
- **`partial` is reserved as a LOCAL name**, and the failure surfaces only through `nlc format --check`
  ("Unexpected token 'partial' in expression") — the estate compiles it into something else. Found by D4 (§4.10).
- **FIXED (verified at `cfa0e36a0`, #468 triage S-this-as-value).** **`this` as a VALUE declines at `parse.struct`** on the emit-only columnar path (re-confirmed
  2026-09-19 during the reseed). Filed in `census-briefs/FOLLOWUPS.md`.
- **FIXED (verified at `cfa0e36a0`, #468 triage S-call-receiver-extension).** **A CALL EXPRESSION as the receiver of an extension call still declines** —
  `MakeList().OfType<T>()` (re-confirmed 2026-09-19). `b73d55d41` fixed the receiver relation for a
  non-generic extension SLOT, which is a different thing; do not read it as covering this. Filed in
  `census-briefs/FOLLOWUPS.md`.

### 2.2 `build` — estate, SDK, feed, restore and gate mechanics

- **A GREEN GATE SAYS NOTHING ABOUT WHETHER THAT TIP CAN RESEED** (2026-09-19, the hardest lesson of
  the seed). Every estate probe is compiled *by the seed*, so a defect baked into the seed is
  invisible to the estate the seed compiles. Three real defects — `NL103` on a non-generic extension
  slot's `OfType`, a duplicate MSBuild attribute, and empty public `Program` holders colliding as
  `CS0433` — all passed the full gate at `c6ab6f2e7` and were found only by the reseed itself. Budget
  for reseed failures; they are the first honest measurement of the tip.
- **A test can PIN the defect the reseed then fixes.** `census-duplicate-declarations` asserted the
  empty `Catalog.Program` holder, so it failed the moment `ca8381cdb` stopped emitting it, and the
  first post-seed gate came back FAILED 1. Before treating a post-fix gate failure as a regression,
  re-read the tests that cover the fixed behavior.
- **Reseed scratch mode requires temporarily repointing the root `NuGet.config` feed.** Undocumented;
  cost a debugging cycle on 2026-09-19. Until `scripts/reseed.sh` or the runbook handles it, expect
  scratch validation to fail confusingly without it.

- **The estate silent-abort.** `dotnet test` on `NSharpLang.Compiler.BootstrapServices` runs NOTHING
  without `-p:NSharpExcludeTests=false`: it restores, prints `Build succeeded`, exits 0 and runs zero
  contracts. The flag must be applied by a `dotnet restore -p:NSharpExcludeTests=false --force-evaluate`
  BEFORE `dotnet test --no-restore`, and ANY other build in the checkout (a `Cli.csproj` build, a
  `Tests.csproj` run) invalidates it. **Exit 0 with no `Passed:` line is a FAILURE, not a pass** — assert
  on the `Passed:` line, never on the exit code (017/52, 61; 018/5; 020/11–31; 021/2, 3, 11).
- `dotnet test` can also exit 0 with zero output after concurrent builds share `obj`/`bin`, and WEDGES
  rather than fails beside a heavy oracle run (0.11 s of CPU in 60 s, never exits). Clean `bin`/`obj`,
  restore with the flag, re-run SERIALLY (019/22-2; 020/19, 24).
- Emit runs on a DEDICATED 64 MB wide-stack thread: MSBuild task threads run ~256 KB stacks and the
  emitter's per-node frames overflowed every fresh SDK-path emit; the NL103 decline trace is thread-local
  and must be BUILT on that same thread (`195028aa9`, `7f4e727d6`).
- The feed actually consulted is `~/.nuget/local-feed`; `~/.nsharp/packages` is NOT. A mid-slice pack
  poisons it — take the repin ONCE, at the end, behind a green gate; a full
  `VSCODE_TESTS=skip ./scripts/test-all.sh --commit` from a clean tree IS the repin, and the gate's own
  Step 4 packs into its OWN isolated run directory, leaving the user feed untouched (017/12A; 019/15-1;
  021/1; Current evidence).
- **In a fresh worktree, build `-c Debug` before running the estate.** Three
  `ExternalAssemblyScan.tests.nl` blocks read `<projectDir>/obj/Debug/net10.0/refint/…dll` off disk while
  the estate runs in Release; a tree that never built Debug reads `7,180 / 3` instead of `7,183 / 0`. The
  same three fail after `rm -rf bin obj` and after an IL sweep deletes the Debug layout (015-B15;
  016 N+1c/8, 9a; 017/10, 11, 12B; 020/14, 17, 25).
- Eight corpus targets reference `../../../src/NSharpLang.Cli/bin/Debug/net10.0/Compiler.dll`, so a fresh
  `git worktree` that built only Release fails them; seven answer `{"error": …}` with no `results` key
  (017/33, 38).
- The CLI project is `src/NSharpLang.Cli/Cli.csproj` and the assembly is `Cli.dll`; the compiler project is
  `src/NSharpLang.Compiler/Compiler.csproj` and the assembly is `Compiler`. A wrong name fails in 0.05 s
  with MSB1009 while a wrapper still reports success (017/31; 019/10, 12, 13).
- The installed `~/.nsharp/bin/nlc` is routinely stale; run every probe through a freshly built tip CLI
  (020/1).
- `nlc build` is not `nlc test`: a `.tests.nl` project fails `nlc build` outright even on a pristine tree,
  and `nlc build` silently UNDER-MEASURES a `.tests.nl` corpus. `nlc test --project src/…BootstrapServices`
  is also not the contracts route (it re-checks the whole project and exits on the estate's 282 tolerated
  lint findings) — the gate's own route is `dotnet test <csproj> -p:NSharpExcludeTests=false`
  (015-B13; 017/45; 021/7).
- `nlc check` structurally NEVER sees a `.tests.nl` (`ProjectSourceFileFilter` drops them by extension,
  no switch turns them on), so "zero rows in a contract file" is a property of the check. The real
  yardstick is a scratch copy with every contract renamed `.checked.nl` (019/6; 020/17, 18, 19–31).
  Conversely a `.tests.nl` is NOT evidence about the production emit path — `NSharpExcludeTests=true`
  compiles them differently, and `typeof(Console)` builds in a contract and declines in a production `.nl`
  of the same project (019/6).
- The ratchet manifest `tests/native/ownership-audit/non-nsharp-growth-ratchet.v2.json` is 400 lines with
  NO BOM (first bytes `7b 0a 20`); edit it LINE BY LINE — a `json.dumps` round trip reflows its 390 compact
  rows into thousands of lines (017/1, 2, 22; 020/14, 15; 021/6). It tracks only NON-N# files (zero `.nl`
  rows), so an `.nl`-only slice needs no repin — prove it, since appending one blank line to a C# row takes
  the audit red (015-B2-1; 016 stages 1–8; 021/9b).
- The two-key repin (JSON header `reviewedHeadFingerprint` AND `OwnershipPolicy.ReviewedHeadFingerprint`
  in `OwnershipAudit.nl`) is the LAST edit; the audit is red before it and green after, with zero
  occurrences of the superseded head left under `tests/native/ownership-audit` (every A- and B-stage;
  018/1; 020/16, 19–31).
- Deleting a tracked file flips its row to `state:"removed"` with zero current metrics and the literal
  fingerprint `text-v1:removed`, epoch ceilings untouched; dropping the row fires `OWN006` (016 N+1b, N+3;
  017/12B; 020/22–31, 45; 021/4).
- The audit reads sources through .NET's BOM-stripping reader and fingerprints UTF-16 CODE UNITS: a
  replica must read `utf-8-sig`, hash UTF-16 units, and write the manifest back as plain `utf-8`
  (017/21, 22, 24; 020/34, 44; 021/2, 6). `OWN003` = a new unclassified non-N# file, including the gate's
  own log written inside the byte-copy and a stray probe `.cs`/`.test.ts`; `OWN009` = a leftover
  `TestResults/.trx` or a staged `.nl` under `systems-language-closeout/` (017/12A, 20B, 39; 020/17, 18;
  021/12). `OWN004` fires on a SHRINK too — the ceiling is an EXACT match (021/5).
- `editors/vscode/test/suite/` cannot grow by EITHER route: all 21 rows sit exactly at their epoch ceiling
  and a probe `.test.ts` is refused by `OWN003`. The sanctioned path for editor coverage is a
  protocol-seam harness in N# (021/12).
- The audit CANNOT see emitter growth: the ceiling is the EPOCH (21,723 / 20,646), not the low-water mark,
  which is how the emitter grew 21,433 → 21,519 across seven product-fix commits while 015 was paused
  (015 status; reopening decode).
- Run the gate from a `/private/tmp` byte-copy that KEEPS `.git` (the cache-key step uses `git ls-files`)
  and EXCLUDES `.claude/worktrees` — the repo root carries up to eight nested worktrees from other
  sessions, several with a duplicate `NSharpLang.Benchmarks.csproj` that breaks the BDN Systems gate in
  place. Verify the copy's contents directly (worktrees absent, `.git` present, `.csproj` count, zero
  `.trx`, both ratchet keys) rather than assuming (015-A/B arc-wide; 019/12, 15-1; 020/10–45; 021/5b, 12).
- Write the gate log OUTSIDE the copy; a log at the copy's root fails the audit (020/17, 18; 021/11, 12).
- `pgrep -f test-all-core.sh` must be EMPTY before launching, and the gate launched DETACHED; use
  `env -u VSCODE_TESTS` so an inherited value cannot leak in. Read the verdict from the log's
  `ALL TESTS PASSED` line and the driver's `GATE EXIT`, never from `pgrep` (019/21; 020/4–45; 021/5b).
- The gate keeps a SHARED, session-crossing dependency cache at
  `~/Library/Caches/NSharpLang/test-all/dependencies/<key>/`; a `Could not load file or assembly
  'Mono.Cecil, Version=0.11.6.0'` out of `EmitIlAssembly.SynchronizeReferenceAssembly` is its stale-cache
  signature wherever it appears — delete the one entry (019/2, 3; 017/23).
- Gate input sets are enumerated at `tests/scripts/test-all-core.sh:191-199` (`scripts/`, `tests/scripts/`,
  `global.json`, `Directory.Build.props/.targets`, `NuGet.config`, `NSharpLang.sln`, `src/`, `tests/`,
  `examples/`, `templates/`, `docs/`, `website/docs/`, `editors/vscode/test/suite/`, `tests/fixtures/`,
  `tests/native/`). `systems-language-closeout/` and `memory/` are in NONE, so editing this ledger after
  the copy cannot enter the verdict (017/41–54; 019/20; 020/3, 8, 43–45; 021/7).
- FORMAT-GATE HOLE: step 2b checks exactly four project paths (`examples`, `templates`,
  `tests/fixtures/issue-tracker`, `src/NSharpLang.Compiler.BootstrapServices`). `tests/native/*` is not
  among them, so `ownership-audit/OwnershipAudit.nl` has been unformatted since before 021/12 and nothing
  said so; `nlc format --check` also answers differently by invocation form, and `.tests.nl` are outside
  discovery entirely (015-A0, A6; 017/43, 47; 018/5; 020/4, 17, 18, 23; 021/11, 12).
- The canonical formatter JOINS a multi-line boolean `return` onto one line and owns the blank line after
  a doc-commented class header — write long tables as NAMED HALVES from the start, and accept the
  canonical output (018/3; 019/1, 17; 021/6). `ColumnarIteratorPlanner.tests.nl` trips the formatter's own
  idempotence safety check on a normal committed file (015-A6).
- A native test project cannot reference another native test project, so shared reflection kernels are
  DUPLICATED — the cost is stated, not hidden (020/38). `project:` references require a `project.yml`, so
  `NSharpLang.Compiler.csproj` cannot be one at all (020/23).
- An N#-emitted assembly cannot be consumed from C# through a bare `<Reference>`: every N# signature
  naming a corelib type resolves it in `System.Private.CoreLib` (`CS0012`), and adding that reference
  makes it worse (`CS0518`/`CS0433`). A `ProjectReference` is the only route (018/7; 019/18; 020/34). The
  Cecil corelib→contract TypeRef rewrite is the whole of N#→C# consumability, executed not reasoned
  (021/8).
- `/private/tmp` IS REAPED. Regenerate worktrees, fixtures, IL trees and instruments rather than assuming
  they survive; durable harnesses live in the scratchpad or under `~/nlNNkeep/` (017/21, 30, 55, 64–67;
  018/1–8; 019/1–22).
- The N# emit is NOT incremental: a harness that runs `dotnet build` then `dotnet test` pays the
  ~4.5-minute emit twice per control case (015-B3), and four concurrent `.nl` emits turn a 4-minute build
  into a 15-minute one — two at a time is this machine's ceiling (017/52).
- Environment facts: `timeout(1)` does not exist on this machine (every "run the target" step returns 127
  and a sweep can be BLIND while reporting zero diffs); BSD `sed` has no `\b`, so a copied `\b`-anchored
  normaliser or rename silently does NOTHING and reports success (015-B5; 017/30, 44, 61, 66; 019/16;
  021/11).

- The CLI project file is `src/NSharpLang.Cli/**Cli.csproj**`, not `NSharpLang.Cli.csproj`; a wrong path fails
  with a bare `MSB1009` while the stale `bin/` still holds a `Cli.dll`, so it reads as a stale-CLI success (B16).
- **An `Sdk.targets` change cannot take effect in the gate run that packs it — it lands ONE GENERATION LATER.**
  `BootstrapServices` resolves `Sdk="NSharpLang.Sdk"` 0.1.0 from the NuGet package cache, never from the source
  tree, and the isolation wrapper's `is_dependency_input` counts `.targets` as a dependency input — so editing
  `Sdk.targets` changes the DepKey, which allocates a FRESH dependency dir seeded from the real
  `~/.nuget/packages`, i.e. the OLD package. Two gate runs measured this as "the fix did nothing" (identical
  2-emit Step 2) before the cause was found. To measure an SDK change before its republish, seed that run's own
  `dependencies/<DepKey>/nuget/packages/nsharplang.sdk/0.1.0/Sdk/Sdk.targets` with the patched bytes — the same
  bytes Step 4's pack produces — and restore them afterwards. The real fix is the coordinator's two-stage
  republish (repack, place in BOTH `~/.nuget/local-feed` and `~/.nsharp/packages`, purge the cache entry) (GATE-SPEED).

- **A timing gate must not judge a machine it cannot compare to its baseline.** The compile-time gate cost
  five red sweeps in two days at one-minute load averages of 4.4–8.1 on this 10-core box (medians
  11,941–17,010 ms against an 11,802 ms limit; 6–7 s quiet), all of them lies about the code. It now reads
  the load before its runs (`sysctl -n vm.loadavg`, else `/usr/bin/uptime`; the throughput gate's source)
  and SKIPS the timing judgement at or above `0.2 × logical cores` — 2.0 here — while still enforcing the
  exit code, the failure banner and the baseline refusal. An unreadable load skips too; a live contract
  keeps a broken reader from switching the gate off in silence. The skip is silent (Step 3a parses stdout
  as JSON) and leaves its numbers in `artifacts/compile-time/last-gate-run.txt` (2026-09-03).
- **AN MSBUILD PLACEHOLDER IS A PUBLIC API.** `Sdk.props` defaulted `OutputType=Exe` whenever
  `obj/project.g.props` was absent — a "private" fallback that only `nlc restore` fills in — and the base SDK
  derives `_IsExecutable`, `HasRuntimeOutput` and `IsRidAgnostic` from it **during evaluation**, which a
  referencing project reads back through `_GetProjectReferenceTargetFrameworkProperties`. On a clean CI checkout
  `ValidateExecutableReferences` then refused `Playground.Wasm` with **NETSDK1150 before a single N# file
  compiled**, for eleven days. A target cannot repair this — by `LoadProjectConfig` the derived properties
  already exist — so the field is read out of `project.yml` at evaluation time in pure MSBuild (`246b53db9`,
  2026-09-22).
- **A PACKAGED-SDK FIX IS TESTED BY REPRODUCING THE CONSUMER'S STEP AGAINST THE NEW SEED**, not by re-reading the
  diff. `evidence/reseed-f3b4884ad/ci-step-workload-restore.log` is that reproduction; without it the only way to
  learn whether `246b53db9` worked was to push and wait for CI (2026-09-22).
- **A native contract says nothing about the packaged SDK.** `tests/native/**` is built by the BRANCH CLI, so a
  shape a native contract proves may still decline inside `BootstrapServices`, which compiles under the packaged
  SDK — measured 2026-09-03 on `class X: MetadataAssemblyResolver` (022/3b Phase 1).

### 2.3 `instrument` — comparators, censuses, harnesses, and how each one lied

- **A STORED BASELINE MEASURES THE MACHINE IT WAS TAKEN ON; A SAME-RUN CONTROL MEASURES THE CODE.** Step 2c
  divided a median measured here by a number taken once on an idle M4 (2026-09-01, `8cf40128a`) and tripped
  on **three** gates under concurrent builds with nothing regressed. `c44d6206e` replaced the number with a
  **program** — a frozen `ControlKernels.nl` measured beside the live kernels in one process, paired and
  order-alternated, verdict = median of per-repetition ratios at the unchanged 1.20x — and the stored
  numbers became an informational, never-gating drift row. **Consequence: gates no longer require pausing
  lanes.** The full non-VS gate passes with all twelve cells 0.95x–1.01x at one-minute load **11.17** on 10
  cores; **the only judgement still needing load < 2 is the compile-time bench's TIMING verdict.** What a
  same-run ratio cannot see is checked directly instead: **drift** (both sides moving together) by the
  informational table, and **lost vectorization** (both sides sharing a compiler) by reading the
  `SimdReductions` helper back out of the emitted IL (`--il-shape`).
- **AN UNSUMMARISED TEST PROJECT IS NOT A GREEN TEST PROJECT.** `tests/native/sdk-project-reference-boundary`
  produces **no summary at all** until `src/NSharpLang.Build.Tasks` has been built, so every ad-hoc sweep
  since reference-type nullability reached emitted metadata silently skipped it — and it was not passing
  (27/27 only once Build.Tasks, LanguageServer and Playground are built). A sibling case surfaced 2
  failures out of 9,429 the same way. **Check a sweep's row count against expectation before reading its
  verdict** (`84006a77e`, `baf0b4eed`, wave 15).
- **Quote a log; do not paraphrase one into a number.** Two figures this campaign repeated for several
  waves do not survive `grep`: the gate's native row count was quoted as "115 rows / 4,651" when the logs
  print 122 stage rows, per-project 4,717/0/1/4,718 and a grand total of 14,237/0/1/14,238 — say which you
  mean; and the compile-time "functional / judged / unjudged" vocabulary **appears nowhere in the gate
  logs** (`grep -i -E "judg|unjudg|functional"` → zero matches), which report an ordinary 74/74 native
  project. The underlying state (no timing verdict, no load, no ms for that row) is real; the quotation is
  not. **Say when a record does not exist** — there is likewise no prose owners list for the LS lanes and
  no "440/440" stress line in any log (wave 15).
- **A published MethodBuilder is not an emitted body.** S2.2(i) now bakes and executes the later
  retained Equals after a Hash guard fails, plus all three clean later-row bodies. A legacy private
  helper witness must use its matching compiler/service universe; it does not prove the outer loop.
- **Final counters do not prove event order.** S2.2(h)'s final controls record actual Dispose and
  Type.GetGenericParameterConstraints in one shared trace. The throwing-disposal twin must exhaust
  the map so reflection would otherwise run; a hit makes that negative control vacuous. Catch-scope
  controls throw the same exception types the inner catch handles, from guards outside that catch.
  Focused filter counts can overlap: getter 8 includes lookup 3, so the new canonical total is 18.
- **`Type.IsAssignableFrom` ACROSS TYPE UNIVERSES ANSWERS `False` IN BOTH DIRECTIONS AND NEVER THROWS** — measured against a real
  `MetadataLoadContext` over the shared framework. Any predicate comparing an MLC type with a live `typeof` degrades SILENTLY and no
  contract can see it; `FullName` is byte-identical across universes and is the only safe comparison. Chips A/B/C (§4.10).
- **`nlc check` DOES NOT ANALYSE `.tests.nl` AT ALL, so a green `check` over a test project is a
  non-verdict.** Measured on the skip-form chip: a project whose only file is a `.tests.nl` answers
  `checkedFiles: 0, ok: true, results: []` — and it answers the same with a plain `NL001` in a test body.
  Only `nlc test`'s own build runs the analyzer over them. Any claim of the form "`check` says the shape
  analyses cleanly" is unfounded for a test file; probe it with `nlc test` and a KNOWN diagnostic first
  (§5, skip-form chip).
- **A CONTRACT THAT RENDERS BOTH SIDES CANNOT FAIL ON A RENDERING BUG.** `assert Run(x) == (2.5).ToString()`
  moves with the culture on BOTH halves and passes under de-DE while printing `2,5`; four such blocks stayed
  invisible until the ACTUAL side was made invariant, which is why the filed locale failure count was 3 and
  the real one is 7. Pin rendered output as MEASURED literal text, and measure it (decimal keeps its operands'
  scale: `1.5m + 2.5m` is `4.0`, not `4`) (locale chip).
- **A zero-count run is a NON-VERDICT, never a pass.** Proved at every scale: `nlc test` answering
  `total: 0` after a mutation crashed the analyzer; a mutation matrix reporting `EXIT=0` with an empty log
  because a CLI build had run between the restore and the test; an IL sweep reporting `compared 0, SAME 0,
  DIFFERENT 0` because `timeout` does not exist; an oracle reporting `ORACLE_DIFFS = 0` with
  `NO_RESULTS = 71`. A harness must REFUSE a verdict unless the run reports a non-zero `Total:`
  (015-A3+A4; 017/44, 64; 020/21, 25, 36–38, 41; 021/2, 6, 11).
- **A "nothing is reported" probe must prove its own INPUT first, and a placeholder NAME is an input.**
  020/35 filed a whole analyzer gap on five probes that all spelled the undefined type `Missing` —
  `System.Reflection.Missing` is a real BCL type the simple-name external probe resolves with no import,
  so every probe measured a RESOLVING type and none tested the claim. Any absence probe over the name
  resolver must first show the SAME source with a name that resolves through no channel (`Zqxwvut`) and
  watch it move; drawing a placeholder from ordinary English is how you hit a BCL type (§5).
- **A control that cannot fail is not a control.** Every census, comparator and probe carries a declared
  non-vacuity control that has actually failed at least once: a SPEAKING CONTROL (a deliberately failing
  assert) in every probe project; a one-character perturbation of a single dump row for the IL comparator;
  the known-answer control that deleted types must appear ZERO times (015-B10 onward; 020/33–41; 021/12).
- **Control-first for every corpus comparison**: run ctlA vs ctlB (the SAME CLI twice on fresh trees)
  BEFORE ctlA vs slice. Same-CLI controls caught a wrong COFF `TimeDateStamp` offset (it is COFF+4, not
  COFF+8), a missing `#GUID`/MVID zeroing (two builds of one source differ by 17 bytes), an
  `rsync`-vs-`git worktree` SourceLink difference (512 bytes on `NSharpLang.Runtime.dll`) and a phantom
  `nlc build` floor from two example directories with no `project.yml` (015-A6, B10; 017/24, 25, 30, 31,
  38, 40, 41, 42, 44).
- A worktree used for IL comparison MUST be a real `git worktree`, never an `rsync` copy (017/31).
- **Compare IL by KEY, never by raw `diff`.** `diff` over two sorted IL dumps mis-reported by two rows at
  320 changes — line ALIGNMENT, not byte movement; the comparison is keyed on
  `<assembly>|<Type>::<Method>` (015-B12). The dump instrument must be MVID-free by construction (an SRM
  method-body reader), and a normaliser must RAISE rather than swallow: a swallowing `except` around a
  section-count read at COFF offset 0 instead of 2 turned "186 diffs" into a harness bug (015-B1;
  017/15, 16).
- **Byte identity cannot tell a claiming door from a declining one**, and a decline-side mutation is
  VACUOUS by construction. Every door slice therefore carries a MARKER mutation (`ldc.i4.0; pop` before
  the value arm's `ret`), with per-body moves predicted BY NAME first — and the marker itself must be
  validated: the injected-row marker does not survive a schema-v3 fragment and broke three corpus projects
  on both sides (015-B3, B7, B8, B11).
- **The corpus harness must MIRROR each project's repo-relative path** and carry one fixed
  `src/NSharpLang.Cli/bin/Debug/net10.0` snapshot beside it; flattening breaks repo-relative `dll:` deps —
  22 projects failed `DLL not found` and the harness silently covered 41 instead of 59. It must also not
  copy `bin`/`obj` (the first pass dumped 18,574 rows against a baseline's 8,408 — two different corpora,
  not a diff) (015-B4, B15).
- The corpus dependency SNAPSHOT must carry `src/NSharpLang.Playground/bin/...` as well as the CLI bin and
  the BootstrapServices `refint` dir: without it two projects fail `DLL not found` IDENTICALLY on both
  sides, so the loss is invisible in the diff and silently shortens the corpus (015-B16).
- **`nlc test`, not `nlc build`, for `.tests.nl` corpus projects** — that one harness fix took the corpus
  41 → 45 built (015-B13, closed at B15's 68/59/3,463).
- **The live-tree row-for-row `nlc check` walk is load-bearing and catches what nothing else can**: three
  new NL011 empty-catch diagnostics past a green estate, a green native gate and `IL_DIFFS=0` on both
  corpora (015-B10); two NL202s past a green build and 4,952 green contracts (019/19); an unused import
  after a green build, green emit and a byte-identical differential (019/12). `BootstrapServices` builds
  with `NSharpEmitValidateWithLegacyAnalysis=false`, so a green build is not a clean file.
- **UTF-16 literal scans.** A UTF-16-LE scan of a packed dll is the only way to verify new literals —
  ASCII `strings` is a false negative, because .NET literals live UTF-16 in the `#US` heap (toolset
  republish procedure). The same code-unit rule governs the ratchet fingerprint.
- **Census blind spots, each found by a marker or a mutation rather than by reading**: the function-header
  regex `func\s+(\w+)\s*\(` cannot spell `func operator ==(` (015-B12), a CONVERSION operator has no
  `func` keyword at all (015-B14), a walk over top-level and member declarations misses LOCAL functions
  (015-B9), a textual census reads TEXT while the door dispatches on NODE KIND (015-B14), an
  expression-bodied member is not a claimable body and must be censused out (015-B13), and `.WithHandler<T>()`
  hides its type argument in a MethodSpec SIGNATURE BLOB so three live LSP handlers read zero-consumer
  until an ECMA-335 signature walker was added (021/1).
- An IL census needs a STALENESS gate and then an EVIDENCE gate and then ONE canonical copy per assembly:
  a clock-only cutoff let a Wasm Debug `Compiler.dll` through, censusing every copy on disk let an older
  build through, and "freshest copy" then picked `obj/*/ref` reference assemblies whose method bodies are
  EMPTY, reading every type as zero-consumer. Any one would have produced FALSE DELETIONS (021/1, 4, 5b,
  12). Enum members inline as `ldc.i4` and C# `record` synthesis is structurally invisible — 29 of 31
  zero-consumer rows (021/12).
- **A source grep cannot see the compiler's own overload choice**: an IL member census over `DocQuery`'s
  compiled bodies corrected the `System.Xml.Linq` brief three times (a SEVENTH type `XContainer` no source
  line spells; `XName.op_Implicit`, not `Get`; real signature crossings) (019/22-1).
- A NAME-based dead sweep is defeated by a same-named member in a sibling file (`SharedAnalyzer` on two
  types needed a RECEIVER-TYPED IL census over 170,633 bodies) and by reflection-by-string-name — for a
  `private` member only string literals count as outside references (019/3, 20, 21).
- **The corpus routinely cannot decide the question.** `AnalyzeCall`'s 96,502 receiver-site evaluations
  fired ZERO times; 14,608 of 14,736 finalisations carry no lambda and none carries two; the corpus has NO
  indexer, no `switch`, no `off`, no `using`, no `checked`/`unchecked`, no `sizeof`/`nameof`/`default`,
  no `stackalloc`, and its maximum pinned `trustedSites` is ONE. A corpus of COMPILING sources reaches
  none of a reporting family's told paths (691,080 SoA gate asks, all False; 34,172 condition gates, zero
  reports). Purpose-built fixtures are the only evidence the reporting half works (017/21, 24, 25, 37, 39,
  41, 42, 47, 50, 52; 018/1; 021/3).
- **A fixture that does not PARSE still fires the driver you built it for**, because recovery substitutes
  nodes — so a PARSE-ERROR CENSUS over the WHOLE ACCUMULATED fixture set runs before any transcript is
  trusted. It found Go-style `[]int` arrays, C#-style `case X:`, `await for`, `func F(): T = e`,
  `binding: TypeName` patterns, lambdas written `func(x) { … }`, 43 `params` parse errors and a
  non-parsing multi-argument indexer (017/34–51, 67; 018/3, 6, 7).
- A fixture that CRASHES `nlc check` also differentials perfectly and looks like coverage: check for a
  MISSING `results` key, not just a matching diff (017/36, 37, 40). `nlc check --json` puts diagnostics
  under `results` as a FLAT list, not under `diagnostics` — a trap 017/33 recorded that caught 017/35
  anyway and 021/11 again.
- `nlc check` collapses diagnostics by `code|file|line|column|message` and SORTS; only `nlc build` renders
  `_errors` in LIST order with no dedup, so it is the only surface on which multiplicity and order are
  visible (017/17–21, 24).
- **The decoder is always the thing that is wrong.** Every comparator in 020 corrected itself 6–13 times
  and EVERY correction was a silent wrong answer rather than a crash: a brace-counting splitter that found
  36 of 91 methods (source literals contain braces — mask them), a member walker that ended a member at
  the first `    }`, a line-range reader thrown off by a non-line-count-preserving control, an
  interpolated `$"…"` read as one literal, C# raw literals needing closing-delimiter indent stripping and
  NO escape processing, a `.Count`/`.Length` fold that rewrote a record FIELD on one side only, and a
  `s.replace("", old)` restore that inserted `old` between every character. Completeness arithmetic
  (rows in = decoded = reconstructed, 0 UNDECODED, 0 MISSING) is what makes the answer meaningful
  (020/8–45).
- The mutation ATTRIBUTION predicate trap took six forms in 020 alone (naive substring under-counting to
  zero, over-counting by six, matching six wrong tests, matching through a digit boundary, matching a
  `Parser.cs` line number embedded in a name); only the runner's FULL generated prefix, read out of a
  `--logger trx` dump of the green estate, is safe (020/17–22).
- Every mutation anchor must be asserted to occur EXACTLY once before the walk, and a case whose anchor
  does not match must ABORT rather than silently do nothing; `ANCHOR NOT FOUND (0)` is equally a
  non-verdict (015-B3 onward; 020/21, 22, 30, 35).
- **A non-mover must be proven non-observable by an exact count and then REPLACED**, never waived; an
  EQUIVALENT MUTANT is a correct green and the slice must not leave the non-result standing (015-A3+A4;
  020/12–45). Some non-movers are real findings — but a REAL FINDING IS NOT THE SAME AS A BROKEN OWNER, and
  the difference is measured, never inferred: NL309's object-initializer arm's sentence was pinned by
  nothing in either suite (020/33) and the ARM ITSELF ALWAYS FIRED (chip decode, §5 — the gap was the
  estate's, and chasing it found three real NL309 holes the mutation could not see), while
  `AnalyzerMatchExhaustiveness.nl:301`'s explicit `_` wildcard arm
  is DEAD CODE shadowed by the catch-all arm eleven lines below (020/34).
- A byte-identical seam is a measurement only when a mutation matrix moves it, and a suite's verdict has
  no general answer: `LanguageServerTests` was sharp in 021/5, blind in 021/4 and blind again in 021/5b —
  measure sufficiency PER SEAM. A test that fires only when the owner is destroyed is a LIVENESS check,
  not a behaviour comparator (021/4, 5, 5b).
- Transcript normalisers: `nlc build` has TWO elapsed-time spellings (`[0.4s]` and `in 0.4s`); `nlc lint`
  embeds the invoking `projectRoot` so its md5 is CWD-dependent; every normaliser must be RE-DERIVED per
  slice, never inherited by copying the script (017/18, 21, 26, 27, 30, 34, 36, 43; 019/7, 8, 18).
- Instruments that graded the owner they were meant to prove, six times in the 017 arc alone: the
  estate-wide `nlc check` caught NL012, NL010, NL202 and NL905 in new owners after green builds
  (017/29–35, 47, 52).
- **`/usr/bin/time -l`'s page-reclaim count is the instrument that would have caught the emit regression
  two months early, and peak RSS is the decoy that hid it.** The 2026-09-01 `sdk-emit-only` log already
  carried **2.1 M page reclaims against a 611 MB peak RSS** — ~34 GB of 16 KB pages mapped and thrown
  away, which is the signature of repeated `MetadataLoadContext` create/dispose, not of a large heap.
  The fix moved reclaims to 383 K and `sys` from 20.7 s to 1.4 s while RSS went UP. When a run is
  CPU-bound with double-digit `sys` seconds, read reclaims before RSS (015 item 1).
- **Never compare two emits across an edit to the compiler's own sources.** BootstrapServices IS the
  corpus, and a harness that reads source at thread start (not at launch) will silently pick up a patch
  applied while an earlier run was still going. Two "baselines" differing by 512 bytes were recorded as a
  product nondeterminism and RETRACTED; the control taken properly is 18 bytes (015 item 1).

### 2.4 `process` — git, staging, agents, watchdogs

- **A SEED THAT STARTS EMITTING REAL METADATA BREAKS THE WORKAROUNDS THAT EXISTED BECAUSE IT DID NOT.**
  The first gate on seed commit `407b43f9b` FAILED on four NL402s in `tests/native/daemon-command`, whose
  harness spelled `Dictionary<string, object>` only because the *old* seed emitted no reference-type
  nullability. That is the fix working, arriving as a failure; `2a4a418be` restored the honest `object?`.
  **Budget one such failure per reseed.** Corollary: a `// SEED: simplify after next reseed (<sha>)` marker
  is a debt with a known payoff date — its collapse should be a **net deletion** verified by byte-identical
  output (`f59f486a8`: 3 files, +20/−51), not by re-reasoning (wave 15).
- **Check whether the artifact you cite is NEWER or OLDER than your tip.** The untracked blocker files'
  newest recorded pass is measured at a commit that is not in the published range and not an ancestor of
  the tip, and the remaining-owners assessment was measured a wave earlier and argues from a defect since
  fixed. Date and anchor every working document you quote, and re-measure a premise before acting on it
  (wave 15).
- **Never `git add -A`; stage only your files.** Other sessions work in the same checkout: three
  concurrent sessions reverted two of one slice's edits, left an `.orig` behind and moved the tip mid-slice
  with a 309-file reformat. Snapshot own files, build and diff in a DEDICATED `/tmp` worktree, never
  revert another session's files, re-anchor before finishing (017/23, 43).
- **Never `git checkout --` over uncommitted work.** A mutation harness that restored with
  `git checkout --` WIPED a slice's own executor edits; restores must be COPY-BASED with a `sha256` gate
  at every step (015-B2-2, then arc-wide). Equally, never clean by glob: `rm -f …/_*.nl` matched 51 files,
  FOUR of them tracked — clean from `git status` (021/5, 5b).
- **Never kill a running gate driver.** Its EXIT trap deletes the `/tmp` run tree out from under the
  still-running core: `Interop.Sys.GetCwd()` then throws inside the packaged SDK's emit and MSB3541
  follows as a consequence, not a cause. The safe form is to kill the whole `nsharp-test-all.<key>` TREE
  first, then the driver, then stale run trees and the worktree's `tests/bin`+`tests/obj`, then clear the
  poisoned dependency-cache entry (015-A5; 019/22-2; 020/18; 021/11).
- **`pgrep -f test-all-core.sh` before launching a gate** — `~/.nuget/local-feed` is shared mutable state
  and a mid-rewrite feed produced 16 `Unable to find package` failures that were not the diff (019/21;
  020/4–45). A `pgrep -f` waiter also matches its OWN command line: two waiters reported "still running"
  for twenty minutes after the work had finished (017/39).
- **A log's filename is part of its identity.** A gate run whose verdict has not been read is not
  evidence; a gate stopped, signalled or superseded is a NON-VERDICT and is REPORTED rather than
  discarded; a gate launched as a child of a chained wait dies when that parent is stopped; a gate must be
  RE-RUN fresh whenever any byte it covers changes after the copy (017/10, 42, 47, 48; 019/8; 020/6, 7,
  16, 18, 40, 41; 021/3, 9).
- **Never pipe a long-running walk through `tail`.** The pipe buffers every line, the no-progress
  watchdog kills the driver mid-mutation, and the production owner is LEFT MUTATED on disk because the
  `finally` never ran. `tee` the full stream beside the tail; piping `dotnet test` through `tail -40` also
  truncates the per-block enumeration and cost B15 its block lists (015-B4, B15; 020/22).
- A mutation harness that is SIGNALLED leaves a mutant on the tree — a `finally` does not run when the
  process is killed. Run matrices DETACHED under `nohup`, outside the task watchdog, behind
  `atexit` + `SIGTERM`/`SIGINT` restore handlers, and verify each restore by `shasum -a 256` against a
  pre-mutation backup; the trap must STOP on a signal, not restore and continue (021/7, 8, 9, 9b;
  020/22–44).
- Emit a progress line every few minutes: the 600 s stream watchdog kills silent waits, and a BACKGROUNDED
  `sleep` is not a wait — only a FOREGROUND `until <condition>; do sleep N; done` advances the clock
  (018/6; 017/5).
- A `cd` inside a backgrounded bash command does not apply — use absolute project paths; `git diff > patch`
  after a `cd` into a worktree captures THAT worktree's diff; zsh EATS `$rev:path` (it is a `:s` history
  modifier), so spell `git show "${r}:src/…"`; `git grep --include=*.cs` fails under this shell, the
  spelling is `git grep -- '*.cs'` (017/31, 32; 019/7; 021/11).
- Predictions are written to a file BEFORE the first mutation; a control walk whose predictions are
  written after the results is evidence about nothing (arc-wide). A stage must reproduce the PRIOR stage's
  published readings before reading a new number of its own (015-A1..A6).
- A run whose inputs changed under it is not a result: a unit-suite run started before an edit and still
  running when it landed measures a tree that never existed (021/5b). Build the differential base at the
  CURRENT tip, not the one the last slice preserved (019/22-1).
- Probes, oracles, bisections and mutation copies are built OUTSIDE the repository and destroyed; a scratch
  `.cs` inside the tree is exactly the file the ownership audit refuses (017/20B; 020/18, 21–45).
- This file is a RUNNING LEDGER: replacing it wholesale once destroyed 42,150 lines and the loss was
  invisible until `git diff --stat`. Never replace it wholesale; edit §1 in place, append rows to §4 and
  lines to §2 per §0's discipline, then check `git diff --numstat` before reporting (020/22)
- `tasks/README.md` is touched only by a measured box-checking slice, verified by `git diff --quiet`
  everywhere else (020/32–45).
- Do not commit when the mandate reserves it; state the changed-path count exactly, and let the
  coordinator commit (016 stages 1–17; 020/32–45; 017 arc).
- Session-memory notes outside the repo can carry STALE instructions: `project_aot_vs_reflection_kernel_loading`
  once described `DogfoodKernelLoader` as current and forbade deleting the C# fallbacks; the type was retired at
  `3c963eb5d`, 021/12 flagged the note, and the coordinator rewrote it as SUPERSEDED on 2026-08-27. Treat any
  "the fallback is load-bearing under AOT" claim as stale unless re-measured (021/12)
- Visual IDE verification is UNDISCHARGED and was MEASURED, not inherited: `list_granted_applications`
  returns `allowedApps: []` with every grant flag false, and a grant needs an interactive approval dialog
  an autonomous run cannot answer. An integration suite is not a screenshot (016 N+3; 017/1–21; 021/4, 12).

- **`git stash` is REPO-WIDE, not worktree-local.** A bare `git stash pop` in one worktree took a sibling agent's
  stash off the shared stack and began applying its six files (the conflict preserved the entry). In a shared checkout
  use `git stash push -m <name>` and `git stash pop stash@{n}` by ref — or no stash at all (2026-09-02).

- **Every agent runs the ROOT format check before committing, and evidence never carries `.nl`.** Two gates in a row
  went red on Step 2b for a heredoc-authored `.tests.nl` nobody formatted, and the root check then flagged a
  verification record's deliberately non-canonical before-probe — evidence under `artifacts/` keeps its bytes under a
  `.txt` suffix (2026-09-02, the linter/analyzer + 023/1a batch).

- **Three cross-assembly emit walls and a reserved word (error-docs chip, 2026-09-02):** a cross-assembly walk of
  `IReadOnlyCollection<T>` declines; a cross-assembly read of a STATIC EXPRESSION-BODIED PROPERTY declines while a static
  method call succeeds; `List<string!>!` is not assignable to `List<string>` across the boundary; `file` is a reserved
  keyword (beside `partial` and `record`).

- **A slice that adds a `tests/native/<project>/project.yml` moves the compile-time corpus pin.** Gate r13 went red on
  `CompileTimeBench.tests.nl`'s "the corpus is the N project.yml projects" assertion after 022/3b-1 added
  `external-abstract-override`; the pin is 71 at `c79fe23bb`. A brief that adds a native project says so and moves the pin
  in the same commit (2026-09-03).

- **"PUSHED" IS NOT "GREEN" — CHECK `gh run list` AFTER EVERY PUSH AND RECORD THE RUN ID.** GitHub Actions
  `Build` was RED from 2026-09-13 to the present, last green `e9ca730b6` (2026-09-11), while four waves of tracked
  docs recorded pushes as though `git push` returning 0 were a verification. **A project CI builds and the local
  gate does not is an unguarded surface**: `test-all-core.sh` builds `src/NSharpLang.Playground`, never
  `Playground.Wasm`, which is exactly where CI broke (2026-09-22).
- **`Build` triggers only on push/PR to `main`.** Every Actions run on this campaign belongs to PR #190
  (`systems-language` → `main`); **a PR targeting `systems-language` gets no CI at all**. Splitting #190 into
  branch PRs against `systems-language` merges them blind unless the trigger is widened (2026-09-22).
- **A PR's size figure goes stale the moment the PR changes.** `f3b4884ad` moved #190 by 169 files and ~16k
  lines; quote `gh pr view 190` at your tip, not a figure from a brief (2026-09-22).
- **Agent worktrees live at `/private/tmp/nsharp-agent-wt/<stream>`, never under a session scratchpad, and agents commit
  WIP before every pause.** On 2026-09-03 the four active worktrees under another session's scratchpad vanished when that
  session ended, taking every uncommitted slice with them (022/3b-2's 370 N# lines + the `Analyzer.cs` shrink, the LSP
  lifetime fix and its contract, the 20 catalog retirements across 14 files). Committed work on the branches survived.
  "Writing source is fine during a pause" is only true once the source is committed.

## 3. Architecture facts

Structural knowledge the code does not state. Process lessons are in §2; per-slice proofs are in §4.

### 3.1 The method-body door and the expression cascade (015-B)

- **The claim rule is TYPE EQUALITY** (`ColumnarMethodBodyPlanner:299`, `valueType == returnType`), and
  that is precisely what makes the host's seven target-typed pre-passes and seven coercions *provably
  unreached*: `42 → int` is claimed, `42 → long` is declined to the adoption pre-pass that would emit
  `ldc.i8`. Raising it to `TypesEquivalent` is its own slice with its own corpus diff.
- **The production expression path is an ELEVEN-ARM CASCADE of root facades, not a dispatcher.**
  `EmitExpressionCore` calls four standalone owner facades first, then
  `ColumnarRangeIndexPlanner.TryEmitFromFacts`, which dispatches to each owner's OWN root facade. Routing
  the door at `TryAppendPlannableValueCore` would be a SECOND routing policy; the byte-identical move is to
  factor a `TryAppendRoot` out of that kind's `Plan` (between `PrepareV3`/`CompleteV3`) and call it from
  both.
- **Kind 8 (member access) has TWO cascade owners, and the external-static one is asked FIRST.** Arm 7 is
  `ColumnarExternalStaticMemberPlanner`, arm 8 is `ColumnarInstanceMemberPlanner`, both testing the same
  unqualified `kind == MemberAccess`. A door arm calling only the instance-member owner would emit the
  WRONG owner's bytes for any node both would claim, so the arm must ask both in cascade order.
- **Arm SEVEN falls through on a decline and sets no `nsharpOwned`; arm EIGHT sets
  `nsharpOwned = ClaimsRoot(…)` BEFORE `TryEmit`.** `EmitExpressionCore` answers a set-but-failed claim
  with `if (nsharpOwned) return false;`, so on arm 8 a claim that fails declines the WHOLE FUNCTION while
  at the door it only declines the body. That asymmetry is why arm 7 was separable and arm 8's widening is
  not — and it is measured in bytes: widening `TryGetComposedReceiverType` (the TYPE side) alone turns
  `return a[i + 1].X` from "compiles" into "the function is declined", exactly one body.
  `ColumnarInstanceMemberPlanner:338` therefore stays PLAIN, and any future widening must move the TYPE
  side and `TryAppendComposedReceiver` in ONE commit.
- **One open plan offered to TWO owners is safe only because of `ColumnarCodePlan.Rollback`**, which
  restores `OperationCount`, every pool count, `FragmentCount`, `OpenFragmentCount`, `ResultType = null`
  **and sets `Status = NotOwned`** — that last line is what lets the second owner's input gate see a
  pristine plan after the first opened a fragment and rolled back.
- **The plan-local MIRROR contract has TWO independent rules and they fire in an order the brief got
  wrong.** R1 = `ValidateAllUsed` (every pool entry must be referenced) runs FIRST; R2 = `ApplyLocal`'s
  assigned-before-`ldloc` is what actually kills a one-local scratch that READS its local. A fix touching
  only `ValidateAllUsed` would not have fixed the crash shape. The mirror exemption is PER SLOT, never per
  pool, and a mirrored plan may never be `Execute`d (replay declares one `LocalBuilder` per pool entry and
  would shift slot ordinals).
- **`HasValidV2Fragments` asks only `FragmentKinds[i] >= 0`** — it never compares the recorded fragment
  kind with the kind of the node `FragmentSourceNodeIndices[i]` points at. Fragment kind is DESCRIPTIVE
  metadata no plan invariant enforces (control C3 hard-coded the root fragment's kind and the whole
  7,166-block estate stayed green). It DOES reject a child fragment whose row range EQUALS its parent's,
  which is why a nested value frame is DECLARED (`EnableNestedValueFrame`) rather than fabricated.
- **Kind 57 (`checked`) has NO N# owner at all** — absent from `FacadeRootMayNeedFacts` and from
  `TryAppendPlannableValueCore`; its owner is `EmitExpressionCore`'s own `case 57`, so byte identity is
  against the DOOR'S OWN RECURSION (flip `bindings.OverflowCheckingEnabled`, recurse, restore). Inventing a
  `ColumnarCheckedContextPlanner` would have manufactured an owner the emitter never consults. **Kind 7
  (`Parenthesized`) is the same shape**, and the B16 decode adds the reason: `FacadeRootMayNeedFacts` and
  ALL EIGHT cascade owners' `MayPlanRoot` open with `UnwrapParentheses`, so for nine inner kinds the host
  never reaches `case 7` and the owner claims the OUTER node.
- **The RETURN position is not the VALUE position.** The host's kind-20 arm runs SEVEN target-typed
  pre-passes; its kind-24 (`:=`) arm runs NONE. One door serving both is wrong by construction — hence
  `TryAppendReturnValue` = `IsHostAdoptedReturnShape` + `TryAppendValue`, with the declaration loop calling
  `TryAppendValue` directly. The host ADOPTS a unary minus over an unsuffixed integer literal and emits it
  PRE-NEGATED with no `neg` row on every signed target, and `TryEmitIntLiteralAsType` reads the node kind
  UNWRAPPED — so `IsHostAdoptedReturnShape` must NOT unwrap.
- **Standing rule for refusing a host-adopted shape: a SUPERSET narrows safely, a SUBSET diverges
  silently.** Every parse/range disagreement in `IsHostAdoptedReturnShape` is built to fall on the
  REFUSING side.
- **The owner-scope "inherited value surface" family is CLOSED at four owners** —
  `ColumnarDirectCallPlanner`, `ColumnarConstructionPlanner`, `ColumnarRangeIndexPlanner`,
  `ColumnarInstanceMemberPlanner`. The surface is not a `TryAppend*` PARAMETER but the CHOICE BETWEEN TWO
  NAMED FORWARDERS (`TryAppendPlannableValue` = plain, `TryAppendConstructionValue` = rich); censused by
  parameter the literal answer is 28 false positives. **A ROOT is plain BY RULE**: it has no enclosing
  position to inherit from, exactly as it has no parent fragment to point at.
- **Declarable and bindable are TWO independent admissions.** `IsSupportedRuntimeTypeName` makes a type
  *declarable*; an explicit per-member row in `ColumnarExternalBindingPlans.GetInstanceCallPlan`'s
  `System.Type` table makes a call *bindable*. With the type list alone, `a.get_Module()` still declined.
- A VOID-returning call is a THROW, not a decline: `CompleteFragment` refuses a `System.Void` result
  unless `SchemaVersion == ScalarSchemaVersion() && fragmentIndex == 0`, which a method body satisfies
  neither of.
- The type-identity predicates are THREE and must never be merged:
  `ColumnarTypeEquivalenceFacts.TypesEquivalent` (ported whole from C# in B10),
  `ColumnarReferenceConversionFacts.ExactTypeShapeMatches`, `ColumnarBaseTypePlanner.SameInterfaceType`.
  Their differences (enum arm, by-ref arm, `TypeBuilder` arm, recursive vs reference-identity generic
  definitions, reflection guards) are tabulated at the new owner's head so the next reader does not merge
  them.
- The overflow flag is provably FALSE at every `EmitBody` entry (no initializer, written only inside
  `EmitExpressionWithOverflowChecking`, all seven call sites on fresh emitters) and is routed anyway, so
  the door reads the same field the host reads rather than reproducing a conclusion about it.
- `ColumnarPrimitiveBinaryPlanner` and `ColumnarConditionalPlanner` partition kind 12 by operator LENGTH:
  `HasExactOperatorText` tests `length == expected.Length` before comparing text, so two-character `&&` can
  never match one-character `&`.
- There is no argument-position rule in the IR; the only rule in reach is about plan ROOTS
  (`allowOrdinaryIntIndex = parentFragment >= 0`), and the direct-call owner's type-discovery SCRATCH
  applied it to a value never at a root — the TYPE side refused what the APPEND side would have planned.

### 3.2 The plan-row IR and its executor

- `ColumnarCodePlan.nl` (2,155 lines) is the plan-row IR and `ColumnarCodePlanExecutor.nl` (2,625 lines) is
  the only `.nl` file naming `OpCodes`; it carries `ExecuteMethodBody`, a schema validator and a
  stack-height validator, driven from 14 `Execute(` sites. Together they are 4,780 N# lines. The
  "future plan-row lambda-body emitter" the 015 roadmap waits on ALREADY EXISTS AND SHIPS: it is not
  blocked, it is UNDER-COVERED at 10 of 21 statement kinds and 7 of 27 expression kinds.
- **`Validate` dispatches by SCHEMA.** `ApplyInstruction` is the TYPED model and runs for v2/v3 ONLY; a
  schema-v4 method body runs `ValidateMethodBodyStack`, a HEIGHT model that does not type branch
  conditions. `Isinst`/`UnboxAny`/`Pop` are method-body-ONLY by construction. `ExecuteV3` and
  `ExecuteMethodBody` share `EmitInstruction`, so byte identity across schemas is BY CONSTRUCTION — the
  only thing a claim has to reproduce is the ROW SEQUENCE.
- Schema v4 is a documented SUPERSET of v3 and has NO fragments at all: neither
  `ValidateMethodBodySemantics` nor `ExecuteMethodBodyRows` reads `FragmentCount` or the fragment columns,
  so a body-spanning root is not expressible and a method-body plan admits MANY roots.
- The IR does NOT bind locals as hoisted fields: `PlanLocalOperand` exists at every layer with five
  production owners, including the iterator planner. But a `LocalBuilder` cannot exist at plan time (the
  driver holds no `ILGenerator`), so a kind-24 `:=` publishes a PLAN-LOCAL, not into `bindings.Locals`.
- Narrowing is an EXECUTOR concern needing no new row constant: `Emit(OpCode, LocalBuilder)` narrows locals
  itself, `Emit(OpCode, short)` NEVER narrows `Ldarg`, and the short-form ordinal family is exactly four
  (`Ldarg_0..3`). `Ldarg_S` is a TWO-half widening (the opcode name AND a `System.Byte` emit operand
  `IsSupportedEmitOperand` refuses), so ordinals ≥ 4 stay long-form deliberately.
- The modeled `OpCodes` allowlist lives in ONE file with ONE consumer
  (`ColumnarExternalBindingPlans.IsSupportedOpCodeMemberName` over three family predicates, 108 names);
  the three-family split is a linter-guard artefact.
- The pools already carry structural signatures beside the reflection handles
  (`AddMethodWithSignature` / `AddConstructorWithSignature` / `AddFieldWithSignature`, used by 12
  production planners) — which is what makes a `MetadataBuilder` second executor cheap. Its one named
  prerequisite is giving `AddType` the same treatment, because the residual `Type` operands are
  `TypeBuilder`/`GenericTypeParameterBuilder` handles `MetadataBuilder` cannot consume.

### 3.3 Owners, planners and facades

- N# planners run at the FRONT DOOR of every emitter dispatch: 26 distinct
  `Columnar*Planner/Resolver/Facts` owners are consulted before any C# residual arm can run. Residual
  switch arms are whole-subtree-exit servers for non-plannable OPERAND bands, not fallbacks — the
  FENCED-CALL ARCHITECTURE established by task 004 and mirrored by 005.
- Admitting an external type is catalog DATA in ONE N# file (`ColumnarExternalBindingPlans.nl`:
  `IsSupportedRuntimeTypeName`, `TryGetRuntimeTypeName`, `GetStaticMemberPlan`), gated by
  `ColumnarIlEmitter.IsSupportedType:397` — no C#, no kernel, no OpCodes allowlist. Adding a CALL PLAN
  alongside it can BREAK what the ordinary direct-call resolver would have bound: a supported instance
  plan pre-empts `ColumnarOrdinaryRuntimeDirectCallResolver` TERMINALLY (`plan.Rollback` + `return false`,
  never falling through), and no plan can describe a VALUE receiver (`ValidatePlanForm` demands `Call`
  while the legacy host demands `CallVirtual`). SUPERSEDED IN PART 2026-09-02: an instance call on an external
  STRUCT receiver passes and runs at `94ff758b5` (task 023 slice 1, probe a01) — the value-receiver statement
  no longer describes the tip.
- **`ColumnarExternalBindingPlans` is the LEGACY whole-subtree planner's surface, not the binding
  authority.** `ColumnarDirectCallPlanner` falls through to `ColumnarOrdinaryRuntimeDirectCallResolver`,
  which binds any suitable public non-generic instance method on a receiver already in
  `IsSupportedRuntimeTypeName`. A member missing from the catalog is NOT evidence it does not bind —
  measure by execution. This is the root cause of the phantom "two-row catalog wall" 017/55 priced and
  017/56 destroyed.
- A catalog row is FIVE rows until a sweep says otherwise: the analyser's table, the emitter's plan/type
  catalog, and the emitter's own external assembly SCAN (`ExternalAssemblyScan.CommonAssemblyNames`) are
  THREE separate tables. With the type rows in and the scan row missing, `XDocument.Load` resolved to
  nothing at emit time and **the decline was SILENT** — `TryResolveExternalStaticOwner` rolls back without
  recording a site.
- `System.Xml.Linq` is a PURE FACADE: `GetExportedTypes()` in a `MetadataLoadContext` answers ZERO (the
  load context does not follow type forwarders) while `System.Private.Xml.Linq` answers 25.
  `System.Xml.ReaderWriter` is the same kind of facade.
- Columnar emission runs on a DEDICATED WIDE-STACK THREAD (64 MB since `195028aa9`); the NL103 decline
  trace is thread-local and must be built on that thread (`7f4e727d6`).
- The feed the self-host loop consults is `~/.nuget/local-feed`; `~/.nsharp/packages` is not.

### 3.4 The analyzer's end state (017) and what keeps `Analyzer.cs` alive

**Historical architecture below is superseded:** the complete Analyzer is now solely N#-owned;
`Analyzer.cs` is deleted. See the current cursor and complete-owner acceptance.

- `Analyzer.cs` is a **REVIEWED ZERO-POLICY MECHANICAL HOST**: 23,060 → 2,962 lines (−87.2%) over 67
  slices, 186 extents in SEVEN classes with an executable classifier reporting `UNCLASSIFIED = 0`. It is
  NOT deleted and will not be — the task-021 `MetadataLoadContext` assembly-loading surface (30 extents /
  655 lines, redrawn to 25/492 by 021/9) keeps it alive — so 017 closed on the checkbox's SECOND arm.
- What survives: 91 field declarations, the constructor plus 26 `Create*` factories, the entry handshake
  (23 ordered operations), 29 driver loops, 5 dispatches, the ambient bracket and scope pair, and the MLC
  surface. Outside that surface the whole shell (2,276 lines) contains exactly 14 conditionals and 2
  null-coalescing operators, every one named.
- The semantic model is 80 `Analyzer*.nl` owners / 47,173 production lines with 73 contract files;
  contracts went 1,554 → 3,890 across the arc. FOUR toolset repins in 67 slices (12A / 20A / 22 / 48) and
  ZERO from slice 49 on.
- **The driver protocol.** A resumable walk exists when the step COUNT or a step's OPERANDS depend on an
  answer the walk does not have yet; report-order-only gives an answer-free request loop; neither gives a
  whole move with no driver. Step kinds are pinned BY VALUE by ~40 contracts, so retiring a kind KEEPS
  ITS GAP rather than renumbering. One state serving several walks needs PHASE BANDS, never a shared
  counter. A phase range routed BEFORE a fall-through must be disjoint from everything the fall-through
  can see ("the next free number" does not measure that). A driver may drive a driver and stay
  zero-policy. `Kind` is what the DRIVER performs; `Pending` is what the WALK does with the answer.
  `DriveStatementSequence` is the estate's only driver with no `Supply`, so its ANSWERS is 0 BY DESIGN;
  everything else is `ENTER == RESULT` and `STEP == ANSWER`.
- Owner lifetime is a first-class design axis: collaborators the metadata load context REBUILDS
  (`_wellKnownTypes`, `_assignability`, `_clrTypeConversion`, `_patternReachability`, `_flowNarrowing`)
  arrive at `Begin` and ride the state or go behind a `Create…` factory; `readonly` built-once
  collaborators are HELD; an owner that needs BOTH rebuilt collaborators and per-analysis dedupe state is
  constructed once and TOLD through a setter (`SetMetadataCollaborators`). An owner's fields never change
  after construction. A cache can be part of the ANSWER (the external-type probe caches under the BARE
  spelling and short-circuits the import loop), which is why that owner is never rebuilt.
- A resumable owner's bracket closes in `Supply`, not in the phase handler — the handler runs one call
  later than the C#'s `finally`. A walk with more than one SECTION needs TWO counters, `Phase` (returns to
  0) and `Stage` (only moves forward), or it re-enters a finished section.
- The `_errors` LIST is passed BY REFERENCE and never owned, so report ORDER is exact by construction;
  `AnalyzerDiagnosticSink` owns the CONSTRUCTION of every semantic `CompilerError` and both doors
  (`Report` and `ReportBuilt`) append to the same list.
- **The NL202 front door is the only guard against `EmitValueCoercion`'s silent no-op** for closed
  generics over emitted user types — without it, `List<Rs>` into a `List<Pt>` field is a type-confused
  read at runtime.
- A live UNBOUNDED RECURSION is recorded and NOT fixed: `IsAssignable(Shape <- Money)` with a duck
  interface target over a class carrying both an int arm and a mutual-cycle implicit conversion
  stack-overflows IDENTICALLY in both trees; the guard bounds `HasImplicitConversion` but nothing bounds
  the root's re-entry through the conversion's return type. Unreachable from the corpus and the suite.
- `_referenceLoadFailures` is WRITE-DEAD, so half the NL923 pairing rule's input never arrives; the owner CORRECTED 2026-09-02 (022/3b Phase 1): NOT write-dead since `18f23579a` — `RecordReferenceLoadFailure` has six reachable call sites and `AnalyzerReferenceLoadReport` holds the same dictionary by reference and reads it in `Report`; the NL923 pairing rule works today; nothing to close.
  holds the table BY REFERENCE, so the rule starts working the moment the loading surface starts writing.
- The MLC quarantine is TOTAL: zero references to the diagnostic sink, the span reader, `_errors`, any
  `Report`/`Warn`, the semantic model, the binding map, any driver, any dispatch, the scope stack, and zero
  uses of `ErrorCode` — replacing it cannot move a squiggle.
- 017's alias funnel is blocked by IDENTITY, not policy: `Analyzer.cs:369` declares an alias as a FRESH
  `AliasTypeInfo` while `AnalyzerDeclarationContext.filesByType` is keyed by TypeInfo REFERENCE identity
  (measured `aliasSeen=36`, declaration-context branch 0, `ResolveType` branch 36).
- Under a `MetadataLoadContext` a `CustomAttributeTypedArgument`'s `ArgumentType` is a PROJECTED type that
  fails `== typeof(bool)` while its `Value` is a live boxed bool — test the VALUE. Roughly half of what the
  analyzer sees is MLC, which is exactly how the language server sees an external assembly, so every
  differential grid runs each cell twice.

### 3.5 The parser owner (016)

- `src/NSharpLang.Compiler/Parser.cs` is DELETED (7,116 lines) along with the `ParseResult` record (14) —
  7,130 C# lines out, 0 in. `ColumnarParserRecovery.ParseFileAst` is the sole parse + ordered-diagnostic
  authority for production and for every test, so **there is no second parser left to serve as an
  independent oracle**; every golden written after the cutover is a behavioural snapshot.
- The arc rests on ONE shared `_panicMode` flag (suppress-while-set, set-on-report, reset only at boundary
  sync points), and WHICH boundaries reset it is not uniform: the union per-case reset and the
  object-initializer per-element reset DO; match's per-case `EnsureProgress` and `with {…}`'s do NOT, so
  two bad match cases report ONCE. Interpolation holes live in a SEPARATE panic universe — each hole gets a
  fresh sub-Lexer/sub-Parser and its errors are appended, bypassing the outer gate.
- **SHARED-PANIC COUPLING is the structural reason no bounded parser deletion existed**: removing a
  family's inline report also removes its `_panicMode = true` side effect, changing suppression for every
  other family. That, ~8% coverage (~20 of ~256 diagnostics) and a divergent 10-pass per-token-scan panic
  model are the three independent reasons the unwired `ColumnarSyntaxDiagnostics` arc was DELETED, not
  wired. Never resurrect the scanner.
- `ParseFileAst` returns diagnostics in RECORDING order; `ParseFilePreamble` returns them POSITION-SORTED.
  Every consumer that prints `result.Errors` sees the unsorted one, and nothing had stated it.
- Declaration-name errors are KEYWORD-ANCHORED (the declaration keyword's span overrides the offending
  token's in all three variants). Top-level recovery MANUFACTURES `ClassDeclaration`s named `<error>`, and
  the `<error>` placeholder does not only leak into the MESSAGE — it SIZES THE UNDERLINE.
- Malformed literals belong to the PARSER model, not a lexer lane: the already-N# `Lexer.nl` only
  CLASSIFIES (`Token.IsTerminated`) and emits no diagnostic.
- The `>>`-split discipline (`_splitGreaterDepth`) is owed debt that SURVIVES boundaries — Parser.cs resets
  it only inside `SynchronizeToNextDeclaration/Statement`.
- The EOF-length-clamp class is PERMANENTLY UNMATCHABLE at the `CompilerError` level: the parser derives
  lengths from `Current.Value.Length` = 0 at EOF and the CLI's `DiagnosticSpanResolver.Resolve` clamps
  0→1 for display, so a contract asserting 1 diverges from the model and one asserting 0 cannot be
  oracle-confirmed.
- **The AST is N#-owned.** The `CompilationUnit` bridge block was an ASSEMBLY-DEPENDENCY block, not an
  emitter gap (Compiler → BootstrapServices, never the reverse), and C# `record`s cannot derive from N#
  classes — so `AstNode → {Expression, Statement, Declaration} → ~110 subtypes` had to move
  ALL-OR-NOTHING at the base, into `Expressions.nl`/`Statements.nl`/`Declarations.nl`. N# emits data
  members as public FIELDS (every reflector needs a `GetProperty → GetField` fallback) and emits classes
  WITHOUT the CLR abstract flag. The record-feature audit that licensed the migration found no
  `with`-expressions and no positional deconstruction anywhere in src, and exactly ONE value-equality
  dependency (`Analyzer.cs:18169`'s `Properties.Except(…)`), which became a reference-based diff.
- **016's ONLY remaining follow-on is BOOKKEEPING, not ownership**, and it must NOT be a bulk deletion:
  2,021 parser assertions (356 facts) across `ParserTests.cs`/`ParserErrorTests.cs`/`ErrorHandlingTests.cs`/
  `EventSubscriptionTests.cs`/`LocalFunctionTests.cs` were REROUTED to the N# owner rather than translated.
  Rerouted, each is an executable proof obligation over a 2,021-assertion synthetic surface the native
  corpus never reaches; deleting them trades executable coverage for prose. (020 then migrated the
  parser-subject files by WRITING N# contracts, closing bucket (a) — see §4's 020 arc.)

### 3.6 The tooling survivors (019) and the systems analyzer (018)

- 019 opened at 7,739 lines / 341 member extents across seven C# files and closed at 520 / 55 across
  three. FOUR were DELETED WHOLE with ZERO insertions — `Linter.cs`, `Formatter.cs`, `DocQuery.cs`,
  `NullabilityMetadata.cs` — because the N# owner keeps the NAME, the NAMESPACE and every public
  SIGNATURE, so consumers are byte-unchanged. THREE are reviewed non-growing mechanical hosts:
  `CodeIntelligenceService.cs` 153, `OutputFormatter.cs` 271, `CompletionEngine.cs` 96, each with an
  executable `POLICY = 0` verdict and a non-vacuity control on the pre-cut file.
- **The deletion arm is available only when every type in the file's public signature is already N# in the
  same namespace AND no C# type from the DEPENDENT assembly appears in it.** `CodeIntelligenceService.cs`
  could only become a host because `MultiFileCompiler`, `ProjectFileParser` and `ProjectConfig` are C# in
  the assembly that depends on BootstrapServices — a reference back would be a cycle. `ProjectSnapshot`'s
  declaration at `CodeIntelligenceService.cs:1851` is what kept `CompletionEngine.cs` from being deleted.
- N# spells member visibility by CASE, so a moved type's surface is wider than the C#'s (`DocQuery` went
  3 public / 17 private to 21 public / 0 private) — stated, not hidden.
- The estate is the BOTTOM of the dependency graph: no `.tests.nl` in BootstrapServices can EVER reach
  `Analyzer`, `SemanticModel`, `BindingMap`, `CodeIntelligenceService`, `MultiFileCompiler` or a CLI
  command; those need a `tests/native/*` project with a `Compiler.dll` dep.
- 018 closed `SystemsAnalyzer.cs` at 1,160 lines (2,390 → 1,160, −51.5% over eight slices) as a reviewed
  zero-policy mechanical host with `grep -c NSYS = 0`, `UNCLASSIFIED = 0` and `MISMATCHED = 0` — the
  completion assertion is a ZERO, not a line count. Twenty systems N# owners / 3,581 lines.
- Deletion was never available there: the `MultiFileCompiler` seam consumes `SystemsAnalyzer.Analyze`
  (`:318-328`, routing findings through the already-N# `SystemsFindingDiagnostics.ToCompilerError`) and no
  N# type can host a walk that re-enters the analyzer's own semantic models.
- `AnalyzeFunction` is RE-ENTRANT through `MergeDeclaredCalleeSummaries`, which reports against the OUTER
  caller — which is why the current subject cannot be sink state, and why that member's transitive
  closure is 118 members / 1,402 lines (the whole file). It is a DRIVER; only its policy moves.
- There is NO dedupe in the finding sink and there never was; what IS observable is the STABLE sort (file
  `OrdinalIgnoreCase` → line → column, ties keep insertion order) plus two call-path compositions.
  `systemsReport.functions[]` is DFS ROOT ORDER, not file order.
- The allow set has TWO testers and they are DIFFERENT tests: `WalkContext.IsAllowed` prefix-widens
  (`effect:`) and ORs across the block-level stack, `MergeDeclaredCalleeSummaries` uses exact `Contains` —
  they agree on all 180 function-level cells and diverge on 173 of 1,440 block-stacked ones.
- 018's territory boundary is FILE-scoped: `SystemsAnalyzer.cs` + `NSYS*` only. The SoA direct-column call
  gates lived in `Analyzer.cs`, so 017 took them.

### 3.7 The native test runner (020) — capabilities built vs proven unnecessary

- 020 named seven runner capabilities and built exactly ONE: **table-driven cases**, shipped as an N#
  LOWERING (one R-row declaration becomes R independent `[Fact]`s, so per-case identity is free and the
  emitter did not grow). The whole surface was already in the language except emit; the gap was ONE scan
  function, `TopLevelPlainTestHeaderEndsAt`, which accepted only `test STRING {`. `[Theory]`/`[InlineData]`
  was rejected on two independent grounds: it needs new `ColumnarIlEmitter.cs` the ratchet forbids, and a
  `[Trait]` is per-METHOD so N failures would hide behind one line.
- PROVEN UNNECESSARY: `skip` (zero `[Fact(Skip=…)]`, `SkipException`, `[ConditionalFact]` or filters across
  2,818 attributed methods in 279 classes; the one true `Skip=` is `DockerFactAttribute` in a project the
  gate never runs, and N#'s `skip` is a STATIC modifier that cannot express a RUNTIME precondition);
  process launch as a RUNNER capability; and a native project taking a PROJECT REFERENCE (the decline is in
  the EMITTER'S TYPE RESOLUTION, not in how the assembly arrives). SERVED ALREADY: setup/teardown, async
  `Task`, async `ValueTask`, structured failure JSON, whole-run timeout. `nlc test`'s JSON envelope is
  byte-for-byte the schema it had at slice 1. **Unused runner infrastructure is not completion.**
- `nlc test` counts each TABLE ROW as a test, so a project's total and its declaration count diverge.
- The `tests/native` estate is compiled and run by the LIVE CLI, so a capability and its first consumer can
  land together with NO toolset republish — unlike the BootstrapServices estate, which the PINNED toolset
  compiles.
- Terminal 020 census over all 24 surviving `tests/*.cs`: bucket (a) = 0, (b) = 110, (c) = 85, (d) = 350
  over 545 bodies. The 195 (b)/(c) bodies retire with their C#-owned SUBJECTS under 021 and 015.
  `Program.Testing.cs` is 617 lines with 43 kernel call sites over 34 N#-owned entry points; its residue is
  three internal invariant sentences on CLR-handed impossible paths.

### 3.8 021's terminal state and the measured AOT direction

> **CORRECTED 2026-09-01 by two decodes proven by execution (a NativeAOT `osx-arm64` publish + run).**
> `MetadataLoadContext` is AOT-compatible (`ilc` zero errors; its `IL3050` are false positives on
> metadata-only overrides), and so is `PersistedAssemblyBuilder` — the emitter's ONLY builder (one site,
> `ColumnarIlEmitter.cs:3991`; zero `DefineDynamicAssembly` sites) — including with an MLC `RoAssembly` as its
> core assembly and MLC types in every signature position (a 2,560-byte assembly saved and read back clean).
> NativeAOT forbids exactly two things this compiler does: loading an assembly into its own process
> (`Assembly.LoadFrom` → `PlatformNotSupportedException`; `Assembly.Load` → `FileNotFoundException`; the
> emitter's runtime-loader sites `:2794/:9314/:9329/:9359` plus 3 N# sites) and generating code to RUN
> in-process (`DefineDynamicAssembly`, unused). Consequences: the "replace MLC with `MetadataReader`" task is
> dead; the `MetadataBuilder` second executor is OFF the AOT path (ownership work only — and Reflection.Emit is
> already spellable from N# while `MetadataBuilder` is not, so the 015-E declaration host ports to N# ON
> Reflection.Emit with no catalog widening); the AOT work is a drafted task 022 — (1) AOT capability floor over
> the full builder/opcode/131-member surface, (2) one type universe: delete the runtime-loader half and
> re-source `metadataPath` off `Assembly.Location`, (3a) admit `new` on a `nuget:` type → (3b) retire the
> `Analyzer.cs` MLC quarantine, (4) serve the editor from the analyzer's universe (VS Code-gated),
> (5) a NativeAOT `nlc`. Census at `8cf40128a`: 105/403 production `.nl` name reflection types (70 %
> `Columnar*`, 20 % `Analyzer*`); 131 distinct reflection members, only 4 MLC-hostile; `MetadataLoadContext`
> IS spellable from N# — the one wall is `new` on a `nuget:`-sourced type. Filing task 022 and shelving the
> writer are pending the owner's decision. The bullets below are the 021 audit's record as written and are
> superseded where they conflict with this note.

- The closing contract is a CONJUNCTION of four: every surviving non-N# file must be *pre-existing,
  non-growing, mechanical, and explicitly reviewed against a canonical N# owner*. Three PASS.
  **`mechanical` FAILS for `Columnar/ColumnarIlEmitter.cs`** — 144 user-facing sentences at 21,519 lines,
  72 of them decline sites reaching users as `NL103 Declined at <site>`, the identical class 021/2 already
  migrated out of `ColumnarProgramInputBuilder.cs`. So IL generation has no single N# owner and the 021 box
  stays UNCHECKED. Naming a file's future owner is not the same as the file being mechanical today.
- The named remainder is exactly three items: the emitter (four `015` sub-tasks plus the AOT
  metadata-writer task), the `MetadataLoadContext` quarantine (17 members plus nested
  `NSharpMetadataResolver` → the AOT external-type-model task), and visual IDE verification.
- **The inherited AOT premise is DEAD.** `DogfoodKernelLoader` does not exist — retired at `3c963eb5d`
  ("Static bind columnar kernels and retire dogfood loader"), an ancestor of the tip. The real blockers are
  (a) Reflection.Emit in the emitter — 1,190 `OpCodes.` sites, 177 `TypeBuilder`, 52 `ILGenerator`, 27
  `MethodBuilder`, 9 `AssemblyBuilder`, 5 `ModuleBuilder`, 2 `PersistedAssemblyBuilder`, plus three
  `Assembly.LoadFrom`/`Load` sites and `Program.Testing.cs`'s collectible `AssemblyLoadContext` (under a
  single-binary AOT `nlc`, `nlc test` cannot load an emitted assembly at all and the native runner must
  SPAWN the built test executable); and (b) the analyzer's MLC external TYPE MODEL.
- **The AOT leg is measured shut at the language level**: `MetadataReader` is unspellable from the estate
  in five spellings, and behind that, 74 of 396 production `.nl` files open with `import System.Reflection`
  and 99 name a reflection object type on a line of code. Replacing MLC is a whole external-type-model
  swap across a quarter of the estate — a TASK, not a slice. The mechanism is already half-reachable:
  `System.Reflection.MetadataLoadContext` is ALREADY a `nuget:` dependency and
  `ExternalAssemblyScan.CreateMetadataLoadContext` already builds one from N# by reflection-invoke.
- **THE AOT DECISION, not to be re-litigated**: the plan-row body emitter targets the EXISTING
  Reflection.Emit `ColumnarCodePlanExecutor` FIRST; `MetadataBuilder` arrives LATER as a SECOND EXECUTOR
  over the SAME plan rows. It is NOT built AOT-first, because coverage is the scarce thing and backends
  are cheap once the IR is total; the end state is one N# IL owner with two backends.
- **The editor and the analyzer see two different type universes**: the LSP's `_loadedAssemblies` is THREE
  assemblies (`typeof(object)` and `typeof(List<>)` are both `System.Private.CoreLib`) against the
  analyzer's 27 `CommonAssemblyNames()` plus project references. Completion cannot offer a type from a
  user's package and hover cannot name one. The fix is serving the editor from the analyzer's universe,
  which is the AOT type-model task — **do not "fix" it by adding a fifth seed name**.
- `HoverHandler.ResolveIdentifier` is unreachable for any document INSIDE a workspace (a 666-position ×
  2-configuration sweep reaches its formatters zero times; `DocumentManager.FindProjectHover` answers
  first) and IS reachable for a loose `.nl` opened outside the server's workspace root.
- **The playground is a SECOND IMPLEMENTATION of N# semantics** and 7 of 14 comparable programs already
  answer differently from `nlc run` (int and double division by zero, `0.1+0.2==0.3` under a 1e-7
  tolerance, record and union `print`, `"n=" + 1`, shorthand union binding). Routing it to the canonical
  path is not a refactor, and there is no process to spawn and no Reflection.Emit inside a browser tab.
- A hard boundary no future N# capability removes: a C# attribute argument must be a compile-time
  constant, so an attribute name is the one residue that can never be *defined from* an N# owner. The same
  holds for an MSBuild property default. That is why the eleven JSON-RPC 2.0 member names that stay must be
  ecosystem facts.
- The `(b)` bucket — retires with its subject — MAY NOT RETIRE UNPINNED: `DaemonProtocol.cs`'s wire DTOs,
  `QueryCommand.cs:108`'s ordering and `Program.cs`'s diff labels are pinned through the SHIPPED BINARY by
  `tests/native/cli-command-contracts`, which outlives any C# behind it.
- The `.nl`-vs-`.cs` ratchet asymmetry is the DESIGNED GRADIENT: `.nl` carries no rows and grows freely,
  every `editors/vscode/test/suite/` row sits at its ceiling.
- The one operative campaign rule for a residue: **"define in terms of, do not restate"**. `IsBuiltInTypeName`
  reads `BuiltInSimpleType(name) != null`, so sixteen of eighteen members cannot drift;
  `GetNativeTestOutcomeRank` reads the three outcome kernels rather than restating three literals, which
  closed a real gap.

### 3.9 The 015 completion roadmap, re-measured (superseded in part)

The roadmap's three-way classification of `ColumnarIlEmitter.cs`'s residual policy surface is correct about
WHAT lives where and stale in three named ways: every line number is stale by +24 to +124; **"MOVABLE —
EXHAUSTED" is FALSE** (that sweep read the dispatch ARMS and never the HELPERS — a name-match of all 449
emitter members against every production `.nl` `func` returns 34 hits / 2,706 C# lines, whose coherent
residue is a 25-member / 396-line / 286-call-site type-admissibility family with a live N# owner on every
row, i.e. duplicated semantic authority, which became `015-A`); and blocker #1's "future plan-row
lambda-body emitter" ALREADY EXISTS AND SHIPS. Blockers #2, #3 and #4 were re-probed at `6fcb41f64` and
HOLD.

- **MOVABLE.** Interpolation string-classification splits were the only clean movable family and
  `TrySplitBaseCall` was the last. Two marginal remainders DECLINED as not-clean-decision-deletions: the
  decimal-literal VALUE parse (fused with reflection-backed ctor emission) and the entry-point return-shape
  rule (already N#-owned for async; the residual is reflection-typed return wrapping).
- **BLOCKED-WITH-RECORD #1, the LAMBDA-TAKING FAMILY** (the dominant block): `case 9` →
  `TryEmitEnumerableExtensionCall`, `TryEmitExplicitEnumerableExtensionGenericCall`,
  `TryEmitLambdaLiteral` + `EmitLambdaBody` (a recursive C# sub-emitter), `BodyReferencesEnclosingChain`,
  the `<>c__DisplayClass` capturing residual, and two preflight members. Stages 1–3a landed
  (signature/capture-set/return-type SELECTION → N#); 3b/4/5/6 are gated on the plan-row lambda-body
  emitter. **B inherits a constraint it must not soften**: a lambda body cannot be routed shape-by-shape
  with the C# sub-emitter kept as a fallback — that is a shadow route and duplicated authority; the cut is
  gated on the planner's coverage being TOTAL for the bodies it claims.
- **#2, the C# PREFLIGHT TYPING ENGINE** (`TryGetPreflightExpressionType` + family, 8 members / 629 lines,
  36 call sites on the root alone): reflection-bound expression-TYPING authority serving interpolation
  parsed holes and lambda return inference. Candidate (a) is PROVEN load-bearing — it types the USER's own
  enclosing-type statics, not catalog facts — so rerouting it is the forbidden
  add-a-planner-for-a-relocation anti-pattern. Retires via a real N# typing-owner port.
- **#3, the LIVE case-12/13 RESIDUAL FAMILIES** (~227 lines): short-circuit `&&`/or-else, null-comparison
  and coalesce over nullable+ref, signed `+ - * /`, ordering, ref-identity equality on user reference
  types, string+char concat, `String.Concat` pair, and `case 13` ternary. All self-emit-load-bearing by
  the four-surface probe. They retire ONLY as their non-plannable OPERAND forms become N#-plannable
  (member-chains-on-call-results, dictionary indexers, enum string constants) under the four-surface gate —
  never as a relocation.
- **#4, the BLOCKING-AWAIT MODEL** (`case 53` `TryEmitBlockingAwait`, 52 lines, plus the `case 73`
  await-foreach consumer; the await family is 5 members / 245 lines). The accepted synchronous
  `GetAwaiter().GetResult()` model retires when REAL async-func lowering lands.
- **#5, INTERPOLATION CHAIN / PARSED-HOLE RESOLUTION**: chain tokenization is intertwined WITH reflection
  member/local/getter resolution and parsed holes route through #2. No clean string-classification split
  remains; retires with the preflight port.
- **MECHANICAL (the target end state, already non-growing)**: control flow and structural statements
  (block, if, while, for, return, break, continue, try/catch schema-4 region ops, lock, throw, print, var /
  typed-local / tuple-deconstruction lowering, assert and assert-throws, expression-statement assignment,
  the StatementExits mirror); the mechanical expression arms (parenthesized 7, checked 57, spread 64,
  unary 11, is/as 46/47, must 45, postfix 44, the match/pattern-test family, index reads 10, anonymous
  objects 59); construction/with/record/field-init (15/58/36/42, 52, record member synthesis, field init);
  iterator/async hosting (yield 72, foreach 29, MoveNext/state machine, async fault guards); and
  type/member definition (DefineType/DefineMethod/DefineGenericParameters, union and generic declaration +
  constraints, delegate mapping, bare-static and ref/out-deref reads (case 6), typeof, interpolation
  cast/equality/call-argument emit, base-call reflection RESOLUTION).
- **Campaign order (015-A → B, with C folded in and F riding along → D; then E and the AOT writer
  together).** `015-C`'s ruling: do NOT build a standalone N# typing owner — fold the typing answer into
  B's body planner, since a plan-row builder must already know each subexpression's type to pick opcodes;
  only the interpolation parsed-hole path needs its own entry point. `015-E`'s ruling: the declaration host
  `TryEmitColumnarAssembly` (2,024 lines / 41 decline sites / 57 sentences) is NOT a 015 ownership target
  and must NOT be cut by moving message literals (the 016 Stage-0 precedent) — it retires with the AOT
  metadata writer. `015-F`'s operand unlocks are not schedulable as slices at all: an unlock adds N# and
  deletes no C# until `case 12`/`case 13` go whole.

## 4. Arc records

One row per slice, newest first within each arc, verbatim from the slice records. The commit cell carries
the LANDED coordinator commit (`(landed)`; proved by subject/body and `--numstat` against the row's own
counts) — the records themselves were written before the coordinator committed, which is why some cells
also carry the decode/baseline tip the slice measured at. Only non-slice notes carry `no commit`.

### 4.0 Capability-gap arc (2026-09-10) — CLOSED at `b6a574bd9`

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| cap-gaps-2026-09-10 | `b6a574bd9` | 20 stream merges (P R A E1 S A2 E2 G2 G1 T G3 Q A3 A4 ACC M X Y + 2 merge reconciliations) and 3 root fixes; four proven gaps plus the adjacent gaps their acceptance sources forced; faithful Result/Union/NSharpEventSubscription/SimdReductions translations as native tests | a stream that runs a partial native sweep hides regressions (three found only by full sweeps or the gate); a test build that fails reports total 0 and looks green to a `failed==0` filter; two streams implementing one operator (`?.`) must be reconciled to ONE owner, not merged side by side | estate 8,339; 66 native projects; corpus pin 93; unit 399 |

- Root fixes on the integration branch: `6e65877f4` (an unguarded `X?` canonical branch hid every
  nullable interface typed local), `a54d45799` (one admission owner for generics over type parameters),
  the `base(base.Value)` and static-field-receiver `TryGetValue` regressions (A4), a double-`box` merge
  collision producing unverifiable IL (A4).
- Decisions recorded: explicit imports outrank project-wide auto-discovery (NL209 on a two-import tie;
  auto-discovery kept as a documented feature); ambiguity between two external conversions stays NL202
  with the tie named (no docs-page repro exists in the default reference set); ACC's general null guard
  (kind 75) replaced A3's call-only `?.` (kind 74 now `default`).
- Owed: the visual VS Code click-through at the pushed tip.

### 4.1 Task 015 — the emitter (box UNCHECKED, reopened at `6fcb41f64`)

Outcome: 015 does not complete and its box stays unchecked by design. The `015-A` arc (duplicated
type-admissibility authority) CLOSED at `87afbcb39`, taking `ColumnarIlEmitter.cs` 21,519 → 20,984 (−535
lines, −35 members, 476 extent lines across 35 members, 308 call sites rerouted, ten behaviour fixes
carried). The `015-B` arc (the method-body door) opened at `9bd9aa222` and has landed B1–B15, taking the
emitter to 20,784 / 19,768 non-blank and the BootstrapServices estate 7,030 → 7,190 blocks; B16 (door kinds
7 and 55) is the active slice at `40e0cc20e`. Only three B-slices carry commits (`9bd9aa222`,
`b99b7dc6f`, `d0e0faa3f`); the rest are recorded against their decode tip.

#### The reopening decode (no cut taken)

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| soundness-rules | `0291d7692`, `6526ab9ad`, `39f535c1c` (merged `563524668`, gate r21) + `1af767a05`, `a9085ef7a`, `3afa07bb9` (branch `stream/soundness-rules` off `2cdc8be44`) | the error-docs arc's SEVEN exemptions become seven enforced rules and the exemption list reaches ZERO: NL803 `new` on a type with no instances (abstract class / interface / static class, at the `new` site), NL802 an unextendable base, NL801 more than one base class, NL806 a constructor arity, NL307 a base chain that closes on itself, NL502 an arm below a catch-all, NL204 a cast or `as` with no conversion — plus NL304 widened to `out` parameters. Contract A is now unconditional | **THE ESTATE, NOT REVIEW, FOUND EVERY FALSE POSITIVE — three of them, each in a pre-existing contract or in the compiler's own source.** `AnalyzerTargetTypedOperands.tests.nl`'s lenient-resolution contract caught NL204 accusing `(NoSuchTypeAnywhere)v` (a cast resolves its target with `ResolveType`, so an unresolved name arrives as a bare `ExternalTypeInfo`, and `NL201` did NOT fire — the reader was told the one thing that was not true). The 103-project differential caught the `out` rule accusing `NumericLiteralFacts.TryParseUnsignedIntegerMagnitude`, which returns from its `try` and all three `catch` clauses: `AnalyzeTry` had returned a flat `false` for "always exits" since it was written. And ten `match` fixtures went red on NL502 — nine because the rule was RIGHT about a genuinely unreachable arm the fixture had spelled incidentally, one because an `IdentifierPattern` named "one" is a BINDING, not the literal it stood for | catalog 78, exemptions **7 -> 0**, pages 90 -> 98 (NL801/802/803/806/307/502/204 new, NL304 extended); estate 7,524 -> **7,616**, Failed 0; 5 differentials over 102-103 projects, every one BYTE-IDENTICAL at the end of its slice; audit 18/18; unit 593/593; **1 C# line changed** (`Analyzer.cs:1944`, `Begin(expr)` -> `Begin(expr, _patternReachability)`, 1 insertion / 1 deletion, `currentLines` 2357 unchanged) with a two-key repin `head-v1:7f26d22e0b4b070a` -> `head-v1:30dd07bb9e9a5cb8` |
| error-docs | `35ae2555d` (arc `27a6d24f6`..) | every printed "Read more" link went from 404 to a real page: one URL constant, 23 dead codes retired, an autogenerated sidebar, an 8-code index, 90 pages, and two contracts | a docs page is only as true as the compiler run behind it — contract B executes all 90 examples through the shipped `nlc check` and was RED on its first run against pages that had shipped months earlier | catalog 101 -> 78 (68 compiler + 10 linter); pages 5 -> 90; contract 12/12; estate 7,511; corpus pin 71 -> 73 |
| FORMAT-DISCOVERY WIDENING + the estate reformat | two commits (branch `stream/format-tests-widening` off `385b7e8d1`) | **`FormatCommandKernels.ShouldFormatDiscoveredPath` stops refusing the `.tests.nl` SUFFIX**, and its two now-dead helpers `PathEndsWithTestsNl`/`PathEndsWithAsciiIgnoreCase` are deleted, so `nlc format --project X` and `nlc format <file>` finally answer the SAME question about the same file. The `tests/fixtures/**` rule stands and is now asserted for the suffix too. `tests/CliParityAuditTests.cs` moves 2/2 lines because its discovery fixture used a BROKEN root `Program.tests.nl` as a skip exhibit — discovery would now find it, so that exhibit becomes canonical `.tests.nl` source and the broken one moves inside the excluded fixtures tree where it proves the rule covers the suffix. **`FormatterWalkState.Snapshot`/`Restore`/`FormatterPositionSnapshot` and their four contracts are DELETED** with the 33-line header that explained the measurement pass: the width rule that measured expressions is gone, so the pair had no product caller, and it must never get one — a snapshot around anything that can emit a comment rolls the cursor back and emits that comment twice. The second commit is the mechanical reformat the wrapping slice measured but deliberately held | **`--check` DOES NOT FORGIVE A DECLINE, SO THE CENSUS HAD TO COME BEFORE THE REFORMAT, NOT AFTER.** `FormatSource` throws on both a front-door parse error and a `FormatSafe` decline; the per-file `catch` sets `failed`, and `GetCompletionKind(failed:true, …)` returns 1 — so a decliner inside a gate path is a HARD Step 2b failure, not a silent skip, and the early return means `--check` then never prints WHICH files needed formatting. The census found **23 declines in two families, and the eight the brief named were only one of them**: 8 reparse-gate declines (`tests/native/**`, the raw-string family plus `ColumnarEmitFacts.tests.nl`) and **15 `Formatter does not handle expression type: AllocExpression` on plain `.nl`** under `docs/design/systems-samples/proofs/**` and `artifacts/**`. The 15 are NOT the widening's doing — they are non-`.tests.nl` paths discovery already walked — which corrects the pre-flight worry: **`nlc format --project .` at the repo root ALREADY exited 1 before this slice**, and the widening adds 8 decline lines without changing that exit code. Neither family touches a gate path. Second finding: **the reformat is TWO invocations, not one** — `tests/fixtures/issue-tracker` is a gate path that a root walk excludes by its own `test(s)/fixtures` rule, so it is only reachable as its own `--project` root. Third, and the one a reader will notice: the reformat **drops the `public` keyword in 16 files (~367 occurrences, 5 of them in a gate path)**. That is not information loss and not new — `FormatterSyntaxText.FormatModifiers` documents `public`/`private` as the only two droppable modifiers because N# encodes visibility in the identifier's CASE, and `ShouldPreserveExplicitCasingVisibility` keeps the keyword wherever it is not redundant. It merely becomes visible now, because these files had never been through a WRITE pass — only a `--check` on four paths. Proven neutral, not assumed: six affected `tests/native` projects run row-for-row identical before and after | **Reformat touches 286 files — 272 `.tests.nl` + 14 product `.nl` — and all 238 inside the four gate paths are `.tests.nl`, so ZERO product `.nl` the gate already formatted moves.** Lines **406,711 → 414,836 (+8,125)**, **>120 chars 15,924 → 16,207 (+283)** (the wrapping slice predicted +8,127/+283 at its own tip), bytes 19,222,203 → 19,275,914. **Fixed point over all 932 sources: pass 3 == pass 4 byte-identical**, and `format --project tests/fixtures/issue-tracker` reports "Formatted 0 file(s)." on the second pass. `format --check` exit 0 and "All files are properly formatted" on all four gate paths WITH `.tests.nl` included, and a negative control proves the gate really sees them — a deliberate violation appended to `FormatterConfig.tests.nl` is caught and named, rc 1, and reverting restores rc 0. Estate **7,302/7,302 Failed 0 BEFORE the reformat and 7,302/7,302 after** (baseline 7,305; net −3 = +1 discovery contract, −4 snapshot contracts); `dev.sh --since` selected the FULL unit suite 596/596 Failed 0. `nlc check --json` over all 26 `project.yml` under the gate paths **byte-identical** before/after against a pre-reformat reference worktree (md5 `d1379254ec08262160029496ddbbc111`, 3,591 lines both). Ownership audit **17/18 → 18/18**: row `text-v1:33b472145106e25d` → `text-v1:1b774ad91cf77e84` (exactly the value `1e192a8c2` predicted, since `CliParityAuditTests.cs` was byte-identical to that commit's parent) and head `head-v1:345b890bcab2f222` → `head-v1:ff22308bc20ee46a` **recomputed at this tip, not inherited**, in BOTH keys; manifest still exactly 391 lines |
| `015 reopening decode` | `208ecaa89` (landed) | No production file edited. Re-measures every roadmap number at `6fcb41f64`, re-probes all recorded blockers, writes the `015-A`..`015-F` campaign plan and the AOT decision. NO CUT TAKEN | "MOVABLE — EXHAUSTED" is FALSE: the roadmap's sweep enumerated decision ARMS, never HELPERS; a name-match of 449 emitter members against every production `.nl` `func` finds the 25-member type-admissibility family (396 lines, 286 call sites) with live N# owners on every row | emitter 21,519 / 20,457 non-blank / 449 members / 20,348 extent; +86 GROWTH since the 015 pause (21,433), invisible to the audit's epoch ceiling 21,723; 145 sentences (133 declines / 8 internal throws / 4 `Ldstr`); plan-row planner covers 10/21 statement + 7/27 expression kinds |

**Soundness-rules arc findings (2026-09-03, `3afa07bb9`).**

- **A rule with no reporter is not a rule, and seven of them shipped.** Each was reproduced through the
  shipped CLI before a line moved, and four of the seven were WORSE than silent — `new Stream()`,
  `new Console()`, `class Both : Left, Right`, `new Point(1, 2)` and `class A : B` / `class B : A` all
  reached the emitter and died as an `NL103` naming the columnar backend rather than the mistake. Enforcing
  the rule in the analyzer replaces a backend sentence with a language one.
- **THE ANALYZER'S CONSERVATISM IS PER-QUESTION, AND REUSING IT ACROSS QUESTIONS IS THE BUG.**
  `IsPatternPossible` answers "can this value BE that type" — right for `is`, wrong for a cast, because
  `(int)3.5` is a legal conversion between two types no value belongs to both of. `IsCastPossible` wraps it
  with the numeric domain, enums and user conversion operators. The mirror of the same lesson: two unrelated
  unsealed classes are still admitted, because narrowing that would move `is` and every match arm with it.
- **A DEFAULTED TRAILING PARAMETER IS FREE ON A CONSTRUCTOR AND COSTS 53 CALL SITES ON A METHOD.**
  `ClassTypeInfo` gained `isAbstract` with zero estate churn; `CheckLocals` and
  `AnalyzerTargetTypedOperands.Begin` each had to be written out at every call site, because an N# caller
  cannot omit a defaulted parameter on an instance method.
- **`AnalyzerDefiniteAssignment` IS AT THE PER-CLASS MEMBER-FUNCTION CEILING** — adding ANY member
  function declines the whole class at `parse.struct`, measured with a one-function probe — so the `out`
  rule's sentence lives on a sibling class taking the sink as an argument. And `where` is a RESERVED WORD:
  naming a local `where` declined the class at its header with nothing said about the identifier.
- **`virtual func` + `override func` in ONE compilation unit declines** at
  `emit.declaration.override-target: no overridable base`, over an abstract base and over a plain one. The
  NL803 page's fix examples use a subclass that ADDS a member because that is what compiles today.
- **A bare `Name: Type` member does not parse inside an `interface`** (`parse.interface`), so an interface
  used in a docs example must declare methods.
- **The caller's half of `out` was already true and the notes said otherwise.** An `out` ARGUMENT has
  always marked its target assigned; a plain argument does not. `memory/components/error-reporting.md` now
  says which half landed when.

**Error-docs arc findings (2026-09-03, `35ae2555d`).**

- **Every "Read more:" link the compiler had ever printed was dead.** `docs.n-sharp.dev` is NXDOMAIN and always
  was; there were THIRTY spellings of it plus a second, incompatible `errors/<category>/<code>` shape pinned by the
  golden suite. `DiagnosticDocs.Base` is now the only place the product names a documentation host.
- **Twenty-three of the catalog's 101 codes had NO production reporter** — measured by sweeping every `ErrorCode`
  member against `*.nl` and `*.cs`. Retired, each naming what enforces the rule instead: NL950-954/NL960-963 (the
  systems analyzer's NSYS010/020/030/040/060), NL901/NL902 (NL001/NL006), NL904, NL205, NL403, NL404, NL406, NL408,
  NL603, NL604, NL804 (NL325), NL805 (NL202, at the argument), NL206 (NL201), NL302 (NL201/NL301). `NL805` and
  `NL302` were found by probe and by call-site sweep respectively, not by reading names.
- **A contract that reads nothing passes everything.** Contract B silently passed every example until it was
  noticed that `nlc check --text` writes DIAGNOSTICS TO STDERR and only its summary to stdout. Any harness that
  scrapes `nlc` output must read both streams.
- **Three emit walls on the contract path:** `DotnetRunner.RunProcess` (a cross-assembly static returning a user
  class) declines, though `Process`/`ProcessStartInfo` themselves cross; `psi.StandardOutputEncoding = Encoding.UTF8`
  declines; `RunProcess`'s `Nullable<TimeSpan>` will not take a bare `null`.
- **The growth ratchet governs `website/`.** `sidebars.js` is a tracked non-N# file: a new `_category_.json` beside
  the pages was refused outright as OWN003, and a 20-line explanatory comment as OWN004 "never raise a ceiling". The
  sidebar edit had to SHRINK the file. `website/docs/**` carries no rows, so pages are free — but a Docusaurus build
  leaves `website/.docusaurus/` and `website/build/`, which the audit reads as OWN009. Delete both before a gate.
- **Seven codes are exempt because nothing enforces their rule**, each with a `code|defect|sentence` row and a probe
  program the contract runs every time: NL204 (`v as string` on an int, silent), NL502 (a wildcard arm before a live
  arm, silent), NL802 (a sealed base, accepted), NL803 (`new AbstractShape()`, accepted), NL307/NL801/NL806 (reach
  emit and die as an NL103 decline). The day one starts reporting, the contract fails and demands its page.
- **Two codes CANNOT be reported alone, and the marker syntax had to admit it.** The linter's terminator test is a
  strict subset of the analyzer's, so every NL006 co-fires with NL312 at the same line; NL923's report is gated on an
  unresolved-name error, so it only ever appears beside one. `// ERROR NL006, NL312` claims both.
- **Product defects found by writing the pages** (queued as chips, not fixed here): `out` parameters are NOT covered
  by definite assignment though the notes claimed they were; a parser `<error>` placeholder cascades into NL903 and
  NL012; `new Box()` as a bare statement declines at NL103 against NL313's own hint; two top-level functions of the
  same name and different arity decline as NL103 rather than NL306; NL701's hint says paths are project-root-relative
  and they are file-relative; NL321's and NL702's suggested fixes do not themselves compile; NL010 is blind to `catch`
  clause types; NL001/NL012 count a WRITE as a use, so `total := 0; total = 5` is accepted; and 206 of 296 `.tests.nl`
  carry a dead `import System` — `nlc check` never lints `.tests.nl` while `nlc test` does, two bars.


#### Complete `015` owner

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| Complete emitter | `773dbf1ff`, `8ec52542b` | Entire 16,635-line C# emitter and 53 canonical cases become N#-owned; direct BSS route, no fallback | Formatting must preserve explicit private field bits; final full owner IL equals the accepted private candidate | exact 87; audit 18; gate 595s, 521 C# / 7,968 N# / 36 VS Code / 68 IL; installed self-host 7,968 |

#### The `015-A` arc — duplicated type-admissibility authority

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| `015-A6` | `87afbcb39` | `ColumnarIlEmitter.cs`: 3 C# members deleted (`IsSupportedType` 49 lines/72 sites, `IsSupportedAnonymousUnionArmType` 5/2, `IsClosedUserGenericInstantiation` 6/10 = 60 extent lines, 84 sites, 82 external) → `ColumnarTypeOfPlanner.IsSupportedType` / `.IsSupportedAnonymousUnionArm` / `.IsClosedSourceGeneric`; new `ColumnarSupportedTypeHeadFacts.tests.nl` (250 lines / 94 asserts / 6 blocks) | `SymbolType.IsSZArray` is TRUE for a pointer AND a by-ref, on BOTH `RuntimeTypeBuilder` and `TypeBuilderImpl`; the head's array arm trusted it, so `UserStruct*`/`UserStruct&` were in the whole supported surface and `ref UserStruct` never reached the by-ref arm written for it. FIX 1 goes in the HEAD, not the arm | emitter 21,054→20,984 / 416→413 members; 82 IL = 82 source sites; family `STILL_DECLARED_IN_CS` 3→0; corpus 90/90 byte-identical; estate 7,062→7,068; gate EXIT 0, 22m 37s |
| `015-A5` | `31a3e2d93` (landed) | `ColumnarIlEmitter.cs`: `IsSupportedExternalType` (3 lines / 2 sites) + transitive private `IsSupportedAspNetExternalReferenceType` (9 lines / 3 sites) deleted; 4 sites rerouted — 2 to `ColumnarTypeOfPlanner.IsSupportedExternalType`, 2 receiver-shaped ones to `ColumnarRuntimeInstanceMemberResolver.IsSupportedAspNetReceiver`; new `ColumnarExternalTypeGuardFacts.tests.nl` (7 blocks) | The two C# defects are NOT one bug with two faces and need TWO distinct guards: the array case is `IsPointer` asked where `HasElementType` was needed; the open-generic case is `ContainsGenericParameters` reading False on a `TypeBuilderImpl` (its `HasElementType` is False, so a `HasElementType` fix misses it) | emitter 21,068→21,054 / 418→416; `IsSupportedExternalType` DIVERGENT 19 = 17 tightenings (both defects) + 2 ruled R2 widenings; 8 real AspNet runtime array cells `cs=T nl=F`; estate 7,062; gate EXIT 0, 22m 44s |
| `015-A3`+`015-A4` | `4accb8c4e` (landed) | `ColumnarIlEmitter.cs`: 4 C# members deleted (35 extent lines) — `IsAdmissibleCollectionElement` 19/16, `IsSupportedReadOnlySpanType` 7/4, `IsSupportedSpanType` 7/4, `IsAdmissibleHashSetElement` 2/4 → `ColumnarTypeOfPlanner`; A3 WRITES the two span heads as narrowings of `IsSupportedSpanLikeType` (no N# owner existed); new `ColumnarSpanHeadAndElementFacts.tests.nl` (173 lines / 5 blocks / 77 asserts) | Ruling: TWO N# span heads, not one merged head — measured over 20,164 ordered span-typed pairs the two-head rule matches C# on every one (`CS_VS_NL_PAIR_MISMATCHES 0`) and a folded head differs on 588, including `ReadOnlySpan<int> → Span<int>` for which no CLR conversion exists | emitter 21,115→21,068 / 422→418; 27 IL = 27 source sites; 852 cells / 4 divergent (all R2 widenings, not one tightening); corpus 90/90 byte-identical; estate 7,050→7,055; gate EXIT 0, 22m 33s |
| `015-A2` | `f2239872c` (landed) | `ColumnarIlEmitter.cs`: 19 C# members deleted (227 extent lines, 170 sites — 154 move, 16 vanish in deleted bodies) → `ColumnarTypeOfPlanner`; 4 new named buffer heads written in N# (`IsSupportedArrayPoolType`/`MemoryPoolType`/`MemoryOwnerType`/`MemoryType`); dead `bindings: ColumnarFragmentBindings` parameter removed from 12 admissibility functions + 60 call sites; new `ColumnarSupportedTypeConeFacts.tests.nl` (387 lines / 9 blocks / 194 asserts) | A flat type corpus cannot see what a reroute changes — the N# owner recurses into N#'s `IsSupportedType`, not C#'s; the 25-wrapper composed-input probe found exactly 10 divergent cells in 8,316, every one a `cs=F nl=T` WIDENING over R1/R2, not one tightening | emitter 21,385→21,115 / 441→422; N# call sites in emitter 83→236 (`ColumnarTypeOfPlanner` 5→159); 154 IL = 154 source; corpus 92/92 byte-identical; estate 7,041→7,050; gate EXIT 0, 22m 28s |
| `015-A1` | `57e141ea1` (landed) | `ColumnarIlEmitter.cs`: 7 C# members deleted (142 body lines, 41 sites) → `ColumnarTypeOfPlanner` (`SplitTopLevelPipes`, `TryResolveKnownExternalType`, `OpenValueTupleType`, `IsSupportedJsonType`), `ColumnarBaseTypePlanner` (`IsRuntimeInterfaceType`, `EnumerateInterfaceAndBases`), `ColumnarRuntimeInstanceMemberResolver` (`SubstituteClosedTypeArguments`); `TryResolveLoadedExternalType` KEPT (second UNMATCHED entry point); one dead `using YamlDotNet.Serialization.NamingConventions` removed; new `ColumnarReroutedOwnerFacts.tests.nl` (225 lines / 5 blocks / 82 asserts) | Deleting the C# is what makes an unpinned N# owner permanently unpinnable — the differential can never be re-run on it. Sweep the estate for pins BEFORE the cut: 5 of A1's 7 owners had ZERO native contracts. The corrected leaf criterion is "calls no family member", not "nothing calls it" | emitter 21,519→21,385 / 448→441; 37 IL vs 41 source sites reconciled by 4 self-recursions moving inside the N# owners; corpus 97/97 byte-identical; estate 7,036→7,041; two gates green (24m 59s, 22m 36s) |
| `015-A0` | `846389f16` (landed) | ZERO C# changes (`git diff -- '*.cs'` empty). Six N#-owner bugs fixed: `ColumnarTypeOfPlanner.nl` 1,480→1,544, `ColumnarRuntimeInstanceMemberResolver.nl` 1,046→1,075, `ColumnarBaseTypePlanner.nl` 252→258; new `ColumnarTypeAdmissibilityFacts.tests.nl` (302 lines / 6 blocks / 86 asserts). Publishes the 68-row / 12,115-cell differential grid and the staged A1–A6 cut plan | The reroute would have shipped live defects: `IsSupportedSpanLikeType` had NO element constraint, so `Span<UserStruct>` reached a `GetConstructor` that THROWS. Overturns the reopening decode's `IsClosedUserGenericInstantiation` divergence — 245/245 AGREE. 26 residual cells partition exactly into R1/R2/R3/R4 | grid 133 divergent → 28 same-row-set → 26 final; 48 EQUIVALENT / 8 DIVERGENT / 12 UNMATCHED rows; call-site census reproduces 286 to the digit; estate 7,030→7,036; gate EXIT 0, 22m 39s |

**Durable findings (`015-A` and the reopening decode).**

- The differential grid is 68 driven rows over 12,115 cells (every member with TWO live N# owners is
  driven against both): 133 divergent cells before the six fixes, 28 on the identical row set after, 26
  final; rows are 48 EQUIVALENT / 8 DIVERGENT / 12 UNMATCHED (A0).
- The 26 residual cells partition EXACTLY — AspNet-typed ARRAY 8, twice-loaded `IYamlTypeConverter` 7,
  three runtime generic parameters 9, second-owner-only pair 2 — which is how the arc knows nothing is
  unaccounted for (A0).
- Of the five divergences the reopening decode recorded, four reproduce and ONE IS OVERTURNED:
  `IsClosedUserGenericInstantiation` vs `IsClosedSourceGeneric` agree 245/245, re-measured 0/302 by A6
  before it enlarged its cut. A second reproduces SHARPER: naming `typeof(Stream)` inline does not merely
  spell it differently, it DROPS `FileStream` and `DirectoryInfo` (A0, A6).
- **R1, record do not change**: C# `t is GenericTypeParameterBuilder` admits only builder-backed
  parameters while N# `get_IsGenericParameter()` admits every generic parameter; the emitter only asks
  about types it resolved itself and a source parameter IS a builder-backed one. R1 is a CLASS (4 of 302),
  invisible to all 90 corpus assemblies, and is now pinned by a contract naming it as the deliberate
  difference it is (A0, A6).
- **R2**: N#'s rule (assembly full-NAME) is long-term-correct but unobservable — the compiler references
  YamlDotNet directly and loads it once. **R3**: the C# is the defect and the reroute is the repair —
  `IsSupportedAspNetExternalReferenceType` rejects value/by-ref/pointer/open-generic but NOT arrays, so
  `SomeAspNetType[]` was admitted without ever seeing `IsSupportedElementType`. **R4**: the two N# owners
  disagree with EACH OTHER — `ColumnarRuntimeInstanceMemberResolver`'s copy carries ONE TIGHTENING in
  8,316 cells and `ColumnarTypeOfPlanner`'s carries none, which is the measured reason the whole cone
  routes to the planner (A0, A2, A5).
- The two C# defects A5 fixed are NOT one bug with two faces: the array case is `IsPointer` asked where
  `HasElementType` was needed; the open-generic case is `ContainsGenericParameters` reading False on a
  `TypeBuilderImpl`, whose `HasElementType` is also False — so a `HasElementType` fix misses it (A5).
- **The reroute would have shipped live defects**: `IsSupportedSpanLikeType` had NO element constraint, so
  `Span<UserStruct>` reached a `GetConstructor` that THROWS (measured `NotSupportedException`), and the
  admissibility predicate is the only guard in front of it. Ten behaviour fixes were carried rather than
  preserved (A0, A5, A6).
- Two of A0's fixes are RE-ALIGNMENTS, not new policy: `ColumnarTypeOfPlanner`'s own RESOLUTION paths
  already enforced the constraints its ADMISSIBILITY predicates had lost — one file spelled the same rule
  twice and kept only one copy correct, precisely the failure mode 015 exists to remove (A0).
- **CHECK NATIVE CONTRACT COVERAGE BEFORE CUTTING**: deleting the C# is what makes an unpinned N# owner
  permanently unpinnable, because the differential can never be driven on it again. A1 found 5 of 7 owners
  with zero contracts, A2 12 of 19, A3+A4 both span heads with 0 and no owner to call, A6 found the 24
  asserts naming `IsSupportedType` were all composed rows pinning SUB-heads and ZERO of the head's own 20
  arms. +32 estate blocks across the arc, every one added because a sweep measured that nothing could tell
  the owner's answer from a wrong one (A1–A6).
- Reroute ORDER is forced by the call graph: `IsSupportedType` calls 12 of the other duplicates, so it
  moves LAST — a leaf-first cut would leave a C# root calling an N# leaf with eleven sibling leaves still
  C#. The corrected leaf criterion is "calls no family member", not "nothing calls it" (decode, A0, A1).
- **A widening cannot move an already-green corpus by construction**, so its silence is not evidence of
  decoupling; each such mutation must be carried by a named estate contract that breaks (A3+A4 pairs
  M1↔C1, M3↔C3, M5↔C4, M6↔C5).
- The out-parameter contract: `TryResolveKnownExternalType` agrees on the BOOL for all 39 canonicals, but
  on the FALSE path C# leaves the `out` as `null` while N# leaves it `typeof(object)` (16 of 39). A
  mechanical reroute would silently install `System.Object` into a slot every caller reads only on the
  true path; A1 routed through a fresh local and the guard rests on a direct 46-input probe, because the
  corpus cannot tell either way (A0, A1).
- `TryResolveLoadedExternalType` was KEPT: a member with a second, UNMATCHED entry point survives the cut,
  and the call-site count already says so (A1).
- The family is TERMINAL: all 25 numbered members and every transitive private read `csDeclared=False`,
  measured by the metadata instrument over all 36 rows. `FAMILY_ROWS_WITH_ZERO_NL_CALLS 6` is explained,
  not left as a number (two answered by `ColumnarBaseTypePlanner`, which the counter does not scan; two
  transitive privates called only from N#; two whose one site was the arm inside the deleted head) (A6).
- The centre is measurable: control C1 removes ONE arm (`typeof(int)`) from `IsSupportedType` and breaks
  its own block plus TEN written by four earlier stages, and the corrected coupling run shows deleting that
  one identity breaks 18 of 20 corpus programs (A6).
- The transferable method A6 handed to B: derive at the tip before editing; sweep the estate for pins
  before the cut; run the differential CONTROL-FIRST and reproduce the prior stage's published readings
  before reading a new one; reconcile the collapse at IL level against the source census; compare the
  corpus byte-for-byte with sources fixed and only the compiler swapped; take the two-key repin LAST (A6).
- **`015-B1` had to be the LOCALS-AS-LOCALS binding mode alone**, not a statement kind: the planner was
  specialised to the iterator lowering where a local is a hoisted state-machine FIELD (`Stfld` via
  `FieldPool`), not a `Stloc`, and every missing statement kind that declares or assigns a local was
  blocked behind it (A6).

#### The `015-B` arc — the method-body door

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| 015-B16 | no commit (decode tip `8cf40128a`) | ZERO C#. `ColumnarTypeOfPlanner.Plan` factored into `TryAppendRoot` (the FOURTH time, and the first that KEEPS the `try`/`catch`, because this owner's `Plan` had one); the door gains a kind-55 arm calling it and a kind-7 arm that is a child-count guard plus ONE recursion through its own dispatcher; kinds 7 and 55 move from the declined set to the claimed set (13 → 15); EIGHT pinned decline blocks rewritten as claims; classes G and Y added | **OVERTURN: the brief's kind-7 basis.** `FacadeRootMayNeedFacts` and ALL EIGHT cascade owners' `MayPlanRoot` open with `UnwrapParentheses`, so for nine inner kinds the host never reaches `case 7` — the OWNER claims the OUTER node; every owner's `TryAppendRoot` unwraps too, so one recursion reproduces BOTH host routes. The parenthesis costs NO row, and the arm widens nothing: it inherits the child's claim class exactly | estate 7,192→7,201 (+9, predicted exactly); emit-facts 38→41; corpus 68/64/3,669 rows/3,590 keys — ctlA-ctlB AND ctlA-slice both IL_DIFFS=0; probes 37 bodies IL_DIFFS=0, +24 claims −0 lost; **live +2, both named by the census BEFORE the run**; marker floor 461→463; live-tree 403/243, identical in order, one pre-existing NL011 shifted 669→702 by the file's own +33 lines; controls C1 5/C2 stack-overflow/C3 2/C4 3/C5 1, all predicted; gate 126/0 `ALL TESTS PASSED`, launched at 1-min load 4.55, 9.61 at exit (nine sibling agents building throughout) |
| 015-B15 | `40e0cc20e` (landed); decode tip `b460354c2` | ZERO C#. `ColumnarExternalStaticMemberPlanner.Plan` factored into `TryAppendRoot` (no try/catch added — this owner's `Plan` never had one); `ColumnarMethodBodyPlanner.TryAppendMemberAccessRoot` loses its scratch plan and its refusal → **door kind 8 CLOSED**, both cascade arms owned, class X added | The cascade's SEVENTH arm FALLS THROUGH on a decline and sets no `nsharpOwned`, so the door's guard becomes a CLAIM; one open plan is offered to TWO owners, safe only because `ColumnarCodePlan.Rollback` resets `Status = NotOwned` | estate 7,183→7,190 (+7); emit-facts 36→38; corpus IL_DIFFS=0 / 3,463 keys; probes +18 moved, −0 lost; live +5; gate 126/0, 21m50s |
| 015-B14 | `b460354c2` (landed); decode tip `5af0b2fec` | ZERO C#. `ColumnarInstanceMemberPlanner.Plan` factored into `TryAppendRoot`; door gains a kind-8 arm that asks both cascade owners in cascade order and claims only the second; `015-B8`'s "inert" plan-local mirror comment retired | **OVERTURN: kind 8 has TWO owners** — external-static (arm 7, asked FIRST) then instance-member (arm 8). Arm 8 sets `nsharpOwned = ClaimsRoot(…)` BEFORE `TryEmit`, so a set-then-failed claim declines the WHOLE FUNCTION | estate 7,175→7,183 (+8); emit-facts 34→36; corpus 68/45/1,851, IL_DIFFS=0; live +12; C7 costs exactly 1 body (`a[i+1].X` stops compiling); gate 126/0 |
| 015-B13 | `5af0b2fec` (landed); decode tip `92af20111` | ZERO C#. Door claims kind 57 `checked(…)` through its OWN recursion (flip `bindings.OverflowCheckingEnabled`, recurse, restore); `ColumnarDirectCallPlanner:611`'s delegate-invoke ARGUMENT reads `ArgumentsAdmitPrimitiveBinary()`; `:1040`/`:1208` receivers PINNED to `:854`'s rule | **OVERTURN: kind 57 has NO N# owner** — the B6/B7 factoring does not apply and byte identity is against the door's own recursion. `:611` was a LIVE type-side/append-side inconsistency: `TryGetArgumentTypes` admits a primitive binary its APPEND side refused | estate 7,166→7,175 (+9); emit-facts 32→34; corpus 68/45/1,839 keys, IL_DIFFS=0; +14 claim rows, 8 live bodies; NL402 64→65; gate 126/0 |
| 015-B12 | `92af20111` (landed); decode tip `b57c661a0` | ZERO C#. STAGE 2: `ColumnarTypeEquivalenceFacts.SameDeclaredIdentity` collapses to `Object.ReferenceEquals(a.get_Module(), b.get_Module())`, deleting the reflective `PropertyInfo` detour + its 11-line wall comment; `ColumnarConditionalPlanner.TryAppendRoot` gives the door TWO arms (ternary 13, short-circuit 12) | **OVERTURN: the surface is not a `TryAppend*` parameter** — it is the choice between two named forwarders; censused that way the inherited-surface family is CLOSED at four owners and the literal census returns 28 false positives | estate 7,158→7,166 (+8); emit-facts 30→32; corpus 68/41/1,721 keys, IL_DIFFS=0; +11 live bodies; residue scan 0/0/0/0; gate 126/0 |
| 015-B11 | `b57c661a0` (landed); decode tip `dd9f56863` | ZERO C#. STAGE 1: `System.Reflection.Module` onto BOTH `ColumnarExternalBindingPlans` tables PLUS a `get_Module` row on `GetInstanceCallPlan`'s `System.Type` member table; `IsHostAdoptedReturnShape` narrowed to the pre-pass's own two tests; `allowPrimitiveBinary` threaded into `ColumnarInstanceMemberPlanner.TryAppend` | **DECLARABLE AND BINDABLE ARE TWO ADMISSIONS** — the list alone left `a.get_Module()` declining at `emit.return.expression`, found by differential probe (`get_Assembly` compiled, `get_Module` did not) | estate 7,151→7,158 (+7); corpus 25/425 IL_DIFFS=0; 4 claim rows, 0 live; `IsSupportedRuntimeTypeName` 31→32; 8/8 controls exact; gate run twice, both green |
| 015-B10 | `dd9f56863` (landed); decode tip `6252626c7` | **The arc's FIRST emitter shrink**: the 118-line five-function type-identity cone (`TypesEquivalent`, `IsByRefType`, `IsSzArrayType`, `TryGetElementType`, `IsSameEnumType`) ported WHOLE to new `ColumnarTypeEquivalenceFacts.nl` (211 lines); `ColumnarIlEmitter.cs` keeps 3 forwarders, deletes 2 definitions; RangeIndex threads the surface into 5 inner planners | **OVERTURN: six plain-surface appends in five functions, not one selector.** The port has a partial N# sibling (`ExactTypeShapeMatches`) that is NOT the same function and must not be merged; the port is blocked on `a.Module`, routed reflectively rather than weakened | emitter 20,890→20,784 / 19,871→19,768; estate 7,141→7,151 (+10); corpus md5 `13d2574e…` unchanged 3rd slice running; +8 probe claims, 0 live; first two-key repin `head-v1:9717a7390756f51c` |
| 015-B9 | `6252626c7` (landed); decode tip `109bfa015` | ZERO C#. `ColumnarPrimitiveBinaryPlanner.TryAppendRoot` factored; door claims kind 12 (claimed 9→10); `ArgumentsAdmitPrimitiveBinary()` replaces eight hard-coded `false`s in `ColumnarDirectCallPlanner`; `ColumnarCodePlan` gains `EnableNestedValueFrame`/`HasNestedValueFrame` | **OVERTURN: the index-access argument is refused by a ROOT rule the scratch applies in the wrong place** — `allowOrdinaryIntIndex` is `parentFragment >= 0`, and the TYPE side typed arguments at `-1`, a position the value never occupies | estate 7,133→7,141 (+8); corpus md5 `13d2574e…` identical to B8; **+17 LIVE bodies** (the arc's largest move); 5/5 controls exact; gate 126/0, 22m31s |
| 015-B8 | `109bfa015` (landed); decode tip `4265cec9a` | ZERO C#. The plan-local MIRROR: `PlanLocalIsMirror` column + `EnablePlanLocalMirror` on `ColumnarCodePlan`; `ValidatePlanLocalsUsed` + `SeedMirrorAssignments` + an `Execute` refusal on `ColumnarCodePlanExecutor`; `PlanLocalMirrorTypes()` vocabulary; all four scratch sites armed; `ReadsPlanLocal` DELETED (`ColumnarMethodBodyPlanner` 666→626) | **OVERTURN: there are FOUR scratch sites, not three, and only S1 is reachable** — and `ValidateAllUsed` is NOT the rule that blocks the crash shape: R1 (all-used) runs first, R2 (`ApplyLocal`'s assigned-before-`ldloc`) is what kills P1. The brief's fix would not have fixed it | estate 7,127→7,133 (+6); both corpora IL_DIFFS=0, big md5 `13d2574e…`; 8 shapes crashed, 6 claim (crash class ⊃ claim class); gate 126/0 |
| 015-B7 | `4265cec9a` (landed); decode tip `b5644eff7` | `ColumnarDirectCallPlanner.TryAppendRoot` factored + a void-result guard; door claims kind 9 (9 claimed kinds); the three binding facts (`ExactSourceTypes`, `_overflowCheckingEnabled`, `SiblingCallFacts`) routed line-neutrally through `ColumnarIlEmitter.cs` (20,890→20,890) | **OVERTURN: the overflow flag is PROVABLY FALSE at every `EmitBody` entry** (no initializer, written only inside `EmitExpressionWithOverflowChecking`, all 7 call sites on fresh emitters) — routed anyway. **A void-returning call THROWS out of `CompleteFragment`, it does not decline** | estate 7,121→7,127 (+6); corpus 885/59/60 IL_DIFFS=0; **MUT-C moves 2 LIVE bodies** — first live movement since B5; 6 controls, C3/C5 single-block; repin `head-v1:6bc1f1b6f58f020d` |
| 015-B6 | `b5644eff7` (landed); decode tip `cb03f78dc` | ZERO net C#. NINE owner gates widened to admit the method-body schema; `TryAppendRoot` factored out of the unary-literal and `nameof` owners; the STATEMENT LOOP (kind-24 `:=` declarations + one `return`) with plan-locals and a `PlanLocal` identifier selection tier; `BeginFragment` admits a NEW ROOT on a method-body plan | **OVERTURNS ALL THREE BRIEF MOVES**: `TryEmitFromFacts` is an eleven-arm CASCADE not a dispatcher; a `LocalBuilder` cannot exist at plan time so kind 24 publishes a PLAN-LOCAL; fragments are inert in a sealed v4 payload, so a method body admits MANY roots | estate 7,103→7,121 (+18); big corpus 6,784 rows IL_DIFFS=0; **B6's classes move 0 live bodies** (census: 6 blocked bodies); C10 a measured non-isolation; repin `head-v1:d0a2dfa62779dee5` |
| 015-B5 | `cb03f78dc` (landed); decode tip `b440f294f` | ZERO net C#. The APPEND-MODE EXPRESSION DOOR: `TryAppendReturnValue` + `IsClaimedExpressionKind`/`IsDeclinedExpressionKind`/`ExpressionKindLedger` (34 kinds, total partition); identifier filter widens 1→4 selection kinds (`CurrentField`, `CurrentProperty`, `ByRefParameter` added) | **OVERTURNS THREE BRIEF ITEMS**: the append-mode dispatcher already exists (`TryAppendPlannableValueCore`); `ColumnarConditionalPlanner`'s entries exist but are not spelled `TryAppend*`; the current-instance pair does NOT make the three unrouted facts mandatory — composites do | estate 7,098→7,103 (+5); 6,784 rows IL_DIFFS=0; **12 live corpus bodies** (was 7); the equality ceiling costs `IssueStore::GetAll`; 9 controls; repin `head-v1:be442a48eab08ecf` |
| 015-B4 | `b440f294f` (landed); decode tip `5d36d569e` | Driver widens from one literal family to FOUR classes (literal, bool, parameter, void); `ColumnarBooleanLiteralPlanner.TryAppendLiteral` (v1 ‖ v4); `ColumnarBoundIdentifierPlanner`'s gate admits a method-body plan; `ContainsReturnStatement`'s 13-line body moved out of C# (emitter 20,893→20,890) | **OVERTURN: the `Ldarg_S` hazard does not exist** — `EmitLoadArgument` is not on the parameter-read path, so no ordinal cap is needed. The seventh pre-pass `IsSupportedNullable` is RETURN-TYPE gated, so the parameter class needed an explicit nullable guard the brief never named | estate 7,090→7,098 (+8); corpus 8,408 rows IL_DIFFS=0; mutations 5/3/6/5 probe, 3/0/0/4 live; `P4`=`fe090400 2a` proves long-form both sides; repin `head-v1:2e0c2a5aa72bebf1` |
| 015-B3 | `5d36d569e` (landed); decode tip `d0e0faa3f` | NEW `ColumnarMethodBodyPlanner.nl` (158 lines): `AlwaysReturns`+`TryStatementAlwaysReturns` moved whole out of C#, plus `TryPlanLiteralReturnBody` (the first ordinary-user-body driver); `ColumnarScalarLiteralPlanner.ValidateAppendInputs` admits schema v4; emitter 20,923→20,893 / 19,902→19,874 | **OVERTURN: the row, executor arm and height model for `Ret` all already exist with 18 production consumers** — what was missing is a DRIVER. The mandate conflated the plan-row IR with the N# statement-kind walk | estate 7,082→7,090 (+8); corpus 6,238 rows md5 `2c1b1f11…` on all three passes; coupling mutation moves exactly 3 of 6,238; 8/8 controls bite; repin `head-v1:a66a697f7a3d2a9f` |
| 015-B2 stage 2 | `d0e0faa3f` | `UnboxAny()` = 165 row + admission + executor arm; `EmitArgument` narrowing (ordinals 0..3 → `Ldarg_0..3`, `Ldarga` never narrows); PASS 0e (`Equals`/`GetHashCode`/`<Clone>$`, 90 lines of raw `ILGenerator`) moved to new `ColumnarRecordValueMemberPlanner.nl` (230 lines); emitter 20,976→20,923 | **THE CONTROL WALK OVERTURNED THE DECODE**: a schema-v4 method body never reaches `ApplyInstruction` (the TYPED model is v2/v3 only; v4 runs the HEIGHT model), so three typed-stack arms added on a misdiagnosis were DEAD CODE and were deleted with zero byte change | estate 7,076→7,082 (+6); 165 of 5,803 rows changed, ALL shorter, long-form `ldarg` 449→3; 249 record rows byte-identical; without the narrowing 55 record rows diverge; gate run twice |
| 015-B2 stage 1 | `b99b7dc6f` | N#-only: `Ldarg_0..3` into `IsSupportedValueOpCodeMemberName` (33→37) and `Unbox_Any` into `IsSupportedObjectModelOpCodeMemberName` (33→34); allowlist 108→113 names, one head, one consumer, no second copy. ZERO C# touched | The modeled-`OpCodes` allowlist lives in ONE file with ONE consumer (the three-family split is a linter-guard artefact). `Ldarg_S` is a TWO-half widening (name AND a `System.Byte` emit operand `IsSupportedEmitOperand` refuses), so ordinals ≥4 stay long-form deliberately | estate 7,073→7,076 (+3); native `reflection-emit-bootstrap` 2→5; corpus 5,803 rows, md5 `f1e1d702…` on all three passes; ownership audit 18/18 with NO repin (predicted first) |
| 015-B1 | `9bd9aa222` | NEW `ColumnarAsyncEntryPointPlanner.nl` (98 lines) owning `__NSharpEntryPoint`'s signature rule and body; `Pop()` = 38 row (method-body-only, explicit −1 delta); emitter 20,984→20,976 (−8) | **OVERTURN: the IR does NOT bind locals as hoisted fields** — `PlanLocalOperand` exists at every layer with five production owners, including the iterator planner itself. PASS 0e was attempted FIRST and abandoned: `Emit(OpCode, short)` does not narrow `Ldarg`, and the fix is repack-gated | estate 7,068→7,073 (+5); corpus 112 assemblies / 4,046 rows IL_DIFFS=0; both `__NSharpEntryPoint` bodies byte-identical; 5 controls; repin `head-v1:fd53ebb53ffa009c` |

**Durable findings (`015-B`).** The door/cascade model itself is in §3.1; these are the rest.

- **A PARENTHESIS COSTS NO ROW, and that is the whole kind-7 claim**: `(x)`, `((x))` and `(((7)))` plan the
  identical rows at identical indices with no fragment of their own, which is what makes one recursion
  byte-identical against BOTH host routes — `case 7` and the owner that claims the outer node (B16).
- **The kind-7 arm WIDENS NOTHING; it inherits the child's claim class exactly.** `(!flag)` stays the
  host's (the kind-11 arm claims only a unary over a LITERAL), `(null)` reaches the kind-5 refusal and
  `return (null)` does not compile on either CLI, `(new T())` stays declined. Predicting 25 probe movers
  and measuring 24 is the door being right and the prediction being wrong (B16).
- **Kind 55 is the cascade's FIFTH and ONLY UNCONDITIONAL arm** (`nsharpOwned = true` before `TryEmit`, no
  `ClaimsRoot`, no fall-through), so the host already declines the whole FUNCTION for an unplannable
  `typeof` root and a door decline can only narrow the BODY — the opposite risk profile from the eighth
  arm, and the reason kind 55 was separable while `o.Inner.V` is not (B16).
- **The `TryAppendRoot` factoring runs in BOTH directions.** `ColumnarTypeOfPlanner.Plan` carried a
  `try`/`catch`, so its factored sequence carries one — where B15's owner, whose `Plan` had none, got none.
  The rule is "the sequence `Plan` runs, no more and no less" (B16).
- **A guard the host does not write can still be load-bearing.** Deleting the kind-7 child-count guard is
  not an equivalent mutant: `Child(node, 0)` on a childless node feeds the arm back to itself, giving
  unbounded `TryAppendValue` recursion and a TEST-HOST STACK OVERFLOW, isolated to one block (B16).
- **Byte identity cannot tell a claim from a decline**: `return typeof(int)` on an `object`-returning
  function has rows IDENTICAL to the claimed `Type`-returning twin and is still the host's, because the
  claim rule is type EQUALITY. Only the marker separates them. A pin census over source text has the same
  blind spot: B16's found SEVEN parenthesis pins and the `claimed == N` COUNT assertion was the EIGHTH (B16).
- **A textual census reads TEXT while the door dispatches on NODE KIND**, at scale: 24 corpus return values
  start with `(` and exactly TWO are kind-7 ROOTS — the rest are casts, tuples and parenthesised
  sub-expressions under a binary root. Both were named before the run and both moved (B16).

- NINE owner `ValidateAppendInputs`/inline gates THROW `InvalidOperationException` on a method-body plan
  instead of declining — a HARD CRASH, so they had to be widened together (B5, B6).
- `ColumnarBooleanLiteralPlanner` is a schema-v1 producer: v1's `AppendInstruction` throws on a second row
  and admits only `LdcI4_0`/`LdcI4_1`, so there is no gate to relax and an additional append entry is
  required (B4).
- The direct-call owner types arguments in a FRESH scratch plan with an EMPTY local pool, so
  `n := f(3); return g(n)` crashed the compiler with `Build failed: The opcode does not use this
  plan-local entry.` — the type-discovery scratch is a distinct execution context from the plan (B7).
- **There are FOUR type-discovery scratch sites, not three** (the brief's census missed
  `ColumnarRangeIndexPlanner:353`), and only S1 is reachable from a claimed body; tagged-CLI reachability
  reached S1 (B8), S2 (B10) and S3 (B14), with S4 unreached as of B15 (B8, B15).
- `ColumnarNodeTable.Text` is a bare `source.Substring(...)`: a literal node with no span THROWS
  `ArgumentOutOfRangeException` out of the compiler. The host guards with `ValueStart < 0` and any new
  predicate reading operand text must too (B11).
- `ByteArrayPool.Shared.Rent` (an alias chain) sets `legacyWholeSubtreePlanning` and rolls back — a
  documented, deliberate yield to the legacy composed-expression owner (B7).
- `checked(-a)` over a parameter is refused BY CONSTRUCTION, not by a guard: the host's `case 11` overflow
  negation DECLARES A LOCAL, and the door's kind-11 arm claims only a unary over a LITERAL operand. The
  one place `checked` changes a unary lowering is the one place the door cannot go (B13).
- `TryEmitIntLiteralAsType`'s POSITIVE arm (byte/sbyte/short/ushort/uint/long/ulong) and the door's
  claimable return type (`int` only, for an unsuffixed literal) are DISJOINT — re-derived in bytes with
  five probes rather than inherited from B5's prose (B12).
- The negative-literal range needs no return type threaded in: the door types `-<unsuffixed int literal>`
  as `int` and nothing else, so a fixed `int.MaxValue` cap is a provable superset for every target; the one
  value the range half buys is `-2147483648` (B11).
- `MethodBodyStackDelta`'s `Ldtoken`/`TypeOperand` arm already returns 1, and `AppendLabelInstruction`
  admits `Br`/`Brfalse`/`Brtrue` in ANY schema (only `Leave` is method-body-gated) — check schema legality
  before assuming a row shape needs work (B12, B15).
- `:611`'s delegate-invoke ARGUMENT was a LIVE type-side/append-side inconsistency:
  `TryGetArgumentTypes` admits a primitive binary its APPEND side refused. `ColumnarDirectCallPlanner`'s
  `:1040`/`:1208` receiver sites are PINNED to `:854`'s rule and may only move together with it (B13).
- `arr[^(i + 1)]` and `s[(i + 1)..]` did not compile AT ALL at `6252626c7` — the legacy host cannot emit a
  composite inside a `^` operand or a range endpoint either, so two of five sites are a CAPABILITY GAIN
  verified by EXECUTION, with no tip bytes to compare (B10).
- The port of `TypesEquivalent` has a partial N# sibling, `ExactTypeShapeMatches`, that is NOT the same
  function and must not be merged; the port was blocked on `a.Module` and was routed reflectively rather
  than weakened, and the `AssemblyQualifiedName` shortcut was REJECTED IN WRITING as a silently-diverging
  subset (B10).
- **What the arc leaves open**: the composed instance-member receiver (`o.Inner.V`), which moves the
  cascade's eighth arm and carries the `nsharpOwned` hazard, so its TYPE and APPEND sides must land in one
  slice; kind 7 (`Parenthesized`) with `IsHostAdoptedReturnShape` as its one hazard; kind 55 (`typeof`) as
  the smallest remaining cascade arm; and the two pinned receiver surfaces at `:1040`/`:1208` (B13–B15).

### 4.2 Task 021 — the final compiler ownership audit (audit complete at `6fcb41f64`; box deliberately UNCHECKED)

Outcome: twelve slices, every surviving non-N# file classified with its owner named and its decision census
measured. `src/NSharpLang.Compiler` fell 65,454 → 27,838 epoch lines (−57%), 11 files removed whole
(37,616 lines), 0 of 381 ratchet rows above ceiling, 0 non-N# files added. Slices 7 and 8 were accepted at
`2c525c7bb` and `a9d9ed504`; the rest are recorded against their measured tip. The box stays UNCHECKED
because the closing contract's `mechanical` conjunct fails for `ColumnarIlEmitter.cs` (144 sentences,
21,519 lines) — see §3.8.

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| Complete MultiFileCompiler | `51fded82`, `a32bfdb9`, `2813fd92`, `7a3579e5` | Entire 663-line C# owner and ten-case C# recovery file deleted; complete N# owner, canonical assertions and seven direct lookups | Private thread state and alias preserve metadata; explicit finally preserves override-copy failure; CodeIntelligence project loading is mechanical | Fresh 625s gate 511/7,985/54 native/36 IDE/12 throughput/68 IL; installed self-host7,985, native194/76; real unsaved IDE verified; proof (`2026-09-08-complete-multifile-compiler-ownership.md`) |
| 021 slice 12 (closing slice) | `6fcb41f64` (landed) | `SystemsAnalyzer.cs` 1,160 → 1,156: `MutableFunctionSummary::get_Line`/`get_Column` + both ctor params/assignments deleted (write-only, never read); no new C#. `tests/scripts/test-all.sh` gains `--exclude='.claude/'` on the existing rsync/tar lines without growing the file. 8 docs corrected; `memory/architecture.md` placeholder replaced with the 11-row allowlist. | The box stays UNCHECKED: the contract is a conjunction of four (pre-existing, non-growing, mechanical, reviewed-against-an-N#-owner) and `ColumnarIlEmitter.cs` FAILS "mechanical" — 144 user-facing sentences, 72 decline sites reaching users as `NL103 Declined at <site>`, the identical class 021/2 already ruled product decisions. Naming a future owner ≠ being mechanical today. | `NSharpLang.Compiler` 65,454 → 27,838 epoch lines (−57%), 11 files removed / 37,616 lines; 0 of 381 rows above ceiling; 0 non-N# files added; gate `ALL TESTS PASSED` 25m42s, 127 steps, unit 596/0, estate 7030/0, VS Code 3b PASSED |
| 021 slice 11 | tip `aded3dd58` (not committed) | `PlaygroundRunner.cs` 966 → 939 (`+78/−105`, one C# file, no new type): the `PG201`–`PG237` vocabulary (37 codes + 37 sentences, 74 literal sites), 3 budgets, entry-point rule, division rule, 1e-7 equality tolerance, escape decoder, union case name matching/splitting, rendering words → new `src/NSharpLang.Compiler.BootstrapServices/PlaygroundRunFacts.nl` (442 lines, 66 `static func`s) + `PlaygroundModels.nl` 55 → 60. | The playground is a SECOND implementation of N# semantics and **7 of 14 comparable programs answer differently from `nlc run`** (int and double div-by-zero, 0.1+0.2==0.3, record and union `print`, `"n="+1`, shorthand union binding) — so "route to the canonical path" was NOT available; Group A execution mechanism is classified `(b)`, Groups B/C moved. | runner literals 81/131/117 → 13/13/12; 74 `PlaygroundRunFacts.` call sites; contracts 268 lines / 18 blocks / 143 asserts; estate 7,012 → 7,030; mutation matrix 12/12 distinct blocks; seam sha256 byte-identical 249 lines; gate 23m15s `VSCODE_TESTS=skip` |
| 021 slice 9b | tip `3e90666ef` (not committed) | `LanguageServer/Services/TypeResolver.cs` 526 → 373 lines / 459 → 326 non-blank (`+73/−226`, one C# file, no new type): 20 decisions (seed universe, 12-entry short-name roster, namespace probe prefixes+order, `?`/array/generic name rules, completion display name, offerability guards, prefix-match case rules, the 200 cap, namespace ranking + ordinal tie-breaks, well-known namespace seeds, import-prefix split) → NEW `EditorTypeCatalogFacts.nl` (483 lines, 25 `static func`s) + `EditorTypeCatalogFacts.tests.nl` (507 lines, 34 blocks). 4 dead items deleted: `GetImportNamespace` ×2 (26 lines, absent from the whole IL census), `ImportableTypeInfo.IsStatic`, a stale `<summary>` at `:401–403`, and the never-passed `maxResults = 200` parameter. | THE EDITOR AND THE ANALYZER SEE TWO DIFFERENT TYPE UNIVERSES: the LSP's `_loadedAssemblies` is THREE assemblies (`typeof(object)` and `typeof(List<>)` are both `System.Private.CoreLib` — slice 9's "four assemblies" is wrong and the `// System.Collections` comment is wrong), vs the analyzer's 27 `CommonAssemblyNames()` + project references. So completion cannot offer a type from a user's package and hover cannot name one; unifying is the AOT type-model task, NOT a fifth seed name. | literals 52/76/59 → 5/5/5 (all logging templates); estate 6,978 → 7,012; mutation matrix 15/15 bite, 1 non-mover proved unobservable; seam 1,812 lines BYTE-IDENTICAL `sha256 47648c56…`; gate VS Code-enabled 25m37s, 127 steps, unit 596/0 |
| 021 slice 9 (Stage A; 9b/AOT task split out) | tip `a9d9ed504` (not committed, 8 paths) | `Analyzer.cs` 2,960 → 2,798 (non-blank 2,748 → 2,605): 21 of 24 MLC-quarantine decisions (NuGet cache root, 27-name assembly table, ASP.NET set + trigger, shared-framework climb, TFM ladder, package layout, `libraries` key split, project spellings, SemVer precedence, same-load predicates) → NEW `AnalyzerMetadataLoadPolicy.nl` (688 lines, 42 static funcs) + `.tests.nl` (443 lines, 54 blocks / 141 asserts). `NuGetVersionComparer` (86) + `NuGetVersionOrder` (7) DELETED WHOLE. `tests/AnalyzerMetadataLoadContextTests.cs` 189 → 159, assertion markers 22 → 15 (9 of 11 xUnit cases migrated). | THE AOT LEG IS MEASURED SHUT: `MetadataReader` is unspellable from the estate (`typeof` declines at `emit.local.initializer`; as an annotation → `NL201 Type 'MetadataReader' not found`; `System.Reflection.PortableExecutable` → `NL704` without a `nuget:` line, and WITH one `new PEReader` still declines). Behind that, 99 of 396 production `.nl` files name a reflection object type — replacing MLC is a whole external-TYPE-MODEL swap across a quarter of the estate: a TASK, not a slice. | quarantine 27 extents/646 lines → 25/492 (21.8% → 17.6%); literals 81 sites/67 distinct → 4/3; 36 call sites over 33 entry points; estate 6,924 → 6,978; unit 605 → 596; mutation matrix 14/14 bite, NO non-movers; differential IDENTICAL on 58 projects + 8-project corpus; gate run 3 = 126 steps green |
| 021 slice 8 | ACCEPTED at `a9d9ed504` (tip measured `2c525c7bb`) | `src/NSharpLang.Build.Tasks/EmitIlAssembly.cs` 341 → 303 lines / 293 → 262 non-blank (`+92/−130`, zero-headroom row): 14 of 17 decisions (DEBUG define rule, `$(DefineConstants)` fold, diagnostic id, MSBuild end column, reference dedupe, `System.Private.CoreLib` name, the corelib→contract TypeRef rewrite + owner precedence, empty-owner-map verbatim, sync preconditions, self-output exclusion, AssemblyRef reuse, corelib-ref drop, version precedence, success sentence) → NEW `SdkEmitTaskKernels.nl` (224 lines, 15 static funcs + `ReferenceTypeOwners`) + `.tests.nl` (237 lines, 18 blocks / 82 asserts), plus `CompilerError.nl` `+6` (`MsBuildEndColumn`). | THE CECIL REWRITE IS THE WHOLE OF N#→C# CONSUMABILITY, executed not reasoned: the un-rewritten implementation dll gives `csc` **`error CS0012: The type 'Object' is defined in an assembly that is not referenced … System.Private.CoreLib`**; the rewritten ref assembly builds clean. `System.Private.CoreLib` is the one runtime assembly with no reference-pack counterpart, which is why it is the one name the scope test checks. | `\w+Kernels\.` sites 0 → 16 over 13 entry points; literals 11 sites/7 distinct → 3 (all XML-doc prose, no literal-bearing code line); estate 6,905 → 6,924; A/B over 46 projects: identical outcomes, ALL 75 normalized IL digests identical; mutation matrix 16/16, zero non-movers; gate 126 steps, 22m20s |
| 021 slice 7 | ACCEPTED at `2c525c7bb` (tip measured `80a6e3027`) | `Cli/Daemon/DaemonProtocol.cs` 116 → 100 / 95 → 84 on a ZERO-headroom row: `DaemonStatus` DELETED (5 names + the `"30m"` default, zero production consumers), the 3 spellings of `"2.0"` → `GetJsonRpcVersion()`, the 5 status member names → `GetStatusPidField()`…`GetStatusIdleTimeoutField()`, all in `DaemonProtocolKernels.nl` 327 → 357 (44 → 50 entry points). `tests/DaemonCommandTests.cs` 764 → 741. `QueryCommand.cs:108` ordering and `Program.cs:581/584/633` diff labels CLASSIFIED (b) and PINNED through the SHIPPED BINARY, not moved. | A wire name a SPECIFICATION fixes is an ecosystem fact; a wire name N# invents is a product decision — 11 JSON-RPC 2.0 members stay, 5 status keys move. The binding reason is NOT "until N# emits JSON attributes": a C# attribute argument must be a compile-time constant, so an attribute name is the one residue that can never be *defined from* an N# owner. A (b) item may not retire UNPINNED. | pin census 2 of 44 → 46 of 50; error codes `-32700/-32600/-32601/-32602/-32603` had ZERO assertions in ANY language before this slice; estate 6,889 → 6,905; cli-command-contracts 77 → 83 blocks; unit 606 → 605 (one vacuous test deleted); seam 104 lines byte-identical `sha256 38af308b…`; matrix 16 perturbations / 15 movers; gate 126 steps, 22m18s |
| 021 slice 6 | `80a6e3027` (landed); tip measured `b2f2356bf`, 19 paths | `Program.Testing.cs` 617/539 → 617/538 (literal-bearing lines 29 → 2): all 12 residues moved — outcome vocabulary, `F3` duration, verbose `F0`+`InvariantCulture`, verbose classification, lifecycle names+order, `xunit.runner` identity, `GetTestFullName` join, display-name preference, `"Debug"` config, bare `return 1`s, output-mode ordinals, failure-message join → `TestCommandKernels.nl` 648 → 790. Take-together LINE FOR LINE: `Program.Backends.cs` 366/328, `LintCommand.cs` 199/181, `WatchCommand.cs` 155/127. `BuildCommandKernels.tests.nl` NEW (it had NO estate contract at all). `Program.cs` 786/682 held exactly (4 call sites reordered by the signature change). | THE COMPILER IS A STRONGER GUARANTEE THAN A CONTRACT: mutating `CultureInfo.InvariantCulture` → `CurrentCulture` DOES NOT COMPILE (`NL103` at `TestCommandKernels.nl:647:16`, `emit.call.instance-member-unmodeled`) because `ColumnarExternalBindingPlans.nl:313` models exactly ONE `CultureInfo` static member. The latent comma-decimal `duration` bug is not merely fixed — on the columnar path it is UNWRITABLE. | estate 6,861 → 6,889 (+28 = 17+4+4+3); `TestCommandKernels` sites 41/33 → 77/49; the 3 outcome words had ZERO pins anywhere before this slice; both seams byte-identical (`nlc test` 130 lines `sha256 973db094…`, `nlc lint`/`build` 193); matrix 12 perturbations, 2 first-pass non-movers both root-caused; gate 126 steps, 22m16s |
| 021 slice 5b | `b2f2356bf` (landed); 22 paths | Six in-scope LSP files 3,298 → 2,803 (−495 lines, NOT ONE LINE ADDED ANYWHERE): `SemanticTokensHandler.cs` 1,021 → 842, `CallHierarchyHandler.cs` 768 → 734, `TypeResolver.cs` 536 → 526, `EditorUtilities.cs` 299 → 27. Owners: `ParserTokenFacts.IsOperator` (36 ops, delegating to `IsAssignmentOperator`), `AnalyzerTypeReferenceFacts.IsBuiltInTypeName`/`BuiltInClrTypeName` (18, DEFINED FROM `BuiltInSimpleType`), `LinterInterpolationScan.HoleSpans`, `AnalyzerVariableDeclaration.IsErrorCaptureForm`, `CodeIntelligenceTextUtilities.IsEditorPositionInsideStringLiteral`, `DeclarationFacts.EstimateDeclarationEndLine` (+ a new `ExpressionBody` arm). `ColumnarIlEmitter.cs` rerouted LINE FOR LINE at 21,519. | THREE OF SLICE 5's OWN CENSUS CLAIMS OVERTURNED: (a) the `"err"` convention DID have an N# owner (`AnalyzerVariableDeclaration.nl:475`, `== 2`) — the editor's `>= 2` was a REAL DRIFT painting `catchResult` on an ordinary 3-name deconstruction; (b) there are FOUR primitive-name answers, and analyzer's 16 ∪ columnar's 17 = the editor's 18 EXACTLY; (c) a THIRD copy of the interpolation scan already ships in `ColumnarParserRecovery:7547–7700`. | comparator 108 rows before/after, EXACTLY ONE ROW MOVES (`variable\|catchResult 'err'` → `variable 'err'`); matrix 7 mutations, each moving only its own surface; IL census 25 assemblies / 86,830 bodies / 2,434 stale-skipped; estate 6,821 → 6,861; gate VS Code-enabled 25m16s, 127 steps, VS Code `36 passing (41s)` |
| 021 slice 5 (cut 1 of the LSP six) | `d04d2d932` (landed); 7 paths | Four rerouted `.cs` 2,317 → 2,231 (−86 lines, −79 non-blank, NOT ONE LINE ADDED): `SemanticTokensHandler.cs` 1,045 → 1,021 (77-entry `KeywordTokenTypes` deleted → `Lexer.IsReservedKeyword`), `GoToImplementationHandler.cs` 285 → 272 and `TypeHierarchyHandler.cs` 414 → 402 (the 9-line `TypeReferenceMatchesName`, duplicated verbatim in both, deleted → `CodeIntelligenceDisplayText.InterfaceNameMatches` at 7 call sites), `TypeResolver.cs` 573 → 536 (dead `FormatTypeName` deleted). Writes NO N# — both owners already shipped. | THE KEYWORD DRIFT WAS A REAL EDITOR BUG: the lexer answers 85, the editor's hand-copy 77; the 9 missing (`alloc allow must newtype private public scoped stackalloc unsafe`) fell through to the TextMate guess, and the 1 extra (`Test`) is UNREACHABLE — the lexer has no arm producing `TokenType.Test`. So the reroute is strictly additive. `OWN004` fires on a SHRINK too: the ceiling is an EXACT match. | comparator 84 → 87 rows, exactly the 3 predicted keyword spans; matrix M1 moves 30 rows / M2 moves 12, each only its own surface; IL census `CodeIntelligenceDisplayText` 14 → 23 distinct external callers, `Lexer` 11 → 12; unit 606/0, estate 6,821/0; gate VS Code-enabled 33m24s, 127 steps, `36 passing` |
| 021 slice 4 | `ce5b7e939` (landed); 8 paths | `src/NSharpLang.Compiler/AstNodeFinder.cs` DELETED WHOLE (15 lines / 13 non-blank, one member + a dead synthesised ctor); both LSP consumers (`CompletionHandler.cs:198`, `HoverHandler.cs:67`) route directly to `AstNodeFinderCore.FindExpressionAtPosition(…) as Expression` LINE FOR LINE (both files unchanged at 700/611 and 307/264, fingerprint-only rows). `AstNodeFinderCore.nl` 376 → 389 (13-line ownership header). `src/NSharpLang.Compiler` 11 files / 27,981 → 10 / 27,966. | THE HOVER SITE IS PINNED BY NONE OF THE 133 `LanguageServerTests`: M1 makes the finder answer `null` ALWAYS and not one hover body notices, because `TryResolveExpression` handles only `IdentifierExpression` and the word-based fallback at `:87` produces byte-identical hovers. M2 (a one-column boundary shift) fails ZERO tests. `as Expression` is a LATENT GUARD — total over today's AST, kept because the owner returns `object?`. | IL census `AstNodeFinder` 6 sites / 2 callers → 0 / 0, TypeDef gone; `AstNodeFinderCore` 4 distinct external callers (both LSP handlers, forwarder gone); seam 13 = 13 byte-identical (1,596 bytes each), M1 moves 3 rows / M2 moves 1; estate 6,821/0; unit 606/0; gate VS Code-enabled 26m00s, 127 steps, `36 passing` |
| 021 slice 3 | `82f70d052` (landed); 8 paths | `SystemsAnalyzer.cs`'s three ordering sites (`:86` file walk `OrdinalIgnoreCase`, `:103` trusted sites file/line/column, `:244` calls `Distinct(Ordinal)+OrderBy(Ordinal)`) → NEW `SystemsReportOrder.nl` (251 lines) + `.tests.nl` (295 lines, 24 blocks). A FOURTH order came with them: `OrderedFindings`, already N# inside `SystemsFindingSink`, moved so the family has ONE owner of row position — `SystemsFindingSink.nl` 305 → 233. `SystemsAnalyzer.cs` holds 1,160/1,065 LINE FOR LINE (fingerprint-only row); its SORT census 3 → 0 and all four slice-1 instruments read 0. | TWO OF THE THREE ORDERS WERE UNPINNED BY ANYTHING: the repo's max `trustedSites` anywhere is ONE (a one-row list has no order), and all 80 pinned `calls=[…]` values are 54 empty + 26 single-element + ZERO with two or more. Also `:86` is not "file order" but ROOT ORDER OF A DFS — the walk is re-entrant (`MergeDeclaredCalleeSummaries:456`) so a callee row precedes its caller. | estate 6,797 → 6,821; census 58 → 63 blocks / 1,960 → 2,090 lines; matrix 7 mutations all failing by name (M5 alone fails 7 blocks, six of them policy contracts depending on stability); comparator 12 = 12, 77,534 bytes byte-identical, M2 moves 3 of 12; gate run 2 `ALL TESTS PASSED` 24m06s, 126 steps |
| 021 slice 2 | `fec3c43da` (landed); 8 paths | `Columnar/ColumnarProgramInputBuilder.cs` 1,062 → 1,051 / 991 → 981 (`+69/−80`, the ONLY C# touched, zero new C#): 6 raw `TokenType` ordinal comparisons (4 decisions) → NEW `ColumnarTokenKindFacts.nl` (70 lines); 49 site ids + 49 sentences + 6 scan-stage names → `ColumnarDeclineReasons.nl` 170 → 290 (`ColumnarParseDecline` + 48 static properties + `DeclarationScan(code)`); 3 modifier bits → `ColumnarParserKernels.nl` (+24), and 3 that ALREADY had N# owners now simply call them. The private `Decline` helpers now take a `ColumnarParseDecline`, not `(string, string)`. | THE C# ORDINALS WERE A **THIRD** COPY IN A THIRD LANGUAGE: `git grep -n 'enum TokenType' --include='*.cs'` matches ZERO files and no `Token*.cs` exists — the kernel comments still citing "see Token.cs" are stale. The two real tables are `Token.nl:5`'s enum and the columnar lexer's hand-written `KeywordKind` ordinals. `131072` is `1 << 17`, one bit past `Modifiers.Override`, and is NOT a member of the `Modifiers` enum at all. | builder residue: SENTENCE 53 → 0, `"parse.*"` 49 → 0, raw `ck[]==int` 6 → 0, modifier-bit tests 5 → 0, `NSharpModifier*` constants 2 → 0; estate 6,778 → 6,797 (+19 blocks); comparator 54 pairs each side, MISSING `[]` EXTRA `[]`; matrix 5/5 fail by name; gate run 2 green 1,342s, 126 steps |
| 021 slice 1 (opening inventory) | `9ed10a390` (landed); 4 paths | `Columnar/ColumnarCompiler.cs` DELETED WHOLE (39 lines, 0 external / 0 self sites in 90 assemblies / 188,291 method bodies — its only consumers were five already-deleted C# test files). `MultiFileCompiler.cs` 665 → 663: `SharedAnalyzer` and `ProjectRoot` getters deleted (0 external, 0 self, shadowed internally by `_sharedAnalyzer`/`_projectRoot`). `src/NSharpLang.Compiler` 12 files / 28,033 → 11 / 27,992. | THE INHERITED AOT PREMISE IS OVERTURNED: **`DogfoodKernelLoader` DOES NOT EXIST** — retired at `3c963eb5d` ("Static bind columnar kernels and retire dogfood loader"), which is an ancestor of this tip; `git grep DogfoodKernelLoader HEAD` matches only this STATUS. The real AOT blocker is Reflection.Emit in `ColumnarIlEmitter.cs` (1,190 `OpCodes.` sites, 177 `TypeBuilder`) → a `MetadataBuilder` metadata writer, plus `Analyzer.cs`'s MLC. | census 90 assemblies / 188,291 bodies / 0 undecodable / 551 stale-skipped; product-decision census: `SystemsAnalyzer.cs` 0 sentences+0 codes but 3 SORT, `ColumnarProgramInputBuilder.cs` 53 sentences, `ColumnarIlEmitter.cs` 146; N# types NAMED: Analyzer 218, SystemsAnalyzer 128, ColumnarIlEmitter 99; estate 6,778/0, unit 606/0; gate green 1,346s, 126 steps |

**Durable findings (021).** The terminal verdict, the AOT blockers and the two-type-universe finding are in
§3.8.

- The `mechanical` claim rule is a MEASUREMENT, not a word: every survivor was swept for `NL\d{3}`
  literals, user-facing SENTENCES (≥ 20 chars, containing a space and a lowercase word, excluding dotted
  site-ids/paths/URLs), ordering sites and non-zero exit returns, then cross-referenced for how many
  N#-declared types it NAMES. `SystemsAnalyzer.cs` carries ZERO sentences and ZERO codes while naming 128
  N# types — *"a 1,160-line walk that names 128 N# types and writes zero sentences is not an owner"*
  (slice 1).
- MOVED, the decision half: 49 site ids + 49 sentences + 6 scan-stage names + 6 token ordinals + 6 modifier
  bits out of `ColumnarProgramInputBuilder.cs`; three ordering sites out of `SystemsAnalyzer.cs`; 13
  re-implemented decisions out of six LSP files (−495 lines with NOT ONE LINE ADDED); 12 residues out of
  `Program.Testing.cs`; the 5 daemon status keys and 3 `"2.0"` spellings; 14 of 17 decisions out of
  `EmitIlAssembly.cs`; 21 of 24 out of the MLC quarantine; 20 out of `TypeResolver.cs`; Groups B and C out
  of `PlaygroundRunner.cs` (slices 2, 3, 5, 5b, 6, 7, 8, 9, 9b, 11).
- MECHANICAL, each with a stated proof rather than a wave: MSBuild `Task` plumbing and Mono.Cecil API
  mechanics (the ecosystem contract fixes every spelling); JSON-RPC 2.0's eleven member names (the
  specification's §4/§5/§5.1 fixes them); xUnit's `TraitAttribute` arity; the MLC's 22 remaining extents
  (API mechanics, `AssemblyName.ReferenceMatchesDefinition`, filesystem probes performing paths the owner
  computes, host facts); and the reflection MECHANICS in `TypeResolver.cs` — caches are state not policy,
  and `ignoreCase: false` is a correctness property of the READ, not a curation choice.
- The honest verdict on the redrawn MLC quarantine is 22 mechanical, 3 NAMED-BLOCKED — not "zero decisions
  left". Three orchestration decisions survive in C# control flow and carry no literal, which is why the
  census cannot see them: non-NuGet dependencies load BEFORE NuGet ones, a TEST dependency contributes its
  package NAME where a normal one contributes a PATH, and `LoadReferencedAssembly`'s four-stage probe
  sequence (slice 9).
- A LATENT GUARD is kept and the REASON recorded rather than the observation: `as Expression` is total over
  today's AST but the owner returns `object?`; the `isNested` clause is unobservable because all 118 nested
  types in the editor's universe report `IsPublic == false`, but is load-bearing the moment a `Type`
  arrives from elsewhere. Conversely `IsTruthy` was proved unobservable and deliberately NOT moved —
  moving a decision nothing can observe would have been ceremony (slices 4, 9b, 11).
- The N# owner-of-record for one question must be ONE owner: slice 3 moved a FOURTH order
  (`OrderedFindings`, already N# inside `SystemsFindingSink`) purely so the family would not have two
  owners of "how a report row is positioned"; slice 5b routed `ColumnarIlEmitter.cs` LINE FOR LINE at its
  ceiling so the analyzer, the backend and the editor all name one `"err"` owner.
- THREE of slice 5's own census claims were OVERTURNED by 5b: the `"err"` convention DID have an N# owner
  (`AnalyzerVariableDeclaration.nl:475`, `== 2`) and the editor's `>= 2` was a REAL DRIFT painting
  `catchResult` on an ordinary 3-name deconstruction; there are FOUR primitive-name answers and analyzer's
  16 ∪ columnar's 17 = the editor's 18 EXACTLY; and a THIRD copy of the interpolation scan already ships in
  `ColumnarParserRecovery:7547–7700`.
- THE KEYWORD DRIFT WAS A REAL EDITOR BUG: the lexer answers 85 keywords, the editor's hand-copy 77; the 9
  missing (`alloc allow must newtype private public scoped stackalloc unsafe`) fell through to the TextMate
  guess and the 1 extra (`Test`) is UNREACHABLE, so the reroute is strictly additive (slice 5).
- THE CECIL REWRITE IS THE WHOLE OF N#→C# CONSUMABILITY, executed not reasoned: the un-rewritten
  implementation dll gives `csc` `error CS0012: The type 'Object' is defined in an assembly that is not
  referenced … System.Private.CoreLib`; the rewritten ref assembly builds clean. `System.Private.CoreLib`
  is the one runtime assembly with no reference-pack counterpart, which is why it is the one name the scope
  test checks (slice 8).
- THE COMPILER IS A STRONGER GUARANTEE THAN A CONTRACT: mutating `CultureInfo.InvariantCulture` →
  `CurrentCulture` DOES NOT COMPILE (`NL103` at `TestCommandKernels.nl:647:16`,
  `emit.call.instance-member-unmodeled`) because `ColumnarExternalBindingPlans.nl:313` models exactly ONE
  `CultureInfo` static member — the latent comma-decimal `duration` bug is not merely fixed, it is
  UNWRITABLE (slice 6).
- The C# `TokenType` ordinals were a THIRD copy in a THIRD language: `enum TokenType` matches ZERO `.cs`
  files and no `Token*.cs` exists, so the kernel comments citing "see Token.cs" are stale. The two real
  tables are `Token.nl:5`'s enum and the columnar lexer's hand-written `KeywordKind` ordinals, and `131072`
  (`1 << 17`, one past `Modifiers.Override`) is NOT a member of the `Modifiers` enum at all (slice 2).
- Some things had NEVER been pinned by anything before their slice: the three `nlc test` outcome words that
  decide the command's exit code; the five JSON-RPC error codes `-32700/-32600/-32601/-32602/-32603`; two
  of `SystemsAnalyzer.cs`'s three ordering sites (the repo's max `trustedSites` is ONE and all 80 pinned
  `calls=[…]` values are 54 empty + 26 single-element + ZERO with two or more); `BuildCommandKernels`,
  which had no estate contract at all (slices 3, 6, 7).
- Two shipped playground defects were filed as chips rather than absorbed: `04-unions-patterns`, a shipped
  tutorial example carrying a declared `ExpectedOutput`, DOES NOT RUN (`PatternMatches` at `:659–666`
  declares a binding only when `property.BindingName` is non-null, so the shorthand form binds nothing);
  `08-async-interop` fails `PG207` and is still offered behind a Run button. The playground's diagnostic
  space is 40 `PG` codes across two files and `git grep` finds not one documented (slice 11).
- Every slice re-verified its predecessor's census by DECODE rather than inheriting it, and that overturned
  findings repeatedly: slice 2 found six ordinal sites where slice 1 named two; 5b overturned three of
  slice 5's claims; 9 overturned three of five claimed consumers and corrected a `[Fact]` count; 9b found
  slice 9's 190/208 line split irreproducible; 12 falsified slice 1's "textbook glue" classification of
  `PlaygroundCompiler.cs` by measuring 24 sentences in it.

### 4.3 Task 020 — the C# test estate close-out (complete at `530bfbc85`, 45 slices; box CHECKED)

Outcome: `tests/*.cs` went from the ratchet's E0 epoch of 74 files / 68,217 lines / 12,111 assertion
markers to 24 / 20,277 / 2,800 (−50 files, −70% lines, −77% markers); 50 files were deleted whole
(42,216 lines) and 5,724 lines shrunk out of the 24 survivors. The C# unit suite fell 3,193 → 606 tests;
the compiler-service `.tests.nl` estate rose 5,075 → 6,778 cases from 6,756 `test` declarations across 268
files; `tests/native/*` went 29 → 46 projects. Both closing conditions held at slice 45: bucket (a) = 0
and the runner surface is N#-owned. The arc opened at `dc2c4ae20` (slice 1) and slice 2 committed at
`493a82eab`; most later slices are recorded against their tip.

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| 020 slice 45 | `530bfbc85` (landed) | 28 bucket-(a) bodies deleted + 1 de-tautologised: `tests/CliParityAuditTests.cs` 1822→1194 (73→49 tests, −90 `Assert.`), `tests/IlSdkToolchainTests.cs` 334→282, `tests/ErrorRecoveryPipelineTests.cs` 478→455, `tests/AstChildrenTests.cs` DELETED WHOLE (147 lines/1 test + its 90-line reflective constructor kit) → 5 new estate `.tests.nl` (`AstChildrenCore`, `ProjectReferenceResolver`, `NSharpInstallRoot`, `UnifiedDiff`, `PackCommandKernels`), extended `Linter`/`ColumnarParserRecovery`, and `tests/native/cli-command-contracts` 51→77 blocks | Census sharpened: an owned type must REACH an assertion, and a local mutated in a scope inherits the owned types named in every enclosing scope HEADER — that asymmetry demotes `IlSdkToolchainTests.cs:126` (bare `RestoreCommand.Restore(…)` statement) to (c) while keeping `AstChildrenTests.cs:24` (mutated set) in (a). Both 020 conditions hold; box checked | estate 6709→6778 (+69); unit 634→606 (−28); native 51→77 blocks, 46 projects; 95 blocks/297 assert rows replace 28 bodies/95 rows; gate 126 steps, 24m59s; audit 18/18 |
| 020 slice 44 | `a70dead8d` (landed) | 19 bodies deleted + 2 de-tautologised: `tests/CliCommandTests.cs` 2805→1810 (56→39 tests, 507→240 `Assert.`), `tests/DaemonCommandTests.cs` 808→764; `src/NSharpLang.Cli/Program.Testing.cs` 618→617 with 5 new kernels (`GetRunTimedOutMessage`, `GetTestTimedOutMessage`, `IsSupportedTestMethodArity`, `GetUnsupportedTestArityMessage`, `GetTestFullName`) → 10 new estate `.tests.nl` + `BatchQueryKernels`/`TestCommandKernels` extended + native corpus 38→51 blocks | Condition (2) DISCHARGED but (1) FAILED on a file no prior slice measured: run over all 25 `tests/*.cs` the classifier found 30 more (a) bodies in `CliParityAuditTests.cs` (25), `IlSdkToolchainTests.cs` (3), `AstChildrenTests.cs` (1), `ErrorRecoveryPipelineTests.cs` (1) — every one of the 13 subjects a `.nl` with no C# counterpart | estate 6566→6709 (+143); unit 653→634 (−19); native 38→51; 156 blocks/662 rows replace 19 bodies/292 rows; 292 decoded rows, 0 missing; gate 126 steps, 23m08s; audit 18/18 |
| 020 slice 43 | `1b8fdc496` (landed) | 44 of 61 (a) bodies: `tests/CliCommandTests.cs` 4274→2805 (100→56 tests, 865→507 `Assert.`, all 28 `[InlineData]` left) → 9 new estate `.tests.nl` (`CompilationReferenceResolverKernels`, `Tidy`, `Doc`, `Fix`, `Watch`, `Restore`, `Format`, `FixCommandArgument`+`Check`, `Lint`), `TestCommandKernels.tests.nl` 31→190 lines, native corpus 21→38 blocks | Ownership was MEASURED not assumed and OVERTURNED the assumption: `WatchCommand` and `DocCommand` are `.cs`, so 6 of the 7 bodies driving `XCommand.Execute` reach a C#-owned command — the spawned successors are the only thing in the repository proving `nlc check` dispatches to `CheckCommand` at all | estate 6436→6566 (+130); unit 722→653 (−69 = 41 `[Fact]` + 28 cases); native 21→38; 147 blocks/624 rows replace 44 bodies/358 rows (+266 claims); 451 decoded rows, 0 missing; gate 126 steps, 1,325s |
| 020 slice 42 | `dde1d6e53` (landed) | 35 of 96 (a) bodies out of `tests/CliCommandTests.cs` 5482→4274 (135→100 tests, 1262→865 `Assert.`); dead `ExecuteRunWithIlBackend` deleted → 15 new estate `.tests.nl` (120 blocks) + NEW native project `tests/native/cli-command-contracts` (21 blocks), the 46th | OVERTURNS slice 41's census: the file holds 135 methods not 114 and 96 are (a) not 82, because a `*Kernels`-name instrument cannot see 13 N#-owned subjects without that suffix (two are pure static calls with no command wrapper). Route forced by a wall, not preference: `Console.SetOut` declines, so the estate can CALL `Execute` and never SEE what it printed | estate 6316→6436 (+120); unit 757→722 (−35); native projects 45→46; 141 blocks/583 rows replace 35 bodies/395 rows; 395 decoded rows, 0 missing; gate 126 steps, 23m09s; audit 18/18 |
| 020 slice 41 | `7584d5334` | `tests/SystemsNSharpTests.cs` FINISHER — whole remainder and the file: 60 methods/1,700 lines/1,226 decl lines/163 in-body `Assert.`/205 claim rows → two NEW native projects `tests/native/systems-analysis-census` (58 blocks) and `tests/native/systems-gauntlet-facts` (13 blocks), the 44th and 45th; 18 helpers incl. already-dead `FormatCompilerError` die with the file | OVERTURNS a standing campaign claim: `SystemsNSharpTests.cs` was NOT "the last canonical C# assertion layer" — that is true only of WHOLLY canonical files, and `CliCommandTests.cs` (a)=96 and `DaemonCommandTests.cs` (a)=4 had never been migrated since the slice-12 triage. Headline: 20 of 54 systems fixtures carry 22 non-systems ERROR rows, two undermining their own method's claim | unit 818→757 (−61); estate 6316→6316; native 43→45; C# estate 26 files/26,543 → 25/24,843; 694 asserts stating 4,751 cells (23.2× widening); gate 125 steps, 22m37s; audit 18/18 |
| 020 slice 40 | `2e42038ed` | `tests/SystemsNSharpTests.cs` 2402→1700: the ONE 544-line `[Fact]` that launches processes (`ExecutableSystemsProofProjects_…`, 212 in-body `Assert.`/266 claim rows) + 7 helpers → NEW native project `tests/native/systems-proof-corpus` (43 blocks, 880 lines, 30 kernels, NO dependencies), the 43rd | The endgame sketch's own predictions were overturned by the decode: the "38 process occurrences" are all the word `ExitCode` (`Process`/`ProcessStartInfo`/`StandardOutput`/`WaitForExit` = 0, launching delegated to the already-N#-owned `DotnetRunner`), and the "real build" was an IN-PROCESS `MultiFileCompiler` whose perf JSON the test file assembled itself. Route (a) — execute as a PROCESS — avoids the AOT `Assembly.Load` debt | unit 819→818; estate 6316→6316; native 42→43; 578 facts across 210 asserts vs 266 rows; 56 anchors, 0 mismatches; M2/M3 caught by nothing else; gate 123 steps, 22m01s; audit 18/18 |
| 020 slice 39 | `3c80e89e3` | `tests/QueryIntegrationTests.cs` DELETED WHOLE (1,322 lines / 65 `[Fact]` / 209 in-body `Assert.` / 219 claim rows) with 7 helpers → NEW native project `tests/native/query-integration` (65 blocks, 1,946 lines, 90 kernels), the 42nd | Slice 38's predicted capabilities BOTH retired: process launch is not needed (`Process`/`ExitCode`/`nlc ` occur ZERO times in the CODE class — every body is in-process) and JSON parsing is already owned by `ownership-audit`. Under the no-unused-infrastructure rule the spawn kernel was NOT BUILT | unit 884→819 (−65); estate 6316→6316; native 41→42; C# estate 27 files/28,567 → 26/27,245; 219 rows = 210 restated + 9 kernel-guard, +11 new; all 65 blocks move under perturbation; gate 122 steps, 22m00s |
| 020 slice 38 | `5ff035f5f` | `tests/PlaygroundCompilerTests.cs` CLOSED and DELETED WHOLE (821→0; 35 `[Fact]`/745 decl lines/191 in-body `Assert.`/194 claim rows; `AssertCompletion`, `LineNumberContaining`, `ColumnAfter` die) → 21 extend `tests/native/playground-diagnostic-spans` (74→116) and 14 land in NEW `tests/native/playground-tooling-surfaces` (19 blocks), the 41st; `tests/Tests.csproj` 65→64 loses the Playground ProjectReference | The split axis is what the body NAMES, not the response record (23/12 → 21/14): three bodies name `PlaygroundExamples` and move with the corpus. A native project cannot reference another native project, so nine base reflection kernels are DUPLICATED — cost stated, not hidden | unit 919→884 (−35); estate 6316→6316; native 40→41; 1,334 assert executions vs 194 rows (6.9×); 13 perturbation controls, 2 true non-movers both replaced by runtime runs (27/27 and 21/21); gate 21m48s |
| 020 slice 37 | `61b9f2519` | First cut of `tests/PlaygroundCompilerTests.cs` 1913→821: the 34 bodies naming `AssertPlaygroundSpan` (30 `[Fact]`+4 `[Theory]`/25 `InlineData`, 1,051 decl lines, 233 claim rows) and the helper (71 call sites, all inside the cut) → NEW `tests/native/playground-diagnostic-spans` (2,049 lines, 74 blocks, 23 kernels), the 40th; `tests/scripts/test-all-core.sh` 916→917 to build the playground in Step 2 | The `dll:` route to `NSharpLang.Playground` had never been walked and five of its spellings decline. Nothing in the gate built that assembly on purpose — it was a by-product of `dotnet test`, which would make a native project's dependency depend on a cacheable step | unit 974→919 (−55); estate 6316→6316; native 39→40; 1,286 asserts vs 233 rows (5.5×); 233 decoded/233 reconstructed/0 missing; 10 of 316 pinned anchors out of range, all length 7 (`<error>`); gate 21m40s |
| 020 slice 36 | `9e157d430` | `tests/AnalyzerTests.cs` FINISHER — last 46 `[Fact]`s / 974 decl lines / 86 `Assert.` / 45 fixtures / 86 claim rows and both surviving helpers (`Analyze` 15 consumers, `AnalyzeWithSource` 26); file DELETED WHOLE (1,127→0) → `tests/native/analyzer-clean-source` 18,954→21,167 (+2,213), 797→863 blocks, 38→66 kernels | Nine-slice campaign closes and the three columns close exactly: the per-slice deletions sum to 13,451 lines, 816 methods and 565 `Assert.` — the file's whole opening census. Two byte-identical fixtures reach OPPOSITE verdicts because the difference is the OTHER file in the directory | unit 1,020→974 (−46); native subject 862→928; estate 6316→6316; 1,070 asserts vs 86 rows (12.4×); 1,712 claim rows across the 9 slices; M2/M2b prove one sentence has two owners; gate 19m49s; audit 18/18 |
| 020 slice 35 | `06fdb2fd4` | `tests/AnalyzerTests.cs` tranche 7: the whole remaining `AssertNoErrors` family — 95 `[Fact]`s / 1,178 decl lines / ZERO in-body `Assert.` / 99 fixtures / 99 claim rows; `AssertNoErrors` DIES → `analyzer-clean-source` 17,045→18,954 (+1,909), 690→797 blocks, 38→38 kernels (none added) | Two fixtures are byte-identical to already-migrated ones but only ONE is a substitute: slice 28's contract pins five values and predates `AcUnitShape`/`AcParseSuccess`, so it satisfies neither the precondition nor the vacuity half of the four-part rule — measured by widening N0 from −98 to −99 and no further | unit 1,115→1,020 (−95); native 755→862; estate 6316→6316; 1,185 asserts vs 99 rows (12.0×); 99/99 hold on both routes, zero false cleans; append sweep 99/99 report; 10 mutation runs, 8 predictions, 2 computed misses; gate 19m20s |
| 020 slice 34 | `714aa6d9c` | `tests/AnalyzerTests.cs` tranche 6: 99 `[Fact]`s / 1,434 decl lines cut at the file's own lambda banner (line 2281), carrying all 17 `AspNetCoreConfig` sites; `AspNetCoreConfig`, its `ProjectConfig? config` parameters and the `LoadFromProjectConfig` branch deleted → `analyzer-clean-source` 14,944→17,045, 581→690 blocks, 33→38 kernels (first `ProjectConfig` group) | `LoadFromProjectConfig` consumes exactly ONE field, measured over six config spellings: `config.Sdk.Contains("Web")` is the whole trigger; `TargetFramework` is dead because `Dependencies` hands back an empty list. Only 5 of the 17 fixtures are config-sensitive at all | unit 1,214→1,115 (−99); native 646→755; estate 6316→6316; 1,183 asserts vs 99 rows (11.8×); 99/99 hold both routes; M6 (a 4-character C# edit in `Analyzer.cs`) caught by 6 contracts and nothing else; gate 19m01s |
| 020 slice 33 | `17f093780` | `tests/AnalyzerTests.cs` tranche 5: first line-cut third of the `AssertNoErrors` family, nudged back to the file's banner at 1727 — 87 methods (85 `[Fact]`+2 `[Theory]`) / 1,223 decl lines / ZERO in-body `Assert.` / 89 fixtures / 89 claim rows → `analyzer-clean-source` 13,153→14,944, 489→581 blocks, 31→33 kernels (`AcUnitShape`, `AcDeclName`) | The route split is about the SENTENCE, never the VERDICT: over 89 clean fixtures both entry points report empty census, `HasErrors == "False"` and zero rows — the other half of slice 32's 40-false-claims finding. M2 is a TRUE non-mover and a real ESTATE gap: `NL309`'s object-initializer arm's sentence is pinned by nothing in either suite — CLOSED at §5: the arm FIRES (it was never the defect), the sentence is now pinned over a class, an inherited field, a struct and a record, and the probe that proved it found three real NL309 holes elsewhere | unit 1,303→1,214 (−89); native 552→646; estate 6316→6316; 1,134 asserts vs 89 rows (12.7×); append sweep 89/89 report, zero non-movers; 9 mutations, 4 first-pass matches, 4 corrected, 1 true non-mover; gate 19m02s |
| 020 slice 32 | `9f2404b46` | `tests/AnalyzerTests.cs` tranche 4: all 33 remaining `AnalyzeWithSource`+`ErrorCode` methods (shape → ZERO) plus the whole 79-method `AssertHasError` family; helper DIES. 112 methods / 1,515 decl lines / 254 assert instances / 114 fixtures / 282 claim rows; file 7,332→5,643 across 53 runs → `analyzer-clean-source` 8,772→13,153, +112 declarations, +2 kernels (`AcTypes`, `AcExplanation`) | The two analyzer entry points put the SAME information in DIFFERENT FIELDS: plain says `Variable 'x' is typed as 'string'…` with a suggestion; production says bare `Type mismatch` with the content in `ActualType`/`ExpectedType`/`SourceSnippet`/`ContextualHint`. 40 of 282 claims FALSE on the other route; 36 of 126 row pairs underline different text; 8 of 9 absence claims vacuous — the campaign's worst ratio | unit 1,417→1,303 (−114); native 552 (first run green); estate 6316→6316; 3,984 pins vs 258 distinct C# claims (15.4×); 45 perturbation controls, 44 movers, 1 proven non-mover; 9 mutations, 7 exact predictions; gate 119 steps, 19m04s; audit 18/18 |
| 020 slice 31 | `b836dd0df` | `tests/AnalyzerTests.cs` 8,931→7,332 (−1,599 across 35 runs; 80 methods = 49 `[Fact]` + 31 `[Theory]`; `[Theory]` 34→3, `InlineData` 97→7); whole direct-`Analyze`+`ErrorCode` shape to ZERO + first 56 of `AnalyzeWithSource`+`ErrorCode` → `tests/native/analyzer-clean-source/AnalyzerCleanSource.tests.nl` 6,039→8,772, 80 declarations, NO new kernel | The one-argument `Analyze(unit)` route CANNOT MEASURE A TOKEN: all 23 anchor-LENGTH differences have `plain = 1`, never the reverse, because it is handed no source text; production reports the real width. This names the cause of slice 30's "TRUNCATED NL202 anchors". 5 of 13 absence claims vacuous (vs tranche 2's 34/35). | 570 claim rows in / 570 matched / 0 missing; native 438 pass; estate 6,316; unit 1,556→1,417; gate ALL TESTS PASSED, 18m46s |
| 020 slice 30 | `b85b80864` | `tests/AnalyzerTests.cs` 10,674→8,931 (−1,743 across 8 spans; 106 methods = 105 `[Fact]` + the campaign's FIRST migrated `[Theory]`); helpers `AssertHasErrorCode` + `AssertNoErrorCode` die with their last consumer → contract 3,471→6,039, 191→297 declarations (299 tests), 23→28 kernels, 1,884→3,579 asserts | THREE deleted `ObjectInitializer` `is typed as` assertions are TRUE ONLY OF THE ENTRY POINT NOTHING SHIPS — the production four-argument route collapses them to the bare `Type mismatch`. Estate holds hand-written COPIES of production sentences no code path feeds, so grepping contract text OVERSTATES what the estate pins (ME1, ME8). | 199 rows in / 199 matched; native 299; estate 6,316; unit 1,664→1,556; gate 19m05s |
| 020 slice 29 | `b2910fb2b` | `tests/AnalyzerTests.cs` 11,867→10,674 (−1,193 across 3 spans; 82 `[Fact]`; the last seven `#region`s → `#region` 7→0); four private helpers die (`AssertHasStrictError`, `AssertNoWarning`, `AssertHasParseError`, `AssertHasHint`) → contract 1,503→3,471, 109→191 contracts, 14→23 kernels | The two `Analyze` overloads ARE DIFFERENT ANSWERS: `Analyze(unit)` has ZERO production callers (only `MultiFileCompiler.cs:282` and `DocumentManager.cs:277`, both four-argument), truncates anchors, and never fills `ContextualHint`/`SourceSnippet` — 73 of 82 deleted assertions drove an entry point nothing ships, and on 15 rows production's MESSAGE is the WORSE one. | 134 rows / 134 matched; native 191; estate 6,316; unit 1,746→1,664; gate 19m02s |
| 020 slice 28 | `49dab4752` | Opens the `AnalyzerTests.cs` campaign. Tranche 1a: `tests/AnalyzerTests.cs` 13,451→11,867 (−1,584 across TWO spans; 109 `[Fact]`, 12 `#region` pairs) → NEW sibling `tests/native/analyzer-clean-source` (1,503 lines, 109 contracts, 14 kernels, 612 asserts); native project count 38→39 | `AnalyzerTests.cs` is a WHOLE-FILE NATIVE MOVE with no estate half; the contiguous region span is NOT the tranche — classify by what the body NAMES, never by where it sits (three un-regioned `ReflectionGenericReceiver_*` methods left behind). `NL412` underlines the callee NAME and never the parentheses, correcting slice 25's record. | 154 rows / 154 matched; native 109; estate 6,316; unit 1,855→1,746; gate 19m03s |
| 020 slice 27 | `50d89d26a` | `tests/AnalyzerSemanticModelTests.cs` remainder (643 lines, 18 `[Fact]`, 188 `Assert.`) DELETED WHOLE; ratchet row flips `existing-debt` → `removed` → `tests/native/analyzer-semantic-model` EXTENDED 1,515→2,408 lines, 33→51 contracts, 40→61 kernels; `tests/` 30→29 `.cs` files | The one new instrument is a **TypeInfo WALKER** built for the `AnalyzerTests.cs` campaign to reuse; each native project carries its own reflection plumbing by design — COPY the walker, do not share it. A `sealed class` anchors on `class` (modifier SKIPPED) but a `duck interface` anchors on `duck`. `TypeInfoFactories.nl` is N# and has NO estate contract at all. | 234 rows / 234 matched; native 51 (from 33); estate 6,316; unit 1,873→1,855; 38 native projects |
| 020 slice 26 | `29dfc1178` | First half of `tests/AnalyzerSemanticModelTests.cs`: 1,361→643 lines, 51→18 `[Fact]`, 323→188 `Assert.` (−718); the `FindColumn` helper and its `using System;` die → NEW `tests/native/analyzer-semantic-model` (1,515 lines, 40 kernels, 33 contracts); native project count 37→38 | A file with ONE subject too big for the ~700-line budget splits ACROSS SLICES, by INSTRUMENT — group A (33 query facts) vs groups B+C (18 nominal/diagnostic facts). Name-based cutting fails again: `Analyzer_RecordTypes_RecordStructFlagInSemanticModel` belongs to group B. The estate owns `SemanticModel`'s ALGEBRA (hand-fed); only a native project can reach the POPULATION that `Analyzer.Analyze` fills in. | 136 rows / 136 matched; native 33; estate 6,316; unit 1,906→1,873; gate ALL TESTS PASSED |
| 020 slice 25 | `b96203ff6` | `tests/ErrorHandlingTests.cs` DELETED (580 lines, 39 `[Fact]`, 54 `Assert.`, 95 markers); ratchet row flips `existing-debt` → `removed`; split 24 parse / 15 analyzer → `src/…/ColumnarParserErrorHandling.tests.nl` (602 lines, 26 declarations) + NEW `tests/native/analyzer-error-handling` (561 lines, 15); native count 36→37, estate 6,290→6,316 | First tranche whose clean-PARSE pin is non-empty by design: 17 designed diagnostics named `code@line:col+len`. `var x = 5` IS C#, NOT N# — the parser reads `var` as an `IdentifierExpression` statement and `x = 5` as a separate `AssignmentExpression`, so nearly every fixture has twice the statements its author intended. 21 of 24 parse methods asserted only `Assert.NotNull(unit)`. A ZERO-TEST RUN IS A NON-VERDICT, NEVER A PASS. | 57 rows / 57 matched, 47.5× widening; native 15; estate 6,316; unit 1,945→1,906; gate 117 steps |
| 020 slice 24 | `17ddbf88b` | TWO files deleted (540 C# lines, 22 `[Fact]`, 107 `Assert.`, both ratchet rows → `removed`): `tests/EventSubscriptionTests.cs` (183) split 5/5 → `src/…/ColumnarParserEventSubscription.tests.nl` (176 lines, 6 decls) + NEW `tests/native/analyzer-event-subscription` (316, 7); `tests/AnalyzerBindingMapTests.cs` (357) whole → NEW `tests/native/analyzer-binding-map` (425, 13). Native count 34→36 | A file can have TWO subjects, and a per-subject native project is the established shape (each carries its own reflection plumbing). `Assert.True(usages.Count >= 2)` hid that `FindAllReferences` over `Config` answers FIVE usages, THREE of them the same position `6:14`. A function parameter's declaration reports Kind `variable`, not `parameter`. | 144 rows in / 144 matched; events 7/7, binding map 13/13; estate 6,284→6,290; unit 1,967→1,945; 36 native projects |
| 020 slice 23 | `9776e6ec3` | `tests/AstNodeFinderTests.cs` DELETED (115 lines, 5 `[Fact]`, 21 `Assert.`, 30 markers; row → `removed`); FIRST file split across BOTH estates by subject → `src/…/AstNodeFinderCore.tests.nl` (209 lines, 6 decls, 21 finder rows) + NEW `tests/native/analyzer-identifier-binding` (307, 4, 9 analyzer rows); native count 33→34 | The mandate's named capability (a native test project taking a PROJECT REFERENCE) was MEASURED AND NOT BUILT: the decline is in the EMITTER'S TYPE RESOLUTION (`emit.local.initializer` / `emit.local.unsupported-type`), not in how the assembly arrives — a `project:` reference builds the assembly and changes nothing about whether its types can be named, and `project:` requires a `project.yml` so `NSharpLang.Compiler.csproj` cannot be one at all. | 30 rows / 30 matched, 10.2× widening; native 4/4; estate 6,278→6,284; unit 1,972→1,967; gate 18m59s |
| 020 slice 22 | `fd9da30a3` | The `ParserTests.cs` FINISHER: whole file DELETED (`0 883`, 30 `[Fact]`, 824 method lines, 197 in-method `Assert.`, both private helpers `Parse`/`AssertHasParseError`, the stray `it(` marker; row → `removed`) → `src/…/ColumnarParserKeywordLambdaType.tests.nl` (700 lines, 30 decls, 64 asserts); `AstEq.FieldNames` and `Golden` needed ZERO new entries | Campaign closed: 212 `[Fact]`s / 5,896 method lines over six tranches; with `ParserErrorTests.cs` the parser's whole C# assertion layer (316 xUnit cases, 8,044 lines) is N#. Slice 21's rule that "an `ArrayTypeReference`'s Span is its ELEMENT's span" is CORRECTED: that is the sized-array-`new` path only — in DECLARED-TYPE position the array span COVERS its own brackets (4 of 4). | 331 rows / 331 matched, 14.2× widening; 25 mutations, 25/25 own-counts predicted; estate 6,248→6,278; unit 2,002→1,972 |
| 020 slice 21 | `76873437b` | `tests/ParserTests.cs` 1,911→883 (−1,028, `0 1028`, byte-verified pure; 60→30 `[Fact]`, 459→199 `Assert.`); the call-and-access tier (30 methods / 998 lines / 260 `Assert.`) → `src/…/ColumnarParserCallAccess.tests.nl` (617 lines, 30 decls, 60 asserts); ZERO new `Golden` builders and ZERO registry entries — the first tranche to need neither | Of the 368 decoded C# rows, the number stating a `Line`, `Column`, `Span`, `NameLine` or `NameColumn` is **ZERO** in 998 lines and 260 assertions — a parser that moved every member access, index, call, range, `new`, initializer and array literal one column right would have passed all 30 deleted tests. M18b (`^n` → Negate) has ZERO siblings in the 6,248-contract estate. | 368 rows / 368 matched, 9.8× widening, 419 pinned nodes; 18 mutations, no survivors; estate 6,218→6,248; unit 2,032→2,002 |
| 020 slice 20 | `0e9c7ca88` | `tests/ParserTests.cs` 2,655→1,911 (−744, `0 744`, ZERO added lines; 93→60 `[Fact]`, 668→459 `Assert.`); four small families (file header, literals/interpolation, attributes, preprocessor: 33 methods / 711 lines / 209 `Assert.`) → `src/…/ColumnarParserSmallFamilies.tests.nl` (627 lines, 33 decls, 79 asserts) + `ColumnarParserAst.tests.nl` `+57/−0` (9 builders) | SUSPECTED DEFECT pinned as measured, not endorsed: in a RAW interpolated string a `:` followed by optional whitespace SWALLOWS the next brace group into the literal text run instead of opening a hole (the colon may sit on an earlier line; only the FIRST following group is swallowed; ordinary `$"…"` unaffected). `TestInterpolatedRawString`'s `Assert.Single(...OfType<InterpolatedStringHole>())` passed BECAUSE of the bug. An attribute-free parameter carries a NULL `Attributes` list, not an empty one (M17 blast radius 77). | 261 rows / 261 matched, 8.6× widening, 263 nodes; 18 mutations, all 18 own-counts predicted; estate 6,185→6,218; unit 2,065→2,032 |
| 020 slice 19 | `cbc981a08` | `tests/ParserTests.cs` 4,098→2,655 (net −1,443, byte-verified; 139→93 `[Fact]`, 1,013→668 `Assert.`); patterns/`match`, parameter/argument modifiers, operator+conversion overloads, constructor initializers (46 methods / 1,397 lines / 345 `Assert.`) → `src/…/ColumnarParserPatterns.tests.nl` (1,023 lines, 46 decls, 98 asserts) + `ColumnarParserAst.tests.nl` `+50/−0` (5 builders incl. `OpFunc`) | A fact the deleted C# could not see is NOT automatically a fact nothing had recorded: the draft claimed seven new shape facts and the SIBLING SWEEP showed five already pinned by stage-N+1c tranches 9c/10/11 and a sixth half-new — the mutation row's `siblings` column is evidence about NOVELTY, not just blast radius. A parenthesized pattern is a ONE-element `PositionalPattern`; there is no parenthesized-pattern node. | 489 rows / 489 matched, 13.5× widening, 837 nodes; 18 mutations, no survivors, 8/8 node-kind own-counts predicted; estate 6,139→6,185; unit 2,111→2,065 |
| 020 slice 18 | `8c40ba048` | `tests/ParserTests.cs` shrunk 4,729→4,098 (23 of 162 `[Fact]`s / 608 lines / 140 `Assert.` — the statement + test-DSL family) → new `ColumnarParserStatements.tests.nl` (505 lines, 23 decls) + 8 returning builders in `ColumnarParserAst.tests.nl` | The naive slice-tag attribution predicate OVER-counts: `s18` matches 29 names, strict `Test_020S18ParserStatements` matches 23 — six parity contracts carry Parser.cs line numbers (`…Parsercs1890`). Use the runner's FULL generated prefix, never the bare tag. | estate 6,116→6,139 (+23), unit 2,134→2,111, C# estate 51,256→50,625; 198/198 matched 0 missing, 2,239 N# rows (12.5× widening); 15 mutations; gate PASSED |
| 020 slice 17 | `d56e42f27` | `tests/ParserTests.cs` shrunk 6,087→4,729 (50 of 212 `[Fact]`s / 1,358 lines / 350 `Assert.` — the declaration family) → new `ColumnarParserDeclarations.tests.nl` (906 lines, 50 decls) + full-arity `Golden` builders | `src/NSharpLang.Compiler/Parser.cs` DOES NOT EXIST and `ParseFileAst` has five production callers, so BOTH halves of `ColumnarParserAst.tests.nl`'s "TESTS-ONLY / Parser.cs sole authority" header are FALSE — there is no second parser left as an independent oracle; post-cutover goldens are behavioural snapshots. | estate 6,066→6,116 (+50), unit 2,184→2,134, C# estate 52,614→51,256; 432/432 matched 0 missing, 6,805 N# rows (10.9×); 14 mutations; gate PASSED 18m46s |
| 020 slice 16 | `4971c9cd4` | `tests/ParserErrorTests.cs` DELETED WHOLE (1,914 lines / 91 methods / 104 xUnit cases) → new `ColumnarParserErrorRecovery.tests.nl` (1,498 lines, 103 decls); one comment-only edit at `ColumnarParserRecovery.nl:4173` | `ParseFileAst` returns diagnostics in RECORDING order; `ParseFilePreamble` returns them POSITION-SORTED — proved by execution (`NL102@3:13+3;NL106@2:6+4;` vs the reverse). Every consumer that prints `result.Errors` sees the unsorted one and nothing stated it. | estate 5,963→6,066 (+103), unit 2,288→2,184, C# estate 36→35 files / 54,528→52,614; 660 in, 628 matched / 32 routed / 0 missing; 13 mutations; gate verdict NOT read at write time |
| 020 slice 15 | `48f74a25d` (landed); record has NO header bullet in the source, it is nested inside slice 16's bullet | `tests/ProjectFileTests.cs` (903) + `tests/ExampleLintTests.cs` (670) both DELETED WHOLE → 7 new + 2 appended estate contracts (1,884 lines, 81 decls): `ProjectFileParser`, `ProjectConfigModels`, `Reference`, `AssemblyVersionUtilities`, `ProjectSourceFileFilter`, `ExampleProjectCorpus`, `LinterFileImportUsage` | The estate is the BOTTOM of the dependency graph — `NSharpLang.Compiler` references BootstrapServices, never the reverse — so NO estate `.tests.nl` can reach `Analyzer`, `SemanticModel`, `BindingMap`, `CodeIntelligenceService`, `MultiFileCompiler` or a CLI command; those need a `tests/native/*` project with a `Compiler.dll` dep. | estate 5,882→5,963 (+81), unit 2,368→2,288, C# estate 38→36 files / 56,101→54,528; 176 in, 157 matched / 19 routed / 0 missing; 14 mutations; gate PASSED 18m41s, 113 steps |
| 020 slice 14 | `30e60cee2` (landed) | `tests/FixApplicatorTests.cs` (554) + `tests/LinterUnusedVariableTests.cs` (469) + `tests/DiagnosticGoldenTests.cs` (306) DELETED WHOLE → 5 new + 1 appended estate contracts (2,134 lines, 59 decls); the C# forwarder `OutputFormatter.DiagnosticsToText` leaves the assertion path | The "top 25" diagnostic golden suite holds TWENTY-FOUR diagnostics (5 parser / 9 analyzer / 10 linter); the shipped fixture's own first line has said `24 groups, 24 diagnostics` since check-in and nothing compared the two. PINNED, not corrected — renaming means choosing a 25th diagnostic, a product-content decision. | estate 5,823→5,882 (+59), unit 2,430→2,368, C# estate 41→38 files / 57,430→56,101; 93/93 matched 0 missing; 11 mutations, ZERO equivalent mutants; gate PASSED 18m50s |
| 020 slice 13 | `b8f5126cd` (landed) | `tests/ErrorReportingTests.cs` (541) + `tests/CodeFixTests.cs` (598) DELETED WHOLE → 5 new estate contracts (1,970 lines, 85 decls): `CompilerError`, `ErrorSuggestions`, `ErrorSuggestionHelpers`, `ErrorMessageBuilder`, `CodeFix` | `HumanExplanation` ALONE selects the renderer (rust-style vs Elm-style) — proved by adding only that field to the same error and watching the whole rendering flip. The two renderers indent their marker differently: rust-style `Column-1`, Elm-style `Column-1+6` to clear its `{Line}\|     ` gutter. | estate 5,738→5,823 (+85), unit 2,489→2,430, C# estate 43→41 files / 58,569→57,430; 191/191 matched 0 missing; 9 mutations (M3 a proven equivalent mutant, replaced by M3b); gate PASSED 18m54s |
| 020 slice 12 | `23b2671aa` (landed) | TRIAGE of all 45 C# test files / 58,744 lines into buckets (a)(b)(c)(d), plus the 5 cheapest DELETED WHOLE (547 lines): `NullabilityMetadataTests.cs` 59, `ColumnarDeclarationScanTests.cs` 67, `LocalFunctionTests.cs` 84, `DiagnosticClusteringTests.cs` 137, `ColumnarLiteralFactsTests.cs` 200 → 3 new + 3 appended estate contracts + 2 files in `tests/native/columnar-emit-facts` (1,485 lines, 67 decls) | Disk fixtures and process launching are NOT estate blockers (`LinterConfig.tests.nl` writes temp trees, `DotnetRunner.tests.nl` starts real `dotnet`). The real wall is ASSEMBLY REACH, and `tests/native/*` already crosses it — so "needs `new Analyzer()`" is a ROUTE, not a block. | estate 5,675→5,738 (+63), unit 2,518→2,489, C# estate 45→40 files / 58,744→58,197; 123/123 matched; 7 mutations (M4 equivalent, replaced by M4b); native project count stays 33; `columnar-emit-facts` 11/11→15/15 |
| 020 slice 11 | `a0336f203` (landed) | The five "blocked mini-clusters" DELETED WHOLE (369 lines): `ColumnarRuntimeTypeFactsTests.cs` 20, `ColumnarPatternFactsTests.cs` 66, `NumericLiteralFactsTests.cs` 80, `ColumnarNumericFactsTests.cs` 101, `ColumnarTypeCanonicalizerTests.cs` 102 → 5 new estate contracts + the 33rd native project `tests/native/columnar-emit-facts` (1,090 lines, 57 decls) | ALL FIVE blocks dissolve and NONE because a toolset row moved: the slice-3/4 block verdicts were ROUTE-shaped, recorded against the `tests/native` table route, and four of the five clusters never belonged there. `NL310` was never a `typeof` verdict — 116 estate `.tests.nl` files already spell `typeof`. | estate 5,629→5,675 (+46), unit 2,603→2,518 (85 cases), native projects 32→33; 118/118 matched 0 missing; 6 mutations; gate PASSED 18m52s, 113 steps |
| 020 slice 10 stage 2 | `f00130366` | `tests/CompletionEngineTests.cs` (322/12/49) DELETED WHOLE → `tests/native/completion-engine` (32nd native project, 523 lines, 12 decls); `tests/CodeIntelligenceTests.cs` 1,354→62 SPLIT 44/1 → 3 new estate contracts (`OutputFormatterJsonKernels` 654, `OutputFormatterTextBuilders` 605, `OutputFormatterDiagnosticKernels` 242; 1,501 lines, 59 decls) | Two mutations came back green and BOTH were holes, not agreement: a substring assertion cannot pin what a line STARTS with (a 3-`─` Elm header still `Contains` the 2-`─` one), and suppression was never stated to be CODE-SCOPED (broadening it past `Code == "NL020"` left all 5,629 green). Both contracts were strengthened and then failed their own mutation. | estate 5,570→5,629 (+59), unit 2,659→2,603 (44+12), native 31→32; 125/125 + 49/49 matched, 0 missing; 12 mutations; gate PASSED 19m10s, 112 steps |
| 020 slice 10 stage 2 probe verdicts | measured at `a0bf7e89a`; no production or contract file changed this turn | Nothing moved — probe-only record establishing the 44/1 split before any migration edit | `CultureInfo` is unreachable in BOTH directions (`CultureInfo.CurrentCulture` and `new CultureInfo("tr-TR")` both decline at `emit.local.initializer`), so `DiagnosticsToText_UnknownSeverityUsesInvariantFallback` CANNOT be migrated without weakening it — that one fact is the cluster's split point. | 4 walls measured; `JsonElement` enumeration unreachable 3 ways; the 2-space root-key line scanner replaces `SequenceEqual`; tree clean |
| 020 slice 10 stage 1 | `a0bf7e89a` | No C# deleted (`git diff -- '*.cs'` EMPTY). Published the `IReadOnlyDictionary<K,V>` two-argument widening: 3 arms in `TypeInfoIdentityFacts.HasKnownRuntimeGenericDefinition` + 1 new declaration in `AnalyzerAssignabilityFacts.tests.nl`; new `tests/native/readonly-dictionary-widening` (31st project, 291 lines, 9 decls) | Finding 90.8's new shape: the missing half was a GATE ABOVE an already-published row, not a peer catalog. `ClassifyKnownGenericAssignability` reaches `IsKnownGenericConversion` only after `HasKnownRuntimeGenericDefinition` admits BOTH sides, and that table listed fifteen ONE-argument heads and no two-argument one — and the wall was CONTRACT-PINNED as a wall. | estate 5,569→5,570 (+1); native 30→31, 9/9; non-vacuity: row reverted → 14 `NL202`s native + exactly 2 estate failures; audit 18/18 with NO REPIN (first in the arc); gate PASSED 18m57s |
| 020 slice 9 | `7c251b3da` (landed) | `tests/FormatterTests.cs` DELETED WHOLE — the arc's largest cluster (2,132 lines / 121 `[Fact]`s / 148 `Assert.`) → `FormatterSourceText.tests.nl` (577, 71 decls) + `FormatterConfig.tests.nl` (223, 15 decls); 86 decls, 800 lines | The mutation proof found a real hole: deleting the space after the comma in `FormatterWalk.FormatAttributeInline` left all 5,568 green, because every attribute in the deleted file carried exactly ONE argument so the `index > 0` separator branch was never executed anywhere in the estate. | estate 5,483→5,569 (+86), unit 2,780→2,659 (121 cases); 166 C# rows in, 163 distinct, 163/163 matched 0 missing 37 extra (3 duplicate claims were the deleted file's own); 8 mutations → 32 failures; gate PASSED 19m, 110 steps |
| 020 slice 8 (short note) | `e476bf912` (landed) | Short "Current iteration" note restating the `tests/LinterTests.cs` whole-file deletion: 1,366 C# lines / 87 xUnit cases → 109 declarations across four estate files | Duplicate summary of the slice-8 full record below; adds nothing new. `DiagnosticCatalog` and `LinterBindingUsageCore` had NO estate coverage at all and are now crossed rather than sampled; `DocsUrlFor`'s stored-URL arm executes for the first time. | — |
| 020 slice 7 (short note) | `3d10916cb` (landed) | Short note restating the `tests/LexerTests.cs` migration (894 C# lines / 77 xUnit cases) | Duplicate summary of the slice-7 full record below. The keyword table the deleted file SAMPLED is now CROSSED; the dead sweep corrected three live documentation rows for the first time in the arc. | — |
| 020 slice 6 (short note) | `0a91a21e5` (landed) | Short note restating the third batch migration: 3 cheapest estate clusters + the one `tests/native` row re-classified as estate-routable (1,058 C# lines, 110 xUnit cases, 4 `[Theory]`s) | Duplicate summary of the slice-6 full record below. Two walls: omitted default arguments on STATIC methods, and `TimeSpan` member reads. | — |
| 020 slice 5 (short note) | `e05276aeb` (landed) | Short note restating the second batch migration: 5 cheapest estate-routable clusters (874 C# lines, 39 xUnit cases) priced by a nine-round probe | Duplicate summary of the slice-5 full record below. Three walls routed around, one of them a reserved word (`scoped`). | — |
| 020 slice 4 (short note) | `05d65da38` (landed) | Short note restating the first batch migration: the five cheapest estate-routable clusters of slice 3's sixteen, probed live in one file before they were written | Duplicate summary of the slice-4 full record below. | — |
| 020 slice 3 (short note) | `92798b61c` (landed) | Short note restating the wall-count sweep over 74 `*Tests.cs` files and the migration of `tests/OperatorFactsTests.cs` into the BootstrapServices estate | Duplicate summary of the slice-3 full record below. The async row is the estate's MOST expensive territory (142 of the 134-test demand row live in `LanguageServerTests.cs`: 10 wall kinds, 25 C# receivers). | — |
| 020 slice 2 (short note) | `493a82eab` (landed) | Short note restating that the SKIP capability was measured and DECLINED — nothing built; `tests/ParserLiteralFactsTests.cs` migrated instead | Duplicate summary of the slice-2 full record below. The census names `async Task` (134 real tests) as the next capability by demand. | — |
| 020 slice 8 | `e476bf912` (landed); tip `3d10916cb` | `tests/LinterTests.cs` DELETED WHOLE (1,366 lines, 79 `[Fact]` + 4 `[Theory]`×8 rows = 87 xUnit cases) → `Linter.tests.nl` 467→1,060 plus three NEW files (`DiagnosticCatalog.tests.nl` 408, `LinterConfig.tests.nl` 262, `LinterBindingUsageCore.tests.nl` 100); 109 decls, 282 assert lines | A cluster's risk lives in HOW IT BUILDS ITS INPUT, not in what its subject is about — this OVERTURNS slice 7's own warning that `Linter`/`Formatter` should be priced above their line counts. `LinterTests.cs` never constructs an AST; it is string-in / primitive-out, structurally the same shape as `Lexer`. | estate 5,374→5,483 (+109), unit 2,867→2,780; 190 in, 190 matched, 0 missing, 281 extra; 8 perturbations, 6 mutations → 11 failures; gate PASSED 18m49s, 110 steps |
| 020 slice 7 | `3d10916cb` (landed); tip `0a91a21e5` | `tests/LexerTests.cs` DELETED WHOLE (894 lines / 77 `[Fact]`s / 0 `[Theory]`s) → `Lexer.tests.nl` (1,675 lines, 55 decls, 433 assert lines) | The sample-to-cross conversion is worth more than the migration: 16 single-keyword `[Fact]`s become one 85-row sweep that PROVABLY subsumes them (the keyword-text perturbation moves exactly `TestWhenKeyword`'s three rows and no other), plus a partition guard over the whole 148-member `TokenType` enum. | estate 5,319→5,374 (+55), unit 2,944→2,867; 279 in / 1,181 N# rows, 279 matched 0 missing 902 extra; 7 perturbations, 6 mutations → exactly 6 failures with zero collateral; gate PASSED twice (18m39s, 18m35s) |
| 020 slice 6 | `0a91a21e5` (landed); tip `e05276aeb` | `tests/PreprocessorTests.cs` 303, `tests/BindingMapTests.cs` 332, `tests/DiagnosticSpanResolverTests.cs` 358 and `tests/DotnetRunnerTests.cs` 65 ALL DELETED WHOLE (1,058 lines / 110 xUnit cases) → 4 new estate contracts (1,908 lines, 95 decls, 441 asserts) | The `tests/native` classification of `DotnetRunnerTests` was OVERTURNED by measurement: `DotnetRunner.nl` is a file of THIS project, so the estate reaches it directly and five real `dotnet` processes run green inside the estate host. | estate 5,224→5,319 (+95), unit 3,054→2,944; 353 in / 884 N#, 353 matched 0 missing 532 extra; 4 mutations, zero collateral; gate PASSED twice (18m34s, 18m32s) |
| 020 slice 5 | `e05276aeb` (landed); tip `05d65da38` | `tests/TypeReferenceFactsTests.cs` 137, `AnalyzerBindingFactsTests.cs` 123, `PerformanceFactStoreTests.cs` 155, `ParserTokenFactsTests.cs` 207, `SemanticModelTests.cs` 252 ALL DELETED WHOLE (874 lines / 39 xUnit cases) → 5 new estate contracts (2,271 lines, 83 decls, 441 asserts) | A probe that compares SHAPES cannot be exhaustive: the third wall (a tuple literal with a `null` element declining at `emit.expression.unhandled-kind`) appeared only when the REAL contracts were built, after the probe had cleared `null` as a bare argument and a tuple literal with a string separately. | estate 5,141→5,224 (+83), unit 3,093→3,054; 1,464 in / 1,906 N#, 1,464 matched 0 missing 410 extra (`ParserTokenFacts` alone: 9 sweeps × 148 = 1,332 rows); 5 mutations zero collateral; gate PASSED 18m36s |
| 020 slice 4 | `05d65da38` (landed); tip `92798b61c` | `tests/TaskLikeTypeFactsTests.cs` 50, `GeneratorSequenceTypeFactsTests.cs` 57, `AnalyzerOverloadSignatureFactsTests.cs` 75, `LoopSequenceTypeFactsTests.cs` 81, `ColumnarDeclineReasonFactsTests.cs` 103 ALL DELETED (366 lines / 65 xUnit cases) → 4 new + 1 grown estate contract (48 decls) | The estate REFUSES an array literal whose elements are constructed objects (`[new SimpleTypeReference(…), new ArrayTypeReference(…)]` declines at `emit.local.initializer`) — which is why the estate's 171 existing `.tests.nl` files build object arrays with `new T[](n)` plus index assignment. The idiom was load-bearing, not stylistic. | estate 5,093→5,141 (+48), unit 3,158→3,093; 130 in / 379 N#, 130 matched 0 missing 248 extra; 5 mutations + 1 collateral sibling failure (evidence, not damage); gate PASSED 18m32s |
| 020 slice 3 | `92798b61c` (landed); tip `493a82eab` | `tests/OperatorFactsTests.cs` DELETED (98 lines / 6 `[Fact]`s / 57 `Assert.`) → `OperatorFacts.tests.nl` in the BootstrapServices estate (265 lines, 10 decls, 133 asserts) | The `tests/native` estate has a CAPABILITY CEILING and it is the ARGUMENT-TYPE SET: a dependency-assembly static call emits with literals/locals/arrays and declines the moment an argument is a CONSTRUCTED object (`emit.local.initializer`) or an ENUM MEMBER (`emit.typed-local.initializer` / `emit.call.static-member-unmodeled`; in a table row it is refused earlier still by NL310). String/int/bool-in goes to `tests/native`; everything else belongs in the estate. | estate 5,083→5,093 (+10), unit 3,164→3,158; 57 in / 121 N#, 57 matched 0 missing 64 extra; 4 mutations naming exactly their 4 declarations; sweep costed 74 `*Tests.cs` files by WALL COUNT; gate PASSED 18m24s |
| 020 slice 2 | `493a82eab` (landed); tip `3ed71b4a0` | Nothing built for `skip`. `tests/ParserLiteralFactsTests.cs` DELETED (47 lines / 3 `[Theory]`s / 22 `[InlineData]` rows) → `tests/native/parser-literal-facts` (8-line `project.yml` + 76-line contract, 22 cases from 3 declarations) | THE SKIP CAPABILITY WAS MEASURED AND DECLINED: across 2,818 attributed test methods in 279 classes there are ZERO `[Fact(Skip=…)]`, `SkipException`, `[ConditionalFact]` or trait/`.runsettings` filters. The one true `Skip=` is `DockerFactAttribute` in a project the gate never runs, and the six `if (!Directory.Exists(…)) return;` guards in `ExampleLintTests.cs` are RUNTIME conditions N#'s STATIC `skip "reason"` modifier cannot express. Unused runner infrastructure is not completion. | unit 3,186→3,164 (exactly 22 rows); 22 in / 22 out, 0 differing; 4 mutations each failing exactly 1 of 22; `async Task` probed and OVERTURNED — already served (a plain `test` body may `await` and failures survive it); only the `async test "…"` DECLARATION form is missing and no C# test needs it |
| 020 slice 1 | `3ed71b4a0` (landed); tip `dc2c4ae20` | Table-driven test cases shipped as an N# LOWERING (6 new kernels + 1 rewritten contract in `ColumnarParserKernels.nl`); `tests/DocQueryTests.cs` DELETED (122 lines / 7 tests / 37 assertion markers) → `tests/native/doc-query/DocQuery.tests.nl`, 11 cases from 5 declarations. `Program.Testing.cs` 653→618 (`GetInlineDataRows` deleted whole as provably unreachable); `ColumnarProgramInputBuilder.cs` 1062→1062, two same-line edits | The table-driven surface was ALREADY in the language everywhere except emit — `TestDeclaration` carries `TableParameters`/`TableCases`/`SkipReason`, the recovery parser parses the clause, `AdvanceTest` phases 3-9 validate and walk it, the formatter renders it, the LSP lists it, and `nlc check --json` reported `ok:true` on the failing probe. The gap was ONE scan function (`TopLevelPlainTestHeaderEndsAt`). Lowering beat `[Theory]` because per-case identity comes free and the emitter may not grow. | C# diff +2/−45 over two files, zero new C# files; estate 5,075→5,083 (+8); unit 3,193→3,186 (7 cases); 29 native projects all `ok:true`, `doc-query` 11/11; 30 `Assert.` in / 30 out; 4 mutations each failing exactly its own case |

**Durable findings (020).** The runner-capability verdicts and the estate-reach facts are in §3.7.

- The closing rule has two halves, re-measured every slice: (1) no C# compiler/tooling file remains a
  canonical assertion layer over N#-owned code, and (2) the required runner surface is N#-owned — "C# may
  only mechanically execute an N#-decided plan; N# must own result classification and stable output".
  Half (2) was discharged at 44, half (1) at 45 (slice 45).
- The bucket rule that decides (1): (a) canonical over an N#-owned SUBJECT; (b) retires with its C#-owned
  subject; (c) reaches an N#-owned type only as the harness's ROUTE; (d) names no N#-owned type. An
  N#-owned value used as an expected LABEL (an enum) is NOT a subject — that rule takes the crude
  "names an N#-owned type" reading of 214–224 down to 113–114 ("calls or `new`s one") and then to 30
  (slices 44, 45).
- The FINAL sharpening: an owned type's value must REACH an assertion (directly in an `Assert.` argument
  or through a local that carries it), and a local mutated in a scope inherits the owned types named in
  every enclosing scope HEADER. That asymmetry demotes `IlSdkToolchainTests.cs:126` to (c) while keeping
  `AstChildrenTests.cs:24`, whose subject reaches an assertion through a mutated set (slice 45).
- **The analyzer has TWO entry points and they are DIFFERENT ANSWERS.** `Analyze(unit)` has ZERO
  production callers (both live sites pass all four arguments), is handed no source text so it cannot
  MEASURE A TOKEN (all 23 anchor-length differences have `plain = 1`), never fills
  `ContextualHint`/`SourceSnippet`, and says `Variable 'x' is typed as 'string'…` with a suggestion where
  production says a bare `Type mismatch` and moves the content into `ActualType`/`ExpectedType`/
  `SourceSnippet`/`ContextualHint`. 73 of 82 deleted assertions in one slice drove an entry point nothing
  ships, and on 15 rows production's MESSAGE is the WORSE one. 40 of 282 claims are FALSE on the other
  route (slices 29, 30, 31, 32).
- The split is about the SENTENCE, never the VERDICT — where there is no diagnostic there is nothing to
  disagree about, which is the other half of the 40-false-claims finding (slices 32, 33, 34).
- **The same user-facing sentence often has MORE THAN ONE OWNER** and only measurement says which one a
  fixture reaches; contracts are now written so either owner moving is caught. `Method 'X' must be called
  or passed to a delegate` has two owners (`ErrorMessageBuilder.nl` on the production route,
  `AnalyzerReflectionCallReporter.nl` on the plain one) and NEITHER sentence was stated anywhere in the
  6,316-contract estate on either route (slices 31–36).
- **Absence claims are mostly vacuous unless controlled**: 34 of 35 in slice 30, 8 of 9 in slice 32 — the
  campaign's worst ratio. The answer is three instruments the C# had none of (the parse census, the pinned
  unit shape, an out-of-repo append sweep), after which slices 33–36 report zero non-movers across 327
  appended fixtures.
- The estate holds hand-written COPIES of production sentences that no code path feeds, so grepping
  contract text OVERSTATES what the estate pins (slice 30).
- `Compiler.dll` C# is INVISIBLE to the whole estate: one one-statement C# mutation moves 0 of 6,316 estate
  contracts and 72/299, 33/191 or 7/15 native ones — measured from both sides in five slices rather than
  asserted (slices 24–30).
- Classification rule, proved four separate times: classify a test by what its body NAMES, never by its
  method name or its position in the file. A name-based cut would have been wrong on seventeen of eighteen
  methods in `AnalyzerSemanticModelTests.cs` (slices 19, 21, 25–28).
- The split ladder, established one slice at a time: a file can be split across BOTH estates by subject
  (23); a file can have TWO subjects (24); a file with ONE subject too big for the ~700-line budget splits
  ACROSS SLICES by INSTRUMENT (26); and the SECOND half of a cross-slice split EXTENDS the project the
  first half created rather than adding a sibling (27).
- A cluster's risk lives in HOW IT BUILDS ITS INPUT, not in what its subject is about — this OVERTURNED
  slice 7's own warning that `Linter`/`Formatter` should be priced above their line counts:
  `LinterTests.cs` never constructs an AST, it is string-in / primitive-out (slice 8).
- Splitting successors BY SUBJECT (one contract file per production owner) is what makes coverage gaps
  visible — folding `DiagnosticCatalog` and `LinterBindingUsageCore` into `Linter.tests.nl` would have
  hidden that neither had ANY estate coverage anywhere (slice 8, recurring at 10 and 14).
- The deleted parser suite was almost entirely SILENT ABOUT POSITION: rows stating a `Line`, `Column`,
  `Span`, `NameLine` or `NameColumn` numbered 6, 7, **0** (over 998 lines and 260 assertions) and 7 across
  the four tranches — a parser that moved every member access, index, call, range, `new`, initializer and
  array literal one column right would have passed all 30 of slice 21's deleted tests. `Parse(source)`
  also DISCARDED `result.Errors`, so all 212 positive cases were structurally silent about clean parsing;
  the successors pin `PsCensus(source) == ""` first (slices 16–22).
- The `ParserTests.cs` campaign closed at slice 22: six tranches, 212 `[Fact]`s over 5,896 method lines
  into six estate contract files. With `ParserErrorTests.cs` the parser's whole C# assertion layer — 316
  xUnit cases, 8,044 lines — is N#.
- The `AnalyzerTests.cs` campaign closed at slice 36 and its three columns close exactly: the per-slice
  deletions sum to 13,451 lines, 816 methods and 565 `Assert.` — the file's whole opening census.
- Measured widening over byte-identical fixtures ran 5.5× to 47.5× (typically 9–14×), and the arc's
  headline pairs are 1,712 claim rows across the nine `AnalyzerTests.cs` slices and 95 blocks / 297 assert
  rows replacing 28 bodies / 95 rows in the finisher.
- A fact the deleted C# could not see is NOT automatically a fact nothing had recorded — sweep the sibling
  parity file first: slice 19's draft claimed seven new shape facts and five were already pinned by stage
  N+1c tranches 9c/10/11 (slice 19).
- Product findings pinned as measured rather than fixed (seven at slice 45 alone): a top-level `##` parses
  as a preprocessor declaration IN SILENCE and swallows every later diagnostic (`!! %%` = 4 errors,
  `## !! %%` = 0); `nlc tidy`'s JSON `ok` reports CLEANLINESS so exit 0 can carry `ok:false`; `nlc tidy
  --fix` deletes by BARE PREFIX and can take a used package with it; `nlc clean` deletes in LENGTH order,
  not depth order; `BatchQueryRunner.LoadRequests` distinguishes two exception types the shipped CLI does
  not; `nlc new`'s empty-output guard is structurally unreachable; only the `Program` arm of the `nlc new`
  text kernel branches on the template.
- Two shipped-product defects found by EXECUTING what the deleted tests only read:
  `docs/design/systems-samples/proofs/27-c-library-cli` aborts at exit 134 with `MarshalDirectiveException`
  because `[LibraryImport]` over a `ReadOnlySpan<byte>` is not marshalable on this emit path — invisible
  for the file's whole life because the C# read only METADATA; and 20 of 54 systems fixtures carry 22
  non-systems ERROR rows, two of which undermine their own method's claim (slices 40, 41).
- Structurally vacuous claims exist and only a control finds them: `nlc check --systems-report` CANNOT
  write to stderr at all (every `Console.Error` path in `CheckCommand.Execute` is gated on text mode), so a
  whole family of `Assert.True(IsNullOrWhiteSpace(stderr))` could not fail for its life; `nlc query perf`
  CAN, so that claim is KEPT (slices 40, 41, 42).
- The parser's `<error>` placeholder does not only leak into the MESSAGE — it SIZES THE UNDERLINE: ten of
  316 pinned rows are out of range and every one has `length == 7`; `NL903@1:65537+7` starts one column
  past the end of its own 65,536-character line (slices 37, 38).
- Three measured analyzer gaps were filed rather than papered over: the analyzer never reports an undefined
  TYPE NAME in a declaration position (five probes all silent; it surfaces only as an `NL202` naming the
  phantom type) — **WITHDRAWN, see §5: all five probes spelled `Missing`, which IS `System.Reflection.Missing`,
  so none of them tested the claim**; one undefined `out` argument is reported FOUR times over two positions;
  and the two sentence-builders disagree on plural agreement for `NL402` and on whether an over-defaulted call
  states its argument RANGE (slices 34, 35, 36).
- Two facts about the language the migration surfaced and pinned: `var x = 5` IS C# AND NOT N# (the parser
  reads `var` as an `IdentifierExpression` statement and `x = 5` as a separate assignment, so nearly every
  fixture has twice the statements its author intended), and a BODILESS positional record is a PARSE
  ERROR, so two deleted `AssertNoErrors` fixtures proved NOTHING (slices 25, 29).
- The `enum Status: decimal` refusal is the ONLY corpus diagnostic with a null `HumanExplanation`, and
  since `HumanExplanation` alone selects the renderer, it is the one parser diagnostic a developer meets in
  RUST style while every other one is Elm — a live user-visible inconsistency, now stated (slices 13, 16).
- The "top 25" diagnostic golden suite holds TWENTY-FOUR diagnostics (5 parser / 9 analyzer / 10 linter)
  and the shipped fixture's own first line has said `24 groups, 24 diagnostics` since check-in; PINNED, not
  corrected, because renaming means choosing a 25th diagnostic — a product-content decision (slice 14).
- The 50 deleted files each carry a `removed` ratchet row, so the deletion record is ENFORCED rather than
  narrated, and that is what keeps `epochPathFingerprint`/`epochFactFingerprint`/`epochFileCount`
  unchanged (slices 36–45).

### 4.4 Task 019 — the tooling burn-down (complete; `DocQuery.cs` deleted at `dc2c4ae20`; box CHECKED)

Outcome: the arc opened at `0d55966e8` over six C# files totalling 7,739 lines / 6,892 non-blank / 341
member extents summing 7,257, and closes at 520 / 442 / 55 / 382 across three — a −93.3% cut over 22
slices, every deleted line's behaviour re-owned in N# and proved by two-sided differential rather than by
inspection. FOUR of the seven listed files are DELETED WHOLE with zero insertions (`Linter.cs`,
`Formatter.cs`, `DocQuery.cs`, `NullabilityMetadata.cs`); THREE are reviewed non-growing hosts. ZERO
toolset repins across slices 1–12; the `System.Xml.Linq` catalog was the arc's one two-stage boundary
(`9b0dd2388`). Slice 21 committed at `e6aaf57cd`.

| slice id | commit(s) | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| 019 slice 22 stage 2 | `dc2c4ae20` (landed); target recorded at tip `9b0dd2388` | `DocQuery.cs` 443 → 0, DELETED (`git diff --numstat -- '*.cs'` = added=0 deleted=443) → `DocQuery.nl` 633 lines in BootstrapServices, same name/namespace/3 public signatures; `BatchQueryRunner.cs`, `QueryCommand.cs`, `tests/DocQueryTests.cs` byte-unchanged | The deletion arm is decided by measuring the untouched file first: whole-file closure `n=19 lines=390`, ESCAPES TO (0), ENTERED FROM (0), and every public-signature type already N# in the same namespace — no cycle to route around, so deletion not host | Arc 7,739 → 520 lines (−93.3%) over 22 slices; 4 of 7 files deleted; gate 109 steps 21m34s |
| 019 slice 22 stage 1 | `9b0dd2388` | No C# moved. Five `.nl` files publish the `System.Xml.Linq` catalog surface: `ColumnarExternalBindingPlans.nl` (7 type rows + 2 static + 4 instance call rows), `ColumnarRuntimeInstanceMemberResolver.nl` (6 property rows), `AnalyzerImports.nl`, `ExternalAssemblyScan.nl` (26→27), new `ColumnarXmlLinqCatalog.tests.nl` 393 lines | An IL member census over `DocQuery`'s own compiled bodies corrected the source-derived brief three times: a SEVENTH type (`XContainer`) no source line spells, `XName.op_Implicit` not `Get`, and real signature crossings. A source grep cannot see the compiler's overload choice | 146 insertions / 2 deletions; contracts 5,062 → 5,075 (+13); 15 oracle legs 0 diffs; gate 109 steps 35m23s |
| 019 slice 21 | `e6aaf57cd` | `CodeIntelligenceService.cs` 578 → 153 (−432, −74.7%), `CompletionEngine.cs` 109 → 96; dead carrier `ProjectSnapshot.SharedAnalyzer` deleted at 4 construction sites; `ProjectSnapshot` moved whole → `ProjectSnapshot.nl`, `CodeIntelligenceNavigation.nl`, `CodeIntelligenceQueries.nl` | `Dictionary<K,V>` does NOT widen to `IReadOnlyDictionary<K,V>` in any position while `List<T>` widens to `IReadOnlyList<T>` in all of them: a read-only dictionary can be RECEIVED by N# and never CREATED by it. That asymmetry keeps `ProjectSnapshot` out of reach of `.tests.nl` | LSP oracle 40,386 rows/side 0 diffs; partition POLICY=0 vs control 23 extents/430 lines; unit 3,192; gate PARTIAL (another session's feed) |
| 019 slice 20 | `e7c7864e4` | `Formatter.cs` 821 → 0, DELETED (821 deletions, ZERO insertions) → `Formatter.nl` 913 lines / 28 public members + 654-line contracts; `Program.cs`:699, `DocumentFormattingHandler.cs`:51, `PlaygroundCompiler.cs`:87 and `tests/FormatterTests.cs` byte-unchanged | An N#-emitted optional parameter IS optional to C# (emitter writes `ParameterAttributes.Optional\|HasDefault` + the constant) — that is what makes a whole-file deletion possible rather than a host. The converse still fails: an N# call site may not omit one | Differential 3,219 rows/side 0 diffs; non-vacuity control 2,507 differing rows; contracts +69 → 5,022; gate 108 steps 27m50s |
| 019 slice 19 | `b35754e6d` | `Formatter.cs` 2,134 → 821 (−1,313, −61.5%); the whole body walk (15 members / 1,302 lines, 83 type-dispatch arms + 12 `is`-patterns) → `FormatterWalk.nl` 1,790 lines + 848-line contracts; the 35 added C# lines are all `_walk.` calls, the field and the ctor line | State is BORROWED, not owned: a third build giving the walk its OWN `FormatterWalkState` compiles, type-checks and passes the structural section but reports 384 differing behavioural rows. A declaration formatter and a statement arm are one walk at two depths | Differential 3,811 rows, 1 declared divergence (`InvalidCastException` message); contracts 4,878 → 4,953; gate 108 steps 27m41s |
| 019 slice 18 | `2c260c435` | `Formatter.cs` 2,252 → 2,134 (net −118); `FormatTypeReference`, `FormatModifiers`/`ShouldPreserveExplicitCasingVisibility` and the `allow` family (6 members / 112 lines, 14 arms) → `FormatterSyntaxText.nl` 348 lines + 250-line contracts; the 44 added lines are 44 owner calls | The estate already contained both names in N# and NEITHER is the same function: routing into `TypeReferenceFacts.GetDisplayName` diverges on 6 of 33 shapes, and `CodeIntelligenceDisplayText.FormatModifiers` emits `pub`/`priv`. Same name, same argument, different question | Differential 3,737 rows/side 0 diffs; contracts 4,848 → 4,878 (+30); gate 108 steps 27m39s |
| 019 slice 17 | `2642cd173` | `Formatter.cs` 2,302 → 2,252 (net −50); all six instance fields and three state-only members → `FormatterWalkState.nl` 224 lines + `FormatterPositionSnapshot` + 374-line contracts; the 212 added C# lines are 194 `_state.` calls + 17 doc lines + 1 re-indent | The inherited field census was FALSE about the most-written field: `nl91-fields.py` cannot see `++`, so `_indent` (76 writes across 20 members) was called read-only. Following that brief would have built a carrier that unblocks nothing — every arm pushes and pops the depth | Differential 4,725 rows/side 0 diffs; non-vacuity control 14 differing rows; contracts 4,819 → 4,848; gate 108 steps 27m41s |
| 019 slice 16 | `007ce12bc` | `CodeIntelligenceService.cs` 889 → 578 (−311; `git diff` +14/−325); the 13 type-info resolvers (305 lines, 76 type-dispatch arms + 5 `is`-patterns) → `CodeIntelligenceTypeResolution.nl` 805 lines + 560-line contracts, 15 public statics for 13 C# members | The C# was hiding a nine-arm duplication in plain sight: `TryGetTypeInfoFromDeclaration` and `FindNamedTypeInfo` spelled the same nine type arms twice, differing only in three VALUE arms. A mechanical port is the moment to ask whether the two things being ported are one thing | Differential 713 rows/side 0 diffs; LSP oracle 40,387 lines 0 diffs; contracts 4,796 → 4,819; gate 108 steps 27m13s |
| 019 slice 15 stage 2 | `27a5df665` | `CodeIntelligenceService.cs` 1,010 → 889 (−121; +16/−137); `GetSourceText`, `ToDiagnosticResult(CompilerError,…)` and the 3 reference-result builders → `CodeIntelligenceReferenceResults.nl` 69 lines + `CodeIntelligenceSourceDoor.nl` widened (11 → 12 members); stage 1's deliberate concrete-dictionary twin `CodeIntelligenceDiagnostics.SourceTextIn` DELETED | The analyser and the emitter are two catalogs: stage 1 proved the emitter row by execution and the very first stage-2 probe still failed because `AnalyzerAssignabilityFacts` had no `IReadOnlyList <- List` twin for dictionaries. A type that emits perfectly can still be unassignable | Differential 3,163 rows/side 0 diffs; contracts 4,788 → 4,796; 4 materialisations deleted from the LSP publish path; gate 108 steps 27m15s |
| 019 slice 15 stage 1 | `27a5df665` (target recorded at `19c78c7d2`) | `CodeIntelligenceService.cs` 1,166 → 1,010 (−156); implementors territory + diagnostics family (8 members / 191 extent lines) → `CodeIntelligenceImplementors.nl` 90 + `CodeIntelligenceDiagnostics.nl` 181 + 542 contract lines. PLUS the `IReadOnlyDictionary<K,V>` catalog surface published across `ColumnarIlEmitter.cs` (+51) and four `.nl` owners | A catalog row is FIVE rows until the sweep says otherwise (slice 48's `char.IsLower` sweep found one owner; this one found one C# and four N#), and the `.nl` halves cannot spell `typeof(IReadOnlyDictionary<…>)` because the pinned toolset compiles them — `Type.GetType` by name is the only route | Differential 203 rows/side 0 diffs; contracts 4,768 → 4,788; emitter 21,471 → 21,522 (epoch ceiling 21,723 intact); gate 108 steps 26m34s |
| 019 slice 14 | `19c78c7d2` | `CodeIntelligenceService.cs` 1,618 → 1,166 (−452; `git diff` +8/−460); declaration projectors + call-site collector + `GetCallGraph`'s 74-line body (7 members / 381 lines) → `CodeIntelligenceDeclarationProjection.nl` 342 + `CodeIntelligenceCallGraph.nl` 306 + 869 contract lines; `GetCallGraph` survives as a 12-line driver | `query call-graph --name X` is silently unparsed (the selector is `--function`) and answers the UNFILTERED graph — slice 13's oracle used it, so the function arm, the callers list and the truncation arithmetic had never been compared at all. Check that what answered is what you ASKED | Differential 145 rows/side 0 diffs; LSP oracle 40,386 lines 0 diffs; contracts 4,727 → 4,768; gate 108 steps 30m29s |
| 019 slice 13 | `04bc0d021` | `CodeIntelligenceService.cs` 1,897 → 1,618 (−279; +229/−388); 20 of the 21-member display/position family → `CodeIntelligenceSourceDoor.nl` 209 + `CodeIntelligenceDisplayText.nl` 400 + 450 contract lines; `LintCommand.cs` 202 → 199 as its pass-through dissolved; `GetSourceText` stayed, walled | The catalog wall is an INTERFACE, not a shape: `IReadOnlyDictionary<string,string>` declines as a static parameter at `emit.declaration.method-param` while `Dictionary<string,string>` resolves. One more probe turned "dictionaries don't cross" into a routed-around wall with no repin | Differential 519 rows/side 0 diffs; live-tree check 285 → 272, BELOW the inherited baseline; contracts 4,682 → 4,727; gate 108 steps 33m40s |
| 019 slice 12 | `10da4c520` | `src/NSharpLang.Compiler/Linter.cs` DELETED WHOLE — 197/177, all 14 extents/165 (`LintVisitor` declaration walk + the public `Linter`) → N# `Linter.nl` (282) + `Linter.tests.nl` (467) in `NSharpLang.Compiler.BootstrapServices`, same namespace `NSharpLang.Compiler`; 6 production consumers and 17 C# test call sites bind with ZERO source change | Closure has a second half: a FILE can be deleted rather than reduced to a host when every type in its public signature is already N#-owned (87.1). N# emits optional params as `opt=True hasdef=True def=null`, which is why 23 call sites did not move (87.2) | `Linter.cs` 984→0 over 3 slices; arc surface 5,025/4,491/206/4,707, −35.1%; contracts 4,682; gate 27m01s, 108 steps |
| 019 slice 11 | `2d89e4b7e` | `Linter.cs`'s whole walker SCC — `VisitFunction` 59, `VisitStatement` 209, `VisitExpression` 34, `VisitExpressionInternal` 70, `VisitChildExpressions` 7 (379) + the 3 recursion-guard fields → N# `LinterWalk.nl` (576) / `LinterWalk.tests.nl` (725); `LintVisitor` keeps declarations only | The inherited 111-line brief was OVERTURNED by executable closure: `{VisitExpression,…}` escapes to `VisitStatement`, so the smallest closed cut is the 379-line SCC. A callback a C# extraction introduced is not a language boundary (86.7) | 584→197 (−66.3%), extents 21→14/165; 963 behavioural rows byte-identical md5 `2f4ad5cb85e4…`; contracts 4,649 |
| 019 slice 10 | `3e2bec5a3` | 19 of 22 `LintVisitor` fields, 19 extents deleted whole (249 lines) and the moved halves of 3 more → N# `LinterWalkState.nl` (569) / tests (703); the reporting spine (`AddDiagnostic`, `Report`, `SourceLine`, `FindTokenColumn`, suppression) is now internal — C# can no longer add a diagnostic | The field inventory was taken by execution (`nl85-fields.py`), making carrier-vs-arm a measured partition: the 3 guard fields touched by `VisitExpression` ALONE stay with that arm. The three save/restore idioms disagree on the exception path and are reproduced exactly | 984→584, extents 58→21 summing 910→545; slice adds NO C# but one field line; contracts 4,596; unit suite unmoved 3,192 |
| 019 slice 9 | `da2688e4d` | 6 `Linter.cs` extents (229) + LSP `SignatureHelpHandler.IsValidIdentifier` (25) and `CompletionHandler.IsIdentifierPart` (4) = 258/8 extents → new `IdentifierText.nl`, `LinterInterpolationScan.nl`, `LinterNullCheckPolicy.nl`, `LinterShadowedVariable.nl`, plus `LinterTypeReferenceName` into `LinterMissingImport.nl` | The estate carried EIGHT production identifier-text predicates, not the brief's five — found by sweeping, not by trusting the list. The ninth (`DiagnosticGoldenTests.IsIdentifierPart`) is deliberately LEFT: an independent oracle must stay independent | `Linter.cs` 1,178→984; SignatureHelpHandler 548→522; CompletionHandler 705→700; 2,176 rows, 17 declared diffs; contracts 4,546 |
| 019 slice 8 | `f991104a0` | `ContainsParserErrorPlaceholder` 55, `IsValidIdentifier` 18, `GetBaseTypeName` 13 deleted whole; `CheckMissingImport` 55→14 and `CheckMissingImportForType` 53→18 → `LinterMissingImport.nl` (241) carrying both NL002 tables + `LinterTypeReferenceName.Base`; neither NL002 arm survived as a table | Two of the three predicates needed NO new owner and the verdict came by execution: `AnalyzerDeclarationPolicy.IsValidIdentifier` is an EXACT twin (65/65); `AnalyzerParserErrorPlaceholders.ContainsInExpression` is a STRICT SUPERSET with 9 named divergences, reachability ZERO on real sources | 1,340→1,178 (−12.1%); differential 2,836 rows md5 `491b5098838c…`; 8 spurious NL001 squiggles disappear in the LSP; contracts 4,473 |
| 019 slice 7 | `c3f9c14f3` | The two known-namespace tables — `_knownNamespaceTypes`/`BuildKnownNamespaceTypes` 145, `_knownNamespaceMembers`/`BuildKnownNamespaceMembers` 89 (238) — and `CheckUnusedImports`'s namespace arm → `LinterNamespaceImportUsage.nl` (148), the twin of the already-N# file arm; NL010 now has no C# policy left | The `HashSet` became per-namespace ARRAY funcs on purpose: membership is the only question ever asked, and rebuilding two dictionaries per lint is work the shape does not need. "Absent from the table" and "empty row" encode the same state — sound only because no row is empty, which is asserted | 1,611→1,340 (−16.8%), extents 65→61/1,267; 7,726 rows md5 `15bf90842747…`; tables 112 types over 10 namespaces + 66 LINQ members |
| 019 reconciliation (inside slice 7) | `c3f9c14f3` / `f8f512918` | No ownership move. The tip moved mid-slice because a concurrent session landed THIS slice's own filed chip, `f8f512918` "Fix pre-existing NL010/NL202 errors in `CompletionReceiverFacts.nl`" (one `.nl` file, no manifest row) | A tip that moves mid-slice is run down, not re-run: the base worktree was rebased onto `f8f512918`, its CLI and base grid side rebuilt, and EVERY tip-sensitive proof re-run. The 9 frozen-snapshot oracles are unaffected by construction | live-tree oracle `eb900a30… count=288` → `cdcdb677… count=285`; IL transcript 1,573/`eb430931…` → 1,557/`1ff6a379…` |
| 019 slice 6 | `f10eb1274` | 23 `DocQuery.cs` extents + 6 fields (270 lines) → `DocQueryReflectionFacts.nl` (252) and `DocQueryTypeIndex.nl` (246); THREE pure relays simply END (call sites now name `DocQueryKernels` directly); both reflection-door tests in `tests/DocQueryTests.cs` migrate as native contracts | `DocQuery.cs` is NOT a zero-policy host and every surviving line is behind a MEASURED wall: `nl81-wallreach.py` reports WALLED 9/142, DOWNSTREAM 12/258, FIELD 2/2, UNEXPLAINED 0. `System.Xml.Linq` is a total wall at the DECLARATION boundary, so no traversal half exists to move | 740→446 (−39.7%), extents 51→23/402; unit suite 3,194→3,192 (exactly the 2 migrated tests); 2,638 rows md5 `f77c825fb0dd…` |
| 019 slice 5 | `5d4a204bc` | `AstToJson` 21, `AstValueToJson` 55, `JsonOptions` 8, `NormalizePath` 1, `SchemaVersion` 1 (86) die whole → `OutputFormatterAstJsonKernels.nl` (170); the anonymous C# tuple becomes the N#-owned `AstJsonUnit`; `QueryCommand.cs` 1,085→1,084 (moved OFF its epoch ceiling) | `OutputFormatter.cs` CLOSES as a reviewed zero-policy host — partition `UNCLASSIFIED=0, POLICY=0`, non-vacuous because the same rule on the pre-cut file reports `POLICY=2`. Deleting it whole is a 163-site façade rename, not an ownership question | 378→271 (−28.3%), extents 43→38/206; MetadataToken sort reorders 477,032 of 716,042 rows (66.6%), `tokenTies=0`; 217 rows md5 `c965494 97a7c…` |
| 019 slice 4 | `be95ec85e` | 17 extents over SIX families (position 28, receiver text 39, declared-member resolution 68, identifier answer 80, member-access answer 71, typed-receiver answer 45) → `CompletionReceiverFacts.nl` (NEW 352) + `CompletionDeclarationFacts.nl` +139 + `CompletionEngineKernels.nl` +145; `AstNodeFinder.cs` unchanged — its single member is already an N# relay | `CompletionEngine.cs` CLOSES as a reviewed zero-policy host; delete-whole is blocked by ONE measured fact — `ProjectSnapshot` is declared at `CodeIntelligenceService.cs` :1851, a C# type `BootstrapServices` cannot reference, and 7 production + 23 test sites pass one | 458→109 (−76.2%, 86.5% below the 805 epoch), extents 21→4/81; 1,352 rows md5 `3a92896788 72…`; keywords 43=43, modifiers 12=12, primitives 16=16 |
| 019 slice 3 | `294035b7c` | Dead pair `ResolveTypeReferenceToTypeInfo` 16 + `FlattenUnionTypeReference` 15 DELETED with no N# work; receiver classification (`GetMemberFilter` 6, `IsStaticTypeReceiver` 11, `ResolveLiteralReceiverType` 6, `IsStringLiteralReceiver` 8 = 31) → existing `CompletionReflectionFacts.nl` (370→418) | The "dead" pair was a STALE WEAKER FORK of the live `CodeIntelligenceService` pair — 5 of 24 `TypeReference` shapes DIVERGE, so deleting it removed a trap rather than a copy. `OutputFormatter`'s perf-report→JSON family is RETIRED: 57 scored lines that are already N# relays | 526→458 (−12.9%), extents 27→21/414; dead sweep DEAD 1→0 over 1,033 files, DETACHED 53; 1,404 cells md5 `a0284e26e86a…` |
| 019 slice 2 | `228081146` | `TryGetCompletionReflectionType` 66, `GetReflectionTypeArgumentOrObject` 25, `BuildReflectionMemberItems` 55 (146) + the driver's 4-line `BindingFlags` ternary + `private enum MemberFilter` → `CompletionReflectionFacts.nl` (NEW, 371) with the enum as N# `CompletionMemberFilter` | The move found three LIVE crashes the C# carried: `Nullable<string>` throws ArgumentException, a live definition closed over an MLC argument answers a `TypeBuilderInstantiation` whose `GetMethods` throws, and a null `Type` NREs. All become declines via the estate's existing `IsPoisonedMixedInstantiation` | 678→526 (−22.4%), extents 30→27/476; 1,193 cells, 1,176 byte-identical, 17 declared divergences, 0 work-side faults; contracts 4,328 |
| 019 slice 1 | `0d55966e8` | 10 extents / 117 lines ("what a completion item says") + the cascade `CodeIntelligenceService.FormatTypeReferencePublic` → `CompletionDeclarationFacts.nl` +102, `CompletionTypeTextFacts.nl` (NEW 154), `AnalyzerCallableReferenceFacts.nl` +3; two CALLER-LESS duplicates deleted with no N# work | The inherited brief undercounted surviving duplicates by three. `FormatClrType` is NOT a duplicate of `FormatClrTypeName` (FullName over 8 types vs simple-name aliasing) — folding them would be a silent behaviour change, so it moves verbatim and the difference is pinned by contract | CompletionEngine 805→678 (−15.8%); CIS 1,903→1,897; arc opens at 6 files, 7,739/6,892/341/7,257; 2,678 cells md5 `af01e4393f74…` |

Short notes on the same three slices, recorded in the 020 region:

| slice id | commit(s) | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| 019 slice 22 stage 2 (short note) | `dc2c4ae20` (landed) | `DocQuery.cs` DELETED — the whole file, 19 members and 390 extent lines, into one 633-line N# owner that keeps the name, the namespace and every public signature | The three consumers never learned it moved. Four language walls met in the move and ALL FOUR routed without a catalog row. | 19 members / 390 extent lines → one 633-line N# owner |
| 019 slice 22 stage 1 (short note) | `9b0dd2388` (landed) | The `System.Xml.Linq` catalog surface published for ZERO lines of C#: 14 members and 9 type shapes across THREE halves — the analyser's namespace table, the emitter's plan/type catalog, and the emitter's own assembly scan, in `.nl` only | The surface was enumerated from `DocQuery`'s COMPILED bodies by an IL census rather than from the namespace — the namespace would have over-published. | 14 members / 9 type shapes / 13 executable contracts, plus a probe that emits and runs |
| 019 slice 21 (short note) | `e6aaf57cd` (landed) | The dead carrier `ProjectSnapshot` plus the whole query and navigation surface: 25 C# members and 432 lines into three N# owners | A name-based census could NOT see the dead property, because `MultiFileCompiler` declares a `SharedAnalyzer` too and the two members share one name — it took a RECEIVER-TYPED IL census over 170,633 method bodies in 62 freshly-built assemblies to tell them apart. | 25 members / 432 lines → 3 N# owners; 170,633 method bodies / 62 assemblies censused |

**Durable findings (019).** The deletion-vs-host criterion and the estate's position in the dependency
graph are in §3.6.

- The closure question has TWO halves and only the second decides deletion-vs-host: escape analysis says
  whether a SET of members can move; whether a FILE can be DELETED is the separate, equally mechanical
  question "is every type in its public signature already N#-owned?" (slice 12, finding 87.1).
- A brief's line count is a hypothesis until the closure is run: the inherited 111-line expression
  sub-territory measured at 379 (the whole SCC), and the same tool overturned the brief's other
  instruction in the same run (slice 11).
- A callback a C# extraction introduced is not a language boundary: `VisitWithTypeMemberScope`'s `Action`
  was marked immovable in slice 10 and dissolved in slice 12 — once its three callers are N# each writes
  its own `try/finally`, and the dissolution costs exactly three copies (slices 11, 12).
- State is BORROWED, not owned: `Formatter` constructs the one `FormatterWalkState` and hands it to
  `FormatterWalk`, because a declaration formatter and a statement arm are ONE walk at two depths. The
  third build that gave the walk its OWN state compiles, type-checks and reports 384 differing behavioural
  rows (slices 19, 20).
- **Same name, same argument, different question.** The estate already contained
  `TypeReferenceFacts.GetDisplayName` and `CodeIntelligenceDisplayText.FormatModifiers`, and neither is the
  formatter's function: routing into the first diverges on 6 of 33 shapes and the second emits `pub`/`priv`.
  "Consolidating" would have changed what `nlc format` emits for every function type (slice 18).
- A same-named twin in the estate may be WEAKER, and only reading both bodies tells them apart: slice 3
  found a stale weaker FORK (5 of 24 `TypeReference` shapes diverge — deleting it removed a TRAP, not a
  copy), slice 4 a live weaker NAMESAKE, slice 8 an EXACT twin (65/65) and a STRICT SUPERSET with 9 named
  divergences and reachability ZERO on real sources.
- The C# was hiding a nine-arm duplication in plain sight: `TryGetTypeInfoFromDeclaration` and
  `FindNamedTypeInfo` spelled the same nine type arms twice, differing only in three VALUE arms — a
  mechanical port is the moment to ask whether the two things being ported are one thing (slice 16).
- The inherited field census was FALSE about the most-written field: the instrument cannot see `++`, so
  `_indent` (76 writes across 20 members) was called read-only, and following that brief would have built a
  carrier that unblocks nothing (slice 17).
- **A catalog row is FIVE rows until the sweep says otherwise** (one C# owner and four N#), the analyser
  and the emitter are two separate catalogs, and the emitter's own external assembly SCAN is a THIRD —
  publishing one publishes neither of the others, and the missing scan row makes the decline SILENT
  (slices 15-1, 15-2, 22-1; findings 90.4, 90.8, 98.1).
- An IL member census over compiled bodies is required where a source grep will lie: it corrected the
  `System.Xml.Linq` brief three times, and a receiver-typed IL census over 170,633 bodies in 62 assemblies
  is what told two same-named `SharedAnalyzer` members apart (slices 21, 22-1).
- A 0-diff live oracle can be 0-diff because its CORPUS cannot ask the question: the standing LSP corpus
  parses clean by design and answered `diagnostics` twice while slice 15 moved the whole diagnostics
  family. The fix — a deliberately-WRONG second corpus — is now a standing artefact (finding 90.1).
- `query call-graph --name X` is silently unparsed (the selector is `--function`) and answers the
  UNFILTERED graph, so slice 13's oracle had never compared the function arm, the callers list or the
  truncation arithmetic. Check that what answered is what you ASKED (slice 14).
- POLICY = 0 by executable partition is the terminal-host criterion, always with a non-vacuity control on
  the pre-cut file; a second instrument (`nl99-policycensus.py`, counting LOOP/PROJECTION/SWITCH/BUILD
  marks over blanked text) exists specifically so the first can be falsified (slices 4, 5, 22-2).
- Every slice ships a THIRD BUILD embodying the mistake it could have made — own-state formatter walk 384
  differing rows, own-state formatter 2,507, dropped blank-line guard 14, routing into `TypeReferenceFacts`
  13, disabled `TargetInvocationException` unwrap 36. A 0-diff result is a measurement only when the
  control says the harness can see (slices 15-1, 17–20).
- `DocQuery.cs` closed as a WALLED host, not a closed one, with the wall recorded by rule
  (`WALLED 9/142, DOWNSTREAM 12/258, FIELD 2/2, UNEXPLAINED 0`) — and the wall was then lifted by the
  catalog slice, which is what made the whole-file deletion available (slices 6, 22).
- `DocQuery`'s whole-file closure was MEASURED before the first edit and it said DELETE: `SET n=19
  lines=390`, ESCAPES TO (0), ENTERED FROM (0), zero multi-member SCCs, every public-signature type already
  N# in the same namespace (slice 22-2).
- The way past a catalog wall is to MOVE THE BOUNDARY, not to probe the type: slice 14 designed out a
  PARAMETER (making the call-graph accumulator N#-internal) and slice 15 designed out a CALL (letting the
  N# owner carry its own door over the concrete dictionary the caller had already materialised).
- The linter walkers were a multi-slice arc refused as a sub-slice three times; the order actually taken is
  carrier (10) → walker SCC (11) → declarations + entry + file deletion (12), and every arm mutated
  `LintVisitor`'s privates in place so moving one without the carrier needs a callback the mandate forbids
  (slices 7–12).
- Things that were prose, a coincidence, dead or measurably vacuous were turned into CONTRACTS rather than
  tidied away: `AddDiagnostic`'s undecidable span fork, NL004's `var needsAwait = true; if (needsAwait)`,
  NL020's dead first disjunct, NL016's unobservable partition, the linter's guard being a STACK not a
  visited-set, and `Visit`'s globally vacuous unused-variable check (slices 9–12).
- The `HashSet` became per-namespace ARRAY funcs on purpose: membership is the only question ever asked,
  and "absent from the table" and "empty row" encode the same state — sound only because no row is empty,
  which is asserted (slice 7).
- `.Cast<T>()` has no N# spelling and the faithful replacement is `as` plus a THROW on null — an `as` plus
  a null-SKIP would silently drop a subtree and produce false NL001/NL010 (slice 11).
- **What the arc left open**: the `Dictionary<K,V> → IReadOnlyDictionary<K,V>` widening (020's first
  blocker, root-caused and closed in 020/10-1); four measured repin candidates nobody took (`typeof` over a
  static-class operand, a second typed `catch`, `.Value` shadowing on a nullable-annotated receiver,
  `Dictionary.Keys` as a walked sequence); two pre-existing formatter defects filed and NOT fixed inside an
  ownership slice (no file containing a `switch`, and no file containing an INDEXER, can be formatted); and
  a second `System.Xml.Linq` consumer out of scope, `src/NSharpLang.Cli/CompilationReferenceResolver.cs`.

### 4.5 Task 018 — the systems-analyzer policy burn-down (closed at `554174624`; box CHECKED)

Outcome: `Performance/SystemsAnalyzer.cs` 2,390 → 1,160 lines (−51.5%) over eight slices, from epoch
`dae23a74d` to `554174624`, with twenty systems N# owners / 3,581 lines and contracts 3,890 → 4,296. The
task closed on its criterion's SECOND arm — a reviewed zero-policy mechanical host with
`grep -c NSYS = 0`, `UNCLASSIFIED = 0` and `MISMATCHED = 0` — because deletion was never available.

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| 018 slice 8 (F18 + zero-policy host review; closes task 018's checkbox) | `554174624` (baseline `a9373c0b4`) | `SystemsAnalyzer.cs` 1,241→1,160 (non-blank 1,139→1,065; 104→100 extents; +47/−128). All 26 NSYS arms in `AnalyzeFunction`/`WalkStatement`/`WalkExpression`/`WalkCall` moved out; `AddHotFinding` + `AddFindingForPolicy` lost every caller and died; `WalkContext._allowStack`/`PushAllows`/`PopAllows`/`IsAllowed`/`ContainsEffect` → new N# `SystemsAllowStack` in `SystemsAttributePolicy.nl`. +470 N# lines on five owners: new `SystemsConstructPolicy.nl` (124, 13 arms), `SystemsAttributePolicy.nl` +178 (5), `SystemsGuardPolicy.nl` +75 (new `class SystemsTrapPolicy`, 3), `SystemsCalleePolicy.nl` +54 (4), `SystemsHotSummaryPolicy.nl` +39 (1) | Deletion of the C# host was never available — the `MultiFileCompiler` seam consumes `Analyze` and no N# type can host a walk that re-enters the analyzer's own semantic models — so 018 closed on its SECOND arm, a reviewed zero-policy mechanical host: `UNCLASSIFIED = 0`, `NSYS = 0`, `MISMATCHED = 0`. The completion assertion is a ZERO, not a line count | estate 2,390→1,160 (−51.5%, 8 slices); contracts 4,239→4,296; 20 N# owners / 3,581 lines; gate 16 steps 20m54s |
| 018 slice 7 (F4 + F12 + last of F1) | `a9373c0b4` (baseline `0f82c8fa8`) | 26 C# extents die whole, 313 extent lines, nothing becomes a relay: F4's eleven (`ValidateFunctionLevelAllows` 39, `AttributeString` 6, `Unquote` 2, plus the nested `AttributeSet` type entire = 95), F12's two (`ApplyBufferMemoryCopyFacts` 19, `ApplyHotSummary` 85), F1's thirteen guard members (114). `SystemsAnalyzer.cs` 1,590→1,241 (+39/−388). Three new N# owners: `SystemsAttributePolicy.nl` (260), `SystemsHotSummaryPolicy.nl` (162), `SystemsGuardPolicy.nl` (402) | `AttributeSet` is the first NESTED TYPE in the file to move whole (2 type-touchers, own closure 11 members / 57 lines, zero out-edges, all element types already N#). The seventeen-family inventory was INCOMPLETE: it scored MEMBERS, so it never named the 26 reporting ARMS living inside four walk members — F18 | largest cut of the arc: −349 lines, −22.0%, 48.1% below epoch; contracts 4,151→4,239 (+88 contracts, 1,223 lines); 82,557 differential cells, 0 mismatches |
| 018 slice 6 (F11 + F13) | `0f82c8fa8` (baseline `037482e45`) | `CheckIgnoredResult` (22), `ReportCalleePolicyViolations` (26), `AddUnknownExternalCall` (51) die whole = 99 lines; 5 call sites become 5 direct routes. `SystemsAnalyzer.cs` 1,674→1,590 (+27/−111). One new owner `SystemsCalleePolicy.nl` (201 lines, ctor + 7 members) with the `unknownExternalCalls` setting read once in its own `BeginAnalysis` | `MergeDeclaredCalleeSummaries` looks like a 15-line member but its transitive closure is 118 members / 1,402 lines — THE WHOLE FILE — through `AnalyzeFunction` re-entrancy. It is a DRIVER, not a rule: leave it, take its policy, let it become a zero-policy loop. F13 splits on that number | −84 (−5.0%, 33.5% since epoch); contracts 4,116→4,151, green first run; 4,320 differential cells 0 mismatches; gate 20m31s |
| 018 slice 5 (F15 + F14) | `037482e45` (baseline `d185399e9`) | `CheckRefLikeFields` (22), `CheckFunctionSurface` (60), `CheckPoolBalance` (19), `CheckResourceBalance` (19) die whole = 120 lines; 5 call sites routed. `SystemsAnalyzer.cs` 1,794→1,674 (+9/−129). Two new owners: `SystemsSurfacePolicy.nl` (152) and `SystemsBalancePolicy.nl` (97). Only C# added: 2 fields + 2 ctor assignments | The brief's MEMBERSHIP was overturned: `CheckIgnoredResult`'s closure is 28 members / 259 lines because it calls `TryResolveDeclaredCallee` and drags in all of F9 — its subject is a RESOLVED CALLEE, so it belongs to F13, not F15. `CheckRefLikeFields` (closure 6 members / 27 lines, tightest in the file) took its place; the line total stayed 120 | −120 (−6.7%, 29.9% since epoch); contracts 4,072→4,116; 1,760 cells 0 mismatches; 28 fixtures, 69 findings / 7 codes |
| 018 slice 4 (F8, the finding sink) | `d185399e9` (baseline `3e5497e5e`) | `AddTypeFinding` (27) and the DEAD 7-parameter `AddFinding` (9) die whole; the family 119→44 over 7→5 extents; `IsAuditMode` and the `_findings` field die; `IsSystemsProfile`/`EffectiveMode` become one-line routes. New owner `SystemsFindingSink.nl` (305 lines, 24 members) holds the findings list, both severity downgrades, both policy labels, both call-path compositions, the counts, the AOT verdict and the order. `SystemsAnalyzer.cs` 1,873→1,794 | THERE IS NO DEDUPE and there never was — the brief asserted `AddFinding` "also DEDUPLICATES"; both producers `Add` unconditionally. What is observable is the STABLE sort (file OrdinalIgnoreCase, line, column) and two call-path compositions. `AnalyzeFunction` is re-entrant, so the subject cannot be sink state; it must travel with each report | −79 (−4.2%, 24.9% since epoch); contracts 4,028→4,072; `new SystemsFinding(` gone from C# repo-wide; 1,256 cells 0 mismatches |
| 018 slice 3 (F6 + F7 + last of F17) | `3e5497e5e` (baseline `d841cd802`) | 17 C# members die whole, 159 extent lines: the brief's 15 (141 lines, `GetCallTarget` 7, `ExpressionKey` 7, `IsResourceCreationExpression` 22, `MarkResourceDisposedIfRecognized` 30, `MarkPoolReturnIfRecognized` 14, `IsReflectionOrDynamicCall` 15 and nine others) plus the two the terminality grep found — `IsDictionaryTryGetValueCall` (11) and `RegisterMemberType` (7) — and their `_memberTypeNames` field. New owners `SystemsCallPolicy.nl` (404, 36 members) and `SystemsExpressionNames.nl` (92). `SystemsAnalyzer.cs` 2,048→1,873 | `IsResourceCreationExpression`'s two tables are keyed DIFFERENTLY and that is a rule, not a tidy-up: `new T` keys on `SimpleName(ErasedName(T))` (so `System.IO.FileStream` matches) while `f(...)` keys on the FULL dotted target (so a user's `MyApp.File.Open` does NOT). Contract-pinned in both directions. F17 disappears; F1 becomes out-edge-free | −175 (−8.5%, 21.6% since epoch); contracts 3,984→4,028; 2,788 cells 0 mismatches; 26 call sites routed into N# |
| 018 slice 2 (F2 + F3 + F10, joined) | `d841cd802` (baseline `56174a687`) | 10 members die whole (169 lines) incl. `IsSystemsHostileSurface` 78, `EstimateSimpleTypeSize` 17, `ContainsRefLikeType` 15; `RecordAllocation` 53→15 (a zero-policy relay); `_structTypes`/`_refStructTypes`/`_enumTypes` → one `_typePolicy`. New owners `SystemsTypePolicy.nl` (500, 21 members) and `SystemsAllocationPolicy.nl` (69). `SystemsAnalyzer.cs` 2,261→2,048 | The `IsResultType` identity guard in the 128-byte Result-ABI rule is LOAD-BEARING: any generic of arity two sizes as 16 + both payloads, so `Unknown<Result<Vec,Vec>, Result<Vec,Vec>>` reaches the same 176 bytes and must stay silent. Taking F2/F3/F10 together retires all three registration sets; separately none could be terminal | −213 (−9.4%, 14.3% since epoch); contracts 3,940→3,984; 17,157 cells 0 mismatches; brief's "305 lines" measured to be 222 |
| 018 slice 1 (F5 stackalloc; the burn-down opens at epoch) | `56174a687` (baseline `dae23a74d`) | 8 members die, 120 extent lines (`IsStackallocLengthWithinBudget` 34, `TryGetStackallocElementCount` 22, `TryGetUnsignedIntegerMagnitude` 12, `UnwrapStackallocLengthExpression` 22, `IsStackallocIntLikeCast` 5, `ResolveTypeAliasName` 11, `TypeReferenceName` 9, `SimpleName` 5) plus the `_typeAliases` field and the inline escape branch. New owners `SystemsStackallocPolicy.nl` (254, 13 members) and `SystemsTypeNames.nl` (77). `SystemsAnalyzer.cs` leaves epoch 2,390→2,261 | The STATE-EXCLUSIVITY CENSUS chooses the family, not the line count: `_typeAliases` (3 touchers) was the one analyzer-scoped collection a policy family could take, `_structTypes`/`_enumTypes` blocked F2/F3/F10 on each other, and `AddFinding`'s 24 callers blocked every reporting family. `TypeReferenceName` is NOT `TypeReferenceFacts.GetDisplayName` — erased vs `Name<args>` — and folding them would have silently stopped matching every systems table | −129 (−5.4%) in one slice; contracts 3,890→3,940; 54,526 cells 0 mismatches; 17-family closure inventory recorded; gate 19m53s |

**Durable findings (018).** The re-entrancy, sink and allow-set facts are in §3.6.

- The seventeen-family inventory was INCOMPLETE and the measurement said so with a 26-arm number: it scored
  MEMBERS, so the 26 reporting arms over 11 NSYS codes living INSIDE `AnalyzeFunction` (4),
  `WalkStatement` (8), `WalkExpression` (10) and `WalkCall` (4) were never named. Called F18, "the walk's
  own arms" — found at slice 7, moved at slice 8. An arm is not a member, so a closure harness cannot
  score it.
- The STATE-EXCLUSIVITY CENSUS, not the line count, chooses the opening family: a collection moves with a
  family iff that family is its only toucher besides `Analyze`'s reset. That made F5 the only terminal
  opening — `_typeAliases` had 3 touchers, `_structTypes`/`_enumTypes` blocked F2/F3/F10 on each other, and
  `AddFinding`'s 24 callers blocked every reporting family (slice 1).
- Shared members MOVE AND ARE PUBLISHED rather than being reimplemented privately: `SimpleName` and
  `TypeReferenceName` moved in slice 1 specifically to unblock four families instead of one.
- The "duplicate that isn't one" recurs in every slice and must be MEASURED: `TypeReferenceName` vs
  `TypeReferenceFacts.GetDisplayName` (erased vs `Name<args>` — folding them would silently stop matching
  every systems table), `GetCallTarget` vs `AnalyzerSyntheticCallFacts.GetCallTargetName` (full dotted vs
  last segment), `ExpressionKey` vs `TryGetStableNullPath`, and the two `AttributeNameEquals`. Each is
  pinned by a contract asserting the two DISAGREE (slices 1, 3, 7).
- `Modifiers.Public || IsExportedIdentifier(name)` is WIDER than the two-argument
  `IsExportedIdentifier(name, modifiers)`, which answers FALSE for an upper-case name carrying `private` —
  folding them would silently stop reporting the missing owner on `private func Foo` (slice 7).
- `IsResourceCreationExpression`'s two tables are keyed DIFFERENTLY and that is a rule, not a tidy-up:
  `new T` keys on `SimpleName(ErasedName(T))` so `System.IO.FileStream` matches, while `f(...)` keys on the
  FULL dotted target so a user's `MyApp.File.Open` does NOT. Contract-pinned in both directions (slice 3).
- The `IsResultType` identity guard in the 128-byte Result-ABI rule is LOAD-BEARING: any generic of arity
  two sizes as 16 + both payloads, so `Unknown<Result<Vec,Vec>, Result<Vec,Vec>>` reaches the same 176
  bytes and must stay silent (slice 2).
- Size tables are keyed by the LANGUAGE KEYWORD and the CLR spelling misses them (`System.Int32` lands on
  the unknown default, 16 bytes in the stackalloc element table and 8 in `EstimateSimpleTypeSize`).
  Reproduced exactly, never widened — widening changes every systems project's reported byte count and
  belongs to a slice that owns the whole size subject (slices 1, 2).
- Preferred severity belongs to the RULE, not the sink; the sink applies the boundary downgrade then the
  audit downgrade, in that order. `AddTypeFinding` has no `[hot]` arm, no preferred severity and no
  boundary arm — a type has no hotness — and that asymmetry is contract-pinned in both directions. The
  `[hot]`/`[boundary]` MESSAGE prefix is composed at exactly two sites and is NOT the sink's `Policy`
  field, which has a third arm the prefix does not (slices 4, 5).
- Every moved arm takes `SystemsAllowStack` (DATA) rather than a `bool`: a `bool` door would have stranded
  twelve effect-name literals in C# as the price of moving eleven codes; passing data moves the code, the
  effect, the sentence, the fix and the waiver test together (slice 8).
- Ledgers do not move while a C# writer remains; they are handed over as `Dictionary` parameters.
  `PoolRent`/`ResourceLocal` being ALREADY N# classes is what lets the discharge happen inside the owner
  and cross no boundary the language cannot express (slices 3, 5).
- A project setting belongs on the rule that reads it, in the owner's own `BeginAnalysis`, not on the sink
  — and the owner must still treat any unrecognised string as `warn`, because a `SystemsAnalyzer` can be
  built with a config that never went through `ProjectFileParser` (slice 6).
- Relays are TRANSITIONAL, not architecture: slice 6 priced a "move the policy half" relay at −3 lines
  against −17 for resolving at the walk and deleting outright, and rejected it — the relay would leave a
  member that is neither a rule nor one of the host's six partition classes.
- A caller-less overload is DELETED, not ported, and the deletion is proved behaviour-neutral by EXECUTION
  rather than merely proved unreferenced (the dead 7-parameter `AddFinding`, `ApplyBufferMemoryCopyFacts`'s
  dead second guard, `AddHotFinding`/`AddFindingForPolicy`) (slices 4, 7, 8).
- Run the terminality grep against the SUBJECT, not the member list — it found something the closure
  scoring missed three slices running: the inline `is StackAllocExpression` binding test, the inline
  `EstimateResultSize > 128` threshold, and the inline `.Rent` / `Ok|Err` tests plus the whole
  `IsDictionaryTryGetValueCall` member (slices 1, 2, 3).
- A dead guard is PRESERVED with its reason recorded, not tidied: the strict-profile arm's unreachable
  `!isBoundary` conjunct stays, because removing a redundant guard is behaviour-neutral only for as long as
  the arm above it keeps returning. Unreachable-from-N# rules are still ported byte-for-byte
  (`GetCallTarget`'s `ParenthesizedExpression` arm) so a parser that later accepts the form finds the rule
  already written (slices 2, 3).
- `ENTER == ANSWER` on all eight drivers is an assertion about the DRIVER — exactly one routed outcome per
  dispatch, never two and never none — and it is only meaningful because a `default:` arm was added to
  every switch so unmatched node kinds are COUNTED rather than silently skipped (slice 8).
- The `MultiFileCompiler` seam is one construction site and one method, and the whole report surface is
  already N#; the seam is 019/021 territory, not 018 debt (slice 8).
- Re-pointing `MutableFunctionSummary.MergeEffectsFrom` at the N# `SystemsEffectFacts` record collapsed a
  16-line inline projection already duplicated at the merge site into one mechanical `ToFacts()` door —
  the file shrank 17 lines in a member the brief did not predict (slice 7).

### 4.6 Task 017 — semantic analyzer policy and complete owner (box CHECKED)

Historical policy-only outcome: `Analyzer.cs` 23,060 → 2,962 lines (−20,098, −87.2%; non-blank 20,246 → 2,748) over 67 slices,
from `dfec28f2a` to `dae23a74d`. Contracts 1,554 → 3,890; the semantic model is 80 `Analyzer*.nl` owners /
47,173 production lines with 73 contract files; 29 driver loops, 5 dispatches. FOUR toolset repins in the
whole arc (12A / 20A / 22 / 48) and ZERO from slice 49 on. The task closed on the checkbox's SECOND arm —
a reviewed zero-policy mechanical host — because task-021 MLC loading keeps the file alive.

| slice id | commit(s) | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| Complete Analyzer owner | `ec8814c01`, `fa79a93b3`, `317beb1af`, `ef8502db8` | Entire 2,357-line C# class deleted; all state, lifetime and dispatch owned by N#. Four complete canonical C# cases migrate. | Explicit instance binding preserves private-driver calls alongside canonical free helpers; real Runtime package keeps native and MSBuild paths compatible, with exact type identity. No legacy Analyzer boundary survives. | Fresh gate `d4dac34b6`, 481s: 574 / 7,928 / 53 native / 12 throughput / 68 IL; final installed self-host 7,928, Analyzer native 1,088, package probe 6, audit 18. |
| 017 slice 67 (zero-policy review; task 017 close) | `dae23a74d` (accepted; base `829faee32`) | Review, not a port: cut 8 extents / 19 lines from `Analyzer.cs` — 5 dead `Error`/`Warning`/`GetSourceSnippet` helpers (13 lines, zero callers), 3 write-only fields (`_currentFilePath`, `_compilationUnit`, `_sourceText`), and moved `ThisExpression`'s `?? Unknown` rule into `AnalyzerScopeStack.CurrentTypeScopeOrUnknown` (+14 N# lines) | VERDICT: `Analyzer.cs` is a REVIEWED ZERO-POLICY MECHANICAL HOST — 186 extents in SEVEN classes (class 7 deleted), UNCLASSIFIED = 0; it is not deleted and will not be (task-021 MLC loading keeps it alive), so 017 closes on the checkbox's SECOND arm | `Analyzer.cs` 23,060 → 2,962 (−87.2 %) over 67 slices; 2,986→2,962, non-blank 2,767→2,748; contracts 3,889→3,890; 80 N# owners / 47,173 lines; 29 drivers; gate ALL TESTS PASSED 19m47s |
| 017 slice 66 (last policy slice) | `829faee32` (base `43472d7ce`) | 20 C# extents / 466 lines out of `Analyzer.cs`: declaration family (139), default-parameter family (153), package name (27), expression tail (78 incl. the 39-line `AnalyzeExpression` tail body), reference-load report (37), plus 32 lines deleted as dead → new `AnalyzerDeclarationPolicy.nl` (750), `AnalyzerExpressionTail.nl` (191), `AnalyzerReferenceLoadReport.nl` (158), `AnalyzerDiagnosticSink.nl` +26 | The overload merge was NEARLY LOST: C# passes `new[]{existingFunction}` alone; the port's first draft passed BOTH, which would have made every overload in the language a duplicate-declaration error. Caught by re-reading C# against the port BEFORE any oracle — a corpus without overloads would have passed it | `Analyzer.cs` 3,422→2,986, non-blank 3,148→2,767, extents 210→194, diff +75/−511; drivers 28→29; contracts 3,833→3,889 (+56); 87.3 % cut from epoch |
| 017 slice 65 (import/namespace family, terminal) | `43472d7ce` (base `456288ecf`) | 15 C# members / 468 lines (`ProcessImports`…`FormatImportCollisionSources` + the unnamed `ProcessImportForAssemblyLoading` 33, a 17-row namespace→assembly policy table) → new `AnalyzerImports.nl` (912 lines, 3 types, 34 members); `AnalyzerExternalTypeProbe.nl` +6/−5 comment correction | A RECORDED WALL IS EVIDENCE WITH AN EXPIRY DATE — re-measure it by execution before honouring it. The probe's header claimed `Assembly.get_FullName`/`AssemblyName.get_Name` were off the columnar surface; a probe build proved BOTH are on it, exit 0, no repin | `Analyzer.cs` 3,866→3,422, non-blank 3,538→3,148, extents 225→210, diff +47/−491; drivers 27→28 (first driver relaying an EFFECT not an answer, 18 lines of C# for 468 deleted); contracts 3,779→3,833 (+54); 85.4 % cut |
| 017 slice 64 (attribute validator, terminal) | `456288ecf` (base `19ac88cfc`) | 48 C# members / 49 extents / 959 lines + a 6-line private record → new `AnalyzerAttributeValidator.nl` (1,452 lines, 2 types, 49 members); `TypeInfoIdentityFacts.nl` +22 (`HasSourceEnumMember`, `HasRuntimeEnumMember`) | NO DRIVER WAS ADDED and that is the defining measurement: every collaborator was already N#-owned and published, so 959 lines of policy left C# for ONE line of routing. The two argument tables stay SEPARATE (slice 49's note): `null` is kind `Null` but types as `object`; `typeof` is kind `Type` but types as `System.Type` | `Analyzer.cs` 4,866→3,866 (first time under 4,000), non-blank 4,425→3,538, members 191→142, diff +19/−1,019; drivers stay 26; contracts 3,676→3,779 (+103); 83.5 % cut |
| 017 slice 63 (expression-tree validator + declaration walkers) | `19ac88cfc` (base `217cb5a8e`) | 19 C# members / 563 lines + a 35-line pre-pass inside `Analyze`: expression-tree validator (241), test walker + table rules (145), setup/teardown (94), constructor walker (38), plus the opportunistic `ReportSoaRowTypeReferencesInAttributeTypeof` (45) → new `AnalyzerExpressionTreeValidator.nl` (530), `AnalyzerDeclarationWalkers.nl` (955), `AnalyzerTypeResolver.nl` +83, `AnalyzerLambdaAnalysis.nl` +36/−20, `AnalyzerDiagnosticSink.nl` +24 (`HasReported`) | Slice 62's fork reason was WRONG: the expression-tree validator is NOT purely syntactic — `IsExpressionTreeStaticCallReceiver` reads four collaborators because `x.Trim()` and `Path.Combine(...)` are the same AST shape. All were already N#, so lambda kinds 7 and 8 DIED rather than moved. The census also found ~1,800 lines of policy the completion assessment never named | `Analyzer.cs` 5,416→4,866, non-blank 4,901→4,425, members 209→191, diff +87/−637; drivers 25→26; contracts 3,613→3,676 (+63); residual policy measured at ~1,815 lines / ~80 members |
| 017 slice 62 (lambda, `on`, `base`, reflected bind half D) | `217cb5a8e` (base `e4bbdac29`) | 8 C# members / 343 lines: `AnalyzeLambda` 104 + `GetFunctionSignature` 26, `AnalyzeOnSubscription` 84, `AnalyzeBaseExpression` 10, and half D (`BindReflectionCall` 53, `BindSingleReflectionMethod` 27, `FinalizeBoundReflectionCall` 27, `AnalyzeExpressionAllowingUnboundCallableReference` 12) → new `AnalyzerLambdaAnalysis.nl` (669), `AnalyzerCallAnalysis.nl` +379/−33 (→1,380), `AnalyzerDeclarationContext.nl` +22 (`ResolveBaseType`), `AnalyzerDiagnosticSink.nl` +25 (`RollbackErrorsTo`) | PHASE-NUMBER COLLISION regression, found by the self-host oracle and root-caused: the reflected bind was numbered 20-26, but `AdvanceCall` routes 14-17 then FALLS THROUGH to the N#-method-group return owning 18-23, whose range appears in no listed case. RULE: a phase range routed before a fall-through must be disjoint from everything the fall-through can see; "the next free number" does not measure that. Renumbered 30-36 | `Analyzer.cs` 5,638→5,416, non-blank 5,088→4,901, diff +124/−346; call kinds 12,13 die and 15 arrives (no renumber, slice 37 rule); contracts 3,570→3,613 (+43); brief under-named the lambda closure by 6 members / 220 lines and the call-site count by one since slice 59 (9 sites / 4 owners, not 10) |
| 017 slice 61 (call arm's deciding half) | `e4bbdac29` (base `3493fd47d`) | 6 C# members / 183 lines + 3 suppression fields + a 4-line orphan doc: `TryAnalyzeResultConstructorCall` 54 + `TryGetResultArmTypes` 25, `AnalyzeCallCallee` 7 + `AnalyzeCallCalleeExpression` 19, `AnalyzeRefOutArgumentExpression` 35 + `ReportInvalidRefOutArgumentTargetIfNeeded` 43 → `AnalyzerCallAnalysis.nl` +424/−51 (661→1,034), `AnalyzerAmbientContext.nl` +86 (the three suppressions with Enter/Exit and `AmbientCallCalleeFrame`) | `Type.GetType("…, SomeAssembly")` is a RUNTIME assembly load, NOT `typeof`: it answers null in any host that does not reference the assembly (proved by execution in the BootstrapServices test host, 5 contracts failed), so it is the wrong port for a `typeof` identity anchor — route through `AnalyzerDeclarationContext.IsRuntimeResultDefinition`. Also: `Kind` is what the DRIVER performs, `Pending` is what the WALK does with the answer — they had always been different | `Analyzer.cs` 5,850→5,638, non-blank 5,277→5,088, diff +21/−233; call protocol 11 kinds → 8 (1, 2, 5 retired; gaps kept, no renumber); contracts 3,558→3,570 (+12); brief under-named the arm's closure by 3 members |
| 017 slice 60 (SoA direct-column call family; 017/018 boundary re-derived) | `3493fd47d` (base `0f6a5d8ca`) | 19 C# members / 331 lines + a 4-line orphan doc: 5 reporters (117), 12 predicates (202), 2 parameter tables (12) → new `AnalyzerSoaDirectColumnCalls.nl` (564 lines, 1 type, 18 members, sibling to `AnalyzerSoaEscape`); `AnalyzerCallAnalysis.nl` +16/−16 | THE FILE CRITERION SETTLED THE 017/018 BOUNDARY: both tasks' completion criteria are FILE-scoped (`Analyzer.cs` vs `SystemsAnalyzer.cs`), and every member of this family lives in `Analyzer.cs` — `SystemsAnalyzer.cs` has ONE `Soa` occurrence in 2,390 lines. Slice 24's subject-matter line made 017's terminal state unreachable and advanced 018 by nothing; its "reachable only from the call walk" premise was also FALSE | `Analyzer.cs` 6,201→5,850, non-blank 5,588→5,277, members 238→220, diff +17/−368; call kinds 9,10,11 retired, phases 9-12 collapse to one (four round trips → one); contracts 3,534→3,558 (+24); brief understated the family by 81 lines |
| 017 slice 59 (`range`, `match`-as-expression, call arm's static-addressability pre-cut) | `0f6a5d8ca` (base `93dfdd615`) | 13 C# members / 14 extents / 301 lines: range arm (50), `IsIndexLikeType` (3), match-as-expression (116: `AnalyzeMatchExpression` 72, `FindCommonBaseType` 31, `AnalyzeExpressionWithoutExpectedType` 13), ref/out static-addressability pre-cut (132) → new `AnalyzerRangeExpression.nl` (217, the estate's smallest resumable owner), `AnalyzerMatchExpression.nl` (382), `AnalyzerWriteTargets.nl` +205 (rule 8) | STANDING PATTERN: a two-caller predicate dies when the SECOND caller moves, and never before (`IsIndexLikeType`, after `IsRangeLikeType` in slice 58). The match arm is the first owner holding BOTH walk forms — slice 51's owner-held plain bracket AND slice 52's target-typed driver kind — because `AnalyzeExpressionWithExpectedType` forks a lambda to `AnalyzeLambda` BEFORE any bracket opens. The arm join's under-specification (first arm wins; `Dog` then `Animal` types as `Dog`) is preserved, not improved | `Analyzer.cs` 6,420→6,201, non-blank 5,765→5,588, diff +96/−315; expression walk 13→11 policy arms; drivers 21→23, returning 10→12; contracts 3,484→3,534 (+50); three contracts failed and all three were the CONTRACT being wrong (7th consecutive slice) |
| 017 slice 58 (assignment arm + write-target family, terminal) | `93dfdd615` (base `306331225`) | 45 C# members / 1,187 lines + 3 host slots: assignment arm and closure (13/474), write-target reporters (15/324), readonly-field target family (10/304), shared classification tail published-and-routed (6/82), `IsRangeLikeType` (3) → new `AnalyzerWriteTargets.nl` (1,054, 37 members, 7 shared rules) and `AnalyzerAssignment.nl` (774, 3 types, 30 members); `AnalyzerAmbientContext.nl` +91 (took `_assignmentTargetExpressionTypes`, `_allowEventReference`, `_inConstructor`); `AnalyzerConstruction.nl` +8/−132 deleting slice 57's REPRODUCTION of the readonly-field rule | THE SPLIT INTO TWO OWNERS IS FORCED, NOT PREFERRED: assignment needs the operator family and the operator family needs the write-target reports, so one owner would be a CYCLE the language cannot express. Slice 56 refused to merge index+array (shared only a SHAPE), slice 57 merged new+with (shared a RULE), this one could do neither. A resumable owner's bracket must close in `Supply`, not in the phase handler — the handler runs one call later than the C#'s `finally` | `Analyzer.cs` 7,646→6,420, non-blank 6,843→5,765, members 290→248, diff +124/−1,350 (net −1,226, the arc's largest); `DriveOperatorExpression` 10 kinds → 3 (arc's largest protocol reduction, an increment takes ONE step where it took seven); stay-behind report kinds 5 → ZERO; contracts 3,436→3,484; brief understated the family 401 → 1,188 lines (8th consecutive) |
| 017 slice 57 (construction family: `new`, `with`, the shared object-initializer rule) | `306331225` (base `4699ad20c`) | 14 C# members / 772 lines (the arc's largest single cut at the time): `new` arm and closure (456), `AnalyzeWithExpression` (54), and the 262 lines of object-initializer rule the two shared (`TryResolveObjectInitializerMemberType` 141, `TryGetDeclaredTypeShape` 34, `FindDeclaredMemberTypeReference` 21, the two SoA initializer reports 66) → new `AnalyzerConstruction.nl` (1,416 lines, 3 types, 51 members) | A RESUMABLE WALK WITH MORE THAN ONE SECTION NEEDS TWO COUNTERS — `Phase` (outstanding step, returns to 0) and `Stage` (where in the form, only moves forward); a phase-only machine re-enters a finished section and `new int[4]` would have reported its conflict TWICE. Found in the slice's own first draft. Also: the NL202 front door is the only guard against `EmitValueCoercion`'s silent no-op for closed generics over emitted user types | `Analyzer.cs` 8,371→7,646, non-blank 7,501→6,843, diff +52/−777; drivers 19→20, returning 8→9; first time two expression arms share one driver (`DriveConstruction`, 2 kinds); contracts 3,395→3,436 (+41), 8 failed first and ALL EIGHT were the contract being wrong; brief understated 183 → 772 lines (7th consecutive) |
| 017 slice 56 (the wall that was not there; `index` + `array` + NL303 rendering, terminal) | `4699ad20c` (base `4fde8ff23`) | 34 C# members / 599 lines: index family (9/235), array family (19/269, incl. the 15-member collection-expression materialisation rule), NL303 rendering (6/95, of which `ResolveAliasAndMetadata` was already reproduced in N# so the C# copy DIED) → new `AnalyzerIndexAccess.nl` (522), `AnalyzerArrayLiteral.nl` (549), `AnalyzerMemberAccess.nl` +180/−66 | THE WALL SLICE 55 PRICED DOES NOT EXIST — no catalog row was added, no stage boundary taken, no toolset repinned. `PropertyInfo.get_Name()`/`FieldInfo.get_Name()` already bind under the PINNED toolset. Root cause: `ColumnarExternalBindingPlans` is the LEGACY whole-subtree planner's surface; `ColumnarDirectCallPlanner` falls through to `ColumnarOrdinaryRuntimeDirectCallResolver`, which binds any suitable public non-generic instance method on a receiver in `IsSupportedRuntimeTypeName`. NEVER RE-PRICE THIS WALL. What slice 55 measured was its OWN gotcha 6, the property spelling | `Analyzer.cs` 8,946→8,371, non-blank 7,991→7,501, members 334→302, diff +77/−652; driver kind 2 RETIRED (`MemberAccessRequest` loses 2 fields, `MemberAccessState` loses 3 pending slots); drivers 17→19, returning 6→8; contracts 3,345→3,395 (+50); `GetDefaultMembers` substitute proved over 317 assemblies / 23,645 types, DIFFS 0, comparator perturbation finds 6 |
| 017 slice 55 (member arm, its exclusive closure, the undefined-member report family) | `4fde8ff23` (base `f7f7c4b30`) | 24 C# members + the 8 built-in member tables / 542 lines: `AnalyzeMemberAccess` 87, its exclusive closure, the receiver classification, the SHOULD-REPORT rule and its helpers, `MakeNullableResult`, `ReportSoaDirectColumnNullConditionalAccessIfNeeded` (→ `AnalyzerSoaEscape`) → new `AnalyzerMemberAccess.nl` (1,008 lines, 3 types, 37 members, 22 collaborators, 4 arriving via `SetMetadataCollaborators` rather than a factory rebuild because the owner carries per-analysis state) | The NL303 RENDERING was left behind as driver kind 2 on a "measured two-row catalog wall" (`PropertyInfo.Name`/`FieldInfo.Name` allegedly unmodeled). **SLICE 56 OVERTURNED THIS: the wall does not exist** — what was measured was this slice's own gotcha 6, the property spelling. Census finding that stands: the member arm almost never reports — 23 undefined-member reports in 83,455 walks (1 per 3,628) and 34 zero-step answers | `Analyzer.cs` 9,428→8,946, non-blank 8,416→7,991, members 365→334, diff +75/−557; drivers 17, 6 return; contracts 3,291→3,345 (+54); protocol differential 5 runs / 333,798 rows / 0 mismatches, ENTER==RESULT, STEP==ANSWER, max nesting 4; 165 of 588 accumulated fixture directories had been REAPED from `/private/tmp` |
| 017 slice 54 | `f7f7c4b30` (landed); target tip `3546a9e17` | `Analyzer.cs` identifier arm: 5 members / 188 lines deleted (`ResolveIdentifier` 66, `TryResolveIdentifierBindingTarget` 69, `TryResolveVisibleProjectFunction` 22, `ReportUnverifiedErrorTupleResultUseIfNeeded` 20, `AnalyzeIdentifierCallTarget` 11) + 2 state fields → new `AnalyzerIdentifierResolution.nl` (337 lines, 1 type, 11 members, 11 held collaborators + 2 behind a setter) | The arc's first expression family with NO driver loop: `ResolveIdentifier` takes ZERO expression steps (grep for `AnalyzeExpression` over its whole closure returns 0), so it is a rule with two consumers, not a walk. It is constructed ONCE and told about rebuilt collaborators via `SetMetadataCollaborators`, because a `Create…` factory would drop its per-analysis `(line,column,name)` dedupe set. | `Analyzer.cs` 9,611→9,428 (+20/−203, non-blank −160, members 371→365); contracts 3,256→3,291; 304,014 probe rows 0 mismatches; gate 19m08s, 108 passes |
| 017 slice 53 | `3546a9e17` (landed); target tip `e191ec36d` | The operator expression family: 46 C# members / 1,248 named lines gone (binary arm 9/399, operator-overload resolution 7/276, unary arm 8/224, numeric tables + comparison rules 18/273, four unnamed 4/76) → new `AnalyzerOperatorExpressions.nl` (1,806 lines, 3 types, 84 members, 11 collaborators, rebuilt via `CreateOperatorExpressions`) | There is no honest split along the arm axis: `GetNumericName`, `IsIntegralType`, `GetUnaryNumericPromotionType` and `TryResolveOperandClrType` each have callers in BOTH the unary and binary arms, so either order leaves the other relaying four tables. Moving both retires slice 52's driver kind 3. | `Analyzer.cs` 10,796→9,611 (+175/−1,360 = net −1,185, the arc's largest cut); contracts 3,208→3,256; 266,804 probe rows 0 mismatches, max nesting 67; gate 19m48s |
| 017 slice 52 | `e191ec36d` (landed); target tip `5e2a28a89` | Target-typed operand family (`cast`/`checked`/`unchecked`/`ternary`): 5 C# members / 63 named lines gone, 4 dispatch arms collapse to 1 → new `AnalyzerTargetTypedOperands.nl` (443 lines, 3 types, 16 members, 4 collaborators, NO sink and NO span reader) | `AnalyzeCastExpression` raises NO diagnostic of its own — the brief named a diagnostic family that does not exist; the whole family reports nothing on its own account, which is why its owner is the first in the arc holding neither a diagnostic sink nor a span reader. Cast's two doors DIFFER observably: `print (int)default` is clean, `print default as int` reports NL203. | `Analyzer.cs` 10,813→10,796 (+55/−72 = net −17, the arc's thinnest cut); contracts 3,181→3,208; 7,702 probe rows 0 mismatches; door A entered 4× in the whole world, all 4 this slice's fixtures |
| 017 slice 51 | `5e2a28a89` (landed); target tip `b6f4a12cc` | Pass-through operand family (`throw`/`is`/`spread`/`alloc`/`must`/`stackalloc`/`tuple`/`await`): 14 C# members / 285 named lines gone (not the 8 the brief counted), 8 dispatch arms collapse to 1 → new `AnalyzerPassThroughOperands.nl` (769 lines, 3 types, 25 members, 8 held collaborators) | The arc's first family whose ANSWER is a function of its step's answer — slices 49/50 settled at `Begin`, here `ResultType` starts `unknown` and is decided in the phase after the step. `_patternReachability` is NOT readonly (rebuilt at `:10572`/`:10600`) so it arrives at `Begin` and rides the state, never held. | `Analyzer.cs` 11,096→10,813 (+42/−325 = net −283); contracts 3,139→3,181; 1,016 probe rows 0 mismatches; `throw`/`spread`/`must`/`stackalloc` never entered by corpus OR self-host |
| 017 slice 50 | `b6f4a12cc` (landed); target tip `974a4b231` | Compile-time constant family (`typeof`/`sizeof`/`nameof`/`default`): 5 C# members / 77 named lines gone (`AnalyzeNameofExpression` 26, `AnalyzeDefaultExpression` 22, `ReportSoaDefaultValueIfNeeded` 15, `AnalyzeTypeofExpression` 9, `AnalyzeSizeofExpression` 5) → new `AnalyzerCompileTimeConstants.nl` (331 lines, 3 types, 14 members, 6 collaborators) | The brief was WRONG in three ways: `nameof` does NOT take zero steps (its `AnalyzeExpression(target)` is unconditional and its answer is the row-escape report's operand); it is 5 members not 4 (the brief counted dispatch ROOTS); and the walk establishes no expected type for its step, so `nameof`'s target INHERITS the dispatch's slot. `_wellKnownTypes` is rebuilt AND nulled by the metadata load context so it arrives at `Begin`; `_typeResolver` is readonly and held. | `Analyzer.cs` 11,144→11,096 (+38/−86 = net −48); contracts 3,111→3,139; 3,756 probe rows 0 mismatches; family entered 1,771× over corpus+self-host, EVERY ONE a `typeof` |
| 017 slice 49 | `974a4b231` (landed); target tip `f3f1c2c3b` | The expression walk opens: literal family, all 7 arms. 4 C# members / 74 named lines gone (`GetIntLiteralType` 31, `TryGetExpectedIntegerLiteralType` 28, `AnalyzeInterpolatedString` 13, `AnalyzeStringLiteral` 2) → new `AnalyzerLiteralExpressions.nl` (379 lines, 3 types, 13 members, 3 collaborators). Publishes the 41-arm scored inventory (LN/SB/RE/diags/AMB per arm) that briefs slices 50–54. | The estate's first ANSWERING DRIVER. All ELEVEN pre-existing drivers return `void` and carry answers only INWARD via `Supply`; nothing carried a walk's answer OUTWARD because no statement/declaration walk ever had one. The territory needed exactly one new thing: `Result(state)` + a `TypeInfo`-returning loop (10 lines). The brief expected the opening arm to re-enter — six of seven do NOT. | `Analyzer.cs` 11,189→11,144 (+41/−86 = net −45); contracts 3,078→3,111; 112,430 probe rows 0 mismatches; 55,545 walks / 670 steps, max nesting 2 |
| 017 slice 48 (two stages) | stage 1 coordinator commit `f71b5c1e6`; stage 2 `f3f1c2c3b` (landed); plan tip `97bb14ecc` | Stage 1: one catalog row `"IsLower"` into `ColumnarIlEmitter.cs`'s `System.Char` switch (`:14286`) + 7 contracts in `tests/native/char-classification`. Stage 2: 15 C# members / 583 named lines gone (8 type-declaration walkers 462 lines + 6 census-found exclusive helpers + `CheckVisibilityConvention` 16) plus 2 ambient fields → `AnalyzerTypeDeclarations.nl` (1,342 lines, 3 types, 44 members) + `AnalyzerDeclarationConventions.nl` (54 lines, 1 static member) + 58 lines on the ambient context | The arc's FIRST toolset repin, and the reason for the two-stage split: a catalog row must be COMMITTED and the toolset REPACKED FROM THE COMMITTED TIP before the packaged SDK can build N# that calls it — packing mid-slice from a working tree is forbidden. The brief's shared-shape claim was WRONG: the forward-reference first pass is a CLASS's alone; levelling it would have made a forward reference between two STRUCT methods resolve where it does not today. | `Analyzer.cs` 11,739→11,189 (+100/−650 = net −550); `ColumnarIlEmitter.cs` 21,470→21,471; contracts 3,036→3,078 (+23 migrated); 45,481 probe rows 0 mismatches, max nesting 3; convention checked 12,615× |
| 017 slice 47 | `97bb14ecc` (landed); target tip `13950c477` | Property / indexer accessor family: 3 C# members / 116 named lines gone (`AnalyzePropertyDeclaration` 71, `AnalyzeIndexerDeclaration` 31, `DeclareIndexerParameters` 14) → new `AnalyzerAccessorBodies.nl` (697 lines, 26 members, 5 collaborators, deliberately NOT the scope stack) + new `DriveAccessorBody` (44 lines, TEN kinds) | The slice-46 brief was wrong in FOUR ways — 116 lines not ~127, and TWO call sites not three, neither in a member walk (both are arms of the ONE `AnalyzeDeclaration` dispatch). Its own owner rather than a third form of the function walk because the balance invariant is per ACCESSOR, not per declaration: a `{ get set }` property opens TWO scopes, which would have weakened three passing slice-44 contracts. | `Analyzer.cs` 11,791→11,739 (+71/−123 = net −52); contracts 3,004→3,036; 12,910 corpus probe rows 0 mismatches, 1,198 opens == 1,198 closes; corpus contains NO indexer at all (kind 6 fires ZERO times) |
| 017 slice 46 | `13950c477` (landed); target tip `077d02c5e` | `AnalyzeFunctionDeclaration` joins `AnalyzerFunctionBodies` as FORM 1: 4 members / 305 named lines gone (`AnalyzeFunctionDeclaration` 164, `ValidateOperatorOverload` 65, `CheckCircularGenericConstraints` 60, plus `CheckVisibilityConvention` 16 deleted then RESTORED at the wall) → `AnalyzerFunctionBodies.nl` 653→1,268 lines, 26→43 members. No new file. | THE ARC'S FIRST REAL WALL, and it is a CATALOG gap not a closure one: `char.IsLower` is absent from `ColumnarIlEmitter.cs:14286`'s `System.Char` catalog (`IsUpper` is there). NO published predicate reproduces it — `IsLetter && !IsUpper` accepts title-case, `ToUpperInvariant(c) != c` refuses `ß`, an ASCII range refuses `é`; every approximation SILENTLY changes which identifiers get NL903. Stopped at the wall and relayed as kind 10. | `Analyzer.cs` 12,048→11,791 (+63/−320 = net −257); contracts 2,976→3,004; 124,549 probe rows 0 mismatches; 98.8% of top-level declarations take the method-group SKIP path (151 of 12,684 declare their own name) |
| 017 slice 45 | `077d02c5e` (landed); target tip `bff998d23` | `AnalyzeStatement` falls, statement territory CLOSES: 8 members / 60 named lines gone (`AnalyzeStatements` 21, `RecordVariableInCurrentScope` 14, `RecordFunctionInCurrentScope` 14, 5 forwarders, 4 inline-policy arms, the `_currentLine` cursor) → new `AnalyzerStatementSequence.nl` (279 lines, 3 types, 12 members) + `NoteLine`/`RecordVariable`/`RecordFunction` on `AnalyzerScopeStack.nl`; one new C# member `DriveStatementSequence` | The three-way shape fork was costed and forks (a) and (b) REFUSED on CORRECTNESS, not cost: (a) a discriminated route with 9 nullable state slots DE-TYPES the dispatch (today `case IfStatement` → `BeginIf` → `DriveLoopStatement` is type-checked end to end); (b) unifying the eight drivers would renumber contract-pinned kinds whose differences are load-bearing (`DriveLoopStatement` kind 5 is ONE statement, `DriveExpressionStatement`'s is a LIST — and that difference IS the unreachable-code rule). The estate's first walk with NO `Supply`, because none of its three operations answers anything. | `Analyzer.cs` 12,066→12,048 (+89/−107 = net −18); contracts 2,954→2,976; 240,400 probe rows 0 mismatches, 52,151 PUSH == 52,151 POP, max depth 15. Arc total slices 31–45: 13,946→12,048 lines |
| 017 slice 44 | `bff998d23` (landed); target tip `061096f15` | `AnalyzeLocalFunction`, the last policy-carrying named arm: 6 members / 180 named lines gone (`AnalyzeLocalFunction` 71, `ReportGeneratorReturnTypeIfNeeded` 33, `ValidateParamsParameters` 31, `IsGeneratorSequenceReflectionType` 20, `ReportGeneratorExpressionBodyIfNeeded` 17, `IsGeneratorSequenceReturnType` 8) → new `AnalyzerFunctionBodies.nl` (653 lines, 26 members) + `AnalyzerParameterDeclarations.nl` (52 lines); one new C# member `DriveFunctionBody` | The three shared blockers forked INDEPENDENTLY and did not answer the same way: two moved whole (N#-complete closures), `ValidateParameterDeclarations` (EIGHT callers, not the two the brief claimed) RELAYS because its closure reaches `AnalyzeExpressionWithExpectedType` — but its N#-complete half `ValidateParamsParameters` (31 lines) moved anyway, putting all 8 callers on N# for the `params` half. The expected-type kind is its OWN number, not a widening of kind 1: `AnalyzeExpressionWithExpectedType` short-circuits a lambda into `AnalyzeLambda(lambda, expectedType)` with the ambient slot UNTOUCHED, so the paths diverge (fixture f25, NL203 on both sides). | `Analyzer.cs` 12,178→12,066 (+70/−182 = net −112); contracts 2,905→2,954 (+49); oracle 0 diffs over 71 targets; compiler warnings 10→9 |
| 017 slice 43 | `3f04d6ed8` (landed); target tip `e929453e0`, re-anchored mid-slice onto `0a66db6ec` | The `if` arm terminal + `StatementAlwaysReturns` moved whole: 3 members / 114 named lines gone (`AnalyzeIfStatement` 54, `StatementAlwaysReturns` 58, forwarder `IsUnitTaskLikeTypeReference` 2) → `AnalyzerLoopSequence.nl` 1,451→1,738 (Form 3, phase band 30..37) + new `AnalyzerStatementTermination.nl` (189 lines, 1 type, 4 members). ZERO new C# members and ZERO new driver kinds. | The slice-42 brief was WRONG about the dependency direction: `StatementAlwaysReturns` never calls `AnalyzeStatements` — `AnalyzeStatements` calls IT — so the predicate's closure is N#-COMPLETE and the estate's first boolean-answering driver kind was never needed. Three items of the evidence bar (protocol differential, IL sweep, full gate) were explicitly OWED, not run, because three concurrent sessions were rewriting the same checkout and the tip moved mid-slice. | `Analyzer.cs` 12,292→12,178 (+21/−135 = net −114); contracts 2,865→2,897 (+32); oracle 0 diffs, 597 diagnostics/13 codes; unit suite 3,178/3,194 with 16 failures proved ENVIRONMENTAL (missing `Mono.Cecil.dll` in the packaged SDK) |
| 017 slice 42 | `e929453e0` (landed); target tip `8811585f4` | `switch` and `off`, TWO independent moves: 2 members / 64 named lines gone (`AnalyzeSwitchStatement` 31, `AnalyzeOffStatement` 33) → `AnalyzerPatternAnalysis.nl` 759→924 (Form 1, band 70..75, 3 new kinds) and `AnalyzerExpressionStatements.nl` 1,120→1,264 (sixth form, band 50..51, ZERO new kinds). The pattern driver's SoA relay kinds 2 and 3 DIE; numbering keeps GAPS rather than closing up. NO new file. | `off` is NOT switch's other half: it is an EVENT statement living 3,200 lines away, sharing no scope, ambient frame, pattern or statement list. FIRST time in the arc the re-measurement came back at 1.00x rather than 4x — neither arm has a single exclusive C# helper. A dedicated `AnalyzerSwitchStatement.nl` was refused as net +22 C# in a slice whose purpose is C# deletion. | `Analyzer.cs` 12,348→12,292 (+35/−91 = net −56); contracts 2,843→2,863; 2,651 corpus probe rows + 2,966 fixture rows, 0 mismatches; the 71-target corpus contains NOT ONE `switch` and NOT ONE `off`; gate 31m36s, 106 passes |
| 017 slice 41 | `8811585f4` (landed); target tip `917cdfef7` | The resource family `try`/`using`/`lock` on one driver + `IsThrowableType` deleted: 16 C# members / 396 named lines gone → new `AnalyzerResourceStatements.nl` (1,065 lines, 3 types, 33 members) + new `AnalyzerThrowability.nl` (137 lines, 1 type, 3 members) + `AnalyzerExpressionStatements.nl` +74/−53. One new C# member `DriveResourceStatement` (52 lines); `DriveExpressionStatement`'s kind 7 dies. | The brief was wrong in BOTH directions again — 396 named lines across SIXTEEN members, four times the 99 briefed. The brief's body-walk warning was BACKWARDS: all five bodies go to `AnalyzeStatement` (SINGULAR) and re-enter the dispatch's own block arm, so taking the LIST walk would have DOUBLE-applied the unreachable-code rule and skipped the block scope. Throwability moved whole to its own file because the answer is not a function of the type alone. | `Analyzer.cs` 12,694→12,348 (+79/−425 = net −346); contracts 2,792→2,843 (+51); 5,295 corpus + 2,238 fixture probe rows, 0 mismatches; compiler warnings 11→10; gate 32m47s |
| 017 slice 40 | `917cdfef7` (landed); baseline `781f5a470` | `Analyzer.cs` −74 net (12,768→12,694, 8 hunks): `AnalyzeForStatement` (43) and `ReportNonThrowableThrowOperandIfNeeded` (15) deleted, `while`/`for`/`throw`/`print` arms collapsed to routing lines → `AnalyzerLoopSequence.nl` (+553/−75) and `AnalyzerExpressionStatements.nl` (+176/−13); `DriveForeachStatement` RENAMED `DriveLoopStatement` for zero new C# | A driver may drive a driver and stay zero-policy: kind 7 hands one expression to `DriveExpressionStatement(BeginForIterator)`. One state serving four walks needs PHASE BANDS (iteration 0..6, `while` 10..14, `for` 20..29), never a shared counter. `while` extracts narrowings BEFORE the boolean report; `for` reports first — must not be unified | Analyzer.cs 12,694; N# +1,165 / 4 files; contracts 2,772→2,792; gate 33m51s all green |
| 017 slice 39 | `a4080a0e8` (landed); baseline `a5f034cda` | `Analyzer.cs` −58 net (12,826→12,768, 13 hunks): `IsBoolType` (4) and `ReportBooleanConditionTypeMismatch` (13) deleted, the `if` arm's 25-line `ErrorMessageBuilder` block gone, five condition gates routed → NEW owner `AnalyzerBooleanConditions.nl` (211 lines, 9 members); 9 non-condition `IsBoolType` calls rerouted direct to `BuiltInTypes.Is` | `IsBoolType` was a private C# ALIAS for an already-N#-owned answer, not policy. The condition family is FIVE sites not four — the MATCH GUARD (:10467) uses assignability, not identity. A pure SINK needs no driver/state/program counter — the arc's first | Analyzer.cs 12,768; N# +589 / 1 new file; contracts 2,758→2,772; gate 41m59s all green |
| 017 slice 38 | `a5f034cda` (landed); baseline `ea6335a7b` | `Analyzer.cs` +41/−53 = net −12 (12,838→12,826): `AnalyzeForeachStatement` (27) and `AnalyzeAwaitForeachStatement` (28) deleted, both dispatch arms become routing lines → `AnalyzerLoopSequence.nl` 693→973 (`ForeachStatementRequest`/`State`, `DriveForeachStatement` 44 lines in C#) | Non-blank went 11,332→11,332 FLAT and that is the honest finding: after six prior slices the arms were 43 non-blank lines of replayed operations and the driver replaying them is 43 too. A driver kind that looks shared may not be — `DriveExpressionStatement` kind 5 is the statement LIST walk with the unreachable-code rule; a loop body is a single Statement | Analyzer.cs 12,826; N# +280 lines, 2 types, no new file; contracts 2,746→2,758; gate 36m52s all green |
| 017 slice 37 | `ea6335a7b` (landed); baseline `33808eb97` | `Analyzer.cs` +202/−326 = net −124 (12,962→12,838, decls 571→564): 7 members GONE (`IsSoaColumnMemberAccess` 8, `ReportSoaRowEscape` 11, `ReportSoaRowEscapeIfNeeded` 10, `ReportUnsupportedSoaDirectColumnValueEscapeIfNeeded` 10 + raw 14, `TryGetSoaColumnMemberAccess` 23, `TryGetSoaRecordReceiverType` 25) plus the `_soaColumnMemberAccesses` registry → new `AnalyzerSoaEscape.nl` (258 lines); 147 sites routed; 018's four call-walk gates re-shaped from `out` params to a nullable-returning probe without touching their policy | The column gate is a SYNTACTIC probe no `TypeInfo` can answer (a column reads as its plain array type), so the registry — a reference-identity `HashSet<MemberAccessExpression>` — had to move with it. Neither gate is driver-answerable, so the whole test moves into the sink. Kind numbering keeps GAPS at 2 and 3 rather than closing up: 40-odd contracts pin kinds by value | Analyzer.cs 12,838; all 4 drivers shrank, 2 to a single line; 95,843 driver round trips gone; contracts 2,723→2,746; gate 33m45s green |
| 017 slice 36 | `33808eb97` (landed); baseline `f74037b50` | `Analyzer.cs` +41/−273 = net −232 (13,194→12,962, decls 565→556): the whole loop-sequence element-type family — ELEVEN members / 211 lines at :3721–:3941, not the brief's five/128 — plus the `yield` arm → new `AnalyzerLoopSequence.nl` (708 lines, 3 types, 28 members) with `DriveYieldStatement` (34 lines) in C#; `TryGetGenericLoopSequenceElementType` was a 12-line C# wrapper over `LoopSequenceTypeFacts` and DIED rather than moved | The slice-35 brief undercounted by 83 lines and was wrong twice more: the family is NOT diagnostic-free (2 report members) and NOT a pure function of a type (it reads scope stack, declaration context, type resolver, ambient context). `YieldStatementState` must capture `DeclaresGenerator` AT ENTRY because a lambda in the yielded expression opens a nested function context while the walk is suspended | Analyzer.cs 12,962; N# +708 / 1 new file; contracts 2,686→2,723 (+37); gate 32m25s green |
| 017 slice 35 | `f74037b50` (landed); baseline `6acfe959e` | `Analyzer.cs` +87/−159 = net −72 (13,266→13,194, decls 566→565): the expected-type (target-typing) FIELD and its 16 save/restore idioms across 12 members deleted, plus `AnalyzeReturnStatement` (78) → `AnalyzerAmbientContext.nl` 560→918 (`ReturnStatementRequest`/`State`, `EnterExpectedType`/`EnterExpectedTypeIfProvided`/`ExitExpectedType`); C# gains only `DriveReturnStatement` (34 lines, 11 of them doc) | `Analyze`'s prologue NEVER resets the target-typing slot (it is only written inside a matched pair), so `BeginAnalysis` deliberately does not either. Eleven idioms set unconditionally, FIVE set only when there is something to ask for — leaving the slot alone is SEMANTIC, nulling it would change what `default`, `new()`, a lambda and a negative literal resolve to | Analyzer.cs 13,194; N# +358 / 2 types / 16 members; contracts 2,648→2,686 (+38); gate 31m38s (re-run) green |
| 017 slice 34 | `6acfe959e` (landed); baseline `9f8ae278f` | `Analyzer.cs` +55/−325 = net −270 (13,536→13,266, decls 577→566): the EIGHT ambient function-and-loop fields, all seven save/restore idioms, and four whole members (`AddReturnValueMismatchError` 50, `AddExpressionBodyReturnError` 35, `FormatReturnValueMismatchMessage` 13, `ReportControlTransferOutOfFinally` 19) plus the `break`/`continue` arms → new `AnalyzerAmbientContext.nl` (560 lines, 2 types, 38 members). NOT ONE C# member added | Every `Enter` hands its snapshot BACK to the C# caller instead of pushing an internal stack: only the block-bodied lambda restores from a `finally`, the other six restore straight-line and are skipped on a throw — an internal stack would silently make six idioms exception-safe. `AnalyzeFunctionDeclaration` sets `_currentReturnType = null` on exit, NOT the saved value; that asymmetry is preserved verbatim | Analyzer.cs 13,266; N# +560 / 41 contracts; contracts 2,607→2,648; gate 30m44s green |
| 017 slice 33 | `9f8ae278f` (landed); baseline `944adad72` | `Analyzer.cs` +60/−263 = net −203 (13,739→13,536, decls 540→530): FOURTEEN members / 257 lines (the assert + expression-statement cluster and its whole private closure — discard walk, must-use closure, both NL313 reporters, `DescribeExpressionForDiagnostic`, assert-throws NL202) → new `AnalyzerExpressionStatements.nl` (925 lines, 3 types, 30 members) + a 35-line `DriveExpressionStatement` and three one-line routers, so the statement dispatch did not change | The slice-32 brief named 4 members / ~60 lines; the real closure is 14 / 257 and the stay-behind re-entry set is 7, not 3. The `_errors.Count` guard is NOT a driver-visible operand — the sink already owns the list, so `AnalyzerDiagnosticSink.ErrorCount` keeps the guard inside N# and removes a driver kind | Analyzer.cs 13,536; N# +925 / 81 contracts; contracts 2,526→2,607; gate 31m35s green |
| 017 slice 32 | `944adad72` (landed); baseline `3d1743c9d` | `Analyzer.cs` +24/−160 = net −136 (13,875→13,739, decls 495→492): `AnalyzeTupleDeconstruction` and its whole private closure — FIVE members / 150 lines, not the brief's one member / 87 — → `AnalyzerVariableDeclaration.nl` 467→923; `AnalyzeTupleDeconstruction` survives as a one-line router so the dispatch call site :3191 did not change; slice 31's `DriveLocalDeclaration` now serves both arms unchanged but for capturing the kind-3 boolean | There is NO `Deconstruct`-method resolution in the arm — the mandate's anticipated overload-machinery fork does not exist; a source is deconstructable iff it resolves to `TupleTypeInfo`, a `GenericTypeInfo` named `ValueTuple`, or a `ReflectionTypeInfo` over a constructed `System.ValueTuple\`N`. The stay-behind re-entry set is slice 31's five kinds with ZERO additions | Analyzer.cs 13,739; N# +456 lines, 18→33 members; contracts 2,472→2,526 (+54); gate 34m06s green |
| 017 slice 31 | `3d1743c9d` (landed); baseline `85d0b5975` | `Analyzer.cs` +35/−106 = net −71 (13,946→13,875): `AnalyzeVariableDeclaration` (:3725–:3840, 116 lines) → new `AnalyzerVariableDeclaration.nl` (467 lines, 3 types, 18 members) + a 35-line `DriveLocalDeclaration` (5 kinds); the member itself became the driver so NEITHER call site changed (dispatch :3179 and `AnalyzeUsingStatement` :4820) | The arm inventory, not the brief, chose the target: scored on stay-behind re-entries, this arm has the fewest (5) and the largest body (116). Kinds 1/3/4/5 — analyse an expression, probe the direct-column escape, declare a symbol, record it in the semantic model — are the four operations nearly EVERY statement arm replays, so the territory has one reusable driver | Analyzer.cs 13,875; statement walker 1,049→968 lines; contracts 2,404→2,472 (+68); 27,386 corpus entries, 96.2% unannotated |
| 017 slice 30 | `85d0b5975` (landed); baseline `1ad50517f` | `Analyzer.cs` +58/−919 = net −861 (14,807→13,946): the whole definite-assignment / null-state / narrowing family — 24 members, 857 lines in three clusters, plus the `_suppressNullabilityFlowType` flag and `_reportedNullabilityDiagnostics` dedup log — → three new owners `AnalyzerDefiniteAssignment.nl` (761), `AnalyzerNullFlow.nl` (274), `AnalyzerFlowNarrowing.nl` (253); `IsNullableType` a bonus deletion (its only caller was the constructor arm) | The FIRST family in the arc that moved WHOLE — zero drivers, zero requests, zero `Supply` — and the reason is structural: a flow analysis threads a STATE through the tree instead of asking the tree what things MEAN, so it never needs an answer it does not already hold. Closure scan found exactly ONE outbound call that stays behind (`Error`, the sink) | Analyzer.cs 13,946; N# +1,288 / 3 owners / 149 contracts; contracts 2,255→2,404; gate 32m29s green |
| 017 slice 29 | `1ad50517f` (landed); baseline `7df2723a9` | `Analyzer.cs` +48/−222 = net −174 (14,981→14,807): `AnalyzePattern` (:5869–:6076, 208 lines, the 13-arm walk) and the slice-28 driver `AnalyzePropertyPatterns` (28) → new `AnalyzerPatternAnalysis.nl` (759 lines, 3 types, 26 members); C# keeps a 32-line zero-policy request loop with a five-case switch | This walk SUSPENDS and RESUMES WITH THE ANSWER (unlike slice 28's answer-free loop) on two counts: a literal pattern's second step takes the type its first answered, and a relational pattern's step COUNT changes because a TRUE row-escape deletes both the column step and the comparability judgement. Self-recursion needs no stack — a nested pattern is a kind-5 request and the driver re-enters with a FRESH state; deepest nesting in the estate is THREE | Analyzer.cs 14,807; pattern family closed: 31 C# members, 15,966→14,807 = −1,159 over slices 25–29; contracts 2,205→2,255; gate 30m56s green |
| 017 slice 28 | `7df2723a9` (landed); baseline `8a6398106` | `Analyzer.cs` +26/−58 = net −32 (15,013→14,981): `AnalyzePropertyPatterns` (:6073–:6137, 65 lines, one call site) and its inline NL503 → new `AnalyzerPropertyPatternBinding.nl` (260 lines, 3 types, 7 members) + a 17-line loop; ALL 26 added C# lines mechanical, and NO new C# member at all (not even a `Create…` factory — the owner holds nothing the SCC rebuild replaces) | The schedule is answer-INDEPENDENT (PRE == ACTUAL == POST on all 103 entries) but the DELIVERY cannot be hoisted: `_errors` is one ordered list and 8 of 82 nested analyses report, so a hoist would invert report order. The resumable mechanism is used for REPORT ORDER, not because the count is unknowable | Analyzer.cs 14,981; N# +260 / 30 contracts; contracts 2,175→2,205; gate 30m11s green |
| 017 slice 27 | `8a6398106` (landed); baseline `c824e6cb6` | `Analyzer.cs` +17/−160 = net −143 (15,156→15,013): FOUR members / 134 lines (`IsPatternPossible` 56, the three `ContainsParserErrorPlaceholder` overloads 58/18/2) plus the two inline NL506 blocks (16) → new `AnalyzerPatternReachability.nl` (605 lines, 2 types, 11 members, one of them the STATIC `AnalyzerParserErrorPlaceholders`); all 17 added C# lines mechanical | The slice-25 counter measured only HALF the family: `pat.impossible = 0` counted the type-pattern site alone, and the `is`-EXPRESSION site DOES report in the corpus (NL506 ×3 in `examples/17-issue-tracker/backend/Endpoints.nl`). `Linter.cs`'s near-duplicate placeholder walk STAYS — routing it onto the owner would newly see placeholders inside `alloc`, `stackalloc` and every pattern, a behaviour change dressed as de-duplication | Analyzer.cs 15,013; N# +605 / 41 contracts; contracts 2,134→2,175; gate 29m49s green |
| 017 slice 26 | `c824e6cb6` (landed); baseline `19b523c4c` | `Analyzer.cs` +12/−194 = net −182 (15,338→15,156): NINE members / 174 lines (the list-pattern shape probe — `TryGetListPatternElementType` 26, `TryGetReflectionListPatternElementType` 47, `GetListPatternShapeTypes` 14, `IsIndexableGenericListPatternType` 2 — and the relational comparability five — `ValidateRelationalPattern` 22, `IsRelationalPatternComparableType` 42, `ReportRelationalPatternTypeMismatch` 13, `IsNullableRelationalPatternType` 6, `IsEqualityPatternOperator` 2) plus the inline 9-line NL504 block → new `AnalyzerPatternShapes.nl` (361 lines, 14 members) | The estate's documented "MLC-safe" `FullName` idiom would have SILENTLY CHANGED BEHAVIOUR: `System.Text.StringBuilder` loaded through a `MetadataLoadContext` is list-shaped by NAME but not by `typeof(int)` REFERENCE identity, turning an NL504 into a successful match. The `typeof` test is preserved verbatim. Also corrects slice 25's code map — `PatternTypeMismatch = 504`, `GuardNotBoolean = 505`, `ImpossiblePattern = 506` (the map was one place too high) | Analyzer.cs 15,156; N# +361 / 34 contracts; contracts 2,100→2,134; gate 30m35s green |
| 017 slice 25 | `19b523c4c` (landed); baseline `19a3579ce` | `Analyzer.cs` +24/−652 = net −628 (15,966→15,338): FIFTEEN members / 588 lines — the whole exhaustiveness decision (`CheckMatchExhaustiveness` 175, `CheckEnumMatchExhaustiveness` 95, `IsUnionCaseCoveredByPatterns` 82, `CheckNullableMatchExhaustiveness` 60, `CheckAnonymousUnionMatchExhaustiveness` 45, `TryResolveDeclaredUnionType` 31 and the eight pure predicates) plus the `MatchKeywordLength` const and the now-unused `using System.Buffers` → `AnalyzerExhaustivenessSelector.nl` 60→231 and new `AnalyzerMatchExhaustiveness.nl` (838); `AnalyzeMatchExpression`'s 38-line tail becomes ONE call | The corpus oracle covers the SILENT path only: 96 matches reach the dispatch and NOT ONE of the 71 targets reports a single exhaustiveness diagnostic, with zero anonymous-union and zero nullable matches anywhere. So the reporting core could NOT be split from the pure facts — the facts have no independent observable. This set the whole five-stage arc plan (25→29) | Analyzer.cs 15,338; N# +1,009 across 2 owners; contracts 2,059→2,100 (+41); gate 31m16s green |
| 017 slice 24 | `19a3579ce` (landed); baseline `889528b52` | `Analyzer.cs` +90/−182 = net −92 (16,058→15,966): `AnalyzeCall` (:8600, 172 lines) and both `AnalyzeSyntheticCallReceiver` overloads (190 source lines total) → new `AnalyzerCallAnalysis.nl` (704 lines, 3 types); C# keeps a 64-line zero-policy driver over 14 step kinds plus one `CreateCallAnalysis()` factory | The banked recommendation — a hoisted count-exact schedule — was REFUTED by counterexample: an overload group holding a receiver-style GENERIC candidate and a plain candidate that WINS fires the receiver ONCE, so the count is a function of an answer the walk does not have until it has suspended. The receiver TRIPLE is user-visible: one `Bad(1,2).Tag("x")` receiver prints the same NL401 12 times in `nlc build`, the nested form 48, while `check --json` distincts to one | Analyzer.cs 15,966; overload arc CLOSED; contracts 2,046→2,059 (+13); gate 31m42s green |
| 017 slice 23 | `de8b03aa6` (landed); baseline `47e4b8f44` | `Analyzer.cs` +36/−446 = net −410 (16,468→16,058): SIX members / 425 lines (`ResolveMember` 279, `TryResolveExtensionMethod` 53, `TryResolveReflectionPropertyOrField` 41, `FindExternalExtensionMethods` 41, `GetReflectionMemberFlags` 7, `GetLoadableTypes` 4) → `AnalyzerMemberResolution.nl` 210→671 and `AnalyzerExtensionMethodResolution.nl` 87→250; the 319-line staged blueprint `systems-language-closeout/phase-b-member-resolution-contracts.md` DELETED, its contracts now in the project | The lifetime decisions phase A recorded were applied and pinned: `_extensionMethods`/`_usingNamespaces`/`_mlcAssemblies` cross BY REFERENCE (contracts mutate them after construction and watch the answer change) while `_currentTypeName` crosses as a PARAMETER (a held field could not give three answers for three containing types). `_memberResolution` stops being `readonly` and joins the SCC rebuild list at all 3 sites | Analyzer.cs 16,058; 6,268 differential cells byte-identical (18 event answers); contracts 2,019→2,042 (+23); gate 104 PASSED / 1 environmental ✗ |
| 017 slice 22 | `47e4b8f44` (landed); baseline `89c4dc265` | `Analyzer.cs` +36/−130 = net −94 (16,562→16,468): SEVEN members / 104 body lines (`TryResolveSourceObjectMember` 37, `ResolveDeclaredFunctionMember` 28, `IsExtensionReceiverApplicable` 15, `CreateSoaIntrinsicFunction` 13, `CanResolveFunctionMemberFromTypeInfo` 7, `IsFunctionTypeParameter` 2, `TryGetSoaColumn` 2) → new `AnalyzerExtensionMethodResolution.nl` (87) and `AnalyzerMemberResolution.nl` (200), 19 call sites routed; plus PHASE A — 46 lines of catalog data in `ColumnarExternalBindingPlans.nl` (`System.Reflection.EventInfo`, `Assembly.GetTypes()`, `Type.GetEvent`, the two accessor overloads, three EventInfo getters) | The re-verification OVERTURNED the premise: neither target closes at the pinned toolset. `Assembly.GetTypes()` is unmodeled and `GetExportedTypes` is NOT a substitute (it answers a strictly smaller set — declared > exported on `System.Private.CoreLib` — so it would silently drop every extension on an INTERNAL static class). `System.Reflection.EventInfo` is not on the supported runtime-type surface at all, and it is what makes a .NET event resolve to a `ReflectionEventInfo` rather than the private backing FIELD. Slice 21's closure extraction was INCOMPLETE — it omitted six bare calls | Analyzer.cs 16,468; 1,727 differential cells byte-identical; contracts 2,013→2,019 (+6); gate 32m41s green; STOPPED at the repin wall |
| 017 slice 21 | `89c4dc265` (landed); baseline `d4d383d79` | `Analyzer.cs` +24/−216 = net −192 (16,754→16,562): `FinalizeBoundReflectionCall` (141) and `ValidateFinalReflectionSuppliedArgument` (62) — 203 body lines — → new `AnalyzerReflectionCallFinalizer.nl` (136) plus 308 lines on `AnalyzerReflectionArgumentBinder`; C# keeps a 19-line driver and NO new field, construction site or rebuild-list entry | A static schedule is IMPOSSIBLE and a loop inversion UNSOUND, both by counterexample: an earlier lambda's ANSWER changes a later lambda's expected signature (`Join`, `GroupBy`, `SelectMany`), and 91 of 173 lambda analyses ran against a signature differing from the FINAL bindings — so neither an up-front schedule nor an end-of-walk recomputation reproduces the loop. Phase two is FROZEN (`MUT=N` in 13,070/13,070). The same lambda is analysed twice per candidate and the second answer is DISCARDED — `validatedArgumentTypes` is written five times and read ZERO | Analyzer.cs 16,562; 57,430 protocol rows byte-identical over 15,143 finalisations; 125 assemblies byte-identical; contracts 2,006→2,013; gate 31m29s green |
| 017 slice 20B | `d4d383d79` (landed) | 5 whole C# members deleted, 129 body lines: `PreBindReflectionMethod` 86, `ConvertReflectionSuppliedArgumentType` 16, `GetOpenReflectionSignatureMethod` 13, both `IsExpressionTreeLambdaTarget` overloads 14. `Analyzer.cs` 16,885→16,754 (14,888→14,777) → `AnalyzerReflectionArgumentBinder` +258 (with `ReflectionPreBoundCandidate` replacing a 9-field C# tuple), `AnalyzerReflectionTypeConversion` +27, `AnalyzerFunctionTypeFactory` +43 | The expression-tree predicate landed as STATICS taking context+conversion as PARAMETERS, not fields: `_clrTypeConversion` is replaced on every toolset rebuild and on `Dispose` while `AnalyzerFunctionTypeFactory` is built once — a field would be stale by construction. N# now owns reflected overload SELECTION end to end | 2,895 differential cells, 0 mismatches, md5 `67d809ac1af5d634c1727fe2fa15d8ef` both trees; ORACLE_DIFFS 0 / 859 diags / 70 targets; 112 assemblies byte-identical; contracts 1,997→2,006; gate 1,880s |
| 017 slice 20 phase A | `c430a30d9` + `7665e48e2` | ZERO production C# and ZERO N# members: 27 lines of catalog DATA in `ColumnarExternalBindingPlans.nl` — a `GetInstanceCallPlan` `System.Type` row for `GetMethods(BindingFlags)` → `MethodInfo[]`, and a `GetStaticMemberPlan` row admitting the WHOLE `BindingFlags` enum. `Analyzer.cs` byte-for-byte untouched | Slice 19 MIS-ATTRIBUTED the blocker: the missing piece was not the call row but that `BindingFlags` had no `GetStaticMemberPlan` row, so no expression naming its members could be typed and `TryGetPlannedExternalCall` computed an EMPTY argument type name — one decline site (`emit.call.instance-member-unmodeled`) serves both causes. A CONTROL (`Type.GetProperty(string,BindingFlags)`, a row present for many slices, declining identically) proved it before any guessing. Slice 19's three "enum-local capability facts" were never planner surface and are all gone | contracts 1,991→1,994; staged end-to-end contracts 3/3 vs fresh CLI; audit 18/18; manifest untouched at 391; no IL sweep owed (packaged toolset carries no rows until repin) |
| 017 slice 19 | `e01a772ef` (landed); baseline `74cda4405` | 6 whole C# members + 1 field deleted, 123 body lines: `ReportNoMatchingReflectionOverload` 38, `ReportMethodGroupUsedAsValue` 28, `TryGetNSharpMethodGroupArgumentName` 20, `ReportNoMatchingReflectionMethodGroupOverload` 15, `HandleUnboundReflectionCall` 11, `IsUnboundCallableReference` 11, plus `_reportedCallableReferenceDiagnostics`. `Analyzer.cs` 16,995→16,885 (14,981→14,888) → new `AnalyzerReflectionCallReporter.nl` (302 lines, 2 classes, 11 members) | The NL411 dedupe log had to become its OWN tiny owner (`AnalyzerCallableReferenceReportLog`, constructed once): the reporter holds `_assignabilityFacts`, which is REPLACED on every toolset rebuild, so an owner that also owned the log would forget what it had said and report the same method group twice. Key is `line:column:name`, injective because `int.ToString()` cannot emit a `:`. Slice 19's "one catalog row" diagnosis was later OVERTURNED by slice 20 phase A — the real blocker was the missing `BindingFlags` static-member row | 11,286 differential cells / 18,750 transcript lines / 0 mismatches, md5 `f8d864d334c8cd83ee9209a1f83766b1`; 7,464 sink diagnostics (NL402 7,200 / NL411 264); ORACLE_DIFFS 0 / 326 diags / 70 targets; 112 assemblies byte-identical; contracts 1,968→1,991; gate 1,928s |
| 017 slice 18 | `74cda4405` (landed); baseline `80087951f` | 17 whole C# members deleted, 625 body lines (`ValidateSyntheticFunctionCall` 153, `ValidateSyntheticGenericConstraints` 74, `ValidateSoaSyntheticFunctionCall` 59, `ValidateSoaWrapColumnArguments` 48, `ReportNoMatchingSyntheticNSharpOverload` 44, `ValidateSyntheticNonNegativeIntArgument` 43, `HasParameterlessConstructor(TypeInfo)` 32, +10 more). `Analyzer.cs` 17,617→16,995 (15,532→14,981) → `AnalyzerSyntheticCallValidator.nl` (993 lines, 2 classes, 22 members) + `AnalyzerConstantExpressionFacts` + 54 lines on `AnalyzerCallableReferenceFacts` + `AnalyzerDiagnosticSink.ReportBuilt` (8) | Rich `ErrorMessageBuilder` reports and detail-only reports reached `_errors` by TWO doors in C#; they now reach it by ONE (`ReportBuilt` appends to the same list `Report` writes to), and the two-value rich precondition (file path AND the offending line's text) is stated once in `TryGetRichContext` so three report sites cannot disagree. The `ParameterTypes == null` divergence in the count-exact receiver hoist was PROVED unreachable (600/600 invariant rows, `score=-1`), not assumed | 83,754 differential cells / 0 mismatches / 72 identical throws, md5 `83652e7af443b6e3a007cd4e1e6c5ad8`; 14,880 sink diagnostics over NL401/402/208/202/301; 160 build targets 4,677 lines identical; ORACLE_DIFFS 0 / 326 diags; 112 assemblies byte-identical; contracts 1,932→1,968; gate 2,003s |
| 017 slice 17 | `80087951f` (landed); baseline `1c3aa4597` | 4 whole C# members deleted, 290 body lines: `TryInferSyntheticGenericBindings` 87, `BindSyntheticNSharpCall` 78, `TryGetSyntheticCallMatchScore` 78, `GetSyntheticGenericConstraintDiagnosticSpan` 47. `Analyzer.cs` 17,879→17,617 (15,757→15,532) → `AnalyzerSyntheticCallWalk.nl` (520 lines, 1 class, 8 members); C# keeps two expression-bodied `AnalyzeSyntheticCallReceiver` overloads | The measurement OVERTURNED option (a) (read the recorded/cached receiver type) by counterexample: for `Read.Tag("mg")` the semantic model holds `FunctionTypeInfo` while the walk's own analysis answers `unknown` and IS THE SOLE PRODUCER of the NL411 — caching would have returned the wrong type AND DELETED a user-visible diagnostic. Re-analysis is not idempotent in general (78 corpus REPEATs answered differently). Also: `bool + out int score` became a single `int` with -1 = "does not apply", because ZERO is a real score | 40,320 differential cells / 0 mismatches, md5 `7fa7e56690764deb751c933dbe610f74`; 1,610 sink diagnostics; corpus probe 607,320 analysis rows, ZERO re-entries; ORACLE_DIFFS 0 / 857 diags / 70 targets; 112 assemblies byte-identical; contracts 1,913→1,932; gate 1,857s |
| 017 slice 16 | `1c3aa4597` (landed); baseline `454505582` | 35 whole C# members deleted, 501 body lines + 7 lines of dead N#: the 32-member span sub-tree (426 lines) plus the source binder's whole reporting family (`TryBindSyntheticFunctionArguments` 33-line driver, `ReportSyntheticMissingArgumentBindingError`, `ReportSyntheticArgumentBindingError`). `Analyzer.cs` 18,371→17,879 (16,181→15,757); 159 rewritten refs (127 `_spans.`, 27 `AnalyzerDiagnosticSpanFacts.`, 5 `_syntheticCallReporter.`) → `AnalyzerDiagnosticSpans.nl` (892 lines, 3 classes, 38 members) + 85-line `AnalyzerSyntheticCallReporter`; `ParserDiagnosticSpan.nl` DELETED | Slice 15's claim that "an N# owner returns a class, so all 113 sites change shape" is FALSE, proven before a line was written: C# positional deconstruction binds to any accessible instance `void Deconstruct(out,out,out)` and N# emits exactly that, so every `var (line, column, length) = ...` site survived verbatim — a callee RENAME, not a shape change. That is what converted the blocked reporting arm from "cannot move" to mechanical | 23,580 differential cells / 0 mismatches / 286 distinct answers, md5 `3965df575304bf27e21fe45e6348d291` (same md5 before and after the analyzer fixes); ORACLE_DIFFS 0 / 857 diags / 70 targets; 45 span-fixture diags across 13 widths; 112 assemblies byte-identical; contracts 1,883→1,913; gate 1,827s |
| 017 slice 15 | `454505582` (landed); baseline `2389b6aeb` | 8 whole C# members deleted + the filler's walk = 424 body lines (`CollectNSharpTypeParameterBounds` 98, `TryGetSyntheticArgumentComparisonTypes` 62, `GetSyntheticGenericParameterCost` 46, `TryComputeNumericLub` 44, `ApplyNSharpGenericBindings` 32, `ComputeLeastUpperBound` 28, `TryMatchGenericRefAgainstExternalType` 21, `GetCallTargetName` 9); `TryBindSyntheticFunctionArguments` 117→33 (a reporting DRIVER replaying an N#-produced ordered failure list). `Analyzer.cs` 18,807→18,371 (16,577→16,181) → `AnalyzerSyntheticCallBinder.nl` (885 lines, 5 classes, 18 members) | Two walls recorded as MEASUREMENTS, not crossings: (1) the walk re-entry — `TryInferSyntheticGenericBindings`' one `AnalyzeExpression(memberAccess.Object)` is per-CANDIDATE behind five early-outs and its guard reads the per-candidate `GetSyntheticParameterStartIndex`, so no hoist is count-exact and a provider is a callback; (2) the diagnostic-span wall. `TryGetSyntheticArgumentComparisonTypes`' two `out`s became a `SyntheticArgumentComparison` VALUE because C# encoded "does not match" and "matches but carries no information" both as false-plus-nulls, and collapsing them would have eliminated candidates the arity tables had admitted | 22,856 differential cells (half MetadataLoadContext) / 0 mismatches / 346 distinct answers, md5 `26a0bd793c7ea980b30cd070e0fb37d8`; 1,182 NL402 rows; ORACLE_DIFFS 0 / 832 diags / 49 targets; 112 assemblies byte-identical; contracts 1,847→1,883; gate 1,797s |
| 017 slice 14 | `2389b6aeb` (landed); baseline `6bc0e970f` | 11 whole C# members + 4 bound-argument records deleted, 697 body lines (`TryBindReflectionArguments` 179, `TryScoreReflectionSuppliedArgument` 89, `PopulateTypeInfoBindingsFromType` 83, `TryBindMethodGroupToReflectionDelegate` 68, `CreateDelegateSignatureFromOpenType` 66, `PopulateReflectionBindingsFromTypeInfo` 63, +5 more). `Analyzer.cs` 19,510→18,807 (17,182→16,577) → `AnalyzerReflectionArgumentBinder.nl` (1,101 lines, 5 classes, 22 members). Also LANDED a language capability: enum bitwise OR/AND/XOR across `ColumnarNumericFacts.IsBitwiseEnum`, `ColumnarPrimitiveBinaryPlanner.TryAppendBitwise` and `ColumnarCodePlanExecutor.BinaryBitwiseResultType` (~90 lines, 2 contracts) | The enum-OR gap bisected into THREE independent facts, only one of them the operator: an admitted external enum member read into a local is OK; `a \| b` over two enum PARAMETERS declines uniformly (source enums too); `BindingFlags.Public` alone declines for a missing `GetStaticMemberPlan` row. The non-mechanical part is the RESULT TYPE — an enum is not another row in the promotable table (the CLR already carries it as its underlying integral type), so folding enums in would produce the right instruction and the WRONG type. Opcode selector and schema validator must read the rule from ONE place | 12,866 differential cells (7,439 MetadataLoadContext) / 0 mismatches / 433 distinct answers, md5 `70a6fabaaee134002033242ec20a5be6`; ORACLE_DIFFS 0 / 49 targets; FIXTURE_DIFFS = 2, both the intended capability gain; 95/95 assemblies byte-identical; contracts 1,827→1,847; gate 1,804s |
| 017 slice 13 | `6bc0e970f` (landed); baseline `c86ac6db4` | 35 whole C# members deleted, 454 body lines: the whole overload scoring/applicability kernel (`TryMatchReflectionParameter` 53, `TryFindCompatibleGenericType` 38, `FormatSyntheticParameterSignature` 32, `GetNSharpMatchScore` 24, `TryGetReflectionParamsElementType` 24, +30 more) and the NL402 signature formatters. `Analyzer.cs` 19,993→19,510 (17,584→17,182); 70 rewritten refs (57 `AnalyzerOverloadFacts.`, 9 `_overloadScoring.`, 4 to `NullabilityMetadataReflection.FormatType`) → `AnalyzerOverloadScoring.nl` (986 lines, 2 classes, 35 members) | The arc OPENS here and sets the staged plan (peripheral pure facts → state carriers → reporting core, the `ResolveType`-arc precedent). Overload resolution + reflection binding is ONE family with FOUR entry points. The 12C owner-split discipline is extended: pure statics in `AnalyzerOverloadFacts`, collaborator-backed members in `AnalyzerOverloadScoring`, which is REBUILT at the same two points the assignability SCC is; an owner's fields never change after construction. `GetReflectionMemberFlags` (7 lines) NOT taken — an external-enum bitwise OR declines, and writing it as an int-and-cast-back would trade a readable table for a magic number | 70,758 differential cells (36,993 MetadataLoadContext) / 0 mismatches / 34 identical throws / 422 distinct answers, md5 `0f0dbdb3ad513f2040a9182a9332501f`; ORACLE_DIFFS 0 / 49 targets; 30 fixtures 105 diags FIXTURE_DIFFS 0; 95/95 assemblies byte-identical; contracts 1,787→1,827; gate 1,828s |
| 017 slice 12C | `c86ac6db4` | 24 whole C# members deleted, 842 body lines + the `_activeImplicitConversions` state field: the whole assignability SCC (`IsAssignable` 147, `TryGetDelegateSignatureConversionScore` 87, `IsSubtypeOf` 77, `IsLambdaAssignableToDelegate` 52, `HasImplicitConversion` 44, ...), the four `CreateFunctionTypeInfo*` members and both reflection conversions, plus a 9-member measured recut (131 lines). `Analyzer.cs` 20,857→19,993 (18,329→17,584); 105 rewritten sites → `AnalyzerAssignability.nl` (857), `AnalyzerFunctionTypeFactory.nl` (663), `AnalyzerReflectionTypeConversion.nl` (358) | 12B's `Func<Type, object>` boundary cast is GONE — the override crosses as DATA (`AnalyzerReflectionTypeOverride`). `ApplyReflectionBindings` HAD to come too: three of the four override sites closed over a CONDITIONAL, not a plain call, and the second arm is the `Bound` rule, unrepresentable without the binding walk. The two rules are NOT interchangeable — the override walk builds a `GenericTypeInfo` over converted arguments while applying bindings first yields a closed CLR type converting as ONE reflected instantiation. A PRE-EXISTING unbounded recursion (`IsAssignable(Shape <- Money)`) stack-overflows IDENTICALLY in both trees: the guard bounds `HasImplicitConversion` but nothing bounds the ROOT's re-entry through the conversion's return type — recorded, not fixed | 43,616 differential cells (21,808 MetadataLoadContext) / 0 mismatches / 121 identical throws / 316 distinct answers, md5 `dd715d402b13900fd229715a997ff8d9`; ORACLE_DIFFS 0 / 49 targets; 73/73 assemblies byte-identical; contracts 1,747→1,787; gate 908s |
| 017 slice 12 stage B | `cff81c09b` | `src/NSharpLang.Compiler/NullabilityMetadata.cs` DELETED WHOLE (251 lines / 207 non-blank) → `NullabilityMetadataReflection.nl` (449 lines, 1 class, 32 members: 12 public entries + 20 file-private helpers); all 27 call sites routed as pure RENAMES (`Analyzer.cs` 17/17 with not one added line, `CodeIntelligenceService.cs` 4, `CompletionEngine.cs` 3, tests 3). ZERO C# lines added anywhere. Two C# test methods MIGRATED to 14 native contracts. Authorised split taken: steps 2-3 (645 lines) became slice 12C | The differential caught what reading would not: testing `[NotNullWhen]`'s constructor argument with `argument.get_ArgumentType() == typeof(bool)` is WRONG UNDER A MetadataLoadContext — `ArgumentType` is then a PROJECTED `System.Boolean` that is not `typeof(bool)` while `Value` is still a live boxed CLR bool, silently dropping the flow prefix from every MLC-loaded signature (18 mismatching cells, zero in the live-reflection half). The fix is the value test: `value.Equals(true) \|\| value.Equals(false)` IS `value is bool`. Also: THREE dead C# arms (the `ConvertType(Type, Func<Type,TypeInfo>?)` overload and the `typeOverride` arms of `ConvertProperty`/`ConvertField`) had ZERO callers and were deliberately NOT ported | 33,479 differential cells (4,701 MLC) / 0 mismatches / 8 identical throws, md5 `3965010fd33a5a99bc1f97bf630bcedb` both columns; ORACLE_DIFFS 0 / 49 targets; 72/72 assemblies byte-identical; contracts 1,733→1,747; suite 3,194→3,192 (exactly the two migrated methods); gate 859s |
| 017 slice 12 stage A | `513ba36d0` | ZERO C# moved: a CAPABILITY slice. One file, `ColumnarExternalBindingPlans.nl` +75/−0 — five canonical→runtime rows in `TryGetRuntimeTypeName`, five literal rows plus ONE computed clause in `IsSupportedRuntimeTypeName`, one `MatchesOwner` enum row in `GetStaticMemberPlan` — putting `NullabilityInfoContext`, `NullabilityInfo`, `NullabilityState`, `CustomAttributeData` and `CustomAttributeTypedArgument` on the columnar surface. Stopped at the repin wall as instructed | Admission is catalog DATA, not a kernel wall, and NO CALL PLAN WAS NEEDED — adding one would have been a BUG: `ColumnarDirectCallPlanner`:883 consults `GetInstanceCallPlan` FIRST and a supported plan whose materialization fails is TERMINAL (`plan.Rollback` + `return false`, never falling through), while `ValidatePlanForm` requires `Kind == Call` for a value receiver and the legacy C# host requires `CallVirtual` for an instance call — a plan cannot satisfy both. `CustomAttributeTypedArgument.get_Value` bound ONLY after the 153-line plan block was REMOVED. `ValidatePlanForm`'s `HasExactTypeIdentity` also means a plan can never name a declaring type other than the receiver. `WriteState` was deliberately left OFF the surface rather than admitted "for symmetry" | Every row proven load-bearing BY DELETION; 14-function probe builds AND executes against a fresh CLI; 7/7 staged stage-B contracts; suite 3,194/3,194 zero drift; contracts 1,722→1,726; manifest untouched at 391; no IL sweep owed (packaged SDK unchanged) |
| 017 slice 11 | `6fe719a9f` | 8 whole C# members deleted, 143 lines — the duck arm (`ImplementsDuckInterface` 37, `MethodSignaturesMatch` 25), the ActionResult arm (`IsAspNetActionResultGenericAssignable` 14) and the substitution/owner-resolution closure (`ResolveTypeForSourceOwner` 14, `ResolveTypeWithSubstitution` 16, `GetSourceDeclarationOwner` 15, `ResolveGenericTypeWithSubstitution` 13, `ResolveGenericDefinition` 2); 45 rewritten sites. `Analyzer.cs` 20,993→20,857 (18,440→18,329) → `AnalyzerTypeSubstitution.nl` (163) + `AnalyzerStructuralAssignability.nl` (186) | The coordinator's mandate premise ("every dependency is now N#-owned") is FALSE at this tree, proven by BUILD not inference: `IsAssignable`'s callable-reference arm reaches `CreateFunctionTypeInfoFromDelegate` → `NullabilityMetadata.ConvertParameter`, and `NullabilityInfoContext`/`CustomAttributeData` are OFF the columnar surface. Fork (a) CAPABILITY recommended over (b) PROTOCOL because the duck arm is EFFECTFUL: a re-run can re-emit a diagnostic a first pass already emitted, and across frames a duck evaluation can precede a request, so (b) would need deterministic replay | 12,026 differential cells / 0 mismatches, md5 `926389ecabba4b0cdb8c8831ea82f092`; 230 cells emit a diagnostic, 42 write a new semantic-model record; 43 branch counters over corpus+suite: `blocked.delegate-signature-request` 0/0; ORACLE_DIFFS 0 / 49 targets; 73/73 assemblies byte-identical; contracts 1,699→1,722; gate 857s |
| 017 slice 10 | `b91e4ba02` | 13 whole C# members + 3 gutted bodies + 3 fields deleted, 565 lines — the whole `ResolveType` walk (`ResolveSimpleType(string,int,int)` 118, `ResolveGenericType` 121, `ResolveAnonymousUnionType` 49, `TryResolveDottedNestedType` 26, `ReportSoaRowTypeReferenceIfNeeded` 27, `ResolveType` 23, `ResolveDeclaredType` 21, `ReportInaccessibleMember` 11, ...) plus `_reportUnresolvedTypes`, `_reportedUnresolvedTypeRefs`, `_reportedSoaRowTypeRefs`; `Error`/`Warning`/`GetSourceSnippet` gutted to one-line routes (206/2/38 call sites left untouched). `Analyzer.cs` 21,461→20,993 (18,861→18,441) → `AnalyzerTypeResolver.nl` (714 lines, 23 members) + `AnalyzerDiagnosticSink.nl` (119) | The five-report-site claim of slices 7/9 is TRUE of the NL201/NL207 family and FALSE of the walk — there are TEN (adding NL103 for `var`-as-a-type, NL103 for a SoA `.Row` ref, NL306 duplicate union arm, NL207 over-wide union, NL308 via `ReportInaccessibleMember`). The `_errors` list is passed BY REFERENCE, never owned: the shell's ~218 surviving `Error(` sites and the owner's ten append to the SAME instance, so a diagnostic's position among its neighbours is exact by construction. Dedupe sets are `Dictionary<(Name,Line,Column),bool>` because a tuple-keyed `HashSet` is off the columnar surface while a tuple-keyed `Dictionary` is | 79,911 differential cells / 0 mismatches, md5 `38a9feeebfb89dc97354a3738e88e223`; 9,289 diagnostic rows, 19,906 semantic-model rows, 838 binding rows; ORACLE_DIFFS = 1 (only `checkedFiles` 284→286); 53 fixture runs 238 diags DIFFS 0; 72/72 assemblies byte-identical; contracts 1,675→1,697; GATE INCOMPLETE — VS Code smoke 35/1 (mocha timeout, 19m15s vs 41s) and pack TERMINATED by watchdog |
| 017 slice 9 | `31290556c` | 13 whole C# members + 1 gutted body + 5 fields deleted, 369 lines — the `TryResolveVisibleProjectType` family (46+44+18+12+23+13+10), the source-text/unit provider (`EnumerateProjectSourceTexts` 26, `GetProjectCompilationUnit` 20, `TryGetProjectSourceText` 10) and the namespace members (`GetNamespaceForFile` 25, `GetProjectNamespaces` 23, `ProjectNamespaceExists` 10), plus the five cache fields. `Analyzer.cs` 21,735→21,461 (19,094→18,861) → `AnalyzerProjectDiscovery.nl` (603 lines, 2 classes, 28 members) | The enumeration order is LOAD-BEARING and the two channels DIFFER on duplicates: `AnalyzerDeclarationContext.TryResolveDeclarationInNamespace` REFUSES a duplicate type name inside one namespace (an ambiguity, not a pick) while the function channel and the inaccessible probe take the FIRST match — a first draft contract asserting first-wins for the TYPE channel FAILED, and that failure is what found it. The root corpus target has 47 distinct duplicate pairs (`Main` x42, `Person` x14). There are FOUR caches, not three (`_projectFileNamespaceCache` was never named by slices 7/8) | 46,226 differential cells / 0 mismatches, md5 `720cc579b867b61e52f567eb81a84b26`; 38 InaccessibleMember reports, 20 function-channel hits; ORACLE_DIFFS = 2 (both `checkedFiles` counts); 22 fixtures 51 diags DIFFS 0; 75/75 assemblies byte-identical; contracts 1,651→1,675; gate 852s, VS Code 36 passing |
| 017 slice 8 | `bd11ad61d` | 17 whole C# members + 2 gutted bodies + 2 fields deleted, 403 lines — the `Stack<Scope> _scopes` field and its 51 sites across 35 hosts, plus `Stack<int> _semanticScopeIds` and its `Clear()`; `CheckShadowedDeclaration` 41→14 (only the NL316 report remains), `PushScope`/`PopScope` gutted to one routed call. `Analyzer.cs` 22,050→21,735 (19,366→19,094); 88 routed lines → `AnalyzerScopeStack.nl` (620 lines, 1 class, 36 members) | The two RECORDING walks moved WHOLE because `BindingMap` and `SemanticModel` are themselves N#: the sink is passed as an ARGUMENT (it is REPLACED on every `Analyze`), which is not a callback because no N# code names `Analyzer`. The store is a `List<Scope>` not a `Stack<Scope>` (index-based innermost-first walks, no enumerator) so `Peek`/`Pop`/`GlobalScope` throw EXPLICITLY with the CLR's own messages — the differential caught a trailing period the LINQ `Last()` message does not have, and that was the ONLY mismatch in 12,700 cells | 12,700 differential cells / 0 mismatches, md5 `27f0e299d81066ca6a9aa7de90b0e34b`; 108 throw cells matched by exception TYPE AND MESSAGE; ORACLE 49 targets zero diagnostic diffs (only two `checkedFiles` counts); 10 fixtures 36 diags DIFFS 0; 84/84 assemblies byte-identical; contracts 1,627→1,651; gate 846s |
| 017 slice 7 | `dc65075bf` | 7 whole C# members + 1 inline table + 1 field deleted, 225 lines — `TryResolveExternalType` 41, `TryResolveBuiltInTypeKeyword` 28, `BuildUnresolvedTypeSuggestion` 24, `GetGenericHeadArity` 23, `GetVisibleProjectTypeNamespaces` 23, `TryResolveExactExternalType` 20, `GetKnownGenericHeadArities` 17, the 20-line inline built-in name table, and `_externalTypeCache`. `Analyzer.cs` 22,243→22,050 (19,538→19,366); 29 routed sites → `AnalyzerExternalTypeProbe.nl` (152) + `AnalyzerTypeReferenceFacts.nl` (147) + members on two existing owners | The arc OPENS here with the whole `ResolveType` closure measured and a 5-stage plan recorded. The probe is NEVER rebuilt at the `_wellKnownTypes` mutation points (unlike slice 5/6 owners) because its CACHE IS PART OF THE ANSWER: the bare exported-name scan caches under the BARE spelling and short-circuits the import loop on the next call (measured live at 40/100/9 hits). Two guards measured DEAD (assembly-identity dedupe 0 of 2,326+; using-namespace dedupe 0 of 29,362+) and PRESERVED verbatim, as is the structurally-unreachable using-alias-as-a-type channel | 4,918 differential cells / 0 mismatches / 483 true positives; before/after transcript byte-identical, md5 `892e23a2603e1861102cf60d4d3b7cfd`; ORACLE_DIFFS 0 / 40 targets; 11 fixtures 57 diags DIFFS 0; 64/64 assemblies byte-identical; contracts 1,607→1,627; gate 846s |
| 017 slice 6 | `72ffc3113` | 6 whole C# members deleted + 2 bodies replaced by protocol shells: `IsCollectionType` 61, `IsArrayToSpanAssignable` 18, `CanBindCallableReferenceToExpectedType` 13, `IsReferenceLikeForVariance` 10 (a pure deletion — no caller left), `MayUseDelegateReferenceConversion` 9, `IsDelegateType` 7; `IsKnownGenericTypeAssignable` 45→15 and `IsFunctionTypeAssignable` 31→14, both now zero-classification. `Analyzer.cs` 22,409→22,243 (19,680→19,538); 13 routed sites → `AnalyzerAssignabilityFacts.nl` (408 lines, 2 classes) | `IsAssignable` is ONE strongly-connected component with 8 other members, so the ROOT cannot move until `ResolveType` moves — the duck arm's `MethodSignaturesMatch` makes 128 live `ResolveType` calls that RECORD into the semantic model and REPORT. `IsCollectionType`'s reflection arm had to be gated on `IsGenericType && !IsGenericTypeDefinition`: the original read `Type.GenericTypeArguments` (= `IsConstructedGenericType ? GetGenericArguments() : EmptyTypes`), so using `GetGenericArguments()` without the gate would have handed callers a type PARAMETER as the element type | 420,946 differential cells / 0 mismatches / 0 throws; before/after transcript byte-identical, md5 `d08a772ab66302ed525444685ce02683`; ORACLE_DIFFS 0 / 40 targets; 5 fixtures 26 diags; 64/64 assemblies byte-identical; contracts 1,596→1,607; gate 17m08s |
| 017 slice 5 | `a60260357` | 7 whole C# members deleted, 210 lines — the entire TypeInfo→CLR `Type` conversion funnel: `TryConstructDelegateType` 45, `TryConvertTypeInfoToClrType` 36, `TryConstructKnownGenericType` 35, `TryConvertTypeInfoToClrTypeForBinding` 66 (with doc), `TryConstructRuntimeUnionType` 12, `TryConvertNullableType` 8, `IsJsonTypeInfoGenericName` 3. `Analyzer.cs` 22,608→22,409 (19,848→19,680); 40 routed sites (29+10+1) → `AnalyzerClrTypeConversion.nl` (439 lines, 1 class, 18 members) | `_wellKnownTypes` is NOT readonly — null until `LoadSystemAssemblies`, null again in `Dispose` — and the NULL STATE IS LIVE (it selects the `BuiltInRuntimeClrType` runtime-type fallback). So the owner is REBUILT at exactly those two mutation points rather than captured once or given a setter; its fields stay immutable after construction. This rebuild-not-mutate discipline is the pattern slices 6, 12C and 13 inherit. Slice 3's claim that the funnel is blocked because its arms "recurse into `ResolveType`" was measured FALSE | 1,682 differential cells over 800 TypeInfo shapes / 0 mismatches / 5 cells agreeing on a THROWN exception; before/after transcript 1,170 rows byte-identical; ORACLE_DIFFS 0 / 40 targets; 6 fixtures 39 diags; 64/64 assemblies byte-identical; contracts 1,585→1,596; gate run by COORDINATOR, verdict pending (session hit the no-progress watchdog) |
| 017 slice 4 | `ac389ecac` | 2 C# methods deleted, 20 lines (both `ResolveTypeAlias` overloads); 143 in-class call sites routed to `_declarationContext.ResolveDeclaredAlias`; +5 mechanical C# lines in `DeclareType`. `Analyzer.cs` 22,622→22,608 (19,862→19,848) → +43 lines / 3 members on `AnalyzerDeclarationContext.nl` (82→85 members) | The unification is instance-only: `RegisterDeclaredAlias(filePath, alias)` writes `filesByType[alias]` and NOTHING else. `TryGetCanonicalType`'s `is not AliasTypeInfo` exclusion MUST STAY (adopting the canonical type would replace the `AliasTypeInfo` with its target and change every alias-naming diagnostic) and `RegisterCanonicalType` is NOT reusable (it writes `typesByFile[file][name]`, poisoning the context's own alias resolution). The DELETION LICENCE was measured, not argued: the full suite with the branch probe armed reports `b1=103 b2=0` — the C# `ResolveType` arm of the alias funnel is DEAD across suite, corpus and every fixture | counter flip `aliasSeen=36 b1=0 b2=36` → `b1=28 b2=0`, b2 total 523→0 across 10 targets; ORACLE_DIFFS 0 / 40 targets; FIXTURE_DIFFS = 1, a false positive BEING REMOVED (an NL202 that printed the internal `NSharpLang.Compiler.AliasTypeInfo` as `expectedType`); 64/64 assemblies byte-identical; contracts 1,581→1,585; gate 831s |
| 017 slice 3 | `0dee71b98` | 4 C# units deleted, 271 lines: the nested `internal sealed class WellKnownTypes` (173, the MLC fact bag with its two-probe `Resolve`, required-type throws and lazy `RuntimeUnionOpen`/`RuntimeResultOpen`), `TryGetKnownOpenGenericType` 32, `TryConvertBuiltInTypeInfoToRuntimeClrType` 28, and the inline binding-surrogate table (28→4). `Analyzer.cs` 22,873→22,622 (20,087→19,862); 7 routed sites → `AnalyzerWellKnownTypes.nl` (225 lines, 52 members) + `AnalyzerWellKnownTypeFacts.nl` (212) | A RECUT: the recorded slice-3 target rested on a premise measured FALSE — `ResolveTypeAlias`'s pure branch fires 0 times and its C# `ResolveType` branch 36, because `Analyzer.cs`:369 declares an alias as a FRESH `AliasTypeInfo` while `filesByType` is keyed by reference identity. The two open-generic tables are NOT merged: the surrogate table lacks `Result`, `NSharpLang.Runtime.Result` and both `JsonTypeInfo` spellings, and merging would silently widen the surrogate surface (a `Result<,>` rebuilt with `object` surrogates names a type the program never wrote) | 692 differential cells / 0 mismatches (comparison by value OR THROWN exception type, which pinned a real `TypeLoadException` on `void[]`); end-to-end funnel transcript 146 rows byte-identical before/after; ORACLE_DIFFS 0 / 40 targets; 5 fixtures 37 diags; 64/64 assemblies byte-identical; contracts 1,571→1,581; gate 13m49s |
| 017 slice 2 | `9249b4eb0` (landed); baseline `dfec28f2a` | 8 whole C# `private static` predicates deleted, 66 lines, ZERO C# added: `TryCreateFunctionTypeInfoFromGenericDelegate` 33, `GetFunctionParameterModifier`+`NormalizeDelegateParameterModifier` 13, `IsCallableReferenceType`+`IsMethodGroupReferenceType`+`HasSourceFunctionIdentity` 12, `IsRuntimeDelegateType` 5, `IsSpanTypeName` 3. `Analyzer.cs` 22,938→22,873 (20,139→20,087); 21 routed sites → `AnalyzerCallableReferenceFacts.nl` (148 lines, 7 members) + 9 lines on `AnalyzerConversionFacts` | `IsSpanTypeName` is filed with the CONVERSION family, not the callable one, because its only consumer is `IsArrayToSpanAssignable` — it gates an implicit conversion. The analyzer's span spelling set is a STRICT SUPERSET of `LoopSequenceTypeFacts`'s same-named file-private helper (which matches only the unqualified pair); they were NOT merged and the difference is pinned by contract. An identically-named `GetFunctionParameterModifier` in `CompletionEngine.cs`:751 has an extra `index < 0` guard and was deliberately left alone (a second ratchet row) | 271 differential cells / 0 mismatches, including 9 cells loaded into a real MetadataLoadContext to pin the load-context asymmetry; ORACLE_DIFFS 0 / 40 targets; 4 fixtures 15 diags; 64/64 assemblies byte-identical; contracts 1,561→1,571; gate 13m44s |
| 017 slice 1 | `dfec28f2a` | 7 whole C# `private static` methods deleted, 122 lines, ZERO C# added: `IsReflectionAssignableFrom` + `GetInterfacesSafe` + `GetBaseTypeSafe` 36 (the last two were bodyless pass-throughs, vestiges of a removed try/catch, INLINED into the owner's walk), `IsReferenceType` 31, `IsImplicitNumericConversion(TypeInfo,TypeInfo)` 25, `IsImplicitNumericConversion(Type,Type)` + `GetNumericTypeFullName` 30. `Analyzer.cs` 23,060→22,938 (20,246→20,139); 26 routed sites → `AnalyzerConversionFacts.nl` (254 lines, 1 enum + 1 class, 9 members) | The arc opens at the BOTTOM of `IsAssignable`'s dependency tree, not at a detour. The two C# numeric tables were the SAME policy written twice in two vocabularies; the owner states the widening relation ONCE over a `NumericConversionKind` and reaches it through two DISJOINT name maps (`SourceNumericCode`, `ClrNumericCode`), with cross-vocabulary behaviour preserved exactly and pinned by explicit NEGATIVE contracts | 2,400 differential cells / 0 mismatches (529 + 900 + 900 + 71); ORACLE_DIFFS 0 / 40 targets; 3 fixtures 14 NL202; 64/64 assemblies byte-identical; contracts 1,554→1,561; suite 3,193/3,193; gate 13m47s |

**Durable findings (017).** The end state, the driver protocol and the owner-lifetime rules are in §3.4.

- **THE FILE CRITERION settles task boundaries.** 017's and 018's completion criteria are both FILE-scoped
  (`Analyzer.cs` vs `Performance/SystemsAnalyzer.cs`), so "which FILE's zero-policy state needs this member
  gone" decides ownership, not subject matter. Slice 24's subject-matter line had made 017's terminal state
  unreachable while advancing 018 by nothing, and its "reachable only from the call walk" premise was also
  FALSE (slice 60).
- **A RECORDED WALL IS EVIDENCE WITH AN EXPIRY DATE — re-measure it by EXECUTION before honouring it.** Two
  were retired that way and must NEVER be re-priced: `Assembly.get_FullName`/`AssemblyName.get_Name`
  (slice 65) and the whole two-catalog-row `PropertyInfo.Name`/`FieldInfo.Name` wall slice 55 had priced
  (slice 56, root-caused to the catalog being the legacy planner's surface — §3.3).
- The brief was WRONG about its target's size in EIGHT CONSECUTIVE SLICES (55–62, and again in 64), always
  because it counted DISPATCH ROOTS rather than exclusive closures: 8 → 14 members, 4 → 5, 99 → 396 named
  lines, 401 → 1,188, 183 → 772, 111 → 379. Re-run caller attribution with the extractor re-validated
  against the previous slice's recorded extents before quoting a line count.
- **A TWO-CALLER PREDICATE DIES WHEN THE SECOND CALLER MOVES, AND NEVER BEFORE** (`IsRangeLikeType` at 58,
  `IsIndexLikeType` at 59) — which is why `range` and the ref/out pre-cut had to be one slice.
- Owner merges are decided by what is SHARED, not by driver shape: slice 56 REFUSED to merge `index` and
  `array` (they shared only a driver shape), slice 57 MERGED `new` and `with` (they shared a 196-line rule,
  two reports and the NL202 gate), and slice 58 could do NEITHER — assignment needs the operator family and
  the operator family needs the write-target reports, so one owner would be a CYCLE the language cannot
  express.
- A family cannot be split along the ARM axis when shared tables have callers in BOTH arms: `GetNumericName`,
  `IsIntegralType`, `GetUnaryNumericPromotionType` and `TryResolveOperandClrType` each do, so unary-first
  and binary-first would each leave the other relaying four tables (slice 53).
- Not every family is a WALK: `ResolveIdentifier` takes ZERO expression steps across its whole closure, so
  it moved with no request type, no state, no phase and no driver — the arc's first expression family with
  no driver loop (slice 54). A pure SINK needs none either (slice 39's boolean conditions).
- The expression territory needed exactly ONE new protocol shape, the ANSWERING DRIVER: all ELEVEN
  pre-existing drivers return `void` and carry answers only INWARD via `Supply`, because no statement or
  declaration walk had ever had an answer to carry OUT. `Result(state)` plus a `TypeInfo`-returning loop is
  ten lines (slice 49).
- A hoisted count-exact schedule was REFUTED BY COUNTEREXAMPLE twice: an overload group holding a
  receiver-style GENERIC candidate that LOSES fires the receiver ONCE, not three times (slice 24); and an
  earlier lambda's ANSWER changes a later lambda's expected signature, with 91 of 173 lambda analyses run
  against a signature the FINAL bindings do not give (slice 21).
- **Reading a cached type back out of the SEMANTIC MODEL is UNSOUND**: on `Read.Tag("mg")` the model holds
  the permissive `FunctionTypeInfo` recorded by the callee walk while the walk's own analysis answers
  `unknown` and IS THE SOLE PRODUCER of the NL411 — a cache read would have returned the wrong type AND
  DELETED a user-visible diagnostic. Re-analysis is not idempotent in general (78 corpus REPEATs answered
  differently) (slice 17).
- **A PHASE RANGE ROUTED BEFORE A FALL-THROUGH MUST BE DISJOINT FROM EVERYTHING THE FALL-THROUGH CAN SEE.**
  The reflected bind was numbered 20–26 while `AdvanceCall` routes 14–17 then falls through to the
  N#-method-group return owning 18–23, a range appearing in no listed case. Caught only by the self-host
  oracle; renumbered 30–36 (slice 62).
- NO step kind is ever renumbered and no gap is reused — a kind is a value ~40 contracts pin — and a
  row-by-row step-kind differential is deliberately NOT taken when kinds retire by design, because that
  difference IS the deliverable (slice 37, honoured in 56, 60–63).
- Signature shapes are REDESIGNED at the boundary, not transliterated: `bool` + `out int score` becomes a
  single `int` with `-1` outside the value's real range (zero is a genuine score); two `out`s become a
  three-way VALUE because C# encoded "does not match" and "matches but carries no information"
  identically; an `out` parameter becomes a nullable RETURN read with `is { }`, preserving `&&`
  short-circuit (slices 2, 15, 17).
- An EMPTY params tail is NOT special-cased by the missing-argument phase: `RequiredParameterCount` is the
  only rule, so a signature declaring none is required IN FULL and reports its empty tail. Writing the
  "obvious" exemption would have made the filler and the arity tables disagree (slice 15).
- Landing the diagnostic-span resolver was the arc's unlock: it was the LAST C# dependency of the source
  binder's reporting family, converting an arm slice 15 had measured as "cannot move" into a mechanical one
  in the same slice. And slice 15's claim that "an N# owner returns a class, so all 113 sites change shape"
  is FALSE — C# positional deconstruction binds to an N#-emitted `void Deconstruct(out,out,out)`, so every
  `var (line, column, length) = …` survived verbatim (slice 16).
- The same expression SPANS DIFFERENTLY in value and statement position (as a value an unnamed form
  measures one token; as a statement the finding is "this has no effect" and runs to the end of the written
  line), and an assignment TARGET never widens to a stable path while the general expression span does
  (slice 16).
- The 12C boundary rule: overrides and resolvers cross the C#/N# boundary as DATA, never as a function —
  12B's temporary `Func<Type,object>` cast was erased by `AnalyzerReflectionTypeOverride`, and a
  `Func<TypeReference,TypeInfo>?` resolver was deleted outright by making its five call sites pass the
  containing type explicitly. `ApplyReflectionBindings` HAD to come too, because three of the four override
  sites closed over a CONDITIONAL and the second arm is the `Bound` rule, unrepresentable without the
  binding walk — and the two rules are NOT interchangeable (slices 12B, 12C).
- `NullabilityMetadata.cs` deleted whole with ZERO C# added anywhere, and its differential caught what
  reading would not: testing `[NotNullWhen]`'s constructor argument with `ArgumentType == typeof(bool)` is
  WRONG under a `MetadataLoadContext` and silently dropped the flow prefix from every MLC-loaded signature
  (slice 12B).
- Admitting an external type is CATALOG DATA and no call plan was needed — adding one would have been a BUG
  (§3.3). `CustomAttributeTypedArgument.get_Value` bound only after the 153-line plan block was REMOVED
  (slice 12A).
- The pending-pair PROTOCOL was the arc's one concession and did not survive: 12C ABSORBED both shells and
  the recursion became simply a call (slices 6, 12C).
- Behaviour is PRESERVED, not improved, even where the port makes a defect visible: `System.Array.Sort(points.x)`
  gets the wrong tailored diagnostic; the match arm join is under-specified so `Dog` then `Animal` types as
  `Dog`; `ValidatePackageName` is reachable only through parser error recovery so it reports `'<error>'`.
  Improving them is a language decision, not a port's (slices 59, 60, 66).
- Repeated contract failures were the CONTRACT being wrong, not the port, for seven consecutive slices
  (57–59 and back) — 13 of 17 first-run failures in slice 54 were one fact
  (`AnalyzerScopeStack.RecordVariable` writes the SEMANTIC MODEL's scoped table only, not the lexical
  scope), and ZERO were production bugs.
- The overload merge was NEARLY LOST: C# passes `new[]{existingFunction}` alone and the port's first draft
  passed BOTH, which would have made every overload in the language a duplicate-declaration error. Caught by
  re-reading the C# against the port ARGUMENT BY ARGUMENT before any oracle — a corpus without overloads
  would have passed it (slice 66).
- Slice 63's region-by-region census OVERTURNED the standing 017 completion assessment, which claimed
  exhaustiveness while omitting the attribute validator (48 members / 957 lines), the import family
  (14 / 435), the scope/symbol/default-parameter family (9 / 288) and a ~108-line expression tail — ~1,815
  lines of policy across ~80 members. The zero-policy review must run LAST.
- Slice 64 added NO DRIVER and that is the defining measurement: every collaborator was already N#-owned
  and published, so 959 lines of policy left C# for ONE line of routing.
- `AnalyzeStatement` was proved TERMINAL as a reviewed zero-policy host rather than moved (26 arms, one
  call each; order carries no meaning because all case types are direct mutually exclusive subclasses), and
  `EmptyStatement` was reachable and silently unhandled — a decision nobody had written down, now written
  at a cost of one line and zero behaviour change (slice 45).
- Two slots, not one frame: a class moves BOTH `CurrentClass` and `CurrentTypeName` while a struct, record
  and interface move only the NAME, so a struct nested in a class is analysed with that class still
  current — and the forward-reference first pass is a CLASS's alone; levelling it would have made a forward
  reference between two STRUCT methods resolve where it does not today (slice 48).
- Accessors are a PAIR, not a body: the scope-balance invariant is per ACCESSOR, so `{ get set }` opens TWO
  scopes and absorbing them into the function walk would have weakened three passing slice-44 contracts
  (slices 46, 47).
- Vocabularies that look identical stay SEPARATE with negative contracts pinning the disjointness (the two
  numeric tables of slice 1; the binding-surrogate open-generic table as a strict subset in slice 3;
  `IsSpanTypeName` vs `LoopSequenceTypeFacts`' in slice 2), and existing C# diagnostics tests are never
  hand-mapped to contracts — they STAY and execute against the N# owner, which is strictly stronger.
- `char.IsLower`'s absence from the columnar `System.Char` catalog was the arc's FIRST REAL WALL and its
  first toolset repin, and approximating around it is a SILENT behaviour change (`IsLetter && !IsUpper`
  accepts title-case, `ToUpperInvariant(c) != c` refuses `ß`, an ASCII range refuses `é`) — every
  approximation changes which identifiers get NL903 (slices 46, 48).
- NEXT-TASK HANDOFF measured at slice 67: `Performance/SystemsAnalyzer.cs` at 2,390 lines / 171 extents, AT
  EPOCH, one production consumer, 19 codes NSYS001–NSYS180 all declared in that one file.

### 4.7 Task 016 — the parser front end (complete; `Parser.cs` DELETED; box CHECKED)

Outcome: `src/NSharpLang.Compiler/Parser.cs` (7,116 lines) and the `ParseResult` record it solely produced
(14 lines) are DELETED — 7,130 C# lines out, 0 C# in — and `ColumnarParserRecovery.ParseFileAst` is the
sole parse + ordered-diagnostic authority for production and for every test in the repository. The arc ran
stages 1–17 (family-by-family byte-exact parity against Parser.cs), then N+1 → N+1c (the AST hierarchy
migration and full node-tree materialization, 407/407 in-repo files byte-exact), then N+2 (the production
cutover) and N+3 (the deletion). Suite 3,193 → 3,193 across the deletion: no test file and no `[Fact]` was
removed, so the 2,021 C# xunit parser assertions now execute against the N# owner. Only N+2 and N+3 were
IDE-affecting and both ran the VS Code-enabled gate with the extension rebuilt and reinstalled.

| slice id | commit(s) | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| Complete input materialization | `c2379140a`, `7f747d76a`, seed `2ea07788e` | Full 17-method ColumnarProgramInputBuilder replaces 1,033 C# lines; eight canonical lookups target N# directly | Preserve sentinel/copies, declaration order, partial out state and trace finally; private constructor requires N# visibility propagation; installed SDK self-host accepted | native126+39, parser2, owner IL18; gate574/7943, installed probe15/self-host7943 |
| 016 note (gate-bar note) | no commit | none | Only the two production-touching stages (N+2 cutover, N+3 deletion) needed the IDE bar; Stages 1-8 added self-contained N# owner files plus native contracts with NO production/LSP wiring, so the non-VS-Code gate sufficed until cutover. | 2 IDE-bar runs; Stages 1-8 non-IDE |
| Task 016 status (COMPLETE) | `9f2dd9572` (landed) | `Parser.cs` gone from production, LSP and every test; `ColumnarParserRecovery` is the sole parse + ordered-diagnostic authority | Completion criterion is the FILE being gone, not "a reviewed zero-policy host". The one residual — translating 2,021 rerouted C# parser assertions into native `.tests.nl` contracts — is BOOKKEEPING, moves no ownership, and does not gate the checkbox. | capability arc stages 0-17 closed; 432 native parity contracts at Stage 17; owner 6,855 lines then; contracts 1,217/1,217 at N+1c tranche 2 |
| 016 stage N+3 (Parser.cs deletion arc) | `53e272711` (landed) | DELETED `src/NSharpLang.Compiler/Parser.cs` (−7,116) and `ErrorReporting.cs`'s `ParseResult` (−14); 53 parse sites in 20 test files rerouted to `ColumnarParserRecovery.ParseFileAst`; owner gained `FileParseAst.Success` | Rerouting 2,021 parser assertions beats deleting them: reroute makes each an EXECUTABLE proof obligation on the N# owner over a synthetic surface the 27,694-source corpus never reaches. Deleting on a mapping argument trades executable coverage for prose. | 7,130 C# deleted / 0 added; −7,264 C# / +53 N#; unit 3,193→3,193; contracts 1,554/1,554; audit 18/18; IL 78/78 byte-identical, PRODUCT_IL_DIFFS=0; full VS Code gate EXIT 0 13m48s, 105 steps, 36 VS Code tests |
| 016 stage N+2 (production cutover) | `4d7a7cb79` (landed) | all 12 production consumers (MultiFileCompiler, Analyzer x4, Formatter, CLI FormatSource+Lint, FixApplicator, CodeIntelligenceService, DocumentManager, PlaygroundCompiler) routed to the N# owner; owner gained leaf class `FileParseAst {CompilationUnit, Errors}` | Six owner parity defects were invisible to the tranche-11 probe and only cutover-grade fuzz found them: `TokenTypeToString` has no `Assign` case (renders "assign", not "="); `ParseParameterListRecovery` must anchor on `Previous` EACH iteration, not the list's opening token; `SplitGreaterDepth` resets ONLY in Synchronize*, so an owed `>` crosses a member boundary. | 27,694 sources / 0 mismatches (514 whole-tree + 452 malformed + 26,728 fuzz over 11 seeds); 88/88 assemblies byte-identical, PRODUCT_IL_DIFFS=0; 9 C# files all net-negative; unit 3,193; contracts 1,550; VS Code gate EXIT 0 13m44s |
| 016 stage N+1c tranche 11 (error-node materialization) | `b0ad09fd9` (landed) | owner reproduces EVERY Parser.cs synthetic recovery artifact (9 `IdentifierExpression("<error>")` sites, the `IdentifierPattern` terminal, 3 `SimpleTypeReference("<error>")` substitutes, the `<error>`-named placeholders, the synthetic ctor/local-fn/on-lambda artifacts); zero declines remain | Decision RULED: reproduce every site rather than decline — a declining owner cannot serve the LSP, whose files are malformed most of the time. The multi-line SourceSpan gate is RETIRED: `SourceSpan`'s 4-arg primary constructor is public and emits fine. | 407/407 in-repo, 513/513 whole tree, malformed corpus 453/453 (was 262/453), fuzz 10,560/10,560 = 11,526 sources 0 mismatches; contracts 1,550 (+26, zero retained declines); owner 9,358→9,371; member count unchanged at 280 |
| 016 stage N+1c tranche 10 (10a+10b statement bodies) | `dc0824063` (landed) | whole Statement family + block-bodied lambda (10a) and the member-BODY consumers — function/method/ctor/property/indexer bodies, local functions, test-DSL declarations (10b) | `ColumnarParserRecovery` has reached the columnar front-end's PER-CLASS MEMBER CEILING: adding ANY member function makes `ParseColumnarStructInfoInto` decline the whole class (`NL103 … Declined at parse.struct`) regardless of name/signature/body. Raising it means a KERNEL change, which trips the two-stage bootstrap wall — so inline, or delete an existing member first. | owner 8,614→9,358; tests 4,004→5,170; contracts 1,524 (+82); whole-file sweep 404/407 (was 26); 4 recorded owner divergences retired |
| 016 stage N+1c tranches 9b+9c | `538a9d5c0` (landed) | argument/element-list forms (call/with/new/tuple/array/alloc/stackalloc) and match+patterns / interpolated strings / lambda literals — the expression surface completes except the block-bodied lambda | Parser.cs's `AppendText`/`EmitText`/`AdvancePosition` local closures are INLINED over plain locals (N# has no first-class Func) and deliberately NOT parser fields, so a nested interpolated string inside a hole cannot clobber the outer text buffer. | owner 8,037→8,601; tests 2,673→4,004; contracts 1,438 (+79); triangulation 79/80 (sole non-match = the intended block-lambda decline); whole-file 26/407 |
| 016 stage N+1c tranche 9a | `20335ae4b` (landed) | single-operand / type-carrying postfix + keyword-primary forms (member access, index, is/as, await/must/throw, typeof/nameof/sizeof, checked/unchecked, cast, spread) | The no-stub gate is the proof instrument: a form sets `.Node` only when every operand carried one, so a deferred form declines — "live materializes vs owner declines" is the STRONGEST owner==Parser.cs evidence, stronger than a match. | owner 7,946→8,037; tests 2,293→2,673; contracts 1,359 (+25); triangulation 24/24 |
| 016 stage N+1c tranche 8 (composed operator tiers) | `f46bac09a` (landed) | every binary/range/unary/postfix/ternary/assignment tier returns its byte-exact node; `ParseRequiredExpressionAfter` now returns `Expression?`; field initializers materialize | Binary nodes anchor on the OPERATOR token, not the left operand. The 3 ExternalAssemblyScan failures are PRE-EXISTING Debug-layout infra tests, verified identical 3/3 on the stashed baseline — environment artifacts, not a regression. | owner 7,731→7,946; tests 1,878→2,293; contracts 1,334 total / 1,331 pass (+37 all green); triangulation 34/34 |
| 016 stage N+1c tranche 7 (leaf/primary tier) | `e5324b24e` (landed) | leaf atoms + single-expression parenthesized form materialize; value-bearing enum members unlocked | Parser.cs's enum string-value inference replicated exactly: the FIRST member's `StringLiteralExpression` value infers `EnumType.String` only when there is no explicit `: int or string` backing type. | owner 7,654→7,731; tests 1,538→1,878; contracts 1300/1300 (+19); triangulation 14/14 plus a whole-file DeclarationEnums.nl match |
| 016 stage N+1c tranche 6 (type params, base lists, remaining type bodies) | `067180e91` (landed) | `ParseTypeParameters`/`ParseBaseTypeList`/`ParseUnionBody`/`ParseEnumBody`/`ParseSoaRecordBody` return real lists; type-alias and newtype materialize; `hasTypeParams`/`hasBaseList` gates relaxed | The base-list DISPATCH differs per kind (Parser.cs :977-978, the NL010-era single-colon finding): a class splits [0] to BaseClass and [1..] to Interfaces; struct/record take the whole list as Interfaces; interface takes it as BaseInterfaces. | owner 7,473→7,654; tests 1,074→1,538; contracts 1281 (+26); triangulation 24/24 (21 synthetic + 3 whole-file) |
| 016 stage N+1c tranche 5 (richer TypeReference family) | `7b29042bf` (landed) | the stage-15 type grammar returns byte-exact TypeReference nodes; `ParseFieldTypeReference`/`ParseParameterTypeReference` no longer restricted to single-token simple types | Emitter gap: assigning through a list-index + property chain (`elements[0].Type.Span = …`) declines the columnar backend (NL103 emit.statement.block-child node-kind-23) — bind the element and its inner type to LOCALS first. `T?[]`'s span is NOT token-length-extended: a distinct span rule. | owner 7,270→7,473; tests 719→1,074; contracts 1255 (+17); triangulation 15/15 (11 synthetic + 4 whole-file) |
| 016 stage N+1c tranche 4 (modifiers, primary-ctor params, argument-free attributes) | `feaaef5a3` (landed) | `ParseModifiers` returns the byte-exact `Modifiers` bitmask, `ParseParameterListRecovery` returns `List<Parameter>`, `ParseAttributes` returns `List<AttributeNode>`; five name parsers thread them | MILESTONE: first WHOLE-FILE `ParseFileAst(corpus) == golden` on three real corpus files, each golden triangulated against LIVE Parser.cs via `nlc query ast`, so owner == golden == Parser.cs. | owner 7,117→7,270; tests 520→719; contracts 1238 (+13); 3 whole-file corpus equalities; multi-flag bitmask Public\|Sealed = 129 |
| 016 stage N+1c tranche 3 (members through type bodies) | `a721fe590` (landed) | nesting-safe `TypeMemberStack` + `AddDeclaration`; `ParseTypeBody` returns its member list; `FieldDeclaration` and `SimpleTypeReference` materialize | Byte-exact spans ARE achievable without value-struct construction: `SpanFromTokens(t,t)` is value-equal to the static factory `SourceSpan.FromStartAndLength(t.Line, t.Column, t.Value.Length)`, and a static factory returning the struct emits where `new SourceSpan(...)` declines. | owner +106/−38; tests +141/−5; contracts 1225 (+8); no in-repo `.nl` file fit the subset, so goldens were triangulated via `nlc query ast` |
| 016 stage N+1c tranche 2 (ClassDeclaration; tranche-1 blocker DISPROVEN) | `7f18ad342` (landed) | `ParseClassName` materializes `ClassDeclaration` via the fully-qualified `new NSharpLang.Compiler.Ast.ClassDeclaration(...)`; harness `Golden.AddClass` same | OVERTURNS tranche 1: the "constructor planner declines nullable-generic-list args when a `BaseClass: TypeReference?` param is present" theory is WRONG. Real cause is a SIMPLE-NAME TYPE COLLISION with test-helper classes in `AnalyzerDeclarationContext.tests.nl` under a tests-enabled build; FQN resolves it, no planner change, no wall. | owner +7 lines; contracts 1217 (+2); four empirical disproofs (tests-excluded build emits; empty-list variant also declines; null scores 4; the helper's own `new ClassDeclaration("X")` is green) |
| 016 stage N+1c tranche 1 (CompilationUnit container + FileImports + type skeletons) | `b212eef1f` (landed) | owner constructs the production `CompilationUnit`, FileImport statements and empty-body struct/interface/enum/record declarations; new `ColumnarParserAst.tests.nl` with the `AstEq.Diff` reflection deep-equal comparator | The AST harness had to be native `.nl` because C# `tests/*.cs` is RATCHET-BLOCKED — a new `.cs` trips OWN003 and growth trips OWN004. Its ClassDeclaration "emitter gap" diagnosis was later DISPROVEN by tranche 2. | owner 6,937 (~+63); contracts 1215 (+13, incl. a negative self-check proving the comparator is not vacuous) |
| 016 stage N+1b (AST-hierarchy migration) | `0bbce8e1f` (landed) | ~110 AST types moved from C# records to N# classes in 3 new `.nl` files; DELETED `Ast/Declarations.cs` (238), `Ast/Statements.cs` (225), `Ast/Expressions.cs` (381) — the C# `Ast/` directory is gone | The migration is ALL-OR-NOTHING at the base: C# records cannot derive from N# classes, so moving `AstNode` forces every derived node and the mutually-recursive helper cluster. N# emits data members as public FIELDS (C# records exposed properties) and emits classes WITHOUT the CLR abstract flag. | 844 C# lines removed, net non-N# −846; unit 3190/3190; contracts 1202; LanguageServer 273/273; 159-assembly IL fingerprint diff EMPTY; reviewedHead d7f043fb→1be7f7cb4c07e417 |
| 016 stage N+1 (AST/facts bridge, first increment) | `e50953baf` (landed) | new `PreambleAst` result class + `ParseFilePreambleAst`; `ParseNamespace`/`ParsePackage`/`ParseImport` materialize the production Namespace/Import/Package nodes | The CompilationUnit container was an ASSEMBLY-DEPENDENCY block, NOT an emitter gap: the dependency runs Compiler → BootstrapServices and never the reverse, so the upstream owner cannot NAME the C# container types (every BootstrapServices `.nl` takes `CompilationUnit` as `object` + reflection). | owner 6,855→6,937 (+82); tests 5,711→5,836; contracts 1202 (+8) |
| 016 stage 17 (residual [5]; parity ledger CLOSES) | `cf87d87e4` (landed) | garbage-type cascade shapes + the type-alias underlying-type consumer; `ParseTypeBodyIfPresent` renamed to `ParseTypeBody` and made UNCONDITIONAL | Parser.cs ALWAYS parses a type body (`Consume('{')` + `ParseMemberList`, :970-971); the owner's `if !Check('{') return` simplification diverged for a non-`{` offender. Deferral ledger closed: the EOF-length-clamp class is PERMANENTLY UNMATCHABLE at the CompilerError level, and the table-row HANG is PRODUCTION-BUG-GATED. | contracts 1194 (+22); owner 6,841→6,855; tests 5,347→5,711; residual map [1]-[5] ALL DONE; chip task_1f371371 filed, duplicate task_9babb6f4 dismissed |
| 016 stage 16 (test DSL + attributes, residual [4]) | `550b174fc` (landed) | test/setup/teardown declarations, the table-driven `with (params) [ rows ]` grammar, and attributes at top-level, member AND parameter positions | The malformed table-driven ROW shapes HANG the PRODUCTION parser: Parser.cs `ParseTestDeclaration` :590-604 has no no-progress guard, so `ParseExpression` spins on a `}`/`]` terminator in row position. `nlc check` spun >12s. The faithful model would hang the contract suite, so those shapes are pinned only at EOF. | contracts 1172 (+25); owner 6,640→6,841; tests 5,069→5,347 |
| 016 stage 15 (richer type references, residual [3]) | `822f3bedd` (landed) | union / postfix array-nullable / byref / tuple / `Func<>` type grammar; RETIRED the narrower `ParseSimpleTypeReference` and rerouted its 3 callers | Only ONE genuinely new report exists in the whole type grammar — the union NL103 "Expected a type after a pipe"; everything else reduces to an already-owned primitive. `Func` does NOT call `ReportMissingGenericTypeArgument`, so `Func<>` diverges from `List<>`. Array/nullable-array closes are lookahead-guarded and can never fail. | contracts 1147 (+33); owner 6,520→6,640; tests 4,731→5,069 |
| 016 stage 14 (member grammars + type bodies, residual [2]) | `14ddbea27` (landed) | member dispatch, methods, constructors, indexers, properties, positional/base lists, and the union/enum/soa bodies; ~18 new parser methods; retired the stage-2 deferred non-`{` found-other for record/interface/union/enum/soa | `ReportMissingReturnTypeMarker`'s length is the NAME's length (`func A() int` reports length 1, `func Foo() int` reports 3). A body-less METHOD gets no missing-body report (abstract/interface methods are valid) — unlike a local function. Union/enum/soa bodies each have their own loop and own missing-`}` NL106. | contracts 1114 (+36); owner 5,826→6,520 (+694); tests 4,303→4,731 |
| 016 stage 13 (remaining statement kinds, residual [1]) | `555df048a` (landed) | yield/break/continue/throw/try/using/lock/switch/allow/alloc/unsafe/assert/preprocessor/local-function/await-foreach/off, C-style `for`, tuple deconstruction, typed declarations, `on` subscriptions; `ParseBlockBody` refactored into `ParseBlockStatementsLoop`+`ParseBlock` | A LOCAL function uses plain `ConsumeIdentifier` for its name, NOT the keyword-anchored `ConsumeDeclarationName` used at top level. "Expected block statement after lock" is UNREACHABLE dead C# — `ParseBlock` always yields a block. | contracts 1078 (+45); owner 4,854→5,826 (+972); tests 3,784→4,303 |
| 016 stage 12 (interpolated-string hole grammar) | `e9df04cb2` (landed) | full `$"…"` char-scan port plus `ParseHoleExpression` (state save/swap/restore around a fresh sub-token stream); added a STABLE position-sort to `ParseFilePreamble` | Hole diagnostics BYPASS the outer panic gate: Parser.cs appends the sub-parser's errors via `_errors.AddRange(...)`, and each hole's sub-parser has its own `_panicMode` — so two bad holes both report, and a hole error records even while the outer parser is mid-panic. The stable position-sort mirrors the CLI's `DeduplicateAndSortDiagnostics` and is a proven no-op for every already-ordered family. | contracts 1033 (+21); owner 4,476→4,854 (+378); tests 3,516→3,784 |
| 016 stage 11 (alloc / stackalloc / lambda + is/as) | `6b0cc3918` (landed) | is/as arms on `ParseRelational`, alloc+stackalloc primaries, both lambda prefixes plus `IsLambdaExpression` and `ParseMultiParameterLambda` | `IsLambdaExpression`'s bounded lookahead admits ONLY a well-formed `( ident, … ) =>`, so `ParseMultiParameterLambda`'s ConsumeIdentifier / RightParen / Arrow sites can never fire — the only reachable lambda error is the missing body. The invalid-relational default (:4177) is an unreachable dead arm. | contracts 1012 (+31); owner 4,302→4,476 (+174); tests 3,146→3,516 |
| 016 stage 10 (postfix call/index/generic-call/with + first keyword-primary tranche) | `e0a132afb` (landed) | postfix loop, `ParseArgumentList`, and the new/cast/tuple/typeof/nameof/sizeof/checked/unchecked/array primaries | `with {…}`'s `EnsureProgress` does NOT reset panic — unlike the new-object initializer and match-case resets — so two bad `with` properties report ONCE while two bad object-initializer members report TWICE. `IsCastExpression`'s nested scan closures were lowered to methods over two scan-state fields (N# has no first-class Func). | contracts 981 (+40); owner 3,564→4,302 (+738); tests 2,741→3,146 |
| 016 stage 9 (closing-delimiter recovery) | `2e5e9cf6c` (landed) | `TryReportMissingClosingDelimiter` port + owner-span/unmatched-opening scanners, the block and type-body missing-`}` NL106 sites, and the parameter trailing-comma recovery; retired deferrals from stages 4-8 | `Consume` tries the recovery FIRST for a missing `)`/`]` (RightBrace is DECLINED) and returns a SYNTHETIC closing token so parsing continues; a MID-LINE offender that is not a boundary token DECLINES recovery and falls back to the plain NL102. N# has no reference-typed out args, so the port needed explicit result-carrier classes. | contracts 941 (+13); owner 3,091→3,564 (+473); tests 2,533→2,741 |
| 016 stage 8 (match / pattern family) | `dcd1c9c41` (landed) | `ParseMatchExpression`, the seven pattern tiers, `ParsePropertyPatterns`, and the full `GetHintForMissingToken` mirror | Match's per-case `EnsureProgress` boundary does NOT reset `_panicMode` — unlike the union per-case reset (:1216) and the object-initializer per-element reset — so one bad case cascade-suppresses the rest of the match until the enclosing statement/declaration boundary. | contracts 928 (+18); owner delta not recorded |
| 016 stage 7 (expressions family) | `132e05ed9` (landed) | replaced stage-6's shallow subset with the full 14-tier precedence ladder plus the unexpected-token / prefix-`+` / leading-`.` / ternary / dangling-operator / missing-operand / member-after-dot error families | The four INVALID-OPERATOR switch defaults (:3718, :4177, :4253, :4348) are proven UNREACHABLE dead arms — each switch is guarded by an exact-match fact that admits only tokens it already handles, so they cannot be reached byte-exact and are not modelled. | contracts 910 (+35); +9 dangling-per-tier and 10 negative contracts |
| 016 stage 6 (statement family) | `2a3dba6f1` (landed) | the real `func f() { … }` block-body grammar, `SynchronizeToNextStatement` sync point, per-statement panic reset, `_currentRecoveryBoundaryColumn` tracking | The recovery-boundary-column rule (`IsMissingOperandBoundary`) is what stops a dangling operator swallowing the FOLLOWING statement; the block's own missing-`}` NL106 was reproduced but not corpus-exercised at this stage. | contracts 875 (+25) |
| 016 stage 5 (generics / constraints) | `6a329280e` (landed) | `ParseTypeParameters`, `ReportMissingGenericTypeArgument`, the `ConsumeGreater` split-`>>` discipline, and the `where`-clause constraint validations | A type-parameter list closes with the GENERIC `Consume(Greater)`, not the split-aware `ConsumeGreater`, so its expected string is "greater". Classes do NOT take `where` clauses (verified: `class C<T> where …` cascades to 3 diagnostics). The Parser.cs "…not permitted in ." message TYPO is ported verbatim. | contracts 850 (+22) |
| 016 stage 4 (member / parameter / field declarations) | `eb8c6f949` (landed); record header is DUPLICATED in the source at two consecutive line pairs | real `ParseParameterListRecovery`, `ParseTypeBodyIfPresent`, `ParseMemberList` with the per-member panic reset, `ParseFieldMember` and the four Consume/type reporters; retired the stage-2 braced-kind `{`-offender case | `LooksLikeNextFieldAfterMissingType` is the heuristic that stops a following `Ident with : or :=` on a later line being swallowed as the current field's type. Parameter names anchor a missing name on the FOLLOWING type token; the parameter colon anchors on the parameter NAME. | contracts 828 (+17) |
| 016 stage 3 (malformed-literal family, NL105) | `32c1a7dad` (landed) | the three Parser.cs malformed-literal reporters ported, reached through the `func f() => <literal>` expression-bodied vehicle plus a minimal literal-reaching expression path | The malformed-literal family belongs to the PARSER model, not a separate lexer lane: the already-N# `Lexer.nl` only CLASSIFIES (sets `Token.IsTerminated`) and emits NO diagnostic; every NL105 is reported by Parser.cs through the shared-panic `ReportError`. | contracts 811 (+14) |
| 016 stage 2 (declaration-name family) | `b7c5ad833` (landed) | `ConsumeDeclarationName`, the `ParseTopLevelDeclaration` dispatch in exact Parser.cs keyword order, the per-kind name parsers and the boundary/force-advance loop | `DiagnosticSpanFromToken` KEYWORD-ANCHORING: a missing or invalid declaration name underlines the DECLARATION KEYWORD, not the offending token, in all three `ConsumeIdentifier` variants. | contracts 797 (+24) |
| 016 stage 1 (shared-panic recovery model + import/namespace/package) | `b07c0e747` (landed) | new `ColumnarParserRecovery.nl`; DELETED the inert divergent `ColumnarSyntaxDiagnostics` scaffolding | The whole arc rests on one shared `_panicMode` flag: suppress-while-set, set-on-report, reset ONLY at the declaration-boundary sync point — plus ordered reporting and `LastVisibleTokenSpan` anchoring. | +11 golden parity contracts |

**Durable findings (016).** The panic model, the AST migration and the bookkeeping follow-on are in §3.5.

- Task 016's checkbox criterion is met by the STRONGER arm: `Parser.cs` is GONE, not reduced to a
  zero-policy host — and no test was deleted and no assertion rewritten (stage N+3).
- **Chosen path (a), recorded at Stage 0**: build a recovery-aware N# front-end to FULL parity family by
  family (each stage proven byte-exact against Parser.cs on a native parity corpus, comparisons only in
  `.tests.nl`, NO production shadow route), then wire consumers LAST at parity (N+2, IDE-affecting), then
  delete Parser.cs (N+3). Path (b) — porting the tooling front end to consume columnar node tables — was
  rejected as 017+ scope.
- **Scaffolding fate, recorded**: DELETE the divergent `ColumnarSyntaxDiagnostics` closure
  (`ColumnarSyntaxDiagnostics.nl` + `ParserDiagnosticMessages.nl` + `ParserDiagnosticsTable.nl`, ~2,177
  lines, zero external references). `ParserErrorDiagnostics.nl` is KEPT (live: both Parser.cs and the new
  owner called it). The message ORACLE is Parser.cs itself and git history preserves the scaffolding. Do
  NOT resurrect the scanner.
- `CompilerError` CONSTRUCTION was already delegated to the shared N# `ParserErrorDiagnostics.Create`; only
  the DECISION (whether/where to report under the shared panic model) plus message and hint literals were
  C#-owned, and moving just the literals is not a decision-ownership move — DECLINED (Stage 0).
- BootstrapServices cannot reference `Parser.cs` (Compiler → BootstrapServices; the reverse is a cycle), so
  every parity proof is against GOLDEN Parser.cs output captured out-of-band via `nlc check --json`
  filtered to NL101–NL109 (stages 1+).
- The **no-stub gate** is the materialization discipline: a form sets `.Node` only when every present
  operand materialized, otherwise the whole form declines. "Live materializes vs owner declines" for a
  deferred form is the STRONGEST owner==Parser.cs proof, stronger than a match (tranches 7–9a).
- **RULED at tranche 11**: reproduce every synthetic `<error>` recovery artifact rather than decline — a
  declining owner cannot serve the LSP, whose files are malformed most of the time, and the N+2 cutover
  hands consumers whatever Parser.cs produces today. Result: 407/407 in-repo files, 11,526 sources, zero
  declines.
- Four INVALID-OPERATOR switch defaults and "Expected block statement after lock" are proven UNREACHABLE
  dead C#, each guarded by an exact-match fact, and are deliberately NOT modelled (stages 7, 13).
- The `>>`-split discipline (`_splitGreaterDepth`) is a required part of the generics diagnostic family,
  not an optimisation, and the owed `>` must SURVIVE a member boundary — `class C { A: X<Y>>\n B: int }`
  produces a field literally named `>` (stage 5, N+2 defect 4).
- Stage-6's `ParseBinaryRightOperandOrMissing`/`ParseRightOperandOrMissing` had to be replaced by boolean
  operand-missing helpers because N# has no first-class `Func<Expression>`; every Parser.cs local closure
  had to be inlined or lowered to methods over explicit scan-state fields (stages 7, 10, 12; tranche 9c).
- The statement family's byte-exactness rests on three coupled mechanisms: the per-statement panic reset,
  `_currentRecoveryBoundaryColumn`, and the dangling-operator through-token span (stage 6).
- STAGE 2 excluded class/struct/record/interface/union found-other cases because the member-list body
  consumes trailing junk and resets panic; STAGE 4 deferred non-`{` braced found-other and non-identifier
  parameter names because their garbage-type cascades report in an order that diverges from the oracle's
  position-sorted output (stages 2, 4, 5).
- The tranche-11 triangulation probe was NOT sufficient for cutover: it compared fewer diagnostic fields
  and did not fuzz, and missed ALL SIX owner parity defects. The cutover-grade probe (whole tree + the full
  13-field raw-ordered diagnostic stream + 26,728 LSP-shaped fuzz mutants over 11 seeds) found them
  (stage N+2).
- `ParseModifiers` was EATING `readonly`, swallowing the flag on every readonly field — found only by the
  whole-file sweep, not by any tranche (tranche 10).
- The real caller inventory for `Parser.cs` was 21 FILES, not the 3 the N+1 records named — 20 test files
  plus Parser.cs's own interpolation sub-parser; always re-inventory before a deletion arc (stage N+3).
- Deleting `Parser.cs` required `./scripts/reload-vscode-extension.sh` even though no LanguageServer source
  changed, because the `NSharpLang.Compiler` assembly the server ships had changed (stage N+3).
- The ratchet's assertion-marker heuristic counts `it(` for JS frameworks and `ParseCompilationUnit()`
  contains it, so the N+3 repin's −53 marker delta is 100% FALSE POSITIVES, proven by a per-marker diff
  over all 20 files (stage N+3).
- A production BUG can gate a contract: the table-driven malformed-ROW shapes make `nlc check` spin > 12 s
  (`ParseTestDeclaration`'s row loop has no no-progress guard) and the faithful model REPRODUCES the hang —
  pinned only at EOF and filed as a chip (stages 16, 17; see §5's `170244a5f` remediation).

### 4.8 Tasks 001–014 — the emitter-ownership queue (all accepted, boxes checked)

One row per task, from the completion ledger, with its acceptance commit. Tasks 013 and 014 are NEW
SURFACE, not migrations: no C# iterator or async-iterator emitter ever existed, so "delete the C# owner" is
satisfied by planner-owned decline sites plus zero net C# decision growth against the IMMUTABLE epoch
ceiling (21,723 / 20,646). Task 014 produced the FIRST FULLY-GREEN GATE of the closeout.

| slice id | commit(s) | what moved (C# deleted/shrunk → N# owner) | durable finding | headline numbers |
|---|---|---|---|---|
| Task 001 (accepted) | `6110bbbcf` | Deleted `TryUsePlannedExternalStaticMember`, `PreloadSupportedExternalReferenceAssemblies`, `TryGetStringComparisonValue`, `TryEmitPrimitiveStaticConstant` + the enum/primitive/pool/static-member emission and preflight branches; `ColumnarIlEmitter.cs` 21,515→21,361 → `ColumnarBindingScopeFacts`, `ColumnarExternalStaticMemberPlanner`, `ExternalAssemblyScan`, `ExternalQualifiedTypeResolver`, schema-v3 field handles/`ldsfld` | N# owns external static fields and properties end-to-end, including package and relative-DLL (outside-CWD) resolution. | 3,182 units; 178 BootstrapServices contracts; 18 ownership tests; clean repin |
| Task 002 (accepted) | `61a593715` | Deleted ordinary local/non-byref-parameter, lifted-local, boxed-capture, explicit-`this` and bare current-instance field/property identifier emission + matching preflight/type branches; `ColumnarIlEmitter.cs` 21,361→21,209 → `ColumnarBoundIdentifierPlanner`, exact lexical/current-instance binding facts, recursive code-plan argument-address + declared-signature validation, atomic zero-arity property accessor definition | N# owns bound identifier reads; the accessor definition had to be made ATOMIC (zero-arity property accessors defined together) for the plan to be sound. | 3,182 units; 201 BootstrapServices contracts; 26 range-index product contracts; 18 ownership tests; clean SDK repin |
| Task 003 (accepted) | `ad51692d4` (stage-0 `da2be2c32`, `97cde7c6e`, `aedb1267f`) | Deleted direct one-receiver source field/property read emission, the `Exception.Message` and `WebApplication.Environment` arms, the member-chain preflight shortcut, `typeof` emission/preflight, and zero-hole interpolation emission; `ColumnarIlEmitter.cs` 21,209→21,164 → `ColumnarInstanceMemberPlanner`, exact runtime/source member resolvers, schema-v3 field/method/type handles + receiver-address ops, `ColumnarTypeOfPlanner` | The retained source-member C# branch is restricted to EXCLUDED NESTED RECEIVERS only — the fence, not a general fallback. | 3,182 units; 238 BootstrapServices contracts; 41 range-index product contracts; 18 ownership tests; three adversarial audits |
| Task 004 (accepted) | `5ad756e1d` (stage-0 `d6d551ea1`, `d24ec7bb4`, `8ce4d49e2`, `fcbcf4ef6`, `0cd216a44`, `0e1d02ed1`, `507742abc`, `1e747dd97`, `469408917`, `1b63b9a82`, `0035d82ae`) | Deleted synthesized-record `Equals(object)`/`GetHashCode()` call preflight and emission, the direct `TextWriter.WriteLine(string)` arm, and unrestricted re-entry into ordinary source/runtime fixed-call paths; `ColumnarIlEmitter.cs` 21,164→21,097 → `ColumnarDirectCallPlanner`, exact source/runtime resolvers, contextual conversion + nullable lowering, source-static scope resolution, address-preserving value receivers, executor stack validation | Establishes the FENCED-CALL ARCHITECTURE that task 005 then mirrors: retained C# routes are mechanically fenced to excluded call families, never a general fallback. | 3,181/3,182 fresh-gate units (only 009 left); 382 BootstrapServices contracts; 14 direct-call + 18 ownership + 4 decline-diagnostic + 2 reflection-bootstrap contracts; exact ILVerify; three adversarial audits |
| Task 005 (accepted) | `6746c1b2c` (stage-0 `67a3e5803`, `37822d657`, `f9ed33dd9`, `aca8d35b3`, `91c062dd6`, `e63f27176`, `ff2cf1138`) | Deleted the Analyzer's string-matched member/export/declaration resolution (`Analyzer.cs` 23,471→23,068), the emitter's unconditional construction ownership (kinds 15/58/36 fenced to the whole-subtree residual), and `ColumnarSynthesizedGenericScopeTests.cs`; aggregate C# net −157 → `ColumnarConstructionPlanner`, construction-row execution in `ColumnarCodePlanExecutor`, `ColumnarSemanticTypeRegistry` + `AnalyzerDeclarationContext`, `ColumnarPrimitiveBinaryPlanner`, `ColumnarSourceOperatorResolver`, `TypeInfoIdentityFacts` | Construction, array literals and object initializers (incl. nested values, generic-base member rebinding, target-typed integers, closed generics) are N#-owned through schema-v3 plan rows that the executor stack-validates. | 3,182/3,182 fresh-gate units; 553 BootstrapServices contracts; 7 construction-arrays + 3 generic-scope-invalid + 1 erased-enum-identity new contracts; gate down to four failure groups |
| Task 006 (accepted) | `e57c80c8a` (stage `3dcb60bd2`, `e41570f69`, `83941f204`, `62ab5ffdf`, `096655625`, `5523402c5`, `aade33590`, `8397811ea`) | Deleted the case-12 shifts branch, decimal `op_*` table and right-literal adoption path from both emission and preflight, plus the preflight's arith/bitwise/ordering/numeric-equality arms; `ColumnarIlEmitter.cs` 21,618→21,499 → the full N# primitive binary family plus operand unlocks (numeric casts, decimal literals incl. negative, sibling-function calls, local-delegate invocations, String.Join catalog, List<T> indexer chains, byref-parameter deref over typed-ldind, ushort literal casts, slot-reinterpretation casts) | The retained fenced numeric core serves exactly the whole-subtree residual: contextual-lambda call operands (010), member chains on call results, unary-negated call operands, dictionary-indexer reads, and enum string-constant reads — 015 grows that nested-operand surface. | 608 BootstrapServices contracts; 15 primitive-binary + 41 range-index + 14 direct-call + 3 interface-parameter + 18 ownership; 3,182/3,182 units; toolset repin at each two-stage bootstrap |
| Task 007 (accepted) | `e9df4eb60` (routing `7eaccb1e9`, Brtrue two-stage bootstrap with mid-stage toolset repin) | Deleted the `&&`/or-else sub-arm in `TryGetPreflightBinaryExpressionType` — proven dead, zero hits across units, native contracts, examples and the self-emit; `ColumnarIlEmitter.cs` 21,499→21,497 → `ColumnarConditionalPlanner` (Boolean `&&`/or-else with the exact case-12 short-circuit lowering, relocated ternary planning with widened operand recursion) + the `Brtrue` schema identity (contract id 58) | A residual short-circuit is only ever EMITTED, never preflight-typed — N# types every plannable short-circuit at the front door. The case-12/13 EMIT arms are verify-first load-bearing and were recut as precisely-fenced residual servers. | 619 BootstrapServices contracts; new conditional product project 8/8 with executed side-effect-order and right-operand-not-evaluated proofs; 3,182/3,182 units |
| Task 008 (accepted) | `23ced5034` (historical C# canonical test migrated at `0206a1ed1`; deletions trace to `399008ea9`) | Deleted every range/index decision: five static handles + their resolver, thirteen lowering helpers, the case-11 index-from-end and case-69 range arms, the case-10 string/array Index/Range reads, both preflight type-selection helpers and their dispatch arms; `ColumnarIlEmitter.cs` 21,497→21,209 (−288). Added N# owners: NONE — `ColumnarRangeIndexPlanner`/`ColumnarRangeIndexHandles` already owned it | RESIDUAL INVENTORY EMPTY — the first task with no fallback from N# to any old branch. Only the Index/Range type-system entries remain (typed locals/parameters, not lowering policy). | 41/41 range-index product contracts IDENTICAL before and after the deletion (the decisive dead-code proof); 619 contracts; 3,182/3,182 units |
| Task 009 (accepted) | `85c817440` (base/interface classification), `5f9bf3fce` (inherited external-base-method calls), plus the extension-calls commit | Deleted the emitter's PASS 0a' base/interface classification decision block (`ColumnarIlEmitter.cs` 21,209→21,164); the remaining slices added ZERO C# → `ColumnarBaseTypePlanner` (ordered base classification incl. external runtime class bases with protected-ctor default chaining), inherited external-base-method bare/this call planning, `ColumnarExtensionMethodResolver` (ExtensionAttribute index, instance-beats-extension precedence, trailing-optional null-default fill), IServiceCollection admission, highest-version NuGet runtime-asset unification | ACCEPTANCE was the generated Web API template checking, building and ILVerifying clean; the fresh gate fell from four failure groups to three. | 625 BootstrapServices contracts; external-base-interface 18/18; extension-calls 4/4 executed; 3,182/3,182 units; Web API ILVerify fully verified |
| Task 014 (accepted) | `d396a847c`, `73ae226d5`, `0a33f1ff2`, `f3d1e89c9` | NEW SURFACE, not a migration — no C# async-iterator emitter ever existed. Deletion contract satisfied by planner-owned decline sites (`emit.iterator.async-*`) plus deleting the `emit.iterator.async-emit-pending` gate; emitter net −2 (21,719/20,644 vs immutable epoch 21,723/20,646, case-73 additions paid by lossless comment compression) → `ColumnarIteratorPlanner` async classification + async MoveNextCore/MoveNextAsync/DisposeAsync/GetAsyncEnumerator/AsyncFactory plans, schema-4 catch regions, parser-kernel await-foreach forms | FIRST FULLY-GREEN GATE OF THE CLOSEOUT: full VS Code-enabled gate with ZERO failure groups. Real suspension proven (resuming off-caller-thread), not the blocking model. | 731/731 contracts (717+14); 3,185/3,185 units; native iterators 25/25 (21+4 async); gate 14m11s exit 0; AsyncStreams real delays 1.273s wall; ILVerify 2/2 |
| Task 013 (accepted) | `489895987`, `71c5450b1`, `dd7d12107`, `03849de55`, `d0a4ee530`, `0c0961048`, `9698fbb76`, `bb359043f`, `d3602cfa4`, `edfcbeb66`, `f1c1b3b9f` | NEW SURFACE: no C# iterator emitter ever existed; the C# recursive-descent `func*`/yield parser/analyzer stays as the LSP-fallback/oracle owned by 016/017. Deletion contract satisfied by planner-owned decline sites replacing the blanket `emit.statement.yield-unsupported` arm, zero net C# decision growth (emitter mechanical at 21,619 of the immutable 21,723 ceiling) → parser kernels (func* scan/signature/method-scan + yield), `ColumnarCodePlan`/Executor schema-4 method bodies, `ColumnarIteratorPlanner` | "Delete the C# owner" does not apply to a NEW surface — the contract is satisfied by decline sites plus zero net C# decision growth. Enumerator hoisting follows the Roslyn try/FAULT region discipline; generic iterators need self-instantiation TypeSpec rebinding with an MVAR-leak guard. | Iterators.nl byte-exact across nine sections + ILVerify (6 assemblies); native iterators 21/21; 690/690 contracts; 3,182/3,182 units; VS Code-enabled gate down to ONE failure group (AsyncStreams) |
| Task 012 (accepted) | commit recorded in git only ("Own readonly-field initialization placement in N#") — no hash in ledger | Deleted the initialized-fields decision, unconditional helper synthesis, whole-body helper emission and the inline default-ctor body decision → `ColumnarFieldInitPlanner` (initonly stores inline in every base-reaching constructor; mutable stores in a helper synthesized only when needed; static ownership untouched) | The N# plan is the SOLE placement authority — this is what made the gate's IL-verification step pass. | estate-wide ILVerify 0 findings (empty baseline); gate down to TWO groups (013, 014); new readonly-init project 18/18; 625 contracts; 3,182/3,182 units |
| Task 011 (accepted) | `8a90bcd92` | Deleted the case-52 arm's clone-always callvirt selection, receiver gate, per-field binding and result-type decision, plus the value-record `<Clone>$` synthesis branch (record structs now carry no Clone, matching C#) → `ColumnarRecordWithPlanner` (clone/copy strategy — reference clone vs verifiable value copy through an addressed temp — receiver shape, ordered member resolution, readonly decline, exact call form, result type) | Record structs must carry NO `<Clone>$`, matching C#; the value path is a verifiable value copy through an addressed temp, not a callvirt clone. | RecordStructs ILVerify delta −2 findings; whole-estate ILVerify over 91 assemblies leaves only the task-012 InitOnly finding; record-with project 12/12; 625 contracts |
| Task 010 (accepted) | slice commit recorded in git only ("Own lambda definition placement in N#") — no hash in ledger | Deleted the non-capturing lambda placement decisions: visibility attribute literals, name+counter construction, synthesized-signature guards, value-type/ctor guard, type-parameter ownership decision, static-vs-this classification branching, and the dual sub-emitter constructions (unified); `ColumnarIlEmitter.cs` 21,164→21,150 → `ColumnarLambdaPlacementPlanner` | Lambdas must be emitted assembly-static for a VERIFIABLE cross-type `ldftn`; the historical cross-type MethodAccess shapes are confirmed fixed. The value-capture display-class path remains a precisely-fenced residual pending ModuleBuilder/DefineType modeling. | byte-identical IL across all three product reproducers; lambda-placement project 9/9 in the ilverify gate; 625 contracts; 3,182/3,182 units; gate steady at three groups |

Ledger entries that predate or straddle the arcs above (task 005's acceptance and its wide-stack
follow-ups; the first three 017 slices as the ledger recorded them; the 016 arc's own ledger rows; the two
015 pre-pause sub-slices):

| slice id | commit(s) | what moved (C# deleted/shrunk → N# owner) | durable finding | headline numbers |
|---|---|---|---|---|
| Current evidence (task 005 acceptance + follow-ups) | `6746c1b2c`; follow-ups `195028aa9`, `7f4e727d6` | Analyzer string-matched member/export/declaration resolution deleted (`Analyzer.cs` 23,471→23,068) → `AnalyzerDeclarationContext`/`ColumnarSemanticTypeRegistry`; `ColumnarSynthesizedGenericScopeTests.cs` deleted for native `generic-scope-invalid`; emitter keeps ONE fenced construction residual (kinds 15/58/36 + four helpers) | Columnar emit must run on a dedicated wide-stack thread — MSBuild task threads run ~256 KB stacks and the emitter's per-node frames overflowed every fresh SDK-path emit; the NL103 decline trace is thread-local so it must be built on that same thread. | `ColumnarIlEmitter.cs` 21,586 (epoch ceiling 21,723); units 3,182/3,182; contracts 553/553; gate 4 failure groups, down from 10 |
| 017 slice 3 (well-known-type owner) | `0dee71b98` (landed) | `Analyzer.cs` 22,873→22,622: nested `internal sealed class WellKnownTypes` (173 lines), `TryGetKnownOpenGenericType`, `TryConvertBuiltInTypeInfoToRuntimeClrType`, the inline binding-surrogate open-generic table — 4 units/271 lines out, 20 mechanical routing lines in → `AnalyzerWellKnownTypes` (225 lines/52 members) + `AnalyzerWellKnownTypeFacts` (212/5) + 10 contracts | RECUT: the recorded target (absorb `ResolveTypeAlias` + `TryConvertTypeInfoToClrType`) was REFUTED BY MEASUREMENT — the alias funnel's declaration-context branch fires **0** times and its `ResolveType` branch **36**, because `Analyzer.cs:369` builds a FRESH `AliasTypeInfo` while the N# context keys its catalog by TypeInfo reference identity. | 692 differential cells / 0 mismatches; 146-shape/292-cell before-after funnel transcript byte-identical; `nlc check --json` 40/40 identical; IL 64/64 identical (PRODUCT_IL_DIFFS=0); contracts 1,571→1,581; suite 3,193/3,193 |
| 017 slice 2 (callable/delegate-reference classification) | `9249b4eb0` (landed) | 8 C# methods / 66 lines out of `Analyzer.cs` (22,938→22,873), 0 C# in: `IsCallableReferenceType`, `IsMethodGroupReferenceType`, `HasSourceFunctionIdentity`, `IsRuntimeDelegateType`, `GetFunctionParameterModifier`, `NormalizeDelegateParameterModifier`, `TryCreateFunctionTypeInfoFromGenericDelegate`, `IsSpanTypeName` → `AnalyzerCallableReferenceFacts` (148 lines/7 members) + `AnalyzerConversionFacts` (+9) | The span-name gate is filed with the CONVERSION family because its only consumer is an implicit conversion; the `out`-parameter Try-pattern becomes a nullable return read with `is { }`, preserving `&&` short-circuit. | 271 cells / 0 mismatches (9 types loaded into a real MetadataLoadContext to pin the runtime-vs-load-context asymmetry); check --json 40/40; IL 64/64 identical; contracts 1,561→1,571 |
| 017 slice 1 (conversion/assignability tables — arc opens) | `dfec28f2a` (landed) | 7 C# methods / 122 lines out of `Analyzer.cs` (23,060→22,938), 0 C# in: both `IsImplicitNumericConversion` overloads, `GetNumericTypeFullName`, `IsReferenceType`, `IsReflectionAssignableFrom`, `GetInterfacesSafe`, `GetBaseTypeSafe` → `AnalyzerConversionFacts` (254 lines/9 members) + 7 contracts | The CLR implicit-numeric-widening table was written TWICE in two vocabularies; it is now stated ONCE over a `NumericConversionKind` reached through two disjoint name maps, with cross-vocabulary disjointness pinned by negative contracts. | 2,400 cells / 0 mismatches (23×23 + 30×30 + 30×30 grids, 71 TypeInfo values); check --json 40/40; IL 64/64 identical; contracts 1,554→1,561 |
| 016 terminal slice (STAGE N+3) | `53e272711` (landed) | `src/NSharpLang.Compiler/Parser.cs` (−7,116) and `src/NSharpLang.Compiler/ErrorReporting.cs` (−14, the `ParseResult` record) DELETED — 7,130 C# lines out, 0 C# in; all 53 parse sites across 20 C# test files route to `ColumnarParserRecovery.ParseFileAst`; `FileParseAst` gained `Success` (4 native contracts) | Task 016's checkbox criterion is met by the STRONGER arm: `Parser.cs` is gone, not reduced to a zero-policy host. No test was deleted and no assertion rewritten — the 2,021 C# xunit parser assertions now execute against the N# owner. | suite 3,193/3,193 unchanged; contracts 1,554/1,554; audit 18/18; corpus IL 78/78 identical; FULL VS Code-enabled `test-all.sh --commit` with extension rebuilt/reinstalled; 2 `removed` ratchet rows + 20 net-negative test repins |
| 016 slice 8 (arc STAGE 7 — expressions, recut A) | NOT committed (mandate: do not commit) | No C# deleted (capability-only). `ColumnarParserRecovery.nl` 2,334→2,822 (+488): full precedence ladder, `ParseInvalidPrefixPlusExpression`, `ParseUnaryOperandOrMissing`, `ReportMissingMemberNameAfterDot`, `ParseLeadingMemberAccessWithoutReceiver`, `ShouldSkipUnexpectedExpressionToken`, rewritten `ParsePrimaryExprValue` | Stage-6's `ParseBinaryRightOperandOrMissing`/`ParseRightOperandOrMissing` had to be replaced by boolean operand-missing helpers because N# has no first-class `Func<Expression>`. | contracts 910/910 (875+35); dev.sh Parser 381/381; audit 18/18; no wall (packaged SDK 0.1.0 self-emitted, no repin); full-suite/corpus sweeps N/A (owner referenced only by its own `.tests.nl`) |
| 016 slice 7 (arc STAGE 6 — statements) | NOT committed (mandate: do not commit) | Capability-only. `ColumnarParserRecovery.nl` 1,648→2,334 (+686): `ExprResult` carrier + `RecoveryBoundaryColumn` state, `ParseBlockBody`, `SynchronizeToNextStatement`, `ParseStatement` and the if/while/for/foreach/return/print/expression statement family, `DiagnosticSpanFromExpressionThroughToken`, `IsMissingOperandBoundary` | The statement family's byte-exactness rests on three coupled mechanisms: the per-statement panic reset, `_currentRecoveryBoundaryColumn`, and the dangling-operator through-token span. | contracts 875/875 (850+25); dev.sh Parser 381/381; audit 18/18; no wall, no repin |
| 016 slice 6 (arc STAGE 5 — generics/constraints) | NOT committed (mandate: do not commit) | Capability-only. `ColumnarParserRecovery.nl` 1,252→1,648 (+396): split-aware Check/Advance + `SplitGreaterDepth`, `ParseTypeParameters`, `ConsumeGreater`, `ParseGenericConstraints`, `ReportClassStructConflict`, `ReportStructNewRedundancy`, `DiagnosticSpanFromTokenRange` | The `>>` split discipline (`_splitGreaterDepth` with split-aware Check/Advance and reset at the two sync points) is a required part of the generics diagnostic family, not an optimisation. | contracts 850/850 (828+22); dev.sh Parser 381/381; audit 18/18; no wall, no repin |
| 016 slice 5 (arc STAGE 4 — member/parameter/field) | NOT committed (mandate: do not commit) | Capability-only. `ColumnarParserRecovery.nl` +~350: `ParseParameterListRecovery`, `ConsumeParameterColon`, `ParseParameterTypeReference`, `ParseTypeBodyIfPresent`/`ParseMemberList`/`ParseFieldMember`, `ConsumeFieldColon`, `ParseFieldTypeReference`, `LooksLikeNextFieldAfterMissingType`; retires Stage-2's deferred braced-kind found-other for the `{` offender only | DEFERRED with reasons: non-`{` braced found-other (`class 5`) and non-identifier parameter name (`func f(5)`) emit garbage-type cascades whose report order diverges from the oracle's position-sorted output — they need `ParseTypeReference`-on-garbage + `SynchronizeToNextStatement` + sorted emit. | contracts 828/828 (811+17); dev.sh Parser 381/381; audit 18/18; no wall, no repin |
| 016 slice 4 (arc STAGE 3 — malformed literal, NL105) | NOT committed (mandate: do not commit) | Capability-only. `ReportMalformedLiteralIfNeeded` → the three ported Parser.cs reporters (char :4905 / string :4830 / raw :4876) through the shared-panic `Report`; reached via `func f() => <literal>` and a minimal literal-reaching expression path | ORIGIN RULED: malformed literals belong to the PARSER model, not a lexer lane — the already-N# `Lexer.nl` only CLASSIFIES (`Token.IsTerminated`) and emits no diagnostic; the decision delegates to the live shared `ParserLiteralFacts`. | contracts 811/811 (797+14); dev.sh Parser 381/381; audit 18/18; no wall, no repin |
| 016 slice 3 (arc STAGE 2 — declaration name) | NOT committed (mandate: do not commit) | Capability-only. `ConsumeDeclarationName(message, anchor)` + `ParseTopLevelDeclaration` dispatch (exact Parser.cs keyword order incl. `ref struct`/`soa record`/`duck interface`/`record struct` + LookAhead) + per-kind name parsers + the boundary/force-advance loop; removed the superseded `IsDeclarationStart`/`IsContextualDeclarationStart` | Keyword-ANCHORING discipline: the declaration keyword's span overrides the offending token's in all three variants (reserved-keyword NL109 / EOF NL104 / found-other NL102), so a bad name underlines the keyword. | +24 contracts, 797/797 (773+24); audit 18/18; no wall; class/struct/record/interface/union found-other deliberately excluded (their member-list body resets panic) |
| 016 slice 2 (arc STAGE 1 — shared-panic recovery model) | NOT committed (mandate: do not commit) | New N# owner `src/NSharpLang.Compiler.BootstrapServices/ColumnarParserRecovery.nl` reproducing Parser.cs's `_panicMode` lifecycle + `LastVisibleTokenSpan` EOF anchoring, carrying the import/namespace/package family; DELETED the inert divergent `ColumnarSyntaxDiagnostics` closure (`ColumnarSyntaxDiagnostics.nl` + `ParserDiagnosticMessages.nl` + `ParserDiagnosticsTable.nl`, ~2,177 lines); `ParserErrorDiagnostics.nl` kept (live) | BootstrapServices cannot reference `Parser.cs` (Compiler → BootstrapServices; the reverse is a cycle), so parity is proven against GOLDEN Parser.cs output captured out-of-band via `nlc check --json` filtered to NL101–NL109. | contracts 773/773 (762+11); dev.sh Parser 381/381; audit 18/18 (ratchet tracks only non-N# files); no wall, no repin |
| 016 slice 1 (PROVEN-BLOCKED-WITH-RECORD) | `2feaabd17` (landed) (STATUS.md only) | Nothing moved. Records the consumer inventory, the AST-bridge blocker, and the three independent reasons `ColumnarSyntaxDiagnostics` cannot be wired | The unwired 9-commit `ColumnarSyntaxDiagnostics` arc (`760cf0203`..`771f741b7`) mirrors ~20 of Parser.cs's ~256 diagnostics (~8%), uses a DIVERGENT 10-pass per-token-scan panic model, and shared-panic coupling means even a single-family extraction is not side-effect-free. | ~256 vs ~20 diagnostics; `Parser.cs` 7,117 lines, ratchet `compiler-core` ceiling 7,117, fingerprint `text-v1:895641da1f9de8a6`; 520-assertion `LanguageServerDiagnosticsTests` pins the model |
| 015 sub-slice (interpolation base-call splitter) | NOT committed this turn | The string-classification half of `TryResolveInterpolationBaseCallPlan` (the `base.` prefix + `()` suffix Ordinal parse and name extraction/validation) deleted from `ColumnarIlEmitter.cs` (21,438→21,433, −5) → `ColumnarInterpolationSplitter.TrySplitBaseCall` + 2 contracts; the reflection guard/base-chain resolution/return-type guards stay as mechanical host | This was the LAST inline interpolation string-classification split (cast/equality/coalesce/integer-additive already N#-owned) — after it the directly-MOVABLE decision surface for 015-proper is EXHAUSTED. | PRODUCT_IL_DIFFS=0 across 162 assemblies; native 208/208; contracts 762/762; units 3,190/3,190; ratchet head `d7f043fb072388db` |
| 015 pivot sub-slice (case-12 dead-arm prune) | `6e94ca88c` | Deleted four provably-dead case-12 residual sub-arms: bitwise and/or/xor, record-struct structural equality, the `null == null` fold, and the multi-term string-concat CHAIN (`TryEmitStringConcatChain` + `CanProveStringExpression`). `ColumnarIlEmitter.cs` 21,534→21,438 (−96). No N# owner added — the planners already own the plannable surface | A partial 166-arm instrumentation run MISSED `stringcharconcat`; only the FULL self-emit (228 arms) caught the three sibling arms (ternary, ref-identity equality, string+char) that had to be RETAINED — the slice-5 escape signature. Candidate (a) preflight static-call typing proven load-bearing. | 0 IL diffs across 162 assemblies (the 12 sweep diffs are C# `Compiler.dll`/`BootstrapServices.dll` copied as a reflection-test dependency); native 208/208; contracts 760/760; ratchet head `40cb7fa576abc6c2` |

### 4.9 Measurement slices (2026-09)

Two measurement briefs ran in parallel sessions during the 015-B arc; the user merges them. Their verdicts
are launch-facing inputs to the 015 decision (§7 of `MEASUREMENT-VERDICT-2026-09.md`).

| slice | commit | what moved | durable finding | numbers |
|---|---|---|---|---|
| native-comparison refresh + vectorizer contracts + Step 3c throughput gate | `f1d51c727` + `b55f3d336` (merged) | 88 deleted C# tests / 254 rows re-covered as 92 native blocks / 503 asserts in `tests/native/systems-vectorization-facts`; Step 3c gates medians against `benchmarks/native-comparison/runner/SystemsThroughputBaseline.nl` at 20 %; runner/kernels/baselines are N# (the ratchet refuses new .sh/.json); ratchet net-negative (test-all-core.sh 916→815); head `1012ef9ac0812acc` both keys | N# vs Rust/C re-measured 2026-09-01 on an idle M4: N#/best-native 1.36×–2.65×; the vectorizer (ported at `5b54c269f`) fires on all four vectorizable kernels, yet N# is **1.17×–1.34× slower than June** on them and 1.20× on scalar parse-eight-digits while natives are within 6 % and the helper source is unchanged — the candidate cause is the IL the columnar port emits AROUND the helper calls and its scalar codegen (015 item 3: measure that IL against the ILCompiler's), NOT a missing port | gate green 04:08 (129 passed); Step 3c is load-sensitive by design (`SYSTEMS_BENCH=skip` exists) — 1.75×–2.04× uniform at load 8–10 vs 0.98×–1.05× at load 4 |
| compile-time benchmark + verdict | `2b23d7848` (merged `8e8927647`) | new N#-owned harness `tests/native/compile-time-bench` (spawns `nlc build --timings` / `nlc check --json` as processes, 5 runs, medians, lines/s, RSS, failing-check census); its gate block auto-runs in Step 3a against `tests/fixtures/compile-time/bootstrap-build-baseline.golden.json` (median ×1.5, pinned exit code, honours `SYSTEMS_BENCH=skip`); verdict at `systems-language-closeout/MEASUREMENT-VERDICT-2026-09.md`, raw output under `artifacts/compile-time/2026-09-01/` | `nlc build` on the compiler's own sources = parse + strict lint only and STOPS (45 findings, then 198 analysis errors in the MLC type model) — the SDK disables analysis for that project by name and the emit-only path takes **132.6 s for 172,653 lines (1.3 K lines/s), 14× slower per line than 2026-07-08**, with NO incremental skip on `dotnet build`. Tip pipeline ties the last C# pipeline on the 36 corpus projects both compile (0.995× build / 0.959× check). §7 puts options (a) continue 015 to deletion / (b) reviewed mechanical host + fix the regressions to the USER | BootstrapServices: build 7,868 ms / 172 MB / 21.9 K lines/s; check 26,997 ms / 683 MB / 6.4 K lines/s; harness 51/51; idle window 23:03–23:25 |

- IPv6 to `api.nuget.org` is black-holed on this machine and .NET does not fall back: export
  `DOTNET_SYSTEM_NET_DISABLEIPV6=1` before every gate or the isolated package cache stalls to NuGet's
  100 s timeout (found by the native-comparison session, verified with `curl -6` vs `curl -4`).
- The ownership ratchet refuses new non-N# files under `scripts/` and `tests/` (OWN003) and pins the
  gate scripts' line counts (OWN004), so a new gate step is an N# native project auto-run by Step 3a,
  and its baseline lives at the one JSON exemption under `tests/fixtures/compile-time/`.
- §7's AOT argument for option (a) ("Reflection.Emit cannot ship in a native image") is superseded by
  §3.8's correction: `PersistedAssemblyBuilder` runs under NativeAOT; the AOT path is task 022.

### 4.10 Wave 3 — the gate-speed slice, the IDE defect remediation and the formatter rule

| slice | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| Consecutive fresh gate bootstrap reseeding | this commit after r25 at `78cf8f4a` | Refresh SDK/runtime bootstrap cache trees from the caller before each isolated run, retaining gate-specific sibling versions | Step 4 clears the package-ID cache and later restores only an IL-stamped version; directory existence cannot prove the next run has its bootstrap version. Before/after controls cover missing versions, repeated eviction and stale overlapping bytes | Shell 567/502 → 566/501; ownership 18/18 after observed two-key `head-v1:873549ff87d77915` repin; no SDK/feed republish; record (`2026-09-04-takeover-verification.md`) |
| Gate unit failure evidence | this commit after r24 at `242e401d` | Explicit minimal console logger preserves assertion details alongside quiet build output | A quiet MSBuild test invocation otherwise prints only a failing test name. Invalid setup-environment control proves the assertion and child stderr survive; original installer failure remains unexplained and is not claimed fixed | Same compiled unit suite 593/593; focused installer 9/9; ownership 18/18, shell 916/815 unchanged, both observed head keys `head-v1:94e6b5916c964abc`; record (`2026-09-04-takeover-verification.md`) |
| Diagnostic honesty integration — admitted external types | this slice, `codex/diag-admission`, based on `dd4853044` | Replaced the stale Regex/Queue emission-failure contract with fifteen with/without-import parameter-and-boxing pairs; updated NL002 documentation and adjacent comments, without changing its message or rule | 022/2f-b made all fifteen documented shapes build. Every pair must exit 0, print a success banner, omit NL002 and have identical complete stderr; member/constructor admission is outside these probes. The old test correctly caught the integration change at 31/32 | Snapshot of the integrated Debug CLI; diagnostic-honesty 32/32; error-docs-contract 13/13; focused NL002 estate 24/24; root format green. No C# changes or ownership repin; coordinator owns final product gate |
| External completion auto-import — accepted names receive their required import | this commit on `codex/ide-auto-import` | One N# `ImportEditPlanner` owns quick-fix and completion placement; C# only maps whole-word primary and disjoint additional edits. Retired C# namespace-scope helpers and the reflective quick-fix placement. Existing parser header phase extracted unchanged; linter scope seeded from the current namespace/package | Directive start lines are not header extents: consume multiline names and preserve spanning comments before insertion. Merge touching imports into the primary edit in source order; replace identifier suffixes too. Keep explicit-import accounting separate so NL010 remains effective. Decode (`2026-09-04-completion-auto-import.md`) | C# 638/559 → 620/546 total/nonblank lines; full estate 7,639/7,639; focused LSP 20/20; native LSP lifetime/completion 11/11 (15 accepted-source fixtures, all checked); diagnostic-honesty 32/32; ownership 18/18 and root format green. Installed-editor verification and fresh VS Code-enabled product gate remain coordinator work |
| Diagnostic honesty 8 — NL002 states missing import hygiene | `02f8f87a6`, `ad24f97cf`, and this review commit on `stream/diag-honesty` | The N# message says the name is used without its providing import; suggestion and span stay stable. Estate, diagnostic golden, playground span and NL002/NL201 page pins follow the sentence | A failed build alone does not prove the import leaves the failure unchanged. Review now asserts both exit codes and the complete stderr stream, plus the expected emission-failure sentence; successful library probes require exit 0. Removed the unsupported “and run” claim from build-only contracts and their explanation | Fresh Debug CLI build; compiler-service estate 7,631/7,631; diagnostic-honesty 32/32; error-docs-contract 12/12; root format green. No C# changes or ownership repin. Integration and installed-editor verification remain coordinator work |
| invariant diagnostics (c): NL924 process boundary | this slice, `stream/invariant-diagnostics` | `InternalErrorBoundary.nl` owns the catch, exact diagnostic, docs link and exit 2; Main delegates in one existing expression, with zero C# growth. NL924 catalog/page, 3 estate and 5 native contracts; the missing-page exemption list stays zero, with one narrow source-repro exemption pointing at the exact output contract | Full Execute migration cannot fit this boundary: cross-assembly Program is inaccessible; Microsoft.NET.Sdk ignores `.nl`, NSharpLang.Sdk omits `.cs`, and a reverse BootstrapServices reference would cycle. Existing command-local catches still own their exit-1 behavior. `nlc run` can forward child exit 2, so NL924 identifies the internal failure. Decode: `decodes/invariant-diagnostics-boundary.md` | Program.cs 786 → 786; catalog 78 → 79, pages 97 → 98; dev CLI 124/124, catalog+boundary estate 13/13, native CLI 103/103, error docs 13/13; fingerprint-only two-key repin |
| COMPILE-TIME GATE LOAD-AWARENESS — the timing gate stops judging machines it cannot compare | this commit; branch `stream/compile-time-gate-load` off `af07060ac`; **ZERO C# ADDED** (three `.nl` files only — no shell, no JSON, no ratchet repin; corpus pin untouched at 73) | **THE DEFECT.** `tests/native/compile-time-bench`'s gate block compared a median of three `nlc build` runs with an idle-machine baseline and failed on any loaded box — five red product gates in two days, each one a lie about the code. **THE FIX.** The block now reads the one-minute load average BEFORE its runs (`sysctl -n vm.loadavg`, else `/usr/bin/uptime` — one parser reads the sysctl brace shape, the macOS `load averages:` shape and the Linux comma shape, in thousandths via the existing `BenchParseFixed3`, because this estate has no float parse) and REFUSES to judge the median at or above `0.2 × logical cores`, recording SKIPPED-BY-LOAD with every number instead of failing. The verdict split into a correctness half (exit codes, failure banner) that NEVER skips and a timing half that does; `BenchGateVerdict` keeps its signature and its seven contracts. 15 new contracts (parser shapes incl. the `1 user` trap, threshold both sides, live-reader guard, skip path, fail path, correctness-never-skips, record line, commit reason) | **An unreadable load must skip and a live contract must guard the reader** — otherwise one typo switches a timing gate off in silence. **`cliCommit=unknown` was never the harness's fault:** `tests/scripts/test-all.sh` rsyncs the isolated gate tree with `--exclude='.git/'` and NOTHING stamps the commit into the build, so `git rev-parse HEAD` cannot answer there; the message now names the reason (`unavailable (isolated gate copy — …)`) and a later slice may stamp the commit at build time. **The threshold cannot be generous:** measured inflation here is ≈ `1 + 0.13 × load`, so load alone spends the whole ×1.5 tolerance by load 3.9. **Consequence:** inside a full product gate the box is loaded by Step 3a itself, so the timing judgement is usually skipped there — the compile-time number is a quiet-box measurement, as the re-baseline recipe already required; a container's `uptime` reports the HOST's load | Six measured red medians at loads 4.4–8.1: 11,941 / 12,319 / 13,241 / 15,623 / 17,010 / 12,401 ms against the 11,802 ms limit (1.52×–2.16× the 7,868 ms baseline), 6–7 s quiet. Induced-load proof at load 3.69/10 cores: `runs=[14857, 15375, 15536] median=15375ms` — 1.95× baseline, a certain red gate before — now **66 passed, 0 failed** with the numbers in `artifacts/compile-time/last-gate-run.txt`. Live `cliCommit` is the real 40-char sha here |
| IDE-LIFETIME — the stdio server outlives its client, and the reload script's proof line | `1ad0d1f02` (server + contract + corpus pin) · this commit (scripts + two-key repin); branch `stream/lsp-lifetime-2` off `90723258a`; **ZERO C# ADDED — `Program.cs` SHRANK 157/141 → 155/140 and the reload script sits AT its ceiling 47/37** | **DEFECT A.** `src/NSharpLang.LanguageServer/Program.cs` handed `Console.OpenStandardInput()` to OmniSharp and awaited `server.WaitForExit` with NO stdin-EOF handling and NO parent watch, so no window's death took its server with it — the fourth visual round counted fourteen orphans with ppid 1, started July 7 to September 2. A headless probe speaking real LSP framing found both doors shut: stdin EOF before or after `initialize` ≥ 20 s, the declared `processId` killed with stdin open ≥ 25 s, and only an orderly `exit` ending it. Two event-driven ends now answer, neither a poll loop: stdin is PUMPED into a `System.IO.Pipelines.Pipe` whose copy completing at EOF exits the process (`WithInput(clientInput.Reader)`), and `OnInitialize` watches `InitializeParams.ProcessId` through `Process.GetProcessById(...).WaitForExitAsync()`, a client already dead at handshake time exiting sooner rather than faulting the handshake. Both continuations name `TaskScheduler.Default`; both tasks are discarded. The six lines were paid INSIDE the file: the five-line `logPath` `Path.Combine` folded to one, the two-statement `LogInformation` pair in `OnInitialize` to one sentence, and the eleven-line pair of accumulating diagnostic `foreach` loops to a `Select`/`Concat`. NEW contract `tests/native/lsp-lifetime/` (auto-discovered by Step 3a, which runs after the unit step's project reference has built `LanguageServer.dll`), three blocks on the proven `ProcessStartInfo`/`Start`/`WaitForExit(ms)`/`Kill`/`Dispose` surface: `exec dotnet <dll> --stdio < /dev/null` (the `exec` makes the waited pid BE the server); a `mkfifo`-held stdin plus a framed `exit` that lands WHILE THE PIPE IS STILL OPEN; and a `sleep` spawned as the declared `processId`, stdin healthy through the same fifo, killed. Unix-only and it says so — a fifo is the only way to hold a child's stdin open without `RedirectStandardInput`. **DEFECT B.** The reload script's proof line named the wrong process two ways: `pgrep -f 'LanguageServer.dll'` piped to `head -n 1` takes the LOWEST pid — a stale orphan, since every orphan has ppid 1 — and `pgrep -n` alone names the .NET Roslyn server, whose OWN command line carries the ERE in a `--extension .../Microsoft.VisualStudio.Copilot.Roslyn.LanguageServer.dll` argument. It now takes the newest `Code Helper (Plugin)` and asks for THAT process's newest `server/LanguageServer\.dll --stdio` child, printing the pid, the helper pid and `ps -o lstart=`; with no plugin host it prints one honest line and continues instead of dying under `set -euo pipefail`. `nsharp_kill_vscode`'s bounded kill wait was already right and was NOT touched — `lib/vscode-extension.sh` has zero non-blank headroom | **THE LIFETIME POLICY CANNOT BE N#-OWNED YET — three door gaps, filed in these words: `Process.GetCurrentProcess()`, `Process.GetProcessById()` and `ProcessStartInfo.RedirectStandardInput` all DECLINE at columnar emit.** Those three ARE the parent watch and the stdin door, so the CONTRACT is N#-owned and the six lines it guards are not. **THE RECORDED DESIGN CARRIED ONE WRONG NUMBER, overturned by re-measurement: a bare `exit` does NOT end the server in 0.21 s.** OmniSharp QUEUES notifications until `initialize` completes, so an `exit` sent before the handshake is never acted on (≥ 20 s, at both 0.8 s and 4 s of startup delay); `exit` AFTER the handshake, with or without `shutdown`, ends it in 0.03 s. A second edge sits under it: an `exit` written in the SAME BURST as the handshake is dropped as well (measured, 25 s), so the contract WAITS FOR THE INITIALIZE RESPONSE to appear on the server's stdout before sending anything more — a readiness fact, not a sleep long enough to usually work. **A LIFETIME CONTRACT MUST NOT LEAK THE THING IT FORBIDS:** every block runs under `/bin/sh` with its own streams redirected (Step 3a parses that stdout as JSON, and a job-control `Terminated: 15` line broke it once), and an overrunning block is killed with its whole process TREE — the negative control left zero new orphans. **THE ORPHAN CENSUS IS A MOVING NUMBER:** fourteen at the record, ONE here (pid 1007, ppid 1, `nsharp-0.6.0/server/LanguageServer.dll --stdio`) because the machine rebooted between the two; it was NOT killed — the user decides. The `-P` selection is verified structurally (the ERE matches the N# server and not Roslyn; `-n -P <pid> -f <pattern>` composes on macOS; an empty `-P` is a usage error; the script redirects stderr and ignores that status) and both print branches were smoked with a stand-in parent; the proof against a REAL plugin host belongs to the fifth visual round | probe, before → after: stdin EOF before `initialize` ≥ 20 s → 0.03 s; after `initialize` ≥ 20 s → 0.02 s; declared `processId` killed ≥ 25 s → 0.13 s; `shutdown`+`exit` 0.03 s → 0.03 s. Contract **3/3 in 5.0 s**; NEGATIVE CONTROL against the copy-reverted parent **1 passed / 2 failed** — (a) and (c) fail and (b) PASSES, which is exactly right: the orderly path was never broken and (b) is the control proving the pump did not replace it. `Program.cs` 157/141 → **155/140**, build warnings 11 → 7. `reload-vscode-extension.sh` 46/36 → **47/37** (epoch 47/37); `lib/vscode-extension.sh` untouched at 44/37. Corpus pin **71 → 72** (`tests/native/lsp-lifetime` is the 72nd `project.yml`). Ratchet repinned two-key from audit-observed values — rows `text-v1:98831d21be20e41a` and `text-v1:3d289f37a5003958`, head `ad178a5b1f1491c3` → **`c84392a028a8c371`**; ownership audit **18/18** and the live `AuditLiveRepository` prints `passed`. LSP unit tests **272/272**; root `nlc format --check --project .` clean (it caught the new `.tests.nl` on the first pass) |
| CHIPS: the literal `\x1b`, and `where` on TYPE declarations | `8fb40b489` `3d8e3ac3c` `32289c5f7` (chip 1) · `e4c6786d2` `c821c2577` `19f2911b6` `ae8f4bdb1` `0e382403c` (chip 2); **ZERO C# added — both C# files SHRANK** | **CHIP 1.** Coloured `nlc` diagnostics wrote the ten literal characters of `\x1b[1;31m`. The colour kernel was not the defect: `StringLiteralDecoder` owned an ELEVEN-escape table with no `\x`, `\u`, `\U` or `\e`, and its tolerant entry point passed an unrecognised escape through as text — so the literal was valid, idempotent, silent, WRONG code, and N# could not spell a control character at all. Both entry points now read ONE table; `\x` takes 1-4 hex digits greedily, `\u` exactly 4, `\U` exactly 8 (refusing lone surrogates and anything past the last plane). A colour POLICY was then forced: with a real ESC an unconditional `true` would put SGR into every CI log, so `DiagnosticColorPolicy` decides from the `--color` flag, `NO_COLOR`, `FORCE_COLOR` and the stream, in that precedence. NL105 gained the unrecognised-escape arm at the two literal call sites. **CHIP 2.** `where` on a type declaration did not parse on any of the five keywords while `types.md` documented it in two sections with five examples. `ParseGenericConstraints` had existed for functions all along; the type arms never called it. Constraints now parse, format, reach `nlc query ast` and reach CLR METADATA on class/struct/record/interface/union, through one C# helper over N# rules (`ColumnarGenericConstraintPlanner`). A false NL208 that rejected EVERY argument of `where T : IComparable<T>` was root-caused to `IsSubtypeOf` having no arm for a built-in at all. NL208 is now reported at `new` sites, which it never was | **THE BOOTSTRAP STAGE IS A TWO-STAGE BOUNDARY AND IT DECIDED CHIP 1's SHAPE.** `BootstrapServices.csproj` is `Sdk="NSharpLang.Sdk"`, resolved from the NuGet package cache, so `CompilerError.nl`'s literals decode with the PACKAGED compiler's table, not this tree's — measured: after the decoder fix user code returned 27 for `"\x1b"[0]` while `nlc build` still emitted ZERO real ESC. **The colour of the compiler's own diagnostics must not depend on which compiler compiled the compiler**, so the nine literals became `Csi(...)` over `((char)27)`. The decoder fix reaches the estate at the next toolset republish. **THE CONSTRAINTS DO NOT COME FROM THE AST**, which set chip 2's whole shape: a function's come from the COLUMNAR parser's result table, so the type cores had to PARSE the clause, not skip it — and the `!= 129` brace gates that demanded `{` are why a constrained declaration declined wholesale. **A UNION IS TWO GENERIC-PARAMETER OWNERS**: base and every nested case, and the CLR refuses to load a case less constrained than its base; the base's builders were discarded at declaration and are read back off `GetGenericArguments()`. **THE FALSE NL208 WAS NEVER ABOUT SELF-REFERENCE** — a constraint that never mentions `T` failed identically; it was the BOUND TYPE, and `string`/`int` arrive as `SimpleTypeInfo`, which `IsSubtypeOf` had no arm for. **2b-ii IS BLOCKED BY THE EMITTER DOOR, NOT BY DESIGN** — six shapes refused, filed below | **Chip 1:** coloured line `5c78 3162 5b32 6d` → `1b5b 326d`; stderr 0 real ESC / 8 literal → **8 real ESC / 0 literal**; on a real pty 8, and 0 under `NO_COLOR`. `"\x1b[1;31m".Length` 10 → **7**. Estate 7,335 → 7,340 → 7,353 → 7,383. `cli-command-contracts` 89 → **94**. **Chip 2:** all five keywords carry constraints to metadata — `ReferenceTypeConstraint`, `NotNullableValueTypeConstraint+DefaultConstructorConstraint`, `DefaultConstructorConstraint`, `constraints=[IThing]` — and `Maybe+Present`/`Maybe+Absent` carry the SAME word as their base; the assembly loads and runs. `columnar-emit-facts` 41 → **44** (the type-load contract). NL208 at `new` for struct/class/interface, each paired with the satisfying argument silent; `cli-command-contracts` 94 → **98**; NL208 census over the gate paths **0**. Estate 7,413 → 7,428 → 7,435 → 7,441 → **7,449**, Failed 0 throughout. **`ColumnarIlEmitter.cs` 20784 → 20784 (non-blank 19768 → 19766) and `ColumnarProgramInputBuilder.cs` 1051 → 1044 (981 → 975)** — every addition paid by deletion. `analyzer-clean-source` 991/991 at every step; audit 18/18 after each repin |
| IDE OBSERVATIONS O1–O3 + THE RELOAD HARNESS — the four the 2026-09-02b visual re-verification filed (LANDED) | `481dfe358` O2 · `bff2f027b` O1 · `531be90b0` O3 · `60d3ad2b7` harness · `d3b76ae5c` repin (branch `stream/ide-chips-o1-o3` off `9c3a41ca9`) | **O2**: member completion offered `summaries`, a camelCase field on a class in another package — new N# owner `CompletionVisibilityFacts` holds the analyzer's own predicate (`IsOfferableAcrossPackages` = exported OR same package), the declaring namespace found by simple name and tied-broken by DECLARATION POSITION; `GetTypeMemberItems` gains the filtered form, `CompletionReceiverFacts` takes the project's parsed files as a seventh argument. **O1**: 107 rows under 39 names collapse to one row per NAME with the count in the detail; `CompletionEngineKernels` gains `CompletionKindSortRank`/`CollapseCompletionOverloads`/`OrderCompletionItems`/`FlattenCompletionGroups` and `PlaygroundCompiler.DeduplicateCompletions` is DELETED; the count is taken in `BuildReflectionMemberItems`. **O3**: `ValidateTrustedFunction`'s two arms fold into one finding whose sentence names what is absent. **Harness**: `nsharp_kill_vscode` waits until `pgrep -x Code` is empty (bounded 30 s) and the reload script prints the new server's pid and start time. ZERO new C#; six non-N# rows shrank. | **THE O1 RULE WAS ALREADY IN THE REPOSITORY, SPELLED ONCE, IN THE PLAYGROUND'S C#.** `PlaygroundCompiler.DeduplicateCompletions` had been grouping by label and ordering by kind rank then label since 020/s38 — so the playground's lists were clean while the CLI's and the editor's showed reflection order. A shared decision with three spellings and the two a developer looks at were the wrong ones. **O2 IS NOT A COMPILER HOLE AND THE RULE IS NOT `camelCase == file-private`.** `nlc check` already answers NL308 on the leak; the analyzer compares the declaring file's NAMESPACE against the current file's, so a casing-only filter would have hidden members that compile and run — measured, not assumed. **O3's TWO ARMS WERE TWO DISTINCT FACTS, WHICH IS WHY ONE CODE AT ONE SPAN WAS THE WRONG SHAPE**; the header comment that called the doubling deliberate is rewritten to say why. | Estate 7,481 → 7,499 → 7,501 Failed 0 (+8 O2, +10 O1, +2 O3; count-diff exact at each step). `string` receiver 107 rows / 27 duplicated names → **39 rows, zero duplicates**, 27 carrying `overloads` (`Split` 11, `IndexOf` 10). Cross-namespace `service.` drops `summaries` and `helperCount`; the same receiver from a file in `WeatherDemo.Services` keeps both; the cross-namespace PascalCase record still lists all four. NSYS100 twice at `5:12+7` → once. Native: `playground-tooling-surfaces` 33/33 (101 rows re-pinned from a print-only copy built outside the repo; label censuses and the 171 item count BYTE-IDENTICAL), `systems-analysis-census` 66/66, `query-integration` 75/75, `cli-command-contracts` 98/98, `completion-engine` 13/13, `query-completions` 1/1, `doc-query` 11/11, `systems-gauntlet-facts` 13/13, `systems-proof-corpus` 44/44, `systems-vectorization-facts` 92/92. LSP **272/272** including the CLI↔LSP comparator. `tsc --noEmit` clean; root `nlc format --check --project .` exits 0. Ratchet 17/18 → **18/18**, both keys `head-v1:5b72f3c669441a59` → `head-v1:3feee84058e6552b`. |
| LINTER/ANALYZER CHIPS A–E — five silent holes, three of them shipping wrong code (LANDED) | `901f9132c` A · `4ddcc37ff` B · `f38c83ea7` C · `ad6588f8e` D · `d726f040e` E (branch `stream/chips-linter-analyzer` off `b3ca5afe6`); **ZERO C#** in all five | **A** — `LinterWalk.VisitStatement` had arms for 21 of 29 `Statement` kinds and RETURNED for the rest, so it never entered an `unsafe`/`alloc`/`allow` body: the whole linter was off inside them. Three arms, plus a tail that THROWS for any kind not named in the new `IsBodylessStatement`. **B** — a `TypeReference` is not an `Expression`, so no walk reaches one without an explicit arm; `typeof` had one and the other six slots did not. `TypePattern`, `IsExpression`, `CastExpression`, `SizeOfExpression`, `StackAllocExpression` and `CallExpression.TypeArguments` now route through `TrackTypeReference`, and the recovery parser stamps the type pattern's `SimpleTypeReference` (it was built at 0,0). `VisitPattern` gains the same throwing tail. **C** — `ValidateOverrideTargets` `continue`d past every non-function member; NEW property classifiers on both sides (source by `DeclaredMemberKind.Property`, metadata by `GetProperties` + accessor `IsVirtual && !IsFinal`) with the two-arg statics untouched, plus `NL311` for `virtual`/`abstract`/`override` on a FIELD. **D** — new `NL324`: a concrete class inheriting an unimplemented `abstract` member. **E** — new `NL325`: a class, struct or record declaring an interface it does not implement; `DeclaredMemberInfo` gains `HasBody` (defaulted, no call site moved) | **A MISSING ARM DOES NOT WEAKEN ONE RULE, IT SWITCHES THE WHOLE LINTER OFF FOR THAT SUBTREE** — inside a wrapper body a local read only there was NL001 (an ERROR, on correct source), a dead local was never reported, an import used only there was NL010 and an empty catch was never NL011. The statement arm was fail-OPEN while the expression arm was fail-SAFE, and that asymmetry had already cost `off`; both walks now name their silent shapes and throw for anything else, which is what stops the NEXT node kind re-opening it. **TRACKING A PATTERN FIXED NL010 AND LEFT NL002 SILENT, AND THE SECOND HALF WAS IN THE PARSER**: `ReportMissingImportForReference` drops any finding without a position, and the type pattern's reference had none — six golden rows in two files had pinned that as a fact, with rationales written against them. **THE PARSER SPLITS A CLASS'S `: A, B, C` BY POSITION**, so `class R : IDisposable` carries an interface in the base-CLASS slot; D shipped answering it "does not implement inherited abstract member 'Dispose'" and E corrects the sentence and the owner. **A DEFAULT IMPLEMENTATION IS INVISIBLE IN EVERY OTHER FIELD OF THE MEMBER MODEL** — E's first census produced exactly one finding and it was E's own bug, accusing correct N# (`RecordsAndInterfaces.nl`) of not implementing the member its interface had written out. **THE PARSER CHOOSES FIELD-VS-PROPERTY FROM WHAT FOLLOWS THE TYPE, NEVER FROM THE MODIFIERS** (measured, and the emitted metadata agrees), which is what made C's third rule the right shape. New wall for §2.4: `git stash` is REPO-WIDE — a bare `pop` in one worktree takes a sibling session's stash | Census over 98 projects, both sides re-measured at each rebased base, every finding accounted for: **A 951 -> 955 -> 951** (4 rows = 3 real `marker` locals, fixed with the `_` prefix, plus 2 more in `systems-analysis-census`'s inline fixtures); **B, C, D byte-identical** (951/951, 951/951, 953/953); **E 953 -> 954 on the first cut** (the rule's own bug) **then 956 -> 956**, proven non-vacuous by two mutations on real estate source (deleting `GetArea` from the example's `Circle` and `Dispose` from the `ManagedResource` fixture each produce NL325). B's zero crossed 2,059 ` as <Type>` and 370 ` is <Type>` production sites; C's and D's are predicted by 68 `override func` and ZERO override properties, fields with inheritance modifiers, or unimplemented abstracts. Estate **7,413 -> 7,473 Failed 0** (+7 A, +8 B, +5 C, +5 D, +7 E, each baseline re-measured at its own rebased tip). Catalog census repinned 99 -> 101 codes / 80 -> 82 compiler rows; `NL324.md` and `NL325.md` are full error pages. All 42 native projects green (`compile-time-bench` is a wall-clock gate that fails IDENTICALLY at the pristine tip — `b3ca5afe6` median 15,623 ms vs this branch's 12,497 ms against the same 11,802 ms limit — so the control says loaded box, not branch). Unit 595/595, LSP untouched, ownership audit 18/18, no repin owed, `nlc format --check` clean |
| CODE-INTELLIGENCE CHIPS A/B/C — the three D2 filed (LANDED) | `0dc628aab` A · `376abfb80` B · `bb39e0aef` C (branch `stream/chips-code-intelligence` off `114c4cda3`) | **ZERO non-`.nl` files in all three.** (A) `CodeIntelligenceNavigation.TypeAtPosition` renders a metadata METHOD's `resolvedType` through hover's own `GetReflectedMemberSignatureText`; `ReflectedMemberAtPosition`'s body is extracted as `ReflectedMemberAtExpression` so `query type` hands over the walk it already did and both commands answer about the SAME node. (B) new `CodeIntelligenceMemberDocs.nl` bridges a `ReflectedMemberHandle` to an ECMA-334 doc id and a new `DocQuery.SummaryForDocId` + `DocQueryTypeIndex.SeedReferencePackDirectories`; `DocQueryKernels.GetDocSummarySentence` cuts to one sentence; the index is memoized by a new `ProjectSnapshot.Documentation()`. (C) new public `AstNodeFinderCore.FindCallExpressionAtPosition`; `ReflectedMemberOfTypeForArity` becomes `ReflectedMemberOfTypeForCall` and `ChooseReflectedOverload` scores arity-then-type-identity; `VisibleOverloadCount` drops `(+N overloads)` only where a call actually narrowed. | **THE PLACEHOLDER HAD TWO PRODUCERS AND FIXING EITHER ONE ALONE WOULD HAVE HALF-LANDED A.** `TypeInfoFromExpression` asks the SEMANTIC MODEL first, so at a position the analyzer reached the `ToArray(...)` text comes from `AnalyzerMemberResolution`/`AnalyzerDeclarationContext`/`AnalyzerExtensionMethodResolution`, and elsewhere from the code-intelligence-local arm. Neither is touched — they are the analyzer's DIAGNOSTIC text and its messages are pinned on it — and the single rendering seam is fixed instead. **SCHEMA: A VALUE MOVED, NOT A KEY**, so `schemaVersion` holds at 1 on D2's own precedent, and the identity `hover.signature == kind + " " + name + ": " + resolvedType` is now a COMPARATOR rather than two goldens. **THE DECLARING ASSEMBLY CANNOT KEY A DOC LOOKUP, MEASURED BY EXECUTION.** The analyzer's MLC searches the SHARED FRAMEWORK, which ships ZERO `.xml`; its facades type-forward, so an MLC probe reports `System.String`'s assembly as `System.Private.CoreLib`, for which no reference pack has ever carried an XML. Nor is there a namespace rule: `DateTime.AddDays` is in `System.Runtime.xml` and ``List`1.ToArray`` in `System.Collections.xml`. The DOC ID is the only universe-independent key, which is also what makes CLI and LSP agree by construction. **N# HAS NO PROCESS-WIDE SLOT AND BOTH CANDIDATES WERE PROBED SHUT AT THIS TIP** — a mutable static field still declines the whole assembly at emit, and `AppDomain` is `emit.local.unsupported-type` — so the toolchain-global index is memoized on `ProjectSnapshot`, the only long-lived object the LSP's `DocumentManager` and the daemon both already hold. **`nlc query hover` IS NOT A DAEMON METHOD** (`DaemonMethodKind` has nine query kinds and hover is not one), so the CLI cannot amortize across invocations — filed, not fixed. **CROSS-UNIVERSE `Type.IsAssignableFrom` ANSWERS FALSE IN BOTH DIRECTIONS AND NEVER THROWS** (probed against a real MLC over the shared framework), so a predicate built on it would have degraded to arity silently and no contract could have seen it; `FullName` is byte-identical across universes and is what C compares. **C WAS WORSE THAN D2 RECORDED**: not "the first overload with a count" but a signature the call CANNOT bind — one argument shown for a two-argument call and vice versa — while `preferredArgumentCount` sat in the code with every production caller passing `-1`. **B's SEED FOLLOWS 022/2d**: `RuntimeEnvironment.GetRuntimeDirectory()` first, `Assembly.get_Location()` second, because under a single-file/AOT host the latter is the EMPTY STRING. | Estate **7,413 → 7,418 Failed 0** (+1 sentence kernel, +4 chip C blocks); native `query-integration` **69 → 75 all passed** (2 per chip; the count diff proves they execute), `cli-command-contracts` 94/94, `playground-tooling-surfaces` 33/33, `doc-query` 11/11, `completion-engine` 13/13, `query-completions` 1/1, `analyzer-semantic-model` 51/51; LSP `~LanguageServer` **272/272 Failed 0**. Before/after on the report's own positions: `AddDays(...)` → `DateTime AddDays(double value)`, `ToArray(...)` → `WeatherForecast[] ToArray()`; five BCL hovers gained a summary sentence; `IndexOf(char value) (+9 overloads)` → `IndexOf(string value, StringComparison comparisonType)` and `Append(char value, int repeatCount) (+25 overloads)` → `Append(string? value)`. **The sharpest control: ONE method, TWO call sites, TWO answers** — `Next(-20, 55)` → `int Next(int minValue, int maxValue)` and `Next(summaries.Length)` → `int Next(int maxValue)`, each carrying its OWN summary. B's cost: source-symbol hover 0.42/0.42/0.47 s (baseline 0.45 s, unmoved — the index is never built for it), first metadata hover 1.33/1.39/1.49 s, peak RSS 87 → 282 MB, over 354 XML files / 73 MB / 144,416 members; amortization proven on the native suite (six added metadata hovers across two snapshots cost +1.1 s where six unmemoized builds would cost ~5.4 s). D2's deliberately LOOSE `Next` pin is now exact. No golden moved, no schema version changed, ownership audit untouched. |
| IDE D4 — NL002 anchored on `new`, and the import rule that inspected one position (LANDED) | `6f92309d3` anchor · `b63f23a4a` coverage · `85a00c0ce` span (branch `stream/ide-d4-nl002-anchor` off `7af97ac86`) | `LinterTypeReferenceName.BaseNameSpan` beside `Base` (arm for arm; the union arm spans the arm `Base` picked); `CheckMissingImportForType` reports at the type name's `NameSpan`; `TrackTypeReference` — the one site NL010 already visits at all fourteen written-type positions — now asks NL002 too; the bare-identifier span passes the identifier's own length so `DiagnosticSpanResolver`'s dot-crossing is never asked. ZERO non-`.nl` files. | **NL002 is import hygiene, not a resolution claim** — `func takes(sb: StringBuilder)` with no `import System.Text` checks clean, builds and runs (the compiler resolves BCL simple names without imports; `NotARealTypeAtAll` → NL201 on the name), so widening the rule to every type reference is consistent, not a new finding class. **`CodeActionHandler.cs` does no anchoring** (it matches the client's cursor-intersected diagnostics by line+column; the edit derives from suggestion text + last import line) — the LSP defect was the linter's span, nothing else. **The shipped golden already had the right anchor** (`top25.golden.txt` carets under `List`): the linter came to the golden. **A contract had pinned the wrong span by name** ("AND THE SPAN IS THE `new` KEYWORD … pinned rather than corrected") — retitled and re-pinned as the product decision it said it awaited. Wall for §2.1: `partial` is reserved as a LOCAL name and surfaces only through `nlc format --check` ("Unexpected token 'partial' in expression"). | `new List<int>()` 2:11+3 → 2:15+4; census over 93 projects / 509 production `.nl`: BEFORE 1 → AFTER 3 → FINAL 0 (two REAL missing imports in the compiler's own source fixed: `Preprocessor.nl` `import System.Text`, `ColumnarRuntimeTypeFacts.nl` `import System.IO`; zero false positives across examples/templates/fixtures/samples; caveat: `nlc check` excludes `.tests.nl`, 27 of 93 projects contribute no files); pins moved: 3 estate contracts + playground-diagnostic-spans 114/2 → 116/116 (field-type `List<>` with no import, the fix landing); estate 7,335 → 7,352; LSP 272/272; unit 595/595; ratchet 18/18 no repin. |
| FORMAT-FOLLOWUPS — the Playground evaluated raw strings wrongly, and format discovery walked other sessions' checkouts | `118a37a57` (chip A), `aa0795571` (chip B); branch `stream/format-followups` off `7af97ac86`; **ZERO new C#** (two arguments changed in `PlaygroundRunner.cs`, which did not grow) | **CHIP A.** The latent decoder defect resolved to a DIFFERENT owner on inspection: all thirteen `StringLiteralDecoder.Decode` call sites pass a SOURCE SLICE, so its classifiers work and the emit path was never wrong. The live defect was `PlaygroundRunFacts.DecodeStringLiteralText`, a SECOND implementation handed `StringLiteralExpression.Value` — which for a raw literal is the BARE BODY — whose `"""` guard therefore never fired and whose escape chain did: the Playground **evaluated `"""slash\n"""` to `slash` + a real newline**. Fixed by TELLING it (`IsRaw`, already stamped by the parser) rather than sniffing, with `Decode` taking the same parameter so the three string forms are one contracted family; `PlaygroundRunFacts.tests.nl:134` RETIRED (it fed the owner `"""a\nb"""` with delimiters — the one input the two call sites cannot supply); `SystemsAttributePolicy.Unquote`'s false comment corrected and its both-ends guard contracted; `DecodeInterpolatedText`'s `$"""`-only arm contracted, not changed (unreachable — both entry points gate on `$` first). **CHIP B.** The exclusion list already contained `.worktrees` and the layout is `.claude/worktrees`, so neither segment matched and the root walk entered three other sessions' checkouts. Replaced by gofmt's dot half — skip any segment beginning with `.` — with the six dot-named entries DELETED and `bin`/`obj`/`node_modules` kept because they are not hidden | **A NAME LIST CANNOT KEEP A WALK OUT OF OTHER TOOLS' DIRECTORIES, AND `.worktrees` IS THE PROOF — IT WAS ADDED FOR EXACTLY THIS PURPOSE AND STILL MISSED.** A list has to predict a directory name in advance; a rule about the FIRST CHARACTER does not. The underscore half of gofmt's rule is REFUSED on measured evidence (`editors/vscode/test/fixtures/simple/_rename_var.nl` and two siblings are real N# sources; gofmt skips `_` only because the Go toolchain does), and `testdata` for the same reason. **And the THIRD contract in two batches that pinned a shape its production caller cannot produce** — after `[A(n = 1)]` and `!CanStartExpression(TripleQuoteStringLiteral)`, now `DecodeStringLiteralText("""a\nb""")`. All three exercised a branch nothing reached while the branch that ran was wrong. **The rule this establishes: a contract that constructs its own input is only as good as its guess about the caller — state the caller's shape, or reach the owner through the caller.** Corollary from chip A: `StringLiteralExpression.Value` means two different things by form, so ANY consumer holding a `Value` must be told which it has; sniffing cannot work, because a raw body is arbitrary text | **CHIP A: the measured defect is now an executed assertion** — `DecodeStringLiteralText("a\\nb", false)` is asserted to be `"a\nb"` of Length 3, beside the fixed `(…, true) == "a\\nb"`. `nlc run` UNAFFECTED and checked (`RunCommand` routes through the real compiler; `PlaygroundRunner` is Playground-only). `PlaygroundRunner.cs` 938 lines unchanged; ratchet repin fingerprint-only, both keys audit-observed (`text-v1:dc333791ebd991ee`, `head-v1:9a9904c46e3c0d73`). **CHIP B, measured with the same instrument in the LIVE checkout with all three nested worktrees present: BEFORE exit 1 with 840 files listed, 840 of 840 under `.claude`; AFTER exit 0, "All files are properly formatted", zero declines**, main checkout untouched (`--check` writes nothing). 2,712 `.nl` files under `.claude` no longer walked. Explicit hidden root proven end to end: `--project .claude/worktrees/nsharp-vscode-ide-verify-742da3` still reports its 280 files. Estate **7,335 → 7,342 Failed 0** (+3 chip A, +4 chip B); full unit suite **595/595** at both commits; ownership audit 18/18; this worktree's own root `--check` exit 0, so the previous batch's fixed point holds |
| FORMAT-FIDELITY — six defects that rewrote or deleted what the author wrote, and the estate reformat that closes them | `7e10ab857`, `cbf950717`, `11f8e3671`, `e5750b66e`, `ae95c6bc1`, `ebd81f403`, `116dedbe0` (branch `stream/format-rawstring-reparse` off `40f4a6eb5`); **ZERO C#** | Six fixes in the N# owners, each a case of the formatter writing back something the author did not write. (0) **ATTRIBUTES** — `FormatAttributeInline` rebuilt each one from `Name` + `Arguments`, which holds neither the argument's spelling nor the attribute's line structure: `[aotSafe(mono-wasm)]` re-rendered as a SUBTRACTION and a five-line `[trusted(...)]` was joined onto one line with `reason = ` for `reason: `, which took `systems-proof-corpus` to 42/44. `AttributeNode.SourceText` carries the `[`-to-`]` span and the walk writes it verbatim. (1) **`CanStartExpression` was missing `TripleQuoteStringLiteral`** — a LANGUAGE defect: `ParseReturnStatement` asks it whether the `return` has a value, so `return """abc"""` parsed as a bare `return` plus a stray statement and `nlc check` answered NL305 + NL312 + NL006 on correct source; `"a" + """b"""` the same. Plus `TokenEndLine`: `EndLine` was `Previous().Line`, which under-reports for the two raw literals (one token, many lines), so the formatter wrote a blank line above whatever followed. (2) **RAW STRINGS** — `Lexer.ReadTripleQuoteString` appends neither delimiter, so `StringLiteralExpression.Value` is the bare content and the formatter emitted an IDENTIFIER where the author wrote a string; `IsRaw` + verbatim re-emission. **`let`** was unspellable (`HasLetKeyword` preserves it, `TypedDeclarationNeedsLet` supplies it where the bare form cannot re-parse). (3) **DIGIT SEPARATORS** — `ReadNumber` drops `_` so `Parse` accepts the value; `Token.Spelling` carries the source text ON THE SEPARATOR BRANCH ONLY (null everywhere else, nothing allocated on the hot path). (4) **`alloc`/`stackalloc` had no arms at all** (the only two unhandled `Expression` subclasses), and `GetCompletionKind` tested `failed` before the verify arm so ONE decline silenced the whole `--check` report. (5) **GENERIC CONSTRAINTS were deleted** — no arm read `FunctionDeclaration.Constraints` | **THE DECLINE WAS THE SAFETY NET, NOT THE DEFECT, AND FIVE OF THE SIX WERE INVISIBLE BECAUSE THE FILE IN FRONT OF THEM DECLINED FOR AN UNRELATED REASON.** A raw literal re-emitted bare is valid, idempotent, wrong code wherever the content lexes as one expression: `v := """abc"""` → `v := abc` and `P("""abc""")` → `P(abc)` were WRITTEN TO DISK with both gates green, and `DocumentFormattingHandler` calls the same `FormatSafe`, so format-on-save did it in the editor. Only where the bare content failed to re-read did anything object — so the eight decliners were the LUCKY files. The same shape produced the other four: `ScalarCodePlan.tests.nl` holds the estate's only bare separated numerals and had always declined on its raw string; `38-unmanaged-sort-comparer/Program.nl` holds the estate's only real `where` clause and had always declined on `AllocExpression`. **Fixing one defect is what exposes the next**, so the census must be re-run after every fix, and "count the files `FormatSafe` refused" is the wrong instrument — "format twice and diff" is the right one. Two contracts asserted defects AS FACTS with rationales written against them (`[A(n = 1)]` "that is the grammar, not an oversight"; "the two expression-start tables differ by exactly two tokens… folding them would break raw string literals"); both are overturned, and both would have been caught by a contract that named the three string forms, or the two argument spellings, as ONE FAMILY | **`nlc format --check --project .` at the repo root exits 0, "All files are properly formatted", DECLINES 23 → 0** (8 raw-string/`let` + 15 `AllocExpression`), and the same for `tests/fixtures/issue-tracker` as its own root. **FIXED POINT: a second pass over both roots reports "Formatted 0 file(s)".** Estate **7,302 → 7,320 Failed 0** (+18 contracts); full unit suite **596/596** at every commit (`dev.sh --since` selected it — central changes). `nlc check --json` **BYTE-IDENTICAL** over all ten reformatted projects (md5 per project, ten for ten). Contracts on the reformatted files all green: `systems-proof-corpus` **42/44 → 44/44** (and still 44/44 after the reformat), columnar-emit-facts 41/41, external-base-interface 18/18, readonly-init 18/18, record-with 12/12, lambda-placement 9/9, extension-calls 4/4, generic-scope-invalid 3/3, scalar-code-plan 2/2. **ZERO C# in 29 files (+1,175/−124)**; ownership audit 18/18, ratchet untouched. Reformat = 10 files, the only ten that were unformattable at the start |
| FORMAT-WRAPPING — the argument-list wrapping policy | this commit (branch `stream/format-wrapping`, rebased onto `541edf59c`) | gofmt's model, author-preserving, installed where there was NO model: every list arm wrote `", "` and one line was the only shape it could produce. Now a list the author wrote on one line stays on one line however long, and one that spans more than one source line becomes ONE ELEMENT PER LINE, block indented one level, closer alone at the opening line's indent, no trailing comma (N# rejects one — NL101/NL102). Five list kinds: call args, ctor args, object/collection initializers, array literals, parameter lists. `ColumnarParserRecovery.StampListEnd` stamps each list node's closer into the EXISTING `AstNode.EndLine` (zero new AST surface; it defaults to `Line`, so hand-built trees stay single-line and every AST-built contract is untouched), and the `ObjectInitializerExpression` anchor moves off the `new` keyword onto its own `{`. **The abolished width rule and `GetCurrentColumn` are DELETED** with `FormatExpressionToString` and the four width contracts | **VERIFY-FIRST OVERTURNED THE HUG THREE TIMES, AND THE ESTATE — NOT REVIEW — CAUGHT ALL THREE.** The exemption was specified as "the last element is a wrapped LIST"; the estate says it must be "the last element WILL BE WRITTEN ACROSS LINES", which is a different set. (1) `Task.Run(() => { … })` — a lambda BLOCK BODY is not a list, and the first rule tore every callback into five lines (`examples/11-advanced-features/LockStatement`). (2) The "an interior comment forces the wrap" clause was **unnecessary AND wrong** and is deleted: a `//` comment runs to end of line, so a one-line list provably cannot contain one, and the only cheap test — "a comment between the two delimiter lines" — also catches every comment inside a nested BLOCK, which tore a hugged callback apart in `examples/17-issue-tracker/backend/Endpoints.nl`. (3) `() => new { … }` — a lambda EXPRESSION body spans lines when its expression does (`examples/14-minimal-api`). **Second finding, a soundness one: the formatter can emit a wrap the parser refuses.** `IsContinuationRecoveryBoundary` ends an argument list at a continuation token that starts a declaration, and `ref` IS one — so `f(a, ref b\n)` would be rewritten with `ref b` at the head of a line, fail `FormatSafe`'s reparse gate and make the file **silently stop being formatted at all**. The wrap is refused for a `ref` argument instead. The same boundary is why a wrapped element must be indented past the statement's column — the canonical shape always is, which is why no wrap this rule emits is unreadable | **Estate is a FIXED POINT and the gate paths do not move: `nlc format` over all 932 sources twice is byte-identical, and `--check` reports "All files are properly formatted" on all four gate paths with ZERO churn.** Reparse decliners **8, a set byte-identical to the baseline formatter's own 8** (measured against a `541edf59c` CLI, not inferred from the count — one of them, `ColumnarEmitFacts.tests.nl`, has no triple-quoted string and was already failing). `nlc check --json` **byte-identical** on `tests/fixtures/issue-tracker` and on the 224,402-byte BootstrapServices output. Unit 7,302/7,302; `dev.sh --since` 596/596 (full suite — central change). **Eventual estate reformat, measured not estimated (932 sources, uncommitted): 293 files change, NONE in the four gate paths** — 274 `.tests.nl` + 19 product `.nl` in trees the gate does not format. Lines **406,752 → 414,879 (+8,127; +15,594/−6,926)** and **>120 chars 15,919 → 16,202 (+283)**. The same corpus under the OLD join goes to **394,460 lines (−12,292)** and **>120 = 18,035 (+2,116)**: the rule converts a 12k-line-eating, 2.1k-long-line-adding join into an 8k-line-adding canonicalisation that holds long lines flat — a 20,419-line swing and 87% less long-line regression |
| FORMAT-RULE SPLIT — the idempotence rule alone, without the `.tests.nl` gate widening | this commit (branch `stream/format-rule-split` off `27f4a1b6b`); the bundled original is `1e192a8c2` on `stream/chip-format-idempotence` | ZERO C#, ZERO deletions — four `.nl` files, pure addition. `FormatterWalkState` gains `AccountForEmittedBlankLine` and `Formatter.Format`'s three unconditional separators (after the namespace, after the import block, after the package) call it, so an output line with no source line behind it stops making the gap tracker lie by one. Seven estate contracts pin it: five in `FormatterSourceText.tests.nl` (the three separators as fixed points at ONE blank line, the namespace-then-import second reader, and the convergence/saturation row) plus a `FormatSafe`-WITH-COMMENTS helper trio, and two in `FormatterWalkState.tests.nl` (one line of gap closed; zero still means "nothing emitted yet"). **The discovery widening is deliberately NOT carried**: `FormatCommandKernels.ShouldFormatDiscoveredPath`, its two suffix helpers, its two contract rows, `tests/CliParityAuditTests.cs` and both ratchet keys stay byte-identical to `27f4a1b6b` | The defect and the gate gap are SEPARABLE, and separating them is what lets the fix ship now. The rule is a formatter-owner change with no C#, no fixture and no ratchet repin; the widening is what drags the parity fixture, the two-key repin and the 233-file estate reformat behind it, and the reformat is blocked on a wrapping policy that does not exist yet. A rule held hostage to a policy decision is a rule that does not ship | 4 `.nl` files, +147/−0 (plus this STATUS row); estate 7,264 → 7,271 Failed 0 (+7 exactly, one fewer than `1e192a8c2`'s +8 — the dropped row is the `.tests.nl`-under-fixtures one, which asserts discovery); non-idempotent over 889 `.nl`/`.tests.nl` sources **1 → 0** (the one offender is `ColumnarIteratorPlanner.tests.nl`, named before the run), reparse-declining 8 → 8 untouched, `FormatSafe` declines 9 → 8, and BOTH sweeps are fixed points (pass-1 and pass-2 trees byte-identical); `nlc format --check` on the four gate paths exit 0, "All files are properly formatted" ×4; `nlc check --json` over all 26 `project.yml` projects under those paths BYTE-identical before/after (md5 `b9472402fcc56ec30dbf841c09ee41cf` both); `dev.sh --since` selected the FULL unit suite (fail-safe, unmapped paths) 596/596 Failed 0 |
| GATE-SPEED (landed) | this commit; measured at `d26460045` | `Sdk.targets` gains a stamp-keyed incremental skip for `EmitNSharpIlAssembly`: `Inputs` = sources + `project.yml` + `@(ReferencePath)` + the SDK's three tool assemblies, `Outputs` = a stamp + `@(IntermediateAssembly)`, and a `BeforeTargets` predecessor deletes the stamp when its CONTENT (a Sha256 `StableStringHash` of the resolved source set, tests in/out, configuration) no longer matches. **19 insertions / 19 deletions — 206 lines / 177 non-blank, exactly the epoch ceiling**, paid for by compressing two multi-line comments and deleting ten labels that restated the element beneath them | **OVERTURN: the gate was never test-bound.** The 596 unit tests run in **5 m 42 s** on a quiet box, not the 16 m 28 s of `b16/gate.log` (a 2.78x loaded outlier). What the gate actually spent was **8 full BootstrapServices emits per run** — static analysis said 6-7, the instrument said 8. **Second overturn: an `Sdk.targets` fix cannot take effect in the run that packs it** — `BootstrapServices` resolves the SDK from the NuGet package cache, and the wrapper counts `.targets` as a dependency input, so the edit changes the DepKey and seeds a FRESH dep dir from the OLD package. Two gate runs measured "no change" before this was found (§2.2) | **BEFORE 28m44s / 8 emits (5 Debug, 3 Release), GREEN. AFTER 14m29s / 4 emits — 49.6% off the wall, half the emits.** Per step, before -> after: Step 2 8m34s -> **2m22s**; Step 3 8m06s -> **2m51s**; Step 3a 7m17s -> 6m22s; Step 4 4m21s -> **2m27s**. On the real 403-file / 172,653-line project the no-op rebuild goes **132.84 s -> 0.58 s (229x)**, against the 2026-09-01 baseline's own number; the cold emit reproduces it at 133.07 s. Correctness matrix 8/8 on a toy and 6/6 on BootstrapServices itself, including the reverse flip. Audit 17/18 before the repin (OWN005 fingerprint drift only, no OWN004), **18/18** after |
| IDE D3 — member completion after a trailing `.` (landed) | this commit; branched from `27f4a1b6b` | `CompletionHandler.cs` 700 → 642 / 611 → 562 non-blank: `GetMemberCompletionItems`, `GetMemberCompletionViaAst` and `GetNSharpTypeMembers` DELETED and replaced by a route to the same N# owners `nlc query completions` uses — the project snapshot first (`CompletionEngine.GetCompletions`), the open documents' own models second (`CompletionReceiverFacts.GetMemberAccessCompletions`); `IsMemberCompletion` rerouted to `CompletionEngineKernels.IsCompletionMemberAccessContext`. `DocumentManager.cs` holds at 1449/1246 LINE FOR LINE — one word, `private` → `public` on `TryGetSynchronizedProjectSnapshot`, a fingerprint-only row. NEW `EditorCompletionFacts.nl` (106) + `.tests.nl` (11 blocks) owns the three editor-presentation decisions; `CompletionReflectionFacts.nl` gains `IsOfferableMethod` (+4 estate blocks, +1 native block). | **THE LSP HAD NO PROJECT ROUTE AT ALL, AND THAT — NOT THE TYPE UNIVERSE — WAS D3.** Hover has called `DocumentManager.FindProjectHover` before its AST fallback since forever; completion was the missing FIFTH `FindProject*` sibling, so its only member source was `doc.SymbolsInfo` (one file, source-declared types only) over a SINGLE-FILE `SemanticModel`. A BCL receiver missed by construction and a cross-file receiver missed for want of a project. Task 022 slice 4 was NOT a prerequisite: the LSP `TypeResolver`'s three assemblies are never consulted for member completion, and routing through the snapshot hands the editor the analyzer's universe as a side effect. | unit 596/0; estate 7,264 → 7,279 (+15), 0 failed; native `completion-engine` 13/13, `query-completions` 1/1; ownership audit 17/18 before the repin → 18/18 after; `LanguageServerTests.cs` 4,200 → 4,171 / 3,411 → 3,398 / markers 602 → 589; `editors/vscode/test/suite/completion.test.ts` 162 → 161 / 131 → 129 / `test(` 7 held; four ratchet rows repinned, all at or under their immutable epoch ceilings |
| EMIT-REGRESSION (015 item 1) — root-caused, fixed, measured | this commit; branch `stream/emit-path-regression` off `27f4a1b6b` | **ZERO C#.** Two `.nl` owners. (1) `ColumnarExternalTypeCatalog` RETAINS the scan `Prepare` already opened and immediately threw away (`preparedScan`), and `TryGet` / `TryResolveExtension` read it instead of building a fresh `MetadataLoadContext` over ~196 assemblies per cache miss. (2) `ExternalAssemblyScan.LoadedByIdentity` indexes the loaded-assembly snapshot by full name, so `TryLoadExactRuntimeAssembly` is one hash lookup instead of a walk of every loaded assembly per reference path (~169 × ~110 `Assembly.GetName().FullName` per scan). 3 contracts added to `ExternalAssemblyScan.tests.nl` | **THE JULY NOTE'S NAMED FIRST SUSPECT IS 4.3 % OF THE PROBLEM AND THE REGRESSION WINDOW IS TWO DAYS WIDE.** Measured split of the SDK emit-only path: N# input builder (the per-member scratch arrays) **6,142 ms**, `TryEmitColumnarAssembly` **137,177 ms**. The catalog was introduced at **`6110bbbcf` (2026-07-10, "Own external static members in N#")**, two days after the 3.4 s measurement at `2e1286d99` (2026-07-08), and `TryGet` had the scan-per-miss shape in its first line — so the regression predates the whole 015-B door arc (2026-08-27→), which is exonerated. **Only the SDK path shows it**: `EmitIlAssembly` copies MSBuild's `@(ReferencePath)` into `config.Dependencies` (**169 paths**, 167 of them the net10.0 ref pack) while `nlc build` on a corpus project passes the handful of `project.yml` DLLs — which is why §2.2's corpus is silent and §2.1's large project is 100× worse | **Quiet-window medians of 3+3 matched runs (idle box, 15:07–15:13, only `BootstrapServices.dll` swapped): EMIT 93,626 → 11,167 ms (8.4×), TOTAL 97,618 → 15,116 ms (6.5×)**, parse unchanged at 4,057 → 4,037 ms. **The attribution closes arithmetically from two independent measurements**: the directly timed per-scan `OpenWithReferences` is **30.2 ms** (median of 5, 169 reference paths) and there are **2,952 scans**, so 89.2 s of a 93.6 s emit — **95 %**; the cost implied by the before/after difference is (93,626 − 11,167)/2,952 = **27.9 ms per scan**, within 8 % of the standalone figure. Fix 2's own effect, measured: per-scan **30.2 → 10.7 ms (2.8×)** — but with the scan retained it is called ONCE, so it now saves ~20 ms and is kept as DEFENCE, not as the win. Earlier loaded runs, same direction: emit 131,011 → 14,883 ms, `sys` **20.67 s → 1.39 s**, page reclaims **2,115,158 → 382,526**. **Cost paid, and ACCEPTED — do not "fix" it back:** peak RSS **597 MB → 1,030 MB**, one retained `MetadataLoadContext` instead of 2,952 built and torn down. Re-disposing the scan to recover ~430 MB restores a 9× emit regression. **2,952 scans** measured directly (`resolvedOwners.Count`), 7.3 per file over 404 files. Byte identity control-first, over all six window emits: every control pair (A1-A2, A1-A3, B1-B2) and every slice pair (A1-B1, A2-B3, A3-B2) differs by **17 or 18 bytes and nothing else** — the 16-byte MVID plus 1–2 bytes of PE timestamp at `0x88`, the slice pairs INDISTINGUISHABLE from the control pairs. **IL_DIFFS=0.** Corpus A/B (same CLI, only `BootstrapServices.dll` swapped): 68 projects, **39 emitted both sides, IL_DIFFS=0**, 29 skipped as tests-only. Estate **7,267/7,267 Failed 0** (baseline 7,264 + exactly the 3 new blocks); `dev.sh --since` fail-safed to the FULL unit suite, **596/596**. **FOLLOW-UP DELIBERATELY NOT TAKEN:** widening the cache key from `sourceFileId` to the file's import set (`ResolveOwner` reads only `facts.UnaliasedNamespaceImports`, so it is provably equivalent) would collapse the 2,952 misses further, but with the scan retained a miss is already cheap and a byte-identity slice should carry one behaviour change, not two. File it against the next emit-cost slice, not as a duplicate of this one |
| IDE D2 — hover on BCL members, and D1 with it (LANDED) | this commit; branch `stream/ide-d2-bcl-hover` off `385b7e8d1` | **ZERO NEW C#; the only C# touched SHRANK 307 → 149 lines / 264 → 129 non-blank.** Three causes, three owners, all N#. (1) `AstNodeFinderCore` gains arms for `NewExpression`, `ObjectInitializerExpression` and `InterpolatedStringExpression` — the walk descends by SHAPE, so without them `new Foo { A: x.Y() }` and `$"{x.Y}"` were LEAVES. (2) `CodeIntelligenceTypeResolution` gains a reflected-member arm on `MemberTypeInfoOfType` (`CompletionReflectionFacts.ResolveCompletionReflectionType`, plus a HOVER-LOCAL `ArrayTypeInfo` arm so `nlc query completions` does not move again this batch) and a new `ReflectedMemberOfType`; `CodeIntelligenceNavigation.ReflectedMemberAtPosition` asks it, and asks the ANALYZER'S OWN recorded resolution first. (3) `CodeIntelligenceSignatureKernels` renders May's text over `NullabilityMetadataReflection.FormatReturnType`/`FormatParameter`, with a decline-to-bare fallback. `HoverResult` gains a defaulted `DeclaringType`; the additive `declaringType` JSON key and an aligned `Declaring:  ` text line ship with it, and `cli-toolchain.md` documents both. New `EditorHoverFacts.nl` (159) takes ALL markdown out of `HoverHandler.cs`, which now only routes and speaks OmniSharp | **`MemberInfo` IS NOT A COLUMNAR SURFACE, AND THE ESTATE ALREADY KNEW.** The first build died at `emit.declaration.method-return` on a `MemberInfo?` return; `AnalyzerIndexAccess` reaches `GetDefaultMembers()`'s answer "without naming `MemberInfo`" for the same reason and `AnalyzerExpressionStatements` calls `get_Name()` "the estate's spelling for a `MemberInfo` name". The base class is replaced by `ReflectedMemberHandle`, which carries the three concrete sorts. **SECOND, AND IT IS THE ONE THAT WOULD HAVE SHIPPED A LIE: CLOSING A GENERIC OVER `object` MAKES THE HOVER CONFIDENTLY WRONG.** `CompletionReflectionFacts` substitutes `object` for any argument it cannot spell as a CLR type — which is EVERY N# user type, none of them compiled yet — so a member read off the CLOSED type reported `object?[] ToArray()` for a `List<WeatherForecast>`. Measured in my own output, not predicted. The member is now read off the DEFINITION and the type argument mapped back through `AnalyzerReflectionTypeOverride`, whose override arm `NullabilityMetadataReflection` had recorded as dead ("no caller ever passed one") — it has a caller now. **THIRD: THE BEFORE-STATE HAD THREE FAILURE MODES, NOT TWO.** Beside "nothing" and the `ToUpper(...)` placeholder, two positions answered the RECEIVER with the member's cursor (`array summaries: string[]` for `summaries.Length`, `generic result: List<WeatherForecast>` for `result.ToArray()`) — a wrong subject, which no defect report had named. **FOURTH: the analyzer's recorded resolution beats a fresh metadata lookup** and is asked first, because it is the only one that did real overload resolution | **All five README shapes fixed, measured before/after on the report's own positions with a stashed-baseline CLI** (`hover-BEFORE.txt` / `hover-AFTER.txt`): `DateTime.Now` no symbol → `property Now: DateTime { get; }` + `System.DateTime`; `.AddDays` no symbol → `method AddDays: DateTime AddDays(double value)`; `Random.Shared.Next` no symbol → `method Next: int Next() (+2 overloads)` + `System.Random`; `summaries.Length` `array summaries: string[]` → `property Length: int { get; }` + `System.Array`; `result.ToArray()` `generic result: List<WeatherForecast>` → `method ToArray: WeatherForecast[] ToArray()` + `System.Collections.Generic.List<T>`; `summary.ToUpper()` `method ToUpper: ToUpper(...)` → `method ToUpper: string ToUpper() (+1 overload)` + `System.String`. **D1 closed by the same arm**: `{forecast.TemperatureC}` `string` → `int`, `{forecast.Date}` `string` → `DateTime`. **Both controls byte-identical** (`field Summary: string?`, `function GetForecasts: (int) -> WeatherForecast[]`). Estate **7,320 Failed 0** (+15: 9 signature-kernel + 6 editor-hover blocks); native `query-integration` **65 → 69, all passed** (count-diff against a stashed baseline proves the 4 new blocks execute); `completion-engine` 13/13, `query-completions` 1/1, `cli-command-contracts` 89/89, `doc-query` 11/11, `analyzer-semantic-model` 51/51, `analyzer-clean-source` 991/991, `playground-tooling-surfaces` 33/33; LSP hover+completion **29/29**; `dev.sh --since` fail-safed to the FULL unit suite **595/595 Failed 0** (596 − 2 collapsed + 1 new; the arithmetic closes). Ownership audit **17/18 before the repin → 18/18 after**; two keys moved to `head-v1:3764b579fdba8a1f`. **No hover pin in `tests/native` moved and no golden file moved**: `json-contract-root-keys.golden.json` pins only the six ROOT keys and `declaringType` lives inside `result`. `LanguageServerTests.cs` 4,171 → 4,163 / 3,398 → 3,393 / markers 589 → 588, paid by collapsing `Hover_KeywordIncludesRange` and `Hover_PrimitiveTypeIncludesRange` into the two tests that already proved that markdown (the Range assertion moved with them — redundancy removal, not weakness) |

**Durable findings (IDE O1–O3 + the reload harness — LANDED).**

- **A DEFECT REPORT'S OWN VOCABULARY IS NOT THE PRODUCT'S RULE, AND CHECKING COSTS ONE COMMAND.** O2 was
  filed as "camelCase is file-private, so the list offers something the analyzer will reject". Half true:
  `nlc check` does answer NL308, but the rule is PACKAGE-scoped — the same read from a file that shares the
  namespace checks clean, 0 errors. `AGENTS.md` and the memory note carry the "file-private" shorthand;
  `website/docs`, the diagnostic sentence and `IsCrossPackageFile` all say package. A filter written to the
  report's wording would have hidden members that compile and run.
- **A RULE WITH THREE SPELLINGS HAS TWO WRONG ONES, AND THE SURFACE NOBODY WATCHES KEEPS THE RIGHT ONE.**
  The completion dedupe-and-order rule existed only in `PlaygroundCompiler.DeduplicateCompletions`, so the
  playground's lists have been clean since 020/s38 while the CLI and the editor — the two a developer
  actually looks at — showed reflection order. Same shape as the playground union-shorthand chip: look for
  the third spelling before writing a first.
- **AN OVERLOAD COUNT CANNOT BE RECOVERED DOWNSTREAM OF THE PRODUCER THAT DROPPED THE SIGNATURE.**
  `BuildMemberItemsFromRows` writes `null` parameters for reflected members, so eleven `Split` rows are
  identical in every field a completion carries. Two collapse rules were tried and measured wrong before the
  count moved to `BuildReflectionMemberItems`, the only place holding the `MethodInfo`s.
- **NOT EVERY REPEATED NAME IS AN OVERLOAD.** An identifier position offers `async` as keyword AND modifier,
  and `Add` twice with an identical signature (the declared-type table lists top-level functions beside the
  functions table). A naive count claimed the user's own one-line `Add` was overloaded. Three playground
  contracts caught it; the estate blocks that had been written first did not.
- **A GATE STEP THAT NOTHING INVOKES IS NOT COVERAGE.** May's `duplicateLabels` check lives in
  `editors/vscode/src/test/suite/index.ts`, reachable only through `npm run test:headless`, which
  `test-all-core.sh` never calls — which is why 27 duplicated labels survived four months. Assertions were
  added to the suite the gate DOES run. Check the invocation path before trusting a check exists.
- **THE ASSERTION-MARKER CEILING IS THE BINDING ONE FOR A `.ts`/`.cs` TEST FILE, AND `.test(` IS A MARKER.**
  `completion.test.ts` sat at its immutable epoch of 7 markers, so new coverage had to go inside an existing
  `test(`; and a regex `.test(...)` call counts as an eighth. `.exec(` does not. Census before writing.
- **TWO DISTINCT FACTS UNDER ONE CODE AT ONE SPAN READ AS A DUPLICATE.** O3's arms were genuinely
  independent checks and the file's header called the doubling deliberate — but independence is a fact about
  the CHECKS and had become the shape of the REPORT. Fold the finding, keep the checks, and say in the
  comment why the old comment was wrong rather than deleting it.
- **A HARNESS STEP THAT CANNOT FAIL VISIBLY WILL EVENTUALLY FAIL SILENTLY.** `killall … || … || true` reported
  success through three reloads that never restarted the editor, and the verification measured a build three
  commits old. Wait on the postcondition, bound the wait, and print the identity of what you just started —
  the proof line reads `LanguageServer.dll pid 2489 started Wed Sep 2 20:50:39 2026`, the exact fact the
  re-verification record had to establish by hand.


**Durable findings (the two chips — chip 1 CLOSED, chip 2 partial).**

- **THE EMITTER DOOR IS THE BLOCKER FOR CONSTRAINT CHECKING AT DECLARATION POSITIONS.** Four of the six refused shapes
  are in §1's door-coverage decode; **TWO MORE, and they are the pair that closes every route**: (5) a cross-class
  static returning a USER CLASS declines as a local initializer, so a small record type cannot be constructed and
  handed across; (6) a `TypeInfo` read from a `List<TypeInfo>` INDEX cannot then be passed as a `TypeInfo` argument —
  inferred, declared, or through a typed accessor — while one obtained from an `out` parameter can. With the dictionary
  refused (§1) and the by-index read refused, the two only ways to reach a bound type are both shut, which is why the
  specials-only fallback failed as well. Twenty-odd cycles went into routing around them; **the routing failed and the
  measurement is the deliverable.**
- **A DECLINE IS ONLY REPORTED FOR THE FIRST FAILING STATEMENT**, so a function with several unsupported shapes reveals
  them one build at a time. That is why the door decode cost twenty cycles rather than five: each fix exposed the next
  refusal rather than the set. A future door slice should expect to pay per-shape, not per-function.
- **`tests/native/generic-scope-invalid` IS NOT A HOME FOR AN ANALYZER DIAGNOSTIC** — its harness drives
  `MultiFileCompiler.CompileToIlAssembly`, an emit-only path that never runs the analyzer, so NL208 rows written there
  fail with an EMPTY message. End-to-end diagnostic rows belong in `cli-command-contracts`, which spawns the real CLI.
- **THE FORMATTER'S TYPE-CONSTRAINT ARM WAS FREE AND ITS AST KEY WAS NOT.** `FormatterWalk.AppendGenericConstraints`
  already existed for functions and the five type headers only had to call it; but `AstEq.FieldNames` is a REGISTERED
  table, not reflection, so without five new rows all 291 AST contracts would have compared the declaration and
  silently ignored its constraints. `nlc query ast` needed nothing — its writer is reflection-driven.
- **A CONSTRUCTOR'S DEFAULTED TRAILING PARAMETER IS SAFE TO OMIT**, unlike a free function's. Measured on the exact
  shape (subclass with `: base(...)`, `List<T>?` trailing default) in local-initializer, argument and explicit-supply
  positions — which is what kept the ~99 `new *Declaration(...)` sites untouched when the AST gained `Constraints`.

**Durable findings (IDE D2 + D1 — LANDED).**

- **D2 IS THREE DEFECTS WEARING ONE BUG REPORT, AND ONLY ONE OF THEM IS ABOUT THE BCL.** The README's five positions split
  cleanly: `DateTime.Now`, `.AddDays`, `Random.Shared.Next` and `summaries.Length` are all inside
  `new WeatherForecast { … }` on `WeatherService.nl` lines 21-23 and fail because **the AST position visitor never enters an
  object initializer**, which would fail for a USER member in the same place; `result.ToArray()` (line 27, a plain `return`)
  is reached but has no member source; `summary.ToUpper()` is reached, resolves, and is merely rendered as the analyzer's
  placeholder. Fixing only the rendering would leave four of the five positions still empty.
- **THE 019 SLICE IS EXONERATED; THE OWNER OF THE REGRESSION IS `81c6de9c9` ON 2026-06-24.** `git log -S "Declaring Type"`
  returns exactly two commits: the one that added the rendering (`47abee95f`) and the one that deleted it. The N# hover-text
  move did not narrow the reflection surface — the reflection surface was already gone three months before it.
- **THE DATA FOR A FULL SIGNATURE IS ALREADY IN THE RESOLVED VALUE AND IS THROWN AWAY AT THE LAST STEP.**
  `ReflectionMethodInfo` carries the live `MethodInfo` and `ReflectionMethodGroupInfo` carries the whole `MethodInfo[]`;
  the hover reads only `ToString()`. `NullabilityMetadataReflection.FormatReturnType`/`FormatParameter` — the exact two
  functions the deleted C# called — are already N#-owned. The fix is a renderer, not a new reflection facility.
- **`CompletionReflectionFacts.ResolveCompletionReflectionType` IS THE MEMBER SOURCE D3 ALREADY BUILT AND HOVER SHOULD REUSE, NOT DUPLICATE.**
  It turns a `TypeInfo` into a reflectable CLR `Type`, closes known generic definitions, and already refuses the two
  MLC hazards (a close the CLR throws on, and the poisoned `TypeBuilderInstantiation`). It has **no `ArrayTypeInfo` arm** —
  which is why `arr.Length` needs one. **FORK FOR THE COORDINATOR:** adding that arm to the shared resolver would also change
  `nlc query completions` on an array receiver (new `System.Array` members) and move the `tests/native/completion-engine`
  contract; keeping it hover-local does not. **ACCEPTED: hover-local** — `nlc query completions` output does not move twice in one batch,
  the `playground-tooling-surfaces` pins having only just moved for D3's accessor change.
- **`HoverHandler.cs` HAS ZERO RATCHET HEADROOM (307/307, 264/264 non-blank), SO THE FIX MUST SHRINK IT.** The declaring-type
  line cannot be added without paying for it. The payment is available and is the right direction anyway: `TryCreateKeywordOrPrimitiveHover`,
  `FormatTypeInfo`, `FormatVariable`, `FormatVariableWithSystemType` and `GetWordRange` are pure presentation and belong in an
  `EditorHoverFacts.nl` beside D3's `EditorCompletionFacts.nl`.
- **THE JSON SCHEMA QUESTION IS A REAL FORK.** `HoverResult` has four fields and `definedIn` is normalised as a FILE PATH
  (`OutputFormatterNormalizationKernels.NormalizePath`), so a declaring type must not be put there. The options are an
  additive optional `declaringType` key at `schemaVersion` 1 (the docs say the version increments on BREAKING changes, and an
  optional key is not one) or folding it into `signature`. **ACCEPTED: the additive key**, with `memory/components/cli-toolchain.md`'s
  hover example updated in the same slice. Measured afterwards and it makes the change cheap: `tests/fixtures/json-contract-root-keys.golden.json`
  pins only the SIX ROOT KEYS of the hover envelope (`schemaVersion`, `command`, `ok`, `file`, `position`, `result`), so a key added inside
  `result` moves no golden file at all.
- **XML DOC SUMMARIES ARE OUT OF SCOPE AND SHOULD BE FILED, NOT SMUGGLED IN.** The README's "Expected" asks for the API doc
  summary too; the May report did not have one either (it had signature + declaring type). A doc source exists — the `DocQuery*`
  family — but wiring it into hover is a second behaviour change with its own cost, and this slice should carry one.
- **THE HAZARD WAS REAL BUT BENIGN, AND BOTH UNIVERSES ARE NOW PINNED SEPARATELY.** `NullabilityInfoContext.Create` survives
  MLC members: `tests/native/query-integration` drives the real CLI, whose external types come from the `MetadataLoadContext`, and
  renders `DateTime AddDays(double value)` through it; the estate's `CodeIntelligenceSignatureKernels.tests.nl` renders the same
  shapes through live `typeof`s. Neither substitutes for the other, and the renderer declines to the bare line on any throw rather
  than failing the request.
- **`nlc query type` CHANGED TOO, AND IT IS THE SAME FIX BEING HONEST.** With a reflected arm on `MemberTypeInfoOfType`, a BCL
  member position now answers the MEMBER (`name: ToArray, kind: method`) where it used to answer the RECEIVER (`name: result,
  kind: generic`). No pin moved — `query-integration`'s own `HoverAndType ChainedMemberAccess` still gets `int` for `.Length`.
  **Follow-up, deliberately not taken:** `query type` still renders a method as the analyzer's `ToArray(...)` placeholder, because
  giving it the full signature too would be a second command's output moving in one slice.
- **DELIBERATELY NOT TAKEN, AND WORTH NAMING SO IT IS NOT MISTAKEN FOR AN OVERSIGHT.** (1) XML doc summaries for metadata members
  stay declined and filed. (2) Call-site overload PREFERENCE: where the analyzer recorded a method GROUP it could not narrow, the
  first overload is shown with `(+N overloads)` beside it — the arity-preferring path exists and is used where there is no recorded
  answer, but reaching the enclosing `CallExpression` from a member-access position would need a second public entry point on
  `AstNodeFinderCore`, which is API growth for a case the count already makes non-misleading.
- **HAZARD TO MEASURE BEFORE TRUSTING THE RENDER: `NullabilityInfoContext.Create` IS CALLED WITH NO GUARD.**
  `NullabilityMetadataReflection.CreateNullabilityInfoForParameter` has no try/catch, and the CLI's external types come from a
  `MetadataLoadContext` while the LSP's `TypeResolver` universe is live (§3.8). The analyzer already walks this path for external
  members so it probably survives, but a hover request must never throw — the renderer needs a decline-to-bare fallback, and the
  MLC-vs-live behaviour must be measured on both surfaces rather than assumed.


**Durable findings (EMIT-REGRESSION).**

- **One function held 95 % of the compiler's emit time, and two independent measurements agree on it.** `ColumnarExternalTypeCatalog.TryGet` opened and disposed a whole `ExternalAssemblyScanResult` — 27 `Assembly.Load`s, an `AssemblyName.GetAssemblyName` file-open per reference path, a fresh `MetadataLoadContext` over ~196 paths, a `LoadFromAssemblyPath` per entry — on **every cache miss**, 2,952 times for one build. `Prepare` already opened one and disposed it on the next line, so the fix was a change of LIFETIME, not new machinery.
- **The cost is per (files × distinct external names × reference-set size), which is why only the SDK sees it.** The task hands the compiler MSBuild's whole `@(ReferencePath)`; the CLI hands it `project.yml`. Any future emit-cost measurement taken through `nlc build` on a corpus project is measuring a different machine.
- **`OpenWithReferences` was quadratic inside itself, twice**: `TryLoadExactRuntimeAssembly` walked every loaded assembly per reference path calling `Assembly.GetName().FullName` (~169 × ~110 AssemblyName constructions per scan), and its `Assembly.LoadFrom` fallback GREW that list, so each later scan's inner loop was longer. Indexing the snapshot by identity is first-wins and therefore behaviour-preserving by construction, and it is worth **2.8× on the scan itself (30.2 → 10.7 ms)** — but once the scan is retained it runs ONCE per emit, so **it is defence, not the win**. Keep it anyway: the quadratic returns the moment anything re-opens a scan.
- **RSS is the price and it is worth paying: 597 MB → 1,030 MB.** One retained `MetadataLoadContext` costs about 430 MB of mapped metadata; building and tearing down 2,952 of them cost 2.1 M page reclaims and 20 s of `sys` time. **RSS was also the decoy that hid this for two months** — the July fix had made peak RSS look healthy, and it stayed healthy right through the regression.
- **The July note's named first suspect is measured and small.** The per-member scratch arrays in `ColumnarProgramInputBuilder` are the whole of `TryBuildMultiFile`, which is **6,142 ms of 143,319** — 4.3 %. Do not spend a slice there expecting seconds.
- **The 015-B door arc is exonerated.** The shape entered at `6110bbbcf` on 2026-07-10, two days after the 3.4 s measurement, and is untouched by every A- and B-sub-slice since.
- **`resolvedOwners.Count` is the scan counter, free and exact.** Any future question of the form "how many times did the emitter ask the external world something it had already been told" is one reflected field read after the emit. It reported 2,952 before the fix and 2,954 after (the +2 are my own two edited files' new type references), which is also the proof that the fix changed WHEN the answer is computed and not WHAT it is.
- **A harness outside the repo reproduces the SDK task exactly.** `MultiFileCompiler`'s emit-only path is reachable by reflection over a built `Compiler.dll` + `NSharpLang.Compiler.BootstrapServices.dll`; its output differed from the SDK's own `obj/Debug` assembly by **18 bytes** (2-byte PE timestamp at `0x88`, 16-byte MVID), which both proves the harness faithful and fixes the byte-identity tolerance for every future emit comparison.
- **RETRACTED MID-SLICE, and worth recording as a method lesson: an apparent emit nondeterminism was my own edit.** Two "baseline" runs produced assemblies of different size and I recorded it as a product defect; the second run had simply read the source files AFTER I patched two of them, because the harness reads source at thread start, not at launch. The determinism control run properly (same owner, same source, two processes) is **18 bytes**. **Never compare two emits across an edit to the compiler's own sources — the compiler's sources ARE the corpus.**

**Durable findings (GATE-SPEED).**

- The 2026-09-01 `sdk-emit-only` evidence had already measured the disease and named it -- "the SDK build of an N# project has no incremental skip" -- and nobody had read it. Its 132.84 s no-op is the number this slice moves to 0.58 s.
- **A separate datum for 015 item 1 (emit-path regression): the TESTS-INCLUDED emit of BootstrapServices costs 271,659 ms (273.27 s), almost exactly 2x the 132,461 ms product-only emit.** Item 1 owns seconds-per-emit and now has two points on its curve, not one; this slice owns emits-per-run (8 -> 4). The compile-time gate is untouched by this slice -- it spawns `nlc build`, not MSBuild, so an SDK-level skip cannot move its number or mask a regression in it.
- **The saving reaches the gate ONE GENERATION AFTER this merge.** The packaged `NSharpLang.Sdk` 0.1.0 is what every N# project actually compiles through, so the closing step is the coordinator's SDK republish: repack, place in BOTH `~/.nuget/local-feed` (the one consulted) and `~/.nsharp/packages`, purge the cache entry, then verify through the PACKAGED SDK that the 0.58 s no-op and the tests-flip re-emit both reproduce. run5 simulated exactly that by seeding the run's own dep-dir copy with the bytes Step 4's pack produces; no product feed was packed and no dep dir retains them.
- **One owner for the emit cost, split on two independent factors.** The 015 order’s item 1 (emit-path regression) owns *seconds per emit* — where the 132.6 s for 172,653 lines lives, N# input builder vs C# host. GATE-SPEED owns item 5, *emits per gate run* (6–7 → 3). Neither subsumes the other and neither blocks the other: item 1 landing at, say, 40 s still leaves 4 redundant emits, and this slice landing still leaves every first-of-configuration emit paying item 1’s full cost. Do not re-file either as a duplicate of the other; the compile-time gate (`tests/fixtures/compile-time/bootstrap-build-baseline.golden.json`, median ×1.5) is item 1’s instrument and is untouched by this slice — it spawns `nlc build`, not MSBuild, so an SDK-level incremental skip cannot move its number or mask a regression in it.
- Three independent arithmetic checks agree that Step 2 is exactly two emits, Step 3's pre-test portion exactly one, and Step 4 about two. The gate's step timeline is explainable almost entirely by counting emits.
- The re-emit is not self-contained: it rewrites `BootstrapServices.dll`, which is a `ProjectReference` input to `Compiler.csproj`, so the C# `CoreCompile` of Compiler/Cli/LanguageServer/Tests is invalidated too. `b16/gate.log` reprints the same four `CS8604` warnings on every invocation, which is what that looks like.
- `tests/TestSdkFeed.cs` runs a **second, private** SDK feed build inside the unit suite (`build Build.Tasks -c Release`, `pack Runtime`, `pack Sdk`) — a full Release emit that duplicates gate Step 4. Its cache lives under `Path.GetTempPath()`, and the isolation wrapper remaps `TMPDIR` into the discarded run dir, so it is **always cold** in the gate and always thrown away.
- Concurrency is bounded by shared state, not by cores: every MSBuild invocation writes the same `obj/Debug` of BootstrapServices (two lanes there is a data race), `$CLI_DLL` is a hard barrier after Step 2, and `$LOCAL_FEED` (`$HOME/.nsharp/packages`, with `HOME` remapped so it starts empty) is a hard barrier after Step 4. Step 3c must stay exclusive and last.
- Ratchet headroom is the real constraint on script-level fixes: `tests/scripts/test-all-core.sh` 916/917 (**1 line**), `tests/scripts/test-all.sh` 567/567 and `Sdk.targets` 206/206 (**0 lines**), `.github/workflows/build.yml` 81/81 (**0**). `EmitIlAssembly.cs` has 38 lines of headroom but growing C# is against the ownership direction — the fix belongs in MSBuild XML. OWN003 forbids a new `.slnf`, a new workflow file, or a new shell script, and trips on evidence left inside the byte-copy.
- The naive incrementality key is a **correctness trap**: `NSharpExcludeTests` toggles `.tests.nl` into the *same* `IntermediateOutputPath`, and those files are older than a just-built product-only assembly, so a plain timestamp `Inputs`/`Outputs` would silently skip Step 3a's tests-included emit. The key must be a stamp file named by a hash of the resolved source set + `project.yml` + references + SDK tool version.
- Recommended order: (0) make the SDK's N# emit incremental — ~532 s, no gate-script line pressure, and it fixes every developer's inner loop too; (1) share ONE packed feed between `TestSdkFeed` and Step 4 — ~150 s; (2) lane concurrency in `test-all-core.sh` behind a flag with disjoint obj dirs — ~180–240 s but 1 line of headroom, so it must pay for itself in deletions; (3) give CI the cheap deterministic steps it lacks (format contract, native estate, example chain) rather than the whole gate — ubuntu-latest cannot host 3c or the compile-time gate, and its `machine` baseline pins "Apple M4"; (4) commit-mode artifact reuse is subsumed by (0) and is not worth weakening "fresh isolated" for.

**Durable findings (IDE D3).**

- **THE PARITY COMPARATOR IS THE SLICE'S REAL PRODUCT.** `Completion_MemberAccess_MatchesQueryCompletionsAsync` builds a real
  project on disk, asks `CompletionEngine.GetCompletions` and the LSP `CompletionHandler` the SAME two positions, and asserts the
  sorted `label:lspKind` lists are EQUAL. It runs in-process because `Tests` already references `Compiler`; a `tests/native/*`
  comparator was measured and REFUSED — no native project reaches `LanguageServer.dll`, the gate's Step 2 never builds it
  (`Cli.csproj` and the playground only), and a `dll:` dependency that is absent on a clean run is a contract that passes
  vacuously. Buying it would have cost `test-all-core.sh`'s LAST line (916/917).
- **THE `get_`/`set_` LEAK WAS A CLI DEFECT TOO, so "LSP == CLI" was only worth asserting once both were right.**
  `BuildReflectionMemberItems` read `GetMethods` with no filter, so `nlc query completions` on a `string` receiver offered
  `get_Length` and `get_Chars` beside `Length`. The predicate is `IsSpecialName` and NOT a `get_`/`set_` prefix test — the
  contract proves the difference with `op_Equality`, which a prefix test would keep and the flag drops. Recorded as a CHANGED CLI
  OUTPUT, pinned in `tests/native/completion-engine`.
- **THE ESTATE CAUGHT A FALSE CLAIM IN THIS SLICE'S OWN COMMENT, which is what the contracts are for.** `MemberSortText` padded
  ranks to FOUR digits and the comment asserted "a rank past the pad still sorts after every padded one". It does not: an LSP
  `sortText` is compared as TEXT, so `"10000"` sorts BEFORE `"9999"` and the tail of any list past ten thousand items reverses.
  The pad is now TEN digits — `int.MaxValue`'s own width — so the failure has no representable input.
- **THE FALLBACK TIER IS LOAD-BEARING AND THE TWO OLDEST MEMBER TESTS PROVE IT.** `Completion_MemberAccess_NSharpClassAsync` and
  the CLR-collision variant open `file:///test/...`, which has no `project.yml` and no workspace root, so the snapshot lookup
  answers false. They pass unchanged, which is the evidence that a loose buffer still completes.
- **NOTHING IN THE C# SUITE ASSERTED THE BROKEN BEHAVIOUR, which is why 133 `LanguageServerTests` let D3 ship.** The one test at
  the defect's own position, `Completion_AfterDot_NoIdentifierAsync`, asserted only `Assert.NotNull(completions)` — it could not
  have failed. It was deleted as genuinely weaker; the five `Completion_Snippet_*Async` tests were collapsed into one `[Theory]`
  over the same five (label, placeholder) pairs as REDUNDANCY removal, not weakness, and every placeholder they asserted is
  still asserted.
- **`editors/vscode/test/suite/completion.test.ts` carried an EMPTY `MEMBER COMPLETIONS (DOT ACCESS)` banner** and every row of
  that suite sits at its ceiling, so the repro was paid for by dropping `no duplicate labels in completion list` — a 10 %
  tolerance that pins nothing — for a trailing-dot test on the fixture's own project path that asserts exact members and kinds,
  no scope identifiers, no keywords, ZERO duplicates and no accessors.
- **THE RATCHET'S ONE-LINE HEADROOM SHAPED THE DESIGN, not the other way round.** A `FindProjectCompletions` sibling in
  `DocumentManager.cs` is ~9 lines against 1 line of IMMUTABLE epoch headroom, and OWN004's epoch clause cannot be repinned away.
  The visibility flip moves no metric, so only that row's fingerprint changes and the reviewed head does not move on its account.
**Durable findings (FORMAT-RULE SPLIT).**

- The two halves of `1e192a8c2` touch DISJOINT owners, which is why the split is mechanical: the rule is
  `FormatterWalkState.nl` + `Formatter.nl` + their two contract files; the widening is
  `FormatCommandKernels.nl` + its contract file + `tests/CliParityAuditTests.cs` + the two ratchet keys.
  No hunk had to be edited in place — every file is either wholly kept or wholly restored, except the two
  contract files' single reformat-class blank line.
- **A blank line the formatter writes itself is not free.** `HasBlankLineBefore` holds a SOURCE line, so
  any unconditional output line must advance that baseline or every later gap reads one too wide. The
  three separators were the only such lines in `Format`; the guard on zero keeps "nothing emitted yet"
  meaning that, so the file's opening cannot become a phantom gap.
- The fix is a NORMALISATION, not a deletion: a head that already carried the blank and one that did not
  now format to the same text (ONE blank line), and a head with TWO blank lines still keeps both — which
  is the spelling the entire contract estate is written in and which must not move.
- **`FormatSafe`'s idempotence gate hid the defect behind a green gate.** The formatter never corrupted
  `ColumnarIteratorPlanner.tests.nl`; it DECLINED it, and a decline reports nothing. A safety gate that
  refuses a file silently is a defect detector whose output nobody reads.
- The estate's `Fst*` helpers all passed a NULL comment list, which drops every comment in the file — so
  no existing contract could reach a bug whose whole shape is where a comment lands. The
  `FstSafeComments*` trio is the pipeline `nlc format` actually runs, and it is the reason the rule is
  pinnable at all.
- Three files' header blank line (between the head comment block and the FIRST declaration) is dropped by
  `Format`'s `index > 0` guard regardless of this rule — it is reformat-class, not rule-class, and is
  left for the estate reformat to take with everything else.

**Durable findings (FORMAT-WRAPPING).**

- **The hug's test is about the OUTPUT, not about the grammar, and that distinction is the whole slice.** "Every element starts on the opening line and the last one will be written across lines" is the rule; "the last one is a wrapped list" is the plausible-sounding version that fails on callbacks. `ExpressionSpansLines` therefore enumerates exactly the arms of this walk that emit a newline — a wrapped list, a block-bodied lambda, an expression-bodied lambda over one of those, an `on` subscription, a `match` — and nothing else. The test is deliberately SHALLOW: `f(a + g(\n x))` wraps rather than hugs, because recursing through arbitrary operators buys little and is not obviously idempotent. If a future shape is found torn apart, the fix is one more arm here, and the estate sweep is the instrument that finds it.
- **A one-line list cannot contain a comment, so no comment clause is needed — and adding one is actively harmful.** A `//` comment runs to the end of its line, so the flat shape is never at risk. The only cheap "is a comment inside this list" test is "is it between the two delimiter lines", and that cannot tell a comment standing between two ARGUMENTS from one inside a nested lambda body; it fired on the latter and tore a hugged callback apart. What survives is the useful half: a list that is ALREADY wrapping emits the comments standing between its elements, above the element that follows.
- **The gap tracker has to be re-based INSIDE a wrapped list or every interior comment grows a blank line above it.** `EmitCommentsBefore` asks `HasBlankLineBefore`, which measures against `LastEmittedSourceLine` — still holding the line before the STATEMENT when the walk is halfway down an argument list. Set it to the opening line on entry and to each element's line as it is emitted; this is the same discipline the statement and member loops already use, and without it the two comment contracts fail with a spurious blank line.
- **The formatter can emit a wrap the parser then refuses, and the failure mode is silent.** `IsContinuationRecoveryBoundary` ends an argument list at a continuation token that begins a statement, a declaration or a modifier. `ref` is a declaration keyword (`out` is not), so a wrapped `ref` argument makes the output unparseable, `FormatSafe` returns the ORIGINAL source, and the file stops being formatted with only a warning. The wrap is refused for `ref` instead. The same boundary means a wrapped element must sit strictly right of the line that opened the list — the canonical shape indents one level past it, so every wrap this rule emits reads back.
- **`EndLine` was already the right field and cost nothing to reuse.** It exists on `AstNode`, is stamped for statements and declarations, is read only there, and DEFAULTS TO `Line`. Stamping it on the five list nodes right after the closer is consumed is five call sites; the default is what makes hand-built trees read as single-line, so every AST-built contract in `Formatter.tests.nl` and `FormatterWalk.tests.nl` kept its expectations and the new behaviour is stated where it belongs — against source, in `FormatterSourceText.tests.nl`.
- **A `new` carries TWO independent lists and the initializer must be anchored on its own brace.** It was anchored on the `new` keyword, so `new Foo(\n a) { X: 1 }` read as a wrapped INITIALIZER when only the arguments had wrapped. The fix moved 19 golden `Golden.ObjInit` anchors and the wording of four contract names that had pinned the old anchor as the intended behaviour. `AstEq.Diff` compares `Line`/`Column` but not `EndLine`, which is why the five stamps moved no golden test at all.
- **The columnar backend declines a property assignment whose receiver is a FIELD** (NL103, node kind 23) — `state.LastEmittedSourceLine = x` does not emit, `tracker := state` then `tracker.LastEmittedSourceLine = x` does. Every pre-existing write of that property in the formatter is already spelled through a local, for this reason; it reads as a style until you try the other spelling.
- **N# HAS NO TRAILING COMMAS, so the canonical multi-line form ends with a bare last element.** One in an argument list or array literal is NL101 and in a parameter or type-parameter list NL102 — the opposite of Go, where gofmt requires one. `FormatEnum`, `FormatTest`'s case rows and the `match` arms already wrote it this way; `FormatSafe`'s reparse gate is the backstop that would have caught a violation as a whole-file no-op.
- **The indexer's `this[…]` does not round-trip and that is PRE-EXISTING, not this rule's to fix.** The formatter writes `this[i: int]: T` while the grammar reads `func this[i: int]: T` — the "pinned INDEXER case" the estate's format gate already records. So the indexer's square delimiters and its wrap are contracted directly on `AppendParameterList`, not through a source round-trip. A parameter list is also the one kind whose closer the parser does not stamp, so it wraps on its ELEMENT lines; the two tests differ only for a dangling closer under a complete first line, a shape that appears nowhere in the estate.
- **Owed follow-ups, both deliberate.** (1) `FormatterWalkState.Snapshot`/`Restore` and `FormatterPositionSnapshot` are now CALLERLESS — the measurement pass they served is gone — and are kept for one slice only because a sibling was editing that file; delete them with the estate reformat. Do not give them a new caller: a snapshot around anything that can emit a comment rolls the cursor back and emits that comment twice, which is exactly why the inline initializer path no longer uses one. (2) **The visual format-on-save confirmation in VS Code is owed and is NOT a blocker** — zero lines of Language Server, LSP handler or extension code change (`DocumentFormattingHandler.cs` calls the same `Formatter.FormatSafe`), so the backend gate covers the code path exactly; the IDE-verify session takes it in the same pass as the D3 re-verification.

**Durable findings (FORMAT-FIDELITY).**

- **A DECLINE IS THE SAFETY NET; THE DEFECT IS THE FILE THAT FORMATS.** Re-emitting a raw literal's bare content produces valid, idempotent, WRONG code wherever the content lexes as one expression — `v := """abc"""` → `v := abc`, `P("""abc""")` → `P(abc)` — so both of `FormatSafe`'s gates pass and the file is rewritten on disk, and through `DocumentFormattingHandler` on format-on-save. The eight decliners were the files where the bare content happened NOT to re-read. Any census that counts what `FormatSafe` refused understates this class by construction; the instrument is **format twice and diff**, and the acceptance measurement is `--check` exit 0 over the whole tree.
- **FIXING ONE DEFECT IS WHAT EXPOSES THE NEXT, so re-run the census after every commit.** Five of the six were unreachable because the file carrying them declined for an unrelated reason. `ScalarCodePlan.tests.nl` holds the estate's ONLY bare separated numerals and had always declined on its raw string; `38-unmanaged-sort-comparer/Program.nl` holds the estate's ONLY real `where` clause and had always declined on `AllocExpression`. The 286-file reformat at `17aa99e58` dropped zero constraints and zero separators — that was luck, not safety, and the luck ran out on the two attributes it did reach.
- **TWO CONTRACTS ASSERTED THE DEFECT AS A FACT, EACH WITH A RATIONALE WRITTEN AGAINST IT.** `FormatterWalk.tests.nl` pinned `[A(n = 1)]` under "a named argument uses ` = ` here and `: ` in a call — that is the grammar, not an oversight" (`ParseAttributes` uses the same `ParseArgumentList` a call does, so `=` was output no parser could produce). `ParserTokenFacts.tests.nl` pinned `!CanStartExpression(TripleQuoteStringLiteral)` under "the two expression-start tables differ by exactly two tokens… folding them would break raw string literals". **Both would have been caught by a contract that named the FAMILY** — the three string forms, or the two argument spellings — instead of pinning the odd one out. Prefer a sweep over a family to an assertion about a member.
- **AN ANNOTATION IS NOT CODE, AND THE ONLY SAFE RULE IS THE SPAN.** An attribute's arguments are stored as EXPRESSIONS and its line structure is stored nowhere, so any re-render loses something: `mono-wasm` becomes a subtraction, five lines become one. There is no "re-render, but carefully" for a grammar the formatter does not own. `AttributeNode.SourceText` is the `[`-to-`]` slice, and the price — attribute argument SPACING is no longer normalised — is paid deliberately and recorded in the contract that used to assert the normalisation.
- **THE SOURCE-FIDELITY FIELDS ARE ALL THE SAME PATTERN, AND ALL DEFAULT TO "NO SPELLING".** `StringLiteralExpression.IsRaw`, `VariableDeclarationStatement.HasLetKeyword`, `AttributeNode.SourceText`, `Token.Spelling` / `Int`/`FloatLiteralExpression.Spelling`: each carries what the VALUE cannot, each defaults to the value-is-the-spelling case so every hand-built tree is unaffected, and each is read by the formatter alone — `Parse` keeps reading the stripped numeral, policy readers keep reading `Name` + `Arguments`. `Token.Spelling` is populated ONLY on the separator branch, so no ordinary numeral, identifier or keyword allocates a second string.
- **`Value` DOES NOT MEAN THE SAME THING FOR ALL THREE STRING TOKENS, AND ONLY THE FORMATTER NOTICED.** `ReadString` and `ReadInterpolatedRawString` append their delimiters; `ReadTripleQuoteString` appends neither. `StringLiteralDecoder.IsTripleQuoteStringLiteral` therefore tests for delimiters the token can never have, so a raw literal reaching `Decode` falls through to `DecodeBody` and its `\n` is decoded as an escape — still latent, and out of this batch's scope. The columnar EMIT path is immune because it reads a SOURCE SLICE (`TryGetNodeText`), which is why the defect could live in the AST for as long as it did.
- **`let` IS NOT RECOVERABLE FROM `VariableKind`, AND THE SOUNDNESS TEST IS ABOUT TEXT.** `let x: T = v` and the bare `x: T = v` are both `VariableKind.Let`. `ParseExpressionStatement`'s bare arm needs `LookAhead(2).Type == Identifier` and then an `=`, so a tuple type (opens on `(`), a by-ref (`&`), and a declaration with NO initializer are the three shapes that cannot drop the keyword. `TypedDeclarationNeedsLet` asks the emitted type TEXT rather than enumerating type kinds, so a type form added to `FormatTypeReference` later cannot silently reopen the hole.
- **A RAW LITERAL IS ONE TOKEN THAT SPANS LINES, AND THREE `EndLine` STAMPS ASSUMED OTHERWISE.** `Previous().Line` is the identity for every other token, which is why it was right for years. The formatter measures blank-line gaps from construct ENDS, so the under-report inserted a blank line above whatever followed a multi-line literal — for `$"""` as much as for `"""`, i.e. the bug predates this batch. `TokenEndLine` counts the token's own line breaks.
- **THE `--check` REPORT AND THE EXIT CODE ARE DIFFERENT QUESTIONS.** `GetCompletionKind`'s kinds 1 and 2 both exit 1, so testing `failed` first could never be caught by an exit code — it decided whether the command PRINTS which files need formatting. One unformattable file anywhere under the root turned `nlc format --check --project .` into a bare exit 1 with empty stdout. Ask the verify arm first; a decline with nothing to report still falls through, so an empty list is never printed as news.
- **THE PHASE-1 IDEMPOTENCE MYSTERY WAS THE PARSER DEFECT.** `return """abc"""` failed the idempotence gate while a hand-written `return abc` was a fixed point, which made no sense until `CanStartExpression` was read: pass 1 wrote `return` and its value on TWO lines (the value was never part of the return), and pass 2 re-read them as one statement and wrote one line. Recorded because the instinct — "the formatter is non-idempotent" — pointed at the wrong owner for the whole of PHASE 1.

### 4.11 Task 022 — one external type universe, and a NativeAOT `nlc`

| slice | commit | what moved | durable finding | numbers |
|---|---|---|---|---|
| 022/2f-b — scoped `typeof` resolution and external type admission | this commit (branch `stream/022-s3b2-load-surface`) | `ColumnarTypeOfPlanner` resolves production `typeof` names through the existing exact source/import/alias catalog and replaces external admission lists with an assembly-qualified identity round trip. Scalar, array, nullable, byref-like, source-builder and builder-generic lowering facts remain. Callerless JSON admission and `RequiredTextWriterType` are deleted. Five estate contracts plus the original 38-shape production-source table in `cli-command-contracts`; language-tour docs updated | The handoff counted **16 passes as 13**. The product catalog returns **Missing** for `System.Uri`; its separate probe's 22/22 resolution claim did not measure this catalog. `List<Source>` cannot round-trip through `Assembly.GetType` before the source builder closes: the ownership audit caught that structural regression despite a green estate, and its existing rebinding facts are retained and contracted. HashSet type admission and key eligibility are separate facts | Matrix **38: 16 PASS / 22 DECLINE → 37 PASS / 1 DECLINE**; 21 admissions, prior passes preserved. Estate **7,635/7,635**, Columnar dev **12/12**, native emit **59/59**, matrix **1/1**, ownership **18/18**. Zero C#, no new project, no SDK republish, both ratchet keys unchanged; integration gate owned by coordinator |
| 022/4c — `TypeResolver.cs` routed at the catalog, the seed universe retired | this commit (branch `stream/022-s3b2-load-surface`) | `TypeResolver.cs` 373 → **61**: the four `Type.GetType` seed names, the lazy double-checked load and lock, the type/exported-type/namespace caches and all three reflection walks are gone; what is left is three forwards and the shape change to the LSP's own record. `EditorTypeCatalogFacts.EditorUniverseSeedTypeNames()` DELETED. `Analyzer` gains a one-line `CreateEditorTypeCatalog()` and `DocumentManager`'s private analyzer field becomes a property — both NET-ZERO on their ratchet rows. Three of the facts contract's 34 blocks retire (the seed universe no longer exists) and the roster-reachability block is RE-AIMED onto the analyzer's universe | **A NECESSARY ONE-LINE ACCESSOR STILL HAS TO PAY FOR ITSELF.** The ratchet refuses a raised ceiling, and it does not net across files — `TypeResolver.cs` shedding 312 lines buys nothing for `Analyzer.cs`. The factory was made net-zero by dropping its doc comment (the explanation belongs on the N# owner, which a mechanical host should not be repeating) and tightening 3b-4a's own three-line comment to two; `DocumentManager` paid for its accessor by turning a field declaration into a property declaration rather than adding one. A slice that needs C# to grow should re-read what it is spending, not ask for the ceiling | `TypeResolver.cs` 373 → 61 (non-blank 326 → 53); `Analyzer.cs` 2,357 unchanged, `DocumentManager.cs` 1,449 unchanged, `Program.cs` untouched (DI resolves the new ctor); estate 7,603 → 7,600 (−3 retired, the re-aimed block kept); unit suite 593 Failed 0, LanguageServer classes 272 Failed 0, `tests/native/lsp-lifetime` 3/3; differential IDENTICAL byte-for-byte on 103 `project.yml` projects; corpus sweep 74/53/114, both comparisons 114 SAME, transcript diffs 0; decline census 0; audit 17/18 → 18/18, five rows repinned (four fingerprint-only, `TypeResolver.cs` shrunk) plus both head keys; format clean. **4d — the VS Code-enabled gate and the computer-use visual round — is the coordinator's and is NOT discharged here** |
| 022/4b — the editor's type universe becomes the analyzer's | this commit (branch `stream/022-s3b2-load-surface` off `8e6e28d9b`) | NEW `EditorTypeCatalog.nl` (399 lines) + `EditorImportableType`, holding the analyzer's `_mlcAssemblies` BY REFERENCE and doing the reflection the language server's `TypeResolver` does today: full-name resolution, the simple-name scan, the importable set and the namespace set, with the alias/array/generic pipeline routed through `EditorTypeCatalogFacts` unchanged. Every cache is keyed on the assembly list's identity. ZERO C#, ZERO product wiring — 4c routes `TypeResolver.cs` at it. NEW contract, 8 blocks | **THE EDITOR'S UNIVERSE STOPS BEING FIXED, AND THAT MAKES ITS CACHES A CORRECTNESS PROBLEM RATHER THAN A SPEED ONE.** `DocumentManager` calls `LoadFromProjectConfig` once per project directory INSIDE the analysis of the first file opened from it — after the window is up and after completions may already have been served — so a namespace set filled before that point and never re-asked would insist the user's own dependency does not exist, which is the defect the slice exists to remove. Two mutants, each biting its own block: dropping the identity key fails the centre block; breaking the index-parallel exported tables fails the late-assembly block. **The second mutant was INERT on the first attempt** because the fixture put a zero-export facade at index 0 — a table of length zero is refilled every time, so mis-keying it changes nothing; the fixture now puts `System.Private.CoreLib` there. A mutation that does not bite can be the FIXTURE's fault rather than the contract's | estate 7,595 → 7,603, Failed 0; owner 399 lines / contract 224 lines, 8 blocks; differential IDENTICAL byte-for-byte on 103 `project.yml` projects; corpus sweep 74/53/114, ctlA-vs-ctlB and ctlA-vs-slice both 114 SAME, transcript diffs 0; decline census 0; audit 18/18 with NO repin — 4b adds no C# and `Analyzer.cs` is untouched; root format check clean |
| 022/3b-4b — the resolver, and `MetadataLoadContext` reaches ZERO code lines in `src/**/*.cs` | this commit (branch `stream/022-s3b2-load-surface`) | NEW `AnalyzerMetadataAssemblyResolver.nl` (177 lines) subclasses the external abstract `MetadataAssemblyResolver` and carries D3, the four-stage probe order (already loaded by simple name; the search directories in order; the exact NuGet package directory; the cache prefix scan) plus record-and-continue on a bad file. `Analyzer.cs` loses the 115-line nested `NSharpMetadataResolver`, `GetNuGetPackagesRoot` and the `_metadataResolver` field; `LoadSystemAssemblies` becomes `_metadataLoadSurface.Open()` because the surface now builds the resolver, the search-directory ladder and the context in the one door the CLR's eager core binding requires. NEW contract, 6 blocks, driving the resolver through a real `MetadataLoadContext` | **A FIX FOR A SITELESS DECLINE IS INVISIBLE TO EVERY CONSUMER COMPILED BY THE OLDER TOOLSET.** This slice was republish-gated and the gate was invisible: `class X: MetadataAssemblyResolver` declined under the packaged SDK with NL103 and NO SITE — the exact defect 022/3b-1 had already fixed — because the package predated it. **And the probe ORDER is not observable in `Resolve`'s return value:** moving stage 1 after stage 2 returns the SAME assembly, since the CLR refuses the duplicate identity itself (`FileLoadException`), the failure is recorded and the relocated stage 1 answers anyway. The first version of the contract passed against that mutant. The observable that separates the two orders is the FAILURE TABLE — a correct probe order never attempts a load that has to fail | `Analyzer.cs` 2,495 → 2,357 (non-blank 2,340 → 2,223); **`MetadataLoadContext` 2 → 0 code lines in `src/**/*.cs`** (4 comment lines remain, one of them slice 4's) — slice 3b's terminal condition met; estate 7,530 → 7,536, Failed 0; TWO mutants, both bite (stage 1 moved after stage 2 → 1 FAIL; search directories reversed → 2 FAIL), each restored under `shasum -a 256`; differential IDENTICAL byte-for-byte on 102 `project.yml` projects; corpus sweep 74/53/114, ctlA-vs-ctlB 114 SAME and ctlA-vs-slice 114 SAME, transcript diffs 0 both ways; decline census 0; audit 17/18 → 18/18, head `head-v1:2dc98a36f5c57831` → `head-v1:4a939de2efa9f870` |
| 022/3b-4a — the three orchestration decisions become an ordered plan | this commit (branch `stream/022-s3b2-load-surface` off `09f4401ca`) | NEW `AnalyzerReferenceLoadOrchestration.nl` (380 lines): `PlanRequests` is PURE — a `ProjectConfig` and a directory in, an ordered `ReferenceLoadRequest` list out — and `Load` performs it. D1 (non-NuGet dependencies before NuGet ones) and D2 (a test dependency contributes its package NAME where a normal one contributes a PATH) are the plan's ORDER and KIND. `Analyzer.cs` loses `LoadFromProjectConfig`'s body, `LoadProjectReference`, `LoadNuGetPackage`, `TryGetRestoredPackageVersion`, `GetRestoredPackageVersions`, `LoadProjectReferenceFile`, the `_restoredPackageVersionsByProject` cache, the four callerless members and two dead `using`s, keeping one forward for the reflective AspNetCore blocks. The pinned-version table joins the search directories on the by-reference seam (`BeginResolverPinnedVersions`). NEW contract, 6 blocks | **A DECISION THAT CARRIES NO LITERAL IS UNPINNABLE WHILE THE METHOD THAT MAKES IT ALSO OPENS FILES.** D1 and D2 survived task 021's audit because neither is a string or a number, and nothing ever asserted them: the only observable was which assemblies happened to be loaded on the machine running the test, which depends on that box's NuGet cache and not on the rule. Splitting the walk into a pure plan and a performer is what made them statable — six blocks now run with no cache, no network, no restore output and no file of any kind. **CORRECTION to Phase 1's census:** `LoadReferencedAssemblyByName` was NOT callerless — `DriveImports` calls it from INSIDE `Analyzer.cs`, which a census that greps OTHER files cannot see. The compiler caught it; the census did not | `Analyzer.cs` 2,720 → 2,495 (−225 against the −209 predicted; non-blank 2,535 → 2,340); `MetadataLoadContext` code lines in `src/**/*.cs` unchanged at 2, both in the resolver; estate 7,524 → 7,530, Failed 0; differential IDENTICAL byte-for-byte on 102 `project.yml` projects; corpus sweep 74/53/114, ctlA-vs-ctlB 114 SAME and ctlA-vs-slice 114 SAME, transcript diffs 0 both ways; decline census 0; audit 17/18 → 18/18, head `head-v1:73f3912b20d84a27` → `head-v1:2dc98a36f5c57831` |
| 022/3b-3 — the context is opened and closed by its owner | this commit (branch `stream/022-s3b2-load-surface` off `cf320426f`) | `AnalyzerMetadataLoadSurface` gains `Open(resolver)` — which cores the context on `AnalyzerMetadataLoadPolicy.MetadataCoreAssemblyName()` — plus `Close()` and `CreateWellKnownTypes()`; `Attach`/`Detach` are deleted, the field becomes the readable `Context`. `Analyzer.cs` hands over a resolver and nothing else: the `_mlc` field, the `new MetadataLoadContext(...)`, the `_mlc.CoreAssembly ?? throw` and the three-line dispose arm all die. NEW contract block; the five existing ones rewired from `Attach` to `Open` | **A `MetadataLoadContext` BINDS ITS CORE EAGERLY, SO THE CORE IDENTITY CANNOT BE THE FIXTURE.** Coring on the production name (`System.Runtime`) loads the framework copy into the context before any block asks for anything, and the adopt stage then claims it by construction — 3b-2's migrated "a search directory must not win" turned RED against its own rule. The dedupe rules now run on `System.Console`, a NON-core twin that also ships in both directories under one identity (208 KB implementation vs 16 KB reference assembly). A fixture chosen before the owner constructed the context was measuring a different question | `Analyzer.cs` 2,726 → 2,720 (non-blank 2,541 → 2,535), the −6 predicted in Phase 1 exactly; `MetadataLoadContext` code lines in `src/**/*.cs` 4 → **2**, both now in the resolver; surface 228 → 260, contract 267 → 318 (6 → 7 blocks); estate 7,517 → 7,518, Failed 0; differential IDENTICAL byte-for-byte on 102 `project.yml` projects; corpus sweep 74/53/114 with ctlA-vs-ctlB 114 SAME and ctlA-vs-slice 114 SAME, transcript diffs 0 both ways; decline census 0; audit 17/18 → 18/18, head `head-v1:cd90565c118ebe9c` → `head-v1:a5b58b95b09ee8cd` |
| 022/3b-2 — the metadata LOAD SURFACE leaves `Analyzer.cs` | this commit (branch `stream/022-s3b2-load-surface` off `8a144587b`) | NEW `AnalyzerMetadataLoadSurface.nl` (228 lines) owns load-by-path, load-by-name, register, the three dedupe predicates, `AddSearchDirectory` and both `RecordFailure` doors, holding `_mlcAssemblies`, `_referenceLoadFailures` and the resolver's search-directory list BY REFERENCE and the `MetadataLoadContext` from `Attach` to `Detach`. `Analyzer.cs` keeps four one-line forwards; `RegisterMetadataAssembly` and the three `IsMetadataAssembly*` predicates are DELETED outright; `NSharpMetadataResolver` takes the shared list from `BeginResolverDirectories()` instead of `new()`-ing its own. `tests/AnalyzerMetadataLoadContextTests.cs` DELETED, its ratchet row `state:"removed"`. NEW `AnalyzerMetadataLoadSurface.tests.nl` (267 lines, 6 blocks) | **THE FIXTURE THE DELETED FILE SAID DID NOT EXIST WAS ALREADY ON THE MACHINE.** Its header refused migration because it needed "an estate kernel that can compile a throwaway managed library"; what the two `[Fact]`s actually need is ONE identity at TWO paths, and `System.Runtime, Version=10.0.0.0, PublicKeyToken=b03f5f7f11d50a3a` ships twice — the framework's 34 KB facade and the reference pack's 852 KB reference assembly. A refusal keyed on the fixture's IMPLEMENTATION outlived the fixture's requirement by two slices | `Analyzer.cs` 2,798 → 2,726 (non-blank 2,605 → 2,541); estate 7,508 → 7,514 (Failed 0); differential IDENTICAL byte-for-byte on 100 `project.yml` projects (18 examples, 43 native, the 597-file root check; stdout+stderr+exit code, 822 KB, 22 result-bearing); corpus sweep 74/53/114 with ctlA-vs-ctlB 114 SAME and ctlA-vs-slice 114 SAME, transcript diffs 0 both ways; decline census 0; audit 17/18 → 18/18, head `head-v1:c84392a028a8c371` → `head-v1:21d283e7657c020d` |
| 022/3b-1 — `override` finds its target on the base chain | this commit (branch `stream/022-s2-one-universe` off `a2d75f537`) | NEW `ColumnarOverrideTargetResolver.nl` walks the declared base and its ancestors for the first accessible virtual-or-abstract member matching name and signature, identity by ASSEMBLY-QUALIFIED NAME rather than `==`. `ColumnarIlEmitter.cs`'s `TryFindObjectOverrideTarget` -- a three-name list (`ToString`, `Equals(object)`, `GetHashCode`) looked up on `typeof(object)` -- is DELETED and its arm becomes one call plus a LOCATED `emit.declaration.override-target` decline. NEW `tests/native/external-abstract-override` (3 blocks) | **`override` OF ANYTHING A BASE CLASS DECLARED WAS IMPOSSIBLE, AND IT FAILED WITH NO SITE, NO FILE AND NO REASON.** The old arm `return false`d without calling `Decline(...)`, so the trace was empty and the error header said `code`. Isolated by five probes: external abstract base with no override BUILDS, CoreLib base + `override ToString()` BUILDS, an external parameter type on a non-override method BUILDS -- only the combination declined, and `StringComparer.Compare(string,string): int` declined IDENTICALLY, proving parameter types were never the discriminator. **The proof is dispatch, not compilation**: the contract hands an N# class to a real `MetadataLoadContext`, which calls `Resolve` through the abstract base slot and resolves `System.Private.CoreLib`, with a call counter showing the override was WIRED and not merely emitted; a CoreLib control holds a `StringComparer` subclass AS the base type across three abstract slots. **The negative is owned upstream**: an `override` naming no base member is `NL311` at the front door, so the walk never guesses. **Public-only, deliberately**: a protected slot is an equally legitimate target but `MethodBase::get_IsFamily` is unmodeled, and a row plus its first use cannot land in one commit under the packaged-SDK bootstrap | `ColumnarIlEmitter.cs` **20,784 -> 20,760** (-24, non-blank 19,766 -> 19,747); the C# arm shrank and nothing grew. Estate **7,502/7,502 Failed 0** = the measured baseline, 0 estate blocks added (the contracts are `tests/native`). `external-abstract-override` 3/3. Decline census **0**. ROOT `nlc format --check --project .` clean -- it caught an unformatted `.tests.nl` on the first pass. Corpus sweep at `9c3a41ca9`, control first: ctlA-vs-ctlB `PE_DIFFS=0`/`IL_DIFFS=0`; ctlA-vs-slice `PE_DIFFS=0` over 191 assemblies and **`IL_DIFFS=0` over 14,171 keyed bodies / 91,916 rows**. Ratchet 17/18 -> **18/18** after the two-key repin (row `text-v1:9affef29bfdec41a`, head -> `head-v1:44becd95c4855ff2`) |
| 022/3a-ii — the reflection-invoked constructors become `new` | this commit (branch `stream/022-s2-one-universe` off `b3ca5afe6`, after the toolset republish from `94ff758b5`) | `ExternalAssemblyScan.CreateMetadataLoadContext` is two lines -- `new PathAssemblyResolver(paths)` and `new MetadataLoadContext(resolver, "System.Runtime")` -- instead of two `GetConstructor` lookups, two `Type[]` parameter arrays, two `object[]` argument arrays and two `ConstructorInfo.Invoke` calls; `SetObject` is deleted with them. `NullabilityMetadataReflection.CreateNullabilityContext` becomes `new NullabilityInfoContext()`. `RecordFactsSetObject` (a different function that only shares a name fragment) is untouched. ZERO C# | **THE CENSUS IS RE-DERIVED FROM A FRESHLY BUILT DLL AND DIFFED, NOT GREPPED, AND THE COUNT GOING UP IS THE PROOF THE DIFF MATTERS.** `memberscan2` over the tests-EXCLUDED estate dll: `System.Reflection.ConstructorInfo::Invoke` is the only member REMOVED, and three are ADDED -- `PathAssemblyResolver::.ctor`, `MetadataLoadContext::.ctor`, `NullabilityInfoContext::.ctor` -- so 263 -> 265. A bare count would have read as a regression; the set diff shows exactly the intended trade. **An instrument trap worth keeping**: the first census read 271 with `ConstructorInfo::Invoke` still present, because `dotnet test` leaves a tests-INCLUDED dll in `bin` (17,437 MemberRefs vs 4,616) and the packaged comparison dll excludes them -- a census must state which build it read | Production `.Invoke(` in `.nl`: **0**. Distinct reflection members 263 -> 265, diffed member by member. Estate **7,441/7,441 Failed 0** = the measured baseline exactly, 0 new blocks. Decline census **0** -- the estate now compiles the direct construction, which it could not before the republish (the shape declined inside `ExternalAssemblyScan.nl` while building under the branch CLI; packaged SDK md5 `8fe8c779…` verified in the worktree). Corpus sweep at `b3ca5afe6`, control first: ctlA-vs-ctlB `PE_DIFFS=0`/`IL_DIFFS=0`; ctlA-vs-slice `PE_DIFFS=0` over 191 assemblies and **`IL_DIFFS=0` over 14,133 keyed bodies / 91,903 rows**. One transcript rc difference, chased not waved: `compile-time-bench` 50/51, which REPRODUCES with the BASE CLI in the same tree and is a TIMING gate (median 17,010 ms vs an 11,802 ms limit whose baseline is recorded 'idle machine'), so it is pre-existing and load-dependent, not this slice. Ratchet 18/18, 0 C# |
| 022/3a-i — the construction allow-list is retired for a general rule | this commit (branch `stream/022-s2-one-universe` off `fcba80dad`) | `ColumnarConstructionPlanner.TrySelectRuntimeConstructor`'s closed `targetType == typeof(X)` chain and `IsApprovedExceptionType`'s 17 entries are DELETED and replaced by a candidate scan over `GetConstructors()` scored with `ColumnarSourceDirectCallResolver.ArgumentsScoreWithFacts` -- the same rule the ordinary call resolver already applies to methods -- requiring a UNIQUE best, guarding builder-bound/abstract/interface/open-generic targets, and checking the owner by identity STRING rather than `==`. `TryAppendRuntimeConstruction` now collects argument types before selecting. `Types2/3/4` deleted as dead. 6 contracts; 2 pre-existing pinned declines CONVERTED. ZERO C# | **THE DEFECT WAS THE LIST, NOT THE MISSING ROWS, AND `nuget:` PROVENANCE WAS NEVER THE DISCRIMINATOR** -- `new DeserializerBuilder()` (nuget-sourced) built before this slice while `new NullabilityInfoContext()` (CoreLib) did not, because the only question the gate asked was membership in a hand list of what one slice happened to need. **Step (2) measured a NO-OP**: the two conversions the Phase-1 decode predicted would be needed -- `string[]` -> `IEnumerable<string>` and the upcast to an abstract parameter type -- were ALREADY general, admitted by `TryClassifyBuiltInReferenceFlow`'s `RuntimeAssignableFrom`, so no special case was added and 3a is one change rather than two. **Step (4) is blocked on the bootstrap boundary and was backed out rather than forced**: converting the three `ConstructorInfo.Invoke` sites makes BootstrapServices USE a newly admitted shape, and the estate is compiled by the packaged SDK, which still carries the allow-list -- `new PathAssemblyResolver(paths)` declines inside `ExternalAssemblyScan.nl` while building fine under the branch CLI. It lands as 3a-ii after a republish | Newly admitted, measured base-CLI vs slice-CLI rather than asserted: `new PathAssemblyResolver(string[])`, `new MetadataLoadContext(resolver, string)`, `new NullabilityInfoContext()`, `new Random()`, `new InvalidOperationException(string, Exception)` -- all `decline site=…` -> `Build successful`; `new ArgumentException(string,string)` was ALREADY admitted (the retired arm did describe it) and is recorded as such. Estate baseline re-measured at `fcba80dad` by stashing = **7,435** (not the quoted 7,433); with 6 net new blocks **7,441/7,441 Failed 0**. Decline census **0**. Corpus sweep at `fcba80dad`, control first: ctlA-vs-ctlB `PE_DIFFS=0`/`IL_DIFFS=0`; ctlA-vs-slice `PE_DIFFS=0` over 191 assemblies and **`IL_DIFFS=0` over 14,120 keyed bodies / 91,890 rows** -- so the widening changed **ZERO** corpus rows: no project contained a `new` the allow-list declined, said explicitly rather than left implied. Ratchet 18/18, 0 C# |
| 022/2e — the loader retirements that survive (measurement + record) | this commit (branch `stream/022-s2-one-universe` off `114c4cda3`) | ZERO product files. `ExternalAssemblyScan.nl`'s `Assembly.Load` was measured by MUTATION rather than retired by inspection, and it SURVIVES: it is not dead. The two `DocQueryTypeIndex.nl` `Assembly.Location` reads were then measured against the merged code-intelligence chips (`921a27f93`) and ONE of them re-sourced: `GetReferencePackDirectories` now offers `RuntimeEnvironment.GetRuntimeDirectory()` as the FIRST seed and the indexed assemblies after it | **`Assembly.Load` IS LOAD-BEARING, AND A CENSUS WOULD HAVE UNDER-REPORTED IT.** 2d re-sourced only `metadataPath`; the same `try` still uses the loaded assembly for `identityName` (which drives `FindSemanticIdentity`'s dedupe) and passes it as the entry's `RuntimeAssembly`, which is what `FoundResolution` needs for `HasRuntimeType` -- the flag every catalog-driven emit path gates on. The mutant (identity from `AssemblyName.GetAssemblyName(metadataPath)`, `null` runtime assembly) BUILDS CLEAN and then declines at run: `new List<Point>()` over a user type goes `decline site=emit.local.initializer … for 'points'`, while hello-world still builds -- so the blast radius is catalog-resolved types only, and a program touching just the hard-modeled BCL surface never sees it. That asymmetry is exactly why inspection or a call census would have called it dead. **`EmitIlAssembly.cs`'s Cecil corelib->contract rewrite is LOAD-BEARING until task 023 slice 3.** The emitted dll carries `System.Private.CoreLib` among 13 AsmRefs; the `refint` copy carries 17 with `System.Runtime` and none of CoreLib. The blocking shape is `TypeSpec` `GENERICINST List``1<VALUETYPE TypeDef#2>` with three `MemberRef`s parented on it (`.ctor`, `Add`, `get_Count`) -- i.e. `MakeGenericType(runtime List<>, PointTypeBuilder)`, which a metadata-cored builder cannot produce. And a reference assembly cannot be loaded for execution: `BadImageFormatException: Cannot load a reference assembly for execution.` | Mutation restored byte-identically under `shasum -a 256` (`8b1af76e728499a0…`), tree clean, control re-verified green after the restore (`new List<Point>()` builds and the program prints `1`). Production `Assembly.Load` sites unchanged. **2e(ii), after the code-intelligence merge**: chip B re-sourced only the HOVER seed (`CodeIntelligenceMemberDocs.DeclaringAssemblyLocation`), so `DocQueryTypeIndex:227` still derived the dotnet root from `Assembly.Location` on the `nlc query doc` path, which nothing seeds. It now offers the runtime directory first -- `FindDotNetRootCandidate` climbs the FIRST non-empty path, so under a single-file host discovery used to fall back to `DOTNET_ROOT` alone and produce NOTHING wherever that is unset. The second read (`GetXmlDocPath`, now `:285`) is KEPT: it is a beside-the-assembly XML lookup whose empty case is already the designed fallback (the owner says so), and retiring it would lose the XML for package references outside the shared framework. 2 contracts pin that the runtime directory is a viable seed and that an all-empty seed discovers nothing without `DOTNET_ROOT` -- the shape that made the old reading degrade quietly. Estate baseline re-measured at `921a27f93` = **7,418** (not the quoted 7,413, which predates the merge); with the 2 contracts **7,420/7,420 Failed 0**. Decline census 0; `doc-query` 11/11, `completion-engine` 13/13, `query-integration` 75/75; ratchet 18/18; 0 C#. TypeSpec signature bytes `15-12-15-01-11-08` decoded against ECMA-335 II.23.2.12 rather than read off a tool |
| 022/2h — is universe A reachable? (measurement only) | this commit (branch `stream/022-s2-one-universe` off `e7e68a3f5`) | ZERO product files. Two probes outside the repo (`…/probes/mixeduniverse`, `…/probes/universeA`) build and RUN all four possible arrangements of builder core x operand universe; full table, verbatim exceptions and the proposed terminal condition in `systems-language-closeout/decodes/2026-09-02-universe-a-viability-decode.md` | **UNIVERSE A IS UNREACHABLE THROUGH `PersistedAssemblyBuilder`, AND THE WALL IS STRUCTURAL.** No arrangement can emit a MEMBER CALL on an external generic closed over a builder-defined type (`List<Foo>().Add(x)`). `MakeGenericType` refuses a `TypeBuilder` argument whatever the builder's core (`This type 'Type: UserType' was not loaded by the MetadataLoadContext that loaded the generic type or method.`); `MakeGenericSignatureType` covers every DECLARATIVE position (field/param/return/local, saved and RUN) and reaches NO member (`TypeBuilder.GetConstructor/GetMethod`: `'type' must be or must contain a TypeBuilder as a generic argument.`); and the hybrid that takes definitions from `typeof(...)` writes a DUPLICATE corelib AssemblyRef and dies at runtime with `MissingMethodException: List``1.Add(!0)`. **Two corelib objects in one module is the single predictor of a non-binding image across every red row.** The only measured route left is the `MetadataBuilder` second executor that task 022 put OUT OF SCOPE -- that ruling rested on `PersistedAssemblyBuilder` sufficing, and for this one operation it does not | **The separable win, measured and RUN**: coring the context on the REFERENCE PACK's `System.Runtime` (verified by TypeDef scan as the ref-pack definer of `System.Object`) points every emitted reference at the CONTRACT assemblies -- `System.Object@System.Runtime`, `List``1@System.Collections` -- and the exe still runs `exit=0`, which is exactly the condition that makes `EmitIlAssembly.cs`'s Cecil corelib->contract rewrite a DELETION. Today's `examples/01-hello-world` writes `System.Object@System.Private.CoreLib`. **The facade is bigger than planned**: `ColumnarIlEmitter.cs` carries **1,800** `typeof` sites / 170 distinct arguments, of which 598 are emit operands/signatures, **654 are COMPARISONS that silently flip** (measured: `mlcString == typeof(string)` is False with identical `AssemblyQualifiedName`), 539 feed those, and only **9** are compiler-own types -- so ~1,791 of 1,800 route through the facade, not the signature subset. **The 2a-2d terminal condition cannot be carried into 2e-2g** and a replacement is proposed: scope-normalised body identity (contract-equivalence on the resolution scope), every `.tests.nl` corpus project green, identical stdout/exit for executable corpus programs, `ilverify` baseline unchanged, decline census 0 |
| 022/2d — the metadata path stops coming from `Assembly.Location` | this commit (branch `stream/022-s2-one-universe` off `e7e68a3f5`) | `ExternalAssemblyScan.OpenWithReferences` resolves each common assembly's `metadataPath` from DIRECTORIES (`CommonAssemblySearchDirectories` + `CommonAssemblyMetadataPath`) instead of from `runtimeAssembly.get_Location()`. The runtime directory (`RuntimeEnvironment.GetRuntimeDirectory()`) is searched FIRST and the project's resolved reference directories after. 4 contracts. ZERO C# | **THE RE-SOURCING IS PROVEN TO BE A CHANGE OF ROUTE, NOT OF CONTENT, BY A CONTRACT THAT COMPARES THE TWO READINGS**: for `System.Runtime` the resolved path is asserted EQUAL to `Assembly.Load("System.Runtime").get_Location()`, and all 27 common names resolve to files that exist. Ordering is load-bearing and pinned: a reference-pack facade and a runtime implementation of the same name do not carry the same types, so a reference directory may only answer a name the runtime directory LACKS -- the contract feeds a fake reference directory and asserts the runtime directory still comes first. `RuntimeEnvironment.GetRuntimeDirectory()` needed no binding-plan row: it already emits, and returns exactly the directory `get_Location()` was answering out of | 0 C#; `+64/-2` over 2 `.nl`. **Production `Assembly.Location` reads in `ExternalAssemblyScan.nl`: 1 -> 0** (the estate-wide production count is 3 -> 2, both survivors in `DocQueryTypeIndex`, which is `nlc query docs`, not emit). Estate **7,378/7,378 Failed 0** = 7,359 + 10 + 2 + 3 + 4. Decline census **0**. Ratchet 18/18, no repin owed. Corpus sweep at `e7e68a3f5`: `PE_DIFFS=0` over 191 assemblies, **`IL_DIFFS=0` over 14,107 keyed bodies**, and **ZERO transcript rc differences** -- including `compile-time-bench`, which had flipped in the ctlA-vs-ctlB control and matched here, confirming that family is load-dependent and not slice-dependent |
| 022/2c — the attribute tests stop using type identity | this commit (branch `stream/022-s2-one-universe` off `e7e68a3f5`) | All four `IsDefined(attributeType, ...)` sites become full-name `GetCustomAttributesData()` scans: three in `ColumnarExtensionMethodResolver` (host type, method, parameter) and one in `ColumnarOrdinaryRuntimeDirectCallResolver`. The two `Type.GetType` attribute lookups and `RequiredParamArrayAttributeType()` go with them, and the `paramArrayAttributeType` parameter is dropped from four signatures. `ColumnarTypeEquivalenceFacts.IsSameEnumType`'s `catch` widens from `NotSupportedException` to a bare `catch`. 3 contracts. ZERO C# | **ALL FOUR SITES DEGRADED SILENTLY, NOT LOUDLY, AND THAT IS WHY THEY HAD TO MOVE.** `IsDefined` throws over a `MetadataLoadContext` (`... Use CustomAttributeData instead.`), and every one of the four sat inside a `catch` returning FALSE -- so a metadata-sourced catalog would have produced an EMPTY extension index and a params-blind overload resolver in total silence. The `TypeHandle` clause is the mirror image: it caught only `NotSupportedException` while the metadata universe throws `InvalidOperationException`, so that one would have thrown UNCAUGHT. **The analyzer already knew the rule and the columnar side did not** -- `AnalyzerOverloadScoring`'s `HasExtensionAttribute` comment states it verbatim -- but the shared owner is unreachable: a static call into `AnalyzerOverloadScoring` from a `NSharpLang.Compiler.Columnar` owner declines at `emit.return.expression` for a `Type` argument, a `MethodInfo` argument and a uniquely-named target alike, while the identical body spelled inside the columnar namespace emits. `ExternalAssemblyScan` (same namespace) IS reachable from columnar owners, so this is narrower than 'cross-namespace' and the cause is not isolated | 0 C#; `+56/-45` over 5 `.nl`. `IsDefined` sites 4 -> 0; `Type.GetType` attribute lookups 3 -> 0. Estate **7,374/7,374 Failed 0** = 7,359 + 10 + 2 + 3. Decline census **0**. Ratchet 18/18, no repin owed. Corpus sweep at `e7e68a3f5`: ctlA-vs-ctlB `PE_DIFFS=0`/`IL_DIFFS=0`; ctlA-vs-2c `PE_DIFFS=0` over 191 assemblies and **`IL_DIFFS=0` over 14,107 keyed bodies**. **A transcript red was chased down rather than waved off**: the first 2c sweep showed `systems-analysis-census` 54/66, which the controls did not; it did not reproduce (66/66 twice in the same tree with the same CLI) and a clean re-run of the whole sweep gave 66/66 -- a load flake of the known systems family, caused by launching the ratchet audit alongside the sweep. The IL comparison never moved |
| 022/2b — the literal field is read from metadata | this commit (branch `stream/022-s2-one-universe` off `e7e68a3f5`) | `ColumnarExternalStaticMemberPlanner.TryAppendLiteralField` reads `GetRawConstantValue()` instead of `GetValue(null)`; `ColumnarExternalBindingPlans` gains the `FieldInfo::GetRawConstantValue` row. 2 contracts. ZERO C# | **THE SUBSTITUTE IS PINNED AGAINST THE THING IT REPLACES, IN THE ESTATE, OVER A REAL METADATA UNIVERSE.** A contract opens `ExternalAssemblyScan.OpenWithReferences(null)`, takes `System.Int32::MaxValue` off an `entry.MetadataAssembly`, and shows `GetRawConstantValue()` answering 2147483647 where the live read is refused -- so the change is not a preference, it is the only reading that survives the universe this task is moving to. The two agree on every shape the planner reaches, including a BYTE-backed enum (`JsonValueKind.Object`) where the live read boxes the enum and the metadata read boxes the underlying byte and `Convert.ToInt32` is what the planner puts between them. **New §2.1 wall**: the columnar door does not claim a `try` statement as a block child of another `try`'s block -- it declines the whole body at `emit.statement.block-child` (node kind 49) -- so a 'does this throw' probe inside a `try`/`finally` must be its own function | 0 C#; +11/-1 over 3 `.nl`. Estate **7,371/7,371 Failed 0** = the measured 7,359 baseline + 10 (2a) + 2, exactly. Decline census **0**. Corpus sweep at `e7e68a3f5`, control first: ctlA-vs-ctlB `PE_DIFFS=0`/`IL_DIFFS=0`; ctlA-vs-slice `PE_DIFFS=0` over 191 emitted assemblies and **`IL_DIFFS=0` over 14,107 keyed bodies / 91,881 rows** (2a and 2b together, so 2b adds nothing to 2a's already-clean sweep). Ratchet 18/18, no repin owed (zero C# rows moved) |
| 022/2a — the `CustomAttributeBuilder` conversion | this commit (branch `stream/022-s2-one-universe` off `7af97ac86`) | NEW N# owner `ColumnarAttributeBlobs.nl` (148 lines) writes the ECMA-335 II.23.3 CustomAttrib blob directly -- prolog, `SerString` fixed args, `PackedLen` in all three branches, hand-rolled UTF-8 including surrogate pairs -- and the four `ColumnarIlEmitter.cs` sites (`:4117` `IsByRefLike`, `:4960` `IsReadOnly`, `:5882` xunit `Trait`, `:5883` `Fact`) become `SetCustomAttribute(ConstructorInfo, byte[])`. `CustomAttributeBuilder` reaches **0 occurrences** in `src/**/*.cs`. 10 contracts | **THE CONVERSION MOVES NO EMITTED BYTE, AND THAT IS MEASURED TWICE.** Directly: an assembly built both ways in one process has `BLOBS_IDENTICAL=True` over all four blobs (`01-00-00-00` for the three no-arg sites; prolog + `11` + `NSharpDescription` + `PackedLen` + UTF-8 + `00-00` for `Trait`). End-to-end: xunit still discovers and names all 7,345 estate contracts, which it can only do by reading the hand-written `Trait`/`Fact` blobs. **Two language walls found while writing it**: an int LITERAL into a `byte[]` element declines (`b[0] = 1`; the route is `b[0] = Convert.ToByte(x)`, the `long[]` precedent generalises), and **N# has no `\uXXXX` escape** -- `"\ud83d"` is six ASCII characters, so a lone surrogate must be taken from a real pair with `Substring(0, 1)` | `ColumnarIlEmitter.cs` 20,784 lines UNCHANGED (4 lines replaced 1-for-1), 0 C# added; +148/+112 `.nl`. Estate **7,345/7,345 Failed 0** against the measured 7,335 baseline -- exactly +10, the new blocks. Decline census **0** for the whole BootstrapServices emit (`ExternalAssemblyScan.nl` included); instrument proven non-vacuous on a defaulted-param probe. Corpus sweep 98 targets / 262 assemblies, **control first**: ctlA-vs-ctlB `PE_DIFFS=0` and `IL_DIFFS=0`; ctlA-vs-slice `PE_DIFFS=0` over 191 emitted assemblies and **`IL_DIFFS=0` over 14,107 keyed method bodies / 91,881 rows**. Both granularities proven non-vacuous by a one-byte `ldc.i4.1`->`ldc.i4.2` flip (`PE_DIFFS=1`, `IL_DIFFS=1`, key named). Ratchet 17/18 -> **18/18** after the fingerprint-only two-key repin `head-v1:9a9904c46e3c0d73` -> `head-v1:95643491c76f5f24` (rebased onto `e7e68a3f5`, whose D4 batch had repinned it); manifest still 391 lines |
| 022/1 — the AOT capability floor (measurement only) | this commit (branch `stream/022-s1-aot-floor` off `385b7e8d1`) | ZERO product files. One probe (`…/probes/aotfloor`, 970 lines, outside the repo) run on CoreCLR and on a published Mach-O arm64 NativeAOT binary, over runtime types AND `MetadataLoadContext` types; the full table, the adjudicated `ilc` ledger and every red's verbatim exception are in `systems-language-closeout/decodes/2026-09-02-aot-capability-floor-decode.md`. The census tool was rebuilt first (`memberscan2`, MemberRef-table only) because the old one crashes | **The whole persisted-emit pipeline is green under NativeAOT over MLC types — including the EXECUTABLE path — and exactly ONE emit API is red: `CustomAttributeBuilder` cannot be CONSTRUCTED (`PlatformNotSupportedException: Dynamic code generation is not supported on this platform.`), in both universes and for every argument shape. Its substitute is measured green: `SetCustomAttribute(ConstructorInfo, byte[])`, the raw-blob overload, PASSES on both hosts in both universes — and it simultaneously removes an independent MLC wall (`CustomAttributeBuilder` type-checks arguments against the RUNTIME `typeof(string)`, so an MLC-cored builder cannot write an attribute with arguments at all). One change closes both** | 408 joined cells. CoreCLR 387 PASS / 0 AOT-RED / 1 TRIM-RED / 10 RED / 13 n/a; NativeAOT 345 PASS / **9 AOT-RED** / 36 TRIM-RED / 18 RED / 13 n/a. Native binary 3,842,376 B; `ilc` 99 warning lines, **0 errors**; 25 `IL3050` adjudicated → 23 false positives, 2 real (both `DefineDynamicAssembly`, the control, **0 estate sites**), 3 unadjudicated. Census re-derived: **132** distinct reflection members (131 at `8cf40128a`, +`MethodBase::get_IsFinal`) and **128** distinct emit members. Emit surface 124 distinct opcodes (C# 100 / N# 112, union) over 1,197 + 114 sites |

**Durable findings (022/3b-2).**

- **AN N# OWNER CAN HOLD A `MetadataLoadContext` IT DID NOT CONSTRUCT AS MUTABLE INSTANCE STATE, AND `try`/`catch` AROUND A
  CONTEXT CALL INSIDE A CLASS METHOD EMITS.** Both were probed before a line of production source was written, in a project built
  by the PACKAGED SDK — the only build that answers the question this file has to live under. `MetadataLoadContext::GetAssemblies`,
  `AssemblyName::GetAssemblyName`, `ReferenceMatchesDefinition`, `LoadFromAssemblyPath` and `Assembly::get_Location` are all
  already on the surface, so the whole move needed ZERO newly modeled members and was not republish-gated.
- **THE FOUR-STAGE PROBE'S LAST STAGE IS NOT AN OPTIMISATION, AND EXECUTION SAYS SO.** Asked for a second file carrying an
  already-loaded identity, `MetadataLoadContext.LoadFromAssemblyPath` throws `FileLoadException` ("has already loaded been loaded
  into this MetadataLoadContext"). Without the context probe the stale-beside-restored NuGet extraction would be recorded as a
  load FAILURE instead of resolving — i.e. "type not found" on types that plainly exist. The contract asserts the throw directly,
  so deleting the guard is not an equivalent mutant.
- **A CONTRACT CAN BE STRONGER THAN THE C# IT REPLACES WITHOUT REFLECTING OVER PRIVATE FIELDS.** The deleted `[Fact]`s reached
  `_mlc`, `_mlcAssemblies` and `_metadataResolver` by `BindingFlags.NonPublic`; the estate blocks drive the surface's own public
  doors over real on-disk assemblies and add three the C# never had (same path twice registers once, a failed load is recorded
  first-failure-per-identity, an unattached surface is a no-op — which is the state `Dispose` restores).
- **THE SEARCH-DIRECTORY LIST IS THE SURFACE'S STATE, NOT THE RESOLVER'S.** The resolver is rebuilt with every load context and the
  surface is not, so the list resets at `BeginResolverDirectories()` — the resolver-construction seam — and is then read in place.
  Spelling it as "the resolver clears and borrows" keeps a second `LoadSystemAssemblies` behaviourally identical to the C# that
  `new()`-ed a fresh list.
- **A CORPUS IL DIFF CAN BE THE HARNESS'S OWN SUPPORT ASSEMBLY.** ctlA-vs-slice first reported 53 DIFFERENT, every one of them
  `NSharpLang.Runtime.dll` — the C# support library the CLI copies verbatim into each project's output, byte-different only because
  the two CLIs were built in two different worktrees (the PE normaliser does not neutralise a CodeView path of different LENGTH).
  Zero EMITTED assemblies differed. Pinning that one file to the base CLI's copy and re-sweeping gave 114/114 SAME. Check whether a
  diff set is entirely support assemblies before reading it as a codegen change.
- **PROOF ORDER IS PART OF THE DELETION.** The two `[Fact]`s were run UNCHANGED against the moved surface — 2/2 green, twice, at
  two different tips — BEFORE the file was deleted, so the before/after control exists independently of the estate blocks that
  replace it. The ratchet row is `state:"removed"` with `text-v1:removed`, which OWN007 makes unreappearable.
- **`AnalyzerMetadataLoadPolicy.tests.nl`'s header carried the stale refusal and now carries the correction**, because the sentence
  that says why something could not move is exactly the sentence a later slice reads as a verdict.

**Durable findings (022/1).**

- **`CustomAttributeBuilder` is the only emit API NativeAOT forbids, and the estate has four sites.** `ColumnarIlEmitter.cs:4117` (`IsByRefLike`), `:4960` (`IsReadOnly`), `:5882` (xunit `Trait`, two string args) and `:5883` (`Fact`). The throw is in the BUILDER'S CONSTRUCTOR, so an AOT `nlc` would lose ref-struct/readonly-struct attributes and every emitted test attribute. `SetCustomAttribute(ConstructorInfo, byte[])` is the fix and is measured PASS on both hosts and in both universes — do not reach for rooting, a fallback or a second emitter.
- **The EXECUTABLE emit path works under NativeAOT, and the proof is a program that ran.** `GenerateMetadata` → `PEHeaderBuilder.CreateExecutableHeader` → `MetadataRootBuilder` → `ManagedPEBuilder.Serialize` → `BlobBuilder.WriteContentTo`, keyed on `MethodBuilder.MetadataToken`, all PASS; the native binary wrote a 2,560-byte executable from an **MLC-cored** builder and `dotnet exe-mlc.dll` printed its string. `Save(stream)` (the library path) likewise, read back clean through a fresh MLC. All 124 union opcodes, all five region openers, `DefineMethodOverride`, `DefinePInvokeMethod`, enums, properties, generic parameters and constraints: PASS.
- **Under NativeAOT a member lookup on a BCL runtime type returns NULL, and calling the member does not help.** `typeof(string).GetMethod("Concat", …)`, `Int32.MaxValue`, `String.Empty`, `String.Length`, `Array.Empty<>`, `IDisposable.Dispose`, `System.EventHandler` and `AppDomain`'s events all resolved to null — in a second run that statically calls every one of them, with no `[DynamicDependency]` and no `rd.xml`. The estate's `Type.GetMethod` (33 sites), `GetField` (19) and `GetProperty` (23) over runtime types would therefore **mis-bind silently**. Over MLC types every one of them reads a metadata file and is immune. This is the measured case for slice 2.
- **Reachability is smaller than feared where slice 5 actually needs it.** Reflecting over the compiler's OWN objects is green (`PropertyInfo.GetValue`, `MethodInfo.Invoke`, `GetProperties()` — the twenty AST sites), `Type.GetType` is green in all four probed shapes including a bare own-type name, and a never-called BCL method (`string.PadLeft(int,char)`) still resolved. Trimming is per-member and not predictable from source; the failure mode is a null, never an exception.
- **`AppDomain.CurrentDomain.GetAssemblies()` does not throw under NativeAOT — it returns 1.** A silent one-entry universe is worse than a throw: `ExternalAssemblyScan.Loaded()` would mis-bind rather than fail. `Assembly.LoadFrom` throws `PlatformNotSupportedException`, `Assembly.Load(AssemblyName)` throws `FileNotFoundException: … No metadata found for this assembly.`, and **both `Assembly.GetEntryAssembly().Location` and `typeof(object).Assembly.Location` return `""`** — confirming that `ExternalAssemblyScan.nl:132`'s `metadataPath := runtimeAssembly.get_Location()` feeds the metadata context nothing under a single-file binary.
- **The MLC-inherent red set is SEVEN members, not the four on record.** Added: `MemberInfo::IsDefined` (2 sites) and `ParameterInfo::IsDefined` (2 sites) — both convert to a `GetCustomAttributesData()` scan, measured green — and `Type::get_TypeHandle` (2 sites), which has no substitute. `FieldInfo::GetRawConstantValue` and `ParameterInfo::get_RawDefaultValue` are green; `PropertyInfo::GetValue` (9 sites) has **no** metadata substitute. Two members are red on RUNTIME types under AOT and green on MLC types — `MemberInfo::get_MetadataToken` (throws `InvalidOperationException: There is no metadata token available…`, 4 sites) and `Module.Name` (returns `"<Unknown>"`) — so the single-universe move fixes them rather than costing anything.
- **`Type::GetTypeFromHandle` is N/A-by-construction and the floor says so in those words.** It is `typeof(X)`; an MLC type has no `RuntimeTypeHandle`. At 1,516 call sites it is the estate's heaviest reflection member and runtime by construction in every one. "One type universe" therefore means the EXTERNAL catalog is single-sourced — the builder stays runtime-cored (`ColumnarIlEmitter.cs:3991`). Measuring slice 2 against the stronger reading would be measuring it against an impossible bar.
- **A warning is never a verdict, and the discrimination has to be mechanical.** 99 `ILC :` lines, 0 errors, `TrimmerSingleWarn=false` required or the ledger cannot be keyed. Of 25 `IL3050`: `Type.MakeGenericType` (8), `Type.MakeArrayType()` (7), `MethodInfo.MakeGenericMethod` (4) and `Enum.GetValues` inside `EnumBuilderImpl..ctor` (1) are FALSE — each PASSes in the NativeAOT column; only `DefineDynamicAssembly` (2) is REAL, and it is the control with **0 estate sites**; 3 (`MakeArrayType(int)`, multi-dimensional) are UNADJUDICATED and named. `IL3000` on `Assembly.Location` is real and confirmed by execution. Two instrument traps: a `PublishAot=true` project bakes `IsDynamicCodeSupported=false` into its ORDINARY build output, so the CoreCLR host must be built `-p:PublishAot=false` or the whole CoreCLR column falsely reds; and the previous decode's `memberscan` **crashes** (`InvalidCastException` at the `MemberReferenceHandle` cast) on a current build — its hand-rolled IL walker mis-sizes an instruction, so the 131 could not be re-derived with it.

**Durable findings (FORMAT-FOLLOWUPS).**

- **THE OWNER A DEFECT IS NAMED IN IS NOT ALWAYS THE OWNER THAT IS WRONG.** I filed `StringLiteralDecoder` as latent; all thirteen of its call sites hand it a SOURCE SLICE, so its classifiers succeed and it was never wrong in production. The live defect was a SECOND IMPLEMENTATION of the same rule — `PlaygroundRunFacts.DecodeStringLiteralText` — reading the AST `Value` instead. Before fixing a "latent" defect, census the inputs its call sites actually pass; two owners implementing one rule against two different inputs is the finding.
- **`StringLiteralExpression.Value` MEANS TWO DIFFERENT THINGS BY FORM, SO EVERY CONSUMER MUST BE TOLD.** The ordinary form carries its quotes (`Lexer.ReadString` appends them); the raw form does not (`ReadTripleQuoteString` appends neither). **Sniffing cannot work in principle** — a raw body is arbitrary text, so no prefix test separates one from an ordinary literal's contents. `IsRaw` is the signal, and any future consumer that reaches for a text test instead is reproducing this bug.
- **A CONTRACT THAT CONSTRUCTS ITS OWN INPUT IS ONLY AS GOOD AS ITS GUESS ABOUT THE CALLER.** `PlaygroundRunFacts.tests.nl:134` passed `"""a\nb"""` WITH delimiters and asserted the body came back verbatim — the one input the two production call sites can never supply, so it exercised a dead branch while the live branch corrupted every raw string. That is the third instance in two batches (`[A(n = 1)]`, `!CanStartExpression(TripleQuoteStringLiteral)`). **State the caller's shape, or reach the owner through the caller.**
- **A GUARD CAN BE LOAD-BEARING BY ACCIDENT, AND THAT IS WORTH A CONTRACT RATHER THAN A CLEANUP.** `SystemsAttributePolicy.Unquote` receives a raw literal's bare body and survives only because it refuses to half-strip a value that is not quoted on BOTH ends — `[trusted(reason: """abc""")]` arrives as `abc`, and a length-based "drop first and last" would answer `b`. Its comment claimed the parser keeps a literal's quotes; that is the ordinary form only.
- **AN UNREACHABLE ASYMMETRY IS CONTRACTED, NOT "FIXED".** `DecodeInterpolatedText` keys its verbatim arm on `$"""` specifically, so a plain raw literal's text would be escape-decoded — and no plain raw literal arrives, because both entry points gate on `text[0] == '$'`. Changing it would be a behaviour change with no caller to justify it; the contract records the reasoning so the next reader finds it instead of the surprise.
- **A NAME LIST CANNOT KEEP A WALK OUT OF OTHER TOOLS' DIRECTORIES.** The format exclusions already contained `.worktrees`, added for exactly this purpose, and the layout that exists is `.claude/worktrees` — `.claude` unlisted, `worktrees` undotted — so the root walk entered three other sessions' checkouts and reported 840 foreign files. A list predicts names; a rule about the first character does not have to.
- **ADOPT GOFMT'S DOT HALF AND REFUSE ITS UNDERSCORE HALF, ON EVIDENCE.** `editors/vscode/test/fixtures/simple/_rename_var.nl` and two siblings are legitimate `_`-prefixed N# sources; gofmt skips `_` because the GO TOOLCHAIN ignores those directories and `testdata` because it is a Go convention. Neither transfers. `bin`, `obj` and `node_modules` stay named because they are not hidden. Six dot-named entries were deleted, so there is one place to update rather than two.
- **AN EXPLICIT HIDDEN ROOT IS HONOURED BY THE EXISTING STRUCTURE, WHICH IS A CONTRACT AND NOT A BRANCH.** `EnumerateFormatFiles` pushes the project root without testing it and filters only discovered children, and paths reaching the predicate are RELATIVE to that root — proven end to end: `--project .claude/worktrees/<name>` still discovers and reports that tree.
- **A TREE-WIDE FORMAT CLAIM MUST BE MEASURED IN THE LIVE CHECKOUT.** The previous batch's clean root `--check` ran inside a `/private/tmp` worktree, which has no `.claude/worktrees` beneath it — true, and it did not generalise. `--check` writes nothing, so the honest measurement is to point it at the real tree rather than a copy.
- **THE COLUMNAR BACKEND DECLINES A CALL THAT OMITS A DEFAULTED PARAMETER, AND THIS SLICE RE-LEARNED IT AS A BUILD FAILURE.** Adding `isRawBody` to `Decode` broke `ColumnarParserKernels.nl:8517` (`emit.local.initializer`). Every N# call site of both entry points is now written at FULL ARITY; the C# sites keep the default. Adding a defaulted parameter to an N# owner is a change to every N# caller.

### 4.12 Task 023 — the ECMA-335 metadata writer

| slice | commit | what moved | durable finding | numbers |
|---|---|---|---|---|
| Compiler generic-call binding and returns | `3949eb515`; assertions `14f6c4f3b` | Seven whole methods and fifteen direct routes; six planner controls; three complete C# end-to-end contracts migrate to N# | Preserve equality/identity distinction, partial binding writes, null failures and narrow return rules | C# emitter −174; C# tests −152/−12 markers; focused6, native7 baseline/candidate, declarations118, audit18; fresh448s gate590/7,849,52native,68IL. Proof (`2026-09-06-generic-binding-ownership.md`) |
| Compiler sibling constraint validation | `244c0998a`; seed `7f929aeb2` | Seven complete validation/substitution/interface methods move to N# with eight canonical controls; direct production routes | Explicit protected enumerators preserve disposal; SymbolType SZ-before-byref ordering is pinned | C# −155/−145 lines; focused 65, native 118 unchanged, audit 18; fresh 449s gate 593/7,843, 52 native projects, 68 IL. Proof (`2026-09-06-sibling-constraint-ownership.md`) |
| Compiler generic-constraint application | `be3defa12` | Complete application, declared lifting, consumed map and safe-array dependency become N#-owned; four C# methods deleted, fourteen direct routes | Preserve source-owner registration, mutation/output/catch phases and shared map identity | C# −107/−103/−5,028 bytes; focused 56, native 115, audit 18; fresh 468s gate 593/7,833, 52 native projects, 68 IL. Proof (`2026-09-06-generic-constraint-ownership.md`) |
| Compiler constraint seed | `eb750c4fa` | Exact N# interface-constraint setter admission and canonical/direct native controls; no C# change | Full proposed source drove one required row; source-owner registration belongs in generic fixtures | Fresh backend gate: 593/7,822, 52 native projects, 68 IL assemblies; packaged SDK 9/9, 12 payloads match. Proof (`2026-09-06-generic-constraint-ownership.md`) |
| 023/S2.2(l) — entry-point realization | product `070ad0a49`; tested `efa3a8cab` | Complete selection/wrapper owner becomes N#; reached awaiter type keyed | Preserve live indexed reads, concrete first-hit fallback, partial output and wrapper phases | C# −40/−37/−2,422 bytes;22 keyed/14 handle-only; gate 461s:593/7,821/115, audit 18,68 IL; fixed 94/2,184 each and strict 258/435 equal; l1 SDK unchanged. Proof (`2026-09-06-s22l-parity-proof.md`) |
| 023/S2.2(l1) — concrete dictionary value enumerator prerequisite | product `9e1093c67`; controls/tested `6687505e4` | Exact N# builder-bound enumerator admission; no C# move | Observe actual source-builder handle; retain closed/key/value identity boundaries and concrete addressed iteration/finally | +3 canonical, +3 native; gate 448s: 593/7,816/114, audit 18, 68 IL; fixed 94/2,184 each and strict 258/434 unchanged; SDK same-source 3/3, all 12 payloads verified; emitter/ratchet unchanged. Proof (`2026-09-06-s22l1-parity-proof.md`) |
| 023/S2.2(l0) — catalog reference array prerequisite | product `05187654e`; controls/tested `71d489a5c` | N# admits catalog reference elements through the existing exact identity gate; no C# move | Preserve real array signature and operations; honest/forged identity twin; direct Array.Empty generic binding remains separate | +4 canonical, +2 native; gate 450s: 593/7,813/111, audit 18, 68 IL; fixed 94/2,184 each and strict 258/434 unchanged; SDK same-source 2/2, all 12 payloads verified; emitter/ratchet unchanged. Proof (`2026-09-06-s22l0-parity-proof.md`) |
| 023/S2.2(k) — member iterator discovery/admission | initial `9dc7edc85`; ratchet `5614eb20c`; controls `159dfab2f`/`7d579e98e`; corrected/tested `137462ab1` | Complete member driver becomes N#-owned; necessary known-generic inheritance rule corrected in N# | Live first-hit/disposal/repeated-name/ordinal phases; concrete Count null trap; source-element IDE probe distinguishes the corrected path | Emitter 18,923/17,984 (−51/−51/−3,115 bytes);21 keyed/15 handle-only; 94 images/2,184 tests each equal; strict 260→258 with 258 baseline retained; native 109/109. Fresh 522s gate 593/7,809/36 VS Code/109, audit 18; visual PASS; j1 seed unchanged. Proof (`2026-09-06-s22k-parity-proof.md`) |
| 023/S2.2(j) — connected iterator realization | `20caf6997`; native `eaa10aaf5`; ratchet `269ead8d`; persisted/tested `4b5399140` | Complete sync/async drivers and canonical helper closure become N#-owned;15 consumed type rows keyed | Keep registration/decline/member/factory phases; actual persisted field retains machine VAR under factory MVAR owner; assert rows before bake and use actual generated identity | Emitter 18,974/18,035 (−290/−265/−18,756 bytes);21 keyed/15 handle-only; fixed 94 images/2,184 tests each equal; strict 258/434; native 109/109 image equal; persisted 2/2. Fresh 458s gate 593/7,803/109, audit 18; j1 seed unchanged. Proof (`2026-09-06-s22j-parity-proof.md`) |
| 023/S2.2(j1) — generic parameter declaration prerequisite | `4ab360c71`; native/tested `a8a5fb436` | One exact BCL generic-parameter call and concrete returned element admitted by existing N# owner; no C# move | Retain genuine GPBuilder[]; copy elements to Type[]; use Type receiver for MakeGenericType. Public return signature differs from covariant runtime implementation array | +2 canonical 2/2; native 7/7; declaration replay 1/1; fixed 94 images/2,184 tests each equal; strict258/433 unchanged. Fresh 452s gate 593/7,798/107, audit 18, SDK 1/1; ratchet unchanged. Proof (`2026-09-06-s22j1-parity-proof.md`) |
| 023/S2.2(j0) — continuation binding prerequisite | `74e0c908a`; wording `9be5346d4`; native/tested `b57676617` | One BCL Ldftn field admitted by existing N# binding owner; no C# move | Explicit MethodInfo/FieldInfo operands isolate binding; actual baked ctor token and delegate execution prove admission. Preserve existing source T[] refusal | +2 canonical, focused 3/3; native 6/6; fixed 94 images/2,184 tests each equal; strict 258 unchanged. Fresh 455s gate 593/7,796/107, audit18, SDK 1/1; ratchet unchanged. Proof (`2026-09-06-s22j0-parity-proof.md`) |
| 023/S2.2(i) — record synthesis | `1b067f203`; native `0d3c14c35`; direct/tested `2d156b43b`; ratchet `5dde45f26` | Complete PASS 0e driver and five structural type consumers become N#-owned; two C# helpers deleted | Later-row partial progress must execute the retained body, not merely observe its builder; old helper witness uses matching immutable dependencies | Emitter19,264/18,300 (−70/−66/−3,479bytes);6 keyed/30 handle-only; fixed94 images/2,184tests each equal; strict258 unchanged; native15/15 both; old witness1/1, mutation2pass/1fail. Fresh452s gate593/7,794/107, audit18; ratchet `head-v1:aa711599f6919ff9`. Proof (`2026-09-05-s22i-parity-proof.md`) |
| 023/S2.2(h) — generic-constraint lookup | `47d0a062d`; controls `68c0a8387`, `16a0f27f`, `5a5b3f001`, `18c079268`; tested `e170415204` | Exact-map/weak name+ordinal/reflection lookup becomes N#-owned; two C# helpers deleted and one direct forward | Same-map generic enumeration preserves array identity, guard/catch phases and disposal-before-reflection; real shared event trace replaces insufficient counters | Emitter19,334/18,366 (−43/−41/−1,128bytes); fixed94 images/2,184tests each equal; strict259→258 removes old unused-System NL010; old witness3/3, predicted mutation2pass/1fail. Fresh453s gate593/7,787/107, audit18; ratchet `head-v1:3535178e0c882670`. Proof (`2026-09-05-s22h-parity-proof.md`) |
| 023/S2.2(g) — live source-definition discovery | `770482e8e`; controls `de83c4197`; catch correction `096968ae7`; this integration commit | First-hit Builder identity, direct/struct/interface/closed discovery move to N#; three C# helpers deleted, eight direct routes | Exact generic Current, disposal/out timing and delayed Values are consumed IL; generator witness had to observe the cloned enumerator; empty generic catches now explicitly return false | Emitter19,377/18,407 (−107/−98/−2,646bytes); fixed94images/2,184tests each equal; strict 259 unchanged after measured NL011 correction; old private-helper witness 3/3 and predicted2-red mutation. Ratchet `head-v1:5605ce87ef5e4440`. Proof (`2026-09-05-s22g-parity-proof.md`) |
| 023/S2.2(g1) — BCL empty type-array field prerequisite | `f243d421` (worker `765776ce`); this integration commit | Four N# lines bind Type.EmptyTypes through the existing semantic static-field owner | Preserve the BCL empty-array identity and delayed registry.Values reads in the pending discovery cut; exact ldsfld and typed out assignment verified | No C# or ratchet change; estate 7,759; native declarations105; fixed corpus94 images/2,184 tests each equal; actual f543 same-source declines/f243 passes1; strict259 unchanged. Gate/live seed remain receipt-gated. Proof (`2026-09-05-s22g1-parity-proof.md`) |
| 023/S2.2(g0) — exact enumerator storage prerequisite | `504946215`; native controls `958bffd63`; this integration commit | N# admits genuine IEnumerator<T> over an already-admitted source element, preserving exact Current and disposal spelling | Storable protocol state stays separate from collections; exact AQN rejects foreign namesakes; discovery remains C#-owned until gated seed repin | No C# or ratchet change; estate 7,757; fixed corpus 94 images/2,179 tests each equal; compatible controls 103/103 and 48 MethodImpl rows equal; old source-element local declines/new passes1; strict259 unchanged; audit 18/18. Proof (`2026-09-05-s22g0-parity-proof.md`) |
| 023/S2.2(f) — base bindings and method realization | `86c88c496`; controls `453e467b8` / `f6191720f`; this integration commit | Derive consumed base bindings from the existing N# walk and remove ordinary DefineMethod replay from C# | Actual ancestor and open/effective signature remain distinct; captured host name/return/parameters are copied; validation still precedes all attachments after default metadata | Emitter 19,484/18,505 (−1/−1/−38 bytes); combined estate 7,756; declarations 99. Three-arm parity 94 images/2,177 tests each; exact controls 99+3 and 45+5 MethodImpl rows; strict 259 unchanged; audit 18/18, `head-v1:8484731b27e8462d`. Proof (`2026-09-05-s22f-parity-proof.md`) |
| 023/S2.2(e) — iterator declaration members | `588195300`; native controls `d9d4ccf60` / `78082a678`; this integration commit | Eleven C# declaration lookups move to consumed immutable N# bindings; shared owner-qualified signature relation | Open external VAR, machine VAR and factory MVAR remain distinct. Lookup/rebind/retain/attach/body phases and missing-member failures are preserved; incompatible existing-member mutation has an explicit new structural rejection boundary | Emitter 19,485/18,506 (−7/−7); estate 7,742; declarations 97. Three-arm parity 94 images/2,173 tests each, zero differences; exact controls 97+25 and 42+117 MethodImpl rows each; strict 259 unchanged; audit 18/18, `head-v1:69340a92fd35d5ea`. Proof (`2026-09-05-s22e-parity-proof.md`) |
| 023/S2.2(d) — external-interface members | `405483ca4`; controls `4343633df` / `e330dfacc` / `7009a190d`; this integration commit | External enumeration/matching/completeness move to N#; C# matcher and loops deleted; immutable external bindings consumed | Preserve unfiltered GetMethods/first-Methods policy and read order. External VAR/MVAR identity derives actual metadata owners; all bindings validate before attachment. Required/optional modifier lists retain separate order | Emitter 19,492/18,513 (−25/−24); estate 7,736; declarations 93. Three-arm parity 94 images/2,169 tests each, zero differences; exact controls 24/24 and 31 MethodImpl rows each; strict 259 unchanged; audit 18/18, `head-v1:5797117d0e0f694e`. Proof (`2026-09-05-s22d-parity-proof.md`) |
| 023/S2.2(c) — closed source-interface members | `0813c1ac`; controls `417f66e71` / `93ecaf6d`; this integration commit | Closed matching/completeness/substitution and shared generic method rebinding move to N#; four C# helpers deleted, immutable open/context/effective bindings consumed | Preserve TypesEquivalent, first Methods row, original ordinal context and reflection branch. Derive signature once; snapshot source facts and validate every binding before attachment | Emitter 19,517/18,537 (−96/−85); estate 7,726; declarations 89. Three-arm parity 94 images/2,165 tests each, zero differences; exact controls 20/20 and 24 MethodImpl rows each; strict 259 unchanged; audit 18/18, `head-v1:3e5ff5c7c0070ed0`. Proof (`2026-09-05-s22c-parity-proof.md`) |
| 023/S2.2(b) — ordinary source-interface members | `4b592311`; controls `ad303387`; this integration commit | Ordinary source-interface lookup moves to N# and produces an actual declaring/signature binding consumed before override attachment; C# recursive helper deleted | Preserve CLR Type equality, first Methods row and depth-first order. Validate against the consuming table with independent runtime companions before all attachments. Readonly storage correction closes the prior backing-field/array mutation gap | Emitter 19,613/18,622 (−16/−15); estate 7,714; declarations 85; iterators 25. Three-arm parity 94 images/2,159 tests each, zero differences; exact controls 16/16 and 19 MethodImpl rows each; strict 259 unchanged; audit 18/18, `head-v1:8ff51ba796192fbc`. Proof (`2026-09-05-s22b-parity-proof.md`) |
| 023/S2.2(a) — canonical structural resolution | `77686382`; this integration commit | Ordinary/generic-aware canonical resolution and dependency closure move into N#; thirteen C# helpers are deleted. The typeof pool/executor consumes the selected key/runtime pair | Fresh emission tokens, distinct source/synthesized and VAR/MVAR owners, erased-enum provenance and pre-IL validation. Actual pool census 36/12 corrects the earlier name-only count; 35 handle-only consumers remain | Emitter 19,629/18,637 (−1,059/−1,040); estate 7,703; declarations 79; iterators 25. Three-arm parity 94 images/2,155 tests each, zero differences; exact new controls 14/14 each; audit 18/18, `head-v1:0693c72e2dad21ec`. Proof (`2026-09-04-s22a-parity-proof.md`) |
| 023/S2.1(i) — method overrides | `75fa5a77`; this integration commit | All fourteen C# attachments move to consumed ordinary/iterator N# records; two MethodInfo equality domains, final flags, deferred decline and target order are N#-owned | Runtime handles are retained without eager MethodBuilder reflection. Physical MethodImpl table order differs from attachment call order; both are preserved. Fixture typeof/default-argument failures were measured and fixed without the discarded reflection wrapper | Emitter 20,688/19,677 (−26 each); estate 7,676; native declarations 76; both-CLI new controls 10/10. Three-arm parity 94 images/2,145 native tests each, zero differences; audit 18/18, `head-v1:dc4ce2dde3db9257`. Proof (`2026-09-04-s21i-parity-proof.md`) |
| 023/S2.1(h) — P/Invoke declarations | `0cde66a0`, checkpoint `69ad857b` | N# sparse source-ordinal rows own native selection/validity/declines/names/flags/conventions and PreserveSig OR; C# consumes after signature resolution. Shared flag helpers move to existing ColumnarFunctionInput, with one shorter InputBuilder expression | Stage-0 green did not imply strict-source green: an added NL412 exposed the global helper boundary and was removed without duplicating its flag. Parser-only negative probes were rejected; retained N# tests mutate parsed metadata to reach actual return → parameter → native → default failure order | Emitter 20,714/19,703; builder 1,044/975, −9 bytes. Estate 7,666; native declarations 66; both-CLI new controls 7/7. Three-arm parity 94 images/2,138 native tests each, zero differences; audit 18/18, `head-v1:1a04757c9e9e81ad`. Proof (`2026-09-04-s21h-parity-proof.md`) |
| 023/S2.1(g) — custom attributes | `f6ebcf42`, merge `4f2a8e63`, checkpoint `54faf94a` | Four attribute families' selection, blobs and ordered attachment live in N#; four C# SetCustomAttribute calls removed | Corpus commands must use their archived corpus root; all three arms were rerun after rejecting the live-cwd harness. Constructor resolution remains S2.2 | Estate 7,658; 94 images/2,138 native tests per arm, zero differences; audit 18/18. Fresh backend gate 474 s on exact pushed `54faf94a`. Proof (`2026-09-04-s21g-parity-proof.md`) |
| 023/S2.1(f) — shared empty constraint rows | `08c67e468` | The existing generic-constraint planner keeps one static readonly empty array; missing-row reads reuse it, and present rows retain their original identity. One reference-identity contract; zero C# changes | `dc3131202` allocated per missing row where the host used `Array.Empty<string>()`. That generic BCL call declines; a field initialized by a factory emits one `.cctor` allocation plus `ldsfld` reads. The lowercase cache/factory names still emit CLR-public metadata under the existing declaration policy | Focused estate **3/3**; identity probe **0/1 before, 1/1 after**; full estate **7,633/7,633**. Four-arm whole-PE proof **94 assemblies, IL_DIFFS=0**, identical path sets and outcomes; each arm **73/75 projects, 2,117 native tests passed**, only two identical systems-template declines. Root format clean; proof (`2026-09-04-s21f-parity-proof.md`) |
| 023/S2.1(f) — generic constraint guards, proof completed | `dc3131202` (implementation); this commit (evidence) | The two where-site bounds guards moved to the existing N# planner; their historical whole-PE proof is now complete against `51fa6592b` | Both compilers and corpus sources come from committed trees. Repo-shaped CLI snapshots preserve subprocess root discovery; committed Playground/LanguageServer outputs and both refint/runtime halves eliminate missing-dependency exclusions. Copied dependencies are excluded from the emitted-output count | Pristine control and pre/post: **94 assemblies, IL_DIFFS=0, no missing paths or outcome differences**. Historical estate **7,632/7,632**; native tests **2,117/2,117**. One-byte IL mutation changes exactly one assembly and the predicted stdout. Integration gate remains coordinator-owned; proof and reproducible harness (`2026-09-04-s21f-parity-proof.md`) |
| 023/2 S2.0 — what a second executor can execute (measurement + decode; the F2 fork DECIDED) | this commit (branch `stream/023-s2-writer` off `8a144587b`) | ZERO product files across four commits: one decode, `decodes/2026-09-03-writer-second-executor-decode.md`. The method-body key harness REBUILT OUTSIDE the repo (`nl23_bodykey.py`, front-ended by `ilspycmd -il`, **zero C# written**) because the B-arc's comparator survives in NEITHER `nl98keep` NOR `nl97keep` NOR any live worktree, and `nl89-ilcompare.py` is whole-PE and cannot serve an A/B between two writers. Corpus swept three times (baseline, a two-marker and a three-marker scratch mutation, each reverted) | **THERE IS NO DECLARATION PLAN-ROW IR AT ALL, AND THE FORK IS DECIDED BY A STATIC CENSUS RATHER THAN BY THE CORPUS RATE.** `TryEmitColumnarAssembly` walks `ColumnarProgramInput` — a SOURCE-shaped table whose type references are canonical STRINGS — and calls Reflection.Emit imperatively; the 26 N# owners it consults answer QUESTIONS, not rows. **FORK VERDICT (B), the plan-recording sink, coordinator-accepted**, with four binding constraints recorded in §4.4 of the decode: the sink is N#-OWNED beside `ColumnarCodePlan` and emits the SAME schema; the C# change is one field's type plus six locals with its before/after size DECLARED for the ratchet; every recorded body passes `ValidateMethodBodyStack` so maxstack and the region semantics come from ONE place for both producers; and a body the validator refuses is a LOCATED finding, never a silent skip. **THE READING THAT LOOKED LIKE A RESULT AND WAS NOT ONE:** `ALL − DOOR` is not "synthesized bodies" — `Execute` has FOURTEEN FRAGMENT-GRANULAR callers in N# that emit an expression's rows onto the host's own `_il` mid-body, so **the SCHEMA is the discriminator and the call site is not**; the two-marker design answered the wrong question and was rebuilt as three. **F6 RE-DERIVED:** `MethodBodyStreamEncoder`'s two non-`InstructionEncoder` `AddMethodBody` overloads and all six `ExceptionRegionEncoder` members carry no byref and no `Action<T>`, so slice 1's blanket "the body layer is REFUSED" does not describe them — they decline as CATALOG rows — and the writer needs neither: `AddMethodDefinition` takes a plain int `bodyOffset` and the whole `BlobBuilder` byte surface passes and RUNS, so byte-level bodies cost **no catalog row and no republish**. **THE INSTRUMENT CAUGHT ITS OWN MUTATION**: the marker arm's only build difference was `tests/native/ownership-audit` failing, because the growth ratchet refused the one C# line the marker added | Corpus at `8a144587b`: **73 targets, BUILT 66, 67 N#-emitted assemblies, 4,331 keys, 4,320 bodies**. **WHOLLY row-described (schema v4) 774 = 17.9%** (DOOR-claimed 566 = **13.1%**, synthesized 208 = 4.8%); partially row-described 3,243 = 75.1%; **ANY plan row 4,017 = 93.0%**; NONE 303 = 7.0%. The door figure CORROBORATES the inherited 461/3,590 = 12.8%. `DOOR ⊂ WHOLE` True; `DOOR ∩ FRAG` predicted 0, measured **2**, both CONSTRUCTORS whose field initialisers are fragment-planned and whose body is door-claimed — a real property, not an instrument fault. Fork census over `ColumnarIlEmitter.cs`: **1,104 `.Emit` sites** (235 no-operand / 869 operand), **88 distinct opcodes, only 37 operand-carrying**, **8 sink members**, **6 new opcode constants** (`Bge`, `Constrained`, `Ldftn`, `Ldobj`, `Stobj`, `Stind_Ref`), **0 new operand kinds**; plan publishes 109, union **123** (task text says 124 — OPEN, unattributed). **Three harness defects found by measuring, all fixed**: the deny list tested the FLATTENED collected filename so ~11,700 third-party bodies inflated the denominator (14,255 vs 2,531 — the first run's 16.0%/3.5% are VOID); repo-relative `dll:` deps broke in the archive copy, costing 23 of 72 projects (now linked: **49/72 → 66/73 built**, +1,789 bodies incl. the 1,059-body `AnalyzerCleanSource`); and the two-marker design itself. **NEW LANGUAGE DEFECT FILED**: the lone `U` (uint) literal suffix does not emit at any magnitude while `UL`/`L` do — owner `ColumnarScalarLiteralPlanner.TryParseIntegerLiteral`, and the rejection was CONTRACT-PINNED as a fact at `invalidIntegers[4] = "1U"` |
| 023/1 — the spelling gap (measurement + decode) | this commit (branch `stream/023-s1-spelling-gap` off `9c3a41ca9`) | ZERO product files. 48 probe projects OUTSIDE the repo, each a real `nlc check` + `nlc build` and, where marked, `nlc run`; the member table, the cause groups, the refusal of the SRM encoder layer and every filed gap with its probe are in `systems-language-closeout/decodes/2026-09-02-writer-spelling-gap-decode.md`. The hello-world writer (`…/probes/023/hw_writer`, 105 lines of N#) drives `MetadataBuilder` with ZERO `System.Reflection.Emit` | **THE WRITER IS SPELLABLE, AND FOUR OF THE SIX PREDICTED WALLS DO NOT EXIST.** An instance call on an external STRUCT receiver (`OpCodes.Ret` -> `op.get_Name()`), an external struct in a PLAIN LOCAL, one returned by value from a CALL, and a CHAINED call on a call result all PASS and RUN — so the 2026-09-01 decode's "no plan can describe a VALUE receiver" is superseded for these shapes. **The two walls that were real were closed ALLOW-LISTS, not language**, of exactly the class 022/3a-i had just retired for construction. **The plain-local shape had no precedent anywhere in the estate** — `ColumnarCodePlanExecutor.nl:218,228` only ever stores `il.DefineLabel()` into an ARRAY SLOT — so it was the probe that decided whether handles could be named at all | Surface enumerated from the ref pack with `ilspycmd` + the shipped XML doc IDs, **zero C# written** for probes or census: ~200 members over ~60 types for the encoder spelling, **~95 over ~20 for the byte-level spelling**. `MetadataBuilder`: 27 of its 44 `Add*` + 5 of its 10 `GetOrAdd*`. **THE HELLO-WORLD WRITER RUNS**: builds, writes a 2,048-byte `Emitted.dll`, that assembly runs under `dotnet` on the shared framework printing `hello from the N# metadata writer` with exit 0, and `ilverify` says "All Classes and Methods … Verified." |
| 023/1b — the writer's assembly and types enter the catalog | this commit | `ExternalAssemblyScan.CommonAssemblyNames` 27 -> 28 with `System.Reflection.Metadata` (one entry, BOTH the `Metadata[.Ecma335]` and `PortableExecutable` namespaces), two pinned counts moved with it; `IsSupportedRuntimeTypeName` gains 6 classes + 31 handle structs behind `IsWriterMetadataTypeName`/`IsWriterMetadataHandleName`. 1 unit contract + 5 end-to-end contracts. ZERO C# | **THE SCAN ROW CANNOT BE WORKED AROUND BY QUALIFYING, AND THAT IS WHAT MAKES IT LOAD-BEARING.** A fully-qualified `new` (b02/b08) and a fully-qualified PARAMETER type (b09) both reach emit, but a fully-qualified STATIC RECEIVER does not bind at all — `System.Reflection.Metadata.Ecma335.MetadataTokens.X` answers `Variable 'System' not found` (b10/b11/b12) — so `MetadataTokens`, which every handle comes from, is unreachable without the row. **`IsSupportedRuntimeTypeName` stays a closed allow-list and that is recorded as a DEFECT** of the same class as the retired construction list and `ColumnarTypeOfPlanner.IsSupportedType`; the rule to come is "a catalog-resolvable type is supported", after 022/3a's helper is shared — not built here | **The row set is 37, not the 27 the plan estimated, and every difference is a measurement**: an ENUM type needs no row (023/1a made members bind; `TypeAttributes`/`AssemblyFlags`/`CorFlags` bind with none, and the contracts assert their ABSENCE); a STATIC-ONLY owner needs none (`MetadataTokens` resolves as a static-call owner, `CreateExecutableHeader()` binds as a CALL with only its RESULT type needing admission); **`PEBuilder` DOES need one as the DECLARING type of `Serialize`** — the 015-B11 `get_Module` shape; the handle family is admitted WHOLE. Flipped: b01, b03, b05, b07, c01, c03, c04 decline -> PASS. Still declining by design: c02b (omitted optional args), c03b (implicit handle conversion, NL402). Estate **7,482/7,482 Failed 0** = baseline 7,481 + 1. `columnar-emit-facts` **53/53**. Sweep **59/60**, 1,967 native tests |
| 023/1a — external enum members are admitted wholesale | merged at `d9c943a75` (as `92a319b49` + the coordinator's format fix-ups `5961b66fa`, `d9c943a75`) | `GetStaticMemberPlan`'s EIGHT enum rows deleted — four whole-type (`BindingFlags`, `StringComparison`, `NullabilityState`, `JsonValueKind`) and four single-MEMBER (`MethodAttributes.Public`, `CallingConventions.Standard`, `SearchOption.TopDirectoryOnly`, `NumberStyles.HexNumber`) — replaced by `ColumnarExternalStaticMemberPlanner.TryAppendExternalEnumMember`: every PUBLIC STATIC LITERAL field of any external enum, resolved through the same semantic owner resolution direct-call selection uses. 2 unit + 4 end-to-end contracts. ZERO C# | **THE ROW THAT WAS RIGHT ALREADY SAID WHY THE OTHERS WERE WRONG.** The `BindingFlags` row's own comment — *"a mask is USED by combining its members, so admitting a subset would only move the decline"* — described exactly what the four per-member rows did: `MethodAttributes.Public` bound and `MethodAttributes.Static` declined the whole assembly at `emit.local.initializer`, naming the LOCAL and never the member. **The `\|` operator was never the defect** (`BindingFlags.Public \| BindingFlags.Static` passed throughout); a mis-read of `a08d` nearly filed it as one, and the bisect to a single member is what corrected it. Two fences are load-bearing and contracted: an int32-representable BACKING (`Convert.ToInt32` over a wider constant THROWS — a compiler crash, not a decline), and a NON-enum owner still needing its own row (`String.Empty` must not be claimed) | Probes flipped decline -> PASS and RUN: `MethodAttributes.Static` (16), `.Family` (10), the mask in an ARGUMENT (22) and in a LOCAL (22), `TypeAttributes.Public\|Abstract\|Sealed` (385). Unmoved: `BindingFlags` local and argument (24). **No previously admitted row moved** — a12 re-checks all five deleted-row enums after the deletion. `SearchOption.AllDirectories`, recorded in §2.1 as not modeled, now binds. Estate **7,441/7,441 Failed 0** = the baseline exactly (two table tests replaced by two planner tests). `columnar-emit-facts` **48/48**. **Missed the format gate** (§2.2's rule now covers `.tests.nl`); the coordinator formatted and fixed up |

**Durable findings (023/1).**

- **Enumerate an external API without writing C#.** The reference pack ships `System.Reflection.Metadata.xml`; its member IDs carry parameter types and mark byref with `@`, and `ilspycmd -t <type>` / `-l s|c|e` gives struct-vs-class and exact optional-parameter defaults. Between them the whole surface was censused with zero probe C#, which is what let a "zero new C#" slice measure a 60-type API at all.
- **Measure a language feature on a type the catalog ALREADY admits.** The walls here are layered — assembly scan, then type admission, then member plan — so a direct probe of the target API answers only the outermost gate and hides the rest. Every language question in this slice was answered on `OpCode`, `Label`, `Index`, `MethodAttributes`, `Dictionary` and `List<int>` first; the direct probes then measured only the catalog.
- **A decline that names a LOCAL is not a decline about that local.** `emit.local.initializer` named `f`, `a`, `q`, `md` and `b` across a dozen probes whose actual causes were four different tables. Bisecting to the single member (`MethodAttributes.Public` vs `.Static`) is what turned "enum `|` is broken" into "a per-member allow-list", and the first reading would have filed a language slice against an operator that was never wrong.
- **The SRM encoder layer is REFUSED, not deferred, and the refusal is the architecture.** Every signature entry point has exactly two overloads — one `out` byref struct, one `Action<T>` — and `IsUnsupportedSignatureType` (`:414`) plus the lambda door refuse both. Writing ECMA-335 II.23.2 blobs byte by byte onto `BlobBuilder` drops 14 struct types and ~90 members, and removes struct-receiver chaining from the writer entirely. A writer should own its own encoding.
- **`out` on an external call is a CATALOG question, not a blanket byref refusal.** `Dictionary.TryGetValue(k, out v)` passes; `DateTime.TryParse(s, out d)` is `emit.call.static-member-unmodeled`. The ordinary resolver refuses byref signatures, so every working `out` today is a hand-written row — which is the same allow-list shape twice more.
- **The implicit handle conversion is a design constraint, not a blocker.** All 28 handle structs publish `op_Implicit` to `EntityHandle` and N# applies none of them (`NL402`, naming the one overload). The spelling-around — `MetadataTokens.EntityHandle(<token>)` over a token computed from the writer's own declaration order — is the two-pass row reservation a from-scratch writer needs anyway, so the constraint costs nothing it was not already paying.
- **C#'s two constant-conversion rules are different rules and must not be folded.** §10.2.4 converts only the literal ZERO to an enum; §10.2.11 converts any in-range integer constant to a narrower integral type. Folding them would make N# laxer than C# and silently accept `AssemblyFlags = 7`. Both are FILED with their probes and their sizing: the typed-local gate is `IsAssignable(TypeInfo, TypeInfo)` with **45 call sites and no literal in scope**, the argument position is a second owner, and the typed-local emit coercion is in `ColumnarIlEmitter.cs` — C#, which this task forbids adding to.

### 4.13 Census wave 19 — Compiler.Core split completed

| slice | commit | what moved | durable finding | numbers |
|---|---|---|---|---|
| Model | `32e991834..77be0b494` | Model product became its own project; its estate rows stayed with Core | The compiler must resolve the same declared type through a project boundary as it does within one project | `reseed-15efdeeaf`: Core estate **9,651/9,651**; edit→test **7/5 s** |
| Syntax | `ad240630b..9262eaaa9` | Syntax product and its estate rows moved into their own project | Build against each dependency's built assembly; the formatter and parser rows follow the syntax owner | `reseed-691229915`: Syntax **1,376** + Core **8,294**; **9,670/9,670**; edit→test **8/10 s** |
| Driver | `4635b7539..30712fa80` | Driver product and rows moved to `Compiler.Driver` | `nlc check --use-built-references` makes every project front door independently measurable | `reseed-1c052c596`: Syntax **1,376** + Core **7,591** + Driver **707**; **9,674/9,674**; edit→test **10/9 s** |
| Tooling | `0f69fae1e..d7443aa17` | Formatter and JSON tooling product and rows moved to `Compiler.Tooling` | The Tooling → Core edge is explicit and part of the release set | `reseed-76e5177ac`: Syntax **1,376** + Core **7,238** + Tooling **353** + Driver **707**; **9,674/9,674**; edit→test **5/5 s** |
| CodeIntel | `8bf153349..fc0fbc7da` | Code-intelligence product and rows moved to `Compiler.CodeIntel` | CodeIntel is above Emit and below Tooling in the explicit project graph | `reseed-90c93ede6`: Syntax **1,376** + Core **6,106** + CodeIntel **1,132** + Tooling **353** + Driver **708**; **9,675/9,675**; edit→test **9/9 s** |
| Emit | `cba7c9b76..33c7e2f9b` | IL emitter product and rows moved to `Compiler.Emit` | The emitted dependency chain is explicit; reference assembly bytes stay stable across body-only edits | `reseed-d65ccca7d`: Syntax **1,383** + Core **6,104** + Emit **57** + CodeIntel **1,133** + Tooling **353** + Driver **711**; **9,741/9,741**; edit→test **7/8 s** |
| Plan | `55d16cff7..fc8762861` | Planner product and rows moved to `Compiler.Plan` | Plan sits below Emit; Core is retained as the Semantics façade under D-B | `reseed-c7c836d8f`: Syntax **1,383** + Core **4,307** + Plan **1,817** + Emit **57** + CodeIntel **1,133** + Tooling **353** + Driver **711**; **9,761/9,761**; edit→test **16/17 s** |

**Findings.** Every reseed figure above is the sum of the passing estate rows actually printed in that
carve's `reseed.log`; no failed row is included. The measured inner loop is 5–10 seconds for the
smaller carved projects, 16–17 seconds for Plan and 28–32 seconds for Core. `memory/testing.md` §7a
records the causes: an estate-only edit skips the CLI build, `dev.sh` now builds/runs only the selected
estate project, and stable reference assemblies keep downstream builds from re-emitting. The Emit
case additionally fixed declaration-sized parse scratch (57 GB allocated → 1.1 GB) and repeated
referenced-type misses. The current front-door ceilings and integration evidence are in the wave-19
cursor above.

## 5. Remediations, corrections, do-not-relitigate verdicts

Two ratchet remediations, one mid-arc reconciliation and the wave-one product-defect chip fixes, recorded as rows:

| record | commit hash(es) | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| CHIP DECODE + FIX: the documented `skip` form fails to emit (2026-09-01) | filed by 021 slice 7; closed on `stream/chip-skip-form-emit` off `50bebbd6b` | **THE DEFECT REPRODUCED, IT IS TWO DEFECTS, AND BOTH FIXES ARE TAKEN — NEITHER BUILDS THE CAPABILITY.** (b) `AnalyzerDeclarationWalkers.AdvanceTest` phase 0 gains `ReportUnsupportedSkipClause`: a `TestDeclaration` carrying a `SkipReason` is refused as `NL323` (`ErrorCode.FeatureNotImplemented`, whose published sentence already reads *parsed for forward compatibility, not available in production builds yet*) at the declaration head, 4 columns wide, with a suggestion. (a) The docs stop promising the form: `cli-reference.md`'s Go/Rust row scored it **`5`** and now reads `None`; `for-go-developers.md`'s "Setup & Skip" example is deleted; `language-tour.md`'s "Skip Tests" becomes "Skipping a Test" and shows the DIAGNOSTIC, not a copyable sample. `memory/testing.md`'s two skip claims are rewritten. Contracts: 4 estate blocks + 4 native blocks (end-to-end `nlc test`, the delete-the-clause control, a docs scanner over every N# code fence in both spellings, and the `cli-reference` score row). **ZERO C# lines touched** | **THE FILED HALF WAS THE SMALLER HALF, AND THE ARCHIVE'S SUPPORTING CLAIM IS HALF FALSE.** Measured on a worktree CLI built at the tip: `nlc test` over the documented form exits 1 with exactly one sentence — `This product path requires successful N# columnar emission after analysis passes.` — no code, no line, no column, no reason; JSON answers `ok:false`, `error: "Test build failed."`, **`total: 0`**, so the PASSING test beside it is destroyed too. `NSHARP_COLUMNAR_DECLINE_LOG=1` shows `parse.declaration-scan … span=0:9`, but only to whoever knows the variable. The scan that refuses it is `ColumnarParserKernels.TopLevelTestHeaderEndsAt`: after the description it accepts an optional `with` table clause and then REQUIRES `{`. **But `nlc check --json` reporting `ok:true` does NOT show the form analyses cleanly — `nlc check` does not analyse `.tests.nl` AT ALL** (`checkedFiles: 0`, and it stays `ok:true` with a plain `NL001` in a test body — control probe). That is why the diagnostic had to come from the analyzer walk `nlc test`'s own build runs, which is also the only place a position exists. **Doing only (a) leaves the bare decline; doing only (b) leaves `cli-reference` scoring an unbuildable form `5`.** 020/2's ruling is untouched: §3.7's `PROVEN UNNECESSARY: skip` bullet is unchanged and nothing added emits, skips or reports a skipped test. SEPARATE PRE-EXISTING DEFECT SEEN IN PASSING, NOT FIXED HERE: every coloured CLI diagnostic writes the LITERAL bytes `\x1b[1;31m` instead of ESC (`od -c` on the captured stderr, present identically before the change) — worth its own chip | before/after `nlc test` on the same 2-test probe: one unlocated sentence + `total: 0` → `NL323 … Probe.tests.nl:7:1` with a 4-wide caret under `test` and a help line, and the old sentence ABSENT; control `probe-plain` 1/1 passed on both. `nlc check --json` BootstrapServices before/after **404 files / 243 rows / 243 errors, ROW-FOR-ROW IDENTICAL**. Estate `dotnet test` after a full `-p:NSharpExcludeTests=false --force-evaluate` restore: **7,226/7,226, Failed 0**, against a stash-baseline of **7,222/7,222** — exactly +4, the new blocks. `tests/native/cli-command-contracts` **84 → 88**, ok true. Full `nlc test` sweep of all **40** native projects: **1,798/1,799**, and the ONE red (`analyzer-clean-source`, an `undefined type names` block from the chip integrated AT `50bebbd6b`) is PRE-EXISTING — proved by stash-baseline, a CLI rebuilt with the arm removed fails the identical block, and the project contains ZERO occurrences of `skip` so the arm cannot fire in it. Four other sweep reds were HARNESS artifacts, not product: `ownership-audit` (18/18) and `query-integration` (65/65) need cwd = repo root, and the two `playground-*` projects (116/116, 19/19) need `NSharpLang.Playground.dll` built. `./scripts/dev.sh --since` selected the FULL unit suite: **596/596, exit 0**, 13m45s. 8 files, **+292/−21**, 0 C# |
| CHIP FIX: `nlc tidy` bare-prefix deletion (020 slice 43's data-loss finding, pinned-as-measured) | `stream/chip-tidy-bare-prefix` off `8cf40128a` | `TidyCommandKernels.RemovalLineStartsWithPackage` compared `packageName.Length` characters and checked NOTHING after them; it now also requires the name to END on the line — the next character may not continue a package id (letter, digit, `.`, `-`, `_`, `+`) — and an empty doomed name matches nothing. The pinned BARE-PREFIX block is CONVERTED to pin the correct behaviour; 4 estate blocks and 1 native block are added (positive, negative, idempotence, empty name, and the end-to-end `--fix` rewrite) | THE CHIP'S TITLE IS WRONG AND THE ARCHIVE IS RIGHT: `nlc tidy` NEVER deletes an `import` — it rewrites `project.yml` DEPENDENCY LINES, so NL010's owner (`LinterNamespaceImportUsage`, a namespace→known-type-name table) answers a different question and cannot be consulted. The CLASSIFIER side was already delimiter-correct (`NamespaceMatchesPrefix` requires `.` after the first segment); only the REMOVAL side was not. The blast radius reached lines tidy never classified: `TidyCommand.RemoveDependencies` hands the filter EVERY line of the file | Zero C# delta (the `tidy` CLI surface is one dispatch arm, `Program.cs:52`); `+194/−20` over 3 `.nl` files. Estate `Passed: 7196, Failed: 0`; native cli-command-contracts `Passed: 84` (83 + 1). Mutation panel (revert the kernel, keep the tests): **5 predicted red, 5 measured red, 0 unpredicted**, the three negative controls green. Before/after `tidy` + `tidy --fix` sweep over 19 `project.yml` (examples/ + BootstrapServices): **0 report divergences, 0 rewrites** |
| RATCHET REMEDIATION of the two chip commits (2026-08-02) | `6658e8304` (nlc-check `NotImplementedException` on receiver-style generics), `c78ea1f22` (formatter safety-check failures) — amended mid-remediation to `c8b9964e1`; idiom precedent `1142885be`; head `head-v1:65015a9692586d08` → `head-v1:8265394c9ce3a302` | Both fixes STAY; both landed WITHOUT ratchet accounting, so the audit failed with **10 violations across five tracked files**. `tests/CheckCommandTests.cs` 721/618/112 → 674/573/101 (exactly at its 674-line ceiling); `tests/ColumnarDeclineDiagnosticsTests.cs` 245/218/32 → 212/184/27 (exactly at its 212-line AND 27-marker ceilings); three fingerprint-only repins (`ColumnarIlEmitter.cs`, `Formatter.cs`, `tests/FormatterTests.cs` 2,134 → 2,132 under the approved-shrink rule) | Paid with LOSSLESS comment compression plus SUBSUMPTION-PROVEN assertion consolidations only — no test, no assertion subject and no program fixture deleted. `Assert.False(result.Success)` was deliberately KEPT at all four sites because `MultiFileCompilationResult.Success` is an INDEPENDENT constructor-supplied bool, NOT derived from `Errors`, so `Assert.Single(NL103 errors)` does NOT subsume it — the tempting fifth consolidation was REJECTED on that proof. | audit 18/18 (all 10 OWN004/OWN005 cleared); manifest still EXACTLY 391 lines; `epochPathFingerprint`/`epochFactFingerprint` BIT-IDENTICAL; 381-row sweep 0 drifted rows; unit 3,194/3,194; contracts 2,046/2,046 |
| RATCHET + PARITY REMEDIATION of `170244a5f` (2026-07-29) | `170244a5f` "Fix infinite loop in ParseTestDeclaration table-case recovery"; head `head-v1:1be7f7cb4c07e417` → `head-v1:682bbdb2c76e50c8` in BOTH the manifest and the mirrored `OwnershipPolicy.ReviewedHeadFingerprint` constant | A CORRECT fix by a separate session that (a) exceeded the IMMUTABLE E0 epoch ceilings on both files and (b) skipped the N# parity mirror — audit failed with 6 violations (OWN004+OWN005 each) and broke the integration gate. Paid: `Parser.cs` 7,128/6,192 → 7,116/6,180 and `ParserErrorTests.cs` 1,944/1,609/568 → 1,923/1,588/563; `ColumnarParserRecovery.nl`'s `ParseTestDeclaration` table-case loops gained the same no-progress guards + 4 parity contracts | The owner's `ConsumeToken` does NOT advance on mismatch either, so the N# mirror REPRODUCED THE HANG FAITHFULLY — a parity mirror inherits the defect unless it carries the same guard. Zero-functional-change was proven by stripping every whole-line comment and blank from HEAD and from the compressed file and showing the remaining 5,872 code lines BYTE-IDENTICAL. | audit 18/18; contracts 1,442/1,442 (1,438 + 4); NET non-N# change −33 lines across two C# files; all new code is N#; no VS Code gate owed (no production/LSP wiring change) |
| 020 reconciliation (slice 43) | slice cut at `e929453e0`; reconciled over chip commits `2d2ddb39d`, `0a66db6ec`, `1e426e07d`, `65c02f471`, `fa6ed3214` | No C#→N# movement: a coordinator reconciliation onto a tip four concurrent chip commits had moved. `tests/TestSdkFeed.cs` losslessly compressed back under its epoch ceiling (326/287 → 324/284, markers unchanged at 3); `NSharpLang.Sdk.csproj` and `test-all-core.sh` repinned as reviewed drift | `LanguageServer.csproj`'s drift was a PHANTOM: the file carries a UTF-8 BOM, the audit reads utf-8-sig, and a plain-utf-8 reader hashes the BOM into a false drift. RULE: ratchet tooling must read utf-8-sig, and the manifest's header keys are colon-space formatted while rows are compact — REGEX the stored head, never string-match it. | contracts 2,897/2,897 (chip baseline 2,865 + slice 32); head `f66e4eda5ec3d44a` → `b283a83ef600d146`, mirrored; audit 18/18; manifest 391 lines, no BOM |
| CHIP FIX: false `NL001` on `off` reads (2026-09-01) | branch `stream/chip-nl001-off-reads` from `8cf40128a` | `LinterWalk.nl` gains an `OffStatement` arm, a `MatchExpression` arm and `VisitPattern`/`VisitPropertyPatterns`; `VisitSwitch` now walks each case's `Pattern`. `LinterWalk.tests.nl` gains 6 contracts. `Analyzer.cs` is UNTOUCHED — the linter is already wholly N#-owned (`Linter.nl` -> `LinterWalk` -> `LinterWalkState`), so no C# delta was needed or taken | THE CHIP'S PREMISE WAS WRONG AND THE DEFECT IS WIDER THAN FILED. `off` is NOT a switch form: `e929453e0`'s own message says "off is NOT switch's other half but an EVENT statement", and `OffStatement` (`Statements.nl:285`) carries ONE slot, `Handle: Expression`, for which `VisitStatement` simply had NO ARM. The SAME class of miss sits in the pattern family, MEASURED not assumed: `VisitSwitch` walked a case's STATEMENTS but not its `Pattern`, and `AstChildrenCore.AddMatchCaseValues` hands a match case its `Guard` and arm `Expression` but not its `Pattern` — and a `RelationalPattern`'s compared value is a PRIMARY expression, so `case > limit =>` is a read of `limit` that BOTH forms lost. ONE rule closes all three: every expression an operand slot carries is a read. | 3 false NL001s deleted, 0 added. Probes: `off sub`, `switch case > limit` and `match > limit` each go NL001 -> gone; controls `print(sub)` and `if value > limit` were and stay clean; a `dead` local beside an `off` is STILL NL001. Corpora row-for-row IDENTICAL before/after — BootstrapServices `check` 403 files, `lint` 45 rows (NL012 20 / NL011 17 / NL010 7 / NL002 1); examples 79 files, 0 rows; `tests/native` 0 rows |
| CHIP DECODE + FIX — "undefined type names silent at declaration sites" (2026-09-01) | filed by 020 slice 35 (`06fdb2fd4`), listed in §1 at `40e0cc20e`; closed on `stream/chip-undefined-type-names` off `8cf40128a` | THE FILED DEFECT IS WITHDRAWN. Re-measured on BOTH analyzer entry points, twenty-two declaration positions already reported `NL201` — nullable/non-nullable/array-element/generic-argument/static field, parameter (plain, `out`, `ref`, constructor, method), return type, local annotation, struct field, interface member, catch clause, union-case payload, type alias, property, `new`. Two SMALLER holes the wrong finding hid are FIXED in N#, zero C# lines touched: `AnalyzerTypeResolver`'s `ResolveTypeIfPresent`/`ResolveTypeReferences` — the base class, the interface and base-interface lists, and the `where` constraint types — were wired to the lenient `ResolveType` even though BOTH owners' doc comments already claimed they reported, and a LOCAL function never resolved its constraint types at all (`AnalyzerFunctionBodies` phase 2 now does; the cycle check stays top-level-only). The estate's "REAL GAP" paragraph is rewritten and a 40-block `undefined type names at declaration sites` family added — the first thing in either estate to pin this subject at all | **THE PROBE NAME WAS THE BUG, AND IT IS THE WHOLE FINDING.** All five of 020/35's probes spelled the undefined type `Missing`; `System.Reflection.Missing` is a REAL BCL type the simple-name external probe resolves with no import, so every probe measured a RESOLVING type and not one tested the claim (`Missing.Value` reads cleanly off it). The corroborating sentence collapses identically: `Variable 'x' is typed as 'Missing', but the value is 'int'` is an ORDINARY `NL202` against a real type, never a phantom naming — with a name that resolves nowhere the `NL201` arrives IN FRONT of it. Do not re-file. Second finding: A DOC COMMENT CLAIMING A DIAGNOSTIC IS NOT EVIDENCE ONE FIRES — both fixed holes were guarded by comments that already described the report they did not make. Third: the base-class fix MOVES a diagnostic from the emitter's late `could not be resolved` decline to a front-door `NL201` with name, caret and help line, which `tests/native/external-base-interface` had pinned on the emitter side | 40 new contract blocks (22 reporting positions / 18 silences incl. the artifact) + 2 existing contracts repinned onto the corrected behaviour; `tests/native/analyzer-clean-source` 928 → 968 cases; estate `dotnet test` **7,192/7,192** after a full `-p:NSharpExcludeTests=false --force-evaluate` restore; `dev.sh --since` selected the FULL unit suite and passed **596/596**; all 40 native projects **1,793/1,793**; `nlc check --json` on the worktree CLI after the fix: `BootstrapServices` 403 files / 243 rows / **ZERO NL201**, `examples/` 18 projects / 39 files / **ZERO rows**, `tests/native`+`templates`+`benchmarks` 46 projects / **ZERO NL201** — no new true or false positive on any real project; 2 `.nl` owners changed, 0 C# lines |
| CHIP DECODE + FIX: "parse failure after a bare member access" (2026-09-01) | filed by 021 slice 2, listed in §1 at `40e0cc20e`; closed on `stream/chip-parse-bare-member-access` off `50bebbd6b` | `ColumnarParserRecovery.IsCastExpression` and the `ColumnarParserKernels` cast arm (`ParsePrimaryExpressionNode`, kind 127) now BOTH require the cast operand to begin on the CLOSING PAREN'S OWN LINE. The recovery test is spelled INLINE because that class is at the per-class member ceiling (§2.1); the kernel gets one new free function, `ParserSourceHasLineBreakBetween`, which answers false when `st.Source` is empty so the six expression-only entry points that build a source-less `ParserState` keep their prior reading. 8 contracts into `ColumnarParserStatements.tests.nl`. ZERO C# lines | **THE CHIP'S TITLE NAMES THE SYMPTOM; THE TRIGGER IS THE CAST DISAMBIGUATION, AND THE MEMBER ACCESS IS INCIDENTAL.** N# has no statement terminator, and the C#-inherited `(Name)operand` rule read straight through the newline: `nlc query ast` on `print(x)` + `sum := 0` showed a `PrintStatement` whose value is a `CastExpression` with `targetType` `SimpleTypeReference "x"` on line 3 and `expression` `IdentifierExpression "sum"` at **line 4 column 5** — the next statement's first token, inside the previous statement's tree. So `print(x)`, `y := (x)` and `v := (c.Count)` all broke identically; the shape is any PARENTHESIZED expression that scans as a type name at end of line. The archive's two controls decode mechanically: a member CALL leaves the paren unclosed as a type (`ScanCurrentType() != RightParen`), and `print(sum)` puts a KEYWORD after the `)` which `IsCastOperandStart` refuses. A real argument list `g(a.B)` was NEVER affected — its `(` is a postfix call, not an expression-primary paren. **A BARE MEMBER ACCESS AS A STATEMENT WAS ALREADY CORRECT**: `c.Count` alone parses and reports `NL313 This expression statement has no effect`, which is the diagnostic the grammar owes; nothing about it needed changing. **THE ONE-LINE FORM THE ARCHIVE WROTE THE PROBE IN IS STILL A CAST AND THAT IS THE RULED ANSWER** — N# does allow several statements on one line (`x := 1  y := 2  print(x + y)` is clean), so on one line the grammar is genuinely ambiguous and the cast reading is the C#-parity answer; the canonical formatter puts ONE STATEMENT PER LINE, so no formatted program can reach it. **ADJACENT GAP, MEASURED NOT ASSUMED**: `ParseExpressionStatement`'s tuple-deconstruction scan crosses lines the same way (`a, b` then `c := 3` binds `c` as the `:=` token), but it can only fire on already-invalid source — a valid statement never starts `Identifier ,` unless it IS a deconstruction — so it is recorded, not fixed | `+17/−4` recovery, `+31/−1` kernels, `+125/−0` contracts; 0 C# lines, no ratchet repin owed (the manifest carries zero `.nl` rows). Estate `dotnet test` **7,230/7,230 Failed: 0** after a full `-p:NSharpExcludeTests=false --force-evaluate` restore, against a MEASURED `50bebbd6b` baseline of 7,222 — exactly the 8 new blocks, so no inherited block moved. `dev.sh --since` classified all three paths UNMAPPED and fail-safed to the FULL unit suite: **596/596, Failed: 0** (19 m 57 s), which is where the 2,021 rerouted C# parser assertions run. Probes: p1/p5/p6/p8 five errors (`NL001`+2×`NL301`+`NL101`+`NL313`) → **0**, and `nlc run` prints the right values; controls p2 (member CALL), p3 (declare first), p7 (real call), p9, p10 (`(int)x`) clean BEFORE and AFTER; p4's `NL313` unmoved. Non-vacuity measured against the baseline CLI on the contract sources themselves: `print(a.B)`+`g()` was ONE statement whose cast operand was the whole next-line call, now two. `nlc check --json` before/after with the two CLIs: **44 projects BYTE-IDENTICAL** — BootstrapServices 404 files / 243 rows row-for-row, examples+templates 48 files / 3 pre-existing `NL402` rows, `tests/native` 0 (check never sees `.tests.nl`). 38 native projects green incl. `parser-literal-facts` 22/22; the two reds (`analyzer-clean-source` 967/968, `ownership-audit` 17/18 `OWN008`) REPRODUCE on the pristine `50bebbd6b` tree with the baseline CLI and are inherited |

### Chip decode + fix — the systems policy accepts unresolved members (chip 6 of the 14 filed at §1)

| record | commit hash(es) | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| CHIP DECODE + FIX — "systems policy accepting unresolved members" (2026-09-01) | filed by 020 slice 41 (`7584d5334`) as the estate's own headline; closed on `stream/chip-systems-unresolved-members` off `50bebbd6b` | `SystemsCallPolicy.nl` gains **`MemberIsPositivelyRejected`** — the analyzer's own recorded UNKNOWN at the callee's position and NOTHING weaker — and **`MarkDeclaredCalleeDischarges`**, the door the RESOLVED half of the walk uses; both ledger-discharge members take a `SemanticModel?`. **`SystemsAnalyzer.cs` is NET ZERO LINES** (1,156 / 1,061 before and after): one two-line `CallSites.Add` reflowed to one line pays for the one routed discharge, and the other three edits are in place, so the ratchet is a FINGERPRINT-ONLY repin — `text-v1:fa452c617450b471` → `text-v1:e7ac66c49f2493b9`, head `58190ee65270a462` → `a903462163326da5` in BOTH keys, with the stored head reproduced exactly from the unmodified manifest first. Estate: the pinned block CONVERTED plus 3 new census blocks (resolved dispose, resolved return, `allow` waiver) and 4 new + 8 repinned `SystemsCallPolicy` contracts | **THE CHIP IS REAL AND IT INVERTS: the only `Dispose()` the resource rule accepted was one that DOES NOT EXIST.** Measured on the shipped CLI, outside the repo. `stream.Dispose()` on a project class with no members closed the ledger AND suppressed NSYS050 (`findings=0`) while `NL303: Member 'Dispose' not found` was reported; the SAME source with `func Dispose()` really declared reported `NSYS090 … is not disposed` and NOTHING else — a false negative on broken source and a false POSITIVE on correct, compiling source, from one rule, and the pool ledger has the identical pair (`pool.Return(buffer)` resolved → NSYS130; `Zqxwvut.Return(buffer)` unresolved → silent). **The mechanism is ORDER, not the table**: `WalkCall` records a resolved project call and RETURNS, so the discharge — which sits after that return — was reachable only on the UNRESOLVED path. **The answer is (b) and (a) together and it needed no new code**: refusing to classify restores the walk's own NSYS050 fall-through, so the systems policy reports the call in the sentence it already owns while NL303/NL301 keep reporting the member. **The rejection test is deliberately the narrowest one that works** — a recorded UNKNOWN only; a resolved member and a position with nothing recorded are both permissive — which is what keeps `File.OpenRead(path)` + `stream.Dispose()` discharging and keeps two machines classifying alike, the determinism the owner's own header demands | 9 out-of-repo probes, base CLI vs fixed CLI: `Dispose` absent `findings=0` → NSYS090+NSYS050; `Dispose` declared NSYS090 → **clean, exit 0**; `.Return` resolved NSYS130 → **clean**; `Zqxwvut.Return` silent → NSYS130; and 5 controls unmoved (`Zqxwvut()` member, undisposed, unreturned, BCL `File.OpenRead` dispose + its undisposed twin). Waiver proved narrow: `unknownExternalCalls: allow` drops the restored NSYS050 and keeps the NSYS090. Corpora row-for-row on the SAME tree, base CLI vs fixed CLI: BootstrapServices `check --json` 404 files / **243 rows, 0 diff**; `examples/` 15 projects **0 diff**; **all 21 `docs/design/systems-samples/proofs` systems reports byte-identical** (33/34/35 are the ones that dispose and return for real). Estate `dotnet test` after a full `-p:NSharpExcludeTests=false --force-evaluate` restore: **7,226 / 7,226**, the 4 new contracts confirmed by name; native `systems-analysis-census` **66/66** (63 + 3), `systems-gauntlet-facts` **13/13**, `systems-proof-corpus` **44/44**, `ownership-audit` **18/18** |
| CHIP DECODE + FIX — "NL309 coverage" (2026-09-02) | filed by 020 slice 33 (`17f093780`), listed in §1 at `40e0cc20e`; closed on `stream/chip-nl309-coverage` off `50bebbd6b` | **THE FILED ARM WAS NEVER BROKEN.** `new Counter { value: 2 }` over a `readonly` field reports `NL309` and always did — the mutation that broke 0+0 tests measured an ESTATE gap, not a dead owner, and four contracts (class, INHERITED field, struct, record) now pin that arm's sentence for the first time in either suite. Probing the rest of the surface NL309 is specified for found THREE real holes, all fixed in N# with **zero C# lines touched**: (1) the bare-name channel read `ambient.CurrentClass`, a slot typed `ClassDeclaration`, so a STRUCT or a RECORD writing its own `readonly` field was silent for all three reports — `AnalyzerAmbientContext` gains a `CurrentTypeMembers` slot that `AnalyzerTypeDeclarations` moves for every type form alongside the NAME it already moved; (2) `InConstructor` was a sticky bool that NESTED BODIES inherited, so a local function or a block lambda inside a constructor got the constructor's exemption — `EnterNestedBody` now clears it and `ExitNestedBody` restores it, the frame going from eight values to nine; (3) widening (1) would have spread a PRE-EXISTING class-only FALSE POSITIVE — a local or parameter shadowing the field was accused of the write the LOCAL received — so the bare-name channel now asks `AnalyzerScopeStack.BindsToLocalOrParameter` first (`this.`-qualified writes are never asked; `value` is deliberately a shadow here, unlike `IsValueBinding`) | **A MUTATION NON-MOVER NAMES A SUITE, NOT AN OWNER.** Slice 33 read "mutating the object-initializer arm breaks nothing" as a live-but-unpinned owner and filed it as coverage; it was right about the estate and the chip title pointed at the one arm that WORKED. The reproduce-first pass is what turned a test-coverage chip into three product fixes. **ROSLYN IS THE ARBITER AND IT WAS CONSULTED BEFORE A LINE MOVED**: a four-case `csc` oracle outside the repo returns `CS0191` for a lambda in a ctor, an anonymous delegate in a ctor, `X = n` in a struct method and `this.X = n` in a struct method — all four of which N# accepted, two of them (`record` bare and `this.`) compiling **completely clean, `ok: true`, zero rows**. **A SILENCE BESIDE A DECLINE IS STILL A SILENCE, AND MUST BE WALK-PROVEN**: three probes reported only `NL103` (a columnar decline), which could have meant "analysis never ran" — appending a deliberate `NL202` to each body proved the walk reached the write and chose not to report it. **ONE SHAPE IS PINNED AS MEASURED, NOT FIXED**: an EXPRESSION-bodied lambda inside a constructor stays silent while the identical lambda in a method reports. It is the only nested body the driver does not bracket with `EnterNestedBody` (`DriveLambda` brackets step kind 5, the BLOCK body, and hands an expression body straight to the expression walk), so closing it needs `AnalyzerLambdaAnalysis` to hold the ambient context — one argument added at `Analyzer.cs::CreateLambdaAnalysis`, which is C# GROWTH plus a two-key ratchet repin. Reported, not taken. | 4 `.nl` owners + 3 `.tests.nl` + 1 native contract file; **0 C# lines**, so no ratchet repin is owed. Estate `dotnet test` **7,231 / 7,231, Failed: 0** after a full `-p:NSharpExcludeTests=false --force-evaluate` restore (baseline 7,222 + 9 new blocks: 3 ambient, 4 scope-stack, 2 write-targets). `tests/native/analyzer-clean-source` 968 → **991 blocks** (+23: 15 positives, 7 negatives, 1 measured-not-endorsed), 990 pass; the 1 failure is PRE-EXISTING and proven so — the BASELINE tests file against the FIXED binaries reads 967/968 with the same single failure, a stale rich-route `NL202` sentence pinned by the undefined-type-names chip before the four-arg chip merged. Probe battery 34 projects outside the repo: **8 shapes flip silent → `NL309`** (struct bare / `this.` / `++` / static, record bare / `this.`, lambda-in-ctor, local-function-in-ctor), **13 already-reporting shapes byte-identical**, **7 negatives silent** (2 of them previously FALSE POSITIVES). `nlc check --json` before/after with baseline-built vs fixed CLIs, row-for-row: `BootstrapServices` **404 files / 243 rows IDENTICAL** (NL202 85, NL402 65, NL905 26, NL012 20, NL011 17, NL301 16, NL010 7, NL303 3, NL412 3, NL002 1; ZERO NL309 either side), `examples/` **18 projects / 41 files / 0 rows IDENTICAL** — no new true or false positive on any real project |
| CHIP DECODE + FIX — "locale-sensitive estate blocks" (2026-09-02) | filed by 021 slice 6 (`80a6e3027`), listed in §1 at `40e0cc20e`; closed on `stream/chip-locale-estate-blocks` off `50bebbd6b` | THE FILED THREE WERE THE VISIBLE HALF OF SEVEN, AND FOUR OF THE SEVEN DEFECTS ARE PRODUCT, NOT CONTRACT. Contract side: six estate boxed-value renderers (`ColumnarCodePlanConversions`, `ColumnarCodePlanExecutor` ×2, `ColumnarBoundIdentifierPlanner`, `ColumnarAddressableDirectCall`, `ColumnarDirectCallConstructedConversions`) now render through `Convert.ToString(x, CultureInfo.InvariantCulture)`, and NINE expected-side renders that read the culture too — `ColumnarScalarLiteralPlanner`'s decimal helper (signature `expected: decimal` → `expectedText: string`, 7 call sites), `ColumnarPrimitiveBinaryPlanner` ×6, `ColumnarBoundIdentifierPlanner` ×2 — are pinned as MEASURED invariant text. Product side, all in N#: `LinterConfig.TryParseSeverity`/`IsDisabledSeverity`/`NormalizeRuleCode`, `ErrorSuggestions.IsPossibleTypo`/`FindSimilarType` (5 folds) and `ErrorSuggestionHelpers.ScoreSimilarity` (2 folds) fold invariantly; `ProgramCommandKernels.GetUnknownCommandMessage` TAKES OVER the fold `Program.cs` used to do with `args[0].ToLower()`. One emitter line: `ColumnarIlEmitter.TestDescriptionToMethodName`'s `char.ToUpper` → `char.ToUpperInvariant`. +4 contract blocks and +6 rows; two-key ratchet repin | **A CONTRACT THAT RENDERS BOTH SIDES CANNOT FAIL ON A RENDERING BUG, AND THAT IS WHY THE FILED COUNT WAS THREE.** Fixing the three named blocks turned FOUR previously-green blocks red under de-DE: each asserted `RunPlan(x) == (2.5).ToString()`, so both halves moved with the culture and cancelled. The de-DE failing set is therefore 3 VISIBLE + 4 MASKED, and only an invariant actual side exposes the masked four. **SECOND, THE CHIP'S TITLE UNDERSTATES IT: THE LOCALE REACHED THE PRODUCT.** A Turkish culture was never run before and it found what de-DE could not — `LinterConfig` case-folded `.editorconfig` severity keywords with the CURRENT culture, so `SILENT` folded to a dotless-i word, matched no disable keyword, and A RULE THE USER DISABLED STAYED ON; and `ColumnarIlEmitter` PascalCased emitted test-method names with `char.ToUpper`, so the compiler wrote a DOTTED capital I into CLR method names and `nlc test --json` reported different names on a Turkish machine. **THIRD, THE COMPILER-AS-GUARANTEE CLAIM (021/6) HOLDS ONLY WHERE `CultureInfo` IS SPELLED.** `CultureInfo.CurrentCulture` is still unbindable, but a bare `.ToLower()`/`.ToUpper()`/`.ToString()` needs no `CultureInfo` at all and compiles everywhere — the wall stops the explicit bug and not the implicit one | estate 7,222 → **7,225**, and **7,225/7,225 under en-US AND de-DE AND tr-TR** (before: en-US 7,222/0, de-DE 3 failed, tr-TR 4 failed; after the actual-side fix alone, de-DE and tr-TR each showed the 4 masked blocks). Native: 46 projects, `cli-command-contracts` 84 → **85**, **identical in all three cultures**, and the tr-TR method names came back ASCII (`ItIsAn`, previously `İtİsAn`) — the emitter fix proved by the run itself. Ratchet: 2 fingerprint-only rows (`Program.cs` HOLDS 786/682, `ColumnarIlEmitter.cs` HOLDS 20,784/19,768 — zero C# growth), two-key head `head-v1:58190ee65270a462` → **`head-v1:9994cd7babcc411d`**, replica validated PRISTINE-FIRST by reproducing the old head over all 381 rows, manifest 391 lines / 3 changed lines / no BOM, epoch triple untouched, audit **18/18** and non-vacuous (one-key flip → 17/1). `nlc check --json` 404 files / 243 rows **row-for-row IDENTICAL** before and after. INHERITED reds at `50bebbd6b`, unchanged by this slice: `analyzer-clean-source` 967/968 (a stale `Type mismatch` pin the four-arg-`Analyze` chip superseded) and `nlc format --check` on `NativeImportSignatureFacts.nl` + `ErrorMessageBuilder.nl` |
| CHIP DECODE + FIX — playground vs `nlc run` divergences (2026-09-02) | filed by 021 slice 11 (`26c88d266`), listed in §1 at `40e0cc20e`; closed on `stream/chip-playground-run-divergence` off `50bebbd6b` | **Five of the seven measured divergences are playground defects and all five are fixed in the N# owner.** `PlaygroundRunFacts.nl` (+62/−35): `DivisionByZeroMessage` becomes the CLR's own `Attempted to divide by zero.`; NEW `DivisionFaults(useIntegerDivision, divisor)` so ONLY integer division by zero faults; `NumericEqualityTolerance` DELETED and `NumbersEqual` is now `left == right`; `ObjectDisplayText`/`UnionDisplayText` are re-signatured onto NEW `QualifiedTypeDisplayText` + `NestedTypeSeparator` and now answer the CLR type name, with `DisplayFieldSeparator` and `ObjectFieldDisplayText` DELETED alongside the structural shape they served. `PlaygroundRunner.cs` is **939 → 939 lines, zero ratchet growth**, and every edit is mechanical routing: `Divide` computes the integer-division flag first, the constructor walks units so each type keeps its DECLARING FILE's namespace, `RuntimeObject`/`RuntimeUnion` carry it, and `JoinFields` dies with the shape it built. 9 new blocks in `tests/native/playground-tooling-surfaces`, 2 estate contracts converted onto the corrected behaviour + 1 added | **THE PLAYGROUND IS NOT WRONG ON ALL SEVEN, AND WHICH SIDE IS RIGHT HAD TO BE MEASURED ONE AT A TIME.** On `"n=" + 1` the PLAYGROUND IS RIGHT and the compiler has the gap: `nlc check` answers `NL103 … Declined at emit.print.expression`, an EMIT decline, and the analyzer reports NOTHING — which is exactly why the playground, which runs the analyzer and not the emitter, executes it. Four spellings decline (`string+int`, `int+string`, `string+double`, `string+bool`) and two emit (`"a"+"b"`, `$"n={n}"`), because `ColumnarPrimitiveBinaryPlanner` plans `+` as `String.Concat` only when the UNIFIED operand type already IS `string`. That is a columnar-emit coverage slice, not a playground fix, and copying a decline into the runner would have created the second spelling this campaign exists to remove. Second finding: **THE INFINITY SYMBOL WAS NEARLY A SIXTH FIX AND IS NOT ONE.** After the double-division fix the playground printed `Infinity` where `nlc run` printed `∞`; running `nlc run` ITSELF under `DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1` printed `Infinity`, byte-identical — the delta is the runner's DELIBERATE invariant-culture policy (documented at `NumberFormatSpecifier`, so a `de-DE` browser still sees `0.5`), not a divergence. Third: **THE UNCAUGHT-THROW FRAME CANNOT BE CLOSED AND IS PINNED AS A RESIDUE** — `nlc run` aborts with `Unhandled exception.`, a stack trace and exit 134 for EVERY uncaught throw (measured on `throw new Exception("boom")` too), and a browser tab has no process to abort and no stack to walk; only the SENTENCE was matched. Fourth, the one operative rule: **ROUTE, DON'T RESTATE** — the namespace precedence (`package` beats `namespace`) is NOT respelled in the playground, the runner calls the compiler's own `AnalyzerDeclarationFileFacts.GetUnitNamespace` | estate `dotnet test` **7,223/7,223** after a full `-p:NSharpExcludeTests=false --force-evaluate` restore, against a baseline measured at `50bebbd6b` of **7,222** (+1 = the new `DivisionFaults` block); `tests/native/playground-tooling-surfaces` **19 → 28**, `playground-diagnostic-spans` **116/116** unchanged; `nlc check --json` on `BootstrapServices` before/after — **404 checkedFiles / 243 rows, ROW-FOR-ROW IDENTICAL** (NL202 85 / NL402 65 / NL905 26 / NL012 20 / NL011 17 / NL301 16 / NL010 7 / NL303 3 / NL412 3 / NL002 1); all **10 shipped playground examples byte-identical** before/after, including the two that fail for the two sibling chips' reasons; 6 probes re-measured on BOTH sides against the worktree build — 5 moved onto `nlc run`'s answer, 1 deliberately unmoved; `PlaygroundRunner.cs` 939 → 939 lines |

### Chip decode — playground vs `nlc run`: the seven divergences, verdict by verdict

Every row re-measured at `50bebbd6b` against the worktree-built `NSharpLang.Playground.dll` and the
worktree-built `Cli.dll` in a real `project.yml` project. **All seven reproduced**; none was withdrawn.

| # | probe | playground BEFORE | `nlc run` | root cause | verdict |
|---|---|---|---|---|---|
| 1 | `6 / 0` (int) | exit 1, `division by zero` | exit 134, `System.DivideByZeroException: Attempted to divide by zero.` | `DivisionByZeroMessage` invented its own wording for a CLR-defined condition | **PLAYGROUND WRONG — FIXED** (sentence now identical; the abort frame is a named residue) |
| 2 | `6.0 / 0.0` | exit 1, `division by zero` | exit 0, `∞` | `Divide` faulted on ANY zero divisor, ignoring that only INTEGER division by zero is undefined | **PLAYGROUND WRONG — FIXED** (the only divergence that broke a program the compiler runs) |
| 3 | `0.1 + 0.2 == 0.3` | `True` | `False` | a 1e-7 tolerance inside `NumbersEqual` | **PLAYGROUND WRONG — FIXED** (equality is now exact) |
| 4 | `print` a record | `Point { X: 1, Y: 2 }` | `P.Point` | `ObjectDisplayText` invented a structural shape no N# program can produce | **PLAYGROUND WRONG — FIXED** (renders the CLR type name) |
| 5 | `print` a union value | `Shape.Circle(Radius: 3)` | `P.Shape+Circle` | `UnionDisplayText`, same cause; a union case is a NESTED type | **PLAYGROUND WRONG — FIXED** |
| 6 | `"n=" + 1` | prints `n=1` | `NL103`, declines at `emit.print.expression` | `ColumnarPrimitiveBinaryPlanner` plans `+` as `String.Concat` only when the unified operand type IS `string`; the ANALYZER accepts the program | **PLAYGROUND RIGHT — COMPILER GAP; REMAINDER** (a columnar-emit slice, not a playground fix) |
| 7 | union match, shorthand `{ Radius }` | `PG208` | `circle 3` | — | **NOT TOUCHED** — owned by the sibling `playground union shorthand` chip |

- **The record-`ToString` question is the live language fork behind rows 4 and 5, and it is named, not
  taken.** C# synthesises a structural `ToString()` for a `record`; N# does not, so `nlc run` prints
  `Object.ToString()`. The playground now matches the language AS IT IS. If N# later synthesises one,
  these two rules move with it — they are already defined in terms of the CLR type name rather than a
  bespoke shape, so there is one place to change.
- **Do not re-derive the namespace in the playground.** `package` beating `namespace` has exactly one
  spelling, `AnalyzerDeclarationFileFacts.GetUnitNamespace`, and the runner calls it. Measured on four
  headers: `namespace P` → `P.Point`, `package Tutorial` → `Tutorial.Point`, `namespace A.B` →
  `A.B.Point`, no header at all → the bare `Point`.
| CHIP FIX: playground union shorthand (021 slice 11's shipped-example defect, pinned-as-measured) | branch `stream/chip-playground-union-shorthand` off `50bebbd6b` | NEW `AnalyzerPropertyPatternBinding.BoundName(property)` — the ONE answer to "what name does this property pattern bind" — and its three consumers routed to it: `NextStep` (object patterns), `AnalyzerPatternAnalysis.AdvanceUnionProperties` (union arms) and `PlaygroundRunner.PatternMatches`. The C# host is line-neutral (`3/3`, 939 lines / 817 non-blank UNCHANGED) and purely mechanical — its own arm is replaced by a call to the compiler's owner. 4 estate contracts + 5 native contracts (`playground-tooling-surfaces` 19 → 24 blocks); ratchet repinned on ONE row, fingerprint only | **THE PLAYGROUND WAS THE THIRD SPELLING OF ONE RULE AND THE ONLY WRONG ONE.** `BindingName ?? Name` was already spelled twice in the analyzer; the runner spelled it `BindingName != null` — and NO parser production sets `BindingName` (`ParsePropertyPatterns` passes null for the nested form AND the implicit `{ value }` form alike), so the runner's binding arm was DEAD CODE: `Found { name, score }` bound nothing while `Found { name: n, score: s }` bound correctly. The columnar emitter never had the bug because it has no `BindingName` concept at all — `EmitUnionCasePropertyPattern` binds `propertyName` directly. Second finding: the ARM ORDER differed too (the runner tested the binding name FIRST, both compiler owners test the nested pattern first); unobservable while `BindingName` is always null, aligned anyway. Third: **the defect was ONE-SIDED** — `RunProject` runs the analyzer before it executes anything, so a genuinely invalid union spelling already produced the compiler's own `NL503` at the compiler's own span on both paths; the playground only ever refused programs the compiler ACCEPTS, never the reverse | Repro at `50bebbd6b`: playground `PG208@1:1+1` "could not resolve 'name'", exit 2, stdout `""` vs `nlc run` exit 0 `Ada: 99\nMissing player #404\n`; after, identical on both. **8 of 10 shipped examples declare an `ExpectedOutput` and 8/8 now produce it** (04 was the only miss). Mutation panel (revert the one C# routing line, rebuild the playground only): tooling-surfaces 24/24 → **21/3**, **3 predicted red / 3 measured red / 0 unpredicted**, the 2 negative-control blocks green, `playground-diagnostic-spans` unmoved at 116/116, the corpus sweep flipping **exactly one row** (`04-unions-patterns` → `PG208`); control B restores 24/24 and a corpus byte-identical to control A. Estate `dotnet test` **7,226/7,226** (baseline 7,222 + 4). Native: tooling-surfaces **24/24**, diagnostic-spans **116/116**, ownership-audit **18/18**. `nlc check --json` before/after over 50 projects — **441 checked files / 246 rows / 0 differing rows**, identical exit census (BootstrapServices 404 files / 243 rows both sides) |

### Product-defect chip DECODED AND FIXED: the four-argument `Analyze` degrades diagnostics

| record | commit | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| chip `four-arg Analyze degraded diagnostics` | `stream/chip-analyze-four-arg`, cut at `8cf40128a` | `ErrorMessageBuilder.TypeMismatch` gains a `message` parameter; its SIX callers (`AnalyzerVariableDeclaration`, `AnalyzerConstruction`, `AnalyzerAssignment`, `AnalyzerTypeDeclarations`, `AnalyzerAccessorBodies`, `AnalyzerBooleanConditions`) hoist their sentence above the rich/plain branch. Estate repinned to the CORRECT shape, not the measured one | **The degradation was never in `Analyze` — it was in the BUILDER.** The four-arg route is the RICHER walk everywhere except the headline: it alone reaches `ReportBuilt(ErrorMessageBuilder.TypeMismatch(...))`, and that builder wrote its own `Message` because the two disagreeing NAMES are not among its arguments. So the only route that ships traded its sentence for a snippet. Fixed by passing the sentence, not by touching either entry point | 1 owner + 6 call sites; 60 estate rows repinned (56 `analyzer-clean-source`, 2 `analyzer-semantic-model`, 6 playground rows, 2 in-project) + 5 new contracts; 3 C# LSP assertions moved with the product; 9/9 probe NL202s now name what disagrees with what |

- **The two entry points are NOT the defect and must not be "unified".** `Analyze(unit)` delegates to
  `Analyze(unit, null, null, null)`; the whole difference is that the four-arg form feeds
  `_diagnostics.BeginAnalysis(path, source)`. Anchors, `SourceSnippet` and `ContextualHint` are all
  BETTER on the four-arg route and stay that way — the plain route is handed no text and cannot
  measure a token, which is why its anchor length is 1. Only the MESSAGE was a regression.
- **`Analyzer.cs` needed no change.** Both entry points are mechanical; the policy lives in the six N#
  owners. Zero lines of C# compiler code moved.
- **The generic `Suggestion` staying null on the rich route is NOT part of the defect.** `Report` fills
  `Ensure types are compatible or add explicit cast` from the CODE; `ReportBuilt` carries a specific
  `ContextualHint` instead. That substitution is a trade UP and is deliberately left alone.
- **Two of the four codes stay asymmetric ON PURPOSE.** `AnalyzerTypeDeclarations` and
  `AnalyzerAccessorBodies` report `InvalidSyntax` without source and `TypeMismatch` with it. That
  asymmetry is a separately recorded decision; only the sentence was unified.
- **The estate held the answer already.** Every rich row's corrected message was DERIVABLE from the
  plain row in the same block, because both routes now compute one string — 56 of 60 rows were repinned
  mechanically. The 2 rows GUESSED instead of derived were WRONG (`'T'` where the analyzer substitutes
  `'int'`) and were caught by running the fixture through the built CLI. Derive, never guess.
- **The ratchet moved because a C# TEST asserted the defect.** `tests/LanguageServerDiagnosticsTests.cs`
  pinned `Message == "Type mismatch"` at three LSP sites; metrics are unchanged (3182/2542/520) and only
  the fingerprint moved, `text-v1:7a4653509d2cea75` → `text-v1:d8abab82baac7f8a`, reviewed head
  `head-v1:9717a7390756f51c` → `head-v1:58190ee65270a462` in BOTH keys.

Corrections and standing verdicts, one line each:
- 2026-09-01 native-comparison: the dev Debug `NSharpLang.Runtime.dll` carries `DisableOptimizations` (SIMD helpers at minopts, 3–4× understated) so the runner installs the Release runtime; the `NSHARP_VECTORIZE_REDUCTIONS` opt-out has been dead since `1cef0d16e` and is pinned as such.
- 2026-09-01 compile-time: the first isolated gate went red because the bench's gate block printed one line ahead of its JSON envelope (Step 3a's `json.load` refused it — fixed, the block is silent on success) and because of the nuget IPv6 stall; measurement waited 2 h 23 min for other sessions' builds to stop — idle medians need every session holding.
- **The owner that walks reads for NL001** is `LinterWalk`
  (`src/NSharpLang.Compiler.BootstrapServices/LinterWalk.nl`): a read lands in
  `LinterWalkState.MarkVariableUsed` and NL001 is reported by `LinterWalkState.CheckUnusedVariables` when a
  scope pops. There is no C# read-walk left to change — the chip is a pure N# fix.
- **The canonical repro is the shape the feature documents**, not a synthetic one:
  `sub := on AppDomain.CurrentDomain.ProcessExit (sender, args) => { … }` followed by `off sub` reported
  `NL001 Variable 'sub' is declared but never read`, and NL001 is an ERROR, so `nlc build` refused the file.
- **A pattern's BINDINGS are deliberately NOT credited as reads.** `LinterWalkState`'s used-name set is
  file-wide, so crediting `case bound =>` would silence a genuine NL001 against an unrelated local named
  `bound`. A contract pins that, and it is why only expression slots are walked.
- **Adjacent gaps measured and left as separate chips.** `VisitStatement`'s "a shape with no arm is walked no
  further" is FAIL-OPEN where the expression walk's `AstChildrenCore.Of` THROWS: `AllocBlockStatement`,
  `AllowStatement` and `UnsafeBlockStatement` each carry a `BlockStatement` body and still have no arm. And a
  `TypePattern`'s `TypeReference` is still untracked, so an import used only by a type pattern is a false
  NL010 — the same probe shows a false NL010 on `import System` for an `on` target.

- **The tidy bare-prefix REPRODUCTION, so nobody rediscovers it.** A project whose `dependencies:` names an
  unused `Serilog.Sinks` and whose `testDependencies:` names `Serilog.SinksExtra` and
  `Serilog.Sinks.Console`: the table reports ONE possibly-unused dependency, the command prints
  `Removed 1 possibly-unused dependency.`, and the file loses THREE lines — the message and the damage
  disagree, which is what makes the end-to-end row able to fail at all. A repro CANNOT be built inside a
  single `dependencies:` list: the classifier keys on the FIRST SEGMENT only, so a package with a doomed
  name as a bare prefix always shares that name's first segment and therefore its status. The collateral
  only reaches lines tidy never classified (`testDependencies:`, `exclude:`).
- **A SECOND tidy finding is pinned as measured and deliberately NOT fixed:** the removal filter is not
  scoped to a dependency section — it is handed every line of `project.yml` and tests only for `- ` after
  the indent — so a `testDependencies:` entry naming EXACTLY a doomed package still goes. The whole-name
  rule bounds the blast radius to an exact match; section scoping is a separate product decision.
- **A THIRD tidy finding, measured while probing the fix and NOT fixed — `nlc tidy --fix` CORRUPTS the
  mapping form of a dependency.** A dependency written as `  - nuget: X` / `    version: 1.2.3` loses only
  the `- nuget:` line, because the filter's structural test is `- ` after the indent; the `version:` line
  survives as a stray mapping directly under `dependencies:`. Measured end to end: a two-dependency
  `project.yml` came back with `dependencies:` followed by a bare `    version: 1.0.0`. It predates this
  fix (the old and new matchers both remove exactly that one line) and is orthogonal to the prefix rule —
  fixing it means DELETING MORE, which is a separate product decision and a separate chip.

- **The Min/Max correction (`86f4c251b`).** Sub-slice 5's Min/Max deletion was PARTIALLY WRONG: "provably
  dead" held only for plannable receivers, while `Select(v => …).Min()/.Max()` whole-subtree-exits to the
  legacy residual where the deleted emit + preflight arms were load-bearing. The arms are RESTORED as
  fenced load-bearing residuals, and the standing rule is that **every byte-exact corpus sweep MUST include
  the `tests/native/*` projects** — the 59-assembly example/fixture sweep alone missed it and
  `tests/native/lambda-placement` failed to emit at the checkpoint gate. It was a compounding process
  failure: sub-slice 6's refutation of the identical premise for `ToArray`/`ToList`/`Contains` was applied
  RETROACTIVELY to slice 5 and nobody re-checked.
- **The `d2257f33c` refutation is GROUND TRUTH and must NOT be re-litigated.** `ToArray`/`ToList`/`Contains`
  has NO deletion-ready subset before lambda Stages 3–4: (1) the EMIT arms are load-bearing for lambda
  chains routed via the contextual-lambda decline (disabling ToArray makes WeatherDemo fail to build);
  (2) the PREFLIGHT arms are load-bearing for lambda return-type inference, and **only the byte-exact
  corpus IL diff catches the `List<IssueResponse>` → `object` regression — builds and the full unit suite
  do not**; (3) receiver widening is not admission-safe until user-source-extension precedence is modeled,
  because BCL `First`/`Last` shadow user extensions. The contracts baseline for that family is 740 (747
  with Stage 1), NOT 741 — the `ColumnarExtensionMethodResolver` widening test was reverted with the
  refuted slice even though the widening logic was proven correct in isolation.
- **The case-12 prune verdicts (`6e94ca88c`).** Four provably-dead case-12 residual sub-arms were deleted
  (bitwise and/or/xor, record-struct structural equality, the `null == null` fold, and the multi-term
  string-concat CHAIN), `ColumnarIlEmitter.cs` 21,534 → 21,438, with no N# owner added — the planners
  already own the plannable surface. Candidate (a), preflight static-call typing, was assumed dead and
  PROVEN LOAD-BEARING (it types the user's own enclosing-type statics, not catalog facts); candidate (b)
  kept three sibling arms (ternary, ref-identity equality, string+char) because a partial 166-arm
  instrumentation run called `stringcharconcat` dead and only the COMPLETE 228-arm self-emit caught it
  firing late — the slice-5 escape signature. Rerouting a load-bearing arm to a new planner is the
  forbidden add-a-planner-for-a-relocation anti-pattern.
- **Header entries never written** (record-keeping only; every slice's full record exists in its arc):
  020 slice 2 (COMMITTED `493a82eab`), 019 slice 21 (COMMITTED `e6aaf57cd`), 019 slice 16, 017 slice 34 and
  015-A5.
- **R1 is a deliberate difference, recorded and not changed** (`87afbcb39`): C#
  `t is GenericTypeParameterBuilder` admits only builder-backed parameters while N#
  `get_IsGenericParameter()` admits every generic parameter; the emitter only asks about types it resolved
  itself, R1 is invisible to all 90 corpus assemblies, and it is now pinned by a contract naming it as the
  deliberate difference it is.
- **The 021/12 `mechanical`-FAILS verdict is RIGHT in its verdict and WRONG in one of its four quoted
  exhibits** (`6fcb41f64`): `'base has only parameterized constructors'` at `ColumnarIlEmitter.cs:1124` is
  a `?? throw new InvalidOperationException(...)` inside `EmitCtorBaseChain` — an internal invariant that
  never reaches a user as NL103, the same class 021/12 itself accepted as mechanical elsewhere. The verdict
  (133 genuine declines) survives; the exhibit is corrected, and the decode also names a THIRD sentence
  class the closing record never had: 4 `OpCodes.Ldstr` literals baked into the USER's own IL, which retire
  with the lowering that emits them, not with an emitter-policy migration.

### Chip decode — the `LibraryImport` span-marshalling crash (chip 6 of the 15 filed at §1)

| record | commit hash(es) | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| CHIP FIX of the `LibraryImport` span crash (pinned as measured at 020/40) | branch `stream/chip-libraryimport-span` off `8cf40128a` | **The chip's wording is CORRECTED BY MEASUREMENT: the compiler does not crash.** It accepts in SILENCE — `nlc check --json` answers `ok: true` with zero rows and `nlc build` succeeds — and the EMITTED PROGRAM aborts. New N# owner `NativeImportSignatureFacts.nl` plus `AnalyzerAttributeValidator.ValidateNativeImportSignature` refuse a generic or a tuple in a `[LibraryImport]`/`DllImport` signature with `NL405`, naming the parameter and the repair; `27-c-library-cli` is respelled `byte[]`; **zero C# lines changed** | **Working span marshalling is not reachable without GROWING C#**: it needs a synthesized pointer-taking stub plus a pinning managed forwarder — new IL emission in `ColumnarIlEmitter.cs` (the retiring host) and new plan-row kinds in its executor. The docs never promised it: `website/docs/systems.md` scopes interop to "native interop via `LibraryImport`" with `fixed` and function pointers explicitly out. So the precise diagnostic is the in-scope answer, and it is now documented rather than merely enforced. `.ptr` inside a `[trusted]` block is NOT a substitute — it does not pin | throwaway repro OUTSIDE the repo through the worktree CLI: the span shape → exit 134, `MarshalDirectiveException: Cannot marshal 'parameter #1': Non-blittable generic types cannot be marshaled.` at `Repro.SpanImport.NativeHash.Hash64`; the byte-identical `byte[]` shape → exit 134 `DllNotFoundException` naming `fast_hash` from the same method, so the ARRAY marshals and only the library is absent |

- **The owner that throws is the CLR, not the compiler.** `ColumnarIlEmitter.cs:4457–4482` defines the stub
  with `DefinePInvokeMethod` and never asks whether the parameter types are marshalable; the first CALL is
  where the answer arrives. Every future question of this family — "can the runtime accept this shape?" —
  belongs in the analyzer, which can name the parameter, not in the emitter, which cannot.
- **A generic is refused for BEING generic.** `Span<byte>` and `Span<int>` fail identically, so a rule
  phrased around BLITTABILITY would be wrong; a tuple is the same refusal in other syntax (`ValueTuple<…>`
  in metadata). Nullability is deliberately not judged: the written type reference cannot tell `int?`
  (`Nullable<int>`, refused by the runtime) from `string?` (`string`, fine), and a guess would refuse
  marshalable code.
- **The `27` run block got STRONGER, not weaker.** It now pins `DllNotFoundException` raised from
  `NativeHash.Hash64` — only a GENUINE interop stub reaches `dlopen`, which is exactly what the deleted
  `AssertNativeImportHasNoManagedBody` was trying to say and what the marshaller failure never proved. A
  refused shape cannot also be a shipped sample, so the negative is a written-out probe project checked by
  the real CLI, beside a byte-identical positive that differs only in the parameter's spelling.

### Chip fix: the dead `match` wildcard arm and the missing override-virtual check

| record | commit hash(es) | what moved | durable finding | headline numbers |
|---|---|---|---|---|
| CHIP FIX of 020/34's two filed follow-ups (2026-09-01) | pinned at `714aa6d9c` (020 slice 34: M7 `0/755` + `0/6316`, M7b `4/755` + `1/6316`, and the override finding's two silent probes); fixed on `stream/chip-match-wildcard-override` from `8cf40128a` | BOTH halves fixed in N#, ZERO C# lines touched, so no ratchet repin is owed. (a) The dead `_` arm is DELETED — and the identical dead arm in `CheckEnum` was found beside the filed one in `CheckUnion`, so TWO went. (b) `override` is now checked: `AnalyzerTypeDeclarations.ValidateOverrideTargets` runs in the type-header phase and reports `NL311` when an `override` member has no base member of that name, or one that is not `virtual`/`abstract`/non-`sealed` `override`. `DeclaredMemberInfo` gained `DeclaredModifiers` (the whole modifier word, default `0`, so no call site moved) because the source member model could not answer "is this virtual" at all | **DELETE, not make-reachable, and measurement decides it**: `_` carries no dot, so the undotted branch that treats `other =>` as a catch-all already answered for it — M7's true 0/0 is the proof the arm decided nothing, and M7b's 4/1 is the proof the surviving branch decides everything. `NL311 InvalidModifier` was the right code and was ALREADY catalogued with no producer anywhere in the tree; the fault is the modifier, not the name, so `NL303` would have been wrong. The new rule's real risk is the correct program it rejects, not the fault it misses: a base that resolves to nothing, a `:` clause that did not resolve, and a shape the context cannot open all answer "cannot tell" and report nothing | 7 files, all `.nl` + 1 doc; +422/−18; estate contracts +6 (2 exhaustiveness, 4 override); probe: `NL311` on both faults, silent on `override` of a `virtual` base member and on `override func ToString()`; estate-wide census unchanged, 0 `NL311` |

- **The estate cannot trip the new rule, and that was measured before it was written**: a scan of every
  `.nl` under `src`, `examples`, `templates` and `tests` finds exactly THREE overridden names —
  `ToString` 34, `Equals` 10, `GetHashCode` 10 — and all three are `object` virtuals reached through the
  implicit-root arm. A rule that walked only DECLARED bases would have reported all 54.
- **The source member model had no virtual bit at all.** `DeclaredMemberInfo` decoded `static`,
  `readonly`, `async` and `generator` as separate bools and threw the rest of the word away, so no
  inheritance question could be asked of a source base. `DeclaredModifiers` carries the whole word now;
  a defaulted trailing constructor parameter keeps all ten existing call sites spelled as they were.
- **A written-but-unresolved base is NOT a base of `object`.** Falling through to the implicit root when
  a `:` clause failed to resolve would search a surface the class does not inherit and report a member
  that is virtual one link further up — the check's one genuine false-positive shape, guarded explicitly.
