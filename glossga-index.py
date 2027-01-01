#!/usr/bin/env python3
"""glossga-index.py -- the Glossarium Graeco-Arabicum as one SQLite file.

    python3 glossga-index.py                 # where the Emacs side looks
    python3 glossga-index.py /some/where.db

WHAT IT IS.  The Glossarium Graeco-Arabicum records which Arabic word the
mediaeval translators put for which Greek one, card by card, with the work and
often the phrase.  It is published by the Berlin-Brandenburg Academy of
Sciences and Humanities at https://glossga.bbaw.de under CC BY 4.0, with a
programming interface that gives the data as JSON.

WHY A COPY.  A reader asks for a word while reading, and an answer that waits
on a distant server is not asked for twice.  The whole is some hundred
thousand pairs, which SQLite answers from at once and without a network.

IN PAGES OF A HUNDRED, OR FEWER.  The interface promises five hundred to a page
and cuts its answers off at about ninety kilobytes, which two hundred exceed,
and a hundred too where the cards quote whole phrases.  A page cut off is asked
for again in halves, and those after it in halves from the start.  Two requests
at a time, which is courtesy to the server; some fifteen minutes in all.

IT MAY BE STOPPED AND STARTED AGAIN.  Each page is kept as it comes, in
OUT.part, and a second run asks only for what is missing.  OUT itself appears
once everything is there, so a half-made file is never read.

WHAT IS ADDED.  A key beside each word, folded so that it may be found without
its diacritics -- `greek_key' and `arabic_key', which classicist-glossga.el
folds a reader's word to in the same way -- and the page, column and lines of
a Bekker reference, so that a passage can be asked for.
"""

import http.client
import json
import os
import re
import sqlite3
import sys
import time
import unicodedata
import urllib.request
from concurrent.futures import ThreadPoolExecutor

BASE = "https://glossga.bbaw.de/api"
PER_PAGE = 100
AT_ONCE = 2
TRIES = 5

SCHEMA = """
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE source (
  id INTEGER PRIMARY KEY, abbreviation TEXT, title TEXT, people TEXT,
  description TEXT);
CREATE TABLE word (
  id INTEGER PRIMARY KEY, source INTEGER,
  greek TEXT, greek_key TEXT, greek_phrase TEXT, greek_note TEXT,
  greek_reference TEXT, greek_quotation TEXT, greek_pos TEXT,
  arabic TEXT, arabic_key TEXT, arabic_phrase TEXT, arabic_note TEXT,
  arabic_reference TEXT, arabic_quotation TEXT, arabic_pos TEXT,
  root TEXT, stem TEXT, card TEXT,
  page TEXT, line INTEGER, line_end INTEGER);
CREATE INDEX word_greek ON word (greek_key);
CREATE INDEX word_arabic ON word (arabic_key);
CREATE INDEX word_root ON word (root);
CREATE INDEX word_place ON word (source, page, line);
"""


def default_path():
    """Where the Emacs side looks when it is told nothing."""
    data = (os.environ.get("XDG_DATA_HOME")
            or os.path.join(os.path.expanduser("~"), ".local", "share"))
    return os.path.join(data, "classicist", "glossga.db")


def greek_key(word):
    """WORD in small letters, without accents, breathings or a final sigma."""
    bare = "".join(c for c in unicodedata.normalize("NFD", word or "")
                   if not unicodedata.combining(c))
    return " ".join(bare.lower().replace("ς", "σ").split())


ARABIC = str.maketrans({"أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ى": "ي",
                        "ؤ": "و", "ئ": "ي", "ـ": None, "ء": None})


def arabic_key(word):
    """WORD without vowel signs, the carriers of a hamza as plain letters."""
    composed = unicodedata.normalize("NFC", word or "").translate(ARABIC)
    return " ".join("".join(c for c in composed
                            if not unicodedata.combining(c)).split())


