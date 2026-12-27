#!/usr/bin/env python3
r"""An apparatus saved out of Oxford Scholarly Editions, filed against the TLG.

    python3 oseo-apparatus.py PAGE.html --corpus tlg --author 0059 --work 008 \
        [--tlg TEXT.tsv] [--short "Duke et al."] --out STORE.eld

WHY THE SAVED PAGE AND NOT A PASTE.  A paste is the apparatus as printed, and
Burnet prints a page only when it changes: the Statesman's paste lost the
names of its first eleven pages, and every note was filed by the reference it
prints -- in the OCT's lineation.  The saved page ties every note to a
MILESTONE in the text, and every milestone carries its full Stephanus
reference: `sortable-milestone="0257d0002-"' is 257d2.  And it carries the
OCT's text, line by line, which is what makes the second half possible.

WHY THE TLG TEXT.  The browser shows the TLG, which is Burnet's text of 1900;
the apparatus is the OCT of 1995.  Where the two divide lines differently a
note filed by the OCT's line lands on the wrong line of the TLG, and where
they read differently there is nothing on the screen to say so.  So the two
texts are ALIGNED word by word, and

  each note goes to the TLG line its LEMMA is on -- the words it is about,
  found on its OCT line and carried across the alignment; a note with no
  Greek lemma goes where the first word of its OCT line goes;

  every place the two texts differ is recorded as a DEPARTURE: what the OCT
  prints, what the TLG prints, and the TLG line.

Words are compared without accents, breathings, case, punctuation or
brackets, so a departure is a different word and not a different accent.

TEXT.tsv is the TLG text, one line to a row, `CITATION<TAB>TEXT', the
citation as `classicist-citation-to-key' writes it: `258.b.1'.  Emacs writes
it; see `classicist-apparatus-import-oseo'.  Without it the notes are filed
by the OCT's own lines and no departures are found.

NOTHING HERE IS SHIPPED.  The page is the reader's, saved from a subscription
they hold; the store this writes stays on their machine.
"""
from collections import Counter
import argparse
import datetime
import difflib
import html.parser
import json
import os
import re
import sys
import unicodedata

LINE_MS = re.compile(r"^(\d{4})([a-e])(\d{4})-$")
# A LINE WITH ONLY ITS NUMBER, `000000034-': Ross's Metaphysics Δ begins so,
# at 1012b34, the page and column coming only with `00001013a-' after.
BARE_MS = re.compile(r"^0{5}(\d{4})-$")
# A PAGE AND COLUMN, or a Stephanus page and section, with no line
COLUMN_MS = re.compile(r"^0*(\d+)([a-e])-$")
# A CITATION BY BOOK AND CHAPTER, and by section where there is one:
# Thucydides' `000000001-000000002-' is 1.2, and `000000001-000000002-
# 000000003-' 1.2.3.  On the first line of what it names, and not a line:
# its lines carry only OSEO's own milestone, `actrade-...-milestone-497'.
CITED_MS = re.compile(r"^(?:\d{9}-){2,}$")
# A LINE SO CITED, as the reader writes its milestone: `c0001.0001.0002.0001-'
# for 1.1.2.1, the TLG's citation -- the line counted from the start of its
# section, the line the section starts on being 1.
LEVELS_MS = re.compile(r"^c((?:\d{4}\.)+\d{4})-$")
OSEO_MS = re.compile(r"^actrade-\d+-milestone-\d+$")


def is_line(value):
    """Whether VALUE is a line's milestone, by page or by levels."""
    return bool(value) and bool(LINE_MS.match(value) or LEVELS_MS.match(value))
# THE GREEK LETTERS, and not the punctuation that Unicode files among them:
# U+0387 the raised dot and U+037E the question mark.  Taken for letters,
# `δημιουργοί·' was a word, and a correction suggested from it put Burnet's
# punctuation into the OCT.
GREEK = r"\u0370-\u037d\u037f-\u0386\u0388-\u03ff\u1f00-\u1fff"
GREEK_WORD = re.compile(r"[%s\u0300-\u036f'’ʼ]+" % GREEK)
STRIP = "\u200e\u200f"


def clean(text):
    for c in STRIP:
        text = text.replace(c, "")
    return text.replace("\xa0", " ")


# LATIN LETTERS STANDING IN FOR GREEK, which the saved Statesman has: a Latin
# `o' for omicron fifteen times, `v' for nu five, `p' for rho and `e' for
# epsilon twice each.  `τακτικὸν' with a Latin o fell into two words and
# matched nothing.  Mapped only inside a word that has Greek in it, so a
# siglum or an editor's name is left alone.
#
# LOWER CASE ONLY, and never in a token with a Latin capital in it: `βTW' is
# three sigla, and mapping its T to a tau made it a Greek word.
LOOKALIKE = str.maketrans({
    "a": "α", "e": "ε", "o": "ο", "v": "ν", "p": "ρ", "r": "ρ", "s": "σ",
    "i": "ι", "k": "κ", "t": "τ", "u": "υ", "x": "χ", "n": "η"})

# CYRILLIC LOOK-ALIKES, which are never right in a Greek text, in either case:
# OSEO's Metaphysics begins `Пάντες', a Cyrillic Pe for the Greek Pi.
CYRILLIC = str.maketrans({
    "А": "Α", "В": "Β", "Г": "Γ", "Е": "Ε", "З": "Ζ", "Н": "Η", "К": "Κ",
    "М": "Μ", "О": "Ο", "П": "Π", "Р": "Ρ", "С": "Σ", "Т": "Τ", "У": "Υ",
    "Ф": "Φ", "Х": "Χ", "а": "α", "в": "β", "г": "γ", "е": "ε", "к": "κ",
    "м": "μ", "н": "η", "о": "ο", "п": "π", "р": "ρ", "с": "ς", "т": "τ",
    "у": "υ", "ф": "φ", "х": "χ"})

# THE GREEK SIGLA, read off the page: `β', `Π', `Π2'.  Added to by `main'.
GREEK_SIGLA = {"β", "Π"}


# THE APPARATUS'S OWN LATIN, never a witness whatever its case: OSEO prints
# `13 ὥσπερ … 17 κινοῦντα Post πάντα 1070b 35 ponenda ci. Christ', and `Post'
# read as a siglum split Christ's transposition in two at the πάντα after it.
APPARATUS_LATIN = {
    "post", "ante", "ad", "inter", "cum", "ex", "in", "et", "sed", "vel",
    "an", "ut", "ponenda", "ponendum", "ponendus", "ponendam", "transp",
    "transposuit", "secl", "del", "om", "add", "coni", "ci", "fort", "vid",
    "cf", "vide", "codd", "cett", "rec", "recc", "mg", "ras", "sup", "lin",
    "corr", "fecit", "scripsit", "legit", "habet", "s", "l"}


def is_sigla(token):
    """Whether TOKEN is sigla rather than a word: `βT', `βTW', `Wsv', `Π1'.

    One with a Latin capital in it, or one beginning with a Greek siglum and
    going on in Latin letters or digits.  A Greek word has neither.  NOR A
    WORD OF THE APPARATUS'S LATIN, `Post' or `Ponenda', capital or not."""
    t = clean(token).strip(".,;:()[]〈〉")
    if not t:
        return False
    if t.lower() in APPARATUS_LATIN:
        return False
    if re.search(r"[A-Z]", t):
        return True
    for g in sorted(GREEK_SIGLA, key=len, reverse=True):
        if t.startswith(g) and re.fullmatch(r"[A-Za-z0-9]*", t[len(g):]):
            return True
    return False


def greekish(raw):
    """RAW with Latin look-alikes made Greek, in each word of it that is
    Greek: one with a Greek letter and no Latin capital.

    WORD BY WORD, not the whole string: applied to a note's head at once it
    made the Latin `om.' a Greek omicron, which joined the lemma forty times,
    and `post' into `ροστ'."""
    def one(word):
        # A BREATHING AND A LATIN CAPITAL, a Greek capital mis-typed: OSEO's
        # Nicomachean Ethics begins a chapter `'H δ' εὔνοια' for Ἡ.
        m = re.fullmatch(r"['’ʽ῾ʼ]([AEHIOY])", word)
        if m:
            return "AEHIOY".translate(str.maketrans("AEHIOY", "ΑΕΗΙΟΥ"))[
                "AEHIOY".index(m.group(1))]
        if not re.search("[%s]" % GREEK, word):
            return word
        word = word.translate(CYRILLIC)
        if re.search(r"[A-Z]", word):
            return word
        return word.translate(LOOKALIKE)
    return re.sub(r"\S+", lambda m: one(m.group(0)), raw)


def norm(word):
    """WORD for comparison: no accents, no case, no punctuation, sigma one."""
    w = unicodedata.normalize("NFD", word)
    w = "".join(c for c in w if unicodedata.category(c) != "Mn")
    w = w.lower().replace("ς", "σ").replace("ϲ", "σ")
    return "".join(c for c in w if "\u03b1" <= c <= "\u03c9")


def accented(word):
    """WORD for comparison WITH its accents, breathings and elision.

    For the cases where only they tell a lemma from a recorded variant:
    `τούτοισι' and the deictic `τουτοισί', `νομίσασʼ' and `νομίσας'.  A grave
    is an acute, being only the word's place in the sentence."""
    w = unicodedata.normalize("NFD", greekish(clean(word)))
    w = w.replace("\u0300", "\u0301").lower()
    w = re.sub("[’ʼ']", "’", w)
    w = "".join(c for c in w if unicodedata.category(c) == "Mn"
                or "\u03b1" <= c <= "\u03c9" or c in "ςϲ’")
    w = w.replace("ς", "σ").replace("ϲ", "σ")
    return unicodedata.normalize("NFC", w)


def words(text):
    """The Greek words of TEXT, as (ORIGINAL, NORMALISED).

    A word wholly in capitals is a SPEAKER -- `ΣΩ.' -- which the TLG prints in
    the line and the OCT sets apart, and is left out of both."""
    out = []
    # AN ELISION ENDS A WORD whether or not a space follows it: `δ’ἡμῖν' and
    # `δ' ἡμῖν' are one text, and read as one word and two they made a
    # departure of nothing.
    raws = [part for raw in clean(text).split()
            for part in re.split(r"(?<=[’ʼ'])(?=\S)", raw) if part]
    for raw in raws:
        for w in GREEK_WORD.findall(greekish(raw)):
            letters = [c for c in w if c.isalpha()]
            if len(letters) >= 2 and all(c.isupper() for c in letters):
                continue
            n = norm(w)
            if n:
                out.append((w, n))
    return out


# THE BRACKETS OF A SUPPLEMENT, as OSEO prints them and as the TLG does
ANGLES = ("⟨<", "⟩>")


def words_marked(text, state, opens="[{", closes="]}"):
    """TEXT's words as `words' gives them, each with whether an editor has
    bracketed it -- (ORIGINAL, NORMALISED, BRACKETED) -- and STATE carried
    from line to line: a list, [DEPTH, WORDS SINCE IT OPENED].

    OPENS and CLOSES the brackets counted: by default the rejecting ones;
    ANGLES gives the words an editor has supplied, `⟨ἢ⟩', instead.

    A BRACKETED WORD IS ONE THE EDITOR PRINTS AND REJECTS: Burnet's `Τάχα δέ
    [γε]'.  `[ ]' and `{ }' both, editions differing in which they use --
    older ones put much in `[ ]', modern ones keep `{ }' for deletions.  A
    bracket opened and closed in one token counts for nothing, the TLG's
    speakers being `{ΞΕ.}' and `{ΝΕ. ΣΩ.}'; one left open past thirty words
    is a stray mark, and dropped."""
    out = []
    raws = [part for raw in clean(text).split()
            for part in re.split(r"(?<=[’ʼ'])(?=\S)", raw) if part]
    for raw in raws:
        g = greekish(raw)
        pos = 0
        for m in GREEK_WORD.finditer(g):
            before = raw[pos:m.start()]
            state[0] += sum(before.count(c) for c in opens)
            state[0] -= sum(before.count(c) for c in closes)
            state[0] = max(state[0], 0)
            pos = m.start()
            w = m.group(0)
            letters = [c for c in w if c.isalpha()]
            if len(letters) >= 2 and all(c.isupper() for c in letters):
                continue
            n = norm(w)
            if n:
                if state[0] > 0:
                    state[1] += 1
                    if state[1] > 30:
                        state[0], state[1] = 0, 0
                else:
                    state[1] = 0
                out.append((w, n, state[0] > 0))
        rest = raw[pos:]
        state[0] += sum(rest.count(c) for c in opens)
        state[0] -= sum(rest.count(c) for c in closes)
        state[0] = max(state[0], 0)
    return out


# OSEO'S CLASSES FOR THE KINDS OF NOTE, and what this calls them.  The
# apparatus is `paradiamond' and read apart; `Other external' has no class of
# its own and is `other'.
NOTE_KINDS = (("paradot", "commentary"),
              ("secondaryscholarship", "scholarship"),
              ("dictionarydefinition", "dictionary"))


class Page(html.parser.HTMLParser):
    """The saved page, read for its lines, its notes and its sigla."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.milestones = {}          # id -> sortable value
        self.lines = []               # [(KEY, TEXT)] in order
        self.notes = []               # [(MILESTONE-ID, PIECES)]
        self.sigla = {}               # siglum -> what it means
        self.editors = None
        self.published = None
        self.stack = []               # [(TAG, ROLE)]
        self.line = None
        self.container = None         # milestone id of the note container
        self.pieces = None            # [(TEXT, IN-ABBR)] of the current note
        self.abbr = None              # title of the abbr being read
        self.meta = None
        # THE OTHER KINDS OF NOTE, which are not read against anything: an
        # editor's commentary (`paradot', Ross's Metaphysics), OUP's pointers
        # to the literature (`secondaryscholarship'), a dictionary's entries
        # (`dictionarydefinition', the OLD in Cicero).  Each as
        # {kind, mid, value, paras, bold, href, entry}.
        self.others = []
        self.other = None
        # LINES WITH ONLY THEIR NUMBER, waiting for the milestone after:
        # [{line, id, n, next}]; see `resolve_bare'.
        self.bare = []
        self.unresolved = []
        # EVERY ABBREVIATION ON THE PAGE, with its title: an edition's SIGLA
        # page is a list of them, `E = Parisinus gr. 1853, saec. x'.
        self.abbreviations = {}
        self.any_abbr = None        # [TITLE, TEXT] of the one being read
        # LINES CITED BY LEVELS, Thucydides': the section the page is in,
        # whether the next line is its first, and the lines waiting for
        # their milestone -- given once the page is read, the depth being
        # the most levels any milestone has.  See `resolve_levels'.
        self.section = None
        self.section_fresh = False
        self.cited = []             # [{line, id, section, n}]
        # THE OCT'S PAGE AND PAGE LINE OF EACH SUCH LINE, by milestone: what
        # its apparatus numbers the notes by, `5 ᾖσαν'.
        self.oct_page = None
        self.page_line = {}         # milestone id -> (OCT PAGE, LINE)
        self.line_id = None
        # THE EDITORS IN THE PAGE'S METADATA, for a page without the heading
        # that names them: OSEO's Thucydides V-VIII has none, and was taken
        # for another edition than the TLG's, which is the same.
        self.meta_editors = []
        # THE CHAPTERS, as the OCT prints them and OSEO keeps them: a bold
        # number in the text, `<b>2</b>', before the chapter's first line --
        # which the TLG, numbering by Bekker's pages only, does not have.
        # [{"n": N, "row": the line's [KEY, TEXT]}]; the row, and not its
        # index, so that resolve_bare's numbers reach it.
        self.chapters = []
        self.chapter_next = None      # a number read, its line not yet begun
        self.bold = None              # the text of a <b> in the main text
        self.in_text = False          # past the work's first milestone
        self.titled = False           # the page opens with a book's title

    def take_chapter(self):
        """The line just begun is the first of the chapter read before it."""
        if self.chapter_next is not None:
            self.chapters.append({"n": self.chapter_next,
                                  "row": self.lines[-1]})
            self.chapter_next = None

    def feed(self, data):
        super().feed(data)
        self.resolve_bare()
        self.resolve_levels()
        if not self.editors and self.meta_editors:
            self.editors = "%s (%s)" % (" and ".join(self.meta_editors),
                                        "eds" if len(self.meta_editors) > 1
                                        else "ed.")

    def resolve_levels(self):
        """Give each line cited by levels its milestone.

        THE DEPTH IS THE PAGE'S: Thucydides' chapter milestone has two
        numbers and its section milestones three, and the chapter's first
        section is 1 -- so a short milestone is filled out with 1s to the
        most levels any milestone on the page has."""
        if not self.cited:
            return
        depth = max(len(c["section"]) for c in self.cited)
        for c in self.cited:
            levels = list(c["section"]) + [1] * (depth - len(c["section"]))
            v = "c%s.%04d-" % (".".join("%04d" % x for x in levels), c["n"])
            self.lines[c["line"]][0] = v
            self.milestones[c["id"]] = v
        self.cited = []

    def resolve_bare(self):
        """Give each line that has only its number its page and column.

        SMALLER THAN THE LINE AFTER IT, it is in that line's column.  Before
        a column's first line, or larger, it is in the column before: in
        Bekker the column before `a' is the previous page's `b'.  Stephanus
        has five sections and the one before `a' is not known: such a line
        is left as it is and listed in `unresolved'."""
        bekker = not any(LINE_MS.match(v) and v[4] in "cde"
                         for v, _ in self.lines)
        drop = []
        for b in self.bare:
            nxt = b["next"] or b.get("column")
            # A PAGE, NOT A LINE: Slings' Republic marks each Stephanus page
            # `000000595-', followed by 595a.  Not a line; its text, if any,
            # is the line before's.
            if nxt is not None and nxt[0] == b["n"]:
                drop.append(b["line"])
                continue
            if nxt is None:
                self.unresolved.append(b["n"])
                continue
            page, col, line = nxt
            if line is not None and b["n"] < line:
                at = (page, col)
            elif col != "a":
                at = (page, chr(ord(col) - 1))
            elif bekker:
                at = (page - 1, "b")
            else:
                self.unresolved.append(b["n"])
                continue
            v = "%04d%s%04d-" % (at[0], at[1], b["n"])
            self.lines[b["line"]][0] = v
            self.milestones[b["id"]] = v
        for i in sorted(drop, reverse=True):
            if i > 0:
                self.lines[i - 1][1] += self.lines[i][1]
            del self.lines[i]
        self.bare = []

    def role(self):
        for _, r in reversed(self.stack):
            if r:
                return r
        return None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        cls = (a.get("class") or "").split()
        role = None
        if tag == "meta" and (a.get("property") or "").endswith(
                "schema.org/editor") and a.get("content"):
            name = clean(a["content"]).strip()
            if name and name not in self.meta_editors:
                self.meta_editors.append(name)
        if tag == "b" and self.in_text and self.pieces is None and \
                self.other is None and self.role() in (None, "text"):
            self.bold = ""
        if tag == "span" and "lineMilestone" in cls and a.get("id"):
            v = a.get("sortable-milestone") or ""
            self.milestones[a["id"]] = v
            full = LINE_MS.match(v)
            column = COLUMN_MS.match(v) if not full else None
            # THE FIRST LINE WITH ITS NUMBER WHOLE decides, column milestones
            # passed over: Ross's Δ has 34, 35, `00001013a-', 1013a1 -- past
            # 1, so the column before; his Ε has 2, 3, then 1025b4 -- short
            # of it, so its column.  A column milestone is the fallback, for
            # bare lines with no numbered line after them.
            for b in self.bare:
                if b["next"] is None and full:
                    b["next"] = (int(full.group(1)), full.group(2),
                                 int(full.group(3)))
                elif b["next"] is None and column and not b.get("column"):
                    b["column"] = (int(column.group(1)), column.group(2),
                                   None)
            if CITED_MS.match(v):
                self.section = tuple(int(x) for x in v.split("-") if x)
                self.section_fresh = True
            elif OSEO_MS.match(v) and self.section is not None:
                n = 1 if self.section_fresh else self.cited[-1]["n"] + 1
                self.section_fresh = False
                self.cited.append({"line": len(self.lines), "id": a["id"],
                                   "section": self.section, "n": n})
                self.line = v
                self.line_id = a["id"]
                self.lines.append([v, ""])
            if v == "title-" or full or BARE_MS.match(v):
                self.in_text = True
            if v == "title-":
                self.titled = True
            if full:
                self.line = v
                self.lines.append([v, ""])
                self.take_chapter()
            elif BARE_MS.match(v) and not (self.lines
                                           and self.lines[-1][0] == v):
                self.bare.append({"line": len(self.lines), "id": a["id"],
                                  "n": int(BARE_MS.match(v).group(1)),
                                  "next": None})
                self.line = v
                self.lines.append([v, ""])
                self.take_chapter()
        if tag == "div" and "paratextContainer" in cls:
            if "paradiamond" in cls:
                self.container = next((c[len("legend-"):] for c in cls
                                       if c.startswith("legend-")), None)
                role = "apparatus"
            else:
                role = "other-note"
                self.other = {
                    "kind": next((k for c, k in NOTE_KINDS if c in cls),
                                 "other"),
                    "mid": next((c[len("legend-"):] for c in cls
                                 if c.startswith("legend-")), None),
                    "value": None, "paras": [], "bold": "", "href": None,
                    "entry": None}
        elif self.other is not None and tag == "span" \
                and "note-legend" in cls:
            self.other["value"] = a.get("sortable-milestone")
            role = "skip"
        elif self.other is not None and tag == "div" and "notep" in cls:
            self.other["paras"].append("")
            role = "other-p"
        elif self.other is not None and tag == "span" and "locus" in cls:
            role = "skip"
        elif self.other is not None and tag == "b" \
                and self.role() == "other-p":
            role = "other-bold"
        elif self.other is not None and tag == "a" \
                and self.role() in ("other-p", "other-bold"):
            if a.get("data-dictionaryid") and not self.other["entry"]:
                self.other["entry"] = (a.get("data-dictionaryid"),
                                       a.get("data-entryid"))
            elif self.other["kind"] == "scholarship" and \
                    not self.other["href"] and a.get("href"):
                self.other["href"] = a.get("href")
        elif tag == "div" and "notep" in cls and self.role() == "apparatus":
            self.pieces = []
            role = "notep"
        elif tag == "span" and "textNode" in cls and self.role() is None:
            role = "text"
        elif tag == "span" and "page-break" in cls:
            role = "oct-page"
        elif tag == "span" and "lineNumber" in cls and self.cited and \
                ("intermediate" in cls or "primary" in cls):
            role = "page-line"
        elif tag == "span" and ("speaker" in cls or "lineNumber" in cls
                                or "legend" in cls):
            role = "skip"
        elif tag == "abbr" and self.pieces is not None:
            self.abbr = a.get("title")
        elif tag == "abbr" and a.get("title"):
            self.any_abbr = [a.get("title"), ""]
        elif "editors" in cls:
            role = "editors"
        elif "metadataLabel" in cls:
            role = "meta-label"
        elif "metadataValue" in cls:
            role = "meta-value"
        if tag in ("br", "img", "input", "meta", "link", "hr"):
            return
        self.stack.append((tag, role))

    def handle_endtag(self, tag):
        if tag == "b" and self.bold is not None:
            if self.bold.strip().isdigit():
                self.chapter_next = int(self.bold.strip())
            self.bold = None
        if tag == "abbr":
            self.abbr = None
            if self.any_abbr is not None:
                k = clean(self.any_abbr[1]).strip()
                if k:
                    self.abbreviations.setdefault(
                        k, re.sub(r"\s+", " ", self.any_abbr[0]).strip())
                self.any_abbr = None
        while self.stack:
            t, r = self.stack.pop()
            if r == "notep" and self.pieces is not None:
                self.notes.append((self.container, self.pieces))
                self.pieces = None
            if r == "other-bold" and self.other is not None \
                    and self.other["bold"].strip():
                self.other["bold-done"] = True
            if r == "other-note" and self.other is not None:
                self.others.append(self.other)
                self.other = None
            if t == tag:
                break

    def handle_data(self, data):
        if self.bold is not None:
            self.bold += data
        if self.any_abbr is not None:
            self.any_abbr[1] += data
        r = self.role()
        if self.other is not None and r in ("other-p", "other-bold"):
            if self.other["paras"]:
                self.other["paras"][-1] += data
            if r == "other-bold" and not self.other.get("bold-done"):
                self.other["bold"] += data
        elif self.pieces is not None and r in ("notep",):
            if self.abbr is not None:
                siglum = clean(data).strip()
                if siglum:
                    self.sigla.setdefault(siglum, self.abbr)
                self.pieces.append((data, True))
            else:
                self.pieces.append((data, False))
        elif r == "oct-page":
            m = re.search(r"\d+", data)
            if m:
                self.oct_page = int(m.group(0))
        elif r == "page-line":
            if data.strip().isdigit() and self.line_id:
                self.page_line[self.line_id] = (self.oct_page,
                                                int(data.strip()))
        elif r == "text" and self.line is not None:
            self.lines[-1][1] += data
        elif r is None and self.line is not None and self.stack and \
                self.stack[-1][0] == "li" and re.search("[%s]" % GREEK, data):
            # GREEK OUTSIDE ANY TEXT SPAN, straight in the line: Ross's
            # Metaphysics 1041b13 prints the letters of its example so,
            # `β̅ α̅', overlined.
            self.lines[-1][1] += " " + data + " "
        elif r == "editors" and self.editors is None:
            if data.strip():
                self.editors = clean(data).strip()
        elif r == "meta-label":
            self.meta = clean(data).strip()
        elif r == "meta-value" and self.meta and data.strip():
            if self.meta.lower().startswith("published in print"):
                self.published = self.published or clean(data).strip()


