;;; classicist-arabic-parse.el --- What an Arabic word can be -*- lexical-binding: t; -*-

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

;; AN ARABIC WORD PARSED: every lemma it can be a form of, the likeliest first,
;; and which forms, with what is written onto it taken apart.  The grammar is
;; Camel Morph, of New York University Abu Dhabi, which `graeco-arabic-index.py'
;; puts into the file of Arabic texts.
;;
;; A WORD IS THREE PARTS, what stands before the stem, the stem, and what comes
;; after, and the grammar says which go together.  So any word can be asked
;; about, whether or not it is in the texts.
;;
;; WITHOUT VOWELS most words can be several things, and the ending is as a rule
;; not written at all.  What is printed of the vowels is taken into account.

;;; Code:

(require 'cl-lib)
(require 'pulse)
(require 'seq)
(require 'subr-x)
(require 'classicist-groups)
(require 'classicist-glossga)
(require 'classicist-arabic)
(require 'classicist-arabic-search)
(require 'classicist-lane)

(declare-function evil-set-initial-state "evil-core" (mode state))
(declare-function transient-get-suffix "transient" t t)
(declare-function transient-append-suffix "transient" t t)

(defvar classicist-menu-defined-hook)

(defface classicist-arabic-parse-lemma
  '((t :inherit (classicist-lane-headword)))
  "Face for the lemmas a word can be a form of."
  :group 'classicist-arabic)

;;;; The grammar

(defvar classicist-arabic-parse--fits nil
  "What goes together, as (CONNECTION . TABLE); see `fits' in the index's schema.")

