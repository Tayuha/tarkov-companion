// The owned HTTP client stays private; a named initializing formal would leak
// it through the generated parameter name.
// ignore_for_file: prefer_initializing_formals

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// Fetches basemap bytes.
///
/// Production wraps [AllowlistedHttpClient], so the only host reachable is
/// `assets.tarkov.dev` from the documented allowlist. Widget tests inject a
/// fake so no socket is ever opened.
abstract interface class MapBasemapFetcher {
  Future<Uint8List> fetch(Uri uri);
}

/// The production fetcher: the allowlisted client and nothing else.
final class AllowlistedMapBasemapFetcher implements MapBasemapFetcher {
  const AllowlistedMapBasemapFetcher(this._client);

  final AllowlistedHttpClient _client;

  @override
  Future<Uint8List> fetch(Uri uri) => _client.getBytes(uri);
}

/// Loads the bytes for one tile or vector basemap.
///
/// The plot only ever asks for what it is about to draw, so a long map never
/// fetches off-screen tiles. A `null` result means "unavailable": the plot keeps
/// its grid rather than failing.
abstract interface class MapBasemapTileSource {
  /// Tile `(x, y)` at native [zoom], or `null` when it cannot be loaded.
  Future<Uint8List?> tile(MapConfig config, int zoom, int x, int y);

  /// The preprocessed vector basemap for [config], or `null` when unavailable.
  Future<Uint8List?> svg(MapConfig config);
}

/// A basemap source that never loads anything.
///
/// Used when no configuration matched the selected map, so the schematic plot
/// is the only layer and no cache directory is touched.
final class NullMapBasemapTileSource implements MapBasemapTileSource {
  const NullMapBasemapTileSource();

  @override
  Future<Uint8List?> tile(MapConfig config, int zoom, int x, int y) async =>
      null;

  @override
  Future<Uint8List?> svg(MapConfig config) async => null;
}

/// A bounded, disk-backed cache for map tiles and vector basemaps.
///
/// Layout matches the map configuration:
///
/// ```
/// <data>/cache/map-tiles/<normalizedName>/<z>/<x>/<y>.png
/// <data>/cache/map-tiles/<normalizedName>/basemap.svg
/// ```
///
/// A disk hit is served without calling [fetcher], which is the offline path.
/// After a write the cache evicts least-recently-used files until the directory
/// is at or below [maxBytes]. Reads touch the file's modification time, the LRU
/// signal. Failures never throw: a malformed URL, a transport error or an I/O
/// error is a miss.
final class MapBasemapCache implements MapBasemapTileSource {
  MapBasemapCache({
    required this.directory,
    required this.fetcher,
    this.maxBytes = defaultMaxBytes,
    DateTime Function()? clock,
  }) : assert(maxBytes > 0),
       _clock = clock ?? DateTime.now;

  /// Default disk budget: 128 MiB, several thousand tiles.
  static const int defaultMaxBytes = 128 * 1024 * 1024;

  /// The `map-tiles` root. Per-map subdirectories are created lazily.
  final Directory directory;

  final MapBasemapFetcher fetcher;

  /// Maximum total size of cached files. Eviction runs after every write.
  final int maxBytes;

  final DateTime Function() _clock;
  int _touchSequence = 0;

  /// Cached size, computed once and maintained on write.
  int? _knownBytes;

  @override
  Future<Uint8List?> tile(MapConfig config, int zoom, int x, int y) async {
    if (zoom < config.minZoom || zoom > config.maxZoom) {
      return null;
    }
    final range = config.projection.tileRangeAt(zoom);
    if (!range.contains(x, y)) {
      return null;
    }
    final url = config.tileUrl(zoom, x, y);
    if (url == null) {
      return null;
    }
    final file = _file(config, '$zoom/$x/$y.png');
    return _load(url, file);
  }

  @override
  Future<Uint8List?> svg(MapConfig config) async {
    final url = config.svgPath;
    if (url == null || url.isEmpty) {
      return null;
    }
    return _load(url, _file(config, 'basemap.svg'));
  }

  /// Number of cached files.
  Future<int> fileCount() async {
    if (!directory.existsSync()) {
      return 0;
    }
    try {
      return directory
          .listSync(recursive: true)
          .whereType<File>()
          .where(_isCacheFile)
          .length;
    } on FileSystemException {
      return 0;
    }
  }

  /// Total size of the cached files, in bytes.
  Future<int> diskBytes() async {
    if (!directory.existsSync()) {
      return 0;
    }
    try {
      return _scanBytes();
    } on FileSystemException {
      return 0;
    }
  }

