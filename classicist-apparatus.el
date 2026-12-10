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
;;
;; THE BAR, `classicist-apparatus-bar' (`C-c v v' in a browser with the
;; `apparatus' feature awake), shows the entries for the lines on the screen
;; and follows the text as it scrolls and pages.  Its window is the kind
;; `apparatus', placed by `classicist-apparatus-display-action' unless
;; `classicist-display-actions' names one.  `C-c v i' imports, taking the work
;; from the browser it is pressed in.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'text-property-search)   ; finding a line in the browser
;; JSON.EL AND NOT THE NATIVE PARSER, which exists only where Emacs was built
;; with it -- certain in 30, not in every 28 or 29.  The typo answers are a
;; few lines; speed is beside the point.
(require 'json)
;; THE ROOT GROUP, so `classicist-apparatus' is not an orphan in Customize
;; when this file is the first of the suite's to load.
(require 'classicist-groups)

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

;; THE BROWSER AND THE WINDOWS LAYER, both asked `fboundp' first.  The bar
;; reads a browser buffer and places a window, and wants neither file loaded
;; to be compiled or to import.
(declare-function classicist-browser-reference "classicist-citation" ())
(declare-function classicist--browser-format-citation "classicist-citation"
                  (citation))
(defvar classicist--browser-corpus)
(defvar classicist--browser-author)
(defvar classicist--browser-work)
(defvar classicist--browser-labels)
(declare-function classicist-citation-to-string "classicist-citation"
                  (citation &optional labels))
(declare-function classicist-display-buffer "classicist-windows" t t)
(declare-function classicist-citation-to-key "classicist-citation" (citation))
(declare-function diogenes--start-perl "diogenes-perl-interface" t t)
(declare-function diogenes--browse-interactively-script
                  "diogenes-perl-interface" (options passage))
(defvar classicist-display-actions)
(defvar classicist-role-modes)
(defvar classicist-browser-mode-map)

(defgroup classicist-apparatus nil
  "A critical apparatus beside the text."
  :group 'classicist
  :prefix "classicist-apparatus-")

(defcustom classicist-apparatus-directory
  (let ((old (expand-file-name "apparatus/" user-emacs-directory)))
    (if (file-directory-p old)
        old
      (expand-file-name "classicist/apparatus/"
                        (or (getenv "XDG_DATA_HOME") "~/.local/share/"))))
  "Where the apparatus of each work is kept, one file to a work.

AN `.eld' A WORK, named for the corpus, author and work -- so
`tlg0059-008.eld' is Plato\\='s Statesman -- which is how a browser finds
its apparatus without being told.

NOT UNDER `user-emacs-directory\\=', which Doom points at its own cache:
an apparatus pasted or imported by hand was kept where Doom is happy to
delete.  So `classicist/apparatus/\\=' in the data directory, `XDG_DATA_HOME\\='
or `~/.local/share/\\=' -- and the old place where one already exists, so
that nobody\\='s apparatus goes missing from view.  Not in a configuration
directory either, which is often a public repository, and an apparatus is
somebody\\='s edition."
  :type 'directory
  :group 'classicist-apparatus)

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
  :type '(alist :key-type string :value-type string)
  :group 'classicist-apparatus)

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
  :type '(alist :key-type symbol :value-type function)
  :group 'classicist-apparatus)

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

(defun classicist-apparatus--edition-slug (label)
  "LABEL, `Jaeger 1957\\=', as part of a file name: `jaeger-1957\\='."
  (string-trim (downcase (replace-regexp-in-string "[^[:alnum:]]+" "-" label))
               "-+" "-+"))

(defun classicist-apparatus--file (corpus author work &optional edition)
  "Where CORPUS AUTHOR WORK\\='s apparatus is kept.

EDITION, a label as `Jaeger 1957\\=', names ANOTHER EDITION\\='S STORE,
beside the work\\='s own: `tlg0086-025@jaeger-1957.eld\\=' beside
`tlg0086-025.eld\\='.  The Metaphysics has Ross\\='s OCT and Jaeger\\='s, and
the two apparatus are kept apart, each merged, read against the text and
listed in errata as its own."
  (expand-file-name (format "%s%s-%s%s.eld" corpus author work
                            (if edition
                                (concat "@" (classicist-apparatus--edition-slug
                                             edition))
                              ""))
                    classicist-apparatus-directory))

(defun classicist-apparatus--edition-files (corpus author work)
  "Every store of CORPUS AUTHOR WORK: its own first, then other editions\\='."
  (let ((own (classicist-apparatus--file corpus author work))
        (others (and (file-directory-p classicist-apparatus-directory)
                     (directory-files
                      classicist-apparatus-directory t
                      (concat "\\`" (regexp-quote
                                      (format "%s%s-%s@" corpus author work))
                              ".+\\.eld\\'")))))
    (append (and (file-readable-p own) (list own))
            (sort others #'string<))))

(defun classicist-apparatus--read-file (file)
  "The store in FILE, or nil."
  (when (and file (file-readable-p file))
    (with-temp-buffer
      (insert-file-contents file)
      (ignore-errors (read (current-buffer))))))

(defun classicist-apparatus--write-file (file data)
  "Write DATA, a store, to FILE."
  (make-directory (file-name-directory file) t)
  (with-temp-file file
    (let ((print-length nil) (print-level nil))
      (prin1 (classicist-apparatus--plist-remove data :file) (current-buffer))
      (insert "\n")))
  file)

(defun classicist-apparatus--plist-remove (plist key)
  "PLIST without KEY."
  (let (out)
    (while plist
      (unless (eq (car plist) key)
        (setq out (cons (cadr plist) (cons (car plist) out))))
      (setq plist (cddr plist)))
    (nreverse out)))

(defun classicist-apparatus-read-all (corpus author work)
  "Every edition\\='s store of CORPUS AUTHOR WORK, the work\\='s own first.
Each has `:file\\=', where it was read from; it is not written back."
  (delq nil (mapcar (lambda (f)
                      (let ((store (classicist-apparatus--read-file f)))
                        (and store (append store (list :file f)))))
                    (classicist-apparatus--edition-files corpus author work))))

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
;;;; WHOSE IT IS, SHORTLY

(defun classicist-apparatus-short-name (text)
  "A name for TEXT short enough for a header line, or nil.

THE FIRST SURNAME, and `et al.' after it where there are more than two.  An
Oxford text names every editor in both fields -- `E. A. Duke, W. F. Hicken,
W. S. M. Nicoll, D. B. Robinson, and J. C. G. Strachan (eds), Oxford
Classical Texts: Platonis Opera, Vol. 1\\=' -- which is right in the store and
far too long on every screen, so this gives `Duke et al.\\='.

READ BEFORE THE FIRST PARENTHESIS OR COLON, those being where the names end
and the title begins.  A surname is the last capitalised word of a name that
is not an initial or a date, so `Bywater 1894\\=' is `Bywater\\='.  Nil where
nothing looks like one, and the caller shows TEXT instead."
  (when (and text (not (string-blank-p text)))
    (let* ((case-fold-search nil)
           (names (car (split-string text "[(:]")))
           (chunks (split-string names ",[[:space:]]*\\(?:and[[:space:]]+\\)?\\|[[:space:]]+\\(?:and\\|&\\)[[:space:]]+"
                                 t "[[:space:]]+"))
           (surnames
            (delq nil
                  (mapcar
                   (lambda (chunk)
                     (car (last (seq-filter
                                 (lambda (word)
                                   (string-match-p
                                    "\\`[[:upper:]][[:alpha:]'’-]*[[:lower:]][[:alpha:]'’-]*\\'" word))
                                 (split-string chunk "[[:space:]]+" t)))))
                   chunks))))
      (pcase (length surnames)
        (0 nil)
        (1 (car surnames))
        (2 (format "%s and %s" (car surnames) (cadr surnames)))
        (_ (format "%s et al." (car surnames)))))))

(defun classicist-apparatus--whose (store)
  "Whose apparatus STORE is, for a header: `:short\\=', or one derived.

THE APPARATUS AND NOT THE TEXT.  The sigla are the apparatus\\=' editor\\='s,
and that is what a reader of a variant needs to know; the text\\='s editor is
in the header\\='s help echo, a name derived from a title being too likely to
come out as `Bywater and Nicomachea\\=' to print on every screen."
  (let ((apparatus (plist-get store :apparatus)))
    (or (plist-get store :short)
        (classicist-apparatus-short-name apparatus)
        apparatus
        "an unnamed apparatus")))

;;;; ------------------------------------------------------------------
;;;; THE BAR'S STATE, here because the import reads it too

(defvar-local classicist-apparatus--bar nil
  "In a browser: the bar that follows it.")

(defvar-local classicist-apparatus--source nil
  "In a bar: the browser it follows.")

(defvar-local classicist-apparatus--store nil
  "In a bar: the store it shows, as read.")

(defvar-local classicist-apparatus--items-cache nil
  "In a bar: `classicist-apparatus--items\\=' of the store, made once.")

(defvar-local classicist-apparatus--stores nil
  "In a bar: every edition\\='s store of its work, the work\\='s own first.
`classicist-apparatus--store\\=' is the one being shown.")

(defvar-local classicist-apparatus--tab nil
  "In a bar: which of the store\\='s kinds of note it shows.
Nil for the apparatus; otherwise (KIND . AUTHOR) of one of its `:layers\\=' --
an editor\\='s commentary, the scholarship OSEO points to, a dictionary.")

(defvar-local classicist-apparatus--marks nil
  "In a browser: the overlays marking lines that have entries.")

(defvar-local classicist-apparatus--labels nil
  "In a bar: what the browser calls its work\\='s levels, for the header.")

;;;; ------------------------------------------------------------------
;;;; IMPORTING ONE

(defun classicist-apparatus--corpora ()
  "The corpora to choose from, as (LABEL . CORPUS).

THE QUERY BUILDER\\='S LIST WHERE IT IS LOADED, and the same list written out
where it is not.  `classicist-query-corpora\\=' is defined in a file of a
thousand lines that the import has no other use for, and naming it unloaded
was a void variable the first time anyone imported anything."
  (if (bound-and-true-p classicist-query-corpora)
      classicist-query-corpora
    '(("the TLG -- Greek literature" . "tlg")
      ("the PHI -- Latin literature" . "phi")
      ("the documentary papyri" . "ddp")
      ("the classical inscriptions" . "ins")
      ("the Christian inscriptions" . "chr")
      ("the Coptic texts" . "cop")
      ("the miscellaneous PHI texts" . "misc"))))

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
(defun classicist-apparatus-import (corpus author work book edition apparatus
                                           &optional short)
  "Paste an apparatus for CORPUS AUTHOR WORK, BOOK of it, into a buffer.

EDITION is the text printed and APPARATUS whose apparatus it is -- ASKED
SEPARATELY AND BOTH RECORDED, because they are not always the same hand and
because a reader looking at a variant must know whose sigla it uses.  `Kb Lb
Mb' is Bywater and `Ab E J' is Ross; the same letter means different
manuscripts in different editions, so an apparatus filed without its edition
is worse than none.

SHORT is what the bar's header calls it, nil to derive one from APPARATUS --
see `classicist-apparatus-short-name'.

BOOK BECAUSE ARISTOTLE COMES A BOOK TO A FILE: the Nicomachean Ethics is ten
of them and nothing in their text says which is which.  Empty for a work that
is not divided, or whose paste covers the whole.

FROM A BROWSER, THE WORK IN IT.  The corpus, author and work are taken from
the text being read and only the book and the editions are asked; a prefix
argument asks for the work as well."
  (interactive (classicist-apparatus--ask current-prefix-arg))
  (let ((buffer (get-buffer-create "*apparatus*")))
    (with-current-buffer buffer
      (erase-buffer)
      (classicist-apparatus-import-mode)
      (setq classicist-apparatus--pending
            (list :corpus corpus :author author :work work
                  :book (unless (string-blank-p book) book)
                  :edition edition :apparatus apparatus
                  :short (unless (or (null short) (string-blank-p short))
                           short)))
      (setq header-line-format
            (format " %s %s:%s%s — %s · C-c C-c when pasted"
                    (upcase corpus) author work
                    (if (string-blank-p book) "" (concat " book " book))
                    (or short apparatus))))
    (pop-to-buffer buffer)
    (message "Paste the apparatus, then C-c C-c")))

(defun classicist-apparatus--ask (&optional choose)
  "Ask which work an apparatus is for, and whose it is.

THE WORK IN HAND, FROM A BROWSER.  A reader importing an apparatus is usually
looking at the text it belongs to, and choosing that text again from three
lists is three questions with one answer.  CHOOSE non-nil asks anyway.

CHOSEN FROM LISTS AND NOT TYPED, otherwise.  A reader should not have to know
that the Nicomachean Ethics is `tlg 0086 010\\='; the corpus comes from
`classicist-apparatus--corpora\\=' and the author and work from the base\\='s
own choosers, which complete on the corpus\\='s own names -- the same two the
browser uses for `bg\\='.

THE BOOK IS ASKED PLAINLY, because what counts as one differs: a book of the
Ethics, a Stephanus page of a dialogue, nothing at all for a work that is not
divided.  Where the corpus names the work\\='s levels, the outermost is
offered as the prompt\\='s hint, since that is what a book is.

WHOSE APPARATUS DEFAULTS TO THE EDITION, the two being the same hand far more
often than not; and the short name to one derived from it."
  (let* ((here (and (not choose)
                    (classicist-apparatus--reference)))
         (corpora (classicist-apparatus--corpora))
         (corpus (if here
                     (plist-get here :corpus)
                   (cdr (assoc (completing-read "Corpus: "
                                                (mapcar #'car corpora)
                                                nil t)
                               corpora))))
         (options (list :type corpus))
         (author (if here
                     (plist-get here :author)
                   (diogenes--select-author-num options)))
         (work (if here
                   (plist-get here :work)
                 (diogenes--select-work-num options author)))
         (labels (or (and here (plist-get here :labels))
                     (ignore-errors
                       (diogenes--get-work-labels options
                                                  (list author work)))))
         ;; THE OUTERMOST LEVEL IS WHAT A BOOK IS, where the corpus says.  A
         ;; work of two levels -- a Bekker page and a line -- has no book
         ;; among them, and offering `Bekker page' as one would be wrong.
         (level (and labels (cddr labels) (string-trim (car labels))))
         (book (read-string
                (format "%s %s:%s -- %s"
                        (upcase corpus) author work
                        (if level
                            (format "which %s (empty for the whole work): "
                                    level)
                          "book (empty if none): "))))
         (edition (read-string "The text printed (e.g. Bywater 1894): "))
         (apparatus (read-string
                     (format "Whose apparatus (RET for %s): "
                             (truncate-string-to-width edition 30 nil nil t))
                     nil nil edition))
         (derived (classicist-apparatus-short-name apparatus))
         (short (read-string
                 (if derived
                     (format "Short name for the header (RET for %s): "
                             derived)
                   "Short name for the header: ")
                 nil nil derived)))
    (list corpus author work book edition apparatus short)))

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
             ;; KEPT FROM THE LAST IMPORT where this one gave none, a
             ;; reader who corrected it once not wanting to again.
             :short (or (plist-get p :short) (plist-get old :short))
             :grammar grammar
             :imported (format-time-string "%Y-%m-%d")
             :books (append books
                            (list (list :book book :entries entries)))))
      (setq classicist-apparatus--pending nil)
      (quit-window t)
      ;; THE HINT ONLY FOR BURNET, whose turns can be counted.  Bywater
      ;; without a page has lost his column too, and is not offered it.
      (let ((unpaged (if (eq grammar 'plato)
                         (length (car (classicist-apparatus--unpaged entries)))
                       0)))
        (message "%d entries, read as %s, filed under %s%s"
                 (length entries) grammar
                 (file-name-nondirectory
                  (classicist-apparatus--file corpus author work))
                 (if (> unpaged 0)
                     (format (substitute-command-keys
                              " -- %d name no page: \\[classicist-apparatus-fill-pages]")
                             unpaged)
                   "")))
      (classicist-apparatus--revert-bars corpus author work))))

(defun classicist-apparatus--revert-bars (corpus author work)
  "Redraw every bar showing CORPUS AUTHOR WORK from its store.
A bar reads the store when it opens, and would otherwise go on showing what
was there before an import or a correction."
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (when (and (derived-mode-p 'classicist-apparatus-mode)
                 (equal (plist-get classicist-apparatus--store :corpus) corpus)
                 (equal (plist-get classicist-apparatus--store :author) author)
                 (equal (plist-get classicist-apparatus--store :work) work))
        (revert-buffer)))))

;;;; ------------------------------------------------------------------
;;;; PAGES THE PASTE LEFT OUT
;;
;; BURNET NAMES THE PAGE ONLY WHEN IT CHANGES, and a paste out of Oxford
;; Scholarly Editions can lose those names: the user's Statesman had 110
;; entries, from the head of the dialogue to `269 a 7', naming none.  They
;; were filed under `?', which matches nothing, so eleven pages had no
;; apparatus.
;;
;; THE ORDER SHOWS THE TURNS.  Within a page the references climb -- `c 8',
;; `d 2', `e 9' -- and a new page begins wherever they go back: `e 9' then
;; `b 5'.  So the pages can be counted, back from the first one named.
;;
;; BUT NOT TRUSTED UNCHECKED.  A page with no entries, or one whose first
;; entry comes after the last of the page before, turns without the letters
;; showing it, and the count comes out short.  So the reader is asked where
;; the run begins, and the count must land on the named page exactly.
;;
;; AND THE CHECK CAN BE FOOLED, which this said it could not.  It claimed
;; both ways of going wrong made the count short, so that they could not
;; cancel; but an edition that prints a page's notes out of order makes a
;; turn that is not there.  The Statesman's 259 prints four notes on d 4
;; before one on b 7, and that false turn cancelled the turn missed at 258:
;; the count landed exactly, and six notes went on the wrong page.  A saved
;; page, through `classicist-apparatus-import-oseo', needs none of this.

(defun classicist-apparatus--unpaged (entries)
  "The leading ENTRIES with no page, and the first that has one.
Returns (RUN . NAMED), NAMED nil where no entry names a page."
  (let ((run nil))
    (while (and entries (null (plist-get (car entries) :page)))
      (push (car entries) run)
      (setq entries (cdr entries)))
    (cons (nreverse run) (car entries))))

(defun classicist-apparatus--earlier-p (a b)
  "Whether entry A\\='s section and line come before entry B\\='s."
  (let ((sa (plist-get a :section))
        (sb (plist-get b :section)))
    (or (string< sa sb)
        (and (equal sa sb)
             (< (plist-get a :line) (plist-get b :line))))))

(defun classicist-apparatus--page-turns (run)
  "How many times RUN goes back in section or line: a new page at each.
Two notes on one line are not a turn, the second being no earlier."
  (let ((turns 0))
    (cl-loop for (a b) on run
             while b
             when (classicist-apparatus--earlier-p b a)
             do (cl-incf turns))
    turns))

(defun classicist-apparatus--fill-pages (entries start)
  "ENTRIES with their leading unpaged run given pages, counting from START.
Each entry filled is marked `:page-counted', so the store says which pages
were read and which were worked out.  The rest are returned untouched."
  (let ((page start)
        (previous nil)
        (out nil))
    (while (and entries (null (plist-get (car entries) :page)))
      (let* ((entry (car entries))
             (filled (copy-sequence entry)))
        (when (and previous (classicist-apparatus--earlier-p entry previous))
          (cl-incf page))
        (let ((name (number-to-string page))
              (to (plist-get entry :to)))
          (setq filled (plist-put filled :page name))
          (setq filled (plist-put filled :cite
                                  (format "%s%s.%d" name
                                          (plist-get entry :section)
                                          (plist-get entry :line))))
          (when (and to (string-prefix-p "?" to))
            (setq filled (plist-put filled :to (concat name (substring to 1)))))
          (setq filled (plist-put filled :page-counted t)))
        (push filled out)
        (setq previous entry
              entries (cdr entries))))
    (append (nreverse out) entries)))

;;;###autoload
(defun classicist-apparatus-fill-pages ()
  "Give the entries an apparatus paste left without a page their pages.

BY COUNTING THE TURNS and checking the count.  Within a page Burnet\\='s
references climb, and a new page begins where they go back; counted back from
the first page the paste names, that says where the unpaged run begins.

THE READER CONFIRMS THE BEGINNING, from the edition: the count is shown and
asked about.  Given another page instead, the turns from it must land exactly
on the page before the first one named -- or a page with no entries, or a
turn the letters do not show, has been missed, and nothing is changed.

From a browser or its bar.  The store is kept beside itself, as
`.before-pages\\=', before it is written.

A COUNT THAT LANDS CAN STILL BE WRONG: notes printed out of order make a
turn that is not there, and it can cancel one that is missed -- six notes
of the Statesman\\='s were misplaced so.  Where the edition can be saved from
Oxford Scholarly Editions, `classicist-apparatus-import-oseo\\=' files every
note by its own reference instead."
  (interactive)
  (let* ((reference (cond ((derived-mode-p 'classicist-apparatus-mode)
                           classicist-apparatus--store)
                          (t (classicist-apparatus--reference))))
         (corpus (plist-get reference :corpus))
         (author (plist-get reference :author))
         (work (plist-get reference :work))
         (store (and corpus (classicist-apparatus-read corpus author work)))
         (file (and corpus (classicist-apparatus--file corpus author work)))
         (filled 0))
    (unless store
      (user-error "Not in a browser or a bar with an apparatus to correct"))
    (unless (eq (plist-get store :grammar) 'plato)
      (user-error "Only Burnet's references are counted; this is read as %s"
                  (plist-get store :grammar)))
    (let ((books
           (mapcar
            (lambda (book)
              (pcase-let* ((entries (plist-get book :entries))
                           (`(,run . ,named)
                            (classicist-apparatus--unpaged entries)))
                (if (null run)
                    book
                  (unless named
                    (user-error "No entry names a page to count back from"))
                  (let* ((turns (classicist-apparatus--page-turns run))
                         (last-page (1- (string-to-number
                                         (plist-get named :page))))
                         (counted (- last-page turns))
                         (first (car run))
                         (start
                          (if (y-or-n-p
                               (format "%d entries before %s name no page.  \
Counted back, the first -- %s %d, %s -- is on %d.  Is it? "
                                       (length run) (plist-get named :cite)
                                       (plist-get first :section)
                                       (plist-get first :line)
                                       (truncate-string-to-width
                                        (or (plist-get first :note) "")
                                        30 nil nil t)
                                       counted))
                              counted
                            (read-number
                             (format "Which page is %s %d on? "
                                     (plist-get first :section)
                                     (plist-get first :line))))))
                    (unless (= (+ start turns) last-page)
                      (user-error "From %d the %d turns the references show \
reach %d, not %d -- a page with no entries, or a turn the letters do not \
show.  Nothing changed"
                                  start turns (+ start turns) last-page))
                    (setq filled (+ filled (length run)))
                    (plist-put (copy-sequence book) :entries
                               (classicist-apparatus--fill-pages
                                entries start))))))
            (plist-get store :books))))
      (if (= filled 0)
          (message "Every entry already names its page")
        (copy-file file (concat file ".before-pages") t)
        (classicist-apparatus-write corpus author work
                                    (plist-put (copy-sequence store)
                                               :books books))
        (classicist-apparatus--revert-bars corpus author work)
        (message "%d entries given their pages; the store as it was is %s"
                 filled (file-name-nondirectory
                         (concat file ".before-pages")))))))

