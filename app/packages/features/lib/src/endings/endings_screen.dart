import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../common/external_link.dart';
import '../theme/app_primitives.dart';
import '../theme/app_tokens.dart';

/// The **Endings** destination: four paths, each with a manual checklist.
///
/// Wide windows show a two-column card grid beside the selected path's detail;
/// narrow windows stack the cards and place the checklist below them. All
/// progress is local to the active profile and is written through
/// [EndingProgressRepository]; the screen itself performs no network request.
/// The only link that can leave the app is the user-clicked source page.
class EndingsScreen extends StatefulWidget {
  const EndingsScreen({
    super.key,
    required this.repository,
    required this.progress,
    this.profileId,
    this.launcher = launchExternalUrlInBrowser,
  });

  /// Loads and validates the bundled definitions once.
  final EndingRepository repository;

  /// Reads and writes manual step progress for [profileId].
  final EndingProgressRepository progress;

  /// Active profile. `null` keeps the guide readable but disables writes,
  /// which is what a session without a profile shows.
  final String? profileId;

  /// External-link seam so widget tests can assert the clicked URL.
  final ExternalUrlLauncher launcher;

  /// The width at or above which the card grid and detail share a row.
  static const double wideBreakpoint = 1000;

  @override
  State<EndingsScreen> createState() => _EndingsScreenState();
}

class _EndingsScreenState extends State<EndingsScreen> {
  EndingCatalog? _catalog;
  EndingAssetException? _error;
  bool _loading = true;
  String? _selectedId;
  Map<String, Set<String>> _completed = const {};

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant EndingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repository != oldWidget.repository) {
      _loadAll();
    } else if (widget.profileId != oldWidget.profileId) {
      _loadProgress();
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final catalog = await widget.repository.load();
      final snapshot = await _readProgress();
      if (!mounted) {
        return;
      }
      setState(() {
        _catalog = catalog;
        _completed = _grouped(snapshot, catalog);
        _selectedId = catalog.byId(_selectedId ?? '')?.id ?? catalog.first?.id;
        _loading = false;
      });
    } on EndingAssetException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = EndingAssetException(
          problem: EndingAssetProblem.unreadable,
          message: 'The ending guide could not be loaded: $error',
        );
        _loading = false;
      });
    }
  }

  Future<void> _loadProgress() async {
    try {
      final snapshot = await _readProgress();
      if (!mounted) {
        return;
      }
      setState(() => _completed = _grouped(snapshot));
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _completed = const {});
      _showMessage('Progress could not be read: $error');
    }
  }

  Future<EndingProgressSnapshot?> _readProgress() async {
    final profileId = widget.profileId;
    if (profileId == null) {
      return null;
    }
    return widget.progress.snapshot(profileId);
  }

  Map<String, Set<String>> _grouped(
    EndingProgressSnapshot? snapshot, [
    EndingCatalog? catalog,
  ]) {
    if (snapshot == null) {
      return const {};
    }
    return {
      for (final ending
          in (catalog ?? _catalog)?.endings ?? const <EndingDefinition>[])
        ending.id: snapshot.forEnding(ending.id),
    };
  }

  void _select(String endingId) {
    if (_selectedId == endingId) {
      return;
    }
    setState(() => _selectedId = endingId);
  }

  Future<void> _toggle(String endingId, String stepId) async {
    final profileId = widget.profileId;
    if (profileId == null) {
      _showMessage('Select a profile to save ending progress.');
      return;
    }
    final current = _completed[endingId] ?? const <String>{};
    final expected = !current.contains(stepId);
    setState(() {
      final next = {...current};
      if (expected) {
        next.add(stepId);
      } else {
        next.remove(stepId);
      }
      _completed = {..._completed, endingId: next};
    });

    try {
      final actual = await widget.progress.toggle(
        profileId: profileId,
        endingId: endingId,
        stepId: stepId,
      );
      if (!mounted || actual == expected) {
        return;
      }
      setState(() {
        final next = {...(_completed[endingId] ?? const <String>{})};
        if (actual) {
          next.add(stepId);
        } else {
          next.remove(stepId);
        }
        _completed = {..._completed, endingId: next};
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        final next = {...(_completed[endingId] ?? const <String>{})};
        if (expected) {
          next.remove(stepId);
        } else {
          next.add(stepId);
        }
        _completed = {..._completed, endingId: next};
      });
      _showMessage('That step could not be saved: $error');
    }
  }

  Future<void> _reset(EndingDefinition ending) async {
    final profileId = widget.profileId;
    if (profileId == null) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('endings-reset-dialog'),
        title: Text('Reset ${ending.name}?'),
        content: Text(
          'This clears every completed step for this path and profile. '
          'The other paths are not changed.',
        ),
        actions: [
          TextButton(
            key: const Key('endings-reset-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('endings-reset-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reset path'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await widget.progress.resetEnding(profileId, ending.id);
      if (!mounted) {
        return;
      }
      setState(() {
        _completed = {..._completed, ending.id: const <String>{}};
      });
      _showMessage('${ending.name} progress reset.');
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      _showMessage('The path could not be reset: $error');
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
        final wide = constraints.maxWidth >= EndingsScreen.wideBreakpoint;
        return Column(
          children: [
            Expanded(child: _buildBody(wide)),
            _AttributionFooter(catalog: _catalog, launcher: widget.launcher),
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
      return _ErrorState(error: error, onRetry: _loadAll);
    }
    final catalog = _catalog;
    if (catalog == null || catalog.endings.isEmpty) {
      return const _EmptyState();
    }
    final selected = catalog.byId(_selectedId ?? '') ?? catalog.endings.first;

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 5,
            child: _CardGrid(
              catalog: catalog,
              selectedId: selected.id,
              completed: _completed,
              onSelected: _select,
            ),
          ),
          SizedBox(
            width: 1,
            child: ColoredBox(color: AppTokens.of(context).borderSoft),
          ),
          Expanded(
            flex: 6,
            child: _EndingDetail(
              ending: selected,
              completed: _completed[selected.id] ?? const <String>{},
              hasProfile: widget.profileId != null,
              scrollable: true,
              onToggle: (stepId) => _toggle(selected.id, stepId),
              onReset: () => _reset(selected),
              launcher: widget.launcher,
            ),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.all(AppTokens.of(context).spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final ending in catalog.endings) ...[
            _EndingCard(
              ending: ending,
              completed: _completed[ending.id]?.length ?? 0,
              selected: ending.id == selected.id,
              onTap: () => _select(ending.id),
            ),
            SizedBox(height: AppTokens.of(context).spaceMd),
            if (ending.id == selected.id) ...[
              _EndingDetail(
                ending: selected,
                completed: _completed[selected.id] ?? const <String>{},
                hasProfile: widget.profileId != null,
                scrollable: false,
                onToggle: (stepId) => _toggle(selected.id, stepId),
                onReset: () => _reset(selected),
                launcher: widget.launcher,
              ),
              SizedBox(height: AppTokens.of(context).spaceXl),
            ],
          ],
        ],
      ),
    );
  }
}

