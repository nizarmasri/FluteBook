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

cd "$DIST"
if [[ -n "${WITH_LIBRARY:-}" ]]; then
  # New library: compress, split into ~400 MB parts (large single uploads time out), record checksums.
  # Upload the parts to a release and put its tag in scripts/library.tag.
  echo "compressing the library…"
  tar -cf - -C "${LIBRARY:h}" "${LIBRARY:t}" | xz -T0 -6 > FluteLibrary.tar.xz
  rm -f FluteLibrary.tar.xz.part-*(N)
  split -b 400m FluteLibrary.tar.xz FluteLibrary.tar.xz.part-
  { shasum -a 256 FluteLibrary.tar.xz.part-* FluteLibrary.tar.xz; shasum -a 256 "$LIBRARY" | awk '{print $1"  FluteLibrary.sqlite"}'; } \
    > "$ROOT/scripts/library.sha256"
fi
# app checksum + the library's (install.sh skips the library download when the local copy already matches)
{ shasum -a 256 FluteBook-macOS.zip; cat "$ROOT/scripts/library.sha256"; } > SHA256SUMS
sed "s/^LIBRARY_TAG=.*/LIBRARY_TAG=\"$(<"$ROOT/scripts/library.tag")\"     # the release that carries the library parts/" \
  "$ROOT/install.sh" > "$DIST/install.sh"
ls -la "$DIST"
