# Security policy

## Reporting a vulnerability

Please report security issues privately using GitHub's **Report a vulnerability**
feature:

<https://github.com/bobuk-io/groundwork/security/advisories/new>

If that feature is unavailable, email **bobuk@rubedo.cloud** with the subject
`Groundwork security report`.

Please do not disclose vulnerabilities in a public issue before we have had an
opportunity to investigate. Include the Groundwork and macOS versions, the check
involved, reproduction steps and the expected impact.

This is a small community project. Reports are handled on a best-effort basis;
there is no guaranteed response or fix deadline. Fixes target the latest version.

## Security model

- Groundwork changes nothing until the person presses **Fix** or **Fix all**. The
  help of each Fix key lists the exact commands it runs.
- Ordinary fixes run as the signed-in user (`defaults`, `git config`, `tmutil`).
- Root is needed only to add folders to Spotlight's Privacy list. Those lines run
  once, through macOS's own administrator prompt; Groundwork never sees or keeps
  the password. The script keeps a copy of Spotlight's settings next to them
  before it changes them.
- Steps that ask questions (the Homebrew installer, `brew install`, `ssh-keygen`,
  `gh auth login`, a dotfiles install script) run in a Terminal window the person
  watches, never hidden.
- Full Disk Access is asked for only to read Spotlight's Privacy list; nothing
  else is read with it.
- A dotfiles install script is the person's own code from their own repository:
  Groundwork runs it after cloning, as the person.
- Groundwork sends nothing anywhere: no analytics, no network requests of its
  own. The Homebrew installer and `brew` download what they always do.
- Release builds are signed with Developer ID and notarized by Apple.
