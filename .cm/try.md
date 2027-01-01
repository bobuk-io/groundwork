# How to try Groundwork

Groundwork is a Mac app: a checklist window of checks that make a Mac ready for code. Never start it
without `--check` or `--demo`: Run in its plan changes the real Mac.

## 1. Start and stop

Work in the root of the repository. Keep everything in a temporary folder:

```sh
T=$(mktemp -d "${TMPDIR:-/tmp}/groundwork-try.XXXXXX")
```

- Pictures of every view, offscreen, no window opens (ran). They show a made-up Mac:

  ```sh
  BOBUKKIT_PREVIEW_DIR="$T/pictures" swift test --filter 'ChecklistViewTests/preview'
  ```

  Add `BOBUKKIT_LANGUAGE=ru` or `BOBUKKIT_LANGUAGE=uk` for another language (not run).
- The report of the real Mac in the terminal; it only reads (ran, after `swift build`):

  ```sh
  GROUNDWORK_CONFIG="$T/config.json" .build/debug/Groundwork --check
  ```

  It names folders and tools of that Mac: do not copy its output into a public place.
- The window with the made-up Mac (not run: it opens a window on the screen of the person who works there):

  ```sh
  swift run Groundwork --demo
  ```

  `--demo --show plan`, `terminal`, `settings` or `guide` opens that part by itself. `--demo --snapshot "$T/shots"`
  writes each window as a PNG after 4 seconds and quits. The demo uses its own throwaway configuration
  (`groundwork-demo.json` in the temporary folder of the account); its fixes change nothing.

Stop: close the window or press Command-Q; `--check`, `--snapshot` and the tests end by themselves. Remove `$T`.

## 2. What a person can see and do

- Checklist (`checklist-*.png`, `all-*.png`): the checks in groups, To do or All, a checkbox for each, details
  behind the chevron, Check again.
- Plan (`plan-*.png`): View plan at the top or in a row. A summary card, then every command by the place where
  it runs, each with Copy. Nothing runs before Run.
- Steps as administrator (`terminal-*.png`): the small terminal of the app.
- Drag guide (`guide-*.png`): the panel beside System Settings with an animated example and the icons to drag.
  The icons stand in lines and wrap; `guide-tiles-*.png` has several, one with a very long name.
- Settings (Command-comma): terminal, editor, Homebrew lists, folders, theme.

## 3. What to expect, and limits

- The demo Mac has 27 checks; Ghostty and Zed are chosen.
- In the pictures the sheets are drawn alone, without the window behind them.
- The place of the drag guide depends on the open window of System Settings and on the screens; the pictures do not show it.
- `sudo`, installers, Full Disk Access and sign-ins need a real Mac and a person: do not try them in a test.
