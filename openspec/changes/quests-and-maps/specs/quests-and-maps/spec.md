# Spec Delta

## Purpose

Ship a wide quest workspace that matches the phosphor concept and a per-map task plot built from the
already-ingested map and objective coordinates.

## ADDED Requirements

### Requirement: Wide quest workspace

At 1600 px and wider, the Quests destination SHALL show a trader strip, the quest list, and the
selected quest detail side by side without a route push. Below 1600 px the existing list and pushed
detail SHALL remain.

#### Scenario: Select a quest in the split view

- **WHEN** the user selects a quest row at a wide window
- **THEN** the detail pane shows that quest, the list keeps its scroll position, and no route is pushed

#### Scenario: Narrow window

- **WHEN** the window is narrower than 1600 px
- **THEN** tapping a row opens the existing full detail route

### Requirement: Quest chain

The detail SHALL show the prerequisite and dependent quests derived from task requirements, each with
its recorded state, and SHALL omit the chain when there is neither.

#### Scenario: Chain with states

- **WHEN** a quest has one completed prerequisite and one locked dependent
- **THEN** both appear with their state dots and the current quest is marked as the active node

### Requirement: Per-map plot

The Maps destination SHALL draw the selected map from local coordinates only, with grouped marker
layers and counts, and SHALL work with networking disabled.

#### Scenario: Toggle a marker group

- **WHEN** the user disables the Loot group
- **THEN** loot markers are removed, the map stays pannable, and the other groups keep their counts

#### Scenario: No coordinates

- **WHEN** a map has no plotted geometry
- **THEN** the plot shows "No coordinates for this map yet." instead of an empty canvas

### Requirement: Task pins and filters

The map SHALL plot task objective zones for the selected map and SHALL filter them by quest state,
trader, search, and an active-tasks-only toggle.

#### Scenario: Active tasks only

- **WHEN** active-tasks-only is on
- **THEN** only available and in-progress objectives are plotted, and the count reflects that

#### Scenario: Open the quest from a pin

- **WHEN** the user activates a task pin
- **THEN** a card shows the quest, trader and objective, and offers a way to open the quest detail
