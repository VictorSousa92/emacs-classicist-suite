#!/usr/bin/env python3
"""graeco-arabic-index.py -- the Graeco-Arabic texts as one SQLite file.

    python3 graeco-arabic-index.py                 # where Emacs looks
    python3 graeco-arabic-index.py /some/where.db
    python3 graeco-arabic-index.py --from DIR      # of XML already fetched
    python3 graeco-arabic-index.py --morphology FILE   # fetched already, or
    python3 graeco-arabic-index.py --morphology none   # done without

WHAT IT IS.  A Digital Corpus for Graeco-Arabic Studies, at
https://www.graeco-arabic-studies.org, has the mediaeval Arabic translations
of Greek philosophy, medicine and science, and the Greek of many of them, as
TEI.  Nearly all are under CC BY-SA 4.0 and a few under CC BY 4.0; the licence
of each is kept with it, and so is the edition it was made from.

WHAT IS TAKEN.  Every Arabic text, and the Greek of those works that have an
Arabic one: some hundred and fifty files, fetched one at a time in two or
three minutes.  The corpus's other Greek texts are in the TLG.

THE GRAMMAR.  Camel Morph MSA, of New York University Abu Dhabi, under CC BY
4.0, is a dictionary of Arabic stems with what may stand before and after each.
It is fetched too (85 MB), every word of the texts is looked up in it, and what
is kept is which lemmas each can be a form of.  Of modern Arabic, it has more
than nine in ten of the words of these translations; the names of Greeks it
lacks.

IT MAY BE STOPPED AND STARTED AGAIN.  The files are kept as they come, in
OUT.part, and OUT itself appears once everything is there.

WHAT A TEXT BECOMES.  Blocks, a paragraph or a heading each, in order; and
marks, which say what begins at a letter of a block: a division of the work,
as `1.2' for the second chapter of the first book, or a page of an edition.
Two texts of one work have divisions or pages in common, and those are what
lets one be read beside the other.
"""

import html
import http.client
import json
import os
import re
import sqlite3
import sys
import time
import unicodedata
import urllib.request
import xml.etree.ElementTree as ET

SITE = "https://www.graeco-arabic-studies.org"
TRIES = 4

SCHEMA = """
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE text (
  id INTEGER PRIMARY KEY, name TEXT UNIQUE, work TEXT, language TEXT,
  kind TEXT, author TEXT, title TEXT, english TEXT, greek TEXT, arabic TEXT,
  translator TEXT, date TEXT, edition TEXT, source TEXT, licence TEXT);
CREATE TABLE block (
  text INTEGER, n INTEGER, kind TEXT, words TEXT,
  PRIMARY KEY (text, n)) WITHOUT ROWID;
-- THE GREEK AGAIN, AS LETTERS, in a table to itself: a passage is looked for
-- by going through all of it, and there is twice as much Arabic.
CREATE TABLE greek (text INTEGER, block INTEGER, letters TEXT);
-- AND THE ARABIC AS WORDS TO SEARCH: each way a word is printed, with its
-- `arabic_key'; where it stands, N being the number ARABIC_WORD finds it as in
-- its block; and the lemmas it can be a form of.
CREATE TABLE word (id INTEGER PRIMARY KEY, spelled TEXT, key TEXT);
CREATE TABLE place (
  word INTEGER, text INTEGER, block INTEGER, n INTEGER,
  PRIMARY KEY (word, text, block, n)) WITHOUT ROWID;
CREATE TABLE lemma (
  id INTEGER PRIMARY KEY, lemma TEXT, key TEXT, pos TEXT, root TEXT,
  gloss TEXT, likely REAL);
CREATE TABLE form (
  lemma INTEGER, word INTEGER, PRIMARY KEY (lemma, word)) WITHOUT ROWID;
CREATE INDEX form_word ON form (word);
CREATE INDEX word_key ON word (key);
CREATE INDEX lemma_key ON lemma (key);
CREATE INDEX lemma_root ON lemma (root);
CREATE TABLE mark (
  text INTEGER, block INTEGER, at INTEGER, kind TEXT, value TEXT,
  label TEXT);
CREATE INDEX mark_text ON mark (text, block, at);
"""


