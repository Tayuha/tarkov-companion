import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../theme/app_primitives.dart';
import '../theme/app_tokens.dart';
import 'map_basemap.dart';
import 'map_focus.dart';
import 'map_layers.dart';
import 'map_plot.dart';

/// The quest detail location panel.
///
/// The panel reads the selected quest's objective zones through
/// [MapTaskZoneRepository.forTask], chooses the first zone's map (the zones are
/// ordered by objective, so the choice is stable) and reuses [MapPlot] as a
/// compact preview. A quest with zones on several maps can only preview one
/// map here; "Open in map" hands the full map view its focus request, where
/// every map's pins remain available.
///
/// No game art is bundled: the panel draws the schematic plot, or the official
/// basemap when a [MapBasemap] is supplied or can be loaded from the bundled
/// configuration. A loaded basemap is owned and disposed by this widget; a
/// supplied one stays the caller's.
class QuestMapPanel extends StatefulWidget {
  const QuestMapPanel({
    super.key,
    required this.maps,
    required this.taskZones,
    required this.questId,
    this.basemap,
    this.onOpenMap,
    this.questStates = const {},
    this.height = 260,
  });

  final MapRepository maps;
  final MapTaskZoneRepository taskZones;
  final String questId;

  /// Basemap configuration and bytes. When omitted the panel loads the bundled
  /// configuration and owns the result.
  final MapBasemap? basemap;

  /// Called with the map, task and primary objective when "Open in map" is
  /// pressed. The shell switches to the Maps tab with a corresponding focus.
  final void Function(String mapId, String taskId, String objectiveId)?
  onOpenMap;

  /// Optional quest states for the pins, matching the Maps tab projection.
  final Map<String, MapTaskQuestState> questStates;

  /// Height of the embedded plot.
  final double height;

  @override
  State<QuestMapPanel> createState() => _QuestMapPanelState();
}

class _QuestMapPanelState extends State<QuestMapPanel> {
  final MapPlotController _plot = MapPlotController();

  MapBasemap? _basemap;
  MapConfig? _config;
  MapDetail? _detail;
  MapTaskZoneResult? _result;
  List<MapTaskPin> _pins = const [];
  MapTaskZone? _primary;
  late Future<MapBasemap?> _basemapReady;
  bool _ownsBasemap = false;
  bool _loading = true;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _startBasemap();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant QuestMapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.basemap != widget.basemap) {
      if (_ownsBasemap) {
        _basemap?.dispose();
      }
      _startBasemap();
      unawaited(_load());
      return;
    }
    if (oldWidget.questId != widget.questId ||
        oldWidget.maps != widget.maps ||
        oldWidget.taskZones != widget.taskZones ||
        oldWidget.questStates != widget.questStates) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    if (_ownsBasemap) {
      _basemap?.dispose();
    }
    _plot.dispose();
    super.dispose();
  }

  void _startBasemap() {
    final provided = widget.basemap;
    _ownsBasemap = provided == null;
    if (provided != null) {
      _basemap = provided;
      _basemapReady = Future<MapBasemap?>.value(provided);
      return;
    }
    _basemap = null;
    _basemapReady = MapBasemap.loadDefault();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.taskZones.forTask(
        widget.questId,
        states: widget.questStates,
      );
      if (!mounted || generation != _generation) {
        return;
      }
      if (result.isEmpty) {
        setState(() {
          _result = result;
          _detail = null;
          _config = null;
          _pins = const [];
          _primary = null;
          _loading = false;
        });
        return;
      }

      final primary = result.zones.first;
      final detail = await widget.maps.findById(primary.mapId);
      final basemap = await _basemapReady;
      if (!mounted || generation != _generation) {
        return;
      }
      final config = detail == null ? null : basemap?.configFor(detail.summary);
      final pins = List<MapTaskPin>.unmodifiable([
        for (final zone in result.zones)
          if (zone.mapId == primary.mapId) MapTaskPin(zone: zone),
      ]);
      _plot.setBounds(
        config?.projection.bounds ?? detail?.bounds ?? MapBounds.empty,
        projection: config?.projection,
      );
      setState(() {
        _basemap = basemap ?? _basemap;
        _config = config;
        _detail = detail;
        _result = result;
        _pins = pins;
        _primary = primary;
        _loading = false;
      });
      _centerOn(primary);
    } on Object catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  /// Frames the primary zone after layout; the first pass has no viewport.
  void _centerOn(MapTaskZone zone, [int attempts = 2]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _detail == null) {
        return;
      }
      if (!_plot.isReady) {
        if (attempts > 0) {
          _centerOn(zone, attempts - 1);
          WidgetsBinding.instance.scheduleFrame();
        }
        return;
      }
      _plot.focus(projectMapBounds(zone.bounds, _config?.projection));
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    if (_loading) {
      return SizedBox(
        height: widget.height,
        child: const Center(
          child: CircularProgressIndicator(key: Key('quest-location-loading')),
        ),
      );
    }
    if (_error != null) {
      return _note(
        'The location map could not be read.',
        key: const Key('quest-location-error'),
        tokens: tokens,
      );
    }
    final result = _result;
    if (result == null || result.isEmpty) {
      return _note(
        'No mapped objectives',
        key: const Key('quest-location-empty'),
        tokens: tokens,
      );
    }
    final detail = _detail;
    final primary = _primary;
    if (detail == null || primary == null) {
      return _note(
        'The objective map is not in the applied dataset.',
        key: const Key('quest-location-missing-map'),
        tokens: tokens,
      );
    }

    final config = _config;
    final selectedId = MapTaskPin(zone: primary).id;
    return AppPanel(
      key: const Key('quest-location-panel'),
      label: 'Location',
      trailing: Text(
        detail.name,
        key: const Key('quest-location-map'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: tokens.labelStyle.copyWith(color: tokens.muted),
      ),
      padding: EdgeInsets.all(tokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: widget.height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: tokens.borderSoft),
                borderRadius: BorderRadius.circular(tokens.radiusSm),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tokens.radiusSm),
                child: MapPlot(
                  key: const Key('quest-location-plot'),
                  map: detail,
                  controller: _plot,
                  markers: const [],
                  pins: _pins,
                  config: config,
                  tileSource: _basemap?.tiles,
                  selectedPinId: selectedId,
                ),
              ),
            ),
          ),
          SizedBox(height: tokens.spaceSm),
          Row(
            children: [
              if (config != null && config.hasBasemap)
                Flexible(
                  child: Text(
                    config.author == null
                        ? 'Basemap © tarkov.dev'
                        : 'Basemap © tarkov.dev · ${config.author}',
                    key: const Key('quest-location-attribution'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.labelStyle.copyWith(color: tokens.muted),
                  ),
                )
              else
                Flexible(
                  child: Text(
                    '${_pins.length} mapped '
                    '${_pins.length == 1 ? 'objective' : 'objectives'}',
                    key: const Key('quest-location-count'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.labelStyle.copyWith(color: tokens.muted),
                  ),
                ),
              SizedBox(width: tokens.spaceMd),
              AppButton(
                key: const Key('quest-location-open'),
                label: 'Open in map',
                variant: AppButtonVariant.ghost,
                onPressed: widget.onOpenMap == null
                    ? null
                    : () => widget.onOpenMap!(
                        detail.id,
                        primary.taskId,
                        primary.objectiveId,
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _note(String message, {required Key key, required AppTokens tokens}) {
    return Padding(
      key: key,
      padding: EdgeInsets.symmetric(vertical: tokens.spaceSm),
      child: Text(
        message,
        style: tokens.bodyStyle.copyWith(color: tokens.muted),
      ),
    );
  }
}
