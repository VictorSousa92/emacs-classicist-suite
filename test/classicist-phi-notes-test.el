;;; classicist-phi-notes-test.el --- tests of the notes in phi-notes  -*- lexical-binding: t; -*-

;;; Commentary:

;; A NOTES FOLDER MADE FOR EACH TEST, and the few functions of phi-notes that
;; the suite calls stood in for, in the shape they have there: the package is
;; not needed to run these.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'classicist-phi-notes)

(defvar phi-note-types)
(defvar phi-repository-alist)
(defvar phi-git-pull-before-new-note)

(defvar classicist-phi-test--dir nil "The notes folder of the test.")
(defvar classicist-phi-test--asked nil "What was asked, the last first.")
(defvar classicist-phi-test--pulls nil "Whether each number was taken with a pull.")

(defun classicist-phi-test--md (id title tags parent fields)
  "A markdown header, as `phi-md-header\=' writes it."
  (concat (format "---\ntitle: %S  \nid:\t%s  \n" title id)
          (mapconcat (lambda (f) (format "%s: %s  \n" (car f) (cdr f))) fields "")
          "tags: " (mapconcat (lambda (tag) (concat "#" tag)) tags " ")
          "\n...\n\n" (if parent (format "△[[%s]]" (alist-get 'id parent)) "○")
          "\n\n"))

(defun classicist-phi-test--org (id title tags parent fields)
  "An org header, as `phi-org-header\=' writes it."
  (concat (format "#+TITLE: %s\n#+ID: %s\n" title id)
          (if parent (format "#+UPLINK: %s\n" (alist-get 'id parent)) "")
          (format "#+FILETAGS: :%s:\n" (string-join tags ":"))
          (mapconcat (lambda (f) (format "#+%s: %s\n"
                                         (upcase (symbol-name (car f))) (cdr f)))
                     fields "")
          "\n"))

(defmacro classicist-phi-test--with (&rest body)
  "Run BODY with an empty notes folder and phi-notes stood in for."
  (declare (indent 0))
  `(let* ((classicist-phi-test--dir (make-temp-file "phi" t))
          (classicist-phi-test--asked nil)
          (classicist-phi-test--pulls nil)
          (counter 0)
          (phi-git-pull-before-new-note t)
          (phi-repository-alist (list (list "Notes" classicist-phi-test--dir)))
          (classicist-phi-repository "Notes")
          (classicist-phi-notes-directories nil)
          (classicist-phi-note-type 'tlg-text)
          (phi-note-types
           (list (list 'tlg-text
                       '(description . "TLG Text")
                       '(file-extensions "markdown")
                       '(extra-fields ref_tlg section line)
                       '(required-tags "π")
                       (cons 'header-function
                             (lambda (i ti ta p f)
                               (classicist-phi-test--md i ti ta p f))))
                 (list 'org-default
                       '(description . "Org file")
                       '(file-extensions "org")
                       (cons 'header-function
                             (lambda (i ti ta p f)
                               (classicist-phi-test--org i ti ta p f)))))))
     (cl-letf (((symbol-function 'classicist-phi--require) #'ignore)
               ((symbol-function 'phi-inc-counter)
                (lambda (&rest _)
                  (push phi-git-pull-before-new-note classicist-phi-test--pulls)
                  (format "%04d" (cl-incf counter))))
               ((symbol-function 'phi-mode) #'ignore)
               ((symbol-function 'phi-get-note-id-from-file-name)
                (lambda (file)
                  (let ((name (file-name-nondirectory file)))
                    (and (string-match "\\`[0-9]+" name) (match-string 0 name)))))
               ((symbol-function 'phi-read-tags)
                (lambda (&optional tags) (push "tags" classicist-phi-test--asked)
                  tags))
               ((symbol-function 'read-string)
                (lambda (prompt &optional initial &rest _)
                  (push prompt classicist-phi-test--asked) (or initial "")))
               ((symbol-function 'classicist-reference-to-string)
                (lambda (r) (concat "W" (plist-get r :work)
                                    (and (plist-get r :from)
                                         (format " %s" (plist-get r :from))))))
               ((symbol-function 'classicist-citation-abbreviation) #'ignore)
               ((symbol-function 'classicist-phi--open) #'identity))
       (unwind-protect (progn ,@body)
         (dolist (buffer (buffer-list))
           (when (and (buffer-file-name buffer)
                      (file-in-directory-p (buffer-file-name buffer)
                                           classicist-phi-test--dir))
             (with-current-buffer buffer (set-buffer-modified-p nil))
             (kill-buffer buffer)))
         (delete-directory classicist-phi-test--dir t)))))

(defun classicist-phi-test--note (corpus author work from &optional to all)
  "Make a note on FROM to TO of WORK, as from a browser; its buffer."
  (cl-letf (((symbol-function 'classicist-browser-reference)
             (lambda () (list :corpus corpus :author author :work work
                              :from from :to to))))
    (classicist-phi-note all)))

(defun classicist-phi-test--files ()
  "How many notes there are."
  (length (classicist-phi--note-files)))

(ert-deftest classicist-phi-notes-test-there-and-back ()
  "A note of any corpus and either format is found, and leads back.
Its work gets one note, however many are made on it."
  (pcase-dolist (`(,type ,corpus ,field)
                 '((tlg-text "tlg" "ref_tlg") (tlg-text "phi" "ref_phi")
                   (tlg-text "ddp" "ref_ddp")
                   (classicist-org-text "tlg" "ref_tlg")
                   (classicist-org-text "phi" "ref_phi")))
    (classicist-phi-test--with
      (setq classicist-phi-note-type type)
      (let ((buffer (classicist-phi-test--note corpus "0474" "005" '(1 2 3))))
        (classicist-phi-test--note corpus "0474" "005" '(1 2 3))
        (should (= 3 (classicist-phi-test--files)))
        (should (= 3 (length (classicist-phi--notes-on corpus "0474" "005"))))
        (should (equal "0001" (car (classicist-phi--work-note
                                    corpus "0474" "005"))))
        (with-current-buffer buffer
          (should (string-match-p (concat "^\\(#\\+\\)?" field ": 0474:005")
                                  (buffer-string)))
          (should (equal (classicist-phi--reference-from-fields)
                         (list :corpus corpus :author "0474" :work "005"
                               :levels '("1" "2" "3")))))
        ;; AN EMPTY FIELD IS EMPTY, and not the name of the next one.
        (with-current-buffer (find-file-noselect
                              (cdr (classicist-phi--work-note
                                    corpus "0474" "005")))
          (should-not (plist-get (classicist-phi--reference-from-fields)
                                 :levels)))))))

(ert-deftest classicist-phi-notes-test-types ()
  "A type is copied once to a corpus, and the one it is copied from is left."
  (classicist-phi-test--with
    (should (eq (classicist-phi--type-for "tlg") 'tlg-text))
    (let ((own (classicist-phi--type-for "phi")) (many (length phi-note-types)))
      (should (eq own (classicist-phi--type-for "phi")))
      (should (= many (length phi-note-types)))
      (should (equal (alist-get 'extra-fields (alist-get own phi-note-types))
                     '(ref_phi section line)))
      (should (equal (alist-get 'extra-fields (alist-get 'tlg-text phi-note-types))
                     '(ref_tlg section line))))
    (should-error (classicist-phi--type-for "none") :type 'user-error)))

(ert-deftest classicist-phi-notes-test-asked ()
  "A first note asks for a title and tags and no more, and pulls once."
  (classicist-phi-test--with
    (classicist-phi-test--note "tlg" "0001" "001" '(1 23) '(1 24))
    (should (equal classicist-phi-test--asked '("tags" "Title: ")))
    (should (equal classicist-phi-test--pulls '(nil t)))
    (classicist-phi-test--note "tlg" "0001" "001" '(1 23))
    (should (equal classicist-phi-test--pulls '(t nil t)))
    (setq classicist-phi-test--asked nil)
    (classicist-phi-test--note "tlg" "0001" "001" '(1 23) nil t)
    (should (= 5 (length classicist-phi-test--asked)))))

(ert-deftest classicist-phi-notes-test-left-unanswered ()
  "A question left unanswered leaves no note of the work behind."
  (classicist-phi-test--with
    (cl-letf (((symbol-function 'phi-read-tags)
               (lambda (&rest _) (signal 'quit nil))))
      (condition-case nil
          (classicist-phi-test--note "tlg" "0001" "001" '(1 23))
        (quit nil)))
    (should (= 0 (classicist-phi-test--files)))))

(ert-deftest classicist-phi-notes-test-no-passage ()
  "With no line at point there is no note, which would pass for the work's."
  (classicist-phi-test--with
    (should-error (classicist-phi-test--note "tlg" "0001" "001" nil)
                  :type 'user-error)
    (should (= 0 (classicist-phi-test--files)))))

(ert-deftest classicist-phi-notes-test-stroke-in-title ()
  "A title with a stroke in it is a file and not a directory."
  (classicist-phi-test--with
    (cl-letf (((symbol-function 'classicist-reference-to-string)
               (lambda (_) "A/B")))
      (classicist-phi-test--note "tlg" "0001" "001" '(1 23))
      (should (directory-files classicist-phi-test--dir nil "A-B"))
      (should (equal "A/B" (nth 3 (car (classicist-phi--notes-on
                                        "tlg" "0001" "001"))))))))

(ert-deftest classicist-phi-notes-test-order ()
  "Passages are ordered by number, also within a level."
  (let ((notes '(("" "1048a" "27" "") ("" "980a" "21" "") ("" "" "" "")
                 ("" "1048a" "3-9" "") ("" "1048a" "" ""))))
    (should (equal (mapcar (lambda (n) (concat (nth 1 n) "." (nth 2 n)))
                           (sort notes #'classicist-phi--index-less-p))
                   '("." "980a.21" "1048a." "1048a.3-9" "1048a.27")))))

(ert-deftest classicist-phi-notes-test-on-lines ()
  "Which notes touch the lines from 1.20 to 1.30."
  (let ((lines '((1 20) . (1 30))))
    (pcase-dolist (`(,section ,line ,on)
                   '(("1" "20" t) ("1" "30" t) ("1" "19" nil) ("1" "31" nil)
                     ("1" "5-20" t) ("1" "5-19" nil) ("1" "25-2.5" t)
                     ("1" "31-2.5" nil) ("1" "1-99" t) ("1" "" t) ("2" "" nil)
                     ("" "" nil)))
      (should (eq on (and (classicist-phi--on-lines-p
                           (list "f" section line "") lines)
                          t))))))

(ert-deftest classicist-phi-notes-test-list ()
  "The notes on the lines shown come first; two on one passage stay two."
  (classicist-phi-test--with
    (dolist (line '(2 40 40 7))
      (classicist-phi-test--note "tlg" "0001" "001" (list 1 line)))
    (let* ((rows (classicist-phi--choices
                  (classicist-phi--notes-on "tlg" "0001" "001")
                  '((1 35) . (1 45))))
           (ids (mapcar (lambda (r) (string-match "\\[\\([0-9]+\\)\\]" (car r))
                          (match-string 1 (car r)))
                        rows)))
      (should (equal ids '("0003" "0004" "0001" "0002" "0005")))
      (should (= 2 (cl-count-if (lambda (r) (string-prefix-p "•" (car r))) rows)))
      (should (= 5 (length (delete-dups (mapcar #'car rows)))))
      (pcase-dolist (`(,label . ,file) rows)
        (should (string-search (phi-get-note-id-from-file-name file) label))))))

(provide 'classicist-phi-notes-test)
;;; classicist-phi-notes-test.el ends here
