# Agent notes — LitoralPriceTracker

Personal macOS SwiftUI app. Track price evolution and shrinkflation from NF-e XML receipts.

## Folder layout

| Folder | Purpose |
|--------|---------|
| `Sources/` | Application code (Swift Package Manager convention; do not rename to `src/`) |
| `scripts/` | Runnable helpers (`.sh`, `.command`, Makefile scripts) |
| `config/` | Non-secret settings |
| `data/` | CSV, Excel, raw/processed exports |
| `assets/` | Images, icons, logos |
| `docs/` | Markdown guides and design notes |
| `docs/prompts/` | AI prompt files |
| `tests/` | Tests only |
| `archive/` | Obsolete files kept for reference |

**Root** — only `README.md`, `AGENTS.md`, `.gitignore`, and toolchain files (`Package.swift`, etc.).

## Stack

- Swift 5.9+, SwiftUI, Swift Charts, SQLite via system `libsqlite3`
- No third-party dependencies
- Open in Xcode via `Package.swift`; scheme `LitoralPriceTracker`

## Rules for changes

- Prefer move over copy; fix broken paths after moves
- Do not commit secrets or personal machine details
- Do not redesign features unless explicitly asked
- Bundled snapshot DB stays at `Sources/LitoralPriceTracker/Resources/litoral.sqlite`
