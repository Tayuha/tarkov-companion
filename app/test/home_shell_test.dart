import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion/src/home_shell.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

/// A small local catalog and quest set for the shell tests.
///
/// The shell itself has no query logic, but its tabs render the real screens.
/// A memory database keeps the test on the production repositories without a
/// SQLite file, and two items are enough to prove that a search survives a tab
/// switch.
Future<AppDatabase> _openFixtureDatabase() async {
  final database = AppDatabase.memory();
  await database.customSelect('SELECT 1').get(); // Force `beforeOpen`.

  await database.customStatement(
    'INSERT INTO profiles (id, gameMode, playerLevel, createdAt, updatedAt) '
    'VALUES (?, ?, ?, ?, ?)',
    [
      'profile-regular',
      'regular',
      25,
      DateTime.utc(2026, 1, 1).millisecondsSinceEpoch ~/ 1000,
      DateTime.utc(2026, 1, 1).millisecondsSinceEpoch ~/ 1000,
    ],
  );

  for (final item in const [
    (
      id: 'item-rifle',
      name: 'Colt M4A1 5.56x45 assault rifle',
      shortName: 'M4A1',
      normalizedName: 'colt-m4a1-556x45-assault-rifle',
    ),
    (
      id: 'item-ak',
      name: 'Kalashnikov AK-74N 5.45x39 assault rifle',
      shortName: 'AK-74N',
      normalizedName: 'kalashnikov-ak-74n-545x39-assault-rifle',
    ),
  ]) {
    await database.customStatement(
      'INSERT INTO items ('
      'id, name, shortName, normalizedName, weight, basePrice, '
      'avg24hPrice, lastLowPrice, fleaEligible, payload'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        item.id,
        item.name,
        item.shortName,
        item.normalizedName,
        3.4,
        18397,
        40000,
        40000,
        1,
        '{}',
      ],
    );
    await database.customStatement(
      'INSERT INTO itemTypes (itemId, type) VALUES (?, ?)',
      [item.id, 'gun'],
    );
  }

  for (final quest in const [
    (id: 'quest-checking', name: 'Checking'),
    (id: 'quest-shortage', name: 'Shortage'),
  ]) {
    await database.customStatement(
      'INSERT INTO tasks (id, name, payload) VALUES (?, ?, ?)',
      [
        quest.id,
        quest.name,
        jsonEncode({'normalizedName': quest.name.toLowerCase()}),
      ],
    );
  }

  await database.customStatement(
    'INSERT INTO taskObjectives (id, taskId, type, description, count, payload) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    [
      'quest-checking-visit',
      'quest-checking',
      'visit',
      'Check the shell gate',
      1,
      jsonEncode({
        'id': 'quest-checking-visit',
        'type': 'visit',
        'description': 'Check the shell gate',
        'zones': [
          {
            'id': 'shell-zone-gate',
            'mapId': 'map-shell',
            'position': {'x': 0, 'y': 0, 'z': 0},
            'outline': <Object?>[],
          },
        ],
      }),
    ],
  );

  await database.customStatement(
    'INSERT INTO maps (id, name, normalizedName, payload) VALUES (?, ?, ?, ?)',
    [
      'map-shell',
      'Shell Map',
      'shell-map',
      jsonEncode({
        'kind': 'map',
        'coordinateToCardinalRotation': 90,
        'extracts': [
          {
            'id': 'shell-extract',
            'name': 'Shell Gate',
            'position': {'x': 0, 'y': 0, 'z': 0},
          },
        ],
      }),
    ],
  );

  return database;
}

