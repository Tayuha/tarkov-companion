# Design

## Price history

- Endpoint: `https://json.tarkov.dev/<mode>/prices/<itemId>` (mode `regular`, `pve` or
  `pvp-season`). Response: `{ "data": [ { "price": int, "priceMin": int, "timestamp": ms } ] }`.
- `TarkovDevPriceHistorySource implements PriceHistorySource` wraps `AllowlistedHttpClient`,
  validates the shape, converts timestamps to UTC observation times and keeps the last **7 days**.
- `PriceHistoryRepository` already caches into `priceHistory(itemId, observedAt, price, priceMin)`
  with a 6 h TTL and falls back to stale cache when a refresh fails; it stays unchanged.
- Wire one repository built in `AppSession` through `HomeShell` to every `ItemDetailScreen`
  (catalog row, quest links, deep links). The existing chart renders; offline with no cache shows the
  documented unavailable strip.
- Allowlist: add `json.tarkov.dev` only. The app still contacts no other host.

## Hideout data

- `hideoutStations` rows hold the full payload: `levels[]` with `itemRequirements`, `bonuses`,
  `traderRequirements`, `skillRequirements`, `stationLevelRequirements`, `constructionTime`,
  `description`.
- `HideoutRepository` decodes into `HideoutStation`, `HideoutLevel`, `HideoutItemRequirement`,
  `HideoutStationRequirement`, `HideoutTraderRequirement`, `HideoutSkillRequirement`, and resolves
  station names.
- Item names come from `items` and `gameRecords` (`questItem`).

## Hideout progress

- Schema v8 `hideoutLevels(profileId, stationId, level, builtAt)`, composite key, profile cascade.
- Only built levels are stored. `buildLevel` inserts, `unbuildLevel` deletes, `resetProfile` clears.
- Availability:
  - the previous level of the station is built (level 1 is always structurally available);
  - every `stationLevelRequirements` entry is satisfied by built levels.
  - Trader loyalty and skills are shown as advisories; the app has no recorded values to enforce.
- Built levels are marked with a check and a level rail. Marking a locked level is not offered.

## Items needed

- Sources:
  - **Hideout** — `itemRequirements` of every unbuilt level of every station, multiplied by count.
  - **Quests** — objectives of the active profile: `giveItem`, `findItem`, `plantItem`, `useItem`,
    `sellItem` use `itemIds[]`; `giveQuestItem`, `findQuestItem`, `plantQuestItem` use
    `questItemId`. Scope is the selected quest filter: available + in progress by default, all quests
    as an option.
- `RequirementSummaryRepository` returns `{itemId, name, count, sources[]}` sorted by count then name.
- UI: a second segment in Hideout — **Stations | Items needed** — with All / Hideout / Quests filters,
  source chips per row, and item detail links.
- No inventory state in v1; the count is what the profile still needs by requirements. The empty state
  explains that.

## UI

- New **Hideout** tab between Maps and Endings.
- Wide: station list + detail pane (levels, requirements, built rail). Narrow: stacked station cards
  with an inline detail.
- Items needed uses the same table style as quests: item, total, hideout, quests, source chips.
- Tokenised only; no game art.
