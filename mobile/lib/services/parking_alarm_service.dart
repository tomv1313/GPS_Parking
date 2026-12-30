import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../core/street_links.dart';
import '../domain/parking_rules.dart';

enum BlinkayLaunchResult {
  app,
  web,
  store,
  failed,
}

class AlarmScheduleOutcome {
  const AlarmScheduleOutcome({
    required this.scheduled,
    required this.exact,
    required this.notificationPermissionGranted,
    this.triggerAtMs,
    this.eventAtMs,
    this.eventIsRuleChange = false,
  });

  final bool scheduled;
  final bool exact;
  final bool notificationPermissionGranted;
  final int? triggerAtMs;
  final int? eventAtMs;
  final bool eventIsRuleChange;
}

class ComputedAlarmTarget {
  const ComputedAlarmTarget({
    required this.eventAtMs,
    required this.triggerAtMs,
    required this.isRuleChange,
  });

  final int eventAtMs;
  final int triggerAtMs;
  final bool isRuleChange;
}

/// Computes the next actionable reminder timestamp for a [ParkingSession].
///
/// Priority:
/// 1. Upcoming rule/tariff change (`session.nextChangeMs`) if in the future.
/// 2. End of planned stay (`parkedAtMs + stayHours * 3600_000`) if in the future.
ComputedAlarmTarget? computeSessionAlarmTarget(
  ParkingSession session, {
  required int nowMs,
}) {
  if (!session.active || !session.reminderEnabled) return null;

  final stayEndMs = session.stayHours > 0
      ? session.parkedAtMs + (session.stayHours * 3600000).round()
      : 0;

  int? eventAtMs;
  var isRuleChange = false;

  if (session.nextChangeMs > nowMs) {
    eventAtMs = session.nextChangeMs;
    isRuleChange = true;
  } else if (stayEndMs > nowMs) {
    eventAtMs = stayEndMs;
    isRuleChange = false;
  }

  if (eventAtMs == null) return null;

  final leadMs = math.max(1, session.reminderLeadMin) * 60000;
  final rawTrigger = eventAtMs - leadMs;
  // If we're already inside the lead window, trigger soon (10s) if event still ahead
  final triggerAtMs = rawTrigger > nowMs + 5000
      ? rawTrigger
      : (eventAtMs > nowMs + 15000 ? nowMs + 10000 : eventAtMs);

  return ComputedAlarmTarget(
    eventAtMs: eventAtMs,
    triggerAtMs: triggerAtMs,
    isRuleChange: isRuleChange,
  );
}

