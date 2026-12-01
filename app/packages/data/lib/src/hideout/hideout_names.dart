import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// Resolves display names for item ids used by hideout and quest requirements.
///
/// Names live in two game-data tables: [Items] for catalog items and
/// [GameRecords] with `kind = 'questItem'` for quest-only items. The query is
/// bounded by [ids]; an id that is absent from both maps is reported by the UI
/// as its raw id rather than hidden.
Future<Map<String, String>> loadRequirementItemNames(
  AppDatabase database,
  Iterable<String> ids,
) async {
  final unique = ids.toSet();
  if (unique.isEmpty) {
    return const {};
  }

  final variables = [for (final id in unique) Variable<String>(id)];
  final placeholders = List.filled(unique.length, '?').join(', ');
  final names = <String, String>{};

  final itemRows = await database
      .customSelect(
        'SELECT id, name FROM items WHERE id IN ($placeholders)',
        variables: variables,
      )
      .get();
  for (final row in itemRows) {
    names[row.read<String>('id')] = row.read<String>('name');
  }

  final questRows = await database
      .customSelect(
        'SELECT id, '
        "CASE WHEN json_valid(payload) THEN json_extract(payload, '\$.name') "
        'END AS name '
        'FROM gameRecords '
        "WHERE kind = 'questItem' AND id IN ($placeholders)",
        variables: variables,
      )
      .get();
  for (final row in questRows) {
    final id = row.read<String>('id');
    final name = row.read<String?>('name');
    if (name != null && name.isNotEmpty) {
      names.putIfAbsent(id, () => name);
    }
  }

  return names;
}
