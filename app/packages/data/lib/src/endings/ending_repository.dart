import 'dart:convert';

import 'ending_models.dart';

/// Loads the JSON text of the bundled ending asset.
///
/// The data package is pure Dart, so it cannot read Flutter's asset bundle.
/// The app shell supplies a `rootBundle` loader; tests supply a string.
typedef EndingSourceLoader = Future<String> Function();

/// Why an ending asset was rejected.
enum EndingAssetProblem {
  /// The loader threw before any JSON was available.
  unreadable,

  /// The body is not valid JSON.
  malformedJson,

  /// A required object, list or scalar has the wrong shape.
  malformedStructure,

  /// Two endings share an id.
  duplicateEndingId,

  /// Two steps share an id, or one phase repeats an id.
  duplicateStepId,

  /// A name, title, tagline or summary is empty.
  emptyLabel,

  /// An ending has no phases, or a phase has no steps.
  emptyContent,

  /// The catalog has no endings at all.
  emptyCatalog,
}

/// A typed explanation for a rejected ending asset.
///
/// The feature layer renders [message] and [problem] instead of a raw
/// [FormatException], so a bundled-asset defect is distinguishable from a
/// database or profile error.
final class EndingAssetException implements Exception {
  const EndingAssetException({
    required this.problem,
    required this.message,
    this.path,
  });

  final EndingAssetProblem problem;

  /// Human-readable explanation, safe to show in the UI.
  final String message;

  /// JSON path of the offending value, when known.
  final String? path;

  @override
  String toString() {
    final location = path == null ? '' : ' at $path';
    return 'EndingAssetException(${problem.name})$location: $message';
  }
}

/// Loads, parses and validates the ending asset exactly once.
///
/// No network access happens here: [loadSource] is the injected seam, and the
/// production app passes Flutter's asset bundle. Validation rejects an asset
/// that the UI could not render coherently — duplicate ids, empty labels, and
/// a path without phases or steps — with an [EndingAssetException] carrying a
/// [EndingAssetProblem] the screen can explain.
final class EndingRepository {
  EndingRepository({required this.loadSource});

  /// Where the JSON text comes from. Called at most once per successful load.
  final EndingSourceLoader loadSource;

  EndingCatalog? _cached;
  Future<EndingCatalog>? _inFlight;

  /// The last successfully parsed catalog, or `null` before the first load.
  EndingCatalog? get cached => _cached;

  /// Parses the asset, caching success and sharing one in-flight load.
  ///
  /// A failed load is not cached, so a retry after an unreadable asset runs the
  /// loader again.
  Future<EndingCatalog> load() {
    final cached = _cached;
    if (cached != null) {
      return Future.value(cached);
    }
    final running = _inFlight;
    if (running != null) {
      return running;
    }
    final future = _load();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
  }

  Future<EndingCatalog> _load() async {
    final String source;
    try {
      source = await loadSource();
    } on EndingAssetException {
      rethrow;
    } on Object catch (error) {
      throw EndingAssetException(
        problem: EndingAssetProblem.unreadable,
        message: 'The bundled ending guide could not be read: $error',
      );
    }
    final catalog = parseEndingCatalog(source);
    _cached = catalog;
    return catalog;
  }
}

