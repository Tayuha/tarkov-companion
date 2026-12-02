import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

import '../support/hideout_fixture.dart';
import '../theme/support/load_fonts.dart';

const _heating = '5d388e97081959000a123acf';
const _vents = '5d473c1e081959000e530190';
const _generator = '5d3b396e33c48f02b81cd9f3';
const _leatherman = '544fb5454bdc2df8738b456a';

void main() {
  late AppDatabase database;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadDesignFonts();
  });

  setUp(() async {
    database = await openHideoutFixtureDatabase();
  });

  tearDown(() => database.close());

  Future<void> pumpHideout(
    WidgetTester tester, {
    AppDatabase? db,
    String? profileId = fixtureRegular,
    Size size = const Size(1440, 900),
    ValueChanged<String>? onOpenItem,
    Key? key,
    bool settle = true,
  }) async {
    await tester.binding.setSurfaceSize(size);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.view.reset();
    });
    final active = db ?? database;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: HideoutScreen(
            key: key,
            repository: HideoutRepository(active),
            requirements: RequirementSummaryRepository(active),
            profileId: profileId,
            onOpenItem: onOpenItem,
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> selectStation(WidgetTester tester, String id) async {
    final finder = find.byKey(ValueKey('hideout-station-$id'));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  String detailName(WidgetTester tester) {
    return tester
        .widget<Text>(find.byKey(const Key('hideout-detail-name')))
        .data!;
  }

  testWidgets('wide layout shows the station list and selected detail', (
    tester,
  ) async {
    await pumpHideout(tester);

    expect(find.byKey(const Key('hideout-detail')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hideout-station-$_heating')),
      findsOneWidget,
    );

    await selectStation(tester, _heating);
    expect(detailName(tester), 'Heating');
    expect(
      find.byKey(const ValueKey('hideout-level-$_heating-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hideout-level-$_heating-3')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('hideout-build')), findsOneWidget);
    expect(find.textContaining('no game art is bundled'), findsOneWidget);
  });

  testWidgets('mark built persists, survives a rebuild, and can be unbuilt', (
    tester,
  ) async {
    final repository = HideoutRepository(database);
    await pumpHideout(tester);
    await selectStation(tester, _heating);

    await tester.tap(find.byKey(const Key('hideout-build')));
    await tester.pumpAndSettle();

    expect(
      (await repository.snapshot(fixtureRegular)).station(_heating)!.builtCount,
      1,
    );
    expect(find.byKey(const Key('hideout-unbuild')), findsOneWidget);

    // A fresh screen reads the row back from SQLite.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpHideout(tester, key: const Key('reloaded'));
    await selectStation(tester, _heating);
    expect(find.byKey(const Key('hideout-unbuild')), findsOneWidget);

    await tester.tap(find.byKey(const Key('hideout-unbuild')));
    await tester.pumpAndSettle();
    expect(
      (await repository.snapshot(fixtureRegular)).station(_heating)!.builtCount,
      0,
    );
    expect(find.byKey(const Key('hideout-build')), findsOneWidget);
  });

  testWidgets('a locked level shows its reasons and offers no build action', (
    tester,
  ) async {
    await pumpHideout(tester);
    await selectStation(tester, _heating);

    await tester.tap(find.byKey(const ValueKey('hideout-level-$_heating-2')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('hideout-build')), findsNothing);
    expect(find.textContaining('Build level 1 first'), findsOneWidget);
    expect(find.textContaining('Vents must reach level 1'), findsOneWidget);
    expect(
      find.textContaining('Marking a locked level is not offered'),
      findsOneWidget,
    );
    expect(find.textContaining('Endurance'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('hideout-level-$_heating-3')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ragman LL'), findsOneWidget);
  });

  testWidgets('built levels are isolated per profile', (tester) async {
    final repository = HideoutRepository(database);
    await repository.buildLevel(fixtureRegular, _heating, 1);

    await pumpHideout(tester);
    await selectStation(tester, _heating);
    expect(find.byKey(const Key('hideout-unbuild')), findsOneWidget);

    await pumpHideout(tester, profileId: fixturePve, key: const Key('pve'));
    await selectStation(tester, _heating);
    expect(find.byKey(const Key('hideout-build')), findsOneWidget);
    expect(find.byKey(const Key('hideout-unbuild')), findsNothing);

    await pumpHideout(
      tester,
      profileId: fixtureRegular,
      key: const Key('back'),
    );
    await selectStation(tester, _heating);
    expect(find.byKey(const Key('hideout-unbuild')), findsOneWidget);
  });

  testWidgets('keyboard activation selects a station', (tester) async {
    await pumpHideout(tester);
    final card = find.byKey(const ValueKey('hideout-station-$_generator'));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();

    final focuses = tester
        .widgetList<Focus>(
          find.ancestor(of: card, matching: find.byType(Focus)),
        )
        .where((focus) => focus.focusNode != null);
    expect(focuses, isNotEmpty);
    focuses.first.focusNode!.requestFocus();
    await tester.pump();
    expect(focuses.first.focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();

    expect(detailName(tester), 'Generator');
  });

  testWidgets('narrow layout stacks cards with inline detail', (tester) async {
    await pumpHideout(tester, size: const Size(760, 1000));

    await selectStation(tester, _heating);
    final card = tester.getTopLeft(
      find.byKey(const ValueKey('hideout-station-$_heating')),
    );
    final detail = tester.getTopLeft(find.byKey(const Key('hideout-detail')));
    expect(card.dx, detail.dx);
    expect(card.dy, lessThan(detail.dy));
    expect(detailName(tester), 'Heating');

    await tester.ensureVisible(
      find.byKey(const ValueKey('hideout-station-$_heating')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('hideout-station-$_heating')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hideout-detail')), findsNothing);
  });

  testWidgets('items needed filters and links to item detail', (tester) async {
    await replaceHideoutStations(database, compactStations());
    String? opened;
    await pumpHideout(tester, onOpenItem: (id) => opened = id);

    await tester.tap(find.byKey(const Key('hideout-segment-items')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('hideout-needed-$fixtureRoubles')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hideout-needed-$fixtureQuestItem')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hideout-needed-$_leatherman')),
      findsOneWidget,
    );
    expect(find.text('HIDEOUT'), findsWidgets);
    expect(find.text('QUESTS'), findsWidgets);

    await tester.tap(
      find.byKey(const ValueKey('hideout-needed-link-$fixtureRoubles')),
    );
    await tester.pumpAndSettle();
    expect(opened, fixtureRoubles);

    await tester.tap(find.byKey(const ValueKey('hideout-filter-hideout')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hideout-needed-$_leatherman')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('hideout-needed-$fixtureQuestItem')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('hideout-filter-quests')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('hideout-needed-$_leatherman')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('hideout-needed-$fixtureQuestItem')),
      findsOneWidget,
    );
  });

  testWidgets('items needed empty state explains the inventory limit', (
    tester,
  ) async {
    await clearPlannerData(database);
    await pumpHideout(tester);

    await tester.tap(find.byKey(const Key('hideout-segment-items')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('hideout-items-empty')), findsOneWidget);
    expect(
      find.textContaining('does not track your inventory'),
      findsOneWidget,
    );
  });

  testWidgets('reset station clears built levels after confirmation', (
    tester,
  ) async {
    final repository = HideoutRepository(database);
    await repository.buildLevel(fixtureRegular, _heating, 1);
    await pumpHideout(tester);
    await selectStation(tester, _heating);

    await tester.tap(find.byKey(const Key('hideout-reset-station')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hideout-reset-dialog')), findsOneWidget);

    await tester.tap(find.byKey(const Key('hideout-reset-confirm')));
    await tester.pumpAndSettle();

    expect(
      (await repository.snapshot(fixtureRegular)).station(_heating)!.builtCount,
      0,
    );
  });

  testWidgets('renders the 1440 hideout workspace', (tester) async {
    final repository = HideoutRepository(database);
    await repository.buildLevel(fixtureRegular, _heating, 1);
    await pumpHideout(tester, size: const Size(1440, 900));
    await selectStation(tester, _heating);
    await tester.tap(find.byKey(const ValueKey('hideout-level-$_heating-2')));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/hideout_1440.png'),
    );
  });

  testWidgets('renders the 1920 hideout workspace', (tester) async {
    final repository = HideoutRepository(database);
    await repository.buildLevel(fixtureRegular, _heating, 1);
    await repository.buildLevel(fixtureRegular, _vents, 1);
    await pumpHideout(tester, size: const Size(1920, 1080));
    await selectStation(tester, _heating);
    await tester.tap(find.byKey(const ValueKey('hideout-level-$_heating-2')));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/hideout_1920.png'),
    );
  });
}
