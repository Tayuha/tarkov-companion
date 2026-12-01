import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

import '../support/map_screen_fixture.dart';
import '../theme/support/load_fonts.dart';

const _focusOtherMap = 'map-focus-other';
const _focusOtherTask = 'task-focus-other';
const _focusOtherObjective = 'objective-focus-other';
const _focusOtherZone = 'zone-focus-other';

/// Adds a second map with one task zone, so a focus request has to switch maps.
Future<void> _seedFocusMap(AppDatabase database) async {
  await database.customStatement(
    'INSERT INTO maps (id, name, normalizedName, payload) VALUES (?, ?, ?, ?)',
    [
      _focusOtherMap,
      'Focus Other',
      'zz-focus-other',
      jsonEncode({
        'kind': 'map',
        'coordinateToCardinalRotation': 0,
        'extracts': [
          {
            'id': 'focus-extract',
            'name': 'Focus Gate',
            'position': {'x': 100, 'y': 0, 'z': 100},
          },
        ],
      }),
    ],
  );
  await database.customStatement(
    'INSERT INTO tasks (id, name, mapId, minPlayerLevel, payload) '
    'VALUES (?, ?, ?, ?, ?)',
    [
      _focusOtherTask,
      'Focus Other Quest',
      _focusOtherMap,
      1,
      jsonEncode({'normalizedName': 'focus-other-quest'}),
    ],
  );
  await database.customStatement(
    'INSERT INTO taskObjectives (id, taskId, type, description, payload) '
    'VALUES (?, ?, ?, ?, ?)',
    [
      _focusOtherObjective,
      _focusOtherTask,
      'visit',
      'Visit the other map',
      jsonEncode({
        'id': _focusOtherObjective,
        'type': 'visit',
        'description': 'Visit the other map',
        'zones': [
          {
            'id': _focusOtherZone,
            'mapId': _focusOtherMap,
            'position': {'x': 100, 'y': 0, 'z': 100},
            'outline': <Object?>[],
          },
        ],
      }),
    ],
  );
}

