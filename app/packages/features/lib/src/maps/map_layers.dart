import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// The three marker groups of the map filter panel.
enum MapLayerGroup { loot, enemies, locations }

extension MapLayerGroupLabel on MapLayerGroup {
  String get label => switch (this) {
    MapLayerGroup.loot => 'Loot',
    MapLayerGroup.enemies => 'Enemies',
    MapLayerGroup.locations => 'Locations',
  };
}

/// The non-colour visual roles a marker can use.
///
/// The painter maps these to [AppTokens] so no map widget stores a colour
/// literal. The names describe meaning, not a palette value.
enum MapTone { accent, info, success, danger, value, muted, dim }

/// How a point marker is drawn.
enum MapMarkerShape { dot, square, diamond, triangle, cross, ring }

/// One drawable marker on the schematic plot.
final class MapMarker {
  const MapMarker({
    required this.id,
    required this.group,
    required this.categoryId,
    required this.label,
    required this.position,
    this.outline = const [],
    this.shape = MapMarkerShape.dot,
    this.tone = MapTone.muted,
  });

  final String id;
  final MapLayerGroup group;

  /// Leaf filter id, e.g. `loot-crate` or `location-extraction`.
  final String categoryId;
  final String label;
  final MapVector3 position;
  final List<MapVector3> outline;
  final MapMarkerShape shape;
  final MapTone tone;

  bool get hasOutline => outline.length >= 3;

  @override
  String toString() => 'MapMarker($id, $categoryId)';
}

/// One leaf filter: a labelled set of markers within a group.
final class MapLayerCategory {
  const MapLayerCategory({
    required this.id,
    required this.group,
    required this.label,
    required this.icon,
    required this.markers,
  });

  final String id;
  final MapLayerGroup group;
  final String label;
  final IconData icon;
  final List<MapMarker> markers;

  int get count => markers.length;

  @override
  String toString() => 'MapLayerCategory($id, $count)';
}

/// The grouped marker layers for one selected map.
final class MapLayerCatalog {
  const MapLayerCatalog({required this.categories});

  /// Builds the loot, enemy and location layers for [map].
  ///
  /// Task-item locations come from [zones]; the task-pin overlay is built
  /// separately so it can keep its own quest-state filters.
  factory MapLayerCatalog.forMap(
    MapDetail map, {
    List<MapTaskZone> zones = const [],
  }) {
    final categories = <MapLayerCategory>[
      ..._lootCategories(map),
      ..._enemyCategories(map),
      ..._locationCategories(map, zones),
    ];
    return MapLayerCatalog(categories: List.unmodifiable(categories));
  }

  /// Every non-empty leaf filter, in panel order.
  final List<MapLayerCategory> categories;

  /// Categories in [group].
  List<MapLayerCategory> forGroup(MapLayerGroup group) => [
    for (final category in categories)
      if (category.group == group) category,
  ];

  /// Total marker count of [group].
  int countForGroup(MapLayerGroup group) {
    var total = 0;
    for (final category in categories) {
      if (category.group == group) {
        total += category.count;
      }
    }
    return total;
  }

  /// Every marker in every category, for a map with no filters disabled.
  List<MapMarker> get allMarkers => [
    for (final category in categories) ...category.markers,
  ];

  /// Markers whose category is enabled.
  List<MapMarker> markersFor(Set<String> disabledCategories) => [
    for (final category in categories)
      if (!disabledCategories.contains(category.id)) ...category.markers,
  ];

  MapLayerCategory? categoryById(String id) {
    for (final category in categories) {
      if (category.id == id) {
        return category;
      }
    }
    return null;
  }
}

const _lootDefinitions = <(String, String, IconData)>[
  ('crate', 'Crate', Icons.inventory_2_outlined),
  ('duffle', 'Duffle Bag', Icons.work_outline),
  ('jacket', 'Jacket', Icons.checkroom),
  ('toolbox', 'Toolbox', Icons.handyman_outlined),
  ('weapon-box', 'Weapon Box', Icons.gps_fixed),
  ('safe', 'Safe', Icons.lock_outline),
  ('meds', 'Meds', Icons.medical_services_outlined),
  ('key', 'Key', Icons.vpn_key_outlined),
  ('valuable', 'Valuable', Icons.diamond_outlined),
  ('armor', 'Armor', Icons.shield_outlined),
  ('weapon-mods', 'Weapon Mods', Icons.settings_outlined),
  ('filing-cabinet', 'Filing Cabinet', Icons.table_rows_outlined),
  ('dead-scav', 'Dead Scav', Icons.person_off_outlined),
  ('other', 'Other Loot', Icons.category_outlined),
  ('loose', 'Loose Loot', Icons.grain),
];

