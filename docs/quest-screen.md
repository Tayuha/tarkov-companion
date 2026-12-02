# Quest catalog screen

`QuestWorkspace` and `QuestListScreen`
(`app/packages/features/lib/src/quests/`) are the browse-first view of the quest
tracker. They are presentation-only: every row, count and page comes from
`QuestRepository` in the data package, so the screen works entirely against the
local database with no network request.

`QuestWorkspace` is the Quests destination. At 1600 logical pixels and wider it
shows a trader strip, a map strip, the quest list and the selected quest detail
side by side; below 1600 it renders the existing `QuestListScreen` and forwards
a row tap to the shell. The list has five segments behind one route: **Catalog**
(search, filters, pagination), **Available** (available plus in progress),
**Completed**, **Locked** and **Ignored**. Derived segments partition the same
profile statuses in memory, so they share the catalog's search and filters
without another query. The data layer still owns derivation and the list only
renders the resulting `QuestStatus`; it does not explain locked reasons, open a
detail view, or write progress.

## Wide workspace

`QuestWorkspace` keeps the selection, so selecting a row never pushes a route.

| Width | Behaviour |
| --- | --- |
| `< 1600` | `QuestListScreen` only. A row tap calls `onQuestSelected`; the shell keeps the pushed `QuestDetailScreen` flow. |
| `>= 1600` | Four columns: an 84 px trader strip, a 120 px map strip, a 580 px list and a detail pane up to 1152 px. The list is the same widget across selections. At 1600 the detail pane is 816 px; at 1920 it is 1136 px. |

