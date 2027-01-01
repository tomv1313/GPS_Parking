import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/parking_strings.dart';
import '../../data/preferences_repository.dart';
import '../../domain/models/parking_models.dart';
import '../../services/official_clock_service.dart';
import '../../services/parking_alarm_service.dart';
import '../../services/parking_cloud_service.dart';

/// Full-featured Settings screen mirroring Web `SettingsModal.tsx` with all 15
/// cross-app Baquía settings (live search, ES/EN/PT language, System/Light/Dark +
/// AMOLED Black, UI scale, high contrast, back-exit behavior, reorderable layer
/// chips, quick alert profiles, tone/vibration/TTS + Test Alarm, confirm before
/// "I left", vehicle profile + Resident MiBA 300 m home anchor, cloud preferences
/// backup/restore, search history, Decimal/DMS coords, map orientation, and
/// offline CABA useful phone numbers).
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
    this.onOpenAccount,
    this.isFullscreen = false,
    this.onToggleFullscreen,
    this.onOpenPrivacyPolicy,
    this.onOpenTerms,
    this.onClearResidentMiba,
    this.onSetResidentMibaHere,
    this.onBackupPreferencesToCloud,
    this.onRestorePreferencesFromCloud,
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
  final Future<void> Function() onResetDefaults;
  final Future<ClockStatus> Function() onSyncClock;
  final ParkingAuthSession? authSession;
  final VoidCallback? onOpenAccount;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onOpenPrivacyPolicy;
  final VoidCallback? onOpenTerms;
  final VoidCallback? onClearResidentMiba;
  final Future<({double lat, double lng, String label})?> Function()?
      onSetResidentMibaHere;
  final Future<void> Function(String json)? onBackupPreferencesToCloud;
  final Future<StoredPreferences?> Function()? onRestorePreferencesFromCloud;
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
  static const List<int> _radiusPresets = [200, 400, 600, 1000, 1500, 2000];
  static const List<int> _leadPresets = [10, 15, 20, 30, 45, 60];
  static const List<int> _secondaryLeadPresets = [5, 10, 15, 30];
  static const List<int> _nightHourPresets = [20, 21, 22];
  static const List<int> _stayPresets = [1, 2, 3, 4, 6, 8, 12];
  static const List<int> _autoDimPresets = [0, 30, 60, 120];
  static const List<int> _cacheMaxPresets = [50, 100, 150, 250, 500];
  static const List<int> _rainMmPresets = [2, 3, 5, 10];
  static const List<int> _windKmhPresets = [35, 45, 60];
  static const List<int> _budgetArsPresets = [2000, 3000, 5000, 10000];

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _btDeviceController = TextEditingController();
  String _searchQuery = '';

  late bool _darkMode;
  late ThemeModePref _themeMode;
  late bool _amoledBlack;
  late AppLanguagePreference _languagePref;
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
  late bool _btCarDisconnectReminder;
  late bool _promptParkingNotePhoto;
  late bool _autoOfferCalendarIcs;
  late AlertProfile _alertProfile;
  late Map<AlertProfile, AlertProfileConfig> _alertProfiles;
  late AlarmTone _alarmTone;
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
  final ValueNotifier<int> _rev = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    if (!mounted) return;
    super.setState(fn);
    _rev.value++;
  }

  @override
  void initState() {
    super.initState();
    _syncFromProps(widget.darkMode, widget.prefs);
    _clockStatus = widget.clockStatus;
    _searchHistoryCount = widget.searchHistoryCount;
    _refreshAndroidPermissions();
  }

  @override
  void dispose() {
    _rev.dispose();
    _searchController.dispose();
    _btDeviceController.dispose();
    super.dispose();
  }

  void _syncFromProps(bool darkMode, StoredPreferences p) {
    _darkMode = darkMode;
    _themeMode = p.themeMode ?? (darkMode ? ThemeModePref.dark : ThemeModePref.light);
    _amoledBlack = p.amoledBlack ?? false;
    _languagePref = p.language ?? AppLanguagePreference.system;
    _keepScreenOnMode = p.keepScreenOnMode ?? KeepScreenOnMode.never;
    _autoDimSeconds = p.autoDimSeconds ?? 0;
    _preferredNavApp = p.preferredNavApp ?? PreferredNavApp.ask;
    _ttsSpeechRate = p.ttsSpeechRate ?? 1.0;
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
    _btCarDisconnectReminder = p.btCarDisconnectReminder ?? false;
    _btDeviceController.text = p.btCarDeviceName ?? '';
    _promptParkingNotePhoto = p.promptParkingNotePhoto ?? false;
    _autoOfferCalendarIcs = p.autoOfferCalendarIcs ?? false;
    _alertProfile = p.alertProfile ?? AlertProfile.medium;
    _alertProfiles = resolveAlertProfiles(p.alertProfiles);
    _alarmTone = p.alarmTone ?? AlarmTone.defaultTone;
    _vibrationPattern = p.vibrationPattern ?? VibrationPattern.rapidPulses;
    _vibrationOnly = p.vibrationOnly ?? false;
    _hapticAlerts = p.hapticAlerts ?? true;
    _soundAlerts = p.soundAlerts ?? true;
    _ttsAlerts = p.ttsAlerts ?? false;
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
        btCarDisconnectReminder: _btCarDisconnectReminder,
        btCarDeviceName: _btDeviceController.text.trim().isEmpty
            ? null
            : _btDeviceController.text.trim(),
        promptParkingNotePhoto: _promptParkingNotePhoto,
        autoOfferCalendarIcs: _autoOfferCalendarIcs,
        alertProfile: _alertProfile,
        alertProfiles: _alertProfiles,
        alarmTone: _alarmTone,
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

  String _fmtRadius(int m) => m >= 1000
      ? '${(m / 1000).toStringAsFixed(m % 1000 == 0 ? 0 : 1)} km'
      : '$m m';

  String _normSearch(String raw) {
    return raw
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('à', 'a')
        .replaceAll('â', 'a')
        .replaceAll('ã', 'a')
        .replaceAll('é', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ô', 'o')
        .replaceAll('õ', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('ç', 'c')
        .replaceAll('ñ', 'n');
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

  void _moveChip(int index, int delta) {
    final nextIndex = index + delta;
    if (nextIndex < 0 || nextIndex >= _layerChipOrder.length) return;
    final next = List<LayerChipKey>.from(_layerChipOrder);
    final item = next.removeAt(index);
    next.insert(nextIndex, item);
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
    VibrationPattern? vibrationPattern,
    bool? vibrationOnly,
    bool? soundAlerts,
    bool? hapticAlerts,
    bool? ttsAlerts,
  }) {
    final nextCfg = _currentAlertConfig().copyWith(
      alarmTone: alarmTone,
      vibrationPattern: vibrationPattern,
      vibrationOnly: vibrationOnly,
      soundAlerts: soundAlerts,
      hapticAlerts: hapticAlerts,
      ttsAlerts: ttsAlerts,
    );
    final nextProfiles = Map<AlertProfile, AlertProfileConfig>.from(
      resolveAlertProfiles(_alertProfiles),
    )..[_alertProfile] = nextCfg;
    setState(() {
      _alarmTone = nextCfg.alarmTone;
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

  Future<void> _handleTestAlarm(ParkingStrings tr) async {
    if (_testingAlarm) return;
    setState(() => _testingAlarm = true);
    try {
      await widget.alarmService.testAlarm(
        lang: _effectiveLang,
        soundEnabled: _soundAlerts,
        hapticEnabled: _hapticAlerts,
        alarmTone: _alarmTone,
        vibrationPattern: _vibrationPattern,
        vibrationOnly: _vibrationOnly,
        ttsEnabled: _ttsAlerts,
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

  Future<void> _handleExportJson(ParkingStrings tr) async {
    final json = exportPreferencesJson(_currentSnapshot());
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr.s('jsonCopiedToast')),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleImportJson(ParkingStrings tr) async {
    final controller = TextEditingController();
    final imported = await showDialog<StoredPreferences>(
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
                  TextField(
                    controller: controller,
                    maxLines: 6,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      hintText: '{"app": "baquia-estacionar", ...}',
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
                          parseImportedPreferencesJson(controller.text);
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
    controller.dispose();
    if (imported == null || !mounted) return;
    widget.onImportAll(imported);
    setState(() {
      _syncFromProps(
        imported.darkMode ?? _darkMode,
        _currentSnapshot().merge(imported),
      );
    });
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
      final json = exportPreferencesJson(_currentSnapshot());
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
      widget.onImportAll(restored);
      setState(() {
        _syncFromProps(
          restored.darkMode ?? _darkMode,
          _currentSnapshot().merge(restored),
        );
      });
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
    final accountLabel = widget.authSession != null
        ? widget.authSession!.bestDisplayName
        : tr.s('offlineModeTitle').split(' ').first;
    final conn = _offlineMode ? 'Offline' : 'Online';
    final wifi = _wifiOnlyHeavyDownloads ? 'Wi-Fi' : 'Wi-Fi/4G';
    return '$accountLabel · $conn · $wifi';
  }

  String _alertsSummary(ParkingStrings tr) {
    final prof = switch (_alertProfile) {
      AlertProfile.soft => tr.s('alertProfileSoft'),
      AlertProfile.medium => tr.s('alertProfileMedium'),
      AlertProfile.intense => tr.s('alertProfileIntense'),
    };
    final rem = _remEnabled ? '${_remLeadMin}m' : 'OFF';
    final mode = _vibrationOnly ? tr.s('vibrationOnlyTitle').split(' ').first : prof;
    return '$mode · ${tr.s('defaultStayTitle').split(' ').first} ${_stayHours}h · $rem';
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
    final miba = _residentMibaEnabled ? 'MiBA 300 m' : _fmtRadius(_nearbyRadiusMeters);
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
        builder: (_) => _ParkingSettingsCategoryPage(
          rev: _rev,
          titleBuilder: () {
            final tr = ParkingStrings(_effectiveLang);
            return switch (section) {
              _ParkingSettingsSection.cloudOffline => tr.s('catCloudOffline'),
              _ParkingSettingsSection.alerts => tr.s('catAlerts'),
              _ParkingSettingsSection.vehicleMap => tr.s('catVehicleMap'),
              _ParkingSettingsSection.appearance => tr.s('catAppearance'),
              _ParkingSettingsSection.contactsPrivacy => tr.s('catContactsLegal'),
              _ParkingSettingsSection.aboutEcosystem => tr.s('catAboutEcosystem'),
            };
          },
          childrenBuilder: (ctx) {
            final theme = Theme.of(ctx);
            final tr = ParkingStrings(_effectiveLang);
            return switch (section) {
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
          },
        ),
      ),
    );
  }

  List<_ParkingSearchEntry> _buildSearchCatalog(ParkingStrings tr) {
    return <_ParkingSearchEntry>[
      // 1. Account, Cloud & Offline
      _ParkingSearchEntry(
        title: tr.s('cloudBackupTitle'),
        description: tr.s('cloudBackupSub'),
        sectionTitle: tr.s('catCloudOffline'),
        icon: Icons.cloud_done_outlined,
        keywords: 'google cuenta conta login account nube cloud backup restaurar restore',
        section: _ParkingSettingsSection.cloudOffline,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('offlineModeTitle')} · ${tr.s('wifiOnlyTitle')}',
        description: '${tr.s('officialClockTitle')}, ${tr.s('searchHistoryTitle')}',
        sectionTitle: tr.s('catCloudOffline'),
        icon: Icons.wifi_off_outlined,
        keywords: 'offline sin conexion wifi datos ahorro reloj clock art historial history',
        section: _ParkingSettingsSection.cloudOffline,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('storageCacheTitle')} · ${tr.s('quickDiagnosticsTitle')}',
        description: '${tr.s('clearCacheBtn')}, ${tr.s('jsonBackupTitle')}',
        sectionTitle: tr.s('catCloudOffline'),
        icon: Icons.cleaning_services_outlined,
        keywords: 'cache almacenamiento storage limpiar clear diagnostico diagnostics permisos json exportar importar reset',
        section: _ParkingSettingsSection.cloudOffline,
      ),
      // 2. Alerts & Reminders
      _ParkingSearchEntry(
        title: '${tr.s('alertProfileTitle')} · ${tr.s('testAlarmBtn')}',
        description: '${tr.s('alarmToneTitle')}, ${tr.s('vibrationPatternTitle')}, ${tr.s('vibrationOnlyTitle')}',
        sectionTitle: tr.s('catAlerts'),
        icon: Icons.tune_rounded,
        keywords: 'perfil profile suave medio intenso probar test testar tono tone vibracion vibration sonido sound alarma',
        section: _ParkingSettingsSection.alerts,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('autoReminderTitle')} · ${tr.s('escalatedRemindersTitle')}',
        description: '${tr.s('defaultStayTitle')}, ${tr.s('defaultLeadTitle')}, ${tr.s('nightBeforeAlertTitle')}',
        sectionTitle: tr.s('catAlerts'),
        icon: Icons.notifications_active_outlined,
        keywords: 'recordatorio reminder preaviso doble alarma estadia stay horas minutos noche feria fiab avenida',
        section: _ParkingSettingsSection.alerts,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('ttsAlertsTitle')} · ${tr.s('ttsSpeechRateTitle')}',
        description: '${tr.s('ttsAudioDuckingTitle')}, ${tr.s('ttsAudioChannelTitle')}',
        sectionTitle: tr.s('catAlerts'),
        icon: Icons.record_voice_over_outlined,
        keywords: 'tts voz voice velocidad speech rate ducking atenuar musica canal channel audio',
        section: _ParkingSettingsSection.alerts,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('btCarReminderTitle')} · ${tr.s('promptNotePhotoTitle')}',
        description: '${tr.s('autoCalendarIcsTitle')}, ${tr.s('confirmFinishTitle')}, ${tr.s('androidPermissionsTitle')}',
        sectionTitle: tr.s('catAlerts'),
        icon: Icons.bluetooth_connected_rounded,
        keywords: 'bluetooth auto carro desconectar nota foto photo calendario ics confirmar salir permisos android',
        section: _ParkingSettingsSection.alerts,
      ),
      // 3. Vehicle, Filters & Map
      _ParkingSearchEntry(
        title: '${tr.s('vehicleProfileTitle')} · ${tr.s('preferredNavAppTitle')}',
        description: '${tr.s('applyVehicleProfileTitle')}, Google Maps / Waze / Organic Maps / OsmAnd',
        sectionTitle: tr.s('catVehicleMap'),
        icon: Icons.directions_car_outlined,
        keywords: 'vehiculo vehicle auto moto utilitario carga navegador navigation google maps waze organic osmand',
        section: _ParkingSettingsSection.vehicleMap,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('idealParkingTitle')} · ${tr.s('blinkayBudgetTitle')}',
        description: '${tr.s('preferFreeTitle')}, ${tr.s('avoidNightCrimeTitle')}, ${tr.s('weatherThresholdsTitle')}',
        sectionTitle: tr.s('catVehicleMap'),
        icon: Icons.shield_outlined,
        keywords: 'gratis free medido blinkay presupuesto budget tope delito crime noche clima lluvia rain viento wind',
        section: _ParkingSettingsSection.vehicleMap,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('residentMibaTitle')} · ${tr.s('nearbyFilterTitle')}',
        description: '${tr.s('coordFormatTitle')}, ${tr.s('mapOrientationTitle')}',
        sectionTitle: tr.s('catVehicleMap'),
        icon: Icons.home_outlined,
        keywords: 'residente miba 300m domicilio radio cercano nearby coordenadas decimal dms brujula orientacion norte',
        section: _ParkingSettingsSection.vehicleMap,
      ),
      // 4. Appearance, Language & Interface
      _ParkingSearchEntry(
        title: '${tr.s('languageTitle')} · ${tr.s('themeModeTitle')} · ${tr.s('amoledTitle')}',
        description: '${tr.s('uiScaleTitle')}, ${tr.s('highContrastTitle')}, ${tr.s('colorblindTitle')}',
        sectionTitle: tr.s('catAppearance'),
        icon: Icons.palette_outlined,
        keywords: 'idioma language espanol english portugues tema theme oscuro dark claro light amoled daltonismo colorblind okabe ito contraste escala',
        section: _ParkingSettingsSection.appearance,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('keepScreenOnTitle')} · ${tr.s('autoDimTitle')}',
        description: '${tr.s('fullscreenSettingTitle')}, ${tr.s('backExitTitle')}, ${tr.s('reducedMotionTitle')}',
        sectionTitle: tr.s('catAppearance'),
        icon: Icons.brightness_6_outlined,
        keywords: 'pantalla screen encendida wake lock oled dim atenuar completa fullscreen atras back salir movimiento',
        section: _ParkingSettingsSection.appearance,
      ),
      _ParkingSearchEntry(
        title: tr.s('visibleChipsTitle'),
        description: '${tr.s('highlightSelectedTitle')} · ${_visibleLayerChips.length}/${LayerChipKey.values.length}',
        sectionTitle: tr.s('catAppearance'),
        icon: Icons.layers_outlined,
        keywords: 'chips capas layers orden order ochavas portones driveways reservas resaltar highlight',
        section: _ParkingSettingsSection.appearance,
      ),
      // 5. Contacts & Privacy
      _ParkingSearchEntry(
        title: tr.s('cabaUsefulTitle'),
        description: tr.s('cabaUsefulSub'),
        sectionTitle: tr.s('catContactsLegal'),
        icon: Icons.emergency_outlined,
        keywords: '147 911 107 103 grua acarreo whatsapp same policia defensa civil emergencia telefono',
        section: _ParkingSettingsSection.contactsPrivacy,
      ),
      _ParkingSearchEntry(
        title: '${tr.s('privacySectionTitle')} · ${tr.s('legalSectionTitle')}',
        description: tr.s('privacyPolicyBtn'),
        sectionTitle: tr.s('catContactsLegal'),
        icon: Icons.privacy_tip_outlined,
        keywords: 'privacidad privacy politica fuentes legal mapillary gcba osm atribucion',
        section: _ParkingSettingsSection.contactsPrivacy,
      ),
      // 6. About & Ecosystem
      _ParkingSearchEntry(
        title: '${tr.s('rateUsTitle')} · ${tr.s('ecosystemAppsTitle')}',
        description: tr.s('repeatGuideBtn'),
        sectionTitle: tr.s('catAboutEcosystem'),
        icon: Icons.apps_rounded,
        keywords: 'valorar valoranos rate review play store baquia radar alarma estacionar ecosistema guia guide tutorial',
        section: _ParkingSettingsSection.aboutEcosystem,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lang = _effectiveLang;
    final tr = ParkingStrings(lang);

    final normQuery = _normSearch(_searchQuery.trim());
    final searchResults = normQuery.isEmpty
        ? const <_ParkingSearchEntry>[]
        : _buildSearchCatalog(tr).where((item) {
            final haystack = _normSearch(
              '${item.title} ${item.description} ${item.sectionTitle} ${item.keywords}',
            );
            return normQuery
                .split(RegExp(r'\s+'))
                .where((tok) => tok.isNotEmpty)
                .every(haystack.contains);
          }).toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: Text(tr.s('settingsScreenTitle')),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
          children: [
            TextField(
              key: const ValueKey('settings-search-input'),
              controller: _searchController,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                hintText: tr.s('settingsSearchHint'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
            const SizedBox(height: 12),
            if (normQuery.isNotEmpty) ...[
              if (searchResults.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      tr.s('settingsNoResults', {'query': _searchQuery.trim()}),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                for (final item in searchResults)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(item.icon, color: scheme.primary),
                      title: Text(
                        item.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${item.sectionTitle} · ${item.description}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _openSection(context, item.section),
                    ),
                  ),
            ] else ...[
              _ParkingSettingsHubTile(
                key: const ValueKey('settings-hub-cloud'),
                icon: Icons.verified_user_outlined,
                iconBg: scheme.primaryContainer,
                iconColor: scheme.onPrimaryContainer,
                title: tr.s('catCloudOffline'),
                subtitle: _cloudOfflineSummary(tr),
                onTap: () =>
                    _openSection(context, _ParkingSettingsSection.cloudOffline),
              ),
              const SizedBox(height: 10),
              _ParkingSettingsHubTile(
                key: const ValueKey('settings-hub-alerts'),
                icon: Icons.notifications_active_outlined,
                iconBg: scheme.secondaryContainer,
                iconColor: scheme.onSecondaryContainer,
                title: tr.s('catAlerts'),
                subtitle: _alertsSummary(tr),
                onTap: () =>
                    _openSection(context, _ParkingSettingsSection.alerts),
              ),
              const SizedBox(height: 10),
              _ParkingSettingsHubTile(
                key: const ValueKey('settings-hub-vehicle'),
                icon: Icons.directions_car_outlined,
                iconBg: scheme.tertiaryContainer,
                iconColor: scheme.onTertiaryContainer,
                title: tr.s('catVehicleMap'),
                subtitle: _vehicleMapSummary(tr),
                onTap: () =>
                    _openSection(context, _ParkingSettingsSection.vehicleMap),
              ),
              const SizedBox(height: 10),
              _ParkingSettingsHubTile(
                key: const ValueKey('settings-hub-appearance'),
                icon: Icons.palette_outlined,
                iconBg: scheme.primaryContainer,
                iconColor: scheme.onPrimaryContainer,
                title: tr.s('catAppearance'),
                subtitle: _appearanceSummary(tr),
                onTap: () =>
                    _openSection(context, _ParkingSettingsSection.appearance),
              ),
              const SizedBox(height: 10),
              _ParkingSettingsHubTile(
                key: const ValueKey('settings-hub-contacts'),
                icon: Icons.emergency_outlined,
                iconBg: scheme.errorContainer,
                iconColor: scheme.onErrorContainer,
                title: tr.s('catContactsLegal'),
                subtitle: _contactsPrivacySummary(tr),
                onTap: () => _openSection(
                  context,
                  _ParkingSettingsSection.contactsPrivacy,
                ),
              ),
              const SizedBox(height: 10),
              _ParkingSettingsHubTile(
                key: const ValueKey('settings-hub-about'),
                icon: Icons.info_outline,
                iconBg: scheme.surfaceContainerHighest,
                iconColor: scheme.onSurfaceVariant,
                title: tr.s('catAboutEcosystem'),
                subtitle: tr.s('catAboutEcosystemSub'),
                onTap: () => _openSection(
                  context,
                  _ParkingSettingsSection.aboutEcosystem,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // SUB-PAGE 1: APPEARANCE, LANGUAGE & INTERFACE
  // =========================================================================
  List<Widget> _buildAppearanceChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    return [
            Text(
              tr.s('languageTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in [
                  (AppLanguagePreference.system, tr.s('langSystem')),
                  (AppLanguagePreference.es, tr.s('langEs')),
                  (AppLanguagePreference.en, tr.s('langEn')),
                  (AppLanguagePreference.pt, tr.s('langPt')),
                ])
                  ChoiceChip(
                    key: ValueKey('settings-lang-${entry.$1.value}'),
                    label: Text(entry.$2),
                    selected: _languagePref == entry.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _languagePref = entry.$1);
                      _patch(StoredPreferences(language: entry.$1));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              tr.s('themeModeTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            SegmentedButton<ThemeModePref>(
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
              selected: {_themeMode},
              onSelectionChanged: (sel) {
                final next = sel.first;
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
            SwitchListTile.adaptive(
              key: const ValueKey('settings-amoled-tile'),
              contentPadding: EdgeInsets.zero,
              value: _amoledBlack,
              onChanged: (v) {
                setState(() => _amoledBlack = v);
                _patch(StoredPreferences(amoledBlack: v));
              },
              title: Text(tr.s('amoledTitle')),
              subtitle: Text(tr.s('amoledSub')),
            ),
            const SizedBox(height: 6),
            Text(
              tr.s('keepScreenOnTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              tr.s('keepScreenOnSub'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in [
                  (KeepScreenOnMode.never, tr.s('keepScreenNever')),
                  (KeepScreenOnMode.activeSession, tr.s('keepScreenActive')),
                  (KeepScreenOnMode.charging, tr.s('keepScreenCharging')),
                  (KeepScreenOnMode.always, tr.s('keepScreenAlways')),
                ])
                  ChoiceChip(
                    key: ValueKey('settings-keep-screen-${entry.$1.key}'),
                    label: Text(entry.$2),
                    selected: _keepScreenOnMode == entry.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _keepScreenOnMode = entry.$1);
                      _patch(StoredPreferences(keepScreenOnMode: entry.$1));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              tr.s('autoDimTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              tr.s('autoDimSub'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final sec in _autoDimPresets)
                  ChoiceChip(
                    key: ValueKey('settings-autodim-$sec'),
                    label: Text(
                      sec == 0
                          ? tr.s('autoDimOff')
                          : tr.s('autoDimSec', {'sec': sec}),
                    ),
                    selected: _autoDimSeconds == sec,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _autoDimSeconds = sec);
                      _patch(StoredPreferences(autoDimSeconds: sec));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              tr.s('uiScaleTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            SegmentedButton<UiScale>(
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
              selected: {_uiScale},
              onSelectionChanged: (sel) {
                final next = sel.first;
                setState(() => _uiScale = next);
                _patch(StoredPreferences(uiScale: next));
              },
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-high-contrast-tile'),
              contentPadding: EdgeInsets.zero,
              value: _highContrast,
              onChanged: (v) {
                setState(() => _highContrast = v);
                _patch(StoredPreferences(highContrast: v));
              },
              title: Text(tr.s('highContrastTitle')),
              subtitle: Text(tr.s('highContrastSub')),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _colorblindFriendly,
              onChanged: (v) {
                setState(() => _colorblindFriendly = v);
                _patch(StoredPreferences(colorblindFriendly: v));
              },
              title: Text(tr.s('colorblindTitle')),
              subtitle: Text(tr.s('colorblindSub')),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _highlightSelected,
              onChanged: (v) {
                setState(() => _highlightSelected = v);
                _patch(StoredPreferences(highlightSelectedElement: v));
              },
              title: Text(tr.s('highlightSelectedTitle')),
              subtitle: Text(tr.s('highlightSelectedSub')),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _reducedMotion,
              onChanged: (v) {
                setState(() => _reducedMotion = v);
                _patch(StoredPreferences(reducedMotion: v));
              },
              title: Text(tr.s('reducedMotionTitle')),
              subtitle: Text(tr.s('reducedMotionSub')),
            ),
            if (widget.onToggleFullscreen != null)
              SwitchListTile.adaptive(
                key: const ValueKey('settings-fullscreen-tile'),
                contentPadding: EdgeInsets.zero,
                value: widget.isFullscreen,
                onChanged: (_) {
                  widget.onToggleFullscreen!.call();
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
                title: Text(tr.s('fullscreenSettingTitle')),
                subtitle: Text(tr.s('fullscreenSettingSub')),
              ),
            const SizedBox(height: 6),
            Text(
              tr.s('backExitTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in [
                  (BackExitBehavior.doubleTap, tr.s('backExitDoubleTap')),
                  (BackExitBehavior.confirmDialog, tr.s('backExitConfirm')),
                  (BackExitBehavior.instant, tr.s('backExitInstant')),
                ])
                  ChoiceChip(
                    label: Text(entry.$2),
                    selected: _backExitBehavior == entry.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _backExitBehavior = entry.$1);
                      _patch(StoredPreferences(backExitBehavior: entry.$1));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr.s('visibleChipsTitle'),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _resetChipOrder,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(tr.s('resetChipOrderBtn')),
                ),
              ],
            ),
            Text(
              tr.s('visibleChipsSub'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < _layerChipOrder.length; i += 1) ...[
                    if (i > 0) const Divider(height: 1),
                    Builder(
                      builder: (_) {
                        final chip = _layerChipOrder[i];
                        final visible = _visibleLayerChips.contains(chip);
                        return ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 10),
                          leading: Checkbox(
                            value: visible,
                            visualDensity: VisualDensity.compact,
                            onChanged: (_) => _toggleVisibleChip(chip),
                          ),
                          title: Text(
                            localizeLayerChipLabel(chip, _effectiveLang),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight:
                                  visible ? FontWeight.w700 : FontWeight.w400,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.arrow_upward_rounded,
                                    size: 16),
                                visualDensity: VisualDensity.compact,
                                onPressed: i > 0 ? () => _moveChip(i, -1) : null,
                              ),
                              IconButton(
                                icon: const Icon(Icons.arrow_downward_rounded,
                                    size: 16),
                                visualDensity: VisualDensity.compact,
                                onPressed: i < _layerChipOrder.length - 1
                                    ? () => _moveChip(i, 1)
                                    : null,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 2: REMINDERS & ALARMS
  // =========================================================================
  List<Widget> _buildAlertsChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    return [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _remEnabled,
              onChanged: (v) {
                setState(() => _remEnabled = v);
                _patch(StoredPreferences(remEnabled: v));
              },
              title: Text(tr.s('autoReminderTitle')),
              subtitle: Text(tr.s('autoReminderSub')),
            ),
            Text(
              tr.s('defaultStayTitle', {'hours': _stayHours}),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final h in _stayPresets)
                  ChoiceChip(
                    label: Text('$h h'),
                    selected: _stayHours == h,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _stayHours = h);
                      _patch(StoredPreferences(stayHours: h));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              tr.s('defaultLeadTitle', {'min': _remLeadMin}),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in _leadPresets)
                  ChoiceChip(
                    label: Text('$m min'),
                    selected: _remLeadMin == m,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _remLeadMin = m);
                      _patch(StoredPreferences(remLeadMin: m));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr.s('alertProfileTitle'),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (isAlertProfileCustomized(_alertProfiles, _alertProfile))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      tr.s('alertProfileCustomizedBadge'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SegmentedButton<AlertProfile>(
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
              selected: {_alertProfile},
              onSelectionChanged: (sel) => _applyAlertProfile(sel.first),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  key: const ValueKey('save-alert-profile-btn'),
                  onPressed: () => _saveActiveAlertProfile(tr),
                  icon: const Icon(Icons.save_outlined, size: 16),
                  label: Text(tr.s('saveAlertProfileBtn')),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('reset-alert-profile-btn'),
                  onPressed: () => _resetAlertProfiles(tr, all: false),
                  icon: const Icon(Icons.restart_alt_rounded, size: 16),
                  label: Text(tr.s('resetAlertProfileBtn')),
                ),
                TextButton.icon(
                  key: const ValueKey('reset-all-alert-profiles-btn'),
                  onPressed: () => _resetAlertProfiles(tr, all: true),
                  icon: const Icon(Icons.restore_rounded, size: 16),
                  label: Text(tr.s('resetAllAlertProfilesBtn')),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr.s('alertProfileHelperHint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              tr.s('alarmToneTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in [
                  (AlarmTone.defaultTone, tr.s('toneDefault')),
                  (AlarmTone.chime, tr.s('toneChime')),
                  (AlarmTone.bell, tr.s('toneBell')),
                  (AlarmTone.urgent, tr.s('toneUrgent')),
                ])
                  ChoiceChip(
                    label: Text(entry.$2),
                    selected: _alarmTone == entry.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) =>
                        _patchAlertProfileField(alarmTone: entry.$1),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              tr.s('vibrationPatternTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in [
                  (VibrationPattern.off, tr.s('vibOff')),
                  (VibrationPattern.gentle, tr.s('vibGentle')),
                  (VibrationPattern.rapidPulses, tr.s('vibRapid')),
                  (VibrationPattern.intense, tr.s('vibIntense')),
                ])
                  ChoiceChip(
                    label: Text(entry.$2),
                    selected: _vibrationPattern == entry.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) =>
                        _patchAlertProfileField(vibrationPattern: entry.$1),
                  ),
              ],
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _vibrationOnly,
              onChanged: (v) => _patchAlertProfileField(vibrationOnly: v),
              title: Text(tr.s('vibrationOnlyTitle')),
              subtitle: Text(tr.s('vibrationOnlySub')),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _soundAlerts,
              onChanged: _vibrationOnly
                  ? null
                  : (v) => _patchAlertProfileField(soundAlerts: v),
              title: Text(tr.s('soundAlertsTitle')),
              subtitle: Text(tr.s('soundAlertsSub')),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _hapticAlerts,
              onChanged: (v) => _patchAlertProfileField(hapticAlerts: v),
              title: Text(tr.s('hapticAlertsTitle')),
              subtitle: Text(tr.s('hapticAlertsSub')),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-tts-tile'),
              contentPadding: EdgeInsets.zero,
              value: _ttsAlerts,
              onChanged: (v) => _patchAlertProfileField(ttsAlerts: v),
              title: Text(tr.s('ttsAlertsTitle')),
              subtitle: Text(tr.s('ttsAlertsSub')),
            ),
            if (_ttsAlerts) ...[
              Text(
                tr.s('ttsSpeechRateTitle'),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in [
                    (0.85, tr.s('ttsSpeechRateSlow')),
                    (1.0, tr.s('ttsSpeechRateNormal')),
                    (1.25, tr.s('ttsSpeechRateFast')),
                  ])
                    ChoiceChip(
                      label: Text(entry.$2),
                      selected: (_ttsSpeechRate - entry.$1).abs() < 0.05,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _ttsSpeechRate = entry.$1);
                        _patch(StoredPreferences(ttsSpeechRate: entry.$1));
                      },
                    ),
                ],
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _ttsAudioDucking,
                onChanged: (v) {
                  setState(() => _ttsAudioDucking = v);
                  _patch(StoredPreferences(ttsAudioDucking: v));
                },
                title: Text(tr.s('ttsAudioDuckingTitle')),
                subtitle: Text(tr.s('ttsAudioDuckingSub')),
              ),
              Text(
                tr.s('ttsAudioChannelTitle'),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in [
                    (TtsAudioChannel.navigation, tr.s('ttsChannelNav')),
                    (TtsAudioChannel.media, tr.s('ttsChannelMedia')),
                    (TtsAudioChannel.alarm, tr.s('ttsChannelAlarm')),
                  ])
                    ChoiceChip(
                      label: Text(entry.$2),
                      selected: _ttsAudioChannel == entry.$1,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _ttsAudioChannel = entry.$1);
                        _patch(StoredPreferences(ttsAudioChannel: entry.$1));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            SwitchListTile.adaptive(
              key: const ValueKey('settings-escalated-reminders-tile'),
              contentPadding: EdgeInsets.zero,
              value: _escalatedReminders,
              onChanged: (v) {
                setState(() => _escalatedReminders = v);
                _patch(StoredPreferences(escalatedReminders: v));
              },
              title: Text(tr.s('escalatedRemindersTitle')),
              subtitle: Text(tr.s('escalatedRemindersSub')),
            ),
            if (_escalatedReminders) ...[
              Text(
                tr.s('secondaryLeadTitle'),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in _secondaryLeadPresets)
                    ChoiceChip(
                      label: Text('$m min'),
                      selected: _secondaryLeadMin == m,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _secondaryLeadMin = m);
                        _patch(StoredPreferences(secondaryLeadMin: m));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            SwitchListTile.adaptive(
              key: const ValueKey('settings-night-before-tile'),
              contentPadding: EdgeInsets.zero,
              value: _nightBeforeAlertEnabled,
              onChanged: (v) {
                setState(() => _nightBeforeAlertEnabled = v);
                _patch(StoredPreferences(nightBeforeAlertEnabled: v));
              },
              title: Text(tr.s('nightBeforeAlertTitle')),
              subtitle: Text(tr.s('nightBeforeAlertSub')),
            ),
            if (_nightBeforeAlertEnabled) ...[
              Text(
                tr.s('nightBeforeHourLabel'),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final hr in _nightHourPresets)
                    ChoiceChip(
                      label: Text('$hr:00'),
                      selected: _nightBeforeAlertHour == hr,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _nightBeforeAlertHour = hr);
                        _patch(StoredPreferences(nightBeforeAlertHour: hr));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            SwitchListTile.adaptive(
              key: const ValueKey('settings-bt-car-tile'),
              contentPadding: EdgeInsets.zero,
              value: _btCarDisconnectReminder,
              onChanged: (v) {
                setState(() => _btCarDisconnectReminder = v);
                _patch(StoredPreferences(btCarDisconnectReminder: v));
              },
              title: Text(tr.s('btCarReminderTitle')),
              subtitle: Text(tr.s('btCarReminderSub')),
            ),
            if (_btCarDisconnectReminder) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: _btDeviceController,
                  maxLength: 60,
                  decoration: InputDecoration(
                    isDense: true,
                    counterText: '',
                    labelText: tr.s('btCarDeviceLabel'),
                    hintText: tr.s('btCarDeviceHint'),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    _patch(StoredPreferences(
                      btCarDeviceName: v.trim(),
                    ));
                  },
                ),
              ),
            ],
            SwitchListTile.adaptive(
              key: const ValueKey('settings-note-photo-tile'),
              contentPadding: EdgeInsets.zero,
              value: _promptParkingNotePhoto,
              onChanged: (v) {
                setState(() => _promptParkingNotePhoto = v);
                _patch(StoredPreferences(promptParkingNotePhoto: v));
              },
              title: Text(tr.s('promptNotePhotoTitle')),
              subtitle: Text(tr.s('promptNotePhotoSub')),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-auto-ics-tile'),
              contentPadding: EdgeInsets.zero,
              value: _autoOfferCalendarIcs,
              onChanged: (v) {
                setState(() => _autoOfferCalendarIcs = v);
                _patch(StoredPreferences(autoOfferCalendarIcs: v));
              },
              title: Text(tr.s('autoCalendarIcsTitle')),
              subtitle: Text(tr.s('autoCalendarIcsSub')),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-confirm-finish-tile'),
              contentPadding: EdgeInsets.zero,
              value: _confirmFinishSession,
              onChanged: (v) {
                setState(() => _confirmFinishSession = v);
                _patch(StoredPreferences(confirmFinishSession: v));
              },
              title: Text(tr.s('confirmFinishTitle')),
              subtitle: Text(tr.s('confirmFinishSub')),
            ),
            const SizedBox(height: 6),
            FilledButton.tonalIcon(
              key: const ValueKey('settings-test-alarm-btn'),
              onPressed: _testingAlarm ? null : () => _handleTestAlarm(tr),
              icon: const Icon(Icons.notifications_active_rounded, size: 18),
              label: Text(tr.s('testAlarmBtn')),
            ),
            const SizedBox(height: 10),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr.s('androidPermissionsTitle'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          (_notifPermission ?? false)
                              ? Icons.check_circle_rounded
                              : Icons.warning_amber_rounded,
                          size: 18,
                          color: (_notifPermission ?? false)
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            (_notifPermission ?? false)
                                ? tr.s('notifAllowed')
                                : tr.s('notifPending'),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        if (!(_notifPermission ?? false))
                          TextButton(
                            onPressed: () async {
                              await widget.alarmService
                                  .requestNotificationPermission();
                              await _refreshAndroidPermissions();
                            },
                            child: Text(tr.s('enable')),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          (_exactAlarmGranted ?? false)
                              ? Icons.check_circle_rounded
                              : Icons.schedule_rounded,
                          size: 18,
                          color: (_exactAlarmGranted ?? false)
                              ? const Color(0xFF10B981)
                              : theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            (_exactAlarmGranted ?? false)
                                ? tr.s('exactAlarmsEnabled')
                                : tr.s('exactAlarmsFallback'),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        if (!(_exactAlarmGranted ?? false))
                          TextButton(
                            onPressed: () async {
                              await widget.alarmService.openExactAlarmSettings();
                              await _refreshAndroidPermissions();
                            },
                            child: Text(tr.s('configure')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 3: VEHICLE, RESIDENT MIBA 300M & MAP
  // =========================================================================
  List<Widget> _buildVehicleMapChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    return [
            Text(
              tr.s('vehicleProfileTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            SegmentedButton<VehicleProfile>(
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
              selected: {_vehicleProfile},
              onSelectionChanged: (sel) {
                final next = sel.first;
                setState(() => _vehicleProfile = next);
                _patch(StoredPreferences(vehicleProfile: next));
              },
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-apply-vehicle-tile'),
              contentPadding: EdgeInsets.zero,
              value: _applyVehicleProfileToMap,
              onChanged: (v) {
                setState(() => _applyVehicleProfileToMap = v);
                _patch(StoredPreferences(applyVehicleProfileToMap: v));
              },
              title: Text(tr.s('applyVehicleProfileTitle')),
              subtitle: Text(tr.s('applyVehicleProfileSub')),
            ),
            const SizedBox(height: 6),
            Text(
              tr.s('preferredNavAppTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              tr.s('preferredNavAppSub'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in [
                  (PreferredNavApp.ask, tr.s('navAppAsk')),
                  (PreferredNavApp.googleMaps, tr.s('navAppGoogle')),
                  (PreferredNavApp.waze, tr.s('navAppWaze')),
                  (PreferredNavApp.organicMaps, tr.s('navAppOrganic')),
                  (PreferredNavApp.osmand, tr.s('navAppOsmand')),
                ])
                  ChoiceChip(
                    key: ValueKey('settings-navapp-${entry.$1.key}'),
                    label: Text(entry.$2),
                    selected: _preferredNavApp == entry.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _preferredNavApp = entry.$1);
                      _patch(StoredPreferences(preferredNavApp: entry.$1));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              tr.s('idealParkingTitle'),
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-prefer-free-tile'),
              contentPadding: EdgeInsets.zero,
              value: _preferFreeOverMetered,
              onChanged: (v) {
                setState(() => _preferFreeOverMetered = v);
                _patch(StoredPreferences(preferFreeOverMetered: v));
              },
              title: Text(tr.s('preferFreeTitle')),
              subtitle: Text(tr.s('preferFreeSub')),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-avoid-night-crime-tile'),
              contentPadding: EdgeInsets.zero,
              value: _avoidNightCrimeZones,
              onChanged: (v) {
                setState(() => _avoidNightCrimeZones = v);
                _patch(StoredPreferences(avoidNightCrimeZones: v));
              },
              title: Text(tr.s('avoidNightCrimeTitle')),
              subtitle: Text(tr.s('avoidNightCrimeSub')),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-weather-rain-tile'),
              contentPadding: EdgeInsets.zero,
              value: _weatherRainAlertEnabled,
              onChanged: (v) {
                setState(() => _weatherRainAlertEnabled = v);
                _patch(StoredPreferences(weatherRainAlertEnabled: v));
              },
              title: Text(tr.s('weatherRainAlertTitle')),
              subtitle: Text(tr.s('weatherRainMinLabel')),
            ),
            if (_weatherRainAlertEnabled)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final mm in _rainMmPresets)
                    ChoiceChip(
                      label: Text('$mm mm'),
                      selected: _weatherRainMinMm == mm,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _weatherRainMinMm = mm);
                        _patch(StoredPreferences(weatherRainMinMm: mm));
                      },
                    ),
                ],
              ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-weather-wind-tile'),
              contentPadding: EdgeInsets.zero,
              value: _weatherWindAlertEnabled,
              onChanged: (v) {
                setState(() => _weatherWindAlertEnabled = v);
                _patch(StoredPreferences(weatherWindAlertEnabled: v));
              },
              title: Text(tr.s('weatherWindAlertTitle')),
              subtitle: Text(tr.s('weatherWindMinLabel')),
            ),
            if (_weatherWindAlertEnabled)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final kmh in _windKmhPresets)
                    ChoiceChip(
                      label: Text('$kmh km/h'),
                      selected: _weatherWindMinKmh == kmh,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _weatherWindMinKmh = kmh);
                        _patch(StoredPreferences(weatherWindMinKmh: kmh));
                      },
                    ),
                ],
              ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-blinkay-budget-tile'),
              contentPadding: EdgeInsets.zero,
              value: _blinkayBudgetAlertEnabled,
              onChanged: (v) {
                setState(() => _blinkayBudgetAlertEnabled = v);
                _patch(StoredPreferences(blinkayBudgetAlertEnabled: v));
              },
              title: Text(tr.s('blinkayBudgetTitle')),
              subtitle: Text(tr.s('blinkayBudgetSub')),
            ),
            if (_blinkayBudgetAlertEnabled) ...[
              Text(
                tr.s('blinkayBudgetMaxLabel'),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final ars in _budgetArsPresets)
                    ChoiceChip(
                      label: Text('\$$ars'),
                      selected: _blinkayMaxBudgetArs == ars,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _blinkayMaxBudgetArs = ars);
                        _patch(StoredPreferences(blinkayMaxBudgetArs: ars));
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-resident-miba-tile'),
              contentPadding: EdgeInsets.zero,
              value: _residentMibaEnabled,
              onChanged: (v) {
                setState(() => _residentMibaEnabled = v);
                _patch(StoredPreferences(residentMibaEnabled: v));
              },
              title: Text(tr.s('residentMibaTitle')),
              subtitle: Text(tr.s('residentMibaSub')),
            ),
            if (_residentMibaEnabled) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.4),
                  ),
                ),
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
                            icon: const Icon(Icons.home_rounded, size: 16),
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
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 16),
                            label: Text(tr.s('residentMibaClearBtn')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _nearbyEnabled,
              onChanged: (v) {
                setState(() => _nearbyEnabled = v);
                _patch(StoredPreferences(nearbyEnabled: v));
              },
              title: Text(tr.s('nearbyFilterTitle')),
              subtitle: Text(
                tr.s('nearbyFilterSub', {
                  'radius': _fmtRadius(_nearbyRadiusMeters),
                }),
              ),
            ),
            if (_nearbyEnabled) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in _radiusPresets)
                    ChoiceChip(
                      label: Text(_fmtRadius(r)),
                      selected: _nearbyRadiusMeters == r,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _nearbyRadiusMeters = r);
                        _patch(StoredPreferences(nearbyRadiusMeters: r));
                      },
                    ),
                ],
              ),
              Slider(
                min: 100,
                max: 3000,
                divisions: 58,
                value: _nearbyRadiusMeters.toDouble().clamp(100, 3000),
                label: _fmtRadius(_nearbyRadiusMeters),
                onChanged: (v) {
                  final snapped = (v / 50).round() * 50;
                  setState(() => _nearbyRadiusMeters = snapped);
                },
                onChangeEnd: (v) {
                  final snapped = (v / 50).round() * 50;
                  _patch(StoredPreferences(nearbyRadiusMeters: snapped));
                },
              ),
              Text(
                tr.s('nearbyOriginTitle'),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in [
                    (NearbyAnchorMode.auto, tr.s('anchorAuto')),
                    (
                      NearbyAnchorMode.gps,
                      widget.hasGps ? tr.s('anchorGps') : tr.s('anchorGpsNoFix'),
                    ),
                    (
                      NearbyAnchorMode.search,
                      widget.hasSearchAnchor
                          ? tr.s('anchorSearch')
                          : tr.s('anchorSearchNone'),
                    ),
                    (NearbyAnchorMode.center, tr.s('anchorCenter')),
                  ])
                    ChoiceChip(
                      label: Text(entry.$2),
                      selected: _nearbyAnchor == entry.$1,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) {
                        setState(() => _nearbyAnchor = entry.$1);
                        _patch(StoredPreferences(nearbyAnchor: entry.$1));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Text(
              tr.s('coordFormatTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            SegmentedButton<CoordinateFormat>(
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
              selected: {_coordinateFormat},
              onSelectionChanged: (sel) {
                final next = sel.first;
                setState(() => _coordinateFormat = next);
                _patch(StoredPreferences(coordinateFormat: next));
              },
            ),
            const SizedBox(height: 12),
            Text(
              tr.s('mapOrientationTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            SegmentedButton<MapOrientation>(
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
              selected: {_mapOrientation},
              onSelectionChanged: (sel) {
                final next = sel.first;
                setState(() => _mapOrientation = next);
                _patch(StoredPreferences(mapOrientation: next));
              },
            ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 4: ACCOUNT, CLOUD BACKUP, SEARCH HISTORY & OFFLINE
  // =========================================================================
  List<Widget> _buildCloudOfflineChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    return [
            if (widget.onOpenAccount != null) ...[
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: Icon(
                    widget.authSession != null
                        ? Icons.cloud_done_rounded
                        : Icons.account_circle_outlined,
                    color: widget.authSession != null
                        ? const Color(0xFF10B981)
                        : theme.colorScheme.primary,
                  ),
                  title: Text(
                    widget.authSession != null
                        ? widget.authSession!.bestDisplayName
                        : tr.s('accountOptionalTitle'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    widget.authSession != null
                        ? (widget.authSession!.email ??
                            tr.s('accountConnectedSub'))
                        : tr.s('accountOptionalSub'),
                    style: theme.textTheme.labelSmall,
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: widget.onOpenAccount,
                    child: Text(
                      widget.authSession != null
                          ? tr.s('manage')
                          : tr.s('signIn'),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Text(
              tr.s('cloudBackupTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              widget.authSession == null
                  ? tr.s('cloudBackupNeedsLogin')
                  : tr.s('cloudBackupSub'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const ValueKey('settings-cloud-backup-btn'),
                  onPressed: (widget.authSession == null ||
                          _offlineMode ||
                          _cloudBusy ||
                          widget.onBackupPreferencesToCloud == null)
                      ? null
                      : () => _handleCloudBackup(tr),
                  icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                  label: Text(tr.s('cloudBackupBtn')),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('settings-cloud-restore-btn'),
                  onPressed: (widget.authSession == null ||
                          _offlineMode ||
                          _cloudBusy ||
                          widget.onRestorePreferencesFromCloud == null)
                      ? null
                      : () => _handleCloudRestore(tr),
                  icon: const Icon(Icons.cloud_download_outlined, size: 16),
                  label: Text(tr.s('cloudRestoreBtn')),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _saveSearchHistory,
              onChanged: (v) {
                setState(() => _saveSearchHistory = v);
                _patch(StoredPreferences(saveSearchHistory: v));
              },
              title: Text(tr.s('searchHistoryTitle')),
              subtitle: Text(
                tr.s('searchHistorySub', {'count': _searchHistoryCount}),
              ),
            ),
            if (widget.onClearSearchHistory != null && _searchHistoryCount > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('settings-clear-history-btn'),
                  onPressed: () async {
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
                  icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                  label: Text(tr.s('clearSearchHistoryBtn')),
                ),
              ),
            SwitchListTile.adaptive(
              key: const ValueKey('settings-wifi-only-tile'),
              contentPadding: EdgeInsets.zero,
              value: _wifiOnlyHeavyDownloads,
              onChanged: (v) {
                setState(() => _wifiOnlyHeavyDownloads = v);
                _patch(StoredPreferences(wifiOnlyHeavyDownloads: v));
              },
              title: Text(tr.s('wifiOnlyTitle')),
              subtitle: Text(tr.s('wifiOnlySub')),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _offlineMode,
              onChanged: (v) {
                setState(() => _offlineMode = v);
                _patch(StoredPreferences(offlineMode: v));
              },
              title: Text(tr.s('offlineModeTitle')),
              subtitle: Text(tr.s('offlineModeSub')),
            ),
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr.s('storageCacheTitle'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr.s('storageCacheSub', {
                        'size': widget.cacheSizeLabel ?? '6.5 MB',
                        'max': _cacheMaxMb,
                      }),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr.s('cacheMaxTitle'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final mb in _cacheMaxPresets)
                          ChoiceChip(
                            label: Text('$mb MB'),
                            selected: _cacheMaxMb == mb,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) {
                              setState(() => _cacheMaxMb = mb);
                              _patch(StoredPreferences(cacheMaxMb: mb));
                            },
                          ),
                      ],
                    ),
                    if (widget.onClearTempCache != null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('settings-clear-cache-btn'),
                        onPressed: () async {
                          await widget.onClearTempCache!();
                          if (!mounted) return;
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(tr.s('cacheClearedMsg')),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                        icon: const Icon(Icons.cleaning_services_outlined,
                            size: 16),
                        label: Text(tr.s('clearCacheBtn')),
                      ),
                    ],
                    const Divider(height: 18),
                    Text(
                      tr.s('quickDiagnosticsTitle'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            widget.hasGps
                                ? '✓ ${tr.s('diagGpsReady')}'
                                : '• ${tr.s('diagGpsIdle')}',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            _clockStatus.source != ClockSource.device
                                ? '✓ ${tr.s('diagClockSynced')}'
                                : '• ${tr.s('diagClockDevice')}',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '✓ ${tr.s('diagLayersCount')}',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.access_time_rounded),
                title: Text(
                  tr.s('officialClockTitle'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  switch (_clockStatus.source) {
                    ClockSource.server => tr.s('clockSourceServer'),
                    ClockSource.gps => tr.s('clockSourceGps'),
                    ClockSource.device => tr.s('clockSourceDevice'),
                  },
                ),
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
            ),
            const SizedBox(height: 10),
            Text(
              tr.s('jsonBackupTitle'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _handleExportJson(tr),
                  icon: const Icon(Icons.copy_all_rounded, size: 16),
                  label: Text(tr.s('exportJsonBtn')),
                ),
                OutlinedButton.icon(
                  onPressed: () => _handleImportJson(tr),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: Text(tr.s('importJsonBtn')),
                ),
                OutlinedButton.icon(
                  onPressed: () => _handleResetDefaults(tr),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  icon: const Icon(Icons.restart_alt_rounded, size: 16),
                  label: Text(tr.s('resetDefaultsBtn')),
                ),
              ],
            ),
    ];
  }

  // =========================================================================
  // SUB-PAGE 6: ABOUT, RATE US & BAQUIA ECOSYSTEM
  // =========================================================================
  List<Widget> _buildAboutEcosystemChildren(
    BuildContext context,
    ThemeData theme,
    ParkingStrings tr,
  ) {
    return [
            Card(
              key: const ValueKey('settings-rate-ecosystem-card'),
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr.s('rateAndEcosystemTitle'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr.s('rateUsTitle'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      tr.s('rateUsSub'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton.tonalIcon(
                          key: const ValueKey('settings-rate-us-btn'),
                          onPressed: () {
                            const playUrl =
                                'https://play.google.com/store/apps/details?id=ar.com.hqsolutions.estacionar';
                            if (widget.onOpenExternalUrl != null) {
                              widget.onOpenExternalUrl!(
                                playUrl,
                                tr.s('rateUsBtn'),
                              );
                            } else {
                              widget.alarmService.openExternalUrl(playUrl);
                            }
                          },
                          icon: const Icon(Icons.star_rate_rounded, size: 17),
                          label: Text(tr.s('rateUsBtn')),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('settings-repeat-guide-btn'),
                          onPressed: () {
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
                          icon: const Icon(Icons.help_outline_rounded, size: 16),
                          label: Text(tr.s('repeatGuideBtn')),
                        ),
                      ],
                    ),
                    const Divider(height: 18),
                    Text(
                      tr.s('ecosystemAppsTitle'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.local_parking_rounded),
                      title: Text(
                        'Baquía Estacionar (${tr.s('ecosystemCurrentBadge')})',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        tr.s('ecosystemParkingDesc'),
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.radar_rounded),
                      title: const Text(
                        'Baquía Radar',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        tr.s('ecosystemRadarDesc'),
                        style: theme.textTheme.labelSmall,
                      ),
                      trailing: TextButton(
                        onPressed: () {
                          const url =
                              'https://play.google.com/store/apps/details?id=ar.com.hqsolutions.radar';
                          if (widget.onOpenExternalUrl != null) {
                            widget.onOpenExternalUrl!(url, 'Baquía Radar');
                          } else {
                            widget.alarmService.openExternalUrl(url);
                          }
                        },
                        child: Text(tr.s('ecosystemOpenBtn')),
                      ),
                    ),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.alarm_on_rounded),
                      title: const Text(
                        'Baquía Alarma',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        tr.s('ecosystemAlarmDesc'),
                        style: theme.textTheme.labelSmall,
                      ),
                      trailing: TextButton(
                        onPressed: () {
                          const url =
                              'https://play.google.com/store/apps/details?id=ar.com.hqsolutions.alarma';
                          if (widget.onOpenExternalUrl != null) {
                            widget.onOpenExternalUrl!(url, 'Baquía Alarma');
                          } else {
                            widget.alarmService.openExternalUrl(url);
                          }
                        },
                        child: Text(tr.s('ecosystemOpenBtn')),
                      ),
                    ),
                  ],
                ),
              ),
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
            Text(
              tr.s('cabaUsefulTitle'),
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              tr.s('cabaUsefulSub'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            for (final contact in cabaUsefulContacts)
              Card(
                key: ValueKey('settings-contact-${contact.id}'),
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            contact.isWhatsApp
                                ? Icons.chat_rounded
                                : Icons.phone_in_talk_rounded,
                            size: 18,
                            color: contact.isWhatsApp
                                ? const Color(0xFF16A34A)
                                : theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr.s(contact.titleKey),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr.s(contact.subtitleKey),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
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
                                  widget.alarmService
                                      .openExternalUrl(contact.href);
                                }
                              } else {
                                widget.alarmService
                                    .dialPhoneNumber(contact.number);
                              }
                            },
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: Icon(
                              contact.isWhatsApp
                                  ? Icons.open_in_new_rounded
                                  : Icons.call_rounded,
                              size: 15,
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
                            icon: const Icon(Icons.content_copy_rounded,
                                size: 14),
                            label: Text(
                              '${tr.s('copyNumberAction')} (${contact.number})',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            tr.s('privacySectionTitle'),
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr.s('privacyBullets'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    if (widget.onOpenPrivacyPolicy != null ||
                        widget.onOpenTerms != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (widget.onOpenPrivacyPolicy != null)
                            OutlinedButton.icon(
                              key: const ValueKey('settings-privacy-policy-btn'),
                              onPressed: widget.onOpenPrivacyPolicy,
                              icon: const Icon(
                                Icons.privacy_tip_outlined,
                                size: 16,
                              ),
                              label: Text(tr.s('privacyPolicyBtn')),
                            ),
                          if (widget.onOpenTerms != null)
                            OutlinedButton.icon(
                              key: const ValueKey('settings-terms-btn'),
                              onPressed: widget.onOpenTerms,
                              icon: const Icon(Icons.gavel_rounded, size: 16),
                              label: Text(tr.s('termsBtn')),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Text(
              tr.s('legalSectionTitle'),
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tr.s('legalBullets'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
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

class _ParkingSearchEntry {
  const _ParkingSearchEntry({
    required this.title,
    required this.description,
    required this.sectionTitle,
    required this.icon,
    required this.keywords,
    required this.section,
  });

  final String title;
  final String description;
  final String sectionTitle;
  final IconData icon;
  final String keywords;
  final _ParkingSettingsSection section;
}

class _ParkingSettingsHubTile extends StatelessWidget {
  const _ParkingSettingsHubTile({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: iconColor),
        ),
        title: Text(
          title,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _ParkingSettingsCategoryPage extends StatelessWidget {
  const _ParkingSettingsCategoryPage({
    required this.rev,
    required this.titleBuilder,
    required this.childrenBuilder,
  });

  final ValueNotifier<int> rev;
  final String Function() titleBuilder;
  final List<Widget> Function(BuildContext context) childrenBuilder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: rev,
      builder: (ctx, _, _) {
        return Scaffold(
          appBar: AppBar(title: Text(titleBuilder())),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
              children: childrenBuilder(ctx),
            ),
          ),
        );
      },
    );
  }
}