List<MapLayerCategory> _lootCategories(MapDetail map) {
  final bySlug = <String, List<MapMarker>>{
    for (final definition in _lootDefinitions) definition.$1: <MapMarker>[],
  };

  for (final (index, point) in map.lootContainers.indexed) {
    final slug = lootCategorySlug(point.label);
    bySlug[slug]!.add(
      MapMarker(
        id: 'loot:$index:${point.lootContainerId}',
        group: MapLayerGroup.loot,
        categoryId: 'loot-$slug',
        label: point.label,
        position: point.position,
        shape: MapMarkerShape.square,
        tone: MapTone.value,
      ),
    );
  }

  for (final (index, loose) in map.lootLoose.indexed) {
    bySlug['loose']!.add(
      MapMarker(
        id: 'loose:$index',
        group: MapLayerGroup.loot,
        categoryId: 'loot-loose',
        label: 'Loose loot (${loose.itemIds.length} items)',
        position: loose.position,
        shape: MapMarkerShape.dot,
        tone: MapTone.value,
      ),
    );
  }

  return [
    for (final (slug, label, icon) in _lootDefinitions)
      if (bySlug[slug]!.isNotEmpty)
        MapLayerCategory(
          id: 'loot-$slug',
          group: MapLayerGroup.loot,
          label: label,
          icon: icon,
          markers: List.unmodifiable(bySlug[slug]!),
        ),
  ];
}

/// Maps a loot container display name onto the reference filter category.
///
/// Unknown names fall into `Other Loot`, so a new upstream container still
/// appears without a client release.
String lootCategorySlug(String label) {
  final lower = label.toLowerCase();
  if (lower.contains('duffle')) return 'duffle';
  if (lower.contains('jacket')) return 'jacket';
  if (lower.contains('toolbox')) return 'toolbox';
  if (lower.contains('weapon box') || lower.contains('weapon case')) {
    return 'weapon-box';
  }
  if (lower.contains('safe')) return 'safe';
  if (lower.contains('medbag') ||
      lower.contains('medcase') ||
      lower.contains('medical')) {
    return 'meds';
  }
  if (lower.contains('key')) return 'key';
  if (lower.contains('cash register') ||
      lower.contains('valuable') ||
      lower.contains("shturman's stash")) {
    return 'valuable';
  }
  if (lower.contains('armor') || lower.contains('armour')) return 'armor';
  if (lower.contains('mod')) return 'weapon-mods';
  if (lower.contains('drawer') ||
      lower.contains('filing') ||
      lower.contains('pc block')) {
    return 'filing-cabinet';
  }
  if (lower.contains('dead') ||
      lower.contains('body') ||
      lower.contains('corpse')) {
    return 'dead-scav';
  }
  if (lower.contains('crate') ||
      lower.contains('box') ||
      lower.contains('cache') ||
      lower.contains('barrel') ||
      lower.contains('suitcase')) {
    return 'crate';
  }
  return 'other';
}

List<MapLayerCategory> _enemyCategories(MapDetail map) {
  final bossMarkers = <MapMarker>[];
  final blackDivisionMarkers = <MapMarker>[];
  for (final boss in map.bosses) {
    final blackDivision = isBlackDivisionBoss(boss.mobId, boss.label);
    final target = blackDivision ? blackDivisionMarkers : bossMarkers;
    for (final (index, position) in boss.spawnPositions.indexed) {
      target.add(
        MapMarker(
          id: 'boss:${boss.mobId}:$index',
          group: MapLayerGroup.enemies,
          categoryId: blackDivision ? 'enemy-black-division' : 'enemy-boss',
          label: boss.label,
          position: position,
          shape: MapMarkerShape.triangle,
          tone: MapTone.danger,
        ),
      );
    }
  }
  return [
    if (bossMarkers.isNotEmpty)
      MapLayerCategory(
        id: 'enemy-boss',
        group: MapLayerGroup.enemies,
        label: 'Boss',
        icon: Icons.warning_amber_outlined,
        markers: List.unmodifiable(bossMarkers),
      ),
    if (blackDivisionMarkers.isNotEmpty)
      MapLayerCategory(
        id: 'enemy-black-division',
        group: MapLayerGroup.enemies,
        label: 'Black Division',
        icon: Icons.security_outlined,
        markers: List.unmodifiable(blackDivisionMarkers),
      ),
  ];
}

/// Whether a boss record belongs to the Black Division group.
bool isBlackDivisionBoss(String mobId, String label) {
  final id = mobId.toLowerCase();
  final name = label.toLowerCase();
  return id.contains('blackdiv') || name.contains('black div');
}