The first available quest is selected on open (lowest required level first, the
repository's recommended order); `initialQuestId` overrides it for a deep link.
Tapping a row or a chain node replaces the detail in place, and `Escape` clears
the selection to the keyed `quest-workspace-empty` state. The list keeps its
scroll position, active filters, search text and pagination because it is not
rebuilt from scratch on selection. The selected row uses the accent-deep fill
and a 3 px accent edge; the detail pane renders `QuestDetailView`, not a
`Scaffold`, so the embedded body and the pushed route share every section key.

The trader strip is drawn from initials only (no portraits): one circular badge
per trader, its name and the count of quests in the active segment. The map
strip uses the same pattern at 120 px with abbreviated map initials and an
**All** option. Selecting either badge applies the same filter as the matching
dropdown, and selecting it again, or the All option, clears it. Counts exclude
ignored quests in every segment except **Ignored**; trader counts respect the
selected map and map counts respect the selected trader, so the two strips
always agree with the visible list. Both strips update when a dropdown or the
reset action changes their filter.

`QuestWorkspace` takes the same `QuestRepository` and optional `profileId` as the
list, plus a `CatalogRepository` for the detail pane, `pageSize`,
`searchDebounce`, `traderOptions`, `mapOptions`, `upstreamCheck`,
`initialQuestId`, an `onQuestSelected` fallback, an `onShowOnMap` callback and
an optional `locationPanelBuilder`. The builder is the map workstream's seam
(`docs/quest-detail.md`): the workspace passes its widget to
`QuestDetailView.locationPanel`. `HomeShell` supplies a `QuestMapPanel` builder
when the map and task-zone repositories are available, and forwards
`onShowOnMap` to the embedded detail. The panel previews the selected quest's
first mapped objective; the shell's action resolves the exact objective zone
and switches to Maps with a focus request. In the narrow flow the shell pops the
pushed detail first, then switches tabs; the embedded workspace never pushes.

## Composition

| Widget | Responsibility |
| --- | --- |
| `QuestWorkspace` | Breakpoint, selection, trader and map strips, strip counts, reload token and the narrow `onQuestSelected` fallback. |
| `QuestListScreen` | Owns the query state, segment, debounce timer, pagination and loading/error state; partitions cached statuses for derived segments. |
| `QuestFilterBar` | Trader, map and level dropdowns, `AppChip` state segments and the active-filter tokens. |
| `_QuestViewSegment` | Switches between **Catalog**, **Available**, **Completed**, **Locked** and **Ignored** without a route change. |
| `_RequirementFilterChips` | Always-visible requirement chips: **Kappa**, **Lightkeeper**, **Icebreaker** and **Story**. A chip is disabled when the bundle has no data for it. |
| `_AvailableToolbar` | Level / trader / map / name ordering for the available view. |
| `_UnavailableQuestsPanel` | Lists preserved progress for quests missing from the active dataset. |
| `QuestListRow` | The compact card row: name, trader/level/map meta, status badge and progress. |
| `QuestTableHeader` / `QuestTableRow` | The desktop table from 1100 px, with an extra level column from 1600. |
| `QuestStateBadge` / `QuestAvailabilityBadge` | `AppStatusBadge` wrappers for a recorded state and a derived availability. |

`QuestListScreen` takes its `QuestRepository`, an optional `profileId`, an
optional `onQuestSelected`, a `pageSize` (default 50), a `searchDebounce`
(default 300 ms), and optional trader/map option lists. It never pushes a route;
the app shell decides what a row tap means.

## Segments

The segment row is shown only when a profile is active and stays on the same
route, so the shell's navigation contract is unchanged. Every segment applies
the same search, trader, map, level, state, Kappa and Lightkeeper filters:

| Segment | Membership |
| --- | --- |
| Catalog | Every quest in the profile's dataset, including ignored quests. |
| Available | Derived available **plus** in progress, excluding ignored. |
| Completed | Derived completed, excluding ignored. |
| Locked | Derived locked, excluding ignored. |
| Ignored | The `ignored` flag, whatever the availability or recorded state. |

An ignored quest never appears in Available, Completed or Locked. **Available**
keeps its four ordering criteria (**Level** default, **Trader**, **Map**,
**Name**); the other derived segments sort by name. The derived list is a
single in-memory partition of the `statuses(profileId)` read the workspace
already performed for its counts, so switching segments or filters never issues
an unbounded per-row query.

With nothing available, the view renders an explanatory empty state:
"Nothing is available to start." plus the reason that every remaining quest is
locked, in progress, or completed, with a button back to the catalog. The other
derived segments have their own keyed empty state. The catalog header count
remains `Showing X of Y quests`; derived segments read `N available quests`,
`N completed quests`, `N locked quests` or `N ignored quests` and do not
paginate.

After a status, objective, revert or ignore write in the embedded detail, the
workspace reloads the visible list and both strip counts without losing the
search text, filters, selection or scroll position. A write in a **pushed**
detail route bumps a shell reload token, so the same refresh happens when the
route is popped.

## Unavailable upstream panel

When `QuestRepository.orphanedProgress` returns rows, a panel above the table
lists each quest id, its preserved recorded state and how many objective counts
survive. The panel states that the quests are missing from the active dataset
and excluded from requirement calculations. It never removes the catalog or
turns a missing quest into a fake row; the detail screen has the matching
"Quest unavailable upstream" state.

A quest that exists in another game mode is not listed here: it is excluded
from this profile's catalog by mode scoping and returns when that mode's
profile is active.

## Search and debounce

* Typing waits for 300 ms of idle input before the text reaches the repository.
  Pressing Enter applies the text immediately.
* Search matches quest names case- and diacritic-insensitively, token by token,
  using the data layer's folded search key. `cafe` matches `Café Crème`;
  `punisher` matches both `The Punisher - Part 1` and `- Part 2`.
* A request that fails while rows are already visible keeps those rows and shows
  a retry banner; loading a new query keeps the previous rows under a progress
  bar instead of blanking the screen.
* Every repository request increments a generation counter. A response whose
  generation is no longer current is dropped without touching state, so a slow
  request for an older query cannot overwrite a newer one.
* Clearing the search (the field's clear button, the active `Search:` chip or
  the reset action) cancels a pending debounce.

## Filters

* **Trader** and **map** dropdowns come from caller-supplied
  `QuestFilterOption` lists. The quest dataset stores upstream identifiers
  only; localized display names come from the caller (or fall back to the id).
  This mirrors `CatalogCategoryOption` in the item catalog.
* **Level** is an inclusive upper bound: `Level ≤ 15` keeps quests whose
  required minimum level is at or below 15. Quests with an unknown required
  level are excluded because their gate cannot be proven. The list offers
  spaced bounds so the menu stays keyboard-navigable.
* **State** filters the profile's recorded progress: not started, in progress,
  completed or failed. It is a row of single-select `AppChip` segments; the
  filter still reaches the repository as `QuestFilters.state`, so it does not
  add a derived "available" filter.
* **Kappa** filters on the ingested `tasks.kappaRequired` column. **Lightkeeper**
  filters the bundle payload's `lightkeeperRequired` flag (read from
  `tasks.payload`, not a separate ingested column). **Icebreaker** filters a
  bundle flag for tasks that unlock the map, and **Story** filters the story
  chapters. All four chips stay visible above the list and apply to the catalog
  and every derived segment.
