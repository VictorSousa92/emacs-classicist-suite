#!/usr/bin/env python3
r"""Tests for oseo-apparatus.py, on a page written for them.

    python3 tools/test-oseo-apparatus.py        (or: make oseo)

A SAVED OSEO PAGE IS SOMEBODY'S EDITION and stays out of the repository, so
the page here is built in the same shape -- line milestones carrying their
references, apparatus containers naming the milestone, sigla as
abbreviations -- with a few lines of Greek of its own.  What it checks was
learnt from the user's Statesman: the sigla `β' read as a lemma word, Latin
letters standing in for Greek, `om.' turned into an omicron, notes filed by a
page they do not name, and the reordering rules the user asked for.
"""
import importlib.util
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location(
    "oa", os.path.join(HERE, "..", "oseo-apparatus.py"))
oa = importlib.util.module_from_spec(spec)
spec.loader.exec_module(oa)


def page(lines, notes):
    """A page in OSEO's shape.  LINES are (MILESTONE, TEXT); NOTES are
    (MILESTONE, HTML OF THE NOTE)."""
    out = ['<html><body><div class="editors">A. Smith, B. Jones, '
           'and C. Brown (eds)</div><div class="div1">']
    for n, (ms, text) in enumerate(lines):
        out.append('<p><span sortable-milestone="%s" id="ms-%d" '
                   'class="lineMilestone"></span>'
                   '<span class="lineNumber intermediate">%d</span>'
                   '<span class="textNode lang-ell">%s</span>'
                   '<span class="textNode">\u200e</span></p>' % (ms, n, n, text))
    out.append('</div>')
    ids = {ms: n for n, (ms, _) in enumerate(lines)}
    for ms, html in notes:
        out.append('<div class="paratextContainer paradiamond legend-ms-%d">'
                   '<span class="legend note-legend"><a class="ed-text diamond '
                   'marker ">Critical Apparatus</a></span>'
                   '<div class="note"><div class="notep">%s</div></div></div>'
                   % (ids[ms], html))
    out.append('</body></html>')
    return "".join(out)


AB = '<abbr title="codex B"><b>β\u200e</b></abbr>'
T = '<abbr title="codex T">T</abbr>'
W = '<abbr title="codex W">W</abbr>'

LINES = [
    ("0257c0008-", "ἀλλὰ διαναπαύσωμεν αὐτόν"),
    ("0257c0009-", "καὶ τὸν νέον Σωκράτη"),
    ("0257d0001-", "ταῦτα πάντα λέγομεν"),
    ("0257d0002-", "οὐκ ἔστιν οὐδαμῶς"),
]
NOTES = [
    ("0257c0008-", "c 8 διαναπαύσωμεν\u200e %s%s: ἀναπαύσομεν\u200e %s"
     % (AB, T, W)),
    ("0257d0001-", "d 1 ταῦτα πάντα\u200e %s: om. %s" % (T, W)),
    ("0257d0002-", "d 2 οὐδαμῶς\u200e] οὐδαμοῦ %s" % W),
]


class Words(unittest.TestCase):

    def test_lookalikes_inside_greek(self):
        # a Latin o for omicron, inside a Greek word
        self.assertEqual([n for _, n in oa.words("τακτικo\u0300ν")],
                         ["τακτικον"])

    def test_latin_stays_latin(self):
        # `om.' must not become an omicron, nor `post' ρoστ
        self.assertEqual(oa.greekish("καὶ om. W post"), "καὶ om. W post")

    def test_speakers_left_out(self):
        self.assertEqual([n for _, n in oa.words("ΣΩ. οὐκ οἶδα")],
                         ["ουκ", "οιδα"])


class Lemma(unittest.TestCase):

    def pieces(self, html):
        p = oa.Page()
        p.feed(page(LINES, [("0257c0008-", html)]))
        return p.notes[0][1]

    def test_lemma_stops_at_the_siglum(self):
        # β is Greek, and is a siglum: the lemma is one word
        first, end, model = oa.lemma(self.pieces(NOTES[0][1]))
        self.assertEqual(first, ["διαναπαυσωμεν"])
        self.assertEqual(model, ":")

    def test_bracket_model(self):
        first, end, model = oa.lemma(self.pieces(NOTES[2][1]))
        self.assertEqual(first, ["ουδαμωσ"])
        self.assertEqual(model, "]")

    def test_range(self):
        first, end, _ = oa.lemma(self.pieces("a 7 καὶ-8 ἀκηκόαμεν Procl."))
        self.assertEqual(first, ["και"])
        self.assertEqual(end, (None, None, 8, "ἀκηκόαμεν"))

    def test_split_top_keeps_parentheses(self):
        self.assertEqual(oa.split_top("a W (b: c): d", ":"),
                         ["a W (b: c)", "d"])


def B(*ws):
    return (list(ws), [oa.norm(w) for w in ws])


