"""Titles, composers, categories: turn noisy uploader metadata into clean library entries."""
from __future__ import annotations

import re
import unicodedata

# ------------------------------------------------------------------ titles

_INSTR = (r"flute|flutes|piccolo|piano|pianoforte|violin|cello|viola|guitar|trumpet|clarinet|oboe|bassoon|horn|"
          r"sax(?:ophone)?|recorder|ukulele|harp|organ|voice|vocals?|choir|satb|ssa|orchestra|band|ensemble|"
          r"quartet|trio|duet|duo|solo|accordion|marimba|xylophone|percussion|drums?|bass|euphonium|tuba|trombone|"
          r"strings?|winds?|brass|keyboard|synth|ocarina|whistle|tin whistle|fl\.?")
_SUFFIX_PATTERNS = [
    r"\s*[\(\[][^\)\]]*\b(?:" + _INSTR + r"|easy|simple|beginner|intermediate|advanced|arr\.?|arranged|"
    r"transcri\w*|transposed|version|updated|wip|full|complete|cover|sheet music|tab|sample|draft|"
    r"original|official|lead sheet|melody|accompaniment)\b[^\)\]]*[\)\]]",
    r"\s*[-–—:|/]\s*(?:for\s+)?(?:" + _INSTR + r")(?:\s+(?:and|&|\+)\s+(?:" + _INSTR + r"))*(?:\s+(?:solo|duet|part|version|arrangement))?\s*$",
    r"\s+for\s+(?:solo\s+)?(?:" + _INSTR + r")(?:\s+(?:and|&|\+|,)\s*(?:" + _INSTR + r"))*(?:\s+(?:solo|duet|part))?\s*$",
    r"\s*[-–—]\s*(?:easy|simple|beginner|intermediate|advanced)(?:\s+\w+){0,2}\s*$",
    r"\s*\b(?:easy|simple)\s+(?:piano|version|arrangement)\s*$",
    r"\s*[-–—]?\s*\b(?:arr\.?|arranged by|transcribed by|transposed by)\s+.*$",
    r"\s*\b(?:v\d+(?:\.\d+)?|ver\.?\s*\d+)\s*$",
    r"\s*\[(?:updated|wip|draft|new)\]\s*$",
    r"\s+(?:" + _INSTR + r")\s*\d*\s*$",
    r"\s*[\(\[](?:incomplete|unfinished|fragment|wip)[\)\]]\.?",
    r"\s+(?:per|pour|für|fur|para|for)\s+(?:flauto|fl[uû]te|fl[oö]te|flauta)(?:\s+(?:solo|seule|allein|sola))?\s*$",
    r"\s+by\s+(?:[A-Z][\w.'-]*\s+){1,3}[A-Z][\w'-]+\s*$",
    r"\s+(?:flute|piano|violin)\s+(?:solo|part|version|cover|sheet music)\s*$",
]
_SUFFIX_RE = [re.compile(p, re.I) for p in _SUFFIX_PATTERNS]
# Collection/manuscript references used by bulk-imported tune collections: "VWMLa.193", "JJo3.122", "RH.189",
# "WCD3/1.013 A", "Alex50.29", "HA.137", "JBut.122", "(A53)", "1084"
_COLL_RE = re.compile(r"(?:[.,]?\s+|\.)(?:[A-Z][A-Za-z]{0,5}\d{0,3}(?:/\d+)?[./]\s?\d+[A-Za-z]?(?:\.\d+)?\s?[A-Z]?|\(?[A-Z]\d{1,4}\)?|\d{3,5})\s*$")
# Real catalogue designators are part of a classical title and must survive ("Symphony No.5 Op.67", "BWV 1013").
_CATALOG = re.compile(r"(?i)^(?:op|opus|no|nr|n°|nº|bwv|k|kv|hwv|rv|d|hob|woo|twv|wq|sz|bb|fs|ma|bwv anh|anh|s|l|m|j|g|p|cat|vol|book|bk|z|h|r|var)\.?$")


