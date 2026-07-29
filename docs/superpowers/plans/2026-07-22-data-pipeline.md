# Data Pipeline Implementation Plan

> **For agentic workers:** Use executing-plans or subagent-driven-development. Steps use checkbox syntax.

**Goal:** Split SwiftPM into LitoralCore + litoral-build CLI; ingest XML+TXT from `data/raw/NOTAS_LITORAL`; rebuild bundled sqlite.

**Architecture:** Shared library for parse/aggregate/write; CLI for headless rebuild; app depends on library for queries and optional reimport.

**Tech Stack:** Swift 5.9+, Foundation XMLParser, system libsqlite3, SwiftUI app.

## Global Constraints

- No third-party dependencies
- Bundled snapshot stays at `Sources/LitoralPriceTracker/Resources/litoral.sqlite`
- Raw receipts under `data/raw/` (gitignored)
- Prefer move over copy

---

### Task 1: LitoralCore library

- Models (public), NFCeImporter (XML+TXT), DatasetStore (schema + write)
- Package.swift: library + app + CLI + tests

### Task 2: CLI + rebuild script

- `litoral-build <input> <output.sqlite>`
- `scripts/rebuild-db.sh`

### Task 3: Wire app + rebuild artifact

- DatabaseManager uses DatasetStore; legacy meta keys
- Run rebuild; update README/AGENTS

### Task 4: Tests

- Fixture XML/TXT unit tests
