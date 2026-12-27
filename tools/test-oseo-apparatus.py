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
import json
import os
import re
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


class Texts(unittest.TestCase):

    def test_elision_with_or_without_a_space(self):
        # δ’ἡμῖν and δ' ἡμῖν are one text, not a variant
        self.assertEqual([n for _, n in oa.words("δ’ἡμῖν")],
                         [n for _, n in oa.words("δ' ἡμῖν")])

    def test_hyphen_joined_on_its_first_line(self):
        lines = oa.join_hyphens([((257, "a", 1), "τῆς Θεαιτήτου γνωρί-"),
                                 ((257, "a", 2), "σεως, ἅμα καὶ")])
        self.assertEqual(lines[0][1], "τῆς Θεαιτήτου γνωρίσεως,")
        self.assertEqual(lines[1][1], "ἅμα καὶ")

    def test_the_octs_hyphen_behind_an_invisible_mark(self):
        # the page writes `ἀκη-' then a left-to-right mark and a space: the
        # hyphen was not at the end of the line, and 411 words were two
        lines = oa.join_hyphens([((263, "b", 3), "ὡρισμένον ἀκη-\u200e "),
                                 ((263, "b", 4), "κοέναι\u200e.")])
        self.assertEqual(lines[0][1], "ὡρισμένον ἀκηκοέναι.")
        self.assertEqual(lines[1][1], "")

    def test_a_dash_is_not_a_hyphen(self):
        lines = oa.join_hyphens([((263, "b", 3), "ἀλλὰ —"),
                                 ((263, "b", 4), "τί δέ;")])
        self.assertEqual(lines[1][1], "τί δέ;")

    def test_a_level_more_is_cut_back(self):
        # from 266 on the Statesman came as 127.268.e.6: four levels for three
        rows = [((268, "e", 5), "a"), ((268, "e", 6), "b"),
                ((127, 268, "e", 6), "c"), ((127, 269, "a", 1), "d")]
        rows[1] = ((268, "e", 4), "b")
        out, cut = oa.trim_levels(rows)
        self.assertEqual(cut, 2)
        self.assertEqual([k for k, _ in out],
                         [(268, "e", 5), (268, "e", 4), (268, "e", 6),
                          (269, "a", 1)])

    def test_a_level_more_on_most_lines(self):
        # the extra level ran from 266 to the end: most lines had four, and
        # cut to the majority's length nothing was cut.  The OCT's three.
        rows = [((265, "d", 10), "a")] + [
            ((127, 266 + k, "a", 1), "b") for k in range(5)]
        out, cut = oa.trim_levels(rows, 3)
        self.assertEqual(cut, 5)
        self.assertTrue(all(len(k) == 3 for k, _ in out))
        # and the majority alone would have cut nothing, which was the fault
        self.assertEqual(oa.trim_levels(rows)[1], 0)

    def test_brackets_are_marked(self):
        got = oa.words_marked("Τάχα δέ [γε], ὦ Σώκρατες", [0, 0])
        self.assertEqual([(w, br) for w, _, br in got],
                         [("Τάχα", False), ("δέ", False), ("γε", True),
                          ("ὦ", False), ("Σώκρατες", False)])
        # the TLG's speakers are in braces, and bracket nothing
        got = oa.words_marked("{ΝΕ. ΣΩ.} Λέγοις ἄν.", [0, 0])
        self.assertEqual([(w, br) for w, _, br in got],
                         [("Λέγοις", False), ("ἄν", False)])
        # a bracket carried over a line
        state = [0, 0]
        oa.words_marked("καὶ {τοῦτο", state)
        got = oa.words_marked("μὲν} ἔστι", state)
        self.assertEqual([br for _, _, br in got], [True, False])

    def test_a_neighbour_named_with_its_occurrence(self):
        al = oa.Aligned([((257, "a", 1), "καὶ σὺ καὶ ἐγώ")], [])
        self.assertEqual(al.word_on_line(2, (257, "a", 1)), "καὶ2")
        self.assertEqual(al.word_on_line(1, (257, "a", 1)), "σὺ")
        self.assertIsNone(al.word_on_line(1, (257, "a", 2)))


class Typos(unittest.TestCase):

    FORMS = {oa.norm(w) for w in
             ["ἀλλὰ", "διαναπαύσωμεν", "αὐτόν", "σοφώτατον", "ἔστιν"]}

    def candidates(self, oct_text, tlg_text, lemmata=None):
        al = oa.Aligned([((257, "c", 8), oct_text)],
                        [((257, "c", 7), tlg_text)])
        return oa.typo_candidates(al, self.FORMS, lemmata or {})

    def test_a_nonsense_word_is_asked_about(self):
        found = self.candidates("ἀλλὰ Διαναπαύσωμζν αὐτόν",
                                "ἀλλὰ Διαναπαύσωμεν αὐτόν")
        self.assertEqual(len(found), 1)
        self.assertEqual(found[0]["printed"], "Διαναπαύσωμζν")
        self.assertEqual(found[0]["suggest"], "Διαναπαύσωμεν")

    def test_the_lemma_gives_the_spelling_and_the_capital_is_kept(self):
        found = self.candidates(
            "ἀλλὰ Διαναπαύσωμζν αὐτόν", "ἀλλὰ Διαναπαύσωμεν αὐτόν",
            {(257, "c", 8): [("διαναπαύσωμεν", oa.norm("διαναπαύσωμεν"))]})
        self.assertEqual(found[0]["suggest"], "Διαναπαύσωμεν")
        self.assertEqual(found[0]["lemma"], "διαναπαύσωμεν")

    def test_two_letters_wrong_in_a_short_word(self):
        # μσζτὰ for μετὰ: an epsilon become sigma-zeta, which a ratio missed
        forms = {oa.norm(w) for w in ["ἀλλὰ", "μετὰ"]}
        al = oa.Aligned([((258, "b", 2), "ἀλλὰ μσζτὰ")],
                        [((258, "b", 2), "ἀλλὰ μετὰ")])
        found = oa.typo_candidates(al, forms, {})
        self.assertEqual([c["printed"] for c in found], ["μσζτὰ"])
        self.assertEqual(found[0]["suggest"], "μετὰ")

    def test_a_typo_that_split_a_word(self):
        # two OCT words against one of Burnet's: the aligner pairs no words,
        # and each unattested one is compared with the nearest
        forms = {oa.norm(w) for w in ["ἀλλὰ", "ἀκηκοέναι"]}
        al = oa.Aligned([((263, "b", 3), "ἀλλὰ ἀκηκο ζναι")],
                        [((263, "b", 3), "ἀλλὰ ἀκηκοέναι")])
        found = oa.typo_candidates(al, forms, {})
        self.assertEqual([(c["printed"], c["suggest"], c["why"])
                          for c in found],
                         [("ἀκηκο ζναι", "ἀκηκοέναι", "split")])

    def test_a_typo_that_merged_two_words(self):
        forms = {oa.norm(w) for w in ["ἀλλὰ", "μετὰ", "ταῦτα"]}
        al = oa.Aligned([((263, "b", 3), "ἀλλὰ μετὰταῦτα")],
                        [((263, "b", 3), "ἀλλὰ μετὰ ταῦτα")])
        found = oa.typo_candidates(al, forms, {})
        self.assertEqual([(c["printed"], c["suggest"], c["why"])
                          for c in found],
                         [("μετὰταῦτα", "μετὰ ταῦτα", "merged")])

    def test_a_typo_beside_a_word_burnet_adds(self):
        # 309b6: the OCT prints τεινοὺεας and Burnet δὲ τεινούσας.  One edit
        # from τεινούσας alone; as a merge it brought Burnet's δὲ into the
        # OCT.  The correction is the word, and δὲ stays a departure.
        forms = {oa.norm(w) for w in ["ἐναντία", "δὲ", "τεινούσας"]}
        al = oa.Aligned([((309, "b", 6), "ἐναντία τεινοὺεας")],
                        [((309, "b", 6), "ἐναντία δὲ τεινούσας")])
        found = oa.typo_candidates(al, forms, {})
        self.assertEqual([(c["printed"], c["suggest"]) for c in found],
                         [("τεινοὺεας", "τεινούσας")])

    def test_a_division_both_editions_could_print(self):
        # ὅ τι and ὅτι are both Greek: no typo, nothing asked
        forms = {oa.norm(w) for w in ["ἀλλὰ", "ὅ", "τι", "ὅτι"]}
        al = oa.Aligned([((263, "b", 3), "ἀλλὰ ὅ τι")],
                        [((263, "b", 3), "ἀλλὰ ὅτι")])
        self.assertEqual(oa.typo_candidates(al, forms, {}), [])

    def test_edits(self):
        self.assertEqual(oa.edits("μσζτα", "μετα"), 2)
        self.assertEqual(oa.edits("ψνχη", "ψυχη"), 1)
        self.assertTrue(oa.near("μσζτα", "μετα"))
        self.assertFalse(oa.near("ταυτα", "εκεινο"))

    def test_a_real_variant_is_not_a_typo(self):
        # both attested: a reading, for the apparatus, not a typo
        self.assertEqual(self.candidates("ἀλλὰ σοφώτατον", "ἀλλὰ ἔστιν"), [])

    def test_a_rare_word_burnet_prints_too(self):
        # unattested, but where the TLG agrees nothing is asked
        self.assertEqual(self.candidates("ἀλλὰ ἀκρογωνιαῖον",
                                         "ἀλλὰ ἀκρογωνιαῖον"), [])

    def test_confusions_learnt_from_the_answers(self):
        answers = [{"cite": "278c.8", "printed": "ψνχὴ", "as": "ψυχὴ"},
                   {"cite": "258a.7", "printed": "ἀκούζις", "as": "ἀκούεις"},
                   {"cite": "263d.1", "printed": "πονομάζειν",
                    "as": "ἐπονομάζειν"},        # a letter lost: no pair
                   {"cite": "300a.1", "printed": "λόγος", "as": None}]
        self.assertEqual(oa.confusions(answers), {("ν", "υ"), ("ζ", "ε")})

    def test_a_typo_that_made_a_real_word(self):
        # both attested, which the forms cannot judge: asked, because the
        # OCT's word is Burnet's with a letter this text confuses
        # both declared attested here, as a real-word typo would be
        forms = {oa.norm(w) for w in ["ἀλλὰ", "ἄνεν", "ἄνευ"]}
        al = oa.Aligned([((257, "c", 8), "ἀλλὰ ἄνεν")],
                        [((257, "c", 7), "ἀλλὰ ἄνευ")])
        self.assertEqual(oa.typo_candidates(al, forms, {}), [])
        found = oa.typo_candidates(al, forms, {}, {("ν", "υ")})
        self.assertEqual([c["printed"] for c in found], ["ἄνεν"])
        self.assertEqual(found[0]["why"], "attested")

    def test_a_correction_where_the_text_has_a_latin_letter(self):
        # 258b2 prints μsζτὰ with a Latin s: the question showed μσζτὰ, the
        # answer named it so, and the correction must still be made
        unapplied = []
        lines = oa.apply_corrections(
            [((258, "b", 2), "τὸ μsζτὰ ταῦτα")],
            [{"cite": "258b.2", "printed": "μσζτὰ", "as": "μετὰ"}],
            unapplied)
        self.assertEqual(lines[0][1], "τὸ μετὰ ταῦτα")
        self.assertEqual(unapplied, [])

    def test_an_answer_that_matches_nothing_is_said(self):
        unapplied = []
        oa.apply_corrections([((258, "b", 2), "τὸ μετὰ ταῦτα")],
                             [{"cite": "258b.3", "printed": "ψνχὴ",
                               "as": "ψυχὴ"},
                              {"cite": "258b.2", "printed": "ἄνεν",
                               "as": "ἄνευ"}],
                             unapplied)
        self.assertEqual(sorted(unapplied),
                         [("258b.2", "ἄνεν"), ("258b.3", "ψνχὴ")])

    def test_a_correction_does_not_bring_punctuation(self):
        # two answers came with Burnet's raised dot, U+0387
        lines = oa.apply_corrections(
            [((303, "d", 10), "οἱ δημιονργοί\u0387 ἔπειτα")],
            [{"cite": "303d.10", "printed": "δημιονργοί",
              "as": "δημιουργοί\u0387"}])
        self.assertEqual(lines[0][1], "οἱ δημιουργοί\u0387 ἔπειτα")

    def test_the_raised_dot_is_not_a_letter(self):
        self.assertEqual([w for w, _ in oa.words("δημιουργοί\u0387 ἔπειτα")],
                         ["δημιουργοί", "ἔπειτα"])

    def test_corrections_made_and_kept(self):
        lines = oa.apply_corrections(
            [((257, "c", 8), "ἀλλὰ Διαναπαύσωμζν αὐτόν")],
            [{"cite": "257c.8", "printed": "Διαναπαύσωμζν",
              "as": "Διαναπαύσωμεν"}])
        self.assertEqual(lines[0][1], "ἀλλὰ Διαναπαύσωμεν αὐτόν")
        kept = oa.apply_corrections(
            [((257, "c", 8), "ἀλλὰ Διαναπαύσωμζν αὐτόν")],
            [{"cite": "257c.8", "printed": "Διαναπαύσωμζν", "as": None}])
        self.assertEqual(kept[0][1], "ἀλλὰ Διαναπαύσωμζν αὐτόν")


