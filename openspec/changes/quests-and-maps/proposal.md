# Quests parity and map task plotting

## Why

The phosphor design (FigCraft `06 · Wide · Quests 1920`) shows a three-column quest workspace:
a trader strip, a task list, and an embedded detail pane with objectives, rewards, a quest chain and a
location panel. The shipped app still navigates from a full-width list to a pushed detail route.

The map dataset is already ingested: every map payload carries extracts, locks, transits, spawns,
loot containers and loose loot in world coordinates, and 431 task objectives carry `zones` with
`position`/`outline` and `mapId`. Nothing in the UI uses any of it.

## What changes

- **Quest workspace** — one screen that becomes a split list + detail at wide widths, keeps the
  pushed detail below the breakpoint, adds the trader strip, and derives a quest chain from task
  requirements.
- **Map view** — a Maps destination per map, drawn as a local schematic plot (no bundled game art),
  with grouped marker filters and counts, plus task pins filtered by quest state, trader and search.
- **Quest location panel** — the embedded detail reuses the map plot to show the selected quest's
  objective zones.

## Non-goals

- Bundling or redistributing game map imagery. The plot is drawn from coordinates.
- Interactive routing, loot paths, or live player position.
- Changing the data pipeline: maps and task zones are already in the bundle.
- Changing the font (Bender is not licensable for embedding; separate decision).

## Impact

- New data readers: `data/lib/src/maps/**`.
- New feature area: `features/lib/src/maps/**`.
- Quest refactor: `QuestDetailView` extracted from `QuestDetailScreen`; new `QuestWorkspace`.
- Shell: a Maps destination and the Quests tab switching to the workspace.
- Docs: `docs/quest-screen.md`, new `docs/maps.md`, `design-migration.md`.
