;;; classicist-glossga.el --- how the Arabic translators put a Greek word -*- lexical-binding: t; -*-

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

;; THE GLOSSARIUM GRAECO-ARABICUM, from a word or from a passage.  It is a
;; glossary on cards of the Greek works put into Arabic from the eighth to
;; the tenth century: a Greek word, the Arabic that stands for it, the work,
;; and often the phrase and the place.  The Berlin-Brandenburg Academy of
;; Sciences and Humanities publishes it at https://glossga.bbaw.de, under
;; CC BY 4.0.
;;
;; THREE QUESTIONS.  What did the translators put for this Greek word?  What
;; Greek does this Arabic word stand for?  And what is on the cards for the
;; lines on the screen?  The last can be asked of the works whose cards give
;; a Bekker page and line, which is the smaller part of them.
;;
;; THE DATA IS A FILE, made once by `glossga-index.py\=' beside this one, and
;; read here through Emacs' own SQLite.  Nothing is asked of the network
;; while reading, save for the picture of a card, which opens in a browser.
;;
;; WHAT IT LEAVES OUT, which every result says: the Arabic words of the first
;; letters are in the printed Greek and Arabic Lexicon, and only a few of
;; them here.

;;; Code:

(require 'cl-lib)
(require 'outline)
(require 'seq)
(require 'subr-x)
(require 'ucs-normalize)
(require 'classicist-groups)

(declare-function classicist-browser-citation-at "classicist-citation"
                  (&optional position))
(declare-function classicist-citation-to-key "classicist-citation" (citation))
(declare-function classicist-open-passage "classicist-browser"
                  (corpus author work &optional passage))
(declare-function classicist--word-at-point-for-lookup "classicist-lookup" ())
(declare-function classicist--lookup-lemma-of "classicist-morphology"
                  (word lang))
(declare-function classicist--lookup-dict "classicist-lookup" (word lang))
(declare-function classicist-lookup-register-dictionary "classicist-lookup" t)
(declare-function evil-set-initial-state "evil-core" (mode state))

(defvar classicist--browser-corpus)
(defvar classicist--browser-author)
(defvar classicist--browser-work)
(defvar classicist-browser-mode-map)

(defgroup classicist-glossga nil
  "The Glossarium Graeco-Arabicum: Greek words and their Arabic translations."
  :group 'classicist
  :prefix "classicist-glossga-")

(defcustom classicist-glossga-database nil
  "The Glossarium as one SQLite file, or nil for where it is made.
`glossga-index.py\\=' makes it, and told nothing puts it in
`classicist/glossga.db\\=' under the user's data directory, which is where nil
looks.  One file then serves every Emacs of the same user."
  :type '(choice (const :tag "Where glossga-index.py puts it" nil) file)
  :group 'classicist-glossga)

(defcustom classicist-glossga-open-up-to 30
  "How many pairs a result may have and still be shown unfolded.
With more, each translation is a line with its count and its works, and `TAB\\='
opens it."
  :type 'natnum
  :group 'classicist-glossga)