REF = re.compile(r"^\s*(?:(\d{3,4})\s+)?([a-e])\s*(\d+)\s+")
RANGE_END = re.compile(r"^\s*[-–—]\s*(?:(\d{3,4})\s*)?(?:([a-e])\s*)?(\d+)\s+")


def rekey_notes(p):
    """Give every note of page P a line's milestone.

    SOME HANG FROM ONE THAT IS NOT A LINE'S: OSEO's Laws 6 has `e 1 δὴ] δὲ
    Stob.' under `00000751e-', a page and section with no line, and a book
    can have notes under its title's.  The note's own reference gives the
    section and line; the page comes from the milestone, or from the page's
    first line under a title.  A note with no reference takes the line of
    the note before it under the same milestone, as a continuation does."""
    first = None
    for value, _ in p.lines:
        if is_line(value):
            first = key_of(value)[0]
            break
    last = {}
    for n, (mid, pieces) in enumerate(p.notes):
        value = p.milestones.get(mid) or ""
        if is_line(value):
            continue
        ref = REF.match(clean("".join(t for t, _ in pieces)))
        if not ref and mid in last:
            p.notes[n] = (last[mid], pieces)
            continue
        sm = re.match(r"0*(\d+)([a-e])?-", value)
        page_ = (int(ref.group(1)) if ref and ref.group(1) else
                 int(sm.group(1)) if sm else first)
        if page_ is None:
            continue
        section = ref.group(2) if ref else (
            sm.group(2) if sm and sm.group(2) else "a")
        line = int(ref.group(3)) if ref else 1
        made = "%04d%s%04d-" % (page_, section, line)
        new_id = "%s#%s" % (mid, made)
        p.milestones[new_id] = made
        p.notes[n] = (new_id, pieces)
        last[mid] = new_id


def strip_page_lines(p):
    """Take the OCT's page line off the notes of page P that begin with it.

    THUCYDIDES' APPARATUS NUMBERS ITS NOTES BY THE PRINTED PAGE'S LINE,
    `5 ᾖσαν F g', and each hangs on the line it numbers.  The number is not
    the TLG's -- that line is 1.1.1.5, the next note's `8 δὴ μεγίστη' is on
    1.1.2.2 -- so it is taken off where it is the note's own page line, as a
    Stephanus reference is, and every reader of the note sees the note.  A
    number naming another line is left, and counted.  Returns how many."""
    other = 0
    for n, (mid, pieces) in enumerate(p.notes):
        at = p.page_line.get(mid)
        if not at or not pieces or pieces[0][1]:
            continue
        m = re.match(r"^(\s*)(\d{1,3})(?=\s)", pieces[0][0])
        if not m:
            continue
        if int(m.group(2)) == at[1]:
            p.notes[n] = (mid, [(pieces[0][0][m.end():], False)]
                          + list(pieces[1:]))
        else:
            other += 1
    return other


def key_of_cite(text):
    """A citation as the reader types it, `1036b29' or `1036b.29' or Thucydides'
    `1.1.2.1', as a key; None if it is neither."""
    t = re.sub(r"\s+", "", text or "")
    m = re.match(r"^(\d+)([a-e])\.?(\d+)$", t)
    if m:
        return (int(m.group(1)), m.group(2), int(m.group(3)))
    if re.match(r"^\d+(?:\.\d+)+$", t):
        return tuple(int(x) for x in t.split("."))
    return None


def elsewhere(key, note, oct_text):
    """The line of the page's other column, same number, where NOTE's words
    are -- for a note OSEO files in the wrong column: Ross's `29 τι Ab Al.
    Asc.: τι ἴσως EJΓ' under 1036a29 is about b29's γάρ τι.  None if none
    is, or the key is not by page and column."""
    if len(key) != 3 or not isinstance(key[1], str):
        return None
    mine = {norm(w) for w in re.findall(r"\S+", note)
            if re.search("[%s]" % GREEK, w) and not is_sigla(w) and norm(w)}
    best, most = None, 0
    for col in "abcde":
        k = (key[0], col, key[2])
        if col == key[1] or k not in oct_text:
            continue
        there = {n for _, n in words(oct_text[k])}
        hits = len(mine & there)
        if hits > most:
            best, most = k, hits
    return best


def lemma_run(text):
    """The first run of Greek in TEXT's lemma part, normalised: the words a
    note is about.  Its reference off; up to three words."""
    t = re.sub(r"^\s*(?:\d{3,4}\s*[a-e]?\s+)?(?:[a-e]\s*)?\d+"
               r"(?:\s*[,–-]\s*\d+)?\.?\s+", "", text)
    head = re.split(r"\]|:(?![^()]*\))", t, maxsplit=1)[0]
    run = []
    for tok in head.split():
        greek = re.search("[%s]" % GREEK, tok) and not is_sigla(tok)
        if greek and norm(tok):
            run.append(norm(tok))
            if len(run) == 3:
                break
        elif run:
            break
    return run


ORDINAL_WORD = re.compile(r"(?:pr|alt|tert|quart|ult|prius|alterum)\.?")


def lexical(word):
    """WORD's letters with its breathing and iota subscript, its accents off:
    what tells the article ἡ from the conjunction ἢ and the relative ᾗ,
    and lets ἥ τε stay the article it is."""
    w = unicodedata.normalize("NFD", word.lower())
    return "".join(c for c in w if c.isalpha() or c in "\u0313\u0314\u0345")


def lexical_alternative(b, tlg_lines, j, printed):
    """The TLG word to take for a one-word lemma PRINTED where J was found
    by its letters alone: J itself, unless J is another word -- ἡ for the
    lemma ἢ, ᾗ for ἡ, ἐν for ἕν -- and the line has the word itself, when
    the one of those nearest J.  At 1019a16, `ἡ ἐν ἑτέρῳ ἢ ᾗ ἕτερον', the
    notes on ἢ and on ᾗ had all been put on the first ἡ."""
    k = b[j][2]
    if not printed or lexical(b[j][0]) == lexical(printed):
        return j
    lo, hi = tlg_lines[k]
    alt = [x for x in range(lo, hi + 1)
           if b[x][2] == k and b[x][1] == b[j][1]
           and lexical(b[x][0]) == lexical(printed)]
    return min(alt, key=lambda x: abs(x - j)) if alt else j


def tlg_position(aligned, tlg_lines, place_i, n_first, end_i, vspan,
                 ell_end, printed=None):
    """Where the TLG prints a note's lemma, as a dict of `cite', `words',
    `occurrence', and for a range or a lemma over a line break `end-cite',
    `end-words', `end-occurrence'; with `lemma', the lemma to print.

    FROM WHAT PLACING THE NOTE FOUND: the OCT word the lemma begins at
    (PLACE_I, N_FIRST words), or the TLG words a bare reading stands for
    (VSPAN); the OCT word a range ends at (END_I), or the word after an
    ellipsis (ELL_END, its line or None for the lemma's own).  Empty where
    nothing was found, or the TLG has no words there."""
    b = aligned.b

    def run(js):
        k = b[js[0]][2]
        seq = [b[x][1] for x in js]
        lo = tlg_lines[k][0]
        occ = 1 + sum(1 for q in range(lo, js[0])
                      if [b[y][1] for y in range(q, q + len(seq))] == seq
                      and all(b[y][2] == k for y in range(q, q + len(seq))))
        return cite(k), " ".join(b[x][0] for x in js), occ

    if vspan:
        j1, j2 = vspan
    elif place_i is not None:
        span = aligned.tlg_span(place_i, place_i + max(n_first, 1))
        if not span:
            return {}
        j1, j2 = span
    else:
        return {}
    if j2 <= j1:
        return {}
    if not vspan and n_first == 1 and j2 == j1 + 1 and end_i is None \
            and not ell_end:
        j1 = lexical_alternative(b, tlg_lines, j1, printed)
        j2 = j1 + 1
    # THE TLG WORD IT BEGINS AT, for the check of a line's order; taken
    # off by the caller and not written
    out = {"_start": j1}
    # A RANGE: its first word and its last
    je = None
    if end_i is not None:
        sp = aligned.tlg_span(end_i, end_i + 1)
        if sp and sp[1] > sp[0]:
            je = sp[1] - 1
    elif ell_end:
        line, word = ell_end[:2]
        # THE NTH OCCURRENCE, counting the lemma's own as the first: 2 for
        # `bis', 3 for `ter'; otherwise the next
        nth = ell_end[2] if len(ell_end) > 2 else 2
        ws = [norm(x) for x in word.split()] or [norm(word)]
        k0 = b[j1][2]
        want = line if line else k0
        seen = 1
        for x in range(j1 + 1, len(b)):
            if b[x][2] != want and b[x][2] > want:
                break
            if b[x][2] == want and [y[1] for y in b[x:x + len(ws)]] == ws:
                seen += 1
                if seen == nth:
                    je = x + len(ws) - 1
                    break
    if je is not None and je > j1:
        out["cite"], out["words"], out["occurrence"] = run([j1])
        out["end-cite"], out["end-words"], out["end-occurrence"] = run([je])
        out["lemma"] = "%s … %s" % (b[j1][0], b[je][0])
        return out
    # A LEMMA: its words on its first line, and on its last where it runs
    # over a line break
    k1, kl = b[j1][2], b[j2 - 1][2]
    out["cite"], out["words"], out["occurrence"] = run(
        [x for x in range(j1, j2) if b[x][2] == k1])
    # OVER ONE LINE BREAK, the lemma whole: `τούτων τῶν χρωμάτων', the TLG
    # breaking `τού- | των' there, is found across the two lines by its
    # words together, its occurrence that of its words on the first
    if kl != k1 and tlg_lines[kl][0] == tlg_lines[k1][1] + 1:
        out["words"] = " ".join(b[x][0] for x in range(j1, j2))
    elif kl != k1:
        out["end-cite"], out["end-words"], out["end-occurrence"] = run(
            [x for x in range(j1, j2) if b[x][2] == kl])
    out["lemma"] = re.sub(r"-\s+", "", " ".join(b[x][0]
                                                for x in range(j1, j2)))
    return out


def column_shifts(notes, oct_text, moved=None):
    """Batches of notes OSEO files under the wrong column of a page.

    NOTES are (CITE, NOTE, KEY).  A note FITS a line where every word of its
    lemma run is on it.  Where at least three notes of a column fit not
    their own line but the same-numbered line of the page's same other
    column, and they are at least half that column's notes which do not fit
    their own lines, they are a batch: [{from, to, notes: [{cite, note,
    move}]}].  Ross's 1036a holds twelve of 1036b's notes -- `καὶ pr. AbΓ'
    on a line with no καί, b11 having three.

    MOVED, {(PAGE, FROM, TO): N}, counts the reader's moves already made
    from one column to another: a note left over after them is offered with
    them, though it is one -- `αἱ σάρκες Ab', after thirteen were moved."""
    moved = moved or {}
    def fits(run, key):
        line = oct_text.get(key)
        if not run or line is None:
            return False
        there = {n for _, n in words(line)}
        if all(w in there for w in run):
            return True
        # ITS LONGEST WORD AND HALF ITS WORDS: `αἱ σάρκες Ab' is Ab adding
        # the article to b11's σάρκες, and αἱ is not on the line
        longest = max(run, key=len)
        return len(longest) >= 4 and longest in there and \
            2 * sum(1 for w in run if w in there) >= len(run)
    by_col = {}
    for c, note, key in notes:
        if len(key) != 3 or not isinstance(key[1], str) or \
                not isinstance(key[2], int):
            continue
        run = lemma_run(note)
        if not run or fits(run, key):
            continue
        col = by_col.setdefault((key[0], key[1]), {"misfit": 0, "to": {}})
        col["misfit"] += 1
        for other in "abcde":
            k = (key[0], other, key[2])
            if other != key[1] and fits(run, k):
                col["to"].setdefault(other, []).append(
                    {"cite": c, "note": note, "move": cite(k)})
    out = []
    for (page, col), d in sorted(by_col.items()):
        for other, moves in sorted(d["to"].items(), key=lambda x: -len(x[1])):
            before = moved.get((page, col, other), 0)
            if len(moves) + before >= 3 and \
                    (len(moves) + before) * 2 >= d["misfit"] + before:
                out.append({"from": "%d%s" % (page, col),
                            "to": "%d%s" % (page, other), "notes": moves})
            break
    return out


def key_of(value):
    m = LINE_MS.match(value)
    if m:
        return (int(m.group(1)), m.group(2), int(m.group(3)))
    m = LEVELS_MS.match(value)
    return tuple(int(x) for x in m.group(1).split("."))


def lemma(pieces):
    """(WORDS, END, MODEL) of a note, from its PIECES as the page gives them.

    WORDS are the Greek it is about, normalised: the text BEFORE THE FIRST
    SIGLUM, the page marking every siglum as an abbreviation -- `β' is a
    Greek letter, and read as text it made `διαναπαύσωμεν β' a lemma nothing
    contains.  And before a `]' or a `:', which end a lemma in either model.

    END is (PAGE SECTION LINE WORD) for `καὶ-8 ἀκηκόαμεν', parts nil where the
    note leaves them to the start.  MODEL is `]' or `:'."""
    head = []
    for text, in_abbr in pieces:
        if in_abbr:
            break
        head.append(text)
    t = REF.sub("", clean("".join(head)), count=1)
    # A REFERENCE LEFT, Ross's `981a 2', `26', `21–22', `29, 30' at the head
    # of a note: taken off, or no word of the lemma was read and nothing was
    # looked for -- 180 lemmata found of Metaphysics A's 581 notes
    t = re.sub(r"^\s*(?:\d{3,4}\s*[a-e]?\s+)?(?:[a-e]\s*)?\d+"
               r"(?:\s*[,–-]\s*\d+)?\.?\s+", "", t)
    model = "]" if "]" in t else ":"
    t = re.split(r"[\]:]", t, maxsplit=1)[0]
    t = greekish(t)
    first = []
    occurrence = 1
    rest = t
    while True:
        # A DIGIT RIGHT AFTER A WORD is its occurrence on the line: `καὶ1 et
        # καὶ3' is the first and the third καί.  Not a range, which a dash
        # introduces.
        m = re.match(r"\s*([%s\u0300-\u036f'’ʼ]+)(\d?)(?![\d])" % GREEK, rest)
        if not m:
            break
        # A SIGLUM THE PAGE DID NOT MARK ends the lemma too: 259e5 prints
        # `γνούσῃ β, corr. vel T' with the β as bare text, and read as a
        # word it made `γνούσῃ β' a lemma no line has.
        if is_sigla(m.group(1)):
            break
        if not first and m.group(2):
            occurrence = int(m.group(2))
        first.append(m.group(1))
        rest = rest[m.end():]
    end = None
    m = RANGE_END.match(rest)
    if first and m:
        after = rest[m.end():]
        w = re.match(r"\s*([%s\u0300-\u036f'’ʼ]+)" % GREEK, after)
        if w:
            end = (m.group(1), m.group(2), int(m.group(3)), w.group(1))
    return [norm(w) for w in first if norm(w)], end, model


def lemma_words(pieces):
    """A note's lemma words as (ORIGINAL, NORMALISED), read as `lemma' reads
    them: before the first siglum, and before a `]' or a `:'."""
    head = []
    for text, in_abbr in pieces:
        if in_abbr:
            break
        head.append(text)
    t = REF.sub("", clean("".join(head)), count=1)
    t = re.split(r"[\]:]", t, maxsplit=1)[0]
    out = []
    for token in greekish(t).split():
        if is_sigla(token):
            break
        w = re.fullmatch(r"([%s\u0300-\u036f'’ʼ]+)\d?[,.;]?" % GREEK, token)
        if not w:
            break
        if norm(w.group(1)):
            out.append((w.group(1), norm(w.group(1))))
    return out


# THE ORDINALS, which say which of a word's occurrences on its line a note
# is about: `981a 2 καὶ alt. Ab Asc.l: ἡ EΓ' is the second καί of 981a2.
# `ult.' is the last.  Written after the word or before it -- Jones and
# Powell's `14 alterum καὶ om. C E G M', `post prius καὶ add. οἱ'.
ORDINALS = {"pr": 1, "prius": 1, "primum": 1, "prim": 1,
            "alt": 2, "alterum": 2, "sec": 2, "secundum": 2,
            "tert": 3, "tertium": 3, "quart": 4, "quartum": 4,
            "ult": -1, "ultimum": -1}
# NOT AN ORDINAL OF A WORD next to these: a hand, a scribe, a corrector, a
# recension, an edition, a speaker, a grammatical person, a passage --
# `man. alt.', `alt. rec.', `alt. interloc.', `pr. pers.', `alt. loco'.
ORDINAL_NOT = {"man", "m", "scr", "corr", "rec", "ed", "interloc", "pers",
               "loco", "lect", "tantum", "anal"}


def ordinal_of(text):
    """The occurrence the ordinal next to TEXT's first lemma word gives: 1,
    2, ..., or -1 for the last; 1 where there is none.

    ONLY THE LEMMA'S PART, before a `]' or a `:', and only next to its FIRST
    GREEK WORD, after it or before it.  The first of a chain, `τὸ pr., alt.,
    tert. om. E'.  Not next to a word of ORDINAL_NOT, nor after a siglum
    (`E alt.'), nor on a single letter (`tertium ε', a letter of the word,
    not a word)."""
    head = re.split(r"\]|:(?![^()]*\))", text, maxsplit=1)[0]
    toks = head.split()

    def plain(t):
        return clean(t).strip(".,;:()…").lower()

    for g, t in enumerate(toks):
        if re.search("[%s]" % GREEK, t) and not is_sigla(t):
            break
    else:
        return 1
    # A LETTER, `tertium ε', has neither breathing nor accent; the article
    # and the conjunction, ἡ and ἢ, are words: `ἡ alt.… 32 ταύτης' (1072a31)
    if len(norm(toks[g])) <= 1 and not re.search(
            "[\u0300-\u036f\u0313\u0314\u0342\u0345]",
            unicodedata.normalize("NFD", clean(toks[g]))):
        return 1
    # AFTER THE LEMMA'S OWN WORDS, the first run of Greek: `καὶ alt.', and
    # `τὸ δὲ alt.', the second τὸ δέ -- the search counts the phrase.  Not
    # `καὶ alt. rec.'
    e = g
    while e + 1 < len(toks) and re.search("[%s]" % GREEK, toks[e + 1]) \
            and not is_sigla(toks[e + 1]) \
            and plain(toks[e + 1]) not in ORDINALS:
        e += 1
    if e + 1 < len(toks) and plain(toks[e + 1]) in ORDINALS:
        after = plain(toks[e + 2]) if e + 2 < len(toks) else ""
        if after not in ORDINAL_NOT:
            return ORDINALS[plain(toks[e + 1])]
    # BEFORE IT: `alterum καὶ', `post prius καὶ'; not `E alt.', `man. alt.'
    if g >= 1 and plain(toks[g - 1]) in ORDINALS:
        before = toks[g - 2] if g >= 2 else ""
        if plain(before) not in ORDINAL_NOT and not (
                before and is_sigla(before)
                and plain(before) not in APPARATUS_LATIN):
            return ORDINALS[plain(toks[g - 1])]
    return 1


# WHAT A NOTE SAYS WAS DONE TO ITS LEMMA, where the text marks it: added
# and printed in `⟨ ⟩', or rejected and printed in `[ ]'.  The Latin of
# Ross's apparatus and of the editors he cites.
SIGN_ADD = re.compile(r"(?<![\w.])(?:add\.|addidi|addidit|addit|suppl\.|"
                      r"supplevi|supplevit|inserui|inseruit)(?!\w)")
SIGN_SECL = re.compile(r"(?<![\w.])(?:secl\.|seclusi|seclusit|del\.|delevi|"
                       r"delevit|damn\.|damnavit)(?!\w)")


def lemma_is_range(pieces):
    """Whether a note's lemma is a range: `μήτε … μήτε]', `τὸ … τὸ E', or one
    to another line, `περὶ … 25 τόδε'.  Its first word is not its lemma."""
    head = []
    for text, in_abbr in pieces:
        if in_abbr:
            break
        head.append(text)
    t = re.split(r"[\]:]", clean("".join(head)), maxsplit=1)[0]
    return bool(re.search(r"…|\.\s*\.\s*\.", t))


def editorial_sign(note):
    """`add' for a note saying its lemma was supplied, `secl' for one saying
    it was rejected, else None.

    NOT A NOTE ABOUT A PLACE: `post X add. Y' adds Y, which is not in the
    text, after X, which is not supplied."""
    if re.search(r"(?<!\w)(?:post|ante)(?!\w)", note):
        return None
    if SIGN_ADD.search(note):
        return "add"
    if SIGN_SECL.search(note):
        return "secl"
    return None


def lemma_occurrence(pieces):
    """Which occurrence on its line a note's first lemma word is: `καὶ3' is
    the third καί, `καὶ alt.' the second, `καὶ ult.' the last (-1).  1
    where the note does not say."""
    head = []
    for text, in_abbr in pieces:
        if in_abbr:
            break
        head.append(text)
    t = REF.sub("", clean("".join(head)), count=1)
    # A REFERENCE LEFT, Ross's bare `29' or `981a 2', taken off FIRST: before
    # it, the digit of Walzer and Mingay's `19 καὶ1 om. Marc.' was not seen
    t = re.sub(r"^\s*(?:\d{3,4}\s*[a-e]?\s+)?(?:[a-e]\s*)?\d+"
               r"(?:\s*[,–-]\s*\d+)?\.?\s+", "", t)
    m = re.match(r"\s*[%s\u0300-\u036f'’ʼ]+(\d)(?!\d)" % GREEK, greekish(t))
    if m:
        return int(m.group(1))
    # THE ORDINAL MAY BE AMONG THE WITNESSES' PIECES, `καὶ alt. Ab': the
    # head stops at the first siglum, which is after it
    return ordinal_of(t)


