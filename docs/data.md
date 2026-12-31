# Where the data comes from

Everything named here can be downloaded free of charge, and none of it ships
with the suite. The corpora Diogenes reads are licensed separately and are
Diogenes' concern; what follows is what the other features need.

### Corpora

| | |
|---|---|
| Diorisis Ancient Greek Corpus | <https://doi.org/10.6084/m9.figshare.6187256>, ten million lemmatised words, Vatri and McGillivray's own release. `tools/diorisis-index.py` turns its XML into the database `diorisis-database` names |
| Diorisis as DuckDB | <https://zenodo.org/records/11261146>, Bilby's compilation of the same corpus, and the input to the merge described below |
| First Thousand Years of Greek | <https://github.com/opengreekandlatin/First1KGreek> |
| Perseus Greek | <https://github.com/PerseusDL/canonical-greekLit> |
| Perseus Latin | <https://github.com/PerseusDL/canonical-latinLit> |

The last three are TEI and are what `tei-directory` expects;
`tools/tei-index.py` builds the index through which the browser reads them.

### Two Diorisis databases, and why

The corpus is published as XML and as a DuckDB compilation, and they hold
different things. The suite's database, built from the XML by
`tools/diorisis-index.py`, has the citation, which makes a hit a passage that
can be opened. Bilby's has the morphology divided into a column per category,
and two things nothing else here carries, the dialect (Attic, Epic, Ionic) and
the prosody (proclitic, enclitic). It has no citation: its `location` is the
place of composition, and its word table has sentence and word identifiers and
nothing of the form `1.19.5`.

    python3 tools/diorisis-merge-duckdb.py DIORISIS.DUCKDB DIORISIS.DB

carries Bilby's columns onto the suite's database. The suite's database is the
base and Bilby's supplies the additions, not the reverse, since a hit must
remain a passage, which is the reason for doing any of this in an editor.

The pairing is positional, and checked. Both releases were made from the same
TEI, and the arithmetic confirms it: their word rows less their punctuation
rows give the corpus's published count exactly. Tokens are therefore paired
sentence by sentence in document order, and then verified, since positional
pairing is only as good as its check. For each sentence the counts must
agree, and each pair's forms must agree as skeletons, the Greek letters with
the diacritics and breathings removed. A sentence that fails is skipped and
counted; a text that mostly fails is skipped whole and named. Lacking the
dialect for one text is a small loss. Attaching the wrong analysis to the
right citation would be worse than either database alone, and could not be
seen.

