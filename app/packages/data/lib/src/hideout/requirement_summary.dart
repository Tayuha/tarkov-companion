import 'dart:convert';

import '../database/app_database.dart';
import '../quests/quest_repository.dart';
import 'hideout_models.dart';
import 'hideout_names.dart';

/// Where one required item count comes from.
enum RequirementSource {
  /// An unbuilt hideout level's `itemRequirements`.
  hideout,

  /// An objective of an active quest.
  quests;

  /// Uppercase chip label.
  String get label => this == hideout ? 'HIDEOUT' : 'QUESTS';
}

/// The source filter of the items-needed view.
enum RequirementFilter {
  all('All'),
  hideout('Hideout'),
  quests('Quests');

  const RequirementFilter(this.label);

  final String label;
}

/// Which quests contribute to the items-needed aggregation.
enum QuestRequirementScope {
  /// Available and in-progress quests; the default.
  active('Active quests'),

  /// Every quest that is not ignored, regardless of derived status.
  all('All quests');

  const QuestRequirementScope(this.label);

  final String label;
}

/// One item and the total count required by the selected sources.
final class RequiredItem {
  RequiredItem({
    required this.itemId,
    required this.name,
    required this.hideoutCount,
    required this.questCount,
    required Set<RequirementSource> sources,
  }) : sources = Set.unmodifiable(sources);

  final String itemId;
  final String name;

  /// Count required by unbuilt hideout levels.
  final int hideoutCount;

  /// Count required by quest objectives in the selected scope.
  final int questCount;

  /// Sources with a non-zero count.
  final Set<RequirementSource> sources;

  /// Total the selected filter asks for.
  ///
  /// When a filter hides one source, its count is not added.
  int countFor(RequirementFilter filter) => switch (filter) {
    RequirementFilter.all => hideoutCount + questCount,
    RequirementFilter.hideout => hideoutCount,
    RequirementFilter.quests => questCount,
  };

  /// Total across both sources.
  int get count => hideoutCount + questCount;

  @override
  String toString() => 'RequiredItem($itemId, $count, $sources)';
}

/// The items-needed result for one profile and filter.
final class RequirementSummary {
  RequirementSummary({
    required this.profileId,
    required this.filter,
    required this.questScope,
    required List<RequiredItem> items,
  }) : items = List.unmodifiable(items);

  /// Empty for a profile-less preview.
  final String profileId;
  final RequirementFilter filter;
  final QuestRequirementScope questScope;

  /// Items sorted by filtered count descending, then name, then id.
  final List<RequiredItem> items;

  bool get isEmpty => items.isEmpty;

  /// Total filtered count across every row.
  int get totalCount =>
      items.fold(0, (total, item) => total + item.countFor(filter));

  /// Number of distinct hideout item requirements before merging.
  int get rowCount => items.length;

  @override
  String toString() => 'RequirementSummary($profileId, ${items.length} items)';
}

/// Aggregates the item counts an active profile still needs.
///
/// ## Sources
///
/// * **Hideout** — every `itemRequirements` entry of every level that is not
///   built for the profile, multiplied by the requirement count. A built level
///   contributes nothing, whatever its position in the rail.
/// * **Quests** — objectives of the profile's quests in [QuestRequirementScope].
///   `giveItem`, `findItem`, `plantItem`, `sellItem` and `useItem` read
///   `itemIds[]`; `useItem` additionally reads `useAnyItemIds[]` because the
///   published bundle uses that field. `giveQuestItem`, `findQuestItem` and
///   `plantQuestItem` read `questItemId`. Each candidate id receives the
///   objective's required count, so a "use any of these" objective lists every
///   alternative (v1 has no inventory to choose from).
///
/// Ignored quests never contribute, matching the quest screen's rule that
/// ignoring removes a quest from derived segments and counts.
///
/// ## Names and sorting
///
/// Names resolve from `items`, then `gameRecords(kind = 'questItem')`. Rows are
/// sorted by the filtered count descending, then display name, then item id.
final class RequirementSummaryRepository {
  RequirementSummaryRepository(this._database, {QuestRepository? quests})
    : _quests = quests ?? QuestRepository(_database);

  final AppDatabase _database;
  final QuestRepository _quests;

