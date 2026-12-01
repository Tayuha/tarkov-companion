# Tasks

## 1. Price history

- [ ] 1.1 Allowlist `json.tarkov.dev` and document it in `docs/network.md`; keep the audit script green
- [ ] 1.2 Add `TarkovDevPriceHistorySource` with 7-day filtering and response validation, verified by
  data tests for a normal response, malformed JSON, empty data and a future timestamp
- [ ] 1.3 Build the source + repository in `AppSession`, pass it through `HomeShell` to catalog,
  quest and deep-link item details, and show the chart; verified by widget tests for cached points and
  offline-no-cache
- [ ] 1.4 Document the endpoint, freshness and offline behaviour in `docs/item-detail.md` and
  `docs/freshness.md`

## 2. Hideout data and progress

- [ ] 2.1 Decode the 26 hideout stations into typed stations, levels and requirements; tests cover
  item/trader/skill/station requirements and missing fields
- [ ] 2.2 Add schema v8 `hideoutLevels` with profile cascade, backup-safe upgrade and tests
- [ ] 2.3 Add `HideoutRepository` progress APIs (snapshot, build, unbuild, reset) and availability
  rules, verified by data tests for previous level, station requirements and profile isolation

## 3. Hideout UI

- [ ] 3.1 Add the Hideout tab and wide list/detail layout, with narrow fallback
- [ ] 3.2 Station detail: level rail, built state, requirements with item links, available/locked
  reasons, mark built/unbuild and reset station
- [ ] 3.3 Widget tests for build/unbuild persistence, locked levels, profile switch and keyboard
- [ ] 3.4 Golden at 1440 and 1920

## 4. Items needed

- [ ] 4.1 Aggregate quest objective item ids/counts and hideout item requirements into
  `{itemId, name, count, sources}`; tests for give/find/plant/use/sell and quest-item objectives
- [ ] 4.2 Add the Stations | Items needed segment, All/Hideout/Quests filters and item links; tests
  for counts, empty state and filter changes
- [ ] 4.3 Document the requirement semantics and v1 limits in `docs/hideout.md`

## 5. Verification

- [ ] 5.1 analyze, all tests, architecture, Linux build and
  `openspec validate hideout-and-prices --strict`