BEKKER = re.compile(r"\b(\d{1,4}) ?([ab]) ?(\d{1,2})"
                    r"(?: ?[-\u2013] ?(?:(?:\d{1,4} ?)?([ab]) ?)?(\d{1,2})\b)?")


def place(reference):
    """(PAGE, LINE, LAST LINE) of a Bekker REFERENCE, or three Nones.

    A stretch that runs into the next column is kept to its first line: what
    is asked is whether a line on the screen is the one meant."""
    found = BEKKER.search(reference or "")
    if not found:
        return None, None, None
    page = found.group(1) + found.group(2)
    line = int(found.group(3))
    last = int(found.group(5)) if found.group(5) else line
    if (found.group(4) and found.group(4) != found.group(2)) or last < line:
        last = line
    return page, line, last


class CutOff(Exception):
    """An answer that ended before its end, being too long for the server."""


SIZES = [100, 50, 25, 10, 5]
"""How many pairs to ask for at once, each dividing PER_PAGE."""

size_now = 0
"""Which of SIZES is being used: the first the server has not cut off."""


def words(number):
    """The pairs of page NUMBER, in as many requests as the server needs."""
    global size_now
    for at in range(size_now, len(SIZES)):
        size, parts = SIZES[at], PER_PAGE // SIZES[at]
        try:
            found = []
            for part in range((number - 1) * parts + 1, number * parts + 1):
                found += ask("/words?limit=%d&page=%d" % (size, part))["data"]
            return found
        except CutOff:
            size_now = max(size_now, at + 1)
    raise RuntimeError("page %d is cut off however little is asked" % number)


def ask(path):
    """The JSON at PATH, asked again where the connection fails."""
    for attempt in range(TRIES):
        try:
            request = urllib.request.Request(
                BASE + path, headers={"User-Agent": "classicist-suite"})
            with urllib.request.urlopen(request, timeout=40) as answer:
                return json.loads(answer.read())
        except http.client.IncompleteRead as problem:
            raise CutOff(path) from problem
        except (OSError, ValueError, http.client.HTTPException) as problem:
            last = problem
        time.sleep(2 ** attempt)
    raise RuntimeError("%s: %s" % (path, last))


def fetch(part):
    """Every page of words into PART, asking only for those not there."""
    kept = sqlite3.connect(part)
    kept.execute("CREATE TABLE IF NOT EXISTS page"
                 " (number INTEGER PRIMARY KEY, total INTEGER, data TEXT)")
    first = ask("/words?limit=%d&page=1" % PER_PAGE)
    total, pages = first["meta"]["total"], first["meta"]["last_page"]
    # A PAGE IS WORTH KEEPING ONLY WHILE THE WHOLE IS THE SIZE IT WAS: a word
    # added to the glossary moves every later one along.
    kept.execute("DELETE FROM page WHERE total <> ?", (total,))
    have = {row[0] for row in kept.execute("SELECT number FROM page")}
    wanted = [n for n in range(1, pages + 1) if n not in have]
    print("%d pairs in %d pages, %d of them to fetch"
          % (total, pages, len(wanted)), flush=True)
    started = time.time()
    with ThreadPoolExecutor(AT_ONCE) as pool:
        answers = pool.map(
            lambda n: (n, words(n)), wanted)
        for done, (number, answer) in enumerate(answers, 1):
            kept.execute("INSERT OR REPLACE INTO page VALUES (?, ?, ?)",
                         (number, total, json.dumps(answer, ensure_ascii=False)))
            kept.commit()
            if done % 50 == 0 or done == len(wanted):
                print("   %4d of %d pages, %d s"
                      % (done, len(wanted), time.time() - started), flush=True)
    return kept, total, first["meta"].get("license") or {}


def sources():
    """Every source, as the rows of its table."""
    rows, page = [], 1
    while True:
        answer = ask("/sources?limit=20&page=%d" % page)
        for it in answer["data"]:
            rows.append((it["id"], it["source"], it["full_name"],
                         "; ".join(p["name"] for p in it.get("authors") or []),
                         it.get("description")))
        if page >= answer["meta"]["last_page"]:
            return rows
        page += 1


