;;; classicist-apparatus.el --- a critical apparatus beside the text -*- lexical-binding: t -*-

;; Author: vgs
;; Keywords: classics, philology
;; Package-Requires: ((emacs "28.1"))

;;; Commentary:

;; A critical apparatus shown beside a Diogenes browser, pasted out of a
;; printed edition.
;;
;; FOR AN APPARATUS A READER HAS ACCESS TO.  This package ships none and
;; names none: an apparatus is somebody's edition, usually in copyright, and
;; where a reader may read one is between them and whoever publishes it.
;; What this does is take a paste and make it usable -- parse the references,
;; file it by work, and show it beside the text.
;;
;; WHOSE APPARATUS IS NEVER LEFT TO BE GUESSED.  Bywater's Ethics, Ross's
;; Metaphysics and Burnet's Politicus use DIFFERENT SIGLA FOR DIFFERENT
;; MANUSCRIPTS -- `Kb Lb Mb G' in Bywater, `Ab E J Es' in Ross, `b T W' in
;; Burnet -- so a variant means nothing until a reader knows which edition
;; they are looking at.  Every store records the edition and the apparatus
;; separately (the text printed is not always whose apparatus it is), and the
;; bar's header says so on every screen.
;;
;; TWO CITATION GRAMMARS, because the editions write them differently:
;;
;;   BURNET AND THE OCT PLATO.  A Stephanus section and a line, the page given
;;   only when it changes:
;;
;;       c 8 διαναπαύσωμεν βT: ἀναπαύσομεν W
;;       d 4-6 hic reposuit Robinson
;;       269 a 7 καὶ-8 ἀκηκόαμεν Procl. Theol. Plat. v 25
;;
;;   BYWATER AND THE OCT ARISTOTLE.  A Bekker page and column fused to the
;;   line, then bare line numbers until the column changes, each with a stop:
;;
;;       1094a8. καὶ om. Kb Mb Asp.
;;       11. ante χαλινοποιικὴ add. ἡ Lb
;;       1094b4. λοιπαῖς om. Kb
;;
;; A LINE WITH NO REFERENCE BELONGS TO THE ONE ABOVE IT, in both: an editor
;; who has two notes on one line writes the reference once.  Those lines are
;; not failures to parse and are not reported as such.
;;
;; ARISTOTLE COMES A BOOK TO A FILE, which is why `classicist-apparatus-import'
;; asks for the book: the Nicomachean Ethics is ten files and nothing in their
;; text says which is which.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)

;; THE BASE'S OWN CHOOSERS, which is how a reader picks Plato from a list
;; rather than knowing that he is 0059.  `classicist--browse-database' uses
;; these two for `bg' and the import asks the same way, so the two flows feel
;; alike and neither invents a prompt of its own.
(declare-function diogenes--select-author-num "diogenes-user-interface"
                  (options &optional author-regex))
(declare-function diogenes--select-work-num "diogenes-user-interface"
                  (options author))
(declare-function diogenes--get-work-labels "diogenes-perl-interface"
                  (options author-and-work))
(defvar classicist-query-corpora)

(defgroup classicist-apparatus nil
  "A critical apparatus beside the text."
  :group 'classicist
  :prefix "classicist-apparatus-")

(defcustom classicist-apparatus-directory
  (expand-file-name "apparatus/" user-emacs-directory)
  "Where the apparatus of each work is kept, one file to a work.

AN `.eld' A WORK, named for the corpus, author and work -- so
`tlg0086-025.eld' is the Nicomachean Ethics -- which is how a browser finds
its apparatus without being told."
  :type 'directory)

(defcustom classicist-apparatus-strip
  '(("\u200e" . "")                     ; LEFT-TO-RIGHT MARK
    ("\u200f" . "")                     ; RIGHT-TO-LEFT MARK
    ("\u00a0" . " "))                   ; NO-BREAK SPACE
  "Characters taken out of a paste, as (FROM . TO).

WHAT A COPY OUT OF OXFORD SCHOLARLY EDITIONS CARRIES.  Every Greek word in
the paste is followed by U+200E LEFT-TO-RIGHT MARK -- twenty-two of them in a
nine-line sample -- which is invisible, survives into the file, and breaks
every comparison a reader might later make against the text.  It is an
artefact of the website's bidirectional markup and nothing to do with the
edition."
  :type '(alist :key-type string :value-type string))

;;;; ------------------------------------------------------------------
;;;; THE TWO GRAMMARS

(defconst classicist-apparatus--plato-re
  (rx bol
      (optional (group (= 3 (any "0-9")) (optional (any "0-9"))) (+ space))
      (group (any "a-e"))
      (* space)
      (group (+ (any "0-9")))
      (optional (* space) (any "-–—") (* space)
                (optional (group (any "a-e")) (* space))
                (group (+ (any "0-9"))))
      (+ space)
      (group (* nonl))
      eol)
  "Burnet's reference: an optional page, a section, a line, an optional range.")

(defconst classicist-apparatus--aristotle-re
  (rx bol
      (optional (group (= 4 (any "0-9")) (any "ab")))
      (group (+ (any "0-9")))
      "."
      (* space)
      (group (* nonl))
      eol)
  "Bywater's reference: an optional Bekker page and column, then a line.")

(defun classicist-apparatus--clean (text)
  "TEXT without the marks `classicist-apparatus-strip' names."
  (let ((out text))
    (pcase-dolist (`(,from . ,to) classicist-apparatus-strip)
      (setq out (replace-regexp-in-string (regexp-quote from) to out t t)))
    (string-trim out)))

(defun classicist-apparatus--parse-plato (lines)
  "Burnet's LINES as a list of entries.

THE PAGE IS CARRIED, an editor naming it only when it changes -- so `c 8'
after `269 a 7' is 269c8, and a parser that forgot would file half an
apparatus under no page at all."
  (let ((page nil) (last nil) (out nil))
    (dolist (line lines)
      (cond
       ((string-match classicist-apparatus--plato-re line)
        (when (match-string 1 line) (setq page (match-string 1 line)))
        (let* ((sec (match-string 2 line))
               (num (match-string 3 line))
               (to-sec (match-string 4 line))
               (to-num (match-string 5 line))
               (note (match-string 6 line))
               (cite (concat (or page "?") sec "." num))
               (entry (list :cite cite
                            :page page
                            :section sec
                            :line (string-to-number num)
                            :to (when to-num
                                  (concat (or page "?")
                                          (or to-sec sec) "." to-num))
                            :note note)))
          (push entry out)
          (setq last entry)))
       ;; A LINE WITH NO REFERENCE BELONGS TO THE ONE ABOVE, which is how an
       ;; editor writes a second note on the same line.
       ((and last (not (string-blank-p line)))
        (push (plist-put (copy-sequence last) :note line) out))))
    (nreverse out)))

(defun classicist-apparatus--parse-aristotle (lines)
  "Bywater's LINES as a list of entries.

THE BEKKER PAGE AND COLUMN ARE CARRIED, as the page is in Burnet: `11.'
after `1094a8.' is 1094a11."
  (let ((bekker nil) (last nil) (out nil))
    (dolist (line lines)
      (cond
       ((string-match classicist-apparatus--aristotle-re line)
        (when (match-string 1 line) (setq bekker (match-string 1 line)))
        (let* ((num (match-string 2 line))
               (note (match-string 3 line))
               (entry (list :cite (concat (or bekker "?") num)
                            :page bekker
                            :line (string-to-number num)
                            :to nil
                            :note note)))
          (push entry out)
          (setq last entry)))
       ((and last (not (string-blank-p line)))
        (push (plist-put (copy-sequence last) :note line) out))))
    (nreverse out)))

(defcustom classicist-apparatus-grammars
  '((plato . classicist-apparatus--parse-plato)
    (aristotle . classicist-apparatus--parse-aristotle))
  "How an edition writes its references, as (NAME . FUNCTION).

Add one for an edition that writes them another way; the function takes a
list of cleaned lines and returns a list of entry plists with at least
`:cite' and `:note'."
  :type '(alist :key-type symbol :value-type function))

(defun classicist-apparatus--guess-grammar (lines)
  "Which grammar LINES are written in, by looking at them.

BY THE FIRST LINE THAT HAS A REFERENCE AT ALL, since a paste may begin with a
continuation.  Bywater's stop after the line number is the tell: `1094a8.'
against Burnet's `c 8'."
  (catch 'found
    (dolist (line lines)
      (when (string-match classicist-apparatus--aristotle-re line)
        (throw 'found 'aristotle))
      (when (string-match classicist-apparatus--plato-re line)
        (throw 'found 'plato)))
    nil))

(defun classicist-apparatus-parse (text &optional grammar)
  "TEXT as a list of apparatus entries, in GRAMMAR or one guessed."
  (let* ((lines (mapcar #'classicist-apparatus--clean
                        (split-string (classicist-apparatus--clean text)
                                      "\n" t)))
         (grammar (or grammar (classicist-apparatus--guess-grammar lines)))
         (fn (cdr (assq grammar classicist-apparatus-grammars))))
    (unless fn
      (user-error "No grammar for %s" grammar))
    (cons grammar (funcall fn lines))))

;;;; ------------------------------------------------------------------
;;;; THE STORE

(defun classicist-apparatus--file (corpus author work)
  "Where CORPUS AUTHOR WORK's apparatus is kept."
  (expand-file-name (format "%s%s-%s.eld" corpus author work)
                    classicist-apparatus-directory))

(defun classicist-apparatus-read (corpus author work)
  "CORPUS AUTHOR WORK's apparatus, or nil."
  (let ((file (classicist-apparatus--file corpus author work)))
    (when (file-readable-p file)
      (with-temp-buffer
        (insert-file-contents file)
        (ignore-errors (read (current-buffer)))))))

(defun classicist-apparatus-write (corpus author work data)
  "Write DATA as CORPUS AUTHOR WORK's apparatus."
  (make-directory classicist-apparatus-directory t)
  (let ((file (classicist-apparatus--file corpus author work)))
    (with-temp-file file
      (let ((print-length nil) (print-level nil))
        (prin1 data (current-buffer))
        (insert "\n")))
    file))

;;;; ------------------------------------------------------------------
;;;; IMPORTING ONE

(defvar classicist-apparatus--pending nil
  "What `classicist-apparatus-import' is waiting to be given, as a plist.")

(defvar classicist-apparatus-import-mode-map
  (let ((m (make-sparse-keymap)))
    (keymap-set m "C-c C-c" #'classicist-apparatus-import-accept)
    (keymap-set m "C-c C-k" #'classicist-apparatus-import-cancel)
    m)
  "Keys for the buffer an apparatus is pasted into.")

(define-derived-mode classicist-apparatus-import-mode text-mode
  "Apparatus"
  "Paste an apparatus here, then `C-c C-c'.")

;;;###autoload
(defun classicist-apparatus-import (corpus author work book edition apparatus)
  "Paste an apparatus for CORPUS AUTHOR WORK, BOOK of it, into a buffer.

EDITION is the text printed and APPARATUS whose apparatus it is -- ASKED
SEPARATELY AND BOTH RECORDED, because they are not always the same hand and
because a reader looking at a variant must know whose sigla it uses.  `Kb Lb
Mb' is Bywater and `Ab E J' is Ross; the same letter means different
manuscripts in different editions, so an apparatus filed without its edition
is worse than none.

BOOK BECAUSE ARISTOTLE COMES A BOOK TO A FILE: the Nicomachean Ethics is ten
of them and nothing in their text says which is which.  Empty for a work that
is not divided, or whose paste covers the whole."
  (interactive (classicist-apparatus--ask))
  (let ((buffer (get-buffer-create "*apparatus*")))
    (with-current-buffer buffer
      (erase-buffer)
      (classicist-apparatus-import-mode)
      (setq classicist-apparatus--pending
            (list :corpus corpus :author author :work work
                  :book (unless (string-blank-p book) book)
                  :edition edition :apparatus apparatus))
      (setq header-line-format
            (format " %s %s:%s%s — %s · C-c C-c when pasted"
                    (upcase corpus) author work
                    (if (string-blank-p book) "" (concat " book " book))
                    apparatus)))
    (pop-to-buffer buffer)
    (message "Paste the apparatus, then C-c C-c")))

(defun classicist-apparatus--ask ()
  "Ask which work an apparatus is for, and whose it is.

CHOSEN FROM LISTS AND NOT TYPED.  A reader should not have to know that the
Nicomachean Ethics is `tlg 0086 025\='; the corpus comes from
`classicist-query-corpora\=' and the author and work from the base\='s own
choosers, which complete on the corpus\='s own names -- the same two the
browser uses for `bg\='.

THE BOOK IS ASKED LAST AND PLAINLY, because what counts as one differs: a
book of the Ethics, a Stephanus page of a dialogue, nothing at all for a
work that is not divided.  Where the corpus names the work\='s levels, the
outermost is offered as the prompt\='s hint, since that is what a book is."
  (let* ((corpus (cdr (assoc (completing-read
                              "Corpus: "
                              (mapcar #'car classicist-query-corpora)
                              nil t)
                             classicist-query-corpora)))
         (options (list :type corpus))
         (author (diogenes--select-author-num options))
         (work (diogenes--select-work-num options author))
         (labels (ignore-errors
                   (diogenes--get-work-labels options (list author work))))
         ;; THE OUTERMOST LEVEL IS WHAT A BOOK IS, where the corpus says: the
         ;; Ethics counts ("book" "Bekker page" "line") and a reader pasting
         ;; one file of ten is naming the first of those.
         (level (and labels (string-trim (car labels))))
         (book (read-string
                (if level
                    (format "Which %s (empty for the whole work): " level)
                  "Book (empty if none): ")))
         (edition (read-string "The text printed (e.g. Bywater 1894): "))
         (apparatus (read-string "Whose apparatus (e.g. Bywater): "
                                 (when (string-match "\\`\\([A-Z][a-z]+\\)"
                                                     edition)
                                   (match-string 1 edition)))))
    (list corpus author work book edition apparatus)))

