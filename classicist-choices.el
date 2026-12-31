;;; classicist-choices.el --- The suite's prompts, their choices clickable  -*- lexical-binding: t; -*-

;;; Commentary:

;; A PROMPT OF THE SUITE OR THE BASE -- an author, a work, a corpus, a lemma
;; -- shows its choices clickable, whatever draws them:
;;
;;   Vertico           `vertico-mouse-mode' for the prompt, and off again
;;                     after it, unless the reader had it on already
;;   Emacs's own       the list of choices, `*Completions*', shown from the
;;                     start, which Emacs makes clickable itself
;;
;; ONLY THE SUITE'S PROMPTS: a prompt is the suite's when the command that
;; opened it is named `classicist-', `diogenes-', `tei-', `diorisis-' or
;; `treebank-', or the buffer it was opened from has a mode named so.  The
;; second is for the search tab's buttons, which run as a click on a widget
;; and not as a command of the suite.
;;
;; `classicist-clickable-choices' turns it off.

;;; Code:

(require 'seq)

;; VERTICO IS NO DEPENDENCY OF THE SUITE, and is declared as the suite declares
;; Evil's and pdf-tools' functions: the check ignores a package not installed.
(declare-function vertico-mouse-mode "vertico-mouse" (&optional arg))

(defcustom classicist-clickable-choices t
  "Whether the choices of the suite's prompts can be clicked.
With Vertico, `vertico-mouse-mode' is on for such a prompt; with Emacs\\='s own
completion, the list of choices is shown from the start.  Other prompts are
left as they are."
  :type 'boolean
  :group 'classicist)

(defconst classicist-choices--prefixes
  '("classicist-" "diogenes-" "tei-" "diorisis-" "treebank-")
  "The beginnings of the names of the suite\\='s and the base\\='s commands and modes.")

(defun classicist-choices--ours-p (command buffer)
  "Whether a prompt opened by COMMAND from BUFFER is the suite\\='s or the base\\='s."
  (let ((named (lambda (symbol)
                 (and symbol (symbolp symbol)
                      (seq-some (lambda (prefix)
                                  (string-prefix-p prefix (symbol-name symbol)))
                                classicist-choices--prefixes)))))
    (or (funcall named command)
        (and (buffer-live-p buffer)
             (funcall named (buffer-local-value 'major-mode buffer))))))

(defun classicist-choices--done ()
  "Turn off what this prompt turned on."
  (when (fboundp 'vertico-mouse-mode)
    (vertico-mouse-mode -1)))

;;;###autoload
(defun classicist-choices--setup ()
  "Make this prompt\\='s choices clickable, if it is one of the suite\\='s."
  (when (and classicist-clickable-choices
             (classicist-choices--ours-p
              this-command
              (let ((window (minibuffer-selected-window)))
                (and (window-live-p window) (window-buffer window)))))
    (cond
     ;; VERTICO: its own mouse support, for this prompt alone, unless the
     ;; reader has it on already, in which case it stays as they left it.
     ((bound-and-true-p vertico-mode)
      (when (and (not (bound-and-true-p vertico-mouse-mode))
                 (require 'vertico-mouse nil t))
        (vertico-mouse-mode 1)
        (add-hook 'minibuffer-exit-hook #'classicist-choices--done nil t)))
     ;; EMACS'S OWN COMPLETION: the list shown at once, not after TAB.  Not
     ;; under another completion interface, which draws its own.
     ((and minibuffer-completion-table
           (not (bound-and-true-p helm-mode))
           (not (bound-and-true-p ivy-mode)))
      (minibuffer-completion-help)))))

;; AT EVERY PROMPT, as the lemma list is prepared at start-up: the form names
;; only an autoloaded function, and a hook is a list.
;;;###autoload
(add-to-list 'minibuffer-setup-hook #'classicist-choices--setup)

(provide 'classicist-choices)
;;; classicist-choices.el ends here
