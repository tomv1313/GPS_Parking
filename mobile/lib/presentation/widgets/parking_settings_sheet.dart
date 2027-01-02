import 'package:baquia_android_engine/baquia_android_engine.dart';
import 'package:baquia_core/baquia_core.dart';
import 'package:baquia_i18n_common/baquia_i18n_common.dart';
import 'package:baquia_settings_ui/baquia_settings_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../data/preferences_repository.dart';
import '../../domain/models/parking_models.dart';
import '../../services/official_clock_service.dart';
import '../../services/parking_alarm_service.dart';
import '../../services/parking_cloud_service.dart';

/// Full-featured Settings screen built on the shared `baquia_settings_ui`
/// modular kit so every panel, card, selector, switch, slider, and diagnostics
/// view matches Baquía Alarma GPS (`GPS_Alarm`) 100%, while including all
/// Baquía Estacionar capabilities (Spotify-style drag-to-reorder layer chips,
/// 3 editable alert profiles, Resident MiBA 300 m, vehicle profile, cloud
/// backup, and offline CABA emergency numbers).
class ParkingSettingsScreen extends StatefulWidget {
  const ParkingSettingsScreen({
    super.key,
    required this.darkMode,
    required this.prefs,
    required this.hasGps,
    required this.hasSearchAnchor,
    required this.clockStatus,
    required this.alarmService,
    required this.onApplyPatch,
    required this.onImportAll,
    required this.onResetDefaults,
    required this.onSyncClock,
    this.authSession,
    this.authSessionListenable,
    this.onOpenAccount,
    this.isFullscreen = false,
    this.onToggleFullscreen,
    this.onOpenPrivacyPolicy,
    this.onOpenTerms,
    this.onClearResidentMiba,
    this.onSetResidentMibaHere,
    this.onBackupPreferencesToCloud,
    this.onRestorePreferencesFromCloud,
    this.onImportEnvelope,
    this.searchHistoryCount = 0,
    this.onClearSearchHistory,
    this.cacheSizeLabel,
    this.onClearTempCache,
    this.onRepeatQuickGuide,
    this.onOpenExternalUrl,
    this.lang = AppLang.es,
  });

  final bool darkMode;
  final StoredPreferences prefs;
  final bool hasGps;
  final bool hasSearchAnchor;
  final ClockStatus clockStatus;
  final ParkingAlarmService alarmService;
  final ValueChanged<StoredPreferences> onApplyPatch;
  final ValueChanged<StoredPreferences> onImportAll;
  final ValueChanged<ParsedPreferencesImport>? onImportEnvelope;
  final Future<void> Function() onResetDefaults;
  final Future<ClockStatus> Function() onSyncClock;
  final ParkingAuthSession? authSession;
  final ValueListenable<ParkingAuthSession?>? authSessionListenable;
  final VoidCallback? onOpenAccount;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onOpenPrivacyPolicy;
  final VoidCallback? onOpenTerms;
  final VoidCallback? onClearResidentMiba;
  final Future<({double lat, double lng, String label})?> Function()?
      onSetResidentMibaHere;
  final Future<void> Function(String json)? onBackupPreferencesToCloud;
  final Future<ParsedPreferencesImport?> Function()? onRestorePreferencesFromCloud;
  final int searchHistoryCount;
  final Future<void> Function()? onClearSearchHistory;
  final String? cacheSizeLabel;
  final Future<void> Function()? onClearTempCache;
  final VoidCallback? onRepeatQuickGuide;
  final void Function(String url, String label)? onOpenExternalUrl;
  final AppLang lang;

  @override
  State<ParkingSettingsScreen> createState() => _ParkingSettingsScreenState();
}

class _ParkingSettingsScreenState extends State<ParkingSettingsScreen> {
  static const List<int> _leadPresets = [10, 15, 20, 30, 45, 60];
  static const List<int> _secondaryLeadPresets = [5, 10, 15, 30];
  static const List<int> _nightHourPresets = [20, 21, 22];
  static const List<int> _snoozePresets = [5, 10, 15];
  static const List<int> _hours24 = [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11,
    12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23,
  ];
  static const List<int> _stayPresets = [1, 2, 3, 4, 6, 8, 12];
  static const List<int> _autoDimPresets = [0, 30, 60, 120];
  static const List<int> _cacheMaxPresets = [50, 100, 150, 250, 500];
  static const List<int> _rainMmPresets = [2, 3, 5, 10];
  static const List<int> _windKmhPresets = [35, 45, 60];
  static const List<int> _budgetArsPresets = [2000, 3000, 5000, 10000];

  final TextEditingController _btDeviceController = TextEditingController();

  late bool _darkMode;
  late ThemeModePref _themeMode;
  late bool _amoledBlack;
  late AppLanguagePreference _languagePref;
  late UnitSystem _unitSystem;
  late KeepScreenOnMode _keepScreenOnMode;
  late int _autoDimSeconds;
  late PreferredNavApp _preferredNavApp;
  late double _ttsSpeechRate;
  String? _ttsVoiceName;
  late bool _ttsAudioDucking;
  late TtsAudioChannel _ttsAudioChannel;
  late bool _wifiOnlyHeavyDownloads;
  late int _cacheMaxMb;
  late BackExitBehavior _backExitBehavior;
  late UiScale _uiScale;
  late bool _highContrast;
  late bool _colorblindFriendly;
  late bool _highlightSelected;
  late bool _reducedMotion;

  late int _stayHours;
  late bool _remEnabled;
  late int _remLeadMin;
  late bool _escalatedReminders;
  late int _secondaryLeadMin;
  late bool _nightBeforeAlertEnabled;
  late int _nightBeforeAlertHour;
  late bool _nightQuietModeEnabled;
  late int _nightQuietStartHour;
  late int _nightQuietEndHour;
  late int _snoozeMinutes;
  late bool _pauseMusicOnAlarm;
  late DuringCallBehavior _duringCallBehavior;
  late bool _btCarDisconnectReminder;
  late bool _promptParkingNotePhoto;
  late bool _autoOfferCalendarIcs;
  late AlertProfile _alertProfile;
  late Map<AlertProfile, AlertProfileConfig> _alertProfiles;
  late AlarmTone _alarmTone;
  String? _alarmToneUri;
  String? _alarmToneLabel;
  late double _alarmVolume;
  late int _fadeInSeconds;
  late VibrationPattern _vibrationPattern;
  late bool _vibrationOnly;
  late bool _hapticAlerts;
  late bool _soundAlerts;
  late bool _ttsAlerts;
  late bool _confirmFinishSession;

  late VehicleProfile _vehicleProfile;
  late bool _applyVehicleProfileToMap;
  late bool _preferFreeOverMetered;
  late bool _avoidNightCrimeZones;
  late bool _weatherRainAlertEnabled;
  late int _weatherRainMinMm;
  late bool _weatherWindAlertEnabled;
  late int _weatherWindMinKmh;
  late bool _blinkayBudgetAlertEnabled;
  late int _blinkayMaxBudgetArs;
  late bool _residentMibaEnabled;
  double? _residentMibaLat;
  double? _residentMibaLng;
  String? _residentMibaLabel;

  late bool _nearbyEnabled;
  late int _nearbyRadiusMeters;
  late NearbyAnchorMode _nearbyAnchor;
  late CoordinateFormat _coordinateFormat;
  late MapOrientation _mapOrientation;
  late bool _saveSearchHistory;
  late int _searchHistoryCount;

  late List<LayerChipKey> _visibleLayerChips;
  late List<LayerChipKey> _layerChipOrder;
  late bool _offlineMode;
  late ClockStatus _clockStatus;

