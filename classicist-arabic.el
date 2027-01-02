;;; classicist-arabic.el --- Arabic translations beside their Greek -*- lexical-binding: t; -*-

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

;; THE MEDIAEVAL ARABIC TRANSLATIONS, READ BESIDE THE GREEK.  A Digital Corpus
;; for Graeco-Arabic Studies, https://www.graeco-arabic-studies.org, has more
;; than a hundred Arabic texts, translations for the most part, and the Greek
;; of some forty of them.  `graeco-arabic-index.py\=' beside this file makes one
;; file of them, and that is read here.
;;
;; HOW THE TWO ARE KEPT TOGETHER.  A translation and its original are divided
;; alike, or have the pages of one edition in their margins, and where one of
;; these begins in both, the two texts are at the same place.  Between two such
;; places the way is reckoned by length, which comes near and is not exact: in
;; a long chapter the sentence sought may be some lines off.
;;
;; THOSE WHO READ THEM, al-Kindi, al-Farabi, Avicenna, Averroes, the physicians and
;; the theologians, are in the same file, from OpenITI, each work under a subject
;; (`classicist-arabic--subjects\=').  They have no Greek, and are read and searched
;; as the translations are.  Their chapters have names and are marks of the kind
;; `heading\=', since the numbers the other texts count theirs by are not there.
;;
;; WITH THE TLG, by the words.  The Greek of the corpus is as a rule an older
;; edition than the TLG's, and does not give the lines by which an author is
;; cited.  The two agree in nearly all their letters, though, so each line in the
;; browser is looked for in that Greek by its letters, and the browser takes the
;; place of the Greek beside the Arabic.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'classicist-groups)
(require 'classicist-glossga)

(declare-function classicist-display-buffer "classicist-windows" t t)
(declare-function classicist--parse-and-lookup "classicist-morphology" t)
(declare-function classicist-lane-here "classicist-lane" ())
(declare-function classicist-lane--directory "classicist-lane" ())
(defvar classicist-browser-mouse-keys)
(declare-function classicist-browser-forward "classicist-browser" ())
(declare-function classicist-browser-backward "classicist-browser" ())
(declare-function evil-define-minor-mode-key "evil-core"
                  (state mode key def &rest bindings))
(declare-function evil-set-initial-state "evil-core" (mode state))
(declare-function transient-get-suffix "transient" t t)
(declare-function transient-append-suffix "transient" t t)
(defvar classicist-browser-mode-map)
(defvar classicist-menu-defined-hook)

(defgroup classicist-arabic nil
  "The Graeco-Arabic texts, a translation beside its original."
  :group 'classicist
  :prefix "classicist-arabic-")

(defcustom classicist-arabic-database nil
  "The Graeco-Arabic texts as one SQLite file, or nil for where it is made.
`graeco-arabic-index.py\=' makes it, and told nothing puts it in
`classicist/graeco-arabic.db\=' under the user's data directory."
  :type '(choice (const :tag "Where graeco-arabic-index.py puts it" nil) file)
  :group 'classicist-arabic)

(defcustom classicist-arabic-follow t
  "Whether the one text moves as the other is read.
`classicist-arabic-toggle-follow\=' changes it for the two on the screen."
  :type 'boolean
  :group 'classicist-arabic)

