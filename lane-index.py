#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Lane's Arabic-English Lexicon as one SQLite file, for classicist-lane.el.

    python3 lane-index.py DIR            # fetch what DIR lacks, and make DIR/lane.db
    python3 lane-index.py                # the same in ~/.local/share/classicist/Lane
    python3 lane-index.py DIR --fetch    # fetch the text again, newly corrected
    python3 lane-index.py --self-test

DIR is what `classicist-lane-directory' says in Emacs, a folder `Lane' among the
other lexica for instance.  The text is some 55 MB and stays there as XML.

THE TEXT is the Perseus Digital Library's, "with funding from The U.S. Department
of Education", as corrected against the print by Naveed ul Islam:

    https://github.com/naveedulislam/lan      CC BY-SA 3.0 US

Python 3.7 or later, and nothing that does not come with it.
"""

import glob
import os
import re
import sqlite3
import sys
import unicodedata
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

SITE = "https://raw.githubusercontent.com/naveedulislam/lan/HEAD/db/lexica/ara/lan/"
# IN THE ORDER OF THE LEXICON, which is that of the alphabet.  Its `ua0' is left
# out, being `u_0' once more.
FILES = """u_A0 ub0 ut0 uv0 uj0 u_H0 ux0 ud0 u_0 ur0 uz0 us0 u$0 u_S0 u_D0 u_T0 u_Z0
u_E0 ug0 uf0 uq0 uq1 uq2 uk0 uk1 ul0 ul1 um0 um1 un0 un1 uh0 uh1 uw0 uw1 u_Y0 u_Y1""".split()

SCHEMA = """
CREATE TABLE meta (key TEXT, value TEXT);
-- A ROOT as the lexicon heads it, with the page it begins on.
CREATE TABLE root (id INTEGER PRIMARY KEY, root TEXT, page INTEGER);
-- WHAT IT IS FOUND BY.  RANK is 0 for its own letters, and 1 for what another
-- dictionary may have for them: a weak letter for another, a second one doubled.
CREATE TABLE root_key (key TEXT, rank INTEGER, root INTEGER);
-- SPANS are (KIND FROM TO) each, as Emacs reads them, in characters of TEXT:
-- h the headword, n the number of the form, a Arabic, x Arabic that is another
-- entry, i what is italic, p the number of a page.
CREATE TABLE entry (
  id INTEGER PRIMARY KEY, root INTEGER, n INTEGER, form TEXT, word TEXT,
  text TEXT, spans TEXT);
-- RANK is 0 for a headword and 1 for a word an entry sends the reader to.
CREATE TABLE word (key TEXT, rank INTEGER, entry INTEGER);
CREATE INDEX root_key_key ON root_key (key);
CREATE INDEX word_key ON word (key);
CREATE INDEX entry_root ON entry (root, n);
"""

FOLD = str.maketrans({"\u0623": "\u0627", "\u0625": "\u0627", "\u0622": "\u0627",
                      "\u0671": "\u0627", "\u0649": "\u064a", "\u0624": "\u0648",
                      "\u0626": "\u064a", "\u0640": None, "\u0621": None})
WEAK = "\u0627\u0648\u064a"
OPEN, CLOSE = "\ue000", "\ue001"


def arabic_key(word):
    """WORD without signs, as `classicist-glossga--arabic-key' has it."""
    word = unicodedata.normalize("NFC", word or "").translate(FOLD)
    return "".join(c for c in unicodedata.normalize("NFD", word)
                   if "\u0621" <= c <= "\u064a")


def root_keys(root):
    """What ROOT, as headed, is found by, as (KEY, RANK)."""
    out = {}
    for one in re.findall("[\u0621-\u0652\u0671]+", root):
        key = arabic_key(one)
        out[key] = 0
        if len(key) == 2:
            out.setdefault(key + key[1], 1)
            out.setdefault(key + key, 1)
        for at in range(1, len(key)):
            if key[at] in WEAK:
                for other in WEAK:
                    out.setdefault(key[:at] + other + key[at + 1:], 1)
    return [(key, rank) for key, rank in out.items() if key]


def shape(word):
    """The letters of WORD that show its root, weak ones all alike."""
    key = re.sub("[%s]" % WEAK, "\u0648", arabic_key(word))
    return key[:-1] if len(key) == 3 and key[1] == key[2] else key


def verb_root(word):
    """The root of WORD, a verb in its first form, or "" where it is not plain."""
    key = arabic_key(word)
    if len(key) == 4 and key.endswith("\u0647"):
        key = key[:-1]
    return key if len(key) == 3 else ""


def flatten(element, out):
    """ELEMENT as pieces of text in OUT, what is marked between OPEN and CLOSE."""
    tag, get = element.tag, element.get
    kind = None
    if tag == "pb":
        out.append("%sp[%s]%s" % (OPEN, get("n"), CLOSE))
    elif tag == "milestone":
        # THE LABEL AFTER IT, `-A2-', says which, and is none of Lane's.
        out.append("\ue002")
    elif tag == "itype":
        kind = "n"
    elif tag == "hi":
        kind = "i"
    elif tag == "orth" and get("lang") == "ar":
        short = {"Ba": "\u064e", "Bi": "\u0650", "Bu": "\u064f"}.get(get("orig"))
        if get("type") == "arrow":
            kind = "x"
        elif short and not (element.text or "").startswith("\u064a"):
            # THE AORIST is printed as its vowel, which the text spells out as a
            # word and often wrongly.
            out.append("%sa\u0640%s%s\u200e" % (OPEN, short, CLOSE))
            return
        else:
            kind = "a" if get("orig") else "h"
    elif tag == "foreign" and get("lang") == "ar":
        kind = "a"
    elif tag in ("L", "row"):
        out.append("\ue003")
    if kind:
        out.append(OPEN + kind)
    out.append(element.text or "")
    for child in element:
        flatten(child, out)
        out.append(child.tail or "")
    if kind:
        out.append(CLOSE)
        # A MARK THAT RUNS FROM THE LEFT, or two Arabic words with a comma between
        # them would change places.
        if kind in "axh":
            out.append("\u200e")
    if tag == "quote":
        out.append("\ue003")
    elif tag == "cell":
        out.append("  ")