def default_path():
    """Where the Emacs side looks when it is told nothing."""
    data = (os.environ.get("XDG_DATA_HOME")
            or os.path.join(os.path.expanduser("~"), ".local", "share"))
    return os.path.join(data, "classicist", "graeco-arabic.db")


def letters(words):
    """WORDS as their letters alone, small and without marks or spaces.

    What a passage of another edition is looked for in: two editions differ in
    their accents, their commas and where their lines end."""
    bare = unicodedata.normalize("NFD", words).lower().replace("\u03c2", "\u03c3")
    return "".join(c for c in bare if c.isalpha())


# WHAT A WORD IS, letters and their signs; what an editor has put within one, a
# supplement in brackets, does not divide it.  classicist-arabic-search.el has
# the same.
ARABIC_LETTER = "[\u0620-\u065f\u066e-\u06d3\u200c-\u200f\u206a-\u206f\ufb50-\ufdff\ufe70-\ufefc]"
ARABIC_WORD = re.compile("%s+(?:[][<>()*\u3008\u3009]+%s+)*"
                         % (ARABIC_LETTER, ARABIC_LETTER))
ARABIC_LETTERS = str.maketrans({
    "\u0623": "\u0627", "\u0625": "\u0627", "\u0622": "\u0627", "\u0671": "\u0627",
    "\u0649": "\u064a", "\u0624": "\u0648", "\u0626": "\u064a", "\u0640": None,
    "\u0621": None, "\u06cc": "\u064a", "\u06a9": "\u0643", "\u06aa": "\u0643",
    "\u06be": "\u0647"})


def arabic_key(word):
    """WORD as it is searched for: no signs, one alif, one ya, no lone hamza.

    The texts also have letters of the old `presentation forms' and marks that
    are not seen, which are made into what they stand for or taken out."""
    whole = unicodedata.normalize("NFKC", word).translate(ARABIC_LETTERS)
    return "".join(c for c in whole if c.isalpha()) or "."


def arabic_spelled(word):
    """WORD as it is spelled, without brackets and what is not seen."""
    return "".join(c for c in unicodedata.normalize("NFKC", word)
                   if (c.isalpha() or unicodedata.combining(c))
                   and c != "\u0640")


def arabic_words(words, known={}):
    """The words of WORDS, each as (SPELLED, KEY); KEY is `.' for none."""
    out = []
    for word in ARABIC_WORD.findall(words):
        if word not in known:
            known[word] = arabic_spelled(word), arabic_key(word)
        out.append(known[word])
    return out


# ------------------------------------------------------------ the grammar

MORPHOLOGY = ("https://raw.githubusercontent.com/CAMeL-Lab/camel_morph/main/"
              "official_releases/lrec-coling2024_release/databases/"
              "camel-morph-msa/camel_morph_msa_v1.0.db")
TA_MARBUTA = str.maketrans({"\u0629": "\u0647"})
MARKS = re.compile("[\u064b-\u065f\u0670]")


def spelled_letters(word):
    """WORD as [LETTER, KEY, MARKS] each, without those that `arabic_key' drops."""
    out = []
    for c in unicodedata.normalize("NFC", word):
        if unicodedata.combining(c):
            if out:
                out[-1][2] += c
        else:
            key = arabic_key(c).translate(TA_MARBUTA)
            out.append([c, key if key != "." else "", ""])
    return [letter for letter in out if letter[1]]


