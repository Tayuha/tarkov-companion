import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/src/maps/map_basemap.dart';
import 'package:tarkov_companion_features/src/maps/map_svg.dart';

MapConfig _config({
  int minZoom = 2,
  int maxZoom = 2,
  int tileSize = 256,
  String? svgPath,
}) => MapConfig(
  normalizedName: 'customs',
  tilePath: 'https://assets.tarkov.dev/maps/customs/{z}/{x}/{y}.png',
  svgPath: svgPath,
  svgLayer: svgPath == null ? null : 'Ground_Level',
  transform: const [1, 0, 1, 0],
  coordinateRotation: 0,
  // The transform negates y, so the game bounds run southward to keep the
  // projected rectangle on positive tile indices.
  bounds: const MapBounds(minX: 0, minZ: -1024, maxX: 1024, maxZ: 0),
  minZoom: minZoom,
  maxZoom: maxZoom,
  tileSize: tileSize,
);

final class _FakeFetcher implements MapBasemapFetcher {
  _FakeFetcher(this.bytes, {this.offline = false});

  final List<int> bytes;
  final bool offline;
  final List<Uri> calls = <Uri>[];

  @override
  Future<Uint8List> fetch(Uri uri) async {
    calls.add(uri);
    if (offline) {
      throw const SocketException('offline');
    }
    return Uint8List.fromList(bytes);
  }
}

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('map-tiles-test');
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  group('MapBasemapCache', () {
    test('writes the documented path and hits it with no network', () async {
      final online = _FakeFetcher([1, 2, 3, 4]);
      final cache = MapBasemapCache(directory: directory, fetcher: online);
      final config = _config();

      final first = await cache.tile(config, 2, 1, 3);

      expect(first, [1, 2, 3, 4]);
      expect(online.calls.single.toString(), contains('/2/1/3.png'));
      final file = File('${directory.path}/customs/2/1/3.png');
      expect(await file.exists(), isTrue);
      expect(await file.readAsBytes(), [1, 2, 3, 4]);

      final offline = _FakeFetcher(const [], offline: true);
      final reopened = MapBasemapCache(directory: directory, fetcher: offline);
      final second = await reopened.tile(config, 2, 1, 3);

      expect(second, [1, 2, 3, 4]);
      expect(offline.calls, isEmpty);
      expect(await reopened.fileCount(), 1);
    });

    test('refuses zooms and indices outside the published range', () async {
      final fetcher = _FakeFetcher([1]);
      final cache = MapBasemapCache(directory: directory, fetcher: fetcher);
      final config = _config(minZoom: 2, maxZoom: 2);

      expect(await cache.tile(config, 1, 0, 0), isNull);
      expect(await cache.tile(config, 3, 0, 0), isNull);
      expect(await cache.tile(config, 2, 99, 0), isNull);
      expect(fetcher.calls, isEmpty);
    });

    test('evicts least-recently-used files to stay under the budget', () async {
      final fetcher = _FakeFetcher(List<int>.filled(6, 7));
      final cache = MapBasemapCache(
        directory: directory,
        fetcher: fetcher,
        maxBytes: 12,
      );
      final config = _config();

      expect(await cache.tile(config, 2, 0, 0), isNotNull);
      expect(await cache.tile(config, 2, 1, 0), isNotNull);
      expect(await cache.tile(config, 2, 2, 0), isNotNull);

      expect(await cache.fileCount(), 2);
      expect(await cache.diskBytes(), lessThanOrEqualTo(12));
      expect(File('${directory.path}/customs/2/0/0.png').existsSync(), isFalse);
      expect(File('${directory.path}/customs/2/1/0.png').existsSync(), isTrue);
      expect(File('${directory.path}/customs/2/2/0.png').existsSync(), isTrue);
    });

    test(
      'a single file larger than the budget still renders but is dropped',
      () async {
        final fetcher = _FakeFetcher(List<int>.filled(32, 1));
        final cache = MapBasemapCache(
          directory: directory,
          fetcher: fetcher,
          maxBytes: 8,
        );

        final bytes = await cache.tile(_config(), 2, 0, 0);

        expect(bytes, hasLength(32));
        expect(await cache.fileCount(), 0);
      },
    );

    test('caches the vector basemap beside the tiles', () async {
      final online = _FakeFetcher(const [60, 115, 118, 103, 62]);
      final cache = MapBasemapCache(directory: directory, fetcher: online);
      final config = _config(
        svgPath: 'https://assets.tarkov.dev/maps/svg/Customs.svg',
      );

      final first = await cache.svg(config);
      final second = await cache.svg(config);

      expect(first, isNotNull);
      expect(second, first);
      expect(online.calls, hasLength(1));
      expect(
        File('${directory.path}/customs/basemap.svg').existsSync(),
        isTrue,
      );
    });

    test('an offline miss returns null instead of throwing', () async {
      final cache = MapBasemapCache(
        directory: directory,
        fetcher: _FakeFetcher(const [], offline: true),
      );

      expect(await cache.tile(_config(), 2, 0, 0), isNull);
    });
  });

  test('the default cache directory follows the XDG convention', () {
    final xdg = defaultMapTileCacheDirectory(
      environment: {'XDG_DATA_HOME': '/tmp/xdg-home', 'HOME': '/home/test'},
    );
    expect(
      xdg.path,
      endsWith(
        '${Platform.pathSeparator}xdg-home'
        '${Platform.pathSeparator}tarkov_companion'
        '${Platform.pathSeparator}cache'
        '${Platform.pathSeparator}map-tiles',
      ),
    );

    final home = defaultMapTileCacheDirectory(
      environment: {'HOME': '/home/test'},
    );
    expect(
      home.path,
      endsWith(
        '${Platform.pathSeparator}tarkov_companion'
        '${Platform.pathSeparator}cache'
        '${Platform.pathSeparator}map-tiles',
      ),
    );
  });

  group('SVG layer extraction', () {
    const document = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 200">
  <style>.land { fill:#1f5054 }</style>
  <defs><clipPath id="clip"><rect width="1" height="1"/></clipPath></defs>
  <g id="Ground_Level"><path class="land" d="M0 0"/></g>
  <g id="First_Floor" data-keep-with-group="Ground_Level"><path d="M1 1"/></g>
  <g id="Second_Floor"><path d="M2 2"/></g>
</svg>
''';

    test('keeps the base group and its keep-with groups only', () {
      final filtered = extractSvgLayer(document, 'Ground_Level');

      expect(filtered, contains('Ground_Level'));
      expect(filtered, contains('First_Floor'));
      expect(filtered, isNot(contains('Second_Floor')));
      // Definitions and styles the kept groups reference survive.
      expect(filtered, contains('<defs>'));
      expect(filtered, contains('clip'));
      expect(filtered, contains('.land'));
      expect(filtered, contains('viewBox="0 0 100 200"'));
    });

    test('an unknown layer leaves the document intact', () {
      final filtered = extractSvgLayer(document, 'No_Such_Floor');

      expect(filtered, contains('Ground_Level'));
      expect(filtered, contains('Second_Floor'));
    });

    test('reads the viewBox size', () {
      final size = svgViewBoxSize(document);
      expect(size?.width, 100);
      expect(size?.height, 200);
    });

    test('inlines class rules and drops the unsupported style block', () {
      final inlined = inlineSvgStyles(document);

      expect(inlined, contains('fill="#1f5054"'));
      expect(inlined, isNot(contains('<style')));
      // Definitions survive and an explicit attribute still wins.
      expect(inlined, contains('<defs>'));
      expect(inlined, contains('clip'));
    });

    test('does not override an element presentation attribute', () {
      const explicit = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">
  <style>.land { fill:#1f5054 }</style>
  <g class="land" fill="#ffffff"><rect width="10" height="10"/></g>
</svg>
''';
      final inlined = inlineSvgStyles(explicit);

      expect(inlined, contains('fill="#ffffff"'));
      expect(inlined, isNot(contains('fill="#1f5054"')));
    });
  });
}
