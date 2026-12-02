import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:tarkov_companion_features/tarkov_companion_features.dart';

import 'app_paths.dart';
import 'sync_monitors.dart';

/// An opened application, or a database that needs recovery.
///
/// The shell only needs the sync service, the first-run decision, and a way to
/// release the handles. Keeping the database private to this file is what lets
/// `AppRoot` be tested with a hand-built session and no SQLite file.
sealed class AppSession {
  AppSession({required this.close});

  /// Releases the database, HTTP client, and log sink.
  final Future<void> Function() close;
}

/// A normally opened session.
final class AppSessionReady extends AppSession {
  AppSessionReady({
    required this.sync,
    required this.hasAppliedDatasets,
    this.catalog,
    this.quests,
    this.activeProfileId,
    this.profileServices,
    this.settings,
    this.updates,
    this.dataBundle,
    this.imageCache,
    this.maps,
    this.mapTaskZones,
    this.hideout,
    this.hideoutRequirements,
    this.endings,
    this.endingProgress,
    this.priceHistory,
    required super.close,
  });

  /// Manifest fetch, download, and ingestion, ready for the first-run gate or
  /// a background update.
  final SyncService sync;

  /// Whether the active mode already has at least one applied dataset.
  ///
  /// Any applied dataset is enough to render the shell from local data. A
  /// partial install opens the shell too; the background update check resumes
  /// the missing datasets without a blocking gate.
  final bool hasAppliedDatasets;

  /// Query facade for the catalog, when a real database is open.
  ///
  /// Optional so shell widget tests can build a session without SQLite; the
  /// production session always provides it.
  final CatalogRepository? catalog;

  /// Query facade for the quest list. Optional for the same reason.
  final QuestRepository? quests;

  /// Active profile id used for quest progress badges, when available.
  final String? activeProfileId;

  /// Profile management services for the Profiles tab.
  ///
  /// The shell shows the tab only when this is non-null, so a session built in
  /// a test without SQLite keeps the original two-tab layout.
  final ProfileServices? profileServices;

  /// Typed access to local app preferences, when a real database is open.
  ///
  /// The desktop shell uses this for persisted window geometry; tests may
  /// omit it.
  final SettingsRepository? settings;

  /// Background update controls and their persisted status.
  ///
  /// Optional so shell widget tests can build a session without a scheduler.
  /// The production session always provides it; [AppRoot] starts it after the
  /// first local-data frame.
  final UpdateCheckControl? updates;

  /// A read-only summary of the locally applied data bundle for About.
  final DataBundleStatus? dataBundle;

  /// Disk-backed item artwork cache shared by the catalog and detail routes.
  ///
  /// Optional so shell tests can build a session without a cache; production
  /// always provides it.
  final ItemImageCache? imageCache;

  /// Read access to the applied maps and the task zones plotted on them.
  ///
  /// Optional so shell tests can build a session without map data.
  final MapRepository? maps;
  final MapTaskZoneRepository? mapTaskZones;

  /// Hideout stations, built-level progress and the items-needed aggregation.
  ///
  /// Optional for the same reason as [maps]; production provides both, which
  /// adds the Hideout destination between Maps and Endings.
  final HideoutRepository? hideout;
  final RequirementSummaryRepository? hideoutRequirements;

  /// Bundled ending definitions and the profile-scoped progress store.
  ///
  /// Optional for the same reason as [maps]; production provides both, which
  /// adds the Endings destination between Maps and Profiles.
  final EndingRepository? endings;
  final EndingProgressRepository? endingProgress;

  /// The one price-history repository shared by every item detail route.
  ///
  /// Optional for the same reason as [catalog]; the production session builds
  /// it over the allowlisted tarkov.dev source.
  final PriceHistoryRepository? priceHistory;
}

/// The database could not be opened and is available read-only.
///
/// The session owns the existing [RecoveryDatabase] handle: the recovery screen
/// reads progress and diagnostics through it, and never opens the file again.
/// [exportDirectory] is the only writable location the screen uses.
final class AppSessionRecovery extends AppSession {
  AppSessionRecovery({
    required this.message,
    required this.failure,
    required this.recoveryDatabase,
    required this.detectedVersion,
    required this.logsDirectory,
    required this.exportDirectory,
    this.backup,
    this.appVersion = '0.1.2',
    required super.close,
  });

  final String message;
  final Object failure;

  /// The read-only handle opened by the migration runner.
  final RecoveryDatabase recoveryDatabase;

  /// The file's `PRAGMA user_version` as detected during the failed open.
  final int detectedVersion;

  /// The pre-migration backup, when the failed attempt created one.
  final File? backup;

  /// The rotating log directory the app is currently writing to.
  final Directory logsDirectory;

  /// Writable directory for recovery exports (`<data>/recovery`).
  final Directory exportDirectory;

  /// User-visible app version recorded in an exported progress file.
  final String appVersion;
}

