# Agent notes — LitoralPriceTracker

Personal macOS SwiftUI app. Track price evolution and shrinkflation from NF-e receipts.

## Folder layout

| Folder | Purpose |
|--------|---------|
| `Sources/LitoralCore/` | Shared library: importer, schema, dataset writer |
| `Sources/LitoralPriceTracker/` | SwiftUI app + bundled `Resources/litoral.sqlite` |
| `Sources/litoral-build/` | Headless CLI to rebuild the SQLite artifact |
| `scripts/` | Runnable helpers (e.g. `rebuild-db.sh`) |
| `data/raw/` | Large receipt dumps (gitignored); see `data/raw/README.md` |
| `docs/` | Markdown guides and design notes |
| `Tests/` | SwiftPM tests |
| `.github/workflows/` | Optional CI (`swift test`) |

**Root** — only `README.md`, `AGENTS.md`, `.gitignore`, and toolchain files (`Package.swift`, etc.).

## Stack

- Swift 5.9+, SwiftUI, Swift Charts, SQLite via system `libsqlite3`
- No third-party dependencies
- Open in Xcode via `Package.swift`; scheme `LitoralPriceTracker`
- Rebuild snapshot: `./scripts/rebuild-db.sh`
- PII guard: `./scripts/check-no-raw-receipts.sh` (also runs in CI)

## Rules for changes

- Prefer move over copy; fix broken paths after moves
- Do not commit secrets, personal machine details, or `data/raw/` receipt dumps (may contain CPF)
- Do not redesign features unless explicitly asked
- Bundled snapshot DB stays at `Sources/LitoralPriceTracker/Resources/litoral.sqlite`
- Regenerate sqlite via the rebuild script; never force-add raw XML/TXT