* The current bundle marks every task `lightkeeperRequired: false` and exposes
  no Icebreaker-unlock flag, so those two chips render disabled with an `N/A`
  label and a tooltip. Story chapters are not exposed by tarkov.dev at all, so
  **Story** is always disabled with the tooltip **Not enabled by Tarkov.dev**.
  A future bundle enables the data-backed chips without a UI change.
* Filters combine with **AND**, with each other and with the search text.
* Every active filter appears as a removable `AppChip` token. Removing a token
  changes only that filter. The `Reset` action clears every filter and the
  search field.
* On a phone-sized list column (under 500 px) the requirement chips, dropdowns,
  state chips and the Available ordering row collapse behind a **Filters** button
  showing the active-filter count. The segment and search stay visible; the
  filters are expanded by default on wider layouts and on the wide workspace's
  580 px column.
* Changing any filter resets pagination to offset 0.

## Progress state and badges

`profileId` scopes the progress read and the game mode. With `null` there is no
profile, so every quest reads as not started and the catalog is unscoped. Two
profiles render independent badges; switching the active profile in the app
shell and passing its id is enough to change every badge and the visible task
set. A task whose bundle `gameMode` list does not contain the profile's mode is
absent from the catalog and the available view (a PvE-only quest does not appear
under a regular profile).

When the profile exists the screen also reads `QuestRepository.statuses` once
per reload. That gives each row its derived availability and a required-
objective fraction without a query per row:

| Shown state | Source | `AppStatusBadge` |
| --- | --- | --- |
| Available | derived availability | `available` (success) |
| Locked | derived availability | `locked` (dim) |
| In progress | derived availability | `inProgress` (info) |
| Completed | derived availability | `completed` (accent) |
| Failed | recorded state | `failed` (danger) |
| Not started | recorded state, no profile | `locked`, labelled `Not started` |

The failed override exists because a non-restartable failed quest derives as
locked; the list keeps the more specific failed word and colour. The progress
readout is `satisfied required objectives / required objectives`; optional
objectives are tracked but never enter the denominator.

## Keyboard and focus

The quest list is fully usable without a pointer. Focus order follows the visual
order and every row is exactly one tab stop, not one per cell.

**List view (all segments)**

| Order | Stop | Enter / Space |
|---|---|---|
| 1 | Five segment chips (profile only) | Switches the segment |
| 2 | Search field | Applies the query (Enter) |
| 3 | Kappa, Lightkeeper and Icebreaker chips (skipped when disabled) | Toggles the requirement filter |
| 4 | Trader filter | Opens the trader menu |
| 5 | Map filter | Opens the map menu |
| 6 | Level filter | Opens the level menu |
| 7 | All states + four state chips | Selects that state |
| 8 | Reset (only while filters are active) | Clears every filter |
| 9 | Ordering chips (Available only) | Changes the available order |
| 10 | Offline/status retry (only while a strip is shown) | Re-runs the upstream check |
| 11 | One table or card row per quest | Opens the quest detail |
| 12 | Load more (catalog only, while more rows match) | Appends the next page |

* `Tab` and `Shift+Tab` move through the active view's order and wrap at the
  ends of the screen. The focused row is scrolled into view, even inside the
  virtualised list.
* Rows, chips, buttons, dropdowns and the retry action use `AppFocusRing`: a
  2 px accent outline painted as an overlay, so focus never shifts layout.
  Search inputs use the matching two-pixel accent `focusedBorder`.
* `/` focuses the search field and selects existing text. `Escape` clears a
  non-empty search and returns focus to the screen, so the next `Tab` starts
  from the top again. Both shortcuts work in every segment.
* The list is vertical only; there is no horizontal scrollable for Tab to stop
  on.

## Responsive layout

| Content width | Layout |
| --- | --- |
| `< 1100` | Compact card rows, no header. |
| `1100–1599` | Table: Quest, Trader, Map, Status, Progress. |
| `≥ 1600` | Adds Level and widens the quest cell. |

The list content is capped at `QuestListScreen.maxContentWidth` (1600 logical
pixels) and centred. Desktop rows are 72 px and alternate
`surface`/`background`; compact rows keep the touch-sized card shape.

