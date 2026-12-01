import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../theme/app_tokens.dart';
import 'map_basemap.dart';
import 'map_layers.dart';
import 'map_svg.dart';

/// Pan and zoom state for one schematic plot.
///
/// The controller owns the only mutable view state. It maps world coordinates
/// to the viewport, fits the padded map bounds, and clamps panning so the
/// scaled map always covers the viewport. A widget test can drive it directly;
/// the plot routes pointer and wheel events into the same methods.
final class MapPlotController extends ChangeNotifier {
  MapBounds _bounds = MapBounds.empty;
  Size _viewport = Size.zero;
  double _fitScale = 1;
  double _scale = 1;
  Offset _pan = Offset.zero;
  bool _hasViewport = false;
  MapProjection? _projection;

  /// The rectangle the plot fits and clamps to.
  ///
  /// With an official basemap this is [MapProjection.bounds] in map space;
  /// without one it is the game-space geometry bounds.
  MapBounds get bounds => _bounds;

  /// The basemap projection, or `null` for the schematic game-space plot.
  MapProjection? get projection => _projection;

  Size get viewport => _viewport;

  /// Pixels per world unit at the current zoom.
  double get scale => _scale;

  /// Pixels per world unit at zoom-to-fit.
  double get fitScale => _fitScale;

  /// Pixels per world unit at maximum zoom.
  double get maxScale => _fitScale * 14;

  /// Viewport pixels the map origin is shifted by, relative to centre.
  Offset get pan => _pan;

  /// Whether a viewport and bounds have been supplied.
  bool get isReady => _hasViewport && _bounds.isNotEmpty;

  /// Replaces the content bounds and projection, then fits them again.
  ///
  /// Omitting [projection] keeps the schematic game-space plot. Passing the
  /// official [MapProjection] makes pointers, pins and markers all use map
  /// space; there is no second coordinate system in the feature layer.
  void setBounds(MapBounds bounds, {MapProjection? projection}) {
    if (bounds == _bounds && projection == _projection) {
      return;
    }
    _bounds = bounds;
    _projection = projection;
    _resetToFit();
    notifyListeners();
  }

  /// Records a new viewport size.
  ///
  /// Called from layout, so it can avoid notifying during build. The relative
  /// zoom is preserved when a window is resized.
  void updateViewport(Size size, {bool notify = true}) {
    if (size == _viewport || size.isEmpty) {
      return;
    }
    final ratio = _fitScale > 0 ? _scale / _fitScale : 1.0;
    _viewport = size;
    _fitScale = _computeFitScale();
    _scale = (_fitScale * ratio).clamp(_fitScale, maxScale);
    if (!_hasViewport) {
      _hasViewport = true;
      _resetToFit();
    } else {
      _clampPan();
    }
    if (notify) {
      notifyListeners();
    }
  }

  /// Zooms to fit and centres the map.
  void reset() {
    _resetToFit();
    notifyListeners();
  }

  /// Frames [target] with [padding] and centres it, clamped to the plot.
  ///
  /// [target] is in the controller's plot space: map space when a
  /// [MapProjection] was supplied to [setBounds], game space otherwise. The
  /// zoom fits the padded rectangle but never goes below zoom-to-fit or above
  /// [maxScale]; the resulting pan is clamped by [panBy]'s rules so the map
  /// still covers the viewport. An empty target or an unready controller is a
  /// no-op, which lets a caller focus before the first layout completes.
  void focus(MapBounds target, {double padding = 0.35}) {
    if (!isReady || target.isEmpty) {
      return;
    }
    final framed = target.padded(padding);
    final byWidth = framed.width > 0 ? _viewport.width / framed.width : 0.0;
    final byHeight = framed.height > 0 ? _viewport.height / framed.height : 0.0;
    final fit = byWidth > 0 && byHeight > 0
        ? math.min(byWidth, byHeight)
        : _fitScale;
    _scale = (fit.isFinite && fit > 0 ? fit : _fitScale).clamp(
      _fitScale,
      maxScale,
    );
    _pan = Offset(
      -(target.centerX - _bounds.centerX) * _scale,
      -(target.centerZ - _bounds.centerZ) * _scale,
    );
    _clampPan();
    notifyListeners();
  }

  /// Moves the map by [delta] viewport pixels, clamped to the bounds.
  void panBy(Offset delta) {
    if (!isReady || delta == Offset.zero) {
      return;
    }
    _pan += delta;
    _clampPan();
    notifyListeners();
  }

