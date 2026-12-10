#!/usr/bin/env python3
r"""The words of the text each reading without a lemma is about, as a list
for the reader to check.

    python3 tools/propose-lemmata.py PAGE.html [PAGE.html ...] > lemmata.org
    python3 tools/propose-lemmata.py FOLDER > lemmata.org
    python3 tools/propose-lemmata.py FOLDER --tlg TLG.tsv \
        --forms greek-analyses.txt --keep YOUR-LIST.org > lemmata.org

ROSS PRINTS READINGS WITHOUT A LEMMA by the hundred: `οἰόμεθα recc.', the
recentiores' verb for the text's ἡγούμεθα; `ταύταις Γ' for αὗται;
`ὑπολαμβάνομεν Ab' for ὑπολαμβάνεσθαι.  The apparatus leaves the reader to
see which word of the line is meant, and a list of the guesses, each with
its line, is quicker to check than the notes one by one.

THE NOTE'S OWN LINE, which the apparatus numbers.  Given the TLG's text,
--tlg, and where it is the same edition, the copies' lines are compared:
where they agree, as Ross's do in 7911 of 7960, the line is certain; where
OSEO breaks a line elsewhere, the TLG's is the printed page's and is the one
searched.  The lines either side only where the line gives nothing, and
then marked low.  --keep YOUR-LIST.org carries over the lemmata you
changed in a list made before.

WHAT IS PROPOSED, for a note that is only a reading and its witness: the
word or words of the line the reading stands for, with why, how sure, and
the others it might be.  Its own line first, then the next, then the line
before -- the user's 981b11 `ταύταις Γ' is about αὗται, on the line before
in the browser's lines.

ONE WORD is matched by, best first: the same word, other accents; a letter
or two apart; the same stem; one inside the other; the same ending.  A
short word only by its like among the short words.  SEVERAL WORDS by the
stretch of the line most like them: the same words in another order, one
added or left out, a word changed.  NOTHING LIKE IT on the line is said, and
nothing guessed: the witness probably adds the word.

THE LIST IS ORG, a heading a note, its proposal in `:LEMMA:'.  Correct it,
or empty it to leave the note as printed; read back, the lemmata become the
reader's answers, as a lemma typed at the import is, and the note is
written `ἡγούμεθα] οἰόμεθα recc.'.  `:CITE:' and `:NOTE:' are the import's
own key for the note and are not to be edited.
"""
import importlib.util
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location(
    "oa", os.path.join(HERE, "..", "oseo-apparatus.py"))
oa = importlib.util.module_from_spec(spec)
spec.loader.exec_module(oa)

# THE SHORT WORDS, normalised: a particle or article read for another.
SHORT = {"δε", "δη", "τε", "γε", "γαρ", "ουν", "μεν", "αν", "εαν", "ει",
         "η", "και", "ως", "ουδε", "μηδε", "ουτε", "μητε", "ουκ", "ου", "μη",
         "τι", "τις", "το", "τα", "τον", "την", "της", "του", "τω", "των",
         "ο", "οι", "αι", "τοις", "ταις", "τας", "τους", "ταυτα", "τουτο",
         "αλλ", "αλλα", "επι", "περι", "προς", "δια", "κατα", "μετα", "ετι"}

keep = {}
tlg_lines, tlg_same = {}, False

# THE DICTIONARY WORDS OF THE FORMS ON THE LINES, from Diogenes'
# `greek-analyses.txt': {LETTERS: {(LEMMA LETTERS, LEMMA IN GREEK)}}.  Two
# forms of one word are a reading of each other whatever their letters --
# Ab's ἐστί for the text's εἴη at 983a7, both εἰμί; `συμβαίνειν Ab' for
# συμβῆναι at 983a1, both συμβαίνω.
LEMMATA = {}
GROUP = re.compile(r"\{([^}]+)\}")
FIELDS = re.compile(r"^([0-9]+) ([0-9]) ([^\t]*)\t")


def letters_of(beta):
    """A beta-code key or lemma as Greek letters, nothing else: what the
    words of the lines are compared by."""
    return re.sub(r"[^a-z]", "", beta.lower()).translate(oa.BETA)


