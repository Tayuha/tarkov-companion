import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'map_models.dart';

/// Read access to the applied `maps` dataset.
///
/// The repository only reads the local database: map payloads are already in
/// the bundle, so opening a map never performs network or file I/O. A decoded
/// [MapDetail] is cached per map id; a dataset replacement starts a new app
/// session, so the cache has no invalidation problem inside one session.
///
/// The reader is deliberately tolerant. A row with a malformed payload yields
/// `null` from [findById] instead of throwing, which lets the map tab show its
/// empty state rather than failing the whole screen.
final class MapRepository {
  MapRepository(this._database);

  final AppDatabase _database;

  /// Decoded maps, keyed by map id.
  final Map<String, MapDetail> _cache = <String, MapDetail>{};

  /// Every applied map, ordered by the bundle's folded name key.
  Future<List<MapSummary>> listMaps() async {
    final rows = await (_database.select(
      _database.maps,
    )..orderBy([(row) => OrderingTerm.asc(row.normalizedName)])).get();
    return List.unmodifiable([
      for (final row in rows)
        MapSummary(
          id: row.id,
          name: row.name,
          normalizedName: row.normalizedName,
        ),
    ]);
  }

  /// Loads one map by upstream id.
  Future<MapDetail?> findById(String id) async {
    final cached = _cache[id];
    if (cached != null) {
      return cached;
    }
    final row = await (_database.select(
      _database.maps,
    )..where((table) => table.id.equals(id))).getSingleOrNull();
    if (row == null) {
      return null;
    }
    return _cache[id] = await _decode(row);
  }

  /// Loads one map by display name, folded name key or id.
  ///
  /// The match is case-insensitive and tries the exact id first, then the
  /// stored `normalizedName`, then the display name. This is the lookup the
  /// map picker uses when a caller only has a label.
  Future<MapDetail?> findByName(String name) async {
    final wanted = name.trim();
    if (wanted.isEmpty) {
      return null;
    }
    final folded = wanted.toLowerCase();
    final normalised = folded
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final row = await _database
        .customSelect(
          'SELECT id, name, normalizedName, payload FROM maps '
          'WHERE id = ?1 OR normalizedName = ?2 OR '
          'lower(name) = ?3 OR normalizedName = ?4 '
          'LIMIT 1',
          variables: [
            Variable<String>(wanted),
            Variable<String>(normalised),
            Variable<String>(folded),
            Variable<String>(folded),
          ],
          readsFrom: {_database.maps},
        )
        .getSingleOrNull();
    if (row == null) {
      return null;
    }
    final id = row.read<String>('id');
    final cached = _cache[id];
    if (cached != null) {
      return cached;
    }
    return _cache[id] = await _decodeRow(
      TarkovMap(
        id: id,
        name: row.read<String>('name'),
        normalizedName: row.read<String>('normalizedName'),
        payload: row.read<String>('payload'),
      ),
    );
  }

  /// Loads a map by id when [id] is supplied, otherwise by [name].
  Future<MapDetail?> find({String? id, String? name}) {
    if (id != null && id.isNotEmpty) {
      return findById(id);
    }
    if (name != null && name.isNotEmpty) {
      return findByName(name);
    }
    return Future<MapDetail?>.value();
  }

  /// Drops the decoded-map cache.
  ///
  /// Production never needs this inside a session; tests use it after seeding
  /// a new fixture into the same database.
  void clearCache() => _cache.clear();

  Future<MapDetail> _decode(TarkovMap row) async {
    final lootLabels = await _labels('lootContainer');
    final mobLabels = await _labels('mob');
    return _decodeRow(row, lootLabels: lootLabels, mobLabels: mobLabels);
  }

  Future<MapDetail> _decodeRow(
    TarkovMap row, {
    Map<String, String>? lootLabels,
    Map<String, String>? mobLabels,
  }) async {
    final loot = lootLabels ?? await _labels('lootContainer');
    final mobs = mobLabels ?? await _labels('mob');
    final payload = _decodePayload(row.payload);
    return decodeMapDetail(
      summary: MapSummary(
        id: row.id,
        name: row.name,
        normalizedName: row.normalizedName,
      ),
      payload: payload,
      lootLabels: loot,
      mobLabels: mobs,
    );
  }

  /// Display labels for one auxiliary `gameRecords` kind.
  Future<Map<String, String>> _labels(String kind) async {
    final rows = await _database
        .customSelect(
          'SELECT id, payload FROM gameRecords WHERE kind = ?',
          variables: [Variable<String>(kind)],
          readsFrom: {_database.gameRecords},
        )
        .get();
    final labels = <String, String>{};
    for (final row in rows) {
      final payload = _decodePayload(row.read<String>('payload'));
      final name = payload['name'];
      if (name is String && name.isNotEmpty) {
        labels[row.read<String>('id')] = name;
      }
    }
    return labels;
  }

  Map<Object?, Object?> _decodePayload(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, Object?>) {
        return decoded;
      }
      if (decoded is Map<Object?, Object?>) {
        return decoded;
      }
    } on FormatException {
      // Fall through to the empty payload.
    }
    return const <Object?, Object?>{};
  }
}
