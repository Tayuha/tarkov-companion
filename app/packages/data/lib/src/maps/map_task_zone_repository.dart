import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'map_geometry.dart';
import 'map_task_zone.dart';

/// Reads task objective zones for one map and joins the owning task's label
/// fields and the caller-supplied quest state.
///
/// The quest detail query stays untouched: this repository scans the
/// `taskObjectives.payload` zones directly, which is the only place the map
/// identifiers live. A zone with no `mapId` cannot be attributed to a map and
/// is counted in [MapTaskZoneResult.skippedWithoutMapId] instead of appearing
/// on an arbitrary map.
///
/// Quest state is supplied by the caller as a plain map. The map reader must
/// not depend on the quest screen or re-derive availability, so the feature
/// layer converts `QuestStatus` values into [MapTaskQuestState] once per
/// selection.
final class MapTaskZoneRepository {
  const MapTaskZoneRepository(this._database);

  final AppDatabase _database;

  /// Every zone on [mapId], optionally annotated with recorded task states.
  ///
  /// An unknown [mapId] returns [MapTaskZoneResult.empty]. Tasks missing from
  /// the supplied [states] are reported as [MapTaskQuestState.available].
  Future<MapTaskZoneResult> forMap(
    String mapId, {
    Map<String, MapTaskQuestState> states = const {},
  }) async {
    if (mapId.isEmpty) {
      return MapTaskZoneResult.empty;
    }
    final exists = await _database
        .customSelect(
          'SELECT 1 FROM maps WHERE id = ? LIMIT 1',
          variables: [Variable<String>(mapId)],
          readsFrom: {_database.maps},
        )
        .getSingleOrNull();
    if (exists == null) {
      return MapTaskZoneResult.empty;
    }

    final rows = await _taskObjectiveRows();
    return _collect(rows, mapId: mapId, states: states);
  }

  /// Every zone of [taskId], across every map.
  ///
  /// The quest detail location panel needs the whole set before it can choose
  /// the first zone's map, so unlike [forMap] this does not filter by map. The
  /// joins and counters are otherwise identical: zones without a `mapId` are
  /// counted in [MapTaskZoneResult.skippedWithoutMapId], and a task id that is
  /// not in the applied dataset returns [MapTaskZoneResult.empty].
  ///
  /// A quest with zones on several maps returns them all; callers that draw one
  /// map (the detail panel) keep the zones whose [MapTaskZone.mapId] matches
  /// the map they selected.
  Future<MapTaskZoneResult> forTask(
    String taskId, {
    Map<String, MapTaskQuestState> states = const {},
  }) async {
    if (taskId.isEmpty) {
      return MapTaskZoneResult.empty;
    }
    final exists = await _database
        .customSelect(
          'SELECT 1 FROM tasks WHERE id = ? LIMIT 1',
          variables: [Variable<String>(taskId)],
          readsFrom: {_database.tasks},
        )
        .getSingleOrNull();
    if (exists == null) {
      return MapTaskZoneResult.empty;
    }

    final rows = await _taskObjectiveRows(taskId: taskId);
    return _collect(rows, mapId: null, states: states);
  }

  Future<List<QueryRow>> _taskObjectiveRows({String? taskId}) {
    return _database
        .customSelect(
          taskId == null
              ? 'SELECT t.id AS taskId, t.name AS taskName, t.traderId, '
                    't.minPlayerLevel, o.id AS objectiveId, '
                    'o.type AS objectiveType, o.description AS '
                    'objectiveDescription, o.payload AS payload '
                    'FROM taskObjectives o JOIN tasks t ON t.id = o.taskId '
                    'ORDER BY t.name, o.id, o.rowid'
              : 'SELECT t.id AS taskId, t.name AS taskName, t.traderId, '
                    't.minPlayerLevel, o.id AS objectiveId, '
                    'o.type AS objectiveType, o.description AS '
                    'objectiveDescription, o.payload AS payload '
                    'FROM taskObjectives o JOIN tasks t ON t.id = o.taskId '
                    'WHERE t.id = ? '
                    'ORDER BY t.name, o.id, o.rowid',
          variables: taskId == null ? const [] : [Variable<String>(taskId)],
          readsFrom: {_database.taskObjectives, _database.tasks},
        )
        .get();
  }