class Against(unittest.TestCase):
    """The rules the user gave, and the omissions in this OCT's own forms."""

    def check(self, note, burnet, want):
        self.assertEqual(oa.against(note, burnet, "Burnet", "Duke et al."),
                         want)

    def test_variant(self):
        self.check("διαναπαύσωμεν βT: ἀναπαύσομεν W", B("ἀναπαύσομεν"),
                   "ἀναπαύσομεν W Burnet: διαναπαύσωμεν βT Duke et al.")

    def test_neither(self):
        self.check("διαναπαύσωμεν βT: ἀναπαύσομεν W", B("ἄλλως"),
                   "ἄλλως Burnet: διαναπαύσωμεν βT Duke et al.: ἀναπαύσομεν W")

    def test_omits_joining_an_om(self):
        self.check("ταῦτα πάντα βT: om. W", B(),
                   "ταῦτα πάντα βT Duke et al.: om. W Burnet")

    def test_omits_with_no_om(self):
        self.check("διαναπαύσωμεν βT: ἀναπαύσομεν W", B(),
                   "διαναπαύσωμεν βT Duke et al.: ἀναπαύσομεν W: om. Burnet")

    def test_inline_om(self):
        self.check("ταῦτα πάντα om. W", B(), "ταῦτα πάντα om. W Burnet")

    def test_inline_om_read_otherwise(self):
        self.check("ταῦτα πάντα om. W", B("ταῦτα"),
                   "ταῦτα Burnet: ταῦτα πάντα Duke et al.: om. W")

    def test_bracket_variant(self):
        self.check("διαναπαύσωμεν] ἀναπαύσομεν W", B("ἀναπαύσομεν"),
                   "ἀναπαύσομεν W Burnet] διαναπαύσωμεν cett. Duke et al.")

    def test_bracket_neither(self):
        self.check("διαναπαύσωμεν] ἀναπαύσομεν W", B("ἄλλως"),
                   "ἄλλως Burnet] διαναπαύσωμεν cett. Duke et al.: "
                   "ἀναπαύσομεν W")

    def test_bracket_omits(self):
        self.check("διαναπαύσωμεν] om. W", B(), "διαναπαύσωμεν] om. W Burnet")

    def test_agrees(self):
        self.check("διαναπαύσωμεν βT: ἀναπαύσομεν W", None, None)

    def test_departures(self):
        self.assertEqual(oa.departure_text("ταῦτα", None, "καὶ", "Burnet",
                                           "Duke et al."),
                         "ταῦτα om. Burnet")
        self.assertEqual(oa.departure_text(None, "δήπου", "καὶ", "Burnet",
                                           "Duke et al."),
                         "post καὶ add. δήπου Burnet")
        self.assertEqual(oa.departure_text("ταῦτα", "τοῦτο", "καὶ", "Burnet",
                                           "Duke et al."),
                         "τοῦτο Burnet: ταῦτα Duke et al.")


class Whole(unittest.TestCase):
    """The page and a TLG that breaks lines differently and reads otherwise."""

    def run_tool(self, tlg_rows):
        d = tempfile.mkdtemp()
        html = os.path.join(d, "page.html")
        tsv = os.path.join(d, "tlg.tsv")
        out = os.path.join(d, "store.eld")
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(LINES, NOTES))
        with open(tsv, "w", encoding="utf-8") as f:
            for cit, text in tlg_rows:
                f.write("%s\t%s\n" % (cit, text))
        import contextlib
        import io
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main([html, "--corpus", "tlg", "--author", "0059", "--work",
                     "008", "--tlg", tsv, "--tlg-editor", "Burnet", "--out",
                     out])
        with open(out, encoding="utf-8") as f:
            return f.read()

    def test_placed_by_lemma_and_read_against(self):
        store = self.run_tool([
            # the TLG breaks c 8 a word later, so αὐτόν is on c 9 -- and it
            # reads ἀναπαύσομεν, omits ταῦτα πάντα, and prints οὐδαμοῦ
            ("257.c.8", "ἀλλὰ ἀναπαύσομεν"),
            ("257.c.9", "αὐτόν καὶ τὸν νέον Σωκράτη"),
            ("257.d.1", "λέγομεν"),
            ("257.d.2", "οὐκ ἔστιν οὐδαμοῦ"),
        ])
        self.assertIn(':short nil', store)
        self.assertIn('"ἀναπαύσομεν W Burnet: διαναπαύσωμεν βT Smith et al."',
                      store)
        self.assertIn('"ταῦτα πάντα T Smith et al.: om. W Burnet"', store)
        self.assertIn('"οὐδαμοῦ W Burnet] οὐδαμῶς cett. Smith et al."', store)
        # the notes' readings are departures, and covered by them
        self.assertNotIn(":covered nil", store)
        # the sigla's meanings kept
        self.assertIn('("T" . "codex T")', store)

    def test_omitting_part_of_a_lemma(self):
        # Burnet keeps ταῦτα and drops πάντα: over the lemma he reads ταῦτα,
        # which is neither the lemma nor W's omission
        store = self.run_tool([
            ("257.c.8", "ἀλλὰ διαναπαύσωμεν αὐτόν"),
            ("257.c.9", "καὶ τὸν νέον Σωκράτη"),
            ("257.d.1", "ταῦτα λέγομεν"),
            ("257.d.2", "οὐκ ἔστιν οὐδαμῶς"),
        ])
        self.assertIn('"ταῦτα Burnet: ταῦτα πάντα T Smith et al.: om. W"',
                      store)

    def test_a_departure_with_no_note(self):
        store = self.run_tool([
            ("257.c.8", "ἀλλὰ διαναπαύσωμεν αὐτόν"),
            ("257.c.9", "καὶ τὸν παλαιὸν Σωκράτη"),
            ("257.d.1", "ταῦτα πάντα λέγομεν"),
            ("257.d.2", "οὐκ ἔστιν οὐδαμῶς"),
        ])
        self.assertIn('"παλαιὸν Burnet: νέον Smith et al."', store)
        self.assertIn(":covered nil", store)
        self.assertIn(":against nil", store)   # notes Burnet agrees with


if __name__ == "__main__":
    unittest.main(verbosity=1)
