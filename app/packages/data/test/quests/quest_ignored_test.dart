import 'dart:io';

import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import '../support/database_helpers.dart';
import '../support/quest_engine_fixture.dart';

void main() {
  final now = DateTime.utc(2026, 11, 29, 12);

  late AppDatabase db;
  late Directory temporary;
  late QuestRepository repository;

  setUp(() async {
    db = await openMemoryDatabase();
    temporary = createTemporaryDirectory(addTearDown);
    repository = QuestRepository(db, clock: () => now);
    await insertProfile(db, id: 'p1', gameMode: 'regular', now: now);
  });

  tearDown(() => db.close());

  Future<void> ingest(List<Map<String, Object?>> tasks) =>
      ingestTasks(db, temporary, tasks);

  Future<QuestStatus> status(String questId) async {
    final result = await repository.status('p1', questId);
    expect(result, isNotNull);
    return result!;
  }

  group('ignored quests', () {
    setUp(() async {
      await ingest([
        questRecord(id: 'q1', name: 'One'),
        questRecord(id: 'q2', name: 'Two'),
      ]);
    });

    test(
      'preserves a completed state and hides the quest from available',
      () async {
        await repository.setQuestState(
          'p1',
          'q1',
          QuestProgressState.completed,
        );

        await repository.setQuestIgnored('p1', 'q1', true);

        final ignored = await status('q1');
        expect(ignored.ignored, isTrue);
        expect(ignored.recordedState, QuestProgressState.completed);
        expect(ignored.availability, QuestAvailability.completed);

        final available = await repository.availableQuests('p1');
        expect(available.map((entry) => entry.id), isNot(contains('q1')));

        final page = await repository.query(
          QuestQuery(profileId: 'p1', limit: 10),
        );
        final summary = page.quests.firstWhere((entry) => entry.id == 'q1');
        expect(summary.ignored, isTrue);
        expect(summary.progressState, QuestProgressState.completed);
      },
    );

    test('ignoring a not-started quest creates no recorded state', () async {
      await repository.setQuestIgnored('p1', 'q2', true);

      final ignored = await status('q2');
      expect(ignored.ignored, isTrue);
      expect(ignored.recordedState, QuestProgressState.notStarted);

      final row = await (db.select(
        db.questProgress,
      )..where((entry) => entry.questId.equals('q2'))).getSingle();
      expect(row.state, 'not-started');
      expect(row.ignored, isTrue);

      await repository.setQuestIgnored('p1', 'q2', false);
      expect((await status('q2')).ignored, isFalse);
      expect(
        await (db.select(
          db.questProgress,
        )..where((entry) => entry.questId.equals('q2'))).get(),
        isEmpty,
        reason: 'clearing an ignore-only row removes it again',
      );
    });

    test(
      'a positive objective count starts progress without clearing ignore',
      () async {
        await ingest([
          questRecord(
            id: 'q3',
            name: 'Three',
            objectives: [
              objectiveRecord(id: 'q3-main', type: 'shoot', count: 2),
            ],
          ),
        ]);
        await repository.setQuestIgnored('p1', 'q3', true);

        await repository.setObjectiveCount('p1', 'q3', 'q3-main', 1);

        final updated = await status('q3');
        expect(updated.ignored, isTrue);
        expect(updated.recordedState, QuestProgressState.inProgress);
      },
    );

    test('reverting an ignored quest keeps the flag', () async {
      await repository.setQuestState('p1', 'q1', QuestProgressState.completed);
      await repository.setQuestIgnored('p1', 'q1', true);

      await repository.setQuestState('p1', 'q1', QuestProgressState.notStarted);

      final reverted = await status('q1');
      expect(reverted.ignored, isTrue);
      expect(reverted.recordedState, QuestProgressState.notStarted);
    });

    test('ignore is profile-scoped', () async {
      await insertProfile(db, id: 'p2', gameMode: 'pve', now: now);
      await repository.setQuestIgnored('p1', 'q1', true);

      expect((await status('q1')).ignored, isTrue);
      expect((await repository.status('p2', 'q1'))!.ignored, isFalse);
    });
  });

  group('kappa and lightkeeper filters', () {
    setUp(() async {
      await ingest([
        questRecord(id: 'plain', name: 'Plain'),
        questRecord(id: 'kappa', name: 'Kappa', kappaRequired: true),
        {
          ...questRecord(id: 'lightkeeper', name: 'Lightkeeper'),
          'lightkeeperRequired': true,
        },
      ]);
    });

    test('statuses expose the payload Lightkeeper flag', () async {
      expect((await status('plain')).lightkeeperRequired, isFalse);
      expect((await status('lightkeeper')).lightkeeperRequired, isTrue);
      expect((await status('kappa')).kappaRequired, isTrue);
    });

    test('query applies both requirement filters', () async {
      Future<List<String>> ids(QuestFilters filters) async {
        final page = await repository.query(
          QuestQuery(filters: filters, profileId: 'p1', limit: 10),
        );
        return [for (final quest in page.quests) quest.id];
      }

      expect(await ids(const QuestFilters(kappaRequired: true)), ['kappa']);
      expect(await ids(const QuestFilters(lightkeeperRequired: true)), [
        'lightkeeper',
      ]);
      expect(await ids(const QuestFilters(kappaRequired: false)), [
        'lightkeeper',
        'plain',
      ]);
      expect(
        await repository.count(
          const QuestQuery(
            filters: QuestFilters(lightkeeperRequired: true),
            profileId: 'p1',
          ),
        ),
        1,
      );
    });
  });
}
