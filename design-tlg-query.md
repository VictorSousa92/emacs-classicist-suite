# A query builder for the TLG

The TLG's web interface offers an advanced proximity search with three
elements. Each is a word form (`WI`), a lemma (`L`) or a grammatical category
(`G`), and the elements are combined with *and* or *not* within a given number
of words. This document describes the same kind of search over the corpora
read by Diogenes, without the limit of three elements, built on facilities the
base already provides.

## Existing facilities

A Diogenes search accepts a list of patterns, with the following options.

    :pattern-list   the patterns
    :min-matches    how many of them must occur (default 1)
    :reject-pattern a pattern that must not occur
    :context        "sentence", "paragraph", "clause", "phrase", or a number of lines

These options are the proximity mechanism. `diogenes--do-search` reads the
corpus with them, and `diogenes--do-wordlist-search` searches the TLG's word
index for a list of forms. The number of elements is limited only by the
length of the list.

A lemma is expanded into its forms without a lemmatised corpus.

    (diogenes--get-all-forms LEMMA LANG)
      => a list of entries, one per homograph
         (LEMMA RAW-LEMMA LEMMA-NR . ANALYSES)
         where each analysis is (FORM . (PARSE ...))

The forms come from the Perseus word lists and Morpheus, and the corpus is
then searched for them. `diogenes--lemma-forms-list` wraps this function, and
`diogenes--morphological-search` uses its result to search the TLG.

Each form comes with its morphological analysis, which the form-selection
buffer also displays beside each candidate. A request such as "aorist
participles of λέγω" is therefore a filter over a list already fetched, and
needs no second query.

## Kinds of element

| | | how it becomes a pattern |
|---|---|---|
| `WI` | a form, or a regular expression | sent as typed, spelt by Diogenes |
| `L` | every form of a lemma | expanded, then joined into one alternation in Perl |
| `L`+`G` | the forms that match an analysis | expanded, filtered, then joined |
| `L`, by hand | the forms ticked in the form-selection buffer | joined |
| `not` | a form that must not appear | the rejection pattern, alone or paired with the first element |

Each element becomes one pattern in `:pattern-list`, and an element with a
position adds one more (see "Order, distance and whole words").

### Grammatical categories without a lemma

A query for "any aorist participle" requires an analysis of every token in the
corpus. Diorisis provides one and the TLG does not. A category qualified by a
lemma can be searched in the whole TLG by filtering the lemma's forms. An
unqualified category can only be searched in Diorisis, where every token
carries its analysis. The builder offers no category without a lemma, and `D`
passes a query to Diorisis.

## Relation to the Diorisis query

`diorisis-query` is the corresponding builder for the Diorisis corpus. It has
no limit on the number of elements, matches forms, lemmata, morphology and
punctuation, and measures distance in words or in syntactic nodes. We are not
aware of a TLG interface that measures distance in syntactic nodes.

* The TLG: about a hundred million words, without morphological analysis.
  Words, lemmata and lemmata restricted by morphology, within a sentence,
  paragraph, clause, phrase or number of lines, with order and distance in
  words expressed in the patterns.
* Diorisis: about ten million words, each token analysed and placed in a
  syntactic tree. Any combination of elements, with distance in words or in
  nodes.

The builder can send the same query to either corpus. Some parts do not
transfer. A category without a lemma cannot be searched in the TLG, and a TLG
sub-corpus of several authors cannot be passed to Diorisis, whose `--text`
option takes one author or one work. The positions of elements are not yet
passed on.

## Distance in words

