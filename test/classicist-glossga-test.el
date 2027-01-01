;;; classicist-glossga-test.el --- tests of the Glossarium's lookup  -*- lexical-binding: t; -*-

;;; Commentary:

;; THE LOOKUP ON A GLOSSARY OF A FEW INVENTED CARDS, made in the shape
;; `glossga-index.py' writes.  The folding is checked on the words the
;; script's own `--self-test' has, the two having to agree.

;;; Code:

(require 'ert)
(require 'classicist-glossga)

(defconst classicist-glossga-test--cards
  ;; source greek arabic root reference page line line-end
  '((1 "οὐσία" "جوهر" "ǧwhr" "Arist. Phys. I 2, 185a24" "185a" 24 24)
    (1 "οὐσία" "جَوْهَر" "ǧwhr" "Arist. Phys. I 2, 185a31-32" "185a" 31 32)
    (2 "οὐσία" "ذات" "ḏwt" nil nil nil nil)
    (2 "ἐξουσία" "سلطان" "slṭ" nil nil nil nil)
    (1 "φύσις" "طبيعة" "ṭbʿ" "Arist. Phys. II 1, 192b8" "192b" 8 8)
    (2 "τόνος" "نغمة" "nġm" nil nil nil nil)
    (2 "τονός" "شدّة" "šdd" nil nil nil nil)
    (2 "ἄτομος" nil nil nil nil nil nil)))

(defmacro classicist-glossga-test--with (&rest body)
  "Run BODY with the invented glossary as the database."
  (declare (indent 0))
  `(progn
     (skip-unless (and (fboundp 'sqlite-available-p) (sqlite-available-p)))
     (let* ((file (make-temp-file "glossga" nil ".db"))
            (classicist-glossga-database file)
            (classicist-glossga--connection nil)
            (db (sqlite-open file)))
       (unwind-protect
           (progn
             (sqlite-execute db "CREATE TABLE source (id INTEGER, abbreviation TEXT)")
             (sqlite-execute db "INSERT INTO source VALUES (1,'Arist. Phys.'),(2,'Galen An. virt.')")
             (sqlite-execute db "CREATE TABLE word (id INTEGER PRIMARY KEY, source, greek, greek_key, greek_phrase, greek_note, greek_reference, greek_quotation, arabic, arabic_key, arabic_phrase, arabic_note, arabic_reference, arabic_quotation, root, card, page TEXT, line, line_end)")
             (pcase-dolist (`(,source ,greek ,arabic ,root ,ref ,page ,line ,end)
                            classicist-glossga-test--cards)
               (sqlite-execute
                db "INSERT INTO word (source, greek, greek_key, arabic, arabic_key, root, greek_reference, page, line, line_end) VALUES (?,?,?,?,?,?,?,?,?,?)"
                (list source greek (classicist-glossga--greek-key greek) arabic
                      (classicist-glossga--arabic-key arabic) root ref page line
                      end)))
             (sqlite-close db)
             (save-window-excursion ,@body))
         (when (sqlitep (cddr classicist-glossga--connection))
           (sqlite-close (cddr classicist-glossga--connection)))
         (when (get-buffer "*Glossarium*") (kill-buffer "*Glossarium*"))
         (delete-file file)))))

(defun classicist-glossga-test--of (rows key)
  "What ROWS have at KEY."
  (mapcar (lambda (r) (plist-get r key)) rows))

(ert-deftest classicist-glossga-test-keys ()
  "A word is folded as `glossga-index.py' folds it."
  (pcase-dolist (`(,word . ,key) '(("Οὐσίας" . "ουσιασ")
                                   ("ὁμοίως  ἔχω" . "ομοιωσ εχω") (nil . "")))
    (should (equal (classicist-glossga--greek-key word) key)))
  (pcase-dolist (`(,word . ,key) '(("مَشِيئَة" . "مشيية") ("أَرِسْطُو" . "ارسطو")
                                   ("شيء" . "شي") ("معنى" . "معني")
                                   ("توهّم" . "توهم") ("آخر" . "اخر")))
    (should (equal (classicist-glossga--arabic-key word) key))))

