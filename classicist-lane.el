;;; classicist-lane.el --- Lane's Arabic-English Lexicon -*- lexical-binding: t; -*-

;; Copyright (C) 2027 Victor Gonçalves de Sousa
;;
;; Author: Victor Gonçalves de Sousa <victor2971@gmail.com>
;; Keywords: classics, philology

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

;; EDWARD WILLIAM LANE, An Arabic-English Lexicon (London, 1863-93), from a file
;; that `lane-index.py\=' makes of the text of the Perseus Digital Library as
;; Naveed ul Islam corrects it.
;;
;; BY ROOTS.  The lexicon has an article for a root, with the forms of the verb
;; and then the nouns, and a whole article is shown, with point at the entry
;; asked for.  A word need not be a headword: what the grammar of the Arabic
;; texts knows of it (see classicist-arabic-search.el) leads to its lemma, and
;; where Lane has no entry for that to its root.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'classicist-groups)
(require 'classicist-glossga)
(require 'classicist-arabic)
(require 'classicist-arabic-search)

(declare-function classicist-display-buffer "classicist-windows" t t)
(declare-function evil-set-initial-state "evil-core" (mode state))
(declare-function transient-get-suffix "transient" t t)
(declare-function transient-append-suffix "transient" t t)

(defvar classicist-menu-defined-hook)

(defcustom classicist-lane-directory nil
  "The folder of Lane\='s lexicon, or nil for `classicist/Lane\=' among the data.
`lane-index.py\=', given this folder, puts the text there and makes of it the
file `lane.db\=', which is what is read."
  :type '(choice (const :tag "In the user's data directory" nil) directory)
  :group 'classicist-arabic)

