import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

MapTaskPin _pin(
  String id, {
  List<MapVector3> outline = const [],
  MapTaskQuestState state = MapTaskQuestState.available,
}) {
  const position = MapVector3(x: 0, y: 0, z: 0);
  return MapTaskPin(
    zone: MapTaskZone(
      taskId: 'task-$id',
      taskName: 'Task $id',
      traderId: null,
      traderName: null,
      minPlayerLevel: null,
      objectiveId: 'objective-$id',
      objectiveType: outline.isEmpty ? 'mark' : 'visit',
      objectiveDescription: 'Objective $id',
      optional: false,
      zoneId: id,
      mapId: 'map',
      position: position,
      outline: outline,
      top: 1,
      bottom: 0,
      state: state,
    ),
  );
}

const _square = <MapVector3>[
  MapVector3(x: -5, y: 0, z: -5),
  MapVector3(x: 5, y: 0, z: -5),
  MapVector3(x: 5, y: 0, z: 5),
  MapVector3(x: -5, y: 0, z: 5),
];

void main() {
  late MapPlotController controller;

  setUp(() {
    controller = MapPlotController()
      ..setBounds(
        const MapBounds(minX: -10, minZ: -10, maxX: 10, maxZ: 10),
      )
      ..updateViewport(const Size(200, 200));
  });

  test('point pins stay reachable inside an overlapping zone', () {
    final point = _pin('point');
    final area = _pin('area', outline: _square);

    final hits = hitTestPins(
      const Offset(100, 100),
      pins: [area, point],
      controller: controller,
    );

    expect(hits.map((pin) => pin.zone.zoneId).toList(), ['point', 'area']);
  });

  test('overlapping polygons cycle on repeated taps', () {
    final lower = _pin('lower', outline: _square);
    final upper = _pin('upper', outline: _square);

    final hits = hitTestPins(
      const Offset(100, 100),
      pins: [lower, upper],
      controller: controller,
    );
    // The last painted (upper) is topmost.
    expect(hits.map((pin) => pin.zone.zoneId).toList(), ['upper', 'lower']);

    final first = nextPinHit(hits, null);
    expect(first.zone.zoneId, 'upper');
    final second = nextPinHit(hits, first.id);
    expect(second.zone.zoneId, 'lower');
    final third = nextPinHit(hits, second.id);
    expect(third.zone.zoneId, 'upper');
  });

  test('a tap away from every pin returns no hits', () {
    expect(
      hitTestPins(
        const Offset(5, 5),
        pins: [_pin('point'), _pin('area', outline: _square)],
        controller: controller,
      ),
      isEmpty,
    );
  });
}
