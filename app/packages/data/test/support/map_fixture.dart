import 'dart:convert';

import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// Map ids used by the map data tests.
const fixtureMapCustoms = 'map-fixture-customs';
const fixtureMapEmpty = 'map-fixture-empty';
const fixtureMapOther = 'map-fixture-other';

const fixtureTraderPrapor = 'trader-fixture-prapor';
const fixtureTraderTherapist = 'trader-fixture-therapist';

const fixtureCrateId = 'loot-crate';
const fixtureDuffleId = 'loot-duffle';
const fixtureSafeId = 'loot-safe';
const fixtureBossId = 'mob-boss';
const fixtureBlackDivisionId = 'mob-black-division';

const fixtureTaskVisit = 'task-zone-visit';
const fixtureTaskPlant = 'task-zone-plant';
const fixtureTaskNoZones = 'task-zone-none';

/// A hand-written map with one of every entity the reader types.
///
/// Coordinates are deliberately small and positive (0..20) so the padded
/// bounds are trivial to assert: 6% of the 20 unit span is 1.2 on every edge.
Map<String, Object?> fixtureMapPayload() => <String, Object?>{
  'kind': 'map',
  'description': 'A schematic fixture map.',
  'wikiLink': 'https://example.test/wiki/fixture',
  'players': '10-12',
  'enemies': ['Scavs', 'Test Boss'],
  'raidDuration': 35,
  'minPlayerLevel': 0,
  'maxPlayerLevel': 100,
  'coordinateToCardinalRotation': 180,
  'scenePath': 'maps/fixture_preset.bundle',
  'extracts': [
    {
      'id': 'extract-gate',
      'name': 'Gate 1',
      'faction': 'pmc',
      'position': {'x': 0, 'y': 1, 'z': 0},
      'outline': [
        {'x': 0, 'y': 0, 'z': 0},
        {'x': 1, 'y': 0, 'z': 0},
        {'x': 1, 'y': 0, 'z': 1},
        {'x': 0, 'y': 0, 'z': 1},
      ],
      'top': 2,
      'bottom': -1,
      'switch': 'switch-power',
      'switches': ['switch-power'],
      'transferItem': {'itemId': 'item-docs', 'count': 1},
    },
  ],
  'locks': [
    {
      'id': 'lock-door',
      'keyId': 'key-dorm',
      'lockType': 'door',
      'needsPower': false,
      'position': {'x': 2, 'y': 0, 'z': 2},
    },
  ],
  'transits': [
    {
      'id': 'transit-woods',
      'description': 'Transit to Woods',
      'mapId': fixtureMapOther,
      'position': {'x': 4, 'y': 0, 'z': 4},
      'outline': [
        {'x': 3, 'y': 0, 'z': 3},
        {'x': 5, 'y': 0, 'z': 3},
        {'x': 5, 'y': 0, 'z': 5},
      ],
      'top': 1,
      'bottom': -1,
    },
  ],
  'spawns': [
    {
      'categories': ['player'],
      'sides': ['pmc'],
      'position': {'x': 6, 'y': 0, 'z': 6},
      'zoneName': 'Spawn Zone',
    },
  ],
  'lootContainers': [
    {
      'lootContainerId': fixtureCrateId,
      'position': {'x': 8, 'y': 0, 'z': 8},
    },
    {
      'lootContainerId': fixtureDuffleId,
      'position': {'x': 9, 'y': 0, 'z': 9},
    },
    {
      'lootContainerId': fixtureSafeId,
      'position': {'x': 10, 'y': 0, 'z': 10},
    },
  ],
  'lootLoose': [
    {
      'itemIds': ['item-a', 'item-b'],
      'position': {'x': 11, 'y': 0, 'z': 11},
    },
  ],
  'bosses': [
    {
      'mobId': fixtureBossId,
      'spawnChance': 0.4,
      'spawnLocations': [
        {
          'name': 'Fort',
          'chance': 1,
          'spawnKey': 'ZoneFort',
          'positions': [
            {'x': 12, 'y': 0, 'z': 12},
          ],
        },
      ],
    },
    {
      'mobId': fixtureBlackDivisionId,
      'spawnChance': 0.2,
      'spawnLocations': [
        {
          'name': 'Black Division Camp',
          'chance': 1,
          'positions': [
            {'x': 13, 'y': 0, 'z': 13},
          ],
        },
      ],
    },
  ],
  'hazards': [
    {
      'id': 'hazard-mines',
      'name': 'Minefield',
      'hazardType': 'minefield',
      'position': {'x': 14, 'y': 0, 'z': 14},
      'outline': [
        {'x': 13, 'y': 0, 'z': 13},
        {'x': 15, 'y': 0, 'z': 13},
        {'x': 15, 'y': 0, 'z': 15},
      ],
      'top': 2,
      'bottom': -2,
    },
  ],
  'switches': [
    {
      'id': 'switch-power',
      'name': 'Power Switch',
      'switchType': 'Open',
      'position': {'x': 16, 'y': 0, 'z': 16},
      'outline': [
        {'x': 16, 'y': 0, 'z': 16},
        {'x': 17, 'y': 0, 'z': 16},
      ],
    },
  ],
  'stationaryWeapons': [
    {
      'stationaryWeaponId': 'weapon-mg',
      'position': {'x': 18, 'y': 0, 'z': 18},
    },
  ],
};

