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
    await setPlayerLevel(db, 'p1', 10);
    await ingestTasks(db, temporary, [
      questRecord(id: 'a', name: 'Chain Start'),
      questRecord(
        id: 'b',
        name: 'Chain Middle',
        taskRequirements: [requiresQuest('a')],
      ),
      questRecord(
        id: 'c',
        name: 'Chain End',
        minPlayerLevel: 50,
        taskRequirements: [requiresQuest('b')],
      ),
      questRecord(id: 'solo', name: 'Solo Task'),
    ]);
    await repository.setQuestState('p1', 'a', QuestProgressState.completed);
  });

  tearDown(() => db.close());

  test(
    'chain carries a completed prerequisite and a locked dependent',
    () async {
      final chain = await repository.chain('b', profileId: 'p1');
      expect(chain, isNotNull);
      chain!;

      expect(chain.isLinked, isTrue);
      expect(chain.previous, hasLength(1));
      expect(chain.previous.single.questId, 'a');
      expect(chain.previous.single.name, 'Chain Start');
      expect(chain.previous.single.recordedState, QuestProgressState.completed);
      expect(chain.previous.single.availability, QuestAvailability.completed);

      expect(chain.current.questId, 'b');
      expect(chain.current.name, 'Chain Middle');
      expect(chain.current.recordedState, QuestProgressState.notStarted);
      expect(chain.current.availability, QuestAvailability.available);

      expect(chain.next, hasLength(1));
      expect(chain.next.single.questId, 'c');
      expect(chain.next.single.name, 'Chain End');
      expect(chain.next.single.recordedState, QuestProgressState.notStarted);
      expect(chain.next.single.availability, QuestAvailability.locked);
      expect(chain.next.single.isLocked, isTrue);

      expect(chain.nodes.map((node) => node.questId), ['a', 'b', 'c']);
    },
  );

  test('a quest with no neighbours has no chain', () async {
    final chain = await repository.chain('solo', profileId: 'p1');
    expect(chain, isNotNull);
    chain!;
    expect(chain.previous, isEmpty);
    expect(chain.next, isEmpty);
    expect(chain.isLinked, isFalse);
    expect(chain.nodes.single.questId, 'solo');
  });

  test('without a profile the chain has names but no derived state', () async {
    final chain = await repository.chain('b');
    expect(chain, isNotNull);
    expect(chain!.previous.single.name, 'Chain Start');
    expect(chain.previous.single.recordedState, QuestProgressState.notStarted);
    expect(chain.previous.single.availability, isNull);
    expect(chain.current.availability, isNull);
    expect(chain.next.single.availability, isNull);
  });

  test('an unknown quest has no chain', () async {
    expect(await repository.chain('missing', profileId: 'p1'), isNull);
  });

  test('a prerequisite missing from the dataset is not invented', () async {
    await ingestTasks(db, temporary, [
      questRecord(
        id: 'orphan-parent',
        name: 'Orphan Parent',
        taskRequirements: [requiresQuest('gone')],
      ),
    ]);

    final chain = await repository.chain('orphan-parent', profileId: 'p1');
    expect(chain, isNotNull);
    expect(chain!.previous, isEmpty);
    expect(chain.isLinked, isFalse);
  });
}
