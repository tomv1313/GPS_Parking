import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/parking_strings.dart';
import '../../data/offline_data_loader.dart';
import '../../data/preferences_repository.dart';
import '../../services/geocode_service.dart';
import '../../services/local_pmtiles_provider.dart';
import '../../services/location_service.dart';
import '../../services/official_clock_service.dart';
import '../../services/parking_alarm_service.dart';
import '../../services/parking_cloud_service.dart';
import '../../services/parking_routing_service.dart';

final officialClockServiceProvider = Provider<OfficialClockService>((ref) {
  final service = OfficialClockService();
  ref.onDispose(service.dispose);
  return service;
});

final localPmtilesProvider = Provider<LocalPmtilesProvider>((ref) {
  final provider = LocalPmtilesProvider();
  ref.onDispose(() {
    provider.dispose();
  });
  return provider;
});

final locationServiceProvider = Provider<LocationService>((ref) {
  final clock = ref.watch(officialClockServiceProvider);
  return LocationService(clockService: clock);
});

final geocodeServiceProvider = Provider<GeocodeService>((ref) {
  final service = GeocodeService();
  ref.onDispose(service.dispose);
  return service;
});

final parkingAlarmServiceProvider = Provider<ParkingAlarmService>((ref) {
  return ParkingAlarmService();
});

final parkingCloudServiceProvider = Provider<ParkingCloudService>((ref) {
  final service = ParkingCloudService();
  ref.onDispose(service.dispose);
  return service;
});

final parkingRoutingServiceProvider = Provider<ParkingRoutingService>((ref) {
  final service = ParkingRoutingService();
  ref.onDispose(service.dispose);
  return service;
});

final offlineDataLoaderProvider = Provider<OfflineDataLoader>((ref) {
  return OfflineDataLoader();
});

class DarkModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setDarkMode(bool value) => state = value;

  void toggle() => state = !state;
}

final darkModeProvider = NotifierProvider<DarkModeNotifier, bool>(
  DarkModeNotifier.new,
);

class ThemeModePrefNotifier extends Notifier<ThemeModePref> {
  @override
  ThemeModePref build() => ThemeModePref.light;

  void setThemeMode(ThemeModePref value) => state = value;
}

final themeModePrefProvider =
    NotifierProvider<ThemeModePrefNotifier, ThemeModePref>(
  ThemeModePrefNotifier.new,
);

class AmoledBlackNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setAmoledBlack(bool value) => state = value;
}

final amoledBlackProvider = NotifierProvider<AmoledBlackNotifier, bool>(
  AmoledBlackNotifier.new,
);

class UiScaleNotifier extends Notifier<UiScale> {
  @override
  UiScale build() => UiScale.normal;

  void setUiScale(UiScale value) => state = value;
}

final uiScaleProvider = NotifierProvider<UiScaleNotifier, UiScale>(
  UiScaleNotifier.new,
);

class HighContrastNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setHighContrast(bool value) => state = value;
}

final highContrastProvider = NotifierProvider<HighContrastNotifier, bool>(
  HighContrastNotifier.new,
);

class AppLanguagePrefNotifier extends Notifier<AppLanguagePreference> {
  @override
  AppLanguagePreference build() => AppLanguagePreference.system;

  void setLanguage(AppLanguagePreference value) => state = value;
}

final appLanguagePrefProvider =
    NotifierProvider<AppLanguagePrefNotifier, AppLanguagePreference>(
  AppLanguagePrefNotifier.new,
);
