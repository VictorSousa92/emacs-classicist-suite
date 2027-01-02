;;; diogenes-org-keys.el --- The keys of the passage notes -*- lexical-binding: t -*-

;; Copyright (C) 2026 Victor Sousa
;; Copyright (C) 2026 Victor Gonçalves de Sousa

;; Author: Victor Sousa
;; Keywords: classics, greek, latin, org, hypermedia

;; This file is not part of GNU Emacs.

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

;; A FILE OF THEIR OWN, which does not need org.  The note keys go into the
;; browser as soon as the browser has loaded, and the function that puts them
;; there was in `diogenes-org.el\=', which requires org.  So the first
;; `M-x diogenes\=' of a session loaded org, and with it all a configuration
;; hangs on org: 4.5 of the 7 seconds it took under Doom.  The commands the
;; keys run are autoloaded, and bring org with them when one is used.

;;; Code:

(defvar classicist-browser-mode-map)
(defvar org-mode-map)
(declare-function classicist-feature-p "classicist-groups" (feature))
(declare-function diogenes-org-notes "diogenes-org" (&optional all))
(declare-function diogenes-org-note "diogenes-org" ())
(declare-function diogenes-org-goto-passage "diogenes-org" ())

(defcustom diogenes-org-goto-key nil
  "Key in an org buffer for opening the passage a note is about.
Nil, which is the default, binds nothing.

IT WAS C-c C-x C-d, on the reasoning that C-c C-x is where org puts its less
common commands -- which is exactly why it is occupied: that key is
org-clock-display, and C-c C-x d, tried next, is org-insert-drawer.  A
binding already there is left alone and said so, so the command was unbound
and a reader was told twelve times in one session.

A PACKAGE SHOULD NOT PROMISE A KEY IN SOMEBODY ELSE'S MAJOR MODE.  Org has
its own ideas about its keymap and is entitled to them; a free key today is
a taken key after an org release.  So this binds nothing and a reader binds
it where they want it -- under Doom or Spacemacs the localleader is
uncontested and is what it is for, with the command bound there rather than
here.

The note commands in the browser are unaffected: they are in a keymap of
this package's own, where a default is ours to give."
  :type '(choice (const :tag "Bind nothing" nil) string)
  :group 'diogenes-org)


;;; Keys

(defcustom diogenes-org-notes-key "C-c C-y"
  "Key in the browser for the notes on what it is showing.  Nil binds nothing.

WHAT WAS LEFT.  Diogenes has taken a good deal of the `C-c\=' and a letter
space already -- `C-c C-a\=' goes to the analysis, `C-c C-b\=' to the browser,
`C-c C-l\=' to the lookup, `C-c C-c\=' looks a word up, `C-c C-o\=' opens the
dictionary, `C-c C-n\=' and `C-c C-p\=' turn the page, `C-c C-q\=' quits,
`C-c C-t\=' toggles the citations, and the editions package has `C-c C-r\=' for
the printed page.  `C-c C-y\=' is free, and near enough to nothing else to be
remembered.

A binding already there is left alone and said so, so choosing badly here
costs nothing but a message."
  :type '(choice (const :tag "Bind nothing" nil) string)
  :group 'diogenes-org)

(defcustom diogenes-org-note-key "C-c C-w"
  "Key in the browser for making a note.  Nil binds nothing.

`C-c C-w\=' for writing one.  Free in the browser, where org gives it to
`org-refile\=' -- but this is not an org buffer."
  :type '(choice (const :tag "Bind nothing" nil) string)
  :group 'diogenes-org)

;;;###autoload
(defun diogenes-org-install-keys ()
  "Put the note keys in the browser.  Idempotent.
A key already taken is left alone and said so, another module's binding being
its own business."
  ;; THE FEATURE FIRST, and fboundp before it: this function is autoloaded,
  ;; so it can run before classicist-groups has loaded, and absent the suite
  ;; it should do what it did before the list existed.
  (when (and (or (not (fboundp 'classicist-feature-p))
                 (classicist-feature-p 'notes))
             (boundp 'classicist-browser-mode-map))
    (dolist (pair (list (cons diogenes-org-notes-key #'diogenes-org-notes)
                        (cons diogenes-org-note-key #'diogenes-org-note)))
      (let* ((key (car pair))
             (command (cdr pair))
             (taken (and key (keymap-lookup classicist-browser-mode-map key))))
        (cond
         ((null key))
         ((eq taken command))
         ((and taken (not (numberp taken)))
          (message "Diogenes: %s is already %s, so %s is unbound"
                   key taken command))
         (t (keymap-set classicist-browser-mode-map key command))))))
  ;; AND IN ORG, for the way back.  `C-c C-d' is `org-deadline' out of the
  ;; box, so a binding already there is left alone and said so.
  (when (and diogenes-org-goto-key (boundp 'org-mode-map))
    (let ((taken (keymap-lookup org-mode-map diogenes-org-goto-key)))
      (cond
       ((eq taken #'diogenes-org-goto-passage))
       ((and taken (not (numberp taken)))
        (message "Diogenes: %s in org is already %s, so %s is unbound"
                 diogenes-org-goto-key taken 'diogenes-org-goto-passage))
       (t (keymap-set org-mode-map diogenes-org-goto-key
                      #'diogenes-org-goto-passage))))))

;;;###autoload
(with-eval-after-load 'classicist-browser
  (diogenes-org-install-keys))

;;;###autoload
(with-eval-after-load 'org
  (diogenes-org-install-keys))

(provide 'diogenes-org-keys)
;;; diogenes-org-keys.el ends here