def contradicts(printed, stem):
    """Whether what is PRINTED of a stem cannot be STEM, letter by letter.

    Most is printed bare, and then nothing speaks against it.  A doubling sign,
    a vowel, or a hamza on its alif, where an editor gave one, does."""
    if len(printed) != len(stem):
        return False
    for at, ((c, _, marks), (d, _, full)) in enumerate(zip(printed, stem)):
        if c in "\u0623\u0625\u0622" and d in "\u0627\u0671\u0623\u0625\u0622" and c != d:
            return True
        # THE FIRST LETTER IS DOUBLED by the article and the last by an ending.
        if "\u0651" in marks and "\u0651" not in full and 0 < at < len(stem) - 1:
            return True
        vowels = set(marks) & set("\u064e\u064f\u0650")
        if vowels and at < len(stem) - 1 and set(full) & set("\u064e\u064f\u0650\u0652") \
           and not vowels & set(full):
            return True
    return False


class Morphology:
    """Camel Morph's file, and the lemmas a word can be a form of.

    A word is a prefix, a stem and a suffix, each of a category, and the three
    tables say which categories go together.  The file's keys have no signs and
    are folded further here, as the texts are."""

    def __init__(self, lines):
        self.prefixes, self.suffixes, self.stems = {}, {}, {}
        self.tables = {"AB": {}, "BC": {}, "AC": {}}
        self.lemmas, self.fits = [], {}
        numbers, section, folded = {}, "", {}
        for line in lines:
            if line.startswith("###"):
                section = line.strip("#\n")
                continue
            line = line.rstrip("\n")
            if section.startswith("TABLE"):
                a, b = line.split()
                self.tables[section[6:]].setdefault(a, set()).add(b)
            elif section in ("PREFIXES", "SUFFIXES", "STEMS"):
                key, category, said = line.split("\t")
                said = dict(f.split(":", 1) for f in said.split(" ") if ":" in f)
                if key not in folded:
                    made = arabic_key(key) if key else ""
                    folded[key] = "" if made == "." else made.translate(TA_MARBUTA)
                key, diac = folded[key], said.get("diac", "")
                marbuta = MARKS.sub("", diac).endswith("\u0629")
                if section == "PREFIXES":
                    # A QUESTION in one letter, `a-', is taken for what it is
                    # only where the word can be nothing else.
                    asks = said.get("prc3", "0") not in ("0", "na")
                    self.prefixes.setdefault(key, set()).add((category, asks))
                elif section == "SUFFIXES":
                    self.suffixes.setdefault(key, {}).setdefault(
                        category, set()).add(marbuta)
                else:
                    lemma = re.sub(r"_\d+$", "", said["lex"])
                    root = said.get("root", "")
                    root = "" if re.search("[A-Z]", root) else root.replace(".", " ")
                    which = lemma, said.get("pos", ""), root
                    likely = float(said.get("pos_lex_logprob") or -99)
                    if which not in numbers:
                        numbers[which] = len(self.lemmas)
                        self.lemmas.append([*which, set(), likely])
                    known = self.lemmas[numbers[which]]
                    known[3].update(said.get("gloss", "").split(";"))
                    known[4] = max(known[4], likely)
                    self.stems.setdefault(key, {}).setdefault(
                        category, set()).add((numbers[which], marbuta, diac))
        self.longest = (max(map(len, self.prefixes), default=0),
                        max(map(len, self.suffixes), default=0))
        self.read, self.letters = {}, {}

    def readings(self, key):
        """What KEY can be, as {(LEMMA, FROM, TO, STEM): WHETHER IT ASKS}."""
        ends, key = key.endswith("\u0629"), key.translate(TA_MARBUTA)
        out, size = {}, len(key)
        ab, bc, ac = (self.tables[t] for t in ("AB", "BC", "AC"))
        for i in range(min(self.longest[0], size - 1) + 1):
            before = self.prefixes.get(key[:i])
            if not before:
                continue
            for j in range(max(i + 1, size - self.longest[1]), size + 1):
                stems = self.stems.get(key[i:j])
                after = stems and self.suffixes.get(key[j:])
                if not after:
                    continue
                for category, those in stems.items():
                    for prefix, asks in before:
                        if category not in ab.get(prefix, ()):
                            continue
                        pair = prefix, category
                        if pair not in self.fits:
                            self.fits[pair] = (bc.get(category, set())
                                               & ac.get(prefix, set()))
                        ending = {m for c in self.fits[pair] & after.keys()
                                  for m in after[c]}
                        if not ending:
                            continue
                        for lemma, marbuta, diac in those:
                            # TA MARBUTA AND HA are one in the file's keys and
                            # two in the texts.
                            if (ends in ending if j < size
                                    else ends == marbuta or ends in ending - {False}):
                                this = lemma, i, j, diac
                                out[this] = out.get(this, True) and asks
        return out

    def analyse(self, spelled, key):
        """The numbers of the lemmas the word SPELLED, folded as KEY, can be of."""
        if key not in self.read:
            self.read[key] = self.readings(key)
        found = self.read[key]
        if not found:
            return set()
        if MARKS.search(spelled) or re.search("[\u0623\u0625\u0622]", spelled):
            printed = spelled_letters(spelled)
            kept = {}
            for this, asks in found.items():
                lemma, i, j, diac = this
                if diac not in self.letters:
                    self.letters[diac] = spelled_letters(diac)
                if not contradicts(printed[i:j], self.letters[diac]):
                    kept[this] = asks
            # AN EDITOR CAN BE WRONG, or spell as they did then.
            found = kept or found
        plain = {this[0] for this, asks in found.items() if not asks}
        lemmas = plain or {this[0] for this in found}
        # A NAME NOBODY COUNTED, `Gu' for `quwwa', only where it is nothing else.
        common = {n for n in lemmas
                  if self.lemmas[n][1] != "noun_prop" or self.lemmas[n][4] > -99}
        return common or lemmas


