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

(require 'button)
(require 'cl-lib)
(require 'pulse)
(require 'seq)
(require 'subr-x)
(require 'classicist-groups)
(require 'classicist-glossga)
(require 'classicist-arabic)
(require 'classicist-arabic-search)
(require 'classicist-wiktionary)

(declare-function classicist-arabic-parse--over "classicist-arabic-parse"
                  (word place))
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

(declare-function classicist-arabic-parse "classicist-arabic-parse" (typed))
(declare-function classicist-arabic-parse--readings "classicist-arabic-parse")

(defconst classicist-lane--small-words
  (mapcan
   (pcase-lambda (`(,entry ,root . ,words))
     (mapcar (lambda (word) (list word entry root)) words))
   '(("ذَا" "ذا" "هٰذَا" "هٰذِهِ" "هٰذَانِ" "هٰكَذَا")
     ("لَا" "l" "لَا")
     ("ل" "l" "لَهُ" "لَهَا" "لَهُمْ" "لَهُمَا" "لَكَ" "لَنَا")
     ("ب" "b" "بِهِ" "بِهَا" "بِهِمْ" "بِهِمَا")
     ("كَ" "ك" "كَمَا") ("فِى" nil "فِي" "فِيمَا") ("قَدْ" nil "قَدْ")
     ("لَمْ" nil "لَمْ") ("إِلَى" nil "إِلَى") ("قَطْ" nil "فَقَطْ")
     ("رُبَّ" nil "رُبَّمَا") ("حِينٌ" nil "حِينَئِذٍ") ("مَعَ" nil "مَعًا")
     ("أَوَّلُ" nil "أَوَّلًا") ("كَثِيرٌ" nil "كَثِيرًا")
     (nil nil "هُوَ" "هِيَ" "هُمْ" "هُمَا" "هُنَّ" "نَحْنُ"
          "الَّذِي" "الَّتِي" "الَّذِينَ" "اللَّذَانِ" "اللَّذَيْنِ"
          "اللَّتَانِ" "اللَّتَيْنِ" "اللَّاتِي" "اللَّوَاتِي"
          "هُنَا" "هُنَاكَ" "هُنَالِكَ" "هَاهُنَا")))
  "The small words, as (WORD ENTRY ROOT): where Lane has each of them.
ENTRY is nil for those it has no entry for.  Their letters are those of other
words too, and a search by these went to the other ones.")

(defun classicist-lane--small-word (word &optional full)
  "What `classicist-lane--small-words\=' has for WORD, `wa-\=' or `fa-\=' before it.
FULL as for `classicist-arabic--may-be-p\='."
  (seq-some
   (lambda (word)
     (let ((key (classicist-arabic--key word)))
       (seq-find (lambda (small)
                   (and (equal key (classicist-arabic--key (car small)))
                        ;; FAQADA is not QAD with FA before it.
                        (not (and (string-suffix-p "\u0652" (car small))
                                  (string-match-p "[\u064e-\u0650]\\'" word)))
                        (classicist-arabic--may-be-p word (car small) full)))
                 classicist-lane--small-words)))
   (cons word
         (and (string-match "\\`[وف][\u064e]?\\(.\\{2,\\}\\)" word)
              (list (match-string 1 word))))))

(defun classicist-lane--small-places (small)
  "Where the entry of SMALL is, one of `classicist-lane--small-words\='."
  (pcase-let* ((`(,_ ,entry ,root) small)
               (ids (and root (mapcar #'car (classicist-lane--select
                                             "SELECT id FROM root WHERE root = ?"
                                             root)))))
    (when entry
      (mapcar (lambda (row) (cons (cadr row) (car row)))
              (seq-filter
               (lambda (row) (or (null root) (memq (cadr row) ids)))
               (classicist-lane--select
                "SELECT id, root FROM entry WHERE word = ? ORDER BY length(text) DESC"
                entry))))))

(defun classicist-lane--find (word &optional full)
  "Where WORD, in Arabic letters, is in the lexicon, the likeliest first.
FULL as for `classicist-arabic--may-be-p\='.  Nil for a small word it lacks."
  (let ((small (and (not (string-search " " (string-trim word)))
                    (classicist-lane--small-word word full))))
    (unless (and small (null (cadr small)))
      (seq-uniq (append (and small (take 1 (classicist-lane--small-places small)))
                        (classicist-lane--find-word word full))))))

(defun classicist-lane--by-others (word)
  "Where WORD is by what the Wiktionary and the Glossarium know of it.
The entry of a lemma it is a form of, or else the article of its root."
  (pcase-let ((`(,lemmas . ,roots) (classicist-wiktionary--leads word)))
    (let ((articles (mapcan (lambda (root)
                              (classicist-lane--roots
                               (classicist-glossga--arabic-key root)))
                            roots)))
      (or (seq-filter
           ;; IN THE ARTICLE OF THE ROOT, where that is known.
           (lambda (place) (or (null articles) (assq (car place) articles)))
           (mapcan #'classicist-lane--entries lemmas))
          articles))))

(defun classicist-lane--find-word (word &optional full)
  "Where WORD is by its lemma, its letters or its root, the likeliest first.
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
             (classicist-lane--by-others word)
             (classicist-lane--entries word nil 1)
             (classicist-lane--roots
              (classicist-glossga--arabic-key word))))))))

;;;; Showing

(defvar-local classicist-lane--shown nil
  "What this buffer shows, as (PLACE . OTHERS), places all.")

;; WHERE THE READER WAS is (SHOWN POINT WINDOW-START), so that going back is to
;; the reference that was followed and not to the head of its entry.
(defvar-local classicist-lane--before nil
  "Where the reader was before, the latest first.")

(defvar-local classicist-lane--after nil
  "Where the reader came back from, the latest first.")

(defvar-local classicist-lane--ids nil "The entries of this article, in order.")
(defvar-local classicist-lane--name "" "The root of this article.")
(defvar-local classicist-lane--page nil "The page this article begins on.")

(defvar-keymap classicist-lane-mode-map
  :doc "Keys in an article of Lane\='s lexicon."
  :parent special-mode-map
  "RET" #'classicist-lane-follow
  "<mouse-2>" #'classicist-lane-follow-mouse
  "TAB" #'classicist-lane-next-link
  "<backtab>" #'classicist-lane-previous-link
  "n" #'classicist-lane-next
  "p" #'classicist-lane-previous
  "N" #'classicist-lane-next-root
  "P" #'classicist-lane-previous-root
  "j" #'classicist-lane-goto
  "s" #'classicist-lane-lookup
  "l" #'classicist-lane-back
  "r" #'classicist-lane-forward
  "<mouse-8>" #'classicist-lane-back
  "<mouse-9>" #'classicist-lane-forward
  "S" #'classicist-lane-search-texts
  "x" #'classicist-lane-glossarium
  "?" #'describe-mode)

(define-derived-mode classicist-lane-mode special-mode "Lane"
  "An article of Lane\='s Arabic-English Lexicon, all the entries of a root.

A reference is a link: a word after an arrow or after `see\=', the number of a
form, the article of another root.  \\<classicist-lane-mode-map>\
\\[classicist-lane-back] goes back to where one was followed.

\\{classicist-lane-mode-map}"
  (setq-local bidi-paragraph-direction 'left-to-right)
  (setq-local line-spacing 0.15)
  (setq truncate-lines nil
        word-wrap t)
  (setq header-line-format '(:eval (classicist-lane--header))))

(defun classicist-lane--label (place)
  "What PLACE is called."
  (or (and (cdr place)
           (caar (classicist-lane--select
                  "SELECT iif(word = '', form, word) FROM entry WHERE id = ?"
                  (cdr place))))
      (caar (classicist-lane--select "SELECT root FROM root WHERE id = ?"
                                     (car place)))))

(defun classicist-lane--place (target)
  "The place that TARGET, as the lexicon\='s references have it, is."
  (if (< target 0) (list (- target))
    (cons (caar (classicist-lane--select "SELECT root FROM entry WHERE id = ?"
                                         target))
          target)))

(defun classicist-lane--preview (place)
  "What is at PLACE, in a line."
  (pcase-let ((`((,root ,text))
               (classicist-lane--select
                (concat "SELECT r.root, substr(e.text, 1, 160) FROM entry e"
                        " JOIN root r ON r.id = e.root WHERE "
                        (if (cdr place) "e.id = ?" "r.id = ? ORDER BY e.n LIMIT 1"))
                (or (cdr place) (car place)))))
    (if (null text) ""
      (concat (if (eql (car place) (caar classicist-lane--shown)) ""
                (format "[%s\u200e] " root))
              (truncate-string-to-width (string-replace "\n" " " text)
                                        110 nil nil "…")))))

(defun classicist-lane--link (from to place)
  "Have the text from FROM to TO be a link to PLACE."
  (make-text-button
   from to 'face 'classicist-lane-reference 'follow-link t
   'classicist-lane-place place
   'help-echo (lambda (window _ at)
                (with-current-buffer (if (windowp window) (window-buffer window)
                                       (current-buffer))
                  (ignore at)
                  (classicist-lane--preview
                   (if (integerp place) (classicist-lane--place place) place))))
   'action (lambda (_) (classicist-lane--go place))))

(defun classicist-lane--insert-entry (id text spans page)
  "Insert the entry ID of PAGE, its TEXT marked as SPANS say."
  (let ((start (point)))
    (insert text)
    (pcase-dolist (`(,kind ,from ,to . ,target) spans)
      (let ((from (+ start from)) (to (+ start to)))
        (if target
            (let ((target (car target)))
              ;; WHICH ENTRY it is, asked for only when it is followed.
              (classicist-lane--link from to target))
          (add-face-text-property
           from to (pcase kind
                     ('h 'classicist-lane-headword)
                     ('n 'classicist-lane-form)
                     ((or 'a 'x) 'classicist-glossga-arabic)
                     ('i 'italic)
                     (_ 'shadow))))))
    (insert "\n\n")
    (add-text-properties start (point) (list 'classicist-lane-entry id
                                             'classicist-lane-page page))))

(defun classicist-lane--header ()
  "The header line: the root, the entry point is in, its page, and the ways."
  (let* ((id (classicist-lane--entry-here))
         (all classicist-lane--ids)
         (way (lambda (label command places)
                (if places
                    (propertize label 'mouse-face 'header-line-highlight
                                'help-echo (format "%s" command)
                                'local-map
                                (define-keymap "<header-line> <mouse-1>" command))
                  (propertize label 'face 'shadow)))))
    (string-replace
     "%" "%%"
     (concat " " (funcall way "◀" #'classicist-lane-back classicist-lane--before)
             " " (funcall way "▶" #'classicist-lane-forward classicist-lane--after)
             "  " (propertize classicist-lane--name 'face 'bold) "\u200e"
             (and id (format "   %d of %d" (1+ (or (seq-position all id) 0))
                             (length all)))
             (format "   Lane, p. %s"
                     (or (get-text-property (point) 'classicist-lane-page)
                         classicist-lane--page))))))

(defvar-local classicist-lane--word nil
  "The word that was looked up, whose analysis stands over its entry, or nil.")

(defun classicist-lane--draw (what &optional word)
  "Write the article of WHAT, as `classicist-lane--shown\\=' has it, here.
The analysis of WORD, if that is what was looked up, stands over its entry, as
it does in the LSJ; see `classicist-lookup-show-analysis\\='."
  (pcase-let ((inhibit-read-only t)
              (`((,name ,page))
               (classicist-lane--select
                "SELECT root, page FROM root WHERE id = ?" (caar what))))
    (erase-buffer)
    (setq classicist-lane--ids nil
          classicist-lane--name name
          classicist-lane--page page)
    (insert (propertize name 'face 'classicist-lane-headword) "\u200e\n")
    (when (cdr what)
      (insert (propertize "It can also be  " 'face 'shadow))
      (seq-do-indexed (lambda (other n)
                        (when (> n 0) (insert ",  "))
                        (let ((start (point)))
                          (insert (classicist-lane--label other))
                          (classicist-lane--link start (point) other)
                          (insert "\u200e")))
                      (cdr what))
      (insert "\n"))
    (insert "\n")
    (pcase-dolist (`(,id ,text ,spans ,page)
                   (classicist-lane--select
                    "SELECT id, text, spans, page FROM entry WHERE root = ? ORDER BY n"
                    (caar what)))
      (push id classicist-lane--ids)
      (classicist-lane--insert-entry id text (car (read-from-string spans)) page))
    (setq classicist-lane--ids (nreverse classicist-lane--ids)
          classicist-lane--shown what
          classicist-lane--word word)
    (when-let* ((heading (and word
                              (bound-and-true-p classicist-lookup-show-analysis)
                              (fboundp 'classicist-arabic-parse--over)
                              (classicist-arabic-parse--over word (car what)))))
      (let ((start (classicist-lane--position (car what))))
        (goto-char start)
        ;; AFTER THE NAME OF THE ROOT, where no entry was found.
        (when (bobp)
          (goto-char (or (next-single-property-change start 'classicist-lane-entry)
                         (point-max)))
          (setq start (point)))
        (insert heading)
        ;; ONE WITH THE ENTRY, so that going from entry to entry counts one.
        (add-text-properties
         start (point)
         (list 'classicist-lane-entry (get-text-property (point) 'classicist-lane-entry)
               'classicist-lane-page (get-text-property (point) 'classicist-lane-page)))))
    (goto-char (point-min))))

(defun classicist-lane--position (place)
  "Where PLACE is in this buffer, which has its article."
  (or (and (cdr place)
           (text-property-any (point-min) (point-max)
                              'classicist-lane-entry (cdr place)))
      (point-min)))

(defun classicist-lane--here ()
  "Where the reader is, as `classicist-lane--before\=' keeps it."
  (list classicist-lane--shown (point)
        (let ((window (get-buffer-window)))
          (and window (window-start window)))
        classicist-lane--word))

(defun classicist-lane--arrive (position &optional start)
  "Have point at POSITION, the window beginning at START or a little above."
  (let ((window (get-buffer-window)))
    (goto-char position)
    (when window
      (set-window-point window position)
      (cond (start (set-window-start window start))
            ;; WHERE IT CAN BE SEEN ALREADY nothing is moved.
            ((pos-visible-in-window-p position window))
            (t (with-selected-window window
                 (goto-char position)
                 (recenter (min 3 (/ (window-height) 4)))))))
    (unless (= position (point-min))
      (pulse-momentary-highlight-region position (pos-eol)))))

(defun classicist-lane--go (place)
  "Go from here to PLACE, a place or a target, in this buffer."
  (let ((place (if (integerp place) (classicist-lane--place place) place))
        (here (classicist-lane--here)))
    ;; IN THE SAME ARTICLE nothing is written again.
    (unless (eql (car place) (caar classicist-lane--shown))
      (classicist-lane--draw (list place)))
    (push here classicist-lane--before)
    (setq classicist-lane--after nil)
    (classicist-lane--arrive (classicist-lane--position place))))

(defun classicist-lane--show (places &optional word)
  "Show the first of PLACES, and name the rest.
WORD is what was looked up, if it is a word whose analysis is to be shown."
  (let ((buffer (get-buffer-create "*Lane*"))
        (what (cons (car places) (take 8 (cdr places)))))
    (with-current-buffer buffer
      (unless (derived-mode-p 'classicist-lane-mode) (classicist-lane-mode))
      (when classicist-lane--shown
        (push (classicist-lane--here) classicist-lane--before)
        (setq classicist-lane--after nil))
      (classicist-lane--draw what word))
    (classicist-glossga--display buffer)
    (with-current-buffer buffer
      (let ((position (classicist-lane--position (car what))))
        (classicist-lane--arrive position (and word position))))
    buffer))

(defun classicist-lane--return (from to)
  "Go to the first place of the variable FROM, this one being put in TO."
  (let ((there (pop (symbol-value from))))
    (unless there
      (user-error (if (eq from 'classicist-lane--before)
                      "Nothing was shown before this"
                    "Nothing was gone back from")))
    (push (classicist-lane--here) (symbol-value to))
    (pcase-let ((`(,shown ,position ,start ,word) there))
      (unless (and (equal shown classicist-lane--shown)
                   (equal word classicist-lane--word))
        (classicist-lane--draw shown word))
      (classicist-lane--arrive position start))))

;;;; Commands

;;;###autoload
(defun classicist-lane-lookup (typed)
  "Show the article of Lane\='s lexicon that has TYPED, a word or a root.
Arabic letters, or Latin ones as `classicist-arabic-input\=' has them.  A root
can be typed as letters apart."
  (interactive (list (classicist-arabic--read "Look up in Lane")))
  (let* ((word (classicist-arabic-to-script typed))
         (places (classicist-lane--find word (not (classicist-glossga--arabic-p typed)))))
    (cond
     ;; A ROOT, its letters apart, is no word to be parsed.
     (places
      (classicist-lane--show places (and (not (string-search " " word)) word)))
     ;; WHAT THE GRAMMAR KNOWS, its English with it, where Lane has nothing.
     ((and (fboundp 'classicist-arabic-parse--readings)
           (or (ignore-errors (classicist-arabic-parse--readings word))
               (classicist-wiktionary--find word)))
      (classicist-arabic-parse word)
      (message "Lane has no entry for %s; this is its analysis" word))
     (t (user-error "Nothing in Lane for %s" word)))))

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
  "Go where the link at point leads, or to the entry of the Arabic word there.
A word that is no link is looked for in this article first."
  (interactive nil classicist-lane-mode)
  (if-let* ((place (get-text-property (point) 'classicist-lane-place)))
      (classicist-lane--go place)
    (let* ((word (or (classicist-lane--word-at-point)
                     (user-error "No link and no Arabic word at point")))
           (root (caar classicist-lane--shown))
           (now (get-text-property (point) 'classicist-lane-entry))
           (here (seq-find (lambda (place)
                             (and (eql root (car place)) (not (eql now (cdr place)))))
                           (classicist-lane--entries word)))
           (places (if here (list here) (classicist-lane--find word))))
      (cond ((null places) (user-error "Nothing in Lane for %s" word))
            (here (classicist-lane--go here))
            (t (classicist-lane--show places))))))

(defun classicist-lane-follow-mouse (event)
  "Go where the word at EVENT leads, as `classicist-lane-follow\=' does."
  (interactive "e" classicist-lane-mode)
  (mouse-set-point event)
  (classicist-lane-follow))

(defun classicist-lane-next-link (&optional back)
  "Go to the next link and say what it leads to; with BACK, the one before."
  (interactive nil classicist-lane-mode)
  (when (forward-button (if back -1 1) t nil t)
    (let ((place (get-text-property (point) 'classicist-lane-place))
          (message-log-max nil))
      (message "%s" (classicist-lane--preview
                     (if (integerp place) (classicist-lane--place place)
                       place))))))

(defun classicist-lane-previous-link ()
  "Go to the link before and say what it leads to."
  (interactive nil classicist-lane-mode)
  (classicist-lane-next-link t))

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
    (classicist-lane--go (list id))))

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
    (classicist-lane--go (cons (caar classicist-lane--shown) id))))

(defun classicist-lane-back ()
  "Go back to where a link was followed or another word looked up."
  (interactive nil classicist-lane-mode)
  (classicist-lane--return 'classicist-lane--before 'classicist-lane--after))

(defun classicist-lane-forward ()
  "Go again to where \\[classicist-lane-back] came back from."
  (interactive nil classicist-lane-mode)
  (classicist-lane--return 'classicist-lane--after 'classicist-lane--before))

(defun classicist-lane--headword-here ()
  "The headword of the entry point is in."
  (let ((entry (or (classicist-lane--entry-here) (user-error "No entry here"))))
    (classicist-arabic--spelled
     (car (split-string (classicist-lane--label (cons nil entry)) " ")))))

(defun classicist-lane-search-texts ()
  "Search the Arabic texts for the headword of this entry, by lemma."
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