class Strays(unittest.TestCase):
    """Another work's notes, filed under a Stephanus reference both share."""

    LINES = [((265, "d", 5), "ἀλλὰ τί δή"),
             ((265, "d", 6), "Ταύτην τοίνυν καταθραύσαντες τὸ γιγνόμενον"),
             ((265, "d", 7), "αὐτῷ πειρώμεθα ἀποδοῦναι")]

    def strays_of(self, texts):
        # NOT `run', which is unittest's own method for running a test
        notes = [("m", [(x, False)]) for x in texts]
        return oa.strays(notes, {"m": "0265d0006-"}, self.LINES)

    def test_the_sophists_set_under_a_repeated_reference(self):
        left_out, ask = self.strays_of([
            "d 6 (ἂν) add. Burnet",
            "δοξαζόντων βTW Stob.: δοξασόντων Baumann",
            "d 6 γιγνόμενον par. 1811 sv: κινούμενον βTW"])
        self.assertEqual(left_out, {0, 1})
        self.assertEqual(ask, [])

    def test_testimonia_under_a_repeated_reference_kept(self):
        # the testimonia repeat references too; their words decide
        left_out, _ = self.strays_of([
            "d 6 γιγνόμενον par. 1811 sv: κινούμενον βTW",
            "265 d 6 Ταύτην–d 7 ἀποδοῦναι Procl."])
        self.assertEqual(left_out, set())

    def test_no_greek_is_not_judged(self):
        left_out, ask = self.strays_of(["d 6 γιγνόμενον βTW", "d 6 transp. Praechter"])
        self.assertEqual((left_out, ask), (set(), []))

    def test_a_note_filed_a_page_late_is_no_stray(self):
        # μεθιῶμεν of 282c7 filed under 283c7: misfiled, not another work's
        lines = [((282, "c", 7), "περὶ τὰς διατριβὰς μεθιῶμεν"),
                 ((283, "c", 7), "Οὐκοῦν χρή.")]
        notes = [("m", [("c 7 μεθιῶμεν Hermann: μετίωμεν βTW", False)])]
        left_out, ask = oa.strays(notes, {"m": "0283c0007-"}, lines)
        self.assertEqual((left_out, ask), (set(), []))

    def test_a_conjecture_is_no_stray(self):
        _, ask = self.strays_of(["d 6 an ὑπηρεσίαν? Campbell"])
        self.assertEqual(ask, [])

    def test_a_lone_stray_is_asked_about(self):
        _, ask = self.strays_of(["d 6 θαυμαστοποιικὸν βTW: vide ad 224 a 4"])
        self.assertEqual(ask, [0])


class Variants(unittest.TestCase):
    """A note that prints only a reading and its witness."""

    def test_what_a_variant_only_note_is(self):
        self.assertEqual(oa.variant_only("ἀκηκόαμεν πολλῶν W"),
                         ["ἀκηκόαμεν", "πολλῶν"])
        self.assertIsNone(oa.variant_only("δὴ T: δὲ βW"))
        self.assertIsNone(oa.variant_only("ἔτι om. T"))
        self.assertIsNone(oa.variant_only("lacunam susp. Schleiermacher"))

    def find(self, tlg, reading):
        al = oa.Aligned([], tlg)
        span = al.find_variant(tlg[0][0], [oa.norm(w) for w in reading])
        return span and " ".join(w for w, _, _ in al.b[span[0]:span[1]])

    def test_found_a_page_late_and_elided(self):
        al = oa.Aligned([((282, "c", 7), "περὶ τὰς διατριβὰς μεθιῶμεν"),
                         ((297, "c", 1), "τὰς δʼ")], [])
        # filed under 283c7, found on 282c7
        self.assertIsNotNone(al.find((283, "c", 7), [oa.norm("μεθιῶμεν")]))
        # δὲ, the text's δʼ
        self.assertIsNotNone(al.find((297, "c", 1), [oa.norm("δὲ")]))

    def test_a_long_lemma_by_its_first_word(self):
        # 311c3: the OCT brackets out the rest
        al = oa.Aligned([((311, "c", 3), "ἄριστον ἀποτελέσασα, τούς τʼ")], [])
        i = al.find((311, "c", 3), [oa.norm(w) for w in
                                    "ἀποτελέσασα ὥστε εἶναι κοινόν".split()])
        self.assertIsNotNone(i)
        self.assertTrue(al.partial)

    def test_a_word_glued_to_its_sigla(self):
        # `τότ'TW' is the lemma τότ' and the sigla TW, without a space
        self.assertEqual(oa.reading("τότ'TW")[0], [oa.norm("τότ'")])
        self.assertFalse(oa.lost_lemma("τότ'TW: τοῦτ'β"))
        self.assertTrue(oa.lost_lemma("βTW: εἶναι Ast"))

    def test_a_siglum_the_page_did_not_mark(self):
        # 259e5: the β is bare text, not an abbreviation
        oa.GREEK_SIGLA.update({"β"})
        pieces = [("e 5 γνούσῃ\u200e ", False), ("β\u200e,", False),
                  (" corr. vel ", False), ("T", True)]
        self.assertEqual(oa.lemma(pieces)[0], [oa.norm("γνούσῃ")])

    def test_run_together_after_the_colon(self):
        # Ross: a note on τῷ ἐλαχίστῳ and one on μετρεῖται (983a17), the
        # second printed inside the first's reading
        self.assertEqual(
            oa.split_entries("17 τῷ ἐλαχίστῳ Ab γρ. E Al.: τῶν οὐκ ἐλαχίστων "
                             "E Asc.c μετρῆται Ab"),
            ["17 τῷ ἐλαχίστῳ Ab γρ. E Al.: τῶν οὐκ ἐλαχίστων E Asc.c",
             "μετρῆται Ab"])
        # a line of its own, 988b1 and b2
        self.assertEqual(oa.split_entries("ὕλη Ab 2 τὸ ἓν Bonitz: τὰ ἐν codd. Al."),
                         ["ὕλη Ab", "2 τὸ ἓν Bonitz: τὰ ἐν codd. Al."])
        # a siglum run on to its colon is the same entry (EN 1128b33)
        self.assertEqual(oa.split_entries("33. τὰ τοιαῦτα Kb Γ:ταῦτα Lb Mb"),
                         ["33. τὰ τοιαῦτα Kb Γ:ταῦτα Lb Mb"])
        # capitals are manuscripts, though `AD' spells Latin (Rep. 340e7)
        self.assertEqual(oa.split_entries("e7 οὖν om. F νῦν δὴ AD: νῦν F"),
                         ["e7 οὖν om. F", "νῦν δὴ AD: νῦν F"])

    def test_one_note_however_it_runs_on(self):
        for one in [
                # one more reading after a comma (1001a1)
                "1001a 1 post ἑτέρας add. λέγειν Ab, λέγει J2",
                # the editor's comment quoting Greek (Jaeger)
                "33 ὅσαι Π Alp: ὅσα Ab sscr. E γρ edd.; ὅσαι tenendum est",
                "ἐνόντα Alc recc.; οἱ λόγοι intellege; cf. 1035a22",
                "τοῦ scripsi; τὸ codd. pendet a τῷ μὴ προσκατηγορεῖσθαι",
                # a reference, not a note (Thucydides, Slings)
                "περὶ] παρὰ Arist. Ἀθ. Πολ. 18. 3 (nisi ad vi. 57. 3 spectat)",
                "d6 ἐκ– d7 πέτρας Od. τ 163",
                "c6 δεχοίμεθα Apc, κατα- punctis deleto"]:
            self.assertEqual(oa.split_entries(one), [one])
        # but a `;' can end one of Ross's notes (1045b19)
        self.assertEqual(len(oa.split_entries(
            "19 ἕν om. EJΓ; ἓν καὶ γρ. E: τὸ μὲν Casaubon: ἕν, τὸ μὲν ci. Bonitz")), 2)

    def test_sigla_are_not_unglued(self):
        # βT is two sigla; τότ'TW a lemma and its sigla
        oa.GREEK_SIGLA.update({"β"})
        self.assertEqual(oa.unglue("διαφυγὴν βT"), "διαφυγὴν βT")
        self.assertEqual(oa.unglue("τότ'TW"), "τότ' TW")

    def test_two_notes_run_together(self):
        oa.GREEK_SIGLA.update({"β"})
        self.assertEqual(
            oa.split_entries("d 9 τινὰ ἐν αὐτῇ W διαφυὴν W: διαφυγὴν βT"),
            ["d 9 τινὰ ἐν αὐτῇ W", "διαφυὴν W: διαφυγὴν βT"])
        # Latin between the sigla and the Greek: one entry
        for one in ["d 10 ἂν om. W, qui mox κατανοήσομεν scripsit",
                    "συναιτίας β TW Π2, sed συναιτίους Π2sv",
                    "θαυμαστοποιικὸν βTW (-ποιηκὸν β): vide ad 224 a 4"]:
            self.assertEqual(oa.split_entries(one), [one])

    def test_a_transposition(self):
        self.assertEqual(self.find([((269, "a", 8), "πολλῶν ἀκηκόαμεν.")],
                                   ["ἀκηκόαμεν", "πολλῶν"]),
                         "πολλῶν ἀκηκόαμεν")

    def test_a_word_left_out(self):
        self.assertEqual(self.find([((278, "e", 4), "Οὐκοῦν ταῦτα εἰ ταύτῃ "
                                    "πέφυκεν")], ["ταῦτα", "ταύτῃ"]),
                         "ταῦτα εἰ ταύτῃ")

    def test_both_words_of_a_short_reading(self):
        # δίχα ἡμᾶς found ἔοικεν ἡμᾶς on one shared word
        tlg = [((265, "e", 10), "ὡς ἔοικεν,"),
               ((265, "e", 11), "ἡμᾶς δίχα διαστέλλειν.")]
        al = oa.Aligned([], tlg)
        span = al.find_variant((265, "e", 10), [oa.norm("δίχα"),
                                                oa.norm("ἡμᾶς")])
        self.assertEqual(" ".join(w for w, _, _ in al.b[span[0]:span[1]]),
                         "ἡμᾶς δίχα")


