import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../catalog/focus_ring.dart';
import '../catalog/item_image.dart';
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
/// At 1600 logical pixels and wider the workspace shows four columns — an
/// 84 px trader strip, a 120 px map strip, a 580 px quest list and the selected
/// quest detail (up to 1152 px) — with no route push. Below 1600 it renders the
/// existing [QuestListScreen] unchanged and forwards a row tap to
/// [onQuestSelected], so the shell keeps the pushed detail flow.
///
/// Selection, the active segment and both strip filters live here. The first
/// available quest is selected on open (or [initialQuestId] when supplied);
/// tapping a row or a chain node replaces the detail in place, and Escape
/// clears it to the keyed empty state. The list is the same [QuestListScreen]
/// instance across selections, so its scroll position, filters, search text and
/// pagination survive. A progress write in the embedded detail reloads the
/// list and strip counts through [QuestListScreen.reloadToken].
class QuestWorkspace extends StatefulWidget {
  const QuestWorkspace({
    super.key,
    required this.repository,
    required this.catalog,
    this.profileId,
    this.onQuestSelected,
    this.onShowOnMap,
    this.upstreamCheck,
    this.imageCache,
    this.priceHistory,
    this.externalReloadToken = 0,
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

  /// Width of the map initials strip.
  static const double mapStripWidth = 120;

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

  /// Called by an embedded objective's map action. The shell owns resolution
  /// and tab switching; the workspace only forwards it to the detail.
  final void Function(String questId, String objectiveId)? onShowOnMap;

  final UpstreamCheck? upstreamCheck;

  /// Shared item-artwork cache forwarded to the embedded detail.
  final ItemImageCache? imageCache;

  /// Shared price-history repository forwarded to the embedded detail.
  final PriceHistoryRepository? priceHistory;

  /// Bumped by the shell after a pushed detail writes progress, so the list and
  /// strip counts refresh even though the detail was a separate route.
  final int externalReloadToken;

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
  String? _mapId;
  QuestSegment _segment = QuestSegment.catalog;
  List<QuestFilterOption> _traders = const [];
  List<QuestFilterOption> _maps = const [];
  Map<String, int> _openCounts = const {};
  Map<String, int> _mapCounts = const {};
  List<QuestStatus> _statuses = const [];
  bool _autoSelectDone = false;
  int _metaGeneration = 0;
  int _reloadToken = 0;

  @override
  void initState() {
    super.initState();
    _selectedQuestId = widget.initialQuestId;
    _loadMeta();
    if (_selectedQuestId == null) {
      unawaited(_selectInitial());
    } else {
      _autoSelectDone = true;
    }
  }

  @override
  void didUpdateWidget(covariant QuestWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.externalReloadToken != widget.externalReloadToken) {
      _onProgressChanged();
    }
    if (oldWidget.repository != widget.repository ||
        oldWidget.profileId != widget.profileId ||
        oldWidget.traderOptions != widget.traderOptions ||
        oldWidget.mapOptions != widget.mapOptions) {
      _loadMeta();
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

  /// Loads the labels, the profile statuses and both strip counts.
  ///
  /// One `statuses(profileId)` read feeds the count strips and the list; the
  /// list receives the same list through [QuestListScreen.statuses] and never
  /// fetches it again for a reload. Ignored quests are excluded from every
  /// segment's counts except Ignored. Trader counts respect the selected map
  /// and map counts respect the selected trader, so the two strips agree.
  /// A read failure leaves the labels usable without counts.
  Future<void> _loadMeta() async {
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

    List<QuestFilterOption> maps;
    try {
      if (widget.mapOptions.isNotEmpty) {
        maps = widget.mapOptions;
      } else {
        final labels = await widget.repository.mapLabels();
        maps = [
          for (final label in labels)
            QuestFilterOption(id: label.id, label: label.name),
        ];
      }
    } on Object {
      maps = const [];
    }

    List<QuestStatus> statuses = const [];
    try {
      final profileId = widget.profileId;
      if (profileId != null) {
        statuses = await widget.repository.statuses(profileId);
      }
    } on Object {
      statuses = const [];
    }

    if (!mounted || generation != _metaGeneration) {
      return;
    }
    // Include a status trader/map id that has no local label row, so its count
    // is still reachable instead of silently disappearing.
    final knownTraders = {for (final option in traders) option.id};
    final knownMaps = {for (final option in maps) option.id};
    final traderExtras = <QuestFilterOption>[];
    final mapExtras = <QuestFilterOption>[];
    for (final status in statuses) {
      final traderId = status.traderId;
      if (traderId != null && knownTraders.add(traderId)) {
        traderExtras.add(QuestFilterOption(id: traderId, label: traderId));
      }
      final mapId = status.mapId;
      if (mapId != null && knownMaps.add(mapId)) {
        mapExtras.add(QuestFilterOption(id: mapId, label: mapId));
      }
    }
    setState(() {
      _traders = [...traders, ...traderExtras];
      _maps = [...maps, ...mapExtras];
      _statuses = statuses;
      _openCounts = _countsByTrader(statuses);
      _mapCounts = _countsByMap(statuses);
    });
  }

  /// Whether [status] counts in the active segment.
  bool _visibleInSegment(QuestStatus status) {
    if (_segment == QuestSegment.ignored) {
      return status.ignored;
    }
    if (status.ignored) {
      return false;
    }
    return switch (_segment) {
      QuestSegment.catalog => true,
      QuestSegment.available => status.isAvailable || status.isInProgress,
      QuestSegment.completed => status.isCompleted,
      QuestSegment.locked => status.isLocked,
      QuestSegment.ignored => false,
    };
  }

  Map<String, int> _countsByTrader(List<QuestStatus> statuses) {
    final counts = <String, int>{for (final trader in _traders) trader.id: 0};
    for (final status in statuses) {
      if (_mapId != null && status.mapId != _mapId) {
        continue;
      }
      if (!_visibleInSegment(status)) {
        continue;
      }
      final traderId = status.traderId;
      if (traderId != null) {
        counts[traderId] = (counts[traderId] ?? 0) + 1;
      }
    }
    return counts;
  }

  Map<String, int> _countsByMap(List<QuestStatus> statuses) {
    final counts = <String, int>{for (final map in _maps) map.id: 0};
    for (final status in statuses) {
      if (_traderId != null && status.traderId != _traderId) {
        continue;
      }
      if (!_visibleInSegment(status)) {
        continue;
      }
      final mapId = status.mapId;
      if (mapId != null) {
        counts[mapId] = (counts[mapId] ?? 0) + 1;
      }
    }
    return counts;
  }

  /// Recomputes both strips from the cached statuses, without a repository
  /// read. Used when a segment or one strip's selection changes.
  void _recount() {
    setState(() {
      _openCounts = _countsByTrader(_statuses);
      _mapCounts = _countsByMap(_statuses);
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
    _recount();
  }

  void _toggleTrader(String id) {
    _setTrader(_traderId == id ? null : id);
  }

  void _setMap(String? id) {
    final next = id == null || id.trim().isEmpty ? null : id.trim();
    if (next == _mapId) {
      return;
    }
    setState(() => _mapId = next);
    _recount();
  }

  void _toggleMap(String id) {
    _setMap(_mapId == id ? null : id);
  }

  void _setSegment(QuestSegment segment) {
    if (segment == _segment) {
      return;
    }
    setState(() => _segment = segment);
    _recount();
  }

  /// Called by the embedded detail after any successful progress write.
  ///
  /// Reloads the strip metadata and bumps [QuestListScreen.reloadToken], so the
  /// visible list and its badges update without losing the search, filters,
  /// selection or scroll position.
  void _onProgressChanged() {
    setState(() => _reloadToken++);
    unawaited(_loadMeta());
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
      mapId: _mapId,
      onMapChanged: _setMap,
      segment: _segment,
      onSegmentChanged: _setSegment,
      statuses: _statuses,
      reloadToken: _reloadToken,
    );
  }

  Widget _buildWide(double width) {
    final detailWidth =
        (width -
                QuestWorkspace.traderStripWidth -
                QuestWorkspace.mapStripWidth -
                QuestWorkspace.listWidth)
            .clamp(0.0, QuestWorkspace.maxDetailWidth);
    final total =
        QuestWorkspace.traderStripWidth +
        QuestWorkspace.mapStripWidth +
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
              width: QuestWorkspace.mapStripWidth,
              child: _MapStrip(
                key: const Key('quest-workspace-map-strip'),
                maps: _maps,
                counts: _mapCounts,
                selectedMapId: _mapId,
                onMapTap: _toggleMap,
                onAllTap: () => _setMap(null),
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
                mapId: _mapId,
                onMapChanged: _setMap,
                segment: _segment,
                onSegmentChanged: _setSegment,
                statuses: _statuses,
                reloadToken: _reloadToken,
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
      onProgressChanged: _onProgressChanged,
      onShowOnMap: widget.onShowOnMap,
      imageCache: widget.imageCache,
      priceHistory: widget.priceHistory,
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

/// The vertical map strip: compact labels, segment count and map filter.
class _MapStrip extends StatelessWidget {
  const _MapStrip({
    super.key,
    required this.maps,
    required this.counts,
    required this.selectedMapId,
    required this.onMapTap,
    required this.onAllTap,
  });

  final List<QuestFilterOption> maps;
  final Map<String, int> counts;
  final String? selectedMapId;
  final ValueChanged<String> onMapTap;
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
              child: const Center(child: AppSectionLabel('Maps')),
            ),
            SizedBox(height: tokens.spaceSm),
            for (final map in maps)
              _MapBadge(
                key: ValueKey('quest-map-${map.id}'),
                label: map.label,
                initials: _TraderStrip._initials(map.label),
                count: counts[map.id],
                selected: map.id == selectedMapId,
                onTap: () => onMapTap(map.id),
              ),
            SizedBox(height: tokens.spaceXs),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: tokens.spaceXs),
              child: _AllMapsButton(
                selected: selectedMapId == null,
                onTap: onAllTap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapBadge extends StatelessWidget {
  const _MapBadge({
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
      label: count == null ? label : '$label, $count quests',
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
                      key: ValueKey('quest-map-initials-$label'),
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
                      key: ValueKey('quest-map-count-$label'),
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

class _AllMapsButton extends StatelessWidget {
  const _AllMapsButton({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return AppFocusRing(
      borderRadius: BorderRadius.circular(tokens.radiusSm),
      focusKey: const Key('quest-map-all-focus'),
      ringKey: const Key('quest-map-all-ring'),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('quest-map-all'),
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
