/// Typed hideout station, level and requirement models.
///
/// A station is decoded from the `hideoutStations.payload` JSONL record. The
/// model keeps the four requirement kinds the planner understands — items,
/// traders, skills and other station levels — plus the level's bonuses. Item,
/// trader and station *names* are not part of the payload; the repository
/// resolves them from `items`, `gameRecords` (`questItem`), `traders` and the
/// station set, then attaches them with [HideoutStationDefinition.withNames].
library;

/// One item stack required to build a hideout level.
final class HideoutItemRequirement {
  const HideoutItemRequirement({
    required this.itemId,
    required this.count,
    required this.foundInRaid,
    this.itemName,
  });

  /// Upstream item id (`items.id` or `gameRecords.id` for a quest item).
  final String itemId;

  /// Required count; never negative.
  final int count;

  /// Whether the item must be found in raid.
  final bool foundInRaid;

  /// Display name resolved by the repository, or `null` for an unknown id.
  final String? itemName;

  /// Name shown in the UI, falling back to the id.
  String get displayName => itemName ?? itemId;

  HideoutItemRequirement withName(String? name) => HideoutItemRequirement(
    itemId: itemId,
    count: count,
    foundInRaid: foundInRaid,
    itemName: name,
  );

  @override
  String toString() =>
      'HideoutItemRequirement($itemId x$count, foundInRaid: $foundInRaid)';
}

/// A trader loyalty requirement. Advisory in v1: the app records no loyalty.
final class HideoutTraderRequirement {
  const HideoutTraderRequirement({
    required this.traderId,
    required this.value,
    required this.requirementType,
    required this.compareMethod,
    this.traderName,
  });

  final String traderId;

  /// Required level or standing value.
  final int value;

  /// Upstream `requirementType` (currently always `level`).
  final String requirementType;

  /// Upstream comparison method (currently always `>=`).
  final String compareMethod;

  /// Display name resolved by the repository.
  final String? traderName;

  String get displayName => traderName ?? traderId;

  HideoutTraderRequirement withName(String? name) => HideoutTraderRequirement(
    traderId: traderId,
    value: value,
    requirementType: requirementType,
    compareMethod: compareMethod,
    traderName: name,
  );

  @override
  String toString() =>
      'HideoutTraderRequirement($traderId $compareMethod $value)';
}

/// A player-skill requirement. Advisory in v1: the app records no skills.
final class HideoutSkillRequirement {
  const HideoutSkillRequirement({required this.skill, required this.level});

  /// Skill name (`Endurance`, `Attention`, ...).
  final String skill;

  /// Required skill level.
  final int level;

  @override
  String toString() => 'HideoutSkillRequirement($skill $level)';
}

/// Another station's level required to build a level. Blocking in v1.
final class HideoutStationRequirement {
  const HideoutStationRequirement({
    required this.stationId,
    required this.level,
    this.stationName,
  });

  final String stationId;
  final int level;

  /// Display name resolved by the repository.
  final String? stationName;

  String get displayName => stationName ?? stationId;

  HideoutStationRequirement withName(String? name) => HideoutStationRequirement(
    stationId: stationId,
    level: level,
    stationName: name,
  );

  @override
  String toString() => 'HideoutStationRequirement($stationId level $level)';
}

/// One passive or production bonus of a hideout level.
final class HideoutBonus {
  const HideoutBonus({
    required this.name,
    required this.type,
    required this.value,
    required this.passive,
    required this.production,
    this.skill,
  });

  final String name;
  final String type;

  /// Bonus magnitude as published; `null` when upstream omitted it.
  final double? value;

  final bool passive;
  final bool production;

  /// Skill the bonus applies to, when upstream names one.
  final String? skill;

  @override
  String toString() => 'HideoutBonus($type, $value)';
}

/// One buildable hideout level.
final class HideoutLevelDefinition {
  const HideoutLevelDefinition({
    required this.id,
    required this.level,
    required this.constructionTimeSeconds,
    required this.description,
    required this.itemRequirements,
    required this.traderRequirements,
    required this.skillRequirements,
    required this.stationLevelRequirements,
    required this.bonuses,
  });

  /// Upstream level id (`<stationId>-<level>`).
  final String id;

  /// One-based level number shown in the rail.
  final int level;

