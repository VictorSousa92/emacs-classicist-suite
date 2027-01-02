# Choosing what is awake

The suite is one package of twelve features, and the configuration names those
that are wanted:

```elisp
(setq classicist-features '(texts lexica))
```

The default is what Diogenes itself does, so an installation that sets nothing
further has a browser and a dictionary and nothing else. The nine features
added by the suite are enabled one at a time.

A feature that is asleep is still present. Every file is loaded, but a feature
not named installs no keys, adds no menu entry and offers nothing. The menu is
therefore as small as the configuration, and enabling a feature means adding
one symbol to the list, with nothing to install.

| Feature | What it wakes |
|---|---|
| `texts` | browsing and searching Diogenes' own corpora, the search tab included |
| `lexica` | the LSJ and Lewis & Short, the parse, every attested form |
| `lemmata` | completing a lemma prompt on the word list, 63,718 Greek lemmata with their frequencies, matched by beta code or by Greek with the diacritics optional |
| `dictionaries` | the printed ones; which of them is set by `classicist-declared-dictionaries` |
| `diorisis` | searching the Diorisis corpus of lemmatised Greek |
| `treebank` | annotating one of its sentences as a dependency tree |
| `tei-corpora` | the CSEL, the Patrologia Latina, Corpus Corporum, anything published as TEI XML |
| `books` | a work opened at one of its books, *Theta* for `1045b27`. The corpora do not know books; the text carries their titles, and the suite reads them |
| `notes` | the org commands: a note on a passage, and what has been said about the lines on screen |
| `phi-notes` | the same three functions in [phi-notes][phi], with markdown, a frontmatter and wikilinks. An alternative to `notes`, not an addition |
| `arabic` | what the mediaeval Arabic translators put for a Greek word, from the Glossarium Graeco-Arabicum, the Arabic translations read beside the Greek, works of Arabic philosophy, medicine and theology, and Lane's lexicon ([its page](arabic.md)) |
| `windows` | the suite placing buffers, instead of leaving that to the existing arrangement |

### Four need another

Eight of the twelve stand alone. Four do not:

- `treebank` needs `diorisis`. It annotates that corpus's sentences, reads its
  file, and puts its keys in its results buffer.
- `dictionaries` needs `lexica`, since the printed dictionaries are reached
  from the banner at the head of an LSJ or Lewis & Short entry.
- `notes` needs `texts` or `tei-corpora`. A note concerns a passage, and either
  browser will do.
- `phi-notes` needs the same, for the same reason, and the phi-notes package
  itself, which is separate and installed on its own.

<!-- -->

    M-x classicist-check-features

reports a feature that lacks what it needs, so that a key which does nothing
has a stated cause.

### Corpora outside Diogenes

`diorisis` and `tei-corpora` read their own files and need nothing from the
CD-ROMs, so

```elisp
(setq classicist-features '(diorisis tei-corpora))
```

with no `diogenes-path` at all is a working configuration, giving a lemma
search over ten million words of Greek and a reader for the TEI editions,
without a TLG licence.

[phi]: https://github.com/brunocbr/phi-notes