class Transpositions(unittest.TestCase):

    def keys(self, *ks):
        return [(k, "x") for k in ks]

    def test_lines_moved_up(self):
        # the Statesman's OCT: b5, b6, then Robinson's d4-6, then b7
        got = oa.transposed_blocks(self.keys(
            (259, "b", 5), (259, "b", 6), (259, "d", 4), (259, "d", 5),
            (259, "d", 6), (259, "b", 7), (259, "b", 8)))
        self.assertEqual(got, [([(259, "d", 4), (259, "d", 5), (259, "d", 6)],
                                (259, "b", 6))])

    def test_lines_moved_down(self):
        # b6-7 printed after b9: the shorter run is the one moved
        got = oa.transposed_blocks(self.keys(
            (259, "b", 5), (259, "b", 8), (259, "b", 9), (259, "b", 6),
            (259, "b", 7), (259, "c", 1), (259, "c", 2), (259, "c", 3)))
        self.assertEqual(len(got), 1)
        self.assertEqual(len(got[0][0]), 2)

    def test_a_number_used_twice_is_a_misprint(self):
        # Laws 8: 858a8 printed `858a1', after a7 -- not a moved line
        lines = self.keys((858, "a", 1), (858, "a", 7), (858, "a", 8),
                          (858, "a", 1), (858, "b", 1))
        fixed, renumbered = oa.renumber_repeats(lines)
        self.assertEqual([k for k, _ in fixed][3], (858, "a", 9))
        self.assertEqual(renumbered, [((858, "a", 1), (858, "a", 9))])
        self.assertEqual(oa.transposed_blocks(fixed), [])
        # a real transposition uses its numbers once, and is untouched
        moved = self.keys((259, "b", 6), (259, "d", 4), (259, "d", 5),
                          (259, "b", 7))
        self.assertEqual(oa.renumber_repeats(moved)[1], [])

    def test_no_transposition(self):
        self.assertEqual(oa.transposed_blocks(self.keys(
            (259, "b", 5), (259, "b", 6), (259, "b", 7))), [])

    def test_the_passage_stated_once_where_burnet_prints_it(self):
        d = tempfile.mkdtemp()
        html, tsv = os.path.join(d, "p.html"), os.path.join(d, "t.tsv")
        out = os.path.join(d, "s.eld")
        lines = [("0259b0006-", "Δίκαιον γοῦν."),
                 ("0259d0004-", "Τὴν ἄρα πολιτικὴν καὶ βασιλικὴν"),
                 ("0259d0005-", "εἰς ταὐτὸν πάντα ταῦτα συνθήσομεν;"),
                 ("0259b0007-", "Καὶ μὴν οἰκονόμος γε")]
        notes = [("0259d0004-", "d 4–6 hic reposuit Robinson"),
                 ("0259d0004-", "d 4 τὴν ἄρα %s%s%s: τί ἆρα D" % (AB, T, W))]
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, notes))
        with open(tsv, "w", encoding="utf-8") as f:
            f.write("259.b.6\tΔίκαιον γοῦν.\n"
                    "259.b.7\tΚαὶ μὴν οἰκονόμος γε\n"
                    "259.d.4\tΤὴν ἄρα πολιτικὴν καὶ βασιλικὴν\n"
                    "259.d.5\tεἰς ταὐτὸν πάντα ταῦτα συνθήσομεν;\n")
        import contextlib, io
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main([html, "--corpus", "tlg", "--author", "0059", "--work",
                     "008", "--tlg", tsv, "--tlg-editor", "Burnet",
                     "--out", out])
        with open(out, encoding="utf-8") as f:
            store = f.read()
        # the moved lines' notes where Burnet prints the words
        self.assertIn(':cite "259d.4"', store)
        self.assertNotIn("om. Burnet", store)
        self.assertNotIn("om. Duke", store)
        # stated once, at Burnet's place, with who moved it; a pointer at b6
        self.assertIn("hic Burnet: post b 6 γοῦν transp. Robinson, ", store)
        self.assertIn("hic transp. Robinson, ", store)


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
        # BY ITS NEIGHBOUR, the user's form: `τε om. Burnet' did not say
        # where on the line the word was
        self.assertEqual(oa.departure_text("ταῦτα", None, "καὶ", "Burnet",
                                           "Duke et al."),
                         "post καὶ add. ταῦτα Duke et al.: om. Burnet")
        self.assertEqual(oa.departure_text(None, "δήπου", "καὶ", "Burnet",
                                           "Duke et al."),
                         "post καὶ add. δήπου Burnet: om. Duke et al.")
        # at the head of a line, by the word after
        self.assertEqual(oa.departure_text("τε", None, None, "Burnet",
                                           "Duke et al.", after="χάριν"),
                         "ante χάριν add. τε Duke et al.: om. Burnet")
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

    def test_typos_listed_then_answered(self):
        d = tempfile.mkdtemp()
        html = os.path.join(d, "page.html")
        tsv = os.path.join(d, "tlg.tsv")
        forms = os.path.join(d, "greek-analyses.txt")
        corr = os.path.join(d, "corrections.json")
        lines = [("0257c0008-", "ἀλλὰ διαναπαύσωμζν αὐτόν")] + LINES[1:]
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, NOTES))
        with open(tsv, "w", encoding="utf-8") as f:
            f.write("257.c.8\tἀλλὰ διαναπαύσωμεν αὐτόν\n"
                    "257.c.9\tκαὶ τὸν νέον Σωκράτη\n"
                    "257.d.1\tταῦτα πάντα λέγομεν\n"
                    "257.d.2\tοὐκ ἔστιν οὐδαμῶς\n")
        with open(forms, "w", encoding="utf-8") as f:
            # beta code, as Diogenes' list keys it
            f.write("a)lla/\t{1 9 a)lla/}\ndianapau/swmen\t{2 9 x}\n"
                    "au)to/n\t{3 9 x}\n")
        import contextlib
        import io
        import json
        args = [html, "--corpus", "tlg", "--author", "0059", "--work", "008",
                "--tlg", tsv, "--tlg-editor", "Burnet", "--forms", forms,
                "--corrections", corr]
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            oa.main(args + ["--out", os.path.join(d, "x"), "--list-typos"])
        found = json.loads(buf.getvalue())
        self.assertEqual([c["printed"] for c in found], ["διαναπαύσωμζν"])
        self.assertEqual(found[0]["suggest"], "διαναπαύσωμεν")
        # answered: asked no more, and the departure it made is gone
        with open(corr, "w", encoding="utf-8") as f:
            json.dump([{"cite": "257c.8", "printed": "διαναπαύσωμζν",
                        "as": "διαναπαύσωμεν"}], f)
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            oa.main(args + ["--out", os.path.join(d, "x"), "--list-typos"])
        self.assertEqual(json.loads(buf.getvalue()), [])
        out = os.path.join(d, "store.eld")
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main(args + ["--out", out])
        with open(out, encoding="utf-8") as f:
            store = f.read()
        self.assertNotIn("διαναπαύσωμζν", store.split(":departures")[1])

    def test_every_tlg_line_with_a_level_more(self):
        # what Diogenes sent from 266 to the end, here on every line
        store = self.run_tool([
            ("127.257.c.8", "ἀλλὰ ἀναπαύσομεν"),
            ("127.257.c.9", "αὐτόν καὶ τὸν νέον Σωκράτη"),
            ("127.257.d.1", "λέγομεν"),
            ("127.257.d.2", "οὐκ ἔστιν οὐδαμοῦ"),
        ])
        self.assertNotIn('"127.', store)
        self.assertIn(':cite "257c.8"', store)

    def test_a_lost_lemma_given_by_the_reader(self):
        # the page prints `e 10 βTW: εἶναι Ast'; the print has δεῖν
        d = tempfile.mkdtemp()
        html, tsv = os.path.join(d, "p.html"), os.path.join(d, "t.tsv")
        corr, out = os.path.join(d, "c.json"), os.path.join(d, "s.eld")
        lines = [("0283e0010-", "ἀλλὰ δεῖν ποιεῖν")]
        notes = [("0283e0010-", "e 10 %s%s%s: εἶναι‎ Ast" % (AB, T, W))]
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, notes))
        with open(tsv, "w", encoding="utf-8") as f:
            f.write("283.e.10\tἀλλὰ δεῖν ποιεῖν\n")
        import contextlib, io, json
        args = [html, "--corpus", "tlg", "--author", "0059", "--work", "008",
                "--tlg", tsv, "--tlg-editor", "Burnet", "--corrections", corr]
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            oa.main(args + ["--out", out, "--list-typos"])
        asked = json.loads(buf.getvalue())
        self.assertEqual([c["kind"] for c in asked], ["lemma"])
        with open(corr, "w", encoding="utf-8") as f:
            json.dump([{"cite": "283e.10", "note": asked[0]["note"],
                        "lemma": "δεῖν"}], f)
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            oa.main(args + ["--out", out, "--list-typos"])
        self.assertEqual(json.loads(buf.getvalue()), [])
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main(args + ["--out", out])
        with open(out, encoding="utf-8") as f:
            store = f.read()
        self.assertIn(':note "δεῖν βTW: εἶναι Ast"', store)
        self.assertIn(":lemma-found t", store)

    def test_a_note_that_gives_its_lines_first(self):
        # `29, 30 verba uncinis inclusa EΓ Asc.: om. Ab': lines 29 and 30
        d = tempfile.mkdtemp()
        html, tsv = os.path.join(d, "p.html"), os.path.join(d, "t.tsv")
        out = os.path.join(d, "s.eld")
        lines = [("0283e0010-", "καὶ γὰρ [ἐγένετο τὴν ἡλικίαν] ἀλλὰ"),
                 ("0283e0011-", "μαίων [ἐπὶ γέροντι] ἀπεφήνατο")]
        notes = [("0283e0010-", "e 10, 11 verba uncinis inclusa %s: om. W"
                  % T)]
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, notes))
        with open(tsv, "w", encoding="utf-8") as f:
            f.write("283.e.10\tκαὶ γὰρ [ἐγένετο τὴν ἡλικίαν] ἀλλὰ\n"
                    "283.e.11\tμαίων [ἐπὶ γέροντι] ἀπεφήνατο\n")
        import contextlib, io
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main([html, "--corpus", "tlg", "--author", "0059", "--work",
                     "008", "--tlg", tsv, "--tlg-editor", "Burnet",
                     "--out", out])
        with open(out, encoding="utf-8") as f:
            store = f.read()
        self.assertIn(':cite "283e.10"', store)
        self.assertIn(':to "283e.11"', store)

    def run_notes(self, lines, notes):
        d = tempfile.mkdtemp()
        html, tsv = os.path.join(d, "p.html"), os.path.join(d, "t.tsv")
        out = os.path.join(d, "s.eld")
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, notes))
        with open(tsv, "w", encoding="utf-8") as f:
            for v, text in lines:
                k = oa.key_of(v)
                f.write("%d.%s.%d\t%s\n" % (k[0], k[1], k[2], text))
        import contextlib, io
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main([html, "--corpus", "tlg", "--author", "0059", "--work",
                     "008", "--tlg", tsv, "--tlg-editor", "Burnet",
                     "--out", out])
        with open(out, encoding="utf-8") as f:
            return f.read()

    def test_an_ellipsis_range(self):
        # `ὅση … 11 νοητὴ EJΓ' reaches line 11; the range after `ante' in a
        # transposition is its target, not its reach
        lines = [("0283e0010-", "καὶ ὅση κινητὴ"), ("0283e0011-", "ὕλη νοητὴ δὲ"),
                 ("0283e0012-", "διὸ ἡμιόνου")]
        store = self.run_notes(lines, [
            ("0283e0010-", "e 10 ὅση … 11 νοητὴ %s: ὅσα κινεῖται W" % T)])
        self.assertIn(':to "283e.11"', store)
        store = self.run_notes(lines, [
            ("0283e0010-", "e 10 ὅση ante διὸ … 12 ἡμιόνου transposui")])
        self.assertIn(":to nil", store)

    def test_a_note_corrected_by_the_reader(self):
        # OSEO's copy prints `ὧς' for the lemma ὧν: asked about as another
        # work's, then corrected, and read as corrected
        d = tempfile.mkdtemp()
        html, tsv = os.path.join(d, "p.html"), os.path.join(d, "t.tsv")
        corr, out = os.path.join(d, "c.json"), os.path.join(d, "s.eld")
        lines = [("0283e0010-", "ἀλλὰ ὧν ποιεῖν")]
        notes = [("0283e0010-", "e 10 ὧς %s: ὡς ci. Christ" % T)]
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, notes))
        with open(tsv, "w", encoding="utf-8") as f:
            f.write("283.e.10\tἀλλὰ ὧν ποιεῖν\n")
        import contextlib, io, json
        args = [html, "--corpus", "tlg", "--author", "0059", "--work", "008",
                "--tlg", tsv, "--tlg-editor", "Burnet", "--corrections", corr]
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            oa.main(args + ["--out", out, "--list-typos"])
        asked = [c for c in json.loads(buf.getvalue())
                 if c["kind"] == "stray"]
        self.assertEqual(len(asked), 1)
        with open(corr, "w", encoding="utf-8") as f:
            json.dump([{"cite": "283e.10", "note": asked[0]["note"],
                        "edit": "e 10 ὧν T: ὡς ci. Christ"}], f)
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            oa.main(args + ["--out", out, "--list-typos"])
        self.assertEqual([c for c in json.loads(buf.getvalue())
                          if c["kind"] == "stray"], [])
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main(args + ["--out", out])
        with open(out, encoding="utf-8") as f:
            store = f.read()
        self.assertIn(':note "ὧν T: ὡς ci. Christ"', store)
        self.assertIn(":lemma-found t", store)

    def store_for(self, lines, notes, tlg):
        d = tempfile.mkdtemp()
        html, tsv = os.path.join(d, "p.html"), os.path.join(d, "t.tsv")
        out = os.path.join(d, "s.eld")
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, notes))
        with open(tsv, "w", encoding="utf-8") as f:
            f.write("".join("%s\t%s\n" % r for r in tlg))
        import contextlib, io
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main([html, "--corpus", "tlg", "--author", "0059", "--work",
                     "008", "--tlg", tsv, "--tlg-editor", "Burnet",
                     "--out", out])
        with open(out, encoding="utf-8") as f:
            return f.read()

    def test_a_departure_the_note_already_prints(self):
        # 283b6: the OCT follows Robinson in deleting what Burnet prints, and
        # its note says so -- the departure only repeated it
        store = self.store_for(
            [("0283b0006-", "ἀλλὰ τάχ' ἄν, ὦ μακάριε,")],
            [("0283b0006-", "b 6 ante ἀλλά praebent καὶ θαυμαστόν γε "
              "οὐδέν %s%s%s: del. Robinson" % (AB, T, W))],
            [("283.b.6", "Καὶ θαυμαστόν γε οὐδέν· ἀλλὰ τάχ' ἄν, ὦ "
              "μακάριε,")])
        self.assertNotIn(":covered nil", store)

    def test_a_word_the_rewritten_note_took_in(self):
        # 263d5: the note, read against Burnet, already says he prints ὃ
        store = self.store_for(
            [("0263d0005-", "εἴ τι ἄλλο τις φαίνεται")],
            [("0263d0005-", "d 5 ἄλλο Heindorf: ἄλλο ὅ %s%s%s" % (AB, T, W))],
            [("263.d.5", "εἴ τι ἄλλο ὃ τις φαίνεται")])
        self.assertIn("ἄλλο ὅ βTW Burnet: ἄλλο Heindorf", store)
        self.assertNotIn(":covered nil", store)

    def test_two_notes_run_together_read_each_on_its_own(self):
        store = self.store_for(
            [("0259d0009-", "ἐν αὐτῇ τινα διαφυὴν")],
            [("0259d0009-", "d 9 τινὰ ἐν αὐτῇ %s διαφυὴν %s: διαφυγὴν %s%s"
              % (W, W, AB, T))],
            [("259.d.9", "ἐν αὐτῇ τινα διαφυὴν")])
        self.assertIn('"ἐν αὐτῇ τινα] τινὰ ἐν αὐτῇ W"', store)
        self.assertIn(':note "διαφυὴν W: διαφυγὴν βT"', store)
        self.assertNotIn(":lemma-found missing", store)

    def test_a_lone_short_word_is_still_a_departure(self):
        # καί is in notes everywhere: a note with one does not cover it
        store = self.store_for(
            [("0283b0006-", "ἀλλὰ τάχ' ἄν, ὦ μακάριε,")],
            [("0283b0006-", "b 6 μακάριε %s: μακάριοι καὶ %s" % (T, W))],
            [("283.b.6", "ἀλλὰ καὶ τάχ' ἄν, ὦ μακάριε,")])
        self.assertIn(":covered nil", store)

    def test_burnets_deletion_where_the_oct_has_no_word(self):
        # Burnet prints [γε] and rejects it; the OCT does not print it
        # a note Burnet agrees with: a page must have an apparatus
        store = self.store_for([("0257a0003-", "Τάχα δέ, ὦ Σώκρατες")],
                               [("0257a0003-", "a 3 Σώκρατες %s" % T)],
                               [("257.a.3", "Τάχα δέ [γε], ὦ Σώκρατες")])
        self.assertNotIn(":covered nil", store)

    def test_the_octs_deletion_where_burnet_has_no_word(self):
        store = self.store_for([("0257c0003-", "ἐγκεχειρήκαμεν, [καὶ] οὐκ")],
                               [("0257c0003-", "c 3 οὐκ %s" % T)],
                               [("257.c.3", "ἐγκεχειρήκαμεν, οὐκ")])
        self.assertNotIn(":covered nil", store)

    def test_one_rejects_what_the_other_prints(self):
        store = self.store_for([("0257a0003-", "Τάχα δέ γε, ὦ Σώκρατες")],
                               [("0257a0003-", "a 3 Σώκρατες %s" % T)],
                               [("257.a.3", "Τάχα δέ [γε], ὦ Σώκρατες")])
        self.assertIn('"γε secl. Burnet"', store)
        self.assertIn(":covered nil", store)

    def test_a_deletion_the_note_already_records(self):
        store = self.store_for(
            [("0257a0003-", "Τάχα δέ γε, ὦ Σώκρατες")],
            [("0257a0003-", "a 3 γε secl. Stallbaum")],
            [("257.a.3", "Τάχα δέ [γε], ὦ Σώκρατες")])
        self.assertNotIn(":covered nil", store)

    def test_one_edition_two_copies(self):
        # OSEO's Laws is Burnet's OCT, as the TLG's text is: a note has
        # nothing to be read against, and a difference is a copy's error
        d = tempfile.mkdtemp()
        html, tsv = os.path.join(d, "p.html"), os.path.join(d, "t.tsv")
        out = os.path.join(d, "s.eld")
        with open(html, "w", encoding="utf-8") as f:
            f.write(page([("0624a0001-", "Θεὸς ἤ τις ἀνθρώπων ὑμῖν, ὦ ξένοι")],
                         [("0624a0001-", "a 1 τις %s: τι %s" % (T, W))]))
        with open(tsv, "w", encoding="utf-8") as f:
            f.write("624.a.1\tΘεὸς ἢ τι ἀνθρώπων ὑμῖν, ὦ ξένει\n"
                    # THE SAME WORDS FIFTY PAGES ON, not to be aligned with
                    "674.a.1\tΘεὸς ἤ τις ἀνθρώπων ὑμῖν, ὦ ξένοι\n")
        import contextlib, io
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            oa.main([html, "--corpus", "tlg", "--author", "0059", "--work",
                     "034", "--tlg", tsv, "--tlg-editor", "Burnet",
                     "--same-edition", "yes", "--out", out])
        with open(out, encoding="utf-8") as f:
            store = f.read()
        self.assertIn(":same-edition t", store)
        self.assertIn(":pages (624 624)", store)
        # the note as printed, though `τι' is what the TLG copy has
        self.assertIn(':note "τις T: τι W" :against nil', store)
        self.assertIn('"ξένει TLG: ξένοι OSEO"', store)
        self.assertNotIn("674a", store)
        self.assertIn("the same edition as the TLG's", buf.getvalue())

    # THE OTHER KINDS OF NOTE: Ross's commentary, OSEO's scholarship

    def bekker_page(self, others=""):
        lines = ["000000034-", "000000035-", "00001013a-", "1013a0001-",
                 "1013a0002-"]
        texts = ["Ἀρχὴ λέγεται", "κινηθείη πρῶτον", "", "ἀρχή, ἐξ ἐναντίας",
                 "γένοιτο, οἷον"]
        out = ['<html><body><div class="editors">W. D. Ross (ed.)</div>'
               '<div class="div1"><h2><span sortable-milestone="title-x" '
               'id="t-1" class="lineMilestone"></span>Δ</h2>']
        for n, (ms, text) in enumerate(zip(lines, texts)):
            out.append('<p><span sortable-milestone="%s" id="ms-%d" '
                       'class="lineMilestone"></span><span class="textNode">'
                       '%s</span></p>' % (ms, n, text))
        out.append('</div>' + others + '</body></html>')
        p = oa.Page()
        p.feed("".join(out))
        return p

    def test_a_line_with_only_its_number(self):
        # Ross's Δ begins `000000034-', page and column from `00001013a-'
        p = self.bekker_page()
        self.assertEqual([k for k, _ in p.lines],
                         ["1012b0034-", "1012b0035-", "1013a0001-",
                          "1013a0002-"])
        self.assertEqual(p.unresolved, [])

    def test_a_page_milestone_is_not_a_line(self):
        # Slings marks a Stephanus page `000000595-', followed by 595a
        p = oa.Page()
        p.feed('<p><span sortable-milestone="0594e0005-" id="a" '
               'class="lineMilestone"></span><span class="textNode">τέλος'
               '</span></p><p><span sortable-milestone="000000595-" id="b" '
               'class="lineMilestone"></span></p><p><span '
               'sortable-milestone="0595a0001-" id="c" class="lineMilestone">'
               '</span><span class="textNode">Καὶ μήν</span></p>')
        self.assertEqual([k for k, _ in p.lines], ["0594e0005-", "0595a0001-"])
        self.assertEqual(p.unresolved, [])

    def test_other_kinds_filed(self):
        others = (
            # a commentary note under the title: to the first line after it
            '<div class="paratextContainer paradot legend-t-1"><span '
            'sortable-milestone="t-1" class="legend note-legend"><a>Editor’s '
            'Note</a></span><div class="note"><div class="notep">The subjects '
            'of this book.</div></div></div>'
            # one with a lemma and a reach
            '<div class="paratextContainer paradot legend-ms-3"><span '
            'sortable-milestone="ms-3" class="legend note-legend"><a>Editor’s '
            'Note</a></span><div class="note"><div class="notep"><b>1–2. '
            'ἀρχή,</b> as if not ὅθεν.</div><div class="notep">More.</div>'
            '</div></div>'
            '<div class="paratextContainer paratriangle secondaryscholarship">'
            '<span sortable-milestone="1013a0001- 1013a0001-" '
            'class="legend note-legend"><a>Secondary scholarship</a></span>'
            '<div class="note"><div class="notep"><span class="locus">1.'
            '</span> <a href="http://lib.example/graham"><span>On 1013a1–2 '
            'see Graham, <i>Two Systems</i> (1990), 157</span></a></div>'
            '</div></div>'
            '<div class="paratextContainer paratriangle dictionarydefinition">'
            '<span sortable-milestone="1013a0002-" class="legend note-legend">'
            '<a>Dictionary definition</a></span><div class="note"><div '
            'class="notep">2. <a class="dictionary-service-link" '
            'data-entryid="lex-1" data-dictionaryid="OLD">See OLD sv '
            'genus</a></div></div></div>')
        p = self.bekker_page(others)
        layers = oa.layers_of(p, None, {"author": "Ross",
                                        "label": "Ross 1924"})
        self.assertEqual([(l["kind"], l["author"]) for l in layers],
                         [("commentary", "Ross"), ("scholarship", "OSEO"),
                          ("dictionary", "OLD")])
        com = layers[0]["entries"]
        self.assertEqual([e["cite"] for e in com], ["1012b.34", "1013a.1"])
        self.assertEqual(com[1]["lemma"], "1–2. ἀρχή,")
        self.assertEqual(com[1]["to"], "1013a.2")
        self.assertIn("\n\nMore.", com[1]["text"])
        sch = layers[1]["entries"][0]
        self.assertEqual((sch["cite"], sch["to"], sch["author"], sch["href"]),
                         ("1013a.1", "1013a.2", "Graham",
                          "http://lib.example/graham"))
        self.assertNotIn("1.", sch["text"][:3])
        self.assertEqual(layers[2]["entries"][0]["entry"], "lex-1")

    def test_a_sigla_page(self):
        p = oa.Page()
        p.feed('<h2>SIGLA</h2><ol class="abbreviations"><li><p><abbr '
               'title="Parisinus gr. 1853, saec. x">E</abbr> = Parisinus</p>'
               '</li><li><p><abbr title="Laurentianus 87. 12">A<sup>b</sup>'
               '</abbr> = Laurentianus</p></li></ol>')
        self.assertEqual(p.abbreviations,
                         {"E": "Parisinus gr. 1853, saec. x",
                          "Ab": "Laurentianus 87. 12"})
        self.assertEqual((p.lines, p.notes), ([], []))

    # THE METAPHYSICS, against Ross's own text in the TLG

    def test_surnames(self):
        self.assertEqual(oa.surnames("W. D. Ross (ed.)"), "Ross")
        self.assertEqual(oa.surnames("R. R. Walzer and J. M. Mingay (eds)"),
                         "Walzer and Mingay")
        self.assertEqual(oa.surnames("E. A. Duke, W. F. Hicken, W. S. M. "
                                     "Nicoll, D. B. Robinson, and J. C. G. "
                                     "Strachan (eds)"), "Duke et al.")

    def test_cyrillic_lookalike(self):
        # OSEO's Metaphysics begins `Пάντες', a Cyrillic Pe
        self.assertEqual(oa.norm(oa.greekish("Пάντες")), "παντεσ")
        # a Latin capital still marks a siglum, and is left
        self.assertEqual(oa.greekish("Ab"), "Ab")
        # a breathing and a Latin capital: Bywater's `'H δ' εὔνοια'
        self.assertEqual(oa.norm(oa.greekish("'H")), "η")

    def test_bare_line_before_a_later_line(self):
        # Ross's Ε: 2, 3, then 1025b4 -- short of it, so its column
        p = oa.Page()
        p.feed('<p><span sortable-milestone="000000003-" id="a" '
               'class="lineMilestone"></span><span class="textNode">Αἱ '
               'ἀρχαὶ</span></p><p><span sortable-milestone="00001025b-" '
               'id="b" class="lineMilestone"></span></p><p><span '
               'sortable-milestone="1025b0004-" id="c" class="lineMilestone">'
               '</span><span class="textNode">ὅτι ᾗ ὄντα</span></p>')
        self.assertEqual([k for k, _ in p.lines], ["1025b0003-", "1025b0004-"])

    def test_greek_straight_in_the_line(self):
        # 1041b13 prints its letters outside any text span
        p = oa.Page()
        p.feed('<ul><li><span sortable-milestone="1041b0013-" id="a" '
               'class="lineMilestone"></span><span class="textNode">οὐδὲ τῷ'
               '</span>β̅ α̅<span class="textNode">ταὐτὸ</span></li></ul>')
        self.assertIn("β̅ α̅", p.lines[0][1])

    def test_variant_only_wants_a_witness(self):
        self.assertEqual(oa.variant_only("ἀκηκόαμεν πολλῶν W"),
                         ["ἀκηκόαμεν", "πολλῶν"])
        # Jaeger saying what he did is not a reading
        self.assertIsNone(oa.variant_only("ἡ supplevi"))
        # his lowercase siglum, known from the page
        self.assertEqual(oa.variant_only("δὲ καὶ b", {"b": "codex b"}),
                         ["δὲ", "καὶ"])

    def test_a_note_naming_the_tlg_editor(self):
        note = "ἀρχὴ Π Alp: ἀρχῇ Ab Ross"
        self.assertIsNone(oa.against(note, [("ἀρχῇ", "αρχη")], "Ross",
                                     "Jaeger"))

    def run_book(self, lines, tlg_rows, notes=()):
        d = tempfile.mkdtemp()
        html = os.path.join(d, "p.html")
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, list(notes)))
        tsv = os.path.join(d, "t.tsv")
        with open(tsv, "w", encoding="utf-8") as f:
            for k, text in tlg_rows:
                f.write("%s\t%s\n" % (k, text))
        out = os.path.join(d, "s.eld")
        import contextlib, io
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main([html, "--corpus", "tlg", "--author", "0086", "--work",
                     "025", "--tlg", tsv, "--tlg-editor", "Smith",
                     "--out", out])
        with open(out, encoding="utf-8") as f:
            return f.read()

    def test_no_differences_beyond_the_page(self):
        # a book that starts mid-page: the TLG's stretch has the book
        # before in it, which is not OSEO's omission
        store = self.run_book(
            [("1012b0034-", "Ἀρχὴ λέγεται ἡ μὲν ὅθεν"),
             ("1012b0035-", "κινηθείη πρῶτον οἷον")],
            [("1012b.30", "μεῖ ἢ κινεῖται ποτέ ἀεὶ δ' οὐθέν"),
             ("1012b.31", "κινούμενα καὶ τὸ πρῶτον κινοῦν"),
             ("1012b.34", "Ἀρχὴ λέγεται ἡ μὲν ὅθεν"),
             ("1012b.35", "κινηθείη πρῶτον οἷον")],
            [("1012b0034-", "34 ὅθεν %s: ὅθεν ἄν %s" % (T, W))])
        self.assertIn(":departures nil", store)
        # WHICH EDITION, for a second edition's store and the bar's tabs
        self.assertIn(':edition-label "Smith et al."', store)

    def test_a_word_in_pieces_is_no_difference(self):
        store = self.run_book(
            [("1062b0025-", "σχεδὸν ἁπάντων ἐστὶ κοινὸν δόγ"),
             ("1062b0026-", "μα τῶν περὶ φύσεως")],
            [("1062b.25", "σχεδὸν ἁπάντων ἐστὶ κοινὸν δόγ-"),
             ("1062b.26", "μα τῶν περὶ φύσεως")],
            [("1062b0025-", "25 κοινὸν %s: κοινὴν %s" % (T, W))])
        self.assertIn(":departures nil", store)

    def test_a_transposition_the_tlg_prints_too(self):
        # Ross transposes 1029b3-12 and the TLG prints his text so
        lines = [("1029a0034-", "ὥστε ἐν ταύταις ζητητέον πρῶτον"),
                 ("1029b0003-", "πρὸ ἔργου γὰρ τὸ μεταβαίνειν"),
                 ("1029b0004-", "μάθησις οὕτω γίγνεται πᾶσι"),
                 ("1029b0001-", "Ἐπεὶ δ' ἐν ἀρχῇ διειλόμεθα"),
                 ("1029b0002-", "καὶ τούτων ἕν τι ἐδόκει")]
        store = self.run_book(
            lines, [(oa.cite(oa.key_of(ms)), text) for ms, text in lines],
            [("1029b0001-", "1 ἀρχῇ %s: ἀρχῆς %s" % (T, W))])
        self.assertIn(":departures nil", store)

    def test_a_line_number_alone(self):
        # Jaeger: `35 τοῦ delevi', no column
        store = self.run_book(
            [("1012b0034-", "Ἀρχὴ λέγεται ἡ μὲν ὅθεν"),
             ("1012b0035-", "κινηθείη πρῶτον οἷον τοῦ μήκους")],
            [("1012b.34", "Ἀρχὴ λέγεται ἡ μὲν ὅθεν"),
             ("1012b.35", "κινηθείη πρῶτον οἷον τοῦ μήκους")],
            [("1012b0035-", "35 τοῦ delevi, om. %s" % T)])
        self.assertIn(':note "τοῦ delevi, om. T"', store)

    def test_a_dump_read(self):
        dump = ("Aristoteles et Corpus Aristotelicum Phil. (c. 4 B.C.), "
                "Metaphysica (0086: 025)\n\"Aristotle's metaphysics\", Ed. "
                "Ross, W.D.\nBekker page 980a, line t1\n\n"
                "                        {ΑΡΙΣΤΟΤΕΛΟΥΣ \n"
                "                    ΤΩΝ ΜΕΤΑ ΤΑ ΦΥΣΙΚΑ Α} \n"
                "                Πάντες ἄνθρωποι \n"
                "              ἡ τῶν αἰσθήσεων \n"
                "980a.23       ἀγαπῶνται δι' αὑτάς \n"
                "              ὀμμάτων. \n"
                "993a.29                     {Α ΕΛΑΤΤΟΝ} \n"
                "993a.30         Ἡ περὶ τῆς ἀληθείας \n"
                "                        {ΜΕΤΕΩΡΟΛΟΓΙΚΩΝ Α} \n"
                "Meteorologica 338a.20  Περὶ μὲν οὖν \n")
        d = tempfile.mkdtemp()
        f = os.path.join(d, "dump.txt")
        with open(f, "w", encoding="utf-8") as h:
            h.write(dump)
        import subprocess
        out = subprocess.run(
            [sys.executable, os.path.join(os.path.dirname(__file__),
                                          "dump-to-tsv.py"), f],
            capture_output=True, text=True, check=True).stdout
        self.assertEqual([l.split("\t")[0] for l in out.splitlines()],
                         ["980a.21", "980a.22", "980a.23", "980a.24",
                          "993a.30"])

    def test_a_page_described(self):
        d = tempfile.mkdtemp()
        html = os.path.join(d, "p.html")
        with open(html, "w", encoding="utf-8") as f:
            f.write(page([("0624a0001-", "Θεὸς ἤ τις"),
                          ("0650b0010-", "Πάνυ μὲν οὖν.")],
                         [("0624a0001-", "a 1 τις %s: τι %s" % (T, W))]))
        import contextlib, io, json
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            oa.main([html, "--corpus", "tlg", "--author", "0059", "--work",
                     "034", "--describe"])
        got = json.loads(buf.getvalue())
        self.assertEqual((got["first"], got["last"]), ("624a.1", "650b.10"))
        self.assertEqual(got["first-key"], [624, "a", 1])
        self.assertEqual((got["lines"], got["notes"]), (2, 1))

    def test_which_copy_is_wrong(self):
        forms = {oa.norm("ξένοι"), oa.norm("νόμους")}
        self.assertEqual(oa.suspect_copy("ξένοι", "ξένει", forms), "tlg")
        self.assertEqual(oa.suspect_copy("νόμονς", "νόμους", forms), "oseo")
        self.assertIsNone(oa.suspect_copy("ξένοι", "νόμους", forms))
        self.assertIsNone(oa.suspect_copy("ξένοι", "", forms))
        self.assertIsNone(oa.suspect_copy("ξένοι", "ξένει", None))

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