def join_hyphens(lines):
    """LINES, (KEY, TEXT), with a word broken across a line end made whole.

    BOTH TEXTS HYPHENATE: the TLG's `γνωρί-' ends 257a1 and `σεως' begins
    257a2, and the OCT's `ἀκη-' ends 263b3.  Read as they stand they are two
    words neither edition prints, and a departure of nothing.  The word is
    kept on the line where it begins, which is where an apparatus cites it.

    CLEANED FIRST: the OCT follows its hyphen with an invisible left-to-right
    mark and a space, and the hyphen, looked for at the end of the line, was
    not at the end."""
    out = [[k, clean(t)] for k, t in lines]
    for i in range(len(out) - 1):
        text = out[i][1].rstrip()
        if re.search(r"[%s\u0300-\u036f][-‐]$" % GREEK, text):
            nxt = out[i + 1][1].lstrip()
            m = re.match(r"(\S+)\s*(.*)$", nxt, re.S)
            if m:
                out[i][1] = text[:-1] + m.group(1)
                out[i + 1][1] = m.group(2)
    return [(k, t) for k, t in out]


def trim_levels(rows, usual=None):
    """ROWS, (KEY, TEXT), with every key cut back to USUAL levels.

    DIOGENES SOMETIMES SENDS A LEVEL MORE: the Statesman from 266 on came as
    `127.268.e.6', four levels where the work has three.  Filed under such a
    key a note matched no line of the browser, and the bar was empty from
    there to the end.  A longer key keeps its last USUAL levels.

    USUAL IS THE OCT'S, given by the caller: the milestones always give page,
    section and line.  Not the length most TLG lines have, which this first
    used -- the extra level ran from 266 to the end, most of the dialogue, so
    most lines had four and nothing was cut.  The majority is the fallback
    where no length is given.  Returns (ROWS, HOW MANY WERE CUT)."""
    if usual is None:
        lengths = {}
        for key, _ in rows:
            lengths[len(key)] = lengths.get(len(key), 0) + 1
        if not lengths:
            return rows, 0
        usual = max(lengths, key=lambda n: lengths[n])
    out, cut = [], 0
    for key, text in rows:
        if len(key) > usual:
            key, cut = key[-usual:], cut + 1
        out.append((key, text))
    return out, cut


def read_tlg(path):
    """The TLG's text as (KEY, TEXT), a line a row.

    WHAT IS IN BRACES IS A TITLE, or a speaker, and not the text -- over one
    line or several, `{ΑΡΙΣΤΟΤΕΛΟΥΣ / ΤΩΝ ΜΕΤΑ ΤΑ ΦΥΣΙΚΑ Α}'.  A line with text
    is a line, whatever its citation: Diogenes cites the Metaphysics' first
    lines under its title, `980a.t3' to `t6' for 980a21-24, and dropping
    every `t' lost them -- the bar showed Πάντες ἄνθρωποι as OSEO's addition.
    A `t' with its number is one part of the key, the line's: `t3'."""
    rows = []
    depth = 0
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or "\t" not in line:
                continue
            cit, text = line.split("\t", 1)
            outside = []
            for ch in text:
                if ch == "{":
                    depth += 1
                elif ch == "}":
                    depth = max(depth - 1, 0)
                elif depth == 0:
                    outside.append(ch)
            text = "".join(outside)
            parts = [p for p in re.split(r"[.\s]+", cit) if p]
            toks = []
            for p in parts:
                for run in re.findall(r"\d+|[a-zA-Z]+", p):
                    toks.append(int(run) if run.isdigit() else run.lower())
            # `t' AND ITS NUMBER, one part: the line's
            merged = []
            for x in toks:
                if isinstance(x, int) and merged and merged[-1] == "t":
                    merged[-1] = "t%d" % x
                else:
                    merged.append(x)
            # A TITLE, nothing left once the braces are out
            if not merged or not text.strip():
                continue
            rows.append((tuple(merged), text))
    return rows


# ---------------------------------------------------------------------------
# TYPOS IN THE OCT'S TEXT
#
# THE SAVED STATESMAN PRINTS `Διαναπαύσωμζν', a zeta for an epsilon, where
# its own note has the word right.  Aligned against Burnet it was a
# departure, and a note read against him was read against a typo.  So typos
# in the TEXT are found and put to the reader one by one before anything is
# aligned.  Not in the apparatus: a manuscript's reading may be nonsense and
# be reported because it is.
#
# A TYPO IS ASKED ABOUT WHERE ALL OF THREE HOLD: the OCT and the TLG print
# different words in one place; the OCT's is attested nowhere -- in
# Diogenes' own list of Greek forms, `greek-analyses.txt' -- and the TLG's,
# or the OCT's own lemma on that line, is; and the two are a letter or two
# apart.  A rare word is unattested too, but where the TLG prints the same
# there is nothing to ask.

BETA = str.maketrans({
    "a": "α", "b": "β", "g": "γ", "d": "δ", "e": "ε", "z": "ζ", "h": "η",
    "q": "θ", "i": "ι", "k": "κ", "l": "λ", "m": "μ", "n": "ν", "c": "ξ",
    "o": "ο", "p": "π", "r": "ρ", "s": "σ", "t": "τ", "u": "υ", "f": "φ",
    "x": "χ", "y": "ψ", "w": "ω", "v": "ϝ"})


def load_forms(path):
    """The forms of Diogenes' `greek-analyses.txt', normalised, as a set.
    Its keys are beta code with accents, `gra/fh|s'; the letters are kept."""
    forms = set()
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            key = line.split("\t", 1)[0].lower()
            letters = re.sub(r"[^a-z]", "", key).translate(BETA)
            if letters:
                forms.add(letters)
    return forms


def edits(a, b):
    """How many letters must change to make A into B: put in, taken out, or
    replaced, each one."""
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i]
        for j, y in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1,
                           prev[j - 1] + (x != y)))
        prev = cur
    return prev[-1]


def near(a, b):
    """Whether A could be a typo for B: two edits, three in a long word.

    EDITS AND NOT A RATIO: `μσζτὰ' for `μετὰ' is two letters wrong, an
    epsilon turned to sigma-zeta, and on a word so short the ratio fell
    below any threshold that kept out real variants -- so the commonest
    preposition went unasked."""
    return edits(a, b) <= (3 if max(len(a), len(b)) >= 8 else 2)


def confusions(corrections):
    """The letters this text confuses, learnt from the reader's answers.

    A set of (PRINTED, MEANT) pairs, one for each single-letter substitution
    in a correction the reader accepted: `ψνχὴ' for `ψυχὴ' gives (ν, υ).  The
    Statesman's 67 were almost all of a handful -- ν for υ forty-one times,
    ζ for ε, ζ for ξ, φ for ψ, π for ρ, β for ε: a text converted from a font
    whose letters were mapped wrongly."""
    out = set()
    for c in corrections:
        if not c.get("as"):
            continue
        a, b = norm(c["printed"]), norm(c["as"])
        for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(
                None, a, b).get_opcodes():
            if tag == "replace" and i2 - i1 == 1 and j2 - j1 == 1:
                out.add((a[i1], b[j1]))
    return out


def one_confusion(printed, meant, pairs):
    """Whether PRINTED is MEANT with one of PAIRS' letters for another, and
    nothing else different.  Both normalised."""
    if len(printed) != len(meant):
        return False
    diff = [(x, y) for x, y in zip(printed, meant) if x != y]
    return len(diff) == 1 and diff[0] in pairs


def typo_candidates(aligned, forms, lemmata, pairs=frozenset()):
    """The OCT words that look like typos, each a dict for the reader.

    LEMMATA maps an OCT line's key to the lemma words its notes print, as
    (ORIGINAL, NORMALISED): the OCT's own spelling, and the best correction
    where one fits."""
    def attested(n):
        if forms is not None:
            return n in forms
        return False

    def pairs_of(i1, i2, j1, j2):
        """(OCT INDEX, TLG INDEX, ONE-FOR-ONE) for a replaced stretch.

        WORD FOR WORD where the lengths agree.  WHERE THEY DO NOT -- a typo
        that split or merged a word, `μσζ τὰ' against `μετὰ' -- each OCT
        word against the TLG word nearest it in letters, and only where it is
        unattested: a confusion of one letter is judged one for one."""
        if i2 - i1 == j2 - j1:
            return [(i1 + k, j1 + k, True) for k in range(i2 - i1)]
        out = []
        for i in range(i1, i2):
            best = min(range(j1, j2),
                       key=lambda j: edits(aligned.a[i][1], aligned.b[j][1]))
            out.append((i, best, False))
        return out

    def capital(o_orig, suggest):
        """SUGGEST with O_ORIG's capital: the lemma is cited in lower case."""
        if o_orig[:1].isupper() and suggest[:1].islower():
            return suggest[:1].upper() + suggest[1:]
        return suggest

    out = []
    for tag, i1, i2, j1, j2 in aligned.ops:
        if tag != "replace":
            continue
        # A WORD SPLIT OR MERGED BY A TYPO, judged by its pieces together:
        # `ἀκηκο ζναι' is one letter from `ἀκηκοέναι', and neither piece is
        # near it alone.  Only where a piece is unattested -- editions divide
        # `ὅ τι' and `ὅτι' differently on purpose, and that is no typo.
        taken = set()

        def best_single(n):
            """The fewest edits from N to any one TLG word in the stretch."""
            return min(edits(n, aligned.b[j][1]) for j in range(j1, j2))

        # THE SIMPLEST EXPLANATION WINS: a split or merge only where it
        # explains the word with strictly fewer edits than one word does.
        # `τεινοὺεας' against Burnet's `δὲ τεινούσας' is three edits as a
        # merge and one from `τεινούσας' alone; taken as a merge, the
        # correction wrote Burnet's δὲ into the OCT, which does not print it.
        if i2 - i1 != j2 - j1:
            for i in range(i1, i2 - 1):
                (w1, n1, key), (w2, n2, _) = aligned.a[i], aligned.a[i + 1]
                if forms is not None and attested(n1) and attested(n2):
                    continue
                for j in range(j1, j2):
                    t_orig, t_n, _ = aligned.b[j]
                    if (forms is None or attested(t_n)) and \
                            near(n1 + n2, t_n) and \
                            edits(n1 + n2, t_n) < min(best_single(n1),
                                                      best_single(n2)):
                        out.append({"cite": cite(key),
                                    "printed": w1 + " " + w2, "tlg": t_orig,
                                    "suggest": capital(w1, t_orig),
                                    "lemma": None, "why": "split"})
                        taken.update((i, i + 1))
                        break
            for j in range(j1, j2 - 1):
                (t1, m1, _), (t2, m2, _) = aligned.b[j], aligned.b[j + 1]
                for i in range(i1, i2):
                    o_orig, o_n, key = aligned.a[i]
                    if i in taken or (forms is not None and attested(o_n)):
                        continue
                    if near(o_n, m1 + m2) and \
                            edits(o_n, m1 + m2) < best_single(o_n):
                        out.append({"cite": cite(key), "printed": o_orig,
                                    "tlg": t1 + " " + t2,
                                    "suggest": capital(o_orig, t1 + " " + t2),
                                    "lemma": None, "why": "merged"})
                        taken.add(i)
                        break
        for oi, tj, one_for_one in pairs_of(i1, i2, j1, j2):
            if oi in taken:
                continue
            o_orig, o_n, key = aligned.a[oi]
            t_orig, t_n, _ = aligned.b[tj]
            if o_n == t_n or len(o_n) <= 3:
                continue
            lemma_fit = [w for w, n in lemmata.get(key, [])
                         if n == t_n or difflib.SequenceMatcher(
                             None, n, o_n).ratio() >= 0.8]
            unattested = (forms is not None and not attested(o_n)) or (
                forms is None and lemma_fit)
            # A TYPO THAT MADE A REAL WORD, which the forms cannot see: asked
            # about where the OCT's word is the TLG's with exactly one of the
            # letters this text is known to confuse.
            confused = one_for_one and one_confusion(o_n, t_n, pairs)
            if not (unattested or confused):
                continue
            if forms is not None and not (attested(t_n) or lemma_fit) \
                    and not confused:
                continue
            if not (lemma_fit or confused or near(o_n, t_n)):
                continue
            suggest = lemma_fit[0] if lemma_fit else t_orig
            # THE TEXT'S CAPITAL KEPT: the lemma is cited in lower case.
            if o_orig[:1].isupper() and suggest[:1].islower():
                suggest = suggest[:1].upper() + suggest[1:]
            out.append({"cite": cite(key), "printed": o_orig,
                        "tlg": t_orig, "suggest": suggest,
                        "lemma": lemma_fit[0] if lemma_fit else None,
                        "why": "attested" if not unattested else
                               "unattested"})
    return out


def apply_corrections(oct_lines, corrections, unapplied=None):
    """OCT_LINES with the reader's corrections made: each (CITE PRINTED AS)
    replaces PRINTED by AS once on that line.  AS null keeps it.

    ON THE TEXT AS THE CONVERTER READS IT, look-alikes made Greek: the
    question shows the word that way, so the answer names it that way.  The
    Statesman's 258b2 prints `μsζτὰ' with a Latin s; asked about as `μσζτὰ'
    and corrected, the correction was looked for with the Latin s and not
    found, and nothing was said.

    UNAPPLIED, a list, gets every answer whose word was not on its line --
    so that it can be said, not lost."""
    fix = {}
    for c in corrections:
        if c.get("as"):
            as_ = c["as"]
            # PUNCTUATION THE PRINTED WORD LACKED is not a correction of it:
            # two answers given before the raised dot stopped being a letter
            # came with Burnet's attached.
            # ESCAPES, NOT GLYPHS: the Greek raised dot U+0387 and the Latin
            # middle dot U+00B7 look alike, and written as a glyph the test
            # was for the one the answers did not contain.
            while as_ and as_[-1] in "\u0387\u00b7\u037e;.,:" and \
                    not c["printed"].endswith(as_[-1]):
                as_ = as_[:-1]
            fix.setdefault(c["cite"], []).append((c["printed"], as_))
    out = [(key, greekish(text)) for key, text in oct_lines]
    for n, (key, text) in enumerate(out):
        for printed, as_ in fix.get(cite(key), []):
            text = out[n][1]
            if printed in text:
                out[n] = (key, text.replace(printed, as_, 1))
                continue
            # A WORD BROKEN OVER TWO LINES with a raised dot for its hyphen:
            # 1062b25 ends `δόγ·' and the next line begins `μα'.  The answer
            # names it `δόγ μα'; joined on the line where it begins.
            head, _, tail = printed.partition(" ")
            if tail and n + 1 < len(out):
                end = re.search(re.escape(head) + r"[·\u0387\-‐]?\s*$",
                                text.rstrip("\u200e\u200f "))
                nxt = out[n + 1][1]
                if end and nxt.lstrip().startswith(tail):
                    out[n] = (key, text.rstrip("\u200e\u200f ")[:end.start()]
                              + as_)
                    out[n + 1] = (out[n + 1][0],
                                  nxt.lstrip()[len(tail):].lstrip())
                    continue
            if unapplied is not None and as_ not in text:
                unapplied.append((cite(key), printed))
    # AN ANSWER FOR A LINE THE TEXT DOES NOT HAVE is lost the same way -- if
    # the line is in the page's stretch: the Metaphysics' other books'
    # answers are not this book's, and every book listed them all.
    if unapplied is not None and oct_lines:
        # THE PAGE'S STRETCH BY ITS PAGES, 980 to 993: an answer just past
        # its last line is still its own
        firsts = [k[0] for k, _ in oct_lines if k]
        lo, hi = min(firsts), max(firsts)
        seen = {cite(key) for key, _ in oct_lines}
        for c, pairs_ in fix.items():
            k = key_of_cite(c)
            try:
                inside = k is not None and lo <= k[0] <= hi
            except TypeError:
                inside = False
            if c not in seen and inside:
                unapplied.extend((c, printed) for printed, _ in pairs_)
    return out


def cite(key):
    """A key as the store writes a citation: (258, 'b', 1) is 258b.1.

    NEVER FAILS: a key not of numbers where they belong -- a title's key
    `980a.t' came from the browser -- is written joined by dots.  One such
    key stopped every page of the Metaphysics: `980.a.t'."""
    if len(key) == 3 and isinstance(key[1], str) and \
            isinstance(key[0], int) and isinstance(key[2], int):
        return "%d%s.%d" % key
    # A LINE CITED UNDER THE TITLE, the Metaphysics' 980a.t3: as the
    # browser writes it
    if len(key) == 3 and isinstance(key[0], int) and \
            isinstance(key[1], str) and isinstance(key[2], str):
        return "%d%s.%s" % key
    return ".".join(str(k) for k in key)