def entry_text(element):
    """ELEMENT, an entry, as its text and its spans."""
    pieces = []
    flatten(element, pieces)
    # A LINE END of the file is a space, and \\ue003 is one that `flatten' put in.
    text = re.sub(r"\s+", " ", "".join(pieces))

    def sense(match):
        return "\n" + ("\uff1d " if match[1].isupper() else "  \u2015 ")
    text = re.sub("[ \uff1d\u2015]*\ue002 *-([A-Za-z])[0-9]+- *", sense, text)
    text = re.sub(" *\ue002 *", " ", text)
    text = re.sub(" *\ue003[ \ue003]*", "\n    ", text).strip()
    plain, spans, opened, at = [], [], [], 0
    i = 0
    while i < len(text):
        c = text[i]
        if c == OPEN:
            opened.append((text[i + 1], at))
            i += 2
            continue
        if c == CLOSE:
            kind, start = opened.pop()
            if at > start:
                spans.append((start, at, kind))
        else:
            plain.append(c)
            at += 1
        i += 1
    spans.sort()
    return "".join(plain), "(%s)" % " ".join("(%s %d %d)" % (k, s, e)
                                             for s, e, k in spans)


def roots_of(body):
    """The roots of BODY as [HEAD, ENTRIES], those that lost their heading too."""
    out, seen = [], set()
    for division in body.iter("div2"):
        head = division.find("head")
        name = re.sub(r"\s+", " ", "".join(head.itertext())).strip() \
            if head is not None else division.get("n") or ""
        group = [name, []]
        out.append(group)
        for n, entry in enumerate(division.findall("entryFree")):
            form = (entry.findtext(".//itype") or "").strip()
            verb = verb_root(headword(entry)) if form == "1" else ""
            shapes = {shape(one) for one in
                      re.findall("[\u0621-\u0652\u0671]+", group[0])}
            if verb and shape(verb) not in shapes:
                if n:
                    group = [verb, []]
                    out.append(group)
                elif name in seen:
                    # A HEADING MISPRINTED as one there was before.
                    group[0] = verb
            group[1].append(entry)
        seen.add(name)
    return out


def fill_in(root, entry):
    """Put the letters of ROOT where ENTRY has their numbers, as in `1a2a3a'.

    The text has such patterns where a form was never written out."""
    letters = re.findall("[\u0621-\u064a\u0671]", root.split(" ")[0])
    if len(letters) == 2:
        letters.append(letters[1])
    for orth in entry.iter("orth"):
        if orth.get("lang") == "ar" and re.search("[1-4]", orth.text or ""):
            orth.text = re.sub(
                "[1-4]", lambda m: letters[int(m[0]) - 1]
                if int(m[0]) <= len(letters) else m[0], orth.text)


