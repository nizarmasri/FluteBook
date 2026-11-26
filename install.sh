#!/bin/bash
# Install or update FluteBook and its music library on this Mac:
#   curl -fsSL https://github.com/nizarmasri/FluteBook/releases/latest/download/install.sh | bash
# Updating only downloads the app when the library you have is already current.
# Downloads resume: if the connection drops, run the same command again and it picks up where it stopped.
set -euo pipefail
REPO="nizarmasri/FluteBook"
TAG="${1:-latest}"
LIBRARY_TAG="v1.0.0"     # the release that carries the library parts
if [ "$TAG" = "latest" ]; then BASE="https://github.com/$REPO/releases/latest/download"
else BASE="https://github.com/$REPO/releases/download/$TAG"; fi
LIB_BASE="https://github.com/$REPO/releases/download/$LIBRARY_TAG"
BASE="${FLUTEBOOK_RELEASE_URL:-$BASE}"            # overrides are for testing the installer
LIB_BASE="${FLUTEBOOK_LIBRARY_URL:-$LIB_BASE}"
STALL_SECONDS="${FLUTEBOOK_STALL_SECONDS:-60}"

ver="$(sw_vers -productVersion)"
if [ "${ver%%.*}" -lt 15 ]; then echo "FluteBook needs macOS 15 or later (this Mac has $ver)."; exit 1; fi

APPS="$HOME/Applications"
LIB="$HOME/Library/Application Support/FluteBook"
CACHE="$HOME/Library/Caches/FluteBook-install"   # kept until the install succeeds, so a rerun resumes
mkdir -p "$CACHE"
curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 -o "$CACHE/SHA256SUMS" "$BASE/SHA256SUMS"

sum_of() { awk -v n="$1" '$2 == n {print $1}' "$CACHE/SHA256SUMS"; }
sha() { shasum -a 256 "$1" | awk '{print $1}'; }
size_of() { stat -f %z "$1" 2>/dev/null || echo 0; }
# Cached files carry their checksum in the name, so a file from another release is never mistaken for this one.
cached() { local h; h="$(sum_of "$1")"; echo "$CACHE/${h:0:16}-$1"; }

# Drop leftovers that this release doesn't use.
keep=" SHA256SUMS "
while read -r h n; do keep+=" ${h:0:16}-$n "; done < "$CACHE/SHA256SUMS"
for f in "$CACHE"/*; do b="${f##*/}"; [[ "$keep" == *" $b "* ]] || rm -rf "$f"; done

# fetch NAME URL: downloads into the cache, resuming through dropped or stalled connections.
# The checksum decides when a file is done; a complete but wrong file is downloaded again.
fetch() {
  local name="$1" url="$2" want out before rc stuck=0
  want="$(sum_of "$name")"
  [ -n "$want" ] || { echo "SHA256SUMS has no entry for $name."; exit 1; }
  out="$(cached "$name")"
  if [ -s "$out" ] && [ "$(sha "$out")" = "$want" ]; then return 0; fi
  while :; do
    before="$(size_of "$out")"
    rc=0
    curl -fL --progress-bar --connect-timeout 20 --speed-limit 2048 --speed-time "$STALL_SECONDS" \
      -C - -o "$out" "$url" || rc=$?
    if [ "$rc" -eq 0 ]; then
      [ "$(sha "$out")" = "$want" ] && return 0
      echo "$name didn't match its checksum; downloading it again."
      rm -f "$out"
      stuck=$((stuck + 1))
    else
      [ "$rc" -eq 33 ] && rm -f "$out"     # the server can't resume this file: start it over
      if [ "$(size_of "$out")" -gt "$before" ]; then stuck=0; else stuck=$((stuck + 1)); fi
      echo "Connection interrupted (curl error $rc); resuming…"
    fi
    if [ "$stuck" -ge 6 ]; then
      echo "Couldn't download $name. Check the internet connection and run the same command again;"
      echo "it picks up where it stopped."
      exit 1
    fi
    sleep $((stuck * 5 + 2))
  done
}

echo "Downloading FluteBook…"
fetch FluteBook-macOS.zip "$BASE/FluteBook-macOS.zip"

want_db="$(sum_of FluteLibrary.sqlite)"
have_db=""
if [ -f "$LIB/FluteLibrary.sqlite" ] && [ -n "$want_db" ]; then
  echo "Checking the library you already have…"
  have_db="$(sha "$LIB/FluteLibrary.sqlite")"
fi
STAGE="$LIB/.incoming"
if [ -n "$want_db" ] && [ "$have_db" = "$want_db" ]; then
  echo "Library is up to date."
  NEED_LIBRARY=0
else
  NEED_LIBRARY=1
  parts="$(awk '{print $2}' "$CACHE/SHA256SUMS" | grep '^FluteLibrary\.tar\.xz\.part-' | sort || true)"
  [ -n "$parts" ] || { echo "SHA256SUMS doesn't list the library."; exit 1; }
  # room for the rest of the download (1.6 GB) plus the unpacked library (2.2 GB)
  free_kb="$(df -Pk "$HOME" | awk 'NR == 2 {print $4}')"
  have_kb="$(du -sk "$CACHE" | awk '{print $1}')"
  if [ "$free_kb" -lt $((4000000 - have_kb)) ]; then
    echo "Installing the library needs about 4 GB of free disk space (2.2 GB once installed)."; exit 1
  fi
  n="$(echo "$parts" | wc -l | tr -d ' ')"; i=0
  echo "Downloading the music library (about 1.5 GB in $n parts)…"
  for part in $parts; do
    i=$((i + 1)); echo "Part $i of $n"
    fetch "$part" "$LIB_BASE/$part"
  done
  echo "Unpacking the library…"
  rm -rf "$STAGE"; mkdir -p "$STAGE"
  for part in $parts; do cat "$(cached "$part")"; done | tar -xJf - -C "$STAGE"
  if [ -n "$want_db" ] && [ "$(sha "$STAGE/FluteLibrary.sqlite")" != "$want_db" ]; then
    rm -rf "$STAGE"; echo "The unpacked library didn't match its checksum."; exit 1
  fi
fi

# Everything is downloaded and checked; only now replace what's installed.
rm -rf "$CACHE/app"
ditto -x -k "$(cached FluteBook-macOS.zip)" "$CACHE/app"
pkill -x FluteBook 2>/dev/null || true
mkdir -p "$APPS"
rm -rf "$APPS/FluteBook.app"
mv "$CACHE/app/FluteBook.app" "$APPS/FluteBook.app"
xattr -dr com.apple.quarantine "$APPS/FluteBook.app" 2>/dev/null || true
if [ "$NEED_LIBRARY" = 1 ]; then
  mv -f "$STAGE/FluteLibrary.sqlite" "$LIB/FluteLibrary.sqlite"
  rm -rf "$STAGE"
fi
rm -rf "$CACHE"

echo "Installed: ~/Applications/FluteBook.app"
[ -n "${FLUTEBOOK_NO_OPEN:-}" ] || open "$APPS/FluteBook.app"