def write_words(db, rows, morphology):
    """ROWS of Arabic, as (TEXT, BLOCK, WORDS), by their words into DB."""
    numbers, places = {}, []
    for text, block, words in rows:
        for n, word in enumerate(arabic_words(words)):
            if word[1] != ".":
                places.append((numbers.setdefault(word, len(numbers) + 1),
                               text, block, n))
    db.executemany("INSERT INTO word VALUES (?,?,?)",
                   [(n, spelled, key) for (spelled, key), n in numbers.items()])
    places.sort()
    db.executemany("INSERT INTO place VALUES (?,?,?,?)", places)
    if not morphology:
        return
    forms = [(lemma, n) for (spelled, key), n in numbers.items()
             for lemma in morphology.analyse(spelled, key)]
    forms.sort()
    db.executemany("INSERT INTO form VALUES (?,?)", forms)
    db.executemany(
        "INSERT INTO lemma VALUES (?,?,?,?,?,?,?)",
        [(n, lemma, arabic_key(re.sub("-.*", "", lemma)), pos, root,
          ", ".join(sorted(g.replace("_", " ") for g in gloss if g)), likely)
         for n in sorted({f[0] for f in forms})
         for lemma, pos, root, gloss, likely in [morphology.lemmas[n]]])


def work_of(name):
    """The work NAME is a text of, and what kind of text, or None.

    `arist_categ-transl-ar2' is a translation of `arist_categ'."""
    found = re.match(r"(.+?)-(orig|transl|summ|comm|[a-z]+)[-_](?:(.+)-)?"
                     r"([a-z]+)\d+$", name)
    return found and (found.group(1), found.group(2), found.group(4))


# ------------------------------------------------------------ reading one text

SKIP = {"anchor", "cb", "note", "figure", "gap"}
BLOCKS = {"p", "head", "l", "quote", "row"}


def local(tag):
    """TAG without its namespace; a comment has none."""
    return tag.rsplit("}", 1)[-1] if isinstance(tag, str) else ""