def _strip_collection_ref(t: str) -> str:
    m = _COLL_RE.search(t)
    if not m:
        return t
    tail = m.group(0).strip(" .,")
    head = t[:m.start()].rstrip(" .,")
    prefix = re.match(r"[A-Za-z°º]+", tail)
    if prefix and _CATALOG.match(prefix.group(0)):
        return t                                    # "Op.67", "No.5", "K.331"
    if re.fullmatch(r"\d+", tail):
        last_word = head.split()[-1] if head.split() else ""
        if _CATALOG.match(last_word):
            return t                                # "BWV 846" (number after a catalogue word)
    return t[:m.start()]


_THE_SUFFIX = re.compile(r"^(.*?)[,]\s*(The|A|An|Le|La|Les|Il|Der|Die|Das|El|Los)$", re.I)
_GLUED_THE = re.compile(r"^(.*[a-z])(The)\.?$")


def _smart_title(s: str) -> str:
    letters = [c for c in s if c.isalpha()]
    upper_ratio = sum(c.isupper() for c in letters) / len(letters) if letters else 0
    if letters and len(letters) > 3 and (upper_ratio > 0.8 or upper_ratio == 0):
        small = {"a", "an", "the", "of", "and", "in", "on", "to", "for", "at", "by", "o", "de", "la", "le", "du"}
        words = s.lower().split()
        s = " ".join(w if (i and w in small) else w[:1].upper() + w[1:] for i, w in enumerate(words))
    return s


def clean_title(title: str, composer: str = "", artist: str = "") -> str:
    t = (title or "").strip().strip('"').strip()
    t = re.sub(r"^\\[a-zA-Z]", "", t)                    # "\vZalna" artefacts from LaTeX-ish imports
    t = t.replace("_", " ")
    t = re.sub(r"\s+", " ", t)
    # "Title - Composer" / "Composer - Title"
    for name in filter(None, {composer, artist}):
        last = name.split()[-1] if name.split() else ""
        for pat in (rf"\s*[-–—:|]\s*(?:by\s+)?{re.escape(name)}.*$", rf"^\s*{re.escape(name)}\s*[-–—:|]\s*",
                    rf"\s*[-–—]\s*{re.escape(last)}\s*$" if len(last) > 3 else None,
                    rf"^\s*{re.escape(last)}\s*[-–—:]?\s+(?=\S)" if len(last) > 3 else None,
                    rf"\s+by\s+{re.escape(name)}\s*$", rf"\s+{re.escape(name)}\s*$"):
            if pat:
                t2 = re.sub(pat, "", t, flags=re.I)
                if len(t2) >= 2:
                    t = t2
    for _ in range(3):
        before = t
        for rx in _SUFFIX_RE:
            t2 = rx.sub("", t)
            if len(t2.strip()) >= 2:
                t = t2
        t2 = _strip_collection_ref(t)
        if len(t2.strip()) >= 2:
            t = t2
        if t == before:
            break
    t = t.strip(" -–—:|.,;/")
    m = _GLUED_THE.match(t)
    if m and len(m.group(1)) > 2:
        t = f"The {m.group(1)}"
    m = _THE_SUFFIX.match(t)
    if m:
        t = f"{m.group(2).capitalize()} {m.group(1)}"
    t = _smart_title(t)
    if t and t[0].islower():
        t = t[0].upper() + t[1:]                        # "the Kesh Jig" -> "The Kesh Jig"
    return t[:120] or (title or "Untitled")[:120]


def search_key(s: str) -> str:
    s = unicodedata.normalize("NFKD", s or "").encode("ascii", "ignore").decode().lower()
    s = re.sub(r"[^a-z0-9 ]+", " ", s)
    s = re.sub(r"^(the|a|an|le|la|les|il|der|die|das|el) ", "", s.strip())
    s = re.sub(r"\b(no|nr|op|bwv|k|kv|hwv|rv|twv|d)\s+(\d)", r"\1\2", s)
    return re.sub(r"\s+", " ", s).strip()


# ------------------------------------------------------------------ composers

