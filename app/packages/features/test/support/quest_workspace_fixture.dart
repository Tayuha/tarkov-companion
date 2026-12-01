import 'dart:convert';

import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// Stable ids used by the quest workspace tests and its 1920 golden.
const wsProfileRegular = 'ws-profile-regular';
const wsProfilePve = 'ws-profile-pve';

const wsPrapor = 'ws-trader-prapor';
const wsTherapist = 'ws-trader-therapist';
const wsSkier = 'ws-trader-skier';
const wsPeacekeeper = 'ws-trader-peacekeeper';

const wsCustoms = 'ws-map-customs';
const wsWoods = 'ws-map-woods';
const wsInterchange = 'ws-map-interchange';
const wsShoreline = 'ws-map-shoreline';

const wsDebut = 'ws-debut';
const wsChecking = 'ws-checking';
const wsShootout = 'ws-shootout';
const wsShortage = 'ws-shortage';
const wsSanitary = 'ws-sanitary';
const wsExtortionist = 'ws-extortionist';
const wsFriendWest = 'ws-friend-west';
const wsFishing = 'ws-fishing';
const wsGunsmith = 'ws-gunsmith';
const wsSupply = 'ws-supply';
const wsCollector = 'ws-collector';
const wsPunisher = 'ws-punisher';

const wsObjectiveConvoy = 'ws-obj-convoy';
const wsObjectiveManifest = 'ws-obj-manifest';
const wsObjectiveExit = 'ws-obj-exit';
const wsObjectiveOptional = 'ws-obj-optional';

const wsRewardItem = 'ws-item-documents';
const wsRewardItemName = 'Secure documents';

/// One hand-written quest in the workspace corpus.
final class _WorkspaceQuest {
  const _WorkspaceQuest({
    required this.id,
    required this.name,
    required this.traderId,
    this.mapId,
    this.minPlayerLevel = 1,
    this.experience = 1000,
    this.taskRequirements = const [],
    this.objectives = const [],
    this.finishRewards = const {},
  });

  final String id;
  final String name;
  final String traderId;
  final String? mapId;
  final int minPlayerLevel;
  final int experience;
  final List<Map<String, Object?>> taskRequirements;
  final List<Map<String, Object?>> objectives;
  final Map<String, Object?> finishRewards;
}

Map<String, Object?> _requires(String taskId) => {
  'taskId': taskId,
  'status': ['complete'],
};

Map<String, Object?> _objective({
  required String id,
  required String type,
  required String description,
  int? count,
  bool optional = false,
  List<String> mapIds = const [],
  List<String> itemIds = const [],
  List<String> targetNames = const [],
  List<Map<String, Object?>> zones = const [],
}) => {
  'id': id,
  'type': type,
  'description': description,
  'optional': optional,
  'count': ?count,
  if (mapIds.isNotEmpty) 'mapIds': mapIds,
  if (itemIds.isNotEmpty) 'itemIds': itemIds,
  if (targetNames.isNotEmpty) 'targetNames': targetNames,
  if (zones.isNotEmpty) 'zones': zones,
};

Map<String, Object?> _zone(
  String id,
  String mapId, {
  required double x,
  required double z,
}) => {
  'id': id,
  'mapId': mapId,
  'position': {'x': x, 'y': 0, 'z': z},
  'outline': [
    {'x': x - 1, 'y': 0, 'z': z - 1},
    {'x': x + 1, 'y': 0, 'z': z - 1},
    {'x': x + 1, 'y': 0, 'z': z + 1},
  ],
};

