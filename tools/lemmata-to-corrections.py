#!/usr/bin/env python3
r"""The lemmata checked in a list from propose-lemmata.py, into the corrections
file beside a work's store.

    python3 tools/lemmata-to-corrections.py lemmata.org \
        ~/.emacs.d/.local/cache/classicist-apparatus/tlg0086-025.corrections.json

EACH HEADING WITH A `:LEMMA:' becomes the reader's answer for its note, as a
lemma typed at the import is: {cite, note, lemma}, the lemma with a `]' after
it, so that the next import writes `ἡγούμεθα] οἰόμεθα recc.'.  A heading with
`:LEMMA:' empty is the note left as printed, and is recorded as that answer
too, so that nothing asks about it again.

AN ANSWER ALREADY THERE for the same note is replaced: the list is the later
word.  Every other answer in the file is kept as it is.  The file is kept
beside itself as `.before-lemmata' first.
"""
import json
import os
import re
import shutil
import sys

HEADING = re.compile(r"^\*\* ", re.M)
PROP = re.compile(r"^:(CITE|NOTE|LEMMA):[ \t]*(.*?)[ \t]*$", re.M)


def read_list(path):
    """[(CITE, NOTE, LEMMA)] of the list at PATH, LEMMA '' where emptied."""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    out = []
    for block in HEADING.split(text)[1:]:
        props = {k: v for k, v in PROP.findall(block)}
        if "CITE" in props and "NOTE" in props:
            out.append((props["CITE"], props["NOTE"], props.get("LEMMA", "")))
    return out


def main(argv=None):
    args = list(argv if argv is not None else sys.argv[1:])
    if len(args) != 2:
        sys.exit(__doc__.split("\n\n")[1])
    listed, corrections = args
    answers = []
    if os.path.exists(corrections):
        with open(corrections, encoding="utf-8") as f:
            answers = json.load(f) or []
        shutil.copy(corrections, corrections + ".before-lemmata")
    entries = read_list(listed)
    keys = {(c, n) for c, n, _ in entries}
    kept = [a for a in answers
            if not (a.get("note") and (a.get("cite"), a.get("note")) in keys)]
    given = empty = 0
    for cite, note, lemma in entries:
        lemma = lemma.strip()
        if lemma and not lemma.endswith("]"):
            lemma += "]"
        # AN EMPTY LEMMA IS AN ANSWER: leave the note as printed
        kept.append({"cite": cite, "note": note, "lemma": lemma})
        if lemma:
            given += 1
        else:
            empty += 1
    with open(corrections, "w", encoding="utf-8") as f:
        json.dump(kept, f, ensure_ascii=False, indent=1)
    print("%d lemmata given, %d notes left as printed, into %s"
          % (given, empty, corrections))
    return 0


if __name__ == "__main__":
    sys.exit(main())
