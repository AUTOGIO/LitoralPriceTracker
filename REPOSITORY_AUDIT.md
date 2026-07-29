# Repository Audit Report

## 1. Executive Summary

LitoralPriceTracker is a personal, private-repo macOS SwiftUI app that aggregates NFC-e grocery receipts into a SQLite analytics snapshot and displays price trends and shrinkflation. The **working tree** implements a coherent `LitoralCore` + `litoral-build` pipeline that builds and tests successfully; **`origin/main` does not yet contain that pipeline**. The highest risks are incomplete commit of the data-pipeline refactor, unsafe concurrent use of a single SQLite connection during UI reimport, and Application Support copies that never refresh when the bundled snapshot is rebuilt. Raw receipt dumps (~376 MB, gitignored) contain consumer CPF tags in hundreds of XML files and must not be committed. No Critical credential exposure was found in tracked files.

## 2. Audit Scope and Limitations

- **Mode:** Read-only except creation of this report (`REPOSITORY_AUDIT.md`).
- **Primary evidence:** Working tree at audit time, compared against `HEAD` / `origin/main`.
- **Performed:** Structure mapping, source/docs/script review, security pattern scan, SQLite meta inspection, toolchain checks, `swift test` (scratch path).
- **Not performed:** GUI launch, `./scripts/rebuild-db.sh` (would overwrite bundled sqlite), dependency installation, deployment, production migrations, network services.
- **Blocked / skipped:** Full rebuild of the 14k-receipt corpus (destructive to artifact; long-running). Visual verification of charts/UI.
- **Secret handling:** Sensitive values are not reproduced; counts and `[REDACTED]` only.

## 3. Initial Repository State

| Item | Value |
|------|--------|
| Repository root | `/Users/eduardofgiovannini/Documents/GitHub/LitoralPriceTracker` |
| Current branch | `main` (tracks `origin/main`) |
| HEAD | `38f0410` — Add VS Code/Cursor workspace file… |
| Remote | `https://github.com/AUTOGIO/LitoralPriceTracker.git` (visibility: **private**) |
| Submodules | None |
| Worktrees | Single worktree at repo root |
| Approx. size | ~536 MB (dominated by `data/raw` ~376 MB and `.build` ~159 MB) |
| Nested git repos | None observed |

**Uncommitted changes (material):** Modified `Package.swift`, `README.md`, `AGENTS.md`, `.gitignore`, app wiring; deleted in-app `Models.swift` / `NFCeImporter.swift`; modified bundled `litoral.sqlite`; untracked `Sources/LitoralCore/`, `Sources/litoral-build/`, `Tests/`, `data/`, `docs/`, `scripts/`.

**Ignored / local execution-relevant:** `data/raw/NOTAS_LITORAL/` (gitignored), `.build/`, `.swiftpm/`, `Package.resolved` (gitignore), `.env*`.

## 4. Repository Purpose

| Aspect | Assessment |
|--------|------------|
| **Intended purpose** | Track grocery price evolution and shrinkflation from Brazilian NFC-e XML / SEFAZ TXT for Supermercado Litoral purchases. |
| **Likely user** | Single personal user (developer/owner). |
| **Primary workflows** | (1) Open package in Xcode → Run app on bundled sqlite. (2) Place raw receipts under `data/raw/NOTAS_LITORAL/` → `./scripts/rebuild-db.sh` → rebuild bundled artifact. (3) Optional in-app “Reimportar pasta de NF-e…” to refresh Application Support copy only. |
| **Inputs** | NFC-e `*.xml` (year folders) and SEFAZ pipe-delimited `*.txt`. |
| **Outputs** | Analytics tables in SQLite (`price_trend`, `price_yearly`, `shrinkflation`, `meta`); SwiftUI charts/tables. |
| **Persistent data** | Bundled `Sources/LitoralPriceTracker/Resources/litoral.sqlite`; runtime copy under `~/Library/Application Support/LitoralPriceTracker/litoral.sqlite`. |
| **External services** | None in code (no network APIs). |
| **Deployment model** | Local macOS app via SwiftPM / Xcode; no server, no CI deploy. |

**Documented vs implemented:**

