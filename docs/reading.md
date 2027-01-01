# Reading a text

### Reading a text

In a browser buffer, `n` and `p` turn the page, `RET` follows a citation, and a
click looks a word up. A word hyphenated across a line break is joined for a
lookup and divided again on leaving.

With the `books` feature awake, a work can be opened at one of its books,
*Theta* for 1045b27. This works in two ways, and not for every work. Aristotle's
book titles are printed in the text and are found by reading it; Plato's are
not, so the *Republic*, the *Laws* and the *Letters* are declared explicitly.
Other authors have not been tried, and a work for which nothing is found gives
no book, never a wrong one.

With `olivetti-mode` on in the browser, the text is widened until its longest
line is whole, whatever width olivetti is set to. The lines are measured in the
font they are shown in. The text is never wider than the window, and a width
set by hand in a browser (`olivetti-set-width`) is kept. Setting
`classicist-browser-fit-lines` to nil leaves the width to olivetti.

### `C-c C-c`, or `RET`, on anything

The command moves through a text, and its action depends on what is under
the cursor:

| Under the cursor | What happens |
|---|---|
| a citation | opens that passage in the browser |
| a dictionary link, such as `[OLD]` or `[TGL]` | opens that dictionary at this entry's page |
| a Greek or Latin word | parses it and shows its entry |
| an English gloss in an LSJ entry | nothing, which avoids a spurious parse |

The language is decided in that order. A word tagged Latin or Greek in the XML
is parsed as such; otherwise a word in Greek script is Greek; otherwise the
entry's own language is used. The third rule is what makes a Latin word inside
a Lewis & Short entry work, since the body Latin there is untagged.

The third rule has a cost. An English word in a Lewis & Short entry is
untagged as well, so `C-c C-c` on one gives a spurious Latin entry. An LSJ
entry does not have this problem, since untagged words in Latin script are
treated there as glosses and left alone.

The command also asks whether to open the result in the same window. Either
way a new buffer is used, so the entry it was called from remains available.

### Editions as TEI

`bt` browses editions outside Diogenes: Perseus, the First Thousand Years of
Greek, the CSEL. With `tei-directory` pointing to a tree of TEI files, it
lists the corpora, then the works, then the versions of a work. Reading is
done by `tei-read.py`, which needs Python on `PATH`.

Citations in a dictionary entry can open here as well as in Diogenes' own
corpora; `classicist-lookup-open-greek-with` sets the order in which the three
are tried.
