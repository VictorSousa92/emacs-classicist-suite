;;; classicist-browser-test.el --- tests of the browser's width  -*- lexical-binding: t; -*-

;;; Commentary:

;; THE LINES WHOLE UNDER OLIVETTI, olivetti being stood in for.  In a batch
;; Emacs a letter is one pixel, which makes the widths easy to follow.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'classicist-browser)

(defvar olivetti-mode)
(defvar olivetti-body-width)

(defmacro classicist-browser-test--with (width &rest body)
  "Run BODY in a browser under an olivetti set to WIDTH, in an 80-column window."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'olivetti-scale-width) #'identity)
             ((symbol-function 'olivetti-set-buffer-windows) #'ignore))
     (save-window-excursion
       (with-temp-buffer
         (let ((classicist-browser-mode-hook nil)
               (text-mode-hook nil))
           (classicist-browser-mode))
         (setq-local olivetti-mode t)
         (setq-local olivetti-body-width ,width)
         (set-window-buffer (selected-window) (current-buffer))
         ,@body))))

(defun classicist-browser-test--add (length)
  "Add a line of LENGTH letters, as a page does, and fit it."
  (goto-char (point-max))
  (let ((from (point)))
    (insert (make-string length ?a) "\n")
    (classicist-browser-fit-lines from (point))
    olivetti-body-width))

(ert-deftest classicist-browser-test-fit ()
  "The text is as wide as its longest line, and is not made narrower."
  (classicist-browser-test--with 50
    (should (= 50 (classicist-browser-test--add 40)))
    (should (= 62 (classicist-browser-test--add 60)))
    (should (= 62 (classicist-browser-test--add 30)))
    (should (= 72 (classicist-browser-test--add 70)))))

(ert-deftest classicist-browser-test-fit-heading ()
  "The heading with the edition is not one of the lines."
  (classicist-browser-test--with 50
    (insert (propertize (concat (make-string 75 ?h) "\n\n") 'diogenes-header t))
    (should (= 50 (classicist-browser-test--add 40)))
    (should (= 57 (classicist-browser-test--add 55)))))

(ert-deftest classicist-browser-test-fit-left-alone ()
  "A width set by hand stays, and so does everything with the option off."
  (classicist-browser-test--with 50
    (classicist-browser-test--add 60)
    (setq olivetti-body-width 45)
    (should (= 45 (classicist-browser-test--add 70)))
    ;; OFF AND ON AGAIN begins anew.
    (setq olivetti-mode nil)
    (classicist-browser-fit-lines)
    (setq olivetti-mode t)
    (classicist-browser-fit-lines)
    (should (= 72 olivetti-body-width)))
  (classicist-browser-test--with 50
    (let ((classicist-browser-fit-lines nil))
      (should (= 50 (classicist-browser-test--add 70))))))

(ert-deftest classicist-browser-test-fit-part-of-window ()
  "A width that is a part of the window is kept where it is enough."
  (classicist-browser-test--with 0.9
    (should (equal 0.9 (classicist-browser-test--add 40))))
  (classicist-browser-test--with 0.5
    (should (= 62 (classicist-browser-test--add 60)))))

(provide 'classicist-browser-test)
;;; classicist-browser-test.el ends here
