import 'dart:async';

import 'package:flutter/services.dart';

import 'official_clock_service.dart';

class GpsFix {
  const GpsFix({
    required this.lat,
    required this.lng,
    required this.accuracyMeters,
    required this.timestampMs,
    this.provider = 'unknown',
  });

  final double lat;
  final double lng;
  final double accuracyMeters;
  final int timestampMs;
  final String provider;

  static GpsFix? tryFromMap(Object? raw) {
    if (raw is! Map) return null;
    final lat = (raw['lat'] as num?)?.toDouble();
    final lng = (raw['lng'] as num?)?.toDouble();
    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
      return null;
    }
    return GpsFix(
      lat: lat,
      lng: lng,
      accuracyMeters: (raw['accuracyMeters'] as num?)?.toDouble() ?? 0,
      timestampMs: (raw['timestampMs'] as num?)?.toInt() ?? 0,
      provider: (raw['provider'] ?? 'unknown').toString(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GpsFix &&
      other.lat == lat &&
      other.lng == lng &&
      other.accuracyMeters == accuracyMeters &&
      other.timestampMs == timestampMs &&
      other.provider == provider;

  @override
  int get hashCode =>
      Object.hash(lat, lng, accuracyMeters, timestampMs, provider);
}

enum LocationRequestStatus {
  success,
  permissionDenied,
  locationDisabled,
  unavailable,
}

class LocationResult {
  const LocationResult({
    required this.status,
    this.fix,
    this.message,
  });

  final LocationRequestStatus status;
  final GpsFix? fix;
  final String? message;
}

/// Foreground-only GPS location service backed by [ParkingNativeBridge] on Android.
/// Feeds [OfficialClockService.syncFromGpsTimestamp] whenever a fresh GPS fix arrives.
class LocationService {
  LocationService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    this.clockService,
  })  : _methodChannel =
            methodChannel ?? const MethodChannel(methodChannelName),
        _eventChannel =
            eventChannel ?? const EventChannel(locationStreamChannelName);

  static const String methodChannelName = 'ar.com.hqsolutions.estacionar/native';
  static const String locationStreamChannelName =
      'ar.com.hqsolutions.estacionar/location_stream';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final OfficialClockService? clockService;

  Future<bool> hasPermission() async {
    try {
      final res =
          await _methodChannel.invokeMethod<bool>('hasLocationPermission');
      return res ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    try {
      final res =
          await _methodChannel.invokeMethod<bool>('requestLocationPermission');
      return res ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> isLocationEnabled() async {
    try {
      final res = await _methodChannel.invokeMethod<bool>('isLocationEnabled');
      return res ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> requestEnableLocation() async {
    try {
      final res =
          await _methodChannel.invokeMethod<bool>('requestEnableLocation');
      return res ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<LocationResult> getCurrentLocation({
    bool requestPermissionIfNeeded = true,
    bool promptEnableIfDisabled = true,
  }) async {
    var permitted = await hasPermission();
    if (!permitted && requestPermissionIfNeeded) {
      permitted = await requestPermission();
    }
    if (!permitted) {
      return const LocationResult(
        status: LocationRequestStatus.permissionDenied,
        message: 'Se necesita permiso de ubicación para centrar el mapa.',
      );
    }

    var enabled = await isLocationEnabled();
    if (!enabled && promptEnableIfDisabled) {
      enabled = await requestEnableLocation();
    }
    if (!enabled) {
      return const LocationResult(
        status: LocationRequestStatus.locationDisabled,
        message: 'Activá la ubicación/GPS para centrar el mapa.',
      );
    }

    try {
      final raw = await _methodChannel
          .invokeMethod<Map<Object?, Object?>>('getCurrentLocation');
      final fix = GpsFix.tryFromMap(raw);
      if (fix == null) {
        return const LocationResult(
          status: LocationRequestStatus.unavailable,
          message: 'No se pudo obtener una señal GPS todavía.',
        );
      }
      _feedClock(fix);
      return LocationResult(
        status: LocationRequestStatus.success,
        fix: fix,
      );
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        return LocationResult(
          status: LocationRequestStatus.permissionDenied,
          message: e.message ?? 'Permiso de ubicación denegado.',
        );
      }
      if (e.code == 'LOCATION_DISABLED') {
        return LocationResult(
          status: LocationRequestStatus.locationDisabled,
          message: e.message ?? 'Activá la ubicación/GPS para centrar el mapa.',
        );
      }
      return LocationResult(
        status: LocationRequestStatus.unavailable,
        message: e.message ?? 'Error al leer ubicación.',
      );
    } on MissingPluginException {
      return const LocationResult(
        status: LocationRequestStatus.unavailable,
        message: 'GPS nativo disponible solo en Android.',
      );
    }
  }

  Stream<GpsFix> watchLocation() {
    return _eventChannel
        .receiveBroadcastStream()
        .map(GpsFix.tryFromMap)
        .where((fix) => fix != null)
        .cast<GpsFix>()
        .map((fix) {
      _feedClock(fix);
      return fix;
    });
  }

  void _feedClock(GpsFix fix) {
    if (fix.timestampMs > 0) {
      clockService?.syncFromGpsTimestamp(fix.timestampMs);
    }
  }
}