def headword(entry):
    """The word ENTRY is about, as it is printed."""
    for orth in entry.iter("orth"):
        if orth.get("lang") == "ar" and orth.get("type") != "arrow" \
           and not orth.get("orig"):
            return re.sub(r"\s+", " ", "".join(orth.itertext())).strip()
    return entry.get("key") or ""


def word_keys(word, form):
    """What a headword WORD of FORM is found by."""
    keys = []
    for part in [word.split(" ")[0], word]:
        key = arabic_key(part)
        keys.append(key)
        if key.startswith("\u0627\u0644") and len(key) > 4:
            keys.append(key[2:])
        # A VERB is often given with `him'.
        if form and len(key) > 3 and key.endswith("\u0647"):
            keys.append(key[:-1])
    return [key for key in dict.fromkeys(keys) if key]


def articles(bodies):
    """The articles of BODIES as [ROOT, PAGE, ENTRIES], each of them once.

    The Supplement to qaf and to the beginning of kaf is in the text twice, in an
    older state and in a corrected one.  The longer of two is kept."""
    out, known, page = [], {}, 1
    for body in bodies:
        for name, entries in roots_of(body):
            article = [name, page, entries]
            size = 0
            for entry in entries:
                fill_in(name, entry)
                size += len("".join("".join(entry.itertext()).split()))
                for pb in entry.iter("pb"):
                    page = int(pb.get("n"))
            # THE SAME where the letters of the headwords are, and they are about
            # as long.
            words = tuple(arabic_key(headword(e)) for e in entries)
            at, before = known.get((name, words), (None, 0))
            if at is not None and abs(size - before) <= 20 + size // 10:
                if size > before:
                    out[at][2] = entries
                    known[name, words] = at, size
                continue
            known[name, words] = len(out), size
            out.append(article)
    return out


def write(out, bodies):
    """BODIES, the parsed files in their order, into a database at OUT."""
    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.executescript(SCHEMA)
    number = 0
    for name, page, entries in articles(bodies):
        at = db.execute("INSERT INTO root (root, page) VALUES (?,?)",
                        (name, page)).lastrowid
        db.executemany("INSERT INTO root_key VALUES (?,?,?)",
                       [(key, rank, at) for key, rank in root_keys(name)])
        for n, entry in enumerate(entries):
            number += 1
            text, spans = entry_text(entry)
            form = re.sub(r"\.(?=\S)", ". ",
                          (entry.findtext(".//itype") or "").strip())
            word = headword(entry)
            db.execute("INSERT INTO entry VALUES (?,?,?,?,?,?,?)",
                       (number, at, n, form, word, text, spans))
            own = word_keys(word, form)
            sent = {arabic_key("".join(o.itertext())) for o in entry.iter("orth")
                    if o.get("type") == "arrow"} - set(own) - {""}
            db.executemany("INSERT INTO word VALUES (?,?,?)",
                           [(key, 0, number) for key in own]
                           + [(key, 1, number) for key in sorted(sent)])
    db.executemany("INSERT INTO meta VALUES (?,?)", [
        ("from", "https://github.com/naveedulislam/lan"),
        ("licence", "CC BY-SA 3.0 US"),
        ("credit", "Text provided by Perseus Digital Library, with funding from"
         " The U.S. Department of Education; corrected by Naveed ul Islam")])
    counts = [db.execute("SELECT count(*) FROM " + table).fetchone()[0]
              for table in ("root", "entry")]
    db.commit()
    db.close()
    return counts


def fetch(directory, again):
    """What DIRECTORY lacks of the text, or with AGAIN all of it."""
    for n, name in enumerate(FILES, 1):
        path = os.path.join(directory, name + ".xml")
        if os.path.exists(path) and not again:
            continue
        print("   %2d of %d  %s" % (n, len(FILES), name), flush=True)
        request = urllib.request.Request(
            SITE + urllib.parse.quote(name + ".xml"),
            headers={"User-Agent": "classicist-suite"})
        with urllib.request.urlopen(request, timeout=120) as answer:
            data = answer.read()
        ET.fromstring(data)
        # WHOLE OR NOT AT ALL: one broken off must not count as fetched.
        with open(path + ".new", "wb") as file:
            file.write(data)
        os.replace(path + ".new", path)


