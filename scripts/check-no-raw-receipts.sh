#!/usr/bin/env bash
# Block commits / CI if raw NFC-e dumps (PII) would enter git history.
# Usage:
#   scripts/check-no-raw-receipts.sh           # check tracked files
#   scripts/check-no-raw-receipts.sh staged    # check index (pre-commit)
#   ln -sf ../../scripts/check-no-raw-receipts.sh .git/hooks/pre-commit
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [[ -z "$ROOT" ]]; then
  SOURCE="${BASH_SOURCE[0]}"
  while [[ -L "$SOURCE" ]]; do
    DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
    SOURCE="$(readlink "$SOURCE")"
    [[ "$SOURCE" != /* ]] && SOURCE="$DIR/$SOURCE"
  done
  ROOT="$(cd -P "$(dirname "$SOURCE")/.." && pwd)"
fi
cd "$ROOT"

fail=0

blocked_paths() {
  # Staged (index) paths for pre-commit; all tracked paths for CI.
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if [[ "${1:-}" == "staged" ]]; then
      git diff --cached --name-only --diff-filter=ACM
    else
      git ls-files
    fi
  fi
}

MODE="all"
if [[ "${0##*/}" == "pre-commit" ]] || [[ "${1:-}" == "staged" ]]; then
  MODE="staged"
elif [[ "${1:-}" == "all" ]] || [[ -z "${1:-}" ]]; then
  MODE="all"
else
  echo "Usage: $0 [all|staged]" >&2
  exit 2
fi

while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  case "$path" in
    data/raw/NOTAS_LITORAL|data/raw/NOTAS_LITORAL/*|Sources/NOTAS_LITORAL|Sources/NOTAS_LITORAL/*)
      echo "BLOCKED: raw receipt path must not be tracked: $path" >&2
      fail=1
      ;;
    *.xml)
      # Only treat NFC-e-looking XML under data/ or Sources/ as blocked.
      case "$path" in
        data/*|Sources/*)
          echo "BLOCKED: receipt XML must not be tracked: $path" >&2
          fail=1
          ;;
      esac
      ;;
  esac
done < <(blocked_paths "$MODE")

# Extra: ensure ignore rule still present
if ! grep -q 'data/raw/NOTAS_LITORAL/' .gitignore 2>/dev/null; then
  echo "BLOCKED: .gitignore is missing data/raw/NOTAS_LITORAL/ rule" >&2
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "" >&2
  echo "Raw NFC-e dumps may contain consumer CPF. Keep them local and rebuild sqlite via scripts/rebuild-db.sh." >&2
  exit 1
fi

echo "OK: no raw receipt paths tracked${MODE:+ ($MODE)}."
