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
  "A result's title is a link from its first character to its last line's end.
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
    (let ((first (search-forward "Plato" nil t))
          (last (progn (search-forward "line 1") (point))))
      (should (get-text-property (- first 5) 'mouse-face))
      (should (get-text-property (1- last) 'mouse-face))
      ;; NOT THE BLANK LINE BEFORE, NOR THE PASSAGE'S INDENTATION AFTER.
      (should-not (get-text-property (point-min) 'mouse-face))
      (should-not (get-text-property (1+ last) 'mouse-face))
      (should-not (get-text-property (- (point-max) 3) 'mouse-face)))))

(ert-deftest classicist-search-test-results-direction ()
  "The results are looked for where the layout puts them."
  (dolist (case '((below . below) (above . above) (beside . right)))
    (let ((classicist-search-tab-results-position (car case)))
      (should (eq (classicist-search-tab--results-direction) (cdr case))))))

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

(provide 'classicist-search-test)
;;; classicist-search-test.el ends here