def load_lemmata(path, needed):
    """The dictionary words of the forms in NEEDED, a set of normalised
    words, from PATH.  One pass, and only those forms kept: the file has a
    form a line and is too big to hold whole."""
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            key, _, rest = line.partition("\t")
            form = letters_of(key)
            if form not in needed:
                continue
            for group in GROUP.findall(rest):
                m = FIELDS.match(group)
                if not m:
                    continue
                # FORM,LEMMA where the form carries quantities, else LEMMA
                lemma = m.group(3).split(",")[-1]
                lem = letters_of(lemma)
                if lem:
                    # NAMED BY ITS LETTERS, `ειμι', for the reason shown
                    LEMMATA.setdefault(form, set()).add((lem, lem))

# HOW FAR EACH LINE IS FROM BEING THE NOTE'S: its own, the next, the one
# before.
NEAR = {0: 0, 1: 8, -1: 20}

# A WORD OF THE READING THE TEXT HAS NOT, where the rest is the text's: the
# witness adds it, `τὸ τὸν Ab'.  Worth less than a word that is there, more
# than a particle read for another.
ADDED = 45


def prefix_len(a, b):
    n = 0
    while n < min(len(a), len(b)) and a[n] == b[n]:
        n += 1
    return n


def suffix_len(a, b):
    n = 0
    while n < min(len(a), len(b)) and a[-1 - n] == b[-1 - n]:
        n += 1
    return n


# THE PARTICLES MADE OF SHORT ONES, normalised, with their parts: a witness
# that reads μέν where the text has μέντοι (1047b7, `μὲν Ab') has dropped
# the -τοι, and its μέν is about the μέντοι of the line, not about a
# particle that only shares a class with it.
COMPOUND = {"μεντοι": ("μεν", "τοι"), "μενουν": ("μεν", "ουν"),
            "τοινυν": ("τοι", "νυν"), "καιτοι": ("και", "τοι"),
            "ητοι": ("η", "τοι"), "ουδε": ("ου", "δε"), "μηδε": ("μη", "δε"),
            "ουτε": ("ου", "τε"), "μητε": ("μη", "τε"), "ειτε": ("ει", "τε"),
            "ωστε": ("ως", "τε"), "γουν": ("γε", "ουν"),
            "ουκουν": ("ουκ", "ουν"), "ουκετι": ("ουκ", "ετι"),
            "μηκετι": ("μη", "ετι"), "δηπου": ("δη", "που"),
            "δητα": ("δη",), "ουκ": ("ου",), "ουχ": ("ου",)}


def likeness(r, w):
    """How much the reading's word R is like the text's word W, both
    (ORIGINAL, NORMALISED): (SCORE, WHY), SCORE 0 for not at all."""
    (ro, rn), (wo, wn) = r, w
    if rn == wn:
        if oa.accented(ro) != oa.accented(wo):
            return 95, "the same word, other accents"
        # THE ANCHOR of a reading of several words: `τῷ ἐλαχίστῳ Ab' is
        # about the text's ἐλαχίστῳ, and not about a τι near it
        return 100, "the text's own word"
    # ANOTHER FORM OF THE SAME WORD, by Diogenes' analyses: whatever the
    # letters, ἐστί for εἴη, συμβαίνειν for συμβῆναι.  The short words --
    # the article, εἰμί -- less, being forms of each other everywhere.
    common = {lem for lem, _ in LEMMATA.get(rn, ())} & \
        {lem for lem, _ in LEMMATA.get(wn, ())}
    if common:
        name = sorted(b for lem, b in LEMMATA[rn] if lem in common)[0]
        if rn in SHORT and wn in SHORT:
            return 60, "another form of the same word, %s" % name
        return 78, "another form of the same word, %s" % name
    short = min(len(rn), len(wn))
    # ONE PARTICLE INSIDE ANOTHER, μέν in μέντοι, either way round: above a
    # short word a letter apart, which is chance, and well above a particle
    # for a particle, which is only their class.  ITS HEAD BEFORE ITS TAIL:
    # Ab's `μηδὲ' at 1063a1 is about the line's last μὴ, not its τοῖς δὲ.
    if rn in COMPOUND.get(wn, ()) or wn in COMPOUND.get(rn, ()):
        part, whole = (rn, wn) if wn in COMPOUND else (wn, rn)
        return (64 if COMPOUND[whole][0] == part else 63), \
            "a particle with or without its other half, %s in %s" % (
                part, whole)
    if len(rn) <= 3 or len(wn) <= 3:
        # SHORT WORDS only by their like: `δὴ' for δὲ, `τὸ' for τὰ
        if (rn in SHORT or len(rn) <= 3) and (wn in SHORT or len(wn) <= 4) \
                and oa.edits(rn, wn) <= 1:
            return 62, "a short word for another"
        if rn in SHORT and wn in SHORT:
            return 30, "a particle for another"
        return 0, None
    e = oa.edits(rn, wn)
    if e == 1:
        return 90, "a letter apart"
    if e == 2 and short >= 5:
        return 80, "two letters apart"
    p = prefix_len(rn, wn)
    if p >= 5 or (p >= 3 and p >= short - 1):
        return 70 + min(p, 9), "the same stem, -%s for -%s" % (
            rn[p:] or "", wn[p:] or "")
    if short >= 4 and (rn in wn or wn in rn):
        return 68, "one inside the other"
    s = suffix_len(rn, wn)
    if short >= 6 and (s >= 5 or (s == 4 and abs(len(rn) - len(wn)) <= 2)):
        return 50 + min(s, 9), "the same ending, -%s" % rn[-s:]
    # FOUR LETTERS AT THE START of long words, weakly: συμβαίνειν and
    # συμβῆναι, a present for an aorist, where the analyses are not given.
    # Weak because so many compounds begin συμβ-, ἀπο-, παρα-.
    if p >= 4 and short >= 6:
        return 48, "the same beginning, perhaps another form"
    return 0, None


