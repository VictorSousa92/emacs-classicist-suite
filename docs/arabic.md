# Greek words in Arabic translation

Many Greek works of philosophy, medicine and science were translated into
Arabic between the eighth and the tenth century. The
[Glossarium Graeco-Arabicum][gga] records, card by card, which Arabic word
stands for which Greek one in about sixty of these translations.
[A Digital Corpus for Graeco-Arabic Studies][dcgas] publishes more than a
hundred of the Arabic texts, and the Greek of some forty. The suite searches the
first and reads the second from copies kept on the computer, and has Lane's
*Arabic-English Lexicon* for the words.

The same file of Arabic texts has some 430 works written in Arabic, from al-Kindī,
al-Fārābī, Avicenna and Averroes to the physicians, the theologians and the Sufis.

## Installing it

The feature is called `arabic`:

```elisp
(setq classicist-features '(texts lexica arabic))
```

The data are fetched once, with Python and a network connection, from the
directory of the suite:

    python3 glossga-index.py
    python3 graeco-arabic-index.py
    python3 lane-index.py
    python3 wiktionary-index.py

The first takes some fifteen minutes, since the server answers in pages of a
hundred pairs, the second some ten, the third one or two, and the last one. Any of
them can be left out. The second file takes about 1.2 GB with all its works, and
while it is made some 350 MB more. `python3 graeco-arabic-index.py --openiti few`
takes the 35 works of the four philosophers alone (160 MB), and `--openiti none` the
translations alone. An interrupted
download continues where it stopped when the command is given again. The results
are `glossga.db` and `graeco-arabic.db` in `~/.local/share/classicist/`, which
every Emacs of the same user reads. Another place can be given to each script as
an argument, and to Emacs in `classicist-glossga-database` and
`classicist-arabic-database`.

Lane's lexicon is a folder, `Lane` in the same place, with the text as XML
(55 MB) and the file `lane.db` (50 MB) made of it. To keep it among other lexica,
the folder is given to the script and to Emacs:

    python3 lane-index.py "/path/to/Lexica/Lane"

```elisp
(setq classicist-lane-directory "/path/to/Lexica/Lane")
```

The Arabic of Wiktionary is a folder as well, `Wiktionary`, with the entries as
they were fetched (70 MB) and the file `wiktionary.db` (20 MB). Its place is given
to `wiktionary-index.py` and set in `classicist-wiktionary-directory` in the same way.

The text of Lane is still being corrected against the print. The option `--fetch` after
the folder fetches it again.

## Asking about a word

| From | Key | What it shows |
|---|---|---|
| an LSJ entry | `a`, or the `[Arabic]` link, with the feature `dictionaries` | the translations of the headword |
| a text in the browser | `C-c C-r` | the translations of the word at point |
| anywhere | `M-x classicist-glossga-lookup`, or `la` in the menu | the translations of a word that is typed |

An inflected form is parsed first, as it is for a dictionary. An Arabic word can
be typed as well, with or without vowel signs, and the Greek words it stands for
are shown. The article and the particles written onto the front of an Arabic
word are disregarded where the word is not found with them.

The results are grouped by translation, the most frequent first, each with the
works it is found in. In the results:

| Key | |
|---|---|
| `TAB` | open or close a translation |
| `a`, `o` | open all, close all |
| `r` | every word of the same Arabic root |
| `c` | the card itself, as a picture in a web browser |
| `s` | another word |
| `l` | back to the previous result |

A word in the results is a button that asks about that word.

## Asking about a passage

`C-u C-c C-r` in the browser shows the cards for the marked region, or for the
lines in the window. It works in the treatises of Aristotle listed in
`classicist-glossga-works`, and only for the cards that give a Bekker page and
line. These cards are a minority, and most belong to a few works, among them the
*Physics*, the *De caelo* and the *Nicomachean Ethics*. A reference in the
results opens the Greek text at its line.

## Reading a translation beside its original

| From | Key | What it shows |
|---|---|---|
| a text in the browser | `C-c C-v` | the Arabic of the passage, to its right |
| anywhere | `ba` in the menu (*Browse Arabic corpora*), or `M-x classicist-arabic-open` | an Arabic text, with its Greek beside it where there is one |

`ba` asks for the corpus first, the parallel Greek-Arabic one or OpenITI, for the
subject in the second, then for the author, the work, and the version where there are several. The Greek is there
for 35 works of the parallel corpus. Its other texts, and those of OpenITI, are
shown alone.

In the texts:

