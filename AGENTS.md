# Groundwork project rules

- Groundwork makes a new Mac ready for code: a checklist window of checks, each one inspecting
  the Mac and offering a fix. Bundle identifier `io.bobuk.groundwork`; repository
  `bobuk-io/groundwork`.
- Shared UI and infrastructure come from BobukKit (`Vendor/BobukKit`, read-only); read
  `Vendor/BobukKit/README.md` and `Vendor/BobukKit/COOKBOOK.md` before adding windows, controls,
  file stores or processes here, and follow the Project rules (the root `AGENTS.md` of the
  bobuk-io workspace). `Scripts/release/` is a managed copy of BobukKit's `ReleaseKit`; never
  edit it here. A new kit comes in with `Scripts/update_bobukkit.sh`.
- A check is a type in `GroundworkCore` (`Check`): `inspect` returns a `Finding` (state and the
  `Step`s that fix it) and never changes anything. Only `Fixer.perform` runs steps. Every
  touch of the Mac goes through `System`; tests use `FakeSystem`, never the real Mac.
- A fix that needs root is a `.root` step: all of them run in one administrator prompt. A step
  that asks questions (installers, passwords, sign-ins) is a `.terminal` step. Never run a
  password prompt hidden from the person, and never store a password.
- Never run `Groundwork` without `--check` or `--demo` on the developer's Mac to test it: a
  press of Fix changes the real Mac. `--check` is read-only. Previews: `BOBUKKIT_PREVIEW_DIR=<dir>
  swift test --filter preview` draws the window on the demo Mac (`DemoSystem`).
- Tests use temporary config (`TemporaryDirectory`, `GROUNDWORK_CONFIG`), never
  `~/.config/groundwork`.
- Releases use the shared kit (`Scripts/release/README.md`), like every bobuk-io app. Never
  run `Scripts/release_next.sh`, `Scripts/release.sh`, `Scripts/publish.sh` or
  `Scripts/install.sh` in a Ticket; `Scripts/release/doctor.sh` and the offline
  `Scripts/release/test_kit.sh` are safe checks.
