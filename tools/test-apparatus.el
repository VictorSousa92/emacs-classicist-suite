;;; test-apparatus.el --- tests for classicist-apparatus -*- lexical-binding: t -*-

;;; Commentary:

;; THE PARTS THAT NEED NO WINDOW AND NO DIOGENES: the two grammars, the
;; tokens both formats are reduced to, the ordering, the lemma ranges, the
;; short names, and which line of a browser belongs to which work.  Written
;; without an Emacs to run them in, the expected values worked out by hand
;; from the user's own pastes -- so a failure here is as likely to be a
;; wrong expectation as wrong code, and the message says which value came
;; back.
;;
;;     make apparatus
;;
;; IN tools/ AND NOT BESIDE THE PACKAGE, so it is neither compiled by the
;; ratchet nor gathered into the autoloads.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'classicist-apparatus)

;;;; The grammars

(ert-deftest classicist-apparatus-test-plato ()
  "Burnet's references, the page carried, a range read."
  (let* ((parsed (classicist-apparatus-parse
                  (concat "269 a 7 καὶ-8 ἀκηκόαμεν Procl. Theol. Plat. v 25\n"
                          "c 8 διαναπαύσωμεν βT: ἀναπαύσομεν W\n"
                          "d 4-6 hic reposuit Robinson\n")))
         (entries (cdr parsed)))
    (should (eq (car parsed) 'plato))
    (should (equal (mapcar (lambda (e) (plist-get e :cite)) entries)
                   '("269a.7" "269c.8" "269d.4")))
    (should (equal (plist-get (nth 2 entries) :to) "269d.6"))
    (should (equal (plist-get (nth 2 entries) :note) "hic reposuit Robinson"))))

(ert-deftest classicist-apparatus-test-aristotle ()
  "Bywater's references, the page and column carried."
  (let* ((parsed (classicist-apparatus-parse
                  (concat "1094a8. καὶ om. Kb Mb Asp.\n"
                          "11. ante χαλινοποιικὴ add. ἡ Lb\n"
                          "1094b4. λοιπαῖς om. Kb\n"))))
    (should (eq (car parsed) 'aristotle))
    (should (equal (mapcar (lambda (e) (plist-get e :cite)) (cdr parsed))
                   '("1094a8" "1094a11" "1094b4")))))

(ert-deftest classicist-apparatus-test-continuation ()
  "A line with no reference belongs to the one above."
  (let ((entries (cdr (classicist-apparatus-parse
                       "1094a13. καὶ om. Kb\nδὲ Aldina\n"))))
    (should (= (length entries) 2))
    (should (equal (plist-get (nth 1 entries) :cite) "1094a13"))
    (should (equal (plist-get (nth 1 entries) :note) "δὲ Aldina"))))

(ert-deftest classicist-apparatus-test-strip ()
  "The left-to-right marks of an OSEO paste do not survive."
  (let ((entries (cdr (classicist-apparatus-parse
                       "1094a8. καὶ\u200e om. Kb\n"))))
    (should (equal (plist-get (car entries) :note) "καὶ om. Kb"))))

;;;; Tokens and order

(ert-deftest classicist-apparatus-test-tokens ()
  "Both formats come to the same tokens."
  (should (equal (classicist-apparatus--tokens "269c.8") '(269 "c" 8)))
  (should (equal (classicist-apparatus--tokens "1094a8") '(1094 "a" 8)))
  (should (equal (classicist-apparatus--tokens "1100A3") '(1100 "a" 3)))
  (should (null (classicist-apparatus--tokens "?c.8")))
  (should (null (classicist-apparatus--tokens nil)))
  (should (equal (classicist-apparatus--cit-tokens '(269 c 8)) '(269 "c" 8)))
  (should (equal (classicist-apparatus--cit-tokens '(1094a 8)) '(1094 "a" 8)))
  (should (equal (classicist-apparatus--cit-tokens '("269" "c" "8"))
                 '(269 "c" 8))))

(ert-deftest classicist-apparatus-test-compare ()
  "Numbers numerically: 994a before 1100a, which `string<' gets wrong."
  (should (= (classicist-apparatus--compare '(994 "a" 1) '(1100 "a" 1)) -1))
  (should (= (classicist-apparatus--compare '(1100 "a" 1) '(994 "a" 1)) 1))
  (should (= (classicist-apparatus--compare '(269 "c" 8) '(269 "c" 8)) 0))
  (should (= (classicist-apparatus--compare '(269 "c" 8) '(269 "d" 1)) -1))
  (should (= (classicist-apparatus--compare '(269 "c" 9) '(269 "c" 10)) -1)))

(ert-deftest classicist-apparatus-test-align ()
  "Matched from the right; a level the store lacks is ignored."
  (should (equal (classicist-apparatus--align '(1 1094 "a" 8) 3)
                 '(1094 "a" 8)))
  (should (equal (classicist-apparatus--align '(269 "c" 8) 3) '(269 "c" 8)))
  (should (null (classicist-apparatus--align '(8) 3))))

(ert-deftest classicist-apparatus-test-range-label ()
  "A range written only from where it differs."
  (should (equal (classicist-apparatus--range-label '(269 "d" 4) '(269 "d" 6))
                 "269d4–6"))
  (should (equal (classicist-apparatus--range-label '(269 "c" 4) '(270 "d" 4))
                 "269c4–270d4"))
  (should (equal (classicist-apparatus--range-label '(1094 "a" 8) nil)
                 "1094a8"))
  ;; CITED BY LEVELS, Thucydides': the numbers kept apart
  (should (equal (classicist-apparatus--range-label '(1 1 2 1) nil)
                 "1.1.2.1"))
  (should (equal (classicist-apparatus--range-label '(1 1 2 1) '(1 1 2 4))
                 "1.1.2.1–4"))
  (should (equal (classicist-apparatus--range-label '(1 1 2 4) '(1 1 3 2))
                 "1.1.2.4–3.2")))

;;;; Lemma ranges

(ert-deftest classicist-apparatus-test-lemma-end ()
  "A lemma over lines, read from its note -- and not from anything else."
  (should (equal (classicist-apparatus--lemma-end
                  "καὶ-8 ἀκηκόαμεν Procl. Theol. Plat. v 25" '(269 "a" 7))
                 '(269 "a" 8)))
  (should (equal (classicist-apparatus--lemma-end
                  "τὸ- 270 d 4 τροπή Eus. II 69" '(269 "c" 4))
                 '(270 "d" 4)))
  (should (null (classicist-apparatus--lemma-end
                 "διαναπαύσωμεν βT: ἀναπαύσομεν W" '(269 "c" 8))))
  ;; A dash between numbers in a citation of a commentator.
  (should (null (classicist-apparatus--lemma-end
                 "Procl. Theol. Plat. v 25-6 τὸ" '(269 "a" 7))))
  ;; Decomposed: omicron and a combining grave, then the dash.
  (should (equal (classicist-apparatus--lemma-end
                  "το\u0300-8 ἀκηκόαμεν" '(269 "a" 7))
                 '(269 "a" 8))))

;;;; Items and matching

(defconst classicist-apparatus-test--store
  '(:corpus "tlg" :author "0059" :work "008" :apparatus "Duke"
    :books ((:book nil
             :entries ((:cite "269c.4" :to nil :note "τὸ- 270 d 4 τροπή")
                       (:cite "269d.4" :to "269d.6" :note "hic reposuit")
                       (:cite "269e.2" :to nil :note "δὲ om. W")
                       (:cite "?c.8" :to nil :note "lost page")))))
  "A store of four entries: a lemma range, a reference range, a line, and
one with no page.")

(ert-deftest classicist-apparatus-test-items ()
  "Extents as tokens, the unknown page matching nothing."
  (let ((items (classicist-apparatus--items classicist-apparatus-test--store)))
    (should (= (length items) 4))
    (should (equal (plist-get (nth 0 items) :to) '(270 "d" 4)))
    (should (equal (plist-get (nth 1 items) :to) '(269 "d" 6)))
    (should (null (plist-get (nth 2 items) :to)))
    (should (null (plist-get (nth 3 items) :from)))))

(ert-deftest classicist-apparatus-test-matches ()
  "Inside a range, on a line, and never for the unknown page."
  (let ((items (classicist-apparatus--items classicist-apparatus-test--store)))
    ;; 269e2 is inside 269c4-270d4, and is the third entry's own line.
    (should (classicist-apparatus--matches-p (nth 0 items) '(269 "e" 2)))
    (should (classicist-apparatus--matches-p (nth 2 items) '(269 "e" 2)))
    (should-not (classicist-apparatus--matches-p (nth 0 items) '(270 "e" 1)))
    (should (classicist-apparatus--matches-p (nth 1 items) '(269 "d" 5)))
    (should-not (classicist-apparatus--matches-p (nth 1 items) '(269 "d" 7)))
    (should-not (classicist-apparatus--matches-p (nth 2 items) '(269 "e" 3)))
    (should-not (classicist-apparatus--matches-p (nth 3 items) '(270 "c" 8)))))

;;;; Whose it is

(ert-deftest classicist-apparatus-test-short-name ()
  "The first surname, and et al. after more than two."
  (should (equal (classicist-apparatus-short-name
                  (concat "E. A. Duke, W. F. Hicken, W. S. M. Nicoll, "
                          "D. B. Robinson, and J. C. G. Strachan (eds), "
                          "Oxford Classical Texts: Platonis Opera, Vol. 1"))
                 "Duke et al."))
  (should (equal (classicist-apparatus-short-name "Bywater 1894") "Bywater"))
  (should (equal (classicist-apparatus-short-name "D. M. MacDowell")
                 "MacDowell"))
  (should (equal (classicist-apparatus-short-name "Ross and Jaeger")
                 "Ross and Jaeger"))
  (should (null (classicist-apparatus-short-name "")))
  (should (null (classicist-apparatus-short-name nil))))

;;;; Pages the paste left out

(defun classicist-apparatus-test--unpaged (refs)
  "Unpaged Burnet entries for REFS, each (SECTION LINE)."
  (mapcar (lambda (ref)
            (list :cite (format "?%s.%d" (car ref) (cadr ref))
                  :page nil :section (car ref) :line (cadr ref)
                  :to nil :note "x"))
          refs))

(defconst classicist-apparatus-test--opening
  '(("c" 8) ("d" 2) ("e" 9) ("b" 5) ("d" 4) ("d" 4) ("d" 4)
    ("d" 4) ("b" 7) ("b" 10) ("d" 10))
  "The Statesman's first references as the user's paste gave them, pageless.")

(ert-deftest classicist-apparatus-test-page-turns ()
  "A turn where the references go back; two notes on a line are none."
  (should (= (classicist-apparatus--page-turns
              (classicist-apparatus-test--unpaged
               classicist-apparatus-test--opening))
             2))
  ;; Within a section, a lower line is a turn too.
  (should (= (classicist-apparatus--page-turns
              (classicist-apparatus-test--unpaged '(("d" 10) ("d" 4))))
             1)))

(ert-deftest classicist-apparatus-test-fill-pages ()
  "Counted from 257: two turns, so 257, 258 and 259, and the rest untouched."
  (let* ((named (list :cite "260a.1" :page "260" :section "a" :line 1
                      :to nil :note "y"))
         (entries (append (classicist-apparatus-test--unpaged
                           classicist-apparatus-test--opening)
                          (list named)))
         (filled (classicist-apparatus--fill-pages entries 257)))
    (should (equal (mapcar (lambda (e) (plist-get e :cite)) filled)
                   '("257c.8" "257d.2" "257e.9" "258b.5" "258d.4"
                     "258d.4" "258d.4" "258d.4" "259b.7" "259b.10"
                     "259d.10" "260a.1")))
    (should (plist-get (car filled) :page-counted))
    (should-not (plist-get (car (last filled)) :page-counted))
    (should (eq (car (last filled)) named))
    ;; THE CHECK the command makes: from 257, two turns land on 259, the
    ;; page before the first one named.
    (should (= (+ 257 (classicist-apparatus--page-turns
                       (car (classicist-apparatus--unpaged entries))))
               (1- 260)))))

(ert-deftest classicist-apparatus-test-fill-pages-range ()
  "A range whose end had no page gets the entry's page."
  (let ((filled (classicist-apparatus--fill-pages
                 (list (list :cite "?d.4" :page nil :section "d" :line 4
                             :to "?d.6" :note "hic"))
                 258)))
    (should (equal (plist-get (car filled) :to) "258d.6"))))

;;;; A store from a saved page

(defconst classicist-apparatus-test--oseo
  '(:corpus "tlg" :author "0059" :work "008" :apparatus "Duke"
    :grammar oseo :aligned t :tlg-editor "Burnet"
    :sigla (("W" . "codex W"))
    :books ((:book nil
             :entries ((:cite "257d.1" :to nil :note "ταῦτα πάντα T: om. W"
                        :against "ταῦτα πάντα T Duke: om. W Burnet"
                        :oct "257d.1" :lemma-found t :sigla ("W"))
                       (:cite "257c.8" :to nil :note "καὶ-8 ἀκηκόαμεν Procl."
                        :against nil :oct "257c.9" :lemma-found missing
                        :sigla nil))))
    :departures ((:cite "257c.9" :to nil :covered nil
                  :against "παλαιὸν Burnet: νέον Duke")
                 (:cite "257d.1" :to nil :covered t
                  :against "πάντα om. Burnet")))
  "A store as `oseo-apparatus.py' writes one: two notes out of order, a
departure no note covers, and one a note does.")

(ert-deftest classicist-apparatus-test-oseo-items ()
  "Notes and the uncovered departure, in the TLG's order; no lemma ranges."
  (let ((items (classicist-apparatus--items classicist-apparatus-test--oseo)))
    (should (equal (mapcar (lambda (i) (plist-get i :kind)) items)
                   '(note departure note)))
    (should (equal (mapcar (lambda (i) (plist-get i :from)) items)
                   '((257 "c" 8) (257 "c" 9) (257 "d" 1))))
    ;; the paste's `καὶ-8' is not read as a range in a store from a page
    (should (null (plist-get (car items) :to)))))

(ert-deftest classicist-apparatus-test-oseo-text ()
  "Against the text, and as printed; the unplaced note faint."
  (with-temp-buffer
    (setq classicist-apparatus--store classicist-apparatus-test--oseo)
    (let ((items (classicist-apparatus--items classicist-apparatus-test--oseo)))
      (let ((classicist-apparatus-against t))
        (should (equal (car (classicist-apparatus--text-of (nth 2 items)))
                       "ταῦτα πάντα T Duke: om. W Burnet"))
        (should (equal (classicist-apparatus--text-of (nth 1 items))
                       (cons "παλαιὸν Burnet: νέον Duke"
                             'classicist-apparatus-departure)))
        (should (eq (cdr (classicist-apparatus--text-of (nth 0 items)))
                    'classicist-apparatus-unplaced)))
      (let ((classicist-apparatus-against nil))
        (should (equal (car (classicist-apparatus--text-of (nth 2 items)))
                       "ταῦτα πάντα T: om. W"))))))

(ert-deftest classicist-apparatus-test-oseo-echo ()
  "The sigla's meanings, and where a note was found or not."
  (with-temp-buffer
    (setq classicist-apparatus--store classicist-apparatus-test--oseo)
    (let ((items (classicist-apparatus--items classicist-apparatus-test--oseo)))
      (should (string-match-p "W  codex W"
                              (classicist-apparatus--echo (nth 2 items))))
      (should (string-match-p "Lemma not found"
                              (classicist-apparatus--echo (nth 0 items))))
      (should (string-match-p "257c\\.9"
                              (classicist-apparatus--echo (nth 0 items)))))))

(ert-deftest classicist-apparatus-test-tlg-editor ()
  "The editor read from a browser header, or nil."
  (should (equal (classicist-apparatus--tlg-editor
                  '("Plato Phil., Politicus"
                    "Platonis opera, ed. J. Burnet, vol. 1. Oxford 1900."))
                 "Burnet"))
  (should (null (classicist-apparatus--tlg-editor '("no editor here")))))

;;;; The answers about typos

(ert-deftest classicist-apparatus-test-typo-answers-round-trip ()
  "Answers written and read back whole, a word kept as printed among them.
A lost answer is a question asked at every import."
  (let ((file (make-temp-file "corrections-" nil ".json"))
        (answers (list (list :cite "257c.8" :printed "Διαναπαύσωμζν"
                             :as "Διαναπαύσωμεν")
                       (list :cite "258a.1" :printed "ἀκρογωνιαῖον"
                             :as nil))))
    (unwind-protect
        (progn
          (let ((json-null nil)
                (coding-system-for-write 'utf-8))
            (with-temp-file file
              (insert (json-encode (vconcat answers)))))
          (let ((back (classicist-apparatus--read-json-file file)))
            (should (= (length back) 2))
            (should (equal (plist-get (car back) :as) "Διαναπαύσωμεν"))
            (should (equal (plist-get (cadr back) :printed) "ἀκρογωνιαῖον"))
            (should (null (plist-get (cadr back) :as)))))
      (delete-file file))))

;;;; The errata

(ert-deftest classicist-apparatus-test-errata ()
  "The three kinds of error, from the answers and the store's record; and a
word kept as printed not listed among them."
  (let* ((classicist-apparatus-directory (make-temp-file "app-" t))
         (corrections (classicist-apparatus--corrections-file
                       "tlg" "0059" "008")))
    (unwind-protect
        (progn
          (classicist-apparatus-write
           "tlg" "0059" "008"
           (list :corpus "tlg" :author "0059" :work "008"
                 :edition "Duke et al. (eds), OCT"
                 :books (list (list :book nil :entries nil))
                 :left-out (list (list :cite "265d.6"
                                       :note "(ἂν) add. Burnet"
                                       :why "repeated")
                                 (list :cite "257d.2"
                                       :note "θαυμαστοποιικὸν βTW"
                                       :why "reader"))))
          (let ((json-null nil)
                (coding-system-for-write 'utf-8))
            (with-temp-file corrections
              (insert (json-encode
                       (vector
                        (list :cite "258b.2" :printed "μσζτὰ" :as "μετὰ")
                        (list :cite "258e.1" :printed "συναποτελοῦσαν"
                              :as nil)
                        (list :cite "283e.10" :note "e 10 βTW: εἶναι Ast"
                              :lemma "δεῖν")
                        (list :cite "267e.9" :note "e 9 ἔτι om. T"
                              :exclude t))))))
          (let ((text (classicist-apparatus--errata-text "tlg" "0059" "008")))
            (should (string-match-p "1 typos, corrected" text))
            (should (string-match-p "μσζτὰ  →  μετὰ" text))
            (should-not (string-match-p "συναποτελοῦσαν" text))
            (should (string-match-p "1 lemmata missing" text))
            (should (string-match-p "lemma: δεῖν" text))
            ;; A PLAIN APOSTROPHE: \\=' is a docstring's escape, and in a
            ;; format string it printed as it stands.
            (should (string-match-p "2 notes not this work's, left out" text))
            (should-not (string-match-p "\\\\=" text))
            (should (string-match-p "a second set under the same reference"
                                    text))
            (should (string-match-p "by the reader" text))))
      (delete-directory classicist-apparatus-directory t))))

;;;; A dump that knows its lines

(ert-deftest classicist-apparatus-test-dump ()
  "A dump keeps every line's citation, cut back to the work's levels, and
names its work as a browser does -- which is all the bar asks."
  (let ((buffer (classicist-apparatus--dump-insert
                 "tlg" "0059" "008" '("Stephanus page" "section" "line")
                 '("Plato, Politicus")
                 '(((127 266 a 1) . "Καὶ μὴν τό γε ζῷον")
                   ((266 a 2) . "σχεδὸν πλὴν γενοῖν")))))
    (unwind-protect
        (with-current-buffer buffer
          (should (derived-mode-p 'classicist-apparatus-dump-mode))
          (should (equal (plist-get (classicist-apparatus--reference) :work)
                         "008"))
          (should (equal (plist-get (classicist-apparatus--reference) :labels)
                         '("Stephanus page" "section" "line")))
          (goto-char (point-min))
          (search-forward "Καὶ μὴν")
          ;; THE LEVEL MORE CUT BACK, as in the browser
          (should (equal (get-text-property (match-beginning 0) 'cit)
                         '(266 a 1)))
          (search-forward "σχεδὸν")
          (should (equal (get-text-property (match-beginning 0) 'cit)
                         '(266 a 2)))
          (should buffer-read-only))
      (kill-buffer buffer))))

;;;; One work, several OSEO pages

(ert-deftest classicist-apparatus-test-merge-pages ()
  "A second book is filed beside the first; the same book imported again
replaces only its own pages."
  (let* ((entry (lambda (cite) (list :cite cite :note cite)))
         (book1 (list :grammar 'oseo :pages '(624 650)
                      :books (list (list :book nil
                                         :entries (list (funcall entry "624a.1")
                                                        (funcall entry "640b.2"))))
                      :departures (list (list :cite "630a.1" :against "x"))
                      :sigla '(("A" . "Paris. gr. 1807"))))
         (book2 (list :grammar 'oseo :pages '(652 674)
                      :books (list (list :book nil
                                         :entries (list (funcall entry "652a.1"))))
                      :departures (list (list :cite "660b.1" :against "y"))
                      :sigla '(("O" . "Vat. gr. 1"))))
         (both (classicist-apparatus--merge-pages book1 book2))
         (cites (lambda (store key)
                  (mapcar (lambda (x) (plist-get x :cite))
                          (if (eq key :entries)
                              (plist-get (car (plist-get store :books)) :entries)
                            (plist-get store key))))))
    (should (equal (funcall cites both :entries) '("624a.1" "640b.2" "652a.1")))
    (should (equal (funcall cites both :departures) '("630a.1" "660b.1")))
    (should (equal (plist-get both :pages) '(624 674)))
    (should (assoc "A" (plist-get both :sigla)))
    (should (assoc "O" (plist-get both :sigla)))
    ;; BOOK 1 AGAIN: its own pages replaced, Book 2 kept
    (let ((again (classicist-apparatus--merge-pages
                  both
                  (list :grammar 'oseo :pages '(624 650)
                        :books (list (list :book nil
                                           :entries (list (funcall entry "625b.3"))))
                        :departures nil))))
      (should (equal (funcall cites again :entries) '("625b.3" "652a.1")))
      (should (equal (funcall cites again :departures) '("660b.1"))))
    ;; NOTHING TO MERGE INTO: the new store whole
    (should (eq (classicist-apparatus--merge-pages nil book2) book2))
    (should (eq (classicist-apparatus--merge-pages
                 (list :grammar 'burnet :books nil) book2)
                book2))))

(ert-deftest classicist-apparatus-test-merge-by-lines ()
  "Two chapters on one Bekker page keep each other\\='s notes; the other
kinds of note are merged layer by layer."
  (let* ((entry (lambda (cite) (list :cite cite :note cite)))
         (layer (lambda (&rest cites)
                  (list :kind "commentary" :author "Ross"
                        :entries (mapcar (lambda (c) (list :cite c :text c))
                                         cites))))
         (ch3 (list :grammar 'oseo :pages '(1220 1221)
                    :span '("1220b.10" "1221a.26")
                    :books (list (list :book nil
                                       :entries (list (funcall entry "1220b.11")
                                                      (funcall entry "1221a.20"))))
                    :layers (list (funcall layer "1221a.21"))))
         (ch4 (list :grammar 'oseo :pages '(1221 1221)
                    :span '("1221a.27" "1221b.40")
                    :books (list (list :book nil
                                       :entries (list (funcall entry "1221a.29"))))
                    :layers (list (funcall layer "1221a.30")
                                  (list :kind "scholarship" :author "OSEO"
                                        :entries (list (list :cite "1221b.2"
                                                             :text "x"))))))
         (both (classicist-apparatus--merge-pages ch3 ch4))
         (cites (lambda (xs) (mapcar (lambda (x) (plist-get x :cite)) xs))))
    (should (equal (funcall cites (plist-get (car (plist-get both :books))
                                             :entries))
                   '("1220b.11" "1221a.20" "1221a.29")))
    (should (equal (funcall cites (plist-get (car (plist-get both :layers))
                                             :entries))
                   '("1221a.21" "1221a.30")))
    (should (equal (mapcar (lambda (l) (plist-get l :kind))
                           (plist-get both :layers))
                   '("commentary" "scholarship")))
    (should (equal (plist-get both :span) '("1220b.10" "1221b.40")))
    ;; CHAPTER 4 AGAIN, with no scholarship now: its own lines replaced,
    ;; chapter 3's kept, the empty layer dropped
    (let ((again (classicist-apparatus--merge-pages
                  both (list :grammar 'oseo :span '("1221a.27" "1221b.40")
                             :books (list (list :book nil :entries nil))))))
      (should (equal (funcall cites (plist-get (car (plist-get again :books))
                                               :entries))
                     '("1220b.11" "1221a.20")))
      (should (equal (mapcar (lambda (l) (plist-get l :kind))
                             (plist-get again :layers))
                     '("commentary"))))))

(ert-deftest classicist-apparatus-test-tabs ()
  "The tabs a store has, what each is called, and the items each shows."
  (let ((store (list :grammar 'oseo
                     :books (list (list :book nil
                                        :entries (list (list :cite "1013a.1"
                                                             :note "τι Γ"))))
                     :layers (list (list :kind "commentary" :author "Ross"
                                         :entries (list (list :cite "1013a.4"
                                                              :to "1013a.7"
                                                              :text "4–7.")))
                                   (list :kind "scholarship" :author "OSEO"
                                         :entries nil)))))
    (should (equal (classicist-apparatus--tabs store)
                   '(nil ("commentary" . "Ross") ("scholarship" . "OSEO"))))
    (should (equal (mapcar (lambda (tab)
                             (classicist-apparatus--tab-label store tab))
                           (classicist-apparatus--tabs store))
                   '("Apparatus" "Commentary · Ross" "Scholarship")))
    (let ((items (classicist-apparatus--items store '("commentary" . "Ross"))))
      (should (= (length items) 1))
      (should (eq (plist-get (car items) :kind) 'layer))
      (should (plist-get (car items) :to))
      (should (equal (car (classicist-apparatus--text-of (car items))) "4–7.")))
    (should (eq (plist-get (car (classicist-apparatus--items store)) :kind)
                'note))))

;;;; The answers, seen and changed

(ert-deftest classicist-apparatus-test-answer-lines ()
  "Every kind of answer written as a line and read back as it was."
  (dolist (a (list (list :cite "983a.17" :printed "τεθεωρκόσι" :as "τεθεωρηκόσι")
                   (list :cite "993a.18" :printed "πράγματες" :as nil)
                   (list :cite "981b.8" :note "οἰόμεθα recc." :exclude :json-false)
                   (list :cite "988a.1" :note "988a 1–2 οὐκ ἄρʼ Susemihl"
                         :exclude t)
                   (list :cite "1036a.11" :note "11 αἱ σάρκες Ab"
                         :move "1036b.11" :lemma "σάρκες]")
                   (list :cite "1019b.6" :note "6 τὸ … τὸ recc." :lemma "")
                   ;; AN EDIT IS FREE TEXT, `;' and `|' and all
                   (list :cite "1048a.23" :note "ὧς codd. Γ Al.: ὡς ci. Christ"
                         :edit "ὧν codd. Γ Al.; ὡς ci. Christ")
                   ;; ANOTHER SHAPE, kept as JSON
                   (list :cite "1.1.1.1" :note "x" :future "y")))
    (let ((back (classicist-apparatus--parse-answer-line
                 (classicist-apparatus--answer-line a))))
      (should (equal (sort (classicist-apparatus--plist-keys back) #'string<)
                     (sort (classicist-apparatus--plist-keys a) #'string<)))
      (dolist (k (classicist-apparatus--plist-keys a))
        (should (equal (plist-get back k) (plist-get a k))))))
  (should-not (classicist-apparatus--parse-answer-line "# a comment"))
  (should-not (classicist-apparatus--parse-answer-line "   "))
  (should-error (classicist-apparatus--parse-answer-line "nonsense")))

(ert-deftest classicist-apparatus-test-move-from-the-bar ()
  "`m' in the bar saves a move beside the note's other answers."
  (let* ((dir (make-temp-file "apparatus-" t))
         (classicist-apparatus-directory dir)
         (file (classicist-apparatus--corrections-file "tlg" "0086" "025")))
    (unwind-protect
        (progn
          (classicist-apparatus--write-answers
           file (list (list :cite "1036a.11" :note "11 αἱ σάρκες Ab"
                            :lemma "τοῖς]")))
          (with-temp-buffer
            (classicist-apparatus-mode)
            (setq classicist-apparatus--store
                  (list :corpus "tlg" :author "0086" :work "025"))
            (let ((inhibit-read-only t))
              (insert (propertize
                       "note" 'classicist-apparatus-item
                       (list :entry (list :key (list "1036a.11"
                                                     "11 αἱ σάρκες Ab")))))
              (insert (propertize
                       "note" 'classicist-apparatus-item
                       (list :entry (list :key (list "1036a.10"
                                                     "10 καὶ om. EJΓ"))))))
            (cl-letf (((symbol-function 'read-string)
                       (lambda (&rest _) "1036b.11")))
              (classicist-apparatus-move-note 1))
            (cl-letf (((symbol-function 'read-string)
                       (lambda (&rest _) "1036b.10")))
              (classicist-apparatus-move-note 5)))
          (let ((got (classicist-apparatus--read-json-file file)))
            ;; THE LEMMA KEPT, the move added; a new answer for the other
            (should (equal (plist-get (nth 0 got) :move) "1036b.11"))
            (should (equal (plist-get (nth 0 got) :lemma) "τοῖς]"))
            (should (equal (plist-get (nth 1 got) :move) "1036b.10"))
            (should (= (length got) 2))
            (should (file-exists-p (concat file ".before-answers")))))
      (delete-directory dir t))))

;;;; A column's notes filed under another

(ert-deftest classicist-apparatus-test-column-batch ()
  "A batch moved whole, kept whole, or chosen note by note."
  (let ((batch (list :kind "column" :from "1036a" :to "1036b"
                     :notes (list (list :cite "1036a.11" :note "11 αἱ σάρκες Ab"
                                        :move "1036b.11")
                                  (list :cite "1036a.16" :note "16 τὸ alt. EJ"
                                        :move "1036b.16")))))
    (cl-flet ((answer (keys)
                (cl-letf (((symbol-function 'read-char-choice)
                           (lambda (&rest _) (pop keys))))
                  (classicist-apparatus--ask-typos (list batch)))))
      ;; WHOLE
      (should (equal (mapcar (lambda (a) (plist-get a :move))
                             (answer (list ?y)))
                     '("1036b.11" "1036b.16")))
      (should (cl-every (lambda (a) (eq (plist-get a :exclude) :json-false))
                        (answer (list ?n))))
      ;; CHOSEN: the first moved, the second kept
      (let ((got (answer (list ?c ?y ?n))))
        (should (equal (plist-get (nth 0 got) :move) "1036b.11"))
        (should (eq (plist-get (nth 1 got) :exclude) :json-false))
        (should (= (length got) 2)))
      ;; A SKIP SAVES NOTHING for that note
      (should (= (length (answer (list ?c ?s ?y))) 1)))))

;;;; Two editions of one work

(defmacro classicist-apparatus-test--in-dir (&rest body)
  "BODY with `classicist-apparatus-directory' a fresh temporary directory."
  `(let ((classicist-apparatus-directory (make-temp-file "apparatus-" t)))
     (unwind-protect (progn ,@body)
       (delete-directory classicist-apparatus-directory t))))

(ert-deftest classicist-apparatus-test-edition-files ()
  "Another edition's store beside the work's own, read after it."
  (classicist-apparatus-test--in-dir
   (should (equal (classicist-apparatus--edition-slug "Jaeger 1957")
                  "jaeger-1957"))
   (should (equal (file-name-nondirectory
                   (classicist-apparatus--file "tlg" "0086" "025" "Jaeger 1957"))
                  "tlg0086-025@jaeger-1957.eld"))
   (let ((ross (list :grammar 'oseo :edition-label "Ross 1924"))
         (jaeger (list :grammar 'oseo :edition-label "Jaeger 1957")))
     (classicist-apparatus--write-file
      (classicist-apparatus--file "tlg" "0086" "025" "Jaeger 1957") jaeger)
     (classicist-apparatus--write-file
      (classicist-apparatus--file "tlg" "0086" "025") ross)
     ;; NOT ANOTHER WORK'S, nor a backup
     (classicist-apparatus--write-file
      (classicist-apparatus--file "tlg" "0086" "0250" "Other 1") ross)
     (copy-file (classicist-apparatus--file "tlg" "0086" "025")
                (concat (classicist-apparatus--file "tlg" "0086" "025")
                        ".before-oseo"))
     (let ((all (classicist-apparatus-read-all "tlg" "0086" "025")))
       (should (equal (mapcar (lambda (s) (plist-get s :edition-label)) all)
                      '("Ross 1924" "Jaeger 1957")))
       (should (plist-get (car all) :file))
       ;; `:file' IS NOT WRITTEN BACK
       (classicist-apparatus--write-file (plist-get (car all) :file) (car all))
       (should-not (plist-get (classicist-apparatus-read "tlg" "0086" "025")
                              :file))))))

(ert-deftest classicist-apparatus-test-target-file ()
  "Where an import files a page: the same edition with the work's own; an
edition already beside it there; another, as the reader says."
  (classicist-apparatus-test--in-dir
   (let ((own (classicist-apparatus--file "tlg" "0086" "025"))
         (beside (classicist-apparatus--file "tlg" "0086" "025" "Jaeger 1957"))
         (ross (list :grammar 'oseo :edition-label "Ross 1924"))
         (jaeger (list :grammar 'oseo :edition-label "Jaeger 1957")))
     ;; NOTHING THERE: the work's own
     (should (equal (classicist-apparatus--target-file "tlg" "0086" "025" ross)
                    (cons own nil)))
     (classicist-apparatus--write-file own ross)
     ;; THE SAME EDITION: the work's own, merged
     (should (equal (classicist-apparatus--target-file "tlg" "0086" "025" ross)
                    (cons own nil)))
     ;; ANOTHER: as the reader says
     (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
       (should (equal (classicist-apparatus--target-file
                       "tlg" "0086" "025" jaeger)
                      (cons beside nil))))
     (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
       (should (equal (classicist-apparatus--target-file
                       "tlg" "0086" "025" jaeger)
                      (cons own t))))
     ;; ALREADY BESIDE IT: there, and nothing asked
     (classicist-apparatus--write-file beside jaeger)
     (cl-letf (((symbol-function 'y-or-n-p)
                (lambda (&rest _) (error "Asked"))))
       (should (equal (classicist-apparatus--target-file
                       "tlg" "0086" "025" jaeger)
                      (cons beside nil)))))))

(ert-deftest classicist-apparatus-test-tabs-across-editions ()
  "The tabs go round every edition; the store is the one shown; the
edition shown stays shown when the stores are read again."
  (let* ((ross (list :grammar 'oseo :edition-label "Ross 1924" :file "/r"
                     :books nil
                     :layers (list (list :kind "commentary" :author "Ross"
                                         :entries nil))))
         (jaeger (list :grammar 'oseo :edition-label "Jaeger 1957" :file "/j"
                       :books nil))
         (stores (list ross jaeger)))
    (should (equal (classicist-apparatus--all-tabs stores)
                   '((0) (0 "commentary" . "Ross") (1))))
    (should (equal (mapcar (lambda (tab)
                             (classicist-apparatus--tab-title stores (car tab)
                                                              (cdr tab)))
                           (classicist-apparatus--all-tabs stores))
                   '("Apparatus · Ross 1924" "Commentary · Ross"
                     "Apparatus · Jaeger 1957")))
    ;; ONE EDITION: as before, no label
    (should (equal (classicist-apparatus--tab-title (list ross) 0 nil)
                   "Apparatus"))
    (with-temp-buffer
      (classicist-apparatus-mode)
      ;; THE TAB'S NAME IS ECHOED, which in a test run is only noise
      (setq-local inhibit-message t)
      (classicist-apparatus--show-tab stores (cons 0 nil))
      (classicist-apparatus--switch-tab 2)
      (should (equal (plist-get classicist-apparatus--store :edition-label)
                     "Jaeger 1957"))
      (should (null classicist-apparatus--tab))
      (classicist-apparatus--switch-tab 1)
      (should (equal (plist-get classicist-apparatus--store :edition-label)
                     "Ross 1924"))
      ;; READ AGAIN, in another order: Jaeger stays shown
      (classicist-apparatus--switch-tab -1)
      (should (equal (classicist-apparatus--keep-tab (list jaeger ross)
                                                     (classicist-apparatus--here))
                     '(0))))))

;;;; A folder of pages

(ert-deftest classicist-apparatus-test-pages-in-order ()
  "A folder's pages go in the work's order by their first line, not by name:
OSEO names the Laws' Book 12 `1Β', which sorts before Book 1's `A'."
  (let ((pages (list (list :page "1Β.html" :first-key '(941 "a" 1))
                     (list :page "A.html" :first-key '(624 "a" 1))
                     (list :page "Η.html" :first-key '(828 "a" 1))
                     (list :page "Γ.html" :first-key '(676 "a" 1))
                     (list :page "two.html" :first-key '(624 "b" 3)))))
    (should (equal (mapcar (lambda (d) (plist-get d :page))
                           (sort pages #'classicist-apparatus--key<))
                   '("A.html" "two.html" "Γ.html" "Η.html" "1Β.html")))))

(provide 'test-apparatus)

;;; test-apparatus.el ends here