class Text:
    """One TEI text, read into blocks and marks."""

    def __init__(self, data):
        root = ET.fromstring(data)
        body = next((e for e in root.iter() if local(e.tag) == "body"), None)
        if body is None:
            raise ValueError("it has no body")
        self.licence = next((e.get("target") for e in root.iter()
                             if local(e.tag) == "licence"), None)
        self.titles = {}
        for e in root.iter():
            if local(e.tag) == "titleStmt":
                for t in e:
                    if local(t.tag) == "title":
                        lang = next((v for k, v in t.attrib.items()
                                     if local(k) == "lang"), "la")
                        self.titles.setdefault(
                            lang, " ".join("".join(t.itertext()).split()))
                break
        self.blocks, self.marks = [], []
        self.words, self.kind, self.path, self.waiting = "", None, {}, []
        self.walk(body)
        self.close()
        # A MARK AFTER THE LAST WORD is at the end of it.
        for mark in self.waiting:
            if self.blocks:
                self.marks.append((len(self.blocks) - 1,
                                   len(self.blocks[-1][1])) + mark)

    def add(self, words):
        """WORDS onto the block that is open, one space between any two."""
        words = re.sub(r"[ \t\r\n]+", " ", words or "")
        if not words.strip() and not self.words:
            return
        if not self.words or self.words.endswith(" "):
            words = words.lstrip(" ")
        if words and not self.words:
            self.place_waiting()
        self.words += words

    def place_waiting(self):
        for mark in self.waiting:
            self.marks.append((len(self.blocks), len(self.words)) + mark)
        self.waiting = []

    def mark(self, kind, value, label):
        """Something begins here: in the open block, or with the next one."""
        if self.words.strip():
            self.marks.append((len(self.blocks), len(self.words),
                               kind, value, label))
        else:
            self.waiting.append((kind, value, label))

    def close(self):
        """End the block that is open, where it has anything in it."""
        words = self.words.rstrip()
        if words:
            self.marks = [m if m[0] != len(self.blocks)
                          else (m[0], min(m[1], len(words))) + m[2:]
                          for m in self.marks]
            self.blocks.append((self.kind or "p", words))
        self.words, self.kind = "", None

    def division(self, e, tag):
        depth = int(tag[3:] or 1)
        for deeper in [d for d in self.path if d >= depth]:
            del self.path[deeper]
        if e.get("n"):
            self.path[depth] = e.get("n")
            value = ".".join(self.path[d] for d in sorted(self.path))
            self.mark("division", value, e.get("name") or value)

    def walk(self, e):
        tag = local(e.tag)
        if tag in SKIP or not tag:
            return
        if re.fullmatch(r"div\d?", tag):
            # AN EMPTY DIVISION stands in the middle of a paragraph, where a
            # chapter of Bekker's begins in it.
            if len(e) or (e.text or "").strip():
                self.close()
            self.division(e, tag)
        elif tag == "pb":
            edition = (e.get("edRef") or "").lstrip("#")
            edition = re.sub(r"^ed(?=[A-Z])", "", edition)
            number = e.get("name") or e.get("n")
            if number:
                self.mark(e.get("unit") or "page",
                          "%s:%s" % (edition, e.get("n") or number),
                          "%s %s" % (edition, number))
            return
        elif tag == "lb":
            self.add(" ")
            return
        elif tag in BLOCKS:
            self.close()
            self.kind = {"row": "p"}.get(tag, tag)
        elif tag == "cell" and self.words.strip():
            self.add(" | ")
        kind = self.kind
        self.add(e.text)
        for child in e:
            self.walk(child)
            if self.kind is None:
                self.kind = kind
            self.add(child.tail)
        if tag in BLOCKS or re.fullmatch(r"div\d?", tag) and (
                len(e) or (e.text or "").strip()):
            self.close()


# ------------------------------------------------------------ the site's list