def levels_page(rows, notes, heading=False):
    """A page in the shape of OSEO's Thucydides.  ROWS are (CITED, PAGE
    LINE, TEXT), CITED a citation milestone's levels on the line's start or
    None; NOTES are (ROW, HTML).  Lines carry OSEO's own milestone and no
    citation; the editors are only in the page's metadata unless HEADING."""
    out = ['<html><head>'
           '<meta property="http://schema.org/editor" '
           'content="Henry Stuart Jones" />'
           '<meta property="http://schema.org/editor" '
           'content="J. E. Powell" /></head><body>']
    if heading:
        out.append('<div class="editors">H. S. Jones (ed.)</div>')
    out.append('<div class="div1"><span id="page17" class="page-break">'
               '<span id="pg-17">pg 17</span></span><ul class="lineGroup">')
    for n, (cited, pl, text) in enumerate(rows):
        out.append("<li>")
        if cited:
            out.append('<span sortable-milestone="%s" id="c-%d" '
                       'class="lineMilestone"></span><span class="lineNumber '
                       'clauseStart">%d</span>'
                       % ("".join("%09d-" % x for x in cited), n, cited[-1]))
        out.append('<span sortable-milestone="actrade-1-milestone-%d" '
                   'id="actrade-1-milestone-%d" class="lineMilestone"></span>'
                   '<span class="lineNumber intermediate">%d</span>'
                   '<span class="textNode lang-ell">%s</span></li>'
                   % (n, n, pl, text))
    out.append("</ul></div>")
    for row, html in notes:
        out.append('<div class="paratextContainer paradiamond '
                   'legend-actrade-1-milestone-%d"><span class="legend '
                   'note-legend"><a class="ed-text diamond marker ">Critical '
                   'Apparatus</a></span><div class="note"><div class="notep">'
                   '%s</div></div></div>' % (row, html))
    out.append("</body></html>")
    return "".join(out)