/// Parses and validates an ending asset body.
///
/// Exposed separately so the tests and a future asset check can validate the
/// real file without constructing a loader.
EndingCatalog parseEndingCatalog(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException catch (error) {
    throw EndingAssetException(
      problem: EndingAssetProblem.malformedJson,
      message: 'The ending asset is not valid JSON: ${error.message}',
    );
  }

  final root = _object(decoded, r'$');
  final source = _label(root['source'], r'$.source');
  final sourceName = _label(root['sourceName'], r'$.sourceName');
  final attribution = _label(root['attribution'], r'$.attribution');

  final rawEndings = root['endings'];
  if (rawEndings is! List<Object?> || rawEndings.isEmpty) {
    throw const EndingAssetException(
      problem: EndingAssetProblem.emptyCatalog,
      message: 'The ending asset must contain at least one ending.',
      path: r'$.endings',
    );
  }

  final endingIds = <String>{};
  final stepIds = <String>{};
  final endings = <EndingDefinition>[];

  for (var index = 0; index < rawEndings.length; index++) {
    final path =
        r'$.endings['
        '$index]';
    final entry = _object(rawEndings[index], path);
    final id = _label(entry['id'], '$path.id');
    if (!endingIds.add(id)) {
      throw EndingAssetException(
        problem: EndingAssetProblem.duplicateEndingId,
        message: 'The ending id "$id" appears more than once.',
        path: '$path.id',
      );
    }

    final rawPhases = entry['phases'];
    if (rawPhases is! List<Object?> || rawPhases.isEmpty) {
      throw EndingAssetException(
        problem: EndingAssetProblem.emptyContent,
        message: 'Ending "$id" must have at least one phase.',
        path: '$path.phases',
      );
    }

    final phaseIds = <String>{};
    final phases = <EndingPhase>[];
    for (var phaseIndex = 0; phaseIndex < rawPhases.length; phaseIndex++) {
      final phasePath = '$path.phases[$phaseIndex]';
      final phase = _object(rawPhases[phaseIndex], phasePath);
      final phaseId = _label(phase['id'], '$phasePath.id');
      if (!phaseIds.add(phaseId)) {
        throw EndingAssetException(
          problem: EndingAssetProblem.duplicateStepId,
          message: 'Ending "$id" repeats the phase id "$phaseId".',
          path: '$phasePath.id',
        );
      }
      final phaseName = _label(phase['name'], '$phasePath.name');

      final rawSteps = phase['steps'];
      if (rawSteps is! List<Object?> || rawSteps.isEmpty) {
        throw EndingAssetException(
          problem: EndingAssetProblem.emptyContent,
          message: 'Phase "$phaseId" of "$id" must have at least one step.',
          path: '$phasePath.steps',
        );
      }

      final steps = <EndingStep>[];
      for (var stepIndex = 0; stepIndex < rawSteps.length; stepIndex++) {
        final stepPath = '$phasePath.steps[$stepIndex]';
        final step = _object(rawSteps[stepIndex], stepPath);
        final stepId = _label(step['id'], '$stepPath.id');
        if (!stepIds.add(stepId)) {
          throw EndingAssetException(
            problem: EndingAssetProblem.duplicateStepId,
            message: 'The step id "$stepId" appears more than once.',
            path: '$stepPath.id',
          );
        }
        steps.add(
          EndingStep(
            id: stepId,
            title: _label(step['title'], '$stepPath.title'),
          ),
        );
      }

      phases.add(EndingPhase(id: phaseId, name: phaseName, steps: steps));
    }

    endings.add(
      EndingDefinition(
        id: id,
        name: _label(entry['name'], '$path.name'),
        tagline: _label(entry['tagline'], '$path.tagline'),
        allies: _labels(entry['allies'], '$path.allies'),
        summary: _label(entry['summary'], '$path.summary'),
        sourceUrl: _label(entry['sourceUrl'], '$path.sourceUrl'),
        phases: phases,
      ),
    );
  }

  return EndingCatalog(
    source: source,
    sourceName: sourceName,
    attribution: attribution,
    endings: endings,
  );
}

Map<Object?, Object?> _object(Object? value, String path) {
  if (value is Map<Object?, Object?>) {
    return value;
  }
  throw EndingAssetException(
    problem: EndingAssetProblem.malformedStructure,
    message: 'Expected a JSON object.',
    path: path,
  );
}

String _label(Object? value, String path) {
  if (value is String && value.trim().isNotEmpty) {
    return value;
  }
  throw EndingAssetException(
    problem: EndingAssetProblem.emptyLabel,
    message: 'Expected a non-empty string.',
    path: path,
  );
}

List<String> _labels(Object? value, String path) {
  if (value is! List<Object?>) {
    throw EndingAssetException(
      problem: EndingAssetProblem.malformedStructure,
      message: 'Expected a list of names.',
      path: path,
    );
  }
  final labels = <String>[];
  for (var index = 0; index < value.length; index++) {
    labels.add(_label(value[index], '$path[$index]'));
  }
  return labels;
}