  /// Multiplies the zoom by [factor], keeping the world point under [focal].
  void zoomAt(Offset focal, double factor) {
    if (!isReady || !factor.isFinite || factor <= 0) {
      return;
    }
    final before = screenToWorld(focal);
    final next = (_scale * factor).clamp(_fitScale, maxScale);
    if (next == _scale) {
      return;
    }
    _scale = next;
    final center = Offset(_viewport.width / 2, _viewport.height / 2);
    _pan = Offset(
      focal.dx - center.dx - (before.x - _bounds.centerX) * _scale,
      focal.dy - center.dy - (before.z - _bounds.centerZ) * _scale,
    );
    _clampPan();
    notifyListeners();
  }

  /// Applies an absolute transform, then clamps it. Used by the scale gesture.
  void setTransform(double scale, Offset pan) {
    if (!isReady) {
      return;
    }
    _scale = scale.clamp(_fitScale, maxScale);
    _pan = pan;
    _clampPan();
    notifyListeners();
  }

  /// Projects a game point into viewport pixels.
  Offset worldToScreen(MapVector3 point) {
    if (_viewport.isEmpty) {
      return Offset.zero;
    }
    final plotPoint = _projection?.project(point) ?? point;
    final center = Offset(_viewport.width / 2, _viewport.height / 2);
    return Offset(
      center.dx + (plotPoint.x - _bounds.centerX) * _scale + _pan.dx,
      center.dy + (plotPoint.z - _bounds.centerZ) * _scale + _pan.dy,
    );
  }

  /// Projects a viewport pixel back into game space (elevation `0`).
  MapVector3 screenToWorld(Offset point) {
    if (_viewport.isEmpty) {
      return const MapVector3(x: 0, y: 0, z: 0);
    }
    final plotPoint = screenToPlot(point);
    return _projection?.unproject(plotPoint) ?? plotPoint;
  }

  /// Projects a viewport pixel into map space (or game space without a
  /// basemap).
  MapVector3 screenToPlot(Offset point) {
    if (_viewport.isEmpty) {
      return const MapVector3(x: 0, y: 0, z: 0);
    }
    final center = Offset(_viewport.width / 2, _viewport.height / 2);
    return MapVector3(
      x: _bounds.centerX + (point.dx - center.dx - _pan.dx) / _scale,
      y: 0,
      z: _bounds.centerZ + (point.dy - center.dy - _pan.dy) / _scale,
    );
  }

  /// The plot-space rectangle currently visible in the viewport.
  MapBounds get visiblePlotBounds {
    if (!isReady) {
      return MapBounds.empty;
    }
    final topLeft = screenToPlot(Offset.zero);
    final bottomRight = screenToPlot(Offset(_viewport.width, _viewport.height));
    return MapBounds(
      minX: topLeft.x,
      minZ: topLeft.z,
      maxX: bottomRight.x,
      maxZ: bottomRight.z,
    );
  }

  /// The game-space rectangle currently visible in the viewport.
  MapBounds get visibleBounds {
    if (!isReady) {
      return MapBounds.empty;
    }
    final plot = visiblePlotBounds;
    if (_projection == null) {
      return plot;
    }
    return MapBounds.fromPoints([
      _projection!.unproject(MapVector3(x: plot.minX, y: 0, z: plot.minZ)),
      _projection!.unproject(MapVector3(x: plot.minX, y: 0, z: plot.maxZ)),
      _projection!.unproject(MapVector3(x: plot.maxX, y: 0, z: plot.minZ)),
      _projection!.unproject(MapVector3(x: plot.maxX, y: 0, z: plot.maxZ)),
    ]);
  }

  double _computeFitScale() {
    if (_bounds.isEmpty || _viewport.isEmpty) {
      return 1;
    }
    final byWidth = _viewport.width / _bounds.width;
    final byHeight = _viewport.height / _bounds.height;
    final fit = math.min(byWidth, byHeight);
    return fit.isFinite && fit > 0 ? fit : 1;
  }

  void _resetToFit() {
    _fitScale = _computeFitScale();
    _scale = _fitScale;
    _pan = Offset.zero;
  }