/// Bridge to native Android AlarmManager, notifications, and external app/URL
/// intents (Blinkay, Google Maps, Street View, Mapillary, KartaView, Mapa BA).
class ParkingAlarmService {
  ParkingAlarmService({MethodChannel? methodChannel})
      : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName);

  static const String methodChannelName = 'ar.com.hqsolutions.estacionar/native';

  final MethodChannel _methodChannel;

  Future<bool> hasNotificationPermission() async {
    try {
      return await _methodChannel
              .invokeMethod<bool>('hasNotificationPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> requestNotificationPermission() async {
    try {
      return await _methodChannel
              .invokeMethod<bool>('requestNotificationPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> canScheduleExactAlarms() async {
    try {
      return await _methodChannel
              .invokeMethod<bool>('canScheduleExactAlarms') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openExactAlarmSettings() async {
    try {
      return await _methodChannel
              .invokeMethod<bool>('openExactAlarmSettings') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<AlarmScheduleOutcome> scheduleForSession(
    ParkingSession session, {
    required bool soundEnabled,
    required bool hapticEnabled,
    required int nowMs,
    bool showOngoing = true,
  }) async {
    final target = computeSessionAlarmTarget(session, nowMs: nowMs);
    final isMetered = session.rule == RuleCode.meteredSimple ||
        session.rule == RuleCode.meteredProgressive;

    final addr = formatCabaAddress(session.street, session.altura);
    final locationLabel = addr.isNotEmpty
        ? addr
        : (session.barrio.isNotEmpty ? formatCabaBarrio(session.barrio) : 'CABA');

    final String title;
    final String body;
    final int triggerAtMs;

    if (target != null) {
      triggerAtMs = target.triggerAtMs;
      final leadLabel = fmtDuration(
        math.max(1, ((target.eventAtMs - triggerAtMs) / 60000).round()),
      );
      if (target.isRuleChange) {
        title = isMetered
            ? '🔔 En $leadLabel arranca Blinkay'
            : '🔔 En $leadLabel pasa a PROHIBIDO';
        body =
            '$locationLabel · Cambio de regla a las ${fmtArtHM(target.eventAtMs)} ART${session.note.isNotEmpty ? ' · ${session.note}' : ''}.';
      } else {
        title = isMetered
            ? '🔔 Tu estadía Blinkay vence en $leadLabel'
            : '🔔 Tu estadía finaliza en $leadLabel';
        body =
            '$locationLabel · Fin estimado ${fmtArtHM(target.eventAtMs)} ART${session.note.isNotEmpty ? ' · ${session.note}' : ''}.';
      }
    } else {
      triggerAtMs = 0;
      title = 'Recordatorio de estacionamiento';
      body = locationLabel;
    }

    final ongoingTitle = '🚗 Auto estacionado · $locationLabel';
    final ongoingParts = <String>[
      'Desde ${fmtArtHM(session.parkedAtMs)}',
      if (target != null)
        target.isRuleChange
            ? 'Aviso ${fmtArtHM(target.triggerAtMs)} (cambio ${fmtArtHM(target.eventAtMs)})'
            : 'Aviso ${fmtArtHM(target.triggerAtMs)} (fin ${fmtArtHM(target.eventAtMs)})',
      if (session.note.isNotEmpty) session.note,
    ];

    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'scheduleParkingAlarm',
        <String, Object?>{
          'sessionId': session.id,
          'triggerAtMs': triggerAtMs,
          'title': title,
          'body': body,
          'ongoingTitle': ongoingTitle,
          'ongoingBody': ongoingParts.join(' · '),
          'soundEnabled': soundEnabled,
          'hapticEnabled': hapticEnabled,
          'isMetered': isMetered,
          'blinkayAddress': session.blinkayAddress,
          'showOngoing': showOngoing,
        },
      );
      if (raw == null) {
        return AlarmScheduleOutcome(
          scheduled: false,
          exact: false,
          notificationPermissionGranted: false,
          triggerAtMs: target?.triggerAtMs,
          eventAtMs: target?.eventAtMs,
          eventIsRuleChange: target?.isRuleChange ?? false,
        );
      }
      return AlarmScheduleOutcome(
        scheduled: raw['scheduled'] == true,
        exact: raw['exact'] == true,
        notificationPermissionGranted:
            raw['notificationPermissionGranted'] == true,
        triggerAtMs: target?.triggerAtMs,
        eventAtMs: target?.eventAtMs,
        eventIsRuleChange: target?.isRuleChange ?? false,
      );
    } on MissingPluginException {
      return AlarmScheduleOutcome(
        scheduled: false,
        exact: false,
        notificationPermissionGranted: false,
        triggerAtMs: target?.triggerAtMs,
        eventAtMs: target?.eventAtMs,
        eventIsRuleChange: target?.isRuleChange ?? false,
      );
    } on PlatformException {
      return AlarmScheduleOutcome(
        scheduled: false,
        exact: false,
        notificationPermissionGranted: false,
        triggerAtMs: target?.triggerAtMs,
        eventAtMs: target?.eventAtMs,
        eventIsRuleChange: target?.isRuleChange ?? false,
      );
    }
  }

  Future<void> cancelAlarm() async {
    try {
      await _methodChannel.invokeMethod<bool>('cancelParkingAlarm');
    } on MissingPluginException {
      // No-op in tests / non-Android hosts.
    } on PlatformException {
      // Ignore errors gracefully.
    }
  }

  Future<String?> consumeDismissedSessionId() async {
    try {
      return await _methodChannel
          .invokeMethod<String>('consumeDismissedSessionId');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<String?> consumePendingAuthCode() async {
    try {
      final raw = await _methodChannel
          .invokeMethod<String>('consumePendingAuthCode');
      final trimmed = raw?.trim();
      return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  void setNativeAuthCodeHandler(void Function(String code)? onAuthCode) {
    if (onAuthCode == null) {
      _methodChannel.setMethodCallHandler(null);
      return;
    }
    _methodChannel.setMethodCallHandler((call) async {
      if (call.method == 'onNativeAuthCode' && call.arguments is String) {
        final code = (call.arguments as String).trim();
        if (code.isNotEmpty) {
          onAuthCode(code);
        }
      }
      return null;
    });
  }

  Future<bool> openExternalUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    try {
      return await _methodChannel.invokeMethod<bool>(
            'openExternalUrl',
            <String, Object?>{'url': trimmed},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<BlinkayLaunchResult> openBlinkay({String? normalizedAddress}) async {
    final links = buildBlinkayLinks(normalizedAddress: normalizedAddress);
    try {
      final res = await _methodChannel.invokeMethod<String>(
        'openBlinkay',
        <String, Object?>{
          'packageName': links.androidPackage,
          'webUrl': links.webUrl,
          'playStoreUrl': links.playStoreUrl,
        },
      );
      return switch (res) {
        'app' => BlinkayLaunchResult.app,
        'web' => BlinkayLaunchResult.web,
        'store' => BlinkayLaunchResult.store,
        _ => BlinkayLaunchResult.failed,
      };
    } on MissingPluginException {
      return BlinkayLaunchResult.failed;
    } on PlatformException {
      return BlinkayLaunchResult.failed;
    }
  }
}
