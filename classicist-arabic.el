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
;; FROM THE TLG, by the words.  The corpus does not give the lines by which an
;; author is cited, so the passage in the browser is looked for in its Greek by
;; its letters, a stretch at a time, editions differing here and there.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'classicist-groups)
(require 'classicist-glossga)

(declare-function classicist-display-buffer "classicist-windows" t t)
(declare-function classicist--parse-and-lookup "classicist-morphology" t)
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

(defun classicist-arabic--select (query &rest values)
  "The rows QUERY gives with VALUES, the database opened where it has to be."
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
        (setq classicist-arabic--connection
              (cons file (cons modified (sqlite-open file)))))
      (sqlite-select (cddr classicist-arabic--connection) query values))))

(defconst classicist-arabic--columns
  '(:id :name :work :language :kind :author :title :english :translator :date
    :edition :source :licence)
  "What a text is known by, in the order `classicist-arabic--texts\=' asks.")

(defun classicist-arabic--texts (&optional where &rest values)
  "The texts WHERE holds with VALUES, or all, as plists."
  (mapcar
   (lambda (row) (cl-mapcan #'list classicist-arabic--columns row))
   (apply #'classicist-arabic--select
          (concat "SELECT id, name, work, language, kind, author, title,"
                  " english, translator, date, edition, source, licence"
                  " FROM text " (and where (concat "WHERE " where))
                  " ORDER BY author, title, work, kind, name")
          values)))

(defun classicist-arabic--arabic-p (text)
  "Whether TEXT, a plist, is an Arabic one."
  (equal (plist-get text :language) "ar"))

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
                                 "Arabic original" "Greek"))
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
  (setq-local line-spacing 0.2)
  (setq header-line-format '(:eval (classicist-arabic--header)))
  (add-hook 'post-command-hook #'classicist-arabic--follow nil t))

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
         (place (classicist-arabic--place-at (point) "division")))
    (string-replace
     "%" "%%"
     (concat " " (propertize (or (plist-get text :author) "") 'face 'bold)
             ", " (plist-get text :title)
             (and place (concat "  " (propertize (nth 2 place) 'face 'bold)))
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
            (start (point)))
        (cl-flet ((write (to)
                    (insert (propertize (substring words done to)
                                        'classicist-arabic-at (cons n done)))
                    (setq done to)))
          (while (and marks (= n (caar marks)))
            (pcase-let ((`(,_ ,at ,sort ,value ,label) (pop marks)))
              (write at)
              (push (list (point) (concat sort " " value) label) places)
              (cond ((equal sort "division")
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
             (concat "A Digital Corpus for Graeco-Arabic Studies, "
                     (if (string-search "by-sa" (or (plist-get
                                                     classicist-arabic--text
                                                     :licence)
                                                    ""))
                         "CC BY-SA 4.0." "CC BY 4.0."))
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
  "Where POSITION of the buffer HERE is in the buffer THERE."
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
  "Show in WINDOW the place its text has for point, at the same height."
  (let* ((classicist-arabic--moving t)
         (to (classicist-arabic--there (point) (current-buffer)
                                       (window-buffer window)))
         (row (min (count-screen-lines (window-start) (point))
                   (1- (window-body-height window)))))
    (with-selected-window window
      (goto-char to)
      (recenter (max 0 (1- row))))))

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
      (with-selected-window window
        (display-buffer buffer '((display-buffer-in-direction
                                  display-buffer-pop-up-window)
                                 (direction . right)
                                 (inhibit-same-window . t))))))

(defun classicist-arabic--join (one two)
  "Have the buffers ONE and TWO be each other\='s other text."
  (pcase-dolist (`(,this . ,that) (list (cons one two) (cons two one)))
    (with-current-buffer this
      (setq classicist-arabic--other that
            classicist-arabic--last nil))))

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

(defun classicist-arabic--author-key (author)
  "What AUTHOR is put in order by: no marks, no article, and no `ps-\='.
So `ps-Aristotle\=' follows Aristotle, and al-Fārābī is under F."
  (let ((bare (classicist-glossga--bare (downcase (or author "")))))
    (concat (replace-regexp-in-string "\\`\\(?:[ʿʾ]\\|ps-\\|al-\\)+" "" bare)
            (and (string-prefix-p "ps-" bare) " ps"))))

(defun classicist-arabic--ask ()
  "An Arabic text: the author is asked for, the work, and then the version.
The last only where the work has several."
  (let* ((by-author (seq-sort-by
                     (lambda (group) (classicist-arabic--author-key (car group)))
                     #'string<
                     (seq-group-by (lambda (text) (plist-get text :author))
                                   (classicist-arabic--texts "language = 'ar'"))))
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
The author is asked for, then the work, and the version where it has several.
Where the corpus has not the Greek, the Arabic is shown alone."
  (interactive
   (list (classicist-arabic--ask)))
  (let* ((greek (seq-find (lambda (o) (not (classicist-arabic--arabic-p o)))
                          (classicist-arabic--others text)))
         (arabic-buffer (classicist-arabic--buffer text))
         (first (if greek (classicist-arabic--buffer greek) arabic-buffer)))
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
        (classicist-arabic--follow)))))

(defun classicist-arabic-other ()
  "Go to the same place in the other text, which is opened if it has to be."
  (interactive)
  (unless (buffer-live-p classicist-arabic--other)
    (let ((other (car (classicist-arabic--others classicist-arabic--text))))
      (unless other
        (user-error "The corpus has no other text of this work"))
      (classicist-arabic--join (current-buffer)
                               (classicist-arabic--buffer other))))
  (let ((window (classicist-arabic--beside classicist-arabic--other
                                           (selected-window))))
    (classicist-arabic--move window)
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
                               (string-prefix-p "division" (cadr place)))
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
  "Go to LABEL, a division or a page of an edition."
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
                          (format "A Digital Corpus for Graeco-Arabic Studies, %s"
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

(defun classicist-arabic--find (letters)
  "Where LETTERS are in the corpus\='s Greek, as (TEXT BLOCK OFFSET), or nil.
OFFSET counts the letters of the block.  An author is quoted by others, so the
text is the one in which more of the stretches are found, three being enough."
  (let ((found nil) (best nil) (at 0))
    (while (and (<= (+ at classicist-arabic--probe) (length letters))
                (< (length (cdr best)) 3))
      (pcase-dolist (`(,text ,block ,offset)
                     (classicist-arabic--select
                      (concat "SELECT text, block, instr(letters, ?1) FROM greek"
                              " WHERE instr(letters, ?1) > 0")
                      (substring letters at (+ at classicist-arabic--probe))))
        (push (list text block (max 0 (- offset 1 at)))
              (alist-get text found)))
      (setq best (car (seq-sort-by #'length #'> found))
            at (+ at classicist-arabic--probe)))
    (car (last (cdr best)))))

(defun classicist-arabic--goto-letter (block offset)
  "Go to the letter OFFSET of BLOCK, the labels in the text not counted."
  (goto-char (point-min))
  (while (and (not (eobp))
              (not (eql block (car (get-text-property
                                    (point) 'classicist-arabic-at)))))
    (goto-char (next-single-property-change (point) 'classicist-arabic-at nil
                                            (point-max))))
  (while (and (> offset 0) (not (eobp)))
    (when (and (get-text-property (point) 'classicist-arabic-at)
               (classicist-arabic--letter-p (char-after)))
      (setq offset (1- offset)))
    (forward-char 1)))

;;;###autoload
(defun classicist-arabic-here ()
  "Show the Arabic translation of the passage in the browser, beside it.
The line at point and those after it are looked for in the Greek the corpus has.
`classicist-arabic-other\=' in the Arabic then goes to that Greek."
  (interactive)
  (unless (derived-mode-p 'classicist-browser-mode)
    (user-error "This asks about a passage, in the browser"))
  (let* ((letters (classicist-arabic--letters
                   (classicist-arabic--text-from-here 600)))
         (found (or (classicist-arabic--find letters)
                    (user-error "The Graeco-Arabic corpus has not this passage")))
         (greek (car (classicist-arabic--texts "id = ?" (car found))))
         (arabic (or (seq-find #'classicist-arabic--arabic-p
                               (classicist-arabic--others greek))
                     (user-error "The corpus has no Arabic of this work")))
         (one (classicist-arabic--buffer greek))
         (two (classicist-arabic--buffer arabic))
         (to nil))
    (classicist-arabic--join one two)
    (with-current-buffer one
      (classicist-arabic--goto-letter (nth 1 found) (nth 2 found))
      (setq to (classicist-arabic--there (point) one two)))
    (let ((window (classicist-arabic--beside two (selected-window))))
      (with-selected-window window
        (goto-char to)
        (recenter (/ (window-body-height) 3))
        (pulse-momentary-highlight-one-line (point)))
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
        '("ba" "Browse an Arabic translation beside its Greek"
          classicist-arabic-open)))))

(add-hook 'classicist-menu-defined-hook
          #'classicist-arabic--add-to-diogenes-menu)
(classicist-arabic--add-to-diogenes-menu)

(with-eval-after-load 'evil
  (evil-set-initial-state 'classicist-arabic-text-mode 'emacs))

(with-eval-after-load 'classicist-browser
  (classicist-arabic-install))

(provide 'classicist-arabic)
;;; classicist-arabic.el ends here
