EMACS   ?= emacs
PYTHON  ?= python3

## WHERE UPSTREAM IS.  The suite takes diogenes.el as a package dependency, so
## its nine files are not in this directory.  Point this at an installation
## carrying the nine load-bearing patches -- VictorSousa92/diogenes.el branch
## classicist-base, or ~/.emacs.d/elpa/diogenes-* once they are merged.
## `M-x classicist-check-base' says whether a given installation will do.
##
## THE BASE ACTUALLY RUN, FIRST: where a straight-based configuration keeps
## it, Doom's or plain straight's, before the copy in diogenes-prs.  That copy
## went out of date, and `make declare' then reported as missing functions the
## base being run does have.  `make check' says which one it read.
DIOGENES_CANDIDATES = \
  $(HOME)/.config/doom-emacs/.local/straight/repos/diogenes.el \
  $(HOME)/.config/emacs/.local/straight/repos/diogenes.el \
  $(HOME)/.emacs.d/.local/straight/repos/diogenes.el \
  $(HOME)/.emacs.d/straight/repos/diogenes.el \
  $(HOME)/diogenes-folder/diogenes-prs
DIOGENES ?= $(firstword $(foreach d,$(DIOGENES_CANDIDATES),$(if $(wildcard $(d)/diogenes-search.el),$(d))) $(lastword $(DIOGENES_CANDIDATES)))

## AND THE PASSAGE-NOTES PACKAGE, which the builder configures and this suite
## does not carry -- thirteen of its names are emitted there, and without this
## they read as undefined.  Excusing them by hand would have meant thirteen
## names nothing checks.
DIOGENES_ROAM ?= $(HOME)/diogenes-folder/diogenes-roam
EMACSL    = -L . -L $(DIOGENES)
ELS = $(wildcard *.el)
BASELINE = per-file-baseline.txt

.PHONY: base all check compile declare baseline balance duplicates builder sql pairing fixture forms apparatus oseo glossga ert perl clean help

all: check

help:
	@echo "make check      compile, declare, duplicates, builder"
	@echo "make duplicates anything defined in more than one file"
	@echo "make builder    the names the preset builder emits"
	@echo "make ert        the query and the search tab, without Diogenes"
	@echo "make perl       the query's Perl, read out of classicist-query.el"
	@echo "make apparatus  the apparatus's grammars and matching, under ERT"
	@echo "make oseo       the saved-page converter, on a page written for it"
	@echo "make compile    per-file warnings, against $(BASELINE)"
	@echo "make declare    every declare-function, against the definition"
	@echo "make balance    parens, per file"
	@echo "make baseline   rewrite $(BASELINE) -- read the diff before"
	@echo "                committing it, since it is the ratchet"
## ANYTHING DEFINED IN MORE THAN ONE FILE, which nothing else here sees.  The
## forms checker reads one file at a time, the compiler takes whichever
## loaded last, and check-declare reads declarations, not definitions.
##
## classicist--lookup-headword was defvar-local in one file and a plain
## defvar in another, both docstrings claiming buffer-local and only one
## making it so -- which won depended on the load order.  Nine other files
## declared it by hand believing there was one definition.
##
## A duplicate is visible while both copies sit in one file, where the forms
## checker calls it "defined twice", and invisible the moment a cut separates
## them.  So this runs after every cut, not once.
duplicates:
	@$(PYTHON) tools/check-elisp-duplicates.py

## THE BUILDER EMITS CONFIGURATION AND NOTHING CHECKED IT.  2,969 lines of
## HTML generating a reader init file, and it had thirty-four stale names --
## every one still working through an obsolete alias, so nothing failed and a
## reader just got deprecated names.  A generator should generate the real
## ones; the aliases are for configuration that already exists.
builder:
	@DIOGENES=$(DIOGENES) DIOGENES_ROAM=$(DIOGENES_ROAM) \
	   $(PYTHON) tools/check-builder-names.py

## THE SQL, READ OUT OF THE ELISP.  check-diorisis-sql.py extracts the
## queries diorisis.el builds -- the two defconsts whole, the clause templates,
## the literal pieces of each query function -- and runs them against a
## forty-sentence fixture it makes.  So the queries under test are the
## elisp's own, not a copy that could drift.  Twenty-four answers checked,
## and the ALDT postags against the format's own examples.
sql:
	@$(PYTHON) tools/check-diorisis-sql.py

