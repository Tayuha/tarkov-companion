/// Official basemap configuration and its coordinate projection.
///
/// The configuration mirrors the `interactive` map entry published by
/// [tarkov.dev](https://tarkov.dev) (`src/data/maps.json` in
/// `the-hideout/tarkov-dev`, MIT). The app ships the trimmed JSON in
/// `app/assets/map-config.json` and this library turns it into typed values; no
/// game artwork is bundled here.
///
/// The projection is the one tarkov.dev configures on a Leaflet `CRS.Simple`
/// map:
///
/// * a game point is `(x, z)` and becomes `LatLng(lat: z, lng: x)`;
/// * the game axes rotate by `coordinateRotation` degrees;
/// * `LonLat` projects the rotated point to `(lng, lat)`;
/// * the affine `transform` `[a, b, c, d]` maps that point at zoom `z` to
///   `(2^z * (a * px + b), 2^z * (-c * py + d))`.
///
/// This file defines **map space**: the zoom-0 result of that affine transform.
/// It is the single coordinate system shared by the basemap tiles, the marker
/// layers and the task pins. Keeping it here means the feature layer never
/// maintains a second set of coordinates.
library;

import 'dart:math' as math;

import 'map_geometry.dart';
import 'map_models.dart';

/// One zoom level's tile index.
final class MapTileIndex {
  const MapTileIndex({required this.x, required this.y});

  final int x;
  final int y;

  @override
  bool operator ==(Object other) =>
      other is MapTileIndex && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'MapTileIndex($x, $y)';
}

/// Inclusive tile-index rectangle at one zoom level.
final class MapTileRange {
  const MapTileRange({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  });

  final int minX;
  final int minY;
  final int maxX;
  final int maxY;

  bool get isEmpty => minX > maxX || minY > maxY;

  bool contains(int x, int y) =>
      !isEmpty && x >= minX && x <= maxX && y >= minY && y <= maxY;

  bool containsIndex(MapTileIndex index) => contains(index.x, index.y);

  @override
  String toString() => 'MapTileRange(x: $minX..$maxX, y: $minY..$maxY)';
}

/// One optional floor/overlay of a map configuration.
///
/// The shipped config keeps only the main `interactive` entry, so floors are
/// not selectable yet. The type exists so a later floor switcher can read the
/// upstream `layers` array without another data migration. See
/// `docs/maps.md` ("Floors").
final class MapConfigFloor {
  const MapConfigFloor({
    required this.name,
    required this.svgLayer,
    required this.tilePath,
    required this.minZoom,
    required this.maxZoom,
    required this.visible,
  });

  final String name;
  final String? svgLayer;
  final String? tilePath;
  final int? minZoom;
  final int? maxZoom;
  final bool visible;
}

/// The official basemap description for one map group.
final class MapConfig {
  MapConfig({
    required this.normalizedName,
    this.altNames = const [],
    this.tilePath,
    this.svgPath,
    this.svgLayer,
    this.svgBounds,
    required this.transform,
    this.coordinateRotation = 0,
    required this.bounds,
    this.minZoom = 0,
    this.maxZoom = 18,
    this.tileSize = 256,
    this.author,
    this.authorLink,
    this.floors = const [],
  }) {
    projection = MapProjection._(this);
  }

  /// Parses one entry from `app/assets/map-config.json`.
  ///
  /// Missing optional values fall back to neutral defaults. A malformed
  /// transform or bounds yields `null`, because without them no coordinate can
  /// be placed on the basemap.
  static MapConfig? fromJson(Object? value) {
    if (value is! Map<Object?, Object?>) {
      return null;
    }
    final name = _string(value['normalizedName']);
    if (name == null) {
      return null;
    }
    final transform = _doubles(value['transform']);
    if (transform.length != 4) {
      return null;
    }
    final bounds = _bounds(value['bounds']);
    if (bounds == null) {
      return null;
    }
    final svgBounds = _bounds(value['svgBounds']);
    return MapConfig(
      normalizedName: name,
      altNames: _strings(value['altNames']),
      tilePath: _string(value['tilePath']),
      svgPath: _string(value['svgPath']),
      svgLayer: _string(value['svgLayer']),
      svgBounds: svgBounds,
      transform: transform,
      coordinateRotation: _double(value['coordinateRotation']) ?? 0,
      bounds: bounds,
      minZoom: _int(value['minZoom']) ?? 0,
      maxZoom: _int(value['maxZoom']) ?? 18,
      tileSize: _int(value['tileSize']) ?? 256,
      author: _string(value['author']),
      authorLink: _string(value['authorLink']),
      floors: [
        for (final entry in _list(value['layers']))
          if (entry is Map<Object?, Object?>)
            MapConfigFloor(
              name: _string(entry['name']) ?? 'Layer',
              svgLayer: _string(entry['svgLayer']),
              tilePath: _string(entry['tilePath']),
              minZoom: _int(entry['minZoom']),
              maxZoom: _int(entry['maxZoom']),
              visible: entry['show'] == true,
            ),
      ],
    );
  }

  /// Folded name that matches `maps.normalizedName`, e.g. `customs`.
  final String normalizedName;

