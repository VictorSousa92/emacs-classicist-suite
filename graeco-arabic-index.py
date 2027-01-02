#!/usr/bin/env python3
"""graeco-arabic-index.py -- the Graeco-Arabic texts as one SQLite file.

    python3 graeco-arabic-index.py                 # where Emacs looks
    python3 graeco-arabic-index.py /some/where.db
    python3 graeco-arabic-index.py --from DIR      # of XML already fetched
    python3 graeco-arabic-index.py --morphology FILE   # fetched already, or
    python3 graeco-arabic-index.py --morphology none   # done without
    python3 graeco-arabic-index.py --openiti none      # translations alone

WHAT IT IS.  A Digital Corpus for Graeco-Arabic Studies, at
https://www.graeco-arabic-studies.org, has the mediaeval Arabic translations
of Greek philosophy, medicine and science, and the Greek of many of them, as
TEI.  Nearly all are under CC BY-SA 4.0 and a few under CC BY 4.0; the licence
of each is kept with it, and so is the edition it was made from.

WHAT IS TAKEN.  Every Arabic text, and the Greek of those works that have an
Arabic one: some hundred and fifty files, fetched one at a time in two or
three minutes.  The corpus's other Greek texts are in the TLG.

THOSE WHO READ THEM.  Some four hundred and thirty works in Arabic, of
philosophy, medicine, the sciences, theology, Sufism and ethics, and on the
translators, come from OpenITI, one copy of each; its releases are under CC
BY-NC-SA 4.0.  OPENITI below and openiti-list.tsv beside this file say which, and
from which state of its files; what it marks as uncorrected OCR is not among
them.  `--openiti few' takes the 35 of OPENITI alone, `--openiti none' nothing.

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

import array
import html
import http.client
import itertools
import json
import multiprocessing
import os
import re
import sqlite3
import sys
import time
import unicodedata
import urllib.request
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor

SITE = "https://www.graeco-arabic-studies.org"
TRIES = 4

SCHEMA = """
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE text (
  id INTEGER PRIMARY KEY, name TEXT UNIQUE, work TEXT, language TEXT,
  kind TEXT, author TEXT, title TEXT, english TEXT, greek TEXT, arabic TEXT,
  translator TEXT, date TEXT, edition TEXT, source TEXT, licence TEXT,
  subject TEXT);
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
-- THE GRAMMAR ITSELF, for the analysis of any word: what may stand before a stem
-- (SIDE 0) and after it (1), the stems, and in FITS which categories go together,
-- PAIR being 0 for before and stem, 1 for stem and after, 2 for before and after.
-- SAID has their features, `gen:m num:s'.
CREATE TABLE affix (side INTEGER, key TEXT, category INTEGER, diac TEXT, said TEXT);
CREATE TABLE stem (
  key TEXT, category INTEGER, diac TEXT, lemma TEXT, pos TEXT, root TEXT,
  gloss TEXT, likely REAL, said TEXT);
CREATE TABLE fits (
  pair INTEGER, one INTEGER, other INTEGER,
  PRIMARY KEY (pair, one, other)) WITHOUT ROWID;
CREATE INDEX affix_key ON affix (side, key);
CREATE INDEX stem_key ON stem (key);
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


# WHAT IS SAID OF A FORM and worth telling; the rest of the file's features are for
# programs that go on from it.
TOLD = ("prc3", "prc2", "prc1", "prc0", "per", "asp", "vox", "mod", "gen", "num",
        "form_gen", "form_num", "stt", "cas", "enc0", "enc1", "correctness")


def told(said):
    """The features SAID that are worth telling, as `gen:m num:s'."""
    out = []
    for name in TOLD:
        value = said.get(name, "")
        # AND IS AND, whether it joins words or sentences.
        if name == "prc2":
            value = value.split("_")[0]
        if value not in ("", "0", "na", "-") and (name, value) != ("correctness", "y"):
            out.append("%s:%s" % (name, value))
    return " ".join(out)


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
        self.affix_rows, self.stem_rows = {}, {}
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
                if section == "STEMS":
                    self.stem_rows[(
                        key, category, diac, re.sub(r"_\d+$", "", said["lex"]),
                        said.get("pos", ""),
                        "" if re.search("[A-Z]", said.get("root", ""))
                        else said.get("root", "").replace(".", " "),
                        ", ".join(g.replace("_", " ")
                                  for g in said.get("gloss", "").split(";") if g),
                        float(said.get("pos_lex_logprob") or -99), told(said))] = 1
                else:
                    self.affix_rows[(int(section == "SUFFIXES"), key, category,
                                     diac, told(said))] = 1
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


