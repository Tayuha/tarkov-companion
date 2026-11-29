/// Task objective zones projected onto one map.
///
/// The quest bundle stores a zone per objective and map:
/// `objectives[*].zones[*]` with `id`, `mapId`, `position`, `outline`, `top`
/// and `bottom`. This read model joins those zones with the owning task's
/// name, trader and level so the map can draw pins without loading the whole
/// quest detail.
library;

import 'map_geometry.dart';

/// The state a caller supplies for a task.
///
/// The map reader does not derive availability; that stays in the quest
/// domain. The feature layer converts a `QuestStatus` into one of these values
/// and passes the resulting map in.
enum MapTaskQuestState {
  /// Not started, and (when the caller derived it) every gate is met.
  available,

  /// Recorded as in progress.
  inProgress,

  /// Recorded as completed.
  completed,

  /// Recorded as failed.
  failed,

  /// Not startable yet. Only a caller that derived availability can set this.
  locked,
}

/// One zone of one objective, on one map.
final class MapTaskZone {
  const MapTaskZone({
    required this.taskId,
    required this.taskName,
    required this.traderId,
    required this.traderName,
    required this.minPlayerLevel,
    required this.objectiveId,
    required this.objectiveType,
    required this.objectiveDescription,
    required this.optional,
    required this.zoneId,
    required this.mapId,
    required this.position,
    required this.outline,
    required this.top,
    required this.bottom,
    required this.state,
  });

  final String taskId;
  final String taskName;
  final String? traderId;

  /// Display name from the local `traders` table; falls back to [traderId].
  final String? traderName;
  final int? minPlayerLevel;

  final String objectiveId;

  /// `visit`, `plantItem`, `plantQuestItem`, `mark`, `shoot`, `useItem`, ...
  final String objectiveType;
  final String objectiveDescription;
  final bool optional;

  final String zoneId;
  final String mapId;

  /// The zone's anchor point. Zones without one use the outline centroid.
  final MapVector3 position;

  /// The walk-in polygon, empty for a point zone.
  final List<MapVector3> outline;
  final double? top;
  final double? bottom;
  final MapTaskQuestState state;

  /// Whether the zone is a point rather than an area.
  bool get isPoint => outline.isEmpty;

  /// The zone's plotted rectangle, including the anchor and every vertex.
  MapBounds get bounds => MapBounds.fromPoints([position, ...outline]);

  /// Display label for the objective type.
  String get objectiveTypeLabel => switch (objectiveType) {
    'visit' => 'Visit',
    'plantItem' => 'Plant item',
    'plantQuestItem' => 'Plant quest item',
    'mark' => 'Mark',
    'shoot' => 'Shoot',
    'useItem' => 'Use item',
    _ => objectiveType.isEmpty ? 'Objective' : objectiveType,
  };

  /// Whether this objective is a quest-item placement or use action.
  ///
  /// The Locations / Quest Item layer uses this subset; the task-pin overlay
  /// still draws every zone according to its filters.
  bool get isQuestItemZone => const {
    'plantItem',
    'plantQuestItem',
    'mark',
    'useItem',
  }.contains(objectiveType);

  @override
  String toString() =>
      'MapTaskZone($taskId/$objectiveId/$zoneId, $objectiveType, $state)';
}

/// The zones for one map plus the counters for zones that were skipped.
final class MapTaskZoneResult {
  const MapTaskZoneResult({
    required this.zones,
    this.skippedWithoutMapId = 0,
    this.skippedOtherMap = 0,
    this.skippedMalformed = 0,
  });

  /// No zones; what an unknown map id returns.
  static const MapTaskZoneResult empty = MapTaskZoneResult(zones: []);

  final List<MapTaskZone> zones;

  /// Zones with no `mapId`, which cannot be attributed to any map.
  final int skippedWithoutMapId;

  /// Zones belonging to a different map.
  final int skippedOtherMap;

  /// Zones whose payload had neither a valid position nor an outline.
  final int skippedMalformed;

  bool get isEmpty => zones.isEmpty;
  int get length => zones.length;
}