The TLG's interface states distance in words ("within 5 words"). Diogenes'
`context` counts sentences, paragraphs, clauses, phrases or lines and has no
measure in words. The builder writes the distance in words into the patterns,
which are tried inside the passage the context defines (see "Order, distance
and whole words"). Diorisis measures distance in words directly, through
`:count` and `:scope`, and in syntactic nodes as well.

## Sub-corpora

* The TLG. `diogenes--search-select-authors` builds a corpus from any set of
  authors and works, and the search receives it as `:author-nums`. Works of
  different authors can be combined.
* Diorisis. `--text` takes one author, or one work of one author. Accepting a
  list of texts would require a change to `diorisis--where`, not to the
  builder.

## Implementation order

All five steps are implemented.

1. The element reader, for every kind. For a lemma, alone or restricted by
   morphology, the number of forms is shown when the element is added
   (`λέγω`: 447 forms), so that the size of the search is visible before it
   runs.
2. The morphology filter, over the analyses already fetched. It uses the
   feature vocabulary of `diorisis-read-morphology`, which asks for one
   feature at a time and omits values incompatible with those already chosen.
3. The query buffer, modelled on that of `diorisis-query`. Elements are
   listed, `a` adds one, `d` deletes one, `k` clears them, `o` sets an
   element's position and `RET` runs the search.
4. The assembly of the patterns, the rejection, the context and
   `:min-matches` (see "How Diogenes reads a pattern" and "Lemmata combined
   with other elements").
5. The hand-over to Diorisis, for queries the TLG cannot answer.

## How Diogenes reads a pattern

The following was established by reading `Base.pm`, `Search.pm` and
`UnicodeInput.pm` in the Diogenes server. It corrects three assumptions of the
original design.

* `context` takes the full names `sentence`, `paragraph`, `clause`, `phrase`
  and `level`, or a number of lines (`3 lines`). Any other value is rejected
  with "Illegal value for context". The abbreviations `sent` and `para`, which
  the builder used to send, therefore stopped every search with more than one
  element before any text was read. `clause` and `phrase` are narrower than a
  sentence and are now offered as well.
* `min_matches` defaults to 1, which accepts a passage containing any one of
  the patterns. The builder now sends the number of patterns, so that every
  element must be present.
* Every pattern is converted according to the input encoding before the
  search, and the default encoding is `Unicode`. `UnicodeInput.pm` treats a
  pattern made only of ASCII letters as Latin, so beta code sent to the TLG
  matched nothing. A Greek pattern loses the `|` and the parentheses of an
  alternation in the conversion, and the `BETA code` encoding reads `(` as a
  rough breathing. Only `input_pure` passes a pattern through unchanged, in
  which case it has to be written in the TLG's own encoding.

Words are therefore sent in Greek letters and spelt by Diogenes. A lemma
searched on its own is sent as a list of its forms, each a separate pattern,
with `min_matches` set to 1. The base's morphological search works the same
way.

## Lemmata combined with other elements

`diogenes--search-script` passes the options to Perl through
`diogenes--list->perl`, which writes each string in double quotes. Perl
interpolates `$` and `@` inside double quotes, so a finished regular
expression cannot be passed in this way. The builder instead writes a Perl
program that constructs the patterns itself. Each form is given as a
single-quoted string and converted by `unicode_pattern`, the routine Diogenes
applies to a word typed by the user. The forms of a lemma are then joined into
one alternation, `(?:a|b|...)`. The group is non-capturing so that `Search.pm`
can embed the pattern in the expression it uses for highlighting. The
patterns are assigned to the search object after it has been constructed, with
`input_pure` set so that the constructor leaves them unchanged.

The program is started by the base's `diogenes--do-search`, with
`diogenes--search-script` replaced for the duration of the call, so the results
appear in the usual search buffer. Words and lemmata that must not appear are
combined into the single rejection pattern in the same way.

The generated program was first tested against stub versions of the Diogenes
modules. It compiles, the forms of a lemma are joined, and the characters `$`,
`@`, `\` and `'` in a form reach Perl unchanged. Run on Plato in the TLG, a
query for a form of εἰμί together with τούτων returns passages containing both.

## Order, distance and whole words

Diogenes searches the corpus for the first pattern of its list and cuts the
passage (sentence, clause, phrase or lines) around each match. The passage is
kept if every pattern of the list matches inside it and the rejection pattern
does not. The builder states the whole query in these terms, so that Diogenes
returns only the passages that satisfy it and its count is the number of such
passages.

* The first pattern is the element most likely to be rare, given alone: a
  typed word before a lemma, and a lemma with fewer forms before one with
  more. Only this pattern is searched across the corpus, so the choice
  governs the speed of the search.
* Each element after the first can have a position relative to the first
  element, as in the TLG's proximity search. It may stand on either side of
  the first, after it or before it, within a given number of words or
  anywhere in the passage. The position is asked for when the element is
  added and can be changed with `o`.
* A placed element adds one pattern, for the pair it forms with the first
  element. "X within three words after F" becomes F followed by a lookahead
  for at most two intervening words and X, and "X before F" becomes X followed
  by a lookahead for F, so that Perl never has to look backwards. These
  patterns are tried only on the cut passage, and a pair that crosses the end
  of the sentence does not match.
* Words and the material between them are defined on the corpus's own
  encoding. In the TLG, accents follow their letters and line breaks carry
  citation bytes. A word divided at the end of a line is a hyphen followed by
  those bytes, and counts as one word. The test for the start of a Greek word
  is the one Diogenes applies in `make_loose_greek_pattern`.
* The forms of a lemma must match whole words. A typed word is matched as in
  Diogenes' own search box, inside a longer word unless a leading or trailing
  space marks the start or end of a word.
* An element that must not appear goes into the rejection pattern, as itself
  if it has no position and as its pair with the first element if it has one
  ("not within three words after the first").

If the first element occurs more than once in a passage, the conditions for
two other elements may be satisfied by different occurrences of it.

Diogenes' highlighting is switched off for these searches. It wraps each match
in turn and does not match inside a wrapped word, so a pair pattern could not
match a word already marked by the pattern of its own element. The words are
marked in Emacs instead, in each passage once it has arrived in full. Only the
words that satisfy the query are marked: the occurrence of the first element
from which the others stand as specified, and the nearest such occurrence of
each of the others. At Plato, *Theaetetus* 154b4, the passage contains ἦν
twice, and only the second, which precedes τούτων, is marked. Where Emacs finds
no such set in a passage that Diogenes returned, every occurrence of each
element is marked.

Homographs are not resolved. The interjection ὦ has the same spelling as the
first person singular subjunctive of εἰμί, and only removing that form from
the element, or a search in Diorisis, separates the two.

The patterns were tested in an imitation of Diogenes' loop (`pgrep`, and
`extract_hits` with the plain matching used when highlighting is off) on raw
text written as the TLG writes it, with a stand-in for `unicode_pattern`. On
five passages of the *Euthyphro* and four constructed ones, every query gave
the expected passages: both elements anywhere in the sentence, order alone,
distance of one and of three words, either side, the first element after the
other, an excluded element with a position, and two elements in different
sentences. The stand-in cannot spell a form divided at the end of a line,
which in the search itself is spelt by Diogenes. This version has not yet
been run on the TLG.

## The index route

`Diogenes::Indexed` accepts several word sets, one for each element, together
with `min_matches`. `parse_wcnts` reads from the TLG's word index which works
contain which words, with their counts, and `do_word_search` then skips every
work in which the sets cannot all occur. In a work that remains it reads only
that work's blocks and scans only for the set with the fewest occurrences
there; each hit goes to the same `extract_hits` as in the pattern search, so
the passage is cut out and every pattern of the list must match inside it.
The pattern search, by comparison, reads the whole of the chosen corpus with
the first pattern, which for a lemma is an alternation of several hundred
non-literal patterns that Perl cannot optimise.

The builder therefore searches the TLG by the index when at least two
elements must appear and each of them is a lemma or a whole word, the index
containing words and not the fragments a typed pattern may match. Each
element's word set is the list of word-list entries for its forms, found as
the base's own index search finds them. `Diogenes::Indexed` builds one
pattern for each set in `make_big_regexp`; the program wraps that method and
replaces the pattern of each placed element by its pair with the first
element, and the rejection pattern by the builder's own. There is still one
pattern for each set, so `min_matches`, which also decides which works are
skipped, stays correct. A lemma alone keeps the base's index search, and
every other query, including all queries on the other corpora, keeps the
pattern search.

The patterns of the elements and pairs are spelt with a copy of the search
object blessed as `Diogenes::Search`. For an object of `Diogenes::Indexed`,
`unicode_pattern` returns the key under which a word is looked up in the word
list (its letters in capitals) and not a pattern for the text, and the first
version of the route, which spelt the patterns with the index object, would
have matched almost nothing. A word typed without diacritics is given, as its
word set, every entry of the word list with the same letters.

The route was tested with a substitute for `Diogenes::Indexed` that fills the
word list, builds one pattern per set and spells as the module does for each
kind of object. On the passages of the earlier tests it returned the same
passages as the pattern search for every query, and the first version
returned none. It has not yet been run on the TLG.

## Size of the alternation

Not yet measured. εἰμί has 413 forms in the word list, and a frequent verb may
have more. `pgrep` applies the first pattern to the whole of each file and the
remaining patterns only to the passages found by the first, so the element
with the fewest matches should come first. The builder places words before
lemmata, and lemmata with fewer forms before those with more.

## The search tab

`classicist-search-tab.el` provides a form for the same query, laid out as the
TLG's proximity search, in an Emacs tab of its own. The tab has three windows.
The form is at the top, the results are below it, and on the left a panel
lists the forms the results contain, with their counts.

The form has one row per element. A row is a word (`W`), a lemma (`L`) or, in
Diorisis, a grammatical category without a lemma (`G`), and every row after
the first is joined by *and* or *not*. For each such row the form gives its
position relative to the first element (either side of it, after it or before
it) and the maximum distance in words; an empty distance means anywhere in the
passage. A typed word has two separate settings. The first says where in a
word it may be found: as a whole word (the default), at the start of a
word, at the end of a word, or anywhere in a word. These are Diogenes' own
four cases, which its search box expresses by a space before or after the
word. The second says how its diacritics count: as typed, ignoring accents
while breathings still count, or ignoring all diacritics. Diogenes compares
a word strictly when it has an accent, an iota subscript or a capital,
loosely but with its breathings when it has breathings and nothing else, and
in any accentuation when it has none, so the last two settings send the word
without the marks concerned. The forms of a lemma are
all of its forms, those that match a morphological analysis, or forms chosen
by hand in the base's form-selection buffer. The lemma field completes on the
word list as it is typed, in Greek or beta code and with or without
diacritics, through the candidates of `diogenes-complete.el`.

A row of buttons at the top selects the corpus, one of the TLG, the PHI, the
documentary papyri, the classical and Christian inscriptions, the Coptic
texts, the miscellaneous PHI texts and Diorisis. The kinds of row follow the
corpus. A lemma requires a word list, which the base has for Greek and Latin
only, so the inscriptions, the Coptic texts and the miscellaneous texts take
words alone, and a category alone requires Diorisis. The rows are kept when
the new corpus is in the same language, and each language keeps a query of
its own, so a Greek query is still in place after a search of the PHI.

For the Diogenes corpora the form builds a query of `classicist-query` in a
buffer that is not displayed, and runs it. Whole words, positions, marking and
the choice of authors are therefore those described above. The authors can be
chosen before the search through the base's corpus transient, or the question
can be left until the search. For Diorisis the form builds the elements of
`diorisis--run`. Diorisis places each element relative to the one before it,
whereas the TLG's search places each relative to the first; with two elements
the two are the same, and "before" is expressed by exchanging them. *Not* has
Diorisis' meaning there (a word that is something other than the given one),
and the form does not offer it for Diorisis.

The results of a search are shown in the tab's results window. The tab saves
its window layout when a search starts, and when a results buffer it has not
seen before is displayed, it restores the layout and puts the results in that
window, whichever window the search itself chose. An entry in
`display-buffer-alist` was tried first and was overridden by other rules for
the same buffers. The forms panel counts the marked words of each element
while the passages arrive, at most once a second and only from the point the
previous count reached, so that a search returning tens of thousands of
passages does not recount them; it counts the remainder when the search
ends. Each form is shown with its count and a bar scaled to the most frequent
form of its element. The search always includes every form of a lemma. For a
lemma the panel lists, from the start of the search, every form the search
looks for, that is all the lemma's forms or those that its morphology or a
choice by hand leaves, each at 0; the forms that occur rise to the top as
they are counted, the most frequent first, and the others remain below in the
order of their Greek, without a bar. When the search ends, the forms still at
0 are those that the corpus searched does not contain. While the search runs
and something has been counted, the forms not yet found are folded under one
line that opens them (`classicist-search-tab-panel-unfound`), and the panel is
redrawn only when its counts have changed, when it is on screen, and at most
once a second below a thousand passages, every three seconds below ten
thousand and every five beyond; it is always drawn at the end. Redrawn at
every count, a panel of several hundred forms held Emacs for most of each
second of a large search, and scrolling the results waited for it.
Clearing a form's tick hides, at once and without a new search, each passage
in which every marked word of some element is an unticked form; ticking it
again shows those passages. The panel and the header line of the results give
the number of passages found and the number shown.

While a search runs, the header line of the results gives the time since
it started and the author and work of the latest passage received. Diogenes
does not report which author it is reading, but its results arrive in its
own order, by date or by author number, so the latest passage shows how far
through the corpus the search has got. The line is refreshed once a second,
including the intervals in which Diogenes reads without finding anything.

The form begins with its keys, a line for each kind of action (searching,
moving between the panes, editing the query, the results, the tabs), read
from the tab's keymaps when the form is drawn; `C-c ?` shows or hides them,
and `classicist-search-tab-show-keys` sets whether they are shown at first.
`C-c C-q`, in any of the tab's buffers, quits the tab as a whole: its search
stopped, its buffers and its tab or workspace closed, and the tab left out of
those kept for the next start, after asking where there are results; with a
prefix argument it closes only the tab or workspace and keeps the search.
After a stop the Stop button reads Resume, and `C-c C-g` resumes. The
resumed search keeps what the stopped one found, at the top of its own
results, but for the passages of the author it stopped in: a search cannot
begin within an author, and that author is searched again from its start.
It searches the authors not yet done, the chosen ones or the whole corpus's,
less those whose passages are all there; an author before the stop with no
passage is searched again and finds none again, and for a lemma the index
passes over it. A Diorisis search is not stopped partway, and is not resumed.
Stop (`C-c C-g`, in the form and in the results) ends the search where it is
and keeps what it has found: the process is ended, and its sentinel counts
what has arrived as at the end of any search, so that the forms panel and the
header are complete, the header saying that the search was stopped and at
which author. Clear empties the form; Discard results (`C-c C-u`) stops the search and
empties the results window, the counts of the forms panel and the authors
found, and closes the concordance, leaving the form as it is. A new search in a tab stops the previous one: its process is ended, its
results buffer is removed, and the counting that belonged to it no longer
updates the panel. *Search in new tab* runs the same query in a new tab and
leaves the current one as it is. Several searches can be open in separate
tabs, each named after its query.

Searches saved from the tab are kept with the other saved searches, with the
form's rows, and open in a tab from either opener.

The settings line of the form also gives the order of the results in the TLG,
by the TLG's chronology (Diogenes' default) or by author number, through the
option `tlg_use_chronology`.

