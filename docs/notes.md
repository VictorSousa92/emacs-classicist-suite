# Notes joined to passages

### Notes joined to passages

There are two note systems, and they are alternatives, since a reader keeps
one Zettelkasten. `notes` wakes the org commands, `phi-notes` the markdown
ones.

In org, `diogenes-org-note` writes a note about the passage in hand and
`diogenes-org-notes` shows what has been said about these lines. A note
carries an org link back, so the passage and the note each lead to the other.

[phi-notes][phi] serves a Zettelkasten that is already in markdown, with a
YAML-like frontmatter and `[[0002]]` wikilinks. Five commands work from a
browser buffer:

| | |
|---|---|
| `C-c n n` | a note on the passage in hand |
| `C-c n l` | list the notes on this work, those on the lines shown first, and open one |
| `C-c n w` | the work's own note |
| `C-c n i` | write the index of this work into that note |
| `C-c n s` | show it beside the text, and hide it again |

`C-c n n` asks for a title and for tags, each with a default. The reference,
the section and the line are taken from the browser, and `C-u C-c n n` asks for
them as well. In the list, a bullet marks the notes on the lines shown, and
each note has its id, so that several on one passage can be told apart.

A note is written as one of phi-notes' own, in its `tlg-text` type, with the
citation already in the fields:

    ---
    title: "A.R. 1.23-1.24"
    id:    0002
    ref_tlg: 0001:001
    section: 1
    line:    23-24
    tags: #π #A.R. #Arg. #tlg0001.001
    ...

    △[[0001]]

so that everything in phi-notes reads it without knowing of this suite:
`phi-backlinks`, `helm-phi-find`, the tag search, the wikilinks. Its `ref_tlg`
spelling is kept exactly, and the other corpora follow the pattern through
`classicist-phi-ref-fields`. A note on a Latin text has `ref_phi`, in a copy of
the type that the suite adds to `phi-note-types`. Notes in org are read and
written in the same way, with `classicist-phi-note-type` set to
`classicist-org-text`.

The work's note is the index. `0001` above is a note for the *Argonautica* as
a whole, made without asking at the first note on a passage of it, and every
passage note links to it as its parent, so `phi-backlinks`
on it lists everything said about that text. `C-c n i` also writes the list
into it, ordered by citation:

    <!-- classicist:index -->
    - [[0003]] 1.1
    - [[0004]] 1.5-1.6
    - [[0002]] 1.23-1.24
    <!-- /classicist:index -->

Only what lies between those markers is replaced, and only when both are
found. A note without them gets no index and no complaint, and `C-c n i`
offers to add them instead of guessing where in a reader's prose an index
belongs. The index is written on request and not by a save hook, by design: a
hook that rewrites a buffer while it is being edited is better enabled once
the writing has proved reliable.

`C-c n s` puts that note in a side window on a chosen edge, and a second press
hides it. The buffer is left untouched either way, so nothing is asked about
saving.

All of this is configurable. `M-x customize-group classicist-phi-notes` lists
every option, each with its reasoning in its docstring.

With `window-purpose` loaded, `classicist-phi-purpose` alone decides where a
note goes. Purpose advises `display-buffer` and answers before any action of
the suite's is consulted, so neither the behaviour, nor a preset, nor
`classicist-phi-display-action` is reached. A note it does not know is filed
under `general` and shown in the window that was being read, which is why
notes are given a purpose of their own.

A wikilink in one of the suite's notes is followed by the suite, not by
phi-notes, as `classicist-phi-own-buttons` sets. phi-notes' own action for a
`[[0002]]` ends `(if phi-sidebar-persistent-window (delete-other-windows))`,
which suits a sidebar that stays with one note filling the space beside it,
and also closes the browser with everything else. Setting the option to nil
keeps phi-notes' arrangement. Either way only notes carrying one of the
reference fields are affected, so a Zettelkasten of notes on other subjects
behaves as before.

[phi]: https://github.com/brunocbr/phi-notes