(defun classicist-apparatus-import-cancel ()
  "Give up this paste."
  (interactive)
  (setq classicist-apparatus--pending nil)
  (quit-window t))

(defun classicist-apparatus-import-accept ()
  "Parse what is pasted here and add it to the work's store."
  (interactive)
  (unless classicist-apparatus--pending
    (user-error "Nothing was asked for; call classicist-apparatus-import"))
  (let* ((p classicist-apparatus--pending)
         (text (buffer-substring-no-properties (point-min) (point-max))))
    (when (string-blank-p text)
      (user-error "Nothing pasted"))
    (pcase-let* ((`(,grammar . ,entries) (classicist-apparatus-parse text))
                 (corpus (plist-get p :corpus))
                 (author (plist-get p :author))
                 (work (plist-get p :work))
                 (book (plist-get p :book))
                 (old (classicist-apparatus-read corpus author work))
                 ;; THE BOOKS KEPT APART, so a second paste adds a book
                 ;; rather than replacing the work -- ten imports make one
                 ;; Ethics, and the tenth must not lose the first nine.
                 (books (seq-remove
                         (lambda (b) (equal (plist-get b :book) book))
                         (plist-get old :books))))
      (unless entries
        (user-error "Nothing parsed -- is this an apparatus?"))
      (classicist-apparatus-write
       corpus author work
       (list :corpus corpus :author author :work work
             :edition (plist-get p :edition)
             :apparatus (plist-get p :apparatus)
             :grammar grammar
             :imported (format-time-string "%Y-%m-%d")
             :books (append books
                            (list (list :book book :entries entries)))))
      (setq classicist-apparatus--pending nil)
      (message "%d entries, read as %s, filed under %s"
               (length entries) grammar
               (file-name-nondirectory
                (classicist-apparatus--file corpus author work)))
      (quit-window t))))

(provide 'classicist-apparatus)

;;; classicist-apparatus.el ends here
