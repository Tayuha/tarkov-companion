import 'dart:convert';

import 'package:tarkov_companion_data/tarkov_companion_data.dart';

const mapFixtureCustoms = 'map-screen-customs';
const mapFixtureEmpty = 'map-screen-empty';
const mapFixtureOther = 'map-screen-other';

const mapFixturePrapor = 'trader-screen-prapor';
const mapFixtureTherapist = 'trader-screen-therapist';

const mapQuestActive = 'quest-map-active';
const mapQuestAvailable = 'quest-map-available';
const mapQuestCompleted = 'quest-map-completed';
const mapQuestFailed = 'quest-map-failed';

/// Task states used by the map screen tests.
const mapFixtureStates = <String, MapTaskQuestState>{
  mapQuestActive: MapTaskQuestState.inProgress,
  mapQuestAvailable: MapTaskQuestState.available,
  mapQuestCompleted: MapTaskQuestState.completed,
  mapQuestFailed: MapTaskQuestState.failed,
};

Map<String, Object?> _mapPayload() => {
  'kind': 'map',
  'description': 'A schematic map fixture for the feature tests.',
  'players': '10-12',
  'raidDuration': 40,
  'minPlayerLevel': 0,
  'maxPlayerLevel': 100,
  'coordinateToCardinalRotation': 90,
  'extracts': [
    {
      'id': 'extract-main',
      'name': 'Main Gate',
      'faction': 'pmc',
      'position': {'x': 4, 'y': 1, 'z': 4},
      'outline': [
        {'x': 2, 'y': 0, 'z': 2},
        {'x': 6, 'y': 0, 'z': 2},
        {'x': 6, 'y': 0, 'z': 6},
        {'x': 2, 'y': 0, 'z': 6},
      ],
    },
  ],
  'locks': [
    {
      'id': 'lock-main',
      'keyId': 'key-dorm',
      'lockType': 'door',
      'position': {'x': 12, 'y': 0, 'z': 12},
    },
  ],
  'transits': [
    {
      'id': 'transit-woods',
      'description': 'Transit to Woods',
      'mapId': mapFixtureOther,
      'position': {'x': 20, 'y': 0, 'z': 20},
    },
  ],
  'spawns': [
    {
      'sides': ['pmc'],
      'position': {'x': 24, 'y': 0, 'z': 24},
      'zoneName': 'Spawn A',
    },
  ],
  'lootContainers': [
    {
      'lootContainerId': 'container-crate',
      'position': {'x': 30, 'y': 0, 'z': 30},
    },
    {
      'lootContainerId': 'container-crate',
      'position': {'x': 31, 'y': 0, 'z': 30},
    },
    {
      'lootContainerId': 'container-duffle',
      'position': {'x': 32, 'y': 0, 'z': 32},
    },
    {
      'lootContainerId': 'container-safe',
      'position': {'x': 33, 'y': 0, 'z': 33},
    },
    {
      'lootContainerId': 'container-jacket',
      'position': {'x': 34, 'y': 0, 'z': 34},
    },
    {
      'lootContainerId': 'container-body',
      'position': {'x': 35, 'y': 0, 'z': 35},
    },
    {
      'lootContainerId': 'container-toolbox',
      'position': {'x': 36, 'y': 0, 'z': 36},
    },
    {
      'lootContainerId': 'container-weapon',
      'position': {'x': 37, 'y': 0, 'z': 37},
    },
    {
      'lootContainerId': 'container-medbag',
      'position': {'x': 38, 'y': 0, 'z': 38},
    },
    {
      'lootContainerId': 'container-register',
      'position': {'x': 39, 'y': 0, 'z': 39},
    },
    {
      'lootContainerId': 'container-drawer',
      'position': {'x': 40, 'y': 0, 'z': 40},
    },
    {
      'lootContainerId': 'container-armor',
      'position': {'x': 41, 'y': 0, 'z': 41},
    },
    {
      'lootContainerId': 'container-unknown',
      'position': {'x': 42, 'y': 0, 'z': 42},
    },
  ],
  'lootLoose': [
    {
      'itemIds': ['item-a', 'item-b'],
      'position': {'x': 43, 'y': 0, 'z': 43},
    },
    {
      'itemIds': ['item-c'],
      'position': {'x': 44, 'y': 0, 'z': 44},
    },
  ],
  'bosses': [
    {
      'mobId': 'boss-reshala',
      'spawnChance': 0.5,
      'spawnLocations': [
        {
          'name': 'Dorms',
          'positions': [
            {'x': 50, 'y': 0, 'z': 50},
            {'x': 51, 'y': 0, 'z': 51},
          ],
        },
      ],
    },
    {
      'mobId': 'mob-black-division',
      'spawnChance': 0.3,
      'spawnLocations': [
        {
          'name': 'Black Division Camp',
          'positions': [
            {'x': 55, 'y': 0, 'z': 55},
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
      'position': {'x': 60, 'y': 0, 'z': 60},
    },
  ],
  'switches': [
    {
      'id': 'switch-power',
      'name': 'Power',
      'position': {'x': 62, 'y': 0, 'z': 62},
    },
  ],
  'stationaryWeapons': [
    {
      'stationaryWeaponId': 'weapon-mg',
      'position': {'x': 64, 'y': 0, 'z': 64},
    },
  ],
};

Future<AppDatabase> openMapFixtureDatabase() async {
  final database = AppDatabase.memory();
  await database.customSelect('SELECT 1').get();
  await seedMapScreenFixture(database);
  return database;
}

Future<void> seedMapScreenFixture(AppDatabase database) async {
  for (final (id, name, normalizedName, payload) in [
    (
      mapFixtureCustoms,
      'Fixture Customs',
      'fixture-customs',
      jsonEncode(_mapPayload()),
    ),
    (
      mapFixtureEmpty,
      'Empty Map',
      'empty-map',
      jsonEncode({'kind': 'map', 'coordinateToCardinalRotation': 0}),
    ),
  ]) {
    await database.customStatement(
      'INSERT INTO maps (id, name, normalizedName, payload) VALUES (?, ?, ?, ?)',
      [id, name, normalizedName, payload],
    );
  }

  for (final (kind, id, name) in [
    ('lootContainer', 'container-crate', 'Wooden crate'),
    ('lootContainer', 'container-duffle', 'Duffle bag'),
    ('lootContainer', 'container-safe', 'Safe'),
    ('lootContainer', 'container-jacket', 'Jacket'),
    ('lootContainer', 'container-body', 'Dead Scav'),
    ('lootContainer', 'container-toolbox', 'Toolbox'),
    ('lootContainer', 'container-weapon', 'Weapon box'),
    ('lootContainer', 'container-medbag', 'Medbag'),
    ('lootContainer', 'container-register', 'Cash register'),
    ('lootContainer', 'container-drawer', 'Drawer'),
    ('lootContainer', 'container-armor', 'Armor plate box'),
    ('lootContainer', 'container-unknown', 'Mystery stash'),
    ('mob', 'boss-reshala', 'Reshala'),
    ('mob', 'mob-black-division', 'Black Div.'),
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
    (mapFixturePrapor, 'Prapor'),
    (mapFixtureTherapist, 'Therapist'),
  ]) {
    await database.customStatement(
      'INSERT INTO traders (id, name, normalizedName, payload) VALUES (?, ?, ?, ?)',
      [id, name, name.toLowerCase(), '{}'],
    );
  }

  for (final (id, name, trader) in [
    (mapQuestActive, 'Active Quest', mapFixturePrapor),
    (mapQuestAvailable, 'Available Quest', mapFixtureTherapist),
    (mapQuestCompleted, 'Done Quest', mapFixturePrapor),
    (mapQuestFailed, 'Failed Quest', mapFixtureTherapist),
  ]) {
    await database.customStatement(
      'INSERT INTO tasks (id, name, traderId, mapId, minPlayerLevel, payload) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        id,
        name,
        trader,
        mapFixtureCustoms,
        10,
        jsonEncode({'normalizedName': name.toLowerCase()}),
      ],
    );
  }

  await _objective(
    database,
    taskId: mapQuestActive,
    objectiveId: 'active-visit',
    type: 'visit',
    description: 'Visit the dorms',
    zones: [
      _zone('active-visit-zone', x: 8, z: 8, outline: false),
      _zone('active-plant-zone', x: 10, z: 10),
    ],
  );
  await _objective(
    database,
    taskId: mapQuestAvailable,
    objectiveId: 'available-visit',
    type: 'visit',
    description: 'Check the main gate',
    zones: [_zone('available-zone', x: 16, z: 16, outline: false)],
  );
  await _objective(
    database,
    taskId: mapQuestCompleted,
    objectiveId: 'completed-shoot',
    type: 'shoot',
    description: 'Eliminate the guards',
    zones: [_zone('completed-zone', x: 22, z: 22, outline: false)],
  );
  await _objective(
    database,
    taskId: mapQuestFailed,
    objectiveId: 'failed-mark',
    type: 'mark',
    description: 'Mark the stash',
    zones: [_zone('failed-zone', x: 26, z: 26)],
  );
}

Future<void> _objective(
  AppDatabase database, {
  required String taskId,
  required String objectiveId,
  required String type,
  required String description,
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
        'zones': zones,
      }),
    ],
  );
}

Map<String, Object?> _zone(
  String id, {
  required double x,
  required double z,
  bool outline = true,
}) => {
  'id': id,
  'mapId': mapFixtureCustoms,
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
