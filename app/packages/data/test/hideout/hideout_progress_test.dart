import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import 'support/hideout_fixtures.dart';

const _roubles = '5449016a4bdc2d6f028b456f';

List<Map<String, Object?>> _stations() => [
  {
    'id': 'station-a',
    'name': 'Alpha',
    'normalizedName': 'alpha',
    'areaType': 1,
    'levels': [
      {
        'id': 'station-a-1',
        'level': 1,
        'itemRequirements': [
          {'itemId': _roubles, 'count': 2},
        ],
      },
      {
        'id': 'station-a-2',
        'level': 2,
        'stationLevelRequirements': [
          {'stationId': 'station-a', 'level': 1},
          {'stationId': 'station-b', 'level': 1},
        ],
      },
      {'id': 'station-a-3', 'level': 3},
    ],
  },
  {
    'id': 'station-b',
    'name': 'Bravo',
    'levels': [
      {'id': 'station-b-1', 'level': 1},
    ],
  },
];

void main() {
  late AppDatabase db;
  late HideoutRepository repository;

  setUp(() async {
    db = await openHideoutDatabase(seedStations: false);
    await seedHideoutData(db, stations: _stations());
    repository = HideoutRepository(db);
  });

  tearDown(() => db.close());

  test('level 1 is available, later levels are locked by structure', () async {
    final snapshot = await repository.snapshot('profile-regular');
    final alpha = snapshot.station('station-a')!;

    expect(alpha.level(1)!.state, HideoutLevelState.available);
    expect(alpha.level(2)!.state, HideoutLevelState.locked);
    expect(alpha.level(2)!.blockingReasons, hasLength(2));
    expect(
      alpha.level(2)!.blockingReasons.whereType<HideoutPreviousLevelMissing>(),
      hasLength(1),
    );
    final missing = alpha
        .level(2)!
        .blockingReasons
        .whereType<HideoutStationLevelMissing>()
        .single;
    expect(missing.requiredLevel, 1);
    expect(missing.displayName, 'Bravo');
    expect(missing.builtLevel, 0);
    expect(alpha.level(3)!.state, HideoutLevelState.locked);
  });

  test('previous level and station requirement gate a level', () async {
    await repository.buildLevel('profile-regular', 'station-a', 1);
    var alpha = (await repository.snapshot('profile-regular'))
        .station('station-a')!;

    expect(alpha.level(1)!.state, HideoutLevelState.built);
    expect(alpha.level(2)!.state, HideoutLevelState.locked);
    expect(alpha.level(2)!.blockingReasons, hasLength(1));
    expect(
      alpha
          .level(2)!
          .blockingReasons
          .whereType<HideoutStationLevelMissing>()
          .single
          .displayName,
      'Bravo',
    );

    await repository.buildLevel('profile-regular', 'station-b', 1);
    alpha = (await repository.snapshot('profile-regular'))
        .station('station-a')!;
    expect(alpha.level(2)!.state, HideoutLevelState.available);

    await repository.buildLevel('profile-regular', 'station-a', 2);
    alpha = (await repository.snapshot('profile-regular'))
        .station('station-a')!;
    expect(alpha.level(2)!.state, HideoutLevelState.built);
    expect(alpha.level(3)!.state, HideoutLevelState.available);
  });

  test('building a locked level throws before writing', () async {
    await expectLater(
      repository.buildLevel('profile-regular', 'station-a', 2),
      throwsA(
        isA<HideoutLevelLockedError>()
            .having((error) => error.stationId, 'stationId', 'station-a')
            .having((error) => error.level, 'level', 2)
            .having((error) => error.reasons, 'reasons', isNotEmpty),
      ),
    );

    final rows = await db.select(db.hideoutLevels).get();
    expect(rows, isEmpty);
  });

  test('building is idempotent', () async {
    await repository.buildLevel('profile-regular', 'station-a', 1);
    await repository.buildLevel('profile-regular', 'station-a', 1);

    expect(await db.select(db.hideoutLevels).get(), hasLength(1));
  });

  test('unbuilding deletes only the selected level', () async {
    await repository.buildLevel('profile-regular', 'station-a', 1);
    await repository.buildLevel('profile-regular', 'station-b', 1);
    await repository.buildLevel('profile-regular', 'station-a', 2);

    expect(
      await repository.unbuildLevel('profile-regular', 'station-a', 2),
      isTrue,
    );
    expect(
      await repository.unbuildLevel('profile-regular', 'station-a', 2),
      isFalse,
    );

    final alpha = (await repository.snapshot('profile-regular'))
        .station('station-a')!;
    expect(alpha.level(1)!.state, HideoutLevelState.built);
    expect(alpha.level(2)!.state, HideoutLevelState.available);
    expect(alpha.level(3)!.state, HideoutLevelState.locked);
  });

  test(
    'progress is isolated by profile and cascades on profile deletion',
    () async {
      await repository.buildLevel('profile-regular', 'station-a', 1);

      final regular = await repository.snapshot('profile-regular');
      final pve = await repository.snapshot('profile-pve');
      expect(regular.builtLevels, 1);
      expect(pve.builtLevels, 0);
      expect(
        pve.station('station-a')!.level(1)!.state,
        HideoutLevelState.available,
      );

      await (db.delete(
        db.profiles,
      )..where((row) => row.id.equals('profile-regular'))).go();
      expect(await db.select(db.hideoutLevels).get(), isEmpty);
    },
  );

  test(
    'resetStation clears one station and resetProfile clears every station',
    () async {
      await repository.buildLevel('profile-regular', 'station-a', 1);
      await repository.buildLevel('profile-regular', 'station-b', 1);

      expect(await repository.resetStation('profile-regular', 'station-a'), 1);
      var snapshot = await repository.snapshot('profile-regular');
      expect(snapshot.station('station-a')!.builtCount, 0);
      expect(snapshot.station('station-b')!.builtCount, 1);

      await repository.buildLevel('profile-regular', 'station-a', 1);
      expect(await repository.resetProfile('profile-regular'), 2);
      snapshot = await repository.snapshot('profile-regular');
      expect(snapshot.builtLevels, 0);
    },
  );

  test('unknown profile, station and level are typed errors', () async {
    await expectLater(
      repository.snapshot('missing-profile'),
      throwsA(isA<HideoutProfileNotFoundError>()),
    );
    await expectLater(
      repository.buildLevel('profile-regular', 'missing-station', 1),
      throwsA(isA<HideoutStationNotFoundError>()),
    );
    await expectLater(
      repository.buildLevel('profile-regular', 'station-a', 9),
      throwsA(isA<HideoutLevelNotFoundError>()),
    );
    await expectLater(
      repository.resetStation('profile-regular', 'missing-station'),
      throwsA(isA<HideoutStationNotFoundError>()),
    );
  });

  test('trader and skill requirements are advisories, not gates', () async {
    await seedHideoutData(
      db,
      stations: [
        {
          'id': 'station-c',
          'name': 'Charlie',
          'levels': [
            {
              'id': 'station-c-1',
              'level': 1,
              'traderRequirements': [
                {
                  'traderId': '5ac3b934156ae10c4430e83c',
                  'requirementType': 'level',
                  'compareMethod': '>=',
                  'value': 4,
                },
              ],
              'skillRequirements': [
                {'skill': 'Endurance', 'level': 3},
              ],
            },
          ],
        },
      ],
    );

    final charlie = (await repository.snapshot('profile-regular'))
        .station('station-c')!;
    expect(charlie.level(1)!.state, HideoutLevelState.available);
    expect(charlie.level(1)!.advisories, contains('Ragman LL 4'));
    expect(charlie.level(1)!.advisories, contains('Endurance level 3'));

    await repository.buildLevel('profile-regular', 'station-c', 1);
    expect(
      (await repository.snapshot('profile-regular'))
          .station('station-c')!
          .level(1)!
          .state,
      HideoutLevelState.built,
    );
  });
}