| Key | |
|---|---|
| `o` | the same place in the other text |
| `f` | have the other text move along, or stand |
| `v` | another version beside this one (the *Poetics* has five in Arabic) |
| `n`, `p` | the next division, the one before |
| `j` | a division or a page of an edition, by its name |
| `RET` | the word at point: Arabic in the Glossarium, Greek in the LSJ |
| `L` | the Arabic word at point in Lane |
| `m` | the Arabic word at point, parsed |
| a click | the word clicked: Arabic in Lane, Greek in the LSJ |
| `i` | the edition, the translator and the licence |
| `t` | another text |
| `q` | close this text and go to the other, which takes the room of both |
| `C-c C-q` | close both, the windows going back to what they showed before |

The click is the one set for the browser, in `classicist-browser-mouse-keys`, which
has none at first. With `classicist-arabic-click-dictionary` set to `glossarium`, or
without Lane's lexicon, it looks Arabic up in the Glossarium.

Two texts are kept together by what they have in common. For Aristotle and Galen
that is the chapters, for Alexander of Aphrodisias the pages of Bruns' edition,
for the Hippocratic *Aphorisms* each aphorism. Between two such places the
position is estimated from the length of the text, so that in a long chapter the
sentence sought may be some lines away.

`C-c C-v` in the browser puts the Arabic beside the text of the TLG, and the two
then move together in the same way, whichever of them is being read. When the
Arabic goes past the lines the browser has loaded, the browser loads more.
`C-u C-c C-v` asks which version to show, where there are several.

The Greek of the corpus is usually an older edition than the TLG's (for
Aristotle, Bekker's Oxford edition of 1837), and it lacks the lines by which an
author is cited. Each line in the browser is therefore found in it by its words,
which the two editions share almost entirely. This works for the works whose
Greek the corpus has. The *Sententiae* of Menander are an exception, since the
verses are in another order and differ more.

Two texts side by side are marked `Beside` in the mode line. While the browser
is one of them, `q` and `C-c C-q` do the same in it as in the Arabic. `q` only
puts the browser away, and `C-c C-q` ends it.

`classicist-arabic-follow` sets whether the other text moves along at first,
and `classicist-arabic-show-pages` whether the pages of the editions are shown.

## The works from OpenITI

Some 430 works, about thirty million words, come from [OpenITI][openiti], a corpus
of texts written in the Islamicate world. They are opened with `ba` and searched
with `sA`, as the translations are. Each is under one subject:

| Subject | Works | Words | Among them |
|---|---|---|---|
| Philosophy | 85 | 7.1 million | al-Kindī, al-Fārābī, Avicenna, Averroes, Abū Bakr al-Rāzī, al-ʿĀmirī, al-Tawḥīdī, Miskawayh, the *Epistles* of the Iḫwān al-Ṣafāʾ, al-Ġazālī's logic and *Tahāfut*, Ibn Bāǧǧah, Ibn Ṭufayl, Mullā Ṣadrā |
| Medicine | 29 | 4.2 million | al-Rāzī's *Ḥāwī* and *Manṣūrī*, Avicenna's *Qānūn*, Averroes' *Kulliyyāt*, al-Zahrāwī, Ibn al-Nafīs, Ibn al-Bayṭār, ten commentaries on the Hippocratic *Aphorisms* |
| Sciences | 42 | 4.6 million | Ibn al-Hayṯam's *Optics*, al-Bīrūnī, Abū Maʿšar, al-Ǧāḥiẓ on animals, the geographers |
| Theology | 229 | 10.1 million | al-Ašʿarī, al-Māturīdī, al-Bāqillānī, ʿAbd al-Ǧabbār, Ibn Ḥazm, al-Ġazālī, al-Šahrastānī, Faḫr al-Dīn al-Rāzī, al-Īǧī, Ibn Taymiyyah |
| Sufism and ethics | 41 | 4.6 million | al-Muḥāsibī, al-Ḥakīm al-Tirmiḏī, al-Makkī, al-Qušayrī, al-Rāġib al-Iṣfahānī, al-Ġazālī's *Iḥyāʾ*, Ibn ʿArabī's *Futūḥāt* |
| Sources on the translators | 4 | 0.5 million | Ibn al-Nadīm's *Fihrist*, al-Qifṭī, Ibn Abī Uṣaybiʿah, al-Bayhaqī |

The works were chosen for this purpose, and the limits between subjects are
approximate. Works later than 1300 AH and uncorrected machine readings were left
out, and so were law, hadith, history, commentary on the Quran, grammar and
literature. `openiti-list.tsv` lists every work with its file. Another selection is made
with `tools/openiti-list.py`.

Of the four philosophers who are closest to the translations there are:

