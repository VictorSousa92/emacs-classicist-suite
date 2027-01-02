;;; classicist-arabic-tab.el --- The Arabic texts in the search tab -*- lexical-binding: t; -*-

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

;; THE ARABIC CORPORA IN THE SEARCH TAB, the translations from the Greek and the
;; works from OpenITI, each with a chip of its own beside the TLG's.
;;
;; THE TAB IS THE SAME, and so is all that reads the results: the forms panel, the
;; authors, the concordance, citing and export.  What is here is what differs: how
;; a term is matched, where it is looked for, and how a passage is written.
;;
;; WITHIN SO MANY WORDS, and not within a sentence, which these texts do not mark.
;;
;; IN STEPS.  Finding takes a moment even for the commonest word, which is in the
;; texts a hundred thousand times; writing the passages takes longer.  They are
;; written a little at a time, so that Emacs can be used and the search stopped.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'classicist-groups)
(require 'classicist-glossga)
(require 'classicist-arabic)
(require 'classicist-arabic-search)
(require 'classicist-lane)
(require 'classicist-search-tab)

(declare-function evil-set-initial-state "evil-core" (mode state))
(defvar classicist-browser-mouse-keys)
(defvar diogenes--search-language)
(defvar diogenes--search-corpus)

(defcustom classicist-arabic-tab-margin 15
  "How many words of a passage are shown on either side of what was found."
  :type 'natnum
  :group 'classicist-arabic)

;;;; The form

(defconst classicist-arabic-tab--forms
  '(("with particles and pronouns" . attached) ("the word alone" . word)
    ("in any word" . part))
  "Which words a typed one finds; see `classicist-arabic-search-forms\\='.")

(defun classicist-arabic-tab--form-of (row)
  "Which words ROW finds."
  (or (plist-get row :arabic)
      (if (rassq classicist-arabic-search-forms classicist-arabic-tab--forms)
          classicist-arabic-search-forms 'attached)))

(defun classicist-arabic-tab--draw-options (row index)
  "Draw the choices of ROW, the INDEX-th, after its field."
  (pcase (plist-get row :kind)
    ('word
     (classicist-search-tab--button
      (concat (car (rassq (classicist-arabic-tab--form-of row)
                          classicist-arabic-tab--forms))
              " ▾")
      (classicist-search-tab--redraw-after
       (lambda (event)
         (when-let* ((chosen (widget-choose "Which words" classicist-arabic-tab--forms
                                            event)))
           (classicist-search-tab--set-row index :arabic chosen))))
      "Whether what Arabic writes onto a word may be there")
     (widget-insert " ")
     (classicist-search-tab--button
      (if (plist-get row :exact) "as spelled ▾" "any spelling ▾")
      (classicist-search-tab--redraw-after
       (lambda (_)
         (classicist-search-tab--set-row index :exact (not (plist-get row :exact)))))
      "Whether hamzas, the dots of a final ya and the vowels typed count"))
    ('lemma
     (classicist-search-tab--button
      "…" (classicist-search-tab--redraw-after
           (lambda (_)
             (classicist-search-tab--set-row
              index :value (classicist-arabic-tab--read-lemma
                            (plist-get (nth index (classicist-search-tab--get :rows))
                                       :value)))))
      "Choose the lemma among those the word can be of"))))

(defun classicist-arabic-tab--typed (value)
  "VALUE, as it was typed, in Arabic letters, or nil where it is not finished."
  (condition-case nil
      (let ((script (classicist-arabic-to-script value)))
        (and (not (string-empty-p (classicist-arabic--key script))) script))
    (error nil)))

(defun classicist-arabic-tab--candidates (input)
  "The lemmata that begin with INPUT, as (GLOSS . LEMMA), the likeliest first.
Those come first that INPUT can be a form of."
  (when-let* ((typed (classicist-arabic-tab--typed input)))
    (let* ((key (classicist-arabic--key typed))
           (full (not (classicist-glossga--arabic-p input)))
           (rows (append
                  (classicist-arabic--lemmas typed full)
                  (mapcar
                   (lambda (row)
                     (cl-mapcan #'list '(:id :lemma :pos :root :gloss :likely) row))
                   (classicist-arabic--select
                    (concat "SELECT id, lemma, pos, root, gloss, likely FROM lemma"
                            " WHERE key >= ?1 AND key < ?1 || ?2"
                            " ORDER BY likely DESC LIMIT 60")
                    key (string #x6ff)))))
           (seen (make-hash-table :test #'equal)) (out nil))
      (dolist (row rows)
        (let* ((name (classicist-arabic--lemma-name row))
               (known (gethash name seen)))
          ;; HOMONYMS ARE SEARCHED TOGETHER, and are one line.
          (cond ((null known)
                 (let ((new (cons (plist-get row :gloss) name)))
                   (puthash name new seen)
                   (push new out)))
                ((not (string-search (plist-get row :gloss) (car known)))
                 (setcar known (concat (car known) "; " (plist-get row :gloss)))))))
      (mapcar (lambda (one)
                (cons (truncate-string-to-width (car one) 50 nil nil "…")
                      (concat (cdr one))))
              (nreverse out)))))

(defun classicist-arabic-tab--read-lemma (value)
  "A lemma asked for among those VALUE can be, or a word that is typed."
  (let* ((typed (if (string-blank-p (or value ""))
                    (classicist-arabic--read "Lemma of")
                  value))
         (found (or (classicist-arabic-tab--candidates typed)
                    (user-error "No lemma for %s" typed))))
    (classicist-arabic--choose
     "Lemma: " (mapcar (lambda (one)
                         (cons (concat (cdr one) "\u200e  " (car one)) (cdr one)))
                       found))))

;;;; Authors and works

(defun classicist-arabic-tab--texts (type &optional author)
  "The Arabic texts of the corpus TYPE, `arabic\\=' or `openiti\\=', in order.
Those of AUTHOR alone where one is given."
  (let ((texts (seq-filter
                (lambda (text)
                  (eq (equal type "openiti")
                      (and (classicist-arabic--openiti-p text) t)))
                (if author
                    (classicist-arabic--texts "language = 'ar' AND author = ?" author)
                  (classicist-arabic--texts "language = 'ar'")))))
    (if author texts
      ;; WHAT EACH IS PUT IN ORDER BY is made once for an author, and not at
      ;; every comparison.
      (let ((keys (make-hash-table :test #'equal)))
        (dolist (text texts)
          (let ((name (plist-get text :author)))
            (unless (gethash name keys)
              (puthash name (classicist-arabic--author-key name) keys))))
        (seq-sort-by (lambda (text) (gethash (plist-get text :author) keys))
                     #'string< texts)))))

(defun classicist-arabic-tab--authors (type)
  "The authors of the corpus TYPE, as the authors pane has them."
  (mapcar (lambda (author) (list author author))
          (seq-uniq (mapcar (lambda (text) (plist-get text :author))
                            (classicist-arabic-tab--texts type)))))

(defun classicist-arabic-tab--works (type author)
  "The works of AUTHOR in the corpus TYPE, as the authors pane has them."
  (cl-loop for text in (classicist-arabic-tab--texts type author)
           collect (list (classicist-arabic-tab--title text)
                         (plist-get text :name))))

(defun classicist-arabic-tab--subjects (type)
  "The subjects of the corpus TYPE, each with its authors and their works."
  (mapcar (pcase-lambda (`(,subject . ,texts))
            (cons subject
                  (mapcar (pcase-lambda (`(,author . ,those))
                            (cons author (mapcar (lambda (text) (plist-get text :name))
                                                 those)))
                          (seq-group-by (lambda (text) (plist-get text :author))
                                        texts))))
          (classicist-arabic--subjects-of (classicist-arabic-tab--texts type))))

(defun classicist-arabic-tab--title (text)
  "The title of TEXT, and of which translation or edition it is."
  (let ((more (classicist-arabic--describe text)))
    (concat (plist-get text :title)
            (if (string-empty-p (or more "")) "" (format " (%s)" more)))))

(defun classicist-arabic-tab--chosen ()
  "The texts this form searches."
  (let* ((type (classicist-search-tab--get :corpus))
         (pick (classicist-search-tab--corpus->pick
                (classicist-search-tab--get :authors)))
         (texts (classicist-arabic-tab--texts type)))
    (if (null pick) texts
      (seq-filter (lambda (text)
                    (let ((works (cdr (assoc (plist-get text :author) pick))))
                      (or (eq works 'all) (member (plist-get text :name) works))))
                  texts))))

;;;; What is found

(defun classicist-arabic-tab--lemma-ids (typed full)
  "The lemmata that TYPED is the name of, or the likeliest it can be, as
\(NAME . IDS).  FULL as for `classicist-arabic--lemmas\\='."
  (let* ((lemmas (or (classicist-arabic--lemmas typed full)
                     (user-error "The grammar has no lemma for %s" typed)))
         (named (seq-filter (lambda (lemma)
                              (equal (classicist-arabic--letters-of typed)
                                     (classicist-arabic--letters-of
                                      (classicist-arabic--lemma-name lemma))))
                            lemmas))
         (name (classicist-arabic--lemma-name (car (or named lemmas)))))
    (cons name
          (cl-loop for lemma in lemmas
                   when (equal name (classicist-arabic--lemma-name lemma))
                   collect (plist-get lemma :id)))))

(defun classicist-arabic-tab--term (row ids)
  "What ROW asks for, looked up in the texts that IDS are the numbers of.
A plist: what the field is to say, :value, how many words it is, :words, and
where it is, :places, as `classicist-arabic--search\\=' has it."
  (let* ((value (plist-get row :value))
         (latin (not (classicist-glossga--arabic-p value)))
         (script (classicist-arabic-to-script value)))
    (when (string-empty-p (classicist-arabic--key script))
      (user-error "No Arabic word in `%s'" value))
    (pcase (plist-get row :kind)
      ('lemma
       (pcase-let ((`(,name . ,lemmas)
                    (classicist-arabic-tab--lemma-ids script latin)))
         (list :value name :words 1
               :places (classicist-arabic-tab--together
                        (mapcar (lambda (id)
                                  (classicist-arabic--search
                                   (list script) 'attached nil ids
                                   (list (cons 'lemma id))))
                                lemmas)))))
      ('root
       (let ((root (or (classicist-arabic--root-of
                        (mapcar (lambda (letter) (string (car letter)))
                                (classicist-arabic--letters-of
                                 (classicist-arabic--key
                                  (string-replace " " "" script)))))
                       (user-error "No root %s in the grammar" script))))
         (list :value root :words 1
               :places (classicist-arabic--search
                        (list root) 'attached nil ids (list (cons 'root root))))))
      (_
       (let* ((words (classicist-arabic--words script))
              ;; FROM LATIN LETTERS the vowels are for the hamza's sake.
              (words (if (not latin) words
                       (mapcar (lambda (word)
                                 (replace-regexp-in-string
                                  "[\u064e-\u0650\u0652\u0670]" "" word))
                               words))))
         (list :value (string-join words " ") :words (length words)
               :places (classicist-arabic--search
                        words (classicist-arabic-tab--form-of row)
                        (plist-get row :exact) ids)))))))

(defun classicist-arabic-tab--together (several)
  "SEVERAL answers of `classicist-arabic--search\\=' as one."
  (if (null (cdr several)) (car several)
    (let ((texts nil))
      (dolist (one several)
        (pcase-dolist (`(,text . ,places) one)
          (setf (alist-get text texts) (append places (alist-get text texts)))))
      (mapcar (pcase-lambda (`(,text . ,places))
                (cons text
                      (sort (seq-uniq places)
                            (lambda (a b) (or (< (car a) (car b))
                                              (and (= (car a) (car b))
                                                   (< (cdr a) (cdr b))))))))
              texts))))

(defun classicist-arabic-tab--within (context)
  "How many words CONTEXT is, or nil for a paragraph, however long."
  (and (stringp context) (string-match "\\`[0-9]+" context)
       (string-to-number (match-string 0 context))))

(defun classicist-arabic-tab--passages (text terms within)
  "The passages of TEXT that have TERMS, WITHIN so many words of the first.
Each is (BLOCK . MARKS), and each of MARKS (WORD COUNT ELEMENT), in order.  The
first of TERMS has to appear."
  (let* ((anchor (car terms))
         (alone (not (seq-some (lambda (term) (not (plist-get term :negate)))
                               (cdr terms))))
         (others (mapcar
                  (lambda (term)
                    (let ((table (make-hash-table :test #'eql)))
                      (pcase-dolist (`(,block . ,n)
                                     (cdr (assq text (plist-get term :places))))
                        (push n (gethash block table)))
                      (cons term table)))
                  (cdr terms)))
         (out nil))
    (pcase-dolist (`(,block . ,n) (cdr (assq text (plist-get anchor :places))))
      (let* ((marks (list (list n (plist-get anchor :words) 0)))
             (stands
              (cl-loop
               for (term . table) in others
               for far = (or (plist-get term :within) within)
               for near =
               (seq-filter
                (lambda (m)
                  (and (/= m n)
                       (or (null far) (<= (abs (- m n)) far))
                       (pcase (plist-get term :relation)
                         ('after (> m n)) ('before (< m n)) (_ t))))
                (gethash block table))
               always (if (plist-get term :negate) (null near)
                        (dolist (m near)
                          (push (list m (plist-get term :words)
                                      (plist-get term :element))
                                marks))
                        near))))
        (when stands
          (let* ((marks (sort marks (lambda (a b) (< (car a) (car b)))))
                 (last (car out))
                 (end (and last (eql block (car last))
                           (apply #'max (mapcar (lambda (mark) (+ (car mark) (cadr mark)))
                                                (cdr last))))))
            ;; TWO THAT WOULD SHOW THE SAME WORDS are one passage.
            (if (and end (<= (caar marks)
                             (+ end (if alone classicist-arabic-tab-margin 0))))
                (setcdr last
                        (sort (seq-uniq (append (cdr last) marks)
                                        (lambda (a b) (= (car a) (car b))))
                              (lambda (a b) (< (car a) (car b)))))
              (push (cons block marks) out))))))
    (nreverse out)))

;;;; Writing the passages

(defun classicist-arabic-tab--marks (text)
  "The divisions of TEXT as it is cited, a vector of (BLOCK AT LABEL).
Its pages where it has none, and the leaves of the manuscript without those."
  (let ((kind (seq-find (lambda (kind)
                          (classicist-arabic--select
                           "SELECT 1 FROM mark WHERE text = ? AND kind = ? LIMIT 1"
                           text kind))
                        '("division" "page" "folio"))))
    (vconcat (classicist-arabic--select
              (concat "SELECT block, at, label FROM mark WHERE text = ?"
                      " AND kind = ? ORDER BY block, at")
              text kind))))

(defun classicist-arabic-tab--label (marks block at)
  "The last label of MARKS at or before the letter AT of BLOCK, or nil."
  (let ((low 0) (high (length marks)))
    (while (< low high)
      (let* ((middle (/ (+ low high) 2)) (mark (aref marks middle)))
        (if (or (< (car mark) block)
                (and (= (car mark) block) (<= (cadr mark) at)))
            (setq low (1+ middle))
          (setq high middle))))
    (and (> low 0) (nth 2 (aref marks (1- low))))))

(defun classicist-arabic-tab--words-of (string)
  "Where the words of STRING are, a vector of (START . END)."
  (with-temp-buffer
    (insert string)
    (goto-char (point-min))
    (let ((out nil))
      (while (re-search-forward classicist-arabic--word-regexp nil t)
        (push (cons (1- (match-beginning 0)) (1- (match-end 0))) out))
      (vconcat (nreverse out)))))

(defun classicist-arabic-tab--write (text passage string words label)
  "Write PASSAGE of TEXT, whose block is STRING with WORDS, cited by LABEL."
  (let* ((marks (cdr passage))
         (title (classicist-arabic-tab--title text))
         (author (or (plist-get text :author) ""))
         (place (propertize (concat author ", " (plist-get text :title)
                                    (if label (concat " " label) ""))
                            'classicist-search-tab-place label))
         (last (1- (length words)))
         (margin classicist-arabic-tab-margin)
         (start (point)) (shown nil))
    (insert "\n" (propertize author 'face 'bold) ", " title "\n"
            (propertize (or label "-") 'face 'classicist-arabic-division) "\n")
    (add-text-properties
     start (point)
     (list 'header t 'classicist-search-tab-cite place
           'classicist-search-tab-work (list (plist-get text :name) author title)))
    (insert "\n")
    (setq start (point))
    ;; THE WORDS AROUND EACH, what is far from any left out.
    (let ((from (max 0 (- (caar marks) margin))))
      (unless (= from 0) (insert "… "))
      (setq shown (car (aref words from))))
    (cl-loop
     for ((n count element) . more) on marks
     for begin = (car (aref words n))
     for end = (cdr (aref words (min last (+ n count -1))))
     for until = (min last (+ n count -1 margin))
     do
     (when (< shown begin) (insert (substring string shown begin)))
     (when (<= shown begin)
       (insert (propertize (substring string begin end)
                           'match t 'face 'classicist-arabic-search-found
                           'classicist-query-element element
                           'classicist-arabic-hit
                           (list text (car passage) begin end)))
       (setq shown end))
     (let ((next (and more (- (car (car more)) margin))))
       (when (or (null next) (> next (1+ until)))
         (let ((stop (max shown (cdr (aref words until)))))
           (insert (substring string shown stop))
           (cond (next (insert " … ") (setq shown (car (aref words next))))
                 ((< until last) (insert " …")))))))
    (add-face-text-property start (point) 'classicist-glossga-arabic t)
    (insert "\n\n" (propertize (make-string 40 ?_) 'face 'shadow) "\n")))

(defun classicist-arabic-tab--step (job)
  "Write the next passages of JOB, until a moment has passed.
Nil where there are no more.  JOB is a plist, which is changed."
  (let ((until (+ (float-time) 0.06)) (going t))
    (while (and going (< (float-time) until))
      (cond
       ((plist-get job :passages)
        (let* ((passage (pop (plist-get job :passages)))
               (text (plist-get job :text))
               (block (car passage)))
          (unless (eql block (plist-get job :block))
            (let ((string (caar (classicist-arabic--select
                                 "SELECT words FROM block WHERE text = ? AND n = ?"
                                 (plist-get text :id) block))))
              (plist-put job :block block)
              (plist-put job :string string)
              (plist-put job :words (classicist-arabic-tab--words-of string))))
          (let ((words (plist-get job :words)))
            (classicist-arabic-tab--write
             text passage (plist-get job :string) words
             (classicist-arabic-tab--label
              (plist-get job :marks) block (car (aref words (car (cadr passage)))))))))
       ((plist-get job :texts)
        (let ((text (pop (plist-get job :texts))))
          (plist-put job :text text)
          (plist-put job :block nil)
          (plist-put job :marks (classicist-arabic-tab--marks (plist-get text :id)))
          (plist-put job :passages
                     (classicist-arabic-tab--passages
                      (plist-get text :id) (plist-get job :terms)
                      (plist-get job :within)))))
       (t (setq going nil))))
    going))

(defun classicist-arabic-tab--go-on (form job)
  "Write some of JOB into the results of FORM, count it, and come back for more."
  (when (and (buffer-live-p form)
             (buffer-live-p (plist-get job :results))
             ;; ONLY WHILE IT IS THIS FORM'S SEARCH, and not stopped.
             (with-current-buffer form
               (and (eq job (classicist-search-tab--get :job))
                    (not (classicist-search-tab--get :stopped)))))
    (let* ((results (plist-get job :results))
           (more (with-current-buffer results
                   (let ((inhibit-read-only t))
                     (save-excursion
                       (goto-char (point-max))
                       (classicist-arabic-tab--step job))))))
      (cond
       ((not more)
        (with-current-buffer form (classicist-search-tab--put :job nil))
        (classicist-arabic-tab--done results)
        (classicist-search-tab--count form results t))
       (t
        (when (> (- (float-time) (or (plist-get job :counted) 0)) 1)
          (classicist-search-tab--count form results nil)
          (plist-put job :counted (float-time)))
        (run-at-time 0.01 nil #'classicist-arabic-tab--go-on form job))))))

(defun classicist-arabic-tab--done (results)
  "Say so in RESULTS where nothing was found."
  (with-current-buffer results
    (when (= (point-min) (point-max))
      (let ((inhibit-read-only t))
        (insert (propertize "\n Nothing found.\n" 'face 'shadow))))))

(defun classicist-arabic-tab--run (rows)
  "Search the Arabic texts for ROWS of this form."
  (classicist-arabic--check-tables)
  (let* ((form (current-buffer))
         (all (classicist-search-tab--get :rows))
         (texts (classicist-arabic-tab--chosen))
         (ids (mapcar (lambda (text) (plist-get text :id)) texts))
         ;; THE FIRST THAT HAS TO APPEAR is the one the others stand from.
         (first (seq-find (lambda (row) (not (plist-get row :negate))) rows))
         (rows (cons first (remq first rows)))
         (places (mapcar (lambda (row) (seq-position all row #'eq)) rows))
         (element -1)
         (terms (mapcar
                 (lambda (row)
                   (append (classicist-arabic-tab--term row ids)
                           (list :negate (plist-get row :negate)
                                 :relation (plist-get row :relation)
                                 :within (plist-get row :within)
                                 :element (and (not (plist-get row :negate))
                                               (setq element (1+ element))))))
                 rows))
         (found (mapcar #'car (plist-get (car terms) :places)))
         (results (generate-new-buffer "*Arabic results*"))
         (job (list :terms terms :results results
                    :within (classicist-arabic-tab--within
                             (classicist-search-tab--get :context))
                    :texts (seq-filter (lambda (text) (memq (plist-get text :id) found))
                                       texts)
                    :text nil :passages nil :block nil :string nil :words nil
                    :marks nil :counted nil)))
    (setq classicist-search-tab--waiting (delq form classicist-search-tab--waiting))
    ;; THE FIELDS SAY WHAT WAS SEARCHED, in Arabic letters.
    (cl-loop for place in places for term in terms
             do (classicist-search-tab--set-row place :value (plist-get term :value)))
    (classicist-search-tab--put :fields nil)
    (classicist-search-tab--put
     :positive (cl-loop for place in places for term in terms
                        unless (plist-get term :negate) collect place))
    (classicist-search-tab--put :searched-forms nil)
    (classicist-search-tab--put :job job)
    (classicist-search-tab--put :asked (classicist-search-tab--asked))
    (classicist-search-tab--render)
    (with-current-buffer results
      (classicist-arabic-results-mode)
      (setq-local diogenes--search-corpus (with-current-buffer form
                                            (classicist-search-tab--get :corpus))))
    (classicist-search-tab--adopt form results)
    (classicist-arabic-tab--go-on form job)))

(defun classicist-arabic-tab--stop ()
  "Stop writing the passages of this form\\='s search, if that is going on."
  (when-let* ((job (classicist-search-tab--get :job)))
    (classicist-search-tab--put :stopped t)
    (classicist-search-tab--put
     :ran (- (float-time) (or (classicist-search-tab--get :started) (float-time))))
    (classicist-search-tab--count (current-buffer) (plist-get job :results) t)
    t))

(defun classicist-arabic-tab--resume ()
  "Go on writing from the passage this form\\='s search was stopped at."
  (let ((job (or (classicist-search-tab--get :job)
                 (user-error "Nothing left to search"))))
    (classicist-search-tab--put :stopped nil)
    (classicist-search-tab--put :searching t)
    (classicist-search-tab--put
     :started (- (float-time) (or (classicist-search-tab--get :ran) 0)))
    (run-at-time 0 nil #'classicist-arabic-tab--go-on (current-buffer) job)))

;;;; The results

(defvar-keymap classicist-arabic-results-mode-map
  :doc "Keys in the Arabic passages a search tab found."
  :parent special-mode-map
  "RET" #'classicist-arabic-results-open
  "n" #'classicist-arabic-results-next
  "p" #'classicist-arabic-results-previous
  "L" #'classicist-lane-here
  "m" #'classicist-arabic-parse-here
  "w" #'classicist-search-copy-citation
  "C-c C-w" #'classicist-search-copy-citation
  "x" #'classicist-search-export
  "C-c C-x" #'classicist-search-export
  "C-c C-v" #'classicist-search-concordance
  "C-c C-g" #'classicist-search-tab-stop-or-resume
  "?" #'describe-mode)

(declare-function classicist-arabic-parse-here "classicist-arabic-parse" ())

(define-derived-mode classicist-arabic-results-mode special-mode "Arabic-Results"
  "The passages of the Arabic texts that a search tab found.

A click on a title opens the passage, with its Greek beside it where there is
one, and a click on a word looks it up.

\\{classicist-arabic-results-mode-map}"
  (setq truncate-lines nil
        word-wrap t)
  ;; EACH LINE RUNS ITS OWN WAY, the titles from the left.
  (setq-local bidi-paragraph-start-re "^"
              bidi-paragraph-separate-re "^")
  (setq-local line-spacing 0.2)
  (setq-local diogenes--search-language "arabic")
  (setq classicist-search-tab--engine-results t)
  (dolist (cell (bound-and-true-p classicist-browser-mouse-keys))
    (when (and (car cell) (cdr cell))
      (keymap-set classicist-arabic-results-mode-map (car cell)
                  #'classicist-arabic-results-click))))

(defun classicist-arabic-results-open ()
  "Open the passage at point, at the word found that is nearest after it."
  (interactive)
  (let* ((entry (or (classicist-search-tab--entry-here)
                    (user-error "No passage here")))
         (here (or (get-text-property (point) 'classicist-arabic-hit)
                   (and-let* ((next (text-property-not-all
                                     (point) (cdr entry) 'classicist-arabic-hit nil)))
                     (get-text-property next 'classicist-arabic-hit))
                   (get-text-property
                    (or (text-property-not-all (car entry) (cdr entry)
                                               'classicist-arabic-hit nil)
                        (user-error "No passage here"))
                    'classicist-arabic-hit))))
    (apply #'classicist-arabic--open-at here)
    (classicist-arabic-tab--close-others)))

(defun classicist-arabic-tab--close-others ()
  "Close the texts in this frame that a search opened before the one here."
  (let ((now (classicist-arabic--group (window-buffer))))
    (dolist (window (window-list nil 'nomini))
      (let ((buffer (window-buffer window)))
        (when (and (not (memq buffer now))
                   (buffer-local-value 'classicist-arabic--text buffer)
                   (buffer-local-value 'classicist-search-tab--origin buffer)
                   (window-deletable-p window))
          (delete-window window)
          (unless (get-buffer-window buffer t) (kill-buffer buffer)))))))

(defun classicist-arabic-results-look-up ()
  "Look up the Arabic word at point, as a click in a text does."
  (interactive)
  (when (classicist-lane--word-at-point)
    (if (and (eq classicist-arabic-click-dictionary 'lane)
             (file-readable-p (expand-file-name "lane.db"
                                                (classicist-lane--directory))))
        (classicist-lane-here)
      (classicist-glossga-lookup (classicist-lane--word-at-point)))))

(defun classicist-arabic-results-click (event)
  "Open the passage whose title EVENT is a click on, or look up the word."
  (interactive "e")
  (mouse-set-point event)
  (if (get-text-property (point) 'header)
      (classicist-arabic-results-open)
    (classicist-arabic-results-look-up)))

(defun classicist-arabic-results--move (step)
  "Go to the word found that is STEP on, 1 or -1, in a passage that is shown."
  (let ((at (point)) (found nil))
    (while (and at (not found))
      (setq at (if (> step 0)
                   (when-let* ((past (next-single-property-change at 'match)))
                     (text-property-not-all past (point-max) 'match nil))
                 (when-let* ((before (previous-single-property-change at 'match)))
                   (if (get-text-property before 'match) before
                     (previous-single-property-change before 'match)))))
      (when (and at (not (invisible-p at))) (setq found at)))
    (if found (goto-char found)
      (user-error (if (> step 0) "The last one" "The first one")))))

(defun classicist-arabic-results-next ()
  "Go to the next word found."
  (interactive)
  (classicist-arabic-results--move 1))

(defun classicist-arabic-results-previous ()
  "Go to the word found before."
  (interactive)
  (classicist-arabic-results--move -1))

;;;; The corpora

(defun classicist-arabic-tab--available (type)
  "Whether the corpus TYPE is there to be searched."
  (and (classicist-feature-p 'arabic)
       (ignore-errors
         (and (file-readable-p (classicist-arabic--file))
              (classicist-arabic--select
               (concat "SELECT 1 FROM text WHERE language = 'ar' AND name "
                       (if (equal type "openiti") "" "NOT ")
                       "LIKE 'openiti-%' LIMIT 1"))))))

(pcase-dolist (`(,type . ,label) '(("arabic" . "Graeco-Arabic")
                                   ("openiti" . "OpenITI")))
  (classicist-search-tab-register
   type label
   :available (lambda () (classicist-arabic-tab--available type))
   :language "arabic"
   :kinds '(word lemma root)
   :contexts '(("20 words" . "20 words") ("one paragraph" . "paragraph")
               ("so many words" . words))
   :placeholders '((word . "a word, Arabic or Latin")
                   (lemma . "a lemma: type, and choose")
                   (root . "a root: ktb"))
   :options #'classicist-arabic-tab--draw-options
   :candidates #'classicist-arabic-tab--candidates
   :authors (lambda () (classicist-arabic-tab--authors type))
   :works (lambda (author) (classicist-arabic-tab--works type author))
   :subjects (lambda () (classicist-arabic-tab--subjects type))
   :run #'classicist-arabic-tab--run
   :stop #'classicist-arabic-tab--stop
   :resume #'classicist-arabic-tab--resume
   :open #'classicist-arabic-results-open
   :click #'classicist-arabic-results-look-up))

(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-arabic-results-mode 'emacs))

(provide 'classicist-arabic-tab)
;;; classicist-arabic-tab.el ends here
