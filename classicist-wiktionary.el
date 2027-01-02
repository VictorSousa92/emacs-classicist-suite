;;; classicist-wiktionary.el --- The Arabic of Wiktionary, where Lane has nothing -*- lexical-binding: t; -*-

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

;; WHAT THE GRAMMAR AND LANE DO NOT KNOW.  The grammar is of modern Arabic, and one
;; in a hundred of the words in these texts is strange to it: old spellings, Greek
;; names, participles used as terms.  Two others know half of those.
;;
;; THE WIKTIONARY, made into a file by `wiktionary-index.py', has the whole
;; conjugation of a verb and the plurals of a noun, so that a form leads to its
;; lemma.  THE GLOSSARIUM has the words the translators used, and their roots.
;;
;; THEY LEAD TO LANE FIRST: to the entry of the lemma, or the article of the root
;; (see `classicist-lane--find').  Only where there is none are they shown
;; themselves, in the analysis of the word (see classicist-arabic-parse.el).

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'classicist-groups)
(require 'classicist-glossga)
(require 'classicist-arabic)
(require 'classicist-arabic-search)

(defcustom classicist-wiktionary-directory nil
  "The folder of the Arabic Wiktionary, or nil for one among the data.
That is `classicist/Wiktionary\\='.  `wiktionary-index.py\\=', given this folder,
makes there the file `wiktionary.db\\=', which is what is read."
  :type '(choice (const :tag "In the user's data directory" nil) directory)
  :group 'classicist-arabic)

;;;; The file

(defun classicist-wiktionary--file ()
  "Where the entries are, whether or not they are there."
  (expand-file-name
   "wiktionary.db"
   (or classicist-wiktionary-directory
       (let ((data (getenv "XDG_DATA_HOME")))
         (file-name-concat (if (or (null data) (string-empty-p data))
                               "~/.local/share"
                             data)
                           "classicist" "Wiktionary")))))

(defvar classicist-wiktionary--connection nil
  "The open database, as (FILE MODIFIED . HANDLE).")

(defun classicist-wiktionary--select (query &rest values)
  "The rows QUERY has among the entries, with VALUES; none without the file."
  (let ((file (classicist-wiktionary--file)))
    (when (and (fboundp 'sqlite-available-p) (sqlite-available-p)
               (file-readable-p file))
      (let ((modified (file-attribute-modification-time (file-attributes file))))
        (unless (and (equal file (car classicist-wiktionary--connection))
                     (equal modified (cadr classicist-wiktionary--connection))
                     (sqlitep (cddr classicist-wiktionary--connection)))
          (when (sqlitep (cddr classicist-wiktionary--connection))
            (sqlite-close (cddr classicist-wiktionary--connection)))
          (setq classicist-wiktionary--connection
                (cons file (cons modified (sqlite-open file))))))
      (sqlite-select (cddr classicist-wiktionary--connection) query values))))

;;;; A word and what is written onto it

(defconst classicist-wiktionary--before
  '("" "ال" "و" "ف" "ب" "ل" "ك" "لل" "وال" "فال" "بال" "كال" "ولل" "فلل" "وبال"
    "فبال" "وكال" "وب" "فب" "ول" "فل" "وك" "س" "وس" "فس")
  "What Arabic writes onto the front of a word.")

(defconst classicist-wiktionary--after
  '("" "ا" "ه" "ها" "هم" "هما" "هن" "ك" "نا" "ي" "ات" "ين" "ون" "ان")
  "What Arabic writes onto the end of a word, its commonest endings too.")

(defun classicist-wiktionary--key (word)
  "WORD as `arabic_key\\=' of `wiktionary-index.py\\=' has it.
That is as the texts are searched, a final ta marbuta being a ha too."
  (string-replace "ة" "ه" (classicist-arabic--key word)))

(defun classicist-wiktionary--stems (word)
  "The keys WORD may be under, those with the least taken off first.
Each is (KEY . NOUN), NOUN if what was taken off shows that it is one, and no
verb with its person.  Never below three letters, a root having three."
  (let ((key (classicist-wiktionary--key word)) (out nil))
    (dolist (before classicist-wiktionary--before)
      (when (and (string-prefix-p before key)
                 ;; THE FUTURE is of a verb's present.
                 (or (not (string-suffix-p "س" before))
                     (string-match-p "\\`[يتنا]" (substring key (length before)))))
        (dolist (after classicist-wiktionary--after)
          (let ((size (- (length key) (length before) (length after))))
            (when (and (string-suffix-p after key)
                       (or (>= size 3) (and (equal before "") (equal after ""))))
              (push (cons (+ (length before) (length after))
                          (cons (substring key (length before)
                                           (+ (length before) size))
                                (and (or (string-suffix-p "ال" before)
                                         (string-suffix-p "لل" before)
                                         (member after '("ات" "ين" "ان")))
                                     t)))
                    out))))))
    (seq-uniq (mapcar #'cdr (sort (nreverse out)
                                  (lambda (a b) (< (car a) (car b))))))))

(defun classicist-wiktionary--entries (key &optional noun)
  "The entries that KEY is the word or a form of, as plists, its own first.
If NOUN, not those of which it is a verb with its person."
  (let ((seen nil))
    (cl-labels
        ((read-key (key)
           (dolist (row (classicist-wiktionary--select
                         (concat "SELECT e.id, e.word, e.pos, e.head, e.senses,"
                                 " e.etymology, e.of, e.source, e.root FROM form f"
                                 " JOIN entry e ON e.id = f.entry WHERE f.key = ?"
                                 (if noun (concat " AND f.rank < 2 AND NOT"
                                                  " (f.rank = 0 AND e.pos = 'verb')")
                                   "")
                                 " ORDER BY f.rank, e.id")
                         key))
             (let ((one (cl-mapcan #'list '(:id :word :pos :head :senses :etymology
                                            :of :source :root)
                                   row)))
               (unless (assq (car row) seen)
                 (push (cons (car row) one) seen)
                 ;; ANOTHER SPELLING says nothing by itself.
                 (when (and (plist-get one :of) (not (equal key (plist-get one :of))))
                   (read-key (plist-get one :of))))))))
      (read-key key))
    (mapcar #'cdr (nreverse seen))))

(defun classicist-wiktionary--glossarium (key)
  "The pairs of the Glossarium whose Arabic has the letters KEY."
  (when (classicist-glossga-available-p)
    ;; A FINAL TA MARBUTA is a letter of its own there.
    (let ((keys (if (string-suffix-p "ه" key)
                    (list key (concat (substring key 0 -1) "ة"))
                  (list key))))
      (classicist-glossga--select
       (concat "w.arabic_key IN (" (mapconcat (lambda (_) "?") keys ",") ")")
       keys))))

(defun classicist-wiktionary--find (word)
  "What the two know of WORD, as (ENTRIES . PAIRS), or nil.
ENTRIES are the Wiktionary's and PAIRS the Glossarium's.  What is written onto
the word is taken off only until one of them knows it."
  (seq-some (lambda (stem)
              (let ((entries (classicist-wiktionary--entries (car stem) (cdr stem)))
                    (pairs (classicist-wiktionary--glossarium (car stem))))
                (and (or entries pairs) (cons entries pairs))))
            (classicist-wiktionary--stems word)))

;;;; The way to Lane

(defconst classicist-wiktionary--letters
  '((?ʾ . ?ا) (?b . ?ب) (?t . ?ت) (?ṯ . ?ث) (?ǧ . ?ج) (?ḥ . ?ح) (?ḫ . ?خ) (?d . ?د)
    (?ḏ . ?ذ) (?r . ?ر) (?z . ?ز) (?s . ?س) (?š . ?ش) (?ṣ . ?ص) (?ḍ . ?ض) (?ṭ . ?ط)
    (?ẓ . ?ظ) (?ʿ . ?ع) (?ġ . ?غ) (?f . ?ف) (?q . ?ق) (?k . ?ك) (?l . ?ل) (?m . ?م)
    (?n . ?ن) (?h . ?ه) (?w . ?و) (?y . ?ي))
  "The letters of a root in the Glossarium, and in Arabic.")

(defun classicist-wiktionary--root (root)
  "ROOT, as the Glossarium writes it, in Arabic letters; nil if it is none."
  (let ((letters (mapcar (lambda (c) (alist-get c classicist-wiktionary--letters))
                         (ucs-normalize-NFC-string (or root "")))))
    (and (<= 2 (length letters) 5) (not (memq nil letters))
         (apply #'string letters))))

(defun classicist-wiktionary--of-root-p (root word)
  "Whether WORD can be of ROOT: its letters are there, the weak ones aside."
  (let ((letters (append (replace-regexp-in-string
                          "[اويءأإؤئ]" "" (classicist-arabic--key root))
                         nil))
        (from 0) (key (classicist-arabic--key word)))
    (seq-every-p (lambda (letter)
                   (let ((at (or (string-search (string letter) key from)
                                 ;; A LETTER THAT IS DOUBLED is written once.
                                 (and (> from 0) (eq letter (aref key (1- from)))
                                      (1- from)))))
                     (and at (setq from (1+ at)))))
                 letters)))

(defun classicist-wiktionary--leads (word)
  "Where WORD can be looked for instead, as (LEMMAS . ROOTS), in Arabic letters."
  (pcase-let* ((`(,entries . ,pairs) (classicist-wiktionary--find word))
               (sources (mapcan (lambda (entry)
                                  (when-let* ((source (plist-get entry :source)))
                                    (classicist-wiktionary--entries source)))
                                entries))
               (all (append entries sources)))
    (cons (seq-uniq (mapcar #'classicist-wiktionary--lemma all))
          (seq-filter
           (lambda (root) (classicist-wiktionary--of-root-p root word))
           (seq-uniq
            (delq nil
                  (append
                   (mapcar (lambda (pair)
                             (classicist-wiktionary--root (plist-get pair :root)))
                           pairs)
                   (mapcar (lambda (entry)
                             (when-let* ((root (plist-get entry :root)))
                               (string-replace " " "" root)))
                           all))))))))

;;;; Showing

(defun classicist-wiktionary--lemma (entry)
  "The word ENTRY is about, with its vowels where the entry has them."
  (let ((head (or (plist-get entry :head) "")))
    (if (string-match "\\`\\([^ a-zA-Z]+\\) •" head) (match-string 1 head)
      (plist-get entry :word))))

(defun classicist-wiktionary--in-english (string &optional face)
  "STRING, English, in FACE, with what is Arabic in it as Arabic is shown."
  (let ((string (if face (propertize string 'face face) (copy-sequence string)))
        (from 0))
    (while (string-match "[\u0620-\u065f\u0670-\u06d3]+" string from)
      (let ((end (match-end 0)))
        (add-face-text-property (match-beginning 0) end
                                'classicist-glossga-arabic nil string)
        ;; WHAT FOLLOWS runs on from the left.
        (setq string (concat (substring string 0 end) "\u200e" (substring string end))
              from (1+ end))))
    string))

(defun classicist-wiktionary--insert-entry (entry &optional brief)
  "Write ENTRY of the Wiktionary; its first three senses if BRIEF."
  (let* ((start (point))
         (senses (split-string (plist-get entry :senses) "\n"))
         (etymology (plist-get entry :etymology)))
    (insert (classicist-wiktionary--in-english (plist-get entry :head))
            "   " (propertize (plist-get entry :pos) 'face 'shadow) "\n")
    (dolist (sense (if brief (take 3 senses) senses))
      (insert "    " (replace-regexp-in-string
                      "\t" "  "
                      (classicist-wiktionary--in-english sense 'italic))
              "\n"))
    (when (and brief (length> senses 3))
      (insert (propertize (format "    and %d more\n" (- (length senses) 3))
                          'face 'shadow)))
    (unless (or brief (string-empty-p etymology))
      (insert "    " (classicist-wiktionary--in-english etymology 'shadow) "\n"))
    (put-text-property
     start (point) 'classicist-arabic-parse-lemma
     (list :lemma (classicist-wiktionary--lemma entry)
           :pos (if (equal (plist-get entry :pos) "verb") "verb" "noun")
           :root (or (plist-get entry :root) "") :gloss "" :likely 0))))

(defun classicist-wiktionary--insert-pairs (pairs)
  "Write the Greek that PAIRS of the Glossarium have, the commonest first."
  (let ((groups (seq-sort-by
                 (lambda (group) (- (length group))) #'<
                 (seq-group-by (lambda (pair) (plist-get pair :greek))
                               (seq-filter (lambda (pair) (plist-get pair :greek))
                                           pairs))))
        (arabic (plist-get (car pairs) :arabic)))
    (insert-text-button "Glossarium Graeco-Arabicum"
                        'action (lambda (_) (classicist-glossga-lookup arabic))
                        'follow-link t 'help-echo "The passages")
    (insert "   " (propertize arabic 'face 'classicist-glossga-arabic) "\u200e   "
            (mapconcat (lambda (group)
                         (concat (car group)
                                 (if (length= (cdr group) 1) ""
                                   (format " (%d)" (length (cdr group))))))
                       (take 12 groups) ", ")
            (if (length> groups 12) ", …" "")
            "\n")))

(defun classicist-wiktionary--insert (word &optional brief)
  "Write what the Wiktionary and the Glossarium have for WORD.
With BRIEF, as it stands over an entry of Lane.  Nil where they have nothing."
  (when-let* ((found (classicist-wiktionary--find word)))
    (pcase-let ((`(,entries . ,pairs) found))
      (when pairs (classicist-wiktionary--insert-pairs pairs)
            (unless brief (insert "\n")))
      (when entries
        (insert (propertize "Wiktionary\n" 'face 'shadow))
        (dolist (entry (if brief (take 2 entries) entries))
          (classicist-wiktionary--insert-entry entry brief)
          (unless brief (insert "\n")))))
    t))

(provide 'classicist-wiktionary)
;;; classicist-wiktionary.el ends here
