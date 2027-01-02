;;; classicist-query.el --- a query of elements -*- lexical-binding: t -*-

;; Copyright (C) 2026 Victor Gonçalves de Sousa

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;;; Commentary:

;; WHAT THE TLG CALLS AN ADVANCED PROXIMITY SEARCH, without the limit of
;; three elements: a word, a lemma, a lemma narrowed by its morphology, or a
;; word that must NOT appear, as many of them as a reader wants, within a
;; sentence or a paragraph or so many lines.
;;
;; AND IT NEEDS NOTHING LEMMATISED.  A lemma is expanded into its attested
;; forms on the LEMMA's side, out of the Perseus word lists that Diogenes
;; ships and Morpheus built -- `diogenes--get-all-forms' returns every form
;; with its parse -- and the corpus is then searched for those forms.  So the
;; TLG's hundred million words are searchable by lemma although not a word of
;; them is tagged.
;;
;; WHICH IS ALSO THE BOUNDARY.  A lemma narrowed by morphology works, because
;; the narrowing happens over a list already in hand.  A morphology with NO
;; lemma -- `any aorist participle' -- does not: that wants every token in
;; the corpus parsed, which is what the Diorisis corpus IS and the TLG is
;; not.  `diorisis-query' answers those, over ten million words, and can
;; measure distance in syntactic nodes besides.  The two are complements: the
;; TLG has the scale, Diorisis has the parse.
;;
;; THIS FILE IS WHAT RUNS A QUERY, and the search tab is where one is
;; written: `classicist-search-tab.el' fills a hidden buffer of this mode with
;; the elements and runs them from here.  A buffer of its own for composing a
;; query, older than the tab, is gone; its commands open a search tab.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'ucs-normalize)

;; THE BASE'S.  The word lists are its, and so is the expansion: this file
;; asks and filters and builds nothing of its own.
(declare-function diogenes--get-all-forms "diogenes-lemmata" (lemma lang))
(declare-function diogenes--get-all-lemmata "diogenes-lemmata" (lang))
(declare-function diogenes--utf8-to-beta "diogenes-utils" (str))
(declare-function diogenes--beta-to-utf8 "diogenes-utils" (str))
(declare-function diogenes--strip-diacritics "diogenes-utils" (str))
(declare-function diogenes--probable-corpus-language "diogenes-search"
                  (type))
(declare-function classicist-feature-p "classicist-groups" (feature))
;; TRANSIENT'S, WITH AN UNSPECIFIED ARGLIST -- t t.  `transient-append-suffix'
;; takes an optional fourth argument, and writing three declared three
;; REQUIRED and the compiler then objected to the call.  A third party's
;; signature is not ours to track: `t t' says the function exists and where,
;; which is all `check-declare' verifies and all this needs.
(declare-function transient-append-suffix "transient" t t)
(declare-function transient-get-suffix "transient" t t)
;; AND `diogenes--tr--type' IS IN lisp-utils AND NOT IN search.  Guessed from
;; where the menus are, which is not where a one-line reader of the transient
;; scope lives -- the same mistake as naming `diogenes-lisp-utils' for
;; `diogenes--probable-corpus-language', which is in search.  The lesson is
;; to look, not to reason about which file a function belongs in.
(declare-function diogenes--tr--type "diogenes-lisp-utils" ())
;; AND THE SEARCH ITSELF, which is the base's: this file composes a plist and
;; hands it over, and writes no Perl and no search of its own.
(declare-function diogenes--list->perl "diogenes-perl-interface"
                  (lst &optional ref))
(defvar diogenes-perl-min-version)
(defvar diogenes--search-active-block)
(declare-function diogenes--do-search "diogenes-search"
                  (options-or-pattern &optional authors-plist))
(declare-function diogenes--do-wordlist-search "diogenes-search"
                  (options word-list &optional authors-plist))
(declare-function diogenes--search-whole-p "diogenes-search" (type))
(declare-function classicist-search-tab-open-spec "classicist-search-tab" (spec))
(declare-function classicist-search-tab-open-corpus "classicist-search-tab" (corpus))
(declare-function classicist-search-tab-load "classicist-search-tab" ())
(declare-function diogenes--search-select-authors "diogenes-search"
                  (type &optional simple callback))


;;;; Options

(defgroup classicist-query ()
  "A query of several elements over the Diogenes corpora."
  :group 'classicist)

(defvar classicist-query-context "sentence"
  "How near the elements must be to one another.

`sentence\\=', `paragraph\\=', `clause\\=' or `phrase\\=', or a number of lines.
SET BY THE SEARCH TAB for each search, from its own Within; what a new tab
begins with is `classicist-search-tab-default-context\\='.")

(defun classicist-query--engine-context (&optional context)
  "CONTEXT, or `classicist-query-context\\=', as `Base.pm\\=' takes it.

THE FULL NAME, and a number of lines as `3 lines\\=', which is also how the
search tab keeps one.  `sent\\=' and `para\\=' are
this file\\='s old names, still in a reader\\='s customisation or a saved query:
`Base.pm\\=' matches its context against `sentence|paragraph|clause|phrase|
level|N lines\\=' and dies on anything else."
  (let ((context (or context classicist-query-context)))
    (pcase context
      ((or "sent" "sentence") "sentence")
      ((or "para" "paragraph") "paragraph")
      ((or "clause" "phrase" "level") context)
      ((pred integerp) (format "%d line%s" context (if (= context 1) "" "s")))
      ((and (pred stringp) (pred (string-match-p "\\`[0-9]+\\(?: lines?\\)?\\'")))
       (classicist-query--engine-context (string-to-number context)))
      (_ "sentence"))))
;;;; An element

;; AN ELEMENT IS A PLIST, as a Diorisis query element is, and deliberately
;; the same keys where they mean the same thing -- `:kind', `:value',
;; `:negate' -- so that a query built for one corpus can be read by the code
;; that sends it to the other.  What is not shared is `:morph', which here
;; narrows a lemma's forms and there is a column in a database.
;;
;;   :kind    `word', `lemma' or `lemma-morph'
;;   :value   the word, or the lemma
;;   :morph   the features chosen, for `lemma-morph'
;;   :negate  non-nil for an element that must NOT appear
;;   :forms   what the lemma expanded to, kept so that it is expanded once
;;   :lang    "greek" or "latin", the corpus's

;;;; Choosing the morphology

;; WHAT CAN GO WITH WHAT, and nothing more.  A participle has no person, an
;; infinitive has neither person nor case, a finite verb has no case, and a
;; noun has no tense, mood or voice.  Offering all nine categories always
;; would ask a reader to know that; offering only the ones that can apply
;; tells them.
;;
;; A CAGE WOULD BE WORSE THAN A LIST, though.  A reader may want the plurals
;; of a word whether participle or finite, and a hierarchy that made them
;; choose a mood first to reach `number' would be answering a question they
;; did not ask.  So nothing is required: every category is optional, the
;; choices narrow what remains, and `plural' alone is a perfectly good
;; morphology.
;;
;; AND `MOOD' IS WHERE THE BRANCH IS.  In this tagset the participle and the
;; infinitive ARE moods -- position 5 holds `ind subj opt imperat inf part' --
;; so `is it a participle, an infinitive or a finite form' is not a question
;; before the mood but the mood question itself.  Which is why choosing
;; `part' is what makes `case' available and takes `person' away.
;;
;; THE NAMES ARE MORPHEUS', not the Diorisis database's.  This filters the
;; analyses the word list carries, and those are Morpheus' strings -- `aor
;; part act masc nom sg'.  An earlier version of this read the features with
;; `diorisis-read-morphology', whose vocabulary is the database's columns and
;; whose values would have matched nothing here.

(defconst classicist-query--categories
  '((pos     "part of speech"
             ("noun" "verb" "adjective" "adverb" "article" "particle"
              "conjunction" "preposition" "pronoun" "numeral"
              "interjection" "punctuation"))
    (mood    "mood, or participle or infinitive"
             ("ind" "subj" "opt" "imperat" "inf" "part"))
    (tense   "tense"
             ("pres" "imperf" "fut" "aor" "perf" "plup" "futperf"))
    (voice   "voice" ("act" "mid" "pass" "mp"))
    (person  "person" ("1st" "2nd" "3rd"))
    (number  "number" ("sg" "pl" "dual"))
    (gender  "gender" ("masc" "fem" "neut"))
    (kase    "case" ("nom" "gen" "dat" "acc" "voc" "loc"))
    (degree  "degree" ("comp" "superl")))
  "The categories, what to call each, and its values.

`kase\=' AND NOT `case\=', which is a special form in Emacs Lisp and would
read oddly in a `pcase\=' beside it.  The name is internal; a reader sees
`case\='.")