def proposals(reading, tokens, starts=(0,), allowed=None, floor=0):
    """Every stretch of TOKENS the READING might be about, best first.

    STARTING ON A LINE OF STARTS, the note's own by default: an apparatus
    numbers the line its lemma begins on, and the lines searched are the
    edition's own -- the page's, which the apparatus numbers -- so the
    lemma is on its line.  A stretch may run on into the next line.
    ALLOWED, a set of token indices, adds starts: the edges of the lines
    either side.  FLOOR is the first token the stretch may start at: the
    notes on a line are in the line's order, and a note comes after the one
    before it.

    READING is [(ORIGINAL, NORMALISED)]; TOKENS [(ORIGINAL, NORMALISED,
    LINE OFFSET)], the lines in order.  Each proposal is (SCORE, START, END,
    WHY)."""
    n = len(reading)
    out = []
    for start in range(floor, len(tokens)):
        for length in sorted({max(1, n - 1), n, n + 1}):
            span = tokens[start:start + length]
            if len(span) < length:
                continue
            # A STRETCH ON ONE LINE OR RUNNING ON, never back
            offsets = [t[2] for t in span]
            if offsets != sorted(offsets) or not (
                    offsets[0] in starts or (allowed and start in allowed)):
                continue
            # ONE WORD IS NEVER ITS OWN WORD ELSEWHERE: `καὶ recc.' at
            # 980b24 is the recentiores' καί for the text's κἂν, and not
            # about μνήμῃ καὶ on the next line
            if n == 1 and any(oa.accented(t[0]) == oa.accented(reading[0][0])
                              for t in span):
                continue
            # THE TEXT PRINTS THE READING ITSELF, accents and all: not a
            # reading of it.  With other accents it is one -- `αὐτῆς E' for
            # the text's αὑτῆς.
            if [oa.accented(t[0]) for t in span] == \
                    [oa.accented(r[0]) for r in reading]:
                continue
            # THE BEST PAIRS FIRST, whatever the reading's order: in `καὶ
            # αἱ J2Γ' at 1093b14 the reading's καὶ had taken the line's αἱ,
            # a letter apart, before αἱ could take its own
            pairs = sorted(((likeness(r, (t[0], t[1])), i, k)
                            for i, r in enumerate(reading)
                            for k, t in enumerate(span)),
                           key=lambda x: -x[0][0])
            used, taken, total, whys, matched = set(), {}, 0, [], 0
            for (sc, why), i, k in pairs:
                if sc <= 0 or i in taken or k in used:
                    continue
                taken[i] = (sc, why)
                used.add(k)
            for i, r in enumerate(reading):
                if i in taken:
                    sc, why = taken[i]
                    total += sc
                    matched += 1
                    if sc < 95 or n == 1:
                        whys.append(why)
            unmatched = [r for i, r in enumerate(reading) if i not in taken]
            # ENOUGH OF THE READING MATCHED: all its words but one, and at
            # least one -- a stretch with none is no proposal
            if matched < max(1, n - 1):
                continue
            # A WORD THE READING MATCHES ON THE LINE IT STARTS ON: `φύεσθαι
            # τῷ' at 1015a16 began on the note's line only by the φύεσθαι it
            # left out, and took the next line's τῷ for the line's τὸ
            if used and all(span[k][2] != offsets[0] for k in used):
                continue
            spare = [span[k] for k in range(len(span)) if k not in used]
            # A READING WORD WITH NO MATCH, where every word of the stretch
            # has one, is added by the witness, and scored so -- the length
            # then no fault
            added = length < n and not spare
            if added:
                total += ADDED * len(unmatched)
            # EVERY WORD OF THE STRETCH NOT MATCHED counts against it, so
            # that `αὗται' is not outdone by `εἰσὶν αὗται'
            near = NEAR.get(offsets[0], 30)
            if allowed and start in allowed:
                near = 10 if offsets[0] > 0 else 15
            score = total / n - near \
                - (0 if added else 6 * abs(length - n)) - 10 * len(spare)
            if length == n + 1 and spare and n == 1:
                whys = ["leaves out %s" % " ".join(t[0] for t in spare)] \
                    + [w for w in whys if w]
            if n > 1:
                rs = sorted(r[1] for r in reading)
                ss = sorted(t[1] for t in span)
                if rs == ss:
                    whys = ["the same words in another order"]
                elif added:
                    whys = ["adds %s" % " ".join(r[0] for r in unmatched)] \
                        + [w for w in whys if w]
                elif length == n + 1 and spare:
                    whys = ["leaves out %s" % " ".join(t[0] for t in spare)] \
                        + [w for w in whys if w]
            if offsets[0] != 0:
                whys.append("%s the %s" % (
                    "at the edge of" if allowed and start in allowed
                    else "on",
                    "next line" if offsets[0] > 0 else "line before"))
            out.append((score, start, start + length,
                        "; ".join(w for w in dict.fromkeys(whys) if w)))
    out.sort(key=lambda x: -x[0])
    # ONE PROPOSAL A STRETCH OF WORDS: the same words found twice, by two
    # lengths, are one candidate
    seen, uniq = set(), []
    for p in out:
        words = " ".join(t[0] for t in tokens[p[1]:p[2]])
        if words in seen:
            continue
        seen.add(words)
        uniq.append(p)
    return uniq


