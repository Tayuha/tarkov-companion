import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../theme/app_primitives.dart';
import '../theme/app_tokens.dart';

/// The **Hideout** destination: stations, levels and the items they still need.
///
/// Wide windows show a station list beside the selected station's detail.
/// Narrow windows stack the station cards and place the selected detail inline
/// below its card. The second segment, **Items needed**, aggregates unbuilt
/// hideout levels and active quest objectives.
///
/// All progress is local to the active profile and written through
/// [HideoutRepository]; the screen performs no network request and renders no
/// game art. The only navigation it starts is the optional [onOpenItem]
/// callback, which the shell wires to the item detail route.
class HideoutScreen extends StatefulWidget {
  const HideoutScreen({
    super.key,
    required this.repository,
    required this.requirements,
    this.profileId,
    this.onOpenItem,
  });

  /// Station data and per-profile built-level progress.
  final HideoutRepository repository;

  /// Items-needed aggregation over hideout levels and quest objectives.
  final RequirementSummaryRepository requirements;

  /// Active profile. `null` keeps the station list readable but disables every
  /// write, which is what a session without a profile shows.
  final String? profileId;

  /// Opens an item's detail page. When `null`, item names are not interactive.
  final ValueChanged<String>? onOpenItem;

  /// The width at or above which the station list and detail share a row.
  static const double wideBreakpoint = 1000;

  @override
  State<HideoutScreen> createState() => _HideoutScreenState();
}

enum _HideoutSection { stations, items }

class _HideoutScreenState extends State<HideoutScreen> {
  HideoutSnapshot? _snapshot;
  RequirementSummary? _summary;
  Object? _error;
  bool _loading = true;
  bool _busy = false;

