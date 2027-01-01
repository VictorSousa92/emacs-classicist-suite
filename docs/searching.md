# Searching the corpora

## The search tab

`classicist-search-tab`, or `st` in the Diogenes menu, opens a search in a tab
of its own (a workspace where persp-mode or perspective.el is running). The
form stands in the middle, with the results under it, the forms panel on the
left and the authors pane on the right. The places of the panes, their widths
and the share of the results are options, and the builder's *The search tab*
section sets them by dragging a picture of the layout.

### The form

The first lines of the form list its keys, a line for each kind of action;
`C-c ?` hides or shows them, and `classicist-search-tab-show-keys` sets
whether they are shown at first. The keys are read from the tab's keymaps
when the form is drawn, so the list cannot name a key the tab does not have.

Below them come the corpus (the TLG, the PHI, the papyri, the inscriptions,
the Christian, Coptic and miscellaneous texts, or the Diorisis corpus), the
terms of the query, how near the terms must stand, the order in which the
corpus is searched (by the TLG's chronology or by author number) and the
authors. A term is a word (`W`) or a lemma (`L`); a lemma is expanded into its attested forms as for the queries of several
elements described below, and its prompt completes on the lemmata of the word
lists, in Greek with the beta code after it.

### Searching, stopping and resuming

`C-c C-c` searches, in the same tab; a new search there ends the one before
it. `C-c C-t` searches in a new tab. While a search runs, the header line
above the results counts what has arrived (occurrences, with the passages in
brackets, for a query of one term), how long it has taken and the author it
has reached.

`C-c C-g` stops a search and keeps what it found, and the Stop button then
reads Resume. Resuming searches the authors not yet done, the chosen ones or
the whole corpus's, and puts the passages already found at the top of the new
results. A search cannot begin within an author, so the author in which it
stopped is searched again from its start, and its passages from before the
stop are not kept twice. An author before the stop that gave no passage is
searched again and gives none; for a lemma the index passes over it. A
Diorisis search is not stopped partway and cannot be resumed.

`C-c C-q` quits the tab as a whole. The search stops, the tab's buffers and
its tab or workspace close, and the tab is left out of those kept for the next
start, after a question where there are results to lose. With a prefix
argument it closes only the tab or workspace and keeps the search, which
`classicist-search-tab` then opens again.

### The forms panel

The forms panel lists every form of a lemma from the start of the search, each
with the number of its occurrences so far, and those still at 0 at the end are
the forms the corpus searched does not contain. Unticking a form (a click,
`RET` on its box, or `SPC` anywhere on its line) hides its passages at once,
without a new search, and the concordance follows. `g` groups the forms by
their analyses. The forms not yet found can instead be folded under one line
while the search runs, or always (`classicist-search-tab-panel-unfound`).

A form marked ‡ belongs to another lemma as well, and under it the panel says
which, with that lemma's analyses. They are abbreviated as the grammars
abbreviate them (m./n. gen. pl. for Perseus's masc/neut gen pl), with a note
in parentheses such as (epic ionic) left as written, and a long analysis is
wrapped within the panel's width. `classicist-search-tab-panel-analyses` set to
`as-written` keeps Perseus's wording.

### The order of the results

A line under the form's buttons chooses how the results are shown. *as found*
shows them as Diogenes sends them. An order or a grouping chosen there shows
the concordance in the results window, where it follows the search as it
runs, and the line marks what is on show.

### The concordance

`C-c C-v` in the results shows them as a concordance, one line to a hit with
its context on either side and the citation in the margin. A click or `RET`
on a line opens the passage as its header in the results would, `w` copies
its citation and `x` exports the lines. For a query of one term there is a
line for every word marked, so that a passage holding two forms of a lemma
gives two lines, as it gives two occurrences; a word divided at the end of a
line, with both pieces marked, counts once. For a query of several terms
there is a line for each passage, from the first marked word to the last.

`s` orders the lines by the corpus, by the word after the hit or before it,
by the form found, by author or by work. `G` groups them by form, by analysis,
by author, by work, by date or by genre, each group under a heading with its
count, in the order of its first line; `n` puts the largest groups first, and
`TAB` or `RET` on a heading folds the group. The forms of one group are those
whose folded spelling is the same. The analyses are grouped by the features
the forms panel groups by, or given whole where the panel shows forms, and a
hit with two analyses appears under both. The date and the genre are the
TLG's, read from the header of each author's first passage: the date as the
canon gives it (c. 8 B.C., A.D. 2), and the genre as the epithet after the
author's name (Epic., Trag., Phil.). When the corpus is searched by date, the
groups by date follow its chronology. `p` shows the passages whole, copied from the results with their
marks and headers, in the same order and groups. Each passage appears once,
or under each form it holds when the lines are grouped by form. `C-c C-v` returns to
the results.

While a search runs, the concordance and the forms panel are redrawn for new
passages at most once a second below a thousand lines, every three seconds
below ten thousand and every five beyond, and only after half a second
without input, so that scrolling is not interrupted. A tick in the forms
panel, a new order or grouping, and the end of the search redraw them at once.

### Speed

A lemma's forms are looked up in the TLG's word list in one pass over its
index, a prodelided form such as 'le/gon under its own beginning, and Diogenes
is given them as one set, so that each passage is printed once and in the
order of the texts. Five seconds after Emacs starts, a background process
reads the index's files once, so that the system keeps them in memory and the
first search of a session does not wait on the disk
(`classicist-search-tab-warm-index-at-startup`). In a measurement on one
machine, a search for λέγω, with 365 forms, began about half a second after it
was asked for.

A query of several terms that goes by the index looks up its lemmata's forms
in one pass as well, whether or not authors are chosen. A word typed without
diacritics is looked up over the whole list.
In a measurement on one machine, οὐσία with λέγω within three words after it,
in the whole TLG, took 7 seconds in eight processes.

A search of a Diogenes corpus is shared between several processes, each of
which searches one author at a time. The results are the same as those of one
process and arrive in the same order, and a search stopped or quit ends all of
its processes. `classicist-query-processes` says how many there are. Its
default, `auto`, is half of the computer's processors, worked out when each
search starts, up to `classicist-query-processes-max` (8); a number is taken as
it is, and 1 searches in one process. In a measurement on one machine with 20
logical processors, λέγω in 201 authors took 24 seconds in one process, 11 in
four and 7 in eight. If a process is ended from outside, the others go on, and
the results end with a line beginning INCOMPLETE that names the author it was
searching. On Windows a search always has one process. The sharing has been
tested on Linux and not yet on macOS.

### Appearance

The tab draws its buttons and fields from the theme's own colours. A button
is framed and written in the theme's link colour, the chosen one filled with
it and Search in its success colour; a field has the theme's text colour on
its background a shade lighter or darker. Some themes draw `custom-button`
as raised boxes, or `widget-field` near their own background, and the tab's
own look keeps it the same in all of them. `classicist-search-tab-own-buttons`
and `classicist-search-tab-own-fields` set to nil keep the theme's drawing.
Spaces at the ends of lines are not marked in the tab's buffers.

## A query of several elements

`q`, inside any SEARCH entry, builds what the TLG's own interface calls an
advanced proximity search, without its limit of three terms. An element is a
word, a lemma, a lemma narrowed by morphology, a lemma whose forms are picked
by hand, or a word that must not appear, and the elements must stand within a
sentence, a paragraph or a given number of lines.

    a   add an element        f   show what it expanded to
    d   delete the one at point
    n   how near they must be
    RET search                D   take it to the Diorisis corpus
    S   save                  l   load a saved one

A lemma needs no lemmatised text. It is expanded into its attested forms out
of the Perseus word lists, and the corpus is searched for those, so that the
TLG's hundred million words are searchable by lemma although none of them is
tagged. `f` shows what an element became: the forms, the Greek beside the
beta code, and the pattern the search engine is given.

A lemma can be narrowed in three ways, which compose. It can stand for every
form; for its forms of a given morphology, asked as a hierarchy (part of
speech, then for a verb whether it is finite, a participle or an infinitive,
and only then the categories that can still apply, a participle having no
person and an infinitive neither person nor case); or for forms chosen by
hand, in the same checkbox buffer the base uses, which can express what a
filter cannot, such as a dialect form, an elision, or one aorist and not
another. No step is required, so the plurals of a word, whether participle or
finite, take three answers.

A morphology with no lemma (any aorist participle) needs every token of the
corpus parsed, which the Diorisis corpus provides and the TLG does not. `D`
hands the query there, where every token carries its parse and distance can be
counted in syntactic nodes, over ten million words instead of a hundred
million.

Queries are saved beside the other searches, one `.eld` file to a search in
`diorisis-saved-directory`, and `l` lists them.

## In a search result

A result has two kinds of line, which behave differently. A click on the
header (the author, work, edition and citation) opens the passage, the header
being the part of a result that names a place. `C-M-click` anywhere looks the
word up, and `C-c C-c` browses.

The match is coloured, in place of the arrows Diogenes sends (`->Eu<-melos`),
and is marked for Emacs in either case so that a command can find it;
`diogenes-search-mark-matches` set to `arrows` restores the arrows.

`classicist-search-header-links`, `classicist-search-mouse-keys`,
`classicist-search-double-click` and `classicist-search-keys` adjust this
behaviour, and the builder's *Clicking a word* section sets them without
editing Lisp.
