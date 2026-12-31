# Developing

    make check

runs the gates, in this order:

| Gate | What it checks |
|---|---|
| `base` | names the copy of the base the checks are run against, the first of Doom's or straight's clones that exists |
| `autoloads` | every autoload cookie stands on a definition, or on a form that needs nothing from its own file |
| `compile` | the per-file compile ratchet |
| `declare` | every `declare-function` against the definition it names |
| `duplicates` | nothing is defined in more than one file |
| `builder` | every symbol the configuration builder writes is defined |
| `sql`, `pairing` | the SQL of `diorisis.el`, extracted from the file and run against a forty-sentence fixture, and the pairing of the two Diorisis databases |
| `ert` | the ERT tests, loading the newer of a source file and its compiled file |
| `perl` | the query's Perl, by both of its routes |

Each gate exists because something passed the others. The compile ratchet
works per file and records the number of warnings each file is allowed, so a
new warning fails the check while the existing ones need not all be fixed
before any change. The SQL is extracted from `diorisis.el` itself, not copied,
because a copy drifts. The builder check reads every symbol the configuration
generator writes and looks for its definition, because a generator that writes
a name which no longer exists produces a configuration that fails at load
without indicating where the name came from. The autoload check exists because
an autoloaded form runs before its file has loaded, so a form that calls into
that file fails, and a form guarded against failing does nothing without
saying so. `ert` prefers the newer of a source file and its compiled file,
because a compiled file left behind by an interrupted build is otherwise
loaded in place of the newer source, and the tests then test old code.

Six files here are derived from Michael Neidhart's. Nothing of his is
vendored: `diogenes.el` is a dependency, installed separately, and this suite
requires six of its files at load. What follows concerns only what was done to
the six copies.

### Two were modified in place

| This file | From | His definitions kept | New here |
|---|---|---|---|
| `classicist.el` | `diogenes.el` | 43 | 10 |
| `classicist-browser.el` | `diogenes-browser.el` | 22 | 41 |

`classicist.el` is his transient menu, extended so that other files can add to
it. His `diogenes` prefix became `classicist-define-menu`, which builds the
menu from the features that are awake and then runs
`classicist-menu-defined-hook`; that hook is how `diorisis.el` and
`tei-browser.el` add their own entries without knowing about each other. The
rest of what is new is the override machinery, `classicist-install-overrides`
and the functions beside it, which point his commands to this suite's versions
where a feature is awake and leave them alone where it is not.

`classicist-browser.el` keeps his Perl conversation and his page-turning, and
adds most of what a reader uses directly: a word looked up from a click, a
citation followed, hyphenation joined across a line break and restored on
leaving, a header line, `goto-passage`, and the per-buffer state his version
kept in global variables. Forty-one new definitions against twenty-two of his
measure that: the file keeps his design and carries much more.

### One became four

`diogenes-perseus.el` was 4,173 lines doing four jobs. It is now four files
that depend on each other in one direction, with three `declare-function`s
back for what the dispatcher needs at a key press:

    variants -> lexicon -> lookup -> morphology

| This file | Lines | What it does |
|---|---|---|
| `classicist-variants.el` | 578 | spellings a dictionary file does not use |
| `classicist-lexicon.el` | 406 | reading a dictionary file |
| `classicist-lookup.el` | 1,363 | the buffer an entry is shown in |
| `classicist-morphology.el` | 1,650 | the morphological analysis |

The division was made where the dependencies already ran one way. Reading a
file knows nothing of the buffer it will be shown in, and the buffer knows
nothing of how a form was analysed. The one place that needed a link back is
the dispatcher. `RET` on a word has to decide between a citation, a dictionary
link and a form, and that decision needs all four files, so the dispatcher
declares what it calls instead of the files requiring each other in a circle.

### Nothing of his was removed

Where a name changed, the old one still works.
`diogenes-browser-compat.el`, `diogenes-lisp-utils-compat.el`,
`classicist-windows-compat.el` and `classicist-obsolete.el` hold obsolete
aliases, so configuration written for `diogenes.el` continues to load and a
reader's old key bindings keep working. Some of his definitions moved to a
different file in the division without changing name.

Each of the six carries his copyright in its header beside any later one.

[`diogenes-roam`][roam] files a passage note under its author and its work and
keeps an index of them, with the branch `classicist-roam` for the version that
works with this suite. It needs org-roam, which is why it is separate. It is
not required, and is used where present.

[roam]: https://github.com/VictorSousa92/diogenes-roam/tree/classicist-roam