AT_WORK = None


def spread(function, things, size):
    """FUNCTION of each of THINGS, in their order, SIZE of them to a process.

    In half the processors, at most eight, where a process can be a copy of this
    one; elsewhere one after another."""
    global AT_WORK
    AT_WORK, things = function, iter(things)
    workers = min(8, (os.cpu_count() or 1) // 2)
    if workers < 2 or "fork" not in multiprocessing.get_all_start_methods() \
            or sys.platform == "darwin":
        yield from map(function, things)
        return
    with multiprocessing.get_context("fork").Pool(workers) as pool:
        # SOME AT A TIME, or all the texts would wait in memory.
        while some := list(itertools.islice(things, size * workers * 4)):
            yield from pool.map(at_work, some, size)


def at_work(thing):
    """What `spread' was given, of THING: a process can only be sent a name."""
    return AT_WORK(thing)


def write_words(db, rows, morphology):
    """ROWS of Arabic, as (TEXT, BLOCK, WORDS), by their words into DB.

    ROWS come in order.  A place is held as one number in an array of its
    word's: thirty million of them as tuples would take gigabytes."""
    numbers, places = {}, []
    for text, block, words in rows:
        for n, word in enumerate(arabic_words(words)):
            if word[1] != ".":
                number = numbers.setdefault(word, len(numbers) + 1)
                if number > len(places):
                    places.append(array.array("Q"))
                places[number - 1].append(text << 48 | block << 24 | n)
    db.executemany("INSERT INTO word VALUES (?,?,?)",
                   [(n, spelled, key) for (spelled, key), n in numbers.items()])
    db.executemany("INSERT INTO place VALUES (?,?,?,?)",
                   ((word, at >> 48, at >> 24 & 0xffffff, at & 0xffffff)
                    for word, those in enumerate(places, 1) for at in those))
    del places
    if not morphology:
        return
    numbered = {}
    number = lambda category: numbered.setdefault(category, len(numbered) + 1)
    db.executemany("INSERT INTO affix VALUES (?,?,?,?,?)",
                   [(side, key, number(category), diac, said) for
                    side, key, category, diac, said in morphology.affix_rows])
    db.executemany("INSERT INTO stem VALUES (?,?,?,?,?,?,?,?,?)",
                   [(row[0], number(row[1])) + row[2:] for row in morphology.stem_rows])
    db.executemany("INSERT INTO fits VALUES (?,?,?)",
                   sorted((pair, number(one), number(other))
                          for pair, table in enumerate(("AB", "BC", "AC"))
                          for one, others in morphology.tables[table].items()
                          for other in others))
    forms = [(lemma, n) for n, lemmas in zip(numbers.values(), spread(
                 lambda word: sorted(morphology.analyse(*word)), numbers, 2000))
             for lemma in lemmas]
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


# ------------------------------------------------------------ OpenITI

OPENITI_SITE = "https://raw.githubusercontent.com/OpenITI"
OPENITI_LICENCE = "https://creativecommons.org/licenses/by-nc-sa/4.0/"
# THE FILES AS THEY WERE when they were read through for this, by their commits.
OPENITI_AT = {"0275AH": "4062e52abe3e15aa12ba492a6cdbd7da57706b3d",
              "0350AH": "9f61352b2c0add43c5290070d6d2a6c48fb0a4dd",
              "0450AH": "5afe2b902fe207f95adcddb603f41d16b959515e",
              "0600AH": "04b9bfef72b663b2acd33b52e7e0180b5db63bc0"}
KINDI = "0275AH", "0256IbnIshaqKindi", "al-Kind\u012b"
FARABI = "0350AH", "0339AbuNasrFarabi", "al-F\u0101r\u0101b\u012b"
AVICENNA = "0450AH", "0428IbnSina", "Ibn S\u012bn\u0101"
AVERROES = "0600AH", "0595IbnRushdHafid", "Ibn Ru\u0161d"
# AUTHOR, FILE, TITLE, ENGLISH and EDITION, the last as the file itself has it.
# Not here: what the translations' own corpus has (al-Farabi on poets, Avicenna's
# Poetics, Averroes on the Parva naturalia), and parts of the Shifa' that stand
# in its Physics or its Logic, but for the De anima, which is cited by Rahman.
OPENITI = [
    (KINDI, "FiCaql.ALCorpus00008-ara1", "Ris\u0101lah f\u012b l-\u02bfaql",
     "On the intellect", "ed. Ab\u016b R\u012bdah 1950"),
    (KINDI, "NawmWaRuya.ALCorpus00010-ara1",
     "Ris\u0101lah f\u012b m\u0101hiyyat al-nawm wa-l-ru\u02bey\u0101", "On sleep and dream",
     "ed. Ab\u016b R\u012bdah 1950"),
    (FARABI, "AlfazMustacmalaFiMantiq.JK010713-ara1.completed",
     "al-Alf\u0101\u1e93 al-musta\u02bfmalah f\u012b l-man\u1e6diq",
     "Utterances employed in logic", None),
    (FARABI, "AraAhlMadina.EShia0010461-ara1",
     "\u0100r\u0101\u02be ahl al-mad\u012bnah al-f\u0101\u1e0dilah",
     "Opinions of the people of the virtuous city", "ed. B\u016b Mul\u1e25im"),
    (FARABI, "FiCaql.ALCorpus00026-ara1", "Ris\u0101lah f\u012b l-\u02bfaql",
     "On the intellect", "ed. Bouyges 1938"),
    (FARABI, "FiCibara.JK010717-ara1.completed",
     "Kit\u0101b f\u012b l-man\u1e6diq: al-\u02bfIb\u0101rah", "On interpretation", None),
    (FARABI, "Huruf.JK010697-ara1.completed", "Kit\u0101b al-\u1e24ur\u016bf",
     "Book of letters", None),
    (FARABI, "IhsaCulum.ALCorpus00036-ara1", "I\u1e25\u1e63\u0101\u02be al-\u02bful\u016bm",
     "Enumeration of the sciences", "ed. Am\u012bn 1968"),
    (FARABI, "Siyasa.Shamela0007228-ara1", "Ris\u0101lah f\u012b l-siy\u0101sah",
     "On politics", "ed. \u02bfAbd al-Mun\u02bfim A\u1e25mad"),
    (AVICENNA, "IsharatWaTanbihat.Shamela0006534BK1-ara1.mARkdown",
     "al-I\u0161\u0101r\u0101t wa-l-tanb\u012bh\u0101t: al-Man\u1e6diq",
     "Pointers and reminders, logic", "ed. Duny\u0101"),
    (AVICENNA, "MaHiyaCishq.Hindawi053714184-ara1",
     "Ris\u0101lah f\u012b m\u0101hiyyat al-\u02bfi\u0161q", "On love", None),
    (AVICENNA, "MacrifatNafsNatiq.Hindawi018403864-ara1",
     "Ris\u0101lah f\u012b ma\u02bfrifat al-nafs al-n\u0101\u1e6diqah",
     "On the rational soul", None),
    (AVICENNA, "Najat.MP002-ara1", "al-Na\u01e7\u0101h", "Salvation", None),
    (AVICENNA, "ShifaIlahiyyat.ALCorpus00013-ara1",
     "Kit\u0101b al-\u0161if\u0101\u02be: al-Il\u0101hiyy\u0101t", "Metaphysics",
     "ed. Marmura 2005"),
    (AVICENNA, "ShifaMantiq.JK010704-ara1.completed",
     "Kit\u0101b al-\u0161if\u0101\u02be: al-Man\u1e6diq", "Logic", None),
    (AVICENNA, "ShifaNafs.ALCorpus00004-ara1",
     "Kit\u0101b al-\u0161if\u0101\u02be: al-Nafs", "De anima", "ed. Rahman 1959"),
    (AVICENNA, "ShifaTabiciyyat.PV20230224-ara1.completed",
     "Kit\u0101b al-\u0161if\u0101\u02be: al-\u1e6cab\u012b\u02bfiyy\u0101t", "Physics",
     "ed. Z\u0101yid"),
    (AVICENNA, "Siyasa.Shamela0007227-ara1.completed",
     "Ris\u0101lah f\u012b l-siy\u0101sah", "On politics",
     "ed. \u02bfAbd al-Mun\u02bfim A\u1e25mad"),
    (AVICENNA, "Tacliqat.Rafed0001723-ara1", "al-Ta\u02bfl\u012bq\u0101t", "Notes",
     "ed. Badaw\u012b"),
    (AVERROES, "FaslMaqal.Shamela0012727-ara1", "Fa\u1e63l al-maq\u0101l",
     "Decisive treatise", "ed. \u02bfIm\u0101rah"),
    (AVERROES, "MaqalaCalaSamacLiAristu.DARE00017-ara1",
     "Maq\u0101lah \u02bfal\u0101 l-s\u0101bi\u02bfah wa-l-\u1e6f\u0101minah min al-sam\u0101\u02bf",
     "On Physics VII and VIII", None),
    (AVERROES, "MaqalaFiBudhur.DARE00016-ara1",
     "Maq\u0101lah f\u012b l-bu\u1e0f\u016br wa-l-zur\u016b\u02bf", "On seeds", None),
    (AVERROES, "MaqayisMukhtalata.DARE00112-ara1",
     "Mas\u02bealah f\u012b l-maq\u0101y\u012bs al-mu\u1e2btali\u1e6dah", "On mixed syllogisms",
     None),
    (AVERROES, "RisalatNafs.Shamela0009737-ara1", "Ris\u0101lat al-nafs",
     "Epitome of the De anima", None),
    (AVERROES, "SharhBurhan.DARE00027-ara1", "\u0160ar\u1e25 kit\u0101b al-burh\u0101n",
     "Long commentary on the Posterior Analytics", None),
    (AVERROES, "SharhMaBacdTabica.DARE00024-ara1",
     "\u0160ar\u1e25 m\u0101 ba\u02bfd al-\u1e6dab\u012b\u02bfah",
     "Long commentary on the Metaphysics", None),
    (AVERROES, "TahafudTahafud.DARE00025-ara1", "Tah\u0101fut al-tah\u0101fut",
     "Incoherence of the incoherence", None),
    (AVERROES, "TalkhisBurhan.DARE00108-ara1", "Tal\u1e2b\u012b\u1e63 kit\u0101b al-burh\u0101n",
     "Middle commentary on the Posterior Analytics", None),
    (AVERROES, "TalkhisCibara.DARE00018-ara1", "Tal\u1e2b\u012b\u1e63 kit\u0101b al-\u02bfib\u0101rah",
     "Middle commentary on De interpretatione", None),
    (AVERROES, "TalkhisKawnWaFasad.DARE00021-ara1",
     "Tal\u1e2b\u012b\u1e63 kit\u0101b al-kawn wa-l-fas\u0101d",
     "Middle commentary on De generatione et corruptione", None),
    (AVERROES, "TalkhisKhitaba.Shamela0000698-ara1", "Tal\u1e2b\u012b\u1e63 al-\u1e2ba\u1e6d\u0101bah",
     "Middle commentary on the Rhetoric", None),
    (AVERROES, "TalkhisQiyas.DARE00107-ara1", "Tal\u1e2b\u012b\u1e63 kit\u0101b al-qiy\u0101s",
     "Middle commentary on the Prior Analytics", None),
    (AVERROES, "TalkhisSafsata.Shamela0021503-ara1", "Tal\u1e2b\u012b\u1e63 al-safsa\u1e6dah",
     "Middle commentary on the Sophistici elenchi", "ed. S\u0101lim 1972"),
    (AVERROES, "TalkhisSamaWaCalam.DARE00109-ara1",
     "Tal\u1e2b\u012b\u1e63 kit\u0101b al-sam\u0101\u02be wa-l-\u02bf\u0101lam",
     "Middle commentary on De caelo", None),
    (AVERROES, "TalkhisShicrLiAristutalis.GRAR000032-ara1",
     "Tal\u1e2b\u012b\u1e63 kit\u0101b al-\u0161i\u02bfr", "Middle commentary on the Poetics",
     "ed. Badaw\u012b 1953")]
# AND MANY MORE, a work on a line, in a file beside this one, which
# tools/openiti-list.py makes: its subject, its century and the state of that
# century's files, the file, the author, the title, the same in Arabic.
OPENITI_LIST = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                            "openiti-list.tsv")
# WHERE OPENITI HAS EACH FROM, by the letters before the number of the file.
LIBRARIES = {"ALCorpus": "Arabic and Latin Corpus, W\u00fcrzburg",
             "ArabCommAph": "Arabic Commentaries on the Hippocratic Aphorisms, Manchester",
             "DARE": "Digital Averroes Research Environment, Cologne",
             "GRAR": "A Digital Corpus for Graeco-Arabic Studies",
             "LAL": "Library of Arabic Literature",
             "MP": "muslimphilosophy.com", "JK": "al-\u01e6\u0101mi\u02bf al-kab\u012br",
             "PAL": "Ptolemaeus Arabus et Latinus, Munich",
             "SAWS": "Sharing Ancient Wisdoms",
             "Sham": "al-Maktabah al-\u0161\u0101milah", "Hindawi": "Hindawi",
             "Shia": "Shia Online Library",
             "EShia": "eShia", "Rafed": "Rafed", "PV": "Rafed"}