  Future<Uint8List?> _load(String url, File file) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      return null;
    }
    try {
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          await _touch(file);
          return bytes;
        }
        await _delete(file);
      }
    } on FileSystemException {
      // A broken cache file is a miss.
    }

    try {
      final bytes = await fetcher.fetch(uri);
      if (bytes.isEmpty) {
        return null;
      }
      await _write(file, bytes);
      return bytes;
    } on Object {
      return null;
    }
  }

  File _file(MapConfig config, String relative) => File(
    '${directory.path}/${_safeSegment(config.normalizedName)}/$relative',
  );

  Future<void> _write(File file, Uint8List bytes) async {
    try {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      if (_knownBytes != null) {
        _knownBytes = _knownBytes! + bytes.length;
      }
      await _touch(file);
      await _evictIfNeeded(keep: file);
    } on FileSystemException {
      // A read-only cache still lets the current frame render.
    }
  }

  Future<void> _touch(File file) async {
    _touchSequence++;
    try {
      await file.setLastModified(
        _clock().add(Duration(microseconds: _touchSequence)),
      );
    } on FileSystemException {
      // Timestamp updates are best-effort; a failure only affects LRU order.
    }
  }

  Future<void> _delete(File file) async {
    try {
      final length = await file.length();
      await file.delete();
      if (_knownBytes != null) {
        _knownBytes = math.max(0, _knownBytes! - length);
      }
    } on FileSystemException {
      // Already gone.
    }
  }

  Future<void> _evictIfNeeded({required File keep}) async {
    _knownBytes ??= _scanBytes();
    if (_knownBytes! <= maxBytes) {
      return;
    }
    final files = <File>[];
    if (!directory.existsSync()) {
      _knownBytes = 0;
      return;
    }
    try {
      files.addAll(
        directory
            .listSync(recursive: true)
            .whereType<File>()
            .where(_isCacheFile),
      );
    } on FileSystemException {
      return;
    }
    final sizes = <File, int>{};
    var total = 0;
    for (final file in files) {
      try {
        final size = file.lengthSync();
        sizes[file] = size;
        total += size;
      } on FileSystemException {
        // Vanished concurrently.
      }
    }
    files.sort((a, b) {
      final byTime = _lastModified(a).compareTo(_lastModified(b));
      return byTime != 0 ? byTime : a.path.compareTo(b.path);
    });
    for (final file in files) {
      if (total <= maxBytes) {
        break;
      }
      if (file.path == keep.path) {
        continue;
      }
      final size = sizes[file] ?? 0;
      try {
        await file.delete();
        total -= size;
      } on FileSystemException {
        // Another process may have removed it already.
      }
    }
    if (total > maxBytes) {
      // A single file larger than the budget cannot be retained; the caller
      // already has its bytes, so the current frame still renders.
      try {
        await keep.delete();
        total -= sizes[keep] ?? 0;
      } on FileSystemException {
        // Best-effort.
      }
    }
    _knownBytes = math.max(0, total);
  }

  int _scanBytes() {
    var total = 0;
    for (final file in directory.listSync(recursive: true).whereType<File>()) {
      if (!_isCacheFile(file)) {
        continue;
      }
      try {
        total += file.lengthSync();
      } on FileSystemException {
        // Ignore a vanishing file.
      }
    }
    return total;
  }

  static bool _isCacheFile(File file) {
    final path = file.path.toLowerCase();
    return path.endsWith('.png') || path.endsWith('.svg');
  }

  static DateTime _lastModified(File file) {
    try {
      return file.lastModifiedSync();
    } on FileSystemException {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  static String _safeSegment(String value) =>
      value.replaceAll(RegExp(r'[^a-z0-9._-]+'), '-');
}

/// The basemap configuration and byte source for one map screen.
final class MapBasemap {
  // The client is owned state, not part of the public bundle API.
  MapBasemap._({
    required this.configs,
    required this.tiles,
    AllowlistedHttpClient? client,
  }) : _client = client;

  /// Bundled configurations plus a cache-backed tile source.
  MapBasemap({required this.configs, required this.tiles}) : _client = null;

  /// Reads `assets/map-config.json` and builds the production cache.
  ///
  /// Returns `null` when the asset is missing or unreadable, in which case the
  /// Maps destination keeps its schematic plot. The caller owns the returned
  /// instance and should [dispose] it.
  static Future<MapBasemap?> loadDefault({
    AssetBundle? bundle,
    Directory? directory,
    MapBasemapFetcher? fetcher,
  }) async {
    MapConfigCatalog configs;
    try {
      // A fresh bundle per call avoids `rootBundle`'s shared string cache: a
      // future completed in one test zone must not be awaited in another.
      final assetBundle = bundle ?? PlatformAssetBundle();
      final data = await assetBundle.load('assets/map-config.json');
      final text = utf8.decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      configs = MapConfigCatalog.fromJson(jsonDecode(text));
    } on Object {
      return null;
    }
    if (configs.isEmpty) {
      return null;
    }
    final client = fetcher == null ? AllowlistedHttpClient() : null;
    return MapBasemap._(
      configs: configs,
      tiles: MapBasemapCache(
        directory: directory ?? defaultMapTileCacheDirectory(),
        fetcher: fetcher ?? AllowlistedMapBasemapFetcher(client!),
      ),
      client: client,
    );
  }

  final MapConfigCatalog configs;
  final MapBasemapTileSource tiles;
  final AllowlistedHttpClient? _client;

  /// Resolves the configuration for a map summary, or `null` for the
  /// schematic fallback.
  MapConfig? configFor(MapSummary summary) => configs.findFor(summary);

  /// Closes the HTTP client owned by [loadDefault].
  void dispose() {
    _client?.close();
  }
}

/// The per-user `map-tiles` cache directory.
///
/// Mirrors `AppPaths` in the app shell without importing it, so the map feature
/// stays independent of the shell:
///
/// ```
/// $XDG_DATA_HOME/tarkov_companion/cache/map-tiles      (when set)
/// $HOME/.local/share/tarkov_companion/cache/map-tiles  (otherwise)
/// ```
///
/// [environment] exists for tests; production omits it.
Directory defaultMapTileCacheDirectory({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final xdg = env['XDG_DATA_HOME']?.trim();
  final String base;
  if (xdg != null && xdg.isNotEmpty) {
    base = xdg;
  } else {
    final home = env['HOME']?.trim();
    base = (home == null || home.isEmpty)
        ? Directory.systemTemp.path
        : '$home/.local/share';
  }
  final separator = Platform.pathSeparator;
  return Directory(
    [base, 'tarkov_companion', 'cache', 'map-tiles'].join(separator),
  );
}