The workspace uses a separate breakpoint at `QuestWorkspace.splitBreakpoint`
(1600 logical pixels). In the embedded 580 px list the content is always in the
compact layout, so the wide workspace uses card rows even though the standalone
list at 1600 uses the table. The detail pane is capped at 1152 px, matching the
1920 concept; at 1600 the pane is 936 px and the same body keeps its single
column.

## Pagination and virtualization

Rows live in a `ListView.builder`, so only the visible window is built. The
first page is `pageSize` rows; when more rows match, a footer shows
"`loaded` of `total` loaded" and a **Load more** button. Loading a page appends
to the existing list and updates the total count shown in the header. The screen
uses explicit load-more rather than scroll-triggered loading so the interaction
is deterministic and a keyboard user reaches it by tabbing.

## Empty, loading and error states

* **Empty** — the header shows `Showing 0 of 0 quests` and the body repeats the
  active query (for example `No quests match "zzzz".`) with a **Reset filters**
  button. A purely structured empty result names the active filters instead.
* **Loading** — the first load shows a centered spinner plus
  `Loading quests…`; a later query keeps the old rows and adds a
  `LinearProgressIndicator`.
* **Error** — a retry banner appears above the list; rows already loaded stay
  visible, and an initial failure leaves the banner with a retry action while
  the header keeps the catalog context.

## Offline and upstream states (task 8.4)

`QuestListScreen` accepts an optional `UpstreamCheck`, the same presentation
seam the catalog uses. It runs beside the local query and never gates rows.

* **Saved quests plus a failed check** — every row stays; an `AppStatusStrip`
  above the table names the saved data and offers **Retry**.
* **Retry in flight** — the strip switches to `CHECKING FOR UPDATES` and the
  segment, filters, pagination and badges stay usable.
* **Empty catalog plus a failed check** — an explicit **No quests are saved
  yet** state with the local-first explanation and **Retry update**, not the
  generic empty or error screen.
* **Available segment** — the derived list is local, so a failed check keeps
  it. Its empty result has an offline variant that says availability is still
  computed from saved progress and offers both **Retry update** and **Open
  catalog**.
* **Detail route** — `QuestDetailScreen` accepts the same check and shows a
  non-blocking strip above the saved detail. A repository error that is an
  upstream/sync failure renders the offline strip with retry instead of the
  generic error; a corrupt local record keeps the generic error.

## Tests

`app/packages/features/test/quests/quest_list_screen_test.dart` runs against an
in-memory `AppDatabase` seeded with two profiles, fifteen quests (fourteen
shared plus one PvE-only), objective counts and their recorded progress, through
the real `QuestRepository`. It covers the initial load and metadata, debounce
timing, diacritic search, every filter alone, a combined filter, reset,
per-profile badge isolation, the availability/failed badge mapping, the
objective fraction, the 1440 and 1920 table columns, the compact fallback, the
1600 px cap, the empty state with the preserved query and reset, pagination with
load-more, row-tap reporting, game-mode scoping, the populated available view
with ordering, the explanatory available empty state, the unavailable-upstream
panel, and list goldens at 1440 and 1920. No test performs network access.

`quest_offline_test.dart` covers the network states with a failing closure:
populated cache plus offline, retry re-running the check, the available segment
through an outage, the empty-catalog offline state, and the available segment's
offline empty explanation.

`quest_keyboard_test.dart` drives focus with synthetic `Tab`, `Shift+Tab`, `/`,
`Escape` and Enter events only: catalog traversal through segment, search,
filters, state chips, one stop per row and pagination; Shift+Tab wrap; the
segment switching to the available view and handing focus to the ordering
chips; Enter opening the focused quest; keyboard activation of the offline
retry; the `/` and `Escape` shortcuts; and the tokenised ring decoration.

`quest_workspace_test.dart` runs against `quest_workspace_fixture.dart` (twelve
quests, four traders, a completed prerequisite and a locked dependent). It
covers the split at 1600 and 1920, the 84/580/1152 column widths, trader
initials and open counts, row-selection without a route push, preserving search
text and the filtered result count across a selection, Escape to the keyed
empty state, trader filtering and **All**, first-available auto-selection, the
location-panel seam and the 1440 fallback forwarding `onQuestSelected`. Its
1920 golden (`goldens/quest_workspace_1920.png`) loads the bundled Fira/DejaVu
fonts and MaterialIcons through `test/theme/support/load_fonts.dart`.
