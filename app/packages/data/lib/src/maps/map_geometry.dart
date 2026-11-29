/// World-space geometry shared by the map readers and the schematic plot.
///
/// Escape from Tarkov map payloads are three-dimensional: `x` runs east/west,
/// `y` is elevation and `z` runs north/south. The plot draws `x` horizontally
/// and `z` vertically, so [MapVector3.plotX] and [MapVector3.plotY] are the two
/// values the feature layer projects. The elevation is kept because a future
/// floor filter needs it; nothing in this iteration plots it.
library;

/// One point in the map's world coordinate system.
final class MapVector3 {
  const MapVector3({required this.x, required this.y, required this.z});

  /// Reads `{x, y, z}` from a decoded payload, rejecting malformed entries.
  ///
  /// `y` defaults to `0` when a hand-written or partially migrated record omits
  /// it; `x` and `z` are required because without them the point cannot be
  /// placed at all.
  static MapVector3? fromJson(Object? value) {
    if (value is! Map<Object?, Object?>) {
      return null;
    }
    final x = _finite(value['x']);
    final z = _finite(value['z']);
    if (x == null || z == null) {
      return null;
    }
    return MapVector3(x: x, y: _finite(value['y']) ?? 0, z: z);
  }

  /// Reads a list of `{x, y, z}` objects, dropping malformed entries.
  static List<MapVector3> listFromJson(Object? value) {
    if (value is! List<Object?>) {
      return const [];
    }
    final points = <MapVector3>[];
    for (final entry in value) {
      final point = MapVector3.fromJson(entry);
      if (point != null) {
        points.add(point);
      }
    }
    return List.unmodifiable(points);
  }

  final double x;
  final double y;
  final double z;

  /// Horizontal plot coordinate.
  double get plotX => x;

  /// Vertical plot coordinate (world `z`, positive downwards in map space).
  double get plotY => z;

  MapVector3 copyWith({double? x, double? y, double? z}) =>
      MapVector3(x: x ?? this.x, y: y ?? this.y, z: z ?? this.z);

  @override
  bool operator ==(Object other) =>
      other is MapVector3 && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'MapVector3($x, $y, $z)';
}

/// A two-dimensional axis-aligned rectangle in plot space.
///
/// `minX`/`maxX` bound world `x`; `minZ`/`maxZ` bound world `z`. The empty
/// rectangle carries infinities so a fold over it is a no-op.
final class MapBounds {
  const MapBounds({
    required this.minX,
    required this.minZ,
    required this.maxX,
    required this.maxZ,
  });

  /// A rectangle with no points.
  static const MapBounds empty = MapBounds(
    minX: double.infinity,
    minZ: double.infinity,
    maxX: double.negativeInfinity,
    maxZ: double.negativeInfinity,
  );

  /// The tight rectangle that contains every finite point in [points].
  factory MapBounds.fromPoints(Iterable<MapVector3> points) {
    var minX = double.infinity;
    var minZ = double.infinity;
    var maxX = double.negativeInfinity;
    var maxZ = double.negativeInfinity;
    for (final point in points) {
      if (!point.x.isFinite || !point.z.isFinite) {
        continue;
      }
      if (point.x < minX) minX = point.x;
      if (point.x > maxX) maxX = point.x;
      if (point.z < minZ) minZ = point.z;
      if (point.z > maxZ) maxZ = point.z;
    }
    if (minX > maxX || minZ > maxZ) {
      return empty;
    }
    return MapBounds(minX: minX, minZ: minZ, maxX: maxX, maxZ: maxZ);
  }

  final double minX;
  final double minZ;
  final double maxX;
  final double maxZ;

  /// Whether no point contributed to this rectangle.
  bool get isEmpty => minX > maxX || minZ > maxZ;

  bool get isNotEmpty => !isEmpty;

  /// Width in world units.
  double get width => isEmpty ? 0 : maxX - minX;

  /// Height in world units.
  double get height => isEmpty ? 0 : maxZ - minZ;

  double get centerX => isEmpty ? 0 : (minX + maxX) / 2;

  double get centerZ => isEmpty ? 0 : (minZ + maxZ) / 2;

  MapVector3 get center => MapVector3(x: centerX, y: 0, z: centerZ);

  /// Whether [point] lies inside the rectangle, edges included.
  bool contains(MapVector3 point) =>
      !isEmpty &&
      point.x >= minX &&
      point.x <= maxX &&
      point.z >= minZ &&
      point.z <= maxZ;

  /// The union of this rectangle and [other].
  MapBounds union(MapBounds other) {
    if (isEmpty) return other;
    if (other.isEmpty) return this;
    return MapBounds(
      minX: minX < other.minX ? minX : other.minX,
      minZ: minZ < other.minZ ? minZ : other.minZ,
      maxX: maxX > other.maxX ? maxX : other.maxX,
      maxZ: maxZ > other.maxZ ? maxZ : other.maxZ,
    );
  }

  /// Grows the rectangle by [fraction] of its larger side on every edge.
  ///
  /// A degenerate rectangle (one point, or a line) is padded by one world unit
  /// so zoom-to-fit still has a finite extent. The returned rectangle is never
  /// empty when the receiver is not.
  MapBounds padded(double fraction) {
    if (isEmpty) {
      return empty;
    }
    final padding = _padding(fraction);
    return MapBounds(
      minX: minX - padding,
      minZ: minZ - padding,
      maxX: maxX + padding,
      maxZ: maxZ + padding,
    );
  }

  double _padding(double fraction) {
    final span = width > height ? width : height;
    final scaled = span * fraction;
    if (scaled.isFinite && scaled > 0) {
      return scaled;
    }
    return 1;
  }

  @override
  bool operator ==(Object other) =>
      other is MapBounds &&
      other.minX == minX &&
      other.minZ == minZ &&
      other.maxX == maxX &&
      other.maxZ == maxZ;

  @override
  int get hashCode => Object.hash(minX, minZ, maxX, maxZ);

  @override
  String toString() => 'MapBounds($minX, $minZ, $maxX, $maxZ)';
}

double? _finite(Object? value) {
  if (value is num) {
    final number = value.toDouble();
    if (number.isFinite) {
      return number;
    }
  }
  return null;
}
