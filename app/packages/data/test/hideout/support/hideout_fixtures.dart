import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// Resolves the committed hideout fixture directory from the package URI.
Future<Directory> hideoutFixtureDirectory() async {
  final libraryUri = await Isolate.resolvePackageUri(
    Uri.parse('package:tarkov_companion_data/tarkov_companion_data.dart'),
  );
  if (libraryUri == null) {
    throw StateError('Could not resolve the data package URI.');
  }
  return Directory.fromUri(libraryUri.resolve('../test/fixtures/hideout/'));
}

/// The 26 real `hideoutStation` payloads copied from the applied dataset.
Future<List<Map<String, Object?>>> hideoutStationPayloads() async {
  final file = File('${(await hideoutFixtureDirectory()).path}stations.json');
  final decoded = jsonDecode(await file.readAsString());
  return [
    for (final entry in decoded as List) (entry as Map).cast<String, Object?>(),
  ];
}

/// Item and quest-item display names keyed by id.
Future<Map<String, String>> hideoutItemNames() async {
  final file = File('${(await hideoutFixtureDirectory()).path}names.json');
  final decoded = jsonDecode(await file.readAsString()) as Map;
  return {
    for (final entry in decoded.entries)
      '${entry.key}': (entry.value as Map)['name'] as String,
  };
}

/// Trader display names keyed by id.
Future<Map<String, String>> hideoutTraderNames() async {
  final file = File('${(await hideoutFixtureDirectory()).path}traders.json');
  final decoded = jsonDecode(await file.readAsString()) as Map;
  return {
    for (final entry in decoded.entries) '${entry.key}': '${entry.value}',
  };
}

/// Seeds every station, the item/quest-item names it references and all traders.
Future<void> seedHideoutData(
  AppDatabase db, {
  List<Map<String, Object?>>? stations,
}) async {
  final payloads = stations ?? await hideoutStationPayloads();
  final names = await hideoutItemNames();
  final traders = await hideoutTraderNames();

  for (final entry in names.entries) {
    final questItem = questItemIds.contains(entry.key);
    if (questItem) {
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
            mode: InsertMode.insertOrReplace,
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
            mode: InsertMode.insertOrReplace,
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
          mode: InsertMode.insertOrReplace,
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
          mode: InsertMode.insertOrReplace,
        );
  }
}

/// Quest items are the ids present in `names.json` but not catalog items in the
/// real dataset; the fixture only carries names, so mark the quest-only ids
/// used by the tests explicitly.
/// Quest item ids used by the aggregation tests. They are real bundle ids whose
/// names live in `names.json`.
const questItemIds = <String>{
  '590c62a386f77412b0130255',
  '590dde5786f77405e71908b2',
  '5910922b86f7747d96753483',
};

/// A compact goal for a data test.
final class QuestGoal {
  const QuestGoal({
    required this.id,
    required this.type,
    required this.count,
    this.itemIds = const [],
    this.questItemId,
    this.useAnyItemIds = const [],
  });

  final String id;
  final String type;
  final int count;
  final List<String> itemIds;
  final String? questItemId;
  final List<String> useAnyItemIds;
}

/// Inserts one task with [goals] as its objectives.
Future<void> insertQuest(
  AppDatabase db, {
  required String id,
  required List<QuestGoal> goals,
  String? state,
  bool ignored = false,
}) async {
  final now = DateTime.utc(2026, 11, 30, 12);
  await db
      .into(db.tasks)
      .insert(
        TasksCompanion.insert(
          id: id,
          name: id,
          payload: jsonEncode({'id': id, 'name': id, 'normalizedName': id}),
        ),
        mode: InsertMode.insertOrReplace,
      );
  for (final goal in goals) {
    final payload = <String, Object?>{
      'id': goal.id,
      'type': goal.type,
      'count': goal.count,
      'optional': false,
      if (goal.itemIds.isNotEmpty) 'itemIds': goal.itemIds,
      if (goal.questItemId != null) 'questItemId': goal.questItemId,
      if (goal.useAnyItemIds.isNotEmpty) 'useAnyItemIds': goal.useAnyItemIds,
    };
    await db
        .into(db.taskObjectives)
        .insert(
          TaskObjectivesCompanion.insert(
            id: goal.id,
            taskId: id,
            type: goal.type,
            count: Value(goal.count),
            payload: jsonEncode(payload),
          ),
          mode: InsertMode.insertOrReplace,
        );
  }
  if (state != null) {
    await db
        .into(db.questProgress)
        .insert(
          QuestProgressCompanion.insert(
            profileId: 'profile-regular',
            questId: id,
            state: state,
            ignored: Value(ignored),
            updatedAt: now,
          ),
          mode: InsertMode.insertOrReplace,
        );
  }
}

/// Opens an in-memory database with the hideout corpus and two profiles.
Future<AppDatabase> openHideoutDatabase({bool seedStations = true}) async {
  final db = AppDatabase.memory();
  await db.customSelect('SELECT 1').get();
  final now = DateTime.utc(2026, 11, 30, 12);
  for (final profile in const [
    (id: 'profile-regular', mode: 'regular'),
    (id: 'profile-pve', mode: 'pve'),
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
  if (seedStations) {
    await seedHideoutData(db);
  }
  return db;
}