  /// Aggregates requirements for [profileId].
  ///
  /// A `null` profile contributes hideout requirements from a completely
  /// unbuilt plan and no quest requirements, which is what a session without a
  /// profile can show.
  Future<RequirementSummary> summarize(
    String? profileId, {
    RequirementFilter filter = RequirementFilter.all,
    QuestRequirementScope questScope = QuestRequirementScope.active,
  }) async {
    final hideout = await _hideoutCounts(profileId);
    final questItems = profileId == null
        ? const <String, int>{}
        : await _questCounts(profileId, questScope);

    final ids = {...hideout.keys, ...questItems.keys};
    final names = await loadRequirementItemNames(_database, ids);

    final items = <RequiredItem>[];
    for (final id in ids) {
      final hideoutCount = hideout[id] ?? 0;
      final questCount = questItems[id] ?? 0;
      final sources = <RequirementSource>{
        if (hideoutCount > 0) RequirementSource.hideout,
        if (questCount > 0) RequirementSource.quests,
      };
      if (sources.isEmpty) {
        continue;
      }
      final item = RequiredItem(
        itemId: id,
        name: names[id] ?? id,
        hideoutCount: hideoutCount,
        questCount: questCount,
        sources: sources,
      );
      if (item.countFor(filter) <= 0) {
        continue;
      }
      items.add(item);
    }

    items.sort((RequiredItem left, RequiredItem right) {
      final byCount = right.countFor(filter).compareTo(left.countFor(filter));
      if (byCount != 0) return byCount;
      final byName = left.name.toLowerCase().compareTo(
        right.name.toLowerCase(),
      );
      return byName != 0 ? byName : left.itemId.compareTo(right.itemId);
    });

    return RequirementSummary(
      profileId: profileId ?? '',
      filter: filter,
      questScope: questScope,
      items: items,
    );
  }

  Future<Map<String, int>> _hideoutCounts(String? profileId) async {
    final built = <String, Set<int>>{};
    if (profileId != null) {
      final rows = await (_database.select(
        _database.hideoutLevels,
      )..where((row) => row.profileId.equals(profileId))).get();
      for (final row in rows) {
        (built[row.stationId] ??= <int>{}).add(row.level);
      }
    }

    final counts = <String, int>{};
    final rows = await _database.select(_database.hideoutStations).get();
    for (final row in rows) {
      final station = HideoutStationDefinition.tryParse(_decode(row.payload));
      if (station == null) {
        continue;
      }
      final builtHere = built[station.id] ?? const <int>{};
      for (final level in station.levels) {
        if (builtHere.contains(level.level)) {
          continue;
        }
        for (final requirement in level.itemRequirements) {
          if (requirement.count <= 0) {
            continue;
          }
          counts.update(
            requirement.itemId,
            (count) => count + requirement.count,
            ifAbsent: () => requirement.count,
          );
        }
      }
    }
    return counts;
  }

  Future<Map<String, int>> _questCounts(
    String profileId,
    QuestRequirementScope scope,
  ) async {
    final statuses = await _quests.statuses(profileId);
    final counts = <String, int>{};
    for (final status in statuses) {
      if (status.ignored) {
        continue;
      }
      if (scope == QuestRequirementScope.active &&
          !status.availability.isAvailable &&
          !status.availability.isInProgress) {
        continue;
      }
      for (final progress in status.objectives) {
        final objective = progress.objective;
        if (objective.requiredCount <= 0) {
          continue;
        }
        final ids = <String>{};
        if (_itemObjectiveTypes.contains(objective.type)) {
          ids.addAll(objective.itemIds);
          ids.addAll(_strings(objective.payload['useAnyItemIds']));
        } else if (_questItemObjectiveTypes.contains(objective.type)) {
          final questItemId = objective.questItemId;
          if (questItemId != null && questItemId.isNotEmpty) {
            ids.add(questItemId);
          }
        }
        for (final id in ids) {
          if (id.isEmpty) {
            continue;
          }
          counts.update(
            id,
            (count) => count + objective.requiredCount,
            ifAbsent: () => objective.requiredCount,
          );
        }
      }
    }
    return counts;
  }

  static const Set<String> _itemObjectiveTypes = {
    'giveItem',
    'findItem',
    'plantItem',
    'sellItem',
    'useItem',
  };

  static const Set<String> _questItemObjectiveTypes = {
    'giveQuestItem',
    'findQuestItem',
    'plantQuestItem',
  };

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

  List<String> _strings(Object? value) {
    if (value is! List) {
      return const [];
    }
    return [
      for (final entry in value)
        if (entry is String && entry.isNotEmpty) entry,
    ];
  }
}