F = '<abbr title="Monacensis 430">F</abbr>'
M = '<abbr title="Britannicus 11727">M</abbr>'

THUC = [
    ((1, 1), 1, "Θουκυδίδης Ἀθηναῖος ξυνέγραψε τὸν πόλεμον"),
    (None, 2, "ἀκμάζοντές τε ᾖσαν ἐς αὐτὸν ἀμφότεροι"),
    ((1, 1, 2), 3, "τὸ μὲν εὐθύς κίνησις γὰρ αὕτη"),
    (None, 4, "μεγίστη δὴ τοῖς Ἕλλησιν ἐγένετο"),
    ((1, 2), 5, "φαίνεται γὰρ ἡ νῦν Ἑλλὰς καλουμένη"),
]
THUC_TLG = [
    ("1.1.1.1", "Θουκυδίδης Ἀθηναῖος ξυνέγραψε τὸν πόλεμον"),
    ("1.1.1.2", "ἀκμάζοντές τε ᾖσαν ἐς αὐτὸν ἀμφότεροι"),
    ("1.1.2.1", "τὸ μὲν εὐθύς κίνησις γὰρ αὕτη"),
    ("1.1.2.2", "μεγίστη δὴ τοῖς Ἕλλησιν ἐγένετο"),
    ("1.2.1.1", "φαίνεται γὰρ ἡ νῦν Ἑλλὰς καλουμένη"),
    # ANOTHER BOOK with the same words, which a book's page is not read
    # against
    ("2.1.1.1", "μεγίστη δὴ τοῖς Ἕλλησιν ἐγένετο"),
]


class Levels(unittest.TestCase):
    """A work cited by book, chapter, section and line: Thucydides."""

    def read(self, rows, notes=(), heading=False):
        p = oa.Page()
        p.feed(levels_page(rows, list(notes), heading))
        return p

    def run_page(self, rows, tlg_rows, notes=()):
        d = tempfile.mkdtemp()
        html = os.path.join(d, "p.html")
        with open(html, "w", encoding="utf-8") as f:
            f.write(levels_page(rows, list(notes)))
        tsv = os.path.join(d, "t.tsv")
        with open(tsv, "w", encoding="utf-8") as f:
            for k, text in tlg_rows:
                f.write("%s\t%s\n" % (k, text))
        out = os.path.join(d, "s.eld")
        import contextlib, io
        with contextlib.redirect_stdout(io.StringIO()):
            oa.main([html, "--corpus", "tlg", "--author", "0003", "--work",
                     "001", "--tlg", tsv, "--tlg-editor", "Jones",
                     "--out", out])
        with open(out, encoding="utf-8") as f:
            return f.read()

    def test_lines_counted_by_section(self):
        # THE SECTION'S FIRST LINE IS 1, the chapter's first section is 1,
        # and the lines between are counted on
        p = self.read(THUC)
        self.assertEqual([oa.key_of(v) for v, _ in p.lines],
                         [(1, 1, 1, 1), (1, 1, 1, 2), (1, 1, 2, 1),
                          (1, 1, 2, 2), (1, 2, 1, 1)])
        self.assertTrue(all(oa.is_line(v) for v, _ in p.lines))
        # the OCT's page and page line kept, which the notes number by
        self.assertEqual(p.page_line["actrade-1-milestone-3"], (17, 4))

    def test_editors_from_the_metadata(self):
        self.assertEqual(self.read(THUC).editors,
                         "Henry Stuart Jones and J. E. Powell (eds)")
        # THE HEADING WHERE THERE IS ONE
        self.assertEqual(self.read(THUC, heading=True).editors,
                         "H. S. Jones (ed.)")

    def test_page_line_taken_off(self):
        p = self.read(THUC, [(3, "4 δὴ μεγίστη %s" % F),
                             (3, "δὴ] δὲ %s" % M),
                             (1, "9 ἦσαν %s" % F)])
        self.assertEqual(oa.strip_page_lines(p), 1)
        text = [oa.clean("".join(t for t, _ in pieces)).strip()
                for _, pieces in p.notes]
        self.assertTrue(text[0].startswith("δὴ μεγίστη"))
        # A CONTINUATION has no number to take off
        self.assertTrue(text[1].startswith("δὴ]"))
        # A NUMBER NAMING ANOTHER LINE is left, and counted
        self.assertTrue(text[2].startswith("9 ἦσαν"))

    def test_filed_on_the_tlg_line(self):
        store = self.run_page(THUC, THUC_TLG,
                              [(3, "4 δὴ μεγίστη %s" % F),
                               (1, "2 ᾖσαν %s: ἦσαν cett." % F)])
        self.assertIn(':cite "1.1.2.2"', store)
        self.assertIn(':note "δὴ μεγίστη F"', store)
        self.assertIn(':cite "1.1.1.2"', store)
        # THE SAME EDITION, from the metadata's editors, and its label
        self.assertIn(":same-edition t", store)
        self.assertIn(':edition-label "Jones and Powell"', store)
        self.assertIn(':span ("1.1.1.1" "1.2.1.1")', store)
        # NOT READ AGAINST BOOK 2, which has line 4's words again
        self.assertIn(":departures nil", store)

    def test_lemma_on_the_next_section(self):
        # A NOTE HUNG A LINE EARLY finds its lemma across the section's
        # start: 1.1.1.2 is followed by 1.1.2.1
        store = self.run_page(THUC, THUC_TLG, [(1, "κίνησις %s" % F)])
        self.assertIn(':cite "1.1.2.1"', store)

    def test_tlg_speaker_not_a_word(self):
        d = tempfile.mkdtemp()
        tsv = os.path.join(d, "t.tsv")
        with open(tsv, "w", encoding="utf-8") as f:
            f.write("5.88.1.1\t{ΜΗΛ.} Εἰκὸς μὲν\n")
        self.assertEqual(oa.words(oa.read_tlg(tsv)[0][1]),
                         oa.words("Εἰκὸς μὲν"))


class Moved(unittest.TestCase):
    """A note OSEO files under the wrong line, moved by the reader."""

    def test_the_line_typed(self):
        for typed in ("1036b29", "1036b.29", " 1036 b 29 "):
            self.assertEqual(oa.key_of_cite(typed), (1036, "b", 29))
        self.assertEqual(oa.key_of_cite("1.1.2.1"), (1, 1, 2, 1))
        self.assertIsNone(oa.key_of_cite("b29"))

    def test_the_other_column_offered(self):
        text = {(1036, "a", 29): "εἴδους ὁ ὁρισμός· ποῖα οὖν ἐστὶ τῶν μερῶν",
                (1036, "b", 29): "γάρ τι τὸ ζῷον, καὶ ἄνευ κινήσεως"}
        self.assertEqual(oa.elsewhere((1036, "a", 29),
                                      "29 τι Ab Al. Asc.: τι ἴσως EJΓ", text),
                         (1036, "b", 29))
        # NOTHING THERE: nothing offered
        self.assertIsNone(oa.elsewhere((1036, "a", 29), "29 ἴσως E", text))
        # NOT BY PAGE AND COLUMN: Thucydides'
        self.assertIsNone(oa.elsewhere((1, 1, 2, 1), "τι E", text))


class Graphetai(unittest.TestCase):
    """`γρ.', γράφεται, is a sign among the witnesses, not a new entry."""

    def test_a_reading_after_its_witness(self):
        # `ante τὸν' is a place; Alexander's reading follows γρ. Al.
        note = "ante τὸν γρ. Al. καὶ ὥσπερ τῶν μαθηματικῶν"
        self.assertEqual(oa.split_entries(note), [note])
        # A NOTE WITH ITS READING before γρ. and another after is still two
        self.assertEqual(len(oa.split_entries(
            "λόγος γρ. E ὅρος Ab")), 2)

    def test_not_split_at_gr(self):
        note = "τρόπος codd. Γ γρ. Al. Asc.c: λόγος Al."
        self.assertEqual(oa.split_entries(note), [note])
        # A REAL RUN-ON is still split
        self.assertEqual(len(oa.split_entries(
            "τινὰ ἐν αὐτῇ W διαφυὴν W: διαφυγὴν βT")), 2)


class Unprintable(unittest.TestCase):
    """The TLG's `#', a sign it cannot print, is the OCT's letter there."""

    def test_sign_is_the_letter(self):
        oct_ = [((985, "b", 18), "τάξει τὸ δὲ Ι τοῦ Η")]
        tlg = [((985, "b", 18), "τάξει τὸ δὲ # τοῦ Η")]
        al = oa.Aligned(oct_, tlg)
        self.assertEqual(al.matched, 6)
        self.assertEqual(al.departures(), [])


class Titles(unittest.TestCase):
    """A title in the browser's text, `980a.t', is not a line, and a key
    that cannot be written as page, column and line still is written."""

    def test_title_not_a_line(self):
        d = tempfile.mkdtemp()
        tsv = os.path.join(d, "t.tsv")
        with open(tsv, "w", encoding="utf-8") as f:
            # AS THE BROWSER SENDS THE METAPHYSICS: the title over two lines,
            # the first lines of the text under it
            f.write("980a.t1\t{ΑΡΙΣΤΟΤΕΛΟΥΣ\n"
                    "980a.t2\tΤΩΝ ΜΕΤΑ ΤΑ ΦΥΣΙΚΑ Α}\n"
                    "980a.t3\tΠάντες ἄνθρωποι τοῦ εἰδέναι\n"
                    "980a.25\tμέλλοντες πράττειν\n"
                    "1.t.1.1\t{ΙΣΤΟΡΙΩΝ Α}\n")
        self.assertEqual([k for k, _ in oa.read_tlg(tsv)],
                         [(980, "a", "t3"), (980, "a", 25)])
        self.assertEqual(oa.cite((980, "a", "t3")), "980a.t3")

    def test_cite_never_fails(self):
        self.assertEqual(oa.cite((980, "a", "t")), "980a.t")
        self.assertEqual(oa.cite(("a", "t", 3)), "a.t.3")
        self.assertEqual(oa.cite((980, "a", 21)), "980a.21")


