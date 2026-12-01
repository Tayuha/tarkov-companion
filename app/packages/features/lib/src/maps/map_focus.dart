/// Cross-screen request to reveal one task objective on the map.
///
/// The quest detail emits one of these when its objective map action is
/// pressed. The shell owns the request and the Maps tab consumes it, so the
/// quest feature never imports the map screen.
///
/// [nonce] distinguishes two requests for the same objective: pressing the same
/// action again must re-apply the focus even though the ids are unchanged. The
/// consumer records the last applied nonce and ignores a repeat.
library;

import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// A map, task and objective the Maps tab should reveal.
final class MapFocusRequest {
  const MapFocusRequest({
    required this.mapId,
    required this.taskId,
    this.objectiveId,
    this.nonce = 0,
  });

  /// The map to select. An id that is not in the applied dataset is ignored.
  final String mapId;

  /// The task whose pin is selected.
  final String taskId;

  /// The objective whose zone is selected. When omitted, the first zone of
  /// [taskId] on [mapId] is used.
  final String? objectiveId;

  /// Bumped per request so the same target can be focused repeatedly.
  final int nonce;

  @override
  bool operator ==(Object other) =>
      other is MapFocusRequest &&
      other.mapId == mapId &&
      other.taskId == taskId &&
      other.objectiveId == objectiveId &&
      other.nonce == nonce;

  @override
  int get hashCode => Object.hash(mapId, taskId, objectiveId, nonce);

  @override
  String toString() => 'MapFocusRequest($mapId, $taskId, $objectiveId, $nonce)';
}

/// Projects a game-space rectangle into the plot's coordinate space.
///
/// The controller always works in one space: map space when an official
/// [MapProjection] is configured, game space otherwise. Zone bounds come from
/// the data layer in game space, so the feature layer converts all four
/// corners before handing them to `MapPlotController.focus`.
MapBounds projectMapBounds(MapBounds bounds, MapProjection? projection) {
  if (bounds.isEmpty || projection == null) {
    return bounds;
  }
  return MapBounds.fromPoints([
    projection.project(MapVector3(x: bounds.minX, y: 0, z: bounds.minZ)),
    projection.project(MapVector3(x: bounds.minX, y: 0, z: bounds.maxZ)),
    projection.project(MapVector3(x: bounds.maxX, y: 0, z: bounds.minZ)),
    projection.project(MapVector3(x: bounds.maxX, y: 0, z: bounds.maxZ)),
  ]);
}
