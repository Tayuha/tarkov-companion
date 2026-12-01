import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

import '../support/quest_workspace_fixture.dart';
import '../theme/support/load_fonts.dart';

/// Counts real route pushes, so the split layout can prove it swaps the detail
/// instead of opening the pushed screen.
final class _PushObserver extends NavigatorObserver {
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) {
      pushes++;
    }
    super.didPush(route, previousRoute);
  }
}

void main() {
  late AppDatabase database;
  late QuestRepository repository;
  late CatalogRepository catalog;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadDesignFonts();
  });

  setUp(() async {
    database = await openQuestWorkspaceFixtureDatabase();
    repository = QuestRepository(database);
    catalog = CatalogRepository(database);
  });

  tearDown(() => database.close());

  Future<_PushObserver> pumpWorkspace(
    WidgetTester tester, {
    Size size = const Size(1920, 1080),
    String? profileId = wsProfileRegular,
    String? initialQuestId,
    ValueChanged<String>? onQuestSelected,
    QuestLocationPanelBuilder? locationPanelBuilder,
  }) async {
    final observer = _PushObserver();
    await tester.binding.setSurfaceSize(size);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.view.reset();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        navigatorObservers: [observer],
        home: QuestWorkspace(
          repository: repository,
          catalog: catalog,
          profileId: profileId,
          initialQuestId: initialQuestId,
          onQuestSelected: onQuestSelected,
          locationPanelBuilder: locationPanelBuilder,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return observer;
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  String? detailName(WidgetTester tester) {
    final finder = find.byKey(const Key('quest-detail-name'));
    if (finder.evaluate().isEmpty) {
      return null;
    }
    return tester.widget<Text>(finder).data;
  }

  group('split workspace', () {
    testWidgets('1600 shows the trader strip, list and detail side by side', (
      tester,
    ) async {
      await pumpWorkspace(
        tester,
        size: const Size(1600, 1080),
        initialQuestId: wsChecking,
      );

      expect(
        find.byKey(const Key('quest-workspace-trader-strip')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('quest-workspace-list')), findsOneWidget);
      expect(find.byKey(const Key('quest-workspace-detail')), findsOneWidget);
      expect(find.byType(QuestDetailView), findsOneWidget);
      expect(find.byType(QuestDetailScreen), findsNothing);
      expect(detailName(tester), 'Checking');

      final strip = tester.getTopLeft(
        find.byKey(const Key('quest-workspace-trader-strip')),
      );
      final list = tester.getTopLeft(
        find.byKey(const Key('quest-workspace-list')),
      );
      final detail = tester.getTopLeft(
        find.byKey(const Key('quest-workspace-detail')),
      );
      expect(strip.dx, lessThan(list.dx));
      expect(list.dx, lessThan(detail.dx));
      // 1600 - 84 trader strip - 120 map strip - 580 list leaves 816 px.
      expect(
        tester.getSize(find.byKey(const Key('quest-workspace-detail'))).width,
        816,
      );
    });

    testWidgets('trader strip shows initials and segment counts', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);

      expect(
        find.byKey(const ValueKey('quest-trader-initials-Prapor')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('quest-trader-count-Prapor')),
            )
            .data,
        '5',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('quest-trader-count-Therapist')),
            )
            .data,
        '3',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('quest-trader-count-Peacekeeper')),
            )
            .data,
        '1',
      );
    });

    testWidgets('tapping a row swaps the detail without a push', (
      tester,
    ) async {
      final observer = await pumpWorkspace(tester, initialQuestId: wsChecking);

      await tapVisible(
        tester,
        find.byKey(const ValueKey('quest-row-$wsShortage')),
      );

      expect(detailName(tester), 'Shortage');
      expect(find.byType(QuestDetailScreen), findsNothing);
      expect(observer.pushes, 0);
      expect(
        find.byKey(const ValueKey('quest-compact-row-$wsShortage')),
        findsOneWidget,
      );
      final surface = tester.widget<Container>(
        find.byKey(ValueKey('quest-compact-row-$wsShortage')),
      );
      final decoration = surface.decoration! as BoxDecoration;
      expect(
        decoration.color,
        AppTokens.of(tester.element(find.byKey(const Key('quest-workspace'))))
            .accentDeep,
      );
    });

    testWidgets('search and scroll state survive a selection change', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);

      await tester.enterText(
        find.byKey(const Key('quest-search-field')),
        'short',
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('Showing 1 of 1 quests'), findsOneWidget);

      await tapVisible(
        tester,
        find.byKey(const ValueKey('quest-row-$wsShortage')),
      );
      expect(detailName(tester), 'Shortage');

      final field = tester.widget<TextField>(
        find.byKey(const Key('quest-search-field')),
      );
      expect(field.controller?.text, 'short');
      expect(find.text('Showing 1 of 1 quests'), findsOneWidget);
    });

    testWidgets('Escape clears the detail to the keyed empty state', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);
      expect(find.byKey(const Key('quest-detail-name')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('quest-workspace-empty')), findsOneWidget);
      expect(find.byKey(const Key('quest-detail-name')), findsNothing);
      expect(find.text('No quest selected'), findsOneWidget);
    });

    testWidgets('selecting a trader filters the list, All clears it', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);
      expect(find.text('Showing 12 of 12 quests'), findsOneWidget);

      await tapVisible(
        tester,
        find.byKey(const ValueKey('quest-trader-$wsTherapist')),
      );
      expect(find.text('Showing 3 of 3 quests'), findsOneWidget);
      expect(detailName(tester), 'Checking');

      await tapVisible(tester, find.byKey(const Key('quest-trader-all')));
      expect(find.text('Showing 12 of 12 quests'), findsOneWidget);
    });

    testWidgets('first available quest is selected on open', (tester) async {
      await pumpWorkspace(tester);

      // Sanitary Standards is the lowest-level startable quest (level 5).
      expect(detailName(tester), 'Sanitary Standards');
      expect(find.byKey(const Key('quest-detail-view')), findsOneWidget);
    });

    testWidgets('the location-panel seam renders for the selected quest', (
      tester,
    ) async {
      await pumpWorkspace(
        tester,
        initialQuestId: wsChecking,
        locationPanelBuilder: (questId) =>
            Text('Zones for $questId', key: const Key('test-location-panel')),
      );

      expect(
        find.byKey(const Key('quest-detail-location-panel')),
        findsOneWidget,
      );
      expect(find.text('Zones for $wsChecking'), findsOneWidget);
    });
  });

  group('segments and filters', () {
    testWidgets('trader selection applies inside the Available segment', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);

      await tapVisible(
        tester,
        find.byKey(const ValueKey('quest-trader-$wsPrapor')),
      );
      await tapVisible(tester, find.byKey(const Key('quest-view-available')));

      expect(find.text('2 available quests'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('quest-row-$wsChecking')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('quest-row-$wsPunisher')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('quest-row-$wsShortage')), findsNothing);
      expect(find.byKey(const ValueKey('quest-row-$wsSanitary')), findsNothing);
    });

    testWidgets('completing a quest refreshes Available and fills Completed', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsShortage);
      await tapVisible(tester, find.byKey(const Key('quest-view-available')));
      expect(
        find.byKey(const ValueKey('quest-row-$wsShortage')),
        findsOneWidget,
      );

      await tapVisible(
        tester,
        find.byKey(const Key('quest-status-mark-completed')),
      );

      expect(
        find.byKey(const ValueKey('quest-row-$wsShortage')),
        findsNothing,
        reason: 'the list reloads after the detail writes progress',
      );

      await tapVisible(tester, find.byKey(const Key('quest-view-completed')));
      expect(
        find.byKey(const ValueKey('quest-row-$wsShortage')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('quest-row-$wsDebut')), findsOneWidget);
    });

    testWidgets('Completed, Locked and Ignored partition the profile', (
      tester,
    ) async {
      await repository.setQuestIgnored(wsProfileRegular, wsSupply, true);
      await pumpWorkspace(tester, initialQuestId: wsChecking);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('quest-trader-count-Therapist')),
            )
            .data,
        '2',
        reason: 'the count excludes the ignored Supply Plans',
      );

      await tapVisible(tester, find.byKey(const Key('quest-view-completed')));
      expect(find.byKey(const ValueKey('quest-row-$wsDebut')), findsOneWidget);
      expect(find.byKey(const ValueKey('quest-row-$wsSupply')), findsNothing);

      await tapVisible(tester, find.byKey(const Key('quest-view-locked')));
      expect(
        find.byKey(const ValueKey('quest-row-$wsShootout')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('quest-row-$wsDebut')), findsNothing);

      await tapVisible(tester, find.byKey(const Key('quest-view-ignored')));
      expect(find.byKey(const ValueKey('quest-row-$wsSupply')), findsOneWidget);
      expect(find.byKey(const ValueKey('quest-row-$wsShootout')), findsNothing);
      expect(find.text('1 ignored quest'), findsOneWidget);
    });

    testWidgets('the map strip filters every segment and has an All option', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);
      expect(
        tester
            .getSize(find.byKey(const Key('quest-workspace-map-strip')))
            .width,
        120,
      );

      await tapVisible(
        tester,
        find.byKey(const ValueKey('quest-map-$wsCustoms')),
      );
      expect(find.byKey(const ValueKey('quest-row-$wsDebut')), findsOneWidget);
      expect(find.byKey(const ValueKey('quest-row-$wsShortage')), findsNothing);
      expect(find.byKey(const ValueKey('quest-row-$wsFishing')), findsNothing);

      await tapVisible(tester, find.byKey(const Key('quest-map-all')));
      expect(
        find.byKey(const ValueKey('quest-row-$wsShortage')),
        findsOneWidget,
      );

      await tapVisible(tester, find.byKey(const Key('quest-view-available')));
      await tapVisible(
        tester,
        find.byKey(const ValueKey('quest-map-$wsInterchange')),
      );
      expect(
        find.byKey(const ValueKey('quest-row-$wsShortage')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('quest-row-$wsChecking')), findsNothing);
    });

    testWidgets('Kappa and Lightkeeper chips filter the list', (tester) async {
      await database.customStatement(
        'UPDATE tasks SET kappaRequired = 1 WHERE id = ?',
        [wsCollector],
      );
      await database.customStatement(
        "UPDATE tasks SET payload = json_set(payload, '\$.lightkeeperRequired', 1) "
        'WHERE id = ?',
        [wsFishing],
      );
      await pumpWorkspace(tester, initialQuestId: wsChecking);

      expect(find.byKey(const Key('quest-filter-story')), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('quest-filter-kappa')));
      expect(
        find.byKey(const ValueKey('quest-row-$wsCollector')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('quest-row-$wsDebut')), findsNothing);
      expect(find.text('Showing 1 of 1 quests'), findsOneWidget);

      await tapVisible(tester, find.byKey(const Key('quest-filter-kappa')));
      await tapVisible(
        tester,
        find.byKey(const Key('quest-filter-lightkeeper')),
      );
      expect(
        find.byKey(const ValueKey('quest-row-$wsFishing')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('quest-row-$wsCollector')),
        findsNothing,
      );
    });

    testWidgets('ignore and unignore round-trip through the detail panel', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsShortage);

      await tapVisible(
        tester,
        find.byKey(const Key('quest-status-toggle-ignored')),
      );
      await tapVisible(tester, find.byKey(const Key('quest-ignore-confirm')));

      await tapVisible(tester, find.byKey(const Key('quest-view-ignored')));
      expect(
        find.byKey(const ValueKey('quest-row-$wsShortage')),
        findsOneWidget,
      );

      await tapVisible(
        tester,
        find.byKey(const Key('quest-status-toggle-ignored')),
      );
      await tapVisible(tester, find.byKey(const Key('quest-ignore-confirm')));

      expect(find.text('0 ignored quests'), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('quest-view-available')));
      expect(
        find.byKey(const ValueKey('quest-row-$wsShortage')),
        findsOneWidget,
      );
    });

    testWidgets('search applies inside a derived segment', (tester) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);
      await tapVisible(tester, find.byKey(const Key('quest-view-available')));

      await tester.enterText(
        find.byKey(const Key('quest-search-field')),
        'short',
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('quest-row-$wsShortage')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('quest-row-$wsChecking')), findsNothing);
      expect(find.text('1 available quest'), findsOneWidget);
    });

    testWidgets('1920 keeps the four columns inside the concept width', (
      tester,
    ) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);

      expect(
        tester
            .getSize(find.byKey(const Key('quest-workspace-map-strip')))
            .width,
        120,
      );
      expect(
        tester.getSize(find.byKey(const Key('quest-workspace-detail'))).width,
        1136,
      );
    });

    testWidgets('the location panel renders for a quest with zones', (
      tester,
    ) async {
      final basemap = MapBasemap(
        configs: MapConfigCatalog.empty,
        tiles: const NullMapBasemapTileSource(),
      );
      await pumpWorkspace(
        tester,
        initialQuestId: wsChecking,
        locationPanelBuilder: (questId) => QuestMapPanel(
          key: ValueKey('ws-location-$questId'),
          maps: MapRepository(database),
          taskZones: MapTaskZoneRepository(database),
          questId: questId,
          basemap: basemap,
        ),
      );

      expect(
        find.byKey(const Key('quest-detail-location-panel')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('quest-location-panel')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('quest-location-map'))).data,
        'Customs',
      );
      expect(find.byKey(const Key('quest-location-plot')), findsOneWidget);
      expect(find.byKey(const Key('quest-location-open')), findsOneWidget);
    });

    testWidgets('a quest without zones shows the compact note', (tester) async {
      final basemap = MapBasemap(
        configs: MapConfigCatalog.empty,
        tiles: const NullMapBasemapTileSource(),
      );
      await pumpWorkspace(
        tester,
        initialQuestId: wsSanitary,
        locationPanelBuilder: (questId) => QuestMapPanel(
          key: ValueKey('ws-location-$questId'),
          maps: MapRepository(database),
          taskZones: MapTaskZoneRepository(database),
          questId: questId,
          basemap: basemap,
        ),
      );

      expect(find.byKey(const Key('quest-location-panel')), findsNothing);
      expect(find.byKey(const Key('quest-location-empty')), findsOneWidget);
    });
  });

  group('narrow fallback', () {
    testWidgets('1440 renders the list and forwards a row tap', (tester) async {
      final selected = <String>[];
      await pumpWorkspace(
        tester,
        size: const Size(1440, 1080),
        onQuestSelected: selected.add,
      );

      expect(find.byType(QuestListScreen), findsOneWidget);
      expect(
        find.byKey(const Key('quest-workspace-trader-strip')),
        findsNothing,
      );
      expect(find.byKey(const Key('quest-workspace-detail')), findsNothing);
      expect(find.byType(QuestDetailView), findsNothing);

      await tapVisible(
        tester,
        find.byKey(const ValueKey('quest-row-$wsChecking')),
      );
      expect(selected, [wsChecking]);
    });
  });

  group('golden', () {
    testWidgets('quest workspace at 1920', (tester) async {
      await pumpWorkspace(tester, initialQuestId: wsChecking);

      await expectLater(
        find.byType(QuestWorkspace),
        matchesGoldenFile('goldens/quest_workspace_1920.png'),
      );
    });

    testWidgets('quest workspace location panel at 1920', (tester) async {
      final basemap = MapBasemap(
        configs: MapConfigCatalog.empty,
        tiles: const NullMapBasemapTileSource(),
      );
      await pumpWorkspace(
        tester,
        initialQuestId: wsChecking,
        locationPanelBuilder: (questId) => QuestMapPanel(
          key: ValueKey('ws-location-$questId'),
          maps: MapRepository(database),
          taskZones: MapTaskZoneRepository(database),
          questId: questId,
          basemap: basemap,
        ),
      );
      await tester.ensureVisible(find.byKey(const Key('quest-location-panel')));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(QuestWorkspace),
        matchesGoldenFile('goldens/quest_workspace_location_1920.png'),
      );
    });
  });
}