  /// Construction time in seconds; `0` when the bundle does not say.
  final int constructionTimeSeconds;

  final String description;
  final List<HideoutItemRequirement> itemRequirements;
  final List<HideoutTraderRequirement> traderRequirements;
  final List<HideoutSkillRequirement> skillRequirements;
  final List<HideoutStationRequirement> stationLevelRequirements;
  final List<HideoutBonus> bonuses;

  /// Rebuilds the level with resolved names.
  HideoutLevelDefinition withNames({
    required Map<String, String> itemNames,
    required Map<String, String> traderNames,
    required Map<String, String> stationNames,
  }) {
    return HideoutLevelDefinition(
      id: id,
      level: level,
      constructionTimeSeconds: constructionTimeSeconds,
      description: description,
      itemRequirements: List.unmodifiable([
        for (final requirement in itemRequirements)
          requirement.withName(itemNames[requirement.itemId]),
      ]),
      traderRequirements: List.unmodifiable([
        for (final requirement in traderRequirements)
          requirement.withName(traderNames[requirement.traderId]),
      ]),
      skillRequirements: skillRequirements,
      stationLevelRequirements: List.unmodifiable([
        for (final requirement in stationLevelRequirements)
          requirement.withName(stationNames[requirement.stationId]),
      ]),
      bonuses: bonuses,
    );
  }

  @override
  String toString() => 'HideoutLevelDefinition($id, level $level)';
}

/// One hideout station and its ordered levels.
final class HideoutStationDefinition {
  HideoutStationDefinition({
    required this.id,
    required this.name,
    required this.normalizedName,
    required this.imageLink,
    required this.areaType,
    required List<HideoutLevelDefinition> levels,
  }) : levels = _sortedLevels(levels);

  final String id;
  final String name;
  final String normalizedName;

  /// Upstream artwork URL. Never fetched in v1; no art is bundled.
  final String? imageLink;

  /// Upstream area grouping id. `null` when the record omits it.
  final int? areaType;

  /// Levels ordered by [HideoutLevelDefinition.level].
  final List<HideoutLevelDefinition> levels;

  /// Highest level number, or `0` for a station with no levels.
  int get maxLevel => levels.isEmpty ? 0 : levels.last.level;

  /// The level with [number], or `null`.
  HideoutLevelDefinition? level(int number) {
    for (final level in levels) {
      if (level.level == number) {
        return level;
      }
    }
    return null;
  }

  /// Rebuilds the station with resolved requirement names.
  HideoutStationDefinition withNames({
    required Map<String, String> itemNames,
    required Map<String, String> traderNames,
    required Map<String, String> stationNames,
  }) {
    return HideoutStationDefinition(
      id: id,
      name: name,
      normalizedName: normalizedName,
      imageLink: imageLink,
      areaType: areaType,
      levels: [
        for (final level in levels)
          level.withNames(
            itemNames: itemNames,
            traderNames: traderNames,
            stationNames: stationNames,
          ),
      ],
    );
  }

  /// Decodes one `hideoutStation` payload.
  ///
  /// Returns `null` only when the record has no usable id: a malformed or empty
  /// payload otherwise yields a station with no levels, and missing optional
  /// requirement arrays decode to empty lists. A level without an id or a
  /// positive `level` number is skipped.
  static HideoutStationDefinition? tryParse(Object? payload) {
    final record = _asMap(payload);
    if (record == null) {
      return null;
    }
    final id = _string(record['id']);
    if (id == null || id.isEmpty) {
      return null;
    }
    final name = _string(record['name']);
    final levels = <HideoutLevelDefinition>[];
    for (final raw in _asList(record['levels'])) {
      final level = _parseLevel(raw);
      if (level != null) {
        levels.add(level);
      }
    }
    return HideoutStationDefinition(
      id: id,
      name: name == null || name.isEmpty ? id : name,
      normalizedName: _string(record['normalizedName']) ?? id,
      imageLink: _string(record['imageLink']),
      areaType: _int(record['areaType']),
      levels: levels,
    );
  }

