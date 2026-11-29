/// Typed read models for one applied map.
///
/// A [MapDetail] is decoded from the `maps.payload` record exactly as the
/// bundle pipeline published it. Every entity keeps world coordinates and, for
/// area features, the original outline. The feature layer decides how to draw
/// them; this model never contains colours, fonts or widget data.
///
/// Decoding is tolerant: a missing or malformed optional field becomes an
/// absent entity rather than an exception. Ingestion already rejects a
/// malformed bundle, so this only protects against a hand-written or partially
/// migrated row.
library;

import 'map_geometry.dart';

/// One row of the `maps` table, without the payload.
final class MapSummary {
  const MapSummary({
    required this.id,
    required this.name,
    required this.normalizedName,
  });

  final String id;
  final String name;

  /// The bundle's folded search key.
  final String normalizedName;

  @override
  bool operator ==(Object other) =>
      other is MapSummary &&
      other.id == id &&
      other.name == name &&
      other.normalizedName == normalizedName;

  @override
  int get hashCode => Object.hash(id, name, normalizedName);

  @override
  String toString() => 'MapSummary($id, $name)';
}

/// A map with its decoded geometry, labels and display metadata.
final class MapDetail {
  MapDetail({
    required this.summary,
    required this.kind,
    required this.description,
    required this.wikiLink,
    required this.players,
    required this.enemies,
    required this.raidDuration,
    required this.minPlayerLevel,
    required this.maxPlayerLevel,
    required this.coordinateToCardinalRotation,
    required this.scenePath,
    required this.extracts,
    required this.locks,
    required this.transits,
    required this.spawns,
    required this.lootContainers,
    required this.lootLoose,
    required this.bosses,
    required this.hazards,
    required this.switches,
    required this.stationaryWeapons,
  }) : geometryBounds = _boundsOf(
         extracts: extracts,
         locks: locks,
         transits: transits,
         spawns: spawns,
         lootContainers: lootContainers,
         lootLoose: lootLoose,
         bosses: bosses,
         hazards: hazards,
         switches: switches,
         stationaryWeapons: stationaryWeapons,
       ),
       bounds = _boundsOf(
         extracts: extracts,
         locks: locks,
         transits: transits,
         spawns: spawns,
         lootContainers: lootContainers,
         lootLoose: lootLoose,
         bosses: bosses,
         hazards: hazards,
         switches: switches,
         stationaryWeapons: stationaryWeapons,
       ).padded(boundsPadding);

  /// Fraction of the larger world span added around the tight geometry.
  static const double boundsPadding = 0.06;

  /// Default rotation, in degrees, when the payload omits it.
  static const double defaultCardinalRotation = 0;

  final MapSummary summary;
  final String? kind;
  final String? description;
  final String? wikiLink;
  final String? players;
  final List<String> enemies;
  final int? raidDuration;
  final int? minPlayerLevel;
  final int? maxPlayerLevel;

  /// Degrees the world axes must rotate to put cardinal north up.
  final double coordinateToCardinalRotation;

  final String? scenePath;

  final List<MapExtract> extracts;
  final List<MapLock> locks;
  final List<MapTransit> transits;
  final List<MapSpawn> spawns;
  final List<MapLootPoint> lootContainers;
  final List<MapLootLoose> lootLoose;
  final List<MapBoss> bosses;
  final List<MapHazard> hazards;
  final List<MapSwitch> switches;
  final List<MapStationaryWeapon> stationaryWeapons;

  /// The tight union of every plotted position and outline vertex.
  final MapBounds geometryBounds;

  /// [geometryBounds] grown by [boundsPadding]; what the plot fits.
  final MapBounds bounds;

  String get id => summary.id;
  String get name => summary.name;
  String get normalizedName => summary.normalizedName;

  /// Whether the map has no geometry to plot at all.
  bool get isEmpty => geometryBounds.isEmpty;

  /// Whether any marker-producing feature exists.
  bool get hasMarkers => !isEmpty;

  /// Every distinct loot container id on the map, sorted by id.
  List<String> get lootContainerIds => List.unmodifiable(
    (lootContainers.map((point) => point.lootContainerId).toSet().toList()
      ..sort()),
  );

  @override
  String toString() =>
      'MapDetail($id, $name, extracts: ${extracts.length}, '
      'loot: ${lootContainers.length}, bosses: ${bosses.length})';
}

