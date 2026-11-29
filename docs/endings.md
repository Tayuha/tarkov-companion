# Endings tracker

The **Endings** destination tracks one of Escape from Tarkov's four finale
paths: **Survivor**, **Savior**, **Fallen** and **Debtor**. It is a manual
checklist, not a derivation from quest state: the guide's choices, payments and
escape sequence are not visible in the local quest dataset, so you tick each
step yourself.

## Content source

Definitions live in `app/assets/endings.json`, a bundled, validated asset. They
are a concise English translation of the public storyline guide at
[TarkovProject](https://www.tarkovproject.app/en/storyline):

- `https://www.tarkovproject.app/en/storyline/survivor`
- `https://www.tarkovproject.app/en/storyline/savior`
- `https://www.tarkovproject.app/en/storyline/fallen`
- `https://www.tarkovproject.app/en/storyline/debtor`

The asset keeps four paths, each with a tagline, a one-sentence summary, the
allies the path depends on, a per-path source URL, and exactly five guide phases:

| Phase id | English name | Original guide label |
|---|---|---|
| `prep` | Preparation and case | Preparação e maleta |
| `keycard` | Keycard and decisions | Cartão e decisões |
| `req` | Ending requirements | Requisitos do final |
| `escape` | Escape attempt | Tentativa de fuga |
| `final` | Ending and rewards | Final e recompensas |

Only short factual step titles are kept. Long explanatory paragraphs, images,
maps and timers from the guide are not copied. Step counts are 29 for Survivor
and 46/45/45 for Savior/Fallen/Debtor (165 steps total).

Step ids are stable and independent of the label text:

```
<ending>-<phase>-<n>        survivor-prep-1
```

Editing a title never moves a completed step. Adding or removing a step does
not migrate progress; an unknown stored step id is simply ignored by the
screen, and a new step starts unchecked.

## Loading and validation

`EndingRepository` takes an injected `EndingSourceLoader`. The app passes a
`rootBundle` loader for `assets/endings.json`; tests pass a string. The
repository loads at most once per successful load and shares one in-flight
future.

The parser rejects, with a typed `EndingAssetException` and an
`EndingAssetProblem` value:

- invalid JSON, or a wrong object/list shape;
- duplicate ending ids or duplicate step/phase ids;
- an empty name, tagline, summary, phase name or step title;
- an ending without phases, or a phase without steps;
- an empty catalog.

The screen shows the problem kind and the parser's message, plus a retry
button, instead of a blank pane. No network request is made while loading.

## Progress semantics

Progress is stored in the local SQLite database, schema **v7**:

```
endingProgress(profileId, endingId, stepId, done, updatedAt)
  PRIMARY KEY (profileId, endingId, stepId)
  FOREIGN KEY (profileId) REFERENCES profiles(id) ON DELETE CASCADE
```

- Only completed steps are stored. Turning a step off deletes its row.
- All rows are scoped to the active profile. Switching profiles shows that
  profile's checklist and never merges or copies another profile's rows.
- Deleting a profile cascades to its ending rows, like quest progress.
- **Reset path** clears one ending for the active profile after a confirmation
  dialog; the other three paths are untouched.
- There is no foreign key onto game data, so a dataset refresh cannot delete
  ending progress.

`EndingProgressRepository` exposes `snapshot`, `completedStepIds`, `isDone`,
`toggle`, `setDone`, `resetEnding` and `resetProfile`. The UI updates
optimistically and reverts the row and the screen when a write fails.

## v1 limits and the choice caveat

- The guide has a **case/PvP choice** (hand the case to Prapor or keep it, and
  PvP versus PvE) that changes which requirements apply. **v1 does not model
  this choice**: every step is shown, and the detail pane carries a note saying
  so. The JSON model has room for a future `choice` field, but the parser and
  screen ignore it today.
- The checklist is manual. It does not read quest completion, stash contents,
  trader reputation or hideout levels.
- There is **no export or import** of ending progress in v1. Profile export
  covers quest and objective progress only. This is a documented follow-up, not
  a promise that the data is absent from backups.
- There is no automatic completion detection, no per-step notes and no
  cross-profile total.
- The only outbound action is a user-clicked source link, opened with
  `ExternalLink` in the system browser. There are no accounts, telemetry or
  background requests.

## Attribution

The ending summaries are adapted from the public
[TarkovProject](https://www.tarkovproject.app/en/storyline) storyline guide.
TarkovProject is not affiliated with this project, and this project is not
affiliated with TarkovProject or Battlestate Games. No game art is bundled; the
screen uses the phosphor tokens and primitives only.

See also:

- [`docs/schema.md`](schema.md) for the v7 migration and backup rules;
- `app/packages/data/lib/src/endings/` for definitions and progress;
- `app/packages/features/lib/src/endings/` for the screen.