| | Works |
|---|---|
| al-Kindī | *On the intellect*, *On sleep and dream* |
| al-Fārābī | *Opinions of the people of the virtuous city*, *Book of letters*, *Enumeration of the sciences*, *Utterances employed in logic*, *On interpretation*, *On the intellect*, *On politics* |
| Avicenna | the *Šifāʾ* (Logic, Physics, Metaphysics, and the *De anima* in Rahman's edition), *Salvation*, *Notes*, the logic of the *Pointers and reminders*, three treatises |
| Averroes | the long commentaries on the *Metaphysics* and the *Posterior Analytics*, eight middle commentaries, the epitome of the *De anima*, the *Incoherence of the incoherence*, the *Decisive treatise*, three short pieces |

`n` and `p` go by the chapters, and `j` takes the name of a chapter or a page
(`p. 22`, or `4, p. 188` where a work has volumes). In the long commentary on the
*Metaphysics* `T. 7` is the seventh text of its book with the commentary on it.

Averroes' middle commentary on the *Parva naturalia*, al-Fārābī on the poets and
Avicenna's *Poetics* are among the texts of the Graeco-Arabic corpus already, and
are not taken twice. A search finds the *De anima* of the *Šifāʾ* twice, in
Rahman's edition and in the Physics, and its *Poetics* also in the Logic.

OpenITI gathers its texts from digital libraries, and the editor is not always
named. `i` in a text says where it is from. The collected treatises of al-Kindī
and several works of al-Fārābī and Avicenna exist there only as uncorrected
machine reading and were left out. The critical notes of the editions are not
included.

## Searching the Arabic

| From | Key | What it searches |
|---|---|---|
| anywhere | `M-x classicist-arabic-search`, or `sA` in the menu | all the Arabic texts (with `C-u`, those of one author, the translations, those of OpenITI or one subject) |
| an Arabic text | `s` | the same, the word at point being offered |

A word is looked for, or several that follow each other. It is typed in Arabic
letters, with or without vowel signs, or in Latin letters, and the prompt then
shows the Arabic. Latin letters are read as by ArabTeX, arabluatex and
arabxetex, or as Romanov's [Arabic betacode][beta] where `classicist-arabic-input`
is `betacode`. The two differ as follows, and share the rest.

| | ArabTeX | Betacode |
|---|---|---|
| ا و ي (long) | `A U I` | `_a _u _i` |
| ح ص ض ط ظ غ | `.h .s .d .t .z .g` | `*h *s *d *t *z *g` |
| ة | `T` | `=t` |
| ى | `Y` | `/a` |
| dagger alif | `_a` | `~a` |

The last column is accepted in both, except for the long vowels and the dagger
alif. The article is written `al-`, and after a particle `wa-l-`, `bi-l-`,
`li-l-`.

By default the vowel signs, the hamza on an alif and the dots of a final ya are
passed over, since about nine words in ten are printed without signs, and
editions differ in the rest. The word is also found with what is written onto
it: *and*, *so*, *with*, *as* or *for*, the article, and a pronoun.

In the results:

| Key | |
|---|---|
| `RET` | open the place, with its Greek beside it |
| `n`, `p` | the next place, the one before |
| `N`, `P` | the next text, the one before |
| `TAB` | all the places of a text, or the first twenty |
| `f` | the word with particles and pronouns, the word alone, or any word that contains it |
| `l` | all forms of its lemma, and again to choose another lemma |
| `r` | all words of its root |
| `e` | count the spelling, or pass over it |
| `a` | one author, the translations, OpenITI or one subject, or all |
| `x` | the word in the Glossarium |
| `L` | the word in Lane |
| `s` | another search |

With the spelling counted, the letters are as typed and a sign that was typed
has to be printed. Signs that were not typed do not matter. From Latin letters
only the doubling sign and the endings in *-n* count, the short vowels serving
to place the hamza.

### Lemmas and roots

`l` finds the forms of a word whatever their letters: the broken plural النفوس
and لأنفسهم under نَفْس, the forms of a verb under its perfect. The word may be
typed in its dictionary form or in any other. Where it can be of several lemmas
the likeliest is taken, the header names it with its English, and a second `l`
offers the others. Vowels that were typed decide between them, so that `nafs` is
taken for نَفْس and `nafas` for نَفَس. In a search for several words, each is
found by its lemma.

`r` finds every word of the root. Typed as letters apart (`n f s`, or ن ف س), a
root is searched for with `r` directly. `f` goes back to the letters of the word.
With `classicist-arabic-search-forms` set to `lemma` or `root`, a search begins
there.

The lemmas come from [Camel Morph MSA][camel] (© 2024 New York University Abu
Dhabi, CC BY 4.0), which `graeco-arabic-index.py` fetches (85 MB) and applies to
each word once. Only the result is kept. The option `--morphology FILE` uses a
copy fetched before, and `--morphology none` leaves the grammar out.

`classicist-arabic-search-forms`, `classicist-arabic-search-shown` and
`classicist-arabic-search-context` set what is found at first, how many places
of a text are shown, and how much of each.

A copy of the texts fetched before this search was added lacks the words it
needs. `python3 graeco-arabic-index.py` makes it again.

### In the search tab

The corpus row of the [search tab](searching.md) has two more corpora once the
Arabic texts are there, *Graeco-Arabic* (the translations) and *OpenITI* (the
works written in Arabic). The terms stay when one is changed for the other. The feature
`arabic` has to be among `classicist-features`.

A row is a word (`W`), a lemma (`L`) or a root (`R`), typed in Arabic or Latin
letters. Lemmas are offered under the field as they are typed. When the search
starts, the field shows in Arabic letters what is searched for. For a word, one
button chooses between the word with its particles and pronouns, the word alone,
and any word that contains it, and another whether the spelling has to be exact.

The texts do not mark sentences reliably, so terms are sought within a number of
words (20 at first) or within a paragraph. A row can be set before, after or near
the first, or excluded, as in the Greek corpora.

The forms panel, the authors, the concordance, citations, export, and stopping and
resuming work as they do for Greek. In the authors pane OpenITI has a
button for each subject, which ticks all its works at once; several can be ticked,
and single authors or works besides. In the concordance the word found stands in
one column, with what comes before it on the right. The forms have no analyses
there.

| In the results | |
|---|---|
| `RET`, or a click on a title | opens the passage, with the Greek beside it where there is one |
| a click on a word | looks it up, as in the texts |
| `n` / `p` | the next or previous word found |
| `m` / `L` | the word at point parsed, or looked up in Lane |
| `C-c C-v` | the concordance |
| `w` / `x` | copies the citation, or exports |

`classicist-arabic-tab-margin` sets how many words are shown on either side of
what was found (15).

## Parsing a word

| From | Key | |
|---|---|---|
| an Arabic text, a search, the Glossarium, Lane | `m` | the word at point |
| anywhere | `M-x classicist-arabic-parse`, or `pa` in the menu | a word that is typed, as for the search |

Each lemma the word can belong to is shown, the commonest first, with its root,
its meaning, and the forms the word can be: what is written before and after it
(والشمس is *and*, *the* and *sun*), gender and number, and the case or mood with the
vowels it would have. A word need not be in the texts.

| Key | |
|---|---|
| `RET`, `L` | the lemma in Lane |
| `x` | in the Glossarium |
| `S` | all its forms in the texts |
| `n`, `p` | the next lemma, the one before |
| `a` | the rare lemmas and the names too |
| `s` | another word |

The parser, Lane, the Glossarium and the LSJ use one window, or one frame where new
buffers get frames, and `q` goes back to what it showed before.

Most words are printed without vowels and have several analyses, and the case is
often not visible in writing. The parser does not read the sentence, so that it
lists what is possible and does not choose. A vowel, a doubling sign or a hamza
that is printed is taken into account. When a word is looked up in Lane, by a click
or a key, its analysis stands over the entry, as over an entry of the LSJ, and the
other lemmas it can belong to are links to theirs
(`classicist-lookup-show-analysis` set to nil leaves it out). The order of the lemmas follows their
frequency in modern Arabic. Energetic forms, and a question asked by a prefixed
*a-*, are given only where the word can be nothing else.

The grammar is that of the lemmas and roots (Camel Morph), and is stored in
`graeco-arabic.db`. A file made by an earlier version has to be made again with
`python3 graeco-arabic-index.py`.

## Lane's lexicon

| From | Key | What it shows |
|---|---|---|
| an Arabic text | `L` | the word at point |
| the results of a search | `L` | the word searched for, or its lemma |
| the Glossarium | `L` | the Arabic of the translation at point |
| anywhere | `M-x classicist-lane-lookup`, or `ln` in the menu | a word that is typed, as for a search, or a root as letters apart (`n f s`) |

Lane arranges words by root. The whole article of the root is shown, with point
at the entry of the word. An inflected word is brought to its lemma first, with
the grammar the search uses, so that لأنفسهم opens the article نفس at نَفْسٌ. A
word without an entry opens the article of its root. Where a word can be of
several lemmas, the others are named at the top as buttons.

### Words the grammar does not know

About one word in a hundred of these texts is unknown to the grammar. Two other
sources then lead to Lane. The English Wiktionary has full conjugations and
plurals, so that a form is brought to its lemma, and the Glossarium
Graeco-Arabicum records the root of most of its words. المتولد leads in this way to
the fifth form of ولد, and السفاد to the article سفد. In a count of the 1,500
commonest unknown words, Lane was reached for 43 in 100 of their occurrences, against
10 before. What the two sources say stands over the entry, in place of the
analysis.

Where Lane has nothing either, the page of the analysis shows the Greek of the
Glossarium and the entry of Wiktionary. This accounts for most of the small words
Lane lacks and for some Greek names and terms. `w` shows the same for any word that
is parsed.

Prefixes and endings are taken off such a word by their letters alone, so that a
wrong entry is possible. Searches and the list of lemmas do not use these sources.

In an article:

| Key | |
|---|---|
| `RET`, or a click | where the link leads, or the entry of the Arabic word at point |
| `TAB`, `S-TAB` | the next link, the one before, with the beginning of the entry it leads to |
| `l`, `r` | back to where a link was followed, and forward again |
| `n`, `p` | the next entry, the one before |
| `N`, `P` | the next root, the one before |
| `j` | an entry of the article, chosen from a list |
| `S` | search the Arabic translations for the headword, by lemma |
| `x` | the headword in the Glossarium |
| `s` | another word |

Lane's references are links: a word after his arrow (↓), after *see* or *voce*,
the number of a verb's form (*see 4*), and the article of another root (*art.*
صعد). Within an article the text stays as it is and point moves to the entry. The
back and forward buttons of a mouse do the same as `l` and `r`, and so do the
arrows in the header line, which also gives the number of the entry and its page.
A reference whose entry could not be identified is not a link, and `RET` on it
looks the word up.

