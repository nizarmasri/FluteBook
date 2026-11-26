#!/bin/zsh
# Build the downloadable release: a universal (Apple Silicon + Intel) signed app and the compressed music library.
#   scripts/make-release.sh            -> dist/FluteBook-macOS.zip, dist/FluteLibrary.tar.xz, dist/SHA256SUMS
set -euo pipefail
ROOT="${0:A:h:h}"
DIST="$ROOT/dist"
LIBRARY="${LIBRARY:-$HOME/Library/Application Support/FluteBook/FluteLibrary.sqlite}"
if [[ -z "${SIGN_IDENTITY:-}" && -f "$ROOT/scripts/.signing-identity" ]]; then SIGN_IDENTITY="$(<"$ROOT/scripts/.signing-identity")"; fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
mkdir -p "$DIST"

cd "$ROOT/app"
xcodegen generate >/dev/null
xcodebuild -project FluteBook.xcodeproj -scheme FluteBook -configuration Release -derivedDataPath build/universal \
  -destination 'generic/platform=macOS' ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build \
  | grep -E "error:|BUILD" | sort -u
APP="$ROOT/app/build/universal/Build/Products/Release/FluteBook.app"
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"
echo "app: $(lipo -archs "$APP/Contents/MacOS/FluteBook")"
rm -f "$DIST/FluteBook-macOS.zip"
ditto -c -k --keepParent "$APP" "$DIST/FluteBook-macOS.zip"

echo "compressing the library…"
tar -cf - -C "${LIBRARY:h}" "${LIBRARY:t}" | xz -T0 -6 > "$DIST/FluteLibrary.tar.xz"

cd "$DIST"
# GitHub uploads of very large files time out easily: ship the library in ~400 MB parts (install.sh joins them)
rm -f FluteLibrary.tar.xz.part-*(N)
split -b 400m FluteLibrary.tar.xz FluteLibrary.tar.xz.part-
shasum -a 256 FluteBook-macOS.zip FluteLibrary.tar.xz.part-* FluteLibrary.tar.xz > SHA256SUMS
cp "$ROOT/install.sh" "$DIST/install.sh"
ls -la "$DIST"
