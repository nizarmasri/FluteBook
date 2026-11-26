#!/bin/bash
# Installer tests: runs install.sh against a local GitHub-like server (redirects, byte ranges, 416) that
# serves the real release files from dist/ and injects faults. No internet traffic; uses a throwaway HOME
# and a stubbed pkill, so the installed app and library on this Mac are never touched.
#
# Needs dist/ from a release build that includes the library parts:
#   WITH_LIBRARY=1 ./scripts/make-release.sh      (or copy the parts from the library release into dist/)
# Takes about 6 minutes and up to ~4 GB of temporary disk space.
set -u
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIST=$REPO_ROOT/dist; INSTALLER=$REPO_ROOT/install.sh; HERE=$REPO_ROOT/scripts/installer-test
REAL_LIB="$HOME/Library/Application Support/FluteBook/FluteLibrary.sqlite"
for f in FluteBook-macOS.zip SHA256SUMS; do [ -f $DIST/$f ] || { echo "missing dist/$f (build a release first)"; exit 2; }; done
PARTS=$(awk '{print $2}' $DIST/SHA256SUMS | grep '^FluteLibrary\.tar\.xz\.part-')
for f in $PARTS; do [ -f $DIST/$f ] || { echo "missing dist/$f (see the header of this script)"; exit 2; }; done
T=$(mktemp -d -t flutebook-installer-test); trap 'kill ${SERVER:-} 2>/dev/null; rm -rf "$T"' EXIT
WANT_DB=$(awk '$2=="FluteLibrary.sqlite"{print $1}' $DIST/SHA256SUMS)
WANT_ZIP=$(awk '$2=="FluteBook-macOS.zip"{print $1}' $DIST/SHA256SUMS)
WANT_VER=$(unzip -p $DIST/FluteBook-macOS.zip FluteBook.app/Contents/Info.plist | plutil -extract CFBundleShortVersionString raw -)
mkdir -p $T/root $T/stubs; printf '#!/bin/sh\nexit 0\n' > $T/stubs/pkill; chmod +x $T/stubs/pkill
for f in FluteBook-macOS.zip SHA256SUMS $PARTS; do ln -sf $DIST/$f $T/root/$f; done
pass=0; fail=0
ok() { echo "  PASS $*"; pass=$((pass+1)); }
bad() { echo "  FAIL $*"; fail=$((fail+1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

serve() {   # serve FAULTS_JSON
  echo "$1" > $T/faults.json; : > $T/requests.log; rm -f $T/port
  python3 $HERE/server.py $T/root $T/faults.json $T/requests.log $T/port & SERVER=$!
  for _ in $(seq 50); do [ -s $T/port ] && break; sleep 0.1; done
  PORT=$(cat $T/port)
}
stop() { kill $SERVER 2>/dev/null; wait $SERVER 2>/dev/null; }
install() {  # install HOME LOGFILE  -> sets RC
  env HOME="$1" PATH="$T/stubs:$PATH" FLUTEBOOK_NO_OPEN=1 FLUTEBOOK_STALL_SECONDS=3 \
    FLUTEBOOK_RELEASE_URL="http://127.0.0.1:$PORT/rel" FLUTEBOOK_LIBRARY_URL="http://127.0.0.1:$PORT/lib" \
    bash "$INSTALLER" > "$2" 2>&1
  RC=$?
}
reqs() { python3 -c "import json,sys; [print(r['name'][-14:], r.get('status'), r.get('start',0), r['action']) for r in map(json.loads, open('$T/requests.log'))]"; }
appver() { plutil -extract CFBundleShortVersionString raw "$1/Applications/FluteBook.app/Contents/Info.plist" 2>/dev/null; }

echo "A. Fresh install; drops on the app and two parts, a corrupted part, a stalled part"
H=$T/homeA; rm -rf $H; mkdir -p $H
serve '{"FluteBook-macOS.zip":["drop:3000000"],
        "FluteLibrary.tar.xz.part-aa":["drop:50000000"],
        "FluteLibrary.tar.xz.part-ab":["drop:10000000","drop:120000000"],
        "FluteLibrary.tar.xz.part-ac":["corrupt"],
        "FluteLibrary.tar.xz.part-ad":["stall:5000000:20"]}'
time install $H $T/logA.txt; stop
reqs | sed 's/^/    /'
tr '\r' '\n' < $T/logA.txt | grep -avE '^[#=O -]*$|%' | sed 's/^/    | /'
check "installer exit 0 (got $RC)" '[ $RC -eq 0 ]'
check "library checksum matches" '[ "$(shasum -a 256 "$H/Library/Application Support/FluteBook/FluteLibrary.sqlite" | cut -d" " -f1)" = "$WANT_DB" ]'
check "app $WANT_VER installed" '[ "$(appver $H)" = "$WANT_VER" ]'
check "app signature valid" 'codesign --verify --strict --deep "$H/Applications/FluteBook.app" 2>/dev/null'
check "download cache cleaned up" '[ ! -e "$H/Library/Caches/FluteBook-install" ]'
check "no staging left" '[ ! -e "$H/Library/Application Support/FluteBook/.incoming" ]'
check "resumed with byte ranges (>=5)" '[ $(grep -c "\"status\": 206" $T/requests.log) -ge 5 ]'
check "corrupted part re-fetched from 0" '[ $(grep -c "part-ac.*\"start\": 0" $T/requests.log) -ge 2 ]'
rm -rf $H

echo "B. Installer killed mid-library, rerun resumes; a cached part damaged in between is re-fetched"
H=$T/homeB; rm -rf $H; mkdir -p $H
serve '{"FluteLibrary.tar.xz.part-ab":["slow:25000000"]}'
env HOME="$H" PATH="$T/stubs:$PATH" FLUTEBOOK_NO_OPEN=1 FLUTEBOOK_RELEASE_URL="http://127.0.0.1:$PORT/rel" \
  FLUTEBOOK_LIBRARY_URL="http://127.0.0.1:$PORT/lib" bash "$INSTALLER" > $T/logB1.txt 2>&1 & IPID=$!
for _ in $(seq 200); do grep -q "part-ab" $T/requests.log && break; sleep 0.2; done; sleep 4
pkill -P $IPID; kill $IPID; wait $IPID 2>/dev/null; stop
C="$H/Library/Caches/FluteBook-install"
ls -l "$C" | sed 's/^/    /'
AB=$(ls "$C" | grep part-ab); AB_SIZE=$(stat -f %z "$C/$AB")
check "partial part-ab kept in cache ($AB_SIZE bytes)" '[ "$AB_SIZE" -gt 0 ] && [ "$AB_SIZE" -lt 419430400 ]'
AA=$(ls "$C" | grep part-aa)
printf '\xff' | dd of="$C/$AA" bs=1 seek=1000 conv=notrunc 2>/dev/null   # same size, wrong content
check "nothing installed yet after the kill" '[ ! -e "$H/Applications/FluteBook.app" ]'
serve '{}'
install $H $T/logB2.txt; stop
reqs | sed 's/^/    /'
check "rerun exit 0 (got $RC)" '[ $RC -eq 0 ]'
check "app zip not downloaded again" '! grep -q "macOS.zip" $T/requests.log'
check "part-ab resumed from $AB_SIZE" 'grep -q "part-ab.*\"start\": $AB_SIZE" $T/requests.log'
check "damaged part-aa: 416 then re-fetched" 'grep -q "part-aa.*416" $T/requests.log && grep -q "part-aa.*\"status\": 200" $T/requests.log'
check "library checksum matches" '[ "$(shasum -a 256 "$H/Library/Application Support/FluteBook/FluteLibrary.sqlite" | cut -d" " -f1)" = "$WANT_DB" ]'
check "app $WANT_VER installed" '[ "$(appver $H)" = "$WANT_VER" ]'
rm -rf $H

if [ -f "$REAL_LIB" ] && [ "$(shasum -a 256 "$REAL_LIB" | cut -d" " -f1)" = "$WANT_DB" ]; then
  echo "C. Update with the current library: stale cache file removed, partial app download resumed, old app replaced"
  H=$T/homeC; rm -rf $H; mkdir -p "$H/Library/Application Support/FluteBook" "$H/Library/Caches/FluteBook-install" "$H/Applications/FluteBook.app"
  ln "$REAL_LIB" "$H/Library/Application Support/FluteBook/FluteLibrary.sqlite"
  echo old > "$H/Applications/FluteBook.app/marker"
  head -c 1000000 /dev/urandom > "$H/Library/Caches/FluteBook-install/0123456789abcdef-FluteBook-macOS.zip"
  head -c 5000000 $DIST/FluteBook-macOS.zip > "$H/Library/Caches/FluteBook-install/${WANT_ZIP:0:16}-FluteBook-macOS.zip"
  serve '{}'
  install $H $T/logC.txt; stop
  reqs | sed 's/^/    /'; grep -a "Library\|Installed" $T/logC.txt | sed 's/^/    | /'
  check "exit 0 (got $RC)" '[ $RC -eq 0 ]'
  check "app zip resumed from 5000000" 'grep -q "macOS.zip.*\"start\": 5000000" $T/requests.log'
  check "library not downloaded" '! grep -q part- $T/requests.log'
  check "said library up to date" 'grep -q "Library is up to date" $T/logC.txt'
  check "old app replaced" '[ ! -e "$H/Applications/FluteBook.app/marker" ] && [ "$(appver $H)" = "$WANT_VER" ]'
  check "library file untouched (same inode)" '[ "$(stat -f %i "$H/Library/Application Support/FluteBook/FluteLibrary.sqlite")" = "$(stat -f %i "$REAL_LIB")" ]'
  check "cache cleaned up" '[ ! -e "$H/Library/Caches/FluteBook-install" ]'
  rm -rf $H
else echo "C. skipped: needs this Mac's installed library to match dist/SHA256SUMS"; fi

echo "D. Server keeps failing: installer gives up with a clear message and leaves the installed app alone"
H=$T/homeD; rm -rf $H; mkdir -p "$H/Applications/FluteBook.app"; echo old > "$H/Applications/FluteBook.app/marker"
serve '{"FluteBook-macOS.zip":["404","404","404","404","404","404","404","404"]}'
time install $H $T/logD.txt; stop
grep -av "^ *$" $T/logD.txt | tail -3 | sed 's/^/    | /'
check "non-zero exit (got $RC)" '[ $RC -ne 0 ]'
check "tells you to run it again" 'grep -q "run the same command again" $T/logD.txt'
check "installed app untouched" '[ -e "$H/Applications/FluteBook.app/marker" ]'
rm -rf $H

echo; echo "passed $pass, failed $fail"; [ $fail -eq 0 ]
