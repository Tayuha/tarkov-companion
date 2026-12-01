import 'package:drift/drift.dart';

/// The drift schema of the local Tarkov Companion database.
///
/// The schema is split in two halves (design D4):
///
/// * **Game data** — owned by the bundle pipeline and replaced wholesale on a
///   dataset refresh. Every table is keyed by an upstream identifier and keeps
///   the complete JSONL record in a `payload` column next to the columns the UI
///   queries. Game-data tables may reference each other with foreign keys.
/// * **Player data** — owned by the app and never touched by ingestion. Player
///   tables must not declare a foreign key onto a game-data table, so deleting
///   or replacing a dataset can never remove progress.
///
/// Column names are written in `camelCase` to match the bundle record fields
/// (`docs/data-bundles.md`), so ingestion maps a record field to a column
/// without a name translation. Timestamps are drift `DateTimeColumn`s, stored
/// as Unix epoch seconds.
///
/// Adding or changing a table requires `schemaVersion` to move forward in
/// `AppDatabase` and the generated code to be rebuilt; see `docs/schema.md`.

// ---------------------------------------------------------------------------
// Game data (replaceable, written by ingestion, never authoring player rows)
// ---------------------------------------------------------------------------

/// Bookkeeping for applied datasets: one row per `(mode, dataset)`.
///
/// The primary key makes applying a dataset idempotent — ingestion upserts the
/// row and a second apply of the same checksum is a no-op.
@DataClassName('DatasetState')
class DatasetStates extends Table {
  @override
  String get tableName => 'datasetState';

  /// Game mode: `regular`, `pve` or `pvp-season`.
  TextColumn get mode => text().named('mode')();

  /// Bundle dataset name: `items`, `tasks`, `traders`, ...
  TextColumn get dataset => text().named('dataset')();

  /// SHA-256 of the compressed dataset file that was applied.
  TextColumn get checksum => text().named('checksum')();

  /// `datasets[].schemaVersion` of the applied bundle entry.
  IntColumn get schemaVersion => integer().named('schemaVersion')();

  /// Number of JSONL records applied, for diagnostics.
  IntColumn get records => integer().named('records')();

  /// Upstream timestamp of the applied content, when the manifest provides it.
  DateTimeColumn get sourceUpdatedAt =>
      dateTime().named('sourceUpdatedAt').nullable()();

  /// When this client applied the dataset.
  DateTimeColumn get appliedAt => dateTime().named('appliedAt')();

  @override
  Set<Column<Object>> get primaryKey => {mode, dataset};
}

/// The last manifest seen for each game mode, used by the sync layer.
///
/// This is client-owned bookkeeping, like [DatasetStates], not ingested game
/// data. It keeps the raw manifest body exactly as received so a `304 Not
/// Modified` can return the cached document without a second request, plus the
/// validators needed for the next conditional request (`ETag` and
/// `Last-Modified`).
///
/// [contentHash] is the SHA-256 of the raw manifest bytes. It is what decides
/// whether the document actually changed: a `200` with the same body but a new
/// `ETag` updates the validators and [lastCheckedAt] without moving
/// [lastChangedAt].
@DataClassName('RemoteManifestRecord')
class RemoteManifests extends Table {
  @override
  String get tableName => 'remoteManifest';

  /// Game mode: `regular`, `pve` or `pvp-season`.
  TextColumn get mode => text().named('mode')();

  /// HTTP `ETag` from the last successful fetch, when the response had one.
  TextColumn get etag => text().named('etag').nullable()();

  /// HTTP `Last-Modified` from the last successful fetch, when present.
  TextColumn get lastModified => text().named('lastModified').nullable()();

  /// The raw manifest document exactly as received (a UTF-8 JSON object).
  TextColumn get manifestJson => text().named('manifestJson')();

  /// The manifest's `generatedAt`, verbatim, as a diagnostic.
  TextColumn get manifestGeneratedAt =>
      text().named('manifestGeneratedAt').nullable()();

  /// When this client last asked the server about this mode's manifest.
  DateTimeColumn get lastCheckedAt => dateTime().named('lastCheckedAt')();

  /// When the manifest body last changed, or `null` before the first change.
  DateTimeColumn get lastChangedAt =>
      dateTime().named('lastChangedAt').nullable()();

  /// Lowercase hex SHA-256 of the raw manifest bytes.
  TextColumn get contentHash => text().named('contentHash')();

  @override
  Set<Column<Object>> get primaryKey => {mode};
}