  void _clampPan() {
    if (_viewport.isEmpty || _bounds.isEmpty) {
      _pan = Offset.zero;
      return;
    }
    final halfWidth = _bounds.width * _scale / 2;
    final halfHeight = _bounds.height * _scale / 2;
    final maxX = math.max(0.0, halfWidth - _viewport.width / 2);
    final maxY = math.max(0.0, halfHeight - _viewport.height / 2);
    _pan = Offset(_pan.dx.clamp(-maxX, maxX), _pan.dy.clamp(-maxY, maxY));
  }
}

/// One decoded basemap tile ready for the painter.
final class MapBasemapTile {
  const MapBasemapTile({
    required this.zoom,
    required this.x,
    required this.y,
    required this.image,
  });

  final int zoom;
  final int x;
  final int y;
  final ui.Image image;

  String get key => '$zoom/$x/$y';
}

/// The plot: basemap tiles or vector overlay, grid, marker layers, task pins
/// and the north arrow.
///
/// The widget never queries data. It receives the already-decoded map, the
/// markers of the enabled layers, the visible task pins and an optional
/// official [MapConfig]. Tiles and the SVG are fetched through
/// [MapBasemapTileSource] only when they become visible, and the bytes come
/// from the disk cache whenever it has them (the offline path).
///
/// Pointer drags and the wheel feed [controller]; double-click and reset return
/// to zoom-to-fit. Tiles load progressively and never block pin taps.
class MapPlot extends StatefulWidget {
  const MapPlot({
    super.key,
    required this.map,
    required this.controller,
    required this.markers,
    required this.pins,
    this.config,
    this.tileSource,
    this.onPinTap,
    this.selectedPinId,
    this.emptyMessage = 'No coordinates for this map yet.',
    this.onReset,
  });

  final MapDetail map;
  final MapPlotController controller;
  final List<MapMarker> markers;
  final List<MapTaskPin> pins;

  /// Official basemap configuration, or `null` for the schematic plot.
  final MapConfig? config;

  /// Byte source for [config]; `null` disables tile and SVG loading.
  final MapBasemapTileSource? tileSource;

  final ValueChanged<MapTaskPin>? onPinTap;
  final String? selectedPinId;
  final String emptyMessage;
  final VoidCallback? onReset;

  @override
  State<MapPlot> createState() => _MapPlotState();
}

class _MapPlotState extends State<MapPlot> {
  static const int _maxCachedTiles = 240;

  ScaleStartDetails? _gestureStart;
  double _gestureScale = 1;
  Offset _gesturePan = Offset.zero;

  final Map<String, ui.Image> _tiles = <String, ui.Image>{};
  final Set<String> _pendingTiles = <String>{};
  final Set<String> _failedTiles = <String>{};
  List<MapBasemapTile> _tileList = const [];
  ui.Image? _svgImage;
  bool _svgLoading = false;
  bool _svgError = false;
  int _basemapEpoch = 0;
  bool _loadScheduled = false;

  @override
  void initState() {
    super.initState();
    _resetBasemap();
  }

