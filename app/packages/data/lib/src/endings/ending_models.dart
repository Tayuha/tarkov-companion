/// Typed definitions for the four Tarkov endings.
///
/// The content is a concise, translated summary of the public TarkovProject
/// storyline guide. A definition is immutable and carries no widget, colour or
/// localised formatting data; the feature layer renders it.
library;

/// One factual step in an ending guide.
final class EndingStep {
  const EndingStep({required this.id, required this.title});

  /// Stable id (`<ending>-<phase>-<n>`), independent of later label edits.
  final String id;

  /// Short English label translated from the guide's table of contents.
  final String title;

  @override
  bool operator ==(Object other) =>
      other is EndingStep && other.id == id && other.title == title;

  @override
  int get hashCode => Object.hash(id, title);

  @override
  String toString() => 'EndingStep($id, $title)';
}

/// One phase of an ending guide, holding an ordered step list.
final class EndingPhase {
  EndingPhase({
    required this.id,
    required this.name,
    required List<EndingStep> steps,
  }) : steps = List.unmodifiable(steps);

  /// Stable phase id (`prep`, `keycard`, `req`, `escape`, `final`).
  final String id;

  /// Short English phase name.
  final String name;

  /// Ordered steps in this phase.
  final List<EndingStep> steps;

  /// Number of steps in the phase.
  int get total => steps.length;

  @override
  String toString() => 'EndingPhase($id, $name, ${steps.length} steps)';
}

/// One ending path: display metadata, allies and the five guide phases.
final class EndingDefinition {
  EndingDefinition({
    required this.id,
    required this.name,
    required this.tagline,
    required List<String> allies,
    required this.summary,
    required this.sourceUrl,
    required List<EndingPhase> phases,
  }) : allies = List.unmodifiable(allies),
       phases = List.unmodifiable(phases);

  /// Stable ending id (`survivor`, `savior`, `fallen`, `debtor`).
  final String id;

  /// Display name.
  final String name;

  /// One-line pitch shown on the ending card.
  final String tagline;

  /// Traders or characters the path depends on.
  final List<String> allies;

  /// Short factual summary of what the path requires.
  final String summary;

  /// The path's page on TarkovProject, opened only when the user clicks.
  final String sourceUrl;

  /// The five guide phases, in order.
  final List<EndingPhase> phases;

  /// Every step across all phases, in guide order.
  List<EndingStep> get steps =>
      List.unmodifiable([for (final phase in phases) ...phase.steps]);

  /// Total steps in the path.
  int get totalSteps => phases.fold(0, (sum, phase) => sum + phase.total);

  /// Every stable step id in the path.
  Set<String> get stepIds => {for (final step in steps) step.id};

  @override
  String toString() => 'EndingDefinition($id, $name, $totalSteps steps)';
}

/// The complete bundled ending catalog.
final class EndingCatalog {
  EndingCatalog({
    required this.source,
    required this.sourceName,
    required this.attribution,
    required List<EndingDefinition> endings,
  }) : endings = List.unmodifiable(endings),
       _byId = {for (final ending in endings) ending.id: ending};

  /// The overview page credited in the tab footer.
  final String source;

  /// Display name of the source project.
  final String sourceName;

  /// Short attribution sentence shown with the source link.
  final String attribution;

  /// The four paths, in the asset's order.
  final List<EndingDefinition> endings;

  final Map<String, EndingDefinition> _byId;

  /// Looks up a path by id; `null` when unknown.
  EndingDefinition? byId(String endingId) => _byId[endingId];

  /// The first path, which the wide layout selects initially.
  EndingDefinition? get first => endings.isEmpty ? null : endings.first;

  /// Total steps across every path.
  int get totalSteps =>
      endings.fold(0, (sum, ending) => sum + ending.totalSteps);

  @override
  String toString() => 'EndingCatalog(${endings.length} endings)';
}
