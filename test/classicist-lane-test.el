;;; classicist-lane-test.el --- tests of Lane\='s lexicon  -*- lexical-binding: t; -*-

;;; Commentary:

;; AN INVENTED LEXICON of three roots, made by `lane-index.py\=' itself, so that
;; what the one writes is what the other reads.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'classicist-browser)
(require 'classicist-lane)
(require 'classicist-arabic-parse)

(defvar classicist-lookup-show-analysis)

(defconst classicist-lane-test--script
  (expand-file-name "../lane-index.py"
                    (file-name-directory (or load-file-name buffer-file-name)))
  "The script that makes the lexicon.")

(defconst classicist-lane-test--text
  (cl-flet ((entry (form word rest)
              (format "<entryFree><form>%s<orth orig=\"\" lang=\"ar\">%s</orth></form> %s</entryFree>"
                      (if form (format "<itype>%s</itype> " form) "") word rest))
            (root (name &rest entries)
              (format "<div2 type=\"root\"><head><foreign lang=\"ar\">%s</foreign></head>%s</div2>"
                      name (string-join entries))))
    (concat "<TEI.2>"
            (root "نفس"
                  (entry "1" "نَفُسَ" "<hi rend=\"ital\">It was precious.</hi> See 2.")
                  (entry "2" "نفّسهُ" "see <orth type=\"arrow\" lang=\"ar\">نَفَسٌ</orth>.")
                  (entry nil "نَفْسٌ" "<hi rend=\"ital\">The soul.</hi>")
                  (entry nil "نَفَسٌ" "<hi rend=\"ital\">Breath.</hi> <pb n=\"7\"/>"))
            (root "قوى"
                  (entry "1" "قَوِىَ" "strong")
                  (entry nil "فُوَّةٌ" "<hi rend=\"ital\">Strength.</hi>"))
            (root "عب" (entry "1" "عَبَّ" "drank; see <foreign lang=\"ar\">نَفْسٌ</foreign>, and art. <foreign lang=\"ar\">قوى</foreign>"))
            "</TEI.2>"))
  "The text of the invented lexicon.")

(defmacro classicist-lane-test--with (&rest body)
  "Run BODY with the invented lexicon, and no Arabic texts."
  (declare (indent 0))
  `(progn
     (skip-unless (and (fboundp 'sqlite-available-p) (sqlite-available-p)
                       (executable-find "python3")))
     (let* ((directory (make-temp-file "lane" t))
            (classicist-lane-directory directory)
            (classicist-lane--connection nil)
            (classicist-arabic-database (expand-file-name "none.db" directory))
            (classicist-arabic--connection nil)
            (text (expand-file-name "text.xml" directory)))
       (unwind-protect
           (progn
             (let ((coding-system-for-write 'utf-8))
               (write-region classicist-lane-test--text nil text nil 'silent))
             (should
              (eq 0 (call-process
                     "python3" nil nil nil "-c"
                     "import importlib.util as u, sys, xml.etree.ElementTree as E
s = u.spec_from_file_location('lane', sys.argv[1]); m = u.module_from_spec(s)
sys.dont_write_bytecode = True; s.loader.exec_module(m)
m.write(sys.argv[3], [E.parse(sys.argv[2]).getroot()])"
                     classicist-lane-test--script text
                     (expand-file-name "lane.db" directory))))
             (save-window-excursion
               (cl-letf (((symbol-function 'classicist-display-buffer)
                          (lambda (buffer &rest _)
                            (pop-to-buffer-same-window buffer))))
                 ,@body)))
         (when (sqlitep (cddr classicist-lane--connection))
           (sqlite-close (cddr classicist-lane--connection)))
         (when (get-buffer "*Lane*") (kill-buffer "*Lane*"))
         (delete-directory directory t)))))

(defun classicist-lane-test--labels (word &optional full)
  "What the places of WORD, with FULL vowels or not, are called."
  (mapcar #'classicist-lane--label (classicist-lane--find word full)))

(ert-deftest classicist-lane-finds-words-and-roots ()
  (classicist-lane-test--with
    (should (equal (classicist-lane-test--labels "نَفس" t) '("نَفْسٌ")))
    (should (equal (classicist-lane-test--labels "نَفَس" t) '("نَفَسٌ")))
    (should (= 4 (length (classicist-lane-test--labels "نفس"))))
    (should (equal (classicist-lane-test--labels "والنفس")
                   (classicist-lane-test--labels "نفس")))
    (should (equal (classicist-lane-test--labels "ن ف س") '("نفس")))
    ;; A SECOND LETTER DOUBLED, and a weak one that is another.
    (should (equal (classicist-lane-test--labels "ع ب ب") '("عب")))
    (should (equal (classicist-lane-test--labels "ق و ي") '("قوى")))
    (should-not (classicist-lane-test--labels "كتاب"))))

(ert-deftest classicist-lane-goes-by-the-lemma ()
  (classicist-lane-test--with
    (cl-flet ((labels-of (lemma root pos)
                (mapcar #'classicist-lane--label
                        (classicist-lane--of-lemma
                         (list :lemma lemma :root root :pos pos)))))
      (should (equal (labels-of "نَفْس" "ن ف س" "noun") '("نَفْسٌ")))
      (should (equal (car (labels-of "نَفُس-ُ" "ن ف س" "verb")) "نَفُسَ"))
      ;; A HEADWORD MISREAD, and a word that has none.
      (should (equal (labels-of "قُوَّة" "ق و ي" "noun") '("فُوَّةٌ")))
      (should (equal (labels-of "تَقْوِيَة" "ق و ي" "noun") '("قوى"))))
    (cl-letf (((symbol-function 'classicist-arabic--lemmas)
               (lambda (&rest _)
                 '((:lemma "نَفْس" :root "ن ف س" :pos "noun" :same 0)))))
      (should (equal (classicist-lane-test--labels "لأنفسهم") '("نَفْسٌ"))))))

(ert-deftest classicist-lane-shows-an-article ()
  (classicist-lane-test--with
    (classicist-lane-lookup "nafs")
    (with-current-buffer "*Lane*"
      (should (looking-at-p "نَفْسٌ"))
      (should (string-search "3 of 4   Lane, p. 1" (classicist-lane--header)))
      (should (eq 'italic (save-excursion (search-forward "The soul")
                                          (get-text-property (1- (point)) 'face))))
      (classicist-lane-next)
      (should (looking-at-p "نَفَسٌ"))
      (should-error (classicist-lane-next) :type 'user-error)
      (classicist-lane-previous)
      (classicist-lane-previous)
      (should (looking-at-p "2 نفّسهُ"))
      (classicist-lane-next-root)
      (should (string-search "Lane, p. 7" (classicist-lane--header)))
      (classicist-lane-next-root)
      (should-error (classicist-lane-next-root) :type 'user-error)
      (should-error (classicist-lane-lookup "ktb") :type 'user-error))))

(ert-deftest classicist-lane-has-the-analysis-over-the-entry ()
  "What a word was parsed as stands over the entry it led to, and goes with it."
  (classicist-lane-test--with
    (let ((classicist-lookup-show-analysis t))
      (cl-letf (((symbol-function 'classicist-arabic-parse--heading)
                 (lambda (word place)
                   (format "Analysis of %s: %s\n" word
                           (classicist-lane--label place)))))
        (classicist-lane-lookup "نَفَس")
        (with-current-buffer "*Lane*"
          (should (looking-at-p "Analysis of نَفَس: نَفَسٌ\nنَفَسٌ"))
          ;; IT IS OF THE ENTRY, for going about and for what the keys act on.
          (let ((entry (classicist-lane--entry-here)))
            (classicist-lane-previous)
            (should (looking-at-p "نَفْسٌ"))
            (classicist-lane-next)
            (should (looking-at-p "Analysis"))
            (should (equal entry (classicist-lane--entry-here))))
          ;; GONE WITH THE WORD, and there again on the way back.
          (classicist-lane-lookup "ق و ي")
          (should-not (string-search "Analysis" (buffer-string)))
          (classicist-lane-back)
          (should (looking-at-p "Analysis of نَفَس"))))
      (let ((classicist-lookup-show-analysis nil))
        (classicist-lane-lookup "نَفَس")
        (with-current-buffer "*Lane*"
          (should-not (string-search "Analysis" (buffer-string))))))))

(ert-deftest classicist-lane-shares-the-window-of-the-dictionaries ()
  (require 'classicist-windows)
  (let ((pop-up-frames nil) (classicist-window-behaviour 'defer)
        (buffers nil))
    (unwind-protect
        (save-window-excursion
          (delete-other-windows)
          (switch-to-buffer "*scratch*")
          (let ((text (selected-window)))
            (dolist (one '(("*t-lane*" . classicist-lane-mode)
                           ("*t-glossarium*" . classicist-glossga-mode)
                           ("*t-parse*" . classicist-arabic-parse-mode)))
              (let ((buffer (get-buffer-create (car one))))
                (push buffer buffers)
                (with-current-buffer buffer (funcall (cdr one)))
                (should (eq 'lookup (classicist--buffer-role buffer)))
                (select-window text)
                (classicist-glossga--display buffer)
                (should (eq buffer (window-buffer)))
                (should (length= (window-list) 2))))
            (should (equal "*scratch*" (buffer-name (window-buffer text))))))
      (mapc #'kill-buffer buffers))))

(ert-deftest classicist-lane-follows-links-and-comes-back ()
  (classicist-lane-test--with
    (classicist-lane-lookup "n f s")
    (with-current-buffer "*Lane*"
      ;; IN THE SAME ARTICLE, which is not written again.
      (let ((ticks (buffer-chars-modified-tick)) link)
        (classicist-lane-next-link)
        (should (looking-at-p "2\\."))
        (classicist-lane-next-link)
        (should (looking-at-p "نَفَسٌ"))
        (should (string-search "Breath" (classicist-lane--preview
                                         (classicist-lane--place
                                          (get-text-property
                                           (point) 'classicist-lane-place)))))
        (setq link (point))
        (push-button)
        (should (looking-at-p "نَفَسٌ\u200e Breath"))
        (should (= ticks (buffer-chars-modified-tick)))
        ;; BACK TO THE LINK and not to the head of its entry, and there again.
        (classicist-lane-back)
        (should (= link (point)))
        (classicist-lane-forward)
        (should (looking-at-p "نَفَسٌ\u200e Breath"))
        (should-error (classicist-lane-forward) :type 'user-error)
        (classicist-lane-back))
      ;; THE NUMBER OF A FORM, and a word and a root elsewhere.
      (goto-char (point-min))
      (search-forward "See 2")
      (backward-char)
      (classicist-lane-follow)
      (should (looking-at-p "2 نفّسهُ"))
      (classicist-lane-lookup "`abb")
      (let (link)
        (search-forward "see ")
        (setq link (point))
        (classicist-lane-follow)
        (should (looking-at-p "نَفْسٌ"))
        (classicist-lane-back)
        (should (= link (point)))
        (should (equal "عب" classicist-lane--name)))
      (search-forward "art. ")
      (classicist-lane-follow)
      (should (equal "قوى" classicist-lane--name))
      ;; A NEW WAY taken from here ends the one that led on.
      (should-not classicist-lane--after))))

(ert-deftest classicist-lane-by-a-click ()
  "A click looks a word up, with the gesture of the browser, and only a word."
  (classicist-lane-test--with
    (let* ((map (copy-keymap classicist-arabic-text-mode-map))
           (classicist-arabic-text-mode-map map)
           (classicist-browser-mouse-keys '(("<mouse-1>" . classicist-browser-lookup)))
           (looked nil))
      (defvar classicist-browser-mouse-keys)
      (with-temp-buffer
        (classicist-arabic-text-mode)
        (should (eq #'classicist-arabic-click (keymap-lookup map "<mouse-1>")))
        (setq classicist-arabic--text '(:language "ar"))
        (let ((inhibit-read-only t))
          (insert "[p. 7] " (propertize "قال والنفس هي" 'classicist-arabic-at '(0 . 0))))
        (cl-letf (((symbol-function 'mouse-set-point) #'goto-char)
                  ((symbol-function 'classicist-glossga-lookup)
                   (lambda (word) (push word looked)))
                  ((symbol-function 'classicist--parse-and-lookup)
                   (lambda (word language) (push (list word language) looked))))
          ;; THE PAGE, and a space.
          (dolist (at '(2 11))
            (classicist-arabic-click at)
            (should-not (get-buffer "*Lane*")))
          (save-window-excursion
            (classicist-arabic-click 14)
            (with-current-buffer "*Lane*"
              (should (equal "نفس" classicist-lane--name))))
          (let ((classicist-arabic-click-dictionary 'glossarium))
            (classicist-arabic-click 14))
          ;; LANE NOT THERE, and a Greek text.
          (let ((classicist-lane-directory "/nonexistent/"))
            (classicist-arabic-click 14))
          (should (equal '("والنفس" "والنفس") looked))
          (setq classicist-arabic--text '(:language "gr"))
          (let ((inhibit-read-only t))
            (erase-buffer)
            (insert (propertize "ψυχὴ" 'classicist-arabic-at '(0 . 0))))
          (classicist-arabic-click 2)
          (should (equal '("ψυχὴ" "greek") (car looked))))))))

(ert-deftest classicist-lane-is-asked-from-the-arabic ()
  (classicist-lane-test--with
    (with-temp-buffer
      (insert "قال والنفس هي")
      (goto-char 7)
      (classicist-lane-here)
      (should (equal "*Lane*" (buffer-name (window-buffer)))))
    (with-temp-buffer
      (insert "no Arabic")
      (should-error (classicist-lane-here) :type 'user-error))
    (let ((classicist-lane-directory "/nonexistent/"))
      (should-error (classicist-lane-lookup "nafs") :type 'user-error))
    (dolist (map (list classicist-arabic-text-mode-map
                       classicist-arabic-search-mode-map
                       classicist-glossga-mode-map))
      (should (eq #'classicist-lane-here (keymap-lookup map "L"))))))

;; EVERY FEATURE AWAKE, where two modules may want the same key and the second
;; gives way without a word.
(ert-deftest classicist-lane-menu-has-all-the-arabic ()
  ;; ANY FOLDER WILL DO for Diogenes, which the base only wants named.
  (defvar diogenes-path)
  (unless (bound-and-true-p diogenes-path)
    (setq diogenes-path temporary-file-directory))
  (skip-unless (and (require 'transient nil t) (require 'diogenes nil t)
                    (require 'classicist nil t)))
  (let ((classicist-features
         '(texts lexica lemmata dictionaries diorisis treebank tei-corpora books
           notes windows arabic)))
    (classicist-define-menu)
    (pcase-dolist (`(,key . ,command)
                   '(("sA" . classicist-arabic-search)
                     ("ba" . classicist-arabic-open)
                     ("la" . classicist-glossga-lookup)
                     ("pa" . classicist-arabic-parse)
                     ("ln" . classicist-lane-lookup)))
      (should (string-search (symbol-name command)
                             (format "%S" (transient-get-suffix
                                           'diogenes key)))))))

(ert-deftest classicist-lane-small-words ()
  (cl-flet ((entry (word &optional full)
              (when-let* ((small (classicist-lane--small-word word full)))
                (or (cadr small) 'none))))
    (should (equal (entry "الذي") 'none))
    (should (equal (entry "والذي") 'none))
    (should (equal (entry "huwa") nil))
    (should (equal (entry "هُوَ" t) 'none))
    (should (equal (entry "هذه") "ذَا"))
    (should (equal (entry "ولم") "لَمْ"))
    (should (equal (entry "وقد") "قَدْ"))
    ;; WITH ITS VOWELS it is another word.
    (should-not (entry "فَقَدَ" t))
    (should-not (entry "كتاب"))))

(provide 'classicist-lane-test)
;;; classicist-lane-test.el ends here