def library_of(version):
    """Whom OpenITI has the file VERSION from; `ShamAY1' is as `Sham1'."""
    letters = re.match("[A-Za-z]+", version)[0]
    while letters and letters not in LIBRARIES:
        letters = letters[:-1]
    return LIBRARIES.get(letters, "OpenITI")


def openiti(few=False):
    """The texts of OPENITI, as `listing' has those of the site.

    And those of OPENITI_LIST, but with FEW."""
    those = [("Philosophy", century, OPENITI_AT[century], who + "." + file,
              author, title, english, None, edition)
             for (century, who, author), file, title, english, edition in OPENITI]
    if not few:
        with open(OPENITI_LIST, encoding="utf-8") as file:
            for line in file:
                subject, at, name, author, title, arabic, _ = line.rstrip("\n").split("\t")
                those.append((subject, *at.split("@"), name, author, title,
                              None, arabic, None))
    found = {}
    for subject, century, commit, file, author, title, english, arabic, edition in those:
        who, book, version = file.split(".")[:3]
        library = library_of(version)
        found["openiti-" + file] = {
            "path": "%s/%s/%s/data/%s/%s.%s/%s" % (
                OPENITI_SITE, century, commit, who, who, book, file),
            "work": "openiti_%s.%s" % (who, book), "author": author,
            "title": title, "english": english, "arabic": arabic,
            "edition": edition or library, "subject": subject,
            "source": "OpenITI, %s, from %s" % (file, library)}
    return found