class Aligned:
    """The OCT and TLG word streams, and a map from one to the other."""

    def __init__(self, oct_lines, tlg_lines):
        self.a, self.b = [], []          # [(ORIG, NORM, KEY)]
        # WHETHER EACH WORD IS BRACKETED, its editor printing and rejecting
        # it; see `words_marked'.
        self.a_br, self.b_br = [], []
        # AND WHETHER IT IS SUPPLIED, in `⟨ ⟩': the word an `addidi' is
        # about, where the line has it twice
        self.a_sup = []
        self.a_by_line = {}
        state, angles = [0, 0], [0, 0]
        for key, text in oct_lines:
            supplied = [x[2] for x in words_marked(text, angles, *ANGLES)]
            for k, (w, n, br) in enumerate(words_marked(text, state)):
                self.a_by_line.setdefault(key, []).append(len(self.a))
                self.a.append((w, n, key))
                self.a_br.append(br)
                self.a_sup.append(k < len(supplied) and supplied[k])
        # THE OCT'S LINES IN ORDER, for a line's neighbours where they cannot
        # be worked out from its key: across a Thucydides section, 1.2.1.4
        # is followed by 1.2.2.1.
        self.a_order = list(self.a_by_line)
        self.a_pos = {k: i for i, k in enumerate(self.a_order)}
        self.b_by_line, self.b_order = {}, []
        state = [0, 0]
        for key, text in tlg_lines:
            if key not in self.b_by_line:
                self.b_order.append(key)
            # A SIGN THE TLG CANNOT PRINT, `#': kept as a word of its own,
            # where reading the words would drop it.  985b18 has the letter
            # lying on its side, τὸ δὲ # τοῦ Η θέσει, and OSEO an Ι.
            for n_seg, seg in enumerate(re.split(r"#\d*", text)):
                if n_seg:
                    self.b_by_line.setdefault(key, []).append(len(self.b))
                    self.b.append(("#", "#", key))
                    self.b_br.append(self.b_br[-1] if self.b_br else 0)
                for w, n, br in words_marked(seg, state):
                    self.b_by_line.setdefault(key, []).append(len(self.b))
                    self.b.append((w, n, key))
                    self.b_br.append(br)
        sm = difflib.SequenceMatcher(None, [x[1] for x in self.a],
                                     [x[1] for x in self.b], autojunk=False)
        # THE SIGN IS THE OCT'S LETTER: one or two letters for as many `#'
        # are the same, and no difference
        self.ops = [("equal" if tag == "replace" and i2 - i1 == j2 - j1
                     and all(self.b[j][1] == "#" for j in range(j1, j2))
                     and all(len(self.a[i][1]) <= 2 for i in range(i1, i2))
                     else tag, i1, i2, j1, j2)
                    for tag, i1, i2, j1, j2 in sm.get_opcodes()]
        self.to_b = [None] * len(self.a)
        for tag, i1, i2, j1, j2 in self.ops:
            for k in range(i1, i2):
                if tag == "equal":
                    self.to_b[k] = j1 + (k - i1)
                elif j2 > j1:
                    # PROPORTIONALLY across a replacement: the nearest the
                    # word can be said to have gone.
                    self.to_b[k] = j1 + (k - i1) * (j2 - j1) // (i2 - i1)
                else:
                    self.to_b[k] = max(j1 - 1, 0) if self.b else None
        self.matched = sum(i2 - i1 for t, i1, i2, _, _ in self.ops
                           if t == "equal")

    def same_word(self, i, lemma_n):
        """Whether OCT word I is LEMMA_N, a normalised lemma word: the same,
        or the text's elision of it -- the text ends 297c1 `τὰς δʼ', the
        note `δὲ om. β'."""
        orig, n, _ = self.a[i]
        if n == lemma_n:
            return True
        return (orig[-1:] in "’ʼ'" and lemma_n.startswith(n)
                and len(lemma_n) == len(n) + 1 and lemma_n[-1] in "αεηιουω")

    def near_word(self, i, lemma_n):
        """Whether OCT word I could be LEMMA_N spelt otherwise or mistyped:
        the same word for three letters or fewer, else `near' -- two letters
        wrong, three in a long word.  `ξυμπλεκὲν TW' against the text's
        `συμπλακὲν' is two."""
        if self.same_word(i, lemma_n):
            return True
        n = self.a[i][1]
        return min(len(n), len(lemma_n)) > 3 and near(n, lemma_n)

    def find(self, oct_key, first_words, search=1, occurrence=1, floor=None):
        """The OCT word index where FIRST_WORDS begin, or None.

        WHERE: on OCT_KEY or a line either side -- near words not on the
        line before; then the same lines on the
        page before and the page after -- OSEO files some notes a page late,
        `μεθιῶμεν' of 282c7 under 283c7, and the lemma is the check.

        HOW: the same words first, elision allowed; then near words, every
        word of the lemma near the word it meets -- a lemma that is a
        manuscript's reading, `τινὰ ἐν αὐτῇ W', shares one word with the
        line and is not found by it.

        A LEMMA FOUND BY ITS FIRST WORD ALONE, where the rest is not in the
        text -- 311c3, whose `ὥστʼ … κοινόν' the OCT brackets out -- sets
        `self.partial'; the note can be filed by it, not read by it."""
        self.partial = False
        if len(oct_key) == 3 and isinstance(oct_key[1], str):
            page, sec, line = oct_key

            def around(p_):
                out = [(p_, sec, line)]
                for d in range(1, search + 1):
                    out += [(p_, sec, line + d), (p_, sec, line - d)]
                return out

            tiers = (around(page), around(page - 1) + around(page + 1))

            def before(k):
                return k[0] == page and k[2] < line
        else:
            # CITED BY LEVELS, Thucydides' 1.2.2.1: the lines either side in
            # the text's order, a section's first line following the last
            # of the section before.  No page either side: the lines are
            # numbered by their sections and OSEO does not file them late.
            at = self.a_pos.get(oct_key)

            def around(_):
                out = [oct_key]
                if at is not None:
                    for d in range(1, search + 1):
                        out += [self.a_order[x] for x in (at + d, at - d)
                                if 0 <= x < len(self.a_order)]
                return out

            page = None
            tiers = (around(None), [])

            def before(k):
                return at is not None and self.a_pos.get(k, at) < at

        # WITH A FLOOR, THE NOTE'S OWN LINE ONLY: the order is a fact about
        # one line.  Searching on through the lines and pages either side
        # took `ὅσαι E' from 1029b9 to 1031b9; not found on its line, the
        # lemma is looked for as before, by the caller.
        # AND WITH THE SAME EDITION, whose lines are the TLG's: `ποιεῖν
        # recc.' at 981b3 met 981b4's ποιεῖν, and `γὰρ Γ' at 989a5 went to
        # 988a5, a page late being OSEO's way with Plato and not with Ross
        if floor is not None or getattr(self, "own_line", False):
            tiers = ([oct_key], [])

            def around(_):
                return [oct_key]

        n = len(first_words)
        # THE LAST ON ITS LINE, `ult.': the last match on the note's own
        # line, else as the first
        if occurrence < 0:
            idx = self.a_by_line.get(oct_key, [])
            last = [idx[pos] for pos in range(len(idx))
                    if (floor is None or idx[pos] >= floor)
                    and len(list(self.a_by_line_span(oct_key, pos, n))) == n
                    and all(self.same_word(j, w) for j, w in zip(
                        self.a_by_line_span(oct_key, pos, n), first_words))]
            if last:
                return last[-1]
            occurrence = 1
        for candidates in tiers:
            for k in candidates:
                idx = self.a_by_line.get(k, [])
                seen = 0
                for pos in range(len(idx)):
                    if floor is not None and idx[pos] < floor:
                        continue
                    span = list(self.a_by_line_span(k, pos, n))
                    if len(span) == n and all(
                            self.same_word(j, w)
                            for j, w in zip(span, first_words)):
                        seen += 1
                        if seen == occurrence:
                            return idx[pos]
            # NEAR WORDS NOT ON THE LINE BEFORE: near is weak evidence, and
            # a lemma printed under a line does not begin on the one before.
            # Jaeger's `14 ἀρχὴ λέγεται ἔτι Ab', a manuscript's reading, met
            # `ἀρχαὶ λέγονται' on line 13 and was filed there.
            for k in candidates:
                if before(k):
                    continue
                idx = self.a_by_line.get(k, [])
                for pos in range(len(idx)):
                    if floor is not None and idx[pos] < floor:
                        continue
                    span = list(self.a_by_line_span(k, pos, n))
                    if len(span) == n and all(
                            self.near_word(j, w)
                            for j, w in zip(span, first_words)):
                        return idx[pos]
        if n > 1:
            for k in around(page):
                for i in self.a_by_line.get(k, []):
                    if floor is not None and i < floor:
                        continue
                    if self.same_word(i, first_words[0]):
                        self.partial = True
                        return i
        return None

    def bracketed_at(self, oct_key, first_words, sign):
        """The OCT word index on OCT_KEY's own line where FIRST_WORDS begin
        inside the brackets SIGN is about, or None: `add' the supplied words
        in `⟨ ⟩', `secl' the rejected ones in `[ ]'.

        THE SIGNS SAY WHICH: at 1062b6 Ross prints `οὐθὲν μᾶλλον ⟨ἢ⟩ ἡ
        ἀπόφασις [ἢ]', and `ἢ addidi' is the first ἢ, `ἢ seclusi' the second,
        whichever order the notes come in."""
        marks = self.a_sup if sign == "add" else self.a_br
        n = len(first_words)
        idx = self.a_by_line.get(oct_key, [])
        for pos in range(len(idx)):
            span = list(self.a_by_line_span(oct_key, pos, n))
            if len(span) == n and marks[idx[pos]] and all(
                    self.same_word(j, w) for j, w in zip(span, first_words)):
                return idx[pos]
        return None

    def starts_at(self, i, first_words):
        """Whether FIRST_WORDS are the OCT's words from index I."""
        n = len(first_words)
        return i + n <= len(self.a) and all(
            self.same_word(i + k, w) for k, w in enumerate(first_words))

    def next_same(self, oct_key, i, n):
        """The next OCT word index on OCT_KEY's line after I where the N words
        from I come again, ACCENTS AND BREATHINGS INCLUDED, or None.

        WITH THEM, because without them the line's ἢ, ἡ and ᾗ are one word:
        at 1019a20 `ἐν ἑτέρῳ ἢ ᾗ ἕτερον, ἡ δ' ὑφ' ἑτέρου ἢ ᾗ ἕτερον' the
        second ἢ is the fourth η and not the second."""
        want = [accented(self.a[i + k][0]) for k in range(n)]
        for j in self.a_by_line.get(oct_key, []):
            if j > i and j + n <= len(self.a) and all(
                    accented(self.a[j + k][0]) == want[k] for k in range(n)):
                return j
        return None

    def a_by_line_span(self, key, pos, n):
        """N OCT word indices from POS on line KEY, running onto the next."""
        start = self.a_by_line[key][pos]
        return range(start, min(start + n, len(self.a)))

    def place(self, oct_key, first_words, search=1, occurrence=1,
              floor=None):
        """(TLG-KEY, FOUND, OCT-INDEX) for a note on OCT_KEY about FIRST_WORDS.
        A note with no lemma, or one not found, goes where the first word of
        its OCT line goes.

        FLOOR, an OCT word index: where the note before it on its line was
        found.  THE NOTES ON A LINE ARE IN THE LINE'S ORDER, so its lemma is
        looked for there or after first; only if it is not found there, as
        before.  Ross's `7 εἴ τι Ab1: ἥτις E' and then `ἐστί Ab' are about
        the line's εἴ τις and the εἴη after it, not the ἐστί before."""
        self.by_order = False
        i = None
        if first_words and floor is not None and occurrence == 1:
            i = self.find(oct_key, first_words, search, occurrence,
                          floor=floor)
            if i is not None:
                # WHETHER THE ORDER DECIDED IT: found from the line's start,
                # the lemma would have been elsewhere.  `partial' is the
                # first search's, which the second would overwrite.
                partial = self.partial
                plain = self.find(oct_key, first_words, search, occurrence)
                self.partial = partial
                self.by_order = plain != i
        if i is None:
            i = (self.find(oct_key, first_words, search, occurrence)
                 if first_words else None)
        # MORE OCCURRENCES THAN THE LINE HAS: not an ordinal after all --
        # Bywater's `pr. Kb' is Kb's first hand -- and placed as if none
        if i is None and first_words and occurrence != 1:
            i = self.find(oct_key, first_words, search, 1)
        found = i is not None
        if i is None:
            idx = self.a_by_line.get(oct_key)
            i = idx[0] if idx else None
        if i is None:
            return None, False, None
        j = self.to_b[i]
        if j is None or j >= len(self.b):
            return None, False, None
        return self.b[j][2], found, i

    def find_variant(self, tlg_key, reading, lines=1, printed=None):
        """The TLG words a variant-only note is about, as (J1, J2), or None.

        A NOTE THAT PRINTS ONLY A READING AND ITS WITNESS -- `ἀκηκόαμεν
        πολλῶν W' -- gives no lemma because the reading is nearly the text:
        the same words in another order, or one word more or fewer.  So the
        TLG's words on TLG_KEY's line and LINES either side are searched for
        the stretch most like READING, normalised: most words in common,
        a word counting as common within two letters of one in READING; then
        the length nearest READING's.  At least all but one of READING's
        words must be there, and the stretch must not be READING itself --
        the TLG printing the variant is no variant of it."""
        if tlg_key not in self.b_by_line or not reading:
            return None
        k = self.b_order.index(tlg_key)
        # NOT THE LINE BEFORE: a note is printed under the line its words
        # begin on.  Jaeger's `14 ἀρχὴ λέγεται ἔτι Ab' was read as about
        # `ἀρχαὶ λέγονται' on line 13.
        keys = self.b_order[k:k + lines + 1]
        idx = [j for key in keys for j in self.b_by_line.get(key, [])]
        n = len(reading)

        # THE READING'S MAIN WORD MUST BE THERE, where it has one of four
        # letters or more: `αἱ σάρκες Ab' shares only an article with any
        # line but b11's σάρκες, and was written `τοῖς] αἱ σάρκες Ab'.
        longest = max(reading, key=len)

        def common(span):
            pool = list(reading)
            hits = 0
            main = len(longest) < 4
            for j in span:
                w = self.b[j][1]
                for m, r in enumerate(pool):
                    # A SHORT WORD A LETTER LONGER OR SHORTER, the rest the
                    # same: the reading's τι is the text's τις at 983a7.
                    # Not one letter for another, which made δέ of δή.
                    if w == r or (len(r) > 3 and edits(w, r) <= 2) or (
                            min(len(w), len(r)) >= 2
                            and abs(len(w) - len(r)) == 1
                            and (w.startswith(r) or r.startswith(w))):
                        hits += 1
                        if r == longest:
                            main = True
                        del pool[m]
                        break
            return hits if main else 0

        best, best_score = None, None
        for start in range(len(idx)):
            for length in (n - 1, n, n + 1):
                if length < 1 or start + length > len(idx):
                    continue
                span = idx[start:start + length]
                if span != list(range(span[0], span[0] + length)):
                    continue
                hits = common(span)
                # ALL BUT ONE of the reading's words, and of those the most;
                # then the FEWEST WORDS IN THE STRETCH THAT ARE NOT THE
                # READING'S, then the length nearest.  `εἰ μὴ T', T adding μὴ
                # to the text's εἰ, is `εἰ] εἰ μὴ T' -- not `εἰ πάρεργόν]',
                # one unrelated word longer; and where both words of a short
                # reading are there, `δίχα ἡμᾶς' finds `ἡμᾶς δίχα' over
                # `ἔοικεν ἡμᾶς'.
                if hits < max(1, n - 1):
                    continue
                # THE TLG PRINTING THE READING ITSELF, accents and all where
                # PRINTED gives them: `ταῦτα EJ' is a reading of 1038a21's
                # ταὐτὰ, and without accents the two were one word
                if [self.b[j][1] for j in span] == list(reading) and (
                        printed is None or
                        [accented(self.b[j][0]) for j in span] == printed):
                    continue
                score = (hits, -(length - hits), -abs(length - n))
                if best_score is None or score > best_score:
                    best, best_score = (span[0], span[-1] + 1), score
        return best

    def word_on_line(self, i, line):
        """OCT word I as a neighbour on LINE, with its occurrence on the line
        where the word appears there more than once; None if it is not on
        LINE."""
        if i < 0 or i >= len(self.a) or self.a[i][2] != line:
            return None
        orig, n, key = self.a[i]
        same = [j for j in self.a_by_line.get(key, []) if self.a[j][1] == n]
        if len(same) > 1:
            return "%s%d" % (orig, same.index(i) + 1)
        return orig

    def tlg_spans(self, i1, i2):
        """The TLG spans that could stand for OCT words I1 to I2: the span
        itself, then with an insertion at either edge taken in.

        AN INSERTION AT THE EDGE MAY BE THE LEMMA'S OR ITS NEIGHBOUR'S.  The
        OCT's `εἰς τὸ γῆρας' against a TLG's `καὶ εἰς γῆρας' aligns as `καὶ'
        inserted before `εἰς' -- at the lemma's edge, and left out of the
        span, the reading came out `εἰς γῆρας' and matched the wrong variant.
        The caller tries each and keeps the one a note recognises."""
        core = self.tlg_span(i1, i2)
        if core is None:
            return []
        out = [core]
        left = [b1 for tag, a1, a2, b1, b2 in self.ops
                if tag == "insert" and a1 == i1]
        right = [b2 for tag, a1, a2, b1, b2 in self.ops
                 if tag == "insert" and a1 == i2]
        if left:
            out.append((min(left[0], core[0]), core[1]))
        if right:
            out.append((core[0], max(right[0], core[1])))
        if left and right:
            out.append((min(left[0], core[0]), max(right[0], core[1])))
        return out

    def tlg_span(self, i1, i2):
        """The TLG words standing where OCT words I1 to I2 stand, as (J1, J2).

        FROM THE OPCODES AND NOT THE WORD MAP, which inside a replacement is
        only proportional: every block the OCT span touches is taken whole on
        the TLG side, and an insertion strictly inside the span with it."""
        j1 = j2 = None
        for tag, a1, a2, b1, b2 in self.ops:
            if tag == "insert":
                if i1 < a1 < i2:
                    j1 = b1 if j1 is None else min(j1, b1)
                    j2 = b2 if j2 is None else max(j2, b2)
                continue
            lo, hi = max(a1, i1), min(a2, i2)
            if lo >= hi:
                continue
            # ONE FOR ONE where the lengths agree, equal or replaced: three
            # words replaced by three are three substitutions, and taking the
            # block whole gave a one-word lemma its neighbours.
            if tag == "equal" or (a2 - a1) == (b2 - b1):
                b_lo, b_hi = b1 + (lo - a1), b1 + (hi - a1)
            else:
                b_lo, b_hi = b1, b2
            j1 = b_lo if j1 is None else min(j1, b_lo)
            j2 = b_hi if j2 is None else max(j2, b_hi)
        if j1 is None:
            return None
        return j1, j2

    def departures(self):
        out = []
        for tag, i1, i2, j1, j2 in self.ops:
            if tag == "equal":
                continue
            if j2 > j1:
                at, to = self.b[j1][2], self.b[j2 - 1][2]
            elif self.b:
                at = to = self.b[max(j1 - 1, 0)][2]
            else:
                continue
            out.append({
                "cite": cite(at),
                "to": cite(to) if to != at else None,
                "oct": " ".join(x[0] for x in self.a[i1:i2]) or None,
                "oct-cite": cite(self.a[i1][2]) if i2 > i1 else None,
                "tlg": " ".join(x[0] for x in self.b[j1:j2]) or None,
            })
        return out


# ---------------------------------------------------------------------------
# THE NOTE READ AGAINST THE TLG
#
# THE USER'S RULE, in the forms the apparatus itself uses.  An editor is cited
# by surname where a siglum would stand -- `tunc Smith: tum codd.' -- so the
# TLG's editor joins the witnesses for whatever he prints, and the OCT's
# editors join their own lemma:
#
#   Burnet prints a variant the note gives:
#       ἀναπαύσομεν W Burnet: διαναπαύσωμεν βT Duke et al.
#   Burnet prints neither:
#       [what he prints] Burnet: διαναπαύσωμεν βT Duke et al.: ἀναπαύσομεν W
#   Burnet prints nothing there (`lemma om. W', 46 times in this OCT, and
#   `lemma βT: om. W', 16): he joins an `om.' the note already has, or the
#   entry ends `: om. Burnet'.  He prints nothing, so nothing of his leads.
#
# THE `]' MODEL is a negative apparatus: `lemma] variant W', the lemma standing
# for every witness not named.  Once Burnet's reading leads, `the others' no
# longer goes without saying, so it is written: `cett.'.
#
# A lemma that was not found, or that runs over lines, is left as printed.

def split_top(text, sep):
    """TEXT split at SEP where it is not inside parentheses."""
    out, depth, cur = [], 0, ""
    for c in text:
        if c == "(":
            depth += 1
        elif c == ")":
            depth = max(depth - 1, 0)
        if c == sep and depth == 0:
            out.append(cur.strip())
            cur = ""
        else:
            cur += c
    out.append(cur.strip())
    return [x for x in out if x]


def reading_of(segment):
    """The normalised Greek a segment of a note begins with, or [] for om."""
    if re.match(r"\s*om\.", segment):
        return []
    t = greekish(segment)
    first = []
    rest = t
    while True:
        m = re.match(r"\s*([%s\u0300-\u036f'’ʼ]+)" % GREEK, rest)
        if not m:
            break
        first.append(m.group(1))
        rest = rest[m.end():]
    return [norm(w) for w in first if norm(w)]


def against(note, burnet, tlg_editor, oct_editor, others="cett."):
    """NOTE as it reads against the TLG, given BURNET's words over its lemma.

    BURNET is (ORIGINAL, NORMALISED) word lists; None where it agrees with
    the lemma, so that nothing is to be said.  Returns the new note, or None
    where the note is better left as printed."""
    if burnet is None:
        return None
    b_orig, b_norm = burnet
    if "]" in note:
        lemma_part, rest = note.split("]", 1)
        lemma_part = lemma_part.strip()
        segs = split_top(rest, ":")
        sep, own = "]", " " + others
    else:
        parts = split_top(note, ":")
        lemma_part, segs = parts[0], parts[1:]
        sep, own = ":", ""
    # `LEMMA om. W' IN ONE SEGMENT, the form this OCT uses 46 times.  Burnet
    # omitting too joins the omission as the OCT writes it; anything else
    # needs the two apart, the lemma being what he is compared with.
    inline = re.match(r"^(.*?\S)\s+(om\.\s.*)$", lemma_part)
    if inline and reading_of(inline.group(1)):
        if not b_norm:
            return "%s %s" % (lemma_part, tlg_editor)
        lemma_part, segs = inline.group(1), [inline.group(2)] + segs
    oct_side = "%s%s %s" % (lemma_part, own, oct_editor)
    if not b_norm:
        # BURNET OMITS: he joins an om. already there, or is one at the end.
        for k, seg in enumerate(segs):
            if re.match(r"\s*om\.", seg):
                segs = segs[:k] + [seg + " " + tlg_editor] + segs[k + 1:]
                return (oct_side if sep == ":" else lemma_part + "]") + (
                    (": " if sep == ":" else " ") + ": ".join(segs))
        tail = segs + ["om. " + tlg_editor]
        return (oct_side if sep == ":" else lemma_part + "]") + (
            (": " if sep == ":" else " ") + ": ".join(tail))
    for k, seg in enumerate(segs):
        if reading_of(seg) == b_norm:
            others_ = segs[:k] + segs[k + 1:]
            head = "%s %s%s %s" % (seg, tlg_editor, sep, oct_side)
            return head + "".join(": " + x for x in others_)
    head = "%s %s%s %s" % (" ".join(b_orig), tlg_editor, sep, oct_side)
    return head + "".join(": " + x for x in segs)


def departure_text(oct_words, tlg_words, before, tlg_editor, oct_editor):
    """A departure written as an entry: replaced, omitted or added."""
    if oct_words and tlg_words:
        return "%s %s: %s %s" % (tlg_words, tlg_editor, oct_words, oct_editor)
    if oct_words:
        return "%s om. %s" % (oct_words, tlg_editor)
    if before:
        return "post %s add. %s %s" % (before, tlg_words, tlg_editor)
    return "add. %s %s" % (tlg_words, tlg_editor)


def short_name(text):
    """The first surname in TEXT, and `et al.' after more than two."""
    names = re.split(r"[(:]", text or "")[0]
    chunks = [c.strip() for c in re.split(r",\s*(?:and\s+)?|\s+(?:and|&)\s+",
                                          names) if c.strip()]
    surnames = []
    for c in chunks:
        ws = [w for w in c.split()
              if re.match(r"^[A-Z][A-Za-z'’-]*[a-z][A-Za-z'’-]*$", w)]
        if ws:
            surnames.append(ws[-1])
    if not surnames:
        return None
    if len(surnames) == 1:
        return surnames[0]
    if len(surnames) == 2:
        return "%s and %s" % tuple(surnames)
    return surnames[0] + " et al."


# ---------------------------------------------------------------------------
# THE NOTE AS IT WOULD READ AGAINST THE TLG
#
# THE INPUT'S LAYOUT, ALWAYS.  Nothing here writes a form of its own: the
# conventions are read off the apparatus being converted -- which separator
# ends a lemma, where an omission goes, how an addition is written -- and the
# rewritten note uses them.  A note in a shape not recognised is left exactly
# as printed, and a difference there is shown as a departure of its own.
#
# THE SHAPES, as an OCT prints them:
#
#   A   LEMMA SIGLA: READING SIGLA[: ...]      the lemma's witnesses named
#   B   LEMMA om. SIGLA                        those omit it; the rest have it
#   C   LEMMA] READING SIGLA[: ...]            the lemma is the other MSS'
#
# AND THE RULE, the user's: what the TLG's editor prints leads, named; the
# OCT's lemma follows, named; the other readings follow it.  Where the TLG
# prints one of the readings, that reading leads with its witnesses.  An
# omission never leads -- this apparatus never opens a note with `om.' -- so
# the TLG's editor joins the omitters in the form the note already uses.

SEGMENT = re.compile(r":(?![^()]*\))")


def split_top(text, sep):
    """TEXT split at SEP where it is not inside parentheses.
    `a W (b: c): d' is `a W (b: c)' and `d'."""
    out, depth, cur = [], 0, []
    for c in text:
        if c == "(":
            depth += 1
        elif c == ")":
            depth = max(depth - 1, 0)
        if c == sep and depth == 0:
            out.append("".join(cur).strip())
            cur = []
        else:
            cur.append(c)
    out.append("".join(cur).strip())
    return out


def unglue(text):
    """TEXT with a word split from sigla run onto it: `τότ'TW' is the
    lemma `τότ'' and the sigla `TW', printed without a space.

    NOT A GREEK SIGLUM: `βT' is two sigla, β and T, and split it read as
    `β T' -- the note's own text changed, and agreeing with nothing."""
    def split(m):
        greek, rest = m.group(1), m.group(2)
        if greek in GREEK_SIGLA:
            return m.group(0)
        return greek + " " + rest
    return re.sub(r"(?<!\S)([’ʼ'%s\u0300-\u036f]+)([A-Z]\S*)" % GREEK,
                  split, text)


def lost_lemma(note):
    """Whether NOTE, its reference off, has lost its lemma: it opens with
    sigla and goes on to a variant -- `βTW: εἶναι Ast', where the printed
    apparatus has `δεῖν βTW: εἶναι Ast'.  The page has no trace of the word;
    only the reader can give it."""
    tokens = unglue(note).split()
    if not tokens or ":" not in note:
        return False
    first = clean(tokens[0])
    starts = first[:1].isupper() and first[:1].isascii() or any(
        first.startswith(g) for g in GREEK_SIGLA)
    return starts and is_sigla(first)


def reading(segment):
    """(WORDS, OM) of a segment: its leading Greek, normalised, and whether
    it is an omission.  `om. βT' is (None, True).

    THE READING ENDS AT ITS WITNESSES, or at the first word that is not
    Greek: `προσρηθήσεται βTW' is one word, and read with its sigla it was
    two, which nothing agreed with.  A digit after a word is its occurrence,
    `καὶ1'."""
    seg = unglue(segment.strip())
    if seg.startswith("om."):
        return None, True
    out = []
    for token in seg.split():
        if is_sigla(token):
            break
        word = re.fullmatch(r"([%s\u0300-\u036f'’ʼ]+)\d?[,.;]?"
                            % GREEK, greekish(clean(token)))
        if not word:
            break
        n = norm(word.group(1))
        if n:
            out.append(n)
    return (out or None), False


def reading_accented(segment):
    """A segment's leading Greek as `accented' writes it, or None."""
    seg = unglue(segment.strip())
    if seg.startswith("om."):
        return None
    out = []
    for token in seg.split():
        if is_sigla(token):
            break
        word = re.fullmatch(r"([%s\u0300-\u036f'’ʼ]+)\d?[,.;]?"
                            % GREEK, greekish(clean(token)))
        if not word:
            break
        a = accented(word.group(1))
        if a:
            out.append(a)
    return out or None


def same(tlg_words, segment, accents):
    """Whether TLG_WORDS print SEGMENT's reading -- with ACCENTS, or not."""
    if accents:
        return [accented(w) for w, _ in tlg_words] == reading_accented(segment)
    return [n for _, n in tlg_words] == reading(segment)[0]