## THE PAIRING, without either database.  The merge attaches one corpus's
## morphology to the other's citations BY POSITION, which is only as good as
## its check; this exercises the check on cases written for it.
pairing:
	@$(PYTHON) tools/diorisis-merge-duckdb.py --self-test

## THE APPARATUS'S PURE PARTS, under ERT: the two grammars, the tokens both
## citation formats come to, the ordering, the lemma ranges, the short names,
## and which work a browser line is in.  No window and no Diogenes, so it
## runs anywhere the suite's own directory is.  Written before any Emacs
## could run it: a failure is as likely a wrong expectation as wrong code.
apparatus:
	@$(EMACS) -Q --batch -L . -l tools/test-apparatus.el \
	   -f ert-run-tests-batch-and-exit

## THE SAVED-PAGE CONVERTER, on a page written for it in OSEO's shape: the
## lemma read only up to its first siglum, Latin look-alikes, the reordering
## against the TLG in both the colon and the `]' models, and omissions as the
## OCT writes them.  A real saved page is somebody's edition and stays out of
## the repository.
oseo:
	@$(PYTHON) tools/test-oseo-apparatus.py

## THE FOUR ARABIC DOWNLOADERS, without the network: how the Glossarium's folds
## a word and reads a Bekker reference, and how the texts' and Lane's read their TEI, and the Wiktionary's its entries.  classicist-glossga.el folds a reader's word the
## same way, which `make ert' checks on the same words.
glossga:
	@$(PYTHON) glossga-index.py --self-test
	@$(PYTHON) graeco-arabic-index.py --self-test
	@$(PYTHON) lane-index.py --self-test
	@$(PYTHON) wiktionary-index.py --self-test