  _HideoutSection _section = _HideoutSection.stations;
  RequirementFilter _filter = RequirementFilter.all;
  QuestRequirementScope _questScope = QuestRequirementScope.active;
  String? _selectedStationId;
  int? _selectedLevel;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HideoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.requirements != widget.requirements ||
        oldWidget.profileId != widget.profileId) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _busy = false;
    });
    try {
      final snapshot = widget.profileId == null
          ? await widget.repository.previewSnapshot()
          : await widget.repository.snapshot(widget.profileId!);
      final summary = await widget.requirements.summarize(
        widget.profileId,
        questScope: _questScope,
      );
      if (!mounted) {
        return;
      }
      final selected =
          snapshot.station(_selectedStationId ?? '') ??
          (snapshot.stations.isEmpty ? null : snapshot.stations.first);
      setState(() {
        _snapshot = snapshot;
        _summary = summary;
        _selectedStationId = selected?.station.id;
        _selectedLevel = selected == null
            ? null
            : _levelOrDefault(selected, _selectedLevel);
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _reloadSummary(QuestRequirementScope scope) async {
    final previous = _questScope;
    setState(() => _questScope = scope);
    try {
      final summary = await widget.requirements.summarize(
        widget.profileId,
        questScope: scope,
      );
      if (!mounted) {
        return;
      }
      setState(() => _summary = summary);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _questScope = previous);
      _showMessage('Quest requirements could not be refreshed: $error');
    }
  }

  int? _levelOrDefault(HideoutStationProgress station, int? preferred) {
    if (preferred != null && station.level(preferred) != null) {
      return preferred;
    }
    final next = station.nextAvailable;
    if (next != null) {
      return next.number;
    }
    for (final level in station.levels.reversed) {
      if (level.isBuilt) {
        return level.number;
      }
    }
    return station.levels.isEmpty ? null : station.levels.first.number;
  }

  void _selectStation(HideoutStationProgress station) {
    setState(() {
      if (_selectedStationId == station.station.id) {
        // Second tap on the open station collapses it on narrow layouts.
        _selectedStationId = null;
        _selectedLevel = null;
        return;
      }
      _selectedStationId = station.station.id;
      _selectedLevel = _levelOrDefault(station, null);
    });
  }

  void _selectLevel(HideoutStationProgress station, int level) {
    setState(() {
      _selectedStationId = station.station.id;
      _selectedLevel = level;
    });
  }

  Future<void> _markBuilt(HideoutStationProgress station, int level) async {
    final profileId = widget.profileId;
    if (profileId == null) {
      _showMessage('Select a profile to save hideout progress.');
      return;
    }
    await _write(
      () => widget.repository.buildLevel(profileId, station.station.id, level),
      failure: 'That level could not be marked built',
      onLocked: (error) =>
          error.reasons.map((reason) => reason.description).join(' '),
    );
  }

  Future<void> _unbuild(HideoutStationProgress station, int level) async {
    final profileId = widget.profileId;
    if (profileId == null) {
      return;
    }
    await _write(
      () =>
          widget.repository.unbuildLevel(profileId, station.station.id, level),
      failure: 'That level could not be unbuilt',
    );
  }

  Future<void> _write(
    Future<Object?> Function() action, {
    required String failure,
    String Function(HideoutLevelLockedError error)? onLocked,
  }) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) {
        return;
      }
      await _load();
    } on HideoutLevelLockedError catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      _showMessage(onLocked?.call(error) ?? error.reasons.first.description);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      _showMessage('$failure: $error');
    }
  }

  Future<void> _resetStation(HideoutStationProgress station) async {
    final profileId = widget.profileId;
    if (profileId == null) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('hideout-reset-dialog'),
        title: Text('Reset ${station.station.name}?'),
        content: const Text(
          'This clears every built level for this station and profile. '
          'Other stations are not changed.',
        ),
        actions: [
          TextButton(
            key: const Key('hideout-reset-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('hideout-reset-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reset station'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.repository.resetStation(profileId, station.station.id);
      if (!mounted) {
        return;
      }
      _selectedLevel = null;
      await _load();
      if (mounted) {
        _showMessage('${station.station.name} progress reset.');
      }
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      _showMessage('The station could not be reset: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= HideoutScreen.wideBreakpoint;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(
              section: _section,
              onSection: (section) => setState(() => _section = section),
            ),
            Expanded(child: _buildBody(wide)),
            const _AttributionFooter(),
          ],
        );
      },
    );
  }

  Widget _buildBody(bool wide) {
    if (_loading) {
      return const _LoadingState();
    }
    final error = _error;
    if (error != null) {
      return _ErrorState(error: error, onRetry: _load);
    }
    if (_section == _HideoutSection.items) {
      return _ItemsNeededView(
        summary: _summary,
        filter: _filter,
        questScope: _questScope,
        hasProfile: widget.profileId != null,
        onFilter: (filter) => setState(() => _filter = filter),
        onQuestScope: _reloadSummary,
        onOpenItem: widget.onOpenItem,
      );
    }

    final snapshot = _snapshot;
    if (snapshot == null || snapshot.stations.isEmpty) {
      return const _EmptyStationsState();
    }
    final selected =
        snapshot.station(_selectedStationId ?? '') ?? snapshot.stations.first;
    final level =
        selected.level(
          _selectedLevel ?? _levelOrDefault(selected, null) ?? 0,
        ) ??
        (selected.levels.isEmpty ? null : selected.levels.first);

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 4,
            child: _StationList(
              snapshot: snapshot,
              selectedId: selected.station.id,
              onSelected: _selectStation,
            ),
          ),
          SizedBox(
            width: 1,
            child: ColoredBox(color: AppTokens.of(context).borderSoft),
          ),
          Expanded(
            flex: 6,
            child: SingleChildScrollView(
              padding: EdgeInsets.all(AppTokens.of(context).spaceLg),
              child: _StationDetail(
                station: selected,
                selectedLevel: level,
                hasProfile: widget.profileId != null,
                busy: _busy,
                onSelectLevel: (number) => _selectLevel(selected, number),
                onBuild: level == null
                    ? null
                    : () => _markBuilt(selected, level.number),
                onUnbuild: level == null
                    ? null
                    : () => _unbuild(selected, level.number),
                onReset: selected.hasProgress
                    ? () => _resetStation(selected)
                    : null,
                onOpenItem: widget.onOpenItem,
              ),
            ),
          ),
        ],
      );
    }

    final tokens = AppTokens.of(context);
    final narrowSelectedId = _selectedStationId;
    return SingleChildScrollView(
      padding: EdgeInsets.all(tokens.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final station in snapshot.stations) ...[
            _StationCard(
              station: station,
              selected: station.station.id == narrowSelectedId,
              onTap: () => _selectStation(station),
            ),
            SizedBox(height: tokens.spaceMd),
            if (station.station.id == narrowSelectedId) ...[
              _StationDetail(
                station: station,
                selectedLevel: level,
                hasProfile: widget.profileId != null,
                busy: _busy,
                onSelectLevel: (number) => _selectLevel(station, number),
                onBuild: level == null
                    ? null
                    : () => _markBuilt(station, level.number),
                onUnbuild: level == null
                    ? null
                    : () => _unbuild(station, level.number),
                onReset: station.hasProgress
                    ? () => _resetStation(station)
                    : null,
                onOpenItem: widget.onOpenItem,
              ),
              SizedBox(height: tokens.spaceXl),
            ],
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.section, required this.onSection});

  final _HideoutSection section;
  final ValueChanged<_HideoutSection> onSection;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.spaceLg,
        tokens.spaceLg,
        tokens.spaceLg,
        tokens.spaceMd,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Hideout', style: tokens.h1Style),
                SizedBox(height: tokens.spaceXs),
                Text(
                  'Build levels and see what the plan still needs',
                  style: tokens.bodyStyle.copyWith(color: tokens.muted),
                ),
              ],
            ),
          ),
          SizedBox(width: tokens.spaceLg),
          Wrap(
            spacing: tokens.spaceSm,
            children: [
              AppChip(
                key: const Key('hideout-segment-stations'),
                label: 'Stations',
                selected: section == _HideoutSection.stations,
                onTap: () => onSection(_HideoutSection.stations),
              ),
              AppChip(
                key: const Key('hideout-segment-items'),
                label: 'Items needed',
                selected: section == _HideoutSection.items,
                onTap: () => onSection(_HideoutSection.items),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StationList extends StatelessWidget {
  const _StationList({
    required this.snapshot,
    required this.selectedId,
    required this.onSelected,
  });

  final HideoutSnapshot snapshot;
  final String selectedId;
  final ValueChanged<HideoutStationProgress> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return ListView(
      padding: EdgeInsets.all(tokens.spaceLg),
      children: [
        AppSectionLabel('Stations · ${snapshot.stations.length}'),
        SizedBox(height: tokens.spaceMd),
        for (final station in snapshot.stations) ...[
          _StationCard(
            station: station,
            selected: station.station.id == selectedId,
            onTap: () => onSelected(station),
          ),
          SizedBox(height: tokens.spaceSm),
        ],
      ],
    );
  }
}

class _StationCard extends StatefulWidget {
  const _StationCard({
    required this.station,
    required this.selected,
    required this.onTap,
  });

  final HideoutStationProgress station;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_StationCard> createState() => _StationCardState();
}

class _StationCardState extends State<_StationCard> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final station = widget.station;
    final total = station.levels.length;
    final built = station.builtCount;
    final borderColor = _focused
        ? tokens.focusRing
        : widget.selected
        ? tokens.accent
        : tokens.border;
    final borderWidth = _focused ? tokens.focusRingWidth : 1.0;

    return FocusableActionDetector(
      focusNode: _focusNode,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: '${station.station.name}, $built of $total levels built',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('hideout-station-${station.station.id}'),
            canRequestFocus: false,
            onTap: () {
              _focusNode.requestFocus();
              widget.onTap();
            },
            borderRadius: BorderRadius.circular(tokens.radiusSm),
            hoverColor: tokens.accent.withValues(alpha: 0.06),
            focusColor: tokens.accent.withValues(alpha: 0.08),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              padding: EdgeInsets.all(tokens.spaceMd),
              decoration: BoxDecoration(
                color: widget.selected ? tokens.accentDeep : tokens.surface,
                border: Border.all(color: borderColor, width: borderWidth),
                borderRadius: BorderRadius.circular(tokens.radiusSm),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          station.station.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tokens.h2Style.copyWith(
                            fontWeight: FontWeight.w600,
                            color: widget.selected
                                ? tokens.accent
                                : tokens.text,
                          ),
                        ),
                      ),
                      SizedBox(width: tokens.spaceSm),
                      Text(
                        '$built / $total',
                        style: tokens.dataStyle.copyWith(
                          color: built > 0 ? tokens.accent : tokens.muted,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spaceSm),
                  AppProgressBar(value: total == 0 ? 0 : built / total),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StationDetail extends StatelessWidget {
  const _StationDetail({
    required this.station,
    required this.selectedLevel,
    required this.hasProfile,
    required this.busy,
    required this.onSelectLevel,
    required this.onBuild,
    required this.onUnbuild,
    required this.onReset,
    required this.onOpenItem,
  });

  final HideoutStationProgress station;
  final HideoutLevelStatus? selectedLevel;
  final bool hasProfile;
  final bool busy;
  final ValueChanged<int> onSelectLevel;
  final VoidCallback? onBuild;
  final VoidCallback? onUnbuild;
  final VoidCallback? onReset;
  final ValueChanged<String>? onOpenItem;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final level = selectedLevel;
    return Column(
      key: const Key('hideout-detail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                station.station.name,
                key: const Key('hideout-detail-name'),
                style: tokens.h1Style,
              ),
            ),
            SizedBox(width: tokens.spaceMd),
            Text(
              '${station.builtCount} / ${station.levels.length} BUILT',
              style: tokens.labelStyle.copyWith(color: tokens.muted),
            ),
          ],
        ),
        SizedBox(height: tokens.spaceSm),
        AppProgressBar(
          key: const Key('hideout-station-progress'),
          value: station.levels.isEmpty
              ? 0
              : station.builtCount / station.levels.length,
          label: 'Station progress',
          trailing: '${station.builtCount} / ${station.levels.length}',
        ),
        SizedBox(height: tokens.spaceLg),
        AppSectionLabel('Level rail'),
        SizedBox(height: tokens.spaceSm),
        Wrap(
          spacing: tokens.spaceSm,
          runSpacing: tokens.spaceSm,
          children: [
            for (final entry in station.levels)
              _LevelTab(
                stationId: station.station.id,
                status: entry,
                selected: entry.number == level?.number,
                onTap: () => onSelectLevel(entry.number),
              ),
          ],
        ),
        SizedBox(height: tokens.spaceLg),
        if (level == null)
          Text(
            'This station has no levels in the current dataset.',
            style: tokens.bodyStyle.copyWith(color: tokens.muted),
          )
        else
          _LevelPanel(
            stationId: station.station.id,
            status: level,
            hasProfile: hasProfile,
            busy: busy,
            onBuild: onBuild,
            onUnbuild: onUnbuild,
            onReset: onReset,
            onOpenItem: onOpenItem,
            stationBuiltCount: station.builtCount,
          ),
      ],
    );
  }
}

