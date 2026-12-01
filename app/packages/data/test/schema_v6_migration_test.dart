import 'package:drift/drift.dart' show Value;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import 'support/database_helpers.dart';

/// Removes the v6 addition that `onCreate` built, leaving a genuine v5 file.
Future<void> _dropV6(AppDatabase db) async {
  await db.customStatement('ALTER TABLE "questProgress" DROP COLUMN "ignored"');
  await db.customStatement('DROP TABLE "endingProgress"');
  await db.customStatement('DROP TABLE "hideoutLevels"');
}

Future<void> _seedV5(String path) async {
  final db = AppDatabase.atPath(path, targetSchemaVersion: 5);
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
  await _dropV6(db);
  await db.close();
}

void main() {
  test('v5 -> v6 adds questProgress.ignored with a false default, keeps the '
      'recorded state and backs up the v5 file', () async {
    final directory = createTemporaryDirectory(addTearDown);
    final path = '${directory.path}/tarkov_companion.sqlite';
    await _seedV5(path);

    final result = await openAppDatabase(path);
    expect(result, isA<DatabaseOpened>());
    final opened = result as DatabaseOpened;
    addTearDown(opened.close);

    expect(opened.fromVersion, 5);
    expect(opened.toVersion, 8);
    expect(opened.backup, isNotNull);
    expect(opened.backup!.existsSync(), isTrue);
    expect(await readPragma(opened.database, 'PRAGMA user_version'), 8);
    expect(
      await opened.database
          .customSelect(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' "
            "AND name = 'endingProgress'",
          )
          .get(),
      hasLength(1),
    );

    final columns = await opened.database
        .customSelect('PRAGMA table_info(questProgress)')
        .get();
    expect(columns.map((row) => row.read<String>('name')), contains('ignored'));

    final row = await opened.database
        .select(opened.database.questProgress)
        .getSingle();
    expect(row.questId, 'quest-debut');
    expect(row.state, 'completed');
    expect(row.ignored, isFalse, reason: 'a v5 row is not ignored by default');

    // The flag is writable and independent of the recorded state.
    await (opened.database.update(opened.database.questProgress)
          ..where((entry) => entry.questId.equals('quest-debut')))
        .write(const QuestProgressCompanion(ignored: Value(true)));
    final updated = await opened.database
        .select(opened.database.questProgress)
        .getSingle();
    expect(updated.ignored, isTrue);
    expect(updated.state, 'completed');

    // The backup is the pre-migration state: v5, without the ignored column.
    final backup = sqlite.sqlite3.open(
      opened.backup!.path,
      mode: sqlite.OpenMode.readOnly,
    );
    addTearDown(backup.close);
    expect(backup.select('PRAGMA user_version').single['user_version'], 5);
    expect(
      backup
          .select('PRAGMA table_info(questProgress)')
          .map((row) => row['name']),
      isNot(contains('ignored')),
    );
    expect(
      backup.select('SELECT state FROM questProgress').single['state'],
      'completed',
    );
    expect(
      backup.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' "
        "AND name = 'endingProgress'",
      ),
      isEmpty,
    );
  });
}
