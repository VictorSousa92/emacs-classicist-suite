# Where the windows go

A preset is a window arrangement kept in a file that is loaded when wanted,
instead of in the init file. Four are shipped, `defer`, `reuse`, `split` and
`frames`, and the builder's second tab writes others, with a simulator that
shows what each does to a frame before it is chosen.

    (setq diogenes-preset "split")

A note opened from a passage, from the index or from the list goes through the
same machinery, under the role `notes`. By default it appears below the text
it concerns, the passage above and the note beneath, both on screen at once,
which is `classicist-phi-display-action`:

```elisp
(setq classicist-phi-display-action
      '((display-buffer-below-selected) (window-height . 0.4)))
```

Set to nil, a note is placed by the behaviour and the preset like any other
buffer. That is the more consistent arrangement and in practice the less
convenient one: under `reuse`, a note then takes the window from which it was
asked for, which is the browser showing the passage the note concerns.

`classicist-display-actions` is consulted first, and so overrides it:

```elisp
(add-to-list 'classicist-display-actions
             '(notes . ((display-buffer-in-side-window)
                        (side . right) (window-width . 0.3))))
```

The work note shown by `C-c n s` is outside this machinery by design. A
sidebar is placed on an edge and is expected to stay there, not to be placed
by a rule.

The search tab arranges its own windows, in a tab or a workspace of its own
(`classicist-search-tab-container`). What it opens, a passage or an entry, goes
by default to a frame of its own where new buffers are given frames, to a
workspace named Reading where the tab is in a workspace, and otherwise to a tab
named Reading (`classicist-search-tab-elsewhere`). Its layout and its look are
set in the search tab section of the builder's second tab ([The search
tab](searching.md#the-search-tab)).