class _LevelTab extends StatefulWidget {
  const _LevelTab({
    required this.stationId,
    required this.status,
    required this.selected,
    required this.onTap,
  });

  final String stationId;
  final HideoutLevelStatus status;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_LevelTab> createState() => _LevelTabState();
}

class _LevelTabState extends State<_LevelTab> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final status = widget.status;
    final color = status.isBuilt
        ? tokens.accent
        : status.isAvailable
        ? tokens.success
        : tokens.dim;

    return FocusableActionDetector(
      focusNode: _focusNode,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: 'Level ${status.number}, ${status.state.name}',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('hideout-level-${widget.stationId}-${status.number}'),
            canRequestFocus: false,
            onTap: () {
              _focusNode.requestFocus();
              widget.onTap();
            },
            borderRadius: BorderRadius.circular(tokens.radiusSm),
            focusColor: tokens.accent.withValues(alpha: 0.08),
            child: Container(
              height: 32,
              padding: EdgeInsets.symmetric(horizontal: tokens.spaceMd),
              decoration: BoxDecoration(
                color: widget.selected
                    ? tokens.accentDeep
                    : tokens.surfaceRaised,
                border: Border.all(
                  color: _focused
                      ? tokens.focusRing
                      : widget.selected
                      ? tokens.accent
                      : tokens.border,
                  width: _focused ? tokens.focusRingWidth : 1,
                ),
                borderRadius: BorderRadius.circular(tokens.radiusSm),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (status.isBuilt) ...[
                    Icon(Icons.check, size: 13, color: color),
                    SizedBox(width: tokens.spaceXs),
                  ],
                  Text(
                    '${status.number}',
                    style: tokens.dataStyle.copyWith(
                      fontWeight: FontWeight.w600,
                      color: color,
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

class _LevelPanel extends StatelessWidget {
  const _LevelPanel({
    required this.stationId,
    required this.status,
    required this.hasProfile,
    required this.busy,
    required this.onBuild,
    required this.onUnbuild,
    required this.onReset,
    required this.onOpenItem,
    required this.stationBuiltCount,
  });

  final String stationId;
  final HideoutLevelStatus status;
  final bool hasProfile;
  final bool busy;
  final VoidCallback? onBuild;
  final VoidCallback? onUnbuild;
  final VoidCallback? onReset;
  final ValueChanged<String>? onOpenItem;
  final int stationBuiltCount;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final level = status.level;

    return AppPanel(
      label: 'Level ${status.number}',
      trailing: AppStatusBadge(
        status: switch (status.state) {
          HideoutLevelState.built => AppStatus.completed,
          HideoutLevelState.available => AppStatus.available,
          HideoutLevelState.locked => AppStatus.locked,
        },
        label: switch (status.state) {
          HideoutLevelState.built => 'Built',
          HideoutLevelState.available => 'Available',
          HideoutLevelState.locked => 'Locked',
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (level.description.isNotEmpty) ...[
            Text(
              level.description,
              style: tokens.bodyStyle.copyWith(color: tokens.muted),
            ),
            SizedBox(height: tokens.spaceMd),
          ],
          Text(
            status.reason,
            key: const Key('hideout-level-reason'),
            style: tokens.bodyStyle.copyWith(
              color: status.isLocked ? tokens.danger : tokens.text,
            ),
          ),
          if (level.constructionTimeSeconds > 0) ...[
            SizedBox(height: tokens.spaceXs),
            Text(
              'Construction ${_duration(level.constructionTimeSeconds)}',
              style: tokens.labelStyle.copyWith(color: tokens.dim),
            ),
          ],
          SizedBox(height: tokens.spaceLg),
          AppSectionLabel('Item requirements'),
          SizedBox(height: tokens.spaceSm),
          if (level.itemRequirements.isEmpty)
            Text(
              'No item requirements.',
              style: tokens.bodyStyle.copyWith(color: tokens.dim),
            )
          else
            for (final requirement in level.itemRequirements)
              _ItemRequirementRow(
                requirement: requirement,
                onOpenItem: onOpenItem,
              ),
          if (level.traderRequirements.isNotEmpty ||
              level.skillRequirements.isNotEmpty ||
              level.stationLevelRequirements.isNotEmpty) ...[
            SizedBox(height: tokens.spaceLg),
            AppSectionLabel('Other requirements'),
            SizedBox(height: tokens.spaceSm),
            for (final requirement in level.stationLevelRequirements)
              if (requirement.stationId != stationId)
                _RequirementLine(
                  icon: Icons.account_tree_outlined,
                  label:
                      '${requirement.displayName} · level '
                      '${requirement.level}',
                  advisory: false,
                ),
            for (final requirement in level.traderRequirements)
              _RequirementLine(
                icon: Icons.storefront_outlined,
                label: '${requirement.displayName} LL ${requirement.value}',
                advisory: true,
              ),
            for (final requirement in level.skillRequirements)
              _RequirementLine(
                icon: Icons.fitness_center_outlined,
                label: '${requirement.skill} · level ${requirement.level}',
                advisory: true,
              ),
          ],
          if (status.advisories.isNotEmpty) ...[
            SizedBox(height: tokens.spaceSm),
            Text(
              'Advisory · trader and skill requirements are not enforced '
              'in this version.',
              style: tokens.labelStyle.copyWith(color: tokens.dim),
            ),
          ],
          SizedBox(height: tokens.spaceLg),
          if (!hasProfile) ...[
            Text(
              'Select a profile to save hideout progress.',
              key: const Key('hideout-no-profile'),
              style: tokens.bodyStyle.copyWith(color: tokens.muted),
            ),
            SizedBox(height: tokens.spaceSm),
          ],
          Row(
            children: [
              if (status.isAvailable)
                AppButton(
                  key: const Key('hideout-build'),
                  label: 'Mark built',
                  onPressed: !hasProfile || busy ? null : onBuild,
                ),
              if (status.isBuilt)
                AppButton(
                  key: const Key('hideout-unbuild'),
                  label: 'Unbuild',
                  variant: AppButtonVariant.secondary,
                  onPressed: !hasProfile || busy ? null : onUnbuild,
                ),
              if (!status.isAvailable && !status.isBuilt)
                Text(
                  'Marking a locked level is not offered.',
                  style: tokens.labelStyle.copyWith(color: tokens.dim),
                ),
              const Spacer(),
              if (stationBuiltCount > 0)
                AppButton(
                  key: const Key('hideout-reset-station'),
                  label: 'Reset station',
                  variant: AppButtonVariant.danger,
                  onPressed: !hasProfile || busy ? null : onReset,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ItemRequirementRow extends StatelessWidget {
  const _ItemRequirementRow({
    required this.requirement,
    required this.onOpenItem,
  });

  final HideoutItemRequirement requirement;
  final ValueChanged<String>? onOpenItem;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final onOpen = onOpenItem;
    final content = Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.spaceXs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              requirement.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tokens.bodyStyle.copyWith(
                color: onOpen == null ? tokens.text : tokens.info,
              ),
            ),
          ),
          if (requirement.foundInRaid) ...[
            _SourceChip(label: 'FIR'),
            SizedBox(width: tokens.spaceSm),
          ],
          Text(
            '× ${requirement.count}',
            style: tokens.dataStyle.copyWith(
              fontWeight: FontWeight.w600,
              color: tokens.value,
            ),
          ),
        ],
      ),
    );

    if (onOpen == null) {
      return Semantics(
        label: '${requirement.displayName}, ${requirement.count} required',
        child: content,
      );
    }
    return Semantics(
      button: true,
      label: '${requirement.displayName}, ${requirement.count} required',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('hideout-item-${requirement.itemId}'),
          onTap: () => onOpen(requirement.itemId),
          borderRadius: BorderRadius.circular(tokens.radiusSm),
          child: content,
        ),
      ),
    );
  }
}

class _RequirementLine extends StatelessWidget {
  const _RequirementLine({
    required this.icon,
    required this.label,
    required this.advisory,
  });

  final IconData icon;
  final String label;
  final bool advisory;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.spaceXs),
      child: Row(
        children: [
          Icon(icon, size: 14, color: advisory ? tokens.dim : tokens.muted),
          SizedBox(width: tokens.spaceSm),
          Expanded(
            child: Text(
              label,
              style: tokens.bodyStyle.copyWith(
                color: advisory ? tokens.muted : tokens.text,
              ),
            ),
          ),
          if (advisory)
            Text(
              'ADVISORY',
              style: tokens.labelStyle.copyWith(color: tokens.dim),
            ),
        ],
      ),
    );
  }
}

class _ItemsNeededView extends StatelessWidget {
  const _ItemsNeededView({
    required this.summary,
    required this.filter,
    required this.questScope,
    required this.hasProfile,
    required this.onFilter,
    required this.onQuestScope,
    required this.onOpenItem,
  });

  final RequirementSummary? summary;
  final RequirementFilter filter;
  final QuestRequirementScope questScope;
  final bool hasProfile;
  final ValueChanged<RequirementFilter> onFilter;
  final ValueChanged<QuestRequirementScope> onQuestScope;
  final ValueChanged<String>? onOpenItem;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final summary = this.summary;
    final visible = summary == null
        ? const <RequiredItem>[]
        : [
            for (final item in summary.items)
              if (item.countFor(filter) > 0) item,
          ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.spaceLg,
        tokens.spaceMd,
        tokens.spaceLg,
        tokens.spaceLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: tokens.spaceMd,
            runSpacing: tokens.spaceSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final option in RequirementFilter.values)
                AppChip(
                  key: ValueKey('hideout-filter-${option.name}'),
                  label: option.label,
                  selected: filter == option,
                  onTap: () => onFilter(option),
                ),
              SizedBox(width: tokens.spaceLg),
              for (final option in QuestRequirementScope.values)
                AppChip(
                  key: ValueKey('hideout-scope-${option.name}'),
                  label: option.label,
                  selected: questScope == option,
                  onTap: () => onQuestScope(option),
                ),
            ],
          ),
          SizedBox(height: tokens.spaceMd),
          Expanded(
            child: visible.isEmpty
                ? _ItemsEmptyState(hasProfile: hasProfile, filter: filter)
                : _NeededTable(
                    items: visible,
                    filter: filter,
                    onOpenItem: onOpenItem,
                  ),
          ),
        ],
      ),
    );
  }
}