def shape(note):
    """(SHAPE, PARTS) of a note's text, the reference already off.

    A: PARTS is (LEMMA-SEGMENT, [SEGMENTS], SEPARATOR)
    B: PARTS is (LEMMA, SIGLA)
    C: PARTS is (LEMMA, [SEGMENTS], BRACKET, SEPARATOR)
    None where the note is not a reading -- `secl.', `cf.', Latin prose."""
    m = re.match(r"^([^:\]]*?)(\s*\]\s*)(.*)$", note)
    if m and reading(m.group(1))[0]:
        rest = [x.strip() for x in SEGMENT.split(m.group(3))]
        if all(reading(x)[0] or reading(x)[1] for x in rest[:1]):
            return "C", (m.group(1).strip(), rest, m.group(2), ": ")
    parts = [x.strip() for x in SEGMENT.split(note)]
    if len(parts) >= 2 and reading(parts[0])[0] and (
            reading(parts[1])[0] or reading(parts[1])[1]):
        return "A", (parts[0], parts[1:], ": ")
    m = re.match(r"^(.*?\S)\s+om\.\s+(.+)$", note)
    if len(parts) == 1 and m and reading(m.group(1))[0] and \
            "," not in m.group(2):
        return "B", (m.group(1), m.group(2))
    return None, None


def renumber_repeats(oct_lines):
    """OCT_LINES with a line the page numbers twice given the next number,
    and the list of what was renumbered, ((PRINTED, AS), ...).

    OSEO'S LAWS 8 NUMBERS 858a8 `858a1', a number it has used for the
    section's first line: the numbers fell back after a7, and it read as a
    transposition.  A moved line keeps its own number, which the page uses
    once; a number used twice is a misprint.  The second line so numbered
    becomes the one after the line before it, where that number is free."""
    used = {k for k, _ in oct_lines}
    seen, out, fixed = set(), [], []
    for k, t in oct_lines:
        if k in seen and out and len(k) == 3 and len(out[-1][0]) == 3:
            prev = out[-1][0]
            after = (prev[0], prev[1], prev[2] + 1)
            if after not in used:
                fixed.append((k, after))
                used.add(after)
                k = after
        seen.add(k)
        out.append((k, t))
    return out, fixed


def transposed_blocks(oct_lines):
    """The runs of OCT lines an editor has moved, as (KEYS, AFTER).

    AN EDITION PRINTS A TRANSPOSITION OUT OF ORDER, under the lines' own
    numbers: the Statesman's OCT has b5, b6, then d4, d5, d6 -- Robinson's
    transposition -- then b7.  So where the numbers fall back (b7 after d6),
    the moved run is either the one before it whose numbers are all past
    the line that follows (d4-d6, past b7), or the one after it whose
    numbers are all short of the line that went before.

    THE ONE WHOSE REMOVAL CLOSES THE GAP: take d4-6 out and b6 is followed
    by b7, the next line.  Shorter-is-moved, which this first used, chose
    b7-8 in a short text, the run after being the shorter there; it is the
    tie-break only.  AFTER is the line the run follows."""
    keys = [k for k, _ in oct_lines]

    def runs_on(a, b):
        """Whether line B comes straight after A: the next line, or the
        first of the next section or page."""
        if a is None or b is None or len(a) != 3 or len(b) != 3:
            return False
        if b == (a[0], a[1], a[2] + 1):
            return True
        if b[2] == 1 and b[0] == a[0] and len(a[1]) == 1 and \
                b[1] == chr(ord(a[1]) + 1):
            return True
        return b[2] == 1 and b[1] == "a" and b[0] == a[0] + 1

    def closes(run):
        before = keys[run[0] - 1] if run[0] > 0 else None
        after = keys[run[-1] + 1] if run[-1] + 1 < len(keys) else None
        return runs_on(before, after)

    out = []
    for i in range(1, len(keys)):
        if keys[i] >= keys[i - 1]:
            continue
        j = i
        while j > 0 and keys[j - 1] > keys[i]:
            j -= 1
        before = list(range(j, i))
        k = i
        while k < len(keys) and keys[k] < keys[i - 1]:
            k += 1
        after = list(range(i, k))
        candidates = [r for r in (before, after) if r]
        closing = [r for r in candidates if closes(r)]
        pool = closing or candidates
        if not pool:
            continue
        run = min(pool, key=len)
        if run and run[0] > 0:
            out.append(([keys[x] for x in run], keys[run[0] - 1]))
    return out


def ref(key, page=None):
    """KEY as an apparatus writes a line: `d 4', with the page where it is
    not PAGE: `260 a 1'."""
    if len(key) != 3:
        return cite(key)
    if page is not None and key[0] == page:
        return "%s %d" % (key[1], key[2])
    return "%d %s %d" % key


def kin(a, b):
    """Whether A and B, normalised words, look like a reading and the word
    it is a reading of, though more than a letter or two apart.

    THE SAME STEM, another ending -- `ὑπολαμβάνομεν Ab' for the text's
    ὑπολαμβάνεσθαι, `μόνον EΓ' for μόνη -- or one word inside the other,
    `ταύταις Γ' for αὗται.  OR THE SAME ENDING, another stem: `οἰόμεθα recc.'
    for ἡγούμεθα, `λαμβανομένων Ab' for λεγομένων, a verb for its synonym in
    the same form."""
    if len(a) < 3 or len(b) < 3:
        return False
    short = min(len(a), len(b))
    prefix = 0
    while prefix < short and a[prefix] == b[prefix]:
        prefix += 1
    if prefix >= 5 or (prefix >= 3 and prefix >= short - 1):
        return True
    if short >= 4 and (a in b or b in a):
        return True
    suffix = 0
    while suffix < short and a[-1 - suffix] == b[-1 - suffix]:
        suffix += 1
    # FIVE LETTERS, or four between words of about one length: -μεθα of
    # two verbs, but not -ικον of `θαυμαστοποιικὸν' and σοφιστικὸν
    return short >= 6 and (suffix >= 5 or (
        suffix == 4 and abs(len(a) - len(b)) <= 2))


def strays(notes, milestones, oct_lines, sigla=()):
    """Which notes are another work's, and which might be.

    NOTES are the page's, (MILESTONE, PIECES), in order.  Returns (LEFT_OUT,
    ASK): note indices to leave out, and indices to put to the reader.

    A REFERENCE PRINTED TWICE UNDER ONE LINE begins a second set of notes:
    an apparatus names a line once.  OSEO filed the volume's notes by
    Stephanus reference, and the Sophist and the Statesman share pages
    257-268 -- so the Sophist's notes on `265 d 6' came under the
    Statesman's 265d6, after its own `d 6'.  Under a repeated reference, a
    set with Greek words NONE of which is near the line's is LEFT OUT.  The
    testimonia repeat references too, which is why the words decide.

    A NOTE ON ITS OWN WITH NO WORD NEAR its line is ASKED about: another
    work's, like `θαυμαστοποιικὸν ... vide ad 224 a 4', or the Statesman's
    own and defective, like a note that has lost its lemma.

    NEAR: on the line or two either side, the same word or two letters from
    it.  A note with no Greek is neither: it cannot be judged."""
    order = [k for k, _ in oct_lines]
    pos = {k: i for i, k in enumerate(order)}
    line_words = {k: [n for _, n in words(t)] for k, t in oct_lines}

    def greek_of(pieces):
        return [n for t, in_abbr in pieces if not in_abbr
                for _, n in words(t)]

    def near_line(ns, key, pages=False, kinship=False):
        i = pos.get(key)
        if i is None:
            return True
        pool = [w for k in order[max(0, i - 2):i + 3] for w in line_words[k]]
        # WITH PAGES, also the same lines a page either side, OSEO filing
        # some notes a page late: `μεθιῶμεν' of 282c7 is under 283c7.  Such a
        # note is misfiled, not another work's.  BY A DISTINCTIVE WORD only,
        # five letters or more: `ἔτι' is on some line of any page.  And not
        # for the repeated-reference rule, which compares a set with its line.
        if pages and len(key) == 3:
            far = []
            for p_ in (key[0] - 1, key[0] + 1):
                for d in range(-2, 3):
                    far += line_words.get((p_, key[1], key[2] + d), [])
            if any(len(n) >= 5 and any(n == w or edits(n, w) <= 1
                                       for w in far) for n in ns):
                return True
        # STRICTER THAN A TYPO'S NEAR: a short word the same, a word of five
        # to seven letters one letter off, a longer one two.  Two letters off
        # in a four-letter word is nearly anything: the Sophist's `ἐνὸν' at
        # 263e10 was `near' a word of the Statesman's line, and kept.
        def close(a, b):
            if len(a) <= 4:
                # the same, or a letter more or fewer at the end: `δεῖν
                # Stephanus' for the text's δεῖ, `δὲ' for its `δʼ'
                # -- where the shorter is an elision, one letter, or three
                # letters or more: at two, `τὸ' met the Sophist's `τόδʼ'
                short = min(len(a), len(b))
                return a == b or (abs(len(a) - len(b)) == 1 and
                                  (short == 1 or short >= 3) and
                                  (a.startswith(b) or b.startswith(a)))
            return edits(a, b) <= (2 if len(a) >= 8 else 1)
        if any(close(n, w) for n in ns for w in pool):
            return True
        # KIN, for a question only: a reading of a word on the line, by its
        # stem or its ending.  Ross's Metaphysics prints readings without a
        # lemma by the hundred, and 269 were asked about as another work's.
        # Not for leaving out unasked, which keeps its strict test.
        return kinship and any(kin(n, w) for n in ns for w in pool)

    left_out, ask = set(), []
    i = 0
    while i < len(notes):
        mid = notes[i][0]
        j = i
        while j < len(notes) and notes[j][0] == mid:
            j += 1
        key = key_of(milestones[mid])
        sets, seen = [], set()
        for k in range(i, j):
            text = clean("".join(t for t, _ in notes[k][1])).strip()
            m = REF.match(text)
            ref = (m.group(2), m.group(3)) if m else None
            if not sets or (ref and ref in seen):
                sets.append([])
            if ref:
                seen.add(ref)
            sets[-1].append(k)
        if len(sets) > 1:
            for group in sets:
                ns = [n for k in group for n in greek_of(notes[k][1])]
                if ns and not near_line(ns, key):
                    left_out.update(group)
        for k in range(i, j):
            if k in left_out:
                continue
            ns = greek_of(notes[k][1])
            # A CONJECTURE PROPOSES WORDS THE TEXT HAS NOT, by its nature:
            # `an ὑπηρεσίαν? Campbell' is never a stray.
            text_k = clean("".join(t for t, _ in notes[k][1]))
            if re.search(r"\ban\b[^:]*\?|\bfort\.|\bconi\.|\bsusp\.",
                         text_k):
                continue
            # A READING AND ITS WITNESS, and nothing else, is this work's:
            # `ταύταις Γ', `τε Ab'.  Ross prints them by the hundred, a word
            # added or changed, and none was another work's -- which in the
            # Statesman were notes of another shape, a lemma and a reference
            # or a lemma lost.
            # ITS REFERENCE OFF FIRST, in any form: `11', `b 35', `1063a 1',
            # and a range, `988a 1–2' -- whose `–2' had been left, and
            # Susemihl's `οὐκ ἄρʼ' for οὐ γὰρ asked about as another work's
            bare_k = re.sub(
                r"^\s*(?:\d{3,4}\s*[a-e]?\s+)?(?:[a-e]\s*)?\d+(?:\s*[–-]\s*\d+)?\s+", "",
                REF.sub("", clean(text_k).strip(), count=1))
            # `ci.', coniecit, between a reading and its scholar: `δὴ ci.
            # Bonitz' is a conjecture, a reading as Susemihl's is
            bare_k = re.sub(r"(?<=\s)ci\.\s+", "", bare_k)
            if variant_only(re.sub(r"\s+", " ", bare_k).strip(), sigla):
                continue
            if ns and not near_line(ns, key, pages=True, kinship=True):
                ask.append(k)
        i = j
    return left_out, ask


# WORDS THAT NAME A WITNESS, or the editor himself, as sigla do: a reading
# `codd.' or `recc.' have, one Ross `scripsi'.  Words of the apparatus's
# Latin all the same -- not sigla -- but a reading is closed by them.
WITNESS_WORDS = {"codd", "recc", "rec", "cett", "vulgo", "edd", "scripsi",
                 "addidi", "seclusi", "inclusi", "supplevi", "conieci"}
# WORDS THAT SAY WHAT HAPPENED TO THE LEMMA, which stand for a reading after
# a `:' -- `τὸ alt. EJ Asc.: om. Ab' -- as Greek does.
WHAT_HAPPENED = {"om", "add", "del", "secl", "transp", "incl"}
ARTICLE = {"ὁ", "ἡ", "τὸ", "τό", "τοῦ", "τῷ", "τὸν", "τόν", "τὴν", "τήν", "τῆς",
           "τῇ", "οἱ", "αἱ", "τὰ", "τά", "τῶν", "τοῖς", "ταῖς", "τοὺς", "τούς",
           "τὰς", "τάς"}
# A LINE OF ITS OWN, after the sigla of the entry before: `ὕλη Ab 2 τὸ ἓν
# Bonitz' at 988b1 is a note on b1 and one on b2, run together by OSEO.
LINE_AHEAD = re.compile(r"^(?:\d{3,4}\s*)?(?:[a-e]\s+)?\d+(?:\s*[\u2013-]\s*\d+)?"
                        r"(?:\s*,\s*\d+)*\.?\s+(?=[%s<\[\u27e8\u2039\u2020])"
                        % GREEK)


def witnesses(word):
    """Whether WORD is sigla for split_entries: as is_sigla has it, or a run
    of the page's Greek sigla, `ΓΦ' -- which is_sigla, wanting a Latin
    capital or Latin after the Greek, took for a Greek word, and so cut
    `ὄντος codd. ΓΦ: ὄντος ἐντελέχεια' (1065b22) in two after `codd.'."""
    if is_sigla(word):
        return True
    t = clean(word).strip(".,;:()[]")
    # CAPITALS ARE MANUSCRIPTS even where their letters spell Latin: Slings's
    # `AD', the Eudemian Ethics' `L' -- `ad' and `l.' to is_sigla, which so
    # kept `οὖν om. F νῦν δὴ AD: νῦν F' (Rep. 340e7) as one note
    if re.fullmatch(r"[A-Z]{1,4}\d*", t):
        return True
    # A LONE GREEK CAPITAL, with or without its mark, `Γ', `Γi', `Φ2', is a
    # manuscript or a translation where the page has no SIGLA page to say so;
    # the Greek of a note does not stand as a capital by itself
    if re.fullmatch(r"[\u0391-\u03a9][a-z0-9]*", t):
        return True
    names = sorted(GREEK_SIGLA, key=len, reverse=True)
    taken = 0
    while t:
        for g in names:
            if g and t.startswith(g):
                t = t[len(g):]
                taken += 1
                break
        else:
            # Latin or a digit after a Greek siglum, `Γi', is its mark
            return taken > 0 and bool(re.fullmatch(r"[A-Za-z0-9]+", t))
    return taken > 0


def split_entries(text):
    """TEXT, one note as the page gives it, as the entries it holds.

    OSEO RUNS SOME NOTES TOGETHER: `d 9 τινὰ ἐν αὐτῇ W διαφυὴν W: διαφυγὴν
    βT' is a variant-only note on W's word order and a note on διαφυὴν.
    Read as one, its `lemma' matched neither text.  An entry has one run of
    Greek before its witnesses; so where a new run of Greek follows sigla
    DIRECTLY, a new entry begins.  Greek in parentheses -- `(-ποιηκὸν β)' --
    belongs to the entry it is in.  The reference stays with the first
    entry; the rest follow it as continuations do.

    AFTER THE `:' AS BEFORE IT.  Ross's Metaphysics runs notes together
    after the second reading as often as after the first: `τῷ ἐλαχίστῳ Ab
    γρ. E Al.: τῶν οὐκ ἐλαχίστων E Asc.c μετρῆται Ab' at 983a17 is a note
    on τῷ ἐλαχίστῳ and one on μετρεῖται, and the second printed inside the
    first's reading, on the wrong word.  A `:' or `]' opens a further
    reading of the same entry; Greek straight after ITS witnesses opens
    another entry.  So does a line number there, `ὕλη Ab 2 τὸ ἓν Bonitz'.
    A COMMA AFTER THE WITNESSES is one more reading of the same entry
    after a `:' or a place -- `ἀθρῶν, τότε ci. Schwegler, ἀθρεῖ καὶ τότε
    Christ', `post ἑτέρας add. λέγειν Ab, λέγει J2' -- and before them only
    where what follows says nothing of a witness: `εἴη ἂν ἢ … εἴδη om. J,
    ἦ ἂν ἡ … εἴδη in marg. habet' is J's margin.  `⟨τῷ⟩ add. Christ,
    ⟨εἶναι⟩ addidi' is two additions, and two entries.  A comma between
    witnesses, `fort. Al. et Asc., Jaeger', is neither.

    ARISTOTLE'S LETTERS are not witnesses: `εἶναι τοῦ A] τοῦ A εἶναι a' at
    1047b15 is one note, its `A' the lemma's own.  They come with the
    article, τὸ A, τοῦ A, τὰ AB, and a witness does not: `οὐσίας μὲν E ἢ pr.
    EΓ' (988b13) is a note ending in E and one on ἢ."""
    m = REF.match(text)
    ref_ = m.group(0) if m else ""
    body = unglue(text[len(ref_):])
    toks = list(re.finditer(r"\S+", body))

    def is_witness(word, k=None):
        if not witnesses(word):
            return False
        # capitals after the article are one of Aristotle's letters
        if k is not None and k > 0 and \
                re.fullmatch(r"[A-Z]{1,3}", clean(word).strip(".,;:]")) and \
                clean(toks[k - 1].group(0)).strip(".,;:") in ARTICLE:
            return False
        return True

    def nxt(k):
        return toks[k + 1].group(0) if k + 1 < len(toks) else ""

    def says_witness(k):
        """Whether the Greek starting at token K is followed by a witness."""
        for t in toks[k:]:
            w = t.group(0)
            if re.search("[%s]" % GREEK, w) and not is_witness(w) and \
                    not re.match(r"^γρ\.?", w):
                continue
            return is_witness(w) or \
                clean(w).strip(".,;:").lower() in WITNESS_WORDS
        return False

    seen_greek = sigla_after = False
    later = False          # past the entry's first `:' or `]'
    had_place = False      # the entry opened with `ante' or `post'
    comma = False          # the witnesses just ended in a comma
    # THE WORD AFTER `ante' OR `post' IS A PLACE, not the entry's reading:
    # `ante τὸν γρ. Al. καὶ ὥσπερ τῶν μαθηματικῶν' (985b12) is Alexander
    # writing καὶ ὥσπερ ... before τὸν -- one entry, whose reading comes
    # after its witness.  It was cut at καὶ.
    place_next = False
    depth = 0

    def cut(at):
        first = (ref_ + body[:at]).strip().rstrip(",")
        return [first] + split_entries(body[at:].strip())

    for k, tok in enumerate(toks):
        word = tok.group(0)
        low = clean(word).strip(".,;:").lower()
        # A SIGLUM RUN ON TO ITS COLON, `Kb Γ:ταῦτα Lb Mb' (EN 1128b33): the
        # witnesses end, the next reading of the same entry begins
        pre_, colon_, post_ = word.partition(":")
        if depth == 0 and colon_ and pre_ and post_ and \
                re.search("[%s]" % GREEK, post_) and is_witness(pre_):
            later, seen_greek, sigla_after, place_next = True, True, False, \
                False
            continue
        if depth == 0 and low in ("ante", "post"):
            place_next = had_place = True
            continue
        # `γρ.' IS A SIGN AMONG THE WITNESSES, γράφεται, `reads as a
        # variant': Greek, but not a new entry.  `τρόπος codd. Γ γρ. Al.
        # Asc.c: λόγος Al.' at 995a17 is one note, and was split at it.
        if depth == 0 and re.match(r"^γρ\.?,?:?$", word):
            # a sign before a WITNESS; before Greek it opens the reading,
            # `ad τι add. γρ. ἔστι τοῦτο E' (1048b4)
            if seen_greek:
                # after a witness it is one more, `τούτου E γρ ἂν Alc' a note
                # ending in E's variant and one on ἂν
                sigla_after = sigla_after or is_witness(nxt(k), k + 1)
            if word.endswith(":"):
                later, seen_greek, sigla_after = True, False, False
            continue
        if depth == 0 and not word.startswith("("):
            if seen_greek and sigla_after and LINE_AHEAD.match(
                    body[tok.start():]) and \
                    reads_as_entry(LINE_AHEAD.sub("", body[tok.start():])):
                return cut(tok.start())
            greek = bool(re.search("[%s]" % GREEK, word)) and \
                not is_witness(word, k)
            letter = not greek and witnesses(word) and not is_witness(word, k)
            if greek and comma:
                comma = False
                if later or had_place or not says_witness(k):
                    # one more reading of the same entry
                    seen_greek, sigla_after = True, False
                    depth += word.count("(") - word.count(")")
                    depth = max(depth, 0)
                    continue
                return cut(tok.start())
            comma = False
            if greek and place_next:
                # THE PLACE, and not a reading
                place_next = False
                depth += word.count("(") - word.count(")")
                depth = max(depth, 0)
                continue
            if greek and seen_greek and sigla_after and reads_as_entry(
                    body[tok.start():],
                    strict=body[:tok.start()].rstrip().endswith(";")):
                return cut(tok.start())
            if greek:
                seen_greek = True
                sigla_after = False
            elif letter:
                # one of Aristotle's letters, text like the Greek round it
                seen_greek, sigla_after = True, False
            elif seen_greek and (is_witness(word, k) or low in WITNESS_WORDS):
                sigla_after = True
            elif later and low in WHAT_HAPPENED:
                # `om.' after the `:' is the reading
                seen_greek, sigla_after = True, False
            else:
                # LATIN BETWEEN keeps it one entry: `ἂν om. W, qui mox
                # κατανοήσομεν scripsit' is a sentence about W, and `sed'
                # goes on about the same reading.  Only Greek straight
                # after the sigla begins another.
                sigla_after = False
        depth += word.count("(") - word.count(")")
        depth = max(depth, 0)
        if depth == 0 and (word.endswith(":") or "]" in word):
            # a further reading of the same entry
            later, seen_greek, sigla_after, place_next = True, False, False, \
                False
        elif depth == 0 and sigla_after and word.endswith(","):
            comma = True
    return [text]


# THE LATIN A NOTE IS MADE OF, outside parentheses: what was done, where,
# by which hand, on whose word.  Anything else -- `tenendum est', `intellege',
# `suspectum', `cf.' -- is the editor's comment, and Greek in it is quoted.
NOTE_LATIN = {"om", "add", "del", "secl", "transp", "incl", "pr", "prius",
              "alt", "tert", "quart", "ult", "bis", "ter", "quater", "sexies",
              "sup", "lin", "in", "marg", "ras", "et", "fort", "ut", "vid",
              "ci", "coni", "sscr", "ac", "pc", "mg", "ex", "fecit", "facit",
              "ante", "post", "ad", "cum", "vel", "corr", "exp", "correxi",
              "restitui", "transposui", "delevi", "dedi", "habet", "habent",
              "praebet", "praebent", "legit", "legunt"} | WITNESS_WORDS