| Claim | Status |
|-------|--------|
| Zero third-party deps; system `libsqlite3` + Foundation XML | **Implemented** (`Package.swift` has no dependencies). |
| Shared `LitoralCore` + `litoral-build` CLI | **Implemented in working tree only**; **not on `origin/main`**. |
| README “macOS 14 / Xcode 15+” (working tree) | Aligns with `platforms: [.macOS(.v14)]`. |
| HEAD README “macOS 13 Ventura” | **Conflicts** with HEAD `Package.swift` (`.v14`). |
| Design: no product-name normalization for 2026 | **Outdated** — code uppercases via `normalizeProduct`. |
| AGENTS lists `config/`, `assets/`, `archive/` | **Not present** on disk. |

## 5. Repository Map

| Path | Purpose |
|------|---------|
| `Package.swift` | SwiftPM manifest: `LitoralCore`, `LitoralPriceTracker`, `litoral-build`, tests |
| `Sources/LitoralCore/` | Shared models, `NFCeImporter`, `DatasetStore` |
| `Sources/LitoralPriceTracker/` | SwiftUI app, `DatabaseManager`, Views, bundled Resources |
| `Sources/litoral-build/` | Headless CLI entry (`main.swift`) |
| `Tests/LitoralCoreTests/` | Importer unit tests |
| `scripts/rebuild-db.sh` | Release-build CLI and write bundled sqlite |
| `data/raw/` | Raw receipt dumps (+ README); `NOTAS_LITORAL/` gitignored |
| `docs/superpowers/` | Design + implementation plan for data pipeline |
| `reports/session/` | Local session notes (untracked) |
| `.build/` | Local SPM/Xcode build output (gitignored) |
| `AGENTS.md` / `README.md` | Agent/layout notes and user docs |
| `LitoralPriceTracker.code-workspace` | Cursor/VS Code multi-root stub |
| `config/`, `assets/`, `archive/`, `.github/` | **Absent** |

## 6. Technology Stack

| Technology | Evidence |
|------------|----------|
| Swift 5.9+ tools version; audited host Swift 6.4 | `Package.swift`; `swift --version` |
| macOS 14+ | `Package.swift` `platforms: [.macOS(.v14)]` |
| SwiftUI, Swift Charts, AppKit (`NSOpenPanel`) | Views under `Sources/LitoralPriceTracker/Views/` |
| SQLite via system `libsqlite3` | `linkerSettings: .linkedLibrary("sqlite3")`; `import SQLite3` |
| Foundation `XMLParser` | `NFCeImporter.swift` |
| SwiftPM / Xcode | `Package.swift`; no `.xcodeproj` in repo |
| XCTest | `Tests/LitoralCoreTests/NFCeImporterTests.swift` |
| Bash | `scripts/rebuild-db.sh` |
| No third-party packages | Empty dependencies in `Package.swift` |
| No CI/CD | No `.github/workflows` |
| No Docker / cloud deploy | N/A |

## 7. Architecture Overview

```text
data/raw/NOTAS_LITORAL ──► NFCeImporter ──► ImportResult
                              │
                    DatasetStore.replaceAll/write
                              │
              ┌───────────────┴───────────────┐
              ▼                               ▼
     bundled litoral.sqlite            Application Support copy
     (Resources; rebuild CLI)          (app seed + UI reimport)
              │
              ▼
        DatabaseManager ──► SwiftUI (PriceEvolution / Shrinkflation)
```

- **Boundaries:** Core library (pure ingest/analytics write) vs app (UI + read queries + reimport) vs CLI (headless write).
- **Data flow:** Aggregate qty/revenue by `(product, year)` → unit price → trend (≥4 years) + shrinkflation heuristics.
- **Shared state:** Single `DatabaseManager` `ObservableObject` holding one `OpaquePointer` connection.
- **Actual vs aspirational:** Working-tree architecture matches `docs/superpowers/specs/2026-07-22-data-pipeline-design.md`. Remote `main` is still the pre-split monolith.

**Ambition–Capacity Mismatch:** Mild. The Core/CLI split is proportionate for reproducible rebuilds. Overhang is mostly documentation scaffolding (`config/`, `assets/`, `archive/`, unused `reports/`) and an unfinished commit of an otherwise appropriate design—not speculative microservices.

## 8. Build, Test, and Run Procedure

### Prepare