class Marked:
    """A text in OpenITI's mARkdown, read into blocks and marks as a Text is.

    A line with `# ' begins a paragraph, `~~' goes on with it, and `### |' is a
    heading, with a stroke for each step down.  PageV01P023 stands where page 23
    ends; here a page is where it begins."""

    licence = OPENITI_LICENCE
    # A LEAF OF A MANUSCRIPT has two, 12A and 12B.
    PAGE = re.compile(r"PageV(\d+)P(\d+)([A-Z]?)")
    # ITS OWN MARKS, pictures, and the numbers of notes that it does not have; a
    # link may go on over the end of a line.  And the notes of an editor, below a
    # line at the foot of a page.
    NOISE = re.compile(r"!\[[^\]\n]*\]\([^)\n]*\)|\bms\d+\b|</?[A-Za-z]\w*[^<>]{0,400}>"
                       r"|@QUR(?:@|\d+)|@NUM@|\$[A-Z]+_[A-Z]+\$|PageV(?!\d+P\d)[A-Z]\w*"
                       r"|(?:Note|PageBeg)V\w+|\bQS\d+V\d+|&?\b[lg]t;"
                       r"|(?<=\| )(?:AUTO|CHECK)\b|^# \u00ac__[\s\S]*?(?=PageV\d|\Z)"
                       r"|^###MOVED###.*$|\|PARATEXT\||\((?:\d+)\)", re.M)
    # THE QURAN between its own brackets, a verse's halves apart, and what
    # some libraries put for the end of a line.
    SIGNS = ((re.compile("@QB@"), " \ufd3f"), (re.compile("@QE@"), "\ufd3e "),
             (re.compile(r"%~%|(?<![\d%])%(?![\d%])"), "*"),
             (re.compile(r"[|\u00ac\u2310^&_]|#\d*|(?<!\S)[$@]+(?!\S)"), " "))
    # HOW LONG A PARAGRAPH may be: some files have a whole book as one.
    LONG = 12000

    def __init__(self, data):
        whole = data.decode("utf-8-sig")
        body = whole.partition("#META#Header#End#")[2]
        if not body:
            raise ValueError("it has no header")
        self.titles, self.blocks, self.marks = {}, [], []
        # A NUMBER THAT BEGINS A PARAGRAPH is the paragraph's.
        numbered = len(re.findall(r"^# \(\d+\) ", body, re.M)) > 20
        body = self.NOISE.sub(
            lambda m: m[0] if numbered and m[0][0] == "(" else "", body)
        pages = [m for m in self.PAGE.finditer(body) if int(m[2])]
        several = len({int(m[1]) for m in pages}) > 1
        self.pages = [("page", "%d.%d%s" % (int(m[1]), int(m[2]), m[3].lower()),
                       ("%d, p. %d%s" if several else "p. %.0s%d%s")
                       % (int(m[1]), int(m[2]), m[3].lower())) for m in pages]
        self.waiting = self.pages[:1]
        self.turned = 1
        self.words, self.kind, self.broken, self.depth = "", "p", False, []
        for line in body.split("\n"):
            self.line(line)
        self.close()

    def line(self, line):
        head = re.match(r"### (\|+)(.*)", line)
        if head:
            self.close()
            self.broken, self.kind, self.level = False, "head", len(head[1])
            line = re.sub(r"^[\s*]+|\s\*+(?=\s)", " ", head[2])
        elif line.startswith("#"):
            said = re.match(r"# \[(\d+)\] Textus/Commentum", line)
            entry = line.startswith("##")
            line = line.lstrip("#").lstrip(" |$~")
            if said:
                self.close()
                self.kind, self.level, line = "head", 9, "T. " + said[1]
            elif not re.fullmatch(r"[\s\d]*(?:PageV\d+P\d+)?[\s\d]*", line):
                if entry or not self.broken:
                    self.close()
                self.broken = False
        elif line.startswith("~~"):
            line = line[2:]
        if self.kind == "p" and re.fullmatch(r"[\s\d-]+", line):
            return
        at = 0
        for page in self.PAGE.finditer(line):
            self.add(line[at:page.start()])
            at = page.end()
            if int(page[2]):
                if self.kind == "p" and len(self.words) > self.LONG:
                    self.close()
                self.waiting += self.pages[self.turned:self.turned + 1]
                self.turned += 1
                # A PARAGRAPH THAT GOES ON over the page begins again in some.
                self.broken = (self.kind == "p" and bool(self.words.strip())
                               and self.words.rstrip()[-1] not in ".:!\u061f?\u061b")
        self.add(line[at:])
        if head and self.words.strip():
            self.close()

    def add(self, words):
        for sign, other in self.SIGNS:
            words = sign.sub(other, words)
        words = " ".join(words.split())
        if not words:
            return
        self.words += " " if self.words else ""
        for mark in self.waiting:
            self.marks.append((len(self.blocks), len(self.words)) + mark)
        self.waiting = []
        self.words += words

    def close(self):
        words, kind = self.words, self.kind
        self.words, self.kind = "", "p"
        if not words:
            return
        if kind == "head":
            del self.depth[self.level:]
            self.depth += [0] * (self.level - len(self.depth))
            self.depth[-1] += 1
            first = next((i for i, m in enumerate(self.marks)
                          if m[0] == len(self.blocks)), len(self.marks))
            self.marks.insert(first, (
                len(self.blocks), 0, "heading",
                ".".join(str(n) for n in self.depth if n),
                words if len(words) < 60
                else words[:60].rsplit(" ", 1)[0] + " \u2026"))
        self.blocks.append((kind, words))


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


