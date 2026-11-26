# QA log

All runs silent (offline rendering / zero-gain output), no microphone (Follow fed from WAV files), window on the
built-in display only, app never activated (automation driver + `screencapture -l`). Tools: `scripts/drive.py`,
`app/Sources/selftest` (library sweep), XCTest (`swift test`), pytest (builder).

| # | Area | Found | Severity | Fix |
|---|---|---|---|---|
| 1 | Data | Catalogue numbers stripped from titles ("Symphony No.5 Op.67" → "Symphony") | P1 | `_strip_collection_ref` keeps Op./No./BWV/K./HWV… |
| 2 | Data | Composer credits: "Bon Jovi" on Silent Night, "Franz Gruberarr. …", "Composed by …", "(1913)" | P2 | weighted vote with IMSLP-known composers; arranger/prefix/year cleanup |
| 3 | Data | Same tune split into many works (aliases, intros, octave changes) | P2 | Session aliases as title keys; windowed + octave-folded melody match |
| 4 | Data | "Flute Repertoire" full of arrangements (Moonlight Sonata, Swan Lake) | P2 | only works written for flute (title/catalogue patterns, flute composers) |
| 5 | Data | Piano-derived lines with 3-octave jumps ranked high | P3 | quality penalties (span > 36, big leaps) |
| 6 | Search | "bwv 1013", "op 30" didn't match (glued tokens); non-Latin queries returned nothing | P1 | Unicode-aware MATCH tokens, digit/letter split |
| 7 | Search | Typo fallback produced unrelated titles | P3 | ≥ 50 % trigram overlap required |
| 8 | Score | Cursor vanished inside repeats (expanded ids `x-rend2` not in SVG) | P1 | map to engraved id |
| 9 | Score | Chord symbols drew as "E□"; instrument labels; piano pedal/fingering; redundant mid-line clefs | P2 | stripped for the flute line |
| 10 | Score | One-page pieces used half the window; systems spread vertically | P2 | full-width single page; no vertical justification |
| 11 | Score | Fingering panel covered the music | P2 | side column; score reflows |
| 12 | Score | Start marker too faint in light mode | P3 | full accent + glow |
| 13 | Audio | Count-in clicks on resume/tempo change/loop restart | P1 | clicks only when a count-in was requested |
| 14 | Audio | Silent-mode loop restarts rendered unpaced | P2 | pacing origin reset on loop |
| 15 | Import | Every import reported failure (builder returns `"error": ""` on success) | P1 | check for MEI, non-empty error |
| 16 | IMSLP | Arrangements for horn/trumpet listed before the flute score; `=…=` wiki headers | P3 | flutist ranking, header cleanup |
| 17 | IMSLP | Linked IMSLP PDFs unreachable from a playable piece | P2 | "Score PDFs on IMSLP" in ⋯ |
| 18 | UI | Toast covered the search field | P3 | bottom toast |
| 19 | UI | Two-page view cramped at 900 pt | P3 | two pages from 1000 pt |
| 20 | PDF | Single-page PDF left-aligned | P3 | centred single page |
| 21 | Engine | Verovio warnings spammed stderr | P3 | logged to buffer |
| 22 | IMSLP | Empty browser sheet stayed open over the file list | P2 | no sheet for empty URLs; `closeBrowser` |
| 23 | IMSLP | Every file titled "Complete Score" | P3 | edition/publisher leads; "Scan"/"Typeset" in subtitle |
| 24 | Data | Uploader composer spellings ("Cl. Debussy") on IMSLP-linked works | P3 | IMSLP's canonical composer wins |
| 25 | Data | Flute Repertoire full of arrangements ("Canon in D for flute") | P1 | genre-word patterns + IMSLP "For flute…" categories |
| 26 | Data | Same film theme listed 4× (different intros) | P2 | same specific title + same named composer = one work |
| 27 | Data | Junk credits split works ("Composed", "Arrgt :", "Comp.:", "Arranjo", "Rearranged from piano") | P2 | credit cleanup; unknown names don't block a melody match |
| 28 | Data | Listed durations ignored repeats (The Kesh 0:19, plays ~0:40) | P1 | repeats/1st–2nd endings expanded at index time |
| 29 | Playback | Scores without a tempo played at 120 instead of the library's practice tempo | P2 | practice tempo injected (scoreDef@midi.bpm) |
| 30 | Follow | Onsets in one large mic buffer shared a timestamp | P1 | onsets placed by sample position within the buffer |
| 31 | User data | Favorites/settings saved under an old main version looked lost after a rebuild | P1 | resolve through every version key of a work |
| 32 | PDF→playable | Multi-movement PDFs kept only the longest movement | P2 | each movement imported as its own piece |
| 33 | Playlists | Auto-advance changed the queue but kept the previous score on screen | P1 | view identity tied to route |
| 34 | QA tooling | Two automation instances split commands; `pgrep "--automation…"` parsed as a flag | P2 | quit waits for exit; guard uses `pgrep -f --` |
| 36 | Data | Film themes filed under Classical (uploaders tag them "classical") | P2 | known film composers decide |
| 37 | Data | IMSLP works shown by a generic title ("Flute Concerto" for both Mozart concertos) | P2 | IMSLP page title shown ("…in D major, K.314/285d") |
| 38 | Data | Uploaders' test pieces ("TEST: K:G clef=bass") | P3 | filtered (applies from the next library build) |
| 39 | Playback | "Flute part" off with no accompaniment: clock stopped, piece "ended" at once (playlists would skip it) | P1 | silent end-of-score marker |
| 40 | Playlists | "Up next" countdown survived Back / sidebar / Esc and could open a piece from the library screen | P1 | cancelled on any navigation; Esc dismisses, Space starts now |
| 41 | Playlists | Opening a piece from search kept the old playlist queue | P2 | opening from the library leaves the playlist |
| 42 | Data | Title-only merging joined different tunes ("Paddy Fahey's", "Swan Lake" excerpts) | P1 | only for film/game/pop themes from PDMX |
| 43 | Data | Listed durations off for 23 % of pieces (rests, tempo changes, verses) | P1 | exact Verovio timing per version at index time (cached): 98 % within 15 % |
| 44 | QA tooling | Duplicate key in the automation state dictionary trapped at launch | P2 | fixed (crash guard exited cleanly, no dialog) |
| 45 | Playback | Without accompaniment, ensemble parts played on through silent trailing bars (delaying "Up next") | P2 | ends one beat after the last flute note |
| 46 | Playlists | Auto-advance stopped on PDF-only entries | P2 | skips them (⏭ still visits them) |
| 47 | Permissions | Mic prompt text mentioned only Follow | P3 | names Follow and Play to search |
| 48 | Installer | A fresh install over a slow line failed after ~3.5 h: a dropped connection mid-part restarted nothing and the temp folder was wiped, so a rerun began from zero | P1 | downloads resume (own retry loop, `-C -`, stall timeout) into a persistent cache keyed by checksum; nothing installed until everything verifies. Tested locally against a fault-injecting server with the real release files (drops, stall, corruption, kill + rerun, stale cache, permanent failure) |
| 35 | Play to search | Variant arrangements' openings not indexed; ties ranked obscure tunes first | P2 | all versions indexed; popularity breaks ties |

