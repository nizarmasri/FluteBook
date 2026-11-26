<div align="center">

<img src="app/FluteBookApp/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png" width="168" alt="FluteBook app icon: an open book of sheet music with a silver flute lying across it">

# FluteBook

### Flute sheet music that plays along, turns its own pages, and listens to you.

**A free Mac app for flutists.** 436,844 pieces in one instantly searchable library, 167,230 of them fully playable scores.
Hear any piece with its accompaniment, practise hands-free with automatic page turns, and switch on Follow mode to let the score follow *your* playing through the microphone.

[![Download for macOS](https://img.shields.io/badge/Download-for%20macOS-0F766E?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/nizarmasri/FluteBook/releases/latest)

[![Latest release](https://img.shields.io/github/v/release/nizarmasri/FluteBook?label=release&color=0F766E)](https://github.com/nizarmasri/FluteBook/releases/latest)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-111214?logo=apple)
![Apple Silicon and Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-111214)
![Library](https://img.shields.io/badge/library-436%2C844%20pieces-0F766E)
![Price](https://img.shields.io/badge/price-free-0F766E)

[Features](#features) · [Install](#install) · [Shortcuts](#keyboard-shortcuts) · [Content & licensing](#content-sources-and-licensing) · [FAQ](#faq) · [Build from source](#build-from-source)

<br>

<img src="docs/assets/screenshot-score.png" width="900" alt="FluteBook showing Mozart's Flute Concerto in G major as a two-page spread, with the current bar highlighted and the transport bar: play, restart, tempo, Play/Follow and key">

</div>

---

## Why FluteBook?

Most sheet-music apps are PDF readers. FluteBook is a **practice partner built for the flute**. It was designed for the moment you're actually playing: a metre from the screen with both hands on the instrument.

- 🎼 **Everything in one place.** Études, sonatas, concertos, Irish reels, hymns, carols and folk songs, searchable in milliseconds.
- 🎧 **Hear it before you play it.** Every playable score sounds, with its piano or ensemble accompaniment where the score has one.
- 📖 **Never reach for the screen.** Pages turn by themselves, the next page is always already showing, and Bluetooth pedals just work.
- 🎤 **It listens.** In Follow mode the cursor waits for you, keeps up with your tempo and turns pages as you play.
- 🎶 **Made for flutists.** Every line sits in the flute's range, with one-key transposition and a fingering chart for every note.
- 🔒 **Private and offline.** No account, no subscription, no ads, no tracking. The library lives on your Mac.

---

## Features

### 🔎 A library of 436,844 pieces, searchable as you type

<img src="docs/assets/screenshot-search.png" width="900" alt="FluteBook search results for 'mozart flute': playable scores and IMSLP PDFs, each row showing composer, category, accompaniment, difficulty, key and length">

- **167,230 playable, engraved scores** you can hear, loop, transpose and follow, plus **the IMSLP catalogue of about 270,000 classical works**, each a click away from its scores and parts.
- **Search anything:** title, composer, alternate tune names or catalogue numbers (`bwv 1013`, `k 313`, `andersen op 30`). Results appear as you type, and typos are fine.
- **Every result tells you what you need:** composer, category, difficulty (1 to 5), key, length, "with accompaniment" and how many versions exist.
- **Browse by category**, sorted by *most popular*, *A–Z* or *easiest first*:
  Flute Repertoire · Études & Exercises · Classical · Folk & Trad · Hymns & Sacred · Christmas · Jazz & Ragtime · and more.
- **Continue** picks up where you left off, and **Favorites** (⌘D) keeps your pieces one click away.
- **Several versions of a work** (different editions and arrangements) are merged into one entry, and you can switch between them under ⋯ › Versions.

### 🎵 Play to search: find a tune by playing it

Can't remember what it's called? Press the microphone next to the search field and **play the first few notes on your flute**. FluteBook shows *Tunes that start like this* in about half a second. Any key works, and a wrong note won't throw it off.

### ▶️ Play along

- **Clear playback** of the flute line, with **accompaniment** (83,883 pieces include a piano or ensemble part), a **metronome**, and a **flute-part switch**: mute the flute and play it yourself over the accompaniment.
- **A gentle start:** a get-ready countdown (up to 5 s) and a visual count-in of 1–2 bars, so you have time to lift the flute.
- **Tempo from 25% to 200%** (↑ ↓ in 5% steps), shown as both ♩ = BPM and a percentage.
- **↺ Restart** next to Play (or **R**) jumps back to the first bar. While the music is playing, it starts again from the top, with the get-ready count.
- **A–B loop** with `[` and `]`. The loop breathes for one beat before it restarts.
- A **moving cursor and bar highlight** show exactly where you are.

### 📖 Pages that turn themselves

- **Rolling two-page view:** when the music reaches the right-hand page, the left-hand page quietly becomes the next one. **The next notes are always already on screen**, so you never wait for a page turn.
- Prefer something else? Switch to **one page** or **continuous scroll**, which keeps the current line in the upper third.
- **Bluetooth page-turn pedals** work out of the box, and so do ← → and Page Up/Down.
- The score fills the window, and the controls fade away while the music runs.

### 🎤 Follow mode: the score follows you

Press **L** and FluteBook stops playing and starts **listening**. Play at your own pace, slower or faster, with pauses to breathe. The cursor follows you note by note and turns pages as you go, and a wrong note won't throw it off. A sensitivity setting adapts it to a quiet room or to soft playing.

Microphone audio is analysed live on your Mac and is **never recorded or sent anywhere**.

### 🎶 Made for the flute

<img src="docs/assets/screenshot-fingering.png" width="900" alt="FluteBook with the fingering panel open beside the score, showing the Boehm fingering for the selected C6">

- **Every line is already in the flute's range.** The library places each melody in B3–C7 (preferring D4–A6), and any notes that still fall outside the range are flagged.
- **Transpose** by semitone or octave (**T**). The key panel shows the piece's range and whether every note is playable on the flute.
- **Fingering chart** (**F**): Boehm fingerings from low B to high D, including thumb B♭ and trill alternates. It shows the current note as you play, or you can click any note to see how to finger it.
- **Your note names:** C D E or **Do Re Mi** (Settings › Note names). The fingering panel, keys, ranges and Play to search all follow your choice, so A shows as La and B♭ major as Si♭ major.
- **No judgement.** There are no wrong-note marks and no scores. FluteBook is a practice companion, not an exam.

### 📋 Playlists for practice and performance

<img src="docs/assets/screenshot-playlist.png" width="900" alt="A FluteBook playlist called Spring recital with five pieces, their difficulty and length, and a Play All button">

- Build a **practice list** or a **concert set** (⇧⌘N), add pieces from anywhere with a right-click, and drag to reorder.
- **Play All** runs hands-free: when a piece ends, an *Up next* card counts down 5 seconds and the next piece starts with its own get-ready and count-in.
- **Follow All** does the same in Follow mode, so you can practise a full programme without touching the Mac. Use ⌥⌘← / ⌥⌘→ to skip.

### 🏛️ IMSLP, built in

- The **IMSLP catalogue is searchable alongside everything else**. Flute works list their scores and parts with flute editions first, and typeset editions before scans.
- **Get the PDF from IMSLP** opens IMSLP's own website inside FluteBook. You accept IMSLP's notice and choose a file, and FluteBook keeps it in **My Music**.
- PDFs open in the same **rolling two-page reader**, with **timed page turns** (seconds per page) and pedal support.
- Playable pieces that IMSLP also holds link straight to **Score PDFs on IMSLP**.

### 🧩 Bring your own music *(advanced)*

- **Import** MusicXML, MXL, ABC or MEI files (⌘O, or drag them onto the window). They become playable, followable pieces in My Music.
- **Make playable** reads the notes from a PDF using optical music recognition. Bars that need a second look are marked in orange, and **Compare with PDF** shows the original alongside.

> These two features use the open-source library builder in this repository: Python via [uv](https://docs.astral.sh/uv/), plus [Audiveris](https://github.com/Audiveris/audiveris) for PDFs. Clone the repo, then point **Settings › Library › Builder folder** at its `builder/` directory. Adding a PDF to My Music just to read it needs nothing extra.

### 🌗 Designed for the music stand

- A warm-paper score with a single calm accent colour. **Dark mode** recolours the notation too, and you can follow the system, light or dark.
- **Keyboard-first:** every common action is one key away (see the [shortcuts](#keyboard-shortcuts)).
- **Settings one click away:** the gear at the bottom of the sidebar (or ⌘,) sets the get-ready time, count-in, Follow sensitivity, appearance, default score view and note names.
- **Fast:** search results arrive as you type and a score opens in a fraction of a second, even with 436,844 pieces on disk.

<img src="docs/assets/screenshot-dark.png" width="900" alt="Debussy's Syrinx in FluteBook's dark mode, with the notation recoloured light-on-dark">

---

## Install

**On any Mac running macOS 15 Sequoia or later (Apple Silicon or Intel), paste this into Terminal:**

```sh
curl -fsSL https://github.com/nizarmasri/FluteBook/releases/latest/download/install.sh | bash
```

The installer:
1. downloads the app (about 15 MB) and, unless you already have the current library, the music library (about 1.5 GB, in four parts),
2. verifies every file against the published `SHA256SUMS`,
3. installs **FluteBook.app** in `~/Applications` and the library (2.1 GB unpacked) in `~/Library/Application Support/FluteBook`,
4. and opens FluteBook.

**To update, run the same command again.** When your library is already current, only the app is downloaded.

**On a slow or unreliable connection**, the installer rides out dropped and stalled transfers by resuming where they stopped. If it does give up, run the same command again: finished parts are kept (in `~/Library/Caches/FluteBook-install`), so nothing is downloaded twice. Your installed app isn't touched until everything has downloaded and checked out.

<details>
<summary><b>Manual install</b></summary>

1. Download `FluteBook-macOS.zip` from the [latest release](https://github.com/nizarmasri/FluteBook/releases/latest), and every `FluteLibrary.tar.xz.part-*` file from the [library release (v1.0.0)](https://github.com/nizarmasri/FluteBook/releases/tag/v1.0.0).
2. Unzip the app into `~/Applications`.
3. Unpack the library:
   ```sh
   mkdir -p ~/Library/Application\ Support/FluteBook
   cat FluteLibrary.tar.xz.part-* | tar -xJf - -C ~/Library/Application\ Support/FluteBook/
   ```
4. If macOS says the app can't be checked for malicious software, run:
   ```sh
   xattr -dr com.apple.quarantine ~/Applications/FluteBook.app
   ```
</details>

<details>
<summary><b>Update or uninstall</b></summary>

- **Update:** run the install command again. If your library is current, only the app (about 15 MB) is downloaded. Your favorites, playlists, settings and saved PDFs are kept.
- **Uninstall:** quit FluteBook, then delete the app and the library:
  ```sh
  rm -rf ~/Applications/FluteBook.app
  rm -f ~/Library/Application\ Support/FluteBook/FluteLibrary.sqlite
  ```
  To also remove your favorites, playlists and saved PDFs, delete the whole `~/Library/Application Support/FluteBook` folder.
</details>

**Requirements:** macOS 15 or later · about 2.2 GB of free disk space (plus 1.5 GB temporarily while installing) · a microphone for Follow mode and Play to search (the built-in one works well).

---

## Keyboard shortcuts

FluteBook is built to be used with your hands on the flute. Single-key shortcuts never fire while you're typing in a text field.

| Key | Action |
|---|---|
| <kbd>Space</kbd> | Play / pause (in Follow mode: start listening) |
| <kbd>←</kbd> <kbd>→</kbd> · pedal | Previous / next page |
| <kbd>↑</kbd> <kbd>↓</kbd> | Faster / slower (5%) |
| <kbd>L</kbd> | Switch between Play and Follow |
| <kbd>T</kbd> | Transpose |
| <kbd>F</kbd> | Fingering chart |
| <kbd>R</kbd> | Back to the beginning (while playing: start again from the top) |
| <kbd>[</kbd> <kbd>]</kbd> | Loop start / end |
| <kbd>Esc</kbd> | Pause, then back to the library |
| <kbd>⌘F</kbd> · <kbd>⌘D</kbd> · <kbd>⌘O</kbd> | Search · Favorite · Import |
| <kbd>⌘+</kbd> <kbd>⌘−</kbd> | Bigger / smaller notes |
| <kbd>⇧⌘N</kbd> | New playlist |
| <kbd>⌥⌘→</kbd> <kbd>⌥⌘←</kbd> | Next / previous in playlist |
| <kbd>⌘,</kbd> | Settings |
| <kbd>⌘/</kbd> | Show all shortcuts |

---

## Content sources and licensing

**Every piece in FluteBook comes from public, openly licensed sources.** The library is assembled only from published open datasets that permit redistribution, and from catalogue information that IMSLP makes publicly available. Nothing is scraped from commercial publishers, subscription services or sites whose terms forbid it, and no sheet music is taken from behind a paywall. Each source is credited below under its own licence.

| Source | What FluteBook uses | Licence |
|---|---|---|
| [**PDMX**](https://zenodo.org/records/15571083): the Public Domain MusicXML dataset (2025) | 224,788 playable versions, drawn from scores that members of the MuseScore community published as **Public Domain** or **CC0** | Dataset: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Scores: Public Domain / CC0, as declared by their uploaders |
| [**The Session**](https://thesession.org) ([data](https://github.com/adactio/TheSession-data)) | 48,500 settings of traditional Irish and folk tunes | [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/) |
| [**IMSLP**](https://imslp.org), the Petrucci Music Library | Catalogue information only: work titles, composers and file listings | Publicly available metadata, retrieved through IMSLP's API |
| [**Woodwind Fingering Guide**](https://wfg.woodwind.org) | The basic Boehm-system flute fingering chart | © Timothy Reichard; credited with thanks |
| [**Verovio**](https://www.verovio.org) | Music engraving, built into the app | [LGPL-3.0](https://www.gnu.org/licenses/lgpl-3.0.html) |
| [**Audiveris**](https://github.com/Audiveris/audiveris) *(optional, not bundled)* | Optical music recognition for "Make playable" | [AGPL-3.0](https://www.gnu.org/licenses/agpl-3.0.html), run as a separate program |

**IMSLP files are never bundled or redistributed.** When you choose *Get the PDF from IMSLP*, FluteBook opens IMSLP's own website inside the app. You read and accept IMSLP's notice yourself, and the file comes directly from IMSLP to your Mac for your own use. FluteBook never automates or scrapes those downloads.

**About community uploads.** The Public Domain and CC0 status of PDMX scores was declared by the people who shared them on MuseScore, and the PDMX authors publish the dataset on that basis. A declaration can occasionally be mistaken, most often on arrangements of recent film, game and popular music, so the library data marks community uploads in those categories so that they can be identified. **Rights holders:** if you believe a piece should not be in the library, please [open an issue](https://github.com/nizarmasri/FluteBook/issues/new) naming the piece. It will be removed from the next library release.

The Session's data is shared under the ODbL, and its maintainer asks that it not be used to train AI models. Please respect that if you reuse the library.

Some music you may be looking for is still under copyright and has never been shared openly, so it isn't in the library. If you own a copy as MusicXML, MXL or ABC, you can [import it](#-bring-your-own-music-advanced) for your own practice.

---

## FAQ

<details>
<summary><b>Is FluteBook really free?</b></summary>

Yes. There is no price, subscription, account, in-app purchase or advertising. Download it from the [releases page](https://github.com/nizarmasri/FluteBook/releases/latest).
</details>

<details>
<summary><b>Does it work offline?</b></summary>

Yes. The whole library, search, playback, Follow mode and Play to search run entirely on your Mac. Only browsing IMSLP to download a PDF needs an internet connection.
</details>

<details>
<summary><b>Does it run on Intel Macs? On iPad, Windows or Linux?</b></summary>

FluteBook is a universal Mac app for both Apple Silicon and Intel, and needs macOS 15 or later. It isn't available for iPad, Windows or Linux.
</details>

<details>
<summary><b>Is the microphone recording me?</b></summary>

No. In Follow mode and Play to search, FluteBook analyses the pitch of what it hears in real time, on your Mac, and keeps nothing. No audio is saved or sent anywhere. macOS asks for permission the first time.
</details>

<details>
<summary><b>Why can't I find a particular film or pop tune?</b></summary>

The library contains only what has been shared through the open sources listed under [Content sources and licensing](#content-sources-and-licensing). Many modern film and pop scores are still under copyright, and nobody has shared them under an open licence. You can import your own MusicXML or ABC files instead.
</details>

<details>
<summary><b>Can I use it with a page-turn pedal?</b></summary>

Yes. Bluetooth page-turn pedals send arrow or Page Up/Down keys, and FluteBook responds to them out of the box, both in scores and in the PDF reader.
</details>

---

## Under the hood

- **Native macOS app** in Swift and SwiftUI. Scores are engraved by **Verovio** and drawn as live SVG, with a timemap that drives the cursor, the bar highlight and the page turns.
- **Audio:** AVAudioEngine samplers for the flute, the accompaniment and the metronome. A **YIN pitch detector** (Accelerate) and a **score follower** power Follow mode, and a transposition-invariant **melody index** of 272,000 openings powers Play to search.
- **Library:** a single SQLite database with **FTS5** full-text search and a trigram typo fallback. Search typically takes 10–50 ms, and a score loads in about 30 ms (median, release build).
- **Library builder** (Python): pulls each source, extracts the flute line or melody from full scores, places it in the flute's range, merges duplicate versions of a work, measures difficulty, and calculates performed length including repeats.
- **Tested:** a pytest suite for the builder, XCTest suites for the engine (pitch detection, score following, playback timing, search quality), plus automated end-to-end runs of the app. See [`docs/qa-log.md`](docs/qa-log.md).

## Build from source

```sh
scripts/build-app.sh       # Release build, signed with scripts/.signing-identity, installed to ~/Applications/FluteBook.app
scripts/build-library.sh   # resumable; writes ~/Library/Application Support/FluteBook/FluteLibrary.sqlite
scripts/make-release.sh    # universal app, SHA256SUMS and install.sh in dist/ (WITH_LIBRARY=1 also packs a new library)
```

**Requirements:** Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen), [uv](https://docs.astral.sh/uv/), ffmpeg (tests only), and `tools/Audiveris.app` (PDF conversion).
The app icon is drawn in code: `swift tools/icon/make-icon.swift app/FluteBookApp/Assets.xcassets/AppIcon.appiconset`.

### Project layout

| Path | What's there |
|---|---|
| `app/` | SwiftPM packages **FluteCore** (pitch detection, score following, timemap) and **FluteEngine** (Verovio, SQLite, audio), plus the SwiftUI app (`FluteBookApp/`, XcodeGen `project.yml`). Run the tests with `swift test`, and sweep the library with `swift run -c release selftest <library> 2000` |
| `builder/` | Python library builder: sources (PDMX, The Session, IMSLP), flute-line extraction, normalisation and indexing. Run the tests with `uv run pytest` |
| `scripts/` | Build and release scripts, plus `drive.py`, a silent automation client for end-to-end testing |
| `tools/icon/` | The icon generator |
| `docs/` | [Design](docs/design.md), [data sources](docs/data-sources.md), [acceptance list](docs/acceptance.md), [QA log](docs/qa-log.md) |

---

<div align="center">

**FluteBook** · flute sheet music for the Mac · [Download](https://github.com/nizarmasri/FluteBook/releases/latest) · [Report an issue](https://github.com/nizarmasri/FluteBook/issues)

<sub>flute sheet music · flute practice app for Mac · play-along with accompaniment · automatic page turner · score following · flute fingering chart · MusicXML · ABC · IMSLP · Irish trad tunes · flute études</sub>

</div>