List<MapLayerCategory> _locationCategories(
  MapDetail map,
  List<MapTaskZone> zones,
) {
  final extraction = <MapMarker>[];
  for (final (index, value) in map.extracts.indexed) {
    extraction.add(
      MapMarker(
        id: 'extract:$index:${value.id}',
        group: MapLayerGroup.locations,
        categoryId: 'location-extraction',
        label: value.name,
        position: value.position,
        outline: value.outline,
        shape: MapMarkerShape.ring,
        tone: MapTone.accent,
      ),
    );
  }

  final locks = <MapMarker>[];
  for (final (index, value) in map.locks.indexed) {
    locks.add(
      MapMarker(
        id: 'lock:$index:${value.id}',
        group: MapLayerGroup.locations,
        categoryId: 'location-locked-door',
        label: value.keyId == null ? 'Locked door' : 'Locked: ${value.keyId}',
        position: value.position,
        shape: MapMarkerShape.cross,
        tone: MapTone.muted,
      ),
    );
  }

  final transits = <MapMarker>[];
  for (final (index, value) in map.transits.indexed) {
    transits.add(
      MapMarker(
        id: 'transit:$index:${value.id}',
        group: MapLayerGroup.locations,
        categoryId: 'location-transit',
        label: value.description ?? 'Transit',
        position: value.position,
        outline: value.outline,
        shape: MapMarkerShape.triangle,
        tone: MapTone.info,
      ),
    );
  }

  final spawns = <MapMarker>[];
  for (final (index, value) in map.spawns.indexed) {
    spawns.add(
      MapMarker(
        id: 'spawn:$index',
        group: MapLayerGroup.locations,
        categoryId: 'location-spawn',
        label: value.sides.isEmpty
            ? 'Spawn point'
            : 'Spawn: ${value.sides.join(' / ')}',
        position: value.position,
        shape: MapMarkerShape.dot,
        tone: MapTone.dim,
      ),
    );
  }

  final questItems = <MapMarker>[];
  for (final (index, zone) in zones.indexed) {
    if (!zone.isQuestItemZone) {
      continue;
    }
    questItems.add(
      MapMarker(
        id: 'zone-item:$index:${zone.taskId}:${zone.objectiveId}',
        group: MapLayerGroup.locations,
        categoryId: 'location-quest-item',
        label: zone.objectiveDescription,
        position: zone.position,
        outline: zone.outline,
        shape: MapMarkerShape.square,
        tone: MapTone.accent,
      ),
    );
  }

  final misc = <MapMarker>[
    for (final (index, value) in map.hazards.indexed)
      MapMarker(
        id: 'hazard:$index:${value.id}',
        group: MapLayerGroup.locations,
        categoryId: 'location-misc',
        label: value.name ?? value.hazardType ?? 'Hazard',
        position: value.position,
        outline: value.outline,
        shape: MapMarkerShape.triangle,
        tone: MapTone.danger,
      ),
    for (final (index, value) in map.switches.indexed)
      MapMarker(
        id: 'switch:$index:${value.id}',
        group: MapLayerGroup.locations,
        categoryId: 'location-misc',
        label: value.name ?? 'Switch',
        position: value.position,
        outline: value.outline,
        shape: MapMarkerShape.square,
        tone: MapTone.info,
      ),
    for (final (index, value) in map.stationaryWeapons.indexed)
      MapMarker(
        id: 'weapon:$index:${value.id}',
        group: MapLayerGroup.locations,
        categoryId: 'location-misc',
        label: 'Stationary weapon',
        position: value.position,
        shape: MapMarkerShape.cross,
        tone: MapTone.muted,
      ),
  ];

  return [
    if (extraction.isNotEmpty)
      MapLayerCategory(
        id: 'location-extraction',
        group: MapLayerGroup.locations,
        label: 'Extraction',
        icon: Icons.logout,
        markers: List.unmodifiable(extraction),
      ),
    if (locks.isNotEmpty)
      MapLayerCategory(
        id: 'location-locked-door',
        group: MapLayerGroup.locations,
        label: 'Locked Door',
        icon: Icons.lock_outline,
        markers: List.unmodifiable(locks),
      ),
    if (transits.isNotEmpty)
      MapLayerCategory(
        id: 'location-transit',
        group: MapLayerGroup.locations,
        label: 'Transit',
        icon: Icons.swap_horiz,
        markers: List.unmodifiable(transits),
      ),
    if (spawns.isNotEmpty)
      MapLayerCategory(
        id: 'location-spawn',
        group: MapLayerGroup.locations,
        label: 'Spawn Point',
        icon: Icons.my_location,
        markers: List.unmodifiable(spawns),
      ),
    if (questItems.isNotEmpty)
      MapLayerCategory(
        id: 'location-quest-item',
        group: MapLayerGroup.locations,
        label: 'Quest Item',
        icon: Icons.task_alt,
        markers: List.unmodifiable(questItems),
      ),
    if (misc.isNotEmpty)
      MapLayerCategory(
        id: 'location-misc',
        group: MapLayerGroup.locations,
        label: 'Miscellaneous',
        icon: Icons.more_horiz,
        markers: List.unmodifiable(misc),
      ),
  ];
}

