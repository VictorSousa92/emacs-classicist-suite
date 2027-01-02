;;; classicist-search-tab.el --- a TLG-style search form in a tab of its own -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Victor Gonçalves de Sousa
;;
;; Author: Victor Gonçalves de Sousa
;; Keywords: classics, philology, greek, latin, search

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; A TAB WITH THREE WINDOWS, LAID OUT AS THE TLG'S OWN PROXIMITY SEARCH: a
;; form at the top, the results under it, and on the left the forms the
;; results contain, with their counts.
;;
;; THE FORM IS A FRONT, NOT A SECOND ENGINE.  For the Diogenes corpora it
;; fills a query of `classicist-query' -- in a buffer of its own that nobody
;; sees -- and runs it, so whole words, the places of the elements, the
;; marking and the choice of authors are that file's and are tested there.
;; For Diorisis it builds the elements of `diorisis--run'.
;;
;; ONE ROW PER ELEMENT.  A word (W), a lemma (L), or, in Diorisis, a
;; grammatical category (G); `and' or `not'; and for every row after the
;; first, where it stands from the first and within how many words.  A
;; lemma's forms may be all of them, narrowed by morphology, or picked by
;; hand.
;;
;; THE CORPUS ROW SWITCHES WITH ONE CLICK.  The terms stay where the new
;; corpus reads the same language -- the TLG, the papyri and Diorisis are all
;; Greek -- and each language keeps a query of its own, so that going to the
;; PHI and back finds the Greek query where it was left.
;;
;; THE FORMS PANEL SEARCHES AGAIN.  Unticking a form and pressing
;; `Search again' runs the search without it: the condition stays inside the
;; search, and nothing is taken out of the results afterwards.
;;
;; SEVERAL SEARCHES AT ONCE, each in a tab of its own: `New tab' in the form,
;; or `C-u M-x classicist-search-tab'.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'tab-bar)
(require 'wid-edit)
;; CUSTOMIZE'S BUTTON FACES, which the chips inherit: Doom's themes define them,
;; and in plain Emacs only cus-edit does.
(require 'cus-edit)
;; THE COLOURS OF THE FIELDS AND BUTTONS are worked out from the theme's with
;; Emacs's own `color.el', small and always there.
(require 'color)
(require 'classicist-query)

(declare-function diogenes-read-lemma "diogenes-complete"
                  (lang &optional prompt))
(declare-function diogenes--select-forms "diogenes-forms"
                  (lemma lang callback &optional prompt))
(declare-function diogenes--search-select-authors "diogenes-search"
                  (type &optional simple callback))
(declare-function diorisis--run "diorisis" (spec))
(declare-function diorisis-read-lemma "diorisis" (&optional prompt initial))
(declare-function diorisis-read-morphology "diorisis" (&optional prompt))
(declare-function diorisis--saved-file "diorisis" (name))
(declare-function diorisis--saved-searches "diorisis" ())
(declare-function evil-set-initial-state "evil-core" (mode state))
(defvar diorisis-saved-directory)

(defgroup classicist-search-tab nil
  "A search form in a tab of its own."
  :group 'classicist-query)

(defcustom classicist-search-tab-container 'auto
  "What a search, and what is opened from it, live in.

  `auto\\='      -- a workspace where persp-mode or perspective.el is running,
                  as in Doom and Spacemacs; a tab-bar tab otherwise.
  `tab\\='       -- a tab-bar tab, always.
  `workspace\\=' -- a workspace, always, where a workspace package is loaded."
  :type '(choice (const :tag "A workspace where there are workspaces, else a tab" auto)
                 (const :tag "A tab-bar tab" tab)
                 (const :tag "A workspace" workspace))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-default-corpus "tlg"
  "The corpus a new search tab starts with."
  :type '(choice (const :tag "The TLG" "tlg") (const :tag "The PHI" "phi")
                 (const :tag "The documentary papyri" "ddp")
                 (const :tag "The classical inscriptions" "ins")
                 (const :tag "The Christian inscriptions" "chr")
                 (const :tag "The Coptic texts" "cop")
                 (const :tag "The miscellaneous texts" "misc")
                 (const :tag "Diorisis" "diorisis")
                 (const :tag "The Arabic translations" "arabic")
                 (const :tag "The Arabic of OpenITI" "openiti"))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-default-context "sentence"
  "What a new search\\='s query must fall within, as Diogenes names it."
  :type '(choice (const "sentence") (const "clause") (const "phrase")
                 (const "paragraph") (string :tag "So many lines, as \"3 lines\""))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-default-order 'date
  "The order of a TLG search\\='s results: by the TLG\\='s chronology, or by
author number."
  :type '(choice (const :tag "By date" date) (const :tag "By author number" number))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-default-match 'whole
  "Where in a word a newly typed word is found.
A whole word, the start of a word, the end of one, or anywhere in a word, as
Diogenes\\=' search box says it by a space before or after."
  :type '(choice (const :tag "As a whole word" whole)
                 (const :tag "At the start of a word" start)
                 (const :tag "At the end of a word" end)
                 (const :tag "Anywhere in a word" anywhere))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-default-diacritics 'typed
  "How a newly typed word\\='s diacritics count."
  :type '(choice (const :tag "As typed" typed)
                 (const :tag "Ignoring accents, not breathings" accents)
                 (const :tag "Ignoring all diacritics" all))
  :group 'classicist-search-tab)

(defvar classicist-search-tab--displaying-for nil
  "The form whose search is starting, bound around the run, for the display
of its results.")

(defvar transient-display-buffer-action)
;; DECLARED HERE FOR WHAT COMES BEFORE THEIR DEFINITIONS: the concordance's
;; source is read by the export, which this file defines first; and three
;; functions of the base and the completion are called where they are loaded.
(defvar classicist-search-concordance--source)
;; AND THE CONCORDANCE'S ORDER, GROUPING AND VIEW, which the form's line of the
;; results sets before the concordance's part of this file defines them.
(defvar classicist-search-concordance--orders)
(defvar classicist-search-concordance--order)
(defvar classicist-search-concordance--group)
(defvar classicist-search-concordance--whole)
(defvar classicist-search-tab--features)
(defvar classicist-search-tab--lemma-analyses)
(defvar classicist-search-tab-nav-mode-map)
(defvar classicist-search-tab-origin-mode-map)
(defvar diogenes-perl-executable)
(declare-function diogenes--include-cpan "diogenes-perl-interface" ())
(declare-function diogenes--include-server "diogenes-perl-interface" ())
(declare-function diogenes--perseus-path "classicist" ())
(declare-function diogenes-complete-prepare "diogenes-complete" (&optional lang))
(declare-function diogenes-search-browse-passage "diogenes-search" (pos))
(defvar crm-separator)

(defconst classicist-search-tab--transient-action
  '((display-buffer-in-side-window) (side . bottom)
    (dedicated . t) (inhibit-same-window . t))
  "Where the transient menu opens from a search tab: along the bottom of the
frame, the whole width, covering none of the tab\\='s windows.")

(defface classicist-search-tab-active
  '((t :inherit (custom-button-pressed bold)))
  "The chosen chip: the corpus searched, a row\\='s kind.")

(defface classicist-search-tab-button
  '((t :inherit custom-button))
  "A button in the search tab.
CUSTOMIZE\\='S OWN, which a theme styles: a box and a background where the
frame can draw them, plain text in a terminal.")

(defface classicist-search-tab-primary
  '((t :inherit (bold success custom-button)))
  "The Search button, the one action of the form that runs anything.")

(defface classicist-search-tab-bar
  '((t :inherit shadow))
  "The count bars in the forms panel.")

(defface classicist-search-tab-heading
  '((t :inherit bold))
  "A heading in the form or the forms panel.")

(defvar classicist-search-tab--corpora
  '(("tlg" . "TLG") ("phi" . "PHI") ("ddp" . "Papyri")
    ("ins" . "Inscriptions") ("chr" . "Christian") ("cop" . "Coptic")
    ("misc" . "Misc") ("diorisis" . "Diorisis"))
  "The corpus row, as (TYPE . LABEL).
The Diogenes types are `classicist-query\\='\\='s; `diorisis\\=' is the Diorisis
database.  Others are added by `classicist-search-tab-register\\='.")

(defvar classicist-search-tab--engines nil
  "What searches the corpora that neither Diogenes nor Diorisis has.
An alist of (TYPE . PLIST); see `classicist-search-tab-register\\='.")

(defun classicist-search-tab-register (type label &rest engine)
  "Have the search tab offer the corpus TYPE as LABEL, searched by ENGINE.

ENGINE is a plist.  A function in it is called in the form, if it is not said
otherwise:

  `:available\\='   whether the corpus is there to be searched
  `:language\\='    a string; the corpora of one language share their terms
  `:kinds\\='       the kinds of row it answers
  `:contexts\\='    as `classicist-search-tab--contexts\\=', the first the default
  `:placeholders\\=' what an empty field says, by kind
  `:options\\='     draws the options of a ROW, the INDEX-th
  `:candidates\\='  the lemmata for what is typed, as (GLOSS . LEMMA)
  `:authors\\='     the authors, as ((NAME ID) ...), the ids strings
  `:works\\='       the works of the author ID, the same
  `:subjects\\='    its parts, as ((LABEL . PICK) ...), to be ticked at once
  `:run\\='         searches for ROWS
  `:stop\\='        whether it stopped a search that was running
  `:resume\\='      goes on with it
  `:open\\='        in the results, opens the passage at point
  `:click\\='       in the concordance, looks up the word at point

THE RESULTS ARE WRITTEN AS DIOGENES WRITES ITS OWN, so that the forms panel, the
concordance and the rest read them: a header with the property `header\\=', the
passage, its words found marked by `match\\=' and `classicist-query-element\\=',
and a line of underscores."
  (setf (alist-get type classicist-search-tab--engines nil nil #'equal) engine)
  (setq classicist-search-tab--corpora
        (append (assoc-delete-all type classicist-search-tab--corpora)
                (list (cons type label)))))

(defun classicist-search-tab--engine (key &optional corpus)
  "KEY of the engine of CORPUS, or of this form\\='s; nil for Diogenes\\=' own."
  (plist-get (cdr (assoc (or corpus (classicist-search-tab--get :corpus))
                         classicist-search-tab--engines))
             key))

(defun classicist-search-tab--offered ()
  "The corpora that can be searched, as `classicist-search-tab--corpora\\='."
  (seq-filter (lambda (corpus)
                (let ((available (classicist-search-tab--engine :available (car corpus))))
                  (or (null available) (funcall available))))
              classicist-search-tab--corpora))

(defconst classicist-search-tab--contexts
  '(("one sentence" . "sentence") ("one clause" . "clause")
    ("one phrase" . "phrase") ("one paragraph" . "paragraph")
    ("so many lines" . lines))
  "What the whole query must fall within, for the Diogenes corpora.")

(defun classicist-search-tab--contexts ()
  "What a query of this form can be said to fall within."
  (or (classicist-search-tab--engine :contexts) classicist-search-tab--contexts))

(defconst classicist-search-tab--relations
  '(("either side of" . near) ("after" . after) ("before" . before))
  "Where an element stands from the first.")


;;;; State

;; THE STATE IS THE FORM BUFFER'S, in one plist that survives the mode being
;; set again at every redraw (it is permanent-local).  The keys:
;;
;;   :corpus      a type from `classicist-search-tab--corpora'
;;   :rows        the elements, as row plists (see `classicist-search-tab--row')
;;   :context     a context of `classicist-query', "sentence" by default
;;   :count       `words' or `nodes', for Diorisis
;;   :authors     nil to ask, `whole', or a corpus from the base's route
;;   :by-lang     ((LANG ROWS CONTEXT) ...), the query each language keeps
;;   :fields      the editable fields of this drawing, (WIDGET ROW KEY)
;;   :query       the hidden `classicist-query' buffer
;;   :panel       the forms panel's buffer
;;   :results     the buffer in the results window
;;   :positive    for each element that must appear, its row's index
;;   :tab         the name of this form's tab

(defvar-local classicist-search-tab--state nil
  "The form\\='s state; see the commentary above.")
(put 'classicist-search-tab--state 'permanent-local t)

(defvar-local classicist-search-tab--form nil
  "In the forms panel and the hidden query buffer, the form they serve.")
(put 'classicist-search-tab--form 'permanent-local t)

(defvar classicist-search-tab--waiting nil
  "The forms whose search has started and whose results have not appeared.")

(defvar classicist-search-tab--forms nil
  "Every form buffer, the one used last first.")

(defun classicist-search-tab--get (key)
  "KEY of this form\\='s state."
  (plist-get classicist-search-tab--state key))

(defun classicist-search-tab--put (key value)
  "Set KEY of this form\\='s state to VALUE."
  (setq classicist-search-tab--state
        (plist-put classicist-search-tab--state key value)))

(defun classicist-search-tab--row (&optional kind)
  "An empty row of KIND, `word\\=' by default.

A ROW IS A PLIST: `:kind\\=' (`word\\=', `lemma\\=' or `category\\='), `:value\\=', `:negate\\=',
`:relation\\=' and `:within\\=' (where it stands from the first), `:match\\=' and
`:diacritics\\=' (how a word is matched: see `classicist-search-tab--matches\\='
and `classicist-search-tab--diacritics\\='), `:morph\\=' and `:picked\\=' (how a
lemma\\='s forms are chosen), and `:exclude\\=' (forms unticked in the panel,
folded).

A WHOLE WORD BY DEFAULT, which is what a reader typing a word means, and
which lets a query go by the index; a pattern inside words is one choice
away.  The defaults are `classicist-search-tab-default-match\\=' and
`classicist-search-tab-default-diacritics\\='."
  (list :kind (or kind 'word) :value "" :negate nil :relation 'near
        :within nil :match classicist-search-tab-default-match
        :diacritics classicist-search-tab-default-diacritics
        :morph nil :picked nil :exclude nil))

(defconst classicist-search-tab--matches
  '(("whole word" . whole) ("word start" . start)
    ("word end" . end) ("in a word" . anywhere))
  "Where in a word a typed word may be found, as Diogenes says it.
A whole word is a space before it and after it in Diogenes\\=' own search box;
the start of a word, a space before; the end, a space after; and anywhere in
a word, no space at all.")

(defconst classicist-search-tab--diacritics
  '(("as typed" . typed) ("no accents" . accents) ("no diacritics" . all))
  "How a typed word\\='s diacritics count.

AS DIOGENES DECIDES IT FROM THE WORD: compared strictly where it has an
accent, an iota subscript or a capital; loosely, but with its breathings,
where it has breathings and nothing else; and in any accentuation and with
either breathing where it has none.  `No accents\\=' and `no diacritics\\=' are
the word sent with those taken off.")

(defun classicist-search-tab--match (row)
  "How ROW\\='s word is matched, from `:match\\=', or the old `:whole\\=' flag."
  (or (plist-get row :match)
      (if (plist-get row :whole) 'whole 'anywhere)))

(defun classicist-search-tab--without-diacritics (value mode)
  "VALUE without the diacritics MODE leaves out, `accents\\=' or `all\\='.
In Greek letters or in beta code, as it was typed."
  (if (not (memq mode '(accents all)))
      value
    ;; WITHOUT CASE FOLDING, under which the iota subscript the class removes
    ;; is the same letter as ι, and every iota went with the accents.
    (let ((value (downcase value))
          (case-fold-search nil))
      (if (string-match-p "\\cg" value)
          (ucs-normalize-NFC-string
           (replace-regexp-in-string
            (if (eq mode 'all) "[\u0300-\u036f]" "[\u0300\u0301\u0342\u0345\u0308]")
            "" (ucs-normalize-NFD-string value)))
        (replace-regexp-in-string
         (if (eq mode 'all) "[/\\\\=|+()*]" "[/\\\\=|+*]") "" value)))))

(defun classicist-search-tab--set-row (index key value)
  "Set KEY of row INDEX to VALUE."
  (let ((rows (copy-sequence (classicist-search-tab--get :rows))))
    (setf (nth index rows) (plist-put (copy-sequence (nth index rows))
                                      key value))
    (classicist-search-tab--put :rows rows)))

(defun classicist-search-tab--language (&optional corpus)
  "The language of CORPUS, or of this form\\='s corpus."
  (let ((corpus (or corpus (classicist-search-tab--get :corpus))))
    (cond ((equal corpus "diorisis") "greek")
          ((classicist-search-tab--engine :language corpus))
          ((fboundp 'diogenes--probable-corpus-language)
           (or (ignore-errors (diogenes--probable-corpus-language corpus)) ""))
          ((equal corpus "phi") "latin")
          (t "greek"))))

(defun classicist-search-tab--kinds (&optional corpus)
  "The kinds of row CORPUS can answer.
A LEMMA WANTS A WORD LIST, and only Greek and Latin have one; a category
alone wants every token analysed, which only Diorisis has."
  (let ((corpus (or corpus (classicist-search-tab--get :corpus))))
    (or (classicist-search-tab--engine :kinds corpus)
        (append '(word)
                (when (member (classicist-search-tab--language corpus)
                              '("greek" "latin"))
                  '(lemma))
                (when (equal corpus "diorisis") '(category))))))

(defun classicist-search-tab--sync ()
  "Read the editable fields of this drawing into the rows."
  (dolist (field (classicist-search-tab--get :fields))
    (pcase-let ((`(,widget ,index ,key) field))
      (let ((value (ignore-errors (widget-value widget))))
        (when (stringp value)
          (classicist-search-tab--set-row
           index key
           (if (eq key :within)
               (let ((said (string-trim value)))
                 (and (string-match-p "\\`[0-9]+\\'" said)
                      (max 1 (string-to-number said))))
             (string-trim value))))))))


;;;; The form

(defvar-keymap classicist-search-form-mode-map
  :doc "The search form: the widgets' keys, and a few of its own."
  :parent widget-keymap
  "C-c C-c" #'classicist-search-tab-run
  "C-c C-t" #'classicist-search-tab-run-new
  "C-c C-a" #'classicist-search-tab-authors
  "C-c C-e" #'classicist-search-tab-add-term
  "C-c C-d" #'classicist-search-tab-delete-row
  "C-c C-v" #'classicist-search-tab-choose-corpus
  "C-c C-h" #'classicist-search-tab-history
  "C-c C-u" #'classicist-search-tab-discard
  "C-c C-g" #'classicist-search-tab-stop-or-resume
  "M-p" #'classicist-search-tab-history-previous
  "M-n" #'classicist-search-tab-history-next
  "C-c C-n" #'classicist-search-tab-new
  "C-c C-k" #'classicist-search-tab-clear
  "C-c C-s" #'classicist-search-tab-save
  "C-c C-l" #'classicist-search-tab-load
  "C-c C-o" #'classicist-search-tab-show-forms
  "C-c C-q" #'classicist-search-tab-quit
  "C-c ?" #'classicist-search-tab-toggle-keys)

(define-derived-mode classicist-search-form-mode nil "Search form"
  "The form of a search tab: TAB moves between fields, RET presses.

NO MODE LINE: the window is the form, and what a mode line would say -- the
buffer, its size, the cursor\\='s column -- is nothing to it.  The keys are in
the header line instead, which replaces the two lines of help the form used
to end with."
  (setq-local truncate-lines t)
  (setq-local mode-line-format nil)
  (setq-local header-line-format
              ;; SHORT: the keys are in a block at the form's top, by what
              ;; they do, and a header line is one line, cut at the window.
              (propertize " Search   C-c C-c search · C-c ? keys · C-c C-q quit · TAB next field"
                          'face 'shadow))
  (setq-local transient-display-buffer-action
              classicist-search-tab--transient-action)
  ;; THE TAB'S OWN COMPLETION ALONE, without the global ones after it: with
  ;; completions offered as one types, a word's field would otherwise get
  ;; other packages' suggestions.
  (setq-local completion-at-point-functions
              (list #'classicist-search-tab--lemma-capf))
  (classicist-search-tab--setup-auto-complete)
  (add-hook 'after-change-functions
            #'classicist-search-tab--placeholders-after-change t t)
  (add-hook 'post-command-hook #'classicist-search-tab--click-to-text nil t)
  (classicist-search-tab-nav-mode 1))

(defun classicist-search-tab--button (label action &optional help face)
  "A chip showing LABEL, which calls ACTION with the click\\='s event.

FACE is the chip\\='s, `classicist-search-tab-button\\=' by default.  NO
BRACKETS: push-button takes them from `widget-push-button-prefix\\=' and its
suffix, and a boxed chip is already a button by its look."
  (let ((widget-push-button-prefix "")
        (widget-push-button-suffix ""))
    ;; THREE ARGUMENTS, as `widget-apply' passes them: the button, the part
    ;; of it that was pressed, and the event.
    (widget-create 'push-button
                   :notify (lambda (_widget &optional _child event)
                             (funcall action event))
                   :help-echo help
                   :button-face (or face 'classicist-search-tab-button)
                   :mouse-face 'custom-button-mouse
                   (format " %s " label))))

(defun classicist-search-tab--chip (label face)
  "LABEL as a chip that is not a button, in FACE."
  (widget-insert (propertize (format " %s " label) 'face face)))

(defun classicist-search-tab--redraw-after (function)
  "A button action: read the fields, call FUNCTION, redraw the form."
  (lambda (event)
    (classicist-search-tab--sync)
    (funcall function event)
    (classicist-search-tab--render)))

(defcustom classicist-search-tab-show-keys t
  "Whether a search tab\\='s form begins with its keys, grouped by what they do.
`C-c ?\\=' shows or hides them in a tab, whichever this says."
  :type 'boolean
  :group 'classicist-search-tab)

(defconst classicist-search-tab--key-groups
  '(("Search" (classicist-search-tab-run . "search") (classicist-search-tab-stop-or-resume . "stop or resume")
     (classicist-search-tab-discard . "discard results") (classicist-search-tab-clear . "clear"))
    ("Move" (classicist-search-tab-next-pane . "next pane") (classicist-search-tab-go-form . "form")
     (classicist-search-tab-go-results . "results") (classicist-search-tab-go-panel . "forms")
     (classicist-search-tab-authors . "authors"))
    ("Edit" (classicist-search-tab-add-term . "add term") (classicist-search-tab-delete-row . "delete row")
     (classicist-search-tab-choose-corpus . "corpus") (classicist-search-tab-save . "save")
     (classicist-search-tab-load . "load") (classicist-search-tab-show-forms . "what a term looks for"))
    ("Results" (classicist-search-concordance . "concordance") (classicist-search-copy-citation . "cite")
     (classicist-search-export . "export") (classicist-search-tab-back . "back to the search"))
    ("Tabs" (classicist-search-tab-run-new . "search in a new tab") (classicist-search-tab-new . "new tab")
     (classicist-search-tab-history . "history") (classicist-search-tab-quit . "quit")
     (classicist-search-tab-toggle-keys . "these keys")))
  "The form\\='s block of keys: groups of (COMMAND . WHAT IT DOES).
THE KEYS ARE NOT WRITTEN HERE but read from the tab\\='s keymaps when the form
is drawn, so that the block cannot say a key the tab does not have.")

(defun classicist-search-tab--key-of (command)
  "COMMAND\\='s key in a search tab, as `key-description\\=' writes it, or nil."
  (let ((keys (where-is-internal
               command
               (delq nil (list classicist-search-form-mode-map
                               classicist-search-tab-nav-mode-map
                               classicist-search-tab-origin-mode-map
                               (and (boundp 'diogenes-search-mode-map)
                                    (symbol-value 'diogenes-search-mode-map))))
               t)))
    (and keys (key-description keys))))

(defun classicist-search-tab--keys-lines ()
  "The form\\='s block of keys: a line for each group, each key it has."
  (mapconcat
   (lambda (group)
     (let ((said (delq nil (mapcar (lambda (entry)
                                     (let ((key (classicist-search-tab--key-of (car entry))))
                                       (and key (concat key " " (cdr entry)))))
                                   (cdr group)))))
       (if said
           (concat " " (string-pad (car group) 9) (string-join said " · ") "\n")
         "")))
   classicist-search-tab--key-groups ""))

(defun classicist-search-tab--keys-shown-p ()
  "Whether this form shows its keys: as `C-c ?\\=' last set them, or the option."
  (pcase (classicist-search-tab--get :keys)
    ('shown t)
    ('hidden nil)
    (_ classicist-search-tab-show-keys)))

(defun classicist-search-tab-toggle-keys ()
  "Show or hide the keys at the top of this tab\\='s form."
  (interactive)
  (let ((form (classicist-search-tab--this-form)))
    (with-current-buffer form
      (classicist-search-tab--sync)
      (classicist-search-tab--put :keys (if (classicist-search-tab--keys-shown-p) 'hidden 'shown))
      (classicist-search-tab--render))))

(defun classicist-search-tab--render (&optional focus)
  "Draw this form from its state; put point in row FOCUS\\='s field.

THE FIELDS ARE NOT READ HERE.  Every button reads them before it changes a
row (`classicist-search-tab--redraw-after\\='); reading them again here would
put back the old text over what the button has just set -- a lemma chosen
with completion, overwritten by the empty field it was chosen for.

THE WINDOW FITS THE FORM, so that the results under it have the rest of the
height."
  (let ((state classicist-search-tab--state)
        (inhibit-read-only t))
    (classicist-search-form-mode)
    (erase-buffer)
    (remove-overlays)
    (setq classicist-search-tab--state
          (plist-put (plist-put state :fields nil) :placeholders nil))
    (widget-insert "\n")
    (when (classicist-search-tab--keys-shown-p)
      (widget-insert (propertize (classicist-search-tab--keys-lines) 'face 'shadow) "\n"))
    (classicist-search-tab--draw-corpora)
    (widget-insert "\n")
    (let ((rows (classicist-search-tab--get :rows)))
      (cl-loop for row in rows
               for index from 0
               do (classicist-search-tab--draw-row row index)))
    (widget-insert (make-string 19 ?\s))
    (classicist-search-tab--button
     "+ Add term" (classicist-search-tab--redraw-after
                   (lambda (_)
                     (classicist-search-tab--put
                      :rows (append (classicist-search-tab--get :rows)
                                    (list (classicist-search-tab--row))))
                     (setq focus (1- (length (classicist-search-tab--get
                                              :rows))))))
     "Add a row" 'shadow)
    (widget-insert "\n\n")
    (classicist-search-tab--draw-settings)
    (widget-insert "\n\n")
    (classicist-search-tab--draw-actions)
    (widget-insert "\n")
    (widget-setup)
    (classicist-search-tab--update-placeholders)
    (let ((field (seq-find (lambda (f) (eql (nth 1 f) (or focus 0)))
                           (classicist-search-tab--get :fields))))
      (goto-char (if field (widget-field-start (car field)) (point-min))))
    (let ((window (get-buffer-window (current-buffer))))
      (when (and window
                 (memq (classicist-search-tab--results-direction) '(below above))
                 (window-in-direction (classicist-search-tab--results-direction)
                                      window))
        (ignore-errors
          (fit-window-to-buffer window (max 10 (/ (frame-height) 2)) 8))))))

(defun classicist-search-tab--draw-corpora ()
  "The corpus row: a chip for each corpus, the one searched filled."
  (widget-insert (propertize " Corpus  " 'face 'shadow))
  (dolist (corpus (classicist-search-tab--offered))
    ;; A SECOND ROW where the window has no room for the chip and its border.
    (when (> (+ (current-column) (string-width (cdr corpus)) 4)
             (let ((window (get-buffer-window (current-buffer) t)))
               (if window (window-width window) 100)))
      (widget-insert "\n         "))
    (if (equal (car corpus) (classicist-search-tab--get :corpus))
        (classicist-search-tab--chip (cdr corpus) 'classicist-search-tab-active)
      (let ((type (car corpus)))
        (classicist-search-tab--button
         (cdr corpus)
         (lambda (_) (classicist-search-tab-switch type))
         (format "Search the %s" (cdr corpus)))))
    (widget-insert " "))
  (widget-insert "\n"))

(defun classicist-search-tab--kind-label (kind)
  "The letter of KIND."
  (pcase kind ('word "W") ('lemma "L") ('category "G") ('root "R")))

(defconst classicist-search-tab--kind-help
  '((word . "a word, or a pattern")
    (lemma . "every form of a lemma")
    (category . "a grammatical category, in Diorisis")
    (root . "every word of a root"))
  "What each kind of row is, for its chip\\='s tooltip.")

(defconst classicist-search-tab--placeholder
  '((word . "a word, Greek or beta code")
    (lemma . "a lemma: type, and it completes"))
  "What an empty field says it is for.")

(defun classicist-search-tab--draw-row (row index)
  "Draw ROW, the INDEX-th, on its line or two.

IN COLUMNS, so that the eye reads down: and or not, the kind, the field, its
options, and the cross that deletes it; the place of a row after the first
goes under its field."
  (let ((kinds (classicist-search-tab--kinds))
        (kind (plist-get row :kind)))
    ;; AND OR NOT, six columns wide, as the first row's space is.
    (if (= index 0)
        (widget-insert (make-string 6 ?\s))
      (classicist-search-tab--button
       (if (plist-get row :negate) "not" "and")
       (classicist-search-tab--redraw-after
        (lambda (_)
          (classicist-search-tab--set-row index :negate
                                          (not (plist-get row :negate)))))
       "Must appear, or must not")
      (widget-insert " "))
    ;; THE KIND: a chip for each, the chosen one filled, the ones the corpus
    ;; cannot answer greyed.
    (dolist (one (or (classicist-search-tab--engine :kinds) '(word lemma category)))
      (let ((label (classicist-search-tab--kind-label one)))
        (cond
         ((eq one kind)
          (classicist-search-tab--chip label 'classicist-search-tab-active))
         ((memq one kinds)
          (let ((one one))
            (classicist-search-tab--button
             label
             (lambda (_)
               (classicist-search-tab--sync)
               (classicist-search-tab--set-row index :kind one)
               (classicist-search-tab--set-row index :value "")
               (classicist-search-tab--render index))
             (cdr (assq one classicist-search-tab--kind-help)))))
         (t (classicist-search-tab--chip label 'shadow))))
      (widget-insert " "))
    (widget-insert " ")
    (pcase kind
      ('category
       ;; A CATEGORY IS CHOSEN, NOT TYPED: Diorisis' own prompt completes on
       ;; the corpus' values, one feature at a time.
       (widget-insert (let ((v (plist-get row :value)))
                        (if (string-empty-p v)
                            (propertize (format "%-22s" "choose the features")
                                        'face 'shadow)
                          (format "%-22s" v))))
       (widget-insert " ")
       (classicist-search-tab--button
        "choose ▾" (classicist-search-tab--redraw-after
                    (lambda (_)
                      (classicist-search-tab--set-row
                       index :value
                       (diorisis-read-morphology "Analysed: "))))
        "Choose the features"))
      (_
       (let ((field (widget-create 'editable-field
                                   :size 22 :format "%v"
                                   :classicist-kind kind
                                   ;; M-TAB IN THE FIELD is `widget-complete',
                                   ;; which calls this: the lemma completes there
                                   ;; as it does with a popup as one types.
                                   :complete-function #'completion-at-point
                                   (or (plist-get row :value) ""))))
         (classicist-search-tab--put
          :fields (cons (list field index :value)
                        (classicist-search-tab--get :fields)))
         (classicist-search-tab--put
          :placeholders (cons (cons field
                                    (cdr (assq kind
                                               (or (classicist-search-tab--engine
                                                    :placeholders)
                                                   classicist-search-tab--placeholder))))
                              (classicist-search-tab--get :placeholders))))
       (widget-insert " ")
       (cond ((classicist-search-tab--engine :options)
              (funcall (classicist-search-tab--engine :options) row index))
             ((eq kind 'lemma)
              (classicist-search-tab--draw-lemma-buttons row index))
             (t (classicist-search-tab--draw-word-options row index)))))
    (widget-insert "  ")
    (classicist-search-tab--button
     "×" (classicist-search-tab--redraw-after
          (lambda (_)
            (let ((rows (classicist-search-tab--get :rows)))
              (classicist-search-tab--put
               :rows (or (append (seq-take rows index)
                                 (seq-drop rows (1+ index)))
                         (list (classicist-search-tab--row)))))))
     "Delete this row" 'shadow)
    (widget-insert "\n")
    ;; WHERE IT STANDS, under the field, for every row after the first.
    (unless (= index 0)
      (widget-insert (make-string 19 ?\s))
      (widget-insert (propertize (if (plist-get row :negate) "not within "
                                   "within ")
                                 'face 'shadow))
      (let ((field (widget-create 'editable-field
                                  :size 3 :format "%v"
                                  (let ((w (plist-get row :within)))
                                    (if w (number-to-string w) "")))))
        (classicist-search-tab--put
         :fields (cons (list field index :within)
                       (classicist-search-tab--get :fields))))
      (widget-insert
       (propertize (format " %s  "
                           (if (equal (classicist-search-tab--get :corpus)
                                      "diorisis")
                               (symbol-name (or (classicist-search-tab--get
                                                 :count)
                                                'words))
                             "words"))
                   'face 'shadow))
      (classicist-search-tab--button
       (concat (car (rassq (or (plist-get row :relation) 'near)
                           classicist-search-tab--relations))
               " ▾")
       (classicist-search-tab--redraw-after
        (lambda (event)
          (let ((chosen (widget-choose "Where it stands"
                                       classicist-search-tab--relations
                                       event)))
            (when chosen
              (classicist-search-tab--set-row index :relation chosen)))))
       "Where it stands from the first")
      (widget-insert (propertize " the first    empty: anywhere in it"
                                 'face 'shadow))
      (widget-insert "\n"))))

(defun classicist-search-tab--draw-word-options (row index)
  "A typed word\\='s two settings: where in a word, and its diacritics.
TWO SETTINGS AND NOT ONE.  Whether a word may be part of a longer one, and
whether its accents count, are separate questions, and one checkbox for
`whole word\\=' answered the first and said nothing of the second."
  (classicist-search-tab--button
   (concat (car (rassq (classicist-search-tab--match row)
                       classicist-search-tab--matches))
           " ▾")
   (classicist-search-tab--redraw-after
    (lambda (event)
      (let ((chosen (widget-choose
                     "Where in a word"
                     '(("As a whole word" . whole)
                       ("At the start of a word" . start)
                       ("At the end of a word" . end)
                       ("Anywhere in a word" . anywhere))
                     event)))
        (when chosen
          (classicist-search-tab--set-row index :match chosen)))))
   "Whether the word may be part of a longer one")
  (unless (equal (classicist-search-tab--language) "latin")
    (widget-insert " ")
    (classicist-search-tab--button
     (concat (car (rassq (or (plist-get row :diacritics) 'typed)
                         classicist-search-tab--diacritics))
             " ▾")
     (classicist-search-tab--redraw-after
      (lambda (event)
        (let ((chosen (widget-choose
                       "Diacritics"
                       '(("As typed: accents and breathings count where given" . typed)
                         ("Ignore accents; breathings still count" . accents)
                         ("Ignore all diacritics" . all))
                       event)))
          (when chosen
            (classicist-search-tab--set-row index :diacritics chosen)))))
     "Whether the word\\='s accents and breathings must match")))

(defun classicist-search-tab--draw-lemma-buttons (row index)
  "The buttons of a lemma ROW, the INDEX-th: choosing it, and its forms."
  (classicist-search-tab--button
   "…" (classicist-search-tab--redraw-after
        (lambda (_)
          (let ((lang (classicist-search-tab--language)))
            (classicist-search-tab--set-row
             index :value
             (classicist-query--as-typed
              (if (equal (classicist-search-tab--get :corpus) "diorisis")
                  (diorisis-read-lemma "Lemma: ")
                (diogenes-read-lemma lang))
              lang)))))
   "Choose the lemma, with completion")
  (widget-insert " ")
  (classicist-search-tab--button
   (concat (cond ((plist-get row :picked)
                  (format "%d picked" (length (plist-get row :picked))))
                 ((plist-get row :morph) (format "as %s" (plist-get row :morph)))
                 (t "all forms"))
           " ▾")
   (lambda (event)
     (classicist-search-tab--sync)
     (classicist-search-tab--choose-forms index event))
   "All the forms, narrowed by morphology, or picked by hand"))

(defun classicist-search-tab--choose-forms (index event)
  "Choose how the forms of lemma row INDEX are taken; EVENT is the click."
  (let* ((diorisis (equal (classicist-search-tab--get :corpus) "diorisis"))
         (choices (append '(("all its forms" . all)
                            ("narrowed by morphology" . morph))
                          (unless diorisis
                            '(("picked by hand" . pick)))))
         (chosen (widget-choose "Which forms" choices event))
         (row (nth index (classicist-search-tab--get :rows)))
         (lang (classicist-search-tab--language))
         (form (current-buffer)))
    (pcase chosen
      ('all
       (classicist-search-tab--set-row index :morph nil)
       (classicist-search-tab--set-row index :picked nil)
       (classicist-search-tab--render index))
      ('morph
       (classicist-search-tab--set-row
        index :morph (if diorisis
                         (diorisis-read-morphology "Analysed: ")
                       (classicist-query-read-morphology)))
       (classicist-search-tab--set-row index :picked nil)
       (classicist-search-tab--render index))
      ('pick
       (when (string-empty-p (plist-get row :value))
         (user-error "Give the lemma first"))
       (diogenes--select-forms
        (plist-get row :value) lang
        (lambda (forms)
          (when (and forms (buffer-live-p form))
            (with-current-buffer form
              (classicist-search-tab--sync)
              (classicist-search-tab--set-row index :picked forms)
              (classicist-search-tab--set-row index :morph nil)
              (classicist-search-tab--render index))
            (classicist-search-tab--show-form form)))
        (format "Pick the forms of %s to search for:"
                (plist-get row :value)))))))

(defun classicist-search-tab--draw-settings ()
  "What the query falls within, the order, and the authors.

THE SEARCH\\='S OWN SETTINGS ON ONE LINE, the authors on the next, each a chip
with its own cross; `+ choose\\=' opens the authors pane on the right."
  (if (equal (classicist-search-tab--get :corpus) "diorisis")
      (progn
        (widget-insert (propertize " Within one sentence   Count in "
                                   'face 'shadow))
        (classicist-search-tab--button
         (symbol-name (or (classicist-search-tab--get :count) 'words))
         (classicist-search-tab--redraw-after
          (lambda (_)
            (classicist-search-tab--put
             :count (if (eq (classicist-search-tab--get :count) 'nodes)
                        'words 'nodes))))
         "Words, or nodes, which count the punctuation too")
        (widget-insert "\n\n")
        (classicist-search-tab--draw-authors-chips))
    (widget-insert (propertize " Within " 'face 'shadow))
    (classicist-search-tab--button
     (concat
      (let ((context (or (classicist-search-tab--get :context) "sentence")))
        (or (car (rassoc context (classicist-search-tab--contexts)))
            (if (string-match-p "\\`[0-9]+" context)
                (format "%s" context) context)))
      " ▾")
     (classicist-search-tab--redraw-after
      (lambda (event)
        (let ((chosen (widget-choose "Within" (classicist-search-tab--contexts)
                                     event)))
          (when chosen
            (classicist-search-tab--put
             :context (pcase chosen
                        ('lines (let ((n (read-number "How many lines: " 3)))
                                  (format "%d line%s" n (if (= n 1) "" "s"))))
                        ('words (let ((n (max 1 (read-number "How many words: " 20))))
                                  (format "%d word%s" n (if (= n 1) "" "s"))))
                        (_ chosen)))))))
     "What the whole query must fall within")
    (when (equal (classicist-search-tab--get :corpus) "tlg")
      (widget-insert (propertize "   Order " 'face 'shadow))
      (classicist-search-tab--button
       (if (eq (classicist-search-tab--get :order) 'number)
           "by author number ▾" "by date ▾")
       (classicist-search-tab--redraw-after
        (lambda (_)
          (classicist-search-tab--put
           :order (if (eq (classicist-search-tab--get :order) 'number)
                      'date 'number))))
       "The TLG\\='s chronology, or the authors\\=' numbers"))
    (widget-insert "\n\n")
    (classicist-search-tab--draw-authors-chips)))

(defun classicist-search-tab--take-pick (pick)
  "Have this form search PICK, and its authors pane show it where that is open."
  (classicist-search-tab--put
   :authors (classicist-search-tab--pick->corpus
             pick (classicist-search-tab--get :corpus)))
  (classicist-search-tab--put :pick pick)
  (let ((pane (classicist-search-tab--get :authors-pane)))
    (when (and (buffer-live-p pane) (get-buffer-window pane))
      (classicist-search-tab--render-authors (current-buffer)))))

(defun classicist-search-tab--draw-authors-chips ()
  "The authors searched, each a chip with a cross, and `+ choose\\='."
  (widget-insert (propertize " Authors " 'face 'shadow))
  (let* ((corpus (classicist-search-tab--get :corpus))
         (pick (classicist-search-tab--corpus->pick
                (classicist-search-tab--get :authors))))
    (if (null pick)
        (widget-insert (propertize "the whole corpus " 'face 'shadow))
      ;; A SUBJECT TICKED WHOLE is one chip, not one for each of its authors.
      (let ((parted (classicist-search-tab--pick-parted corpus pick)))
        (setq pick (cdr parted))
        (dolist (subject (car parted))
          (classicist-search-tab--button
           (concat subject " ×")
           (classicist-search-tab--redraw-after
            (lambda (_)
              (classicist-search-tab--take-pick
               (classicist-search-tab--toggled-subject
                corpus subject (classicist-search-tab--corpus->pick
                                (classicist-search-tab--get :authors))))))
           "Take this subject off")
          (widget-insert " ")))
      (dolist (entry pick)
        (let ((num (car entry)))
          (classicist-search-tab--button
           (concat (classicist-search-tab--pick-said corpus entry) " ×")
           (classicist-search-tab--redraw-after
            (lambda (_)
              (let* ((pick (classicist-search-tab--corpus->pick
                            (classicist-search-tab--get :authors)))
                     (works (cdr (assoc num pick)))
                     (off (cdr entry))
                     ;; WHAT HE HAS IN A SUBJECT with a chip of its own stays.
                     (left (and (not (eq off 'all))
                                (seq-difference
                                 (classicist-search-tab--all-works corpus num works)
                                 off)))
                     (pick (assoc-delete-all num (copy-sequence pick))))
                (classicist-search-tab--take-pick
                 (if left (append pick (list (cons num left))) pick)))))
           "Take this author off")
          (widget-insert " "))))
    (classicist-search-tab--button
     "+ choose" (lambda (_) (classicist-search-tab-authors))
     "Choose authors and works, in the pane on the right (C-c C-a)"
     'shadow)
    ;; CHANGED SINCE THE SEARCH, where the results on screen were searched
    ;; with other authors: the reader sees that Search is what applies them.
    (when (and (classicist-search-tab--get :searched)
               (not (equal (classicist-search-tab--get :authors)
                           (classicist-search-tab--get :searched-authors))))
      (widget-insert (propertize "  changed since the last search: Search to apply"
                                 'face 'warning)))))

(defun classicist-search-tab--authors-said ()
  "The authors this form will search, in a few words, for a header line."
  (let* ((corpus (classicist-search-tab--get :corpus))
         (pick (classicist-search-tab--corpus->pick
                (classicist-search-tab--get :authors))))
    (pcase-let ((`(,subjects . ,rest)
                 (and pick (classicist-search-tab--pick-parted corpus pick))))
      (cond ((null pick) "the whole corpus")
            (subjects (concat (string-join subjects ", ")
                              (and rest (format " and %d more author%s" (length rest)
                                                (if (cdr rest) "s" "")))))
            ((null (cdr pick)) (classicist-search-tab--pick-said corpus (car pick)))
            (t (format "%d authors" (length pick)))))))

;;;; Authors and works

;; A PICK is what the authors pane edits: ((AUTHOR . all) (AUTHOR . (WORK ...))
;; ...), the numbers as strings.  A CORPUS is what a search is given, as the
;; base's corpora are: (:type TYPE :authors AUTHORS), AUTHORS a vector of
;; author numbers, or a plist from each author to its works -- 1 for all of
;; them -- where works are chosen.  Diogenes' select_authors reads both.

(defvar classicist-search-tab--author-lists nil
  "The authors of each corpus, as the base lists them: ((TYPE . ((NAME NUM) ...))).")

(defvar classicist-search-tab--work-lists (make-hash-table :test #'equal)
  "The works of each author, keyed by TYPE and number: ((NAME NUM) ...).")

(defvar classicist-search-tab--categories nil
  "The TLG\\='s categories of authors, as the base lists them, once asked for.")

(defun classicist-search-tab--num (x width)
  "X, an author or work number, as a string of WIDTH digits."
  (if (numberp x) (format (format "%%0%dd" width) x) (format "%s" x)))

(declare-function diorisis--select "diorisis" (query &optional values))
(declare-function diorisis--column "diorisis" (column))

(defun classicist-search-tab--diorisis-allowed (filters)
  "The Diorisis authors whose texts meet every category in FILTERS."
  (let ((clauses nil) (values nil))
    (cl-loop for (key value) on filters by #'cddr
             for column = (substring (symbol-name key) 1)
             do (push (format "%s IN (%s)" column
                              (mapconcat (lambda (_) "?") (append value nil) ", "))
                      clauses)
             (setq values (append values (append value nil))))
    (mapcar #'car
            (ignore-errors
              (diorisis--select
               (concat "SELECT DISTINCT author_id FROM texts WHERE "
                       (mapconcat #'identity (nreverse clauses) " AND "))
               values)))))

(defun classicist-search-tab--author-list (type)
  "The authors of corpus TYPE, as ((NAME NUM) ...), asked for once.
For Diorisis, from its own catalogue of texts."
  (or (alist-get type classicist-search-tab--author-lists nil nil #'equal)
      (let ((list (ignore-errors
                    (cond
                     ((classicist-search-tab--engine :authors type)
                      (funcall (classicist-search-tab--engine :authors type)))
                     ((equal type "diorisis")
                        (mapcar (lambda (row) (list (or (nth 1 row) (nth 0 row))
                                                    (nth 0 row)))
                                (diorisis--select "SELECT DISTINCT author_id, author\
 FROM texts ORDER BY author")))
                     (t (diogenes--get-author-list (list :type type)))))))
        (when list
          (setf (alist-get type classicist-search-tab--author-lists nil nil #'equal)
                list))
        list)))

(defun classicist-search-tab--work-list (type num)
  "The works of author NUM in corpus TYPE, as ((NAME NUM) ...), asked for once."
  (let ((key (concat type "/" num)))
    (or (gethash key classicist-search-tab--work-lists)
        (let ((list (ignore-errors
                      (cond
                       ((classicist-search-tab--engine :works type)
                        (funcall (classicist-search-tab--engine :works type) num))
                       ((equal type "diorisis")
                          (mapcar (lambda (row) (list (or (nth 0 row) (nth 1 row))
                                                      (nth 1 row)))
                                  (diorisis--select "SELECT work, work_id FROM texts\
 WHERE author_id = ? ORDER BY work_id" (list num))))
                       (t (diogenes--get-works-list (list :type type) num))))))
          (when list (puthash key list classicist-search-tab--work-lists))
          list))))

(defun classicist-search-tab--author-name (type num)
  "The name of author NUM in corpus TYPE, or the number where it is unknown."
  (or (car (seq-find (lambda (e) (equal (classicist-search-tab--num (cadr e) 4)
                                        num))
                     (classicist-search-tab--author-list type)))
      num))

(defun classicist-search-tab--work-name (type num work)
  "The title of WORK of author NUM in corpus TYPE, or the number."
  (or (car (seq-find (lambda (e) (equal (classicist-search-tab--num (cadr e) 3)
                                        work))
                     (classicist-search-tab--work-list type num)))
      work))

(defun classicist-search-tab--pick-said (type entry)
  "ENTRY of a pick, (AUTHOR . all) or (AUTHOR . WORKS), in words."
  (let ((name (classicist-search-tab--author-name type (car entry))))
    (if (eq (cdr entry) 'all)
        name
      (format "%s: %s" name
              (mapconcat (lambda (w) (classicist-search-tab--work-name
                                      type (car entry) w))
                         (cdr entry) "; ")))))

(defun classicist-search-tab--corpus->pick (corpus)
  "CORPUS, as a search is given it, as a pick; nil for the whole corpus."
  (let ((authors (and (consp corpus) (plist-get corpus :authors))))
    (cond
     ((vectorp authors)
      (mapcar (lambda (n) (cons (classicist-search-tab--num n 4) 'all))
              (append authors nil)))
     ((consp authors)
      (cl-loop for (key value) on authors by #'cddr
               collect (cons (classicist-search-tab--num
                              (string-remove-prefix ":" (format "%s" key)) 4)
                             (if (or (vectorp value) (consp value))
                                 (mapcar (lambda (w) (classicist-search-tab--num w 3))
                                         (append value nil))
                               'all)))))))

(defun classicist-search-tab--pick->corpus (pick type)
  "PICK as the corpus of TYPE a search is given, or nil for the whole corpus."
  (when pick
    (list :type type
          :authors
          (if (seq-every-p (lambda (e) (eq (cdr e) 'all)) pick)
              (vconcat (mapcar #'car pick))
            (cl-loop for (num . works) in pick
                     collect (intern (concat ":" num))
                     collect (if (eq works 'all) 1 (vconcat works)))))))

;;;; Subjects

;; A SUBJECT IS A PICK with a name, that the engine of a corpus gives: it is
;; ticked and unticked whole, and what is searched is still a pick.

(defvar classicist-search-tab-authors-width)

(defvar classicist-search-tab--subject-lists nil
  "The subjects of each corpus that has any, as ((TYPE . ((LABEL . PICK) ...))).")

(defun classicist-search-tab--subjects (type)
  "The subjects of corpus TYPE, as ((LABEL . PICK) ...), asked for once."
  (when-let* ((ask (classicist-search-tab--engine :subjects type)))
    (or (alist-get type classicist-search-tab--subject-lists nil nil #'equal)
        (setf (alist-get type classicist-search-tab--subject-lists nil nil #'equal)
              (ignore-errors (funcall ask))))))

(defun classicist-search-tab--all-works (type num works)
  "WORKS of author NUM in corpus TYPE, `all\\=' being every one by its number."
  (if (eq works 'all)
      (mapcar (lambda (work) (classicist-search-tab--num (cadr work) 3))
              (classicist-search-tab--work-list type num))
    works))

(defun classicist-search-tab--subject-on-p (subject pick)
  "Whether PICK has all of SUBJECT, (LABEL . PICK)."
  (seq-every-p (pcase-lambda (`(,num . ,works))
                 (let ((chosen (cdr (assoc num pick))))
                   (or (eq chosen 'all)
                       (and chosen (null (seq-difference works chosen))))))
               (cdr subject)))

(defun classicist-search-tab--pick-parted (type pick)
  "PICK of corpus TYPE as (LABELS . REST): its whole subjects, and what is left."
  (let* ((on (seq-filter (lambda (subject)
                           (classicist-search-tab--subject-on-p subject pick))
                         (classicist-search-tab--subjects type)))
         (rest (if (null on) pick
                 (cl-loop
                  for (num . works) in pick
                  for had = (mapcan (lambda (subject)
                                      (copy-sequence (cdr (assoc num (cdr subject)))))
                                    on)
                  for left = (if (null had) works
                               (seq-difference
                                (classicist-search-tab--all-works type num works)
                                had))
                  when left collect (cons num left)))))
    (cons (mapcar #'car on) rest)))

(defun classicist-search-tab--toggled-subject (type label pick)
  "PICK with all the works of the subject LABEL of corpus TYPE, or without them."
  (let* ((subject (assoc label (classicist-search-tab--subjects type)))
         (on (classicist-search-tab--subject-on-p subject pick))
         (pick (copy-sequence pick)))
    (pcase-dolist (`(,num . ,works) (cdr subject))
      (let* ((chosen (classicist-search-tab--all-works
                      type num (cdr (assoc num pick))))
             (new (if on (seq-difference chosen works)
                    (seq-union chosen works)))
             (every (classicist-search-tab--all-works type num 'all))
             (entry (and new (cons num (if (seq-difference every new) new 'all)))))
        (setq pick (if (and entry (assoc num pick))
                       (mapcar (lambda (one) (if (equal (car one) num) entry one))
                               pick)
                     (append (assoc-delete-all num pick) (and entry (list entry)))))))
    pick))

(defun classicist-search-tab--draw-subjects (form type pick)
  "The subjects of corpus TYPE in the pane of FORM, those PICK has whole lit."
  (when-let* ((subjects (classicist-search-tab--subjects type)))
    (let ((column 1))
      (widget-insert " ")
      (dolist (subject subjects)
        (let* ((label (car subject))
               (on (classicist-search-tab--subject-on-p subject pick))
               (said (if on (concat label " ×") label))
               (width (+ 4 (string-width said))))
          (when (and (> column 1)
                     (> (+ column width) classicist-search-tab-authors-width))
            (widget-insert "\n ")
            (setq column 1))
          (classicist-search-tab--button
           said
           (lambda (_)
             (classicist-search-tab--pane-put
              form :pick (classicist-search-tab--toggled-subject type label pick)))
           (if on "Untick its works" "Tick all its works")
           (if on 'classicist-search-tab-active nil))
          (widget-insert " ")
          (setq column (+ column width))))
      (widget-insert "\n"))))

;;;; The authors pane

;; ON THE RIGHT OF THE TAB, in two views.  CHOOSE AUTHORS lists the authors
;; of the corpus, narrowed by name and, in the TLG, by the TLG's own
;; categories -- date, genre, place, epithet -- each with its works as a tree
;; to tick; a tick is the form's choice at once.  IN THE RESULTS lists
;; the authors and works the search found, with their counts, and unticking
;; one hides its passages at once, as unticking a form does; `+ Add authors'
;; goes back to choosing, and the search runs again with the authors added.

(defvar-keymap classicist-search-authors-mode-map
  :doc "The authors pane: the widgets' keys."
  :parent widget-keymap)

(define-derived-mode classicist-search-authors-mode nil "Search authors"
  "The authors of a search tab: to choose them, and as found in the results.

LINES WRAP, the pane being narrow and the names long -- `Aristoteles Phil.
et Corpus Aristotelicum' -- and a name that goes on does so under itself,
by a wrap prefix, so that the ticks stay in a column."
  (setq-local truncate-lines nil)
  (setq-local word-wrap t)
  (setq-local mode-line-format nil)
  (setq-local transient-display-buffer-action
              classicist-search-tab--transient-action)
  (add-hook 'post-command-hook #'classicist-search-tab--click-to-text nil t)
  (classicist-search-tab-nav-mode 1))

(defcustom classicist-search-tab-authors-width 44
  "How many columns wide the authors pane on the right of a search tab is."
  :type 'integer
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-panel-side 'left
  "Where the forms panel stands in a search tab: left, right, or nowhere."
  :type '(choice (const :tag "On the left" left) (const :tag "On the right" right)
                 (const :tag "Not shown" nil))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-panel-width 26
  "How many columns wide the forms panel of a search tab is."
  :type 'integer
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-authors-side 'right
  "Where the authors pane stands in a search tab: right, left, or nowhere.
Hidden, it opens on the right when called for (`C-c C-a\\=')."
  :type '(choice (const :tag "On the right" right) (const :tag "On the left" left)
                 (const :tag "Not shown until called for" nil))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-results-position 'below
  "Where a search tab\\='s results stand from its form: below, above, or beside."
  :type '(choice (const :tag "Below the form" below)
                 (const :tag "Above the form" above)
                 (const :tag "Beside the form, on its right" beside))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-results-share 0.55
  "How much of the middle of a search tab the results take, from 0.1 to 0.9."
  :type 'number
  :group 'classicist-search-tab)

(defun classicist-search-tab--results-direction ()
  "The direction, from the form\\='s window, in which the results stand."
  (pcase classicist-search-tab-results-position
    ('above 'above) ('beside 'right) (_ 'below)))

(defconst classicist-search-tab--author-limit 150
  "How many authors the pane lists at once; a name narrows the rest.")

(defun classicist-search-tab--authors-buffer (form)
  "FORM\\='s authors pane, made if it has none."
  (let ((buffer (plist-get (buffer-local-value 'classicist-search-tab--state form)
                           :authors-pane)))
    (unless (buffer-live-p buffer)
      (setq buffer (generate-new-buffer "*Search authors*"))
      (with-current-buffer buffer
        (classicist-search-authors-mode)
        (setq classicist-search-tab--form form))
      (with-current-buffer form
        (classicist-search-tab--put :authors-pane buffer)))
    buffer))

(defun classicist-search-tab--show-authors-pane (form)
  "Show FORM\\='s authors pane on the right of the tab, and return its window."
  (let ((buffer (classicist-search-tab--authors-buffer form)))
    (or (get-buffer-window buffer)
        (let ((window (split-window (frame-root-window)
                                    (- classicist-search-tab-authors-width)
                                    (or classicist-search-tab-authors-side 'right))))
          (set-window-buffer window buffer)
          (set-window-dedicated-p window 'classicist-search-tab)
          window))))

(defun classicist-search-tab-authors ()
  "Choose this tab\\='s authors and works, in the pane on the right."
  (interactive)
  (let ((form (or (classicist-search-tab--visible-form) (current-buffer))))
    (with-current-buffer form
      (classicist-search-tab--sync)
      (classicist-search-tab--put
       :pick (classicist-search-tab--corpus->pick
              (classicist-search-tab--get :authors)))
      (classicist-search-tab--put :pane-view 'choose))
    (select-window (classicist-search-tab--show-authors-pane form))
    (classicist-search-tab--render-authors form)))

(defun classicist-search-tab--pane-put (form key value)
  "Set KEY of FORM\\='s state to VALUE, and draw its authors pane again."
  (with-current-buffer form
    (classicist-search-tab--put key value)
    ;; ONLY TYPING KEEPS POINT IN THE NAME: a tick or a view goes on from
    ;; where it was pressed.
    (classicist-search-tab--put :name-focus nil)
    ;; A TICK IS THE SEARCH'S CHOICE AT ONCE, and the form's chips show it:
    ;; there is nothing in the pane to confirm, a button at the foot of a
    ;; long list being one a reader does not see, and ticks that look done
    ;; and are not.
    (when (eq key :pick)
      (classicist-search-tab--put
       :authors (classicist-search-tab--pick->corpus
                 value (classicist-search-tab--get :corpus)))
      (classicist-search-tab--sync)
      (classicist-search-tab--render)))
  (classicist-search-tab--render-authors form))

(defun classicist-search-tab--render-authors (form)
  "Draw FORM\\='s authors pane, in the view it is in."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (buffer (classicist-search-tab--authors-buffer form))
         (view (or (plist-get state :pane-view) 'choose)))
    (with-current-buffer buffer
      (let ((inhibit-read-only t)
            (line (line-number-at-pos))
            (name-field nil))
        (classicist-search-authors-mode)
        (erase-buffer)
        (remove-overlays)
        (setq classicist-search-tab--form form)
        (setq-local header-line-format
                    (propertize (if (eq view 'found)
                                    " Authors found in the results"
                                  " Authors · type a name or number")
                                'face 'shadow))
        (widget-insert "\n ")
        (dolist (one '((choose . "Choose") (found . "In results")))
          (if (eq (car one) view)
              (classicist-search-tab--chip (cdr one) 'classicist-search-tab-active)
            (let ((target (car one)))
              (classicist-search-tab--button
               (cdr one) (lambda (_) (classicist-search-tab--pane-put
                                      form :pane-view target)))))
          (widget-insert " "))
        (classicist-search-tab--button
         "×" (lambda (_) (let ((window (get-buffer-window buffer)))
                           (when (window-live-p window) (delete-window window))))
         "Close the pane" 'shadow)
        (widget-insert "\n\n")
        (if (eq view 'found)
            (classicist-search-tab--draw-found form state)
          (setq name-field (classicist-search-tab--draw-choose form state)))
        (widget-setup)
        (if (and name-field (plist-get state :name-focus))
            (goto-char (min (+ (widget-field-start name-field)
                               (length (or (plist-get state :name-filter) "")))
                            (widget-field-end name-field)))
          (goto-char (point-min))
          (forward-line (1- line)))))))

(defun classicist-search-tab--draw-choose (form state)
  "The choosing view of FORM\\='s authors pane, from STATE; return the name field."
  (let* ((type (plist-get state :corpus))
         (pick (plist-get state :pick))
         ;; WITHOUT THE SPACES AROUND IT, however they got there.
         (filter (downcase (string-trim (or (plist-get state :name-filter) ""))))
         (allowed (plist-get state :allowed))
         (filters (plist-get state :filters))
         (open (plist-get state :open))
         (field nil))
    (progn
      ;; THE NAME, narrowing the list as one types.
      (widget-insert " ")
      (setq field
            (widget-create
             'editable-field
             :size (max 12 (- classicist-search-tab-authors-width 6))
             :format "%v"
             :notify (lambda (widget &rest _)
                       (classicist-search-tab--name-changed
                        form (widget-value widget)))
             (or (plist-get state :name-filter) "")))
      (widget-insert "\n")
      ;; THE PANE'S ACTIONS AT THE TOP, where they are seen; and no button to
      ;; confirm, a tick being the form's choice at once.
      (widget-insert " ")
      (classicist-search-tab--button
       "Clear" (lambda (_) (classicist-search-tab--pane-put form :pick nil))
       "Untick every author")
      ;; DIOGENES' SAVED CORPORA, which Diorisis has none of.
      (unless (or (equal type "diorisis") (classicist-search-tab--engine :run type))
        (widget-insert " ")
        (classicist-search-tab--button
         "Load" (lambda (_) (classicist-search-tab--load-corpus form))
         "Tick a corpus saved earlier, here or in Diogenes")
        (widget-insert " ")
        (classicist-search-tab--button
         "Save" (lambda (_) (classicist-search-tab--save-corpus form))
         "Save what is ticked as a corpus, with Diogenes\\='s saved corpora"))
      (widget-insert
       (propertize "\n Ticks apply at once.\n" 'face 'shadow))
      ;; THE TLG'S CATEGORIES, each a chip; a chosen one shows with a cross.
      (when (equal type "tlg")
        (widget-insert " ")
        (cl-loop
         for category in '((:date . "date") (:genre . "genre")
                           (:location . "place") (:epithet . "epithet"))
         for n from 0
         do
         ;; TWO TO A LINE, the pane being narrow.
         (when (= n 2) (widget-insert "\n "))
          (let ((key (car category))
                (value (plist-get filters (car category))))
            (classicist-search-tab--button
             (if value
                 (format "%s: %s ×" (cdr category)
                         (mapconcat #'identity (append value nil)
                                    (if (eq key :date) " to " "; ")))
               (concat (cdr category) " ▾"))
             (lambda (_) (classicist-search-tab--choose-category form key value))
             (if value "Take this off" (format "Authors by %s" (cdr category)))
             (if value 'classicist-search-tab-active nil))
            (widget-insert " ")))
        (widget-insert "\n"))
      ;; WHAT AN ENGINE PARTS ITS CORPUS INTO.
      (classicist-search-tab--draw-subjects form type pick)
      ;; DIORISIS' OWN CATEGORIES, from its catalogue.
      (when (equal type "diorisis")
        (widget-insert " ")
        (dolist (category '((:genre . "genre") (:subgenre . "subgenre")))
          (let ((key (car category))
                (value (plist-get filters (car category))))
            (classicist-search-tab--button
             (if value
                 (format "%s: %s ×" (cdr category)
                         (mapconcat #'identity (append value nil) "; "))
               (concat (cdr category) " ▾"))
             (lambda (_) (classicist-search-tab--choose-category form key value))
             (if value "Take this off" (format "Authors by %s" (cdr category)))
             (if value 'classicist-search-tab-active nil))
            (widget-insert " ")))
        (widget-insert "\n"))
      (widget-insert "\n")
      ;; THE CHOSEN, then the rest that the name and categories leave.
      (let* ((all (classicist-search-tab--author-list type))
             (chosen (mapcar #'car pick))
             (matching (seq-filter
                        (lambda (e)
                          (let ((num (classicist-search-tab--num (cadr e) 4)))
                            (and (or (null allowed) (member num allowed))
                                 (or (string-empty-p filter)
                                     (string-search filter (downcase (car e)))
                                     (string-search filter num)))))
                        all))
             (first (append (seq-filter (lambda (e) (member (classicist-search-tab--num
                                                             (cadr e) 4)
                                                            chosen))
                                        all)
                            (seq-remove (lambda (e) (member (classicist-search-tab--num
                                                             (cadr e) 4)
                                                            chosen))
                                        matching)))
             (shown (seq-take first classicist-search-tab--author-limit)))
        (dolist (entry shown)
          (classicist-search-tab--draw-author-line form state entry open))
        (when (> (length first) (length shown))
          (widget-insert (propertize
                          (format "\n %d more: a name narrows them\n"
                                  (- (length first) (length shown)))
                          'face 'shadow))))
      (widget-insert "\n"))
    field))

(defun classicist-search-tab--draw-author-line (form state entry open)
  "One author of the choosing view, ENTRY being (NAME NUM), and its works if OPEN."
  (let* ((type (plist-get state :corpus))
         (num (classicist-search-tab--num (cadr entry) 4))
         (pick (plist-get state :pick))
         (chosen (cdr (assoc num pick)))
         (expanded (member num open)))
    (widget-insert " ")
    (classicist-search-tab--tick
     (if expanded "▾" "▸")
     (lambda () (classicist-search-tab--pane-put
                 form :open (if expanded (delete num (copy-sequence open))
                              (cons num open)))))
    (classicist-search-tab--tick
     (cond ((eq chosen 'all) "☑") (chosen "◩") (t "☐"))
     (lambda () (classicist-search-tab--toggle-author form num)))
    ;; THE NUMBER ONLY WHERE THE NAME LACKS IT: Diogenes' names carry it
    ;; already, `Vitae Aristotelis (2695)'.
    (widget-insert (propertize (if (string-search num (car entry))
                                   (car entry)
                                 (format "%s (%s)" (car entry) num))
                               'wrap-prefix "      ")
                   "\n")
    (when expanded
      (dolist (work (classicist-search-tab--work-list type num))
        (let ((wnum (classicist-search-tab--num (cadr work) 3)))
          (widget-insert "      ")
          (classicist-search-tab--tick
           (if (or (eq chosen 'all) (member wnum chosen)) "☑" "☐")
           (lambda () (classicist-search-tab--toggle-work form num wnum)))
          (widget-insert (propertize (car work) 'wrap-prefix "        ")
                         "\n"))))))

(defun classicist-search-tab--tick (label action)
  "LABEL as a plain button that calls ACTION, for the ticks of a list."
  (let ((widget-push-button-prefix "")
        (widget-push-button-suffix ""))
    (widget-create 'push-button
                   :notify (lambda (&rest _) (funcall action))
                   :button-face 'default
                   :mouse-face 'highlight
                   (concat label " "))))

(defun classicist-search-tab--toggle-author (form num)
  "Tick author NUM in FORM\\='s pick, or take it off if ticked."
  (let* ((pick (copy-sequence (plist-get (buffer-local-value
                                          'classicist-search-tab--state form)
                                         :pick))))
    (classicist-search-tab--pane-put
     form :pick (if (assoc num pick) (assoc-delete-all num pick)
                  (append pick (list (cons num 'all)))))))

(defun classicist-search-tab--toggle-work (form num work)
  "Tick WORK of author NUM in FORM\\='s pick, or take it off.
An author ticked whole, a work unticked, keeps every other work."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (pick (copy-sequence (plist-get state :pick)))
         (chosen (cdr (assoc num pick)))
         (all-works (mapcar (lambda (w) (classicist-search-tab--num (cadr w) 3))
                            (classicist-search-tab--work-list
                             (plist-get state :corpus) num)))
         (works (cond ((eq chosen 'all) (delete work (copy-sequence all-works)))
                      ((member work chosen) (delete work (copy-sequence chosen)))
                      (t (append chosen (list work)))))
         (works (if (and all-works (seq-every-p (lambda (w) (member w works))
                                                all-works))
                    'all works)))
    (setq pick (assoc-delete-all num pick))
    (classicist-search-tab--pane-put
     form :pick (if works (append pick (list (cons num works))) pick))))

(defvar-local classicist-search-tab--name-timer nil
  "The timer that narrows the authors pane after a pause in typing.")

(defun classicist-search-tab--name-changed (form text)
  "Narrow FORM\\='s authors pane by TEXT, once typing pauses."
  (with-current-buffer form
    (classicist-search-tab--put :name-filter text)
    (classicist-search-tab--put :name-focus t))
  (let ((buffer (classicist-search-tab--authors-buffer form)))
    (with-current-buffer buffer
      (when (timerp classicist-search-tab--name-timer)
        (cancel-timer classicist-search-tab--name-timer))
      (setq classicist-search-tab--name-timer
            (run-with-idle-timer 0.4 nil
                                 (lambda ()
                                   (when (buffer-live-p form)
                                     (classicist-search-tab--render-authors
                                      form))))))))

(defun classicist-search-tab--choose-category (form key value)
  "Choose authors of FORM\\='s pane by the TLG category KEY; with VALUE, take it off.

BY THE BASE\\='S OWN `diogenes--define-user-corpus\\=', which asks Diogenes\\='
select_authors for the authors that meet every category chosen."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (diorisis (equal (plist-get state :corpus) "diorisis"))
         (filters (copy-sequence (plist-get state :filters)))
         (categories (unless diorisis
                       (or classicist-search-tab--categories
                           (setq classicist-search-tab--categories
                                 (ignore-errors (diogenes--get-tlg-categories))))))
         (labels (if diorisis
                     (ignore-errors (diorisis--column (substring (symbol-name key) 1)))
                   (append (plist-get categories key) nil))))
    (if value
        (setq filters (cl-loop for (k v) on filters by #'cddr
                               unless (eq k key) append (list k v)))
      (let ((chosen
             (if (eq key :date)
                 (let* ((from (completing-read "From: " labels nil t))
                        (to (completing-read "To: " labels nil t)))
                   (vector from to 0 0))
               (let ((crm-separator "[ \t]*;[ \t]*"))
                 (vconcat (completing-read-multiple
                           (format "%s (separate with ;): "
                                   (capitalize (substring (symbol-name key) 1)))
                           labels nil t))))))
        (when (> (length chosen) 0)
          (setq filters (plist-put filters key chosen)))))
    (with-current-buffer form
      (classicist-search-tab--put :filters filters)
      (classicist-search-tab--put
       :allowed (when filters
                  (if diorisis
                      (classicist-search-tab--diorisis-allowed filters)
                    (mapcar #'car
                            (classicist-search-tab--corpus->pick
                             (ignore-errors
                               (apply #'diogenes--define-user-corpus "tlg"
                                      (append filters
                                              (when (> (length filters) 2)
                                                (list :criteria "all")))))))))))
    (classicist-search-tab--render-authors form)))

(defvar diogenes--user-corpora)
(declare-function diogenes--load-user-corpora "diogenes-corpora" ())
(declare-function diogenes--save-user-corpora "diogenes-corpora" ())
(declare-function diogenes--select-user-corpus "diogenes-corpora" (&optional type))
(declare-function diogenes--define-user-corpus "diogenes-corpora"
                  (type &rest author-plist))
(declare-function diogenes--get-tlg-categories "diogenes-perl-interface" ())
(declare-function diogenes--get-author-list "diogenes-perl-interface"
                  (options &optional author-regex))
(declare-function diogenes--get-works-list "diogenes-perl-interface"
                  (options author))

(defun classicist-search-tab--load-corpus (form)
  "Tick in FORM\\='s pane a corpus saved with Diogenes."
  (let* ((type (plist-get (buffer-local-value 'classicist-search-tab--state form)
                          :corpus))
         (corpus (diogenes--select-user-corpus type)))
    (when (consp corpus)
      (classicist-search-tab--pane-put
       form :pick (classicist-search-tab--corpus->pick corpus)))))

(defun classicist-search-tab--save-corpus (form)
  "Keep FORM\\='s ticked authors and works with Diogenes\\='s saved corpora."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (type (plist-get state :corpus))
         (corpus (classicist-search-tab--pick->corpus (plist-get state :pick)
                                                      type)))
    (unless corpus (user-error "Nothing ticked to save"))
    (let ((name (read-string "Save this corpus as: ")))
      (diogenes--load-user-corpora)
      (setq diogenes--user-corpora
            (vconcat diogenes--user-corpora
                     (vector (list :name name :type type
                                   :authors (plist-get corpus :authors)))))
      (diogenes--save-user-corpora)
      (message "Saved as %s" name))))

(defun classicist-search-tab--draw-found (form state)
  "The view of FORM\\='s authors pane that lists what the results hold, from STATE."
  (let* ((found (plist-get state :found))
         (hide (plist-get state :hide-works))
         (by-author nil))
    (if (null found)
        (widget-insert (propertize " The authors and works the results\n hold appear here, with their counts.\n"
                                   'face 'shadow))
      (dolist (entry (reverse found))
        (pcase-let ((`(,key ,author ,work ,count) entry))
          (push (list key work count)
                (alist-get author by-author nil nil #'equal))))
      (let ((top (max 1 (apply #'max (mapcar (lambda (e) (nth 3 e)) found)))))
        (dolist (group (nreverse by-author))
          (let* ((author (car group))
                 (works (reverse (cdr group)))
                 (keys (mapcar #'car works))
                 (all-hidden (seq-every-p (lambda (k) (member k hide)) keys)))
            (widget-insert " ")
            (classicist-search-tab--tick
             (if all-hidden "☐" "☑")
             (lambda () (classicist-search-tab--hide-works form keys
                                                           (not all-hidden))))
            (widget-insert (propertize (format "%s\n" author)
                                       'face 'classicist-search-tab-heading))
            (dolist (work works)
              (pcase-let ((`(,key ,title ,count) work))
                (widget-insert "    ")
                (classicist-search-tab--tick
                 (if (member key hide) "☐" "☑")
                 (lambda () (classicist-search-tab--hide-works
                             form (list key) (not (member key hide)))))
                (widget-insert
                 (format "%s%5d %s\n"
                         (truncate-string-to-width title 16 nil ?\s)
                         count
                         (propertize (make-string (max 1 (round (* 6.0 count) top))
                                                  ?▇)
                                     'face 'classicist-search-tab-bar))))))))
      (widget-insert (propertize "\n Untick to hide; tick to show again.\n"
                                 'face 'shadow)))
    (widget-insert "\n ")
    (classicist-search-tab--button
     "+ Add authors" (lambda (_)
                       (with-current-buffer form
                         (classicist-search-tab--put
                          :pick (classicist-search-tab--corpus->pick
                                 (classicist-search-tab--get :authors))))
                       (classicist-search-tab--pane-put form :pane-view 'choose))
     "Tick more authors; then Search in the form")
    (widget-insert "\n")
    nil))

(defun classicist-search-tab--hide-works (form keys hide)
  "In FORM, hide the passages of the works KEYS if HIDE, or show them again."
  (with-current-buffer form
    (let ((hidden (classicist-search-tab--get :hide-works)))
      (classicist-search-tab--put
       :hide-works (if hide (seq-uniq (append keys hidden))
                     (seq-remove (lambda (k) (member k keys)) hidden))))
    (let ((results (classicist-search-tab--get :results)))
      (classicist-search-tab--filter form results)
      (classicist-search-tab--results-header form results)
      (classicist-search-tab--refresh-panel form)))
  (classicist-search-tab--render-authors form))

(defun classicist-search-tab--entry-work (start)
  "The author and work of the passage whose header begins at START, as a key.
From the header\\='s first line, `Plato Phil. (c. 5-4 B.C.), Sophista (0059:
007)\\=' on an author\\='s first passage and `Plato Phil., Sophista\\=' on the
others.  Returns (KEY AUTHOR WORK), or nil."
  (if-let* ((said (get-text-property start 'classicist-search-tab-work)))
      said
   (save-excursion
    (goto-char start)
    (skip-chars-forward " \t\n")
    (let ((line (buffer-substring-no-properties (point) (line-end-position))))
      (when (string-match
             "\\`\\(.*?\\)\\(?: ([^()]*)\\)?, \\(.*?\\)\\(?: ([0-9]+: [0-9]+)\\)?\\'"
             line)
        (let ((author (match-string 1 line))
              (work (match-string 2 line)))
          (list (concat author "\0" work) author work)))))))

(defun classicist-search-tab--draw-actions ()
  "Search, clear, save, load, and a new tab.
SEARCH STANDS OUT, being the one action here that runs anything."
  (widget-insert (make-string 1 ?\s))
  (classicist-search-tab--button
   "Search" (lambda (_) (classicist-search-tab-run)) "C-c C-c"
   'classicist-search-tab-primary)
  (widget-insert " ")
  (if (classicist-search-tab--get :stopped)
      (classicist-search-tab--button
       "Resume" (lambda (_) (classicist-search-tab-resume))
       "Go on from the author the search stopped in, keeping what it found (C-c C-g)")
    (classicist-search-tab--button
     "Stop" (lambda (_) (classicist-search-tab-stop))
     "Stop the search, keeping what it has found (C-c C-g)"))
  (widget-insert "  ")
  (classicist-search-tab--button
   "Clear" (lambda (_) (classicist-search-tab-clear)) "Empty the form (C-c C-k)")
  (widget-insert " ")
  (classicist-search-tab--button
   "Discard results" (lambda (_) (classicist-search-tab-discard))
   "Stop the search and empty the results; the form stays (C-c C-u)")
  (widget-insert " ")
  (classicist-search-tab--button
   "Save" (lambda (_) (call-interactively #'classicist-search-tab-save))
   "C-c C-s")
  (widget-insert " ")
  (classicist-search-tab--button
   "Load" (lambda (_) (classicist-search-tab-load)) "C-c C-l")
  (widget-insert " ")
  (classicist-search-tab--button
   "History" (lambda (_) (classicist-search-tab-history))
   "The searches this tab has run (C-c C-h; M-p and M-n step through them)")
  (widget-insert " ")
  (classicist-search-tab--button
   "Search in new tab" (lambda (_) (classicist-search-tab-run-new)) "C-c C-t")
  (widget-insert "    ")
  (classicist-search-tab--button
   "New tab" (lambda (_) (classicist-search-tab-new)) "C-c C-n")
  (classicist-search-tab--draw-view-line))

;;;; The results' order, from the form

;; THE CONCORDANCE IS THE RESULTS REORDERED, and its order and grouping are
;; chosen here, above the results, where one looks for them: `as found' is the
;; results as Diogenes sent them, and an order or a grouping shows the
;; concordance in their window, in it, following the search as it runs.

(defconst classicist-search-tab--group-labels
  '((nil . "none") (form . "by form") (analysis . "by analysis") (author . "by author")
    (work . "by work") (date . "by date") (genre . "by genre"))
  "The concordance\\='s groupings, as the form\\='s line of the results says them.")

(defun classicist-search-tab--view (form)
  "What FORM\\='s results window shows: as (CONCORDANCE SHOWN ORDER GROUP WHOLE)."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (concordance (plist-get state :concordance))
         (live (buffer-live-p concordance)))
    (list concordance
          (and live (get-buffer-window concordance t) t)
          (if live (buffer-local-value 'classicist-search-concordance--order concordance) 'corpus)
          (and live (buffer-local-value 'classicist-search-concordance--group concordance))
          (and live (buffer-local-value 'classicist-search-concordance--whole concordance)))))

(defun classicist-search-tab--set-view (form setup)
  "Show FORM\\='s results as its concordance, SETUP called in it first, and
redraw the form\\='s line of the results.  The concordance opened from the
results where it is not on show, and only then: opened again, it would look
for the results\\=' window, which shows it."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (results (plist-get state :results)))
    (unless (and (buffer-live-p results) (classicist-search-tab--results-p results))
      (user-error "No results to order yet"))
    (unless (nth 1 (classicist-search-tab--view form))
      (with-current-buffer results (classicist-search-concordance--show)))
    (let ((concordance (plist-get (buffer-local-value 'classicist-search-tab--state form)
                                  :concordance)))
      (with-current-buffer concordance
        (funcall setup)
        (classicist-search-concordance--render concordance)))
    (with-current-buffer form
      (classicist-search-tab--sync)
      (classicist-search-tab--render))))

(defun classicist-search-tab-results-as-found ()
  "Show this tab\\='s results as Diogenes sent them, not reordered."
  (interactive)
  (let* ((form (classicist-search-tab--this-form))
         (state (buffer-local-value 'classicist-search-tab--state form))
         (results (plist-get state :results))
         (concordance (plist-get state :concordance))
         (window (and (buffer-live-p concordance) (get-buffer-window concordance t))))
    (when (and (window-live-p window) (buffer-live-p results))
      (set-window-buffer window results))
    (with-current-buffer form
      (classicist-search-tab--sync)
      (classicist-search-tab--render))))

(defun classicist-search-tab-results-order ()
  "Order this tab\\='s results: by author, work, form, or the word before or after."
  (interactive)
  (let* ((form (classicist-search-tab--this-form))
         (choice (completing-read "Order the results: "
                                  (mapcar #'cdr classicist-search-concordance--orders) nil t)))
    (classicist-search-tab--set-view
     form (lambda ()
            (setq classicist-search-concordance--order
                  (car (rassoc choice classicist-search-concordance--orders)))))))

(defun classicist-search-tab-results-group ()
  "Group this tab\\='s results by form, author or work, or not at all."
  (interactive)
  (let* ((form (classicist-search-tab--this-form))
         (choice (completing-read "Group the results: "
                                  (mapcar #'cdr classicist-search-tab--group-labels) nil t)))
    (classicist-search-tab--set-view
     form (lambda ()
            (setq classicist-search-concordance--group
                  (car (rassoc choice classicist-search-tab--group-labels)))))))

(defun classicist-search-tab-results-whole ()
  "Show this tab\\='s reordered results as whole passages, or a line to a hit."
  (interactive)
  (let ((form (classicist-search-tab--this-form)))
    (classicist-search-tab--set-view
     form (lambda ()
            (setq classicist-search-concordance--whole
                  (not classicist-search-concordance--whole))))))

(defun classicist-search-tab--draw-view-line ()
  "The form\\='s line of the results: as found, their order, their grouping."
  (pcase-let ((`(,_ ,shown ,order ,group ,whole)
               (classicist-search-tab--view (current-buffer))))
    (widget-insert "\n\n" (propertize "Results  " 'face 'shadow))
    (classicist-search-tab--button
     "as found" (lambda (_) (classicist-search-tab-results-as-found))
     "The results as Diogenes sent them"
     (unless shown 'classicist-search-tab-active))
    (widget-insert "  ")
    (classicist-search-tab--button
     (format "Order: %s ▾" (if shown
                               (alist-get order classicist-search-concordance--orders)
                             "as found"))
     (lambda (_) (classicist-search-tab-results-order))
     "Order the results, during the search or after it"
     (when (and shown (not (eq order 'corpus))) 'classicist-search-tab-active))
    (widget-insert "  ")
    (classicist-search-tab--button
     (format "Group: %s ▾" (alist-get (and shown group) classicist-search-tab--group-labels))
     (lambda (_) (classicist-search-tab-results-group))
     "Group the results by form, author or work"
     (when (and shown group) 'classicist-search-tab-active))
    (widget-insert "  ")
    (classicist-search-tab--button
     (if (and shown whole) "whole passages" "a line per hit")
     (lambda (_) (classicist-search-tab-results-whole))
     "Whole passages, or a line for each occurrence"
     (when shown 'classicist-search-tab-active))))

;;;; A click in a field

;; A FIELD IS WIDER THAN ITS TEXT, padded with spaces to its size, and a click
;; lands where it falls: in the padding, typing then put spaces before the
;; word -- `     aristo' -- and a filter looked for them.  So a click in a
;; field's empty part puts point at the end of its text, or at its start where
;; it is empty.  Only a click: a space typed between the words of a phrase is
;; where the reader typed it.

(defun classicist-search-tab--field-text-end (field)
  "Where FIELD\\='s text ends: before its padding, or at its start if empty."
  (let ((start (widget-field-start field))
        (end (widget-field-end field)))
    (save-excursion
      (goto-char end)
      (skip-chars-backward " " start)
      (point))))

(defun classicist-search-tab--click-to-text ()
  "After a click in a field\\='s padding, put point at the end of its text.
For `post-command-hook\\=', in the form and the authors pane."
  (when (mouse-event-p last-command-event)
    (let ((field (widget-field-at (point))))
      (when field
        (let ((text-end (classicist-search-tab--field-text-end field)))
          (when (> (point) text-end)
            (goto-char text-end)))))))

;;;; Placeholders

;; AN EMPTY FIELD SAYS WHAT IT IS FOR, faintly, until something is typed in
;; it.  Widgets have no placeholder of their own, so an overlay displays the
;; text over the field's padding while the field is empty, and is taken off
;; as soon as it is not.

(defun classicist-search-tab--update-placeholders ()
  "Show the placeholder of each empty field, and take it off the others."
  (dolist (pair (classicist-search-tab--get :placeholders))
    (let* ((field (car pair))
           (text (cdr pair))
           (overlay (widget-get field :classicist-placeholder))
           (value (ignore-errors (widget-value field)))
           (empty (and (stringp value) (string-empty-p (string-trim value)))))
      (cond
       ((and empty text (not (overlayp overlay)))
        (let ((start (widget-field-start field))
              (end (widget-field-end field)))
          (when (and start end (< start end))
            (let ((made (make-overlay start end)))
              (overlay-put made 'display
                           (propertize (truncate-string-to-width
                                        text (- end start) nil ?\s)
                                       'face 'shadow))
              (widget-put field :classicist-placeholder made)))))
       ((and (not empty) (overlayp overlay))
        (delete-overlay overlay)
        (widget-put field :classicist-placeholder nil))))))

(defun classicist-search-tab--placeholders-after-change (&rest _)
  "Keep the placeholders right as the fields are typed in."
  (ignore-errors (classicist-search-tab--update-placeholders)))

;;;; Completing a lemma

;; THE WORD LIST'S OWN CANDIDATES, as `diogenes-read-lemma' offers them:
;; each carries its Greek and its bare letters, hidden, so that a lemma is
;; found by Greek or beta code, with or without its diacritics, under any
;; completion style -- `diogenes-complete.el' says why.  Offered at point,
;; so that a popup that completes as one types shows them in the field.

(defvar diogenes-complete--pairs)
(declare-function diogenes-complete--built "diogenes-complete" (lang))
(declare-function diogenes-complete--affix "diogenes-complete" (candidates))
(declare-function diogenes-complete--candidate-beta "diogenes-complete"
                  (candidate))

(defcustom classicist-search-tab-auto-complete t
  "Whether a lemma\\='s field offers its completions as one types.

WHATEVER COMPLETES IN THE READER\\='S EMACS: with Corfu, as in Doom, its popup
switched on in the form; with Company, its own; with neither, Emacs\\='s list,
called after a pause in typing.  Only a lemma\\='s field offers anything, so
nothing opens in a word\\='s.  The `…\\=' button beside the field still opens the
completions at once."
  :type 'boolean
  :group 'classicist-search-tab)

(defvar corfu-auto)
(defvar corfu-auto-prefix)
(defvar corfu-auto-delay)
(defvar corfu-preview-current)
(defvar corfu--mouse-ignore-map)
(defvar corfu--scroll)
(declare-function corfu--goto "corfu" (index))
(declare-function corfu-insert "corfu" ())

(defun classicist-search-tab--completing-form ()
  "The window of the search form a completion is in progress in, or nil.
From where the completion began, which Corfu records; not from the selected
window, which a click in the popup makes the popup\\='s own."
  (let* ((data (bound-and-true-p completion-in-region--data))
         (start (car-safe data))
         (buffer (cond ((markerp start) (marker-buffer start))
                       (start (current-buffer)))))
    (and (buffer-live-p buffer)
         (with-current-buffer buffer
           (derived-mode-p 'classicist-search-form-mode))
         (get-buffer-window buffer t))))

(defun classicist-search-tab--corfu-click (event)
  "Choose the candidate clicked in Corfu\\='s popup, completing in a search form.

CORFU IGNORES THE MOUSE in its popup, binding every click to nothing; a
reader who clicks an option expects it chosen.  For a completion in a search
form the clicked row is chosen, in the form\\='s window; anywhere else the click
is ignored, as Corfu has it.

THE ROW FROM THE CLICK\\='S PLACE ON THE SCREEN, a click in the popup\\='s margin
having no place in its text; and THE FORM FROM WHERE THE COMPLETION BEGAN,
the click having made the popup\\='s window the selected one."
  (interactive "e")
  (let ((form-window (classicist-search-tab--completing-form))
        (row (cdr (posn-col-row (event-start event)))))
    (when (and form-window row
               (boundp 'corfu--scroll) (fboundp 'corfu--goto))
      (select-frame-set-input-focus (window-frame form-window))
      (with-selected-window form-window
        (corfu--goto (+ corfu--scroll row))
        (corfu-insert)))))

(with-eval-after-load 'corfu
  (when (boundp 'corfu--mouse-ignore-map)
    (keymap-set corfu--mouse-ignore-map "<mouse-1>"
                #'classicist-search-tab--corfu-click)))
(defvar company-idle-delay)
(defvar company-minimum-prefix-length)
(defvar company-backends)
(declare-function corfu-mode "corfu" (&optional arg))
(declare-function company-mode "company" (&optional arg))

(defcustom classicist-search-tab-completion-ui 'inline
  "How a lemma\\='s completions are shown in a search form.

  `inline\\=' -- the form\\='s own chooser under the field: the Greek under what
             was typed and the beta code after it, moved through by keys
             (`<down>\\=', `<up>\\=', `RET\\=', `Esc\\=') and chosen by a click.  The
             same in every Emacs, whatever completes elsewhere.
  `popup\\=' -- the popup at the field that Corfu or Company draws, where one is
             installed.
  `list\\='  -- Emacs\\='s own list of completions, in a window below: always
             clickable, and gone through by keys as well, in Emacs 29 and
             later: `M-<down>\\=' and `M-<up>\\=' to move, `M-RET\\=' to choose."
  :type '(choice (const :tag "The form's own chooser, under the field" inline)
                 (const :tag "A popup at the field" popup)
                 (const :tag "Emacs's own list, below" list))
  :group 'classicist-search-tab)

(defun classicist-search-tab--setup-auto-complete ()
  "Offer a lemma\\='s completions as one types, in this form."
  (when (eq classicist-search-tab-completion-ui 'list)
    ;; EMACS'S OWN LIST, whatever completes elsewhere: the default function,
    ;; which shows the list in a window, and not Corfu or a minibuffer.
    (setq-local completion-in-region-function #'completion--in-region)
    (setq-local completion-auto-help t))
  (when (eq classicist-search-tab-completion-ui 'inline)
    ;; THE FORM'S OWN, and nothing else offering at the same time.  A global
    ;; Corfu or Company turns itself on in each new buffer after its mode has
    ;; run, so turning it off here would not last; given no completion
    ;; function, it has nothing to show.
    (setq-local completion-at-point-functions nil)
    (add-hook 'post-command-hook #'classicist-search-tab--chooser-follow nil t)
    (when classicist-search-tab-auto-complete
      (add-hook 'after-change-functions #'classicist-search-tab--chooser-soon nil t)))
  (when (and classicist-search-tab-auto-complete
             (not (eq classicist-search-tab-completion-ui 'inline)))
    (cond ((and (fboundp 'corfu-mode) (eq classicist-search-tab-completion-ui 'popup))
           (setq-local corfu-auto t
                       corfu-auto-prefix 1
                       corfu-auto-delay 0.25
                       ;; NO PREVIEW IN THE FIELD: a candidate carries its
                       ;; Greek and its bare letters as hidden text, and the
                       ;; preview showed them -- `i(/sthmi ἵστημι isthmi'.
                       corfu-preview-current nil)
           (corfu-mode 1))
          ((and (fboundp 'company-mode) (eq classicist-search-tab-completion-ui 'popup))
           (setq-local company-idle-delay 0.25
                       company-minimum-prefix-length 1
                       company-backends '(company-capf))
           (company-mode 1))
          (t
           (add-hook 'after-change-functions
                     #'classicist-search-tab--complete-soon nil t)))))

(defun classicist-search-tab--in-lemma-p ()
  "Whether point is in a lemma\\='s field, after something typed in it."
  (let ((field (widget-field-at (point))))
    (and field
         (eq (widget-get field :classicist-kind) 'lemma)
         (> (point) (widget-field-start field)))))

(defvar-local classicist-search-tab--complete-timer nil
  "The timer that offers a lemma\\='s completions once typing pauses.")

(defun classicist-search-tab--complete-soon (&rest _)
  "After a letter typed in a lemma\\='s field, offer its completions once typing
pauses.  For `after-change-functions\\=', where neither Corfu nor Company is
there to do it; only a typed letter or a deletion, and not the form drawing
itself."
  (when (and (memq this-command '(self-insert-command delete-backward-char
                                  backward-delete-char-untabify))
             (classicist-search-tab--in-lemma-p))
    (when (timerp classicist-search-tab--complete-timer)
      (cancel-timer classicist-search-tab--complete-timer))
    (let ((buffer (current-buffer)))
      (setq classicist-search-tab--complete-timer
            (run-with-idle-timer
             0.5 nil
             (lambda ()
               (when (and (buffer-live-p buffer) (eq (current-buffer) buffer)
                          (classicist-search-tab--in-lemma-p))
                 (completion-at-point))))))))

(defun classicist-search-tab--lemma-capf ()
  "Complete the lemma in the field at point, on the word list.
For `completion-at-point-functions\\=', and nil outside a lemma\\='s field."
  (let ((field (widget-field-at (point))))
    ;; LOADED HERE IF NOT YET: the list was otherwise first loaded by the `…'
    ;; button, and typing before it found nothing to complete.
    (unless (fboundp 'diogenes-complete--built)
      (require 'diogenes-complete nil t))
    (when (and field
               (eq (widget-get field :classicist-kind) 'lemma)
               (not (classicist-search-tab--engine :candidates))
               (fboundp 'diogenes-complete--built))
      (let* ((lang (if (equal (classicist-search-tab--language) "latin")
                       "latin" "greek"))
             (built (ignore-errors (diogenes-complete--built lang))))
        (when built
          ;; WHAT THE SUITE'S STYLE FILTERS, which a prompt binds around
          ;; itself; here there is no prompt to bind around.
          (setq-local diogenes-complete--pairs (car built))
          (let* ((start (widget-field-start field))
                 (end (save-excursion
                        (goto-char (widget-field-end field))
                        (skip-chars-backward " " start)
                        (point)))
                 (candidates (cdr built))
                 (affix (and (equal lang "greek")
                             (fboundp 'diogenes-complete--affix))))
            (list start end
                  (lambda (string predicate action)
                    (if (eq action 'metadata)
                        `(metadata
                          (category . diogenes-lemma)
                          (display-sort-function . identity)
                          (cycle-sort-function . identity)
                          ,@(when affix
                              `((affixation-function
                                 . ,#'diogenes-complete--affix))))
                      (complete-with-action action candidates
                                            string predicate)))
                  :exclusive 'no
                  :exit-function
                  (lambda (string _status)
                    (classicist-search-tab--settle-lemma start string lang)))))))))

(declare-function diogenes-complete--greek-of "diogenes-complete" (beta))
(declare-function diogenes-complete--candidate-beta "diogenes-complete" (candidate))

(defun classicist-search-tab--settle-lemma (start string lang)
  "Write the lemma STRING, completed from START to point, as it is read.
A CANDIDATE CARRIES HIDDEN TEXT, its Greek and its bare letters, and is beta
code: what stays in the field is the lemma alone, in Greek for Greek."
  (let ((lemma (if (consp string) (cdr string)
                 (classicist-query--as-typed
                  (substring-no-properties
                   (if (fboundp 'diogenes-complete--candidate-beta)
                       (diogenes-complete--candidate-beta string)
                     string))
                  lang)))
        (end (point)))
    (when (<= start end)
      (delete-region start end)
      (insert lemma))))


;;;; Choosing a lemma under its field

;; THE FORM'S OWN CHOOSER, drawn under a lemma's field as one types: the
;; Greek in a column that begins under the field, the beta code after it.
;; Drawn by the suite, as an overlay's text, and not by a completion
;; package, for three reasons a popup could not meet: the Greek must stand
;; under what was typed, where a popup lines up the candidate (the beta code)
;; and hangs anything before it to the left; a click must choose, where
;; Corfu's popup takes the focus and closes before the click arrives; and it
;; must do the same in plain Emacs, Doom and Spacemacs, whatever completes in
;; each.  The lemmata are matched by the suite's own rule, the lemma
;; prompt's, beta or Greek and the diacritics optional.

(defcustom classicist-search-tab-choices 10
  "How many lemmata the chooser under a lemma\\='s field shows at once."
  :type 'integer
  :group 'classicist-search-tab)

(defface classicist-search-tab-choice
  '((t :inherit highlight :extend nil))
  "The lemma chosen for the moment, in the chooser under a lemma\\='s field."
  :group 'classicist-search-tab)

(declare-function diogenes-complete--filter "diogenes-complete" (input pairs))

(defvar-local classicist-search-tab--chooser nil
  "The chooser under a lemma\\='s field, while it is open:
\(OVERLAY FIELD INDEX SHOWN MORE), SHOWN being candidates as the completion
keeps them, beta code first.")

(defvar-local classicist-search-tab--chooser-keys nil
  "Whether the chooser\\='s keys are installed, so that they are installed once.")

(defvar-local classicist-search-tab--chooser-timer nil
  "The timer that redraws the chooser once typing pauses.")

(defvar classicist-search-tab--chooser-map
  (let ((map (make-sparse-keymap)))
    (dolist (key '("<down>" "C-n"))
      (keymap-set map key #'classicist-search-tab-chooser-next))
    (dolist (key '("<up>" "C-p"))
      (keymap-set map key #'classicist-search-tab-chooser-previous))
    (dolist (key '("RET" "<return>" "TAB" "<tab>"))
      (keymap-set map key #'classicist-search-tab-chooser-choose))
    (dolist (key '("<escape>" "C-g"))
      (keymap-set map key #'classicist-search-tab-chooser-close))
    map)
  "The keys of the chooser, above the field\\='s own while it is open.")

(defun classicist-search-tab--chooser-open-p ()
  "Whether the chooser is open in this buffer."
  (and classicist-search-tab--chooser
       (overlay-buffer (car classicist-search-tab--chooser))))

(defun classicist-search-tab--lemma-pairs (lang)
  "LANG\\='s lemmata as the completion keeps them, (CANDIDATE . BARE), or nil."
  (and (or (fboundp 'diogenes-complete--built)
           (require 'diogenes-complete nil t))
       (car (ignore-errors (diogenes-complete--built lang)))))

(defun classicist-search-tab--candidate-parts (candidate lang)
  "CANDIDATE as (BETA . SHOWN): its beta code, and what the chooser shows
first, the Greek for Greek.  Those of an engine are that already."
  (if (consp candidate) candidate
   (let ((beta (substring-no-properties
               (if (fboundp 'diogenes-complete--candidate-beta)
                   (diogenes-complete--candidate-beta candidate)
                 candidate))))
    (cons beta
          (or (and (equal lang "greek")
                   (fboundp 'diogenes-complete--greek-of)
                   (diogenes-complete--greek-of beta))
              beta)))))

(defun classicist-search-tab--chooser-language ()
  "The language of the lemmata the chooser has."
  (let ((language (classicist-search-tab--language)))
    (if (or (equal language "latin") (classicist-search-tab--engine :candidates))
        language "greek")))

(defun classicist-search-tab--chooser-update ()
  "Show under the lemma\\='s field at point the lemmata what is typed points at."
  (let ((field (widget-field-at (point))))
    (if (not (and field (eq (widget-get field :classicist-kind) 'lemma)))
        (classicist-search-tab-chooser-close)
      (let* ((lang (classicist-search-tab--chooser-language))
             (input (string-trim
                     (buffer-substring-no-properties
                      (widget-field-start field)
                      (classicist-search-tab--field-text-end field))))
             (pairs (and (not (string-empty-p input))
                         (not (classicist-search-tab--engine :candidates))
                         (fboundp 'diogenes-complete--filter)
                         (classicist-search-tab--lemma-pairs lang)))
             ;; SHORTEST FIRST, as the prompt has it: the simple verb before
             ;; its compounds.
             (matches
              (cond ((classicist-search-tab--engine :candidates)
                     (and (not (string-empty-p input))
                          (funcall (classicist-search-tab--engine :candidates) input)))
                    (pairs (seq-sort-by #'length #'<
                                        (diogenes-complete--filter input pairs))))))
        (if (null matches)
            (classicist-search-tab-chooser-close)
          (classicist-search-tab--chooser-draw
           field (seq-take matches classicist-search-tab-choices)
           (max 0 (- (length matches) classicist-search-tab-choices))
           0 lang))))))

(defun classicist-search-tab--chooser-draw (field shown more index lang)
  "Draw the chooser under FIELD: SHOWN, INDEX the chosen for now, MORE unshown."
  (when (classicist-search-tab--chooser-open-p)
    (delete-overlay (car classicist-search-tab--chooser)))
  (let* ((column (save-excursion (goto-char (widget-field-start field))
                                 (current-column)))
         (pad (make-string column ?\s))
         (parts (mapcar (lambda (c) (classicist-search-tab--candidate-parts c lang))
                        shown))
         (width (apply #'max 8 (mapcar (lambda (p) (string-width (cdr p))) parts)))
         (lines
          (cl-loop
           for part in parts
           for i from 0
           collect
           (let ((map (make-sparse-keymap))
                 (n i)
                 (text (concat (cdr part)
                               (if (equal (car part) (cdr part)) ""
                                 (concat (make-string (- (+ width 3)
                                                         (string-width (cdr part)))
                                                      ?\s)
                                         (propertize (car part) 'face 'shadow))))))
             ;; THE PRESS DOES NOTHING, THE RELEASE CHOOSES.  The press went
             ;; to `mouse-drag-region', which set the mark and moved point
             ;; out of the field -- and the chooser, closing when point leaves
             ;; its field, was gone when the release came.
             (keymap-set map "<down-mouse-1>" #'ignore)
             (keymap-set map "<mouse-1>"
                         (lambda () (interactive)
                           (classicist-search-tab-chooser-choose n)))
             (when (= i index)
               (add-face-text-property 0 (length text)
                                       'classicist-search-tab-choice t text))
             (concat pad
                     (propertize text
                                 'mouse-face 'highlight
                                 'pointer 'hand
                                 'help-echo "mouse-1: choose this lemma"
                                 'keymap map)))))
         (overlay (let ((at (save-excursion (goto-char (widget-field-end field))
                                            (line-end-position))))
                    (make-overlay at at))))
    (overlay-put overlay 'after-string
                 (concat "\n" (string-join lines "\n")
                         (if (> more 0)
                             (concat "\n" pad
                                     (propertize (format "%d more: type on to narrow"
                                                         more)
                                                 'face 'shadow))
                           "")))
    (setq classicist-search-tab--chooser (list overlay field index shown more))
    ;; THE CHOOSER'S KEYS ABOVE THE FIELD'S, for as long as it is open: the
    ;; field's own keymap, a text property, would stand above a minor mode.
    ;; ONCE, and released when it closes: one at each redraw would stack.
    (unless classicist-search-tab--chooser-keys
      (setq classicist-search-tab--chooser-keys t)
      (let ((buffer (current-buffer)))
        (set-transient-map classicist-search-tab--chooser-map
                           #'classicist-search-tab--chooser-open-p
                           (lambda ()
                             (when (buffer-live-p buffer)
                               (with-current-buffer buffer
                                 (setq classicist-search-tab--chooser-keys nil)))))))))

(defun classicist-search-tab--chooser-move (step)
  "Choose for now the lemma STEP away in the chooser."
  (pcase-let ((`(,_overlay ,field ,index ,shown ,more) classicist-search-tab--chooser))
    (classicist-search-tab--chooser-draw
     field shown more (mod (+ index step) (length shown))
     (classicist-search-tab--chooser-language))))

(defun classicist-search-tab-chooser-next ()
  "The next lemma in the chooser."
  (interactive)
  (classicist-search-tab--chooser-move 1))

(defun classicist-search-tab-chooser-previous ()
  "The previous lemma in the chooser."
  (interactive)
  (classicist-search-tab--chooser-move -1))

(defun classicist-search-tab-chooser-choose (&optional index)
  "Write the lemma chosen in the chooser, or the INDEXth, into its field."
  (interactive)
  (pcase-let ((`(,_overlay ,field ,current ,shown ,_more) classicist-search-tab--chooser))
    (let ((candidate (nth (or index current) shown))
          (lang (classicist-search-tab--chooser-language)))
      (classicist-search-tab-chooser-close)
      (when (and candidate field)
        (goto-char (classicist-search-tab--field-text-end field))
        (classicist-search-tab--settle-lemma (widget-field-start field)
                                             candidate lang)))))

(defun classicist-search-tab-chooser-close ()
  "Close the chooser under a lemma\\='s field."
  (interactive)
  (when (classicist-search-tab--chooser-open-p)
    (delete-overlay (car classicist-search-tab--chooser)))
  (setq classicist-search-tab--chooser nil))

(defun classicist-search-tab--chooser-soon (&rest _)
  "After a letter typed or deleted in a lemma\\='s field, redraw the chooser
once typing pauses.  For `after-change-functions\\='."
  (when (and (memq this-command '(self-insert-command delete-backward-char
                                  backward-delete-char-untabify
                                  delete-char yank))
             (classicist-search-tab--in-lemma-p))
    (when (timerp classicist-search-tab--chooser-timer)
      (cancel-timer classicist-search-tab--chooser-timer))
    (let ((buffer (current-buffer)))
      (setq classicist-search-tab--chooser-timer
            (run-with-idle-timer
             0.15 nil
             (lambda ()
               (when (and (buffer-live-p buffer) (eq (current-buffer) buffer))
                 (classicist-search-tab--chooser-update))))))))

(defun classicist-search-tab--chooser-follow ()
  "Close the chooser once point has left its field.  For `post-command-hook\\='."
  (when (and (classicist-search-tab--chooser-open-p)
             (not (eq (widget-field-at (point))
                      (nth 1 classicist-search-tab--chooser))))
    (classicist-search-tab-chooser-close)))

;;;; Switching the corpus

(defun classicist-search-tab-switch (corpus)
  "Search CORPUS from this form.

THE TERMS STAY WHERE THE LANGUAGE DOES.  Otherwise the query of the language
left is kept, and the new language\\='s own query, if it had one, comes back."
  (classicist-search-tab--sync)
  (let* ((old (classicist-search-tab--language))
         (new (classicist-search-tab--language corpus))
         (by-lang (classicist-search-tab--get :by-lang)))
    (unless (equal old new)
      (setf (alist-get old by-lang nil nil #'equal)
            (list (classicist-search-tab--get :rows)
                  (classicist-search-tab--get :context)))
      (let ((kept (alist-get new by-lang nil nil #'equal)))
        (classicist-search-tab--put
         :rows (or (car kept) (list (classicist-search-tab--row))))
        (classicist-search-tab--put
         :context (or (cadr kept)
                      (cdar (classicist-search-tab--engine :contexts corpus))
                      classicist-search-tab-default-context)))
      (classicist-search-tab--put :by-lang by-lang))
    ;; THE AUTHORS ARE A CORPUS'S, and another corpus has other authors: the
    ;; choice and the pane's ticks and filters go with it.
    (classicist-search-tab--put :authors nil)
    (dolist (key '(:pick :filters :allowed :open :name-filter))
      (classicist-search-tab--put key nil))
    (classicist-search-tab--put :corpus corpus)
    (classicist-search-tab-chooser-close)
    (classicist-search-tab--render)
    (let ((pane (classicist-search-tab--get :authors-pane)))
      (when (and (buffer-live-p pane) (get-buffer-window pane))
        (classicist-search-tab--render-authors (current-buffer))))))


;;;; Running it

(defun classicist-search-tab--at-places (places)
  "The form\\='s rows at PLACES, as they are now."
  (let ((all (classicist-search-tab--get :rows)))
    (delq nil (mapcar (lambda (place) (and place (nth place all))) places))))

(defun classicist-search-tab--filled (rows)
  "The ROWS that say something."
  (seq-remove (lambda (row) (string-empty-p (or (plist-get row :value) "")))
              rows))

(defun classicist-search-tab--element (row lang)
  "ROW as an element of `classicist-query\\=', for a corpus in LANG."
  (let ((place (list :negate (plist-get row :negate)
                     :relation (plist-get row :relation)
                     :within (plist-get row :within))))
    (pcase (plist-get row :kind)
      ('word
       (append (list :kind 'word
                     :value (let ((value (classicist-search-tab--without-diacritics
                                          (plist-get row :value)
                                          (plist-get row :diacritics))))
                              ;; WHERE IN A WORD, by the spaces of Diogenes'
                              ;; own search box.
                              (pcase (classicist-search-tab--match row)
                                ('whole (concat " " value " "))
                                ('start (concat " " value))
                                ('end (concat value " "))
                                (_ value)))
                     :lang lang)
               place))
      ('lemma
       (let* ((lemma (plist-get row :value))
              (morph (plist-get row :morph))
              (picked (plist-get row :picked))
              ;; EVERY FORM IS SEARCHED.  A form unticked in the panel only
              ;; hides the passages that have it (`classicist-search-tab--filter'),
              ;; so that ticking it again shows them without a search.
              (forms (or picked
                         (classicist-query--forms
                          (classicist-query--entries lemma lang) morph))))
         (unless forms
           (user-error "No forms of %s left to search for" lemma))
         (append (list :kind (cond (picked 'lemma-pick)
                                   (morph 'lemma-morph)
                                   (t 'lemma))
                       :value lemma :morph morph :forms forms :lang lang)
                 place)))
      ('category
       (user-error "A category alone needs Diorisis")))))

(defun classicist-search-tab--query-buffer ()
  "The hidden `classicist-query\\=' buffer of this form."
  (let ((buffer (classicist-search-tab--get :query))
        (form (current-buffer)))
    (unless (buffer-live-p buffer)
      (setq buffer (generate-new-buffer " *search query*"))
      (with-current-buffer buffer
        (classicist-query-mode)
        (setq classicist-search-tab--form form))
      (classicist-search-tab--put :query buffer))
    buffer))

(defun classicist-search-tab--name ()
  "This form\\='s query in a few words, for its tab."
  (let* ((rows (classicist-search-tab--filled
                (classicist-search-tab--get :rows)))
         (said (mapconcat (lambda (row)
                            (concat (if (plist-get row :negate) "not " "")
                                    (plist-get row :value)))
                          rows " + "))
         (corpus (cdr (assoc (classicist-search-tab--get :corpus)
                             classicist-search-tab--corpora))))
    (truncate-string-to-width (format "%s · %s" said corpus) 32 nil nil "…")))

(defun classicist-search-tab--stop ()
  "Stop this form\\='s search, if one is running: its process and its results.

THE OLD RESULTS GO, and the empty results buffer takes their window until
the new ones arrive.  THE OLD COUNTING STOPS too: every search has a number,
and a count belonging to an earlier number does nothing."
  (classicist-search-tab--put :job nil)
  (classicist-search-tab--put :generation
                              (1+ (or (classicist-search-tab--get :generation)
                                      0)))
  (setq classicist-search-tab--waiting
        (delq (current-buffer) classicist-search-tab--waiting))
  (let ((old (classicist-search-tab--get :results))
        (placeholder (classicist-search-tab--placeholder)))
    (when (and (buffer-live-p old) (not (eq old placeholder)))
      (let ((process (get-buffer-process old))
            (window (get-buffer-window old)))
        (when process
          (set-process-query-on-exit-flag process nil)
          (delete-process process))
        (when (window-live-p window)
          (set-window-buffer window placeholder))
        ;; RENAMED AT ONCE AND KILLED WHEN EMACS IS IDLE: a large results
        ;; buffer, full of marks and hidden passages, takes a while to kill,
        ;; and the new search waited for it.  Renamed first, so that the base,
        ;; which may take its results buffer by name, makes a new one.
        (with-current-buffer old
          (rename-buffer (generate-new-buffer-name " *old search*") t))
        (run-with-idle-timer 1 nil (lambda ()
                                     (when (buffer-live-p old)
                                       (kill-buffer old))))))
    (classicist-search-tab--put :results placeholder)))

(defun classicist-search-tab--placeholder ()
  "This form\\='s empty results buffer, made again if it has gone."
  (let ((buffer (classicist-search-tab--get :placeholder)))
    (unless (buffer-live-p buffer)
      (setq buffer (generate-new-buffer "*Search results*"))
      (with-current-buffer buffer
        (special-mode)
        (let ((inhibit-read-only t))
          (insert (propertize "The results appear here.\n" 'face 'shadow))))
      (classicist-search-tab--put :placeholder buffer))
    buffer))

(defun classicist-search-tab-run-new ()
  "Run this form\\='s query in a new search tab, leaving this one as it is."
  (interactive)
  (classicist-search-tab--sync)
  (let ((copy (mapcan (lambda (key)
                        (list key (copy-tree (classicist-search-tab--get key))))
                      '(:corpus :rows :context :count :authors :by-lang))))
    (classicist-search-tab t)
    (let ((form (classicist-search-tab--visible-form)))
      (when form
        (with-current-buffer form
          (cl-loop for (key value) on copy by #'cddr
                   do (classicist-search-tab--put key value))
          (classicist-search-tab--put :fields nil)
          (classicist-search-tab--render)
          (classicist-search-tab-run))))))

(defun classicist-search-tab-run ()
  "Search for this form\\='s query."
  (interactive)
  (classicist-search-tab--sync)
  (let* ((rows (classicist-search-tab--filled
                (classicist-search-tab--get :rows)))
         ;; WHERE EACH ROW IS, for after the redraw below, which reads the
         ;; fields into new rows: the rows taken here are then none of the
         ;; form's, and everything that finds a row by its place -- the forms
         ;; panel first -- found nothing.
         (places (let ((all (classicist-search-tab--get :rows)))
                   (mapcar (lambda (row) (seq-position all row #'eq)) rows))))
    (unless rows (user-error "Nothing to search for"))
    (when (seq-every-p (lambda (row) (plist-get row :negate)) rows)
      (user-error "Nothing that must appear"))
    (classicist-search-tab--rename-tab (classicist-search-tab--name))
    ;; THE OLD SEARCH STOPS, in this tab: its process, its results, its
    ;; counting.  Another tab is the way to keep both (`Search in new tab').
    (classicist-search-tab--stop)
    ;; THE AUTHORS SEARCHED WITH, against which a later tick shows as a change.
    (classicist-search-tab--put :searched t)
    (classicist-search-tab--put :stopped nil)
    (classicist-search-tab--remember)
    (classicist-search-tab--put :started (float-time))
    (classicist-search-tab--put :warn-start (classicist-search-tab--warnings-size))
    (classicist-search-tab--put :searched-authors
                                (copy-tree (classicist-search-tab--get :authors)))
    (classicist-search-tab--render)
    (setq rows (classicist-search-tab--at-places places))
    (classicist-search-tab--put :asked (classicist-search-tab--asked))
    ;; THE LAYOUT AND THE RESULTS ALREADY THERE, so that the new results can
    ;; be told from the old and put back where they belong.
    (classicist-search-tab--put :layout (current-window-configuration))
    (classicist-search-tab--put :frame (selected-frame))
    (classicist-search-tab--put :frames (frame-list))
    (classicist-search-tab--put :before
                                (seq-filter #'classicist-search-tab--results-p
                                            (buffer-list)))
    (cl-pushnew (current-buffer) classicist-search-tab--waiting)
    (cond ((classicist-search-tab--engine :run)
           (funcall (classicist-search-tab--engine :run) rows))
          ((equal (classicist-search-tab--get :corpus) "diorisis")
           (classicist-search-tab--run-diorisis rows))
          (t (classicist-search-tab--run-diogenes rows)))))

(defun classicist-search-tab--asked ()
  "What this form asks, to tell whether it has changed since it was searched.
Not the forms unticked in the panel, which hide results and change no search."
  (list (classicist-search-tab--get :corpus)
        (classicist-search-tab--get :context)
        (classicist-search-tab--get :order)
        (mapcar (lambda (row) (plist-put (copy-tree row) :exclude nil))
                (classicist-search-tab--filled
                 (classicist-search-tab--get :rows)))))

(defun classicist-search-tab--run-diogenes (rows)
  "Search a Diogenes corpus for ROWS, through `classicist-query\\='.
With `classicist-query--continue\\=', the results there are go on, where they
are, and their counts stay."
  (let* ((corpus (classicist-search-tab--get :corpus))
         (lang (classicist-search-tab--language))
         (elements (mapcar (lambda (row)
                             (classicist-search-tab--element row lang))
                           rows))
         (all (classicist-search-tab--get :rows))
         (positive (cl-loop for row in rows
                            unless (plist-get row :negate)
                            collect (seq-position all row #'eq)))
         ;; A RESUMED SEARCH'S AUTHORS, ONCE: those not yet done.
         (authors (or (prog1 (classicist-search-tab--get :resume-authors)
                        (classicist-search-tab--put :resume-authors nil))
                      (classicist-search-tab--get :authors)))
         (context (or (classicist-search-tab--get :context) "sentence"))
         (query (classicist-search-tab--query-buffer)))
    (classicist-search-tab--put :positive positive)
    ;; EVERY FORM SEARCHED, for the panel to show from the start at 0 and count
    ;; up as the passages arrive: each lemma row's forms as its element has
    ;; them -- picked, or narrowed by morphology -- with their Greek and their
    ;; key, worked out once here and not at every redraw.
    (classicist-search-tab--put
     :searched-forms
     (cl-loop for row in rows
              for element in elements
              unless (plist-get row :negate)
              collect (when (memq (plist-get element :kind)
                                  '(lemma lemma-pick lemma-morph))
                        (mapcar (lambda (form)
                                  (let ((shown (classicist-query--as-typed form lang)))
                                    (cons (classicist-query--fold shown lang) shown)))
                                (plist-get element :forms)))))
    ;; THE LAST SEARCH'S COUNTS OUT FIRST: the watch clears them only once the
    ;; new results have appeared, after this first drawing.
    (unless classicist-query--continue
      (classicist-search-tab--put :counts nil)
      (classicist-search-tab--put :passages 0)
      (classicist-search-tab--put :hidden 0))
    ;; THE PANEL ONCE THE SEARCH HAS STARTED, when Emacs is next free: drawn
    ;; here, every form with its check for another lemma, the first time in a
    ;; session reading the analyses file, held back the start of the search
    ;; itself.  Perl prepares while it is drawn.
    (let ((form (current-buffer)))
      (run-with-idle-timer 0 nil (lambda ()
                                   (when (buffer-live-p form)
                                     (classicist-search-tab--refresh-panel form)))))
    (with-current-buffer query
      (setq classicist-query--elements elements
            classicist-query--corpus corpus)
      (setq-local classicist-query-context context)
      (let ((classicist-query--chosen-authors (or authors 'whole))
            (classicist-query--chronology
             (with-current-buffer (buffer-local-value 'classicist-search-tab--form
                                                      query)
               (or (classicist-search-tab--get :order)
                   classicist-search-tab-default-order))))
        ;; THE RESULTS CAUGHT AS THEY ARE SHOWN, in this tab's window, and not
        ;; given a frame first.
        (let ((classicist-search-tab--displaying-for
               (buffer-local-value 'classicist-search-tab--form query))
              (display-buffer-overriding-action
               (if classicist-query--continue
                   ;; NOT SHOWN: this buffer goes at once, its search going on
                   ;; in the results there are.
                   '(display-buffer-no-window (allow-no-window . t))
                 (list #'classicist-search-tab--display-results-here))))
          (classicist-query-run))))))

(defun classicist-search-tab--run-diorisis (rows)
  "Search Diorisis for ROWS, by `diorisis--run\\=', as a TLG query is searched.

EVERY ELEMENT STANDS FROM THE FIRST, as in the TLG, where Diorisis\\=' own
queries place each from the one before; after, before or either side of it.
NOT IS THE TLG\\='S: no such word at that distance in the sentence, which
Diorisis\\=' query builder answers by `:absent\\=', leaving its own NOT -- a word
that is there and is something else -- to its own queries.  AND THE AUTHORS
chosen in the pane, each whole or with its works."
  (let* ((count (or (classicist-search-tab--get :count) 'words))
         (elements
          (cl-loop
           for row in rows
           for index from 0
           collect
           (append
            (pcase (plist-get row :kind)
              ('word (list :kind 'form :value (plist-get row :value)
                           :match 'exact))
              ('lemma (list :kind 'lemma :value (plist-get row :value)
                            :match 'exact :morph (plist-get row :morph)))
              ('category (list :kind 'morph :value (plist-get row :value))))
            (unless (= index 0)
              (list :relation (pcase (plist-get row :relation)
                                ('after 'follows)
                                ('before 'precedes)
                                (_ 'either))
                    :anchor 'first
                    :absent (and (plist-get row :negate) t)
                    :count count
                    :scope (let ((within (plist-get row :within)))
                             (if within (list 'within within)
                               (list 'sentence))))))))
         (authors (classicist-search-tab--corpus->pick
                   (classicist-search-tab--get :authors))))
    (classicist-search-tab--put :positive nil)
    ;; DIORISIS' BUFFER KEEPS ITS NAME, so it may not be new: adopted here,
    ;; once the search has shown it, and not by the watching above.
    (setq classicist-search-tab--waiting
          (delq (current-buffer) classicist-search-tab--waiting))
    (let ((classicist-search-tab--displaying-for (current-buffer))
          (display-buffer-overriding-action
           (list #'classicist-search-tab--display-results-here)))
      (diorisis--run (append (list :elements elements)
                             (when authors (list :authors authors)))))
    (let ((results (get-buffer "*Diorisis*"))
          (form (current-buffer)))
      (when results
        (run-at-time 0 nil #'classicist-search-tab--adopt form results)))))


;;;; The results window

;; THE RESULTS GO WHERE THE TAB SAYS, whatever the search did with them.  An
;; entry in `display-buffer-alist' was the first way of saying so, and it lost
;; to other rules for the same buffers -- the suite's own window layer has
;; its say about a search's results.  So the tab keeps its layout instead:
;; when Search is pressed it is saved, and when a results buffer it has not
;; seen before appears on screen, the layout comes back and the results go in
;; its results window.  The corpus transient and the corpus being edited come
;; and go in between as they always do.

(defun classicist-search-tab--results-home (form)
  "The window FORM\\='s results go in, in whatever frame shows FORM, or nil."
  (let ((form-window (get-buffer-window form t))
        (results (plist-get (buffer-local-value 'classicist-search-tab--state form)
                            :results)))
    (or (and (buffer-live-p results) (get-buffer-window results t))
        (and form-window
             (window-in-direction (classicist-search-tab--results-direction)
                                  form-window)))))

(defun classicist-search-tab--display-results-here (buffer alist)
  "Show BUFFER, a tab\\='s new results, in that tab\\='s results window; or nil.

FOR `display-buffer\\=', BEFORE ANYTHING ELSE DECIDES.  The base shows a
search\\='s results by `display-buffer\\=', and with frames for new buffers that
made a frame for them -- on its own desktop, under macOS -- before the tab
could take them back.  So the display itself is caught: around the run, as
the overriding action, and after it, for a display that comes later from the
process, in `display-buffer-alist\\='.  Nil for any other buffer, which goes
on to the reader\\='s own rules."
  (when (and (buffer-live-p buffer)
             (classicist-search-tab--results-p buffer))
    (let* ((form (or (and (buffer-live-p classicist-search-tab--displaying-for)
                          classicist-search-tab--displaying-for)
                     (seq-find #'buffer-live-p classicist-search-tab--waiting)))
           (window (and form (classicist-search-tab--results-home form))))
      (when (window-live-p window)
        (window--display-buffer buffer window 'reuse alist)))))

(defun classicist-search-tab--results-wanted-p (buffer-or-name &rest _)
  "Whether BUFFER-OR-NAME is the new results a tab\\='s search is waiting for."
  (let ((buffer (get-buffer buffer-or-name)))
    (and buffer
         (or classicist-search-tab--displaying-for
             (seq-some #'buffer-live-p classicist-search-tab--waiting))
         (classicist-search-tab--results-p buffer))))

(add-to-list 'display-buffer-alist
             (list #'classicist-search-tab--results-wanted-p
                   #'classicist-search-tab--display-results-here))

(defvar-local classicist-search-tab--engine-results nil
  "Whether this buffer has the results of an engine that was registered.")
(put 'classicist-search-tab--engine-results 'permanent-local t)

(defun classicist-search-tab--results-p (buffer)
  "Whether BUFFER holds a search\\='s results.

BY ITS NAME TOO, `*diogenes-search*\\=' and its numbered companions: the base
displays the buffer the moment its process is made, and sets its mode only
afterwards, so at the display -- where a tab must catch its results before
pop-up frames give them a frame -- the mode says nothing yet."
  (with-current-buffer buffer
    (or (derived-mode-p 'diogenes-search-mode)
        classicist-search-tab--engine-results
        (string-match-p "\\`\\*diogenes-search\\*\\(?:<[0-9]+>\\)?\\'"
                        (buffer-name buffer))
        (string-match-p "\\`\\*Diorisis\\*\\'" (buffer-name buffer)))))

(defun classicist-search-tab--visible-form ()
  "The form buffer shown in the selected frame, or nil."
  (seq-some (lambda (window)
              (let ((buffer (window-buffer window)))
                (and (with-current-buffer buffer
                       (derived-mode-p 'classicist-search-form-mode))
                     buffer)))
            (window-list nil 'no-minibuf)))

(defun classicist-search-tab--new-results (form)
  "A results buffer on screen in any frame that FORM\\='s search made, or nil.
New means not among the results there were when Search was pressed."
  (let ((before (plist-get (buffer-local-value 'classicist-search-tab--state
                                                form)
                           :before)))
    (seq-some (lambda (window)
                (let ((buffer (window-buffer window)))
                  (and (classicist-search-tab--results-p buffer)
                       (not (memq buffer before))
                       buffer)))
              (window-list-1 nil 'no-minibuf 'visible))))

(defun classicist-search-tab--window-change (_frame)
  "Adopt the new results of a form waiting for them, wherever they appear.
On `window-buffer-change-functions\\='.  NOT ONLY WHERE THE FORM IS: a search
may show its results in the window Search was pressed in, which is the form
itself, or in a frame of their own.  The adopting is done after the
redisplay that called this, since it changes the windows again."
  (setq classicist-search-tab--waiting
        (seq-filter #'buffer-live-p classicist-search-tab--waiting))
  (dolist (form classicist-search-tab--waiting)
    (let ((new (classicist-search-tab--new-results form)))
      (when new
        (setq classicist-search-tab--waiting
              (delq form classicist-search-tab--waiting))
        (run-at-time 0 nil #'classicist-search-tab--adopt form new)))))

(add-hook 'window-buffer-change-functions
          #'classicist-search-tab--window-change)

(defun classicist-search-tab--adopt (form results)
  "Put RESULTS in FORM\\='s results window, and watch it for the panel.

THE FORM\\='S FRAME AND TAB FIRST, then the layout saved when Search was
pressed, so that a window the search made or took is undone -- the form
itself, where the results were shown in its window.  A frame the search
opened for the results alone is closed."
  (when (and (buffer-live-p form) (buffer-live-p results))
    (let* ((state (buffer-local-value 'classicist-search-tab--state form))
           (frame (plist-get state :frame))
           (frames (plist-get state :frames)))
      ;; A FRAME OF THEIR OWN, which the search opened: not wanted.
      (dolist (window (get-buffer-window-list results nil t))
        (let ((other (window-frame window)))
          (when (and (frame-live-p other)
                     (not (memq other frames))
                     (not (eq other frame))
                     (= (length (window-list other 'no-minibuf)) 1))
            (delete-frame other))))
      (when (frame-live-p frame)
        (select-frame-set-input-focus frame)
        (let ((place (plist-get state :tab)))
          (when (and (classicist-search-tab--place-exists-p place)
                     (not (equal place (classicist-search-tab--place-current))))
            (classicist-search-tab--place-select place)))
        (let ((layout (plist-get state :layout)))
          (when (window-configuration-p layout)
            (set-window-configuration layout))))
      (with-current-buffer form
        (let* ((old (classicist-search-tab--get :results))
               (window (or (and (buffer-live-p old) (get-buffer-window old))
                           (let ((form-window (get-buffer-window form)))
                             (and form-window
                                  (window-in-direction (classicist-search-tab--results-direction)
                                                form-window))))))
          (when (window-live-p window)
            (set-window-buffer window results)))
        (classicist-search-tab--put :results results)
        (with-current-buffer results
          (setq-local transient-display-buffer-action
                      classicist-search-tab--transient-action)
          (classicist-search-tab-nav-mode 1))
        (classicist-search-tab--dedicate form)
        (classicist-search-tab--watch form results)))))

(defun classicist-search-tab--watch (form results &optional continued)
  "Count the forms of RESULTS for FORM\\='s panel as they arrive, and at the end.

AS THEY ARRIVE, at most once a second, and from where the last count
stopped (`classicist-search-tab--count'): a search of the whole TLG brings
tens of thousands of passages, and counting them all again at every chunk
of output would slow Emacs to a halt.

AT THE END, after the search\\='s own sentinel, which marks the words of the
last passage.  ONLY FOR THIS SEARCH: a search started since in the same tab
has another number, and this one\\='s counting then does nothing.

CONTINUED, for a search resumed in the results it stopped in: what is there is
counted again at once, from the top, and the works hidden stay so."
  (let ((generation (with-current-buffer form
                      (classicist-search-tab--get :generation))))
    (with-current-buffer form
      (classicist-search-tab--put :counts nil)
      (classicist-search-tab--put :passages 0)
      (classicist-search-tab--put :hidden 0)
      (classicist-search-tab--put :searching t)
      (classicist-search-tab--put :found nil)
      (unless continued (classicist-search-tab--put :hide-works nil))
      (classicist-search-tab--put
       :counted (with-current-buffer results (copy-marker (point-min)))))
    (with-current-buffer results
      (add-to-invisibility-spec 'classicist-search-tab))
    (when continued (classicist-search-tab--count form results nil))
    (classicist-search-tab--refresh-panel form)
    (let ((process (get-buffer-process results))
          (current (lambda ()
                     (and (buffer-live-p form)
                          (eql generation
                               (with-current-buffer form
                                 (classicist-search-tab--get :generation)))))))
      (if (not process)
          ;; AN ENGINE THAT WRITES IN STEPS counts for itself.
          (unless (plist-get (buffer-local-value 'classicist-search-tab--state form)
                             :job)
            (classicist-search-tab--count form results t))
        ;; A CLOCK, once a second, so that the header says how long the
        ;; search has been running through the stretches in which Diogenes
        ;; reads and finds nothing, and the count therefore does not run.
        (let (clock)
          (setq clock
                (run-at-time
                 1 1 (lambda ()
                       (if (and (process-live-p process) (funcall current)
                                (buffer-live-p results))
                           (classicist-search-tab--results-header form results)
                         (cancel-timer clock))))))
        (let ((filter (process-filter process))
              (sentinel (process-sentinel process))
              (due nil))
          (set-process-filter
           process
           (lambda (proc string)
             (funcall filter proc string)
             (unless due
               (setq due t)
               (run-at-time 1 nil
                            (lambda ()
                              (setq due nil)
                              (when (and (process-live-p proc)
                                         (funcall current))
                                (classicist-search-tab--count
                                 form (process-buffer proc) nil)))))))
          (set-process-sentinel
           process
           (lambda (proc event)
             (when sentinel (funcall sentinel proc event))
             (unless (process-live-p proc)
               (when (and (buffer-live-p (process-buffer proc))
                          (funcall current))
                 (classicist-search-tab--count
                  form (process-buffer proc) t))))))))))

(defun classicist-search-tab--count (form results final)
  "Count, for FORM, the marked words of RESULTS not counted yet.

UP TO THE LAST PASSAGE THAT HAS ARRIVED WHOLE, which ends in its line of
underscores: the words of a passage are marked once it is whole, so a count
running into the passage still arriving would miss its marks.  The passages
counted are filtered as they are (`classicist-search-tab--filter'), so that
a form unticked before they arrived hides them too.

FINAL counts to the end, when the search
has finished, and draws the results\\=' header line."
  (when (and (buffer-live-p form) (buffer-live-p results))
    (let* ((state (buffer-local-value 'classicist-search-tab--state form))
           (lang (with-current-buffer form (classicist-search-tab--language)))
           (from (plist-get state :counted))
           (counts (plist-get state :counts))
           (passages (or (plist-get state :passages) 0))
           (start nil)
           (to nil))
      (when (markerp from)
        (with-current-buffer results
          (setq start (marker-position from))
          (setq to (if final
                       (point-max)
                     (save-excursion
                       (goto-char (point-max))
                       (if (re-search-backward "^_\\{5,\\}$" from t)
                           (line-end-position)
                         (marker-position from)))))
          (when (< from to)
            (save-excursion
              (goto-char from)
              (while (re-search-forward "^_\\{5,\\}$" to t)
                (setq passages (1+ passages))))
            (let ((pos (marker-position from)))
              (while (and (< pos to)
                          (setq pos (text-property-not-all pos to 'match nil)))
                (let* ((end (or (next-single-property-change pos 'match nil to)
                                to))
                       (element (or (get-text-property
                                     pos 'classicist-query-element)
                                    0))
                       (shown (replace-regexp-in-string
                               "-[ \t]*\n[ \t]*" ""
                               (buffer-substring-no-properties pos end)))
                       (key (classicist-query--fold shown lang))
                       (forms (alist-get element counts))
                       (entry (assoc key forms)))
                  (if entry
                      (cl-incf (nth 2 entry))
                    (setf (alist-get element counts)
                          (cons (list key shown 1) forms)))
                  (setq pos end))))
            (set-marker from to))))
      ;; THE WORKS THE PASSAGES ARE FROM, for the authors pane, from each new
      ;; passage's header.
      (when (and start to (< start to))
        (let ((found (plist-get state :found)))
          (with-current-buffer results
            (dolist (entry (classicist-search-tab--entries start to))
              (let ((work (classicist-search-tab--entry-work (car entry))))
                (when work
                  (let ((known (assoc (car work) found)))
                    (if known
                        (cl-incf (nth 3 known))
                      (setq found (append found
                                          (list (append work (list 1)))))))))))
          (with-current-buffer form (classicist-search-tab--put :found found))))
      (with-current-buffer form
        (classicist-search-tab--put :counts counts)
        (classicist-search-tab--put :passages passages)
        (classicist-search-tab--put
         :warnings (classicist-search-tab--warnings-since
                    (or (classicist-search-tab--get :warn-start) 1)))
        (when final (classicist-search-tab--put :searching nil)))
      (when (and start to (< start to))
        (classicist-search-tab--filter form results start to))
      (when (eq (plist-get (buffer-local-value 'classicist-search-tab--state form)
                           :pane-view)
                'found)
        (classicist-search-tab--render-authors form))
      (classicist-search-tab--maybe-refresh-panel form final)
      (classicist-search-tab--results-header form results))))

;;;; Filtering the results by the forms panel

;; A FORM UNTICKED HIDES ITS PASSAGES AT ONCE, and ticking it again shows
;; them: the search has every form, and the panel only says which are wanted
;; on screen.  A passage is hidden where some element of the query has marked
;; words in it and every one of them is a form unticked -- the passage was
;; found only by forms the reader does not want.  By an overlay that makes
;; the passage invisible, under a symbol of its own, so that nothing else's
;; invisible text is touched.

(defun classicist-search-tab--entries (from to)
  "The passages between FROM and TO, as a list of (START . END).
A passage runs from its header to the next header, its body and closing line
included."
  (let ((entries nil)
        (pos (or (text-property-any from to 'header t) to)))
    (while (< pos to)
      (let* ((body (or (next-single-property-change pos 'header nil to) to))
             (next (or (text-property-any body to 'header t) to)))
        (push (cons pos next) entries)
        (setq pos next)))
    (nreverse entries)))

(defun classicist-search-tab--hidden-p (start end excluded lang)
  "Whether the passage from START to END is found only by EXCLUDED forms.
EXCLUDED is ((ELEMENT . KEYS) ...), the keys folded for LANG."
  (seq-some
   (lambda (pair)
     (let ((element (car pair))
           (keys (cdr pair))
           (marked nil)
           (pos start))
       (while (setq pos (text-property-not-all pos end 'match nil))
         (let ((stop (or (next-single-property-change pos 'match nil end) end)))
           (when (eql (or (get-text-property pos 'classicist-query-element) 0)
                      element)
             (push (classicist-query--fold
                    (replace-regexp-in-string
                     "-[ \t]*\n[ \t]*" ""
                     (buffer-substring-no-properties pos stop))
                    lang)
                   marked))
           (setq pos stop)))
       (and marked (seq-every-p (lambda (key) (member key keys)) marked))))
   excluded))

(defun classicist-search-tab--filter (form results &optional from to)
  "Hide the passages of RESULTS that FORM\\='s unticked forms alone found.
Between FROM and TO, or in the whole buffer."
  (when (and (buffer-live-p form) (buffer-live-p results))
    (let* ((state (buffer-local-value 'classicist-search-tab--state form))
           (rows (plist-get state :rows))
           (lang (with-current-buffer form (classicist-search-tab--language)))
           (excluded (cl-loop for index in (plist-get state :positive)
                              for element from 0
                              for keys = (plist-get (nth index rows) :exclude)
                              when keys collect (cons element keys)))
           (works (plist-get state :hide-works)))
      (with-current-buffer results
        (let ((from (or from (point-min)))
              (to (or to (point-max))))
          (remove-overlays from to 'classicist-search-tab-hidden t)
          (when (or excluded works)
            (dolist (entry (classicist-search-tab--entries from to))
              (when (or (and works
                             (member (car (classicist-search-tab--entry-work
                                           (car entry)))
                                     works))
                        (and excluded
                             (classicist-search-tab--hidden-p
                              (car entry) (cdr entry) excluded lang)))
                (let ((overlay (make-overlay (car entry) (cdr entry))))
                  (overlay-put overlay 'classicist-search-tab-hidden t)
                  (overlay-put overlay 'invisible 'classicist-search-tab)))))
          (let ((hidden (length (seq-filter
                                 (lambda (o) (overlay-get
                                              o 'classicist-search-tab-hidden))
                                 (overlays-in (point-min) (point-max))))))
            (with-current-buffer form
              (classicist-search-tab--put :hidden hidden))))))
    ;; THE CONCORDANCE FOLLOWS: new passages as they arrive, and drawn again
    ;; whole where the whole was filtered, what is hidden having changed.
    (classicist-search-concordance--update form (not from))))

(defun classicist-search-tab--progress (state)
  "How a running search stands, from STATE: how long, and how far it has got.

FROM WHAT HAS ARRIVED, Diogenes saying nothing of which author it is reading:
the time since Search was pressed, and the author and work of the latest
passage.  The results come in Diogenes\\=' order, by date or by number, so
the latest says how far through the corpus the search is."
  (let* ((started (plist-get state :started))
         (seconds (and started (round (- (float-time) started))))
         (latest (car (last (plist-get state :found)))))
    (concat " so far"
            (if seconds
                (if (< seconds 60) (format ", %d s" seconds)
                  (format ", %d min %02d s" (/ seconds 60) (% seconds 60)))
              "")
            (if latest (format ", at %s, %s" (nth 1 latest) (nth 2 latest)) ""))))

(defun classicist-search-tab--occurrences (state)
  "How many times STATE\\='s one element occurs in the passages so far, or nil.

AN OCCURRENCE IS A RESULT, and a passage holding two forms of the lemma is two
results in one entry, both marked: the sum of the forms panel\\='s counts, the
unticked forms left out with their hidden passages.  For a search of several
elements, a result is a passage where they stand together, and this is nil."
  (let ((positive (plist-get state :positive)))
    (when (and (= (length positive) 1) (car positive))
      (let* ((row (nth (car positive) (plist-get state :rows)))
             (exclude (plist-get row :exclude)))
        (apply #'+ (mapcar (lambda (entry)
                             (if (member (car entry) exclude) 0 (nth 2 entry)))
                           (alist-get 0 (plist-get state :counts))))))))

(defun classicist-search-tab--results-header (form results)
  "Give RESULTS a header line: how many passages, how many shown, from whom.
While the search runs as well, `so far' saying that it is not done."
  (when (and (buffer-live-p results)
             (with-current-buffer results
               (or classicist-search-tab--engine-results
                   (derived-mode-p 'diogenes-search-mode))))
    (let* ((state (buffer-local-value 'classicist-search-tab--state form))
           (passages (or (plist-get state :passages) 0))
           (hidden (or (plist-get state :hidden) 0))
           ;; THE AUTHORS AS THE FORM SAYS THEM, the whole corpus where none
           ;; are chosen; this said `the authors chosen' for exactly that.
           (authors (with-current-buffer form
                      (classicist-search-tab--authors-said)))
           (context (or (plist-get state :context) "sentence"))
           (within (or (car (rassoc context (with-current-buffer form
                                              (classicist-search-tab--contexts))))
                       context)))
      (with-current-buffer results
        (setq-local header-line-format
                    (list
                     (propertize
                      (format " %s%s · %s · within %s"
                              (let ((occurrences (classicist-search-tab--occurrences state))
                                    (shown (- passages hidden)))
                                (if occurrences
                                    ;; OCCURRENCES IN PASSAGES, for one element.
                                    (format "%d occurrence%s in %d passage%s%s"
                                            occurrences (if (= occurrences 1) "" "s")
                                            shown (if (= shown 1) "" "s")
                                            (if (> hidden 0)
                                                (format " (%d hidden)" hidden) ""))
                                  (format "%d passage%s%s"
                                          passages (if (= passages 1) "" "s")
                                          (if (> hidden 0)
                                              (format ", %d shown" shown) ""))))
                              (cond ((plist-get state :searching)
                                     (classicist-search-tab--progress state))
                                    ;; STOPPED BY THE READER: the results are
                                    ;; what had arrived, not the corpus's all.
                                    ((plist-get state :stopped)
                                     (concat ", stopped"
                                             (let ((latest (car (last (plist-get state :found)))))
                                               (if latest
                                                   (format " at %s, %s" (nth 1 latest) (nth 2 latest))
                                                 ""))))
                                    (t ""))
                              authors within)
                      'face 'shadow)
                     ;; WHAT PERL SAID, where it said anything: a link to it.
                     (let ((warnings (or (plist-get state :warnings) 0)))
                       (if (> warnings 0)
                           (propertize
                            (format "  · %d line%s from Diogenes"
                                    warnings (if (= warnings 1) "" "s"))
                            'face 'warning
                            'mouse-face 'highlight
                            'help-echo "mouse-1: show what Diogenes reported"
                            'keymap (let ((map (make-sparse-keymap)))
                                      (define-key map [header-line mouse-1]
                                                  #'classicist-search-tab-show-warnings)
                                      map))
                         ""))))))))

;;;; Moving about the tab by keys

;; EVERY PANE BY ITS KEY, AND THE NEXT ONE BY ONE KEY, in each of the tab's
;; buffers alike: `C-c TAB' and `C-c <backtab>' go round the panes in the order
;; they stand on the screen, whatever the layout, and `C-c C-f', `C-c C-r',
;; `C-c C-p' and `C-c C-a' go straight to the form, the results, the forms
;; panel and the authors pane.  Inside a pane, TAB, S-TAB and RET move
;; between and press its fields, chips and ticks, as in any widget buffer.

(defvar-keymap classicist-search-tab-nav-mode-map
  :doc "In every buffer of a search tab: the keys that go between its panes."
  "C-c TAB" #'classicist-search-tab-next-pane
  "C-c <backtab>" #'classicist-search-tab-previous-pane
  "C-c C-f" #'classicist-search-tab-go-form
  "C-c C-r" #'classicist-search-tab-go-results
  "C-c C-p" #'classicist-search-tab-go-panel
  "C-c C-a" #'classicist-search-tab-authors
  "C-c ?" #'classicist-search-tab-toggle-keys
  "C-c C-q" #'classicist-search-tab-quit)

(defcustom classicist-search-tab-own-fields t
  "Whether a search tab draws its fields from the theme\\='s own colours.
Its ordinary text colour, on its background a shade lighter or darker, framed
in the colour of `shadow\\=': the text in a field is then as readable as the
rest of the buffer, whatever the theme makes of `widget-field\\=', which in some
is near its own background and hides what is typed.  Nil keeps the theme\\='s
own fields."
  :type 'boolean
  :group 'classicist-search-tab)

(defun classicist-search-tab--fields-readable ()
  "Draw this buffer\\='s fields from the theme\\='s own text and background colours.
WORKED OUT EACH TIME a buffer of the tab is set up, so that a change of theme
is followed; no colour is written here."
  (when classicist-search-tab-own-fields
    (require 'color)
    (let* ((bg (face-background 'default nil t))
           (fg (face-foreground 'default nil t))
           (frame (face-foreground 'shadow nil t))
           (dark (eq (frame-parameter nil 'background-mode) 'dark))
           (field (and (stringp bg) (color-defined-p bg)
                       (ignore-errors (if dark (color-lighten-name bg 10)
                                        (color-darken-name bg 6)))))
           (spec (append (and (stringp fg) (color-defined-p fg) (list :foreground fg))
                         (and field (list :background field))
                         (list :box (list :line-width -1
                                          :color (if (and (stringp frame) (color-defined-p frame))
                                                     frame
                                                   "gray50"))))))
      (dolist (face '(widget-field widget-single-line-field))
        (face-remap-add-relative face spec)))))

(defcustom classicist-search-tab-own-buttons t
  "Whether a search tab draws its buttons from the theme\\='s own colours.
Framed and written in the theme\\='s link colour, the chosen one filled with
it, Search in its success colour: one look in every theme, where inheriting
`custom-button\\=' gave flat chips in some and raised grey boxes in others.
Nil keeps the theme\\='s own buttons."
  :type 'boolean
  :group 'classicist-search-tab)

(defun classicist-search-tab--colour (face attribute fallback)
  "FACE\\='s ATTRIBUTE as the frame shows it, where it is a colour; else FALLBACK."
  (let ((colour (face-attribute face attribute nil t)))
    (if (and (stringp colour) (color-defined-p colour)) colour fallback)))

(defun classicist-search-tab--buttons-drawn ()
  "Draw this buffer\\='s buttons as outlined chips, from the theme\\='s colours.
WORKED OUT EACH TIME a buffer of the tab is set up, so that a change of theme
is followed; no colour is written here."
  (when classicist-search-tab-own-buttons
    (let* ((bg (classicist-search-tab--colour 'default :background nil))
           (fg (classicist-search-tab--colour 'default :foreground nil))
           (accent (classicist-search-tab--colour 'link :foreground fg))
           (go (classicist-search-tab--colour 'success :foreground accent))
           ;; THE BUFFER'S OWN FONT, which some themes give `custom-button' a
           ;; proportional one of its own, the labels then set apart from
           ;; everything round them.
           (family (let ((f (face-attribute 'default :family nil t)))
                     (and (stringp f) (list :family f :height 1.0)))))
      (when accent
        (face-remap-add-relative
         'classicist-search-tab-button
         (append (list :foreground accent :box (list :line-width -1 :color accent))
                 (and bg (list :background bg)) family))
        (face-remap-add-relative
         'classicist-search-tab-active
         (append (list :background accent :weight 'bold
                       :box (list :line-width -1 :color accent))
                 (and bg (list :foreground bg)) family)))
      (when go
        (face-remap-add-relative
         'classicist-search-tab-primary
         (append (list :foreground go :weight 'bold :box (list :line-width -1 :color go))
                 (and bg (list :background bg)) family))))))

(define-minor-mode classicist-search-tab-nav-mode
  "In a buffer of a search tab: keys to go between the tab\\='s panes.
\\{classicist-search-tab-nav-mode-map}"
  :lighter nil
  (when classicist-search-tab-nav-mode
    ;; NO SPACES AT LINE ENDS MARKED, which Spacemacs does everywhere and the
    ;; base's results have at the end of their lines, meaning nothing.
    (setq-local show-trailing-whitespace nil)
    (classicist-search-tab--fields-readable)
    (require 'color)
    (classicist-search-tab--buttons-drawn)))

(defun classicist-search-tab--this-form ()
  "The form of the search tab this buffer belongs to, or the one on screen."
  (or (and (derived-mode-p 'classicist-search-form-mode) (current-buffer))
      (classicist-search-tab--owner (current-buffer))
      (classicist-search-tab--visible-form)
      (user-error "Not in a search tab")))

(defun classicist-search-tab--pane-windows (form)
  "The windows of FORM\\='s tab in the selected frame, left to right, top to bottom."
  (let ((own (classicist-search-tab--own-buffers form)))
    (sort (seq-filter (lambda (w) (memq (window-buffer w) own))
                      (window-list nil 'no-minibuf))
          (lambda (a b)
            (let ((ea (window-edges a)) (eb (window-edges b)))
              (or (< (car ea) (car eb))
                  (and (= (car ea) (car eb)) (< (cadr ea) (cadr eb)))))))))

(defun classicist-search-tab-next-pane (&optional n)
  "Go to the next pane of this search tab; with N, so many on."
  (interactive "p")
  (let* ((windows (classicist-search-tab--pane-windows
                   (classicist-search-tab--this-form)))
         (here (or (seq-position windows (selected-window)) -1)))
    (when windows
      (select-window (nth (mod (+ here (or n 1)) (length windows)) windows)))))

(defun classicist-search-tab-previous-pane (&optional n)
  "Go to the previous pane of this search tab; with N, so many back."
  (interactive "p")
  (classicist-search-tab-next-pane (- (or n 1))))

(defun classicist-search-tab--go (buffer what)
  "Select the window showing BUFFER, or say that WHAT is not on screen."
  (let ((window (and (buffer-live-p buffer) (get-buffer-window buffer))))
    (if (window-live-p window)
        (select-window window)
      (user-error "The %s is not on the screen" what))))

(defun classicist-search-tab-go-form ()
  "Go to this search tab\\='s form."
  (interactive)
  (classicist-search-tab--go (classicist-search-tab--this-form) "form"))

(defun classicist-search-tab-go-results ()
  "Go to this search tab\\='s results."
  (interactive)
  (let ((form (classicist-search-tab--this-form)))
    (classicist-search-tab--go
     (plist-get (buffer-local-value 'classicist-search-tab--state form) :results)
     "results window")))

(defun classicist-search-tab-go-panel ()
  "Go to this search tab\\='s forms panel."
  (interactive)
  (let ((form (classicist-search-tab--this-form)))
    (classicist-search-tab--go
     (plist-get (buffer-local-value 'classicist-search-tab--state form) :panel)
     "forms panel (see `classicist-search-tab-panel-side')")))

(defun classicist-search-tab--row-at-point ()
  "The index of the row point is on, by the fields of that row\\='s lines."
  (let ((line (line-number-at-pos)))
    (or (seq-some (lambda (f)
                    (and (= (line-number-at-pos (widget-field-start (car f))) line)
                         (nth 1 f)))
                  (classicist-search-tab--get :fields))
        (user-error "Not on a row"))))

(defun classicist-search-tab-add-term ()
  "Add a row to this form, and go to its field."
  (interactive)
  (classicist-search-tab--sync)
  (classicist-search-tab--put
   :rows (append (classicist-search-tab--get :rows)
                 (list (classicist-search-tab--row))))
  (classicist-search-tab--render (1- (length (classicist-search-tab--get :rows)))))

(defun classicist-search-tab-delete-row ()
  "Delete the row point is on."
  (interactive)
  (classicist-search-tab--sync)
  (let ((index (classicist-search-tab--row-at-point))
        (rows (classicist-search-tab--get :rows)))
    (classicist-search-tab--put
     :rows (or (append (seq-take rows index) (seq-drop rows (1+ index)))
               (list (classicist-search-tab--row))))
    (classicist-search-tab--render (max 0 (1- index)))))

(defun classicist-search-tab-show-forms ()
  "Show what the term point is on is searched for as.

A lemma\\='s forms, each with its beta code beside it, all of them or those of
the morphology chosen or picked; a word, as it is given to Diogenes, where a
space at either end is the edge of a word.  And by which route the query
goes: the TLG\\='s word index, or a reading of the texts."
  (interactive)
  (classicist-search-tab--sync)
  (let* ((corpus (classicist-search-tab--get :corpus))
         (lang (classicist-search-tab--language))
         (rows (classicist-search-tab--get :rows))
         (row (nth (classicist-search-tab--row-at-point) rows)))
    (when (equal corpus "diorisis")
      (user-error "Diorisis is searched by its own analyses, and by no list of forms"))
    (when (classicist-search-tab--engine :run)
      (user-error "The forms panel has the forms, once the search has found them"))
    (when (null (classicist-search-tab--filled (list row)))
      (user-error "This term is empty"))
    (let* ((element (classicist-search-tab--element row lang))
           (forms (plist-get element :forms))
           (elements (mapcar (lambda (row) (classicist-search-tab--element row lang))
                             (classicist-search-tab--filled rows)))
           (index (and (equal corpus "tlg")
                       (if (cdr elements)
                           (let ((classicist-query--elements elements)
                                 (classicist-query--corpus corpus))
                             (classicist-query--index-route-p))
                         forms)))
           (buffer (get-buffer-create "*This term*")))
      (with-current-buffer buffer
        (special-mode)
        (let ((inhibit-read-only t))
          (erase-buffer)
          (insert (propertize (concat (classicist-query--as-typed (plist-get row :value) lang)
                                      (if (plist-get row :morph)
                                          (format "  (%s)" (plist-get row :morph))
                                        ""))
                              'face 'bold)
                  "\n\n")
          (if (not forms)
              (insert (format "  given to Diogenes as \"%s\"\n" (plist-get element :value)))
            (insert (format "  %d form%s%s\n\n" (length forms)
                            (if (= (length forms) 1) "" "s")
                            (if (plist-get row :picked) ", picked by hand" "")))
            (dolist (form forms)
              (insert (format "    %-24s %s\n" (classicist-query--as-typed form lang)
                              (propertize (if (equal lang "greek")
                                              (classicist-query--as-beta form)
                                            "")
                                          'face 'shadow)))))
          (insert (propertize (if index
                                  "\n  The query goes by the TLG's word index.\n"
                                "\n  The query reads the texts chosen.\n")
                              'face 'shadow)))
        (goto-char (point-min)))
      (pop-to-buffer buffer '(display-buffer-below-selected (window-height . 0.5))))))

(defun classicist-search-tab-choose-corpus ()
  "Search another corpus from this form, chosen by name."
  (interactive)
  (let* ((choices (mapcar (lambda (c) (cons (cdr c) (car c)))
                          (classicist-search-tab--offered)))
         (chosen (completing-read "Corpus: " choices nil t)))
    (classicist-search-tab-switch (cdr (assoc chosen choices)))))

;;;; History, and the tabs kept from one session to the next

;; EVERY SEARCH IS REMEMBERED in its tab, with its query and its time, newest
;; first: `C-c C-h' lists them, `M-p' and `M-n' step back and forward, and
;; one put back in the form is searched again with Search.  AND THE TABS OPEN
;; ARE KEPT, each with its query, its history and its name, in a file written
;; after every search and when Emacs exits -- after every search, a crash
;; losing nothing -- and the first search tab of the next session offers to
;; reopen them.  Their searches are not run again by themselves: several Perl
;; searches at once would be slow, and one Search runs a tab again.

(defcustom classicist-search-tab-history-length 50
  "How many searches each search tab remembers."
  :type 'integer
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-keep t
  "Whether the search tabs open are kept for the next session.
Each with its query, its history and its name, in `classicist-search-tab-file\\='."
  :type 'boolean
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-restore 'ask
  "Whether the first search tab of a session reopens the last session\\='s.
t reopens them, `ask\\=' asks, nil leaves them kept and closed."
  :type '(choice (const :tag "Reopen them" t)
                 (const :tag "Ask first" ask)
                 (const :tag "Do not" nil))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-file
  (locate-user-emacs-file "classicist/search-tabs.eld")
  "Where the search tabs are kept from one session to the next."
  :type 'file
  :group 'classicist-search-tab)

(defun classicist-search-tab--spec ()
  "This form\\='s query as a spec: what a saved search keeps, with the order of
its results and its authors."
  (classicist-search-tab--sync)
  (list :corpus (classicist-search-tab--get :corpus)
        :context (classicist-search-tab--get :context)
        :count (classicist-search-tab--get :count)
        :order (classicist-search-tab--get :order)
        :authors (copy-tree (classicist-search-tab--get :authors))
        :rows (copy-tree (classicist-search-tab--get :rows))))

(defun classicist-search-tab--query-part (entry)
  "ENTRY of a history without what says when it was searched or how."
  (cl-loop for (key value) on entry by #'cddr
           unless (memq key '(:when :said)) append (list key value)))

(defun classicist-search-tab--history-with (entry history length)
  "HISTORY with ENTRY first, an earlier search of the same query dropped, and
no more than LENGTH searches."
  (seq-take (cons entry
                  (seq-remove (lambda (old)
                                (equal (classicist-search-tab--query-part old)
                                       (classicist-search-tab--query-part entry)))
                              history))
            length))

(defun classicist-search-tab--remember ()
  "Remember the search this form is about to run, and keep every tab."
  (let ((entry (append (classicist-search-tab--spec)
                       (list :said (classicist-search-tab--name)
                             :when (format-time-string "%F %R")))))
    (classicist-search-tab--put
     :history (classicist-search-tab--history-with
               entry (classicist-search-tab--get :history)
               classicist-search-tab-history-length))
    (classicist-search-tab--put :history-at nil)
    ;; ONCE THE SEARCH HAS STARTED, and not before it.
    (run-with-idle-timer 0.5 nil #'classicist-search-tab--keep-all)))

(defun classicist-search-tab--history-label (entry)
  "ENTRY of a history in a line: what was searched, and when."
  (format "%-40s %s" (or (plist-get entry :said) "?") (or (plist-get entry :when) "")))

(defun classicist-search-tab-history ()
  "Put a search this tab has run back into the form, chosen by name."
  (interactive)
  (let* ((history (classicist-search-tab--get :history))
         (labels (mapcar (lambda (e) (cons (classicist-search-tab--history-label e) e))
                         history)))
    (unless labels (user-error "No search run in this tab yet"))
    (classicist-search-tab--load-spec
     (cdr (assoc (completing-read "Search again: " labels nil t) labels)))))

(defun classicist-search-tab--history-step (step)
  "Put the search STEP back or forward in this tab\\='s history into the form."
  (let* ((history (classicist-search-tab--get :history))
         (at (classicist-search-tab--get :history-at))
         (next (if at (+ at step) (if (> step 0) 0 -1))))
    (cond ((null history) (user-error "No search run in this tab yet"))
          ((< next 0)
           (classicist-search-tab--put :history-at nil)
           (message "The newest search"))
          ((>= next (length history)) (message "The oldest search"))
          (t (classicist-search-tab--put :history-at next)
             (classicist-search-tab--load-spec (nth next history))
             (message "%s" (classicist-search-tab--history-label (nth next history)))))))

(defun classicist-search-tab-history-previous ()
  "Put the search before into the form."
  (interactive)
  (classicist-search-tab--history-step 1))

(defun classicist-search-tab-history-next ()
  "Put the search after into the form."
  (interactive)
  (classicist-search-tab--history-step -1))

(defun classicist-search-tab--write-kept (tabs file)
  "Write TABS, each (:name :spec :history), to FILE."
  (make-directory (file-name-directory file) t)
  (let ((coding-system-for-write 'utf-8)
        (print-length nil) (print-level nil) (print-escape-multibyte nil))
    (with-temp-file file
      (insert ";; The search tabs open when this was written, for the next session.\n")
      (prin1 tabs (current-buffer))
      (insert "\n"))))

(defun classicist-search-tab--read-kept (file)
  "The tabs kept in FILE, or nil."
  (when (file-readable-p file)
    (with-temp-buffer
      (let ((coding-system-for-read 'utf-8))
        (insert-file-contents file))
      (goto-char (point-min))
      (ignore-errors (read (current-buffer))))))

(defvar classicist-search-tab--restored nil
  "Whether the last session\\='s tabs have been offered this session, or a tab
opened without them.")

(defun classicist-search-tab--keep-all ()
  "Keep every search tab open, with its query, history and name, for the next
session.  For `kill-emacs-hook\\=', and after every search.

NOT WHERE NO SEARCH TAB WAS OPENED this session: the last one\\='s tabs, which
are offered by the first, have then not been, and writing none over them lost
them."
  (when (and classicist-search-tab-keep classicist-search-tab--restored)
    (let ((tabs (delq nil
                      (mapcar (lambda (form)
                                (when (buffer-live-p form)
                                  (with-current-buffer form
                                    (ignore-errors
                                      (list :name (classicist-search-tab--get :tab)
                                            :spec (classicist-search-tab--spec)
                                            :history (classicist-search-tab--get
                                                      :history))))))
                              classicist-search-tab--forms))))
      (ignore-errors
        (classicist-search-tab--write-kept tabs classicist-search-tab-file)))))

(add-hook 'kill-emacs-hook #'classicist-search-tab--keep-all)

(defun classicist-search-tab--restore ()
  "Reopen the tabs the last session kept, once a session and as asked.
Returns non-nil where it reopened any."
  (unless classicist-search-tab--restored
    (setq classicist-search-tab--restored t)
    (let ((tabs (and classicist-search-tab-restore
                     (classicist-search-tab--read-kept classicist-search-tab-file))))
      (when (and tabs
                 (or (eq classicist-search-tab-restore t)
                     (y-or-n-p (format "Reopen the %d search tab%s of the last session? "
                                       (length tabs) (if (cdr tabs) "s" "")))))
        (dolist (tab tabs)
          (classicist-search-tab t)
          (let ((form (classicist-search-tab--visible-form)))
            (when form
              (with-current-buffer form
                (classicist-search-tab--load-spec (plist-get tab :spec))
                (classicist-search-tab--put :history (plist-get tab :history))
                (when (plist-get tab :name)
                  (classicist-search-tab--rename-tab (plist-get tab :name)))))))
        t))))

;;;; Citations and export

;; A RESULT CITED AS A SCHOLAR CITES IT, `Pl. Soph. 237c1', by the suite's
;; own `classicist-reference-to-string' and the abbreviations the LSJ and
;; Lewis & Short use.  That wants the TLG's numbers for the author and the
;; work, which a result's header gives only the first time an author comes:
;; `Plato Phil. (c. 5-4 B.C.), Sophista (0059: 007)', and then `Plato Phil.,
;; Sophista'.  So the numbers are remembered by name as the headers are read,
;; in each results buffer, and every passage of the work has them.

(defvar diogenes--search-corpus)
(defvar diogenes-abbreviations)
(declare-function classicist-citation-abbreviation "classicist-citation"
                  (corpus author &optional work))

(defvar-local classicist-search-tab--numbers nil
  "In a results buffer: the TLG numbers of the works seen, by author and work.")

(defvar-local classicist-search-tab--numbers-read nil
  "In a results buffer: a marker, how far its headers have been read for
`classicist-search-tab--numbers\='.")

(defun classicist-search-tab--header-numbers (start)
  "The (AUTHOR-NUMBER . WORK-NUMBER) the header at START gives, or nil."
  (save-excursion
    (goto-char start)
    (skip-chars-forward " \t\n")
    (let ((line (buffer-substring-no-properties (point) (line-end-position))))
      (when (string-match "(\\([0-9]+\\): \\([0-9]+\\))\\'" line)
        (cons (match-string 1 line) (match-string 2 line))))))

(defun classicist-search-tab--numbers-at (start key)
  "The numbers of the work KEY whose passage begins at START, in this buffer.
From its own header where that is the full one; otherwise from the full
header of an earlier passage of the same work, the headers before START
being read once for it.

EACH HEADER ONCE FOR THEM ALL, and not once for each passage: a work whose
numbers are nowhere given had every header before it read again at each of
its passages, and the concordance of some thousands took most of a minute."
  (unless (hash-table-p classicist-search-tab--numbers)
    (setq classicist-search-tab--numbers (make-hash-table :test #'equal)))
  (let ((own (classicist-search-tab--header-numbers start)))
    (if own
        (puthash key own classicist-search-tab--numbers)
      (or (gethash key classicist-search-tab--numbers)
          (let ((read classicist-search-tab--numbers-read))
            (unless (markerp read)
              (setq read (copy-marker (point-min))
                    classicist-search-tab--numbers-read read))
            (dolist (entry (and (< read start)
                                (classicist-search-tab--entries read start)))
              (let ((work (classicist-search-tab--entry-work (car entry)))
                    (numbers (classicist-search-tab--header-numbers (car entry))))
                (when (and work numbers)
                  (puthash (car work) numbers classicist-search-tab--numbers))))
            (when (< read start) (set-marker read start))
            (gethash key classicist-search-tab--numbers))))))

(defun classicist-search-tab--results-corpus ()
  "The corpus this results buffer was searched in."
  (let ((form (classicist-search-tab--owner (current-buffer))))
    (or (and form (plist-get (buffer-local-value 'classicist-search-tab--state form)
                             :corpus))
        (and (local-variable-p 'diogenes--search-corpus) diogenes--search-corpus)
        "tlg")))

(defun classicist-search-tab--cite (corpus author work numbers place)
  "A passage of WORK by AUTHOR, the names as the header gives them, at PLACE.

THE DICTIONARIES\\=' ABBREVIATIONS WHERE THEY HAVE THEM, from NUMBERS: `Pl.
Soph. 237c1\\='; the author\\='s with the work\\='s title where they abbreviate the
author but not the work, `Pl., Sophista 237c1\\='; the names where they have
neither, `Plato, Sophista 237c1\\=', the author by the first word of the
TLG\\='s name."
  (let* ((pair (and numbers
                    (or (featurep 'classicist-citation)
                        (require 'classicist-citation nil t))
                    (progn (or (boundp 'diogenes-abbreviations)
                               (require 'diogenes-abbreviations nil t))
                           t)
                    (ignore-errors
                      (classicist-citation-abbreviation
                       corpus (car numbers) (cdr numbers)))))
         (author-abbrev (car pair))
         (work-abbrev (cdr pair))
         (name (car (split-string (or author "") " " t))))
    (string-trim
     (cond ((and author-abbrev work-abbrev)
            (format "%s %s %s" author-abbrev work-abbrev place))
           (author-abbrev (format "%s, %s %s" author-abbrev (or work "") place))
           (t (format "%s, %s %s" (or name "") (or work "") place))))))

(defun classicist-search-tab--entry-cite (start body)
  "The citation of the passage whose header runs from START to BODY."
  (or
   (get-text-property start 'classicist-search-tab-cite)
   (let* ((work (classicist-search-tab--entry-work start))
         (header (split-string (buffer-substring-no-properties start body)
                               "\n" t "[ \t]+"))
         (place (classicist-search-concordance--location
                 (or (car (last header)) ""))))
    (classicist-search-tab--cite
     (classicist-search-tab--results-corpus)
     (nth 1 work) (nth 2 work)
     (and work (classicist-search-tab--numbers-at start (car work)))
     place))))

(defun classicist-search-tab--entry-here ()
  "The passage at point, as (START . END), in results or the concordance."
  (let ((marker (get-text-property (point) 'classicist-concordance-entry)))
    (if marker
        (with-current-buffer (marker-buffer marker)
          (seq-find (lambda (e) (= (car e) marker))
                    (classicist-search-tab--entries marker (point-max))))
      (seq-find (lambda (e) (and (<= (car e) (point)) (< (point) (cdr e))))
                (classicist-search-tab--entries (point-min) (point-max))))))

;;;###autoload
(defun classicist-search-copy-citation ()
  "Copy the citation of the passage at point, as a scholar writes it.
In a search\\='s results or in its concordance: `Pl. Soph. 237c1\\='."
  (interactive)
  (let* ((marker (get-text-property (point) 'classicist-concordance-entry))
         (buffer (if marker (marker-buffer marker) (current-buffer)))
         (entry (classicist-search-tab--entry-here)))
    (unless entry (user-error "No passage here"))
    (with-current-buffer buffer
      (let* ((body (or (next-single-property-change (car entry) 'header nil
                                                    (cdr entry))
                       (cdr entry)))
             (cite (classicist-search-tab--entry-cite (car entry) body)))
        (kill-new cite)
        (message "Copied: %s" cite)))))

(defcustom classicist-search-export-latex-hit "\\emph{%s}"
  "How an export to LaTeX marks the matched words, as a `format\\=' string."
  :type 'string
  :group 'classicist-search-tab)

(defcustom classicist-search-export-latex-entry "\\item[%s] %s"
  "How an export to LaTeX writes a passage: the citation, then the text."
  :type 'string
  :group 'classicist-search-tab)

(defcustom classicist-search-export-latex-begin "\\begin{description}"
  "What an export to LaTeX writes before its passages."
  :type 'string
  :group 'classicist-search-tab)

(defcustom classicist-search-export-latex-end "\\end{description}"
  "What an export to LaTeX writes after its passages."
  :type 'string
  :group 'classicist-search-tab)

(defun classicist-search-tab--export-passages ()
  "The passages of these results that are shown and whole, as (CITE . TEXT).
TEXT is the passage on one line, its matched words carrying `match\\='."
  (let ((passages nil))
    (dolist (entry (classicist-search-tab--entries (point-min) (point-max)))
      (when (and (classicist-query--body-closed-p (cdr entry))
                 (not (seq-some (lambda (o) (overlay-get o 'classicist-search-tab-hidden))
                                (overlays-at (car entry)))))
        (let* ((body (or (next-single-property-change (car entry) 'header nil
                                                      (cdr entry))
                         (cdr entry)))
               (text (replace-regexp-in-string
                      "[ \t\n]*_+[ \t\n]*\\'" ""
                      (buffer-substring body (cdr entry)))))
          (push (cons (classicist-search-tab--entry-cite (car entry) body)
                      (classicist-search-concordance--flat text))
                passages))))
    (nreverse passages)))

(defun classicist-search-tab--latex-escape (text)
  "TEXT with LaTeX\\='s special characters escaped."
  (let ((case-fold-search nil))
    (replace-regexp-in-string
     "[\\\\{}$&#^_%~]"
     (lambda (c)
       (pcase c
         ("\\" "\\textbackslash{}") ("~" "\\textasciitilde{}")
         ("^" "\\textasciicircum{}") (_ (concat "\\" c))))
     text t t)))

(defun classicist-search-tab--marked (text mark escape)
  "TEXT with its matched runs wrapped by MARK, every run passed through ESCAPE."
  (let ((pos 0) (out ""))
    (while (< pos (length text))
      (let* ((matched (get-text-property pos 'match text))
             (next (or (next-single-property-change pos 'match text) (length text)))
             (run (funcall escape (substring-no-properties text pos next))))
        (setq out (concat out (if matched (format mark run) run))
              pos next)))
    out))

(defun classicist-search-tab--export-format (format passages title)
  "PASSAGES, as (CITE . TEXT), written in FORMAT under TITLE."
  (pcase format
    ("org"
     (concat (format "#+TITLE: %s\n#+DATE: %s\n\n" title (format-time-string "%F"))
             (mapconcat (lambda (p)
                          (format "- *%s* :: %s" (car p)
                                  (classicist-search-tab--marked
                                   (cdr p) "/%s/" #'identity)))
                        passages "\n")
             "\n"))
    ("latex"
     (concat (format "%% %s, %s\n" title (format-time-string "%F"))
             classicist-search-export-latex-begin "\n"
             (mapconcat (lambda (p)
                          (format classicist-search-export-latex-entry
                                  (classicist-search-tab--latex-escape (car p))
                                  (classicist-search-tab--marked
                                   (cdr p) classicist-search-export-latex-hit
                                   #'classicist-search-tab--latex-escape)))
                        passages "\n")
             "\n" classicist-search-export-latex-end "\n"))
    (_
     ;; A ROW TO A PASSAGE: the citation, the text, and the matched words.
     (let ((cell (lambda (s)
                   (concat "\"" (replace-regexp-in-string "\"" "\"\"" s) "\""))))
       (concat "citation,passage,matched\n"
               (mapconcat
                (lambda (p)
                  (mapconcat cell
                             (list (car p) (substring-no-properties (cdr p))
                                   (string-join
                                    (classicist-search-tab--matched-words (cdr p))
                                    " "))
                             ","))
                passages "\n")
               "\n")))))

(defun classicist-search-tab--matched-words (text)
  "The matched runs of TEXT, in order."
  (let ((pos 0) (runs nil))
    (while (setq pos (text-property-not-all pos (length text) 'match nil text))
      (let ((end (or (next-single-property-change pos 'match text) (length text))))
        (push (substring-no-properties text pos end) runs)
        (setq pos end)))
    (nreverse runs)))

;;;###autoload
(defun classicist-search-export (format)
  "Write the shown passages of this search to a file in FORMAT, and open it.
Org, LaTeX or CSV, each passage with its citation and its matched words
marked; what the forms panel or the authors pane hides is left out.  From a
search\\='s results or its concordance."
  (interactive (list (completing-read "Export as: " '("org" "latex" "csv") nil t
                                      nil nil "org")))
  (let* ((results (if (derived-mode-p 'classicist-search-concordance-mode)
                      classicist-search-concordance--source
                    (current-buffer)))
         (form (classicist-search-tab--owner results))
         (title (or (and form (plist-get (buffer-local-value
                                          'classicist-search-tab--state form)
                                         :tab))
                    (string-trim (buffer-name results) "[ *]+" "[ *]+")))
         (passages (with-current-buffer results
                     (classicist-search-tab--export-passages)))
         (extension (pcase format ("latex" "tex") (f f)))
         (file (read-file-name
                "Export to: " nil nil nil
                (concat (replace-regexp-in-string "[/\\:*?\"<>| ]+" "-" title)
                        "." extension))))
    (unless passages (user-error "No passage to export"))
    (let ((coding-system-for-write 'utf-8))
      (write-region (classicist-search-tab--export-format format passages title)
                    nil file))
    (display-buffer (find-file-noselect file))
    (message "%d passage%s written to %s" (length passages)
             (if (= (length passages) 1) "" "s") file)))

;;;; The concordance

;; ONE LINE PER HIT, the matched words aligned down the page: the citation in
;; the margin, the context before them right-aligned, the context after them,
;; line breaks joined and words broken across lines made whole.  A buffer of
;; its own, made from a results buffer and kept up as passages arrive; in a
;; search tab it takes the results window, and `C-c C-v' goes between them.
;; What the panel or the authors pane hides, it leaves out.  It reads the
;; `match' property, which the suite's marking and the base's own search both
;; set, so it serves any search's results.

(defcustom classicist-search-concordance-context 40
  "How many characters of context the concordance shows on each side of a hit."
  :type 'integer
  :group 'classicist-search-tab)

(defcustom classicist-search-concordance-margin 30
  "How many columns the citations of the concordance take."
  :type 'integer
  :group 'classicist-search-tab)

(defface classicist-search-concordance-cite '((t :inherit shadow))
  "The citation of a line of the concordance."
  :group 'classicist-search-tab)

(defvar-local classicist-search-concordance--source nil
  "The results buffer this concordance is made from.")
(put 'classicist-search-concordance--source 'permanent-local t)

(defvar-local classicist-search-concordance--records nil
  "The concordance\\='s hits in corpus order: (MARKER CITE LEFT HIT RIGHT).")

(defvar-local classicist-search-concordance--read-to nil
  "How far into the source the concordance has read, as a marker.")

(defvar-local classicist-search-concordance--order 'corpus
  "The order of the lines: `corpus', or by the word `after', the word
`before', or the `hit' itself.")

(defvar-local classicist-search-concordance--group nil
  "How the lines are grouped: nil, or by `form\\=', `author\\=' or `work\\='.")

(defvar-local classicist-search-concordance--folded nil
  "The headings of the groups folded, as their labels.")

(defvar-local classicist-search-concordance--works nil
  "Each record\\='s (KEY AUTHOR WORK), from its passage\\='s header, by record.")

(defvar-local classicist-search-concordance--whole nil
  "Whether the concordance shows its passages whole, not a line for each hit.")

(defvar-local classicist-search-concordance--by-size nil
  "Whether the groups come largest first, not in the order of their first line.")

(defvar-local classicist-search-concordance--ends nil
  "Where each record\\='s passage ends in the results, by record.
A POSITION AND NOT A MARKER: the results only grow at their end, and a marker
for each of thousands of passages would slow every insertion into them.")

(defvar-local classicist-search-concordance--drawn nil
  "When the concordance was last drawn, for drawing it less often as it grows.")

(defvar-local classicist-search-concordance--dates nil
  "Each author\\='s date as the TLG gives it, from the author\\='s first passage.")

(defconst classicist-search-concordance--groups
  '((nil . "") (form . " · grouped by form") (analysis . " · grouped by analysis")
    (author . " · grouped by author") (work . " · grouped by work")
    (date . " · grouped by date") (genre . " · grouped by genre"))
  "The groupings of the concordance, and how its header line says each.")

(defconst classicist-search-concordance--orders
  '((corpus . "in corpus order") (after . "by the word after")
    (before . "by the word before") (hit . "by the form found")
    (author . "by author") (work . "by work"))
  "The orders of the concordance, and how its header line says each.")

(defun classicist-search-concordance--flat (text)
  "TEXT on one line: words broken across lines whole, line breaks spaces."
  (let ((case-fold-search nil))
    (string-trim
     (replace-regexp-in-string
      "[ \t]*\n[ \t]*" " "
      (replace-regexp-in-string "-[ \t]*\n[ \t]*" "" text)))))

(defun classicist-search-concordance--location (line)
  "The place a header\\='s location LINE names, written as it is cited.
`Stephanus page 237, section c, line 1\\=' is 237c1, `Bekker page 25a, line
20\\=' 25a20, and `book 1, chapter 2, section 3\\=' 1.2.3: the values in
order, with a full stop between two numbers."
  (let ((result ""))
    (dolist (part (split-string line "," t "[ \t]+"))
      (let ((value (car (last (split-string part "[ \t]+" t)))))
        (when value
          (setq result
                (concat result
                        (if (and (string-match-p "[0-9]\\'" result)
                                 (string-match-p "\\`[0-9]" value))
                            "." "")
                        value)))))
    result))

(defun classicist-search-concordance--record (start end)
  "The hit of the passage from START to END, as (MARKER CITE LEFT HIT RIGHT).
Nil where nothing in it is marked.  The hit runs from the first marked word
of the body to the last."
  (let* ((body (or (next-single-property-change start 'header nil end) end))
         (first (text-property-not-all body end 'match nil)))
    (when first
      (let ((last first) (pos first))
        (while (setq pos (text-property-not-all pos end 'match nil))
          (setq pos (or (next-single-property-change pos 'match nil end) end)
                last pos))
        (let* ((cite (classicist-search-tab--entry-cite start body))
               (right (replace-regexp-in-string
                       "[ \t\n]*_+[ \t\n]*\\'" ""
                       (buffer-substring-no-properties last end))))
          (list (copy-marker start) cite
                (classicist-search-concordance--flat
                 (buffer-substring-no-properties body first))
                (classicist-search-concordance--flat
                 (buffer-substring-no-properties first last))
                (classicist-search-concordance--flat right)))))))

(defun classicist-search-concordance--records (start end separate)
  "The concordance\\='s lines for the passage from START to END.

SEPARATE, for a search of one element: a line for every word marked, each
with its own context, so that a passage holding two forms of a lemma is two
lines, as it is two occurrences.  Otherwise the one line of
`classicist-search-concordance--record\\=', from the first marked word to the
last, which for several elements is the point: the words found together.
A WORD BROKEN ACROSS A LINE, its pieces marked apart, is one occurrence."
  (if (not separate)
      (let ((record (classicist-search-concordance--record start end)))
        (and record (list record)))
    (let* ((body (or (next-single-property-change start 'header nil end) end))
           (pos body) (cite nil) (out nil))
      (while (setq pos (text-property-not-all pos end 'match nil))
        (let ((stop (or (next-single-property-change pos 'match nil end) end)))
          ;; THE PIECES OF ONE WORD: only a hyphen and the end of a line between.
          (let (next)
            (while (and (< stop end)
                        (setq next (text-property-not-all stop end 'match nil))
                        (string-match-p "\\`[-‐­]?[ \t]*\n[ \t]*\\'"
                                        (buffer-substring-no-properties stop next)))
              (setq stop (or (next-single-property-change next 'match nil end) end))))
          (unless cite (setq cite (classicist-search-tab--entry-cite start body)))
          (push (list (copy-marker start) cite
                      (classicist-search-concordance--flat
                       (buffer-substring-no-properties body pos))
                      (classicist-search-concordance--flat
                       (buffer-substring-no-properties pos stop))
                      (classicist-search-concordance--flat
                       (replace-regexp-in-string
                        "[ \t\n]*_+[ \t\n]*\\'" ""
                        (buffer-substring-no-properties stop end))))
                out)
          (setq pos stop)))
      (nreverse out))))

(defun classicist-search-concordance--separate-p (source)
  "Whether SOURCE\\='s concordance has a line for every word marked: where its
search has one element, or it belongs to no search tab."
  (let ((form (classicist-search-tab--owner source)))
    (or (not (buffer-live-p form))
        (<= (length (plist-get (buffer-local-value 'classicist-search-tab--state form)
                               :positive))
            1))))

(defun classicist-search-concordance--hidden-p (marker)
  "Whether the passage at MARKER is hidden in its results, by the panel or
the authors pane."
  (with-current-buffer (marker-buffer marker)
    (seq-some (lambda (o) (overlay-get o 'classicist-search-tab-hidden))
              (overlays-at marker))))

(defun classicist-search-concordance--read (buffer)
  "Add to concordance BUFFER the passages of its source that have arrived whole."
  (with-current-buffer buffer
    (let ((source classicist-search-concordance--source)
          ;; HOW FAR IT HAS READ, TAKEN HERE, in the concordance whose variable
          ;; it is: looked up in the results below, where it has no value, it
          ;; was always nothing, and every update read the results again from
          ;; the start, adding every line again -- three of each after three
          ;; updates, without end, and a concordance that grew until Emacs
          ;; spent all its time drawing it.
          (done classicist-search-concordance--read-to)
          (new nil))
      (when (buffer-live-p source)
        (with-current-buffer source
          (let* ((separate (classicist-search-concordance--separate-p source))
                 (works nil) (dates nil)
                 (from (if (and (markerp done) (eq (marker-buffer done) source))
                           (marker-position done)
                         (point-min)))
                 (read-to from))
            (dolist (entry (classicist-search-tab--entries from (point-max)))
              ;; ONLY A PASSAGE THAT HAS ARRIVED WHOLE: the last may still be
              ;; coming in.
              (when (classicist-query--body-closed-p (cdr entry))
                (let ((work (classicist-search-tab--entry-work (car entry)))
                      (date (classicist-search-tab--entry-date (car entry))))
                  (when (and work date) (push (cons (nth 1 work) date) dates))
                  (dolist (record (classicist-search-concordance--records
                                   (car entry) (cdr entry) separate))
                    (push record new)
                    (push (list record work (cdr entry)) works)))
                (setq read-to (cdr entry))))
            (with-current-buffer buffer
              (unless classicist-search-concordance--works
                (setq classicist-search-concordance--works
                      (make-hash-table :test #'eq)))
              (unless classicist-search-concordance--ends
                (setq classicist-search-concordance--ends
                      (make-hash-table :test #'eq)))
              (dolist (entry works)
                (puthash (car entry) (nth 1 entry) classicist-search-concordance--works)
                (puthash (car entry) (nth 2 entry) classicist-search-concordance--ends))
              (unless classicist-search-concordance--dates
                (setq classicist-search-concordance--dates
                      (make-hash-table :test #'equal)))
              (dolist (pair dates)
                (puthash (car pair) (cdr pair) classicist-search-concordance--dates))
              ;; THE OLD MARKER LET GO, or one would be left in the results
              ;; for every update, slowing every insertion into them.
              (when (markerp done) (set-marker done nil))
              ;; IN THE RESULTS, which `set-marker' takes as its third
              ;; argument: `copy-marker' takes an insertion type there, and
              ;; `(copy-marker read-to source)' made the marker in the
              ;; concordance, where the next reading rightly distrusted it and
              ;; started again from the top.
              (setq classicist-search-concordance--read-to
                    (set-marker (make-marker) read-to source))))))
      (setq classicist-search-concordance--records
            (append classicist-search-concordance--records (nreverse new))))))

(defun classicist-search-concordance--language ()
  "The language of the concordance in this buffer."
  (let ((language (bound-and-true-p diogenes--search-language)))
    (if (member language '("latin" "arabic")) language "greek")))

(defvar-local classicist-search-concordance--fitted nil
  "What of each line in Arabic stands before the word found, once measured.")

(defvar-local classicist-search-concordance--letter nil
  "How wide a letter of a line in Arabic is as a rule, in pixels.")

(defun classicist-search-concordance--fit (right width measure)
  "RIGHT, what follows a word found, and the space that puts it beside the word.
As (SHOWN . SPACE), no wider than WIDTH characters, by the function MEASURE."
  (let* ((cut (lambda (text) (replace-regexp-in-string " [^ ]*\\'" "" text)))
         ;; NO WORD CUT, its letters being joined.
         (shown (if (<= (length right) width) right
                  (funcall cut (substring right 0 width))))
         (room (if (display-graphic-p) (* width (frame-char-width)) width))
         (taken (funcall measure shown)))
    (while (and (> taken room) (string-search " " shown))
      (setq shown (funcall cut shown) taken (funcall measure shown)))
    (cons shown (max 0 (- room taken)))))

(defun classicist-search-concordance--estimate (text)
  "About how many pixels TEXT takes, from how wide its letters are as a rule."
  (round (* (or classicist-search-concordance--letter
                (setq classicist-search-concordance--letter
                      (/ (float (string-pixel-width text)) (max 1 (length text)))))
            (length text))))

(defun classicist-search-concordance--spaced (fitted)
  "FITTED, of `classicist-search-concordance--fit\\=', as it is written."
  (concat (if (display-graphic-p)
              (propertize " " 'display `(space :width (,(cdr fitted))))
            (make-string (cdr fitted) ?\s))
          (car fitted)))

(defun classicist-search-concordance--right-to-left (left hit right width)
  "LEFT, HIT and RIGHT as a line of WIDTH, for a script written from the right.
The word found is in one column, what comes before it on its right and what
follows on its left.

ON A SCREEN THAT HAS TO BE MEASURED, which takes longer than all the rest: an
estimate puts the line about where it belongs, and it is measured when it is
seen; see `classicist-search-concordance--measure-shown\\='."
  (let* ((table (or classicist-search-concordance--fitted
                    (setq classicist-search-concordance--fitted
                          (make-hash-table :test #'equal))))
         (known (or (gethash right table)
                    (unless (display-graphic-p)
                      (puthash right (classicist-search-concordance--fit
                                      right width #'string-width)
                               table))))
         (after (classicist-search-concordance--spaced
                 (or known (classicist-search-concordance--fit
                            right width #'classicist-search-concordance--estimate))))
         (left (if (<= (length left) width) left
                 (replace-regexp-in-string
                  "\\`[^ ]* " "" (substring left (- (length left) width)))))
         (mark "\u200e"))
    (concat mark
            (if known after
              (propertize after 'classicist-concordance-fit (cons right width)))
            " " mark (propertize hit 'face 'match) mark " " left mark "\n")))

(defun classicist-search-concordance--measure-shown (buffer)
  "Put the lines in Arabic that are on screen of concordance BUFFER in place."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (dolist (window (get-buffer-window-list buffer nil 'visible))
        (let* ((inhibit-read-only t) (at (window-start window))
               (end (copy-marker (min (point-max) (window-end window t)))))
          (save-excursion
            (while (and (setq at (text-property-not-all
                                  at end 'classicist-concordance-fit nil))
                        (< at end))
              (pcase-let* ((`(,right . ,width)
                            (get-text-property at 'classicist-concordance-fit))
                           (stop (next-single-property-change
                                  at 'classicist-concordance-fit nil (point-max)))
                           (kept (cl-loop for (key value) on (text-properties-at at)
                                          by #'cddr
                                          unless (memq key '(classicist-concordance-fit
                                                             display))
                                          append (list key value)))
                           (fitted (or (gethash right classicist-search-concordance--fitted)
                                       (puthash right
                                                (classicist-search-concordance--fit
                                                 right width #'string-pixel-width)
                                                classicist-search-concordance--fitted))))
                (goto-char at)
                (delete-region at stop)
                (insert (classicist-search-concordance--spaced fitted))
                (add-text-properties at (point) kept)
                (setq at (point)))))
          (set-marker end nil))))))

(defun classicist-search-concordance--scrolled (window &rest _)
  "Measure what has come on screen in WINDOW, once it is there."
  (let ((buffer (window-buffer window)))
    (classicist-search-tab--when-idle
     (list 'measure buffer)
     (lambda () (classicist-search-concordance--measure-shown buffer)))))

(defun classicist-search-concordance--cite-in (cite width)
  "CITE in WIDTH columns; where it is cut, the place at its end is kept."
  (let ((place (get-text-property 0 'classicist-search-tab-place cite)))
    (if (or (null place) (<= (string-width cite) width)
            (> (+ 8 (string-width place)) width))
        (truncate-string-to-width cite width nil ?\s "…")
      (let ((before (truncate-string-to-width
                     (string-remove-suffix place cite)
                     (- width (string-width place) 1) nil nil "…")))
        (truncate-string-to-width (concat before " " place) width nil ?\s)))))

(defun classicist-search-concordance--key (record)
  "The sort key of RECORD in the concordance\\='s order, folded."
  (let ((lang (classicist-search-concordance--language)))
    (classicist-query--fold
     (pcase classicist-search-concordance--order
       ('after (or (car (split-string (nth 4 record) "[ \t]+" t)) ""))
       ('before (or (car (last (split-string (nth 2 record) "[ \t]+" t))) ""))
       ('hit (nth 3 record))
       ('author (let ((work (and classicist-search-concordance--works
                                 (gethash record classicist-search-concordance--works))))
                  (or (nth 1 work) "")))
       ('work (let ((work (and classicist-search-concordance--works
                               (gethash record classicist-search-concordance--works))))
                (if work (concat (nth 1 work) " " (nth 2 work)) "")))
       (_ ""))
     lang)))

(defun classicist-search-tab--entry-date (start)
  "The author\\='s date in the header beginning at START, as the TLG gives it.
Only an author\\='s first passage has it, `Homerus Epic. (c. 8 B.C.), Ilias\\=';
nil elsewhere."
  (unless (get-text-property start 'classicist-search-tab-work)
   (save-excursion
    (goto-char start)
    (skip-chars-forward " \t\n")
    (let ((line (buffer-substring-no-properties (point) (line-end-position))))
      (and (string-match "\\`.*? (\\([^()]*\\)), " line)
           (match-string 1 line))))))

(defun classicist-search-concordance--epithet (author)
  "AUTHOR\\='s epithet in the TLG\\='s canon, `Epic.\\=' in `Homerus Epic.\\=';
`Biogr. et Phil.\\=' where there are two."
  (if (and author
           (string-match " \\([[:upper:]][[:alpha:]]*\\.\\(?: et [[:upper:]][[:alpha:]]*\\.\\)*\\)\\'"
                         author))
      (match-string 1 author)
    "(no epithet)"))

(defun classicist-search-concordance--analysis-context ()
  "What grouping by analysis needs, as (MAP LANG DIMS), or nil.
MAP the search\\='s lemma\\='s forms and parses, from the table the forms panel
groups by; DIMS the features the panel groups by, or all of them where the
panel shows forms."
  (let* ((form (and (buffer-live-p classicist-search-concordance--source)
                    (classicist-search-tab--owner classicist-search-concordance--source)))
         (state (and (buffer-live-p form)
                     (buffer-local-value 'classicist-search-tab--state form)))
         (row (and state
                   (seq-find (lambda (r) (eq (plist-get r :kind) 'lemma))
                             (mapcar (lambda (i) (nth i (plist-get state :rows)))
                                     (plist-get state :positive))))))
    (when row
      (let ((lang (with-current-buffer form (classicist-search-tab--language))))
        (list (car (classicist-search-tab--lemma-analyses (plist-get row :value) lang))
              lang
              (or (classicist-search-tab--group-dims state)
                  (mapcar #'car classicist-search-tab--features)))))))

(defun classicist-search-concordance--group-label (record &optional context)
  "RECORD\\='s group under the concordance\\='s grouping, as its heading says it.
A list of labels for an analysis, a form with several being in each group;
CONTEXT is `classicist-search-concordance--analysis-context\\='."
  (let ((work (and classicist-search-concordance--works
                   (gethash record classicist-search-concordance--works))))
    (pcase classicist-search-concordance--group
      ('form (nth 3 record))
      ('author (or (nth 1 work) "(unknown)"))
      ('work (if work (format "%s, %s" (nth 1 work) (nth 2 work)) "(unknown)"))
      ('date (or (and work classicist-search-concordance--dates
                      (gethash (nth 1 work) classicist-search-concordance--dates))
                 "(undated)"))
      ('genre (classicist-search-concordance--epithet (nth 1 work)))
      ('analysis
       (pcase-let* ((`(,map ,lang ,dims) context)
                    (key (and map (classicist-query--fold
                                   (classicist-query--as-typed (nth 3 record) lang)
                                   lang)))
                    (parses (and key (cdr (gethash key map)))))
         (or (seq-uniq (mapcar (lambda (parse)
                                 (classicist-search-tab--parse-label parse dims))
                               parses))
             (list "(no analysis)"))))
      (_ nil))))

(defun classicist-search-concordance--grouped (records)
  "RECORDS in groups, as ((LABEL . RECORDS) ...): each in the order of its
first record, a form\\='s group under its first spelling, the folded form
deciding which records are one form."
  (let ((lang (classicist-search-concordance--language))
        (context (and (eq classicist-search-concordance--group 'analysis)
                      (classicist-search-concordance--analysis-context)))
        (groups nil) (index (make-hash-table :test #'equal)))
    (dolist (record records)
      ;; A LIST OF LABELS, for a hit with several analyses: under each.
      (let ((labels (classicist-search-concordance--group-label record context)))
        (dolist (label (if (listp labels) labels (list labels)))
          (let* ((key (if (eq classicist-search-concordance--group 'form)
                          (classicist-query--fold label lang)
                        label))
                 (group (gethash key index)))
            (if group
                (setcdr group (cons record (cdr group)))
              (setq group (list label record))
              (puthash key group index)
              (push group groups))))))
    (let ((groups (mapcar (lambda (group) (cons (car group) (nreverse (cdr group))))
                          (nreverse groups))))
      ;; LARGEST FIRST where asked, ties in the order of their first line.
      (if classicist-search-concordance--by-size
          (sort groups (lambda (a b) (> (length (cdr a)) (length (cdr b)))))
        groups))))

(defun classicist-search-concordance--passages (records)
  "RECORDS as the concordance shows its passages whole: each passage once,
at its first line, unless the lines are grouped by form, where a passage
holding two forms belongs under each."
  (if (eq classicist-search-concordance--group 'form)
      records
    (let ((seen (make-hash-table :test #'equal)) (out nil))
      (dolist (record records)
        (let ((at (marker-position (car record))))
          (unless (gethash at seen)
            (puthash at t seen)
            (push record out))))
      (nreverse out))))

(defun classicist-search-concordance-whole ()
  "Show the concordance\\='s passages whole, in its order and groups, or its lines."
  (interactive)
  (setq classicist-search-concordance--whole (not classicist-search-concordance--whole))
  (classicist-search-concordance--render (current-buffer)))

(defun classicist-search-concordance-by-size ()
  "Put the concordance\\='s groups largest first.
Again, back in the order of their first lines."
  (interactive)
  (setq classicist-search-concordance--by-size (not classicist-search-concordance--by-size))
  (classicist-search-concordance--render (current-buffer)))

(defun classicist-search-concordance--group-symbol (label)
  "The invisibility of the group whose heading is LABEL."
  (intern (concat "classicist-concordance-group:" label)))

(defun classicist-search-concordance-group ()
  "Group the concordance\\='s lines next way: by form, by author, by work, or not."
  (interactive)
  (let* ((groupings (mapcar #'car classicist-search-concordance--groups))
         (next (or (cadr (memq classicist-search-concordance--group groupings))
                   (car groupings))))
    (setq classicist-search-concordance--group next)
    (classicist-search-concordance--render (current-buffer))))

(defun classicist-search-concordance-fold ()
  "Fold or unfold the group whose heading is at point."
  (interactive)
  (let ((label (get-text-property (point) 'classicist-concordance-heading)))
    (if (not label)
        (message "Not on a group's heading")
      (setq classicist-search-concordance--folded
            (if (member label classicist-search-concordance--folded)
                (delete label classicist-search-concordance--folded)
              (cons label classicist-search-concordance--folded)))
      (classicist-search-concordance--render (current-buffer)))))

(defun classicist-search-concordance--render (buffer)
  "Draw concordance BUFFER from its records, in its order."
  (with-current-buffer buffer
    (let* ((inhibit-read-only t)
           (line (line-number-at-pos))
           ;; THE WINDOW'S FIRST LINE KEPT, so that a redraw while the search
           ;; runs does not move what one is reading.
           (window (get-buffer-window buffer t))
           (top (and window (with-current-buffer buffer
                              (line-number-at-pos (window-start window)))))
           (width classicist-search-concordance-context)
           (shown (seq-remove (lambda (r) (classicist-search-concordance--hidden-p
                                           (car r)))
                              classicist-search-concordance--records))
           (shown (if (eq classicist-search-concordance--order 'corpus)
                      shown
                    (seq-sort-by #'classicist-search-concordance--key
                                 #'string< shown))))
      (erase-buffer)
      (setq buffer-invisibility-spec
            (mapcar (lambda (label)
                      (cons (classicist-search-concordance--group-symbol label) t))
                    classicist-search-concordance--folded))
      (dolist (group (if classicist-search-concordance--group
                         (classicist-search-concordance--grouped shown)
                       (list (cons nil shown))))
       (when (car group)
         (let ((folded (member (car group) classicist-search-concordance--folded)))
           (insert (propertize (format "%s %s  (%d)\n" (if folded "▸" "▾")
                                       (car group) (length (cdr group)))
                               'face 'classicist-search-tab-heading
                               'classicist-concordance-heading (car group)
                               'help-echo "TAB: fold or unfold this group"))))
       (if classicist-search-concordance--whole
           ;; THE PASSAGE WHOLE, copied from the results with its marks and
           ;; its header, pointing back to them as a line does.
           (dolist (record (classicist-search-concordance--passages (cdr group)))
             (let ((marker (car record))
                   (end (and classicist-search-concordance--ends
                             (gethash record classicist-search-concordance--ends)))
                   (start (point)))
               (when (and end (buffer-live-p (marker-buffer marker)))
                 (insert (with-current-buffer (marker-buffer marker)
                           (buffer-substring marker (min end (point-max)))))
                 (put-text-property start (point) 'classicist-concordance-entry marker)
                 (when (car group)
                   (put-text-property start (point) 'invisible
                                      (classicist-search-concordance--group-symbol (car group)))))))
       (dolist (record (cdr group))
        (pcase-let ((`(,marker ,cite ,left ,hit ,right) record))
          (let ((start (point))
                (rtl (equal "arabic" (classicist-search-concordance--language)))
                (all (list left hit right width))
                (left (if (> (length left) width)
                          (substring left (- (length left) width)) left))
                (right (if (> (length right) width) (substring right 0 width) right)))
            (insert (propertize (classicist-search-concordance--cite-in
                                 cite classicist-search-concordance-margin)
                                'face 'classicist-search-concordance-cite
                                'mouse-face (if (facep 'classicist-search-header-hover)
                                                'classicist-search-header-hover
                                              'highlight)
                                'help-echo "mouse-1 or RET: open this passage"
                                'classicist-concordance-cite t)
                    "  "
                    (if rtl
                        (apply #'classicist-search-concordance--right-to-left all)
                      (concat
                       (make-string (max 0 (- width (string-width left))) ?\s)
                       left " "
                       (propertize hit 'face 'match)
                       " " right "\n")))
            (put-text-property start (point) 'classicist-concordance-entry marker)
            (when (car group)
              (put-text-property start (point) 'invisible
                                 (classicist-search-concordance--group-symbol (car group)))))))))
      (setq classicist-search-concordance--drawn (float-time))
      (when (and window (equal "arabic" (classicist-search-concordance--language)))
        (add-hook 'window-scroll-functions
                  #'classicist-search-concordance--scrolled nil t)
        (classicist-search-concordance--scrolled window))
      (setq header-line-format
            (propertize
             (format " Concordance · %d hit%s · %s%s%s%s   s order · G group · n by size · p %s · TAB fold · w cite · x export · RET open · C-c C-v results"
                     (length shown) (if (= (length shown) 1) "" "s")
                     (alist-get classicist-search-concordance--order
                                classicist-search-concordance--orders)
                     (alist-get classicist-search-concordance--group
                                classicist-search-concordance--groups)
                     (if (and classicist-search-concordance--group
                              classicist-search-concordance--by-size)
                         ", largest first" "")
                     (if classicist-search-concordance--whole " · whole passages" "")
                     (if classicist-search-concordance--whole "lines" "passages"))
             'face 'shadow))
      (goto-char (point-min))
      (forward-line (1- line))
      (when (and window top)
        (set-window-start window (save-excursion (goto-char (point-min))
                                                 (forward-line (1- top))
                                                 (point))
                          t)
        (set-window-point window (point))))))

(defun classicist-search-concordance--update (form &optional whole)
  "Bring FORM\\='s concordance up to date: new passages read, and drawn again
WHOLE where what is hidden has changed."
  (let ((buffer (plist-get (buffer-local-value 'classicist-search-tab--state form)
                           :concordance)))
    (when (buffer-live-p buffer)
      (let ((before (length (buffer-local-value
                             'classicist-search-concordance--records buffer))))
        (classicist-search-concordance--read buffer)
        (let ((after (length (buffer-local-value
                              'classicist-search-concordance--records buffer)))
              (searching (plist-get (buffer-local-value 'classicist-search-tab--state form)
                                    :searching))
              (drawn (or (buffer-local-value 'classicist-search-concordance--drawn buffer) 0)))
          ;; LESS OFTEN AS IT GROWS while the search runs, as the forms panel
          ;; is: a concordance of whole passages, redrawn at every count, would
          ;; hold Emacs as the panel did.  At once where what is hidden has
          ;; changed, and always when the search has ended.
          (cond
           ;; WHAT THE READER DID, and the end of the search: at once.
           ((or whole (and (/= before after) (not searching)))
            (classicist-search-concordance--render buffer))
           ;; NEW PASSAGES WHILE THE SEARCH RUNS: when the reader pauses.
           ((and (/= before after)
                 (>= (- (float-time) drawn)
                     (cond ((< after 1000) 1) ((< after 10000) 3) (t 5))))
            (with-current-buffer buffer
              (setq classicist-search-concordance--drawn (float-time)))
            (classicist-search-tab--when-idle
             (list 'concordance buffer)
             (lambda () (when (buffer-live-p buffer)
                          (classicist-search-concordance--render buffer)))))))))))

(defvar-keymap classicist-search-concordance-mode-map
  :doc "The concordance of a search\\='s results."
  :parent special-mode-map
  "RET" #'classicist-search-concordance-open
  "<mouse-1>" #'classicist-search-concordance-click
  "s" #'classicist-search-concordance-order
  "G" #'classicist-search-concordance-group
  "p" #'classicist-search-concordance-whole
  "n" #'classicist-search-concordance-by-size
  "TAB" #'classicist-search-concordance-fold
  "g" #'classicist-search-concordance-refresh
  "w" #'classicist-search-copy-citation
  "C-c C-w" #'classicist-search-copy-citation
  "x" #'classicist-search-export
  "C-c C-x" #'classicist-search-export
  "C-c C-g" #'classicist-search-tab-stop-or-resume
  "C-c C-v" #'classicist-search-concordance-passages)

(define-derived-mode classicist-search-concordance-mode special-mode "Concordance"
  "The hits of a search, one to a line, the matched words aligned.
\\{classicist-search-concordance-mode-map}"
  (setq-local truncate-lines t)
  (setq-local transient-display-buffer-action
              classicist-search-tab--transient-action)
  (classicist-search-tab-nav-mode 1))

(defun classicist-search-concordance-open ()
  "Open the passage of the line at point, as its title in the results would."
  (interactive)
  (let ((marker (get-text-property (point) 'classicist-concordance-entry)))
    ;; ON A GROUP'S HEADING: fold it, there being no passage to open.
    (if (get-text-property (point) 'classicist-concordance-heading)
        (classicist-search-concordance-fold)
    (unless (and marker (buffer-live-p (marker-buffer marker)))
      (user-error "No passage on this line"))
    (with-current-buffer (marker-buffer marker)
      (goto-char marker)
      (let ((open (classicist-search-tab--engine
                   :open (classicist-search-tab--results-corpus))))
        (cond (open (funcall open))
              ((fboundp 'classicist-search-browse-passage)
               (call-interactively #'classicist-search-browse-passage))
              (t (call-interactively #'diogenes-search-browse-passage))))))))

(defun classicist-search-concordance-click (event)
  "Open the passage on a click on a citation; look a word up on a click on it."
  (interactive "e")
  (mouse-set-point event)
  (cond ((get-text-property (point) 'classicist-concordance-cite)
         (classicist-search-concordance-open))
        ((equal "arabic" (classicist-search-concordance--language))
         (when-let* ((click (classicist-search-tab--engine
                             :click (classicist-search-tab--results-corpus))))
           (funcall click)))
        ((and (thing-at-point 'word) (fboundp 'classicist-lookup-at-point))
         (classicist-lookup-at-point))))

(defun classicist-search-concordance-order ()
  "Put the concordance in its next order."
  (interactive)
  (let* ((orders (mapcar #'car classicist-search-concordance--orders))
         (next (or (cadr (memq classicist-search-concordance--order orders))
                   (car orders))))
    (setq classicist-search-concordance--order next)
    (classicist-search-concordance--render (current-buffer))))

(defun classicist-search-concordance-refresh ()
  "Read the passages that have arrived since, and draw the concordance again."
  (interactive)
  (classicist-search-concordance--read (current-buffer))
  (classicist-search-concordance--render (current-buffer)))

(defun classicist-search-concordance-passages ()
  "Show the passages the concordance was made from, in its window."
  (interactive)
  (let ((source classicist-search-concordance--source))
    (unless (buffer-live-p source) (user-error "The results are gone"))
    (set-window-buffer (selected-window) source)))

;;;###autoload
(defun classicist-search-concordance ()
  "Show this search\\='s results as a concordance, one line to a hit.
In a search tab, in the results window; `C-c C-v\\=' goes back."
  (interactive)
  (if (derived-mode-p 'classicist-search-concordance-mode)
      (classicist-search-concordance-passages)
    (classicist-search-concordance--show)))

(defun classicist-search-concordance--show ()
  "Make or bring up to date the concordance of the results in this buffer, and
show it in their window."
  (let* ((results (current-buffer))
         (form (classicist-search-tab--owner results))
         (state (and form (buffer-local-value 'classicist-search-tab--state form)))
         (buffer (and state (plist-get state :concordance))))
    (unless (and (buffer-live-p buffer)
                 (eq (buffer-local-value 'classicist-search-concordance--source
                                         buffer)
                     results))
      (setq buffer (generate-new-buffer
                    (format "*Concordance: %s*"
                            (string-trim (buffer-name results) "[ *]+" "[ *]+"))))
      (with-current-buffer buffer
        (classicist-search-concordance-mode)
        (setq classicist-search-concordance--source results)
        ;; THE LANGUAGE OF THE RESULTS, which a lookup from a line asks.
        (when (local-variable-p 'diogenes--search-language results)
          (setq-local diogenes--search-language
                      (buffer-local-value 'diogenes--search-language results))))
      (when form
        (with-current-buffer form (classicist-search-tab--put :concordance buffer))))
    (classicist-search-concordance--read buffer)
    (classicist-search-concordance--render buffer)
    (let ((window (get-buffer-window results)))
      (if (window-live-p window)
          (set-window-buffer window buffer)
        (pop-to-buffer buffer)))
    (when form (classicist-search-tab--dedicate form))))

;;;; The tab as a unit

;; THE TAB'S WINDOWS ARE ITS OWN.  What is opened from it -- a passage from a
;; result, a dictionary entry, a search started from the menu -- goes
;; elsewhere, where the suite's window layer arranges it as it always does,
;; and the form, the results and the two panes stay as they were.  Three
;; things do it, from the gentlest:
;;
;;  - The windows are softly dedicated, so `display-buffer' passes them over.
;;  - The window layer asks first (`classicist-display-redirect-functions'),
;;    and is told where else to put a buffer: see
;;    `classicist-search-tab-elsewhere'.
;;  - Whatever still lands in one of them -- shown by code that consults
;;    neither -- is moved out again, and the window gets its buffer back
;;    (`classicist-search-tab--guard').
;;
;; A buffer sent away remembers the search it came from, and `C-c C-b' or
;; the link in its header line goes back to it.

(defvar classicist-display-redirect-functions)
(defvar classicist-window-behaviour)
(declare-function classicist--display-action "classicist-windows" (kind))
(declare-function classicist--buffer-role "classicist-windows" (buffer))

(defcustom classicist-search-tab-elsewhere 'auto
  "Where a buffer opened from a search tab goes, so that the tab stays whole.

  `auto\\='         -- the default: a frame of its own where new buffers get
                     frames (`pop-up-frames\\=' on, or
                     `classicist-window-behaviour\\=' saying `frames\\='); a
                     Reading workspace where the search is in a workspace
                     (`classicist-search-tab-container\\='); a Reading tab
                     otherwise.
  `reading-tab\\='  -- always a tab named `classicist-search-tab-reading-name\\='.
  `workspace\\='    -- always a workspace of that name.
  `frame\\='        -- always a frame of its own, made once and reused.
  `previous-tab\\=' -- the tab used before the search tab.
  nil             -- nowhere in particular: the window layer decides, and
                     may use the tab\\='s own windows.

In the place chosen, the suite\\='s window layer arranges the buffer as it
always does: a dictionary entry beside the passage, companions below."
  :type '(choice (const :tag "As the window setup suggests" auto)
                 (const :tag "A Reading tab" reading-tab)
                 (const :tag "A Reading workspace" workspace)
                 (const :tag "A frame of its own" frame)
                 (const :tag "The previous tab" previous-tab)
                 (const :tag "Let the window layer decide" nil))
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-reading-name "Reading"
  "The name of the tab, or the frame, that what a search tab opens goes to."
  :type 'string
  :group 'classicist-search-tab)

(defcustom classicist-search-tab-exempt-buffers
  '("\\` " "\\`\\*Completions\\*" "\\`\\*Help\\*" "\\`\\*Backtrace\\*"
    "\\`\\*Warnings\\*" "\\`\\*Messages\\*" "\\`\\*transient\\*"
    "\\`\\*diogenes-edit-corpus\\*")
  "Buffers the guard lets into a search tab\\='s windows, as regexps on names.
They come and go -- completions, help, a backtrace -- and sending them to the
Reading tab would hide them from the reader who called for them."
  :type '(repeat regexp)
  :group 'classicist-search-tab)

(defun classicist-search-tab--transient-around (function &rest args)
  "Call FUNCTION with ARGS so that a menu opened from a search tab opens below it.

THE MENU SHOWS ITSELF FROM ITS OWN BUFFER, where a buffer-local
`transient-display-buffer-action\\=' in the tab\\='s buffers is not seen, and a
configuration such as Doom\\='s, which sets it globally to open below the
selected window, put it inside the tab -- under the form, in the middle
column.  So the action is bound around the display itself, and only where
the menu is opened from one of the tab\\='s windows; and every other rule for
that one display is overridden, a popup rule for the menu\\='s buffer among
them."
  (if (classicist-search-tab--owner (window-buffer (selected-window)))
      (let ((transient-display-buffer-action
             classicist-search-tab--transient-action)
            (display-buffer-overriding-action
             classicist-search-tab--transient-action))
        (apply function args))
    (apply function args)))

(with-eval-after-load 'transient
  ;; THE INTERNAL FUNCTION THAT DISPLAYS, where there is one; the public
  ;; entry point otherwise, which calls it.
  (advice-add (if (fboundp 'transient--show) 'transient--show 'transient-setup)
              :around #'classicist-search-tab--transient-around))

(defun classicist-search-tab--own-buffers (form)
  "The buffers that make FORM\\='s tab: the form, the panes, the results."
  (let ((state (buffer-local-value 'classicist-search-tab--state form)))
    (seq-filter #'buffer-live-p
                (list form (plist-get state :panel)
                      (plist-get state :authors-pane)
                      (plist-get state :results)
                      (plist-get state :concordance)
                      (plist-get state :placeholder)))))

(defun classicist-search-tab--owner (buffer)
  "The form whose tab BUFFER belongs to, or nil."
  (seq-find (lambda (form)
              (and (buffer-live-p form)
                   (memq buffer (classicist-search-tab--own-buffers form))))
            classicist-search-tab--forms))

(defun classicist-search-tab--dedicate (form)
  "Dedicate the windows of FORM\\='s tab softly to their buffers.
SOFTLY, so that `set-window-buffer\\=' can still put new results in the results
window, where a strong dedication would refuse it."
  (let ((own (classicist-search-tab--own-buffers form)))
    (dolist (window (window-list nil 'no-minibuf))
      (when (memq (window-buffer window) own)
        (set-window-dedicated-p window 'classicist-search-tab)))))

(defun classicist-search-tab--results-window (form)
  "The window FORM\\='s results go in, in the selected frame, or nil."
  (let ((results (plist-get (buffer-local-value 'classicist-search-tab--state form)
                            :results)))
    (or (and (buffer-live-p results) (get-buffer-window results))
        (let ((form-window (get-buffer-window form)))
          (and form-window (window-in-direction (classicist-search-tab--results-direction)
                                                form-window))))))

(defun classicist-search-tab--frames-p ()
  "Whether new buffers get frames of their own, as the reader has it set."
  (or pop-up-frames
      (and (boundp 'classicist-window-behaviour)
           (or (eq classicist-window-behaviour 'frames)
               (and (consp classicist-window-behaviour)
                    (rassq 'frames classicist-window-behaviour))))))

(defun classicist-search-tab--elsewhere-action (kind)
  "The `display-buffer\\=' action that sends a buffer of KIND out of a search tab."
  (let ((where (if (eq classicist-search-tab-elsewhere 'auto)
                   (cond ((classicist-search-tab--frames-p) 'frame)
                         ((classicist-search-tab--workspaces-p) 'workspace)
                         (t 'reading-tab))
                 classicist-search-tab-elsewhere)))
    (list (lambda (buffer alist)
            (classicist-search-tab--display-elsewhere buffer alist where kind)))))

(defun classicist-search-tab--layer-display (buffer kind)
  "Show BUFFER in the selected frame and tab as the window layer would.
Outside any overriding action, which is what sent it here, and without
frames, the place being already chosen."
  (let ((display-buffer-overriding-action '(nil . nil))
        (pop-up-frames nil))
    (display-buffer buffer (and (fboundp 'classicist--display-action)
                                (classicist--display-action kind)))))

(defun classicist-search-tab--display-elsewhere (buffer _alist where kind)
  "Show BUFFER of KIND in WHERE: `reading-tab\\=', `workspace\\=', `frame\\=' or
`previous-tab\\='."
  (let ((name classicist-search-tab-reading-name))
    (pcase where
      ('frame
       (let ((frame (seq-find (lambda (f) (frame-parameter f 'classicist-reading))
                              (frame-list))))
         (unless (frame-live-p frame)
           (setq frame (make-frame `((name . ,name) (classicist-reading . t)))))
         (select-frame-set-input-focus frame)
         (classicist-search-tab--layer-display buffer kind)))
      ('previous-tab
       (if (classicist-search-tab--workspaces-p)
           ;; NO RECENT WORKSPACE THAT BOTH PACKAGES NAME the same way: the
           ;; Reading workspace instead.
           (classicist-search-tab--display-elsewhere buffer nil 'workspace kind)
         (tab-bar-switch-to-recent-tab)
         (classicist-search-tab--layer-display buffer kind)))
      (_
       ;; A READING TAB, OR A READING WORKSPACE: `workspace' says the second,
       ;; and `reading-tab' the first, whatever the container.
       (let ((classicist-search-tab-container
              (if (eq where 'workspace) 'workspace 'tab))
             (made (not (classicist-search-tab--place-exists-p name))))
         (classicist-search-tab--place-select name)
         (when made
           ;; THE BUFFER ALONE in a new place, its window freed of the search
           ;; tab's dedication, which a cloned window would carry.
           (delete-other-windows)
           (set-window-dedicated-p (selected-window) nil)
           (set-window-buffer (selected-window) buffer)))
       (classicist-search-tab--layer-display buffer kind)))))

(defvar-local classicist-search-tab--origin nil
  "In a buffer opened from a search tab, where it came from:
\(FORM RESULTS POSITION).")
(put 'classicist-search-tab--origin 'permanent-local t)

(defun classicist-search-tab--remember-origin (buffer form)
  "Note in BUFFER that it was opened from FORM\\='s tab, and from where in it."
  (let* ((results (plist-get (buffer-local-value 'classicist-search-tab--state form)
                             :results))
         (position (and (eq (current-buffer) results) (point))))
    (with-current-buffer buffer
      (setq classicist-search-tab--origin (list form results position))
      (classicist-search-tab-origin-mode 1))))

(defun classicist-search-tab--redirect (buffer kind)
  "Where BUFFER of KIND goes, if a search tab is on screen and it is not the tab\\='s.
For `classicist-display-redirect-functions\\='."
  (let ((form (classicist-search-tab--visible-form)))
    (when (and form classicist-search-tab-elsewhere
               (not (memq buffer (classicist-search-tab--own-buffers form))))
      (if (and (classicist-search-tab--results-p buffer)
               (memq form classicist-search-tab--waiting))
          ;; THE TAB'S OWN NEW RESULTS: into its results window.
          (let ((window (classicist-search-tab--results-window form)))
            (and (window-live-p window)
                 (list (lambda (b alist)
                         (window--display-buffer b window 'reuse alist)))))
        (classicist-search-tab--remember-origin buffer form)
        (classicist-search-tab--elsewhere-action
         (or kind (and (fboundp 'classicist--buffer-role)
                       (classicist--buffer-role buffer))))))))

(with-eval-after-load 'classicist-windows
  (add-hook 'classicist-display-redirect-functions
            #'classicist-search-tab--redirect))

(defun classicist-search-tab--exempt-p (buffer)
  "Whether BUFFER may stand in a search tab\\='s window for a while."
  (seq-some (lambda (re) (string-match-p re (buffer-name buffer)))
            classicist-search-tab-exempt-buffers))

(defun classicist-search-tab--guard (frame)
  "Move out of FRAME\\='s search tab whatever has come into one of its windows.

A WINDOW OF THE TAB is one that showed one of the tab\\='s buffers just before
-- its previous buffer -- and now shows another, not the tab\\='s and not
exempt.  The window gets its buffer back, after this redisplay, and the
newcomer goes where `classicist-search-tab-elsewhere\\=' sends it.  The tab\\='s
own new results are not newcomers: they are adopted."
  (when classicist-search-tab-elsewhere
    (with-selected-frame frame
      (let ((form (classicist-search-tab--visible-form)))
        (dolist (window (and form (window-list frame 'no-minibuf)))
          (let* ((buffer (window-buffer window))
                 (previous (car (car (window-prev-buffers window))))
                 (owner (and (buffer-live-p previous)
                             (classicist-search-tab--owner previous))))
            (when (and owner
                       (not (classicist-search-tab--owner buffer))
                       (not (classicist-search-tab--exempt-p buffer))
                       (not (and (classicist-search-tab--results-p buffer)
                                 (memq owner classicist-search-tab--waiting))))
              (run-at-time 0 nil #'classicist-search-tab--evict
                           window previous buffer owner))))))))

(add-hook 'window-buffer-change-functions #'classicist-search-tab--guard)

(defun classicist-search-tab--evict (window previous intruder form)
  "Give WINDOW its buffer PREVIOUS back, and show INTRUDER elsewhere, from FORM."
  (when (and (window-live-p window) (buffer-live-p previous)
             (eq (window-buffer window) intruder))
    ;; A WINDOW SPLIT OFF ONE OF THE TAB'S has that buffer as its previous
    ;; one too, while the tab's window still shows it: closed, not filled
    ;; with a second copy of the form.
    (if (seq-some (lambda (w) (and (not (eq w window))
                                   (eq (window-buffer w) previous)))
                  (window-list (window-frame window) 'no-minibuf))
        (ignore-errors (delete-window window))
      (set-window-buffer window previous))
    (when (buffer-live-p intruder)
      (with-selected-window (if (window-live-p window) window
                              (or (get-buffer-window form) (selected-window)))
        (classicist-search-tab--remember-origin intruder form)
        (display-buffer intruder
                        (classicist-search-tab--elsewhere-action
                         (and (fboundp 'classicist--buffer-role)
                              (classicist--buffer-role intruder))))))))

(defvar-keymap classicist-search-tab-origin-mode-map
  :doc "In a buffer opened from a search tab: the way back."
  "C-c C-b" #'classicist-search-tab-back)

(define-minor-mode classicist-search-tab-origin-mode
  "In a buffer opened from a search tab: `C-c C-b\\=' goes back to it.
The header line begins with a link that does the same."
  :lighter nil
  (when classicist-search-tab-origin-mode
    (let ((link (propertize " ← Back to the search "
                            'face 'classicist-search-tab-button
                            'mouse-face 'custom-button-mouse
                            'help-echo "mouse-1, or C-c C-b: back to the search tab"
                            'keymap (let ((map (make-sparse-keymap)))
                                      (define-key map [header-line mouse-1]
                                                  #'classicist-search-tab-back)
                                      map))))
      (unless (and (consp header-line-format)
                   (equal (car header-line-format) link))
        (setq-local header-line-format
                    (list link (or header-line-format "")))))))

(defun classicist-search-tab-back ()
  "Go back to the search tab this buffer was opened from, at its result.

TO THE SEARCH WHERE IT IS ON SCREEN, in whatever frame: with frames of their
own, the search stands in the frame it was left in, and showing it again in
this one made a second copy of it.  Only where it is in no window is its tab
or workspace selected."
  (interactive)
  (pcase-let ((`(,form ,results ,position) classicist-search-tab--origin))
    (unless (buffer-live-p form)
      (user-error "The search this came from is gone"))
    (let ((window (get-buffer-window form t)))
      (if (window-live-p window)
          (progn
            (select-frame-set-input-focus (window-frame window))
            (select-window window))
        (classicist-search-tab--show-form form)))
    (when (and (buffer-live-p results) position)
      (let ((window (get-buffer-window results)))
        (when (window-live-p window)
          (select-window window)
          (goto-char position))))))

;;;; Diogenes' warnings

;; PERL'S COMPLAINTS GO TO A BUFFER NOBODY WATCHES, `*diogenes-warnings*'.
;; The results' header line says how many lines a search added to it, and a
;; click on that opens them -- elsewhere, as anything opened from the tab.

(defun classicist-search-tab--warnings-buffer ()
  "Diogenes\\=' warnings buffer, by either of the names it has had, or nil."
  (or (get-buffer "*diogenes-warnings*") (get-buffer " *diogenes-warnings*")))

(defcustom classicist-search-tab-warnings-ignore
  '("\\`>>ARRAY(0x[0-9a-f]+)\\'"
    "\\`Process diogenes-[a-z-]+ stderr finished\\'"
    "\\`WARNING: Diogenes found [0-9]+ extra instances? of "
    "\\`[ \t]*\\'")
  "Lines of Diogenes\\=' warnings that say nothing, as regexps, left out of the
count in a search\\='s header line.

The first is a debugging line Diogenes::Indexed prints on every search that
goes by the TLG\\='s index (`print STDERR \">>\", $self->{seen_author_list}\\=' in
do_word_search): the address of a list, and nothing wrong.  The second Emacs
writes when the process that reads the warnings ends.  The third is Diogenes
counting, work by work, the matches of a lemma\\='s one pattern against each
form\\='s entry in the index: a match given to the wrong form makes it find an
`extra instance\\=' of one.  Measured on Pindar: three such warnings with the
forms searched as one set and none with a pattern per form, and the same hits
both ways, every word marked on the same line."
  :type '(repeat regexp)
  :group 'classicist-search-tab)

(defun classicist-search-tab--warnings-size ()
  "Where Diogenes\\=' warnings buffer ends now, so that a search\\='s own can be
told from what was there before it."
  (let ((buffer (classicist-search-tab--warnings-buffer)))
    (if buffer (with-current-buffer buffer (point-max)) 1)))

(defun classicist-search-tab--warnings-since (start)
  "How many lines Diogenes has written to its warnings since START that say
something: not those `classicist-search-tab-warnings-ignore\\=' names."
  (let ((buffer (classicist-search-tab--warnings-buffer)))
    (if (not buffer)
        0
      (with-current-buffer buffer
        (let ((case-fold-search nil))
          (seq-count
           (lambda (line)
             (not (seq-some (lambda (re) (string-match-p re line))
                            classicist-search-tab-warnings-ignore)))
           (split-string (buffer-substring-no-properties
                          (min (max start (point-min)) (point-max)) (point-max))
                         "\n")))))))

(defun classicist-search-tab-show-warnings ()
  "Show Diogenes\\=' warnings, at the end, where this search\\='s are."
  (interactive)
  (let ((buffer (classicist-search-tab--warnings-buffer)))
    (if (not buffer)
        (message "Diogenes has reported nothing")
      (display-buffer buffer (classicist-search-tab--elsewhere-action nil))
      (with-current-buffer buffer (goto-char (point-max))))))

;;;; The forms panel

(defvar-keymap classicist-search-panel-mode-map
  :doc "The forms panel: the widgets' keys, and its own."
  :parent widget-keymap
  "SPC" #'classicist-search-tab-panel-toggle-line
  "g" #'classicist-search-tab-panel-group
  "u" #'classicist-search-tab-untick-shared)

(defun classicist-search-tab--panel-box (on action help)
  "A checkbox of the forms panel, as text: ☑ where ON, ☐ where not.
ACTION is called with the new state on a click, `RET\\=' or `SPC\\='.

TEXT AND NOT A WIDGET.  The panel is drawn whole at each count while a search
runs, and a widget made for each of several hundred forms was most of what
that cost; a button of text is an insertion like the rest of the line."
  (insert-text-button (if on "☑" "☐")
                      'action (lambda (_button) (funcall action (not on)))
                      'follow-link t
                      'face (if on 'default 'shadow)
                      'mouse-face 'highlight
                      'help-echo help
                      'classicist-panel-box t))

(defun classicist-search-tab-panel-toggle-line ()
  "Toggle the checkbox on this line of the forms panel."
  (interactive)
  (let ((button (next-button (line-beginning-position) t)))
    (if (and button (< (button-start button) (line-end-position))
             (button-get button 'classicist-panel-box))
        (button-activate button)
      (message "No form on this line"))))

(define-derived-mode classicist-search-panel-mode nil "Search forms"
  "The forms the results contain, with their counts.
No mode line, as in the form: its header line says what is counted."
  (setq-local truncate-lines t)
  (setq-local mode-line-format nil)
  (setq-local transient-display-buffer-action
              classicist-search-tab--transient-action)
  (classicist-search-tab-nav-mode 1))

(defcustom classicist-search-tab-panel-unfound 'show
  "Whether the forms panel shows a lemma\\='s forms that have not occurred.

`show\\=', the default: always shown, at 0 until they occur, so that those
still at 0 at the end are the forms the corpus searched does not contain.
`while-searching\\=': folded under one line while the search runs and
something has been counted, and shown at the start and at the end.
`fold\\=': always folded.  The line opens and closes them whichever is chosen.
The panel\\='s checkboxes are text, so drawing every form costs little."
  :type '(choice (const :tag "Folded while the search runs" while-searching)
                 (const :tag "Always shown" show)
                 (const :tag "Always folded" fold))
  :group 'classicist-search-tab)

(defun classicist-search-tab--unfound-folded-p (state)
  "Whether STATE\\='s panel folds the forms not found."
  (and (not (plist-get state :show-unfound))
       (pcase classicist-search-tab-panel-unfound
         ('show nil)
         ('fold t)
         (_ (and (plist-get state :searching) (plist-get state :counts) t)))))

(defun classicist-search-tab--panel-shown (forms state)
  "FORMS as STATE\\='s panel shows them: without those at 0 where it folds them."
  (if (classicist-search-tab--unfound-folded-p state)
      (seq-filter (lambda (entry) (> (nth 2 entry) 0)) forms)
    forms))

(defun classicist-search-tab--draw-unfound-line (form state forms)
  "The line under a lemma\\='s forms that opens or closes those not found."
  (let ((unfound (seq-count (lambda (entry) (= (nth 2 entry) 0)) forms))
        (folded (classicist-search-tab--unfound-folded-p state)))
    (when (and (> unfound 0)
               (or folded (plist-get state :show-unfound)))
      (widget-insert " ")
      (classicist-search-tab--button
       (if folded
           (format "%d form%s not found%s ▸" unfound (if (= unfound 1) "" "s")
                   (if (plist-get state :searching) " yet" ""))
         "▾ fold the forms not found")
       (lambda (_)
         (with-current-buffer form
           (classicist-search-tab--put :show-unfound (not (plist-get state :show-unfound))))
         (classicist-search-tab--refresh-panel form))
       (if folded "Show them" "Fold them"))
      (widget-insert "\n"))))

(defvar classicist-search-tab--pending (make-hash-table :test #'equal)
  "The redraws waiting for Emacs to be idle, by what they redraw.")

(defun classicist-search-tab--when-idle (key fn)
  "Call FN now if Emacs has been idle half a second, else once it has.
KEY names the redraw, so that one waiting is not asked for twice.

A REDRAW WHILE THE READER SCROLLS stopped the scrolling until it was done:
the concordance and the forms panel, redrawn every few seconds of a large
search, made it stutter.  Now they wait for a pause in the reader\\='s input,
and catch up then."
  (let ((idle (current-idle-time)))
    (if (and idle (>= (float-time idle) 0.5))
        (funcall fn)
      (unless (gethash key classicist-search-tab--pending)
        (puthash key
                 (run-with-idle-timer 0.5 nil
                                      (lambda ()
                                        (remhash key classicist-search-tab--pending)
                                        (funcall fn)))
                 classicist-search-tab--pending)))))

(defun classicist-search-tab--maybe-refresh-panel (form final)
  "Redraw FORM\\='s forms panel where it is needed: always when FINAL; else only
if the counts have changed since it was drawn, it is on screen, and it has
not been drawn for a time that grows with the results.

REDRAWN AT EVERY COUNT, the panel -- a widget for each of 365 forms of a
lemma -- held Emacs for most of each second of a large search, and scrolling
the results waited for it."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (panel (plist-get state :panel))
         (passages (or (plist-get state :passages) 0))
         (stamp (list passages (plist-get state :hidden)
                      (cl-loop for (_ . forms) in (plist-get state :counts)
                               sum (cl-loop for entry in forms sum (nth 2 entry)))))
         (gap (cond ((< passages 1000) 1) ((< passages 10000) 3) (t 5))))
    (when (or final
              (and (buffer-live-p panel)
                   (get-buffer-window panel t)
                   (not (equal stamp (plist-get state :panel-stamp)))
                   (>= (- (float-time) (or (plist-get state :panel-drawn) 0)) gap)))
      (with-current-buffer form
        (classicist-search-tab--put :panel-stamp stamp)
        (classicist-search-tab--put :panel-drawn (float-time)))
      ;; AT ONCE AT THE END; while the search runs, when the reader pauses.
      (if final
          (classicist-search-tab--refresh-panel form)
        (classicist-search-tab--when-idle
         (list 'panel form)
         (lambda () (when (buffer-live-p form)
                      (classicist-search-tab--refresh-panel form))))))))

(defun classicist-search-tab--panel-forms (counted searched)
  "COUNTED, the panel\\='s (KEY SHOWN COUNT) so far, with every form of SEARCHED,
\(KEY . SHOWN) pairs, not yet among them at 0.  The counted first, the most
frequent first; then the rest, by their Greek -- at the end of a search,
the forms the corpus does not have."
  (let ((seen (make-hash-table :test #'equal))
        (counted (sort (copy-sequence counted)
                       (lambda (a b) (> (nth 2 a) (nth 2 b))))))
    (dolist (entry counted) (puthash (car entry) t seen))
    (append counted
            (sort (delq nil (mapcar (lambda (pair)
                                      (unless (gethash (car pair) seen)
                                        (puthash (car pair) t seen)
                                        (list (car pair) (cdr pair) 0)))
                                    searched))
                  (lambda (a b) (string< (nth 1 a) (nth 1 b)))))))

(defun classicist-search-tab--refresh-panel (form)
  "Draw FORM\\='s forms panel from the counts so far.

THE COUNTS ALIGNED, with a bar each, scaled to the commonest form of the
element, so that the frequent forms stand out; a total under each element.
A lemma\\='s forms can be unticked, for `Search again\\='."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (panel (plist-get state :panel))
         (rows (plist-get state :rows))
         (positive (plist-get state :positive))
         (counts (plist-get state :counts))
         (passages (or (plist-get state :passages) 0))
         (hidden (or (plist-get state :hidden) 0))
         (searching (plist-get state :searching))
         (dims (classicist-search-tab--group-dims state))
         (lang (with-current-buffer form (classicist-search-tab--language))))
    (when (buffer-live-p panel)
      (with-current-buffer panel
        (let ((inhibit-read-only t)
              (line (line-number-at-pos)))
          (classicist-search-panel-mode)
          (erase-buffer)
          (remove-overlays)
          (setq classicist-search-tab--form form)
          (setq-local bidi-paragraph-direction 'left-to-right)
          (setq-local header-line-format
                      (propertize (format " Forms · %d passage%s%s%s"
                                          passages (if (= passages 1) "" "s")
                                          (if (> hidden 0)
                                              (format ", %d shown"
                                                      (- passages hidden))
                                            "")
                                          (if searching " so far" ""))
                                  'face 'shadow))
          (if (and (null counts)
                   (not (seq-some #'identity (plist-get state :searched-forms))))
              (widget-insert
               (propertize (if searching
                               "\n Counted as the passages arrive.\n"
                             "\n No forms marked.\n")
                           'face 'shadow))
            (widget-insert "\n")
            (unless (classicist-search-tab--engine :run (plist-get state :corpus))
              (classicist-search-tab--draw-panel-controls form state lang))
            (cl-loop
             for index in positive
             for element from 0
             for row = (nth index rows)
             for forms = (classicist-search-tab--panel-forms
                          (alist-get element counts)
                          (nth element (plist-get state :searched-forms)))
             for top = (if forms (max 1 (nth 2 (car forms))) 1)
             do
             (widget-insert (propertize (format " %s\n" (plist-get row :value))
                                        'face 'classicist-search-tab-heading))
             (if (and (eq (plist-get row :kind) 'lemma) dims)
                 (classicist-search-tab--draw-groups form index row forms lang)
             (dolist (form-entry (classicist-search-tab--panel-shown forms state))
               (pcase-let ((`(,key ,shown ,count) form-entry))
                 (if (memq (plist-get row :kind) '(lemma root))
                     (progn
                       (insert " ")
                       (classicist-search-tab--panel-box
                        (not (member key (plist-get row :exclude)))
                        (let ((key key) (index index))
                          (lambda (on)
                            (classicist-search-tab--toggle-form form index key on)))
                        "Show or hide this form's passages (RET, SPC)"))
                   (widget-insert "  "))
                 (widget-insert
                  (format " %s%5d %s\n"
                          (let* ((shown (truncate-string-to-width
                                        (concat shown
                                                ;; ONLY A FORM THAT HAS OCCURRED is
                                                ;; looked up for another lemma: at
                                                ;; a search's start every form is
                                                ;; at 0, and checking them all at
                                                ;; once was the first drawing's cost.
                                                (if (and (> count 0)
                                                         (classicist-search-tab--row-others
                                                          row key lang))
                                                    "‡" ""))
                                        10 nil ?\s))
                                (shown (if (not (equal lang "arabic")) shown
                                         ;; FROM THE LEFT again, in a column that
                                         ;; letters of any width leave straight.
                                         (concat (string-trim-right shown) "\u200e"
                                                 (propertize
                                                  " " 'display
                                                  '(space :align-to 14))))))
                            ;; GREY WHERE UNTICKED, OR NOT FOUND YET.
                            (if (or (member key (plist-get row :exclude))
                                    (= count 0))
                                (propertize shown 'face 'shadow)
                              shown))
                          count
                          ;; NO BAR FOR A FORM NOT FOUND.
                          (propertize (make-string (if (> count 0)
                                                       (max 1 (round (* 6.0 count)
                                                                     top))
                                                     0)
                                                   ?▇)
                                      'face 'classicist-search-tab-bar)))
                 ;; ‡ AND WHOSE ELSE IT IS, on the line below.
                 (let ((others (and (> count 0)
                                    (classicist-search-tab--row-others row key lang))))
                   (when others
                     (widget-insert
                      (propertize (classicist-search-tab--could-also-be
                                   others (max 16 (1- classicist-search-tab-panel-width)))
                                  'face 'shadow)))))))
             (unless (and (eq (plist-get row :kind) 'lemma) dims)
               (classicist-search-tab--draw-unfound-line form state forms))
             (widget-insert
              (propertize (format "      total %d\n\n"
                                  (apply #'+ (mapcar (lambda (e) (nth 2 e))
                                                     forms)))
                          'face 'shadow)))
            (widget-insert
             (propertize (if dims
                             (concat " Untick a group to hide its passages.\n"
                                     " A form with several analyses\n"
                                     " counts under each.\n")
                           " Untick a form to hide its passages.\n")
                         'face 'shadow)))
          (widget-setup)
          (goto-char (point-min))
          (forward-line (1- line)))))))

(defun classicist-search-tab--toggle-form (form index key on)
  "In FORM, show row INDEX\\='s form KEY again if ON, hide its passages if not.
At once, by filtering the results; no search."
  (when (buffer-live-p form)
    (with-current-buffer form
      (let* ((row (nth index (classicist-search-tab--get :rows)))
             (exclude (plist-get row :exclude)))
        (classicist-search-tab--set-row
         index :exclude (if on (delete key (copy-sequence exclude))
                          (cl-adjoin key exclude :test #'equal))))
      (let ((results (classicist-search-tab--get :results)))
        (classicist-search-tab--filter form results)
        (classicist-search-tab--results-header form results)
        (classicist-search-tab--refresh-panel form)))))

;;;; Analyses and homographs in the forms panel

;; THE FORMS BY THEIR ANALYSES, for a lemma: the counts summed by tense, mood,
;; case and the rest, from the parses the word list gives each form, so that
;; a reader sees that the hits are mostly aorist participles before reading
;; one.  A form with several analyses -- λέγει, active or middle -- counts
;; under each group it belongs to, which the panel says.
;;
;; AND THE FORMS SHARED WITH ANOTHER LEMMA, marked: ὦ is a form of εἰμί and
;; the interjection, and a search for εἰμί finds every vocative.  From the
;; analyses file, read through its index a block at a time, and kept; `u' in
;; the panel unticks every shared form at once.

(defcustom classicist-search-tab-panel-group "forms"
  "How the forms panel groups a lemma\\='s forms when a tab opens.
One of the names in `classicist-search-tab--groupings\\='."
  :type '(choice (const "forms") (const "tense") (const "mood") (const "voice")
                 (const "tense and mood") (const "case") (const "case and number")
                 (const "person and number") (const "gender"))
  :group 'classicist-search-tab)

(defconst classicist-search-tab--features
  '((tense "pres" "imperf" "fut" "aor" "perf" "plupf" "futperf")
    (mood "ind" "subj" "opt" "imperat" "inf" "part")
    (voice "act" "mid" "pass" "mp")
    (case "nom" "gen" "dat" "acc" "voc")
    (number "sg" "dual" "pl")
    (person "1st" "2nd" "3rd")
    (gender "masc" "fem" "neut"))
  "Morpheus\\='s values for each feature, as its parses write them.")

(defconst classicist-search-tab--groupings
  '(("forms") ("tense" tense) ("mood" mood) ("voice" voice)
    ("tense and mood" tense mood) ("case" case) ("case and number" case number)
    ("person and number" person number) ("gender" gender))
  "The ways the forms panel groups a lemma\\='s forms, and the features of each.")

(declare-function classicist--get-analyses-index "classicist-lookup" (lang))
(declare-function classicist--parse-analyses-record "classicist-morphology"
                  (encoded-str lang))
(declare-function classicist--lemma-of-field "classicist-morphology" (field))

(defvar classicist-search-tab--lemma-analyses (make-hash-table :test #'equal)
  "For each lemma and language: (MAP . RAWS), MAP from a form\\='s key to
\(BETA . PARSES), RAWS the lemma\\='s own entries\\=' raw lemmata.")

(defun classicist-search-tab--lemma-analyses (lemma lang)
  "LEMMA\\='s forms in LANG with their parses, by key, and its raw lemmata."
  (let ((cache-key (concat lang "\0" lemma)))
    (or (gethash cache-key classicist-search-tab--lemma-analyses)
        (let* ((entries (ignore-errors (classicist-query--entries lemma lang)))
               (map (make-hash-table :test #'equal)))
          (dolist (analysis (classicist-query--analyses entries))
            (let* ((form (car analysis))
                   (beta (if (and (string-match-p "[^[:ascii:]]" form)
                                  (fboundp 'diogenes--utf8-to-beta))
                             (diogenes--utf8-to-beta form)
                           form))
                   (key (classicist-query--fold
                         (classicist-query--as-typed form lang) lang))
                   (known (gethash key map)))
              (puthash key (cons beta (append (cdr known) (cdr analysis))) map)))
          (puthash cache-key (cons map (mapcar #'cadr entries))
                   classicist-search-tab--lemma-analyses)))))

(defun classicist-search-tab--parse-label (parse dims)
  "PARSE\\='s values for the features DIMS, as one label; `other\\=' for none."
  (let* ((text (if (listp parse) (string-join parse " ") (format "%s" parse)))
         (values (delq nil
                       (mapcar (lambda (dim)
                                 (seq-find (lambda (v)
                                             (string-match-p
                                              (concat "\\_<" (regexp-quote v) "\\_>")
                                              text))
                                           (alist-get dim classicist-search-tab--features)))
                               dims))))
    (if values (string-join values " ") "other")))

(defun classicist-search-tab--groups (forms map dims)
  "FORMS, the panel\\='s (KEY SHOWN COUNT), grouped by DIMS of their parses in MAP.
A list of (LABEL COUNT FORMS), the largest first.  A form with parses in
several groups counts in each."
  (let ((groups nil))
    (dolist (entry forms)
      (let* ((parses (cdr (gethash (car entry) map)))
             (labels (seq-uniq (or (mapcar (lambda (p)
                                             (classicist-search-tab--parse-label p dims))
                                           parses)
                                   (list "other")))))
        (dolist (label labels)
          (let ((group (assoc label groups)))
            (if group
                (setcdr group (list (+ (cadr group) (nth 2 entry))
                                    (append (nth 2 group) (list entry))))
              (push (list label (nth 2 entry) (list entry)) groups))))))
    (sort groups (lambda (a b) (> (cadr a) (cadr b))))))

(defconst classicist-search-tab-analysis-block-max (* 4 1024 1024)
  "The most of the analyses file read for one three-letter beginning, in bytes.
No beginning comes near it; a larger stretch means the index is not what it
should be, and is not read.")

(defvar classicist-search-tab--analysis-blocks (make-hash-table :test #'equal)
  "Blocks of the analyses file already read, by language and prefix: a hash
from each form in the block to its line.")

(defun classicist-search-tab--index-form (beta)
  "BETA as the analyses file\\='s index keys it: lower case, a grave made acute,
accents and breathings kept.  Its first three characters are the key.

AS THE MORPHOLOGY\\='S OWN LOOKUP MAKES IT, whose keys are found: `le/\\=' for
le/gw, `i(/\\=' for i(/hmi, `h(\\=' for the article.  The form\\='s bare letters
were looked up before, `leg\\=' and `ihm\\=', which the index has not, and every
miss read the whole file."
  (downcase (replace-regexp-in-string "\\\\" "/" beta)))

(defun classicist-search-tab--analysis-line (beta lang)
  "The line of the analyses file for the form BETA, or nil.
Read through the file\\='s index, the block of its first three letters at a
time, and kept."
  (when (fboundp 'classicist--get-analyses-index)
    (let* ((written (classicist-search-tab--index-form beta))
           (prefix (substring written 0 (min 3 (length written))))
           (block-key (concat lang "\0" prefix))
           (block (gethash block-key classicist-search-tab--analysis-blocks)))
      (unless block
        (setq block (make-hash-table :test #'equal))
        (let* ((index (ignore-errors (classicist--get-analyses-index lang)))
               (file (file-name-concat (diogenes--perseus-path)
                                       (concat lang "-analyses.txt")))
               ;; NEVER THE WHOLE FILE.  A beginning the index does not have
               ;; has no form in the file, and its block is empty: falling
               ;; back to the file's start and end read it all, in C where
               ;; neither C-g nor a signal reached it, once for every such
               ;; beginning, and froze Emacs at a search's first drawing.
               (begins (cdr (assoc prefix (plist-get index :index-start))))
               (start (and begins (max 0 (- begins 2))))
               (end (and begins
                         (or (cdr (assoc prefix (plist-get index :index-end)))
                             (plist-get index :index-max)))))
          (when (and index start end (file-readable-p file)
                     (< (- end start) classicist-search-tab-analysis-block-max))
            (with-temp-buffer
              (set-buffer-multibyte nil)
              (insert-file-contents-literally file nil start end)
              (goto-char (point-min))
              (while (not (eobp))
                (let* ((line (buffer-substring-no-properties
                              (line-beginning-position) (line-end-position)))
                       (tab (string-search "\t" line)))
                  (when tab (puthash (substring line 0 tab) line block)))
                (forward-line 1)))))
        (puthash block-key block classicist-search-tab--analysis-blocks))
      (gethash beta block))))

(defun classicist-search-tab--lemma-norm (lemma)
  "LEMMA, raw from either file, as the two are compared: no number, lower case."
  (replace-regexp-in-string "[#0-9]+\\'" "" (downcase (or lemma ""))))

(defvar classicist-search-tab--others (make-hash-table :test #'equal)
  "The other lemmata of each form already asked about.")

(defcustom classicist-search-tab-panel-analyses 'abbreviated
  "How the forms panel writes the analyses under a form shared with another lemma.
`abbreviated\\=': as the grammars abbreviate, \"m./n. gen. pl.\" for Perseus\\='s
\"masc/neut gen pl\", so that they fit the panel; a note in parentheses,
\"(epic ionic)\", left as Perseus writes it.  `as-written\\=': as Perseus
writes them."
  :type '(choice (const :tag "Abbreviated, as in the grammars" abbreviated)
                 (const :tag "As Perseus writes them" as-written))
  :group 'classicist-search-tab)

(defconst classicist-search-tab--analysis-abbreviations
  '(("masc" . "m.") ("fem" . "f.") ("neut" . "n.")
    ("nom" . "nom.") ("gen" . "gen.") ("dat" . "dat.") ("acc" . "acc.")
    ("voc" . "voc.") ("sg" . "sg.") ("pl" . "pl.") ("dual" . "du.")
    ("pres" . "pres.") ("imperf" . "impf.") ("fut" . "fut.") ("aor" . "aor.")
    ("perf" . "pf.") ("plup" . "plpf.") ("futperf" . "fut. pf.")
    ("ind" . "ind.") ("subj" . "subj.") ("opt" . "opt.") ("imperat" . "imper.")
    ("inf" . "inf.") ("part" . "part.") ("act" . "act.") ("mid" . "mid.")
    ("pass" . "pass.") ("mp" . "mid./pass.") ("comp" . "comp.")
    ("superl" . "superl.") ("adverbial" . "adv.") ("indeclform" . "indecl."))
  "Perseus\\='s words in an analysis, as the grammars abbreviate them.
A word not here is left as it is: the persons, 1st 2nd 3rd, among them.")

(defun classicist-search-tab--analysis-said (analysis)
  "ANALYSIS as the forms panel writes it: abbreviated as the grammars do,
under `classicist-search-tab-panel-analyses\\=', each part between slashes
apart, and words within parentheses left as they are."
  (if (eq classicist-search-tab-panel-analyses 'as-written)
      analysis
    (let ((depth 0))
      (mapconcat
       (lambda (word)
         (prog1
             (if (or (> depth 0) (string-prefix-p "(" word))
                 word
               (mapconcat (lambda (part)
                            (or (cdr (assoc part classicist-search-tab--analysis-abbreviations))
                                part))
                          (split-string word "/") "/"))
           (setq depth (+ depth (cl-count ?\( word) (- (cl-count ?\) word))))))
       (split-string analysis " " t) " "))))

(defun classicist-search-tab--wrap (text first next width)
  "TEXT on lines of WIDTH, the first begun with FIRST and the others with NEXT,
broken at its spaces; a word too long for a line of its own is cut."
  (let ((lines nil) (line first) (empty t)
        ;; A NOTE IN PARENTHESES KEPT WHOLE, one word for the wrapping.
        (words (let ((words nil) (depth 0))
                 (dolist (word (split-string text " " t))
                   (if (and (> depth 0) words)
                       (setcar words (concat (car words) " " word))
                     (push word words))
                   (setq depth (+ depth (cl-count ?\( word) (- (cl-count ?\) word)))))
                 (nreverse words))))
    (dolist (word words)
      (let ((longer (if empty (concat line word) (concat line " " word))))
        (if (or empty (<= (string-width longer) width))
            (setq line longer empty nil)
          (push line lines)
          (setq line (concat next word)))))
    (push line lines)
    (mapcar (lambda (l) (concat (truncate-string-to-width l width) "\n"))
            (nreverse lines))))

(defun classicist-search-tab--could-also-be (others width)
  "The note under a shared form: OTHERS, (LEMMA . ANALYSES), laid out by meaning.
The lemma on a line of its own, each analysis on the next, joined by `or\\=',
abbreviated as the grammars do and wrapped at its spaces within WIDTH: the
analyses are the point of the note, and the panel is narrow."
  (concat
   "      could also be\n"
   (mapconcat
    (lambda (other)
      (concat "        " (car other) (if (cdr other) "," "") "\n"
              (apply #'concat
                     (cl-loop for analysis in (cdr other)
                              for first = t then nil
                              append (classicist-search-tab--wrap
                                      (classicist-search-tab--analysis-said analysis)
                                      (if first "        " "        or ")
                                      "           " width)))))
    others "")))

(defun classicist-search-tab--others-said (pairs)
  "PAIRS of another lemma and an analysis of the form under it, as (LEMMA .
ANALYSES), each lemma once and each analysis once.  WHAT THE FORM WOULD BE, in
Perseus\\='s own terms, so that the note does not read as if the form were that
lemma: the analyses name no part of speech, and for a declined form could not
tell a noun from an adjective."
  (let ((order nil) (infos (make-hash-table :test #'equal)))
    (dolist (pair pairs)
      (unless (gethash (car pair) infos)
        (push (car pair) order)
        (puthash (car pair) (list :none) infos))
      (let ((info (and (cdr pair) (string-trim (cdr pair)))))
        (when (and info (not (string-empty-p info))
                   (not (member info (gethash (car pair) infos))))
          (puthash (car pair) (append (gethash (car pair) infos) (list info)) infos))))
    (mapcar (lambda (lemma) (cons lemma (remq :none (gethash lemma infos))))
            (nreverse order))))

(defun classicist-search-tab--other-lemmata (beta raws lang)
  "The lemmata other than RAWS that the form BETA is also a form of, as shown."
  (let* ((cache-key (concat lang "\0" beta "\0" (string-join raws " ")))
         ;; NEVER ASKED, AND ASKED WITH NOTHING FOUND, kept apart: `none' is
         ;; the second, and a marker of its own the first.
         (cached (gethash cache-key classicist-search-tab--others :never)))
    (if (not (eq cached :never))
        (unless (eq cached 'none) cached)
      (let* ((line (and (or (fboundp 'classicist--parse-analyses-record)
                            (require 'classicist-morphology nil t))
                        (classicist-search-tab--analysis-line beta lang)))
             (record (and line (ignore-errors
                                 (classicist--parse-analyses-record line lang))))
             (own (mapcar #'classicist-search-tab--lemma-norm raws))
             (others (classicist-search-tab--others-said
                      (delq nil
                            (mapcar (lambda (a)
                                      (let ((lemma (classicist--lemma-of-field
                                                    (plist-get a :lemma))))
                                        (unless (member (classicist-search-tab--lemma-norm
                                                         lemma)
                                                        own)
                                          (cons (or (plist-get a :display) lemma)
                                                (plist-get a :info)))))
                                    (plist-get record :analyses))))))
        (puthash cache-key (or others 'none) classicist-search-tab--others)
        others))))

(defun classicist-search-tab--row-others (row key lang)
  "The other lemmata the form KEY of lemma ROW is also a form of, or nil."
  (when (and (eq (plist-get row :kind) 'lemma) (member lang '("greek" "latin")))
    (let* ((data (classicist-search-tab--lemma-analyses (plist-get row :value) lang))
           (entry (gethash key (car data))))
      (and entry (classicist-search-tab--other-lemmata (car entry) (cdr data) lang)))))

(defun classicist-search-tab--group-dims (state)
  "The features STATE\\='s panel groups by, or nil for forms."
  (unless (classicist-search-tab--engine :run (plist-get state :corpus))
    (cdr (assoc (or (plist-get state :group) classicist-search-tab-panel-group)
                classicist-search-tab--groupings))))

(defun classicist-search-tab--set-forms (form index keys on)
  "In FORM, show row INDEX\\='s forms KEYS again if ON, hide their passages if not;
filtering once."
  (when (buffer-live-p form)
    (with-current-buffer form
      (let* ((row (nth index (classicist-search-tab--get :rows)))
             (exclude (plist-get row :exclude)))
        (classicist-search-tab--set-row
         index :exclude (if on
                            (seq-remove (lambda (k) (member k keys)) exclude)
                          (seq-uniq (append exclude keys)))))
      (let ((results (classicist-search-tab--get :results)))
        (classicist-search-tab--filter form results)
        (classicist-search-tab--results-header form results)
        (classicist-search-tab--refresh-panel form)))))

(defun classicist-search-tab-untick-shared ()
  "Hide the passages of every form also a form of another lemma."
  (interactive)
  (let* ((form (classicist-search-tab--this-form))
         (state (buffer-local-value 'classicist-search-tab--state form))
         (rows (plist-get state :rows))
         (lang (with-current-buffer form (classicist-search-tab--language)))
         (any nil))
    (cl-loop for index in (plist-get state :positive)
             for element from 0
             for row = (nth index rows)
             for keys = (seq-filter
                         (lambda (key) (classicist-search-tab--row-others row key lang))
                         (mapcar #'car (alist-get element (plist-get state :counts))))
             when keys do (setq any t)
             (classicist-search-tab--set-forms form index keys nil))
    (unless any (message "No form here is also another lemma's"))))

(defun classicist-search-tab-panel-group ()
  "Group the forms of the panel otherwise."
  (interactive)
  (let* ((form (classicist-search-tab--this-form))
         (chosen (completing-read "Group the forms by: "
                                  (mapcar #'car classicist-search-tab--groupings)
                                  nil t)))
    (with-current-buffer form (classicist-search-tab--put :group chosen))
    (classicist-search-tab--refresh-panel form)))

(defun classicist-search-tab--draw-panel-controls (form state lang)
  "The panel\\='s grouping chip, and the button that unticks the shared forms."
  (widget-insert " ")
  (classicist-search-tab--button
   (concat (or (plist-get state :group) classicist-search-tab-panel-group) " ▾")
   (lambda (event)
     (let ((chosen (widget-choose "Group the forms by"
                                  (mapcar (lambda (g) (cons (car g) (car g)))
                                          classicist-search-tab--groupings)
                                  event)))
       (when chosen
         (with-current-buffer form (classicist-search-tab--put :group chosen))
         (classicist-search-tab--refresh-panel form))))
   "Group a lemma's forms by their analyses (g)")
  (when (cl-loop for index in (plist-get state :positive)
                 for element from 0
                 for row = (nth index (plist-get state :rows))
                 thereis (seq-some (lambda (entry)
                                     (classicist-search-tab--row-others
                                      row (car entry) lang))
                                   (alist-get element (plist-get state :counts))))
    (widget-insert " ")
    (classicist-search-tab--button
     "untick ‡" (lambda (_) (classicist-search-tab-untick-shared))
     "Hide the forms that are also forms of another lemma (u)"))
  (widget-insert "\n\n"))

(defun classicist-search-tab--draw-groups (form index row forms lang)
  "Row INDEX\\='s FORMS in the panel, grouped by their analyses."
  (let* ((data (classicist-search-tab--lemma-analyses (plist-get row :value) lang))
         (groups (classicist-search-tab--groups
                  forms (car data)
                  (classicist-search-tab--group-dims
                   (buffer-local-value 'classicist-search-tab--state form))))
         (top (if groups (max 1 (cadr (car groups))) 1))
         (exclude (plist-get row :exclude)))
    (dolist (group groups)
      (pcase-let ((`(,label ,count ,members) group))
        (let ((keys (mapcar #'car members)))
          (insert " ")
          (classicist-search-tab--panel-box
           (not (seq-every-p (lambda (k) (member k exclude)) keys))
           (lambda (on) (classicist-search-tab--set-forms form index keys on))
           "Show or hide this group's passages (RET, SPC)")
          (widget-insert
           (format " %s%5d %s\n" (truncate-string-to-width label 10 nil ?\s) count
                   (propertize (make-string (if (> count 0)
                                                (max 1 (round (* 6.0 count) top))
                                              0)
                                            ?▇)
                               'face 'classicist-search-tab-bar)))
          (dolist (member (seq-take (sort (copy-sequence members)
                                          (lambda (a b) (> (nth 2 a) (nth 2 b))))
                                    6))
            (widget-insert
             (propertize (format "      %s %d\n"
                                 (truncate-string-to-width (nth 1 member) 12)
                                 (nth 2 member))
                         'face (if (member (car member) exclude)
                                   'shadow 'default))))
          (when (> (length members) 6)
            (widget-insert (propertize (format "      and %d more\n"
                                               (- (length members) 6))
                                       'face 'shadow))))))))

;;;; Where a search lives: a tab, or a workspace

;; A TAB IN VANILLA EMACS, A WORKSPACE IN DOOM OR SPACEMACS.  Both of those
;; organise work by workspaces (persp-mode, or perspective.el), and a tab-bar
;; tab beside them would sit across their window configurations: switching
;; workspace replaces the windows under it.  So the search lives in whatever
;; the reader works in, as `classicist-search-tab-container' says, and the
;; rest of this file asks the functions below -- a place's names, whether
;; one exists, making, selecting, renaming and closing one -- and not tab-bar.
;; persp-mode and perspective.el agree on the four names used.

(declare-function persp-switch "persp-mode" (name &rest _))
(declare-function persp-names "persp-mode" (&rest _))
(declare-function persp-rename "persp-mode" (name &rest _))
(declare-function persp-kill "persp-mode" (name &rest _))
(declare-function safe-persp-name "persp-mode" (persp))
(declare-function get-current-persp "persp-mode" (&rest _))
(declare-function persp-current-name "perspective" ())

(defun classicist-search-tab--workspaces-p ()
  "Whether searches live in workspaces here, and not in tab-bar tabs."
  (and (fboundp 'persp-switch)
       (pcase classicist-search-tab-container
         ('workspace t)
         ('tab nil)
         (_ (bound-and-true-p persp-mode)))))

(defun classicist-search-tab--place-names ()
  "The names of the places a search may live in, in the selected frame."
  (if (classicist-search-tab--workspaces-p)
      (ignore-errors (persp-names))
    (mapcar (lambda (tab) (alist-get 'name tab)) (funcall tab-bar-tabs-function))))

(defun classicist-search-tab--place-exists-p (name)
  "Whether a place called NAME exists."
  (and name (member name (classicist-search-tab--place-names)) t))

(defun classicist-search-tab--place-current ()
  "The name of the place on screen."
  (if (classicist-search-tab--workspaces-p)
      (cond ((fboundp 'safe-persp-name) (safe-persp-name (get-current-persp)))
            ((fboundp 'persp-current-name) (persp-current-name)))
    (alist-get 'name (tab-bar--current-tab))))

(defun classicist-search-tab--place-select (name)
  "Go to the place called NAME, making it if there is none."
  (if (classicist-search-tab--workspaces-p)
      (persp-switch name)
    (if (classicist-search-tab--place-exists-p name)
        (tab-bar-select-tab-by-name name)
      (tab-bar-new-tab)
      (tab-bar-rename-tab name))))

(defun classicist-search-tab--place-new (name)
  "Make a place called NAME and go to it."
  (if (classicist-search-tab--workspaces-p)
      (persp-switch name)
    (tab-bar-new-tab)
    (tab-bar-rename-tab name)))

(defun classicist-search-tab--place-rename (name)
  "Call the place on screen NAME."
  (if (classicist-search-tab--workspaces-p)
      (ignore-errors (persp-rename name))
    (tab-bar-rename-tab name)))

(defun classicist-search-tab--place-close ()
  "Close the place on screen."
  (if (classicist-search-tab--workspaces-p)
      (let ((name (classicist-search-tab--place-current)))
        (when name (persp-kill name)))
    (tab-bar-close-tab)))

(defun classicist-search-tab--place-unique (base)
  "BASE, or BASE with a number, so that no place has the name yet."
  (let ((names (classicist-search-tab--place-names))
        (name base)
        (n 1))
    (while (member name names)
      (setq n (1+ n) name (format "%s %d" base n)))
    name))

;;;; Tabs

(defun classicist-search-tab--rename-tab (name)
  "Call the place of the form in the selected window NAME.
UNIQUE, a workspace being found by its name: two searches of the same words
would otherwise be one."
  (let* ((current (classicist-search-tab--place-current))
         (name (if (or (equal name (classicist-search-tab--get :tab))
                       (equal name current))
                   name
                 (classicist-search-tab--place-unique name))))
    ;; NOT RENAMED TO ITS OWN NAME.  A second search of the same words in a
    ;; tab gives it the name it has, and persp-mode took the rename for a clash
    ;; with an existing workspace -- the one on screen -- at every search.
    (unless (equal name current)
      (classicist-search-tab--place-rename name))
    (classicist-search-tab--put :tab name)))

(defun classicist-search-tab--show-form (form)
  "Select FORM\\='s place and its window."
  (let ((name (plist-get (buffer-local-value 'classicist-search-tab--state form)
                         :tab)))
    (when (classicist-search-tab--place-exists-p name)
      (classicist-search-tab--place-select name))
    (let ((window (get-buffer-window form)))
      (if window (select-window window) (switch-to-buffer form)))))

(defun classicist-search-tab--lay-out (form panel results)
  "Show FORM, PANEL and RESULTS in the selected tab, as the search tab does.

AS THE OPTIONS SAY: the forms panel on `classicist-search-tab-panel-side\\=',
the authors pane on `classicist-search-tab-authors-side\\=', either of them
not at all, and the results below the form, above it or beside it
\(`classicist-search-tab-results-position\\=') with their share of the
middle (`classicist-search-tab-results-share\\=')."
  (delete-other-windows)
  (switch-to-buffer form)
  (let* ((form-window (selected-window))
         (panel-window
          (and classicist-search-tab-panel-side
               (split-window form-window (- classicist-search-tab-panel-width)
                             classicist-search-tab-panel-side)))
         (authors-window
          (and classicist-search-tab-authors-side
               (split-window form-window (- classicist-search-tab-authors-width)
                             classicist-search-tab-authors-side)))
         (direction (classicist-search-tab--results-direction))
         (share (min 0.9 (max 0.1 classicist-search-tab-results-share)))
         (results-window
          (split-window form-window
                        (- (round (* share (if (eq direction 'right)
                                               (window-total-width form-window)
                                             (window-total-height form-window)))))
                        direction)))
    (when panel-window (set-window-buffer panel-window panel))
    (when authors-window
      (set-window-buffer authors-window (classicist-search-tab--authors-buffer form)))
    (set-window-buffer results-window results)
    (when authors-window (classicist-search-tab--render-authors form))
    (classicist-search-tab--dedicate form)
    (select-window form-window)))

(defun classicist-search-tab--prepare-lemmata ()
  "Make the Greek lemmata ready for completion, while nothing else is happening.
From the file the completion keeps them in, after the first session; so the
first letter typed in a lemma\\='s field finds the list already there."
  (run-with-idle-timer
   0.5 nil
   (lambda ()
     (when (require 'diogenes-complete nil t)
       (diogenes-complete-prepare "greek")))))

(defun classicist-search-tab--new-buffers ()
  "A form, a forms panel and an empty results buffer, for a new tab."
  (classicist-search-tab--prepare-lemmata)
  (let ((form (generate-new-buffer "*Search*"))
        (panel (generate-new-buffer "*Search forms*"))
        (results (generate-new-buffer "*Search results*")))
    (with-current-buffer results
      (special-mode)
      (classicist-search-tab-nav-mode 1)
      (let ((inhibit-read-only t))
        (insert (propertize "The results appear here.\n" 'face 'shadow))))
    (with-current-buffer panel
      (classicist-search-panel-mode)
      (setq classicist-search-tab--form form)
      (let ((inhibit-read-only t))
        (insert (propertize "The forms the results contain\nappear here, with their counts.\n"
                            'face 'shadow))))
    (with-current-buffer form
      (setq classicist-search-tab--state
            (list :corpus classicist-search-tab-default-corpus
                  :rows (list (classicist-search-tab--row))
                  :context classicist-search-tab-default-context
                  :order classicist-search-tab-default-order
                  :count 'words
                  :panel panel :results results :placeholder results))
      (classicist-search-tab--render))
    (setq classicist-search-tab--restored t)
    (push form classicist-search-tab--forms)
    (list form panel results)))

;;;###autoload
;;;###autoload
(defun classicist-search-tab (&optional new)
  "Go to the search used last, or open one; with NEW, always a new one.
In a tab-bar tab, or in a workspace: see `classicist-search-tab-container\\='."
  (interactive "P")
  (setq classicist-search-tab--forms
        (seq-filter #'buffer-live-p classicist-search-tab--forms))
  ;; THE LAST SESSION'S TABS, offered by the first search tab of this one.
  ;; Reopened, they are the forms below, and the newest of them is shown.
  (unless (or new classicist-search-tab--forms)
    (classicist-search-tab--restore))
  (let ((form (and (not new) (car classicist-search-tab--forms))))
    (if form
        (let ((place (plist-get (buffer-local-value 'classicist-search-tab--state
                                                    form)
                                :tab)))
          (if (classicist-search-tab--place-exists-p place)
              (classicist-search-tab--show-form form)
            ;; THE PLACE WAS CLOSED and the form kept: a place for it again.
            (let ((name (classicist-search-tab--place-unique
                         (or place (with-current-buffer form
                                     (classicist-search-tab--name))))))
              (classicist-search-tab--place-new name)
              (let ((state (buffer-local-value 'classicist-search-tab--state
                                               form)))
                (classicist-search-tab--lay-out form (plist-get state :panel)
                                                (plist-get state :results)))
              (with-current-buffer form (classicist-search-tab--put :tab name)))))
      (pcase-let ((`(,form ,panel ,results)
                   (classicist-search-tab--new-buffers)))
        (let ((name (classicist-search-tab--place-unique "Search")))
          (classicist-search-tab--place-new name)
          (classicist-search-tab--lay-out form panel results)
          (with-current-buffer form (classicist-search-tab--put :tab name)))))))

;;;###autoload
(defun classicist-search-tab-new ()
  "Open another search tab, with its own query, results and forms panel."
  (interactive)
  (classicist-search-tab t))

(defcustom classicist-search-tab-warm-index-at-startup t
  "Whether the TLG\\='s word index is read once, in the background, after start-up.

A few seconds after Emacs starts, while it is idle, a Perl process reads the
index\\='s five files and does nothing with them: the system then keeps them in
memory, and the first lemma search of a session does not wait on the disk
for the word list.  Nothing is written, and Emacs does not wait for it."
  :type 'boolean
  :group 'classicist-search-tab)

(defun classicist-search-tab--warm-index-script ()
  "The Perl that reads the TLG\\='s word-index files once and drops what it reads.
DIOGENES FINDS THEM, as for a search: its own directory for the TLG, and the
names in lower or upper case as the disc has them."
  ;; A PLAIN STRING AND NOT THE BASE'S MACRO: this file is compiled without the
  ;; base loaded, and `diogenes--perl-script', taken for a function, was
  ;; compiled as a call to one that does not exist -- the warming then failed
  ;; at every start, out of sight behind `ignore-errors'.  The opening lines
  ;; are the ones the macro gives every program.
  (string-join
   (list
   "use strict;"
   "use warnings;"
   "use Diogenes::Indexed;"
   "my $q = Diogenes::Indexed->new(type => 'tlg');"
   "my $dir = $q->{cdrom_dir} // '';"
   "for my $name (qw(tlgwlist.inx tlgwlinx.inx tlgwcnts.inx tlgwcinx.inx tlgawlst.inx)) {"
   "  for my $file ($dir . $name, $dir . uc $name) {"
   "    next unless -e $file;"
   "    open my $fh, '<:raw', $file or next;"
   "    my $buf;"
   "    1 while read $fh, $buf, 1 << 20;"
   "    close $fh;"
   "    last;"
   "  }"
   "}")
   "\n"))

;;;###autoload
(defun classicist-search-tab-warm-index ()
  "Read the TLG\\='s word index once, in the background, so that the system keeps
it in memory and a lemma search does not wait on the disk for it."
  (interactive)
  (when (and (require 'diogenes-perl-interface nil t)
             (fboundp 'diogenes--include-server)
             (or (not (boundp 'classicist-search-tab-warm-index-at-startup))
                 classicist-search-tab-warm-index-at-startup
                 (called-interactively-p 'any)))
    (ignore-errors
      (make-process :name "classicist-warm-index"
                    :buffer nil
                    :noquery t
                    :command (list diogenes-perl-executable
                                   (diogenes--include-server)
                                   (diogenes--include-cpan)
                                   "-e" (classicist-search-tab--warm-index-script))))))

;;;###autoload
(defun classicist-search-tab-warm-index-soon ()
  "Read the TLG\\='s word index when Emacs has been idle a few seconds."
  (run-with-idle-timer 5 nil #'classicist-search-tab-warm-index))

;; AFTER START-UP, IN IDLE TIME, as the lemma list is prepared: the form must
;; ask nothing of this file, which has not loaded when it runs, and a hook is
;; a list; the one name in it is autoloaded above.
;;;###autoload
(add-to-list 'emacs-startup-hook #'classicist-search-tab-warm-index-soon)

(defun classicist-search-tab-stop ()
  "Stop this tab\\='s search where it is, keeping what it has found.

THE PROCESS ENDED, and nothing else: its sentinel counts what has arrived as
a search that ends of itself does, draws the forms panel whole and the
header, which then says `stopped\\=' where it said `so far\\=', with the author
reached.  Discard results stops it too, and throws the results away."
  (interactive)
  (let* ((form (classicist-search-tab--this-form))
         (results (buffer-local-value 'classicist-search-tab--state form))
         (results (plist-get results :results))
         (process (and (buffer-live-p results) (get-buffer-process results))))
    (if (not (and process (process-live-p process)))
        (let ((stop (with-current-buffer form (classicist-search-tab--engine :stop))))
          (if (and stop (with-current-buffer form (funcall stop)))
              (with-current-buffer form
                (classicist-search-tab--sync)
                (classicist-search-tab--render)
                (message "Search stopped; what it found is kept"))
            (message "No search is running in this tab")))
      (with-current-buffer form
        (classicist-search-tab--put :stopped t)
        ;; HOW LONG IT RAN, for the time shown to go on from if resumed.
        (classicist-search-tab--put
         :ran (- (float-time) (or (classicist-search-tab--get :started) (float-time)))))
      (delete-process process)
      ;; THE FORM REDRAWN, its Stop now Resume.
      (with-current-buffer form
        (when (classicist-search-tab--get :rows)
          (classicist-search-tab--sync)
          (classicist-search-tab--render)))
      (message "Search stopped; what it found is kept"))))

(defun classicist-search-tab-stop-or-resume ()
  "Stop this tab\\='s search, or resume it where it was stopped."
  (interactive)
  (let ((form (classicist-search-tab--this-form)))
    (if (buffer-local-value 'classicist-search-tab--state form)
        (if (and (plist-get (buffer-local-value 'classicist-search-tab--state form) :stopped)
                 (let ((results (plist-get (buffer-local-value 'classicist-search-tab--state form)
                                           :results)))
                   (not (and (buffer-live-p results) (get-buffer-process results)))))
            (classicist-search-tab-resume)
          (classicist-search-tab-stop))
      (classicist-search-tab-stop))))

(defun classicist-search-tab--resume-split (results)
  "How a stopped search in RESULTS stands, as (END DONE KNOWN).
END is where its last whole passage ends; DONE, the numbers of the authors
before the one it stopped in, whose passages are all there; KNOWN, the
passages of the others, which a search begun again at that author finds
again, as a table for `classicist-query--continue\\='."
  (with-current-buffer results
    (let* ((entries (seq-filter (lambda (entry) (classicist-query--body-closed-p (cdr entry)))
                                (classicist-search-tab--entries (point-min) (point-max))))
           (author-of (lambda (entry)
                        (nth 1 (classicist-search-tab--entry-work (car entry)))))
           (last (and entries (funcall author-of (car (last entries)))))
           (known (make-hash-table :test #'equal))
           (numbers-of (make-hash-table :test #'equal))
           (done nil))
      ;; EACH AUTHOR'S NUMBER, from any passage that gives it.
      (dolist (entry entries)
        (let* ((work (classicist-search-tab--entry-work (car entry)))
               (numbers (and work (classicist-search-tab--numbers-at (car entry) (car work)))))
          (when (and numbers (not (equal (nth 1 work) last)))
            (puthash (nth 1 work) (car numbers) numbers-of)
            (unless (member (car numbers) done) (push (car numbers) done)))))
      (dolist (entry entries)
        (unless (gethash (funcall author-of entry) numbers-of)
          (let ((key (classicist-query--passage-key
                      (buffer-substring-no-properties (car entry) (cdr entry)))))
            (puthash key (1+ (gethash key known 0)) known))))
      (list (if entries (cdr (car (last entries))) (point-min))
            (nreverse done) known))))

(defun classicist-search-tab-resume ()
  "Go on with this tab\\='s stopped search, in the results there are.

NOTHING THERE IS TAKEN AWAY: what is found is added at the end, and the
window, the concordance and what is hidden stay as they were.  A search
cannot begin within an author, so the author it stopped in is searched again
from its start, and the passages already there are passed over as they come.
THE AUTHORS NOT YET DONE are searched: those of this search, or the whole
corpus\\='s, less those whose passages are all there.  An author before the
stop with no passage is searched again, and finds none again; for a lemma,
the index passes over it."
  (interactive)
  (let ((form (classicist-search-tab--this-form)))
    (with-current-buffer form
      (let ((results (classicist-search-tab--get :results))
            (type (classicist-search-tab--get :corpus)))
        (unless (and (classicist-search-tab--get :stopped) (buffer-live-p results))
          (user-error "No stopped search to resume in this tab"))
        (when (equal type "diorisis")
          (user-error "A Diorisis search is not stopped partway, and so not resumed"))
        (classicist-search-tab--sync)
        (unless (equal (classicist-search-tab--asked) (classicist-search-tab--get :asked))
          (user-error "The form has changed since this search: press Search for a new one"))
        (if (classicist-search-tab--engine :resume)
            (progn (funcall (classicist-search-tab--engine :resume))
                   (classicist-search-tab--render))
        (pcase-let ((`(,end ,done ,known) (classicist-search-tab--resume-split results)))
          (let* ((pick (or (classicist-search-tab--corpus->pick
                            (classicist-search-tab--get :searched-authors))
                           (mapcar (lambda (author)
                                     (cons (classicist-search-tab--num (nth 1 author) 4) 'all))
                                   (classicist-search-tab--author-list type))))
                 (remaining (seq-remove (lambda (entry) (member (car entry) done)) pick)))
            (unless remaining (user-error "Nothing left to search"))
            ;; A PASSAGE CUT SHORT BY THE STOP goes, to come whole.
            (with-current-buffer results
              (let ((inhibit-read-only t))
                (delete-region end (point-max))))
            (classicist-search-tab--put :generation
                                        (1+ (or (classicist-search-tab--get :generation) 0)))
            (classicist-search-tab--put :stopped nil)
            (classicist-search-tab--put :started
                                        (- (float-time) (or (classicist-search-tab--get :ran) 0)))
            (classicist-search-tab--put :resume-authors
                                        (classicist-search-tab--pick->corpus remaining type))
            (classicist-search-tab--render)
            (let ((classicist-query--continue (cons results known)))
              (classicist-search-tab--run-diogenes
               (classicist-search-tab--filled (classicist-search-tab--get :rows))))
            (classicist-search-tab--watch form results t))))))))

(defun classicist-search-tab-discard ()
  "Discard this tab\\='s results: stop the search, empty the results window, the
panel\\='s counts and the authors found, and close the concordance.  The form
is kept as it is; Clear empties the form."
  (interactive)
  (let ((form (classicist-search-tab--this-form)))
    (with-current-buffer form
      (classicist-search-tab--stop)
      (let ((concordance (classicist-search-tab--get :concordance)))
        (when (buffer-live-p concordance)
          (let ((window (get-buffer-window concordance)))
            (when (window-live-p window)
              (set-window-buffer window (classicist-search-tab--get :results))))
          (kill-buffer concordance)))
      (dolist (key '(:counts :found :hide-works :concordance :searched))
        (classicist-search-tab--put key nil))
      (classicist-search-tab--put :passages 0)
      (classicist-search-tab--put :hidden 0)
      (classicist-search-tab--put :searching nil)
      (classicist-search-tab--render))
    (classicist-search-tab--refresh-panel form)
    (let ((pane (buffer-local-value 'classicist-search-tab--state form)))
      (when (buffer-live-p (plist-get pane :authors-pane))
        (classicist-search-tab--render-authors form)))
    (message "Results discarded")))

(defun classicist-search-tab-clear ()
  "Take every row off this form."
  (interactive)
  (classicist-search-tab--put :rows (list (classicist-search-tab--row)))
  (classicist-search-tab--put :fields nil)
  (classicist-search-tab--render))

(defun classicist-search-tab-quit (&optional keep)
  "Quit this search tab as a whole: stop its search, close its buffers -- the
form, the results, the forms panel, the authors pane, the concordance -- and
its tab or workspace, and leave it out of the tabs kept for the next start.
Asks first where there are results, which would be lost.

With a prefix argument KEEP, only close its tab or workspace, keeping the
search: `classicist-search-tab\\=' opens a place for it again."
  (interactive "P")
  (let ((form (classicist-search-tab--this-form)))
    (if keep
        (classicist-search-tab--place-close)
      (let ((state (buffer-local-value 'classicist-search-tab--state form)))
        (when (or (not (plist-get state :searched))
                  (y-or-n-p "Quit this search tab, and lose its results? "))
          (ignore-errors (classicist-search-tab--place-close))
          (dolist (key '(:results :panel :authors-pane :query :concordance :placeholder))
            (let ((buffer (plist-get state key)))
              (when (buffer-live-p buffer)
                (let ((process (get-buffer-process buffer)))
                  (when process (delete-process process)))
                (kill-buffer buffer))))
          (when (buffer-live-p form) (kill-buffer form))
          (setq classicist-search-tab--waiting (delq form classicist-search-tab--waiting))
          (classicist-search-tab--keep-all)
          (message "Search tab closed"))))))

;;;; Saving

;; WITH DIORISIS' SAVED SEARCHES, in its format, so that the two are one list.
;; A spec from here carries `:rows', which is the form exactly -- whole words,
;; unticked forms and all -- and, for a Diogenes corpus, `:elements' too, which
;; an older version of the suite reads.

(defun classicist-search-tab-save (name)
  "Save this form\\='s query as NAME."
  (interactive (list (read-string "Save this search as: ")))
  (classicist-search-tab--sync)
  (unless (fboundp 'diorisis--saved-file)
    (user-error "The Diorisis feature holds the saved searches"))
  (let* ((corpus (classicist-search-tab--get :corpus))
         (rows (classicist-search-tab--get :rows))
         (lang (classicist-search-tab--language))
         (elements (unless (or (equal corpus "diorisis")
                               (classicist-search-tab--engine :run))
                     (ignore-errors
                       (mapcar (lambda (row)
                                 (classicist-search-tab--element row lang))
                               (classicist-search-tab--filled rows))))))
    (make-directory diorisis-saved-directory t)
    (with-temp-file (diorisis--saved-file name)
      (let ((print-length nil) (print-level nil))
        (prin1 (list :name name
                     :saved (format-time-string "%F %R")
                     :said (classicist-search-tab--name)
                     :spec (list :corpus corpus
                                 :context (classicist-search-tab--get :context)
                                 :count (classicist-search-tab--get :count)
                                 :order (classicist-search-tab--get :order)
                                 :authors (classicist-search-tab--get :authors)
                                 :rows rows
                                 :elements elements))
               (current-buffer))))
    (message "Saved as %s" name)))

(defun classicist-search-tab--rows-of (elements)
  "Rows for ELEMENTS of `classicist-query\\=', for a spec with no rows."
  (mapcar
   (lambda (element)
     (let ((value (or (plist-get element :value) "")))
       (append
        (if (eq (plist-get element :kind) 'word)
            (list :kind 'word :value (string-trim value)
                  :match (let ((lead (string-prefix-p " " value))
                               (trail (string-suffix-p " " value)))
                           (cond ((and lead trail) 'whole)
                                 (lead 'start)
                                 (trail 'end)
                                 (t 'anywhere)))
                  :diacritics 'typed)
          (list :kind 'lemma
                ;; IN GREEK, the older query buffer having kept beta code.
                :value (classicist-query--as-typed
                        value (or (plist-get element :lang) "greek"))
                :morph (plist-get element :morph)
                :picked (and (eq (plist-get element :kind) 'lemma-pick)
                             (plist-get element :forms))))
        (list :negate (plist-get element :negate)
              :relation (or (plist-get element :relation) 'near)
              :within (plist-get element :within)
              :exclude nil))))
   elements))

(defun classicist-search-tab-load ()
  "Put a saved search into this form."
  (interactive)
  (unless (fboundp 'diorisis--saved-searches)
    (user-error "The Diorisis feature holds the saved searches"))
  (let* ((ours (seq-filter
                (lambda (one)
                  (assoc (plist-get (plist-get one :spec) :corpus)
                         classicist-search-tab--corpora))
                (diorisis--saved-searches)))
         (labels (mapcar (lambda (one)
                           (cons (format "%-24s %s   %s"
                                         (or (plist-get one :name) "?")
                                         (or (plist-get one :saved) "")
                                         (or (plist-get one :said) ""))
                                 one))
                         ours)))
    (unless labels (user-error "No searches saved"))
    (classicist-search-tab--load-spec
     (plist-get (cdr (assoc (completing-read "Load which search? " labels nil t)
                            labels))
                :spec))))

(defun classicist-search-tab--load-spec (spec)
  "Put SPEC into this form, and draw it."
  (classicist-search-tab--put :corpus (or (plist-get spec :corpus) "tlg"))
  ;; AS DIOGENES TAKES IT, an older query having `sent' or a bare number.
  (classicist-search-tab--put
   :context (if (classicist-search-tab--engine :run)
                (or (plist-get spec :context)
                    (cdar (classicist-search-tab--engine :contexts)))
              (classicist-query--engine-context
               (or (plist-get spec :context) "sentence"))))
  (classicist-search-tab--put :count (or (plist-get spec :count) 'words))
  (classicist-search-tab--put :order (or (plist-get spec :order)
                                         classicist-search-tab-default-order))
  ;; THE AUTHORS AS SAVED, none where the spec names none.
  (classicist-search-tab--put :authors (copy-tree (plist-get spec :authors)))
  (classicist-search-tab--put
   :rows (or (plist-get spec :rows)
             (classicist-search-tab--rows-of (plist-get spec :elements))
             (list (classicist-search-tab--row))))
  (classicist-search-tab--put :fields nil)
  (classicist-search-tab--render))

(defun classicist-search-tab--empty-form ()
  "Show a search tab with nothing in it yet, and return its form.
The newest, where nothing has been typed or searched there; otherwise a new
one, so that no query being written and no results are replaced."
  (cl-flet ((empty (form)
              (and (buffer-live-p form)
                   (with-current-buffer form
                     (classicist-search-tab--sync)
                     (and (not (classicist-search-tab--get :searched))
                          (null (classicist-search-tab--filled
                                 (classicist-search-tab--get :rows))))))))
    (setq classicist-search-tab--forms
          (seq-filter #'buffer-live-p classicist-search-tab--forms))
    ;; WITH NO TAB YET, as the command does it, which offers the last session's.
    (when (or (null classicist-search-tab--forms)
              (empty (car classicist-search-tab--forms)))
      (classicist-search-tab))
    (unless (empty (car classicist-search-tab--forms))
      (classicist-search-tab-new))
    (car classicist-search-tab--forms)))

;;;###autoload
(defun classicist-search-tab-open-corpus (corpus)
  "Open a search tab for CORPUS, a Diogenes type or \"diorisis\"."
  (with-current-buffer (classicist-search-tab--empty-form)
    (unless (equal corpus (classicist-search-tab--get :corpus))
      (classicist-search-tab-switch corpus))))

;;;###autoload
(defun classicist-search-tab-open-spec (spec)
  "Open SPEC, a saved search, in a search tab of its own.
For `classicist-query-open\\=' and Diorisis\\=' opener, which hand such a
search here."
  (with-current-buffer (classicist-search-tab--empty-form)
    (classicist-search-tab--load-spec spec)))


;;;; Evil

;; EMACS STATE, as for every buffer of this suite that is read with keys of
;; its own: in normal state `x', `d' and RET are evil's, and typing in a field
;; would be a command.
(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-search-form-mode 'emacs)
  (evil-set-initial-state 'classicist-search-panel-mode 'emacs)
  (evil-set-initial-state 'classicist-search-authors-mode 'emacs)
  (evil-set-initial-state 'classicist-search-concordance-mode 'emacs))

(provide 'classicist-search-tab)
;;; classicist-search-tab.el ends here