(defface classicist-lane-headword
  '((t :inherit (bold classicist-glossga-arabic)))
  "Face for the word an entry is about."
  :group 'classicist-arabic)

(defface classicist-lane-form
  '((t :inherit (bold font-lock-keyword-face)))
  "Face for the number of a verb\='s form."
  :group 'classicist-arabic)

(defface classicist-lane-reference
  '((t :inherit (link classicist-glossga-arabic)))
  "Face for a word that has an entry of its own."
  :group 'classicist-arabic)

;;;; The file

(defun classicist-lane--directory ()
  "The folder of the lexicon, whether or not it is there."
  (expand-file-name
   (or classicist-lane-directory
       (let ((data (getenv "XDG_DATA_HOME")))
         (file-name-concat (if (or (null data) (string-empty-p data))
                               "~/.local/share"
                             data)
                           "classicist" "Lane")))))

(defvar classicist-lane--connection nil
  "The open database, as (FILE MODIFIED . HANDLE).")

(defun classicist-lane--select (query &rest values)
  "The rows QUERY has in the lexicon, with VALUES."
  (unless (and (fboundp 'sqlite-available-p) (sqlite-available-p))
    (user-error "This Emacs cannot read SQLite: 29 or later, built with it"))
  (let ((file (expand-file-name "lane.db" (classicist-lane--directory))))
    (unless (file-readable-p file)
      (user-error "No lexicon there; `python3 lane-index.py \"%s\"' makes it"
                  (abbreviate-file-name (classicist-lane--directory))))
    (let ((modified (file-attribute-modification-time (file-attributes file))))
      (unless (and (equal file (car classicist-lane--connection))
                   (equal modified (cadr classicist-lane--connection))
                   (sqlitep (cddr classicist-lane--connection)))
        (when (sqlitep (cddr classicist-lane--connection))
          (sqlite-close (cddr classicist-lane--connection)))
        (setq classicist-lane--connection
              (cons file (cons modified (sqlite-open file))))))
    (sqlite-select (cddr classicist-lane--connection) query values)))

;;;; Finding

;; A PLACE in the lexicon is (ROOT . ENTRY), the numbers of both, ENTRY nil for
;; the article as a whole.

(defun classicist-lane--roots (key)
  "The articles of the root whose letters are KEY, the fullest first."
  (mapcar (lambda (row) (list (car row)))
          (classicist-lane--select
           (concat "SELECT k.root FROM root_key k WHERE k.key = ?"
                   " ORDER BY k.rank, (SELECT count(*) FROM entry e"
                   " WHERE e.root = k.root) DESC, k.root")
           key)))

(defun classicist-lane--bare (head word)
  "HEAD, as an entry has it, without what is no part of it beside WORD.
That is a second word, and the `him\=' after a verb."
  (let ((head (car (split-string (or head "") " ")))
        (size (length (classicist-glossga--arabic-key word))))
    ;; THE MATCH LAST, folding a word being matching too.
    (if (and (= (1+ size) (length (classicist-glossga--arabic-key head)))
             (string-match "ه[\u064b-\u0652]*\\'" head))
        (substring head 0 (match-beginning 0))
      head)))

(defun classicist-lane--entries (word &optional full rank kind)
  "The places whose headword is WORD, in Arabic letters, the likeliest first.
FULL as for `classicist-arabic--may-be-p\='.  With RANK 1, the entries that send
the reader to WORD.  KIND is `verb\=' or `noun\=' where it is known."
  (mapcar
   #'car
   (seq-sort-by
    #'cdr #'<
    (cl-loop for (entry root head form)
             in (classicist-lane--select
                 (concat "SELECT e.id, e.root, e.word, e.form FROM word w"
                         " JOIN entry e ON e.id = w.entry"
                         " WHERE w.key = ? AND w.rank = ? ORDER BY e.id")
                 (classicist-glossga--arabic-key word) (or rank 0))
             for verb = (not (string-empty-p form))
             when (or (eql rank 1)
                      (classicist-arabic--may-be-p
                       word (classicist-lane--bare head word) full))
             collect (cons (cons root entry)
                           (+ (if (and kind (not (eq verb (eq kind 'verb)))) 2 0)
                              ;; A PHRASE after the word alone.
                              (if (and (not verb) (string-search " " head))
                                  1 0)))))))

(defun classicist-lane--of-lemma (lemma)
  "Where LEMMA is, a plist as `classicist-arabic--lemmas\=' has it.
Its entries in the article of its root, or those elsewhere and that article."
  (let* ((roots (classicist-lane--roots
                 (classicist-glossga--arabic-key
                  (string-replace " " "" (plist-get lemma :root)))))
         (entries (classicist-lane--entries
                   (classicist-arabic--lemma-name lemma) nil nil
                   (if (equal (plist-get lemma :pos) "verb") 'verb 'noun)))
         (among (seq-filter (lambda (place) (assq (car place) roots)) entries)))
    (or among
        (and roots (classicist-lane--misprinted lemma (caar roots)))
        (append entries (take 1 roots)))))

(defun classicist-lane--undotted (word)
  "The letters of WORD, those alike but for their dots made one."
  (let ((key (classicist-glossga--arabic-key word)))
    (pcase-dolist (`(,one . ,others)
                   '((?ب ?ت ?ث ?ن ?ي) (?ف ?ق) (?ح ?ج ?خ) (?د ?ذ) (?ر ?ز)
                     (?س ?ش) (?ص ?ض) (?ط ?ظ) (?ع ?غ) (?ه ?ة)))
      (dolist (other others)
        (setq key (subst-char-in-string other one key))))
    key))

(defun classicist-lane--misprinted (lemma root)
  "The entry of the article ROOT that is LEMMA but for its dots, as a list.
The text has a few headwords with a letter misread, fa for qaf above all."
  (let ((name (classicist-arabic--lemma-name lemma)))
    (cl-loop with sought = (classicist-lane--undotted name)
             for (id word) in (classicist-lane--select
                               "SELECT id, word FROM entry WHERE root = ? ORDER BY n"
                               root)
             when (and (equal sought (classicist-lane--undotted word))
                       (classicist-arabic--may-be-p name word))
             return (list (cons root id)))))

(defun classicist-lane--entries-first (&rest places)
  "The lists PLACES as one, what is an article as a whole at the end."
  (let ((places (apply #'append places)))
    (append (seq-filter #'cdr places) (seq-remove #'cdr places))))

(defun classicist-lane--find (word &optional full)
  "Where WORD, in Arabic letters, is in the lexicon, the likeliest first.
FULL as for `classicist-arabic--may-be-p\='."
  (let* ((letters (split-string word))
         (lemmas (and (length= letters 1)
                      ;; WITHOUT THE ARABIC TEXTS there is no grammar.
                      (ignore-errors (classicist-arabic--lemmas word full))))
         (lemmas (seq-remove (lambda (lemma)
                               (equal (plist-get lemma :pos) "noun_prop"))
                             lemmas)))
    (seq-uniq
     (if (and (length> letters 1)
              (seq-every-p (lambda (one)
                             (= 1 (length (classicist-arabic--spelled one))))
                           letters))
         ;; LETTERS APART are a root.
         (classicist-lane--roots
          (classicist-glossga--arabic-key (string-join letters)))
       (let ((word (car letters)))
         (or (classicist-lane--entries-first
              (mapcan #'classicist-lane--of-lemma
                      ;; THE LEMMA AS TYPED, where it is one; else what it can be
                      ;; a form of.
                      (or (seq-filter (lambda (lemma)
                                        (eql 1 (plist-get lemma :same)))
                                      lemmas)
                          lemmas))
              (classicist-lane--entries word full))
             (seq-some (lambda (key) (classicist-lane--entries key))
                       (classicist-glossga--arabic-candidates word))
             (classicist-lane--entries word nil 1)
             (classicist-lane--roots
              (classicist-glossga--arabic-key word))))))))

;;;; Showing

(defvar-local classicist-lane--shown nil
  "What this buffer shows, as (PLACE . OTHERS), places all.")

(defvar-local classicist-lane--before nil
  "What it showed before, the latest first.")

(defvar-keymap classicist-lane-mode-map
  :doc "Keys in an article of Lane\='s lexicon."
  :parent special-mode-map
  "RET" #'classicist-lane-follow
  "TAB" #'forward-button
  "<backtab>" #'backward-button
  "n" #'classicist-lane-next
  "p" #'classicist-lane-previous
  "N" #'classicist-lane-next-root
  "P" #'classicist-lane-previous-root
  "j" #'classicist-lane-goto
  "s" #'classicist-lane-lookup
  "l" #'classicist-lane-back
  "S" #'classicist-lane-search-texts
  "x" #'classicist-lane-glossarium
  "?" #'describe-mode)

(define-derived-mode classicist-lane-mode special-mode "Lane"
  "An article of Lane\='s Arabic-English Lexicon, all the entries of a root.

\\{classicist-lane-mode-map}"
  (setq-local bidi-paragraph-direction 'left-to-right)
  (setq-local line-spacing 0.15)
  (setq truncate-lines nil
        word-wrap t))

(defun classicist-lane--root-button (place label)
  "Insert LABEL as a button that shows PLACE."
  (insert-text-button label
                      'face 'classicist-lane-reference 'follow-link t
                      'action (lambda (_) (classicist-lane--show (list place))))
  (insert "\u200e"))

(defun classicist-lane--label (place)
  "What PLACE is called."
  (or (and (cdr place)
           (caar (classicist-lane--select
                  "SELECT iif(word = '', form, word) FROM entry WHERE id = ?"
                  (cdr place))))
      (caar (classicist-lane--select "SELECT root FROM root WHERE id = ?"
                                     (car place)))))

(defun classicist-lane--insert-entry (id text spans)
  "Insert the entry ID, its TEXT marked as SPANS say."
  (let ((start (point)))
    (insert text)
    (pcase-dolist (`(,kind ,from ,to) spans)
      (let ((from (+ start from)) (to (+ start to)))
        (if (eq kind 'x)
            (make-text-button from to
                              'face 'classicist-lane-reference 'follow-link t
                              'help-echo "Go to its entry"
                              'action (lambda (_) (classicist-lane-follow)))
          (add-face-text-property
           from to (pcase kind
                     ('h 'classicist-lane-headword)
                     ('n 'classicist-lane-form)
                     ('a 'classicist-glossga-arabic)
                     ('i 'italic)
                     (_ 'shadow))))))
    (insert "\n\n")
    (put-text-property start (point) 'classicist-lane-entry id)))

(defun classicist-lane--draw (place others)
  "Write the article of PLACE into this buffer, and name the OTHERS."
  (pcase-let ((inhibit-read-only t)
              (`((,name ,page))
               (classicist-lane--select
                "SELECT root, page FROM root WHERE id = ?" (car place))))
    (erase-buffer)
    ;; SAID AGAIN ABOVE, the entry asked for being far down in a long article.
    (setq header-line-format
          (string-replace
           "%" "%%"
           (concat " " (propertize name 'face 'bold)
                   (format "\u200e   Lane, p. %d" page)
                   (and others
                        (concat "   or: "
                                (mapconcat #'classicist-lane--label others
                                           "\u200e, ")
                                "\u200e")))))
    (insert (propertize name 'face 'classicist-lane-headword)
            (propertize (format "\u200e   Lane, p. %d" page) 'face 'shadow) "\n")
    (when others
      (insert (propertize "It can also be  " 'face 'shadow))
      (seq-do-indexed (lambda (other n)
                        (when (> n 0) (insert ",  "))
                        (classicist-lane--root-button
                         other (classicist-lane--label other)))
                      others)
      (insert "\n"))
    (insert "\n")
    (pcase-dolist (`(,id ,text ,spans)
                   (classicist-lane--select
                    "SELECT id, text, spans FROM entry WHERE root = ? ORDER BY n"
                    (car place)))
      (classicist-lane--insert-entry id text (car (read-from-string spans))))
    (goto-char (or (and (cdr place)
                        (text-property-any (point-min) (point-max)
                                           'classicist-lane-entry (cdr place)))
                   (point-min)))))

(defun classicist-lane--show (places &optional back)
  "Show the first of PLACES, and name the rest.
What was shown before is kept to go back to, unless this is going BACK."
  (let ((buffer (get-buffer-create "*Lane*"))
        (what (cons (car places) (take 8 (cdr places)))))
    (with-current-buffer buffer
      (unless (derived-mode-p 'classicist-lane-mode) (classicist-lane-mode))
      (unless (or back (null classicist-lane--shown)
                  (equal what classicist-lane--shown))
        (push classicist-lane--shown classicist-lane--before))
      (setq classicist-lane--shown what)
      (classicist-lane--draw (car what) (cdr what)))
    (cond ((eq buffer (window-buffer)))
          ((fboundp 'classicist-display-buffer)
           (classicist-display-buffer buffer :kind 'dictionary))
          (t (pop-to-buffer buffer)))
    (when-let* ((window (get-buffer-window buffer)))
      (with-selected-window window
        (goto-char (with-current-buffer buffer (point)))
        (when (cdar what) (recenter (min 3 (/ (window-height) 4))))))
    buffer))

;;;; Commands

;;;###autoload
(defun classicist-lane-lookup (typed)
  "Show the article of Lane\='s lexicon that has TYPED, a word or a root.
Arabic letters, or Latin ones as `classicist-arabic-input\=' has them.  A root
can be typed as letters apart."
  (interactive (list (classicist-arabic--read "Look up in Lane")))
  (let ((places (classicist-lane--find (classicist-arabic-to-script typed)
                                       (not (classicist-glossga--arabic-p typed)))))
    (unless places
      (user-error "Nothing in Lane for %s" (classicist-arabic-to-script typed)))
    (classicist-lane--show places)))

;;;###autoload
(defun classicist-lane-here ()
  "Show what Lane\='s lexicon has for the Arabic word at point.
Among the places of a search it is the word that was searched for, and in the
Glossarium the Arabic of the pair."
  (interactive)
  (let* ((asked (and (derived-mode-p 'classicist-arabic-search-mode)
                     classicist-arabic-search--asked))
         (lemma (and asked (classicist-arabic-search--grammar-p)
                     (car (plist-get asked :lemmas)))))
    (cond
     ((stringp lemma) (classicist-lane-lookup lemma))
     (lemma (classicist-lane--show
             (or (classicist-lane--of-lemma lemma)
                 (user-error "Nothing in Lane for %s"
                             (classicist-arabic--lemma-name lemma)))))
     (asked (classicist-lane-lookup (car (split-string (plist-get asked :typed)))))
     ((derived-mode-p 'classicist-glossga-mode)
      (classicist-lane-lookup
       (or (plist-get (classicist-glossga--row-here) :arabic)
           (user-error "No Arabic word here"))))
     (t (classicist-lane-lookup
         (or (classicist-lane--word-at-point)
             (user-error "No Arabic word at point")))))))

(defun classicist-lane--word-at-point ()
  "The Arabic word at point, or nil."
  (save-excursion
    (skip-chars-backward "\u0620-\u065f\u066e-\u06d3\u200c-\u200f")
    (and (looking-at classicist-arabic--word-regexp)
         (let ((word (classicist-arabic--spelled (match-string 0))))
           (and (classicist-glossga--arabic-p word) word)))))

(defun classicist-lane-follow ()
  "Go to the entry of the Arabic word at point, in this article if it is here."
  (interactive nil classicist-lane-mode)
  (let* ((word (or (classicist-lane--word-at-point)
                   (user-error "No Arabic word at point")))
         (root (caar classicist-lane--shown))
         (entries (classicist-lane--entries word))
         (here (seq-find (lambda (place) (eql root (car place))) entries)))
    (if here
        (classicist-lane--show (list here))
      (classicist-lane-lookup word))))

(defun classicist-lane--entry-here ()
  "The entry point is in, or the one that follows."
  (or (get-text-property (point) 'classicist-lane-entry)
      (when-let* ((next (next-single-property-change
                         (point) 'classicist-lane-entry)))
        (get-text-property next 'classicist-lane-entry))))

(defun classicist-lane-next ()
  "Go to the next entry."
  (interactive nil classicist-lane-mode)
  (let ((next (next-single-property-change (point) 'classicist-lane-entry)))
    (if (and next (get-text-property next 'classicist-lane-entry))
        (goto-char next)
      (user-error "The last entry; `N' for the next root"))))

(defun classicist-lane-previous ()
  "Go to the beginning of this entry, or to the one before."
  (interactive nil classicist-lane-mode)
  (let ((before (previous-single-property-change (point) 'classicist-lane-entry)))
    (if (and before (get-text-property before 'classicist-lane-entry))
        (goto-char before)
      (goto-char (point-min)))))

(defun classicist-lane--beside-root (query)
  "Show the root QUERY finds from this one, in the order of the lexicon."
  (let ((id (caar (classicist-lane--select query (caar classicist-lane--shown)))))
    (unless id (user-error "No root beyond this one"))
    (classicist-lane--show (list (list id)))))

(defun classicist-lane-next-root ()
  "Show the article after this one."
  (interactive nil classicist-lane-mode)
  (classicist-lane--beside-root "SELECT min(id) FROM root WHERE id > ?"))

(defun classicist-lane-previous-root ()
  "Show the article before this one."
  (interactive nil classicist-lane-mode)
  (classicist-lane--beside-root "SELECT max(id) FROM root WHERE id < ?"))

(defun classicist-lane-goto ()
  "Go to an entry of this article, which is asked for."
  (interactive nil classicist-lane-mode)
  (let ((id (classicist-arabic--choose
             "Entry: "
             (cl-loop for (id form word n)
                      in (classicist-lane--select
                          (concat "SELECT id, form, word, n FROM entry"
                                  " WHERE root = ? ORDER BY n")
                          (caar classicist-lane--shown))
                      collect (cons (format "%d  %s\u200e%s" (1+ n) word
                                            (if (string-empty-p form) ""
                                              (format "  (form %s)" form)))
                                    id)))))
    (goto-char (or (text-property-any (point-min) (point-max)
                                      'classicist-lane-entry id)
                   (point)))))

(defun classicist-lane-back ()
  "Show again what this buffer showed before."
  (interactive nil classicist-lane-mode)
  (let ((what (pop classicist-lane--before)))
    (unless what (user-error "Nothing was shown before this"))
    (classicist-lane--show what t)))

(defun classicist-lane--headword-here ()
  "The headword of the entry point is in."
  (let ((entry (or (classicist-lane--entry-here) (user-error "No entry here"))))
    (classicist-arabic--spelled
     (car (split-string (classicist-lane--label (cons nil entry)) " ")))))

(defun classicist-lane-search-texts ()
  "Search the Arabic translations for the headword of this entry, by lemma."
  (interactive nil classicist-lane-mode)
  (let ((classicist-arabic-search-forms 'lemma))
    (classicist-arabic-search (classicist-lane--headword-here))))

(defun classicist-lane-glossarium ()
  "Show which Greek the Glossarium has for the headword of this entry."
  (interactive nil classicist-lane-mode)
  (classicist-glossga-lookup
   (classicist-glossga--arabic-key (classicist-lane--headword-here))))

;;;; Where it is reached from

(keymap-set classicist-arabic-text-mode-map "L" #'classicist-lane-here)
(keymap-set classicist-arabic-search-mode-map "L" #'classicist-lane-here)
(keymap-set classicist-glossga-mode-map "L" #'classicist-lane-here)

(defun classicist-lane--add-to-diogenes-menu ()
  "Put the lexicon in Diogenes\=' menu, after the Glossarium."
  (when (and (classicist-feature-p 'arabic)
             (get 'diogenes 'transient--prefix)
             (fboundp 'transient-append-suffix)
             (not (ignore-errors (transient-get-suffix 'diogenes "ln"))))
    (ignore-errors
      (transient-append-suffix 'diogenes "la"
        '("ln" "Look up an Arabic word in Lane" classicist-lane-lookup)))))

;; AFTER THE GLOSSARIUM'S, whose line this one follows.
(add-hook 'classicist-menu-defined-hook
          #'classicist-lane--add-to-diogenes-menu 50)
(classicist-lane--add-to-diogenes-menu)

(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-lane-mode 'emacs))

(provide 'classicist-lane)
;;; classicist-lane.el ends here
