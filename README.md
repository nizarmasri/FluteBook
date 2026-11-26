# FluteBook

A personal Mac app for flutists: a ~437,000-piece searchable library (playable scores from the MuseScore community
via PDMX and The Session, plus classical PDFs via IMSLP), engraved with Verovio, that plays along, turns its own pages,
follows you through the microphone, and shows fingerings.

## Install (any Mac with macOS 15 or later, Apple Silicon or Intel)
```sh
curl -fsSL https://github.com/nizarmasri/FluteBook/releases/latest/download/install.sh | bash
```
Run the same command again to update: it only downloads the app when your library is already current.
This downloads the app and the music library (about 1.5 GB, unpacked to 2.1 GB), installs the app in ~/Applications and the
library in ~/Library/Application Support/FluteBook, then opens FluteBook. Or download the files from the latest release yourself.

## Use
- **Search** anything: title, composer, tune name, catalogue number (`bwv 1013`, `andersen op 30`). Typos are fine.
- **Play to search**: press the mic next to the search field and play the opening of a tune (any key; a wrong
  note is fine).
- **Playlists**: Playlists › New Playlist (⇧⌘N), then right-click any piece › Add to Playlist (or the playlist button
  on a piece). Drag to reorder. **Play All** plays straight through: when a piece ends, "Up next" counts down 5 s
  and the next one starts by itself, in Play or Follow mode. ⌥⌘→ / ⌥⌘← skip.
- **Open a piece** → Space to play (3 s get-ready + one-bar count-in). Pages turn by themselves (rolling two-page view):
  the next page is always already showing.
- **Follow** (L): FluteBook listens to you instead of playing; the cursor waits for you.
- ↺ (or R) goes back to the beginning; while playing it starts again from the top.
- ↑ ↓ tempo · T transpose · F fingering · [ ] loop · ← → or a Bluetooth pedal to turn pages · ⌘/ all shortcuts.
- **Settings**: the gear at the bottom of the sidebar (or ⌘,). Includes **Note names**: C D E or Do Re Mi.
- **IMSLP pieces**: "Get the PDF from IMSLP" opens IMSLP inside the app; accept their notice, click a file — FluteBook keeps it.
  In My Music, **Make playable** reads the notes from a PDF (Audiveris), marks bars to double-check, and shows the PDF alongside.
- **Import** MusicXML / MXL / ABC / MEI (⌘O or drag onto the window).
- Not in the library: tunes still under copyright that nobody shared openly (e.g. *Hedwig's Theme*, *Concerning
  Hobbits*); import your own files for those.

## Build
```sh
scripts/make-release.sh    # universal app + compressed library in dist/ (for a GitHub release)
scripts/build-library.sh   # resumable; writes ~/Library/Application Support/FluteBook/FluteLibrary.sqlite
scripts/build-app.sh       # Release build, signs with scripts/.signing-identity, installs ~/Applications/FluteBook.app
```
Requirements: Xcode 26+, XcodeGen, uv, ffmpeg (tests only), tools/Audiveris.app (PDF conversion).

## Layout
- `builder/` — Python: sources (PDMX, The Session, IMSLP), flute-line extraction, normalisation, index. `uv run pytest`.
- `app/` — SwiftPM `FluteCore` (pitch detection, score following, timemap) + `FluteEngine` (Verovio, SQLite, audio) +
  SwiftUI app (`FluteBookApp/`, XcodeGen `project.yml`). `swift test`; `swift run -c release selftest <library> 2000`.
- `scripts/drive.py` — silent automation client (launch in background, send commands, capture the window only).
- `docs/` — design, data sources & licences, QA log.