/// An extraction point and its walk-in outline.
final class MapExtract {
  const MapExtract({
    required this.id,
    required this.name,
    required this.faction,
    required this.position,
    required this.outline,
    required this.top,
    required this.bottom,
    required this.switchId,
    required this.switchIds,
    required this.transferItemId,
    required this.transferItemCount,
  });

  final String id;
  final String name;

  /// `pmc` or `scav`, when the payload carries a faction.
  final String? faction;
  final MapVector3 position;
  final List<MapVector3> outline;
  final double? top;
  final double? bottom;

  /// The single switch id form some payloads use.
  final String? switchId;

  /// The list form newer payloads use.
  final List<String> switchIds;
  final String? transferItemId;
  final int? transferItemCount;

  @override
  String toString() => 'MapExtract($id, $name)';
}

/// A locked door or container.
final class MapLock {
  const MapLock({
    required this.id,
    required this.keyId,
    required this.lockType,
    required this.needsPower,
    required this.position,
  });

  final String id;
  final String? keyId;
  final String? lockType;
  final bool needsPower;
  final MapVector3 position;

  @override
  String toString() => 'MapLock($id, ${lockType ?? 'lock'})';
}

/// A transit to another map.
final class MapTransit {
  const MapTransit({
    required this.id,
    required this.description,
    required this.targetMapId,
    required this.conditions,
    required this.position,
    required this.outline,
    required this.top,
    required this.bottom,
  });

  final String id;
  final String? description;
  final String? targetMapId;
  final String? conditions;
  final MapVector3 position;
  final List<MapVector3> outline;
  final double? top;
  final double? bottom;

  @override
  String toString() => 'MapTransit($id, $description)';
}

/// A player or Scav spawn point.
final class MapSpawn {
  const MapSpawn({
    required this.position,
    required this.categories,
    required this.sides,
    required this.zoneName,
  });

  final MapVector3 position;
  final List<String> categories;
  final List<String> sides;
  final String? zoneName;

  @override
  String toString() => 'MapSpawn($position, ${sides.join('|')})';
}

/// One loot container instance with its display label.
final class MapLootPoint {
  const MapLootPoint({
    required this.lootContainerId,
    required this.label,
    required this.position,
  });

  /// Upstream `lootContainer` record id.
  final String lootContainerId;

  /// Display name from `gameRecords(kind = 'lootContainer')`; falls back to
  /// [lootContainerId] when the record is absent.
  final String label;
  final MapVector3 position;

  @override
  String toString() => 'MapLootPoint($lootContainerId, $position)';
}

/// One loose-loot pile with the item ids it can contain.
final class MapLootLoose {
  const MapLootLoose({required this.itemIds, required this.position});

  final List<String> itemIds;
  final MapVector3 position;

  @override
  String toString() => 'MapLootLoose(${itemIds.length} items, $position)';
}

/// A boss and the named locations it can spawn at.
final class MapBoss {
  const MapBoss({
    required this.mobId,
    required this.label,
    required this.spawnChance,
    required this.locations,
  });

  /// Upstream `mob` record id.
  final String mobId;

  /// Display name from `gameRecords(kind = 'mob')`; falls back to [mobId].
  final String label;

  /// Chance the boss spawns at all; `null` when absent.
  final double? spawnChance;
  final List<MapBossLocation> locations;

  /// Every spawn point across [locations], in payload order.
  List<MapVector3> get spawnPositions => List.unmodifiable([
    for (final location in locations) ...location.positions,
  ]);

  @override
  String toString() => 'MapBoss($mobId, $label)';
}

/// One named spawn location of a boss.
final class MapBossLocation {
  const MapBossLocation({
    required this.name,
    required this.chance,
    required this.spawnKey,
    required this.positions,
  });

  final String? name;
  final double? chance;
  final String? spawnKey;
  final List<MapVector3> positions;

  @override
  String toString() => 'MapBossLocation($name, ${positions.length} positions)';
}

/// A minefield, sniper zone or other hazard area.
final class MapHazard {
  const MapHazard({
    required this.id,
    required this.name,
    required this.hazardType,
    required this.position,
    required this.outline,
    required this.top,
    required this.bottom,
  });

  final String id;
  final String? name;
  final String? hazardType;
  final MapVector3 position;
  final List<MapVector3> outline;
  final double? top;
  final double? bottom;

  @override
  String toString() => 'MapHazard($id, $hazardType)';
}

/// A power switch or other interactive switch.
final class MapSwitch {
  const MapSwitch({
    required this.id,
    required this.name,
    required this.switchType,
    required this.position,
    required this.outline,
  });