class _CardGrid extends StatelessWidget {
  const _CardGrid({
    required this.catalog,
    required this.selectedId,
    required this.completed,
    required this.onSelected,
  });

  final EndingCatalog catalog;
  final String selectedId;
  final Map<String, Set<String>> completed;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.all(tokens.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: tokens.spaceMd),
            child: Text(
              'Choose your way out',
              key: const Key('endings-grid-heading'),
              style: tokens.h1Style,
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 620 ? 2 : 1;
              final gap = tokens.spaceMd;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final ending in catalog.endings)
                    SizedBox(
                      width: width,
                      child: _EndingCard(
                        ending: ending,
                        completed: completed[ending.id]?.length ?? 0,
                        selected: ending.id == selectedId,
                        onTap: () => onSelected(ending.id),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// One path card: name, tagline, ally, completed count and a progress rail.
class _EndingCard extends StatefulWidget {
  const _EndingCard({
    required this.ending,
    required this.completed,
    required this.selected,
    required this.onTap,
  });

  final EndingDefinition ending;
  final int completed;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_EndingCard> createState() => _EndingCardState();
}

class _EndingCardState extends State<_EndingCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final ending = widget.ending;
    final total = ending.totalSteps;
    final borderColor = _focused
        ? tokens.focusRing
        : widget.selected
        ? tokens.accent
        : tokens.border;
    final borderWidth = _focused ? tokens.focusRingWidth : 1.0;

    return FocusableActionDetector(
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: '${ending.name}, ${widget.completed} of $total steps',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('endings-card-${ending.id}'),
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(tokens.radiusSm),
            hoverColor: tokens.accent.withValues(alpha: 0.06),
            focusColor: tokens.accent.withValues(alpha: 0.08),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              padding: EdgeInsets.all(tokens.spaceLg),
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          ending.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tokens.h1Style.copyWith(
                            color: widget.selected
                                ? tokens.accent
                                : tokens.text,
                          ),
                        ),
                      ),
                      SizedBox(width: tokens.spaceSm),
                      Text('$total STEPS', style: tokens.labelStyle),
                    ],
                  ),
                  SizedBox(height: tokens.spaceXs),
                  Text(
                    ending.tagline,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.bodyStyle.copyWith(color: tokens.muted),
                  ),
                  SizedBox(height: tokens.spaceSm),
                  Text(
                    'ALLY · ${ending.allies.join(' · ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.labelStyle,
                  ),
                  SizedBox(height: tokens.spaceMd),
                  AppProgressBar(
                    key: ValueKey('endings-card-progress-${ending.id}'),
                    value: total == 0 ? 0 : widget.completed / total,
                    label: 'Progress',
                    trailing: '${widget.completed} / $total',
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

/// The selected path: phases, counters, checkboxes, reset and source link.
class _EndingDetail extends StatelessWidget {
  const _EndingDetail({
    required this.ending,
    required this.completed,
    required this.hasProfile,
    required this.scrollable,
    required this.onToggle,
    required this.onReset,
    required this.launcher,
  });

  final EndingDefinition ending;
  final Set<String> completed;
  final bool hasProfile;
  final bool scrollable;
  final ValueChanged<String> onToggle;
  final VoidCallback onReset;
  final ExternalUrlLauncher launcher;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final total = ending.totalSteps;
    final done = completed.length;

    final content = Column(
      key: const Key('endings-detail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ending.name,
                    key: const Key('endings-detail-name'),
                    style: tokens.displayStyle,
                  ),
                  SizedBox(height: tokens.spaceXs),
                  Text(
                    ending.tagline,
                    style: tokens.h2Style.copyWith(color: tokens.muted),
                  ),
                ],
              ),
            ),
            SizedBox(width: tokens.spaceMd),
            AppButton(
              key: const Key('endings-reset'),
              label: 'Reset path',
              variant: AppButtonVariant.danger,
              onPressed: hasProfile && done > 0 ? onReset : null,
            ),
          ],
        ),
        SizedBox(height: tokens.spaceMd),
        Text(
          ending.summary,
          key: const Key('endings-detail-summary'),
          style: tokens.bodyStyle,
        ),
        SizedBox(height: tokens.spaceSm),
        Text('ALLY · ${ending.allies.join(' · ')}', style: tokens.labelStyle),
        if (!hasProfile) ...[
          SizedBox(height: tokens.spaceMd),
          _Notice(
            key: const Key('endings-no-profile'),
            color: tokens.info,
            text:
                'No active profile. Steps stay readable, but progress is '
                'not saved.',
          ),
        ],
        SizedBox(height: tokens.spaceMd),
        AppProgressBar(
          key: const Key('endings-detail-progress'),
          value: total == 0 ? 0 : done / total,
          label: 'Completed',
          trailing: '$done / $total',
          color: tokens.accent,
        ),
        if (done == 0) ...[
          SizedBox(height: tokens.spaceSm),
          Text(
            'No steps completed yet. Tick a step as you finish it in game.',
            key: const Key('endings-empty-progress'),
            style: tokens.bodyStyle.copyWith(color: tokens.muted),
          ),
        ],
        SizedBox(height: tokens.spaceLg),
        _Notice(
          key: const Key('endings-choice-note'),
          color: tokens.info,
          text:
              "The guide's case and PvP choice is not modelled in v1; every "
              'step is shown and the checklist is manual.',
        ),
        SizedBox(height: tokens.spaceXl),
        for (final phase in ending.phases) ...[
          _PhaseSection(
            phase: phase,
            completed: completed,
            enabled: hasProfile,
            onToggle: onToggle,
          ),
          SizedBox(height: tokens.spaceLg),
        ],
        ExternalLink(
          key: const Key('endings-source-link'),
          url: ending.sourceUrl,
          label: 'Open the ${ending.name} guide on TarkovProject',
          launcher: launcher,
          maxLines: 2,
        ),
      ],
    );

    if (!scrollable) {
      return content;
    }
    return SingleChildScrollView(
      padding: EdgeInsets.all(tokens.spaceLg),
      child: content,
    );
  }
}