final _workspaceQuests = <_WorkspaceQuest>[
  _WorkspaceQuest(
    id: wsDebut,
    name: 'Debut',
    traderId: wsPrapor,
    mapId: wsCustoms,
  ),
  _WorkspaceQuest(
    id: wsChecking,
    name: 'Checking',
    traderId: wsPrapor,
    mapId: wsCustoms,
    minPlayerLevel: 15,
    experience: 5800,
    taskRequirements: [_requires(wsDebut)],
    objectives: [
      _objective(
        id: wsObjectiveConvoy,
        type: 'visit',
        description: 'Find the convoy in the Customs storage area',
        count: 3,
        mapIds: [wsCustoms],
        zones: [_zone('ws-zone-convoy', wsCustoms, x: 8, z: 8)],
      ),
      _objective(
        id: wsObjectiveManifest,
        type: 'findItem',
        description: 'Extract the manifest from the truck',
        count: 1,
        itemIds: [wsRewardItem],
      ),
      _objective(
        id: wsObjectiveExit,
        type: 'extract',
        description: 'Survive and exit Customs',
        count: 1,
        mapIds: [wsCustoms],
        zones: [_zone('ws-zone-exit', wsWoods, x: 12, z: 12)],
      ),
      _objective(
        id: wsObjectiveOptional,
        type: 'shoot',
        description: 'Do not kill any scavs on the way',
        optional: true,
        targetNames: ['Scav'],
      ),
    ],
    finishRewards: {
      'items': [
        {'itemId': wsRewardItem, 'count': 1},
      ],
      'traderStanding': [
        {'traderId': wsPrapor, 'standing': 0.05},
      ],
      'skillLevelReward': [
        {'skill': 'Perception', 'level': 1},
      ],
      'achievementIds': <String>[],
      'craftUnlock': <Object?>[],
      'customization': <Object?>[],
      'locationUnlockIds': <String>[],
      'offerUnlock': <Object?>[],
      'traderDialogueUnlockIds': <String>[],
      'traderUnlockIds': <String>[],
    },
  ),
  _WorkspaceQuest(
    id: wsShootout,
    name: 'Shootout Picnic',
    traderId: wsPrapor,
    mapId: wsWoods,
    minPlayerLevel: 20,
    experience: 4000,
    taskRequirements: [_requires(wsChecking)],
  ),
  _WorkspaceQuest(
    id: wsShortage,
    name: 'Shortage',
    traderId: wsTherapist,
    mapId: wsInterchange,
    minPlayerLevel: 10,
    experience: 3500,
  ),
  _WorkspaceQuest(
    id: wsSanitary,
    name: 'Sanitary Standards',
    traderId: wsTherapist,
    mapId: wsCustoms,
    minPlayerLevel: 5,
    experience: 2500,
  ),
  _WorkspaceQuest(
    id: wsExtortionist,
    name: 'The Extortionist',
    traderId: wsSkier,
    mapId: wsCustoms,
    minPlayerLevel: 15,
    experience: 3000,
  ),
  _WorkspaceQuest(
    id: wsFriendWest,
    name: 'Friend from the West',
    traderId: wsSkier,
    mapId: wsShoreline,
    minPlayerLevel: 25,
    experience: 9000,
  ),
  _WorkspaceQuest(
    id: wsFishing,
    name: 'Fishing Gear',
    traderId: wsPeacekeeper,
    mapId: wsWoods,
    minPlayerLevel: 30,
    experience: 12000,
  ),
  _WorkspaceQuest(
    id: wsGunsmith,
    name: 'Gunsmith',
    traderId: wsSkier,
    mapId: wsCustoms,
    minPlayerLevel: 30,
    experience: 11000,
  ),
  _WorkspaceQuest(
    id: wsSupply,
    name: 'Supply Plans',
    traderId: wsTherapist,
    mapId: wsWoods,
    minPlayerLevel: 20,
    experience: 6000,
  ),
  _WorkspaceQuest(
    id: wsCollector,
    name: 'Collector',
    traderId: wsPrapor,
    minPlayerLevel: 40,
    experience: 100000,
  ),
  _WorkspaceQuest(
    id: wsPunisher,
    name: 'The Punisher',
    traderId: wsPrapor,
    mapId: wsCustoms,
    minPlayerLevel: 15,
    experience: 7000,
  ),
];

/// Opens an in-memory database with two profiles, the workspace corpus and the
/// regular profile's recorded progress.
Future<AppDatabase> openQuestWorkspaceFixtureDatabase() async {
  final database = AppDatabase.memory();
  await database.customSelect('SELECT 1').get();
  await seedQuestWorkspaceFixture(database);
  return database;
}

