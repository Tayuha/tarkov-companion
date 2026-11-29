import 'dart:collection';

import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// Completed ending steps for one profile, grouped by ending.
final class EndingProgressSnapshot {
  EndingProgressSnapshot({
    required this.profileId,
    required Map<String, Set<String>> completed,
  }) : _completed = UnmodifiableMapView({
         for (final entry in completed.entries)
           entry.key: UnmodifiableSetView(entry.value.toSet()),
       });

  /// The profile these rows belong to.
  final String profileId;

  final Map<String, Set<String>> _completed;

  /// Completed step ids for [endingId]; empty when nothing is recorded.
  Set<String> forEnding(String endingId) =>
      _completed[endingId] ?? const <String>{};

  /// Number of completed steps for [endingId].
  int completedFor(String endingId) => forEnding(endingId).length;

  /// Whether the profile has no recorded ending step at all.
  bool get isEmpty => _completed.isEmpty;

  /// Total recorded rows across every path.
  int get total => _completed.values.fold(0, (sum, set) => sum + set.length);

  @override
  String toString() =>
      'EndingProgressSnapshot($profileId, $total completed steps)';
}

/// Reads and writes manual ending-step progress for one profile.
///
/// Only completed steps are stored. Turning a step off deletes its row, so the
/// table cannot drift into a "done = false" graveyard, and the primary key
/// `(profileId, endingId, stepId)` makes writes idempotent. Deleting the
/// profile cascades through the declared foreign key.
final class EndingProgressRepository {
  EndingProgressRepository(this._database, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _database;
  final DateTime Function() _clock;

  /// Every recorded step for [profileId], grouped by ending id.
  Future<EndingProgressSnapshot> snapshot(String profileId) async {
    _checkProfile(profileId);
    final rows = await (_database.select(
      _database.endingProgress,
    )..where((row) => row.profileId.equals(profileId))).get();

    final completed = <String, Set<String>>{};
    for (final row in rows) {
      (completed[row.endingId] ??= <String>{}).add(row.stepId);
    }
    return EndingProgressSnapshot(profileId: profileId, completed: completed);
  }

  /// Completed step ids for one ending and profile.
  Future<Set<String>> completedStepIds(
    String profileId,
    String endingId,
  ) async {
    _checkProfile(profileId);
    _checkId(endingId, 'endingId');
    final rows =
        await (_database.select(_database.endingProgress)..where(
              (row) =>
                  row.profileId.equals(profileId) &
                  row.endingId.equals(endingId),
            ))
            .get();
    return {for (final row in rows) row.stepId};
  }

  /// Whether one step is recorded as completed.
  Future<bool> isDone({
    required String profileId,
    required String endingId,
    required String stepId,
  }) async {
    final row = await _find(profileId, endingId, stepId);
    return row != null;
  }

  /// Flips one step and returns its new completed state.
  ///
  /// The read and the write share one transaction, so two quick activations
  /// cannot both observe "off" and both insert.
  Future<bool> toggle({
    required String profileId,
    required String endingId,
    required String stepId,
  }) async {
    _checkProfile(profileId);
    _checkId(endingId, 'endingId');
    _checkId(stepId, 'stepId');

    return _database.transaction(() async {
      final existing = await _find(profileId, endingId, stepId);
      if (existing != null) {
        await (_database.delete(_database.endingProgress)..where(
              (row) =>
                  row.profileId.equals(profileId) &
                  row.endingId.equals(endingId) &
                  row.stepId.equals(stepId),
            ))
            .go();
        return false;
      }
      await _database
          .into(_database.endingProgress)
          .insert(
            EndingProgressCompanion.insert(
              profileId: profileId,
              endingId: endingId,
              stepId: stepId,
              done: const Value(true),
              updatedAt: _clock(),
            ),
          );
      return true;
    });
  }

  /// Sets one step explicitly. Turning it off deletes the row.
  Future<void> setDone({
    required String profileId,
    required String endingId,
    required String stepId,
    required bool done,
  }) async {
    _checkProfile(profileId);
    _checkId(endingId, 'endingId');
    _checkId(stepId, 'stepId');

    await _database.transaction(() async {
      if (!done) {
        await (_database.delete(_database.endingProgress)..where(
              (row) =>
                  row.profileId.equals(profileId) &
                  row.endingId.equals(endingId) &
                  row.stepId.equals(stepId),
            ))
            .go();
        return;
      }
      await _database
          .into(_database.endingProgress)
          .insertOnConflictUpdate(
            EndingProgressCompanion.insert(
              profileId: profileId,
              endingId: endingId,
              stepId: stepId,
              done: const Value(true),
              updatedAt: _clock(),
            ),
          );
    });
  }

  /// Clears one path for [profileId] and returns the number of rows removed.
  Future<int> resetEnding(String profileId, String endingId) async {
    _checkProfile(profileId);
    _checkId(endingId, 'endingId');
    return (_database.delete(_database.endingProgress)..where(
          (row) =>
              row.profileId.equals(profileId) & row.endingId.equals(endingId),
        ))
        .go();
  }

  /// Clears every ending row for [profileId] and returns the row count.
  Future<int> resetProfile(String profileId) async {
    _checkProfile(profileId);
    return (_database.delete(
      _database.endingProgress,
    )..where((row) => row.profileId.equals(profileId))).go();
  }

  Future<EndingProgressEntry?> _find(
    String profileId,
    String endingId,
    String stepId,
  ) {
    return (_database.select(_database.endingProgress)..where(
          (row) =>
              row.profileId.equals(profileId) &
              row.endingId.equals(endingId) &
              row.stepId.equals(stepId),
        ))
        .getSingleOrNull();
  }

  void _checkProfile(String profileId) {
    if (profileId.trim().isEmpty) {
      throw ArgumentError.value(profileId, 'profileId', 'must not be empty');
    }
  }

  void _checkId(String value, String name) {
    if (value.trim().isEmpty) {
      throw ArgumentError.value(value, name, 'must not be empty');
    }
  }
}
