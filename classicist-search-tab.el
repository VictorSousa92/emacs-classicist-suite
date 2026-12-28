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
(require 'classicist-query)

(declare-function diogenes-read-lemma "diogenes-lemmata" (lang))
(declare-function diogenes--select-forms "diogenes-forms"
                  (lemma lang callback &optional prompt))
(declare-function diogenes--search-select-authors "diogenes-search"
                  (type &optional simple callback))
(declare-function diogenes--saved-file "diogenes-search" (name))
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

(defface classicist-search-tab-active
  '((t :inherit highlight :weight bold))
  "The corpus being searched, in the corpus row.")

(defface classicist-search-tab-heading
  '((t :inherit bold))
  "A heading in the form or the forms panel.")

(defconst classicist-search-tab--corpora
  '(("tlg" . "TLG") ("phi" . "PHI") ("ddp" . "Papyri")
    ("ins" . "Inscriptions") ("chr" . "Christian") ("cop" . "Coptic")
    ("misc" . "Misc") ("diorisis" . "Diorisis"))
  "The corpus row, as (TYPE . LABEL).
The Diogenes types are `classicist-query\\='\\='s; `diorisis\\=' is the Diorisis
database.")

(defconst classicist-search-tab--contexts
  '(("one sentence" . "sentence") ("one clause" . "clause")
    ("one phrase" . "phrase") ("one paragraph" . "paragraph")
    ("so many lines" . lines))
  "What the whole query must fall within, for the Diogenes corpora.")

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
`:relation\\=' and `:within\\=' (where it stands from the first), `:whole\\=' (a word
as a whole word), `:morph\\=' and `:picked\\=' (how a lemma\\='s forms are chosen),
and `:exclude\\=' (forms unticked in the panel, folded)."
  (list :kind (or kind 'word) :value "" :negate nil :relation 'near
        :within nil :whole nil :morph nil :picked nil :exclude nil))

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
          ((fboundp 'diogenes--probable-corpus-language)
           (or (ignore-errors (diogenes--probable-corpus-language corpus)) ""))
          ((equal corpus "phi") "latin")
          (t "greek"))))

(defun classicist-search-tab--kinds (&optional corpus)
  "The kinds of row CORPUS can answer.
A LEMMA WANTS A WORD LIST, and only Greek and Latin have one; a category
alone wants every token analysed, which only Diorisis has."
  (let ((corpus (or corpus (classicist-search-tab--get :corpus))))
    (append '(word)
            (when (member (classicist-search-tab--language corpus)
                          '("greek" "latin"))
              '(lemma))
            (when (equal corpus "diorisis") '(category)))))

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
  "C-c C-n" #'classicist-search-tab-new
  "C-c C-k" #'classicist-search-tab-clear
  "C-c C-s" #'classicist-search-tab-save
  "C-c C-l" #'classicist-search-tab-load
  "C-c C-q" #'classicist-search-tab-quit)

(define-derived-mode classicist-search-form-mode nil "Search form"
  "The form of a search tab: TAB moves between fields, RET presses."
  (setq-local truncate-lines t))

(defun classicist-search-tab--button (label action &optional help)
  "A push-button showing LABEL, which calls ACTION with the click\\='s event."
  (widget-create 'push-button
                 :notify (lambda (_widget &optional event)
                           (funcall action event))
                 :help-echo help
                 label))

(defun classicist-search-tab--redraw-after (function)
  "A button action: read the fields, call FUNCTION, redraw the form."
  (lambda (event)
    (classicist-search-tab--sync)
    (funcall function event)
    (classicist-search-tab--render)))

(defun classicist-search-tab--render (&optional focus)
  "Draw this form from its state; put point in row FOCUS\='s field.

THE FIELDS ARE NOT READ HERE.  Every button reads them before it changes a
row (`classicist-search-tab--redraw-after\\='); reading them again here would
put back the old text over what the button has just set -- a lemma chosen
with completion, overwritten by the empty field it was chosen for."
  (let ((state classicist-search-tab--state)
        (inhibit-read-only t))
    (classicist-search-form-mode)
    (erase-buffer)
    (remove-overlays)
    (setq classicist-search-tab--state (plist-put state :fields nil))
    (classicist-search-tab--draw-corpora)
    (widget-insert "\n")
    (let ((rows (classicist-search-tab--get :rows)))
      (cl-loop for row in rows
               for index from 0
               do (classicist-search-tab--draw-row row index)))
    (classicist-search-tab--button
     "+ term" (classicist-search-tab--redraw-after
               (lambda (_)
                 (classicist-search-tab--put
                  :rows (append (classicist-search-tab--get :rows)
                                (list (classicist-search-tab--row))))
                 (setq focus (1- (length (classicist-search-tab--get :rows))))))
     "Add a row")
    (widget-insert "\n\n")
    (classicist-search-tab--draw-settings)
    (widget-insert "\n\n")
    (classicist-search-tab--draw-actions)
    (widget-insert
     (propertize
      (concat "\n\nTAB and S-TAB move between fields, RET presses a button.\n"
              "C-c C-c searches, C-c C-n opens another search tab, "
              "C-c C-q closes this one.\n")
      'face 'shadow))
    (widget-setup)
    (let ((field (seq-find (lambda (f) (eql (nth 1 f) (or focus 0)))
                           (classicist-search-tab--get :fields))))
      (goto-char (if field (widget-field-start (car field)) (point-min))))))