_PSEUDO_ARTISTS = {
    "misc tunes": ("", "folk"), "misc traditional": ("Traditional", "folk"), "misc christmas": ("", "christmas"),
    "misc soundtrack": ("", "film"), "misc television": ("", "film"), "misc computer games": ("", "games"),
    "misc cartoons": ("", "anime_cartoon"), "misc praise songs": ("", "sacred"), "misc children": ("", "folk"),
    "misc": ("", ""), "anonymous": ("Anonymous", ""), "traditional": ("Traditional", "folk"),
    "lessons - scales": ("", "etudes"),
}
_COMPOSER_JUNK = re.compile(r"\b(rearranged|arranjo|arreglo|arrangiert|bearbeitung|arr\.?|arrgt\.?|arrgmt\.?|arrangement:?|arranger?s?|arranged|transcribed|transposed|orig(?:inal)?|by|music by|composer:?)\b.*$", re.I)
_GLUED_ARR = re.compile(r"(?<=[a-z])(?:Arr\.?\s|arr\.\s?|Arrangement|Arranged|Arranjo|Arreglo|Transcri).*$")   # "traditionalArr. G. Breen" (case-sensitive on purpose)


def clean_composer(composer: str, artist: str) -> tuple[str, str]:
    """Return (display composer, category hint)."""
    a = (artist or "").strip()
    hint = ""
    if a.lower() in _PSEUDO_ARTISTS:
        name, hint = _PSEUDO_ARTISTS[a.lower()]
        a = name
    c = (composer or "").strip()
    c = re.sub(r"\(\s*\d{3,4}\s*[-–]\s*\d{0,4}\s*\)?", "", c)     # life dates
    c = re.sub(r"\s*\(?\d{3,4}[-–]\d{2,4}\)?", "", c)
    c = re.sub(r"^(?:composed|music|written|words\s+and\s+music|melody|tune)\s+by\s+|^(?:comp(?:oser|ositor|ositeur|osição|osicion|osición)?|komponist|autor(?:ia)?)\.?(?:\s*:\s*|\s+)", "", c, flags=re.I)
    c = re.sub(r"\s*\(\s*\d{4}\s*\)", "", c)                      # "(1913)"
    if re.search(r"adapted\s*from|old\s*\w*\s*air\b|\bfolk\s*(song|tune|melody)|\btrad\.", c, re.I):
        c = "Traditional"
    c = _GLUED_ARR.sub("", c)
    c = _COMPOSER_JUNK.sub("", c).strip(" ,;:-")
    if c.lower() in ("na", "", "unknown", "?", "xx", "x", "composed", "composer", "music", "various", "n/a", "none", "me", "myself"):
        c = ""
    if re.match(r"^(trad|traditional|tradicional|traditionnel|traditioneel|traditionell|traditionale|volkslied|folk|anon\.?|anonymous|an[oó]nimo|anonyme?)\b", c, re.I):
        c = "Traditional" if not c.lower().startswith("an") else "Anonymous"
    name = c or a
    if name.endswith(".") and len(name.rsplit(" ", 1)[-1]) > 3:
        name = name[:-1]
    if len(name) > 60:
        name = name[:60]
    return name, hint


# ------------------------------------------------------------------ categories

CATEGORIES = ["Flute Repertoire", "Études & Exercises", "Classical", "Folk & Trad", "Christmas", "Hymns & Sacred",
              "Film & TV", "Video Games", "Anime", "Jazz & Ragtime", "Pop & Rock", "Other"]