/// Opens the database through the migration lifecycle and builds the sync
/// stack over it.
///
/// [databaseFactory] and [httpClient] are injectable for tests. Production
/// omits both: the database runs on a background isolate and the HTTP client is
/// the HTTPS-only allowlisted client.
Future<AppSession> openAppSession({
  required AppPaths paths,
  AppDatabaseFactory? databaseFactory,
  AllowlistedHttpClient? httpClient,
  NetworkMonitor? networkMonitor,
  VisibilityMonitor? visibilityMonitor,
  DateTime Function()? clock,
  GameMode mode = GameMode.regular,
}) async {
  await paths.ensureCreated();

  final logSink = RotatingFileLogSink(directory: paths.logsDirectory);
  final logger = Logger(sink: logSink);

  final opened = await openAppDatabase(
    paths.databasePath,
    open: databaseFactory,
    clock: clock,
  );

  if (opened is DatabaseRecovery) {
    await logger.error(
      'The database opened in read-only recovery mode.',
      context: {'path': opened.databasePath, 'failure': '${opened.failure}'},
    );
    return AppSessionRecovery(
      message:
          'The local database could not be opened. It was left untouched and '
          'is available read-only. ${opened.failure}',
      failure: opened.failure,
      recoveryDatabase: opened.database,
      detectedVersion: opened.detectedVersion,
      backup: opened.backup,
      logsDirectory: paths.logsDirectory,
      exportDirectory: Directory(_join(paths.root.path, 'recovery')),
      close: () async {
        await opened.close();
        await logger.close();
      },
    );
  }

  final database = (opened as DatabaseOpened).database;
  final stateRepository = DatasetStateRepository(database);
  final client = httpClient ?? AllowlistedHttpClient();
  final settings = SettingsRepository(
    database,
    onWarning: (message) => unawaited(logger.warn(message)),
  );

  try {
    final applied = await stateRepository.appliedForMode(mode);
    final manifestRepository = ManifestRepository(database, clock: clock);
    final fetcher = ManifestFetcher(client, manifestRepository, clock: clock);
    final coordinator = SyncCoordinator(
      loadManifest: (mode) async {
        final result = await fetcher.fetch(mode);
        return SyncManifestSnapshot.fromFetch(
          result,
          manifestUri: ManifestFetcher.uriFor(mode),
        );
      },
      downloader: DatasetDownloader(client),
      ingestor: DatasetIngestor(database, clock: clock),
      stateRepository: stateRepository,
      directory: paths.downloadsDirectory,
      clock: clock,
    );

    await logger.info(
      'Application session opened.',
      context: {
        'database': paths.databasePath,
        'appliedDatasets': applied.length,
      },
    );

    final profileServices = ProfileServices(database);
    final activeProfile = await profileServices.profiles.ensureFirstLaunch();

    final dataBundle = await DataBundleStatus.read(
      mode: mode,
      stateRepository: stateRepository,
      manifestRepository: manifestRepository,
    );

    // Any applied dataset is enough to open the shell from local data. A
    // partial install is repaired by the background update check instead of
    // blocking the user behind the first-run gate. Only a database with no
    // dataset at all still needs the first-run download.
    final hasAppliedDatasets = applied.isNotEmpty;

    final updates = UpdateCheckController(
      settings: settings,
      sync: coordinator,
      network: networkMonitor ?? const AlwaysOnlineNetworkMonitor(),
      visibility:
          visibilityMonitor ?? const AlwaysForegroundVisibilityMonitor(),
      clock: clock,
    );

    final imageCache = ItemImageCache(
      directory: paths.imagesDirectory,
      fetcher: AllowlistedItemImageFetcher(client),
    );

    return AppSessionReady(
      sync: coordinator,
      hasAppliedDatasets: hasAppliedDatasets,
      catalog: CatalogRepository(database),
      quests: QuestRepository(database),
      activeProfileId: activeProfile.id,
      profileServices: profileServices,
      settings: settings,
      updates: updates,
      dataBundle: dataBundle,
      imageCache: imageCache,
      maps: MapRepository(database),
      mapTaskZones: MapTaskZoneRepository(database),
      hideout: HideoutRepository(database),
      hideoutRequirements: RequirementSummaryRepository(database),
      endings: EndingRepository(
        loadSource: () => rootBundle.loadString('assets/endings.json'),
      ),
      endingProgress: EndingProgressRepository(database),
      priceHistory: PriceHistoryRepository(
        database,
        source: TarkovDevPriceHistorySource(client, mode: mode, clock: clock),
        clock: clock,
      ),
      close: () async {
        await updates.dispose();
        client.close();
        await opened.close();
        await logger.close();
      },
    );
  } on Object catch (error) {
    client.close();
    await opened.close();
    await logger.error(
      'Application session setup failed.',
      context: {'failure': '$error'},
    );
    await logger.close();
    rethrow;
  }
}

String _join(String directory, String name) {
  final separator = Platform.pathSeparator;
  final base = directory.endsWith(separator)
      ? directory.substring(0, directory.length - separator.length)
      : directory;
  return '$base$separator$name';
}
