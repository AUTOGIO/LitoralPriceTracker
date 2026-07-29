# Upgrade Summary — 2026-07-29

Final report of audit remediations and pipeline upgrades for LitoralPriceTracker.

**Commit range:** `38f0410` → `HEAD` (pipeline land + PII guards)  
**Source audit:** `REPOSITORY_AUDIT.md`  
**Verification:** `swift test --filter LitoralCoreTests` (9/9) · `scripts/check-no-raw-receipts.sh` (OK)

---

## What changed

### Architecture

| Before (`origin/main` @ 38f0410) | After |
|---|---|
| Monolithic app target with in-app importer | `LitoralCore` library + SwiftUI app + `litoral-build` CLI |
| No headless rebuild path | `scripts/rebuild-db.sh` → bundled `Resources/litoral.sqlite` |
| Docs described a pipeline that was not committed | Docs, tests, CI, and code align on one tree |

### Reliability & correctness

- **SQLite threading:** all `sqlite3_*` use of the live connection is serialized on `dbQueue`; reimport closes the handle and writes via `DatasetStore.write`.
- **Stale App Support:** copies/refreshes from the bundle when bundled `generated_at` is newer (preserves intentional UI reimports).
- **Store errors:** `ensureSchema` / `replaceAll` throw, check prepare/step codes, and `ROLLBACK` on failure.
- **Seed failures:** missing bundle / copy errors surface as `lastError`.
- **Atomic rebuild:** write `.tmp` → `mv`, keep `.bak`.

### Security / hygiene

- Raw NFC-e tree remains gitignored (`data/raw/NOTAS_LITORAL/`).
- PII handling documented (`data/raw/README.md`, README, AGENTS).
- `scripts/check-no-raw-receipts.sh` blocks tracked raw dumps; optional `.git/hooks/pre-commit` symlink; CI job `guard-raw-receipts`.

### UX / docs / tests

- Error alert uses writable presentation state (not `.constant`).
- Staple chart falls back to top year-coverage products with a caption when SKUs drift.
- AGENTS trimmed to real folders; design spec matches `normalizeProduct`.
- Tests: 5 → 9 (multi-year trend, shrinkflation, store round-trip, rollback).
- CI: `.github/workflows/swift-test.yml` (PII guard + `swift test` on macOS 14).

---

## Audit finding status

| ID | Severity | Status |
|---|---|---|
| AUDIT-001 | High | Fixed — pipeline committed; push completes remote parity |
| AUDIT-002 | High | Fixed — serial DB queue + close/write/reopen on reimport |
| AUDIT-003 | High | Fixed — bundle `generated_at` refresh policy |
| AUDIT-004 | Medium | Fixed — throwing store + rollback |
| AUDIT-005 | Medium | Fixed — docs + ignore + script/hook + CI guard |
| AUDIT-006 | Medium | Fixed — visible seed errors |
| AUDIT-007 | Medium | Fixed — expanded LitoralCore tests |
| AUDIT-008 | Medium | Fixed — README / AGENTS / design spec aligned |
| AUDIT-009 | Low | Accepted — keep repo private; analytics sqlite only (no CPF columns) |
| AUDIT-010 | Low | Fixed — alert binding |
| AUDIT-011 | Low | Mitigated — fallback + missing-staple note (full dynamic UI deferred) |
| AUDIT-012 | Low | Fixed — atomic rebuild + `.bak` |
| AUDIT-013 | Low | Fixed — phantom folders removed; `reports/` ignored |
| AUDIT-014 | Info | Fixed — private CI workflow |

---

## Intentionally deferred

Per audit §27 / “Do not attempt yet”:

- Actor / GRDB database layer
- Schema migrations beyond v1
- Notarization / sandboxed App Store distribution
- Dynamic staple-selection UI
- Redacting CPF inside archival raw XML (separate privacy project)
- Public release, third-party ORMs, auto-rebuild on every Xcode Run

---

## How to operate now

```bash
# App
open Package.swift   # scheme LitoralPriceTracker → Run

# Rebuild bundled snapshot
./scripts/rebuild-db.sh

# Tests
swift test --filter LitoralCoreTests --scratch-path /tmp/litoral-spm-build

# PII guard
./scripts/check-no-raw-receipts.sh
# ln -sf ../../scripts/check-no-raw-receipts.sh .git/hooks/pre-commit
```

After a rebuild, either relaunch (auto-refresh if App Support is older and not a UI reimport) or delete:

`~/Library/Application Support/LitoralPriceTracker/litoral.sqlite`

---

## Snapshot meta (bundled)

| Key | Value |
|---|---|
| Years | 2020–2026 |
| Trend products | ~3021 |
| Shrinkflation rows | ~520 |
| Schema | 1 |