;;;; ------------------------------------------------------------------
;;;; FROM A SAVED PAGE, AGAINST THE TLG
;;
;; A PASTE IS THE APPARATUS AS PRINTED, and that is not enough to place it.
;; Its references are in the apparatus' lineation -- the 1995 OCT's, for the
;; Statesman -- where the browser shows the TLG, Burnet's text of 1900; and
;; Burnet prints a page only when it changes, so a paste lost the names of
;; the Statesman's first eleven pages.  Counting them back went wrong in six
;; places: the edition itself prints notes out of order on 259.
;;
;; A PAGE SAVED OUT OF OXFORD SCHOLARLY EDITIONS ties every note to a
;; milestone carrying its full reference, and carries the OCT's text line by
;; line.  So `oseo-apparatus.py', beside this file, aligns that text with the
;; TLG's word by word, puts each note on the TLG line its lemma is on, reads
;; each note against what the TLG prints there, and records every place the
;; two texts differ.  This half fetches the TLG's text, through the browser's
;; own Perl channel, and runs it.

(defvar classicist-apparatus--here
  (file-name-directory (or load-file-name buffer-file-name default-directory))
  "Where this file was loaded from, and so where `oseo-apparatus.py\\=' is.")

(defcustom classicist-apparatus-oseo-script nil
  "Where `oseo-apparatus.py\\=' is, or nil to look beside this file."
  :type '(choice (const :tag "Beside classicist-apparatus.el" nil) file)
  :group 'classicist-apparatus)

(defcustom classicist-apparatus-others "cett."
  "What the lemma of a `]\\=' entry stands for, when it has to be written.

A NEGATIVE APPARATUS names only the witnesses that depart: `lemma] variant
W\\=', the lemma standing for every one not named.  Read against the TLG, a
variant the TLG prints comes first, and `the others\\=' no longer goes without
saying -- so it is written after the lemma.  `cett.\\=' is ceteri, the usual
word; `rell.\\=' and `codd. rell.\\=' are others in use."
  :type 'string
  :group 'classicist-apparatus)

(defconst classicist-apparatus--fetch-step 2000
  "How many lines to ask Perl for at a time, fetching a whole work.")

(defvar-local classicist-apparatus--fetch nil
  "In a fetching process\\='s buffer: what has come, and what to do with it.")

(defun classicist-apparatus--fetch-text (corpus author work done)
  "Fetch the whole text of CORPUS AUTHOR WORK, then call DONE with it.
DONE gets HEADER, the first header\\='s lines, and LINES, a list of
\\=(CIT . TEXT) in order.

THROUGH THE BROWSER\\='S OWN CHANNEL, which sends each line with its
citation as Lisp data -- the same data the browser draws and the bar reads.
`Nn\\=' asks for the next N lines; at the end of a work Perl answers with no
lines, and a header that differs from the first is the next work begun.  A
header that repeats the first is not taken for a new work: the browser\\='s
headers already misled the bar once."
  (let ((buffer (diogenes--start-perl
                 "apparatus-text"
                 (diogenes--browse-interactively-script (list :type corpus)
                                                        (list author work))
                 #'classicist-apparatus--fetch-filter nil t)))
    (with-current-buffer buffer
      (setq classicist-apparatus--fetch
            (list :pending "" :lines nil :header nil :first t :done done
                  :timer (run-with-timer
                          120 nil #'classicist-apparatus--fetch-give-up
                          buffer))))
    buffer))

(defun classicist-apparatus--fetch-filter (process string)
  "Read the Lisp forms in STRING from PROCESS, as many as are complete."
  (let ((buffer (process-buffer process)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (let ((state classicist-apparatus--fetch))
          (when state
            (plist-put state :pending (concat (plist-get state :pending)
                                              string))
            (catch 'incomplete
              (while (plist-get state :pending)
                (let* ((pending (plist-get state :pending))
                       (read (condition-case nil
                                 (read-from-string pending)
                               ((end-of-file invalid-read-syntax)
                                (throw 'incomplete nil)))))
                  (plist-put state :pending (substring pending (cdr read)))
                  (when (consp (car read))
                    (classicist-apparatus--fetch-form process state
                                                      (car read))))))))))))

(defun classicist-apparatus--fetch-form (process state form)
  "Take one FORM, (CIT HEADER . LINES), from PROCESS into STATE."
  (let ((header (nth 1 form))
        (lines (nthcdr 2 form)))
    (cond
     ((plist-get state :first)
      (plist-put state :first nil)
      (plist-put state :header header)
      (plist-put state :lines (reverse lines))
      (if lines
          (classicist-apparatus--fetch-more process)
        (classicist-apparatus--fetch-finish process state)))
     ((or (null lines)
          (and header (not (equal header (plist-get state :header)))))
      (classicist-apparatus--fetch-finish process state))
     (t
      (plist-put state :lines (append (reverse lines)
                                      (plist-get state :lines)))
      (message "Fetching the text: %d lines" (length (plist-get state :lines)))
      (classicist-apparatus--fetch-more process)))))

(defun classicist-apparatus--fetch-more (process)
  "Ask PROCESS for the next lines."
  (process-send-string process (format "%dn\n" classicist-apparatus--fetch-step)))

(defun classicist-apparatus--fetch-finish (process state)
  "Stop PROCESS and hand what STATE holds to its continuation, outside the filter."
  (let ((done (plist-get state :done))
        (header (plist-get state :header))
        (lines (nreverse (plist-get state :lines)))
        (buffer (process-buffer process)))
    ;; NOTHING MORE IS READ: the filter's loop stops at an empty pending,
    ;; and would otherwise go on to forms for a process deleted below.
    (plist-put state :pending nil)
    (when (timerp (plist-get state :timer))
      (cancel-timer (plist-get state :timer)))
    (with-current-buffer buffer (setq classicist-apparatus--fetch nil))
    (ignore-errors (process-send-string process "q\n"))
    (ignore-errors (delete-process process))
    (when (buffer-live-p buffer) (kill-buffer buffer))
    (run-at-time 0 nil done header lines)))

(defun classicist-apparatus--fetch-give-up (buffer)
  "Abandon a fetch in BUFFER that has said nothing for too long."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when classicist-apparatus--fetch
        (setq classicist-apparatus--fetch nil)
        (when-let* ((process (get-buffer-process buffer)))
          (ignore-errors (delete-process process)))
        (kill-buffer buffer)
        (message "Fetching the text timed out; nothing imported")))))

(defun classicist-apparatus--tlg-editor (header)
  "The TLG text\\='s editor, guessed from a browser HEADER\\='s lines.
The TLG names its edition `ed. J. Burnet\\='; nil where it does not say."
  (let ((text (if (listp header) (string-join header " ") (or header "")))
        (case-fold-search nil))
    (when (string-match "\\bed\\(?:d\\)?\\.\\s-*\\(?:[[:upper:]]\\.\\s-*\\)*\\([[:upper:]][[:alpha:]'’-]+\\)"
                        text)
      (match-string 1 text))))

;;;###autoload
(defun classicist-apparatus-import-oseo (page)
  "File an apparatus from PAGE, saved out of Oxford Scholarly Editions.

FROM A BROWSER ON THE WORK, whose whole text is fetched and the apparatus
aligned with it: each note goes to the line its lemma is on in the TLG, is
read against what the TLG prints there -- see `classicist-apparatus-against\\='
-- and every place the two texts differ is recorded.  The page is the
edition\\='s HTML, saved from the browser with \\=`Save Page As\\='.

A FOLDER OF PAGES, or one: OSEO gives some works a page a book, the Laws
eleven.  Every page in the folder is read, put in the work\\='s order and
shown; then the text is fetched once, the questions of all of them asked
together, and each page filed among the others.

FILES EACH PAGE among what the store has, replacing what it has on that
page\\='s Stephanus pages; the store is kept beside itself as
`.before-oseo\\=' first.  Asks for the TLG editor\\='s name, guessed from the
browser\\='s header, and for the apparatus\\=' short name."
  (interactive
   (list (read-file-name "Saved OSEO page, or a folder of them: " nil nil t nil
                         (lambda (f) (or (file-directory-p f)
                                         (string-match-p "\\.html?\\'" f))))))
  (let ((reference (classicist-apparatus--reference)))
    (unless reference
      (user-error "Not in a Diogenes browser on the work"))
    (let* ((corpus (plist-get reference :corpus))
           (author (plist-get reference :author))
           (work (plist-get reference :work))
           (script (or classicist-apparatus-oseo-script
                       (expand-file-name "oseo-apparatus.py"
                                         classicist-apparatus--here)))
           (old (classicist-apparatus-read corpus author work)))
      (unless (file-readable-p script)
        (user-error "No %s -- set `classicist-apparatus-oseo-script'" script))
      (unless (executable-find "python3")
        (user-error "No python3 to run %s" (file-name-nondirectory script)))
      (let ((pages (classicist-apparatus--pages-of script page corpus author
                                                   work)))
        (message "Fetching the text of %s %s:%s..." (upcase corpus) author work)
        (classicist-apparatus--fetch-text
         corpus author work
         (lambda (header lines)
           (classicist-apparatus--import-oseo-run
            (car pages) corpus author work script header lines old
            (cdr pages))))))))

