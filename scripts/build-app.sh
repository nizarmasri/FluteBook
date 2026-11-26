#!/bin/zsh
# Build FluteBook.app (Release), sign it with a stable identity (keeps the microphone grant across
# rebuilds) and install it to ~/Applications.
set -euo pipefail
ROOT="${0:A:h:h}"
cd "$ROOT/app"

if [[ -z "${SIGN_IDENTITY:-}" && -f "$ROOT/scripts/.signing-identity" ]]; then
  SIGN_IDENTITY="$(<"$ROOT/scripts/.signing-identity")"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
DEST="$HOME/Applications/FluteBook.app"

xcodegen generate >/dev/null
xcodebuild -project FluteBook.xcodeproj -scheme FluteBook -configuration Release -derivedDataPath build/release \
  -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY=- build | grep -E "error:|BUILD" | sort -u
APP="$ROOT/app/build/release/Build/Products/Release/FluteBook.app"

codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"

mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "$APP" "$DEST"
echo "Built and installed: $DEST (signed with: $SIGN_IDENTITY)"