_KW = {
    "Christmas": r"christmas|xmas|no[eë]l|nativity|advent|jingle bell|silent night|stille nacht|holy night|deck the hall|"
                 r"tannenbaum|rudolph|santa|sleigh ride|winter wonderland|hark the herald|joy to the world|"
                 r"away in a manger|three kings|wenceslas|little drummer|first nowell|first noel|adeste|"
                 r"come all ye faithful|carol of the bells|o little town|mary did you know|feliz navidad|"
                 r"let it snow|white christmas|holly|mistletoe|snowman|nutcracker|sugar plum|we wish you",
    "Hymns & Sacred": r"\bhymn|psalm|amazing grace|ave maria|hallelujah|alleluia|kyrie|gloria|agnus dei|"
                      r"sanctus|requiem|magnificat|doxology|be thou my vision|how great thou art|praise|worship|"
                      r"gospel|jesus|christ|lord|savior|saviour|holy|blessed assurance|it is well",
    "Video Games": r"zelda|mario|pok[eé]mon|undertale|deltarune|megalovania|minecraft|final fantasy|kingdom hearts|"
                   r"sonic|tetris|halo|skyrim|elder scrolls|genshin|animal crossing|celeste|kirby|metroid|chrono|"
                   r"hollow knight|ocarina|song of storms|lost woods|saria|gerudo|hyrule|toby fox|koji kondo|"
                   r"nobuo uematsu|c418|yoko shimomura|cuphead|stardew|terraria|portal|overwatch|league of legends|"
                   r"fnaf|five nights|sans|papyrus|dragon quest|persona|xenoblade|fire emblem|smash bros|"
                   r"splatoon|banjo|donkey kong|yoshi|luigi|bowser|wii|game ?boy|nintendo|zelda's|"
                   r"halo|doom|fortnite|roblox|among us|super smash",
    "Anime": r"anime|naruto|attack on titan|shingeki|ghibli|totoro|spirited away|howl|ponyo|kiki|mononoke|"
             r"your name|kimi no na wa|demon slayer|kimetsu|one piece|dragon ball|evangelion|sailor moon|"
             r"jojo|tokyo ghoul|death note|fullmetal|sword art|my hero academia|boku no hero|hunter x hunter|"
             r"violet evergarden|your lie in april|shigatsu|clannad|k-?on|haikyu|bleach|fairy tail|chainsaw|"
             r"spy x family|frieren|joe hisaishi|hisaishi|hiroyuki sawano|yuki kajiura|anime opening|opening \d|"
             r"promised neverland|vocaloid|hatsune|miku|touhou|doraemon|pokemon theme|merry.go.round of life|"
             r"one summer'?s day|always with me|itsumo nando demo|renai circulation|unravel|gurenge|"
             r"blue bird|silhouette|crossing field",
    "Film & TV": r"\btheme\b|soundtrack|\bost\b|from the (?:film|movie)|disney|pixar|star wars|harry potter|hedwig|"
                 r"pirates of the caribbean|he'?s a pirate|lord of the rings|hobbit|the shire|titanic|"
                 r"my heart will go on|interstellar|how to train your dragon|frozen|let it go|moana|encanto|"
                 r"coco|lion king|aladdin|little mermaid|beauty and the beast|game of thrones|stranger things|"
                 r"westworld|doctor who|sherlock|jurassic|indiana jones|schindler|godfather|hans zimmer|"
                 r"john williams|ennio morricone|howard shore|ramin djawadi|witcher|james bond|mission impossible|"
                 r"back to the future|avengers|marvel|batman|superman|spider.man|wednesday|the office|friends theme|"
                 r"simpsons|pink panther|forrest gump|amelie|la la land|cinema paradiso|gabriel'?s oboe|"
                 r"twilight|hunger games|narnia|ratatouille|toy story|shrek|despicable|minions",
    "Jazz & Ragtime": r"\brag\b|ragtime|joplin|entertainer|maple leaf|gershwin|summertime|swing|bossa|blues|"
                      r"jazz|autumn leaves|take five|fly me to the moon|misty|georgia on my mind|ellington|"
                      r"monk|coltrane|real book|standard",
    "Études & Exercises": r"[ée]tude|etüde|\bstud(?:y|ies)\b|exercise|exercice|übung|scales?\b|arpeggio|warm.?up|"
                          r"long tones?|technical|method|m[ée]thode|lesson|sight.?reading|solfeg",
}
_KW_RE = {k: re.compile(v, re.I) for k, v in _KW.items()}

# Composers who wrote (almost) only for the flute: anything by them is flute repertoire.
FLUTE_COMPOSERS = re.compile(
    r"andersen|k[oö]hler|berbiguier|alt[eè]s|taffanel|gaubert|gariboldi|drouet|f[uü]rstenau|boehm|böhm|doppler|"
    r"quantz|devienne|hugues|terschak|demersseman|genin|borne|reichert|tulou|soussmann|briccialdi|ciardi|blavet|"
    r"hotteterre|naudot|kronke|krantz|prill|wetzger|frederick the great|friedrich ii|anonymous flute", re.I)
# Composers with important flute works among much else: flute repertoire only with a flute signal (an original
# flute part, a flute title, or an IMSLP "For flute" category).
FLUTE_ASSOCIATED = re.compile(
    r"kuhlau|mercadante|danzi|stamitz|hoffmeister|boismortier|chaminade|reinecke|fauré|faure|enesco|enescu|godard|"
    r"widor|ganne|périlhou|perilhou|büsser|busser|mouquet|karg.elert|schulhoff|platti|leclair|vinci|pergolesi|"
    r"loeillet|telemann|popp", re.I)