class _PhaseSection extends StatelessWidget {
  const _PhaseSection({
    required this.phase,
    required this.completed,
    required this.enabled,
    required this.onToggle,
  });

  final EndingPhase phase;
  final Set<String> completed;
  final bool enabled;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final done = phase.steps
        .where((step) => completed.contains(step.id))
        .length;

    return AppPanel(
      key: ValueKey('endings-phase-${phase.id}'),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spaceMd,
              vertical: tokens.spaceSm,
            ),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.borderSoft)),
            ),
            child: Row(
              children: [
                Expanded(child: AppSectionLabel(phase.name)),
                Text(
                  '$done / ${phase.total}',
                  key: ValueKey('endings-phase-counter-${phase.id}'),
                  style: tokens.dataStyle.copyWith(color: tokens.muted),
                ),
              ],
            ),
          ),
          for (final step in phase.steps)
            _StepRow(
              step: step,
              done: completed.contains(step.id),
              enabled: enabled,
              onToggle: () => onToggle(step.id),
            ),
        ],
      ),
    );
  }
}

/// A full-row toggle with an explicit keyboard action for Enter and Space.
///
/// A custom checked square is used instead of [Checkbox] so the row owns the
/// focus node and one activation can never be handled twice.
class _StepRow extends StatefulWidget {
  const _StepRow({
    required this.step,
    required this.done,
    required this.enabled,
    required this.onToggle,
  });