The authors searched are shown in the form, each with its own control for
removal, and are chosen in a pane on the right of the tab. Its first view
lists the authors of the corpus, narrowed by a part of the name or number
and, in the TLG, by the TLG's categories of date, genre, place and epithet,
which the base's `diogenes--define-user-corpus` passes to Diogenes'
`select_authors`. Each author can be opened to show its works, and authors
and works are ticked separately. A tick changes the authors of the search
at once, and the form shows the new choice. After a search, the form notes
when the choice differs from the one the results on screen were searched
with, so that it is clear that a new search applies it. A choice can be saved with, or loaded from,
the base's saved corpora. The second view lists the authors and works found
in the results, read from the headers of the passages, with their counts.
Clearing the tick of an author or a work hides its passages without a new
search, and adding authors returns to the first view and searches again with
the enlarged choice.

### Layout and keys

The arrangement of the tab is set by five options. The forms panel stands on
the left, on the right or nowhere (`classicist-search-tab-panel-side`, with
`classicist-search-tab-panel-width`), and the authors pane on the right, on the
left or nowhere until it is called for (`classicist-search-tab-authors-side`,
with `classicist-search-tab-authors-width`). The results stand below the form,
above it or beside it (`classicist-search-tab-results-position`), with a share
of the middle column (`classicist-search-tab-results-share`). Every function
that looks for the results window asks the same option, so the tab behaves in
the same way in any arrangement. The presets builder draws the tab as these
options lay it out.