def elsewhere(props):
    """PROPS without those on the best's words: the same word with a
    neighbour is the same candidate, and not another place it might be."""
    if not props:
        return []
    _, b1, b2, _ = props[0]
    return [props[0]] + [q for q in props[1:] if q[2] <= b1 or q[1] >= b2]


def confidence(props):
    """How sure the best proposal is: by how good it is, and how far ahead
    of the best other place."""
    if not props:
        return "none"
    best = props[0][0]
    margin = best - (props[1][0] if len(props) > 1 else 0)
    if best >= 75 and margin >= 15:
        return "high"
    if best >= 55 and margin >= 8:
        return "medium"
    return "low"


# THE WORDS THAT SAY WHERE OR BY WHOM, between a reading and its witness or
# before it: `in marg. E1', `bis Ab', `fort. Al.', `ex Al. ci. Bonitz',
# `γρ. E'.  Not words of the reading.
HOW_READ = {"in", "marg", "bis", "fort", "ex", "ci", "γρ", "sscr", "ut", "vid",
            "et", "aliquos", "coniecisse", "refert", "fecit", "facit", "ter",
            "pr", "alt"}


def reading_of(text, sigla):
    """(READING, KIND) for a note whose first reading has no lemma: READING
    the Greek words, KIND what sort of note it is; (None, None) for a note
    that names its word or is no reading at all.

    variant_only takes only the plainest, a reading and its witness, and so
    left out of the list 58 notes the placing could not anchor: the first of
    several readings, `ἔχη E: εἶχον Γ' (1009b22); a reading with its hand
    or its place, `ἡ δεκὰς τελεία δοκεῖ in marg. E1', `παρʼ ὧν bis Ab'; a
    conjecture's own Latin, `εἴρηκεν ex Al. ci. Bonitz'.  AND A QUESTION,
    `an δέ?' (1044a32), whose word is the line's to find as a reading's is."""
    plain = oa.variant_only(re.sub(r"(?<=\s)ci\.\s+", "", text), sigla)
    if plain:
        return plain, None
    t = text.strip()
    q = re.fullmatch(r"(?:\d+\s+)?an\s+(.+?)\s*\?\s*", t)
    if q:
        words = [w for w in q.group(1).split()
                 if re.search("[%s]" % oa.GREEK, w)]
        return (words or None), "a question: the word it asks about"
    if "]" in t or re.search(r"\b(om|add|secl|del|transp|post|ante|cf)\.",
                             t.split(":")[0]):
        return None, None
    head = re.sub(r"^\s*(?:\d{3,4}\s*[a-e]?\s+)?(?:[a-e]\s*)?\d+"
                  r"(?:\s*[,–-]\s*\d+)?\.?\s+", "", t.split(":")[0])
    out, witness = [], False
    for tok in head.split():
        bare = oa.clean(tok).strip(".,;:()")
        if oa.is_sigla(tok) or bare in sigla or \
                bare.lower().rstrip(".") in HOW_READ | oa.WITNESS_WORDS:
            witness = witness or not bare.lower().rstrip(".") in HOW_READ \
                or bare.lower().startswith(("γρ", "ci"))
            if out:
                # the reading has ended; a hand or a place may come first
                witness = True
                break
            continue
        w = re.fullmatch(r"([%s\u0300-\u036f'’ʼ⟨⟩]+)\d?[,.;·]?" % oa.GREEK,
                         oa.greekish(oa.clean(tok)))
        if not w:
            return None, None
        out.append(w.group(1))
    if not out:
        return None, None
    return out, ("the first of several readings" if ":" in t
                 else "a reading with its hand or its source")


