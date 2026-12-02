# Data and licence boundary

This note records the boundary between the MIT-licensed client and the upstream
data tooling. It is an engineering assessment, not legal advice.

## What this repository contains

- The Flutter client, pipeline and tests: **MIT** (see `LICENSE`).
- Normalized game facts fetched from the public tarkov.dev JSON API: ids, names,
  categories, prices, quests, hideout stations, maps and task zones. No upstream
  source code is copied, linked or modified by the client.
- No game artwork. Item images, map tiles and vector basemaps are fetched at
  runtime from `assets.tarkov.dev` and remain the property of their owners.

## Upstream

- `the-hideout/tarkov-api` is **GPL-3.0**. The pipeline consumes its public HTTP
  JSON endpoints; it does not import, vendor or link the GPL implementation.
- The client never talks to the GPL API directly. It downloads the normalized
  `.jsonl.zst` bundles published by this repository's own pipeline and contacts
  only the allowlisted hosts in `docs/network.md`.
- tarkov.dev and the map authors are credited in `NOTICE`, README and the map
  plot. Battlestate Games' trademark notice is included; the project is not
  affiliated with or endorsed by them.

## Practical conclusion

An independent MIT client distributing normalized facts, with attribution and
no copied GPL code, is the intended boundary. If the project later redistributes
a derived database under terms that could be considered a covered work, review
the GPL data-rights question before shipping. The safe default remains: publish
facts, attribute the source, and ship no upstream code or game art.