Every pane is reached from the keyboard, from each of the tab's buffers.
`C-c TAB` and `C-c <backtab>` go round the panes in the order in which they
stand on the screen, and `C-c C-f`, `C-c C-r`, `C-c C-p` and `C-c C-a` go to the
form, the results, the forms panel and the authors pane. In the form,
`C-c C-e` adds a term, `C-c C-d` deletes the row at point and `C-c C-v` chooses
the corpus by completion. Inside a pane, the fields, chips and ticks are
reached and pressed with `TAB`, `S-TAB` and `RET`, as in any widget buffer.
The corpus, the context, the order of results and the matching and
diacritics of a new word start from options of their own
(`classicist-search-tab-default-corpus` and its neighbours). A lemma's field
offers its completions as one types (`classicist-search-tab-auto-complete`).
By default they are shown by the form's own chooser, drawn under the field as
the text of an overlay: the Greek of each lemma in a column that begins under
the field, its beta code after it, the shortest first, matched by the rule of
the suite's lemma prompt, beta code or Greek with the diacritics optional.
The arrow keys or `C-n` and `C-p` move through it, `RET` or `TAB` writes the
lemma into the field in Greek, and a click on a lemma does the same. The form
draws it itself, for three reasons: a completion popup lines up the candidate,
which is the beta code, with what was typed and places anything before it to
the left; a click in Corfu's popup moves the focus to its frame, and Corfu
closes before the click arrives; and it behaves the same in plain Emacs, Doom
and Spacemacs, whatever completes elsewhere. In this mode the form offers no
completion function to other packages, so that a global Corfu or Company
shows nothing beside it. `classicist-search-tab-completion-ui` set to `popup`
uses Corfu or Company instead, and set to `list` Emacs's own list of
completions in a window.

