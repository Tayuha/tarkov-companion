# Hideout planner and price history

## Why

The item detail already has a price-history chart and cache, but no production source, so the section
is hidden. The hideout dataset is ingested but unused, and there is no way to see what an item is
needed for across hideout levels and active quests.

## What changes

- **Price history** — fetch the official per-item price series from
  `https://json.tarkov.dev/<mode>/prices/<itemId>` through the allowlisted client, cache it in the
  existing `priceHistory` table, and show the 7-day chart in item detail.
- **Hideout** — a new Hideout destination listing the 26 stations and their levels, with built-level
  tracking per profile, available/locked state and requirements.
- **Items needed** — one aggregated view of the item counts required by unbuilt hideout levels and
  active quests, with links to item detail.

## Non-goals

- Inventory or stash tracking: “needed” is a requirement count, not “owned vs missing”.
- Trader loyalty and skill values are displayed but not enforced for build availability; the app does
  not record them.
- Price history beyond 7 days or user-selectable ranges in v1 (the source is filtered to 7 days).
- Changing the pipeline: hideout and quest item references are already in the bundle.

## Impact

- New host `json.tarkov.dev` on the client allowlist (documented in `docs/network.md`).
- New `data/lib/src/hideout/**` and `features/lib/src/hideout/**`.
- Schema v8: `hideoutLevels`.
- Session/shell wiring for the price source and hideout repositories.