1. macOS 14+, Xcode 15+ (host audited: Xcode 27.0 / Swift 6.4).
2. Clone repo; for full rebuild, place receipts at `data/raw/NOTAS_LITORAL/` (see `data/raw/README.md`).
3. No env vars or secrets required by code.

### Build / Run app

1. Open `Package.swift` in Xcode.
2. Scheme `LitoralPriceTracker` → Run.
3. Stop via normal app quit.

### Rebuild bundled DB (working tree)

```bash
./scripts/rebuild-db.sh
# or: ./scripts/rebuild-db.sh /path/to/NOTAS_LITORAL
```

Script: `set -euo pipefail`; builds `litoral-build` release under `$TMPDIR/litoral-spm-build`; writes `Sources/LitoralPriceTracker/Resources/litoral.sqlite`.

### Test (documented)

```bash
swift test --filter LitoralCoreTests --scratch-path /tmp/litoral-spm-build
```

### Conflicts

| Source | Claim | Conflict |
|--------|-------|----------|
| HEAD README | macOS 13 Ventura | `Package.swift` requires macOS 14 |
| HEAD README | XML-only reimport | Working tree + design: XML + SEFAZ TXT |
| HEAD README | ~1921 / 421 products | Bundled DB meta: 3021 / 520 |
| Design spec | No name normalization | Code: `normalizeProduct` uppercases |
| Clone of `origin/main` | Monolithic app | Local README/AGENTS describe Core+CLI (uncommitted) |

### Recovery (inferred from code)

- Delete `~/Library/Application Support/LitoralPriceTracker/litoral.sqlite` to re-seed from bundle on next launch (only if file absent—see findings).
- Re-run `./scripts/rebuild-db.sh` to regenerate bundled artifact (overwrites without backup).

## 9. Commands Executed

| Command | Exit | Result |
|---------|------|--------|
| `pwd`; `git status`; `git branch`; `git remote -v`; `git log -10`; `git submodule status`; `du -sh .` | 0 | State captured; dirty tree; no submodules; ~536 MB |
| Structure `find` / `du` (excluding deep `.build` dumps) | 0 | Map built |
| `swift --version` | 0 | Apple Swift 6.4, arm64 |
| `xcodebuild -version` | 0 | Xcode 27.0 |
| `git diff --check` | 0 | No whitespace errors reported |
| `git worktree list` | 0 | Single worktree |
| `sqlite3 … meta / counts` | 0 | schema 1; 3021 trend; 14760 yearly; 520 shrink; years 2020–2026 |
| Staple product presence queries | 0 | All 8 hardcoded staples present |
| PII tag counts on raw XML (`<CPF>`, `<dest>`) | 0 | ~959 files with `<CPF>`; ~979 with `<dest>` (values not logged) |
| `gh repo view … visibility` | 0 | Private |
| Secret-pattern `rg` on tracked sources | 0 | No API keys / private keys found |
| `swift test --filter LitoralCoreTests --scratch-path /tmp/litoral-spm-audit-build` | 0 | **5/5 passed** |
| `./scripts/rebuild-db.sh` | **Skipped** | Would overwrite bundled sqlite |
| GUI Run | **Skipped** | Manual / interactive |

## 10. Findings Summary

| ID | Severity | Priority | Category | Finding | Confidence |
|---|---|---|---|---|---|
| AUDIT-001 | High | P0 | Repository hygiene | Data-pipeline refactor uncommitted; clone ≠ working docs | Confirmed |
| AUDIT-002 | High | P1 | Correctness | Single SQLite connection used from background + main threads | Confirmed |
| AUDIT-003 | High | P1 | Reliability | App Support DB never refreshed from newer bundled snapshot | Confirmed |
| AUDIT-004 | Medium | P1 | Correctness | `DatasetStore.replaceAll` ignores SQLite errors / no checked rollback | Confirmed |
| AUDIT-005 | Medium | P1 | Security | Raw NFC-e XML contain consumer CPF (~959 files), gitignored only | Confirmed |
| AUDIT-006 | Medium | P2 | Reliability | Bundled DB seed uses `try?`; failures are silent | Confirmed |
| AUDIT-007 | Medium | P2 | Testing | Critical paths untested (store write, shrinkflation, concurrency) | Confirmed |
| AUDIT-008 | Medium | P2 | Documentation | Stale/conflicting docs (platform, counts, folders, normalization) | Confirmed |
| AUDIT-009 | Low | P2 | Security | Bundled sqlite encodes personal purchase analytics (private repo mitigates) | High confidence |
| AUDIT-010 | Low | P3 | Correctness | Error alert bound with `.constant`; weak dismiss semantics | Confirmed |
| AUDIT-011 | Low | P3 | Correctness | Hardcoded staple SKUs can silently empty chart if names drift | High confidence |
| AUDIT-012 | Low | P3 | Reliability | `rebuild-db.sh` overwrites artifact with no backup | Confirmed |
| AUDIT-013 | Low | P3 | Repository hygiene | `.DS_Store`, untracked `reports/`, phantom AGENTS folders | Confirmed |
| AUDIT-014 | Informational | P3 | Testing / Shell | No CI; rebuild script quality is good; weak folder-level test assert | Confirmed |