  static HideoutLevelDefinition? _parseLevel(Object? raw) {
    final record = _asMap(raw);
    if (record == null) {
      return null;
    }
    final id = _string(record['id']);
    final number = _int(record['level']);
    if (id == null || id.isEmpty || number == null || number < 1) {
      return null;
    }

    final items = <HideoutItemRequirement>[];
    for (final entry in _asList(record['itemRequirements'])) {
      final map = _asMap(entry);
      final itemId = map == null ? null : _string(map['itemId']);
      if (itemId == null || itemId.isEmpty) {
        continue;
      }
      items.add(
        HideoutItemRequirement(
          itemId: itemId,
          count: _nonNegative(_int(map!['count']) ?? 1),
          foundInRaid: map['foundInRaid'] == true,
        ),
      );
    }

    final traders = <HideoutTraderRequirement>[];
    for (final entry in _asList(record['traderRequirements'])) {
      final map = _asMap(entry);
      final traderId = map == null ? null : _string(map['traderId']);
      if (traderId == null || traderId.isEmpty) {
        continue;
      }
      traders.add(
        HideoutTraderRequirement(
          traderId: traderId,
          value: _int(map!['value']) ?? 0,
          requirementType: _string(map['requirementType']) ?? 'level',
          compareMethod: _string(map['compareMethod']) ?? '>=',
        ),
      );
    }

    final skills = <HideoutSkillRequirement>[];
    for (final entry in _asList(record['skillRequirements'])) {
      final map = _asMap(entry);
      final skill = map == null ? null : _string(map['skill']);
      if (skill == null || skill.isEmpty) {
        continue;
      }
      skills.add(
        HideoutSkillRequirement(
          skill: skill,
          level: _nonNegative(_int(map!['level']) ?? 0),
        ),
      );
    }

    final stations = <HideoutStationRequirement>[];
    for (final entry in _asList(record['stationLevelRequirements'])) {
      final map = _asMap(entry);
      final stationId = map == null ? null : _string(map['stationId']);
      if (stationId == null || stationId.isEmpty) {
        continue;
      }
      stations.add(
        HideoutStationRequirement(
          stationId: stationId,
          level: _nonNegative(_int(map!['level']) ?? 1),
        ),
      );
    }

    final bonuses = <HideoutBonus>[];
    for (final entry in _asList(record['bonuses'])) {
      final map = _asMap(entry);
      if (map == null) {
        continue;
      }
      bonuses.add(
        HideoutBonus(
          name: _string(map['name']) ?? '',
          type: _string(map['type']) ?? '',
          value: _double(map['value']),
          passive: map['passive'] == true,
          production: map['production'] == true,
          skill: _string(map['skill']),
        ),
      );
    }

    return HideoutLevelDefinition(
      id: id,
      level: number,
      constructionTimeSeconds: _nonNegative(
        _int(record['constructionTime']) ?? 0,
      ),
      description: _string(record['description']) ?? '',
      itemRequirements: List.unmodifiable(items),
      traderRequirements: List.unmodifiable(traders),
      skillRequirements: List.unmodifiable(skills),
      stationLevelRequirements: List.unmodifiable(stations),
      bonuses: List.unmodifiable(bonuses),
    );
  }

  @override
  String toString() =>
      'HideoutStationDefinition($id, $name, ${levels.length} levels)';
}

/// The three states a level can have for one profile.
enum HideoutLevelState {
  /// The profile recorded this level as built.
  built,

  /// The previous level and every station requirement are satisfied.
  available,

  /// A structural requirement is unmet. Trader/skill advisories do not lock it.
  locked,
}

/// Why a level cannot be built.
sealed class HideoutLockReason {
  const HideoutLockReason();

  /// A short, display-ready explanation.
  String get description;
}

/// The preceding level of the same station is not built.
final class HideoutPreviousLevelMissing extends HideoutLockReason {
  const HideoutPreviousLevelMissing(this.requiredLevel);

  final int requiredLevel;

  @override
  String get description => 'Build level $requiredLevel first.';
}

/// Another station has not reached the required level.
final class HideoutStationLevelMissing extends HideoutLockReason {
  const HideoutStationLevelMissing({
    required this.stationId,
    required this.stationName,
    required this.requiredLevel,
    required this.builtLevel,
  });

  final String stationId;
  final String? stationName;
  final int requiredLevel;

  /// Highest built level, or `0` when the station has none.
  final int builtLevel;

  String get displayName => stationName ?? stationId;

