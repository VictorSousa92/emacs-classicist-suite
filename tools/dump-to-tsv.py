#!/usr/bin/env python3
"""A work's text as Diogenes prints it, as the converter's TSV.

    python3 tools/dump-to-tsv.py DUMP > work.tsv

FOR TRYING THE CONVERTER OUTSIDE EMACS.  The import asks Diogenes for the
text itself; a dump saved from the browser is the same text printed, and this
reads it back:

    980a.25       μέλλοντες πράττειν τὸ ὁρᾶν αἱρούμεθα ἀντὶ πάντων ὡς εἰπεῖν
                  τῶν ἄλλων. αἴτιον δ' ὅτι μάλιστα ποιεῖ γνωρίζειν ἡμᾶς

A REFERENCE at the start of a line, `980a.25', `624.a.5', `1.1.5', numbers
it; a line with none is the line after the one before.  Lines before the
first reference count back from it.  A TITLE IN BRACES, `{Β}' or the two
lines of `{ΑΡΙΣΤΟΤΕΛΟΥΣ ... Α}', is not a line of the text.  A REFERENCE WITH
A WORD BEFORE IT, `Meteorologica 338a.20', is the next work's: the dump of
the Metaphysics runs on into the Meteorologica, and the reading stops there.
"""
import re
import sys

CITE = re.compile(r"^(\d+[a-z]?(?:\.[0-9a-z]+)+)\s+(.*)$")
NEXT_WORK = re.compile(r"^[A-Z][A-Za-z]+\s+\d")


def read(lines):
    """[(CITE-OR-NONE, TEXT)] of the dump's lines of text, in order."""
    out, depth, started = [], 0, False
    for raw in lines:
        line = raw.rstrip("\n")
        if not started:
            # THE HEADER: author and work, edition, `Bekker page 980a,
            # line t1'.  The text starts at the first indented line or the
            # first reference.
            if not (line.startswith(" ") or CITE.match(line)):
                continue
            started = True
        if NEXT_WORK.match(line):
            break
        m = CITE.match(line)
        cite, text = (m.group(1), m.group(2)) if m else (None, line.strip())
        if not text and not cite:
            continue
        # TITLES IN BRACES, over one line or several
        opens, closes = text.count("{"), text.count("}")
        if depth or opens:
            depth += opens - closes
            if depth <= 0:
                depth = 0
            continue
        out.append([cite, text.rstrip()])
    return out


def number(rows):
    """ROWS with every line given its reference."""
    def bump(cite, by):
        head, n = re.match(r"^(.*?)(\d+)$", cite).groups()
        return "%s%d" % (head, int(n) + by)
    first = next((i for i, (c, _) in enumerate(rows) if c), None)
    if first is None:
        sys.exit("no reference anywhere in the dump")
    for i in range(first - 1, -1, -1):
        rows[i][0] = bump(rows[first][0], i - first)
    last = rows[first][0]
    for row in rows[first:]:
        if row[0]:
            last = row[0]
        else:
            last = bump(last, 1)
            row[0] = last
    return rows


def main(argv):
    with open(argv[1], encoding="utf-8") as f:
        for cite, text in number(read(f)):
            sys.stdout.write("%s\t%s\n" % (cite, text))


if __name__ == "__main__":
    main(sys.argv)