## 11. Critical Findings

None. No committed credentials, private keys, or confirmed remote secret exposure. Repository is private.

## 12. High Findings

### [AUDIT-001] Data-pipeline refactor uncommitted; remote and docs diverge

- Severity: High
- Priority: P0
- Confidence: Confirmed
- Category: Repository hygiene
- File: `Package.swift`, `Sources/LitoralCore/`, `Sources/litoral-build/`, `scripts/rebuild-db.sh`, `README.md`
- Location: Working tree vs `origin/main` @ `38f0410`
- Evidence:
  - `git status` shows Core/CLI/tests/docs/scripts untracked or modified; HEAD `Package.swift` is a single executable target with in-app importer.
  - Working README documents `./scripts/rebuild-db.sh` and `LitoralCore`; those paths are not on `origin/main`.
- Impact:
  - A fresh clone cannot follow the current README/AGENTS pipeline instructions.
  - Risk of losing or partially committing a large, validated refactor; collaborators see inconsistent truth.
- Recommendation:
  - Finish a single coherent commit (or PR) of the pipeline split + docs + tests + regenerated sqlite, or revert local docs to match HEAD until ready.
- Validation:
  - Clean clone → `swift test` and README steps succeed without uncommitted files.

### [AUDIT-002] Single SQLite connection used across threads during reimport

- Severity: High
- Priority: P1
- Confidence: Confirmed
- Category: Correctness
- File: `Sources/LitoralPriceTracker/Views/ContentView.swift`, `Sources/LitoralPriceTracker/DatabaseManager.swift`
- Location: `presentFolderPicker` (~L91–100); `reimport(from:progress:)` (~L155–170)
- Evidence:
  - Reimport runs on `DispatchQueue.global` while `DatabaseManager` retains one `OpaquePointer` opened at init and used by main-thread fetches (`fetchPriceTrend`, etc.).
  - SQLite documentation: a single connection must not be used concurrently from multiple threads without external serialization.
- Impact:
  - Potential crashes, corrupted pages, or torn reads/writes during or after “Reimportar pasta de NF-e…”.
- Recommendation:
  - Serialize all DB access on one queue; or close connection, write on background via `DatasetStore.write`, then reopen on main; disable UI queries while importing.
- Validation:
  - Stress reimport while interacting with tables; run Thread Sanitizer / assert no cross-thread `sqlite3_*` on same handle.

### [AUDIT-003] Application Support DB never refreshed from newer bundled snapshot

- Severity: High
- Priority: P1
- Confidence: Confirmed
- Category: Reliability
- File: `Sources/LitoralPriceTracker/DatabaseManager.swift`
- Location: `init()` ~L21–25
- Evidence:
  - Copy from `Bundle.module` occurs only when Application Support file **does not exist**.
  - README states rebuild updates bundled artifact; existing installs keep stale App Support data indefinitely unless user reimports or deletes the file (undocumented).
- Impact:
  - After `./scripts/rebuild-db.sh`, re-running the app shows old analytics until manual deletion or UI reimport.
- Recommendation:
  - Compare `meta.generated_at` / schema version / file hash; replace App Support when bundle is newer, or document “delete App Support sqlite to pick up bundle.”
- Validation:
  - Seed old App Support, ship newer bundle meta, launch → UI reflects newer `generated_at`.

## 13. Medium Findings

### [AUDIT-004] `DatasetStore.replaceAll` ignores SQLite return codes