  @override
  void didUpdateWidget(covariant MapPlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.map.id != widget.map.id ||
        oldWidget.config != widget.config ||
        oldWidget.tileSource != widget.tileSource) {
      _resetBasemap();
    }
  }

  @override
  void dispose() {
    _disposeBasemap();
    super.dispose();
  }

  void _disposeBasemap() {
    _basemapEpoch++;
    for (final image in _tiles.values) {
      image.dispose();
    }
    _tiles.clear();
    _pendingTiles.clear();
    _failedTiles.clear();
    _tileList = const [];
    _svgImage?.dispose();
    _svgImage = null;
    _svgLoading = false;
    _svgError = false;
  }

  void _resetBasemap() {
    _disposeBasemap();
    final config = widget.config;
    final source = widget.tileSource;
    if (config == null || source == null || !config.hasBasemap) {
      return;
    }
    if (!config.hasTiles && config.hasSvg) {
      _svgLoading = true;
      unawaited(_loadSvg(config, source));
    }
    _scheduleTileLoads();
  }

  void _scheduleTileLoads() {
    if (_loadScheduled) {
      return;
    }
    final config = widget.config;
    if (config == null || !config.hasTiles || widget.tileSource == null) {
      return;
    }
    _loadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadScheduled = false;
      if (!mounted) {
        return;
      }
      _loadVisibleTiles();
    });
  }

  void _loadVisibleTiles() {
    final config = widget.config;
    final source = widget.tileSource;
    final controller = widget.controller;
    if (config == null ||
        source == null ||
        !config.hasTiles ||
        !controller.isReady) {
      return;
    }
    final projection = config.projection;
    final zoom = projection.nativeZoomFor(controller.scale);
    final range = projection.tileRangeAt(zoom);
    if (range.isEmpty) {
      return;
    }
    final visible = controller.visiblePlotBounds;
    if (visible.isEmpty) {
      return;
    }
    final tileSpan = config.tileSize / projection.scaleAtZoom(zoom);
    if (!tileSpan.isFinite || tileSpan <= 0) {
      return;
    }
    final minX = (visible.minX / tileSpan).floor().clamp(
      range.minX,
      range.maxX,
    );
    final maxX = (visible.maxX / tileSpan).ceil().clamp(range.minX, range.maxX);
    final minY = (visible.minZ / tileSpan).floor().clamp(
      range.minY,
      range.maxY,
    );
    final maxY = (visible.maxZ / tileSpan).ceil().clamp(range.minY, range.maxY);

    var requests = 0;
    for (var x = minX; x <= maxX; x++) {
      for (var y = minY; y <= maxY; y++) {
        if (requests >= _maxCachedTiles) {
          return;
        }
        final key = '$zoom/$x/$y';
        if (_tiles.containsKey(key) ||
            _pendingTiles.contains(key) ||
            _failedTiles.contains(key)) {
          continue;
        }
        _pendingTiles.add(key);
        requests++;
        unawaited(_loadTile(config, source, zoom, x, y, key));
      }
    }
  }

  Future<void> _loadTile(
    MapConfig config,
    MapBasemapTileSource source,
    int zoom,
    int x,
    int y,
    String key,
  ) async {
    final epoch = _basemapEpoch;
    ui.Image? image;
    try {
      final bytes = await source.tile(config, zoom, x, y);
      if (bytes == null || bytes.isEmpty) {
        return;
      }
      image = await _decodeTile(bytes);
    } on Object {
      image = null;
    } finally {
      _pendingTiles.remove(key);
    }
    if (!mounted || epoch != _basemapEpoch) {
      image?.dispose();
      return;
    }
    final decoded = image;
    if (decoded == null) {
      _failedTiles.add(key);
      return;
    }
    setState(() {
      _tiles[key] = decoded;
      // A stable draw order keeps shared tile edges deterministic regardless of
      // which decode finished first.
      final entries = _tiles.entries.toList()
        ..sort((a, b) {
          final byZoom = _tileZoom(a.key).compareTo(_tileZoom(b.key));
          if (byZoom != 0) {
            return byZoom;
          }
          final byY = _tileY(a.key).compareTo(_tileY(b.key));
          return byY != 0 ? byY : _tileX(a.key).compareTo(_tileX(b.key));
        });
      _tileList = [
        for (final entry in entries)
          MapBasemapTile(
            zoom: _tileZoom(entry.key),
            x: _tileX(entry.key),
            y: _tileY(entry.key),
            image: entry.value,
          ),
      ];
      _trimTiles();
    });
  }

  /// Decodes one tile image; a malformed body is a missing tile, not a crash.
  Future<ui.Image?> _decodeTile(List<int> bytes) async {
    final codec = await ui.instantiateImageCodec(
      bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
    );
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
    }
  }

  void _trimTiles() {
    while (_tiles.length > _maxCachedTiles) {
      final oldest = _tiles.keys.first;
      final image = _tiles.remove(oldest);
      image?.dispose();
    }
    if (_tileList.length > _tiles.length) {
      final live = _tiles.keys.toSet();
      _tileList = [
        for (final tile in _tileList)
          if (live.contains(tile.key)) tile,
      ];
    }
  }

  Future<void> _loadSvg(MapConfig config, MapBasemapTileSource source) async {
    final epoch = _basemapEpoch;
    Uint8List? bytes;
    try {
      bytes = await source.svg(config);
    } on Object {
      bytes = null;
    }
    if (!mounted || epoch != _basemapEpoch) {
      return;
    }
    if (bytes == null || bytes.isEmpty) {
      setState(() {
        _svgLoading = false;
        _svgError = true;
      });
      return;
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    final filtered = inlineSvgStyles(extractSvgLayer(text, config.svgLayer));
    final image = await rasterizeSvg(filtered);
    if (!mounted || epoch != _basemapEpoch) {
      image?.dispose();
      return;
    }
    setState(() {
      _svgLoading = false;
      _svgError = image == null;
      _svgImage = image;
    });
  }

  static int _tileZoom(String key) => int.tryParse(key.split('/')[0]) ?? 0;

  static int _tileX(String key) => int.tryParse(key.split('/')[1]) ?? 0;

  static int _tileY(String key) => int.tryParse(key.split('/')[2]) ?? 0;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final map = widget.map;
    final controller = widget.controller;
    final config = widget.config;
    final hasBasemap = config != null && config.hasBasemap;
    final showEmpty = map.isEmpty && !hasBasemap;
    final svgOnly = config != null && !config.hasTiles && config.hasSvg;
    final svgUnavailable = svgOnly && _svgError;
    final svgLoading = svgOnly && _svgLoading;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        controller.updateViewport(size, notify: false);
        _scheduleTileLoads();
        return RepaintBoundary(
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                final factor = math.exp(-event.scrollDelta.dy * 0.0018);
                controller.zoomAt(event.localPosition, factor);
              }
            },
            child: GestureDetector(
              key: const Key('map-plot-gesture'),
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () {
                controller.reset();
                widget.onReset?.call();
              },
              onTapUp: (details) {
                final hits = hitTestPins(
                  details.localPosition,
                  pins: widget.pins,
                  controller: widget.controller,
                );
                if (hits.isEmpty) {
                  return;
                }
                widget.onPinTap?.call(nextPinHit(hits, widget.selectedPinId));
              },
              onScaleStart: (details) {
                _gestureStart = details;
                _gestureScale = controller.scale;
                _gesturePan = controller.pan;
              },
              onScaleUpdate: (details) => _onScaleUpdate(details),
              onScaleEnd: (_) => _gestureStart = null,
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      key: const Key('map-plot-canvas'),
                      size: size,
                      painter: MapPlotPainter(
                        bounds: controller.bounds,
                        viewport: controller.viewport,
                        scale: controller.scale,
                        pan: controller.pan,
                        rotation: hasBasemap
                            ? 0
                            : map.coordinateToCardinalRotation,
                        markers: widget.markers,
                        pins: widget.pins,
                        selectedPinId: widget.selectedPinId,
                        tokens: tokens,
                        projection: controller.projection,
                        config: config,
                        tiles: _tileList,
                        svgImage: _svgImage,
                        svgBounds: config?.projection.svgBounds,
                      ),
                      child: showEmpty
                          ? Center(
                              child: Text(
                                widget.emptyMessage,
                                key: const Key('map-plot-empty'),
                                style: tokens.bodyStyle.copyWith(
                                  color: tokens.muted,
                                ),
                              ),
                            )
                          : const SizedBox.expand(),
                    ),
                    if (svgUnavailable)
                      const _MapStatusNotice(
                        key: Key('map-svg-unavailable'),
                        message: 'Vector basemap unavailable.',
                      ),
                    if (svgLoading)
                      const _MapStatusNotice(
                        key: Key('map-svg-loading'),
                        message: 'Loading vector basemap…',
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final start = _gestureStart;
    if (start == null) {
      return;
    }
    final controller = widget.controller;
    final movedPan = _gesturePan + (details.focalPoint - start.focalPoint);
    controller.setTransform(_gestureScale, movedPan);
    if (details.scale != 1) {
      controller.zoomAt(details.focalPoint, details.scale);
    }
  }
}

