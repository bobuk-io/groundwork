# Groundwork design brief

Route: stark → apple-design, track 2 (branded native SwiftUI on BobukKit). The chrome, controls and
type stay native (BobukKit `ChromeWindow`, SF type and symbols, system checkboxes and sheets); the
identity lives in the composition and one motif.

## UX decision brief

- User and moment: a developer on a new (or newly reinstalled) Mac, once, then now and then to see
  nothing slipped. Low frequency, medium risk: the app changes system settings.
- Primary job: see what isn't ready, choose what to change, change it with confidence.
- What went wrong in 0.1: 23 rows of equal weight, the finished ones mixed with the rest; "Fix all"
  asked for trust without showing what it does (commands hid in tooltips); "Skip" was a button on
  every row; nothing said where a fix runs (as you, with the password, in Terminal).
- Pattern: punch list with a reviewed batch run. Checkboxes choose; a plan sheet shows every change
  before anything runs; the run reports per check.
- Primary action: Fix selected (⌘↩) → plan sheet → Run.
- Secondary: fix one check, open a check's details, check again (⌘R), skip (uncheck), mark a
  hand-made check done, Settings (⌘,).
- Required states: first look (loading), to do, running, all ready, blocked by a permission
  (Full Disk Access) or by another check, failed step, cancelled password prompt, config
  unreadable, nothing selected.

## UI decision brief

- Surface: native setup utility. Desktop archetype: setup / preferences, shaped as an inspection
  bay: the item under review, its evidence, the decision.
- Main object: the Mac's readiness, check by check.
- Originality seed: subject: making a Mac ready for code. Metaphor: laying a foundation, course by
  course (the app icon). World: a quiet workshop's punch list, not construction cosplay. Layout
  premise: a readiness strip on top, then the punch list grouped by course. Repeated motif: the
  course: a row of small bricks, one per check, filled amber when ready. One weird move: the
  header's readiness meter is a little brick wall (four courses, one brick per check, laid in
  running bond); a brick scrolls to its check. Restraints: bricks appear only in the header and as each group's small
  meter; no textures, no illustrations, controls stay native.
- Layout sketch:

```text
[strip: close · Groundwork]
[12 to go · 11 of 23 ready]         [brick wall]   [Check again] [Fix 9 selected…]
[To do | All]
[SPEED ▮▮▯]
  [☑] Keep code and caches out of Spotlight          as administrator   [Fix]
      Not on the Privacy list: ~/GitHub, ~/.cargo…
      ▸ Details: why · what Fix runs (each step with where it runs) · fields
  [✓] …
[MACOS FOR CODE ▮▮▮▯▯…]
…
[last run: ✓ 8 · ✗ 1 — the lines]
```

- Component grammar: plain list rows on grouped surfaces (ThemedSection), native checkbox Toggles,
  a disclosure per row, a native sheet for the plan, quiet BobukKit buttons, segmented picker.
- Typography: SF text styles (headline for titles, callout for findings, caption for meta), SF Mono
  for commands. No hard-coded custom font.
- Color: BobukKit theme tokens. Amber = to do and the primary action; success green = ready;
  muted = skipped, off, waiting; danger = failed.
- Where a step runs is a badge: person (as you), lock (administrator, one password), terminal
  (Terminal window), arrow (restart). Same badges in rows, details and the plan sheet.
- Motion: none, with one exception the owner asked for: the drag guide (`DragGuide.swift`).
  After Open / Open Settings on a check that puts an app on a list of System Settings (Full
  Disk Access, Developer Tools), a floating panel beside System Settings loops a 4-second
  drawing: the icon leaves its tile, goes into the list, lands as a row, its switch turns on.
  The real icons to drag are under it. Reduce Motion shows the last frame with an arrow.
  Coming back to Groundwork closes it and checks again; Esc closes it too.
- Keyboard: ⌘R check again, ⌘↩ fix selected, ⌘, Settings; Return runs the plan, Esc cancels.
- Resize: one column, readable width capped; the brick wall hides below 700 points of width.
- Non-happy states shown in place: the blocked Spotlight row offers "Open Privacy Settings"; a
  failed step marks its check and stays in the log; a cancelled password says so.
- Banned here: dashboard cards, a sidebar for four groups, a hero, custom checkboxes, hidden
  commands, a "Fix all" that runs without showing what.
