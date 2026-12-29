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
}


def helpers(path):
    """The Perl of `classicist-query--perl-helpers', as the reader reads it."""
    s = open(path, encoding="utf-8").read()
    i = s.index("(defconst classicist-query--perl-helpers")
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
    perl = helpers(os.path.join(root, "classicist-query.el"))
    with tempfile.NamedTemporaryFile("w", suffix=".pl", delete=False,
                                     encoding="utf-8") as f:
        f.write(perl)
        name = f.name
    env = dict(os.environ, CQ_HELPERS=name)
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
            line = next((l for l in lines if l.startswith(title)), None)
            got = None
            if line is not None:
                got = re.sub(r"\s+\[.*\]$", "", line[len(title):]).strip()
            if got != answer:
                print(f"   TROUBLE  {test}: {title}\n"
                      f"            wanted {answer!r}, got {got!r}")
                trouble += 1
    os.unlink(name)
    if trouble:
        print(f"\n   {trouble} wrong.  The Perl in classicist-query.el no longer"
              " finds what it should.")
        return 1
    n = sum(len(w) for w in EXPECTED.values())
    print(f"   the query's Perl finds what it should: {n} queries, "
          "both routes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
