import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/street_links.dart';
import '../data/parking_session_repository.dart';
import '../data/preferences_repository.dart';
import '../domain/parking_rules.dart';
import '../services/geocode_service.dart';
import '../services/location_service.dart';
import '../services/parking_alarm_service.dart';
import '../services/parking_cloud_service.dart';
import 'map/parking_map_style.dart';
import 'providers/parking_providers.dart';
import 'widgets/account_cloud_sheet.dart';
import 'widgets/active_session_banner.dart';
import 'widgets/layer_chips_bar.dart';
import 'widgets/park_here_sheet.dart';
import 'widgets/parking_legend_sheet.dart';
import 'widgets/parking_map_widget.dart';
import 'widgets/parking_search_bar.dart';
import 'widgets/parking_settings_sheet.dart';
import 'widgets/report_sign_sheet.dart';
import 'widgets/selection_summary_card.dart';
import 'widgets/time_control_sheet.dart';

typedef ParkingMapBuilder = Widget Function(
  BuildContext context, {
  required String pmtilesSourceUrl,
  required bool darkMode,
  required MapViewport initialView,
  required LayerVisibility layers,
  required ParkingRegimeSnapshot regimeSnapshot,
  required SelectedFeature? selectedFeature,
  required LngLat? userLocation,
  required ValueChanged<SelectedFeature?> onSelectFeature,
  required ValueChanged<List<SelectedFeature>> onSelectFeatures,
  required ValueChanged<MapViewport> onViewportChanged,
  required ValueChanged<ParkingMapHandle> onMapReady,
  required ValueChanged<bool> onOfflineFallbackChanged,
});

class ParkingHomeScreen extends ConsumerStatefulWidget {
  const ParkingHomeScreen({
    super.key,
    this.mapBuilder,
  });

  /// Optional builder override so widget tests can exercise the full screen
  /// chrome (chips, search, time control, settings, parked session, selection
  /// card) without native OpenGL/MapLibre rendering.
  final ParkingMapBuilder? mapBuilder;

  @override
  ConsumerState<ParkingHomeScreen> createState() => _ParkingHomeScreenState();
}

