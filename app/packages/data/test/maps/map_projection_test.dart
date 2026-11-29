import 'package:test/test.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// The official entries exercised here, reproduced with their published
/// transform, rotation and bounds (see `app/assets/map-config.json`).
Map<String, Object?> _config({
  required String name,
  required String? tilePath,
  required List<double> transform,
  required double rotation,
  required List<List<double>> bounds,
  int minZoom = 1,
  int maxZoom = 6,
  int tileSize = 256,
  String? svgPath,
  List<String> altNames = const [],
}) => {
  'normalizedName': name,
  'altNames': altNames,
  'tilePath': tilePath,
  'svgPath': svgPath,
  'svgLayer': svgPath == null ? null : 'Ground_Level',
  'svgBounds': null,
  'transform': transform,
  'coordinateRotation': rotation,
  'bounds': bounds,
  'minZoom': minZoom,
  'maxZoom': maxZoom,
  'tileSize': tileSize,
  'author': 'Shebuka',
  'authorLink': 'https://github.com/the-hideout/tarkov-dev-svg-maps/',
};

MapConfig _factory() => MapConfig.fromJson(
  _config(
    name: 'factory',
    tilePath: 'https://assets.tarkov.dev/maps/factory/main/{z}/{x}/{y}.png',
    transform: const [1.629, 119.9, 1.629, 139.3],
    rotation: 90,
    bounds: const [
      [77, -64.5],
      [-65.5, 67.4],
    ],
    altNames: const ['night-factory', 'infected-factory'],
  ),
)!;

MapConfig _customs() => MapConfig.fromJson(
  _config(
    name: 'customs',
    tilePath:
        'https://assets.tarkov.dev/maps/customs_0.16/main/{z}/{x}/{y}.png',
    transform: const [0.239, 168.65, 0.239, 136.35],
    rotation: 180,
    bounds: const [
      [698, -307],
      [-372, 237],
    ],
    minZoom: 2,
  ),
)!;

