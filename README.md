# Groundwork

A checklist that makes a new Mac ready for code. Open it, look at what it found, untick what
you want left alone and press **View plan**. The plan starts with a summary: how many of the
remaining checks are selected, where they run, whether administrator rights are needed and what
is left for you to do. Every change follows in full: as you, as administrator in Groundwork's own
terminal, in your terminal, or by your hand in System Settings. You can select and copy each
command. Opening the plan, copying from it and **Cancel** change nothing: nothing runs until you
press **Run**.

In English, Russian and Ukrainian, following the Mac's language. Requires macOS 14 or later.

## What it checks

**Speed**
- Code, caches, agents' folders, editors' and browsers' profiles are kept out of Spotlight
  (its Privacy list). Spotlight stops reindexing every file a build, a package manager or an
  agent writes.
- Caches that come back by themselves (package managers, toolchains, simulators, DerivedData,
  local models) are kept out of Time Machine. Code stays in backups.
- Your terminal and your editor are on the Developer Tools list, so programs a build makes skip
  the malware scan before they first run. macOS lets only you turn this on: Groundwork opens
  the place and you mark it done.

**macOS for code**: every file extension shown, hidden files shown in Finder, path and
status bars, Finder searching the current folder, no `.DS_Store` on network and USB drives,
fast key repeat, no smart quotes, dashes or autocorrect, expanded save and print dialogs,
new documents saved on the Mac, screenshots in `~/Pictures/Screenshots`.

**Tools**: the Command Line Tools, Homebrew, and your list of formulae and casks (Settings).
A tool installed another way (mise, cargo, uv) counts as installed. Touch ID for `sudo` (the
line of `/etc/pam.d/sudo_local` that macOS keeps through updates), on a Mac with Touch ID.

**Terminal and editor**: choose the terminal you work in (Terminal, iTerm2, Ghostty, WezTerm,
kitty, Alacritty, agterm) and your editor (VS Code, Cursor, Windsurf, Zed, Sublime Text,
BBEdit, Nova, Xcode, Emacs, or Neovim, Vim, Helix, micro, nano in the terminal). One not yet
installed is installed with Homebrew. Steps that ask questions open in the chosen terminal;
git's `core.editor` and `$EDITOR` in your shell's startup file (zsh, bash or fish) open the
editor; Finder opens code files (JSON, YAML, Markdown, Python, shell, Swift, JavaScript and
others) in it.

**Git, SSH and dotfiles**: your name and email in git, `init.defaultBranch=main`,
`push.autoSetupRemote`, `fetch.prune`, `.DS_Store` in git's global ignore file, an SSH key or
an SSH agent (1Password, Secretive), GitHub CLI signed in, and your dotfiles repository cloned
to `~/.dotfiles` with its install script run.

Any check can be unticked: it stays out of the plan, now and in every later run, and still counts
as remaining. **View plan** beside a check shows the plan of that check alone.

## How fixes run

A check can have steps in several of these places, so the numbers in the summary overlap.

- As you: `defaults`, `git config`, `tmutil addexclusion`, a line added to a file.
- As administrator, once, in Groundwork's own small terminal: `sudo` asks for Touch ID or your
  password there, and you see every line. Today that is adding folders to Spotlight's Privacy
  list and Touch ID for `sudo`. On macOS 26 even root needs Full Disk Access for that list, and only a program
  Groundwork starts itself has Groundwork's (macOS's administrator prompt doesn't), so
  Groundwork asks for **Full Disk Access** first: a panel beside System Settings shows how to
  drag it into the list. The check itself only asks Spotlight (`mdfind -onlyin`) whether it
  holds files in each folder.
- In your terminal, for steps that ask questions: the Homebrew installer, `brew install`,
  `ssh-keygen`, `gh auth login`, your dotfiles' install script. An installer there may ask for your
  password by itself. agterm gets a session named Groundwork.
- By your hand, where macOS lets only you decide: Groundwork opens Developer Tools in System
  Settings, the same panel shows your terminal and editor to drag in, and you mark it done.

## Command line

```sh
groundwork --check   # the report; changes nothing (Homebrew links the command)
/Applications/Groundwork.app/Contents/MacOS/Groundwork --check
```

Settings live in `~/.config/groundwork/config.json` (`GROUNDWORK_CONFIG` points elsewhere).

## Install

```sh
brew install --cask bobuk-io/tap/groundwork
```

Or download the ZIP from [Releases](https://github.com/bobuk-io/groundwork/releases) and move
Groundwork.app to `/Applications`. It is signed with a Developer ID and notarized. Update with
`brew upgrade`, or by replacing the app. To remove it, delete the app and
`~/.config/groundwork`; nothing it changed on the Mac is undone.

## Build

```sh
swift build
swift test
Scripts/package_app.sh            # build/Groundwork.app
```

`--demo` opens the window on a made-up Mac, for screenshots (`--demo --show plan`, `terminal`,
`settings` or `guide` opens that part too, and `--snapshot <folder>` saves every window as PNG and quits); `BOBUKKIT_LANGUAGE=ru` (or `uk`,
`en`) picks one language. `Scripts/release/localize.py` writes the English strings from the code and
checks the Russian and Ukrainian ones.

### BobukKit

Shared UI and the release kit come from [BobukKit](https://github.com/bobuk-io/BobukKit), a public
SwiftPM dependency on its `main` branch. The tracked `Package.resolved` pins one exact revision for
both the Swift package and the release scripts (`Scripts/release/` and the kit's entry points in
`Scripts/`). No GitHub account or sibling checkout is needed.

```sh
Scripts/check.sh --locked              # swift build, swift test and the kit's tests at the pinned revision
Scripts/check.sh                       # new cycle: pin the kit's current main, sync the scripts, same checks
Scripts/update_bobukkit.sh --check     # read-only: lock, source, checkout and managed scripts
Scripts/release/test_spm_consumer.sh   # offline contract test, under a minute
Scripts/release/verify_spm_build.sh    # clean builds, all tests and a universal bundle; several minutes
```

Use `--locked` to repeat checks: reviews, packaging and releases build only the committed revision.
A new cycle that moves the pin needs a new commit with `Package.resolved` and `Scripts/` together,
after the checks pass.

The component catalog and the recipes of the pinned revision are in `.build/checkouts/BobukKit/`
(`README.md`, `AGENTS.md`, `COOKBOOK.md`) after `Scripts/check.sh --locked` or
`swift package resolve`. Read them before adding windows, panels or controls. Never edit that
checkout or the managed scripts: change shared code in the BobukKit repository, then start a new
cycle here. For errors, see "Recovery" in [Scripts/release/README.md](Scripts/release/README.md).

## License

0BSD, see [LICENSE](LICENSE). The adapted release scripts keep their MIT license; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
