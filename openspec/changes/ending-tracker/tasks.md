# Tasks

## 1. Definitions

- [ ] 1.1 Extract the four ending guides' phase/step tables and translate the step labels to concise
  English; store `app/assets/endings.json` with stable ids, allies and summaries
- [ ] 1.2 Validate the asset at load: unique ending ids, unique step ids, at least one phase and one
  step per ending, no empty labels; fail with a typed error the UI can explain
- [ ] 1.3 Add an `EndingRepository` with typed models and tests for the real asset and malformed inputs

## 2. Progress

- [ ] 2.1 Add schema v7 `endingProgress` with a built-in upgrade, backup-safe migration test and
  profile cascade
- [ ] 2.2 Add `EndingProgressRepository` for list/toggle/reset scoped to a profile, verified by data
  tests including profile isolation and deletion

## 3. UI

- [ ] 3.1 Add the Endings tab between Maps and Profiles, with card grid and detail pane at wide widths
  and a stacked layout below
- [ ] 3.2 Build the checklist: phase sections, counters, checkboxes with keyboard activation, progress
  bars, per-path reset with confirmation and the source link
- [ ] 3.3 Show load/error/empty states; attribution footer and the choice caveat
- [ ] 3.4 Widget tests for selection, toggling, persistence across reload, reset, keyboard and the
  narrow layout; a 1440/1920 golden

## 4. Docs and verification

- [ ] 4.1 Document the tab, content source, progress semantics and v1 limits in `docs/endings.md`
- [ ] 4.2 Add TarkovProject attribution to NOTICE and README; link from About
- [ ] 4.3 Pass analyze, all tests, architecture check, Linux build and
  `openspec validate ending-tracker --strict`