(defun classicist-query--categories-open (chosen)
  "Which categories may still be chosen, given CHOSEN.

CHOSEN is an alist of category and value.  What comes back is the categories
that can APPLY -- and a category already answered is offered again, so that a
reader may change their mind without starting over."
  (let* ((pos (cdr (assq 'pos chosen)))
         (mood (cdr (assq 'mood chosen)))
         (nominal (member pos '("noun" "adjective" "pronoun" "article"
                                "numeral")))
         (verbal (equal pos "verb"))
         ;; A PARTICIPLE IS AN ADJECTIVE WITH A TENSE, and an infinitive a
         ;; noun with one: that is what having a case, or not, comes to.
         (participle (equal mood "part"))
         (infinitive (equal mood "inf"))
         (finite (member mood '("ind" "subj" "opt" "imperat")))
         (uninflected (member pos '("adverb" "particle" "conjunction"
                                    "preposition" "interjection"
                                    "punctuation"))))
    (seq-filter
     (lambda (entry)
       (pcase (car entry)
         ('pos t)
         ;; NOTHING ELSE APPLIES TO AN UNINFLECTED WORD, which is what makes
         ;; it uninflected.
         ((guard uninflected) nil)
         ('mood (or verbal (not pos)))
         ('tense (or verbal (not pos)))
         ('voice (or verbal (not pos)))
         ;; PERSON IS THE FINITE VERB\='S ALONE.  A participle and an
         ;; infinitive have none, which is the whole of why they are not
         ;; finite.
         ('person (and (or verbal (not pos))
                       (not participle) (not infinitive)))
         ;; NUMBER IS ALMOST EVERYWHERE: a finite verb, a participle, a noun.
         ;; An infinitive has none.
         ('number (not infinitive))
         ;; GENDER AND CASE GO TOGETHER and belong to what declines: a noun,
         ;; an adjective, a participle.  Not a finite verb and not an
         ;; infinitive.
         ('gender (and (not finite) (not infinitive)
                       (or nominal participle (not pos))))
         ('kase (and (not finite) (not infinitive)
                     (or nominal participle (not pos))))
         ;; DEGREE IS THE ADJECTIVE\='S, and the adverb\='s -- which is
         ;; uninflected above and so never reaches here, the word list
         ;; recording a comparative adverb under its adjective.
         ('degree (or (equal pos "adjective") (not pos)))
         (_ t)))
     classicist-query--categories)))

(defun classicist-query--ask-one (category)
  "Ask CATEGORY\='s value, or nil for `any\='."
  (let* ((entry (assq category classicist-query--categories))
         (value (completing-read (format "%s (any if it does not matter): "
                                        (nth 1 entry))
                                 (append (nth 2 entry) '("any"))
                                 nil t)))
    (unless (equal value "any") value)))

(defun classicist-query-read-morphology (&optional _prompt)
  "Read a morphology, and return it as a string.

THE BRANCHES ARE ASKED IN ORDER AND THE REST IS A MENU.  Part of speech
first, then -- for a verb -- whether it is finite, a participle or an
infinitive, those two being what decide what else can apply.  Only after
them does a list appear, and by then it holds the categories that CAN apply
and no others.

Which is the difference between a hierarchy and a heap: the first thing a
reader was shown used to be all nine categories at once, and choosing among
them is the very knowledge the hierarchy exists to spare them.

`any\=' AT EITHER BRANCH LEAVES IT OPEN, so a reader who wants the plurals
of a word and does not care whether participle or finite answers `any\='
twice and then `number: pl\='.  Nothing is ever required.

WHAT COMES BACK is the values joined by commas, in no particular order:
`classicist-query--forms\=' compares them as a set."
  (let* ((chosen nil)
         ;; THE FIRST BRANCH.  Everything else in the tagset hangs on it: a
         ;; noun has no tense, a verb no case unless it is a participle.
         (pos (classicist-query--ask-one 'pos)))
    (when pos (push (cons 'pos pos) chosen))
    ;; THE SECOND, AND ONLY WHERE IT MEANS ANYTHING.  `mood\=' is where the
    ;; participle and the infinitive live in this tagset, so for a verb --
    ;; or for a part of speech left open -- it is asked next and decides
    ;; whether `person\=' or `case\=' follows.
    (when (or (null pos) (equal pos "verb"))
      (let ((mood (classicist-query--ask-one 'mood)))
        (when mood (push (cons 'mood mood) chosen))))
    ;; AND THEN WHAT IS LEFT, as a menu rather than a march: a reader who
    ;; wants only the plural should not answer `any\=' to six questions to
    ;; reach `number\='.
    (let ((done nil))
      (while (not done)
        (let* ((open (seq-remove
                      (lambda (entry) (memq (car entry) '(pos mood)))
                      (classicist-query--categories-open chosen)))
               (labels
                (append
                 (mapcar
                  (lambda (entry)
                    (let ((already (cdr (assq (car entry) chosen))))
                      (cons (format "%-24s %s" (nth 1 entry)
                                    (if already (format "[%s]" already) ""))
                            (car entry))))
                  open)
                 '(("done" . done))
                 (when chosen '(("start again" . reset))))))
          (if (null open)
              (setq done t)
            (let ((said (cdr (assoc
                              (completing-read
                               (if chosen
                                   (format "%s.  Narrow further: "
                                           (classicist-query--morph-said
                                            chosen))
                                 "Narrow by: ")
                               labels nil t)
                              labels))))
              (pcase said
                ('done (setq done t))
                ('reset (setq chosen nil)
                        (setq done t))
                (category
                 (let ((value (classicist-query--ask-one category)))
                   (setq chosen (assq-delete-all category chosen))
                   (when value
                     (push (cons category value) chosen))))))))))
    (and chosen (classicist-query--morph-string chosen))))

(defun classicist-query--morph-string (chosen)
  "CHOSEN as the comma-separated string the filter reads."
  (string-join (mapcar #'cdr (reverse chosen)) ","))

(defun classicist-query--morph-said (chosen)
  "CHOSEN in words, for the prompt."
  (string-join
   (mapcar (lambda (pair)
             (format "%s %s"
                     (nth 1 (assq (car pair) classicist-query--categories))
                     (cdr pair)))
           (reverse chosen))
   ", "))

;;;; Expanding a lemma, and narrowing it

(defun classicist-query--load-base ()
  "Load Diogenes, where nothing has yet.
A configuration that loads packages when they are first used has loaded none
of it when a query is the first thing asked for."
  (unless (fboundp 'diogenes--do-search)
    (require 'diogenes nil t)))

(defun classicist-query--entries (lemma lang)
  "The word-list entries for LEMMA in LANG, asking where there are several.

HOMOGRAPHS ARE SEVERAL ENTRIES.  `diogenes--get-all-forms\\=' answers a list
of them -- `(LEMMA RAW-LEMMA LEMMA-NR . ANALYSES)\\=' apiece -- because a
written lemma may be two words, and the forms of the two are not the same.

ALL OF THEM BY DEFAULT.  A reader searching for a lemma usually means the
word rather than one numbered sense, and the alternative -- being asked to
choose between `mu/w 1\\=' and `mu/w 2\\=' before seeing a hit -- asks them to
settle a question the search would have answered."
  (classicist-query--load-base)
  (let* ((beta (if (fboundp 'diogenes--utf8-to-beta)
                   (diogenes--utf8-to-beta lemma)
                 lemma))
         ;; THE ERROR IS REPORTED AND NOT SWALLOWED.  This wrapped both
         ;; attempts in `ignore-errors' and said "No lemma X in the greek
         ;; word list" for every failure -- including the one that matters,
         ;; which is the word list not being FOUND: `diogenes--get-all-forms'
         ;; raises where `diogenes--perseus-path' has nothing under it, and a
         ;; reader was told their lemma was missing from a file that was not
         ;; there.  So the first attempt keeps its error, and only the
         ;; SECOND -- the same lookup with the lemma unconverted, a guess at
         ;; what the list may hold -- is allowed to fail quietly.
         (entries (condition-case first
                      (diogenes--get-all-forms beta lang)
                    (error
                     (or (ignore-errors
                           (diogenes--get-all-forms lemma lang))
                         (signal (car first) (cdr first)))))))
    (unless entries
      (user-error
       (concat "No lemma %s in the %s word list."
               "  The list is Perseus' and lives under"
               " diogenes--perseus-path")
       lemma lang))
    entries))

(defun classicist-query--analyses (entries)
  "Every (FORM . PARSES) in ENTRIES, the homographs run together."
  (apply #'append (mapcar #'cdddr entries)))

(defun classicist-query--forms (entries &optional morph)
  "The forms in ENTRIES, narrowed to those matching MORPH.

MORPH IS A COMMA-SEPARATED STRING of features, as
`diorisis-read-morphology\\=' returns: `part,aor\\=' and `aor,part\\=' are one
question, the features being asked for one at a time and joined afterwards.
A form matches when EVERY feature appears in ONE of its parses -- not spread
across two, which would let a present participle answer for an aorist
indicative because the word has both.

NO MORPH IS EVERY FORM, which is what `every form of a lemma' means."
  (let* ((wanted (and morph (not (string-empty-p morph))
                      (split-string morph "[, ]+" t)))
         (out nil))
    (dolist (analysis (classicist-query--analyses entries))
      (let ((form (car analysis))
            (parses (cdr analysis)))
        (when (or (null wanted)
                  (seq-some (lambda (parse)
                              (classicist-query--parse-matches parse wanted))
                            parses))
          (push form out))))
    (seq-uniq (nreverse out))))

(defun classicist-query--parse-matches (parse wanted)
  "Whether PARSE has every feature in WANTED.

A PARSE IS A STRING of features as Morpheus writes them -- `aor part act
masc nom sg\\=' -- so a feature is matched as a WHOLE WORD in it.  As a
substring it would not do: `part\\=' is in `particle\\=' and means nothing like
it, which is the trap the Diorisis prompt spells out for the same two
values."
  (let ((text (if (listp parse) (string-join parse " ") (format "%s" parse))))
    (seq-every-p (lambda (feature)
                   (string-match-p
                    (concat "\\_<" (regexp-quote feature) "\\_>") text))
                 wanted)))

(defun classicist-query--as-typed (word lang)
  "WORD as Diogenes\\=' Unicode input wants it, for a corpus in LANG.

GREEK LETTERS for Greek: a word in beta code, typed so or read from the word
list, is converted, since Diogenes would take its plain letters for Latin.
Anything else as it is."
  (let ((word (or word "")))
    (if (and (equal lang "greek")
             (not (string-match-p "[^[:ascii:]]" word))
             (string-match-p "[[:alpha:]]" word)
             (fboundp 'diogenes--beta-to-utf8))
        (diogenes--beta-to-utf8 word)
      word)))

(defun classicist-query--as-beta (word)
  "WORD in beta code, as the TLG\\='s word index is keyed.

THE INDEX SEARCH WANTS BETA CODE AND NOTHING ELSE.  Its program upper-cases
each word and keeps only `A-Z\\=' before looking it up, so a form in Greek
letters became an empty string, and a lemma alone -- the one query that goes
by the index -- searched for nothing at all, for as long as one let it.  The
forms come from `diogenes--get-all-forms\\=', which may give them in Greek;
the pattern search spells them with `unicode_pattern\\=' and takes either."
  (if (and (string-match-p "\\cg" word) (fboundp 'diogenes--utf8-to-beta))
      (diogenes--utf8-to-beta word)
    word))

(defun classicist-query--shown (lemma)
  "LEMMA as the buffer shows it: in Greek letters for a Greek corpus.
The word list gives it in beta code, `ei)mi/\\=', which no reader wants to read
beside a word typed in Greek."
  (classicist-query--as-typed lemma (classicist-query--language)))

(defun classicist-query-element-describe (element)
  "ELEMENT in a line, for the query buffer."
  (let ((kind (plist-get element :kind))
        (value (plist-get element :value))
        (forms (plist-get element :forms))
        (morph (plist-get element :morph)))
    (concat (if (plist-get element :negate) "NOT " "")
            (pcase kind
              ('word (format "the word %s" value))
              ('lemma (format "any form of %s" (classicist-query--shown value)))
              ('lemma-morph (format "%s as %s" (classicist-query--shown value)
                                    (or morph "?")))
              ('lemma-pick (format "%s, forms picked by hand"
                                   (classicist-query--shown value)))
              (_ (format "%s" value)))
            (when forms
              (format "  (%d form%s)" (length forms)
                      (if (= (length forms) 1) "" "s")))
            (classicist-query--place-said element))))

(defun classicist-query--place-said (element)
  "Where ELEMENT stands from the first, in words, or nil if anywhere."
  (let ((relation (plist-get element :relation))
        (within (plist-get element :within)))
    (when (or within (memq relation '(after before)))
      (concat ", "
              (if within (format "within %d word%s " within
                                 (if (eql within 1) "" "s"))
                "")
              (pcase relation
                ('after "after the first")
                ('before "before the first")
                (_ "of the first"))))))

;;;; The query buffer

;; HIDDEN, one to each search tab, and nothing but the two variables a search
;; reads: the tab is where a query is written and shown.

(defvar-local classicist-query--elements nil
  "The elements of this buffer\\='s query.")

(defvar-local classicist-query--corpus "tlg"
  "The corpus being asked: a Diogenes type, `tlg\\=' or `phi\\='.")

(define-derived-mode classicist-query-mode special-mode "Classicist Query"
  "The hidden buffer a search tab\\='s query is run from.")

(defcustom classicist-query-corpora
  '(("the TLG -- Greek literature" . "tlg")
    ("the PHI -- Latin literature" . "phi")
    ("the documentary papyri" . "ddp")
    ("the classical inscriptions" . "ins")
    ("the Christian inscriptions" . "chr")
    ("the Coptic texts" . "cop")
    ("the miscellaneous PHI texts" . "misc"))
  "The corpora a query may be asked of, as (WHAT IT IS . DIOGENES TYPE).

EVERY CORPUS DIOGENES HAS, and not the TLG alone: the word-index search and
the pattern search are the same for all of them, and `\='tlg\=' was a
DEFAULT that this asked nobody about.

A LEMMA WANTS A WORD LIST, though, and only Greek and Latin have one -- so a
lemma element is offered for the TLG and the PHI, and the others take words
and patterns.  See `classicist-query--language\='."
  :type '(alist :key-type string :value-type string)
  :group 'classicist-query)

;;;###autoload
(defun classicist-query (corpus)
  "Open a search tab for a query over CORPUS, asked for by name."
  (interactive
   (list (cdr (assoc (completing-read "Search which corpus? "
                                      classicist-query-corpora nil t)
                     classicist-query-corpora))))
  (classicist-search-tab-open-corpus (or corpus "tlg")))

(defun classicist-query--language ()
  "The language of the corpus this buffer is asking."
  (if (fboundp 'diogenes--probable-corpus-language)
      (diogenes--probable-corpus-language classicist-query--corpus)
    "greek"))

;;;; Running it

(defun classicist-query--element-strings (element)
  "ELEMENT as the strings a reader would type into Diogenes, one per form.
A word is one string; a lemma, one for each of its forms."
  (let ((lang (plist-get element :lang)))
    (mapcar (lambda (form) (classicist-query--as-typed form lang))
            (or (plist-get element :forms)
                (list (plist-get element :value))))))

(defun classicist-query--perl-string (string)
  "STRING as a Perl single-quoted literal.

SINGLE QUOTES AND NOT DOUBLE, because inside double quotes Perl reads every
`$\\=' and `@\\=' as a variable -- which is why the forms do not travel through
`diogenes--list->perl\\=', whose strings are Lisp\\='s, double-quoted.  Inside
single quotes only the quote and the backslash are special."
  (concat "'" (replace-regexp-in-string "['\\]" "\\\\\\&" string t) "'"))

(defun classicist-query--perl-strings (strings)
  "STRINGS as a Perl array reference of single-quoted literals."
  (concat "[" (mapconcat #'classicist-query--perl-string strings ", ") "]"))

(defconst classicist-query--perl-helpers
  "# The patterns of a classicist-query, built for Diogenes::Search.
#
# Diogenes searches the corpus for the first pattern of its list, cuts the
# passage (sentence, clause, ...) around each match, and keeps the passage if
# every pattern matches inside it and the rejection pattern does not.  So the
# first pattern here is the rarest element alone, and the conditions on order
# and distance are further patterns, tried only on the passages found.

# The TLG's and the PHI's own text: what a word is made of, what lies between
# words, and where a word begins and ends.  A word broken at the end of a line
# is a hyphen followed by the next line's citation bytes, and is one word.
sub cq_classes {
    my ($lang) = @_;
    if ($lang eq 'latin') {
        return (
            word  => qr{(?:[A-Za-z]|-[\\x80-\\xff]+ *)+},
            sep   => qr{(?:~hit~|[^A-Za-z\\-]|-(?![\\x80-\\xff]))+},
            start => qr{(?<![A-Za-z])(?<!-[\\x80-\\xff])(?<!-[\\x80-\\xff][\\x80-\\xff])},
            end   => qr{(?![A-Za-z])(?!-[\\x80-\\xff])},
        );
    }
    return (
        word  => qr{(?:[A-Z)(/\\\\=+|*']|-[\\x80-\\xff]+ *)+},
        sep   => qr{(?:~hit~|[^A-Z)(/\\\\=+|*'\\-]|-(?![\\x80-\\xff]))+},
        # Diogenes' own test for the start of a Greek word (make_loose_greek_pattern)
        start => qr{(?<![A-Z])(?<!-[\\x80-\\xff])(?<![A-Z][)(\\\\/|+=])(?<![A-Z][)(\\\\/|+=][)(\\\\/|+=])(?<!-[\\x80-\\xff][\\x80-\\xff])},
        end   => qr{(?![)(/\\\\=+|A-Z])(?!-[\\x80-\\xff])},
    );
}

# One element as a pattern.  A lemma's forms are whole words; a typed word is
# bounded only where the reader put a space before or after it, as in
# Diogenes' own search box.
sub cq_element {
    my ($spell, $c, $e) = @_;
    my @p = grep { defined && length } map { $spell->($_) } @{ $e->{forms} };
    die \"A form of an element could not be spelt\\n\" unless @p;
    my $alt = '(?:' . join('|', @p) . ')';
    my $start = ($e->{whole} || $e->{lead}) ? $c->{start} : '';
    my $end   = ($e->{whole} || $e->{trail}) ? $c->{end} : '';
    return \"(?:$start$alt$end)\";
}

# What lies between two elements: within N words, the second at most N words
# on (1 for the next word); with no N, anywhere further in the passage.
sub cq_gap {
    my ($c, $within) = @_;
    return '[\\s\\S]*?' unless $within;
    my $n = $within - 1;
    return \"$c->{sep}(?:$c->{word}$c->{sep}){0,$n}\";
}

# The condition that X stands as it says from the first element F.
sub cq_pair {
    my ($c, $f, $x, $e) = @_;
    my $gap = cq_gap($c, $e->{within});
    my $after  = \"$f(?=$gap$x)\";
    my $before = \"$x(?=$gap$f)\";
    return $after  if ($e->{relation} // '') eq 'after';
    return $before if ($e->{relation} // '') eq 'before';
    return \"(?:$after|$before)\";
}

# Whether an element has a place at all; without one, being in the passage
# is enough, and that is the element's own pattern.
sub cq_placed {
    my ($e) = @_;
    return $e->{within} || ($e->{relation} // '') =~ /^(?:after|before)$/;
}

# The pattern list and the rejection pattern for ELEMENTS, in the query's
# order.  The elements that must appear go first as themselves, the rarest
# first (a typed word, then lemmata by number of forms), because the first
# pattern is the one searched across the corpus; then one condition for each
# placed element.  An element that must not appear goes into the rejection:
# as itself if it has no place, as its condition if it has.
sub cq_patterns {
    my ($q, $lang, @elements) = @_;
    my %c = cq_classes($lang);
    my $spell = sub {
        my $p = $q->Diogenes::UnicodeInput::unicode_pattern($_[0]);
        (defined $p && length $p) ? $p : undef;
    };
    my @positive = grep { not $_->{negate} } @elements;
    my @negative = grep { $_->{negate} } @elements;
    die \"Nothing that must appear\\n\" unless @positive;
    my ($first) = grep { $_->{first} } @positive;
    $first ||= $positive[0];
    my %pat = map { ($_ + 0) => cq_element($spell, \\%c, $_) } @elements;
    my @rarest = sort { ($a->{whole} || 0) <=> ($b->{whole} || 0)
                        or scalar @{ $a->{forms} } <=> scalar @{ $b->{forms} } }
                 @positive;
    my @patterns = map { $pat{$_ + 0} } @rarest;
    for my $e (@positive) {
        next if $e == $first or not cq_placed($e);
        push @patterns, cq_pair(\\%c, $pat{$first + 0}, $pat{$e + 0}, $e);
    }
    my @rejects = map { cq_placed($_)
                            ? cq_pair(\\%c, $pat{$first + 0}, $pat{$_ + 0}, $_)
                            : $pat{$_ + 0} } @negative;
    my $reject = @rejects ? '(?:' . join('|', @rejects) . ')' : '';
    return (\\@patterns, $reject);
}

# THE INDEX ROUTE, for the TLG: one pattern for each element that must appear,
# in the query's order, as Diogenes::Indexed builds one for each of its word
# sets.  The first element and an element with no place keep a pattern of
# their own; a placed element gets its pair with the first instead, which
# says that it is there and where.  So the list stays one pattern a set, and
# `min_matches', which Diogenes also uses to skip the works where the sets
# cannot all occur, stays right.
sub cq_index_patterns {
    my ($q, $lang, @elements) = @_;
    my %c = cq_classes($lang);
    # SPELT AS A SEARCH SPELLS, NOT AS THE INDEX DOES.  For an object of
    # Diogenes::Indexed, unicode_pattern returns the word-list key -- bare
    # capitals, for looking a word up -- and not a pattern for the text; a copy
    # of the object blessed as a Diogenes::Search takes the branch the pattern
    # search takes, strict where there are accents and loose where there are
    # none.
    my $speller = bless { %$q }, 'Diogenes::Search';
    my $spell = sub {
        my $p = $speller->Diogenes::UnicodeInput::unicode_pattern($_[0]);
        (defined $p && length $p) ? $p : undef;
    };
    my @positive = grep { not $_->{negate} } @elements;
    my @negative = grep { $_->{negate} } @elements;
    my ($first) = grep { $_->{first} } @positive;
    $first ||= $positive[0];
    my %pat = map { ($_ + 0) => cq_element($spell, \\%c, $_) } @elements;
    my @patterns = map {
        ($_ == $first or not cq_placed($_))
            ? $pat{$_ + 0}
            : cq_pair(\\%c, $pat{$first + 0}, $pat{$_ + 0}, $_)
    } @positive;
    my @rejects = map { cq_placed($_)
                            ? cq_pair(\\%c, $pat{$first + 0}, $pat{$_ + 0}, $_)
                            : $pat{$_ + 0} } @negative;
    my $reject = @rejects ? '(?:' . join('|', @rejects) . ')' : '';
    return (\\@patterns, $reject);
}

# THE FORMS LOOKED UP IN ONE PASS over the word list, for each first two
# letters they begin with, as the base does for a lemma alone.  Diogenes' own
# lookup goes over its blocks once for each form, and where texts are chosen
# also counts, text by text, every word it met; the search counts the words of
# its sets itself.  Recorded as parse_word_list records them: the count, the
# block and the place in it.
sub cq_index_pass {
    my ($q, $key, $wanted) = @_;
    my ($start, $end) = $q->parse_wlinx($key);
    my ($file) = grep { -e $q->{cdrom_dir} . $_ } ('tlgwlist.inx', 'TLGWLIST.INX');
    return unless defined $file;
    open my $list, '<:raw', $q->{cdrom_dir} . $file or return;
    seek $list, $start * 8192, 0;
    for my $block ($start .. $end) {
        last unless read $list, my $buf, 8192;
        my $place = 0;
        while ($buf =~ m#([\\x80-\\xff]+)([\\x20-\\x60\\x7c]*)#g) {
            $place++;
            my ($data, $word) = ($1, $2);
            next unless $wanted->{$word} and not $q->{word_list}{$word};
            my $hits = 0;
            $hits = ($hits << 7) + (ord($_) - 128) for split //, $data;
            $q->{word_list}{$word} = [$hits, $block, $place];
        }
    }
    close $list;
}

# The word sets of the index: for each element that must appear, the entries
# of the TLG's word list it stands for, as the base's own index search finds
# them -- each form upper-cased, and kept if the word list has it exactly.
# TYPED WITHOUT DIACRITICS, every entry with the same letters, as the loose
# pattern matches any accentuation and either breathing; looked up Diogenes'
# own way, over the whole list, since an entry with an apostrophe before it is
# filed away from the rest.
#
# A FORM THE PASS DID NOT FIND is looked up Diogenes' own way, so that never
# fewer are found than that way finds.
sub cq_index_sets {
    my ($q, @elements) = @_;
    # THE TEXTS CHOSEN LEFT OUT OF THE LOOKUP: see above.
    local $q->{filtered} = 0;
    local $q->{blacklist_file} = undef;
    local $q->{input_raw} = 1;
    my $own = sub { $q->read_index($_[0] =~ s/[^ A-Z]//gr) };
    my $letters = sub { $_[0] =~ tr/A-Z//cdr };
    my (%strict, %loose, %groups, @sets);
    for my $e (grep { not $_->{negate} } @elements) {
        for my $form (@{ $e->{index} }) {
            my $uc = $form =~ tr/a-z/A-Z/r;
            if ($e->{loose}) { $loose{$uc} = 1; next }
            $strict{$uc} = 1;
            my $key = substr($uc =~ tr/A-Z'//cdr, 0, 2);
            $groups{$key} = 1 if length $key == 2;
        }
    }
    if ($q->can('parse_wlinx') and keys %groups) {
        # THE FIRST BY DIOGENES, which names the files as the disc has them.
        my ($first) = sort { length $letters->($b) <=> length $letters->($a) or $a cmp $b } keys %strict;
        $own->($first);
        cq_index_pass($q, $_, \\%strict) for sort keys %groups;
    }
    $own->($_) for sort keys %loose;
    $own->($_) for sort grep { not $q->{word_list}{$_} } keys %strict;
    for my $e (grep { not $_->{negate} } @elements) {
        my (@keys, %in);
        for my $form (@{ $e->{index} }) {
            my $uc = $form =~ tr/a-z/A-Z/r;
            if ($e->{loose}) {
                my $bare = $letters->($uc);
                push @keys, sort grep { $letters->($_) eq $bare } keys %{ $q->{word_list} };
            }
            elsif (exists $q->{word_list}{$uc}) { push @keys, $uc }
        }
        # IN THE FORMS' OWN ORDER: Diogenes searches a work form by form, and
        # its passages come, and are cited, in the order the forms have here.
        push @sets, [ grep { not $in{$_}++ } @keys ];
    }
    return @sets;
}

# Lend Diogenes::Indexed our patterns: after it has built its own, one a
# set, put ours in their place, compiled once (see cq_apply), and our
# rejection in its.  If a set found
# nothing in the texts chosen, its pattern is missing and the lists do not
# line up; then no work has every set, and nothing is searched anyway.
sub cq_index_lend {
    my ($patterns, $reject) = @_;
    my @compiled = map { qr/$_/ } @$patterns;
    $reject = qr/$reject/ if length $reject;
    no warnings 'redefine';
    my $orig = \\&Diogenes::Indexed::make_big_regexp;
    *Diogenes::Indexed::make_big_regexp = sub {
        my $self = shift;
        $orig->($self, @_);
        $self->{pattern_list} = [ @compiled ]
            if @{ $self->{pattern_list} } == @compiled;
        $self->{reject_pattern} = $reject;
    };
}

# Put them on the search object, after it has been made, so that nothing
# converts them again; every pattern must match.  COMPILED HERE, ONCE:
# Diogenes tries one after another on each passage, and Perl, which keeps only
# the last pattern a match was given, compiled each again every time.
sub cq_apply {
    my ($q, $patterns, $reject) = @_;
    $q->{pattern_list} = [ map { qr/$_/ } @$patterns ];
    $q->{reject_pattern} = length $reject ? qr/$reject/ : $reject;
    $q->{min_matches} = $q->{min_matches_int} = scalar @$patterns;
}

1;
"
  "The Perl that turns a query into Diogenes\\=' patterns, for the program.

ONE PATTERN FOR EACH CONDITION, because that is how Diogenes searches with
several: `pgrep\\=' runs the FIRST pattern of the list over the corpus,
`extract_hits\\=' cuts the passage (sentence, clause, lines) around each match,
and the passage is kept if every pattern matches inside it and the rejection
does not.  So the first pattern is the rarest element alone, which keeps the
search fast, and each placed element adds a pattern for its pair with the
first element -- `F(?=gap X)\\=' for after, `X(?=gap F)\\=' for before, so
that nothing need look backwards -- tried only on the passages found.  The
cut passage bounds them: a pair that runs past the sentence fails.

WHOLE WORDS AND WORDS BETWEEN, in the corpus\\'s own text: accents after
their letters, citation bytes at line breaks, a word broken at a line\\'s end
one word.  The start of a Greek word is Diogenes\\' own test, from
`make_loose_greek_pattern\\='.

HIGHLIGHTING OFF, which `cq_apply\\=' cannot do and the program does after
it: Diogenes\\' highlighting wraps each match in turn and never matches
inside a wrapped one, so a pair could not match a word its element\\'s own
pattern had marked.  The words are marked in Emacs instead, by
`classicist-query--attach-marks\\='.

Tested against an imitation of `pgrep\\=' and `extract_hits\\=' on raw text
written as the TLG writes it, with a stand-in for `unicode_pattern\\='.")

(defun classicist-query--perl-element (element first lang)
  "ELEMENT as a Perl hash for `cq_patterns\\=', FIRST if it is the first.

A LEMMA\\'S FORMS ARE WHOLE WORDS.  A TYPED WORD IS DIOGENES\\', bounded only
where the reader put a space before or after it, which is given as `lead\\='
and `trail\\=' and taken off the word itself."
  (let* ((lemma (plist-get element :forms))
         (strings (classicist-query--element-strings element))
         (raw (car strings))
         (lead (and (not lemma) (string-match-p "\\`[ \t]" raw)))
         (trail (and (not lemma) (string-match-p "[ \t]\\'" raw)))
         (relation (plist-get element :relation))
         (within (plist-get element :within)))
    (ignore lang)
    (format (concat "{ forms => %s, index => %s, loose => %d, whole => %d,"
                    " lead => %d, trail => %d, negate => %d, first => %d,"
                    " relation => %s, within => %s }")
            (classicist-query--perl-strings
             (if lemma strings (list (string-trim raw))))
            ;; FOR THE INDEX, the same forms in beta code, as its word list is
            ;; keyed (`classicist-query--index-route-p\\=').
            (classicist-query--perl-strings
             (mapcar #'classicist-query--as-beta
                     (if lemma strings (list (string-trim raw)))))
            ;; TYPED WITHOUT DIACRITICS: in the index, every accentuation.
            (if (and (not lemma)
                     (eq (classicist-query--looseness
                          (classicist-query--fold (string-trim raw) lang) lang)
                         t))
                1 0)
            (if lemma 1 0) (if lead 1 0) (if trail 1 0)
            (if (plist-get element :negate) 1 0) (if first 1 0)
            (if relation (classicist-query--perl-string (symbol-name relation))
              "undef")
            (if within (number-to-string within) "undef"))))

(defvar classicist-query--chronology nil
  "The order of a TLG search\\='s results: nil, Diogenes\\=' own default;
`date\\=', by the TLG\\='s chronology; `number\\=', by author number.
Bound by the search tab, whose form says which.")

(defun classicist-query--perl-script (authors)
  "A Perl program that runs this query, for `diogenes--do-search\\=' to start.

THE SAME PROGRAM AS `diogenes--search-script\\=' WRITES, with the patterns
built inside it by `classicist-query--perl-helpers\\=' and put on the search
object after it is made, so that nothing converts them again; `input_pure\\='
keeps the constructor from trying.  The forms and words travel as Perl
single-quoted strings, never through `diogenes--list->perl\\=', whose strings
are double-quoted and would have every `$\\=' and `@\\=' read as a variable.

AUTHORS are the arguments of `select_authors\\=', or nil for the whole corpus."
  (let* ((lang (classicist-query--language))
         (first (seq-find (lambda (e) (not (plist-get e :negate)))
                          classicist-query--elements))
         (options (list :type classicist-query--corpus
                        :context (classicist-query--engine-context)
                        :input-encoding "BETA code"
                        :input-pure 1
                        :pattern-list (list "x")
                        :min-matches 1
                        :chunk-size "inf"
                        ;; THE ORDER OF RESULTS, where the tab says.
                        :tlg-use-chronology
                        (if (eq classicist-query--chronology 'number) 0 1))))
    (string-join
     (delq nil
           (list (format "use v%s;" (if (boundp 'diogenes-perl-min-version)
                                        (format "%.2f" diogenes-perl-min-version)
                                      "5.10"))
                 "use strict;"
                 "use warnings;"
                 "use Diogenes::Search;"
                 "use Diogenes::Indexed;"
                 "use utf8;"
                 (format "my $q = Diogenes::Search->new(%s);"
                         (diogenes--list->perl options))
                 (when authors
                   (format "$q->select_authors(%s);"
                           (diogenes--list->perl authors)))
                 classicist-query--perl-helpers
                 (format "my @elements = (%s);"
                         (mapconcat (lambda (e)
                                      (classicist-query--perl-element
                                       e (eq e first) lang))
                                    classicist-query--elements
                                    ",\n  "))
                 (format "my ($patterns, $reject) = cq_patterns($q, %s, @elements);"
                         (classicist-query--perl-string (or lang "")))
                 "cq_apply($q, $patterns, $reject);"
                 "$q->{highlight} = 0;"
                 "$q->do_search;"))
     "\n")))

(defun classicist-query--order-options ()
  "Diogenes\\=' option for the order of results, as a plist, or nil."
  (when (and classicist-query--chronology
             (equal classicist-query--corpus "tlg"))
    (list :tlg-use-chronology
          (if (eq classicist-query--chronology 'date) 1 0))))

(defun classicist-query--index-route-p ()
  "Whether this query can go by the TLG\\='s word index.

THE INDEX SEARCH OF SEVERAL WORD SETS, which is Diogenes\\' own and is fast:
it reads from the index which works hold which words, skips every work in
which the sets cannot all occur, reads only the works that are left, and
scans only for the set with the fewest occurrences there.  The pattern
search reads the whole of the corpus chosen with every pattern.

ONLY THE TLG, which alone has the index, and only where every element that
must appear is a lemma or a whole word: the index finds words, not the
fragments a typed pattern may match.  A lemma alone goes by the index already,
by the base\\'s own search."
  (let ((positive (seq-remove (lambda (e) (plist-get e :negate))
                              classicist-query--elements)))
    (and (equal classicist-query--corpus "tlg")
         (cdr positive)
         (seq-every-p
          (lambda (e)
            (or (plist-get e :forms)
                (let ((value (or (plist-get e :value) ""))
                      (lang (classicist-query--language)))
                  (and (string-match-p "\\`[ \t]" value)
                       (string-match-p "[ \t]\\'" value)
                       ;; NOT BREATHINGS ALONE: the word list can be asked for
                       ;; a word exactly, or for every accentuation of its
                       ;; letters, and not for the breathings without the
                       ;; accents.
                       (not (eq (classicist-query--looseness
                                 (classicist-query--fold
                                  (string-trim
                                   (car (classicist-query--element-strings e)))
                                  lang)
                                 lang)
                                'accents))))))
          positive))))

(defun classicist-query--index-script (authors)
  "A Perl program that runs this query by the word index, for AUTHORS.

DIOGENES::INDEXED, given one word set an element -- the word list\\'s entries
for its forms -- and lent the patterns of `cq_index_patterns\\=': the first
element\\'s own, and for each placed element its pair with the first, in
place of the pattern Diogenes makes for the set.  The rejection is lent the
same way.  Highlighting off, the words being marked in Emacs."
  (let* ((lang (classicist-query--language))
         (first (seq-find (lambda (e) (not (plist-get e :negate)))
                          classicist-query--elements))
         (options (append (list :type "tlg"
                                :context (classicist-query--engine-context)
                                :chunk-size "inf")
                          (classicist-query--order-options))))
    (string-join
     (delq nil
           (list (format "use v%s;" (if (boundp 'diogenes-perl-min-version)
                                        (format "%.2f" diogenes-perl-min-version)
                                      "5.10"))
                 "use strict;"
                 "use warnings;"
                 "use Diogenes::Search;"
                 "use Diogenes::Indexed;"
                 "use utf8;"
                 (format "my $q = Diogenes::Indexed->new(%s);"
                         (diogenes--list->perl options))
                 (when authors
                   (format "$q->select_authors(%s);"
                           (diogenes--list->perl authors)))
                 classicist-query--perl-helpers
                 (format "my @elements = (%s);"
                         (mapconcat (lambda (e)
                                      (classicist-query--perl-element
                                       e (eq e first) lang))
                                    classicist-query--elements
                                    ",\n  "))
                 "my @sets = cq_index_sets($q, @elements);"
                 "if (grep { not @$_ } @sets) { print qq{\nAn element has no form in the TLG\'s word list, in the texts chosen.\n}; exit 0 }"
                 (format "my ($patterns, $reject) = cq_index_patterns($q, %s, @elements);"
                         (classicist-query--perl-string (or lang "")))
                 "cq_index_lend($patterns, $reject);"
                 "$q->{highlight} = 0;"
                 "$q->{min_matches} = scalar @sets;"
                 "$q->do_search(@sets);"))
     "\n")))

;;;; Several processes

;; THE AUTHORS SHARED BETWEEN PROCESSES, INSIDE THE ONE PROGRAM EMACS STARTS.
;; A search of the whole TLG reads its authors one after another on one
;; core.  The program now forks workers and prints what they find in the order
;; Diogenes would have, so that what reads the results -- the base's filter,
;; the marking, the counting, Stop and Resume, which takes the last author
;; printed for the one not finished -- sees the same text from one process.

(defcustom classicist-query-processes 'auto
  "How many processes a search of a Diogenes corpus is shared between.

`auto\\=' takes the number from the computer each time a search starts: half
of its processors, at least one and at most
`classicist-query-processes-max\\='.  A NUMBER is taken as it is, and 1 is
Diogenes\\=' own search, in one process.

THE RESULTS ARE THE SAME, and in the same order.  A search never has more
processes than authors.  ON WINDOWS always one: Perl imitates there, by
threads within one process, the forking this depends on."
  :type '(choice (const :tag "By the number of processors" auto)
                 (natnum :tag "This many"))
  :group 'classicist-query)

(defcustom classicist-query-processes-max 8
  "The most processes `auto\\=' gives a search (`classicist-query-processes\\=').
Each takes memory of its own, and all of them read one disk."
  :type 'natnum
  :group 'classicist-query)

(defun classicist-query--processes ()
  "The number of processes for a search, by `classicist-query-processes\\='."
  (cond ((memq system-type '(windows-nt ms-dos)) 1)
        ((natnump classicist-query-processes)
         (max 1 classicist-query-processes))
        (t (max 1 (min classicist-query-processes-max
                       (/ (num-processors) 2))))))

(defconst classicist-query--perl-guard
  "\
# THE FIRST LETTER ASKED BEFORE THE REST.  For a lemma Diogenes::Indexed tries
# the pattern of every form, each with its lookbehinds, at every letter of a
# passage, and of a whole work for each form in turn: for a common verb that is
# most of the time a search takes.  Each pattern gets in front of it a look at
# the next character, which has to be the form's own first letter, or the
# asterisk of a capital.  It takes nothing in, so that what is found is the
# same.  THE FIRST ALTERNATIVE AND THE LAST STAY WHERE THEY ARE, since the
# lookbehind before the first and what Diogenes puts around the whole belong
# to those two alone.
sub cq_first_letter {
    my ($word, $regexp) = @_;
    my ($letter) = $word =~ /^([A-Z])/ or return;
    # ONLY WHERE THE PATTERN BEGINS as it is known to.
    return unless $regexp =~ /^(?:\\\\\\*\\?)?(?:$letter|\\(\\?:$letter[^|]*\\|\\\\\\*)/;
    return $letter;
}
sub cq_guard {
    return unless defined &Diogenes::Indexed::make_big_regexp;
    my $orig = \\&Diogenes::Indexed::make_big_regexp;
    no warnings qw(redefine once);
    *Diogenes::Indexed::make_big_regexp = sub {
        my $self = shift;
        my @answer = $orig->($self, @_);
        my $behind = $Diogenes::Indexed::lookback;
        my $at = 0;
        for my $set (@{ $self->{word_set} }) {
            my @words = grep { $self->{found_word}{$_} }
                sort { length $b <=> length $a } @$set;
            next unless @words;
            my $i = $at++;
            my (@plain, @guarded, %letters);
            for my $word (@words) {
                my ($whole, $regexp) = $self->make_tlg_regexp($word);
                my $letter = cq_first_letter($word, $regexp);
                push @plain, \"(?:$regexp)\";
                push @guarded, $letter ? \"(?=[*$letter])(?:$regexp)\" : undef;
                next unless $letter;
                $letters{$letter} = 1;
                $self->{tlg_regexps}{$word} = \"(?=[*$letter])$whole\"
                    if $self->{tlg_regexps}{$word} eq $whole;
            }
            # AS DIOGENES MADE IT, or it is left alone.
            next if grep { not defined } @guarded;
            next unless $self->{pattern_list}[$i] eq $behind . join '|', @plain;
            my $first = \"(?=[*\" . substr($words[0], 0, 1) . \"])$behind$plain[0]\";
            my $last = @plain > 1 ? pop @guarded : undef;
            shift @guarded;
            my $any = join '', sort keys %letters;
            $self->{pattern_list}[$i] = join '|', $first,
                (@guarded ? \"(?:(?=[*$any])(?:\" . join('|', @guarded) . '))' : ()),
                (defined $last ? $last : ());
        }
        return wantarray ? @answer : $answer[-1];
    };
}

# THE COUNTS OF THE WORDS READ IN ONE PASS.  For each word Diogenes::Indexed
# goes over its block of the file of counts from the beginning, a byte at a
# time, and then over the list of works; where texts are chosen it does so for
# every word with the same first letters.  Here a block is read once, the list
# of works is kept, and what is found is recorded as parse_wcnts records it,
# which then passes over the words it finds done.  LEFT TO DIOGENES is a word
# it does not know, one whose total does not agree, of which it has something
# to say, and everything where authors are left out by a file of their own.
sub cq_counts_read {
    my ($q, @words) = @_;
    my $slurp = sub {
        my ($name, $from, $length) = @_;
        my ($file) = grep { -e $q->{cdrom_dir} . $_ } ($name, uc $name) or return;
        open my $in, '<:raw', $q->{cdrom_dir} . $file or return;
        seek $in, $from, 0;
        defined read $in, my $buf, $length // -s $in or return;
        return $buf;
    };
    my $index = $slurp->('tlgwcinx.inx', 0) // return;
    my $list = $slurp->('tlgawlst.inx', 0) // return;
    my @starts = unpack 'N*', $index;
    my (%in, %seen, %found, @works);
    for my $word (@words) {
        next if $q->{found_word}{$word} or $seen{$word}++;
        my ($total, $block, $place) = @{ $q->{word_list}{$word} // next };
        push @{ $in{$block} }, [$word, $total, $place];
    }
    for my $block (keys %in) {
        my $start = $starts[$block] // next;
        # TO WHERE THE NEXT BEGINS, or to the end of the file.
        my $next = $starts[$block + 1] // 0;
        my $buf = $slurp->('tlgwcnts.inx', $start, $next > $start ? $next - $start : undef) // next;
        my ($at, $place) = (0, 1);
        for my $wanted (sort { $a->[2] <=> $b->[2] } @{ $in{$block} }) {
            my ($word, $total, $number) = @$wanted;
            my ($length, $from);
            while ($place <= $number and $at + 2 < length $buf) {
                $length = ord substr $buf, $at + 1, 1;
                $from = $at + 2;
                $length = (($length & 0x7f) << 8) + ord substr $buf, $from++, 1
                    if $length & 0x80;
                $at = $from + $length;
                $place++;
            }
            next unless defined $from and $place == $number + 1 and $at <= length $buf;
            my @bytes = unpack 'C*', substr $buf, $from, $length;
            my ($i, $work, $sum, @counts) = (0, -1, 0);
            while ($i < @bytes) {
                my $first = $bytes[$i++];
                $work += $first & 0x80 ? (($first & 0x7c) << 6) + ($bytes[$i++] // 0)
                    : $first >> 2;
                my $count = $first & 3;
                if ($count == 0) {
                    $count = $bytes[$i++] // 0;
                    if ($count & 0x80) { $count = (($count - 0x80) << 8) + ($bytes[$i++] // 0) }
                    elsif ($count == 0) {
                        $count = (($bytes[$i] // 0) << 8) + ($bytes[$i + 1] // 0);
                        $i += 2;
                    }
                }
                $sum += $count;
                push @counts, $work, $count;
            }
            next unless $sum == $total;
            $found{$word} = \\@counts;
        }
    }
    my @none;
    # IN THE ORDER THEY WERE GIVEN, as Diogenes records them.
    for my $word (@words) {
        my $counts = delete $found{$word} or next;
        $q->{word_total}{$word} = 0;
        my $any;
        for (my $i = 0; $i < @$counts; $i += 2) {
            my ($author, $work) = @{ $works[$counts->[$i]] //= do {
                my ($a, $b, $c) = unpack 'C3', substr $list, 3 * $counts->[$i], 3;
                [ sprintf('%04d', ($a << 6) + ($b >> 2)),
                  sprintf('%03d', (($b & 3) << 8) + $c) ] } };
            next if $q->{filtered} and not $q->{req_authors}{$author}
                and not ($q->{req_auth_wk}{$author} and $q->{req_auth_wk}{$author}{$work});
            $any = $q->{word_counts}{$author}{$work}{$word} = $counts->[$i + 1];
            $q->{word_total}{$word} += $counts->[$i + 1];
        }
        $q->{found_word}{$word} = 1;
        push @none, $word unless defined $any;
    }
    return @none;
}
sub cq_counts {
    return unless defined &Diogenes::Indexed::parse_wcnts;
    my $orig = \\&Diogenes::Indexed::parse_wcnts;
    no warnings 'redefine';
    *Diogenes::Indexed::parse_wcnts = sub {
        my $self = shift;
        return $orig->($self, @_) if $self->{blacklist_file};
        # A WORD IN NONE OF THE TEXTS is said to be found while Diogenes goes
        # over them, for it to be passed over, and no longer.
        my @none = cq_counts_read($self, map { ref $_ ? @$_ : $_ } grep { $_ } @_);
        my @answer = $orig->($self, @_);
        delete @{ $self->{found_word} }{@none};
        return wantarray ? @answer : $answer[-1];
    };
    # A LOOKUP ASKS WHETHER THE LIST HAS A FORM, and of nothing but that do
    # the programs of a search make use: the texts chosen are left out of it,
    # since to count by them every word with the same first letters is counted.
    return unless defined &Diogenes::Indexed::read_index;
    my $lookup = \\&Diogenes::Indexed::read_index;
    *Diogenes::Indexed::read_index = sub {
        my $self = shift;
        local $self->{filtered} = 0;
        local $self->{blacklist_file} = undef;
        return $lookup->($self, @_);
    };
}

1;
"
  "The Perl that spares Diogenes work: patterns tried in vain, counts read again.
Put in front of every search\\='s program by `classicist-query--in-parallel\\='.")

(defconst classicist-query--perl-parallel
  "
# What a worker prints goes to the parent, in frames of a letter and a length:
# O, for the results; E, for standard error; D, an author done, with what it
# adds to the totals; X, an author that failed, with the reason.
package CqFrames;
sub TIEHANDLE { my ($class, $letter, $to) = @_; bless [$letter, $to], $class }
sub send_frame {
    my ($letter, $to, $text) = @_;
    # As Perl prints a string: its bytes, or UTF-8 where it holds more.
    utf8::encode($text) unless utf8::downgrade($text, 1);
    my $frame = pack('a N/a*', $letter, $text);
    my $at = 0;
    while ($at < length $frame) {
        my $n = syswrite $to, $frame, length($frame) - $at, $at;
        if (defined $n) { $at += $n }
        else { POSIX::_exit(1) unless $!{EINTR} }
    }
}
sub PRINT {
    my $self = shift;
    my $text = join('', @_);
    # Left out: the null with which Diogenes tests its output, and the line
    # of debugging it prints at the start of an index search.
    return 1 if $text eq chr(0) or $text =~ m{^>>ARRAY[(]};
    send_frame(@$self, $text);
    return 1;
}
sub PRINTF { my $self = shift; my $format = shift; $self->PRINT(sprintf $format, @_) }
sub BINMODE { 1 }
sub FILENO { undef }

package main;
require POSIX;
require Errno;

our @cq_totals = qw(hits blacklisted_hits blacklisted_files);

# A worker: told an author's place in the list, it searches that author and
# waits to be told the next.  The parent gone, it is told nothing more, or
# cannot print, and ends.
sub cq_worker {
    my ($q, $tasks, $search, $orders, $answers) = @_;
    $SIG{PIPE} = 'DEFAULT';
    tie *CQ_OUT, 'CqFrames', 'O', $answers;
    tie *STDERR, 'CqFrames', 'E', $answers;
    select CQ_OUT;
    while (sysread $orders, my $order, 4) {
        my @before = map { $q->{$_} || 0 } @cq_totals;
        my $fine = eval { $search->($tasks->[unpack 'N', $order]); 1 };
        my $why = $@;
        if ($fine) {
            my @more = map { ($q->{$cq_totals[$_]} || 0) - $before[$_] } 0 .. $#cq_totals;
            CqFrames::send_frame('D', $answers, join(' ', @more));
        }
        else { CqFrames::send_frame('X', $answers, $why) }
    }
    POSIX::_exit(0);
}

# TASKS, each an author, searched by SEARCH in up to JOBS workers, and what
# they find printed in the order of TASKS: the author whose turn it is as it
# is found, those after it kept until theirs.  Nil if no worker started.
sub cq_share {
    my ($q, $jobs, $tasks, $search) = @_;
    $jobs = @$tasks if $jobs > @$tasks;
    $| = 1;
    my @workers;
    for (1 .. $jobs) {
        pipe(my $orders, my $tell) or last;
        pipe(my $hear, my $answers) or last;
        my $pid = fork;
        last unless defined $pid;
        unless ($pid) {
            # THE PARENT'S ENDS CLOSED, the earlier workers' among them: held
            # open here, they would keep those from seeing the parent gone.
            close $_ for $tell, $hear, map { ($_->{tell}, $_->{hear}) } @workers;
            cq_worker($q, $tasks, $search, $orders, $answers);
        }
        close $orders;
        close $answers;
        push @workers, { pid => $pid, tell => $tell, hear => $hear, in => '' };
    }
    return unless @workers;
    local $SIG{PIPE} = 'IGNORE';
    my ($next, $turn) = (0, 0);
    my (@kept, @done, @failed, %error);
    my $order = sub {
        my ($w) = @_;
        $w->{task} = undef;
        if ($next < @$tasks and not %error) {
            $w->{task} = $next++;
            syswrite $w->{tell}, pack('N', $w->{task});
        }
        elsif ($w->{tell}) { close delete $w->{tell} }
    };
    $order->($_) for @workers;
    while (@workers) {
        my $wanted = '';
        vec($wanted, fileno $_->{hear}, 1) = 1 for @workers;
        next if select($wanted, undef, undef, undef) < 1;
        for my $w (@workers) {
            next unless vec($wanted, fileno $w->{hear}, 1);
            my $n = sysread $w->{hear}, $w->{in}, 65536, length $w->{in};
            next if not defined $n and $!{EINTR};
            unless ($n) {
                # THE WORKER GONE: of itself, its work done, or killed.
                if (defined $w->{task}) {
                    push @failed, [$w->{task}, 'its process ended'];
                    $done[$w->{task}] = 1;
                }
                $w->{gone} = 1;
                close $w->{hear};
                waitpid $w->{pid}, 0;
                next;
            }
            my $at = 0;
            while (length($w->{in}) - $at >= 5) {
                my ($letter, $length) = unpack 'a N', substr($w->{in}, $at, 5);
                last if length($w->{in}) - $at - 5 < $length;
                my $text = substr $w->{in}, $at + 5, $length;
                $at += 5 + $length;
                if ($letter eq 'O' or $letter eq 'E') {
                    push @{ $kept[$w->{task}] }, [$letter, $text];
                    next;
                }
                if ($letter eq 'D') {
                    my @more = split / /, $text;
                    $q->{$cq_totals[$_]} += $more[$_] for grep { $more[$_] } 0 .. $#more;
                }
                else { $error{$w->{task}} = $text }
                $done[$w->{task}] = 1;
                $order->($w);
            }
            substr($w->{in}, 0, $at) = '';
        }
        @workers = grep { not $_->{gone} } @workers;
        my $out = '';
        while ($turn < @$tasks) {
            for my $piece (@{ $kept[$turn] || [] }) {
                if ($piece->[0] eq 'O') { $out .= $piece->[1] }
                else { print STDERR $piece->[1] }
            }
            $kept[$turn] = undef;
            last unless $done[$turn] and not defined $error{$turn};
            $turn++;
        }
        print $out if length $out;
        # AN ERROR ENDS THE SEARCH where it would have ended Diogenes' own, at
        # the first author to meet it, those before printed: a pattern Perl
        # cannot read fails for every one of them.
        if (defined $error{$turn}) {
            print qq{\\nINCOMPLETE: an error ended the search at $tasks->[$turn]\\n};
            die $error{$turn};
        }
    }
    # AUTHORS NOT SEARCHED TO THE END ARE NAMED, in the results and on standard
    # error: what is there is then not all there is.
    push @failed, [$_, 'no process was left to search it'] for $next .. $#$tasks;
    if (@failed) {
        @failed = sort { $a->[0] <=> $b->[0] } @failed;
        my $names = join ', ', map { $tasks->[$_->[0]] } @failed;
        print STDERR qq{ERROR: $tasks->[$_->[0]] was not searched to the end: $_->[1]\\n} for @failed;
        print qq{\\nINCOMPLETE: not searched to the end: $names\\n};
    }
    return 1;
}

# Lend Diogenes' two searches, by the index and by pattern, the workers: each
# is given one author at a time and runs as it is.  The authors and their order
# are found as the two find them.
sub cq_parallel {
    my ($jobs) = @_;
    return if $jobs < 2 or $^O eq 'MSWin32';
    no warnings 'redefine';
    my $by_index = \\&Diogenes::Indexed::do_word_search;
    my $by_pattern = \\&Diogenes::Search::pgrep;
    my $dated = sub { $_[0]{tlg_use_chronology} and $_[0]{type} eq 'tlg' };
    *Diogenes::Indexed::do_word_search = sub {
        my ($q) = @_;
        my $all = $q->{word_counts} || {};
        my @authors = $dated->($q)
            ? grep { exists $all->{$_} } @{ $q->{tlg_ordered_authnums} }
            : sort { $a <=> $b } keys %$all;
        my $shared = @authors > 1 && cq_share($q, $jobs, \\@authors, sub {
            my ($author) = @_;
            local $q->{word_counts} = { $author => $all->{$author} };
            $by_index->($q);
        });
        return $shared ? 'done' : $by_index->($q);
    };
    *Diogenes::Search::pgrep = sub {
        my ($q) = @_;
        my @files = @ARGV;
        unless ($q->{filtered}) {
            if ($dated->($q)) { @files = @{ $q->{tlg_ordered_filenames} } }
            else {
                opendir my $dir, $q->{cdrom_dir} or return $by_pattern->($q);
                @files = sort grep { /$q->{file_prefix}.+$q->{txt_suffix}/i } readdir $dir;
            }
        }
        my $works = $q->{req_auth_wk} || {};
        my @parts = sort { $a <=> $b } keys %$works;
        if ($dated->($q)) {
            my %place;
            @place{ map { $_ + 0 } @{ $q->{tlg_ordered_authnums} } } = (0 .. $#{ $q->{tlg_ordered_authnums} });
            @parts = sort { $place{$a + 0} <=> $place{$b + 0} } grep { exists $place{$_ + 0} } @parts;
        }
        my %part = map { $_ => 1 } @parts;
        my @tasks = (@files, @parts);
        my $shared = @tasks > 1 && cq_share($q, $jobs, \\@tasks, sub {
            my ($task) = @_;
            local $q->{filtered} = 1;
            local @ARGV = $part{$task} ? () : ($task);
            local $q->{req_auth_wk} = $part{$task} ? { $task => $works->{$task} } : {};
            $by_pattern->($q);
        });
        return $shared ? 'done' : $by_pattern->($q);
    };
}
"
  "The Perl that shares a search between processes, for any search\\='s program.

ONE PROGRAM FOR EMACS, WHICH FORKS ITS WORKERS once the forms have been looked
up, so that the lookup is done once.  A worker is given an author, sends what
it finds, and is given the next, so that a long author holds up none of the
others.  STOPPED WITH THE PROGRAM: Emacs kills a process with its group, and
a worker whose parent has gone cannot print and is told nothing more.")

(defun classicist-query--in-parallel (script)
  "SCRIPT, a search\\='s Perl program, made quicker, its work shared out.
Between as many processes as `classicist-query-processes\\=' says; where that
is one, only what `classicist-query--perl-guard\\=' does is put in front of it.

IN FRONT OF IT, and not within: Perl loads what a program `use\\='s before it
runs any of it, so that Diogenes is there to be lent to, and a program of the
base\\='s needs no change."
  (let ((jobs (classicist-query--processes)))
    (concat "use Diogenes::Search;\nuse Diogenes::Indexed;\n"
            classicist-query--perl-guard
            "cq_guard();\ncq_counts();\n"
            (unless (< jobs 2)
              (concat classicist-query--perl-parallel
                      (format "cq_parallel(%d);\n" jobs)))
            script)))

(defun classicist-query--passages-end (string)
  "Where the last whole passage of STRING ends, or nil where none does.
A passage ends in a line of tildes, which the base draws as underscores."
  (let ((end nil) (from 0))
    (while (setq from (string-search "~\n" string from))
      (setq from (+ from 2)
            end from))
    end))

(defvar classicist-query--continue nil
  "Where a search goes on in results already there: (BUFFER . KNOWN), or nil.
BUFFER is the results buffer, and KNOWN a table of the passages it holds that
the search will find again, as `classicist-query--passage-key\\=' has them,
with how many there are of each.  Bound by the search tab, for Resume.")

(defun classicist-query--passage-key (text)
  "TEXT of a passage, as printed or as shown, in the form the two share.
THE ARROWS TAKEN OFF IN PAIRS, as the base takes them: a word marked within an
editor\\='s angle brackets is printed with the two run together, and the arrows
taken one by one took the bracket with them."
  (string-trim
   (replace-regexp-in-string
    "->\\(.*?\\)<-\\|\0" "\\1"
    (subst-char-in-string ?~ ?_ (substring-no-properties text)))))

(defun classicist-query--new-passages (text known)
  "The whole passages of TEXT, less those in KNOWN, each left out once."
  (let ((from 0) (end nil) (kept nil))
    (while (setq end (string-search "~\n" text from))
      (let* ((passage (substring text from (+ end 2)))
             (key (classicist-query--passage-key passage))
             (left (gethash key known 0)))
        (if (> left 0)
            (puthash key (1- left) known)
          (push passage kept))
        (setq from (+ end 2))))
    (apply #'concat (nreverse kept))))

(defun classicist-query--continue-in (buffer)
  "Make the search just started in this buffer go on in BUFFER, at its end.
Nothing has arrived yet: Emacs has not waited for the process.  BUFFER is made
current, and the one made for the search goes."
  (let ((new (current-buffer))
        (process (get-buffer-process (current-buffer))))
    (when process
      (set-buffer buffer)
      (set-process-buffer process buffer)
      (set-marker (process-mark process) (point-max) buffer)
      (setq-local diogenes--search-active-block 'header)
      (kill-buffer new))))

(defun classicist-query--attach-whole-passages (&optional known)
  "Give this results buffer\='s filter whole passages only.
Those in KNOWN, which the buffer has already, are left out, and so is the
report at the end, which would count this part of the search alone.

WHAT A PROCESS PRINTS ARRIVES IN PIECES, cut anywhere, and the base\='s filter
reads each piece alone: a word Diogenes marked, cut between its arrows, kept
them and lost its mark, and a header cut at its blank line ran into the text.
Several processes print faster, in larger pieces, and more were cut.  What
follows the last whole passage waits for the rest of it, or for the end."
  (let ((process (get-buffer-process (current-buffer))))
    (when process
      (let ((filter (process-filter process))
            (sentinel (process-sentinel process))
            (kept nil))
        (set-process-filter
         process
         (lambda (proc string)
           (let ((end (classicist-query--passages-end
                       ;; A CUT BETWEEN THE TILDE AND THE NEWLINE, seen whole.
                       (if (and kept (string-prefix-p "\n" string))
                           (setq string (prog1 (concat (apply #'concat (nreverse kept)) string)
                                          (setq kept nil)))
                         string))))
             (if (not end)
                 (push string kept)
               (let ((whole (apply #'concat
                                   (nreverse (cons (substring string 0 end) kept)))))
                 (setq kept (and (< end (length string))
                                 (list (substring string end))))
                 (when known
                   (setq whole (classicist-query--new-passages whole known)))
                 (unless (string-empty-p whole)
                   (funcall filter proc whole)))))))
        (set-process-sentinel
         process
         (lambda (proc event)
           (when (and kept (not (process-live-p proc)))
             (let ((rest (apply #'concat (nreverse kept))))
               (setq kept nil)
               (when known
                 (setq rest (replace-regexp-in-string
                             "^\\(?:Incidence of\\|Passages \\(?:found\\|containing\\)\\).*\n?"
                             "" rest)))
               (funcall filter proc rest)))
           (when sentinel (funcall sentinel proc event))))))))

(defun classicist-query--run-in-perl (authors)
  "Run this query by `classicist-query--perl-script\\=', for AUTHORS.

BY THE BASE\\='S OWN `diogenes--do-search\\=', so that the results buffer is the
one every search makes -- its mode, its corpus, its waiting message -- and
only the program it starts is this file\\='s.  The base names that program by
calling `diogenes--search-script\\=', which is lent this one for the call.

LEAVES THE RESULTS BUFFER CURRENT, as `diogenes--do-search\\=' does, so that a
caller can go on to watch it."
  (let ((script (classicist-query--in-parallel
                 (if (classicist-query--index-route-p)
                     (classicist-query--index-script authors)
                   (classicist-query--perl-script authors))))
        (descriptions (mapcar #'classicist-query-element-describe
                              (seq-remove (lambda (e) (plist-get e :negate))
                                          classicist-query--elements)))
        (corpus classicist-query--corpus))
    (cl-letf (((symbol-function 'diogenes--search-script)
               (lambda (&rest _) script)))
      (diogenes--do-search (list :type corpus :pattern-list descriptions)
                           authors))))
(defvar-local classicist-query--source nil
  "In a results buffer, the query buffer whose search made it.
So that whatever shows a query -- the search tab among them -- can find
the results that belong to it.")

(defvar classicist-query-finished-functions nil
  "Functions called with a results buffer when its search has finished.
After the words are marked, so that a function counting the marked words
counts them all.")

(defun classicist-query--attach-finish ()
  "Run `classicist-query-finished-functions\\=' when this buffer\\='s search ends.
For a search whose words Diogenes marks itself, the index search, which
has no marking of ours to wait for."
  (let ((process (get-buffer-process (current-buffer))))
    (when process
      (let ((sentinel (process-sentinel process)))
        (set-process-sentinel
         process
         (lambda (proc event)
           (when sentinel (funcall sentinel proc event))
           (when (buffer-live-p (process-buffer proc))
             (run-hook-with-args 'classicist-query-finished-functions
                                 (process-buffer proc)))))))))

(defun classicist-query-run ()
  "Search for this query.

ONE LEMMA ALONE GOES BY THE WORD INDEX, which is the fast path: the TLG is
indexed by form, and `diogenes--do-wordlist-search\\=' reads the index rather
than the corpus.  Its hits are whole words, marked by Diogenes.

EVERYTHING ELSE GOES BY ONE PROGRAM, `classicist-query--perl-script\\=', which
says in Diogenes\\' own patterns what the query says: whole words for a
lemma\\'s forms, where each element stands from the first and within how many
words, what must not appear.  Diogenes then finds only the passages that
satisfy it, and counts them; nothing is taken out afterwards.  The words are
marked in Emacs as the passages arrive (`classicist-query--attach-marks\\=').

THE QUERY IS TAKEN NOW, in this buffer.  Choosing the authors may open
another buffer and answer a minute later, and the elements are this
buffer\\'s."
  (interactive)
  (unless classicist-query--elements
    (user-error "Nothing in the query"))
  (classicist-query--load-base)
  (let* (;; THE SAME SEARCH, THE SAME ANSWER.  Of two terms as frequent as each
         ;; other in a work, Diogenes searches first whichever Perl's hash
         ;; gives first, at random in each run; the passages overlapping then
         ;; differed in number and in the line cited, and a resumed search
         ;; could not tell those it had.
         (process-environment (cons "PERL_HASH_SEED=0" process-environment))
         (query (current-buffer))
         (elements classicist-query--elements)
         (positive (seq-remove (lambda (e) (plist-get e :negate)) elements))
         (single (and positive (null (cdr elements))
                      (plist-get (car positive) :forms)))
         (corpus classicist-query--corpus)
         (marks (classicist-query--mark-spec)))
    (cond
     ((null positive)
      (user-error "Nothing that must appear: add an element with a"))
     ((not (fboundp 'diogenes--do-search))
      (user-error "The base's search is not loaded"))
     ;; THE INDEX, for one element that is a list of forms.
     ((and single (equal corpus "tlg")
           (fboundp 'diogenes--do-wordlist-search))
      (classicist-query--with-authors
       corpus
       (lambda (authors)
         ;; THE BASE'S PROGRAM, and the processes put in front of it.
         (let ((program (symbol-function 'diogenes--indexed-search-script)))
           (cl-letf (((symbol-function 'diogenes--indexed-search-script)
                      (lambda (&rest arguments)
                        (classicist-query--in-parallel
                         (apply program arguments)))))
             (diogenes--do-wordlist-search
              (list :type corpus)
              (mapcar #'classicist-query--as-beta single)
              authors)))
         (when (derived-mode-p 'diogenes-search-mode)
           (setq-local classicist-query--source query)
           (when classicist-query--continue
             (classicist-query--continue-in (car classicist-query--continue)))
           (classicist-query--attach-whole-passages (cdr classicist-query--continue))
           (classicist-query--attach-finish)))))
     (t
      (classicist-query--with-authors
       corpus
       (lambda (authors)
         ;; THE RESULTS BUFFER IS CURRENT AFTER THE SEARCH STARTS, and
         ;; `with-current-buffer\\=' would put the query buffer back: so it is
         ;; named inside, and the marks attached to it by name.
         (let ((results (with-current-buffer query
                          (classicist-query--run-in-perl authors)
                          (when classicist-query--continue
                            (classicist-query--continue-in
                             (car classicist-query--continue)))
                          (current-buffer))))
           (with-current-buffer results
             (setq-local classicist-query--source query)
             (classicist-query--attach-whole-passages (cdr classicist-query--continue))
             (classicist-query--attach-marks marks)))))))))

;;;; Marking the words

;; DIOGENES MARKS NOTHING, its highlighting being off (see
;; `classicist-query--perl-helpers\='), so the words are marked here, in each
;; passage once it has arrived whole: the words that satisfy the query, a
;; lemma\='s forms as whole words and a typed word as Diogenes reads it.
;; Display only: the passages are Diogenes\=', and none is taken out.

(defvar classicist-query--fold-cache (make-hash-table :test #'equal :size 8192)
  "Words already folded or stripped, keyed by what was asked and the word.

THE SAME WORDS COME BACK ALL THE TIME -- the article, καί, δέ, the forms of
the lemma searched for -- and folding one decomposes and recomposes it, which
in Emacs Lisp is slow.  Every word of every passage is folded to be marked
and again to be counted, so remembering the answer makes the marking of a
long search several times faster.  Emptied when it grows past a hundred
thousand entries, so that it cannot take memory without bound.")

(defun classicist-query--cached (kind word lang compute)
  "WORD as COMPUTE makes it for KIND and LANG, remembered after the first time.

WITHOUT CASE FOLDING, for every rewriting of a word goes through here.
`replace-regexp-in-string\\=' matches as `case-fold-search\\=' says, which is t
by default, and in Unicode\\='s case folding the iota subscript, U+0345, is the
same letter as ι: so taking the diacritics off a word took its iotas too --
`ἐστί\\=' without accents came out as `ἐστ\\=', and `καί\\=' without diacritics as
`κα\\='.  The tests in `test/classicist-search-test.el\\=' found it."
  (let ((key (concat kind "\0" (or lang "") "\0" word))
        (case-fold-search nil))
    (or (gethash key classicist-query--fold-cache)
        (progn
          (when (> (hash-table-count classicist-query--fold-cache) 100000)
            (clrhash classicist-query--fold-cache))
          (puthash key (funcall compute) classicist-query--fold-cache)))))

(declare-function classicist-arabic--key "classicist-arabic-search" (word))

(defun classicist-query--fold (word lang)
  "WORD as the check compares it, for a corpus in LANG.

GREEK AS DIOGENES\\=' STRICT PATTERN COMPARES IT: accents and breathings
count -- εἰ is not εἶ -- but a grave is an acute and a diaeresis is
nothing, and the final sigma is a sigma.  LATIN without case, and with i
for j and u for v, which the editions do not agree on.

REMEMBERED, in `classicist-query--fold-cache\\='."
  (classicist-query--cached
   "fold" word lang
   (lambda ()
     (let ((w (downcase word)))
       (cond
        ((equal lang "latin")
         (replace-regexp-in-string "v" "u" (replace-regexp-in-string "j" "i" w)))
        ;; ARABIC AS ITS SEARCH COMPARES IT, without signs and hamzas.
        ((and (equal lang "arabic") (fboundp 'classicist-arabic--key))
         (classicist-arabic--key word))
        (t
         (let* ((d (ucs-normalize-NFD-string w))
                (d (replace-regexp-in-string "\u0308" "" d))
                (d (replace-regexp-in-string "\u0300" "\u0301" d))
                (d (ucs-normalize-NFC-string d))
                (d (replace-regexp-in-string "ς" "σ" d)))
           (replace-regexp-in-string "[’᾽ʼ′]" "'" d))))))))

(defun classicist-query--strip (folded)
  "FOLDED with every accent and breathing taken off, as a loose pattern reads.
Remembered, as `classicist-query--fold\\=' is."
  (classicist-query--cached
   "strip" folded nil
   (lambda ()
     (ucs-normalize-NFC-string
      (replace-regexp-in-string "[\u0300-\u036f]" ""
                                (ucs-normalize-NFD-string folded))))))

(defun classicist-query--passage-words (start end lang)
  "The words between START and END, as a vector of (KEY LOOSE BEG END).

KEY is the word folded by `classicist-query--fold\\=', LOOSE the same without
accents or breathings.  A WORD BROKEN AT A LINE\\='S END is one word: `κινη-\\='
at the end of a line and `θήσεται\\=' at the start of the next are κινηθήσεται,
its BEG the first part\\='s and its END the second\\='s."
  (let ((words nil))
    (save-excursion
      (goto-char start)
      (while (re-search-forward "[[:alpha:]]+['’᾽ʼ]?" end t)
        (let ((beg (match-beginning 0))
              (stop (match-end 0))
              (text (match-string-no-properties 0)))
          (while (and (looking-at "-[ \t]*\n[ \t]*\\([[:alpha:]]+['’᾽ʼ]?\\)")
                      (<= (match-end 0) end))
            (setq text (concat text (match-string-no-properties 1))
                  stop (match-end 0))
            (goto-char stop))
          (let ((key (classicist-query--fold text lang)))
            (push (list key (classicist-query--strip key) beg stop) words)))))
    (vconcat (nreverse words))))
(defun classicist-query--matchers (element lang)
  "ELEMENT as the check matches it: a list of sequences of word matchers.

A matcher is (HOW KEY LOOSE): HOW one of `equal\\=', `prefix\\=', `suffix\\=' or
`substring\\=', KEY the folded string, LOOSE how loosely diacritics compare
\(`classicist-query--looseness\\=').

A LEMMA\\='S FORMS ARE WHOLE WORDS, accents counting.  A TYPED WORD IS READ AS
DIOGENES READS IT, so that the check keeps what Diogenes was asked for: it
may be found inside a word, unless a space before it marks a word\\='s start
or a space after it a word\\='s end; typed without accents it is matched in
any accentuation, and without breathings either, with either breathing.  A
phrase\\='s inner words are whole, its first may end a word and its last
begin one."
  (if (plist-get element :forms)
      (mapcar (lambda (form)
                (list (list 'equal (classicist-query--fold form lang) nil)))
              (classicist-query--element-strings element))
    (let* ((value (car (classicist-query--element-strings element)))
           (leading (string-match-p "\\`[ \t]" value))
           (trailing (string-match-p "[ \t]\\'" value))
           (parts (split-string value "[ \t]+" t))
           (n (length parts)))
      (list
       (cl-loop
        for part in parts
        for i from 0
        collect
        (let* ((key (classicist-query--fold part lang))
               (loose (classicist-query--looseness key lang))
               (how (cond
                     ((= n 1) (cond ((and leading trailing) 'equal)
                                    (leading 'prefix)
                                    (trailing 'suffix)
                                    (t 'substring)))
                     ((= i 0) (if leading 'equal 'suffix))
                     ((= i (1- n)) (if trailing 'equal 'prefix))
                     (t 'equal))))
          (list how key loose)))))))

(defun classicist-query--mark-spec ()
  "The words to mark, from this buffer\\='s query: the elements that must appear.

A list of plists in the query\\='s order: `:sequences\\=' from
`classicist-query--matchers\\=', `:relation\\=' and `:within\\=', where the element
stands from the first, `:first\\=' on the first, and `:lang\\='."
  (let ((lang (classicist-query--language))
        (seen-first nil))
    (mapcar (lambda (element)
              (let ((first (not seen-first)))
                (setq seen-first t)
                (list :sequences (classicist-query--matchers element lang)
                      :relation (plist-get element :relation)
                      :within (plist-get element :within)
                      :first first
                      :lang lang)))
            (seq-remove (lambda (e) (plist-get e :negate))
                        classicist-query--elements))))
(defun classicist-query--unaccent (folded)
  "FOLDED without its accents, its breathings kept, as Diogenes\\=' loose
pattern reads a word typed with breathings but no accent.
Remembered, as `classicist-query--fold\\=' is."
  (classicist-query--cached
   "unaccent" folded nil
   (lambda ()
     (ucs-normalize-NFC-string
      (replace-regexp-in-string "[\u0300\u0301\u0342\u0345\u0308]" ""
                                (ucs-normalize-NFD-string folded))))))

(defun classicist-query--word-matches-p (matcher word)
  "Whether MATCHER, (HOW KEY LOOSE), matches WORD, (KEY LOOSE BEG END).
LOOSE is nil, every diacritic counting; `accents\\=', the breathings counting
and the accents not; or t, none counting."
  (pcase-let ((`(,how ,key ,loose) matcher))
    (let ((w (pcase loose
               ('accents (classicist-query--unaccent (car word)))
               ('nil (car word))
               (_ (nth 1 word))))
          (k (pcase loose
               ('accents (classicist-query--unaccent key))
               ('nil key)
               (_ (classicist-query--strip key)))))
      (pcase how
        ('equal (equal k w))
        ('prefix (string-prefix-p k w))
        ('suffix (string-suffix-p k w))
        (_ (and (string-search k w) t))))))

(defun classicist-query--looseness (key lang)
  "How loosely Diogenes matches a word typed as KEY, folded, in LANG.

AS `unicode_pattern\\=' DECIDES: strictly where there is an accent, an iota
subscript or a capital; loosely but with its breathings where there are
breathings and nothing else; and with no diacritic counting where there are
none.  So nil, `accents\\=' or t, as `classicist-query--word-matches-p\\=' reads it."
  (cond ((equal lang "latin") nil)
        ((equal key (classicist-query--strip key)) t)
        ((equal key (classicist-query--unaccent key)) 'accents)
        (t nil)))

(defun classicist-query--occurrences (words sequences)
  "Where any of SEQUENCES occurs in WORDS, as a list of (FIRST . LAST).

A LEMMA\\'S FORMS BY TABLE: each is one whole word compared exactly, so they
are looked up by key, once for each word, and not tried one by one -- a
common verb has hundreds."
  (let ((found nil)
        (n (length words))
        (table (make-hash-table :test #'equal))
        (others nil))
    (dolist (seq sequences)
      (if (and (= (length seq) 1)
               (eq (car (car seq)) 'equal)
               (not (nth 2 (car seq))))
          (puthash (nth 1 (car seq)) t table)
        (push seq others)))
    (dotimes (i n)
      (when (gethash (car (aref words i)) table)
        (push (cons i i) found)))
    (dolist (seq others)
      (let ((len (length seq)))
        (when (> len 0)
          (dotimes (i (max 0 (1+ (- n len))))
            (when (cl-loop for k from 0 below len
                           always (classicist-query--word-matches-p
                                   (nth k seq) (aref words (+ i k))))
              (push (cons i (+ i len -1)) found))))))
    (sort (delete-dups found) (lambda (a b) (< (car a) (car b))))))

(defun classicist-query--placed-p (anchor span relation within)
  "Whether SPAN stands as RELATION and WITHIN say from ANCHOR.
Both are (FIRST . LAST); the distance is in words, 1 for the next."
  (let ((after (and (> (car span) (cdr anchor)) (- (car span) (cdr anchor))))
        (before (and (< (cdr span) (car anchor)) (- (car anchor) (cdr span)))))
    (cl-flet ((near-enough (gap) (and gap (or (null within) (<= gap within)))))
      (pcase relation
        ('after (near-enough after))
        ('before (near-enough before))
        (_ (or (near-enough after) (near-enough before)
               (and (null within) (not (equal span anchor)))))))))

(defun classicist-query--passage-match (words spec)
  "The spans of WORDS that satisfy SPEC, or nil if Emacs finds none.
Each is (INDEX . SPAN), INDEX the element\\='s place in SPEC.

AN OCCURRENCE OF THE FIRST ELEMENT FROM WHICH ALL THE OTHERS STAND, the
first such in the passage, and for each other element its occurrence placed
as it says, the nearest taken.  These are the words the patterns matched,
as nearly as Emacs can say it: the patterns are Perl\\='s and are not run
here."
  (let* ((first (seq-find (lambda (c) (plist-get c :first)) spec))
         (anchors (classicist-query--occurrences words
                                                 (plist-get first :sequences)))
         (others (seq-remove (lambda (c) (plist-get c :first)) spec))
         (result nil))
    (while (and anchors (not result))
      (let* ((anchor (pop anchors))
             (spans (list (cons (seq-position spec first) anchor)))
             (ok t))
        (dolist (c others)
          (when ok
            (let ((placed (seq-filter
                           (lambda (span)
                             (classicist-query--placed-p
                              anchor span (plist-get c :relation)
                              (plist-get c :within)))
                           (classicist-query--occurrences
                            words (plist-get c :sequences)))))
              (if (not placed)
                  (setq ok nil)
                (push (cons (seq-position spec c)
                            (car (seq-sort-by
                                  (lambda (span)
                                    (min (abs (- (car span) (cdr anchor)))
                                         (abs (- (car anchor) (cdr span)))))
                                  #'< placed)))
                      spans)))))
        (when ok (setq result spans))))
    result))

(defun classicist-query--mark-passage (start end spec)
  "Mark the words between START and END, a passage\\='s body, that SPEC matched.

ONLY THE WORDS THAT SATISFY THE QUERY: the occurrence of the first element
from which the others stand as they say, and those others -- not every ἦν
in a passage whose second ἦν is the one before τούτων.  Where Emacs finds
no such set, though Diogenes found the passage, every occurrence of each
element is marked, so that no passage is left with nothing marked."
  (let* ((inhibit-read-only t)
         (lang (plist-get (car spec) :lang))
         (words (classicist-query--passage-words start end lang))
         (spans (or (classicist-query--passage-match words spec)
                    (cl-loop for c in spec
                             for index from 0
                             append (mapcar (lambda (span) (cons index span))
                                            (classicist-query--occurrences
                                             words (plist-get c :sequences)))))))
    ;; EACH WORD KNOWS ITS ELEMENT, `classicist-query-element\\=' being its
    ;; place among the elements that must appear: the search tab counts the
    ;; forms of each element from these.
    (dolist (pair spans)
      (cl-loop for i from (car (cdr pair)) to (cdr (cdr pair))
               do (add-text-properties
                   (nth 2 (aref words i)) (nth 3 (aref words i))
                   (list 'match t 'face 'match 'font-lock-face 'match
                         'classicist-query-element (car pair)))))))

(defun classicist-query--body-closed-p (end)
  "Whether the passage body ending at END has arrived whole.

THE BASE ENDS A BODY AT THE `_\\n\\=' OF ITS CLOSING LINE of underscores, and
switches to the next header only then.  So a body that ends in `_\\n\\=' is
whole, even at the end of the buffer, where the next passage has not begun
to arrive -- which is where the last passage usually is, and why waiting for
the next header left it unmarked until Diogenes found another."
  (and (>= (- end (point-min)) 2)
       (string= (buffer-substring-no-properties (- end 2) end) "_\n")))

(defun classicist-query--mark-bodies (from spec final)
  "Mark each passage body from FROM on; return where the next is to begin.

A BODY IS MARKED ONCE IT IS WHOLE (`classicist-query--body-closed-p\\='), or
the text after it is no longer a body, since the words that satisfy the
query may be in its last line.  FINAL marks the last one too, when the
search has finished."
  (let ((pos from)
        (done from))
    (while (and pos
                (< pos (point-max))
                (setq pos (text-property-not-all pos (point-max) 'body nil)))
      (let ((end (or (next-single-property-change pos 'body) (point-max))))
        (if (and (not final) (>= end (point-max))
                 (not (classicist-query--body-closed-p end)))
            (setq pos nil)
          (classicist-query--mark-passage pos end spec)
          (setq done end
                pos end))))
    done))
(defun classicist-query--attach-marks (spec)
  "Mark the words of SPEC in this results buffer as the passages arrive.

AFTER THE BASE\\='S FILTER, which inserts the text and lays out headers and
bodies, and a passage only once it is whole (`classicist-query--mark-bodies\\=');
the last when the search finishes, after the base\\='s sentinel."
  (let* ((process (get-buffer-process (current-buffer)))
         ;; FROM WHERE THIS SEARCH BEGINS, the passages above being marked.
         (from (copy-marker (if process (process-mark process) (point-min)))))
    (when (and process spec)
      (let ((filter (process-filter process))
            (sentinel (process-sentinel process)))
        (set-process-filter
         process
         (lambda (proc string)
           (funcall filter proc string)
           (when (buffer-live-p (process-buffer proc))
             (with-current-buffer (process-buffer proc)
               (set-marker from (classicist-query--mark-bodies from spec nil))))))
        (set-process-sentinel
         process
         (lambda (proc event)
           (when sentinel (funcall sentinel proc event))
           (when (buffer-live-p (process-buffer proc))
             (with-current-buffer (process-buffer proc)
               (classicist-query--mark-bodies from spec t))
             (run-hook-with-args 'classicist-query-finished-functions
                                 (process-buffer proc)))))))))
(defvar classicist-query--chosen-authors nil
  "Authors chosen before the search, for `classicist-query--with-authors\\='.
Nil asks, as always; `whole\\=' is the whole corpus; anything else is a
corpus as the base\\='s route returns it.  Bound by the search tab, whose
form chooses the authors before the search is run.")

(defun classicist-query--with-authors (corpus then)
  "Call THEN with a sub-corpus of CORPUS, or nil for the whole of it.

THE WHOLE CORPUS IS A QUESTION AND NOT A DEFAULT.  A query of several
elements reads the corpus rather than an index, and the whole TLG is a
hundred million words: a reader who meant three authors should not wait for
all of them because nothing asked.

BY THE BASE\='S ROUTE, the one every Diogenes search takes: the question
asked once, and if the whole corpus is not wanted, the corpus transient --
authors by hand, by a regexp, a saved corpus or the TLG\='s criteria -- and
the authors and works to edit before the search.  This used to ask the
question itself and then call the base, which asked it again.  A base
without `diogenes--search-whole-p\=' fails on the empty corpus a `yes\='
gives it, so there the question is still asked here first."
  (cl-flet ((then* (chosen)
              (funcall then (when chosen
                              (list :author-nums (plist-get chosen :authors))))))
    (cond
     ((eq classicist-query--chosen-authors 'whole) (funcall then nil))
     (classicist-query--chosen-authors (then* classicist-query--chosen-authors))
     ((fboundp 'diogenes--search-whole-p)
      (diogenes--search-select-authors corpus nil #'then*))
     ((y-or-n-p (format "Search the whole %s? " (upcase corpus)))
      (funcall then nil))
     ((fboundp 'diogenes--search-select-authors)
      (diogenes--search-select-authors corpus nil #'then*))
     (t (funcall then nil)))))

;;;; A saved one

;; IN ONE DIRECTORY AND ONE FORMAT WITH DIORISIS', a spec saying by its
;; `:corpus' whose it is: `diorisis-open-search' hands one of ours here.  A
;; query saved by the older query buffer has `:elements' and no `:rows', and
;; the tab makes its rows from them.

;;;###autoload
(defun classicist-query-open (&optional spec)
  "Open a saved search in a search tab, or SPEC where one is given."
  (interactive)
  (if spec
      (classicist-search-tab-open-spec spec)
    (classicist-search-tab-open-corpus "tlg")
    (classicist-search-tab-load)))

;;;; In Diogenes\' menu

(defcustom classicist-query-add-to-diogenes-menu t
  "Whether to put the search tab in Diogenes\=' menus of each corpus.

INSIDE `sg\=' AND `sl\=', and not beside them.  Those two do not run a
search: they open `diogenes--search--select-mode\=', a menu of the WAYS of
searching the corpus they carry in their scope -- Simple, Lemma, Advanced,
Wordlist.  The search tab is another, for a query of any number of terms, so
it is there as `q\=', under whichever corpus a reader has already chosen.

WHICH ALSO MEANS NO PROMPT.  The corpus is `(diogenes--tr--type)\=', the
scope of the menu the reader is standing in.  Being asked again which corpus
to search, having just pressed `sg\=', would be the menu not listening.

Nil leaves the menu alone."
  :type 'boolean
  :group 'classicist-query)

;;;###autoload
(defun classicist-query-here ()
  "Open a search tab for the corpus of the menu this was called from.

FOR `diogenes--search--select-mode\=', whose scope holds the corpus: `sg\='
sets it to the TLG and `sl\=' to the PHI, so this asks nothing."
  (interactive)
  (classicist-search-tab-open-corpus
   (or (ignore-errors (diogenes--tr--type)) "tlg")))

;; AFTER THE BASE\='S SEARCH FILE, whose menu is being added to -- and not
;; after `diogenes\=', which defines the outer menu and not this one.
;;
;; THE FORM ASKS NOTHING OF THIS FILE: it names `classicist-query-here\=',
;; which is autoloaded and so nameable before the file is in memory, and the
;; appending is written out rather than called.  Which is what `make check\='
;; requires of a cookie on a form rather than a definition, and what this
;; suite has now learnt three times.
;;;###autoload
(with-eval-after-load 'diogenes-search
  (when (and (fboundp 'transient-append-suffix)
             ;; THE OPTION, which a configuration may have set already though
             ;; this file is not loaded.
             (or (not (boundp 'classicist-query-add-to-diogenes-menu))
                 classicist-query-add-to-diogenes-menu))
    (ignore-errors
      (unless (ignore-errors
                (transient-get-suffix 'diogenes--search--select-mode "q"))
        (transient-append-suffix 'diogenes--search--select-mode "a"
          '("q" "In a search tab" classicist-query-here))))))

(provide 'classicist-query)

;;; classicist-query.el ends here
