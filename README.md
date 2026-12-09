# Groundwork

A checklist that makes a new Mac ready for code. Open it, look at what it found, press **Fix**
on what you want, or **Fix all**. Nothing changes until you press a key, and each key says
which commands it runs.

Requires macOS 14 or later.

## What it checks

**Speed**
- Code, caches, agents' folders, editors' and browsers' profiles are kept out of Spotlight
  (its Privacy list). Spotlight stops reindexing every file a build, a package manager or an
  agent writes.
- Caches that come back by themselves (package managers, toolchains, simulators, DerivedData,
  local models) are kept out of Time Machine. Code stays in backups.
- Terminal and your editor are on the Developer Tools list, so programs a build makes skip
  the malware scan before they first run. macOS lets only you turn this on: Groundwork opens
  the place and you mark it done.

**macOS for code**: every file extension shown, hidden files shown in Finder, path and
status bars, Finder searching the current folder, no `.DS_Store` on network and USB drives,
fast key repeat, no smart quotes, dashes or autocorrect, expanded save and print dialogs,
new documents saved on the Mac, screenshots in `~/Pictures/Screenshots`.

**Tools**: the Command Line Tools, Homebrew, and your list of formulae and casks (Settings).
A tool installed another way (mise, cargo, uv) counts as installed.

**Git, SSH and dotfiles**: your name and email in git, `init.defaultBranch=main`,
`push.autoSetupRemote`, `fetch.prune`, `.DS_Store` in git's global ignore file, an SSH key or
an SSH agent (1Password, Secretive), GitHub CLI signed in, and your dotfiles repository cloned
to `~/.dotfiles` with its install script run.

Any check can be skipped: **Fix all** leaves it alone.

## How fixes run

- As you: `defaults`, `git config`, `tmutil addexclusion`, a line added to a file.
- As root, once, through macOS's administrator prompt: adding folders to Spotlight's Privacy
  list. Groundwork needs **Full Disk Access** to read that list.
- In a Terminal window, for steps that ask questions: the Homebrew installer, `brew install`,
  `ssh-keygen`, `gh auth login`, your dotfiles' install script.

## Command line

```sh
/Applications/Groundwork.app/Contents/MacOS/Groundwork --check   # the report; changes nothing
```

Settings live in `~/.config/groundwork/config.json` (`GROUNDWORK_CONFIG` points elsewhere).

## Build

```sh
swift build
swift test
Scripts/package_app.sh            # build/Groundwork.app
```

`--demo` opens the window on a made-up Mac, for screenshots. Shared UI and the release kit
come from [BobukKit](https://github.com/bobuk-io/BobukKit) (`Vendor/BobukKit`, `Scripts/release`).

## License

0BSD, see [LICENSE](LICENSE). The adapted release scripts keep their MIT license; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