class _NeededTable extends StatelessWidget {
  const _NeededTable({
    required this.items,
    required this.filter,
    required this.onOpenItem,
  });

  final List<RequiredItem> items;
  final RequirementFilter filter;
  final ValueChanged<String>? onOpenItem;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spaceMd,
                  vertical: tokens.spaceSm,
                ),
                child: Row(
                  children: [
                    const Expanded(child: AppSectionLabel('Item')),
                    SizedBox(
                      width: 70,
                      child: AppSectionLabel('Total', color: tokens.text),
                    ),
                    const SizedBox(
                      width: 84,
                      child: AppSectionLabel('Hideout'),
                    ),
                    const SizedBox(width: 84, child: AppSectionLabel('Quests')),
                    const SizedBox(
                      width: 160,
                      child: AppSectionLabel('Sources'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, index) => _NeededRow(
                  item: items[index],
                  total: items[index].countFor(filter),
                  compact: compact,
                  onOpenItem: onOpenItem,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NeededRow extends StatelessWidget {
  const _NeededRow({
    required this.item,
    required this.total,
    required this.compact,
    required this.onOpenItem,
  });

  final RequiredItem item;
  final int total;
  final bool compact;
  final ValueChanged<String>? onOpenItem;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final name = Text(
      item.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: tokens.h2Style.copyWith(
        fontSize: tokens.bodySize,
        fontWeight: FontWeight.w600,
        color: onOpenItem == null ? tokens.text : tokens.info,
      ),
    );

    return Container(
      key: ValueKey('hideout-needed-${item.itemId}'),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spaceMd,
        vertical: tokens.spaceSm,
      ),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: tokens.borderSoft, width: 2),
          bottom: BorderSide(color: tokens.borderSoft),
        ),
      ),
      child: compact
          ? Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _openable(name),
                      SizedBox(height: tokens.spaceXs),
                      Text(
                        'Hideout ${item.hideoutCount} · '
                        'Quests ${item.questCount}',
                        style: tokens.labelStyle.copyWith(color: tokens.muted),
                      ),
                      SizedBox(height: tokens.spaceXs),
                      _SourceChips(item: item),
                    ],
                  ),
                ),
                SizedBox(width: tokens.spaceMd),
                Text(
                  '$total',
                  style: tokens.dataStyle.copyWith(
                    fontWeight: FontWeight.w600,
                    color: tokens.text,
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: _openable(name)),
                SizedBox(
                  width: 70,
                  child: Text(
                    '$total',
                    style: tokens.dataStyle.copyWith(
                      fontWeight: FontWeight.w600,
                      color: tokens.text,
                    ),
                  ),
                ),
                SizedBox(
                  width: 84,
                  child: Text(
                    '${item.hideoutCount}',
                    style: tokens.dataStyle.copyWith(color: tokens.muted),
                  ),
                ),
                SizedBox(
                  width: 84,
                  child: Text(
                    '${item.questCount}',
                    style: tokens.dataStyle.copyWith(color: tokens.muted),
                  ),
                ),
                SizedBox(width: 160, child: _SourceChips(item: item)),
              ],
            ),
    );
  }

  Widget _openable(Widget child) {
    final open = onOpenItem;
    if (open == null) {
      return child;
    }
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('hideout-needed-link-${item.itemId}'),
        onTap: () => open(item.itemId),
        borderRadius: BorderRadius.circular(2),
        child: child,
      ),
    );
  }
}

