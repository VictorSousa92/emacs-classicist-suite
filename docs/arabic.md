# Greek words in Arabic translation

Many Greek works of philosophy, medicine and science were translated into
Arabic between the eighth and the tenth century. The
[Glossarium Graeco-Arabicum][gga] records, card by card, which Arabic word
stands for which Greek one in about sixty of these translations. The suite
searches a copy of it kept on the computer.

## Installing it

The feature is called `arabic`:

```elisp
(setq classicist-features '(texts lexica arabic))
```

The data are fetched once, with Python and a network connection, from the
directory of the suite:

    python3 glossga-index.py

This takes some ten to fifteen minutes, since the server answers in pages of a
hundred pairs. An interrupted download continues where it stopped when the
command is given again. The result is one file,
`~/.local/share/classicist/glossga.db`, which every Emacs of the same user
reads. Another place can be given to the script as an argument and to Emacs in
`classicist-glossga-database`.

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

## Limits

- Few Arabic words in alif and bāʾ are included. These letters are covered by
  the printed *Greek and Arabic Lexicon* (Leiden, Brill, 1992–).
- The counts are of cards. They do not give the frequency of a translation in
  a text.
- On some cards the Greek word, the Arabic word or the reference has not been
  typed. The picture of the card may have it.

The Glossarium Græco-Arabicum is published by the Berlin-Brandenburg Academy of
Sciences and Humanities under [CC BY 4.0][cc]. The suite does not include its
data.

[gga]: https://glossga.bbaw.de
[cc]: https://creativecommons.org/licenses/by/4.0/