# whole words only ("borne" must not match "Osborne")
FLUTE_COMPOSERS = re.compile(rf"\b(?:{FLUTE_COMPOSERS.pattern})\b", re.I)
FLUTE_ASSOCIATED = re.compile(rf"\b(?:{FLUTE_ASSOCIATED.pattern})\b", re.I)

# Titles that name a work *for* flute (not an arrangement "for flute and piano" of something else, which titles
# like "Canon in D for flute" also say — those are caught by requiring a genre word next to the instrument).
_FL = r"(?:fl(?:u|û)te|fl(?:o|ö)te|flauto|flauti|traverso|traversi[eè]re|piccolo)"
_GENRE = r"(?:sonata|sonate|sonatina|concerto|concertino|konzert|fantasia|fantaisie|fantasie|partita|etudes?|études?|etüden|studies|caprices?|capriccio|variations|method|méthode|schule)"
FLUTE_WORK = re.compile(
    rf"\b{_FL}\s+{_GENRE}|\b{_GENRE}s?\s+(?:in\s+\w+\s+(?:major|minor|dur|moll)\s+)?(?:for|pour|für|fur|per)\s+(?:solo\s+|2\s+|two\s+|un[ea]?\s+|une\s+)?{_FL}|"
    r"syrinx|badinerie|density 21|"
    r"bwv\.?\s?10(?:13|3[0-5])\b|\bk\.?\s?(?:313|314|315|285|299)\b|\bkv\.?\s?(?:313|314|315|285|299)\b|"
    r"hwv\.?\s?3(?:59b|6[3-9]|7[4-9])|twv\.?\s?40:\s?(?:2|3|4|5|6|7|8|9|1[0-3])\b|"
    r"danse de la ch[eè]vre|pan et syrinx|blessed spirits|seligen geister|ombres heureuses", re.I)
CLASSICAL_COMPOSERS = re.compile(
    r"\bbach\b|mozart|beethoven|chopin|schubert|schumann|brahms|handel|händel|haendel|haydn|vivaldi|debussy|"
    r"ravel|tchaikovsky|tschaikowsky|czajkowski|dvo[rř][aá]k|grieg|liszt|mendelssohn|satie|saint.sa[eë]ns|"
    r"elgar|massenet|bizet|pachelbel|purcell|corelli|albinoni|scarlatti|rachmaninoff|rachmaninov|prokofiev|"
    r"mussorgsky|rimsky|borodin|verdi|puccini|rossini|donizetti|bellini|gounod|offenbach|strauss|lehar|"
    r"paganini|vaughan williams|holst|sibelius|nielsen|mahler|bruckner|wagner|weber|clementi|czerny|"
    r"burgm[uü]ller|kuhlau|diabelli|gluck|lully|rameau|couperin|monteverdi|palestrina|byrd|dowland|"
    r"tallis|praetorius|susato|playford|boccherini|cherubini|hummel|field|fibich|smetana|janáček|janacek|"
    r"albéniz|albeniz|granados|falla|sarasate|tárrega|tarrega|piazzolla|joplin|sousa|offenbach|delibes|"
    r"glazunov|scriabin|arensky|lyadov|kabalevsky|shostakovich|khachaturian|bartók|bartok|kodály|kodaly|"
    r"franck|lalo|chabrier|chausson|d'indy|poulenc|ibert|milhaud|honegger|roussel|dukas|messiaen|"
    r"petzold|marcello|tartini|geminiani|locatelli|sammartini|hasse|zelenka|biber|buxtehude|pachelbel|"
    r"froberger|frescobaldi|gabrieli|victoria|josquin|lassus|ockeghem|dufay|machaut|hildegard", re.I)