  bool? _notifPermission;
  bool? _exactAlarmGranted;
  bool _syncingClock = false;
  bool _cloudBusy = false;
  bool _testingAlarm = false;
  bool _testAudioActive = false;
  late bool _isFullscreen;
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);

  ParkingAuthSession? get _currentAuthSession =>
      widget.authSessionListenable?.value ?? widget.authSession;

  void _onAuthSessionChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void setState(VoidCallback fn) {
    if (!mounted) return;
    super.setState(fn);
    _rev.value++;
  }

  @override
  void initState() {
    super.initState();
    _isFullscreen = widget.isFullscreen;
    widget.authSessionListenable?.addListener(_onAuthSessionChanged);
    _syncFromProps(widget.darkMode, widget.prefs);
    _clockStatus = widget.clockStatus;
    _searchHistoryCount = widget.searchHistoryCount;
    _refreshAndroidPermissions();
  }

  @override
  void didUpdateWidget(covariant ParkingSettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authSessionListenable != widget.authSessionListenable) {
      oldWidget.authSessionListenable?.removeListener(_onAuthSessionChanged);
      widget.authSessionListenable?.addListener(_onAuthSessionChanged);
    }
    if (oldWidget.isFullscreen != widget.isFullscreen) {
      _isFullscreen = widget.isFullscreen;
    }
  }

  @override
  void dispose() {
    widget.authSessionListenable?.removeListener(_onAuthSessionChanged);
    if (_testAudioActive) {
      widget.alarmService.stopTestAlarm();
    }
    _rev.dispose();
    _btDeviceController.dispose();
    super.dispose();
  }

  void _syncFromProps(bool darkMode, StoredPreferences p) {
    _darkMode = darkMode;
    _themeMode =
        p.themeMode ?? (darkMode ? ThemeModePref.dark : ThemeModePref.light);
    _amoledBlack = p.amoledBlack ?? false;
    _languagePref = p.language ?? AppLanguagePreference.system;
    _unitSystem = p.unitSystem ?? UnitSystem.metric;
    _keepScreenOnMode = p.keepScreenOnMode ?? KeepScreenOnMode.never;
    _autoDimSeconds = p.autoDimSeconds ?? 0;
    _preferredNavApp = p.preferredNavApp ?? PreferredNavApp.ask;
    _ttsSpeechRate = (p.ttsSpeechRate ?? 1.0).clamp(0.75, 1.4);
    _ttsVoiceName = p.ttsVoiceName;
    _ttsAudioDucking = p.ttsAudioDucking ?? true;
    _ttsAudioChannel = p.ttsAudioChannel ?? TtsAudioChannel.navigation;
    _wifiOnlyHeavyDownloads = p.wifiOnlyHeavyDownloads ?? false;
    _cacheMaxMb = p.cacheMaxMb ?? 150;
    _backExitBehavior = p.backExitBehavior ?? BackExitBehavior.doubleTap;
    _uiScale = p.uiScale ?? UiScale.normal;
    _highContrast = p.highContrast ?? false;
    _colorblindFriendly = p.colorblindFriendly ?? false;
    _highlightSelected = p.highlightSelectedElement ?? true;
    _reducedMotion = p.reducedMotion ?? false;

    _stayHours = p.stayHours ?? 3;
    _remEnabled = p.remEnabled ?? true;
    _remLeadMin = p.remLeadMin ?? 30;
    _escalatedReminders = p.escalatedReminders ?? false;
    _secondaryLeadMin = p.secondaryLeadMin ?? 10;
    _nightBeforeAlertEnabled = p.nightBeforeAlertEnabled ?? false;
    _nightBeforeAlertHour = p.nightBeforeAlertHour ?? 21;
    _nightQuietModeEnabled = p.nightQuietModeEnabled ?? false;
    _nightQuietStartHour = p.nightQuietStartHour ?? 23;
    _nightQuietEndHour = p.nightQuietEndHour ?? 7;
    _snoozeMinutes = p.snoozeMinutes ?? 10;
    _pauseMusicOnAlarm = p.pauseMusicOnAlarm ?? true;
    _duringCallBehavior =
        p.duringCallBehavior ?? DuringCallBehavior.vibrateOnly;
    _btCarDisconnectReminder = p.btCarDisconnectReminder ?? false;
    _btDeviceController.text = p.btCarDeviceName ?? '';
    _promptParkingNotePhoto = p.promptParkingNotePhoto ?? false;
    _autoOfferCalendarIcs = p.autoOfferCalendarIcs ?? false;
    _alertProfile = p.alertProfile ?? AlertProfile.medium;
    _alertProfiles = resolveAlertProfiles(p.alertProfiles);
    final activeProfCfg = _alertProfiles[_alertProfile]!;
    _alarmTone = p.alarmTone ?? activeProfCfg.alarmTone;
    _alarmToneUri = p.alarmToneUri;
    _alarmToneLabel = p.alarmToneLabel;
    _alarmVolume = (p.alarmVolume ?? activeProfCfg.alarmVolume).clamp(0.1, 1.0);
    _fadeInSeconds =
        (p.fadeInSeconds ?? activeProfCfg.fadeInSeconds).clamp(0, 60);
    _vibrationPattern = p.vibrationPattern ?? activeProfCfg.vibrationPattern;
    _vibrationOnly = p.vibrationOnly ?? activeProfCfg.vibrationOnly;
    _hapticAlerts = p.hapticAlerts ?? activeProfCfg.hapticAlerts;
    _soundAlerts = p.soundAlerts ?? activeProfCfg.soundAlerts;
    _ttsAlerts = p.ttsAlerts ?? activeProfCfg.ttsAlerts;
    _confirmFinishSession = p.confirmFinishSession ?? true;

    _vehicleProfile = p.vehicleProfile ?? VehicleProfile.car;
    _applyVehicleProfileToMap = p.applyVehicleProfileToMap ?? true;
    _preferFreeOverMetered = p.preferFreeOverMetered ?? false;
    _avoidNightCrimeZones = p.avoidNightCrimeZones ?? false;
    _weatherRainAlertEnabled = p.weatherRainAlertEnabled ?? true;
    _weatherRainMinMm = p.weatherRainMinMm ?? 3;
    _weatherWindAlertEnabled = p.weatherWindAlertEnabled ?? true;
    _weatherWindMinKmh = p.weatherWindMinKmh ?? 45;
    _blinkayBudgetAlertEnabled = p.blinkayBudgetAlertEnabled ?? false;
    _blinkayMaxBudgetArs = p.blinkayMaxBudgetArs ?? 3000;
    _residentMibaEnabled = p.residentMibaEnabled ?? false;
    _residentMibaLat = p.residentMibaLat;
    _residentMibaLng = p.residentMibaLng;
    _residentMibaLabel = p.residentMibaLabel;

    _nearbyEnabled = p.nearbyEnabled ?? false;
    _nearbyRadiusMeters = p.nearbyRadiusMeters ?? 500;
    _nearbyAnchor = p.nearbyAnchor ?? NearbyAnchorMode.auto;
    _coordinateFormat = p.coordinateFormat ?? CoordinateFormat.decimal;
    _mapOrientation = p.mapOrientation ?? MapOrientation.northUp;
    _saveSearchHistory = p.saveSearchHistory ?? true;

    _visibleLayerChips =
        p.visibleLayerChips ?? List<LayerChipKey>.from(LayerChipKey.values);
    _layerChipOrder =
        p.layerChipOrder ?? List<LayerChipKey>.from(LayerChipKey.values);
    _offlineMode = p.offlineMode ?? false;
  }

  AppLang get _effectiveLang {
    if (_languagePref != AppLanguagePreference.system) {
      return resolveAppLang(_languagePref);
    }
    return widget.lang;
  }

  Future<void> _refreshAndroidPermissions() async {
    final notif = await widget.alarmService.hasNotificationPermission();
    final exact = await widget.alarmService.canScheduleExactAlarms();
    if (!mounted) return;
    setState(() {
      _notifPermission = notif;
      _exactAlarmGranted = exact;
    });
  }

  StoredPreferences _currentSnapshot() => StoredPreferences(
        darkMode: _darkMode,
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
        btCarDeviceName: _btDeviceController.text.trim().isEmpty
            ? null
            : _btDeviceController.text.trim(),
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
        nearbyEnabled: _nearbyEnabled,
        nearbyRadiusMeters: _nearbyRadiusMeters,
        nearbyAnchor: _nearbyAnchor,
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
        coordinateFormat: _coordinateFormat,
        mapOrientation: _mapOrientation,
        saveSearchHistory: _saveSearchHistory,
        visibleLayerChips: _visibleLayerChips,
        layerChipOrder: _layerChipOrder,
        layerChipsVersion: currentChipsVersion,
        uiScale: _uiScale,
        highContrast: _highContrast,
        colorblindFriendly: _colorblindFriendly,
        highlightSelectedElement: _highlightSelected,
        reducedMotion: _reducedMotion,
        hapticAlerts: _hapticAlerts,
        soundAlerts: _soundAlerts,
        offlineMode: _offlineMode,
      );

  void _patch(StoredPreferences patch) {
    widget.onApplyPatch(patch);
  }

  String _fmtRadius(int m) {
    if (_unitSystem == UnitSystem.imperial) {
      final miles = m / 1609.344;
      if (miles < 0.1) {
        final feet = (m * 3.28084 / 10).round() * 10;
        return '$feet ft';
      }
      return '${miles.toStringAsFixed(1)} mi';
    }
    return m >= 1000
        ? '${(m / 1000).toStringAsFixed(m % 1000 == 0 ? 0 : 1)} km'
        : '$m m';
  }

  String _fmtHour(int h) => '${h.toString().padLeft(2, '0')}:00';

  String _presetToneLabel(ParkingStrings tr, AlarmTone tone) {
    return switch (tone) {
      AlarmTone.defaultTone => tr.s('toneDefault'),
      AlarmTone.chime => tr.s('toneChime'),
      AlarmTone.bell => tr.s('toneBell'),
      AlarmTone.urgent => tr.s('toneUrgent'),
    };
  }

  void _toggleVisibleChip(LayerChipKey chip) {
    final exists = _visibleLayerChips.contains(chip);
    final next = exists
        ? _visibleLayerChips.where((c) => c != chip).toList(growable: false)
        : LayerChipKey.values
            .where((c) => c == chip || _visibleLayerChips.contains(c))
            .toList(growable: false);
    setState(() => _visibleLayerChips = next);
    _patch(StoredPreferences(visibleLayerChips: next));
  }

  void _reorderChip(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= _layerChipOrder.length ||
        newIndex < 0 ||
        newIndex >= _layerChipOrder.length ||
        oldIndex == newIndex) {
      return;
    }
    final next = List<LayerChipKey>.from(_layerChipOrder);
    final item = next.removeAt(oldIndex);
    next.insert(newIndex, item);
    setState(() => _layerChipOrder = next);
    _patch(StoredPreferences(layerChipOrder: next));
  }

  void _resetChipOrder() {
    final def = List<LayerChipKey>.from(LayerChipKey.values);
    setState(() => _layerChipOrder = def);
    _patch(StoredPreferences(layerChipOrder: def));
  }

  String _alertProfileName(ParkingStrings tr, AlertProfile profile) {
    return switch (profile) {
      AlertProfile.soft => tr.s('alertProfileSoft'),
      AlertProfile.medium => tr.s('alertProfileMedium'),
      AlertProfile.intense => tr.s('alertProfileIntense'),
    };
  }

  AlertProfileConfig _currentAlertConfig() => AlertProfileConfig(
        alarmTone: _alarmTone,
        alarmVolume: _alarmVolume,
        fadeInSeconds: _fadeInSeconds,
        vibrationPattern: _vibrationPattern,
        vibrationOnly: _vibrationOnly,
        soundAlerts: _soundAlerts,
        hapticAlerts: _hapticAlerts,
        ttsAlerts: _ttsAlerts,
      );

  void _applyAlertProfile(AlertProfile profile) {
    final resolved = resolveAlertProfiles(_alertProfiles);
    final cfg = resolved[profile]!;
    setState(() {
      _alertProfile = profile;
      _alertProfiles = resolved;
      _alarmTone = cfg.alarmTone;
      _alarmVolume = cfg.alarmVolume;
      _fadeInSeconds = cfg.fadeInSeconds;
      _vibrationPattern = cfg.vibrationPattern;
      _vibrationOnly = cfg.vibrationOnly;
      _soundAlerts = cfg.soundAlerts;
      _hapticAlerts = cfg.hapticAlerts;
      _ttsAlerts = cfg.ttsAlerts;
    });
    _patch(
      StoredPreferences(
        alertProfile: profile,
        alertProfiles: resolved,
        alarmTone: cfg.alarmTone,
        alarmVolume: cfg.alarmVolume,
        fadeInSeconds: cfg.fadeInSeconds,
        vibrationPattern: cfg.vibrationPattern,
        vibrationOnly: cfg.vibrationOnly,
        soundAlerts: cfg.soundAlerts,
        hapticAlerts: cfg.hapticAlerts,
        ttsAlerts: cfg.ttsAlerts,
      ),
    );
  }

  void _patchAlertProfileField({
    AlarmTone? alarmTone,
    double? alarmVolume,
    int? fadeInSeconds,
    VibrationPattern? vibrationPattern,
    bool? vibrationOnly,
    bool? soundAlerts,
    bool? hapticAlerts,
    bool? ttsAlerts,
  }) {
    // Safety guardrail: enabling "Solo vibración" guarantees vibration is active
    // rather than producing a completely silent + non-vibrating alarm.
    var effectiveHaptic = hapticAlerts;
    var effectiveVibPattern = vibrationPattern;
    if (vibrationOnly == true) {
      effectiveHaptic = true;
      if ((effectiveVibPattern ?? _vibrationPattern) == VibrationPattern.off) {
        effectiveVibPattern = VibrationPattern.gentle;
      }
    }

    final nextCfg = _currentAlertConfig().copyWith(
      alarmTone: alarmTone,
      alarmVolume: alarmVolume,
      fadeInSeconds: fadeInSeconds,
      vibrationPattern: effectiveVibPattern,
      vibrationOnly: vibrationOnly,
      soundAlerts: soundAlerts,
      hapticAlerts: effectiveHaptic,
      ttsAlerts: ttsAlerts,
    );
    final nextProfiles = Map<AlertProfile, AlertProfileConfig>.from(
      resolveAlertProfiles(_alertProfiles),
    )..[_alertProfile] = nextCfg;
    setState(() {
      _alarmTone = nextCfg.alarmTone;
      _alarmVolume = nextCfg.alarmVolume;
      _fadeInSeconds = nextCfg.fadeInSeconds;
      _vibrationPattern = nextCfg.vibrationPattern;
      _vibrationOnly = nextCfg.vibrationOnly;
      _soundAlerts = nextCfg.soundAlerts;
      _hapticAlerts = nextCfg.hapticAlerts;
      _ttsAlerts = nextCfg.ttsAlerts;
      _alertProfiles = nextProfiles;
    });
    _patch(
      StoredPreferences(
        alertProfiles: nextProfiles,
        alarmTone: nextCfg.alarmTone,
        alarmVolume: nextCfg.alarmVolume,
        fadeInSeconds: nextCfg.fadeInSeconds,
        vibrationPattern: nextCfg.vibrationPattern,
        vibrationOnly: nextCfg.vibrationOnly,
        soundAlerts: nextCfg.soundAlerts,
        hapticAlerts: nextCfg.hapticAlerts,
        ttsAlerts: nextCfg.ttsAlerts,
      ),
    );
  }

  void _saveActiveAlertProfile(ParkingStrings tr) {
    final cfg = _currentAlertConfig();
    final nextProfiles = Map<AlertProfile, AlertProfileConfig>.from(
      resolveAlertProfiles(_alertProfiles),
    )..[_alertProfile] = cfg;
    setState(() => _alertProfiles = nextProfiles);
    _patch(
      StoredPreferences(
        alertProfile: _alertProfile,
        alertProfiles: nextProfiles,
        alarmTone: cfg.alarmTone,
        alarmVolume: cfg.alarmVolume,
        fadeInSeconds: cfg.fadeInSeconds,
        vibrationPattern: cfg.vibrationPattern,
        vibrationOnly: cfg.vibrationOnly,
        soundAlerts: cfg.soundAlerts,
        hapticAlerts: cfg.hapticAlerts,
        ttsAlerts: cfg.ttsAlerts,
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr.s('alertProfileSavedToast', {
            'profile': _alertProfileName(tr, _alertProfile),
          }),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _resetAlertProfiles(ParkingStrings tr, {required bool all}) {
    final nextProfiles = all
        ? resolveAlertProfiles(null)
        : (Map<AlertProfile, AlertProfileConfig>.from(
            resolveAlertProfiles(_alertProfiles),
          )..[_alertProfile] = defaultAlertProfileConfig(_alertProfile));
    final cfg = nextProfiles[_alertProfile]!;
    setState(() {
      _alertProfiles = nextProfiles;
      _alarmTone = cfg.alarmTone;
      _alarmVolume = cfg.alarmVolume;
      _fadeInSeconds = cfg.fadeInSeconds;
      _vibrationPattern = cfg.vibrationPattern;
      _vibrationOnly = cfg.vibrationOnly;
      _soundAlerts = cfg.soundAlerts;
      _hapticAlerts = cfg.hapticAlerts;
      _ttsAlerts = cfg.ttsAlerts;
    });
    _patch(
      StoredPreferences(
        alertProfile: _alertProfile,
        alertProfiles: nextProfiles,
        alarmTone: cfg.alarmTone,
        alarmVolume: cfg.alarmVolume,
        fadeInSeconds: cfg.fadeInSeconds,
        vibrationPattern: cfg.vibrationPattern,
        vibrationOnly: cfg.vibrationOnly,
        soundAlerts: cfg.soundAlerts,
        hapticAlerts: cfg.hapticAlerts,
        ttsAlerts: cfg.ttsAlerts,
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          all
              ? tr.s('alertProfilesAllResetToast')
              : tr.s('alertProfileResetToast', {
                  'profile': _alertProfileName(tr, _alertProfile),
                }),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _handlePickSystemRingtone(ParkingStrings tr) async {
    final res = await widget.alarmService.pickSystemRingtone(
      currentUri: _alarmToneUri,
      title: tr.s('alarmToneTitle'),
    );
    if (res == null || !mounted) return;
    setState(() {
      _alarmToneUri = res.uri;
      _alarmToneLabel = res.title;
    });
    _patch(
      StoredPreferences(
        alarmToneUri: res.uri,
        alarmToneLabel: res.title,
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr.s('alarmTonePickedToast', {'label': res.title})),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handlePickLocalAudioFile(ParkingStrings tr) async {
    final res = await widget.alarmService.pickLocalAudioFile();
    if (res == null || !mounted) return;
    setState(() {
      _alarmToneUri = res.uri;
      _alarmToneLabel = res.title;
    });
    _patch(
      StoredPreferences(
        alarmToneUri: res.uri,
        alarmToneLabel: res.title,
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr.s('alarmTonePickedToast', {'label': res.title})),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _handleResetDefaultTone(ParkingStrings tr) {
    setState(() {
      _alarmToneUri = null;
      _alarmToneLabel = null;
    });
    _patch(const StoredPreferences(alarmToneUri: '', alarmToneLabel: ''));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr.s('alarmToneResetToast')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handlePickTtsVoice(
    BuildContext dialogHostContext,
    ParkingStrings tr,
  ) async {
    final voices = await widget.alarmService.listTtsVoices();
    if (!mounted || !dialogHostContext.mounted) return;
    final customController = TextEditingController(text: _ttsVoiceName ?? '');
    final picked = await showDialog<String>(
      context: dialogHostContext,
      builder: (ctx) {
        return AlertDialog(
          title: Text(tr.s('ttsVoicePickerTitle')),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  key: const ValueKey('tts-voice-option-default'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    _ttsVoiceName == null
                        ? BaquiaIcons.radioChecked
                        : BaquiaIcons.radioUnchecked,
                  ),
                  title: Text(tr.s('ttsVoiceSystemDefault')),
                  onTap: () => Navigator.of(ctx).pop(''),
                ),
                if (voices.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: voices.length,
                      itemBuilder: (_, idx) {
                        final v = voices[idx];
                        final selected = _ttsVoiceName == v;
                        return ListTile(
                          key: ValueKey('tts-voice-option-$idx'),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            selected
                                ? BaquiaIcons.radioChecked
                                : BaquiaIcons.radioUnchecked,
                          ),
                          title: Text(v, overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.of(ctx).pop(v),
                        );
                      },
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(
                      key: const ValueKey('tts-voice-custom-input'),
                      controller: customController,
                      maxLength: 80,
                      decoration: InputDecoration(
                        isDense: true,
                        counterText: '',
                        hintText: tr.s('ttsVoiceCustomHint'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(tr.s('cancel')),
            ),
            if (voices.isEmpty)
              FilledButton(
                key: const ValueKey('tts-voice-custom-save-btn'),
                onPressed: () =>
                    Navigator.of(ctx).pop(customController.text.trim()),
                child: Text(tr.s('saveAlertProfileBtn')),
              ),
          ],
        );
      },
    );
    customController.dispose();
    if (picked == null || !mounted) return;
    final clean = picked.trim();
    setState(() => _ttsVoiceName = clean.isEmpty ? null : clean);
    _patch(StoredPreferences(ttsVoiceName: clean));
  }

  Future<void> _handleTestAlarm(ParkingStrings tr) async {
    if (_testingAlarm) return;
    setState(() {
      _testingAlarm = true;
      _testAudioActive = _soundAlerts && !_vibrationOnly;
    });
    try {
      await widget.alarmService.testAlarm(
        lang: _effectiveLang,
        soundEnabled: _soundAlerts,
        hapticEnabled: _hapticAlerts,
        alarmTone: _alarmTone,
        alarmToneUri: _alarmToneUri,
        alarmVolume: _alarmVolume,
        fadeInSeconds: _fadeInSeconds,
        vibrationPattern: _vibrationPattern,
        vibrationOnly: _vibrationOnly,
        pauseMusicOnAlarm: _pauseMusicOnAlarm,
        duringCallBehavior: _duringCallBehavior,
        ttsEnabled: _ttsAlerts,
        ttsSpeechRate: _ttsSpeechRate,
        ttsVoiceName: _ttsVoiceName,
        ttsAudioDucking: _ttsAudioDucking,
        ttsAudioChannel: _ttsAudioChannel,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr.s('testAlarmSent')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _testingAlarm = false);
    }
  }

  Future<void> _handleStopTestAlarm() async {
    await widget.alarmService.stopTestAlarm();
    if (mounted) setState(() => _testAudioActive = false);
  }

  Future<void> _handleExportJson(ParkingStrings tr) async {
    final json = exportPreferencesJson(_currentSnapshot());
    final lang = _effectiveLang;
    final shared = BaquiaSharedStrings.forCode(lang.name);
    final savedNatively = await BaquiaAndroidEngine().saveJsonDocument(
      fileName: 'baquia_parking_backup.json',
      content: json,
    );
    if (!savedNatively) {
      await Clipboard.setData(ClipboardData(text: json));
    }
    if (!mounted) return;
    final savedLabel = switch (lang) {
      AppLang.en => '${shared.exportJsonAction} · Saved',
      AppLang.pt => '${shared.exportJsonAction} · Salvo',
      AppLang.es => '${shared.exportJsonAction} · Guardado',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(savedNatively ? savedLabel : tr.s('jsonCopiedToast')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  bool _deriveDarkMode(StoredPreferences prefs) {
    if (prefs.themeMode != null) {
      return prefs.themeMode == ThemeModePref.dark ||
          (prefs.themeMode == ThemeModePref.system &&
              WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                  Brightness.dark);
    }
    return prefs.darkMode ?? _darkMode;
  }

  void _applyImportedEnvelope(ParsedPreferencesImport envelope) {
    if (widget.onImportEnvelope != null) {
      widget.onImportEnvelope!(envelope);
    } else {
      widget.onImportAll(envelope.preferences);
    }
    final nextPrefs = envelope.isFullParkingBackup
        ? envelope.preferences
        : _currentSnapshot().merge(envelope.preferences);
    setState(() {
      _syncFromProps(_deriveDarkMode(nextPrefs), nextPrefs);
    });
  }

  Future<void> _handleImportJson(ParkingStrings tr) async {
    final controller = TextEditingController();
    final shared = BaquiaSharedStrings.forCode(_effectiveLang.name);
    var dialogOpen = true;
    final imported = await showDialog<ParsedPreferencesImport>(
      context: context,
      builder: (dialogCtx) {
        String? errorText;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(tr.s('jsonImportTitle')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr.s('jsonImportHint'),
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('parking_import_json_file_btn'),
                    onPressed: () async {
                      final picked =
                          await BaquiaAndroidEngine().openJsonDocument();
                      if (!dialogOpen ||
                          !ctx.mounted ||
                          picked == null ||
                          picked.content.trim().isEmpty) {
                        return;
                      }
                      controller.text = picked.content;
                      setDialogState(() => errorText = null);
                    },
                    icon: const Icon(BaquiaIcons.folderOpen, size: 18),
                    label: Text(shared.importJsonAction),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: controller,
                    maxLines: 6,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      hintText: '{"schema": "baquia-ecosystem-backup", ...}',
                      errorText: errorText,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: Text(tr.s('cancel')),
                ),
                FilledButton(
                  onPressed: () {
                    try {
                      final parsed =
                          parseImportedPreferencesEnvelope(controller.text);
                      Navigator.of(dialogCtx).pop(parsed);
                    } catch (err) {
                      setDialogState(
                        () => errorText = err.toString().replaceFirst(
                              'FormatException: ',
                              '',
                            ),
                      );
                    }
                  },
                  child: Text(tr.s('importJsonBtn')),
                ),
              ],
            );
          },
        );
      },
    );
    dialogOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (imported == null || !mounted) return;
    _applyImportedEnvelope(imported);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr.s('jsonImportedToast')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleResetDefaults(ParkingStrings tr) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr.s('resetConfirmTitle')),
        content: Text(tr.s('resetConfirmBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr.s('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr.s('reset')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await widget.onResetDefaults();
    setState(() {
      _syncFromProps(false, const StoredPreferences());
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr.s('resetDoneToast')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleCloudBackup(ParkingStrings tr) async {
    if (_cloudBusy || widget.onBackupPreferencesToCloud == null) return;
    setState(() => _cloudBusy = true);
    try {
      final json = exportPreferencesJson(_currentSnapshot(), compact: true);
      await widget.onBackupPreferencesToCloud!(json);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr.s('cloudBackupSuccess')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$err'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  Future<void> _handleCloudRestore(ParkingStrings tr) async {
    if (_cloudBusy || widget.onRestorePreferencesFromCloud == null) return;
    setState(() => _cloudBusy = true);
    try {
      final restored = await widget.onRestorePreferencesFromCloud!();
      if (!mounted) return;
      if (restored == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr.s('cloudRestoreEmpty')),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      _applyImportedEnvelope(restored);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr.s('cloudRestoreSuccess')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$err'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  String _cloudOfflineSummary(ParkingStrings tr) {
    final session = _currentAuthSession;
    final accountLabel = session != null
        ? session.bestDisplayName
        : tr.s('offlineModeTitle').split(' ').first;
    final conn = _offlineMode ? 'Offline' : 'Online';
    final wifi = _wifiOnlyHeavyDownloads ? 'Wi-Fi' : 'Wi-Fi/4G';
    return '$accountLabel · $conn · $wifi';
  }

  String _alertsSummary(ParkingStrings tr) {
    final prof = _alertProfileName(tr, _alertProfile);
    final rem = _remEnabled ? '${_remLeadMin}m' : 'OFF';
    final mode =
        _vibrationOnly ? tr.s('vibrationOnlyTitle').split(' ').first : prof;
    return '$mode · ${tr.s('defaultStayTitle', {'hours': _stayHours}).split(' ').first} ${_stayHours}h · $rem';
  }

  String _vehicleMapSummary(ParkingStrings tr) {
    final veh = switch (_vehicleProfile) {
      VehicleProfile.car => tr.s('vehicleCar'),
      VehicleProfile.moto => tr.s('vehicleMoto'),
      VehicleProfile.utility => tr.s('vehicleUtility'),
    };
    final orient = _mapOrientation == MapOrientation.headingUp
        ? tr.s('mapOrientHeading')
        : tr.s('mapOrientNorth');
    final miba =
        _residentMibaEnabled ? 'MiBA 300 m' : _fmtRadius(_nearbyRadiusMeters);
    return '$veh · $miba · $orient';
  }

  String _appearanceSummary(ParkingStrings tr) {
    final themeLabel = switch (_themeMode) {
      ThemeModePref.system => tr.s('themeSystem'),
      ThemeModePref.light => tr.s('themeLight'),
      ThemeModePref.dark =>
        _amoledBlack ? '${tr.s('themeDark')} AMOLED' : tr.s('themeDark'),
    };
    final langLabel = switch (_languagePref) {
      AppLanguagePreference.system => tr.s('langSystem'),
      AppLanguagePreference.es => 'Español',
      AppLanguagePreference.en => 'English',
      AppLanguagePreference.pt => 'Português',
    };
    return '$themeLabel · $langLabel · ${_visibleLayerChips.length}/${LayerChipKey.values.length} chips';
  }

  String _contactsPrivacySummary(ParkingStrings tr) {
    return '147 · 911 · 107 · ${tr.s('privacySectionTitle')}';
  }

  void _openSection(BuildContext context, _ParkingSettingsSection section) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder<int>(
          valueListenable: _rev,
          builder: (ctx, _, _) {
            final theme = Theme.of(ctx);
            final tr = ParkingStrings(_effectiveLang);
            final title = switch (section) {
              _ParkingSettingsSection.cloudOffline => tr.s('catCloudOffline'),
              _ParkingSettingsSection.alerts => tr.s('catAlerts'),
              _ParkingSettingsSection.vehicleMap => tr.s('catVehicleMap'),
              _ParkingSettingsSection.appearance => tr.s('catAppearance'),
              _ParkingSettingsSection.contactsPrivacy =>
                tr.s('catContactsLegal'),
              _ParkingSettingsSection.aboutEcosystem =>
                tr.s('catAboutEcosystem'),
            };
            final children = switch (section) {
              _ParkingSettingsSection.cloudOffline =>
                _buildCloudOfflineChildren(ctx, theme, tr),
              _ParkingSettingsSection.alerts =>
                _buildAlertsChildren(ctx, theme, tr),
              _ParkingSettingsSection.vehicleMap =>
                _buildVehicleMapChildren(ctx, theme, tr),
              _ParkingSettingsSection.appearance =>
                _buildAppearanceChildren(ctx, theme, tr),
              _ParkingSettingsSection.contactsPrivacy =>
                _buildContactsPrivacyChildren(ctx, theme, tr),
              _ParkingSettingsSection.aboutEcosystem =>
                _buildAboutEcosystemChildren(ctx, theme, tr),
            };
            return BaquiaSettingsCategoryScaffold(
              title: title,
              children: children,
            );
          },
        ),
      ),
    );
  }

  List<BaquiaSettingsSearchEntry> _buildSearchCatalog(
    BuildContext context,
    ParkingStrings tr,
  ) {
    BaquiaSettingsSearchEntry entry({
      required String title,
      required String categoryLabel,
      required IconData icon,
      required String keywords,
      required _ParkingSettingsSection section,
    }) {
      return BaquiaSettingsSearchEntry(
        title: title,
        categoryLabel: categoryLabel,
        icon: icon,
        keywords: keywords,
        onTap: () => _openSection(context, section),
      );
    }

    return [
      // 1. Account, Cloud & Offline
      entry(
        title: tr.s('cloudBackupTitle'),
        categoryLabel: tr.s('catCloudOffline'),
        icon: BaquiaIcons.cloudSignedIn,
        keywords:
            'google cuenta conta login account nube cloud backup restaurar restore',
        section: _ParkingSettingsSection.cloudOffline,
      ),
      entry(
        title: '${tr.s('offlineModeTitle')} · ${tr.s('wifiOnlyTitle')}',
        categoryLabel: tr.s('catCloudOffline'),
        icon: BaquiaIcons.wifiOff,
        keywords:
            'offline sin conexion wifi datos ahorro reloj clock art historial history',
        section: _ParkingSettingsSection.cloudOffline,
      ),
      entry(
        title:
            '${tr.s('storageCacheTitle')} · ${tr.s('quickDiagnosticsTitle')}',
        categoryLabel: tr.s('catCloudOffline'),
        icon: BaquiaIcons.clearCache,
        keywords:
            'cache almacenamiento storage limpiar clear diagnostico diagnostics permisos json exportar importar reset',
        section: _ParkingSettingsSection.cloudOffline,
      ),
      // 2. Alerts & Reminders
      entry(
        title: '${tr.s('alertProfileTitle')} · ${tr.s('alarmToneTitle')}',
        categoryLabel: tr.s('catAlerts'),
        icon: BaquiaIcons.alertProfiles,
        keywords:
            'perfil profile suave medio intenso probar test testar tono tone ringtone cancion song audio volumen volume fade progresivo vibracion vibration continua continuous sonido sound alarma alarme pausar musica llamada call',
        section: _ParkingSettingsSection.alerts,
      ),
      entry(
        title:
            '${tr.s('autoReminderTitle')} · ${tr.s('nightQuietModeTitle')} · ${tr.s('snoozeDurationTitle')}',
        categoryLabel: tr.s('catAlerts'),
        icon: BaquiaIcons.notifications,
        keywords:
            'recordatorio reminder preaviso doble alarma alarme estadia stay horas minutos posponer snooze silencio nocturno quiet night noche feria fiab avenida',
        section: _ParkingSettingsSection.alerts,
      ),
      entry(
        title: '${tr.s('ttsAlertsTitle')} · ${tr.s('ttsVoiceTitle')}',
        categoryLabel: tr.s('catAlerts'),
        icon: BaquiaIcons.ttsVoice,
        keywords:
            'tts voz voice elegir selector velocidad speech rate ducking atenuar musica canal channel audio',
        section: _ParkingSettingsSection.alerts,
      ),
      entry(
        title: '${tr.s('btCarReminderTitle')} · ${tr.s('promptNotePhotoTitle')}',
        categoryLabel: tr.s('catAlerts'),
        icon: BaquiaIcons.bluetoothConnected,
        keywords:
            'bluetooth auto carro desconectar nota foto photo calendario ics confirmar salir permisos android',
        section: _ParkingSettingsSection.alerts,
      ),
      // 3. Vehicle, Filters & Map
      entry(
        title:
            '${tr.s('vehicleProfileTitle')} · ${tr.s('preferredNavAppTitle')}',
        categoryLabel: tr.s('catVehicleMap'),
        icon: BaquiaIcons.vehicleCar,
        keywords:
            'vehiculo vehicle auto moto utilitario carga navegador navigation google maps waze organic osmand',
        section: _ParkingSettingsSection.vehicleMap,
      ),
      entry(
        title: '${tr.s('idealParkingTitle')} · ${tr.s('blinkayBudgetTitle')}',
        categoryLabel: tr.s('catVehicleMap'),
        icon: BaquiaIcons.shield,
        keywords:
            'gratis free medido blinkay presupuesto budget tope delito crime noche clima lluvia rain viento wind',
        section: _ParkingSettingsSection.vehicleMap,
      ),
      entry(
        title: '${tr.s('residentMibaTitle')} · ${tr.s('nearbyFilterTitle')}',
        categoryLabel: tr.s('catVehicleMap'),
        icon: BaquiaIcons.homePlace,
        keywords:
            'residente miba 300m domicilio radio cercano nearby coordenadas decimal dms brujula orientacion norte',
        section: _ParkingSettingsSection.vehicleMap,
      ),
      // 4. Appearance, Language & Interface
      entry(
        title:
            '${tr.s('languageTitle')} · ${tr.s('unitSystemTitle')} · ${tr.s('themeModeTitle')}',
        categoryLabel: tr.s('catAppearance'),
        icon: BaquiaIcons.mapPalette,
        keywords:
            'idioma language espanol english portugues unidades units metrico metric imperial km millas miles pies feet tema theme oscuro dark claro light amoled daltonismo colorblind okabe ito contraste escala',
        section: _ParkingSettingsSection.appearance,
      ),
      entry(
        title: '${tr.s('keepScreenOnTitle')} · ${tr.s('autoDimTitle')}',
        categoryLabel: tr.s('catAppearance'),
        icon: BaquiaIcons.themeMode,
        keywords:
            'pantalla screen encendida wake lock oled dim atenuar completa fullscreen atras back salir movimiento',
        section: _ParkingSettingsSection.appearance,
      ),
      entry(
        title: tr.s('visibleChipsTitle'),
        categoryLabel: tr.s('catAppearance'),
        icon: BaquiaIcons.mapLayers,
        keywords:
            'chips capas layers orden order arrastrar drag spotify ochavas portones driveways reservas resaltar highlight',
        section: _ParkingSettingsSection.appearance,
      ),
      // 5. Contacts & Privacy
      entry(
        title: tr.s('cabaUsefulTitle'),
        categoryLabel: tr.s('catContactsLegal'),
        icon: BaquiaIcons.emergency,
        keywords:
            '147 911 107 103 grua acarreo whatsapp same policia defensa civil emergencia telefono',
        section: _ParkingSettingsSection.contactsPrivacy,
      ),
      entry(
        title: '${tr.s('privacySectionTitle')} · ${tr.s('legalSectionTitle')}',
        categoryLabel: tr.s('catContactsLegal'),
        icon: BaquiaIcons.privacy,
        keywords:
            'privacidad privacy politica fuentes legal mapillary gcba osm atribucion',
        section: _ParkingSettingsSection.contactsPrivacy,
      ),
      // 6. About & Ecosystem
      entry(
        title: '${tr.s('rateUsTitle')} · ${tr.s('ecosystemAppsTitle')}',
        categoryLabel: tr.s('catAboutEcosystem'),
        icon: BaquiaIcons.ecosystemApps,
        keywords:
            'valorar valoranos rate review play store baquia radar alarma estacionar ecosistema guia guide tutorial licencias',
        section: _ParkingSettingsSection.aboutEcosystem,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tr = ParkingStrings(_effectiveLang);
    return BaquiaSettingsHubScaffold(
      title: tr.s('settingsScreenTitle'),
      searchHint: tr.s('settingsSearchHint'),
      searchFieldKey: const ValueKey('settings-search-input'),
      noResultsTextBuilder: (q) => tr.s('settingsNoResults', {'query': q}),
      searchEntries: _buildSearchCatalog(context, tr),
      categories: [
        BaquiaSettingsCategoryItem(
          id: 'cloud',
          tileKey: const ValueKey('settings-hub-cloud'),
          icon: BaquiaIcons.cloudSignedOut,
          title: tr.s('catCloudOffline'),
          subtitle: _cloudOfflineSummary(tr),
          onTap: () =>
              _openSection(context, _ParkingSettingsSection.cloudOffline),
        ),
        BaquiaSettingsCategoryItem(
          id: 'alerts',
          tileKey: const ValueKey('settings-hub-alerts'),
          icon: BaquiaIcons.notifications,
          title: tr.s('catAlerts'),
          subtitle: _alertsSummary(tr),
          onTap: () => _openSection(context, _ParkingSettingsSection.alerts),
        ),
        BaquiaSettingsCategoryItem(
          id: 'vehicle',
          tileKey: const ValueKey('settings-hub-vehicle'),
          icon: BaquiaIcons.vehicleCar,
          title: tr.s('catVehicleMap'),
          subtitle: _vehicleMapSummary(tr),
          onTap: () =>
              _openSection(context, _ParkingSettingsSection.vehicleMap),
        ),
        BaquiaSettingsCategoryItem(
          id: 'appearance',
          tileKey: const ValueKey('settings-hub-appearance'),
          icon: BaquiaIcons.mapPalette,
          title: tr.s('catAppearance'),
          subtitle: _appearanceSummary(tr),
          onTap: () =>
              _openSection(context, _ParkingSettingsSection.appearance),
        ),
        BaquiaSettingsCategoryItem(
          id: 'contacts',
          tileKey: const ValueKey('settings-hub-contacts'),
          icon: BaquiaIcons.emergency,
          title: tr.s('catContactsLegal'),
          subtitle: _contactsPrivacySummary(tr),
          onTap: () =>
              _openSection(context, _ParkingSettingsSection.contactsPrivacy),
        ),
        BaquiaSettingsCategoryItem(
          id: 'about',
          tileKey: const ValueKey('settings-hub-about'),
          icon: BaquiaIcons.info,
          title: tr.s('catAboutEcosystem'),
          subtitle: tr.s('catAboutEcosystemSub'),
          onTap: () =>
              _openSection(context, _ParkingSettingsSection.aboutEcosystem),
        ),
      ],
    );
  }

  // =========================================================================
  // SUB-PAGE 1: APPEARANCE, LANGUAGE & INTERFACE (100% GPS_Alarm design)
  // =========================================================================
  List<Widget> _buildAppearanceChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    return [
      BaquiaSettingsSectionHeader(tr.s('secThemeAndDisplay')),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsDropdownTile<AppLanguagePreference>(
            icon: BaquiaIcons.language,
            title: tr.s('languageTitle'),
            dropdownKey: const ValueKey('settings-language-dropdown'),
            value: _languagePref,
            items: [
              DropdownMenuItem(
                value: AppLanguagePreference.system,
                child: Text(tr.s('langSystem')),
              ),
              DropdownMenuItem(
                value: AppLanguagePreference.es,
                child: Text(tr.s('langEs')),
              ),
              DropdownMenuItem(
                value: AppLanguagePreference.en,
                child: Text(tr.s('langEn')),
              ),
              DropdownMenuItem(
                value: AppLanguagePreference.pt,
                child: Text(tr.s('langPt')),
              ),
            ],
            onChanged: (next) {
              if (next == null) return;
              setState(() => _languagePref = next);
              _patch(StoredPreferences(language: next));
            },
          ),
          BaquiaSettingsDropdownTile<UnitSystem>(
            icon: BaquiaIcons.units,
            title: tr.s('unitSystemTitle'),
            dropdownKey: const ValueKey('settings-unit-system-dropdown'),
            value: _unitSystem,
            items: [
              DropdownMenuItem(
                value: UnitSystem.metric,
                child: Text(tr.s('unitMetric')),
              ),
              DropdownMenuItem(
                value: UnitSystem.imperial,
                child: Text(tr.s('unitImperial')),
              ),
            ],
            onChanged: (next) {
              if (next == null) return;
              setState(() => _unitSystem = next);
              _patch(StoredPreferences(unitSystem: next));
            },
          ),
          BaquiaSettingsSegmentedTile<ThemeModePref>(
            icon: BaquiaIcons.amoledDark,
            title: tr.s('themeModeTitle'),
            selected: _themeMode,
            segments: [
              ButtonSegment(
                value: ThemeModePref.system,
                label: Text(tr.s('themeSystem')),
              ),
              ButtonSegment(
                value: ThemeModePref.light,
                label: Text(tr.s('themeLight')),
              ),
              ButtonSegment(
                value: ThemeModePref.dark,
                label: Text(tr.s('themeDark')),
              ),
            ],
            onSelectionChanged: (next) {
              final isDarkNow = next == ThemeModePref.dark ||
                  (next == ThemeModePref.system &&
                      MediaQuery.platformBrightnessOf(context) ==
                          Brightness.dark);
              setState(() {
                _themeMode = next;
                _darkMode = isDarkNow;
              });
              _patch(StoredPreferences(themeMode: next, darkMode: isDarkNow));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-amoled-tile'),
            icon: BaquiaIcons.highContrast,
            title: tr.s('amoledTitle'),
            subtitle: tr.s('amoledSub'),
            value: _amoledBlack,
            onChanged: (v) {
              setState(() => _amoledBlack = v);
              _patch(StoredPreferences(amoledBlack: v));
            },
          ),
          BaquiaSettingsDropdownTile<KeepScreenOnMode>(
            icon: BaquiaIcons.keepScreenOn,
            title: tr.s('keepScreenOnTitle'),
            helperText: tr.s('keepScreenOnSub'),
            dropdownKey: const ValueKey('settings-keep-screen-dropdown'),
            value: _keepScreenOnMode,
            items: [
              DropdownMenuItem(
                value: KeepScreenOnMode.never,
                child: Text(tr.s('keepScreenNever')),
              ),
              DropdownMenuItem(
                value: KeepScreenOnMode.activeSession,
                child: Text(tr.s('keepScreenActive')),
              ),
              DropdownMenuItem(
                value: KeepScreenOnMode.charging,
                child: Text(tr.s('keepScreenCharging')),
              ),
              DropdownMenuItem(
                value: KeepScreenOnMode.always,
                child: Text(tr.s('keepScreenAlways')),
              ),
            ],
            onChanged: (next) {
              if (next == null) return;
              setState(() => _keepScreenOnMode = next);
              _patch(StoredPreferences(keepScreenOnMode: next));
            },
          ),
          BaquiaSettingsDropdownTile<int>(
            icon: BaquiaIcons.screenDim,
            title: tr.s('autoDimTitle'),
            helperText: tr.s('autoDimSub'),
            dropdownKey: const ValueKey('settings-autodim-dropdown'),
            value: _autoDimPresets.contains(_autoDimSeconds)
                ? _autoDimSeconds
                : 0,
            items: [
              for (final sec in _autoDimPresets)
                DropdownMenuItem(
                  value: sec,
                  child: Text(
                    sec == 0
                        ? tr.s('autoDimOff')
                        : tr.s('autoDimSec', {'sec': sec}),
                  ),
                ),
            ],
            onChanged: (sec) {
              if (sec == null) return;
              setState(() => _autoDimSeconds = sec);
              _patch(StoredPreferences(autoDimSeconds: sec));
            },
          ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('secAccessibilityControls'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsSegmentedTile<UiScale>(
            icon: BaquiaIcons.textSize,
            title: tr.s('uiScaleTitle'),
            selected: _uiScale,
            segments: [
              ButtonSegment(
                value: UiScale.normal,
                label: Text(tr.s('uiScaleNormal')),
              ),
              ButtonSegment(
                value: UiScale.large,
                label: Text(tr.s('uiScaleLarge')),
              ),
              ButtonSegment(
                value: UiScale.xlarge,
                label: Text(tr.s('uiScaleXLarge')),
              ),
            ],
            onSelectionChanged: (next) {
              setState(() => _uiScale = next);
              _patch(StoredPreferences(uiScale: next));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-high-contrast-tile'),
            icon: BaquiaIcons.colorFilter,
            title: tr.s('highContrastTitle'),
            subtitle: tr.s('highContrastSub'),
            value: _highContrast,
            onChanged: (v) {
              setState(() => _highContrast = v);
              _patch(StoredPreferences(highContrast: v));
            },
          ),
          BaquiaSettingsSwitchTile(
            icon: BaquiaIcons.visualClarity,
            title: tr.s('colorblindTitle'),
            subtitle: tr.s('colorblindSub'),
            value: _colorblindFriendly,
            onChanged: (v) {
              setState(() => _colorblindFriendly = v);
              _patch(StoredPreferences(colorblindFriendly: v));
            },
          ),
          BaquiaSettingsSwitchTile(
            icon: BaquiaIcons.highlightArea,
            title: tr.s('highlightSelectedTitle'),
            subtitle: tr.s('highlightSelectedSub'),
            value: _highlightSelected,
            onChanged: (v) {
              setState(() => _highlightSelected = v);
              _patch(StoredPreferences(highlightSelectedElement: v));
            },
          ),
          BaquiaSettingsSwitchTile(
            icon: BaquiaIcons.reduceMotion,
            title: tr.s('reducedMotionTitle'),
            subtitle: tr.s('reducedMotionSub'),
            value: _reducedMotion,
            onChanged: (v) {
              setState(() => _reducedMotion = v);
              _patch(StoredPreferences(reducedMotion: v));
            },
          ),
          if (widget.onToggleFullscreen != null)
            BaquiaSettingsSwitchTile(
              key: const ValueKey('settings-fullscreen-tile'),
              icon: BaquiaIcons.fullscreenHud,
              title: tr.s('fullscreenSettingTitle'),
              subtitle: tr.s('fullscreenSettingSub'),
              value: _isFullscreen,
              onChanged: (_) {
                setState(() => _isFullscreen = !_isFullscreen);
                widget.onToggleFullscreen!.call();
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
            ),
          BaquiaSettingsOutlinedDropdownTile<BackExitBehavior>(
            icon: BaquiaIcons.backExit,
            title: tr.s('backExitTitle'),
            subtitle: tr.s('backExitSub'),
            dropdownKey: const ValueKey('settings-back-exit-dropdown'),
            value: _backExitBehavior,
            items: [
              DropdownMenuItem(
                value: BackExitBehavior.doubleTap,
                child: Text(tr.s('backExitDoubleTap')),
              ),
              DropdownMenuItem(
                value: BackExitBehavior.confirmDialog,
                child: Text(tr.s('backExitConfirm')),
              ),
              DropdownMenuItem(
                value: BackExitBehavior.instant,
                child: Text(tr.s('backExitInstant')),
              ),
            ],
            onChanged: (next) {
              if (next == null) return;
              setState(() => _backExitBehavior = next);
              _patch(StoredPreferences(backExitBehavior: next));
            },
          ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('visibleChipsTitle'),
        topSpacing: 16,
      ),
      BaquiaReorderableChecklistCard<LayerChipKey>(
        title: tr.s('chipsOrderTitle', {
          'visible': _visibleLayerChips.length,
          'total': LayerChipKey.values.length,
        }),
        subtitle: tr.s('visibleChipsSub'),
        items: _layerChipOrder,
        itemKeyPrefix: 'layer-chip',
        itemIdBuilder: (chip) => chip.name,
        labelBuilder: (chip) => localizeLayerChipLabel(chip, _effectiveLang),
        isChecked: _visibleLayerChips.contains,
        onToggle: (chip, _) => _toggleVisibleChip(chip),
        onReorder: _reorderChip,
        dragHandleTooltip: tr.s('dragHandleTooltip'),
        moveUpLabel: switch (_effectiveLang) {
          AppLang.en => 'Move up',
          AppLang.pt => 'Mover para cima',
          AppLang.es => 'Subir',
        },
        moveDownLabel: switch (_effectiveLang) {
          AppLang.en => 'Move down',
          AppLang.pt => 'Mover para baixo',
          AppLang.es => 'Bajar',
        },
        resetButtonLabel: tr.s('resetChipOrderBtn'),
        resetButtonKey: const ValueKey('settings-layer-chips-reset-btn'),
        onResetOrder: _resetChipOrder,
      ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 2: REMINDERS & ALARMS (100% GPS_Alarm layout)
  // =========================================================================
  List<Widget> _buildAlertsChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    final isCustomized = isAlertProfileCustomized(_alertProfiles, _alertProfile);
    final notifOk = _notifPermission ?? false;
    final exactOk = _exactAlarmGranted ?? false;
    final hasCustomToneUri =
        _alarmToneUri != null && _alarmToneUri!.trim().isNotEmpty;
    final activeToneDisplay = hasCustomToneUri
        ? (_alarmToneLabel?.trim().isNotEmpty == true
            ? _alarmToneLabel!.trim()
            : _alarmToneUri!.trim())
        : tr.s('alarmToneSystemDefault', {
            'preset': _presetToneLabel(tr, _alarmTone),
          });

    return [
      BaquiaAlertProfilesCard<AlertProfile>(
        title: tr.s('alertProfileTitle'),
        subtitle: tr.s('alertProfileHelperHint'),
        selectedProfile: _alertProfile,
        customizedBadgeLabel:
            isCustomized ? tr.s('alertProfileCustomizedBadge') : null,
        segments: [
          ButtonSegment(
            value: AlertProfile.soft,
            label: Text(tr.s('profileSoft')),
          ),
          ButtonSegment(
            value: AlertProfile.medium,
            label: Text(tr.s('profileMedium')),
          ),
          ButtonSegment(
            value: AlertProfile.intense,
            label: Text(tr.s('profileIntense')),
          ),
        ],
        onSelectProfile: _applyAlertProfile,
        testButtonLabel: tr.s('testAlarmBtn'),
        testButtonKey: const ValueKey('settings-test-alarm-btn'),
        onTestProfile: _testingAlarm ? null : () => _handleTestAlarm(tr),
        extraChild: _testAudioActive
            ? Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('settings-stop-test-alarm-btn'),
                  onPressed: _handleStopTestAlarm,
                  icon: const Icon(BaquiaIcons.stopCircle, size: 18),
                  label: Text(tr.s('stopTestAlarmBtn')),
                ),
              )
            : null,
        saveButtonLabel: tr.s('saveAlertProfileBtn'),
        saveButtonKey: const ValueKey('save-alert-profile-btn'),
        onSaveProfile: () => _saveActiveAlertProfile(tr),
        resetButtonLabel: tr.s('resetAlertProfileBtn'),
        resetButtonKey: const ValueKey('reset-alert-profile-btn'),
        onResetProfile: () => _resetAlertProfiles(tr, all: false),
        resetAllButtonLabel: tr.s('resetAllAlertProfilesBtn'),
        resetAllButtonKey: const ValueKey('reset-all-alert-profiles-btn'),
        onResetAllProfiles: () => _resetAlertProfiles(tr, all: true),
      ),
      BaquiaSettingsSectionHeader(
        tr.s('secAlarmSoundVoice'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          BaquiaTonePickerTile<AlarmTone>(
            title: tr.s('alarmToneTitle'),
            activeToneLabel: activeToneDisplay,
            phoneTonesLabel: tr.s('phoneTonesBtn'),
            audioFileLabel: tr.s('songAudioBtn'),
            defaultButtonLabel: tr.s('toneResetDefaultBtn'),
            hasCustomTone: hasCustomToneUri,
            enabled: !_vibrationOnly,
            phoneTonesButtonKey: const ValueKey('settings-phone-tones-btn'),
            audioFileButtonKey: const ValueKey('settings-audio-file-btn'),
            resetButtonKey: const ValueKey('settings-tone-default-btn'),
            onPickSystemRingtone: () => _handlePickSystemRingtone(tr),
            onPickLocalAudioFile: () => _handlePickLocalAudioFile(tr),
            onResetDefaultTone: () => _handleResetDefaultTone(tr),
            presetHelperLabel: tr.s('alarmTonePresetLabel'),
            presetDropdownKey: const ValueKey('settings-alarm-tone-dropdown'),
            presetValue: _alarmTone,
            presetItems: [
              DropdownMenuItem(
                value: AlarmTone.defaultTone,
                child: Text(tr.s('toneDefault')),
              ),
              DropdownMenuItem(
                value: AlarmTone.chime,
                child: Text(tr.s('toneChime')),
              ),
              DropdownMenuItem(
                value: AlarmTone.bell,
                child: Text(tr.s('toneBell')),
              ),
              DropdownMenuItem(
                value: AlarmTone.urgent,
                child: Text(tr.s('toneUrgent')),
              ),
            ],
            onPresetChanged: (next) {
              if (next != null) _patchAlertProfileField(alarmTone: next);
            },
          ),
          if (!_vibrationOnly)
            BaquiaSettingsSliderTile(
              icon: BaquiaIcons.alarmVolume,
              title: tr.s('alarmVolumeTitle'),
              valueLabel: '${(_alarmVolume * 100).round()}%',
              sliderKey: const ValueKey('settings-alarm-volume-slider'),
              value: _alarmVolume.clamp(0.1, 1.0),
              min: 0.1,
              max: 1.0,
              divisions: 9,
              onChanged: (v) {
                final snapped = double.parse(v.toStringAsFixed(2));
                setState(() => _alarmVolume = snapped);
              },
              onChangeEnd: (v) {
                final snapped = double.parse(v.toStringAsFixed(2));
                _patchAlertProfileField(alarmVolume: snapped);
              },
            ),
          if (!_vibrationOnly)
            BaquiaSettingsSliderTile(
              icon: BaquiaIcons.volumeFadeIn,
              title: tr.s('fadeInTitle'),
              valueLabel: _fadeInSeconds == 0
                  ? '0 s'
                  : tr.s('fadeInValue', {'sec': _fadeInSeconds}),
              sliderKey: const ValueKey('settings-fade-in-slider'),
              value: _fadeInSeconds.toDouble().clamp(0, 60),
              min: 0,
              max: 60,
              divisions: 12,
              onChanged: (v) => setState(() => _fadeInSeconds = v.round()),
              onChangeEnd: (v) =>
                  _patchAlertProfileField(fadeInSeconds: v.round()),
            ),
          BaquiaSettingsDropdownTile<VibrationPattern>(
            icon: BaquiaIcons.vibration,
            title: tr.s('vibrationPatternTitle'),
            dropdownKey: const ValueKey('settings-vibration-pattern-dropdown'),
            value: _vibrationPattern,
            items: [
              DropdownMenuItem(
                value: VibrationPattern.off,
                child: Text(tr.s('vibOff')),
              ),
              DropdownMenuItem(
                value: VibrationPattern.gentle,
                child: Text(tr.s('vibGentle')),
              ),
              DropdownMenuItem(
                value: VibrationPattern.rapidPulses,
                child: Text(tr.s('vibRapid')),
              ),
              DropdownMenuItem(
                value: VibrationPattern.continuous,
                child: Text(tr.s('vibContinuous')),
              ),
              DropdownMenuItem(
                value: VibrationPattern.intense,
                child: Text(tr.s('vibIntense')),
              ),
            ],
            onChanged: (next) {
              if (next != null) {
                _patchAlertProfileField(vibrationPattern: next);
              }
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-vibration-only-tile'),
            icon: BaquiaIcons.doNotDisturb,
            title: tr.s('vibrationOnlyTitle'),
            subtitle: tr.s('vibrationOnlySub'),
            value: _vibrationOnly,
            onChanged: (v) => _patchAlertProfileField(vibrationOnly: v),
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-sound-alerts-tile'),
            icon: BaquiaIcons.alarmVolume,
            title: tr.s('soundAlertsTitle'),
            subtitle: tr.s('soundAlertsSub'),
            value: _soundAlerts,
            enabled: !_vibrationOnly,
            onChanged: (v) => _patchAlertProfileField(soundAlerts: v),
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-haptic-alerts-tile'),
            icon: BaquiaIcons.devicePhone,
            title: tr.s('hapticAlertsTitle'),
            subtitle: tr.s('hapticAlertsSub'),
            value: _hapticAlerts,
            onChanged: (v) => _patchAlertProfileField(hapticAlerts: v),
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-pause-music-tile'),
            icon: BaquiaIcons.muteSound,
            title: tr.s('pauseMusicTitle'),
            subtitle: tr.s('pauseMusicSub'),
            value: _pauseMusicOnAlarm,
            enabled: !_vibrationOnly,
            onChanged: (v) {
              setState(() => _pauseMusicOnAlarm = v);
              _patch(StoredPreferences(pauseMusicOnAlarm: v));
            },
          ),
          BaquiaSettingsDropdownTile<DuringCallBehavior>(
            icon: BaquiaIcons.duringCall,
            title: tr.s('duringCallTitle'),
            dropdownKey: const ValueKey('settings-during-call-dropdown'),
            value: _duringCallBehavior,
            items: [
              DropdownMenuItem(
                value: DuringCallBehavior.vibrateOnly,
                child: Text(tr.s('duringCallVibrateOnly')),
              ),
              DropdownMenuItem(
                value: DuringCallBehavior.softInEar,
                child: Text(tr.s('duringCallSoftInEar')),
              ),
              DropdownMenuItem(
                value: DuringCallBehavior.normal,
                child: Text(tr.s('duringCallNormal')),
              ),
            ],
            onChanged: (next) {
              if (next == null) return;
              setState(() => _duringCallBehavior = next);
              _patch(StoredPreferences(duringCallBehavior: next));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-tts-tile'),
            icon: BaquiaIcons.ttsVoice,
            title: tr.s('ttsAlertsTitle'),
            subtitle: tr.s('ttsAlertsSub'),
            value: _ttsAlerts,
            onChanged: (v) => _patchAlertProfileField(ttsAlerts: v),
          ),
          if (_ttsAlerts)
            BaquiaSettingsSliderTile(
              icon: BaquiaIcons.ttsSpeechRate,
              title: tr.s('ttsSpeechRateTitle'),
              valueLabel: tr.s('ttsSpeechRateValue', {
                'rate': _ttsSpeechRate.toStringAsFixed(2),
              }),
              sliderKey: const ValueKey('settings-tts-rate-slider'),
              value: _ttsSpeechRate,
              min: 0.75,
              max: 1.4,
              divisions: 13,
              onChanged: (v) {
                final snapped = (v * 20).round() / 20.0;
                setState(() => _ttsSpeechRate = snapped);
                _patch(StoredPreferences(ttsSpeechRate: snapped));
              },
            ),
          if (_ttsAlerts)
            BaquiaSettingsActionTile(
              key: const ValueKey('settings-tts-voice-tile'),
              icon: BaquiaIcons.voiceChat,
              title: tr.s('ttsVoiceTitle'),
              subtitle: _ttsVoiceName?.trim().isNotEmpty == true
                  ? _ttsVoiceName!.trim()
                  : tr.s('ttsVoiceSystemDefault'),
              onTap: () => _handlePickTtsVoice(context, tr),
            ),
          if (_ttsAlerts)
            BaquiaSettingsSwitchTile(
              key: const ValueKey('settings-tts-ducking-tile'),
              icon: BaquiaIcons.spatialAudioOff,
              title: tr.s('ttsAudioDuckingTitle'),
              subtitle: tr.s('ttsAudioDuckingSub'),
              value: _ttsAudioDucking,
              onChanged: (v) {
                setState(() => _ttsAudioDucking = v);
                _patch(StoredPreferences(ttsAudioDucking: v));
              },
            ),
          if (_ttsAlerts)
            BaquiaSettingsDropdownTile<TtsAudioChannel>(
              icon: BaquiaIcons.speakerOutput,
              title: tr.s('ttsAudioChannelTitle'),
              dropdownKey: const ValueKey('settings-tts-channel-dropdown'),
              value: _ttsAudioChannel,
              items: [
                DropdownMenuItem(
                  value: TtsAudioChannel.navigation,
                  child: Text(tr.s('ttsChannelNav')),
                ),
                DropdownMenuItem(
                  value: TtsAudioChannel.media,
                  child: Text(tr.s('ttsChannelMedia')),
                ),
                DropdownMenuItem(
                  value: TtsAudioChannel.alarm,
                  child: Text(tr.s('ttsChannelAlarm')),
                ),
              ],
              onChanged: (next) {
                if (next == null) return;
                setState(() => _ttsAudioChannel = next);
                _patch(StoredPreferences(ttsAudioChannel: next));
              },
            ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('secParkingScheduleRules'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsSwitchTile(
            icon: BaquiaIcons.alarmAdd,
            title: tr.s('autoReminderTitle'),
            subtitle: tr.s('autoReminderSub'),
            value: _remEnabled,
            onChanged: (v) {
              setState(() => _remEnabled = v);
              _patch(StoredPreferences(remEnabled: v));
            },
          ),
          BaquiaSettingsDropdownTile<int>(
            icon: BaquiaIcons.clockTime,
            title: tr.s('defaultStayTitle', {'hours': _stayHours}),
            dropdownKey: const ValueKey('settings-stay-hours-dropdown'),
            value: _stayPresets.contains(_stayHours) ? _stayHours : 3,
            items: [
              for (final h in _stayPresets)
                DropdownMenuItem(value: h, child: Text('$h h')),
            ],
            onChanged: (h) {
              if (h == null) return;
              setState(() => _stayHours = h);
              _patch(StoredPreferences(stayHours: h));
            },
          ),
          BaquiaSettingsDropdownTile<int>(
            icon: BaquiaIcons.timer,
            title: tr.s('defaultLeadTitle', {'min': _remLeadMin}),
            dropdownKey: const ValueKey('settings-lead-min-dropdown'),
            value: _leadPresets.contains(_remLeadMin) ? _remLeadMin : 30,
            items: [
              for (final m in _leadPresets)
                DropdownMenuItem(value: m, child: Text('$m min')),
            ],
            onChanged: (m) {
              if (m == null) return;
              setState(() => _remLeadMin = m);
              _patch(StoredPreferences(remLeadMin: m));
            },
          ),
          BaquiaChipGroupTile<int>(
            icon: BaquiaIcons.snooze,
            title: tr.s('snoozeDurationTitle'),
            subtitle: tr.s('snoozeDurationSub'),
            selectedValue: _snoozePresets.contains(_snoozeMinutes)
                ? _snoozeMinutes
                : 10,
            options: [
              for (final mins in _snoozePresets)
                BaquiaChipOption(
                  value: mins,
                  label: '$mins min',
                  chipKey: ValueKey('settings-snooze-$mins'),
                ),
            ],
            onSelected: (mins) {
              setState(() => _snoozeMinutes = mins);
              _patch(StoredPreferences(snoozeMinutes: mins));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-night-quiet-tile'),
            icon: BaquiaIcons.nightQuietHours,
            title: tr.s('nightQuietModeTitle'),
            subtitle: tr.s('nightQuietModeSub'),
            value: _nightQuietModeEnabled,
            onChanged: (v) {
              setState(() => _nightQuietModeEnabled = v);
              _patch(StoredPreferences(nightQuietModeEnabled: v));
            },
          ),
          if (_nightQuietModeEnabled)
            BaquiaDualDropdownTile<int>(
              icon: BaquiaIcons.clockTime,
              title: tr.s('nightQuietRangeTitle'),
              firstLabel: tr.s('nightQuietFromLabel'),
              firstDropdownKey:
                  const ValueKey('settings-night-quiet-start-dropdown'),
              firstValue: _nightQuietStartHour.clamp(0, 23),
              firstItems: [
                for (final hr in _hours24)
                  DropdownMenuItem(value: hr, child: Text(_fmtHour(hr))),
              ],
              onFirstChanged: (hr) {
                if (hr == null) return;
                setState(() => _nightQuietStartHour = hr);
                _patch(StoredPreferences(nightQuietStartHour: hr));
              },
              secondLabel: tr.s('nightQuietToLabel'),
              secondDropdownKey:
                  const ValueKey('settings-night-quiet-end-dropdown'),
              secondValue: _nightQuietEndHour.clamp(0, 23),
              secondItems: [
                for (final hr in _hours24)
                  DropdownMenuItem(value: hr, child: Text(_fmtHour(hr))),
              ],
              onSecondChanged: (hr) {
                if (hr == null) return;
                setState(() => _nightQuietEndHour = hr);
                _patch(StoredPreferences(nightQuietEndHour: hr));
              },
            ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-escalated-reminders-tile'),
            icon: BaquiaIcons.escalatedRepeat,
            title: tr.s('escalatedRemindersTitle'),
            subtitle: tr.s('escalatedRemindersSub'),
            value: _escalatedReminders,
            onChanged: (v) {
              setState(() => _escalatedReminders = v);
              _patch(StoredPreferences(escalatedReminders: v));
            },
          ),
          if (_escalatedReminders)
            BaquiaSettingsDropdownTile<int>(
              icon: BaquiaIcons.stopwatch,
              title: tr.s('secondaryLeadTitle'),
              value: _secondaryLeadPresets.contains(_secondaryLeadMin)
                  ? _secondaryLeadMin
                  : 10,
              items: [
                for (final m in _secondaryLeadPresets)
                  DropdownMenuItem(value: m, child: Text('$m min')),
              ],
              onChanged: (m) {
                if (m == null) return;
                setState(() => _secondaryLeadMin = m);
                _patch(StoredPreferences(secondaryLeadMin: m));
              },
            ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-night-before-tile'),
            icon: BaquiaIcons.nightAheadAlert,
            title: tr.s('nightBeforeAlertTitle'),
            subtitle: tr.s('nightBeforeAlertSub'),
            value: _nightBeforeAlertEnabled,
            onChanged: (v) {
              setState(() => _nightBeforeAlertEnabled = v);
              _patch(StoredPreferences(nightBeforeAlertEnabled: v));
            },
          ),
          if (_nightBeforeAlertEnabled)
            BaquiaSettingsDropdownTile<int>(
              icon: BaquiaIcons.clockTime,
              title: tr.s('nightBeforeHourLabel'),
              value: _nightHourPresets.contains(_nightBeforeAlertHour)
                  ? _nightBeforeAlertHour
                  : 21,
              items: [
                for (final hr in _nightHourPresets)
                  DropdownMenuItem(value: hr, child: Text('$hr:00')),
              ],
              onChanged: (hr) {
                if (hr == null) return;
                setState(() => _nightBeforeAlertHour = hr);
                _patch(StoredPreferences(nightBeforeAlertHour: hr));
              },
            ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-bt-car-tile'),
            icon: BaquiaIcons.bluetoothConnected,
            title: tr.s('btCarReminderTitle'),
            subtitle: tr.s('btCarReminderSub'),
            value: _btCarDisconnectReminder,
            onChanged: (v) async {
              if (v) {
                final granted = await widget.alarmService
                    .requestBluetoothConnectPermission();
                if (!context.mounted) return;
                if (!granted) {
                  final deniedMsg = switch (_effectiveLang) {
                    AppLang.en =>
                      'Bluetooth permission is required to detect car disconnect.',
                    AppLang.pt =>
                      'É necessária permissão de Bluetooth para detectar a desconexão do carro.',
                    AppLang.es =>
                      'Necesitamos permiso de Bluetooth para detectar cuando desconectás el auto.',
                  };
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(deniedMsg),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                  return;
                }
              }
              setState(() => _btCarDisconnectReminder = v);
              _patch(StoredPreferences(btCarDisconnectReminder: v));
            },
          ),
          if (_btCarDisconnectReminder)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _btDeviceController,
                    maxLength: 60,
                    decoration: InputDecoration(
                      isDense: true,
                      counterText: '',
                      labelText: tr.s('btCarDeviceLabel'),
                      hintText: tr.s('btCarDeviceHint'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (v) {
                      _patch(StoredPreferences(btCarDeviceName: v.trim()));
                    },
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const ValueKey('settings-bt-pick-paired-btn'),
                      onPressed: () async {
                        final granted = await widget.alarmService
                            .requestBluetoothConnectPermission();
                        if (!context.mounted) return;
                        if (!granted) {
                          final deniedMsg = switch (_effectiveLang) {
                            AppLang.en =>
                              'Grant Nearby Devices / Bluetooth permission in Android to list paired cars.',
                            AppLang.pt =>
                              'Conceda permissão de Dispositivos Próximos / Bluetooth no Android para listar carros pareados.',
                            AppLang.es =>
                              'Habilitá el permiso de Dispositivos cercanos / Bluetooth en Android para listar autos vinculados.',
                          };
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(deniedMsg),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          return;
                        }
                        final devices = await BaquiaAndroidEngine()
                            .listBondedBluetoothDevices();
                        if (!context.mounted) return;
                        if (devices.isEmpty) {
                          final emptyMsg = switch (_effectiveLang) {
                            AppLang.en =>
                              'No paired Bluetooth devices found (check Android Bluetooth permissions).',
                            AppLang.pt =>
                              'Nenhum dispositivo Bluetooth pareado encontrado (verifique as permissões no Android).',
                            AppLang.es =>
                              'No se encontraron dispositivos Bluetooth vinculados (revisá permisos en Android).',
                          };
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(emptyMsg),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          return;
                        }
                        final chosen = await showDialog<String>(
                          context: context,
                          builder: (dCtx) => SimpleDialog(
                            title: Text(tr.s('btCarDeviceLabel')),
                            children: [
                              for (final d in devices)
                                SimpleDialogOption(
                                  onPressed: () =>
                                      Navigator.of(dCtx).pop(d.name),
                                  child: Text(
                                    d.name.isNotEmpty ? d.name : d.address,
                                  ),
                                ),
                            ],
                          ),
                        );
                        if (chosen != null && chosen.trim().isNotEmpty) {
                          _btDeviceController.text = chosen.trim();
                          _patch(
                            StoredPreferences(btCarDeviceName: chosen.trim()),
                          );
                        }
                      },
                      icon: const Icon(BaquiaIcons.bluetoothSearch, size: 16),
                      label: Text(
                        switch (_effectiveLang) {
                          AppLang.en => 'Pick paired Bluetooth device',
                          AppLang.pt => 'Escolher dispositivo Bluetooth pareado',
                          AppLang.es => 'Elegir dispositivo Bluetooth vinculado',
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-note-photo-tile'),
            icon: BaquiaIcons.cameraPhoto,
            title: tr.s('promptNotePhotoTitle'),
            subtitle: tr.s('promptNotePhotoSub'),
            value: _promptParkingNotePhoto,
            onChanged: (v) {
              setState(() => _promptParkingNotePhoto = v);
              _patch(StoredPreferences(promptParkingNotePhoto: v));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-auto-ics-tile'),
            icon: BaquiaIcons.calendar,
            title: tr.s('autoCalendarIcsTitle'),
            subtitle: tr.s('autoCalendarIcsSub'),
            value: _autoOfferCalendarIcs,
            onChanged: (v) {
              setState(() => _autoOfferCalendarIcs = v);
              _patch(StoredPreferences(autoOfferCalendarIcs: v));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-confirm-finish-tile'),
            icon: BaquiaIcons.checkOk,
            title: tr.s('confirmFinishTitle'),
            subtitle: tr.s('confirmFinishSub'),
            value: _confirmFinishSession,
            onChanged: (v) {
              setState(() => _confirmFinishSession = v);
              _patch(StoredPreferences(confirmFinishSession: v));
            },
          ),
        ],
      ),
      const SizedBox(height: 16),
      BaquiaDiagnosticsCard(
        title: tr.s('androidPermissionsTitle'),
        rows: [
          BaquiaDiagnosticRow(
            icon: notifOk
                ? BaquiaIcons.checkOk
                : BaquiaIcons.warning,
            label: tr.s('diagNotifLabel'),
            statusText:
                notifOk ? tr.s('diagStatusOk') : tr.s('diagStatusPending'),
            tone: notifOk
                ? BaquiaDiagnosticStatusTone.ok
                : BaquiaDiagnosticStatusTone.warning,
            onTap: notifOk
                ? null
                : () async {
                    await widget.alarmService.requestNotificationPermission();
                    await _refreshAndroidPermissions();
                  },
          ),
          BaquiaDiagnosticRow(
            icon: exactOk ? BaquiaIcons.checkOk : BaquiaIcons.clockTime,
            label: tr.s('diagExactAlarmLabel'),
            statusText:
                exactOk ? tr.s('diagStatusOk') : tr.s('diagStatusOptional'),
            tone: exactOk
                ? BaquiaDiagnosticStatusTone.ok
                : BaquiaDiagnosticStatusTone.warning,
            onTap: exactOk
                ? null
                : () async {
                    await widget.alarmService.openExactAlarmSettings();
                    await _refreshAndroidPermissions();
                  },
          ),
        ],
      ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 3: VEHICLE, RESIDENT MIBA 300M & MAP (100% GPS_Alarm design)
  // =========================================================================
  List<Widget> _buildVehicleMapChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    return [
      BaquiaSettingsSectionHeader(tr.s('secVehicleAndNav')),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsSegmentedTile<VehicleProfile>(
            icon: BaquiaIcons.vehicleCar,
            title: tr.s('vehicleProfileTitle'),
            subtitle: tr.s('vehicleProfileSub'),
            selected: _vehicleProfile,
            segments: [
              ButtonSegment(
                value: VehicleProfile.car,
                label: Text(tr.s('vehicleCar')),
              ),
              ButtonSegment(
                value: VehicleProfile.moto,
                label: Text(tr.s('vehicleMoto')),
              ),
              ButtonSegment(
                value: VehicleProfile.utility,
                label: Text(tr.s('vehicleUtility')),
              ),
            ],
            onSelectionChanged: (next) {
              setState(() => _vehicleProfile = next);
              _patch(StoredPreferences(vehicleProfile: next));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-apply-vehicle-tile'),
            icon: BaquiaIcons.filter,
            title: tr.s('applyVehicleProfileTitle'),
            subtitle: tr.s('applyVehicleProfileSub'),
            value: _applyVehicleProfileToMap,
            onChanged: (v) {
              setState(() => _applyVehicleProfileToMap = v);
              _patch(StoredPreferences(applyVehicleProfileToMap: v));
            },
          ),
          BaquiaSettingsDropdownTile<PreferredNavApp>(
            icon: BaquiaIcons.navigateExternal,
            title: tr.s('preferredNavAppTitle'),
            helperText: tr.s('preferredNavAppSub'),
            dropdownKey: const ValueKey('settings-navapp-dropdown'),
            value: _preferredNavApp,
            items: [
              DropdownMenuItem(
                value: PreferredNavApp.ask,
                child: Text(tr.s('navAppAsk')),
              ),
              DropdownMenuItem(
                value: PreferredNavApp.googleMaps,
                child: Text(tr.s('navAppGoogle')),
              ),
              DropdownMenuItem(
                value: PreferredNavApp.waze,
                child: Text(tr.s('navAppWaze')),
              ),
              DropdownMenuItem(
                value: PreferredNavApp.organicMaps,
                child: Text(tr.s('navAppOrganic')),
              ),
              DropdownMenuItem(
                value: PreferredNavApp.osmand,
                child: Text(tr.s('navAppOsmand')),
              ),
            ],
            onChanged: (next) {
              if (next == null) return;
              setState(() => _preferredNavApp = next);
              _patch(StoredPreferences(preferredNavApp: next));
            },
          ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('idealParkingTitle'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-prefer-free-tile'),
            icon: BaquiaIcons.savings,
            title: tr.s('preferFreeTitle'),
            subtitle: tr.s('preferFreeSub'),
            value: _preferFreeOverMetered,
            onChanged: (v) {
              setState(() => _preferFreeOverMetered = v);
              _patch(StoredPreferences(preferFreeOverMetered: v));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-avoid-night-crime-tile'),
            icon: BaquiaIcons.shield,
            title: tr.s('avoidNightCrimeTitle'),
            subtitle: tr.s('avoidNightCrimeSub'),
            value: _avoidNightCrimeZones,
            onChanged: (v) {
              setState(() => _avoidNightCrimeZones = v);
              _patch(StoredPreferences(avoidNightCrimeZones: v));
            },
          ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-weather-rain-tile'),
            icon: BaquiaIcons.weatherDrop,
            title: tr.s('weatherRainAlertTitle'),
            subtitle: tr.s('weatherRainMinLabel'),
            value: _weatherRainAlertEnabled,
            onChanged: (v) {
              setState(() => _weatherRainAlertEnabled = v);
              _patch(StoredPreferences(weatherRainAlertEnabled: v));
            },
          ),
          if (_weatherRainAlertEnabled)
            BaquiaSettingsDropdownTile<int>(
              icon: BaquiaIcons.weatherRain,
              title: tr.s('weatherRainMinLabel'),
              value: _rainMmPresets.contains(_weatherRainMinMm)
                  ? _weatherRainMinMm
                  : 3,
              items: [
                for (final mm in _rainMmPresets)
                  DropdownMenuItem(value: mm, child: Text('$mm mm')),
              ],
              onChanged: (mm) {
                if (mm == null) return;
                setState(() => _weatherRainMinMm = mm);
                _patch(StoredPreferences(weatherRainMinMm: mm));
              },
            ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-weather-wind-tile'),
            icon: BaquiaIcons.weatherWind,
            title: tr.s('weatherWindAlertTitle'),
            subtitle: tr.s('weatherWindMinLabel'),
            value: _weatherWindAlertEnabled,
            onChanged: (v) {
              setState(() => _weatherWindAlertEnabled = v);
              _patch(StoredPreferences(weatherWindAlertEnabled: v));
            },
          ),
          if (_weatherWindAlertEnabled)
            BaquiaSettingsDropdownTile<int>(
              icon: BaquiaIcons.windTurbine,
              title: tr.s('weatherWindMinLabel'),
              value: _windKmhPresets.contains(_weatherWindMinKmh)
                  ? _weatherWindMinKmh
                  : 45,
              items: [
                for (final kmh in _windKmhPresets)
                  DropdownMenuItem(value: kmh, child: Text('$kmh km/h')),
              ],
              onChanged: (kmh) {
                if (kmh == null) return;
                setState(() => _weatherWindMinKmh = kmh);
                _patch(StoredPreferences(weatherWindMinKmh: kmh));
              },
            ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-blinkay-budget-tile'),
            icon: BaquiaIcons.paymentRates,
            title: tr.s('blinkayBudgetTitle'),
            subtitle: tr.s('blinkayBudgetSub'),
            value: _blinkayBudgetAlertEnabled,
            onChanged: (v) {
              setState(() => _blinkayBudgetAlertEnabled = v);
              _patch(StoredPreferences(blinkayBudgetAlertEnabled: v));
            },
          ),
          if (_blinkayBudgetAlertEnabled)
            BaquiaSettingsDropdownTile<int>(
              icon: BaquiaIcons.moneyRate,
              title: tr.s('blinkayBudgetMaxLabel'),
              value: _budgetArsPresets.contains(_blinkayMaxBudgetArs)
                  ? _blinkayMaxBudgetArs
                  : 3000,
              items: [
                for (final ars in _budgetArsPresets)
                  DropdownMenuItem(value: ars, child: Text('\$$ars')),
              ],
              onChanged: (ars) {
                if (ars == null) return;
                setState(() => _blinkayMaxBudgetArs = ars);
                _patch(StoredPreferences(blinkayMaxBudgetArs: ars));
              },
            ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('secMibaAndMap'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-resident-miba-tile'),
            icon: BaquiaIcons.homePlace,
            title: tr.s('residentMibaTitle'),
            subtitle: tr.s('residentMibaSub'),
            value: _residentMibaEnabled,
            onChanged: (v) {
              setState(() => _residentMibaEnabled = v);
              _patch(StoredPreferences(residentMibaEnabled: v));
            },
          ),
          if (_residentMibaEnabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (_residentMibaLat != null && _residentMibaLng != null)
                        ? tr.s('residentMibaSaved', {
                            'label': _residentMibaLabel ??
                                formatCoordinates(
                                  _residentMibaLat!,
                                  _residentMibaLng!,
                                  format: _coordinateFormat,
                                ),
                          })
                        : tr.s('residentMibaNotSet'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (widget.onSetResidentMibaHere != null)
                        FilledButton.tonalIcon(
                          key: const ValueKey('settings-miba-set-btn'),
                          onPressed: () async {
                            final pt = await widget.onSetResidentMibaHere!();
                            if (pt == null || !mounted) return;
                            setState(() {
                              _residentMibaEnabled = true;
                              _residentMibaLat = pt.lat;
                              _residentMibaLng = pt.lng;
                              _residentMibaLabel = pt.label;
                            });
                          },
                          icon: const Icon(BaquiaIcons.homePlace, size: 16),
                          label: Text(tr.s('residentMibaSetHereBtn')),
                        ),
                      if (_residentMibaLat != null)
                        OutlinedButton.icon(
                          onPressed: () {
                            widget.onClearResidentMiba?.call();
                            setState(() {
                              _residentMibaEnabled = false;
                              _residentMibaLat = null;
                              _residentMibaLng = null;
                              _residentMibaLabel = null;
                            });
                          },
                          icon: const Icon(
                            BaquiaIcons.deleteItem,
                            size: 16,
                          ),
                          label: Text(tr.s('residentMibaClearBtn')),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          BaquiaSettingsSwitchTile(
            icon: BaquiaIcons.nearbyFilter,
            title: tr.s('nearbyFilterTitle'),
            subtitle: tr.s('nearbyFilterSub', {
              'radius': _fmtRadius(_nearbyRadiusMeters),
            }),
            value: _nearbyEnabled,
            onChanged: (v) {
              setState(() => _nearbyEnabled = v);
              _patch(StoredPreferences(nearbyEnabled: v));
            },
          ),
          if (_nearbyEnabled)
            BaquiaSettingsSliderTile(
              icon: BaquiaIcons.nearbyRadius,
              title: tr.s('nearbyRadiusLabel', {
                'radius': _fmtRadius(_nearbyRadiusMeters),
              }),
              valueLabel: _fmtRadius(_nearbyRadiusMeters),
              value: _nearbyRadiusMeters.toDouble().clamp(100, 3000),
              min: 100,
              max: 3000,
              divisions: 58,
              onChanged: (v) {
                final snapped = (v / 50).round() * 50;
                setState(() => _nearbyRadiusMeters = snapped);
                _patch(StoredPreferences(nearbyRadiusMeters: snapped));
              },
            ),
          if (_nearbyEnabled)
            BaquiaSettingsDropdownTile<NearbyAnchorMode>(
              icon: BaquiaIcons.centerGps,
              title: tr.s('nearbyOriginTitle'),
              value: _nearbyAnchor,
              items: [
                DropdownMenuItem(
                  value: NearbyAnchorMode.auto,
                  child: Text(tr.s('anchorAuto')),
                ),
                DropdownMenuItem(
                  value: NearbyAnchorMode.gps,
                  child: Text(
                    widget.hasGps
                        ? tr.s('anchorGps')
                        : tr.s('anchorGpsNoFix'),
                  ),
                ),
                DropdownMenuItem(
                  value: NearbyAnchorMode.search,
                  child: Text(
                    widget.hasSearchAnchor
                        ? tr.s('anchorSearch')
                        : tr.s('anchorSearchNone'),
                  ),
                ),
                DropdownMenuItem(
                  value: NearbyAnchorMode.center,
                  child: Text(tr.s('anchorCenter')),
                ),
              ],
              onChanged: (next) {
                if (next == null) return;
                setState(() => _nearbyAnchor = next);
                _patch(StoredPreferences(nearbyAnchor: next));
              },
            ),
          BaquiaSettingsSegmentedTile<CoordinateFormat>(
            icon: BaquiaIcons.coordinateFormat,
            title: tr.s('coordFormatTitle'),
            selected: _coordinateFormat,
            segments: [
              ButtonSegment(
                value: CoordinateFormat.decimal,
                label: Text(tr.s('coordDecimal')),
              ),
              ButtonSegment(
                value: CoordinateFormat.dms,
                label: Text(tr.s('coordDms')),
              ),
            ],
            onSelectionChanged: (next) {
              setState(() => _coordinateFormat = next);
              _patch(StoredPreferences(coordinateFormat: next));
            },
          ),
          BaquiaSettingsSegmentedTile<MapOrientation>(
            icon: BaquiaIcons.compassExplore,
            title: tr.s('mapOrientationTitle'),
            selected: _mapOrientation,
            segments: [
              ButtonSegment(
                value: MapOrientation.northUp,
                label: Text(tr.s('mapOrientNorth')),
              ),
              ButtonSegment(
                value: MapOrientation.headingUp,
                label: Text(tr.s('mapOrientHeading')),
              ),
            ],
            onSelectionChanged: (next) {
              setState(() => _mapOrientation = next);
              _patch(StoredPreferences(mapOrientation: next));
            },
          ),
        ],
      ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 4: ACCOUNT, CLOUD BACKUP, CACHE & DIAGNOSTICS (100% GPS_Alarm)
  // =========================================================================
  List<Widget> _buildCloudOfflineChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    final clockSynced = _clockStatus.source != ClockSource.device;
    final session = _currentAuthSession;
    return [
      BaquiaSettingsSectionHeader(tr.s('secAccountAndCloud')),
      BaquiaSettingsCard(
        children: [
          if (widget.onOpenAccount != null)
            BaquiaSettingsActionTile(
              icon: session != null
                  ? BaquiaIcons.cloudSignedIn
                  : BaquiaIcons.accountProfile,
              iconColor: session != null
                  ? const Color(0xFF10B981)
                  : theme.colorScheme.primary,
              title: session != null
                  ? session.bestDisplayName
                  : tr.s('accountOptionalTitle'),
              subtitle: session != null
                  ? (session.email ?? tr.s('accountConnectedSub'))
                  : tr.s('accountOptionalSub'),
              trailing: FilledButton.tonal(
                onPressed: widget.onOpenAccount,
                child: Text(
                  session != null
                      ? tr.s('manage')
                      : tr.s('signIn'),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: BaquiaCloudBackupCard(
              title: tr.s('cloudBackupTitle'),
              subtitle: session == null
                  ? tr.s('cloudBackupNeedsLogin')
                  : tr.s('cloudBackupSub'),
              busy: _cloudBusy,
              signedIn: session != null,
              backupLabel: tr.s('cloudBackupBtn'),
              onBackup: (session == null ||
                      _offlineMode ||
                      _cloudBusy ||
                      widget.onBackupPreferencesToCloud == null)
                  ? null
                  : () => _handleCloudBackup(tr),
              restoreLabel: tr.s('cloudRestoreBtn'),
              onRestore: (session == null ||
                      _offlineMode ||
                      _cloudBusy ||
                      widget.onRestorePreferencesFromCloud == null)
                  ? null
                  : () => _handleCloudRestore(tr),
            ),
          ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('secNetworkStorageHistory'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsSwitchTile(
            icon: BaquiaIcons.resetAll,
            title: tr.s('searchHistoryTitle'),
            subtitle: tr.s('searchHistorySub', {'count': _searchHistoryCount}),
            value: _saveSearchHistory,
            onChanged: (v) {
              setState(() => _saveSearchHistory = v);
              _patch(StoredPreferences(saveSearchHistory: v));
            },
          ),
          if (widget.onClearSearchHistory != null && _searchHistoryCount > 0)
            BaquiaSettingsActionTile(
              key: const ValueKey('settings-clear-history-btn'),
              icon: BaquiaIcons.clearHistory,
              title: tr.s('clearSearchHistoryBtn'),
              onTap: () async {
                await widget.onClearSearchHistory!();
                if (!mounted) return;
                setState(() => _searchHistoryCount = 0);
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(tr.s('searchHistoryCleared')),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
            ),
          BaquiaSettingsSwitchTile(
            key: const ValueKey('settings-wifi-only-tile'),
            icon: BaquiaIcons.wifi,
            title: tr.s('wifiOnlyTitle'),
            subtitle: tr.s('wifiOnlySub'),
            value: _wifiOnlyHeavyDownloads,
            onChanged: (v) {
              setState(() => _wifiOnlyHeavyDownloads = v);
              _patch(StoredPreferences(wifiOnlyHeavyDownloads: v));
            },
          ),
          BaquiaSettingsSwitchTile(
            icon: BaquiaIcons.wifiOff,
            title: tr.s('offlineModeTitle'),
            subtitle: tr.s('offlineModeSub'),
            value: _offlineMode,
            onChanged: (v) {
              setState(() => _offlineMode = v);
              _patch(StoredPreferences(offlineMode: v));
            },
          ),
          BaquiaSettingsActionTile(
            icon: BaquiaIcons.clockTime,
            title: tr.s('officialClockTitle'),
            subtitle: switch (_clockStatus.source) {
              ClockSource.server => tr.s('clockSourceServer'),
              ClockSource.gps => tr.s('clockSourceGps'),
              ClockSource.device => tr.s('clockSourceDevice'),
            },
            trailing: _offlineMode
                ? null
                : TextButton(
                    onPressed: _syncingClock
                        ? null
                        : () async {
                            setState(() => _syncingClock = true);
                            try {
                              final next = await widget.onSyncClock();
                              if (mounted) {
                                setState(() => _clockStatus = next);
                              }
                            } finally {
                              if (mounted) {
                                setState(() => _syncingClock = false);
                              }
                            }
                          },
                    child: _syncingClock
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(tr.s('syncClockBtn')),
                  ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      BaquiaCacheManagerCard(
        title: tr.s('storageCacheTitle'),
        subtitle: tr.s('storageCacheSub', {
          'size': widget.cacheSizeLabel ?? '6.5 MB',
          'max': _cacheMaxMb,
        }),
        clearButtonLabel: tr.s('clearCacheBtn'),
        clearButtonKey: const ValueKey('settings-clear-cache-btn'),
        onClearCache: () async {
          if (widget.onClearTempCache != null) {
            await widget.onClearTempCache!();
          }
          if (!mounted) return;
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text(tr.s('cacheClearedMsg')),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
        maxCacheTitle: tr.s('cacheMaxTitle'),
        maxCacheMb: _cacheMaxMb,
        maxCacheOptionsMb: _cacheMaxPresets,
        onMaxCacheChanged: (mb) {
          setState(() => _cacheMaxMb = mb);
          _patch(StoredPreferences(cacheMaxMb: mb));
        },
      ),
      const SizedBox(height: 12),
      BaquiaDiagnosticsCard(
        title: tr.s('quickDiagnosticsTitle'),
        rows: [
          BaquiaDiagnosticRow(
            icon: BaquiaIcons.centerGps,
            label: tr.s('diagGpsLabel'),
            statusText:
                widget.hasGps ? tr.s('diagGpsReady') : tr.s('diagGpsIdle'),
            tone: widget.hasGps
                ? BaquiaDiagnosticStatusTone.ok
                : BaquiaDiagnosticStatusTone.neutral,
          ),
          BaquiaDiagnosticRow(
            icon: BaquiaIcons.clockTime,
            label: tr.s('diagClockLabel'),
            statusText: clockSynced
                ? tr.s('diagClockSynced')
                : tr.s('diagClockDevice'),
            tone: clockSynced
                ? BaquiaDiagnosticStatusTone.ok
                : BaquiaDiagnosticStatusTone.warning,
          ),
          BaquiaDiagnosticRow(
            icon: BaquiaIcons.mapLayers,
            label: tr.s('diagLayersLabel'),
            statusText: tr.s('diagLayersCount'),
            tone: BaquiaDiagnosticStatusTone.ok,
          ),
          BaquiaDiagnosticRow(
            icon: BaquiaIcons.alertProfiles,
            label: tr.s('diagActiveProfileLabel'),
            statusText: _alertProfileName(tr, _alertProfile),
            tone: BaquiaDiagnosticStatusTone.ok,
          ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('secLocalBackup'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsActionTile(
            icon: BaquiaIcons.exportLocalFile,
            title: tr.s('exportJsonBtn'),
            onTap: () => _handleExportJson(tr),
          ),
          BaquiaSettingsActionTile(
            icon: BaquiaIcons.importLocalFile,
            title: tr.s('importJsonBtn'),
            onTap: () => _handleImportJson(tr),
          ),
          BaquiaSettingsActionTile(
            icon: BaquiaIcons.resetProfile,
            iconColor: theme.colorScheme.error,
            titleColor: theme.colorScheme.error,
            title: tr.s('resetDefaultsBtn'),
            onTap: () => _handleResetDefaults(tr),
          ),
        ],
      ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 5: OFFLINE CABA USEFUL NUMBERS, PRIVACY & LEGAL
  // =========================================================================
  List<Widget> _buildContactsPrivacyChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    return [
      BaquiaSettingsSectionHeader(tr.s('cabaUsefulTitle')),
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 10),
        child: Text(
          tr.s('cabaUsefulSub'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      BaquiaSettingsCard(
        children: [
          for (final contact in cabaUsefulContacts)
            Padding(
              key: ValueKey('settings-contact-${contact.id}'),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        contact.isWhatsApp
                            ? BaquiaIcons.chatBubble
                            : BaquiaIcons.phoneDial,
                        size: 20,
                        color: contact.isWhatsApp
                            ? const Color(0xFF16A34A)
                            : theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tr.s(contact.titleKey),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tr.s(contact.subtitleKey),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () {
                          if (contact.isWhatsApp) {
                            if (widget.onOpenExternalUrl != null) {
                              widget.onOpenExternalUrl!(
                                contact.href,
                                tr.s(contact.titleKey),
                              );
                            } else {
                              widget.alarmService.openExternalUrl(contact.href);
                            }
                          } else {
                            widget.alarmService.dialPhoneNumber(contact.number);
                          }
                        },
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: Icon(
                          contact.isWhatsApp
                              ? BaquiaIcons.openExternal
                              : BaquiaIcons.phoneDial,
                          size: 16,
                        ),
                        label: Text(
                          contact.isWhatsApp
                              ? tr.s('whatsappAction')
                              : tr.s('callAction'),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: contact.number),
                          );
                          if (!mounted) return;
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr.s('copiedToast', {
                                  'label': tr.s(contact.titleKey),
                                  'value': contact.number,
                                }),
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(BaquiaIcons.copyClipboard, size: 15),
                        label: Text(
                          '${tr.s('copyNumberAction')} (${contact.number})',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('privacySectionTitle'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              tr.s('privacyBullets'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
          if (widget.onOpenPrivacyPolicy != null)
            BaquiaSettingsActionTile(
              key: const ValueKey('settings-privacy-policy-btn'),
              icon: BaquiaIcons.privacy,
              title: tr.s('privacyPolicyBtn'),
              onTap: widget.onOpenPrivacyPolicy,
            ),
          if (widget.onOpenTerms != null)
            BaquiaSettingsActionTile(
              key: const ValueKey('settings-terms-btn'),
              icon: BaquiaIcons.legalNotice,
              title: tr.s('termsBtn'),
              onTap: widget.onOpenTerms,
            ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('legalSectionTitle'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              tr.s('legalBullets'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 6: ABOUT, RATE US & BAQUIA ECOSYSTEM (100% GPS_Alarm 3-card)
  // =========================================================================
  List<Widget> _buildAboutEcosystemChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    void openExternal(String url, String label) {
      if (widget.onOpenExternalUrl != null) {
        widget.onOpenExternalUrl!(url, label);
      } else {
        widget.alarmService.openExternalUrl(url);
      }
    }

    return [
      BaquiaRateUsCard(
        key: const ValueKey('settings-rate-ecosystem-card'),
        title: tr.s('rateUsTitle'),
        subtitle: tr.s('rateUsSub'),
        buttonLabel: tr.s('rateUsBtn'),
        buttonKey: const ValueKey('settings-rate-us-btn'),
        onRate: () => openExternal(
          BaquiaEcosystemCatalog.parking.playStoreUrl,
          tr.s('rateUsBtn'),
        ),
      ),
      const SizedBox(height: 12),
      BaquiaEcosystemAppsCard(
        title: tr.s('ecosystemAppsTitle'),
        currentApp: BaquiaEcosystemAppId.parking,
        currentBadgeLabel: tr.s('ecosystemCurrentBadge'),
        openButtonLabel: tr.s('ecosystemOpenBtn'),
        apps: [
          BaquiaEcosystemAppEntry(
            id: BaquiaEcosystemAppId.parking,
            name: BaquiaEcosystemCatalog.parking.name,
            description: tr.s('ecosystemParkingDesc'),
            icon: BaquiaIcons.brandParking,
          ),
          BaquiaEcosystemAppEntry(
            id: BaquiaEcosystemAppId.alarm,
            name: BaquiaEcosystemCatalog.alarm.name,
            description: tr.s('ecosystemAlarmDesc'),
            icon: BaquiaIcons.brandAlarm,
            onOpen: () => openExternal(
              BaquiaEcosystemCatalog.alarm.playStoreUrl,
              BaquiaEcosystemCatalog.alarm.name,
            ),
          ),
          BaquiaEcosystemAppEntry(
            id: BaquiaEcosystemAppId.radar,
            name: BaquiaEcosystemCatalog.radar.name,
            description: tr.s('ecosystemRadarDesc'),
            icon: BaquiaIcons.brandRadar,
            onOpen: () => openExternal(
              BaquiaEcosystemCatalog.radar.playStoreUrl,
              BaquiaEcosystemCatalog.radar.name,
            ),
          ),
        ],
      ),
      BaquiaSettingsSectionHeader(
        tr.s('secHelpAndLegal'),
        topSpacing: 16,
      ),
      BaquiaSettingsCard(
        children: [
          BaquiaSettingsActionTile(
            key: const ValueKey('settings-repeat-guide-btn'),
            icon: BaquiaIcons.quickGuide,
            title: tr.s('repeatGuideBtn'),
            onTap: () {
              if (widget.onRepeatQuickGuide != null) {
                widget.onRepeatQuickGuide!.call();
              } else {
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(tr.s('quickGuideTitle')),
                    content: Text(tr.s('quickGuideBody')),
                    actions: [
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(tr.s('close')),
                      ),
                    ],
                  ),
                );
              }
            },
          ),
          BaquiaSettingsActionTile(
            icon: BaquiaIcons.document,
            title: tr.s('openLicensesBtn'),
            onTap: () => showLicensePage(
              context: context,
              applicationName: BaquiaEcosystemCatalog.parking.name,
            ),
          ),
          if (widget.onOpenPrivacyPolicy != null)
            BaquiaSettingsActionTile(
              icon: BaquiaIcons.privacy,
              title: tr.s('privacyPolicyBtn'),
              onTap: widget.onOpenPrivacyPolicy,
            ),
          if (widget.onOpenTerms != null)
            BaquiaSettingsActionTile(
              icon: BaquiaIcons.legalNotice,
              title: tr.s('termsBtn'),
              onTap: widget.onOpenTerms,
            ),
        ],
      ),
    ];
  }
}

enum _ParkingSettingsSection {
  cloudOffline,
  alerts,
  vehicleMap,
  appearance,
  contactsPrivacy,
  aboutEcosystem,
}
