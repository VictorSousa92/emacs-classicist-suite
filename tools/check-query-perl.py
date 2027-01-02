#!/usr/bin/env python3
r"""The query's Perl, read out of classicist-query.el and run on its tests.

    python3 tools/check-query-perl.py

WHY THIS EXISTS.  classicist-query.el carries Perl as a string,
`classicist-query--perl-helpers', which builds a query's patterns inside the
program Diogenes runs: whole words, the places of the elements, the index
route's word sets.  None of it runs in Emacs, so the compiler cannot see a
mistake in it -- and one did slip through, the index route spelling its
patterns as the index spells a key, which matched almost nothing.

THE PERL UNDER TEST IS THE ELISP'S OWN.  This reads the string out of
classicist-query.el, decodes it as the Lisp reader would, and gives it to
test/test.pl and test/test-index.pl, which imitate Diogenes' search loop on
raw text written as the TLG writes it.  So a change to the Elisp is tested,
and not a copy beside it that could drift.
"""
import os
import re
import subprocess
import sys
import tempfile

EXPECTED = {
    "test.pl": [
        ("εἰμί + τούτων, both anywhere in the sentence", "3b3 4e6 6b5 7d7 x1 x3"),
        ("εἰμί, then τούτων after it, anywhere", "3b3 4e6 7d7 x1 x3"),
        ("εἰμί, then τούτων after it within 3 words", "x1 x3"),
        ("εἰμί, then τούτων after it within 1 word", "x1"),
        ("εἰμί, then τούτων within 2 words, either side", "6b5 x1 x3"),
        ("τούτων first, εἰμί before it within 1 word", "x1"),
        ("εἰμί + τούτων, not καί within 2 words after the first", "4e6 6b5 x1"),
        ("Latin: arma then cano within 1 (no: uirumque between)", "(none)"),
        ("Latin: arma then cano within 2", "l1"),
    ],
    "test-index.pl": [
        ("εἰμί + τούτων, anywhere in the sentence", "3b3 4e6 6b5 7d7 x1 x3"),
        ("εἰμί, then τούτων after it, anywhere", "3b3 4e6 7d7 x1 x3"),
        ("εἰμί, then τούτων after it within 3 words", "x1 x3"),
        ("εἰμί, then τούτων after it within 1 word", "x1"),
        ("εἰμί, then τούτων within 2 words, either side", "6b5 x1 x3"),
        ("εἰμί + τούτων, not καί within 2 after the first", "4e6 6b5 x1"),
    ],
    # THE FORMS LOOKED UP: each entry's count, block and place; Diogenes' own
    # lookup asked for the first form and for what the pass did not find, with
    # no texts chosen, and the choice there again after.
    "test-lookup.pl": [
        ("exact forms, in their own order",
         "KAI/=1,0,1 + LE/GWN=5,0,3 LE/GW=259,0,2 LE/GON=1,1,2"
         " | asked LEGON | chosen 1"),
        ("a form not in the list",
         "LE/GWN=1,0,3 | asked LEGWN, MH | chosen 1"),
        ("without diacritics",
         "'LE/GON=1,1,1 LE/GON=1,1,2 LEGO/N=1,1,3 | asked LEGON | chosen 1"),
        ("patterns compiled",
         "Regexp Regexp Regexp Regexp | none rejected: ''"),
    ],
    # THE FIRST LETTER ASKED BEFORE THE REST: the patterns changed, and what
    # they find the same.
    "test-guard.pl": [
        ("one set, its patterns guarded", "changed 1 of 1, words 5 of 5"),
        ("one set, what is found", "same, 11 found"),
        ("two sets", "changed 2 of 2, words 5 of 5"),
        ("two sets, what is found", "same, 11 found"),
        ("a form of one word", "changed 1 of 1, words 1 of 1"),
        ("a form that begins otherwise", "changed 0 of 1, words 1 of 2"),
        ("a pattern made otherwise", "changed 0 of 1, words 2 of 2"),
    ],
    # THE COUNTS READ IN ONE PASS: what is recorded, and what is left to
    # Diogenes' own reading.
    "test-counts.pl": [
        ("every form of a count",
         "0001.001:A=2 0001.001:D=40000 0001.002:A=1 0002.002:C=5"
         " 0096.001:C=700 | totals A=3 B=150 C=705 D=40000 | found ABCD | left"),
        ("a total that does not agree",
         "0001.001:A=2 0001.002:A=1 | totals A=3 | found A | left EX"),
        ("texts chosen",
         "0002.002:C=5 0096.001:C=700 | totals A=0 C=705 D=0 | found C | left"),
        ("authors left out by a file", "| totals  | found  | left A"),
        ("a lookup", "asked LEGW, chosen 0, after it 1"),
    ],
    # THE SEARCH SHARED BETWEEN PROCESSES: the order, the totals, and what is
    # said where an author could not be searched.
    "test-parallel.pl": [
        ("index, in the order of date",
         "0005:a 0005:b 0001:a 0001:b 0007:a 0007:b 0003:a 0003:b"
         " 0002:a 0002:b 0009:a 0009:b hits 12"),
        ("index, a warning in its place",
         "0005:a 0005:b 0001:a 0001:b 0007:a 0007:b"
         " 0003:a 0003:b 0002:a 0002:b 0009:a 0009:b hits 12 | warned 0007"),
        ("index, a worker killed",
         "0005:a 0005:b 0001:a 0001:b 0003:a 0003:b 0002:a 0002:b"
         " 0009:a 0009:b INCOMPLETE: not searched to the end: 0007 hits 10"
         " | ERROR: 0007 was not searched to the end: its process ended"),
        ("index, an error",
         "0005:a 0005:b 0001:a 0001:b"
         " INCOMPLETE: an error ended the search at 0007 died"),
        ("pattern, whole authors then chosen works",
         "0009:a 0009:b 0002:a 0002:b 0001:a 0001:b 0003:a 0003:b hits 8"),
        ("the program killed, its workers", "gone"),
    ],
}