`diorisis-merged-database` is set to the result, and `diorisis-use-merged`
searches the extra columns. Neither is required: the plain database is the
whole corpus and answers every search described in [The Diorisis
corpus](diorisis.md#the-diorisis-corpus).

### Dictionaries

The LSJ and Lewis & Short come with Diogenes. The others are digitisations by
other people, and the source decides how much work they need.

Already TEI, and built directly:

- The DGE, <https://github.com/dge-csic/xdge_xml>, the CSIC's own XML, one
  file per volume, 112 MB in all. `classicist-dge-source-file` takes a file, a
  directory or a list.
- Gaffiot, <https://digital-gaffiot.sourceforge.net/>, which needs no
  conversion but is proofread only as far as F, some 28,000 entries.

Databases, which have to be converted to TEI first:

- Pape, Gaffiot and Georges, the FDB databases published by the Institut für
  Klassische Philologie at Zürich,
  <https://www.iaka.uzh.ch/de/klph/it/mls.html>. They need more work than the
  TEI above, and the Gaffiot among them is complete from A to Z.
- Bailly, built from the GoldenDict version at
  <https://chaerephon.e-monsite.com/pages/litterature/grec-ancien/bailly2020.html>.

Scans, for the page lookups, are supplied by the reader; none is shipped. The
copy matters, because the page is found from the PDF's own bookmarks and each
edition is bookmarked differently. The copies these lookups were written
against:

| | Copy | How its pages are found |
|---|---|---|
| OLD | [the first edition at the Internet Archive][old] | the PDF outline, whose bookmarks are the printed running heads. The upstream Diogenes build tools rely on this, and that copy carries them |
| TLL | [the open-access fascicles from the BAdW][tll] | the same, one file per fascicle |
| Montanari | | an interval per page, `288: άραιρη- – Άραυάκαι`, some pages a single word. OCR'd, so accents cannot be trusted and comparison ignores them |
| BDAG | 4th ed., [Isidore's Calibre library][bdag] | an interval, `2: ἀβροχία - ἀγαθός`; the openings of letters and long entries carry one word. Clean accented Greek, so compared strictly |
| CGL | | one guide word per page, `3: άγακτίμενος`, numbered sequentially, and which word it is depends on the parity of that number: an even number gives the page's first headword and an odd one its last, except the first odd bookmark of a letter, which opens the letter |
| Georges | 1913, [zeno.org][georges] | one bookmark per page naming every entry on it, `Bd1_Sp0005-0006_a-3_abacinus_abactio_…`, some 43,000 pairs of headword and page |
| Bailly | the typeset *Bailly 2020 – Hugo Chávez*, [Gérard Gréco][bailly] | its bookmarks name a word somewhere on the page, not its bounds, so the index comes from the running heads instead, read from the text layer |
| Passow | the four half-volumes at the MDZ: [1.1][pa1], [1.2][pa2], [2.1][pa3], [2.2][pa4] | as for Montanari, from the bookmarks |
| TGL | Estienne's five tomes at the MDZ: [I][tgl1], [II][tgl2], [III][tgl3], [IIII][tgl4], [V][tgl5] | its bookmarks are the least reliable of any here, so the page is reconstructed from the column numbers instead; a folio prints two columns, so `left-column = 2 × page + b` |

Each regular expression is an ordinary option, so a copy bookmarked
differently can be read by adjusting one: group 1 is the first headword and
group 2 the last, and for the CGL group 1 is the number and group 2 the word.
`M-x diogenes-montanari-show-bookmarks` and its equivalents print what the
package can read from a PDF, which shows quickly whether a copy will work at
all.

Passow and the TGL need one volume per subdirectory, each holding the PDF and,
for the TGL, the OCR text that the column reconstruction reads; the MDZ
download provides both. The identifiers above are the ones tested here. The
MDZ holds more than one digitisation of the TGL, and the page reconstruction
was written against these.

These are scans of old printed books, with dropped letters, misread
diacritics, columns out of order and wrong bookmarks, so a lookup lands on the
right page more often than on the right column.

### Annotation

- Arethusa, <https://github.com/alpheios-project/arethusa/>, the tree editor
  to which `tools/viewer` serves a sentence.
- The Ancient Greek and Latin Dependency Treebank is the format the treebank
  feature reads and writes.

### The programs underneath

- Diogenes, <https://d.iogen.es/>, with its source at
  <https://github.com/pjheslin/diogenes>.
- `diogenes.el`, <https://github.com/nitardus/diogenes.el>.
- Morpheus, <https://github.com/VictorSousa92/morpheus>, distributed as source
  and [built locally](dictionaries.md#morpheus-for-the-forms-neither-table-names).
- phi-notes, <https://github.com/brunocbr/phi-notes>.

[bdag]: https://isidore.co/CalibreLibrary/Bauer,%20Walter/A%20Greek-English%20Lexicon%20of%20the%20New%20Testament%20and%20Other%20Early%20Christian%20Literature%20(BDAG%204th%20ed%20(10226)/
[georges]: http://www.zeno.org/Georges-1913
[bailly]: http://gerardgreco.free.fr/spip.php?article24&lang=fr
[old]: https://archive.org/details/oxford-latin-dictionary
[tll]: https://thesaurus.badw.de/tll-digital/tll-open-access.html
[pa1]: https://www.digitale-sammlungen.de/en/view/bsb10808500
[pa2]: https://www.digitale-sammlungen.de/en/view/bsb10808501
[pa3]: https://www.digitale-sammlungen.de/en/view/bsb10808502
[pa4]: https://www.digitale-sammlungen.de/en/view/bsb10808503
[tgl1]: https://www.digitale-sammlungen.de/en/view/bsb11202465
[tgl2]: https://www.digitale-sammlungen.de/en/view/bsb11202466
[tgl3]: https://www.digitale-sammlungen.de/en/view/bsb11912165
[tgl4]: https://www.digitale-sammlungen.de/en/view/bsb11912166
[tgl5]: https://www.digitale-sammlungen.de/en/view/bsb11202469