The Greek of the
lemmata, converted from beta code for the 63,718 entries of the word list, is
kept in a file beside the lemma index (`greek-lemmata-unicode.txt` in
`diogenes-complete-cache-directory`), marked with the size and time of the
word list it was made from, and read back in later sessions without any
conversion. It is written only when the conversion is available and produces
Greek, so that beta code is never kept as an answer. The candidates built
from it, with their Greek and their bare letters, are kept in the same way
(`greek-lemmata-candidates.eld`), so that a session reads the list it needs and
only a new word list, or the first session, builds it. A few seconds after
Emacs starts, while it is idle, the list is read into memory
(`diogenes-complete-prepare-at-startup`), and opening a search tab does the
same where start-up did not, so that the first lemma of a session does not
wait for it.

### The concordance

`C-c C-v` in the results of any search shows them as a concordance, one line
to a hit, and the same key returns to the passages. Each line gives the
citation in a margin, the context before the matched words aligned to their
left, the matched words, and the context after them. Line breaks are joined
and words divided at the end of a line are restored. The location is written
as it is cited, the values of the header's location line in order with a full
stop between two numbers, so that a Stephanus reference reads 237c1 and a
Bekker reference 25a20. The concordance reads the `match` property, which both
the suite's marking and the base's own search set, and so serves any search.
In a search tab it occupies the results window and is kept up to date as
passages arrive; passages hidden by the forms panel or the authors pane are
left out. `s` changes the order of the lines, between corpus order and the
alphabetical order of the word after the hit, the word before it, or the form
found. `RET` or a click on a citation opens the passage, and a click on a word
looks it up. The widths of the context and of the margin are
`classicist-search-concordance-context` and `classicist-search-concordance-margin`.

