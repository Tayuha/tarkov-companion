import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'hideout_models.dart';
import 'hideout_names.dart';

/// The profile a hideout read or write was scoped to does not exist.
final class HideoutProfileNotFoundError implements Exception {
  const HideoutProfileNotFoundError(this.profileId);

  final String profileId;

  @override
  String toString() =>
      'HideoutProfileNotFoundError: no profile with id "$profileId"';
}

/// The station is not part of the active hideout dataset.
final class HideoutStationNotFoundError implements Exception {
  const HideoutStationNotFoundError(this.stationId);

  final String stationId;

  @override
  String toString() =>
      'HideoutStationNotFoundError: no station with id "$stationId"';
}

/// The station exists but has no level with the requested number.
final class HideoutLevelNotFoundError implements Exception {
  const HideoutLevelNotFoundError(this.stationId, this.level);

  final String stationId;
  final int level;

  @override
  String toString() =>
      'HideoutLevelNotFoundError: station "$stationId" has no level $level';
}

/// A build was requested for a level whose structural requirements are unmet.
///
/// Trader loyalty and skill requirements do not appear here: they are advisory
/// in v1 and never block a build.
final class HideoutLevelLockedError implements Exception {
  HideoutLevelLockedError(this.stationId, this.level, this.reasons);

  final String stationId;
  final int level;
  final List<HideoutLockReason> reasons;

  @override
  String toString() =>
      'HideoutLevelLockedError: $stationId level $level is locked: '
      '${reasons.map((reason) => reason.description).join(' ')}';
}

/// Reads hideout station data and one profile's built-level progress.
///
/// ## Data contract
///
/// Stations come from `hideoutStations.payload`, which carries the complete
/// bundle record: `levels[]` with `itemRequirements`, `traderRequirements`,
/// `skillRequirements`, `stationLevelRequirements`, `bonuses`, `description`
/// and `constructionTime`. Item names resolve from `items` first and
/// `gameRecords(kind = 'questItem')` second; trader names from `traders`;
/// station names from the decoded station set itself.
///
/// ## Progress
///
/// Only built levels are stored (`hideoutLevels`, schema v8). A level is
/// **built** when a row exists, **available** when the previous level of the
/// same station is built and every `stationLevelRequirements` entry is
/// satisfied, and **locked** otherwise. Level 1 has no previous level. Trader
/// loyalty and skill requirements are reported as advisories but never affect
/// availability (the app records neither value).
///
/// Unbuilding a level deletes exactly that row. Higher built levels are kept;
/// the UI explains the resulting state and each row can be unbuilt on its own.
/// [resetStation] removes a whole station and [resetProfile] every station row
/// for the profile, both in one transaction.
final class HideoutRepository {
  const HideoutRepository(this._database, {DateTime Function()? clock})
    // ignore: prefer_initializing_formals
    : _clock = clock;

  final AppDatabase _database;
  final DateTime Function()? _clock;

  /// Every station in the active dataset, decoded and name-resolved.
  ///
  /// Ordered by display name, then id, so a fresh dataset order cannot move
  /// the list between reads.
  Future<List<HideoutStationDefinition>> stations() async {
    final rows = await _database.select(_database.hideoutStations).get();
    final decoded = <HideoutStationDefinition>[];
    for (final row in rows) {
      final payload = _decode(row.payload);
      final station = HideoutStationDefinition.tryParse(payload);
      if (station != null) {
        decoded.add(station);
      }
    }
    return _resolveNames(decoded);
  }

  /// Built levels and derived availability for [profileId].
  ///
  /// Throws [HideoutProfileNotFoundError] when the profile does not exist.
  Future<HideoutSnapshot> snapshot(String profileId) async {
    await _requireProfile(profileId);
    final stations = await this.stations();
    final built = await _builtLevels(profileId);
    final names = {for (final station in stations) station.id: station.name};
    return HideoutSnapshot(
      profileId: profileId,
      stations: [
        for (final station in stations)
          HideoutStationProgress(
            station: station,
            levels: _levelsFor(
              station: station,
              built: built[station.id] ?? const <int>{},
              builtByStation: built,
              stationNames: names,
            ),
          ),
      ],
    );
  }

