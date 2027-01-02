# Tools for reading Greek and Latin in Emacs

The suite browses and searches the TLG and the PHI, looks a word up in a dozen
dictionaries and parses it, reads the Perseus editions as TEI, searches ten
million lemmatised words of Greek, annotates a sentence as a dependency tree,
and keeps notes joined to the passages they concern, all within Emacs.

Installing on Windows is described in [the Windows section of the
installation guide][windows], which is worth reading first: most of what goes
wrong there fails without an error that names the cause.

## What it adds

The suite has twelve features, and the configuration names those that are
wanted ([Modularity](docs/modularity.md)). The default is the two that match
what `diogenes.el` itself does.

| | |
|---|---|
| Diogenes' corpora | browsing and searching the TLG, the PHI, the papyri and the inscriptions, in a [search tab](docs/searching.md#the-search-tab) whose results can be reordered, grouped and shown as a concordance while the search runs, and with [queries of several terms](docs/searching.md#the-terms) |
| The LSJ and Lewis & Short | a word looked up, parsed, and every form in which it is attested |
| Lemma completion | a lemma prompt completing on the word list (63,718 Greek lemmata with their frequencies), matched by beta code or by Greek with the diacritics optional |
| The printed dictionaries | Bailly, the OLD, the TLL, Montanari, the DGE, the Cambridge, BDAG, Passow, the TGL, Gaffiot, Georges, Pape |
| The Diorisis corpus | ten million lemmatised words of Greek, searched by lemma, form, morphology and date |
| Treebank annotation | a sentence as a dependency tree, as ALDT or CoNLL-U |
| Editions as TEI | Perseus, the First Thousand Years of Greek, the CSEL |
| Books by their own names | a work opened at one of its books by the letter a classicist uses (*Theta*, for `1045b27`). The corpora do not know books; the text carries their titles, and the suite reads them |
| Notes in org | a note on the passage in hand, and what has been said about these lines |
| Notes in phi-notes | the same three functions in Bruno Conte's `phi-notes` instead, with markdown, a YAML-like frontmatter and wikilinks. It is an alternative to the org notes, since a reader keeps one Zettelkasten, and needs that package, which is separate |
| Greek words in Arabic translation | what the mediaeval Arabic translators put for a Greek word, and the cards for the lines on the screen, from the [Glossarium Graeco-Arabicum](docs/arabic.md); and the Arabic translations themselves, read beside the Greek and searched |
| Windows and frames | where a buffer is displayed, and whether a perspective claims it |

Two of these need no Diogenes data. Diorisis and the TEI editions read their
own files, so an installation without the CD-ROMs can set two paths and have a
Greek corpus search and a reader for the editions.

## Requirements

- Emacs 28.1 or later for the code, and 30 or later for installing with
  `use-package`'s `:vc`, which the builder writes by default.
- A working Diogenes installation, from [d.iogen.es][diogenes]. The corpora
  themselves (TLG, PHI, DDP) are licensed separately and are not needed for the
  Diorisis or TEI features.