For a search of one element there is a line for every word marked, each with
its own context, so that a passage holding two forms of a lemma gives two
lines, as it gives two occurrences; a word divided at the end of a line, whose
pieces are marked apart, is one occurrence. For a search of several elements
there is a line for each passage, from the first marked word to the last,
which shows the words found together. `G` groups the lines by form, by author
or by work, or not at all: each group under a heading with its count, in the
order of its first line, the lines within it in the order chosen with `s`,
and the forms of a group being those whose folded spelling is the same. `TAB`
or `RET` on a heading folds or unfolds the group, and a folded group stays
folded as new passages arrive.

Under the form's buttons, a line of its own chooses how the results are shown:
`as found`, as Diogenes sent them; their order; their grouping; and whole
passages or a line for each occurrence. An order or a grouping shows the
concordance in the results window, which follows the search as it runs, and
the line always says what is on show. The concordance is also the results in another order. `p` shows its passages
whole, copied from the results with their marks and headers, in its order and
groups: each passage once, or under each form it holds when the lines are
grouped by form. `s` orders by author or by work as well, alphabetically, and
`n` puts the groups largest first. While a search runs, the concordance is
redrawn for new passages at most once a second below a thousand lines, every
three seconds below ten thousand and every five beyond, as the forms panel is;
it is redrawn at once when what is hidden changes, and always at the end.

