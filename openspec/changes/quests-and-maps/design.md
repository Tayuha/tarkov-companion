# Design

## Quest workspace

- Breakpoint: split at **1600 px** content width, matching the existing wide table threshold. Below it,
  the current list-and-push flow is unchanged.
- Columns: trader strip (84 px), task list (flex), detail (min 720 px, capped 1000 px). The list keeps
  the existing header, filters, segments and pagination. The detail is the existing body without a
  `Scaffold`.
- Selection lives in the workspace. The first available quest is selected on open; tapping a row
  replaces the detail without a route push. `Escape` clears selection to the empty state.
- Trader strip: one circular initials badge per trader with the open-quest count; selecting filters the
  list by trader. No portraits (no bundled art).
- Quest chain: `previous` (prerequisites from `taskRequirements`) and `next` (quests that list this one
  as a prerequisite), rendered as up to three nodes with state dots, matching the design.

## Map view

- New destination **Maps** between Quests and Profiles.
- Map picker: searchable list of the 18 applied maps. A map is shown when selected.
- Background: a **schematic plot** drawn with `CustomPainter` from world coordinates. Bounds are the
  union of all plotted geometry, with padding; no external tiles, no game art. A hairline grid and
  north arrow follow `coordinateToCardinalRotation`.
- Pan/zoom: pointer drag and scroll wheel, clamped to bounds; double-click resets. The plot draws at
  device pixel ratio and never allocates per-frame lists outside the visible layer set.
- Marker layers and groups (from the supplied reference):
  - **Loot** — loot containers grouped by `lootContainer` name (Crate, Duffle Bag, Jacket, Toolbox,
    Weapon Box, Safe, Meds, Key, Valuable, Armor, Weapon Mods, …), plus Loose Loot.
  - **Enemies** — Boss spawns (from `bosses`/mob records), Black Division when present.
  - **Locations** — Extraction, Locked Door, Transit, Spawn Point, Quest Item, Miscellaneous.
  - Counts are computed per group for the selected map and shown next to the label.
- Task pins: zones from task objectives (`visit`, `plantItem`, `mark`, `plantQuestItem`, `useItem`,
  `shoot`). A pin is a diamond for a point zone and an outlined polygon for a zone outline.
  - Filters: quest state (available/in progress/completed/failed/all), trader, search, and "active
    tasks only" on by default.
  - Clicking a pin opens a small card with quest name, trader, objective text and a button to open the
    quest detail.
- Performance: decode map and task geometry once per map/selection and cache it in the repository
  layer. The painter receives only visible layers.

## Data

- `MapRepository` reads `maps` rows by id/name, decodes the payload into typed geometry:
  `MapExtract`, `MapLock`, `MapTransit`, `MapSpawn`, `MapLootPoint`, `MapBoss`.
- `MapTaskZoneRepository` scans `tasks` payload objectives for `zones[*].mapId == map`, joins the
  task's `traderId`, `minPlayerLevel`, and the caller-supplied quest state, and returns
  `MapTaskZone` records. It does not modify the existing quest query API.
- Loot container labels come from `gameRecords` `kind = 'lootContainer'`; boss labels from
  `kind = 'mob'`.
- No schema or pipeline change.

## States

- Empty map (no plotted geometry): "No coordinates for this map yet."
- Offline: the plot is local; only the existing upstream strip applies.
- Missing task zone map id: skipped and counted in tests.

## Font

Bender is distributed by the foundry on 1001fonts under the **SIL Open Font License 1.1**, which
permits embedding and bundling with software provided the licence accompanies the font. The app
bundles Bender Regular/Bold/Black for UI and display type and keeps DejaVu Sans Mono for data. The
MyFonts listing is a separate commercial distribution and is not used.
