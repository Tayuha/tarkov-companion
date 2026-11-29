import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../catalog/focus_ring.dart';
import '../common/upstream_status.dart';
import '../theme/app_primitives.dart';
import '../theme/app_tokens.dart';
import 'quest_detail_screen.dart';
import 'quest_list_screen.dart';

/// Builds the optional location panel for the selected quest.
///
/// The map workstream (task 2.7) supplies this; the quest workspace only owns
/// the seam and never draws a map itself.
typedef QuestLocationPanelBuilder = Widget Function(String questId);

/// The Quests destination: a split list and detail at wide widths.
///
/// At 1600 logical pixels and wider the workspace shows three columns — an
/// 84 px trader strip, a 580 px quest list and the selected quest detail (up to
/// 1152 px) — with no route push. Below 1600 it renders the existing
/// [QuestListScreen] unchanged and forwards a row tap to [onQuestSelected], so
/// the shell keeps the pushed detail flow.
///
/// Selection lives here. The first available quest is selected on open (or
/// [initialQuestId] when supplied); tapping a row or a chain node replaces the
/// detail in place, and Escape clears it to the keyed empty state. The list is
/// the same [QuestListScreen] instance across selections, so its scroll
/// position, filters, search text and pagination survive.
class QuestWorkspace extends StatefulWidget {
  const QuestWorkspace({
    super.key,
    required this.repository,
    required this.catalog,
    this.profileId,
    this.onQuestSelected,
    this.upstreamCheck,
    this.pageSize = 50,
    this.searchDebounce = const Duration(milliseconds: 300),
    this.traderOptions = const [],
    this.mapOptions = const [],
    this.initialQuestId,
    this.locationPanelBuilder,
  });

  /// The content width at which the split layout starts.
  static const double splitBreakpoint = 1600;

  /// Width of the trader initials strip.
  static const double traderStripWidth = 84;

  /// Width of the task list column.
  static const double listWidth = 580;

  /// The widest the detail pane grows, matching the 1920 concept.
  static const double maxDetailWidth = 1152;

  final QuestRepository repository;
  final CatalogRepository catalog;

  /// The profile whose progress and availability are shown.
  final String? profileId;

  /// Narrow-layout fallback: called when a row is tapped below the breakpoint.
  /// The shell owns the pushed detail route. It is never called in the split
  /// layout, where selection stays in this widget.
  final ValueChanged<String>? onQuestSelected;

  final UpstreamCheck? upstreamCheck;

  /// Rows requested per page in the embedded list.
  final int pageSize;

  /// Search debounce passed through to [QuestListScreen].
  final Duration searchDebounce;

  /// Traders offered by the list filter; the strip also uses these labels.
  final List<QuestFilterOption> traderOptions;

  /// Maps offered by the list filter.
  final List<QuestFilterOption> mapOptions;

  /// Selects this quest on open instead of the first available one.
  final String? initialQuestId;

  /// Optional location panel builder; the returned widget is passed to
  /// [QuestDetailView.locationPanel] for the selected quest.
  final QuestLocationPanelBuilder? locationPanelBuilder;

  @override
  State<QuestWorkspace> createState() => _QuestWorkspaceState();
}

class _QuestWorkspaceState extends State<QuestWorkspace> {
  String? _selectedQuestId;
  String? _traderId;
  List<QuestFilterOption> _traders = const [];
  Map<String, int> _openCounts = const {};
  bool _autoSelectDone = false;
  int _metaGeneration = 0;

  @override
  void initState() {
    super.initState();
    _selectedQuestId = widget.initialQuestId;
    _loadTraderMeta();
    if (_selectedQuestId == null) {
      unawaited(_selectInitial());
    } else {
      _autoSelectDone = true;
    }
  }