The text is that of the Perseus Digital Library (provided with funding from the
U.S. Department of Education), as [corrected by Naveed ul Islam][lane], under
CC BY-SA 3.0. The entries of Wiktionary (CC BY-SA 4.0) are those extracted by
[kaikki.org][kaikki]. In Lane, a page begins where its number stands in the text. Lane finished the letters up to qāf, and the rest was published
from his notes, in part as a supplement, so that the last articles are short.

## Limits

- A search by lemma finds what a word can be, without regard to its context.
  Printed without vowels, كتب is found under كِتَاب and under كَتَب. Where an
  edition prints a vowel, a doubling sign or a hamza, these are taken into
  account.
- The dictionary behind the lemmas is of modern standard Arabic. It recognises
  98 in 100 of the words of these texts. It lacks many Greek names and some
  technical terms, and its English gives modern senses. A word it does not have
  is searched for by its letters, and the header says so.
- Lane has no entry for some of the commonest small words, among them الذي, التي,
  هو and هي (several fall in articles the supplement never reached). Looking one
  up shows its analysis, with the English of the grammar.
- The text of Lane has misprints of its own, among them headwords with a letter
  misread and some Greek and Hebrew words that were lost. A headword that differs
  from the word sought only in its dots is found.
- A search by letters recognises the particles by their letters, so that a word
  which begins or ends like one can be found as well.
