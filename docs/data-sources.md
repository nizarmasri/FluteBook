# Data sources and licences (personal use)

| Source | What | Licence | Use in FluteBook |
|---|---|---|---|
| PDMX (Zenodo 15571083, 2025) | 254,077 MuseScore scores marked PD/CC0 by uploaders, MusicXML | Dataset CC BY 4.0; per-item labels self-declared (often wrong for film/game/pop) | Main playable corpus; flute part / melody extracted |
| The Session (github.com/adactio/TheSession-data) | 23,199 tunes, 55,838 settings (ABC) + aliases + popularity | ODbL + "no LLM training" clause — accepted by the owner for personal use | Irish / trad tunes |
| IMSLP (api.php + worklist API) | 269,660 works' metadata; flute categories' file lists | Metadata; files are PD/CC per item | PDF tier. Files are only fetched by the user through IMSLP's own pages in the in-app browser — never scripted |
| Woodwind Fingering Guide (wfg.woodwind.org) | Basic Boehm fingering chart | © Timothy Reichard; transcribed for personal use | Fingering panel |
| Verovio 6.4.1 | Engraving, MEI, timemap, MIDI | LGPL-3.0 | Builder + app |
| Audiveris 5.11 | Optical music recognition | AGPL-3.0 (run as a separate program) | "Make playable" for PDFs |
| abc2xml (abc-xml-converter) | ABC → MusicXML | LGPL | Builder |

Not used: MuseScore.com (no API; scraping not allowed), Hal Leonard / SheetMusicDirect / Musicnotes (no note data for third parties).

FluteBook is for the owner's personal use only. If it were ever shared, PDMX items flagged `copyright_suspect` and The Session data would need review.