def listing(page):
    """What the site says of each text, as {NAME: {FIELD: VALUE}}."""
    found = {}
    for part in page.split('id="biblinfo-')[1:]:
        file = re.search(r'href="(/[^"]*/([^"/]+)\.xml)"', part)
        if not file or file.group(2) in found:
            continue
        part = part[:file.start()]
        clean = lambda s: " ".join(html.unescape(
            re.sub(r"<[^>]+>", "", s)).split())
        get = lambda pattern: (lambda m: clean(m.group(1)) if m else None)(
            re.search(pattern, part, re.S))
        found[file.group(2)] = {
            "path": file.group(1),
            "author": get(r"Work</h4>\s*<p>\s*<b>(.*?)</b>"),
            "title": get(r"Work</h4>.*?<i>(.*?)</i>"),
            "english": get(r"English:(.*?)(?:<br|</p>)"),
            "translator": get(r"Translator:</b>(.*?)<br"),
            "date": get(r"Date:</b>(.*?)(?:<br|</p>)"),
            "source": get(r"Source</h4>\s*<p>(.*?)</p>")}
    # THE EDITION IN SHORT, `ed. Badawi 1954', is in the list itself, where a
    # name has stops for some of its underscores.
    plain = lambda name: name.replace(".", "_")
    short = {plain(name): " ".join(html.unescape(
                 re.sub(r"<[^>]+>", "", said)).split())
             for name, said in re.findall(r'href="/view/([^"]+)">(.*?)</a>', page)}
    for name, said in found.items():
        said["edition"] = short.get(plain(name))
    return found


def wanted(found):
    """The names to fetch: what is Arabic, and the Greek it was made from."""
    parts = {name: work_of(name) for name in found}
    arabic = {p[0] for p in parts.values() if p and p[2] == "ar"}
    return sorted(name for name, p in parts.items()
                  if p and (p[2] == "ar" or p[1] == "orig" and p[0] in arabic))


# ------------------------------------------------------------ fetching, writing

def ask(path):
    """What is at PATH, asked again where the connection fails."""
    for attempt in range(TRIES):
        try:
            request = urllib.request.Request(
                path if "://" in path else SITE + path, headers={"User-Agent": "classicist-suite"})
            with urllib.request.urlopen(request, timeout=40) as answer:
                return answer.read()
        except (OSError, http.client.HTTPException) as problem:
            last = problem
        time.sleep(2 ** attempt)
    raise RuntimeError("%s: %s" % (path, last))


def write(out, files, found, morphology=None):
    """FILES, as (NAME, DATA), into a database at OUT, with the MORPHOLOGY."""
    db = sqlite3.connect(out)
    db.executescript(SCHEMA)
    unread, arabic = [], []
    for name, data in files:
        try:
            text = Text(data)
        except (ET.ParseError, ValueError) as problem:
            unread.append((name, problem))
            continue
        said, (work, kind, language) = found.get(name) or {}, work_of(name)
        titles = text.titles
        cursor = db.execute(
            "INSERT INTO text (name, work, language, kind, author, title,"
            " english, greek, arabic, translator, date, edition, source,"
            " licence) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
            (name, work, language, kind, said.get("author"),
             said.get("title") or titles.get("la") or name,
             said.get("english"), titles.get("gr"), titles.get("ar"),
             said.get("translator"), said.get("date"), said.get("edition"),
             said.get("source"), text.licence))
        key = cursor.lastrowid
        db.executemany("INSERT INTO block VALUES (?,?,?,?)",
                       [(key, n, k, w)
                        for n, (k, w) in enumerate(text.blocks)])
        if language == "gr":
            db.executemany("INSERT INTO greek VALUES (?,?,?)",
                           [(key, n, letters(w))
                            for n, (k, w) in enumerate(text.blocks)])
        else:
            arabic += [(key, n, w) for n, (k, w) in enumerate(text.blocks)]
        db.executemany("INSERT INTO mark VALUES (?,?,?,?,?,?)",
                       [(key,) + m for m in text.marks])
    write_words(db, arabic, morphology)
    db.executemany("INSERT INTO meta VALUES (?,?)", [
        ("from", SITE),
        ("morphology", "Camel Morph MSA v1.0, (c) 2024 by New York University"
         " Abu Dhabi, CC BY 4.0" if morphology else ""),
        ("attribution", "A Digital Corpus for Graeco-Arabic Studies"),
        ("fetched", time.strftime("%Y-%m-%d"))])
    db.commit()
    db.execute("VACUUM")
    counts = db.execute("SELECT language, count(*) FROM text GROUP BY 1").fetchall()
    db.close()
    return counts, unread


