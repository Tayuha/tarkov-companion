import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import 'support/hideout_fixtures.dart';

const _roubles = '5449016a4bdc2d6f028b456f';
const _bandage = '544fb25a4bdc2dfb738b4567';
const _leatherman = '544fb5454bdc2df8738b456a';
const _matches = '57347b8b24597737dd42e192';
const _questItem = '590c62a386f77412b0130255';

List<Map<String, Object?>> _stations() => [
  {
    'id': 'station-a',
    'name': 'Alpha',
    'levels': [
      {
        'id': 'station-a-1',
        'level': 1,
        'itemRequirements': [
          {'itemId': _roubles, 'count': 2},
          {'itemId': _matches, 'count': 3},
        ],
      },
      {
        'id': 'station-a-2',
        'level': 2,
        'itemRequirements': [
          {'itemId': _roubles, 'count': 5},
        ],
      },
    ],
  },
  {
    'id': 'station-b',
    'name': 'Bravo',
    'levels': [
      {
        'id': 'station-b-1',
        'level': 1,
        'itemRequirements': [
          {'itemId': _bandage, 'count': 4},
        ],
      },
    ],
  },
];

void main() {
  late AppDatabase db;
  late HideoutRepository hideout;
  late RequirementSummaryRepository requirements;

  setUp(() async {
    db = await openHideoutDatabase(seedStations: false);
    await seedHideoutData(db, stations: _stations());
    hideout = HideoutRepository(db);
    requirements = RequirementSummaryRepository(db);

    await insertQuest(
      db,
      id: 'quest-active',
      state: 'in-progress',
      goals: const [
        QuestGoal(
          id: 'goal-give',
          type: 'giveItem',
          count: 3,
          itemIds: [_roubles],
        ),
        QuestGoal(
          id: 'goal-find',
          type: 'findItem',
          count: 2,
          itemIds: [_matches],
        ),
        QuestGoal(
          id: 'goal-plant',
          type: 'plantItem',
          count: 1,
          itemIds: [_bandage],
        ),
        QuestGoal(
          id: 'goal-sell',
          type: 'sellItem',
          count: 4,
          itemIds: [_roubles],
        ),
        QuestGoal(
          id: 'goal-use',
          type: 'useItem',
          count: 5,
          useAnyItemIds: [_leatherman],
        ),
        QuestGoal(
          id: 'goal-quest-item',
          type: 'giveQuestItem',
          count: 1,
          questItemId: _questItem,
        ),
      ],
    );
    await insertQuest(
      db,
      id: 'quest-completed',
      state: 'completed',
      goals: const [
        QuestGoal(
          id: 'goal-completed',
          type: 'giveItem',
          count: 10,
          itemIds: [_roubles],
        ),
      ],
    );
    await insertQuest(
      db,
      id: 'quest-ignored',
      state: 'not-started',
      ignored: true,
      goals: const [
        QuestGoal(
          id: 'goal-ignored',
          type: 'giveItem',
          count: 100,
          itemIds: [_roubles],
        ),
      ],
    );
  });

  tearDown(() => db.close());

  test(
    'hideout counts cover every unbuilt level and exclude built ones',
    () async {
      await hideout.buildLevel('profile-regular', 'station-a', 1);

      final summary = await requirements.summarize(
        'profile-regular',
        filter: RequirementFilter.hideout,
        questScope: QuestRequirementScope.active,
      );

      expect(summary.items, hasLength(2));
      expect(_count(summary, _roubles), 5);
      expect(_count(summary, _bandage), 4);
      expect(_count(summary, _matches), 0);
      expect(
        summary.items.singleWhere((item) => item.itemId == _roubles).name,
        'Roubles',
      );
    },
  );

  test(
    'quest objectives cover give, find, plant, sell, use and quest items',
    () async {
      final summary = await requirements.summarize(
        'profile-regular',
        filter: RequirementFilter.quests,
      );

      expect(_count(summary, _roubles), 7);
      expect(_count(summary, _matches), 2);
      expect(_count(summary, _bandage), 1);
      expect(_count(summary, _leatherman), 5);
      expect(_count(summary, _questItem), 1);
      expect(
        summary.items.singleWhere((item) => item.itemId == _questItem).name,
        'Sliderkey Secure Flash drive',
      );
    },
  );

  test(
    'active scope omits completed quests; all scope includes them',
    () async {
      final active = await requirements.summarize(
        'profile-regular',
        filter: RequirementFilter.quests,
        questScope: QuestRequirementScope.active,
      );
      final all = await requirements.summarize(
        'profile-regular',
        filter: RequirementFilter.quests,
        questScope: QuestRequirementScope.all,
      );

      expect(_count(active, _roubles), 7);
      expect(_count(all, _roubles), 17);
    },
  );

  test('ignored quests never contribute', () async {
    final all = await requirements.summarize(
      'profile-regular',
      filter: RequirementFilter.quests,
      questScope: QuestRequirementScope.all,
    );
    expect(_count(all, _roubles), 17);
  });

  test('sources merge and filters select their own count', () async {
    await hideout.buildLevel('profile-regular', 'station-a', 1);

    final all = await requirements.summarize(
      'profile-regular',
      questScope: QuestRequirementScope.active,
    );
    final roubles = all.items.singleWhere((item) => item.itemId == _roubles);
    expect(roubles.hideoutCount, 5);
    expect(roubles.questCount, 7);
    expect(roubles.count, 12);
    expect(roubles.countFor(RequirementFilter.all), 12);
    expect(roubles.countFor(RequirementFilter.hideout), 5);
    expect(roubles.countFor(RequirementFilter.quests), 7);
    expect(roubles.sources, {
      RequirementSource.hideout,
      RequirementSource.quests,
    });

    final hideoutOnly = await requirements.summarize(
      'profile-regular',
      filter: RequirementFilter.hideout,
    );
    expect(hideoutOnly.items.map((item) => item.itemId).toSet(), {
      _roubles,
      _bandage,
    });

    final questOnly = await requirements.summarize(
      'profile-regular',
      filter: RequirementFilter.quests,
      questScope: QuestRequirementScope.active,
    );
    expect(
      questOnly.items.map((item) => item.itemId).toSet(),
      containsAll({_roubles, _matches, _bandage, _leatherman, _questItem}),
    );
    expect(
      questOnly.items.map((item) => item.itemId),
      isNot(contains('other')),
    );
  });

  test('rows sort by filtered count descending then name', () async {
    final summary = await requirements.summarize(
      'profile-regular',
      filter: RequirementFilter.quests,
      questScope: QuestRequirementScope.active,
    );
    final counts = [for (final item in summary.items) item.questCount];
    final sorted = [...counts]..sort((int a, int b) => b.compareTo(a));
    expect(counts, orderedEquals(sorted));
    expect(summary.items.first.itemId, _roubles);
  });

  test(
    'a profile with no quests and no stations yields an empty summary',
    () async {
      await db.delete(db.objectiveProgress).go();
      await db.delete(db.questProgress).go();
      await db.delete(db.taskObjectives).go();
      await db.delete(db.tasks).go();
      await db.delete(db.hideoutStations).go();
      final empty = await requirements.summarize('profile-regular');

      expect(empty.isEmpty, isTrue);
      expect(empty.totalCount, 0);
    },
  );

  test(
    'a profile-less summary counts every hideout level and no quests',
    () async {
      final summary = await requirements.summarize(null);
      expect(_count(summary, _roubles), 7);
      expect(_count(summary, _matches), 3);
      expect(_count(summary, _bandage), 4);
      expect(summary.items.every((item) => item.questCount == 0), isTrue);
    },
  );
}

int _count(RequirementSummary summary, String itemId) {
  for (final item in summary.items) {
    if (item.itemId == itemId) {
      return item.countFor(summary.filter);
    }
  }
  return 0;
}