class ApparatusLatin(unittest.TestCase):
    """The apparatus's Latin is not a witness, whatever its case."""

    def test_post_holds_the_note_together(self):
        note = "13 ὥσπερ … 17 κινοῦντα Post πάντα 1070b 35 ponenda ci. Christ"
        self.assertEqual(oa.split_entries(note), [note])
        self.assertFalse(oa.is_sigla("Post"))
        # A SCHOLAR AND A MANUSCRIPT are still witnesses
        self.assertTrue(oa.is_sigla("Christ"))
        self.assertTrue(oa.is_sigla("Ab"))


class Ordinals(unittest.TestCase):
    """pr., alt., tert., ult. and their kin: which occurrence of a word on
    its line a note is about."""

    def test_after_and_before(self):
        cases = [("καὶ alt. Ab Asc.l: ἡ EΓ", 2),
                 ("τὸ δὲ alt. om. E", 2),            # after a phrase
                 ("τὸ pr., alt., tert. om. E", 1),   # the first of a chain
                 ("καὶ alt. et tert. om. Γ", 2),
                 ("alterum καὶ om. C E G M", 2),     # before the word
                 ("post alt. πρὸς add. τὸ A E F M", 2),
                 ("τὸ ult. om. Ab", -1),
                 ("ἓν pr. … ὄν EJΓ", 1)]
        for text, want in cases:
            self.assertEqual(oa.ordinal_of(text), want, text)

    def test_not_ordinals_of_a_word(self):
        for text in ("14 καλῶς Ab, corr. man. alt.",   # a second hand
                     "τὸ alt. rec.",                   # a recension
                     "E alt. καὶ",                     # after a siglum
                     "tertium ε",                      # a letter
                     "primum afuisse ci. Christ"):     # Latin prose
            self.assertEqual(oa.ordinal_of(text), 1, text)

    def test_placed_on_the_second(self):
        line = "καὶ γὰρ ὕλη καὶ εἶδος"
        al = oa.Aligned([((981, "a", 2), line)], [((981, "a", 2), line)])
        _, found, i = al.place((981, "a", 2), [oa.norm("καὶ")], occurrence=2)
        self.assertEqual(i, 3)
        _, found, i = al.place((981, "a", 2), [oa.norm("καὶ")], occurrence=-1)
        self.assertEqual(i, 3)
        # MORE THAN THE LINE HAS: as if none -- Bywater's `pr. Kb'
        _, found, i = al.place((981, "a", 2), [oa.norm("γὰρ")], occurrence=2)
        self.assertEqual(i, 1)


class Columns(unittest.TestCase):
    """A column's notes filed under another, found as a batch."""

    def test_batch(self):
        text = {(1036, "a", n): "ἄγνωστος καθʼ αὑτήν ὕλη" for n in range(9, 14)}
        text.update({(1036, "b", 9): "τοῦ τριγώνου ὡς",
                     (1036, "b", 11): "σάρκες καὶ ὀστᾶ",
                     (1036, "b", 12): "ἐπὶ τῶν κύκλων",
                     (1036, "b", 13): "ὡς ἐν ὕλῃ"})
        notes = [("1036a.9", "a 9 τοῦ Ab: ἐπὶ τοῦ EJΓ", (1036, "a", 9)),
                 ("1036a.11", "καὶ pr. AbΓ: ἢ EJ", (1036, "a", 11)),
                 ("1036a.12", "12 ἐπὶ om. Ab", (1036, "a", 12)),
                 ("1036a.13", "13 ὕλη E: ὕλης Ab", (1036, "a", 13))]
        out = oa.column_shifts(notes, text)
        self.assertEqual(len(out), 1)
        self.assertEqual((out[0]["from"], out[0]["to"]), ("1036a", "1036b"))
        self.assertEqual([m["move"] for m in out[0]["notes"]],
                         ["1036b.9", "1036b.11", "1036b.12"])

    def test_one_left_after_moves(self):
        # THIRTEEN MOVED ALREADY: the one left over is offered with them
        text = {(1036, "a", 11): "ὕλη νοητὴ δὲ ἡ ἐν τοῖς αἰσθητοῖς",
                (1036, "b", 11): "σάρκες καὶ ὀστᾶ τοῦ ἀνθρώπου"}
        notes = [("1036a.11", "11 αἱ σάρκες Ab", (1036, "a", 11))]
        self.assertEqual(oa.column_shifts(notes, text), [])
        out = oa.column_shifts(notes, text, {(1036, "a", "b"): 13})
        self.assertEqual([m["move"] for m in out[0]["notes"]], ["1036b.11"])

    def test_a_reading_by_its_main_word(self):
        # `αἱ σάρκες' shares only an article with a11: no lemma guessed
        a11 = [((1036, "a", 11), "ὕλη νοητὴ δὲ αἱ ἐν τοῖς αἰσθητοῖς")]
        al = oa.Aligned(a11, a11)
        self.assertIsNone(al.find_variant((1036, "a", 11),
                                          [oa.norm("αἱ"), oa.norm("σάρκες")]))
        b11 = [((1036, "b", 11), "σάρκες καὶ ὀστᾶ τοῦ ἀνθρώπου")]
        al = oa.Aligned(b11, b11)
        self.assertIsNotNone(al.find_variant(
            (1036, "b", 11), [oa.norm("αἱ"), oa.norm("σάρκες")]))

    def test_two_are_not_a_batch(self):
        text = {(1036, "a", 9): "ἄγνωστος", (1036, "b", 9): "τοῦ τριγώνου",
                (1036, "a", 11): "ὕλη", (1036, "b", 11): "σάρκες καὶ"}
        notes = [("1036a.9", "a 9 τοῦ Ab", (1036, "a", 9)),
                 ("1036a.11", "καὶ Ab", (1036, "a", 11))]
        self.assertEqual(oa.column_shifts(notes, text), [])


class LineOrder(unittest.TestCase):
    """The notes on a line are in its order: a lemma is looked for after
    the note before it on the line, and only then as before."""

    def aligned(self):
        line = "ἐπιστημῶν ἐστί, κἂν εἴ τις τῶν θείων ἐστίν"
        al = oa.Aligned([((983, "a", 7), line), ((983, "a", 8), "ἐστί δὲ")],
                        [((983, "a", 7), line), ((983, "a", 8), "ἐστί δὲ")])
        return al, [oa.norm(w) for w, _ in oa.words(line)]

    def test_after_the_note_before(self):
        al, ws = self.aligned()
        at = ws.index(oa.norm("εἴ"))
        # FROM THE LINE'S START, the first ἐστί; after εἴ τις, the second
        self.assertEqual(al.find((983, "a", 7), [oa.norm("ἐστί")]), 1)
        i = al.find((983, "a", 7), [oa.norm("ἐστίν")], floor=at)
        self.assertEqual(i, len(ws) - 1)

    def test_not_on_another_line(self):
        al, ws = self.aligned()
        # NOTHING AFTER THE FLOOR ON ITS LINE: not the next line's ἐστί --
        # the caller looks as before
        self.assertIsNone(al.find((983, "a", 7), [oa.norm("δὲ")],
                                  floor=len(ws) - 1))
        _, found, i = al.place((983, "a", 7), [oa.norm("ἐστί")],
                               floor=len(ws))
        self.assertTrue(found)
        self.assertEqual(i, 1)
        self.assertFalse(al.by_order)

    def test_a_numbered_lemma_counts_from_the_start(self):
        # `τὸ2' is the line's second τὸ, counted from its start whatever came
        # before: not the second after the note before
        line = "τὸ μὲν τὸ δὲ τὸ"
        al = oa.Aligned([((1, "a", 1), line)], [((1, "a", 1), line)])
        _, found, i = al.place((1, "a", 1), [oa.norm("τὸ")], occurrence=2,
                               floor=1)
        self.assertTrue(found)
        self.assertEqual(i, 2)
        # and unnumbered, after the note before
        _, found, i = al.place((1, "a", 1), [oa.norm("τὸ")], floor=3)
        self.assertEqual(i, 4)
        self.assertTrue(al.by_order)


class SameLemma(unittest.TestCase):
    """Two notes on a line with one lemma, the word on the line more than
    once: the first note is the first occurrence, the next the next.  And a
    note that says its word was added or rejected is the word the text
    brackets so, ⟨ ⟩ or [ ]."""

    run_book = Whole.run_book

    def entries(self, store, cite):
        """(WORDS, OCCURRENCE) of every entry filed at CITE, in order."""
        return [(w.strip('"'), o) for w, o in re.findall(
            r'\(:cite "%s".*?:tlg-words ("[^"]*"|nil) :tlg-occurrence (\S+)'
            % re.escape(cite), store, re.S)]

    def test_the_next_occurrence(self):
        # 1019a20: by its letters ἢ is the line's first η and its fourth
        line = "μις ἐν ἑτέρῳ ἢ ᾗ ἕτερον, ἡ δʼ ὑφʼ ἑτέρου ἢ ᾗ ἕτερον"
        store = self.run_book([("1019a0020-", line)], [("1019a.20", line)],
                              [("1019a0020-", "20 ἢ om. %s" % W),
                               ("1019a0020-", "ἢ om. %s" % T)])
        self.assertEqual(self.entries(store, "1019a.20"),
                         [("ἢ", "1"), ("ἢ", "4")])

    def test_one_occurrence_one_word(self):
        # NO NEXT ONE: both notes are about the line's one word
        line = "καὶ τὸ ἐντελεχείᾳ λέγομεν"
        store = self.run_book([("1017b0003-", line)], [("1017b.3", line)],
                              [("1017b0003-", "3 τὸ om. %s" % W),
                               ("1017b0003-", "τὸ] τῷ %s" % T)])
        self.assertEqual(self.entries(store, "1017b.3"),
                         [("τὸ", "1"), ("τὸ", "1")])

    def test_the_brackets_decide(self):
        # 1062b6, the notes in the other order: the signs win over it
        oct_ = "οὔσης οὐθὲν μᾶλλον ⟨ἢ⟩ ἡ ἀπόφασις [ἢ] τὸ ὅλον"
        tlg = "οὔσης οὐθὲν μᾶλλον <ἢ> ἡ ἀπόφασις [ἢ] τὸ ὅλον"
        store = self.run_book([("1062b0006-", oct_)], [("1062b.6", tlg)],
                              [("1062b0006-", "6 ἢ seclusi"),
                               ("1062b0006-", "ἢ addidi")])
        self.assertEqual(self.entries(store, "1062b.6"),
                         [("ἢ", "3"), ("ἢ", "1")])

    def test_a_range_is_not_its_first_word(self):
        # 991b25: `μήτε] μηδὲ' after `μήτε … μήτε]' is the first μήτε
        line = "δεῖς, μήτε αὐταὶ ἀλλήλαις μήτε αἱ ἄλλαι πᾶσαι"
        store = self.run_book([("0991b0025-", line)], [("991b.25", line)],
                              [("0991b0025-", "25 μήτε … μήτε] μηδὲ … μηδὲ %s"
                                % W),
                               ("0991b0025-", "μήτε] μηδὲ %s" % T)])
        self.assertEqual(self.entries(store, "991b.25")[1], ("μήτε", "1"))

    def test_signs(self):
        self.assertEqual(oa.editorial_sign("ἢ addidi"), "add")
        self.assertEqual(oa.editorial_sign("τὸ add. Bywater"), "add")
        self.assertEqual(oa.editorial_sign("καὶ secl. Christ"), "secl")
        self.assertEqual(oa.editorial_sign("ἡ damnavit Schwegler"), "secl")
        self.assertIsNone(oa.editorial_sign("ἢ om. Ab Asc."))
        # a place, not the word: Y is added after X, which is in the text
        self.assertIsNone(oa.editorial_sign("post οἰκοδομητόν add. ἔσται E"))


