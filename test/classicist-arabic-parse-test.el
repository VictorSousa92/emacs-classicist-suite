;;; classicist-arabic-parse-test.el --- Arabic words parsed -*- lexical-binding: t; -*-

;;; Commentary:

;; On a grammar of a few words, in the tables that graeco-arabic-index.py makes.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'ucs-normalize)
(require 'classicist-arabic-parse)

(defmacro classicist-arabic-parse-test--with (&rest body)
  "Run BODY with an invented grammar."
  (declare (indent 0))
  `(progn
     (skip-unless (and (fboundp 'sqlite-available-p) (sqlite-available-p)))
     (let* ((file (make-temp-file "parse" nil ".db"))
            (classicist-arabic-database file)
            (classicist-arabic--connection nil)
            (classicist-arabic-parse--fits nil))
       (unwind-protect
           (let ((db (sqlite-open file)))
             (dolist (table '("affix (side, key, category, diac, said)"
                              "stem (key, category, diac, lemma, pos, root, gloss, likely, said)"
                              "fits (pair, one, other)"))
               (sqlite-execute db (concat "CREATE TABLE " table)))
             ;; 1, 2 BEFORE A NOUN, without and with the article; 3 before the
             ;; imperfect; 10 nouns, 11 and 12 verbs; 20 to 23 what comes after.
             (dolist (row '((0 "" 1 "" "") (0 "و" 1 "وَ" "prc2:wa")
                            (0 "ا" 1 "أَ" "prc3:>a_ques")
                            (0 "ال" 2 "ٱل#" "prc0:Al_det")
                            (0 "وال" 2 "وَٱل#" "prc2:wa prc0:Al_det")
                            (0 "ي" 3 "يَ" "per:3 asp:i gen:m num:s")
                            (1 "" 20 "" "stt:c cas:u")
                            (1 "" 20 "ُ" "stt:c cas:n") (1 "" 20 "َ" "stt:c cas:a")
                            (1 "" 20 "ٌ" "stt:i cas:n")
                            (1 "ا" 20 "اً" "stt:i cas:a")
                            (1 "ه" 20 "ُهُ" "stt:c cas:n enc0:3ms_poss")
                            (1 "" 21 "ُ" "stt:d cas:n") (1 "" 21 "َ" "stt:d cas:a")
                            (1 "" 22 "َ" "per:3 gen:m num:s")
                            (1 "" 23 "ُ" "mod:i") (1 "" 23 "َنَّ" "mod:e")))
               (sqlite-execute db "INSERT INTO affix VALUES (?,?,?,?,?)" row))
             (dolist (row '(("شمس" 10 "شَمْس" "شَمْس" "noun" "ش م س" "sun" -9.0 "gen:f num:s")
                            ("شمس" 10 "شَمَس" "شَمَس" "noun" "ش م س" "rare" -99.0 "gen:m num:s")
                            ("شمس" 10 "شَمْس" "شَمْس" "noun_prop" "" "Shams" -9.0 "gen:m num:s")
                            ("شي" 10 "شَيْء" "شَيْء" "noun" "ش ي أ" "thing" -8.0 "gen:m num:s")
                            ("شي" 10 "شَيّ" "شَيّ" "noun" "ش و ي" "grilling" -12.0 "gen:m num:s")
                            ("شي" 10 "شِيء" "شِيء" "noun" "" "nothing" -12.0 "gen:m num:s")
                            ("كتب" 11 "كَتَب" "كَتَب" "verb" "ك ت ب" "write" -8.0 "asp:p vox:a")
                            ("كتب" 11 "كُتِب" "كَتَب" "verb" "ك ت ب" "write" -8.0 "asp:p vox:p")
                            ("كتب" 12 "كْتُب" "كَتَب" "verb" "ك ت ب" "write" -8.0 "asp:i vox:a")))
               (sqlite-execute db "INSERT INTO stem VALUES (?,?,?,?,?,?,?,?,?)" row))
             (dolist (row '((0 1 10) (0 2 10) (0 1 11) (0 3 12)
                            (1 10 20) (1 10 21) (1 11 22) (1 12 23)
                            (2 1 20) (2 2 21) (2 1 22) (2 3 23)))
               (sqlite-execute db "INSERT INTO fits VALUES (?,?,?)" row))
             (sqlite-close db)
             (save-window-excursion ,@body))
         (when (sqlitep (cddr classicist-arabic--connection))
           (sqlite-close (cddr classicist-arabic--connection)))
         (when (get-buffer "*Arabic parse*") (kill-buffer "*Arabic parse*"))
         (delete-file file)))))

(defun classicist-arabic-parse-test--text (word)
  "What is shown for WORD, without the marks of direction."
  (classicist-arabic-parse word)
  (with-current-buffer "*Arabic parse*"
    ;; TWO SIGNS ON A LETTER in one order, here and below.
    (ucs-normalize-NFC-string
     (string-replace "\u200e" ""
                     (buffer-substring-no-properties (point-min) (point-max))))))

(ert-deftest classicist-arabic-parse-takes-a-word-apart ()
  (classicist-arabic-parse-test--with
    (let ((text (classicist-arabic-parse-test--text "والشمس")))
      ;; A LETTER OF THE SUN, doubled after the article.
      (should (string-search
               (ucs-normalize-NFC-string
                "wa- and + al- the + fem. sg.   nom. وَالشَّمْسُ,  acc. وَالشَّمْسَ\n")
               text))
      (should (string-search "شَمْس   noun, root ش-م-س   sun\n" text))
      ;; THE RARE ONE and the name are said to be there.
      (should-not (string-search "Shams" text))
      (should (string-search "2 more" text)))
    (with-current-buffer "*Arabic parse*"
      (classicist-arabic-parse-all)
      (should (string-search "Shams" (buffer-string)))
      (should (looking-at-p "شَمْس"))
      (classicist-arabic-parse-next)
      (classicist-arabic-parse-next)
      (should-error (classicist-arabic-parse-next) :type 'user-error)
      (classicist-arabic-parse-previous)
      (classicist-arabic-parse-previous)
      (should (looking-at-p "شَمْس"))
      (should-error (classicist-arabic-parse-previous) :type 'user-error))
    (should (string-search "fem. sg. + his, its   nom. شَمْسُهُ"
                           (classicist-arabic-parse-test--text "شمسه")))
    (should (string-search "does not know" (classicist-arabic-parse-test--text "قلم")))
    (should-error (classicist-arabic-parse "12") :type 'user-error)))

(ert-deftest classicist-arabic-parse-stands-over-an-entry ()
  (classicist-arabic-parse-test--with
    (cl-letf (((symbol-function 'classicist-lane--of-lemma)
               (lambda (lemma)
                 (and (equal "شَيّ" (plist-get lemma :lemma)) '((1 . 2))))))
      (let ((text (classicist-arabic-parse--heading "شي" '(1 . 2))))
        ;; THE LEMMA OF THE ENTRY with its forms, the others named.
        (should (string-match-p "Analysis of شي.*\n.*grilling\n +masc" text))
        (should (string-match-p "^or شَيْء.* thing$" text))
        (should-not (string-search "nothing" text)))
      (should-not (classicist-arabic-parse--heading "قلم" nil))
      ;; WITHOUT THE GRAMMAR nothing, and no complaint.
      (cl-letf (((symbol-function 'classicist-arabic-parse--fits)
                 (lambda () (user-error "No grammar"))))
        (should-not (classicist-arabic-parse--heading "شي" nil))))))

(ert-deftest classicist-arabic-parse-knows-verbs ()
  (classicist-arabic-parse-test--with
    (let ((text (classicist-arabic-parse-test--text "كتب")))
      (should (string-search "كَتَبَ   verb" text))
      (should (string-search "perfect, 3rd masc. sg.   كَتَبَ\n" text))
      (should (string-search "perfect passive, 3rd masc. sg.   كُتِبَ\n" text)))
    ;; FROM LATIN LETTERS, and without the energetic.
    (let ((text (classicist-arabic-parse-test--text "yaktubu")))
      (should (string-search "imperfect, 3rd masc. sg.   indic. يَكْتُبُ\n" text))
      (should-not (string-search "energ." text)))))

(ert-deftest classicist-arabic-parse-heeds-what-is-printed ()
  (classicist-arabic-parse-test--with
    (cl-flet ((forms (word)
                (let ((found (classicist-arabic-parse--analyse word)))
                  (cons (car found)
                        (seq-uniq (mapcar (lambda (one) (plist-get one :form))
                                          (cdr found)))))))
      (should (equal '(t "كُتِبَ") (forms "كُتب")))
      (should (equal '(t "كَتَبَ" "كُتِبَ") (forms "كتب")))
      ;; AN ACCUSATIVE, its sign on either letter.
      (should (member "شَمْساً" (forms "شمسًا")))
      (should (member "شَمْساً" (forms "شمساً")))
      (should-not (car (forms "شمسُا")))
      ;; SIGNS THAT NOTHING HAS are said to be so, and passed over.
      (should (equal nil (car (forms "كِتب"))))
      (should (cdr (forms "كِتب"))))))

(ert-deftest classicist-arabic-parse-is-at-the-first-lemma ()
  "Also in a window that showed another word, and something else since."
  (classicist-arabic-parse-test--with
    (dolist (word '("كتب" "والشمس" "كتب"))
      (classicist-arabic-parse word)
      (with-current-buffer "*Arabic parse*"
        (should (classicist-arabic-parse--lemma-here))
        (should (= (point) (window-point (get-buffer-window)))))
      (select-window (get-buffer-window "*Arabic parse*"))
      (switch-to-buffer "*scratch*"))))

(ert-deftest classicist-arabic-parse-old-spelling ()
  "A common word is known without its hamza, and a rare one is not offered."
  (classicist-arabic-parse-test--with
    (let ((text (classicist-arabic-parse-test--text "شى")))
      (should (string-search "thing" text))
      (should (string-search "grilling" text))
      (should-not (string-search "nothing" text)))
    (should-not (string-search "grilling" (classicist-arabic-parse-test--text "شيء")))))

(ert-deftest classicist-arabic-parse-is-asked-from-the-arabic ()
  (dolist (map (list classicist-arabic-text-mode-map classicist-arabic-search-mode-map
                     classicist-glossga-mode-map classicist-lane-mode-map))
    (should (eq #'classicist-arabic-parse-here (keymap-lookup map "m"))))
  (classicist-arabic-parse-test--with
    (with-temp-buffer
      (insert "قال والشمس")
      (goto-char 7)
      (classicist-arabic-parse-here))
    (with-current-buffer "*Arabic parse*"
      (should (equal "والشمس" classicist-arabic-parse--word))))
  ;; A FILE MADE BEFORE there was a parser.
  (let* ((file (make-temp-file "old" nil ".db"))
         (classicist-arabic-database file)
         (classicist-arabic--connection nil))
    (unwind-protect
        (should-error (classicist-arabic-parse "كتب") :type 'user-error)
      (delete-file file))))

(provide 'classicist-arabic-parse-test)
;;; classicist-arabic-parse-test.el ends here
