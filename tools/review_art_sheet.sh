#!/usr/bin/env bash
# The consolidated G5 art review package (G5_PLAN section 8.7).
#
# Runs `love tools/art_review_sheet` twice under Xvfb into two scratch
# directories, requires every output file to be byte-identical (the package is
# deterministic), then installs the files into OUT_DIR (default
# docs/evidence/G5/art): the review panels at 1x and 3x and README.md (index,
# what to judge, SHA-256 of every file, the checks made while rendering).
#
# The result is SANDBOX evidence (Linux, Xvfb, software GL llvmpipe), never
# native evidence, so the tool refuses to run on other platforms.
#
# Usage: tools/review_art_sheet.sh [OUT_DIR]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/docs/evidence/G5/art}"
LOVE="${LOVE:-love}"
LABEL="SANDBOX evidence (Linux, Xvfb, software GL llvmpipe); not native"

fail() {
  echo "review-art-sheet: $*" >&2
  exit 1
}

[[ "$(uname -s)" == "Linux" ]] || fail "produces SANDBOX evidence (Linux, Xvfb) only; refusing on $(uname -s)"
command -v "$LOVE" >/dev/null 2>&1 || fail "'$LOVE' not found; install LOVE 11.5"
command -v xvfb-run >/dev/null 2>&1 || fail "xvfb-run not found"
command -v sha256sum >/dev/null 2>&1 || fail "sha256sum not found"

export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"
export ALSOFT_DRIVERS="${ALSOFT_DRIVERS:-null}"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/art-review.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cd "$ROOT"
for run in a b; do
  mkdir -p "$TMP/$run"
  xvfb-run -a -s "-screen 0 1920x1080x24" "$LOVE" tools/art_review_sheet "$TMP/$run" \
    >"$TMP/$run.log" 2>&1 || {
    cat "$TMP/$run.log" >&2
    fail "run $run failed"
  }
  grep -q '^ART SHEET OK ' "$TMP/$run.log" || fail "run $run printed no ART SHEET OK line"
done

count=0
for f in "$TMP"/a/*; do
  name="$(basename "$f")"
  [[ -f "$TMP/b/$name" ]] || fail "$name missing from the second run"
  cmp -s "$f" "$TMP/b/$name" || fail "$name differs between two runs (not deterministic)"
  count=$((count + 1))
done
[[ "$(find "$TMP/b" -type f | wc -l | tr -d ' ')" -eq "$count" ]] || fail "the two runs wrote different file sets"
[[ "$count" -gt 0 ]] || fail "no output files"

mkdir -p "$OUT"
rm -f "$OUT"/review_*.png "$OUT"/README.md
cp "$TMP"/a/* "$OUT"/
( cd "$OUT" && sha256sum review_*.png )
echo "review-art-sheet: OK ($count files, two runs byte-identical) -> $OUT ($LABEL)"
