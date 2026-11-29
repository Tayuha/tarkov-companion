import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import '../support/database_helpers.dart';
import 'support/progress_test_support.dart';

void main() {
  final now = DateTime.utc(2026, 11, 29, 15);

  late AppDatabase database;
  late ProfileRepository profiles;
  late ProgressExportWriter writer;
  late ProgressImporter importer;

  setUp(() async {
    database = await openMemoryDatabase();
    profiles = ProfileRepository(database, clock: () => now);
    writer = ProgressExportWriter(database, clock: () => now);
    importer = ProgressImporter(database, clock: () => now);
    await insertProfileRow(
      database,
      id: 'profile-regular',
      gameMode: 'regular',
      now: now,
      playerLevel: 20,
    );
    await profiles.activate('profile-regular');
  });

  tearDown(() => database.close());

  Future<void> insertIgnored(String questId, {String? state}) async {
    await database
        .into(database.questProgress)
        .insert(
          QuestProgressCompanion.insert(
            profileId: 'profile-regular',
            questId: questId,
            state: state ?? 'not-started',
            ignored: const Value(true),
            updatedAt: now,
          ),
        );
  }

  Future<bool> isIgnored(String profileId, String questId) async {
    final row =
        await (database.select(database.questProgress)..where(
              (entry) =>
                  entry.profileId.equals(profileId) &
                  entry.questId.equals(questId),
            ))
            .getSingleOrNull();
    return row?.ignored ?? false;
  }

  test(
    'an ignored quest round-trips through format v2 with its state',
    () async {
      await insertIgnored('quest-debut', state: 'completed');

      final export = await writer.build(appVersion: '0.1.0');
      expect(export.document.formatVersion, 2);
      expect(export.document.profiles.single.ignoredQuests, ['quest-debut']);
      expect(
        export.document.profiles.single.quests.single.state,
        QuestProgressState.completed,
      );

      final parsed = ProgressExportDocument.parse(export.json);
      final target = await openMemoryDatabase();
      addTearDown(target.close);
      await ProgressImporter(target, clock: () => now).apply(parsed);
      final targetProfile = await ProfileRepository(target).active();
      final row =
          await (target.select(target.questProgress)..where(
                (entry) =>
                    entry.profileId.equals(targetProfile!.id) &
                    entry.questId.equals('quest-debut'),
              ))
              .getSingle();
      expect(row.ignored, isTrue);
      expect(row.state, 'completed');
    },
  );

  test('an ignore-only quest exports from its not-started row', () async {
    await insertIgnored('quest-checking');

    final export = await writer.build(appVersion: '0.1.0');
    expect(export.document.profiles.single.quests, isEmpty);
    expect(export.document.profiles.single.ignoredQuests, ['quest-checking']);

    final parsed = ProgressExportDocument.parse(export.json);
    await (database.delete(database.questProgress)).go();
    await importer.apply(parsed);
    expect(await isIgnored('profile-regular', 'quest-checking'), isTrue);
  });

  test(
    'a v1 file without ignoredQuests still imports as not ignored',
    () async {
      final document = ProgressExportDocument.parse(
        await (await dataTestFile('fixtures/profiles/hand-edited-valid.json'))
            .readAsString(),
      );
      expect(document.formatVersion, 1);
      expect(document.profiles.single.ignoredQuests, isEmpty);

      await importer.apply(document);

      final pve = (await profiles.list())
          .where((profile) => profile.gameMode == GameMode.pve.wireValue)
          .single;
      final rows = await (database.select(
        database.questProgress,
      )..where((entry) => entry.profileId.equals(pve.id))).get();
      expect(rows, hasLength(2));
      expect(rows.every((row) => !row.ignored), isTrue);
    },
  );

  test('merge keeps an existing ignore when the file has no list, replace '
      'clears it', () async {
    await insertIgnored('quest-debut', state: 'completed');
    final file = await writer.build(appVersion: '0.1.0');
    final withoutIgnored = ProgressProfileRecord(
      gameMode: GameMode.regular,
      playerLevel: 20,
      quests: file.document.profiles.single.quests,
      objectives: file.document.profiles.single.objectives,
    );
    final document = ProgressExportDocument(
      appVersion: '0.1.0',
      exportedAt: now,
      profiles: [withoutIgnored],
    );

    await importer.apply(document);
    expect(await isIgnored('profile-regular', 'quest-debut'), isTrue);

    await importer.apply(document, strategy: ProgressImportStrategy.replace);
    expect(await isIgnored('profile-regular', 'quest-debut'), isFalse);
    expect(
      await (database.select(database.questProgress)
            ..where((entry) => entry.questId.equals('quest-debut')))
          .getSingle()
          .then((row) => row.state),
      'completed',
    );
  });
}