void main() {
  late AppDatabase database;
  late MapRepository maps;
  late MapTaskZoneRepository taskZones;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadDesignFonts();
  });

  setUp(() async {
    database = await openMapFixtureDatabase();
    maps = MapRepository(database);
    taskZones = MapTaskZoneRepository(database);
  });

  tearDown(() => database.close());

  Future<void> pumpMap(
    WidgetTester tester, {
    String? initialMapId = mapFixtureCustoms,
    Size size = const Size(1440, 900),
    ValueChanged<String>? onOpenQuest,
    MapFocusRequest? focus,
  }) async {
    await tester.binding.setSurfaceSize(size);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.view.reset();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: MapScreen(
            maps: maps,
            taskZones: taskZones,
            questStates: mapFixtureStates,
            onOpenQuest: onOpenQuest,
            initialMapId: initialMapId,
            focus: focus,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  MapPlot plot(WidgetTester tester) =>
      tester.widget<MapPlot>(find.byKey(const Key('map-plot')));

  int countGroup(WidgetTester tester, MapLayerGroup group) =>
      plot(tester).markers.where((marker) => marker.group == group).length;

  testWidgets('renders the picker, grouped counts and every marker layer', (
    tester,
  ) async {
    await pumpMap(tester);

    expect(find.byKey(const Key('map-title')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('map-title'))).data,
      'Fixture Customs',
    );
    expect(find.text('Fixture Customs'), findsWidgets);
    expect(find.text('10-12 players · 40 min · Level 0+'), findsOneWidget);

    expect(find.byKey(const Key('map-layer-group-count-loot')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('map-layer-group-count-loot')))
          .data,
      '15',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const Key('map-layer-group-count-enemies')))
          .data,
      '3',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const Key('map-layer-group-count-locations')),
          )
          .data,
      '8',
    );

    expect(countGroup(tester, MapLayerGroup.loot), 15);
    expect(countGroup(tester, MapLayerGroup.enemies), 3);
    expect(countGroup(tester, MapLayerGroup.locations), 8);

    // The reference categories are present when the fixture has a container.
    for (final id in const [
      'loot-crate',
      'loot-duffle',
      'loot-jacket',
      'loot-toolbox',
      'loot-weapon-box',
      'loot-safe',
      'loot-meds',
      'loot-valuable',
      'loot-armor',
      'loot-filing-cabinet',
      'loot-dead-scav',
      'loot-other',
      'loot-loose',
      'enemy-boss',
      'enemy-black-division',
      'location-extraction',
      'location-locked-door',
      'location-transit',
      'location-spawn',
      'location-quest-item',
      'location-misc',
    ]) {
      expect(find.byKey(ValueKey('map-layer-$id')), findsOneWidget, reason: id);
    }
  });

  testWidgets('toggling the Loot group removes only its markers', (
    tester,
  ) async {
    await pumpMap(tester);
    final enemiesBefore = countGroup(tester, MapLayerGroup.enemies);
    final locationsBefore = countGroup(tester, MapLayerGroup.locations);

    await tester.ensureVisible(find.byKey(const Key('map-layer-group-loot')));
    await tester.tap(find.byKey(const Key('map-layer-group-loot')));
    await tester.pumpAndSettle();

    expect(countGroup(tester, MapLayerGroup.loot), 0);
    expect(countGroup(tester, MapLayerGroup.enemies), enemiesBefore);
    expect(countGroup(tester, MapLayerGroup.locations), locationsBefore);
  });

  testWidgets('toggling a leaf keeps the rest of its group', (tester) async {
    await pumpMap(tester);
    final before = countGroup(tester, MapLayerGroup.loot);

    await tester.ensureVisible(find.byKey(const Key('map-layer-loot-safe')));
    await tester.tap(find.byKey(const Key('map-layer-loot-safe')));
    await tester.pumpAndSettle();

    expect(countGroup(tester, MapLayerGroup.loot), before - 1);
    expect(find.byKey(const Key('map-layer-loot-crate')), findsOneWidget);
  });

  testWidgets('task pins default to active tasks and honour state filters', (
    tester,
  ) async {
    await pumpMap(tester);

    // Active means available plus in progress: two active zones and the
    // available zone are on by default.
    expect(plot(tester).pins, hasLength(3));
    expect(
      tester.widget<Text>(find.byKey(const Key('map-task-pin-count'))).data,
      '3 pins',
    );

    await tester.tap(find.byKey(const Key('map-task-active-only')));
    await tester.pumpAndSettle();
    expect(plot(tester).pins, hasLength(5));

    await tester.tap(find.byKey(const Key('map-task-state-completed')));
    await tester.pumpAndSettle();
    expect(plot(tester).pins, hasLength(1));
    expect(plot(tester).pins.single.zone.taskId, mapQuestCompleted);

    await tester.tap(find.byKey(const Key('map-task-state-available')));
    await tester.pumpAndSettle();
    expect(plot(tester).pins.single.zone.taskId, mapQuestAvailable);

    await tester.tap(find.byKey(const Key('map-task-state-failed')));
    await tester.pumpAndSettle();
    expect(plot(tester).pins.single.zone.taskId, mapQuestFailed);
  });

  testWidgets('trader and search filters narrow the pins', (tester) async {
    await pumpMap(tester);
    await tester.tap(find.byKey(const Key('map-task-active-only')));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('map-task-trader-trader-screen-prapor')),
    );
    await tester.pumpAndSettle();
    expect(plot(tester).pins.map((pin) => pin.zone.taskId).toSet(), {
      mapQuestActive,
      mapQuestCompleted,
    });

    await tester.tap(find.byKey(const Key('map-task-trader-all')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('map-task-search')),
      'main gate',
    );
    await tester.pumpAndSettle();

    expect(plot(tester).pins.single.zone.taskId, mapQuestAvailable);
  });

  testWidgets('tapping a pin opens the card and reports the quest', (
    tester,
  ) async {
    String? opened;
    await pumpMap(tester, onOpenQuest: (id) => opened = id);

    final pin = plot(tester).pins.firstWhere((candidate) => candidate.isPoint);
    final local = plot(tester).controller.worldToScreen(pin.zone.position);
    final origin = tester.getTopLeft(find.byKey(const Key('map-plot-canvas')));
    await tester.tapAt(origin + local);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('map-pin-card')), findsOneWidget);
    expect(find.text('Active Quest'), findsOneWidget);
    expect(find.textContaining('Prapor'), findsWidgets);
    expect(find.text('Visit the dorms'), findsOneWidget);

    await tester.tap(find.byKey(const Key('map-pin-open-quest')));
    await tester.pumpAndSettle();
    expect(opened, mapQuestActive);
  });

  testWidgets('a focus request selects the pin and centres it', (tester) async {
    await pumpMap(
      tester,
      focus: const MapFocusRequest(
        mapId: mapFixtureCustoms,
        taskId: mapQuestActive,
        objectiveId: 'active-visit',
        nonce: 1,
      ),
    );

    final widget = plot(tester);
    final pin = widget.pins.firstWhere(
      (candidate) =>
          candidate.zone.taskId == mapQuestActive &&
          candidate.zone.objectiveId == 'active-visit',
    );
    expect(widget.selectedPinId, pin.id);
    expect(
      tester.widget<Text>(find.byKey(const Key('map-title'))).data,
      'Fixture Customs',
    );
    expect(widget.controller.scale, greaterThan(widget.controller.fitScale));
    final centre = Offset(
      widget.controller.viewport.width / 2,
      widget.controller.viewport.height / 2,
    );
    expect(
      (widget.controller.worldToScreen(pin.zone.bounds.center) - centre)
          .distance,
      lessThan(1),
    );
  });

  testWidgets('a focus request switches maps before selecting the pin', (
    tester,
  ) async {
    await _seedFocusMap(database);
    final focus = ValueNotifier<MapFocusRequest?>(null);
    addTearDown(focus.dispose);

    await tester.binding.setSurfaceSize(const Size(1440, 900));
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.view.reset();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ValueListenableBuilder<MapFocusRequest?>(
            valueListenable: focus,
            builder: (context, request, _) => MapScreen(
              maps: maps,
              taskZones: taskZones,
              questStates: mapFixtureStates,
              initialMapId: mapFixtureCustoms,
              focus: request,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('map-title'))).data,
      'Fixture Customs',
    );

    focus.value = const MapFocusRequest(
      mapId: _focusOtherMap,
      taskId: _focusOtherTask,
      objectiveId: _focusOtherObjective,
      nonce: 1,
    );
    await tester.pumpAndSettle();

    final widget = plot(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('map-title'))).data,
      'Focus Other',
    );
    final pin = widget.pins.singleWhere(
      (candidate) => candidate.zone.zoneId == _focusOtherZone,
    );
    expect(widget.selectedPinId, pin.id);
    expect(widget.controller.visibleBounds.contains(pin.zone.position), isTrue);

    // The normal filters still work and clear the focused pin.
    await tester.tap(find.byKey(const Key('map-task-state-completed')));
    await tester.pumpAndSettle();
    expect(plot(tester).selectedPinId, isNull);
  });

  testWidgets('an unknown focus is ignored', (tester) async {
    await pumpMap(
      tester,
      focus: const MapFocusRequest(
        mapId: 'missing-map',
        taskId: 'missing-task',
        objectiveId: 'missing-objective',
        nonce: 1,
      ),
    );

    expect(
      tester.widget<Text>(find.byKey(const Key('map-title'))).data,
      'Fixture Customs',
    );
    expect(plot(tester).selectedPinId, isNull);
  });

  testWidgets('an empty map shows the coordinate empty state', (tester) async {
    await pumpMap(tester, initialMapId: mapFixtureEmpty);

    expect(find.text('No coordinates for this map yet.'), findsOneWidget);
    expect(plot(tester).markers, isEmpty);
    expect(plot(tester).pins, isEmpty);
  });

  testWidgets('selecting the empty map from the picker updates the plot', (
    tester,
  ) async {
    await pumpMap(tester);

    await tester.tap(
      find.byKey(const ValueKey('map-picker-item-$mapFixtureEmpty')),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('map-title'))).data,
      'Empty Map',
    );
    expect(find.text('No coordinates for this map yet.'), findsOneWidget);
  });

  testWidgets('the reset control returns the plot to zoom-to-fit', (
    tester,
  ) async {
    await pumpMap(tester);
    final controller = plot(tester).controller;
    final fit = controller.fitScale;

    controller.zoomAt(const Offset(120, 120), 3);
    expect(controller.scale, greaterThan(fit));

    await tester.tap(find.byKey(const Key('map-plot-reset')));
    await tester.pumpAndSettle();

    expect(controller.scale, closeTo(fit, 1e-9));
    expect(controller.pan, Offset.zero);
  });

  testWidgets('golden at 1440', (tester) async {
    await pumpMap(tester, size: const Size(1440, 900));
    await expectLater(
      find.byType(MapScreen),
      matchesGoldenFile('goldens/map_plot_1440.png'),
    );
  });

  testWidgets('golden at 1920', (tester) async {
    await pumpMap(tester, size: const Size(1920, 1080));
    await expectLater(
      find.byType(MapScreen),
      matchesGoldenFile('goldens/map_plot_1920.png'),
    );
  });

  group('MapPlotController', () {
    test('fits, clamps and resets', () {
      final controller = MapPlotController()
        ..setBounds(const MapBounds(minX: 0, minZ: 0, maxX: 100, maxZ: 50))
        ..updateViewport(const Size(200, 200));

      expect(controller.isReady, isTrue);
      expect(controller.fitScale, 2);
      expect(controller.scale, 2);
      expect(controller.pan, Offset.zero);

      controller.panBy(const Offset(1000, 1000));
      expect(controller.pan, Offset.zero);

      controller.zoomAt(const Offset(100, 100), 4);
      expect(controller.scale, 8);

      controller.panBy(const Offset(9999, 9999));
      expect(controller.pan.dx, closeTo(300, 1e-9));
      expect(controller.pan.dy, closeTo(100, 1e-9));

      controller.zoomAt(const Offset(100, 100), 1000);
      expect(controller.scale, controller.maxScale);

      controller.reset();
      expect(controller.scale, closeTo(2, 1e-9));
      expect(controller.pan, Offset.zero);
    });

    test('never zooms below fit or above the maximum', () {
      final controller = MapPlotController()
        ..setBounds(const MapBounds(minX: 0, minZ: 0, maxX: 100, maxZ: 100))
        ..updateViewport(const Size(200, 200));

      controller.zoomAt(const Offset(100, 100), 0.01);
      expect(controller.scale, controller.fitScale);

      controller.zoomAt(const Offset(100, 100), 1000);
      expect(controller.scale, controller.fitScale * 14);
    });

    test('focus frames a zone with padding and clamps to the plot', () {
      final controller = MapPlotController()
        ..setBounds(const MapBounds(minX: 0, minZ: 0, maxX: 100, maxZ: 100))
        ..updateViewport(const Size(400, 400));
      const target = MapBounds(minX: 40, minZ: 40, maxX: 60, maxZ: 60);

      controller.focus(target);

      // 20 units + 35% padding on each edge fits 400 px; the zone is centred.
      expect(controller.scale, closeTo(400 / 34, 1e-9));
      final centre = Offset(
        controller.viewport.width / 2,
        controller.viewport.height / 2,
      );
      expect(
        (controller.worldToScreen(target.center) - centre).distance,
        lessThan(1e-9),
      );

      // A zone at the edge cannot move the map past its own bounds.
      const edge = MapBounds(minX: 98, minZ: 98, maxX: 100, maxZ: 100);
      controller.focus(edge);
      expect(controller.visibleBounds.contains(edge.center), isTrue);
      expect(controller.scale, greaterThanOrEqualTo(controller.fitScale));
      expect(controller.scale, lessThanOrEqualTo(controller.maxScale));
    });

    test('focus ignores an empty target or an unready controller', () {
      final controller = MapPlotController()
        ..setBounds(const MapBounds(minX: 0, minZ: 0, maxX: 100, maxZ: 100));

      controller.focus(const MapBounds(minX: 10, minZ: 10, maxX: 20, maxZ: 20));
      expect(controller.scale, 1);

      controller.updateViewport(const Size(200, 200));
      final scale = controller.scale;
      controller.focus(MapBounds.empty);
      expect(controller.scale, scale);
      expect(controller.pan, Offset.zero);
    });

    test('empty bounds are not ready and keep the identity transform', () {
      final controller = MapPlotController()
        ..setBounds(MapBounds.empty)
        ..updateViewport(const Size(200, 200));

      expect(controller.isReady, isFalse);
      expect(controller.pan, Offset.zero);
      expect(controller.visibleBounds.isEmpty, isTrue);
    });

    test('zoom keeps the world point under the focal pixel', () {
      final controller = MapPlotController()
        ..setBounds(const MapBounds(minX: 0, minZ: 0, maxX: 100, maxZ: 100))
        ..updateViewport(const Size(200, 200));
      const focal = Offset(40, 60);
      final before = controller.screenToWorld(focal);

      controller.zoomAt(focal, 2);
      final after = controller.screenToWorld(focal);

      expect(after.x, closeTo(before.x, 1e-9));
      expect(after.z, closeTo(before.z, 1e-9));
    });
  });
}
