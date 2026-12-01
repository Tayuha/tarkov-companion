import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

import '../support/quest_workspace_fixture.dart';
import '../theme/support/load_fonts.dart';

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

  Future<void> pumpView(
    WidgetTester tester, {
    required String questId,
    Widget? locationPanel,
    bool showChain = false,
    ValueChanged<String>? onQuestSelected,
    void Function(String questId, String objectiveId)? onShowOnMap,
    Size size = const Size(1152, 2200),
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
        home: Material(
          child: QuestDetailView(
            repository: repository,
            catalog: catalog,
            questId: questId,
            profileId: wsProfileRegular,
            showChain: showChain,
            locationPanel: locationPanel,
            onQuestSelected: onQuestSelected,
            onShowOnMap: onShowOnMap,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('embedded mode has no Scaffold or AppBar and keeps the seam', (
    tester,
  ) async {
    await pumpView(
      tester,
      questId: wsSanitary,
      locationPanel: const SizedBox(
        key: Key('test-location-panel'),
        height: 80,
      ),
    );

    expect(find.byKey(const Key('quest-detail-view')), findsOneWidget);
    expect(find.byType(Scaffold), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Sanitary Standards'), findsOneWidget);
    expect(
      find.byKey(const Key('quest-detail-location-panel')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('test-location-panel')), findsOneWidget);
  });

  testWidgets('chain shows a completed prerequisite and a locked dependent', (
    tester,
  ) async {
    final selected = <String>[];
    await pumpView(
      tester,
      questId: wsChecking,
      showChain: true,
      onQuestSelected: selected.add,
    );

    expect(find.byKey(const Key('quest-detail-section-chain')), findsOneWidget);
    expect(find.byKey(const Key('quest-chain-current')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('quest-chain-node-$wsDebut')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('quest-chain-node-$wsChecking')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('quest-chain-node-$wsShootout')),
      findsOneWidget,
    );

    Finder labelIn(String questId, String label) => find.descendant(
      of: find.byKey(ValueKey('quest-chain-node-$questId')),
      matching: find.text(label),
    );
    expect(labelIn(wsDebut, 'COMPLETED'), findsOneWidget);
    expect(labelIn(wsChecking, 'IN PROGRESS'), findsOneWidget);
    expect(labelIn(wsShootout, 'LOCKED'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('quest-chain-node-$wsShootout')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('quest-chain-node-$wsShootout')),
    );
    await tester.pumpAndSettle();

    expect(selected, [wsShootout]);
    expect(find.byType(QuestDetailScreen), findsNothing);
  });

  testWidgets('an objective map action reports the quest and objective', (
    tester,
  ) async {
    final calls = <(String, String)>[];
    await pumpView(
      tester,
      questId: wsChecking,
      onShowOnMap: (questId, objectiveId) => calls.add((questId, objectiveId)),
    );

    final button = find.byKey(
      ValueKey('quest-objective-map-$wsObjectiveConvoy'),
    );
    expect(button, findsOneWidget);
    // An item objective has no zone and no map action.
    expect(
      find.byKey(ValueKey('quest-objective-map-$wsObjectiveManifest')),
      findsNothing,
    );

    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(calls, [(wsChecking, wsObjectiveConvoy)]);
  });

  testWidgets('the objective map action is omitted without a callback', (
    tester,
  ) async {
    await pumpView(tester, questId: wsChecking);

    expect(
      find.byKey(ValueKey('quest-objective-map-$wsObjectiveConvoy')),
      findsNothing,
    );
  });

  testWidgets('the chain is omitted when there is no neighbour', (
    tester,
  ) async {
    await pumpView(tester, questId: wsSanitary, showChain: true);

    expect(find.byKey(const Key('quest-detail-section-chain')), findsNothing);
  });

  testWidgets('the pushed route keeps the chain opt-in', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: QuestDetailScreen(
          repository: repository,
          catalog: catalog,
          questId: wsChecking,
          profileId: wsProfileRegular,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('quest-detail-screen')), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byKey(const Key('quest-detail-section-chain')), findsNothing);
  });
}
