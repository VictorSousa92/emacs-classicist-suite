;;; classicist-arabic-search.el --- Searching the Arabic translations -*- lexical-binding: t; -*-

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

;; A WORD, OR SEVERAL THAT FOLLOW EACH OTHER, in the Arabic texts that
;; classicist-arabic.el reads, each place opened with its Greek beside it.
;;
;; HOW IT IS TYPED.  In Arabic letters, with or without the signs for the vowels;
;; or in Latin ones, as for ArabTeX, arabluatex and arabxetex, or in Romanov's
;; betacode, which `classicist-arabic-input\=' chooses between.  The prompt shows
;; the Arabic as it is typed.
;;
;; WHAT IS PASSED OVER.  Nine words in ten are printed without any sign, and
;; editors differ on the hamza and on the two dots of a final ya.  None of these
;; counts unless the exact spelling is asked for.  What Arabic writes onto a
;; word, `and\=', `with\=', the article, `his\=', is allowed for too.
;;
;; THE GRAMMAR.  Every word of the texts was looked up once, by
;; graeco-arabic-index.py, in Camel Morph, which says what lemmas it can be a form
;; of.  A search by lemma or by root asks only for that, and finds broken plurals
;; and the forms of a verb.  Printed bare, a word can be of several lemmas, and is
;; found under each.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'ucs-normalize)
(require 'classicist-groups)
(require 'classicist-glossga)
(require 'classicist-arabic)

(declare-function classicist-display-buffer "classicist-windows" t t)
(declare-function evil-set-initial-state "evil-core" (mode state))
(declare-function transient-get-suffix "transient" t t)
(declare-function transient-append-suffix "transient" t t)
(defvar classicist-menu-defined-hook)

(defcustom classicist-arabic-input 'arabtex
  "How Arabic is typed in Latin letters.
The two are alike but for the long vowels and a few letters: `kitAb\=' and
`madInaT\=' as for ArabTeX, arabluatex and arabxetex are `kit_ab\=' and
`mad_ina=t\=' in betacode.  Arabic letters are taken with either."
  :type '(choice (const :tag "As for ArabTeX, arabluatex, arabxetex" arabtex)
                 (const :tag "Romanov's Arabic betacode" betacode))
  :group 'classicist-arabic)

(defcustom classicist-arabic-search-forms 'attached
  "Which words a search finds.
`attached\=' is the word as it is and with what Arabic writes onto it: `and\=',
`so\=', `with\=', `as\=' or `for\=', the article, and a pronoun after it.  `word\='
is the word alone, and `part\=' any word that has it within.  `lemma\=' is every
form of the word it is, and `root\=' every word of the same root."
  :type '(choice (const :tag "With particles and pronouns" attached)
                 (const :tag "The word alone" word)
                 (const :tag "Any word that contains it" part)
                 (const :tag "All forms of its lemma" lemma)
                 (const :tag "All words of its root" root))
  :group 'classicist-arabic)

(defcustom classicist-arabic-search-shown 20
  "How many places of a text are shown before the rest is asked for."
  :type 'natnum
  :group 'classicist-arabic)

(defcustom classicist-arabic-search-context 70
  "How many letters are shown on either side of what was found."
  :type 'natnum
  :group 'classicist-arabic)

(defface classicist-arabic-search-found
  '((t :inherit match))
  "Face for what was found."
  :group 'classicist-arabic)

;;;; Arabic in Latin letters

(defconst classicist-arabic--latin
  '(("_t" . ?ث) ("_d" . ?ذ) ("_h" . ?خ) ("^g" . ?ج) ("^s" . ?ش) ("^c" . ?چ)
    ("^z" . ?ژ) (".h" . ?ح) (".s" . ?ص) (".d" . ?ض) (".t" . ?ط) (".z" . ?ظ)
    (".g" . ?غ) ("`" . ?ع) ("b" . ?ب) ("t" . ?ت) ("j" . ?ج) ("d" . ?د)
    ("r" . ?ر) ("z" . ?ز) ("s" . ?س) ("f" . ?ف) ("q" . ?ق) ("k" . ?ك)
    ("l" . ?ل) ("m" . ?م) ("n" . ?ن) ("h" . ?ه) ("w" . ?و) ("y" . ?ي)
    ("W" . ?و) ("p" . ?پ) ("v" . ?ڤ) ("g" . ?گ) ("T" . ?ة) ("Y" . ?ى)
    ("_A" . ?ى)
    ("a" . a) ("i" . i) ("u" . u) ("_i" . i) ("_u" . u) ("A" . A) ("I" . I)
    ("U" . U) ("E" . I) ("O" . U) ("_a" . dagger) ("N" . N) ("'" . hamza)
    ("-" . -) ("|" . nil) ("\"" . nil))
  "What ArabTeX writes the letters as, and as symbols what depends on others.")

(defconst classicist-arabic--betacode
  '(("\\*k" . "q") ("\\*n" . "N") ("\\*a" . "A") ("\\*w" . "W") ("~a" . "\0")
    ("_a" . "A") ("_i" . "I") ("_u" . "U") ("\0" . "_a") ("[?+]" . ""))
  "What is otherwise in betacode, as ArabTeX has it, in this order.")

(defconst classicist-arabic--either
  '(("\\*\\([hsdtzg]\\)" . ".\\1") ("[=:]t" . "T") ("/a" . "Y"))
  "What is otherwise in betacode and can be nothing else in ArabTeX.")

(defun classicist-arabic--units (word)
  "WORD, in ArabTeX, as the list of its letters and vowels."
  (let ((at 0) (out nil) (case-fold-search nil))
    (while (< at (length word))
      (let ((pair (or (and (< (1+ at) (length word))
                           (assoc (substring word at (+ at 2))
                                  classicist-arabic--latin))
                      (assoc (substring word at (1+ at))
                             classicist-arabic--latin)
                      (user-error "No Arabic for `%s'"
                                  (substring word at (1+ at))))))
        (when (cdr pair) (push (cdr pair) out))
        (setq at (+ at (length (car pair))))))
    (nreverse out)))

