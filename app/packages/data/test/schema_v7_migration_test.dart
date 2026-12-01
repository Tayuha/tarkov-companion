import 'package:drift/drift.dart' show Value;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import 'support/database_helpers.dart';

/// Seeds a real schema-v6 file. `onCreate` builds the shipped (v7) schema, so
/// the new table is dropped afterwards to leave a genuine v6 file.
Future<void> _seedV6(String path) async {
  final db = AppDatabase.atPath(path, targetSchemaVersion: 6);
  final now = DateTime.utc(2026, 11, 29, 12);
  await insertProfile(db, now: now);
  await db
      .into(db.questProgress)
      .insert(
        QuestProgressCompanion.insert(
          profileId: 'profile-regular',
          questId: 'quest-debut',
          state: 'completed',
          updatedAt: now,
        ),
      );
  await db.customStatement('DROP TABLE "endingProgress"');
  await db.customStatement('DROP TABLE "hideoutLevels"');
  await db.close();
}

void main() {
  test('v6 -> v7 adds endingProgress without touching quest progress and '
      'backs up the v6 file', () async {
    final directory = createTemporaryDirectory(addTearDown);
    final path = '${directory.path}/tarkov_companion.sqlite';
    await _seedV6(path);

    final result = await openAppDatabase(path);
    expect(result, isA<DatabaseOpened>());
    final opened = result as DatabaseOpened;
    addTearDown(opened.close);

    expect(opened.fromVersion, 6);
    expect(opened.toVersion, 8);
    expect(opened.backup, isNotNull);
    expect(opened.backup!.existsSync(), isTrue);
    expect(await readPragma(opened.database, 'PRAGMA user_version'), 8);

    final columns = await opened.database
        .customSelect('PRAGMA table_info(endingProgress)')
        .get();
    expect(
      columns.map((row) => row.read<String>('name')),
      containsAll(<String>[
        'profileId',
        'endingId',
        'stepId',
        'done',
        'updatedAt',
      ]),
    );

    // A v6 profile keeps its quest row and starts with an empty checklist.
    final quest = await opened.database
        .select(opened.database.questProgress)
        .getSingle();
    expect(quest.questId, 'quest-debut');
    expect(quest.state, 'completed');
    expect(
      await opened.database.select(opened.database.endingProgress).get(),
      isEmpty,
    );

    // The new table accepts a step and cascades with its profile.
    await opened.database
        .into(opened.database.endingProgress)
        .insert(
          EndingProgressCompanion.insert(
            profileId: 'profile-regular',
            endingId: 'survivor',
            stepId: 'survivor-prep-1',
            done: const Value(true),
            updatedAt: DateTime.utc(2026, 11, 29, 13),
          ),
        );
    expect(
      await opened.database.select(opened.database.endingProgress).get(),
      hasLength(1),
    );
    await (opened.database.delete(
      opened.database.profiles,
    )..where((row) => row.id.equals('profile-regular'))).go();
    expect(
      await opened.database.select(opened.database.endingProgress).get(),
      isEmpty,
      reason: 'deleting a profile cascades to its ending progress',
    );

    // The backup is the pre-migration state: v6, without the new table.
    final backup = sqlite.sqlite3.open(
      opened.backup!.path,
      mode: sqlite.OpenMode.readOnly,
    );
    addTearDown(backup.close);
    expect(backup.select('PRAGMA user_version').single['user_version'], 6);
    expect(
      backup.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' "
        "AND name = 'endingProgress'",
      ),
      isEmpty,
    );
    expect(
      backup.select('SELECT state FROM questProgress').single['state'],
      'completed',
    );
  });
}
