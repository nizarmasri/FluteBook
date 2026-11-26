# FluteBook — design

## Who it is for, at the moment of use
A flutist 60–100 cm from a laptop, both hands on the instrument, glancing at the screen. Every decision follows:
the score is the hero, nothing needs a hand while playing, and anything that needs a hand is one key away.

## Principles
- **Notation first.** Opening a piece hides the sidebar; the transport bar fades 2.5 s after the last mouse move while music runs.
- **Hands-free.** Get-ready countdown (3 s) + one-bar visual count-in, rolling page turns, Follow mode, pedal support.
- **One way to do each thing.** Five controls on the bar (play, tempo, Play/Follow, key, ⋯). Everything else lives in ⋯ or a single key.
- **No judgement.** No wrong-note marks or scores — a practice companion, not an exam.
- **Fast.** Search results as you type (FTS5, ~10–50 ms); a score opens in ~100–300 ms.

## Information architecture
- **Sidebar:** Library (search + Continue + Favorites + Browse), Favorites, My Music (imports, saved PDFs, conversions), Browse categories.
- **Search results:** one row per piece — title, composer · category · "with accompaniment" · N versions, difficulty dots, key, length, PDF badge.
  Filters: All / Playable, category menu. Typos fall back to trigram matching.
- **Piece:** score full-window; toolbar has back, title, composer · key, favorite. Bottom bar:
  ▶︎ · tempo pill (♩ = 96 · 80%) · Play | Follow · Key pill · ⋯ (accompaniment, metronome, fingering, loop, view, size, versions, source).
- **IMSLP work:** files list (flute parts first, typeset before scans), "Get the PDF from IMSLP" (in-app browser; the user passes IMSLP's own notice; the PDF is captured).
- **PDF reader:** same rolling spread, timed page advance (s/page), pedal.
- **Converted PDFs:** review banner lists bars whose length doesn't add up (orange staff lines); "Compare with PDF" shows the source beside the score.

## Page turning
- **Two pages (≥ 1000 pt wide):** rolling turns — when the cursor reaches the right page, the left page quietly becomes the next one ("next" label), so the next notes are always visible. One-page pieces use the full width.
- **One page (narrow windows)** and **Scroll** (current line kept in the upper third) are alternatives.

## Keyboard
| Key | Action |
|---|---|
| Space | play / pause (start listening in Follow) |
| ← → / PageUp PageDown (pedals) | previous / next page |
| ↑ ↓ | tempo ±5 % |
| L | Play ↔ Follow |
| T | transpose |
| F | fingering chart |
| R | back to the beginning |
| [ ] | loop start / end |
| Esc | pause, then back |
| ⌘F ⌘D ⌘+ ⌘− ⌘O ⌘/ | search, favorite, bigger, smaller notes, import, shortcuts |

Single-key shortcuts are handled by a key monitor (never while typing) — not menu key equivalents, which would steal Space from text fields.

## Visual system (`FluteBookApp/DesignTokens.swift`)
Warm paper `#FAF8F3` / near-black `#111214`; one accent, deep teal `#0F766E` (light) / `#2DD4BF` (dark); 8-pt grid;
SF Pro / SF Rounded; SF Symbols only; translucent material for floating controls; 200 ms ease. Notation is recoloured by CSS
for dark mode (Verovio SVG uses currentColor).

## Flutist details
- **Fit to flute:** the library stores each line already octave-shifted into B3–C7 (preferring D4–A6). The Key popover shows the range and any notes outside it.
- **Fingering:** Boehm chart for B3–D7 (Woodwind Fingering Guide basic chart), with thumb B♭ and trill alternates; shows the current note while playing.
- **Loop:** [ and ] set start/end at the current note; loops breathe one beat before restarting.

## Playlists (added after the first release)
A practice list or a concert set. Sidebar › Playlists; one row per playlist, "New Playlist" underneath.
- **Adding** is everywhere a piece is: right-click a row, or the playlist button next to the star on a piece. The
  menu lists playlists, then "New Playlist…" (named in place). A piece appears once per playlist.
- **The playlist page** works like the other lists: a numbered list with duration and difficulty, drag to reorder,
  hover ⊖ to remove. The header shows the total length and one primary action, **Play All**. ⋯ holds Follow All,
  Rename and Delete.
- **Play-through** is hands-free. When a piece ends, a card says *Up next: Title* and counts down 5 s (time to
  breathe and reset), then the next piece starts with its own get-ready and count-in. In Follow mode the next piece
  starts listening. The transport bar gains ⏮ 2 of 5 ⏭. **Stop** on the card, or Esc, ends the run.
- Items are stable keys, like favorites, so playlists survive library rebuilds.