class AnsweredRanges(unittest.TestCase):
    """A range in the reader's answer, `τὰ … τὰ]', read as one; bis and ter
    as the occurrences they name; a range's end read whole; and a line's
    notes out of its order reported."""

    def run_with(self, lines, tlg_rows, notes, answers=()):
        d = tempfile.mkdtemp()
        html = os.path.join(d, "p.html")
        with open(html, "w", encoding="utf-8") as f:
            f.write(page(lines, list(notes)))
        tsv = os.path.join(d, "t.tsv")
        with open(tsv, "w", encoding="utf-8") as f:
            for k, text in tlg_rows:
                f.write("%s\t%s\n" % (k, text))
        corr = os.path.join(d, "c.json")
        with open(corr, "w", encoding="utf-8") as f:
            json.dump(list(answers), f, ensure_ascii=False)
        out = os.path.join(d, "s.eld")
        import contextlib, io
        said = io.StringIO()
        with contextlib.redirect_stdout(said), \
                contextlib.redirect_stderr(said):
            oa.main([html, "--corpus", "tlg", "--author", "0086", "--work",
                     "025", "--tlg", tsv, "--tlg-editor", "Smith",
                     "--corrections", corr, "--out", out])
        with open(out, encoding="utf-8") as f:
            return f.read(), said.getvalue()

    def entry(self, store, cite):
        m = re.search(r'\(:cite "%s".*?\)\s*(?=\(:cite|\)\s*:)' % re.escape(cite),
                      store, re.S)
        return m.group() if m else ""

    def test_a_range_in_the_answer(self):
        # 1005a10: `τὸ … τὸ E' names no word; the answer τὰ … τὰ is a range
        line = "χωριστόν, ὥσπερ ἴσως οὐκ ἔστιν ἀλλὰ τὰ μὲν πρὸς ἓν τὰ"
        store, _ = self.run_with(
            [("1005a0010-", line)], [("1005a.10", line)],
            [("1005a0010-", "10 τὸ … τὸ %s" % W)],
            [{"cite": "1005a.10", "note": "10 τὸ … τὸ W", "lemma": "τὰ … τὰ]"}])
        e = self.entry(store, "1005a.10")
        self.assertIn(':tlg-end-cite "1005a.10"', e)
        self.assertIn(':tlg-end-occurrence 2', e)

    def test_bis_runs_to_the_second(self):
        # 987a9: `παρʼ ὧν bis Ab', the line has παρὰ τῶν twice
        line = "ταύτην παρὰ τῶν μὲν μίαν παρὰ τῶν δὲ δύο. μέχρι μὲν"
        store, _ = self.run_with(
            [("0987a0009-", line)], [("987a.9", line)],
            [("0987a0009-", "9 παρʼ ὧν bis %s" % W)],
            [{"cite": "987a.9", "note": "9 παρʼ ὧν bis W",
              "lemma": "παρὰ τῶν]"}])
        e = self.entry(store, "987a.9")
        self.assertIn(':tlg-end-words "τῶν"', e)
        self.assertIn(':tlg-end-occurrence 2', e)

    def test_bis_of_a_word_the_line_has_once(self):
        # a witness writing it twice: nothing to run to
        line = "ἄρτιον. ἔτι τὰ μὲν ἔχει τὸ ὑποκείμενον ὡρισμένον, τὰ δ'"
        store, _ = self.run_with(
            [("1055b0025-", line)], [("1055b.25", line)],
            [("1055b0025-", "25 ὡρισμένον bis %s" % W)])
        self.assertIn(':tlg-end-cite nil', self.entry(store, "1055b.25"))

    def test_the_end_read_whole(self):
        # `ὃ … τίνι εἷς': the range ends at εἷς, not at τίνι
        line = "ὃ μὲν οὖν ἐκ τίνι εἷς ἐστιν"
        store, _ = self.run_with(
            [("1044a0003-", line)], [("1044a.3", line)],
            [("1044a0003-", "3 ὃ … τίνι εἷς %s: om. %s" % (W, T))])
        self.assertIn(':tlg-end-words "εἷς"', self.entry(store, "1044a.3"))

    def test_out_of_order_reported(self):
        # 989a5: an answer on τῶν, then Ross's note on ἠξίωσε τῶν before it
        line = "μάτων· οὐθεὶς γοῦν ἠξίωσε τῶν ἓν λεγόντων γῆν εἶναι"
        _, said = self.run_with(
            [("0989a0005-", line)], [("989a.5", line)],
            [("0989a0005-", "5 γὰρ %s" % W),
             ("0989a0005-", "ἠξίωσε τῶν %s: τῶν %s" % (W, T))],
            [{"cite": "989a.5", "note": "5 γὰρ W", "lemma": "λεγόντων]"}])
        self.assertIn("out of the line's order", said)
        self.assertIn("989a.5", said)


class Readings(unittest.TestCase):
    """Ross's readings without a lemma, which were asked about as another
    work's notes: 269 of them in the Metaphysics."""

    def test_kin(self):
        n = oa.norm
        # the same stem, another ending
        self.assertTrue(oa.kin(n("ὑπολαμβάνομεν"), n("ὑπολαμβάνεσθαι")))
        self.assertTrue(oa.kin(n("μόνον"), n("μόνη")))
        # one inside the other
        self.assertTrue(oa.kin(n("ταύταις"), n("αὗται")))
        # the same ending, another stem
        self.assertTrue(oa.kin(n("οἰόμεθα"), n("ἡγούμεθα")))
        self.assertTrue(oa.kin(n("λαμβανομένων"), n("λεγομένων")))
        # NOT KIN: words with nothing but a short ending in common
        self.assertFalse(oa.kin(n("πόλεμον"), n("λόγον")))
        self.assertFalse(oa.kin(n("θαυμαστοποιικὸν"), n("σοφιστικὸν")))

    def ask(self, line, note):
        notes = [("m", [(note, False)])]
        return oa.strays(notes, {"m": "1063a0001-"},
                         [((1063, "a", 1), line)], {"Ab": "Laur. 87.12"})[1]

    def test_a_reading_and_its_witness_not_asked(self):
        self.assertEqual(self.ask("τὸ μὲν οὖν ἔστιν", "1063a 1 μηδὲ Ab"), [])
        self.assertEqual(self.ask("τὸ μὲν οὖν ἔστιν", "τε Ab"), [])
        # A RANGE IN THE REFERENCE, and a scholar for the witness
        self.assertEqual(self.ask("τὸ μὲν οὖν ἔστιν",
                                  "988a 1–2 οὐκ ἄρʼ Susemihl"), [])
        # A CONJECTURE with `ci.'
        self.assertEqual(self.ask("τὸ μὲν οὖν ἔστιν", "20 δὴ ci. Bonitz"),
                         [])

    def test_a_lemma_elsewhere_still_asked(self):
        # ANOTHER WORK'S, as the Sophist's were in the Statesman: a lemma
        # and a reference, no word near the line
        self.assertEqual(self.ask("τὸ μὲν οὖν ἔστιν",
                                  "θαυμαστοποιικὸν vide ad 224 a 4"), [0])


def load_tool(name):
    s = importlib.util.spec_from_file_location(
        name.replace("-", "_"), os.path.join(HERE, name + ".py"))
    m = importlib.util.module_from_spec(s)
    s.loader.exec_module(m)
    return m


class OneLetterWords(unittest.TestCase):
    def test_an_ordinal_on_the_article(self):
        # ἡ and ἢ are words with an ordinal; a bare letter is not
        self.assertEqual(oa.ordinal_of("ἡ alt. om. J"), 2)            # 1089a35
        self.assertEqual(oa.ordinal_of("ἡ alt.… 32 ταύτης in marg. J"), 2)
        self.assertEqual(oa.ordinal_of("tertium ε om. E"), 1)


class LexicalWord(unittest.TestCase):
    """A one-word lemma on its own word, by breathing and iota subscript."""

    def test_the_word_itself_on_the_line(self):
        # 1019a16, `ἡ ἐν ἑτέρῳ ἢ ᾗ ἕτερον, οἷον ἡ'
        line = "ἡ ἐν ἑτέρῳ ἢ ᾗ ἕτερον, οἷον ἡ".split()
        b = [(w, oa.norm(w), (1019, "a", 16)) for w in line]
        lines = {(1019, "a", 16): (0, len(b) - 1)}
        self.assertEqual(oa.lexical_alternative(b, lines, 0, "ἢ"), 3)
        self.assertEqual(oa.lexical_alternative(b, lines, 0, "ᾗ"), 4)
        self.assertEqual(oa.lexical_alternative(b, lines, 0, "ἡ"), 0)
        # an accent added by an enclitic is the same word: ἥ τε (1013a20)
        b2 = [(w, oa.norm(w), (1013, "a", 20)) for w in "διὸ ἥ τε φύσις".split()]
        self.assertEqual(oa.lexical_alternative(
            b2, {(1013, "a", 20): (0, 3)}, 1, "ἡ"), 1)


class Chapters(unittest.TestCase):
    """The OCT's chapters, from OSEO's bold numbers: the TLG has none."""

    def book(self, rows):
        """A book's page: a title, then ROWS of (MILESTONE, TEXT, BOLD)."""
        out = ['<html><body><div class="div1"><h2><span sortable-milestone='
               '"title-" id="t" class="lineMilestone"></span>Ζ</h2>'
               '<span sortable-milestone="1037b0007-" id="t0" '
               'class="lineMilestone"></span>']
        for n, (ms, text, bold) in enumerate(rows):
            out.append('<li>%s<span sortable-milestone="%s" id="m%d" '
                       'class="lineMilestone"></span><span class="textNode">'
                       '%s</span></li>' % ("<b>%s</b>" % bold if bold else "",
                                           ms, n, text))
        out.append('</div></body></html>')
        p = oa.Page()
        p.feed("".join(out))
        return p

    def test_by_the_line_after_the_number(self):
        p = self.book([("1037b0008-", "Νῦν δὲ λέγωμεν", "12"),
                       ("1037b0009-", "περὶ ὁρισμοῦ", None),
                       ("1038b0001-", "Ἐπεὶ δὲ περὶ", "3")])
        chapters, said = oa.chapters_of(p)
        # Ζ's 13 printed `3', and said; no chapter 1 before the first line
        self.assertEqual(chapters, [{"cite": "1037b.8", "chapter": 12},
                                    {"cite": "1038b.1", "chapter": 13}])
        self.assertTrue(any("13 printed `3'" in x for x in said))

    def test_the_first_chapter_unmarked(self):
        p = self.book([("1042a0003-", "Ἐκ δὴ τῶν εἰρημένων", None),
                       ("1042b0009-", "Ἐπεὶ δʼ ἡ μὲν", "2"),
                       ("1043a0029-", "Δεῖ δὲ μὴ ἀγνοεῖν", "4")])
        chapters, said = oa.chapters_of(p)
        # chapter 1 at the first line WITH TEXT, not the empty one before
        self.assertEqual([(c["cite"], c["chapter"]) for c in chapters],
                         [("1042a.3", 1), ("1042b.9", 2), ("1043a.29", 4)])
        # and none on a page that is not a book's beginning
        p.titled = False
        self.assertEqual(oa.chapters_of(p)[0][0]["chapter"], 2)
        self.assertTrue(any("no chapter 3 marked" in x for x in said))