(ert-deftest classicist-glossga-test-greek ()
  "A Greek word is found by its accents, and by its letters without them."
  (classicist-glossga-test--with
    (should (equal (classicist-glossga-test--of (classicist-glossga-greek "οὐσία")
                                                :arabic)
                   '("جوهر" "جَوْهَر" "ذات")))
    (should (= 3 (length (classicist-glossga-greek "ουσια"))))
    (should (equal (classicist-glossga-test--of (classicist-glossga-greek "τονός")
                                                :arabic)
                   '("شدّة")))
    (should-not (classicist-glossga-greek "λόγος"))))

(ert-deftest classicist-glossga-test-arabic ()
  "An Arabic word is found with what is written onto its front."
  (classicist-glossga-test--with
    (dolist (word '("جوهر" "الجوهر" "والجوهر" "بجوهر" "للجوهر" "وبالجوهر"))
      (should (equal (classicist-glossga-test--of (classicist-glossga-arabic word)
                                                  :greek)
                     '("οὐσία" "οὐσία"))))
    (should-not (classicist-glossga-arabic "كتاب"))))

(ert-deftest classicist-glossga-test-passage ()
  "The lines asked for find the cards on them, and no others."
  (classicist-glossga-test--with
    (cl-flet ((at (from to)
                (classicist-glossga-test--of
                 (classicist-glossga-passage "tlg" "0086" "031" from to) :line)))
      (should (equal (at "185a.20" "185a.30") '(24)))
      (should (equal (at "185a.32" "185b.5") '(31)))
      (should (equal (at "184b.1" "192b.8") '(24 31 8)))
      (should-not (at "185b.1" "192a.34")))
    (should-not (classicist-glossga-passage "tlg" "0059" "030" "327.a.5"
                                            "327.b.1"))))

(ert-deftest classicist-glossga-test-shown ()
  "One group to a word however it is pointed, the largest first; and back."
  (classicist-glossga-test--with
    (classicist-glossga-lookup "οὐσία")
    (with-current-buffer "*Glossarium*"
      (let ((text (buffer-string)))
        (should (= 2 (cl-count ?• text)))
        (should (string-match-p "Arist. Phys. 2" text))
        (should (< (string-search "جوهر" text) (string-search "ذات" text)))
        (should (string-search "CC BY 4.0" text)))
      (classicist-glossga-lookup "الجوهر")
      (should (equal (car classicist-glossga--shown) 'arabic))
      (classicist-glossga-back)
      (should (equal classicist-glossga--shown '(greek "οὐσία")))
      (should-error (classicist-glossga-back) :type 'user-error)
      (should-error (classicist-glossga-lookup "λόγος") :type 'user-error)
      (should (equal classicist-glossga--shown '(greek "οὐσία"))))
    ;; A CARD WITH NO ARABIC ON IT is shown, and says so.
    (classicist-glossga-lookup "ἄτομος")
    (with-current-buffer "*Glossarium*"
      (should (string-search "no Arabic word" (buffer-string))))))

(ert-deftest classicist-glossga-test-bare ()
  "Cards that say only their work share a line; the others keep their own."
  (let ((rows (list '(:source "A" :card "1") '(:source "A" :card "2" :greek-phrase "x")
                    '(:source "A" :card "3") '(:source "B" :card "4"))))
    (with-temp-buffer
      (classicist-glossga--insert-rows (classicist-glossga--bare-last rows))
      (should (equal (buffer-string)
                     "    A  x  [card]\n    A  [card]  [card]\n    B  [card]\n"))
      ;; EACH CARD IS STILL ITS OWN, for the key that opens one.
      (goto-char (point-min))
      (forward-line 1)
      (should (equal (plist-get (classicist-glossga--row-here) :card) "1"))
      (goto-char (1- (pos-eol)))
      (should (equal (plist-get (classicist-glossga--row-here) :card) "3")))))

(ert-deftest classicist-glossga-test-folded ()
  "A long answer is folded to its headings, the credit left in sight."
  (classicist-glossga-test--with
    (let ((classicist-glossga-open-up-to 1))
      (classicist-glossga-lookup "οὐσία")
      (with-current-buffer "*Glossarium*"
        (goto-char (point-min))
        (search-forward "185a24")
        (should (outline-invisible-p (1- (point))))
        (search-forward "CC BY 4.0")
        (should-not (outline-invisible-p (1- (point))))
        (goto-char (point-min))
        (search-forward "•")
        (classicist-glossga-fold)
        (search-forward "185a24")
        (should-not (outline-invisible-p (1- (point))))))))

(provide 'classicist-glossga-test)
;;; classicist-glossga-test.el ends here