  /// A station list with no profile progress, for a session without a profile.
  ///
  /// Level 1 is reported available, every higher level locked by the previous
  /// level. Nothing can be written without a profile; this keeps the dataset
  /// readable.
  Future<HideoutSnapshot> previewSnapshot() async {
    final stations = await this.stations();
    final names = {for (final station in stations) station.id: station.name};
    return HideoutSnapshot(
      profileId: '',
      stations: [
        for (final station in stations)
          HideoutStationProgress(
            station: station,
            levels: _levelsFor(
              station: station,
              built: const <int>{},
              builtByStation: const {},
              stationNames: names,
            ),
          ),
      ],
    );
  }

  /// Records [level] as built for [profileId].
  ///
  /// Idempotent: building an already-built level changes nothing. Throws
  /// [HideoutProfileNotFoundError], [HideoutStationNotFoundError],
  /// [HideoutLevelNotFoundError] or [HideoutLevelLockedError] before writing.
  /// The availability check and the insert share one transaction, so two
  /// concurrent builds cannot both observe the prerequisite as unmet.
  Future<void> buildLevel(String profileId, String stationId, int level) async {
    await _requireProfile(profileId);
    final stations = await this.stations();
    final station = _findStation(stations, stationId);
    final definition = station.level(level);
    if (definition == null) {
      throw HideoutLevelNotFoundError(stationId, level);
    }

    await _database.transaction(() async {
      final built = await _builtLevels(profileId);
      final builtHere = built[stationId] ?? const <int>{};
      if (builtHere.contains(level)) {
        return;
      }
      final statuses = _levelsFor(
        station: station,
        built: builtHere,
        builtByStation: built,
        stationNames: {for (final entry in stations) entry.id: entry.name},
      );
      final status = statuses.firstWhere(
        (entry) => entry.number == level,
        orElse: () => throw HideoutLevelNotFoundError(stationId, level),
      );
      if (status.isLocked) {
        throw HideoutLevelLockedError(stationId, level, status.blockingReasons);
      }
      await _database
          .into(_database.hideoutLevels)
          .insert(
            HideoutLevelsCompanion.insert(
              profileId: profileId,
              stationId: stationId,
              level: level,
              builtAt: (_clock ?? DateTime.now)(),
            ),
          );
    });
  }

  /// Removes the built row for one level and returns whether one existed.
  ///
  /// Higher levels are not cascaded: a planner records checkmarks, and the user
  /// can unbuild each one explicitly.
  Future<bool> unbuildLevel(
    String profileId,
    String stationId,
    int level,
  ) async {
    await _requireProfile(profileId);
    final stations = await this.stations();
    final station = _findStation(stations, stationId);
    if (station.level(level) == null) {
      throw HideoutLevelNotFoundError(stationId, level);
    }
    final deleted =
        await (_database.delete(_database.hideoutLevels)..where(
              (row) =>
                  row.profileId.equals(profileId) &
                  row.stationId.equals(stationId) &
                  row.level.equals(level),
            ))
            .go();
    return deleted > 0;
  }

  /// Removes every built level of [stationId] for [profileId].
  ///
  /// Returns the number of removed rows. The station must exist in the dataset,
  /// which catches a stale UI selection after a dataset refresh.
  Future<int> resetStation(String profileId, String stationId) async {
    await _requireProfile(profileId);
    final stations = await this.stations();
    _findStation(stations, stationId);
    return (_database.delete(_database.hideoutLevels)..where(
          (row) =>
              row.profileId.equals(profileId) & row.stationId.equals(stationId),
        ))
        .go();
  }

  /// Removes every built level for [profileId] across all stations.
  Future<int> resetProfile(String profileId) async {
    await _requireProfile(profileId);
    return (_database.delete(
      _database.hideoutLevels,
    )..where((row) => row.profileId.equals(profileId))).go();
  }

  // -------------------------------------------------------------------------
  // Internals
  // -------------------------------------------------------------------------

  Future<void> _requireProfile(String profileId) async {
    final row =
        await (_database.select(_database.profiles)
              ..where((profile) => profile.id.equals(profileId))
              ..limit(1))
            .getSingleOrNull();
    if (row == null) {
      throw HideoutProfileNotFoundError(profileId);
    }
  }

  Future<Map<String, Set<int>>> _builtLevels(String profileId) async {
    final rows = await (_database.select(
      _database.hideoutLevels,
    )..where((row) => row.profileId.equals(profileId))).get();
    final built = <String, Set<int>>{};
    for (final row in rows) {
      (built[row.stationId] ??= <int>{}).add(row.level);
    }
    return built;
  }