- Severity: Medium
- Priority: P1
- Confidence: Confirmed
- Category: Correctness
- File: `Sources/LitoralCore/DatasetStore.swift`
- Location: `replaceAll` ~L61–152; `ensureSchema` `sqlite3_exec` ~L35
- Evidence:
  - `BEGIN`/`DELETE`/`prepare`/`step`/`COMMIT` results are not checked; failed `prepare` yields nil statement use (undefined behavior) after deletes.
  - No `ROLLBACK` on failure path.
- Impact:
  - Silent incomplete writes or crash after wipe; harder to diagnose failed rebuilds/reimports.
- Recommendation:
  - Check every SQLite status; on failure `ROLLBACK` and surface `StoreError`; make `replaceAll` `throws`.
- Validation:
  - Unit test with invalid path / forced step failure asserts error and intact prior data (or clean rollback).

### [AUDIT-005] Raw NFC-e dumps contain consumer CPF (gitignored only)

- Severity: Medium
- Priority: P1
- Confidence: Confirmed
- Category: Security
- File: `data/raw/NOTAS_LITORAL/**/*.xml` (gitignored), `.gitignore` L18–19
- Location: NFC-e `<dest>` / `<CPF>` elements (~959 files with `<CPF>` tags)
- Evidence:
  - Local tree ~14 003 files / ~376 MB; `.gitignore` excludes `data/raw/NOTAS_LITORAL/`.
  - Tag counts confirmed without extracting identifier values.
- Impact:
  - Accidental `git add -f` or backup upload would expose personal fiscal/identity data.
- Recommendation:
  - Keep ignore rule; add pre-commit or CI secret/PII path guard; avoid copying raw dumps into shared clouds; prefer aggregated sqlite only.
- Validation:
  - `git check-ignore -v data/raw/NOTAS_LITORAL` continues to match; `git ls-files` never lists receipt XML.

### [AUDIT-006] Bundled DB seed failures are silent

- Severity: Medium
- Priority: P2
- Confidence: Confirmed
- Category: Reliability
- File: `Sources/LitoralPriceTracker/DatabaseManager.swift`
- Location: `init()` `try? FileManager.default.copyItem` ~L22–24; `try? createDirectory` ~L18
- Evidence:
  - Copy/create errors discarded; `openDatabase` may then fail or open empty DB with only `ensureSchema`.
- Impact:
  - Empty UI / confusing state without actionable `lastError` when bundle missing or copy denied.
- Recommendation:
  - Propagate errors to `lastError`; fail visibly if seed required and missing.
- Validation:
  - Launch without resource bundle → alert with clear message.

### [AUDIT-007] Critical paths thinly tested

- Severity: Medium
- Priority: P2
- Confidence: Confirmed
- Category: Testing
- File: `Tests/LitoralCoreTests/NFCeImporterTests.swift`
- Location: Entire suite (5 tests)
- Evidence:
  - Covers BR decimals, normalize, single XML/TXT parse, and weak `parseFolder` (counts files/years only—no trend/shrink assertions).
  - No tests for `DatasetStore`, shrinkflation detection, ≥4-year trend rules, or thread-safe reimport.
- Impact:
  - Regressions in aggregation/write can ship despite green CI-local tests.
- Recommendation:
  - Add fixture-driven tests for multi-year trend, shrinkflation, and store round-trip.
- Validation:
  - New tests fail when thresholds/SQL write break; `swift test` remains green when fixed.

### [AUDIT-008] Documentation drift and phantom layout

- Severity: Medium
- Priority: P2
- Confidence: Confirmed
- Category: Documentation
- File: `README.md` (HEAD vs working), `AGENTS.md`, `docs/superpowers/specs/2026-07-22-data-pipeline-design.md`
- Location: Platform requirements; product counts; folder table; design non-goal on normalization
- Evidence:
  - HEAD README: macOS 13, XML-only, 1921/421 products; `Package.swift` macOS 14; DB meta 3021/520.
  - AGENTS lists `config/`, `assets/`, `archive/` — directories do not exist.
  - Design says no product-name normalization; `NFCeImporter.normalizeProduct` uppercases.
- Impact:
  - Wrong setup assumptions; agents create empty folders or skip required TXT ingest.
- Recommendation:
  - Align README/AGENTS/spec with working tree after AUDIT-001 commit; remove or create only real folders.
- Validation:
  - Doc review checklist against `Package.swift`, meta counts, and importer behavior.

