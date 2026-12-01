import 'package:test/test.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../support/database_helpers.dart';
import '../support/map_fixture.dart';

void main() {
  late AppDatabase database;
  late MapTaskZoneRepository repository;

  setUp(() async {
    database = await openMemoryDatabase();
    await seedMapFixture(database);
    repository = MapTaskZoneRepository(database);
  });

  tearDown(() => database.close());

  test('returns every zone type on the map with joined task fields', () async {
    final result = await repository.forMap(
      fixtureMapCustoms,
      states: {
        fixtureTaskVisit: MapTaskQuestState.inProgress,
        fixtureTaskPlant: MapTaskQuestState.completed,
      },
    );

    expect(result.length, 6);
    expect(result.skippedWithoutMapId, 1);
    expect(result.skippedOtherMap, 1);

    final visit = result.zones.singleWhere(
      (zone) => zone.objectiveId == 'obj-visit',
    );
    expect(visit.taskName, 'Zone Quest Visit');
    expect(visit.traderId, fixtureTraderPrapor);
    expect(visit.traderName, 'Prapor');
    expect(visit.minPlayerLevel, 5);
    expect(visit.objectiveType, 'visit');
    expect(visit.objectiveDescription, 'Visit the fixture dorms');
    expect(visit.optional, isFalse);
    expect(visit.zoneId, 'zone-visit');
    expect(visit.mapId, fixtureMapCustoms);
    expect(visit.position.plotX, 1);
    expect(visit.outline, hasLength(3));
    expect(visit.top, 2);
    expect(visit.bottom, -1);
    expect(visit.state, MapTaskQuestState.inProgress);
    expect(visit.isPoint, isFalse);
    expect(visit.isQuestItemZone, isFalse);
    expect(visit.objectiveTypeLabel, 'Visit');
  });

  test('covers plant, mark, shoot and use objectives', () async {
    final result = await repository.forMap(fixtureMapCustoms);
    final byObjective = {
      for (final zone in result.zones) zone.objectiveId: zone,
    };

    expect(
      byObjective.keys,
      containsAll(<String>[
        'obj-visit',
        'obj-mark',
        'obj-shoot',
        'obj-use',
        'obj-plant-item',
        'obj-plant-quest',
      ]),
    );

    expect(byObjective['obj-mark']!.isQuestItemZone, isTrue);
    expect(byObjective['obj-use']!.isQuestItemZone, isTrue);
    expect(byObjective['obj-plant-item']!.isQuestItemZone, isTrue);
    expect(byObjective['obj-plant-quest']!.isQuestItemZone, isTrue);
    expect(byObjective['obj-plant-quest']!.optional, isTrue);
    expect(
      byObjective['obj-plant-quest']!.objectiveTypeLabel,
      'Plant quest item',
    );

    final shoot = byObjective['obj-shoot']!;
    expect(shoot.isPoint, isTrue);
    expect(shoot.objectiveTypeLabel, 'Shoot');

    // Tasks missing from the caller's state map default to available.
    expect(byObjective['obj-shoot']!.state, MapTaskQuestState.available);
  });

  test('joins trader names and leaves unknown traders without one', () async {
    await database.customStatement(
      "UPDATE tasks SET traderId = 'trader-missing' WHERE id = ?",
      [fixtureTaskPlant],
    );

    final result = await repository.forMap(fixtureMapCustoms);
    final plant = result.zones.firstWhere(
      (zone) => zone.taskId == fixtureTaskPlant,
    );

    expect(plant.traderId, 'trader-missing');
    expect(plant.traderName, isNull);
  });

  group('forTask', () {
    test('returns the task zones on every map with the same joins', () async {
      final result = await repository.forTask(
        fixtureTaskVisit,
        states: {fixtureTaskVisit: MapTaskQuestState.inProgress},
      );

      expect(result.length, 5);
      expect(result.skippedWithoutMapId, 1);
      expect(result.skippedOtherMap, 0);
      expect(result.zones.map((zone) => zone.mapId).toSet(), {
        fixtureMapCustoms,
        fixtureMapOther,
      });
      expect(result.zones.map((zone) => zone.objectiveId).toSet(), {
        'obj-visit',
        'obj-mark',
        'obj-shoot',
        'obj-use',
      });
      final visit = result.zones.firstWhere(
        (zone) =>
            zone.objectiveId == 'obj-visit' && zone.zoneId == 'zone-visit',
      );
      expect(visit.taskName, 'Zone Quest Visit');
      expect(visit.traderName, 'Prapor');
      expect(visit.minPlayerLevel, 5);
      expect(visit.state, MapTaskQuestState.inProgress);
      // The other-map zone is returned too, not counted as skipped.
      expect(
        result.zones.any((zone) => zone.zoneId == 'zone-other-map'),
        isTrue,
      );
    });

    test('a task without zones returns an empty result', () async {
      final result = await repository.forTask(fixtureTaskNoZones);

      expect(result.isEmpty, isTrue);
      expect(result.skippedWithoutMapId, 0);
      expect(result.skippedOtherMap, 0);
    });

    test('an unknown task id returns an empty result', () async {
      final result = await repository.forTask('missing-task');

      expect(result.isEmpty, isTrue);
      expect(result.skippedWithoutMapId, 0);
      expect(result.skippedOtherMap, 0);
    });
  });

  test('unknown map id returns an empty result', () async {
    final result = await repository.forMap('missing-map');

    expect(result.isEmpty, isTrue);
    expect(result.skippedWithoutMapId, 0);
    expect(result.skippedOtherMap, 0);
  });

  test('blank map id returns an empty result', () async {
    expect((await repository.forMap('')).isEmpty, isTrue);
  });

  test('a map with no task zones returns no pins', () async {
    final result = await repository.forMap(fixtureMapEmpty);

    expect(result.length, 0);
    expect(result.skippedOtherMap, 7);
  });

  test('zones without a position fall back to the outline centroid', () async {
    await database.customStatement(
      'INSERT INTO taskObjectives (id, taskId, type, description, payload) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        'obj-centroid',
        fixtureTaskVisit,
        'visit',
        'Centroid only',
        '{"id":"obj-centroid","zones":[{"id":"zone-centroid",'
            '"mapId":"$fixtureMapCustoms","outline":['
            '{"x":0,"z":0},{"x":4,"z":0},{"x":4,"z":4}]}]}',
      ],
    );

    final result = await repository.forMap(fixtureMapCustoms);
    final zone = result.zones.singleWhere(
      (entry) => entry.objectiveId == 'obj-centroid',
    );

    expect(zone.position.x, closeTo(8 / 3, 1e-9));
    expect(zone.position.z, closeTo(4 / 3, 1e-9));
  });
}
