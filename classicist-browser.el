;;; classicist-browser.el --- Corpus browser for diogenes.el -*- lexical-binding: t -*-

;; Copyright (C) 2024 Michael Neidhart
;; Copyright (C) 2026 Victor Gonçalves de Sousa
;;
;; Author: Michael Neidhart <mayhoth@gmail.com>
;; Keywords: classics, tools, philology, humanities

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

;; This file contains functions for browsing the Corpora that Diogenes can read

;;; Code:
(require 'cl-lib)
(require 'text-property-search)  ; prop-match-value, text-property-search-backward
(require 'seq)
(require 'diogenes-lisp-utils)
(require 'diogenes-dict-faces)          ; diogenes-browser-header
(require 'diogenes-perl-interface)
(require 'classicist-citation)

;; IN `diogenes.el', WHICH REQUIRES THIS FILE, so declared rather than
;; required.  `classicist-browser-lookup' calls whichever of the two the
;; passage's language names; both were assembled with `intern' until now, and
;; a declaration cannot cover a name that does not exist until it is called.
(declare-function classicist-parse-and-lookup-greek "classicist"
                  (word &optional dictionary))
(declare-function classicist-parse-and-lookup-latin "classicist"
                  (word &optional dictionary))

;; Called across files that cannot be required from here without a
;; cycle, and -- where the name is one of this package's own caches --
;; defined inside a `let', which the compiler does not count as a
;; definition at all.
(declare-function diogenes--select-author-num "diogenes-user-interface" (options &optional author-regex))
(declare-function diogenes--select-work-num "diogenes-user-interface" (options author))
(declare-function diogenes--select-passage "diogenes-user-interface" (options author work))
(declare-function classicist-lookup-in-dictionary "classicist-lookup" (&optional word dictionary))

;;;; --------------------------------------------------------------------
;;;; BROWSER
;;;; --------------------------------------------------------------------

;;; Simple commands
(defun classicist--browser-send-cmd (cmd)
  (let ((diogenes-process (or (get-buffer-process (current-buffer))
			      (error (format "No process in buffer %s!"
					     (current-buffer))))))
    (process-send-string diogenes-process (concat cmd "\n"))))

(defun classicist--browser-set-height (height)
  (interactive "NLines to display: ")
  (classicist--browser-send-cmd (number-to-string height)))

;; HERE, AND NOT IN `diogenes.el'.  A buffer-local option of the browser's,
;; defined in the entry point and read and set only in this file -- so this
;; file called up into the one that requires it, and got away with it because
;; the reads happen at run time.
;;
;; The same shape as `diogenes--perseus-path', the two Perl variables and the
;; two `-I' builders, and the last of them: afterwards this file's only
;; references into `diogenes.el' are a customize group and a docstring.
;;; The buffer's own state

;; ABOVE THE CODE THAT READS IT.  `--browser-page-lines' was
;; defined four hundred lines below its first reader, which the
;; compiler reports as a free variable -- the same forward
;; reference the options reorder fixed in `classicist-windows.el'.

(defvar-local classicist--browser-backwards nil
  "Whether the passage now arriving was fetched by paging BACKWARDS.
Read where point is placed and where a duplicate header is looked for: going
back, the text arrives above what is already there and the frontier is at the
foot rather than the head.

DEFINED HERE, AND THE MODE NO LONGER SAYS `make-local-variable\='.  It did,
and nothing defined the variable at all -- so `setq\=' made it a global on
first use, which works, and which the compiler reported as an assignment to a
free variable.  `defvar-local\=' does both jobs at once.")

(defvar-local classicist--browser-language nil
  "The language of the passage in this buffer, as Diogenes names it.
\"greek\" or \"latin\", set from the corpus when the passage is opened and read
by `classicist-browser-lookup\=' to choose which dictionary to parse against.

READ FROM `diogenes-perseus.el\=' TOO, behind a `boundp\=' -- and that guard
stays, because it is protecting against this whole file not being loaded,
which is a different thing from a variable not being defined.")

(defvar-local classicist--browser-first-insertion nil
  "Whether nothing has yet been put in this buffer.
The first text to arrive is not an addition to anything, so there is no
frontier to mark; every later one is.

A SINGLE DASH BEFORE, and it was internal all along: nothing outside this
file has ever touched it.")

(defvar-local classicist--browser-page-lines nil
  "How many lines the first page of this browser held.
The number to ask for when a page is turned: Diogenes chose the size of the
first page, it fitted the window, and what it held can be counted -- where the
window\='s own height cannot account for the three lines of header printed with
every fetch, nor for the lines that wrap because a citation precedes them.

Set once, when the first page arrives, and not again: a page that REPLACES
another must not grow, and counting what is shown each time made it grow -- `C-c
C-n\=' adds to the buffer, so thirty-four lines became fifty-nine and every press
asked for more than the last.")

(defvar-local classicist--browser-turned nil
  "Whether the text now arriving replaced the buffer rather than adding to it.
Read once, where point is placed: a page that was TURNED has no frontier -- the
whole of it is new -- so there is nothing to mark and the top is where to be.")

(defvar-local classicist--browser-replace nil
  "Whether the next text to arrive should replace what is in the buffer.
Set by the paging buttons, which turn the page where `C-c C-n\=' and `C-c C-p\='
add to it, and read by the filter.

A FLAG and not an `erase-buffer\=' in the command, because at the end of a work
Diogenes answers with nothing: a buffer emptied when the button was pressed
would leave a reader with neither the next page nor the one they were reading.
The filter erases when it has something to put there.")

(defvar-local classicist--browser-addition nil
  "The overlay marking what was last added, or nil.")

(defvar-local classicist--browser-output-buffer ""
  "Buffers the output of the diogenes browser output, if it is an
incomplete lisp expression.")

(defcustom classicist-browser-show-citations t
  "Whether to show embedded citations in the browser by default."
  :type 'boolean
  :group 'diogenes
  :local t)

(defcustom classicist-browser-page-lines nil
  "How many lines a page shows, and so when a page is turned.
Nil for as many as the first page Diogenes sent, which it sized to the window --
that being the honest measure, since the window\='s own height cannot account for
the three lines of header printed with every fetch nor for the lines that wrap
behind a citation.

A number to say it outright, which is worth doing where a reader wants the same
page whatever window the browser happens to be in."
  :type '(choice (const :tag "As long as the first page came" nil)
                 (integer :tag "This many lines"))
  :group 'diogenes)

(defcustom classicist-browser-add-lines 0.5
  "How much `C-c C-n\=' and `C-c C-p\=' add, as a fraction of a page or a count.

    0.5   half a page, which leaves the other half in view
    1.0   a whole page, the same as the header\='s buttons fetch
    15    fifteen lines, whatever a page happens to be

A FLOAT is a fraction and an INTEGER a count: `1.0\=' is a whole page and `1\=' is
one line.  Write the point where you mean a share of a page.

Of the page `classicist-browser-page-lines\=' gives, or of the first page Diogenes
sent where that is nil.  TRUNCATED, so a page of 33 halved adds 16 and the halves
meet -- rounding sent .5 up and added one line more than half.

The keys ADD where the header\='s buttons replace: half a page read on into keeps
your place on the screen, which is what they are for."
  :type '(choice (number :tag "A fraction of a page (below 1)")
                 (integer :tag "This many lines (1 or more)"))
  :group 'diogenes)

(defcustom classicist-browser-turn-keys
  '(("C-c C-<right>" . classicist-browser-page-forward)
    ("C-c C-<left>" . classicist-browser-page-backward))
  "Keys that TURN a page, as (KEY . COMMAND).
Turning replaces what is shown; `C-c C-n\=' and `C-c C-p\=' add to it.  Until these
existed a page could only be turned by clicking the header, which is no use to a
reader who does not use a mouse.

`C-c C-<right>\=' and `C-c C-<left>\=' by default.  The arrows are on every
keyboard, where PageDown and PageUp -- `<next>\=' and `<prior>\=', which came
first -- are not, or want a modifier of their own and make the sequence four keys
deep.

And they read well beside the keys that ADD: `C-c C-n\=' and `C-c C-p\=' go along
the text, `C-c C-<right>\=' and `C-c C-<left>\=' turn across it.

Set to nil to bind nothing.

`classicist-browser-install-turn-keys\=' after changing it, or restart."
  :type '(alist :key-type (string :tag "Key")
                :value-type (function :tag "Command"))
  :group 'diogenes)

;;;###autoload
(defun classicist-browser-install-turn-keys ()
  "Bind `classicist-browser-turn-keys\=' in the browser."
  (interactive)
  (when (boundp 'classicist-browser-mode-map)
    (dolist (cell classicist-browser-turn-keys)
      (when (and (car cell) (cdr cell))
        (condition-case error
            (keymap-set classicist-browser-mode-map (car cell) (cdr cell))
          (error (message "Diogenes: cannot bind %s: %s"
                          (car cell) (error-message-string error))))))))

(defcustom classicist-browser-page-margin 1
  "Lines held back when paging, beyond what wrapping accounts for.
The browser asks Diogenes for a number of TEXT lines, and what a reader sees is
SCREEN lines: a verse with its citation before it wraps in a narrow window, so
forty lines of text can want sixty lines of window.  How much wrapping the
current text does is measured rather than guessed -- see
`classicist-browser--lines-to-request\=' -- and this is the margin on top of it,
for the line the measurement cannot foresee."
  :type 'integer
  :group 'diogenes)

(defun classicist-browser--lines-to-request ()
  "How many lines to advance, so that nothing goes past unseen.

The number Diogenes is sent is an ADVANCE, and the page it answers with is its
own size rather than that number: a window 52 lines tall asked for 49 and was
given 34, and fifteen lines were skipped at every press.

So the measure is WHAT WAS SHOWN -- the lines now in the buffer, less the
overlap -- which cannot skip anything by construction.  The window is consulted
only for the first page, there being nothing yet to count, and then divided by
how much the text wraps, since a wrapped line takes more of the window than it
gives of the text.
The window\='s height less the overlap, divided by how much the text now in the
buffer wraps: a page whose lines take an average of one and a half screen lines
each should be asked for two thirds as many.

Measured from the buffer itself, so it follows the window\='s width, the font, and
the length of the citations this work carries, none of which can be known in
advance.  An empty buffer -- the first page -- has nothing to measure and is
asked for the plain height."
  (let ((shown (count-lines (point-min) (point-max))))
    (if (> shown 1)
        ;; A page is what a page turned out to be.
        (max 1 (- shown next-screen-context-lines
                  classicist-browser-page-margin))
      ;; The first page: the window, less what wrapping will cost.
      (let* ((height (max 1 (- (floor (window-screen-lines))
                               next-screen-context-lines
                               classicist-browser-page-margin)))
             (screen-lines (count-screen-lines (point-min) (point-max)))
             (factor (if (and (> shown 0) (> screen-lines shown))
                         (/ (float screen-lines) shown)
                       1.0)))
        (max 1 (floor (/ height factor)))))))

(defvar classicist-browser-key-page-fraction nil
  "Obsolete.  Use `classicist-browser-add-lines\=', which takes a fraction too.
Read where it is set, so a configuration written against it goes on working.")

(make-obsolete-variable 'classicist-browser-key-page-fraction
                        'classicist-browser-add-lines "diogenes.el 2026-08")

(defun classicist-browser--lines-to-add ()
  "How many lines `C-c C-n\=' and `C-c C-p\=' should ask for.
`classicist-browser-key-page-fraction\=' of the first page, and never less than
one."
  (let* ((page (or classicist-browser-page-lines
                   classicist--browser-page-lines
                   (max 1 (- (floor (window-screen-lines))
                             next-screen-context-lines))))
         ;; The obsolete option still answers where somebody set it.
         (how (or classicist-browser-key-page-fraction
                  classicist-browser-add-lines
                  0.5)))
    (max 1 (if (floatp how)
               ;; A FLOAT is a share of a page, an INTEGER a number of lines.
               ;; Not `(< how 1)': that made `1.0' -- a whole page -- into a
               ;; single line.
               ;;
               ;; TRUNCATED and not rounded: 33 halved is 16, and the halves
               ;; meet.  Rounding sent .5 up and added a line more than half.
               (truncate (* how page))
             (truncate how)))))

(defun classicist-browser-forward ()
  "Add the next half-page to what is shown.
Takes no prefix argument: how much to add is
`classicist-browser-key-page-fraction\=' of the first page, half of it by
default.  The text already there is kept -- this is for reading on without
losing your place, where the header\='s `forward\=' button turns the page
instead."
  (interactive)
  (setq classicist--browser-backwards nil)
  (goto-char (point-max))
  (classicist--browser-send-cmd
   (concat (number-to-string (classicist-browser--lines-to-add))
	   "n")))

(defun classicist-browser-backward ()
  "Load the previous page from the Diogenes browser.
Takes no prefix argument, as `classicist-browser-forward\=' takes none."
  (interactive)
  (setq classicist--browser-backwards t)
  (goto-char (point-min))
  (classicist--browser-send-cmd
   (concat (number-to-string (classicist-browser--lines-to-add))
	   "p")))

(defun classicist-browser-quit ()
  (interactive)
  (classicist--browser-send-cmd "q"))

(defun classicist-browser-forward-line (&optional N)
  (interactive "p")
  (forward-line N)
  (when (eobp) (classicist-browser-forward)))

(defun classicist-browser-backward-line (&optional N)
  (interactive "p")
  (forward-line (- N))
  (when (bobp) (classicist-browser-backward)))

(defun classicist-browser-beginning-of-buffer (&optional N)
  (interactive "^P")
  (when (and (not N) (bobp))
    (classicist-browser-backward))
  (beginning-of-buffer N))

(defun classicist-browser-end-of-buffer (&optional N)
  (interactive "^P")
  (when (and (not N) (eobp))
    (classicist-browser-forward))
  (end-of-buffer N))


;;; Utility commands
(defun classicist-browser-toggle-citations ()
  "Toggle display of the embedded citations in the Diogenes Browser."
  (interactive)
  (save-excursion
    (cond (classicist-browser-show-citations
	   (setq classicist-browser-show-citations nil)
	   (goto-char (point-min))
	   (let (cit-match)
	     (while (setq cit-match
			  (text-property-search-forward 'diogenes-citation))
	       (delete-region (prop-match-beginning cit-match)
			      (prop-match-end cit-match)))))
	  (t
	   (setq classicist-browser-show-citations t)
	   (goto-char (point-min))
	   (let (prop-change)
	     (while (and (setq prop-change
			       (next-single-property-change (point) 'cit))
			 (goto-char prop-change)
			 (not (eobp)))
	       (when-let* ((citation (get-text-property (point) 'cit)))
		 (insert (classicist--browser-format-citation citation)))))))))

(defcustom classicist-browser-join-broken-words t
  "Whether a word broken across two lines is joined before it is looked up.
A text may divide a word at the end of a line, and `C-c C-c\=' on either half
looked up that half -- `praeci\=' and `pitur\=' rather than `praecipitur\=', neither
of which any dictionary has.

It was off for a while, having shipped broken.  The first version read the wrong
text property -- the citation printed at the head of a line is marked
`diogenes-citation\=', not `cit\=', which is on the text -- and so took the
citation's own digits for the second half of the word: `captan-\=' followed by
`10.20.2.4 tem spiritus liquit\=' was looked up as `captan10\='.  With the citations
hidden it was worse: the loop that skipped them could not advance and Emacs
hung.

Both are mended and confirmed in use, in the Greek and the Latin both --
`captantem\=' in Seneca, `singulos\=' in a PHI text whose citation has four levels
-- so the default is on.  A reader meeting a divided word wants the word, and
having to know that an option exists before `C-c C-c\=' will find it is a poor
bargain for a fault that no longer happens.

Only where the buffer SAYS the word is divided: a hyphen at the end of the line,
or the record `C-c C--\=' leaves behind when it removes one.  A line merely
ending in the middle of a phrase is not evidence, and guessing there would join
two ordinary words as often as it mended a broken one.

The halves are joined for the lookup only; the buffer is not touched.
`C-c C--\=' (`classicist-browser-remove-hyphenation\=') is still there for joining
them in the text itself."
  :type 'boolean
  :group 'diogenes)

(defun classicist-browser--word-at-point-joined ()
  "The word at point, joined with its other half where the text divided it.
Returns nil where there is nothing to join, so a caller falls back on the
ordinary word at point.

TWO KINDS OF EVIDENCE, and nothing else counts.

A HYPHEN at the end of the line, which is the text saying so outright.

Or the record `classicist-browser-remove-hyphenation\=' leaves when it removes one:
it puts `hyphen-start\=' on the line that held the first half and `hyphen-end\=' on
the line that held the second, with the halves as their values.  So a buffer
whose hyphens have been removed still knows where they were, and a word already
joined in the text needs nothing done to it -- the property is how we can tell
that case from a word that was never divided at all.

A line that merely ends in the middle of a phrase is NOT evidence.  An earlier
draft guessed there, on the grounds that the next line began lower-case, and
would have joined two perfectly good words in verse as often as it mended a
broken one.  Where a text divides a word and prints no hyphen, this returns nil
and the reader gets the half -- which is what they got before, and honest."
  (save-excursion
    (let ((bounds (bounds-of-thing-at-point 'word)))
      (when bounds
        (let* ((start (car bounds))
               (end (cdr bounds))
               (word (buffer-substring-no-properties start end)))
          (goto-char end)
          ;; The word may or may not include the hyphen, depending on the
          ;; buffer's syntax table -- `thing-at-point' asks that table, and a
          ;; hyphen is a word constituent in some modes and not others.  So the
          ;; word is trimmed of a trailing hyphen and point put before it, and
          ;; the tests below need not care which happened.
          (when (string-suffix-p "-" word)
            (setq word (substring word 0 -1))
            (goto-char (1- end)))
          (cond
           ;; A hyphen at the end of the line.
           ((looking-at-p "-[ \t]*$")
            (classicist-browser--second-half word))
           ;; Or a line whose hyphen was REMOVED, with point on the first half:
           ;; `classicist-browser-remove-hyphenation' recorded that half as the
           ;; value of `hyphen-start', so the two agreeing is the evidence.
           ;;
           ;; Agreeing MATTERS.  That property is put on the whole line, so it
           ;; is there whether the word is still divided or has been joined --
           ;; and an earlier draft, taking its mere presence for `already
           ;; joined, do nothing', answered nil for a word that was still in
           ;; halves.  A word already joined reads `praecipitur' where the
           ;; property records `prae', they do not agree, and this falls through
           ;; to nil of itself: no clause is needed for it.
           ((and (equal (get-text-property (line-beginning-position)
                                           'hyphen-start)
                        word)
                 (looking-at-p "[ \t]*$"))
            (classicist-browser--second-half word))
           (t nil)))))))

(defun classicist-browser--second-half (first-half)
  "FIRST-HALF joined to the first word of the next line, or nil.
The citation is skipped: it is a text property, `cit\=', so whatever the reader
has chosen to show or hide, the line numbers are never taken for part of the
word."
  (save-excursion
    (forward-line 1)
    ;; Past the citation printed at the head of the line.  `diogenes-citation'
    ;; is the property that marks it -- `cit' is on the TEXT, carrying the
    ;; citation the words belong to, which is a different thing and the one this
    ;; first read.  Reading it meant the loop exited at once and the citation's
    ;; digits were taken for the word: `captan-' and `10.20.2.4 tem spiritus'
    ;; became `captan10'.
    ;;
    ;; BOUNDED, and that matters more than the property.  A loop whose progress
    ;; depends on `next-single-property-change' advancing should never be
    ;; written without a floor: with the citations hidden it did not advance,
    ;; and Emacs hung.  Ten steps is far more than a citation needs and is not
    ;; forever.
    (let ((steps 0)
          (limit (line-end-position)))
      (while (and (< steps 10)
                  (< (point) limit)
                  (get-text-property (point) 'diogenes-citation))
        (let ((next (next-single-property-change (point) 'diogenes-citation
                                                 nil limit)))
          ;; Not advancing is the hang: step over one character rather than
          ;; standing still, and let the count end it if even that fails.
          (goto-char (if (and next (> next (point))) next (1+ (point)))))
        (setq steps (1+ steps))))
    (skip-chars-forward " \t")
    ;; And past a citation the PROPERTY does not cover.  The loop above skips
    ;; what the browser marked `diogenes-citation'; a text may print its own
    ;; reference at the head of the line unmarked -- `pes-' followed by
    ;; `8.1.2.2 simum est' -- and there the loop stopped at the first digit and
    ;; `8' was taken for the second half.  Stripped of its non-letters by
    ;; `classicist-browser-lookup' that is `pes', which parses, which is why it
    ;; looked like no bug at all: the reader gets `pēs, masc nom/voc sg' for a
    ;; word that is `pessimum'.
    ;;
    ;; Only a reference SHAPED like one -- digits and dots, and whitespace
    ;; after it.  No text divides a word so that the remainder begins with a
    ;; digit, so nothing here can eat a real second half.  Bounded, like the
    ;; loop above: three is more than any citation needs.
    (let ((steps 0))
      (while (and (< steps 3)
                  (looking-at "[0-9]+\\(?:\\.[0-9]+\\)*[ \t]+"))
        (goto-char (match-end 0))
        (setq steps (1+ steps))))
    ;; And nothing to join to where the rest of the line is a citation and no
    ;; word follows it.
    (when-let* ((tail (bounds-of-thing-at-point 'word))
                ;; ON THIS LINE.  `bounds-of-thing-at-point' crosses a
                ;; newline, so at the end of a line that is nothing but a
                ;; citation it would reach down to the line after and join a
                ;; word two lines from the hyphen.
                ((< (car tail) (line-end-position)))
                (second (buffer-substring-no-properties (car tail) (cdr tail))))
      ;; A second half that is all digits is a citation, not a word: no text
      ;; divides a word so that the remainder is a number.
      ;;
      ;; The regex was written `"\\\\`[0-9.]+\\\\'"' -- four backslashes, the
      ;; docstring convention leaking into code -- so the string held `\\`'
      ;; and the pattern looked for a literal backslash before a backtick.
      ;; It could not match a number, and the guard had never once fired.
      (unless (string-match-p "\\`[0-9.]+\\'" second)
        (concat first-half second)))))

(defun classicist-browser-remove-hyphenation (&optional mark-with-vertical-bar)
  "Join all hyphenated words in the current Diogenes Browser Buffer."
  (interactive "P")
  (unless (eq major-mode 'classicist-browser-mode)
    (error "Not in a Diogenes Browser buffer!"))
  (with-undo-amalgamate
   (save-excursion
     (goto-char (point-min))
     (let (pos-a)
       (while (setq pos-a (and (re-search-forward "\\([^ <-]+\\)-\\s-*$" nil t)
			       (cons (match-beginning 1)
				     (match-end 1))))
	 (when-let* ((line-a (text-property-search-backward 'cit))
		     (line-b (text-property-search-forward 'cit nil nil t))
		     (pos-b  (and (goto-char (prop-match-beginning line-b))
				  (re-search-forward "\\S-+"
						     (point-max) t)
				  (cons (match-beginning 0)
					(match-end 0))))
		     (word-a (buffer-substring-no-properties (car pos-a)
							     (cdr pos-a)))
		     (word-b (buffer-substring-no-properties (car pos-b)
							     (cdr pos-b))))
	   (put-text-property (prop-match-beginning line-a)
			      (prop-match-end line-a)
			      'hyphen-start word-a)
	   (put-text-property (prop-match-beginning line-b)
			      (prop-match-end line-b)
			      'hyphen-end word-b)	
	   (delete-region (car pos-b) (1+ (cdr pos-b)))
	   (goto-char (cdr pos-a))
	   (delete-char 1)
	   (when mark-with-vertical-bar (insert-and-inherit "|"))
	   (insert-and-inherit word-b))
	 (goto-char (cdr pos-a)))))))

(defun classicist-browser-reinsert-hyphenation ()
  (interactive)
  (unless (eq major-mode 'classicist-browser-mode)
    (error "Not in a Diogenes Browser buffer!"))
  (with-undo-amalgamate
    (save-excursion
      (goto-char (point-min))
      (let (line-a line-b)
	(while (and (setq line-a (text-property-search-forward 'hyphen-start))
		    (setq line-b (text-property-search-forward 'hyphen-end)))
	  (let ((word-a (prop-match-value line-a))
		(word-b (prop-match-value line-b))
		(bol-a (prop-match-beginning line-a))
		(bol-b (prop-match-beginning line-b))
		(eol-a (prop-match-end line-a))
		(eol-b (prop-match-end line-b)))
	    (remove-text-properties bol-a eol-a '(hyphen-start nil))
	    (remove-text-properties bol-b eol-b '(hyphen-end nil))
	    (let ((prop-a (text-properties-at bol-a))
		  (prop-b (text-properties-at bol-b)))
	      (goto-char bol-b)
	      (insert (apply #'propertize (concat word-b " ")
			     prop-b))
	      (goto-char eol-a)
	      (re-search-backward (regexp-quote word-b))
	      (delete-char (length word-b))
	      (when (string= (buffer-substring (1- (point)) (point))
			     "|")
		(delete-char -1))
	      (insert (apply #'propertize "-"
			     prop-a)))))))))

(declare-function classicist--language-at-point "classicist-lookup" (&optional pos))

(defun classicist-browser-lookup ()
  "Lookup word at point, joined with its other half where the text divided it.
`C-c C-c\=' in the browser is this command and not the ordinary lookup, so the
joining had to be asked for here as well: hooking it into
`diogenes--word-at-point-for-lookup\=' left this key -- the one a reader actually
presses on a passage -- calling `thing-at-point\=' as before, and looking up
`captan\=' where the word is `captantem\='."
  (interactive)
  ;; NO WORD, NO LOOKUP.  `thing-at-point' answers nil where point is on
  ;; nothing -- the top of a freshly opened browser, a blank line between
  ;; paragraphs -- and `replace-regexp-in-string' wants a string, so the
  ;; reader got `Wrong type argument: arrayp, nil' and a backtrace where a
  ;; word would have done.
  (let ((word (or (and classicist-browser-join-broken-words
		       (classicist-browser--word-at-point-joined))
		  (thing-at-point 'word))))
    (unless word (user-error "No word at point"))
    ;; NAMED AND NOT ASSEMBLED.  It read `(intern (concat
    ;; "diogenes-parse-and-lookup-" classicist--browser-language))', which is a
    ;; reference no grep finds and no `declare-function' can cover -- the name
    ;; does not exist until the call is made.  Two consequences, and the second
    ;; is the one that would have shown:
    ;;
    ;; A RENAME CANNOT REACH IT.  These two are in `diogenes.el' and are not
    ;; moving, so it was safe; the same shape in the remap table above was not.
    ;;
    ;; AND A LANGUAGE THAT IS NEITHER gave `void-function
    ;; diogenes-parse-and-lookup-coptic' and a backtrace, where a message
    ;; would have done.  `classicist--browser-language' is set from the corpus,
    ;; and nothing promises it is one of two.
    ;;
    ;; AND NOT ONLY IN THE BROWSER.  This read `classicist--browser-language'
    ;; alone, which only the suite's browser sets -- so run in a search's
    ;; results, where a click or `C-c C-c' can bring it, it answered `No
    ;; lookup for language unknown' about a Greek word in a TLG result.
    ;; Where the browser says nothing, the language is asked as every other
    ;; lookup asks it (`classicist--language-at-point'): the word's script,
    ;; its text property, and the buffer's language, a results buffer's
    ;; among them.
    (funcall (pcase (or classicist--browser-language
                        (and (fboundp 'classicist--language-at-point)
                             (classicist--language-at-point)))
               ("greek" #'classicist-parse-and-lookup-greek)
               ("latin" #'classicist-parse-and-lookup-latin)
               (lang (user-error "No lookup for language %s"
                                 (or lang "unknown"))))
             (replace-regexp-in-string "[^[:alpha:]]" "" word))))

;;; Browser Mode
(defcustom classicist-browser-mouse-keys nil
  "Mouse gestures that look a word up, as (GESTURE . COMMAND).
Nil by default and off: clicking a word and getting a dictionary entry is not
what a reader expects of an Emacs buffer, and this is a package other people
use.

The mouse-1 gesture is safe to take.  Emacs fires it only on a click in place;
a drag is drag-mouse-1, so marking a passage still works, which matters because
a marked region is how a stretch of lines is named.

Any gesture will do and any command.  Point is moved to the click first,
whatever the command.  Call classicist-browser-install-mouse-keys after changing
this, or restart."
  :type '(alist :key-type (string :tag "Gesture")
                :value-type (function :tag "Command"))
  :group 'diogenes)

(defun classicist-browser--at-click (command)
  "COMMAND wrapped so that it acts on the word clicked.
Point does not follow a click of its own accord: mouse-1 ordinarily runs
mouse-drag-region, and that is what moves point.  Binding the gesture to
something else takes it away, so a command would look a word up where point
already was -- one clicks on a word and gets an entry for whatever one was
reading before.

Wrapped rather than asking each command to take an event, so that any command a
reader names works unchanged."
  (lambda (event)
    (interactive "e")
    (mouse-set-point event)
    (call-interactively command)))

;;;###autoload
(defun classicist-browser-install-mouse-keys ()
  "Bind the gestures in classicist-browser-mouse-keys in the browser.
Called at load and again after changing the option."
  (interactive)
  (when (boundp 'classicist-browser-mode-map)
    (dolist (cell classicist-browser-mouse-keys)
      (when (and (car cell) (cdr cell))
        (keymap-set classicist-browser-mode-map (car cell)
                    (classicist-browser--at-click (cdr cell)))))))

(defcustom classicist-browser-header-line t
  "Whether the browser carries a header line of its own.

    <-- back    forward -->    go to...    Plato, Cratylus

Clickable, and always visible: a header line does not scroll with the text, and
the browser replaces its whole contents on every page, so anything written INTO
the buffer would be swept away with it.  Which is why this is a header and not a
row of widgets at the foot, as the application has.

Nil for no header, and the keys do the same work: `C-c C-n\=' and `C-c C-p\=' page,
and `classicist-browser-goto-passage\=' asks where to go."
  :type 'boolean
  :group 'diogenes)

(defface classicist-browser-header-button
  '((t :inherit link))
  "Face for the clickable parts of the browser\='s header line."
  :group 'diogenes)

(defun classicist-browser--knows-its-work-p ()
  "Whether this browser records which work it is showing.
`classicist--browser-corpus\=' and its fellows come with the passage reference; a
version without that has no such variables, so they are asked for with `boundp\='
before they are read.  Everything that needs to name the work -- the header, and
`go to\=' -- asks this first."
  (and (boundp 'classicist--browser-corpus)
       (boundp 'classicist--browser-author)
       (boundp 'classicist--browser-work)
       classicist--browser-corpus
       classicist--browser-author
       classicist--browser-work))


(defface classicist-browser-addition-face
  '((t :inherit secondary-selection :extend t))
  "Face for the lines `C-c C-n\=' or `C-c C-p\=' has just added.
`secondary-selection\=' because that is what it is for -- a region marked for a
moment, which every theme styles and none styles loudly.  `:extend\=' so the
marking reaches the window\='s edge rather than the end of each line, several
lines otherwise making a ragged block."
  :group 'diogenes)


(defun classicist-browser--unmark-addition ()
  "Take the marking off what was added.
On `pre-command-hook\=', so the first thing a reader does -- a movement, a
lookup, anything -- clears it."
  (remove-hook 'pre-command-hook #'classicist-browser--unmark-addition t)
  (when (overlayp classicist--browser-addition)
    (delete-overlay classicist--browser-addition))
  (setq classicist--browser-addition nil))

(defun classicist-browser--mark-addition (from to backwards)
  "Put point at the frontier of the text between FROM and TO, and mark it.
BACKWARDS says which side the new text came from, and so which side the frontier
is on: reading forward, the join is at FROM and the new lines are below it;
reading back, the join is at TO and the new lines are above.

The marking goes at the next command.  A reader who has just asked for more text
is about to move, so `pre-command-hook\=' is the moment -- and it costs nothing
where a reader sits still and looks."
  (classicist-browser--unmark-addition)
  (goto-char (if backwards to from))
  ;; The new text on the side it came from: forward shows it below the frontier,
  ;; backward above.
  (condition-case nil
      (recenter (if backwards -2 1))
    (error nil))
  (setq classicist--browser-addition (make-overlay from to))
  (overlay-put classicist--browser-addition 'face
               'classicist-browser-addition-face)
  (overlay-put classicist--browser-addition 'evaporate t)
  (add-hook 'pre-command-hook #'classicist-browser--unmark-addition nil t))

(defun classicist-browser--page-size ()
  "How many lines a page is, for turning one.
The WINDOW\='s height, less `classicist-browser-page-margin\=', and no overlap: a page
that is REPLACED wants the lines after the ones you read, not two of them again.

Not what is shown, which was the first answer and made the request GROW: `C-c
C-n\=' adds to the buffer, so thirty-four lines became fifty-nine, every press
asked for more than the last, and the start or the end of a work came sooner each
time.  A window does not drift."
  ;; What the FIRST page held, which Diogenes sized and which fitted.  Neither
  ;; the window's height nor the lines now shown will do: the height ignores the
  ;; three lines of header printed with every fetch and the lines that wrap
  ;; behind a citation, and the count of what is shown grows, `C-c C-n' adding
  ;; to the buffer until every press asked for more than the last.
  (max 1 (or classicist-browser-page-lines
             classicist--browser-page-lines
             (- (floor (window-screen-lines))
                classicist-browser-page-margin))))

(defun classicist-browser-page-forward ()
  "Show the page after this one, in place of it.
Where `classicist-browser-forward\=' adds the next lines below what is there, this
replaces: the same number of lines, taken from after what is shown.  Nothing is
lost where there is no more text -- the buffer is emptied only when there is
something to put in it."
  (interactive)
  (setq classicist--browser-backwards nil
        classicist--browser-replace t
        classicist--browser-first-insertion t)
  (goto-char (point-max))
  (classicist--browser-send-cmd
   ;; `F' and not `n': see `diogenes--browse-interactively-script'.  Turning a
   ;; page moves the beginning as well as the end, the first line of the work no
   ;; longer being on the screen.
   (concat (number-to-string (classicist-browser--page-size)) "F")))

(defun classicist-browser-page-backward ()
  "Show the page before this one, in place of it.
The counterpart of `classicist-browser-page-forward\='."
  (interactive)
  (setq classicist--browser-backwards t
        classicist--browser-replace t
        classicist--browser-first-insertion t)
  (goto-char (point-min))
  (classicist--browser-send-cmd
   (concat (number-to-string (classicist-browser--page-size)) "B")))

(defcustom classicist-browser-goto-by-level t
  "Whether `classicist-browser-goto-passage\=' asks for a citation level by level.

Non-nil asks one question for each level the corpus names -- `Stephanus page\=',
then `section\=', then `line\=' -- so that a reader need not remember which
levels a work has, nor in what order, nor what separates them.  An empty answer
ends the citation, a passage naming fewer levels than the work has being
perfectly good.

Nil asks once, for the whole citation with full stops between its levels:
`327a.5\='.  Quicker for a reader who knows the form and is citing all day, and
the older behaviour.

Either way the whole may be typed at the first prompt: a separator in that
answer can mean nothing else, so `327a.5\=' is taken whole even when the levels
are being asked for one at a time."
  :type 'boolean
  :group 'diogenes)

(defcustom classicist-browser-lettered-levels
  '(("section" . "a"))
  "Levels whose first value is a LETTER, by the name the work gives them.

WHY A GUESS IS NEEDED AT ALL.  A citation one or more levels short is padded
with the beginning of each missing level, and a line begins at 1 while a
Stephanus section begins at `a\='.  Where the browser is already open the
shape is READ from the citation on screen and this is not consulted; it is
the FIRST opening that has nothing to read, and `1\=' for Plato\='s section is
nowhere in the corpus, so the corpus answers by opening the head of the work
-- which looks exactly like the page not being found.

WHICH IS THE BUG THIS EXISTS FOR: `bg\=', a Stephanus page, and the Republic
opening at 327a whatever page was asked for.

THE NAME IS NOT ENOUGH ON ITS OWN, and the entry may say so.  Plato and
Cicero both report a level called `section\=' and Plato\='s is lettered where
Cicero\='s is numbered, so an entry may be keyed by the author as well:

    (setq classicist-browser-lettered-levels
          \='((\"section\" . \"a\")              ; anywhere, unless overridden
            ((\"0474\" . \"section\") . \"1\")))  ; but Cicero\='s is numbered

An author-and-level entry wins over a bare level name.  Anything not named
here begins at 1, which is right for every numbered level and for the last
level of every work looked at, a line.

WHY A TABLE AND NOT A READING FROM THE CORPUS, which would scale to every
author and want no editing.  Because there is nothing to read: `seek_passage\='
in `Browser.pm\=' walks the text comparing what it was GIVEN against what it
passes, and

    next LEV unless $target{$lev};

skips a level it was given no target for.  So no starting value for a level
exists anywhere upstream -- the corpus knows where a work begins only by
arriving there.  Read once, so as not to be looked for again.

WHICH ALSO SAYS WHY THE PADDING WORKS, and it is not the values.  A citation
of one element should be found, unmatched levels being skipped -- and is not,
`%target\=' being keyed by level NUMBER and matched in reverse, so a lone
`327\=' can arrive as the lowest level rather than the highest: line 327 and
not Stephanus page 327.  Padding cures that by making every level explicit,
so its LENGTH matters more than the values it fills with.

TWO KINDS OF WORK THIS CANNOT HELP, both from the same function:

  A `*\='-PREFIXED LABEL IS NOT HIERARCHICAL and `seek_passage\=' skips it
  outright.  A work with one has fewer levels that count than labels, so the
  arithmetic of how many are missing is wrong for it and the padding will
  fill a level that is not there.

  AND SOME TEXTS ARE MATCHED STRICTLY -- Sextus Empiricus (`tlg0544\='),
  whose Adversus Mathematicos has books 1-6 after 7-11, and Plato\='s Spuria
  (`tlg0059038\='), where the Stephanus numbers jump about.  `seek_passage\='
  compares for equality in those rather than for `at least\=', so a citation
  that is nearly right finds nothing at all rather than the passage after
  it."
  :type '(alist :key-type sexp :value-type string)
  :group 'classicist-browser)

(defun classicist-browser--pad-levels (levels labels &optional author)
  "LEVELS with the last one filled in, where LABELS says one is missing.

THE CORPUS WILL NOT FIND A CITATION ONE LEVEL SHORT.  Aristotle is cited by
`Bekker page\=' and `line\=', and `1048b\=' alone dies INSIDE `seek_passage\='
-- not returning nil, dying -- so the browser process goes with it and the
reader sees `exited abnormally with code 255\='.  `1048b.1\=' opens the page.
An empty
answer at the `line\=' prompt means the beginning of that page, so that is what
is sent.

ONE LEVEL, AND THE LAST, AND ONLY `1\='.  The last level of every work looked at
is a line, and a line starts at 1 -- Bekker page and line; Stephanus page,
section and line; Book and line; actio, book, section and line.  The levels
ABOVE it are books, actiones and lettered sections, where 1 is a guess and not
a fact -- Cicero\='s first
`actio\=' is not 1 for a speech that has none, and Plato\='s `section\=' is a
letter.  So two or more levels missing is left alone, and falls back to the
head of the work as it did before.

FOR EVERY WAY IN, which is why this is here and not in the reader: the
level-by-level prompt, the whole-citation prompt, and a PASSAGE handed over by
another package all pass through `classicist-browser-goto-passage\='."
  (let* ((levels (classicist-browser--drop-blank-levels levels))
         (levels (classicist-browser--unglue-levels levels labels))
         (short (and labels levels (- (length labels) (length levels)))))
    (if (and short (> short 0))
        (append levels
                ;; EVERY MISSING LEVEL AND NOT ONE.  This filled exactly one,
                ;; which left `330' for Plato two short -- the section AND
                ;; the line -- so the padding never fired and the reader got
                ;; the head of the work.  A reader who names a page and
                ;; stops means the beginning of that page, however many
                ;; levels the work counts it in.
                (classicist-browser--level-starts (length levels)
                                                  (length labels)
                                                  labels author))
      levels)))

(defun classicist-browser--level-starts (have want &optional labels author)
  "Starting values for the levels from HAVE to WANT, as strings.
LABELS are the work\='s level names and AUTHOR its number, consulted through
`classicist-browser-lettered-levels\=' where there is no citation to read.

A LINE STARTS AT 1 AND A STEPHANUS SECTION AT `a\=', and the difference
cannot be had from the level\='s NAME: Plato and Cicero both report a level
called `section\=', and Plato\='s is lettered where Cicero\='s is numbered.  A
citation padded with 1 throughout therefore asked Plato for section 1, which
is nowhere in the corpus.

SO THE WORK IS ASKED, and it is already answering: the buffer is showing a
citation from the very work being jumped in, and
`classicist-browser-citation-at\=' gives its levels -- `(327 c 8)\=' in the
Republic, the section a letter and the line a number.  Whatever the shape of
that level there, the padding takes the same shape.

FAILING THAT, 1.  A buffer with no citation to read -- a work just opened, a
passage handed over by another package -- gets the answer that is right for
every numbered level and for every last level there is, a line."
  (let ((here (ignore-errors (classicist-browser-citation-at (point))))
        (out nil))
    (dotimes (i (- want have))
      (let* ((n (+ have i))
             (value (nth n here))
             (label (nth n labels)))
        (push
         (cond
          ;; THE BUFFER FIRST, where there is one: a citation on screen is a
          ;; fact about this very work, and beats any table.
          ((and value (string-match-p "\\`[a-zA-Z]\\'" (format "%s" value)))
           "a")
          (value "1")
          ;; AND THE TABLE WHERE THERE IS NOT -- the first opening, which had
          ;; nothing to read and answered `1' for a level that begins at `a'.
          ((and label (classicist-browser--lettered-start label author)))
          (t "1"))
         out)))
    (nreverse out)))

(defun classicist-browser--lettered-start (label author)
  "The start `classicist-browser-lettered-levels\=' gives LABEL for AUTHOR.
Nil where it names neither.  An author-and-level entry wins over a bare
level name, a name meaning different things in different authors."
  (or (and author
           (cdr (assoc (cons author label)
                       classicist-browser-lettered-levels)))
      (cdr (assoc label classicist-browser-lettered-levels))))

(defun classicist-browser--drop-blank-levels (levels)
  "LEVELS without the empty ones at the end.

A BLANK ANSWER IS NOT A LEVEL.  Naming a Bekker page and pressing return
past the line gave `(\"1048b\" \"\")\=' -- two levels for a work that counts
two, so nothing was short, nothing was padded, and the corpus was asked for
page 1048b at line nothing.  It answered by opening the head of the work,
which looked like the page not being found.

DROPPED HERE AND NOT IN THE READER, because there are three ways in -- the
level-by-level prompt, the whole-citation prompt, and a PASSAGE handed over
by another package -- and a blank is a blank in all of them.

FROM THE END ONLY.  A blank in the middle is a reader saying something about
the levels after it, and throwing it away would silently move them up one."
  (let ((levels (reverse (or levels '()))))
    (while (and levels
                (string-empty-p (string-trim (format "%s" (car levels)))))
      (setq levels (cdr levels)))
    (reverse levels)))

(defun classicist-browser--unglue-levels (levels labels)
  "LEVELS with a glued page and section taken apart, where that is what it is.

A STEPHANUS PAGE IS TWO LEVELS AND IS WRITTEN AS ONE.  Plato is cited `330a\=',
and that is a page and a section: the Republic reports `Stephanus page\=',
`section\=' and `line\='.  So a reader typing `330a\=' at the page prompt --
which is how anyone writes it -- gave ONE level for a work that wants three,
two short rather than one, and the padding below could not help.  The seek
found nothing and the browser opened the head of the work.

BY THE COUNT AND NOT BY THE AUTHOR.  The work has said how it is cited, so
the test is arithmetic: a single level, holding digits and then one letter,
for a work of three levels or more.  Aristotle is untouched -- `1048b\=' is
ONE level there, the page and its column together, which `Bekker page\=' and
`line\=' says by being two -- and a citation already in parts is untouched
whatever it holds.

Which is the same fault `classicist-books--levels\=' answers for a declared
book, and for the same reason: the corpus divides a citation where the
printed convention does not."
  (if (and labels
           (>= (length labels) 3)
           (= 1 (length levels))
           (string-match "\\`\\([0-9]+\\)\\([a-zA-Z]\\)\\'"
                         (format "%s" (car levels))))
      (list (match-string 1 (format "%s" (car levels)))
            (match-string 2 (format "%s" (car levels))))
    levels))

(defun classicist-browser--read-levels (labels)
  "A citation read one level at a time, as LABELS name them.

ASKED LEVEL BY LEVEL, and not all at once.  A citation is not one string but
several numbers, and which several depends on the work: Plato is cited by
Stephanus page, section and line, Aristotle by Bekker page, column and line,
and a historian by book, chapter and section.  A single prompt made the reader
remember both the order and the separators, and getting either wrong sent the
request to the wrong place -- or nowhere, the corpus refusing a citation with
too many levels in it.

The labels are the corpus\='s own, so the prompts are too: `Stephanus page\=',
then `section\=', then `line\='.  Where the corpus did not say them the levels
are simply numbered.

AN EMPTY ANSWER ENDS IT, so a reader who wants the top of a page gives the
page and presses return twice -- a citation may name as few levels as it
likes, and the corpus begins where it is told.

AND THE WHOLE MAY STILL BE TYPED AT THE FIRST PROMPT.  `1053a.15\=' at
`Bekker page:\=' is taken as the whole citation rather than as a page: a reader
who knows the form should not be made to answer three questions, and a
separator in the first answer can mean nothing else."
  (let* ((names (if labels
                    (mapcar #'string-trim labels)
                  (list "level 1" "level 2" "level 3")))
         (levels nil))
    (catch 'done
      (dolist (name names)
        (let ((answer (string-trim
                       (read-string
                        (format "%s%s: "
                                (capitalize (substring name 0 1))
                                (substring name 1))))))
          (when (string-empty-p answer)
            ;; NOTHING GIVEN: the citation ends here, and
            ;; `classicist-browser--pad-levels' fills the last level when
            ;; exactly one is missing -- so `1048b' and return is
            ;; `1048b.1', the beginning of that page, rather than a
            ;; citation the corpus dies on.
            (throw 'done nil))
          (if (and (null levels) (string-match "[.: ]" answer))
              ;; THE WHOLE CITATION AT THE FIRST PROMPT, which is what a
              ;; separator in it can only mean.
              (progn (setq levels (split-string answer "[.: ]+" t))
                     (throw 'done nil))
            (push answer levels)))))
    (nreverse levels)))

(defun classicist-browser-goto-passage (&optional passage)
  "Open this work at PASSAGE, asking for it when not given.
A citation as the work numbers itself -- `384a\=', `1.5.2\=', `1053a15\=' -- and not
a line of the buffer: the browser shows a stretch of a text, and where a reader
wants to be is a place in the WORK.  The levels this work uses are named in the
prompt where the corpus told us them.

The same Perl request `classicist-open-passage\=' makes, so the reader arrives with
the passage at the top rather than paged to."
  (interactive)
  (unless (derived-mode-p 'classicist-browser-mode)
    (user-error "Not in a Diogenes browser"))
  (unless (classicist-browser--knows-its-work-p)
    (user-error
     (concat "This browser does not record which work it is showing"
             " -- the passage reference is not in this version")))
  (let* ((labels (and (boundp 'classicist--browser-labels)
                      classicist--browser-labels))
         (levels
          (cond
           (passage (split-string (string-trim passage) "[.: ]+" t))
           (classicist-browser-goto-by-level
            (classicist-browser--read-levels labels))
           ;; ALL AT ONCE, the older way: the levels named in the prompt
           ;; where the corpus told us them, and full stops between.
           (t (split-string
               (string-trim
                (read-string
                 (if labels
                     (format "Go to (%s): "
                             (string-join (mapcar #'string-trim labels) ", "))
                   "Go to (levels separated by full stops): ")))
               "[.: ]+" t)))))
    (unless levels
      (user-error "No passage given"))
    (setq levels (classicist-browser--pad-levels levels labels))
    ;; Outermost level first, as Diogenes takes them.
    ;;
    ;; AND THIS BUFFER GIVEN UP FIRST, so that the new request lands in a
    ;; buffer of the same name rather than beside it.
    ;; `diogenes--get-fresh-buffer' NUMBERS a name that is taken, so every
    ;; jump left
    ;; `*diogenes-browser*' behind and opened `*diogenes-browser<1>*', then
    ;; `<2>', one orphan to a jump.  A reader notices it as the text scale
    ;; going back to nothing, the scale being buffer-local and the buffer
    ;; being new; the stranded buffers are the larger half of it.
    ;;
    ;; WHAT IS WORTH KEEPING IS CARRIED, which for now is the text scale.
    ;; `classicist-browser-mode' runs afresh in the new buffer and a major
    ;; mode kills buffer-local variables by definition, so nothing survives
    ;; that is not carried deliberately.
    (classicist-browser--reopen-at classicist--browser-corpus
                                   classicist--browser-author
                                   classicist--browser-work
                                   levels)))

(defun classicist-browser--reopen-at (corpus author work levels)
  "Open CORPUS AUTHOR WORK at LEVELS, in place of this browser.

THE BUFFER IS KILLED AND THE NAME REUSED, rather than the process being
pointed at the buffer that exists.  Which is the cruder of the two: the
browser's process, its filter and its buffer are made together by
`diogenes--start-perl\=', and untangling them is a change to the base.
Killing the buffer first costs one line and leaves no orphans.

THE SCALE IS CARRIED because it is the one thing a reader sets by hand and
notices the loss of.  Point is not: a jump is a request to be somewhere
else."
  (let ((scale (and (boundp 'text-scale-mode-amount) text-scale-mode-amount))
        (window (selected-window)))
    ;; KILLED BEFORE THE REQUEST, so the name is free when the new buffer is
    ;; made.  `kill-buffer' on a buffer with a live process would ask, so the
    ;; process goes first and without a question.
    (let ((process (get-buffer-process (current-buffer))))
      (when (process-live-p process)
        (set-process-query-on-exit-flag process nil)
        (delete-process process)))
    ;; KILLED BEFORE THE NEW REQUEST AND NOT AFTER.  Written the other way
    ;; round first, which changed nothing: the old buffer still held the name
    ;; when the new one was made, so it was numbered exactly as before and the
    ;; kill merely tidied up behind it.  CORPUS, AUTHOR, WORK and LEVELS are
    ;; arguments for this reason -- they are read from the buffer before it
    ;; goes, and nothing here touches it afterwards.
    (let ((old (current-buffer))
          (kill-buffer-query-functions nil))
      (kill-buffer old))
    (classicist-open-passage corpus author work levels)
    ;; AND THE SCALE PUT BACK, in whatever buffer the new browser landed in.
    (when (and scale (/= scale 0) (fboundp 'text-scale-set))
      (let ((buffer (if (window-live-p window)
                        (window-buffer window)
                      (current-buffer))))
        (with-current-buffer buffer
          (when (derived-mode-p 'classicist-browser-mode)
            (text-scale-set scale)))))))

(defun classicist-browser--header-button-runner (command)
  "COMMAND wrapped to run in the window whose header line was clicked.
A header-line click does not select the window, so a command run from one acts
on whatever buffer happened to be current: the paging buttons set their
buffer-local flags in another buffer, the filter read nil for them in the
browser, and the text arrived at the end as though `forward\=' had been pressed.

The event says which window it came from, and that is the one to work in."
  (lambda (event)
    (interactive "e")
    (let ((window (posn-window (event-start event))))
      (if (window-live-p window)
          (with-selected-window window
            (call-interactively command))
        (call-interactively command)))))

(defun classicist-browser--header-button (label help command)
  "LABEL as a clickable piece of a header line, running COMMAND."
  (let ((map (make-sparse-keymap))
        (command (classicist-browser--header-button-runner command)))
    ;; `header-line-format\=' takes its clicks through `mouse-1\=' on the string
    ;; itself; `follow-link\=' lets a reader who has `mouse-1-click-follows-link\='
    ;; use a plain click, as they would on any other button.
    (keymap-set map "<header-line> <mouse-1>" command)
    (keymap-set map "<header-line> <mouse-2>" command)
    (propertize label
                'face 'classicist-browser-header-button
                'mouse-face 'highlight
                'help-echo help
                'follow-link t
                'keymap map)))

(defun classicist-browser-header-line ()
  "The browser\='s header line: where to go, and what is being read.
Built afresh each time Emacs draws it, so it follows the buffer without anything
having to remember to update it -- which matters, the contents being replaced by
a Perl process on every page."
  (when classicist-browser-header-line
    (concat
     " "
     (classicist-browser--header-button
      "<-- back" "Turn back a page, replacing this one"
      #'classicist-browser-page-backward)
     "   "
     (classicist-browser--header-button
      "forward -->" "Turn forward a page, replacing this one"
      #'classicist-browser-page-forward)
     ;; Only where the browser records what it is showing.  Elsewhere there is
     ;; nothing to open, and a button that answers a click with an explanation
     ;; is worse than no button.
     (if (classicist-browser--knows-its-work-p)
         (concat "   "
                 (classicist-browser--header-button
                  "go to..." "Open this work at a citation"
                  #'classicist-browser-goto-passage))
       "")
     ;; And what is being read, where the browser knows: a reader who has
     ;; several open should not have to look at the text to tell which is which.
     (if (classicist-browser--knows-its-work-p)
         (format "   %s %s/%s"
                 classicist--browser-corpus
                 classicist--browser-author
                 classicist--browser-work)
       ""))))

(defvar classicist-browser-mode-map
  (let ((map (nconc (make-sparse-keymap) text-mode-map)))
    ;; Overrides of movement keys.  A remap catches the command NAMED and
    ;; nothing else: under evil in normal state the arrows are
    ;; `evil-previous-line' and `evil-next-line', so remapping `previous-line'
    ;; alone left a reader unable to page by arrow under Doom, where the browser
    ;; is in normal state -- while Spacemacs and a plain Emacs worked, having it
    ;; in Emacs state where the arrows ARE `previous-line'.
    ;;
    ;; The visual-line pair with them, being what the arrows run where
    ;; `visual-line-mode' is on; and `gg' and `G', which should page as `M-<'
    ;; and `M->' do.
    ;; WHOLE SYMBOLS IN THE TABLE, and not a suffix with the prefix put on
    ;; at load.  It read `(intern (format "diogenes-browser-%s" (cdr pair)))',
    ;; which is a name no rename can reach: rename the commands and this goes
    ;; on assembling the old ones, and the arrows stop working with no error
    ;; and nothing in the compile to say why.
    (dolist (pair '((previous-line             . classicist-browser-backward-line)
                    (next-line                 . classicist-browser-forward-line)
                    (evil-previous-line        . classicist-browser-backward-line)
                    (evil-next-line            . classicist-browser-forward-line)
                    (evil-previous-visual-line . classicist-browser-backward-line)
                    (evil-next-visual-line     . classicist-browser-forward-line)
                    (beginning-of-buffer       . classicist-browser-beginning-of-buffer)
                    (end-of-buffer             . classicist-browser-end-of-buffer)
                    (evil-goto-first-line      . classicist-browser-beginning-of-buffer)
                    (evil-goto-line            . classicist-browser-end-of-buffer)))
      (keymap-set map (format "<remap> <%s>" (car pair)) (cdr pair)))
    (keymap-set map "q" #'quit-window)
    (keymap-set map "C-c C-n"  #'classicist-browser-forward)
    (keymap-set map "C-c C-p"  #'classicist-browser-backward)
    ;; Actions
    (keymap-set map "C-c C-c" #'classicist-browser-lookup)
    (keymap-set map "C-c C-o" #'classicist-lookup-in-dictionary)
    (keymap-set map "C-c C-q" #'classicist-browser-quit)
    ;; Utilities
    (keymap-set map "C-c C--" #'classicist-browser-remove-hyphenation)
    (keymap-set map "C-c C-+" #'classicist-browser-reinsert-hyphenation)
    (keymap-set map "C-c C-t" #'classicist-browser-toggle-citations)
    map)
  "Basic mode map for the Diogenes Browser.")

(define-derived-mode classicist-browser-mode text-mode "Diogenes Browser"
  "Major mode to browse Diogenes' databases."
  ;; A line of its own, above the text: see
  ;; `classicist-browser-header-line'.
  (setq header-line-format '(:eval (classicist-browser-header-line)))
  ;; TEXT THAT CAME BEFORE THE WINDOW could not be measured: see
  ;; `classicist-browser-fit-lines'.
  (add-hook 'window-buffer-change-functions
            #'classicist-browser--fit-shown nil t)
  ;; AND A WIDTH THAT IS A PART OF THE WINDOW is less where the window is
  ;; less, and holds fewer letters where they are larger.
  (add-hook 'window-size-change-functions
            #'classicist-browser--fit-shown nil t)
  (add-hook 'text-scale-mode-hook #'classicist-browser-fit-lines nil t))


;;;; The lines whole, under olivetti

;; OLIVETTI SETS A BODY SO MANY COLUMNS WIDE, a column being a letter of the
;; frame's font.  Greek in another font is wider than that, and a line with its
;; citation in front is longer than the eighty a reader sets for prose: so the
;; printed line was broken and its last word stood alone below it.  Here the
;; lines are measured as they are drawn, and the body is made to hold the
;; longest.

(declare-function olivetti-scale-width "olivetti" (width))
(declare-function olivetti-set-buffer-windows "olivetti" ())
(defvar olivetti-mode)
(defvar olivetti-body-width)

(defcustom classicist-browser-fit-lines t
  "Whether olivetti\='s text is widened until no line of the browser is broken.
It is never made narrower than olivetti has it, nor wider than the window; and
a width set by hand in a browser, as with `olivetti-set-width\=', is left as it
is.  Nothing is done where `olivetti-mode\=' is off."
  :type 'boolean
  :group 'diogenes-browser)

(defvar-local classicist-browser--widths nil
  "Olivetti\='s width in this buffer, as (ITS-OWN . OURS).
OURS is what was last put there, so that any other is a reader\='s doing.")

(defun classicist-browser--longest-line (window from to)
  "The pixels the longest line between FROM and TO wants in WINDOW."
  (let ((truncate-lines t)
        (word-wrap nil))
    (car (window-text-pixel-size window from to 100000))))

(defun classicist-browser--text-start ()
  "Where the text begins, after the heading with the edition.
The heading may be broken: it is not the edition\='s line."
  (if (get-text-property (point-min) 'diogenes-header)
      (next-single-property-change (point-min) 'diogenes-header nil (point-max))
    (point-min)))

(defvar-local classicist-browser--longest nil
  "The columns the longest line measured in this buffer wants, or nil.")

(defun classicist-browser--measure (window from to)
  "Take the lines between FROM and TO into `classicist-browser--longest\='."
  (let ((column (* (frame-char-width (window-frame window))
                   ;; OLIVETTI SCALES ITS COLUMNS with the text, so the size
                   ;; the text is shown at is taken out again.
                   (/ (olivetti-scale-width 1000) 1000.0))))
    (setq classicist-browser--longest
          (max (or classicist-browser--longest 0)
               ;; TWO MORE: a line that fills its window to the last pixel is
               ;; continued all the same, and two margins are rounded.
               (+ 2 (ceiling (classicist-browser--longest-line window from to)
                             column))))))

(defun classicist-browser--too-narrow-p (width window)
  "Whether WIDTH, as olivetti has it, is too little for the longest line."
  (if (floatp width)
      (> (* (olivetti-scale-width classicist-browser--longest)
            (frame-char-width (window-frame window)))
         ;; A PART OF THE WHOLE WINDOW, with the margins olivetti has given it.
         (* width (- (window-pixel-width window)
                     (window-scroll-bar-width window))))
    (> classicist-browser--longest width)))

(defun classicist-browser-fit-lines (&optional from to)
  "Widen olivetti\='s text to the longest line in the buffer.
FROM and TO are where new text is, and only that is measured.  The text is not
made narrower again, so that it does not move from side to side as pages are
turned."
  (when (eq major-mode 'classicist-browser-mode)
    (if (not (bound-and-true-p olivetti-mode))
        (setq classicist-browser--widths nil)
      (let ((window (get-buffer-window nil t))
            (width (or olivetti-body-width (+ fill-column 2)))
            (start (classicist-browser--text-start)))
        (unless classicist-browser--widths
          (setq classicist-browser--widths (cons width width)))
        (when (and classicist-browser-fit-lines window
                   (< start (point-max)))
          (cond ((null classicist-browser--longest)
                 (classicist-browser--measure window start (point-max)))
                ((and from to (< from to))
                 (classicist-browser--measure window from to)))
          (when (and (equal width (cdr classicist-browser--widths))
                     (classicist-browser--too-narrow-p width window))
            (setcdr classicist-browser--widths classicist-browser--longest)
            (setq olivetti-body-width classicist-browser--longest)
            (olivetti-set-buffer-windows)))))))

(defun classicist-browser--fit-shown (window)
  "Fit the lines of the browser in WINDOW, which is new to it or has changed."
  (when (window-live-p window)
    (with-current-buffer (window-buffer window)
      (classicist-browser-fit-lines))))

(add-hook 'olivetti-mode-hook #'classicist-browser-fit-lines)


;;; Browser process filter

(defun classicist--browser-remove-duplicate-header (header)
  "Take out any header already in the buffer whose text is HEADER's.
Called before inserting one, so that paging leaves a passage with a single
header at its top rather than one at every place a fetch began.

Compared by TEXT, not by position: a reader who pages out of one work and into
another wants both headers, and only the repetition of one header is the
mistake."
  ;; TRIMMED before comparing.  The backwards path inserts a newline before the
  ;; header it is about to add, so one copy begins with a newline and the other
  ;; does not -- and `equal' on the two texts is then false for two copies of
  ;; one header, which is the only case this function exists to catch.  Nothing
  ;; else distinguishes them: the author, the work, the edition are the same
  ;; string.
  (let ((wanted (string-trim (substring-no-properties header)))
        (case-fold-search nil))
    (save-excursion
      (goto-char (point-min))
      (let (match)
        (while (setq match (text-property-search-forward 'diogenes-header t #'eq))
          (let ((start (prop-match-beginning match))
                (end (prop-match-end match)))
            (when (equal (string-trim
                          (buffer-substring-no-properties start end))
                         wanted)
              (delete-region start end)
              ;; The search\='s idea of where it is went with the text.
              (goto-char (min start (point-max))))))))))

(defun classicist--browser-format-header (header-lines)
  (propertize (concat (string-join header-lines
				   "\n")
		      "\n\n")
	      'diogenes-header t
	      'face 'diogenes-browser-header
	      'font-lock-face 'diogenes-browser-header
	      ;; 'read-only t
	      'front-sticky t
	      'rear-nonsticky t))

(defun classicist--browser-read-output (str)
  "Try to read a lisp expression from browser output.
If it is incomplete, buffer it and prepend it when called again."
  (let ((form (ignore-errors (read (concat classicist--browser-output-buffer
					   str)))))
    (cond ((and form (listp form))
	   (setq classicist--browser-output-buffer "") form)
	  (t (setq classicist--browser-output-buffer
		   (concat classicist--browser-output-buffer str))
	     nil))))

(defun classicist--browser-trim-citation (cit)
  "CIT cut back to as many levels as the work names, from the left.

DIOGENES SOMETIMES SENDS A LEVEL MORE.  The Statesman\\='s TLG citation is
Stephanus page, section and line, and from 268e6 on every line came as
\\=`(127 268 e 6)\\=': a fourth level, valued 127, in front.  Probably a
byte misread -- 127 is the most seven bits hold -- but whatever its cause it
is no level of the work, and everything that files by citation saw it: the
margin, the apparatus bar, the notes.  So a citation with more levels than
`classicist--browser-labels\\=' names keeps the last that many.  Where the
labels are not known, it is left as it came."
  (let ((n (length classicist--browser-labels)))
    (if (and (> n 0) (consp cit) (> (length cit) n))
        (last cit n)
      cit)))

(defun classicist--browser-filter (proc string)
  (when (buffer-live-p (process-buffer proc))
    (when-let* ((data (classicist--browser-read-output string)))
     (with-current-buffer (process-buffer proc)
       (seq-let (cit header &rest lines) data
	 (setq cit (classicist--browser-trim-citation cit))
	 ;; NOTHING THERE is a boundary and not an error.  Diogenes answers a
	 ;; request that runs past the start or the end of a work with a header
	 ;; and no lines, and a `error' here reached the reader as
	 ;; `error in process filter' -- for the ordinary case of having asked to
	 ;; go back further than the work goes.
	 (unless lines
	   (setq classicist--browser-replace nil)
	   (message "Nothing %s this passage"
		    (if (and (boundp 'classicist--browser-backwards)
			     classicist--browser-backwards)
			"before" "after")))
	 (when lines
	 (cond ((and (boundp 'classicist--browser-backwards)
		     classicist--browser-backwards)
		(cond (header (goto-char (point-min))
			      (newline)
			      (goto-char (point-min)))
		      (t (or (text-property-search-forward 'diogenes-header)
			     (goto-char (point-min))))))
	       (t (goto-char (point-max))))
	 ;; A page turned rather than added to: the buffer is emptied HERE,
	 ;; where there is text to put in it, and not when the button was
	 ;; pressed.  See `classicist--browser-replace'.
	 (when classicist--browser-replace
	   (setq classicist--browser-replace nil
		 classicist--browser-turned t)
	   (let ((inhibit-read-only t))
	     (erase-buffer))
	   (goto-char (point-min)))
	 (when header
	   ;; A HEADER ALREADY IN THE BUFFER, saying the same thing, is taken
	   ;; out.  Diogenes prints the header with every stretch it fetches, and
	   ;; paging backwards inserts the new stretch above the old: so the
	   ;; header that was at the top ends up in the middle of the text, three
	   ;; lines of `Plato Phil., Cratylus' between one verse and the next.
	   ;;
	   ;; Only where it says the SAME thing.  A reader who has paged out of
	   ;; one work and into another wants both headers -- that is the header
	   ;; doing its job -- and comparing the text is how to tell the two
	   ;; cases apart.
	   (classicist--browser-remove-duplicate-header
	    (classicist--browser-format-header header))
	   (insert (classicist--browser-format-header header)))
	 ;; The size of the first page, for turning one later.  Set once: see
	 ;; `classicist--browser-page-lines'.
	 (unless classicist--browser-page-lines
	   (setq classicist--browser-page-lines (length lines)))
	 (let ((pos (point)))
	   (dolist (alist lines)
	     (setcar alist (classicist--browser-trim-citation (car alist)))
	     (when classicist-browser-show-citations
	       (insert (classicist--browser-format-citation (car alist))))
	     (insert (propertize (format "%s\n" (cdr alist))
				 'cit (car alist))))
	  (set-marker (process-mark proc) (point-max))
	  (classicist-browser-fit-lines pos (point))
	  (cond (;; A page TURNED, which is tested FIRST: the paging buttons set
		 ;; `classicist--browser-first-insertion' as well, so a turned page
		 ;; would take that branch and leave this flag standing -- to
		 ;; misfire on the next ADDITION, sending point to the top and
		 ;; marking nothing.
		 ;;
		 ;; The whole buffer is new, so there is no frontier and nothing to
		 ;; mark; the top is where to be.
		 classicist--browser-turned
		 (setq classicist--browser-turned nil
		       classicist--browser-first-insertion nil)
		 (goto-char (point-min)))
		(classicist--browser-first-insertion
		 (setq classicist--browser-first-insertion nil)
		 (goto-char pos))
		;; A page ADDED: point to the join, and the new lines marked until
		;; the next keypress.
		(t (classicist-browser--mark-addition
		    pos (point)
		    (and (boundp 'classicist--browser-backwards)
			 classicist--browser-backwards)))))))))))


(defun classicist-open-passage (corpus author work &optional passage)
  "Open WORK of AUTHOR in CORPUS, at PASSAGE, asking nothing.
CORPUS is `tlg\=', `phi\=' and the rest; AUTHOR and WORK are the numbers as
strings; PASSAGE is a list of strings, as `classicist-citation-from-key\=' returns,
or nil for the beginning of the work.

PUBLIC, and non-interactive, which is the point of it.  `diogenes-browse-tlg\='
and its siblings ask `Specify passage?\=' and then for each level in turn --
right for a reader choosing where to go, and no use to anything holding a
reference already.  A link that asked four questions before opening would not be
a link.

It is also the boundary a separate package should call.  `classicist--browse-work\='
is private: the two hyphens say that its name and its arguments are nobody
else\='s business, and a package outside this one calling it would break silently
on a rename."
  (classicist--browse-work (list :type corpus)
                         (nconc (list author work)
                                (copy-sequence passage))))


;; `:citation' is added after the fact, `classicist-reference-to-string' needing
;; the reference it goes into.  A separate call rather than a fourth key, so
;; that a caller wanting only the numbers pays nothing for the abbreviations.

(defun classicist--browse-work (options passage)
  "Function that browses a work from the Diogenes Databases.

Passage has to be a list of strings containing the four digit
number of the author and the number of the work."
  (with-current-buffer (diogenes--start-perl
			"browser"
			(diogenes--browse-interactively-script options passage)
			#'classicist--browser-filter
			;; NO SENTINEL, and NO-DISPLAY: the base pops to the
			;; buffer the moment the process is made, which gave
			;; two windows on one buffer once this function
			;; displayed it properly.  Placing it is ours to do,
			;; and the with-current-buffer below needs no display
			;; to make the buffer current.
			nil t)
    (classicist-browser-mode)
    (setq classicist--browser-first-insertion t)
    (setq classicist--browser-language
	  (pcase (plist-get options :type)
	    ("tlg" "greek")
	    ("phi" "latin")))
    ;; What this buffer is reading.  PASSAGE begins with the author and the
    ;; work, whatever else follows: `classicist--browse-database' builds it as
    ;; `(nconc (list author work) passage)'.
    (setq classicist--browser-corpus (plist-get options :type))
    (setq classicist--browser-author (car passage))
    (setq classicist--browser-work (cadr passage))
    (setq classicist--browser-passage (cddr passage))
    ;; And what the levels are called, which is what lets a citation be
    ;; written the way a reader would write it.  Guarded: a work whose labels
    ;; Perl will not give is still browsable, and a reference from it renders
    ;; plainly rather than not at all.
    (setq classicist--browser-labels
          (ignore-errors
            (diogenes--get-work-labels (list :type (plist-get options :type))
                                       (list (car passage) (cadr passage)))))
    ;; AND SHOWN DELIBERATELY, which it never was.  Nothing here displayed
    ;; the buffer -- it appeared by whatever means, and the suite placement
    ;; layer was never consulted.  Which is why frames and the startup-screen
    ;; rule both missed the browser while Diorisis and the lookups obeyed
    ;; them: they are consulted for buffers the suite displays, and this one
    ;; it did not.
    ;;
    ;; THE BUFFER IS STILL RETURNED, callers expecting it.
    (if (fboundp 'classicist-display-buffer)
        (classicist-display-buffer (current-buffer) :kind 'browser)
      (pop-to-buffer (current-buffer)))
    (current-buffer)))

(defun classicist--browse-database (type &optional author work)
  "Select a specific passage in a work from a diogenes database for browsing.
Uses the Diogenes Perl module."
  (let* ((author (or author
		     (diogenes--select-author-num (list :type type))))
	 (work (or work
		   (diogenes--select-work-num (list :type type)
					      author)))
	 (asked (when (y-or-n-p "Specify passage? ")
		  (diogenes--select-passage (list :type type)
					    author
					    work)))
	 ;; PADDED HERE TOO, this being the one way in that did not.
	 ;;
	 ;; `diogenes--select-passage' stops at the first blank answer and
	 ;; returns what it has -- `("1048a")' for a reader who names a Bekker
	 ;; page and no line -- on the belief, which its docstring states, that
	 ;; a passage of one level is perfectly good and Diogenes opens it at
	 ;; its beginning.  It is not: the Metaphysics counts two levels, and
	 ;; one short is a citation `seek_passage' does not find, so the
	 ;; browser opens the head of the work instead.
	 ;;
	 ;; Which is the same fault `classicist-browser-goto-passage' had and
	 ;; the same cure, so the same function does it: three ways in went
	 ;; through `classicist-browser--pad-levels' and this was the fourth.
	 (labels (ignore-errors
		   (diogenes--get-work-labels (list :type type)
					      (list author work))))
	 ;; THE AUTHOR IS PASSED, which is the whole of the first-opening fix:
	 ;; there is no browser buffer yet, so the shape of a missing level can
	 ;; only come from `classicist-browser-lettered-levels', and that is
	 ;; keyed by the author as well as the level name.
	 (passage (if (and asked labels)
		      (classicist-browser--pad-levels asked labels author)
		    asked)))
    (classicist--browse-work (list :type type) (nconc (list author work)
						    passage))))


;;;; --------------------------------------------------------------------
;;;; DUMPER
;;;; --------------------------------------------------------------------

(defun classicist--dump-from-database-sentinel (process event)
 "Sentinel for the Diogenes Dumper. Its main function is to
initialize post-processing after termination."
 (with-current-buffer (process-buffer process)
   (pcase event
     ("finished\n"
      (goto-char (point-max))
      (set-mark (point))
      (re-search-backward "^[[:alpha:]]+")
      (beginning-of-line)))))

(defun classicist--dump-work (options passage)
  "Function that dumps a work from the Diogenes Databases.

Passage has to be a list of strings containing the four digit
number of the author and the number of the work."
  (diogenes--start-perl "dump"
			(diogenes--browser-script
			 (append options '(:browse-lines 100000000))
			 passage)
			nil
			#'classicist--dump-from-database-sentinel))
;; $query->{browser_multiple} = 100000000

(defun classicist--dump-from-database (type &optional author work)
  "Dump a work from a Diogenes database in its entirety.
Uses the Diogenes Perl module."
  (let* ((author (or author
		     (diogenes--select-author-num `(:type ,type))))
	 (work (or work
		   (diogenes--select-work-num `(:type ,type)
					      author))))
    (classicist--dump-work `(:type ,type) (list author work))))

;; The names that moved are answered in `diogenes-browser-compat.el' and in
;; `classicist-obsolete.el', and not here: a rename of this
;; file's own code is a `sed' over this file, and a `sed'
;; that reaches an alias makes it point at itself.
;;
;; BOTH REQUIRED FROM HERE, and that is temporary.  The
;; public names want loading by the suite's entry point, and
;; `classicist.el' does not exist yet; until it does, a
;; reader who has set `diogenes-window-behaviour' needs
;; something to load the alias, and this is the only file
;; they are certain to have loaded.
(require 'diogenes-browser-compat)
(require 'classicist-obsolete)

(provide 'classicist-browser)


;;; classicist-browser.el ends here

