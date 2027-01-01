;;; classicist-links-test.el --- tests of the links in notes  -*- lexical-binding: t; -*-

;;; Commentary:

;; WHAT A LINK IN A NOTE IS READ AS, whichever of the package's two names it
;; was written under.  `make ert' runs them, without Diogenes and without
;; org-roam.

;;; Code:

(require 'ert)
(require 'diogenes-org)

(ert-deftest classicist-links-test-both-names-read ()
  "A reference is the same passage under either name, and under none."
  (dolist (diogenes-org-link-type '("classicist" "diogenes" "mine"))
    (dolist (type '("classicist:" "diogenes:" ""))
      (should (equal (diogenes-org--passage-parts
                      (concat type "passage:tlg:0059:030:327.a.5-327.b.4"))
                     '("tlg" "0059" "030" "327.a.5" "327.b.4")))))
  (let ((diogenes-org-link-type "mine"))
    (should (diogenes-org--passage-parts "mine:passage:tlg:0059:030:327.a.5"))
    (should-not (diogenes-org--passage-parts
                 "other:passage:tlg:0059:030:327.a.5"))))

(ert-deftest classicist-links-test-registered ()
  "Both names are followed and exported; only the one written stores."
  (dolist (own '("classicist" "diogenes"))
    (let ((diogenes-org-link-type own)
          (org-link-parameters (copy-tree org-link-parameters)))
      (diogenes-org-setup)
      (dolist (type '("classicist" "diogenes"))
        (should (eq (org-link-get-parameter type :follow)
                    #'diogenes-org-follow-link))
        (should (eq (org-link-get-parameter type :export)
                    #'diogenes-org-export-link))
        (should (eq (and (org-link-get-parameter type :store) t)
                    (equal type own)))))))

(ert-deftest classicist-links-test-ref-at-point ()
  "The passage of a note is found in its drawer and in its body."
  (let ((diogenes-org-link-type "classicist"))
    (dolist (type '("classicist" "diogenes"))
      (dolist (text '(":PROPERTIES:\n:ROAM_REFS: %s:passage:tlg:0059:030:374.d.5\n:END:\n#+title: A\n\nBody\n"
                      "A note, with [[%s:passage:tlg:0059:030:374.d.5][a link]].\n"))
        (with-temp-buffer
          (insert (format text type))
          (let ((org-mode-hook nil)) (org-mode))
          (goto-char (point-max))
          (should (equal (diogenes-org--passage-parts
                          (diogenes-org--ref-at-point))
                         '("tlg" "0059" "030" "374.d.5" nil))))))))

(provide 'classicist-links-test)
;;; classicist-links-test.el ends here
