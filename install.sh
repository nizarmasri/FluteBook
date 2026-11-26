#!/bin/bash
# Install FluteBook and its music library on this Mac:
#   curl -fsSL https://github.com/nizarmasri/FluteBook/releases/latest/download/install.sh | bash
set -euo pipefail
REPO="nizarmasri/FluteBook"
TAG="${1:-latest}"
if [ "$TAG" = "latest" ]; then BASE="https://github.com/$REPO/releases/latest/download"
else BASE="https://github.com/$REPO/releases/download/$TAG"; fi

ver="$(sw_vers -productVersion)"
if [ "${ver%%.*}" -lt 15 ]; then echo "FluteBook needs macOS 15 or later (this Mac has $ver)."; exit 1; fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
echo "Downloading FluteBook…"
curl -fL --retry 3 --progress-bar -o "$TMP/FluteBook-macOS.zip" "$BASE/FluteBook-macOS.zip"
curl -fsSL -o "$TMP/SHA256SUMS" "$BASE/SHA256SUMS"
echo "Downloading the music library (about 1.5 GB, in parts)…"
for part in $(awk '{print $2}' "$TMP/SHA256SUMS" | grep '^FluteLibrary.tar.xz.part-'); do
  curl -fL --retry 3 --progress-bar -o "$TMP/$part" "$BASE/$part"
done
cat "$TMP"/FluteLibrary.tar.xz.part-* > "$TMP/FluteLibrary.tar.xz"
(cd "$TMP" && shasum -a 256 -c SHA256SUMS)

pkill -x FluteBook 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/FluteBook.app"
ditto -x -k "$TMP/FluteBook-macOS.zip" "$HOME/Applications"
xattr -dr com.apple.quarantine "$HOME/Applications/FluteBook.app" 2>/dev/null || true

echo "Unpacking the library…"
LIB="$HOME/Library/Application Support/FluteBook"
mkdir -p "$LIB"
tar -xJf "$TMP/FluteLibrary.tar.xz" -C "$TMP"
mv -f "$TMP/FluteLibrary.sqlite" "$LIB/FluteLibrary.sqlite"

echo "Installed: ~/Applications/FluteBook.app"
[ -n "${FLUTEBOOK_NO_OPEN:-}" ] || open "$HOME/Applications/FluteBook.app"
