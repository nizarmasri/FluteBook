import pytest

from flutebook_builder.normalize import categorize, clean_composer, clean_title, search_key


@pytest.mark.parametrize("raw,composer,artist,expected", [
    ("Thunderstruck FLUTE 2", "ACDC", "AC/DC", "Thunderstruck"),
    ("Gretna Green. VWMLa.193", "", "Misc tunes", "Gretna Green"),
    ("The Rifal Jockey - A Hornpipe (Incomplete). JBut.122", "", "Misc tunes", "The Rifal Jockey - A Hornpipe"),
    ("Undertale: Undertale (Piano)", "Toby Fox", "Toby Fox", "Undertale: Undertale"),
    ("Clocks Coldplay", "Coldplay", "Coldplay", "Clocks"),
    ("Kesh, The", "", "", "The Kesh"),
    ("WeazleThe. HSJJ.003", "", "Misc tunes", "The Weazle"),
    ("IRISH SHOW BOY -- JIG", "", "Misc tunes", "Irish Show Boy -- Jig"),
    ("Badinerie for flute by JS Bach", "", "", "Badinerie"),
    ("Canon in D (easy)", "Pachelbel", "Johann Pachelbel", "Canon in D"),
    ("Syrinx", "Debussy", "", "Syrinx"),
    ("Debussy Syrinx per flauto solo", "Claude Debussy", "", "Syrinx"),
])
def test_clean_title(raw, composer, artist, expected):
    assert clean_title(raw, composer, artist) == expected


def test_search_key_ignores_case_accents_articles():
    assert search_key("The Kesh") == search_key("kesh")
    assert search_key("Méditation") == "meditation"
    assert search_key("Op. 15 No. 3") == "op15 no3"


def test_clean_composer():
    assert clean_composer("Johann Sebastian Bach (1685-1750)", "Johann Sebastian Bach") == ("Johann Sebastian Bach", "")
    assert clean_composer("NA", "Misc Christmas") == ("", "christmas")
    assert clean_composer("Traditionnel", "") == ("Traditional", "")
    assert clean_composer("Toby Fox Arranged by Stoh", "Toby Fox") == ("Toby Fox", "")


def test_categories():
    assert categorize({"title": "Song of Storms (Easy)", "source": "pdmx"}, "Koji Kondo", "", "single_line")[0] == "Video Games"
    assert categorize({"title": "Silent Night", "source": "pdmx"}, "Franz Gruber", "", "single_line")[0] == "Christmas"
    assert categorize({"title": "Syrinx", "source": "pdmx", "genres": ""}, "Claude Debussy", "", "flute_part")[0] == "Flute Repertoire"
    assert categorize({"title": "Etude op. 15 no 3", "source": "pdmx"}, "Joachim Andersen", "", "flute_part")[0] == "Études & Exercises"
    assert categorize({"title": "Drowsy Maggie", "source": "thesession", "tune_type": "reel"}, "", "", "single_line")[0] == "Folk & Trad"
    assert categorize({"title": "Clocks", "source": "pdmx", "genres": "rock"}, "Coldplay", "", "piano_top")[0] == "Pop & Rock"
    assert categorize({"title": "Minuet in G", "source": "pdmx", "genres": "classical"}, "Christian Petzold", "", "piano_top")[0] == "Classical"
    assert categorize({"title": "Howls Moving Castle", "source": "pdmx"}, "Joe Hisaishi", "", "piano_top")[0] == "Anime"


def test_lowercase_titles_are_title_cased_and_glued_arr_removed():
    assert clean_title("silent night", "", "") == "Silent Night"
    assert clean_composer("traditionalArr. G. Breenfor Wyncote Brass", "")[0] == "Traditional"


def test_composer_names_containing_arr_survive():
    assert clean_composer("Barry Manilow", "")[0] == "Barry Manilow"
    assert clean_composer("Harry Warren", "")[0] == "Harry Warren"


def test_adapted_airs_are_traditional():
    assert clean_composer("Adapted froman Old Irish Air byFRED E. WEATHERLY", "")[0] == "Traditional"


def test_arranger_credits_are_removed():
    assert clean_composer("Franz Gruberarr. Ernest A Dickson", "")[0] == "Franz Gruber"
    assert clean_composer("Darius Clynes Arranger", "")[0] == "Darius Clynes"


def test_catalogue_numbers_survive():
    assert clean_title("Prelude and Fugue in C major BWV 846", "", "") == "Prelude and Fugue in C major BWV 846"
    assert clean_title("Symphony No.5 Op.67", "", "") == "Symphony No.5 Op.67"
    assert clean_title("Nocturne Op. 9 No. 2", "", "") == "Nocturne Op. 9 No. 2"
    assert clean_title("Sonata K. 331", "", "") == "Sonata K. 331"
    assert clean_title("Gretna Green. VWMLa.193", "", "") == "Gretna Green"


def test_composed_by_prefix_and_year():
    assert clean_composer("Composed by Koji Kondo", "")[0] == "Koji Kondo"
    assert clean_composer("Cl. Debussy (1913)", "")[0] == "Cl. Debussy"
    assert clean_composer("Franz Xaver GruberArrangement: CF Byrne 2019", "")[0] == "Franz Xaver Gruber"
    assert clean_title("the Kesh Jig", "", "") == "The Kesh Jig"


