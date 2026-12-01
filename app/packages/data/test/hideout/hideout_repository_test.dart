import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import 'support/hideout_fixtures.dart';

void main() {
  late AppDatabase db;
  late HideoutRepository repository;

  setUp(() async {
    db = await openHideoutDatabase();
    repository = HideoutRepository(db);
  });

  tearDown(() => db.close());

  test('decodes all 26 applied stations and 68 levels', () async {
    final stations = await repository.stations();

    expect(stations, hasLength(26));
    expect(
      stations.fold<int>(0, (total, station) => total + station.levels.length),
      68,
    );
    expect(stations.map((station) => station.id).toSet(), hasLength(26));
    expect(
      stations.map((station) => station.name),
      containsAll(<String>[
        'Heating',
        'Generator',
        'Vents',
        'Workbench',
        'Bitcoin Farm',
        'Defective Wall',
      ]),
    );
    final names = <String>[for (final station in stations) station.name];
    names.sort(
      (String left, String right) =>
          left.toLowerCase().compareTo(right.toLowerCase()),
    );
    expect(
      stations.map((station) => station.name).toList(),
      orderedEquals(names),
    );
  });

  test(
    'decodes item, trader, skill and station requirements with names',
    () async {
      final stations = await repository.stations();
      final heating = stations.singleWhere(
        (station) => station.name == 'Heating',
      );

      final level1 = heating.level(1)!;
      expect(level1.itemRequirements, isNotEmpty);
      expect(level1.itemRequirements.first.displayName, isNotEmpty);
      expect(
        level1.itemRequirements.first.displayName,
        isNot(level1.itemRequirements.first.itemId),
      );
      expect(level1.constructionTimeSeconds, 0);

      final level2 = heating.level(2)!;
      expect(level2.constructionTimeSeconds, 3600);
      expect(level2.description, isNotEmpty);
      expect(level2.skillRequirements.single.skill, 'Endurance');
      expect(level2.skillRequirements.single.level, 1);
      expect(
        level2.stationLevelRequirements.map((entry) => entry.stationId),
        contains('5d473c1e081959000e530190'),
      );
      expect(
        level2.stationLevelRequirements
            .singleWhere(
              (entry) => entry.stationId == '5d473c1e081959000e530190',
            )
            .displayName,
        'Vents',
      );
      expect(level2.bonuses, isNotEmpty);

      final level3 = heating.level(3)!;
      final trader = level3.traderRequirements.single;
      expect(trader.requirementType, 'level');
      expect(trader.compareMethod, '>=');
      expect(trader.value, 2);
      expect(trader.displayName, 'Ragman');
      expect(
        level3.itemRequirements.where((entry) => entry.foundInRaid),
        isNotEmpty,
      );
    },
  );

  test('missing and malformed fields decode to safe empty values', () async {
    expect(HideoutStationDefinition.tryParse(null), isNull);
    expect(HideoutStationDefinition.tryParse('not a map'), isNull);
    expect(HideoutStationDefinition.tryParse(const {}), isNull);

    final station = HideoutStationDefinition.tryParse({
      'id': 'station-a',
      'levels': [
        {
          'id': 'station-a-1',
          'level': 1,
          'itemRequirements': [
            {'count': 2},
            {'itemId': 'item-a'},
            {'itemId': 'item-b', 'count': -4, 'foundInRaid': true},
          ],
          'traderRequirements': [
            {'value': 2},
            {'traderId': 'trader-a'},
          ],
          'skillRequirements': [
            {'level': 3},
            {'skill': 'Endurance', 'level': -1},
          ],
          'stationLevelRequirements': [
            {'level': 2},
            {'stationId': 'station-b'},
          ],
        },
        {'level': 2},
        {'id': 'station-a-0', 'level': 0},
      ],
    })!;

    expect(station.name, 'station-a');
    expect(station.levels, hasLength(1));
    final level = station.levels.single;
    expect(level.description, '');
    expect(level.constructionTimeSeconds, 0);
    expect(level.itemRequirements, hasLength(2));
    expect(level.itemRequirements.first.itemId, 'item-a');
    expect(level.itemRequirements.first.count, 1);
    expect(level.itemRequirements.last.count, 0);
    expect(level.itemRequirements.last.foundInRaid, isTrue);
    expect(level.traderRequirements.single.traderId, 'trader-a');
    expect(level.traderRequirements.single.value, 0);
    expect(level.skillRequirements.single.skill, 'Endurance');
    expect(level.skillRequirements.single.level, 0);
    expect(level.stationLevelRequirements.single.stationId, 'station-b');
    expect(level.stationLevelRequirements.single.level, 1);
    expect(level.bonuses, isEmpty);
  });

  test(
    'a malformed stored payload is skipped without failing the read',
    () async {
      await db
          .into(db.hideoutStations)
          .insert(
            HideoutStationsCompanion.insert(
              id: 'broken',
              name: 'Broken',
              payload: '{not json',
            ),
          );

      final stations = await repository.stations();

      expect(stations, hasLength(26));
      expect(stations.map((station) => station.id), isNot(contains('broken')));
    },
  );
}
