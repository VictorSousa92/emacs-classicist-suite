;;; classicist-wiktionary-test.el --- tests of what leads to Lane  -*- lexical-binding: t; -*-

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'classicist-wiktionary)
(require 'classicist-lane)

(defmacro classicist-wiktionary-test--with (&rest body)
  "Run BODY with a few entries as the Wiktionary, and no Glossarium."
  (declare (indent 0))
  `(progn
     (skip-unless (and (fboundp 'sqlite-available-p) (sqlite-available-p)))
     (let* ((folder (make-temp-file "wiktionary" t))
            (classicist-wiktionary-directory folder)
            (classicist-wiktionary--connection nil)
            (db (sqlite-open (expand-file-name "wiktionary.db" folder))))
       (unwind-protect
           (cl-letf (((symbol-function 'classicist-glossga-available-p) #'ignore))
             (sqlite-execute db "CREATE TABLE entry (id, word, pos, head, senses, etymology, of, source, root)")
             (sqlite-execute db "CREATE TABLE form (key, rank, entry)")
             (dolist (entry
                      '((1 "تولد" "verb" "تَوَلَّدَ • (tawallada) V" "to be born" "" nil nil "و ل د")
                        (2 "متولد" "adj" "مُتَوَلِّد • (mutawallid)" "active participle of تَوَلَّدَ" "" "تولد" nil nil)
                        (3 "ههنا" "adv" "هٰهُنَا • (hāhunā)" "here\n\tin this place" "" nil nil nil)
                        (4 "هاهنا" "adv" "هَاهُنَا" "alternative spelling of هٰهُنَا" "" "ههنا" nil nil)))
               (sqlite-execute db "INSERT INTO entry VALUES (?,?,?,?,?,?,?,?,?)" entry))
             (dolist (form '(("تولد" 0 1) ("متولد" 1 1) ("يتولد" 2 1) ("متولد" 0 2)
                             ("ههنا" 0 3) ("هاهنا" 0 4)))
               (sqlite-execute db "INSERT INTO form VALUES (?,?,?)" form))
             (sqlite-close db)
             ,@body)
         (when (sqlitep (cddr classicist-wiktionary--connection))
           (sqlite-close (cddr classicist-wiktionary--connection)))
         (delete-directory folder t)))))

(ert-deftest classicist-wiktionary-stems ()
  (should (equal (mapcar #'car (classicist-wiktionary--stems "والمتولدة"))
                 '("والمتولده" "والمتولد" "المتولده" "المتولد" "متولده" "متولد")))
  (should (equal (cdr (assoc "متولد" (classicist-wiktionary--stems "المتولد"))) t))
  (should-not (cdr (assoc "متولد" (classicist-wiktionary--stems "ومتولد"))))
  ;; AS THE INDEX HAS THEM.
  (should (equal (classicist-wiktionary--key "أَداة") "اداه"))
  ;; NOT BELOW THREE, and the future before a present alone.
  (should-not (assoc "من" (classicist-wiktionary--stems "ومن")))
  (should (assoc "يكون" (classicist-wiktionary--stems "سيكون")))
  (should-not (assoc "فاد" (classicist-wiktionary--stems "سفاد"))))

(ert-deftest classicist-wiktionary-roots ()
  (should (equal (classicist-wiktionary--root "sfd") "سفد"))
  (should (equal (classicist-wiktionary--root "šyʾ") "شيا"))
  (should-not (classicist-wiktionary--root "ʾrsṭwṭʾlys"))
  (should-not (classicist-wiktionary--root nil))
  (should (classicist-wiktionary--of-root-p "بين" "المباينة"))
  (should (classicist-wiktionary--of-root-p "شفف" "المشفّ"))
  (should-not (classicist-wiktionary--of-root-p "فدي" "سماء")))

(ert-deftest classicist-wiktionary-finds ()
  (classicist-wiktionary-test--with
    (cl-flet ((words (word) (mapcar (lambda (entry) (plist-get entry :word))
                                    (car (classicist-wiktionary--find word)))))
      (should (equal (words "المتولّد") '("متولد" "تولد")))
      (should (equal (words "ويتولد") '("تولد")))
      ;; AFTER THE ARTICLE no verb with its person.
      (should-not (words "اليتولد"))
      (should (equal (words "هاهنا") '("هاهنا" "ههنا")))
      (should-not (words "كتاب")))
    (should (equal (classicist-wiktionary--leads "المتولدة")
                   '(("مُتَوَلِّد" "تَوَلَّدَ") "ولد")))
    (with-temp-buffer
      (should (classicist-wiktionary--insert "هاهنا"))
      (should (string-search "here\n      in this place\n" (buffer-string)))
      (should (equal (plist-get (get-text-property (1- (point-max))
                                                   'classicist-arabic-parse-lemma)
                                :lemma)
                     nil)))
    (with-temp-buffer
      (should-not (classicist-wiktionary--insert "كتاب"))
      (should (= (point-min) (point-max)))))
  ;; WITHOUT THE FILE, nothing and no error.
  (let ((classicist-wiktionary-directory "/nowhere"))
    (cl-letf (((symbol-function 'classicist-glossga-available-p) #'ignore))
      (should-not (classicist-wiktionary--find "كتاب")))))

(ert-deftest classicist-wiktionary-leads-to-lane ()
  (cl-letf (((symbol-function 'classicist-wiktionary--leads)
             (lambda (_) '(("تَوَلَّدَ" "لَدَى") "ولد")))
            ((symbol-function 'classicist-lane--roots) (lambda (_) '((7))))
            ((symbol-function 'classicist-lane--entries)
             (lambda (word &rest _) (if (equal word "تَوَلَّدَ") (list (cons 7 70))
                                      (list (cons 9 90))))))
    (should (equal (classicist-lane--by-others "x") '((7 . 70))))
    ;; NO ENTRY of the lemma in the article of its root: the article.
    (cl-letf (((symbol-function 'classicist-wiktionary--leads)
               (lambda (_) '(("لَدَى") "ولد"))))
      (should (equal (classicist-lane--by-others "x") '((7)))))))

(provide 'classicist-wiktionary-test)
;;; classicist-wiktionary-test.el ends here
