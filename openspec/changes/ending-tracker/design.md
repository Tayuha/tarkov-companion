# Design

## Content model

`app/assets/endings.json`:

```json
{
  "source": "https://www.tarkovproject.app/en/storyline",
  "sourceName": "TarkovProject",
  "endings": [
    {
      "id": "survivor",
      "name": "Survivor",
      "tagline": "Take the money and leave through the Terminal.",
      "allies": ["Prapor"],
      "summary": "Hand over or keep the case, pay Prapor, unlock the Terminal route.",
      "phases": [
        {
          "id": "preparation",
          "name": "Preparation and case",
          "steps": [
            {"id": "survivor-prep-1", "title": "Start with The Ticket"}
          ]
        }
      ]
    }
  ]
}
```

- Step ids are stable (`<ending>-<phase>-<n>`) so progress survives label edits.
- Labels are short English translations of the guide's table of contents, not paragraphs.
- A `choice` field can be added per step later; v1 ignores it.

## Progress

- New table `endingProgress(profileId, endingId, stepId, done, updatedAt)`.
- The primary key is `(profileId, endingId, stepId)`; `profileId` cascades on profile deletion.
- Only completed rows are stored; toggling off deletes the row.
- Schema v7 with a backup-safe upgrade. No export in v1 (documented).

## UI

- **Endings** tab between Maps and Profiles.
- Four cards: name, tagline, allies, completed/total (e.g. `0 / 29`), progress bar.
- Selected path: phase sections with a phase counter, checkbox rows, keyboard activation, and a
  **Reset path** action with confirmation.
- A source link uses the existing `ExternalLink` launcher.
- Narrow windows stack cards; wide windows use a two-column card grid and a detail pane, matching the
  quest workspace style.

## Data flow

- `EndingRepository` loads the bundled JSON once and exposes typed definitions.
- `EndingProgressRepository` reads/writes the table for one profile.
- The screen loads definitions + progress together and updates optimistically, reverting on a write
  failure.

## Attribution

TarkovProject is credited in the tab footer, About, NOTICE and README. The checklist is a summary;
the app is not affiliated with TarkovProject or Battlestate Games.