void main() {
  late AppDatabase database;
  late CatalogRepository catalog;
  late QuestRepository quests;
  late MapRepository maps;
  late MapTaskZoneRepository mapTaskZones;
  late EndingRepository endings;
  late EndingProgressRepository endingProgress;

  setUp(() async {
    database = await _openFixtureDatabase();
    catalog = CatalogRepository(database);
    quests = QuestRepository(database);
    maps = MapRepository(database);
    mapTaskZones = MapTaskZoneRepository(database);
    endings = EndingRepository(
      loadSource: () async => File('assets/endings.json').readAsStringSync(),
    );
    endingProgress = EndingProgressRepository(database);
  });

  tearDown(() => database.close());

  Future<void> pumpShell(
    WidgetTester tester, {
    Size size = const Size(1000, 800),
    ValueChanged<String>? onQuestSelected,
    UpdateCheckControl? updates,
    DataBundleStatus? dataBundle,
    UpstreamCheck? upstreamCheck,
    ItemImageCache? imageCache,
    PriceHistoryRepository? priceHistory,
    EndingRepository? endings,
    EndingProgressRepository? endingProgress,
    HideoutRepository? hideout,
    RequirementSummaryRepository? hideoutRequirements,
    ProfileServices? profileServices,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomeShell(
          catalog: catalog,
          quests: quests,
          maps: maps,
          mapTaskZones: mapTaskZones,
          activeProfileId: 'profile-regular',
          onQuestSelected: onQuestSelected,
          updates: updates,
          dataBundle: dataBundle,
          upstreamCheck: upstreamCheck,
          imageCache: imageCache,
          priceHistory: priceHistory,
          endings: endings,
          endingProgress: endingProgress,
          hideout: hideout,
          hideoutRequirements: hideoutRequirements,
          profileServices: profileServices,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('wide windows show the rail with Items, Quests and Maps', (
    tester,
  ) async {
    await pumpShell(tester);

    expect(find.byKey(const Key('home-navigation-rail')), findsOneWidget);
    expect(find.byKey(const Key('home-bottom-navigation')), findsNothing);
    expect(find.byKey(const Key('home-rail-items-label')), findsOneWidget);
    expect(find.byKey(const Key('home-rail-quests-label')), findsOneWidget);
    expect(find.byKey(const Key('home-rail-maps-label')), findsOneWidget);
    expect(find.byType(CatalogScreen), findsOneWidget);
    expect(find.byType(QuestListScreen), findsNothing);
    expect(find.byType(MapScreen), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('home-tab-title'))).data,
      'Items',
    );
  });

  testWidgets('the Maps destination opens the map screen between Quests', (
    tester,
  ) async {
    await pumpShell(tester);

    await tester.tap(find.byKey(const Key('home-rail-maps-label')));
    await tester.pumpAndSettle();

    expect(find.byType(MapScreen), findsOneWidget);
    expect(find.byType(QuestListScreen), findsNothing);
    expect(find.byType(CatalogScreen), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('home-tab-title'))).data,
      'Maps',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('map-title'))).data,
      'Shell Map',
    );

    // Quests is unchanged and still reachable on either side of Maps.
    await tester.tap(find.byKey(const Key('home-rail-quests-label')));
    await tester.pumpAndSettle();
    expect(find.byType(QuestListScreen), findsOneWidget);
    expect(find.text('Checking'), findsOneWidget);
  });

  testWidgets('the Endings destination sits between Maps and Profiles', (
    tester,
  ) async {
    await pumpShell(tester, endings: endings, endingProgress: endingProgress);

    expect(find.byKey(const Key('home-rail-endings-label')), findsOneWidget);
    final destinations = tester
        .widget<NavigationRail>(find.byKey(const Key('home-navigation-rail')))
        .destinations
        .map((destination) => (destination.label as Text).data)
        .toList();
    expect(destinations, ['Items', 'Quests', 'Maps', 'Endings']);

    await tester.tap(find.byKey(const Key('home-rail-endings-label')));
    await tester.pumpAndSettle();

    expect(find.byType(EndingsScreen), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('home-tab-title'))).data,
      'Endings',
    );
    expect(find.byKey(const Key('endings-detail-name')), findsOneWidget);
    expect(find.text('Survivor'), findsWidgets);
  });

  testWidgets('the narrow bar includes Endings and opens the checklist', (
    tester,
  ) async {
    await pumpShell(
      tester,
      size: const Size(600, 900),
      endings: endings,
      endingProgress: endingProgress,
    );

    expect(find.byKey(const Key('home-bottom-navigation')), findsOneWidget);
    expect(find.byKey(const Key('home-bar-endings')), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-bar-endings')));
    await tester.pumpAndSettle();

    expect(find.byType(EndingsScreen), findsOneWidget);
    expect(find.byKey(const Key('endings-detail')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('home-tab-title'))).data,
      'Endings',
    );
  });

  testWidgets(
    'switching tabs changes the screen and keeps the catalog search',
    (tester) async {
      await pumpShell(tester);

      await tester.enterText(
        find.byKey(const Key('catalog-search-field')),
        'm4a1',
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('Colt M4A1 5.56x45 assault rifle'), findsOneWidget);
      expect(
        find.text('Kalashnikov AK-74N 5.45x39 assault rifle'),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('home-rail-quests-label')));
      await tester.pumpAndSettle();

      expect(find.byType(QuestListScreen), findsOneWidget);
      expect(find.byType(CatalogScreen), findsNothing);
      expect(find.text('Checking'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('home-tab-title'))).data,
        'Quests',
      );

      await tester.tap(find.byKey(const Key('home-rail-items-label')));
      await tester.pumpAndSettle();

      expect(find.byType(CatalogScreen), findsOneWidget);
      expect(find.byType(QuestListScreen), findsNothing);
      final search = tester.widget<TextField>(
        find.byKey(const Key('catalog-search-field')),
      );
      expect(search.controller?.text, 'm4a1');
      expect(find.text('Colt M4A1 5.56x45 assault rifle'), findsOneWidget);
    },
  );

  testWidgets('narrow windows use the bottom bar instead of the rail', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(600, 800));

    expect(find.byKey(const Key('home-bottom-navigation')), findsOneWidget);
    expect(find.byKey(const Key('home-navigation-rail')), findsNothing);
    expect(find.byKey(const Key('home-bar-maps')), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-bar-quests')));
    await tester.pumpAndSettle();

    expect(find.byType(QuestListScreen), findsOneWidget);
    expect(find.byType(CatalogScreen), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('home-tab-title'))).data,
      'Quests',
    );

    await tester.tap(find.byKey(const Key('home-bar-maps')));
    await tester.pumpAndSettle();
    expect(find.byType(MapScreen), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('home-tab-title'))).data,
      'Maps',
    );
  });

  testWidgets('tapping an item row pushes the item detail', (tester) async {
    await pumpShell(tester);

    await tester.tap(find.byKey(const ValueKey('catalog-item-item-rifle')));
    await tester.pumpAndSettle();

    expect(find.byType(ItemDetailScreen), findsOneWidget);
    expect(find.text('Colt M4A1 5.56x45 assault rifle'), findsWidgets);
  });

  testWidgets('the shell shares price history with the pushed item detail', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 11, 27, 12);
    final priceHistory = PriceHistoryRepository(
      database,
      source: _FakePriceHistorySource([
        for (var hours = 2; hours >= 0; hours--)
          PriceHistoryPoint(
            observedAt: now.subtract(Duration(hours: hours)),
            price: 12000 + (2 - hours) * 1500,
            priceMin: null,
          ),
      ]),
      clock: () => now,
    );
    await pumpShell(tester, priceHistory: priceHistory);

    await tester.tap(find.byKey(const ValueKey('catalog-item-item-rifle')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<ItemDetailScreen>(find.byType(ItemDetailScreen))
          .priceHistory,
      same(priceHistory),
    );
    expect(find.byKey(const Key('price-history-chart')), findsOneWidget);
  });

  testWidgets('a quest tap opens the quest detail screen', (tester) async {
    await pumpShell(tester);

    await tester.tap(find.byKey(const Key('home-rail-quests-label')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quest-row-quest-checking')));
    await tester.pumpAndSettle();

    expect(find.byType(QuestDetailScreen), findsOneWidget);
  });

  testWidgets('a quest tap is reported to the shell callback', (tester) async {
    String? selected;
    await pumpShell(tester, onQuestSelected: (id) => selected = id);

    await tester.tap(find.byKey(const Key('home-rail-quests-label')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quest-row-quest-checking')));
    await tester.pump();

    expect(selected, 'quest-checking');
  });

  testWidgets('an objective map action pops the detail and focuses Maps', (
    tester,
  ) async {
    await pumpShell(tester);

    await tester.tap(find.byKey(const Key('home-rail-quests-label')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quest-row-quest-checking')));
    await tester.pumpAndSettle();
    expect(find.byType(QuestDetailScreen), findsOneWidget);

    final mapAction = find.byKey(
      const ValueKey('quest-objective-map-quest-checking-visit'),
    );
    await tester.ensureVisible(mapAction);
    await tester.pumpAndSettle();
    await tester.tap(mapAction);
    await tester.pumpAndSettle();

    // The pushed detail was popped before the tab switched.
    expect(find.byType(QuestDetailScreen), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('home-tab-title'))).data,
      'Maps',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('map-title'))).data,
      'Shell Map',
    );
    expect(find.byKey(const Key('map-pin-card')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('map-pin-objective'))).data,
      'Check the shell gate',
    );
  });

  testWidgets('the footer keeps the status strip out of the primary rail', (
    tester,
  ) async {
    final updates = _FakeUpdateControl();

    await pumpShell(tester, updates: updates);

    expect(find.byKey(const Key('home-navigation-rail')), findsOneWidget);
    expect(find.byKey(SyncStatusKeys.bar), findsOneWidget);
    expect(find.byKey(SyncStatusKeys.about), findsOneWidget);
    expect(find.byKey(const Key('home-rail-about')), findsNothing);
    expect(find.text('DAILY'), findsOneWidget);
  });

  testWidgets('the footer About entry opens the About screen', (tester) async {
    final updates = _FakeUpdateControl();

    await pumpShell(
      tester,
      updates: updates,
      dataBundle: DataBundleStatus(
        mode: GameMode.regular,
        appliedDatasets: 7,
        expectedDatasets: 7,
        oldestAppliedAt: DateTime.utc(2026, 11, 25, 12),
        manifestVersion: 1,
        bundleSchemaVersion: 1,
        manifestGeneratedAt: DateTime.utc(2026, 11, 24, 10, 32),
      ),
    );

    await tester.tap(find.byKey(SyncStatusKeys.about));
    await tester.pumpAndSettle();

    expect(find.byType(AboutScreen), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(AboutKeys.appVersion)).data, '0.1.0');
    expect(
      tester.widget<Text>(find.byKey(AboutKeys.bundleVersion)).data,
      'manifest 1 · schema 1',
    );
  });

  testWidgets(
    'an offline upstream surfaces the status strip over cached rows',
    (tester) async {
      await pumpShell(
        tester,
        upstreamCheck: () async => UpstreamStatus.offline(
          message: 'no connection',
          checkedAt: DateTime.utc(2026, 11, 27),
        ),
      );

      expect(find.text('OFFLINE'), findsWidgets);
      expect(find.byKey(const Key('app-status-retry')), findsWidgets);
      // Cached rows stay visible instead of being replaced by the error state.
      expect(find.text('Colt M4A1 5.56x45 assault rifle'), findsWidgets);
    },
  );

  testWidgets('the shell shares the image cache with the catalog', (
    tester,
  ) async {
    // Real disk I/O must run outside the widget test's fake-async zone.
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('tc-images-'),
    ))!;
    addTearDown(() => directory.deleteSync(recursive: true));
    final cache = ItemImageCache(directory: directory, fetcher: _NoopFetcher());

    await pumpShell(tester, imageCache: cache);

    expect(
      tester.widget<CatalogScreen>(find.byType(CatalogScreen)).imageCache,
      same(cache),
    );
  });

  testWidgets('the Hideout tab appears when its repositories are supplied', (
    tester,
  ) async {
    await pumpShell(
      tester,
      hideout: HideoutRepository(database),
      hideoutRequirements: RequirementSummaryRepository(database),
    );

    expect(find.byKey(const Key('home-rail-hideout-label')), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-rail-hideout-label')));
    await tester.pumpAndSettle();

    expect(find.byType(HideoutScreen), findsOneWidget);
  });

  testWidgets('phones use the navigation drawer when there are six tabs', (
    tester,
  ) async {
    await pumpShell(
      tester,
      size: const Size(390, 844),
      hideout: HideoutRepository(database),
      hideoutRequirements: RequirementSummaryRepository(database),
      endings: endings,
      endingProgress: endingProgress,
      profileServices: ProfileServices(database),
    );

    expect(find.byKey(const Key('home-bottom-navigation')), findsNothing);
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).drawer, isNotNull);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-navigation-drawer')), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-drawer-hideout')));
    await tester.pumpAndSettle();
    expect(find.byType(HideoutScreen), findsOneWidget);
    expect(find.byKey(const Key('home-navigation-drawer')), findsNothing);
  });

  testWidgets('a session without updates still exposes About', (tester) async {
    await pumpShell(tester);

    expect(find.byKey(const Key('home-footer')), findsOneWidget);
    expect(find.byKey(const Key('home-about')), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-about')));
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsOneWidget);
  });
}

final class _FakeUpdateControl implements UpdateCheckControl {
  final _controller = StreamController<UpdateCheckStatus>.broadcast();

  @override
  UpdateCheckStatus status = const UpdateCheckStatus();

  @override
  Stream<UpdateCheckStatus> get changes => _controller.stream;

  @override
  Future<void> start() async {}

  @override
  Future<UpdateCheckStatus> checkNow() async => status;

  @override
  Future<void> setSchedule(UpdateSchedule schedule) async {
    status = status.copyWith(schedule: schedule);
    _controller.add(status);
  }

  @override
  Future<void> dispose() => _controller.close();
}

final class _NoopFetcher implements ItemImageFetcher {
  @override
  Future<Uint8List> fetch(Uri uri) async => Uint8List(0);
}

final class _FakePriceHistorySource implements PriceHistorySource {
  _FakePriceHistorySource(this.points);

  final List<PriceHistoryPoint> points;

  @override
  Future<List<PriceHistoryPoint>> fetch(String itemId) async => points;
}