def perl_of(path, name):
    """The Perl of the constant NAME, as the reader reads it."""
    s = open(path, encoding="utf-8").read()
    i = s.index(f"(defconst {name}\n")
    j = s.index('"', i)
    k, out = j + 1, []
    while s[k] != '"':
        if s[k] == "\\":
            out.append(s[k + 1])
            k += 2
        else:
            out.append(s[k])
            k += 1
    return "".join(out)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.dirname(here)
    env = dict(os.environ)
    files = []
    for variable, constant in (("CQ_HELPERS", "classicist-query--perl-helpers"),
                               ("CQ_GUARD", "classicist-query--perl-guard"),
                               ("CQ_PARALLEL", "classicist-query--perl-parallel")):
        with tempfile.NamedTemporaryFile("w", suffix=".pl", delete=False,
                                         encoding="utf-8") as f:
            f.write(perl_of(os.path.join(root, "classicist-query.el"), constant))
        env[variable] = f.name
        files.append(f.name)
    trouble = 0
    for test, wanted in EXPECTED.items():
        run = subprocess.run(["perl", os.path.join(root, "test", test)],
                             capture_output=True, text=True, env=env)
        if run.returncode != 0:
            print(f"   TROUBLE  {test} did not run:\n{run.stderr}")
            trouble += 1
            continue
        lines = run.stdout.splitlines()
        for title, answer in wanted:
            line = next((l for l in lines if l.startswith(title + " ")
                         and not any(len(t) > len(title) and l.startswith(t)
                                     for t, _ in wanted)), None)
            got = None
            if line is not None:
                got = re.sub(r"\s+\[.*\]$", "", line[len(title):]).strip()
            if got != answer:
                print(f"   TROUBLE  {test}: {title}\n"
                      f"            wanted {answer!r}, got {got!r}")
                trouble += 1
    for name in files:
        os.unlink(name)
    if trouble:
        print(f"\n   {trouble} wrong.  The Perl in classicist-query.el no longer"
              " finds what it should.")
        return 1
    n = sum(len(w) for w in EXPECTED.values())
    print(f"   the query's Perl finds what it should: {n} checks, "
          "both routes, shared between processes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
