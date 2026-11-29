import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

import '../support/map_screen_fixture.dart';
import '../theme/support/load_fonts.dart';

final class _FakeTileSource implements MapBasemapTileSource {
  _FakeTileSource({required this.png, this.svgBytes, this.failTiles = false});

  final Uint8List png;
  final Uint8List? svgBytes;
  final bool failTiles;
  final List<String> tileRequests = <String>[];

  @override
  Future<Uint8List?> tile(MapConfig config, int zoom, int x, int y) async {
    tileRequests.add('$zoom/$x/$y');
    if (failTiles) {
      return null;
    }
    return png;
  }

  @override
  Future<Uint8List?> svg(MapConfig config) async => svgBytes;
}

MapConfig _fixtureConfig({bool tiles = true, bool svg = false}) => MapConfig(
  normalizedName: 'fixture-customs',
  tilePath: tiles
      ? 'https://assets.tarkov.dev/maps/factory/main/{z}/{x}/{y}.png'
      : null,
  svgPath: svg ? 'https://assets.tarkov.dev/maps/svg/Factory.svg' : null,
  svgLayer: svg ? 'Ground_Level' : null,
  transform: const [1.629, 119.9, 1.629, 139.3],
  coordinateRotation: 90,
  bounds: const MapBounds(minX: -65.5, minZ: -64.5, maxX: 77, maxZ: 67.4),
  minZoom: 1,
  maxZoom: 6,
  author: 'Shebuka',
);

const _svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
    '<style>.land{fill:#1f5054}</style>'
    '<g id="Ground_Level"><rect class="land" width="100" height="100"/></g>'
    '<g id="Second_Floor"><rect width="10" height="10" fill="#000"/></g>'
    '</svg>';

Future<Uint8List> _solidPng(Color color) async {
  const size = 64;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

void main() {
  late AppDatabase database;
  late MapRepository maps;
  late MapTaskZoneRepository taskZones;
  late Uint8List tilePng;
  late Uint8List svgBytes;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadDesignFonts();
    tilePng = await _solidPng(const Color(0xFF1F5054));
    svgBytes = Uint8List.fromList(_svg.codeUnits);
  });

  setUp(() async {
    database = await openMapFixtureDatabase();
    maps = MapRepository(database);
    taskZones = MapTaskZoneRepository(database);
  });

  tearDown(() => database.close());

  Future<void> pumpMap(
    WidgetTester tester, {
    required MapBasemap basemap,
    Size size = const Size(1440, 900),
  }) async {
    await tester.binding.setSurfaceSize(size);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.view.reset();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: MapScreen(
            maps: maps,
            taskZones: taskZones,
            questStates: mapFixtureStates,
            basemap: basemap,
            initialMapId: mapFixtureCustoms,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Tile bytes are decoded by the engine, which must run outside the fake
    // async zone. A few real-time turns let every visible tile arrive.
    for (var round = 0; round < 8; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  MapPlotPainter painter(WidgetTester tester) {
    final paint = tester.widget<CustomPaint>(
      find.byKey(const Key('map-plot-canvas')),
    );
    return paint.painter! as MapPlotPainter;
  }

  testWidgets('tile basemap draws under the pins with attribution', (
    tester,
  ) async {
    final source = _FakeTileSource(png: tilePng);
    await pumpMap(
      tester,
      basemap: MapBasemap(
        configs: MapConfigCatalog(configs: [_fixtureConfig()]),
        tiles: source,
      ),
    );

    expect(find.byKey(const Key('map-attribution')), findsOneWidget);
    expect(find.textContaining('tarkov.dev'), findsWidgets);

    final plot = painter(tester);
    expect(plot.config, isNotNull);
    expect(plot.projection, isNotNull);
    expect(plot.tiles, isNotEmpty);
    expect(plot.pins, isNotEmpty);
    expect(source.tileRequests, isNotEmpty);

    // Marker counts and the pin card still work over the basemap.
    expect(find.byKey(const Key('map-layer-group-count-loot')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('map-layer-group-count-loot')))
          .data,
      '15',
    );
  });

  testWidgets('a failed tile keeps the grid and the pins interactive', (
    tester,
  ) async {
    final source = _FakeTileSource(png: tilePng, failTiles: true);
    await pumpMap(
      tester,
      basemap: MapBasemap(
        configs: MapConfigCatalog(configs: [_fixtureConfig()]),
        tiles: source,
      ),
    );

    final plot = painter(tester);
    expect(plot.tiles, isEmpty);
    expect(plot.pins, isNotEmpty);
    expect(find.byKey(const Key('map-plot-empty')), findsNothing);
    expect(find.byKey(const Key('map-attribution')), findsOneWidget);
  });

  testWidgets('SVG fallback rasterizes the base layer', (tester) async {
    final source = _FakeTileSource(png: tilePng, svgBytes: svgBytes);
    await pumpMap(
      tester,
      basemap: MapBasemap(
        configs: MapConfigCatalog(
          configs: [_fixtureConfig(tiles: false, svg: true)],
        ),
        tiles: source,
      ),
    );

    final plot = painter(tester);
    expect(plot.svgImage, isNotNull);
    expect(find.byKey(const Key('map-svg-unavailable')), findsNothing);
    expect(find.byKey(const Key('map-attribution')), findsOneWidget);
  });

  testWidgets('an unavailable SVG shows a clear notice over the grid', (
    tester,
  ) async {
    final source = _FakeTileSource(png: tilePng);
    await pumpMap(
      tester,
      basemap: MapBasemap(
        configs: MapConfigCatalog(
          configs: [_fixtureConfig(tiles: false, svg: true)],
        ),
        tiles: source,
      ),
    );

    expect(find.byKey(const Key('map-svg-unavailable')), findsOneWidget);
    expect(find.text('Vector basemap unavailable.'), findsOneWidget);
    expect(find.byKey(const Key('map-attribution')), findsOneWidget);
  });

  testWidgets('basemap golden at 1440', (tester) async {
    await pumpMap(
      tester,
      basemap: MapBasemap(
        configs: MapConfigCatalog(configs: [_fixtureConfig()]),
        tiles: _FakeTileSource(png: tilePng),
      ),
      size: const Size(1440, 900),
    );
    await expectLater(
      find.byType(MapScreen),
      matchesGoldenFile('goldens/map_basemap_1440.png'),
    );
  });

  testWidgets('basemap golden at 1920', (tester) async {
    await pumpMap(
      tester,
      basemap: MapBasemap(
        configs: MapConfigCatalog(configs: [_fixtureConfig()]),
        tiles: _FakeTileSource(png: tilePng),
      ),
      size: const Size(1920, 1080),
    );
    await expectLater(
      find.byType(MapScreen),
      matchesGoldenFile('goldens/map_basemap_1920.png'),
    );
  });
}
