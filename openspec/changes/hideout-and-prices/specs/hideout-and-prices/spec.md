# Spec Delta

## Purpose

Show real flea price history and let a profile track hideout construction and the items required for
hideout and active quests.

## ADDED Requirements

### Requirement: Price history

Item detail SHALL show a 7-day flea price chart sourced from the documented tarkov.dev prices
endpoint, cached locally, and SHALL remain usable offline with cached points.

#### Scenario: First online view

- **WHEN** the user opens an item detail online with no cached history
- **THEN** the chart loads the last 7 days and the observations are cached

#### Scenario: Offline with cache

- **WHEN** the same item is opened with networking disabled
- **THEN** the chart renders the cached points without a request

#### Scenario: Offline without cache

- **WHEN** no cache exists and the network fails
- **THEN** the documented unavailable state is shown, not an empty chart

### Requirement: Hideout levels

The Hideout SHALL list every station and level, mark built levels per profile, and SHALL offer
building only when the previous level and station-level requirements are met.

#### Scenario: Build a level

- **WHEN** the user marks level 1 of a station built and reopens the tab
- **THEN** level 1 is marked built and level 2's prerequisites are recomputed

#### Scenario: Locked level

- **WHEN** a level requires another station level that is not built
- **THEN** the level is shown locked with the unmet station requirement named

#### Scenario: Another profile

- **WHEN** a different profile is active
- **THEN** it has its own built levels

### Requirement: Items needed

The Hideout SHALL aggregate the item counts required by unbuilt hideout levels and by the selected
quest scope, with per-source filters and item detail links.

#### Scenario: Quest and hideout counts

- **WHEN** the same item is required by an active quest and an unbuilt hideout level
- **THEN** one row shows the sum and both source chips

#### Scenario: Filter source

- **WHEN** the user selects the Hideout source filter
- **THEN** only hideout-required items are listed with hideout counts
