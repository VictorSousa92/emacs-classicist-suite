;;; classicist-arabic-test.el --- tests of the Graeco-Arabic texts  -*- lexical-binding: t; -*-

;;; Commentary:

;; A SMALL CORPUS OF INVENTED TEXTS, in the shape `graeco-arabic-index.py\='
;; writes: a work in Greek and two Arabic versions, and one in Arabic alone.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'classicist-arabic)
(require 'classicist-arabic-search)
(require 'classicist-arabic-tab)

(defmacro classicist-arabic-test--with (&rest body)
  "Run BODY with the invented corpus as the database."
  (declare (indent 0))
  `(progn
     (skip-unless (and (fboundp 'sqlite-available-p) (sqlite-available-p)))
     (let* ((file (make-temp-file "arabic" nil ".db"))
            (classicist-arabic-database file)
            (classicist-arabic--connection nil)
            (db (sqlite-open file)))
       (unwind-protect
           (progn
             (dolist (table '("text (id INTEGER PRIMARY KEY, name, work, language, kind, author, title, english, greek, arabic, translator, date, edition, source, licence)"
                              "block (text, n, kind, words)"
                              "greek (text, block, letters)"
                              "word (id INTEGER PRIMARY KEY, spelled, key)"
                              "place (word, text, block, n)"
                              "lemma (id, lemma, key, pos, root, gloss, likely)"
                              "form (lemma, word)"
                              "mark (text, block, at, kind, value, label)"))
               (sqlite-execute db (concat "CREATE TABLE " table)))
             (pcase-dolist (`(,id ,work ,language ,kind ,edition)
                            '((1 "a" "gr" "orig" "ed. G")
                              (2 "a" "ar" "transl" "ed. A")
                              (3 "a" "ar" "transl" "ed. B")
                              (4 "b" "ar" "transl" "ed. C")))
               (sqlite-execute
                db (concat "INSERT INTO text (id, name, work, language, kind,"
                           " author, title, edition, licence)"
                           " VALUES (?,?,?,?,?,'Author',?,?,'by-sa')")
                (list id (format "%s%d" work id) work language kind
                      (concat "Work " work) edition)))
             (pcase-dolist (`(,text ,n ,kind ,words)
                            '((1 0 "head" "ΤΙΤΛΟΣ")
                              (1 1 "p" "πάντες ἄνθρωποι τοῦ εἰδέναι ὀρέγονται φύσει. σημεῖον δ' ἡ τῶν αἰσθήσεων ἀγάπησις")
                              (1 2 "p" "δεύτερον κεφάλαιον περὶ τῶν ἀρχῶν")
                              (2 0 "p" "كل الناس يشتاقون إلى العلم بالطبع والدليل على ذلك حب الحواس")
                              (2 1 "quote" "الفصل الثاني في المبادئ")
                              (3 0 "p" "رواية أخرى")
                              (4 0 "p" "كتاب آخر")))
               (sqlite-execute db "INSERT INTO block VALUES (?,?,?,?)"
                               (list text n kind words))
               (unless (= text 1)
                 (seq-do-indexed
                  (lambda (word at)
                    ;; ONE ROW A PLACE: words are not made one here.
                    (sqlite-execute db "INSERT INTO word (spelled, key) VALUES (?,?)"
                                    (list (classicist-arabic--spelled word)
                                          (classicist-arabic--key word)))
                    (sqlite-execute
                     db "INSERT INTO place VALUES ((SELECT max(id) FROM word),?,?,?)"
                     (list text n at)))
                  (classicist-arabic--words words)))
               (when (= text 1)
                 (sqlite-execute db "INSERT INTO greek VALUES (?,?,?)"
                                 (list text n
                                       (classicist-arabic--letters words)))))
             (dolist (mark '((1 1 0 "division" "1" "I")
                             (1 1 16 "page" "G:2" "G 2")
                             (1 2 0 "division" "2" "II")
                             (2 0 0 "division" "1" "I")
                             (2 1 0 "division" "2" "II")))
               (sqlite-execute db "INSERT INTO mark VALUES (?,?,?,?,?,?)" mark))
             (pcase-dolist (`(,id ,lemma ,pos ,root ,likely . ,forms)
                            '((1 "عِلْم" "noun" "ع ل م" -8.0 "العلم")
                              (2 "عَلَّم" "verb" "ع ل م" -10.0 "العلم")
                              (3 "مَبْدَأ" "noun" "ب د أ" -9.0 "المبادئ")
                              (4 "كِتَاب" "noun" "ك ت ب" -8.0 "كتاب")
                              (5 "حِسّ" "noun" "ح س س" -9.0 "الحواس")
                              (6 "عِلْمِيّ" "adj" "ع ل م" -9.0 "الناس")))
               (sqlite-execute db "INSERT INTO lemma VALUES (?,?,?,?,?,'gloss',?)"
                               (list id lemma (classicist-arabic--key lemma)
                                     pos root likely))
               (dolist (form forms)
                 (sqlite-execute
                  db "INSERT INTO form SELECT ?, id FROM word WHERE key = ?"
                  (list id (classicist-arabic--key form)))))
             (sqlite-close db)
             (save-window-excursion ,@body))
         (when (sqlitep (cddr classicist-arabic--connection))
           (sqlite-close (cddr classicist-arabic--connection)))
         (dolist (buffer (buffer-list))
           (when (buffer-local-value 'classicist-arabic--text buffer)
             (kill-buffer buffer)))
         (delete-file file)))))

(defun classicist-arabic-test--buffer (id)
  "The buffer of the text ID."
  (classicist-arabic--buffer (car (classicist-arabic--texts "id = ?" id))))

(ert-deftest classicist-arabic-test-key-when-lazy ()
  "The browser has both Arabic keys where `classicist.el\=' was never loaded."
  (let* ((directory (file-name-directory (locate-library "classicist-arabic")))
         (autoloads (make-temp-file "autoloads" nil ".el"))
         (emacs (expand-file-name invocation-name invocation-directory)))
    (unwind-protect
        (with-temp-buffer
          (delete-file autoloads)
          (loaddefs-generate directory autoloads)
          ;; BY THEIR NAMES ALONE, as in an installed package: written from
          ;; another directory they are paths.
          (with-temp-file autoloads
            (insert-file-contents autoloads)
            (while (re-search-forward "\"\\.\\./[^\"\n]*/\\([^\"/\n]+\\)\"" nil t)
              (replace-match "\"\\1\"")))
          (apply #'call-process emacs nil t nil "-Q" "--batch"
                 (append
                  (mapcan (lambda (d) (and (stringp d) (list "-L" d)))
                          (copy-sequence load-path))
                  (list "--eval" "(setq load-prefer-newer t classicist-features '(texts lexica arabic))"
                        "-l" autoloads "-l" "classicist-browser" "--eval"
                        (concat "(princ (format \"<%s %s %s>\" (featurep 'classicist)"
                                " (keymap-lookup classicist-browser-mode-map \"C-c C-v\")"
                                " (keymap-lookup classicist-browser-mode-map \"C-c C-r\")))"))))
          (should (string-search
                   "<nil classicist-arabic-here classicist-glossga-here>"
                   (buffer-string))))
      (delete-file autoloads))))

(ert-deftest classicist-arabic-test-letters ()
  "Letters alone, as `letters\=' of graeco-arabic-index.py has them."
  (should (equal (classicist-arabic--letters "Ὁ λόγος, καὶ 12") "ολογοσκαι")))

(ert-deftest classicist-arabic-test-buffer ()
  "A text has its words, its divisions and its pages, and runs its own way."
  (classicist-arabic-test--with
    (save-current-buffer
      (switch-to-buffer (classicist-arabic-test--buffer 1))
      (should (string-search "[I] πάντες ἄνθρωποι [G 2] τοῦ" (buffer-string)))
      (should (string-search "CC BY-SA 4.0" (buffer-string)))
      (should (eq bidi-paragraph-direction 'left-to-right))
      (goto-char (point-min))
      (classicist-arabic-next 2)
      (should (looking-at-p "\\[II\\] δεύτερον"))
      (should-error (classicist-arabic-next) :type 'user-error)
      (classicist-arabic-goto "G 2")
      (should (looking-at-p "\\[G 2\\]")))
    (with-current-buffer (classicist-arabic-test--buffer 2)
      (should (eq bidi-paragraph-direction 'right-to-left)))
    (let ((classicist-arabic-show-pages nil))
      (kill-buffer (classicist-arabic-test--buffer 1))
      (with-current-buffer (classicist-arabic-test--buffer 1)
        (should-not (string-search "[G 2]" (buffer-string)))))))

(ert-deftest classicist-arabic-test-philosophers ()
  "A text of OpenITI goes by its chapters\=' names and by pages, and is searched."
  (classicist-arabic-test--with
    (let ((db (sqlite-open classicist-arabic-database)))
      (sqlite-execute
       db (concat "INSERT INTO text (id, name, work, language, kind, author, title,"
                  " edition, licence) VALUES (5, 'openiti-x', 'openiti_x', 'ar',"
                  " 'orig', 'Ibn X', 'Book', 'ed. D', 'by-nc-sa')"))
      (sqlite-execute db "INSERT INTO block VALUES (5, 0, 'head', 'فصل في العلم')")
      (sqlite-execute db "INSERT INTO block VALUES (5, 1, 'p', 'إن العلم واحد')")
      (sqlite-execute db "INSERT INTO mark VALUES (5,0,0,'heading','1','فصل في العلم')")
      (sqlite-execute db "INSERT INTO mark VALUES (5,1,3,'page','1.7','p. 7')")
      (sqlite-execute db (concat "INSERT INTO place SELECT min(id), 5, 1, 1"
                                 " FROM word WHERE spelled = 'العلم'"))
      (sqlite-close db))
    (save-current-buffer
      (switch-to-buffer (classicist-arabic-test--buffer 5))
      ;; THE NAME IS NOT WRITTEN TWICE.
      (should (string-prefix-p "فصل في العلم\n\nإن [p. 7] العلم" (buffer-string)))
      (should (string-search "OpenITI, CC BY-NC-SA 4.0." (buffer-string)))
      (goto-char (point-max))
      (let ((header (classicist-arabic--header)))
        (should (string-search "فصل في العلم" header))
        (should (string-search "p. 7" header))
        (should-not (string-search "original" header)))
      (classicist-arabic-previous)
      (should (bobp)))
    ;; A LONG PARAGRAPH begins a new line with a page.
    (kill-buffer (classicist-arabic-test--buffer 5))
    (let ((classicist-arabic--long 2))
      (with-current-buffer (classicist-arabic-test--buffer 5)
        (should (string-search "إن \n[p. 7] العلم" (buffer-string)))))
    (cl-flet ((found (author)
                (classicist-arabic-search "العلم" author)
                (with-current-buffer "*Arabic search*"
                  (cons (string-search "the works from OpenITI"
                                       (classicist-arabic-search--header))
                        (mapcar (lambda (group) (plist-get (car group) :id))
                                classicist-arabic-search--found)))))
      (should (equal '(2 5) (cdr (found nil))))
      (should (equal '(2) (cdr (found 'translations))))
      (should (equal '(5) (cdr (found "Ibn X"))))
      (let ((those (found 'openiti)))
        (should (car those))
        (should (equal '(5) (cdr those))))
      (should (string-search "[p. 7]" (with-current-buffer "*Arabic search*"
                                        (buffer-string)))))
    (kill-buffer "*Arabic search*")))

(ert-deftest classicist-arabic-test-subjects ()
  "A subject is searched by itself, and ticked in the search tab as one."
  (classicist-arabic-test--with
    (let ((db (sqlite-open classicist-arabic-database)))
      (should-not (classicist-arabic--subjects-of (classicist-arabic--texts)))
      (sqlite-execute db "ALTER TABLE text ADD COLUMN subject TEXT")
      (pcase-dolist (`(,id ,author ,subject) '((5 "X" "Theology") (6 "X" "Medicine")
                                               (7 "Y" "Medicine") (8 "Z" "Theology")))
        (sqlite-execute
         db (concat "INSERT INTO text (id, name, work, language, kind, author,"
                    " title, subject) VALUES (?, ?, 'w', 'ar', 'orig', ?, 'T', ?)")
         (list id (format "openiti-%d" id) author subject)))
      (sqlite-close db))
    (setq classicist-arabic--connection nil)
    (should (equal '("Medicine" "Theology")
                   (mapcar #'car (classicist-arabic--subjects-of
                                  (classicist-arabic--texts)))))
    (should (equal '(5 8)
                   (cl-loop for text in (classicist-arabic--texts)
                            when (classicist-arabic-search--of-p
                                  '(subject . "Theology") text)
                            collect (plist-get text :id))))
    (let* ((classicist-search-tab--subject-lists nil)
           (classicist-search-tab--work-lists (make-hash-table :test #'equal))
           (toggled (lambda (label pick)
                      (classicist-search-tab--toggled-subject "openiti" label pick)))
           (medicine (funcall toggled "Medicine" nil))
           (both (funcall toggled "Theology" medicine)))
      (should (equal '(("X" "openiti-6") ("Y" . all)) medicine))
      (should (equal '(("X" . all) ("Y" . all) ("Z" . all)) both))
      (should (equal '(("Medicine" "Theology"))
                     (classicist-search-tab--pick-parted "openiti" both)))
      (should (equal '(("Medicine") ("Z" . all))
                     (classicist-search-tab--pick-parted
                      "openiti" (append medicine '(("Z" . all))))))
      (should (equal medicine (funcall toggled "Theology" both)))
      (should-not (funcall toggled "Medicine" medicine)))))

(ert-deftest classicist-arabic-test-there ()
  "A division is at its namesake, and what is between two is between them."
  (classicist-arabic-test--with
    (let* ((greek (classicist-arabic-test--buffer 1))
           (arabic (classicist-arabic-test--buffer 2))
           (place (lambda (buffer label)
                    (car (seq-find (lambda (p) (equal label (nth 2 p)))
                                   (buffer-local-value
                                    'classicist-arabic--places buffer)))))
           (second (funcall place greek "II")))
      (should (= (classicist-arabic--there second greek arabic)
                 (funcall place arabic "II")))
      (should (< 1 (classicist-arabic--there (- second 20) greek arabic)
                 (funcall place arabic "II")))
      (should (= (with-current-buffer arabic (point-max))
                 (classicist-arabic--there
                  (with-current-buffer greek (point-max)) greek arabic))))))

(ert-deftest classicist-arabic-test-in-order ()
  "What is out of its order in one of the two is passed over."
  (should (equal (append (classicist-arabic--in-order
                          '((1 . 1) (2 . 90) (3 . 3) (4 . 4) (5 . 2) (6 . 7)))
                         nil)
                 '((1 . 1) (3 . 3) (4 . 4) (6 . 7))))
  (should (equal (classicist-arabic--in-order nil) [])))

(ert-deftest classicist-arabic-test-open ()
  "An Arabic text has its Greek beside it, and another version in its place."
  (classicist-arabic-test--with
    (cl-letf (((symbol-function 'classicist-display-buffer)
               (lambda (buffer &rest _) (pop-to-buffer-same-window buffer))))
      (delete-other-windows)
      (classicist-arabic-open (car (classicist-arabic--texts "id = 2")))
      (should (equal 1 (plist-get classicist-arabic--text :id)))
      (should (= 2 (length (window-list))))
      (classicist-arabic-other)
      (should (equal 2 (plist-get classicist-arabic--text :id)))
      (classicist-arabic-other)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_ rows &rest _)
                   (car (last (all-completions "" rows))))))
        (classicist-arabic-version))
      (should (equal 1 (plist-get classicist-arabic--text :id)))
      (should (= 2 (length (window-list))))
      (should (equal 3 (plist-get (buffer-local-value
                                   'classicist-arabic--text
                                   classicist-arabic--other)
                                  :id)))
      ;; ONE WITHOUT GREEK is shown alone.
      (delete-other-windows)
      (classicist-arabic-open (car (classicist-arabic--texts "id = 4")))
      (should (= 1 (length (window-list))))
      (should-error (classicist-arabic-other) :type 'user-error))))

(ert-deftest classicist-arabic-test-corpora ()
  "Which corpus is asked first, where there are two, and has its own texts."
  (classicist-arabic-test--with
    (let (asked)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (prompt rows &rest _)
                   (push prompt asked)
                   (car (last (all-completions "" rows))))))
        (cl-flet ((ids () (mapcar (lambda (text) (plist-get text :id))
                                  (classicist-arabic--ask-corpus))))
          (should (equal '(2 3 4) (ids)))
          (should-not asked)
          (let ((db (sqlite-open classicist-arabic-database)))
            (sqlite-execute
             db (concat "INSERT INTO text (id, name, work, language, kind, author,"
                        " title) VALUES (5, 'openiti-x', 'x', 'ar', 'orig', 'X', 'B')"))
            (sqlite-close db))
          (should (equal '(5) (ids)))
          (should (equal '("Corpus: ") asked))
          (should (equal 5 (plist-get (classicist-arabic--ask) :id))))))))

(ert-deftest classicist-arabic-test-ask ()
  "Authors, their works, and the versions of one that has several."
  (classicist-arabic-test--with
    (let* ((asked nil)
           (answers nil)
           (classicist-arabic-test--read
            (lambda (prompt rows &rest _)
              (push (cons prompt (all-completions "" rows)) asked)
              (pop answers))))
      (cl-letf (((symbol-function 'completing-read)
                 classicist-arabic-test--read))
        ;; ONE AUTHOR in the invented corpus, so the work is asked at once.
        (setq answers '("Work b"))
        (should (equal 4 (plist-get (classicist-arabic--ask) :id)))
        (should (equal asked '(("Author, work: " "Work a" "Work b"))))
        (setq asked nil
              answers '("Work a" "ed. B"))
        (should (equal 3 (plist-get (classicist-arabic--ask) :id)))
        (should (equal (car asked) '("Work a, version: " "ed. A" "ed. B"))))
      ;; TWO DESCRIBED ALIKE can both be chosen.
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "x (2)")))
        (should (equal 2 (classicist-arabic--choose
                          "" (list (cons "x" 1) (cons "x" 2)))))))))

(ert-deftest classicist-arabic-test-author-order ()
  "A pseudonymous author follows the one he is not."
  (should (equal (seq-sort-by #'classicist-arabic--author-key #'string<
                              (list "ps-Galen" "Ḥunayn ibn Isḥāq" "Galen"
                                    "al-Fārābī" "ps-Aristotle" "Gregory"
                                    "Aristotle"))
                 '("Aristotle" "ps-Aristotle" "al-Fārābī" "Galen" "ps-Galen"
                   "Gregory" "Ḥunayn ibn Isḥāq"))))

(defmacro classicist-arabic-test--pair (&rest body)
  "Run BODY with an invented Greek text and its Arabic side by side."
  `(classicist-arabic-test--with
     (cl-letf (((symbol-function 'classicist-display-buffer)
                (lambda (buffer &rest _) (pop-to-buffer-same-window buffer))))
       (delete-other-windows)
       (switch-to-buffer "*scratch*")
       (classicist-arabic-open (car (classicist-arabic--texts "id = 2")))
       ,@body)))

(defun classicist-arabic-test--ids ()
  "The texts that have a buffer."
  (sort (delq nil (mapcar (lambda (b)
                            (plist-get (buffer-local-value
                                        'classicist-arabic--text b)
                                       :id))
                          (buffer-list)))
        #'<))

(ert-deftest classicist-arabic-test-quit-one ()
  "`q\=' closes the one read, and the other has the focus and the room."
  (classicist-arabic-test--pair
   (should classicist-arabic-pair-mode)
   (should (eq (key-binding "q") #'classicist-arabic-quit))
   (classicist-arabic-quit)
   (should (equal 2 (plist-get classicist-arabic--text :id)))
   (should (eq (current-buffer) (window-buffer)))
   (should (one-window-p))
   (should-not classicist-arabic-pair-mode)
   (should (equal '(2) (classicist-arabic-test--ids)))
   ;; AND THE LAST OF THEM leaves what was there before.
   (classicist-arabic-quit)
   (should-not (classicist-arabic-test--ids))
   (should (equal "*scratch*" (buffer-name (window-buffer))))))

(ert-deftest classicist-arabic-test-quit-all ()
  "`C-c C-q\=' closes both, from either, and a second version with them."
  (dolist (from '(first second))
    (classicist-arabic-test--pair
     (when (eq from 'second) (classicist-arabic-other))
     (should (eq (key-binding (kbd "C-c C-q")) #'classicist-arabic-quit-all))
     (classicist-arabic-quit-all)
     (should-not (classicist-arabic-test--ids))
     (should (one-window-p))
     (should (equal "*scratch*" (buffer-name (window-buffer))))))
  (classicist-arabic-test--pair
   (classicist-arabic-other)
   (classicist-arabic--join (current-buffer) (classicist-arabic-test--buffer 3))
   (should (= 3 (length (classicist-arabic--group))))
   (classicist-arabic-quit-all)
   (should-not (classicist-arabic-test--ids))))

(ert-deftest classicist-arabic-test-killed ()
  "One killed in another way leaves the other alone, and joined to nothing."
  (classicist-arabic-test--pair
   (let ((other classicist-arabic--other))
     (kill-buffer)
     (with-current-buffer other
       (should-not classicist-arabic-pair-mode)
       (should-not classicist-arabic--other)))))

(ert-deftest classicist-arabic-test-quit-browser ()
  "A browser is put away by `q\=' and closed by `C-c C-q\=', its Greek with it."
  (dolist (all '(nil t))
    (classicist-arabic-test--with
      (delete-other-windows)
      (let ((browser (get-buffer-create "*a browser*"))
            (greek (classicist-arabic-test--buffer 1))
            (arabic (classicist-arabic-test--buffer 2)))
        (unwind-protect
            (progn
              (switch-to-buffer "*scratch*")
              (switch-to-buffer browser)
              (use-local-map (define-keymap "q" #'quit-window))
              (setq classicist-arabic--greek greek)
              (classicist-arabic--join browser arabic)
              (classicist-arabic--beside arabic (selected-window))
              (should (eq (key-binding "q") #'classicist-arabic-quit))
              (if all (classicist-arabic-quit-all) (classicist-arabic-quit))
              (should (eq all (not (buffer-live-p browser))))
              (should-not (buffer-live-p greek))
              (should (one-window-p))
              (if all
                  (should-not (classicist-arabic-test--ids))
                (should (eq arabic (window-buffer)))
                (should-not (buffer-local-value 'classicist-arabic-pair-mode
                                                browser))))
          (when (buffer-live-p browser) (kill-buffer browser)))))))

(ert-deftest classicist-arabic-test-find ()
  "A passage is found by its letters, and the letter found is gone to.
An accent, a comma or a word of another edition does not matter."
  (classicist-arabic-test--with
    (let ((found (classicist-arabic--find
                  (classicist-arabic--letters
                   (concat "ἄλλο τι πρότερον ἐστιν ὅδε. "
                           "τοῦ εἰδέναι, ὀρέγονται φύσει· σημεῖον δὲ ἡ τῶν"
                           " αἰσθήσεων ἀγάπησις")))))
      (should (equal (seq-take found 2) '(1 1))))
    ;; AN AUTHOR WHO IS QUOTED is found in his own text, and where the corpus
    ;; has nothing of his own, in the other's.
    (let ((letters (classicist-arabic--letters
                    "σημεῖον δ' ἡ τῶν αἰσθήσεων ἀγάπησις")))
      (let ((classicist-arabic--authors '(("0001" . "a") ("0002" . "z"))))
        (should (equal 1 (car (classicist-arabic--find letters "0001"))))
        (should (equal 1 (car (classicist-arabic--find letters "0002"))))))
    (should-not (classicist-arabic--find
                 (classicist-arabic--letters
                  "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος οὐλομένην")))
    (with-current-buffer (classicist-arabic-test--buffer 1)
      (let ((letter (length "τιτλοσπαντεσανθρωποιτου")))
        (goto-char (classicist-arabic--letter-position letter (current-buffer)))
        (should (looking-at-p "εἰδέναι"))
        (should (= letter (classicist-arabic--letter-at (point)
                                                        (current-buffer))))))))

(ert-deftest classicist-arabic-test-browser ()
  "A browser with another edition is kept beside the Arabic, line by line."
  (classicist-arabic-test--with
    (let ((greek (classicist-arabic-test--buffer 1))
          (arabic (classicist-arabic-test--buffer 2)))
      (with-temp-buffer
        (insert "Author, Work\n\n")
        (pcase-dolist (`(,cit . ,line)
                       '(("1" . "πάντες ἄνθρωποι τοῦ εἰδέναι ὀρέ-")
                         ("2" . "γονται φύσει· σημεῖον δὲ ἡ τῶν αἰσθήσεων")
                         ("3" . "ἀγάπησις. δεύτερον")
                         ("4" . "κεφάλαιον περὶ τῶν ἀρχῶν")))
          (insert (propertize (concat cit "   ") 'diogenes-citation t)
                  (propertize (concat line "\n") 'cit (list cit))))
        (setq classicist-arabic--greek greek)
        (let ((line (lambda (n) (goto-char (point-min)) (forward-line (1+ n))
                      (point)))
              (browser (current-buffer))
              (at (lambda (buffer regexp)
                    (with-current-buffer buffer
                      (goto-char (point-min))
                      (re-search-forward regexp)
                      (match-beginning 0)))))
          (should (= (classicist-arabic--there (funcall line 1) browser greek)
                     (funcall at greek "πάντες")))
          ;; THE SAME LINE there and back, a word divided between two of them.
          (dolist (n '(1 2 3 4))
            (let ((here (funcall line n)))
              (should (= here (classicist-arabic--there
                               (classicist-arabic--there here browser greek)
                               greek browser)))))
          (should (= (funcall line 3)
                     (classicist-arabic--there (funcall at arabic "\\[II\\]")
                                               arabic browser)))
          (should (<= (funcall at arabic "\\[II\\]")
                      (classicist-arabic--there (funcall line 4)
                                                browser arabic)))
          ;; ANOTHER WORK in the browser has no place in the Arabic.
          (erase-buffer)
          (insert (propertize "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος οὐλομένην\n"
                              'cit '("1")))
          (should-not (classicist-arabic--there 1 browser arabic)))))))

;;;; The search

(ert-deftest classicist-arabic-test-latin-letters ()
  "ArabTeX and betacode make the same Arabic, and Arabic is left alone."
  (pcase-dolist (`(,arabtex ,betacode ,arabic)
                 '(("al-kitAb" "al-kit_ab" "الكتاب")
                   ("bi-l-nafs" "bi-l-nafs" "بالنفس")
                   ("li-l-nafs" "li-l-nafs" "للنفس")
                   ("a^s-^sams" "a^s-^sams" "الشمس")
                   ("madInaT" "mad_ina=t" "مدينة")
                   ("quwwaT" "quwwa:t" "قوّة")
                   (".hayawAn" "*hayaw_an" "حيوان")
                   ("ma`nY" "ma`n/a" "معنى")
                   ("h_a_dA" "h~a_d_a" "هذا")
                   ("'insAn" "'ins_an" "إنسان")
                   ("su'Al" "su'_al" "سؤال")
                   ("^say'aN" "^say'a*n" "شيئًا")
                   ("qirA'aT" "qir_a'a=t" "قراءة")
                   ("qur'An" "qur'_an" "قرآن")))
    (let ((bare (lambda (string)
                  (replace-regexp-in-string "[\u064e-\u0650\u0670]" "" string)))
          (arabic (ucs-normalize-NFC-string arabic)))
      (should (equal arabic (funcall bare (classicist-arabic-to-script
                                           arabtex 'arabtex))))
      (should (equal arabic (funcall bare (classicist-arabic-to-script
                                           betacode 'betacode))))))
  (should (equal "كِتَاب" (classicist-arabic-to-script "كِتَاب")))
  (should-error (classicist-arabic-to-script "xyz") :type 'user-error))

(defun classicist-arabic-test--matches (word forms exact &rest printed)
  "Those of PRINTED that a search for WORD finds, FORMS and EXACT as there."
  (let ((pattern (concat "\\`\\(?:"
                         (classicist-arabic--pattern word forms exact) "\\)\\'")))
    (seq-filter (lambda (p)
                  (string-match-p pattern (if exact (classicist-arabic--spelled p)
                                            (classicist-arabic--key p))))
                printed)))

(ert-deftest classicist-arabic-test-pattern ()
  "What is written onto a word is allowed for, and what is another word is not."
  (let ((all '("نفس" "النفس" "والنفس" "بنفس" "للنفس" "نفسه" "نفسها" "نَفْس" "تنفس"
               "نفسية" "أنفس")))
    (should (equal (apply #'classicist-arabic-test--matches "نفس" 'attached nil all)
                   '("نفس" "النفس" "والنفس" "بنفس" "للنفس" "نفسه" "نفسها" "نَفْس")))
    (should (equal (apply #'classicist-arabic-test--matches "النفس" 'attached nil all)
                   '("النفس" "والنفس" "للنفس")))
    (should (equal (apply #'classicist-arabic-test--matches "نفس" 'word nil all)
                   '("نفس" "نَفْس")))
    (should (equal (apply #'classicist-arabic-test--matches "نفس" 'part nil all)
                   all)))
  ;; BEFORE A PRONOUN a ta marbuta is a ta, and the alif of a ya an alif.
  (should (equal (classicist-arabic-test--matches
                  "قوة" 'attached nil "قوّة" "قوته" "القوة" "قوت" "قوي")
                 '("قوّة" "قوته" "القوة" "قوت")))
  (should (equal (classicist-arabic-test--matches
                  "معنى" 'attached nil "معنى" "معني" "معناه" "المعنى")
                 '("معنى" "معني" "معناه" "المعنى")))
  (should (equal (classicist-arabic-test--matches
                  "اللغة" 'attached nil "اللغة" "للغة" "باللغة" "لغة")
                 '("اللغة" "للغة" "باللغة"))))

(ert-deftest classicist-arabic-test-pattern-exact ()
  "By the spelling the letters are as typed, and a sign typed has to be there."
  (should (equal (classicist-arabic-test--matches
                  "في" 'word t "في" "فى" "فِي")
                 '("في" "فِي")))
  (should (equal (classicist-arabic-test--matches
                  "قوّة" 'attached t "قوّة" "قوة" "والقوّة" "قوّته")
                 '("قوّة" "والقوّة" "قوّته")))
  (should (equal (classicist-arabic-test--matches
                  "إنسان" 'attached t "إنسان" "انسان" "الإنسان" "[ال]إنسان")
                 '("إنسان" "الإنسان" "[ال]إنسان"))))

(ert-deftest classicist-arabic-test-search ()
  "What is found, where it is, and that it is opened there with its Greek."
  (classicist-arabic-test--with
    (should (equal (classicist-arabic--search '("الناس") 'attached nil)
                   '((2 (0 . 1)))))
    (should (equal (classicist-arabic--search '("كتاب") 'attached nil)
                   '((4 (0 . 0)))))
    (should (equal (classicist-arabic--search '("الفصل" "الثاني") 'attached nil)
                   '((2 (1 . 0)))))
    (should-not (classicist-arabic--search '("الثاني" "الفصل") 'attached nil))
    (should-not (classicist-arabic--search '("الناس") 'attached nil '(3 4)))
    (pcase-let ((`((,block ,start ,end ,words ,label))
                 (classicist-arabic--places-of 2 '((1 . 3)) 1)))
      (should (equal (list block (substring words start end) label)
                     '(1 "المبادئ" "II"))))
    (cl-letf (((symbol-function 'classicist-display-buffer)
               (lambda (buffer &rest _) (pop-to-buffer-same-window buffer))))
      (delete-other-windows)
      (unwind-protect
          (progn
            (classicist-arabic-search "al-mabAdi'")
            (set-buffer (window-buffer))
            (should (derived-mode-p 'classicist-arabic-search-mode))
            (should (string-search "1 in 1 text" (classicist-arabic-search--header)))
            (should (get-text-property (point) 'classicist-arabic-hit))
            (classicist-arabic-search-toggle-exact)
            (should (plist-get classicist-arabic-search--asked :exact))
            (classicist-arabic-search-visit)
            (should (equal 2 (plist-get classicist-arabic--text :id)))
            (should (looking-at-p "المبادئ"))
            (should classicist-arabic--other))
        (kill-buffer "*Arabic search*")))))

(ert-deftest classicist-arabic-test-search-more ()
  "A text with many places shows some, and the rest when asked."
  (classicist-arabic-test--with
    (with-temp-buffer
      (classicist-arabic-search-mode)
      (let ((classicist-arabic-search-shown 2)
            (count (lambda () (count-matches "^\u200f" (point-min) (point-max)))))
        (setq classicist-arabic-search--asked
              (list :words '("ا") :forms 'part))
        (save-window-excursion
          (switch-to-buffer (current-buffer))
          (classicist-arabic-search--run)
          (let ((few (funcall count)))
            (goto-char (point-min))
            (classicist-arabic-search-more)
            (should (> (funcall count) few))
            (goto-char (point-min))
            (classicist-arabic-search-more)
            (should (= (funcall count) few))))))))

(ert-deftest classicist-arabic-search-knows-lemmas ()
  (should (classicist-arabic--may-be-p "علم" "عَلَّم"))
  (should (classicist-arabic--may-be-p "عِلم" "عِلْم" t))
  (should-not (classicist-arabic--may-be-p "عِلم" "عَلَّم"))
  (should-not (classicist-arabic--may-be-p "علّم" "عِلْم"))
  (should-not (classicist-arabic--may-be-p "عَلَم" "عَلَّم"))
  ;; ALL VOWELS WRITTEN, as from Latin letters: `nafs\=' is not `nafas\='.
  (should-not (classicist-arabic--may-be-p "نَفس" "نَفَس" t))
  (should (classicist-arabic--may-be-p "نَفس" "نَفَس"))
  (should-not (classicist-arabic--may-be-p "نَفَس" "نَفْس"))
  (should (classicist-arabic--may-be-p "كِتاب" "كِتَاب" t))
  (classicist-arabic-test--with
    (cl-flet ((ids (word &optional full)
                (mapcar (lambda (lemma) (plist-get lemma :id))
                        (classicist-arabic--lemmas word full))))
      (should (equal (ids "علم") '(1 2)))
      (should (equal (ids "عَلَّم") '(2)))
      (should (equal (ids "المبادئ") '(3)))
      (should-not (ids "يشتاقون")))
    (should (equal (classicist-arabic--root-of '("ع" "ل" "م")) "ع ل م"))
    (should-not (classicist-arabic--root-of '("ع" "ل")))
    (should (equal (classicist-arabic--search '("x") 'attached nil nil
                                              '((lemma . 3)))
                   '((2 (1 . 3)))))
    (should (equal (classicist-arabic--search '("x") 'attached nil nil
                                              '((root . "ع ل م")))
                   '((2 (0 . 1) (0 . 4)))))
    ;; A LEMMA AFTER A WORD, and one that is not after it.
    (should (equal (classicist-arabic--search '("في" "x") 'attached nil nil
                                              '(nil (lemma . 3)))
                   '((2 (1 . 2)))))
    (should-not (classicist-arabic--search '("الفصل" "x") 'attached nil nil
                                           '(nil (lemma . 3))))))

(ert-deftest classicist-arabic-search-goes-by-lemma-and-root ()
  (classicist-arabic-test--with
    (cl-letf (((symbol-function 'classicist-display-buffer)
               (lambda (buffer &rest _) (pop-to-buffer-same-window buffer)))
              (classicist-arabic-search-forms 'attached))
      (unwind-protect
          (cl-flet ((header () (classicist-arabic-search--header)))
            (classicist-arabic-search "mabda'")
            (set-buffer (window-buffer))
            (should (string-search " 0 in 0 texts" (header)))
            (classicist-arabic-search-by-lemma)
            (should (string-search "1 in 1 text" (header)))
            (should (string-search "gloss" (header)))
            (should-error (classicist-arabic-search-toggle-exact) :type 'user-error)
            (should-error (classicist-arabic-search-by-lemma) :type 'user-error)
            (classicist-arabic-search-visit)
            (should (looking-at-p "المبادئ"))
            (set-buffer "*Arabic search*")
            ;; ANOTHER SEARCH goes by lemma too; what has none by its letters.
            (classicist-arabic-search "ya^stAqUn")
            (set-buffer "*Arabic search*")
            (should (string-search "1 in 1 text" (header)))
            (should (string-search "no dictionary" (header)))
            (classicist-arabic-search "`ilm")
            (set-buffer "*Arabic search*")
            (should (string-search "1 in 1 text" (header)))
            (classicist-arabic-search-by-root)
            (should (string-search "2 in 1 text" (header)))
            (should (string-search "ع-ل-م" (header)))
            (classicist-arabic-search "` l m")
            (set-buffer "*Arabic search*")
            (should (string-search "2 in 1 text" (header)))
            (should (string-search "ع-ل-م" (header)))
            (classicist-arabic-search-cycle-forms)
            (should (string-search " 0 in 0 texts" (header))))
        (kill-buffer "*Arabic search*")))))

(ert-deftest classicist-arabic-tab-finds ()
  (classicist-arabic-test--with
    (cl-flet ((term (&rest row) (classicist-arabic-tab--term row nil)))
      (should (equal (plist-get (term :kind 'word :value "fy") :value) "في"))
      (should (equal (plist-get (term :kind 'lemma :value "المبادئ") :value)
                     "مَبْدَأ"))
      (should (equal (plist-get (term :kind 'root :value "`lm") :value) "ع ل م"))
      (should-error (term :kind 'root :value "zzz") :type 'user-error)
      (should-error (term :kind 'word :value "...") :type 'user-error)
      (let ((knowledge (append (term :kind 'word :value "العلم") '(:element 0)))
            (senses (append (term :kind 'word :value "الحواس") '(:element 1))))
        (cl-flet ((found (within &rest more)
                    (classicist-arabic-tab--passages
                     2 (list knowledge (append senses more)) within)))
          ;; THE FOURTH WORD AND THE TENTH.
          (should (equal (found nil) '((0 (4 1 0) (10 1 1)))))
          (should (found 6))
          (should-not (found 5))
          (should (found nil :within 6))
          (should-not (found nil :within 5))
          (should (found nil :relation 'after))
          (should-not (found nil :relation 'before))
          (should-not (found nil :negate t))
          (should (equal (found 5 :negate t) '((0 (4 1 0))))))))))

(ert-deftest classicist-arabic-tab-writes ()
  (classicist-arabic-test--with
    (let* ((classicist-arabic-tab-margin 2)
           (text (car (classicist-arabic--texts "id = 2")))
           (term (append (classicist-arabic-tab--term
                          '(:kind root :value "`lm") nil)
                         '(:element 0)))
           (job (list :terms (list term) :texts (list text) :within 20
                      :text nil :passages nil :block nil :string nil
                      :words nil :marks nil)))
      (with-temp-buffer
        (while (classicist-arabic-tab--step job))
        (should (string-search "Author, Work a (ed. A)\nI\n" (buffer-string)))
        (should (string-search "\nكل الناس يشتاقون إلى العلم بالطبع والدليل …\n"
                               (buffer-string)))
        (should (equal (get-text-property 1 'classicist-search-tab-cite)
                       "Author, Work a I"))
        ;; AS THE TAB READS THEM.
        (should (= 1 (length (classicist-search-tab--entries
                              (point-min) (point-max)))))
        (goto-char (text-property-any (point-min) (point-max) 'match t))
        (should (looking-at "الناس"))
        (should (equal (get-text-property (point) 'classicist-arabic-hit)
                       (list text 0 3 8)))))))

(ert-deftest classicist-arabic-tab-corpora ()
  (classicist-arabic-test--with
    (let ((classicist-features '(arabic)))
      (should (classicist-arabic-tab--available "arabic"))
      (should-not (classicist-arabic-tab--available "openiti"))
      (should (equal (classicist-arabic-tab--authors "arabic")
                     '(("Author" "Author"))))
      (should (= 3 (length (classicist-arabic-tab--works "arabic" "Author")))))
    (let ((classicist-features '(texts)))
      (should-not (classicist-arabic-tab--available "arabic")))))

(provide 'classicist-arabic-test)
;;; classicist-arabic-test.el ends here