(defcustom classicist-arabic-show-pages t
  "Whether the pages of the editions are shown in the text, as `[Bruns 106]\='."
  :type 'boolean
  :group 'classicist-arabic)

(defcustom classicist-arabic-click-dictionary 'lane
  "Where a click on an Arabic word looks it up.
Lane\='s lexicon, or the Glossarium where that is chosen or Lane is not there.
Which click it is, if any, `classicist-browser-mouse-keys\=' says, as it does for
the browser; a Greek word is looked up in the LSJ."
  :type '(choice (const :tag "Lane's lexicon" lane)
                 (const :tag "The Glossarium Graeco-Arabicum" glossarium))
  :group 'classicist-arabic)

(defcustom classicist-arabic-browser-key "C-c C-v"
  "The key of `classicist-arabic-here\=' in the browser, or nil for none."
  :type '(choice key-sequence (const :tag "None" nil))
  :group 'classicist-arabic)

(defface classicist-arabic-division
  '((t :inherit (bold shadow)))
  "Face for the number of a book or a chapter."
  :group 'classicist-arabic)

(defface classicist-arabic-page
  '((t :inherit shadow :height 0.8))
  "Face for the page of an edition."
  :group 'classicist-arabic)

(defface classicist-arabic-heading
  '((t :inherit bold))
  "Face for a heading of the edition."
  :group 'classicist-arabic)

(defface classicist-arabic-quotation
  '((t :inherit italic))
  "Face for what a commentary quotes."
  :group 'classicist-arabic)

;;;; The file

(defun classicist-arabic--file ()
  "Where the database is, whether or not it is there."
  (if classicist-arabic-database
      (expand-file-name classicist-arabic-database)
    (let ((classicist-glossga-database nil))
      (expand-file-name "graeco-arabic.db"
                        (file-name-directory (classicist-glossga--file))))))

(defvar classicist-arabic--connection nil
  "The open database, as (FILE MODIFIED . HANDLE).")

(defvar classicist-arabic--checked nil
  "What was found open last, as (DATABASE . TIME), not to ask the disk each time.")

(defvar classicist-arabic--kinds (make-hash-table :test #'eql)
  "What each text is cited by, as `classicist-arabic--cited-by\\=' found it.")

(defun classicist-arabic--open ()
  "The open database, opened where it has to be."
  (unless (and (fboundp 'sqlite-available-p) (sqlite-available-p))
    (user-error "This Emacs cannot read SQLite: 29 or later, built with it"))
  (let ((file (classicist-arabic--file)))
    (unless (file-readable-p file)
      (user-error
       "No Graeco-Arabic texts at %s; `python3 graeco-arabic-index.py' makes it"
       (abbreviate-file-name file)))
    (let ((modified (file-attribute-modification-time (file-attributes file))))
      (unless (and (equal file (car classicist-arabic--connection))
                   (equal modified (cadr classicist-arabic--connection))
                   (sqlitep (cddr classicist-arabic--connection)))
        (when (sqlitep (cddr classicist-arabic--connection))
          (sqlite-close (cddr classicist-arabic--connection)))
        (clrhash classicist-arabic--kinds)
        (setq classicist-arabic--connection
              (cons file (cons modified (sqlite-open file))))
        ;; READ FROM MEMORY where the system has it there already.
        (ignore-errors
          (sqlite-pragma (cddr classicist-arabic--connection)
                         "mmap_size = 2147483648")))
      (cddr classicist-arabic--connection))))

(defun classicist-arabic--select (query &rest values)
  "The rows QUERY gives with VALUES, the database opened where it has to be."
  ;; WHETHER THE FILE IS STILL THE SAME is asked once a second: a search makes
  ;; thousands of queries, and asking took as long as some of them.
  (let ((now (float-time)) (handle (cddr classicist-arabic--connection)))
    (unless (and (sqlitep handle)
                 (equal classicist-arabic-database (car classicist-arabic--checked))
                 (< 0 (- now (or (cdr classicist-arabic--checked) 0)) 1))
      (setq handle (classicist-arabic--open)
            classicist-arabic--checked (cons classicist-arabic-database now)))
    (sqlite-select handle query values)))

(defun classicist-arabic--cited-by (text)
  "The kind of mark the text numbered TEXT is cited by, or nil.
Its divisions; its pages where it has none; and the leaves of its manuscript
where it has neither."
  (let ((known (gethash text classicist-arabic--kinds 'unknown)))
    (if (not (eq known 'unknown)) known
      (let ((kinds (mapcar #'car (classicist-arabic--select
                                  "SELECT DISTINCT kind FROM mark WHERE text = ?"
                                  text))))
        (puthash text (seq-find (lambda (kind) (member kind kinds))
                                '("division" "page" "folio"))
                 classicist-arabic--kinds)))))

(defconst classicist-arabic--columns
  '(:id :name :work :language :kind :author :title :english :translator :date
    :edition :source :licence :subject)
  "What a text is known by, in the order `classicist-arabic--texts\=' asks.")

(defun classicist-arabic--subject-column ()
  "What to ask for a text\\='s subject: an older file has none."
  (if (classicist-arabic--select
       "SELECT 1 FROM pragma_table_info('text') WHERE name = 'subject'")
      "subject" "NULL"))

(defconst classicist-arabic--subjects
  '("Philosophy" "Medicine" "Sciences" "Theology" "Sufism and ethics"
    "Sources on the translators")
  "The subjects of the works from OpenITI, in the order they are offered in.")

(defun classicist-arabic--subjects-of (texts)
  "TEXTS by their subjects, as ((SUBJECT . TEXTS) ...); none has no subject."
  (let ((by (seq-group-by (lambda (text) (plist-get text :subject)) texts)))
    (delq nil (mapcar (lambda (subject) (assoc subject by))
                      classicist-arabic--subjects))))

(defun classicist-arabic--texts (&optional where &rest values)
  "The texts WHERE holds with VALUES, or all, as plists."
  (mapcar
   (lambda (row) (cl-mapcan #'list classicist-arabic--columns row))
   (apply #'classicist-arabic--select
          (concat "SELECT id, name, work, language, kind, author, title,"
                  " english, translator, date, edition, source, licence, "
                  (classicist-arabic--subject-column)
                  " FROM text " (and where (concat "WHERE " where))
                  " ORDER BY author, title, work, kind, name")
          values)))

(defun classicist-arabic--arabic-p (text)
  "Whether TEXT, a plist, is an Arabic one."
  (equal (plist-get text :language) "ar"))

(defun classicist-arabic--openiti-p (text)
  "Whether TEXT, a plist, is from OpenITI, and not a translation or its Greek."
  (string-prefix-p "openiti-" (or (plist-get text :name) "")))

(defun classicist-arabic--credit (text)
  "Who publishes TEXT, and under which licence."
  (if (classicist-arabic--openiti-p text) "OpenITI, CC BY-NC-SA 4.0"
    (concat "A Digital Corpus for Graeco-Arabic Studies, "
            (if (string-search "by-sa" (or (plist-get text :licence) ""))
                "CC BY-SA 4.0" "CC BY 4.0"))))

(defun classicist-arabic--others (text)
  "The other texts of the work TEXT is of, those in the other language first."
  (let ((others (classicist-arabic--texts "work = ? AND id <> ?"
                                          (plist-get text :work)
                                          (plist-get text :id))))
    (append (seq-remove (lambda (o) (equal (plist-get o :language)
                                           (plist-get text :language)))
                        others)
            (seq-filter (lambda (o) (equal (plist-get o :language)
                                           (plist-get text :language)))
                        others))))

(defun classicist-arabic--describe (text)
  "TEXT in a line, without its author and title: who made it, and the edition."
  (string-join
   ;; WHO TRANSLATED IT IS EMPTY where the corpus does not know.
   (seq-remove #'string-empty-p
         (delq nil (list (pcase (plist-get text :kind)
                     ("transl" nil)
                     ("orig" (if (classicist-arabic--arabic-p text)
                                 (and (not (classicist-arabic--openiti-p text))
                                      "Arabic original")
                               "Greek"))
                     ("summ" "summary")
                     ("comm" "commentary")
                     (kind kind))
                   (plist-get text :translator)
                   (plist-get text :edition))))
   ", "))

;;;; One text in a buffer

(defvar-local classicist-arabic--text nil "The text of this buffer, a plist.")

(defvar-local classicist-arabic--places nil
  "What begins where, as a vector of (POSITION KEY LABEL) in order.
KEY is a string for what two texts can have in common, a division or a page.")

(defvar-local classicist-arabic--other nil
  "The buffer with the text read beside this one, or nil.")

(defvar-local classicist-arabic--greek nil
  "In a browser, the buffer with the corpus\='s Greek of the work it shows.")

(defvar-local classicist-arabic--pairs nil
  "Where this text and the other are at the same place, as (OTHER . VECTOR).
Each of VECTOR is (HERE . THERE), in order in both.")

(defvar-keymap classicist-arabic-text-mode-map
  :doc "Keys in a Graeco-Arabic text."
  :parent special-mode-map
  "o" #'classicist-arabic-other
  "f" #'classicist-arabic-toggle-follow
  "v" #'classicist-arabic-version
  "n" #'classicist-arabic-next
  "p" #'classicist-arabic-previous
  "j" #'classicist-arabic-goto
  "i" #'classicist-arabic-about
  "t" #'classicist-arabic-open
  "q" #'classicist-arabic-quit
  "C-c C-q" #'classicist-arabic-quit-all
  "RET" #'classicist-arabic-word
  "C-c C-c" #'classicist-arabic-word
  "C-c C-n" #'classicist-arabic-next
  "C-c C-p" #'classicist-arabic-previous)

(define-derived-mode classicist-arabic-text-mode special-mode "Graeco-Arabic"
  "A Greek text or an Arabic one, with the other beside it.

The two are kept at the same place by the divisions or the pages they have in
common, and between two of these by their length.

\{classicist-arabic-text-mode-map}"
  (setq truncate-lines nil
        word-wrap t)
  ;; TWO SIDE BY SIDE ARE NARROW, and Emacs cuts the lines of a narrow window.
  (setq-local truncate-partial-width-windows nil)
  ;; THE CLICKS OF THE BROWSER, read here, since a configuration can set them
  ;; after this file was loaded.
  (dolist (cell (bound-and-true-p classicist-browser-mouse-keys))
    (when (and (car cell) (cdr cell))
      (keymap-set classicist-arabic-text-mode-map (car cell)
                  #'classicist-arabic-click)))
  (setq-local line-spacing 0.2)
  (setq header-line-format '(:eval (classicist-arabic--header))))

(defun classicist-arabic--place-at (position &optional kind)
  "The last of the places at or before POSITION, of KIND where it is given."
  (let (found)
    (seq-doseq (place classicist-arabic--places)
      (when (and (<= (car place) position)
                 (or (null kind) (string-prefix-p kind (cadr place))))
        (setq found place)))
    found))

(defun classicist-arabic--header ()
  "The header line: the author, the title, the version, and where point is."
  (let* ((text classicist-arabic--text)
         (place (or (classicist-arabic--place-at (point) "division")
                    (classicist-arabic--place-at (point) "heading")))
         (page (and (classicist-arabic--openiti-p text)
                    (classicist-arabic--place-at (point) "page"))))
    (string-replace
     "%" "%%"
     (concat " " (propertize (or (plist-get text :author) "") 'face 'bold)
             ", " (plist-get text :title)
             (and place (concat "  " (propertize (nth 2 place) 'face 'bold) "\u200e"))
             (and page (concat "  " (nth 2 page)))
             "   " (classicist-arabic--describe text)))))

(defun classicist-arabic--buffer-name (text)
  "What the buffer of TEXT is called."
  (format "*%s: %s*" (plist-get text :title)
          (classicist-arabic--describe text)))

(defun classicist-arabic--buffer (text)
  "The buffer with TEXT, filled where it is not there yet."
  (or (seq-find (lambda (b)
                  (equal (plist-get text :id)
                         (plist-get (buffer-local-value 'classicist-arabic--text b)
                                    :id)))
                (buffer-list))
      (with-current-buffer
          (generate-new-buffer (classicist-arabic--buffer-name text))
        (classicist-arabic-text-mode)
        (setq classicist-arabic--text text)
        ;; ARABIC RUNS FROM THE RIGHT also where a line begins with a number.
        (setq bidi-paragraph-direction
              (if (classicist-arabic--arabic-p text)
                  'right-to-left 'left-to-right))
        (classicist-arabic--fill)
        (goto-char (point-min))
        (current-buffer))))

(defconst classicist-arabic--long 2000
  "How many letters a paragraph of OpenITI has before a page begins a new line.
Some are of forty thousand, and Emacs is slow far into a line.")

(defun classicist-arabic--fill ()
  "Write the text of this buffer into it, and note what begins where."
  (let* ((inhibit-read-only t)
         (id (plist-get classicist-arabic--text :id))
         (arabic (classicist-arabic--arabic-p classicist-arabic--text))
         (marks (classicist-arabic--select
                 (concat "SELECT block, at, kind, value, label FROM mark"
                         " WHERE text = ? ORDER BY block, at, rowid")
                 id))
         (places nil))
    (erase-buffer)
    (pcase-dolist (`(,n ,kind ,words)
                   (classicist-arabic--select
                    "SELECT n, kind, words FROM block WHERE text = ? ORDER BY n"
                    id))
      (let ((done 0)
            (start (point))
            (long (and (classicist-arabic--openiti-p classicist-arabic--text)
                       (length> words classicist-arabic--long))))
        (cl-flet ((write (to)
                    (insert (propertize (substring words done to)
                                        'classicist-arabic-at (cons n done)))
                    (setq done to)))
          (while (and marks (= n (caar marks)))
            (pcase-let ((`(,_ ,at ,sort ,value ,label) (pop marks)))
              (write at)
              (when (and long (equal sort "page")
                         (> (- (point) (pos-bol)) classicist-arabic--long))
                (insert "\n"))
              (push (list (point) (concat sort " " value) label) places)
              (cond ((equal sort "heading")) ; it is what follows
                    ((equal sort "division")
                     (insert (propertize (concat "[" label "] ") 'face
                                         'classicist-arabic-division)))
                    (classicist-arabic-show-pages
                     (insert (propertize (concat "[" label "] ") 'face
                                         'classicist-arabic-page))))))
          (write (length words)))
        (insert "\n\n")
        (when arabic
          (add-face-text-property start (point) 'classicist-glossga-arabic t))
        (pcase kind
          ("head" (add-face-text-property start (point)
                                          'classicist-arabic-heading t))
          ("quote" (add-face-text-property start (point)
                                           'classicist-arabic-quotation t)))))
    (insert (propertize
             (concat (classicist-arabic--credit classicist-arabic--text) ".")
             'face 'shadow)
            "\n")
    (setq classicist-arabic--places (vconcat (nreverse places)))))

;;;; The same place in the other

(defun classicist-arabic--in-order (pairs)
  "The longest part of PAIRS, each (HERE . THERE), that rises in both.
PAIRS are in the order of HERE.  What one edition has out of its order would
otherwise send the other text to and fro."
  (let* ((pairs (vconcat pairs))
         (count (length pairs))
         (ends nil)                ; of each length, where its last one is
         (before (make-vector count nil)))
    (setq ends (make-vector (1+ count) nil))
    (let ((longest 0))
      (dotimes (i count)
        (let ((low 1) (high longest) (there (cdr (aref pairs i))))
          (while (<= low high)
            (let ((middle (/ (+ low high) 2)))
              (if (< (cdr (aref pairs (aref ends middle))) there)
                  (setq low (1+ middle))
                (setq high (1- middle)))))
          (aset before i (and (> low 1) (aref ends (1- low))))
          (aset ends low i)
          (setq longest (max longest low))))
      (let ((at (and (> longest 0) (aref ends longest))) (out nil))
        (while at
          (push (aref pairs at) out)
          (setq at (aref before at)))
        (vconcat out)))))

(defun classicist-arabic--common (here there)
  "The pairs of positions at which the buffers HERE and THERE are together.
The two ends are always among them."
  (let ((known (make-hash-table :test 'equal))
        (pairs nil))
    (seq-doseq (place (buffer-local-value 'classicist-arabic--places there))
      (unless (gethash (cadr place) known)
        (puthash (cadr place) (car place) known)))
    (seq-doseq (place (buffer-local-value 'classicist-arabic--places here))
      (when-let* ((position (gethash (cadr place) known)))
        (push (cons (car place) position) pairs)
        ;; ONCE, a page coming again where an edition returns to it.
        (remhash (cadr place) known)))
    (let ((inner (seq-remove
                  (lambda (pair) (or (= 1 (car pair)) (= 1 (cdr pair))))
                  (classicist-arabic--in-order (nreverse pairs)))))
      (vconcat (list (cons 1 1)) inner
               (list (cons (1+ (buffer-size here)) (1+ (buffer-size there))))))))

(defun classicist-arabic--there (position here there)
  "Where POSITION of the buffer HERE is in the buffer THERE.
Either can be the browser, which goes by way of the corpus\='s Greek; nil where
the passage is not in both."
  (let ((from (buffer-local-value 'classicist-arabic--greek here))
        (to (buffer-local-value 'classicist-arabic--greek there)))
    (cond
     ((buffer-live-p from)
      (when-let* ((letter (classicist-arabic--browser-letter position here)))
        (classicist-arabic--there (classicist-arabic--letter-position letter from)
                                  from there)))
     ((buffer-live-p to)
      (when-let* ((place (if (eq here to) position
                           (classicist-arabic--there position here to))))
        (classicist-arabic--browser-position
         (classicist-arabic--letter-at place to) there)))
     (t (classicist-arabic--between position here there)))))

(defun classicist-arabic--between (position here there)
  "Where POSITION of the text in HERE is in that in THERE, by what they share."
  (with-current-buffer here
    (unless (eq there (car classicist-arabic--pairs))
      (setq classicist-arabic--pairs
            (cons there (classicist-arabic--common here there)))))
  (let* ((pairs (cdr (buffer-local-value 'classicist-arabic--pairs here)))
         (low 0) (high (1- (length pairs))))
    (while (< (1+ low) high)
      (let ((middle (/ (+ low high) 2)))
        (if (<= (car (aref pairs middle)) position)
            (setq low middle)
          (setq high middle))))
    (pcase-let ((`(,a . ,b) (aref pairs low))
                (`(,c . ,d) (aref pairs high)))
      (if (= a c)
          b
        (min d (+ b (round (* (- d b) (/ (float (- position a))
                                         (- c a))))))))))

(defvar classicist-arabic--moving nil
  "Non-nil while the one text is being moved because of the other.")

(defvar-local classicist-arabic--last nil
  "Where point and the window were when the other text was last moved.")

(defun classicist-arabic--follow ()
  "Move the other text to where this one is, where it is on the screen."
  (when (and classicist-arabic-follow
             (not classicist-arabic--moving)
             ;; NOT WHILE A KEY IS HELD DOWN: the last of its strokes does it.
             (not (input-pending-p))
             (eq (current-buffer) (window-buffer))
             (buffer-live-p classicist-arabic--other))
    (let ((window (get-buffer-window classicist-arabic--other))
          (now (list (point) (window-start))))
      (when (and window (not (equal now classicist-arabic--last)))
        (setq classicist-arabic--last now)
        (classicist-arabic--move window)))))

(defun classicist-arabic--move (window)
  "Show in WINDOW the place its text has for point, at the same height.
Nil where it has none, and WINDOW is then left as it is."
  (let* ((classicist-arabic--moving t)
         (to (classicist-arabic--there (point) (current-buffer)
                                       (window-buffer window)))
         (row (min (count-screen-lines (window-start) (point))
                   (1- (window-body-height window)))))
    (when to
      (with-selected-window window
        (goto-char to)
        (recenter (max 0 (1- row))))
      t)))

(defun classicist-arabic-toggle-follow ()
  "Have the other text move along with this one, or stand."
  (interactive)
  (let ((follow (not classicist-arabic-follow)))
    (dolist (buffer (list (current-buffer) classicist-arabic--other))
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (setq-local classicist-arabic-follow follow)
          (setq classicist-arabic--last nil))))
    (message "The other text %s" (if follow "moves along" "stands"))))

;;;; Showing two

(defun classicist-arabic--beside (buffer window)
  "Show BUFFER to the right of WINDOW, or where it is shown, and its window."
  (or (get-buffer-window buffer)
      (let ((right (window-in-direction 'right window)))
        (when (and right (not (window-dedicated-p right))
                   (with-current-buffer (window-buffer right)
                     (derived-mode-p 'classicist-arabic-text-mode)))
          (set-window-buffer right buffer)
          right))
      (let* ((before (window-list-1 nil 'no-minibuffer t))
             (new (with-selected-window window
                    (display-buffer buffer '((display-buffer-in-direction
                                              display-buffer-pop-up-window)
                                             (direction . right)
                                             (inhibit-same-window . t))))))
        ;; A WINDOW MADE FOR THE TEXT goes when the text does.
        (when (and new (not (memq new before)))
          (set-window-parameter new 'classicist-arabic-made t))
        new)))

(defun classicist-arabic--join (one two)
  "Have the buffers ONE and TWO be each other\='s other text."
  (pcase-dolist (`(,this . ,that) (list (cons one two) (cons two one)))
    (with-current-buffer this
      (setq classicist-arabic--other that
            classicist-arabic--last nil)
      (classicist-arabic-pair-mode 1))))

(defvar-keymap classicist-arabic-pair-mode-map
  :doc "Keys in a text that is read beside another, the browser above all.
Its own keys for quitting quit the one, or the two together."
  "<remap> <quit-window>" #'classicist-arabic-quit
  "<remap> <classicist-browser-quit>" #'classicist-arabic-quit-all)

(define-minor-mode classicist-arabic-pair-mode
  "On in two texts for as long as they are read side by side.
\\<classicist-arabic-text-mode-map>\\[classicist-arabic-quit] then closes the \
one and goes to the other, and
\\[classicist-arabic-quit-all] closes both."
  :lighter " Beside"
  :interactive nil
  (cond (classicist-arabic-pair-mode
         (add-hook 'post-command-hook #'classicist-arabic--follow nil t)
         (add-hook 'kill-buffer-hook #'classicist-arabic--part nil t))
        (t
         (remove-hook 'post-command-hook #'classicist-arabic--follow t)
         (remove-hook 'kill-buffer-hook #'classicist-arabic--part t)
         (setq classicist-arabic--other nil
               classicist-arabic--greek nil))))

(defun classicist-arabic--linked-p (buffer)
  "Whether BUFFER is one that can be read beside another.
A browser that has been given another work to show no longer is."
  (and (buffer-live-p buffer)
       (or (buffer-local-value 'classicist-arabic--text buffer)
           (buffer-live-p (buffer-local-value 'classicist-arabic--greek buffer)))
       t))

(defun classicist-arabic--group (&optional buffer)
  "BUFFER, or this one, and all that are read beside it, that one first.
They can be more than two, a second version having been put beside the first."
  (let* ((buffer (or buffer (current-buffer)))
         (group (list buffer))
         (todo (list buffer)))
    (while todo
      (let ((one (pop todo)))
        (dolist (other (cons (buffer-local-value 'classicist-arabic--other one)
                             (seq-filter
                              (lambda (b)
                                (eq one (buffer-local-value
                                         'classicist-arabic--other b)))
                              (buffer-list))))
          (when (and other (not (memq other group))
                     (classicist-arabic--linked-p other))
            (setq group (append group (list other))
                  todo (append todo (list other)))))))
    group))

(defun classicist-arabic--part ()
  "Undo what joins this buffer to others.  They stay joined among themselves."
  (let* ((here (current-buffer))
         (greek classicist-arabic--greek)
         (rest (cdr (classicist-arabic--group))))
    (setq classicist-arabic--other nil)
    (dolist (buffer rest)
      (with-current-buffer buffer
        (when (eq here classicist-arabic--other)
          (setq classicist-arabic--other
                (seq-find (lambda (b)
                            (eq buffer (buffer-local-value
                                        'classicist-arabic--other b)))
                          (remq buffer rest))))))
    (dolist (buffer rest)
      (when (null (cdr (classicist-arabic--group buffer)))
        (with-current-buffer buffer
          (let ((its classicist-arabic--greek))
            (classicist-arabic-pair-mode -1)
            (classicist-arabic--drop its)))))
    (classicist-arabic--drop greek)))

(defun classicist-arabic--drop (greek)
  "Kill GREEK, the text a browser was compared with, where nobody sees it."
  (when (and (buffer-live-p greek)
             (not (get-buffer-window greek t))
             (null (cdr (classicist-arabic--group greek)))
             (not (seq-some (lambda (b)
                              (and (not (eq b (current-buffer)))
                                   (eq greek (buffer-local-value
                                              'classicist-arabic--greek b))))
                            (buffer-list))))
    (kill-buffer greek)))

(defun classicist-arabic--close-window (window beside how)
  "Take WINDOW away, or have it show what it did before.
HOW is `kill\=' or `bury\=', as in `quit-restore-window\=': a frame made for it is
deleted with the first and only hidden with the second.
It goes where it was made for a text, and where BESIDE is non-nil, another of
the texts being there to have its room."
  (cond ((not (window-live-p window)))
        ((and (or beside (window-parameter window 'classicist-arabic-made))
              (eq t (window-deletable-p window)))
         (delete-window window))
        (t
         (set-window-parameter window 'classicist-arabic-made nil)
         (quit-restore-window window how))))

(defun classicist-arabic-quit ()
  "Close this text and go to the one beside it, which has the room of both.
A browser is put away and not ended, as `q\\=' does with it elsewhere."
  (interactive)
  (let* ((here (current-buffer))
         (text classicist-arabic--text)
         (window (selected-window))
         (next (seq-some #'get-buffer-window (cdr (classicist-arabic--group)))))
    (classicist-arabic--part)
    (classicist-arabic-pair-mode -1)
    (classicist-arabic--close-window window next (if text 'kill 'bury))
    (when (buffer-live-p here)
      (if text (kill-buffer here) (bury-buffer here)))
    (when (window-live-p next) (select-window next))))

(defun classicist-arabic-quit-all ()
  "Close this text and all that is read beside it, a browser included.
The windows go back to what they showed before."
  (interactive)
  (let* ((group (classicist-arabic--group))
         (greeks (delq nil (mapcar (lambda (b)
                                     (buffer-local-value
                                      'classicist-arabic--greek b))
                                   group)))
         (windows (mapcan (lambda (b) (get-buffer-window-list b nil t)) group))
         ;; THOSE MADE FOR A TEXT FIRST, so that the one that was there stays.
         (made (seq-filter (lambda (w)
                             (window-parameter w 'classicist-arabic-made))
                           windows)))
    ;; PARTED FIRST, so that none of them has to see to it while it is killed.
    (dolist (buffer group)
      (with-current-buffer buffer
        (classicist-arabic-pair-mode -1)
        ;; ITS PERL PROCESS FIRST, or Emacs would ask about it.
        (when-let* ((process (get-buffer-process buffer)))
          (delete-process process))))
    (dolist (window (append made (seq-difference windows made)))
      (classicist-arabic--close-window window nil 'kill))
    (dolist (buffer (seq-uniq (append group greeks)))
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

(defun classicist-arabic--choose (prompt rows)
  "What one of ROWS, each (LABEL . VALUE), has, asked for with PROMPT.
In their order; and not asked where there is only one."
  (let ((seen nil))
    ;; TWO VERSIONS DESCRIBED ALIKE, as two parts of one edition are, are told
    ;; apart by a number.
    (dolist (row rows)
      (let ((label (car row)) (n 1))
        (while (member (car row) seen)
          (setcar row (format "%s (%d)" label (cl-incf n))))
        (push (car row) seen))))
  (if (null (cdr rows))
      (cdar rows)
    (let ((chosen (completing-read
                   prompt
                   (lambda (string predicate action)
                     (if (eq action 'metadata)
                         '(metadata (display-sort-function . identity)
                                    (cycle-sort-function . identity))
                       (complete-with-action action rows string predicate)))
                   nil t)))
      (or (cdr (assoc chosen rows)) (user-error "Nothing chosen")))))

(defvar classicist-arabic--author-keys (make-hash-table :test #'equal)
  "What each author is put in order by, once made.")

(defun classicist-arabic--author-key (author)
  "What AUTHOR is put in order by: no marks, no article, and no `ps-\='.
So `ps-Aristotle\=' follows Aristotle, and al-Fārābī is under F."
  (or (gethash author classicist-arabic--author-keys)
      (puthash
       author
       (let ((bare (classicist-glossga--bare (downcase (or author "")))))
         (concat (replace-regexp-in-string "\\`\\(?:[ʿʾ]\\|ps-\\|al-\\)+" "" bare)
                 (and (string-prefix-p "ps-" bare) " ps")))
       classicist-arabic--author-keys)))

(defun classicist-arabic--ask-corpus ()
  "The Arabic texts of one corpus, which is asked for where there are two."
  (let* ((texts (classicist-arabic--texts "language = 'ar'"))
         (openiti (seq-filter #'classicist-arabic--openiti-p texts))
         (parallel (seq-remove #'classicist-arabic--openiti-p texts)))
    (if (not (and openiti parallel)) texts
      (let ((chosen (classicist-arabic--choose
                     "Corpus: "
                     (list (cons (concat "Parallel Greek-Arabic (Digital Corpus"
                                         " for Graeco-Arabic Studies)")
                                 parallel)
                           (cons "OpenITI (works written in Arabic)" openiti)))))
        (if (eq chosen openiti) (classicist-arabic--ask-subject openiti)
          chosen)))))

(defun classicist-arabic--ask-subject (texts)
  "Those of TEXTS on one subject, which is asked for where there are several."
  (let ((subjects (classicist-arabic--subjects-of texts)))
    (if (null (cdr subjects)) texts
      (classicist-arabic--choose
       "Subject: "
       (cons (cons (format "All (%d works)" (length texts)) texts)
             (mapcar (pcase-lambda (`(,subject . ,those))
                       (cons (format "%s (%d)" subject (length those)) those))
                     subjects))))))

(defun classicist-arabic--ask ()
  "An Arabic text: the corpus is asked for, the author, the work, the version.
The last only where the work has several."
  (let* ((by-author (seq-sort-by
                     (lambda (group) (classicist-arabic--author-key (car group)))
                     #'string<
                     (seq-group-by (lambda (text) (plist-get text :author))
                                   (classicist-arabic--ask-corpus))))
         (texts (classicist-arabic--choose "Author: " by-author))
         (author (plist-get (car texts) :author))
         (versions (classicist-arabic--choose
                    (format "%s, work: " author)
                    (mapcar
                     (lambda (group)
                       (let* ((text (cadr group))
                              (english (or (plist-get text :english) "")))
                         (cons (concat (plist-get text :title)
                                       (unless (or (string-empty-p english)
                                                   (equal english (plist-get
                                                                   text :title)))
                                         (format " (%s)" english)))
                               (cdr group))))
                     (seq-group-by (lambda (text) (plist-get text :work))
                                   texts)))))
    (classicist-arabic--choose
     (format "%s, version: " (plist-get (car versions) :title))
     (mapcar (lambda (text) (cons (classicist-arabic--describe text) text))
             versions))))

;;;###autoload
(defun classicist-arabic-open (text)
  "Open TEXT, an Arabic one, with its Greek beside it.
The corpus is asked for, the author, the work, and the version where it has
several.  Where the corpus has not the Greek, the Arabic is shown alone."
  (interactive
   (list (classicist-arabic--ask)))
  (let* ((greek (seq-find (lambda (o) (not (classicist-arabic--arabic-p o)))
                          (classicist-arabic--others text)))
         (arabic-buffer (classicist-arabic--buffer text))
         (first (if greek (classicist-arabic--buffer greek) arabic-buffer))
         (before (and (derived-mode-p 'classicist-arabic-text-mode)
                      (classicist-arabic--group))))
    (if (derived-mode-p 'classicist-arabic-text-mode)
        (switch-to-buffer first)
      (if (fboundp 'classicist-display-buffer)
          (classicist-display-buffer first :kind 'browser)
        (pop-to-buffer first)))
    (when greek
      (classicist-arabic--join first arabic-buffer)
      (when-let* ((window (get-buffer-window first)))
        (classicist-arabic--beside arabic-buffer window)
        (select-window window)
        (classicist-arabic--follow)))
    ;; THE TEXTS READ UNTIL NOW are closed where the new ones took their place.
    (dolist (buffer before)
      (when (and (buffer-live-p buffer)
                 (buffer-local-value 'classicist-arabic--text buffer)
                 (not (memq buffer (list first arabic-buffer)))
                 (not (get-buffer-window buffer t)))
        (kill-buffer buffer)))))

(defun classicist-arabic-other ()
  "Go to the same place in the other text, which is opened if it has to be."
  (interactive)
  (unless (classicist-arabic--linked-p classicist-arabic--other)
    (let ((other (car (classicist-arabic--others classicist-arabic--text))))
      (unless other
        (user-error "The corpus has no other text of this work"))
      (classicist-arabic--join (current-buffer)
                               (classicist-arabic--buffer other))))
  (let ((window (classicist-arabic--beside classicist-arabic--other
                                           (selected-window))))
    (unless (classicist-arabic--move window)
      (message "The browser does not show this passage"))
    (select-window window)
    (pulse-momentary-highlight-one-line (point))))

(defun classicist-arabic-version ()
  "Put another version of this work beside this one."
  (interactive)
  (let ((others (or (classicist-arabic--others classicist-arabic--text)
                    (user-error "The corpus has no other text of this work"))))
    (let ((buffer (classicist-arabic--buffer
                   (classicist-arabic--choose
                    "Beside it: "
                    (mapcar (lambda (text)
                              (cons (format "%s: %s"
                                            (if (classicist-arabic--arabic-p text)
                                                "Arabic" "Greek")
                                            (classicist-arabic--describe text))
                                    text))
                            others)))))
      (classicist-arabic--join (current-buffer) buffer)
      (classicist-arabic--move
       (classicist-arabic--beside buffer (selected-window))))))

;;;; Going about

(defun classicist-arabic-next (&optional n)
  "Go to where the next division begins, or the Nth."
  (interactive "p")
  (let* ((n (or n 1))
         (starts (seq-filter (lambda (place)
                               (string-match-p "\\`\\(?:division\\|heading\\) "
                                               (cadr place)))
                             classicist-arabic--places))
         (starts (delete-dups (mapcar #'car starts))))
    (unless starts (user-error "This text has no divisions"))
    (dotimes (_ (abs n))
      (goto-char (or (if (> n 0)
                         (seq-find (lambda (p) (> p (point))) starts)
                       (car (last (seq-filter (lambda (p) (< p (point)))
                                              starts))))
                     (user-error "No more divisions"))))
    (recenter 1)))

(defun classicist-arabic-previous (&optional n)
  "Go to where the division before begins, or the Nth before."
  (interactive "p")
  (classicist-arabic-next (- (or n 1))))

(defun classicist-arabic-goto (label)
  "Go to LABEL, a division, a chapter or a page of an edition."
  (interactive
   (list (completing-read "Go to: "
                          (delete-dups
                           (mapcar (lambda (place) (nth 2 place))
                                   classicist-arabic--places))
                          nil t)))
  (goto-char (car (or (seq-find (lambda (place) (equal label (nth 2 place)))
                                classicist-arabic--places)
                      (user-error "No such place"))))
  (recenter 1))

(defun classicist-arabic-about ()
  "Say what this text is: the edition, the translator, and the licence."
  (interactive)
  (let ((text classicist-arabic--text))
    (message "%s"
             (string-join
              (delq nil
                    (list (format "%s, %s" (plist-get text :author)
                                  (plist-get text :title))
                          (when-let* ((who (plist-get text :translator)))
                            (format "Translator: %s%s" who
                                    (if-let* ((date (plist-get text :date)))
                                        (format " (%s)" date) "")))
                          (plist-get text :source)
                          (format "%s, %s" (classicist-arabic--credit text)
                                  (plist-get text :licence))))
              "\n"))))

(defun classicist-arabic-word ()
  "Look up the word at point: Arabic in the Glossarium, Greek in the LSJ."
  (interactive)
  (let ((word (or (thing-at-point 'word t) (user-error "No word at point"))))
    (cond ((classicist-glossga--arabic-p word) (classicist-glossga-lookup word))
          ((fboundp 'classicist--parse-and-lookup)
           (classicist--parse-and-lookup word "greek"))
          (t (user-error "Looking a word up wants the feature `lexica'")))))

(defun classicist-arabic-click (event)
  "Look up the word that EVENT is a click on, and nothing beside a word.
Greek in the LSJ, and Arabic as `classicist-arabic-click-dictionary\=' says."
  (interactive "e" classicist-arabic-text-mode)
  (mouse-set-point event)
  ;; THE NUMBER OF A PAGE is not of the text.
  (when (and (get-text-property (point) 'classicist-arabic-at)
             (looking-at-p "[[:alpha:]\u064b-\u0652\u0670]"))
    (if (and (eq classicist-arabic-click-dictionary 'lane)
             (classicist-arabic--arabic-p classicist-arabic--text)
             (require 'classicist-lane nil t)
             (file-readable-p (expand-file-name "lane.db"
                                                (classicist-lane--directory))))
        (classicist-lane-here)
      (classicist-arabic-word))))

;;;; From the browser

(defconst classicist-arabic--probe 24
  "How many letters are looked for at a time.
Long enough to be one place in the corpus, and short enough that a word two
editions have otherwise spoils few of them.")

(defun classicist-arabic--letter-p (char)
  "Whether CHAR is a letter, as Python\='s `isalpha\=' has it."
  (memq (get-char-code-property char 'general-category) '(Lu Ll Lt Lm Lo)))

(defun classicist-arabic--letters (string)
  "STRING as its letters alone, as the database has them."
  (apply #'string
         (seq-filter #'classicist-arabic--letter-p
                     (classicist-glossga--greek-key string))))

(defun classicist-arabic--text-from-here (wanted)
  "Some WANTED characters of the browser\='s text from this line on.
The citations in the margin are not of the text, and only the text has the
property `cit\='."
  (save-excursion
    (goto-char (pos-bol))
    (let ((out "") (at (point)))
      (while (and at (< at (point-max)) (< (length out) wanted))
        (let ((next (next-single-property-change at 'cit nil (point-max))))
          (when (get-text-property at 'cit)
            (setq out (concat out (buffer-substring-no-properties at next))))
          (setq at next)))
      out)))

(defconst classicist-arabic--authors
  '(("0086" . "arist") ("0057" . "gal") ("0627" . "hipp")
    ("0732" . "alexaphrod") ("0541" . "psmenander"))
  "The TLG\='s number of an author, and how the corpus\='s names for him begin.")

(defun classicist-arabic--find (letters &optional author)
  "Where LETTERS are in the corpus\='s Greek, as (TEXT BLOCK OFFSET), or nil.
OFFSET counts the letters of the block.  The text is the one in which more of
the stretches are found, three being enough.  AUTHOR is the TLG\='s number of the
author, whose own text is taken before that of another who quotes it: Galen has
all the Aphorisms in his commentary on them."
  (let ((name (cdr (assoc author classicist-arabic--authors)))
        (found nil) (best nil) (at 0))
    (while (and (<= (+ at classicist-arabic--probe) (length letters))
                (< (length (cdr best)) 3))
      (pcase-dolist (`(,text ,block ,offset)
                     (classicist-arabic--select
                      (concat "SELECT text, block, instr(letters, ?1) FROM greek"
                              " WHERE instr(letters, ?1) > 0"
                              " AND text IN (SELECT id FROM text"
                              " WHERE name LIKE ?2)")
                      (substring letters at (+ at classicist-arabic--probe))
                      (if name (concat name "_%") "%")))
        (push (list text block (max 0 (- offset 1 at)))
              (alist-get text found)))
      ;; THE WHOLE OF A WORK comes before its parts in the corpus.
      (setq best (car (seq-sort-by #'length #'> (seq-sort-by #'car #'< found)))
            at (+ at classicist-arabic--probe)))
    (or (car (last (cdr best)))
        (and name (classicist-arabic--find letters)))))

;;;; The browser kept beside the Arabic

(defvar-local classicist-arabic--index nil
  "The Greek of this buffer by its letters, as (LETTERS . BLOCKS).
LETTERS is all of it, and BLOCKS a vector of (NUMBER LETTER POSITION), where
each block begins in LETTERS and in the buffer.")

(defun classicist-arabic--index (buffer)
  "The index of BUFFER, a Greek text, made where it is not there yet."
  (with-current-buffer buffer
    (or classicist-arabic--index
        (let ((rows (classicist-arabic--select
                     "SELECT block, letters FROM greek WHERE text = ? ORDER BY block"
                     (plist-get classicist-arabic--text :id)))
              (starts (make-hash-table))
              (at (point-min)) (letter 0) (blocks nil))
          (while (< at (point-max))
            (when-let* ((place (get-text-property at 'classicist-arabic-at)))
              (unless (gethash (car place) starts)
                (puthash (car place) at starts)))
            (setq at (next-single-property-change at 'classicist-arabic-at nil
                                                  (point-max))))
          (pcase-dolist (`(,n ,letters) rows)
            (when-let* ((position (gethash n starts)))
              (push (list n letter position) blocks))
            (setq letter (+ letter (length letters))))
          (setq classicist-arabic--index
                (cons (mapconcat #'cadr rows "") (vconcat (nreverse blocks))))))))

(defun classicist-arabic--last-before (vector value key)
  "The last element of VECTOR whose KEY is not above VALUE, or the first.
VECTOR is in the order of KEY."
  (let ((low 0) (high (length vector)))
    (while (< (1+ low) high)
      (let ((middle (/ (+ low high) 2)))
        (if (<= (funcall key (aref vector middle)) value)
            (setq low middle)
          (setq high middle))))
    (and (> (length vector) 0) (aref vector low))))

(defun classicist-arabic--text-letter-p (position)
  "Whether a letter of the text is at POSITION, a label being none of it."
  (and (get-text-property position 'classicist-arabic-at)
       (classicist-arabic--letter-p (char-after position))))

(defun classicist-arabic--letter-position (letter buffer)
  "Where the letter numbered LETTER of the Greek in BUFFER is."
  (let ((block (classicist-arabic--last-before
                (cdr (classicist-arabic--index buffer)) letter #'cadr)))
    (with-current-buffer buffer
      (let ((left (- letter (nth 1 block)))
            (at (nth 2 block)))
        (while (and (< at (point-max))
                    (or (> left 0) (not (classicist-arabic--text-letter-p at))))
          (when (classicist-arabic--text-letter-p at)
            (setq left (1- left)))
          (setq at (1+ at)))
        at))))

(defun classicist-arabic--letter-at (position buffer)
  "The number of the letter at or after POSITION of the Greek in BUFFER."
  (let* ((block (classicist-arabic--last-before
                 (cdr (classicist-arabic--index buffer)) position #'caddr))
         (letter (nth 1 block)))
    (with-current-buffer buffer
      (cl-loop for at from (nth 2 block) below (min position (point-max))
               when (classicist-arabic--text-letter-p at) do (cl-incf letter)))
    letter))

(defvar-local classicist-arabic--lines nil
  "The lines of this browser in the corpus\='s Greek, as (TICK GREEK . LINES).
LINES is a vector of (POSITION OWN LETTER) for each line found: where it begins
in the buffer, how many letters the browser has before it, and the number of its
first letter in the Greek.")

(defconst classicist-arabic--far 1500
  "How many letters beyond a line that was found a place is still reckoned.")

(defun classicist-arabic--own-lines ()
  "The lines of text in this browser, as (LETTERS . ((POSITION . OWN)...))."
  (save-excursion
    (goto-char (point-min))
    (let ((parts nil) (lines nil) (own 0))
      (while (not (eobp))
        (let* ((end (pos-eol))
               (from (if (get-text-property (point) 'cit) (point)
                       (next-single-property-change (point) 'cit nil end))))
          (when (< from end)
            (let ((letters (classicist-arabic--letters
                            (buffer-substring-no-properties from end))))
              (push (cons (point) own) lines)
              (push letters parts)
              (setq own (+ own (length letters))))))
        (forward-line 1))
      (cons (apply #'concat (nreverse parts)) (nreverse lines)))))

(defun classicist-arabic--locate (stretch text last)
  "Where STRETCH is in TEXT: soon after LAST, or where it is there only once."
  (or (and last
           (when-let* ((at (string-search stretch text last)))
             (and (< (- at last) (* 2 classicist-arabic--far)) at)))
      (when-let* ((at (string-search stretch text)))
        (and (not (string-search stretch text (1+ at))) at))))

(defun classicist-arabic--lines (browser)
  "The lines of BROWSER that are in the corpus\='s Greek, looked for once.
They are looked for again when the browser has shown more."
  (with-current-buffer browser
    (let ((tick (buffer-chars-modified-tick))
          (greek classicist-arabic--greek))
      (unless (and (eql tick (car classicist-arabic--lines))
                   (eq greek (cadr classicist-arabic--lines)))
        (let* ((text (car (classicist-arabic--index greek)))
               (own (classicist-arabic--own-lines))
               (size classicist-arabic--probe)
               (last nil) (found nil))
          (pcase-dolist (`(,position . ,start) (cdr own))
            ;; SOME WAY INTO THE LINE where its beginning is otherwise in the
            ;; other edition.
            (when-let* ((at (cl-loop
                             for into in '(0 8 16 24)
                             for from = (+ start into)
                             when (<= (+ from size) (length (car own)))
                             thereis (when-let*
                                         ((at (classicist-arabic--locate
                                               (substring (car own) from
                                                          (+ from size))
                                               text last)))
                                       (max 0 (- at into))))))
              (setq last at)
              (push (cons (list position start) at) found)))
          (setq classicist-arabic--lines
                (cons tick
                      (cons greek
                            (vconcat
                             (mapcar (lambda (pair)
                                       (append (car pair) (list (cdr pair))))
                                     (classicist-arabic--in-order
                                      (nreverse found)))))))))
      (cddr classicist-arabic--lines))))

(defun classicist-arabic--browser-letter (position browser)
  "The number in the corpus\='s Greek of the line at POSITION of BROWSER, or nil."
  (when-let* ((line (classicist-arabic--last-before
                     (classicist-arabic--lines browser) position #'car)))
    (with-current-buffer browser
      (let* ((first (car line))
             (bol (save-excursion (goto-char position) (pos-bol)))
             (between (length (classicist-arabic--letters
                               (classicist-arabic--text-between
                                (min first bol) (max first bol)))))
             (letter (+ (nth 2 line) (if (< bol first) (- between) between))))
        (and (< between classicist-arabic--far)
             (<= 0 letter
                 (length (car (classicist-arabic--index
                               classicist-arabic--greek))))
             letter)))))

(defun classicist-arabic--browser-position (letter browser)
  "Where BROWSER has the letter numbered LETTER of the corpus\='s Greek, or nil."
  (let* ((lines (classicist-arabic--lines browser))
         (line (classicist-arabic--last-before lines letter #'caddr)))
    (when line
      (with-current-buffer browser
        (let ((left (- letter (nth 2 line))) (at nil))
          (save-excursion
            (goto-char (car line))
            (when (>= left 0)
              (while (and (not at) (not (eobp)))
                (let* ((next (min (point-max) (1+ (pos-eol))))
                       (size (length (classicist-arabic--letters
                                      (classicist-arabic--text-between
                                       (point) next)))))
                  (if (< left size)
                      (setq at (point))
                    (setq left (- left size))
                    (goto-char next))))))
          (or at
              (progn (classicist-arabic--more letter line left) nil)))))))

(defvar-local classicist-arabic--asked nil
  "What the browser held when more of the text was last asked for.")

(defun classicist-arabic--more (letter line left)
  "Have this browser show more where LETTER is a little beyond what it shows.
LINE is the line nearest to it, and LEFT how far it is past the end, or below
none before the beginning.  The browser then goes to it."
  (let ((tick (buffer-chars-modified-tick))
        (process (get-buffer-process (current-buffer))))
    (when (and (< (abs (if (< left 0) (- letter (nth 2 line)) left))
                  (* 2 classicist-arabic--far))
               (process-live-p process)
               (not (eql tick classicist-arabic--asked)))
      (setq classicist-arabic--asked tick)
      (save-excursion
        (if (< left 0) (classicist-browser-backward)
          (classicist-browser-forward)))
      (run-with-timer 0.2 nil #'classicist-arabic--catch-up (current-buffer) 15))))

(defun classicist-arabic--catch-up (browser tries)
  "Move BROWSER to the selected text\='s place, once it shows more.
Diogenes takes its time to answer, and is waited for TRIES times."
  (when (and (buffer-live-p browser)
             (eq browser (buffer-local-value 'classicist-arabic--other
                                             (window-buffer))))
    (if (with-current-buffer browser
          (eql classicist-arabic--asked (buffer-chars-modified-tick)))
        (when (> tries 0)
          (run-with-timer 0.2 nil #'classicist-arabic--catch-up browser
                          (1- tries)))
      (with-current-buffer (window-buffer)
        (setq classicist-arabic--last nil)
        (classicist-arabic--follow)))))

(defun classicist-arabic--text-between (from to)
  "The browser\='s text between FROM and TO, without the citations."
  (let ((out nil))
    (while (< from to)
      (let ((next (next-single-property-change from 'cit nil to)))
        (when (get-text-property from 'cit)
          (push (buffer-substring-no-properties from next) out))
        (setq from next)))
    (apply #'concat (nreverse out))))

;;;###autoload
(defun classicist-arabic-here (&optional choose)
  "Show the Arabic translation of the passage in the browser, beside it.
The two then move together, as an Arabic text and the corpus\='s Greek do.
With a prefix argument CHOOSE, ask which version, where there are several."
  (interactive "P")
  (unless (derived-mode-p 'classicist-browser-mode)
    (user-error "This asks about a passage, in the browser"))
  (let* ((browser (current-buffer))
         (letters (classicist-arabic--letters
                   (classicist-arabic--text-from-here 600)))
         (found (or (classicist-arabic--find
                     letters (bound-and-true-p classicist--browser-author))
                    (user-error "The Graeco-Arabic corpus has not this passage")))
         (greek (car (classicist-arabic--texts "id = ?" (car found))))
         (versions (or (seq-filter #'classicist-arabic--arabic-p
                                   (classicist-arabic--others greek))
                       (user-error "The corpus has no Arabic of this work")))
         (shown (and (buffer-live-p classicist-arabic--other)
                     (plist-get (buffer-local-value 'classicist-arabic--text
                                                    classicist-arabic--other)
                                :id)))
         (arabic (if choose
                     (classicist-arabic--choose
                      "Version: "
                      (mapcar (lambda (text)
                                (cons (classicist-arabic--describe text) text))
                              versions))
                   ;; THE VERSION THAT IS THERE ALREADY stays.
                   (or (seq-find (lambda (text)
                                   (equal shown (plist-get text :id)))
                                 versions)
                       (car versions))))
         (one (classicist-arabic--buffer greek))
         (two (classicist-arabic--buffer arabic))
         (block (seq-find (lambda (b) (eql (car b) (nth 1 found)))
                          (cdr (classicist-arabic--index one))))
         (to (classicist-arabic--between
              (classicist-arabic--letter-position (+ (nth 1 block) (nth 2 found))
                                                  one)
              one two)))
    (setq classicist-arabic--greek one)
    (classicist-arabic--join browser two)
    (let ((window (classicist-arabic--beside two (selected-window))))
      (with-selected-window window
        (goto-char to)
        (recenter (/ (window-body-height) 3))
        (pulse-momentary-highlight-one-line (point)))
      (classicist-arabic--follow)
      (message "%s: %s, near %s" (plist-get arabic :title)
               (classicist-arabic--describe arabic)
               (with-current-buffer two
                 (or (nth 2 (or (classicist-arabic--place-at to "division")
                                (classicist-arabic--place-at to)))
                     "its beginning"))))))

;;;; Where it is reached from

;;;###autoload
(defun classicist-arabic-install ()
  "Offer the Arabic of a passage in the browser.
Nothing where the feature `arabic\=' is asleep."
  (when (and (classicist-feature-p 'arabic) classicist-arabic-browser-key
             (boundp 'classicist-browser-mode-map)
             ;; A KEY SOMETHING ELSE HAS IS LEFT TO IT.
             (memq (lookup-key classicist-browser-mode-map
                               (key-parse classicist-arabic-browser-key))
                   '(nil classicist-arabic-here)))
    (keymap-set classicist-browser-mode-map classicist-arabic-browser-key
                #'classicist-arabic-here)))

(defun classicist-arabic--add-to-diogenes-menu ()
  "Put the Arabic texts in Diogenes\=' menu, after the corpora to browse."
  (when (and (classicist-feature-p 'arabic)
             (get 'diogenes 'transient--prefix)
             (fboundp 'transient-append-suffix)
             (not (ignore-errors (transient-get-suffix 'diogenes "ba"))))
    (ignore-errors
      (transient-append-suffix 'diogenes "bm"
        '("ba" "Browse Arabic corpora" classicist-arabic-open)))))

(add-hook 'classicist-menu-defined-hook
          #'classicist-arabic--add-to-diogenes-menu)
(classicist-arabic--add-to-diogenes-menu)

(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-arabic-text-mode 'emacs)
  ;; THE BROWSER IS IN NORMAL STATE, where `q' would record a macro.  Without
  ;; Evil, or in its Emacs state, `classicist-arabic-pair-mode-map' does this.
  (dolist (state '(normal motion))
    (evil-define-minor-mode-key state 'classicist-arabic-pair-mode
                                "q" #'classicist-arabic-quit)))

;; AND SPACEMACS' OWN STATE for the buffers that are read and not written.
(with-eval-after-load 'evil-evilified-state
  (evil-define-minor-mode-key 'evilified 'classicist-arabic-pair-mode
                              "q" #'classicist-arabic-quit))

;; FROM THE AUTOLOADS, so that a browser opened from a note or a result has the
;; key: `classicist.el' need not have been loaded for that, and with a deferred
;; package it has not been.
;;;###autoload
(with-eval-after-load 'classicist-browser
  (classicist-arabic-install))

(provide 'classicist-arabic)
;;; classicist-arabic.el ends here
