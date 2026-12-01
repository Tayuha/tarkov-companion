# Maps

The Maps destination plots the applied map coordinates over the official
[tarkov.dev](https://tarkov.dev) basemap. Tiles are fetched at runtime from
`assets.tarkov.dev` and cached on disk; three maps use the community SVG
basemap instead. No map imagery is bundled or redistributed with the app, and
the plot still works offline once a tile or SVG has been cached.

## Basemap coverage

The bundled configuration is `app/assets/map-config.json`, trimmed from the
`interactive` entry of the tarkov.dev map data (`the-hideout/tarkov-dev`, MIT).
It has 14 groups; alternate names reuse a group:

| Basemap | Maps |
| --- | --- |
| Raster tiles | Customs, Factory (`night-factory`, `infected-factory`), Ground Zero (`ground-zero-21`), Ground Zero Tutorial, Icebreaker, Interchange, The Lab (`the-lab-dark`, `infected-lab`), The Labyrinth, Reserve, Shoreline, Woods |
| Vector SVG | Streets of Tarkov, Lighthouse, Terminal |

Tiles are preferred whenever a group publishes `tilePath`; `svgPath` is used
only for the three vector-only maps. A map whose `normalizedName` matches no
group (for example an unapplied or hand-written fixture) keeps the schematic
coordinate plot described below.

## Projection

The official maps use the Leaflet `CRS.Simple` setup from tarkov.dev. The app
implements the same math in `MapProjection`
(`app/packages/data/lib/src/maps/map_projection.dart`):

1. A game point is `(x, z)`; its `LatLng` is `(lat: z, lng: x)`.
2. Rotate the axes by `coordinateRotation` degrees:
   `rx = x·cos − z·sin`, `ry = x·sin + z·cos`.
3. `LonLat` projects the result to `(lng, lat) = (rx, ry)`.
4. With `transform = [a, b, c, d]`, the zoom-0 map point is
   `(a·rx + b, −c·ry + d)`.

That zoom-0 point is **map space**. It is the only coordinate system the
basemap, marker layers and task pins share: the payload stays in game
coordinates and every draw (and every hit test) calls
`MapProjection.project`. There is no second, hand-maintained pin projection.

At native zoom `z`, Leaflet pixel coordinates are `2^z · mapPoint`; a tile
covers `tileSize / 2^z` map units, and its index is
`floor(2^z · mapPoint / tileSize)`. The plot picks the sharpest native zoom at
or above the current pixels-per-map-unit, clamped to the group's
`minZoom`..`maxZoom`. Tile indices are clamped to the range containing the
configured bounds, so panning never requests a tile the source does not
publish.

On open the plot fits the projected `bounds` from the configuration, not the
geometry union, and clamps pan and zoom to that rectangle. The north arrow is
drawn unrotated for a basemap (the official orientation is already north-up);
the schematic fallback keeps the payload's `coordinateToCardinalRotation`.

## Tile fetching and cache

Tiles and SVGs go through `MapBasemapFetcher`, whose production implementation
wraps `AllowlistedHttpClient`. The only reachable host is the documented
`assets.tarkov.dev`; no host was added to `NetworkAllowlist`.

`MapBasemapCache` stores bytes at:

```
<XDG data>/tarkov_companion/cache/map-tiles/<normalizedName>/<z>/<x>/<y>.png
<XDG data>/tarkov_companion/cache/map-tiles/<normalizedName>/basemap.svg
```

- **Offline first.** A disk hit is served without a request, so a second run
  with no network still shows the basemap.
- **Bounded.** The default budget is 128 MiB. After each write the cache evicts
  least-recently-used files (file modification time is the LRU signal) until
  the directory is at or below the budget. A single file larger than the whole
  budget still renders once but is not retained.
- **Failure safe.** A malformed URL, a transport error or an I/O error is a
  miss; it never throws into the widget tree.
- **Lazy.** Only visible tiles are requested, so a large map does not download
  its whole pyramid on open.
- **No sockets in tests.** Widget and unit tests inject a fake
  `MapBasemapTileSource`; the cache tests use a fake fetcher and a temporary
  directory.

## Vector fallback

`flutter_svg` cannot select layers by id and does not implement CSS selectors,
so the vector source is preprocessed before rasterization:

1. Keep the top-level `<g>` whose `id` equals the group's `svgLayer`, plus any
   group with `data-keep-with-group="<svgLayer>"`. Other top-level groups are
   removed. `<defs>`, `<style>`, gradients and clip paths are retained, because
   the kept groups reference them.
2. Inline the simple class rules from `<style>` (`.land { fill: … }`) into
   presentation attributes, because flutter_svg would otherwise paint classed
   shapes black.
3. Rasterize once into a `ui.Image` (longest side at most 1600 px) and paint it
   into the projected bounds rectangle. Panning and zooming reuse the image.

The SVG covers `svgBounds` when present, otherwise the group's `bounds`; both
are converted with the same projection. The three shipped SVG groups use
`svgLayer = "Ground_Level"` and have no separate `svgBounds`.

If the SVG cannot be fetched or decoded, the plot keeps its grid, shows
**"Vector basemap unavailable."**, and leaves the marker layers and pins
interactive. While it is being fetched or rasterized the plot shows
**"Loading vector basemap…"**.

## Floors

The upstream configuration can carry a `layers` array of floors/overlays.
`MapConfig.floors` parses it, but this iteration deliberately flattens the
bundled asset to the primary `interactive` entry and draws only the main/ground
layer. There is no floor switcher. A later change can select a floor from
`MapConfig.floors` without a data migration; the basemap geometry, cache key
and attribution already sit on one configuration object.

## Attribution

A `Basemap © tarkov.dev · <author>` overlay sits in the lower-left of the plot
for every map with a basemap. Authors are per group in the configuration
(`Shebuka` for the community SVG maps, `TarkovBOT.eu` for Icebreaker,
`Tarkov.dev` for The Lab and The Labyrinth). The app never bundles the artwork;
`NOTICE` records the upstream project, source repository and licences.

## Data contract

The client reads only the local SQLite database for geometry. No map query goes
to the network.

### `MapRepository`

`app/packages/data/lib/src/maps/` exposes:

- `MapRepository.listMaps()` — every `maps` row, ordered by `normalizedName`.
- `MapRepository.findById(id)` and `findByName(name)` — one decoded map. The
  name lookup accepts the display name, the folded `normalizedName` or the id,
  case-insensitively. `find(id:, name:)` prefers the id.
- `MapDetail` — typed view of `maps.payload` with `MapVector3` geometry and the
  display metadata (`description`, `wikiLink`, `players`, `enemies`,
  `raidDuration`, level bounds, `coordinateToCardinalRotation`, `scenePath`).
- Entity collections: `extracts`, `locks`, `transits`, `spawns`,
  `lootContainers`, `lootLoose`, `bosses`, `hazards`, `switches` and
  `stationaryWeapons`.
- `MapBounds` — the tight union of every plotted position and outline vertex,
  plus `MapDetail.bounds`, which pads it by 6% of the larger span so markers do
  not touch the plot edge.
- Loot container labels come from `gameRecords(kind = 'lootContainer')`; boss
  labels come from `gameRecords(kind = 'mob')`. An unknown id falls back to the
  id, so a new upstream record still appears.
- A decoded map is cached for the session. The cache is safe because a dataset
  replacement starts a new app session.

Decoding is tolerant. A malformed payload, an unknown id or an unknown name
becomes an empty map or `null` rather than throwing; that is what lets the plot
show its empty state.

### `MapConfigCatalog`

`MapConfigCatalog.fromJson` parses `app/assets/map-config.json`.
`find(normalizedName)` matches the primary name and every `altNames` entry
case-insensitively, which is how Night Factory, Infected Factory/Lab, The Lab
(Dark) and Ground Zero 21+ reuse their base group. `MapConfig` carries the tile
template, SVG path and layer, transform, rotation, bounds, native zoom range,
tile size, author and optional floors. `MapProjection` is the typed form of the
math above.

### `MapTaskZoneRepository`

`forMap(mapId, states:)` scans `taskObjectives.payload.objectives[*].zones[*]`,
keeps the zones whose `mapId` equals the requested map, and joins the owning
task's name, trader and minimum level. Trader display names come from the local
`traders` table.

- Zone geometry is `position` plus `outline` (a list of `{x,y,z}`). A zone
  without a position falls back to the outline centroid.
- Zones without a `mapId` are counted in `skippedWithoutMapId`; zones for
  another map are counted in `skippedOtherMap`; malformed zones in
  `skippedMalformed`. None of them are plotted on an arbitrary map.
- An unknown map id returns `MapTaskZoneResult.empty`.
- Quest state is passed in by the caller as `Map<String, MapTaskQuestState>`.
  The reader never derives availability and never imports the quest screen.

`forTask(taskId, states:)` returns the same records for one task across every
map. It applies the same joins, sorting and counters, except that zones on other
maps are returned instead of counted in `skippedOtherMap`. This is the read the
quest detail location panel uses before it chooses the first zone's map. An
unknown or blank task id returns `MapTaskZoneResult.empty`.

## Layer groups

The filter panel groups markers into **Loot**, **Enemies** and **Locations**,
and shows a count per group and per leaf. Counts are computed for the selected
map only.

| Group | Leaves |
| --- | --- |
| Loot | Crate, Duffle Bag, Jacket, Toolbox, Weapon Box, Safe, Meds, Key, Valuable, Armor, Weapon Mods, Filing Cabinet, Dead Scav, Other Loot, Loose Loot |
| Enemies | Boss, Black Division (only when the map has such a spawn) |
| Locations | Extraction, Locked Door, Transit, Spawn Point, Quest Item, Miscellaneous |

A leaf is shown only when its count is non-zero for the selected map. Unknown
loot container names fall into **Other Loot** instead of disappearing.
Quest Item locations are objective zones for `plantItem`, `plantQuestItem`,
`mark` and `useItem`. Miscellaneous covers hazards, switches and stationary
weapons.

Toggling a group hides only that group's markers; the other groups and the task
pins stay unchanged. Toggling a leaf hides only that leaf. Groups and leaves
are visual filters, not data filters: no query is re-run.

## Task pins

Task pins come from the same task-zone read:

- A **point** zone (no outline) is a diamond.
- An **outline** zone is drawn as a polygon with the diamond at its anchor.
- Pin colour follows the state: available (success), in progress (info),
  completed (accent), failed (danger), locked (dim). The shape carries the same
  information, so the plot is readable without colour.

Filters:

- **Active only** is on by default and keeps pins whose task is recorded as in
  progress.
- **State** chooses all, available, in progress, completed or failed. It
  combines with Active only, so turn Active only off to inspect available or
  completed pins.
- **Trader** narrows by the joined trader id.
- **Search** matches task name, objective text, trader name and objective type.
- Activating a pin opens a card with the quest, trader, objective, optional and
  level metadata, and an **Open quest** action. The shell routes that action to
  the existing quest detail screen; the map feature never imports it.

Task-pin filters and marker-layer filters are independent. Pins are drawn over
the basemap and remain hit-testable while tiles are still loading or missing.

## Quest focus

`MapScreen` accepts an optional `MapFocusRequest(mapId, taskId, objectiveId,
nonce)`. The shell creates it when a quest objective's map action is pressed.
The screen selects the requested map when it is not current, waits for that
map's zones, selects the pin whose task and objective match, and frames the
zone with `MapPlotController.focus`. The focus method fits the zone bounds with
35% padding, applies the same zoom-to-fit floor and 14× ceiling as the wheel,
and clamps the pan so the configured bounds still cover the viewport.

- A zone at the edge of the map cannot be centred; it is shown as close to the
  centre as the clamp allows.
- A focused pin is drawn even when the active filters exclude its state, so the
  action never lands on an empty plot. Any later filter change clears the
  selection, and **Reset** clears the focused pin.
- `nonce` makes a repeated request for the same objective focus again. The
  screen records the last applied nonce, so a rebuild does not steal the
  viewport back from a pan or zoom.
- An unknown map id or objective is ignored: the screen keeps its current map
  and selection instead of failing the navigation.

The quest detail panel (`QuestMapPanel`) uses the same plot at 260 px. It reads
`forTask`, chooses the first zone's map and plots only that quest's pins on that
map. A quest with no zones shows the compact **No mapped objectives** note. A
quest whose zones span several maps previews the first map only; **Open in map**
sends the exact objective to the full Maps tab, where all of its maps remain
available. The panel uses the supplied `MapBasemap` or loads the bundled
configuration once and disposes it with the widget.

## Plot interaction and states

- Drag pans; the wheel and trackpad pinch zoom around the pointer.
- Zoom is clamped between zoom-to-fit and 14× fit. Panning is clamped so the
  configured bounds always cover the viewport.
- Double-click and the **Reset** control return to zoom-to-fit.
- A map with no coordinates and no basemap shows "No coordinates for this map
  yet."
- Tiles load progressively. A failed tile keeps the grid visible; the rest of
  the basemap still draws.
- The grid is a 1/2/5 × 10ⁿ hairline grid chosen to land near 52 logical pixels.
  It is painted under the basemap and remains the fallback when no tile or SVG
  is available.
- A map with coordinates but no configuration keeps the schematic points; this
  is what the feature tests' fixture maps exercise.

## Dependency choice

`flutter_svg` and `xml` are the only added packages. `flutter_map` and
`latlong2` are deliberately not used: `latlong2` clamps latitude to ±90°, while
the game coordinate space and `CRS.Simple` routinely exceed it, and the
existing plot controller already implements pan, zoom, clamping and pin hit
testing. Keeping the custom controller avoids a second projection path. The
vector renderer is only used to produce a single raster image, so it does not
drive interaction.

## Performance notes

- A map payload is decoded once per map and cached in `MapRepository`; the
  screen builds the layer catalogue once per selected map, not per frame.
- The painter receives only the markers of enabled layers and the filtered
  pins. It does not sort, group or allocate per-marker lists per frame.
- The `CustomPaint` is wrapped in a `RepaintBoundary`; pan and zoom repaint the
  plot without rebuilding the picker or filter sidebars.
- Tiles are requested once per visible index and decoded once; a stable draw
  order keeps shared edges deterministic. At most 240 decoded tiles are kept
  per plot.
- The SVG is rasterized once per map, not per frame.
- Task zones and map geometry are not queried on every pan/zoom event.