### Diorisis as a TLG query

A search of Diorisis from the tab is placed as a search of the TLG is. Every
element stands from the first, after it, before it or on either side, within
its distance; in Diorisis' own queries each element stands from the one
before it, and the two readings differ as soon as there are three elements.
The query builder of `diorisis.el` takes `:anchor 'first` on an element for
this, and the relation `precedes` for an element before its anchor.

NOT is read as in the TLG: no such word at that distance in the sentence. The
query builder writes it as a `NOT EXISTS` over the occurrences of the same
sentence, at the element's distance from the first, for an element marked
`:absent`, and such an element is never the anchor of another. Diorisis' own
NOT, a word that is present and is something else, is left to its own
queries.

The authors pane lists Diorisis' authors and works from its catalogue of
texts, narrowed by genre and subgenre, and the authors chosen are sent as
`:authors`, each whole or with its works, which the WHERE clause writes as a
disjunction of author numbers and of author and work numbers together.

### Analyses and homographs in the forms panel

The forms panel can group a lemma's forms by their analyses, by tense, mood,
voice, case, number, person or gender, or by tense and mood, case and number,
or person and number, as `g` in the panel or its grouping chip chooses
(`classicist-search-tab-panel-group` gives the grouping a tab opens with). The
analyses are the parses that Diogenes' word list gives each form, and each
group shows the passages counted for its forms, with its forms listed below
it. A form with several analyses, such as λέγει, active or middle, is counted
under each group to which one of its analyses belongs. Clearing the tick of a
group hides the passages of all its forms.

A form that is also a form of another lemma, as ὦ is a form both of εἰμί and
of the interjection, is marked with ‡ in the panel, and the other lemmata are
named on the line below it. The other lemmata are read from Perseus' analyses
file, through its index, one block of forms sharing their first three letters
at a time, and are kept once read. `u` in the panel, or its button, clears the
ticks of every such form at once.

### History and the tabs kept between sessions

Each tab remembers the searches it has run, with their queries and the time of
each, the newest first; a query searched again moves to the front, and no more
than `classicist-search-tab-history-length` are kept. `C-c C-h` lists them,
`M-p` and `M-n` step through them, and the History button does the same as
`C-c C-h`. A search put back in the form is run again with Search. A query, as
it is remembered, saved or kept, holds the corpus, the context, the count, the
order of results, the authors and the rows of the form.

The search tabs open are kept for the next session, each with its query, its
history and its name, in `classicist-search-tab-file`
(`classicist-search-tab-keep`). The file is written after every search as
well as when Emacs exits, so that a crash loses nothing. The first search tab
of a session offers to reopen the tabs of the last one, or reopens them
without asking, as `classicist-search-tab-restore` says. Each reopens in its
own tab or workspace with its query in the form. The searches are not run
again by themselves, since several Perl searches started at once would be
slow; Search runs a tab's search again.

### Citations and export

A result is cited as the dictionaries cite its text, by the suite's own
abbreviations taken from the LSJ and Lewis & Short: `Pl. Soph. 237c1`. Where
the dictionaries abbreviate the author but not the work, the author's
abbreviation is followed by the work's title, and where they abbreviate
neither, the names are given. The abbreviations are looked up by the TLG's
numbers for the author and the work, which a result's header gives only the
first time an author appears; they are therefore remembered by name as the
headers are read, so that every later passage of the same work has them.
`C-c C-w` in the results, or `w` in the concordance, copies the citation of
the passage at point, and the concordance writes its margin in the same form.