  /// Additional folded names that reuse this configuration, e.g.
  /// `night-factory` for `factory`.
  final List<String> altNames;

  /// Tile URL template with `{z}`, `{x}` and `{y}` placeholders.
  final String? tilePath;

  /// Vector basemap URL, used only when [tilePath] is absent.
  final String? svgPath;

  /// Top-level `<g>` id to keep in [svgPath]; other groups are dropped.
  final String? svgLayer;

  /// Bounds of the SVG overlay in game coordinates; [bounds] when absent.
  final MapBounds? svgBounds;

  /// Leaflet transformation coefficients `[a, b, c, d]`.
  final List<double> transform;

  /// Degrees the world axes rotate before the affine transform.
  final double coordinateRotation;

  /// The map's game-coordinate rectangle.
  final MapBounds bounds;

  /// Native tile zoom range.
  final int minZoom;
  final int maxZoom;

  /// Native tile edge length in pixels.
  final int tileSize;

  final String? author;
  final String? authorLink;

  /// Optional floors parsed from the upstream `layers` array.
  final List<MapConfigFloor> floors;

  /// The projection shared with the plot and the tile lookup.
  late final MapProjection projection;

  /// Whether this configuration can draw a tile basemap.
  bool get hasTiles => tilePath != null && tilePath!.isNotEmpty;

  /// Whether this configuration can draw a vector basemap.
  bool get hasSvg => svgPath != null && svgPath!.isNotEmpty;

  /// Whether this configuration can draw any basemap at all.
  bool get hasBasemap => hasTiles || hasSvg;

  /// The game-coordinate rectangle the SVG overlay covers.
  MapBounds get svgBoundsInGame => svgBounds ?? bounds;

  /// Tile URL for one index, or `null` when this map has no tile layer.
  String? tileUrl(int zoom, int x, int y) {
    final template = tilePath;
    if (template == null || template.isEmpty) {
      return null;
    }
    return template
        .replaceAll('{z}', '$zoom')
        .replaceAll('{x}', '$x')
        .replaceAll('{y}', '$y');
  }

  @override
  String toString() =>
      'MapConfig($normalizedName, tiles: $hasTiles, svg: $hasSvg)';
}

/// Lookup over the bundled configurations.
final class MapConfigCatalog {
  MapConfigCatalog({required List<MapConfig> configs})
    : configs = List.unmodifiable(configs),
      _byName = {
        for (final config in configs) ...{
          config.normalizedName.toLowerCase(): config,
          for (final alt in config.altNames) alt.toLowerCase(): config,
        },
      };

  /// Parses a decoded JSON list. Malformed entries are skipped.
  factory MapConfigCatalog.fromJson(Object? value) {
    final entries = _list(value);
    return MapConfigCatalog(
      configs: [for (final entry in entries) ?MapConfig.fromJson(entry)],
    );
  }

  /// An empty catalog, used when the asset cannot be read.
  static final MapConfigCatalog empty = MapConfigCatalog(configs: const []);

  final List<MapConfig> configs;
  final Map<String, MapConfig> _byName;

  bool get isEmpty => configs.isEmpty;
  bool get isNotEmpty => configs.isNotEmpty;

  /// Finds the configuration for a `maps.normalizedName` value.
  ///
  /// [normalizedName] is compared case-insensitively against the primary name
  /// and every alternate name, so `night-factory` and `infected-factory` reuse
  /// the `factory` entry.
  MapConfig? find(String normalizedName) {
    final key = normalizedName.trim().toLowerCase();
    if (key.isEmpty) {
      return null;
    }
    return _byName[key];
  }

  /// Finds the configuration for a decoded [MapSummary].
  MapConfig? findFor(MapSummary summary) => find(summary.normalizedName);

  @override
  String toString() => 'MapConfigCatalog(${configs.length} maps)';
}

/// The affine projection of one map.
///
/// Map space is the zoom-0 output of the Leaflet transformation: `x` runs
/// right and `y` (carried in [MapVector3.z] to reuse the world vector type)
/// runs down. Every basemap and every marker uses this space.
final class MapProjection {
  MapProjection._(this.config);

  final MapConfig config;

  double get _a => config.transform[0];
  double get _b => config.transform[1];
  double get _c => -config.transform[2];
  double get _d => config.transform[3];

  /// Pixels per map unit at [zoom] (`2^zoom`).
  double scaleAtZoom(int zoom) => math.pow(2, zoom).toDouble();

  /// Projects a game point into map space.
  MapVector3 project(MapVector3 point) {
    final radians = config.coordinateRotation * math.pi / 180;
    final cos = _cos(radians);
    final sin = _sin(radians);
    final x = point.x;
    final y = point.z;
    final rx = x * cos - y * sin;
    final ry = x * sin + y * cos;
    return MapVector3(x: _a * rx + _b, y: 0, z: _c * ry + _d);
  }