(defcustom classicist-glossga-browser-key "C-c C-r"
  "The key of `classicist-glossga-here\\=' in the browser, or nil for none.
With a prefix argument it asks about the lines and not the word."
  :type '(choice key-sequence (const :tag "None" nil))
  :group 'classicist-glossga)

(defcustom classicist-glossga-works
  '(("Arist. An. post."    "tlg" "0086" "001")
    ("Arist. Cael."        "tlg" "0086" "005")
    ("Arist. Cat."         "tlg" "0086" "006")
    ("Arist. Eth. Nic."    "tlg" "0086" "010")
    ("Arist. Gener. anim." "tlg" "0086" "012")
    ("Arist. Hist. anim."  "tlg" "0086" "014")
    ("Arist. Int."         "tlg" "0086" "017")
    ("Arist. Mag. mor."    "tlg" "0086" "022")
    ("Arist. Metaph."      "tlg" "0086" "025")
    ("Arist. Meteor."      "tlg" "0086" "026")
    ("Arist. Part. anim."  "tlg" "0086" "030")
    ("Arist. Phys."        "tlg" "0086" "031")
    ("Arist. Poet."        "tlg" "0086" "034")
    ("Arist. Rhet."        "tlg" "0086" "038")
    ("Arist. Top."         "tlg" "0086" "044")
    ("Ps.-Arist. Virt."    "tlg" "0086" "045"))
  "The Glossarium's works that are cited by Bekker's pages, and where they are.
Each is (ABBREVIATION CORPUS AUTHOR WORK), the last three as Diogenes numbers
them.  A reference in one of them opens the text at its line, and the lines of
the text find their cards."
  :type '(repeat (list string string string string))
  :group 'classicist-glossga)

(defface classicist-glossga-arabic
  '((t :inherit default :height 1.2))
  "Face for Arabic script, which reads small at the size of the Greek."
  :group 'classicist-glossga)

(defface classicist-glossga-count
  '((t :inherit shadow))
  "Face for how many, and in which works."
  :group 'classicist-glossga)

;;;; The file

(defun classicist-glossga--file ()
  "Where the database is, whether or not it is there."
  (expand-file-name
   (or classicist-glossga-database
       (let ((data (getenv "XDG_DATA_HOME")))
         (file-name-concat (if (or (null data) (string-empty-p data))
                               "~/.local/share"
                             data)
                           "classicist" "glossga.db")))))

;;;###autoload
(defun classicist-glossga-available-p ()
  "Whether the feature `arabic\\=' is awake and its database is there."
  (and (classicist-feature-p 'arabic)
       (file-readable-p (classicist-glossga--file))))

(defvar classicist-glossga--connection nil
  "The open database, as (FILE MODIFIED . HANDLE).")

(defun classicist-glossga--db ()
  "The database, opened at the first question and again where it changed."
  (unless (and (fboundp 'sqlite-available-p) (sqlite-available-p))
    (user-error "This Emacs cannot read SQLite: 29 or later, built with it"))
  (let ((file (classicist-glossga--file)))
    (unless (file-readable-p file)
      (user-error "No Glossarium at %s; `python3 glossga-index.py' makes it"
                  (abbreviate-file-name file)))
    (let ((modified (file-attribute-modification-time (file-attributes file))))
      (unless (and (equal file (car classicist-glossga--connection))
                   (equal modified (cadr classicist-glossga--connection))
                   (sqlitep (cddr classicist-glossga--connection)))
        (when (sqlitep (cddr classicist-glossga--connection))
          (sqlite-close (cddr classicist-glossga--connection)))
        (setq classicist-glossga--connection
              (cons file (cons modified (sqlite-open file)))))
      (cddr classicist-glossga--connection))))

;;;; Words, folded as the database folds them

(defun classicist-glossga--bare (string)
  "STRING decomposed, with every combining mark taken off."
  (apply #'string
         (seq-remove (lambda (c) (/= 0 (get-char-code-property
                                        c 'canonical-combining-class)))
                     (ucs-normalize-NFD-string string))))

(defun classicist-glossga--greek-key (word)
  "WORD as `greek_key\\=' has it: small letters, no marks, one sigma."
  (string-join
   (split-string (string-replace
                  "ς" "σ" (downcase (classicist-glossga--bare (or word "")))))
   " "))

(defconst classicist-glossga--arabic-letters
  '((?أ . ?ا) (?إ . ?ا) (?آ . ?ا) (?ٱ . ?ا) (?ى . ?ي) (?ؤ . ?و) (?ئ . ?ي)
    (?ـ) (?ء))
  "The letters `arabic_key\\=' writes as others, or as none.")

(defun classicist-glossga--arabic-key (word)
  "WORD as `arabic_key\\=' has it: no vowel signs, the hamza\\='s seat alone."
  (let (out)
    (seq-doseq (c (ucs-normalize-NFC-string (or word "")))
      (let ((cell (assq c classicist-glossga--arabic-letters)))
        (cond ((null cell) (push c out))
              ((cdr cell) (push (cdr cell) out)))))
    (string-join (split-string (classicist-glossga--bare
                                (apply #'string (nreverse out))))
                 " ")))

(defun classicist-glossga--arabic-p (word)
  "Whether WORD is written in Arabic letters."
  (and word (string-match-p "[\u0621-\u064A\u0671]" word)))

(defun classicist-glossga--arabic-candidates (word)
  "The keys WORD may be under, itself first.
WHAT IS WRITTEN ONTO THE FRONT OF A WORD in Arabic is taken off a piece at a
time: `and\\=' or `so\\=', then `with\\=', `as\\=' or `for\\=', then the article.
Never below three letters, a root having three."
  (let ((out (list (classicist-glossga--arabic-key word))))
    (dolist (piece '("[وف]" "[بكل]" "ال" "ل"))
      (let ((last (car out)))
        (when (and (string-match (concat "\\`" piece) last)
                   (>= (- (length last) (match-end 0)) 3))
          (push (substring last (match-end 0)) out))))
    (nreverse out)))

;;;; Asking

(defconst classicist-glossga--columns
  '(:id :source :greek :greek-phrase :greek-note :greek-reference
    :greek-quotation :arabic :arabic-phrase :arabic-note :arabic-reference
    :arabic-quotation :root :card :page :line)
  "What a row of `classicist-glossga--select\\=' holds, in order.")

(defun classicist-glossga--select (where values)
  "The pairs WHERE holds, with VALUES, as plists in the order of the works."
  (mapcar
   (lambda (row) (cl-mapcan #'list classicist-glossga--columns row))
   (sqlite-select
    (classicist-glossga--db)
    (concat "SELECT w.id, s.abbreviation, w.greek, w.greek_phrase,"
            " w.greek_note, w.greek_reference, w.greek_quotation, w.arabic,"
            " w.arabic_phrase, w.arabic_note, w.arabic_reference,"
            " w.arabic_quotation, w.root, w.card, w.page, w.line"
            " FROM word w JOIN source s ON s.id = w.source WHERE " where
            " ORDER BY s.abbreviation, CAST(w.page AS INTEGER), w.page,"
            " w.line, w.id")
    values)))

(defun classicist-glossga-greek (word)
  "The pairs whose Greek is WORD, a headword.
AS IT IS ACCENTED where the Glossarium has it so, and by its letters
otherwise, a headword being spelt a little differently here and there."
  (let* ((rows (classicist-glossga--select
                "w.greek_key = ?" (list (classicist-glossga--greek-key word))))
         (wanted (ucs-normalize-NFC-string word))
         (exact (seq-filter
                 (lambda (r) (equal wanted (ucs-normalize-NFC-string
                                            (plist-get r :greek))))
                 rows)))
    (or exact rows)))

(defun classicist-glossga-arabic (word)
  "The pairs whose Arabic is WORD, or WORD without what is joined to it."
  (seq-some (lambda (key)
              (classicist-glossga--select "w.arabic_key = ?" (list key)))
            (classicist-glossga--arabic-candidates word)))

(defun classicist-glossga-root (root)
  "The pairs whose Arabic is of ROOT, transliterated as the Glossarium does."
  (classicist-glossga--select "w.root = ?" (list root)))

(defun classicist-glossga--place (key)
  "KEY, a citation as `1048a.27\\=', as one number, or nil.
Pages, columns and lines in the order of the text, so that a stretch is two
numbers with the rest between them."
  (when (and key (string-match "\\`\\([0-9]+\\)\\.?\\([ab]\\)\\.\\([0-9]+\\)"
                               key))
    (+ (* 1000 (+ (* 2 (string-to-number (match-string 1 key)))
                  (if (equal (match-string 2 key) "b") 1 0)))
       (string-to-number (match-string 3 key)))))

(defun classicist-glossga-passage (corpus author work from to)
  "The pairs for the lines FROM to TO of WORK, citations as `1048a.27\\='.
In the order of the text.  nil where the work is not one of
`classicist-glossga-works\\='."
  (let ((name (car (seq-find (lambda (w) (equal (cdr w)
                                                (list corpus author work)))
                             classicist-glossga-works)))
        (first (classicist-glossga--place from))
        (last (classicist-glossga--place to)))
    (when (and name first)
      (classicist-glossga--select
       (concat "s.abbreviation = ? AND w.page IS NOT NULL"
               " AND 1000 * (2 * CAST(w.page AS INTEGER)"
               " + (w.page LIKE '%b')) + w.line <= ?"
               " AND 1000 * (2 * CAST(w.page AS INTEGER)"
               " + (w.page LIKE '%b')) + w.line_end >= ?")
       (list name (or last first) first)))))

;;;; Showing

(defvar-local classicist-glossga--shown nil
  "What this buffer shows, as (KIND . ARGUMENTS).")

(defvar-local classicist-glossga--before nil
  "What it showed before, the latest first, for `classicist-glossga-back\\='.")

(defvar-keymap classicist-glossga-mode-map
  :doc "Keys of a result of the Glossarium."
  :parent special-mode-map
  "TAB" #'classicist-glossga-fold
  "a" #'outline-show-all
  "o" #'outline-hide-body
  "n" #'outline-next-heading
  "p" #'outline-previous-heading
  "s" #'classicist-glossga-lookup
  "r" #'classicist-glossga-same-root
  "c" #'classicist-glossga-open-card
  "l" #'classicist-glossga-back)

(define-derived-mode classicist-glossga-mode special-mode "Glossarium"
  "A result of the Glossarium Graeco-Arabicum.

Each translation is a heading, with its count and the works it is found in;
\\<classicist-glossga-mode-map>\\[classicist-glossga-fold] opens one and \
\\[outline-show-all] all of them.  A word is a button that asks
about that word, and a reference one that opens the text there.

\\{classicist-glossga-mode-map}"
  (setq-local outline-regexp "• ")
  (setq-local outline-level (lambda () 1))
  ;; THE LINE RUNS FROM THE LEFT, whatever word it begins with: it is a list
  ;; with Arabic in it, and not an Arabic text.
  (setq-local bidi-paragraph-direction 'left-to-right)
  (setq truncate-lines nil
        word-wrap t)
  (outline-minor-mode 1))

(defun classicist-glossga-fold ()
  "Open or shut the translation point is in, or go to the next button."
  (interactive nil classicist-glossga-mode)
  (if (ignore-errors (save-excursion (outline-back-to-heading t) t))
      (save-excursion (outline-back-to-heading t) (outline-toggle-children))
    (forward-button 1 t nil t)))

(defun classicist-glossga--script (word)
  "WORD in the Arabic face, held together among words that run the other way."
  (bidi-string-mark-left-to-right
   (propertize word 'face 'classicist-glossga-arabic)))

(defun classicist-glossga--word-button (kind word)
  "Insert WORD as a button that asks about it, KIND being which language."
  (insert-text-button
   (if (eq kind 'arabic) (classicist-glossga--script word) word)
   'follow-link t
   'help-echo (if (eq kind 'arabic) "What Greek this stands for"
                "What the translators put for this")
   'face (if (eq kind 'arabic) 'classicist-glossga-arabic 'bold)
   'action (lambda (_) (classicist-glossga--show (list kind word)))))

(defun classicist-glossga--insert-reference (row)
  "Insert where ROW is from, as a button where its text can be opened."
  (let* ((name (plist-get row :source))
         (reference (or (plist-get row :greek-reference) name))
         (work (cdr (assoc name classicist-glossga-works)))
         (page (plist-get row :page)))
    (if (and work page (fboundp 'classicist-open-passage))
        (insert-text-button
         reference 'follow-link t
         'help-echo "Open the text at this line"
         'action (lambda (_)
                   (apply #'classicist-open-passage
                          (append work
                                  (list (list page
                                              (number-to-string
                                               (plist-get row :line))))))))
      (insert reference))))

(defun classicist-glossga--insert-row (row &optional pair)
  "Insert ROW: its place, what the card quotes, and the card.
With PAIR, the two words first, where no heading has said them."
  (let ((start (point))
        (greek (or (plist-get row :greek-quotation)
                   (plist-get row :greek-phrase)))
        (arabic (or (plist-get row :arabic-quotation)
                    (plist-get row :arabic-phrase)))
        (note (string-join (delq nil (list (plist-get row :greek-note)
                                           (plist-get row :arabic-note)))
                           "; ")))
    (insert "    ")
    (when pair
      (if (plist-get row :greek)
          (classicist-glossga--word-button 'greek (plist-get row :greek))
        (insert "–"))
      (insert "  ")
      (if (plist-get row :arabic)
          (classicist-glossga--word-button 'arabic (plist-get row :arabic))
        (insert "–"))
      (insert "  "))
    (classicist-glossga--insert-reference row)
    (when greek (insert "  " greek))
    (when arabic (insert (if greek " | " "  ")
                         (propertize arabic 'face 'italic)))
    (unless (string-empty-p note)
      (insert "  " (propertize (format "(%s)" note)
                               'face 'classicist-glossga-count)))
    (classicist-glossga--insert-card row)
    (insert "\n")
    (add-text-properties start (point)
                         (list 'classicist-glossga-row row
                               'wrap-prefix "        "))))

(defun classicist-glossga--insert-card (row)
  "Insert a button that opens the card of ROW, where it has one."
  (when-let* ((card (plist-get row :card))
              (start (point)))
    (insert "  ")
    (insert-text-button "[card]" 'follow-link t
                        'help-echo "The card itself, in a web browser"
                        'action (lambda (_) (browse-url card)))
    (put-text-property start (point) 'classicist-glossga-row row)))

(defun classicist-glossga--bare-p (row)
  "Whether ROW says nothing but which work it is from."
  (not (seq-some (lambda (key) (plist-get row key))
                 '(:greek-reference :greek-quotation :greek-phrase :greek-note
                   :arabic-quotation :arabic-phrase :arabic-note))))

(defun classicist-glossga--insert-rows (rows)
  "Insert ROWS, those that say nothing but their work on one line to a work.
Many cards are typed no further than the two words, and a line to each
buried the ones with a phrase or a place."
  (while rows
    (let* ((row (pop rows))
           (name (plist-get row :source))
           (start (point)))
      (if (not (classicist-glossga--bare-p row))
          (classicist-glossga--insert-row row)
        (insert "    " name)
        (classicist-glossga--insert-card row)
        (while (and rows (equal name (plist-get (car rows) :source))
                    (classicist-glossga--bare-p (car rows)))
          (classicist-glossga--insert-card (pop rows)))
        (insert "\n")
        (put-text-property start (+ start 4 (length name))
                           'classicist-glossga-row row)
        (put-text-property start (point) 'wrap-prefix "        ")))))

(defun classicist-glossga--bare-last (rows)
  "ROWS, in the order of their works, a work\\='s bare ones after its others."
  (mapcan (lambda (work)
            (append (seq-remove #'classicist-glossga--bare-p (cdr work))
                    (seq-filter #'classicist-glossga--bare-p (cdr work))))
          (seq-group-by (lambda (row) (plist-get row :source)) rows)))

(defun classicist-glossga--works-of (rows)
  "The works of ROWS with how many in each, the most first, as a string."
  (let (counts)
    (dolist (row rows)
      (cl-incf (alist-get (plist-get row :source) counts 0 nil #'equal)))
    (mapconcat (lambda (c) (format "%s %d" (car c) (cdr c)))
               (sort counts (lambda (a b)
                              (if (= (cdr a) (cdr b))
                                  (string< (car a) (car b))
                                (> (cdr a) (cdr b)))))
               " · ")))

(defun classicist-glossga--groups (rows by)
  "ROWS grouped by the word at BY, as (WORD . ROWS), the largest first.
Words with one key are one group, under the spelling met first."
  (let ((groups nil)
        (fold (if (eq by :arabic) #'classicist-glossga--arabic-key
                #'classicist-glossga--greek-key)))
    (dolist (row rows)
      (let* ((word (plist-get row by))
             (key (funcall fold word))
             (group (assoc key groups)))
        (if group (push row (cddr group))
          (push (cons key (cons word (list row))) groups))))
    (sort (mapcar (lambda (g) (cons (cadr g) (reverse (cddr g))))
                  (nreverse groups))
          (lambda (a b) (> (length (cdr a)) (length (cdr b)))))))

(defun classicist-glossga--insert-groups (rows by)
  "Insert ROWS under a heading for each word at BY."
  (dolist (group (classicist-glossga--groups rows by))
    (insert "• ")
    (if (car group)
        (classicist-glossga--word-button (if (eq by :arabic) 'arabic 'greek)
                                         (car group))
      (insert (if (eq by :arabic) "no Arabic word on the card"
                "no Greek word on the card")))
    (when-let* ((root (and (eq by :arabic) (plist-get (cadr group) :root))))
      (insert " " (propertize root 'face 'italic)))
    (insert (propertize (format "  %d   %s" (length (cdr group))
                                (classicist-glossga--works-of (cdr group)))
                        'face 'classicist-glossga-count
                        'wrap-prefix "        ")
            "\n")
    (classicist-glossga--insert-rows
     (classicist-glossga--bare-last (cdr group)))))

(defun classicist-glossga--pairs (n)
  "N pairs, in words."
  (format "%d pair%s" n (if (= n 1) "" "s")))

(defun classicist-glossga--rows (what)
  "The rows WHAT asks for."
  (apply (pcase (car what)
           ('greek #'classicist-glossga-greek)
           ('arabic #'classicist-glossga-arabic)
           ('root #'classicist-glossga-root)
           ('passage #'classicist-glossga-passage))
         (cdr what)))

(defun classicist-glossga--draw (what rows)
  "Write ROWS, the answer to WHAT, into this buffer."
  (let ((inhibit-read-only t))
    (erase-buffer)
    (remove-overlays)
    (pcase (car what)
      ('arabic (insert (classicist-glossga--script (cadr what))))
      ('root (insert "Root " (propertize (cadr what) 'face 'bold)))
      ('passage
       (insert (propertize
                (format "%s %s–%s"
                        (plist-get (car rows) :source)
                        (string-replace "." "" (nth 4 what))
                        (string-replace "." "" (nth 5 what)))
                'face 'bold)))
      (_ (insert (propertize (cadr what) 'face 'bold))))
    (insert (format "   %s in the Glossarium Graeco-Arabicum\n"
                    (classicist-glossga--pairs (length rows))))
    ;; WHAT THE ANSWER CANNOT SAY, said where it is read: a reader who finds
    ;; no alif word here should not conclude the translators used none.
    (insert (propertize
             (concat "Few Arabic words in alif and bāʾ: those are in the"
                     " printed Greek and Arabic Lexicon.  The counts are of"
                     " cards.\n\n")
             'face 'classicist-glossga-count))
    (if (eq (car what) 'passage)
        (dolist (row rows) (classicist-glossga--insert-row row t))
      (classicist-glossga--insert-groups
       rows (if (eq (car what) 'greek) :arabic :greek)))
    (insert (propertize
             (concat "\nGlossarium Græco-Arabicum, Berlin-Brandenburg Academy"
                     " of Sciences and Humanities, CC BY 4.0.\n")
             'face 'classicist-glossga-count))
    (goto-char (point-min))
    (when (and (not (eq (car what) 'passage))
               (> (length rows) classicist-glossga-open-up-to))
      (outline-hide-body)
      ;; THE CREDIT IS NOT PART OF THE LAST TRANSLATION, and is not folded
      ;; away with it.
      (save-excursion
        (goto-char (point-max))
        (forward-line -2)
        (outline-flag-region (point) (point-max) nil)))))

(declare-function classicist-display-buffer "classicist-windows" t t)

(defun classicist-glossga--display (buffer)
  "Show BUFFER, one of the Arabic dictionaries, where the last entry was.
ONE WINDOW FOR ALL DICTIONARIES, the LSJ among them: `lookup\\=' is the role its
entries have."
  (cond ((eq buffer (window-buffer)))
        ((fboundp 'classicist-display-buffer)
         (classicist-display-buffer
          buffer :kind 'lookup
          ;; WITHOUT FRAMES, and where the reader has arranged nothing.
          :fallback '((classicist-display-in-role-frame))))
        (t (pop-to-buffer buffer))))

(defvar classicist-role-modes)
(with-eval-after-load 'classicist-windows
  (dolist (mode '(classicist-glossga-mode classicist-lane-mode
                  classicist-arabic-parse-mode))
    (add-to-list 'classicist-role-modes (cons mode 'lookup))))

(defun classicist-glossga--show (what &optional back)
  "Show the answer to WHAT, (KIND . ARGUMENTS).
What was shown before is kept to go back to, unless this is going BACK."
  (let ((rows (classicist-glossga--rows what)))
    (unless rows
      (user-error "Nothing in the Glossarium for %s"
                  (if (eq (car what) 'passage) "these lines" (cadr what))))
    (let ((buffer (get-buffer-create "*Glossarium*")))
      (with-current-buffer buffer
        (unless (derived-mode-p 'classicist-glossga-mode)
          (classicist-glossga-mode))
        (unless (or back (null classicist-glossga--shown)
                    (equal what classicist-glossga--shown))
          (push classicist-glossga--shown classicist-glossga--before))
        (setq classicist-glossga--shown what)
        (classicist-glossga--draw what rows))
      (if (eq buffer (current-buffer))
          (goto-char (point-min))
        (classicist-glossga--display buffer))
      buffer)))

;;;; Commands

(defun classicist-glossga-back ()
  "Show again what this buffer showed before."
  (interactive nil classicist-glossga-mode)
  (let ((what (pop classicist-glossga--before)))
    (unless what (user-error "Nothing was shown before this"))
    (classicist-glossga--show what t)))

(defun classicist-glossga--row-here ()
  "The row point is on, the first of the translation on a heading."
  (or (get-text-property (point) 'classicist-glossga-row)
      (save-excursion
        (forward-line 1)
        (get-text-property (point) 'classicist-glossga-row))
      (user-error "No pair here")))

(defun classicist-glossga-same-root ()
  "Show every word of the same Arabic root as the pair at point."
  (interactive nil classicist-glossga-mode)
  (let ((root (plist-get (classicist-glossga--row-here) :root)))
    (unless root (user-error "This card gives no root"))
    (classicist-glossga--show (list 'root root))))

(defun classicist-glossga-open-card ()
  "Open the picture of the card at point, in a web browser."
  (interactive nil classicist-glossga-mode)
  (browse-url (or (plist-get (classicist-glossga--row-here) :card)
                  (user-error "This pair has no card"))))

;;;###autoload
(defun classicist-glossga-lookup (word)
  "Show what the Glossarium has for WORD, Greek or Arabic.
Its letters say which.  A Greek form that is not a headword is parsed, as it
is for a dictionary."
  (interactive
   (list (let ((here (classicist-glossga--word-here)))
           (read-string (format-prompt "Greek or Arabic word" here)
                        nil nil here))))
  (let ((word (string-trim word)))
    (cond
     ((string-empty-p word) (user-error "No word"))
     ((classicist-glossga--arabic-p word)
      (classicist-glossga--show (list 'arabic word)))
     (t
      (classicist-glossga--show
       (list 'greek (classicist-glossga--headword word)))))))

(defun classicist-glossga--headword (word)
  "WORD as a headword of the Glossarium.

THE PARSE BEFORE THE LETTERS.  A form may be spelt as some other word\\='s
headword is once the accents are off, so what the morphology says is asked
about first, and the form itself only where that finds nothing."
  (let ((lemma (and (fboundp 'classicist--lookup-lemma-of)
                    (ignore-errors
                      (classicist--lookup-lemma-of word "greek")))))
    (setq lemma (and (stringp lemma)
                     ;; A HOMOGRAPH'S NUMBER is the dictionary's.
                     (string-trim (replace-regexp-in-string "[0-9]+\\'" ""
                                                            lemma))))
    (if (and lemma (not (string-empty-p lemma))
             (classicist-glossga-greek lemma))
        lemma
      word)))

(defun classicist-glossga--word-here ()
  "The word at point, or nil."
  (or (and (fboundp 'classicist--word-at-point-for-lookup)
           (ignore-errors (classicist--word-at-point-for-lookup)))
      (thing-at-point 'word t)))

;;;###autoload
(defun classicist-glossga-here (&optional lines)
  "Show what the Glossarium has for the word at point.
With a prefix argument, LINES: the cards for the region, or for the lines the
window shows, as `classicist-glossga-of-lines\\='."
  (interactive "P")
  (if lines
      (classicist-glossga-of-lines)
    (classicist-glossga-lookup
     (or (classicist-glossga--word-here) (user-error "No word at point")))))

;;;###autoload
(defun classicist-glossga-of-lines ()
  "Show the Glossarium's cards for the region, or the lines on the screen.
Only in a work of `classicist-glossga-works\\=', and only where the cards say
which line they are from."
  (interactive)
  (unless (derived-mode-p 'classicist-browser-mode)
    (user-error "This asks about a passage, in the browser"))
  (let* ((corpus classicist--browser-corpus)
         (author classicist--browser-author)
         (work classicist--browser-work)
         (from (if (use-region-p) (region-beginning) (window-start)))
         (to (if (use-region-p) (max from (1- (region-end)))
               (max from (1- (window-end nil t)))))
         (keys (classicist-glossga--citations from to)))
    (unless (member (list corpus author work)
                    (mapcar #'cdr classicist-glossga-works))
      (user-error "The Glossarium gives no lines for this work"))
    (unless keys (user-error "No citation on these lines"))
    (classicist-glossga--show
     (list 'passage corpus author work (car keys) (cdr keys)))))

(defun classicist-glossga--citations (from to)
  "The first and the last citation between FROM and TO, as (KEY . KEY)."
  (let (first last)
    (save-excursion
      (goto-char from)
      (while (and (<= (point) to) (not (eobp)))
        (let ((citation (get-text-property (point) 'cit)))
          (when citation
            (unless first (setq first citation))
            (setq last citation)))
        (goto-char (next-single-property-change (point) 'cit nil
                                                (point-max)))))
    (when first
      (cons (classicist-citation-to-key first)
            (classicist-citation-to-key last)))))

;;;; Where it is reached from

(defun classicist-glossga--of-headword (headword)
  "Show what the Glossarium has for HEADWORD, a dictionary\\='s."
  (interactive (list (classicist-glossga--word-here)))
  (classicist-glossga-lookup headword))

;;;###autoload
(defun classicist-glossga-install ()
  "Offer the Glossarium in an LSJ entry and in the browser.
Nothing where the feature `arabic\\=' is asleep.  Called as each of the two
loads, and harmless when called again."
  (when (classicist-feature-p 'arabic)
    (when (fboundp 'classicist-lookup-register-dictionary)
      (classicist-lookup-register-dictionary
       'glossga :lang "greek" :name "Arabic" :key "a" :order 90
       :command #'classicist-glossga--of-headword
       :available-p #'classicist-glossga-available-p
       :paths '(classicist-glossga-database)
       :bind t
       :help "How the Arabic translators put \"%s\""))
    (when (and classicist-glossga-browser-key
               (boundp 'classicist-browser-mode-map)
               ;; A KEY SOMETHING ELSE HAS IS LEFT TO IT.
               (memq (lookup-key classicist-browser-mode-map
                                 (key-parse classicist-glossga-browser-key))
                     '(nil classicist-glossga-here)))
      (keymap-set classicist-browser-mode-map classicist-glossga-browser-key
                  #'classicist-glossga-here))))

(declare-function transient-get-suffix "transient" t t)
(declare-function transient-append-suffix "transient" t t)

(defun classicist-glossga--add-to-diogenes-menu ()
  "Put the Glossarium in Diogenes\\=' menu, under the dictionaries."
  (when (and (classicist-feature-p 'arabic)
             (get 'diogenes 'transient--prefix)
             (fboundp 'transient-append-suffix)
             (not (ignore-errors (transient-get-suffix 'diogenes "la"))))
    (ignore-errors
      (transient-append-suffix 'diogenes "ll"
        '("la" "How the Arabic translators put a Greek word"
          classicist-glossga-lookup)))))

;; EACH TIME THE MENU IS DEFINED, which is after this file has loaded and may
;; be more than once: a definition made again has lost what was put in it.
(defvar classicist-menu-defined-hook)
(add-hook 'classicist-menu-defined-hook
          #'classicist-glossga--add-to-diogenes-menu)
(classicist-glossga--add-to-diogenes-menu)

(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-glossga-mode 'emacs))

;; FROM THE AUTOLOADS, so that a browser or an entry opened from a note or a
;; result has the key: `classicist.el' need not have been loaded for that, and with a deferred
;; package it has not been.
;;;###autoload
(with-eval-after-load 'classicist-browser
  (classicist-glossga-install))
;;;###autoload
(with-eval-after-load 'classicist-lookup
  (classicist-glossga-install))

(provide 'classicist-glossga)
;;; classicist-glossga.el ends here