Future<void> seedQuestWorkspaceFixture(AppDatabase database) async {
  final now = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch ~/ 1000;

  for (final (id, mode, level) in [
    (wsProfileRegular, 'regular', 25),
    (wsProfilePve, 'pve', 25),
  ]) {
    await database.customStatement(
      'INSERT INTO profiles (id, gameMode, playerLevel, createdAt, updatedAt) '
      'VALUES (?, ?, ?, ?, ?)',
      [id, mode, level, now, now],
    );
  }

  for (final (id, name) in [
    (wsPrapor, 'Prapor'),
    (wsTherapist, 'Therapist'),
    (wsSkier, 'Skier'),
    (wsPeacekeeper, 'Peacekeeper'),
  ]) {
    await database.customStatement(
      'INSERT INTO traders (id, name, normalizedName, payload) '
      'VALUES (?, ?, ?, ?)',
      [id, name, name.toLowerCase(), '{}'],
    );
  }

  for (final (id, name, payload) in [
    (
      wsCustoms,
      'Customs',
      jsonEncode({
        'kind': 'map',
        'coordinateToCardinalRotation': 0,
        'extracts': [
          {
            'id': 'ws-extract-west',
            'name': 'West Gate',
            'position': {'x': 4, 'y': 0, 'z': 4},
          },
          {
            'id': 'ws-extract-east',
            'name': 'East Gate',
            'position': {'x': 12, 'y': 0, 'z': 12},
          },
        ],
      }),
    ),
    (wsWoods, 'Woods', '{}'),
    (wsInterchange, 'Interchange', '{}'),
    (wsShoreline, 'Shoreline', '{}'),
  ]) {
    await database.customStatement(
      'INSERT INTO maps (id, name, normalizedName, payload) '
      'VALUES (?, ?, ?, ?)',
      [id, name, name.toLowerCase(), payload],
    );
  }

  await database.customStatement(
    'INSERT INTO items (id, name, shortName, normalizedName, payload) '
    'VALUES (?, ?, ?, ?, ?)',
    [
      wsRewardItem,
      wsRewardItemName,
      'Docs',
      wsRewardItemName.toLowerCase(),
      jsonEncode({
        'id': wsRewardItem,
        'kind': 'item',
        'name': wsRewardItemName,
        'shortName': 'Docs',
        'types': <String>[],
      }),
    ],
  );

  for (final quest in _workspaceQuests) {
    final payload = <String, Object?>{
      'id': quest.id,
      'kind': 'task',
      'name': quest.name,
      'normalizedName': quest.name.toLowerCase(),
      'traderId': quest.traderId,
      'mapId': quest.mapId,
      'minPlayerLevel': quest.minPlayerLevel,
      'experience': quest.experience,
      'kappaRequired': false,
      'restartable': false,
      'lightkeeperRequired': false,
      'objectives': quest.objectives,
      'taskRequirements': quest.taskRequirements,
      'traderRequirements': <Object?>[],
      'finishRewards': quest.finishRewards,
    };

    await database.customStatement(
      'INSERT INTO tasks ('
      'id, name, traderId, mapId, minPlayerLevel, experience, kappaRequired, '
      'payload'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        quest.id,
        quest.name,
        quest.traderId,
        quest.mapId,
        quest.minPlayerLevel,
        quest.experience,
        0,
        jsonEncode(payload),
      ],
    );

    for (final objective in quest.objectives) {
      await database.customStatement(
        'INSERT INTO taskObjectives (id, taskId, type, description, count, '
        'payload) VALUES (?, ?, ?, ?, ?, ?)',
        [
          objective['id'],
          quest.id,
          objective['type'],
          objective['description'],
          objective['count'],
          jsonEncode(objective),
        ],
      );
    }
  }

  for (final (questId, state) in [
    (wsDebut, 'completed'),
    (wsChecking, 'in-progress'),
  ]) {
    await database.customStatement(
      'INSERT INTO questProgress (profileId, questId, state, updatedAt) '
      'VALUES (?, ?, ?, ?)',
      [wsProfileRegular, questId, state, now],
    );
  }

  for (final (questId, objectiveId, count) in [
    (wsChecking, wsObjectiveConvoy, 2),
    (wsChecking, wsObjectiveManifest, 1),
  ]) {
    await database.customStatement(
      'INSERT INTO objectiveProgress ('
      'profileId, questId, objectiveId, count, updatedAt'
      ') VALUES (?, ?, ?, ?, ?)',
      [wsProfileRegular, questId, objectiveId, count, now],
    );
  }
}
