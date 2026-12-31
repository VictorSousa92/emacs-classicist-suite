# Installing, in detail

The short version is in [the README](../README.md#installing); this document
has the rest.

## Use the configuration builder

The configuration is best written by the builder,
[classicist-builder.html][builder], also present in a clone as
`tools/classicist-builder.html`, which opens in any browser.

It asks which Emacs is used, on which operating system, with which features,
and where the files are, and writes a configuration for those answers. Nothing
is uploaded; it is one HTML file without network calls.

It exists because a correct configuration has more parts than it appears to.
The builder knows which of the three distributions takes `:vc`, which a
straight recipe and which a list to be edited. It normalises Windows paths, in
which a backslash typed by hand is dropped by Emacs without warning and gives
an error naming a directory that looks almost right. It puts the settings that
must precede the `use-package` forms before them, and it writes the four extra
settings Windows needs. `make check` compares every symbol it writes with the
source, so it cannot write a name that no longer exists.

The section below for each platform follows, and this document also serves for
diagnosing an installation that does not work. The [README][readme] describes
what the suite does and how it is configured once installed.

## Contents

- [Use the configuration builder](#use-the-configuration-builder)
- [What to run first, whichever Emacs](#what-to-run-first-whichever-emacs)
- [Which Emacs](#which-emacs)
  - [Plain Emacs](#plain-emacs)
  - [Doom](#doom)
  - [Spacemacs](#spacemacs)
- [Linux](#linux)
- [macOS](#macos)
- [Windows](#windows)
  - [1. MSYS2, Emacs, and the tools](#1-msys2-emacs-and-the-tools)
  - [2. Diogenes, and its bundled Perl](#2-diogenes-and-its-bundled-perl)
  - [3. Forward slashes, always](#3-forward-slashes-always)
  - [4. The four settings](#4-the-four-settings)
  - [5. The trap: two homes](#5-the-trap-two-homes)
  - [6. Shortcuts](#6-shortcuts)
  - [7. Speed, and the virus scanner](#7-speed-and-the-virus-scanner)
  - [What the five unknowns turned out to be](#what-the-five-unknowns-turned-out-to-be)
  - [Known limitations](#known-limitations)
- [What a Podman container is good for, and is not](#what-a-podman-container-is-good-for-and-is-not)

All three Emacs distributions have been tried on all three operating systems.

## What to run first, whichever Emacs

```
M-x classicist-check-base      ; are the base's corrections there
M-x classicist-check-features  ; does every awake feature have what it needs
M-x diogenes-browse-tlg        ; does Perl answer
```

The first two answer without touching the corpora. The third is the first
command that runs a subprocess, so a missing Perl shows there.

## Which Emacs

### Plain Emacs

`:vc` in `use-package` needs Emacs 30. On 29, `M-x package-vc-install` and
then a plain `use-package` without `:vc`; on 28, the two repositories are
cloned and loaded with `:load-path`.

### Doom

The block the builder writes is in two parts and names the file each belongs
to. `doom sync -u` follows a change to `packages.el`, and `doom doctor` helps
when something does not load.

A recipe given `:build (:not compile native-compile)` leaves the suite
uncompiled, and Emacs then runs its source, which makes the search tab
noticeably slower. The builder's recipe compiles it.

Doom enables evil unless `:editor evil` is removed from `init.el`, so the
evil key bindings ([The keys, and evil](keys.md#under-evil)) apply here.

### Spacemacs

The builder writes the two recipes as comments, because
`dotspacemacs-additional-packages` is a list to be edited, not a form to be
pasted. They are uncommented into that list.

Spacemacs installs them through Quelpa when it starts, in the background, with
no terminal attached. A recipe must therefore fetch over HTTPS. One with an
SSH address (`git@github.com:…`) makes `git` wait for the key's passphrase,
which nothing can supply, and the installation appears to hang at
"installing package". The builder's recipes use `:fetcher github` with
`:repo`, which fetches over HTTPS. A `:fetcher github` recipe given `:url`
instead of `:repo` has no repository, and Quelpa tries to clone
`https://github.com/nil.git`. For an address of another form,
`:fetcher git` with an `https://` `:url` is the equivalent.

A working copy can be installed with `:fetcher file` and `:path`. Quelpa
builds the package from it once and keeps the result; after a change to the
working copy, the build is renewed by closing Spacemacs and removing both the
installed copy and Quelpa's own:

```
rm -rf ~/.config/spacemacs-emacs/elpa/*/develop/classicist-2*
rm -rf ~/.config/spacemacs-emacs/.cache/quelpa/build/classicist
```

The next start builds the package again from the working copy. Without the
second line, Quelpa can rebuild from its cached files and install the old code
under a new date.

With the Org layer, `C-c l` is `org-store-link`, a command, so the suite's
global lookup keys under it cannot be bound. They are left out with one
message, and `classicist-global-keys` chooses others ([The global
keys](keys.md#the-global-keys)).

Spacemacs asks at its first start for the editing style (vim, emacs or
hybrid), so nothing here assumes one.

## Linux

The simplest case, and the platform on which the suite was developed.

Emacs comes from the distribution's packages or a local build, 30 or later for
`:vc`. `git`, `python3` and `sqlite` are needed, and all three are ordinarily
present.

The scanned dictionaries need `poppler` for pdf-tools or `ghostscript` for
`doc-view`, both available from the package manager.

Nothing else is specific to the platform. Paths are ordinary POSIX paths, `~`
has its usual meaning, and a GUI Emacs started from a desktop launcher
inherits enough environment for `git` and `python3` to be found.

## macOS

As for Linux, with two differences.

Emacs comes from Homebrew (`brew install --cask emacs`), MacPorts, or the
Emacs for Mac OS X builds. A GUI Emacs launched from `/Applications` inherits
almost no shell environment, so where `git` or `python3` are not found,
`exec-path-from-shell` is the usual remedy.

Diogenes installs as an application bundle, and `diogenes-path` is the
`Contents/` directory inside it, not the `.app`:

```elisp
(setq diogenes-path "/Users/name/Downloads/Diogenes.app/Contents/")
```

Several Emacs configurations can share one binary through small wrapper
applications that differ only in `--init-directory`, which keeps plain Emacs,
Doom and Spacemacs side by side. With such a wrapper, the real binary is
inside `YourEmacs.app/Contents/MacOS/`, and that is the path to which
`--debug-init` is passed.

## Windows

The suite works on Windows. It needs more preparation than on Linux or macOS,
and there is one trap unrelated to the suite. What follows was established on
a clean machine with MSYS2's mingw64 Emacs 30.2 and Diogenes from its own
installer.

### 1. MSYS2, Emacs, and the tools

[MSYS2](https://www.msys2.org/) is installed first. The packages are then
installed in the MINGW64 shell, whose prompt reads `MINGW64` (the plain MSYS
shell is the wrong one):

```
pacman -S mingw-w64-x86_64-emacs
pacman -S git
pacman -S mingw-w64-x86_64-python
```

The native MinGW build is the one to use. It understands `C:/` paths, and
unlike the official FSF build it can be given poppler, so pdf-tools can be
built. That decides more than half of the printed dictionaries, nine of which
are scans:

```
pacman -S mingw-w64-ucrt-x86_64-ghostscript      # doc-view
pacman -S mingw-w64-x86_64-poppler               # pdf-tools
```

`git` comes from MSYS2's own `usr/bin`, there being no mingw64 package for it.
That works, but that directory must not be put on Emacs' `exec-path` (step 4).

Some packages have been dropped from the `mingw64` environment in favour of
`ucrt64`. `pacman -Ss NAME` lists the prefixes a package has. ripgrep and fd,
which Doom uses, are `mingw-w64-ucrt-x86_64-*` and work from there, being
standalone binaries.

### 2. Diogenes, and its bundled Perl

[Diogenes][diogenes] is installed with its own Windows installer. It bundles a
Strawberry Portable Perl inside its directory:

```
C:\Program Files (x86)\Diogenes\strawberry\perl\bin\perl.exe
```

That Perl must be used. MSYS2's own Perl has none of Diogenes' modules, and
`diogenes-perl-executable` defaults to `"perl"`, whichever is on `PATH`, which
on Windows is the wrong one or none.

Diogenes' own modules are in `Diogenes/server/` and the CPAN modules it needs
in `Diogenes/dependencies/CPAN/`. Both belong on `PERL5LIB`.

### 3. Forward slashes, always

Emacs reads a string before it sees a file name, and `\P` and `\D` are not
escapes it knows, so it drops the backslashes silently:

```
"c:/Program Files (x86)\Diogenes\dependencies"
    becomes  c:/Program Files (x86)Diogenesependencies
```

and the error names a directory that looks almost right. Every path is
written with forward slashes, UNC shares included (`//host/share/path`, not
`\\host\share\path`). The builder normalises paths; a path typed into an init
file by hand is not normalised.

### 4. The four settings

A GUI Emacs on Windows inherits no shell environment. Nothing is on `PATH`
unless put there, neither Diogenes' Perl nor `git`, which `:vc` runs, and
which then fails as

```
File is missing: Searching for program, No such file or directory, git
```

The builder writes all four settings when its Windows box is ticked. By hand,
they are:

```elisp
(setq diogenes-path "c:/Program Files (x86)/Diogenes/")
(setq diogenes-perl-executable
      "c:/Program Files (x86)/Diogenes/strawberry/perl/bin/perl.exe")
(dolist (d '("c:/Program Files (x86)/Diogenes/strawberry/perl/bin"
             "c:/Program Files (x86)/Diogenes/strawberry/perl/site/bin"
             "c:/Program Files (x86)/Diogenes/strawberry/c/bin"))
  (add-to-list 'exec-path d)
  (setenv "PATH" (concat d ";" (getenv "PATH"))))
(setenv "PERL5LIB"
        (concat "c:/Program Files (x86)/Diogenes/server;"
                "c:/Program Files (x86)/Diogenes/dependencies/CPAN"))
```

All of it goes above the `use-package` forms. `:vc` loads the base while
installing it, before any `:init` has run, and the base signals an error at
load if `diogenes-path` is unset.

`PERL5LIB` is the setting most easily missed. Without it Perl starts, fails to
find `Diogenes/Base.pm`, and the base reports only

```
Perl exited with errors, no data received!
```

which names nothing useful. The real error is shown by

```
perl -e "use Diogenes::Base; print 'ok'"
```

run in a shell with `PERL5LIB` set.

For `git`, `c:/msys64/mingw64/bin` and `c:/msys64/ucrt64/bin` are the
directories to use, or Git for Windows, which puts it on the system `PATH`.
`c:/msys64/usr/bin` must not be added. It holds Cygwin-style binaries that do
not know that `c:` names a drive, and `gpg` given a path from there prefixes
its own POSIX home to it,

```
gpg: keyblock resource '/home/You/c:/Users/You/.config/.../pubring.kbx'
```

after which every signature check fails.

### 5. The trap: two homes

MSYS2's `$HOME` is `C:\msys64\home\YourName`. A native Windows Emacs resolves
`~` to the Windows profile, `C:\Users\YourName`. They are different
directories, and the difference is the largest single source of confusion on
Windows.

Plain Emacs is unaffected, because its init directory is passed explicitly and
its paths are absolute. Doom and Spacemacs compute their directories from `~`,
so an installation under the MSYS2 home is invisible to them. Doom then fails
during start-up and Emacs continues with its defaults, which looks exactly like
a plain Emacs, with no error shown.

Therefore:

- Doom and Spacemacs are cloned under `C:/Users/YourName/.config/`.
- Doom looks for its private configuration at `$DOOMDIR`, then
  `~/.config/doom`, then `~/.doom.d`, and on Windows also
  `AppData/Roaming/.doom.d`. `DOOMDIR` must be set identically for the shell
  and for the shortcut, or the configuration put where Doom already looks.
  Otherwise `doom sync` builds one configuration while Emacs reads another,
  and the mode line reports three modules where twenty-three were configured.
- `doom` itself is not on `PATH`; it is `.config/emacs-doom/bin/doom`.

### 6. Shortcuts

One binary serves three init directories:

```
C:\msys64\mingw64\bin\runemacs.exe --init-directory=C:/Users/YourName/.config/emacs-vanilla
```

`runemacs.exe` is used in place of `emacs.exe` so that no console window
remains. The shortcut's *Start in* field should be the home directory. An
Emacs launched from a directory that no longer exists dies in
`normal-top-level` with `void-variable auto-save-list-file-prefix`, which looks
like a broken installation and is not one.

All three shortcuts can be made at once in PowerShell:

```powershell
$e = "C:\msys64\mingw64\bin\runemacs.exe"
$w = New-Object -ComObject WScript.Shell
foreach ($n in "vanilla","doom","spacemacs") {
  $s = $w.CreateShortcut("$env:USERPROFILE\Desktop\Emacs $n.lnk")
  $s.TargetPath = $e
  $s.Arguments = "--init-directory=C:/Users/YourName/.config/emacs-$n"
  $s.WorkingDirectory = "C:\Users\YourName"
  $s.Save()
}
```

### What the five unknowns turned out to be

This section was once a list of open questions. The answers:

| | |
|---|---|
| Where the bundled Perl is | `Diogenes/strawberry/perl/bin/perl.exe`, with modules in `server/` and `dependencies/CPAN/` |
| Whether Emacs reads SQLite | yes; `(sqlite-available-p)` is `t` on the MSYS2 build, so Diorisis works |
| Whether Perl is found | not without the four settings above; with them, `diogenes-browse-tlg` answers |
| What renders a PDF | Ghostscript is not installed by default and `doc-view` needs it; poppler and pdf-tools can be built under MSYS2, unlike the FSF build |
| The two symlinks in `tools/viewer` | there are none. `serve.py` answers `/trees/NAME.xml` from the directory `--trees` names, and the viewer's own README says that no symlink is needed |

### 7. Speed, and the virus scanner

A corpus search makes thousands of small reads of a large index, the kind of
work a real-time virus scanner slows most. The scanner built into Windows
inspects each read, and on a first search, before anything is in the file
cache, the difference is tens of seconds. It is the largest single cause of
slowness that an installation can remove.

The Diogenes directory and the corpora are excluded from scanning under
Settings, Privacy & security, Windows Security, Virus & threat protection,
*Manage settings*, Exclusions, *Add or remove exclusions*, Add an exclusion,
Folder. The folders to add are:

- the Diogenes installation, `C:\Program Files (x86)\Diogenes`
- the corpora, if they are elsewhere
- the directory holding the scanned dictionaries, which are large PDFs

Or, in an elevated PowerShell:

```powershell
Add-MpPreference -ExclusionPath "C:\Program Files (x86)\Diogenes"
Add-MpPreference -ExclusionPath "D:\DiogenesData"
Get-MpPreference | Select-Object -ExpandProperty ExclusionPath
```

The last line reads back what is excluded, which is worth checking, since the
command fails silently without elevation.

An exclusion stops the scanner from examining files in that folder. That is a
reasonable trade for a directory holding a licensed corpus and a deliberately
installed Perl distribution, and an unwise one for a downloads folder. The
data is excluded, not the places from which files arrive.

Two further points apply before Perl is suspected. Where the corpora are
stored matters much more than which Perl reads them: a network share is slow,
and a drive redirected over RDP is unusable, for the same reason as the
scanner, thousands of small reads. A newer Perl does not help either. The
interpreter has gained little that a corpus search would notice, the cost on
Windows being process creation and file access, not execution, and Diogenes'
bundled CPAN modules were tested against the Strawberry Perl it ships.

A comparison settles it: the same search timed twice, once with the corpora
on a local disk and the folder excluded and once without, before anything else
is changed.

### Known limitations

These are specific to Windows. Morpheus is not among them: it ships no binary
and is built from source on every platform, as the README describes.

- Descriptor limits are lower than on Unix, and a first package
  synchronisation of a large distribution can exhaust them (`Creating process
  pipe, Too many open files`). Restarting resumes it; one distribution is
  synchronised at a time.
- Reading a corpus over a network share is slow, and over a drive redirected by
  RDP it is unusable, the TLG index being thousands of small reads. A
  redirected drive also disappears with the session, so paths that point to
  one fail after a restart. The corpora belong on a local disk.

## What a Podman container is good for, and is not

Podman on Windows runs Linux containers through WSL2, so a container shows
nothing about Windows paths, `system-type`, or where a bundled Perl is.

It answers a different and useful question, whether the suite works on a
clean machine. A Fedora container with Emacs 29, no dotfiles, and the two
packages installed from GitHub would show whether the recipes work and whether
anything depends on a particular configuration.

[builder]: https://victorsousa92.github.io/emacs-classicist-suite/tools/classicist-builder.html
[readme]: ../README.md
[diogenes]: https://d.iogen.es/
