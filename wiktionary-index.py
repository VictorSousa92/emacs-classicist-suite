#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The Arabic of Wiktionary as one SQLite file, for classicist-wiktionary.el.

    python3 wiktionary-index.py DIR          # fetch the entries, and make DIR/wiktionary.db
    python3 wiktionary-index.py              # the same in ~/.local/share/classicist/Wiktionary
    python3 wiktionary-index.py DIR --fetch  # fetch them again, newly extracted
    python3 wiktionary-index.py --self-test

DIR is what `classicist-wiktionary-directory' says in Emacs, a folder
`Wiktionary' among the other lexica for instance.  What is fetched is some 70 MB
and stays there as it came.

THE ENTRIES are those of the English Wiktionary, CC BY-SA 4.0, as Tatu Ylonen's
wiktextract reads them out of it:

    https://kaikki.org/dictionary/Arabic/

Python 3.7 or later, and nothing that does not come with it.
"""

import gzip
import json
import os
import re
import sqlite3
import sys
import unicodedata
import urllib.request

SITE = ("https://kaikki.org/dictionary/Arabic/"
        "kaikki.org-dictionary-Arabic.jsonl.gz")
NAME = "arabic.jsonl.gz"

SCHEMA = """
CREATE TABLE meta (key TEXT, value TEXT);
-- HEAD is the line over an entry, the word with its vowels, its transliteration
-- and its plural; SENSES a line each, those within one another by tabs.  OF is
-- the key of the word that an entry is a spelling or a form of, and SOURCE that of
-- the word it is derived from.  ROOT is its letters, apart.
CREATE TABLE entry (
  id INTEGER PRIMARY KEY, word TEXT, pos TEXT, head TEXT, senses TEXT,
  etymology TEXT, of TEXT, source TEXT, root TEXT);
-- RANK is 0 for the word an entry is about, 1 for a form of it that is a noun too,
-- and 2 for a verb with its person.
CREATE TABLE form (key TEXT, rank INTEGER, entry INTEGER,
  PRIMARY KEY (key, entry)) WITHOUT ROWID;
