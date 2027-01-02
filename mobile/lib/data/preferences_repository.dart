import 'dart:convert';
import 'dart:math' as math;

import 'package:baquia_core/baquia_core.dart'
    show BaquiaBackupCodec, BaquiaBackupSourceApp;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n/parking_strings.dart';
import '../domain/models/parking_models.dart';

export 'package:baquia_core/baquia_core.dart' show BaquiaBackupSourceApp;

/// Local preference & search-history persistence (theme/AMOLED, language, UI scale,
/// accessibility, back-exit behavior, visible & ordered layer chips, alert profiles,
/// tone/vibration/TTS, vehicle profile & Resident MiBA 300m anchor, coordinate format,
/// map orientation, offline mode, and last CABA map viewport).
///
/// Kept at 100% JSON parity with `src/core/preferences.ts`.

class MapViewport {
  const MapViewport({
    required this.lng,
    required this.lat,
    required this.zoom,
  });

  final double lng;
  final double lat;
  final double zoom;

  Map<String, dynamic> toJson() => {
        'lng': lng,
        'lat': lat,
        'zoom': zoom,
      };

  @override
  bool operator ==(Object other) =>
      other is MapViewport &&
      other.lng == lng &&
      other.lat == lat &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(lng, lat, zoom);

  @override
  String toString() => 'MapViewport(lng: $lng, lat: $lat, zoom: $zoom)';
}

enum UiScale {
  normal('normal'),
  large('large'),
  xlarge('xlarge');

  const UiScale(this.value);
  final String value;

  double get textScaleFactor => switch (this) {
        UiScale.normal => 1.0,
        UiScale.large => 1.12,
        UiScale.xlarge => 1.24,
      };

