/// The quest chain around one quest, derived from `taskRequirements`.
///
/// A quest's prerequisites are the `taskRequirements` entries on its own
/// payload; its dependents are the quests in the current dataset that list it
/// as a prerequisite. Nothing is inferred beyond those two directions, so a
/// quest with neither has an empty chain and the detail view omits the section.
///
/// The chain is a read model only: it carries the profile's recorded state and
/// the derived availability for every node, but it never writes progress and
/// never changes the catalog query behaviour.
library;

import 'quest_availability.dart';
import 'quest_query.dart';

/// One quest in a [QuestChain].
final class QuestChainNode {
  const QuestChainNode({
    required this.questId,
    required this.name,
    required this.recordedState,
    required this.availability,
  });

  final String questId;
  final String name;

  /// The profile's recorded state, or [QuestProgressState.notStarted].
  final QuestProgressState recordedState;

  /// The derived availability for the profile, or `null` when the chain was
  /// read without a profile (there is then no level or progress to derive
  /// from).
  final QuestAvailability? availability;

  /// Whether a direct prerequisite gate is currently unmet.
  bool get isLocked => availability?.isLocked ?? false;

  @override
  String toString() =>
      'QuestChainNode($questId, ${recordedState.name}, '
      '${availability?.name ?? 'unknown'})';
}

/// The previous, current and next quests of one node in the requirement graph.
final class QuestChain {
  const QuestChain({
    required this.previous,
    required this.current,
    required this.next,
  });

  /// Direct prerequisites that exist in the active dataset, in requirement
  /// order. Missing prerequisites are omitted rather than invented.
  final List<QuestChainNode> previous;

  final QuestChainNode current;

  /// Quests whose requirements name [current], ordered by normalized name.
  final List<QuestChainNode> next;

  /// Whether there is at least one neighbour to draw.
  ///
  /// A quest with no prerequisites and no dependents is not a chain; the
  /// detail view uses this to omit the section entirely.
  bool get isLinked => previous.isNotEmpty || next.isNotEmpty;

  /// Every node from previous to next, in reading order.
  List<QuestChainNode> get nodes =>
      List.unmodifiable([...previous, current, ...next]);

  @override
  String toString() =>
      'QuestChain(${previous.length} previous, ${next.length} next)';
}