  @override
  String get description {
    final current = builtLevel == 0 ? 'not built' : 'level $builtLevel';
    return '$displayName must reach level $requiredLevel (currently $current).';
  }
}

/// The derived state of one level for one profile.
final class HideoutLevelStatus {
  HideoutLevelStatus({
    required this.level,
    required this.state,
    required List<HideoutLockReason> blockingReasons,
    required List<String> advisories,
  }) : blockingReasons = List.unmodifiable(blockingReasons),
       advisories = List.unmodifiable(advisories);

  final HideoutLevelDefinition level;
  final HideoutLevelState state;

  /// Structural reasons the level is locked; empty when built or available.
  final List<HideoutLockReason> blockingReasons;

  /// Trader and skill requirements shown without gating the level.
  final List<String> advisories;

  int get number => level.level;
  bool get isBuilt => state == HideoutLevelState.built;
  bool get isAvailable => state == HideoutLevelState.available;
  bool get isLocked => state == HideoutLevelState.locked;

  /// One-line state explanation for the detail pane.
  String get reason {
    if (isBuilt) {
      return 'Built.';
    }
    if (isLocked) {
      return blockingReasons.map((reason) => reason.description).join(' ');
    }
    return 'Ready to build.';
  }

  @override
  String toString() => 'HideoutLevelStatus(${level.level}, ${state.name})';
}

/// One station's levels with their derived states.
final class HideoutStationProgress {
  HideoutStationProgress({
    required this.station,
    required List<HideoutLevelStatus> levels,
  }) : levels = List.unmodifiable(levels);

  final HideoutStationDefinition station;
  final List<HideoutLevelStatus> levels;

  /// Number of built levels.
  int get builtCount => levels.where((level) => level.isBuilt).length;

  /// Whether at least one level is built.
  bool get hasProgress => builtCount > 0;

  /// The level with [number], or `null`.
  HideoutLevelStatus? level(int number) {
    for (final level in levels) {
      if (level.number == number) {
        return level;
      }
    }
    return null;
  }

  /// The first buildable level, for the initial rail selection.
  HideoutLevelStatus? get nextAvailable {
    for (final level in levels) {
      if (level.isAvailable) {
        return level;
      }
    }
    return null;
  }

  @override
  String toString() =>
      'HideoutStationProgress(${station.id}, $builtCount built)';
}

/// Built levels and derived availability for one profile.
final class HideoutSnapshot {
  HideoutSnapshot({
    required this.profileId,
    required List<HideoutStationProgress> stations,
  }) : stations = List.unmodifiable(stations);

  /// The profile the rows belong to; empty for a profile-less preview.
  final String profileId;

  /// Stations ordered by name.
  final List<HideoutStationProgress> stations;

  /// The station with [stationId], or `null`.
  HideoutStationProgress? station(String stationId) {
    for (final station in stations) {
      if (station.station.id == stationId) {
        return station;
      }
    }
    return null;
  }

  /// Total built levels across every station.
  int get builtLevels =>
      stations.fold(0, (total, station) => total + station.builtCount);

  /// Total levels across every station.
  int get totalLevels =>
      stations.fold(0, (total, station) => total + station.levels.length);

  bool get isEmpty => stations.isEmpty;

  @override
  String toString() =>
      'HideoutSnapshot($profileId, ${stations.length} stations)';
}

// ---------------------------------------------------------------------------
// Decoding helpers
// ---------------------------------------------------------------------------

List<HideoutLevelDefinition> _sortedLevels(
  Iterable<HideoutLevelDefinition> levels,
) {
  final sorted = [...levels]
    ..sort(
      (HideoutLevelDefinition left, HideoutLevelDefinition right) =>
          left.level.compareTo(right.level),
    );
  return List.unmodifiable(sorted);
}

Map<String, Object?>? _asMap(Object? value) {
  if (value is Map<String, Object?>) {
    return value;
  }
  if (value is Map) {
    return {for (final entry in value.entries) '${entry.key}': entry.value};
  }
  return null;
}

List<Object?> _asList(Object? value) =>
    value is List ? value.cast<Object?>() : const [];

String? _string(Object? value) => value is String ? value : null;

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

double? _double(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return null;
}

int _nonNegative(int value) => value < 0 ? 0 : value;