def test_flute_repertoire_is_music_for_flute():
    from flutebook_builder.normalize import categorize
    assert categorize({"title": "Moonlight Sonata"}, "Ludwig van Beethoven", "", "flute_part")[0] == "Classical"
    assert categorize({"title": "Flute Sonata in E minor BWV 1034"}, "Johann Sebastian Bach", "", "flute_part")[0] == "Flute Repertoire"
    assert categorize({"title": "Syrinx"}, "Claude Debussy", "", "single_line")[0] == "Flute Repertoire"
    assert categorize({"title": "24 Etudes"}, "Joachim Andersen", "", "single_line")[0] in ("Flute Repertoire", "Études & Exercises")


def test_arrangements_for_flute_are_not_flute_repertoire():
    from flutebook_builder.normalize import categorize
    assert categorize({"title": "Canon in D for flute and piano"}, "Johann Pachelbel", "", "flute_part")[0] != "Flute Repertoire"
    assert categorize({"title": "Prelude and Fugue in C major BWV 846 for flute"}, "J. S. Bach", "", "flute_part")[0] != "Flute Repertoire"
    assert categorize({"title": "Sonata for Flute and Piano"}, "Francis Poulenc", "", "flute_part")[0] == "Flute Repertoire"
    assert categorize({"title": "Flute Concerto in G major"}, "Wolfgang Amadeus Mozart", "", "flute_part")[0] == "Flute Repertoire"
    assert categorize({"title": "Fantaisie pour flûte et piano"}, "Gabriel Fauré", "", "flute_part")[0] == "Flute Repertoire"


def test_flute_solo_arrangements_and_piano_works_of_flute_composers():
    from flutebook_builder.normalize import categorize
    assert categorize({"title": "Viva la Vida - flute solo"}, "Coldplay", "", "flute_part")[0] != "Flute Repertoire"
    assert categorize({"title": "Piano Sonatina in C major Op.20 No.1"}, "Friedrich Kuhlau", "", "piano_top")[0] != "Flute Repertoire"
    assert categorize({"title": "Grand Solo No.1"}, "Friedrich Kuhlau", "", "flute_part")[0] == "Flute Repertoire"
    assert categorize({"title": "24 Etudes Op.15"}, "Joachim Andersen", "", "single_line")[0] in ("Flute Repertoire", "Études & Exercises")


def test_junk_composer_credits():
    from flutebook_builder.normalize import clean_composer
    assert clean_composer("Composed", "Koji Kondo")[0] == "Koji Kondo"
    assert clean_composer("Rearranged from piano", "Koji Kondo")[0] == "Koji Kondo"
    assert clean_composer("Arrgt : S. HERMAND", "John Williams")[0] == "John Williams"


def test_iberian_credits():
    from flutebook_builder.normalize import clean_composer
    assert clean_composer("Compositor: Anónimo (Medieval)Arranjo: RS", "")[0] == "Anonymous"
    assert clean_composer("Compositor: Heitor Villa-Lobos Arreglo: J. Pérez", "")[0] == "Heitor Villa-Lobos"


def test_glued_portuguese_credits():
    from flutebook_builder.normalize import clean_composer
    assert clean_composer("Autoria Andraé CrouchArranjo Dalmir de Veras", "")[0] == "Andraé Crouch"
    assert clean_composer("Composição: Milton NascimentoArranjo: Éric Lana", "")[0] == "Milton Nascimento"
    assert clean_composer("Bobby HelmsArranjo: Geziel Sousa Mota", "")[0] == "Bobby Helms"
    assert clean_composer("Composer Unknown", "")[0] in ("", "Unknown")
    assert clean_composer("Comp.:Franz Gruber", "")[0] == "Franz Gruber"
    assert clean_composer("Composer: J. Pierpont", "")[0] == "J. Pierpont"
    assert clean_composer("Compton Smith", "")[0] == "Compton Smith"


def test_film_composer_beats_classical_genre_tag():
    from flutebook_builder.normalize import categorize, clean_composer
    meta = {"title": "Schindler's List Theme", "genres": "classical-soundtrack", "tags": "film"}
    assert categorize(meta, "John Williams", "", "single_line")[0] == "Film & TV"
    assert categorize({"title": "Ton y Botel", "genres": "classical"}, "Thomas John Williams", "", "single_line")[0] != "Film & TV"
    assert clean_composer("Johann Sebastian Bach.", "")[0] == "Johann Sebastian Bach"
    assert clean_composer("J. S. B.", "")[0] == "J. S. B."


def test_flute_composer_names_are_whole_words():
    from flutebook_builder.normalize import categorize
    assert categorize({"title": "Take What You Want"}, "Post Malone Ozzy Osborne", "", "piano_top")[0] != "Flute Repertoire"
    assert categorize({"title": "Fantaisie Op.7"}, "François Borne", "", "flute_part")[0] == "Flute Repertoire"
    assert categorize({"title": "Pirates of the Caribbean - Flute Quartet"}, "Klaus Badelt", "", "flute_part")[0] != "Flute Repertoire"