void main() {
  group('MapProjection', () {
    test('rotates a game point into map space exactly', () {
      final customs = _customs().projection;

      final point = customs.project(const MapVector3(x: 100, y: 0, z: 50));

      // rotation 180 then (a*x+b, -a*y+d)
      expect(point.x, closeTo(144.75, 1e-9));
      expect(point.z, closeTo(148.3, 1e-9));

      final factory = _factory().projection;
      final factoryPoint = factory.project(
        const MapVector3(x: 50, y: 12, z: 20),
      );
      // rotation 90: (rx, ry) = (-z, x)
      expect(factoryPoint.x, closeTo(87.32, 1e-9));
      expect(factoryPoint.z, closeTo(57.85, 1e-9));
    });

    test('90 and 180 degree rotations produce different map points', () {
      const game = MapVector3(x: 10, y: 0, z: 0);
      final at90 = _factory().projection.project(game);
      final at180 = _customs().projection.project(game);

      expect(at90.x, isNot(closeTo(at180.x, 1e-6)));
      expect(at90.z, isNot(closeTo(at180.z, 1e-6)));
      // 90° maps +x onto +y; 180° maps +x onto -x.
      expect(at90.z, closeTo(139.3 - 1.629 * 10, 1e-9));
      expect(at180.x, closeTo(168.65 - 0.239 * 10, 1e-9));
    });

    test('factory coordinates land on the expected tile indices', () {
      final projection = _factory().projection;

      expect(
        projection.tileIndexAt(const MapVector3(x: 0, y: 0, z: 0), 1),
        const MapTileIndex(x: 0, y: 1),
      );
      expect(
        projection.tileIndexAt(const MapVector3(x: 0, y: 0, z: 0), 3),
        const MapTileIndex(x: 3, y: 4),
      );
      expect(
        projection.tileIndexAt(const MapVector3(x: 50, y: 0, z: 20), 2),
        const MapTileIndex(x: 1, y: 0),
      );
    });

    test('customs coordinates land on the expected tile indices', () {
      final projection = _customs().projection;

      expect(
        projection.tileIndexAt(const MapVector3(x: 100, y: 0, z: 50), 4),
        const MapTileIndex(x: 9, y: 9),
      );
      expect(
        projection.tileIndexAt(const MapVector3(x: 100, y: 0, z: 50), 2),
        const MapTileIndex(x: 2, y: 2),
      );
    });

    test('projects the configured bounds and tile range', () {
      final projection = _customs().projection;
      final bounds = projection.bounds;

      expect(bounds.minX, closeTo(1.828, 1e-3));
      expect(bounds.maxX, closeTo(257.558, 1e-3));
      expect(bounds.minZ, closeTo(62.977, 1e-3));
      expect(bounds.maxZ, closeTo(192.993, 1e-3));

      final range = projection.tileRangeAt(2);
      expect(range.minX, 0);
      expect(range.maxX, 4);
      expect(range.minY, 0);
      expect(range.maxY, 3);
      expect(range.contains(2, 2), isTrue);
      expect(range.contains(5, 2), isFalse);
    });

    test('native zoom follows the plot scale and the config limits', () {
      final projection = _customs().projection;

      expect(projection.nativeZoomFor(3), 2);
      expect(projection.nativeZoomFor(5), 3);
      // minZoom is 2, maxZoom 6.
      expect(projection.nativeZoomFor(0.5), 2);
      expect(projection.nativeZoomFor(4096), 6);
    });

    test('clamps a tile index into the published range', () {
      final projection = _customs().projection;
      final range = projection.tileRangeAt(2);

      expect(
        projection.clampTile(const MapTileIndex(x: -4, y: 99), range),
        const MapTileIndex(x: 0, y: 3),
      );
    });

    test('unprojects map space back to the game point', () {
      final projection = _factory().projection;
      const point = MapVector3(x: 50, y: 7, z: 20);
      final mapPoint = projection.project(point);
      final roundTrip = projection.unproject(mapPoint);

      expect(roundTrip.x, closeTo(point.x, 1e-9));
      expect(roundTrip.z, closeTo(point.z, 1e-9));
    });

    test('tile URL substitutes every placeholder', () {
      final config = _factory();

      expect(
        config.tileUrl(4, 3, 2),
        'https://assets.tarkov.dev/maps/factory/main/4/3/2.png',
      );
      expect(_customs().tileUrl(2, 1, 0), endsWith('/2/1/0.png'));
    });
  });

  group('MapConfigCatalog', () {
    test('parses the shipped asset shape and matches alt names', () {
      final catalog = MapConfigCatalog.fromJson(null);
      expect(catalog.isEmpty, isTrue);

      final parsed = MapConfigCatalog.fromJson([
        _config(
          name: 'factory',
          tilePath:
              'https://assets.tarkov.dev/maps/factory/main/{z}/{x}/{y}.png',
          transform: const [1.629, 119.9, 1.629, 139.3],
          rotation: 90,
          bounds: const [
            [77, -64.5],
            [-65.5, 67.4],
          ],
          altNames: const ['night-factory', 'infected-factory'],
        ),
        _config(
          name: 'streets-of-tarkov',
          tilePath: null,
          svgPath: 'https://assets.tarkov.dev/maps/svg/StreetsOfTarkov.svg',
          transform: const [0.38, 0, 0.38, 0],
          rotation: 180,
          bounds: const [
            [323, -295],
            [-280, 532],
          ],
        ),
      ]);

      expect(parsed.configs, hasLength(2));
      expect(parsed.find('FACTORY')?.normalizedName, 'factory');
      expect(parsed.find('night-factory')?.normalizedName, 'factory');
      expect(parsed.find('infected-factory')?.tileUrl(1, 0, 0), isNotNull);
      expect(parsed.find('streets-of-tarkov')?.hasTiles, isFalse);
      expect(parsed.find('streets-of-tarkov')?.hasSvg, isTrue);
      expect(parsed.find('streets-of-tarkov')?.svgLayer, 'Ground_Level');
      expect(parsed.find('no-such-map'), isNull);
    });

    test('skips entries without a usable transform or bounds', () {
      final catalog = MapConfigCatalog.fromJson([
        {'normalizedName': 'broken'},
        _config(
          name: 'tile-only',
          tilePath: 'https://assets.tarkov.dev/maps/x/{z}/{x}/{y}.png',
          transform: const [1, 0, 1, 0],
          rotation: 0,
          bounds: const [
            [0, 0],
            [10, 10],
          ],
        ),
      ]);

      expect(catalog.configs.map((config) => config.normalizedName), [
        'tile-only',
      ]);
    });
  });

  test('floor seam parses upstream layers without selecting one', () {
    final config = MapConfig.fromJson({
      ..._config(
        name: 'the-lab',
        tilePath: 'https://assets.tarkov.dev/maps/labs_v4/1st/{z}/{x}/{y}.png',
        transform: const [0.575, 281.2, 0.575, 193.7],
        rotation: 270,
        bounds: const [
          [-80, -477],
          [-287, -193],
        ],
      ),
      'layers': [
        {'name': '1st Floor', 'svgLayer': 'First_Floor', 'show': true},
        {'name': '2nd Floor', 'svgLayer': 'Second_Floor', 'show': false},
      ],
    })!;

    expect(config.floors, hasLength(2));
    expect(config.floors.first.name, '1st Floor');
    expect(config.floors.first.visible, isTrue);
    expect(config.floors.last.visible, isFalse);
    // The basemap still uses the main tile path.
    expect(config.tileUrl(2, 1, 1), contains('/2/1/1.png'));
  });
}