/// Catalog items, one row per `item` record.
///
/// The item table is the only game-data table that the catalog queries
/// directly; everything type-specific lives in [payload]. `items_fts` is an
/// FTS5 external-content index over the three text columns, created in
/// `AppDatabase.migration` and kept in sync by triggers.
@DataClassName('Item')
@TableIndex(name: 'itemsNormalizedName', columns: {#normalizedName})
@TableIndex(name: 'itemsLastLowPrice', columns: {#lastLowPrice})
@TableIndex(name: 'itemsAvg24hPrice', columns: {#avg24hPrice})
class Items extends Table {
  @override
  String get tableName => 'items';

  /// Upstream item id (`items[].id`).
  TextColumn get id => text().named('id')();

  /// Display name, localized by the pipeline.
  TextColumn get name => text().named('name')();

  /// Short display name (`M4A1`).
  TextColumn get shortName => text().named('shortName')();

  /// Diacritic-free, lower-case search key from the bundle.
  TextColumn get normalizedName => text().named('normalizedName')();

  /// Weight in kilograms.
  RealColumn get weight => real().named('weight').nullable()();

  /// Grid width in slots.
  IntColumn get width => integer().named('width').nullable()();

  /// Grid height in slots.
  IntColumn get height => integer().named('height').nullable()();

  /// Trader-independent base price in roubles.
  IntColumn get basePrice => integer().named('basePrice').nullable()();

  /// Flea-market 24 h average, `price.avg24h`.
  IntColumn get avg24hPrice => integer().named('avg24hPrice').nullable()();

  /// Latest flea-market low, `price.lastLow`.
  IntColumn get lastLowPrice => integer().named('lastLowPrice').nullable()();

  /// 48 h flea price change as a percentage, `price.change48hPercent`.
  RealColumn get changeLast48hPercent =>
      real().named('changeLast48hPercent').nullable()();

  /// When the newest price snapshot was observed, `price.observedAt`.
  ///
  /// This is the price's own observation time, not the time the dataset was
  /// applied (`datasetState.appliedAt`): a bundle can be reloaded without
  /// upstream observing a new price. `null` means the bundle carried no
  /// observation, which the freshness policy reports as unknown.
  DateTimeColumn get priceObservedAt =>
      dateTime().named('priceObservedAt').nullable()();

  /// Icon URL.
  TextColumn get iconLink => text().named('iconLink').nullable()();

  /// Grid image URL.
  TextColumn get gridImageLink => text().named('gridImageLink').nullable()();

  /// Minimum player level the flea market requires for this item.
  ///
  /// The bundle's `minLevelForFlea`; `0` means no level requirement. Nullable
  /// because a row migrated from schema v4 has no value until the next `items`
  /// bundle is applied. Eligibility itself is [fleaEligible], not this number:
  /// a level-gated item is still sellable on the flea market.
  IntColumn get minLevelForFlea =>
      integer().named('minLevelForFlea').nullable()();

  /// Whether the item may appear on the flea market (`types` excludes
  /// `noFlea`).
  ///
  /// Nullable for the same reason as [minLevelForFlea]: a row migrated from
  /// schema v4 is "unknown" rather than silently guessed as eligible. Catalog
  /// filters only match rows with an explicit `true`/`false`.
  BoolColumn get fleaEligible => boolean().named('fleaEligible').nullable()();

  /// The complete bundle record as canonical JSON.
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Item type tags (`gun`, `ammo`, `mods`, `noFlea`, ...), one row per tag.
///
/// Types are a multi-valued field, so filtering by one is an indexed join
/// instead of a `LIKE` over a JSON column or a full-table scan. `type` is the
/// bundle's `types[]` value verbatim. The key on [itemId] references [Items] and
/// cascades because both sides are game data replaced by the same `items`
/// dataset (design D4); no player table references this one.
@DataClassName('ItemType')
@TableIndex(name: 'itemTypesType', columns: {#type})
class ItemTypes extends Table {
  @override
  String get tableName => 'itemTypes';

  /// Owning item.
  TextColumn get itemId => text()
      .named('itemId')
      .references(Items, #id, onDelete: KeyAction.cascade)();

  /// Bundle `types[]` value.
  TextColumn get type => text().named('type')();

  @override
  Set<Column<Object>> get primaryKey => {itemId, type};
}

/// Item category memberships from either category tree, one row per pair.
///
/// An item carries several `categoryIds` (the in-game hierarchy, including
/// ancestor categories) and `handbookCategoryIds` (the handbook tree). They are
/// distinct namespaces, so [categoryKind] selects which one a row belongs to;
/// a UI category filter must pass the same kind it renders.
@DataClassName('ItemCategory')
@TableIndex(
  name: 'itemCategoriesCategory',
  columns: {#categoryKind, #categoryId},
)
class ItemCategories extends Table {
  @override
  String get tableName => 'itemCategories';

  /// Owning item.
  TextColumn get itemId => text()
      .named('itemId')
      .references(Items, #id, onDelete: KeyAction.cascade)();

  /// Category id from the bundle's `categoryIds` or `handbookCategoryIds`.
  TextColumn get categoryId => text().named('categoryId')();

  /// `item` for `categoryIds`, `handbook` for `handbookCategoryIds`.
  TextColumn get categoryKind => text().named('categoryKind')();

  @override
  Set<Column<Object>> get primaryKey => {itemId, categoryId, categoryKind};
}

/// Quests, one row per `task` record. Objectives are split into
/// [TaskObjectives]; the rest of the record stays in [payload].
@DataClassName('Task')
@TableIndex(name: 'tasksTraderId', columns: {#traderId})
@TableIndex(name: 'tasksMapId', columns: {#mapId})
@TableIndex(name: 'tasksMinPlayerLevel', columns: {#minPlayerLevel})
class Tasks extends Table {
  @override
  String get tableName => 'tasks';

  /// Upstream task id.
  TextColumn get id => text().named('id')();

  /// Localized quest name.
  TextColumn get name => text().named('name')();

  /// Trader that gives the quest.
  TextColumn get traderId => text().named('traderId').nullable()();

  /// Primary map of the quest, when upstream provides one.
  TextColumn get mapId => text().named('mapId').nullable()();

  /// Minimum player level required to accept the quest.
  IntColumn get minPlayerLevel =>
      integer().named('minPlayerLevel').nullable()();

  /// Experience reward. Upstream may send `null`.
  IntColumn get experience => integer().named('experience').nullable()();

  /// Whether the quest counts towards the Kappa container.
  BoolColumn get kappaRequired =>
      boolean().named('kappaRequired').withDefault(const Constant(false))();

  /// The complete bundle record as canonical JSON.
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Quest objectives, split out of the task record so the tracker can query and
/// index them. `payload` holds the complete objective object.
///
/// This is a game-data table: the foreign key to [Tasks] is allowed (and
/// cascades on delete) because both sides are replaced by ingestion. No player
/// table references this one with a foreign key.
@DataClassName('TaskObjective')
@TableIndex(name: 'taskObjectivesTaskId', columns: {#taskId})
class TaskObjectives extends Table {
  @override
  String get tableName => 'taskObjectives';

  /// Upstream objective id.
  TextColumn get id => text().named('id')();

  /// Owning task; cascades when the task row is replaced.
  TextColumn get taskId => text()
      .named('taskId')
      .references(Tasks, #id, onDelete: KeyAction.cascade)();

  /// Objective type (`shoot`, `findItem`, `visit`, ...).
  TextColumn get type => text().named('type')();

  /// Localized objective description.
  TextColumn get description =>
      text().named('description').withDefault(const Constant(''))();

  /// Required count for countable objectives; `null` for binary ones.
  IntColumn get count => integer().named('count').nullable()();

  /// The complete bundle record as canonical JSON.
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Traders, one row per `trader` record.
@DataClassName('Trader')
@TableIndex(name: 'tradersNormalizedName', columns: {#normalizedName})
class Traders extends Table {
  @override
  String get tableName => 'traders';

  TextColumn get id => text().named('id')();
  TextColumn get name => text().named('name')();
  TextColumn get normalizedName => text().named('normalizedName')();
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Hideout stations, one row per `hideoutStation` record.
@DataClassName('HideoutStation')
class HideoutStations extends Table {
  @override
  String get tableName => 'hideoutStations';

  TextColumn get id => text().named('id')();
  TextColumn get name => text().named('name')();
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Hideout crafts, one row per `craft` record.
@DataClassName('Craft')
@TableIndex(name: 'craftsStationId', columns: {#stationId})
@TableIndex(name: 'craftsProductItemId', columns: {#productItemId})
class Crafts extends Table {
  @override
  String get tableName => 'crafts';

  TextColumn get id => text().named('id')();
  TextColumn get stationId => text().named('stationId')();
  TextColumn get productItemId => text().named('productItemId')();
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Trader barters, one row per `barter` record.
@DataClassName('Barter')
class Barters extends Table {
  @override
  String get tableName => 'barters';

  TextColumn get id => text().named('id')();
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Maps, one row per `map` record.
///
/// The row class is named `TarkovMap` so it does not shadow `dart:core`'s
/// `Map` in generated code.
@DataClassName('TarkovMap')
@TableIndex(name: 'mapsNormalizedName', columns: {#normalizedName})
class Maps extends Table {
  @override
  String get tableName => 'maps';

  TextColumn get id => text().named('id')();
  TextColumn get name => text().named('name')();
  TextColumn get normalizedName => text().named('normalizedName')();
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Bundle records that have no dedicated table yet, keyed by record kind and id.
///
/// The bundle carries auxiliary collections (`itemCategory`, `armorMaterial`,
/// `achievement`, `mob`, ...) that the UI does not query yet. Storing them here
/// keeps a whole-dataset replacement lossless: a future feature can start
/// reading them without a client release that had to re-download the bundle.
/// [payload] is the complete record as canonical JSON, exactly like the
/// dedicated tables.
///
/// `kind` is part of the primary key because upstream ids are only unique
/// within a kind (for example a `questItem` and an `achievement` may share an
/// upstream id namespace but are different records).
@DataClassName('GameRecord')
@TableIndex(name: 'gameRecordsKind', columns: {#kind})
class GameRecords extends Table {
  @override
  String get tableName => 'gameRecords';

  /// Bundle record discriminator (`itemCategory`, `achievement`, ...).
  TextColumn get kind => text().named('kind')();

  /// Upstream identifier of the record.
  TextColumn get id => text().named('id')();

  /// The complete bundle record as canonical JSON.
  TextColumn get payload => text().named('payload')();

  @override
  Set<Column<Object>> get primaryKey => {kind, id};
}

/// Cached per-item price history. This is game data (a cache), refreshed on
/// demand rather than by dataset ingestion.
///
/// There is deliberately no foreign key to [Items]: deleting and re-inserting
/// the item dataset must neither fail nor wipe a cached history, and the
/// history is invalidated by its own TTL instead.
@DataClassName('PriceHistoryEntry')
@TableIndex(name: 'priceHistoryItemId', columns: {#itemId})
class PriceHistory extends Table {
  @override
  String get tableName => 'priceHistory';

  TextColumn get itemId => text().named('itemId')();
  DateTimeColumn get observedAt => dateTime().named('observedAt')();
  IntColumn get price => integer().named('price')();
  IntColumn get priceMin => integer().named('priceMin').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {itemId, observedAt};
}

// ---------------------------------------------------------------------------
// Player data (durable, never cascaded from game data)
// ---------------------------------------------------------------------------

/// One profile per game mode. Progress is scoped to a profile.
///
/// Player data: this table has no foreign key onto any game-data table.
@DataClassName('Profile')
class Profiles extends Table {
  @override
  String get tableName => 'profiles';

  /// Profile id. Stable for the lifetime of the profile.
  TextColumn get id => text().named('id')();

  /// `regular`, `pve` or `pvp-season`; at most one profile per mode.
  TextColumn get gameMode => text().named('gameMode').unique()();

  /// Player level recorded by the user.
  IntColumn get playerLevel =>
      integer().named('playerLevel').withDefault(const Constant(1))();

  DateTimeColumn get createdAt => dateTime().named('createdAt')();
  DateTimeColumn get updatedAt => dateTime().named('updatedAt')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Recorded quest state for a profile.
///
/// `questId` intentionally has no foreign key: a quest that disappears from the
/// dataset keeps its recorded state (spec: "Quest removed upstream"), and a
/// dataset refresh can never delete progress. The foreign key to [Profiles]
/// cascades because both sides are player data.
@DataClassName('QuestProgressEntry')
@TableIndex(name: 'questProgressQuestId', columns: {#questId})
class QuestProgress extends Table {
  @override
  String get tableName => 'questProgress';

  TextColumn get profileId => text()
      .named('profileId')
      .references(Profiles, #id, onDelete: KeyAction.cascade)();

  /// Upstream quest id; may reference a quest absent from the current dataset.
  TextColumn get questId => text().named('questId')();

  /// `in-progress`, `completed` or `failed`. Availability (locked/available) is
  /// derived and never stored. An ignored quest with no recorded state stores
  /// `not-started` so the ignore flag can exist without inventing progress.
  TextColumn get state => text().named('state')();

  /// Whether the profile hides this quest from derived views.
  ///
  /// Ignoring preserves the recorded [state] and objective counts; it is a
  /// presentation preference, not a progress state.
  BoolColumn get ignored =>
      boolean().named('ignored').withDefault(const Constant(false))();

  DateTimeColumn get updatedAt => dateTime().named('updatedAt')();

  @override
  Set<Column<Object>> get primaryKey => {profileId, questId};
}

/// Recorded counts for countable quest objectives.
///
/// Like [QuestProgress], `questId` and `objectiveId` have no foreign key onto
/// game data.
@DataClassName('ObjectiveProgressEntry')
@TableIndex(name: 'objectiveProgressQuestId', columns: {#questId})
class ObjectiveProgress extends Table {
  @override
  String get tableName => 'objectiveProgress';

  TextColumn get profileId => text()
      .named('profileId')
      .references(Profiles, #id, onDelete: KeyAction.cascade)();

  TextColumn get questId => text().named('questId')();
  TextColumn get objectiveId => text().named('objectiveId')();

  /// Recorded count, clamped to the objective's required count by the tracker.
  IntColumn get count =>
      integer().named('count').withDefault(const Constant(0))();

  DateTimeColumn get updatedAt => dateTime().named('updatedAt')();

  @override
  Set<Column<Object>> get primaryKey => {profileId, questId, objectiveId};
}

/// Manually completed steps of a Tarkov ending path, scoped to a profile.
///
/// Only completed steps are stored: turning a step off deletes its row. The
/// composite primary key makes a toggle idempotent for one profile and also
/// scopes every query to a profile without a separate index. The foreign key
/// to [Profiles] cascades because both sides are player data; `endingId` and
/// `stepId` deliberately have no foreign key onto any bundled asset.
@DataClassName('EndingProgressEntry')
class EndingProgress extends Table {
  @override
  String get tableName => 'endingProgress';

  TextColumn get profileId => text()
      .named('profileId')
      .references(Profiles, #id, onDelete: KeyAction.cascade)();

  /// Stable ending id from `app/assets/endings.json`.
  TextColumn get endingId => text().named('endingId')();

  /// Stable step id from `app/assets/endings.json`.
  TextColumn get stepId => text().named('stepId')();

  /// Always `true` today; kept so a future state can distinguish a recorded
  /// step without deleting the row.
  BoolColumn get done =>
      boolean().named('done').withDefault(const Constant(true))();

  DateTimeColumn get updatedAt => dateTime().named('updatedAt')();

  @override
  Set<Column<Object>> get primaryKey => {profileId, endingId, stepId};
}

/// One hideout level a profile has built.
///
/// Only built levels are stored: unbuilt means "no row", which avoids a
/// second state column and keeps the table small. The composite primary key
/// `(profileId, stationId, level)` makes a build idempotent and scopes every
/// query to one profile. [stationId] and [level] deliberately have no foreign
/// key onto `hideoutStations`: a dataset refresh can neither delete progress
/// nor fail because a station was renamed upstream. The key to [Profiles]
/// cascades because both sides are player data.
@DataClassName('HideoutLevelEntry')
@TableIndex(
  name: 'hideoutLevelsStation',
  columns: {#profileId, #stationId},
)
class HideoutLevels extends Table {
  @override
  String get tableName => 'hideoutLevels';

  TextColumn get profileId => text()
      .named('profileId')
      .references(Profiles, #id, onDelete: KeyAction.cascade)();

  /// Upstream station id; may reference a station absent from the dataset.
  TextColumn get stationId => text().named('stationId')();

  /// One-based level number within the station.
  IntColumn get level => integer().named('level')();

  /// When the user marked the level built. Diagnostic only; availability never
  /// depends on it.
  DateTimeColumn get builtAt => dateTime().named('builtAt')();

  @override
  Set<Column<Object>> get primaryKey => {profileId, stationId, level};
}

/// Key/value store for app preferences (active profile, auto-update, metered
/// behavior, freshness threshold). Values are strings so a preference keeps its
/// meaning across schema versions.
@DataClassName('AppSetting')
class AppSettings extends Table {
  @override
  String get tableName => 'appSettings';

  TextColumn get key => text().named('key')();
  TextColumn get value => text().named('value')();

  @override
  Set<Column<Object>> get primaryKey => {key};
}