  final EndingStep step;
  final bool done;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  State<_StepRow> createState() => _StepRowState();
}

class _StepRowState extends State<_StepRow> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'EndingStep');
  bool _focused = false;
  bool _hovered = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final active = _focused || _hovered;

    return FocusableActionDetector(
      focusNode: _focusNode,
      enabled: widget.enabled,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onToggle();
            return null;
          },
        ),
      },
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Semantics(
          checked: widget.done,
          enabled: widget.enabled,
          label: widget.step.title,
          onTap: widget.enabled ? widget.onToggle : null,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled
                ? () {
                    _focusNode.requestFocus();
                    widget.onToggle();
                  }
                : null,
            child: Container(
              key: ValueKey('endings-step-${widget.step.id}'),
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spaceMd,
                vertical: tokens.spaceSm,
              ),
              decoration: BoxDecoration(
                color: active
                    ? tokens.surfaceRaised
                    : widget.done
                    ? tokens.accentDeep
                    : null,
                border: Border(
                  left: BorderSide(
                    color: _focused
                        ? tokens.focusRing
                        : widget.done
                        ? tokens.accent
                        : tokens.borderSoft,
                    width: _focused ? tokens.focusRingWidth : 2,
                  ),
                  bottom: BorderSide(color: tokens.borderSoft),
                ),
              ),
              child: Row(
                children: [
                  _CheckMark(done: widget.done, enabled: widget.enabled),
                  SizedBox(width: tokens.spaceMd),
                  Expanded(
                    child: Text(
                      widget.step.title,
                      style: tokens.bodyStyle.copyWith(
                        color: widget.done ? tokens.accent : tokens.text,
                      ),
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

class _CheckMark extends StatelessWidget {
  const _CheckMark({required this.done, required this.enabled});

  final bool done;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final color = done
        ? tokens.accent
        : enabled
        ? tokens.border
        : tokens.borderSoft;
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: done ? tokens.accentDeep : null,
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(tokens.radiusSm),
      ),
      child: done ? Icon(Icons.check, size: 12, color: tokens.accent) : null,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: EdgeInsets.all(tokens.spaceMd),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: 0.08), tokens.surface),
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(tokens.radiusSm),
      ),
      child: Text(text, style: tokens.bodyStyle),
    );
  }
}

class _AttributionFooter extends StatelessWidget {
  const _AttributionFooter({required this.catalog, required this.launcher});

  final EndingCatalog? catalog;
  final ExternalUrlLauncher launcher;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final catalog = this.catalog;
    return Container(
      key: const Key('endings-attribution'),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spaceLg,
        vertical: tokens.spaceSm,
      ),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.borderSoft)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              catalog == null
                  ? 'Ending summaries adapted from the TarkovProject '
                        'storyline guide. Not affiliated with Battlestate Games.'
                  : '${catalog.attribution} No game art is bundled. Not '
                        'affiliated with Battlestate Games.',
              style: tokens.bodyStyle.copyWith(color: tokens.muted),
            ),
          ),
          if (catalog != null) ...[
            SizedBox(width: tokens.spaceLg),
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: ExternalLink(
                  key: const Key('endings-source-overview'),
                  url: catalog.source,
                  label: catalog.sourceName,
                  launcher: launcher,
                  maxLines: 1,
                ),
              ),
            ),
          ],
        ],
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
      key: const Key('endings-loading'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          SizedBox(height: tokens.spaceMd),
          Text('Loading ending guides…', style: tokens.bodyStyle),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final EndingAssetException error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Center(
      key: const Key('endings-error'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: EdgeInsets.all(tokens.spaceXl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ending guides could not be loaded',
                key: const Key('endings-error-title'),
                style: tokens.h1Style,
              ),
              SizedBox(height: tokens.spaceSm),
              Text(
                error.message,
                key: const Key('endings-error-message'),
                style: tokens.bodyStyle.copyWith(color: tokens.muted),
              ),
              SizedBox(height: tokens.spaceXs),
              Text(
                error.problem.name,
                key: const Key('endings-error-reason'),
                style: tokens.labelStyle,
              ),
              SizedBox(height: tokens.spaceLg),
              Align(
                alignment: Alignment.centerLeft,
                child: AppButton(
                  key: const Key('endings-error-retry'),
                  label: 'Try again',
                  onPressed: onRetry,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Center(
      key: const Key('endings-empty'),
      child: Text(
        'No ending paths are available in this build.',
        style: tokens.bodyStyle,
      ),
    );
  }
}