class Proposals(unittest.TestCase):
    """tools/propose-lemmata.py: the words a reading without a lemma is
    about, on Ross's own examples."""

    pl = load_tool("propose-lemmata")

    def best(self, reading, line):
        r = [(w, oa.norm(w)) for w in reading.split()]
        tokens = [(w, n, 0) for w, n in oa.words(line)]
        props = self.pl.elsewhere(self.pl.proposals(r, tokens))
        p = props[0]
        return " ".join(t[0] for t in tokens[p[1]:p[2]]), p[3]

    def test_a_particle_inside_another(self):
        # μὲν Ab at 1047b7 is the line's μέντοι, not its οὐ
        line = "μετρηθῆναι οὐ μέντοι μετρηθήσεσθαι—ὁ μὴ λογιζόμενος τὸ"
        self.assertEqual(self.best("μὲν", line)[0], "μέντοι")
        # its head before its tail: μηδὲ Ab at 1063a1 is about μὴ
        line = "τὸ αὐτὸ φαίνεται τοῖς μὲν γλυκὺ τοῖς δὲ τοὐναντίον, μὴ"
        self.assertEqual(self.best("μηδὲ", line)[0], "μὴ")
        # and Ross's οὐκέτι for the witnesses' οὐκ ἔστι (1043b30)
        line = "ἐάν τε νοητὴ ᾖ· ἐξ ὧν δ' αὕτη πρώτων, οὐκέτι, εἴπερ τὶ"
        self.assertEqual(self.best("οὐκ ἔστι", line)[0], "οὐκέτι")

    def test_what_is_proposed_for(self):
        r = lambda t: self.pl.reading_of(t, {})
        # a question asks about a word of the line (1044a32)
        self.assertEqual(r("an δέ?"),
                         (["δέ"], "a question: the word it asks about"))
        # the first of several readings (1009b22), with its hand (986a8),
        # its count (987a9) or what a scribe did (1020a8)
        self.assertEqual(r("ἔχη E: εἶχον Γ")[0], ["ἔχη"])
        self.assertEqual(r("ἡ δεκὰς τελεία δοκεῖ in marg. E1")[0],
                         ["ἡ", "δεκὰς", "τελεία", "δοκεῖ"])
        self.assertEqual(r("παρʼ ὧν bis Ab")[0], ["παρʼ", "ὧν"])
        self.assertEqual(r("ἕν τε fecit E")[0], ["ἕν", "τε"])
        # a note that names its word is not proposed for
        for t in ["ταῦτα] τὰ Kb", "οὐδʼ om. Ab",
                  "post ἑτέρας add. λέγειν Ab, λέγει J2"]:
            self.assertEqual(r(t), (None, None))

    def test_one_word(self):
        line = "ἐστίν, καὶ διὰ τοῦτο τὴν τέχνην τῆς ἐμπειρίας ἡγούμεθα"
        self.assertEqual(self.best("οἰόμεθα", line)[0], "ἡγούμεθα")
        self.assertEqual(self.best("ὑπολαμβάνομεν",
                                   "τοὺς τοιούτους ἐκείνων ὑπολαμβάνεσθαι "
                                   "διὰ τὸ μὴ πρὸς")[0], "ὑπολαμβάνεσθαι")
        # A BREATHING is a reading, not the text's own word
        self.assertEqual(self.best("αὐτῆς", "αὑτῆς ἕνεκεν καὶ τοῦ εἰδέναι")[0],
                         "αὑτῆς")

    def test_order_addition_omission(self):
        self.assertEqual(self.best("ἐστὶ σοφία",
                                   "σοφία ἐστίν. εἰ δὴ λάβοι τις")[0],
                         "σοφία ἐστίν")
        word, why = self.best("τὸ τὸν", "κατὰ τὸ ἔχειν αὐτοὺς")
        self.assertEqual((word, why.split(";")[0]), ("τὸ", "adds τὸν"))
        # THE TEXT'S OWN WORDS ARE THE ANCHOR: `τῷ ἐλαχίστῳ' is about the
        # text's τῷ ἐλαχίστῳ, not a τι near it
        word, why = self.best("τῷ ἐλαχίστῳ", "ἐλαχίστῳ μὴ τι τῷ ἐλαχίστῳ")
        self.assertIn("ἐλαχίστῳ", word)

    def best_on(self, reading, before, line, after):
        r = [(w, oa.norm(w)) for w in reading.split()]
        tokens = [(w, n, off) for off, text in ((-1, before), (0, line),
                                                 (1, after))
                  for w, n in oa.words(text)]
        props = self.pl.elsewhere(self.pl.proposals(r, tokens))
        return " ".join(t[0] for t in tokens[props[0][1]:props[0][2]]) \
            if props else None

    def test_its_own_line(self):
        # 980b24: recc.'s καί is for the line's κἂν, not the next line's καὶ
        self.assertEqual(self.best_on(
            "καὶ", "μανθάνειν ὅσα μὴ δύναται τῶν ψόφων ἀκούειν",
            "κἂν εἴ τι τοιοῦτον ἄλλο γένος ζῴων ἔστι), μανθάνει",
            "δ' ὅσα πρὸς τῇ μνήμῃ καὶ ταύτην ἔχει τὴν αἴσθησιν"), "κἂν")
        # 1015a16: Ab's τῶ is for the line's τὸ, not the τῷ beginning the
        # next line, reached by a stretch starting on the line's last word
        self.assertEqual(self.best_on(
            "τῶ", "ἡ γὰρ ὕλη τῷ ταύτης",
            "δεκτικὴ εἶναι λέγεται φύσις, καὶ αἱ γενέσεις καὶ τὸ φύεσθαι",
            "τῷ ἀπὸ ταύτης εἶναι κινήσεις"), "τὸ")

    def test_another_form_of_the_word(self):
        d = tempfile.mkdtemp()
        forms = os.path.join(d, "greek-analyses.txt")
        with open(forms, "w", encoding="utf-8") as f:
            f.write("e)sti/\t{1234 9 ei)mi/\tto be\tpres ind act 3rd sg}\n"
                    "ei)/h\t{1234 9 ei)mi/\tto be\tpres opt act 3rd sg}\n"
                    "sumbai/nein\t{999 9 sumbai/nw\tto meet\tpres inf}\n"
                    "sumbh=nai\t{999 9 sumbai/nw\tto meet\taor inf}\n"
                    "lu/w\t{5 9 lu/w\tloose\tpres ind}\n")
        self.pl.LEMMATA.clear()
        # ONLY THE FORMS NEEDED are kept
        self.pl.load_lemmata(forms, {oa.norm(w) for w in
                                     ("ἐστί", "εἴη", "συμβαίνειν",
                                      "συμβῆναι")})
        self.assertNotIn(oa.norm("λύω"), self.pl.LEMMATA)
        try:
            # 983a7: Ab's ἐστί for the text's εἴη
            score, why = self.pl.likeness(("ἐστί", oa.norm("ἐστί")),
                                          ("εἴη", oa.norm("εἴη")))
            self.assertGreaterEqual(score, 75)
            self.assertIn("ειμι", why)
            # 983a1: a present for an aorist
            self.assertIn("another form", self.pl.likeness(
                ("συμβαίνειν", oa.norm("συμβαίνειν")),
                ("συμβῆναι", oa.norm("συμβῆναι")))[1])
        finally:
            self.pl.LEMMATA.clear()
        # WITHOUT THE ANALYSES, the same beginning, weakly
        score, why = self.pl.likeness(("συμβαίνειν", oa.norm("συμβαίνειν")),
                                      ("συμβῆναι", oa.norm("συμβῆναι")))
        self.assertTrue(0 < score < 55)

    def test_after_the_note_before(self):
        # THE NOTES ON A LINE ARE IN ITS ORDER: a stretch may not start
        # before FLOOR, the place of the note before
        r = [("ἐστί", oa.norm("ἐστί"))]
        line = "ἐπιστημῶν ἐστί, κἂν εἴ τις τῶν θείων ἐστίν"
        tokens = [(w, n, 0) for w, n in oa.words(line)]
        at = [n for _, n, _ in tokens].index(oa.norm("εἴ"))
        props = self.pl.elsewhere(self.pl.proposals(r, tokens, floor=at))
        self.assertTrue(all(q[1] >= at for q in props))
        self.assertEqual(tokens[props[0][1]][0], "ἐστίν")

    def test_keep_your_changes(self):
        d = tempfile.mkdtemp()
        given = os.path.join(d, "given.org")
        yours = os.path.join(d, "yours.org")
        head = ("** 980b.24 · καὶ recc.  :medium:\n:PROPERTIES:\n"
                ":CITE: 980b.24\n:NOTE: 24 καὶ recc.\n")
        with open(given, "w", encoding="utf-8") as f:
            f.write("* Book I\n" + head + ":LEMMA: μνήμῃ καὶ\n:END:\n")
        with open(yours, "w", encoding="utf-8") as f:
            f.write("* Book I\n" + head + ":LEMMA: κἂν\n:END:\n")
        self.assertEqual(self.pl.edits_of(yours, given),
                         {("980b.24", "24 καὶ recc."): "κἂν"})
        # A LIST WITH :PROPOSED: needs no other to tell your changes
        with open(yours, "w", encoding="utf-8") as f:
            f.write("* Book I\n" + head + ":LEMMA:\n:PROPOSED: κἂν\n"
                    ":END:\n")
        self.assertEqual(self.pl.edits_of(yours),
                         {("980b.24", "24 καὶ recc."): ""})

    def test_read_back(self):
        lc = load_tool("lemmata-to-corrections")
        d = tempfile.mkdtemp()
        org = os.path.join(d, "l.org")
        with open(org, "w", encoding="utf-8") as f:
            f.write("* Book I\n"
                    "** 981b.8 · οἰόμεθα recc.  :low:\n:PROPERTIES:\n"
                    ":CITE: 981b.8\n:NOTE: οἰόμεθα recc.\n:LEMMA: ἡγούμεθα\n"
                    ":END:\n- why :: the same ending\n"
                    "** 983a.7 · ἐστί Ab  :low:\n:PROPERTIES:\n"
                    ":CITE: 983a.7\n:NOTE: 7 ἐστί Ab\n:LEMMA:\n:END:\n")
        out = os.path.join(d, "c.json")
        with open(out, "w", encoding="utf-8") as f:
            json.dump([{"cite": "981b.8", "note": "οἰόμεθα recc.",
                        "exclude": True},
                       {"cite": "980a.1", "printed": "x", "as": "y"}], f)
        import contextlib, io
        with contextlib.redirect_stdout(io.StringIO()):
            lc.main([org, out])
        with open(out, encoding="utf-8") as f:
            got = json.load(f)
        # THE LIST IS THE LATER WORD for its notes; the rest kept
        self.assertIn({"cite": "981b.8", "note": "οἰόμεθα recc.",
                       "lemma": "ἡγούμεθα]"}, got)
        self.assertIn({"cite": "983a.7", "note": "7 ἐστί Ab", "lemma": ""},
                      got)
        self.assertIn({"cite": "980a.1", "printed": "x", "as": "y"}, got)
        self.assertEqual(len(got), 3)
        self.assertTrue(os.path.exists(out + ".before-lemmata"))


class TlgPosition(unittest.TestCase):
    """Where the TLG prints each lemma, for a tool setting the TLG's text
    with the apparatus: the line, the words and their occurrence on it, and
    for a range its end.  With the same edition, the note's own line."""

    run_book = Whole.run_book

    def entry(self, store, cite):
        """The fields of the entry filed at CITE, as a dict of strings."""
        m = re.search(r'\(:cite "%s".*?:tlg-cite (\S+) :tlg-words ("[^"]*"|nil)'
                      r' :tlg-occurrence (\S+) :tlg-end-cite (\S+)'
                      r' :tlg-end-words ("[^"]*"|nil) :tlg-end-occurrence (\S+)'
                      r' :tlg-lemma ("[^"]*"|nil)' % re.escape(cite), store,
                      re.S)
        self.assertIsNotNone(m, "no entry at %s" % cite)
        keys = ("cite", "words", "occurrence", "end-cite", "end-words",
                "end-occurrence", "lemma")
        return {k: v.strip('"') for k, v in zip(keys, m.groups())}

    def test_a_reference_before_the_lemma(self):
        # `981a 2' AT THE HEAD OF THE NOTE: no lemma was read past it, and
        # nothing was looked for -- 180 found of Metaphysics A's 581
        line = "καὶ ἡ τέχνη καὶ ἡ ἐπιστήμη"
        store = self.run_book([("0981a0002-", line)], [("981a.2", line)],
                              [("0981a0002-", "981a 2 καὶ alt. %s: ἡ %s"
                                % (W, T))])
        e = self.entry(store, "981a.2")
        self.assertEqual((e["cite"], e["words"], e["occurrence"]),
                         ("981a.2", "καὶ", "2"))

    def test_a_range(self):
        line = "καὶ διὰ τοῦτο ταῦτα φρονιμώτερα καὶ μαθητικώτερα"
        store = self.run_book([("0980b0021-", line)], [("980b.21", line)],
                              [("0980b0021-", "ταῦτα … καὶ %s: τὰ μὲν %s"
                                % (W, T))])
        e = self.entry(store, "980b.21")
        self.assertEqual((e["words"], e["occurrence"]), ("ταῦτα", "1"))
        # the line's SECOND καί, the first standing before ταῦτα
        self.assertEqual((e["end-cite"], e["end-words"],
                          e["end-occurrence"]), ("980b.21", "καὶ", "2"))
        self.assertEqual(e["lemma"], "ταῦτα … καὶ")

    def test_a_bare_reading_keeps_its_line(self):
        # `ποιεῖν W' is W's reading of the line's ποιεῖ: not the next line's
        # ποιεῖν, which a search for it as a lemma found
        store = self.run_book(
            [("0981b0003-", "ποιεῖ μὲν ἄψυχα"), ("0981b0004-", "ποιεῖν δέ")],
            [("981b.3", "ποιεῖ μὲν ἄψυχα"), ("981b.4", "ποιεῖν δέ")],
            [("0981b0003-", "ποιεῖν %s" % W)])
        e = self.entry(store, "981b.3")
        self.assertEqual(e["words"], "ποιεῖ")
        self.assertIn('"ποιεῖ] ποιεῖν W"', store)

    def test_not_the_page_before(self):
        # WITH THE SAME EDITION the note's line is the TLG's: OSEO files a
        # Plato note a page late, not a Ross note
        store = self.run_book(
            [("0988a0005-", "οὐ γὰρ ἔστιν"), ("0989a0005-", "οὐδὲ μέν")],
            [("988a.5", "οὐ γὰρ ἔστιν"), ("989a.5", "οὐδὲ μέν")],
            [("0989a0005-", "γὰρ %s: δὲ %s" % (W, T))])
        self.assertIn('(:cite "989a.5"', store)
        self.assertNotIn('(:cite "988a.5"', store)

    def test_a_reading_differing_in_accents(self):
        # `ταῦτα' is a reading of ταὐτὰ: the same letters, another word
        line = "ταὐτὰ λέγειν ἐν τοῖς ὅροις"
        al = oa.Aligned([((1038, "a", 21), line)], [((1038, "a", 21), line)])
        # without them, ταὐτὰ alone is taken for the reading itself, and
        # passed over for a stretch a word too long
        self.assertNotEqual(al.find_variant((1038, "a", 21),
                                            [oa.norm("ταῦτα")]), (0, 1))
        self.assertEqual(al.find_variant((1038, "a", 21), [oa.norm("ταῦτα")],
                                         printed=[oa.accented("ταῦτα")]),
                         (0, 1))

    def test_a_witness_reading_before_the_colon(self):
        # neither side the text's: `εἴ τι W: ἥτις T' is about εἴ τις
        line = "ἐπιστημῶν ἐστί, κἂν εἴ τις τῶν θείων εἴη"
        store = self.run_book([("0983a0007-", line)], [("983a.7", line)],
                              [("0983a0007-", "εἴ τι %s: ἥτις %s" % (W, T))])
        self.assertIn('"εἴ τις] εἴ τι W: ἥτις T"', store)
        self.assertEqual(self.entry(store, "983a.7")["words"], "εἴ τις")

    def test_over_a_line_break_whole(self):
        # `τούτων τῶν' over the break, the TLG cutting τού- | των: given
        # whole, to be found across the two lines, and no end of its own
        store = self.run_book(
            [("0989b0009-", "εἶχε γὰρ ἄν τι τούτων"),
             ("0989b0010-", "τῶν χρωμάτων")],
            [("989b.9", "εἶχε γὰρ ἄν τι τού-"),
             ("989b.10", "των τῶν χρωμάτων")],
            [("0989b0009-", "τούτων τῶν %s: τῶν τούτων %s" % (W, T))])
        e = self.entry(store, "989b.9")
        self.assertEqual(e["words"], "τούτων τῶν")
        self.assertEqual(e["end-cite"], "nil")


class Dump(unittest.TestCase):
    """tools/dump-to-tsv.py on a Diogenes dump."""

    def test_speaker_kept_out_title_left_out(self):
        import subprocess
        d = tempfile.mkdtemp()
        dump = os.path.join(d, "dump.txt")
        with open(dump, "w", encoding="utf-8") as f:
            f.write("Thucydides Hist. (c. 5 B.C.), Historiae (0003: 001)\n"
                    "Book t, chapter 1, section 1, line 1\n\n"
                    "5.t.1.1                         {ΙΣΤΟΡΙΩΝ Ε}\n"
                    "5.88.1.1        {ΜΗΛ.} Εἰκὸς μὲν καὶ ξυγγνώμη\n"
                    "              ἐπὶ πολλὰ καὶ λέγοντας\n")
        out = subprocess.run(
            [sys.executable, os.path.join(HERE, "dump-to-tsv.py"), dump],
            capture_output=True, text=True, encoding="utf-8").stdout
        self.assertEqual(out.splitlines(),
                         ["5.88.1.1\tΕἰκὸς μὲν καὶ ξυγγνώμη",
                          "5.88.1.2\tἐπὶ πολλὰ καὶ λέγοντας"])


if __name__ == "__main__":
    unittest.main(verbosity=1)
