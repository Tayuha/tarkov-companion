import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:xml/xml.dart';

/// Keeps only the SVG layers that belong to [layerId].
///
/// The upstream SVGs wrap each floor or overlay in a top-level `<g id="...">`.
/// tarkov.dev keeps the group whose id equals the map's `svgLayer` plus any
/// group carrying `data-keep-with-group="<svgLayer>"`, and hides the rest. It
/// preserves `<defs>`, `<style>`, gradients and clip paths, because the kept
/// groups reference them.
///
/// [layerId] is required: without it the whole document is returned unchanged,
/// which is the safest behaviour for an unknown file.
String extractSvgLayer(String svg, String? layerId) {
  if (layerId == null || layerId.isEmpty) {
    return svg;
  }
  final XmlDocument document;
  try {
    document = XmlDocument.parse(svg);
  } on XmlException {
    return svg;
  }
  final root = document.rootElement;
  final children = root.children.whereType<XmlElement>().toList();
  final groups = [
    for (final child in children)
      if (child.name.local == 'g') child,
  ];
  final hasLayer = groups.any(
    (group) =>
        group.getAttribute('id') == layerId ||
        group.getAttribute('data-keep-with-group') == layerId,
  );
  if (!hasLayer) {
    // A renamed or newer file: keep everything rather than an empty basemap.
    return svg;
  }
  for (final child in groups) {
    final id = child.getAttribute('id');
    final keepWith = child.getAttribute('data-keep-with-group');
    if (id != layerId && keepWith != layerId) {
      child.remove();
    }
  }
  return document.toXmlString();
}

/// The intrinsic size of an SVG document's root `viewBox`.
///
/// Falls back to the root `width`/`height` attributes and finally to
/// [fallback], so a document without a viewBox still has a sensible aspect.
ui.Size? svgViewBoxSize(String svg, {ui.Size? fallback}) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(svg);
  } on XmlException {
    return fallback;
  }
  final root = document.rootElement;
  final viewBox = root.getAttribute('viewBox');
  if (viewBox != null) {
    final parts = viewBox
        .trim()
        .split(RegExp(r'[\s,]+'))
        .map(double.tryParse)
        .toList();
    if (parts.length == 4 &&
        parts[2] != null &&
        parts[3] != null &&
        parts[2]! > 0 &&
        parts[3]! > 0) {
      return ui.Size(parts[2]!, parts[3]!);
    }
  }
  final width = double.tryParse(root.getAttribute('width') ?? '');
  final height = double.tryParse(root.getAttribute('height') ?? '');
  if (width != null && height != null && width > 0 && height > 0) {
    return ui.Size(width, height);
  }
  return fallback;
}

/// Inlines the simple class rules of the SVG's `<style>` block.
///
/// The upstream maps style every shape through classes such as `.land` and
/// `.building`. flutter_svg does not implement CSS selectors (it would paint
/// every classed shape black), but it does understand presentation attributes.
/// Converting the rules to `fill`/`stroke`/... attributes before rasterizing
/// keeps the official palette. Rules the renderer cannot express (for example
/// `filter`) are ignored, and an element's own attributes and inline style win.
String inlineSvgStyles(String svg) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(svg);
  } on XmlException {
    return svg;
  }
  final styleElements = document.descendants
      .whereType<XmlElement>()
      .where((element) => element.name.local == 'style')
      .toList();
  if (styleElements.isEmpty) {
    return svg;
  }
  final rules = <String, Map<String, String>>{};
  for (final element in styleElements) {
    for (final match in _classRule.allMatches(element.innerText)) {
      final declarations = <String, String>{};
      for (final declaration in _declaration.allMatches(match.group(2)!)) {
        final property = declaration.group(1)!.toLowerCase();
        if (!_inlineProperties.contains(property)) {
          continue;
        }
        declarations[property] = declaration.group(2)!.trim();
      }
      if (declarations.isNotEmpty) {
        rules[match.group(1)!] = declarations;
      }
    }
    element.remove();
  }
  if (rules.isEmpty) {
    return document.toXmlString();
  }
  for (final element in document.descendants.whereType<XmlElement>()) {
    final classes = element.getAttribute('class');
    if (classes == null || classes.trim().isEmpty) {
      continue;
    }
    final inline = element.getAttribute('style') ?? '';
    for (final name in classes.split(RegExp(r'\s+'))) {
      final declarations = rules[name];
      if (declarations == null) {
        continue;
      }
      for (final entry in declarations.entries) {
        if (element.getAttribute(entry.key) != null ||
            inline.contains('${entry.key}:')) {
          continue;
        }
        element.setAttribute(entry.key, entry.value);
      }
    }
  }
  return document.toXmlString();
}

const _inlineProperties = <String>{
  'fill',
  'fill-opacity',
  'stroke',
  'stroke-opacity',
  'stroke-width',
  'stroke-dasharray',
  'stroke-miterlimit',
  'stroke-linecap',
  'stroke-linejoin',
  'opacity',
};

final _classRule = RegExp(r'\.([A-Za-z0-9_-]+)\s*\{([^}]*)\}');
final _declaration = RegExp(r'([A-Za-z-]+)\s*:\s*([^;]+)');

/// Rasterizes [svg] once into a [ui.Image], bounded by [maxDimension].
///
/// The image is drawn by the plot painter with a destination rectangle, so
/// panning and zooming never re-rasterize the vector source. The caller owns
/// the returned image and must dispose it.
Future<ui.Image?> rasterizeSvg(String svg, {double maxDimension = 1600}) async {
  final PictureInfo info;
  try {
    info = await vg.loadPicture(SvgStringLoader(svg), null);
  } on Object {
    return null;
  }
  final size = info.size;
  if (!size.width.isFinite ||
      !size.height.isFinite ||
      size.width <= 0 ||
      size.height <= 0) {
    info.picture.dispose();
    return null;
  }
  final longest = math.max(size.width, size.height);
  final scale = longest > maxDimension ? maxDimension / longest : 1.0;
  final width = math.max(1, (size.width * scale).round());
  final height = math.max(1, (size.height * scale).round());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.scale(scale);
  canvas.drawPicture(info.picture);
  final recorded = recorder.endRecording();
  try {
    return await recorded.toImage(width, height);
  } on Object {
    return null;
  } finally {
    recorded.dispose();
    info.picture.dispose();
  }
}
