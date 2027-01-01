# The keys, and evil

## The list of keys

    M-x diogenes-cheatsheet

shows the keys in a floating panel that closes at the next keystroke. It is
read from the live keymaps, so it lists what the installation has, the
configured dictionaries included and nothing that would decline. The current
buffer's keys come first, then the other buffers', then the commands that
open one. On a terminal frame, which has no child frames, it uses an ordinary
help window.

The command can be bound in the lookup buffers:

```elisp
(with-eval-after-load 'classicist-lookup
  (keymap-set classicist-lookup-mode-map "?" #'diogenes-cheatsheet))
```

## The search tab's keys

The form of a search tab lists its keys at its top (`C-c ?` hides them).
Those that move between the panes, `C-c ?` and `C-c C-q` work in every buffer
of the tab.

    C-c C-c   search                    C-c C-g   stop, or resume
    C-c C-u   discard the results       C-c C-k   clear the form
    C-c TAB   the next pane             C-c C-f   the form
    C-c C-r   the results               C-c C-p   the forms panel
    C-c C-a   the authors pane          C-c C-e   add a term
    C-c C-d   delete a row              C-c C-v   the corpus (in the form)
    C-c C-s   save the search           C-c C-l   load one
    C-c C-t   search in a new tab       C-c C-n   a new tab
    C-c C-h   the history               C-c C-o   what a term looks for
    C-c C-q   quit the tab

In the results, `C-c C-v` shows the concordance, `C-c C-w` copies a citation,
`C-c C-x` exports and `C-c C-b` returns to the form. The concordance's own
keys are `s` (order), `G` (group), `n` (groups by size), `p` (whole passages),
`TAB` (fold a group), `w` (cite), `x` (export) and `RET` (open).

## The global keys

The lookup keys are global, `C-c l l` for the word at point and its
neighbours under `C-c l`, and `classicist-global-keys` chooses them. A key
whose prefix is already a command (under Spacemacs with Org, `C-c l` is
`org-store-link`) is left out, the others are bound, and one message names
the keys left out. Under Spacemacs the lookups are also under the leader, at
`SPC o l`.

## Choosing with the mouse

The choices of the suite's prompts (an author, a work, a corpus, a lemma) can
be clicked. Under Vertico, its mouse support is turned on for the prompt and
off again after it, unless it was on already; with Emacs's own completion,
the list of choices is shown from the start. A prompt is the suite's when the
command that opened it is named `classicist-`, `diogenes-`, `tei-`,
`diorisis-` or `treebank-`, or the buffer it was opened from has a mode named
so; other prompts are left as they are. `classicist-clickable-choices` set to
nil turns this off.

## Under evil

With evil (as in Doom and Spacemacs), the single-letter dictionary keys
collide with evil's normal state. `diogenes-evil.el` binds them where they do
not, and is loaded when evil is present.
