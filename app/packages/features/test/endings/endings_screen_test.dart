import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

import '../support/ending_fixture.dart';
import '../theme/support/load_fonts.dart';

void main() {
  late AppDatabase database;
  late EndingProgressRepository progress;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadDesignFonts();
  });

  setUp(() async {
    database = await openEndingFixtureDatabase();
    progress = EndingProgressRepository(database);
  });

  tearDown(() => database.close());

  Future<void> pumpEndings(
    WidgetTester tester, {
    EndingRepository? repository,
    String? profileId = endingFixtureRegular,
    Size size = const Size(1440, 900),
    ExternalUrlLauncher? launcher,
    Key? key,
    bool settle = true,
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
          body: EndingsScreen(
            key: key,
            repository: repository ?? endingRepository(),
            progress: progress,
            profileId: profileId,
            launcher: launcher ?? (_) async => true,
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

  String detailProgress(WidgetTester tester) {
    final bar = tester.widget<AppProgressBar>(
      find.byKey(const Key('endings-detail-progress')),
    );
    return bar.trailing ?? '';
  }

  testWidgets('wide layout shows four cards and the selected path detail', (
    tester,
  ) async {
    await pumpEndings(tester);

    for (final id in const ['survivor', 'savior', 'fallen', 'debtor']) {
      expect(find.byKey(ValueKey('endings-card-$id')), findsOneWidget);
    }
    expect(find.byKey(const Key('endings-grid-heading')), findsOneWidget);
    expect(find.byKey(const Key('endings-detail')), findsOneWidget);
    expect(find.text('0 / 29'), findsWidgets);
    expect(detailProgress(tester), '0 / 29');

    final card = tester.getTopLeft(
      find.byKey(const ValueKey('endings-card-survivor')),
    );
    final detail = tester.getTopLeft(find.byKey(const Key('endings-detail')));
    expect(card.dx, lessThan(detail.dx));

    await tester.ensureVisible(
      find.byKey(const ValueKey('endings-card-savior')),
    );
    await tester.tap(find.byKey(const ValueKey('endings-card-savior')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('endings-detail-name'))).data,
      'Savior',
    );
    expect(detailProgress(tester), '0 / 46');
    expect(find.text('ALLY · Mr. Kerman · Fence'), findsWidgets);
  });

  testWidgets('toggling a step persists across a rebuilt screen', (
    tester,
  ) async {
    await pumpEndings(tester);

    await tester.ensureVisible(
      find.byKey(const ValueKey('endings-step-survivor-prep-1')),
    );
    await tester.tap(
      find.byKey(const ValueKey('endings-step-survivor-prep-1')),
    );
    await tester.pumpAndSettle();

    expect(detailProgress(tester), '1 / 29');
    expect(
      await progress.isDone(
        profileId: endingFixtureRegular,
        endingId: 'survivor',
        stepId: 'survivor-prep-1',
      ),
      isTrue,
    );

    // A new screen state reads the row back from SQLite.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpEndings(tester, key: const Key('reloaded'));
    expect(detailProgress(tester), '1 / 29');
  });

  testWidgets('reset clears one path after confirmation', (tester) async {
    await progress.setDone(
      profileId: endingFixtureRegular,
      endingId: 'survivor',
      stepId: 'survivor-prep-1',
      done: true,
    );
    await progress.setDone(
      profileId: endingFixtureRegular,
      endingId: 'savior',
      stepId: 'savior-prep-1',
      done: true,
    );
    await pumpEndings(tester);

    expect(detailProgress(tester), '1 / 29');
    await tester.tap(find.byKey(const Key('endings-reset')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('endings-reset-dialog')), findsOneWidget);

    await tester.tap(find.byKey(const Key('endings-reset-cancel')));
    await tester.pumpAndSettle();
    expect(detailProgress(tester), '1 / 29');

    await tester.tap(find.byKey(const Key('endings-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('endings-reset-confirm')));
    await tester.pumpAndSettle();

    expect(detailProgress(tester), '0 / 29');
    expect(await progress.completedStepIds(endingFixtureRegular, 'savior'), {
      'savior-prep-1',
    }, reason: 'resetting one path must not clear another');
  });

  testWidgets('switching profile shows that profile progress', (tester) async {
    await pumpEndings(tester);
    await tester.ensureVisible(
      find.byKey(const ValueKey('endings-step-survivor-prep-1')),
    );
    await tester.tap(
      find.byKey(const ValueKey('endings-step-survivor-prep-1')),
    );
    await tester.pumpAndSettle();
    expect(detailProgress(tester), '1 / 29');

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpEndings(
      tester,
      profileId: endingFixturePve,
      key: const Key('pve'),
    );
    expect(detailProgress(tester), '0 / 29');

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpEndings(tester, key: const Key('regular-again'));
    expect(detailProgress(tester), '1 / 29');
  });

  testWidgets('a focused step toggles with Space and Enter', (tester) async {
    await pumpEndings(tester);
    final step = find.byKey(const ValueKey('endings-step-survivor-prep-1'));
    await tester.ensureVisible(step);

    // Tapping also gives the row focus, so the keyboard event reaches it.
    await tester.tap(step);
    await tester.pumpAndSettle();
    expect(detailProgress(tester), '1 / 29');

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(detailProgress(tester), '0 / 29');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(detailProgress(tester), '1 / 29');
  });

  testWidgets('narrow layout stacks cards and an inline checklist', (
    tester,
  ) async {
    await pumpEndings(tester, size: const Size(800, 1000));

    expect(find.byKey(const Key('endings-grid-heading')), findsNothing);
    expect(find.byKey(const Key('endings-detail')), findsOneWidget);
    for (final id in const ['survivor', 'savior', 'fallen', 'debtor']) {
      expect(find.byKey(ValueKey('endings-card-$id')), findsOneWidget);
    }

    await tester.ensureVisible(
      find.byKey(const ValueKey('endings-card-debtor')),
    );
    await tester.tap(find.byKey(const ValueKey('endings-card-debtor')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('endings-detail-name'))).data,
      'Debtor',
    );
    expect(detailProgress(tester), '0 / 45');
  });

  testWidgets('shows the typed load error and can retry', (tester) async {
    var attempts = 0;
    final repository = EndingRepository(
      loadSource: () async {
        attempts++;
        if (attempts == 1) {
          throw const FileSystemException('asset missing');
        }
        return readEndingAsset();
      },
    );
    await pumpEndings(tester, repository: repository);

    expect(find.byKey(const Key('endings-error')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('endings-error-reason'))).data,
      'unreadable',
    );
    expect(find.byKey(const Key('endings-error-message')), findsOneWidget);

    await tester.tap(find.byKey(const Key('endings-error-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('endings-detail')), findsOneWidget);
    expect(attempts, 2);
  });

  testWidgets('shows a loading state while the asset is pending', (
    tester,
  ) async {
    final pending = Completer<String>();
    await pumpEndings(
      tester,
      repository: EndingRepository(loadSource: () => pending.future),
      settle: false,
    );
    expect(find.byKey(const Key('endings-loading')), findsOneWidget);

    pending.complete(readEndingAsset());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('endings-detail')), findsOneWidget);
  });

  testWidgets('attribution links to TarkovProject through the launcher', (
    tester,
  ) async {
    Uri? opened;
    await pumpEndings(
      tester,
      launcher: (url) async {
        opened = url;
        return true;
      },
    );

    expect(find.byKey(const Key('endings-choice-note')), findsOneWidget);
    expect(find.textContaining('No game art is bundled'), findsOneWidget);

    await tester.tap(find.byKey(const Key('endings-source-overview')));
    await tester.pumpAndSettle();
    expect(opened, Uri.parse('https://www.tarkovproject.app/en/storyline'));

    final source = find.text('Open the Survivor guide on TarkovProject');
    await tester.ensureVisible(source);
    await tester.tap(source);
    await tester.pumpAndSettle();
    expect(
      opened,
      Uri.parse('https://www.tarkovproject.app/en/storyline/survivor'),
    );
  });

  testWidgets('renders the 1440 ending workspace', (tester) async {
    await pumpEndings(tester, size: const Size(1440, 900));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/endings_1440.png'),
    );
  });
}