  HideoutStationDefinition _findStation(
    List<HideoutStationDefinition> stations,
    String stationId,
  ) {
    for (final station in stations) {
      if (station.id == stationId) {
        return station;
      }
    }
    throw HideoutStationNotFoundError(stationId);
  }

  List<HideoutLevelStatus> _levelsFor({
    required HideoutStationDefinition station,
    required Set<int> built,
    required Map<String, Set<int>> builtByStation,
    required Map<String, String> stationNames,
  }) {
    return [
      for (final level in station.levels)
        _statusFor(
          station: station,
          level: level,
          built: built,
          builtByStation: builtByStation,
          stationNames: stationNames,
        ),
    ];
  }

  HideoutLevelStatus _statusFor({
    required HideoutStationDefinition station,
    required HideoutLevelDefinition level,
    required Set<int> built,
    required Map<String, Set<int>> builtByStation,
    required Map<String, String> stationNames,
  }) {
    final advisories = [
      for (final requirement in level.traderRequirements)
        _traderAdvisory(requirement),
      for (final requirement in level.skillRequirements)
        '${requirement.skill} level ${requirement.level}',
    ];

    if (built.contains(level.level)) {
      return HideoutLevelStatus(
        level: level,
        state: HideoutLevelState.built,
        blockingReasons: const [],
        advisories: advisories,
      );
    }

    final reasons = <HideoutLockReason>[];
    if (level.level > 1 && !built.contains(level.level - 1)) {
      reasons.add(HideoutPreviousLevelMissing(level.level - 1));
    }
    for (final requirement in level.stationLevelRequirements) {
      // A station requirement on the station itself repeats the previous-level
      // rule; reporting both would describe one unmet requirement twice.
      if (requirement.stationId == station.id) {
        continue;
      }
      final reached = builtByStation[requirement.stationId] ?? const <int>{};
      final highest = reached.fold<int>(
        0,
        (highest, value) => value > highest ? value : highest,
      );
      if (highest < requirement.level) {
        reasons.add(
          HideoutStationLevelMissing(
            stationId: requirement.stationId,
            stationName: stationNames[requirement.stationId],
            requiredLevel: requirement.level,
            builtLevel: highest,
          ),
        );
      }
    }

    return HideoutLevelStatus(
      level: level,
      state: reasons.isEmpty
          ? HideoutLevelState.available
          : HideoutLevelState.locked,
      blockingReasons: reasons,
      advisories: advisories,
    );
  }

  String _traderAdvisory(HideoutTraderRequirement requirement) {
    final name = requirement.displayName;
    if (requirement.requirementType == 'level') {
      return '$name LL ${requirement.value}';
    }
    return '$name ${requirement.requirementType} '
        '${requirement.compareMethod} ${requirement.value}';
  }

  Future<List<HideoutStationDefinition>> _resolveNames(
    List<HideoutStationDefinition> stations,
  ) async {
    final itemIds = <String>{};
    final traderIds = <String>{};
    for (final station in stations) {
      for (final level in station.levels) {
        for (final requirement in level.itemRequirements) {
          itemIds.add(requirement.itemId);
        }
        for (final requirement in level.traderRequirements) {
          traderIds.add(requirement.traderId);
        }
      }
    }

    final itemNames = await loadRequirementItemNames(_database, itemIds);
    final traderNames = await _traderNames(traderIds);
    final stationNames = {
      for (final station in stations) station.id: station.name,
    };

    final resolved =
        [
          for (final station in stations)
            station.withNames(
              itemNames: itemNames,
              traderNames: traderNames,
              stationNames: stationNames,
            ),
        ]..sort((
          HideoutStationDefinition left,
          HideoutStationDefinition right,
        ) {
          final byName = left.name.toLowerCase().compareTo(
            right.name.toLowerCase(),
          );
          return byName != 0 ? byName : left.id.compareTo(right.id);
        });
    return resolved;
  }

  Future<Map<String, String>> _traderNames(Set<String> ids) async {
    if (ids.isEmpty) {
      return const {};
    }
    final variables = [for (final id in ids) Variable<String>(id)];
    final placeholders = List.filled(ids.length, '?').join(', ');
    final rows = await _database
        .customSelect(
          'SELECT id, name FROM traders WHERE id IN ($placeholders)',
          variables: variables,
        )
        .get();
    return {
      for (final row in rows) row.read<String>('id'): row.read<String>('name'),
    };
  }

  Map<String, Object?>? _decode(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, Object?>) {
        return decoded;
      }
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries) '${entry.key}': entry.value,
        };
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
