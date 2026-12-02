import 'package:material_ui/material_ui.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

/// The primary navigation shell shown once game data is available.
///
/// Layout:
///
/// * at 700 logical pixels and wider, a persistent [NavigationRail] sits left
///   of the content, which is the Linux desktop layout;
/// * below 700, the same destinations move to a bottom [NavigationBar] for the
///   future phone layout.
///
/// The primary destinations live in an [IndexedStack], so every screen stays
/// mounted while another is shown. Search text, filters, scroll position and a
/// pending debounce therefore survive a tab switch; the shell never rebuilds a
/// screen from scratch. The eager first build is cheap against the local
/// database and is what makes the preserved state possible.
///
/// The app bar title follows the selected tab. Rows are routed here, not in the
/// feature screens: an item tap pushes [ItemDetailScreen], and a quest tap from
/// either Quests or a map pin pushes [QuestDetailScreen]. [onQuestSelected] is
/// a test seam that overrides the default quest navigation when supplied.
///
/// **Items**, **Quests** and **Maps** are always present. The map tab renders
/// [MapScreen] and needs [maps] and [mapTaskZones]; without them it shows an
/// unavailable notice like a session without the catalog.
///
/// When [profileServices] is supplied an additional **Profiles** destination
/// appears after Maps. It renders [ProfilesScreen] and reports the active
/// profile back here, so the Quests and Maps tabs switch to the new profile and
/// refresh their derived availability without an app restart. Without the
/// services the shell keeps its original two tabs, which is what lets the shell
/// tests build a session with no profile wiring.
///
/// When [endings] and [endingProgress] are supplied, an **Endings** destination
/// appears between Maps and Profiles. It renders [EndingsScreen] for the active
/// profile. The shell tests that omit the ending services keep their original
/// tab set, so the destination is additive.
///
/// A footer below the body carries the background update status, the schedule
/// and **Check now**, plus the entry point to [AboutScreen]. Keeping these out
/// of the rail leaves the primary destinations (Items, Quests, Maps, Profiles)
/// on one consistent line and gives update errors a non-modal place to appear.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.catalog,
    this.quests,
    this.maps,
    this.mapTaskZones,
    this.mapQuestStates,
    this.hideout,
    this.hideoutRequirements,
    this.activeProfileId,
    this.profileServices,
    this.endings,
    this.endingProgress,
    this.updates,
    this.dataBundle,
    this.upstreamCheck,
    this.imageCache,
    this.priceHistory,
    this.progressFilePicker,
    this.appVersion = '0.1.2',
    this.onQuestSelected,
  });

  /// Query facade for the catalog. Null only in shell tests that build a
  /// session without SQLite; the production session always provides it.
  final CatalogRepository? catalog;

  /// Query facade for the quest list. Null for the same reason.
  final QuestRepository? quests;

  /// Read access to the applied maps and task zones.
  ///
  /// Both are optional so a shell test without SQLite can still build the
  /// original two tabs; the Maps destination shows an unavailable notice when
  /// the session did not provide them.
  final MapRepository? maps;
  final MapTaskZoneRepository? mapTaskZones;

  /// Hideout stations, built-level progress and the items-needed aggregation.
  ///
  /// Both are optional so shell tests can build without SQLite; the Hideout
  /// tab is omitted until both are supplied.
  final HideoutRepository? hideout;
  final RequirementSummaryRepository? hideoutRequirements;

  /// Overrides the per-task state source the map pins filter on.
  ///
  /// Production derives it from [quests] and the active profile; tests can
  /// supply a fixed map.
  final MapQuestStatesLoader? mapQuestStates;

  /// Profile whose progress supplies quest state badges.
  final String? activeProfileId;

  /// Profile management services; when present the shell adds the Profiles
  /// tab. Production passes the session value, shell tests leave it null.
  final ProfileServices? profileServices;

  /// Bundled ending definitions and the profile-scoped progress store.
  ///
  /// Both are optional so a shell test without ending wiring keeps the original
  /// tab set. When present, the **Endings** tab sits between Maps and Profiles.
  final EndingRepository? endings;
  final EndingProgressRepository? endingProgress;

  /// Background update controls and status, when the session has them.
  ///
  /// Null keeps the footer to the About entry only, which is what shell tests
  /// without a scheduler use.
  final UpdateCheckControl? updates;

  /// Locally applied data summary shown on the About screen.
  final DataBundleStatus? dataBundle;

  /// Set when the shell can check the upstream without blocking local data.
  ///
  /// Production adapts `SyncService.prepare`; tests and sessions without a
  /// network seam leave it null, which keeps the catalog and quests offline
  /// strip dormant.
  final UpstreamCheck? upstreamCheck;

  /// Disk-backed item artwork cache shared by the list and detail routes.
  ///
  /// Null keeps placeholders, which is what shell tests without a network
  /// seam use.
  final ItemImageCache? imageCache;

  /// The one price-history repository shared by every item detail route.
  ///
  /// Null keeps the history section hidden, which is what shell tests without
  /// a network seam use. Production passes the session value.
  final PriceHistoryRepository? priceHistory;

  /// File-dialog seam forwarded to [ProfilesScreen].
  ///
  /// Null keeps the production platform dialog. The end-to-end widget test
  /// injects a directory-backed picker, which is the only way to drive export
  /// and import without a native window.
  final ProgressFilePicker? progressFilePicker;

  /// Version written into exported progress files and shown on About.
  final String appVersion;

  /// Test seam: when supplied, a quest tap reports the id instead of pushing
  /// [QuestDetailScreen]. Production leaves it null.
  final ValueChanged<String>? onQuestSelected;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  /// Windows narrower than this use the bottom bar.
  static const double _railBreakpoint = 700;

  _HomeTab _tab = _HomeTab.items;
  late String? _activeProfileId = widget.activeProfileId;

  /// The map focus the Maps tab should apply, and the nonce that makes a
  /// repeated request for the same objective re-apply.
  MapFocusRequest? _mapFocus;
  int _questReloadToken = 0;
  int _focusNonce = 0;

  /// Bumped on every profile change so the mounted Quests tab re-derives
  /// availability (a level edit keeps the same profile id).
  int _profileRevision = 0;

  List<_HomeTab> get _tabs => <_HomeTab>[
    _HomeTab.items,
    _HomeTab.quests,
    _HomeTab.maps,
    if (widget.hideout != null && widget.hideoutRequirements != null)
      _HomeTab.hideout,
    if (widget.endings != null && widget.endingProgress != null)
      _HomeTab.endings,
    if (widget.profileServices != null) _HomeTab.profiles,
  ];

  @override
  void didUpdateWidget(covariant HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeProfileId != oldWidget.activeProfileId) {
      _activeProfileId = widget.activeProfileId;
    }
    if (_tabs.contains(_tab) == false) {
      _tab = _HomeTab.items;
    }
  }

  void _selectTab(int index) {
    final tabs = _tabs;
    if (index < 0 || index >= tabs.length) {
      return;
    }
    final next = tabs[index];
    if (next == _tab) {
      return;
    }
    setState(() => _tab = next);
  }

  void _onProfileChanged(Profile? active) {
    setState(() {
      _activeProfileId = active?.id;
      _profileRevision++;
    });
  }

  void _openItem(String itemId) {
    final catalog = widget.catalog;
    if (catalog == null) {
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ItemDetailScreen(
          repository: catalog,
          itemId: itemId,
          upstreamCheck: widget.upstreamCheck,
          imageCache: widget.imageCache,
          priceHistory: widget.priceHistory,
        ),
      ),
    );
  }

  void _openAbout() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            AboutScreen(appVersion: widget.appVersion, data: widget.dataBundle),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= _railBreakpoint;
    final tabs = _tabs;
    // Six destinations do not fit a phone bottom bar; use the drawer there.
    final useDrawer = !wide && tabs.length > 5;
    final body = IndexedStack(
      index: tabs.indexOf(_tab),
      children: <Widget>[
        KeyedSubtree(key: const Key('home-items-tab'), child: _buildItemsTab()),
        KeyedSubtree(
          key: Key('home-quests-tab-$_profileRevision'),
          child: _buildQuestsTab(),
        ),
        KeyedSubtree(
          key: Key('home-maps-tab-$_profileRevision'),
          child: _buildMapsTab(),
        ),
        if (widget.hideout != null && widget.hideoutRequirements != null)
          KeyedSubtree(
            key: Key('home-hideout-tab-$_profileRevision'),
            child: _buildHideoutTab(),
          ),
        if (widget.endings != null && widget.endingProgress != null)
          KeyedSubtree(
            key: Key('home-endings-tab-$_profileRevision'),
            child: _buildEndingsTab(),
          ),
        if (widget.profileServices != null)
          KeyedSubtree(
            key: const Key('home-profiles-tab'),
            child: _buildProfilesTab(),
          ),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(_tab.label, key: const Key('home-tab-title'))),
      drawer: useDrawer
          ? NavigationDrawer(
              key: const Key('home-navigation-drawer'),
              selectedIndex: tabs.indexOf(_tab),
              onDestinationSelected: (index) {
                // The drawer is a Scaffold local-history entry, not a route
                // tab. Close it before swapping the body so phones land on
                // the selected destination.
                Navigator.of(context).maybePop();
                _selectTab(index);
              },
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppTokens.of(context).spaceLg,
                    AppTokens.of(context).spaceXl,
                    AppTokens.of(context).spaceLg,
                    AppTokens.of(context).spaceMd,
                  ),
                  child: Text(
                    'TARKOV COMPANION',
                    style: AppTokens.of(context).h2Style,
                  ),
                ),
                for (final tab in tabs)
                  NavigationDrawerDestination(
                    key: Key('home-drawer-${tab.name}'),
                    icon: Icon(_tabIcon(tab)),
                    selectedIcon: Icon(_tabIcon(tab, selected: true)),
                    label: Text(tab.label),
                  ),
              ],
            )
          : null,
      body: Column(
        children: <Widget>[
          Expanded(
            child: wide
                ? Row(
                    children: <Widget>[
                      NavigationRail(
                        key: const Key('home-navigation-rail'),
                        selectedIndex: tabs.indexOf(_tab),
                        onDestinationSelected: _selectTab,
                        labelType: NavigationRailLabelType.all,
                        destinations: <NavigationRailDestination>[
                          const NavigationRailDestination(
                            icon: Icon(Icons.inventory_2_outlined),
                            selectedIcon: Icon(Icons.inventory_2),
                            label: Text(
                              'Items',
                              key: Key('home-rail-items-label'),
                            ),
                          ),
                          const NavigationRailDestination(
                            icon: Icon(Icons.checklist_outlined),
                            selectedIcon: Icon(Icons.checklist),
                            label: Text(
                              'Quests',
                              key: Key('home-rail-quests-label'),
                            ),
                          ),
                          const NavigationRailDestination(
                            icon: Icon(Icons.map_outlined),
                            selectedIcon: Icon(Icons.map),
                            label: Text(
                              'Maps',
                              key: Key('home-rail-maps-label'),
                            ),
                          ),
                          if (widget.hideout != null &&
                              widget.hideoutRequirements != null)
                            const NavigationRailDestination(
                              icon: Icon(Icons.home_work_outlined),
                              selectedIcon: Icon(Icons.home_work),
                              label: Text(
                                'Hideout',
                                key: Key('home-rail-hideout-label'),
                              ),
                            ),
                          if (widget.endings != null &&
                              widget.endingProgress != null)
                            const NavigationRailDestination(
                              icon: Icon(Icons.flag_outlined),
                              selectedIcon: Icon(Icons.flag),
                              label: Text(
                                'Endings',
                                key: Key('home-rail-endings-label'),
                              ),
                            ),
                          if (widget.profileServices != null)
                            const NavigationRailDestination(
                              icon: Icon(Icons.person_outline),
                              selectedIcon: Icon(Icons.person),
                              label: Text(
                                'Profiles',
                                key: Key('home-rail-profiles-label'),
                              ),
                            ),
                        ],
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: body),
                    ],
                  )
                : body,
          ),
          _buildFooter(),
        ],
      ),
      bottomNavigationBar: wide || useDrawer
          ? null
          : NavigationBar(
              key: const Key('home-bottom-navigation'),
              selectedIndex: tabs.indexOf(_tab),
              onDestinationSelected: _selectTab,
              destinations: <NavigationDestination>[
                const NavigationDestination(
                  key: Key('home-bar-items'),
                  icon: Icon(Icons.inventory_2_outlined),
                  selectedIcon: Icon(Icons.inventory_2),
                  label: 'Items',
                ),
                const NavigationDestination(
                  key: Key('home-bar-quests'),
                  icon: Icon(Icons.checklist_outlined),
                  selectedIcon: Icon(Icons.checklist),
                  label: 'Quests',
                ),
                const NavigationDestination(
                  key: Key('home-bar-maps'),
                  icon: Icon(Icons.map_outlined),
                  selectedIcon: Icon(Icons.map),
                  label: 'Maps',
                ),
                if (widget.hideout != null &&
                    widget.hideoutRequirements != null)
                  const NavigationDestination(
                    key: Key('home-bar-hideout'),
                    icon: Icon(Icons.home_work_outlined),
                    selectedIcon: Icon(Icons.home_work),
                    label: 'Hideout',
                  ),
                if (widget.endings != null && widget.endingProgress != null)
                  const NavigationDestination(
                    key: Key('home-bar-endings'),
                    icon: Icon(Icons.flag_outlined),
                    selectedIcon: Icon(Icons.flag),
                    label: 'Endings',
                  ),
                if (widget.profileServices != null)
                  const NavigationDestination(
                    key: Key('home-bar-profiles'),
                    icon: Icon(Icons.person_outline),
                    selectedIcon: Icon(Icons.person),
                    label: 'Profiles',
                  ),
              ],
            ),
    );
  }

  /// The footer status area shared by the rail and bottom-bar layouts.
  ///
  /// About is always present so the attribution and licence are reachable even
  /// from a session without update services. The sync strip is added when the
  /// session supplies a controller.
  IconData _tabIcon(_HomeTab tab, {bool selected = false}) => switch (tab) {
    _HomeTab.items => selected ? Icons.inventory_2 : Icons.inventory_2_outlined,
    _HomeTab.quests => selected ? Icons.checklist : Icons.checklist_outlined,
    _HomeTab.maps => selected ? Icons.map : Icons.map_outlined,
    _HomeTab.hideout =>
      selected ? Icons.home_work : Icons.home_work_outlined,
    _HomeTab.endings => selected ? Icons.flag : Icons.flag_outlined,
    _HomeTab.profiles => selected ? Icons.person : Icons.person_outline,
  };

  Widget _buildFooter() {
    final updates = widget.updates;
    if (updates != null) {
      return SyncStatusBar(control: updates, onAbout: _openAbout);
    }

    final tokens = AppTokens.of(context);
    return Container(
      key: const Key('home-footer'),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.borderSoft)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spaceLg,
        vertical: tokens.spaceSm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          AppButton(
            key: const Key('home-about'),
            label: 'About',
            variant: AppButtonVariant.ghost,
            onPressed: _openAbout,
          ),
        ],
      ),
    );
  }

  Widget _buildItemsTab() {
    final catalog = widget.catalog;
    if (catalog == null) {
      return const _TabUnavailable(
        message: 'The item catalog is not available in this session.',
      );
    }
    return CatalogScreen(
      repository: catalog,
      onItemSelected: _openItem,
      upstreamCheck: widget.upstreamCheck,
      imageCache: widget.imageCache,
    );
  }

  Widget _buildQuestsTab() {
    final quests = widget.quests;
    final catalog = widget.catalog;
    if (quests == null || catalog == null) {
      return const _TabUnavailable(
        message: 'The quest catalog is not available in this session.',
      );
    }
    final maps = widget.maps;
    final taskZones = widget.mapTaskZones;
    return QuestWorkspace(
      repository: quests,
      catalog: catalog,
      profileId: _activeProfileId,
      onQuestSelected: widget.onQuestSelected ?? _openQuest,
      onShowOnMap: taskZones == null ? null : _showOnMap,
      externalReloadToken: _questReloadToken,
      locationPanelBuilder: (maps == null || taskZones == null)
          ? null
          : (questId) => QuestMapPanel(
              key: ValueKey('quest-location-$questId'),
              maps: maps,
              taskZones: taskZones,
              questId: questId,
              onOpenMap: _focusMap,
            ),
      upstreamCheck: widget.upstreamCheck,
      imageCache: widget.imageCache,
      priceHistory: widget.priceHistory,
    );
  }

  Widget _buildMapsTab() {
    final maps = widget.maps;
    final taskZones = widget.mapTaskZones;
    if (maps == null || taskZones == null) {
      return const _TabUnavailable(
        message: 'The map catalog is not available in this session.',
      );
    }
    return MapScreen(
      maps: maps,
      taskZones: taskZones,
      loadQuestStates: _mapQuestStates(),
      onOpenQuest: (widget.catalog == null || widget.quests == null)
          ? null
          : _openQuest,
      focus: _mapFocus,
    );
  }

  /// The default task-state source for map pins.
  ///
  /// Reuses the quest repository's derived statuses. The map never derives
  /// availability itself; it only receives the typed projection.
  MapQuestStatesLoader? _mapQuestStates() {
    final override = widget.mapQuestStates;
    if (override != null) {
      return override;
    }
    final quests = widget.quests;
    final profileId = _activeProfileId;
    if (quests == null || profileId == null) {
      return null;
    }
    return () async {
      final statuses = await quests.statuses(profileId);
      return {
        for (final status in statuses)
          if (!status.ignored) status.id: mapTaskQuestStateOf(status),
      };
    };
  }

  Widget _buildProfilesTab() {
    return ProfilesScreen(
      services: widget.profileServices!,
      picker: widget.progressFilePicker ?? const PlatformProgressFilePicker(),
      appVersion: widget.appVersion,
      onProfileChanged: _onProfileChanged,
    );
  }

  Widget _buildHideoutTab() {
    return HideoutScreen(
      repository: widget.hideout!,
      requirements: widget.hideoutRequirements!,
      profileId: _activeProfileId,
      onOpenItem: _openItem,
    );
  }

  Widget _buildEndingsTab() {
    return EndingsScreen(
      repository: widget.endings!,
      progress: widget.endingProgress!,
      profileId: _activeProfileId,
    );
  }

  /// Resolves the objective's zone map, then reveals it on the Maps tab.
  ///
  /// The zone is the source of truth for the map: a quest may place one
  /// objective on several maps, and the detail panel shows the first zone while
  /// this action targets the objective the user pressed.
  void _showOnMap(String questId, String objectiveId) async {
    final taskZones = widget.mapTaskZones;
    if (taskZones == null) {
      return;
    }
    final states = await _mapStatesForFocus();
    if (!mounted) {
      return;
    }
    MapTaskZoneResult result;
    try {
      result = await taskZones.forTask(questId, states: states);
    } on Object {
      return;
    }
    if (!mounted || result.isEmpty) {
      return;
    }
    MapTaskZone? zone;
    for (final candidate in result.zones) {
      if (candidate.objectiveId == objectiveId) {
        zone = candidate;
        break;
      }
    }
    zone ??= result.zones.first;
    _focusMap(zone.mapId, questId, zone.objectiveId);
  }

  Future<Map<String, MapTaskQuestState>> _mapStatesForFocus() async {
    final loader = _mapQuestStates();
    if (loader == null) {
      return const {};
    }
    try {
      return await loader();
    } on Object {
      return const {};
    }
  }

  /// Switches to Maps with [mapId] selected and [taskId]/[objectiveId] framed.
  ///
  /// A pushed quest detail covers the shell in the narrow flow, so it is
  /// popped first; the embedded workspace never pushes, and `canPop` is false
  /// there.
  void _focusMap(String mapId, String taskId, String objectiveId) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _focusNonce++;
      _mapFocus = MapFocusRequest(
        mapId: mapId,
        taskId: taskId,
        objectiveId: objectiveId,
        nonce: _focusNonce,
      );
      _tab = _HomeTab.maps;
    });
  }

  void _openQuest(String questId) {
    final catalog = widget.catalog;
    final quests = widget.quests;
    if (catalog == null || quests == null) return;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuestDetailScreen(
          repository: quests,
          catalog: catalog,
          questId: questId,
          profileId: _activeProfileId,
          upstreamCheck: widget.upstreamCheck,
          onShowOnMap: widget.mapTaskZones == null ? null : _showOnMap,
          priceHistory: widget.priceHistory,
          onProgressChanged: () =>
              setState(() => _questReloadToken++),
          locationPanel:
              (widget.maps == null || widget.mapTaskZones == null)
              ? null
              : QuestMapPanel(
                  key: ValueKey('quest-location-pushed-$questId'),
                  maps: widget.maps!,
                  taskZones: widget.mapTaskZones!,
                  questId: questId,
                  onOpenMap: _focusMap,
                ),
        ),
      ),
    );
  }
}

enum _HomeTab {
  items('Items'),
  quests('Quests'),
  maps('Maps'),
  hideout('Hideout'),
  endings('Endings'),
  profiles('Profiles');

  const _HomeTab(this.label);

  final String label;
}

/// Placeholder body for a tab whose repository is missing.
///
/// Only shells built without SQLite see this; a production session always has
/// both repositories.
class _TabUnavailable extends StatelessWidget {
  const _TabUnavailable({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ),
      ),
    );
  }
}
