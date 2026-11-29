# Spec Delta

## Purpose

Give the player a local, per-profile checklist for each of the four Tarkov finale paths, derived from
the public TarkovProject storyline guide.

## ADDED Requirements

### Requirement: Four ending paths

The app SHALL present Survivor, Savior, Fallen and Debtor as selectable paths, each with its allies,
a short summary and a completed/total step count.

#### Scenario: Select a path

- **WHEN** the user selects an ending
- **THEN** its checklist replaces the detail pane and the selection survives other tabs

### Requirement: Checklist progress

The app SHALL persist each completed step per profile and ending, and SHALL show per-phase and
per-ending progress.

#### Scenario: Toggle a step

- **WHEN** the user completes a step and reopens the tab
- **THEN** the step is still checked and the counters include it

#### Scenario: Another profile

- **WHEN** a different profile is active
- **THEN** it starts with its own ending progress

### Requirement: Reset

The app SHALL offer a confirmed reset for one ending that clears only that ending's steps for the
active profile.

#### Scenario: Reset one path

- **WHEN** the user confirms reset on Debtor
- **THEN** Debtor's steps clear while the other three keep their progress

### Requirement: Attribution

The app SHALL attribute the checklist source and SHALL NOT bundle game artwork.

#### Scenario: Source link

- **WHEN** the user activates the source link
- **THEN** the system browser opens the TarkovProject storyline page