## 14. Low and Informational Findings

### [AUDIT-009] Bundled sqlite encodes personal purchase analytics

- Severity: Low
- Priority: P2
- Confidence: High confidence
- Category: Security
- File: `Sources/LitoralPriceTracker/Resources/litoral.sqlite`
- Location: Tracked binary (~1.2 MB); product-level prices 2020–2026
- Evidence:
  - Committed artifact; private GitHub repo; contains product names and prices, not CPF fields.
- Impact:
  - Shopping history disclosure if repo visibility changes or clones leak.
- Recommendation:
  - Keep private; consider generating sqlite locally and documenting optional LFS/private artifact policy.
- Validation:
  - `gh repo view` remains private; no CPF columns in schema.

### [AUDIT-010] Error alert uses `.constant` binding

- Severity: Low
- Priority: P3
- Confidence: Confirmed
- Category: Correctness
- File: `Sources/LitoralPriceTracker/Views/ContentView.swift`
- Location: `.alert(..., isPresented: .constant(db.lastError != nil), …)` ~L74–78
- Evidence:
  - Constant binding does not write back presentation state; relies on clearing `lastError` in OK action.
- Impact:
  - Fragile alert presentation edge cases.
- Recommendation:
  - Use `@State` derived from `lastError` or proper `Binding`.
- Validation:
  - Trigger open failure → dismiss → alert does not reappear incorrectly.

### [AUDIT-011] Hardcoded staple SKUs can silently empty chart

- Severity: Low
- Priority: P3
- Confidence: High confidence
- Category: Correctness
- File: `Sources/LitoralPriceTracker/Views/PriceEvolutionView.swift`
- Location: `staples` array ~L13–22
- Evidence:
  - Exact string match into `price_yearly`; currently all present (verified via sqlite). Name drift empties chart without error.
- Impact:
  - Misleading empty “itens básicos” chart after catalog changes.
- Recommendation:
  - Fallback query (top N by coverage) or assert/log missing staples.
- Validation:
  - Rename one staple in DB → UI shows warning or fallback series.

### [AUDIT-012] Rebuild script overwrites artifact without backup

- Severity: Low
- Priority: P3
- Confidence: Confirmed
- Category: Reliability
- File: `scripts/rebuild-db.sh`
- Location: Writes `OUT` directly ~L24–30
- Evidence:
  - No copy of previous sqlite before overwrite; otherwise solid (`set -euo pipefail`, path resolution, usage errors).
- Impact:
  - Failed mid-write can leave truncated artifact (partially mitigated by SQLite transactional write inside CLI).
- Recommendation:
  - Write to temp then `mv`, or keep `litoral.sqlite.bak`.
- Validation:
  - Kill CLI mid-run → prior good artifact retained.

### [AUDIT-013] Hygiene: `.DS_Store`, `reports/`, phantom folders

- Severity: Low
- Priority: P3
- Confidence: Confirmed
- Category: Repository hygiene
- File: `.DS_Store`, `reports/session/`, `AGENTS.md`
- Location: Repo root / AGENTS folder table
- Evidence:
  - `.DS_Store` present (ignored by gitignore but on disk); `reports/` untracked session stub; AGENTS documents nonexistent dirs.
- Impact:
  - Noise for agents and clones; no runtime break.
- Recommendation:
  - Delete or ignore `reports/` if unused; trim AGENTS to real paths.
- Validation:
  - `find` matches AGENTS map.

### [AUDIT-014] No CI; rebuild script is sound; folder test assert is weak

- Severity: Informational
- Priority: P3
- Confidence: Confirmed
- Category: Testing
- File: N/A / `scripts/rebuild-db.sh` / `NFCeImporterTests.testParseFolderBuildsTrend`
- Location: Absence of `.github/workflows`; script L1–33; test ~L92–97
- Evidence:
  - Script: correct shebang, strict mode, quoted paths, no `sudo`/`eval`/`curl|sh`.
  - `testParseFolderBuildsTrend` only checks file counts and non-empty years.
- Impact:
  - Regressions caught only locally; false confidence from green but shallow tests.
- Recommendation:
  - Optional private CI running `swift test`; strengthen folder test (see AUDIT-007).
- Validation:
  - CI job green on PR; stronger asserts fail on broken aggregation.