## THE QUERY AND THE SEARCH TAB, WITHOUT DIOGENES.  What they decide on
## their own: how a word is folded and matched, which words of a passage are
## marked, how a result's header is read, how authors become a corpus, what a
## word's settings send.  The passages are Plato's, as Diogenes printed them.
## THE NEWER FILE LOADED, source or compiled: a `make check' interrupted
## while compiling left .elc files older than their sources here, and plain
## batch Emacs, preferring any compiled file, tested the old code.
ert:
	@$(EMACS) -Q --batch --eval '(setq load-prefer-newer t)' $(EMACSL) -L test -l ert \
	   $(foreach t,$(sort $(wildcard test/*-test.el)),-l $(t)) -f ert-run-tests-batch-and-exit

## THE QUERY'S PERL, READ OUT OF THE ELISP.  classicist-query.el carries the
## Perl that builds a query's patterns as a string, which no compiler sees;
## this decodes it and runs it through an imitation of Diogenes' search loop
## on raw text written as the TLG writes it, by both of its routes.
perl:
	@$(PYTHON) tools/check-query-perl.py

## The fixture on its own, to point diorisis-database at while working on the
## display.
fixture:
	@$(PYTHON) tools/make-diorisis-fixture.py /tmp/diorisis-fixture.db

check: base autoloads compile declare duplicates builder sql pairing apparatus oseo glossga ert perl

base:
	@echo "   the base checked against: $(DIOGENES)"

## THE RATCHET, AND NOT A ZERO.  tei-browser fails on a single warning
## because that file is at zero and can stay there.  This package is at 59
## across forty files, most of it inherited, and a gate demanding zero would
## be switched off within a day.  So the gate is per file and against the
## recorded count: a file may get better and may not get worse.
##
## PER FILE AND NOT FOR THE TREE, because a tree total is not trustworthy.
## batch-byte-compile works alphabetically in one Emacs, and a `require' loads
## the required file AS SOURCE -- so one file silences another's warnings.  It
## happened three times during the extractions, once hiding the very bug two
## upstream patches then fixed.
## AN ERROR IS NOT ZERO WARNINGS, and this counted it as such.  The recipe
## used to pipe the compile straight into `grep -c Warning': a file that
## fails to compile prints an error and no warnings, so the count came out
## zero, which is less than whatever the baseline said -- and the ratchet
## announced
##
##     better diogenes-perseus.el: 40 -> 0   (make baseline)
##
## for a file that would not compile.  Three at once, and it read as the best
## result of the evening.  Worse than blind: inverted, and inviting `make
## baseline' to write the zero down as the standard.
##
## So the output is taken ONCE, checked for `error' before anything is
## counted, and only then compared.  Taking it once also halves the work: the
## old recipe compiled every worse file a second time to print its warnings.
## A COOKIE ON A FORM THAT ASKS SOMETHING OF ITS OWN FILE.  An autoloaded
## form runs before that file has loaded, so the call finds nothing --
## loudly if it errors, quietly if a guard turns it into a no-op.
##
## FIVE IN ONE DAY, four of them reaching a running Emacs, and not one
## visible to make compile: byte-compiling a file does not run its
## top-level forms, and the autoloads file is the package manager to
## generate.  So this runs first.
autoloads:
	@$(PYTHON) tools/check-autoloads.py

compile:
	@rm -f *.elc
	@fail=0; \
	for f in $(ELS); do \
	  out=$$($(EMACS) -Q --batch $(EMACSL) -f batch-byte-compile $$f 2>&1); \
	  if echo "$$out" | grep -q ": Error: "; then \
	    echo "ERROR  $$f -- does not compile"; \
	    echo "$$out" | sed 's/^/         /'; \
	    fail=1; \
	    continue; \
	  fi; \
	  n=$$(echo "$$out" | grep -c Warning); \
	  was=$$(awk -v f="$$f" '$$2 == f { print $$1 }' $(BASELINE)); \
	  if [ -z "$$was" ]; then was=0; fi; \
	  if [ "$$n" -gt "$$was" ]; then \
	    echo "WORSE  $$f: $$was -> $$n"; \
	    echo "$$out" | grep Warning | sed 's/^/         /'; \
	    fail=1; \
	  elif [ "$$n" -lt "$$was" ]; then \
	    echo "better $$f: $$was -> $$n   (make baseline)"; \
	  fi; \
	done; \
	rm -f *.elc; \
	if [ $$fail = 1 ]; then \
	  echo "COMPILATION IS WORSE THAN $(BASELINE)"; exit 1; \
	else echo "no file is worse than $(BASELINE)"; fi

## EVERY `declare-function', AGAINST THE DEFINITION IT NAMES.  Forty were
## wrong when this was first run: six named the wrong file, fifteen gave an
## arglist a cl-defun with keywords cannot have, one was malformed with `nil'
## in the file slot, and one named an obsolete alias.
##
## And one was a BROKEN COMMAND.  `diogenes-georges--locate' was declared and
## called and defined nowhere -- the function is
## `diogenes-georges-pdf--locate' -- so the Georges PDF lookup had never
## worked.  The evidence was in every compile log as `not known to be
## defined', and was read as noise for a day.
##
## `file not found' IS FILTERED: pdf-tools, evil, org-roam and reader are
## optional and are not on this load-path.  Those declarations are correct and
## `check-declare' cannot see them.
declare:
	@$(EMACS) -Q --batch $(EMACSL) \
	  --eval "(progn (require 'check-declare) \
	                 (check-declare-directory default-directory))" 2>&1 \
	  | grep "check-declare" | grep -v "file not found" > /tmp/declare.log \
	  || true
	@if [ -s /tmp/declare.log ]; then \
	  cat /tmp/declare.log; \
	  echo "DECLARATIONS DISAGREE WITH THE DEFINITIONS"; \
	  echo "  tools/fix-declarations.py says what each should say"; \
	  exit 1; \
	else echo "every declare-function names what it says it names"; fi

balance:
	@for f in $(ELS); do $(PYTHON) tools/check-elisp-balance.py $$f; done

## THE FORMS, per file: defcustom shapes, forward references, and whether
## a file defines everything it calls.  Not in \`check\`, because the last
## of those is advisory -- a file that declares honestly looks incomplete
## to it.  It found both forward references this work fixed.
forms:
	@for f in $(ELS); do $(PYTHON) tools/check-elisp-forms.py $$f; done

baseline:
	@rm -f *.elc
	@for f in $(ELS); do \
	  printf '%s %s\n' \
	    "$$($(EMACS) -Q --batch $(EMACSL) -f batch-byte-compile $$f 2>&1 \
	        | grep -c Warning)" "$$f"; \
	done | sort -rn > $(BASELINE)
	@rm -f *.elc
	@awk '{s+=$$1} END {print s" total, in "NR" files"}' $(BASELINE)
	@echo "read the diff before committing: this file IS the ratchet"

clean:
	@rm -f *.elc