## Verified flows (automation)
Search → open → play (get-ready 3 s, count-in dots, cursor + bar halo, auto-hiding bar) · tempo ↑↓ · transpose ±1/±12 ·
fingering column · loop [ ] · scroll view · zoom · versions · favorites/recents · categories (popular/A–Z/easiest) ·
rolling two-page turns while playing (Serenade, 8 pages) · manual turns ← → PageUp/PageDown · Esc pause → back ·
Follow mode with a synthesized performance at 85 % speed incl. a wrong note (followed to the last note) ·
ABC import · PDF → OMR → playable piece with flagged bars + "Compare with PDF" · IMSLP flow on a local fixture
(page → disclaimer → PDF captured) · PDF reader with timed advance · light/dark · 900×600, 1280×800, 1440×860.

Final library (436,844 works) — added flows:
- **Playlists**: create, add from search / piece (duplicate blocked), reorder, remove, rename, delete, survive relaunch;
  Play All → "Up next" card → next piece starts by itself (Play mode and Follow mode, The Kesh followed 170/170
  notes from a recording); ⏮ / ⏭ keep playing.
- **Play to search**: synthesized flute phrases fed as files (no mic): The Kesh a tone low → first; Greensleeves a
  fourth up with a wrong note → first. 0.5 s in the release build (index of 272K version openings).
- Favorites + per-piece tempo created on the dev library, still attached after switching to the final library.
- Normal (non-automation) UI path: Dock policy, full menu bar incl. Playback menu, window on the built-in screen.
- Mutopia BWV 1013 (LilyPond PDF, 4 movements) → 4 playable pieces, 0–1 flagged bars each.

Library sweep (2,000 random pieces, loaded exactly as the app does): 3 issues, all "notes outside the flute range"
(marked in the app); listed durations within 15 % of the score for 100 %. Open p50 26 ms, p95 98 ms.
Soak (installed app, 30 pieces back to back): no failures; memory 161 → 167 MB (peak 177 MB); the 2 pieces whose
cursor hadn't moved after 3 s start with 12–13 s of rests.
Acceptance (installed app): 25 pieces opened, played and captured. Cursor moved in all; the three with long piano
openings (BWV 1031/1032, Fauré Berceuse) reach the first flute note exactly when the flute enters (10.4/24.4/4.0 s).
Multi-movement PDF (Mutopia BWV 1013) converted inside the app: 4 playable pieces.

Performance (installed release build): cold launch 0.56 s (1.6 s on the first launch after a rebuild), search
≈ 70 ms round trip, layout 14–45 ms, sweep open p50 28 ms / p95 108 ms, memory ≈ 280 MB.

Not verifiable silently (needs you): real key presses, the microphone permission prompt and live mic, audible output.
The crash guard was never triggered (deliberately crashing the app was out of bounds).

## Tests
- builder: 44 pytest
- FluteCore: 12 XCTest (pitch detection, follower, timemap)
- FluteEngine: 15 XCTest incl. the flute-part-off clock, melody search (unit + whole library), playlist storage, Follow with 100 ms mic-sized buffers, silent rendering pitch check, **realtime speaker path at zero gain**, injected-audio Follow, search acceptance (20 queries)