class _SourceChips extends StatelessWidget {
  const _SourceChips({required this.item});

  final RequiredItem item;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Wrap(
      spacing: tokens.spaceXs,
      runSpacing: tokens.spaceXs,
      children: [
        for (final source in RequirementSource.values)
          if (item.sources.contains(source)) _SourceChip(label: source.label),
      ],
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: tokens.spaceSm, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: tokens.border),
        borderRadius: BorderRadius.circular(tokens.radiusPill),
      ),
      child: Text(
        label,
        style: tokens.labelStyle.copyWith(
          color: tokens.muted,
          fontSize: tokens.labelSize - 1,
        ),
      ),
    );
  }
}

class _ItemsEmptyState extends StatelessWidget {
  const _ItemsEmptyState({required this.hasProfile, required this.filter});

  final bool hasProfile;
  final RequirementFilter filter;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          key: const Key('hideout-items-empty'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inventory_2_outlined, size: 42, color: tokens.dim),
            SizedBox(height: tokens.spaceMd),
            Text(
              filter == RequirementFilter.all
                  ? 'Nothing is required right now.'
                  : 'No ${filter.label.toLowerCase()} requirements right now.',
              textAlign: TextAlign.center,
              style: tokens.h2Style,
            ),
            SizedBox(height: tokens.spaceSm),
            Text(
              'Tarkov Companion does not track your inventory in this '
              'version. The numbers are requirement counts from unbuilt '
              'hideout levels and active quests, not owned-versus-missing.',
              textAlign: TextAlign.center,
              style: tokens.bodyStyle.copyWith(color: tokens.muted),
            ),
            if (!hasProfile) ...[
              SizedBox(height: tokens.spaceSm),
              Text(
                'Select a profile to include active quest requirements.',
                textAlign: TextAlign.center,
                style: tokens.bodyStyle.copyWith(color: tokens.dim),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Center(
      key: const Key('hideout-loading'),
      child: Text(
        'Loading hideout…',
        style: tokens.bodyStyle.copyWith(color: tokens.muted),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Center(
      key: const Key('hideout-error'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 42, color: tokens.danger),
            SizedBox(height: tokens.spaceMd),
            Text(
              'The hideout could not be loaded.',
              style: tokens.h2Style.copyWith(color: tokens.danger),
            ),
            SizedBox(height: tokens.spaceSm),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: tokens.bodyStyle.copyWith(color: tokens.muted),
            ),
            SizedBox(height: tokens.spaceLg),
            AppButton(
              key: const Key('hideout-retry'),
              label: 'Try again',
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyStationsState extends StatelessWidget {
  const _EmptyStationsState();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Center(
      key: const Key('hideout-empty'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.home_work_outlined, size: 42, color: tokens.dim),
            SizedBox(height: tokens.spaceMd),
            Text('No hideout stations', style: tokens.h2Style),
            SizedBox(height: tokens.spaceSm),
            Text(
              'Apply a data bundle to load the station list.',
              textAlign: TextAlign.center,
              style: tokens.bodyStyle.copyWith(color: tokens.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttributionFooter extends StatelessWidget {
  const _AttributionFooter();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spaceLg,
        vertical: tokens.spaceSm,
      ),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.borderSoft)),
      ),
      child: Text(
        'Station data from tarkov.dev · requirement counts only · '
        'no game art is bundled',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: tokens.labelStyle.copyWith(color: tokens.dim),
      ),
    );
  }
}

String _duration(int seconds) {
  if (seconds >= 3600) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    return minutes == 0 ? '${hours}h' : '${hours}h ${minutes}m';
  }
  final minutes = seconds ~/ 60;
  return minutes == 0 ? '${seconds}s' : '${minutes}m';
}
