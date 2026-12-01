import 'dart:convert';
import 'dart:io';

import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// Resolves the data package's hideout fixture directory from either `app/` or
/// `app/packages/features/`.
Future<Directory> _fixtureDirectory() async {
  for (final path in <String>[
    '../data/test/fixtures/hideout',
    'packages/data/test/fixtures/hideout',
    'app/packages/data/test/fixtures/hideout',
  ]) {
    final directory = Directory(path);
    if (directory.existsSync()) {
      return directory;
    }
  }
  throw StateError('Could not find the data hideout fixtures.');
}

Future<List<Map<String, Object?>>> hideoutStations() async {
  final file = File('${(await _fixtureDirectory()).path}/stations.json');
  final decoded = jsonDecode(await file.readAsString()) as List;
  return [for (final entry in decoded) (entry as Map).cast<String, Object?>()];
}

Future<Map<String, String>> hideoutNames() async {
  final file = File('${(await _fixtureDirectory()).path}/names.json');
  final decoded = jsonDecode(await file.readAsString()) as Map;
  return {
    for (final entry in decoded.entries)
      '${entry.key}': (entry.value as Map)['name'] as String,
  };
}

Future<Map<String, String>> hideoutTraders() async {
  final file = File('${(await _fixtureDirectory()).path}/traders.json');
  final decoded = jsonDecode(await file.readAsString()) as Map;
  return {
    for (final entry in decoded.entries) '${entry.key}': '${entry.value}',
  };
}

/// The real bundle ids used by the feature fixtures.
const fixtureRoubles = '5449016a4bdc2d6f028b456f';
const fixtureBandage = '544fb25a4bdc2dfb738b4567';
const fixtureMatches = '57347b8b24597737dd42e192';
const fixtureQuestItem = '590c62a386f77412b0130255';

const fixtureRegular = 'profile-regular';
const fixturePve = 'profile-pve';

/// Seeds stations (the 26 real payloads by default), the names they reference
/// and every trader.
Future<void> seedHideoutStations(
  AppDatabase db, {
  List<Map<String, Object?>>? stations,
}) async {
  final payloads = stations ?? await hideoutStations();
  final names = await hideoutNames();
  final traders = await hideoutTraders();

  for (final entry in names.entries) {
    if (entry.key == fixtureQuestItem) {
      await db
          .into(db.gameRecords)
          .insert(
            GameRecordsCompanion.insert(
              kind: 'questItem',
              id: entry.key,
              payload: jsonEncode({
                'id': entry.key,
                'kind': 'questItem',
                'name': entry.value,
              }),
            ),
          );
    } else {
      await db
          .into(db.items)
          .insert(
            ItemsCompanion.insert(
              id: entry.key,
              name: entry.value,
              shortName: entry.value,
              normalizedName: entry.key,
              payload: '{}',
            ),
          );
    }
  }
  for (final entry in traders.entries) {
    await db
        .into(db.traders)
        .insert(
          TradersCompanion.insert(
            id: entry.key,
            name: entry.value,
            normalizedName: entry.value.toLowerCase(),
            payload: '{}',
          ),
        );
  }
  for (final payload in payloads) {
    await db
        .into(db.hideoutStations)
        .insert(
          HideoutStationsCompanion.insert(
            id: payload['id']! as String,
            name: payload['name']! as String,
            payload: jsonEncode(payload),
          ),
        );
  }
}

/// Replaces only the station rows, keeping names and traders (for tests that
/// start from the full fixture and then narrow the plan).
Future<void> replaceHideoutStations(
  AppDatabase db,
  List<Map<String, Object?>> stations,
) async {
  await db.customStatement('DELETE FROM hideoutStations');
  for (final payload in stations) {
    await db
        .into(db.hideoutStations)
        .insert(
          HideoutStationsCompanion.insert(
            id: payload['id']! as String,
            name: payload['name']! as String,
            payload: jsonEncode(payload),
          ),
        );
  }
}