def self_test():
    """The reading of a text, on one with what went wrong or might."""
    text = Text("""<TEI><teiHeader><titleStmt><title xml:lang="la">T</title>
      </titleStmt><licence target="L"/></teiHeader><text><body>
      <pb unit="page" edRef="#edA" n="1"/>
      <div1 n="1"><head>H</head>
       <div2 n="1" name="I 1"><p>one <lb/>two<pb unit="page" edRef="#edA"
        n="2"/> three <div2 n="2" name="I 2"/>four</p></div2>
       <quote>q <anchor/>r</quote><table><row><cell>a</cell><cell>b</cell></row>
      </table></div1><div1 n="2"><p> </p><p>end</p>
      <pb unit="folio" edRef="#T" n="3r"/></div1></body></text></TEI>""")
    stem = lambda key, diac, lex: (
        "%s\tX\tdiac:%s lex:%s pos:noun gloss:g root:r" % (key, diac, lex))
    grammar = Morphology([
        "###PREFIXES###", "\tP\tdiac:", "\u0648\u0627\u0644\tP\tdiac:\u0648\u0627\u0644",
        "###SUFFIXES###", "\tS\tdiac:", "\u0647\tS\tdiac:\u0647\u064f",
        "###STEMS###",
        stem("\u0646\u0641\u0633", "\u0646\u064e\u0641\u0652\u0633", "\u0646\u064e\u0641\u0652\u0633_1"),
        stem("\u0646\u0641\u0648\u0633", "\u0646\u064f\u0641\u064f\u0648\u0633", "\u0646\u064e\u0641\u0652\u0633_1"),
        stem("\u0639\u0644\u0645", "\u0639\u0650\u0644\u0652\u0645", "\u0639\u0650\u0644\u0652\u0645"),
        stem("\u0639\u0644\u0645", "\u0639\u064e\u0644\u0651\u064e\u0645", "\u0639\u064e\u0644\u0651\u064e\u0645"),
        "###TABLE AB###", "P X", "###TABLE BC###", "X S", "###TABLE AC###", "P S"])
    lemmas = lambda word: {grammar.lemmas[n][0] for n in
                           grammar.analyse(*arabic_words(word)[0])}
    checks = [
        (text.blocks, [("head", "H"), ("p", "one two three four"),
                       ("quote", "q r"), ("p", "a | b"), ("p", "end")]),
        (text.marks, [(0, 0, "page", "A:1", "A 1"),
                      (0, 0, "division", "1", "1"),
                      (1, 0, "division", "1.1", "I 1"),
                      (1, 7, "page", "A:2", "A 2"),
                      (1, 14, "division", "1.2", "I 2"),
                      (4, 0, "division", "2", "2"),
                      (4, 3, "folio", "T:3r", "T 3r")]),
        (text.licence, "L"),
        (letters("\u1f49 \u03bb\u03cc\u03b3\u03bf\u03c2, \u03ba\u03b1\u1f76"), "\u03bf\u03bb\u03bf\u03b3\u03bf\u03c3\u03ba\u03b1\u03b9"),
        ([w[1] for w in arabic_words("\u0641\u0649 \u0627\u0644\u0646\u064e\u0651\u0641\u0633\u060c "
                      "[\u0623]\u062c\u0632\u0627\u0621 \u3008\u0627\u0644\u3009\u0643\u062a\u0627\u0628 \u206a \ufe9f")],
         "\u0641\u064a \u0627\u0644\u0646\u0641\u0633 \u0627\u062c\u0632\u0627 "
         "\u0627\u0644\u0643\u062a\u0627\u0628 . \u062c".split()),
        # THE GRAMMAR, on a few stems: a broken plural and a pronoun, a ta
        # marbuta that is no ha, a doubling that was printed, and a hamza.
        (lemmas("\u0648\u0627\u0644\u0646\u0641\u0648\u0633"), {"\u0646\u064e\u0641\u0652\u0633"}),
        (lemmas("\u0646\u0641\u0633\u0647"), {"\u0646\u064e\u0641\u0652\u0633"}),
        (lemmas("\u0646\u0641\u0633\u0629"), set()),
        (lemmas("\u0639\u0644\u0645"), {"\u0639\u0650\u0644\u0652\u0645", "\u0639\u064e\u0644\u0651\u064e\u0645"}),
        (lemmas("\u0639\u0644\u0651\u0645"), {"\u0639\u064e\u0644\u0651\u064e\u0645"}),
        (lemmas("\u0627\u0644\u0637\u0627\u0648\u0644\u0629"), set()),
        (work_of("arist_categ-transl-ar2"), ("arist_categ", "transl", "ar")),
        (work_of("anon_gal_detemp-summ_jumal-ar1"),
         ("anon_gal_detemp", "summ", "ar")),
        (wanted(["a-orig-gr1", "a-transl-ar1", "b-orig-gr1", "c-orig-ar1"]),
         ["a-orig-gr1", "a-transl-ar1", "c-orig-ar1"])]
    wrong = [(got, should) for got, should in checks if got != should]
    for got, should in wrong:
        print("got       %r\nshould be %r" % (got, should))
    print("   graeco-arabic: %d of %d" % (len(checks) - len(wrong), len(checks)))
    sys.exit(1 if wrong else 0)


