# Groundwork project rules

- Groundwork makes a new Mac ready for code: a checklist window of checks, each one inspecting
  the Mac and offering a fix. Bundle identifier `io.bobuk.groundwork`; repository
  `bobuk-io/groundwork`.
- Shared UI and infrastructure come from BobukKit, a SwiftPM package pinned in `Package.resolved`;
  read `README.md`, `AGENTS.md` and `COOKBOOK.md` in `.build/checkouts/BobukKit/` (read-only; there
  after `Scripts/check.sh --locked`) before adding windows, controls, file stores or processes here,
  and follow the Project rules (the root `AGENTS.md` of the bobuk-io workspace). `Scripts/release/`
  and the kit's entry points in `Scripts/` are managed copies of BobukKit's `ReleaseKit` at the same
  revision; never edit them here. A new kit comes in with `Scripts/check.sh`; repeat checks with
  `Scripts/check.sh --locked`.
- A check is a type in `GroundworkCore` (`Check`): `inspect` returns a `Finding` (state and the
  `Step`s that fix it) and never changes anything. Only `Fixer.perform` runs steps. Every
  touch of the Mac goes through `System`; tests use `FakeSystem`, never the real Mac.
- A fix that needs root is a `.root` step: all of them run as one `sudo sh` in Groundwork's own
  terminal (`MiniTerminal`, a pty from `PseudoTerminal`), a child of the app, so with its Full
  Disk Access; macOS's administrator prompt (`osascript`) lacks it and stays only as the fallback
  without a window. Never test `sudo` while the person works: it may show a
  Touch ID dialog on their screen. A step
  that asks questions (installers, passwords, sign-ins) is a `.terminal` step. Never run a
  password prompt hidden from the person, and never store a password.
- Never run `Groundwork` without `--check` or `--demo` on the developer's Mac to test it: a
  press of Fix changes the real Mac. `--check` is read-only. Previews: `BOBUKKIT_PREVIEW_DIR=<dir>
  swift test --filter preview` draws the window on the demo Mac (`DemoSystem`).
- Every word a person reads goes through `L("…")` with one plain literal (English is the key) and has a
  Russian and a Ukrainian line in `Sources/GroundworkCore/Resources/{ru,uk}.lproj`.
  `Scripts/release/localize.py` writes `en.lproj` from the code and fails on a missing,
  left-over or mismatched translation. `BOBUKKIT_LANGUAGE=ru` draws previews in one language.
- The terminal and editor the person chose (`Config.values["terminal"]`, `["editor"]`) are in
  `Apps.swift`; `.terminal` steps open in the chosen terminal (`TerminalApp`), agterm through
  `agtermctl` once the app is up.
- Design: `docs/design.md` (the brief: punch list, brick wall, plan sheet before any change). The only animation is the drag guide beside System Settings (`DragGuide.swift`), on the owner's request.
- Tests use temporary config (`TemporaryDirectory`, `GROUNDWORK_CONFIG`), never
  `~/.config/groundwork`.
- Releases use the shared kit (`Scripts/release/README.md`), like every bobuk-io app. Never
  run `Scripts/release_next.sh`, `Scripts/release.sh`, `Scripts/publish.sh` or
  `Scripts/install.sh` in a Ticket; `Scripts/release/doctor.sh` and the offline
  `Scripts/release/test_kit.sh` are safe checks.