/// Every pin under [local], topmost first.
///
/// Point pins within 16 px come first, nearest first, so a marker inside a
/// large walk-in zone stays reachable. Polygons that contain the point follow
/// in reverse paint order (the last painted is the visually topmost). The
/// caller cycles through the list because overlapping areas are common.
List<MapTaskPin> hitTestPins(
  Offset local, {
  required List<MapTaskPin> pins,
  required MapPlotController controller,
  double pointRadius = 16,
}) {
  final points = <(double, MapTaskPin)>[];
  final polygons = <MapTaskPin>[];
  final seen = <String>{};
  for (final pin in pins) {
    final screen = controller.worldToScreen(pin.zone.position);
    final distance = (screen - local).distance;
    if (pin.isPoint && distance <= pointRadius) {
      points.add((distance, pin));
    }
    if (pin.zone.outline.length >= 3) {
      final path = Path();
      for (final (index, point) in pin.zone.outline.indexed) {
        final vertex = controller.worldToScreen(point);
        if (index == 0) {
          path.moveTo(vertex.dx, vertex.dy);
        } else {
          path.lineTo(vertex.dx, vertex.dy);
        }
      }
      path.close();
      if (path.contains(local)) {
        polygons.add(pin);
      }
    }
  }
  points.sort((left, right) => left.$1.compareTo(right.$1));
  final hits = <MapTaskPin>[];
  for (final (_, pin) in points) {
    if (seen.add(pin.id)) hits.add(pin);
  }
  for (final pin in polygons.reversed) {
    if (seen.add(pin.id)) hits.add(pin);
  }
  return hits;
}