def notes_of(path, sigla_pages=()):
    """The page's notes as the import keys them: (CITE, NOTE, TEXT, KEY,
    PIECES),
    NOTE the import's text for the note, TEXT without its reference; and
    its lines, {KEY: TEXT}, and their order."""
    p = oa.Page()
    with open(path, encoding="utf-8", errors="replace") as f:
        p.feed(f.read())
    for sp in sigla_pages:
        q = oa.Page()
        with open(sp, encoding="utf-8", errors="replace") as f:
            q.feed(f.read())
        p.sigla.update(q.abbreviations)
    oa.GREEK_SIGLA.update(k for k in p.sigla
                          if re.match("[%s]" % oa.GREEK, k))
    oa.strip_page_lines(p)
    oa.rekey_notes(p)
    expanded = []
    for mid, pieces in p.notes:
        text = re.sub(r"\s+", " ", oa.clean("".join(t for t, _ in pieces))
                      .strip())
        parts = oa.split_entries(text)
        if len(parts) == 1:
            expanded.append((mid, pieces))
        else:
            expanded.extend((mid, oa.pieces_of(part)) for part in parts)
    lines = oa.join_hyphens([(oa.key_of(v), t) for v, t in p.lines
                             if oa.is_line(v)])
    out = []
    for mid, pieces in expanded:
        value = p.milestones.get(mid) or ""
        if not oa.is_line(value):
            continue
        key = oa.key_of(value)
        note = re.sub(r"\s+", " ", oa.clean("".join(x for x, _ in pieces))
                      .strip())
        text = note
        if oa.REF.match(text):
            text = oa.REF.sub("", text, count=1)
        else:
            text = re.sub(
                r"^\s*(?:\d{3,4}\s*[a-e]?\s+)?(?:[a-e]\s*)?\d+(?:\s*[–-]\s*\d+)?\s+", "", text)
        out.append((oa.cite(key), note, text.strip(), key, pieces))
    return out, lines, p


def edits_of(edited, was=None):
    """The reader's changes in EDITED, a list made before: {(CITE, NOTE):
    LEMMA} where its `:LEMMA:' is not what was proposed -- its own
    `:PROPOSED:', or WAS, the list as it was given."""
    def read(path):
        with open(path, encoding="utf-8") as f:
            text = f.read()
        out = {}
        for block in re.split(r"^\*\* ", text, flags=re.M)[1:]:
            props = dict(re.findall(r"^:(CITE|NOTE|LEMMA|PROPOSED):[ \t]*(.*?)"
                                    r"[ \t]*$", block, re.M))
            if "CITE" in props and "NOTE" in props:
                out[(props["CITE"], props["NOTE"])] = props
        return out
    mine = read(edited)
    given = read(was) if was else {}
    out = {}
    for k, props in mine.items():
        before = props.get("PROPOSED", given.get(k, {}).get("LEMMA"))
        if before is not None and props.get("LEMMA", "") != before:
            out[k] = props.get("LEMMA", "")
    return out