- One file of the corpus (a summary of Galen's *De temperamentis*) is not valid
  XML and is left out, which the script reports.
- Few Arabic words in alif and bāʾ are included. These letters are covered by
  the printed *Greek and Arabic Lexicon* (Leiden, Brill, 1992–).
- The counts are of cards. They do not give the frequency of a translation in
  a text.
- On some cards the Greek word, the Arabic word or the reference has not been
  typed. The picture of the card may have it.

The Glossarium Græco-Arabicum is published by the Berlin-Brandenburg Academy of
Sciences and Humanities under [CC BY 4.0][cc]. The texts of the Digital Corpus
for Graeco-Arabic Studies are under [CC BY-SA 4.0][sa], a few under CC BY 4.0.
The releases of OpenITI are under [CC BY-NC-SA 4.0][nc], which excludes commercial
use, and a file made with them is under the same terms. The suite does not include
the data of any of them.

[gga]: https://glossga.bbaw.de
[kaikki]: https://kaikki.org/dictionary/Arabic/
[lane]: https://github.com/naveedulislam/lan
[camel]: https://github.com/CAMeL-Lab/camel_morph
[beta]: https://github.com/PerseusDL/ArabicBetacode
[dcgas]: https://www.graeco-arabic-studies.org
[openiti]: https://github.com/OpenITI
[nc]: https://creativecommons.org/licenses/by-nc-sa/4.0/
[sa]: https://creativecommons.org/licenses/by-sa/4.0/
[cc]: https://creativecommons.org/licenses/by/4.0/