  @override
  void didUpdateWidget(covariant QuestWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.profileId != widget.profileId ||
        oldWidget.traderOptions != widget.traderOptions) {
      _loadTraderMeta();
    }
    if (oldWidget.repository != widget.repository ||
        oldWidget.profileId != widget.profileId) {
      _selectedQuestId = widget.initialQuestId;
      _autoSelectDone = _selectedQuestId != null;
      if (!_autoSelectDone) {
        unawaited(_selectInitial());
      }
    } else if (widget.initialQuestId != oldWidget.initialQuestId &&
        widget.initialQuestId != null) {
      _selectedQuestId = widget.initialQuestId;
      _autoSelectDone = true;
    }
  }

  /// Selects the first available quest, falling back to the first catalog row.
  ///
  /// Runs once. Clearing the selection with Escape never re-triggers it.
  Future<void> _selectInitial() async {
    if (_autoSelectDone) {
      return;
    }
    _autoSelectDone = true;
    String? id;
    try {
      final profileId = widget.profileId;
      if (profileId != null) {
        final available = await widget.repository.availableQuests(profileId);
        if (available.isNotEmpty) {
          id = available.first.id;
        }
      }
      if (id == null) {
        final page = await widget.repository.query(
          QuestQuery(limit: 1, profileId: profileId),
        );
        if (page.quests.isNotEmpty) {
          id = page.quests.first.id;
        }
      }
    } on Object {
      id = null;
    }
    if (!mounted || _selectedQuestId != null) {
      return;
    }
    setState(() => _selectedQuestId = id);
  }

  /// Loads the trader labels and the open-quest counts for the strip.
  ///
  /// With a profile, "open" means available or in progress: completed, failed
  /// and locked quests are closed. Without a profile no progress exists, so
  /// every quest counts. A read failure leaves the labels usable without
  /// counts instead of failing the whole workspace.
  Future<void> _loadTraderMeta() async {
    final generation = ++_metaGeneration;
    List<QuestFilterOption> traders;
    try {
      if (widget.traderOptions.isNotEmpty) {
        traders = widget.traderOptions;
      } else {
        final labels = await widget.repository.traderLabels();
        traders = [
          for (final label in labels)
            QuestFilterOption(id: label.id, label: label.name),
        ];
      }
    } on Object {
      traders = const [];
    }

    Map<String, int> counts = const {};
    try {
      final profileId = widget.profileId;
      if (profileId != null) {
        final statuses = await widget.repository.statuses(profileId);
        final open = <String, int>{for (final trader in traders) trader.id: 0};
        for (final status in statuses) {
          final traderId = status.traderId;
          if (traderId == null) {
            continue;
          }
          if (status.availability.isAvailable ||
              status.availability.isInProgress) {
            open[traderId] = (open[traderId] ?? 0) + 1;
          }
        }
        counts = open;
      } else {
        final open = <String, int>{};
        for (final trader in traders) {
          open[trader.id] = await widget.repository.count(
            QuestQuery(filters: QuestFilters(traderId: trader.id), limit: 1),
          );
        }
        counts = open;
      }
    } on Object {
      counts = const {};
    }

    if (!mounted || generation != _metaGeneration) {
      return;
    }
    setState(() {
      _traders = traders;
      _openCounts = counts;
    });
  }

  void _selectQuest(String questId) {
    if (_selectedQuestId == questId) {
      return;
    }
    setState(() => _selectedQuestId = questId);
  }

  void _clearSelection() {
    if (_selectedQuestId == null) {
      return;
    }
    setState(() => _selectedQuestId = null);
  }

  void _setTrader(String? id) {
    final next = id == null || id.trim().isEmpty ? null : id.trim();
    if (next == _traderId) {
      return;
    }
    setState(() => _traderId = next);
  }

  void _toggleTrader(String id) {
    _setTrader(_traderId == id ? null : id);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.escape):
            _ClearQuestSelectionIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ClearQuestSelectionIntent:
              CallbackAction<_ClearQuestSelectionIntent>(
                onInvoke: (_) {
                  _clearSelection();
                  return null;
                },
              ),
        },
        child: Material(
          type: MaterialType.transparency,
          child: ColoredBox(
            key: const Key('quest-workspace'),
            color: tokens.background,
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < QuestWorkspace.splitBreakpoint) {
                  return _buildNarrow();
                }
                return _buildWide(constraints.maxWidth);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNarrow() {
    return QuestListScreen(
      key: const Key('quest-workspace-list'),
      repository: widget.repository,
      profileId: widget.profileId,
      onQuestSelected: widget.onQuestSelected,
      pageSize: widget.pageSize,
      searchDebounce: widget.searchDebounce,
      traderOptions: widget.traderOptions,
      mapOptions: widget.mapOptions,
      upstreamCheck: widget.upstreamCheck,
      selectedQuestId: _selectedQuestId,
      traderId: _traderId,
      onTraderChanged: _setTrader,
    );
  }

  Widget _buildWide(double width) {
    final detailWidth =
        (width - QuestWorkspace.traderStripWidth - QuestWorkspace.listWidth)
            .clamp(0.0, QuestWorkspace.maxDetailWidth);
    final total =
        QuestWorkspace.traderStripWidth +
        QuestWorkspace.listWidth +
        detailWidth;
    return Center(
      child: SizedBox(
        width: total,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: QuestWorkspace.traderStripWidth,
              child: _TraderStrip(
                key: const Key('quest-workspace-trader-strip'),
                traders: _traders,
                counts: _openCounts,
                selectedTraderId: _traderId,
                onTraderTap: _toggleTrader,
                onAllTap: () => _setTrader(null),
              ),
            ),
            SizedBox(
              width: QuestWorkspace.listWidth,
              child: QuestListScreen(
                key: const Key('quest-workspace-list'),
                repository: widget.repository,
                profileId: widget.profileId,
                onQuestSelected: _selectQuest,
                pageSize: widget.pageSize,
                searchDebounce: widget.searchDebounce,
                traderOptions: widget.traderOptions,
                mapOptions: widget.mapOptions,
                upstreamCheck: widget.upstreamCheck,
                selectedQuestId: _selectedQuestId,
                traderId: _traderId,
                onTraderChanged: _setTrader,
              ),
            ),
            SizedBox(
              width: detailWidth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: AppTokens.of(context).border),
                  ),
                ),
                child: _buildDetail(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetail() {
    final questId = _selectedQuestId;
    if (questId == null) {
      return const _WorkspaceEmptyState();
    }
    return QuestDetailView(
      key: const Key('quest-workspace-detail'),
      repository: widget.repository,
      catalog: widget.catalog,
      questId: questId,
      profileId: widget.profileId,
      showChain: true,
      onQuestSelected: _selectQuest,
      locationPanel: widget.locationPanelBuilder?.call(questId),
    );
  }
}

/// The keyed empty pane shown after Escape clears the selection.
class _WorkspaceEmptyState extends StatelessWidget {
  const _WorkspaceEmptyState();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          key: const Key('quest-workspace-empty'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.chevron_left, size: 40, color: tokens.dim),
            SizedBox(height: tokens.spaceMd),
            Text(
              'No quest selected',
              key: const Key('quest-workspace-empty-title'),
              textAlign: TextAlign.center,
              style: tokens.h2Style,
            ),
            SizedBox(height: tokens.spaceXs),
            Text(
              'Choose a quest from the list to read its objectives, requirements '
              'and chain.',
              textAlign: TextAlign.center,
              style: tokens.bodyStyle.copyWith(color: tokens.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// The vertical trader strip: initials, open-quest count and trader filter.
class _TraderStrip extends StatelessWidget {
  const _TraderStrip({
    super.key,
    required this.traders,
    required this.counts,
    required this.selectedTraderId,
    required this.onTraderTap,
    required this.onAllTap,
  });

  final List<QuestFilterOption> traders;
  final Map<String, int> counts;
  final String? selectedTraderId;
  final ValueChanged<String> onTraderTap;
  final VoidCallback onAllTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return ColoredBox(
      color: tokens.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: tokens.border)),
        ),
        child: ListView(
          padding: EdgeInsets.symmetric(vertical: tokens.spaceSm),
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: tokens.spaceXs),
              child: const Center(child: AppSectionLabel('Traders')),
            ),
            SizedBox(height: tokens.spaceSm),
            for (final trader in traders)
              _TraderBadge(
                key: ValueKey('quest-trader-${trader.id}'),
                label: trader.label,
                initials: _initials(trader.label),
                count: counts[trader.id],
                selected: trader.id == selectedTraderId,
                onTap: () => onTraderTap(trader.id),
              ),
            SizedBox(height: tokens.spaceXs),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: tokens.spaceXs),
              child: _AllTradersButton(
                selected: selectedTraderId == null,
                onTap: onAllTap,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Two initials: the first letters of the first two words, else two letters
  /// of a single word. No portrait art is bundled.
  static String _initials(String label) {
    final parts = label
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return '?';
    }
    if (parts.length >= 2) {
      return (parts[0][0] + parts[1][0]).toUpperCase();
    }
    final word = parts.first;
    return (word.length >= 2 ? word.substring(0, 2) : word).toUpperCase();
  }
}