_GENRE_MAP = {"classical": "Classical", "folk": "Folk & Trad", "worldmusic": "Folk & Trad", "soundtrack": "Film & TV",
              "religiousmusic": "Hymns & Sacred", "jazz": "Jazz & Ragtime", "blues": "Jazz & Ragtime",
              "pop": "Pop & Rock", "rock": "Pop & Rock", "metal": "Pop & Rock", "rbfunksoul": "Pop & Rock",
              "country": "Pop & Rock", "hiphop": "Pop & Rock", "electronic": "Pop & Rock", "disco": "Pop & Rock",
              "reggaeska": "Pop & Rock", "newage": "Other", "comedy": "Other", "experimental": "Other"}
_HYMN_COMPOSERS = re.compile(r"kirkpatrick|gabriel|sweney|doane|lowry|bradbury|fillmore|ackley|excell|"
                             r"bliss|sankey|stebbins|crosby|towner|hall\b|geibel|lillenas|c\. austin miles|"
                             r"wesley|watts|mason|hastings|root|bentley|beazley|harkness|groome|entwisle|"
                             r"bookmyer|martin\b|goudimel|bourgeois|crüger|cruger|neander|luther", re.I)
_MODERN_RE = re.compile(r"\b(19[3-9]\d|20[0-2]\d)\b")


FILM_COMPOSERS = re.compile(
    r"(?<!thomas )john williams|morricone|howard shore|hans zimmer|james horner|danny elfman|alan silvestri|"
    r"john barry|nino rota|klaus badelt|alexandre desplat|thomas newman|james newton howard|jerry goldsmith|"
    r"michael giacchino|ramin djawadi|harry gregson|patrick doyle|john powell|ludwig g[oö]ransson|vangelis", re.I)


def categorize(meta: dict, composer: str, hint: str, line_origin: str) -> tuple[str, list[str]]:
    """Primary category + tag list."""
    title = " ".join(filter(None, [meta.get("title", ""), meta.get("full_title", ""), meta.get("subtitle", "")]))
    text = f"{title} {composer} {meta.get('artist', '')} {meta.get('tags', '')} {meta.get('groups', '')}"
    tags: list[str] = []
    genres = [g for g in (meta.get("genres") or "").split("-") if g]
    for k, rx in _KW_RE.items():
        if rx.search(text):
            tags.append(k)
    if meta.get("source") == "thesession":
        cat = "Folk & Trad"
        if "Christmas" in tags:
            tags.append("Christmas")
        return cat, ["Irish & Celtic", meta.get("tune_type", "")] + [t for t in tags if t == "Christmas"]
    if hint == "christmas" or ("Christmas" in tags and hint not in ("games", "film")):
        return "Christmas", tags
    if hint == "games" or "Video Games" in tags:
        return "Video Games", tags
    if "Anime" in tags or hint == "anime_cartoon":
        return ("Anime" if "Anime" in tags else "Film & TV"), tags
    if hint == "film" or "Film & TV" in tags and ("classical" not in genres or FILM_COMPOSERS.search(composer or "")):
        return "Film & TV", tags
    is_flute_composer = bool(FLUTE_COMPOSERS.search(composer or ""))
    if "Études & Exercises" in tags or hint == "etudes":
        return "Études & Exercises", tags
    # "Flute Repertoire" means music written for the flute, not any arrangement that happens to have a flute part
    flute_title = bool(FLUTE_WORK.search(title))
    if line_origin == "flute_part" and (is_flute_composer or flute_title or FLUTE_ASSOCIATED.search(composer or "")):
        return "Flute Repertoire", tags
    if flute_title and (CLASSICAL_COMPOSERS.search(composer or "") or "classical" in genres or line_origin == "single_line"):
        return "Flute Repertoire", tags
    if is_flute_composer:
        return "Flute Repertoire", tags
    if hint == "sacred" or _HYMN_COMPOSERS.search(composer or "") or "religiousmusic" in genres:
        return "Hymns & Sacred", tags
    if CLASSICAL_COMPOSERS.search(composer or "") or CLASSICAL_COMPOSERS.search(title):
        return "Classical", tags
    if "Jazz & Ragtime" in tags and "classical" not in genres:
        return "Jazz & Ragtime", tags
    if "Hymns & Sacred" in tags and "pop" not in genres:
        return "Hymns & Sacred", tags
    if hint == "folk" or composer in ("Traditional", "Anonymous"):
        return "Folk & Trad", tags
    for g in genres:
        if g in _GENRE_MAP:
            return _GENRE_MAP[g], tags
    return "Other", tags