  /// Maps a map-space point back into the game coordinate system.
  MapVector3 unproject(MapVector3 point) {
    final mx = (point.x - _b) / _a;
    final my = (point.z - _d) / _c;
    final radians = -config.coordinateRotation * math.pi / 180;
    final cos = _cos(radians);
    final sin = _sin(radians);
    final x = mx * cos - my * sin;
    final z = mx * sin + my * cos;
    return MapVector3(x: x, y: 0, z: z);
  }

  /// The map-space rectangle covered by [config.bounds].
  MapBounds get bounds => _projectBounds(config.bounds);

  /// The map-space rectangle covered by the SVG overlay.
  MapBounds get svgBounds => _projectBounds(config.svgBoundsInGame);

  /// Pixel position of a game point at a native tile [zoom].
  MapVector3 pixelAt(MapVector3 gamePoint, int zoom) {
    final projected = project(gamePoint);
    final scale = scaleAtZoom(zoom);
    return MapVector3(x: projected.x * scale, y: 0, z: projected.z * scale);
  }

  /// Tile containing a game point at [zoom].
  MapTileIndex tileIndexAt(MapVector3 gamePoint, int zoom) {
    final pixel = pixelAt(gamePoint, zoom);
    final size = config.tileSize;
    return MapTileIndex(
      x: (pixel.x / size).floor(),
      y: (pixel.z / size).floor(),
    );
  }

  /// Native tile zoom whose pixels are at least as dense as [pixelsPerMapUnit].
  ///
  /// The result is clamped to [MapConfig.minZoom]..[MapConfig.maxZoom], so a
  /// deep plot zoom reuses the sharpest available tiles instead of requesting
  /// levels the source does not publish.
  int nativeZoomFor(double pixelsPerMapUnit) {
    if (!pixelsPerMapUnit.isFinite || pixelsPerMapUnit <= 0) {
      return config.minZoom;
    }
    final wanted = (math.log(pixelsPerMapUnit) / math.ln2).ceil();
    return wanted.clamp(config.minZoom, config.maxZoom);
  }

  /// Tile indices that intersect the configured bounds at [zoom].
  MapTileRange tileRangeAt(int zoom) {
    final rectangle = bounds;
    if (rectangle.isEmpty) {
      return const MapTileRange(minX: 0, minY: 0, maxX: -1, maxY: -1);
    }
    final scale = scaleAtZoom(zoom);
    final size = config.tileSize;
    return MapTileRange(
      minX: (rectangle.minX * scale / size).floor(),
      minY: (rectangle.minZ * scale / size).floor(),
      maxX: (rectangle.maxX * scale / size).floor(),
      maxY: (rectangle.maxZ * scale / size).floor(),
    );
  }

  /// Clamps [index] into [range].
  ///
  /// Rendering skips indices outside the range, so a pan beyond the configured
  /// bounds never requests a tile the source does not publish. The clamp form
  /// exists for callers that need a nearest valid index instead.
  MapTileIndex clampTile(MapTileIndex index, MapTileRange range) {
    return MapTileIndex(
      x: index.x.clamp(range.minX, range.maxX),
      y: index.y.clamp(range.minY, range.maxY),
    );
  }

  MapBounds _projectBounds(MapBounds gameBounds) {
    if (gameBounds.isEmpty) {
      return MapBounds.empty;
    }
    final corners = [
      project(MapVector3(x: gameBounds.minX, y: 0, z: gameBounds.minZ)),
      project(MapVector3(x: gameBounds.minX, y: 0, z: gameBounds.maxZ)),
      project(MapVector3(x: gameBounds.maxX, y: 0, z: gameBounds.minZ)),
      project(MapVector3(x: gameBounds.maxX, y: 0, z: gameBounds.maxZ)),
    ];
    return MapBounds.fromPoints(corners);
  }

  /// Snaps floating-point noise from `cos(90°)` to zero.
  static double _cos(double radians) {
    final value = math.cos(radians);
    return value.abs() < 1e-12 ? 0 : value;
  }

  static double _sin(double radians) {
    final value = math.sin(radians);
    return value.abs() < 1e-12 ? 0 : value;
  }
}

MapBounds? _bounds(Object? value) {
  if (value is! List<Object?> || value.length != 2) {
    return null;
  }
  final first = _point(value[0]);
  final second = _point(value[1]);
  if (first == null || second == null) {
    return null;
  }
  return MapBounds.fromPoints([first, second]);
}

MapVector3? _point(Object? value) {
  if (value is! List<Object?> || value.length < 2) {
    return null;
  }
  final x = _double(value[0]);
  final z = _double(value[1]);
  if (x == null || z == null) {
    return null;
  }
  return MapVector3(x: x, y: 0, z: z);
}

List<Object?> _list(Object? value) => value is List<Object?> ? value : const [];

List<double> _doubles(Object? value) {
  if (value is! List<Object?>) {
    return const [];
  }
  return List.unmodifiable([for (final entry in value) ?_double(entry)]);
}

List<String> _strings(Object? value) {
  if (value is! List<Object?>) {
    return const [];
  }
  return List.unmodifiable([
    for (final entry in value)
      if (entry is String && entry.isNotEmpty) entry,
  ]);
}

String? _string(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

int? _int(Object? value) =>
    value is num && value.isFinite ? value.toInt() : null;

double? _double(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
