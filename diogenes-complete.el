;;; diogenes-complete.el --- completing a lemma as one types -*- lexical-binding: t; -*-

;; Keywords: classics, greek, latin, completion
;; Package-Requires: ((emacs "28.1"))

;; Copyright (C) 2026 Victor Gonçalves de Sousa
;;
;; Author: Victor Gonçalves de Sousa <victor2971@gmail.com>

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

;; HOW A LEMMA IS ASKED FOR, AND WHY IT IS HARD TO ANSWER.  The morphological
;; search -- `l' in the search menu, which is the one search of the corpora
;; that finds a WORD rather than a string -- reads its lemma with
;; `read-from-minibuffer': a plain prompt, no candidates, and the exact lemma
;; or nothing.  So does `diogenes-show-all-forms-greek', and so do the other
;; three word-list commands.
;;
;; That is a hard prompt to answer.  A reader must know, before typing:
;;
;;   * whether the word list spells it `mu/w' or `mu/w1', the trailing digit
;;     distinguishing homographs;
;;   * where the breathing and the accent go -- `e)lpi/s' is not `e(lpi/s'
;;     and not `e)lpis';
;;   * and, in Latin, whether the list carries the macrons: `amo' is stored
;;     `amo_'.
;;
;; Get any of it wrong and the answer is an error, or silence.
;;
;; AND THE LIST IS ALREADY IN MEMORY.  `classicist--get-all-lemmata' reads
;; `greek-lemmata.txt' or `latin-lemmata.txt' into a hash table and caches it.
;; Everything below is a way of letting a reader see into that table while
;; typing, which is what the prompt should have done all along.
;;
;; THE MATCHING RULE, which is the substance of this file: the diacritics one
;; types are the ones one means.
;;
;;   Input with no marks     -> matched against the lemmata with their marks
;;   `muw', `mu'                taken off, so it reaches mu/w, mu/wn, mu/wy
;;                              alike.  The common case, and the one a reader
;;                              who is unsure of the accent needs.
;;
;;   Input with a mark       -> matched as spelled, so `mu/' reaches mu/w and
;;   `mu/w', `μύω'              not mu/wn.  The marks were typed and are
;;                              meant.
;;
;; Greek may be typed as beta code or as Unicode, either way; the input is
;; converted before anything is compared, so the two are one question.
;;
;; WHY A COMPLETION STYLE AND NOT A TABLE.  A table cannot do this on its own
;; under the completion frameworks people run: orderless, which Doom installs,
;; asks the table for everything and then filters the list itself with regexps
;; built from the raw input -- so a table that wanted to match `mu/w' against
;; `μύω' would never be consulted.  A style attached to a CATEGORY is used
;; instead of orderless for that category alone, and leaves every other prompt
;; in Emacs exactly as it was.

;;; Code:

(require 'seq)
(require 'subr-x)
(require 'ucs-normalize)

(declare-function classicist--get-all-lemmata "classicist-lookup" (lang))
;; THIS SUITE'S OWN, in `classicist.el', which this file does not require:
;; the completion is wanted by a prompt and the prompt by a command, so
;; requiring the file that defines the menu would be the wrong direction.
;; Guarded with `fboundp' where it is called, which is what the declaration
;; records rather than replaces.
(declare-function diogenes--perseus-path "classicist" ())
(declare-function diogenes--beta-to-utf8 "diogenes-utils" (str))
(declare-function diogenes--utf8-to-beta "diogenes-utils" (str))

(defgroup diogenes-complete nil
  "Completing a lemma as one types."
  :group 'diogenes
  :prefix "diogenes-complete-")

(defcustom diogenes-complete-lemmata t
  "Whether the lemma prompts offer the word list to complete on.

Non-nil is the prompt described in this file\\='s commentary: candidates as one
types, beta code or Unicode, the diacritics optional.  Nil restores
`read-from-minibuffer\\=' and `(interactive \"s\")\\=', for a reader who would
rather type the lemma exactly and not wait for the list to be read."
  :type 'boolean
  :group 'diogenes-complete)

(defcustom diogenes-complete-prefix-first t
  "Whether prefixes are offered before the middle of a word.

Non-nil offers the lemmata that BEGIN with what was typed, and those that
merely contain it only where no lemma begins with it: `lo\\=' means `lo/gos\\='
before it means `a)nalogi/a\\='.  Nil offers both at once, alphabetically, which
is a longer list and a fairer one."
  :type 'boolean
  :group 'diogenes-complete)


;;; The bare form of a word

(defun diogenes-complete--bare (string)
  "STRING reduced to its letters, lower case.

WHAT IS COMPARED when no diacritic was typed.  Everything that is not a letter
goes: in beta code the diacritics ARE punctuation -- `mu/w\\=' is mu, acute,
omega -- and the asterisk that marks a capital goes with them, which is right,
a reader who omits accents not meaning to distinguish Zeus from zeus.  In
Unicode the marks are combining characters once decomposed, and a precomposed
letter is decomposed here to bring them out.  In Latin the macrons of the word
list, `amo_\\=' and `su^s\\=', go the same way and for the same reason.

Final sigma is made plain, the two being one letter in every question anybody
asks of a word list."
  (let ((letters
         (seq-filter
          (lambda (character)
            (memq (get-char-code-property character 'general-category)
                  '(Ll Lu Lt Lo Lm)))
          (string-to-list (ucs-normalize-NFD-string (downcase string))))))
    (replace-regexp-in-string "ς" "σ" (apply #'string letters))))

(defun diogenes-complete--marked-p (string)
  "Whether STRING carries any diacritic at all.

This is what decides how strictly it is matched, and it is deliberately the
reader\\='s own doing rather than a setting: typing an accent asks for that
accent, and omitting it asks for the word however it is accented."
  (or (string-match-p "[()/\\\\=|+*_^]" string)
      (seq-some (lambda (character)
                  (memq (get-char-code-property character 'general-category)
                        '(Mn Mc Me)))
                (string-to-list (ucs-normalize-NFD-string string)))))

(defun diogenes-complete--as-stored (string lang)
  "STRING as the word list of LANG spells it.

Greek typed as Unicode becomes beta code, the lists being beta code
throughout; Latin is left alone.  `diogenes--greek-ensure-beta\\=' does the same
thing and is not used here, this file being loadable before it."
  (if (and (string= lang "greek")
           (string-match-p "\\cg" string)
           (fboundp 'diogenes--utf8-to-beta))
      (diogenes--utf8-to-beta string)
    string))


;;; The candidates, indexed once and kept on disk

;; WHY A CACHE AT ALL.  `classicist--get-all-lemmata' parses the whole of
;; `greek-lemmata.txt' into a hash table -- every lemma with every attested
;; form and every analysis of it -- and says so while it works, because it
;; takes a while.  For the prompt that is a great deal of work to do before a
;; reader can type the first letter: what the prompt needs is the LEMMATA, and
;; the forms only matter once one has been chosen.
;;
;; SO THIS INDEXES THE FILE ONCE AND WRITES DOWN THREE THINGS PER LEMMA: how
;; the word list spells it, how that reads as Greek, and how it reads with the
;; diacritics off -- the first for the search, the second for the reader, the
;; third for the matching.  Some hundred thousand lines, written as plain text,
;; one lemma to a line, read back with one `insert-file-contents' and a split.
;;
;; AND THE OFFSETS, which is what makes the forms cheap too.  Each lemma's
;; records are somewhere in the file, and the index remembers where -- so the
;; forms of one lemma are got by reading those few hundred bytes rather than
;; the whole file.  It is the same trick Diogenes uses for its dictionaries,
;; which seek to a byte offset and read a line rather than search.
;;
;; THE CACHE IS CHECKED AGAINST THE FILE, by size and modification time, so a
;; new Perseus release is noticed rather than answered from the old index.
;; `diogenes-complete-rebuild' forces it, for a file changed in place within
;; the same second.

(defcustom diogenes-complete-cache-directory
  (expand-file-name "diogenes-complete/" user-emacs-directory)
  "Where the lemma index is kept.

One file per language, plain text, some megabytes.  Written the first time a
lemma prompt is used and read at every one after."
  :type 'directory
  :group 'diogenes-complete)

(defvar diogenes-complete--cache nil
  "Per language, in memory: an alist of (LANG PAIRS OFFSETS).
PAIRS is (CANDIDATE . BARE) and OFFSETS a hash from a candidate to the places
in the word list where its records are.")

(defvar diogenes-complete--built (make-hash-table :test 'equal)
  "The built candidate lists by language, as LANG -> (PAIRS . CANDIDATES).

WHY A CACHE AND NOT A `mapcar\=' EACH TIME.  Every prompt rebuilt every
candidate -- a hundred thousand of them, each one propertized with its Greek
and its bare letters so helm can match them -- and then sorted the result by
length.  Measured at 2.7 SECONDS A PROMPT, and the same on the second
prompt of a session as on the first: nothing about it was once-only.

AND NONE OF IT DEPENDS ON WHAT WAS TYPED.  The candidates are a function of
the word list alone, which `diogenes-complete--pairs\=' already caches and
which this file already checks for staleness by size and modification time.
So the built list is as cacheable as the pairs it is built from.

READING THE INDEX WAS NEVER THE COST, for the record: that is one
`insert-file-contents\=' and a split, measured at a fifth of a second.  The
three seconds were all in the building.

`diogenes-complete-rebuild\=' empties this along with the rest, a new Perseus
release wanting new candidates as much as new pairs.")

(defun diogenes-complete--lemmata-file (lang)
  "The word list of LANG."
  (unless (fboundp 'diogenes--perseus-path)
    (user-error "Diogenes is not loaded"))
  (let ((file (file-name-concat (diogenes--perseus-path)
                                (concat lang "-lemmata.txt"))))
    (unless (file-readable-p file)
      (user-error "No %s word list at %s" lang file))
    file))

(defun diogenes-complete--cache-file (lang)
  "Where LANG's index is written."
  (expand-file-name (concat lang "-lemmata-index.txt")
                    diogenes-complete-cache-directory))

(defun diogenes-complete--stamp (file)
  "FILE's size and modification time, as one string.
ENOUGH TO NOTICE A NEW RELEASE and cheap to compute; not enough to notice a
file rewritten in place within the same second, which is what
`diogenes-complete-rebuild' is for."
  (let ((attributes (file-attributes file)))
    (format "%d %s"
            (file-attribute-size attributes)
            (format-time-string "%s" (file-attribute-modification-time
                                      attributes)))))

(defun diogenes-complete--build (lang)
  "Read LANG's word list and write the index.  Return (PAIRS OFFSETS).

READ LITERALLY AND BY BYTE.  The offsets written down are byte positions into
the file, which is how they are read back -- `insert-file-contents' takes them
that way -- so the buffer must not be decoded on the way in."
  (let ((file (diogenes-complete--lemmata-file lang))
        (offsets (make-hash-table :test #'equal))
        (greek (string= lang "greek"))
        (pairs nil)
        (lines 0))
    (message "Indexing the %s lemmata, once ..." lang)
    (with-temp-buffer
      (set-buffer-multibyte nil)
      (insert-file-contents-literally file)
      (goto-char (point-min))
      (while (not (eobp))
        (let* ((start (point))
               (end (line-end-position))
               (tab (save-excursion
                      (goto-char start)
                      (and (search-forward "\t" end t) (1- (point))))))
          (when tab
            (let* ((full (buffer-substring-no-properties start tab))
                   ;; THE KEY IS THE LEMMA WITHOUT ITS HOMOGRAPH DIGIT, as
                   ;; `diogenes--lemmata-file-to-hashtable' has it: `le/gw1'
                   ;; and `le/gw2' are one key and two records, and the
                   ;; records are told apart after the choice, not before it.
                   (key (if (string-match "[0-9]$" full)
                            (substring full 0 (match-beginning 0))
                          full)))
              (puthash key (cons (cons start end) (gethash key offsets))
                       offsets)))
          (setq lines (1+ lines))
          (forward-line 1))))
    ;; The candidates are the keys, converted once.
    ;; THE BARE FORM IS THE BETA LEMMA'S, and this is the one thing here that
    ;; has to be right.  It was the GREEK lemma's bared -- Greek letters with
    ;; the accents off, `μυω' -- while a reader typing `muw' reduces to Latin
    ;; letters, so the two could never be equal and unaccented beta code
    ;; matched nothing at all.  Both sides are now the word list's own script,
    ;; and Unicode input is brought to it before it is compared.  The Greek is
    ;; for the reader to see and for nothing else.
    (maphash
     (lambda (key _places)
       (push (cons key (diogenes-complete--bare key)) pairs))
     offsets)
    (setq pairs (sort pairs (lambda (a b) (string-lessp (cdr a) (cdr b)))))
    (message "Indexing the %s lemmata: %d lines, %d lemmata"
             lang lines (length pairs))
    (diogenes-complete--write lang pairs offsets)
    (list pairs offsets)))

(defun diogenes-complete--write (lang pairs offsets)
  "Write LANG's index: PAIRS and OFFSETS, as plain text."
  (condition-case error
      (progn
        (make-directory diogenes-complete-cache-directory t)
        (with-temp-file (diogenes-complete--cache-file lang)
          ;; VERSION 2: the second column changed meaning, an index written
          ;; by the earlier code holding Greek where this expects beta code.
          (insert (format "# diogenes-complete 2 %s %s\n" lang
                          (diogenes-complete--stamp
                           (diogenes-complete--lemmata-file lang))))
          (dolist (pair pairs)
            (insert (car pair) "\t" (cdr pair) "\t"
                    (mapconcat (lambda (place)
                                 (format "%d-%d" (car place) (cdr place)))
                               (gethash (car pair) offsets) ",")
                    "\n"))))
    ;; A READ-ONLY HOME DIRECTORY is a reason to do the work every session,
    ;; not a reason to fail: the index is a convenience and the prompt works
    ;; without it.
    (error (message "Could not write the lemma index: %s"
                    (error-message-string error)))))

(defun diogenes-complete--read (lang)
  "LANG's index from its cache file, or nil where there is none to trust."
  (let ((file (diogenes-complete--cache-file lang)))
    (when (file-readable-p file)
      (condition-case nil
          (with-temp-buffer
            (insert-file-contents file)
            (goto-char (point-min))
            (let ((header (buffer-substring-no-properties
                           (point) (line-end-position)))
                  (wanted (format "# diogenes-complete 2 %s %s" lang
                                  (diogenes-complete--stamp
                                   (diogenes-complete--lemmata-file lang)))))
              ;; STALE IS WORSE THAN ABSENT: a word list replaced by a new
              ;; release would otherwise go on being answered from the old
              ;; index, and a lemma that is simply missing is the hardest
              ;; kind of fault to think to blame on a cache.
              (when (equal header wanted)
                (forward-line 1)
                (let ((offsets (make-hash-table :test #'equal))
                      (pairs nil))
                  (while (not (eobp))
                    (let ((fields (split-string
                                   (buffer-substring-no-properties
                                    (point) (line-end-position))
                                   "\t")))
                      (when (= (length fields) 3)
                        (push (cons (nth 0 fields) (nth 1 fields)) pairs)
                        (puthash (nth 0 fields)
                                 (mapcar
                                  (lambda (place)
                                    (let ((two (split-string place "-")))
                                      (cons (string-to-number (nth 0 two))
                                            (string-to-number (nth 1 two)))))
                                  (split-string (nth 2 fields) "," t))
                                 offsets)))
                    (forward-line 1))
                  (list (nreverse pairs) offsets)))))
        (error nil)))))

(defun diogenes-complete--index (lang)
  "LANG's index, from memory, from the cache file, or built."
  (let ((known (assoc lang diogenes-complete--cache)))
    (unless known
      (setq known (cons lang (or (diogenes-complete--read lang)
                                 (diogenes-complete--build lang))))
      (push known diogenes-complete--cache))
    (cdr known)))

(defun diogenes-complete--pairs (lang)
  "Every lemma of LANG with its bare form, as (CANDIDATE . BARE)."
  (nth 0 (diogenes-complete--index lang)))

(defun diogenes-complete-records (lemma lang)
  "The word list's records for LEMMA in LANG, read by offset.

THE FEW HUNDRED BYTES THAT MATTER.  A lemma's records are at known places in
the file, so they are read from those places -- which is the whole point of
keeping the offsets, and means that choosing a lemma costs no more than
looking one up.

Each record comes back in the shape `classicist--process-lemma' expects:
\\(FULL-LEMMA NUMBER . ENTRIES)."
  (let* ((index (diogenes-complete--index lang))
         (places (gethash lemma (nth 1 index)))
         (file (diogenes-complete--lemmata-file lang))
         (records nil))
    (dolist (place places)
      (let ((line (with-temp-buffer
                    (set-buffer-multibyte nil)
                    (insert-file-contents-literally
                     file nil (1- (car place)) (1- (cdr place)))
                    (decode-coding-string (buffer-string) 'utf-8))))
        (let ((fields (split-string line "\t")))
          (when (cdr fields)
            (push (nconc (list (nth 0 fields)
                               (string-to-number (nth 1 fields)))
                         (cddr fields))
                  records)))))
    (nreverse records)))

(defun diogenes-complete-forget ()
  "Forget the lemma index held in memory.
The files on disk are kept: they carry the word list's own size and time and
are passed over of their own accord once that has changed."
  (interactive)
  (setq diogenes-complete--cache nil)
  (message "The lemma index is forgotten"))

;;;###autoload
(defun diogenes-complete-rebuild (&optional lang)
  "Index the word list again, LANG or both, and write it.

Wanted where a word list has been changed in place within the same second as
before -- which the size and time cannot see -- and after a Perseus release
that happens to be the same length, which would be a remarkable coincidence
and is cheap to rule out."
  (interactive (list (completing-read "Language: " '("greek" "latin") nil t)))
  (dolist (one (if lang (list lang) '("greek" "latin")))
    (setq diogenes-complete--cache
          (assoc-delete-all one diogenes-complete--cache))
    ;; THE BUILT CANDIDATES GO TOO.  They are made from the pairs, so pairs
    ;; rebuilt and candidates kept would answer a new word list from the old
    ;; strings -- and a lemma simply missing is the hardest kind of fault to
    ;; think to blame on a cache, which is what the staleness check above
    ;; already says about this file's other one.
    (remhash one diogenes-complete--built)
    (ignore-errors
      (push (cons one (diogenes-complete--build one))
            diogenes-complete--cache))))

;;; The style

(defvar diogenes-complete--pairs nil
  "The candidates the style is to filter.
Bound around a prompt rather than set, so that a Greek prompt and a Latin one
do not have to know about each other.")

(defun diogenes-complete--filter (input pairs)
  "The candidates in PAIRS that INPUT points at.

See this file\\='s commentary for the rule.  The language is not needed here:
the input has already been brought to the spelling of the list it is being
matched against."
  (let* ((marked (diogenes-complete--marked-p input))
         ;; CONVERTED HERE AND NOWHERE ELSE.  Greek typed at the prompt is
         ;; brought to the word list's spelling before anything is compared --
         ;; one short string, once per keystroke -- so `μύω' and `mu/w' are
         ;; one question and the text the reader typed is left as they typed
         ;; it.  Converting the minibuffer itself was the first attempt and
         ;; was wrong twice over: it rewrote what a reader was in the middle
         ;; of typing, and with an input method it converted a combining mark
         ;; on its own and made nonsense of the rest.
         (stored (if (and (string-match-p "\\cg" input)
                          (fboundp 'diogenes--utf8-to-beta))
                     (diogenes--utf8-to-beta input)
                   input))
         (needle (if marked stored (diogenes-complete--bare stored)))
         (get (if marked #'car #'cdr)))
    (cond
     ((string-empty-p needle) (mapcar #'car pairs))
     (t
      (let ((prefixes nil)
            (inside nil))
        (dolist (pair pairs)
          (let ((against (funcall get pair)))
            (cond ((string-prefix-p needle against)
                   (push (car pair) prefixes))
                  ((string-search needle against)
                   (push (car pair) inside)))))
        (setq prefixes (nreverse prefixes))
        (setq inside (nreverse inside))
        (if diogenes-complete-prefix-first
            (or prefixes inside)
          (append prefixes inside)))))))

(defun diogenes-complete--all (string _table pred _point)
  "Every completion of STRING, by our own rule."
  (let ((pairs (or diogenes-complete--pairs nil)))
    (when pred
      (setq pairs (seq-filter (lambda (pair) (funcall pred (car pair)))
                              pairs)))
    (diogenes-complete--filter string pairs)))

(defun diogenes-complete--try (string table pred point)
  "Complete STRING as far as it goes, which is usually not at all.
One match is taken; anything else is left as typed, `TAB' having nothing
useful to do with forty Greek words beyond showing them."
  (let ((matches (diogenes-complete--all string table pred point)))
    (cond
     ((null matches) nil)
     ((and (null (cdr matches)) (not (equal (car matches) string)))
      (cons (car matches) (length (car matches))))
     (t (cons string point)))))

(add-to-list 'completion-styles-alist
             '(diogenes-lemma
               diogenes-complete--try
               diogenes-complete--all
               "Lemmata by beta code or Unicode, diacritics optional."))

(add-to-list 'completion-category-overrides
             '(diogenes-lemma (styles diogenes-lemma)))


;;; The prompt

;;;###autoload

(defvar diogenes-complete--greek (make-hash-table :test #'equal)
  "Every Greek lemma\\='s beta code and its Greek, as kept and as converted.")

(defvar diogenes-complete--greek-read nil
  "Whether the kept Greek has been read this session.")

(defvar diogenes-complete--greek-new nil
  "Whether Greek has been converted that the file does not hold yet.")

(defvar diogenes-complete--building nil
  "The language whose candidates are being built, for the Greek kept.")

(defun diogenes-complete--greek-file ()
  "Where the Greek of the lemmata is kept, beside the index."
  (expand-file-name "greek-lemmata-unicode.txt" diogenes-complete-cache-directory))

(defun diogenes-complete--greek-load ()
  "Read the Greek kept in its file, once a session, when it is the word
list\\='s: the file\\='s first line is the stamp of the list it was made from."
  (unless diogenes-complete--greek-read
    (setq diogenes-complete--greek-read t)
    (let ((file (diogenes-complete--greek-file))
          (stamp (ignore-errors
                   (diogenes-complete--stamp
                    (diogenes-complete--lemmata-file "greek")))))
      (when (and stamp (file-readable-p file))
        (with-temp-buffer
          (let ((coding-system-for-read 'utf-8))
            (insert-file-contents file))
          (goto-char (point-min))
          (when (equal (buffer-substring-no-properties (point) (line-end-position))
                       stamp)
            (forward-line 1)
            (while (not (eobp))
              (let* ((line (buffer-substring-no-properties
                            (point) (line-end-position)))
                     (tab (string-search "\t" line)))
                (when tab
                  (puthash (substring line 0 tab) (substring line (1+ tab))
                           diogenes-complete--greek)))
              (forward-line 1))))))))

(defun diogenes-complete--greek-of (beta)
  "BETA in Greek, from what is kept, or converted and kept from now on."
  (diogenes-complete--greek-load)
  (or (gethash beta diogenes-complete--greek)
      (let ((greek (and (fboundp 'diogenes--beta-to-utf8)
                        (ignore-errors (diogenes--beta-to-utf8 beta)))))
        (when greek
          (puthash beta greek diogenes-complete--greek)
          (setq diogenes-complete--greek-new t))
        greek)))

(defun diogenes-complete--greek-save ()
  "Write the Greek converted this session to its file, with the word list\\='s stamp.

ONLY WHEN IT IS GREEK.  A cache written while the conversion is missing, or
returns its input, would hold beta code and read back as an answer -- the
reason the Greek was not kept at first.  So nothing is written unless the
conversion is there and turns beta code into something else."
  (when (and diogenes-complete--greek-new
             (fboundp 'diogenes--beta-to-utf8)
             (not (equal (ignore-errors (diogenes--beta-to-utf8 "lo/gos"))
                         "lo/gos")))
    (let ((stamp (ignore-errors
                   (diogenes-complete--stamp
                    (diogenes-complete--lemmata-file "greek")))))
      (when stamp
        (make-directory diogenes-complete-cache-directory t)
        (let ((coding-system-for-write 'utf-8))
          (with-temp-file (diogenes-complete--greek-file)
            (insert stamp "\n")
            (maphash (lambda (beta greek) (insert beta "\t" greek "\n"))
                     diogenes-complete--greek)))
        (setq diogenes-complete--greek-new nil)))))

(defun diogenes-complete--built-file (lang)
  "Where LANG\\='s candidates are kept, built, beside the index."
  (expand-file-name (concat lang "-lemmata-candidates.eld")
                    diogenes-complete-cache-directory))

(defun diogenes-complete--built-read (lang)
  "LANG\\='s candidates as kept, (CANDIDATE . BARE) each, when the file\\='s
first line is the stamp of the word list they were built from; or nil."
  (let ((file (diogenes-complete--built-file lang))
        (stamp (ignore-errors
                 (diogenes-complete--stamp (diogenes-complete--lemmata-file lang)))))
    (when (and stamp (file-readable-p file))
      (with-temp-buffer
        (let ((coding-system-for-read 'utf-8))
          (insert-file-contents file))
        (goto-char (point-min))
        (when (equal (buffer-substring-no-properties (point) (line-end-position))
                     stamp)
          (forward-line 1)
          (ignore-errors (read (current-buffer))))))))

(defun diogenes-complete--built-write (lang built)
  "Keep BUILT, LANG\\='s candidates, with the word list\\='s stamp.
FOR GREEK, ONLY WHEN THE CONVERSION IS THERE, the candidates then carrying
their Greek: built without it they would be kept as though complete."
  (let ((stamp (ignore-errors
                 (diogenes-complete--stamp (diogenes-complete--lemmata-file lang)))))
    (when (and stamp
               (or (not (equal lang "greek"))
                   (and (fboundp 'diogenes--beta-to-utf8)
                        (not (equal (ignore-errors (diogenes--beta-to-utf8 "lo/gos"))
                                    "lo/gos")))))
      (make-directory diogenes-complete-cache-directory t)
      (let ((coding-system-for-write 'utf-8)
            (print-length nil)
            (print-level nil)
            (print-escape-multibyte nil))
        (with-temp-file (diogenes-complete--built-file lang)
          (insert stamp "\n")
          (prin1 built (current-buffer))
          (insert "\n"))))))

(defun diogenes-complete--built (lang)
  "LANG\='s candidates, built once: (PAIRS . CANDIDATES), or nil.

PAIRS carry the propertized candidate in the car and the bare letters in the
cdr, which is what the completion style compares.  CANDIDATES are the cars
sorted shorter-first -- see the comment in `diogenes-read-lemma\=' for why the
order has to live in the list and not in the style."
  (or (gethash lang diogenes-complete--built)
      ;; READ, WHERE IT WAS BUILT BEFORE: a session reads the list it needs,
      ;; and only a new word list, or the first session, builds it.
      (let ((kept (diogenes-complete--built-read lang)))
        (when kept
          (puthash lang
                   (cons kept (sort (mapcar #'car kept)
                                    (lambda (a b) (< (length a) (length b)))))
                   diogenes-complete--built)))
      (let ((pairs (ignore-errors (diogenes-complete--pairs lang)))
            ;; THE GREEK FROM ITS FILE, where it was kept from a session
            ;; before: converting 63,718 lemmata is the second or two that
            ;; the first prompt of a session used to wait.
            (diogenes-complete--building lang))
        (when pairs
          (let* ((built (mapcar (lambda (pair)
                                  (cons (diogenes-complete--candidate
                                         (car pair) (cdr pair))
                                        (cdr pair)))
                                pairs))
                 (sorted (sort (mapcar #'car built)
                               (lambda (a b) (< (length a) (length b))))))
            (when (equal lang "greek") (diogenes-complete--greek-save))
            (diogenes-complete--built-write lang built)
            (puthash lang (cons built sorted)
                     diogenes-complete--built))))))

(defcustom diogenes-complete-prepare-at-startup t
  "Whether the Greek lemmata are made ready for completion after Emacs starts.
A few seconds after start-up, while Emacs is idle, the list is read from the
file it is kept in -- or, the first time, built and written there -- so that
the first lemma field or prompt of a session finds it ready.  Diogenes is
loaded for it where it is not loaded yet."
  :type 'boolean
  :group 'diogenes-complete)

;;;###autoload
(defun diogenes-complete-prepare (&optional lang)
  "Make LANG\\='s lemmata ready for completion; LANG is \"greek\" when not given."
  (let ((lang (or lang "greek")))
    (unless (fboundp 'diogenes--perseus-path)
      (require 'diogenes nil t))
    (ignore-errors (diogenes-complete--built lang))))

;;;###autoload
(defun diogenes-complete-prepare-later ()
  "Make the Greek lemmata ready once Emacs, started, has been idle a while."
  (when (bound-and-true-p diogenes-complete-prepare-at-startup)
    (run-with-idle-timer 3 nil #'diogenes-complete-prepare "greek")))

;; THE HOOK ITSELF, AUTOLOADED, so that it is there when Emacs starts and not
;; only once this file loads.  `add-to-list' and not `add-hook': the form must
;; ask nothing of this file, which has not loaded when it runs, and a hook is
;; a list; the one name in it is autoloaded above.
;;;###autoload
(add-to-list 'emacs-startup-hook #'diogenes-complete-prepare-later)

(defun diogenes-read-lemma (lang &optional prompt)
  "Read a lemma of LANG, completing on its word list, and return it as stored.

LANG is \"greek\" or \"latin\".  What comes back is spelled as the word list
spells it -- beta code for Greek -- which is what every caller wants, none of
them having any use for the Unicode a reader may have typed.

Falls back on a plain prompt where `diogenes-complete-lemmata\\=' is nil or the
word list cannot be read, so a caller may use this unconditionally."
  ;; HELM WILL NOT ACCEPT A NON-CANDIDATE ON RET, and the docstring below
  ;; says this prompt takes one: what comes back is either a candidate or
  ;; whatever was typed, converted at the end.  So Unicode and beta both
  ;; worked under vertico and neither under helm.
  ;;
  ;; BOUND HERE because the alist is keyed on the COMMAND, and the commands
  ;; that call this have other prompts helm shows well.
  (defvar helm-completing-read-handlers-alist)
  (let ((prompt (or prompt (format "Lemma (%s): " lang))))
    (if (not diogenes-complete-lemmata)
        (diogenes-complete--as-stored (read-from-minibuffer prompt) lang)
      (let* ((built (diogenes-complete--built lang)))
        (if (not built)
            (diogenes-complete--as-stored (read-from-minibuffer prompt) lang)
          (let* ((pairs
                  ;; EACH CANDIDATE CARRIES ITS GREEK AND ITS BARE LETTERS,
                  ;; unseen, so that helm can match them: it uses no
                  ;; completion style and this file does all its matching in
                  ;; one.  The style is unaffected -- the beta is still the
                  ;; prefix it compares, and the bare is still the cdr.
                  ;; BUILT ONCE AND KEPT: see `diogenes-complete--built',
                  ;; which holds this and the sorted candidates below.  The
                  ;; `mapcar' was here and ran on every prompt.
                  (car built))
                 (diogenes-complete--pairs pairs)
                 (candidates
                  ;; SHORTER FIRST, because the list is alphabetical and a
                  ;; reader typing `leg' was shown a)le/gw before le/gw --
                  ;; every compound and every alpha privative of a word
                  ;; sorting before the word itself.
                  ;;
                  ;; FREQUENCY WOULD BE BETTER and is not available: the word
                  ;; list's second field is an offset into the analyses, not a
                  ;; count.  Length is a good proxy for a word list -- a
                  ;; compound is always longer than what it compounds, and the
                  ;; simple verb is what a short input usually means.
                  ;;
                  ;; AND IT HAS TO BE HERE rather than in the completion
                  ;; style: this file registers one, and Doom sets
                  ;; completion-category-overrides after we do, so ours is
                  ;; gone and orderless matches instead.  An order in the
                  ;; candidate list survives whatever style a reader has,
                  ;; display-sort-function being identity already.
                  ;; AND SORTED ONCE, the sort being over a hundred
                  ;; thousand strings and no cheaper than the building.
                  (cdr built))
                 (shown
                  ;; GREEK IS SHOWN AS GREEK, AND FIRST.  The list is beta
                  ;; code and a reader completing on `memuk' is completing on
                  ;; nothing they can read -- so the Greek goes in front,
                  ;; where the eye is, and the beta follows it, that being
                  ;; what one may want to copy and what the search will
                  ;; actually use.
                  ;;
                  ;; IT HAS TO BE THE PREFIX and cannot be the candidate: the
                  ;; candidate IS the string that comes back and that the
                  ;; style matches against, and both of those must be the beta
                  ;; the word list is keyed on.  An affixation is displayed
                  ;; PREFIX CANDIDATE SUFFIX, so putting the Greek in the
                  ;; prefix puts it first without changing what anything else
                  ;; sees.
                  (and (string= lang "greek")
                       (fboundp 'diogenes--beta-to-utf8)))
                 (table
                  (lambda (string predicate action)
                    (pcase action
                      ('metadata
                       `(metadata
                         (category . diogenes-lemma)
                         (display-sort-function . identity)
                         (cycle-sort-function . identity)
                         ,@(when shown
                             `((affixation-function
                                . ,#'diogenes-complete--affix)))))
                      (_ (complete-with-action action candidates
                                               string predicate))))))
            ;; THE INPUT IS BROUGHT TO THE LIST'S OWN SPELLING BEFORE IT IS
            ;; MATCHED, which is why Unicode works: what the style compares is
            ;; beta against beta, and the conversion happens here, once per
            ;; keystroke, on one short string.
            (let ((answer (completing-read prompt table nil nil)))
              ;; WHAT COMES BACK is either a candidate -- already the word
              ;; list's own spelling -- or whatever was typed, which is
              ;; converted here, once, at the end.
              ;; CUT BACK TO THE BETA, the hidden Greek and bare letters
              ;; being for the matching and nothing else.  A string typed
              ;; rather than chosen has none and comes through unchanged.
              (diogenes-complete--as-stored
               (diogenes-complete--candidate-beta (string-trim answer))
               lang))))))))

(defcustom diogenes-complete-greek-width 20
  "How wide the Greek column is, in display columns.

The Greek is shown before the beta code and padded to this, so that the beta
lines up down the page: a column of it that wandered with the length of each
Greek word would be harder to read than no column at all.  Twenty, because
`a)/nqrwpos\=' converted is nine and the compounds run to twenty."
  :type 'integer
  :group 'diogenes-complete)

(defun diogenes-complete--candidate (beta bare)
  "BETA as a candidate, with its Greek and its BARE letters unseen.

HELM DOES NOT USE COMPLETION STYLES, and this file does all its matching in
one -- so under helm nothing but literal beta ever matched.  The Greek and the
bare letters go into the candidate to be found there instead.

THE BETA STAYS FIRST, because the style orders prefixes before middles and a
candidate beginning with Greek would have no beta prefix to find.  The rest is
invisible: it has to be in the string to be matched and would undo the display
otherwise."
  (let* ((greek (if (equal diogenes-complete--building "greek")
                    (diogenes-complete--greek-of beta)
                  (and (fboundp 'diogenes--beta-to-utf8)
                       (ignore-errors (diogenes--beta-to-utf8 beta)))))
         (extra (string-join
                 (delq nil (list (and greek (not (string= greek beta)) greek)
                                 (and bare (not (string= bare beta)) bare)))
                 "  ")))
    (if (string-empty-p extra)
        beta
      (concat beta (propertize (concat "  " extra) 'invisible t)))))

(defun diogenes-complete--candidate-beta (candidate)
  "The beta code CANDIDATE begins with.
Two spaces separate it from the hidden Greek and bare letters, and beta code
contains no space.  A string typed rather than chosen has none either and
comes back unchanged."
  (car (split-string candidate "  " t)))

(defun diogenes-complete--affix (candidates)
  "CANDIDATES as (BETA GREEK-PREFIX EMPTY-SUFFIX), for the completion display."
  (mapcar
   (lambda (candidate)
     (let* ((beta (diogenes-complete--candidate-beta candidate))
            ;; THE BETA PART ONLY.  The candidate carries its Greek and its
            ;; bare letters invisibly -- see `diogenes-complete--candidate'
            ;; -- and converting the whole of it would convert those too.
            ;;
            ;; CONVERTED HERE AND NOT READ BACK, though it is in the
            ;; candidate already and this is the second conversion of the
            ;; same string.  Two attempts at reading it instead both broke
            ;; the prompt: splitting on two spaces lost the Greek, the
            ;; extras being joined by two spaces as well as separated by
            ;; them; and a text property of its own stopped the completion
            ;; matching altogether.  A second a prompt is the price of a
            ;; prompt that works, until somebody understands why.
            (greek (or (diogenes-complete--greek-of beta) beta))
            (pad (max 1 (- diogenes-complete-greek-width
                           (string-width greek)))))
       (list candidate
             (concat greek (make-string pad ?\s))
             "")))
   candidates))

;;;###autoload
(defun diogenes-read-greek-lemma (&optional prompt)
  "Read a Greek lemma with completion; return beta code."
  (diogenes-read-lemma "greek" (or prompt "Greek lemma: ")))

;;;###autoload
(defun diogenes-read-latin-lemma (&optional prompt)
  "Read a Latin lemma with completion."
  (diogenes-read-lemma "latin" (or prompt "Latin lemma: ")))

;;; Choosing between the records of one lemma

;; WHY THERE IS A SECOND PROMPT AT ALL.  The word list is keyed on the lemma
;; with its homograph digit taken OFF -- `diogenes--lemmata-file-to-hashtable'
;; strips a trailing number -- so one key collects every record spelled that
;; way: `le/gw1' and `le/gw2' are LSJ's two verbs, to gather and to say, and
;; they arrive together under `le/gw'.  `diogenes--lemma-forms-list' then asks
;; which was meant, and asked it with `completing-read' over the processed
;; entries, whose car is the lemma as converted -- which for three records of
;; one spelling is three identical lines.  A choice between indistinguishables
;; is not a choice.
;;
;; SO TWO THINGS HAPPEN HERE.  Records that are the same record -- same full
;; lemma and the same forms, which the list does hold in places -- are merged,
;; and where that leaves one there is nothing to ask.  What remains is labelled
;; with what distinguishes it: the full lemma with its digit, the dictionary
;; offset, and how many forms are attested, which is usually the thing that
;; tells a reader which of two homographs is the one they meant.

(defun diogenes-complete--entry-forms (entry)
  "The forms of ENTRY, as processed by `classicist--process-lemma'.
ENTRY is (LEMMA RAW-LEMMA NUMBER . FORMS), each form being (FORM . ANALYSES)."
  (cdddr entry))

(defun diogenes-complete-merge-lemmata (entries)
  "ENTRIES grouped by the dictionary entry each points at.

THE NUMBER IS THE ANSWER.  Every record of the word list carries one -- the
third element of a processed entry, and the byte offset of the article in the
dictionary, which is how Diogenes reaches an article at all: it seeks to the
offset and reads.  So two records with the SAME number are two records of ONE
article, whatever else differs between them, and offering a reader a choice
between them is offering a choice that has no answer.  Their forms are
UNIONED, which is what the records were: the word list splits a long entry's
forms across more than one line.

Two records with DIFFERENT numbers are two articles -- LSJ's λέγω to gather
and λέγω to say, stored `le/gw1' and `le/gw2' under the one key, the word
list being keyed on the lemma with its homograph digit taken off.  That choice
is real and is put to the reader.

Grouped by the number AND the full lemma, the pair being what identifies an
article; the first record's spelling and order are kept."
  (let ((groups nil))
    (dolist (entry entries)
      (let* ((key (list (nth 1 entry) (nth 2 entry)))
             (known (assoc key groups)))
        (if known
            ;; UNIONED BY THE FORM, keeping the analyses first seen: the same
            ;; form in two records of one article is the same form.
            (setcdr known
                    (let ((merged (cdr known)))
                      (dolist (form (diogenes-complete--entry-forms entry))
                        (unless (assoc (car form) (cdddr merged))
                          (setcdr (last merged) (list form))))
                      merged))
          (push (cons key (copy-sequence entry)) groups))))
    (mapcar #'cdr (nreverse groups))))

(defun diogenes-complete--lemma-labels (entries)
  "ENTRIES as an alist of (LABEL . ENTRY), each label distinguishing its own.

THE NUMBER IS SHOWN ONLY WHERE IT HAS TO BE.  Where the full lemmas differ --
`le/gw1' against `le/gw2' -- that is what a reader recognises and the offset
is noise.  Where they do not, the offset is the only thing that tells the two
apart and leaving it out would reproduce the fault this replaced."
  (let* ((raws (mapcar (lambda (entry) (nth 1 entry)) entries))
         (ambiguous (/= (length (delete-dups (copy-sequence raws)))
                        (length raws))))
    (mapcar
     (lambda (entry)
       (let* ((shown (or (nth 0 entry) "?"))
              (raw (or (nth 1 entry) "?"))
              (number (nth 2 entry))
              (forms (length (diogenes-complete--entry-forms entry)))
              (pad (max 1 (- diogenes-complete-greek-width
                             (string-width shown)))))
         (cons (format "%s%s%-14s %s%d form%s"
                       shown (make-string pad ?\s) raw
                       (if (and ambiguous number)
                           (format "entry %s, " number) "")
                       forms (if (= forms 1) "" "s"))
               entry)))
     entries)))

(defun diogenes-complete-choose-lemma (entries &optional prompt)
  "Ask which of ENTRIES was meant, and return it.

Nothing is asked where the records turn out to be one article: see
`diogenes-complete-merge-lemmata', which is where the question of what counts
as one lemma is actually settled."
  (let ((entries (diogenes-complete-merge-lemmata entries)))
    (if (null (cdr entries))
        (car entries)
      (let ((labels (diogenes-complete--lemma-labels entries)))
        (cdr (assoc (completing-read (or prompt "Which lemma? ")
                                     labels nil t)
                    labels))))))

(provide 'diogenes-complete)
;;; diogenes-complete.el ends here