/// Inserts the map fixture, its labels and the task zone fixture.
Future<void> seedMapFixture(AppDatabase database) async {
  await database.customStatement(
    'INSERT INTO maps (id, name, normalizedName, payload) VALUES (?, ?, ?, ?)',
    [
      fixtureMapCustoms,
      'Fixture Customs',
      'fixture-customs',
      jsonEncode(fixtureMapPayload()),
    ],
  );
  await database.customStatement(
    'INSERT INTO maps (id, name, normalizedName, payload) VALUES (?, ?, ?, ?)',
    [
      fixtureMapEmpty,
      'Empty Map',
      'empty-map',
      jsonEncode({'kind': 'map', 'coordinateToCardinalRotation': 90}),
    ],
  );

  for (final (kind, id, name) in [
    ('lootContainer', fixtureCrateId, 'Wooden crate'),
    ('lootContainer', fixtureDuffleId, 'Duffle bag'),
    ('lootContainer', fixtureSafeId, 'Safe'),
    ('mob', fixtureBossId, 'Test Boss'),
    ('mob', fixtureBlackDivisionId, 'Black Div.'),
  ]) {
    await database.customStatement(
      'INSERT INTO gameRecords (kind, id, payload) VALUES (?, ?, ?)',
      [
        kind,
        id,
        jsonEncode({'id': id, 'name': name}),
      ],
    );
  }

  for (final (id, name) in [
    (fixtureTraderPrapor, 'Prapor'),
    (fixtureTraderTherapist, 'Therapist'),
  ]) {
    await database.customStatement(
      'INSERT INTO traders (id, name, normalizedName, payload) VALUES (?, ?, ?, ?)',
      [id, name, name.toLowerCase(), '{}'],
    );
  }

  await database.customStatement(
    'INSERT INTO tasks (id, name, traderId, mapId, minPlayerLevel, payload) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    [
      fixtureTaskVisit,
      'Zone Quest Visit',
      fixtureTraderPrapor,
      fixtureMapCustoms,
      5,
      jsonEncode({'normalizedName': 'zone-quest-visit'}),
    ],
  );
  await database.customStatement(
    'INSERT INTO tasks (id, name, traderId, mapId, minPlayerLevel, payload) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    [
      fixtureTaskPlant,
      'Zone Quest Plant',
      fixtureTraderTherapist,
      fixtureMapCustoms,
      10,
      jsonEncode({'normalizedName': 'zone-quest-plant'}),
    ],
  );
  await database.customStatement(
    'INSERT INTO tasks (id, name, traderId, mapId, minPlayerLevel, payload) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    [
      fixtureTaskNoZones,
      'Zone Quest Without Objectives',
      fixtureTraderPrapor,
      fixtureMapCustoms,
      1,
      jsonEncode({'normalizedName': 'zone-quest-without-objectives'}),
    ],
  );

  Future<void> objective(
    String taskId,
    String objectiveId,
    String type,
    String description, {
    bool optional = false,
    required List<Map<String, Object?>> zones,
  }) async {
    await database.customStatement(
      'INSERT INTO taskObjectives (id, taskId, type, description, payload) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        objectiveId,
        taskId,
        type,
        description,
        jsonEncode({
          'id': objectiveId,
          'type': type,
          'description': description,
          'optional': optional,
          'zones': zones,
        }),
      ],
    );
  }

  Map<String, Object?> zone(
    String id,
    String mapId, {
    double x = 1,
    double z = 1,
    bool outline = true,
  }) => {
    'id': id,
    'mapId': mapId,
    'position': {'x': x, 'y': 1, 'z': z},
    'outline': outline
        ? [
            {'x': x, 'y': 0, 'z': z},
            {'x': x + 2, 'y': 0, 'z': z},
            {'x': x + 2, 'y': 0, 'z': z + 2},
          ]
        : <Map<String, Object?>>[],
    'top': 2,
    'bottom': -1,
  };

  await objective(
    fixtureTaskVisit,
    'obj-visit',
    'visit',
    'Visit the fixture dorms',
    zones: [
      zone('zone-visit', fixtureMapCustoms, x: 1, z: 1),
      zone('zone-other-map', fixtureMapOther, x: 3, z: 3),
      {
        'id': 'zone-no-map',
        'position': {'x': 5, 'y': 0, 'z': 5},
      },
    ],
  );
  await objective(
    fixtureTaskVisit,
    'obj-mark',
    'mark',
    'Mark the fixture cache',
    zones: [zone('zone-mark', fixtureMapCustoms, x: 3, z: 3)],
  );
  await objective(
    fixtureTaskVisit,
    'obj-shoot',
    'shoot',
    'Eliminate the fixture guards',
    zones: [zone('zone-shoot', fixtureMapCustoms, x: 5, z: 5, outline: false)],
  );
  await objective(
    fixtureTaskVisit,
    'obj-use',
    'useItem',
    'Use the fixture key',
    zones: [zone('zone-use', fixtureMapCustoms, x: 7, z: 7)],
  );
  await objective(
    fixtureTaskPlant,
    'obj-plant-item',
    'plantItem',
    'Plant the fixture analyzer',
    zones: [zone('zone-plant-item', fixtureMapCustoms, x: 9, z: 9)],
  );
  await objective(
    fixtureTaskPlant,
    'obj-plant-quest',
    'plantQuestItem',
    'Stash the fixture package',
    optional: true,
    zones: [zone('zone-plant-quest', fixtureMapCustoms, x: 11, z: 11)],
  );
}