/// The next pin when a tap lands on overlapping shapes.
///
/// Repeated taps on the same overlap walk the hit list; a tap elsewhere
/// selects the topmost hit. Keeping this pure makes the cycling testable
/// without a widget.
MapTaskPin nextPinHit(List<MapTaskPin> hits, String? selectedPinId) {
  if (hits.length == 1 || selectedPinId == null) {
    return hits.first;
  }
  final current = hits.indexWhere((pin) => pin.id == selectedPinId);
  if (current < 0) {
    return hits.first;
  }
  return hits[(current + 1) % hits.length];
}

/// Paints the basemap, grid, marker layers and task pins.
///
/// The painter allocates nothing per marker except its path/paint, and it only
/// follows the lists it was given; the screen computes those once per map or
/// filter change, not per frame.
final class MapPlotPainter extends CustomPainter {
  MapPlotPainter({
    required this.bounds,
    required this.viewport,
    required this.scale,
    required this.pan,
    required this.rotation,
    required this.markers,
    required this.pins,
    required this.tokens,
    this.selectedPinId,
    this.projection,
    this.config,
    this.tiles = const [],
    this.svgImage,
    this.svgBounds,
  });

  final MapBounds bounds;
  final Size viewport;
  final double scale;
  final Offset pan;
  final double rotation;
  final List<MapMarker> markers;
  final List<MapTaskPin> pins;
  final AppTokens tokens;
  final String? selectedPinId;

  /// Projects game coordinates into map space; `null` is the schematic plot.
  final MapProjection? projection;

  /// Tile size and zoom metadata of the active basemap.
  final MapConfig? config;

  final List<MapBasemapTile> tiles;
  final ui.Image? svgImage;