def self_test():
    """Check the reading on a few invented entries."""
    body = ET.fromstring("""<TEI.2><div2 type="root"><head><foreign lang="ar">\u062f\u0628\u062e</foreign></head>
<entryFree key="\u062f\u0628\u0651\u062e"><form><itype>2</itype> <orth orig="" lang="ar">\u062f\u0628\u0651\u062e</orth></form>, aor.
<form n="infl"><orth orig="Bu" lang="ar">\u062f\u064f3\u064e</orth></form>, <hi rend="ital">He
bent.</hi> \uff1d <milestone unit="sense" n="1"/>-A2- And \u2193 <orth type="arrow" lang="ar">\u0641\u0650\u064a\u0647\u0650</orth>. \u2015
<milestone unit="sense" n="2"/>-b2- <pb n="844"/> End.</entryFree>
<entryFree><form><itype>1</itype> <orth orig="" lang="ar">\u062f\u064e\u0628\u064e\u0631\u064e\u0647\u064f</orth></form> x
<quote><L>one</L> <L>two</L></quote></entryFree></div2></TEI.2>""")
    groups = roots_of(body)
    text, spans = entry_text(groups[0][1][0])
    pattern = ET.fromstring('<entryFree><orth lang="ar">'
                            '\u0623\u064e1\u06522\u064e3\u064e</orth></entryFree>')
    fill_in("\u062f\u0628\u0631", pattern)
    filled = headword(pattern)
    twice = ET.fromstring("<TEI.2>%s</TEI.2>" % "".join(
        '<div2 type="root"><head>\u0642\u062f</head><entryFree><orth lang="ar">'
        "\u0642\u062f</orth> %s</entryFree></div2>" % said
        for said in ("It is so", "It is so.", "x" * 60)))
    checks = [
        ([len("".join(a[2][0].itertext())) for a in articles([twice])], [12, 63]),
        ([g[0] for g in groups], ["\u062f\u0628\u062e", "\u062f\u0628\u0631"]),
        (text, "2 \u062f\u0628\u0651\u062e\u200e, aor. \u0640\u064f\u200e, He bent."
         "\n\uff1d And \u2193 \u0641\u0650\u064a\u0647\u0650\u200e."
         "\n  \u2015 [844] End."),
        (spans.split(")")[:2], ["((n 0 1", " (h 2 6"]),
        (entry_text(groups[1][1][0])[0].split("x")[1], "\n    one\n    two"),
        (dict(root_keys("\u0639\u0628"))["\u0639\u0628\u0628"], 1),
        (dict(root_keys("\u0633\u0639\u0648 and \u0633\u0639\u0649")),
         {"\u0633\u0639\u0648": 0, "\u0633\u0639\u064a": 0, "\u0633\u0639\u0627": 1}),
        (dict(root_keys("\u0645\u0644\u0623\u064e"))["\u0645\u0644\u0627"], 0),
        (word_keys("\u062f\u064e\u0628\u064e\u0631\u064e\u0647\u064f", "1"),
         ["\u062f\u0628\u0631\u0647", "\u062f\u0628\u0631"]),
        (filled, "\u0623\u064e\u062f\u0652\u0628\u064e\u0631\u064e"),
        (len(FILES), 37),
    ]
    wrong = [c for c in checks if c[0] != c[1]]
    for got, wanted in wrong:
        print("   WRONG: %r, and not %r" % (got, wanted))
    print("   lane: %d of %d" % (len(checks) - len(wrong), len(checks)))
    return not wrong


def main(arguments):
    """Do what ARGUMENTS ask."""
    if "--self-test" in arguments:
        return 0 if self_test() else 1
    again = "--fetch" in arguments
    places = [a for a in arguments if not a.startswith("--")]
    data = os.environ.get("XDG_DATA_HOME") or "~/.local/share"
    directory = os.path.expanduser(
        places[0] if places else os.path.join(data, "classicist", "Lane"))
    os.makedirs(directory, exist_ok=True)
    fetch(directory, again)
    print("Reading ...", flush=True)
    made = os.path.join(directory, "lane.db")
    roots, entries = write(made + ".new", (
        ET.parse(os.path.join(directory, name + ".xml")).getroot()
        for name in FILES))
    os.replace(made + ".new", made)
    print("%d roots, %d entries: %s" % (roots, entries, made))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