def reads_as_entry(rest, strict=False):
    """Whether REST, cut off a note after its `:' or at a line number, is an
    entry of its own: Greek, then witnesses, with no Latin but a note's.

    The cut after the `:' is right for Ross's run-on notes -- `... E Asc.c
    μετρῆται Ab' -- and wrong where an editor goes on in a sentence that
    quotes Greek: Jaeger's `ὅσα Ab sscr. E γρ edd.; ὅσαι tenendum est',
    Slings's `F, ex v.l. γε τάξαι ortum', the Thucydides `περὶ] παρὰ Arist.
    Ἀθ. Πολ. 18. 3'.  Those have no witness after their Greek, or Latin of
    their own, or a `;' before them.  STRICT, after a `;', allows no Latin
    after the witness either: Ross ends a note with one, `ἕν om. EJΓ; ἓν
    καὶ γρ. E: ...' (1045b19), and Jaeger goes on about the same reading,
    `τοῦ scripsi; τὸ codd. pendet a τῷ μὴ προσκατηγορεῖσθαι'."""
    depth, greek, witness = 0, False, False
    for tok in rest.split():
        w = clean(tok)
        opening = depth
        depth = max(depth + w.count("(") - w.count(")"), 0)
        if opening or w.startswith("("):
            continue
        bare = w.strip(".,;:[]⟨⟩<>†")
        low = bare.lower()
        if not bare or re.fullmatch(r"[\d–…\-.,]+[a-e]?", bare) or \
                re.match(r"^γρ\.?", w):
            pass
        elif re.search("[%s]" % GREEK, bare) and not witnesses(bare):
            if witness:
                break          # the next entry's Greek: this one is complete
            greek = True
        elif witnesses(bare) or low in WITNESS_WORDS:
            witness = greek or witness
        elif low.rstrip(".") in NOTE_LATIN:
            pass
        elif witness and not strict:
            # LATIN AFTER THE WITNESS is about the witness, `Π8, quae et
            # στρατευόντων agnoscit': the entry is complete
            break
        else:
            return False
        if "]" in w and not witness:
            # the lemma's bracket: its reading and witnesses follow,
            # `λήκυθος] λήκυθος ἡ καλλίστη codd.'
            greek = False
        elif w.endswith((":", ";")) or "]" in w:
            break
    return greek and witness


def chapters_of(p, aligned=None):
    """The page's chapters as the store writes them, [{cite, chapter}], and
    what was made good, [TEXT].

    OSEO MARKS MOST BOOKS' FIRST CHAPTER NOT AT ALL: Ross's Metaphysics Ε, Η
    to Ν begin at 2.  The page is one book, its title the first thing on it,
    so chapter 1 is its first line with text -- not its first line, which
    is the title's, empty: Ε's 1025b2, which the TLG has not.  AND IT
    MISPRINTS: Ζ's chapter 13 is `3' (1038b1), a number below the one
    before; Δ has no 13 at all, which is said and not guessed at.

    BY THE TLG'S LINE where the two are aligned: OSEO numbers the first line
    of Η 1042a2 and of Θ 1045b26, the TLG 1042a3 and 1045b27.  The chapter
    is where its first word is in the TLG."""
    def at_tlg(key):
        if aligned is None or key not in aligned.a_by_line:
            return key
        for i in aligned.a_by_line[key]:
            j = aligned.to_b[i]
            if j is not None:
                return aligned.b[j][2]
        return key

    out, said = [], []
    first = next((key_of(v) for v, t in p.lines
                  if LINE_MS.match(v) and t.strip()), None)
    prev = None
    for c in p.chapters:
        if not LINE_MS.match(c["row"][0]):
            continue
        n = c["n"]
        at = key_of(c["row"][0])
        if prev is not None and n <= prev and (prev + 1) % 10 == n:
            said.append("chapter %d printed `%d' (%s)"
                        % (prev + 1, n, cite(at_tlg(at))))
            n = prev + 1
        elif prev is not None and n > prev + 1:
            said.append("no chapter %s marked, before %s" % (
                ", ".join(str(k) for k in range(prev + 1, n)),
                cite(at_tlg(at))))
        if not out and n != 1 and p.titled and first is not None and \
                first < at:
            out.append({"cite": cite(at_tlg(first)), "chapter": 1})
            said.append("chapter 1 at the book's first line (%s)"
                        % cite(at_tlg(first)))
        out.append({"cite": cite(at_tlg(at)), "chapter": n})
        prev = n
    return out, said


def own_line(p, mid, part):
    """The milestone for PART, an entry split off a note under MID: MID, or
    where PART opens with a line of its own -- `2 τὸ ἓν Bonitz' run on to a
    note on 988b1 -- that line's, made as rekey_notes makes one.  Under MID
    it was looked for on b1, and missed."""
    value = p.milestones.get(mid) or ""
    m = LINE_MS.match(value)
    if not m:
        return mid
    r = re.match(r"^\s*(?:(\d{3,4})\s*)?(?:([a-e])\s+)?(\d+)\s", part)
    if not r:
        return mid
    page_ = int(r.group(1)) if r.group(1) else int(m.group(1))
    section = r.group(2) or m.group(2)
    made = "%04d%s%04d-" % (page_, section, int(r.group(3)))
    if made == value:
        return mid
    new_id = "%s#%s" % (mid, made)
    p.milestones[new_id] = made
    return new_id


def split_sigla(token, known):
    """TOKEN, a run of sigla, as the page's own sigla: `βT' is β and T,
    `Wsv' is W with its `sv'.  Longest first; where the run cannot be made
    of KNOWN ones, it is left whole."""
    out, rest = [], token
    names = sorted(known, key=len, reverse=True)
    while rest:
        for name in names:
            if name and rest.startswith(name):
                out.append(name)
                rest = rest[len(name):]
                break
        else:
            # what follows a siglum and is not one -- `sv', `mg', a digit --
            # belongs to it
            if out and re.fullmatch(r"[a-z0-9]+", rest):
                return out
            return [token]
    return out


def pieces_of(text):
    """TEXT as pieces, (TEXT, IN-ABBR), its sigla marked as the page marks
    them -- for an entry made by splitting, or a note given its lemma."""
    return [(tok + " ", is_sigla(tok)) for tok in unglue(text).split()]


def variant_only(note, sigla=()):
    """The reading of a note that prints only a reading and its witnesses,
    as a list of its Greek words, or None for any other kind of note.

    ONE SEGMENT: no `:' and no `]', which are a lemma's; and no `om.',
    `add.', `secl.', `del.' or `transp.', which say what happened to a lemma
    rather than give a reading.

    A WITNESS AFTER THE READING: a siglum by its shape, or one of SIGLA, the
    page's own -- Jaeger's lowercase `b'.  `ἡ supplevi' is Jaeger saying what
    he did, not a manuscript's reading, and read as one it was spelled out
    against Ross as `διὸ ἥ] ἡ supplevi'."""
    if ":" in note or "]" in note or re.search(
            r"\b(om|add|secl|del|transp|post|ante)\.", note):
        return None
    # A REFERENCE FIRST, `21–22 μὲν καθόλου recc.': not part of the reading
    note = re.sub(r"^\s*(?:\d{3,4}\s*[a-e]?\s+)?(?:[a-e]\s*)?\d+"
                  r"(?:\s*[,–-]\s*\d+)?\.?\s+", "", note)
    out = []
    tokens = note.split()
    witness = False
    for token in tokens:
        bare = clean(token).strip(".,;:()")
        if is_sigla(token) or bare in sigla or clean(token).strip() in sigla:
            witness = True
            break
        word = re.fullmatch(r"([%s\u0300-\u036f'’ʼ]+)\d?[,.;]?" % GREEK,
                            greekish(clean(token)))
        if not word:
            break
        out.append(word.group(1))
    if not out or not witness:
        return None
    return out


def against(note, tlg_words, tlg_name, oct_name, oct_text=None,
            oct_accented=None, others_word="cett."):
    """NOTE rewritten with what the TLG prints, or None to leave it be.

    TLG_WORDS are the TLG's words where the lemma stands, as (ORIGINAL,
    NORMALISED); an empty list is an omission.  OCT_TEXT and OCT_ACCENTED are
    what the OCT's TEXT prints there, without accents and with.

    NONE WHERE THE TLG AGREES with the OCT's text OR its lemma.  The two can
    differ: the Statesman's text prints `μείξομεν' where its note cites
    `μίξομεν', and its text has a typo, `διαναπαυσωμζν', where the note has
    it right.  Agreeing with either is agreeing with Duke et al.

    ACCENTS COUNT ONLY WHERE THEY ARE THE DIFFERENCE: where the lemma and a
    recorded variant are the same letters -- `τούτοισι βW: τουτοισί T' --
    the TLG's accents decide which it prints.  Elsewhere a different accent
    is not a different reading."""
    if tlg_words is None:
        return None
    # A NOTE THAT NAMES THE TLG'S EDITOR already says what he prints:
    # Jaeger's apparatus cites Ross, `ἀρχὴ Π ...: ἀρχῇ Ab Ross', and read
    # against Ross it was rearranged into what Jaeger did not write.
    if tlg_name and re.search(r"(?<!\w)%s(?!\w)" % re.escape(tlg_name),
                              note):
        return None
    # (ORIGINALS, NORMALISED), two lists, as the alignment gives them.
    if isinstance(tlg_words, tuple) and len(tlg_words) == 2 and \
            isinstance(tlg_words[0], list):
        tlg_words = list(zip(tlg_words[0], tlg_words[1]))
    kind, parts = shape(note)
    if kind is None:
        return None
    printed = " ".join(w for w, _ in tlg_words)
    normed = [n for _, n in tlg_words]
    omits = not tlg_words
    if kind == "A":
        lemma_seg, others = parts[0], parts[1]
    elif kind == "C":
        lemma_seg, others = parts[0], parts[1]
    else:
        lemma_seg, others = parts[0], []
    accents = any(reading(x)[0] == reading(lemma_seg)[0] for x in others
                  if reading(x)[0])

    def agrees():
        if omits:
            return False
        if accents:
            acc = [accented(w) for w, _ in tlg_words]
            return acc == reading_accented(lemma_seg) or (
                oct_accented is not None and acc == oct_accented)
        return normed == reading(lemma_seg)[0] or (
            oct_text is not None and normed == oct_text)

    if agrees():
        return None

    def named(text, name):
        return text + " " + name

    if kind == "A":
        lemma_seg, others, sep = parts
        if omits:
            for k, seg in enumerate(others):
                if reading(seg)[1]:
                    rest = others[:k] + [named(seg, tlg_name)] + others[k + 1:]
                    return sep.join([named(lemma_seg, oct_name)] + rest)
            return sep.join([named(lemma_seg, oct_name)] + others +
                            ["om. " + tlg_name])
        for k, seg in enumerate(others):
            if same(tlg_words, seg, accents):
                rest = others[:k] + others[k + 1:]
                return sep.join([named(seg, tlg_name),
                                 named(lemma_seg, oct_name)] + rest)
        return sep.join([named(printed, tlg_name),
                         named(lemma_seg, oct_name)] + others)

    if kind == "B":
        lemma_text, sigla = parts
        if omits:
            return "%s om. %s" % (lemma_text, named(sigla, tlg_name))
        return ": ".join([named(printed, tlg_name),
                          named(lemma_text, oct_name),
                          "om. " + sigla])

    if kind == "C":
        lemma_text, others, bracket, sep = parts
        if omits:
            for k, seg in enumerate(others):
                if reading(seg)[1]:
                    rest = others[:k] + [named(seg, tlg_name)] + others[k + 1:]
                    return lemma_text + bracket + sep.join(rest)
            return lemma_text + bracket + sep.join(others + ["om. " + tlg_name])
        # `others' IS THE NOTE'S LIST OF READINGS in this function; the word
        # a `]' lemma stands for is OTHERS_WORD.  Named alike, the word was
        # shadowed by the list and every `]' note raised a TypeError.
        cett = named(lemma_text + " " + others_word, oct_name)
        for k, seg in enumerate(others):
            if same(tlg_words, seg, accents):
                rest = others[:k] + others[k + 1:]
                return named(seg, tlg_name) + bracket + sep.join([cett] + rest)
        return named(printed, tlg_name) + bracket + sep.join([cett] + others)
    return None


def conventions(notes):
    """How THIS apparatus writes things, read off its notes.

    `model': `]' or `:', whichever more notes use.  `omission': `after' for
    `LEMMA om. SIGLA', `segment' for `...: om. SIGLA'.  `addition': `post'
    or `ante', for `post X add. Y'.  Ties go to what the OCT does."""
    colon = sum(1 for n in notes if ":" in n)
    bracket = sum(1 for n in notes if re.search(r"\S\s*\]", n))
    after = sum(1 for n in notes if re.search(r"[%s]\S*\s+om\.\s" % GREEK,
                                               greekish(n)))
    seg = sum(1 for n in notes if re.search(r":\s*om\.\s", n))
    post = sum(1 for n in notes if re.search(r"\bpost\s.*\badd\.", n))
    ante = sum(1 for n in notes if re.search(r"\bante\s.*\badd\.", n))
    return {"model": "]" if bracket > colon else ":",
            "omission": "segment" if seg > after else "after",
            "addition": "ante" if ante > post else "post"}


def suspect_copy(oct_words, tlg_words, forms):
    """Which copy of one edition is likely wrong where they differ: `oseo'
    where the page's word is unknown to Diogenes' FORMS and the TLG's known,
    `tlg' the other way round, None where both or neither are known, where
    a word is missing, or where there are no forms to ask."""
    if not forms or not oct_words or not tlg_words:
        return None
    o = [n for _, n in words(oct_words)]
    t = [n for _, n in words(tlg_words)]
    if len(o) != 1 or len(t) != 1:
        return None
    o_known, t_known = o[0] in forms, t[0] in forms
    if t_known and not o_known:
        return "oseo"
    if o_known and not t_known:
        return "tlg"
    return None


def departure_note(oct_words, tlg_words, before, after, conv,
                   tlg_name, oct_name):
    """A departure written as this apparatus writes a note.

    A DIFFERENT READING: what the TLG prints first, as every rewritten note
    has it -- `τοῦτο Burnet: ταῦτα Duke et al.'.

    AN OMISSION OR AN ADDITION BY ITS NEIGHBOUR, the user's form: `post τῆς
    add. τε Duke et al.: om. Burnet'.  `τε om. Burnet' did not say where on
    the line the word was; the word beside it does, and BEFORE and AFTER
    come with an occurrence number where they appear twice on their line, as
    the apparatus writes `καὶ1'.  `post' with the word before, `ante' with
    the word after where none precedes on the line -- or first, where this
    apparatus prefers `ante'."""
    sep = conv["model"] + " " if conv["model"] == "]" else ": "
    if oct_words and tlg_words:
        return named_join(tlg_words, tlg_name) + sep + \
            named_join(oct_words, oct_name)
    if oct_words:
        added, has, lacks = oct_words, oct_name, tlg_name
    else:
        added, has, lacks = tlg_words, tlg_name, oct_name
    if conv.get("addition") == "ante" and after:
        where = "ante %s" % after
    elif before:
        where = "post %s" % before
    elif after:
        where = "ante %s" % after
    else:
        where = ""
    return ("%s add. %s %s" % (where, added, has)).strip() + sep + \
        "om. " + lacks


def departure_text(oct_words, tlg_words, before, tlg_name, oct_name,
                   conv=None, after=None):
    """A departure as a note: OCT_WORDS and TLG_WORDS as strings, None for
    none.  BEFORE and AFTER are the OCT's words beside it, for an addition.
    CONV is the apparatus' conventions; this OCT's where not given."""
    conv = conv or {"model": ":", "omission": "after", "addition": "post"}
    return departure_note(oct_words or "", tlg_words or "", before, after,
                          conv, tlg_name, oct_name)


def named_join(words, name):
    return words + " " + name


def surname_short(text):
    """The first surname, and `et al.' after two: Duke et al."""
    names = re.split(r"[(:]", text or "")[0]
    chunks = [c.strip() for c in re.split(r",\s*(?:and\s+)?|\s+(?:and|&)\s+",
                                          names) if c.strip()]
    out = []
    for c in chunks:
        ws = [w for w in c.split() if re.match(r"^[A-Z][A-Za-z'’-]*[a-z][A-Za-z'’-]*$", w)]
        if ws:
            out.append(ws[-1])
    if not out:
        return None
    if len(out) == 1:
        return out[0]
    if len(out) == 2:
        return "%s and %s" % tuple(out)
    return out[0] + " et al."


def lisp(value):
    """VALUE printed so that Emacs's `read' gives it back."""
    if value is None or value is False:
        return "nil"
    if value is True:
        return "t"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, Sym):
        return str(value)
    if isinstance(value, str):
        return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(value, Cons):
        return "(" + lisp(value.car) + " . " + lisp(value.cdr) + ")"
    if isinstance(value, dict):
        return "(" + " ".join(":%s %s" % (k, lisp(v))
                              for k, v in value.items()) + ")"
    return "(" + " ".join(lisp(v) for v in value) + ")"


class Sym(str):
    pass


class Cons:
    def __init__(self, car, cdr):
        self.car, self.cdr = car, cdr


def surnames(editors):
    """`Ross' of `W. D. Ross (ed.)', `Walzer and Mingay' of `R. R. Walzer
    and J. M. Mingay (eds)', `Smith et al.' of three or more: what a tab
    calls an editor."""
    if not editors:
        return None
    t = re.sub(r"\s*\((?:ed|eds)\.?\)\s*$", "", editors.strip())
    names = [n.split()[-1] for n in re.split(r"\s*(?:,|\band\b|&)\s*", t)
             if n.split()]
    # THREE OR MORE, as an apparatus cites them: `Duke et al.'
    if len(names) > 2:
        return names[0] + " et al."
    return " and ".join(names)


SEE = re.compile(r"\bsee\s+([^,]+?),\s*(.*)$", re.S)
# HOW FAR A NOTE REACHES: `On 1013a14–16', `On 631b6–d1', Ross's `4–7.'
REACH = re.compile(r"(?:^|\bOn\s+)(?:(\d{1,4})\s*([a-e])\s*)?(\d+)\s*[–-]"
                   r"\s*(?:(\d{1,4})\s*)?(?:([a-e])\s*)?(\d+)")


def reach(text, key):
    """The last line a note on KEY says it covers, or None."""
    m = REACH.search(text)
    if not m or len(key) != 3:
        return None
    page = int(m.group(1)) if m.group(1) else key[0]
    col = m.group(2) or key[1]
    if (page, col, int(m.group(3))) != tuple(key) and m.group(1):
        return None
    end = (int(m.group(4)) if m.group(4) else page, m.group(5) or col,
           int(m.group(6)))
    return end if end > tuple(key) else None


def layers_of(p, aligned, edition):
    """The page's notes of other kinds, as layers: [{kind, author, edition,
    entries}], one a kind.

    FILED BY THE LINE THEY HANG FROM, which a scholarship note carries
    (`1013a0014-') and a commentary note takes from its milestone; one
    under a chapter's title goes to the first line after it.  On TLG lines
    where there is a TLG text: where the OCT's first word of the line goes,
    or where the note's bold lemma is found.  NOT READ AGAINST ANYTHING --
    a commentary is kept as its author wrote it."""
    # THE FIRST LINE AFTER EVERY MILESTONE, in the page's order
    next_line, pending = {}, []
    for mid, value in p.milestones.items():
        if is_line(value):
            for x in pending:
                next_line[x] = value
            pending = []
            next_line[mid] = value
        else:
            pending.append(mid)
    lines_known = {k for k, _ in p.lines}
    layers = {}
    for o in p.others:
        # THE FIRST OF SEVERAL: the Eudemian Ethics writes some
        # `1214a0008- 1214a0008-', a value for each line the note is on.
        v = ((o["value"] or "").split() or [""])[0]
        if not is_line(v):
            v = next_line.get(o["mid"]) or next_line.get(v) or ""
        if not is_line(v):
            continue
        oct_key = key_of(v)
        text = "\n\n".join(re.sub(r"\s+", " ", clean(x)).strip()
                            for x in o["paras"] if clean(x).strip())
        if not text:
            continue
        bold = re.sub(r"\s+", " ", clean(o["bold"])).strip()
        key = oct_key
        if aligned is not None:
            greek = [norm(w) for w in re.findall(r"[%s]+" % GREEK, bold)]
            at, _, _ = aligned.place(oct_key, greek)
            key = at or oct_key
        e = {"cite": cite(key), "page": str(key[0]),
             "section": key[1] if len(key) == 3 else None,
             "line": key[-1], "text": text}
        if key != oct_key:
            e["oct-cite"] = cite(oct_key)
        else:
            to = reach(bold if bold else text, oct_key)
            if to:
                e["to"] = cite(to)
        if bold:
            e["lemma"] = bold
        author = edition.get("author")
        if o["kind"] == "scholarship":
            m = SEE.search(text)
            if m:
                e["author"] = m.group(1).strip()
            if o["href"]:
                e["href"] = o["href"]
            author = "OSEO"
        elif o["kind"] == "dictionary":
            if o["entry"]:
                e["entry"] = o["entry"][1]
                author = o["entry"][0]
            else:
                author = "dictionary"
        lay = layers.setdefault((o["kind"], author), {
            "kind": o["kind"], "author": author,
            "edition": edition.get("label"), "entries": []})
        lay["entries"].append(e)
    order = {"commentary": 0, "scholarship": 1, "dictionary": 2}
    out = sorted(layers.values(),
                 key=lambda l: (order.get(l["kind"], 3), l["author"] or ""))
    for l in out:
        # A LINE UNDER THE TITLE, `t3', before the page's numbered lines,
        # as it is in the text
        l["entries"].sort(key=lambda e: (int(e["page"]), e["section"] or "",
                                         (0, e["line"]) if isinstance(
                                             e["line"], str)
                                         else (1, e["line"] or 0)))
    return out


