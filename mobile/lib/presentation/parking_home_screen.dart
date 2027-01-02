import 'dart:async';
import 'dart:math' as math;

import 'package:baquia_android_engine/baquia_android_engine.dart';
import 'package:baquia_cloud/baquia_cloud.dart';
import 'package:baquia_i18n_common/baquia_i18n_common.dart';
import 'package:baquia_ui_kit/baquia_ui_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/i18n/parking_strings.dart';
import '../data/parking_session_repository.dart';
import '../data/preferences_repository.dart';
import '../domain/parking_rules.dart';
import '../services/geocode_service.dart';
import '../services/location_service.dart';
import '../services/parking_alarm_service.dart';
import '../services/parking_cloud_service.dart';
import '../services/parking_routing_service.dart';
import 'map/parking_map_style.dart';
import 'providers/parking_providers.dart';
import 'widgets/account_cloud_sheet.dart';
import 'widgets/active_route_banner.dart';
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

  // Preferences state (all cross-app & GPS_Parking user-configurable settings)
  ThemeModePref _themeMode = ThemeModePref.light;
  bool _amoledBlack = false;
  AppLanguagePreference _languagePref = AppLanguagePreference.system;
  UnitSystem _unitSystem = UnitSystem.metric;
  KeepScreenOnMode _keepScreenOnMode = KeepScreenOnMode.never;
  int _autoDimSeconds = 0;
  PreferredNavApp _preferredNavApp = PreferredNavApp.ask;
  double _ttsSpeechRate = 1.0;
  String? _ttsVoiceName;
  bool _ttsAudioDucking = true;
  TtsAudioChannel _ttsAudioChannel = TtsAudioChannel.navigation;
  bool _wifiOnlyHeavyDownloads = false;
  int _cacheMaxMb = 150;
  BackExitBehavior _backExitBehavior = BackExitBehavior.doubleTap;
  UiScale _uiScale = UiScale.normal;
  bool _highContrast = false;

  bool _remEnabled = true;
  int _remLeadMin = 30;
  bool _escalatedReminders = false;
  int _secondaryLeadMin = 10;
  bool _nightBeforeAlertEnabled = false;
  int _nightBeforeAlertHour = 21;
  bool _nightQuietModeEnabled = false;
  int _nightQuietStartHour = 23;
  int _nightQuietEndHour = 7;
  int _snoozeMinutes = 10;
  bool _pauseMusicOnAlarm = true;
  DuringCallBehavior _duringCallBehavior = DuringCallBehavior.vibrateOnly;
  bool _btCarDisconnectReminder = false;
  String? _btCarDeviceName;
  bool _promptParkingNotePhoto = false;
  bool _autoOfferCalendarIcs = false;
  AlertProfile _alertProfile = AlertProfile.medium;
  Map<AlertProfile, AlertProfileConfig> _alertProfiles =
      resolveAlertProfiles(null);
  AlarmTone _alarmTone = AlarmTone.defaultTone;
  String? _alarmToneUri;
  String? _alarmToneLabel;
  double _alarmVolume = 0.85;
  int _fadeInSeconds = 5;
  VibrationPattern _vibrationPattern = VibrationPattern.rapidPulses;
  bool _vibrationOnly = false;
  bool _ttsAlerts = false;
  bool _confirmFinishSession = true;

  VehicleProfile _vehicleProfile = VehicleProfile.car;
  bool _applyVehicleProfileToMap = true;
  bool _preferFreeOverMetered = false;
  bool _avoidNightCrimeZones = false;
  bool _weatherRainAlertEnabled = true;
  int _weatherRainMinMm = 3;
  bool _weatherWindAlertEnabled = true;
  int _weatherWindMinKmh = 45;
  bool _blinkayBudgetAlertEnabled = false;
  int _blinkayMaxBudgetArs = 3000;
  bool _residentMibaEnabled = false;
  double? _residentMibaLat;
  double? _residentMibaLng;
  String? _residentMibaLabel;

  bool _nearbyEnabled = false;
  int _nearbyRadiusMeters = 500;
  NearbyAnchorMode _nearbyAnchor = NearbyAnchorMode.auto;
  CoordinateFormat _coordinateFormat = CoordinateFormat.decimal;
  MapOrientation _mapOrientation = MapOrientation.northUp;
  bool _saveSearchHistory = true;
  List<SearchHistoryItem> _searchHistory = const [];

  List<LayerChipKey> _visibleLayerChips = LayerChipKey.values;
  List<LayerChipKey> _layerChipOrder = LayerChipKey.values;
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
  bool _activeSessionShowOngoing = true;
  ParkingRouteResult? _activeRoute;
  bool _routeLoading = false;

  // Phase 4: Cloud Auth (1-tap deep-link), Community Reports & Votes
  final ValueNotifier<ParkingAuthSession?> _authSessionNotifier =
      ValueNotifier<ParkingAuthSession?>(null);
  ParkingAuthSession? get _authSession => _authSessionNotifier.value;
  set _authSession(ParkingAuthSession? next) {
    _authSessionNotifier.value = next;
  }
  List<SignReport> _reports = const [];
  bool _loadingReports = false;
  Map<String, ReportVoteSummary> _votesByReport = <String, ReportVoteSummary>{};
  String? _inFlightAuthCode;
  String? _pendingAuthState;
  final Set<String> _consumedAuthCodes = <String>{};
  bool _reportPickMode = false;
  bool _accountSheetOpen = false;
  Future<void> Function()? _pendingAuthAction;

  // Phase 5: Fullscreen map mode, live weather/cortes alerts & optional runtime admin key
  bool _isFullscreen = false;
  String? _runtimeAdminKey;
  bool _legalDisclaimerAccepted = true;
  CabaClimaSnapshot? _climaSnapshot;
  int _liveCortesCount = 0;
  bool _dismissedEnvAlert = false;
  bool _envAlertsFetching = false;

  int get _activeStartMs => _isCustomTime ? _customStartMs : _liveNowMs;

  AppLang _resolvedLang(BuildContext context) {
    final sysTag =
        WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag();
    return resolveAppLang(_languagePref, sysTag);
  }

  List<LayerChipKey> get _orderedVisibleChips {
    final visibleSet = _visibleLayerChips.toSet();
    final ordered = <LayerChipKey>[];
    for (final chip in _layerChipOrder) {
      if (visibleSet.contains(chip)) ordered.add(chip);
    }
    for (final chip in LayerChipKey.values) {
      if (visibleSet.contains(chip) && !ordered.contains(chip)) {
        ordered.add(chip);
      }
    }
    return ordered;
  }

  LngLat? get _residentMibaCenter {
    if (!_residentMibaEnabled ||
        _residentMibaLat == null ||
        _residentMibaLng == null) {
      return null;
    }
    return LngLat(_residentMibaLng!, _residentMibaLat!);
  }

  double? _residentMibaDistanceTo(LngLat target) {
    final home = _residentMibaCenter;
    if (home == null) return null;
    const r = 6371000.0;
    final dLat = (target.lat - home.lat) * math.pi / 180.0;
    final dLng = (target.lng - home.lng) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(home.lat * math.pi / 180.0) *
            math.cos(target.lat * math.pi / 180.0) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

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
      themeMode: _themeMode,
      amoledBlack: _amoledBlack,
      language: _languagePref,
      unitSystem: _unitSystem,
      keepScreenOnMode: _keepScreenOnMode,
      autoDimSeconds: _autoDimSeconds,
      preferredNavApp: _preferredNavApp,
      ttsSpeechRate: _ttsSpeechRate,
      ttsVoiceName: _ttsVoiceName,
      ttsAudioDucking: _ttsAudioDucking,
      ttsAudioChannel: _ttsAudioChannel,
      wifiOnlyHeavyDownloads: _wifiOnlyHeavyDownloads,
      cacheMaxMb: _cacheMaxMb,
      backExitBehavior: _backExitBehavior,
      uiScale: _uiScale,
      highContrast: _highContrast,
      stayHours: _stayHours,
      remEnabled: _remEnabled,
      remLeadMin: _remLeadMin,
      escalatedReminders: _escalatedReminders,
      secondaryLeadMin: _secondaryLeadMin,
      nightBeforeAlertEnabled: _nightBeforeAlertEnabled,
      nightBeforeAlertHour: _nightBeforeAlertHour,
      nightQuietModeEnabled: _nightQuietModeEnabled,
      nightQuietStartHour: _nightQuietStartHour,
      nightQuietEndHour: _nightQuietEndHour,
      snoozeMinutes: _snoozeMinutes,
      pauseMusicOnAlarm: _pauseMusicOnAlarm,
      duringCallBehavior: _duringCallBehavior,
      btCarDisconnectReminder: _btCarDisconnectReminder,
      btCarDeviceName: _btCarDeviceName,
      promptParkingNotePhoto: _promptParkingNotePhoto,
      autoOfferCalendarIcs: _autoOfferCalendarIcs,
      alertProfile: _alertProfile,
      alertProfiles: _alertProfiles,
      alarmTone: _alarmTone,
      alarmToneUri: _alarmToneUri,
      alarmToneLabel: _alarmToneLabel,
      alarmVolume: _alarmVolume,
      fadeInSeconds: _fadeInSeconds,
      vibrationPattern: _vibrationPattern,
      vibrationOnly: _vibrationOnly,
      ttsAlerts: _ttsAlerts,
      confirmFinishSession: _confirmFinishSession,
      vehicleProfile: _vehicleProfile,
      applyVehicleProfileToMap: _applyVehicleProfileToMap,
      preferFreeOverMetered: _preferFreeOverMetered,
      avoidNightCrimeZones: _avoidNightCrimeZones,
      weatherRainAlertEnabled: _weatherRainAlertEnabled,
      weatherRainMinMm: _weatherRainMinMm,
      weatherWindAlertEnabled: _weatherWindAlertEnabled,
      weatherWindMinKmh: _weatherWindMinKmh,
      blinkayBudgetAlertEnabled: _blinkayBudgetAlertEnabled,
      blinkayMaxBudgetArs: _blinkayMaxBudgetArs,
      residentMibaEnabled: _residentMibaEnabled,
      residentMibaLat: _residentMibaLat,
      residentMibaLng: _residentMibaLng,
      residentMibaLabel: _residentMibaLabel,
      nearbyEnabled: _nearbyEnabled,
      nearbyRadiusMeters: _nearbyRadiusMeters,
      nearbyAnchor: _nearbyAnchor,
      coordinateFormat: _coordinateFormat,
      mapOrientation: _mapOrientation,
      saveSearchHistory: _saveSearchHistory,
      visibleLayerChips: _visibleLayerChips,
      layerChipOrder: _layerChipOrder,
      colorblindFriendly: _colorblindFriendly,
      highlightSelectedElement: _highlightSelected,
      reducedMotion: _reducedMotion,
      hapticAlerts: _hapticAlerts,
      soundAlerts: _soundAlerts,
      offlineMode: _offlineMode,
    );
  }

  void _syncKeepScreenOn() {
    if (_keepScreenOnMode == KeepScreenOnMode.charging) {
      unawaited(() async {
        final charging = await (_alarmService?.isDeviceCharging() ??
            Future<bool>.value(false));
        if (!mounted || _keepScreenOnMode != KeepScreenOnMode.charging) return;
        unawaited(
          BaquiaAndroidEngine()
              .setKeepScreenOn(charging)
              .catchError((_) => false),
        );
        unawaited(_alarmService?.setKeepScreenOn(charging));
      }());
      return;
    }
    final shouldKeepOn = _keepScreenOnMode == KeepScreenOnMode.always ||
        (_keepScreenOnMode == KeepScreenOnMode.activeSession &&
            _activeSession != null);
    unawaited(
      BaquiaAndroidEngine()
          .setKeepScreenOn(shouldKeepOn)
          .catchError((_) => false),
    );
    unawaited(_alarmService?.setKeepScreenOn(shouldKeepOn));
  }

  void _syncBtCarDisconnectNative() {
    final sysTag =
        WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag();
    final lang = resolveAppLang(_languagePref, sysTag);
    unawaited(
      _alarmService?.syncBtCarDisconnectConfig(
        enabled: _btCarDisconnectReminder,
        deviceName: _btCarDeviceName,
        lang: lang,
      ),
    );
  }

  void _armAutoDimTimer() {
    // Managed declaratively by BaquiaOledAutoDimOverlay.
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
    _authSessionNotifier.dispose();
    if (_isFullscreen) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)
            .catchError((_) {}),
      );
    }
    super.dispose();
  }

  Future<void> _refreshCabaEnvAlerts() async {
    final isTestBinding =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTestBinding || _offlineMode || _envAlertsFetching) return;
    final wantClima = _weatherRainAlertEnabled ||
        _weatherWindAlertEnabled ||
        _layers.riesgoHidrico ||
        _layers.arboladoRiesgo;
    final wantCortes = _layers.cortesTransito;
    if (!wantClima && !wantCortes) return;
    _envAlertsFetching = true;
    try {
      final cloud = ref.read(parkingCloudServiceProvider);
      final clima = wantClima ? await cloud.fetchCabaClimaSnapshot() : null;
      final cortes = wantCortes ? await cloud.fetchCabaLiveCortesCount() : null;
      if (!mounted) return;
      if (clima != null || cortes != null) {
        setState(() {
          if (clima != null) _climaSnapshot = clima;
          if (cortes != null) _liveCortesCount = cortes;
        });
      }
    } finally {
      _envAlertsFetching = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final clock = ref.read(officialClockServiceProvider);
      if (mounted) {
        setState(() => _liveNowMs = clock.getOfficialNowMs());
      }
      _scheduleNextMinuteTick();
      _syncKeepScreenOn();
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

  void _handleIncomingAuthCode(String rawPayload) {
    final trimmed = rawPayload.trim();
    final sepIdx = trimmed.indexOf('|');
    final rawCode = sepIdx >= 0 ? trimmed.substring(0, sepIdx) : trimmed;
    final receivedState =
        sepIdx >= 0 ? trimmed.substring(sepIdx + 1).trim() : null;
    final normalized = rawCode.trim().toUpperCase();
    if (normalized.isEmpty) return;
    if (_inFlightAuthCode == normalized ||
        _consumedAuthCodes.contains(normalized)) {
      return;
    }
    unawaited(
      _exchangeAuthCode(
        normalized,
        fromDeepLink: true,
        receivedState: receivedState,
      ),
    );
  }

  Future<String?> _exchangeAuthCode(
    String code, {
    bool fromDeepLink = false,
    String? receivedState,
  }) async {
    final normalized = code.trim().toUpperCase();
    if (normalized.isEmpty) return null;
    if (_inFlightAuthCode == normalized ||
        _consumedAuthCodes.contains(normalized)) {
      return null;
    }
    _inFlightAuthCode = normalized;
    final lang = _resolvedLang(context);
    final cloud = ref.read(parkingCloudServiceProvider);
    try {
      final session = await cloud.exchangeLinkCode(
        normalized,
        expectedState: fromDeepLink
            ? (_pendingAuthState ?? '__unsolicited_deeplink__')
            : null,
        receivedState: fromDeepLink ? receivedState : null,
        lang: lang,
      );
      _pendingAuthState = null;
      _consumedAuthCodes.add(normalized);
      if (_consumedAuthCodes.length > 16) {
        _consumedAuthCodes.remove(_consumedAuthCodes.first);
      }
      if (!mounted) return null;
      setState(() => _authSession = session);

      if (fromDeepLink && _accountSheetOpen && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _showSnack(
        switch (lang) {
          AppLang.en => 'Signed in as ${session.bestDisplayName}.',
          AppLang.pt => 'Sessão iniciada como ${session.bestDisplayName}.',
          AppLang.es => 'Sesión iniciada como ${session.bestDisplayName}.',
        },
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
    } finally {
      if (_inFlightAuthCode == normalized) {
        _inFlightAuthCode = null;
      }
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
      final savedHistory = prefsRepo?.loadSearchHistory() ?? const <SearchHistoryItem>[];

      if (!mounted) return;

      final resolvedThemeMode = stored.themeMode ??
          (stored.darkMode == true ? ThemeModePref.dark : ThemeModePref.light);
      final resolvedDark = resolvedThemeMode == ThemeModePref.dark ||
          (resolvedThemeMode == ThemeModePref.system &&
              WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                  Brightness.dark);
      ref.read(themeModePrefProvider.notifier).setThemeMode(resolvedThemeMode);
      ref.read(darkModeProvider.notifier).setDarkMode(resolvedDark);
      ref.read(amoledBlackProvider.notifier).setAmoledBlack(stored.amoledBlack ?? false);
      ref.read(uiScaleProvider.notifier).setUiScale(stored.uiScale ?? UiScale.normal);
      ref.read(highContrastProvider.notifier).setHighContrast(stored.highContrast ?? false);
      ref
          .read(appLanguagePrefProvider.notifier)
          .setLanguage(stored.language ?? AppLanguagePreference.system);

      final view = stored.mapView ?? defaultCabaView;
      final now = clock.getOfficialNowMs();

      setState(() {
        _prefsRepo = prefsRepo;
        _sessionRepo = sessionRepo;
        _pmtilesUrl = pmtilesUrl;
        _holidays = holidayMap;
        _initialView = view;
        _mapCenter = LngLat(view.lng, view.lat);
        _themeMode = resolvedThemeMode;
        _amoledBlack = stored.amoledBlack ?? false;
        _languagePref = stored.language ?? AppLanguagePreference.system;
        _unitSystem = stored.unitSystem ?? UnitSystem.metric;
        _keepScreenOnMode = stored.keepScreenOnMode ?? KeepScreenOnMode.never;
        _autoDimSeconds = stored.autoDimSeconds ?? 0;
        _preferredNavApp = stored.preferredNavApp ?? PreferredNavApp.ask;
        _ttsSpeechRate = stored.ttsSpeechRate ?? 1.0;
        _ttsVoiceName = stored.ttsVoiceName;
        _ttsAudioDucking = stored.ttsAudioDucking ?? true;
        _ttsAudioChannel =
            stored.ttsAudioChannel ?? TtsAudioChannel.navigation;
        _wifiOnlyHeavyDownloads = stored.wifiOnlyHeavyDownloads ?? false;
        _cacheMaxMb = stored.cacheMaxMb ?? 150;
        _backExitBehavior = stored.backExitBehavior ?? BackExitBehavior.doubleTap;
        _uiScale = stored.uiScale ?? UiScale.normal;
        _highContrast = stored.highContrast ?? false;
        _stayHours = stored.stayHours ?? 3;
        _remEnabled = stored.remEnabled ?? true;
        _remLeadMin = stored.remLeadMin ?? 30;
        _escalatedReminders = stored.escalatedReminders ?? false;
        _secondaryLeadMin = stored.secondaryLeadMin ?? 10;
        _nightBeforeAlertEnabled = stored.nightBeforeAlertEnabled ?? false;
        _nightBeforeAlertHour = stored.nightBeforeAlertHour ?? 21;
        _nightQuietModeEnabled = stored.nightQuietModeEnabled ?? false;
        _nightQuietStartHour = stored.nightQuietStartHour ?? 23;
        _nightQuietEndHour = stored.nightQuietEndHour ?? 7;
        _snoozeMinutes = stored.snoozeMinutes ?? 10;
        _pauseMusicOnAlarm = stored.pauseMusicOnAlarm ?? true;
        _duringCallBehavior =
            stored.duringCallBehavior ?? DuringCallBehavior.vibrateOnly;
        _btCarDisconnectReminder = stored.btCarDisconnectReminder ?? false;
        _btCarDeviceName = stored.btCarDeviceName;
        _promptParkingNotePhoto = stored.promptParkingNotePhoto ?? false;
        _autoOfferCalendarIcs = stored.autoOfferCalendarIcs ?? false;
        _alertProfile = stored.alertProfile ?? AlertProfile.medium;
        _alertProfiles = resolveAlertProfiles(stored.alertProfiles);
        final activeProfCfg = _alertProfiles[_alertProfile]!;
        _alarmTone = stored.alarmTone ?? activeProfCfg.alarmTone;
        _alarmToneUri = stored.alarmToneUri;
        _alarmToneLabel = stored.alarmToneLabel;
        _alarmVolume = stored.alarmVolume ?? activeProfCfg.alarmVolume;
        _fadeInSeconds = stored.fadeInSeconds ?? activeProfCfg.fadeInSeconds;
        _vibrationPattern =
            stored.vibrationPattern ?? activeProfCfg.vibrationPattern;
        _vibrationOnly = stored.vibrationOnly ?? activeProfCfg.vibrationOnly;
        _ttsAlerts = stored.ttsAlerts ?? activeProfCfg.ttsAlerts;
        _confirmFinishSession = stored.confirmFinishSession ?? true;
        _vehicleProfile = stored.vehicleProfile ?? VehicleProfile.car;
        _applyVehicleProfileToMap = stored.applyVehicleProfileToMap ?? true;
        _preferFreeOverMetered = stored.preferFreeOverMetered ?? false;
        _avoidNightCrimeZones = stored.avoidNightCrimeZones ?? false;
        _weatherRainAlertEnabled = stored.weatherRainAlertEnabled ?? true;
        _weatherRainMinMm = stored.weatherRainMinMm ?? 3;
        _weatherWindAlertEnabled = stored.weatherWindAlertEnabled ?? true;
        _weatherWindMinKmh = stored.weatherWindMinKmh ?? 45;
        _blinkayBudgetAlertEnabled = stored.blinkayBudgetAlertEnabled ?? false;
        _blinkayMaxBudgetArs = stored.blinkayMaxBudgetArs ?? 3000;
        _residentMibaEnabled = stored.residentMibaEnabled ?? false;
        _residentMibaLat = stored.residentMibaLat;
        _residentMibaLng = stored.residentMibaLng;
        _residentMibaLabel = stored.residentMibaLabel;
        _nearbyEnabled = stored.nearbyEnabled ?? false;
        _nearbyRadiusMeters = stored.nearbyRadiusMeters ?? 500;
        _nearbyAnchor = stored.nearbyAnchor ?? NearbyAnchorMode.auto;
        _coordinateFormat = stored.coordinateFormat ?? CoordinateFormat.decimal;
        _mapOrientation = stored.mapOrientation ?? MapOrientation.northUp;
        _saveSearchHistory = stored.saveSearchHistory ?? true;
        _searchHistory = savedHistory;
        _visibleLayerChips = stored.visibleLayerChips ?? LayerChipKey.values;
        _layerChipOrder = stored.layerChipOrder ?? LayerChipKey.values;
        _colorblindFriendly = stored.colorblindFriendly ?? false;
        _highlightSelected = stored.highlightSelectedElement ?? true;
        _reducedMotion = stored.reducedMotion ?? false;
        _hapticAlerts = stored.hapticAlerts ?? activeProfCfg.hapticAlerts;
        _soundAlerts = stored.soundAlerts ?? activeProfCfg.soundAlerts;
        _offlineMode = stored.offlineMode ?? false;
        if (_applyVehicleProfileToMap &&
            (_vehicleProfile == VehicleProfile.moto ||
                _vehicleProfile == VehicleProfile.utility)) {
          _layers = _layers.copyWith(cajones: true);
        }
        _activeSession = savedSession;
        _authSession = authSession;
        _runtimeAdminKey =
            (authSession?.isAdmin ?? false) ? runtimeAdminKey : null;
        _reports = cachedReports?.items ?? const [];
        _liveNowMs = now;
        _customStartMs = now;
        _legalDisclaimerAccepted =
            prefsRepo?.loadLegalDisclaimerAccepted() ?? false;
      });
      if (!_legalDisclaimerAccepted && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_legalDisclaimerAccepted) {
            unawaited(_showLegalDisclaimerDialog(mandatory: true));
          }
        });
      }
      _syncKeepScreenOn();
      _syncBtCarDisconnectNative();
      _armAutoDimTimer();
      unawaited(_refreshCabaEnvAlerts());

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

  Future<void> _calculateRouteTo({
    required LngLat destination,
    required String label,
    required ParkingRouteMode mode,
    bool isToParkedCar = false,
  }) async {
    if (_routeLoading) return;
    final lang = _resolvedLang(context);
    final tr = ParkingStrings(lang);

    LngLat? origin = _userLocation;
    if (origin == null) {
      setState(() => _routeLoading = true);
      try {
        final locationSvc = ref.read(locationServiceProvider);
        final clock = ref.read(officialClockServiceProvider);
        final res = await locationSvc.getCurrentLocation(
          requestPermissionIfNeeded: true,
          promptEnableIfDisabled: true,
        );
        if (!mounted) return;
        if (res.status == LocationRequestStatus.success && res.fix != null) {
          origin = LngLat(res.fix!.lng, res.fix!.lat);
          setState(() {
            _userLocation = origin;
            _liveNowMs = clock.getOfficialNowMs();
          });
          _startLocationStream();
        } else {
          setState(() => _routeLoading = false);
          _showSnack(res.message ?? tr.s('routeNeedGpsToast'));
          return;
        }
      } catch (_) {
        if (!mounted) return;
        setState(() => _routeLoading = false);
        _showSnack(tr.s('routeNeedGpsToast'));
        return;
      }
    } else {
      setState(() => _routeLoading = true);
    }

    try {
      final routingSvc = ref.read(parkingRoutingServiceProvider);
      final result = await routingSvc.calculateRoute(
        origin: origin,
        destination: destination,
        destinationLabel: label,
        mode: mode,
        offlineMode: _offlineMode,
        isToParkedCar: isToParkedCar,
      );
      if (!mounted) return;
      setState(() {
        _activeRoute = result;
        _routeLoading = false;
      });
      final b = result.bounds;
      await _mapHandle?.fitBounds(b.west, b.south, b.east, b.north);
    } catch (_) {
      if (!mounted) return;
      setState(() => _routeLoading = false);
    }
  }

  void _clearActiveRoute() {
    if (_activeRoute == null) return;
    setState(() => _activeRoute = null);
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
        lang: _resolvedLang(context),
      );
      if (!mounted) return;
      if (res.anchor != null) {
        final anchor = res.anchor!;
        setState(() => _searchAnchor = anchor);
        if (_saveSearchHistory) {
          unawaited(_recordSearchHistory(anchor.label, anchor.lat, anchor.lng));
        }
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

  Future<void> _recordSearchHistory(
    String label,
    double lat,
    double lng, {
    String? sub,
  }) async {
    final repo = _prefsRepo;
    if (repo == null) return;
    final next = await repo.addSearchHistoryEntry(
      label: label,
      sub: sub,
      lat: lat,
      lng: lng,
    );
    if (mounted) {
      setState(() => _searchHistory = next);
    }
  }

  void _handleSelectHistory(SearchHistoryItem item) {
    final anchor = ParkingSearchAnchor(
      lng: item.lng,
      lat: item.lat,
      label: item.label,
      isBarrio: false,
    );
    setState(() => _searchAnchor = anchor);
    unawaited(_mapHandle?.flyTo(anchor.lng, anchor.lat, zoom: 16.0));
  }

  Future<void> _handleClearSearchHistory() async {
    await _prefsRepo?.clearSearchHistory();
    if (mounted) {
      setState(() => _searchHistory = const []);
    }
  }

  String get _cacheSizeLabel {
    final approxKb =
        (_reports.length * 1.2 + _votesByReport.length * 0.25 + _searchHistory.length * 0.3)
            .clamp(0.0, 99999.0);
    if (approxKb < 10) {
      return '${approxKb.toStringAsFixed(1)} KB (+6.5 MB PMTiles)';
    }
    return '${approxKb.round()} KB (+6.5 MB PMTiles)';
  }

  Future<void> _handleClearTempCache() async {
    await ref.read(parkingCloudServiceProvider).clearCommunityCaches();
    if (mounted) {
      setState(() {
        _reports = const [];
        _votesByReport = <String, ReportVoteSummary>{};
      });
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
    if (_saveSearchHistory) {
      unawaited(
        _recordSearchHistory(
          barrio.name,
          barrio.center.lat,
          barrio.center.lng,
          sub: 'Comuna ${barrio.comuna}',
        ),
      );
    }
    unawaited(_mapHandle?.flyTo(anchor.lng, anchor.lat, zoom: 15.0));
  }

  void _handleToggleDarkMode() {
    final next = !ref.read(darkModeProvider);
    final nextMode = next ? ThemeModePref.dark : ThemeModePref.light;
    ref.read(themeModePrefProvider.notifier).setThemeMode(nextMode);
    ref.read(darkModeProvider.notifier).setDarkMode(next);
    setState(() => _themeMode = nextMode);
    unawaited(
      _prefsRepo?.savePatch(
        StoredPreferences(darkMode: next, themeMode: nextMode),
      ),
    );
  }

  void _handleApplyPreferencesPatch(StoredPreferences patch) {
    if (patch.themeMode != null) {
      final mode = patch.themeMode!;
      final isDarkNow = mode == ThemeModePref.dark ||
          (mode == ThemeModePref.system &&
              WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                  Brightness.dark);
      ref.read(themeModePrefProvider.notifier).setThemeMode(mode);
      ref.read(darkModeProvider.notifier).setDarkMode(isDarkNow);
    } else if (patch.darkMode != null) {
      final mode = patch.darkMode! ? ThemeModePref.dark : ThemeModePref.light;
      ref.read(themeModePrefProvider.notifier).setThemeMode(mode);
      ref.read(darkModeProvider.notifier).setDarkMode(patch.darkMode!);
    }
    if (patch.amoledBlack != null) {
      ref.read(amoledBlackProvider.notifier).setAmoledBlack(patch.amoledBlack!);
    }
    if (patch.uiScale != null) {
      ref.read(uiScaleProvider.notifier).setUiScale(patch.uiScale!);
    }
    if (patch.highContrast != null) {
      ref
          .read(highContrastProvider.notifier)
          .setHighContrast(patch.highContrast!);
    }
    if (patch.language != null) {
      ref.read(appLanguagePrefProvider.notifier).setLanguage(patch.language!);
    }

    setState(() {
      if (patch.themeMode != null) _themeMode = patch.themeMode!;
      if (patch.amoledBlack != null) _amoledBlack = patch.amoledBlack!;
      if (patch.language != null) _languagePref = patch.language!;
      if (patch.unitSystem != null) _unitSystem = patch.unitSystem!;
      if (patch.keepScreenOnMode != null) {
        _keepScreenOnMode = patch.keepScreenOnMode!;
      }
      if (patch.autoDimSeconds != null) {
        _autoDimSeconds = patch.autoDimSeconds!;
      }
      if (patch.preferredNavApp != null) {
        _preferredNavApp = patch.preferredNavApp!;
      }
      if (patch.ttsSpeechRate != null) _ttsSpeechRate = patch.ttsSpeechRate!;
      if (patch.ttsVoiceName != null) {
        _ttsVoiceName =
            patch.ttsVoiceName!.trim().isEmpty ? null : patch.ttsVoiceName!.trim();
      }
      if (patch.ttsAudioDucking != null) {
        _ttsAudioDucking = patch.ttsAudioDucking!;
      }
      if (patch.ttsAudioChannel != null) {
        _ttsAudioChannel = patch.ttsAudioChannel!;
      }
      if (patch.wifiOnlyHeavyDownloads != null) {
        _wifiOnlyHeavyDownloads = patch.wifiOnlyHeavyDownloads!;
      }
      if (patch.cacheMaxMb != null) _cacheMaxMb = patch.cacheMaxMb!;
      if (patch.backExitBehavior != null) {
        _backExitBehavior = patch.backExitBehavior!;
      }
      if (patch.uiScale != null) _uiScale = patch.uiScale!;
      if (patch.highContrast != null) _highContrast = patch.highContrast!;
      if (patch.stayHours != null) _stayHours = patch.stayHours!;
      if (patch.remEnabled != null) _remEnabled = patch.remEnabled!;
      if (patch.remLeadMin != null) _remLeadMin = patch.remLeadMin!;
      if (patch.escalatedReminders != null) {
        _escalatedReminders = patch.escalatedReminders!;
      }
      if (patch.secondaryLeadMin != null) {
        _secondaryLeadMin = patch.secondaryLeadMin!;
      }
      if (patch.nightBeforeAlertEnabled != null) {
        _nightBeforeAlertEnabled = patch.nightBeforeAlertEnabled!;
      }
      if (patch.nightBeforeAlertHour != null) {
        _nightBeforeAlertHour = patch.nightBeforeAlertHour!;
      }
      if (patch.nightQuietModeEnabled != null) {
        _nightQuietModeEnabled = patch.nightQuietModeEnabled!;
      }
      if (patch.nightQuietStartHour != null) {
        _nightQuietStartHour = patch.nightQuietStartHour!;
      }
      if (patch.nightQuietEndHour != null) {
        _nightQuietEndHour = patch.nightQuietEndHour!;
      }
      if (patch.snoozeMinutes != null) _snoozeMinutes = patch.snoozeMinutes!;
      if (patch.pauseMusicOnAlarm != null) {
        _pauseMusicOnAlarm = patch.pauseMusicOnAlarm!;
      }
      if (patch.duringCallBehavior != null) {
        _duringCallBehavior = patch.duringCallBehavior!;
      }
      if (patch.btCarDisconnectReminder != null) {
        _btCarDisconnectReminder = patch.btCarDisconnectReminder!;
      }
      if (patch.btCarDeviceName != null) {
        final trimmedBt = patch.btCarDeviceName!.trim();
        _btCarDeviceName = trimmedBt.isEmpty ? null : trimmedBt;
      }
      if (patch.promptParkingNotePhoto != null) {
        _promptParkingNotePhoto = patch.promptParkingNotePhoto!;
      }
      if (patch.autoOfferCalendarIcs != null) {
        _autoOfferCalendarIcs = patch.autoOfferCalendarIcs!;
      }
      if (patch.alertProfile != null) _alertProfile = patch.alertProfile!;
      if (patch.alertProfiles != null) {
        _alertProfiles = resolveAlertProfiles(patch.alertProfiles);
      }
      if (patch.alarmTone != null) _alarmTone = patch.alarmTone!;
      if (patch.alarmToneUri != null) {
        final trimmedUri = patch.alarmToneUri!.trim();
        if (trimmedUri.isEmpty) {
          _alarmToneUri = null;
          _alarmToneLabel = null;
        } else {
          _alarmToneUri = trimmedUri;
        }
      }
      if (patch.alarmToneLabel != null) {
        final trimmedLabel = patch.alarmToneLabel!.trim();
        _alarmToneLabel = trimmedLabel.isEmpty ? null : trimmedLabel;
      }
      if (patch.alarmVolume != null) _alarmVolume = patch.alarmVolume!;
      if (patch.fadeInSeconds != null) _fadeInSeconds = patch.fadeInSeconds!;
      if (patch.vibrationPattern != null) {
        _vibrationPattern = patch.vibrationPattern!;
      }
      if (patch.vibrationOnly != null) _vibrationOnly = patch.vibrationOnly!;
      if (patch.ttsAlerts != null) _ttsAlerts = patch.ttsAlerts!;
      if (patch.confirmFinishSession != null) {
        _confirmFinishSession = patch.confirmFinishSession!;
      }
      if (patch.applyVehicleProfileToMap != null) {
        _applyVehicleProfileToMap = patch.applyVehicleProfileToMap!;
      }
      if (patch.vehicleProfile != null) {
        _vehicleProfile = patch.vehicleProfile!;
        if (_applyVehicleProfileToMap &&
            (_vehicleProfile == VehicleProfile.moto ||
                _vehicleProfile == VehicleProfile.utility)) {
          _layers = _layers.copyWith(cajones: true);
        }
      }
      if (patch.preferFreeOverMetered != null) {
        _preferFreeOverMetered = patch.preferFreeOverMetered!;
      }
      if (patch.avoidNightCrimeZones != null) {
        _avoidNightCrimeZones = patch.avoidNightCrimeZones!;
      }
      if (patch.weatherRainAlertEnabled != null) {
        _weatherRainAlertEnabled = patch.weatherRainAlertEnabled!;
      }
      if (patch.weatherRainMinMm != null) {
        _weatherRainMinMm = patch.weatherRainMinMm!;
      }
      if (patch.weatherWindAlertEnabled != null) {
        _weatherWindAlertEnabled = patch.weatherWindAlertEnabled!;
      }
      if (patch.weatherWindMinKmh != null) {
        _weatherWindMinKmh = patch.weatherWindMinKmh!;
      }
      if (patch.blinkayBudgetAlertEnabled != null) {
        _blinkayBudgetAlertEnabled = patch.blinkayBudgetAlertEnabled!;
      }
      if (patch.blinkayMaxBudgetArs != null) {
        _blinkayMaxBudgetArs = patch.blinkayMaxBudgetArs!;
      }
      if (patch.residentMibaEnabled != null) {
        _residentMibaEnabled = patch.residentMibaEnabled!;
      }
      if (patch.residentMibaLat != null && patch.residentMibaLng != null) {
        _residentMibaLat = patch.residentMibaLat;
        _residentMibaLng = patch.residentMibaLng;
        _residentMibaLabel = patch.residentMibaLabel;
      }
      if (patch.nearbyEnabled != null) _nearbyEnabled = patch.nearbyEnabled!;
      if (patch.nearbyRadiusMeters != null) {
        _nearbyRadiusMeters = patch.nearbyRadiusMeters!;
      }
      if (patch.nearbyAnchor != null) _nearbyAnchor = patch.nearbyAnchor!;
      if (patch.coordinateFormat != null) {
        _coordinateFormat = patch.coordinateFormat!;
      }
      if (patch.mapOrientation != null) {
        _mapOrientation = patch.mapOrientation!;
      }
      if (patch.saveSearchHistory != null) {
        _saveSearchHistory = patch.saveSearchHistory!;
      }
      if (patch.visibleLayerChips != null) {
        _visibleLayerChips = patch.visibleLayerChips!;
      }
      if (patch.layerChipOrder != null) {
        _layerChipOrder = patch.layerChipOrder!;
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
    _syncKeepScreenOn();
    if (patch.btCarDisconnectReminder != null ||
        patch.btCarDeviceName != null ||
        patch.language != null) {
      _syncBtCarDisconnectNative();
    }
    _armAutoDimTimer();
    unawaited(
      _prefsRepo?.savePatch(
        patch,
        clearAlarmToneUri:
            patch.alarmToneUri != null && patch.alarmToneUri!.trim().isEmpty,
        clearTtsVoiceName:
            patch.ttsVoiceName != null && patch.ttsVoiceName!.trim().isEmpty,
        clearBtCarDeviceName:
            patch.btCarDeviceName != null &&
            patch.btCarDeviceName!.trim().isEmpty,
      ),
    );

    final alertPrefsChanged = patch.alertProfile != null ||
        patch.alarmTone != null ||
        patch.alarmToneUri != null ||
        patch.alarmVolume != null ||
        patch.fadeInSeconds != null ||
        patch.vibrationPattern != null ||
        patch.vibrationOnly != null ||
        patch.pauseMusicOnAlarm != null ||
        patch.duringCallBehavior != null ||
        patch.snoozeMinutes != null ||
        patch.nightQuietModeEnabled != null ||
        patch.nightQuietStartHour != null ||
        patch.nightQuietEndHour != null ||
        patch.escalatedReminders != null ||
        patch.secondaryLeadMin != null ||
        patch.nightBeforeAlertEnabled != null ||
        patch.nightBeforeAlertHour != null ||
        patch.ttsAlerts != null ||
        patch.ttsSpeechRate != null ||
        patch.ttsVoiceName != null ||
        patch.ttsAudioDucking != null ||
        patch.ttsAudioChannel != null ||
        patch.soundAlerts != null ||
        patch.hapticAlerts != null;
    if (patch.weatherRainAlertEnabled != null ||
        patch.weatherWindAlertEnabled != null ||
        patch.offlineMode == false) {
      unawaited(_refreshCabaEnvAlerts());
    }
    final active = _activeSession;
    if (alertPrefsChanged && active != null && active.reminderEnabled) {
      unawaited(
        _scheduleSessionAlarm(
          active,
          showOngoing: _activeSessionShowOngoing,
        ),
      );
    }
  }

  void _handleImportPreferencesEnvelope(ParsedPreferencesImport envelope) {
    if (!envelope.isFullParkingBackup) {
      _handleApplyPreferencesPatch(envelope.preferences);
      return;
    }
    final stored = envelope.preferences;
    final existingMapView = _prefsRepo?.load().mapView;
    final toPersist = stored.mapView != null || existingMapView == null
        ? stored
        : StoredPreferences(mapView: existingMapView).merge(stored);

    final resolvedThemeMode = stored.themeMode ??
        (stored.darkMode == true ? ThemeModePref.dark : ThemeModePref.light);
    final resolvedDark = resolvedThemeMode == ThemeModePref.dark ||
        (resolvedThemeMode == ThemeModePref.system &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark);
    ref.read(themeModePrefProvider.notifier).setThemeMode(resolvedThemeMode);
    ref.read(darkModeProvider.notifier).setDarkMode(resolvedDark);
    ref.read(amoledBlackProvider.notifier).setAmoledBlack(stored.amoledBlack ?? false);
    ref.read(uiScaleProvider.notifier).setUiScale(stored.uiScale ?? UiScale.normal);
    ref.read(highContrastProvider.notifier).setHighContrast(stored.highContrast ?? false);
    ref
        .read(appLanguagePrefProvider.notifier)
        .setLanguage(stored.language ?? AppLanguagePreference.system);

    final resolvedProfiles = resolveAlertProfiles(stored.alertProfiles);
    final profileId = stored.alertProfile ?? AlertProfile.medium;
    final activeProfCfg = resolvedProfiles[profileId]!;

    setState(() {
      _themeMode = resolvedThemeMode;
      _amoledBlack = stored.amoledBlack ?? false;
      _languagePref = stored.language ?? AppLanguagePreference.system;
      _unitSystem = stored.unitSystem ?? UnitSystem.metric;
      _keepScreenOnMode = stored.keepScreenOnMode ?? KeepScreenOnMode.never;
      _autoDimSeconds = stored.autoDimSeconds ?? 0;
      _preferredNavApp = stored.preferredNavApp ?? PreferredNavApp.ask;
      _ttsSpeechRate = stored.ttsSpeechRate ?? 1.0;
      _ttsVoiceName = stored.ttsVoiceName;
      _ttsAudioDucking = stored.ttsAudioDucking ?? true;
      _ttsAudioChannel = stored.ttsAudioChannel ?? TtsAudioChannel.navigation;
      _wifiOnlyHeavyDownloads = stored.wifiOnlyHeavyDownloads ?? false;
      _cacheMaxMb = stored.cacheMaxMb ?? 150;
      _backExitBehavior = stored.backExitBehavior ?? BackExitBehavior.doubleTap;
      _uiScale = stored.uiScale ?? UiScale.normal;
      _highContrast = stored.highContrast ?? false;
      _stayHours = stored.stayHours ?? 3;
      _remEnabled = stored.remEnabled ?? true;
      _remLeadMin = stored.remLeadMin ?? 30;
      _escalatedReminders = stored.escalatedReminders ?? false;
      _secondaryLeadMin = stored.secondaryLeadMin ?? 10;
      _nightBeforeAlertEnabled = stored.nightBeforeAlertEnabled ?? false;
      _nightBeforeAlertHour = stored.nightBeforeAlertHour ?? 21;
      _nightQuietModeEnabled = stored.nightQuietModeEnabled ?? false;
      _nightQuietStartHour = stored.nightQuietStartHour ?? 23;
      _nightQuietEndHour = stored.nightQuietEndHour ?? 7;
      _snoozeMinutes = stored.snoozeMinutes ?? 10;
      _pauseMusicOnAlarm = stored.pauseMusicOnAlarm ?? true;
      _duringCallBehavior =
          stored.duringCallBehavior ?? DuringCallBehavior.vibrateOnly;
      _btCarDisconnectReminder = stored.btCarDisconnectReminder ?? false;
      _btCarDeviceName = stored.btCarDeviceName;
      _promptParkingNotePhoto = stored.promptParkingNotePhoto ?? false;
      _autoOfferCalendarIcs = stored.autoOfferCalendarIcs ?? false;
      _alertProfile = profileId;
      _alertProfiles = resolvedProfiles;
      _alarmTone = stored.alarmTone ?? activeProfCfg.alarmTone;
      _alarmToneUri = stored.alarmToneUri;
      _alarmToneLabel = stored.alarmToneLabel;
      _alarmVolume = stored.alarmVolume ?? activeProfCfg.alarmVolume;
      _fadeInSeconds = stored.fadeInSeconds ?? activeProfCfg.fadeInSeconds;
      _vibrationPattern =
          stored.vibrationPattern ?? activeProfCfg.vibrationPattern;
      _vibrationOnly = stored.vibrationOnly ?? activeProfCfg.vibrationOnly;
      _ttsAlerts = stored.ttsAlerts ?? activeProfCfg.ttsAlerts;
      _confirmFinishSession = stored.confirmFinishSession ?? true;
      _vehicleProfile = stored.vehicleProfile ?? VehicleProfile.car;
      _applyVehicleProfileToMap = stored.applyVehicleProfileToMap ?? true;
      _preferFreeOverMetered = stored.preferFreeOverMetered ?? false;
      _avoidNightCrimeZones = stored.avoidNightCrimeZones ?? false;
      _weatherRainAlertEnabled = stored.weatherRainAlertEnabled ?? true;
      _weatherRainMinMm = stored.weatherRainMinMm ?? 3;
      _weatherWindAlertEnabled = stored.weatherWindAlertEnabled ?? true;
      _weatherWindMinKmh = stored.weatherWindMinKmh ?? 45;
      _blinkayBudgetAlertEnabled = stored.blinkayBudgetAlertEnabled ?? false;
      _blinkayMaxBudgetArs = stored.blinkayMaxBudgetArs ?? 3000;
      _residentMibaEnabled = stored.residentMibaEnabled ?? false;
      _residentMibaLat = stored.residentMibaLat;
      _residentMibaLng = stored.residentMibaLng;
      _residentMibaLabel = stored.residentMibaLabel;
      _nearbyEnabled = stored.nearbyEnabled ?? false;
      _nearbyRadiusMeters = stored.nearbyRadiusMeters ?? 500;
      _nearbyAnchor = stored.nearbyAnchor ?? NearbyAnchorMode.auto;
      _coordinateFormat = stored.coordinateFormat ?? CoordinateFormat.decimal;
      _mapOrientation = stored.mapOrientation ?? MapOrientation.northUp;
      _saveSearchHistory = stored.saveSearchHistory ?? true;
      _visibleLayerChips = stored.visibleLayerChips ?? LayerChipKey.values;
      _layerChipOrder = stored.layerChipOrder ?? LayerChipKey.values;
      _colorblindFriendly = stored.colorblindFriendly ?? false;
      _highlightSelected = stored.highlightSelectedElement ?? true;
      _reducedMotion = stored.reducedMotion ?? false;
      _hapticAlerts = stored.hapticAlerts ?? activeProfCfg.hapticAlerts;
      _soundAlerts = stored.soundAlerts ?? activeProfCfg.soundAlerts;
      _offlineMode = stored.offlineMode ?? false;
    });
    _syncKeepScreenOn();
    _armAutoDimTimer();
    unawaited(_prefsRepo?.replaceAll(toPersist));
    final active = _activeSession;
    if (active != null && active.reminderEnabled) {
      unawaited(
        _scheduleSessionAlarm(
          active,
          showOngoing: _activeSessionShowOngoing,
        ),
      );
    }
  }

  Future<AlarmScheduleOutcome> _scheduleSessionAlarm(
    ParkingSession session, {
    required bool showOngoing,
    AppLang? lang,
  }) {
    final alarmSvc = ref.read(parkingAlarmServiceProvider);
    final resolvedLang = lang ??
        (mounted
            ? _resolvedLang(context)
            : resolveAppLang(_languagePref));
    final clockSkewMs = ref.read(officialClockServiceProvider).status.skewMs;
    return alarmSvc.scheduleForSession(
      session,
      soundEnabled: _soundAlerts,
      hapticEnabled: _hapticAlerts,
      nowMs: _liveNowMs,
      clockSkewMs: clockSkewMs,
      showOngoing: showOngoing,
      lang: resolvedLang,
      alarmTone: _alarmTone,
      alarmToneUri: _alarmToneUri,
      alarmVolume: _alarmVolume,
      fadeInSeconds: _fadeInSeconds,
      vibrationPattern: _vibrationPattern,
      vibrationOnly: _vibrationOnly,
      pauseMusicOnAlarm: _pauseMusicOnAlarm,
      duringCallBehavior: _duringCallBehavior,
      snoozeMinutes: _snoozeMinutes,
      nightQuietModeEnabled: _nightQuietModeEnabled,
      nightQuietStartHour: _nightQuietStartHour,
      nightQuietEndHour: _nightQuietEndHour,
      ttsEnabled: _ttsAlerts,
      ttsSpeechRate: _ttsSpeechRate,
      ttsVoiceName: _ttsVoiceName,
      ttsAudioDucking: _ttsAudioDucking,
      ttsAudioChannel: _ttsAudioChannel,
      escalatedReminders: _escalatedReminders,
      secondaryLeadMin: _secondaryLeadMin,
      nightBeforeAlertEnabled: _nightBeforeAlertEnabled,
      nightBeforeAlertHour: _nightBeforeAlertHour,
    );
  }

  Future<({double lat, double lng, String label})?>
      _handleSetResidentMibaHere() async {
    final anchor = _searchAnchor;
    final gps = _userLocation;
    final double lat;
    final double lng;
    final String label;
    if (anchor != null) {
      lat = anchor.lat;
      lng = anchor.lng;
      label = anchor.label;
    } else if (gps != null) {
      lat = gps.lat;
      lng = gps.lng;
      label = formatCoordinates(lat, lng, format: _coordinateFormat);
    } else {
      lat = _mapCenter.lat;
      lng = _mapCenter.lng;
      label = formatCoordinates(lat, lng, format: _coordinateFormat);
    }
    if (!isWithinCabaFirestoreBounds(lat, lng)) return null;
    final patch = StoredPreferences(
      residentMibaEnabled: true,
      residentMibaLat: lat,
      residentMibaLng: lng,
      residentMibaLabel: label,
    );
    _handleApplyPreferencesPatch(patch);
    return (lat: lat, lng: lng, label: label);
  }

  void _handleClearResidentMiba() {
    setState(() {
      _residentMibaEnabled = false;
      _residentMibaLat = null;
      _residentMibaLng = null;
      _residentMibaLabel = null;
    });
    unawaited(
      _prefsRepo?.savePatch(
        const StoredPreferences(residentMibaEnabled: false),
        clearResidentMiba: true,
      ),
    );
  }

  Future<void> _handleResetPreferences() async {
    await _prefsRepo?.clear();
    if (!mounted) return;
    ref.read(themeModePrefProvider.notifier).setThemeMode(ThemeModePref.light);
    ref.read(darkModeProvider.notifier).setDarkMode(false);
    ref.read(amoledBlackProvider.notifier).setAmoledBlack(false);
    ref.read(uiScaleProvider.notifier).setUiScale(UiScale.normal);
    ref.read(highContrastProvider.notifier).setHighContrast(false);
    ref
        .read(appLanguagePrefProvider.notifier)
        .setLanguage(AppLanguagePreference.system);
    setState(() {
      _themeMode = ThemeModePref.light;
      _amoledBlack = false;
      _languagePref = AppLanguagePreference.system;
      _unitSystem = UnitSystem.metric;
      _keepScreenOnMode = KeepScreenOnMode.never;
      _autoDimSeconds = 0;
      _preferredNavApp = PreferredNavApp.ask;
      _ttsSpeechRate = 1.0;
      _ttsVoiceName = null;
      _ttsAudioDucking = true;
      _ttsAudioChannel = TtsAudioChannel.navigation;
      _wifiOnlyHeavyDownloads = false;
      _cacheMaxMb = 150;
      _backExitBehavior = BackExitBehavior.doubleTap;
      _uiScale = UiScale.normal;
      _highContrast = false;
      _stayHours = 3;
      _remEnabled = true;
      _remLeadMin = 30;
      _escalatedReminders = false;
      _secondaryLeadMin = 10;
      _nightBeforeAlertEnabled = false;
      _nightBeforeAlertHour = 21;
      _nightQuietModeEnabled = false;
      _nightQuietStartHour = 23;
      _nightQuietEndHour = 7;
      _snoozeMinutes = 10;
      _pauseMusicOnAlarm = true;
      _duringCallBehavior = DuringCallBehavior.vibrateOnly;
      _btCarDisconnectReminder = false;
      _btCarDeviceName = null;
      _promptParkingNotePhoto = false;
      _autoOfferCalendarIcs = false;
      _alertProfile = AlertProfile.medium;
      _alertProfiles = resolveAlertProfiles(null);
      _alarmTone = AlarmTone.defaultTone;
      _alarmToneUri = null;
      _alarmToneLabel = null;
      _alarmVolume = 0.85;
      _fadeInSeconds = 5;
      _vibrationPattern = VibrationPattern.rapidPulses;
      _vibrationOnly = false;
      _ttsAlerts = false;
      _confirmFinishSession = true;
      _vehicleProfile = VehicleProfile.car;
      _applyVehicleProfileToMap = true;
      _preferFreeOverMetered = false;
      _avoidNightCrimeZones = false;
      _weatherRainAlertEnabled = true;
      _weatherRainMinMm = 3;
      _weatherWindAlertEnabled = true;
      _weatherWindMinKmh = 45;
      _blinkayBudgetAlertEnabled = false;
      _blinkayMaxBudgetArs = 3000;
      _residentMibaEnabled = false;
      _residentMibaLat = null;
      _residentMibaLng = null;
      _residentMibaLabel = null;
      _nearbyEnabled = false;
      _nearbyRadiusMeters = 500;
      _nearbyAnchor = NearbyAnchorMode.auto;
      _coordinateFormat = CoordinateFormat.decimal;
      _mapOrientation = MapOrientation.northUp;
      _saveSearchHistory = true;
      _visibleLayerChips = LayerChipKey.values;
      _layerChipOrder = LayerChipKey.values;
      _colorblindFriendly = false;
      _highlightSelected = true;
      _reducedMotion = false;
      _hapticAlerts = true;
      _soundAlerts = true;
      _offlineMode = false;
    });
    _syncKeepScreenOn();
    _armAutoDimTimer();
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
          lang: _resolvedLang(context),
          onStartGoogleLogin: () async {
            final lang = _resolvedLang(context);
            final stateNonce = BaquiaAuthClient.generateAuthStateNonce();
            _pendingAuthState = stateNonce;
            final url = cloud.buildLoginUrl(state: stateNonce, lang: lang);
            await _handleOpenExternalUrl(
              url,
              switch (lang) {
                AppLang.en => 'Google sign-in',
                AppLang.pt => 'login com o Google',
                AppLang.es => 'inicio de sesión Google',
              },
            );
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
          onOpenTerms: _handleOpenTerms,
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
      _votesByReport = <String, ReportVoteSummary>{};
      _reportPickMode = false;
      _pendingAuthAction = null;
      if (_selectedFeature is SelectedReport) {
        _tappedFeatures = const [];
        _selectedFeatureIndex = 0;
        _selectionCardExpanded = false;
      }
      _layers = _layers.copyWith(community: false);
    });
    _showSnack(
      _t3(
        'Sesión cerrada. El mapa offline y tus alarmas siguen activos.',
        'Signed out. Your offline map and alarms remain active.',
        'Sessão encerrada. O mapa offline e seus alarmes continuam ativos.',
      ),
    );
  }

  String _t3(String es, String en, String pt) => switch (_resolvedLang(context)) {
        AppLang.en => en,
        AppLang.pt => pt,
        AppLang.es => es,
      };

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
        _showSnack(
          _t3(
            'Desactivá el Modo sin conexión para actualizar Comunidad.',
            'Turn off Offline Mode to refresh Community reports.',
            'Desative o Modo offline para atualizar os relatos da Comunidade.',
          ),
        );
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
        final n = res.items.length;
        _showSnack(
          _t3(
            '$n reporte${n == 1 ? '' : 's'} de Comunidad cargado${n == 1 ? '' : 's'}.',
            '$n Community report${n == 1 ? '' : 's'} loaded.',
            '$n relato${n == 1 ? '' : 's'} da Comunidade carregado${n == 1 ? '' : 's'}.',
          ),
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
      _showSnack(
        _t3(
          'No se pudieron cargar los reportes de Comunidad.',
          'Could not load Community reports.',
          'Não foi possível carregar os relatos da Comunidade.',
        ),
      );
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
      _showSnack(
        _t3(
          'Desactivá el Modo sin conexión para votar reportes.',
          'Turn off Offline Mode to vote on reports.',
          'Desative o Modo offline para votar nos relatos.',
        ),
      );
      return;
    }
    if (_authSession == null) {
      await _openAccountSheet(
        reason: _t3(
          'Iniciá sesión con Google para votar este reporte comunitario.',
          'Sign in with Google to vote on this community report.',
          'Faça login com o Google para votar neste relato da comunidade.',
        ),
        afterLogin: () => _handleVoteReport(report, vote),
      );
      return;
    }
    if (_authSession!.uid == report.ownerId) {
      _showSnack(
        _t3(
          'No podés votar tu propio reporte.',
          'You cannot vote on your own report.',
          'Você não pode votar no seu próprio relato.',
        ),
      );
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
            ? _t3(
                'Confirmación registrada. ¡Gracias por aportar!',
                'Confirmation saved. Thanks for contributing!',
                'Confirmação registrada. Obrigado por contribuir!',
              )
            : _t3(
                'Reporte marcado como desactualizado.',
                'Report marked as outdated.',
                'Relato marcado como desatualizado.',
              ),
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
      _showSnack(
        _t3(
          'No se pudo registrar tu voto. Intentá nuevamente.',
          'Could not save your vote. Please try again.',
          'Não foi possível registrar seu voto. Tente novamente.',
        ),
      );
    }
  }

  Future<void> _handleDeleteReport(SignReport report) async {
    if (_offlineMode) {
      _showSnack(
        _t3(
          'Desactivá el Modo sin conexión para borrar tu reporte.',
          'Turn off Offline Mode to delete your report.',
          'Desative o Modo offline para excluir seu relato.',
        ),
      );
      return;
    }
    final addr = formatCabaAddress(report.street, report.altura);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t3('Borrar reporte', 'Delete report', 'Excluir relato')),
        content: Text(
          _t3(
            '¿Querés eliminar tu reporte "${report.category.label}" en $addr?',
            'Delete your report "${report.category.label}" at $addr?',
            'Deseja excluir seu relato "${report.category.label}" em $addr?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(_t3('Cancelar', 'Cancel', 'Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(_t3('Borrar', 'Delete', 'Excluir')),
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
      _showSnack(
        _t3(
          'Tu reporte fue eliminado del mapa.',
          'Your report was removed from the map.',
          'Seu relato foi removido do mapa.',
        ),
      );
    } on ParkingCloudException catch (err) {
      if (err.code == 'AUTH_REQUIRED' || err.code == 'AUTH_EXPIRED') {
        _handleAuthExpired(err);
      } else {
        _showSnack(err.message);
      }
    } catch (_) {
      _showSnack(
        _t3(
          'No se pudo eliminar el reporte.',
          'Could not delete the report.',
          'Não foi possível excluir o relato.',
        ),
      );
    }
  }

  Future<void> _handleToggleReportPickMode() async {
    if (_reportPickMode) {
      setState(() => _reportPickMode = false);
      return;
    }
    if (_offlineMode) {
      _showSnack(
        _t3(
          'Desactivá el Modo sin conexión para reportar un cartel.',
          'Turn off Offline Mode to report a street sign.',
          'Desative o Modo offline para relatar uma placa.',
        ),
      );
      return;
    }
    if (_authSession == null) {
      await _openAccountSheet(
        reason: _t3(
          'Iniciá sesión con Google (1 toque) para publicar un reporte de cartel en la Comunidad.',
          'Sign in with Google (1 tap) to post a street sign report to the Community.',
          'Faça login com o Google (1 toque) para publicar um relato de placa na Comunidade.',
        ),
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
      _showSnack(
        _t3(
          'Elegí un punto dentro de la Ciudad de Buenos Aires (CABA).',
          'Choose a point inside the City of Buenos Aires (CABA).',
          'Escolha um ponto dentro da Cidade de Buenos Aires (CABA).',
        ),
      );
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
        lang: _resolvedLang(context),
        coordinateFormat: _coordinateFormat,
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
            final lang = _resolvedLang(context);
            final addr = formatCabaAddress(created.street, created.altura);
            _showSnack(
              switch (lang) {
                AppLang.en => 'Report published: ${created.category.label} at $addr.',
                AppLang.pt => 'Relato publicado: ${created.category.label} em $addr.',
                AppLang.es => 'Reporte publicado: ${created.category.label} en $addr.',
              },
            );
            return null;
          } on ParkingCloudException catch (err) {
            if (err.code == 'AUTH_REQUIRED' || err.code == 'AUTH_EXPIRED') {
              if (mounted) setState(() => _authSession = null);
            }
            return err.message;
          } catch (_) {
            return switch (_resolvedLang(context)) {
              AppLang.en => 'Could not publish report. Check your connection and try again.',
              AppLang.pt => 'Erro ao publicar o relato. Verifique sua conexão e tente novamente.',
              AppLang.es => 'Error al publicar el reporte. Revisá tu conexión e intentá nuevamente.',
            };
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
            _showSnack(
              _t3(
                'Tu estacionamiento ya está sincronizado con la nube.',
                'Your parked spot is already synced with the cloud.',
                'Seu estacionamento já está sincronizado com a nuvem.',
              ),
            );
          }
        case SessionMergeAction.uploadLocal:
          final local = decision.session!;
          if (!isWithinCabaFirestoreBounds(local.lat, local.lng)) {
            if (!silent) {
              _showSnack(
                _t3(
                  'Tu ubicación local está fuera de CABA; se mantiene solo local.',
                  'Your local spot is outside CABA; kept locally only.',
                  'Sua localização está fora de CABA; mantida apenas localmente.',
                ),
              );
            }
            return;
          }
          final synced = await cloud.saveParkingSessionToCloud(
            local,
            existingRemoteIds: decision.staleRemoteIds,
          );
          await _sessionRepo?.saveActiveSession(synced);
          // Re-anchor native alarm payload with the cloud sessionId so notification "Ya salí" matches.
          await _scheduleSessionAlarm(
            synced,
            showOngoing: _activeSessionShowOngoing,
          );
          if (!mounted) return;
          setState(() => _activeSession = synced);
          if (!silent) {
            _showSnack(
              _t3(
                'Sesión local sincronizada con la nube.',
                'Local parking session synced to the cloud.',
                'Sessão local sincronizada com a nuvem.',
              ),
            );
          }
        case SessionMergeAction.adoptRemote:
          final remote = decision.session!;
          await _sessionRepo?.saveActiveSession(remote);
          await _scheduleSessionAlarm(
            remote,
            showOngoing: _activeSessionShowOngoing,
          );
          if (!mounted) return;
          setState(() => _activeSession = remote);
          if (!silent) {
            final addr = formatCabaAddress(remote.street, remote.altura);
            _showSnack(
              _t3(
                'Auto recuperado desde la nube: $addr.',
                'Parked car restored from cloud: $addr.',
                'Carro recuperado da nuvem: $addr.',
              ),
            );
          }
        case SessionMergeAction.clearLocal:
          await alarmSvc.cancelAlarm();
          await _sessionRepo?.clearActiveSession();
          if (!mounted) return;
          setState(() => _activeSession = null);
          if (!silent) {
            _showSnack(
              _t3(
                'Sesión sincronizada (finalizada en otro dispositivo).',
                'Session synced (finished on another device).',
                'Sessão sincronizada (encerrada em outro dispositivo).',
              ),
            );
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
        _showSnack(
          _t3(
            'No se pudo sincronizar la sesión en la nube.',
            'Could not sync parking session to the cloud.',
            'Não foi possível sincronizar a sessão na nuvem.',
          ),
        );
      }
    }
  }

  Future<void> _handleSyncActiveSessionToCloud() async {
    if (_activeSession == null) return;
    if (_offlineMode) {
      _showSnack(
        _t3(
          'Desactivá el Modo sin conexión para guardar en la nube.',
          'Turn off Offline Mode to save to the cloud.',
          'Desative o Modo offline para salvar na nuvem.',
        ),
      );
      return;
    }
    if (_authSession == null) {
      await _openAccountSheet(
        reason: _t3(
          'Iniciá sesión con Google (1 toque) para guardar tu estacionamiento en la nube.',
          'Sign in with Google (1 tap) to back up your parked spot to the cloud.',
          'Faça login com o Google (1 toque) para salvar seu estacionamento na nuvem.',
        ),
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
      _showSnack(
        _t3(
          'No se pudo abrir $label. Enlace copiado al portapapeles.',
          'Could not open $label. Link copied to clipboard.',
          'Não foi possível abrir $label. Link copiado para a área de transferência.',
        ),
      );
    }
  }

  void _handleOpenPrivacyPolicy() {
    final url = ref.read(parkingCloudServiceProvider).buildPrivacyPolicyUrl();
    final label = _t3('Política de Privacidad', 'Privacy Policy', 'Política de Privacidade');
    unawaited(_handleOpenExternalUrl(url, label));
  }

  void _handleOpenTerms() {
    final url = ref.read(parkingCloudServiceProvider).buildTermsUrl();
    final label = _t3(
      'Términos y Exención Legal',
      'Terms & Legal Disclaimer',
      'Termos e Isenção Legal',
    );
    unawaited(_handleOpenExternalUrl(url, label));
  }

  void _acceptLegalDisclaimer() {
    if (!_legalDisclaimerAccepted) {
      setState(() => _legalDisclaimerAccepted = true);
    }
    unawaited(_prefsRepo?.setLegalDisclaimerAccepted(true));
  }

  bool _legalDialogOpen = false;

  Future<void> _showLegalDisclaimerDialog({bool mandatory = false}) async {
    if (_legalDialogOpen || !mounted) return;
    _legalDialogOpen = true;
    final tr = ParkingStrings(_resolvedLang(context));
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: !mandatory,
        builder: (_) => _LegalScrollwrapDialog(
          mandatory: mandatory,
          title: tr.s('legalNoticeTitle'),
          body: tr.s('legalNoticeBody'),
          scrollHint: tr.s('legalScrollHint'),
          checkboxLabel: tr.s('legalCheckboxLabel'),
          continueLabel: tr.s('legalContinueBtn'),
          closeLabel: tr.s('close'),
          privacyLabel: tr.s('privacyPolicyBtn'),
          termsLabel: tr.s('termsBtn'),
          onOpenPrivacy: _handleOpenPrivacyPolicy,
          onOpenTerms: _handleOpenTerms,
          onAccepted: _acceptLegalDisclaimer,
        ),
      );
    } finally {
      _legalDialogOpen = false;
    }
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
      label = _t3('Mi ubicación GPS', 'My GPS location', 'Minha localização GPS');
    } else {
      target = _mapCenter;
      label = _t3('Centro del mapa', 'Map center', 'Centro do mapa');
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
      _showSnack(
        _t3(
          'Desactivá el Modo sin conexión para reportar un cartel.',
          'Turn off Offline Mode to report a street sign.',
          'Desative o Modo offline para relatar uma placa.',
        ),
      );
      return;
    }
    if (_authSession == null) {
      await _openAccountSheet(
        reason: _t3(
          'Iniciá sesión con Google (1 toque) para publicar un reporte de cartel en la Comunidad.',
          'Sign in with Google (1 tap) to post a street sign report to the Community.',
          'Faça login com o Google (1 toque) para publicar um relato de placa na Comunidade.',
        ),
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
          ? _t3(
              'Clave admin local eliminada.',
              'Local admin key cleared.',
              'Chave admin local removida.',
            )
          : _t3(
              'Clave admin guardada localmente para esta sesión.',
              'Admin key saved locally for this session.',
              'Chave admin salva localmente para esta sessão.',
            ),
    );
  }

  Future<MapillaryValidationResult> _handleValidateReportMapillary(
    SignReport report, {
    required bool bypassCache,
    String? adminApiKey,
  }) async {
    if (_offlineMode) {
      throw ParkingCloudException(
        'OFFLINE',
        _t3(
          'Desactivá el Modo sin conexión para validar con Mapillary.',
          'Turn off Offline Mode to validate with Mapillary.',
          'Desative o Modo offline para validar com o Mapillary.',
        ),
      );
    }
    if (!(_authSession?.isAdmin ?? false)) {
      throw ParkingCloudException(
        'FORBIDDEN',
        _t3(
          'Acceso restringido a administradores.',
          'Access restricted to administrators.',
          'Acesso restrito a administradores.',
        ),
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
      _showSnack(
        _t3(
          'Desactivá el Modo sin conexión para moderar reportes.',
          'Turn off Offline Mode to moderate reports.',
          'Desative o Modo offline para moderar relatos.',
        ),
      );
      return;
    }
    if (!(_authSession?.isAdmin ?? false)) {
      _showSnack(
        _t3(
          'Acceso restringido a administradores.',
          'Access restricted to administrators.',
          'Acesso restrito a administradores.',
        ),
      );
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
      _showSnack(
        _t3(
          'Reporte quitado tras moderación (Admin).',
          'Report removed by admin moderation.',
          'Relato removido após moderação (Admin).',
        ),
      );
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
        ? _t3(
            'Dirección "$normalizedAddr" copiada. ',
            'Address "$normalizedAddr" copied. ',
            'Endereço "$normalizedAddr" copiado. ',
          )
        : '';
    switch (result) {
      case BlinkayLaunchResult.app:
        _showSnack(
          '$addrInfo${_t3('Abriendo app Blinkay…', 'Opening Blinkay app…', 'Abrindo app Blinkay…')}',
        );
      case BlinkayLaunchResult.web:
        _showSnack(
          '$addrInfo${_t3('Abriendo Blinkay Web…', 'Opening Blinkay Web…', 'Abrindo Blinkay Web…')}',
        );
      case BlinkayLaunchResult.store:
        _showSnack(
          '$addrInfo${_t3('Abriendo Blinkay en Google Play…', 'Opening Blinkay on Google Play…', 'Abrindo Blinkay no Google Play…')}',
        );
      case BlinkayLaunchResult.failed:
        _showSnack(
          '$addrInfo${_t3('Abrí Blinkay manualmente (webapp.blinkay.app).', 'Open Blinkay manually (webapp.blinkay.app).', 'Abra o Blinkay manualmente (webapp.blinkay.app).')}',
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
        contextAlerts: vereda.contextAlerts,
        hasBusStop: vereda.props.bus > 0,
        hasCajon: vereda.props.caj > 0,
        hasMapillaryConflict: vereda.props.mcnf == 2,
        source: ParkHereSource.selectedCurb,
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
        source: ParkHereSource.selectedPoint,
      );
    } else {
      final hasGps = _userLocation != null;
      final pos = _userLocation ?? _mapCenter;
      draft = ParkHereDraft(
        lat: pos.lat,
        lng: pos.lng,
        street: hasGps ? 'Mi ubicación GPS' : 'Punto del mapa',
        altura: '',
        lado: '',
        barrio: 'CABA',
        rule: RuleCode.permitted24h,
        tarifa: TarifaType.none,
        source: hasGps ? ParkHereSource.gpsLocation : ParkHereSource.mapCenter,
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
        existingSession: _activeSession,
        promptNote: _promptParkingNotePhoto,
        lang: _resolvedLang(context),
        coordinateFormat: _coordinateFormat,
      ),
    );

    if (submission == null || !mounted) return;
    final lang = _resolvedLang(context);
    final tr = ParkingStrings(lang);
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
    final outcome = await _scheduleSessionAlarm(
      session,
      showOngoing: submission.showOngoingNotification,
      lang: lang,
    );

    if (!mounted) return;
    setState(() {
      _activeSession = session;
      _activeSessionShowOngoing = submission.showOngoingNotification;
      _stayHours = session.stayHours.round().clamp(1, 24);
      _remEnabled = session.reminderEnabled;
      _remLeadMin = session.reminderLeadMin;
    });
    _syncKeepScreenOn();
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
        await _scheduleSessionAlarm(
          synced,
          showOngoing: submission.showOngoingNotification,
          lang: lang,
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
    final cloudSuffix = syncedToCloud ? tr.s('syncedCloudSuffix') : '';
    if (outcome.scheduled && outcome.triggerAtMs != null) {
      final modeTag = outcome.exact ? tr.s('exactModeTag') : tr.s('approxModeTag');
      final msg = tr.s('carSavedWithAlarm', {
        'label': label,
        'cloud': cloudSuffix,
        'mode': modeTag,
        'time': fmtArtHM(outcome.triggerAtMs!),
      });
      if (_autoOfferCalendarIcs) {
        final targetMs = outcome.eventAtMs ??
            (session.nextChangeMs > 0
                ? session.nextChangeMs
                : (session.effectiveStayEndMs > 0
                    ? session.effectiveStayEndMs
                    : outcome.triggerAtMs!));
        final icsContent = buildParkingReminderIcs(
          street: session.street,
          altura: session.altura,
          barrio: session.barrio,
          targetMs: targetMs,
          leadMin: session.reminderLeadMin,
          isMetered: session.rule == RuleCode.meteredSimple ||
              session.rule == RuleCode.meteredProgressive,
          blinkayAddress: session.blinkayAddress,
          lang: lang.code,
        );
        final icsFileName = switch (lang) {
          AppLang.en => 'parking-reminder-caba.ics',
          AppLang.pt => 'lembrete-estacionamento-caba.ics',
          AppLang.es => 'recordatorio-estacionamiento-caba.ics',
        };
        final actionLabel = switch (lang) {
          AppLang.en => 'Save .ics',
          AppLang.pt => 'Salvar .ics',
          AppLang.es => 'Guardar .ics',
        };
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(msg),
              duration: const Duration(seconds: 6),
              behavior: SnackBarBehavior.floating,
              action: SnackBarAction(
                label: actionLabel,
                onPressed: () {
                  unawaited(
                    BaquiaAndroidEngine().saveJsonDocument(
                      fileName: icsFileName,
                      content: icsContent,
                      mimeType: 'text/calendar',
                    ),
                  );
                },
              ),
            ),
          );
      } else {
        _showSnack(msg, duration: const Duration(seconds: 4));
      }
    } else {
      _showSnack(
        tr.s('carSavedOnly', {'label': label, 'cloud': cloudSuffix}),
      );
    }
  }

  Future<void> _openEditActiveSessionFlow() async {
    final current = _activeSession;
    if (current == null) return;
    final draft = ParkHereDraft(
      lat: current.lat,
      lng: current.lng,
      street: current.street,
      altura: current.altura,
      lado: current.lado,
      barrio: current.barrio,
      rule: current.rule,
      tarifa: current.tarifa,
      source: ParkHereSource.activeSession,
    );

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
        startMs: current.parkedAtMs,
        liveNowMs: _liveNowMs,
        initialStayHours: current.stayHours.round().clamp(1, 24),
        initialReminderEnabled: current.reminderEnabled,
        initialReminderLeadMin: current.reminderLeadMin,
        holidays: _holidays,
        existingSession: current,
        editingSession: current,
        initialShowOngoing: _activeSessionShowOngoing,
        lang: _resolvedLang(context),
        coordinateFormat: _coordinateFormat,
      ),
    );

    if (submission == null || !mounted) return;
    final lang = _resolvedLang(context);
    final tr = ParkingStrings(lang);
    final previousSessionId = current.id;
    var session = submission.session;
    final alarmSvc = ref.read(parkingAlarmServiceProvider);

    if (session.reminderEnabled || submission.showOngoingNotification) {
      final hasNotif = await alarmSvc.hasNotificationPermission();
      if (!hasNotif) {
        await alarmSvc.requestNotificationPermission();
      }
    }

    await _sessionRepo?.saveActiveSession(session);
    final outcome = await _scheduleSessionAlarm(
      session,
      showOngoing: submission.showOngoingNotification,
      lang: lang,
    );

    if (!mounted) return;
    setState(() {
      _activeSession = session;
      _activeSessionShowOngoing = submission.showOngoingNotification;
      _stayHours = session.stayHours.round().clamp(1, 24);
      _remEnabled = session.reminderEnabled;
      _remLeadMin = session.reminderLeadMin;
    });
    _syncKeepScreenOn();
    unawaited(
      _prefsRepo?.savePatch(
        StoredPreferences(
          stayHours: _stayHours,
          remEnabled: _remEnabled,
          remLeadMin: _remLeadMin,
        ),
      ),
    );

    if (_authSession != null &&
        !_offlineMode &&
        isWithinCabaFirestoreBounds(session.lat, session.lng)) {
      try {
        final cloud = ref.read(parkingCloudServiceProvider);
        final synced = await cloud.saveParkingSessionToCloud(
          session,
          existingRemoteIds: <String>[previousSessionId],
        );
        session = synced;
        await _sessionRepo?.saveActiveSession(synced);
        await _scheduleSessionAlarm(
          synced,
          showOngoing: submission.showOngoingNotification,
          lang: lang,
        );
        if (mounted) {
          setState(() => _activeSession = synced);
        }
      } catch (_) {
        // Keep local edited session & native alarm intact if cloud is unreachable.
      }
    }

    if (!mounted) return;
    if (outcome.scheduled && outcome.triggerAtMs != null) {
      final modeTag =
          outcome.exact ? tr.s('exactModeTag') : tr.s('approxModeTag');
      _showSnack(
        tr.s('alarmUpdatedToast', {
          'mode': modeTag,
          'time': fmtArtHM(outcome.triggerAtMs!),
        }),
        duration: const Duration(seconds: 4),
      );
    } else if (!session.reminderEnabled) {
      _showSnack(tr.s('alarmDisabledToast'));
    } else {
      final addr = formatCabaAddress(session.street, session.altura);
      _showSnack(
        tr.s('carSavedOnly', {
          'label': addr.isNotEmpty ? addr : session.street,
          'cloud': '',
        }),
      );
    }
  }

  Future<void> _handleFinishActiveSession() async {
    final lang = _resolvedLang(context);
    final tr = ParkingStrings(lang);
    if (_confirmFinishSession) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr.s('finishSessionConfirmTitle')),
          content: Text(tr.s('finishSessionConfirmBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr.s('cancel')),
            ),
            FilledButton(
              key: const ValueKey('confirm-finish-session-btn'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr.s('iLeftBtn')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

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
    setState(() {
      _activeSession = null;
      if (_activeRoute?.isToParkedCar ?? false) {
        _activeRoute = null;
      }
    });
    _syncKeepScreenOn();
    _showSnack(tr.s('sessionFinishedToast'));
  }

  void _openTimeControlSheet(bool darkMode) {
    final clock = ref.read(officialClockServiceProvider);
    final lang = _resolvedLang(context);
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
        lang: lang,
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
    final cloud = ref.read(parkingCloudServiceProvider);
    final lang = _resolvedLang(context);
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
          authSessionListenable: _authSessionNotifier,
          onOpenAccount: () => _openAccountSheet(),
          isFullscreen: _isFullscreen,
          onToggleFullscreen: _toggleFullscreen,
          onOpenPrivacyPolicy: _handleOpenPrivacyPolicy,
          onOpenTerms: _handleOpenTerms,
          onSetResidentMibaHere: _handleSetResidentMibaHere,
          onClearResidentMiba: _handleClearResidentMiba,
          onBackupPreferencesToCloud: (json) =>
              cloud.savePreferencesBackupToCloud(json),
          onRestorePreferencesFromCloud: () async {
            final backup = await cloud.loadPreferencesBackupFromCloud();
            if (backup == null) return null;
            return parseImportedPreferencesEnvelope(backup.preferencesJson);
          },
          searchHistoryCount: _searchHistory.length,
          onClearSearchHistory: _handleClearSearchHistory,
          cacheSizeLabel: _cacheSizeLabel,
          onClearTempCache: _handleClearTempCache,
          onOpenExternalUrl: _handleOpenExternalUrl,
          lang: lang,
          onApplyPatch: _handleApplyPreferencesPatch,
          onImportAll: _handleApplyPreferencesPatch,
          onImportEnvelope: _handleImportPreferencesEnvelope,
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
    final lang = _resolvedLang(context);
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
              lang: lang,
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

  Widget _buildMap(
    bool darkMode,
    ParkingRegimeSnapshot regime,
    EdgeInsets mapPadding,
  ) {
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
      mapPadding: mapPadding,
      userLocation: _userLocation,
      searchAnchor: _searchAnchor?.lngLat,
      nearbyCenter: _effectiveNearbyCenter,
      nearbyRadiusMeters: _nearbyEnabled ? _nearbyRadiusMeters : null,
      residentMibaCenter: _residentMibaCenter,
      mapOrientation: _mapOrientation,
      activeSession: _activeSession,
      activeRoute: _activeRoute,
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

  bool _dismissOverlaysBeforeExit() {
    if (_activeRoute != null) {
      _clearActiveRoute();
      return true;
    }
    if (_selectedFeature != null) {
      _handleSelectFeatures(const []);
      return true;
    }
    if (_isFullscreen) {
      _toggleFullscreen();
      return true;
    }
    if (_reportPickMode) {
      setState(() => _reportPickMode = false);
      return true;
    }
    return false;
  }

  BaquiaBackExitBehavior get _kitBackExitBehavior => switch (_backExitBehavior) {
        BackExitBehavior.instant => BaquiaBackExitBehavior.immediate,
        BackExitBehavior.confirmDialog => BaquiaBackExitBehavior.confirmDialog,
        BackExitBehavior.doubleTap => BaquiaBackExitBehavior.doubleTap,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final darkMode = ref.watch(darkModeProvider);
    final lang = _resolvedLang(context);
    final tr = ParkingStrings(lang);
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
                  tr.s('mapInitError'),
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
    final mibaDistance = selectedFeat != null
        ? _residentMibaDistanceTo(selectedFeat.lngLat)
        : null;

    final mqPadding = MediaQuery.paddingOf(context);
    final bottomNavInset = _isFullscreen ? 0.0 : mqPadding.bottom;
    final double bottomOverlayPad;
    if (_selectionCardExpanded) {
      bottomOverlayPad = 320;
    } else if (selectedFeat != null && _activeSession != null) {
      bottomOverlayPad = 240;
    } else if (selectedFeat != null) {
      bottomOverlayPad = 190;
    } else if (_activeSession != null && !_isFullscreen) {
      bottomOverlayPad = 115;
    } else {
      bottomOverlayPad = 28;
    }
    final mapPadding = EdgeInsets.only(
      top: _isFullscreen ? 0 : (mqPadding.top + 148),
      bottom: bottomOverlayPad,
    );
    final navBarBg = darkMode
        ? (_amoledBlack ? Colors.black : const Color(0xFF0F172A))
        : const Color(0xFFF8FAFC);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness:
            darkMode ? Brightness.light : Brightness.dark,
        statusBarBrightness: darkMode ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: navBarBg,
        systemNavigationBarIconBrightness:
            darkMode ? Brightness.light : Brightness.dark,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
      child: BaquiaBackExitGuard(
        behavior: _kitBackExitBehavior,
        dismissOverlaysFirst: true,
        onDismissOverlayFirst: _dismissOverlaysBeforeExit,
        pressAgainMessage: tr.s('backExitToast'),
        dialogTitle: tr.s('backExitConfirmTitle'),
        dialogBody: tr.s('backExitConfirmBody'),
        cancelLabel: BaquiaSharedStrings.forCode(lang.code).cancelAction,
        confirmLabel: tr.s('exit'),
        child: Scaffold(
          backgroundColor: navBarBg,
          body: BaquiaOledAutoDimOverlay(
            autoDimSeconds: _autoDimSeconds,
            enabled: _autoDimSeconds > 0,
            dimOpacity: 0.54,
            child: Stack(
              children: [
              if (_pmtilesUrl == null)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(
                        tr.s('preparingOfflineMap'),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                )
              else
                Positioned(
                  key: const ValueKey('map-viewport-container'),
                  top: 0,
                  left: 0,
                  right: 0,
                  bottom: bottomNavInset,
                  child: _buildMap(darkMode, regime, mapPadding),
                ),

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
                                  lang: lang,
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
                                  ? tr.s('accountTooltipSignedIn', {
                                      'name': _authSession!.bestDisplayName,
                                    })
                                  : tr.s('accountTooltipAnon'),
                              isDark: darkMode,
                              highlighted: _authSession != null,
                              loading: _loadingReports,
                              onPressed: () => _openAccountSheet(),
                            ),
                            const SizedBox(width: 4),
                            _RoundMapButton(
                              icon: Icons.legend_toggle_rounded,
                              tooltip: tr.s('legendTooltip'),
                              isDark: darkMode,
                              onPressed: () =>
                                  _openLegendSheet(darkMode, regime),
                            ),
                            const SizedBox(width: 4),
                            _RoundMapButton(
                              icon: Icons.settings_rounded,
                              tooltip: tr.s('settingsTooltip'),
                              isDark: darkMode,
                              highlighted: _nearbyEnabled ||
                                  _offlineMode ||
                                  _residentMibaEnabled,
                              onPressed: () => _openSettingsScreen(darkMode),
                            ),
                            const SizedBox(width: 4),
                            _RoundMapButton(
                              icon: darkMode
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_rounded,
                              tooltip: darkMode
                                  ? tr.s('themeToLight')
                                  : tr.s('themeToDark'),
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
                          searchHistory:
                              _saveSearchHistory ? _searchHistory : const [],
                          onSelectHistory: _handleSelectHistory,
                          onClearHistory: _handleClearSearchHistory,
                          lang: lang,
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
                        visibleChips: _orderedVisibleChips,
                        lang: lang,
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
                                      tr.s('reportPickBanner'),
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
                                      tr.s('cancel'),
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: const Color(0xFFFEF08A),
                                        fontWeight: FontWeight.w800,
                                        decoration: TextDecoration.underline,
                                        decorationColor:
                                            const Color(0xFFFEF08A),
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
                                            ? tr.s('clockSkewBanner')
                                            : tr.s('simulatedTimeBanner', {
                                                'when': fmtArtShort(
                                                  startMs,
                                                  referenceMs: _liveNowMs,
                                                  lang: lang.code,
                                                ),
                                                'hours': _stayHours,
                                              }),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (_isCustomTime) ...[
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: () => setState(
                                          () => _isCustomTime = false,
                                        ),
                                        child: Text(
                                          tr.s('live'),
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            color: const Color(0xFFFEF08A),
                                            fontWeight: FontWeight.w800,
                                            decoration:
                                                TextDecoration.underline,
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
                      if (!_dismissedEnvAlert)
                        ..._buildCabaEnvAlertBanner(theme, lang),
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
                                tr.s('fullscreenExit'),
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

            // Bottom area: right-hand controls (Fullscreen / Street Inspect / Report / Park Here / Compass / CABA / GPS),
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
                        child: BaquiaRightActionRail(
                          key: const ValueKey('map-right-controls'),
                          spacing: 8,
                          buttonSize: 44,
                          rightPadding: 12,
                          extraBottomPadding: 10,
                          actions: <BaquiaRailAction>[
                            if (!_isFullscreen) ...[
                              BaquiaRailAction(
                                key: const ValueKey('fullscreen-toggle-btn'),
                                icon: Icons.fullscreen_rounded,
                                tooltip: tr.s('fullscreenEnter'),
                                onPressed: _toggleFullscreen,
                              ),
                              BaquiaRailAction(
                                key: const ValueKey('inspect-street-btn'),
                                icon: Icons.streetview_rounded,
                                tooltip: tr.s('inspectStreetBtn'),
                                active: selectedFeat is SelectedPoint,
                                onPressed: _handleInspectCurrentPoint,
                              ),
                              BaquiaRailAction(
                                key: const ValueKey('report-sign-btn'),
                                icon: _reportPickMode
                                    ? Icons.close_rounded
                                    : Icons.flag_rounded,
                                tooltip: _reportPickMode
                                    ? tr.s('reportSignCancel')
                                    : tr.s('reportSignTooltip'),
                                active: _reportPickMode,
                                onPressed: _handleToggleReportPickMode,
                              ),
                              if (_activeSession == null)
                                BaquiaRailAction(
                                  icon: Icons.directions_car_filled_rounded,
                                  tooltip: tr.s('parkHere'),
                                  active: true,
                                  onPressed: () => _openParkHereFlow(
                                    vereda: selectedFeat is SelectedVereda
                                        ? selectedFeat
                                        : null,
                                    point: selectedFeat is SelectedPoint
                                        ? selectedFeat
                                        : null,
                                  ),
                                ),
                            ],
                            if (_mapOrientation == MapOrientation.headingUp)
                              BaquiaRailAction(
                                key: const ValueKey('map-north-reset-btn'),
                                icon: Icons.explore_rounded,
                                tooltip: tr.s('mapNorthReset'),
                                active: true,
                                onPressed: () => _mapHandle?.resetNorth(),
                              ),
                            BaquiaRailAction(
                              icon: Icons.location_city_rounded,
                              tooltip: tr.s('centerCaba'),
                              onPressed: () {
                                _mapHandle?.flyTo(
                                  defaultCabaView.lng,
                                  defaultCabaView.lat,
                                  zoom: defaultCabaView.zoom,
                                );
                              },
                            ),
                            BaquiaRailAction(
                              icon: _locating
                                  ? Icons.hourglass_top_rounded
                                  : Icons.my_location_rounded,
                              tooltip: tr.s('centerGps'),
                              active: _userLocation != null,
                              onPressed: _locating ? null : _handleCenterOnGps,
                            ),
                          ],
                        ),
                      ),
                    if (_activeRoute != null &&
                        !_selectionCardExpanded &&
                        !_isFullscreen)
                      ActiveRouteBanner(
                        route: _activeRoute!,
                        loading: _routeLoading,
                        preferredNavApp: _preferredNavApp,
                        unitSystem: _unitSystem,
                        lang: lang,
                        onOpenExternalNav: _handleOpenExternalUrl,
                        onChangeMode: (nextMode) {
                          final cur = _activeRoute;
                          if (cur == null) return;
                          unawaited(
                            _calculateRouteTo(
                              destination: cur.destination,
                              label: cur.destinationLabel,
                              mode: nextMode,
                              isToParkedCar: cur.isToParkedCar,
                            ),
                          );
                        },
                        onClose: _clearActiveRoute,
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
                        compact: selectedFeat != null,
                        lang: lang,
                        coordinateFormat: _coordinateFormat,
                        onCenterOnCar: () {
                          final s = _activeSession!;
                          _mapHandle?.flyTo(s.lng, s.lat, zoom: 17.0);
                        },
                        onEditSession: _openEditActiveSessionFlow,
                        onNavigateWalking: () {
                          final s = _activeSession!;
                          final addr = formatCabaAddress(s.street, s.altura);
                          final label = addr.isNotEmpty
                              ? addr
                              : tr.s('parkedCarLabel');
                          unawaited(
                            _calculateRouteTo(
                              destination: LngLat(s.lng, s.lat),
                              label: label,
                              mode: ParkingRouteMode.walking,
                              isToParkedCar: true,
                            ),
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
                        lang: lang,
                        coordinateFormat: _coordinateFormat,
                        vehicleProfile: _vehicleProfile,
                        applyVehicleProfileToMap: _applyVehicleProfileToMap,
                        preferFreeOverMetered: _preferFreeOverMetered,
                        avoidNightCrimeZones: _avoidNightCrimeZones,
                        blinkayBudgetAlertEnabled: _blinkayBudgetAlertEnabled,
                        blinkayMaxBudgetArs: _blinkayMaxBudgetArs,
                        preferredNavApp: _preferredNavApp,
                        residentMibaDistanceMeters: mibaDistance,
                        onCalculateRoute: (target, label) {
                          unawaited(
                            _calculateRouteTo(
                              destination: target,
                              label: label,
                              mode: ParkingRouteMode.driving,
                            ),
                          );
                        },
                        routeLoading: _routeLoading,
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
                        onParkHere: (vereda) =>
                            _openParkHereFlow(vereda: vereda),
                        onParkAtPoint: (point) =>
                            _openParkHereFlow(point: point),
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
                        onValidateReportMapillary:
                            _handleValidateReportMapillary,
                        onAdminDeleteReport: _handleAdminDeleteReport,
                        onClose: () => _handleSelectFeatures(const []),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                        child: InkWell(
                          key: const ValueKey('map-attribution-legal-btn'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: _showLegalDisclaimerDialog,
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
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    tr.s('mapAttribution'),
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                Text(
                                  ' · ${tr.s('legalNoticeLinkShort')}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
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
        ),
      ),
    ),
    );
  }
  List<Widget> _buildCabaEnvAlertBanner(ThemeData theme, AppLang lang) {
    final clima = _climaSnapshot;
    final parts = <String>[];
    if (clima != null && _weatherRainAlertEnabled) {
      final peakRain = math.max(clima.rainMm, clima.maxRain6h);
      if (peakRain >= _weatherRainMinMm || clima.stormActive) {
        parts.add(
          switch (lang) {
            AppLang.en => 'Rain ${peakRain.toStringAsFixed(1)} mm',
            AppLang.pt => 'Chuva ${peakRain.toStringAsFixed(1)} mm',
            AppLang.es => 'Lluvia ${peakRain.toStringAsFixed(1)} mm',
          },
        );
      }
    }
    if (clima != null && _weatherWindAlertEnabled) {
      final peakWind = math.max(clima.windKmh, clima.gustKmh);
      if (peakWind >= _weatherWindMinKmh) {
        parts.add(
          switch (lang) {
            AppLang.en => 'Wind gusts $peakWind km/h',
            AppLang.pt => 'Rajadas $peakWind km/h',
            AppLang.es => 'Ráfagas $peakWind km/h',
          },
        );
      }
    }
    if (_layers.cortesTransito && _liveCortesCount > 0) {
      parts.add(
        switch (lang) {
          AppLang.en => '$_liveCortesCount live CABA closures',
          AppLang.pt => '$_liveCortesCount bloqueios ativos CABA',
          AppLang.es => '$_liveCortesCount cortes activos CABA',
        },
      );
    }
    if (parts.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Material(
            elevation: 2,
            color: const Color(0xEE9A3412),
            shape: const StadiumBorder(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.thunderstorm_rounded,
                    size: 13,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      parts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => setState(() => _dismissedEnvAlert = true),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ];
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
    this.lang = AppLang.es,
  });

  final int startMs;
  final int stayHours;
  final bool isCustomTime;
  final bool offlineMode;
  final bool isDark;
  final VoidCallback onTap;
  final AppLang lang;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = ParkingStrings(lang);
    return Tooltip(
      message: tr.s('timeControlTooltip'),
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
                        tr.s('appName'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        '${fmtArtDayTag(startMs, lang: lang.code)} ${fmtArtHM(startMs)} · ${stayHours}h',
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

class _LegalScrollwrapDialog extends StatefulWidget {
  const _LegalScrollwrapDialog({
    required this.mandatory,
    required this.title,
    required this.body,
    required this.scrollHint,
    required this.checkboxLabel,
    required this.continueLabel,
    required this.closeLabel,
    required this.privacyLabel,
    required this.termsLabel,
    required this.onOpenPrivacy,
    required this.onOpenTerms,
    required this.onAccepted,
  });

  final bool mandatory;
  final String title;
  final String body;
  final String scrollHint;
  final String checkboxLabel;
  final String continueLabel;
  final String closeLabel;
  final String privacyLabel;
  final String termsLabel;
  final VoidCallback onOpenPrivacy;
  final VoidCallback onOpenTerms;
  final VoidCallback onAccepted;

  @override
  State<_LegalScrollwrapDialog> createState() => _LegalScrollwrapDialogState();
}

class _LegalScrollwrapDialogState extends State<_LegalScrollwrapDialog> {
  final ScrollController _scrollCtrl = ScrollController();
  late bool _reachedEnd;
  late bool _checked;

  @override
  void initState() {
    super.initState();
    _reachedEnd = !widget.mandatory;
    _checked = !widget.mandatory;
    if (widget.mandatory) {
      _scrollCtrl.addListener(_checkScrollPosition);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkScrollPosition();
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_checkScrollPosition);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _checkScrollPosition() {
    if (!widget.mandatory || _reachedEnd || !_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.maxScrollExtent <= 4 || pos.pixels >= pos.maxScrollExtent - 12) {
      if (mounted) {
        setState(() => _reachedEnd = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canContinue = !widget.mandatory || (_reachedEnd && _checked);
    final screenH = MediaQuery.sizeOf(context).height;
    final maxBoxHeight =
        (screenH * (widget.mandatory ? 0.28 : 0.42)).clamp(110.0, widget.mandatory ? 210.0 : 320.0);

    return PopScope(
      canPop: !widget.mandatory,
      child: AlertDialog(
        key: const ValueKey('legal-clickwrap-dialog'),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        title: Row(
          children: [
            const Icon(Icons.gavel_rounded, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.title,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxBoxHeight),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                      ),
                      color: theme.colorScheme.surfaceContainerLowest,
                    ),
                    child: NotificationListener<ScrollMetricsNotification>(
                      onNotification: (_) {
                        _checkScrollPosition();
                        return false;
                      },
                      child: Scrollbar(
                        controller: _scrollCtrl,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          key: const ValueKey('legal-scroll-view'),
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.all(10),
                          child: Text(
                            widget.body,
                            style: theme.textTheme.bodySmall?.copyWith(
                              height: 1.45,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.mandatory) ...[
                if (!_reachedEnd)
                  Padding(
                    key: const ValueKey('legal-scroll-hint'),
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.arrow_downward_rounded,
                          size: 14,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            widget.scrollHint,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: const Color(0xFFD97706),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                CheckboxListTile(
                  key: const ValueKey('legal-accept-checkbox'),
                  value: _checked,
                  onChanged: _reachedEnd
                      ? (v) => setState(() => _checked = v ?? false)
                      : null,
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  dense: true,
                  title: Text(
                    widget.checkboxLabel,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      height: 1.3,
                      color: _reachedEnd
                          ? theme.colorScheme.onSurface
                          : theme.disabledColor,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('legal-dialog-privacy-btn'),
            onPressed: widget.onOpenPrivacy,
            child: Text(widget.privacyLabel),
          ),
          TextButton(
            key: const ValueKey('legal-dialog-terms-btn'),
            onPressed: widget.onOpenTerms,
            child: Text(widget.termsLabel),
          ),
          FilledButton(
            key: const ValueKey('legal-dialog-accept-btn'),
            onPressed: canContinue
                ? () {
                    if (widget.mandatory) {
                      widget.onAccepted();
                    }
                    Navigator.of(context).pop();
                  }
                : null,
            child: Text(
              widget.mandatory ? widget.continueLabel : widget.closeLabel,
            ),
          ),
        ],
      ),
    );
  }
}