(defun classicist-search-tab--draw-corpora ()
  "The corpus row: one button for each corpus, the one searched marked."
  (widget-insert (propertize "Corpus  " 'face 'classicist-search-tab-heading))
  (dolist (corpus classicist-search-tab--corpora)
    (if (equal (car corpus) (classicist-search-tab--get :corpus))
        (widget-insert (propertize (format "[%s]" (cdr corpus))
                                   'face 'classicist-search-tab-active))
      (let ((type (car corpus)))
        (classicist-search-tab--button
         (cdr corpus)
         (lambda (_) (classicist-search-tab-switch type))
         (format "Search the %s" (cdr corpus)))))
    (widget-insert " "))
  (widget-insert "\n"))

(defun classicist-search-tab--kind-label (kind)
  "The letter of KIND."
  (pcase kind ('word "W") ('lemma "L") ('category "G")))

(defun classicist-search-tab--draw-row (row index)
  "Draw ROW, the INDEX-th, on its line or two."
  (let ((kinds (classicist-search-tab--kinds))
        (kind (plist-get row :kind)))
    ;; AND OR NOT, for every row after the first, which must appear.
    (if (= index 0)
        (widget-insert "      ")
      (classicist-search-tab--button
       (if (plist-get row :negate) "not" "and")
       (classicist-search-tab--redraw-after
        (lambda (_)
          (classicist-search-tab--set-row index :negate
                                          (not (plist-get row :negate)))))
       "Must appear, or must not")
      (widget-insert " "))
    ;; THE KIND: a button for each the corpus answers, the rest greyed.
    (dolist (one '(word lemma category))
      (let ((label (format "(%s) %s" (if (eq one kind) "*" " ")
                           (classicist-search-tab--kind-label one))))
        (if (and (memq one kinds) (not (eq one kind)))
            ;; NO BRACKETS: push-button takes them from these two, and
            ;; `( ) L' is already a button by its look.
            (let ((widget-push-button-prefix "")
                  (widget-push-button-suffix ""))
             (widget-create 'push-button
                           :notify (let ((one one))
                                     (lambda (&rest _)
                                       (classicist-search-tab--sync)
                                       (classicist-search-tab--set-row
                                        index :kind one)
                                       (classicist-search-tab--set-row
                                        index :value "")
                                       (classicist-search-tab--render index)))
                           label))
          (widget-insert (if (memq one kinds) label
                           (propertize label 'face 'shadow)))))
      (widget-insert " "))
    (widget-insert " ")
    (pcase kind
      ('category
       ;; A CATEGORY IS CHOSEN, NOT TYPED: Diorisis' own prompt completes on
       ;; the corpus' values, one feature at a time.
       (widget-insert (format "%-22s " (let ((v (plist-get row :value)))
                                         (if (string-empty-p v) "…" v))))
       (classicist-search-tab--button
        "choose" (classicist-search-tab--redraw-after
                  (lambda (_)
                    (classicist-search-tab--set-row
                     index :value
                     (diorisis-read-morphology "Analysed: "))))
        "Choose the features"))
      (_
       (let ((field (widget-create 'editable-field
                                   :size 22 :format "%v"
                                   (or (plist-get row :value) ""))))
         (classicist-search-tab--put
          :fields (cons (list field index :value)
                        (classicist-search-tab--get :fields))))
       (widget-insert " ")
       (if (eq kind 'lemma)
           (classicist-search-tab--draw-lemma-buttons row index)
         (widget-create 'checkbox
                        :notify (lambda (widget &rest _)
                                  (classicist-search-tab--set-row
                                   index :whole (widget-value widget)))
                        (plist-get row :whole))
         (widget-insert " whole word"))))
    (widget-insert "  ")
    (classicist-search-tab--button
     "x" (classicist-search-tab--redraw-after
          (lambda (_)
            (let ((rows (classicist-search-tab--get :rows)))
              (classicist-search-tab--put
               :rows (or (append (seq-take rows index)
                                 (seq-drop rows (1+ index)))
                         (list (classicist-search-tab--row)))))))
     "Delete this row")
    (widget-insert "\n")
    ;; WHERE IT STANDS, for every row after the first.
    (unless (= index 0)
      (widget-insert (if (plist-get row :negate) "          not within "
                       "          within "))
      (let ((field (widget-create 'editable-field
                                  :size 3 :format "%v"
                                  (let ((w (plist-get row :within)))
                                    (if w (number-to-string w) "")))))
        (classicist-search-tab--put
         :fields (cons (list field index :within)
                       (classicist-search-tab--get :fields))))
      (widget-insert (format " %s  "
                             (if (equal (classicist-search-tab--get :corpus)
                                        "diorisis")
                                 (symbol-name (or (classicist-search-tab--get
                                                   :count)
                                                  'words))
                               "words")))
      (classicist-search-tab--button
       (car (rassq (or (plist-get row :relation) 'near)
                   classicist-search-tab--relations))
       (classicist-search-tab--redraw-after
        (lambda (event)
          (let ((chosen (widget-choose "Where it stands"
                                       classicist-search-tab--relations
                                       event)))
            (when chosen
              (classicist-search-tab--set-row index :relation chosen)))))
       "Where it stands from the first")
      (widget-insert " the first   ")
      (widget-insert (propertize "(empty: anywhere in it)" 'face 'shadow))
      (widget-insert "\n"))))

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
   (cond ((plist-get row :picked)
          (format "%d picked" (length (plist-get row :picked))))
         ((plist-get row :morph) (format "as %s" (plist-get row :morph)))
         (t "all forms"))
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
  "What the query falls within, the count for Diorisis, and the authors."
  (if (equal (classicist-search-tab--get :corpus) "diorisis")
      (progn
        (widget-insert "Within one sentence   Count in ")
        (classicist-search-tab--button
         (symbol-name (or (classicist-search-tab--get :count) 'words))
         (classicist-search-tab--redraw-after
          (lambda (_)
            (classicist-search-tab--put
             :count (if (eq (classicist-search-tab--get :count) 'nodes)
                        'words 'nodes))))
         "Words, or nodes, which count the punctuation too")
        (widget-insert "   Authors: the whole of Diorisis"))
    (widget-insert "Within ")
    (classicist-search-tab--button
     (let ((context (or (classicist-search-tab--get :context) "sentence")))
       (or (car (rassoc context classicist-search-tab--contexts))
           (if (string-match-p "\\`[0-9]+" context)
               (format "%s" context) context)))
     (classicist-search-tab--redraw-after
      (lambda (event)
        (let ((chosen (widget-choose "Within" classicist-search-tab--contexts
                                     event)))
          (when chosen
            (classicist-search-tab--put
             :context (if (eq chosen 'lines)
                          (let ((n (read-number "How many lines: " 3)))
                            (format "%d line%s" n (if (= n 1) "" "s")))
                        chosen))))))
     "What the whole query must fall within")
    (widget-insert "   Authors ")
    (classicist-search-tab--button
     (classicist-search-tab--authors-said)
     (lambda (event) (classicist-search-tab--choose-authors event))
     "The whole corpus, or authors and works")))

(defun classicist-search-tab--authors-said ()
  "The authors this form will search, in words."
  (let ((authors (classicist-search-tab--get :authors)))
    (cond ((null authors) "ask when searching")
          ((eq authors 'whole) "the whole corpus")
          (t (let* ((name (plist-get authors :name))
                    (chosen (plist-get authors :authors))
                    ;; A LIST OF AUTHORS IS A VECTOR; with works chosen it is
                    ;; a plist of author and works, two entries an author.
                    (n (if (vectorp chosen) (length chosen)
                         (/ (length chosen) 2))))
               (if (and (stringp name) (not (string-empty-p name)))
                   name
                 (format "%d author%s" n (if (= n 1) "" "s"))))))))

(defun classicist-search-tab--choose-authors (event)
  "Choose the authors before searching; EVENT is the click.
BY THE BASE\\='S ROUTE, the one every search takes, whose corpus transient
chooses authors by hand, by a regexp, a saved corpus or the TLG\\='s criteria,
and offers the authors and works to edit."
  (classicist-search-tab--sync)
  (let ((chosen (widget-choose "Authors"
                               '(("ask when searching" . ask)
                                 ("the whole corpus" . whole)
                                 ("choose now" . choose))
                               event))
        (form (current-buffer)))
    (pcase chosen
      ('ask (classicist-search-tab--put :authors nil)
            (classicist-search-tab--render))
      ('whole (classicist-search-tab--put :authors 'whole)
              (classicist-search-tab--render))
      ('choose
       (let ((type (classicist-search-tab--get :corpus)))
         ;; WITHOUT ITS QUESTION: `choose now' has answered it.
         (cl-letf (((symbol-function 'diogenes--search-whole-p)
                    (lambda (&rest _) nil)))
           (diogenes--search-select-authors
            type nil
            (lambda (corpus)
              (when (buffer-live-p form)
                (with-current-buffer form
                  (classicist-search-tab--put :authors (or corpus 'whole))
                  (classicist-search-tab--render))
                (classicist-search-tab--show-form form))))))))))

(defun classicist-search-tab--draw-actions ()
  "Search, clear, save, load, and a new tab."
  (classicist-search-tab--button
   "Search" (lambda (_) (classicist-search-tab-run)) "C-c C-c")
  (widget-insert " ")
  (classicist-search-tab--button
   "Clear" (lambda (_) (classicist-search-tab-clear)) "C-c C-k")
  (widget-insert " ")
  (classicist-search-tab--button
   "Save" (lambda (_) (call-interactively #'classicist-search-tab-save))
   "C-c C-s")
  (widget-insert " ")
  (classicist-search-tab--button
   "Load" (lambda (_) (classicist-search-tab-load)) "C-c C-l")
  (widget-insert "   ")
  (classicist-search-tab--button
   "New tab" (lambda (_) (classicist-search-tab-new)) "C-c C-n"))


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
        (classicist-search-tab--put :context (or (cadr kept) "sentence")))
      (classicist-search-tab--put :by-lang by-lang))
    ;; THE AUTHORS ARE A CORPUS'S, and another corpus has other authors.
    (classicist-search-tab--put :authors nil)
    (classicist-search-tab--put :corpus corpus)
    (classicist-search-tab--render)))


;;;; Running it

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
                     :value (let ((value (plist-get row :value)))
                              ;; A WHOLE WORD is a space before and after, as
                              ;; in Diogenes' own search box.
                              (if (plist-get row :whole)
                                  (concat " " value " ")
                                value))
                     :lang lang)
               place))
      ('lemma
       (let* ((lemma (plist-get row :value))
              (morph (plist-get row :morph))
              (picked (plist-get row :picked))
              (exclude (plist-get row :exclude))
              (forms (or picked
                         (classicist-query--forms
                          (classicist-query--entries lemma lang) morph)))
              (forms (seq-remove
                      (lambda (form)
                        (member (classicist-query--fold
                                 (classicist-query--as-typed form lang) lang)
                                exclude))
                      forms)))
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

(defun classicist-search-tab-run ()
  "Search for this form\\='s query."
  (interactive)
  (classicist-search-tab--sync)
  (let ((rows (classicist-search-tab--filled
               (classicist-search-tab--get :rows))))
    (unless rows (user-error "Nothing to search for"))
    (when (seq-every-p (lambda (row) (plist-get row :negate)) rows)
      (user-error "Nothing that must appear"))
    (classicist-search-tab--rename-tab (classicist-search-tab--name))
    (if (equal (classicist-search-tab--get :corpus) "diorisis")
        (classicist-search-tab--run-diorisis rows)
      (classicist-search-tab--run-diogenes rows))))

(defun classicist-search-tab--run-diogenes (rows)
  "Search a Diogenes corpus for ROWS, through `classicist-query\\='."
  (let* ((corpus (classicist-search-tab--get :corpus))
         (lang (classicist-search-tab--language))
         (elements (mapcar (lambda (row)
                             (classicist-search-tab--element row lang))
                           rows))
         (all (classicist-search-tab--get :rows))
         (positive (cl-loop for row in rows
                            unless (plist-get row :negate)
                            collect (seq-position all row #'eq)))
         (authors (classicist-search-tab--get :authors))
         (context (or (classicist-search-tab--get :context) "sentence"))
         (query (classicist-search-tab--query-buffer)))
    (classicist-search-tab--put :positive positive)
    (with-current-buffer query
      (setq classicist-query--elements elements
            classicist-query--corpus corpus)
      (setq-local classicist-query-context context)
      (let ((classicist-query--chosen-authors authors))
        (classicist-query-run)))))

(defun classicist-search-tab--run-diorisis (rows)
  "Search Diorisis for ROWS, by `diorisis--run\\='.

EACH ELEMENT STANDS FROM THE ONE BEFORE IT in Diorisis, and from the first in
the TLG\\='s way; with two elements the two are the same.  `Before\\=' is the
first element after the second, so with two elements it is said by swapping
them.  NOT is Diorisis\\=' own and means a word that is something else, not
the absence of one, so it is refused here rather than read the other way."
  (when (seq-some (lambda (row) (plist-get row :negate)) rows)
    (user-error
     "In Diorisis NOT means a word that is something else; leave it out here"))
  (let* ((count (or (classicist-search-tab--get :count) 'words))
         (rows (if (and (= (length rows) 2)
                        (eq (plist-get (nth 1 rows) :relation) 'before))
                   (list (plist-put (copy-sequence (nth 1 rows)) :relation 'after)
                         (plist-put (copy-sequence (nth 0 rows)) :relation 'after))
                 rows))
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
              (list :relation (if (eq (plist-get row :relation) 'after)
                                  'follows 'either)
                    :count count
                    :scope (let ((within (plist-get row :within)))
                             (if within (list 'within within)
                               (list 'sentence)))))))))
    (classicist-search-tab--put :positive nil)
    (diorisis--run (list :elements elements))))


;;;; The results window

;; THE RESULTS GO WHERE THE TAB SAYS, whatever the search would do with them.
;; Diogenes pops its results buffer up and Diorisis shows its own; an entry
;; in `display-buffer-alist', which comes before the action either asks for,
;; puts them in this tab's results window instead.  Only those two buffers:
;; the corpus transient and the corpus being edited go where they always go.

(defun classicist-search-tab--visible-form ()
  "The form buffer shown in the selected frame, or nil."
  (seq-some (lambda (window)
              (let ((buffer (window-buffer window)))
                (and (with-current-buffer buffer
                       (derived-mode-p 'classicist-search-form-mode))
                     buffer)))
            (window-list nil 'no-minibuf)))

(defun classicist-search-tab--results-window (form)
  "The window FORM\\='s results go in, in the selected frame."
  (let ((results (buffer-local-value 'classicist-search-tab--state form)))
    (or (get-buffer-window (plist-get results :results))
        (let ((form-window (get-buffer-window form)))
          (and form-window (window-in-direction 'below form-window))))))

(defun classicist-search-tab--results-buffer-p (buffer-or-name &rest _)
  "Whether BUFFER-OR-NAME is a search\\='s results, with a search tab on screen."
  (let ((name (if (bufferp buffer-or-name) (buffer-name buffer-or-name)
                buffer-or-name)))
    (and (stringp name)
         (string-match-p "\\`\\*\\(?:diogenes-search\\|Diorisis\\*\\'\\)" name)
         (classicist-search-tab--visible-form)
         t)))

(defun classicist-search-tab--display-results (buffer alist)
  "Show BUFFER in the results window of the search tab on screen.
ALIST is `display-buffer\\='\\='s."
  (let* ((form (classicist-search-tab--visible-form))
         (window (and form (classicist-search-tab--results-window form))))
    (when (window-live-p window)
      (with-current-buffer form
        (classicist-search-tab--put :results buffer))
      (window--display-buffer buffer window 'reuse alist))))

(add-to-list 'display-buffer-alist
             '(classicist-search-tab--results-buffer-p
               classicist-search-tab--display-results))


;;;; The forms panel

(defvar-keymap classicist-search-panel-mode-map
  :doc "The forms panel: the widgets' keys."
  :parent widget-keymap)

(define-derived-mode classicist-search-panel-mode nil "Search forms"
  "The forms the results contain, with their counts."
  (setq-local truncate-lines t))

(defun classicist-search-tab--marked (results)
  "The marked words of RESULTS, as ((ELEMENT . ((KEY SHOWN COUNT) ...)) ...).

ELEMENT is the word\\='s place among the elements that must appear, as the
query\\='s marking records it, 0 where Diogenes marked the word itself; KEY
is the word folded, SHOWN as it is printed."
  (let ((found nil))
    (with-current-buffer results
      (let ((lang (if (fboundp 'diogenes--probable-corpus-language)
                      (or (ignore-errors
                            (diogenes--probable-corpus-language
                             (buffer-local-value 'classicist-query--corpus
                                                 classicist-query--source)))
                          "greek")
                    "greek"))
            (pos (point-min)))
        (while (setq pos (text-property-not-all pos (point-max) 'match nil))
          (let* ((end (or (next-single-property-change pos 'match nil
                                                       (point-max))
                          (point-max)))
                 (element (or (get-text-property pos 'classicist-query-element)
                              0))
                 (shown (replace-regexp-in-string
                         "-[ \t]*\n[ \t]*" ""
                         (buffer-substring-no-properties pos end)))
                 (key (classicist-query--fold shown lang))
                 (forms (alist-get element found))
                 (entry (assoc key forms)))
            (if entry
                (cl-incf (nth 2 entry))
              (setf (alist-get element found) (cons (list key shown 1) forms)))
            (setq pos end)))))
    found))

(defun classicist-search-tab--refresh-panel (form results)
  "Draw FORM\\='s forms panel from the marked words of RESULTS."
  (let* ((state (buffer-local-value 'classicist-search-tab--state form))
         (panel (plist-get state :panel))
         (rows (plist-get state :rows))
         (positive (plist-get state :positive))
         (marked (classicist-search-tab--marked results)))
    (when (buffer-live-p panel)
      (with-current-buffer panel
        (let ((inhibit-read-only t))
          (classicist-search-panel-mode)
          (erase-buffer)
          (remove-overlays)
          (setq classicist-search-tab--form form)
          (if (null marked)
              (widget-insert (propertize "No forms marked.\n" 'face 'shadow))
            (cl-loop
             for index in positive
             for element from 0
             for row = (nth index rows)
             for forms = (sort (copy-sequence (alist-get element marked))
                               (lambda (a b) (> (nth 2 a) (nth 2 b))))
             do
             (widget-insert (propertize (format "%s\n" (plist-get row :value))
                                        'face 'classicist-search-tab-heading))
             (dolist (form-entry forms)
               (pcase-let ((`(,key ,shown ,count) form-entry))
                 (if (eq (plist-get row :kind) 'lemma)
                     (progn
                       (widget-create
                        'checkbox
                        :notify (let ((key key) (index index))
                                  (lambda (widget &rest _)
                                    (classicist-search-tab--toggle-form
                                     form index key (widget-value widget))))
                        (not (member key (plist-get row :exclude))))
                       (widget-insert (format " %-12s %d\n" shown count)))
                   (widget-insert (format "    %-12s %d\n" shown count)))))
             (widget-insert "\n"))
            (widget-create 'push-button
                           :notify (lambda (&rest _)
                                     (when (buffer-live-p form)
                                       (with-current-buffer form
                                         (classicist-search-tab-run))))
                           "Search again")
            (widget-insert
             (propertize "\nwithout the forms unticked\n" 'face 'shadow)))
          (widget-setup)
          (goto-char (point-min)))))))

(defun classicist-search-tab--toggle-form (form index key on)
  "In FORM, search row INDEX\\='s form KEY again if ON, leave it out if not."
  (when (buffer-live-p form)
    (with-current-buffer form
      (let* ((row (nth index (classicist-search-tab--get :rows)))
             (exclude (plist-get row :exclude)))
        (classicist-search-tab--set-row
         index :exclude (if on (delete key (copy-sequence exclude))
                          (cl-adjoin key exclude :test #'equal)))))))

(defun classicist-search-tab--on-finished (results)
  "Draw the forms panel of the tab whose search made RESULTS."
  (let* ((query (and (buffer-live-p results)
                     (buffer-local-value 'classicist-query--source results)))
         (form (and (buffer-live-p query)
                    (buffer-local-value 'classicist-search-tab--form query))))
    (when (buffer-live-p form)
      (classicist-search-tab--refresh-panel form results))))

(add-hook 'classicist-query-finished-functions
          #'classicist-search-tab--on-finished)


;;;; Tabs

(defun classicist-search-tab--rename-tab (name)
  "Call the tab of the form in the selected window NAME."
  (when (fboundp 'tab-bar-rename-tab)
    (tab-bar-rename-tab name)
    (classicist-search-tab--put :tab name)))

(defun classicist-search-tab--show-form (form)
  "Select FORM\\='s tab and its window."
  (let ((name (buffer-local-value 'classicist-search-tab--state form)))
    (setq name (plist-get name :tab))
    (when (and name (fboundp 'tab-bar-select-tab-by-name)
               (seq-find (lambda (tab) (equal (alist-get 'name tab) name))
                         (funcall tab-bar-tabs-function)))
      (tab-bar-select-tab-by-name name))
    (let ((window (get-buffer-window form)))
      (if window (select-window window) (switch-to-buffer form)))))

(defun classicist-search-tab--lay-out (form panel results)
  "Show FORM, PANEL and RESULTS in the selected tab, as the search tab does."
  (delete-other-windows)
  (switch-to-buffer form)
  (let* ((form-window (selected-window))
         (panel-window (split-window form-window -26 'left))
         (results-window (split-window
                          form-window
                          (- (round (* 0.55 (window-total-height form-window))))
                          'below)))
    (set-window-buffer panel-window panel)
    (set-window-buffer results-window results)
    (select-window form-window)))

(defun classicist-search-tab--new-buffers ()
  "A form, a forms panel and an empty results buffer, for a new tab."
  (let ((form (generate-new-buffer "*Search*"))
        (panel (generate-new-buffer "*Search forms*"))
        (results (generate-new-buffer "*Search results*")))
    (with-current-buffer results
      (special-mode)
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
            (list :corpus "tlg"
                  :rows (list (classicist-search-tab--row))
                  :context "sentence" :count 'words
                  :panel panel :results results))
      (classicist-search-tab--render))
    (push form classicist-search-tab--forms)
    (list form panel results)))

;;;###autoload
(defun classicist-search-tab (&optional new)
  "Go to the search tab used last, or open one; with NEW, always a new one."
  (interactive "P")
  (setq classicist-search-tab--forms
        (seq-filter #'buffer-live-p classicist-search-tab--forms))
  (let ((form (and (not new) (car classicist-search-tab--forms))))
    (if form
        (let ((tab (plist-get (buffer-local-value 'classicist-search-tab--state
                                                  form)
                              :tab)))
          (if (and tab (seq-find (lambda (one) (equal (alist-get 'name one) tab))
                                 (funcall tab-bar-tabs-function)))
              (classicist-search-tab--show-form form)
            ;; THE TAB WAS CLOSED and the form kept: a tab for it again.
            (tab-bar-new-tab)
            (let ((state (buffer-local-value 'classicist-search-tab--state form)))
              (classicist-search-tab--lay-out form (plist-get state :panel)
                                              (plist-get state :results)))
            (with-current-buffer form
              (classicist-search-tab--rename-tab
               (or tab (classicist-search-tab--name))))))
      (pcase-let ((`(,form ,panel ,results)
                   (classicist-search-tab--new-buffers)))
        (tab-bar-new-tab)
        (classicist-search-tab--lay-out form panel results)
        (with-current-buffer form
          (classicist-search-tab--rename-tab
           (if (cdr classicist-search-tab--forms)
               (format "Search %d" (length classicist-search-tab--forms))
             "Search")))))))

;;;###autoload
(defun classicist-search-tab-new ()
  "Open another search tab, with its own query, results and forms panel."
  (interactive)
  (classicist-search-tab t))

(defun classicist-search-tab-clear ()
  "Take every row off this form."
  (interactive)
  (classicist-search-tab--put :rows (list (classicist-search-tab--row)))
  (classicist-search-tab--put :fields nil)
  (classicist-search-tab--render))

(defun classicist-search-tab-quit ()
  "Close this search tab.  The form is kept, and `classicist-search-tab\\='
opens a tab for it again."
  (interactive)
  (when (fboundp 'tab-bar-close-tab) (tab-bar-close-tab)))


;;;; Saving

;; WITH THE OTHER SAVED SEARCHES, in the format `classicist-query-save' and
;; Diorisis use, so that the three are one list.  A spec from here carries
;; `:rows', which is the form exactly -- whole words, unticked forms and all --
;; and, for a Diogenes corpus, `:elements' too, so that `classicist-query-open'
;; can open it as well.

(defun classicist-search-tab-save (name)
  "Save this form\\='s query as NAME."
  (interactive (list (read-string "Save this search as: ")))
  (classicist-search-tab--sync)
  (unless (fboundp 'diorisis--saved-file)
    (user-error "The Diorisis feature holds the saved searches"))
  (let* ((corpus (classicist-search-tab--get :corpus))
         (rows (classicist-search-tab--get :rows))
         (lang (classicist-search-tab--language))
         (elements (unless (equal corpus "diorisis")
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
                  :whole (and (string-prefix-p " " value)
                              (string-suffix-p " " value)))
          (list :kind 'lemma :value value :morph (plist-get element :morph)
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
  (classicist-search-tab--put :context (or (plist-get spec :context)
                                           "sentence"))
  (classicist-search-tab--put :count (or (plist-get spec :count) 'words))
  (classicist-search-tab--put :authors nil)
  (classicist-search-tab--put
   :rows (or (plist-get spec :rows)
             (classicist-search-tab--rows-of (plist-get spec :elements))
             (list (classicist-search-tab--row))))
  (classicist-search-tab--put :fields nil)
  (classicist-search-tab--render))

;;;###autoload
(defun classicist-search-tab-open-spec (spec)
  "Open SPEC, a search saved from a search tab, in a search tab.
For `classicist-query-open' and Diorisis\\=' opener, which hand such a
search here."
  (classicist-search-tab)
  (let ((form (classicist-search-tab--visible-form)))
    (when form
      (with-current-buffer form
        (classicist-search-tab--load-spec spec)))))


;;;; Evil

;; EMACS STATE, as for every buffer of this suite that is read with keys of
;; its own: in normal state `x', `d' and RET are evil's, and typing in a field
;; would be a command.
(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-search-form-mode 'emacs)
  (evil-set-initial-state 'classicist-search-panel-mode 'emacs))

(provide 'classicist-search-tab)
;;; classicist-search-tab.el ends here