(defun classicist-apparatus--describe-page (script page corpus author work)
  "What SCRIPT says PAGE is, as a plist: `:first\\=', `:last\\=',
`:first-key\\=', `:editors\\=', `:published\\=', `:lines\\=', `:notes\\='."
  (with-temp-buffer
    (let ((coding-system-for-read 'utf-8))
      (when (eq 0 (call-process "python3" nil (list t nil) nil script
                                (expand-file-name page)
                                "--corpus" corpus "--author" author
                                "--work" work "--describe"))
        (goto-char (point-min))
        (classicist-apparatus--json-read)))))

(defun classicist-apparatus--key< (a b)
  "Whether `:first-key\\=' A comes before B: page, then section, then line."
  (let ((ka (plist-get a :first-key)) (kb (plist-get b :first-key)))
    (cond ((null ka) nil)
          ((null kb) t)
          (t (catch 'done
               (while (and ka kb)
                 (let ((x (car ka)) (y (car kb)))
                   (unless (equal x y)
                     (throw 'done (if (and (numberp x) (numberp y))
                                      (< x y)
                                    (string< (format "%s" x)
                                             (format "%s" y))))))
                 (setq ka (cdr ka) kb (cdr kb)))
               nil)))))

(defun classicist-apparatus--pages-of (script target corpus author work)
  "The OSEO pages TARGET names, as (PAGES . SIGLA-PAGES).

ITSELF, or every saved page in a folder and the folders in it: the
Eudemian Ethics comes as a folder a book and a page a chapter.  The pages
go in the work\\='s order by their first line -- OSEO names the Laws\\='
pages `A\\=', `Β\\=', `1Β\\=', which sort as nothing.  A SIGLA page, which
has a list of witnesses and no lines, is the edition\\='s sigla and is given
to every run.  Pages with neither are left out and named.  The reader is
shown the set -- how many, from where to where, whose -- and confirms;
mixed editions are pointed out."
  (if (not (file-directory-p target))
      (list (list target))
    (let* ((files (directory-files-recursively target "\\.html?\\'"))
           (described (delq nil (mapcar
                                 (lambda (f)
                                   (classicist-apparatus--describe-page
                                    script f corpus author work))
                                 files)))
           (good (seq-filter (lambda (d) (and (plist-get d :first)
                                              (or (> (or (plist-get d :notes)
                                                         0)
                                                     0)
                                                  (plist-get d :kinds))))
                             described))
           (sigla (seq-filter (lambda (d) (plist-get d :sigla)) described))
           (bad (seq-remove (lambda (f)
                              (seq-find (lambda (d)
                                          (equal (expand-file-name
                                                  (plist-get d :page))
                                                 (expand-file-name f)))
                                        (append good sigla)))
                            files))
           (sorted (sort good #'classicist-apparatus--key<))
           (editions (delete-dups
                      (mapcar (lambda (d)
                                (format "%s %s"
                                        (or (plist-get d :editors) "?")
                                        (or (plist-get d :published) "")))
                              sorted))))
      (unless sorted
        (user-error "No saved OSEO page with notes in %s" target))
      (unless (y-or-n-p
               (format "%d pages, %s to %s, %s%s%s%s: import them all? "
                       (length sorted)
                       (plist-get (car sorted) :first)
                       (plist-get (car (last sorted)) :last)
                       (string-trim (car editions))
                       (if (cdr editions)
                           (format " -- AND %d OTHER EDITIONS"
                                   (1- (length editions)))
                         "")
                       (if sigla
                           (format ", sigla from %s"
                                   (mapconcat (lambda (d)
                                                (file-name-nondirectory
                                                 (plist-get d :page)))
                                              sigla ", "))
                         "")
                       (if bad
                           (format " (left out: %s)"
                                   (mapconcat #'file-name-nondirectory bad
                                              ", "))
                         "")))
        (user-error "Nothing imported"))
      (cons (mapcar (lambda (d) (plist-get d :page)) sorted)
            (mapcar (lambda (d) (plist-get d :page)) sigla)))))

(declare-function diogenes--perseus-path "classicist" ())

(defun classicist-apparatus--forms-file ()
  "Diogenes\\=' list of Greek forms, `greek-analyses.txt\\=', or nil."
  (when (fboundp 'diogenes--perseus-path)
    (let ((file (ignore-errors
                  (file-name-concat (diogenes--perseus-path)
                                    "greek-analyses.txt"))))
      (and file (file-readable-p file) file))))

(defun classicist-apparatus--corrections-file (corpus author work)
  "Where the reader\\='s answers about typos in a work\\='s text are kept.
Beside the work\\='s store, so that an import does not ask twice."
  (concat (file-name-sans-extension
           (classicist-apparatus--file corpus author work))
          ".corrections.json"))

(defun classicist-apparatus--json-read ()
  "The JSON at point, objects as plists and arrays as lists, or nil."
  (let ((json-object-type 'plist)
        (json-array-type 'list)
        (json-key-type 'keyword)
        (json-null nil)
        (json-false nil))
    (ignore-errors (json-read))))

(defun classicist-apparatus--read-json-file (file)
  "FILE\\='s JSON as a list of plists, or nil."
  (when (file-readable-p file)
    (with-temp-buffer
      (insert-file-contents file)
      (goto-char (point-min))
      (classicist-apparatus--json-read))))

(defun classicist-apparatus--ask-typos (candidates)
  "Put CANDIDATES to the reader one by one; return the answers as plists.

EACH IS A WORD THE OCT\\='S TEXT PRINTS that no Greek form attested in
Diogenes\\=' list matches, where Burnet, or the OCT\\='s own note, prints one a
letter or two away.  The text of an edition should have no typos; the
apparatus may report a manuscript\\='s nonsense, and is not asked about.

y corrects to the suggestion, e to a spelling typed, n keeps the word as
printed -- each recorded, and not asked again.  s skips this one and q stops
asking: neither is recorded, and the next import asks again.

OR A NOTE THAT MAY BE ANOTHER WORK\\='S, with no word near its line: y
leaves it out and n keeps it, both recorded.  m moves it to the line it is
about, typed -- OSEO files some notes under the wrong line -- with the
line of that number in the page\\='s other column offered where the note\\='s
words are there.  e corrects the note itself, where OSEO\\='s copy of the
apparatus has a typo, and it is read as corrected from then on.

OR A NOTE WHOSE LEMMA THE PAGE LOST, opening with its sigla: the lemma is
typed in, and the note is filed and read with it.  RET leaves it as it is."
  (let ((answers nil)
        (n 0)
        (total (length candidates)))
    (catch 'stop
      ;; A COLUMN'S NOTES FILED UNDER ANOTHER, asked first and once for the
      ;; batch: Ross's 1036a holds thirteen of 1036b's.  y saves a move for
      ;; each, n keeps each where it is, both recorded; c goes through them
      ;; one by one.
      (dolist (c candidates)
        (when (equal (plist-get c :kind) "column")
          (setq n (1+ n))
          (let* ((moves (plist-get c :notes))
                 (show (lambda (m)
                         (format "  %s  %s" (plist-get m :cite)
                                 (truncate-string-to-width
                                  (plist-get m :note) 44 nil nil "…")))))
            (pcase (read-char-choice
                    (format "%s (%d of %d): %d notes seem to be %s's, e.g.
%s
Move them to %s?
y move them  n leave them  c choose  s skip  q stop "
                            (plist-get c :from) n total (length moves)
                            (plist-get c :to)
                            (mapconcat show (seq-take moves 2) "\n")
                            (plist-get c :to))
                    '(?y ?n ?c ?s ?q))
              (?y (dolist (m moves)
                    (push (list :cite (plist-get m :cite)
                                :note (plist-get m :note)
                                :move (plist-get m :move))
                          answers)))
              (?n (dolist (m moves)
                    (push (list :cite (plist-get m :cite)
                                :note (plist-get m :note)
                                :exclude :json-false)
                          answers)))
              ;; CHOSEN ONE BY ONE: the batch is a guess, and part of it may
              ;; be right where it is.  Each answer is saved as if the note
              ;; had been asked about alone.
              (?c (let ((i 0))
                    (dolist (m moves)
                      (setq i (1+ i))
                      (pcase (read-char-choice
                              (format "%s (%d of %d in the batch)
  %s
Move it to %s?
y move  n keep  s skip  q stop "
                                      (plist-get m :cite) i (length moves)
                                      (truncate-string-to-width
                                       (plist-get m :note) 56 nil nil "…")
                                      (plist-get m :move))
                              '(?y ?n ?s ?q))
                        (?y (push (list :cite (plist-get m :cite)
                                        :note (plist-get m :note)
                                        :move (plist-get m :move))
                                  answers))
                        (?n (push (list :cite (plist-get m :cite)
                                        :note (plist-get m :note)
                                        :exclude :json-false)
                                  answers))
                        (?s nil)
                        (?q (throw 'stop nil))))))
              (?s nil)
              (?q (throw 'stop nil))))))
      (setq candidates (seq-remove (lambda (c)
                                     (equal (plist-get c :kind) "column"))
                                   candidates))
      (dolist (c candidates)
        (setq n (1+ n))
        ;; A STRAY NOTE, which is a different question: whether the note is
        ;; this work's at all.  OSEO files a volume's notes by Stephanus
        ;; reference, and two dialogues can share a page.
        (if (equal (plist-get c :kind) "lemma")
            ;; A LOST LEMMA, asked FOR: the page prints `βTW: εἶναι Ast'
            ;; where the edition has `δεῖν βTW: ...', and only the reader can
            ;; give the word.  RET leaves the note as printed, recorded.
            (let ((typed (string-trim
                          (read-string
                           (format "%s (%d of %d): the page has lost this \
note's lemma:
  %s
The lemma (RET leaves the note as it is, q stops asking): "
                                   (plist-get c :cite) n total
                                   (plist-get c :note))))))
              (if (equal typed "q")
                  (throw 'stop nil)
                (push (list :cite (plist-get c :cite) :note (plist-get c :note)
                            :lemma typed)
                      answers)))
        (if (equal (plist-get c :kind) "stray")
            (let ((there (plist-get c :elsewhere)))
              (pcase (read-char-choice
                      ;; SHORT LINES, the note and the choices each on its
                      ;; own: a long first line is cut at the minibuffer's
                      ;; edge.  Another work's, or another column's.
                      (format "%s (%d of %d): no word of this note is near \
its line.
  %s
%sy leave out  n keep  m move  e edit  s skip  q stop "
                              (plist-get c :cite) n total
                              (plist-get c :note)
                              ;; ANOTHER COLUMN'S, perhaps: its words are on
                              ;; the line of that number there
                              (if there
                                  (format "Perhaps %s's line?\n" there)
                                "Another work's?\n"))
                      '(?y ?n ?m ?e ?s ?q))
                (?y (push (list :cite (plist-get c :cite)
                                :note (plist-get c :note) :exclude t)
                          answers))
                (?n (push (list :cite (plist-get c :cite)
                                :note (plist-get c :note) :exclude :json-false)
                          answers))
                ;; MOVED, OSEO having filed it under the wrong line: Ross's
                ;; `29 τι Ab' under 1036a29 is b29's.  The line typed, the
                ;; suggestion by default.
                (?m (let ((to (string-trim
                               (read-string
                                (format "%s's line, as 1036b29%s: "
                                        (plist-get c :cite)
                                        (if there (format " (RET for %s)" there)
                                          ""))
                                nil nil there))))
                      (unless (string-empty-p to)
                        (push (list :cite (plist-get c :cite)
                                    :note (plist-get c :note) :move to)
                              answers))))
                ;; EDITED, the apparatus having a typo in OSEO's copy:
                ;; `ὧς codd. Γ Al.: ὡς ci. Christ' is `ὧν codd. ...'.  The
                ;; note offered to correct; unchanged, nothing recorded.
                (?e (let ((fixed (string-trim
                                  (read-string "The note, corrected: "
                                               (plist-get c :note)))))
                      (unless (or (string-empty-p fixed)
                                  (equal fixed (plist-get c :note)))
                        (push (list :cite (plist-get c :cite)
                                    :note (plist-get c :note) :edit fixed)
                              answers))))
                (?s nil)
                (?q (throw 'stop nil))))
        (let* ((printed (plist-get c :printed))
               (suggest (plist-get c :suggest))
               (char (read-char-choice
                      ;; SHORT LINES: what is printed on one, the choices on
                      ;; another, so the minibuffer does not cut them
                      (format "%s (%d of %d): the OCT prints %s%s;
the TLG %s%s.
Correct to %s?
y yes  n keep  e edit  s skip  q stop "
                              (plist-get c :cite) n total printed
                              ;; WHY, where the word is not plain nonsense:
                              ;; a real word with a letter this text is
                              ;; known to confuse, or a word split or run
                              ;; into the next.
                              (pcase (plist-get c :why)
                                ("attested" ", a word, but with a letter \
this text confuses")
                                ("split" ", one word broken in two")
                                ("merged" ", two words run together")
                                (_ ""))
                              (plist-get c :tlg)
                              (if (plist-get c :lemma)
                                  (format "; its note %s" (plist-get c :lemma))
                                "")
                              suggest)
                      '(?y ?n ?e ?s ?q))))
          (pcase char
            (?y (push (list :cite (plist-get c :cite) :printed printed
                            :as suggest)
                      answers))
            (?e (push (list :cite (plist-get c :cite) :printed printed
                            :as (read-string (format "%s as: " printed)
                                             suggest))
                      answers))
            (?n (push (list :cite (plist-get c :cite) :printed printed
                            :as nil)
                      answers))
            (?s nil)
            (?q (throw 'stop nil))))))))
    (nreverse answers)))

(defun classicist-apparatus--cite-key (cite)
  "CITE, `624a.1\\=', as (PAGE SECTION LINE) for sorting; nil if it is not
a Stephanus reference."
  (when (and (stringp cite)
             (string-match "\\`\\([0-9]+\\)\\([a-e]\\)?\\.?\\([0-9]+\\)?" cite))
    (list (string-to-number (match-string 1 cite))
          (or (match-string 2 cite) "")
          (if (match-string 3 cite) (string-to-number (match-string 3 cite)) 0))))

(defun classicist-apparatus--cite< (a b)
  "Whether item A comes before item B, by their `:cite\\='."
  (let ((ka (classicist-apparatus--cite-key (plist-get a :cite)))
        (kb (classicist-apparatus--cite-key (plist-get b :cite))))
    (cond ((null ka) nil)
          ((null kb) t)
          ((/= (nth 0 ka) (nth 0 kb)) (< (nth 0 ka) (nth 0 kb)))
          ((not (string= (nth 1 ka) (nth 1 kb)))
           (string< (nth 1 ka) (nth 1 kb)))
          (t (< (nth 2 ka) (nth 2 kb))))))

(defun classicist-apparatus--merge-pages (old new)
  "NEW, a store made from one OSEO page, filed into OLD, the work\\='s store.

ONE PAGE OF SEVERAL: OSEO gives the Laws a page a book, and a store made
from Book 2 alone would put away Book 1.  What OLD has between NEW\\='s
first and last line, its `:span\\=' -- notes, departures, notes left out,
the other kinds of note -- is replaced by NEW\\='s, and the rest kept, in
order.

BETWEEN LINES, NOT PAGES: Metaphysics Δ begins at 1012b34, on the page Γ
ends on, and the Eudemian Ethics\\=' chapters share their Bekker pages.  A
store from before `:span\\=' says only its `:pages\\=', and is merged by them.

THE OTHER KINDS, layer by layer: a layer is matched by its kind and
author; one left with nothing is dropped.

NEW WHOLE where there is nothing to merge into: no OLD, an OLD that is not
an OSEO import, or a NEW that says neither its span nor its pages."
  (let ((span (plist-get new :span))
        (pages (plist-get new :pages)))
    (if (not (and old (or span pages) (eq (plist-get old :grammar) 'oseo)))
        new
      (let* ((lo (if span (list :cite (car span))
                   (list :cite (format "%d" (car pages)))))
             (hi (if span (list :cite (cadr span))
                   (list :cite (format "%de.99" (cadr pages)))))
             (outside (lambda (item)
                        (or (null (classicist-apparatus--cite-key
                                   (plist-get item :cite)))
                            (classicist-apparatus--cite< item lo)
                            (classicist-apparatus--cite< hi item))))
             (entries-of (lambda (store)
                           (apply #'append
                                  (mapcar (lambda (b) (plist-get b :entries))
                                          (plist-get store :books)))))
             (kept (lambda (olds news)
                     (sort (append (seq-filter outside olds)
                                   (copy-sequence news))
                           #'classicist-apparatus--cite<)))
             (same-layer (lambda (a b)
                           (and (equal (plist-get a :kind) (plist-get b :kind))
                                (equal (plist-get a :author)
                                       (plist-get b :author)))))
             (old-pages (plist-get old :pages))
             (old-span (plist-get old :span))
             (merged (copy-sequence new)))
        (setq merged
              (plist-put merged :books
                         (list (list :book nil
                                     :entries
                                     (funcall kept (funcall entries-of old)
                                              (funcall entries-of new))))))
        ;; THE OCT'S CHAPTERS as well, each by the line it begins on, so
        ;; that the store has every book's and not only the last page's
        (dolist (key '(:departures :left-out :chapters))
          (setq merged (plist-put merged key
                                  (funcall kept (plist-get old key)
                                           (plist-get new key)))))
        ;; THE OTHER KINDS: the new page's layers, each with what the old
        ;; layer of its kind and author had outside the span; then the old
        ;; layers the page has none of, with what they had outside it.
        (let* ((new-layers (plist-get new :layers))
               (layers
                (append
                 (mapcar (lambda (l)
                           (let ((o (seq-find (lambda (x)
                                                (funcall same-layer x l))
                                              (plist-get old :layers))))
                             (plist-put (copy-sequence l) :entries
                                        (funcall kept
                                                 (plist-get o :entries)
                                                 (plist-get l :entries)))))
                         new-layers)
                 (delq nil
                       (mapcar (lambda (o)
                                 (unless (seq-find (lambda (l)
                                                     (funcall same-layer o l))
                                                   new-layers)
                                   (let ((rest (seq-filter
                                                outside
                                                (plist-get o :entries))))
                                     (and rest
                                          (plist-put (copy-sequence o)
                                                     :entries rest)))))
                               (plist-get old :layers))))))
          (setq merged (plist-put merged :layers layers)))
        ;; THE SIGLA OF EVERY PAGE, the new page's meaning first
        (setq merged
              (plist-put merged :sigla
                         (append (plist-get new :sigla)
                                 (seq-remove (lambda (c)
                                               (assoc (car c)
                                                      (plist-get new :sigla)))
                                             (plist-get old :sigla)))))
        ;; WHAT THE STORE NOW COVERS, from first to last
        (when (and old-pages pages)
          (setq merged (plist-put merged :pages
                                  (list (min (car pages) (car old-pages))
                                        (max (cadr pages)
                                             (cadr old-pages))))))
        (when (and old-span span)
          (setq merged
                (plist-put merged :span
                           (list (if (classicist-apparatus--cite<
                                      (list :cite (car old-span)) lo)
                                     (car old-span) (car span))
                                 (if (classicist-apparatus--cite<
                                      hi (list :cite (cadr old-span)))
                                     (cadr old-span) (cadr span))))))
        merged))))

;; THE QUESTIONS ASKED, KEPT: the reader's answers, beside what was there.
(defun classicist-apparatus--save-answers (corrections answers)
  "Add ANSWERS to the answers in CORRECTIONS, a JSON file."
  (when answers
    ;; KEPT AS NULL, a word left as printed: json.el writes nil as null,
    ;; which the converter reads as `keep'.
    (let ((json-null nil)
          (coding-system-for-write 'utf-8))
      (with-temp-file corrections
        (insert (json-encode
                 (vconcat
                  (append (classicist-apparatus--read-json-file corrections)
                          answers))))))))

;;;; ------------------------------------------------------------------
;;;; THE ANSWERS, seen and changed

(defun classicist-apparatus--plist-keys (plist)
  "The keys of PLIST, in order."
  (let (out)
    (while plist
      (push (car plist) out)
      (setq plist (cddr plist)))
    (nreverse out)))

(defun classicist-apparatus--answer-line (answer)
  "ANSWER, a plist from a work\\='s corrections file, as one line to read and
edit: CITE | word: PRINTED | as AS, or CITE | note: NOTE | WHAT.

WHAT is `kept\\=', `left out\\=', `move LINE\\=', `lemma WORDS]\\=', `lemma
none\\=' (as printed) and `edit TEXT\\=', joined by `; \\=' -- `edit\\=' last,
being free text.  An answer of another shape is written as `json\\=' and its
JSON, and read back as it was."
  (let ((cite (plist-get answer :cite))
        (keys (classicist-apparatus--plist-keys answer)))
    (cond
     ((and (plist-get answer :printed)
           (cl-every (lambda (k) (memq k '(:cite :printed :as))) keys))
      (format "%s | word: %s | %s" cite (plist-get answer :printed)
              (if (plist-get answer :as)
                  (concat "as " (plist-get answer :as))
                "as printed")))
     ((and (plist-get answer :note)
           (cl-every (lambda (k) (memq k '(:cite :note :exclude :move :lemma
                                                 :edit)))
                     keys)
           (cl-some (lambda (k) (memq k '(:exclude :move :lemma :edit))) keys))
      (let (parts)
        (when (plist-member answer :exclude)
          (push (if (eq (plist-get answer :exclude) t) "left out" "kept")
                parts))
        (when (plist-get answer :move)
          (push (concat "move " (plist-get answer :move)) parts))
        (when (plist-member answer :lemma)
          (let ((lemma (or (plist-get answer :lemma) "")))
            (push (if (string-empty-p lemma) "lemma none"
                    (concat "lemma " lemma))
                  parts)))
        (when (plist-get answer :edit)
          (push (concat "edit " (plist-get answer :edit)) parts))
        (format "%s | note: %s | %s" cite (plist-get answer :note)
                (string-join (nreverse parts) "; "))))
     (t (format "%s | json %s" (or cite "?")
                (let ((json-null nil)) (json-encode answer)))))))

(defun classicist-apparatus--parse-answer-line (line)
  "LINE, as `classicist-apparatus--answer-line\\=' writes it, as a plist;
nil for a blank line or a `#\\=' comment.  Signals an error otherwise."
  (let ((l (string-trim line)))
    (cond
     ((or (string-empty-p l) (string-prefix-p "#" l)) nil)
     ((string-match "\\`\\([^ |]+\\) | json \\(.*\\)\\'" l)
      (let ((json-object-type 'plist) (json-array-type 'list))
        (json-read-from-string (match-string 2 l))))
     ((string-match "\\`\\([^ |]+\\) | word: \\(.*?\\) | as \\(.*\\)\\'" l)
      (let ((as (match-string 3 l)))
        (list :cite (match-string 1 l) :printed (match-string 2 l)
              :as (unless (equal as "printed") as))))
     ((string-match "\\`\\([^ |]+\\) | note: \\(.*?\\) | \\(.*\\)\\'" l)
      (let ((out (list :cite (match-string 1 l) :note (match-string 2 l)))
            (rest (match-string 3 l)))
        (while (not (string-empty-p rest))
          (let* ((edit (string-prefix-p "edit " rest))
                 (cut (and (not edit) (string-search "; " rest)))
                 (part (if (or edit (not cut)) rest (substring rest 0 cut))))
            (setq rest (if (or edit (not cut)) "" (substring rest (+ cut 2))))
            (cond
             ((equal part "kept") (setq out (plist-put out :exclude :json-false)))
             ((equal part "left out") (setq out (plist-put out :exclude t)))
             ((string-prefix-p "move " part)
              (setq out (plist-put out :move (string-trim (substring part 5)))))
             ((equal part "lemma none") (setq out (plist-put out :lemma "")))
             ((string-prefix-p "lemma " part)
              (setq out (plist-put out :lemma (substring part 6))))
             ((string-prefix-p "edit " part)
              (setq out (plist-put out :edit (substring part 5))))
             (t (error "Not an answer: `%s'" part)))))
        out))
     (t (error "Not an answer line: %s" l)))))

(defun classicist-apparatus--write-answers (corrections answers)
  "Write ANSWERS, plists, as the whole of CORRECTIONS, a JSON file; the
file as it was is kept beside it as `.before-answers\\='."
  (when (file-exists-p corrections)
    (copy-file corrections (concat corrections ".before-answers") t))
  (let ((json-null nil) (coding-system-for-write 'utf-8))
    (with-temp-file corrections
      (insert (json-encode (vconcat answers))))))

(defvar-local classicist-apparatus--answers-file nil
  "In an answers buffer: the corrections file it was made from.")

(defvar classicist-apparatus-answers-mode-map
  (let ((m (make-sparse-keymap)))
    (keymap-set m "C-c C-c" #'classicist-apparatus-answers-save)
    (keymap-set m "C-c C-k" #'classicist-apparatus-answers-quit)
    m)
  "Keys in an answers buffer.")

(define-derived-mode classicist-apparatus-answers-mode text-mode "Answers"
  "A work\\='s answers, a line each, to change, delete or add.
\\<classicist-apparatus-answers-mode-map>\\[classicist-apparatus-answers-save] saves them, \\[classicist-apparatus-answers-quit] leaves them as they were.
They take effect at the next import."
  (setq-local truncate-lines t))

(defun classicist-apparatus-answers (corpus author work)
  "The answers given for CORPUS AUTHOR WORK\\='s imports, to read and change.

EVERY ANSWER, a line: the typos corrected or kept, notes kept or left out,
moved, corrected, given a lemma.  Change, delete or add lines, and save:
the next import reads them.  From a browser on the work, or its bar."
  (interactive
   (let ((r (if (derived-mode-p 'classicist-apparatus-mode)
                classicist-apparatus--store
              (classicist-apparatus--reference))))
     (unless r (user-error "From a browser or its apparatus bar"))
     (list (plist-get r :corpus) (plist-get r :author) (plist-get r :work))))
  (let* ((file (classicist-apparatus--corrections-file corpus author work))
         (answers (classicist-apparatus--read-json-file file))
         (buffer (get-buffer-create
                  (format "*Answers %s%s-%s*" corpus author work))))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (format "# The answers for %s %s:%s, from %s
# A line each:  CITE | word: PRINTED | as WORD   or   | as printed
#               CITE | note: NOTE | kept / left out / move LINE /
#                      lemma WORDS] / lemma none / edit TEXT, joined by `; '
# CITE and the note or word are how the import knows it: leave them.
# Change, delete or add lines; C-c C-c saves, C-c C-k leaves them.

" (upcase corpus) author work (abbreviate-file-name file)))
        (dolist (a answers)
          (insert (classicist-apparatus--answer-line a) "\n")))
      (classicist-apparatus-answers-mode)
      (setq classicist-apparatus--answers-file file)
      (set-buffer-modified-p nil)
      (goto-char (point-min))
      (forward-line 6))
    (pop-to-buffer buffer)))

(defun classicist-apparatus-answers-save ()
  "Save this buffer\\='s answers as the work\\='s, for the next import."
  (interactive)
  (unless classicist-apparatus--answers-file
    (user-error "Not an answers buffer"))
  (let ((answers nil) (n 0))
    (save-excursion
      (goto-char (point-min))
      (while (not (eobp))
        (setq n (1+ n))
        (let ((line (buffer-substring-no-properties
                     (line-beginning-position) (line-end-position))))
          (condition-case err
              (let ((a (classicist-apparatus--parse-answer-line line)))
                (when a (push a answers)))
            (error (user-error "Line %d: %s" n (error-message-string err)))))
        (forward-line 1)))
    (classicist-apparatus--write-answers classicist-apparatus--answers-file
                                         (nreverse answers))
    (set-buffer-modified-p nil)
    (message "%d answers saved; they take effect at the next import"
             (length answers))))

(defun classicist-apparatus-answers-quit ()
  "Leave the answers as they were saved."
  (interactive)
  (set-buffer-modified-p nil)
  (quit-window t))

(defun classicist-apparatus-move-note (&optional position)
  "Move the note at POSITION, or point, to another line, typed.

FOR A NOTE OSEO FILES UNDER THE WRONG LINE that no question asked about:
Ross\\='s `10 καὶ om. EJΓ\\=' under 1036a10 is 1036b10\\='s.  The move is saved
as the note\\='s answer, beside any lemma given it, and the next import
files it there."
  (interactive)
  (let* ((item (get-text-property (or position (point))
                                  'classicist-apparatus-item))
         (entry (plist-get item :entry))
         (key (plist-get entry :key))
         (store classicist-apparatus--store))
    (unless entry (user-error "No note here"))
    (unless key
      (user-error "This note has no answer key: import the work again first"))
    (let* ((to (string-trim
                (read-string (format "Move %s's note to the line (as 1036b10): "
                                     (car key)))))
           (file (classicist-apparatus--corrections-file
                  (plist-get store :corpus) (plist-get store :author)
                  (plist-get store :work)))
           (answers (classicist-apparatus--read-json-file file))
           (found nil))
      (when (string-empty-p to) (user-error "No line given"))
      (dolist (a answers)
        (when (and (equal (plist-get a :cite) (car key))
                   (equal (plist-get a :note) (cadr key)))
          (setq found t)
          (plist-put a :move to)))
      (unless found
        (setq answers (append answers (list (list :cite (car key)
                                                  :note (cadr key)
                                                  :move to)))))
      (classicist-apparatus--write-answers file answers)
      (message "Saved: %s's note moves to %s at the next import" (car key) to))))

(defun classicist-apparatus--target-file (corpus author work new)
  "Where NEW, a store made from a saved page, is filed, as (FILE . REPLACE).

THE WORK\\='S OWN STORE where it holds the same edition -- `:edition-label\\=',
or `:edition\\=' for a store made before there were labels -- or nothing
to merge into, or a paste.  ANOTHER EDITION\\='S STORE beside it where one
of NEW\\='s edition is already there.  Else the reader is asked: beside it,
as another edition, or in its place -- REPLACE, NEW whole and not merged
with what the other edition had."
  (let* ((own (classicist-apparatus--file corpus author work))
         (old (classicist-apparatus--read-file own))
         (label (plist-get new :edition-label))
         (same (lambda (a b)
                 (if (and (plist-get a :edition-label)
                          (plist-get b :edition-label))
                     (equal (plist-get a :edition-label)
                            (plist-get b :edition-label))
                   (equal (plist-get a :edition) (plist-get b :edition))))))
    (cond
     ((or (null old) (null label) (not (eq (plist-get old :grammar) 'oseo))
          (funcall same old new))
      (cons own nil))
     ((file-exists-p (classicist-apparatus--file corpus author work label))
      (cons (classicist-apparatus--file corpus author work label) nil))
     ((y-or-n-p (format "The store of %s %s:%s holds %s.  File %s beside it, \
as another edition? (n replaces it) "
                        (upcase corpus) author work
                        (classicist-apparatus--edition-label old) label))
      (cons (classicist-apparatus--file corpus author work label) nil))
     (t (cons own t)))))

(defun classicist-apparatus--import-oseo-run (pages corpus author work script
                                                    header lines old
                                                    &optional sigla)
  "Write LINES for SCRIPT, run it on each of PAGES, and file what it writes.
SIGLA are the edition\\='s SIGLA pages, given to every run.

ONE PAGE OR MANY, a work's OSEO pages: the text was fetched once, the
editor and short name are asked once, and the questions about typos and
strays of every page are asked together, before anything is converted --
the answers are the work's, and a later page may need an earlier one's.
Then each page in turn is converted and filed among the others, by
`classicist-apparatus--merge-pages'; one that fails is reported, and the
others go on."
  (unless lines
    (user-error "No text came back for %s %s:%s" corpus author work))
  (let* ((editor (read-string
                  (format "The TLG text's editor (RET for %s): "
                          (or (classicist-apparatus--tlg-editor header) "TLG"))
                  nil nil (or (classicist-apparatus--tlg-editor header) "TLG")))
         ;; THE OLD STORE'S SHORT NAME ONLY FOR ITS OWN EDITION: offered
         ;; for Jaeger's page, Ross's would have named Jaeger's apparatus.
         (first-page (classicist-apparatus--describe-page
                      script (car pages) corpus author work))
         (old-short (and old
                         (plist-get first-page :editors)
                         (string-search (plist-get first-page :editors)
                                        (or (plist-get old :edition) ""))
                         (plist-get old :short)))
         (short (read-string
                 (format "The apparatus' short name (RET for %s): "
                         (or old-short "the page's own"))
                 nil nil old-short))
         (tsv (make-temp-file "apparatus-tlg-" nil ".tsv"))
         (made (make-temp-file "apparatus-page-" nil ".eld"))
         (out (generate-new-buffer " *oseo-apparatus*"))
         ;; THE CONVERTER'S ERRORS, kept apart from its output -- which a
         ;; question run sends as JSON -- and added to it when it fails.
         ;; Discarded, as they were, every page of a failed run said
         ;; `FAILED:' and nothing else.
         (errors (make-temp-file "apparatus-errors-"))
         (forms (classicist-apparatus--forms-file))
         (corrections (classicist-apparatus--corrections-file
                       corpus author work))
         (args-of (lambda (page)
                    (append
                     (list script (expand-file-name page)
                           "--corpus" corpus "--author" author
                           "--work" work "--tlg" tsv
                           "--corrections" corrections)
                     (and forms (list "--forms" forms))
                     (mapcan (lambda (f)
                               (list "--sigla-page" (expand-file-name f)))
                             sigla))))
         (run (lambda (args)
                (with-current-buffer out (erase-buffer))
                (let* ((coding-system-for-read 'utf-8)
                       (status (apply #'call-process "python3" nil
                                      (list out errors) nil args)))
                  (unless (eq status 0)
                    (with-current-buffer out
                      (goto-char (point-max))
                      (insert-file-contents errors)))
                  status)))
         (report nil)
         (target nil)
         (failed 0))
    (unwind-protect
        (progn
          (let ((coding-system-for-write 'utf-8))
            (with-temp-file tsv
              (dolist (line lines)
                (insert (if (fboundp 'classicist-citation-to-key)
                            (classicist-citation-to-key (car line))
                          (mapconcat (lambda (x) (format "%s" x))
                                     (car line) "."))
                        "\t"
                        (replace-regexp-in-string "[\t\n]" " "
                                                  (format "%s" (cdr line)))
                        "\n"))))
          (make-directory classicist-apparatus-directory t)
          ;; THE QUESTIONS FIRST, OF EVERY PAGE: the converter lists the
          ;; ones not yet answered, the reader answers, and the answers go
          ;; to the file every real run reads -- so the text is corrected
          ;; before it is aligned.
          (let ((candidates nil))
            (dolist (page pages)
              (if (eq 0 (funcall run (append (funcall args-of page)
                                             ;; NOT THE TEXT'S PATH: a
                                             ;; converter that ignored
                                             ;; --list-typos would write there.
                                             (list "--out" (concat tsv ".unused")
                                                   "--list-typos"))))
                  (setq candidates
                        (append candidates
                                (with-current-buffer out
                                  (goto-char (point-min))
                                  (classicist-apparatus--json-read))))
                (message "No typo check for %s: %s" (file-name-nondirectory page)
                         (string-trim (with-current-buffer out
                                        (buffer-string))))))
            (classicist-apparatus--save-answers
             corrections
             (and candidates
                  (classicist-apparatus--ask-typos candidates))))
          (dolist (page pages)
            (if (eq 0 (funcall run (append (funcall args-of page)
                                           (list "--tlg-editor" editor
                                                 "--others"
                                                 classicist-apparatus-others
                                                 "--out" made)
                                           (unless (string-blank-p
                                                    (or short ""))
                                             (list "--short" short)))))
                (let* ((new (with-temp-buffer
                              (insert-file-contents made)
                              (read (current-buffer))))
                       (first (null target))
                       (place (or target
                                  (classicist-apparatus--target-file
                                   corpus author work new)))
                       (merged nil))
                  ;; WHERE THE RUN FILES, decided at its first page and kept;
                  ;; the backup is of that file.
                  (when first
                    (setq target place)
                    (when (file-exists-p (car target))
                      (copy-file (car target)
                                 (concat (car target) ".before-oseo") t)))
                  (setq merged
                        (if (and first (cdr target))
                            new
                          (classicist-apparatus--merge-pages
                           (classicist-apparatus--read-file (car target))
                           new)))
                  (classicist-apparatus--write-file (car target) merged)
                  (push (format "%s: %s" (file-name-nondirectory page)
                                (string-trim (with-current-buffer out
                                               (buffer-string))))
                        report))
              (setq failed (1+ failed))
              (push (format "%s FAILED:\n%s" (file-name-nondirectory page)
                            (string-trim (with-current-buffer out
                                           (buffer-string))))
                    report)))
          (classicist-apparatus--revert-bars corpus author work)
          (setq report (nreverse report))
          (let* ((store (if target
                            (classicist-apparatus--read-file (car target))
                          (classicist-apparatus-read corpus author work)))
                 (count (length (plist-get (car (plist-get store :books))
                                           :entries)))
                 (pages-span (plist-get store :pages))
                 (total (format "%d notes in the store%s"
                                count
                                (if pages-span
                                    (format ", pages %s-%s" (car pages-span)
                                            (cadr pages-span))
                                  ""))))
            (if (and (= (length pages) 1) (= failed 0))
                (message "%s; %s" (car report) total)
              (with-current-buffer (get-buffer-create "*OSEO import*")
                (let ((inhibit-read-only t))
                  (erase-buffer)
                  (insert (format "%d of %d pages filed for %s %s:%s%s; %s\n\n"
                                  (- (length pages) failed) (length pages)
                                  (upcase corpus) author work
                                  (if target
                                      (format " in %s"
                                              (file-name-nondirectory
                                               (car target)))
                                    "")
                                  total))
                  (dolist (r report) (insert r "\n\n")))
                (special-mode)
                (goto-char (point-min))
                (pop-to-buffer (current-buffer))))))
      (ignore-errors (delete-file tsv))
      (ignore-errors (delete-file made))
      (ignore-errors (delete-file errors))
      (when (buffer-live-p out) (kill-buffer out)))))

;;;; ------------------------------------------------------------------
;;;; A DUMP THAT KNOWS ITS LINES

(defun classicist-apparatus--reference ()
  "The work in this buffer, as a plist: `:corpus', `:author', `:work',
`:labels' -- from a browser, or from a dump made by `classicist-apparatus-dump'.

ONE PLACE, so that everything the apparatus does from a browser it does from
a dump: the bar, the import, the errata.  Nil where the buffer is neither."
  (cond ((derived-mode-p 'classicist-apparatus-dump-mode)
         (list :corpus classicist--browser-corpus
               :author classicist--browser-author
               :work classicist--browser-work
               :labels classicist--browser-labels))
        ((fboundp 'classicist-browser-reference)
         (classicist-browser-reference))))

(defvar classicist-apparatus-dump-mode-map
  (let ((m (make-sparse-keymap)))
    (keymap-set m "C-c v v" #'classicist-apparatus-bar)
    (keymap-set m "C-c v e" #'classicist-apparatus-errata)
    m)
  "Keys in a dump: the bar and the errata, as in a browser.")

(define-derived-mode classicist-apparatus-dump-mode special-mode "Dump"
  "A whole work, every line knowing its citation.
\\<classicist-apparatus-dump-mode-map>\
\\[classicist-apparatus-bar] shows its apparatus beside it, following the
lines on the screen as in a browser.")

(defun classicist-apparatus--dump-insert (corpus author work labels header
                                                 lines)
  "Fill and return the dump buffer of CORPUS AUTHOR WORK with LINES.
LINES are (CIT . TEXT); HEADER is the work\\='s heading, a string or a list
of them; LABELS what the work\\='s levels are called.

EACH LINE KEEPS ITS CITATION as the `cit\\=' property, as a browser\\='s do:
that is all the bar reads.  Cut back to as many levels as LABELS names, from
the left, Diogenes sending the Statesman from 266 on with a level more."
  (let ((buffer (get-buffer-create (format "*Dump %s%s-%s*" corpus author work)))
        (n (length labels)))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (classicist-apparatus-dump-mode)
        ;; AFTER THE MODE, which kills local variables; `setq-local' so that
        ;; they are this buffer's even where the citation file has not
        ;; declared them.
        (setq-local classicist--browser-corpus corpus)
        (setq-local classicist--browser-author author)
        (setq-local classicist--browser-work work)
        (setq-local classicist--browser-labels labels)
        (when header
          (insert (propertize (mapconcat #'identity (ensure-list header) "\n")
                              'face 'bold 'diogenes-header t)
                  "\n\n"))
        (dolist (line lines)
          (let ((cit (if (and (> n 0) (consp (car line))
                              (> (length (car line)) n))
                         (last (car line) n)
                       (car line))))
            (insert (if (fboundp 'classicist--browser-format-citation)
                        (classicist--browser-format-citation cit)
                      (propertize (format "%-14s" (mapconcat
                                                   (lambda (x) (format "%s" x))
                                                   cit "."))
                                  'face 'font-lock-comment-face)))
            (insert (propertize (format "%s\n" (cdr line)) 'cit cit)))))
      (goto-char (point-min)))
    buffer))

;;;###autoload
(defun classicist-apparatus-dump (&optional choose)
  "The whole of a work in a buffer of its own, every line knowing its citation.

THE WORK IN THIS BROWSER, or with CHOOSE -- a prefix argument -- or outside a
browser, one chosen from the corpora.

FETCHED AS THE OSEO IMPORT FETCHES IT, through the browser\\='s own channel,
which sends each line with its citation; a plain dump from Perl has none, and
nothing could be matched against it.  So the bar works here as in a browser:
\\[classicist-apparatus-bar], and it follows the lines on the screen.  THE
SAME APPARATUS: it is the work\\='s store, filed by corpus, author and work,
and nothing is imported again."
  (interactive "P")
  (let* ((here (and (not choose) (classicist-apparatus--reference)))
         (corpora (classicist-apparatus--corpora))
         (corpus (or (plist-get here :corpus)
                     (cdr (assoc (completing-read "Corpus: "
                                                  (mapcar #'car corpora) nil t)
                                 corpora))))
         (options (list :type corpus))
         (author (or (plist-get here :author)
                     (diogenes--select-author-num options)))
         (work (or (plist-get here :work)
                   (diogenes--select-work-num options author)))
         (labels (or (plist-get here :labels)
                     (ignore-errors
                       (diogenes--get-work-labels options
                                                  (list author work))))))
    (message "Fetching the whole of %s %s:%s..." (upcase corpus) author work)
    (classicist-apparatus--fetch-text
     corpus author work
     (lambda (header lines)
       (pop-to-buffer (classicist-apparatus--dump-insert
                       corpus author work labels header lines))
       (message "%d lines of %s %s:%s%s" (length lines) (upcase corpus)
                author work
                (if (classicist-apparatus-read corpus author work)
                    (substitute-command-keys
                     " -- \\<classicist-apparatus-dump-mode-map>\
\\[classicist-apparatus-bar] for its apparatus")
                  ""))))))

;;;; ------------------------------------------------------------------
;;;; ERRATA

(defun classicist-apparatus--errata-text (corpus author work &optional store)
  "The errata of CORPUS AUTHOR WORK\\='s saved page, as a string.

FROM WHAT IS ALREADY RECORDED, and nothing worked out again: the typos the
reader corrected and the lemmata they supplied are in their answers, the
notes left out as another work\\='s are in the store\\='s own record.  So
the list says what was found and decided, not what might be."
  (let* ((store (or store (classicist-apparatus-read corpus author work)))
         (answers (classicist-apparatus--read-json-file
                   (classicist-apparatus--corrections-file corpus author work)))
         (typos (seq-filter (lambda (a) (and (plist-get a :printed)
                                             (plist-get a :as)))
                            answers))
         (lemmata (seq-filter (lambda (a)
                                (let ((l (plist-get a :lemma)))
                                  (and (stringp l) (not (string-empty-p l)))))
                              answers))
         (left (plist-get store :left-out)))
    (with-temp-buffer
      (insert (format "Errors in the saved OSEO page of %s %s.%s\n%s\n\n"
                      (upcase corpus) author work
                      (or (plist-get store :edition) "")))
      (insert (format "THE TEXT: %d typos, corrected\n\n" (length typos)))
      (dolist (a typos)
        (insert (format "  %-8s %s  →  %s\n" (plist-get a :cite)
                        (plist-get a :printed) (plist-get a :as))))
      (insert (format "\nTHE APPARATUS: %d lemmata missing, supplied\n\n"
                      (length lemmata)))
      (dolist (a lemmata)
        (insert (format "  %-8s %s   lemma: %s\n" (plist-get a :cite)
                        (plist-get a :note) (plist-get a :lemma))))
      (insert (format "\nTHE APPARATUS: %d notes not this work's, left out\n\n"
                      (length left)))
      (dolist (d left)
        (insert (format "  %-8s %s   (%s)\n" (plist-get d :cite)
                        (plist-get d :note)
                        (if (equal (plist-get d :why) "repeated")
                            "a second set under the same reference"
                          "by the reader's answer"))))
      ;; THE PAGE'S OWN LINE NUMBERS, where it used one twice
      (let ((renumbered (plist-get store :renumbered)))
        (when renumbered
          (insert (format "\nTHE PAGE'S LINE NUMBERS: %d used twice\n\n"
                          (length renumbered)))
          (dolist (r renumbered)
            (insert (format "  %-8s numbered %s; read as %s\n"
                            (plist-get r :as) (plist-get r :printed)
                            (plist-get r :as))))))
      ;; ONE EDITION, TWO COPIES: where they differ, one of them is wrong.
      (when (plist-get store :same-edition)
        (let ((differ (seq-remove (lambda (d) (plist-get d :covered))
                                  (plist-get store :departures))))
          (insert (format "\nTHE TEXT: %d places where OSEO's copy and the \
TLG's differ\n\n" (length differ)))
          (dolist (d differ)
            (insert (format "  %-8s %s%s\n" (plist-get d :cite)
                            (plist-get d :against)
                            (pcase (plist-get d :suspect)
                              ("oseo" "   (probably OSEO's)")
                              ("tlg" "   (probably the TLG's)")
                              (_ "")))))))
      (buffer-string))))

;;;###autoload
(defun classicist-apparatus-errata (corpus author work &optional store)
  "List the errors found in CORPUS AUTHOR WORK\\='s saved OSEO page.

THREE KINDS, each as it was decided: typos in the edition\\='s TEXT that the
reader corrected at import; LEMMATA the page lost from its apparatus and the
reader supplied; and NOTES that are another work\\='s -- OSEO files a
volume\\='s notes by Stephanus reference, and two dialogues can share a page
-- left out under a repeated reference, or by the reader\\='s answer.

Words the reader kept as printed are not listed: they were not errors.
From a browser on the work, or its bar; `C-x C-w\\=' keeps the list.
FROM A BAR, OF THE EDITION IT SHOWS: STORE, where a work has two."
  (interactive
   (let* ((bar (derived-mode-p 'classicist-apparatus-mode))
          (r (if bar classicist-apparatus--store
               (classicist-apparatus--reference))))
     (unless r (user-error "From a browser or its apparatus bar"))
     (list (plist-get r :corpus) (plist-get r :author) (plist-get r :work)
           (and bar classicist-apparatus--store))))
  (unless (or store (classicist-apparatus-read corpus author work))
    (user-error "No apparatus for %s %s:%s" (upcase corpus) author work))
  (let ((buffer (get-buffer-create
                 (format "*Errata %s%s-%s%s*" corpus author work
                         ;; ANOTHER EDITION'S, in a buffer of its own
                         (if (and store (string-search
                                         "@" (or (plist-get store :file) "")))
                             (concat " " (classicist-apparatus--edition-label
                                          store))
                           "")))))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (classicist-apparatus--errata-text corpus author work store)))
      (special-mode)
      (goto-char (point-min)))
    (pop-to-buffer buffer)))

;;;; ------------------------------------------------------------------
;;;; CITATIONS, BOTH WAYS ROUND
;;
;; THE STORE AND THE BROWSER WRITE THE SAME PLACE DIFFERENTLY.  The store has
;; `269c.8' for Plato and `1094a8' for Aristotle, as the grammars wrote them;
;; the browser's `cit' property is a list of levels, `(269 c 8)' and
;; `(1094a 8)', numbers and symbols mixed.  Neither form can be compared with
;; the other, nor either with itself for ORDER, `string<' putting 1100a
;; before 994a.
;;
;; SO BOTH BECOME TOKENS: every run of digits a number and every run of
;; letters a string, whatever separated them.  `269c.8', `(269 c 8)' and
;; `269c8' are all (269 "c" 8); `1094a8' and `(1094a 8)' are (1094 "a" 8).
;; The two grammars collapse to one shape and nothing downstream needs to know
;; which edition it is reading.

(defun classicist-apparatus--tokens (text)
  "TEXT as a list of numbers and lower-case letter runs, or nil.

NIL FOR AN UNKNOWN PAGE.  Burnet\\='s grammar writes `?\\=' where a paste
began before any page was named, and tokens without the page would match the
same section and line on every page of the dialogue."
  (when (and text (not (string-search "?" text)))
    (let ((pos 0) (out nil) (case-fold-search nil))
      (while (string-match "[0-9]+\\|[a-zA-Z]+" text pos)
        (let ((run (match-string 0 text)))
          (setq pos (match-end 0))
          (push (if (memq (aref run 0) '(?0 ?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8 ?9))
                    (string-to-number run)
                  (downcase run))
                out)))
      (nreverse out))))

(defun classicist-apparatus--cit-tokens (cit)
  "The browser citation CIT, a list of levels, as tokens."
  (classicist-apparatus--tokens
   (mapconcat (lambda (level) (format "%s" level)) cit ".")))

(defun classicist-apparatus--compare (a b)
  "-1, 0 or 1 as token list A is before, at or after B.
Numbers numerically and letters alphabetically, so 994a comes before 1100a."
  (catch 'done
    (while (or a b)
      (cond ((null a) (throw 'done -1))
            ((null b) (throw 'done 1)))
      (let ((x (car a)) (y (car b)))
        (unless (equal x y)
          (throw 'done
                 (cond ((and (numberp x) (numberp y)) (if (< x y) -1 1))
                       ((numberp x) -1)
                       ((numberp y) 1)
                       ((string< x y) -1)
                       (t 1)))))
      (setq a (cdr a)
            b (cdr b)))
    0))

(defun classicist-apparatus--align (cit n)
  "The last N tokens of CIT, or nil where it has fewer.

A BROWSER MAY COUNT A LEVEL THE STORE DOES NOT: a work cited by book, Bekker
page and line has an apparatus filed by Bekker page and line.  So the levels
are matched from the right and anything to the left is ignored.

THE BOOK IS NOT CHECKED, and could be.  Bekker and Stephanus pages run
through a whole work, so the page already tells the lines of one book from
another's -- and a book typed at the import as `I\\=' where the corpus counts
`1\\=' would have hidden every entry in it, silently."
  (let ((extra (- (length cit) n)))
    (and (>= extra 0) (nthcdr extra cit))))

(defun classicist-apparatus--label (tokens)
  "TOKENS written as a citation: (269 \"c\" 8) is 269c8.
TWO NUMBERS TOGETHER ARE KEPT APART by a dot: Thucydides\\=' (1 1 2 1) is
1.1.2.1, which run together would read as 1121."
  (let ((out nil) (previous nil))
    (dolist (x tokens)
      (when (and (numberp x) (numberp previous))
        (push "." out))
      (push (format "%s" x) out)
      (setq previous x))
    (apply #'concat (nreverse out))))

(defun classicist-apparatus--range-label (from to)
  "FROM, and TO after a dash written only from where it differs.
269d4 to 269d6 is `269d4–6\\=', and 269c4 to 270d4 is `269c4–270d4\\='."
  (if (null to)
      (classicist-apparatus--label from)
    (let ((tail to) (head from))
      (while (and (cdr tail) head (equal (car tail) (car head)))
        (setq tail (cdr tail)
              head (cdr head)))
      (concat (classicist-apparatus--label from) "–"
              (classicist-apparatus--label tail)))))

;; A LEMMA THAT RUNS OVER LINES, which Burnet writes inside the note and not
;; in its reference: `269 a 7 καὶ-8 ἀκηκόαμεν', `269 c 4 τὸ- 270 d 4 τροπή'.
;; The parser files both under their first line, which is right, and keeps no
;; end, so an entry about six lines showed only while the first was on the
;; screen.
;;
;; READ HERE AND NOT IN THE PARSER, so that a store imported before this was
;; written gets it too.  Recognised narrowly: a Greek letter, a dash, a
;; reference, a space, a Greek letter -- the lemma's last word closing it.
;; A dash between sigla or in a citation of a commentator has Latin on one
;; side or the other and is not read as a range.
(defconst classicist-apparatus--lemma-range-re
  ;; THE COMBINING ACCENTS TOO, before the dash: a paste that arrives
  ;; decomposed ends `τὸ' with U+0300 and not with a Greek letter.
  (rx (any "\u0370-\u03ff" "\u1f00-\u1fff" "\u0300-\u036f")
      (any "-–—")
      (* space)
      (optional (group (= 3 (any "0-9")) (optional (any "0-9"))) (* space))
      (optional (group (any "a-e")) (* space))
      (group (+ (any "0-9")))
      (+ space)
      (any "\u0370-\u03ff" "\u1f00-\u1fff"))
  "A lemma's end, written inside its note.")

(defun classicist-apparatus--lemma-end (note from)
  "Where NOTE\\='s lemma ends, as tokens, or nil if it says nothing.
FROM is where it begins, and supplies the page and section NOTE leaves out.
Nil unless FROM has the three tokens both grammars give -- a page, a section
or column, a line."
  (when (and note (= (length from) 3))
    (let ((case-fold-search nil))
      (when (string-match classicist-apparatus--lemma-range-re note)
        (let ((page (match-string 1 note))
              (section (match-string 2 note))
              (line (string-to-number (match-string 3 note))))
          ;; NO PAGE HAS SIXTY LINES, in Stephanus or in Bekker: a bigger
          ;; number is a page the regexp failed to see as one.
          (when (<= 1 line 60)
            (list (if page (string-to-number page) (nth 0 from))
                  (or section (nth 1 from))
                  line)))))))

(defun classicist-apparatus--layer (store tab)
  "STORE\\='s layer TAB names, (KIND . AUTHOR), or nil."
  (and tab
       (seq-find (lambda (l) (and (equal (plist-get l :kind) (car tab))
                                  (equal (plist-get l :author) (cdr tab))))
                 (plist-get store :layers))))

(defun classicist-apparatus--tabs (store)
  "The tabs STORE has: nil, the apparatus, and (KIND . AUTHOR) a layer."
  (cons nil (mapcar (lambda (l) (cons (plist-get l :kind) (plist-get l :author)))
                    (plist-get store :layers))))

(defun classicist-apparatus--all-tabs (stores)
  "The tabs of every store in STORES, as (INDEX . TAB), in order:
each edition\\='s apparatus, then its other kinds of note."
  (let ((i -1))
    (apply #'append
           (mapcar (lambda (store)
                     (setq i (1+ i))
                     (let ((n i))
                       (mapcar (lambda (tab) (cons n tab))
                               (classicist-apparatus--tabs store))))
                   stores))))

(defun classicist-apparatus--edition-label (store)
  "STORE\\='s edition, shortly: `Ross 1924\\='."
  (or (plist-get store :edition-label)
      (plist-get store :short)
      (classicist-apparatus--whose store)))

(defun classicist-apparatus--tab-title (stores index tab)
  "What the header calls TAB of the INDEXth of STORES.
With more than one edition, the apparatus and the scholarship say whose:
`Apparatus · Ross 1924\\=', `Apparatus · Jaeger 1957\\='.  A commentary
already names its author."
  (let* ((store (nth index stores))
         (label (classicist-apparatus--tab-label store tab)))
    (if (and (cdr stores) (not (equal (car tab) "commentary")))
        (format "%s · %s" label (classicist-apparatus--edition-label store))
      label)))

(defun classicist-apparatus--tab-label (store tab)
  "What the header calls TAB of STORE."
  (pcase (car tab)
    ('nil "Apparatus")
    ("commentary" (format "Commentary · %s" (cdr tab)))
    ("scholarship" "Scholarship")
    ("dictionary" (format "Dictionary · %s" (cdr tab)))
    (_ (capitalize (format "%s" (car tab))))))

(defun classicist-apparatus--items (store &optional tab)
  "STORE\\='s entries, each as a plist ready to be matched.
TAB, see `classicist-apparatus--tab\\=', says which: the apparatus when nil,
or one of the other kinds of note, each a `layer\\=' item.
`:entry\\=' the entry, `:book\\=' its book, `:from\\=' and `:to\\=' its extent
as tokens -- `:to\\=' nil for one line, and never before `:from\\='.  `:kind\\='
is `note\\=', or `departure\\=' for a place where the TLG\\='s text and the
apparatus\\=' edition read differently and no note says so.

A STORE FROM A SAVED PAGE (`oseo\\=') HAS ITS EXTENTS WORKED OUT, against
the TLG\\='s own lines; the lemma ranges a paste leaves in its notes are read
only for a paste, where they are in the apparatus\\=' lineation and the only
evidence there is."
  (if tab
      (classicist-apparatus--layer-items
       (classicist-apparatus--layer store tab))
    (classicist-apparatus--apparatus-items store)))

(defun classicist-apparatus--layer-items (layer)
  "LAYER\\='s notes as items: a commentary\\='s, the scholarship\\='s.
Kept as their author wrote them, and in the store\\='s order."
  (mapcar (lambda (entry)
            (let ((from (classicist-apparatus--tokens (plist-get entry :cite)))
                  (to (classicist-apparatus--tokens (plist-get entry :to))))
              (list :entry entry
                    :kind 'layer
                    :from from
                    :to (and to from
                             (= (length to) (length from))
                             (< (classicist-apparatus--compare from to) 0)
                             to))))
          (plist-get layer :entries)))

(defun classicist-apparatus--apparatus-items (store)
  "STORE\\='s apparatus and departures as items; see `classicist-apparatus--items\\='."
  (let ((out nil)
        (paste (not (eq (plist-get store :grammar) 'oseo))))
    (dolist (book (plist-get store :books))
      (dolist (entry (plist-get book :entries))
        (let* ((from (classicist-apparatus--tokens (plist-get entry :cite)))
               (to (or (classicist-apparatus--tokens (plist-get entry :to))
                       (and paste
                            (classicist-apparatus--lemma-end
                             (plist-get entry :note) from)))))
          (push (list :entry entry
                      :kind 'note
                      :book (plist-get book :book)
                      :from from
                      :to (and to from
                               (= (length to) (length from))
                               (< (classicist-apparatus--compare from to) 0)
                               to))
                out))))
    ;; THE DEPARTURES NO NOTE COVERS.  One a note covers is said by the note,
    ;; read against the TLG; listing it again would say it twice.
    (dolist (departure (plist-get store :departures))
      (unless (plist-get departure :covered)
        (let ((from (classicist-apparatus--tokens (plist-get departure :cite)))
              (to (classicist-apparatus--tokens (plist-get departure :to))))
          (push (list :entry departure
                      :kind 'departure
                      :from from
                      :to (and to from
                               (= (length to) (length from))
                               (< (classicist-apparatus--compare from to) 0)
                               to))
                out))))
    ;; IN THE TLG'S ORDER, the departures among the notes: stable, so notes
    ;; on one line keep the order the edition printed them in.
    (sort (nreverse out)
          (lambda (a b)
            (let ((fa (plist-get a :from)) (fb (plist-get b :from)))
              (and fa fb (< (classicist-apparatus--compare fa fb) 0)))))))

(defun classicist-apparatus--matches-p (item cit)
  "Whether ITEM is about the line whose citation, as tokens, is CIT."
  (let* ((from (plist-get item :from))
         (to (plist-get item :to))
         (here (and from (classicist-apparatus--align cit (length from)))))
    (and here
         (if to
             (and (>= (classicist-apparatus--compare here from) 0)
                  (<= (classicist-apparatus--compare here to) 0))
           (equal here from)))))

;;;; ------------------------------------------------------------------
;;;; THE BAR

(defgroup classicist-apparatus-bar nil
  "The apparatus shown beside the text."
  :group 'classicist-apparatus)

(defcustom classicist-apparatus-display-action
  '((display-buffer-in-direction) (direction . right) (window-width . 0.35))
  "Where the bar appears, as a `display-buffer\\=' action.

BESIDE THE TEXT, ON THE RIGHT, by dividing the browser\\='s window.  The bar is
read against the lines it describes, so it wants them on the screen at once.

AN `apparatus\\=' ENTRY IN `classicist-display-actions\\=' WINS over this, as
the suite\\='s other kinds work.  NIL defers to the windows layer --
`classicist-window-behaviour\\=', a preset, what is installed -- under the
kind `apparatus\\='.  The more consistent answer, and the worse one where the
behaviour is `reuse\\=': the bar would take the window of the text it is
about.

MOVED WITHOUT EDITING THIS: \\[universal-argument] \\[classicist-apparatus-bar]
asks for a side and keeps it for the session."
  :type 'sexp
  :group 'classicist-apparatus-bar)

(defcustom classicist-apparatus-delay 0.1
  "Seconds after the text stops moving before the bar follows it.
Short enough not to be noticed, and long enough that holding down a scrolling
key redraws the bar once rather than at every line."
  :type 'number
  :group 'classicist-apparatus-bar)

(defcustom classicist-apparatus-against t
  "Whether a bar shows its apparatus read against the browser\\='s text.

A STORE MADE FROM A SAVED PAGE knows, for every note, what the TLG prints
where the apparatus\\='s edition prints the lemma -- see
`classicist-apparatus-import-oseo\\='.  Non-nil shows a note as it reads
against that text, the TLG\\='s editor among the witnesses:

    ἀναπαύσομεν W Burnet: διαναπαύσωμεν βT Duke et al.

where the apparatus printed `διαναπαύσωμεν βT: ἀναπαύσομεν W\\=' -- and
shows, besides, the places where the two texts differ and no note says so.
Nil shows the apparatus as printed, and nothing else.

`s\\=' in a bar switches between the two, as does
`classicist-apparatus-toggle-against\\='.  A store made from a paste knows
nothing of the TLG and shows as printed either way."
  :type 'boolean
  :group 'classicist-apparatus-bar)

(defcustom classicist-apparatus-mark-lines t
  "Whether a line with entries is marked in the browser\\='s left fringe.
The mark is how a reader sees WHICH line an entry is about without reading
the references.  On a text terminal there is no fringe and nothing is
shown."
  :type 'boolean
  :group 'classicist-apparatus-bar)

(defface classicist-apparatus-mark
  '((t :inherit font-lock-comment-face))
  "The fringe mark on a line of the text that has entries."
  :group 'classicist-apparatus-bar)

(defface classicist-apparatus-departure
  '((t :inherit font-lock-warning-face))
  "A place where the TLG\\='s text and the apparatus\\=' edition differ."
  :group 'classicist-apparatus-bar)

(defface classicist-apparatus-unplaced
  '((t :inherit shadow))
  "A note whose lemma was not found in the text, filed by its own line."
  :group 'classicist-apparatus-bar)

(defface classicist-apparatus-cite
  '((t :inherit font-lock-comment-face))
  "The reference at the head of each entry.
The browser\\='s own citation face, so the two columns read as one."
  :group 'classicist-apparatus-bar)

(defvar classicist-apparatus--direction nil
  "The side the bar was moved to this session, or nil for the setting\\='s.")

(defconst classicist-apparatus--directions
  '((?l . left) (?r . right) (?a . above) (?b . below))
  "The characters the side prompt takes.")

(defvar classicist-apparatus-mode-map
  (let ((m (make-sparse-keymap)))
    (keymap-set m "RET" #'classicist-apparatus-goto)
    (keymap-set m "s" #'classicist-apparatus-toggle-against)
    (keymap-set m "TAB" #'classicist-apparatus-next-tab)
    (keymap-set m "<backtab>" #'classicist-apparatus-previous-tab)
    (keymap-set m "o" #'classicist-apparatus-open-link)
    (keymap-set m "E" #'classicist-apparatus-errata)
    (keymap-set m "m" #'classicist-apparatus-move-note)
    (keymap-set m "A" #'classicist-apparatus-answers)
    (keymap-set m "n" #'next-line)
    (keymap-set m "p" #'previous-line)
    m)
  "Keys in the bar.  `g\\=' rereads the store and `q\\=' puts it away.")

(define-derived-mode classicist-apparatus-mode special-mode "Apparatus"
  "The apparatus of the lines on the screen in a browser.
\\<classicist-apparatus-mode-map>\
\\[classicist-apparatus-goto] goes to an entry\\='s line in the text, `g\\='
rereads the store, `q\\=' puts the bar away.  \\[classicist-apparatus-next-tab] and \\[classicist-apparatus-previous-tab] go round the kinds
of note the store has -- the apparatus, an editor\\='s commentary, the
scholarship OSEO points to -- and \\[classicist-apparatus-open-link] opens a scholarship note where it
points."
  (setq-local truncate-lines nil)
  (setq-local word-wrap t)
  (setq-local revert-buffer-function #'classicist-apparatus--revert))

;; A ROLE OF ITS OWN, by its mode, as the other modules register theirs.  Not
;; autoloaded: the form names a variable of another file, and with
;; `with-eval-after-load' it runs whichever of the two loads second.
(with-eval-after-load 'classicist-windows
  (add-to-list 'classicist-role-modes '(classicist-apparatus-mode . apparatus)))

;;;;; Following the text

(defvar classicist-apparatus--timer nil
  "The refresh waiting to run, or nil.")

(defvar classicist-apparatus--dirty nil
  "Browser buffers whose bars want redrawing when the timer runs.")

(defun classicist-apparatus--schedule (buffer)
  "Redraw BUFFER\\='s bar shortly.

AN ORDINARY TIMER AND NOT AN IDLE ONE.  The text arrives from a process, and
an idle timer set while Emacs is already idle waits for the NEXT idle period
-- which is after the reader\\='s next keypress.  The first page of a work
would have had an empty bar until then."
  (when (buffer-live-p buffer)
    (cl-pushnew buffer classicist-apparatus--dirty))
  (unless (timerp classicist-apparatus--timer)
    (setq classicist-apparatus--timer
          (run-with-timer classicist-apparatus-delay nil
                          #'classicist-apparatus--run))))

(defun classicist-apparatus--run ()
  "Redraw every bar that asked to be."
  (setq classicist-apparatus--timer nil)
  (let ((buffers classicist-apparatus--dirty))
    (setq classicist-apparatus--dirty nil)
    (dolist (buffer buffers)
      (when (buffer-live-p buffer)
        ;; NOT AN ERROR IN A TIMER, which Emacs reports at every run and
        ;; which would follow the reader through the whole text.
        (with-demoted-errors "Apparatus: %S"
          (classicist-apparatus--refresh buffer))))))

;; THREE WAYS THE LINES ON THE SCREEN CHANGE, and a hook for each:
;;
;;   SCROLLING moves the window\\='s start, and `window-scroll-functions'
;;   says so.  Not acted on there -- `window-end' is not valid while those
;;   functions run, and a hook inside redisplay is no place to draw another
;;   window -- only scheduled.
;;
;;   THE TEXT ARRIVING does not always scroll: the first page of a work, and
;;   a page turned, land with the window\\='s start where it was.  So
;;   `after-change-functions', which costs a timer check per insertion and
;;   asks nothing of the browser\\='s filter.
;;
;;   THE WINDOW RESIZED shows more lines or fewer, and
;;   `window-size-change-functions' says so.
;;
;; ALL BUFFER-LOCAL, on the browser alone.

(defun classicist-apparatus--on-scroll (window _start)
  "Schedule a redraw for the buffer in WINDOW."
  (classicist-apparatus--schedule (window-buffer window)))

(defun classicist-apparatus--on-resize (window-or-frame)
  "Schedule a redraw for the buffer in WINDOW-OR-FRAME, if a window."
  (when (windowp window-or-frame)
    (classicist-apparatus--schedule (window-buffer window-or-frame))))

(defun classicist-apparatus--on-change (&rest _)
  "Schedule a redraw for this buffer."
  (classicist-apparatus--schedule (current-buffer)))

(defun classicist-apparatus--on-kill ()
  "Take this browser\\='s bar with it, where the bar is following it."
  (let ((bar classicist-apparatus--bar)
        (me (current-buffer)))
    (when (and (buffer-live-p bar)
               (eq (buffer-local-value 'classicist-apparatus--source bar) me))
      (classicist-apparatus--close bar)
      (kill-buffer bar))))

(define-minor-mode classicist-apparatus-follow-mode
  "Keep this browser\\='s apparatus bar on the lines in view.
Turned on and off by `classicist-apparatus-bar\\='."
  :lighter " App"
  (if classicist-apparatus-follow-mode
      (progn
        (add-hook 'window-scroll-functions
                  #'classicist-apparatus--on-scroll nil t)
        (add-hook 'window-size-change-functions
                  #'classicist-apparatus--on-resize nil t)
        (add-hook 'after-change-functions
                  #'classicist-apparatus--on-change nil t)
        (add-hook 'kill-buffer-hook #'classicist-apparatus--on-kill nil t))
    (remove-hook 'window-scroll-functions #'classicist-apparatus--on-scroll t)
    (remove-hook 'window-size-change-functions
                 #'classicist-apparatus--on-resize t)
    (remove-hook 'after-change-functions #'classicist-apparatus--on-change t)
    (remove-hook 'kill-buffer-hook #'classicist-apparatus--on-kill t)
    (classicist-apparatus--unmark (current-buffer))))

;;;;; What is on the screen

(defun classicist-apparatus--visible-lines (window)
  "Each line WINDOW shows, as (CIT . POSITION), in order.

READ FROM THE `cit\\=' PROPERTY, which every line of a browser carries on its
text -- the same property `classicist-browser-citation-at\\=' reads -- and
not from the citation printed at the line\\='s head, which a reader may have
hidden.  POSITION is where that text begins.

EVERY LINE, OF WHATEVER WORK.  A browser that pages past the end of a work
goes on into the next, and a citation does not say which work it is in -- so
the second work\\='s 12a3 can match the first\\='s apparatus.  A guard was
written against that, crediting each line to the browser header above it,
and removed: Diogenes sends a header with only some fetches and turning a
page empties the buffer, so after the first turn no header is left to read,
and the guard rejected every line on the screen."
  (with-current-buffer (window-buffer window)
    (let* ((start (window-start window))
           ;; UPDATE, because this runs from a timer and the last redisplay
           ;; may not have reached the text that has just arrived.
           (end (or (window-end window t) (point-max)))
           (pos start)
           (out nil))
      (while (< pos end)
        (let ((cit (get-text-property pos 'cit))
              (next (next-single-property-change pos 'cit nil end)))
          (when cit
            (push (cons cit pos) out))
          (setq pos next)))
      (nreverse out))))

(defun classicist-apparatus--unmark (browser)
  "Take BROWSER\\='s fringe marks away."
  (when (buffer-live-p browser)
    (with-current-buffer browser
      (mapc #'delete-overlay classicist-apparatus--marks)
      (setq classicist-apparatus--marks nil))))

(defun classicist-apparatus--mark (browser marks)
  "Mark lines of BROWSER in the left fringe, MARKS being (POSITION . KIND).
A line with a note gets a triangle; a line with only a departure, an
exclamation mark.  The old marks go first: a page turned or added leaves
them anywhere."
  (classicist-apparatus--unmark browser)
  (when classicist-apparatus-mark-lines
    (with-current-buffer browser
      (pcase-dolist (`(,position . ,kind) marks)
        (let ((overlay (make-overlay position position nil t nil)))
          (overlay-put overlay 'before-string
                       (propertize " " 'display
                                   (if (eq kind 'departure)
                                       '(left-fringe exclamation-mark
                                                     classicist-apparatus-departure)
                                     '(left-fringe right-triangle
                                                   classicist-apparatus-mark))))
          (overlay-put overlay 'classicist-apparatus t)
          (push overlay classicist-apparatus--marks))))))

(defun classicist-apparatus--browser-window (browser bar)
  "The window showing BROWSER that BAR should follow, or nil.
The selected window if it is one, else one on BAR\\='s frame, else any."
  (let ((bar-window (get-buffer-window bar t)))
    (cond ((eq (window-buffer (selected-window)) browser) (selected-window))
          ((and bar-window
                (get-buffer-window browser (window-frame bar-window))))
          (t (get-buffer-window browser t)))))

(defun classicist-apparatus--refresh (browser)
  "Redraw BROWSER\\='s bar, if it is on the screen, and mark its lines.

ONE PASS OVER THE LINES ON THE SCREEN, for both.  Each distinct citation is
tokenised once and matched against the store; the entries that match are
the bar, and the lines they match are the marks.

A BAR PUT AWAY TAKES ITS MARKS WITH IT, or they would sit on lines the
reader can no longer see the entries for."
  (let ((bar (buffer-local-value 'classicist-apparatus--bar browser)))
    (if (not (and (buffer-live-p bar) (get-buffer-window bar t)))
        (classicist-apparatus--unmark browser)
      (when-let* ((window (classicist-apparatus--browser-window browser bar)))
        (let* ((lines (classicist-apparatus--visible-lines window))
               (visible (delete-dups (mapcar #'car lines)))
               (tokens (mapcar (lambda (cit)
                                 (cons cit
                                       (classicist-apparatus--cit-tokens cit)))
                               visible))
               ;; THE DEPARTURES ONLY WHEN READ AGAINST THE TEXT.  As printed,
               ;; the bar is the apparatus and nothing else.
               (items (with-current-buffer bar
                        (if (classicist-apparatus--against-p)
                            classicist-apparatus--items-cache
                          (seq-remove (lambda (item)
                                        (eq (plist-get item :kind) 'departure))
                                      classicist-apparatus--items-cache))))
               (shown (seq-filter
                       (lambda (item)
                         (seq-some (lambda (pair)
                                     (and (cdr pair)
                                          (classicist-apparatus--matches-p
                                           item (cdr pair))))
                                   tokens))
                       items))
               ;; THE LINES TO MARK, against the few entries shown rather
               ;; than the whole store.
               ;; EACH LINE MARKED BY THE KIND OF WHAT IS ON IT: a note, or
               ;; only a departure.
               (hit (delq nil
                          (mapcar
                           (lambda (pair)
                             (when-let* ((here (and (cdr pair)
                                                    (seq-filter
                                                     (lambda (item)
                                                       (classicist-apparatus--matches-p
                                                        item (cdr pair)))
                                                     shown))))
                               (cons (car pair)
                                     (if (seq-some (lambda (item)
                                                     (eq (plist-get item :kind)
                                                         'note))
                                                   here)
                                         'note 'departure))))
                           tokens))))
          (with-current-buffer bar
            (setq classicist-apparatus--source browser)
            (classicist-apparatus--render visible shown))
          (classicist-apparatus--mark
           browser (delq nil
                         (mapcar (lambda (line)
                                   (when-let* ((kind (cdr (assoc (car line) hit))))
                                     (cons (cdr line) kind)))
                                 lines))))))))

(defun classicist-apparatus--citation-string (cit)
  "CIT as the browser would write it, for the header."
  (if (fboundp 'classicist-citation-to-string)
      (classicist-citation-to-string cit classicist-apparatus--labels)
    (mapconcat (lambda (x) (format "%s" x)) cit ".")))

(defun classicist-apparatus--against-p ()
  "Whether this bar shows its notes read against the browser\\='s text."
  (and classicist-apparatus-against
       (plist-get classicist-apparatus--store :aligned)))

(defun classicist-apparatus--header (shown visible)
  "The bar\\='s header: whose it is, the lines in view, SHOWN of how many.
VISIBLE is the browser\\='s citations, in order.

WHOSE IT IS ON EVERY SCREEN, and first.  Bywater\\='s `Kb\\=' is not Ross\\='s,
and a variant read without its editor is a variant misread.  The full names
are the help echo.  And which way it is being read: against the TLG\\='s
editor, or as printed."
  (let ((store classicist-apparatus--store))
    (concat
     ;; THE TABS, where there are other kinds of note than the apparatus:
     ;; the one shown in bold, the others named, TAB going round them.
     (let* ((stores (or classicist-apparatus--stores (list store)))
            (tabs (classicist-apparatus--all-tabs stores))
            (here (classicist-apparatus--here)))
       (when (cdr tabs)
         (concat
          " "
          (mapconcat (lambda (tab)
                       (let ((label (string-replace
                                     "%" "%%"
                                     (classicist-apparatus--tab-title
                                      stores (car tab) (cdr tab)))))
                         (if (equal tab here)
                             (propertize (concat "[" label "]") 'face 'bold)
                           (propertize label 'face 'shadow))))
                     tabs " ")
          " ·")))
     (if classicist-apparatus--tab
         (concat
          (when visible
            (concat " "
                    (classicist-apparatus--citation-string (car visible))
                    (when (cdr visible)
                      (concat "–" (classicist-apparatus--citation-string
                                   (car (last visible)))))))
          (format " · %d" shown))
     (concat
     " "
     ;; PERCENT SIGNS DOUBLED, a header line being a mode-line construct.
     (propertize (string-replace
                  "%" "%%"
                  (truncate-string-to-width
                   (classicist-apparatus--whose store) 60 nil nil t))
                 'face 'bold
                 'help-echo (format "Apparatus: %s\nText: %s"
                                    (plist-get store :apparatus)
                                    (plist-get store :edition)))
     (when (plist-get store :aligned)
       (if (classicist-apparatus--against-p)
           (format " · against %s"
                   (string-replace "%" "%%"
                                   (or (plist-get store :tlg-editor) "the TLG")))
         " · as printed"))
     (when visible
       (concat " · "
               (classicist-apparatus--citation-string (car visible))
               (when (cdr visible)
                 (concat "–" (classicist-apparatus--citation-string
                              (car (last visible)))))))
     (format " · %d" shown))))))

(defun classicist-apparatus--text-of (item)
  "What the bar prints for ITEM, and its face, as (TEXT . FACE)."
  (let ((entry (plist-get item :entry)))
    (if (eq (plist-get item :kind) 'layer)
        (cons (or (plist-get entry :text) "") nil)
    (if (eq (plist-get item :kind) 'departure)
        (cons (or (plist-get entry :against) "") 'classicist-apparatus-departure)
      (cons (or (and (classicist-apparatus--against-p)
                     (plist-get entry :against))
                (plist-get entry :note)
                "")
            (and (eq (plist-get entry :lemma-found) 'missing)
                 'classicist-apparatus-unplaced))))))

(defun classicist-apparatus--echo (item)
  "The help echo for ITEM: what its sigla mean, and how it was placed."
  (let* ((entry (plist-get item :entry))
         (sigla (plist-get classicist-apparatus--store :sigla))
         (meanings (delq nil
                         (mapcar (lambda (siglum)
                                   (when-let* ((m (cdr (assoc siglum sigla))))
                                     (format "%s  %s" siglum m)))
                                 (plist-get entry :sigla)))))
    (string-join
     (delq nil
           (list (and (plist-get entry :href)
                      (substitute-command-keys
                       "\\<classicist-apparatus-mode-map>\\[classicist-apparatus-open-link] opens it where OSEO points."))
                 (and (eq (plist-get item :kind) 'layer)
                      (plist-get entry :oct-cite)
                      (format "The edition's line is %s."
                              (plist-get entry :oct-cite)))
                 (and (eq (plist-get item :kind) 'departure)
                      (format "The TLG's text and %s's differ here; no note."
                              (classicist-apparatus--whose
                               classicist-apparatus--store)))
                 (and (eq (plist-get entry :lemma-found) 'missing)
                      (format "Lemma not found in the text: filed by the \
apparatus' own line, %s." (plist-get entry :oct)))
                 (and (plist-get entry :oct)
                      (not (equal (plist-get entry :oct)
                                  (plist-get entry :cite)))
                      (format "The apparatus' line is %s." (plist-get entry :oct)))
                 (and meanings (string-join meanings "\n"))))
     "\n")))

(defun classicist-apparatus--render (visible shown)
  "Fill this bar with SHOWN, the entries about VISIBLE, the browser\\='s
citations in order.

A REFERENCE ONCE FOR SEVERAL NOTES ON ONE LINE, as an edition prints them.
The note wraps under itself and not under the reference, by `wrap-prefix\\='.
A note whose lemma was not found is marked `?\\=' and shown faintly."
  (let* ((labels (mapcar (lambda (item)
                           (concat
                            (classicist-apparatus--range-label
                             (plist-get item :from) (plist-get item :to))
                            (if (eq (plist-get (plist-get item :entry)
                                               :lemma-found)
                                    'missing)
                                "?" "")))
                         shown))
         (width (1+ (apply #'max 6 (mapcar #'length labels))))
         (indent (make-string width ?\s))
         (inhibit-read-only t)
         (last nil))
    (erase-buffer)
    (cl-loop for item in shown
             for label in labels
             do (let ((start (point))
                      (text (classicist-apparatus--text-of item))
                      (echo (classicist-apparatus--echo item)))
                  (if (equal label last)
                      (insert indent)
                    (insert-text-button label
                                        'face 'classicist-apparatus-cite
                                        'action #'classicist-apparatus--button
                                        'follow-link t
                                        'help-echo "Go to this line in the text")
                    (insert (make-string (- width (length label)) ?\s)))
                  (insert (if (cdr text)
                              (propertize (car text) 'face (cdr text))
                            (car text))
                          "\n")
                  (add-text-properties start (point)
                                       (list 'classicist-apparatus-item item
                                             'wrap-prefix indent))
                  (when (and echo (not (string-empty-p echo)))
                    (put-text-property (+ start (length label)) (1- (point))
                                       'help-echo echo))
                  (setq last label)))
    (when (null shown)
      (insert (propertize (cond ((not visible)
                                 "No lines of the text on the screen.")
                                (classicist-apparatus--tab
                                 (format "Nothing in the %s on these lines."
                                         (downcase
                                          (classicist-apparatus--tab-label
                                           classicist-apparatus--store
                                           classicist-apparatus--tab))))
                                (t "Nothing in this apparatus on these lines."))
                          'face 'shadow)))
    (setq header-line-format (classicist-apparatus--header (length shown)
                                                           visible))
    (goto-char (point-min))
    ;; THE WINDOW TOO, which keeps its own point and would otherwise stay
    ;; wherever it was in text that is no longer there.
    (dolist (window (get-buffer-window-list (current-buffer) nil t))
      (set-window-point window (point-min))
      (set-window-start window (point-min)))))

(defun classicist-apparatus--here ()
  "This bar\\='s tab among every edition\\='s, as (INDEX . TAB)."
  (cons (or (seq-position classicist-apparatus--stores classicist-apparatus--store
                          (lambda (a b) (equal (plist-get a :file)
                                               (plist-get b :file))))
            0)
        classicist-apparatus--tab))

(defun classicist-apparatus--show-tab (stores here)
  "Show HERE, (INDEX . TAB), of STORES in this bar.
THE STORE IS THE EDITION SHOWN: whose it is in the header, its sigla in
the help echo, its errata -- all of them read `classicist-apparatus--store\\='."
  (setq classicist-apparatus--stores stores
        classicist-apparatus--store (nth (car here) stores)
        classicist-apparatus--tab (cdr here)
        classicist-apparatus--items-cache
        (classicist-apparatus--items classicist-apparatus--store
                                     classicist-apparatus--tab)))

(defun classicist-apparatus--switch-tab (step)
  "Show the kind of note STEP tabs on from this one, round, across editions."
  (unless (derived-mode-p 'classicist-apparatus-mode)
    (user-error "Not in an apparatus bar"))
  (let* ((stores (or classicist-apparatus--stores
                     (list classicist-apparatus--store)))
         (tabs (classicist-apparatus--all-tabs stores))
         (here (or (seq-position tabs (classicist-apparatus--here)) 0)))
    (when (null (cdr tabs))
      (user-error "This work has only the one apparatus"))
    (let ((next (nth (mod (+ here step) (length tabs)) tabs)))
      (classicist-apparatus--show-tab stores next)
      (if (buffer-live-p classicist-apparatus--source)
          (classicist-apparatus--refresh classicist-apparatus--source)
        (classicist-apparatus--render nil nil))
      (message "%s" (classicist-apparatus--tab-title stores (car next)
                                                     (cdr next))))))

(defun classicist-apparatus-next-tab ()
  "Show the next kind of note: the apparatus, a commentary, the scholarship."
  (interactive)
  (classicist-apparatus--switch-tab 1))

(defun classicist-apparatus-previous-tab ()
  "Show the previous kind of note."
  (interactive)
  (classicist-apparatus--switch-tab -1))

(defun classicist-apparatus-open-link (&optional position)
  "Open where the note at POSITION, or point, points: a scholarship note\\='s
book or article, through the link OSEO gives -- the reader\\='s library\\='s,
if it was saved through one."
  (interactive)
  (let* ((item (get-text-property (or position (point))
                                  'classicist-apparatus-item))
         (href (plist-get (plist-get item :entry) :href)))
    (unless href
      (user-error "No link on this note"))
    (browse-url href)))

(defun classicist-apparatus-toggle-against ()
  "Switch every bar between the apparatus read against the text, and as printed.
See `classicist-apparatus-against\\='."
  (interactive)
  (setq classicist-apparatus-against (not classicist-apparatus-against))
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (when (and (derived-mode-p 'classicist-apparatus-mode)
                 (buffer-live-p classicist-apparatus--source))
        (classicist-apparatus--refresh classicist-apparatus--source))))
  (message (if classicist-apparatus-against
               "Apparatus read against the text"
             "Apparatus as printed")))

;;;;; Going to a line

(defun classicist-apparatus--button (button)
  "Go to the line of the entry BUTTON heads."
  (classicist-apparatus-goto (button-start button)))

(defun classicist-apparatus-goto (&optional position)
  "Go to the line in the text that the entry at POSITION, or point, is about.

ONLY AMONG THE LINES LOADED.  The browser holds what has been fetched, and an
entry is shown only when its line is on the screen -- so from the bar the
line is always there to be found.  A bar left showing an older page says so
rather than fetching."
  (interactive)
  (let ((item (get-text-property (or position (point))
                                 'classicist-apparatus-item))
        (source classicist-apparatus--source))
    (unless item
      (user-error "No entry here"))
    (unless (buffer-live-p source)
      (user-error "The text this bar followed is gone"))
    (let* ((from (plist-get item :from))
           (n (length from))
           (found
            (with-current-buffer source
              (save-excursion
                (goto-char (point-min))
                (let ((match (text-property-search-forward
                              'cit nil
                              (lambda (_ value)
                                (and value
                                     (equal (classicist-apparatus--align
                                             (classicist-apparatus--cit-tokens
                                              value)
                                             n)
                                            from))))))
                  (and match (prop-match-beginning match)))))))
      (if (not found)
          (message "%s is not among the lines loaded"
                   (classicist-apparatus--label from))
        (let ((window (get-buffer-window source t)))
          (if window
              (progn (select-window window)
                     (goto-char found))
            (pop-to-buffer source)
            (goto-char found)))))))

;;;;; Showing it

(defun classicist-apparatus--keep-tab (stores here)
  "HERE, (INDEX . TAB) of the stores a bar had, among STORES read again:
the same edition by its file and the same kind of note where they are
still there, else that edition\\='s apparatus, else the first."
  (let* ((old (nth (car here) classicist-apparatus--stores))
         (index (or (and old
                         (seq-position stores old
                                       (lambda (a b)
                                         (equal (plist-get a :file)
                                                (plist-get b :file)))))
                    0))
         (tab (and (member (cdr here)
                           (classicist-apparatus--tabs (nth index stores)))
                   (cdr here))))
    (cons index tab)))

(defun classicist-apparatus--revert (&rest _)
  "Read this bar\\='s stores again, every edition\\='s, and redraw."
  (let* ((store classicist-apparatus--store)
         (fresh (classicist-apparatus-read-all (plist-get store :corpus)
                                               (plist-get store :author)
                                               (plist-get store :work))))
    (when fresh
      (classicist-apparatus--show-tab
       fresh (classicist-apparatus--keep-tab fresh
                                             (classicist-apparatus--here))))
    (if (buffer-live-p classicist-apparatus--source)
        (classicist-apparatus--refresh classicist-apparatus--source)
      (classicist-apparatus--render nil nil))))

(defun classicist-apparatus--bar-for (browser store labels)
  "The bar for STORE, following BROWSER, made if need be.
LABELS are the browser\\='s names for its work\\='s levels.

ONE BAR TO A WORK, named as its store is.  Two browsers on one work share
it, and it shows whichever was last moved.  EVERY EDITION\\='S STORE is
read, and the edition the bar was showing stays shown."
  (let ((bar (get-buffer-create
              (format "*Apparatus %s%s-%s*"
                      (plist-get store :corpus)
                      (plist-get store :author)
                      (plist-get store :work))))
        (stores (or (classicist-apparatus-read-all (plist-get store :corpus)
                                                   (plist-get store :author)
                                                   (plist-get store :work))
                    (list store))))
    (with-current-buffer bar
      (unless (derived-mode-p 'classicist-apparatus-mode)
        (classicist-apparatus-mode))
      ;; AFTER THE MODE, which kills local variables.
      (classicist-apparatus--show-tab
       stores (if classicist-apparatus--stores
                  (classicist-apparatus--keep-tab stores
                                                  (classicist-apparatus--here))
                (cons 0 nil)))
      (setq classicist-apparatus--labels labels
            classicist-apparatus--source browser))
    (with-current-buffer browser
      (setq classicist-apparatus--bar bar))
    bar))

(defun classicist-apparatus--ask-direction ()
  "Ask which side, one character, and remember it for the session."
  (let ((char (read-char-choice
               "Apparatus: (l)eft (r)ight (a)bove (b)elow "
               (mapcar #'car classicist-apparatus--directions))))
    (setq classicist-apparatus--direction
          (cdr (assq char classicist-apparatus--directions)))))

(defun classicist-apparatus--action (browser-window)
  "The `display-buffer\\=' action for the bar beside BROWSER-WINDOW, or nil.

THE READER\\='S `apparatus\\=' ENTRY IN `classicist-display-actions\\=' FIRST,
then `classicist-apparatus-display-action\\='.  A side chosen this session
replaces the direction either gives, and its size is carried across to the
other axis: a third of the width on the right is a third of the height
below.

THE BROWSER\\='S WINDOW IS NAMED as the one to divide, unless the action
names one, so that the bar goes beside the text even when the command was
given from somewhere else."
  (let ((base (or (and (boundp 'classicist-display-actions)
                       (cdr (assq 'apparatus classicist-display-actions)))
                  classicist-apparatus-display-action)))
    (when base
      (let* ((functions (car base))
             (alist (cdr base))
             (direction classicist-apparatus--direction)
             (size (or (cdr (assq 'window-width alist))
                       (cdr (assq 'window-height alist)))))
        (when direction
          (setq alist
                (append (list (cons 'direction direction))
                        (when size
                          (list (cons (if (memq direction '(left right))
                                          'window-width
                                        'window-height)
                                      size)))
                        (seq-remove (lambda (cell)
                                      (memq (car cell)
                                            '(direction window-width
                                                        window-height)))
                                    alist))))
        (when (and (window-live-p browser-window)
                   (not (assq 'window alist)))
          (setq alist (cons (cons 'window browser-window) alist)))
        (cons functions alist)))))

(defun classicist-apparatus--show (bar browser-window)
  "Put BAR on the screen beside BROWSER-WINDOW, without selecting it."
  (let ((action (classicist-apparatus--action browser-window)))
    (if (fboundp 'classicist-display-buffer)
        (classicist-display-buffer bar :kind 'apparatus :action action
                                   :no-select t)
      (display-buffer bar (or action '(nil (inhibit-same-window . t)))))))

(defun classicist-apparatus--close (bar)
  "Put away every window showing BAR, as `quit-window\\=' would.
A window made for it is deleted, a frame made for it too, and a window it
merely borrowed goes back to what it showed before.  The buffer stays."
  (dolist (window (get-buffer-window-list bar nil t))
    (when (window-live-p window)
      (ignore-errors (quit-restore-window window 'bury)))))

;;;###autoload
(defun classicist-apparatus-bar (&optional move)
  "Show this work\\='s apparatus beside the text, or put it away.

THE ENTRIES FOR THE LINES ON THE SCREEN, and they follow the text: scroll,
page, add a page, and the bar changes with it.  Each reference is a button
to its line.

A TOGGLE.  Pressed again, with the bar showing, it is put away and stops
following.  From inside the bar it is put away too.

MOVE, a prefix argument, asks for a side -- left, right, above, below -- and
keeps the answer for the session, moving a bar already showing.

THE APPARATUS IS ONE IMPORTED, by `classicist-apparatus-import\\=', and the
header says whose it is."
  (interactive "P")
  (if (derived-mode-p 'classicist-apparatus-mode)
      (let ((source classicist-apparatus--source)
            (bar (current-buffer)))
        (when (buffer-live-p source)
          (with-current-buffer source (classicist-apparatus-follow-mode -1)))
        (classicist-apparatus--close bar))
    (let ((reference (classicist-apparatus--reference)))
      (unless reference
        (user-error "Not in a Diogenes browser, or a dump of a work"))
      (let* ((corpus (plist-get reference :corpus))
             (author (plist-get reference :author))
             (work (plist-get reference :work))
             (store (classicist-apparatus-read corpus author work)))
        (unless store
          (user-error
           (substitute-command-keys
            "No apparatus for %s %s:%s -- \\[classicist-apparatus-import] \
to import one")
           (upcase corpus) author work))
        (let* ((browser (current-buffer))
               (bar (classicist-apparatus--bar-for
                     browser store (plist-get reference :labels)))
               (shown (get-buffer-window bar t)))
          (cond
           ((and shown (not move))
            (classicist-apparatus-follow-mode -1)
            (classicist-apparatus--close bar)
            (message "Apparatus put away"))
           (t
            (when move
              (classicist-apparatus--ask-direction)
              (classicist-apparatus--close bar))
            (classicist-apparatus--show bar (selected-window))
            (classicist-apparatus-follow-mode 1)
            (classicist-apparatus--refresh browser))))))))

;;;; ------------------------------------------------------------------
;;;; KEYS

(defcustom classicist-apparatus-keys
  '((classicist-apparatus-bar . "C-c v v")
    (classicist-apparatus-import . "C-c v i")
    (classicist-apparatus-errata . "C-c v e")
    (classicist-apparatus-import-oseo . "C-c v o")
    (classicist-apparatus-answers . "C-c v a"))
  "The keys this file binds in a browser buffer, as (COMMAND . KEY).
Nil for a KEY binds nothing.  Consulted when the keys are installed, so set
it before the browser loads.

`v\\=' FOR VARIANTS, `C-c a\\=' and `C-c C-a\\=' being taken.  A key another
module has bound in the browser is left to it."
  :type '(alist :key-type function
                :value-type (choice key-sequence (const :tag "Unbound" nil)))
  :group 'classicist-apparatus)

;;;###autoload
(defun classicist-apparatus-install-keys ()
  "Bind `classicist-apparatus-keys\\=' in the browser.
Interactive, so that a reader who wakes the `apparatus\\=' feature in a
running Emacs need not restart."
  (interactive)
  (when (boundp 'classicist-browser-mode-map)
    (let ((map (symbol-value 'classicist-browser-mode-map)))
      (pcase-dolist (`(,command . ,key) classicist-apparatus-keys)
        (when key
          (let ((taken (keymap-lookup map key)))
            ;; A NUMBER is `lookup-key' saying a prefix of KEY is bound to
            ;; a command, which is taken as surely as KEY itself.
            (if (and taken (not (eq taken command)) (not (keymapp taken)))
                (message "classicist-apparatus: %s is %s already; not bound"
                         key taken)
              (keymap-set map key command))))))))

;; INSTALLED WHEN THE BROWSER LOADS, and only when the feature is awake.  The
;; cookie copies this into the generated autoloads, where it runs before this
;; file is loaded -- so it asks nothing of this file beyond a name, and
;; `classicist-apparatus-install-keys' is autoloaded and therefore nameable.
;;;###autoload
(with-eval-after-load 'classicist-browser
  (when (and (fboundp 'classicist-feature-p)
             (classicist-feature-p 'apparatus))
    (classicist-apparatus-install-keys)))

(provide 'classicist-apparatus)

;;; classicist-apparatus.el ends here
