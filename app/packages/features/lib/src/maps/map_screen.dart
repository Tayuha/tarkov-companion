import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';

import '../theme/app_primitives.dart';
import '../theme/app_tokens.dart';
import 'map_basemap.dart';
import 'map_focus.dart';
import 'map_layers.dart';
import 'map_plot.dart';

/// Supplies the per-task state the map pins filter on.
///
/// The shell adapts `QuestRepository.statuses` into this map once per profile
/// or selection. The map feature never derives availability itself.
typedef MapQuestStatesLoader =
    Future<Map<String, MapTaskQuestState>> Function();

/// The Maps destination: a searchable map picker, grouped marker filters and a
/// schematic coordinate plot with task pins.
///
/// The screen owns presentation state only. Map geometry and task zones come
/// from [MapRepository] and [MapTaskZoneRepository]; quest state comes from
/// [loadQuestStates] or the static [questStates] map, and opening a quest is
/// reported through [onOpenQuest] so the shell keeps routing.
///
/// The official basemap is drawn from [MapBasemap]: tarkov.dev tiles for maps
/// that publish them, a tarkov.dev SVG for the three vector-only maps, and the
/// schematic coordinate plot when neither is available. Tiles and SVGs are
/// fetched at runtime through the allowlisted client and cached on disk; no map
/// imagery is bundled.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.maps,
    required this.taskZones,
    this.basemap,
    this.loadQuestStates,
    this.questStates = const {},
    this.onOpenQuest,
    this.initialMapId,
    this.focus,
  });

  final MapRepository maps;
  final MapTaskZoneRepository taskZones;

  /// Basemap configuration and byte source. When omitted, the bundled
  /// `assets/map-config.json` and the per-user tile cache are loaded.
  final MapBasemap? basemap;

  /// Async state source used by the shell; takes precedence over [questStates].
  final MapQuestStatesLoader? loadQuestStates;

  /// Fixed state map for tests or a session without a quest repository.
  final Map<String, MapTaskQuestState> questStates;

  /// Called with the task id when the pin card's action is pressed.
  final ValueChanged<String>? onOpenQuest;

  /// Map to select once the list loads. Without it the first map is selected.
  final String? initialMapId;

  /// A request from the quest screen to reveal one objective zone.
  ///
  /// The requested map is selected first, then the matching pin is selected and
  /// the plot is framed on its bounds once the zones have loaded. A nonce that
  /// was already applied is ignored, so a rebuild does not steal the viewport
  /// back from a pan or zoom.
  final MapFocusRequest? focus;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapPlotController _plot = MapPlotController();
  final TextEditingController _mapSearch = TextEditingController();
  final TextEditingController _taskSearch = TextEditingController();

  List<MapSummary> _maps = const [];
  MapDetail? _detail;
  MapLayerCatalog _layers = const MapLayerCatalog(categories: []);
  List<MapTaskZone> _zones = const [];
  MapTaskFilters _filters = const MapTaskFilters();
  Set<String> _disabledCategories = <String>{};
  MapTaskPin? _selectedPin;
  String? _selectedMapId;
  String? _error;
  MapBasemap? _basemap;
  MapConfig? _config;
  late Future<MapBasemap?> _basemapReady;
  bool _ownsBasemap = false;
  bool _loading = true;
  int _generation = 0;
  MapFocusRequest? _pendingFocus;
  int? _appliedFocusNonce;

  @override
  void initState() {
    super.initState();
    _pendingFocus = widget.focus;
    _startBasemap();
    unawaited(_loadMaps());
  }

  @override
  void didUpdateWidget(covariant MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.maps != oldWidget.maps) {
      unawaited(_loadMaps());
    }
    if (widget.basemap != oldWidget.basemap) {
      if (_ownsBasemap) {
        _basemap?.dispose();
      }
      _startBasemap();
      final selected = _selectedMapId;
      if (selected != null) {
        unawaited(_loadMap(selected));
      }
    }
    if (widget.focus?.nonce != oldWidget.focus?.nonce) {
      _pendingFocus = widget.focus;
      _requestFocus();
    }
  }

  @override
  void dispose() {
    if (_ownsBasemap) {
      _basemap?.dispose();
    }
    _plot.dispose();
    _mapSearch.dispose();
    _taskSearch.dispose();
    super.dispose();
  }

  void _startBasemap() {
    final provided = widget.basemap;
    _ownsBasemap = provided == null;
    if (provided != null) {
      _basemap = provided;
      _config = null;
      _basemapReady = Future<MapBasemap?>.value(provided);
      return;
    }
    _basemap = null;
    _config = null;
    _basemapReady = MapBasemap.loadDefault();
    unawaited(
      _basemapReady.then((basemap) {
        if (!mounted) {
          basemap?.dispose();
          return;
        }
        setState(() => _basemap = basemap);
      }),
    );
  }

  Future<void> _loadMaps() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final maps = await widget.maps.listMaps();
      if (!mounted || generation != _generation) {
        return;
      }
      final pending = _pendingFocus;
      if (pending != null && !maps.any((map) => map.id == pending.mapId)) {
        _appliedFocusNonce = pending.nonce;
        _pendingFocus = null;
      }
      final wanted = _pendingFocus?.mapId ?? widget.initialMapId;
      final selected = maps.any((map) => map.id == wanted)
          ? wanted
          : (maps.isEmpty ? null : maps.first.id);
      setState(() {
        _maps = maps;
        _selectedMapId = selected;
      });
      if (selected != null) {
        await _loadMap(selected);
      } else {
        setState(() => _loading = false);
      }
    } on Object catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _loadMap(String mapId) async {
    final generation = ++_generation;
    setState(() {
      _selectedMapId = mapId;
      _loading = true;
      _error = null;
      _selectedPin = null;
    });
    try {
      final states = await _loadStates();
      final detail = await widget.maps.findById(mapId);
      final zones = detail == null
          ? MapTaskZoneResult.empty
          : await widget.taskZones.forMap(mapId, states: states);
      final basemap = await _basemapReady;
      if (!mounted || generation != _generation) {
        return;
      }
      final config = detail == null ? null : basemap?.configFor(detail.summary);
      final layers = detail == null
          ? const MapLayerCatalog(categories: [])
          : MapLayerCatalog.forMap(detail, zones: zones.zones);
      final focusPin = _takeFocusPin(mapId, zones.zones);
      _plot.setBounds(
        config?.projection.bounds ?? detail?.bounds ?? MapBounds.empty,
        projection: config?.projection,
      );
      setState(() {
        _basemap = basemap ?? _basemap;
        _config = config;
        _detail = detail;
        _zones = zones.zones;
        _layers = layers;
        _disabledCategories = <String>{};
        _selectedPin = focusPin;
        _loading = false;
      });
      if (focusPin != null) {
        _centerOnPin(focusPin);
      }
    } on Object catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<Map<String, MapTaskQuestState>> _loadStates() async {
    final loader = widget.loadQuestStates;
    if (loader == null) {
      return widget.questStates;
    }
    try {
      return await loader();
    } on Object {
      return widget.questStates;
    }
  }

  List<MapTaskPin> get _filteredPins => visibleTaskPins(_zones, _filters);

  /// Pins drawn on the plot.
  ///
  /// A focused pin stays visible even when the current filters exclude it, so
  /// pressing "show on map" cannot land on an empty plot. Any later filter
  /// change drops the selection through [_setFilters] as usual.
  List<MapTaskPin> get _visiblePins {
    final pins = _filteredPins;
    final selected = _selectedPin;
    if (selected == null || pins.any((pin) => pin.id == selected.id)) {
      return pins;
    }
    return List.unmodifiable(<MapTaskPin>[...pins, selected]);
  }

  List<MapMarker> get _visibleMarkers =>
      _layers.markersFor(_disabledCategories);

  /// The pin for [request] among the zones already loaded on [mapId].
  MapTaskPin? _pinForFocus(
    MapFocusRequest request,
    String mapId,
    List<MapTaskZone> zones,
  ) {
    for (final zone in zones) {
      if (zone.taskId != request.taskId || zone.mapId != mapId) {
        continue;
      }
      final objectiveId = request.objectiveId;
      if (objectiveId != null && zone.objectiveId != objectiveId) {
        continue;
      }
      return MapTaskPin(zone: zone);
    }
    return null;
  }

  /// Consumes [MapFocusRequest.focus] when its map matches [mapId].
  ///
  /// An unknown objective (or a map with no matching zone) marks the nonce as
  /// applied and returns `null`, so the request is ignored instead of retrying
  /// on every rebuild.
  MapTaskPin? _takeFocusPin(String mapId, List<MapTaskZone> zones) {
    final request = _pendingFocus;
    if (request == null ||
        request.nonce == _appliedFocusNonce ||
        request.mapId != mapId) {
      return null;
    }
    _appliedFocusNonce = request.nonce;
    _pendingFocus = null;
    return _pinForFocus(request, mapId, zones);
  }

  /// Applies a new focus request to already-loaded state, or selects its map.
  void _requestFocus() {
    final request = _pendingFocus;
    if (request == null || _maps.isEmpty) {
      return;
    }
    if (!_maps.any((map) => map.id == request.mapId)) {
      _appliedFocusNonce = request.nonce;
      _pendingFocus = null;
      return;
    }
    if (_selectedMapId != request.mapId) {
      unawaited(_loadMap(request.mapId));
      return;
    }
    if (_loading) {
      // The in-flight load applies the pending request when zones arrive.
      return;
    }
    final pin = _takeFocusPin(request.mapId, _zones);
    setState(() => _selectedPin = pin);
    if (pin != null) {
      _centerOnPin(pin);
    }
  }

  /// Frames [pin] once the plot has a viewport, retrying the next frame when
  /// the map was just built.
  void _centerOnPin(MapTaskPin pin, [int attempts = 2]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _detail == null) {
        return;
      }
      if (!_plot.isReady) {
        if (attempts > 0) {
          _centerOnPin(pin, attempts - 1);
          WidgetsBinding.instance.scheduleFrame();
        }
        return;
      }
      _plot.focus(projectMapBounds(pin.zone.bounds, _config?.projection));
    });
  }

  void _selectMap(String mapId) {
    if (mapId == _selectedMapId) {
      return;
    }
    unawaited(_loadMap(mapId));
  }

  void _setFilters(MapTaskFilters filters) {
    setState(() {
      _filters = filters;
      if (_selectedPin != null &&
          !_filteredPins.any((pin) => pin.id == _selectedPin!.id)) {
        _selectedPin = null;
      }
    });
  }

  void _toggleCategory(String id) {
    setState(() {
      if (!_disabledCategories.add(id)) {
        _disabledCategories.remove(id);
      }
    });
  }

  void _toggleGroup(MapLayerGroup group) {
    final ids = {for (final category in _layers.forGroup(group)) category.id};
    if (ids.isEmpty) {
      return;
    }
    final allEnabled = ids.every((id) => !_disabledCategories.contains(id));
    setState(() {
      if (allEnabled) {
        _disabledCategories.addAll(ids);
      } else {
        _disabledCategories.removeAll(ids);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Text(
          'The map could not be read. $_error',
          key: const Key('map-error'),
          textAlign: TextAlign.center,
        ),
      );
    }
    if (_maps.isEmpty && !_loading) {
      return const Center(
        child: Text('No maps are applied yet.', key: Key('map-empty-catalog')),
      );
    }

    return LayoutBuilder(
      key: const Key('map-screen'),
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 236, child: _buildPicker(compact: false)),
              const VerticalDivider(width: 1),
              SizedBox(width: 286, child: _buildFilterPanel()),
              const VerticalDivider(width: 1),
              Expanded(child: _buildPlotArea()),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 86, child: _buildPicker(compact: true)),
            const Divider(height: 1),
            SizedBox(height: 190, child: _buildFilterPanel()),
            const Divider(height: 1),
            Expanded(child: _buildPlotArea()),
          ],
        );
      },
    );
  }

  Widget _buildPicker({required bool compact}) {
    final tokens = AppTokens.of(context);
    final query = _mapSearch.text.trim().toLowerCase();
    final maps = [
      for (final map in _maps)
        if (query.isEmpty ||
            map.name.toLowerCase().contains(query) ||
            map.normalizedName.contains(query))
          map,
    ];

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spaceMd,
              vertical: tokens.spaceSm,
            ),
            child: _mapSearchField(tokens),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: tokens.spaceMd),
              itemCount: maps.length,
              separatorBuilder: (_, _) => SizedBox(width: tokens.spaceSm),
              itemBuilder: (context, index) {
                final map = maps[index];
                return Center(
                  child: AppChip(
                    key: ValueKey('map-picker-item-${map.id}'),
                    label: map.name,
                    selected: map.id == _selectedMapId,
                    onTap: () => _selectMap(map.id),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.all(tokens.spaceMd),
          child: _mapSearchField(tokens),
        ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.symmetric(horizontal: tokens.spaceSm),
            itemCount: maps.length,
            itemBuilder: (context, index) {
              final map = maps[index];
              final selected = map.id == _selectedMapId;
              return Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: ValueKey('map-picker-item-${map.id}'),
                  onTap: () => _selectMap(map.id),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.spaceSm,
                      vertical: tokens.spaceMd,
                    ),
                    margin: EdgeInsets.only(bottom: tokens.spaceXs),
                    decoration: BoxDecoration(
                      color: selected ? tokens.accentDeep : null,
                      border: Border(
                        left: BorderSide(
                          color: selected ? tokens.accent : tokens.borderSoft,
                          width: 2,
                        ),
                      ),
                    ),
                    child: Text(
                      map.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.bodyStyle.copyWith(
                        color: selected ? tokens.accent : tokens.text,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _mapSearchField(AppTokens tokens) => TextField(
    key: const Key('map-picker-search'),
    controller: _mapSearch,
    onChanged: (_) => setState(() {}),
    style: tokens.bodyStyle,
    decoration: InputDecoration(
      isDense: true,
      hintText: 'Find a map',
      prefixIcon: const Icon(Icons.search, size: 18),
      contentPadding: EdgeInsets.symmetric(
        horizontal: tokens.spaceSm,
        vertical: tokens.spaceSm,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radiusSm),
      ),
    ),
  );

  Widget _buildFilterPanel() {
    final tokens = AppTokens.of(context);
    final traders = <String, String>{
      for (final zone in _zones)
        if (zone.traderId != null)
          zone.traderId!: zone.traderName ?? zone.traderId!,
    };
    final traderIds = traders.keys.toList()..sort();

    return SingleChildScrollView(
      padding: EdgeInsets.all(tokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionLabel('Task pins'),
          SizedBox(height: tokens.spaceSm),
          TextField(
            key: const Key('map-task-search'),
            controller: _taskSearch,
            onChanged: (value) => _setFilters(_filters.withSearch(value)),
            style: tokens.bodyStyle,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search quests and objectives',
              prefixIcon: const Icon(Icons.search, size: 18),
              contentPadding: EdgeInsets.symmetric(
                horizontal: tokens.spaceSm,
                vertical: tokens.spaceSm,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(tokens.radiusSm),
              ),
            ),
          ),
          SizedBox(height: tokens.spaceSm),
          Row(
            children: [
              Expanded(
                child: AppChip(
                  key: const Key('map-task-active-only'),
                  label: 'Active only',
                  selected: _filters.activeOnly,
                  onTap: () => _setFilters(
                    _filters.withActiveOnly(!_filters.activeOnly),
                  ),
                ),
              ),
              SizedBox(width: tokens.spaceSm),
              Text(
                '${_visiblePins.length} pins',
                key: const Key('map-task-pin-count'),
                style: tokens.labelStyle,
              ),
            ],
          ),
          SizedBox(height: tokens.spaceSm),
          Wrap(
            spacing: tokens.spaceXs,
            runSpacing: tokens.spaceXs,
            children: [
              for (final state in MapTaskStateFilter.values)
                AppChip(
                  key: ValueKey('map-task-state-${state.name}'),
                  label: state.label,
                  selected: _filters.state == state,
                  onTap: () => _setFilters(_filters.withState(state)),
                ),
            ],
          ),
          if (traderIds.isNotEmpty) ...[
            SizedBox(height: tokens.spaceMd),
            const AppSectionLabel('Trader'),
            SizedBox(height: tokens.spaceXs),
            Wrap(
              spacing: tokens.spaceXs,
              runSpacing: tokens.spaceXs,
              children: [
                AppChip(
                  key: const Key('map-task-trader-all'),
                  label: 'All traders',
                  selected: !_filters.hasTrader,
                  onTap: () => _setFilters(_filters.withTrader(null)),
                ),
                for (final id in traderIds)
                  AppChip(
                    key: ValueKey('map-task-trader-$id'),
                    label: traders[id]!,
                    selected: _filters.traderId == id,
                    onTap: () => _setFilters(_filters.withTrader(id)),
                  ),
              ],
            ),
          ],
          SizedBox(height: tokens.spaceLg),
          const AppSectionLabel('Layers'),
          SizedBox(height: tokens.spaceXs),
          for (final group in MapLayerGroup.values) ...[
            SizedBox(height: tokens.spaceSm),
            _LayerGroupHeader(
              group: group,
              count: _layers.countForGroup(group),
              enabled: _layers
                  .forGroup(group)
                  .every(
                    (category) => !_disabledCategories.contains(category.id),
                  ),
              onTap: () => _toggleGroup(group),
            ),
            for (final category in _layers.forGroup(group))
              _LayerCategoryRow(
                category: category,
                enabled: !_disabledCategories.contains(category.id),
                onTap: () => _toggleCategory(category.id),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildPlotArea() {
    final tokens = AppTokens.of(context);
    final detail = _detail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.spaceLg,
            vertical: tokens.spaceSm,
          ),
          decoration: BoxDecoration(
            color: tokens.surface,
            border: Border(bottom: BorderSide(color: tokens.borderSoft)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  detail?.name ?? 'Map',
                  key: const Key('map-title'),
                  style: tokens.h2Style,
                ),
              ),
              if (detail != null) ...[
                SizedBox(width: tokens.spaceMd),
                Flexible(
                  child: Text(
                    _mapMeta(detail),
                    key: const Key('map-meta'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: tokens.labelStyle,
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: _loading && detail == null
                    ? const Center(child: CircularProgressIndicator())
                    : detail == null
                    ? const Center(
                        child: Text(
                          'Select a map.',
                          key: Key('map-no-selection'),
                        ),
                      )
                    : MapPlot(
                        key: const Key('map-plot'),
                        map: detail,
                        controller: _plot,
                        markers: _visibleMarkers,
                        pins: _visiblePins,
                        config: _config,
                        tileSource: _basemap?.tiles,
                        selectedPinId: _selectedPin?.id,
                        onPinTap: (pin) => setState(() => _selectedPin = pin),
                        onReset: () => setState(() => _selectedPin = null),
                      ),
              ),
              Positioned(
                top: tokens.spaceSm,
                left: tokens.spaceSm,
                child: AppButton(
                  key: const Key('map-plot-reset'),
                  label: 'Reset',
                  variant: AppButtonVariant.ghost,
                  onPressed: () {
                    _plot.reset();
                    setState(() => _selectedPin = null);
                  },
                ),
              ),
              if (_config != null && _config!.hasBasemap)
                Positioned(
                  left: tokens.spaceSm,
                  bottom: tokens.spaceSm,
                  child: IgnorePointer(child: _buildAttribution(tokens)),
                ),
              if (_selectedPin != null)
                Positioned(
                  right: tokens.spaceLg,
                  bottom: tokens.spaceLg,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: _buildPinCard(_selectedPin!, tokens),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAttribution(AppTokens tokens) {
    final config = _config!;
    final author = config.author;
    return Container(
      key: const Key('map-attribution'),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spaceSm,
        vertical: tokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: tokens.surface.withValues(alpha: 0.86),
        border: Border.all(color: tokens.borderSoft),
        borderRadius: BorderRadius.circular(tokens.radiusSm),
      ),
      child: Text(
        author == null
            ? 'Basemap © tarkov.dev'
            : 'Basemap © tarkov.dev · $author',
        style: tokens.labelStyle.copyWith(color: tokens.muted),
      ),
    );
  }

  Widget _buildPinCard(MapTaskPin pin, AppTokens tokens) {
    final zone = pin.zone;
    return AppPanel(
      key: const Key('map-pin-card'),
      label: 'Task pin',
      trailing: IconButton(
        key: const Key('map-pin-close'),
        icon: const Icon(Icons.close, size: 16),
        onPressed: () => setState(() => _selectedPin = null),
      ),
      padding: EdgeInsets.all(tokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            zone.taskName,
            key: const Key('map-pin-quest'),
            style: tokens.h2Style,
          ),
          SizedBox(height: tokens.spaceXs),
          Text(
            [
              if (zone.traderName != null) zone.traderName!,
              '${zone.objectiveTypeLabel} objective',
              if (zone.optional) 'optional',
            ].join(' · '),
            key: const Key('map-pin-meta'),
            style: tokens.labelStyle,
          ),
          SizedBox(height: tokens.spaceSm),
          Text(
            zone.objectiveDescription,
            key: const Key('map-pin-objective'),
            style: tokens.bodyStyle,
          ),
          if (zone.minPlayerLevel != null) ...[
            SizedBox(height: tokens.spaceXs),
            Text('Level ${zone.minPlayerLevel}+', style: tokens.labelStyle),
          ],
          SizedBox(height: tokens.spaceMd),
          AppButton(
            key: const Key('map-pin-open-quest'),
            label: 'Open quest',
            onPressed: widget.onOpenQuest == null
                ? null
                : () => widget.onOpenQuest!(zone.taskId),
          ),
        ],
      ),
    );
  }

  String _mapMeta(MapDetail map) {
    final parts = <String>[
      if (map.players != null) '${map.players} players',
      if (map.raidDuration != null) '${map.raidDuration} min',
      if (map.minPlayerLevel != null) 'Level ${map.minPlayerLevel}+',
    ];
    return parts.join(' · ');
  }
}

class _LayerGroupHeader extends StatelessWidget {
  const _LayerGroupHeader({
    required this.group,
    required this.count,
    required this.enabled,
    required this.onTap,
  });

  final MapLayerGroup group;
  final int count;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('map-layer-group-${group.name}'),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: tokens.spaceXs),
          child: Row(
            children: [
              Icon(
                enabled
                    ? Icons.check_box_outlined
                    : Icons.check_box_outline_blank,
                size: 16,
                color: enabled ? tokens.accent : tokens.dim,
              ),
              SizedBox(width: tokens.spaceSm),
              Expanded(
                child: Text(
                  group.label,
                  style: tokens.bodyStyle.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '$count',
                key: ValueKey('map-layer-group-count-${group.name}'),
                style: tokens.dataStyle.copyWith(color: tokens.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LayerCategoryRow extends StatelessWidget {
  const _LayerCategoryRow({
    required this.category,
    required this.enabled,
    required this.onTap,
  });

  final MapLayerCategory category;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('map-layer-${category.id}'),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.only(
            left: tokens.spaceLg,
            top: tokens.spaceXs,
            bottom: tokens.spaceXs,
          ),
          child: Row(
            children: [
              Icon(
                enabled
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 14,
                color: enabled ? tokens.muted : tokens.dim,
              ),
              SizedBox(width: tokens.spaceSm),
              Icon(category.icon, size: 14, color: tokens.muted),
              SizedBox(width: tokens.spaceXs),
              Expanded(
                child: Text(
                  category.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.bodyStyle.copyWith(
                    color: enabled ? tokens.text : tokens.dim,
                  ),
                ),
              ),
              Text(
                '${category.count}',
                key: ValueKey('map-layer-count-${category.id}'),
                style: tokens.dataStyle.copyWith(color: tokens.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
