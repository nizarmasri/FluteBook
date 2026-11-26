#!/bin/zsh
# Build the music library from the raw sources into ~/Library/Application Support/FluteBook/FluteLibrary.sqlite.
# Every step is resumable. Raw downloads live in builder/data/raw (see docs/data-sources.md).
set -euo pipefail
ROOT="${0:A:h:h}"
cd "$ROOT/builder"
WORKERS="${WORKERS:-6}"
OUT="$HOME/Library/Application Support/FluteBook/FluteLibrary.sqlite"
mkdir -p "${OUT:h}"

uv run python -m flutebook_builder.stage thesession --workers "$WORKERS"
uv run python -m flutebook_builder.stage pdmx --workers "$WORKERS"
[[ "${SKIP_IMSLP:-0}" == "1" ]] || uv run python -m flutebook_builder.harvest_imslp
TMP="$OUT.building"
uv run python -m flutebook_builder.index --out "$TMP"
mv -f "$TMP" "$OUT"
echo "Library ready: $OUT"