class _TraderBadge extends StatelessWidget {
  const _TraderBadge({
    super.key,
    required this.label,
    required this.initials,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String initials;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label, $count open quests',
      child: AppFocusRing(
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.spaceXs,
            vertical: tokens.spaceXs,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(tokens.radiusSm),
              hoverColor: tokens.accent.withValues(alpha: 0.06),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? tokens.accentDeep
                          : tokens.surfaceRaised,
                      border: Border.all(
                        color: selected ? tokens.accent : tokens.borderSoft,
                      ),
                    ),
                    child: Text(
                      initials,
                      key: ValueKey('quest-trader-initials-$label'),
                      style: tokens.dataStyle.copyWith(
                        fontWeight: FontWeight.w700,
                        color: selected ? tokens.accent : tokens.text,
                      ),
                    ),
                  ),
                  SizedBox(height: tokens.spaceXs),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: tokens.labelStyle.copyWith(
                      color: selected ? tokens.accent : tokens.muted,
                    ),
                  ),
                  if (count != null)
                    Text(
                      '$count',
                      key: ValueKey('quest-trader-count-$label'),
                      style: tokens.dataStyle.copyWith(
                        fontSize: tokens.labelSize,
                        color: selected ? tokens.accent : tokens.dim,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AllTradersButton extends StatelessWidget {
  const _AllTradersButton({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return AppFocusRing(
      borderRadius: BorderRadius.circular(tokens.radiusSm),
      focusKey: const Key('quest-trader-all-focus'),
      ringKey: const Key('quest-trader-all-ring'),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('quest-trader-all'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(tokens.radiusSm),
          hoverColor: tokens.accent.withValues(alpha: 0.06),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: tokens.spaceSm),
            child: Text(
              'ALL',
              textAlign: TextAlign.center,
              style: tokens.labelStyle.copyWith(
                fontWeight: FontWeight.w600,
                color: selected ? tokens.accent : tokens.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClearQuestSelectionIntent extends Intent {
  const _ClearQuestSelectionIntent();
}
