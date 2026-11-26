#!/bin/bash
# Install or update FluteBook and its music library on this Mac:
#   curl -fsSL https://github.com/nizarmasri/FluteBook/releases/latest/download/install.sh | bash
# Updating only downloads the app when the library you have is already current.
set -euo pipefail
REPO="nizarmasri/FluteBook"
TAG="${1:-latest}"
LIBRARY_TAG="v1.0.0"     # the release that carries the library parts
if [ "$TAG" = "latest" ]; then BASE="https://github.com/$REPO/releases/latest/download"
else BASE="https://github.com/$REPO/releases/download/$TAG"; fi
LIB_BASE="https://github.com/$REPO/releases/download/$LIBRARY_TAG"

ver="$(sw_vers -productVersion)"
if [ "${ver%%.*}" -lt 15 ]; then echo "FluteBook needs macOS 15 or later (this Mac has $ver)."; exit 1; fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
curl -fsSL --retry 3 -o "$TMP/SHA256SUMS" "$BASE/SHA256SUMS"
check() { (cd "$TMP" && grep -E "  ($1)\$" SHA256SUMS | shasum -a 256 -c - >/dev/null) || { echo "Checksum mismatch for $1"; exit 1; }; }

echo "Downloading FluteBook…"
curl -fL --retry 3 --progress-bar -o "$TMP/FluteBook-macOS.zip" "$BASE/FluteBook-macOS.zip"
check "FluteBook-macOS.zip"

LIB="$HOME/Library/Application Support/FluteBook"
want="$(awk '$2 == "FluteLibrary.sqlite" {print $1}' "$TMP/SHA256SUMS")"
have=""
if [ -f "$LIB/FluteLibrary.sqlite" ] && [ -n "$want" ]; then
  echo "Checking the library you already have…"
  have="$(shasum -a 256 "$LIB/FluteLibrary.sqlite" | awk '{print $1}')"
fi
if [ -n "$want" ] && [ "$have" = "$want" ]; then
  echo "Library is up to date."
  NEED_LIBRARY=0
else
  NEED_LIBRARY=1
  echo "Downloading the music library (about 1.5 GB, in parts)…"
  parts="$(awk '{print $2}' "$TMP/SHA256SUMS" | grep '^FluteLibrary.tar.xz.part-' || true)"
  for part in $parts; do
    curl -fL --retry 3 --progress-bar -o "$TMP/$part" "$LIB_BASE/$part"
    check "$part"
  done
  cat "$TMP"/FluteLibrary.tar.xz.part-* > "$TMP/FluteLibrary.tar.xz"
  check "FluteLibrary.tar.xz"
fi

pkill -x FluteBook 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/FluteBook.app"
ditto -x -k "$TMP/FluteBook-macOS.zip" "$HOME/Applications"
xattr -dr com.apple.quarantine "$HOME/Applications/FluteBook.app" 2>/dev/null || true

if [ "$NEED_LIBRARY" = 1 ]; then
  echo "Unpacking the library…"
  mkdir -p "$LIB"
  tar -xJf "$TMP/FluteLibrary.tar.xz" -C "$TMP"
  mv -f "$TMP/FluteLibrary.sqlite" "$LIB/FluteLibrary.sqlite"
fi

echo "Installed: ~/Applications/FluteBook.app"
[ -n "${FLUTEBOOK_NO_OPEN:-}" ] || open "$HOME/Applications/FluteBook.app"
