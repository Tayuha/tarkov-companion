import 'package:drift/drift.dart' show Value;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import '../support/database_helpers.dart';

/// Seeds a real schema-v7 file. `onCreate` builds the shipped (v8) schema, so
/// the new table is dropped afterwards to leave a genuine v7 file.
Future<void> _seedV7(String path) async {
  final db = AppDatabase.atPath(path, targetSchemaVersion: 7);
  final now = DateTime.utc(2026, 11, 30, 12);
  await insertProfile(db, now: now);
  await db
      .into(db.questProgress)
      .insert(
        QuestProgressCompanion.insert(
          profileId: 'profile-regular',
          questId: 'quest-debut',
          state: 'in-progress',
          updatedAt: now,
        ),
      );
  await db
      .into(db.endingProgress)
      .insert(
        EndingProgressCompanion.insert(
          profileId: 'profile-regular',
          endingId: 'survivor',
          stepId: 'survivor-prep-1',
          done: const Value(true),
          updatedAt: now,
        ),
      );
  await insertItem(db, id: 'item-roubles', name: 'Roubles');
  await db.customStatement('DROP TABLE "hideoutLevels"');
  await db.close();
}

void main() {
  test('v7 -> v8 adds hideoutLevels without touching progress and backs up '
      'the v7 file', () async {
    final directory = createTemporaryDirectory(addTearDown);
    final path = '${directory.path}/tarkov_companion.sqlite';
    await _seedV7(path);

    final result = await openAppDatabase(path);
    expect(result, isA<DatabaseOpened>());
    final opened = result as DatabaseOpened;
    addTearDown(opened.close);

    expect(opened.fromVersion, 7);
    expect(opened.toVersion, 8);
    expect(opened.backup, isNotNull);
    expect(opened.backup!.existsSync(), isTrue);
    expect(await readPragma(opened.database, 'PRAGMA user_version'), 8);

    final columns = await opened.database
        .customSelect('PRAGMA table_info(hideoutLevels)')
        .get();
    expect(
      columns.map((row) => row.read<String>('name')),
      containsAll(<String>['profileId', 'stationId', 'level', 'builtAt']),
    );
    final indexes = await opened.database
        .customSelect('PRAGMA index_list(hideoutLevels)')
        .get();
    expect(
      indexes.map((row) => row.read<String>('name')),
      contains('hideoutLevelsStation'),
    );

    // Existing player and game rows survive the upgrade.
    expect(
      (await opened.database.select(opened.database.questProgress).getSingle())
          .state,
      'in-progress',
    );
    expect(
      await opened.database.select(opened.database.endingProgress).get(),
      hasLength(1),
    );
    expect(
      await opened.database.select(opened.database.items).get(),
      hasLength(1),
    );
    expect(
      await opened.database.select(opened.database.hideoutLevels).get(),
      isEmpty,
    );

    // The new table accepts a built level and cascades with its profile.
    await opened.database
        .into(opened.database.hideoutLevels)
        .insert(
          HideoutLevelsCompanion.insert(
            profileId: 'profile-regular',
            stationId: 'station-heating',
            level: 1,
            builtAt: DateTime.utc(2026, 11, 30, 13),
          ),
        );
    expect(
      await opened.database.select(opened.database.hideoutLevels).get(),
      hasLength(1),
    );
    await (opened.database.delete(
      opened.database.profiles,
    )..where((row) => row.id.equals('profile-regular'))).go();
    expect(
      await opened.database.select(opened.database.hideoutLevels).get(),
      isEmpty,
      reason: 'deleting a profile cascades to its hideout levels',
    );

    // The backup is the pre-migration state: v7, without the new table.
    final backup = sqlite.sqlite3.open(
      opened.backup!.path,
      mode: sqlite.OpenMode.readOnly,
    );
    addTearDown(backup.close);
    expect(backup.select('PRAGMA user_version').single['user_version'], 7);
    expect(
      backup.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' "
        "AND name = 'hideoutLevels'",
      ),
      isEmpty,
    );
    expect(
      backup.select('SELECT state FROM questProgress').single['state'],
      'in-progress',
    );
  });
}
