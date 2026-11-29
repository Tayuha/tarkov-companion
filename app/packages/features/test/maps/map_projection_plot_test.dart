import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

MapConfig _factory() => MapConfig(
  normalizedName: 'factory',
  tilePath: 'https://assets.tarkov.dev/maps/factory/main/{z}/{x}/{y}.png',
  transform: const [1.629, 119.9, 1.629, 139.3],
  coordinateRotation: 90,
  bounds: const MapBounds(minX: -65.5, minZ: -64.5, maxX: 77, maxZ: 67.4),
  minZoom: 1,
  maxZoom: 6,
);

MapConfig _customs() => MapConfig(
  normalizedName: 'customs',
  tilePath: 'https://assets.tarkov.dev/maps/customs_0.16/main/{z}/{x}/{y}.png',
  transform: const [0.239, 168.65, 0.239, 136.35],
  coordinateRotation: 180,
  bounds: const MapBounds(minX: -372, minZ: -307, maxX: 698, maxZ: 237),
  minZoom: 2,
  maxZoom: 6,
);

void main() {
  test('fits projected bounds and places a game point in map space', () {
    final config = _factory();
    final controller = MapPlotController()
      ..setBounds(config.projection.bounds, projection: config.projection)
      ..updateViewport(const Size(800, 600));

    expect(controller.isReady, isTrue);
    expect(controller.projection, same(config.projection));
    expect(
      controller.fitScale,
      closeTo(600 / config.projection.bounds.height, 1e-9),
    );

    final screen = controller.worldToScreen(const MapVector3(x: 0, y: 0, z: 0));
    final expectedX =
        400 + (119.9 - config.projection.bounds.centerX) * controller.scale;
    final expectedY =
        300 + (139.3 - config.projection.bounds.centerZ) * controller.scale;
    expect(screen.dx, closeTo(expectedX, 1e-6));
    expect(screen.dy, closeTo(expectedY, 1e-6));
  });

  test('screenToWorld inverts the projected transform', () {
    final config = _customs();
    final controller = MapPlotController()
      ..setBounds(config.projection.bounds, projection: config.projection)
      ..updateViewport(const Size(900, 700));

    const screen = Offset(410, 322);
    final game = controller.screenToWorld(screen);
    final back = controller.worldToScreen(game);

    expect(back.dx, closeTo(screen.dx, 1e-9));
    expect(back.dy, closeTo(screen.dy, 1e-9));
  });

  test('visible bounds are reported in game space and cover the map at fit', () {
    final config = _customs();
    final controller = MapPlotController()
      ..setBounds(config.projection.bounds, projection: config.projection)
      ..updateViewport(const Size(900, 700));

    expect(controller.visiblePlotBounds.isEmpty, isFalse);
    expect(controller.visibleBounds.isEmpty, isFalse);
    // The viewport is not the same aspect as the map, so the visible area is a
    // superset of the configured bounds at zoom-to-fit.
    expect(
      controller.visibleBounds.width,
      greaterThanOrEqualTo(config.bounds.width - 1e-6),
    );
    expect(
      controller.visibleBounds.height,
      greaterThanOrEqualTo(config.bounds.height - 1e-6),
    );
    expect(
      controller.visibleBounds.minX,
      lessThanOrEqualTo(config.bounds.minX + 1e-6),
    );
    expect(
      controller.visibleBounds.maxX,
      greaterThanOrEqualTo(config.bounds.maxX - 1e-6),
    );
  });

  test('switching back to schematic drops the projection', () {
    final config = _factory();
    final controller = MapPlotController()
      ..setBounds(config.projection.bounds, projection: config.projection)
      ..updateViewport(const Size(800, 600));

    controller.setBounds(config.bounds);

    expect(controller.projection, isNull);
    expect(controller.bounds, config.bounds);
  });
}