(defun classicist-arabic--hamza (before after-it final)
  "What a hamza is written as between BEFORE and AFTER-IT, units or nil.
FINAL is non-nil where no letter follows.  BEFORE is `start\=' at a beginning."
  (cond
   ((eq before 'start) (if (memq after-it '(i I)) ?إ ?أ))
   (final (pcase before ('a ?أ) ('i ?ئ) ('u ?ؤ)
                 (_ (if (and (eq before ?ي) (eq final 'an)) ?ئ ?ء))))
   ((or (memq before '(i I ?ي)) (memq after-it '(i I))) ?ئ)
   ((eq before 'U) ?ء)
   ((or (eq before 'u) (memq after-it '(u U))) ?ؤ)
   ((eq before 'A) ?ء)
   (t ?أ)))

(defun classicist-arabic--word-to-script (word)
  "WORD, in ArabTeX, in Arabic letters with the signs it says."
  (let ((units (classicist-arabic--units word))
        (out nil) (before 'start))
    (cl-flet ((letter-p (unit) (and (integerp unit) (not (eq unit ?ة)))))
      (while units
        (let* ((unit (pop units))
               (rest units))
          (cond
           ;; THE ARTICLE, `al-\=', or with its l become the letter it is before;
           ;; after a particle it has no vowel of its own, and after `li-\=' no
           ;; alif.
           ((and (eq before 'start)
                 (let ((units (if (memq unit '(a hamza)) rest (cons unit rest))))
                   (and (letter-p (car units)) (eq (cadr units) '-)
                        (or (eq (car units) ?ل) (eq (car units) (caddr units)))
                        (or (memq unit '(a hamza)) out)
                        (setq rest (cddr units)))))
            (unless (and (eq (car out) ?ِ) (eq (cadr out) ?ل)) (push ?ا out))
            (push ?ل out)
            (setq units rest))
           ((eq unit '-) (setq before 'start))
           ((eq unit 'hamza)
            (let* ((next (car units))
                   (tail (seq-drop-while (lambda (u) (memq u '(a i u N ?ى)))
                                         units))
                   (final (and (or (null tail) (eq (car tail) '-))
                               (if (and (eq next 'a) (eq (cadr units) 'N))
                                   'an t)))
                   (seat (classicist-arabic--hamza before next final)))
              (if (and (eq next 'A) (eq seat ?أ))
                  (progn (push ?آ out) (pop units) (setq before 'A))
                (push seat out)
                (setq before 'hamza))))
           ((memq unit '(a i u))
            (when (and (eq before 'start)
                       (not (memq (car units) '(nil N -))))
              (push ?ا out))
            (if (not (eq (car units) 'N))
                (push (pcase unit ('a ?َ) ('i ?ِ) (_ ?ُ)) out)
              (pop units)
              (push (pcase unit ('a ?ً) ('i ?ٍ) (_ ?ٌ)) out)
              ;; AN ALIF BEARS `an\=', but for after ta marbuta and after a
              ;; hamza that has one before it.
              (when (and (eq unit 'a) (not (memq (car units) '(A ?ى)))
                         (not (eq (cadr out) ?ة))
                         (not (and (eq (cadr out) ?ء) (eq (caddr out) ?ا)))
                         (not (eq (cadr out) ?أ)))
                (push ?ا out)))
            (setq before unit))
           ((eq unit 'dagger) (push ?ٰ out) (setq before 'A))
           ((memq unit '(A I U))
            (when (and (eq before 'start) (not (eq unit 'A)) (null out))
              (push ?ا out))
            (push (pcase unit ('A ?ا) ('I ?ي) (_ ?و)) out)
            (setq before unit))
           ((eq unit 'N) (push ?ٌ out))
           (t
            (push unit out)
            (when (and (letter-p unit) (eq unit (car units)))
              (pop units)
              (push ?ّ out))
            (setq before unit))))))
    (ucs-normalize-NFC-string (apply #'string (nreverse out)))))

(defun classicist-arabic-to-script (string &optional scheme)
  "STRING in Arabic letters, whichever way it was typed.
SCHEME is `arabtex\=' or `betacode\=', by default what `classicist-arabic-input\='
says.  What is in Arabic letters already stays as it is."
  (let ((case-fold-search nil))
    (mapconcat
     (lambda (word)
       (if (classicist-glossga--arabic-p word)
           word
         (pcase-dolist (`(,from . ,to)
                        (append classicist-arabic--either
                                (and (eq (or scheme classicist-arabic-input)
                                         'betacode)
                                     classicist-arabic--betacode)))
           (setq word (replace-regexp-in-string from to word t)))
         (classicist-arabic--word-to-script word)))
     (split-string string) " ")))

;;;; What a word is, and what is the same

(defconst classicist-arabic--word-regexp
  (let ((letter "[\u0620-\u065f\u066e-\u06d3\u200c-\u200f\u206a-\u206f\ufb50-\ufdff\ufe70-\ufefc]+"))
    (concat letter "\\(?:[][<>()*\u3008\u3009]+" letter "\\)*"))
  "A word of an Arabic text, as `ARABIC_WORD\=' of graeco-arabic-index.py.")

(defconst classicist-arabic--sign "[\u064b-\u065f\u0670]*"
  "What may be written over and under a letter.")

(defun classicist-arabic--spelled (word)
  "WORD as it is spelled, without what is no letter and no sign."
  (replace-regexp-in-string
   "[][<>()*\u3008\u3009\u200c-\u200f\u206a-\u206f\u0640]" ""
   (ucs-normalize-NFKC-string word)))

(defun classicist-arabic--key (word)
  "WORD folded, as `arabic_key\=' of graeco-arabic-index.py has it."
  (classicist-glossga--arabic-key
   (subst-char-in-string
    ?ی ?ي (subst-char-in-string
           ?ک ?ك (subst-char-in-string
                  ?ڪ ?ك (subst-char-in-string
                         ?ھ ?ه (classicist-arabic--spelled word)))))))

(defun classicist-arabic--pattern (word forms exact)
  "A regexp for WORD as FORMS has it; see `classicist-arabic-search-forms\='.
With EXACT it is for words as they are spelled, and else for folded ones."
  (let* ((word (if exact (classicist-arabic--spelled word)
                 (classicist-arabic--key word)))
         (signs (if exact classicist-arabic--sign ""))
         (lit (lambda (string)
                ;; A SIGN THAT WAS TYPED has to be there, and others may be.
                (mapconcat (lambda (c)
                             (if (and exact
                                      (/= 0 (get-char-code-property
                                             c 'canonical-combining-class)))
                                 (concat (string c) signs)
                               (concat (regexp-quote (string c)) signs)))
                           string ""))))
    (pcase forms
      ('word (funcall lit word))
      ('part (concat "[^ ]*" (funcall lit word) "[^ ]*"))
      (_
       (let* ((article (and (string-match "\\`ال" word) (>= (length word) 4)))
              (core (if article (substring word 2) word))
              (al (funcall lit "ال"))
              (one (lambda (letters)
                     (concat "\\(?:[" letters "]" signs "\\)")))
              (pronoun (concat "\\(?:"
                               (mapconcat lit '("هما" "كما" "ها" "هم" "هن" "كم"
                                                "كن" "نا" "ني" "ه" "ك" "ي" "ا")
                                          "\\|")
                               "\\)?"))
              (last (and (> (length core) 1) (aref core (1- (length core)))))
              (stem (and last (funcall lit (substring core 0 -1)))))
         (concat
          (funcall one "وف") "?"
          ;; `FOR THE\=' drops the alif, and a third l where the word has one.
          "\\(?:"
          (if article
              (concat (funcall one "بك") "?" al "\\|" (funcall lit "لل")
                      (and (eq (aref core 0) ?ل)
                           (concat "\\|" (funcall lit "ل"))))
            (concat (funcall one "بكلس") "?\\|" (funcall one "بك") "?" al
                    "\\|" (funcall lit "لل")))
          "\\)"
          ;; WHAT CHANGES BEFORE A PRONOUN: ta marbuta is then a ta, and the alif
          ;; written as a ya an alif.
          (cond ((< (length core) 2) (funcall lit core))
                ((eq last ?ة)
                 (concat stem "\\(?:" (funcall lit "ة") "\\|" (funcall lit "ت")
                         pronoun "\\)"))
                ((memq last '(?ي ?ى))
                 (concat stem "\\(?:" (funcall lit (string last)) "\\|"
                         (funcall lit "ا") "\\)" pronoun))
                (t (concat (funcall lit core) pronoun)))))))))

;;;; Which words have it

(defun classicist-arabic--probe-of (words forms)
  "The letters that are in every place where WORDS, folded, are.
FORMS as for `classicist-arabic--pattern\='."
  (let* ((word (car (seq-sort-by #'length #'> words)))
         (word (if (and (eq forms 'attached) (> (length word) 2))
                   (replace-regexp-in-string
                    "[ةي]\\'" "" (if (>= (length word) 4)
                                      (string-remove-prefix "ال" word) word))
                 word)))
    word))

;;;; Lemmas

(defconst classicist-arabic--vowels '(?\u064e ?\u064f ?\u0650)
  "The signs of the short vowels.")

(defun classicist-arabic--letters-of (word)
  "WORD as a list of its letters, each followed by the signs it has."
  (let ((out nil))
    (seq-doseq (c (classicist-arabic--spelled word))
      (if (and out (/= 0 (get-char-code-property c 'canonical-combining-class)))
          (setcdr (car out) (cons c (cdar out)))
        (push (list c) out)))
    (nreverse out)))

(defun classicist-arabic--may-be-p (typed lemma &optional full)
  "Whether TYPED, with the signs it has, can be LEMMA, folded alike.
The sign on the last letter is an ending and does not count.  FULL says that
TYPED has all its vowels, so that a letter without one has none."
  (let ((typed (classicist-arabic--letters-of typed))
        (lemma (classicist-arabic--letters-of lemma)))
    (or (/= (length typed) (length lemma))
        (cl-loop
         for ((_ . signs) . more) on typed
         for (_ . said) in lemma
         for vowel = (seq-intersection signs classicist-arabic--vowels)
         for there = (seq-intersection said classicist-arabic--vowels)
         always
         (let ((double (memq ?\u0651 signs)) (doubled (memq ?\u0651 said))
               (none (memq ?\u0652 signs)))
           (if (null more)
               (or (not double) doubled)
             (and (or (not double) doubled)
                  ;; WHO WRITES THE VOWEL writes the doubling sign too.
                  (or (not (or vowel none full)) double (not doubled))
                  (if vowel
                      (if there (seq-intersection vowel there)
                        (not (memq ?\u0652 said)))
                    (or (not (or full none)) (null there)
                        ;; BEFORE A LONG VOWEL the short one goes unsaid.
                        (memq (caar more) '(?ا ?و ?ي ?ى ?ة)))))))))))

(defun classicist-arabic--lemma-name (lemma)
  "The LEMMA, a plist, as a dictionary has it."
  (replace-regexp-in-string "-.*" "" (plist-get lemma :lemma)))

(defun classicist-arabic--lemmas (word &optional full)
  "The lemmas that WORD, in Arabic letters, can be, the likeliest first.
Those it is the dictionary form of come before those it is a form of.  FULL as
for `classicist-arabic--may-be-p\='."
  (let* ((key (classicist-arabic--key word))
         (all (mapcar
               (lambda (row)
                 (cl-mapcan #'list '(:id :lemma :pos :root :gloss :likely :same)
                            row))
               (classicist-arabic--select
                (concat "SELECT id, lemma, pos, root, gloss, likely, key = ?1"
                        " FROM lemma WHERE key = ?1 OR id IN"
                        " (SELECT f.lemma FROM word w JOIN form f ON f.word = w.id"
                        " WHERE w.key = ?1) ORDER BY key = ?1 DESC, likely DESC,"
                        " (SELECT count(*) FROM form f WHERE f.lemma = lemma.id)"
                        " DESC, id")
                key)))
         (may (seq-filter
               (lambda (lemma)
                 (or (= 0 (plist-get lemma :same))
                     (classicist-arabic--may-be-p
                      word (classicist-arabic--lemma-name lemma) full)))
               all)))
    (or may all)))

(defun classicist-arabic--root-of (words)
  "The root that WORDS are the letters of, or nil."
  (when (and (length> words 2)
             (seq-every-p (lambda (word)
                            (= 1 (length (classicist-arabic--spelled word))))
                          words))
    (let ((typed (mapcar #'classicist-arabic--key words)))
      (seq-find (lambda (root)
                  (equal typed (mapcar #'classicist-arabic--key
                                       (split-string root))))
                (mapcar #'car (classicist-arabic--select
                               "SELECT DISTINCT root FROM lemma"))))))

;;;; Searching

(defun classicist-arabic--check-tables ()
  "Complain where the file of texts is older than the search."
  (unless (classicist-arabic--select
           "SELECT 1 FROM sqlite_master WHERE name = 'place'")
    (user-error
     "The file of Arabic texts is older than the search; `python3 graeco-arabic-index.py' makes it again")))

(defun classicist-arabic--word-ids (word forms exact)
  "The numbers of the words in the texts that are WORD.
FORMS and EXACT as for `classicist-arabic--pattern\='."
  (let* ((whole (lambda (exact)
                  (concat "\\`\\(?:" (classicist-arabic--pattern word forms exact)
                          "\\)\\'")))
         (pattern (funcall whole nil))
         (spelled (and exact (funcall whole t)))
         (case-fold-search nil))
    (cl-loop for (id printed key)
             in (classicist-arabic--select
                 "SELECT id, spelled, key FROM word WHERE instr(key, ?) > 0"
                 (classicist-arabic--probe-of
                  (list (classicist-arabic--key word)) forms))
             when (and (string-match-p pattern key)
                       (or (not exact) (string-match-p spelled printed)))
             collect id)))

(defun classicist-arabic--search (words forms exact &optional texts lemmas)
  "Where WORDS, in Arabic letters, follow each other, in TEXTS or in all.
An alist of (TEXT (BLOCK . NUMBER)...), the numbers of blocks and of the words
in them.  FORMS and EXACT as for `classicist-arabic--pattern\='.  LEMMAS has for
each of the WORDS nil, or what it is found by: (lemma . ID) or (root . ROOT)."
  (classicist-arabic--check-tables)
  (let* ((values nil) (out nil)
         ;; A PLACE IS ONE NUMBER, that of where the first word would be, so that
         ;; the places of several words are compared as such, by SQLite itself: a
         ;; small word alone has a million.
         (queries
          (cl-loop
           for word in words
           for nth from 0
           for (by . what) = (nth nth lemmas)
           when by do (push what values)
           collect
           (concat
            (format "SELECT (p.text << 40) | (p.block << 20) | (p.n - %d) AS at" nth)
            " FROM place p WHERE p.word IN ("
            (pcase by
              ('lemma "SELECT word FROM form WHERE lemma = ?")
              ('root (concat "SELECT f.word FROM form f JOIN lemma l"
                             " ON l.id = f.lemma WHERE l.root = ?"))
              (_ (mapconcat #'number-to-string
                            (classicist-arabic--word-ids word forms exact) ",")))
            (format ") AND p.n >= %d" nth)
            (and texts (format " AND p.text IN (%s)"
                               (mapconcat #'number-to-string texts ","))))))
         (found (mapcar #'car
                        (apply #'classicist-arabic--select
                               (concat (string-join queries " INTERSECT ")
                                       " ORDER BY at")
                               (nreverse values)))))
    (dolist (place found)
      (let ((text (ash place -40))
            (hit (cons (logand (ash place -20) #xfffff) (logand place #xfffff))))
        (if (eql text (caar out))
            (push hit (cdar out))
          (push (list text hit) out))))
    (nreverse (mapcar (lambda (group) (cons (car group) (nreverse (cdr group))))
                      out))))

(defun classicist-arabic--words (string)
  "The Arabic words in STRING."
  ;; IN A BUFFER, where going on from a place in a long text costs nothing; in
  ;; a string Emacs counts its way there from the beginning.
  (with-temp-buffer
    (insert string)
    (goto-char (point-min))
    (let ((out nil))
      (while (re-search-forward classicist-arabic--word-regexp nil t)
        (push (match-string 0) out))
      (nreverse out))))

(defun classicist-arabic--places-of (text hits length)
  "HITS of TEXT, each LENGTH words, as (BLOCK START END WORDS LABEL).
START and END are in WORDS, the block\='s own, and LABEL is the division."
  (let* (;; A TEXT WITHOUT DIVISIONS is cited by its pages, and one without
         ;; those by the leaves of its manuscript.
         (kind (seq-find (lambda (kind)
                           (classicist-arabic--select
                            "SELECT 1 FROM mark WHERE text = ? AND kind = ? LIMIT 1"
                            text kind))
                         '("division" "page" "folio")))
         (marks (vconcat
                 (classicist-arabic--select
                  (concat "SELECT block, at, label FROM mark WHERE text = ?"
                          " AND kind = ? ORDER BY block, at")
                  text kind)))
         (next 0) (label nil) (out nil)
         (block nil) (words nil) (number 0))
    (with-temp-buffer
      (pcase-dolist (`(,in . ,which) hits)
        (unless (eql in block)
          (setq block in number 0
                words (caar (classicist-arabic--select
                             "SELECT words FROM block WHERE text = ? AND n = ?"
                             text in)))
          (erase-buffer)
          (insert words)
          (goto-char (point-min)))
        (re-search-forward classicist-arabic--word-regexp nil t
                           (- (1+ which) number))
        (setq number (1+ which))
        (let ((start (1- (match-beginning 0)))
              (end (1- (if (= length 1) (point)
                         (save-excursion
                           (re-search-forward classicist-arabic--word-regexp
                                              nil t (1- length))
                           (point))))))
          (while (and (< next (length marks))
                      (let ((mark (aref marks next)))
                        (or (< (car mark) in)
                            (and (= (car mark) in) (<= (cadr mark) start)))))
            (setq label (nth 2 (aref marks next)) next (1+ next)))
          (push (list in start end words label) out))))
    (nreverse out)))

;;;; What was found

(defvar-local classicist-arabic-search--asked nil
  "What this buffer shows, as a plist: what was typed, the words, and how.")

(defvar-local classicist-arabic-search--found nil
  "What was found, as (TEXT . HITS), TEXT a plist, in the order shown.")

(defvar-local classicist-arabic-search--whole nil
  "The numbers of the texts all of whose places are shown.")

(defvar classicist-arabic-search-history nil "What was searched for before.")

(defvar-keymap classicist-arabic-search-mode-map
  :doc "Keys in the places found in the Arabic texts."
  :parent special-mode-map
  "RET" #'classicist-arabic-search-visit
  "<mouse-2>" #'classicist-arabic-search-visit
  "n" #'classicist-arabic-search-next
  "p" #'classicist-arabic-search-previous
  "N" #'classicist-arabic-search-next-text
  "P" #'classicist-arabic-search-previous-text
  "TAB" #'classicist-arabic-search-more
  "s" #'classicist-arabic-search
  "e" #'classicist-arabic-search-toggle-exact
  "f" #'classicist-arabic-search-cycle-forms
  "l" #'classicist-arabic-search-by-lemma
  "r" #'classicist-arabic-search-by-root
  "a" #'classicist-arabic-search-narrow
  "x" #'classicist-arabic-search-glossarium
  "?" #'describe-mode)

(define-derived-mode classicist-arabic-search-mode special-mode "Arabic-Found"
  "The places where something was found in the Arabic texts.

\\{classicist-arabic-search-mode-map}"
  (setq truncate-lines nil
        word-wrap t)
  ;; EACH LINE RUNS ITS OWN WAY: the titles from the left, the Arabic from the
  ;; right.
  (setq-local bidi-paragraph-start-re "^"
              bidi-paragraph-separate-re "^")
  (setq-local line-spacing 0.2)
  (setq-local revert-buffer-function
              (lambda (&rest _) (classicist-arabic-search--run)))
  (setq header-line-format '(:eval (classicist-arabic-search--header))))

(defun classicist-arabic-search--forms-name (forms)
  "What FORMS is called."
  (pcase forms
    ('word "the word alone")
    ('part "within any word")
    ('lemma "all forms")
    ('root "the whole root")
    (_ "with particles and pronouns")))

(defconst classicist-arabic-search--parts
  '((translations . "the translations and their commentaries")
    (openiti . "the works from OpenITI"))
  "What can be searched alone besides one author, and what each is called.")

(defun classicist-arabic-search--header ()
  "The header line: what was asked, how, and how much there is."
  (let ((asked classicist-arabic-search--asked))
    (string-replace
     "%" "%%"
     (format " %s \u200e  %d in %d text%s%s   %s, %s"
             (classicist-arabic-search--what)
             (apply #'+ (mapcar (lambda (g) (length (cdr g)))
                                classicist-arabic-search--found))
             (length classicist-arabic-search--found)
             (if (= 1 (length classicist-arabic-search--found)) "" "s")
             (if-let* ((author (plist-get asked :author)))
                 (format " of %s" (if (consp author) (downcase (cdr author))
                                    (alist-get author classicist-arabic-search--parts
                                               author nil #'equal)))
               "")
             (classicist-arabic-search--forms-name (plist-get asked :forms))
             (cond ((not (classicist-arabic-search--grammar-p))
                    (if (plist-get asked :exact) "exact spelling" "any spelling"))
                   ((seq-some #'null (plist-get asked :lemmas))
                    "what is in no dictionary by its letters")
                   ((eq 'root (plist-get asked :forms)) "`l' lemma")
                   (t "`l' other lemmas, `r' root"))))))

(defun classicist-arabic-search--grammar-p ()
  "Whether this buffer has what was found by lemma or by root."
  (memq (plist-get classicist-arabic-search--asked :forms) '(lemma root)))

(defun classicist-arabic-search--by (lemma)
  "What the places of LEMMA, a plist or a root, are found by."
  (cond ((null lemma) nil)
        ((stringp lemma) (cons 'root lemma))
        ((and (eq 'root (plist-get classicist-arabic-search--asked :forms))
              (not (string-empty-p (plist-get lemma :root))))
         (cons 'root (plist-get lemma :root)))
        (t (cons 'lemma (plist-get lemma :id)))))

(defun classicist-arabic-search--what ()
  "What is searched for, as the header has it."
  (let* ((asked classicist-arabic-search--asked)
         (lemmas (and (classicist-arabic-search--grammar-p)
                      (plist-get asked :lemmas)))
         (only (and (length= lemmas 1) (car lemmas))))
    (concat
     (propertize
      (mapconcat
       (lambda (pair)
         (pcase (classicist-arabic-search--by (cdr pair))
           (`(root . ,root) (string-replace " " "-" root))
           (`(lemma . ,_) (classicist-arabic--lemma-name (cdr pair)))
           (_ (car pair))))
       (if (stringp only) (list (cons nil only))
         (seq-mapn #'cons (plist-get asked :words)
                   (or lemmas (make-list (length (plist-get asked :words)) nil))))
       " ")
      'face 'bold)
     (if (and only (eq 'lemma (car (classicist-arabic-search--by only))))
         (format " \u200e(%s)" (truncate-string-to-width
                               (plist-get only :gloss) 30 nil nil "…"))
       ""))))

(defun classicist-arabic-search--find-lemmas ()
  "Have what is asked say which lemma each of its words is, if it has to."
  (let ((asked classicist-arabic-search--asked))
    (when (and (classicist-arabic-search--grammar-p)
               (not (plist-get asked :lemmas)))
      (classicist-arabic--check-tables)
      (unless (classicist-arabic--select "SELECT 1 FROM form LIMIT 1")
        (user-error "The file of Arabic texts was made without the grammar"))
      (setq classicist-arabic-search--asked
            (plist-put
             asked :lemmas
             (if-let* ((root (and (eq 'root (plist-get asked :forms))
                                  (classicist-arabic--root-of
                                   (plist-get asked :words)))))
                 (list root)
               (mapcar (lambda (word)
                         (car (classicist-arabic--lemmas
                               word (plist-get asked :latin))))
                       (or (plist-get asked :voweled)
                           (plist-get asked :words)))))))))

(defun classicist-arabic-search--sought ()
  "The words that are searched for; a root is one, whatever its letters."
  (let ((words (plist-get classicist-arabic-search--asked :words)))
    (if (and (classicist-arabic-search--grammar-p)
             (stringp (car (plist-get classicist-arabic-search--asked :lemmas))))
        (take 1 words)
      words)))

(defun classicist-arabic-search--run ()
  "Search again for what this buffer has, and show it."
  (classicist-arabic-search--find-lemmas)
  (let* ((asked classicist-arabic-search--asked)
         (author (plist-get asked :author))
         (texts (classicist-arabic--texts "language = 'ar'"))
         (texts (seq-filter (lambda (text)
                              (classicist-arabic-search--of-p author text))
                            texts))
         (grammar (classicist-arabic-search--grammar-p))
         (found (classicist-arabic--search
                 (classicist-arabic-search--sought)
                 (if grammar 'attached (plist-get asked :forms))
                 (and (not grammar) (plist-get asked :exact))
                 (and author (mapcar (lambda (text) (plist-get text :id)) texts))
                 (and grammar (mapcar #'classicist-arabic-search--by
                                      (plist-get asked :lemmas))))))
    (setq classicist-arabic-search--found
          (seq-sort-by
           (lambda (group)
             (classicist-arabic--author-key (plist-get (car group) :author)))
           #'string<
           (delq nil (mapcar (lambda (text)
                               (when-let* ((hits (alist-get (plist-get text :id)
                                                            found)))
                                 (cons text hits)))
                             texts))))
    (setq classicist-arabic-search--whole nil)
    (classicist-arabic-search--draw)
    (goto-char (point-min))
    (classicist-arabic-search-next)))

(defun classicist-arabic-search--each ()
  "How many places of each text are shown at first.
That is `classicist-arabic-search-shown\\=', and fewer where many texts have some:
a common word is in five hundred, and nobody reads ten thousand places."
  (let ((texts (max 1 (length classicist-arabic-search--found))))
    (min classicist-arabic-search-shown
         (max 3 (/ (* 100 classicist-arabic-search-shown) texts)))))

(defun classicist-arabic-search--draw ()
  "Write what was found into this buffer."
  (let ((inhibit-read-only t)
        (length (length (classicist-arabic-search--sought)))
        (each (classicist-arabic-search--each)))
    (erase-buffer)
    (pcase-dolist (`(,text . ,hits) classicist-arabic-search--found)
      (let* ((id (plist-get text :id))
             (all (or (memq id classicist-arabic-search--whole)
                      ;; ONE MORE is shown sooner than said to be there.
                      (<= (length hits) (1+ each))))
             (shown (if all hits (take each hits))))
        (insert (propertize
                 (concat (propertize (or (plist-get text :author) "") 'face 'bold)
                         ", " (plist-get text :title)
                         (propertize (format "   %s   %d\n"
                                             (classicist-arabic--describe text)
                                             (length hits))
                                     'face 'shadow))
                 'classicist-arabic-head id))
        (dolist (place (classicist-arabic--places-of id shown length))
          (classicist-arabic-search--insert text place))
        (unless all
          (insert (propertize (format "   %d more (TAB)\n"
                                      (- (length hits) (length shown)))
                              'face 'shadow 'mouse-face 'highlight
                              'classicist-arabic-more id)))
        (insert "\n")))
    (unless classicist-arabic-search--found
      (insert "Nothing found."
              (if (memq (plist-get classicist-arabic-search--asked :forms)
                        '(part lemma root))
                  ""
                "  `f' looks within words too.")
              "\n"))))

(defun classicist-arabic-search--insert (text place)
  "Write PLACE of TEXT, as `classicist-arabic--places-of\=' has it, as a line."
  (pcase-let* ((`(,block ,start ,end ,words ,label) place)
               (from (max 0 (- start classicist-arabic-search-context)))
               (to (min (length words) (+ end classicist-arabic-search-context)))
               ;; NO WORD CUT at either end.
               (from (if (= from 0) 0
                       (min start (1+ (or (string-search " " words from) start)))))
               (to (if (= to (length words)) to
                     (max end (or (cl-position ?\s words :end to :from-end t)
                                  end))))
               (beginning (point)))
    (insert "\u200f"
            (propertize (format "[%s]" (or label "-")) 'face
                        'classicist-arabic-division)
            " " (if (> from 0) "… " "")
            (substring words from start)
            (propertize (substring words start end)
                        'face 'classicist-arabic-search-found)
            (substring words end to)
            (if (< to (length words)) " …" "")
            "\n")
    (add-face-text-property beginning (point) 'classicist-glossga-arabic t)
    (add-text-properties beginning (1- (point))
                         (list 'classicist-arabic-hit (list text block start end)
                               'mouse-face 'highlight))))

;;;; Asking

(defun classicist-arabic--read (prompt)
  "Arabic asked for with PROMPT, as it was typed.
What it is in Arabic letters is shown beside it while it is typed."
  (let* ((word (thing-at-point 'word t))
         (default (and word (classicist-glossga--arabic-p word)
                       (classicist-arabic--spelled word)))
         (typed
          (minibuffer-with-setup-hook
              (lambda ()
                (let ((shown (make-overlay (point-max) (point-max) nil t t)))
                  (add-hook
                   'post-command-hook
                   (lambda ()
                     (let ((typed (minibuffer-contents-no-properties)))
                       (move-overlay shown (point-max) (point-max))
                       (overlay-put
                        shown 'after-string
                        (if (or (string-blank-p typed)
                                (classicist-glossga--arabic-p typed))
                            ""
                          (let ((string
                                 (concat "   \u200e"
                                         (condition-case problem
                                             (classicist-arabic-to-script typed)
                                           (user-error (cadr problem))))))
                            ;; THE CURSOR STAYS where the typing is.
                            (put-text-property 0 1 'cursor t string)
                            (add-face-text-property 1 (length string)
                                                    'classicist-glossga-arabic
                                                    t string)
                            string)))))
                   nil t)))
            (read-string (format-prompt prompt default) nil
                         'classicist-arabic-search-history default))))
    (if (string-blank-p typed) (user-error "Nothing to look for") typed)))

;;;###autoload
(defun classicist-arabic-search (typed &optional author)
  "Search the Arabic texts for TYPED, a word or several in a row.
Arabic letters, with or without vowel signs, or Latin ones as
`classicist-arabic-input\=' has them.  With a prefix argument, ask for an AUTHOR
whose texts alone are searched, or for one part of them."
  (interactive
   (list (classicist-arabic--read "Search the Arabic for")
         (and current-prefix-arg (classicist-arabic-search--ask-author))))
  (let* ((script (classicist-arabic-to-script typed))
         (latin (not (classicist-glossga--arabic-p typed)))
         (words (classicist-arabic--words script))
         (voweled words)
         ;; FROM LATIN LETTERS the vowels are for the hamza\='s sake, and no text
         ;; could be expected to have them.
         (words (if latin
                    (mapcar (lambda (word)
                              (replace-regexp-in-string "[\u064e-\u0650\u0652\u0670]"
                                                        "" word))
                            words)
                  words))
         (before (and (derived-mode-p 'classicist-arabic-search-mode)
                      classicist-arabic-search--asked)))
    (unless (and words (seq-every-p
                        (lambda (word)
                          (not (string-empty-p (classicist-arabic--key word))))
                        words))
      (user-error "No Arabic word in `%s'" typed))
    (with-current-buffer (get-buffer-create "*Arabic search*")
      (unless (derived-mode-p 'classicist-arabic-search-mode)
        (classicist-arabic-search-mode))
      (setq classicist-arabic-search--asked
            (list :typed typed :words words :author author
                  :voweled voweled :latin latin :lemmas nil
                  :forms (or (plist-get before :forms)
                             classicist-arabic-search-forms)
                  :exact (plist-get before :exact)))
      (classicist-arabic-search--run)
      (cond ((eq (current-buffer) (window-buffer)))
            ((fboundp 'classicist-display-buffer)
             (classicist-display-buffer (current-buffer) :kind 'browser))
            (t (pop-to-buffer (current-buffer))))
      (when-let* ((window (get-buffer-window)))
        (set-window-point window (point))))))

(defun classicist-arabic-search--of-p (author text)
  "Whether TEXT is of AUTHOR.
That is a name, one of `classicist-arabic-search--parts\\=', or (subject . NAME)."
  (pcase author
    ('nil t)
    ('translations (not (classicist-arabic--openiti-p text)))
    ('openiti (classicist-arabic--openiti-p text))
    (`(subject . ,subject) (equal subject (plist-get text :subject)))
    (_ (equal author (plist-get text :author)))))

(defun classicist-arabic-search--ask-author ()
  "An author of the Arabic texts, or a part of them, asked for."
  (let ((texts (classicist-arabic--texts "language = 'ar'")))
    (classicist-arabic--choose
     "Author: "
     (append
      (and (seq-some #'classicist-arabic--openiti-p texts)
           (mapcar (lambda (part) (cons (concat (upcase (substring (cdr part) 0 1))
                                           (substring (cdr part) 1)) (car part)))
                   classicist-arabic-search--parts))
      (let ((subjects (classicist-arabic--subjects-of texts)))
        (and (cdr subjects)
             (mapcar (lambda (one)
                       (cons (concat (car one) " (OpenITI)")
                             (cons 'subject (car one))))
                     subjects)))
      (mapcar (lambda (author) (cons author author))
              (seq-sort-by #'classicist-arabic--author-key #'string<
                           (seq-uniq (mapcar (lambda (text)
                                               (plist-get text :author))
                                             texts))))))))

(defun classicist-arabic-search--set (key value)
  "Have KEY of what is asked be VALUE, and search again."
  (setq classicist-arabic-search--asked
        (plist-put classicist-arabic-search--asked key value))
  (classicist-arabic-search--run))

(defun classicist-arabic-search-toggle-exact ()
  "Count the spelling, or pass over signs, hamzas and dots again.
Exact, the letters are as they were typed, and a sign that was typed has to be
there."
  (interactive nil classicist-arabic-search-mode)
  (when (classicist-arabic-search--grammar-p)
    (user-error "A lemma is found in any spelling; `f' goes back to the word"))
  (classicist-arabic-search--set
   :exact (not (plist-get classicist-arabic-search--asked :exact))))

(defun classicist-arabic-search-cycle-forms ()
  "Find the word with what is written onto it, the word alone, or any part."
  (interactive nil classicist-arabic-search-mode)
  (classicist-arabic-search--set
   :forms (pcase (plist-get classicist-arabic-search--asked :forms)
            ('attached 'word) ('word 'part) (_ 'attached))))

(defun classicist-arabic-search--ask-lemma ()
  "Another lemma for one of the words searched for, asked for."
  (let* ((asked classicist-arabic-search--asked)
         (words (or (plist-get asked :voweled) (plist-get asked :words)))
         (several
          (seq-filter
           (lambda (entry) (length> (cdr entry) 1))
           (seq-map-indexed
            (lambda (word nth)
              (cons nth (classicist-arabic--lemmas word (plist-get asked :latin))))
            words)))
         (which
          (cond ((null several) (user-error "It can be no other lemma"))
                ((length= several 1) (car several))
                (t (classicist-arabic--choose
                    "Which word: "
                    (mapcar (lambda (entry)
                              (cons (nth (car entry) (plist-get asked :words))
                                    entry))
                            several)))))
         (lemma (classicist-arabic--choose
                 "Lemma: "
                 (mapcar
                  (lambda (lemma)
                    (cons (format "%s \u200e %s, %s%s  [%d]"
                                  (classicist-arabic--lemma-name lemma)
                                  (string-replace "_" " " (plist-get lemma :pos))
                                  (truncate-string-to-width
                                   (plist-get lemma :gloss) 50 nil nil "…")
                                  (if (string-empty-p (plist-get lemma :root)) ""
                                    (concat ", " (string-replace
                                                  " " "-" (plist-get lemma :root))
                                            "\u200e"))
                                  ;; IN HOW MANY PLACES it may be.
                                  (caar (classicist-arabic--select
                                         "SELECT count(*) FROM form f JOIN place p ON p.word = f.word WHERE f.lemma = ?"
                                         (plist-get lemma :id))))
                          lemma))
                  (cdr which)))))
    (seq-map-indexed (lambda (old nth) (if (= nth (car which)) lemma old))
                     (plist-get asked :lemmas))))

(defun classicist-arabic-search-by-lemma ()
  "Find all forms of the word; where that is shown, choose another lemma.
The lemma is the likeliest of those that what was typed can be."
  (interactive nil classicist-arabic-search-mode)
  (let ((asked classicist-arabic-search--asked))
    (if (stringp (car (plist-get asked :lemmas)))
        (user-error "Only a root was typed"))
    (when (eq 'lemma (plist-get asked :forms))
      (setq asked (plist-put asked :lemmas (classicist-arabic-search--ask-lemma))))
    (classicist-arabic-search--set :forms 'lemma)))

(defun classicist-arabic-search-by-root ()
  "Find all words of the same root, or of the root whose letters were typed."
  (interactive nil classicist-arabic-search-mode)
  (when (classicist-arabic--root-of
         (plist-get classicist-arabic-search--asked :words))
    (setq classicist-arabic-search--asked
          (plist-put classicist-arabic-search--asked :lemmas nil)))
  (classicist-arabic-search--set :forms 'root))

(defun classicist-arabic-search-narrow ()
  "Search one author alone, the translations, OpenITI or a subject, or all again."
  (interactive nil classicist-arabic-search-mode)
  (classicist-arabic-search--set
   :author (and (not (plist-get classicist-arabic-search--asked :author))
                (classicist-arabic-search--ask-author))))

(defun classicist-arabic-search-glossarium ()
  "Show which Greek the Glossarium has for what was searched for."
  (interactive nil classicist-arabic-search-mode)
  (classicist-glossga-lookup
   (classicist-arabic--key
    (car (plist-get classicist-arabic-search--asked :words)))))

;;;; Going about in what was found

(defun classicist-arabic-search--move (n property)
  "Go to the line N on that has PROPERTY, N being 1 or -1."
  (let ((here (point)))
    (forward-line n)
    (while (and (not (if (> n 0) (eobp) (bobp)))
                (not (get-text-property (point) property)))
      (forward-line n))
    (unless (get-text-property (point) property)
      (goto-char here))))

(defun classicist-arabic-search-next ()
  "Go to the next place."
  (interactive nil classicist-arabic-search-mode)
  (classicist-arabic-search--move 1 'classicist-arabic-hit))

(defun classicist-arabic-search-previous ()
  "Go to the place before."
  (interactive nil classicist-arabic-search-mode)
  (classicist-arabic-search--move -1 'classicist-arabic-hit))

(defun classicist-arabic-search-next-text ()
  "Go to the next text."
  (interactive nil classicist-arabic-search-mode)
  (classicist-arabic-search--move 1 'classicist-arabic-head))

(defun classicist-arabic-search-previous-text ()
  "Go to the text before."
  (interactive nil classicist-arabic-search-mode)
  (classicist-arabic-search--move -1 'classicist-arabic-head))

(defun classicist-arabic-search-more ()
  "Show all the places of the text at point, or the first ones again."
  (interactive nil classicist-arabic-search-mode)
  (let* ((id (or (get-text-property (pos-bol) 'classicist-arabic-more)
                 (get-text-property (pos-bol) 'classicist-arabic-head)
                 (plist-get (car (get-text-property (pos-bol)
                                                    'classicist-arabic-hit))
                            :id)
                 (user-error "No text here")))
         (line (line-number-at-pos)))
    (setq classicist-arabic-search--whole
          (if (memq id classicist-arabic-search--whole)
              (delq id classicist-arabic-search--whole)
            (cons id classicist-arabic-search--whole)))
    (classicist-arabic-search--draw)
    (goto-char (point-min))
    (if (memq id classicist-arabic-search--whole)
        (forward-line (1- line))
      (text-property-search-forward 'classicist-arabic-head id t)
      (forward-line -1))))

(defvar classicist-arabic-search--mark nil
  "The overlay on the place that was opened last.")

(defun classicist-arabic-search-visit (&optional event)
  "Open the place at point, or at EVENT, with its Greek beside it."
  (interactive (list last-nonmenu-event) classicist-arabic-search-mode)
  (when (mouse-event-p event) (mouse-set-point event))
  (if (get-text-property (pos-bol) 'classicist-arabic-more)
      (classicist-arabic-search-more)
    (pcase-let ((`(,text ,block ,start ,end)
                 (or (get-text-property (pos-bol) 'classicist-arabic-hit)
                     (user-error "No place here"))))
      (classicist-arabic--open-at text block start end))))

(defun classicist-arabic--block-position (block at)
  "Where the letter AT of BLOCK is in this text, its labels not counted."
  (let ((here (point-min)) (found nil))
    (while (and here (not found))
      (pcase (get-text-property here 'classicist-arabic-at)
        (`(,(pred (eql block)) . ,from)
         (let ((end (next-single-property-change here 'classicist-arabic-at
                                                 nil (point-max))))
           (when (< (- at from) (- end here))
             (setq found (+ here (- at from)))))))
      (setq here (and (not found)
                      (next-single-property-change here 'classicist-arabic-at))))
    (or found (point-min))))

(defun classicist-arabic--open-at (text block start end)
  "Open TEXT, its Greek beside it, where BLOCK has the letters START to END."
  (let* ((buffer (classicist-arabic--buffer text))
         (window (get-buffer-window buffer))
         (marked (and (overlayp classicist-arabic-search--mark)
                      (overlay-buffer classicist-arabic-search--mark)))
         (before (and marked (classicist-arabic--group marked))))
    (if window
        (select-window window)
      (classicist-arabic-open text)
      (setq window (get-buffer-window buffer))
      (when window (select-window window)))
    (with-current-buffer buffer
      (let ((from (classicist-arabic--block-position block start))
            (to (1+ (classicist-arabic--block-position block (1- end)))))
        (goto-char from)
        (when (overlayp classicist-arabic-search--mark)
          (delete-overlay classicist-arabic-search--mark))
        (setq classicist-arabic-search--mark (make-overlay from to))
        (overlay-put classicist-arabic-search--mark 'face
                     'classicist-arabic-search-found)
        (when window
          (set-window-point window from)
          (recenter)
          (classicist-arabic--follow))))
    ;; THE PLACE OPENED BEFORE is closed where this one took its windows.
    (dolist (old before)
      (when (and (buffer-live-p old)
                 (buffer-local-value 'classicist-arabic--text old)
                 (not (memq old (classicist-arabic--group buffer)))
                 (not (get-buffer-window old t)))
        (kill-buffer old)))))

;;;; Where it is reached from

(keymap-set classicist-arabic-text-mode-map "s" #'classicist-arabic-search)

(defun classicist-arabic-search--add-to-diogenes-menu ()
  "Put the search in Diogenes\=' menu, after the corpora to search."
  (when (and (classicist-feature-p 'arabic)
             (get 'diogenes 'transient--prefix)
             (fboundp 'transient-append-suffix)
             (not (ignore-errors (transient-get-suffix 'diogenes "sA"))))
    (ignore-errors
      (transient-append-suffix 'diogenes "sm"
        '("sA" "Search the Arabic texts"
          classicist-arabic-search)))))

(add-hook 'classicist-menu-defined-hook
          #'classicist-arabic-search--add-to-diogenes-menu)
(classicist-arabic-search--add-to-diogenes-menu)

(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-arabic-search-mode 'emacs))

(provide 'classicist-arabic-search)
;;; classicist-arabic-search.el ends here