- `diogenes.el`, from the branch described under
  [Installing](#the-base-wants-its-corrections).
- SQLite, built into Emacs 29 and later, for Diorisis. `(sqlite-available-p)`
  says whether it is present.
- Python 3 on `PATH`, for reading TEI.
- A font with polytonic Greek. Beta code is ASCII and always renders, but the
  corpus text, the dictionary entries and the lemma prompts are accented Greek,
  which a font without polytonic coverage shows as empty boxes. [New Athena
  Unicode][nau], Brill and GFS Porson have it. The font for the Greek script is
  set in Emacs, not by this package:

      (set-fontset-font t 'greek "New Athena Unicode")

  The DGE needs New Athena Unicode in particular. It sets epigraphic
  letterforms in the private-use area, which by definition no other font can
  supply; looking a word up works without it ([The printed
  dictionaries](docs/dictionaries.md#the-printed-dictionaries)).
- Optionally, Ghostscript or poppler for the scanned dictionaries, and
  [Morpheus][morpheus] for a parser beyond the shipped word lists. Morpheus is
  distributed as source only and has to be built
  ([Morpheus](docs/dictionaries.md#morpheus-for-the-forms-neither-table-names)).

## Tested on

Three Emacs distributions on three operating systems:

| | plain Emacs | Doom | Spacemacs |
|---|---|---|---|
| Linux | yes | yes | yes |
| macOS (Sequoia) | yes | yes | yes |
| Windows (MSYS2) | yes | yes | yes |

The tests used Emacs 30 throughout. Earlier versions should run the code (the
package declares 28.1), but `use-package`'s `:vc`, which the builder writes,
needs 30.

Windows needs four settings that no other platform does, and has one trap
unrelated to this suite; [the installation guide][installing] describes both.

## Installing

The configuration is best written by the configuration builder, [published
here][builder] and also present in a clone as `tools/classicist-builder.html`,
which opens in any browser.

It asks which Emacs is used, on which operating system, with which features,
and where the files are, and writes a configuration for those answers.
Nothing is uploaded: it is one HTML file without network calls, which is also
why it works offline from a clone.

Writing the block by hand is possible but error-prone. Of the three
distributions, one takes `:vc`, one a straight recipe and one a list to be
edited; some settings must come before the `use-package` forms; and Windows
needs four more that no other platform does.

### The base wants its corrections

The suite relies on corrections to `diogenes.el` that are not yet in the
original, several of which it cannot do without. Until they are merged, the
base is installed from [`VictorSousa92/diogenes.el`][fork], branch
`classicist-base`.

Some are plain defects, such as a function called under a name it does not
have, or a format string given two arguments for one field. Others are
extension points: the Perl variables and include flags moved into the Perl
interface, the word lists given a file of their own, and a way for a caller to
place its own buffer. The suite inherits those files and calls into them, so
it cannot work without them.

    M-x classicist-check-base

reports whether an installation will do. It probes the corrections whose
absence fails quietly, where the wrong answer looks like no answer, and does
not rely on a version number. For the same reason no count of corrections is
given here: the branch grows as defects are found, and a figure in a README
would go out of date while the probe does not.

Everything in that branch is a fix or an extension point, not a rewrite, and
the intention is that it becomes unnecessary.

### Then read the installation guide

[The installation guide][installing] has the rest: what to run first under any
Emacs, the notes for each distribution, and a section each for Linux, macOS
and Windows.

> On Windows, [the Windows section][windows] should be read first. Three of the
> problems it records took an evening each to find, and none of them fails in a
> way that points to its cause. A backslash in a path is dropped silently, and
> the error names a directory that looks almost right. MSYS2's `$HOME` is not
> the Windows home, so Doom and Spacemacs look where nothing is, fail during
> start-up, and leave what appears to be a plain Emacs with no error shown. And
> a search that takes thirty seconds is usually the virus scanner examining the
> index, not Emacs.
>
> Windows also needs MSYS2 with its native `mingw64` Emacs, `git` and Python,
> and four settings for the Perl that Diogenes bundles and for a GUI Emacs that
> inherits no shell environment. The builder writes those four when its Windows
> box is ticked.

## The documentation

| | |
|---|---|
| [Choosing what is awake](docs/modularity.md) | which of the twelve features are wanted, and what each needs in turn |
| [Searching the corpora](docs/searching.md) | the search tab, its queries of several terms and its concordance, and what a result does |
| [Reading a text](docs/reading.md) | the browser, `C-c C-c` on anything, the TEI editions |
| [Looking a word up](docs/dictionaries.md) | the dictionaries, the scans, and what to do when an analysis is wrong |
| [The Diorisis corpus and the treebank](docs/diorisis.md) | ten million parsed words, and a sentence as a tree |
| [Greek words in Arabic translation](docs/arabic.md) | the Glossarium Graeco-Arabicum, the Arabic translations read beside the Greek, works of Arabic philosophy, medicine and theology, and Lane's lexicon |
| [Notes joined to passages](docs/notes.md) | org-roam or phi-notes, filed by author and work |
| [The keys, and evil](docs/keys.md) | the list of keys, the search tab's keys, the global keys, choosing with the mouse, and evil |
| [Where the windows go](docs/windows.md) | behaviours, presets, and the configuration builder |
| [Where the data comes from](docs/data.md) | every corpus, dictionary and scan, and where to obtain it |
| [Developing](docs/developing.md) | the gates, the base's corrections, the files that are Neidhart's |

The same pages are published as [the wiki][wiki], generated from `docs/` by
`tools/publish-wiki.sh`, so the two cannot disagree. Changes belong in
`docs/`. A wiki edited by hand loses its edits at the next publication, and
since a wiki is a repository of its own, a change made there could never be in
the same commit as the code it describes.

## Licence and credits

GPL-3.0-or-later, as for `diogenes.el`.

- Peter Heslin, for [Diogenes][diogenes]: the databases, the Perl, the
  morphology, and thirty years of work on them.
- Michael Neidhart, for [diogenes.el][base], the Emacs interface this suite is
  built on and extends, and the author of the files named in
  [Developing](docs/developing.md).
- The Diorisis Ancient Greek Corpus (Vatri and McGillivray), the Perseus
  Digital Library, the First Thousand Years of Greek project, and the Ancient
  Greek and Latin Dependency Treebank, whose data the corresponding features
  read.
- The scanned and encoded dictionaries are the work of their own editors and
  digitisers; this suite only opens them.


[diogenes]: https://d.iogen.es/
[base]: https://github.com/nitardus/diogenes.el
[fork]: https://github.com/VictorSousa92/diogenes.el/tree/classicist-base
[nau]: https://classicalstudies.org/publications-and-research/about-new-athena-unicode
[morpheus]: https://github.com/VictorSousa92/morpheus
[installing]: docs/installing.md
[wiki]: https://github.com/VictorSousa92/emacs-classicist-suite/wiki
[windows]: docs/installing.md#windows
[builder]: https://victorsousa92.github.io/emacs-classicist-suite/tools/classicist-builder.html