/// Converts a derived quest status into the map pin state.
///
/// The shell uses this adapter so the map feature does not need the quest
/// screen or the availability engine.
MapTaskQuestState mapTaskQuestStateOf(QuestStatus status) {
  if (status.recordedState == QuestProgressState.completed) {
    return MapTaskQuestState.completed;
  }
  if (status.recordedState == QuestProgressState.failed) {
    return MapTaskQuestState.failed;
  }
  if (status.recordedState == QuestProgressState.inProgress) {
    return MapTaskQuestState.inProgress;
  }
  return status.isAvailable
      ? MapTaskQuestState.available
      : MapTaskQuestState.locked;
}

/// One task objective zone prepared for the plot and the pin card.
final class MapTaskPin {
  const MapTaskPin({required this.zone});

  final MapTaskZone zone;

  String get id => '${zone.taskId}:${zone.objectiveId}:${zone.zoneId}';

  bool get isPoint => zone.isPoint;

  MapTone get tone => switch (zone.state) {
    MapTaskQuestState.available => MapTone.success,
    MapTaskQuestState.inProgress => MapTone.info,
    MapTaskQuestState.completed => MapTone.accent,
    MapTaskQuestState.failed => MapTone.danger,
    MapTaskQuestState.locked => MapTone.dim,
  };

  @override
  String toString() => 'MapTaskPin($id, ${zone.state})';
}

/// The state chip values of the task-pin filter.
enum MapTaskStateFilter {
  all,
  available,
  inProgress,
  completed,
  failed;

  String get label => switch (this) {
    MapTaskStateFilter.all => 'All',
    MapTaskStateFilter.available => 'Available',
    MapTaskStateFilter.inProgress => 'In progress',
    MapTaskStateFilter.completed => 'Completed',
    MapTaskStateFilter.failed => 'Failed',
  };
}

/// Task-pin visibility rules.
///
/// `activeOnly` is the default: it keeps pins for quests that are available or
/// in progress, i.e. tasks the player can act on. Completed, failed and locked
/// pins require turning it off or choosing a state chip.
final class MapTaskFilters {
  const MapTaskFilters({
    this.activeOnly = true,
    this.state = MapTaskStateFilter.all,
    this.traderId,
    this.search = '',
  });

  final bool activeOnly;
  final MapTaskStateFilter state;
  final String? traderId;
  final String search;

  bool get hasTrader => traderId != null && traderId!.isNotEmpty;
  bool get hasSearch => search.trim().isNotEmpty;

  MapTaskFilters copyWith({
    bool? activeOnly,
    MapTaskStateFilter? state,
    Object? traderId = _unset,
    String? search,
  }) => MapTaskFilters(
    activeOnly: activeOnly ?? this.activeOnly,
    state: state ?? this.state,
    traderId: identical(traderId, _unset) ? this.traderId : traderId as String?,
    search: search ?? this.search,
  );

  MapTaskFilters withActiveOnly(bool value) => copyWith(activeOnly: value);

  MapTaskFilters withState(MapTaskStateFilter value) => copyWith(state: value);

  MapTaskFilters withTrader(String? value) => copyWith(traderId: value);

  MapTaskFilters withSearch(String value) => copyWith(search: value);

  bool matches(MapTaskZone zone) {
    if (activeOnly &&
        zone.state != MapTaskQuestState.available &&
        zone.state != MapTaskQuestState.inProgress) {
      return false;
    }
    final stateMatches = switch (state) {
      MapTaskStateFilter.all => true,
      MapTaskStateFilter.available => zone.state == MapTaskQuestState.available,
      MapTaskStateFilter.inProgress =>
        zone.state == MapTaskQuestState.inProgress,
      MapTaskStateFilter.completed => zone.state == MapTaskQuestState.completed,
      MapTaskStateFilter.failed => zone.state == MapTaskQuestState.failed,
    };
    if (!stateMatches) {
      return false;
    }
    if (hasTrader && zone.traderId != traderId) {
      return false;
    }
    final needle = search.trim().toLowerCase();
    if (needle.isEmpty) {
      return true;
    }
    return zone.taskName.toLowerCase().contains(needle) ||
        zone.objectiveDescription.toLowerCase().contains(needle) ||
        (zone.traderName?.toLowerCase().contains(needle) ?? false) ||
        zone.objectiveTypeLabel.toLowerCase().contains(needle);
  }
}

/// Filters [zones] and wraps each match as a pin.
List<MapTaskPin> visibleTaskPins(
  List<MapTaskZone> zones,
  MapTaskFilters filters,
) => List.unmodifiable([
  for (final zone in zones)
    if (filters.matches(zone)) MapTaskPin(zone: zone),
]);

const _unset = Object();
