import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../theme/app_tokens.dart';
import 'map_layers.dart';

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

  /// The world rectangle the plot fits and clamps to.
  MapBounds get bounds => _bounds;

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

  /// Replaces the content bounds and fits them again.
  void setBounds(MapBounds bounds) {
    if (bounds == _bounds) {
      return;
    }
    _bounds = bounds;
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

  /// Projects a world point into viewport pixels.
  Offset worldToScreen(MapVector3 point) {
    if (_viewport.isEmpty) {
      return Offset.zero;
    }
    final center = Offset(_viewport.width / 2, _viewport.height / 2);
    return Offset(
      center.dx + (point.x - _bounds.centerX) * _scale + _pan.dx,
      center.dy + (point.z - _bounds.centerZ) * _scale + _pan.dy,
    );
  }

  /// Projects a viewport pixel back into world space (elevation `0`).
  MapVector3 screenToWorld(Offset point) {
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

  /// The world rectangle currently visible in the viewport.
  MapBounds get visibleBounds {
    if (!isReady) {
      return MapBounds.empty;
    }
    final topLeft = screenToWorld(Offset.zero);
    final bottomRight = screenToWorld(
      Offset(_viewport.width, _viewport.height),
    );
    return MapBounds(
      minX: topLeft.x,
      minZ: topLeft.z,
      maxX: bottomRight.x,
      maxZ: bottomRight.z,
    );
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

/// The schematic plot: grid, marker layers, task pins and the north arrow.
///
/// The widget never loads data. It receives the already-decoded map, the
/// markers of the enabled layers and the visible task pins, then paints them
/// with [MapPlotPainter]. Pointer drags and the wheel feed [controller];
/// double-click and the reset control return to zoom-to-fit.
class MapPlot extends StatefulWidget {
  const MapPlot({
    super.key,
    required this.map,
    required this.controller,
    required this.markers,
    required this.pins,
    this.onPinTap,
    this.selectedPinId,
    this.emptyMessage = 'No coordinates for this map yet.',
    this.onReset,
  });

  final MapDetail map;
  final MapPlotController controller;
  final List<MapMarker> markers;
  final List<MapTaskPin> pins;
  final ValueChanged<MapTaskPin>? onPinTap;
  final String? selectedPinId;
  final String emptyMessage;
  final VoidCallback? onReset;

  @override
  State<MapPlot> createState() => _MapPlotState();
}

class _MapPlotState extends State<MapPlot> {
  ScaleStartDetails? _gestureStart;
  double _gestureScale = 1;
  Offset _gesturePan = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final map = widget.map;
    final controller = widget.controller;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        controller.updateViewport(size, notify: false);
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
                final pin = _pinAt(details.localPosition);
                if (pin != null) {
                  widget.onPinTap?.call(pin);
                }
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
                builder: (context, _) => CustomPaint(
                  key: const Key('map-plot-canvas'),
                  size: size,
                  painter: MapPlotPainter(
                    bounds: controller.bounds,
                    viewport: controller.viewport,
                    scale: controller.scale,
                    pan: controller.pan,
                    rotation: map.coordinateToCardinalRotation,
                    markers: widget.markers,
                    pins: widget.pins,
                    selectedPinId: widget.selectedPinId,
                    tokens: tokens,
                  ),
                  child: map.isEmpty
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
              ),
            ),
          ),
        );
      },
    );
  }

  MapTaskPin? _pinAt(Offset local) {
    MapTaskPin? best;
    var bestDistance = 16.0;
    for (final pin in widget.pins) {
      if (pin.zone.outline.length >= 3) {
        final path = Path();
        for (final (index, point) in pin.zone.outline.indexed) {
          final screen = widget.controller.worldToScreen(point);
          if (index == 0) {
            path.moveTo(screen.dx, screen.dy);
          } else {
            path.lineTo(screen.dx, screen.dy);
          }
        }
        path.close();
        if (path.contains(local)) {
          return pin;
        }
      }
      final screen = widget.controller.worldToScreen(pin.zone.position);
      final distance = (screen - local).distance;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = pin;
      }
    }
    return best;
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

/// Paints the world grid, marker layers and task pins.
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
    for (final marker in markers) {
      _paintMarker(canvas, marker);
    }
    for (final pin in pins) {
      _paintPin(canvas, pin);
    }
    canvas.restore();
    _paintNorthArrow(canvas, size);
  }

  Offset _toScreen(MapVector3 point) {
    final center = Offset(viewport.width / 2, viewport.height / 2);
    return Offset(
      center.dx + (point.x - bounds.centerX) * scale + pan.dx,
      center.dy + (point.z - bounds.centerZ) * scale + pan.dy,
    );
  }

  void _paintGrid(Canvas canvas, Size size) {
    final step = _niceGridStep(52 / scale);
    if (!step.isFinite || step <= 0) {
      return;
    }
    final topLeft = _toScreen(
      MapVector3(
        x: bounds.centerX - (viewport.width / 2 + pan.dx) / scale,
        y: 0,
        z: bounds.centerZ - (viewport.height / 2 + pan.dy) / scale,
      ),
    );
    final bottomRight = _toScreen(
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

    final origin = _toScreen(const MapVector3(x: 0, y: 0, z: 0));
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
        oldDelegate.tokens != tokens;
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
