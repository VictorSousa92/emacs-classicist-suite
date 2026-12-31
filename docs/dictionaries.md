# Looking a word up

### Looking a word up

There are four commands. Parsing first suits text being read; looking up
directly suits a lemma already known.

| Command | Does |
|---|---|
| `classicist-parse-and-lookup-greek` | analyse an inflected form, then look its lemma up |
| `classicist-parse-and-lookup-latin` | the same, for Latin |
| `classicist-lookup-greek` | the LSJ, by headword |
| `classicist-lookup-latin` | Lewis & Short, by headword |

Greek input may be in Unicode or in beta code. Everything is converted to beta
code internally, so beta code is occasionally the more reliable of the two.
Where there is no exact match the nearest entry is shown, and a message says
so.

`C-c C-o` (`classicist-lookup-in-dictionary`) does the same with the
dictionary asked for instead of assumed: for a word the default dictionary
does not carry, for a sense Bailly gives and the LSJ does not, or for a Greek
word read in German. The word at point is parsed first, so an inflected form
still reaches its lemma; with a prefix argument, the word is asked for. Every
registered dictionary of the language is offered, configured or not, so this
is also the way to a dictionary whose paths are not set, and it then names
what to set.

### Looking a word up from anywhere

A Greek or Latin word may appear in notes, in a LaTeX file, in a mail.
`C-c l l` looks it up and guesses the language, `C-c l g` forces Greek,
`C-c l a` Latin, `C-c l d` asks which dictionary, and `C-M-click` is the
gesture. Under evil these work in every state; in Doom and Spacemacs they are
also on the leader, under `SPC o l`.

`classicist-global-keys` set to nil binds none of them, these keys being under
`C-c`, which belongs to the user. A key whose prefix is already a command is
left out, with one message ([The global keys](keys.md#the-global-keys)).

### In a lookup buffer

The entry is formatted from its TEI XML, its citations can be clicked, and
every dictionary is reachable from every entry by its key or its link.

| Key | Latin | Key | Greek |
|---|---|---|---|
| `o` | OLD | `m` | Montanari |
| `t` | TLL | `c` | CGL |
| `g` | Gaffiot (entry, or the page past F) | `b` | BDAG |
| `G` | Georges | `d` | DGE (α to ἐπ) |
| `l` | Lewis & Short, the way back | `p` | Passow |
| | | `t` | TGL |
| | | `B` | Bailly |
| | | `P` | Pape |
| | | `l` | LSJ, the way back |

`C-c C-n` and `C-c C-p` move between entries, and `q` quits. A key acts on the
entry containing the cursor, determined anew at each key press. Inside a
dictionary's own entry its link becomes the way back, and where that
dictionary also has a scan, `[PDF]` is added, so that `B` inside a Bailly
entry opens the word in the printed edition.

All of these are set by `classicist-lookup-keys` and
`classicist-lookup-dictionary-keys`, so any of them can be moved, and nil
unbinds one.

### The printed dictionaries

There are twelve, of two kinds.

Five come as entries, from TEI XML: Bailly, Georges, Gaffiot, the DGE and
Pape. They behave like the LSJ, with a formatted entry, citations that can be
clicked, and keys to every other dictionary. Some need a single conversion
from their source file, which the corresponding `-source-file` option names.

> The DGE needs New Athena Unicode for some glyphs. It sets epigraphic
> letterforms in the private-use area, which by definition no other font can
> supply: twenty-two characters in all, shown as boxes without that font.
> Fifteen occur only in quoted text; seven occur in lemmata, in thirty-eight
> entries.
>
> With [New Athena Unicode][nau] installed, Emacs is given that font for the
> private-use area alone, the block from `E000` to `F8FF`:
>
> ```elisp
> (set-fontset-font t '(#xE000 . #xF8FF) "New Athena Unicode" nil 'prepend)
> ```
>
> Since it covers only that range, the font chosen for Greek keeps the rest of
> the entry. `prepend` puts it before anything already set for those
> characters.
>
> Looking a word up works regardless, and needs no font. Those seven are known
> by their epichoric value through `diogenes-dge-epichoric-substitutions`, each
> confirmed by the DGE's own `xml:id`, which spells the character out:
> `διαιτατ<E1B4>ρ` is normalised to `διαιτατερ`. The lemma is therefore keyed
> correctly whether or not the glyph can be seen. The font is for reading the
> entry, not for finding it.

The others come as pages, from scans: the OLD, the TLL, Montanari, the CGL,
BDAG, Passow and the TGL, and the printed Gaffiot, Georges and Bailly. These
open a PDF at the page on which the headword stands, found through a prebuilt
index where one exists.

Which of them appear is governed by `classicist-declared-dictionaries`, not by
whether the files are present, so that a key names what to configure instead
of doing nothing. With no dictionary paths set, the suite offers what the base
does: the LSJ, Lewis & Short, the morphology and the corpora, with no line of
links and no keys that lead nowhere.

`diogenes-old-pdf-viewer` chooses the viewer: `pdf-tools`, the built-in
`doc-view`, or [EMuReader][emureader], which renders with MuPDF. Its default,
`auto`, chooses pdf-tools where it is installed and `doc-view` otherwise. The
scans were OCR'd to varying standards and their bookmarks are not always
reliable, so a lookup lands on the right page more often than on the right
column.

> EMuReader needs version 0.4.0 or later. It was called the Emacs Reader until
> that release, which renamed every symbol from `reader-` to `emureader-` and
> kept no obsolete aliases, so no version answers to both, and the suite uses
> the new names. On 0.3 each of them is a void function. The repository moved
> with the name, to [codeberg.org/MonadicSheep/emureader][emureader]. The
> option's value remains `emacs-reader`, the word a reader who set it will
> have used.
>
> One function is not available with it: the reverse lookup `L`, which reads
> the word under point from the PDF's text layer. EMuReader renders pages as
> images and exposes no text, so `L` needs pdf-tools. The forward lookups,
> landing on the right page, work with every viewer.

### When an analysis is wrong

Diogenes' morphology is a batch run of Morpheus over word lists harvested from
the corpora it indexes. That makes it accurate but incomplete, and the gaps are
of four kinds, each with its own remedy.

| The form | What happens | What to set |
|---|---|---|
| is spelled in a way the file does not use | the variants machinery resolves it | nothing; `classicist-latin-try-spelling-variants` governs it |
| has no analysis, and its headword is known | the headword is recorded | `classicist-latin-extra-lemmata`, `classicist-greek-extra-lemmata` |
| has no analysis, and no headword is to be named | Morpheus is asked | `classicist-morpheus-directory` |
| is analysed wrongly | the correct analysis is recorded | `classicist-latin-analysis-corrections`, `classicist-greek-analysis-corrections` |

Both languages have both tables. The Greek data is wrong more often than the
Latin, since Morpheus knows less Greek and the LSJ keys some headwords
differently from the form Morpheus gives, so a reader who has established what
a form is can record it.

#### Forms with no analysis: `extra-lemmata`

An alist of form and headword, consulted only when the analyses file has
nothing at all, so that it adds and never overrides:

```elisp
(setq classicist-latin-extra-lemmata
      '(("valde"      . "validus")     ; the adverb, and its comparison:
        ("valdius"    . "validus")     ;   Morpheus' stems carry `valde'
        ("valdissime" . "validus")     ;   without `valdius' or `valdissime'
        ("gnaviter"   . "naviter")     ; the older spelling
        ("illidant"   . "illido")))    ; its other fourteen forms are there