  Future<MapTaskZoneResult> _collect(
    List<QueryRow> rows, {
    required String? mapId,
    required Map<String, MapTaskQuestState> states,
  }) async {
    final traderNames = await _traderNames();

    final zones = <MapTaskZone>[];
    var withoutMapId = 0;
    var otherMap = 0;
    var malformed = 0;

    for (final row in rows) {
      final payload = _decodePayload(row.read<String>('payload'));
      final rawZones = payload['zones'];
      if (rawZones is! List<Object?>) {
        continue;
      }
      final taskId = row.read<String>('taskId');
      final taskName = row.read<String>('taskName');
      final traderId = row.read<String?>('traderId');
      final minPlayerLevel = row.read<int?>('minPlayerLevel');
      final objectiveId = row.read<String>('objectiveId');
      final objectiveType = row.read<String>('objectiveType');
      final objectiveDescription =
          _string(payload['description']) ??
          row.read<String>('objectiveDescription');
      final optional = payload['optional'] == true;
      final state = states[taskId] ?? MapTaskQuestState.available;

      for (final rawZone in rawZones) {
        if (rawZone is! Map<Object?, Object?>) {
          malformed++;
          continue;
        }
        final zoneMapId = _string(rawZone['mapId']);
        if (zoneMapId == null) {
          withoutMapId++;
          continue;
        }
        if (mapId != null && zoneMapId != mapId) {
          otherMap++;
          continue;
        }
        final outline = MapVector3.listFromJson(rawZone['outline']);
        final anchor =
            MapVector3.fromJson(rawZone['position']) ?? _centroid(outline);
        if (anchor == null) {
          malformed++;
          continue;
        }
        zones.add(
          MapTaskZone(
            taskId: taskId,
            taskName: taskName,
            traderId: traderId,
            traderName: traderId == null ? null : traderNames[traderId],
            minPlayerLevel: minPlayerLevel,
            objectiveId: objectiveId,
            objectiveType: objectiveType,
            objectiveDescription: objectiveDescription,
            optional: optional,
            zoneId: _string(rawZone['id']) ?? '${objectiveId}_zone',
            mapId: zoneMapId,
            position: anchor,
            outline: outline,
            top: _double(rawZone['top']),
            bottom: _double(rawZone['bottom']),
            state: state,
          ),
        );
      }
    }

    zones.sort((left, right) {
      final byTask = left.taskName.toLowerCase().compareTo(
        right.taskName.toLowerCase(),
      );
      if (byTask != 0) return byTask;
      final byObjective = left.objectiveId.compareTo(right.objectiveId);
      if (byObjective != 0) return byObjective;
      return left.zoneId.compareTo(right.zoneId);
    });

    return MapTaskZoneResult(
      zones: List.unmodifiable(zones),
      skippedWithoutMapId: withoutMapId,
      skippedOtherMap: otherMap,
      skippedMalformed: malformed,
    );
  }

  Future<Map<String, String>> _traderNames() async {
    final rows = await _database.select(_database.traders).get();
    return {for (final row in rows) row.id: row.name};
  }

  Map<Object?, Object?> _decodePayload(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, Object?>) {
        return decoded;
      }
      if (decoded is Map<Object?, Object?>) {
        return decoded;
      }
    } on FormatException {
      // Fall through to the empty payload.
    }
    return const <Object?, Object?>{};
  }
}

MapVector3? _centroid(List<MapVector3> outline) {
  if (outline.isEmpty) {
    return null;
  }
  var x = 0.0;
  var y = 0.0;
  var z = 0.0;
  for (final point in outline) {
    x += point.x;
    y += point.y;
    z += point.z;
  }
  return MapVector3(
    x: x / outline.length,
    y: y / outline.length,
    z: z / outline.length,
  );
}

String? _string(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

double? _double(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