def main():
    arguments = sys.argv[1:]
    if "--self-test" in arguments:
        self_test()
    folder, grammar = None, None
    if "--morphology" in arguments:
        at = arguments.index("--morphology")
        grammar = arguments[at + 1]
        del arguments[at:at + 2]
    if "--from" in arguments:
        at = arguments.index("--from")
        folder = arguments[at + 1]
        del arguments[at:at + 2]
    out = os.path.expanduser(arguments[0]) if arguments else default_path()
    part = out + ".part"
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    found = listing(ask("/texts").decode("utf-8"))
    names = wanted(found)
    print("%d texts, %d to take" % (len(found), len(names)), flush=True)
    if not names:
        sys.exit("The site's list could not be read; it may have changed.")
    kept = sqlite3.connect(part)
    kept.execute("CREATE TABLE IF NOT EXISTS file (name TEXT PRIMARY KEY,"
                 " data BLOB)")
    have = {row[0] for row in kept.execute("SELECT name FROM file")}
    started = time.time()
    for done, name in enumerate(names, 1):
        if name not in have:
            local_copy = folder and os.path.join(folder, name + ".xml")
            if local_copy and os.path.exists(local_copy):
                with open(local_copy, "rb") as file:
                    data = file.read()
            else:
                data = ask(found[name]["path"])
            kept.execute("INSERT INTO file VALUES (?, ?)", (name, data))
            kept.commit()
        if done % 25 == 0 or done == len(names):
            print("   %3d of %d, %d s" % (done, len(names),
                                          time.time() - started), flush=True)
    morphology = None
    if grammar != "none":
        print("Reading the grammar, %s ..." % (grammar or "85 MB"), flush=True)
        try:
            if grammar:
                with open(grammar, encoding="utf-8") as file:
                    morphology = Morphology(file)
            else:
                morphology = Morphology(
                    ask(MORPHOLOGY).decode("utf-8").splitlines())
        except (OSError, RuntimeError, ValueError, KeyError) as problem:
            print("   NOT READ, and words will be searched by their letters"
                  " alone: %s" % problem)
    made = out + ".new"
    if os.path.exists(made):
        os.remove(made)
    counts, unread = write(made, [
        (name, kept.execute("SELECT data FROM file WHERE name = ?",
                            (name,)).fetchone()[0]) for name in names], found, morphology)
    kept.close()
    os.replace(made, out)
    os.remove(part)
    for name, problem in unread:
        print("   NOT READ: %s, whose XML is at fault: %s" % (name, problem))
    print("%s: %s" % (", ".join("%d %s" % (n, {"gr": "Greek", "ar": "Arabic"}
                                          .get(l, l)) for l, n in counts), out))


if __name__ == "__main__":
    main()
