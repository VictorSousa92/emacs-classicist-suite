;;; classicist-search-test.el --- tests of the query and the search tab  -*- lexical-binding: t; -*-

;;; Commentary:

;; WHAT THE TAB AND THE QUERY DECIDE ON THEIR OWN, without Diogenes running:
;; how a word is folded and matched, which words of a passage the marking
;; picks, how a result's header is read, how authors become a corpus, and
;; how a word's settings become what Diogenes is sent.  `make ert' runs
;; them.  The passages are Plato's, as Diogenes printed them in a search of
;; a form of εἰμί directly before τούτων.

;;; Code:

(require 'ert)
(require 'classicist-query)
(require 'classicist-search-tab)

(defun classicist-search-test--words (text)
  "The words of TEXT, as the marking reads a passage."
  (with-temp-buffer
    (insert text)
    (classicist-query--passage-words (point-min) (point-max) "greek")))

(defun classicist-search-test--marked (text elements)
  "The words of TEXT that the marking picks for ELEMENTS, as strings.
ELEMENTS are query elements, the first being the one the others stand from."
  (with-temp-buffer
    (insert text)
    (let* ((words (classicist-query--passage-words (point-min) (point-max)
                                                   "greek"))
           (spec (cl-loop for e in elements
                          for first = t then nil
                          collect (list :sequences (classicist-query--matchers
                                                    e "greek")
                                        :relation (plist-get e :relation)
                                        :within (plist-get e :within)
                                        :first first
                                        :lang "greek")))
           (spans (classicist-query--passage-match words spec)))
      (mapcar (lambda (pair)
                (cons (buffer-substring-no-properties
                       (nth 2 (aref words (cadr pair)))
                       (nth 3 (aref words (cddr pair))))
                      (nth 2 (aref words (cadr pair)))))
              (sort spans (lambda (a b) (< (cadr a) (cadr b))))))))

(defconst classicist-search-test--eimi
  '(:kind lemma :value "εἰμί" :lang "greek"
    :forms ("εἰμί" "ἐστί" "ἐστι" "ἔστιν" "ἦν" "εἶναι" "ὂν" "ὄν" "οὐσῶν" "ᾖ" "εἴη"))
  "A lemma element with a few of εἰμί's forms.")

(defconst classicist-search-test--toutwn
  '(:kind word :value " τούτων " :lang "greek" :relation after :within 1)
  "τούτων as a whole word, directly after the first element.")

;;;; Folding and matching

(ert-deftest classicist-search-test-fold ()
  "A grave is an acute, a capital a small letter, a final sigma a sigma."
  (should (equal (classicist-query--fold "Καὶ" "greek")
                 (classicist-query--fold "καί" "greek")))
  (should (equal (classicist-query--fold "λόγος" "greek")
                 (classicist-query--fold "λόγοσ" "greek")))
  (should (equal (classicist-query--fold "ἀΐδιος" "greek")
                 (classicist-query--fold "ἀίδιος" "greek")))
  ;; BUT ACCENTS AND BREATHINGS COUNT: εἰ is not εἶ.
  (should-not (equal (classicist-query--fold "εἰ" "greek")
                     (classicist-query--fold "εἶ" "greek")))
  (should (equal (classicist-query--fold "Iuvat" "latin")
                 (classicist-query--fold "iuuat" "latin"))))

(ert-deftest classicist-search-test-looseness ()
  "How loosely a typed word matches, as Diogenes' unicode_pattern decides."
  (should (eq (classicist-query--looseness
               (classicist-query--fold "τουτων" "greek") "greek")
              t))
  (should (eq (classicist-query--looseness
               (classicist-query--fold "ἐστι" "greek") "greek")
              'accents))
  (should (null (classicist-query--looseness
                 (classicist-query--fold "ἐστί" "greek") "greek"))))

(ert-deftest classicist-search-test-broken-word ()
  "A word broken at a line's end is one word."
  (let ((words (classicist-search-test--words "ἐγγί-\nγνεσθαι ἄλλοθι")))
    (should (= (length words) 2))
    (should (equal (car (aref words 0))
                   (classicist-query--fold "ἐγγίγνεσθαι" "greek")))))

;;;; Marking only the words that satisfy the query

(ert-deftest classicist-search-test-marks-the-pair ()
  "Theaetetus 154b4: of the two ἦν, only the one before τούτων is marked."
  (let* ((text (concat "Οὐκοῦν εἰ μὲν ᾧ παραμετρούμεθα ἢ οὗ ἐφαπτόμεθα\n"
                       "μέγα ἢ λευκὸν ἢ θερμὸν ἦν, οὐκ ἄν ποτε ἄλλῳ προσπεσὸν\n"
                       "παραμετρούμενον ἢ ἐφαπτόμενον ἕκαστον ἦν τούτων, οὐκ"))
         (marked (classicist-search-test--marked
                  text (list classicist-search-test--eimi
                             classicist-search-test--toutwn))))
    (should (equal (mapcar #'car marked) '("ἦν" "τούτων")))
    ;; THE SECOND ἦν, by its place in the text.
    (should (= (cdar marked) (1+ (string-match "ἦν τούτων" text))))))

(ert-deftest classicist-search-test-no-inner-match ()
  "Politicus 288b1: εἶναι τούτων, and ἐστι further on is not marked."
  (let ((marked (classicist-search-test--marked
                 (concat "ἆρ' ἕτερον εἶναι τούτων λεκτέον,\n"
                         "ἐν ᾧ τὰ πλεῖστά ἐστι τῶν πάλαι ῥηθέντων")
                 (list classicist-search-test--eimi
                       classicist-search-test--toutwn))))
    (should (equal (mapcar #'car marked) '("εἶναι" "τούτων")))))

(ert-deftest classicist-search-test-across-a-line ()
  "Politicus 303a8: οὐσῶν at a line's end, τούτων at the next one's start."
  (let ((marked (classicist-search-test--marked
                 (concat "διὸ γέγονε πασῶν μὲν νομίμων τῶν πολιτειῶν οὐσῶν\n"
                         "τούτων χειρίστη, παρανόμων δὲ οὐσῶν συμπασῶν")
                 (list classicist-search-test--eimi
                       classicist-search-test--toutwn))))
    (should (equal (mapcar #'car marked) '("οὐσῶν" "τούτων")))))

(ert-deftest classicist-search-test-not-near-enough ()
  "Euthyphro 7d7: ὦ is four words before τούτων, so within 1 finds nothing."
  (should (null (classicist-search-test--marked
                 "Ἀλλ' ἔστιν αὕτη ἡ διαφορά, ὦ Σώκρατες, καὶ περὶ τούτων."
                 (list (plist-put (copy-sequence classicist-search-test--eimi)
                                  :forms '("ἔστιν" "ὦ"))
                       classicist-search-test--toutwn)))))

;;;; The tab: headers, authors, a word's settings

(ert-deftest classicist-search-test-header ()
  "A result's header gives its author and work, with or without dates."
  (dolist (line '("Plato Phil. (c. 5-4 B.C.), Euthyphro (0059: 001)"
                  "Plato Phil., Euthyphro"))
    (with-temp-buffer
      (insert line "\nStephanus page 3, section b, line 3\n")
      (should (equal (cdr (classicist-search-tab--entry-work (point-min)))
                     '("Plato Phil." "Euthyphro")))))
  (with-temp-buffer
    (insert "Plato Phil. (c. 5-4 B.C.), Alcibiades i [Sp.] (0059: 013)\n")
    (should (equal (nth 2 (classicist-search-tab--entry-work (point-min)))
                   "Alcibiades i [Sp.]"))))

(ert-deftest classicist-search-test-corpus ()
  "A choice of authors and works, and the corpus a search is given, agree."
  (should (equal (classicist-search-tab--pick->corpus '(("0059" . all)) "tlg")
                 '(:type "tlg" :authors ["0059"])))
  (let ((pick '(("0059" "004" "011") ("0086" . all))))
    (should (equal (classicist-search-tab--pick->corpus pick "tlg")
                   '(:type "tlg" :authors (:0059 ["004" "011"] :0086 1))))
    (should (equal (classicist-search-tab--corpus->pick
                    (classicist-search-tab--pick->corpus pick "tlg"))
                   pick)))
  (should (null (classicist-search-tab--pick->corpus nil "tlg"))))

(ert-deftest classicist-search-test-word-settings ()
  "Where in a word, and the diacritics, become what Diogenes is sent."
  (let ((row (list :kind 'word :value "τούτων" :match 'whole
                   :diacritics 'typed)))
    (should (equal (plist-get (classicist-search-tab--element row "greek") :value)
                   " τούτων "))
    (should (equal (plist-get (classicist-search-tab--element
                               (plist-put (copy-sequence row) :match 'start)
                               "greek")
                              :value)
                   " τούτων"))
    (should (equal (plist-get (classicist-search-tab--element
                               (plist-put (copy-sequence row) :diacritics 'all)
                               "greek")
                              :value)
                   " τουτων ")))
  ;; AN OLD ROW, with the whole-word flag of before.
  (should (eq (classicist-search-tab--match '(:whole t)) 'whole))
  (should (eq (classicist-search-tab--match '(:whole nil)) 'anywhere))
  ;; BREATHINGS KEPT where only the accents go, in Greek and in beta code.
  (should (equal (classicist-search-tab--without-diacritics "ἐστί" 'accents)
                 (ucs-normalize-NFC-string "ἐστι")))
  ;; AND THE IOTA STAYS: under case folding the iota subscript the class
  ;; removes is the same letter as ι, and every iota went with the accents.
  (should (equal (classicist-search-tab--without-diacritics "καί" 'all)
                 (ucs-normalize-NFC-string "και")))
  (should (equal (classicist-query--strip "καί")
                 (ucs-normalize-NFC-string "και")))
  (should (equal (classicist-search-tab--without-diacritics "e)sti/" 'accents)
                 "e)sti"))
  (should (equal (classicist-search-tab--without-diacritics "e)sti/" 'all)
                 "esti")))

(ert-deftest classicist-search-test-progress ()
  "A running search says how long it has run and where it has got to."
  (let ((said (classicist-search-tab--progress
               (list :started (- (float-time) 75)
                     :found '(("k" "Plato Phil." "Sophista" 3))))))
    (should (string-match-p "1 min 1[45] s" said))
    (should (string-match-p "at Plato Phil\\., Sophista" said))))

(ert-deftest classicist-search-test-click-in-padding ()
  "A click in a field's padding goes to the end of its text, or its start."
  (with-temp-buffer
    (let ((field (widget-create 'editable-field :size 12 :format "%v" "aristo")))
      (widget-setup)
      (should (= (classicist-search-tab--field-text-end field)
                 (+ (widget-field-start field) 6)))))
  (with-temp-buffer
    (let ((field (widget-create 'editable-field :size 12 :format "%v" "")))
      (widget-setup)
      (should (= (classicist-search-tab--field-text-end field)
                 (widget-field-start field))))))

(ert-deftest classicist-search-test-title-link ()
  "A result's title is a link on each line's text, and on nothing between.
SKIPPED WHERE THE LOOKUP CANNOT LOAD in batch, which needs the base."
  (skip-unless (ignore-errors (require 'classicist-lookup) t))
  (with-temp-buffer
    ;; AS THE BASE LAYS A RESULT OUT: the header property from the blank line
    ;; before the title to the indentation of the passage's first line.
    (insert (propertize "\nPlato Phil., Sophista\nStephanus page 237, section c, line 1\n\n      "
                        'header t)
            "ἕτερον ὂν τούτων")
    (let ((classicist-search-header-links t))
      (classicist-search--header-links (point-min) (point-max)))
    (goto-char (point-min))
    (let* ((first (- (search-forward "Plato") 5))
           (last (progn (search-forward "line 1") (point))))
      (should (get-text-property first 'classicist-search-title))
      (should (get-text-property (1- last) 'classicist-search-title))
      ;; NOT THE NEWLINE BETWEEN ITS LINES, where a hover would run to the
      ;; window's edge and over the next line's number; nor the blank line
      ;; before, nor the passage after.
      (should-not (get-text-property (save-excursion (goto-char first)
                                                     (line-end-position))
                                     'classicist-search-title))
      (should-not (get-text-property (point-min) 'classicist-search-title))
      (should-not (get-text-property last 'classicist-search-title))
      (should-not (get-text-property (- (point-max) 3) 'classicist-search-title))
      ;; AND THE TITLE IS ITS TWO LINES, which a hover underlines together.
      (should (= (length (classicist-search--title-segments first)) 2)))))

(ert-deftest classicist-search-test-warnings ()
  "Only this search's warnings are counted, and only those that say something."
  (let ((buffer (get-buffer-create "*diogenes-warnings*")))
    (unwind-protect
        (progn
          (with-current-buffer buffer
            (erase-buffer)
            (insert "an old warning\n"))
          (let ((start (classicist-search-tab--warnings-size)))
            (with-current-buffer buffer
              (goto-char (point-max))
              (insert ">>ARRAY(0x5604050fa378)\n\n"
                      "Process diogenes-search stderr finished\n"
                      "WARNING: Diogenes found 1 extra instance of LE/GW in author 0033, work 002. \n"
                      "WARNING: Diogenes found 2 extra instances of LE/GEI in author 0085, work 011. \n"
                      "TOUTWN is not in the word-list!\n"))
            (should (= (classicist-search-tab--warnings-since start) 1))))
      (kill-buffer buffer))))

(ert-deftest classicist-search-test-results-direction ()
  "The results are looked for where the layout puts them."
  (dolist (case '((below . below) (above . above) (beside . right)))
    (let ((classicist-search-tab-results-position (car case)))
      (should (eq (classicist-search-tab--results-direction) (cdr case))))))

(ert-deftest classicist-search-test-complete-where ()
  "Completions are offered in a lemma's field once something is typed in it."
  (with-temp-buffer
    (let ((lemma (widget-create 'editable-field :size 12 :format "%v"
                                :classicist-kind 'lemma "αυ")))
      (insert "\n")
      (let ((word (widget-create 'editable-field :size 12 :format "%v"
                                 :classicist-kind 'word "τουτ")))
        (widget-setup)
        (goto-char (widget-field-start lemma))
        (should-not (classicist-search-tab--in-lemma-p))
        (forward-char 2)
        (should (classicist-search-tab--in-lemma-p))
        ;; NOTHING IN A WORD'S FIELD.
        (goto-char (+ (widget-field-start word) 2))
        (should-not (classicist-search-tab--in-lemma-p))))))

(ert-deftest classicist-search-test-greek-kept ()
  "The Greek of the lemmata is kept in a file and read back without converting.
SKIPPED WHERE THE COMPLETION CANNOT LOAD in batch."
  (skip-unless (ignore-errors (require 'diogenes-complete) t))
  (let* ((dir (make-temp-file "classicist-cache" t))
         (list-file (expand-file-name "greek-lemmata.txt" dir))
         (diogenes-complete-cache-directory dir)
         (calls 0)
         (fresh (lambda ()
                  (setq diogenes-complete--greek (make-hash-table :test #'equal)
                        diogenes-complete--greek-read nil
                        diogenes-complete--greek-new nil))))
    (unwind-protect
        (progn
          (with-temp-file list-file (insert "lo/gos\t1\n"))
          (cl-letf (((symbol-function 'diogenes-complete--lemmata-file)
                     (lambda (_lang) list-file))
                    ((symbol-function 'diogenes--beta-to-utf8)
                     (lambda (beta) (setq calls (1+ calls))
                       (if (equal beta "lo/gos") "λόγος" (concat "G:" beta)))))
            ;; A FIRST SESSION: converted, and kept.
            (funcall fresh)
            (should (equal (diogenes-complete--greek-of "a)/nqrwpos") "G:a)/nqrwpos"))
            (diogenes-complete--greek-save)
            ;; A SECOND: read from the file, nothing converted.
            (funcall fresh)
            (setq calls 0)
            (should (equal (diogenes-complete--greek-of "a)/nqrwpos") "G:a)/nqrwpos"))
            (should (= calls 0)))
          ;; AND NOTHING WRITTEN where the conversion gives back beta code.
          (delete-file (diogenes-complete--greek-file))
          (cl-letf (((symbol-function 'diogenes-complete--lemmata-file)
                     (lambda (_lang) list-file))
                    ((symbol-function 'diogenes--beta-to-utf8) #'identity))
            (funcall fresh)
            (diogenes-complete--greek-of "a)/nqrwpos")
            (diogenes-complete--greek-save)
            (should-not (file-exists-p (diogenes-complete--greek-file)))))
      (delete-directory dir t)
      (funcall fresh))))

(ert-deftest classicist-search-test-candidates-kept ()
  "The built candidates are kept in a file and read back the next session.
SKIPPED WHERE THE COMPLETION CANNOT LOAD in batch."
  (skip-unless (ignore-errors (require 'diogenes-complete) t))
  (let* ((dir (make-temp-file "classicist-cache" t))
         (list-file (expand-file-name "greek-lemmata.txt" dir))
         (diogenes-complete-cache-directory dir)
         (reads 0)
         (first nil))
    (unwind-protect
        (progn
          (with-temp-file list-file (insert "lo/gos\t1\n"))
          (cl-letf (((symbol-function 'diogenes-complete--lemmata-file)
                     (lambda (_lang) list-file))
                    ((symbol-function 'diogenes-complete--pairs)
                     (lambda (_lang) (setq reads (1+ reads))
                       '(("le/gw" . "legw") ("lo/gos" . "logos"))))
                    ((symbol-function 'diogenes--beta-to-utf8)
                     (lambda (beta) (if (equal beta "le/gw") "λέγω" "λόγος")))
                    ((symbol-function 'diogenes-complete--greek-load) #'ignore)
                    ((symbol-function 'diogenes-complete--greek-save) #'ignore))
            ;; A FIRST SESSION: built from the word list, and kept.
            (let ((diogenes-complete--built (make-hash-table :test 'equal))
                  (diogenes-complete--greek (make-hash-table :test #'equal)))
              (setq first (car (diogenes-complete--built "greek"))))
            (should (= reads 1))
            (should (file-exists-p (diogenes-complete--built-file "greek")))
            ;; A SECOND: read back, the word list not touched, the same
            ;; candidates, the Greek in them still hidden.
            (let ((diogenes-complete--built (make-hash-table :test 'equal)))
              (let ((again (car (diogenes-complete--built "greek"))))
                (should (= reads 1))
                (should (equal (mapcar #'substring-no-properties (mapcar #'car again))
                               (mapcar #'substring-no-properties (mapcar #'car first))))
                (let ((candidate (car (car again))))
                  (should (get-text-property (1- (length candidate)) 'invisible
                                             candidate)))))))
      (delete-directory dir t))))

(ert-deftest classicist-search-test-chooser ()
  "The chooser under a lemma's field: Greek under the field, beta after, chosen."
  (let ((greek '(("le/gw" . "λέγω") ("le/gnh" . "λέγνη") ("lo/gos" . "λόγος"))))
    (cl-letf (((symbol-function 'classicist-search-tab--language)
               (lambda (&rest _) "greek"))
              ((symbol-function 'classicist-search-tab--lemma-pairs)
               (lambda (_lang) '(("le/gnh" . "legnh") ("le/gw" . "legw")
                                 ("lo/gos" . "logos"))))
              ((symbol-function 'diogenes-complete--filter)
               (lambda (input pairs)
                 (mapcar #'car (seq-filter (lambda (p) (string-prefix-p input (car p)))
                                           pairs))))
              ((symbol-function 'diogenes-complete--candidate-beta) #'identity)
              ((symbol-function 'diogenes-complete--greek-of)
               (lambda (beta) (cdr (assoc beta greek))))
              ((symbol-function 'classicist-query--as-typed)
               (lambda (beta _lang) (cdr (assoc beta greek)))))
      (with-temp-buffer
        (insert "   Lemma ")
        (let ((field (widget-create 'editable-field :size 12 :format "%v"
                                    :classicist-kind 'lemma "le/g"))
              (column nil))
          (insert " …\n")
          (widget-setup)
          (setq column (save-excursion (goto-char (widget-field-start field))
                                       (current-column)))
          (goto-char (+ (widget-field-start field) 4))
          (classicist-search-tab--chooser-update)
          (should (classicist-search-tab--chooser-open-p))
          (let ((lines (cdr (split-string (overlay-get (car classicist-search-tab--chooser)
                                                       'after-string)
                                          "\n"))))
            ;; SHORTEST FIRST, THE GREEK AT THE FIELD'S COLUMN, THE BETA AFTER.
            (should (string-prefix-p (concat (make-string column ?\s) "λέγω")
                                     (substring-no-properties (nth 0 lines))))
            (should (string-match-p "le/gw\\'" (substring-no-properties (nth 0 lines))))
            (should (string-prefix-p (concat (make-string column ?\s) "λέγνη")
                                     (substring-no-properties (nth 1 lines))))
            ;; A CLICK: the press does nothing, so that point stays in the
            ;; field and the chooser open; the release chooses.
            (let ((map (get-text-property column 'keymap (nth 0 lines))))
              (should (eq (lookup-key map [down-mouse-1]) #'ignore))
              (should (functionp (lookup-key map [mouse-1])))))
          ;; DOWN ONE, AND CHOSEN: the Greek in the field, the chooser closed.
          (classicist-search-tab-chooser-next)
          (classicist-search-tab-chooser-choose)
          (should-not (classicist-search-tab--chooser-open-p))
          (should (equal (string-trim (widget-value field)) "λέγνη")))))))

(ert-deftest classicist-search-test-corpora-rows ()
  "The corpora go on to a second row where the window is narrow."
  (cl-flet ((rows (width)
              (cl-letf (((symbol-function 'get-buffer-window) (lambda (&rest _) t))
                        ((symbol-function 'window-width) (lambda (&rest _) width)))
                (with-temp-buffer
                  (setq-local classicist-search-tab--state (list :corpus "tlg"))
                  (classicist-search-tab--draw-corpora)
                  (should (string-search "Diorisis" (buffer-string)))
                  (split-string (buffer-string) "\n" t "[ \t]+")))))
    (should (length= (rows 200) 1))
    (should (> (length (rows 50)) 1))
    (dolist (row (rows 50))
      (should (<= (string-width row) 50)))))

(ert-deftest classicist-search-test-switch-closes-chooser ()
  "Another corpus closes the list of lemmata offered for the one left."
  (let ((closed nil))
    (cl-letf (((symbol-function 'classicist-search-tab--sync) #'ignore)
              ((symbol-function 'classicist-search-tab--render) #'ignore)
              ((symbol-function 'classicist-search-tab-chooser-close)
               (lambda () (setq closed t))))
      (with-temp-buffer
        (setq-local classicist-search-tab--state (list :corpus "tlg"))
        (classicist-search-tab-switch "phi")
        (should (equal "phi" (classicist-search-tab--get :corpus)))
        (should closed)))))

;;;; The concordance

(ert-deftest classicist-search-test-concordance-location ()
  "A header's location line, written as it is cited."
  (should (equal (classicist-search-concordance--location
                  "Stephanus page 237, section c, line 1")
                 "237c1"))
  (should (equal (classicist-search-concordance--location
                  "Bekker page 25a, line 20")
                 "25a20"))
  (should (equal (classicist-search-concordance--location
                  "book 1, chapter 2, section 3")
                 "1.2.3")))

(ert-deftest classicist-search-test-concordance-line ()
  "A passage as a line of the concordance: citation, before, the hit, after."
  (should (equal (classicist-search-concordance--flat "πλεῖ-\nστά ἐστι")
                 "πλεῖστά ἐστι"))
  (with-temp-buffer
    (insert (propertize "\nPlato Phil., Sophista\nStephanus page 237, section c, line 1\n\n"
                        'header t)
            "ἆρ' ἕτερον " (propertize "εἶναι" 'match t) " "
            (propertize "τούτων" 'match t)
            " λεκτέον,\nἐν ᾧ τὰ πλεῖ-\nστά ἐστι\n\n______________________________\n")
    (should (equal (cdr (classicist-search-concordance--record (point-min) (point-max)))
                   '("Plato, Sophista 237c1" "ἆρ' ἕτερον" "εἶναι τούτων"
                     "λεκτέον, ἐν ᾧ τὰ πλεῖστά ἐστι"))))
  ;; NOTHING MARKED, NO LINE.
  (with-temp-buffer
    (insert (propertize "\nPlato Phil., Sophista\nline 1\n\n" 'header t)
            "ἕτερον\n\n___\n")
    (should (null (classicist-search-concordance--record (point-min) (point-max))))))

(ert-deftest classicist-search-test-concordance-occurrences ()
  "A line for every occurrence where the search has one element; one word broken
across a line, one occurrence; the old single line otherwise."
  (with-temp-buffer
    (insert (propertize "\nPlato Phil., Sophista\nStephanus page 237, section c, line 1\n\n"
                        'header t)
            "ὅτι " (propertize "λέγει" 'match t) " καὶ "
            (propertize "ἔλε" 'match t) "-\n" (propertize "γεν" 'match t)
            " οὕτως\n\n______________________________\n")
    (let ((lines (classicist-search-concordance--records (point-min) (point-max) t)))
      (should (= (length lines) 2))
      (should (equal (mapcar (lambda (r) (nth 3 r)) lines) '("λέγει" "ἔλεγεν")))
      (should (equal (nth 2 (car lines)) "ὅτι"))
      (should (equal (nth 4 (car lines)) "καὶ ἔλεγεν οὕτως")))
    (should (= (length (classicist-search-concordance--records (point-min) (point-max) nil))
               1))))

(ert-deftest classicist-search-test-concordance-groups ()
  "Lines grouped by form, one form under one heading whatever its accent's mark,
the groups in the order of their first line."
  (with-temp-buffer
    (let* ((a (list nil "c1" "" "λέγει" "")) (b (list nil "c2" "" "ἔλεγον" ""))
           (c (list nil "c3" "" "λέγει" "")))
      (setq-local classicist-search-concordance--group 'form)
      (should (equal (mapcar (lambda (g) (cons (car g) (length (cdr g))))
                             (classicist-search-concordance--grouped (list a b c)))
                     '(("λέγει" . 2) ("ἔλεγον" . 1))))
      ;; BY AUTHOR, from the works read with the passages.
      (setq-local classicist-search-concordance--group 'author)
      (setq-local classicist-search-concordance--works (make-hash-table :test #'eq))
      (puthash a '("0059" "Plato" "Sophista") classicist-search-concordance--works)
      (puthash b '("0012" "Homerus" "Ilias") classicist-search-concordance--works)
      (puthash c '("0059" "Plato" "Respublica") classicist-search-concordance--works)
      (should (equal (mapcar #'car (classicist-search-concordance--grouped (list a b c)))
                     '("Plato" "Homerus"))))))

(ert-deftest classicist-search-test-concordance-orders-and-passages ()
  "Lines by author and by work; groups largest first; whole passages each once,
but under each form a passage holds when grouped by form."
  (with-temp-buffer
    ;; TEXT FIRST: in an empty buffer a marker at 10 would be at 1, as p1 is.
    (insert (make-string 20 ?x))
    (let* ((p1 (copy-marker 1))
           (a (list p1 "c1" "" "λέγει" "")) (b (list (copy-marker 10) "c2" "" "ἔλεγον" ""))
           (c (list p1 "c1" "" "ἔλεγον" "")))
      (setq-local classicist-search-concordance--works (make-hash-table :test #'eq))
      (puthash a '("0059" "Plato" "Sophista") classicist-search-concordance--works)
      (puthash b '("0012" "Homerus" "Ilias") classicist-search-concordance--works)
      (puthash c '("0059" "Plato" "Sophista") classicist-search-concordance--works)
      ;; BY AUTHOR, alphabetically.
      (setq-local classicist-search-concordance--order 'author)
      (should (equal (mapcar #'classicist-search-concordance--key (list a b))
                     (list (classicist-query--fold "Plato" "greek")
                           (classicist-query--fold "Homerus" "greek"))))
      ;; GROUPS LARGEST FIRST.
      (setq-local classicist-search-concordance--group 'form)
      (setq-local classicist-search-concordance--by-size t)
      (should (equal (mapcar #'car (classicist-search-concordance--grouped (list a b c)))
                     '("ἔλεγον" "λέγει")))
      ;; WHOLE PASSAGES: under each form when grouped by form...
      (should (= (length (classicist-search-concordance--passages (list a b c))) 3))
      ;; ...and each passage once otherwise, a and c being one passage.
      (setq-local classicist-search-concordance--group nil)
      (should (equal (classicist-search-concordance--passages (list a b c)) (list a b))))))

(ert-deftest classicist-search-test-results-view-line ()
  "The form's line of the results: as found until an order or grouping is
chosen; ordering with no results yet is refused plainly."
  (with-temp-buffer
    (setq-local classicist-search-tab--state (list :results nil))
    (should (equal (classicist-search-tab--view (current-buffer))
                   '(nil nil corpus nil nil)))
    (classicist-search-tab--draw-view-line)
    (let ((line (buffer-string)))
      (should (string-search "as found" line))
      (should (string-search "Order: as found ▾" line))
      (should (string-search "Group: none ▾" line)))
    (should-error (classicist-search-tab--set-view (current-buffer) #'ignore)
                  :type 'user-error)))

(ert-deftest classicist-search-test-concordance-reads-once ()
  "Each passage read once: an update with nothing new adds nothing, and a new
passage adds only its own lines."
  (let ((source (generate-new-buffer " *test results*"))
        (concordance (generate-new-buffer " *test concordance*"))
        (passage (lambda (word line)
                   (concat (propertize (format "\nPlato Phil., Sophista\nline %d\n\n" line) 'header t)
                           "ὅτι " (propertize word 'match t) " οὕτως\n\n______________________________\n"))))
    (unwind-protect
        (progn
          (with-current-buffer source
            (insert (funcall passage "λέγει" 1) (funcall passage "ἔλεγον" 2)))
          (with-current-buffer concordance
            (setq-local classicist-search-concordance--source source))
          ;; THE LINES COMPARED WHOLE, so that a failure says what was read.
          (classicist-search-concordance--read concordance)
          (should (equal (mapcar (lambda (r) (nth 3 r))
                                 (buffer-local-value 'classicist-search-concordance--records concordance))
                         '("λέγει" "ἔλεγον")))
          ;; NOTHING NEW: nothing added, where every update used to add all again.
          (classicist-search-concordance--read concordance)
          (should (equal (mapcar (lambda (r) (nth 3 r))
                                 (buffer-local-value 'classicist-search-concordance--records concordance))
                         '("λέγει" "ἔλεγον")))
          (should (equal (marker-position
                          (buffer-local-value 'classicist-search-concordance--read-to concordance))
                         (with-current-buffer source (point-max))))
          (classicist-search-concordance--read concordance)
          (should (equal (mapcar (lambda (r) (nth 3 r))
                                 (buffer-local-value 'classicist-search-concordance--records concordance))
                         '("λέγει" "ἔλεγον")))
          ;; A NEW PASSAGE: its line alone.
          (with-current-buffer source
            (goto-char (point-max))
            (insert (funcall passage "λέξον" 3)))
          (classicist-search-concordance--read concordance)
          (should (equal (mapcar (lambda (r) (nth 3 r))
                                 (buffer-local-value 'classicist-search-concordance--records concordance))
                         '("λέγει" "ἔλεγον" "λέξον"))))
      (kill-buffer source) (kill-buffer concordance))))

(ert-deftest classicist-search-test-redraw-when-idle ()
  "A redraw at once when the reader has paused; otherwise once, when they do."
  (let ((classicist-search-tab--pending (make-hash-table :test #'equal))
        (drawn 0) (scheduled nil) (idle nil))
    (cl-letf (((symbol-function 'current-idle-time) (lambda () idle))
              ((symbol-function 'run-with-idle-timer)
               (lambda (_secs _repeat fn) (push fn scheduled) 'a-timer)))
      ;; THE READER PAUSED: at once.
      (setq idle (seconds-to-time 2))
      (classicist-search-tab--when-idle 'x (lambda () (setq drawn (1+ drawn))))
      (should (= drawn 1))
      (should-not scheduled)
      ;; THE READER SCROLLING: not now, and asked twice, waiting once.
      (setq idle nil)
      (classicist-search-tab--when-idle 'x (lambda () (setq drawn (1+ drawn))))
      (classicist-search-tab--when-idle 'x (lambda () (setq drawn (1+ drawn))))
      (should (= drawn 1))
      (should (= (length scheduled) 1))
      ;; THE PAUSE COMES: drawn, and free to wait again.
      (funcall (car scheduled))
      (should (= drawn 2))
      (should-not (gethash 'x classicist-search-tab--pending)))))

(defun classicist-search-test--stopped-results ()
  "A results buffer stopped in Aristotle, after two passages of Plato."
  (let ((buffer (generate-new-buffer " *test results*"))
        (passage (lambda (head word)
                   (concat (propertize head 'header t)
                           "ὅτι " (propertize word 'match t)
                           " οὕτως\n\n______________________________\n"))))
    (with-current-buffer buffer
      (insert (funcall passage "\nPlato Phil. (c. 5-4 B.C.), Sophista (0059: 007)\nline 1\n\n" "λέγει")
              (funcall passage "\nPlato Phil., Sophista\nline 2\n\n" "ἔλεγον")
              (funcall passage "\nAristoteles Phil. (4 B.C.), Metaphysica (0086: 025)\nline 1\n\n" "λέγω")))
    buffer))

(ert-deftest classicist-search-test-resume-split ()
  "A stopped search ends at its last whole passage, counts the authors before
the one it stopped in as done, and knows that one's passages again."
  (let ((results (classicist-search-test--stopped-results)))
    (unwind-protect
        (pcase-let ((`(,end ,done ,known) (classicist-search-tab--resume-split results)))
          (should (equal done '("0059")))
          (should (= end (with-current-buffer results (point-max))))
          (should (= (hash-table-count known) 1))
          (should (string-search "Metaphysica" (car (hash-table-keys known)))))
      (kill-buffer results))))

(ert-deftest classicist-search-test-resume ()
  "Resuming searches the authors not yet done, in the results there are, of
which nothing goes but a passage cut short; a changed form is not resumed."
  (let* ((results (classicist-search-test--stopped-results))
         (text (with-current-buffer results (buffer-string)))
         (form (generate-new-buffer " *test form*"))
         (ran nil))
    (unwind-protect
        (cl-letf (((symbol-function 'classicist-search-tab--render) #'ignore)
                  ((symbol-function 'classicist-search-tab--sync) #'ignore)
                  ((symbol-function 'classicist-search-tab--watch) #'ignore)
                  ((symbol-function 'classicist-search-tab--run-diogenes)
                   (lambda (_)
                     (setq ran (list (classicist-search-tab--get :resume-authors)
                                     (car classicist-query--continue))))))
          (with-current-buffer results
            (insert (propertize "\nAristoteles Phil., Meta" 'header t)))
          (with-current-buffer form
            (classicist-search-form-mode)
            (setq-local classicist-search-tab--state
                        (list :results results :stopped t :corpus "tlg"
                              :searched-authors
                              (list :type "tlg" :authors ["0059" "0086" "0012"])))
            (should-error (classicist-search-tab-resume) :type 'user-error)
            (classicist-search-tab--put :asked (classicist-search-tab--asked))
            (classicist-search-tab-resume)
            (should-not (classicist-search-tab--get :stopped)))
          (should (equal (plist-get (car ran) :authors) ["0086" "0012"]))
          (should (eq (cadr ran) results))
          (should (equal (with-current-buffer results (buffer-string)) text)))
      (kill-buffer results) (kill-buffer form))))

(ert-deftest classicist-search-test-analyses-abbreviated ()
  "Perseus's analyses as the grammars abbreviate them, a note in parentheses
left as written, and a long one wrapped within the width, nothing lost."
  (let ((classicist-search-tab-panel-analyses 'abbreviated))
    (should (equal (classicist-search-tab--analysis-said "masc/neut nom/voc/acc sg (epic ionic)")
                   "m./n. nom./voc./acc. sg. (epic ionic)"))
    (should (equal (classicist-search-tab--analysis-said "pres ind act 3rd sg")
                   "pres. ind. act. 3rd sg."))
    (let ((lines (classicist-search-tab--wrap
                  (classicist-search-tab--analysis-said "masc/neut nom/voc/acc sg (epic ionic)")
                  "        or " "           " 25)))
      (should (> (length lines) 1))
      ;; THE NOTE ON ONE LINE.
      (should (seq-some (lambda (l) (string-search "(epic ionic)" l)) lines))
      (should (seq-every-p (lambda (l) (<= (string-width (string-trim-right l "\n")) 25)) lines))
      (should (equal (string-join (split-string (apply #'concat lines) "[ \n]+" t) " ")
                     "or m./n. nom./voc./acc. sg. (epic ionic)"))))
  (let ((classicist-search-tab-panel-analyses 'as-written))
    (should (equal (classicist-search-tab--analysis-said "fem gen pl") "fem gen pl"))))

(ert-deftest classicist-search-test-global-keys-taken ()
  "A global key under a prefix that is a command is left out, the rest bound,
and no error stops the loading."
  (skip-unless (ignore-errors (require 'classicist-lookup) t))
  (let ((old (current-global-map))
        (map (make-sparse-keymap)))
    (unwind-protect
        (progn
          (use-global-map map)
          ;; `C-c l' A COMMAND, as Spacemacs's Org layer has it.
          (keymap-set map "C-c l" #'ignore)
          (let ((classicist-global-keys '(("C-c l l" . ignore) ("C-c y x" . ignore)))
                (classicist-global-mouse-keys nil)
                (classicist-leader-keys nil))
            (classicist-install-global-keys))
          (should (eq (keymap-lookup map "C-c y x") #'ignore))
          (should (eq (keymap-lookup map "C-c l") #'ignore)))
      (use-global-map old))))

(ert-deftest classicist-search-test-tab-buffers-plain ()
  "A buffer of the tab marks no spaces at line ends, and draws its fields itself
unless asked not to."
  (with-temp-buffer
    (setq-local show-trailing-whitespace t)
    (let ((classicist-search-tab-own-fields t))
      (classicist-search-tab-nav-mode 1))
    (should-not show-trailing-whitespace)
    (should (assq 'widget-field face-remapping-alist)))
  (with-temp-buffer
    (let ((classicist-search-tab-own-fields nil))
      (classicist-search-tab-nav-mode 1))
    (should-not (assq 'widget-field face-remapping-alist)))
  ;; THE BUTTONS FROM THE THEME'S COLOURS, where it has them; batch Emacs has
  ;; none, so a stand-in gives the link and success colours.
  (with-temp-buffer
    (cl-letf (((symbol-function 'classicist-search-tab--colour)
               (lambda (face attribute _fallback)
                 (pcase (list face attribute)
                   ('(default :background) "#1e1e2e") ('(default :foreground) "#cdd6f4")
                   ('(link :foreground) "#89b4fa") ('(success :foreground) "#a6e3a1")))))
      (let ((classicist-search-tab-own-buttons t))
        (classicist-search-tab-nav-mode 1)))
    (should (assq 'classicist-search-tab-button face-remapping-alist))
    (should (assq 'classicist-search-tab-active face-remapping-alist))
    (should (assq 'classicist-search-tab-primary face-remapping-alist)))
  (with-temp-buffer
    (let ((classicist-search-tab-own-buttons nil))
      (classicist-search-tab-nav-mode 1))
    (should-not (assq 'classicist-search-tab-button face-remapping-alist))))

(ert-deftest classicist-search-test-clickable-choices ()
  "A prompt is the suite's by its command's name or by its buffer's mode."
  (require 'classicist-choices)
  (should (classicist-choices--ours-p 'diogenes-browse-tlg nil))
  (should (classicist-choices--ours-p 'classicist-search-tab-results-order nil))
  (should-not (classicist-choices--ours-p 'find-file nil))
  (should-not (classicist-choices--ours-p nil nil))
  ;; A BUTTON OF THE TAB, which runs as a click on a widget.
  (with-temp-buffer
    (classicist-search-form-mode)
    (should (classicist-choices--ours-p 'widget-button-click (current-buffer))))
  (with-temp-buffer
    (fundamental-mode)
    (should-not (classicist-choices--ours-p 'widget-button-click (current-buffer)))))

(ert-deftest classicist-search-test-panel-text-boxes ()
  "The forms panel's checkboxes are text: a click or SPC on the line calls the
action with the new state."
  (with-temp-buffer
    (classicist-search-panel-mode)
    (let ((got 'none))
      (insert " ")
      (classicist-search-tab--panel-box t (lambda (on) (setq got on)) "help")
      (insert " λέγει   12\n")
      (goto-char (point-min))
      (should (equal (buffer-substring-no-properties (point-min) (line-end-position))
                     " ☑ λέγει   12"))
      ;; SPC ANYWHERE ON THE LINE, the checkbox being on it.
      (end-of-line)
      (classicist-search-tab-panel-toggle-line)
      (should (eq got nil))
      ;; AND A BOX THAT IS OFF TURNS ON.
      (erase-buffer)
      (classicist-search-tab--panel-box nil (lambda (on) (setq got on)) "help")
      (goto-char (point-min))
      (push-button)
      (should (eq got t)))))

(ert-deftest classicist-search-test-concordance-date-genre-analysis ()
  "The date from an author's first header, the epithet from the name, and a hit
with two analyses under both."
  (with-temp-buffer
    (insert "\nHomerus Epic. (c. 8 B.C.), Ilias (0012: 001)\nBook 1\n")
    (should (equal (classicist-search-tab--entry-date (point-min)) "c. 8 B.C."))
    (erase-buffer)
    (insert "\nHomerus Epic., Ilias\nBook 1\n")
    (should-not (classicist-search-tab--entry-date (point-min))))
  (should (equal (classicist-search-concordance--epithet "Homerus Epic.") "Epic."))
  (should (equal (classicist-search-concordance--epithet "Plutarchus Biogr. et Phil.")
                 "Biogr. et Phil."))
  (should (equal (classicist-search-concordance--epithet "Novum Testamentum New Testament")
                 "(no epithet)"))
  (with-temp-buffer
    (let* ((a (list nil "c1" "" "λέγει" "")) (b (list nil "c2" "" "ἔλεγον" ""))
           (map (make-hash-table :test #'equal)))
      (setq-local classicist-search-concordance--works (make-hash-table :test #'eq))
      (setq-local classicist-search-concordance--dates (make-hash-table :test #'equal))
      (puthash a '("k" "Homerus Epic." "Ilias") classicist-search-concordance--works)
      (puthash b '("k" "Plato Phil." "Sophista") classicist-search-concordance--works)
      (puthash "Homerus Epic." "c. 8 B.C." classicist-search-concordance--dates)
      (setq-local classicist-search-concordance--group 'date)
      (should (equal (mapcar #'car (classicist-search-concordance--grouped (list a b)))
                     '("c. 8 B.C." "(undated)")))
      (setq-local classicist-search-concordance--group 'genre)
      (should (equal (mapcar #'car (classicist-search-concordance--grouped (list a b)))
                     '("Epic." "Phil.")))
      ;; BY ANALYSIS: λέγει under both its analyses.
      (puthash (classicist-query--fold (classicist-query--as-typed "λέγει" "greek") "greek")
               '("le/gei" "pres ind act 3rd sg" "pres ind mp 2nd sg") map)
      (setq-local classicist-search-concordance--group 'analysis)
      (cl-letf (((symbol-function 'classicist-search-concordance--analysis-context)
                 (lambda () (list map "greek" '(tense mood voice)))))
        (should (equal (mapcar (lambda (g) (cons (car g) (length (cdr g))))
                               (classicist-search-concordance--grouped (list a b)))
                       '(("pres ind act" . 1) ("pres ind mp" . 1) ("(no analysis)" . 1))))))))

;;;; History and the kept tabs

(ert-deftest classicist-search-test-history ()
  "A search first; an earlier one of the same query dropped; no more than kept."
  (let* ((old (list :corpus "tlg" :rows '((:value "λόγος")) :when "2026-12-29 10:00"))
         (other (list :corpus "tlg" :rows '((:value "ἔργον")) :when "2026-12-29 11:00"))
         (again (list :corpus "tlg" :rows '((:value "λόγος")) :when "2026-12-30 09:00"))
         (history (classicist-search-tab--history-with again (list other old) 50)))
    (should (equal (mapcar (lambda (e) (plist-get e :when)) history)
                   '("2026-12-30 09:00" "2026-12-29 11:00")))
    (should (= (length (classicist-search-tab--history-with
                        (list :corpus "phi" :rows nil) history 2))
               2))))

(ert-deftest classicist-search-test-tabs-kept ()
  "The tabs kept in their file come back as they were written."
  (let* ((file (make-temp-file "search-tabs" nil ".eld"))
         (tabs (list (list :name "εἰμί + τούτων"
                           :spec (list :corpus "tlg" :order 'date
                                       :authors (list :type "tlg" :authors ["0059" "0086"])
                                       :rows '((:kind lemma :value "εἰμί")))
                           :history (list (list :corpus "tlg" :said "εἰμί"
                                                :when "2026-12-30 09:00"))))))
    (unwind-protect
        (progn
          (classicist-search-tab--write-kept tabs file)
          (should (equal (classicist-search-tab--read-kept file) tabs)))
      (delete-file file))))

;;;; Analyses and homographs

(ert-deftest classicist-search-test-parse-label ()
  "A parse's values for the features asked, and `other' where it has none."
  (should (equal (classicist-search-tab--parse-label "aor part act masc nom sg"
                                                     '(tense mood))
                 "aor part"))
  (should (equal (classicist-search-tab--parse-label "pres ind act 3rd sg" '(case))
                 "other"))
  ;; WHOLE WORDS: `part' is not in `particle'.
  (should (equal (classicist-search-tab--parse-label "particle" '(mood)) "other")))

(ert-deftest classicist-search-test-groups ()
  "A form with two analyses counts under both; the largest group first."
  (let ((map (make-hash-table :test #'equal)))
    (puthash "λεγει" '("le/gei" "pres ind act 3rd sg" "pres ind mp 2nd sg") map)
    (puthash "ελεξε" '("e)/lece" "aor ind act 3rd sg") map)
    (let ((forms '(("λεγει" "λέγει" 5) ("ελεξε" "ἔλεξε" 3))))
      (should (equal (mapcar (lambda (g) (list (car g) (cadr g)))
                             (classicist-search-tab--groups forms map '(voice)))
                     '(("act" 8) ("mp" 5))))
      (should (equal (mapcar (lambda (g) (list (car g) (cadr g)))
                             (classicist-search-tab--groups forms map '(tense)))
                     '(("pres" 5) ("aor" 3)))))))

(ert-deftest classicist-search-test-panel-forms ()
  "Every form searched, the counted first and the most frequent first, the
rest at 0 by their Greek; a counted form not listed twice."
  (let ((forms (classicist-search-tab--panel-forms
                '(("λεγει" "λέγει" 3) ("λεγω" "λέγω" 12))
                '(("λεγω" . "λέγω") ("ελεξε" . "ἔλεξε") ("λεγει" . "λέγει")
                  ("αλεγω" . "ἀλέγω")))))
    (should (equal (mapcar (lambda (f) (list (nth 1 f) (nth 2 f))) forms)
                   '(("λέγω" 12) ("λέγει" 3) ("ἀλέγω" 0) ("ἔλεξε" 0)))))
  ;; NOTHING COUNTED YET: every form, at 0.
  (should (equal (mapcar (lambda (f) (nth 2 f))
                         (classicist-search-tab--panel-forms
                          nil '(("λεγω" . "λέγω") ("λεγει" . "λέγει"))))
                 '(0 0))))

(ert-deftest classicist-search-test-rename-own-name ()
  "A place is not renamed to the name it has; another place's name is made unique."
  (let ((renamed nil) (places '("λέγω · TLG" "Emacs")) (current "λέγω · TLG"))
    (cl-letf (((symbol-function 'classicist-search-tab--place-current) (lambda () current))
              ((symbol-function 'classicist-search-tab--place-names) (lambda () places))
              ((symbol-function 'classicist-search-tab--place-rename)
               (lambda (name) (push name renamed))))
      (with-temp-buffer
        (setq-local classicist-search-tab--state (list :tab "λέγω · TLG"))
        ;; THE SAME WORDS AGAIN: no rename at all.
        (classicist-search-tab--rename-tab "λέγω · TLG")
        (should-not renamed)
        ;; REOPENED: the place has the name, the tab has not recorded it.
        (setq-local classicist-search-tab--state (list :tab nil))
        (classicist-search-tab--rename-tab "λέγω · TLG")
        (should-not renamed)
        (should (equal (plist-get classicist-search-tab--state :tab) "λέγω · TLG"))
        ;; A NEW TAB, ANOTHER PLACE'S NAME: made unique.
        (setq current "Emacs")
        (setq-local classicist-search-tab--state (list :tab nil))
        (classicist-search-tab--rename-tab "λέγω · TLG")
        (should (equal renamed '("λέγω · TLG 2")))))))

(ert-deftest classicist-search-test-rows-after-redraw ()
  "The rows searched are the form's own after a redraw makes new ones, found by place."
  (with-temp-buffer
    (let* ((a (list :kind 'lemma :value "λέγω"))
           (b (list :kind 'word :value ""))
           (c (list :kind 'word :value "τούτων")))
      (setq-local classicist-search-tab--state (list :rows (list a b c)))
      (let* ((rows (classicist-search-tab--filled (list a b c)))
             (places (mapcar (lambda (row) (seq-position (list a b c) row #'eq)) rows)))
        (should (equal places '(0 2)))
        ;; THE REDRAW: the fields read into new rows.
        (setq-local classicist-search-tab--state
                    (list :rows (mapcar #'copy-sequence (list a b c))))
        (let ((again (classicist-search-tab--at-places places))
              (all (plist-get classicist-search-tab--state :rows)))
          (should (eq (nth 0 again) (nth 0 all)))
          (should (eq (nth 1 again) (nth 2 all)))
          (should (equal (mapcar (lambda (row) (seq-position all row #'eq)) again)
                         '(0 2))))))))

(ert-deftest classicist-search-test-others-said ()
  "Another lemma with what the form would be under it, each lemma and analysis once,
laid out by meaning within the panel's width."
  (let ((others (classicist-search-tab--others-said
                 '(("ἔλεγος" . "masc acc sg") ("ἔλεγος" . "fem acc sg")
                   ("ἔλεγος" . "masc acc sg") ("ἐλεγεῖον" . nil)))))
    (should (equal others '(("ἔλεγος" "masc acc sg" "fem acc sg") ("ἐλεγεῖον"))))
    (let ((note (classicist-search-tab--could-also-be others 25)))
      (should (equal note (concat "      could also be\n"
                                  "        ἔλεγος,\n"
                                  "        m. acc. sg.\n"
                                  "        or f. acc. sg.\n"
                                  "        ἐλεγεῖον\n")))
      (should (seq-every-p (lambda (line) (<= (string-width line) 25))
                           (split-string note "\n" t)))))
  (should-not (classicist-search-tab--others-said nil)))

(ert-deftest classicist-search-test-occurrences ()
  "Occurrences for one element, the unticked forms left out; none for several."
  (let ((state (list :positive '(0)
                     :rows (list (list :kind 'lemma :value "λέγω" :exclude '("λεγει")))
                     :counts '((0 ("λεγω" "λέγω" 5) ("λεγει" "λέγει" 2) ("ελεγον" "ἔλεγον" 3))))))
    (should (= (classicist-search-tab--occurrences state) 8))
    ;; NOTHING COUNTED YET.
    (should (= (classicist-search-tab--occurrences (plist-put (copy-sequence state) :counts nil)) 0))
    ;; SEVERAL ELEMENTS: a result is a passage.
    (should-not (classicist-search-tab--occurrences
                 (plist-put (copy-sequence state) :positive '(0 1))))))

(ert-deftest classicist-search-test-unfound-folded ()
  "The forms not found folded while a search runs and something is counted, as set."
  (let ((searching (list :searching t :counts '((0 ("λεγω" "λέγω" 3))))))
    (let ((classicist-search-tab-panel-unfound 'while-searching))
      (should (classicist-search-tab--unfound-folded-p searching))
      ;; AT THE START, nothing counted: every form shown, at 0.
      (should-not (classicist-search-tab--unfound-folded-p (list :searching t)))
      ;; AT THE END: every form shown, those at 0 the ones the corpus lacks.
      (should-not (classicist-search-tab--unfound-folded-p
                   (list :counts '((0 ("λεγω" "λέγω" 3))))))
      ;; OPENED BY ITS LINE.
      (should-not (classicist-search-tab--unfound-folded-p
                   (append (list :show-unfound t) searching))))
    (let ((classicist-search-tab-panel-unfound 'show))
      (should-not (classicist-search-tab--unfound-folded-p searching)))
    (let ((classicist-search-tab-panel-unfound 'fold))
      (should (classicist-search-tab--unfound-folded-p (list :counts nil))))
    (let ((classicist-search-tab-panel-unfound 'while-searching))
      (should (equal (classicist-search-tab--panel-shown
                      '(("λεγω" "λέγω" 3) ("ελεγον" "ἔλεγον" 0)) searching)
                     '(("λεγω" "λέγω" 3)))))))

(ert-deftest classicist-search-test-panel-redrawn-when-needed ()
  "The panel redrawn when its counts change and it is on screen, not more
often than the size of the results allows, and always at the end."
  (let ((drawn 0)
        (form (generate-new-buffer " *test form*"))
        (panel (generate-new-buffer " *test panel*")))
    (unwind-protect
        (cl-letf (((symbol-function 'classicist-search-tab--refresh-panel)
                   (lambda (_form) (setq drawn (1+ drawn))))
                  ((symbol-function 'get-buffer-window) (lambda (&rest _) t))
                  ;; THE READER IDLE: a redraw while they are busy waits for a
                  ;; pause, which batch Emacs never has.
                  ((symbol-function 'current-idle-time) (lambda () (seconds-to-time 2))))
          (with-current-buffer form
            (setq-local classicist-search-tab--state
                        (list :panel panel :passages 5000 :hidden 0
                              :counts '((0 ("λεγω" "λέγω" 5000))))))
          ;; THE FIRST TIME: drawn.
          (classicist-search-tab--maybe-refresh-panel form nil)
          (should (= drawn 1))
          ;; THE SAME COUNTS AGAIN AT ONCE: not drawn.
          (classicist-search-tab--maybe-refresh-panel form nil)
          (should (= drawn 1))
          ;; NEW COUNTS, BUT TOO SOON for five thousand passages: not drawn.
          (with-current-buffer form
            (classicist-search-tab--put :passages 5100)
            (classicist-search-tab--put :counts '((0 ("λεγω" "λέγω" 5100)))))
          (classicist-search-tab--maybe-refresh-panel form nil)
          (should (= drawn 1))
          ;; LATER: drawn.
          (with-current-buffer form
            (classicist-search-tab--put :panel-drawn (- (float-time) 10)))
          (classicist-search-tab--maybe-refresh-panel form nil)
          (should (= drawn 2))
          ;; THE END: drawn whatever the time.
          (classicist-search-tab--maybe-refresh-panel form t)
          (should (= drawn 3)))
      (kill-buffer form) (kill-buffer panel))))

(ert-deftest classicist-search-test-stop ()
  "Stop ends the search's process and keeps its results; with none running, says so."
  (skip-unless (executable-find "sleep"))
  (let* ((results (generate-new-buffer " *test results*"))
         (form (generate-new-buffer " *test form*"))
         (process (make-process :name "test-search" :buffer results
                                :command '("sleep" "30") :noquery t)))
    (unwind-protect
        (progn
          (with-current-buffer form
            (classicist-search-form-mode)
            (setq-local classicist-search-tab--state
                        (list :results results :searching t)))
          (with-current-buffer form (classicist-search-tab-stop))
          (should-not (process-live-p process))
          (should (buffer-live-p results))
          (should (plist-get (buffer-local-value 'classicist-search-tab--state form)
                             :stopped))
          ;; NOTHING RUNNING: a message, and no error.
          (with-current-buffer form (classicist-search-tab-stop)))
      (when (process-live-p process) (delete-process process))
      (kill-buffer form) (kill-buffer results))))

(ert-deftest classicist-search-test-analyses-bounded ()
  "A beginning's stretch of the analyses file read once; never the whole file
for a beginning the index lacks, nor a stretch beyond the limit."
  (let* ((dir (make-temp-file "analyses" t))
         (file (expand-file-name "greek-analyses.txt" dir))
         (lines "le/gw\t{le/gw ...}\nle/gei\t{le/gw ...}\n")
         (reads 0)
         (classicist-search-tab--analysis-blocks (make-hash-table :test #'equal))
         ;; KEYED AS THE FILE WRITES ITS FORMS, accents and breathings kept.
         (index (list :index-start '(("le/" . 0) ("big" . 0))
                      :index-end (list (cons "le/" (length lines))
                                       (cons "big" (* 8 1024 1024)))
                      :index-max (length lines))))
    (with-temp-file file (insert lines))
    (unwind-protect
        (cl-letf* (((symbol-function 'classicist--get-analyses-index) (lambda (_lang) index))
                   ((symbol-function 'diogenes--perseus-path) (lambda () dir))
                   (real (symbol-function 'insert-file-contents-literally))
                   ((symbol-function 'insert-file-contents-literally)
                    (lambda (&rest args) (setq reads (1+ reads)) (apply real args))))
          ;; IN THE INDEX: read once, and found.
          (should (string-prefix-p "le/gw\t" (classicist-search-tab--analysis-line "le/gw" "greek")))
          (should (= reads 1))
          ;; THE SAME BEGINNING AGAIN: kept, not read.
          (should (classicist-search-tab--analysis-line "le/gei" "greek"))
          (should (= reads 1))
          ;; NOT IN THE INDEX: not read, and nothing found.
          (should-not (classicist-search-tab--analysis-line "xu/w" "greek"))
          ;; A GRAVE IS LOOKED UP AS AN ACUTE.
          (should (equal (classicist-search-tab--index-form "LE\\GEI") "le/gei"))
          (should (equal (classicist-search-tab--index-form "i(/hmi") "i(/hmi"))
          (should (= reads 1))
          ;; A STRETCH BEYOND THE LIMIT: not read.
          (should-not (classicist-search-tab--analysis-line "bigw" "greek"))
          (should (= reads 1)))
      (delete-directory dir t))))

(ert-deftest classicist-search-test-morphology-stretches ()
  "Every spelling with the word's letters found by the morphology, reading only
the stretches where one can stand, never the whole file.
SKIPPED WHERE THE MORPHOLOGY OR THE BASE'S HELPER CANNOT LOAD in batch."
  (skip-unless (and (ignore-errors (require 'classicist-morphology) t)
                    (fboundp 'classicist--analyses-keys-matching)
                    (fboundp 'diogenes--ascii-alpha-only)))
  (let* ((dir (make-temp-file "analyses" t))
         (file (expand-file-name "greek-analyses.txt" dir))
         (one "le/gw\t{x}\nle/gei\t{x}\n")
         (two "legw/\t{x}\n")
         (three "lo/gos\t{x}\n")
         (reads 0)
         ;; KEYED AS DIOGENES KEYS THEM, each start two bytes on, which the
         ;; lookups take back.
         (index (list :index-start (list (cons "le/" 2)
                                         (cons "leg" (+ 2 (length one)))
                                         (cons "lo/" (+ 2 (length one) (length two))))
                      :index-end (list (cons "le/" (length one))
                                       (cons "leg" (+ (length one) (length two)))
                                       (cons "lo/" (+ (length one) (length two) (length three))))
                      :index-max (+ (length one) (length two) (length three)))))
    (with-temp-file file (insert one two three))
    (unwind-protect
        (cl-letf* (((symbol-function 'classicist--get-analyses-index) (lambda (_lang) index))
                   ((symbol-function 'diogenes--perseus-path) (lambda () dir))
                   (real (symbol-function 'insert-file-contents-literally))
                   ((symbol-function 'insert-file-contents-literally)
                    (lambda (&rest args) (setq reads (1+ reads)) (apply real args))))
          ;; BOTH SPELLINGS, from the two stretches their letters can begin.
          (should (equal (classicist--analyses-keys-matching "legw" "greek")
                         '("le/gw" "legw/")))
          (should (= reads 2))
          (setq reads 0)
          (should (equal (classicist--analyses-keys-matching "logos" "greek") '("lo/gos")))
          (should (= reads 1))
          ;; LETTERS NO KEY BEGINS: nothing found, and nothing read.
          (setq reads 0)
          (should-not (classicist--analyses-keys-matching "xyzw" "greek"))
          (should (= reads 0)))
      (delete-directory dir t))))

(ert-deftest classicist-search-test-keys-block ()
  "The form's block of keys says the tab's own keys, read from its keymaps."
  (let ((block (classicist-search-tab--keys-lines)))
    (should (string-match-p "^ Search +C-c C-c search · C-c C-g stop" block))
    ;; LITERALLY: `?' in a regular expression makes the space before it
    ;; optional, and the search then looked for "C-c these keys".
    (should (string-search "C-c TAB next pane" block))
    (should (string-search "C-c C-q quit" block))
    (should (string-search "C-c ? these keys" block))
    ;; A GROUP WHOSE KEYS ARE ALL UNBOUND says nothing.
    (let ((classicist-search-tab--key-groups '(("None" (ignore-this-command . "nothing")))))
      (should (equal (classicist-search-tab--keys-lines) "")))))

(ert-deftest classicist-search-test-quit ()
  "Quitting stops the search and closes the tab's buffers and its place."
  (skip-unless (executable-find "sleep"))
  (let* ((form (generate-new-buffer " *test form*"))
         (results (generate-new-buffer " *test results*"))
         (panel (generate-new-buffer " *test panel*"))
         (process (make-process :name "test-search" :buffer results
                                :command '("sleep" "30") :noquery t))
         (closed 0) (kept 0))
    (unwind-protect
        (cl-letf (((symbol-function 'classicist-search-tab--place-close)
                   (lambda () (setq closed (1+ closed))))
                  ((symbol-function 'classicist-search-tab--keep-all)
                   (lambda () (setq kept (1+ kept))))
                  ((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
          (with-current-buffer form
            (classicist-search-form-mode)
            (setq-local classicist-search-tab--state
                        (list :results results :panel panel :searched t))
            (classicist-search-tab-quit))
          (should-not (process-live-p process))
          (should-not (buffer-live-p results))
          (should-not (buffer-live-p panel))
          (should-not (buffer-live-p form))
          (should (= closed 1))
          (should (= kept 1)))
      (when (process-live-p process) (delete-process process))
      (dolist (b (list form results panel)) (when (buffer-live-p b) (kill-buffer b))))))

(ert-deftest classicist-search-test-warm-index-script ()
  "The Perl that warms the index reads the five files, in either case, and writes nothing.
SKIPPED WHERE THE BASE'S PERL INTERFACE CANNOT LOAD in batch."
  (skip-unless (ignore-errors (require 'diogenes-perl-interface) t))
  (let ((script (classicist-search-tab--warm-index-script)))
    (dolist (name '("tlgwlist.inx" "tlgwlinx.inx" "tlgwcnts.inx" "tlgwcinx.inx" "tlgawlst.inx"))
      (should (string-search name script)))
    (should (string-search "uc $name" script))
    (should-not (string-match-p "open my \\$fh, '>" script))))

(ert-deftest classicist-search-test-other-lemmata ()
  "A form's other lemmata: its analyses' lemmata that are not the row's own."
  (let ((reads 0)
        (classicist-search-tab--others (make-hash-table :test #'equal)))
    (cl-letf (((symbol-function 'classicist-search-tab--analysis-line)
               (lambda (_beta _lang) (setq reads (1+ reads)) "w)=\t..."))
              ((symbol-function 'classicist--parse-analyses-record)
               (lambda (_line _lang)
                 '(:analyses ((:lemma "w)=,ei)mi/" :display "εἰμί")
                              (:lemma "w)=,w)=" :display "ὦ" :info "exclam")))))
              ((symbol-function 'classicist--lemma-of-field)
               (lambda (field) (cadr (split-string field ",")))))
      ;; THE OTHER LEMMA WITH WHAT THE FORM WOULD BE UNDER IT.
      (should (equal (classicist-search-tab--other-lemmata "w)=" '("ei)mi/") "greek")
                     '(("ὦ" "exclam"))))
      ;; ASKED AGAIN, NOT READ AGAIN.
      (classicist-search-tab--other-lemmata "w)=" '("ei)mi/") "greek")
      (should (= reads 1))
      ;; AND A FORM OF THE LEMMA ALONE HAS NONE, which is kept too.
      (should (null (classicist-search-tab--other-lemmata "w)=" '("ei)mi/" "w)=")
                                                          "greek"))))))

;;;; Citations and export

(ert-deftest classicist-search-test-cite ()
  "A passage cited as the dictionaries abbreviate it, and by degrees without.
BY THE OVERRIDES THE CITATION FILE CONSULTS FIRST, so that the real lookup is
the one tested and the table's own forms (the LSJ writes `Sph.') do not
decide the answer; the work number 999 is in no table.  SKIPPED WHERE THE
CITATION FILE CANNOT LOAD."
  (skip-unless (ignore-errors (require 'classicist-citation) t))
  (let ((classicist-abbreviation-overrides
         '((("tlg" "0059") . "Pl.")
           (("tlg" "0059" "007") . "Soph."))))
    (should (equal (classicist-search-tab--cite "tlg" "Plato Phil." "Sophista"
                                                '("0059" . "007") "237c1")
                   "Pl. Soph. 237c1"))
    (should (equal (classicist-search-tab--cite "tlg" "Plato Phil." "Opus"
                                                '("0059" . "999") "1a")
                   "Pl., Opus 1a"))
    (should (equal (classicist-search-tab--cite "tlg" "Plato Phil." "Sophista"
                                                nil "237c1")
                   "Plato, Sophista 237c1"))))

(ert-deftest classicist-search-test-numbers-remembered ()
  "A short header gets the numbers an earlier full header gave its work."
  (with-temp-buffer
    (insert (propertize "\nPlato Phil. (c. 5-4 B.C.), Sophista (0059: 007)\nStephanus page 237, section c, line 1\n\n" 'header t)
            "ἕτερον\n\n______________________________\n")
    (let ((second (point)))
      (insert (propertize "\nPlato Phil., Sophista\nStephanus page 238, section a, line 2\n\n" 'header t)
              "ἄλλο\n\n______________________________\n")
      (should (equal (classicist-search-tab--numbers-at second "Plato Phil.\0Sophista")
                     '("0059" . "007"))))))

(ert-deftest classicist-search-test-export-formats ()
  "Org, LaTeX and CSV: the citation, the text, the matched words marked."
  (let ((passages (list (cons "Pl. Soph. 237c1"
                              (concat "ἕτερον " (propertize "ὂν τούτων" 'match t)
                                      " 50% \"ἐστι\"")))))
    (let ((org (classicist-search-tab--export-format "org" passages "εἰμί")))
      (should (string-match-p "^- \\*Pl\\. Soph\\. 237c1\\* :: ἕτερον /ὂν τούτων/ 50%" org)))
    (let ((latex (classicist-search-tab--export-format "latex" passages "εἰμί")))
      (should (string-match-p (regexp-quote "\\item[Pl. Soph. 237c1] ἕτερον \\emph{ὂν τούτων} 50\\% \"ἐστι\"")
                              latex))
      (should (string-match-p (regexp-quote "\\begin{description}") latex)))
    (let ((csv (classicist-search-tab--export-format "csv" passages "εἰμί")))
      (should (string-match-p (regexp-quote "\"Pl. Soph. 237c1\",\"ἕτερον ὂν τούτων 50% \"\"ἐστι\"\"\",\"ὂν τούτων\"")
                              csv)))))

(defun classicist-search-test--display-in-tab (bindings)
  "Display a tab's new results under BINDINGS, a function that binds and calls.
Returns whether they landed in the tab's results window, and how many
frames there were before and after."
  (let ((form (generate-new-buffer " *test form*"))
        (results (get-buffer-create "*Diorisis*"))
        (placeholder (generate-new-buffer " *test placeholder*"))
        (frames (length (frame-list))))
    (unwind-protect
        (save-window-excursion
          (delete-other-windows)
          (with-current-buffer form
            (setq-local classicist-search-tab--state (list :results nil)))
          (switch-to-buffer form)
          (let ((below (split-window nil nil 'below))
                (classicist-search-tab-results-position 'below))
            ;; A PLACEHOLDER IN IT AND SOFTLY DEDICATED, as the tab has it: a
            ;; window split off the form shows the form too.
            (set-window-buffer below placeholder)
            (set-window-dedicated-p below 'classicist-search-tab)
            (let ((classicist-search-tab--displaying-for form)
                  (pop-up-frames t))
              (funcall bindings (lambda () (display-buffer results))))
            (list (eq (window-buffer below) results)
                  frames (length (frame-list)))))
      (kill-buffer form) (kill-buffer results) (kill-buffer placeholder))))

(ert-deftest classicist-search-test-results-stay-in-tab ()
  "A tab's new results go to its results window and get no frame of their own,
with `pop-up-frames' on: by the rule in `display-buffer-alist', and by the
action bound around a run.  Any other buffer is not the rule's."
  ;; THE RULE ALONE, so that no other package's rule decides.
  (pcase-let ((`(,landed ,before ,after)
               (classicist-search-test--display-in-tab
                (lambda (show)
                  (let ((display-buffer-alist
                         (list (list #'classicist-search-tab--results-wanted-p
                                     #'classicist-search-tab--display-results-here))))
                    (funcall show))))))
    (should landed)
    (should (= before after)))
  ;; THE ACTION AROUND A RUN, which comes before any rule.
  (pcase-let ((`(,landed ,before ,after)
               (classicist-search-test--display-in-tab
                (lambda (show)
                  (let ((display-buffer-overriding-action
                         (list #'classicist-search-tab--display-results-here)))
                    (funcall show))))))
    (should landed)
    (should (= before after)))
  ;; THE BASE'S RESULTS BY NAME, as they are at the display, before their mode.
  (let ((fresh (get-buffer-create "*diogenes-search*"))
        (second (get-buffer-create "*diogenes-search*<2>"))
        (other-name (get-buffer-create "*diogenes-search-notes*")))
    (unwind-protect
        (progn
          (should (classicist-search-tab--results-p fresh))
          (should (classicist-search-tab--results-p second))
          (should-not (classicist-search-tab--results-p other-name)))
      (kill-buffer fresh) (kill-buffer second) (kill-buffer other-name)))
  ;; NOT ANOTHER BUFFER'S: the rule does not claim it, and the action passes it on.
  (let ((other (generate-new-buffer " *test other*"))
        (classicist-search-tab--displaying-for (current-buffer)))
    (unwind-protect
        (progn
          (should-not (classicist-search-tab--results-wanted-p other))
          (should-not (classicist-search-tab--display-results-here other nil)))
      (kill-buffer other))))

;;;; Diorisis, as a TLG query is placed

(defun classicist-search-test--placeholders (strings)
  "How many `?' the SQL in STRINGS binds."
  (cl-count ?? (apply #'concat strings)))

(ert-deftest classicist-search-test-diorisis-elements ()
  "From the first; NOT as absence; before reversed; never placed from an absent one.
SKIPPED WHERE DIORISIS CANNOT LOAD in batch."
  (skip-unless (ignore-errors (require 'diorisis) t))
  (let* ((built (diorisis--elements
                 (list (list :kind 'lemma :value "lo/gos" :match 'exact)
                       (list :kind 'lemma :value "pai=s" :match 'exact
                             :relation 'either :anchor 'first :absent t
                             :scope '(within 5))
                       (list :kind 'lemma :value "le/gw" :match 'exact
                             :relation 'follows :anchor 'first
                             :scope '(within 3)))))
         (joins (nth 0 built))
         (conditions (nth 1 built))
         (values (nth 2 built)))
    ;; THE THIRD JOINED, FROM THE FIRST, the absent second being no anchor.
    (should (string-match-p (regexp-quote "JOIN occurrences e3 ON e3.author_id=o.author_id")
                            joins))
    (should (string-match-p (regexp-quote "(e3.word_index - o.word_index) BETWEEN 1 AND 3")
                            joins))
    (should-not (string-match-p "e2\\|n2\\." joins))
    ;; THE SECOND ABSENT: no such word within five of the first.
    (let ((absent (seq-find (lambda (c) (string-prefix-p "NOT EXISTS" c)) conditions)))
      (should absent)
      (should (string-match-p (regexp-quote "FROM occurrences n2") absent))
      (should (string-match-p (regexp-quote "ABS(n2.word_index - o.word_index) BETWEEN 1 AND 5")
                              absent)))
    (should (= (classicist-search-test--placeholders conditions) (length values)))
    ;; BEFORE: the anchor's place less this one's.
    (let ((before (car (diorisis--elements
                        (list (list :kind 'lemma :value "lo/gos" :match 'exact)
                              (list :kind 'lemma :value "le/gw" :match 'exact
                                    :relation 'precedes :anchor 'first
                                    :scope '(within 3)))))))
      (should (string-match-p (regexp-quote "(o.word_index - e2.word_index) BETWEEN 1 AND 3")
                              before)))))

(ert-deftest classicist-search-test-diorisis-authors ()
  "Several authors, each whole or with its works, bound in order.
SKIPPED WHERE DIORISIS CANNOT LOAD in batch."
  (skip-unless (ignore-errors (require 'diorisis) t))
  (let ((where (diorisis--where (list :authors '(("0012" . all) ("0059" "018"))))))
    (should (string-match-p
             (regexp-quote "(o.author_id = ? OR (o.author_id = ? AND o.work_id IN (?)))")
             (car where)))
    (should (equal (cdr where) '("0012" "0059" "018")))
    (should (= (classicist-search-test--placeholders (list (car where)))
               (length (cdr where))))))

;;;; What goes to Perl

(ert-deftest classicist-search-test-perl-string ()
  "A string goes to Perl in single quotes, its quote and backslash escaped."
  (should (equal (classicist-query--perl-string "a'b\\c$d@e")
                 "'a\\'b\\\\c$d@e'")))

(ert-deftest classicist-search-test-index-route ()
  "The TLG's index takes a lemma and a whole word; a fragment it cannot take."
  (with-temp-buffer
    (setq-local classicist-query--corpus "tlg")
    (setq-local classicist-query--elements
                (list classicist-search-test--eimi
                      classicist-search-test--toutwn))
    (should (classicist-query--index-route-p))
    (setq-local classicist-query--elements
                (list classicist-search-test--eimi
                      '(:kind word :value "τουτ" :lang "greek")))
    (should-not (classicist-query--index-route-p))
    (setq-local classicist-query--corpus "phi")
    (setq-local classicist-query--elements
                (list classicist-search-test--eimi
                      classicist-search-test--toutwn))
    (should-not (classicist-query--index-route-p))))

;;;; Several processes

(ert-deftest classicist-search-test-numbers-read-once ()
  "A work whose numbers are nowhere given has the headers read once, not at
each of its passages, and a full header is still found."
  (with-temp-buffer
    (let ((starts nil) (read 0))
      (dolist (head '("Plato Phil. (c. 5 B.C.), Sophista (0059: 007)"
                      "Anon., Fragmentum" "Anon., Fragmentum"
                      "Plato Phil., Sophista"))
        (push (point) starts)
        (insert (propertize (concat "\n " head "\nline 1\n\n") 'header t)
                (propertize "text\n\n____\n" 'body t)))
      (setq starts (nreverse starts))
      (let ((entries (symbol-function 'classicist-search-tab--entries)))
        (cl-letf (((symbol-function 'classicist-search-tab--entries)
                   (lambda (from to)
                     (let ((found (funcall entries from to)))
                       (setq read (+ read (length found)))
                       found))))
          (should-not (classicist-search-tab--numbers-at (nth 1 starts) "Anon.\0Fragmentum"))
          (should-not (classicist-search-tab--numbers-at (nth 2 starts) "Anon.\0Fragmentum"))
          (should-not (classicist-search-tab--numbers-at (nth 2 starts) "Anon.\0Fragmentum"))
          (should (= read 2))
          (should (equal (classicist-search-tab--numbers-at (nth 3 starts) "Plato Phil.\0Sophista")
                         '("0059" . "007"))))))))

(ert-deftest classicist-search-test-continue ()
  "A search going on in results already there adds at their end, leaves out
each passage they have as often as they have it, and its own report."
  (let ((results (generate-new-buffer " *results*"))
        (known (make-hash-table :test #'equal)))
    (puthash (classicist-query--passage-key "\nA\n\none\n__\n") 1 known)
    (should (equal (classicist-query--passage-key "<->one<->\n~~\n") "<one>\n__"))
    (unwind-protect
        (with-temp-buffer
          (let ((process (make-pipe-process :name "continue" :buffer (current-buffer)
                                            :noquery t :sentinel #'ignore
                                            :filter #'internal-default-process-filter))
                (new (generate-new-buffer " *new*")))
            (with-current-buffer results (insert "kept\n"))
            (set-process-buffer process new)
            (set-buffer new)
            (classicist-query--continue-in results)
            (should (eq (current-buffer) results))
            (should-not (buffer-live-p new))
            (classicist-query--attach-whole-passages known)
            (let ((filter (process-filter process)))
              (funcall filter process "\nA\n\n->o")
              (funcall filter process "ne<-\n~~\n\nA\n\none\n~~\n\nB\n\ntwo\n~~\n")
              (funcall filter process "\nPassages found: 3\nINCOMPLETE: x\n"))
            (delete-process process)
            (funcall (process-sentinel process) process "deleted\n")
            (should (equal (buffer-string)
                           "kept\n\nA\n\none\n~~\n\nB\n\ntwo\n~~\n\nINCOMPLETE: x\n"))))
      (kill-buffer results))))

(ert-deftest classicist-search-test-keep-unopened ()
  "A session that opens no search tab leaves the tabs kept by the last one."
  (let ((classicist-search-tab-file (make-temp-file "tabs" nil ".eld" "kept"))
        (classicist-search-tab-keep t)
        (classicist-search-tab--forms nil)
        (text (lambda (file) (with-temp-buffer (insert-file-contents file) (buffer-string)))))
    (unwind-protect
        (progn
          (let ((classicist-search-tab--restored nil)) (classicist-search-tab--keep-all))
          (should (equal (funcall text classicist-search-tab-file) "kept"))
          (let ((classicist-search-tab--restored t)) (classicist-search-tab--keep-all))
          (should-not (equal (funcall text classicist-search-tab-file) "kept")))
      (delete-file classicist-search-tab-file))))

(ert-deftest classicist-search-test-context ()
  "What a query must fall within, as Diogenes takes it, however it was kept."
  (pcase-dolist (`(,kept . ,taken) '(("sent" . "sentence") ("para" . "paragraph")
                                     ("clause" . "clause") (3 . "3 lines") (1 . "1 line")
                                     ("3" . "3 lines") ("3 lines" . "3 lines")
                                     ("1 line" . "1 line")))
    (should (equal (classicist-query--engine-context kept) taken))))

(ert-deftest classicist-search-test-older-query ()
  "A query the older query buffer saved becomes rows of the form."
  (cl-letf (((symbol-function 'classicist-query--as-typed)
             (lambda (word _) (if (equal word "le/gw") "λέγω" word))))
    (let ((rows (classicist-search-tab--rows-of
                 '((:kind lemma-morph :value "le/gw" :morph "aor part" :forms ("a") :lang "greek")
                   (:kind lemma-pick :value "le/gw" :forms ("b" "c") :lang "greek"
                          :relation after :within 3)
                   (:kind word :value " καί " :negate t :lang "greek")))))
      (should (equal (mapcar (lambda (row) (plist-get row :value)) rows) '("λέγω" "λέγω" "καί")))
      (should (equal (plist-get (nth 0 rows) :morph) "aor part"))
      (should-not (plist-get (nth 0 rows) :picked))
      (should (equal (plist-get (nth 1 rows) :picked) '("b" "c")))
      (should (equal (plist-get (nth 1 rows) :within) 3))
      (should (eq (plist-get (nth 2 rows) :match) 'whole))
      (should (plist-get (nth 2 rows) :negate)))))

(ert-deftest classicist-search-test-processes ()
  "The number of processes follows the computer, within its bounds, and a
number given is taken as it is."
  (let ((system-type 'gnu/linux)
        (classicist-query-processes 'auto)
        (classicist-query-processes-max 8))
    (cl-flet ((with (n) (cl-letf (((symbol-function 'num-processors)
                                   (lambda (&rest _) n)))
                          (classicist-query--processes))))
      (should (= (with 1) 1))
      (should (= (with 2) 1))
      (should (= (with 8) 4))
      (should (= (with 64) 8))
      (let ((classicist-query-processes 12)) (should (= (with 4) 12)))
      (let ((classicist-query-processes 0)) (should (= (with 4) 1)))
      ;; WINDOWS, where Perl has no fork of its own.
      (let ((system-type 'windows-nt)
            (classicist-query-processes 12))
        (should (= (with 64) 1))))))

(ert-deftest classicist-search-test-in-parallel ()
  "A program is given the workers for more than one process, the rest always."
  (let ((system-type 'gnu/linux))
    (let* ((classicist-query-processes 1)
           (script (classicist-query--in-parallel "$q->do_search;")))
      (should (string-suffix-p "cq_counts();\n$q->do_search;" script))
      (should-not (string-search "cq_parallel" script)))
    (let* ((classicist-query-processes 6)
           (script (classicist-query--in-parallel "$q->do_search;")))
      (should (string-suffix-p "cq_parallel(6);\n$q->do_search;" script)))))

(ert-deftest classicist-search-test-whole-passages ()
  "The filter is given whole passages, wherever the output is cut."
  (let* ((text "& A\n\n$ x ->lo/gos<- y\n\n~~~~\n& B\n\n$ z\n\n~~~~\n\nPassages found: 2\n")
         (wanted (with-temp-buffer (insert text) (buffer-string))))
    (dotimes (cut (length text))
      (with-temp-buffer
        (let* ((given nil)
               (process (make-pipe-process :name "whole" :buffer (current-buffer)
                                           :noquery t
                                           :filter (lambda (_p s) (push s given)))))
          (unwind-protect
              (progn
                (classicist-query--attach-whole-passages)
                (let ((filter (process-filter process)))
                  (funcall filter process (substring text 0 cut))
                  (funcall filter process (substring text cut)))
                ;; EACH PIECE GIVEN ENDS A PASSAGE, before the process ends.
                (should (seq-every-p (lambda (s) (string-suffix-p "~\n" s)) given))
                (let ((sentinel (process-sentinel process)))
                  (set-process-sentinel process #'ignore)
                  (delete-process process)
                  (funcall sentinel process "finished\n"))
                (should (equal (apply #'concat (reverse given)) wanted)))
            (when (process-live-p process) (delete-process process))))))))

;;;; What the first menu loads

(ert-deftest classicist-search-test-menu-without-org ()
  "Loading the browser and the note keys brings neither org nor shr with it."
  (let ((answer
         (with-temp-buffer
           (apply #'call-process
                  (expand-file-name invocation-name invocation-directory)
                  nil t nil "-Q" "--batch"
                  (append (mapcan (lambda (dir) (list "-L" dir))
                                  (seq-filter #'file-directory-p load-path))
                          (list "--eval"
                                (prin1-to-string
                                 `(progn
                                    (setq diogenes-path ,temporary-file-directory
                                          classicist-features (quote (texts notes)))
                                    (require 'classicist-browser)
                                    (require 'classicist-morphology)
                                    (require 'diogenes-org-keys)
                                    (diogenes-org-install-keys)
                                    (princ (list 'loaded (featurep 'org)
                                                 (featurep 'shr)
                                                 (keymap-lookup
                                                  classicist-browser-mode-map
                                                  diogenes-org-note-key))))))))
           (buffer-string))))
    (should (string-search "(loaded nil nil diogenes-org-note)" answer))))

(provide 'classicist-search-test)
;;; classicist-search-test.el ends here
