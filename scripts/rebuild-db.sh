#!/usr/bin/env bash
# Rebuild Sources/LitoralPriceTracker/Resources/litoral.sqlite from raw receipts.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_RAW="$ROOT/data/raw/NOTAS_LITORAL"
LEGACY_RAW="$ROOT/Sources/NOTAS_LITORAL"
OUT="$ROOT/Sources/LitoralPriceTracker/Resources/litoral.sqlite"
TMP_OUT="${OUT}.tmp"
BAK_OUT="${OUT}.bak"

RAW="${1:-}"
if [[ -z "$RAW" ]]; then
  if [[ -d "$DEFAULT_RAW" ]]; then
    RAW="$DEFAULT_RAW"
  elif [[ -d "$LEGACY_RAW" ]]; then
    RAW="$LEGACY_RAW"
  else
    echo "Raw data folder not found. Expected:" >&2
    echo "  $DEFAULT_RAW" >&2
    echo "or pass a path: scripts/rebuild-db.sh /path/to/NOTAS_LITORAL" >&2
    exit 1
  fi
fi

mkdir -p "$(dirname "$OUT")"
cd "$ROOT"
SCRATCH="${TMPDIR:-/tmp}/litoral-spm-build"
echo "Building litoral-build (release)…"
swift build -c release --product litoral-build --scratch-path "$SCRATCH"
BIN="$(swift build -c release --product litoral-build --scratch-path "$SCRATCH" --show-bin-path)/litoral-build"

rm -f "$TMP_OUT"
"$BIN" "$RAW" "$TMP_OUT"

if [[ -f "$OUT" ]]; then
  cp "$OUT" "$BAK_OUT"
fi
mv "$TMP_OUT" "$OUT"
echo "Done. Bundled snapshot updated at:"
echo "  $OUT"
if [[ -f "$BAK_OUT" ]]; then
  echo "Previous snapshot backed up at:"
  echo "  $BAK_OUT"
fi