"""

FOLD = str.maketrans({"\u0623": "\u0627", "\u0625": "\u0627", "\u0622": "\u0627",
                      "\u0671": "\u0627", "\u0649": "\u064a", "\u0624": "\u0648",
                      "\u0626": "\u064a", "\u0629": "\u0647", "\u0640": None,
                      "\u0621": None})
ARABIC = re.compile("[\u0620-\u065f\u0670-\u06d3]+")


PERSONS = {"first-person", "second-person", "third-person"}


def arabic_key(word):
    """WORD as it is looked up: `classicist-wiktionary--key' in Emacs."""
    word = unicodedata.normalize("NFC", word)
    return "".join(c for c in word if not unicodedata.combining(c)).translate(FOLD)


def senses_of(entry):
    """The definitions of ENTRY as lines, a sense within another under it."""
    lines, above = [], []
    for sense in entry.get("senses", ()):
        glosses = sense.get("glosses") or []
        for depth, gloss in enumerate(glosses):
            if depth < len(above) and above[depth] == gloss and depth < len(glosses) - 1:
                continue
            lines.append("\t" * depth + " ".join(gloss.split()))
        above = glosses
    return "\n".join(lines)


def target_of(entry):
    """The key of the word ENTRY is a form or a spelling of, all its senses."""
    found = [(sense.get("form_of") or sense.get("alt_of") or [{}])[0].get("word")
             for sense in entry.get("senses", ())]
    return arabic_key(found[0]) if found and all(found) else None


def source_of(etymology):
    """The key of the word ETYMOLOGY says it is a participle or the like of."""
    found = re.match(r"(?:Derived )?[Ff]rom the (?:active participle|passive participle"
                     r"|verbal noun)(?: of)?(?: the verb)?[^\u0620-\u06d3]{0,12}"
                     r"([\u0620-\u065f\u0670-\u06d3]+)", etymology)
    return arabic_key(found.group(1)) if found else None


def root_of(entry):
    """The root of ENTRY, its letters apart, or None."""
    for template in entry.get("etymology_templates", ()):
        if template.get("name") == "ar-rootbox":
            root = (template.get("args") or {}).get("1") or ""
            if re.fullmatch("[\u0621-\u064a]( [\u0621-\u064a]){1,4}", root):
                return root
    for sense in entry.get("senses", ()):
        for category in sense.get("categories", ()):
            found = re.search(r"belonging to the root ((?:[\u0621-\u064a] ?){2,5})$",
                              category.get("name", ""))
            if found:
                return found.group(1).strip()
    return None


def read(lines):
    """The entries among LINES that define something, as (ROW, KEYS)."""
    for line in lines:
        entry = json.loads(line)
        word, senses = entry.get("word") or "", senses_of(entry)
        # WHAT HAS NO DEFINITION is an inflected form, which its verb has too.
        if not senses or not ARABIC.search(word):
            continue
        keys = {}
        for form in entry.get("forms", ()):
            written = form.get("form") or ""
            if ARABIC.fullmatch(written) and "romanization" not in form.get("tags", ()):
                tags = set(form.get("tags", ()))
                rank = 0 if "canonical" in tags else 2 if tags & PERSONS else 1
                key = arabic_key(written)
                keys[key] = min(rank, keys.get(key, rank))
        keys[arabic_key(word)] = 0
        keys.pop("", None)
        heads = entry.get("head_templates") or [{}]
        head = " ".join((heads[0].get("expansion") or word).split())
        etymology = " ".join((entry.get("etymology_text") or "").split())
        # A TREE OF ANCESTORS is drawn over some, one on a line.
        etymology = re.sub(r"^Etymology tree .*?(?=(Borrowed|Inherited|From|Derived)\b)",
                           "", etymology)
        yield ((word, entry.get("pos") or "", head, senses, etymology,
                target_of(entry), source_of(etymology), root_of(entry)), keys)


def write(out, lines):
    """The entries among LINES into a database at OUT; how many they are."""
    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.executescript(SCHEMA)
    number = 0
    for number, (row, keys) in enumerate(read(lines), 1):
        db.execute("INSERT INTO entry VALUES (?,?,?,?,?,?,?,?,?)", (number,) + row)
        db.executemany("INSERT INTO form VALUES (?,?,?)",
                       [(key, rank, number) for key, rank in keys.items()])
    db.executemany("INSERT INTO meta VALUES (?,?)", [
        ("from", "https://en.wiktionary.org, by https://kaikki.org"),
        ("licence", "CC BY-SA 4.0"), ("credit", "Wiktionary's contributors")])
    db.commit()
    db.close()
    return number


def fetch(path):
    """The extracted entries into PATH."""
    request = urllib.request.Request(SITE, headers={"User-Agent": "classicist-suite"})
    # WHOLE OR NOT AT ALL: one broken off must not count as fetched.
    with urllib.request.urlopen(request, timeout=120) as answer:
        size = int(answer.headers.get("Content-Length") or 0)
        with open(path + ".new", "wb") as file:
            while True:
                data = answer.read(1 << 20)
                if not data:
                    break
                file.write(data)
    if size and os.path.getsize(path + ".new") != size:
        sys.exit("The download broke off; run this again.")
    os.replace(path + ".new", path)


def self_test():
    """Check the reading on a few invented entries."""
    lines = [json.dumps(entry) for entry in (
        {"word": "\u0643\u062a\u0627\u0628", "pos": "noun",
         "head_templates": [{"expansion": "kit\u0101b  m"}],
         "forms": [{"form": "\u0643\u0650\u062a\u064e\u0627\u0628", "tags": ["canonical"]},
                   {"form": "kit\u0101b", "tags": ["romanization"]},
                   {"form": "\u0643\u064f\u062a\u064f\u0628", "tags": ["plural"]},
                   {"form": "\u0643\u064f\u062a\u0650\u0628", "tags": ["third-person"]},
                   {"form": "\u0643\u062a\u0628\u062a", "tags": ["first-person"]}],
         "etymology_text": "Derived from the verbal noun of the verb \u0643\u064e\u062a\u064e\u0628\u064e (kataba).",
         "etymology_templates": [{"name": "ar-rootbox",
                                  "args": {"1": "\u0643 \u062a \u0628"}}],
         "senses": [{"glosses": ["writing", "letter"]},
                    {"glosses": ["writing", "book"]}, {"glosses": ["fate"]}]},
        {"word": "\u0643\u062a\u0628\u0648\u0627", "pos": "verb",
         "senses": [{"tags": ["no-gloss"]}]},
        {"word": "\u0647\u0627\u0647\u0646\u0627", "pos": "adv", "senses": [
            {"glosses": ["alternative spelling of X"],
             "alt_of": [{"word": "\u0647\u0670\u0647\u064f\u0646\u064e\u0627"}]}]})]
    (book, keys), (here, _) = read(lines)
    checks = [
        (book[3], "writing\n\tletter\n\tbook\nfate"),
        (book[2], "kit\u0101b m"),
        (keys, {"\u0643\u062a\u0627\u0628": 0, "\u0643\u062a\u0628": 1,
                "\u0643\u062a\u0628\u062a": 2}),
        (book[5:], (None, "\u0643\u062a\u0628", "\u0643 \u062a \u0628")),
        (here[5], "\u0647\u0647\u0646\u0627"),
        (arabic_key("\u0623\u064e\u062f\u0627\u0629"), "\u0627\u062f\u0627\u0647"),
    ]
    wrong = [c for c in checks if c[0] != c[1]]
    for got, wanted in wrong:
        print("   WRONG: %r, and not %r" % (got, wanted))
    print("   wiktionary: %d of %d" % (len(checks) - len(wrong), len(checks)))
    return not wrong


def main(arguments):
    """Do what ARGUMENTS ask."""
    if "--self-test" in arguments:
        return 0 if self_test() else 1
    places = [a for a in arguments if not a.startswith("--")]
    data = os.environ.get("XDG_DATA_HOME") or "~/.local/share"
    directory = os.path.expanduser(
        places[0] if places else os.path.join(data, "classicist", "Wiktionary"))
    os.makedirs(directory, exist_ok=True)
    source = os.path.join(directory, NAME)
    if "--fetch" in arguments or not os.path.exists(source):
        print("Fetching some 70 MB ...", flush=True)
        fetch(source)
    print("Reading ...", flush=True)
    made = os.path.join(directory, "wiktionary.db")
    with gzip.open(source, "rt", encoding="utf-8") as lines:
        entries = write(made + ".new", lines)
    os.replace(made + ".new", made)
    print("%d entries: %s" % (entries, made))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