  static UiScale? tryFromString(String? raw) {
    for (final v in UiScale.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum NearbyAnchorMode {
  auto('auto'),
  gps('gps'),
  search('search'),
  center('center');

  const NearbyAnchorMode(this.value);
  final String value;

  static NearbyAnchorMode? tryFromString(String? raw) {
    for (final v in NearbyAnchorMode.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum ThemeModePref {
  system('system'),
  light('light'),
  dark('dark');

  const ThemeModePref(this.value);
  final String value;

  static ThemeModePref? tryFromString(String? raw) {
    for (final v in ThemeModePref.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum BackExitBehavior {
  doubleTap('doubleTap'),
  confirmDialog('confirmDialog'),
  instant('instant');

  const BackExitBehavior(this.value);
  final String value;

  static BackExitBehavior? tryFromString(String? raw) {
    switch (raw) {
      case 'doubleTap':
      case 'double_tap':
        return BackExitBehavior.doubleTap;
      case 'confirmDialog':
      case 'confirm_dialog':
        return BackExitBehavior.confirmDialog;
      case 'instant':
      case 'immediate':
        return BackExitBehavior.instant;
      default:
        return null;
    }
  }
}

enum AlertProfile {
  soft('soft'),
  medium('medium'),
  intense('intense');

  const AlertProfile(this.value);
  final String value;

  static AlertProfile? tryFromString(String? raw) {
    for (final v in AlertProfile.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum AlarmTone {
  defaultTone('default'),
  chime('chime'),
  bell('bell'),
  urgent('urgent');

  const AlarmTone(this.value);
  final String value;

  static AlarmTone? tryFromString(String? raw) {
    for (final v in AlarmTone.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum VibrationPattern {
  off('off'),
  gentle('gentle'),
  rapidPulses('rapidPulses'),
  continuous('continuous'),
  intense('intense');

  const VibrationPattern(this.value);
  final String value;

  static VibrationPattern? tryFromString(String? raw) {
    for (final v in VibrationPattern.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum DuringCallBehavior {
  vibrateOnly('vibrateOnly'),
  softInEar('softInEar'),
  normal('normal');

  const DuringCallBehavior(this.value);
  final String value;

  static DuringCallBehavior? tryFromString(String? raw) {
    for (final v in DuringCallBehavior.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum UnitSystem {
  metric('metric'),
  imperial('imperial');

  const UnitSystem(this.value);
  final String value;

  static UnitSystem? tryFromString(String? raw) {
    for (final v in UnitSystem.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum VehicleProfile {
  car('car'),
  moto('moto'),
  utility('utility');

  const VehicleProfile(this.value);
  final String value;

  static VehicleProfile? tryFromString(String? raw) {
    for (final v in VehicleProfile.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum MapOrientation {
  northUp('northUp'),
  headingUp('headingUp');

  const MapOrientation(this.value);
  final String value;

  static MapOrientation? tryFromString(String? raw) {
    for (final v in MapOrientation.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum KeepScreenOnMode {
  never('never'),
  activeSession('activeSession'),
  charging('charging'),
  always('always');

  const KeepScreenOnMode(this.value);
  final String value;
  String get key => value;

  static KeepScreenOnMode? tryFromString(String? raw) {
    for (final v in KeepScreenOnMode.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum PreferredNavApp {
  ask('ask'),
  googleMaps('google_maps'),
  waze('waze'),
  organicMaps('organic_maps'),
  osmand('osmand');

  const PreferredNavApp(this.value);
  final String value;
  String get key => value;

  static PreferredNavApp? tryFromString(String? raw) {
    for (final v in PreferredNavApp.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

enum TtsAudioChannel {
  navigation('navigation'),
  media('media'),
  alarm('alarm');

  const TtsAudioChannel(this.value);
  final String value;
  String get key => value;

  static TtsAudioChannel? tryFromString(String? raw) {
    for (final v in TtsAudioChannel.values) {
      if (v.value == raw) return v;
    }
    return null;
  }
}

class SearchHistoryItem {
  const SearchHistoryItem({
    required this.label,
    required this.lat,
    required this.lng,
    required this.savedAtMs,
    this.sub,
  });

  final String label;
  final String? sub;
  final double lat;
  final double lng;
  final int savedAtMs;

  Map<String, dynamic> toJson() => {
        'label': label,
        if (sub != null && sub!.isNotEmpty) 'sub': sub,
        'lat': lat,
        'lng': lng,
        'savedAtMs': savedAtMs,
      };

  static SearchHistoryItem? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final label = (raw['label'] is String ? (raw['label'] as String).trim() : '');
    final lat = _toFiniteDouble(raw['lat']);
    final lng = _toFiniteDouble(raw['lng']);
    if (label.isEmpty || lat == null || lng == null || !_isInsideCaba(lat, lng)) {
      return null;
    }
    final subRaw = raw['sub'] is String ? (raw['sub'] as String).trim() : '';
    final savedAtMs = raw['savedAtMs'] is num
        ? (raw['savedAtMs'] as num).toInt()
        : DateTime.now().millisecondsSinceEpoch;
    return SearchHistoryItem(
      label: label.length > 120 ? label.substring(0, 120) : label,
      sub: subRaw.isEmpty
          ? null
          : (subRaw.length > 120 ? subRaw.substring(0, 120) : subRaw),
      lat: double.parse(lat.toStringAsFixed(5)),
      lng: double.parse(lng.toStringAsFixed(5)),
      savedAtMs: savedAtMs,
    );
  }
}

class AlertProfileConfig {
  const AlertProfileConfig({
    required this.alarmTone,
    this.alarmVolume = 0.85,
    this.fadeInSeconds = 5,
    required this.vibrationPattern,
    required this.vibrationOnly,
    required this.soundAlerts,
    required this.hapticAlerts,
    required this.ttsAlerts,
  });

  final AlarmTone alarmTone;
  final double alarmVolume;
  final int fadeInSeconds;
  final VibrationPattern vibrationPattern;
  final bool vibrationOnly;
  final bool soundAlerts;
  final bool hapticAlerts;
  final bool ttsAlerts;

  AlertProfileConfig copyWith({
    AlarmTone? alarmTone,
    double? alarmVolume,
    int? fadeInSeconds,
    VibrationPattern? vibrationPattern,
    bool? vibrationOnly,
    bool? soundAlerts,
    bool? hapticAlerts,
    bool? ttsAlerts,
  }) {
    return AlertProfileConfig(
      alarmTone: alarmTone ?? this.alarmTone,
      alarmVolume: alarmVolume ?? this.alarmVolume,
      fadeInSeconds: fadeInSeconds ?? this.fadeInSeconds,
      vibrationPattern: vibrationPattern ?? this.vibrationPattern,
      vibrationOnly: vibrationOnly ?? this.vibrationOnly,
      soundAlerts: soundAlerts ?? this.soundAlerts,
      hapticAlerts: hapticAlerts ?? this.hapticAlerts,
      ttsAlerts: ttsAlerts ?? this.ttsAlerts,
    );
  }

  Map<String, dynamic> toJson() => {
        'alarmTone': alarmTone.value,
        'alarmVolume': alarmVolume,
        'fadeInSeconds': fadeInSeconds,
        'vibrationPattern': vibrationPattern.value,
        'vibrationOnly': vibrationOnly,
        'soundAlerts': soundAlerts,
        'hapticAlerts': hapticAlerts,
        'ttsAlerts': ttsAlerts,
      };

  static AlertProfileConfig? tryFromJson(
    Object? raw,
    AlertProfileConfig fallback,
  ) {
    if (raw is! Map) return null;
    final tone = raw['alarmTone'] is String
        ? AlarmTone.tryFromString(raw['alarmTone'] as String)
        : null;
    final vib = raw['vibrationPattern'] is String
        ? VibrationPattern.tryFromString(raw['vibrationPattern'] as String)
        : null;
    final rawVol = raw['alarmVolume'];
    final vol = rawVol is num && rawVol.isFinite
        ? double.parse(
            math.max(0.1, math.min(1.0, rawVol.toDouble())).toStringAsFixed(2),
          )
        : fallback.alarmVolume;
    final rawFade = raw['fadeInSeconds'];
    final fade = rawFade is num && rawFade.isFinite
        ? math.max(0, math.min(60, rawFade.round()))
        : fallback.fadeInSeconds;
    return AlertProfileConfig(
      alarmTone: tone ?? fallback.alarmTone,
      alarmVolume: vol,
      fadeInSeconds: fade,
      vibrationPattern: vib ?? fallback.vibrationPattern,
      vibrationOnly: raw['vibrationOnly'] is bool
          ? raw['vibrationOnly'] as bool
          : fallback.vibrationOnly,
      soundAlerts: raw['soundAlerts'] is bool
          ? raw['soundAlerts'] as bool
          : fallback.soundAlerts,
      hapticAlerts: raw['hapticAlerts'] is bool
          ? raw['hapticAlerts'] as bool
          : fallback.hapticAlerts,
      ttsAlerts: raw['ttsAlerts'] is bool
          ? raw['ttsAlerts'] as bool
          : fallback.ttsAlerts,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AlertProfileConfig &&
        other.alarmTone == alarmTone &&
        (other.alarmVolume - alarmVolume).abs() < 0.001 &&
        other.fadeInSeconds == fadeInSeconds &&
        other.vibrationPattern == vibrationPattern &&
        other.vibrationOnly == vibrationOnly &&
        other.soundAlerts == soundAlerts &&
        other.hapticAlerts == hapticAlerts &&
        other.ttsAlerts == ttsAlerts;
  }

  @override
  int get hashCode => Object.hash(
        alarmTone,
        (alarmVolume * 100).round(),
        fadeInSeconds,
        vibrationPattern,
        vibrationOnly,
        soundAlerts,
        hapticAlerts,
        ttsAlerts,
      );
}

AlertProfileConfig defaultAlertProfileConfig(AlertProfile profile) {
  return switch (profile) {
    AlertProfile.soft => const AlertProfileConfig(
        alarmTone: AlarmTone.chime,
        alarmVolume: 0.60,
        fadeInSeconds: 15,
        vibrationPattern: VibrationPattern.gentle,
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: false,
      ),
    AlertProfile.medium => const AlertProfileConfig(
        alarmTone: AlarmTone.defaultTone,
        alarmVolume: 0.85,
        fadeInSeconds: 5,
        vibrationPattern: VibrationPattern.rapidPulses,
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: false,
      ),
    AlertProfile.intense => const AlertProfileConfig(
        alarmTone: AlarmTone.urgent,
        alarmVolume: 1.0,
        fadeInSeconds: 0,
        vibrationPattern: VibrationPattern.intense,
        vibrationOnly: false,
        soundAlerts: true,
        hapticAlerts: true,
        ttsAlerts: true,
      ),
  };
}

Map<AlertProfile, AlertProfileConfig> resolveAlertProfiles(
  Map<AlertProfile, AlertProfileConfig>? saved,
) {
  return {
    for (final id in AlertProfile.values)
      id: saved?[id] ?? defaultAlertProfileConfig(id),
  };
}

bool isAlertProfileCustomized(
  Map<AlertProfile, AlertProfileConfig>? saved,
  AlertProfile profile,
) {
  final current = resolveAlertProfiles(saved)[profile]!;
  return current != defaultAlertProfileConfig(profile);
}

StoredPreferences alertProfilePreset(AlertProfile profile) {
  final cfg = defaultAlertProfileConfig(profile);
  return StoredPreferences(
    alertProfile: profile,
    alarmTone: cfg.alarmTone,
    alarmVolume: cfg.alarmVolume,
    fadeInSeconds: cfg.fadeInSeconds,
    vibrationPattern: cfg.vibrationPattern,
    vibrationOnly: cfg.vibrationOnly,
    soundAlerts: cfg.soundAlerts,
    hapticAlerts: cfg.hapticAlerts,
    ttsAlerts: cfg.ttsAlerts,
  );
}

class StoredPreferences {
  const StoredPreferences({
    this.darkMode,
    this.themeMode,
    this.amoledBlack,
    this.language,
    this.unitSystem,
    this.backExitBehavior,
    this.keepScreenOnMode,
    this.autoDimSeconds,
    this.preferredNavApp,
    this.ttsSpeechRate,
    this.ttsVoiceName,
    this.ttsAudioDucking,
    this.ttsAudioChannel,
    this.wifiOnlyHeavyDownloads,
    this.cacheMaxMb,
    this.stayHours,
    this.remEnabled,
    this.remLeadMin,
    this.escalatedReminders,
    this.secondaryLeadMin,
    this.nightBeforeAlertEnabled,
    this.nightBeforeAlertHour,
    this.nightQuietModeEnabled,
    this.nightQuietStartHour,
    this.nightQuietEndHour,
    this.snoozeMinutes,
    this.pauseMusicOnAlarm,
    this.duringCallBehavior,
    this.btCarDisconnectReminder,
    this.btCarDeviceName,
    this.promptParkingNotePhoto,
    this.autoOfferCalendarIcs,
    this.alertProfile,
    this.alertProfiles,
    this.alarmTone,
    this.alarmToneUri,
    this.alarmToneLabel,
    this.alarmVolume,
    this.fadeInSeconds,
    this.vibrationPattern,
    this.vibrationOnly,
    this.ttsAlerts,
    this.confirmFinishSession,
    this.mapView,
    this.nearbyEnabled,
    this.nearbyRadiusMeters,
    this.nearbyAnchor,
    this.vehicleProfile,
    this.applyVehicleProfileToMap,
    this.preferFreeOverMetered,
    this.avoidNightCrimeZones,
    this.weatherRainAlertEnabled,
    this.weatherRainMinMm,
    this.weatherWindAlertEnabled,
    this.weatherWindMinKmh,
    this.blinkayBudgetAlertEnabled,
    this.blinkayMaxBudgetArs,
    this.residentMibaEnabled,
    this.residentMibaLat,
    this.residentMibaLng,
    this.residentMibaLabel,
    this.coordinateFormat,
    this.mapOrientation,
    this.saveSearchHistory,
    this.visibleLayerChips,
    this.layerChipOrder,
    this.layerChipsVersion,
    this.uiScale,
    this.highContrast,
    this.colorblindFriendly,
    this.highlightSelectedElement,
    this.reducedMotion,
    this.hapticAlerts,
    this.soundAlerts,
    this.offlineMode,
  });

  final bool? darkMode;
  final ThemeModePref? themeMode;
  final bool? amoledBlack;
  final AppLanguagePreference? language;
  final UnitSystem? unitSystem;
  final BackExitBehavior? backExitBehavior;
  final KeepScreenOnMode? keepScreenOnMode;
  final int? autoDimSeconds;
  final PreferredNavApp? preferredNavApp;
  final double? ttsSpeechRate;
  final String? ttsVoiceName;
  final bool? ttsAudioDucking;
  final TtsAudioChannel? ttsAudioChannel;
  final bool? wifiOnlyHeavyDownloads;
  final int? cacheMaxMb;
  final int? stayHours;
  final bool? remEnabled;
  final int? remLeadMin;
  final bool? escalatedReminders;
  final int? secondaryLeadMin;
  final bool? nightBeforeAlertEnabled;
  final int? nightBeforeAlertHour;
  final bool? nightQuietModeEnabled;
  final int? nightQuietStartHour;
  final int? nightQuietEndHour;
  final int? snoozeMinutes;
  final bool? pauseMusicOnAlarm;
  final DuringCallBehavior? duringCallBehavior;
  final bool? btCarDisconnectReminder;
  final String? btCarDeviceName;
  final bool? promptParkingNotePhoto;
  final bool? autoOfferCalendarIcs;
  final AlertProfile? alertProfile;
  final Map<AlertProfile, AlertProfileConfig>? alertProfiles;
  final AlarmTone? alarmTone;
  final String? alarmToneUri;
  final String? alarmToneLabel;
  final double? alarmVolume;
  final int? fadeInSeconds;
  final VibrationPattern? vibrationPattern;
  final bool? vibrationOnly;
  final bool? ttsAlerts;
  final bool? confirmFinishSession;
  final MapViewport? mapView;
  final bool? nearbyEnabled;
  final int? nearbyRadiusMeters;
  final NearbyAnchorMode? nearbyAnchor;
  final VehicleProfile? vehicleProfile;
  final bool? applyVehicleProfileToMap;
  final bool? preferFreeOverMetered;
  final bool? avoidNightCrimeZones;
  final bool? weatherRainAlertEnabled;
  final int? weatherRainMinMm;
  final bool? weatherWindAlertEnabled;
  final int? weatherWindMinKmh;
  final bool? blinkayBudgetAlertEnabled;
  final int? blinkayMaxBudgetArs;
  final bool? residentMibaEnabled;
  final double? residentMibaLat;
  final double? residentMibaLng;
  final String? residentMibaLabel;
  final CoordinateFormat? coordinateFormat;
  final MapOrientation? mapOrientation;
  final bool? saveSearchHistory;
  final List<LayerChipKey>? visibleLayerChips;
  final List<LayerChipKey>? layerChipOrder;
  final int? layerChipsVersion;
  final UiScale? uiScale;
  final bool? highContrast;
  final bool? colorblindFriendly;
  final bool? highlightSelectedElement;
  final bool? reducedMotion;
  final bool? hapticAlerts;
  final bool? soundAlerts;
  final bool? offlineMode;

  bool get isEmpty => toJson().isEmpty;

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{};
    if (darkMode != null) out['darkMode'] = darkMode;
    if (themeMode != null) out['themeMode'] = themeMode!.value;
    if (amoledBlack != null) out['amoledBlack'] = amoledBlack;
    if (language != null) out['language'] = language!.value;
    if (unitSystem != null) out['unitSystem'] = unitSystem!.value;
    if (backExitBehavior != null) out['backExitBehavior'] = backExitBehavior!.value;
    if (keepScreenOnMode != null) out['keepScreenOnMode'] = keepScreenOnMode!.value;
    if (autoDimSeconds != null) out['autoDimSeconds'] = autoDimSeconds;
    if (preferredNavApp != null) out['preferredNavApp'] = preferredNavApp!.value;
    if (ttsSpeechRate != null) out['ttsSpeechRate'] = ttsSpeechRate;
    if (ttsVoiceName != null && ttsVoiceName!.trim().isNotEmpty) {
      out['ttsVoiceName'] = ttsVoiceName!.trim();
    }
    if (ttsAudioDucking != null) out['ttsAudioDucking'] = ttsAudioDucking;
    if (ttsAudioChannel != null) out['ttsAudioChannel'] = ttsAudioChannel!.value;
    if (wifiOnlyHeavyDownloads != null) {
      out['wifiOnlyHeavyDownloads'] = wifiOnlyHeavyDownloads;
    }
    if (cacheMaxMb != null) out['cacheMaxMb'] = cacheMaxMb;
    if (stayHours != null) out['stayHours'] = stayHours;
    if (remEnabled != null) out['remEnabled'] = remEnabled;
    if (remLeadMin != null) out['remLeadMin'] = remLeadMin;
    if (escalatedReminders != null) out['escalatedReminders'] = escalatedReminders;
    if (secondaryLeadMin != null) out['secondaryLeadMin'] = secondaryLeadMin;
    if (nightBeforeAlertEnabled != null) {
      out['nightBeforeAlertEnabled'] = nightBeforeAlertEnabled;
    }
    if (nightBeforeAlertHour != null) {
      out['nightBeforeAlertHour'] = nightBeforeAlertHour;
    }
    if (nightQuietModeEnabled != null) {
      out['nightQuietModeEnabled'] = nightQuietModeEnabled;
    }
    if (nightQuietStartHour != null) {
      out['nightQuietStartHour'] = nightQuietStartHour;
    }
    if (nightQuietEndHour != null) {
      out['nightQuietEndHour'] = nightQuietEndHour;
    }
    if (snoozeMinutes != null) {
      out['snoozeMinutes'] = snoozeMinutes;
    }
    if (pauseMusicOnAlarm != null) {
      out['pauseMusicOnAlarm'] = pauseMusicOnAlarm;
    }
    if (duringCallBehavior != null) {
      out['duringCallBehavior'] = duringCallBehavior!.value;
    }
    if (btCarDisconnectReminder != null) {
      out['btCarDisconnectReminder'] = btCarDisconnectReminder;
    }
    if (btCarDeviceName != null && btCarDeviceName!.trim().isNotEmpty) {
      out['btCarDeviceName'] = btCarDeviceName!.trim();
    }
    if (promptParkingNotePhoto != null) {
      out['promptParkingNotePhoto'] = promptParkingNotePhoto;
    }
    if (autoOfferCalendarIcs != null) {
      out['autoOfferCalendarIcs'] = autoOfferCalendarIcs;
    }
    if (alertProfile != null) out['alertProfile'] = alertProfile!.value;
    if (alertProfiles != null && alertProfiles!.isNotEmpty) {
      out['alertProfiles'] = {
        for (final entry in alertProfiles!.entries)
          entry.key.value: entry.value.toJson(),
      };
    }
    if (alarmTone != null) out['alarmTone'] = alarmTone!.value;
    if (alarmToneUri != null && alarmToneUri!.trim().isNotEmpty) {
      out['alarmToneUri'] = alarmToneUri!.trim();
    }
    if (alarmToneLabel != null && alarmToneLabel!.trim().isNotEmpty) {
      out['alarmToneLabel'] = alarmToneLabel!.trim();
    }
    if (alarmVolume != null) out['alarmVolume'] = alarmVolume;
    if (fadeInSeconds != null) out['fadeInSeconds'] = fadeInSeconds;
    if (vibrationPattern != null) out['vibrationPattern'] = vibrationPattern!.value;
    if (vibrationOnly != null) out['vibrationOnly'] = vibrationOnly;
    if (ttsAlerts != null) out['ttsAlerts'] = ttsAlerts;
    if (confirmFinishSession != null) {
      out['confirmFinishSession'] = confirmFinishSession;
    }
    if (mapView != null) out['mapView'] = mapView!.toJson();
    if (nearbyEnabled != null) out['nearbyEnabled'] = nearbyEnabled;
    if (nearbyRadiusMeters != null) {
      out['nearbyRadiusMeters'] = nearbyRadiusMeters;
    }
    if (nearbyAnchor != null) out['nearbyAnchor'] = nearbyAnchor!.value;
    if (vehicleProfile != null) out['vehicleProfile'] = vehicleProfile!.value;
    if (applyVehicleProfileToMap != null) {
      out['applyVehicleProfileToMap'] = applyVehicleProfileToMap;
    }
    if (preferFreeOverMetered != null) {
      out['preferFreeOverMetered'] = preferFreeOverMetered;
    }
    if (avoidNightCrimeZones != null) {
      out['avoidNightCrimeZones'] = avoidNightCrimeZones;
    }
    if (weatherRainAlertEnabled != null) {
      out['weatherRainAlertEnabled'] = weatherRainAlertEnabled;
    }
    if (weatherRainMinMm != null) out['weatherRainMinMm'] = weatherRainMinMm;
    if (weatherWindAlertEnabled != null) {
      out['weatherWindAlertEnabled'] = weatherWindAlertEnabled;
    }
    if (weatherWindMinKmh != null) out['weatherWindMinKmh'] = weatherWindMinKmh;
    if (blinkayBudgetAlertEnabled != null) {
      out['blinkayBudgetAlertEnabled'] = blinkayBudgetAlertEnabled;
    }
    if (blinkayMaxBudgetArs != null) {
      out['blinkayMaxBudgetArs'] = blinkayMaxBudgetArs;
    }
    if (residentMibaEnabled != null) {
      out['residentMibaEnabled'] = residentMibaEnabled;
    }
    if (residentMibaLat != null && residentMibaLng != null) {
      out['residentMibaLat'] = residentMibaLat;
      out['residentMibaLng'] = residentMibaLng;
      if (residentMibaLabel != null && residentMibaLabel!.trim().isNotEmpty) {
        out['residentMibaLabel'] = residentMibaLabel!.trim();
      }
    }
    if (coordinateFormat != null) out['coordinateFormat'] = coordinateFormat!.value;
    if (mapOrientation != null) out['mapOrientation'] = mapOrientation!.value;
    if (saveSearchHistory != null) out['saveSearchHistory'] = saveSearchHistory;
    if (visibleLayerChips != null) {
      out['visibleLayerChips'] =
          visibleLayerChips!.map((k) => k.key).toList(growable: false);
    }
    if (layerChipOrder != null) {
      out['layerChipOrder'] =
          layerChipOrder!.map((k) => k.key).toList(growable: false);
    }
    if (layerChipsVersion != null) {
      out['layerChipsVersion'] = layerChipsVersion;
    }
    if (uiScale != null) out['uiScale'] = uiScale!.value;
    if (highContrast != null) out['highContrast'] = highContrast;
    if (colorblindFriendly != null) {
      out['colorblindFriendly'] = colorblindFriendly;
    }
    if (highlightSelectedElement != null) {
      out['highlightSelectedElement'] = highlightSelectedElement;
    }
    if (reducedMotion != null) out['reducedMotion'] = reducedMotion;
    if (hapticAlerts != null) out['hapticAlerts'] = hapticAlerts;
    if (soundAlerts != null) out['soundAlerts'] = soundAlerts;
    if (offlineMode != null) out['offlineMode'] = offlineMode;
    return out;
  }

  StoredPreferences merge(
    StoredPreferences patch, {
    bool clearResidentMiba = false,
    bool clearAlarmToneUri = false,
    bool clearTtsVoiceName = false,
    bool clearBtCarDeviceName = false,
  }) {
    final mergedMap = <String, dynamic>{
      ...toJson(),
      ...patch.toJson(),
    };
    if (clearResidentMiba) {
      mergedMap.remove('residentMibaLat');
      mergedMap.remove('residentMibaLng');
      mergedMap.remove('residentMibaLabel');
      mergedMap['residentMibaEnabled'] = false;
    }
    if (clearAlarmToneUri ||
        (patch.alarmToneUri != null && patch.alarmToneUri!.trim().isEmpty)) {
      mergedMap.remove('alarmToneUri');
      mergedMap.remove('alarmToneLabel');
    }
    if (clearTtsVoiceName ||
        (patch.ttsVoiceName != null && patch.ttsVoiceName!.trim().isEmpty)) {
      mergedMap.remove('ttsVoiceName');
    }
    if (clearBtCarDeviceName ||
        (patch.btCarDeviceName != null && patch.btCarDeviceName!.trim().isEmpty)) {
      mergedMap.remove('btCarDeviceName');
    }
    if (patch.visibleLayerChips != null) {
      mergedMap['layerChipsVersion'] = currentChipsVersion;
    }
    return sanitizePreferences(mergedMap);
  }
}

const String prefsStorageKey = 'baquia_prefs_v1';
const String searchHistoryStorageKey = 'baquia_search_history_v1';
const int maxSearchHistoryItems = 12;
const int currentChipsVersion = 4;
const List<LayerChipKey> _v2NewChips = [
  LayerChipKey.entornos,
  LayerChipKey.zonasRestringidas,
  LayerChipKey.extrasUrbanos,
];
const List<LayerChipKey> _v3NewChips = [
  LayerChipKey.delitoAutomotor,
  LayerChipKey.riesgoHidrico,
  LayerChipKey.cortesTransito,
  LayerChipKey.contenedores,
  LayerChipKey.playasPublicas,
  LayerChipKey.camarasControl,
  LayerChipKey.cargadoresEv,
  LayerChipKey.arboladoRiesgo,
  LayerChipKey.estadiosAcarreo,
];
const List<LayerChipKey> _v4NewChips = [
  LayerChipKey.ochavas,
  LayerChipKey.driveways,
  LayerChipKey.reservas5m,
];

const MapViewport defaultCabaView = MapViewport(
  lng: -58.4027,
  lat: -34.5917,
  zoom: 15,
);

bool _isInsideCaba(double lat, double lng) {
  return lat.isFinite &&
      lng.isFinite &&
      lat >= -34.72 &&
      lat <= -34.51 &&
      lng >= -58.55 &&
      lng <= -58.32;
}

MapViewport? _clampViewport(Object? raw) {
  if (raw is! Map) return null;
  final lng = _toFiniteDouble(raw['lng']);
  final lat = _toFiniteDouble(raw['lat']);
  final zoom = _toFiniteDouble(raw['zoom']);
  if (lng == null || lat == null || zoom == null) return null;
  if (!_isInsideCaba(lat, lng)) {
    return null;
  }
  return MapViewport(
    lng: double.parse(lng.toStringAsFixed(5)),
    lat: double.parse(lat.toStringAsFixed(5)),
    zoom: math.max(11.0, math.min(18.5, double.parse(zoom.toStringAsFixed(2)))),
  );
}

double? _toFiniteDouble(Object? raw) {
  if (raw is num) {
    final d = raw.toDouble();
    return d.isFinite ? d : null;
  }
  if (raw is String) {
    final d = double.tryParse(raw);
    return (d != null && d.isFinite) ? d : null;
  }
  return null;
}

StoredPreferences sanitizePreferences(Object? raw) {
  if (raw is! Map) return const StoredPreferences();

  final darkMode = raw['darkMode'] is bool ? raw['darkMode'] as bool : null;
  final themeMode = raw['themeMode'] is String
      ? ThemeModePref.tryFromString(raw['themeMode'] as String)
      : null;
  final amoledBlack =
      raw['amoledBlack'] is bool ? raw['amoledBlack'] as bool : null;
  final language = raw['language'] is String
      ? AppLanguagePreference.tryFromString(raw['language'] as String)
      : null;
  final unitSystem = raw['unitSystem'] is String
      ? UnitSystem.tryFromString(raw['unitSystem'] as String)
      : null;
  final backExitBehavior = raw['backExitBehavior'] is String
      ? BackExitBehavior.tryFromString(raw['backExitBehavior'] as String)
      : null;
  final keepScreenOnMode = raw['keepScreenOnMode'] is String
      ? KeepScreenOnMode.tryFromString(raw['keepScreenOnMode'] as String)
      : null;
  int? autoDimSeconds;
  final rawDim = raw['autoDimSeconds'];
  if (rawDim is num && rawDim.isFinite) {
    final rounded = rawDim.round();
    autoDimSeconds = const [0, 30, 60, 120].contains(rounded) ? rounded : 0;
  }
  final preferredNavApp = raw['preferredNavApp'] is String
      ? PreferredNavApp.tryFromString(raw['preferredNavApp'] as String)
      : null;
  double? ttsSpeechRate;
  final rawRate = _toFiniteDouble(raw['ttsSpeechRate']);
  if (rawRate != null) {
    ttsSpeechRate =
        double.parse(math.max(0.75, math.min(1.4, rawRate)).toStringAsFixed(2));
  }
  String? ttsVoiceName;
  if (raw['ttsVoiceName'] is String) {
    final trimmed = (raw['ttsVoiceName'] as String).trim();
    if (trimmed.isNotEmpty) {
      ttsVoiceName = trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed;
    }
  }
  final ttsAudioDucking =
      raw['ttsAudioDucking'] is bool ? raw['ttsAudioDucking'] as bool : null;
  final ttsAudioChannel = raw['ttsAudioChannel'] is String
      ? TtsAudioChannel.tryFromString(raw['ttsAudioChannel'] as String)
      : null;
  final wifiOnlyHeavyDownloads = raw['wifiOnlyHeavyDownloads'] is bool
      ? raw['wifiOnlyHeavyDownloads'] as bool
      : null;
  int? cacheMaxMb;
  final rawCache = raw['cacheMaxMb'];
  if (rawCache is num && rawCache.isFinite) {
    const presets = [50, 100, 150, 250, 500];
    var best = presets.first;
    var minDiff = (rawCache - best).abs();
    for (final preset in presets) {
      final diff = (rawCache - preset).abs();
      if (diff < minDiff) {
        best = preset;
        minDiff = diff;
      }
    }
    cacheMaxMb = best;
  }

  int? stayHours;
  final rawStay = raw['stayHours'];
  if (rawStay is num && rawStay.isFinite && rawStay >= 1 && rawStay <= 72) {
    stayHours = rawStay.round();
  }

  final remEnabled =
      raw['remEnabled'] is bool ? raw['remEnabled'] as bool : null;

  int? remLeadMin;
  final rawLead = raw['remLeadMin'];
  if (rawLead is num && rawLead.isFinite && rawLead >= 5 && rawLead <= 720) {
    remLeadMin = rawLead.round();
  }

  final escalatedReminders = raw['escalatedReminders'] is bool
      ? raw['escalatedReminders'] as bool
      : null;
  int? secondaryLeadMin;
  final rawSecLead = raw['secondaryLeadMin'];
  if (rawSecLead is num && rawSecLead.isFinite) {
    secondaryLeadMin = math.max(5, math.min(120, rawSecLead.round()));
  }
  final nightBeforeAlertEnabled = raw['nightBeforeAlertEnabled'] is bool
      ? raw['nightBeforeAlertEnabled'] as bool
      : null;
  int? nightBeforeAlertHour;
  final rawNightHour = raw['nightBeforeAlertHour'];
  if (rawNightHour is num && rawNightHour.isFinite) {
    nightBeforeAlertHour = math.max(18, math.min(23, rawNightHour.round()));
  }
  final nightQuietModeEnabled = raw['nightQuietModeEnabled'] is bool
      ? raw['nightQuietModeEnabled'] as bool
      : null;
  int? nightQuietStartHour;
  final rawQuietStart = raw['nightQuietStartHour'];
  if (rawQuietStart is num && rawQuietStart.isFinite) {
    nightQuietStartHour = math.max(0, math.min(23, rawQuietStart.round()));
  }
  int? nightQuietEndHour;
  final rawQuietEnd = raw['nightQuietEndHour'];
  if (rawQuietEnd is num && rawQuietEnd.isFinite) {
    nightQuietEndHour = math.max(0, math.min(23, rawQuietEnd.round()));
  }
  int? snoozeMinutes;
  final rawSnooze = raw['snoozeMinutes'];
  if (rawSnooze is num && rawSnooze.isFinite) {
    final rounded = rawSnooze.round();
    snoozeMinutes = const [5, 10, 15].contains(rounded) ? rounded : 10;
  }
  final pauseMusicOnAlarm = raw['pauseMusicOnAlarm'] is bool
      ? raw['pauseMusicOnAlarm'] as bool
      : null;
  final duringCallBehavior = raw['duringCallBehavior'] is String
      ? DuringCallBehavior.tryFromString(raw['duringCallBehavior'] as String)
      : null;
  final btCarDisconnectReminder = raw['btCarDisconnectReminder'] is bool
      ? raw['btCarDisconnectReminder'] as bool
      : null;
  String? btCarDeviceName;
  if (raw['btCarDeviceName'] is String) {
    final trimmed = (raw['btCarDeviceName'] as String).trim();
    if (trimmed.isNotEmpty) {
      btCarDeviceName =
          trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed;
    }
  }
  final promptParkingNotePhoto = raw['promptParkingNotePhoto'] is bool
      ? raw['promptParkingNotePhoto'] as bool
      : null;
  final autoOfferCalendarIcs = raw['autoOfferCalendarIcs'] is bool
      ? raw['autoOfferCalendarIcs'] as bool
      : null;

  final alertProfile = raw['alertProfile'] is String
      ? AlertProfile.tryFromString(raw['alertProfile'] as String)
      : null;
  Map<AlertProfile, AlertProfileConfig>? alertProfiles;
  if (raw['alertProfiles'] is Map) {
    final rawProfiles = raw['alertProfiles'] as Map;
    final parsed = <AlertProfile, AlertProfileConfig>{};
    for (final id in AlertProfile.values) {
      final cfg = AlertProfileConfig.tryFromJson(
        rawProfiles[id.value],
        defaultAlertProfileConfig(id),
      );
      if (cfg != null) parsed[id] = cfg;
    }
    if (parsed.isNotEmpty) alertProfiles = parsed;
  }
  final alarmTone = raw['alarmTone'] is String
      ? AlarmTone.tryFromString(raw['alarmTone'] as String)
      : null;
  String? alarmToneUri;
  if (raw['alarmToneUri'] is String) {
    final trimmed = (raw['alarmToneUri'] as String).trim();
    if (trimmed.isNotEmpty && !trimmed.toLowerCase().startsWith('blob:')) {
      alarmToneUri = trimmed.length > 512 ? trimmed.substring(0, 512) : trimmed;
    }
  }
  String? alarmToneLabel;
  if (raw['alarmToneLabel'] is String) {
    final trimmed = (raw['alarmToneLabel'] as String).trim();
    if (trimmed.isNotEmpty) {
      alarmToneLabel =
          trimmed.length > 120 ? trimmed.substring(0, 120) : trimmed;
    }
  }
  double? alarmVolume;
  final rawAlarmVol = _toFiniteDouble(raw['alarmVolume']);
  if (rawAlarmVol != null) {
    alarmVolume = double.parse(
      math.max(0.1, math.min(1.0, rawAlarmVol)).toStringAsFixed(2),
    );
  }
  int? fadeInSeconds;
  final rawFade = raw['fadeInSeconds'];
  if (rawFade is num && rawFade.isFinite) {
    fadeInSeconds = math.max(0, math.min(60, rawFade.round()));
  }
  final vibrationPattern = raw['vibrationPattern'] is String
      ? VibrationPattern.tryFromString(raw['vibrationPattern'] as String)
      : null;
  final vibrationOnly =
      raw['vibrationOnly'] is bool ? raw['vibrationOnly'] as bool : null;
  final ttsAlerts = raw['ttsAlerts'] is bool ? raw['ttsAlerts'] as bool : null;
  final confirmFinishSession = raw['confirmFinishSession'] is bool
      ? raw['confirmFinishSession'] as bool
      : null;

  final mapView = _clampViewport(raw['mapView']);

  final nearbyEnabled =
      raw['nearbyEnabled'] is bool ? raw['nearbyEnabled'] as bool : null;

  int? nearbyRadiusMeters;
  final rawRadius = raw['nearbyRadiusMeters'];
  if (rawRadius is num && rawRadius.isFinite) {
    final snapped = (rawRadius / 50).round() * 50;
    nearbyRadiusMeters = math.max(100, math.min(3000, snapped));
  }

  final nearbyAnchor = raw['nearbyAnchor'] is String
      ? NearbyAnchorMode.tryFromString(raw['nearbyAnchor'] as String)
      : null;

  final vehicleProfile = raw['vehicleProfile'] is String
      ? VehicleProfile.tryFromString(raw['vehicleProfile'] as String)
      : null;
  final applyVehicleProfileToMap = raw['applyVehicleProfileToMap'] is bool
      ? raw['applyVehicleProfileToMap'] as bool
      : null;
  final preferFreeOverMetered = raw['preferFreeOverMetered'] is bool
      ? raw['preferFreeOverMetered'] as bool
      : null;
  final avoidNightCrimeZones = raw['avoidNightCrimeZones'] is bool
      ? raw['avoidNightCrimeZones'] as bool
      : null;
  final weatherRainAlertEnabled = raw['weatherRainAlertEnabled'] is bool
      ? raw['weatherRainAlertEnabled'] as bool
      : null;
  int? weatherRainMinMm;
  final rawRainMm = raw['weatherRainMinMm'];
  if (rawRainMm is num && rawRainMm.isFinite) {
    weatherRainMinMm = math.max(1, math.min(30, rawRainMm.round()));
  }
  final weatherWindAlertEnabled = raw['weatherWindAlertEnabled'] is bool
      ? raw['weatherWindAlertEnabled'] as bool
      : null;
  int? weatherWindMinKmh;
  final rawWindKmh = raw['weatherWindMinKmh'];
  if (rawWindKmh is num && rawWindKmh.isFinite) {
    weatherWindMinKmh = math.max(20, math.min(100, rawWindKmh.round()));
  }
  final blinkayBudgetAlertEnabled = raw['blinkayBudgetAlertEnabled'] is bool
      ? raw['blinkayBudgetAlertEnabled'] as bool
      : null;
  int? blinkayMaxBudgetArs;
  final rawBudget = raw['blinkayMaxBudgetArs'];
  if (rawBudget is num && rawBudget.isFinite) {
    final snapped = (rawBudget / 500).round() * 500;
    blinkayMaxBudgetArs = math.max(500, math.min(50000, snapped));
  }
  final residentMibaEnabled = raw['residentMibaEnabled'] is bool
      ? raw['residentMibaEnabled'] as bool
      : null;

  double? residentMibaLat;
  double? residentMibaLng;
  String? residentMibaLabel;
  final rawMibaLat = _toFiniteDouble(raw['residentMibaLat']);
  final rawMibaLng = _toFiniteDouble(raw['residentMibaLng']);
  if (rawMibaLat != null &&
      rawMibaLng != null &&
      _isInsideCaba(rawMibaLat, rawMibaLng)) {
    residentMibaLat = double.parse(rawMibaLat.toStringAsFixed(5));
    residentMibaLng = double.parse(rawMibaLng.toStringAsFixed(5));
    if (raw['residentMibaLabel'] is String) {
      final trimmed = (raw['residentMibaLabel'] as String).trim();
      if (trimmed.isNotEmpty) {
        residentMibaLabel =
            trimmed.length > 120 ? trimmed.substring(0, 120) : trimmed;
      }
    }
  }

  final coordinateFormat = raw['coordinateFormat'] is String
      ? CoordinateFormat.tryFromString(raw['coordinateFormat'] as String)
      : null;
  final mapOrientation = raw['mapOrientation'] is String
      ? MapOrientation.tryFromString(raw['mapOrientation'] as String)
      : null;
  final saveSearchHistory = raw['saveSearchHistory'] is bool
      ? raw['saveSearchHistory'] as bool
      : null;

  final savedVer = raw['layerChipsVersion'] is num
      ? (raw['layerChipsVersion'] as num).toInt()
      : 1;

  List<LayerChipKey>? visibleLayerChips;
  int? layerChipsVersion;
  if (raw['visibleLayerChips'] is List) {
    final seen = <LayerChipKey>{};
    for (final item in raw['visibleLayerChips'] as List) {
      if (item is String) {
        final chip = LayerChipKey.tryFromKey(item);
        if (chip != null) seen.add(chip);
      }
    }
    if (savedVer < 2) seen.addAll(_v2NewChips);
    if (savedVer < 3) seen.addAll(_v3NewChips);
    if (savedVer < 4) seen.addAll(_v4NewChips);
    visibleLayerChips =
        LayerChipKey.values.where(seen.contains).toList(growable: false);
    layerChipsVersion = currentChipsVersion;
  }

  List<LayerChipKey>? layerChipOrder;
  if (raw['layerChipOrder'] is List) {
    final seen = <LayerChipKey>{};
    final ordered = <LayerChipKey>[];
    for (final item in raw['layerChipOrder'] as List) {
      if (item is String) {
        final chip = LayerChipKey.tryFromKey(item);
        if (chip != null && seen.add(chip)) {
          ordered.add(chip);
        }
      }
    }
    for (final chip in LayerChipKey.values) {
      if (seen.add(chip)) ordered.add(chip);
    }
    layerChipOrder = List<LayerChipKey>.unmodifiable(ordered);
  }

  final uiScale = raw['uiScale'] is String
      ? UiScale.tryFromString(raw['uiScale'] as String)
      : null;

  final highContrast =
      raw['highContrast'] is bool ? raw['highContrast'] as bool : null;
  final colorblindFriendly = raw['colorblindFriendly'] is bool
      ? raw['colorblindFriendly'] as bool
      : null;
  final highlightSelectedElement = raw['highlightSelectedElement'] is bool
      ? raw['highlightSelectedElement'] as bool
      : null;
  final reducedMotion =
      raw['reducedMotion'] is bool ? raw['reducedMotion'] as bool : null;
  final hapticAlerts =
      raw['hapticAlerts'] is bool ? raw['hapticAlerts'] as bool : null;
  final soundAlerts =
      raw['soundAlerts'] is bool ? raw['soundAlerts'] as bool : null;
  final offlineMode =
      raw['offlineMode'] is bool ? raw['offlineMode'] as bool : null;

  return StoredPreferences(
    darkMode: darkMode,
    themeMode: themeMode,
    amoledBlack: amoledBlack,
    language: language,
    unitSystem: unitSystem,
    backExitBehavior: backExitBehavior,
    keepScreenOnMode: keepScreenOnMode,
    autoDimSeconds: autoDimSeconds,
    preferredNavApp: preferredNavApp,
    ttsSpeechRate: ttsSpeechRate,
    ttsVoiceName: ttsVoiceName,
    ttsAudioDucking: ttsAudioDucking,
    ttsAudioChannel: ttsAudioChannel,
    wifiOnlyHeavyDownloads: wifiOnlyHeavyDownloads,
    cacheMaxMb: cacheMaxMb,
    stayHours: stayHours,
    remEnabled: remEnabled,
    remLeadMin: remLeadMin,
    escalatedReminders: escalatedReminders,
    secondaryLeadMin: secondaryLeadMin,
    nightBeforeAlertEnabled: nightBeforeAlertEnabled,
    nightBeforeAlertHour: nightBeforeAlertHour,
    nightQuietModeEnabled: nightQuietModeEnabled,
    nightQuietStartHour: nightQuietStartHour,
    nightQuietEndHour: nightQuietEndHour,
    snoozeMinutes: snoozeMinutes,
    pauseMusicOnAlarm: pauseMusicOnAlarm,
    duringCallBehavior: duringCallBehavior,
    btCarDisconnectReminder: btCarDisconnectReminder,
    btCarDeviceName: btCarDeviceName,
    promptParkingNotePhoto: promptParkingNotePhoto,
    autoOfferCalendarIcs: autoOfferCalendarIcs,
    alertProfile: alertProfile,
    alertProfiles: alertProfiles,
    alarmTone: alarmTone,
    alarmToneUri: alarmToneUri,
    alarmToneLabel: alarmToneLabel,
    alarmVolume: alarmVolume,
    fadeInSeconds: fadeInSeconds,
    vibrationPattern: vibrationPattern,
    vibrationOnly: vibrationOnly,
    ttsAlerts: ttsAlerts,
    confirmFinishSession: confirmFinishSession,
    mapView: mapView,
    nearbyEnabled: nearbyEnabled,
    nearbyRadiusMeters: nearbyRadiusMeters,
    nearbyAnchor: nearbyAnchor,
    vehicleProfile: vehicleProfile,
    applyVehicleProfileToMap: applyVehicleProfileToMap,
    preferFreeOverMetered: preferFreeOverMetered,
    avoidNightCrimeZones: avoidNightCrimeZones,
    weatherRainAlertEnabled: weatherRainAlertEnabled,
    weatherRainMinMm: weatherRainMinMm,
    weatherWindAlertEnabled: weatherWindAlertEnabled,
    weatherWindMinKmh: weatherWindMinKmh,
    blinkayBudgetAlertEnabled: blinkayBudgetAlertEnabled,
    blinkayMaxBudgetArs: blinkayMaxBudgetArs,
    residentMibaEnabled: residentMibaEnabled,
    residentMibaLat: residentMibaLat,
    residentMibaLng: residentMibaLng,
    residentMibaLabel: residentMibaLabel,
    coordinateFormat: coordinateFormat,
    mapOrientation: mapOrientation,
    saveSearchHistory: saveSearchHistory,
    visibleLayerChips: visibleLayerChips,
    layerChipOrder: layerChipOrder,
    layerChipsVersion: layerChipsVersion,
    uiScale: uiScale,
    highContrast: highContrast,
    colorblindFriendly: colorblindFriendly,
    highlightSelectedElement: highlightSelectedElement,
    reducedMotion: reducedMotion,
    hapticAlerts: hapticAlerts,
    soundAlerts: soundAlerts,
    offlineMode: offlineMode,
  );
}

const String baquiaEcosystemBackupSchema = BaquiaBackupCodec.schema;
const int baquiaEcosystemBackupVersion = BaquiaBackupCodec.schemaVersion;

class ParsedPreferencesImport {
  const ParsedPreferencesImport({
    required this.preferences,
    required this.isFullParkingBackup,
    required this.sourceApp,
  });

  final StoredPreferences preferences;
  final bool isFullParkingBackup;
  final BaquiaBackupSourceApp sourceApp;
}

int _snapAutoDimSeconds(int seconds) {
  if (seconds <= 0) return 0;
  const presets = [30, 60, 120];
  var best = presets.first;
  var minDiff = (seconds - best).abs();
  for (final p in presets) {
    final diff = (seconds - p).abs();
    if (diff < minDiff) {
      best = p;
      minDiff = diff;
    }
  }
  return best;
}

String? _normalizeCrossAppPreferredNavApp(dynamic raw) =>
    BaquiaBackupCodec.normalizePreferredNavAppWire(raw);

String? _normalizeCrossAppBackExit(dynamic raw) =>
    BaquiaBackupCodec.normalizeBackExitWire(raw);

bool _isPortableAlarmToneUri(String? uri) =>
    BaquiaBackupCodec.isPortableAlarmToneUri(uri);

Map<String, dynamic> buildParkingSharedBackup(StoredPreferences prefs) {
  final shared = <String, dynamic>{};
  if (prefs.themeMode != null) {
    shared['themeMode'] = prefs.themeMode!.value;
  } else if (prefs.darkMode != null) {
    shared['themeMode'] = prefs.darkMode! ? 'dark' : 'light';
  }
  if (prefs.amoledBlack != null) shared['amoledBlack'] = prefs.amoledBlack;
  if (prefs.language != null) shared['language'] = prefs.language!.value;
  if (prefs.unitSystem != null) shared['unitSystem'] = prefs.unitSystem!.value;
  if (prefs.coordinateFormat != null) {
    shared['coordinateFormat'] = prefs.coordinateFormat!.value;
  }
  if (prefs.mapOrientation != null) {
    shared['mapOrientation'] = prefs.mapOrientation!.value;
  }
  if (prefs.preferredNavApp != null) {
    shared['preferredNavApp'] = prefs.preferredNavApp!.value;
  }
  if (prefs.keepScreenOnMode != null) {
    shared['keepScreenOnMode'] = prefs.keepScreenOnMode!.value;
  }
  if (prefs.autoDimSeconds != null) {
    shared['autoDimSeconds'] = prefs.autoDimSeconds;
  }
  if (prefs.backExitBehavior != null) {
    shared['backExitBehavior'] = prefs.backExitBehavior!.value;
  }
  if (prefs.wifiOnlyHeavyDownloads != null) {
    shared['wifiOnlyHeavyDownloads'] = prefs.wifiOnlyHeavyDownloads;
  }
  if (prefs.cacheMaxMb != null) shared['cacheMaxMb'] = prefs.cacheMaxMb;
  if (prefs.offlineMode != null) shared['offlineMode'] = prefs.offlineMode;
  if (prefs.uiScale != null) shared['uiScale'] = prefs.uiScale!.value;
  if (prefs.highContrast != null) shared['highContrast'] = prefs.highContrast;
  if (prefs.colorblindFriendly != null) {
    shared['colorblindFriendly'] = prefs.colorblindFriendly;
  }
  if (prefs.reducedMotion != null) shared['reducedMotion'] = prefs.reducedMotion;
  if (prefs.alertProfile != null) {
    shared['alertProfile'] = prefs.alertProfile!.value;
  }
  if (prefs.alarmVolume != null) shared['alarmVolume'] = prefs.alarmVolume;
  if (prefs.fadeInSeconds != null) shared['fadeInSeconds'] = prefs.fadeInSeconds;
  if (prefs.vibrationPattern != null) {
    shared['vibrationPattern'] = prefs.vibrationPattern!.value;
  }
  if (prefs.vibrationOnly != null) shared['vibrationOnly'] = prefs.vibrationOnly;
  if (prefs.hapticAlerts != null) shared['hapticAlerts'] = prefs.hapticAlerts;
  if (prefs.soundAlerts != null) shared['soundAlerts'] = prefs.soundAlerts;
  if (prefs.ttsAlerts != null) shared['ttsAlerts'] = prefs.ttsAlerts;
  if (prefs.ttsSpeechRate != null) shared['ttsSpeechRate'] = prefs.ttsSpeechRate;
  if (prefs.ttsVoiceName != null && prefs.ttsVoiceName!.trim().isNotEmpty) {
    shared['ttsVoiceName'] = prefs.ttsVoiceName!.trim();
  }
  if (prefs.ttsAudioDucking != null) {
    shared['ttsAudioDucking'] = prefs.ttsAudioDucking;
  }
  if (prefs.ttsAudioChannel != null) {
    shared['ttsAudioChannel'] = prefs.ttsAudioChannel!.value;
  }
  if (prefs.pauseMusicOnAlarm != null) {
    shared['pauseMusicOnAlarm'] = prefs.pauseMusicOnAlarm;
  }
  if (prefs.duringCallBehavior != null) {
    shared['duringCallBehavior'] = prefs.duringCallBehavior!.value;
  }
  if (prefs.nightQuietModeEnabled != null) {
    shared['nightQuietModeEnabled'] = prefs.nightQuietModeEnabled;
  }
  if (prefs.nightQuietStartHour != null) {
    shared['nightQuietStartHour'] = prefs.nightQuietStartHour;
  }
  if (prefs.nightQuietEndHour != null) {
    shared['nightQuietEndHour'] = prefs.nightQuietEndHour;
  }
  if (prefs.snoozeMinutes != null) shared['snoozeMinutes'] = prefs.snoozeMinutes;
  if (_isPortableAlarmToneUri(prefs.alarmToneUri)) {
    shared['alarmToneUri'] = prefs.alarmToneUri!.trim();
    if (prefs.alarmToneLabel != null && prefs.alarmToneLabel!.trim().isNotEmpty) {
      shared['alarmToneLabel'] = prefs.alarmToneLabel!.trim();
    }
  }
  if (prefs.vehicleProfile != null) {
    shared['vehicleProfile'] = prefs.vehicleProfile!.value;
  }
  if (prefs.btCarDeviceName != null && prefs.btCarDeviceName!.trim().isNotEmpty) {
    shared['btCarDeviceName'] = prefs.btCarDeviceName!.trim();
  }
  return shared;
}

StoredPreferences _mapSharedOrForeignToParking(Map<dynamic, dynamic> raw) {
  final mapped = <String, dynamic>{};

  final rawTheme = raw['themeMode'] ?? raw['themePreference'];
  if (rawTheme == 'system' || rawTheme == 'light' || rawTheme == 'dark') {
    mapped['themeMode'] = rawTheme;
    if (rawTheme == 'dark') {
      mapped['darkMode'] = true;
    } else if (rawTheme == 'light') {
      mapped['darkMode'] = false;
    }
  } else if (raw['darkTheme'] is bool) {
    final isDark = raw['darkTheme'] as bool;
    mapped['themeMode'] = isDark ? 'dark' : 'light';
    mapped['darkMode'] = isDark;
  } else if (raw['darkMode'] is bool) {
    mapped['darkMode'] = raw['darkMode'];
  }
  if (raw['amoledBlack'] is bool) mapped['amoledBlack'] = raw['amoledBlack'];

  final rawLang = raw['language'] ?? raw['languagePreference'] ?? raw['languageCode'];
  if (rawLang == 'auto' || rawLang == 'system') {
    mapped['language'] = 'system';
  } else if (rawLang == 'es' || rawLang == 'en' || rawLang == 'pt') {
    mapped['language'] = rawLang;
  }

  if (raw['unitSystem'] == 'metric' || raw['unitSystem'] == 'imperial') {
    mapped['unitSystem'] = raw['unitSystem'];
  }
  if (raw['coordinateFormat'] == 'decimal' || raw['coordinateFormat'] == 'dms') {
    mapped['coordinateFormat'] = raw['coordinateFormat'];
  }
  final rawOrient = raw['mapOrientation'] ?? raw['mapOrientationMode'];
  if (rawOrient == 'northUp' || rawOrient == 'headingUp') {
    mapped['mapOrientation'] = rawOrient;
  } else if (rawOrient == 'manualLocked') {
    mapped['mapOrientation'] = 'northUp';
  }
  final navApp = _normalizeCrossAppPreferredNavApp(raw['preferredNavApp']);
  if (navApp != null) mapped['preferredNavApp'] = navApp;

  if (raw['keepScreenOnMode'] is String) {
    mapped['keepScreenOnMode'] = raw['keepScreenOnMode'];
  }
  if (raw['autoDimSeconds'] is num && (raw['autoDimSeconds'] as num).isFinite) {
    mapped['autoDimSeconds'] = _snapAutoDimSeconds((raw['autoDimSeconds'] as num).round());
  }
  final backExit = _normalizeCrossAppBackExit(raw['backExitBehavior']);
  if (backExit != null) mapped['backExitBehavior'] = backExit;
  if (raw['wifiOnlyHeavyDownloads'] is bool) {
    mapped['wifiOnlyHeavyDownloads'] = raw['wifiOnlyHeavyDownloads'];
  }
  if (raw['cacheMaxMb'] is num && (raw['cacheMaxMb'] as num).isFinite) {
    mapped['cacheMaxMb'] = raw['cacheMaxMb'];
  }
  if (raw['offlineMode'] is bool) mapped['offlineMode'] = raw['offlineMode'];
  if (raw['uiScale'] is String) mapped['uiScale'] = raw['uiScale'];
  if (raw['highContrast'] is bool) mapped['highContrast'] = raw['highContrast'];
  if (raw['colorblindFriendly'] is bool) {
    mapped['colorblindFriendly'] = raw['colorblindFriendly'];
  }
  if (raw['reducedMotion'] is bool) mapped['reducedMotion'] = raw['reducedMotion'];

  final rawProfile = raw['alertProfile'] ?? raw['alarmProfile'];
  if (rawProfile == 'soft' || rawProfile == 'medium' || rawProfile == 'intense') {
    mapped['alertProfile'] = rawProfile;
  }
  if (raw['alarmVolume'] is num) mapped['alarmVolume'] = raw['alarmVolume'];
  if (raw['fadeInSeconds'] is num) mapped['fadeInSeconds'] = raw['fadeInSeconds'];
  if (raw['vibrationPattern'] is String) {
    mapped['vibrationPattern'] = raw['vibrationPattern'];
  }
  if (raw['vibrationOnly'] is bool) mapped['vibrationOnly'] = raw['vibrationOnly'];

  final rawHaptic = raw['hapticAlerts'] ?? raw['vibrateAlerts'];
  if (rawHaptic is bool) {
    mapped['hapticAlerts'] = rawHaptic;
    if (mapped['vibrationPattern'] == null) {
      mapped['vibrationPattern'] = rawHaptic ? 'rapidPulses' : 'off';
    }
  } else if (raw['vibrationPattern'] is String) {
    mapped['hapticAlerts'] = raw['vibrationPattern'] != 'off';
  }
  final rawSound = raw['soundAlerts'] ?? raw['beepAlertsEnabled'];
  if (rawSound is bool) {
    mapped['soundAlerts'] = rawSound;
  } else if (raw['vibrationOnly'] is bool) {
    mapped['soundAlerts'] = !(raw['vibrationOnly'] as bool);
  }
  final rawTts = raw['ttsAlerts'] ?? raw['ttsEnabled'] ?? raw['voiceAlertsEnabled'];
  if (rawTts is bool) mapped['ttsAlerts'] = rawTts;

  if (raw['ttsSpeechRate'] is num) mapped['ttsSpeechRate'] = raw['ttsSpeechRate'];
  if (raw['ttsVoiceName'] is String && (raw['ttsVoiceName'] as String).trim().isNotEmpty) {
    mapped['ttsVoiceName'] = (raw['ttsVoiceName'] as String).trim();
  }
  if (raw['ttsAudioDucking'] is bool) mapped['ttsAudioDucking'] = raw['ttsAudioDucking'];
  if (raw['ttsAudioChannel'] is String) mapped['ttsAudioChannel'] = raw['ttsAudioChannel'];
  if (raw['pauseMusicOnAlarm'] is bool) {
    mapped['pauseMusicOnAlarm'] = raw['pauseMusicOnAlarm'];
  }
  if (raw['duringCallBehavior'] is String) {
    mapped['duringCallBehavior'] = raw['duringCallBehavior'];
  }

  if (raw['nightQuietModeEnabled'] is bool) {
    mapped['nightQuietModeEnabled'] = raw['nightQuietModeEnabled'];
  }
  if (raw['nightQuietStartHour'] is num) {
    mapped['nightQuietStartHour'] = raw['nightQuietStartHour'];
  }
  if (raw['nightQuietEndHour'] is num) {
    mapped['nightQuietEndHour'] = raw['nightQuietEndHour'];
  }
  if (raw['snoozeMinutes'] is num) mapped['snoozeMinutes'] = raw['snoozeMinutes'];

  if (raw['alarmToneUri'] is String &&
      _isPortableAlarmToneUri(raw['alarmToneUri'] as String)) {
    mapped['alarmToneUri'] = (raw['alarmToneUri'] as String).trim();
    if (raw['alarmToneLabel'] is String &&
        (raw['alarmToneLabel'] as String).trim().isNotEmpty) {
      mapped['alarmToneLabel'] = (raw['alarmToneLabel'] as String).trim();
    }
  }

  if (raw['vehicleProfile'] == 'car' ||
      raw['vehicleProfile'] == 'moto' ||
      raw['vehicleProfile'] == 'utility') {
    mapped['vehicleProfile'] = raw['vehicleProfile'];
  } else if (raw['vehicleProfile'] == 'truck') {
    mapped['vehicleProfile'] = 'utility';
  }
  final rawBt = raw['btCarDeviceName'] ?? raw['bluetoothCarName'];
  if (rawBt is String && rawBt.trim().isNotEmpty) {
    mapped['btCarDeviceName'] = rawBt.trim();
  }

  final sanitized = sanitizePreferences(mapped);

  if (sanitized.alertProfile != null ||
      sanitized.alarmVolume != null ||
      sanitized.fadeInSeconds != null ||
      sanitized.vibrationPattern != null ||
      sanitized.vibrationOnly != null ||
      sanitized.soundAlerts != null ||
      sanitized.hapticAlerts != null ||
      sanitized.ttsAlerts != null) {
    final pid = sanitized.alertProfile ?? AlertProfile.medium;
    final profiles = Map<AlertProfile, AlertProfileConfig>.from(
      resolveAlertProfiles(null),
    );
    final baseCfg = profiles[pid]!;
    profiles[pid] = baseCfg.copyWith(
      alarmVolume: sanitized.alarmVolume,
      fadeInSeconds: sanitized.fadeInSeconds,
      vibrationPattern: sanitized.vibrationPattern,
      vibrationOnly: sanitized.vibrationOnly,
      soundAlerts: sanitized.soundAlerts,
      hapticAlerts: sanitized.hapticAlerts,
      ttsAlerts: sanitized.ttsAlerts,
    );
    final updatedJson = sanitized.toJson();
    updatedJson['alertProfiles'] = {
      for (final entry in profiles.entries) entry.key.value: entry.value.toJson(),
    };
    return sanitizePreferences(updatedJson);
  }

  return sanitized;
}

String exportPreferencesJson(
  StoredPreferences prefs, {
  DateTime? exportedAt,
  bool compact = false,
}) {
  final rawMap = prefs.toJson();
  if (rawMap['visibleLayerChips'] != null && rawMap['layerChipsVersion'] == null) {
    rawMap['layerChipsVersion'] = currentChipsVersion;
  }
  var sanitized = sanitizePreferences(rawMap);
  final sanitizedMap = sanitized.toJson();
  if (sanitized.alarmToneUri != null &&
      !_isPortableAlarmToneUri(sanitized.alarmToneUri)) {
    sanitizedMap.remove('alarmToneUri');
    sanitizedMap.remove('alarmToneLabel');
    sanitized = sanitizePreferences(sanitizedMap);
  }
  final payload = <String, dynamic>{
    'schema': baquiaEcosystemBackupSchema,
    'schemaVersion': baquiaEcosystemBackupVersion,
    'sourceApp': 'parking',
    'app': 'baquia-estacionar',
    'version': 1,
    'exportedAt': (exportedAt ?? DateTime.now().toUtc()).toIso8601String(),
    'shared': buildParkingSharedBackup(sanitized),
    'apps': <String, dynamic>{
      'parking': <String, dynamic>{
        'version': 1,
        'preferences': sanitizedMap,
      },
    },
    'preferences': sanitizedMap,
  };
  return compact
      ? jsonEncode(payload)
      : const JsonEncoder.withIndent('  ').convert(payload);
}

ParsedPreferencesImport parseImportedPreferencesEnvelope(String text) {
  final dynamic parsed = jsonDecode(text);
  if (parsed is! Map) {
    throw const FormatException('Archivo de configuración inválido.');
  }

  // 1. Unified Baquía Ecosystem Backup format
  if (parsed['schema'] == baquiaEcosystemBackupSchema) {
    final version = parsed['schemaVersion'] is num
        ? (parsed['schemaVersion'] as num).toInt()
        : 1;
    if (version > baquiaEcosystemBackupVersion) {
      throw FormatException('Versión de respaldo no soportada ($version).');
    }
    final rawSource = parsed['sourceApp'];
    final sourceApp = rawSource == 'parking'
        ? BaquiaBackupSourceApp.parking
        : rawSource == 'alarm'
            ? BaquiaBackupSourceApp.alarm
            : rawSource == 'radar'
                ? BaquiaBackupSourceApp.radar
                : BaquiaBackupSourceApp.unknown;

    final apps = parsed['apps'] is Map ? parsed['apps'] as Map : null;
    final parkingSection =
        apps?['parking'] is Map ? apps!['parking'] as Map : null;
    final parkingPrefsRaw = parkingSection?['preferences'] is Map
        ? parkingSection!['preferences']
        : parsed['preferences'] is Map
            ? parsed['preferences']
            : null;
    if (parkingPrefsRaw is Map) {
      final sanitized = sanitizePreferences(parkingPrefsRaw);
      if (!sanitized.isEmpty) {
        return ParsedPreferencesImport(
          preferences: sanitized,
          isFullParkingBackup: true,
          sourceApp: BaquiaBackupSourceApp.parking,
        );
      }
    }

    if (parsed['shared'] is Map) {
      final mapped = _mapSharedOrForeignToParking(parsed['shared'] as Map);
      if (!mapped.isEmpty) {
        return ParsedPreferencesImport(
          preferences: mapped,
          isFullParkingBackup: false,
          sourceApp: sourceApp,
        );
      }
    }
    throw const FormatException(
      'El archivo no contiene preferencias compatibles con Baquía Estacionar.',
    );
  }

  // 2. Legacy GPS_Parking format
  if (parsed['preferences'] is Map) {
    final sanitized = sanitizePreferences(parsed['preferences']);
    if (sanitized.isEmpty) {
      throw const FormatException(
        'El archivo no contiene preferencias válidas de Baquía Estacionar.',
      );
    }
    return ParsedPreferencesImport(
      preferences: sanitized,
      isFullParkingBackup: true,
      sourceApp: BaquiaBackupSourceApp.parking,
    );
  }

  // 3. Legacy GPS_Radar (`schema: "baquia-radar-config-v1"`) or Legacy GPS_Alarm (`settings: { ... }`)
  if (parsed['settings'] is Map) {
    final settingsMap = parsed['settings'] as Map;
    final isRadar = parsed['schema'] == 'baquia-radar-config-v1' ||
        settingsMap.containsKey('speedToleranceKmh') ||
        settingsMap.containsKey('enabledTypes');
    final mapped = _mapSharedOrForeignToParking(settingsMap);
    if (mapped.isEmpty) {
      throw const FormatException(
        'El archivo no contiene preferencias compatibles con Baquía Estacionar.',
      );
    }
    return ParsedPreferencesImport(
      preferences: mapped,
      isFullParkingBackup: false,
      sourceApp:
          isRadar ? BaquiaBackupSourceApp.radar : BaquiaBackupSourceApp.alarm,
    );
  }

  // 4. Bare map (direct Parking JSON or cross-app shared keys)
  final direct = sanitizePreferences(parsed);
  if (!direct.isEmpty) {
    return ParsedPreferencesImport(
      preferences: direct,
      isFullParkingBackup: true,
      sourceApp: BaquiaBackupSourceApp.parking,
    );
  }
  final fallback = _mapSharedOrForeignToParking(parsed);
  if (!fallback.isEmpty) {
    return ParsedPreferencesImport(
      preferences: fallback,
      isFullParkingBackup: false,
      sourceApp: BaquiaBackupSourceApp.unknown,
    );
  }
  throw const FormatException(
    'El archivo no contiene preferencias válidas de Baquía Estacionar.',
  );
}

StoredPreferences parseImportedPreferencesJson(String text) {
  return parseImportedPreferencesEnvelope(text).preferences;
}

class PreferencesRepository {
  PreferencesRepository(this._prefs);

  final SharedPreferences _prefs;

  static Future<PreferencesRepository> open() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferencesRepository(prefs);
  }

  StoredPreferences load() {
    try {
      final raw = _prefs.getString(prefsStorageKey);
      if (raw == null || raw.isEmpty) return const StoredPreferences();
      return sanitizePreferences(jsonDecode(raw));
    } catch (_) {
      return const StoredPreferences();
    }
  }

  Future<StoredPreferences> savePatch(
    StoredPreferences patch, {
    bool clearResidentMiba = false,
    bool clearAlarmToneUri = false,
    bool clearTtsVoiceName = false,
    bool clearBtCarDeviceName = false,
  }) async {
    final current = load();
    final merged = current.merge(
      patch,
      clearResidentMiba: clearResidentMiba,
      clearAlarmToneUri: clearAlarmToneUri,
      clearTtsVoiceName: clearTtsVoiceName,
      clearBtCarDeviceName: clearBtCarDeviceName,
    );
    try {
      await _prefs.setString(prefsStorageKey, jsonEncode(merged.toJson()));
    } catch (_) {
      // Ignore storage write failures gracefully.
    }
    return merged;
  }

  Future<StoredPreferences> replaceAll(StoredPreferences prefs) async {
    final rawMap = prefs.toJson();
    if (rawMap['visibleLayerChips'] != null && rawMap['layerChipsVersion'] == null) {
      rawMap['layerChipsVersion'] = currentChipsVersion;
    }
    final sanitized = sanitizePreferences(rawMap);
    try {
      await _prefs.setString(prefsStorageKey, jsonEncode(sanitized.toJson()));
    } catch (_) {
      // Ignore storage write failures gracefully.
    }
    return sanitized;
  }

  Future<void> clear() async {
    await _prefs.remove(prefsStorageKey);
  }

  List<SearchHistoryItem> loadSearchHistory() {
    try {
      final raw = _prefs.getString(searchHistoryStorageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final items = <SearchHistoryItem>[];
      for (final item in decoded) {
        final parsed = SearchHistoryItem.tryFromJson(item);
        if (parsed != null) items.add(parsed);
        if (items.length >= maxSearchHistoryItems) break;
      }
      return List<SearchHistoryItem>.unmodifiable(items);
    } catch (_) {
      return const [];
    }
  }

  Future<List<SearchHistoryItem>> addSearchHistoryEntry({
    required String label,
    String? sub,
    required double lat,
    required double lng,
  }) async {
    final cleanLabel = label.trim();
    if (cleanLabel.isEmpty || !_isInsideCaba(lat, lng)) {
      return loadSearchHistory();
    }
    final normalized = cleanLabel.toLowerCase();
    final prev = loadSearchHistory()
        .where((e) => e.label.toLowerCase() != normalized)
        .toList();
    final entry = SearchHistoryItem(
      label: cleanLabel.length > 120 ? cleanLabel.substring(0, 120) : cleanLabel,
      sub: (sub?.trim().isNotEmpty ?? false)
          ? (sub!.trim().length > 120 ? sub.trim().substring(0, 120) : sub.trim())
          : null,
      lat: double.parse(lat.toStringAsFixed(5)),
      lng: double.parse(lng.toStringAsFixed(5)),
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final next = <SearchHistoryItem>[entry, ...prev].take(maxSearchHistoryItems).toList();
    try {
      await _prefs.setString(
        searchHistoryStorageKey,
        jsonEncode(next.map((e) => e.toJson()).toList(growable: false)),
      );
    } catch (_) {
      // ignore
    }
    return List<SearchHistoryItem>.unmodifiable(next);
  }

  Future<void> clearSearchHistory() async {
    await _prefs.remove(searchHistoryStorageKey);
  }

  static const String legalDisclaimerVersion = 'v1';
  static const String legalDisclaimerAcceptedKey =
      'baquia_legal_disclaimer_accepted_v1';
  static const String legalDisclaimerVersionKey =
      'baquia_legal_disclaimer_version';
  static const String legalDisclaimerAcceptedAtKey =
      'baquia_legal_disclaimer_accepted_at_ms';

  bool loadLegalDisclaimerAccepted() {
    try {
      return _prefs.getBool(legalDisclaimerAcceptedKey) == true;
    } catch (_) {
      return false;
    }
  }

  String? loadLegalDisclaimerVersion() {
    try {
      return _prefs.getString(legalDisclaimerVersionKey);
    } catch (_) {
      return null;
    }
  }

  int? loadLegalDisclaimerAcceptedAtMs() {
    try {
      return _prefs.getInt(legalDisclaimerAcceptedAtKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> setLegalDisclaimerAccepted(bool accepted) async {
    try {
      await _prefs.setBool(legalDisclaimerAcceptedKey, accepted);
      if (accepted) {
        await _prefs.setString(
          legalDisclaimerVersionKey,
          legalDisclaimerVersion,
        );
        await _prefs.setInt(
          legalDisclaimerAcceptedAtKey,
          DateTime.now().millisecondsSinceEpoch,
        );
      } else {
        await _prefs.remove(legalDisclaimerVersionKey);
        await _prefs.remove(legalDisclaimerAcceptedAtKey);
      }
    } catch (_) {
      // ignore
    }
  }
}
