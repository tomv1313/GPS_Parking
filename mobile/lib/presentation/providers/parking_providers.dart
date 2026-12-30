import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/offline_data_loader.dart';
import '../../services/geocode_service.dart';
import '../../services/local_pmtiles_provider.dart';
import '../../services/location_service.dart';
import '../../services/official_clock_service.dart';
import '../../services/parking_alarm_service.dart';
import '../../services/parking_cloud_service.dart';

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
