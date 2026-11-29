# Endings tracker

## Why

Escape from Tarkov's finale is four mutually exclusive paths — Survivor, Savior, Fallen and Debtor —
each gated by a long sequence of tasks, payments, choices and escapes. The app tracks quests but has
no place to follow a chosen ending.

## What changes

- A new **Endings** destination listing the four paths, their allies and a progress summary.
- Selecting a path opens a per-profile checklist grouped by the guide phases (preparation, keycard and
  decisions, ending requirements, escape attempt, ending and rewards).
- Progress is stored locally per profile and survives restarts. A reset action clears one path.
- Content is a concise, translated summary of the public guide at
  <https://www.tarkovproject.app/en/storyline>; every path links back to the source. No game art is
  bundled.

## Non-goals

- Reproducing the guide's long-form prose verbatim. Steps are short factual labels.
- Automatically deriving completion from quest state. The checklist is manual.
- Modelling the in-guide case/PvP choice in v1; all steps are shown with a note, and the choice seam is
  documented for later.
- Exporting ending progress across machines (follow-up).

## Impact

- New `data/lib/src/endings/**` and `features/lib/src/endings/**`.
- Schema v7: `endingProgress` table keyed by profile, ending and step.
- Shell: a new Endings tab.
- Attribution in `NOTICE`, README and About.