## 15. Security Assessment

- **Credentials in git:** None found (no `.env`, keys, tokens in tracked sources).
- **PII:** High-sensitivity CPF in **local** raw XML (AUDIT-005); analytics sqlite has product/price history (AUDIT-009).
- **Injection:** Dynamic SQL sort columns allowlisted (`allowedCols` sets) — good. Search uses bound `LIKE` parameters — good.
- **Network / TLS / auth:** N/A (offline app).
- **Subprocess:** Rebuild invokes `swift` / local binary only; no shell interpolation of untrusted input beyond path args.
- **Supply chain:** No third-party SPM packages — minimal risk.
- **Overall:** Appropriate for a private personal app if raw dumps stay gitignored and the pipeline commit does not force-add `data/raw/`.

## 16. Correctness Assessment

- Importer logic is coherent: XML + SEFAZ TXT, Brazilian decimals, uppercase normalization, ≥4-year trends, shrinkflation size regex — matches working-tree design intent.
- Main correctness risks: cross-thread SQLite (AUDIT-002), unchecked write errors (AUDIT-004), stale App Support (AUDIT-003), silent seed (AUDIT-006).
- UI sort state in `PriceEvolutionView` never exposes column-change controls (`sortColumn` fixed) — not a defect, just unused flexibility.
- `unit` on trend rows is written as `""` — intentional empty, not a crash.

## 17. Reliability and Operational Stability

- **Startup:** Opens/creates App Support DB; schema ensure; loads meta. No health checks/logging framework.
- **Reimport:** Progress UI on main; heavy parse off-main — good UX intent, unsafe DB sharing.
- **Rebuild:** Headless, idempotent wipe-and-rewrite; depends on local raw path; overwrites artifact.
- **Monitoring / backups / rotations:** None (acceptable for personal offline tool).
- **Machine-specific paths:** Uses `$TMPDIR` / Application Support / relative `ROOT` — good; no hard-coded `/Users/...` in source.
- **Operational verdict:** Stable for read-only viewing of existing App Support/bundle data; rebuild and reimport paths need hardening before relying on frequent refresh.

## 18. Architecture and Complexity Assessment

- Working-tree split is clean and dependency direction is correct (app/CLI → Core).
- No circular modules.
- Duplicate abstractions avoided after move of Models/Importer into Core.
- Mild doc/layout overhang (phantom folders, session reports).
- **Do not rewrite;** finish commit and harden persistence/concurrency.

## 19. Dependency Assessment

- **Third-party:** None.
- **Lock file:** `Package.resolved` gitignored — acceptable with zero packages.
- **System:** `libsqlite3`, Apple frameworks only.
- No unused package bloat.

## 20. Testing Assessment

| Area | Status |
|------|--------|
| Command | `swift test --filter LitoralCoreTests` (scratch path recommended) |
| Result (audit) | 5 passed, 0 failed |
| Covered | `parseBRDouble`, `normalizeProduct`, XML/TXT fixtures |
| Gaps | DatasetStore, shrinkflation, multi-year aggregation thresholds, UI, concurrency, rebuild script integration |
| Side effects | Tests write temp fixtures under `temporaryDirectory` and clean up |

## 21. Documentation Assessment

- Working-tree README is largely accurate for the WIP architecture.
- HEAD (published) README is stale on OS version, ingest formats, and product counts.
- Design spec partially obsolete on normalization.
- AGENTS over-declares folders.
- Missing: explicit “delete App Support sqlite to pick up new bundle”; PII handling note for `data/raw`.

## 22. macOS and Apple-Specific Assessment

- **Apple Silicon:** Host `arm64`; no Intel-only binaries in source.
- **SPM executable + resources:** Bundle via `.copy("Resources/litoral.sqlite")` — appropriate.
- **Sandbox / entitlements / signing:** No entitlements files; personal Run from Xcode. Folder picker uses `NSOpenPanel` (user-granted access).
- **Concurrency:** GCD used; not Swift concurrency actors for DB.
- **Paths:** Application Support via FileManager — correct.
- **Codesign note:** README documents scratch-path workaround for provenance — operationally relevant on this machine.

## 23. Shell Script Assessment

`scripts/rebuild-db.sh`:

- Shebang `#!/usr/bin/env bash`; `set -euo pipefail`; quoted variables; resolves `ROOT` from script location.
- Checks default/legacy raw paths; clear stderr on missing input.
- No `sudo`, `eval`, `curl|sh`, or recursive `rm -rf`.
- Minor: runs `swift build` twice (build + `--show-bin-path`); acceptable.
- Destructive only to intended OUT sqlite path (AUDIT-012).

## 24. Repository Hygiene

- `.gitignore` appropriately covers `.build`, raw receipts, `.env`, SPM user state.
- Large local artifacts: `data/raw` (ignored), `.build` (ignored).
- Tracked binary sqlite will churn on every rebuild — expected by design.
- Untracked WIP is the main hygiene risk (AUDIT-001).
- Fresh clone of `origin/main` can still Run the older monolithic app with bundled DB; cannot use Core/CLI until WIP is committed.

## 25. Prioritized Remediation Plan

### Stage 0 — Preserve and Validate

- Do not force-add `data/raw/NOTAS_LITORAL/`.
- Keep a backup copy of current working tree / sqlite before large resets.
- Re-run `swift test --scratch-path /tmp/...` after any persistence change.
- **Rollback:** `git checkout -- .` only if WIP is expendable; otherwise stash/branch first.

### Stage 1 — Critical Stabilization

1. **Commit or branch the pipeline refactor** (AUDIT-001) so remote matches docs — validation: clean clone builds/tests.
2. **Serialize SQLite access** (AUDIT-002) — validation: Thread Sanitizer / reimport stress.
3. **Bundle vs App Support refresh policy** (AUDIT-003) — validation: newer bundle replaces stale copy.

### Stage 2 — Reliability Improvements

4. Make `DatasetStore` throwing with rollback (AUDIT-004).
5. Surface seed/copy failures (AUDIT-006).
6. Atomic rebuild output (AUDIT-012).

### Stage 3 — Simplification

7. Trim AGENTS/README/spec drift (AUDIT-008); remove phantom folders from docs.
8. Avoid new abstraction layers until Stage 1–2 done.

### Stage 4 — Maintainability

9. Expand tests (AUDIT-007).
10. Optional private CI `swift test` (AUDIT-014).
11. Document PII handling for raw dumps (AUDIT-005).

**Do not attempt yet:** Public release, third-party ORMs, automatic rebuild on every Xcode Run, cloud sync of raw XML.

## 26. Quick Wins

1. Commit WIP pipeline on a branch (or stash-documented) to end dual-truth state.
2. Add one README sentence: delete App Support `litoral.sqlite` to re-seed from bundle.
3. Remove nonexistent `config/` / `assets/` / `archive/` rows from AGENTS (or create only if needed).
4. Update design spec non-goal to match `normalizeProduct`.
5. Sync README product counts with `meta` (3021 / 520) after next rebuild.
6. Assert `sqlite3_prepare`/`step` results in `replaceAll` (minimal checks).
7. Strengthen `testParseFolderBuildsTrend` to expect ≥1 yearly point from multi-year fixtures.
8. Write rebuild to `litoral.sqlite.tmp` then `mv`.
9. Ensure `reports/` is ignored or deleted if unused.
10. Add comment near `reimport` documenting “must not touch `db` from UI until complete” as interim guard.

## 27. Deferred Improvements

- Actor-isolated database layer / GRDB (only if complexity justified).
- Schema migrations beyond version 1.
- CI matrix, notarization, sandboxed distribution.
- Dynamic staple selection UI.
- Redacting CPF from archival raw dumps (separate privacy project).

## 28. Unresolved Questions

- Is the uncommitted pipeline intentionally held back, or was commit forgotten?
- Should App Support always track the bundle, or remain a deliberate “user override” after reimport?
- Will raw dumps ever be stored outside this machine (backup policy)?
- Target Xcode version for other machines (host is Xcode 27 beta-class tooling)?

## 29. Final Recommendation

Treat the working-tree data pipeline as the intended architecture, but **stabilize before further features**: land AUDIT-001 cleanly, then fix SQLite threading and App Support refresh. Keep raw NFC-e offline and gitignored. The codebase is small, dependency-free, and already test-green for parser basics—prefer incremental hardening over redesign.

**Audit completion:** Complete (read-only analysis + safe `swift test`).  
**Only file written by this audit:** `REPOSITORY_AUDIT.md`.