(defun classicist-arabic-parse--fits ()
  "The table of what goes together, read once for each file."
  (unless (classicist-arabic--select
           "SELECT 1 FROM sqlite_master WHERE name = 'fits'")
    (user-error
     "The file of Arabic texts is older than the parser; `python3 graeco-arabic-index.py' makes it again"))
  (let ((connection (cddr classicist-arabic--connection)))
    (unless (eq connection (car classicist-arabic-parse--fits))
      (let ((table (make-hash-table :test #'eql :size 16000)))
        (pcase-dolist (`(,pair ,one ,other)
                       (classicist-arabic--select "SELECT pair, one, other FROM fits"))
          (puthash (classicist-arabic-parse--pair pair one other) t table))
        (when (= 0 (hash-table-count table))
          (user-error "The file of Arabic texts was made without the grammar"))
        (setq classicist-arabic-parse--fits (cons connection table))))
    (cdr classicist-arabic-parse--fits)))

(defun classicist-arabic-parse--pair (pair one other)
  "The categories ONE and OTHER, and which PAIR of parts they are of, as a number."
  (logior (ash pair 40) (ash one 20) other))

(defun classicist-arabic-parse--parts (query keys)
  "The rows of QUERY, which has %s for KEYS, by the key that is first in each."
  (let ((table (make-hash-table :test #'equal)))
    (dolist (row (apply #'classicist-arabic--select
                        (format query (mapconcat (lambda (_) "?") keys ","))
                        keys))
      (push (cdr row) (gethash (car row) table)))
    (maphash (lambda (key rows) (puthash key (nreverse rows) table)) table)
    table))

(defun classicist-arabic-parse--features (said)
  "SAID, `gen:m num:s', as an alist of symbols and strings."
  (mapcar (lambda (one)
            (let ((at (string-search ":" one)))
              (cons (intern (substring one 0 at)) (substring one (1+ at)))))
          (split-string said " " t)))

(defun classicist-arabic-parse--joined (&rest parts)
  "PARTS, each with its signs, as one word is written."
  (let ((word (string-join parts)))
    (pcase-dolist (`(,from . ,to)
                   ;; A LETTER OF THE SUN takes up the article's.
                   '(("#+\\([تثدذرزسشصضطظلن]\\)" . "\\1\u0651")
                     ("[#\u0640]" . "")
                     ("ا\u064e\\([ةت]\\)" . "ا\\1")
                     ("ٱ" . "ا")
                     ("\u0651+" . "\u0651")
                     ("\\([\u064e-\u0651]\\)\u0652" . "\\1")))
      (setq word (replace-regexp-in-string from to word t)))
    word))

(defun classicist-arabic-parse--signs (word)
  "WORD as its letters, each with its signs, as it is compared.
The sign of an indefinite accusative is on the letter before its alif."
  (let ((letters (classicist-arabic--letters-of word)))
    (cl-loop for (one two) on letters
             when (and two (memq ?\u064b (cdr two)) (memq (car two) '(?ا ?ى)))
             do (setcdr two (remq ?\u064b (cdr two)))
             (push ?\u064b (cdr one)))
    letters))

(defun classicist-arabic-parse--agrees-p (printed form)
  "Whether FORM, which has all its signs, can be what is PRINTED.
Both are as `classicist-arabic-parse--signs' has them."
  (or (/= (length printed) (length form))
      (cl-loop
       for ((c . signs) . more) on printed
       for (d . said) in form
       for vowels = (remq ?\u0651 signs)
       for there = (remq ?\u0651 said)
       always
       (and (or (not (memq c '(?أ ?إ ?آ))) (not (memq d '(?ا ?أ ?إ ?آ))) (eq c d))
            (or (not (memq ?\u0651 signs)) (memq ?\u0651 said))
            (or (null vowels) (null there)
                (seq-intersection vowels there)
                ;; AT THE END OF A SENTENCE the vowel is not said.
                (and (null more) (equal vowels '(?\u0652))))))))

(defun classicist-arabic-parse--readings (word)
  "All that WORD, in Arabic letters, can be, each a plist.
In it are :form, with its signs, :lemma, :pos, :root, :gloss, :likely and :said,
an alist of what the grammar says of the form."
  (let* ((fits (classicist-arabic-parse--fits))
         (key (classicist-arabic--key word))
         (marbuta (string-suffix-p "ة" key))
         (key (string-replace "ة" "ه" key))
         (size (length key))
         (out nil))
    (when (< 0 size 30)
      (let* ((starts (cl-loop for i from 0 below size collect (substring key 0 i)))
             (ends (cl-loop for j from 1 to size collect (substring key j)))
             (middles (delete-dups
                       (cl-loop for i from 0 below size nconc
                                (cl-loop for j from (1+ i) to size
                                         collect (substring key i j)))))
             (before (classicist-arabic-parse--parts
                      "SELECT key, category, diac, said FROM affix WHERE side = 0 AND key IN (%s)"
                      starts))
             (after (classicist-arabic-parse--parts
                     "SELECT key, category, diac, said FROM affix WHERE side = 1 AND key IN (%s)"
                     ends))
             (stems (classicist-arabic-parse--parts
                     (concat "SELECT key, category, diac, lemma, pos, root, gloss,"
                             " likely, said FROM stem WHERE key IN (%s)")
                     middles)))
        (cl-flet ((fit (pair one other)
                    (gethash (classicist-arabic-parse--pair pair one other) fits)))
          (dotimes (i size)
            (when-let* ((prefixes (gethash (substring key 0 i) before)))
              (cl-loop
               for j from (1+ i) to size
               for suffixes = (gethash (substring key j) after)
               when suffixes do
               (pcase-dolist (`(,stem ,diac ,lemma ,pos ,root ,gloss ,likely ,said)
                              (gethash (substring key i j) stems))
                 (pcase-dolist (`(,prefix ,first ,prefix-said) prefixes)
                   (when (fit 0 prefix stem)
                     (pcase-dolist (`(,suffix ,last ,suffix-said) suffixes)
                       (when (and (fit 1 stem suffix) (fit 2 prefix suffix))
                         (let ((form (classicist-arabic-parse--joined
                                      first diac last)))
                           ;; TA MARBUTA AND HA are one in the keys.
                           (when (eq marbuta
                                     (and (string-match-p "ة[\u064b-\u0652]*\\'" form)
                                          t))
                             (push (list :form form :lemma lemma :pos pos :root root
                                         :gloss gloss :likely likely
                                         ;; THE ENDING SAYS MORE than the stem, and
                                         ;; what stands first more than both.
                                         :said
                                         (append
                                          (classicist-arabic-parse--features prefix-said)
                                          (classicist-arabic-parse--features suffix-said)
                                          (classicist-arabic-parse--features said)))
                                   out)))))))))))))
      (nreverse out))))

(defun classicist-arabic-parse--said (reading feature)
  "What READING says of FEATURE, or nil."
  (let ((said (plist-get reading :said)))
    (or (alist-get feature said)
        (pcase feature
          ('gen (alist-get 'form_gen said))
          ('num (alist-get 'form_num said))))))

(defun classicist-arabic-parse--likely (readings)
  "READINGS without those that are there only where there is nothing else."
  (dolist (far (list
                ;; A QUESTION in one letter, the energetic, what is spelled in a
                ;; way the grammar calls wrong, a name that nobody counted.
                (lambda (one) (classicist-arabic-parse--said one 'prc3))
                (lambda (one) (classicist-arabic-parse--said one 'correctness))
                (lambda (one) (member (classicist-arabic-parse--said one 'mod)
                                      '("e" "x")))
                (lambda (one) (and (equal (plist-get one :pos) "noun_prop")
                                   (<= (plist-get one :likely) -99)))))
    (setq readings (or (seq-remove far readings) readings)))
  readings)

(defun classicist-arabic-parse--bare (word)
  "WORD without signs, its alifs one and its yas one, but with every hamza."
  (mapconcat (lambda (letter)
               (string (pcase (car letter)
                         ((or ?أ ?إ ?آ ?ٱ) ?ا) (?ى ?ي) (c c))))
             (classicist-arabic--letters-of word)))

(defun classicist-arabic-parse--by-spelling (word readings)
  "READINGS, those less likely that WORD is only where a hamza was left out.
The common word is meant, as in old spelling; a rare one that WORD could be in
that way is not worth showing."
  (let ((bare (classicist-arabic-parse--bare word)))
    (cl-flet ((same (one) (equal bare (classicist-arabic-parse--bare
                                       (plist-get one :form)))))
      (if (not (seq-some #'same readings)) readings
        (mapcar (lambda (one)
                  (if (same one) one
                    (let ((likely (- (plist-get one :likely) 4)))
                      (plist-put (copy-sequence one) :likely
                                 (if (< likely -13) -99 likely)))))
                readings)))))

(defun classicist-arabic-parse--analyse (word)
  "What WORD can be, as (AGREES . READINGS).
AGREES is nil where the signs that are printed allow none of them."
  (let* ((all (classicist-arabic-parse--readings word))
         (printed (classicist-arabic-parse--signs word))
         (agree (if (seq-some (lambda (letter)
                                (or (cdr letter) (memq (car letter) '(?أ ?إ ?آ))))
                              printed)
                    (seq-filter (lambda (one)
                                  (classicist-arabic-parse--agrees-p
                                   printed (classicist-arabic-parse--signs
                                            (plist-get one :form))))
                                all)
                  all)))
    (cons (or (null all) (and agree t))
          (classicist-arabic-parse--likely
           (classicist-arabic-parse--by-spelling word (or agree all))))))

;;;; In words

(defconst classicist-arabic-parse--pos
  '(("noun" . "noun") ("noun_prop" . "name") ("noun_num" . "numeral")
    ("noun_quant" . "noun of quantity") ("adj" . "adjective")
    ("adj_comp" . "elative") ("adj_num" . "ordinal") ("verb" . "verb")
    ("verb_pseudo" . "particle like a verb") ("verb_nom" . "verbal interjection")
    ("adv" . "adverb") ("adv_rel" . "relative adverb")
    ("adv_interrog" . "interrogative adverb") ("prep" . "preposition")
    ("pron" . "pronoun") ("pron_dem" . "demonstrative")
    ("pron_rel" . "relative pronoun") ("pron_interrog" . "interrogative pronoun")
    ("pron_exclam" . "exclamatory pronoun") ("conj" . "conjunction")
    ("conj_sub" . "subordinating conjunction") ("part_neg" . "negative particle")
    ("part_interrog" . "interrogative particle") ("part_voc" . "vocative particle")
    ("part_fut" . "particle of the future") ("part_focus" . "particle of focus")
    ("part_restrict" . "restrictive particle") ("part_verb" . "verbal particle")
    ("part_connect" . "connective particle") ("part_det" . "article")
    ("interj" . "interjection") ("abbrev" . "abbreviation"))
  "The parts of speech of the grammar, and what they are called here.")

(defconst classicist-arabic-parse--before
  '((prc3 (">a_ques" . "a- (question)"))
    (prc2 ("wa" . "wa- and") ("fa" . "fa- and, so"))
    (prc1 ("li_prep" . "li- to, for") ("bi_prep" . "bi- in, by, with")
          ("ka_prep" . "ka- like, as") ("wa_prep" . "wa- by (an oath)")
          ("ta_prep" . "ta- by (an oath)") ("fiy_prep" . "fī in")
          ("sa_fut" . "sa- will") ("la_emph" . "la- indeed")
          ("li_sub" . "li- in order that") ("li_jus" . "li- let")
          ("la_rc" . "la- then (after a condition)") ("bi_part" . "bi-")
          ("hA_dem" . "hā-"))
    (prc0 ("Al_det" . "al- the") ("mA_neg" . "mā not") ("lA_neg" . "lā not")
          ("mA_part" . "mā")))
  "What can be written before a word, in the order it stands, and what it is.")

(defconst classicist-arabic-parse--pronouns
  '(("1s" "my" "me") ("1p" "our" "us")
    ("2ms" "your (m. sg.)" "you (m. sg.)") ("2fs" "your (f. sg.)" "you (f. sg.)")
    ("2d" "your (du.)" "you (du.)") ("2mp" "your (m. pl.)" "you (m. pl.)")
    ("2fp" "your (f. pl.)" "you (f. pl.)")
    ("3ms" "his, its" "him, it") ("3fs" "her, its" "her, it, them")
    ("3d" "their (du.)" "them (du.)") ("3mp" "their (m.)" "them (m.)")
    ("3fp" "their (f.)" "them (f.)"))
  "The pronouns written after a word: of a possessor, and as an object.")

(defun classicist-arabic-parse--name (value names)
  "What VALUE is called in NAMES, an alist, or as the grammar has it."
  (and value (or (cdr (assoc value names)) value)))

(defun classicist-arabic-parse--attached (reading)
  "What is written before the word and after it in READING, as (BEFORE . AFTER)."
  (cons
   (string-join
    (delq nil (mapcar (lambda (row)
                        (classicist-arabic-parse--name
                         (classicist-arabic-parse--said reading (car row))
                         (cdr row)))
                      classicist-arabic-parse--before))
    " + ")
   (string-join
    (delq nil
          (mapcar
           (lambda (feature)
             (when-let* ((value (classicist-arabic-parse--said reading feature)))
               (pcase-let* ((`(,who ,how) (split-string value "_"))
                            (names (cdr (assoc who classicist-arabic-parse--pronouns))))
                 (cond ((null names) (string-replace "A" "ā" who))
                       ((equal how "poss") (car names))
                       (t (cadr names))))))
           '(enc0 enc1)))
    " + ")))

(defun classicist-arabic-parse--gender-number (reading)
  "The gender and the number of READING, as `masc. sg.\\='."
  (string-join
   (delq nil (list (pcase (classicist-arabic-parse--said reading 'gen)
                     ("m" "masc.") ("f" "fem."))
                   (pcase (classicist-arabic-parse--said reading 'num)
                     ("s" "sg.") ("d" "du.") ("p" "pl."))))
   " "))

(defun classicist-arabic-parse--describe (reading)
  "What form READING is, its ending apart, as a string."
  (let ((who (classicist-arabic-parse--gender-number reading)))
    (if (equal (plist-get reading :pos) "verb")
        (string-join
         (list (concat
                (pcase (classicist-arabic-parse--said reading 'asp)
                  ("p" "perfect") ("i" "imperfect") ("c" "imperative"))
                (if (equal "p" (classicist-arabic-parse--said reading 'vox))
                    " passive" ""))
               (string-trim
                (concat (pcase (classicist-arabic-parse--said reading 'per)
                          ("1" "1st ") ("2" "2nd ") ("3" "3rd "))
                        who)))
         ", ")
      (string-join
       (seq-remove
        #'string-empty-p
        (list who
              ;; THE ARTICLE AND A POSSESSOR are seen already.
              (if (or (string-match-p "\\`\\(?:pron\\|adv\\|part\\|prep\\|conj\\)"
                                      (plist-get reading :pos))
                      (classicist-arabic-parse--said reading 'enc0)
                      (equal "Al_det" (classicist-arabic-parse--said reading 'prc0))
                      (not (member (classicist-arabic-parse--said reading 'cas)
                                   '("n" "a" "g"))))
                  ""
                (pcase (classicist-arabic-parse--said reading 'stt)
                  ("i" "indefinite") ("c" "construct") (_ "")))))
       ", "))))

(defun classicist-arabic-parse--ending (reading)
  "The case or the mood of READING, or an empty string."
  (or (if (equal (plist-get reading :pos) "verb")
          (and (equal "i" (classicist-arabic-parse--said reading 'asp))
               (pcase (classicist-arabic-parse--said reading 'mod)
                 ("i" "indic.") ("s" "subj.") ("j" "juss.") ((or "e" "x") "energ.")))
        (pcase (classicist-arabic-parse--said reading 'cas)
          ("n" "nom.") ("a" "acc.") ("g" "gen.")))
      ""))

(defun classicist-arabic-parse--order (reading)
  "A number that READING has its place by among those of its lemma."
  (+ (if (equal "p" (classicist-arabic-parse--said reading 'vox)) 1000 0)
     (pcase (classicist-arabic-parse--said reading 'asp) ("i" 100) ("c" 200) (_ 0))
     (pcase (classicist-arabic-parse--said reading 'per) ("1" 20) ("2" 10) (_ 0))
     (pcase (classicist-arabic-parse--said reading 'stt) ("c" 5) (_ 0))
     ;; `BY', IN AN OATH, after `and'.
     (pcase (classicist-arabic-parse--said reading 'prc1)
       ((or "wa_prep" "ta_prep") 50) (_ 0))
     (pcase (classicist-arabic-parse--ending reading)
       ((or "acc." "subj.") 1) ((or "gen." "juss.") 2) ("energ." 3) (_ 0))))

(defun classicist-arabic-parse--lines (readings)
  "READINGS of one lemma as (BEFORE FORM-NAME AFTER . ENDINGS) each.
Each of ENDINGS is (FORM . NAMES), what is written and the cases or moods."
  (let ((out nil))
    (dolist (one (seq-sort-by #'classicist-arabic-parse--order #'< readings))
      (pcase-let* ((`(,before . ,after) (classicist-arabic-parse--attached one))
                   (key (list before (classicist-arabic-parse--describe one) after))
                   (line (or (seq-find (lambda (line) (equal key (take 3 line))) out)
                             (car (push (append key nil) out))))
                   (form (plist-get one :form))
                   (ending (classicist-arabic-parse--ending one))
                   (there (assoc form (nthcdr 3 line))))
        (if there (unless (member ending (cdr there))
                    (setcdr there (append (cdr there) (list ending))))
          (nconc line (list (list form ending))))))
    (setq out (nreverse out))
    (mapcar
     (lambda (line)
       (append
        (take 3 line)
        (mapcar (lambda (ending)
                  (if (seq-set-equal-p '("nom." "acc." "gen.")
                                       (remove "" (cdr ending)))
                      (list (car ending) "all cases")
                    ending))
                ;; AS IT IS SAID AT A STOP, without its ending, where that is known.
                (or (seq-remove (lambda (ending) (equal '("") (cdr ending)))
                                (nthcdr 3 line))
                    (nthcdr 3 line)))))
     ;; DEFINITE WITHOUT AN ARTICLE is spelled as the construct is.
     (seq-remove (lambda (line)
                   (seq-find (lambda (other)
                               (equal (list (car line)
                                            (concat (cadr line) ", construct")
                                            (nth 2 line))
                                      (take 3 other)))
                             out))
                 out))))

(defun classicist-arabic-parse--lemmas (readings)
  "READINGS by their lemmas, the likeliest first, as (LEMMA . READINGS).
LEMMA is a plist as `classicist-arabic--lemmas\\=' has it, without its number."
  (let ((groups (seq-group-by
                 (lambda (one) (list (classicist-arabic--lemma-name one)
                                     (plist-get one :pos) (plist-get one :root)))
                 readings)))
    (seq-sort-by
     (lambda (group)
       (let ((lemma (car group)))
         ;; A NAME AFTER ALL THAT IS NONE, and among the rest the commoner.
         (+ (if (equal (plist-get lemma :pos) "noun_prop") 1000 0)
            (- (plist-get lemma :likely)))))
     #'<
     (mapcar
      (pcase-lambda (`((,name ,pos ,root) . ,those))
        (cons (list :lemma name :pos pos :root root
                    :gloss (string-join
                            (seq-uniq (mapcan (lambda (one)
                                                (split-string (plist-get one :gloss)
                                                              ", " t))
                                              those))
                            ", ")
                    :likely (apply #'max (mapcar (lambda (one) (plist-get one :likely))
                                                 those)))
              those))
      groups))))

;;;; Showing

(defvar-local classicist-arabic-parse--word nil "The word this buffer is about.")
(defvar-local classicist-arabic-parse--all nil "Whether the rare lemmas are shown.")
(defvar-local classicist-arabic-parse--others nil
  "Whether the Wiktionary and the Glossarium are shown whatever the others have.")

(defvar-keymap classicist-arabic-parse-mode-map
  :doc "Keys in the analysis of an Arabic word."
  :parent special-mode-map
  "RET" #'classicist-arabic-parse-lane
  "<mouse-2>" #'classicist-arabic-parse-lane
  "L" #'classicist-arabic-parse-lane
  "n" #'classicist-arabic-parse-next
  "p" #'classicist-arabic-parse-previous
  "a" #'classicist-arabic-parse-all
  "s" #'classicist-arabic-parse
  "S" #'classicist-arabic-parse-search-texts
  "x" #'classicist-arabic-parse-glossarium
  "w" #'classicist-arabic-parse-wiktionary
  "?" #'describe-mode)

(define-derived-mode classicist-arabic-parse-mode special-mode "Arabic-Parse"
  "What an Arabic word can be: its lemmas, the likeliest first, and the forms.

\\{classicist-arabic-parse-mode-map}"
  (setq-local bidi-paragraph-direction 'left-to-right)
  (setq-local line-spacing 0.15)
  (setq truncate-lines nil
        word-wrap t)
  (setq header-line-format
        " Parse   RET Lane   x Glossarium   S in the texts   w Wiktionary   a rare   s another word"))

(defun classicist-arabic-parse--arabic (string &optional face)
  "STRING in Arabic letters, in FACE too, as it stands in a line of English."
  (concat (propertize string 'face (if face (list face 'classicist-glossga-arabic)
                                     'classicist-glossga-arabic))
          "\u200e"))

(defun classicist-arabic-parse--insert (group)
  "Write GROUP, a lemma and its readings."
  (pcase-let ((`(,lemma . ,readings) group)
              (start (point)))
    (insert (classicist-arabic-parse--arabic
             (let ((name (plist-get lemma :lemma)))
               ;; A VERB is named by its third person, `kataba'.
               (if (and (equal (plist-get lemma :pos) "verb")
                        (string-match-p "[^اىي\u064b-\u0650]\\'" name))
                   (concat name "\u064e")
                 name))
             'classicist-arabic-parse-lemma)
            "   " (classicist-arabic-parse--name (plist-get lemma :pos)
                                                classicist-arabic-parse--pos)
            (if (string-empty-p (plist-get lemma :root)) ""
              (concat ", root " (classicist-arabic-parse--arabic
                                 (string-replace " " "-" (plist-get lemma :root)))))
            (propertize (concat "   " (plist-get lemma :gloss)) 'face 'italic)
            "\n")
    (pcase-dolist (`(,before ,what ,after . ,endings)
                   (classicist-arabic-parse--lines readings))
      (insert "    "
              (string-join
               (seq-remove
                #'string-empty-p
                (list
                 (if (string-empty-p before) ""
                   (propertize (concat before " +") 'face 'shadow))
                 what
                 (if (string-empty-p after) ""
                   (propertize (concat "+ " after) 'face 'shadow))))
               " ")
              "   "
              (mapconcat
               (pcase-lambda (`(,form . ,names))
                 (let ((names (remove "" names)))
                   (concat (if names (concat (string-join names " or ") " ") "")
                           (classicist-arabic-parse--arabic form))))
               endings ",  ")
              "\n"))
    (insert "\n")
    (put-text-property start (point) 'classicist-arabic-parse-lemma lemma)))

(defun classicist-arabic-parse--heading (word place)
  "The analysis of WORD as it stands over the entry PLACE of Lane, or nil.
The lemma that has the entry is there with its forms, and the others, which are
links to theirs, without."
  (when-let* ((groups
               ;; A FILE OF TEXTS without the grammar is no reason to show nothing.
               (ignore-errors
                 (classicist-arabic-parse--common
                  (classicist-arabic-parse--lemmas
                   (cdr (classicist-arabic-parse--analyse word)))))))
    (let* ((places (mapcar (lambda (group)
                             (cons group (car (classicist-lane--of-lemma (car group)))))
                           groups))
           (this (or (car (seq-find (lambda (pair) (equal place (cdr pair))) places))
                     (car groups))))
      (with-temp-buffer
        (insert (propertize "Analysis of " 'face 'shadow)
                (classicist-arabic-parse--arabic word) "\n")
        (classicist-arabic-parse--insert this)
        (delete-char -1)
        (pcase-dolist (`(,group . ,there) places)
          (unless (eq group this)
            (let ((lemma (car group)))
              (insert (propertize "or " 'face 'shadow))
              (let ((from (point)))
                (insert (classicist-arabic-parse--arabic (plist-get lemma :lemma)))
                (when there (classicist-lane--link from (1- (point)) there)))
              (insert "   " (classicist-arabic-parse--name
                             (plist-get lemma :pos) classicist-arabic-parse--pos)
                      (propertize (concat "   " (plist-get lemma :gloss))
                                  'face 'italic)
                      "\n"))))
        (insert "\n")
        (buffer-string)))))

(defun classicist-arabic-parse--over (word place)
  "What stands over the entry PLACE of Lane for WORD, or nil.
Its analysis, or what the others know where the grammar does not know it."
  (or (classicist-arabic-parse--heading word place)
      (with-temp-buffer
        (insert (propertize "Not in the grammar: " 'face 'shadow)
                (classicist-arabic-parse--arabic word) "\n")
        (when (classicist-wiktionary--insert word t)
          (insert "\n")
          (buffer-string)))))

(defun classicist-arabic-parse--common (groups)
  "GROUPS, lemmas with their readings, without the rare ones and the names.
All of them where there are no others."
  (let* ((common (seq-filter (lambda (group) (> (plist-get (car group) :likely) -99))
                             groups))
         (common (or (seq-remove (lambda (group)
                                   (equal "noun_prop" (plist-get (car group) :pos)))
                                 common)
                     common)))
    (or common groups)))

(defun classicist-arabic-parse--draw ()
  "Write the analysis of this buffer's word."
  (pcase-let* ((inhibit-read-only t)
               (`(,agrees . ,readings)
                (classicist-arabic-parse--analyse classicist-arabic-parse--word))
               (groups (classicist-arabic-parse--lemmas readings))
               (shown (if classicist-arabic-parse--all groups
                        (classicist-arabic-parse--common groups)))
               (left (- (length groups) (length shown))))
    (erase-buffer)
    (insert (classicist-arabic-parse--arabic classicist-arabic-parse--word
                                             'classicist-arabic-parse-lemma)
            (format "   %d lemma%s" (length groups) (if (length= groups 1) "" "s"))
            (if agrees "" "   (none agrees with the signs as they are printed)")
            "\n\n")
    (let ((first (point)))
      (mapc #'classicist-arabic-parse--insert shown)
      (cond ((null groups)
             (insert "The grammar does not know this word.  It can be a Greek name, or a misprint.\n\n"))
            ((> left 0)
             (insert (propertize (format "%d more, rare words and names (a)\n" left)
                                 'face 'shadow)
                     "\n")))
      ;; WHAT THE OTHERS HAVE, where there is no going on to Lane.
      (when (or classicist-arabic-parse--others (null groups)
                (null (ignore-errors
                        (classicist-lane--find classicist-arabic-parse--word))))
        (classicist-wiktionary--insert classicist-arabic-parse--word))
      (goto-char first))
    readings))

;;;###autoload
(defun classicist-arabic-parse (typed)
  "Show what TYPED, an Arabic word, can be: its lemmas and its forms.
Arabic letters, with or without vowel signs, or Latin ones as
`classicist-arabic-input\\=' has them."
  (interactive (list (classicist-arabic--read "Parse the Arabic word")))
  (let ((word (car (classicist-arabic--words (classicist-arabic-to-script typed))))
        (buffer (get-buffer-create "*Arabic parse*"))
        (place nil))
    (unless (and word (not (string-empty-p (classicist-arabic--key word))))
      (user-error "No Arabic word in `%s'" typed))
    (classicist-arabic-parse--fits)
    (with-current-buffer buffer
      (unless (derived-mode-p 'classicist-arabic-parse-mode)
        (classicist-arabic-parse-mode))
      (setq classicist-arabic-parse--word word
            classicist-arabic-parse--all nil
            classicist-arabic-parse--others nil)
      (classicist-arabic-parse--draw)
      (setq place (point)))
    (classicist-glossga--display buffer)
    ;; A WINDOW THAT HAD IT BEFORE goes back to where it was, and that is gone.
    (with-current-buffer buffer (goto-char place))
    (when-let* ((window (get-buffer-window buffer)))
      (set-window-start window (with-current-buffer buffer (point-min)))
      (set-window-point window place))
    buffer))

;;;###autoload
(defun classicist-arabic-parse-here ()
  "Show what the Arabic word at point can be."
  (interactive)
  (classicist-arabic-parse (or (classicist-lane--word-at-point)
                               (user-error "No Arabic word at point"))))

(defun classicist-arabic-parse--lemma-here ()
  "The lemma point is at, a plist."
  (or (get-text-property (point) 'classicist-arabic-parse-lemma)
      (user-error "No lemma here")))

(defun classicist-arabic-parse-lane (&optional event)
  "Show the lemma at point, or the one that EVENT is a click on, in Lane."
  (interactive (list (and (mouse-event-p last-input-event) last-input-event))
               classicist-arabic-parse-mode)
  (when event (mouse-set-point event))
  (let ((lemma (classicist-arabic-parse--lemma-here)))
    (classicist-lane--show (or (classicist-lane--of-lemma lemma)
                               (user-error "Nothing in Lane for %s"
                                           (plist-get lemma :lemma)))
                           classicist-arabic-parse--word)))

(defun classicist-arabic-parse-glossarium ()
  "Look the lemma at point up in the Glossarium Graeco-Arabicum."
  (interactive nil classicist-arabic-parse-mode)
  (classicist-glossga-lookup
   (classicist-glossga--arabic-key
    (plist-get (classicist-arabic-parse--lemma-here) :lemma))))

(defun classicist-arabic-parse-search-texts ()
  "Search the Arabic texts for all forms of the lemma at point."
  (interactive nil classicist-arabic-parse-mode)
  (let ((classicist-arabic-search-forms 'lemma))
    (classicist-arabic-search
     (plist-get (classicist-arabic-parse--lemma-here) :lemma))))

(defun classicist-arabic-parse-all ()
  "Show the lemmas that are rare too, or hide them again."
  (interactive nil classicist-arabic-parse-mode)
  (setq classicist-arabic-parse--all (not classicist-arabic-parse--all))
  (classicist-arabic-parse--draw))

(defun classicist-arabic-parse-wiktionary ()
  "Show what the Wiktionary and the Glossarium have too, or hide it again."
  (interactive nil classicist-arabic-parse-mode)
  (setq classicist-arabic-parse--others (not classicist-arabic-parse--others))
  (when (and classicist-arabic-parse--others
             (not (classicist-wiktionary--find classicist-arabic-parse--word)))
    (setq classicist-arabic-parse--others nil)
    (user-error "Nothing there for %s" classicist-arabic-parse--word))
  (classicist-arabic-parse--draw))

(defun classicist-arabic-parse-next (&optional back)
  "Go to the next lemma; with BACK, to the one before."
  (interactive nil classicist-arabic-parse-mode)
  (let ((here (point)))
    (if back
        (let ((start (if (or (bobp)
                             (not (eq (get-text-property
                                       (1- (point)) 'classicist-arabic-parse-lemma)
                                      (get-text-property
                                       (point) 'classicist-arabic-parse-lemma))))
                         (point)
                       (previous-single-property-change
                        (point) 'classicist-arabic-parse-lemma nil (point-min)))))
          (goto-char (previous-single-property-change
                      start 'classicist-arabic-parse-lemma nil (point-min))))
      (goto-char (next-single-property-change
                  (point) 'classicist-arabic-parse-lemma nil (point-max))))
    (unless (get-text-property (point) 'classicist-arabic-parse-lemma)
      (goto-char here)
      (user-error "No more lemmas"))))

(defun classicist-arabic-parse-previous ()
  "Go to the lemma before."
  (interactive nil classicist-arabic-parse-mode)
  (classicist-arabic-parse-next t))

;;;; Where it is reached from

(dolist (map (list classicist-arabic-text-mode-map classicist-arabic-search-mode-map
                   classicist-glossga-mode-map classicist-lane-mode-map))
  (keymap-set map "m" #'classicist-arabic-parse-here))

(defun classicist-arabic-parse--add-to-diogenes-menu ()
  "Put the parser in Diogenes\\=' menu, after those of Greek and Latin."
  (when (and (classicist-feature-p 'arabic)
             (get 'diogenes 'transient--prefix)
             (fboundp 'transient-append-suffix)
             (not (ignore-errors (transient-get-suffix 'diogenes "pa"))))
    (ignore-errors
      (transient-append-suffix 'diogenes "pl"
        '("pa" "Parse an Arabic word" classicist-arabic-parse)))))

(add-hook 'classicist-menu-defined-hook
          #'classicist-arabic-parse--add-to-diogenes-menu)
(classicist-arabic-parse--add-to-diogenes-menu)

(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-arabic-parse-mode 'emacs))

(provide 'classicist-arabic-parse)
;;; classicist-arabic-parse.el ends here