  final String id;
  final String? name;
  final String? switchType;
  final MapVector3 position;
  final List<MapVector3> outline;

  @override
  String toString() => 'MapSwitch($id, $name)';
}

/// A stationary weapon emplacement.
final class MapStationaryWeapon {
  const MapStationaryWeapon({required this.id, required this.position});

  final String id;
  final MapVector3 position;

  @override
  String toString() => 'MapStationaryWeapon($id, $position)';
}

/// Decodes a `maps.payload` object into a [MapDetail].
///
/// [summary] supplies the columns; [lootLabels] and [mobLabels] are the display
/// names from `gameRecords`, keyed by upstream id.
MapDetail decodeMapDetail({
  required MapSummary summary,
  required Map<Object?, Object?> payload,
  required Map<String, String> lootLabels,
  required Map<String, String> mobLabels,
}) {
  final extracts = <MapExtract>[];
  for (final entry in _maps(payload['extracts'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    extracts.add(
      MapExtract(
        id: _string(entry['id']) ?? 'extract-${extracts.length}',
        name: _string(entry['name']) ?? 'Extraction',
        faction: _string(entry['faction']),
        position: position,
        outline: MapVector3.listFromJson(entry['outline']),
        top: _double(entry['top']),
        bottom: _double(entry['bottom']),
        switchId: _string(entry['switch']),
        switchIds: _strings(entry['switches']),
        transferItemId: _map(entry['transferItem'])?['itemId'] is String
            ? _string(_map(entry['transferItem'])?['itemId'])
            : null,
        transferItemCount: _int(_map(entry['transferItem'])?['count']),
      ),
    );
  }

  final locks = <MapLock>[];
  for (final entry in _maps(payload['locks'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    locks.add(
      MapLock(
        id: _string(entry['id']) ?? 'lock-${locks.length}',
        keyId: _string(entry['key']) ?? _string(entry['keyId']),
        lockType: _string(entry['lockType']),
        needsPower: entry['needsPower'] == true,
        position: position,
      ),
    );
  }

  final transits = <MapTransit>[];
  for (final entry in _maps(payload['transits'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    transits.add(
      MapTransit(
        id: _string(entry['id']) ?? 'transit-${transits.length}',
        description: _string(entry['description']) ?? _string(entry['name']),
        targetMapId: _string(entry['map']) ?? _string(entry['mapId']),
        conditions: _string(entry['conditions']),
        position: position,
        outline: MapVector3.listFromJson(entry['outline']),
        top: _double(entry['top']),
        bottom: _double(entry['bottom']),
      ),
    );
  }

  final spawns = <MapSpawn>[];
  for (final entry in _maps(payload['spawns'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    spawns.add(
      MapSpawn(
        position: position,
        categories: _strings(entry['categories']),
        sides: _strings(entry['sides']),
        zoneName: _string(entry['zoneName']),
      ),
    );
  }

  final lootContainers = <MapLootPoint>[];
  for (final entry in _maps(payload['lootContainers'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    final containerId =
        _string(entry['lootContainer']) ??
        _string(entry['lootContainerId']) ??
        '';
    lootContainers.add(
      MapLootPoint(
        lootContainerId: containerId,
        label: lootLabels[containerId] ?? containerId,
        position: position,
      ),
    );
  }

  final lootLoose = <MapLootLoose>[];
  for (final entry in _maps(payload['lootLoose'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    lootLoose.add(
      MapLootLoose(
        itemIds: _strings(entry['itemIds'] ?? entry['items']),
        position: position,
      ),
    );
  }

  final bosses = <MapBoss>[];
  for (final entry in _maps(payload['bosses'])) {
    final mobId = _string(entry['mob']) ?? _string(entry['mobId']) ?? '';
    if (mobId.isEmpty) {
      continue;
    }
    final locations = <MapBossLocation>[];
    for (final location in _maps(entry['spawnLocations'])) {
      locations.add(
        MapBossLocation(
          name: _string(location['name']),
          chance: _double(location['chance']),
          spawnKey: _string(location['spawnKey']),
          positions: MapVector3.listFromJson(location['positions']),
        ),
      );
    }
    bosses.add(
      MapBoss(
        mobId: mobId,
        label: mobLabels[mobId] ?? mobId,
        spawnChance: _double(entry['spawnChance']),
        locations: List.unmodifiable(locations),
      ),
    );
  }

  final hazards = <MapHazard>[];
  for (final entry in _maps(payload['hazards'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    hazards.add(
      MapHazard(
        id: _string(entry['id']) ?? 'hazard-${hazards.length}',
        name: _string(entry['name']),
        hazardType: _string(entry['hazardType']),
        position: position,
        outline: MapVector3.listFromJson(entry['outline']),
        top: _double(entry['top']),
        bottom: _double(entry['bottom']),
      ),
    );
  }

  final switches = <MapSwitch>[];
  for (final entry in _maps(payload['switches'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    switches.add(
      MapSwitch(
        id: _string(entry['id']) ?? 'switch-${switches.length}',
        name: _string(entry['name']),
        switchType: _string(entry['switchType']),
        position: position,
        outline: MapVector3.listFromJson(entry['outline']),
      ),
    );
  }

  final stationaryWeapons = <MapStationaryWeapon>[];
  for (final entry in _maps(payload['stationaryWeapons'])) {
    final position = MapVector3.fromJson(entry['position']);
    if (position == null) {
      continue;
    }
    stationaryWeapons.add(
      MapStationaryWeapon(
        id:
            _string(entry['stationaryWeapon']) ??
            _string(entry['stationaryWeaponId']) ??
            'weapon-${stationaryWeapons.length}',
        position: position,
      ),
    );
  }

  return MapDetail(
    summary: summary,
    kind: _string(payload['kind']),
    description: _string(payload['description']),
    wikiLink: _string(payload['wikiLink'] ?? payload['wiki']),
    players: _string(payload['players']) ?? _players(payload['players']),
    enemies: _strings(payload['enemies']),
    raidDuration: _int(payload['raidDuration']),
    minPlayerLevel: _int(payload['minPlayerLevel']),
    maxPlayerLevel: _int(payload['maxPlayerLevel']),
    coordinateToCardinalRotation:
        _double(payload['coordinateToCardinalRotation']) ??
        MapDetail.defaultCardinalRotation,
    scenePath: _string(payload['scenePath']),
    extracts: List.unmodifiable(extracts),
    locks: List.unmodifiable(locks),
    transits: List.unmodifiable(transits),
    spawns: List.unmodifiable(spawns),
    lootContainers: List.unmodifiable(lootContainers),
    lootLoose: List.unmodifiable(lootLoose),
    bosses: List.unmodifiable(bosses),
    hazards: List.unmodifiable(hazards),
    switches: List.unmodifiable(switches),
    stationaryWeapons: List.unmodifiable(stationaryWeapons),
  );
}

MapBounds _boundsOf({
  required List<MapExtract> extracts,
  required List<MapLock> locks,
  required List<MapTransit> transits,
  required List<MapSpawn> spawns,
  required List<MapLootPoint> lootContainers,
  required List<MapLootLoose> lootLoose,
  required List<MapBoss> bosses,
  required List<MapHazard> hazards,
  required List<MapSwitch> switches,
  required List<MapStationaryWeapon> stationaryWeapons,
}) {
  final points = <MapVector3>[
    for (final extract in extracts) ...[extract.position, ...extract.outline],
    for (final lock in locks) lock.position,
    for (final transit in transits) ...[transit.position, ...transit.outline],
    for (final spawn in spawns) spawn.position,
    for (final point in lootContainers) point.position,
    for (final loose in lootLoose) loose.position,
    for (final boss in bosses) ...boss.spawnPositions,
    for (final hazard in hazards) ...[hazard.position, ...hazard.outline],
    for (final switchPoint in switches) ...[
      switchPoint.position,
      ...switchPoint.outline,
    ],
    for (final weapon in stationaryWeapons) weapon.position,
  ];
  return MapBounds.fromPoints(points);
}

Map<Object?, Object?>? _map(Object? value) {
  if (value is Map<Object?, Object?>) {
    return value;
  }
  return null;
}

Iterable<Map<Object?, Object?>> _maps(Object? value) sync* {
  if (value is! List<Object?>) {
    return;
  }
  for (final entry in value) {
    final map = _map(entry);
    if (map != null) {
      yield map;
    }
  }
}

String? _string(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

String? _players(Object? value) {
  if (value is num) {
    return '${value.toInt()}';
  }
  return null;
}

int? _int(Object? value) =>
    value is num && value.isFinite ? value.toInt() : null;

double? _double(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

List<String> _strings(Object? value) {
  if (value is! List<Object?>) {
    return const [];
  }
  final result = <String>[];
  for (final entry in value) {
    if (entry is String && entry.isNotEmpty) {
      result.add(entry);
    }
  }
  return List.unmodifiable(result);
}