def main(argv=None):
    args = list(argv if argv is not None else sys.argv[1:])
    if not args:
        sys.exit(__doc__.split("\n\n")[1])
    # YOUR CHANGES CARRIED OVER: --keep YOUR-LIST, and --was THE LIST AS IT
    # WAS GIVEN for one made before `:PROPOSED:' was written
    global keep
    edited = was = None
    if "--keep" in args:
        i = args.index("--keep")
        edited = args[i + 1]
        del args[i:i + 2]
    if "--was" in args:
        i = args.index("--was")
        was = args[i + 1]
        del args[i:i + 2]
    keep = edits_of(edited, was) if edited else {}
    # THE TLG'S TEXT, to compare the copies' lines: --tlg TSV, as the
    # converter takes it
    global tlg_lines, tlg_same
    tlg_path = None
    if "--tlg" in args:
        i = args.index("--tlg")
        tlg_path = args[i + 1]
        del args[i:i + 2]
    tlg_lines = dict(oa.join_hyphens(oa.read_tlg(tlg_path))) \
        if tlg_path else {}
    # DIOGENES' ANALYSES, for two forms of one word: --forms, the file the
    # import already gives the converter for typos
    forms_path = None
    if "--forms" in args:
        i = args.index("--forms")
        forms_path = args[i + 1]
        del args[i:i + 2]
    pages, sigla = [], []
    for a in args:
        if os.path.isdir(a):
            for root, _, files in os.walk(a):
                for f in files:
                    if f.lower().endswith((".html", ".htm")):
                        (sigla if f.upper().startswith("SIGLA")
                         else pages).append(os.path.join(root, f))
        else:
            pages.append(a)
    first = {}
    for pg in pages:
        try:
            notes, lines, _ = notes_of(pg, sigla)
        except Exception:
            notes, lines = [], []
        first[pg] = min((k for k, _ in lines), default=None) \
            if lines else None
    pages.sort(key=lambda x: (first[x] is None, first[x] or ()))
    if forms_path:
        # ONLY THE FORMS ON THE LINES and in the readings, collected first
        needed = set()
        for pg in pages:
            notes, lines, p = notes_of(pg, sigla)
            for _, t in lines:
                needed.update(n for _, n in oa.words(t))
            for *_, text, _key, _pieces in notes:
                needed.update(oa.norm(w) for w in
                              (reading_of(text, p.sigla)[0] or []))
        for t in tlg_lines.values():
            needed.update(n for _, n in oa.words(t))
        load_lemmata(forms_path, needed)

    w = sys.stdout.write
    w("#+TITLE: Readings without a lemma: the words proposed\n"
      "#+STARTUP: overview\n"
      "#+TAGS: high medium low none\n\n"
      "Each note is only a reading and its witness.  =:LEMMA:= is the word\n"
      "or words of the text it is proposed to be about: correct it, or empty\n"
      "it to leave the note as printed.  =:CITE:= and =:NOTE:= are the\n"
      "import's key for the note -- leave them, and =:PROPOSED:=, which is\n"
      "what was proposed.  The tags say how sure the\n"
      "proposal is; =C-c / m high= shows only those.\n\n")
    totals = {"high": 0, "medium": 0, "low": 0, "none": 0}
    for pg in pages:
        notes, lines, p = notes_of(pg, sigla)
        if not lines:
            continue
        order = [k for k, _ in lines]
        pos = {k: i for i, k in enumerate(order)}
        text_of = dict(lines)
        # THE SAME EDITION where nearly every line is word for word the
        # TLG's: Ross's 7911 of 7960.  Another edition's lines are not the
        # TLG's, and are not compared.
        global tlg_same
        both = [k for k in order if k in tlg_lines]
        agree = sum(1 for k in both
                    if [n for _, n in oa.words(text_of[k])]
                    == [n for _, n in oa.words(tlg_lines[k])])
        tlg_same = bool(both) and agree >= 0.9 * len(both)
        title = os.path.basename(pg).split(" - ")[0]
        body = []
        # WHERE THE LAST NOTE ON THE LINE IS: a token index, the next note's
        # lemma starting there or after.  `ἐστί Ab' at 983a7 follows the note
        # on εἰ τι, and is about the εἴη after it, not the ἐστί before.
        floor_key, floor = None, 0
        for cite_, note, text, key, pieces in notes:
            if key != floor_key:
                floor_key, floor = key, 0
            if key not in pos:
                continue
            # `ci.', coniecit, between a reading and its scholar: `δὴ ci.
            # Bonitz' is a conjecture, proposed for like any reading
            reading, kind = reading_of(text, p.sigla)
            # `γρ.' IS THE WITNESS'S, γράφεται, a reading in the margin: not
            # a word of the reading
            reading = [(r, oa.norm(r)) for r in reading or []
                       if oa.norm(r) and oa.norm(r) != "γρ"]
            # A WORD IN ⟨⟩ IS ADDED by the editor or the witness, and not a
            # reading of any word: `⟨ἡ⟩ ἐν Bonitz' at 1051a27 is about the
            # text's ἐν, and was matched to the line's last ἥ τε.  Kept out
            # of the matching, and said.
            supplied = [r for r in reading if "⟨" in r[0] or "⟩" in r[0]]
            if supplied and len(supplied) < len(reading):
                reading = [r for r in reading if r not in supplied]
            else:
                supplied = []
            # THE LINE AS THE EDITION PRINTS IT: OSEO's, or where the TLG is
            # the same edition and OSEO breaks the line elsewhere, the TLG's
            # -- the printed page the apparatus numbers
            def line_of(k):
                if tlg_same and k in tlg_lines and \
                        [n for _, n in oa.words(text_of[k])] != \
                        [n for _, n in oa.words(tlg_lines[k])]:
                    return tlg_lines[k], True
                return text_of[k], False
            tokens, differs = [], False
            for off in (-1, 0, 1):
                i = pos[key] + off
                if 0 <= i < len(order):
                    line_text, other = line_of(order[i])
                    if off == 0:
                        differs = other
                    for wo, wn in oa.words(line_text):
                        tokens.append((wo, wn, off))
            # THE LINE BEFORE LAST in the tokens' order, so that a stretch
            # runs on from it into the note's line
            # ITS OWN LINE, which is certain where the copies agree: `τῶ Ab'
            # at 1015a16 is about the line's τὸ, τῷ φύεσθαι for τὸ
            # φύεσθαι, and not about the τῷ that begins the next line.
            own0 = next((k for k, t in enumerate(tokens) if t[2] == 0),
                        len(tokens))
            floor = max(floor, own0)
            # THE FIRST OF SEVERAL READINGS IS USUALLY THE LEMMA, `τὸ Ab: τὰ
            # E', and is on the line: only one that is not is proposed for
            if kind == "the first of several readings" and reading and \
                    all(r[1] in {t[1] for t in tokens if t[2] == 0}
                        for r in reading):
                reading, kind = None, None
            if not reading:
                # A NOTE WITH ITS OWN LEMMA moves the line on to where its
                # lemma begins, at or after the last
                # FROM THE TEXT WITHOUT ITS REFERENCE: the pieces still have
                # Ross's bare line number, `7 εἴ τι Ab1: ἥτις E', and gave no
                # lemma.  Its first Greek word places it -- here εἴ, the
                # text's εἴ τις, which the note leaves out.
                first = []
                for token in text.split():
                    if oa.is_sigla(token) or \
                            oa.clean(token).strip(".,;:()") in p.sigla:
                        break
                    # A SUPPLIED WORD, ⟨ἡ⟩, is not in the text and places
                    # nothing: `⟨ἡ⟩ ἐν Bonitz' is placed by its ἐν, and had
                    # been by the ἥ at the line's end
                    if "⟨" in token or "⟩" in token:
                        continue
                    word = oa.norm(token)
                    if word:
                        first = [word]
                        break
                    if re.search("[:\\]]", token):
                        break
                if first:
                    def is_first(k):
                        return tokens[k][2] == 0 and (
                            tokens[k][1] == first[0] or (
                                len(first[0]) > 3 and
                                oa.edits(tokens[k][1], first[0]) <= 1))
                    # AN ORDINAL SAYS WHICH, counted from the line's start:
                    # `καὶ alt. Ab' is the line's second καί, wherever the
                    # notes before it were
                    occ = oa.ordinal_of(text)
                    hits = [k for k in range(len(tokens)) if is_first(k)]
                    if occ == -1 and hits:
                        at = hits[-1]
                    elif occ > 1 and len(hits) >= occ:
                        at = hits[occ - 1]
                    else:
                        at = next((k for k in hits if k >= floor), None)
                    if at is not None and at >= floor:
                        floor = at
                continue
            props = elsewhere(proposals(reading, tokens, floor=floor))
            if supplied:
                added = "adds %s" % " ".join(r[0] for r in supplied)
                props = [(q[0], q[1], q[2], "; ".join(
                    x for x in (added, q[3]) if x)) for q in props]
            conf = confidence(props)
            # THE LINES EITHER SIDE ONLY WHERE ITS OWN GIVES NOTHING, and
            # then never above low: OSEO may have filed the note a line out,
            # or the reading is not what it seems
            if not props:
                props = elsewhere(proposals(reading, tokens, starts=(-1, 1)))
                conf = "low" if props else "none"
            # ONE WORD THE LINE PRINTS AS IT IS: the witness for the text, or
            # a note about something else.  Said, and the word proposed at
            # low confidence, rather than a neighbour hunted for.
            same = [k for k, t in enumerate(tokens)
                    if k >= floor and t[2] == 0 and len(reading) == 1 and
                    oa.accented(t[0]) == oa.accented(reading[0][0])]
            if same:
                k = same[0]
                props = [(50, k, k + 1, "the text's own word: the witness "
                          "reads with the text, or the note is about "
                          "something else")] + props
                conf = "low"
            totals[conf] += 1
            # THE NEXT NOTE AFTER THIS ONE, where it is sure of its place:
            # high only.  A guess moved on from would shut out the next
            # note's word -- `καὶ αἱ J2Γ' at 1093b14 did, for `ὥρᾳ J'.
            if props and conf == "high" and tokens[props[0][1]][2] == 0:
                floor = props[0][1]
            lemma = " ".join(t[0] for t in tokens[props[0][1]:props[0][2]]) \
                if props else ""
            why = props[0][3] if props else \
                "nothing like it on these lines: the witness may ADD it"
            own = [t for t in tokens if t[2] == 0]
            marked = text_of[key]
            if props and all(t[2] == 0
                             for t in tokens[props[0][1]:props[0][2]]):
                for t in tokens[props[0][1]:props[0][2]]:
                    marked = marked.replace(t[0], "*%s*" % t[0], 1)
            body.append("** %s · %s  :%s:\n" % (cite_, text, conf))
            yours = keep.get((cite_, note))
            body.append(":PROPERTIES:\n:CITE: %s\n:NOTE: %s\n:LEMMA: %s\n"
                        ":PROPOSED: %s\n:END:\n"
                        % (cite_, note, yours if yours is not None else lemma,
                           lemma))
            if yours is not None:
                body.append("- yours :: kept from your list%s\n"
                            % ("" if yours else ", left as printed"))
            if lemma:
                body.append("- reads :: %s] %s\n" % (lemma, text))
            body.append("- why :: %s\n" % why)
            if kind:
                body.append("- kind :: %s\n" % kind)
            i = pos[key]
            if i > 0:
                body.append("- line before :: %s\n" % text_of[order[i - 1]])
            if differs:
                marked = tlg_lines[key]
                if props and all(t[2] == 0
                                 for t in tokens[props[0][1]:props[0][2]]):
                    for t in tokens[props[0][1]:props[0][2]]:
                        marked = marked.replace(t[0], "*%s*" % t[0], 1)
                body.append("- OSEO's line :: %s\n" % text_of[key])
                body.append("- line %s, the TLG's :: %s\n" % (cite_, marked))
            else:
                body.append("- line %s :: %s\n" % (cite_, marked))
            if i + 1 < len(order):
                body.append("- next line :: %s\n" % text_of[order[i + 1]])
            if len(props) > 1:
                body.append("- or :: %s\n" % "; ".join(
                    "%s (%s)" % (" ".join(t[0] for t in tokens[q[1]:q[2]]),
                                 q[3] or "?")
                    for q in props[1:4]))
            del own
        if body:
            w("* %s\n" % title)
            w("".join(body))
    sys.stderr.write("%d notes: %d high, %d medium, %d low, %d with nothing "
                     "like them\n" % (sum(totals.values()), totals["high"],
                                      totals["medium"], totals["low"],
                                      totals["none"]))
    if keep:
        sys.stderr.write("%d of your changes kept\n" % len(keep))
    return 0


if __name__ == "__main__":
    sys.exit(main())