def span_of(oct_lines, aligned):
    """[FIRST, LAST] cite of OCT_LINES, on the TLG's lines if ALIGNED."""
    keys = [k for k, _ in oct_lines if len(k) >= 3]
    if not keys:
        return None
    lo, hi = min(keys), max(keys)
    if aligned is not None:
        a, _, _ = aligned.place(lo, [])
        b, _, _ = aligned.place(hi, [])
        # THE LAST LINE'S LAST WORD, not its first: the TLG may put the
        # page's last words on a line after the one its first word is on.
        idx = aligned.a_by_line.get(hi)
        if idx and aligned.to_b[idx[-1]] is not None \
                and aligned.to_b[idx[-1]] < len(aligned.b):
            b = aligned.b[aligned.to_b[idx[-1]]][2]
        lo, hi = a or lo, b or hi
    return [cite(lo), cite(hi)]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("page")
    ap.add_argument("--corpus", required=True)
    ap.add_argument("--author", required=True)
    ap.add_argument("--work", required=True)
    ap.add_argument("--tlg", help="the TLG text, CITATION<TAB>TEXT per line")
    ap.add_argument("--tlg-editor", default="TLG",
                    help="the TLG text's editor, as the notes name him")
    ap.add_argument("--short", help="the OCT's editors, as the notes name "
                    "them; derived from the page where not given")
    ap.add_argument("--forms", help="Diogenes' greek-analyses.txt, the "
                    "attested forms typos are judged against")
    ap.add_argument("--corrections", help="the reader's answers about typos, "
                    "JSON: [{cite, printed, as}]; `as' null keeps the word")
    ap.add_argument("--list-typos", action="store_true",
                    help="print the typos not yet answered, as JSON, and stop")
    ap.add_argument("--others", default="cett.",
                    help="what a `]' lemma stands for, when written out")
    ap.add_argument("--same-edition", choices=("auto", "yes", "no"),
                    default="auto",
                    help="whether the page and the TLG text are one edition; "
                    "by default, whether the TLG's editor is among the page's")
    ap.add_argument("--describe", action="store_true",
                    help="say what the page is, as JSON -- its first and last "
                    "lines, edition and counts -- and stop")
    ap.add_argument("--sigla-page", action="append", default=[],
                    help="an edition's saved SIGLA page: its sigla are the "
                    "store's, before those read from the notes")
    ap.add_argument("--out")
    args = ap.parse_args(argv)

    p = Page()
    with open(args.page, encoding="utf-8", errors="replace") as f:
        p.feed(f.read())
    # THE EDITION'S OWN LIST OF SIGLA, where there is a SIGLA page: its
    # descriptions are the store's.  The notes' abbreviations add what it
    # does not list.
    for sp in args.sigla_page:
        q = Page()
        with open(sp, encoding="utf-8", errors="replace") as f:
            q.feed(f.read())
        for k, v in q.abbreviations.items():
            p.sigla[k] = v
    if args.describe:
        # WHAT AN IMPORT OF A FOLDER NEEDS TO ORDER AND SHOW ITS PAGES,
        # without the TLG text: the first and last line, the edition, the
        # counts.  A page with no lines or no notes says so, and is left out.
        keys = [k for k in (key_of(v) if is_line(v) else None
                            for v, _ in p.lines) if k]
        json.dump({"page": args.page,
                   "first": cite(keys[0]) if keys else None,
                   "last": cite(keys[-1]) if keys else None,
                   "first-key": list(keys[0]) if keys else None,
                   "editors": p.editors or None,
                   "published": p.published or None,
                   "lines": len(p.lines), "notes": len(p.notes),
                   # A SIGLA PAGE: no lines, no notes, a list of witnesses
                   "sigla": (len(p.abbreviations)
                             if not p.lines and not p.notes else None),
                   "kinds": {k: n for k, n in Counter(
                       o["kind"] for o in p.others).items()} or None},
                  sys.stdout, ensure_ascii=False)
        return 0
    if not args.out:
        sys.exit("--out is wanted, the store to write")
    if not p.notes and not (p.others and p.lines):
        sys.exit("no notes in %s -- is it a saved OSEO page?"
                 % args.page)

    GREEK_SIGLA.update(k for k in p.sigla if re.match("[%s]" % GREEK, k))
    page_lines_elsewhere = strip_page_lines(p)
    rekey_notes(p)
    # NOTES RUN TOGETHER SPLIT, before anything reads them: each entry is
    # placed, read and rewritten on its own, under the same milestone.
    expanded = []
    for mid, pieces in p.notes:
        text = re.sub(r"\s+", " ", clean("".join(t for t, _ in pieces)).strip())
        parts = split_entries(text)
        if len(parts) == 1:
            expanded.append((mid, pieces))
        else:
            expanded.append((mid, pieces_of(parts[0])))
            expanded.extend((own_line(p, mid, part), pieces_of(part))
                            for part in parts[1:])
    p.notes = expanded
    editors = p.editors or "the OCT"
    oct_name = args.short or surname_short(editors) or "OCT"
    tlg_name = args.tlg_editor
    oct_lines = [(key_of(v), t) for v, t in p.lines]
    # ONE EDITION, THE PAGE'S AND THE TLG'S: OSEO's Laws is Burnet's OCT of
    # 1907, which is the TLG's.  Then a note has nothing to be read against
    # -- `ἀναπαύσωμεν W Burnet: ... Burnet' -- and where the texts differ, one
    # of the two copies is wrong.  The notes are left as printed, and the
    # differences are written as the copies': `X TLG: Y OSEO'.
    same = args.same_edition == "yes" or (
        args.same_edition == "auto" and tlg_name not in (None, "", "TLG")
        and re.search(r"\b%s\b" % re.escape(tlg_name), editors, re.I)
        is not None)
    dep_tlg, dep_oct = ("TLG", "OSEO") if same else (tlg_name, oct_name)
    stephanus_pages = [k[0] for k, _ in oct_lines
                       if k and len(k) == 3 and isinstance(k[0], int)]
    # THE READER'S ANSWERS ABOUT TYPOS, made before anything is aligned.
    corrections = []
    if args.corrections and os.path.exists(args.corrections):
        with open(args.corrections, encoding="utf-8") as f:
            corrections = json.load(f) or []
    # NOTES THE READER CORRECTED, OSEO's copy of the apparatus having a typo:
    # `ὧς codd. Γ Al.: ὡς ci. Christ' at 1048a23 is `ὧν codd. ...'.  Read as
    # corrected from here on, by everything; the answer is keyed by the note
    # as OSEO prints it.
    note_edits = {(c["cite"], c["note"]): c["edit"] for c in corrections
                  if c.get("note") and c.get("edit")}
    edited = 0
    if note_edits:
        for k, (mid, pieces) in enumerate(p.notes):
            v = p.milestones.get(mid) or ""
            if not is_line(v):
                continue
            t = re.sub(r"\s+", " ",
                       clean("".join(x for x, _ in pieces)).strip())
            new = note_edits.get((cite(key_of(v)), t))
            if new:
                p.notes[k] = (mid, pieces_of(new))
                edited += 1
    # THE OCT'S BROKEN WORDS JOINED before the corrections, which name the
    # word whole, on the line where it begins.
    unapplied = []
    oct_lines, renumbered = renumber_repeats(oct_lines)
    oct_lines = apply_corrections(join_hyphens(oct_lines), corrections,
                                  unapplied)
    aligned = None
    levels_cut = 0
    blocks = []
    odd_keys = []
    if args.tlg:
        oct_levels = max((len(k) for k, _ in oct_lines), default=None)
        tlg, levels_cut = trim_levels(read_tlg(args.tlg), oct_levels)
        tlg = join_hyphens(tlg)
        # LINES OF THE TLG CITED IN ANOTHER SHAPE than the page's own --
        # numbers and letters in other places -- which no OCT line can meet.
        # The Metaphysics from the browser stopped every page on such keys,
        # unseen while the converter's errors were thrown away: said now,
        # with a few, so that what they are can be seen.
        shape = tuple(type(x) for x in oct_lines[0][0]) if oct_lines else None
        def lines_shape(k):
            # A LINE UNDER THE TITLE, `t3', is a line: its number's shape
            return tuple(int if isinstance(x, str) and
                         re.fullmatch(r"t\d+", x) else type(x) for x in k)
        odd_keys = [(k, t) for k, t in tlg
                    if shape and t.strip() and lines_shape(k) != shape]
        # THE PAGE'S STRETCH OF THE TLG TEXT, a Stephanus page either side:
        # OSEO gives the Laws a page a book, and the TLG text is the twelve
        # books.  Aligned against all of it, a book's words found their
        # like in the other eleven.
        stephanus = [k[0] for k, _ in oct_lines
                     if len(k) == 3 and isinstance(k[0], int)]
        if stephanus:
            lo, hi = min(stephanus) - 1, max(stephanus) + 1
            narrowed = [(k, t) for k, t in tlg
                        if not (len(k) == 3 and isinstance(k[0], int))
                        or lo <= k[0] <= hi]
            if narrowed:
                tlg = narrowed
        # A BOOK OF A WORK CITED BY LEVELS, Thucydides', against that book of
        # the TLG and not all eight: by the first level exactly, the books
        # not running into each other as Stephanus pages do.
        books = {k[0] for k, _ in oct_lines
                 if len(k) > 3 and all(isinstance(x, int) for x in k)}
        if books:
            narrowed = [(k, t) for k, t in tlg if k and k[0] in books]
            if narrowed:
                tlg = narrowed
        if not any(words(t) for _, t in tlg[:50]):
            sys.exit("the TLG text has no Greek in it -- beta code?")
        # THE MANUSCRIPTS' ORDER FOR ALIGNING, where the OCT has moved
        # lines: aligned in its printed order, Robinson's d4-6 after b6 read
        # as an addition there and an omission at d4, and their notes went
        # to b6, where Burnet does not print the words.
        blocks = transposed_blocks(oct_lines)
        # THE TLG'S OWN ORDER: Ross transposes Metaphysics 1029b3-12 to
        # before b1, and the TLG prints his text so.  Sorted back into the
        # manuscripts' order, OSEO's copy differed from the TLG's where
        # they print the same.  Where the TLG has the run straight after the
        # same line, it is not a transposition to state against it.
        tlg_pos = {}
        for n, (k, _) in enumerate(tlg):
            tlg_pos.setdefault(k, n)
        blocks = [(keys, after) for keys, after in blocks
                  if not (keys and after in tlg_pos and keys[0] in tlg_pos
                          and tlg_pos[keys[0]] == tlg_pos[after] + 1)]
        aligned = Aligned(sorted(oct_lines, key=lambda kv: kv[0])
                          if blocks else oct_lines, tlg)

    # WHERE EACH TLG LINE'S WORDS BEGIN AND END in the aligned text, for
    # `tlg_position'
    tlg_lines = {}
    if aligned:
        aligned.own_line = bool(same)
        for x, (_, _, k) in enumerate(aligned.b):
            tlg_lines.setdefault(k, [x, x])[1] = x
    forms_main = load_forms(args.forms) if same and args.forms and \
        os.path.exists(args.forms) else None
    left_out, ask = strays(p.notes, p.milestones, oct_lines, p.sigla)
    # THE READER'S ANSWERS ABOUT STRAYS: {cite, note, exclude}.
    excluded = {(c["cite"], c["note"]) for c in corrections
                if c.get("note") and c.get("exclude")}
    # NOTES THE READER MOVED to another line, OSEO having filed them under
    # the wrong one: {(CITE, NOTE): KEY}.  A move to a line the page has not
    # got is not made, and is counted.
    oct_known = {k for k, _ in oct_lines}
    moves_given, move_failed = {}, 0
    for c in corrections:
        if c.get("note") and c.get("move"):
            k = key_of_cite(c["move"])
            if k in oct_known:
                moves_given[(c["cite"], c["note"])] = k
            elif key_of_cite(c["cite"]) in oct_known:
                # ONLY THIS PAGE'S: another book's move is not this one's
                move_failed += 1
    answered_strays = {(c["cite"], c["note"]) for c in corrections
                       if c.get("note")}
    # A CORRECTED NOTE IS ANSWERED as corrected too: its text is the edit now
    answered_strays |= {(c["cite"], c["edit"]) for c in corrections
                        if c.get("note") and c.get("edit")}

    def note_text(k):
        t = re.sub(r"\s+", " ", clean("".join(x for x, _ in p.notes[k][1]))
                   .strip())
        return t

    if args.list_typos:
        if not aligned:
            sys.exit("--list-typos wants --tlg")
        forms = load_forms(args.forms) if args.forms and \
            os.path.exists(args.forms) else None
        lemmata = {}
        for mid, pieces in p.notes:
            key = key_of(p.milestones[mid])
            lemmata.setdefault(key, []).extend(lemma_words(pieces))
        answered = {(c["cite"], c["printed"]) for c in corrections
                    if c.get("printed")}
        out = [c for c in typo_candidates(aligned, forms, lemmata,
                                          confusions(corrections))
               if (c["cite"], c["printed"]) not in answered]
        # A COLUMN'S NOTES FILED UNDER ANOTHER, asked about once, as a batch;
        # its notes not asked about again one by one
        in_batch = set()
        # THE READER'S MOVES ALREADY MADE, column to column, which count for
        # a batch
        moved_cols = {}
        for c_ in corrections:
            if c_.get("note") and c_.get("move"):
                a_, b_ = key_of_cite(c_["cite"]), key_of_cite(c_["move"])
                if a_ and b_ and len(a_) == 3 and len(b_) == 3 and \
                        a_[0] == b_[0] and a_[1] != b_[1]:
                    k_ = (a_[0], a_[1], b_[1])
                    moved_cols[k_] = moved_cols.get(k_, 0) + 1
        for batch in column_shifts(
                [(cite(key_of(p.milestones[mid])), note_text(k),
                  key_of(p.milestones[mid]))
                 for k, (mid, _) in enumerate(p.notes)
                 if is_line(p.milestones.get(mid) or "")
                 and (cite(key_of(p.milestones[mid])), note_text(k))
                 not in answered_strays],
                dict(oct_lines), moved_cols):
            out.append(dict(batch, kind="column"))
            in_batch.update((m["cite"], m["note"]) for m in batch["notes"])
        for k in ask:
            c = cite(key_of(p.milestones[p.notes[k][0]]))
            if (c, note_text(k)) not in answered_strays and \
                    (c, note_text(k)) not in in_batch and \
                    not lost_lemma(REF.sub("", note_text(k), count=1)):
                q = {"kind": "stray", "cite": c, "note": note_text(k)}
                # PERHAPS ANOTHER COLUMN'S, where its words are on the line
                # of that number there: offered as where to move it
                other = elsewhere(key_of(p.milestones[p.notes[k][0]]),
                                  note_text(k), dict(oct_lines))
                if other:
                    q["elsewhere"] = cite(other)
                out.append(q)
        # A LOST LEMMA is asked for, not about: the reader types the word.
        for k in range(len(p.notes)):
            c = cite(key_of(p.milestones[p.notes[k][0]]))
            if lost_lemma(REF.sub("", note_text(k), count=1)) and \
                    (c, note_text(k)) not in answered_strays:
                out.append({"kind": "lemma", "cite": c, "note": note_text(k)})
        json.dump(out, sys.stdout, ensure_ascii=False)
        sys.stdout.write("\n")
        return 0

    texts = []
    for mid, pieces in p.notes:
        text = re.sub(r"\s+", " ", clean("".join(t for t, _ in pieces)).strip())
        if REF.match(text):
            text = REF.sub("", text, count=1)
        else:
            # A LINE NUMBER ALONE, Jaeger's way: `35 τοῦ delevi', the page
            # and column given only where they change.  Taken for the
            # reference where it is the note's own line.
            m = re.match(r"\s*(\d{1,3})\s+", text)
            line_ = key_of(p.milestones[mid])[-1] \
                if is_line(p.milestones.get(mid) or "") else None
            if m and line_ is not None and int(m.group(1)) == line_:
                text = text[m.end():]
        texts.append(text)
    conv = conventions(texts)

    entries, covered = [], set()
    # THE TLG WORDS a rewritten note has taken in, as indices: a departure
    # among them is the note's to state.  `ἄλλο ὅ βTW Burnet: ἄλλο Heindorf'
    # took in Burnet's ὃ at the lemma's edge, and `post ἄλλο add. ὃ Burnet'
    # said it again -- the OCT's side had no word to mark, and a lone short
    # word is not matched by the note's words.
    tlg_covered = set()
    found = moved = rewritten = 0
    left_out_record = []
    # EACH NOTE'S GREEK, normalised, by the TLG line it is filed on: a
    # departure a note already prints is not shown twice.
    note_words_at = {}
    note_raw_at = {}
    # THE READER'S LEMMATA for notes the page lost them from: {cite, note,
    # lemma}.  An empty lemma is an answer too -- leave the note as it is.
    lemmata_given = {(c["cite"], c["note"]): c["lemma"] for c in corrections
                     if c.get("note") and c.get("lemma")}
    # WHERE THE LAST NOTE ON EACH OCT LINE WAS FOUND, an OCT word index: the
    # next note on the line is looked for there or after.
    floor_at = {}
    # AND HOW MANY WORDS THE LEMMA HAD THAT SET IT, None for a range: a note
    # with the same lemma after it is about the word's next occurrence
    floor_n_at = {}
    by_sign = by_next = 0
    # WHERE EACH NOTE OF A LINE WAS FOUND, in the page's order: Ross's notes
    # on a line are in its order, so a note found after the next one's word
    # means one of the two is on the wrong word -- reported, not mended
    line_order = {}
    by_order = 0
    moves = 0
    for number, ((mid, pieces), note) in enumerate(zip(p.notes, texts)):
        oct_key = key_of(p.milestones[mid])
        given = lemmata_given.get((cite(oct_key), note_text(number)))
        if given:
            # THE NOTE WITH ITS LEMMA, and pieces that mark its sigla, so the
            # lemma is read up to them as it is from the page.
            sigla_pieces = [(t, ab) for t, ab in pieces if ab]
            note = given.strip() + " " + note
            pieces = [(given.strip() + " ", False)] + [
                (t, ab) for t, ab in pieces
                if not (not ab and REF.match(clean(t)))]
            if not any(ab for _, ab in pieces):
                pieces += sigla_pieces
        # ANOTHER WORK'S NOTE, by the rule or by the reader's answer: kept in
        # the store's record of what was left out, and nowhere else.
        if number in left_out or (cite(oct_key), note_text(number)) in excluded:
            left_out_record.append({
                "cite": cite(oct_key), "note": note,
                "why": "repeated" if number in left_out else "reader"})
            continue
        # MOVED BY THE READER to the line it belongs to, OSEO having filed it
        # under another: placed, and kept, as that line's
        # THE NOTE AS THE ANSWERS KNOW IT, before any move: what the bar
        # moves it by, and the answers buffer lists it as
        answer_key = [cite(oct_key), note_text(number)]
        moved_to = moves_given.get((cite(oct_key), note_text(number)))
        if moved_to:
            oct_key = moved_to
            moves += 1
        # THE SIGLA WITHOUT THEIR PUNCTUATION: an entry made by splitting
        # marks `W:' as a siglum, and its meaning is filed under `W'.
        used = sorted({part
                       for t, ab in pieces
                       if ab and clean(t).strip().strip(".,;:()")
                       for part in split_sigla(clean(t).strip().strip(".,;:()"),
                                               p.sigla)})
        first, end, _model = lemma(pieces)
        occurrence = lemma_occurrence(pieces)
        ranged = bool(end) or lemma_is_range(pieces)
        key, to_key, ok, smart = oct_key, None, False, None
        # WHERE ON THE TLG'S LINES THE LEMMA WAS FOUND, for a tool setting
        # the TLG's text with this apparatus: the OCT word it begins at, the
        # one a range ends at, the TLG words a bare reading stands for
        place_i, end_i, vspan, ell_end = None, None, None, None
        # A BARE READING IS NOT A LEMMA: `ποιεῖν recc.' is what recc. read
        # for the text's ποιεῖ, and looked for as a lemma it was found where
        # the text does read ποιεῖν, a line on.  Filed by its own line, it is
        # read below, against the words it stands for.
        bare = variant_only(note, p.sigla) is not None
        if aligned:
            start = floor_at.get(oct_key)
            if first and not bare and occurrence == 1:
                # THE BRACKETS FIRST: `ἢ addidi' is the line's ⟨ἢ⟩, `ἢ
                # seclusi' its [ἢ], wherever the note before was
                sign = editorial_sign(note)
                at = aligned.bracketed_at(oct_key, first, sign) \
                    if sign else None
                if at is not None:
                    start = at
                    by_sign += 1
                # THEN THE ORDER: a note with the lemma of the note before
                # it on the line is about the word's next occurrence, if it
                # has one -- Ross's `ἢ om. Ab Asc.' and then `ἢ om. Ab Γ
                # Asc.' at 1019a20 are the first ἢ and the second.  With no
                # next occurrence, both are about the one word.
                elif start is not None and not ranged \
                        and floor_n_at.get(oct_key) == len(first) \
                        and aligned.starts_at(start, first):
                    nxt = aligned.next_same(oct_key, start, len(first))
                    if nxt is not None:
                        start = nxt
                        by_next += 1
            placed, ok, i = aligned.place(oct_key, [] if bare else first,
                                          occurrence=occurrence,
                                          floor=start)
            if ok and not getattr(aligned, "partial", False):
                place_i = i
            if placed is not None:
                key = placed
            if ok:
                found += 1
                by_order += aligned.by_order
                # THE LINE'S PLACE MOVES ON, never back: a lemma found
                # before the floor, by the fallback, leaves it where it was
                if not getattr(aligned, "partial", False) and i is not None \
                        and i >= floor_at.get(oct_key, -1):
                    floor_at[oct_key] = i
                    # NOT A RANGE'S: `μήτε … μήτε]' at 991b25 begins at the
                    # first μήτε, and `μήτε] μηδὲ Ab' after it is that μήτε
                    # too, not the next
                    floor_n_at[oct_key] = None if ranged else len(first)
            if end:
                ep, es, el, ew = end
                ekey = (int(ep) if ep else oct_key[0], es or oct_key[1], el)
                tk, end_ok, end_at = aligned.place(ekey, [norm(ew)])
                if end_ok:
                    end_i = end_at
                if tk and tk != key:
                    to_key = tk
            # THE TLG'S READING UNDER THE LEMMA, for a lemma found and not a
            # range: a range is a testimonium or a transposition, not a
            # reading, and is left as printed.
            if ok and not end and not same and \
                    not getattr(aligned, "partial", False):
                oct_text = [aligned.a[x][1] for x in range(i, i + len(first))]
                spans = aligned.tlg_spans(i, i + len(first))
                # THE SPAN THE NOTE RECOGNISES.  An edge insertion taken in
                # FIRST, where it gives a reading the note records: `καὶ
                # αὐτῷ' against the lemma `αὐτῷ' agrees with the OCT on the
                # bare span, and the added word would go unexplained.  Then
                # the bare span.
                variants = [reading(x)[0] for x in SEGMENT.split(
                    re.split(r"\]", note, maxsplit=1)[-1])[1 if "]" not in
                                                           note else 0:]]
                variants = [v for v in variants if v]
                chosen = spans[0] if spans else None
                for sp in spans[1:]:
                    if [n for _, n, _ in aligned.b[sp[0]:sp[1]]] in variants:
                        chosen = sp
                        break
                if chosen:
                    j1, j2 = chosen
                    tlg_words = [(w, n) for w, n, _ in aligned.b[j1:j2]]
                    oct_acc = [accented(aligned.a[x][0])
                               for x in range(i, i + len(first))]
                    smart = against(note, tlg_words, tlg_name, oct_name,
                                    oct_text, oct_acc, args.others)
                    if smart is not None:
                        rewritten += 1
                        covered.update(range(i, i + len(first)))
                        tlg_covered.update(range(j1, j2))
        elif end:
            ep, es, el, ew = end
            to_key = (int(ep) if ep else oct_key[0], es or oct_key[1], el)
        # A RANGE WITH AN ELLIPSIS, Ross's `ὅση … 11 νοητὴ EJΓ' at 1036a10:
        # to the line after the `…', on the note's page and column unless it
        # names them, `περὶ — 1037a 5 νοητή'.  Only a dash was read, and
        # these notes covered their first line only.
        if to_key is None and len(oct_key) == 3 and \
                isinstance(oct_key[2], int):
            # THE READER'S LEMMA where there is one: `παρὰ τῶν … παρὰ τῶν]'
            # is in the answer, not on the page, and was read as its first
            # word alone
            head_ = re.split(r"\]|:(?![^()]*\))",
                             note if given else note_text(number),
                             maxsplit=1)[0]
            # THE LEMMA ONLY, up to its first Latin word or siglum: in `ἐὰν
            # … ᾖ ante διὸ … 4 ἡμιόνου transposui' the second range is
            # where Ross moves it, not the note's reach
            kept = []
            head_ = re.sub(r"^\s*(?:\d{3,4}\s*[a-e]?\s+)?(?:[a-e]\s*)?"
                           r"\d+\.?\s+", "", head_)
            # AN ORDINAL INSIDE THE RANGE is the lemma's, `ἓν pr. … ὄν'
            # (998b22), `τὸ alt.… ἢ' (1048b19); and A COLUMN before the end's
            # line, `ἔσται … b 1 εἰκών' (991a27): neither ends the lemma
            toks_ = re.sub(r"(?<=\.)(?=[…—])", " ", head_).split()
            for t_i, tok in enumerate(toks_):
                if ORDINAL_WORD.fullmatch(tok) or (
                        re.fullmatch(r"[a-e]", tok) and t_i + 1 < len(toks_)
                        and re.fullmatch(r"\d+", toks_[t_i + 1])):
                    kept.append(tok)
                    continue
                if (re.search(r"[A-Za-z]", tok) and not
                        re.search("[%s]" % GREEK, tok)) or is_sigla(tok):
                    break
                kept.append(tok)
            head_ = " ".join(kept)
            m = re.search(r"[…—]\s*(?:(\d{3,4})\s*)?(?:([a-e])\s*)?(\d+)\s+"
                          r"([^\d\s]\S*)", head_)
            if m:
                end_ = (int(m.group(1)) if m.group(1) else oct_key[0],
                        m.group(2) or oct_key[1], int(m.group(3)))
                if end_ > tuple(oct_key):
                    to_key = end_
                    ell_end = (end_, m.group(4))
            else:
                # ON THE SAME LINE: `ἐὰν … ᾖ', `τὸ … διελεῖν'; and ALL ITS
                # WORDS after the `…', so that `τῷ … ἔτι καὶ τῷ' ends at its
                # last τῷ and not at ἔτι
                m = re.search(r"[…—]\s*([^\d\s].*)$", head_)
                if m and re.search("[%s]" % GREEK, m.group(1)):
                    ell_end = (None, " ".join(
                        w for w in m.group(1).split()
                        if re.search("[%s]" % GREEK, w)))
        # BIS AND TER: `παρʼ ὧν bis Ab' at 987a9, where the line has παρὰ
        # τῶν twice, is about both, and its lemma runs from the first to the
        # second.  Where the line has the word once, `ὡρισμένον bis E' is a
        # witness writing it twice, and nothing is extended.
        if to_key is None and ell_end is None and first and \
                re.search(r"(?<!\w)(?:bis|ter)(?!\w)", note):
            ell_end = (None, " ".join(first),
                       3 if re.search(r"(?<!\w)ter(?!\w)", note) else 2)
        # A NOTE THAT GIVES ITS LINES FIRST, `29, 30 verba uncinis inclusa
        # EΓ Asc.: om. Ab' at 986a29: the two lines it covers, the first its
        # own -- on its page and column, a bare number changing neither
        if to_key is None and len(oct_key) == 3 and \
                isinstance(oct_key[2], int):
            # Ross's `29, 30'; Burnet's `e 10, 11', a page and section first
            m = re.match(r"^\s*(?:\d{3,4}\s*)?(?:[a-e]\s+)?(\d+)\s*[,–-]"
                         r"\s*(\d+)\b", note_text(number))
            if m and int(m.group(1)) == oct_key[2] and \
                    int(m.group(2)) > oct_key[2]:
                to_key = (oct_key[0], oct_key[1], int(m.group(2)))
        # A VARIANT-ONLY NOTE, its lemma not found because it gives none:
        # what the TLG prints there, a `]', and the note as printed -- the
        # user's form.  Filed at the line where that stretch begins, and no
        # longer shown as unplaced.
        # ALSO WHERE ONLY ITS FIRST WORD WAS FOUND, which is what a variant-
        # only note looks like: `τινὰ ἐν αὐτῇ W' meets the text's τινα.
        if aligned and (not ok or getattr(aligned, "partial", False)) and \
                not end and key is not None:
            reading_words = variant_only(note, p.sigla)
            if reading_words:
                span = aligned.find_variant(
                    key, [norm(w) for w in reading_words],
                    printed=[accented(w) for w in reading_words])
                if span:
                    j1, j2 = span
                    vspan = (j1, j2)
                    printed = " ".join(w for w, _, _ in aligned.b[j1:j2])
                    smart = "%s] %s" % (printed, note)
                    tlg_covered.update(range(j1, j2))
                    key, ok = aligned.b[j1][2], True
                    rewritten += 1
        # A WITNESS'S READING BEFORE THE COLON, neither side the text's:
        # `εἴ τι Ab1: ἥτις E' at 983a7 is about the line's εἴ τις, `τὰ μὲν
        # οὖν Ab: μὲν οὖν τὰ recc.' about its οὖν τὰ μὲν.  Its lemma not
        # found, the first reading is matched against the line as a bare
        # reading is, and the note written against the words it stands for.
        # ALSO WHERE ONLY ITS FIRST WORD WAS FOUND, as for a bare reading:
        # εἴ is on 983a7, τι is not.
        if aligned and (not ok or getattr(aligned, "partial", False)) and \
                place_i is None and not end and key is not None and \
                vspan is None and first and ":" in note and \
                "]" not in note and not bare:
            span = aligned.find_variant(
                key, [norm(w) for w in first],
                printed=[accented(w) for w in first])
            if span:
                j1, j2 = span
                vspan = (j1, j2)
                printed = " ".join(w for w, _, _ in aligned.b[j1:j2])
                smart = "%s] %s" % (printed, note)
                tlg_covered.update(range(j1, j2))
                key, ok = aligned.b[j1][2], True
                rewritten += 1
        note_words_at.setdefault(key, []).append(
            [n for _, n in words(unglue(note))])
        note_raw_at.setdefault(key, []).append(note)
        three = len(key) == 3 and isinstance(key[1], str)
        printed_first = next((o for o, n_ in words(unglue(note))
                              if first and n_ == first[0]), None)
        tlg_at = tlg_position(aligned, tlg_lines, place_i, len(first),
                              end_i, vspan, ell_end,
                              printed_first) if aligned else {}
        start_j = tlg_at.pop("_start", None)
        if start_j is not None and tlg_at:
            # BY THE NOTE'S OWN LINE, whatever word of the TLG it lands on
            line_order.setdefault(cite(oct_key), []).append(start_j)
        entries.append({
            "cite": cite(key),
            "page": str(key[0]) if three else None,
            "section": key[1] if three else None,
            "line": key[2] if three else None,
            "to": cite(to_key) if to_key else None,
            "note": note,
            # `:against' IS WHAT THE BAR READS, the note as it reads against
            # the TLG; nil where the TLG agrees or the note is not a reading.
            "against": smart,
            "oct": cite(oct_key),
            "key": answer_key,
            # WHERE THE TLG PRINTS THE LEMMA: its line, its words as printed
            # there and which occurrence of them on the line; a range or a
            # lemma broken over a line has its end the same way.  Counted
            # as `find_lemma' counts, word sequence by word sequence.
            "tlg-cite": tlg_at.get("cite"),
            "tlg-words": tlg_at.get("words"),
            "tlg-occurrence": tlg_at.get("occurrence"),
            "tlg-end-cite": tlg_at.get("end-cite"),
            "tlg-end-words": tlg_at.get("end-words"),
            "tlg-end-occurrence": tlg_at.get("end-occurrence"),
            "tlg-lemma": tlg_at.get("lemma"),
            # t found; `missing' looked for and not found, which the bar
            # shows faintly with a `?'; nil where there was no Greek lemma
            # to look for, or no TLG to look in.
            "lemma-found": (True if ok else (Sym("missing") if first else None))
                           if aligned else None,
            "sigla": used,
        })

    departures = []
    if aligned:
        # NOT BEYOND THE PAGE: the TLG text is the page's stretch with a page
        # either side, and a book of the Metaphysics starts and ends
        # mid-page -- Δ's had the end of Γ and the start of Ε in it, which
        # read as two additions of whole chapters.  At either edge of the
        # alignment, the TLG words on lines before the page's first line or
        # after its last are another page's, and are dropped; what is left
        # is a difference like any other.
        equal_ops = [n for n, op in enumerate(aligned.ops) if op[0] == "equal"]
        first_eq, last_eq = ((equal_ops[0], equal_ops[-1]) if equal_ops
                             else (None, None))
        span_keys = [k for k, _ in oct_lines if len(k) == 3]
        span_lo = min(span_keys) if span_keys else None
        span_hi = max(span_keys) if span_keys else None

        def on_page(j):
            k = aligned.b[j][2]
            try:
                return len(k) == 3 and span_lo <= k <= span_hi
            except TypeError:
                return True
        edged = []
        for n, (tag, i1, i2, j1, j2) in enumerate(aligned.ops):
            if span_lo is not None and first_eq is not None and \
                    tag != "equal" and (n < first_eq or n > last_eq):
                if n < first_eq:
                    while j1 < j2 and not on_page(j1):
                        j1 += 1
                else:
                    while j2 > j1 and not on_page(j2 - 1):
                        j2 -= 1
                if i1 == i2 and j1 == j2:
                    continue
                tag = ("insert" if i1 == i2 else
                       "delete" if j1 == j2 else "replace")
            edged.append((tag, i1, i2, j1, j2))
        for tag, i1, i2, j1, j2 in edged:
            # ONE WORD IN PIECES: OSEO's Metaphysics has `δόγ μα' where a
            # word broke over two lines and lost its hyphen.  The pieces
            # run together are the TLG's word: no difference.
            if tag == "replace" and i2 - i1 > j2 - j1 and \
                    "".join(x[1] for x in aligned.a[i1:i2]) == \
                    "".join(x[1] for x in aligned.b[j1:j2]):
                continue
            if tag == "equal":
                # ONE EDITOR REJECTS WHAT THE OTHER PRINTS: the same word,
                # bracketed in one text and not in the other.  Written as
                # this apparatus writes a deletion -- `γε secl. Burnet' --
                # unless a note on the line already says so, `secl.' or
                # `del.' and the word in it.
                k = 0
                while k < i2 - i1:
                    if aligned.a_br[i1 + k] == aligned.b_br[j1 + k]:
                        k += 1
                        continue
                    start, burnet = k, aligned.b_br[j1 + k]
                    while k < i2 - i1 and aligned.b_br[j1 + k] == burnet and \
                            aligned.a_br[i1 + k] != burnet:
                        k += 1
                    ws = [aligned.a[i1 + x] for x in range(start, k)]
                    at = aligned.b[j1 + start][2]
                    to = aligned.b[j1 + k - 1][2]
                    said = False
                    if at in aligned.b_by_line:
                        at_ = aligned.b_order.index(at)
                        for nk in aligned.b_order[max(0, at_ - 1):at_ + 2]:
                            for raw_note in note_raw_at.get(nk, []):
                                if re.search(r"\b(secl|del)\.", raw_note) and \
                                        all(n in [m for _, m in words(raw_note)]
                                            for _, n, _ in ws):
                                    said = True
                    departures.append({
                        "cite": cite(at), "to": cite(to) if to != at else None,
                        "oct": None, "tlg": None, "oct-cite": None,
                        "against": "%s secl. %s" % (
                            " ".join(w for w, _, _ in ws),
                            dep_tlg if burnet else dep_oct),
                        "covered": said})
                continue
            # A BRACKETED WORD IS NO READING: one editor printing and
            # rejecting a word the other does not print at all is no
            # difference between them.  Only the words neither rejects are
            # compared.
            oi = [x for x in range(i1, i2) if not aligned.a_br[x]]
            tj = [x for x in range(j1, j2) if not aligned.b_br[x]]
            if not oi and not tj:
                continue
            # SHOWN BY A NOTE ALREADY, where a rewritten note's lemma covers
            # it: the note says what the TLG prints there.  KEPT AND MARKED:
            # the store records every difference, and the bar decides what to
            # show -- it leaves covered ones out.
            is_covered = (i2 > i1 and all(k in covered for k in range(i1, i2))) \
                or (i2 == i1 and i1 in covered and i1 - 1 in covered) \
                or (j2 > j1 and all(k in tlg_covered for k in range(j1, j2)))
            # OR A NOTE AT THAT PLACE PRINTS ITS WORDS, in order: `ante ἀλλά
            # praebent καὶ θαυμαστόν γε οὐδέν βTW: del. Robinson' already says
            # what Burnet prints at 283b6, and the departure repeated it.  A
            # note on the line or one either side; and a lone word only of
            # four letters or more, `καὶ' and `δέ' being in notes everywhere.
            if not is_covered:
                if j2 > j1:
                    dep = [x[1] for x in aligned.b[j1:j2]]
                    dkey = aligned.b[j1][2]
                else:
                    dep = [x[1] for x in aligned.a[i1:i2]]
                    dkey = aligned.b[max(j1 - 1, 0)][2] if aligned.b else None
                if dkey in aligned.b_by_line and (
                        len(dep) >= 2 or (dep and len(dep[0]) >= 4)):
                    at_ = aligned.b_order.index(dkey)
                    near_keys = aligned.b_order[max(0, at_ - 1):at_ + 2]
                    for nk in near_keys:
                        for nw in note_words_at.get(nk, []):
                            if any(nw[x:x + len(dep)] == dep
                                   for x in range(len(nw) - len(dep) + 1)):
                                is_covered = True
            if j2 > j1:
                at, to = aligned.b[j1][2], aligned.b[j2 - 1][2]
            elif aligned.b:
                at = to = aligned.b[max(j1 - 1, 0)][2]
            else:
                continue
            o = " ".join(aligned.a[x][0] for x in oi)
            t = " ".join(aligned.b[x][0] for x in tj)
            # THE NEIGHBOURS ON THE LINE ITSELF, with their occurrence there
            # where they appear twice: `post τῆς add. τε' names a place.
            line = aligned.a[i1][2] if i1 < len(aligned.a) else None
            if i2 == i1 and i1 > 0:
                line = aligned.a[i1 - 1][2]
            before = aligned.word_on_line(i1 - 1, line) if i1 > 0 else None
            after = aligned.word_on_line(i2, line) \
                if i2 < len(aligned.a) else None
            departures.append({
                "cite": cite(at),
                "to": cite(to) if to != at else None,
                "oct": o or None,
                "tlg": t or None,
                "oct-cite": cite(aligned.a[i1][2]) if i2 > i1 else None,
                "against": departure_note(o, t, before, after, conv,
                                          dep_tlg, dep_oct),
                "covered": is_covered,
                # WHICH COPY IS LIKELY WRONG, where the edition is one: the
                # word Diogenes' forms do not know, the other's being known.
                "suspect": suspect_copy(o, t, forms_main) if same else None,
            })

    # A TRANSPOSITION, stated once and as one: at Burnet's place, what he
    # prints there and where the OCT moves it; at the OCT's place, a pointer.
    # The OCT's own note on it -- `d 4-6 hic reposuit Robinson' -- becomes
    # the first, read against the TLG, and gives the name of who moved it.
    if aligned:
        for keys, after in blocks:
            first = [i for i, w in enumerate(aligned.a) if w[2] == keys[0]]
            last = [i for i, w in enumerate(aligned.a) if w[2] == keys[-1]]
            prev = [i for i, w in enumerate(aligned.a) if w[2] == after]
            if not (first and last and prev):
                continue
            j_first = aligned.to_b[first[0]]
            j_last = aligned.to_b[last[-1]]
            j_prev = aligned.to_b[prev[-1]]
            if None in (j_first, j_last, j_prev):
                continue
            at, to = aligned.b[j_first][2], aligned.b[j_last][2]
            where = aligned.b[j_prev][2]
            span_words = [aligned.a[i][0] for i in range(first[0], last[-1] + 1)]
            shown = (" ".join(span_words[:2]) + " … " + span_words[-1]
                     if len(span_words) > 3 else " ".join(span_words))
            span_ref = ref(at, at[0]) + (
                "–%d" % to[2] if to[:2] == at[:2] else "–" + ref(to, at[0]))
            own = None
            for e in entries:
                if e["oct"] in [cite(k) for k in keys] and re.search(
                        r"\b(reposuit|transp\w*)\b", e["note"]):
                    own = e
                    break
            who = ""
            if own:
                m = re.search(r"\b(?:reposuit|transp\w*)\s+([A-Z][\w’'-]+)",
                              own["note"])
                if m:
                    who = m.group(1) + ", "
            main = "%s %s hic %s: post %s %s transp. %s%s" % (
                span_ref, shown, tlg_name, ref(where, at[0]),
                aligned.b[j_prev][0], who, oct_name)
            pointer = "%s %s hic transp. %s%s" % (
                ref(at, where[0]) + ("–%d" % to[2] if to[:2] == at[:2]
                                     else "–" + ref(to, where[0])),
                shown, who, oct_name)
            if own:
                own["against"] = main
            else:
                departures.append({"cite": cite(at), "to": cite(to),
                                   "oct": None, "tlg": None, "oct-cite": None,
                                   "against": main, "covered": False})
            departures.append({"cite": cite(where), "to": None, "oct": None,
                               "tlg": None, "oct-cite": None,
                               "against": pointer, "covered": False})

    edition = editors + (", Oxford Classical Texts, %s" % p.published
                         if p.published else ", Oxford Classical Texts")
    # FROM THE PAGE'S EDITORS AND YEAR, never `--short': a short name is
    # what a header calls an apparatus, and the import offers the old
    # store's -- which for a second edition is the first edition's.
    edition_label = " ".join(
        x for x in (surnames(p.editors),
                    (p.published or "").split(";")[0].strip()) if x) or None
    chapters, chapters_said = chapters_of(p, aligned or None)
    store = {
        "corpus": args.corpus, "author": args.author, "work": args.work,
        "edition": edition, "apparatus": edition,
        # NIL UNLESS GIVEN: the bar derives one from `:apparatus' as it does
        # for a paste, and a name frozen here would outlive a better one.
        "short": args.short,
        "tlg-editor": tlg_name if aligned else None,
        "grammar": Sym("oseo"),
        "aligned": bool(aligned),
        "conventions": [Cons(Sym(k), v) for k, v in conv.items()],
        "imported": datetime.date.today().isoformat(),
        "sigla": [Cons(k, v) for k, v in sorted(p.sigla.items())],
        "books": [{"book": None, "entries": entries}],
        # ONE EDITION, the page's and the TLG's: the departures are where
        # the two copies differ.
        "same-edition": bool(same),
        # THE OCT'S CHAPTERS, which the TLG's text has not, by their first
        # line: [(:cite "982a.4" :chapter 2) ...]
        "chapters": chapters or None,
        # THE STEPHANUS PAGES THIS PAGE COVERS, for an import that files
        # one OSEO page of a work among the others: it replaces what the
        # store has on these pages and keeps the rest.
        "pages": [min(stephanus_pages), max(stephanus_pages)]
                 if stephanus_pages else None,
        # THE FIRST AND LAST LINE, which is what the import replaces between:
        # Metaphysics Δ begins at 1012b34, on Γ's last page, and the
        # Eudemian Ethics' chapters share their Bekker pages.  On the lines
        # the notes are filed on, the TLG's where there is one.
        "span": span_of(oct_lines, aligned),
        "departures": departures or None,
        # WHAT WAS LEFT OUT, and why: `repeated' for a set of notes under a
        # repeated reference sharing no word with the line, `reader' for a
        # note the reader said was not this work's.
        "left-out": left_out_record or None,
        # WHICH EDITION, shortly: `Ross 1924'.  What the import names a
        # second edition's store by, beside the first, and what the bar
        # calls its tabs.
        "edition-label": edition_label,
        # THE OTHER KINDS OF NOTE, a layer a kind and author: a tab each
        "layers": layers_of(p, aligned, {
            "author": surnames(p.editors),
            "label": edition_label}) or None,
        # LINES THE PAGE NUMBERED TWICE, and the number each was given
        "renumbered": [{"printed": cite(a), "as": cite(b)}
                       for a, b in renumbered] or None,
    }
    with open(args.out, "w", encoding="utf-8") as f:
        f.write(";; -*- coding: utf-8 -*-\n")
        f.write(lisp(store))
        f.write("\n")

    summary = "%d notes from %d OCT lines" % (len(entries), len(oct_lines))
    if chapters:
        summary += "; %d chapters%s" % (len(chapters), (" (%s)" % "; ".join(
            chapters_said)) if chapters_said else "")
    if store.get("layers"):
        summary += "; besides the apparatus %s" % ", ".join(
            "%d %s (%s)" % (len(l["entries"]), l["kind"], l["author"])
            for l in store["layers"])
    if aligned and same:
        open_ = [d for d in departures if not d["covered"]]
        summary += ("; the same edition as the TLG's (%s), its notes shown as "
                    "printed; %d of %d words matched; %d lemmata found; %d "
                    "places where the two copies differ"
                    % (tlg_name, aligned.matched, len(aligned.a), found,
                       len(open_)))
        if forms_main:
            summary += (" (%d likely errors in OSEO's copy, %d in the TLG's)"
                        % (sum(1 for d in open_ if d.get("suspect") == "oseo"),
                           sum(1 for d in open_ if d.get("suspect") == "tlg")))
    elif aligned:
        summary += ("; %d of %d OCT words matched in the TLG; %d lemmata "
                    "found; %d notes rewritten against %s; %d on a different "
                    "line from the OCT's; %d departures besides"
                    % (aligned.matched, len(aligned.a), found, rewritten,
                       tlg_name, moved,
                       sum(1 for d in departures if not d["covered"])))
    if aligned and odd_keys:
        summary += ("; %d TLG lines cited in another shape than the page's, "
                    "e.g. %s" % (len(odd_keys), ", ".join(
                        "%s `%s'" % (".".join(str(x) for x in k),
                                     " ".join(t.split()[:3]))
                        for k, t in odd_keys[:4])))
    if edited:
        summary += "; %d notes read as the reader corrected them" % edited
    if moves or move_failed:
        summary += ("; %d notes moved to the line the reader gave%s"
                    % (moves, (" (%d to a line the page has not got, not "
                               "moved)" % move_failed) if move_failed else ""))
    if aligned and by_order:
        summary += ("; %d lemmata placed by the line's order, after the note "
                    "before" % by_order)
    out_of_order = sorted((k for k, at in line_order.items()
                           if any(a > b for a, b in zip(at, at[1:]))),
                          key=lambda c: [int(x) if x.isdigit() else x
                                         for x in re.findall(r"\d+|\D+", c)])
    if aligned and out_of_order:
        summary += ("; %d lines with notes out of the line's order, one of "
                    "each pair on the wrong word: %s"
                    % (len(out_of_order),
                       ", ".join(out_of_order[:12])
                       + (" …" if len(out_of_order) > 12 else "")))
    if aligned and by_next:
        summary += ("; %d on a word's next occurrence, the note before having "
                    "the same lemma" % by_next)
    if aligned and by_sign:
        summary += ("; %d on the word the brackets mark, ⟨ ⟩ for an addition "
                    "and [ ] for a deletion" % by_sign)
    if renumbered:
        summary += ("; %d lines numbered twice by the page, renumbered: %s"
                    % (len(renumbered), ", ".join(
                        "%s as %s" % (cite(a), cite(b))
                        for a, b in renumbered)))
    if blocks:
        summary += ("; %d passages transposed by the OCT: %s"
                    % (len(blocks), ", ".join(
                        "%s-%s" % (cite(k[0]), cite(k[-1])) for k, _ in blocks)))
    if left_out_record:
        summary += ("; %d notes left out as another work's: %s"
                    % (len(left_out_record),
                       ", ".join(d["cite"] for d in left_out_record)))
    if aligned and levels_cut:
        summary += ("; %d TLG lines came with a level more than the work "
                    "has, and were cut back" % levels_cut)
    # AN ANSWER THAT MATCHED NOTHING IS SAID, never dropped: the reader
    # asked for that correction and has not got it.
    if unapplied:
        summary += ("; %d corrections not found in the text: %s"
                    % (len(unapplied), ", ".join("%s %s" % u
                                                 for u in unapplied)))
    print(summary)
    return 0


if __name__ == "__main__":
    sys.exit(main())