class _ParkingHomeScreenState extends ConsumerState<ParkingHomeScreen>
    with WidgetsBindingObserver {
  PreferencesRepository? _prefsRepo;
  ParkingSessionRepository? _sessionRepo;
  ParkingAlarmService? _alarmService;
  ParkingMapHandle? _mapHandle;
  StreamSubscription<GpsFix>? _locationSub;
  Timer? _clockTickTimer;

  String? _pmtilesUrl;
  String? _initError;
  bool _offlineBasemapFallback = false;

  MapViewport _initialView = defaultCabaView;
  LngLat _mapCenter = LngLat(defaultCabaView.lng, defaultCabaView.lat);
  LayerVisibility _layers = const LayerVisibility(community: false);
  Map<String, String> _holidays = const {};
  List<BarrioIndexItem> _barrios = const [];

  // Time & stay state
  int _liveNowMs = DateTime.now().millisecondsSinceEpoch;
  bool _isCustomTime = false;
  int _customStartMs = DateTime.now().millisecondsSinceEpoch;
  int _stayHours = 3;

  // Preferences state
  bool _remEnabled = true;
  int _remLeadMin = 30;
  bool _nearbyEnabled = false;
  int _nearbyRadiusMeters = 500;
  NearbyAnchorMode _nearbyAnchor = NearbyAnchorMode.auto;
  List<LayerChipKey> _visibleLayerChips = LayerChipKey.values;
  bool _colorblindFriendly = false;
  bool _highlightSelected = true;
  bool _reducedMotion = false;
  bool _hapticAlerts = true;
  bool _soundAlerts = true;
  bool _offlineMode = false;

  // Search, selection, GPS, and active parking session
  ParkingSearchAnchor? _searchAnchor;
  bool _searching = false;
  List<SelectedFeature> _tappedFeatures = const [];
  int _selectedFeatureIndex = 0;
  bool _selectionCardExpanded = false;
  LngLat? _userLocation;
  bool _locating = false;
  ParkingSession? _activeSession;

  // Phase 4: Cloud Auth (1-tap deep-link), Community Reports & Votes
  ParkingAuthSession? _authSession;
  List<SignReport> _reports = const [];
  bool _loadingReports = false;
  Map<String, ReportVoteSummary> _votesByReport = const {};
  bool _reportPickMode = false;
  bool _accountSheetOpen = false;
  Future<void> Function()? _pendingAuthAction;

  // Phase 5: Fullscreen map mode & optional runtime admin key
  bool _isFullscreen = false;
  String? _runtimeAdminKey;

  int get _activeStartMs => _isCustomTime ? _customStartMs : _liveNowMs;

  bool get _isActiveSessionSyncedToCloud {
    final s = _activeSession;
    final auth = _authSession;
    if (s == null || auth == null) return false;
    return s.ownerId == auth.uid &&
        !s.id.startsWith('local_') &&
        !s.id.startsWith('local-');
  }

  SelectedFeature? get _selectedFeature {
    if (_tappedFeatures.isEmpty) return null;
    final idx = _selectedFeatureIndex.clamp(0, _tappedFeatures.length - 1);
    return _tappedFeatures[idx];
  }

  LngLat? get _effectiveNearbyCenter {
    if (!_nearbyEnabled) return null;
    switch (_nearbyAnchor) {
      case NearbyAnchorMode.gps:
        return _userLocation ?? _mapCenter;
      case NearbyAnchorMode.search:
        return _searchAnchor?.lngLat ?? _mapCenter;
      case NearbyAnchorMode.center:
        return _mapCenter;
      case NearbyAnchorMode.auto:
        return _searchAnchor?.lngLat ?? _userLocation ?? _mapCenter;
    }
  }

  StoredPreferences _currentPreferencesSnapshot(bool darkMode) {
    return StoredPreferences(
      darkMode: darkMode,
      stayHours: _stayHours,
      remEnabled: _remEnabled,
      remLeadMin: _remLeadMin,
      nearbyEnabled: _nearbyEnabled,
      nearbyRadiusMeters: _nearbyRadiusMeters,
      nearbyAnchor: _nearbyAnchor,
      visibleLayerChips: _visibleLayerChips,
      colorblindFriendly: _colorblindFriendly,
      highlightSelectedElement: _highlightSelected,
      reducedMotion: _reducedMotion,
      hapticAlerts: _hapticAlerts,
      soundAlerts: _soundAlerts,
      offlineMode: _offlineMode,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final alarmSvc = ref.read(parkingAlarmServiceProvider);
    _alarmService = alarmSvc;
    alarmSvc.setNativeAuthCodeHandler(_handleIncomingAuthCode);
    _bootstrap();
    _scheduleNextMinuteTick();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alarmService?.setNativeAuthCodeHandler(null);
    _clockTickTimer?.cancel();
    _locationSub?.cancel();
    if (_isFullscreen) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)
            .catchError((_) {}),
      );
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final clock = ref.read(officialClockServiceProvider);
      if (mounted) {
        setState(() => _liveNowMs = clock.getOfficialNowMs());
      }
      _scheduleNextMinuteTick();
      unawaited(_syncDismissedSessionFromNotification());
      unawaited(_checkPendingNativeAuthCode());
      if (!_offlineMode) {
        unawaited(
          clock.syncOfficialClockIfStale(minIntervalMs: 10 * 60000).then((_) {
            if (mounted) {
              setState(() => _liveNowMs = clock.getOfficialNowMs());
            }
          }),
        );
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _clockTickTimer?.cancel();
      _clockTickTimer = null;
    }
  }

  void _scheduleNextMinuteTick() {
    _clockTickTimer?.cancel();
    final clock = ref.read(officialClockServiceProvider);
    final now = clock.getOfficialNowMs();
    final remainder = now % 60000;
    final delayMs = (60000 - remainder + 150).clamp(1000, 61000);
    _clockTickTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      final refreshed =
          ref.read(officialClockServiceProvider).getOfficialNowMs();
      setState(() => _liveNowMs = refreshed);
      _scheduleNextMinuteTick();
    });
  }

  Future<void> _syncDismissedSessionFromNotification() async {
    final alarmSvc = ref.read(parkingAlarmServiceProvider);
    final dismissedId = await alarmSvc.consumeDismissedSessionId();
    if (!mounted || dismissedId == null || dismissedId.isEmpty) return;
    final current = _activeSession;
    if (current != null && current.id == dismissedId) {
      await _sessionRepo?.clearActiveSession();
      if (_authSession != null && !_offlineMode) {
        unawaited(
          ref
              .read(parkingCloudServiceProvider)
              .deleteParkingSessionFromCloud(current.id)
              .catchError((_) {}),
        );
      }
      if (!mounted) return;
      setState(() => _activeSession = null);
    }
  }

  Future<void> _checkPendingNativeAuthCode() async {
    final code =
        await ref.read(parkingAlarmServiceProvider).consumePendingAuthCode();
    if (code != null && code.isNotEmpty) {
      _handleIncomingAuthCode(code);
    }
  }

  void _handleIncomingAuthCode(String code) {
    unawaited(_exchangeAuthCode(code, fromDeepLink: true));
  }

  Future<String?> _exchangeAuthCode(
    String code, {
    bool fromDeepLink = false,
  }) async {
    final cloud = ref.read(parkingCloudServiceProvider);
    try {
      final session = await cloud.exchangeLinkCode(code);
      if (!mounted) return null;
      setState(() => _authSession = session);

      if (fromDeepLink && _accountSheetOpen && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _showSnack(
        'Sesión iniciada como ${session.bestDisplayName}.',
        duration: const Duration(seconds: 3),
      );

      if (!_offlineMode) {
        unawaited(_syncSessionsWithCloud(silent: true));
      }

      final pending = _pendingAuthAction;
      _pendingAuthAction = null;
      if (pending != null) {
        unawaited(pending());
      }
      return null;
    } on ParkingCloudException catch (err) {
      if (fromDeepLink && mounted) {
        _showSnack(err.message);
      }
      return err.message;
    } catch (_) {
      const msg = 'No se pudo completar el inicio de sesión con Google.';
      if (fromDeepLink && mounted) {
        _showSnack(msg);
      }
      return msg;
    }
  }

  Future<void> _bootstrap() async {
    final pmtiles = ref.read(localPmtilesProvider);
    final loader = ref.read(offlineDataLoaderProvider);
    final clock = ref.read(officialClockServiceProvider);
    final cloud = ref.read(parkingCloudServiceProvider);

    try {
      final results = await Future.wait<Object?>([
        pmtiles.ensureReady(),
        loader.loadHolidayMap().catchError((_) => const <String, String>{}),
        PreferencesRepository.open()
            .then<PreferencesRepository?>((repo) => repo)
            .catchError((_) => null),
        ParkingSessionRepository.open()
            .then<ParkingSessionRepository?>((repo) => repo)
            .catchError((_) => null),
        cloud.loadSession().catchError((_) => null),
        cloud.readCachedReports().catchError((_) => null),
        cloud.loadRuntimeAdminKey().catchError((_) => null),
      ]);

      final pmtilesUrl = results[0]! as String;
      final holidayMap = results[1]! as Map<String, String>;
      final prefsRepo = results[2] as PreferencesRepository?;
      final sessionRepo = results[3] as ParkingSessionRepository?;
      final authSession = results[4] as ParkingAuthSession?;
      final cachedReports = results[5] as ReportsFetchResult?;
      final runtimeAdminKey = results[6] as String?;
      final stored = prefsRepo?.load() ?? const StoredPreferences();
      final savedSession = sessionRepo?.loadActiveSession();

      if (!mounted) return;

      if (stored.darkMode != null) {
        ref.read(darkModeProvider.notifier).setDarkMode(stored.darkMode!);
      }

      final view = stored.mapView ?? defaultCabaView;
      final now = clock.getOfficialNowMs();

      setState(() {
        _prefsRepo = prefsRepo;
        _sessionRepo = sessionRepo;
        _pmtilesUrl = pmtilesUrl;
        _holidays = holidayMap;
        _initialView = view;
        _mapCenter = LngLat(view.lng, view.lat);
        _stayHours = stored.stayHours ?? 3;
        _remEnabled = stored.remEnabled ?? true;
        _remLeadMin = stored.remLeadMin ?? 30;
        _nearbyEnabled = stored.nearbyEnabled ?? false;
        _nearbyRadiusMeters = stored.nearbyRadiusMeters ?? 500;
        _nearbyAnchor = stored.nearbyAnchor ?? NearbyAnchorMode.auto;
        _visibleLayerChips = stored.visibleLayerChips ?? LayerChipKey.values;
        _colorblindFriendly = stored.colorblindFriendly ?? false;
        _highlightSelected = stored.highlightSelectedElement ?? true;
        _reducedMotion = stored.reducedMotion ?? false;
        _hapticAlerts = stored.hapticAlerts ?? true;
        _soundAlerts = stored.soundAlerts ?? true;
        _offlineMode = stored.offlineMode ?? false;
        _activeSession = savedSession;
        _authSession = authSession;
        _runtimeAdminKey =
            (authSession?.isAdmin ?? false) ? runtimeAdminKey : null;
        _reports = cachedReports?.items ?? const [];
        _liveNowMs = now;
        _customStartMs = now;
      });

      if (savedSession != null) {
        unawaited(_syncDismissedSessionFromNotification());
      }

      unawaited(_checkPendingNativeAuthCode());

      if (authSession != null && !_offlineMode) {
        unawaited(_syncSessionsWithCloud(silent: true));
      }

      unawaited(
        loader.loadBarrios().then((items) {
          if (mounted && items.isNotEmpty) {
            setState(() => _barrios = items);
          }
        }).catchError((_) {}),
      );

      if (!_offlineMode) {
        unawaited(
          clock.syncOfficialClockIfStale().then((_) {
            if (mounted) {
              setState(() => _liveNowMs = clock.getOfficialNowMs());
            }
          }),
        );
      }

      final locationSvc = ref.read(locationServiceProvider);
      if (await locationSvc.hasPermission() &&
          await locationSvc.isLocationEnabled()) {
        _startLocationStream();
      }
    } catch (err) {
      if (!mounted) return;
      setState(() => _initError = err.toString());
    }
  }

  void _startLocationStream() {
    if (_locationSub != null) return;
    final locationSvc = ref.read(locationServiceProvider);
    final clock = ref.read(officialClockServiceProvider);
    _locationSub = locationSvc.watchLocation().listen(
      (fix) {
        if (!mounted) return;
        setState(() {
          _userLocation = LngLat(fix.lng, fix.lat);
          _liveNowMs = clock.getOfficialNowMs();
        });
      },
      onError: (_) {},
    );
  }

  void _showSnack(String message, {Duration duration = const Duration(seconds: 3)}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: duration,
      ),
    );
  }

  Future<void> _handleCenterOnGps() async {
    if (_locating) return;
    setState(() => _locating = true);

    final locationSvc = ref.read(locationServiceProvider);
    final clock = ref.read(officialClockServiceProvider);

    try {
      final res = await locationSvc.getCurrentLocation(
        requestPermissionIfNeeded: true,
        promptEnableIfDisabled: true,
      );
      if (!mounted) return;

      if (res.status == LocationRequestStatus.success && res.fix != null) {
        final fix = res.fix!;
        setState(() {
          _userLocation = LngLat(fix.lng, fix.lat);
          _liveNowMs = clock.getOfficialNowMs();
        });
        _startLocationStream();
        await _mapHandle?.flyTo(fix.lng, fix.lat, zoom: 16.2);
      } else if (res.message != null) {
        _showSnack(res.message!);
      }
    } finally {
      if (mounted) {
        setState(() => _locating = false);
      }
    }
  }

  Future<void> _handleSearchSubmit(String query) async {
    if (_searching) return;
    setState(() => _searching = true);
    try {
      final geocode = ref.read(geocodeServiceProvider);
      final res = await geocode.search(
        query: query,
        barrios: _barrios,
        offlineMode: _offlineMode,
      );
      if (!mounted) return;
      if (res.anchor != null) {
        final anchor = res.anchor!;
        setState(() => _searchAnchor = anchor);
        await _mapHandle?.flyTo(
          anchor.lng,
          anchor.lat,
          zoom: anchor.isBarrio ? 15.0 : 16.5,
        );
      } else if (res.message != null) {
        _showSnack(res.message!);
      }
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  void _handleSelectBarrio(BarrioIndexItem barrio) {
    final anchor = ParkingSearchAnchor(
      lng: barrio.center.lng,
      lat: barrio.center.lat,
      label: barrio.name,
      isBarrio: true,
    );
    setState(() => _searchAnchor = anchor);
    unawaited(_mapHandle?.flyTo(anchor.lng, anchor.lat, zoom: 15.0));
  }

  void _handleToggleDarkMode() {
    final next = !ref.read(darkModeProvider);
    ref.read(darkModeProvider.notifier).setDarkMode(next);
    unawaited(_prefsRepo?.savePatch(StoredPreferences(darkMode: next)));
  }

  void _handleApplyPreferencesPatch(StoredPreferences patch) {
    if (patch.darkMode != null) {
      ref.read(darkModeProvider.notifier).setDarkMode(patch.darkMode!);
    }
    setState(() {
      if (patch.stayHours != null) _stayHours = patch.stayHours!;
      if (patch.remEnabled != null) _remEnabled = patch.remEnabled!;
      if (patch.remLeadMin != null) _remLeadMin = patch.remLeadMin!;
      if (patch.nearbyEnabled != null) _nearbyEnabled = patch.nearbyEnabled!;
      if (patch.nearbyRadiusMeters != null) {
        _nearbyRadiusMeters = patch.nearbyRadiusMeters!;
      }
      if (patch.nearbyAnchor != null) _nearbyAnchor = patch.nearbyAnchor!;
      if (patch.visibleLayerChips != null) {
        _visibleLayerChips = patch.visibleLayerChips!;
      }
      if (patch.colorblindFriendly != null) {
        _colorblindFriendly = patch.colorblindFriendly!;
      }
      if (patch.highlightSelectedElement != null) {
        _highlightSelected = patch.highlightSelectedElement!;
      }
      if (patch.reducedMotion != null) _reducedMotion = patch.reducedMotion!;
      if (patch.hapticAlerts != null) _hapticAlerts = patch.hapticAlerts!;
      if (patch.soundAlerts != null) _soundAlerts = patch.soundAlerts!;
      if (patch.offlineMode != null) _offlineMode = patch.offlineMode!;
    });
    unawaited(_prefsRepo?.savePatch(patch));
  }

  Future<void> _handleResetPreferences() async {
    await _prefsRepo?.clear();
    if (!mounted) return;
    ref.read(darkModeProvider.notifier).setDarkMode(false);
    setState(() {
      _stayHours = 3;
      _remEnabled = true;
      _remLeadMin = 30;
      _nearbyEnabled = false;
      _nearbyRadiusMeters = 500;
      _nearbyAnchor = NearbyAnchorMode.auto;
      _visibleLayerChips = LayerChipKey.values;
      _colorblindFriendly = false;
      _highlightSelected = true;
      _reducedMotion = false;
      _hapticAlerts = true;
      _soundAlerts = true;
      _offlineMode = false;
    });
  }

  void _handleToggleLayer(LayerChipKey chip) {
    final turningCommunityOn = chip == LayerChipKey.community && !_layers.community;

    if (turningCommunityOn && _authSession == null) {
      if (_reports.isEmpty) {
        _openAccountSheet(
          reason:
              'Iniciá sesión con Google (1 toque) para cargar y consultar los reportes de la Comunidad.',
          afterLogin: () async {
            if (!mounted) return;
            setState(() => _layers = _layers.copyWith(community: true));
            await _loadCommunityReports(force: false);
          },
        );
        return;
      }
      _showSnack(
        'Mostrando ${_reports.length} reporte${_reports.length == 1 ? '' : 's'} en caché. Iniciá sesión con Google para actualizar o votar.',
      );
    }

    setState(() {
      var nextLayers = _layers.toggle(chip);
      if (chip == LayerChipKey.onlyMapillaryAlerts &&
          nextLayers.onlyMapillaryAlerts) {
        nextLayers = nextLayers.copyWith(veredas: true);
      }
      _layers = nextLayers;

      final current = _selectedFeature;
      if (current != null &&
          !isSelectedFeatureVisibleInLayers(current, nextLayers)) {
        _tappedFeatures = const [];
        _selectedFeatureIndex = 0;
        _selectionCardExpanded = false;
      } else if (_tappedFeatures.isNotEmpty) {
        final filtered = _tappedFeatures
            .where((f) => isSelectedFeatureVisibleInLayers(f, nextLayers))
            .toList(growable: false);
        if (filtered.isEmpty) {
          _tappedFeatures = const [];
          _selectedFeatureIndex = 0;
          _selectionCardExpanded = false;
        } else {
          final nextIdx = current != null ? filtered.indexOf(current) : 0;
          _tappedFeatures = filtered;
          _selectedFeatureIndex = nextIdx >= 0 ? nextIdx : 0;
        }
      }
    });

    if (turningCommunityOn && _authSession != null && !_offlineMode) {
      unawaited(_loadCommunityReports(force: false));
    }
  }

  void _handleViewportChanged(MapViewport view) {
    _mapCenter = LngLat(view.lng, view.lat);
    if (_nearbyEnabled && _nearbyAnchor == NearbyAnchorMode.center) {
      setState(() {});
    }
    unawaited(_prefsRepo?.savePatch(StoredPreferences(mapView: view)));
  }

  void _handleSelectSingleFeature(SelectedFeature? feat) {
    setState(() {
      if (feat == null) {
        _tappedFeatures = const [];
        _selectedFeatureIndex = 0;
        _selectionCardExpanded = false;
      } else {
        _tappedFeatures = [feat];
        _selectedFeatureIndex = 0;
      }
    });
    if (feat is SelectedReport) {
      unawaited(_loadVotesForReport(feat.report.id));
    }
  }

  void _handleSelectFeatures(List<SelectedFeature> features) {
    setState(() {
      _tappedFeatures = features;
      _selectedFeatureIndex = 0;
      if (features.isEmpty) {
        _selectionCardExpanded = false;
      }
    });
    if (features.isNotEmpty && features.first is SelectedReport) {
      unawaited(
        _loadVotesForReport((features.first as SelectedReport).report.id),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Phase 4: Account 1-tap, Community Reports, Votes & Cloud Session Sync
  // ---------------------------------------------------------------------------

  Future<void> _openAccountSheet({
    String? reason,
    Future<void> Function()? afterLogin,
  }) async {
    _pendingAuthAction = afterLogin;
    final darkMode = ref.read(darkModeProvider);
    final cloud = ref.read(parkingCloudServiceProvider);
    _accountSheetOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor:
            darkMode ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => AccountCloudSheet(
          session: _authSession,
          offlineMode: _offlineMode,
          reasonMessage: reason,
          onStartGoogleLogin: () async {
            final url = cloud.buildLoginUrl();
            await _handleOpenExternalUrl(url, 'inicio de sesión Google');
          },
          onSubmitManualCode: (code) =>
              _exchangeAuthCode(code, fromDeepLink: false),
          onSyncSessions: () => _syncSessionsWithCloud(silent: false),
          onRefreshCommunity: () async {
            setState(() => _layers = _layers.copyWith(community: true));
            await _loadCommunityReports(force: true);
          },
          onSignOut: _handleSignOut,
          onOpenPrivacyPolicy: _handleOpenPrivacyPolicy,
        ),
      );
    } finally {
      _accountSheetOpen = false;
    }
  }

  Future<void> _handleSignOut() async {
    await ref.read(parkingCloudServiceProvider).signOut();
    if (!mounted) return;
    setState(() {
      _authSession = null;
      _runtimeAdminKey = null;
      _votesByReport = const {};
      _reportPickMode = false;
      _pendingAuthAction = null;
      if (_selectedFeature is SelectedReport) {
        _tappedFeatures = const [];
        _selectedFeatureIndex = 0;
        _selectionCardExpanded = false;
      }
      _layers = _layers.copyWith(community: false);
    });
    _showSnack('Sesión cerrada. El mapa offline y tus alarmas siguen activos.');
  }

  void _handleAuthExpired(ParkingCloudException err, {Future<void> Function()? retry}) {
    if (!mounted) return;
    setState(() => _authSession = null);
    _openAccountSheet(
      reason: err.message,
      afterLogin: retry,
    );
  }

  Future<void> _loadCommunityReports({required bool force}) async {
    if (_loadingReports) return;
    if (_offlineMode) {
      if (force) {
        _showSnack('Desactivá el Modo sin conexión para actualizar Comunidad.');
      }
      return;
    }
    setState(() => _loadingReports = true);
    try {
      final res = await ref
          .read(parkingCloudServiceProvider)
          .fetchPublicSignReports(force: force);
      if (!mounted) return;
      setState(() => _reports = res.items);
      if (force || !res.fromCache) {
        _showSnack(
          '${res.items.length} reporte${res.items.length == 1 ? '' : 's'} de Comunidad cargado${res.items.length == 1 ? '' : 's'}.',
        );
      }
    } on ParkingCloudException catch (err) {
      if (err.code == 'AUTH_REQUIRED' || err.code == 'AUTH_EXPIRED') {
        _handleAuthExpired(
          err,
          retry: () => _loadCommunityReports(force: force),
        );
      } else {
        _showSnack(err.message);
      }
    } catch (_) {
      _showSnack('No se pudieron cargar los reportes de Comunidad.');
    } finally {
      if (mounted) setState(() => _loadingReports = false);
    }
  }

  Future<void> _loadVotesForReport(String reportId, {bool force = false}) async {
    final auth = _authSession;
    if (auth == null || _offlineMode) return;
    final current = _votesByReport[reportId];
    if (current?.loading == true) return;

    final cloud = ref.read(parkingCloudServiceProvider);
    if (!force) {
      final cached = await cloud.getCachedVoteSummary(reportId, auth.uid);
      if (cached != null) {
        if (!mounted) return;
        setState(() {
          _votesByReport = {..._votesByReport, reportId: cached};
        });
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _votesByReport = {
        ..._votesByReport,
        reportId: ReportVoteSummary(
          confirm: current?.confirm ?? 0,
          gone: current?.gone ?? 0,
          mine: current?.mine,
          uid: auth.uid,
          loadedAtMs: current?.loadedAtMs ?? 0,
          loading: true,
        ),
      };
    });

    try {
      final summary =
          await cloud.fetchVotesForReport(reportId, force: force);
      if (!mounted) return;
      setState(() {
        _votesByReport = {..._votesByReport, reportId: summary};
      });
    } on ParkingCloudException catch (err) {
      if (!mounted) return;
      setState(() {
        final prev = _votesByReport[reportId];
        if (prev != null) {
          _votesByReport = {
            ..._votesByReport,
            reportId: prev.copyWith(loading: false),
          };
        }
      });
      if (err.code == 'AUTH_EXPIRED') {
        _handleAuthExpired(err);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        final prev = _votesByReport[reportId];
        if (prev != null) {
          _votesByReport = {
            ..._votesByReport,
            reportId: prev.copyWith(loading: false),
          };
        }
      });
    }
  }

  Future<void> _handleVoteReport(
    SignReport report,
    SignReportVoteKind vote,
  ) async {
    if (_offlineMode) {
      _showSnack('Desactivá el Modo sin conexión para votar reportes.');
      return;
    }
    if (_authSession == null) {
      await _openAccountSheet(
        reason: 'Iniciá sesión con Google para votar este reporte comunitario.',
        afterLogin: () => _handleVoteReport(report, vote),
      );
      return;
    }
    if (_authSession!.uid == report.ownerId) {
      _showSnack('No podés votar tu propio reporte.');
      return;
    }

    final prev = _votesByReport[report.id];
    if (prev?.mine == vote) return;

    try {
      final updated = await ref
          .read(parkingCloudServiceProvider)
          .voteSignReport(
            report: report,
            vote: vote,
            currentSummary: prev,
          );
      if (!mounted) return;
      setState(() {
        _votesByReport = {..._votesByReport, report.id: updated};
      });
      _showSnack(
        vote == SignReportVoteKind.confirm
            ? 'Confirmación registrada. ¡Gracias por aportar!'
            : 'Reporte marcado como desactualizado.',
      );
    } on ParkingCloudException catch (err) {
      if (err.code == 'AUTH_REQUIRED' || err.code == 'AUTH_EXPIRED') {
        _handleAuthExpired(
          err,
          retry: () => _handleVoteReport(report, vote),
        );
      } else {
        _showSnack(err.message);
      }
    } catch (_) {
      _showSnack('No se pudo registrar tu voto. Intentá nuevamente.');
    }
  }

  Future<void> _handleDeleteReport(SignReport report) async {
    if (_offlineMode) {
      _showSnack('Desactivá el Modo sin conexión para borrar tu reporte.');
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Borrar reporte'),
        content: Text(
          '¿Querés eliminar tu reporte "${report.category.label}" en ${formatCabaAddress(report.street, report.altura)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      await ref.read(parkingCloudServiceProvider).deleteSignReport(report.id);
      if (!mounted) return;
      setState(() {
        _reports = _reports.where((r) => r.id != report.id).toList(growable: false);
        _tappedFeatures = const [];
        _selectedFeatureIndex = 0;
        _selectionCardExpanded = false;
      });
      _showSnack('Tu reporte fue eliminado del mapa.');
    } on ParkingCloudException catch (err) {
      if (err.code == 'AUTH_REQUIRED' || err.code == 'AUTH_EXPIRED') {
        _handleAuthExpired(err);
      } else {
        _showSnack(err.message);
      }
    } catch (_) {
      _showSnack('No se pudo eliminar el reporte.');
    }
  }

  Future<void> _handleToggleReportPickMode() async {
    if (_reportPickMode) {
      setState(() => _reportPickMode = false);
      return;
    }
    if (_offlineMode) {
      _showSnack('Desactivá el Modo sin conexión para reportar un cartel.');
      return;
    }
    if (_authSession == null) {
      await _openAccountSheet(
        reason:
            'Iniciá sesión con Google (1 toque) para publicar un reporte de cartel en la Comunidad.',
        afterLogin: () async {
          if (!mounted) return;
          setState(() {
            _reportPickMode = true;
            _tappedFeatures = const [];
            _selectedFeatureIndex = 0;
            _selectionCardExpanded = false;
          });
        },
      );
      return;
    }

    setState(() {
      _reportPickMode = true;
      _tappedFeatures = const [];
      _selectedFeatureIndex = 0;
      _selectionCardExpanded = false;
    });
  }

  Future<void> _handlePickReportLocation(
    LngLat point,
    VeredaProps? prefill,
  ) async {
    if (!mounted) return;
    setState(() => _reportPickMode = false);
    if (!isWithinCabaFirestoreBounds(point.lat, point.lng)) {
      _showSnack('Elegí un punto dentro de la Ciudad de Buenos Aires (CABA).');
      return;
    }
    await _openReportSignSheet(
      ReportSignDraft(
        lat: point.lat,
        lng: point.lng,
        street: prefill?.calle ?? '',
        altura: prefill?.alt ?? '',
        lado: prefill?.lado ?? '',
        barrio: prefill?.barrio ?? '',
      ),
    );
  }

  Future<void> _openReportSignSheet(ReportSignDraft draft) async {
    final darkMode = ref.read(darkModeProvider);
    final cloud = ref.read(parkingCloudServiceProvider);

    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor:
          darkMode ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ReportSignSheet(
        draft: draft,
        onSubmit: (submission) async {
          try {
            final created = await cloud.createSignReport(
              lat: submission.lat,
              lng: submission.lng,
              street: submission.street,
              altura: submission.altura,
              lado: submission.lado,
              barrio: submission.barrio,
              category: submission.category,
              schedule: submission.schedule,
              note: submission.note,
            );
            if (!mounted) return null;
            setState(() {
              _reports = [
                created,
                ..._reports.where((r) => r.id != created.id),
              ];
              _layers = _layers.copyWith(community: true);
              _tappedFeatures = [
                SelectedReport(LngLat(created.lng, created.lat), created),
              ];
              _selectedFeatureIndex = 0;
            });
            _showSnack(
              'Reporte publicado: ${created.category.label} en ${formatCabaAddress(created.street, created.altura)}.',
            );
            return null;
          } on ParkingCloudException catch (err) {
            if (err.code == 'AUTH_REQUIRED' || err.code == 'AUTH_EXPIRED') {
              if (mounted) setState(() => _authSession = null);
            }
            return err.message;
          } catch (_) {
            return 'Error al publicar el reporte. Revisá tu conexión e intentá nuevamente.';
          }
        },
      ),
    );
  }

  Future<void> _syncSessionsWithCloud({required bool silent}) async {
    final auth = _authSession;
    if (auth == null || _offlineMode) return;
    final cloud = ref.read(parkingCloudServiceProvider);
    final alarmSvc = ref.read(parkingAlarmServiceProvider);

    try {
      final remotes = await cloud.fetchUserSessions(force: !silent);
      if (!mounted) return;

      final decision = mergeLocalAndCloudSession(
        local: _activeSession,
        remoteSessions: remotes,
        uid: auth.uid,
      );

      switch (decision.action) {
        case SessionMergeAction.keepLocal:
          if (!silent) {
            _showSnack('Tu estacionamiento ya está sincronizado con la nube.');
          }
        case SessionMergeAction.uploadLocal:
          final local = decision.session!;
          if (!isWithinCabaFirestoreBounds(local.lat, local.lng)) {
            if (!silent) {
              _showSnack('Tu ubicación local está fuera de CABA; se mantiene solo local.');
            }
            return;
          }
          final synced = await cloud.saveParkingSessionToCloud(
            local,
            existingRemoteIds: decision.staleRemoteIds,
          );
          await _sessionRepo?.saveActiveSession(synced);
          // Re-anchor native alarm payload with the cloud sessionId so notification "Ya salí" matches.
          await alarmSvc.scheduleForSession(
            synced,
            soundEnabled: _soundAlerts,
            hapticEnabled: _hapticAlerts,
            nowMs: _liveNowMs,
            showOngoing: true,
          );
          if (!mounted) return;
          setState(() => _activeSession = synced);
          if (!silent) {
            _showSnack('Sesión local sincronizada con la nube.');
          }
        case SessionMergeAction.adoptRemote:
          final remote = decision.session!;
          await _sessionRepo?.saveActiveSession(remote);
          await alarmSvc.scheduleForSession(
            remote,
            soundEnabled: _soundAlerts,
            hapticEnabled: _hapticAlerts,
            nowMs: _liveNowMs,
            showOngoing: true,
          );
          if (!mounted) return;
          setState(() => _activeSession = remote);
          if (!silent) {
            _showSnack(
              'Auto recuperado desde la nube: ${formatCabaAddress(remote.street, remote.altura)}.',
            );
          }
        case SessionMergeAction.clearLocal:
          await alarmSvc.cancelAlarm();
          await _sessionRepo?.clearActiveSession();
          if (!mounted) return;
          setState(() => _activeSession = null);
          if (!silent) {
            _showSnack('Sesión sincronizada (finalizada en otro dispositivo).');
          }
      }
    } on ParkingCloudException catch (err) {
      if (err.code == 'AUTH_EXPIRED') {
        if (!silent) {
          _handleAuthExpired(
            err,
            retry: () => _syncSessionsWithCloud(silent: false),
          );
        } else if (mounted) {
          setState(() => _authSession = null);
        }
      } else if (!silent) {
        _showSnack(err.message);
      }
    } catch (_) {
      if (!silent) {
        _showSnack('No se pudo sincronizar la sesión en la nube.');
      }
    }
  }

  Future<void> _handleSyncActiveSessionToCloud() async {
    if (_activeSession == null) return;
    if (_offlineMode) {
      _showSnack('Desactivá el Modo sin conexión para guardar en la nube.');
      return;
    }
    if (_authSession == null) {
      await _openAccountSheet(
        reason:
            'Iniciá sesión con Google (1 toque) para guardar tu estacionamiento en la nube.',
        afterLogin: () => _syncSessionsWithCloud(silent: false),
      );
      return;
    }
    await _syncSessionsWithCloud(silent: false);
  }

  Future<void> _handleOpenExternalUrl(String url, String label) async {
    final alarmSvc = ref.read(parkingAlarmServiceProvider);
    final opened = await alarmSvc.openExternalUrl(url);
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: url));
      _showSnack('No se pudo abrir $label. Enlace copiado al portapapeles.');
    }
  }

  void _handleOpenPrivacyPolicy() {
    final url = ref.read(parkingCloudServiceProvider).buildPrivacyPolicyUrl();
    unawaited(_handleOpenExternalUrl(url, 'Política de Privacidad'));
  }

  void _toggleFullscreen() {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        next ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ).catchError((_) {}),
    );
  }

  void _handleInspectCurrentPoint() {
    final anchor = _searchAnchor;
    final LngLat target;
    final String label;
    if (anchor != null) {
      target = anchor.lngLat;
      label = anchor.label;
    } else if (_userLocation != null) {
      target = _userLocation!;
      label = 'Mi ubicación GPS';
    } else {
      target = _mapCenter;
      label = 'Centro del mapa';
    }
    final feat = SelectedPoint(target, label: label);
    setState(() {
      _reportPickMode = false;
      _tappedFeatures = [feat];
      _selectedFeatureIndex = 0;
    });
  }

  Future<void> _handleReportAtPoint(SelectedPoint point) async {
    if (_offlineMode) {
      _showSnack('Desactivá el Modo sin conexión para reportar un cartel.');
      return;
    }
    if (_authSession == null) {
      await _openAccountSheet(
        reason:
            'Iniciá sesión con Google (1 toque) para publicar un reporte de cartel en la Comunidad.',
        afterLogin: () => _handlePickReportLocation(point.lngLat, null),
      );
      return;
    }
    await _handlePickReportLocation(point.lngLat, null);
  }

  Future<void> _handleSaveRuntimeAdminKey(String? key) async {
    final clean = (key ?? '').trim();
    await ref.read(parkingCloudServiceProvider).saveRuntimeAdminKey(clean);
    if (!mounted) return;
    setState(() => _runtimeAdminKey = clean.isEmpty ? null : clean);
    _showSnack(
      clean.isEmpty
          ? 'Clave admin local eliminada.'
          : 'Clave admin guardada localmente para esta sesión.',
    );
  }

  Future<MapillaryValidationResult> _handleValidateReportMapillary(
    SignReport report, {
    required bool bypassCache,
    String? adminApiKey,
  }) async {
    if (_offlineMode) {
      throw const ParkingCloudException(
        'OFFLINE',
        'Desactivá el Modo sin conexión para validar con Mapillary.',
      );
    }
    if (!(_authSession?.isAdmin ?? false)) {
      throw const ParkingCloudException(
        'FORBIDDEN',
        'Acceso restringido a administradores.',
      );
    }
    try {
      return await ref.read(parkingCloudServiceProvider).validateReportWithMapillary(
            report: report,
            bypassCache: bypassCache,
            adminApiKey: adminApiKey ?? _runtimeAdminKey,
          );
    } on ParkingCloudException catch (err) {
      if (err.code == 'AUTH_REQUIRED' || err.code == 'AUTH_EXPIRED') {
        _handleAuthExpired(err);
      }
      rethrow;
    }
  }

  Future<void> _handleAdminDeleteReport(
    SignReport report, {
    String? adminApiKey,
  }) async {
    if (_offlineMode) {
      _showSnack('Desactivá el Modo sin conexión para moderar reportes.');
      return;
    }
    if (!(_authSession?.isAdmin ?? false)) {
      _showSnack('Acceso restringido a administradores.');
      return;
    }
    try {
      await ref.read(parkingCloudServiceProvider).adminDeleteSignReport(
            report.id,
            adminApiKey: adminApiKey ?? _runtimeAdminKey,
          );
      if (!mounted) return;
      setState(() {
        _reports =
            _reports.where((r) => r.id != report.id).toList(growable: false);
        _tappedFeatures = const [];
        _selectedFeatureIndex = 0;
        _selectionCardExpanded = false;
      });
      _showSnack('Reporte quitado tras moderación (Admin).');
    } on ParkingCloudException catch (err) {
      if (err.code == 'AUTH_REQUIRED' || err.code == 'AUTH_EXPIRED') {
        _handleAuthExpired(err);
      } else {
        _showSnack(err.message);
      }
      rethrow;
    }
  }

  Future<void> _handleOpenBlinkay(String normalizedAddr, String rawLabel) async {
    if (normalizedAddr.isNotEmpty) {
      unawaited(
        Clipboard.setData(ClipboardData(text: normalizedAddr))
            .catchError((_) {}),
      );
      HapticFeedback.mediumImpact();
    }
    final alarmSvc = ref.read(parkingAlarmServiceProvider);
    final result = await alarmSvc.openBlinkay(normalizedAddress: normalizedAddr);
    final addrInfo = normalizedAddr.isNotEmpty
        ? 'Dirección "$normalizedAddr" copiada. '
        : '';
    switch (result) {
      case BlinkayLaunchResult.app:
        _showSnack('${addrInfo}Abriendo app Blinkay…');
      case BlinkayLaunchResult.web:
        _showSnack('${addrInfo}Abriendo Blinkay Web…');
      case BlinkayLaunchResult.store:
        _showSnack('${addrInfo}Abriendo Blinkay en Google Play…');
      case BlinkayLaunchResult.failed:
        _showSnack(
          '${addrInfo}Abrí Blinkay manualmente (webapp.blinkay.app).',
        );
    }
  }

  Future<void> _openParkHereFlow({
    SelectedVereda? vereda,
    SelectedPoint? point,
  }) async {
    final ParkHereDraft draft;
    if (vereda != null) {
      draft = ParkHereDraft(
        lat: vereda.lngLat.lat,
        lng: vereda.lngLat.lng,
        street: vereda.props.calle,
        altura: vereda.props.alt,
        lado: vereda.props.lado,
        barrio: vereda.props.barrio,
        rule: vereda.props.rule,
        tarifa: vereda.props.tar,
        conv: vereda.props.conv,
      );
    } else if (point != null) {
      draft = ParkHereDraft(
        lat: point.lngLat.lat,
        lng: point.lngLat.lng,
        street: point.label.trim().isNotEmpty
            ? point.label.trim()
            : 'Punto del mapa',
        altura: '',
        lado: '',
        barrio: 'CABA',
        rule: RuleCode.permitted24h,
        tarifa: TarifaType.none,
      );
    } else {
      final pos = _userLocation ?? _mapCenter;
      draft = ParkHereDraft(
        lat: pos.lat,
        lng: pos.lng,
        street: _userLocation != null ? 'Mi ubicación GPS' : 'Punto del mapa',
        altura: '',
        lado: '',
        barrio: 'CABA',
        rule: RuleCode.permitted24h,
        tarifa: TarifaType.none,
      );
    }

    final darkMode = ref.read(darkModeProvider);
    final submission = await showModalBottomSheet<ParkHereSubmission>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor:
          darkMode ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ParkHereSheet(
        draft: draft,
        startMs: _activeStartMs,
        liveNowMs: _liveNowMs,
        initialStayHours: _stayHours,
        initialReminderEnabled: _remEnabled,
        initialReminderLeadMin: _remLeadMin,
        holidays: _holidays,
      ),
    );

    if (submission == null || !mounted) return;
    final previousSessionId = _activeSession?.id;
    var session = submission.session;
    final alarmSvc = ref.read(parkingAlarmServiceProvider);

    if (session.reminderEnabled || submission.showOngoingNotification) {
      final hasNotif = await alarmSvc.hasNotificationPermission();
      if (!hasNotif) {
        await alarmSvc.requestNotificationPermission();
      }
    }

    // 1. Always persist offline + schedule native AlarmManager immediately (no login-wall).
    await _sessionRepo?.saveActiveSession(session);
    final outcome = await alarmSvc.scheduleForSession(
      session,
      soundEnabled: _soundAlerts,
      hapticEnabled: _hapticAlerts,
      nowMs: _liveNowMs,
      showOngoing: submission.showOngoingNotification,
    );

    if (!mounted) return;
    setState(() {
      _activeSession = session;
      _stayHours = session.stayHours.round().clamp(1, 24);
      _remEnabled = session.reminderEnabled;
      _remLeadMin = session.reminderLeadMin;
    });
    unawaited(
      _prefsRepo?.savePatch(
        StoredPreferences(
          stayHours: _stayHours,
          remEnabled: _remEnabled,
          remLeadMin: _remLeadMin,
        ),
      ),
    );

    // 2. If signed in and online, sync to Firestore `parkingSessions` cleanly in the background.
    var syncedToCloud = false;
    if (_authSession != null &&
        !_offlineMode &&
        isWithinCabaFirestoreBounds(session.lat, session.lng)) {
      try {
        final cloud = ref.read(parkingCloudServiceProvider);
        final synced = await cloud.saveParkingSessionToCloud(
          session,
          existingRemoteIds: previousSessionId != null
              ? <String>[previousSessionId]
              : const <String>[],
        );
        session = synced;
        syncedToCloud = true;
        await _sessionRepo?.saveActiveSession(synced);
        await alarmSvc.scheduleForSession(
          synced,
          soundEnabled: _soundAlerts,
          hapticEnabled: _hapticAlerts,
          nowMs: _liveNowMs,
          showOngoing: submission.showOngoingNotification,
        );
        if (mounted) {
          setState(() => _activeSession = synced);
        }
      } catch (_) {
        // Keep local offline session & AlarmManager intact if cloud is unreachable.
      }
    }

    if (!mounted) return;
    final addr = formatCabaAddress(session.street, session.altura);
    final label = addr.isNotEmpty ? addr : session.street;
    final cloudSuffix = syncedToCloud ? ' (sincronizado en nube)' : '';
    if (outcome.scheduled && outcome.triggerAtMs != null) {
      final modeTag = outcome.exact ? 'exacta' : 'aproximada';
      _showSnack(
        'Auto guardado en $label$cloudSuffix · Alarma $modeTag a las ${fmtArtHM(outcome.triggerAtMs!)} ART.',
        duration: const Duration(seconds: 4),
      );
    } else {
      _showSnack('Auto guardado en $label$cloudSuffix.');
    }
  }

  Future<void> _handleFinishActiveSession() async {
    final prev = _activeSession;
    final alarmSvc = ref.read(parkingAlarmServiceProvider);
    await alarmSvc.cancelAlarm();
    await _sessionRepo?.clearActiveSession();
    if (prev != null && _authSession != null && !_offlineMode) {
      unawaited(
        ref
            .read(parkingCloudServiceProvider)
            .deleteParkingSessionFromCloud(prev.id)
            .catchError((_) {}),
      );
    }
    if (!mounted) return;
    setState(() => _activeSession = null);
    _showSnack('Sesión finalizada y alarma cancelada.');
  }

  void _openTimeControlSheet(bool darkMode) {
    final clock = ref.read(officialClockServiceProvider);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor:
          darkMode ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TimeControlSheet(
        liveNowMs: _liveNowMs,
        isCustomMode: _isCustomTime,
        customStartMs: _customStartMs,
        stayHours: _stayHours,
        holidays: _holidays,
        clockStatus: clock.status,
        offlineMode: _offlineMode,
        onChanged: (sel) {
          setState(() {
            _isCustomTime = sel.isCustom;
            _customStartMs = sel.customStartMs;
            _stayHours = sel.stayHours;
          });
          unawaited(
            _prefsRepo?.savePatch(StoredPreferences(stayHours: sel.stayHours)),
          );
        },
        onSyncClock: () async {
          await clock.syncOfficialClock();
          if (mounted) {
            setState(() => _liveNowMs = clock.getOfficialNowMs());
          }
        },
      ),
    );
  }

  void _openSettingsScreen(bool darkMode) {
    final clock = ref.read(officialClockServiceProvider);
    final alarmSvc = ref.read(parkingAlarmServiceProvider);
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ParkingSettingsScreen(
          darkMode: darkMode,
          prefs: _currentPreferencesSnapshot(darkMode),
          hasGps: _userLocation != null,
          hasSearchAnchor: _searchAnchor != null,
          clockStatus: clock.status,
          alarmService: alarmSvc,
          authSession: _authSession,
          onOpenAccount: () => _openAccountSheet(),
          isFullscreen: _isFullscreen,
          onToggleFullscreen: _toggleFullscreen,
          onOpenPrivacyPolicy: _handleOpenPrivacyPolicy,
          onApplyPatch: _handleApplyPreferencesPatch,
          onImportAll: _handleApplyPreferencesPatch,
          onResetDefaults: _handleResetPreferences,
          onSyncClock: () async {
            final st = await clock.syncOfficialClock();
            if (mounted) {
              setState(() => _liveNowMs = clock.getOfficialNowMs());
            }
            return st;
          },
        ),
      ),
    );
  }

  void _openLegendSheet(bool darkMode, ParkingRegimeSnapshot regime) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor:
          darkMode ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return ParkingLegendSheet(
              layers: _layers,
              regimeSnapshot: regime,
              nowMs: _activeStartMs,
              darkMode: darkMode,
              highlightSelected: _highlightSelected,
              colorblindFriendly: _colorblindFriendly,
              onHighlightSelectedChanged: (next) {
                _handleApplyPreferencesPatch(
                  StoredPreferences(highlightSelectedElement: next),
                );
                setSheetState(() {});
              },
            );
          },
        );
      },
    );
  }

  Widget _buildMap(bool darkMode, ParkingRegimeSnapshot regime) {
    final url = _pmtilesUrl!;
    if (widget.mapBuilder != null) {
      return widget.mapBuilder!(
        context,
        pmtilesSourceUrl: url,
        darkMode: darkMode,
        initialView: _initialView,
        layers: _layers,
        regimeSnapshot: regime,
        selectedFeature: _selectedFeature,
        userLocation: _userLocation,
        onSelectFeature: _handleSelectSingleFeature,
        onSelectFeatures: _handleSelectFeatures,
        onViewportChanged: _handleViewportChanged,
        onMapReady: (handle) => _mapHandle = handle,
        onOfflineFallbackChanged: (offline) {
          if (mounted) setState(() => _offlineBasemapFallback = offline);
        },
      );
    }

    return ParkingMapWidget(
      pmtilesSourceUrl: url,
      darkMode: darkMode,
      initialView: _initialView,
      layers: _layers,
      regimeSnapshot: regime,
      selectedFeature: _selectedFeature,
      highlightSelectedElement: _highlightSelected,
      colorblindFriendly: _colorblindFriendly,
      reducedMotion: _reducedMotion,
      userLocation: _userLocation,
      searchAnchor: _searchAnchor?.lngLat,
      nearbyCenter: _effectiveNearbyCenter,
      nearbyRadiusMeters: _nearbyEnabled ? _nearbyRadiusMeters : null,
      activeSession: _activeSession,
      reports: _reports,
      reportPickMode: _reportPickMode,
      onPickReportLocation: _handlePickReportLocation,
      onSelectFeature: (_) {},
      onSelectFeatures: _handleSelectFeatures,
      onViewportChanged: _handleViewportChanged,
      onMapReady: (handle) => _mapHandle = handle,
      onOfflineFallbackChanged: (offline) {
        if (mounted) setState(() => _offlineBasemapFallback = offline);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final darkMode = ref.watch(darkModeProvider);
    final clockStatus = ref.read(officialClockServiceProvider).status;
    final startMs = _activeStartMs;
    final regime = ParkingRegimeSnapshot.evaluate(
      startMs: startMs,
      stayHours: _stayHours,
      holidays: _holidays,
    );

    if (_initError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  'No se pudo inicializar el mapa offline',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  _initError!,
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final selectedFeat = _selectedFeature;
    final selectedReportVotes = selectedFeat is SelectedReport
        ? _votesByReport[selectedFeat.report.id]
        : null;

    return Scaffold(
      body: Stack(
        children: [
          if (_pmtilesUrl == null)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(
                    'Preparando mapa offline CABA…',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            )
          else
            Positioned.fill(child: _buildMap(darkMode, regime)),

          // Top header bar + search bar + horizontal layer chips strip
          // (hidden in fullscreen map mode, replaced by a floating exit pill)
          if (!_isFullscreen)
            Positioned(
              key: const ValueKey('map-top-overlay'),
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _BrandTimePill(
                                startMs: startMs,
                                stayHours: _stayHours,
                                isCustomTime: _isCustomTime,
                                offlineMode:
                                    _offlineMode || _offlineBasemapFallback,
                                isDark: darkMode,
                                onTap: () => _openTimeControlSheet(darkMode),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _RoundMapButton(
                            key: const ValueKey('account-cloud-btn'),
                            icon: _authSession != null
                                ? Icons.cloud_done_rounded
                                : Icons.account_circle_outlined,
                            tooltip: _authSession != null
                                ? 'Cuenta Google (${_authSession!.bestDisplayName})'
                                : 'Cuenta Google y Nube (opcional)',
                            isDark: darkMode,
                            highlighted: _authSession != null,
                            loading: _loadingReports,
                            onPressed: () => _openAccountSheet(),
                          ),
                          const SizedBox(width: 4),
                          _RoundMapButton(
                            icon: Icons.legend_toggle_rounded,
                            tooltip: 'Ver leyenda y opciones',
                            isDark: darkMode,
                            onPressed: () =>
                                _openLegendSheet(darkMode, regime),
                          ),
                          const SizedBox(width: 4),
                          _RoundMapButton(
                            icon: Icons.tune_rounded,
                            tooltip: 'Abrir ajustes',
                            isDark: darkMode,
                            highlighted: _nearbyEnabled || _offlineMode,
                            onPressed: () => _openSettingsScreen(darkMode),
                          ),
                          const SizedBox(width: 4),
                          _RoundMapButton(
                            icon: darkMode
                                ? Icons.light_mode_rounded
                                : Icons.dark_mode_rounded,
                            tooltip: darkMode
                                ? 'Cambiar a mapa claro'
                                : 'Cambiar a mapa oscuro',
                            isDark: darkMode,
                            onPressed: _handleToggleDarkMode,
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 5),
                      child: ParkingSearchBar(
                        barrios: _barrios,
                        searching: _searching,
                        offlineMode: _offlineMode,
                        darkMode: darkMode,
                        searchAnchor: _searchAnchor,
                        onSelectBarrio: _handleSelectBarrio,
                        onSubmitQuery: _handleSearchSubmit,
                        onClearAnchor: () =>
                            setState(() => _searchAnchor = null),
                        onTapAnchor: _searchAnchor == null
                            ? null
                            : () {
                                final a = _searchAnchor!;
                                _mapHandle?.flyTo(
                                  a.lng,
                                  a.lat,
                                  zoom: a.isBarrio ? 15.0 : 16.5,
                                );
                              },
                      ),
                    ),
                    LayerChipsBar(
                      layers: _layers,
                      regimeSnapshot: regime,
                      colorblindFriendly: _colorblindFriendly,
                      visibleChips: _visibleLayerChips,
                      onToggle: _handleToggleLayer,
                    ),
                    if (_reportPickMode)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 5, 10, 0),
                        child: Material(
                          key: const ValueKey('report-pick-banner'),
                          elevation: 3,
                          color: const Color(0xF0E11D48),
                          shape: const StadiumBorder(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.touch_app_rounded,
                                  size: 15,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Tocá en el mapa dónde está el cartel o novedad',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: () =>
                                      setState(() => _reportPickMode = false),
                                  child: Text(
                                    'Cancelar',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: const Color(0xFFFEF08A),
                                      fontWeight: FontWeight.w800,
                                      decoration: TextDecoration.underline,
                                      decorationColor: const Color(0xFFFEF08A),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_isCustomTime || clockStatus.hasSignificantSkew)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Material(
                            elevation: 2,
                            color: clockStatus.hasSignificantSkew
                                ? const Color(0xEEB91C1C)
                                : const Color(0xEE1D4ED8),
                            shape: const StadiumBorder(),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    clockStatus.hasSignificantSkew
                                        ? Icons.warning_amber_rounded
                                        : Icons.event_rounded,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      clockStatus.hasSignificantSkew
                                          ? 'Reloj del dispositivo desfasado · usando hora oficial ART'
                                          : 'Horario simulado: ${fmtArtShort(startMs, referenceMs: _liveNowMs)} ($_stayHours h)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (_isCustomTime) ...[
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () =>
                                          setState(() => _isCustomTime = false),
                                      child: Text(
                                        'En vivo',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          color: const Color(0xFFFEF08A),
                                          fontWeight: FontWeight.w800,
                                          decoration: TextDecoration.underline,
                                          decorationColor:
                                              const Color(0xFFFEF08A),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            )
          else
            Positioned(
              top: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                  child: Material(
                    elevation: 4,
                    color: darkMode
                        ? const Color(0xE60F172A)
                        : const Color(0xF5FFFFFF),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: darkMode
                            ? const Color(0xFF334155)
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                    child: InkWell(
                      key: const ValueKey('exit-fullscreen-btn'),
                      borderRadius: BorderRadius.circular(24),
                      onTap: _toggleFullscreen,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.fullscreen_exit_rounded,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Salir pantalla completa',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Bottom area: right-hand controls (Fullscreen / Street Inspect / Report / Park Here / CABA / GPS),
          // active parked car banner, expandable selection card, and attribution.
          Positioned(
            key: const ValueKey('map-bottom-overlay'),
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_selectionCardExpanded)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12, bottom: 10),
                        child: Column(
                          key: const ValueKey('map-right-controls'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_isFullscreen) ...[
                              _RoundMapButton(
                                key: const ValueKey('fullscreen-toggle-btn'),
                                icon: Icons.fullscreen_rounded,
                                tooltip: 'Mapa en pantalla completa',
                                isDark: darkMode,
                                onPressed: _toggleFullscreen,
                              ),
                              const SizedBox(height: 8),
                              _RoundMapButton(
                                key: const ValueKey('inspect-street-btn'),
                                icon: Icons.streetview_rounded,
                                tooltip:
                                    'Inspeccionar calle (Street View, Mapillary, KartaView, Satélite, Mapa BA)',
                                isDark: darkMode,
                                highlighted: selectedFeat is SelectedPoint,
                                onPressed: _handleInspectCurrentPoint,
                              ),
                              const SizedBox(height: 8),
                              _RoundMapButton(
                                key: const ValueKey('report-sign-btn'),
                                icon: _reportPickMode
                                    ? Icons.close_rounded
                                    : Icons.flag_rounded,
                                tooltip: _reportPickMode
                                    ? 'Cancelar reporte'
                                    : 'Reportar cartel o novedad',
                                isDark: darkMode,
                                highlighted: _reportPickMode,
                                onPressed: _handleToggleReportPickMode,
                              ),
                              const SizedBox(height: 8),
                              if (_activeSession == null) ...[
                                _RoundMapButton(
                                  icon: Icons.directions_car_filled_rounded,
                                  tooltip: 'Estacioné acá',
                                  isDark: darkMode,
                                  highlighted: true,
                                  onPressed: () => _openParkHereFlow(
                                    vereda: selectedFeat is SelectedVereda
                                        ? selectedFeat
                                        : null,
                                    point: selectedFeat is SelectedPoint
                                        ? selectedFeat
                                        : null,
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                            ],
                            _RoundMapButton(
                              icon: Icons.location_city_rounded,
                              tooltip: 'Centrar en CABA',
                              isDark: darkMode,
                              onPressed: () {
                                _mapHandle?.flyTo(
                                  defaultCabaView.lng,
                                  defaultCabaView.lat,
                                  zoom: defaultCabaView.zoom,
                                );
                              },
                            ),
                            const SizedBox(height: 8),
                            _RoundMapButton(
                              icon: Icons.my_location_rounded,
                              tooltip: 'Centrar en mi ubicación',
                              isDark: darkMode,
                              loading: _locating,
                              highlighted: _userLocation != null,
                              onPressed: _handleCenterOnGps,
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_activeSession != null &&
                      !_selectionCardExpanded &&
                      !_isFullscreen)
                    ActiveSessionBanner(
                      session: _activeSession!,
                      nowMs: _liveNowMs,
                      isSyncedToCloud: _isActiveSessionSyncedToCloud,
                      onSyncToCloud: _handleSyncActiveSessionToCloud,
                      onOpenExternalUrl: _handleOpenExternalUrl,
                      onCenterOnCar: () {
                        final s = _activeSession!;
                        _mapHandle?.flyTo(s.lng, s.lat, zoom: 17.0);
                      },
                      onNavigateWalking: () {
                        final s = _activeSession!;
                        _handleOpenExternalUrl(
                          buildGoogleMapsDirectionsUrl(
                            s.lat,
                            s.lng,
                            travelMode: 'walking',
                          ),
                          'Google Maps',
                        );
                      },
                      onOpenBlinkay: _activeSession!.blinkayAddress.isNotEmpty
                          ? () => _handleOpenBlinkay(
                                _activeSession!.blinkayAddress,
                                formatCabaAddress(
                                  _activeSession!.street,
                                  _activeSession!.altura,
                                ),
                              )
                          : null,
                      onFinishSession: _handleFinishActiveSession,
                    ),
                  if (selectedFeat != null)
                    SelectionSummaryCard(
                      feature: selectedFeat,
                      overlappingFeatures: _tappedFeatures,
                      selectedIndex: _selectedFeatureIndex,
                      onSelectIndex: (idx) {
                        setState(() => _selectedFeatureIndex = idx);
                        final nextFeat = _selectedFeature;
                        if (nextFeat is SelectedReport) {
                          unawaited(_loadVotesForReport(nextFeat.report.id));
                        }
                      },
                      onExpandedChanged: (expanded) =>
                          setState(() => _selectionCardExpanded = expanded),
                      nowMs: startMs,
                      referenceMs: _liveNowMs,
                      stayHours: _stayHours,
                      holidays: _holidays,
                      regimeSnapshot: regime,
                      onParkHere: (vereda) => _openParkHereFlow(vereda: vereda),
                      onParkAtPoint: (point) => _openParkHereFlow(point: point),
                      onReportAtPoint: _handleReportAtPoint,
                      onOpenBlinkay: _handleOpenBlinkay,
                      onOpenExternalUrl: _handleOpenExternalUrl,
                      currentUserUid: _authSession?.uid,
                      isAdminUser: _authSession?.isAdmin ?? false,
                      initialAdminKey: _runtimeAdminKey,
                      onSaveAdminKey: _handleSaveRuntimeAdminKey,
                      reportVoteSummary: selectedReportVotes,
                      onVoteReport: _handleVoteReport,
                      onDeleteReport: _handleDeleteReport,
                      onValidateReportMapillary: _handleValidateReportMapillary,
                      onAdminDeleteReport: _handleAdminDeleteReport,
                      onClose: () => _handleSelectFeatures(const []),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: darkMode
                              ? const Color(0xCC0F172A)
                              : const Color(0xCCFFFFFF),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Datos: GCBA · OpenStreetMap · Mapillary (CC BY-SA 4.0)',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandTimePill extends StatelessWidget {
  const _BrandTimePill({
    required this.startMs,
    required this.stayHours,
    required this.isCustomTime,
    required this.offlineMode,
    required this.isDark,
    required this.onTap,
  });

  final int startMs;
  final int stayHours;
  final bool isCustomTime;
  final bool offlineMode;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: 'Cambiar horario (En vivo / Planificado) y duración',
      child: Material(
        elevation: 2,
        color: isDark ? const Color(0xE60F172A) : const Color(0xF5FFFFFF),
        shape: StadiumBorder(
          side: BorderSide(
            color: isCustomTime
                ? const Color(0xFF2563EB)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
            width: isCustomTime ? 1.5 : 1.0,
          ),
        ),
        child: InkWell(
          key: const ValueKey('time-control-pill'),
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isCustomTime
                      ? Icons.event_rounded
                      : Icons.local_parking_rounded,
                  size: 17,
                  color: isCustomTime
                      ? const Color(0xFF2563EB)
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Baquía Estacionar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        '${fmtArtDayTag(startMs)} ${fmtArtHM(startMs)} · ${stayHours}h',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10.5,
                          height: 1.15,
                          color: isCustomTime
                              ? const Color(0xFF2563EB)
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  Icons.expand_more_rounded,
                  size: 15,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                if (offlineMode) ...[
                  const SizedBox(width: 3),
                  const Icon(
                    Icons.cloud_off_rounded,
                    size: 13,
                    color: Color(0xFFF97316),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundMapButton extends StatelessWidget {
  const _RoundMapButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.isDark,
    required this.onPressed,
    this.loading = false,
    this.highlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final bool isDark;
  final VoidCallback onPressed;
  final bool loading;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 3,
      shape: const CircleBorder(),
      color: isDark ? const Color(0xE60F172A) : const Color(0xF5FFFFFF),
      child: IconButton(
        tooltip: tooltip,
        onPressed: loading ? null : onPressed,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        padding: EdgeInsets.zero,
        icon: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                icon,
                size: 20,
                color: highlighted
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
              ),
      ),
    );
  }
}
