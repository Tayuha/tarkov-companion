# Tasks

## 1. Quest workspace parity

- [ ] 1.1 Extract `QuestDetailView` from `QuestDetailScreen` so the body can render inside a pane and
  inside the pushed route, verified by the existing detail tests plus an embedded-mode test
- [ ] 1.2 Add `QuestWorkspace`: trader strip with initials and counts, list, embedded detail, selection
  state and Escape-to-clear at >= 1600 px; keep the pushed flow below, verified by widget tests at 1440
  and 1920
- [ ] 1.3 Derive prerequisite/dependent quests from `taskRequirements` and render the chain in the
  detail pane, verified by data and widget tests including the empty case
- [ ] 1.4 Wire the workspace into the Quests destination and add a keyed empty state, verified by a
  shell test
- [ ] 1.5 Regenerate the wide quest golden and document the workspace in `docs/quest-screen.md`

## 2. Map view

- [x] 2.1 Add `MapRepository` decoding map payload geometry (extracts, locks, transits, spawns, loot
  containers, loose loot, bosses) with bounds, verified by data tests against the applied fixture
- [x] 2.2 Add `MapTaskZoneRepository` reading task objective zones for one map and joining trader and
  quest state, verified by data tests for visit/plant/mark/shoot objectives and unknown maps
- [x] 2.3 Add the Maps destination and map picker, verified by a shell test
- [x] 2.4 Draw the schematic plot with pan, zoom, reset, grid, north rotation and empty state,
  verified by widget tests for bounds, clamping and empty geometry
- [x] 2.5 Add grouped marker filters with counts (Loot, Enemies, Locations), verified by tests that
  toggling a group removes only its markers
- [x] 2.6 Add task pins with active/state/trader/search filters and a pin card that opens the quest,
  verified by widget tests for each filter and the open action
- [ ] 2.7 Reuse the plot as the quest detail location panel for the selected quest's zones, verified by
  a widget test that the panel lists the objective map and centers on its zone
- [x] 2.8 Document the data contract, filters and no-bundled-art rule in `docs/maps.md`

## 3. Verification

- [ ] 3.1 Pass `flutter analyze`, all package tests, architecture check, Linux debug build and
  `openspec validate quests-and-maps --strict`
- [ ] 3.2 Add goldens for the map plot at 1440 and 1920 with a fixed fixture, and confirm the existing
  quest/item goldens only change where intended

## 4. Deferred

- [ ] 4.1 Bundle Bender Regular/Bold/Black under the OFL 1.1 distribution, update the theme family,
  licence notices and goldens, verified by font-loading tests and overflow checks