/// Empties the station, quest and progress rows for the empty-state tests.
Future<void> clearPlannerData(AppDatabase db) async {
  await db.customStatement('DELETE FROM hideoutStations');
  await db.customStatement('DELETE FROM objectiveProgress');
  await db.customStatement('DELETE FROM questProgress');
  await db.customStatement('DELETE FROM taskObjectives');
  await db.customStatement('DELETE FROM tasks');
}

/// Seeds one in-progress quest whose objectives exercise item and quest-item
/// requirements.
Future<void> seedActiveQuest(AppDatabase db) async {
  final now = DateTime.utc(2026, 11, 30, 12);
  const questId = 'quest-supply';
  await db
      .into(db.tasks)
      .insert(
        TasksCompanion.insert(
          id: questId,
          name: 'Supply run',
          payload: jsonEncode({
            'id': questId,
            'name': 'Supply run',
            'normalizedName': 'supply-run',
          }),
        ),
      );
  final goals = <(String, String, int, Map<String, Object?>)>[
    (
      'goal-give',
      'giveItem',
      3,
      {
        'itemIds': [fixtureRoubles],
      },
    ),
    (
      'goal-use',
      'useItem',
      2,
      {
        'useAnyItemIds': [fixtureBandage, fixtureMatches],
      },
    ),
    ('goal-quest', 'findQuestItem', 1, {'questItemId': fixtureQuestItem}),
  ];
  for (final goal in goals) {
    await db
        .into(db.taskObjectives)
        .insert(
          TaskObjectivesCompanion.insert(
            id: goal.$1,
            taskId: questId,
            type: goal.$2,
            payload: jsonEncode({
              'id': goal.$1,
              'type': goal.$2,
              'count': goal.$3,
              'optional': false,
              ...goal.$4,
            }),
          ),
        );
  }
  await db
      .into(db.questProgress)
      .insert(
        QuestProgressCompanion.insert(
          profileId: fixtureRegular,
          questId: questId,
          state: 'in-progress',
          updatedAt: now,
        ),
      );
}

/// Opens an in-memory database with two profiles.
Future<AppDatabase> openHideoutFixtureDatabase({
  bool withStations = true,
  List<Map<String, Object?>>? stations,
  bool withQuest = true,
}) async {
  final db = AppDatabase.memory();
  await db.customSelect('SELECT 1').get();
  final now = DateTime.utc(2026, 11, 30, 12);
  for (final profile in const [
    (id: fixtureRegular, mode: 'regular'),
    (id: fixturePve, mode: 'pve'),
  ]) {
    await db
        .into(db.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: profile.id,
            gameMode: profile.mode,
            createdAt: now,
            updatedAt: now,
          ),
        );
  }
  if (withStations) {
    await seedHideoutStations(db, stations: stations);
  }
  if (withQuest) {
    await seedActiveQuest(db);
  }
  return db;
}

/// A compact two-station plan for the items-needed tests.
List<Map<String, Object?>> compactStations() => [
  {
    'id': 'station-alpha',
    'name': 'Alpha',
    'levels': [
      {
        'id': 'station-alpha-1',
        'level': 1,
        'itemRequirements': [
          {'itemId': fixtureRoubles, 'count': 2},
          {'itemId': fixtureMatches, 'count': 3, 'foundInRaid': true},
        ],
      },
      {
        'id': 'station-alpha-2',
        'level': 2,
        'itemRequirements': [
          {'itemId': fixtureRoubles, 'count': 5},
        ],
      },
    ],
  },
  {
    'id': 'station-bravo',
    'name': 'Bravo',
    'levels': [
      {
        'id': 'station-bravo-1',
        'level': 1,
        'itemRequirements': [
          {'itemId': fixtureBandage, 'count': 4},
          {'itemId': '544fb5454bdc2df8738b456a', 'count': 4},
        ],
      },
    ],
  },
];
