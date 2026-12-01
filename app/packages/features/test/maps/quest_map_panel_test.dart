import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

import '../support/quest_workspace_fixture.dart';
import '../theme/support/load_fonts.dart';

void main() {
  late AppDatabase database;
  late MapRepository maps;
  late MapTaskZoneRepository taskZones;

  /// A basemap with no configurations, so the panel never touches the asset
  /// bundle or a socket in a widget test.
  MapBasemap noBasemap() => MapBasemap(
    configs: MapConfigCatalog.empty,
    tiles: const NullMapBasemapTileSource(),
  );

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadDesignFonts();
  });

  setUp(() async {
    database = await openQuestWorkspaceFixtureDatabase();
    maps = MapRepository(database);
    taskZones = MapTaskZoneRepository(database);
  });

  tearDown(() => database.close());

  Future<void> pumpPanel(
    WidgetTester tester, {
    required String questId,
    void Function(String mapId, String taskId, String objectiveId)? onOpenMap,
  }) async {
    await tester.binding.setSurfaceSize(const Size(760, 900));
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.view.reset();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: SingleChildScrollView(
            child: QuestMapPanel(
              maps: maps,
              taskZones: taskZones,
              questId: questId,
              basemap: noBasemap(),
              onOpenMap: onOpenMap,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders the first zone map with that quest pins', (
    tester,
  ) async {
    final opened = <(String, String, String)>[];
    await pumpPanel(
      tester,
      questId: wsChecking,
      onOpenMap: (mapId, taskId, objectiveId) =>
          opened.add((mapId, taskId, objectiveId)),
    );

    expect(find.byKey(const Key('quest-location-panel')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('quest-location-map'))).data,
      'Customs',
    );

    final plot = tester.widget<MapPlot>(
      find.byKey(const Key('quest-location-plot')),
    );
    // The convoy zone is on Customs; the exit zone is on Woods and is not
    // plotted in this one-map preview.
    expect(plot.pins, hasLength(1));
    expect(plot.pins.single.zone.zoneId, 'ws-zone-convoy');
    expect(plot.pins.single.zone.mapId, wsCustoms);
    expect(plot.selectedPinId, plot.pins.single.id);
    expect(plot.controller.scale, greaterThan(plot.controller.fitScale));

    await tester.tap(find.byKey(const Key('quest-location-open')));
    await tester.pumpAndSettle();
    expect(opened, [(wsCustoms, wsChecking, wsObjectiveConvoy)]);
  });

  testWidgets('shows a compact note when the quest has no zones', (
    tester,
  ) async {
    await pumpPanel(tester, questId: wsSanitary);

    expect(find.byKey(const Key('quest-location-panel')), findsNothing);
    expect(find.byKey(const Key('quest-location-plot')), findsNothing);
    expect(find.byKey(const Key('quest-location-empty')), findsOneWidget);
    expect(find.text('No mapped objectives'), findsOneWidget);
  });
}
