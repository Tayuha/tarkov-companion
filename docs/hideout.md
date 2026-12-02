# Hideout

The **Hideout** destination lists the 26 stations from the `hideoutStations`
dataset, tracks which levels a profile has built, derives which level can be
built next, and aggregates the items those levels still need together with the
items active quests ask for.

Everything is local: the screen performs no network request, bundles no game
art, and writes only player-owned rows. Station artwork URLs (`imageLink`) are
kept in the decoded model but are not fetched in v1.

## Data contract

The bundle already carries the complete station record in
`hideoutStations.payload`; ingestion does not need a new dataset or pipeline
change. One row per station:

```jsonc
{
  "id": "5d388e97081959000a123acf",
  "name": "Heating",
  "normalizedName": "heating",
  "imageLink": "https://assets.tarkov.dev/station-heating.png",
  "areaType": 5,
  "levels": [
    {
      "id": "5d388e97081959000a123acf-2",
      "level": 2,
      "constructionTime": 3600,
      "description": "A potbelly stove ...",
      "bonuses": [],
      "itemRequirements": [
        { "itemId": "5449016a4bdc2d6f028b456f", "count": 50000, "foundInRaid": false }
      ],
      "traderRequirements": [
        { "traderId": "5ac3b934156ae10c4430e83c", "requirementType": "level", "compareMethod": ">=", "value": 2 }
      ],
      "skillRequirements": [
        { "skill": "Endurance", "level": 1 }
      ],
      "stationLevelRequirements": [
        { "stationId": "5d473c1e081959000e530190", "level": 1 }
      ]
    }
  ]
}
```

`HideoutRepository` (`app/packages/data/lib/src/hideout/`) decodes this into
`HideoutStationDefinition`, `HideoutLevelDefinition` and four typed requirement
kinds: `HideoutItemRequirement`, `HideoutTraderRequirement`,
`HideoutSkillRequirement` and `HideoutStationRequirement`. Bonuses are decoded
for fidelity but not rendered.

Names are resolved at read time:

| Field | Source |
|---|---|
| item requirement | `items.name`, then `gameRecords(kind = 'questItem')` |
| trader requirement | `traders.name` |
| station requirement | the decoded station set |
| requirement counts | the payload verbatim |

Missing optional arrays decode to empty lists, a level without an id or a
positive `level` number is skipped, and a malformed stored payload is skipped
rather than failing the whole station list. Missing names fall back to the raw
upstream id.

## Progress and availability

Schema v8 adds `hideoutLevels(profileId, stationId, level, builtAt)` with a
composite primary key and a cascading foreign key to `profiles`. Only **built**
levels are stored; there is no `built = false` state to keep in sync. The station
and level ids deliberately have no foreign key onto game data, so a dataset
refresh cannot delete progress.

On narrow layouts the station cards expand their detail inline. Tapping the
already-selected card again clears the selection and collapses the detail; the
built-level progress is kept.

A level is:

* **built** — a row exists for `(profile, station, level)`;
* **available** — not built, the previous level of the same station is built
  (level 1 has no previous level), and every `stationLevelRequirements` entry is
  satisfied by a built level of the required station;
* **locked** — otherwise.

Self-references in `stationLevelRequirements` are covered by the previous-level
rule and are not reported twice. A locked level names its unmet requirements in
the detail pane; **Mark built** is not offered for it. Building a locked level
through the API throws `HideoutLevelLockedError` before writing.

Trader loyalty and skill requirements are **advisories**. The app records
neither value, so they are displayed but never gate a level. This matches the
quest engine's trader-requirement rule.

Progress APIs:

```dart
final repository = HideoutRepository(database);
final snapshot = await repository.snapshot(profileId); // stations + states
await repository.buildLevel(profileId, stationId, level);
await repository.unbuildLevel(profileId, stationId, level);
await repository.resetStation(profileId, stationId);
await repository.resetProfile(profileId);
```

Building an already-built level is a no-op. Unbuilding deletes exactly that
level; higher built levels are kept and can be unbuilt individually. The
composite key makes every write idempotent and scopes it to one profile.

## Items needed

`RequirementSummaryRepository.summarize(profileId, filter:, questScope:)`
returns one row per item:

```dart
{ itemId, name, count, hideoutCount, questCount, sources }
```

* **Hideout** — every `itemRequirements` entry of every level that is not built,
  multiplied by `count`. A built level contributes nothing; locked-but-unbuilt
  levels still count because the planner answers "what will I need".
* **Quests** — objectives of the profile's non-ignored quests:
  * `giveItem`, `findItem`, `plantItem`, `sellItem` and `useItem` read
    `itemIds[]`; `useItem` also reads `useAnyItemIds[]`, which is the field the
    published bundle uses for "use any of these".
  * `giveQuestItem`, `findQuestItem` and `plantQuestItem` read `questItemId`.
  * Every candidate item id receives the objective's `count`, so an alternative
    list contributes each alternative in v1.
  * `active` (default) includes available and in-progress quests; `all` includes
    every non-ignored quest, including completed and failed ones.

Rows are filtered by `RequirementFilter.all | hideout | quests` and sorted by
the filtered count descending, then display name, then item id. `count` is the
sum of the sources the filter includes; `hideoutCount` and `questCount` always
show both raw counts.

The UI exposes a **Stations | Items needed** segment with All / Hideout / Quests
filters, Active / All quest scope, source chips and item-detail links. When a
filter matches nothing, the empty state explains the v1 limit.

## v1 limits

* **No inventory tracking.** "Needed" is a requirement count, not
  owned-versus-missing. The app does not subtract stash contents.
* **No trader or skill enforcement.** Loyalty and skill values are not recorded;
  their requirements are advisory text only.
* **No game art.** `imageLink` is decoded but not fetched or bundled.
* **Planner semantics, not simulation.** Unbuilding a lower level does not
  cascade; a higher built level stays built and can be unbuilt on its own.
* **Objective counts are summed per objective.** A quest that both asks the
  player to find and hand in the same quest item lists the item once per
  objective; v1 does not model item reuse between those steps.
* **No price or crafting integration** in the items-needed view.