def row_of(it):
    """One word of the interface as a row of the table."""
    title = lambda key: (it.get(key) or {}).get("title")
    page, line, last = place(it.get("gr_reference"))
    return (it["id"], (it.get("source") or {}).get("id"),
            it.get("gr_lexeme"), greek_key(it.get("gr_lexeme")),
            it.get("gr_expression"), it.get("gr_annotation"),
            it.get("gr_reference"), it.get("gr_quotation"), title("greek_pos"),
            it.get("ar_lexeme"), arabic_key(it.get("ar_lexeme")),
            it.get("ar_expression"), it.get("ar_annotation"),
            it.get("ar_reference"), it.get("ar_quotation"),
            title("arabic_pos"), it.get("ar_root"),
            str(it["ar_stem"]) if it.get("ar_stem") is not None else None,
            (it.get("filecard") or {}).get("image_url"), page, line, last)


def self_test():
    """The folding and the references, on cases that went wrong or might."""
    cases = [
        (greek_key, "Οὐσίας", "ουσιασ"), (greek_key, "ὁμοίως  ἔχω", "ομοιωσ εχω"),
        (greek_key, None, ""), (arabic_key, "مَشِيئَة", "مشيية"),
        (arabic_key, "أَرِسْطُو", "ارسطو"), (arabic_key, "شيء", "شي"),
        (arabic_key, "معنى", "معني"), (arabic_key, "توهّم", "توهم"),
        (arabic_key, "آخر", "اخر"),
        (place, "Arist. Phys. II 3, 195b13", ("195b", 13, 13)),
        (place, "Arist. Phys. VI 2, 233a20-21", ("233a", 20, 21)),
        (place, "Arist. Cael. 280b1\u2013281a3", ("280b", 1, 1)),
        (place, "Arist. Cael. 280b1-b3", ("280b", 1, 3)),
        (place, "Galen Simpl. med. XII, 121.14", (None, None, None)),
        (place, None, (None, None, None))]
    wrong = [(f.__name__, given, f(given), wanted)
             for f, given, wanted in cases if f(given) != wanted]
    for name, given, got, wanted in wrong:
        print("%s(%r) is %r and should be %r" % (name, given, got, wanted))
    print("   glossga: %d of %d" % (len(cases) - len(wrong), len(cases)))
    sys.exit(1 if wrong else 0)


def main():
    if "--self-test" in sys.argv[1:]:
        self_test()
    out = os.path.abspath(os.path.expanduser(
        sys.argv[1] if len(sys.argv) > 1 else default_path()))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    part, made = out + ".part", out + ".new"
    kept, total, licence = fetch(part)
    if os.path.exists(made):
        os.remove(made)
    db = sqlite3.connect(made)
    db.executescript(SCHEMA)
    db.executemany("INSERT INTO source VALUES (?,?,?,?,?)", sources())
    for (data,) in kept.execute("SELECT data FROM page ORDER BY number"):
        db.executemany("INSERT OR REPLACE INTO word VALUES (%s)"
                       % ",".join("?" * 22), map(row_of, json.loads(data)))
    count = db.execute("SELECT count(*) FROM word").fetchone()[0]
    db.executemany("INSERT INTO meta VALUES (?, ?)", [
        ("from", "https://glossga.bbaw.de"),
        ("attribution", licence.get("attribution", "")),
        ("licence", licence.get("name", "")),
        ("licence-url", licence.get("url", "")),
        ("fetched", time.strftime("%Y-%m-%d"))])
    db.commit()
    db.execute("ANALYZE")
    db.commit()
    db.close()
    kept.close()
    if count != total:
        sys.exit("%d pairs came and %d were promised; run this again"
                 % (count, total))
    os.replace(made, out)
    os.remove(part)
    print("%d pairs: %s" % (count, out))


if __name__ == "__main__":
    main()
