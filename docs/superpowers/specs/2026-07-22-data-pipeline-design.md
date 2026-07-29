# Design: Reproducible NF-e data pipeline

**Date:** 2026-07-22  
**Status:** Approved

## Goal

Treat NFC-e receipts as raw input and ship a generated SQLite snapshot as the only artifact the UI depends on. Rebuild must be headless, idempotent, and share the same parser as in-app reimport.

## Architecture

- **`LitoralCore`** (library): models, XML + SEFAZ TXT ingest, aggregation, schema bootstrap, dataset writer.
- **`litoral-build`** (CLI): `input-folder` → `output.sqlite` + stdout report.
- **`LitoralPriceTracker`** (app): SwiftUI viewer; optional “Reimportar” uses `LitoralCore`.
- **Raw data:** `data/raw/NOTAS_LITORAL/` (gitignored). Year folders of XML + root SEFAZ pipe TXT.
- **Artifact:** `Sources/LitoralPriceTracker/Resources/litoral.sqlite`.

## Ingest rules

1. Recursively parse `*.xml` (`dhEmi`, `xProd`, `qCom`, `vProd`).
2. Parse SEFAZ `*.txt` (pipe-delimited; Brazilian decimals; year from `Data_de_emissao`).
3. Aggregate qty/revenue by `(product, year)`; unit price = revenue / qty. Overlapping XML+TXT does not distort unit price (both sides scale equally).
4. Price trend: products present in ≥4 distinct years; shrinkflation rules unchanged.
5. Wipe-and-rewrite tables; create schema if missing; write aligned `meta` keys (`generated_at`, `n_price_products`, `n_shrink_products`, `years_json`, `schema_version`, `source`, `note`).

## Non-goals

- No third-party dependencies.
- No automatic rebuild on every Xcode Run.
- No fuzzy/SKU-matching beyond `normalizeProduct` (trim + collapse whitespace + uppercase). Broader 2026 naming-break reconciliation remains a documented limitation.
