import 'package:test/test.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../support/database_helpers.dart';
import '../support/map_fixture.dart';

void main() {
  late AppDatabase database;
  late MapRepository repository;

  setUp(() async {
    database = await openMemoryDatabase();
    await seedMapFixture(database);
    repository = MapRepository(database);
  });

  tearDown(() => database.close());

  group('listMaps', () {
    test('returns every applied map ordered by normalized name', () async {
      final maps = await repository.listMaps();

      expect(maps.map((map) => map.name), ['Empty Map', 'Fixture Customs']);
      expect(maps.map((map) => map.id), [fixtureMapEmpty, fixtureMapCustoms]);
    });
  });

  group('findById', () {
    test('decodes every typed entity and the display labels', () async {
      final map = await repository.findById(fixtureMapCustoms);

      expect(map, isNotNull);
      expect(map!.name, 'Fixture Customs');
      expect(map.kind, 'map');
      expect(map.description, 'A schematic fixture map.');
      expect(map.wikiLink, 'https://example.test/wiki/fixture');
      expect(map.players, '10-12');
      expect(map.enemies, ['Scavs', 'Test Boss']);
      expect(map.raidDuration, 35);
      expect(map.minPlayerLevel, 0);
      expect(map.maxPlayerLevel, 100);
      expect(map.coordinateToCardinalRotation, 180);
      expect(map.scenePath, 'maps/fixture_preset.bundle');
      expect(map.isEmpty, isFalse);

      expect(map.extracts, hasLength(1));
      final extract = map.extracts.single;
      expect(extract.name, 'Gate 1');
      expect(extract.faction, 'pmc');
      expect(extract.outline, hasLength(4));
      expect(extract.switchId, 'switch-power');
      expect(extract.switchIds, ['switch-power']);
      expect(extract.transferItemId, 'item-docs');
      expect(extract.transferItemCount, 1);

      expect(map.locks.single.keyId, 'key-dorm');
      expect(map.locks.single.position.plotX, 2);

      final transit = map.transits.single;
      expect(transit.description, 'Transit to Woods');
      expect(transit.targetMapId, fixtureMapOther);
      expect(transit.outline, hasLength(3));

      expect(map.spawns.single.sides, ['pmc']);
      expect(map.spawns.single.zoneName, 'Spawn Zone');

      expect(map.lootContainers.map((point) => point.label), [
        'Wooden crate',
        'Duffle bag',
        'Safe',
      ]);
      expect(map.lootContainerIds, [
        fixtureCrateId,
        fixtureDuffleId,
        fixtureSafeId,
      ]);
      expect(map.lootLoose.single.itemIds, ['item-a', 'item-b']);

      expect(map.bosses.map((boss) => boss.label), ['Test Boss', 'Black Div.']);
      expect(map.bosses.first.spawnChance, 0.4);
      expect(map.bosses.first.spawnPositions.single.plotX, 12);

      expect(map.hazards.single.hazardType, 'minefield');
      expect(map.switches.single.name, 'Power Switch');
      expect(map.stationaryWeapons.single.id, 'weapon-mg');
    });

    test('computes tight and padded bounds from all geometry', () async {
      final map = await repository.findById(fixtureMapCustoms);

      expect(map!.geometryBounds.minX, 0);
      expect(map.geometryBounds.minZ, 0);
      expect(map.geometryBounds.maxX, 18);
      expect(map.geometryBounds.maxZ, 18);

      // 6% of the 18 unit span is 1.08 on each edge.
      expect(map.bounds.minX, closeTo(-1.08, 1e-9));
      expect(map.bounds.minZ, closeTo(-1.08, 1e-9));
      expect(map.bounds.maxX, closeTo(19.08, 1e-9));
      expect(map.bounds.maxZ, closeTo(19.08, 1e-9));
      expect(map.bounds.width, closeTo(20.16, 1e-9));
    });

    test('returns an empty geometry for a map without coordinates', () async {
      final map = await repository.findById(fixtureMapEmpty);

      expect(map, isNotNull);
      expect(map!.isEmpty, isTrue);
      expect(map.bounds.isEmpty, isTrue);
      expect(map.extracts, isEmpty);
      expect(map.coordinateToCardinalRotation, 90);
    });

    test('caches a decoded map for the session', () async {
      final first = await repository.findById(fixtureMapCustoms);
      final second = await repository.findById(fixtureMapCustoms);

      expect(identical(first, second), isTrue);
    });

    test('unknown id returns null', () async {
      expect(await repository.findById('missing-map'), isNull);
    });
  });

  group('findByName', () {
    test(
      'matches display name and normalized key case-insensitively',
      () async {
        expect(
          (await repository.findByName('Fixture Customs'))?.id,
          fixtureMapCustoms,
        );
        expect(
          (await repository.findByName('fixture customs'))?.id,
          fixtureMapCustoms,
        );
        expect(
          (await repository.findByName('FIXTURE-CUSTOMS'))?.id,
          fixtureMapCustoms,
        );
        expect(
          (await repository.findByName(fixtureMapEmpty))?.id,
          fixtureMapEmpty,
        );
      },
    );

    test('unknown or blank name returns null', () async {
      expect(await repository.findByName('No Such Map'), isNull);
      expect(await repository.findByName('   '), isNull);
    });
  });

  test('find picks the id first and falls back to the name', () async {
    expect(
      (await repository.find(id: fixtureMapCustoms, name: 'Empty Map'))?.id,
      fixtureMapCustoms,
    );
    expect((await repository.find(name: 'Empty Map'))?.id, fixtureMapEmpty);
    expect(await repository.find(), isNull);
  });

  test(
    'a malformed payload decodes as an empty map instead of throwing',
    () async {
      await database.customStatement(
        'INSERT INTO maps (id, name, normalizedName, payload) VALUES (?, ?, ?, ?)',
        ['map-malformed', 'Malformed', 'malformed', '{not json'],
      );

      final map = await repository.findById('map-malformed');

      expect(map, isNotNull);
      expect(map!.isEmpty, isTrue);
      expect(map.name, 'Malformed');
    },
  );
}