(setq classicist-greek-extra-lemmata
      '(("οὑτοσί" . "οὗτος")           ; deictic
        ("ταὐτόν"  . "αὐτός")))         ; crasis
```

The value is a headword, not a file offset, so an entry survives a rebuild of
the Perseus data. Matching ignores case and the spelling conventions, so one
Latin entry answers for `ualdissime` as well as `valdissime`. Greek entries are
compared as the rest of the Greek lookup compares them, so an unaccented entry
answers for the accented form.

Deictic and crasis forms are the main use of the Greek table, and gaps in the
harvested word lists the main use of the Latin one. The gaps are not random.
`illidant` is the present subjunctive of `illido`, whose fourteen other forms
are all present; it parsed as nothing and fell through to a search for itself,
which found `illico`. The `valde` family is another kind of gap, Morpheus'
stems carrying the adverb without its comparative and superlative, so those
three entries are useful even where Morpheus is built.

#### Analyses that are wrong: `analysis-corrections`

Keyed by the form, with three keys:

```elisp
(setq classicist-latin-analysis-corrections
      '(("superstite" :lemma "superstes")))   ; Morpheus says `super-sto'

(setq classicist-greek-analysis-corrections
      '(("ᾖ" :info "pres subj act 3rd sg")))
```

`:info` replaces the morphology and `:lemma` the headword (the dictionary
entry the keys open follows the corrected lemma), and `:add` shows further
readings beside the file's own. For Latin, `:info` also takes an alist of old
and new, for a form with several analyses of which one is wrong.

By default a corrected analysis is marked ` [corr.]`, so that the display
never differs silently from the shipped data.
`classicist-latin-mark-corrections` turns the mark off.

#### Morpheus, for the forms neither table names

Morpheus generates paradigms from stems instead of harvesting a corpus, so it
knows forms no text happened to use. It is distributed as source only and has
to be built.

[This fork][morpheus] has the more complete stems and is the one the suite was
tested against:

```sh
git clone https://github.com/VictorSousa92/morpheus
cd morpheus/src && make CC="gcc -std=gnu17 -fpermissive" && make install
cd ../stemlib/Latin && env PATH="$PWD/../../bin:$PATH" MORPHLIB="$PWD/.." make
```

Then:

```elisp
(setq classicist-morpheus-directory "/path/to/morpheus")
```

- It is consulted only after the shipped analyses and the `extra-lemmata`
  table have both failed, so leaving it unset changes nothing.
- The directory must hold `bin/cruncher` and `stemlib/`; one without them
  counts as unset.
- `classicist-morpheus-timeout` (10 seconds) limits the wait.
- A lemma Morpheus returns is resolved against the dictionary's own keys,
  since Morpheus has no notion of file offsets. If it is found, the entry is
  shown as usual; if not, the morphology is still shown, with the caveat that
  the headword is a guess.

Nothing here requires that particular build, and any Morpheus laid out the same
way is run the same way. Another build must, however, print the `<NL>…</NL>`
output the parser reads, and spell its lemmata as Lewis & Short keys them.

The [org-branch README][orgreadme] works through all four cases with more
examples.

[nau]: https://classicalstudies.org/publications-and-research/about-new-athena-unicode
[emureader]: https://codeberg.org/MonadicSheep/emureader
[orgreadme]: https://github.com/VictorSousa92/diogenes.el/tree/org-integration
[morpheus]: https://github.com/VictorSousa92/morpheus
