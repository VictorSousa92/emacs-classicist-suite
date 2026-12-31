# The Diorisis corpus and the treebank

### The Diorisis corpus

Ten million lemmatised words of Greek, with their own database and no need for
Diogenes data. `sD` searches by lemma; `bD` reads a text.

The search is by lemma, form, morphology, date range and genre, and by
combinations of them, such as this lemma as a perfect participle in prose of
the second century AD. The results are a list of hits that can be paged
through, opened at the passage, or counted. `d` gives the distribution by text
per ten thousand words, since raw counts reflect the length of a text more
than the use of the word.

Two words within *n* words, or within *n* nodes of the dependency tree, can
both be asked for. The search tab offers the Diorisis corpus beside Diogenes'
corpora ([The search tab](searching.md#the-search-tab)).

### Treebank annotation

With `treebank` awake and Diorisis beside it, a sentence can be annotated as a
dependency tree and exported as ALDT or CoNLL-U. `sa` searches the trees
already made.

The tree is also drawn in Emacs, as SVG. An SVG image cannot use Emacs' faces,
so its Greek font has to be named by family, not inherited; a drawing whose
Greek shows as boxes while the buffer's Greek is correct has this cause.
`treebank-svg-greek-fonts` is the order tried (New Athena Unicode, then Brill,
then GFS Porson), and all of them are offered to fontconfig at once, which
knows better than Emacs which are installed. A Greek font set in the Emacs
configuration is preferred to any of them, and `treebank-svg-greek-font`
forces one.

`tools/viewer` serves the tree to Arethusa in a browser through `serve.py`,
which answers the tree by URL, accepts a write back, and binds to 127.0.0.1.
Its own README explains why `python3 -m http.server` no longer suffices.