`C-c C-x` in the results, or `x` in the concordance, writes the passages that
are shown to a file in Org, LaTeX or CSV, and opens it. Each passage is given
with its citation, on one line, with its matched words marked; passages hidden
by the forms panel or the authors pane are left out. In Org the citation is
the term of a description list and the matched words are in italics. In LaTeX
the passages are written inside `classicist-search-export-latex-begin` and
`classicist-search-export-latex-end`, each by `classicist-search-export-latex-entry`,
with the matched words in `classicist-search-export-latex-hit` and LaTeX's
special characters escaped; by default these are a `description` environment,
`\item[citation] text` and `\emph`. In CSV each row gives the citation, the
text and the matched words.

### The tab as a unit

The windows of a search tab hold only the tab's own buffers, which are the
form, the results, the forms panel and the authors pane. A buffer opened from the tab,
such as a passage opened from a result, a dictionary entry or a search started
from the menu, is shown elsewhere, and there the suite's window layer arranges
it according to `classicist-window-behaviour` and the reader's own actions,
as it arranges any buffer. Three mechanisms keep the tab intact.

* The tab's windows are softly dedicated to their buffers, so that
  `display-buffer` passes over them. The dedication is soft so that new
  results can still be placed in the results window.
* The window layer consults `classicist-display-redirect-functions` before
  any other rule. While a search tab is on screen, the tab answers for every
  buffer that is not its own, and the answer takes precedence over the
  reader's actions, which describe layout and not a prohibition.
* A tab's own new results are caught as they are displayed, whatever code
  displays them, and placed in its results window: around the run, as the
  overriding action of `display-buffer`, and afterwards, for a display that
  comes later from the search's process, by an entry in
  `display-buffer-alist` that applies only while a tab's search is waiting
  for its results. With frames for new buffers, the results were otherwise
  given a frame of their own, on another desktop under macOS, before the tab
  could take them.
* A buffer that is displayed by code that consults neither, and lands in one
  of the tab's windows, is moved out again after the next redisplay, and the
  window receives its buffer back. A window is recognised as the tab's by the
  buffer it showed before, which needs no marking that a change of tab or
  workspace could lose. Help, completions and similar short-lived buffers are
  exempt.

Where a buffer goes is set by `classicist-search-tab-elsewhere`. By default
it is a frame of its own where new buffers are given frames (`pop-up-frames`,
or `classicist-window-behaviour` set to `frames`), a workspace named
"Reading" where the search itself is in a workspace, and a tab named
"Reading" otherwise. The search itself lives in a tab-bar tab in plain Emacs
and in a workspace where persp-mode or perspective.el is running, as under
Doom and Spacemacs, because a tab-bar tab beside workspaces would cross their
window configurations (`classicist-search-tab-container`). A buffer sent from
the tab records the search it came from; `C-c C-b`, or the link at the start
of its header line, returns to the search at that result.

The transient menu, opened from any of the tab's buffers, is shown along the
bottom of the frame at its full width, through a buffer-local
`transient-display-buffer-action`, so that it covers none of the tab's
windows. Diogenes' warnings, which Perl writes to a buffer that is not
displayed, are counted for each search, and the header line of the results
gives their number with a link to them. Only the lines written since the
search began are counted, and lines that carry no information are left out
(`classicist-search-tab-warnings-ignore`): among them is a line that
`Diogenes::Indexed` prints for debugging on every search through the TLG's
index, the address of an internal list.

In the results of any search, a click on a header opens the passage and a
click on a word of the text looks the word up, in the language of the corpus
searched (`classicist-search-word-lookup`). When the pointer is over a header, the
text of all the lines of its title is underlined, and nothing between them.

The tab is reached from the `diogenes` menu as `st`, at the head of its search
group, or with `M-x classicist-search-tab`.

## Tests

`make ert` runs tests of what the query and the search tab decide without
Diogenes: the folding and matching of words, the words of a passage that the
marking selects, the reading of a result's header, the conversion between a
choice of authors and a corpus, and what a word's settings send to Diogenes.
The passages used are Plato's, as Diogenes printed them in a search for a
form of εἰμί directly before τούτων. `make perl` reads the Perl of
`classicist-query--perl-helpers` out of `classicist-query.el`, decodes it as
the Lisp reader does, and runs it through `test/test.pl` and
`test/test-index.pl`, which imitate Diogenes' search loop on raw text written
in the TLG's encoding, by the pattern route and the index route. Both are part
of `make check`.