  /// Map-space rectangle covered by [svgImage].
  final MapBounds? svgBounds;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = tokens.background);
    if (bounds.isEmpty) {
      return;
    }
    canvas.save();
    canvas.clipRect(rect);
    _paintGrid(canvas, size);
    _paintSvg(canvas);
    _paintTiles(canvas);
    for (final marker in markers) {
      _paintMarker(canvas, marker);
    }
    for (final pin in pins) {
      _paintPin(canvas, pin);
    }
    canvas.restore();
    _paintNorthArrow(canvas, size);
  }

  Offset _toScreen(MapVector3 gamePoint) {
    final point = projection?.project(gamePoint) ?? gamePoint;
    return _toScreenPlot(point);
  }

  Offset _toScreenPlot(MapVector3 plotPoint) {
    final center = Offset(viewport.width / 2, viewport.height / 2);
    return Offset(
      center.dx + (plotPoint.x - bounds.centerX) * scale + pan.dx,
      center.dy + (plotPoint.z - bounds.centerZ) * scale + pan.dy,
    );
  }

  /// Draws the rasterized vector basemap into its configured bounds.
  void _paintSvg(Canvas canvas) {
    final image = svgImage;
    final rectangle = svgBounds;
    if (image == null || rectangle == null || rectangle.isEmpty) {
      return;
    }
    final destination = Rect.fromPoints(
      _toScreenPlot(MapVector3(x: rectangle.minX, y: 0, z: rectangle.minZ)),
      _toScreenPlot(MapVector3(x: rectangle.maxX, y: 0, z: rectangle.maxZ)),
    );
    if (destination.isEmpty) {
      return;
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      destination,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  /// Draws every loaded tile exactly over its map-space extent.
  void _paintTiles(Canvas canvas) {
    final mapConfig = config;
    if (mapConfig == null || tiles.isEmpty) {
      return;
    }
    final paint = Paint()..filterQuality = FilterQuality.low;
    for (final tile in tiles) {
      final span = mapConfig.tileSize / math.pow(2, tile.zoom).toDouble();
      if (!span.isFinite || span <= 0) {
        continue;
      }
      final destination = Rect.fromPoints(
        _toScreenPlot(MapVector3(x: tile.x * span, y: 0, z: tile.y * span)),
        _toScreenPlot(
          MapVector3(x: (tile.x + 1) * span, y: 0, z: (tile.y + 1) * span),
        ),
      );
      if (destination.isEmpty) {
        continue;
      }
      canvas.drawImageRect(
        tile.image,
        Rect.fromLTWH(
          0,
          0,
          tile.image.width.toDouble(),
          tile.image.height.toDouble(),
        ),
        destination,
        paint,
      );
    }
  }

  void _paintGrid(Canvas canvas, Size size) {
    final step = _niceGridStep(52 / scale);
    if (!step.isFinite || step <= 0) {
      return;
    }
    final topLeft = _toScreenPlot(
      MapVector3(
        x: bounds.centerX - (viewport.width / 2 + pan.dx) / scale,
        y: 0,
        z: bounds.centerZ - (viewport.height / 2 + pan.dy) / scale,
      ),
    );
    final bottomRight = _toScreenPlot(
      MapVector3(
        x: bounds.centerX + (viewport.width / 2 - pan.dx) / scale,
        y: 0,
        z: bounds.centerZ + (viewport.height / 2 - pan.dy) / scale,
      ),
    );
    final startX = (topLeft.dx / step).floor() * step;
    final startY = (topLeft.dy / step).floor() * step;
    final gridPaint = Paint()
      ..color = tokens.borderSoft.withValues(alpha: 0.55)
      ..strokeWidth = 1;

    for (var x = startX; x <= bottomRight.dx; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = startY; y <= bottomRight.dy; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final origin = _toScreenPlot(const MapVector3(x: 0, y: 0, z: 0));
    final axisPaint = Paint()
      ..color = tokens.border.withValues(alpha: 0.8)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(origin.dx, 0),
      Offset(origin.dx, size.height),
      axisPaint,
    );
    canvas.drawLine(
      Offset(0, origin.dy),
      Offset(size.width, origin.dy),
      axisPaint,
    );
  }

  void _paintMarker(Canvas canvas, MapMarker marker) {
    final tone = _colorFor(marker.tone);
    if (marker.hasOutline) {
      final path = Path();
      for (final (index, point) in marker.outline.indexed) {
        final screen = _toScreen(point);
        if (index == 0) {
          path.moveTo(screen.dx, screen.dy);
        } else {
          path.lineTo(screen.dx, screen.dy);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = tone.withValues(alpha: 0.10));
      canvas.drawPath(
        path,
        Paint()
          ..color = tone.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    _paintShape(canvas, _toScreen(marker.position), marker.shape, tone, 3.4);
  }

  void _paintPin(Canvas canvas, MapTaskPin pin) {
    final tone = _colorFor(pin.tone);
    if (!pin.isPoint) {
      final path = Path();
      for (final (index, point) in pin.zone.outline.indexed) {
        final screen = _toScreen(point);
        if (index == 0) {
          path.moveTo(screen.dx, screen.dy);
        } else {
          path.lineTo(screen.dx, screen.dy);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = tone.withValues(alpha: 0.14));
      canvas.drawPath(
        path,
        Paint()
          ..color = tone
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    final anchor = _toScreen(pin.zone.position);
    final selected = pin.id == selectedPinId;
    if (selected) {
      canvas.drawCircle(
        anchor,
        11,
        Paint()
          ..color = tokens.text.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    _paintShape(
      canvas,
      anchor,
      MapMarkerShape.diamond,
      tone,
      pin.isPoint ? 5.5 : 3.6,
      outline: tokens.background,
    );
  }

  void _paintShape(
    Canvas canvas,
    Offset center,
    MapMarkerShape shape,
    Color tone,
    double size, {
    Color? outline,
  }) {
    final fill = Paint()..color = tone;
    final border = outline == null
        ? null
        : (Paint()
            ..color = outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2);
    switch (shape) {
      case MapMarkerShape.dot:
        canvas.drawCircle(center, size, fill);
      case MapMarkerShape.ring:
        canvas.drawCircle(
          center,
          size + 1,
          Paint()
            ..color = tone
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      case MapMarkerShape.square:
        final rect = Rect.fromCenter(
          center: center,
          width: size * 1.8,
          height: size * 1.8,
        );
        canvas.drawRect(rect, fill);
        if (border != null) canvas.drawRect(rect, border);
      case MapMarkerShape.diamond:
        final path = _diamond(center, size + 1.6);
        canvas.drawPath(path, fill);
        if (border != null) canvas.drawPath(path, border);
      case MapMarkerShape.triangle:
        final path = Path()
          ..moveTo(center.dx, center.dy - size * 1.4)
          ..lineTo(center.dx + size * 1.3, center.dy + size)
          ..lineTo(center.dx - size * 1.3, center.dy + size)
          ..close();
        canvas.drawPath(path, fill);
        if (border != null) canvas.drawPath(path, border);
      case MapMarkerShape.cross:
        final stroke = Paint()
          ..color = tone
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.square;
        canvas.drawLine(
          center - Offset(size, size),
          center + Offset(size, size),
          stroke,
        );
        canvas.drawLine(
          center - Offset(size, -size),
          center + Offset(size, -size),
          stroke,
        );
    }
  }

  Path _diamond(Offset center, double radius) => Path()
    ..moveTo(center.dx, center.dy - radius)
    ..lineTo(center.dx + radius, center.dy)
    ..lineTo(center.dx, center.dy + radius)
    ..lineTo(center.dx - radius, center.dy)
    ..close();

  void _paintNorthArrow(Canvas canvas, Size size) {
    const radius = 18.0;
    final center = Offset(size.width - 34, 36);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation * math.pi / 180);
    final paint = Paint()
      ..color = tokens.muted
      ..strokeWidth = 1.2;
    canvas.drawLine(const Offset(0, 12), const Offset(0, -9), paint);
    final head = Path()
      ..moveTo(0, -15)
      ..lineTo(5, -6)
      ..lineTo(-5, -6)
      ..close();
    canvas.drawPath(head, Paint()..color = tokens.accent);
    canvas.restore();

    final label = TextPainter(
      text: TextSpan(
        text: 'N',
        style: tokens.labelStyle.copyWith(
          color: tokens.muted,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(
      canvas,
      Offset(center.dx - label.width / 2, center.dy + radius + 4),
    );
  }

  Color _colorFor(MapTone tone) => switch (tone) {
    MapTone.accent => tokens.accent,
    MapTone.info => tokens.info,
    MapTone.success => tokens.success,
    MapTone.danger => tokens.danger,
    MapTone.value => tokens.value,
    MapTone.muted => tokens.muted,
    MapTone.dim => tokens.dim,
  };

  @override
  bool shouldRepaint(covariant MapPlotPainter oldDelegate) {
    return oldDelegate.scale != scale ||
        oldDelegate.pan != pan ||
        oldDelegate.viewport != viewport ||
        oldDelegate.rotation != rotation ||
        oldDelegate.markers != markers ||
        oldDelegate.pins != pins ||
        oldDelegate.selectedPinId != selectedPinId ||
        oldDelegate.tokens != tokens ||
        oldDelegate.projection != projection ||
        oldDelegate.config != config ||
        oldDelegate.tiles != tiles ||
        oldDelegate.svgImage != svgImage ||
        oldDelegate.svgBounds != svgBounds;
  }
}

/// A small centred status notice for a basemap that cannot be drawn.
class _MapStatusNotice extends StatelessWidget {
  const _MapStatusNotice({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          margin: EdgeInsets.all(tokens.spaceLg),
          padding: EdgeInsets.symmetric(
            horizontal: tokens.spaceMd,
            vertical: tokens.spaceSm,
          ),
          decoration: BoxDecoration(
            color: tokens.surface,
            border: Border.all(color: tokens.border),
            borderRadius: BorderRadius.circular(tokens.radiusSm),
          ),
          child: Text(
            message,
            style: tokens.labelStyle.copyWith(color: tokens.muted),
          ),
        ),
      ),
    );
  }
}

/// Picks a 1/2/5 × 10ⁿ world step that renders near [target] pixels.
double _niceGridStep(double target) {
  if (!target.isFinite || target <= 0) {
    return 1;
  }
  final exponent = (math.log(target) / math.ln10).floor();
  final magnitude = math.pow(10, exponent).toDouble();
  for (final multiplier in const [1.0, 2.0, 5.0]) {
    final step = magnitude * multiplier;
    if (step >= target) {
      return step;
    }
  }
  return magnitude * 10;
}