def read(file):
    """The text of FILE, (NAME, DATA), as (NAME, TEXT, None), or what is wrong."""
    name, data = file
    try:
        return name, (Marked if name.startswith("openiti-") else Text)(data), None
    except (ET.ParseError, ValueError) as problem:
        return name, None, str(problem)


def write(out, files, found, morphology=None):
    """FILES, as (NAME, DATA), into a database at OUT, with the MORPHOLOGY."""
    db = sqlite3.connect(out)
    # NO JOURNAL: what is cut short is made anew, under a name of its own.
    db.execute("PRAGMA journal_mode = OFF")
    db.execute("PRAGMA synchronous = OFF")
    db.executescript(SCHEMA)
    unread, several = [], False
    for name, text, problem in spread(read, files, 2):
        several = several or name.startswith("openiti-")
        if problem:
            unread.append((name, problem))
            continue
        said = found.get(name) or {}
        work, kind, language = ((said["work"], "orig", "ar") if "work" in said
                                else work_of(name))
        titles = text.titles
        cursor = db.execute(
            "INSERT INTO text (name, work, language, kind, author, title,"
            " english, greek, arabic, translator, date, edition, source,"
            " licence, subject) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
            (name, work, language, kind, said.get("author"),
             said.get("title") or titles.get("la") or name,
             said.get("english"), titles.get("gr"),
             titles.get("ar") or said.get("arabic"),
             said.get("translator"), said.get("date"), said.get("edition"),
             said.get("source"), text.licence, said.get("subject")))
        key = cursor.lastrowid
        db.executemany("INSERT INTO block VALUES (?,?,?,?)",
                       [(key, n, k, w)
                        for n, (k, w) in enumerate(text.blocks)])
        if language == "gr":
            db.executemany("INSERT INTO greek VALUES (?,?,?)",
                           [(key, n, letters(w))
                            for n, (k, w) in enumerate(text.blocks)])
        db.executemany("INSERT INTO mark VALUES (?,?,?,?,?,?)",
                       [(key,) + m for m in text.marks])
    # THE WORDS FROM THE TABLE, so that the texts are not all held at once.
    write_words(db, db.execute(
        "SELECT text, n, words FROM block WHERE text IN"
        " (SELECT id FROM text WHERE language = 'ar') ORDER BY text, n"), morphology)
    db.executemany("INSERT INTO meta VALUES (?,?)", [
        ("from", SITE),
        ("morphology", "Camel Morph MSA v1.0, (c) 2024 by New York University"
         " Abu Dhabi, CC BY 4.0" if morphology else ""),
        ("attribution", "A Digital Corpus for Graeco-Arabic Studies"
         + ("; OpenITI, CC BY-NC-SA 4.0"
            if several else "")),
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
        (told({"prc2": "wa_conj", "prc1": "0", "gen": "-", "num": "s",
               "correctness": "y"}), "prc2:wa num:s"),
        ((len(grammar.affix_rows), sorted(grammar.stem_rows)[0][:5]),
         (4, ("\u0639\u0644\u0645", "X", "\u0639\u064e\u0644\u0651\u064e\u0645",
              "\u0639\u064e\u0644\u0651\u064e\u0645", "noun"))),
        (work_of("arist_categ-transl-ar2"), ("arist_categ", "transl", "ar")),
        (work_of("anon_gal_detemp-summ_jumal-ar1"),
         ("anon_gal_detemp", "summ", "ar")),
        (wanted(["a-orig-gr1", "a-transl-ar1", "b-orig-gr1", "c-orig-ar1"]),
         ["a-orig-gr1", "a-transl-ar1", "c-orig-ar1"])]
    # OPENITI: a page from where it begins, a paragraph over two pages, a note's
    # number out, a heading in its place, and what is no text left out.
    marked = Marked("""######OpenITI#
#META# x
#META#Header#End#

# PageV00P000
### || * A (1)
# one ms001
~~two PageV01P003 three (2) , four
PageV01P004
# five.
PageV01P005
# 352 86
### |
# [7] Textus/Commentum
# six. PageV02P001
# @QB@ x @QE@ a %~% b <a href="u"
~~class="c">y</a> | 5% z#
# \u00ac____
# note
PageV02P002A
### $DIC_TOP$ entry
""".encode("utf-8"))
    checks += [
        (marked.blocks, [("head", "A"), ("p", "one two three , four five."),
                         ("head", "T. 7"), ("p", "six."),
                         ("p", "\ufd3f x \ufd3e a * b y 5% z"), ("p", "entry")]),
        (marked.marks, [(0, 0, "heading", "1", "A"),
                        (0, 0, "page", "1.3", "1, p. 3"),
                        (1, 8, "page", "1.4", "1, p. 4"),
                        (1, 21, "page", "1.5", "1, p. 5"),
                        (2, 0, "heading", "1.1", "T. 7"),
                        (2, 0, "page", "2.1", "2, p. 1"),
                        (4, 0, "page", "2.2a", "2, p. 2a")]),
        (len(openiti(True)), len(OPENITI)),
        ({len(line.split("\t")) for line in open(OPENITI_LIST, encoding="utf-8")}, {7}),
        (library_of("ShamAY0001-ara1"), LIBRARIES["Sham"])]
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
    chosen = openiti()
    if "--openiti" in arguments:
        at = arguments.index("--openiti")
        if arguments[at + 1] not in ("none", "few"):
            sys.exit("--openiti is followed by none or few")
        chosen = openiti(True) if arguments[at + 1] == "few" else {}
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
    found.update(chosen)
    names += chosen
    if chosen:
        print("and %d of OpenITI" % len(chosen), flush=True)
    kept = sqlite3.connect(part)
    kept.execute("CREATE TABLE IF NOT EXISTS file (name TEXT PRIMARY KEY,"
                 " data BLOB)")
    have = {row[0] for row in kept.execute("SELECT name FROM file")}
    started = time.time()

    def fetch(name):
        local_copy = folder and os.path.join(
            folder, name[8:] if name in chosen else name + ".xml")
        if local_copy and os.path.exists(local_copy):
            with open(local_copy, "rb") as file:
                return file.read()
        return ask(found[name]["path"])

    # THE SITE ONE AT A TIME, and GitHub, which has OpenITI, a few at once.
    done = 0
    for at_once, those in ((1, [n for n in names if n not in chosen]),
                           (8, [n for n in names if n in chosen])):
        those = [name for name in those if name not in have]
        with ThreadPoolExecutor(at_once) as pool:
            # IN TENS, that what came is kept before more is asked for.
            for at in range(0, len(those), 10):
                ten = those[at:at + 10]
                kept.executemany("INSERT INTO file VALUES (?, ?)",
                                 list(zip(ten, pool.map(fetch, ten))))
                kept.commit()
                done += len(ten)
                if done % 50 < 10:
                    print("   %3d of %d, %d s" % (done, len(names) - len(have),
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
    print("Writing the texts and their words ...", flush=True)
    counts, unread = write(made, (
        (name, kept.execute("SELECT data FROM file WHERE name = ?",
                            (name,)).fetchone()[0]) for name in names), found, morphology)
    kept.close()
    os.replace(made, out)
    os.remove(part)
    for name, problem in unread:
        print("   NOT READ: %s, whose XML is at fault: %s" % (name, problem))
    print("%s: %s" % (", ".join("%d %s" % (n, {"gr": "Greek", "ar": "Arabic"}
                                          .get(l, l)) for l, n in counts), out))


if __name__ == "__main__":
    main()
