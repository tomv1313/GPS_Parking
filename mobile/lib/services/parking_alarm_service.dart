import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../core/i18n/parking_strings.dart';
import '../core/street_links.dart';
import '../data/preferences_repository.dart';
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
    this.secondaryTriggerAtMs,
    this.eventAtMs,
    this.eventIsRuleChange = false,
  });

  final bool scheduled;
  final bool exact;
  final bool notificationPermissionGranted;
  final int? triggerAtMs;
  final int? secondaryTriggerAtMs;
  final int? eventAtMs;
  final bool eventIsRuleChange;
}

class ComputedAlarmTarget {
  const ComputedAlarmTarget({
    required this.eventAtMs,
    required this.triggerAtMs,
    required this.isRuleChange,
    this.isCustomTime = false,
    this.isNightBefore = false,
    this.isEscalatedSecondary = false,
    this.ruleChangeEarlierMs,
    this.secondaryTriggerAtMs,
  });

  final int eventAtMs;
  final int triggerAtMs;
  final bool isRuleChange;
  final bool isCustomTime;
  final bool isNightBefore;
  final bool isEscalatedSecondary;

  /// Populated when a rule change occurs earlier than [triggerAtMs] so UI can warn the user.
  final int? ruleChangeEarlierMs;

  /// Populated when escalated reminders are active and a closer secondary alert is planned.
  final int? secondaryTriggerAtMs;
}

/// Computes the next actionable reminder timestamp for a [ParkingSession].
///
/// Modes:
/// - [ParkingAlarmMode.customExactTime]: fires at the exact user-picked
///   `customAlarmAtMs` (if in the future), flagging [ruleChangeEarlierMs] if
///   the curb's rule changes beforehand.
/// - [ParkingAlarmMode.ruleChangeOnly]: fires before `nextChangeMs` when in
///   the future, falling back to `effectiveStayEndMs` when there is no rule change.
/// - [ParkingAlarmMode.auto] (default): picks the **earliest** future deadline
///   between `nextChangeMs` (upcoming rule/tariff change) and `effectiveStayEndMs`
///   (planned departure time / duration), so a 1h stay does not defer its alert
///   to a rule change tomorrow morning, while a stay crossing into a restriction
///   still alerts before the rule change.
///
/// When [nightBeforeAlertEnabled] is true and the deadline falls on a later ART
/// calendar day, an evening reminder at [nightBeforeAlertHour]:00 ART on the
/// night before the deadline is scheduled first if still in the future.
/// When [escalatedReminders] is true and the primary lead has already passed,
/// the secondary trigger at [secondaryLeadMin] before the deadline is armed.
ComputedAlarmTarget? computeSessionAlarmTarget(
  ParkingSession session, {
  required int nowMs,
  bool escalatedReminders = false,
  int secondaryLeadMin = 10,
  bool nightBeforeAlertEnabled = false,
  int nightBeforeAlertHour = 21,
}) {
  if (!session.active || !session.reminderEnabled) return null;

  final stayEndMs = session.effectiveStayEndMs;
  final hasRuleChange = session.nextChangeMs > nowMs;
  final hasStayEnd = stayEndMs > nowMs;

  if (session.alarmMode == ParkingAlarmMode.customExactTime) {
    final customMs = session.customAlarmAtMs ?? 0;
    if (customMs > nowMs) {
      final eventAtMs =
          hasStayEnd && stayEndMs >= customMs ? stayEndMs : customMs;
      final ruleEarlier =
          hasRuleChange && session.nextChangeMs <= customMs
              ? session.nextChangeMs
              : null;
      return ComputedAlarmTarget(
        eventAtMs: eventAtMs,
        triggerAtMs: customMs,
        isRuleChange: false,
        isCustomTime: true,
        ruleChangeEarlierMs: ruleEarlier,
      );
    }
  }

  int? eventAtMs;
  var isRuleChange = false;

  if (session.alarmMode == ParkingAlarmMode.ruleChangeOnly) {
    if (hasRuleChange) {
      eventAtMs = session.nextChangeMs;
      isRuleChange = true;
    } else if (hasStayEnd) {
      eventAtMs = stayEndMs;
      isRuleChange = false;
    }
  } else {
    // Auto: choose whichever upcoming deadline occurs first.
    if (hasRuleChange && hasStayEnd) {
      if (session.nextChangeMs <= stayEndMs) {
        eventAtMs = session.nextChangeMs;
        isRuleChange = true;
      } else {
        eventAtMs = stayEndMs;
        isRuleChange = false;
      }
    } else if (hasRuleChange) {
      eventAtMs = session.nextChangeMs;
      isRuleChange = true;
    } else if (hasStayEnd) {
      eventAtMs = stayEndMs;
      isRuleChange = false;
    }
  }

  if (eventAtMs == null) return null;

  final leadMs = math.max(1, session.reminderLeadMin) * 60000;
  final rawTrigger = eventAtMs - leadMs;

  final clampedSecLead = secondaryLeadMin.clamp(1, 120);
  final rawSecondary = escalatedReminders && clampedSecLead < session.reminderLeadMin
      ? eventAtMs - clampedSecLead * 60000
      : null;

  // Optional night-before reminder when the deadline falls on a later ART day.
  int? nightBeforeTriggerMs;
  if (nightBeforeAlertEnabled) {
    final nowArt = toArtParts(nowMs);
    final eventArt = toArtParts(eventAtMs);
    if (eventArt.isoDate != nowArt.isoDate && eventAtMs > nowMs) {
      final prevDayMs = eventAtMs - 86400000;
      final prevArt = toArtParts(prevDayMs);
      final clampedHour = nightBeforeAlertHour.clamp(18, 23);
      final candidate = artDateTimeToEpochMs(
        prevArt.isoDate,
        '${clampedHour.toString().padLeft(2, '0')}:00',
      );
      if (candidate > nowMs + 5000 && candidate < rawTrigger) {
        nightBeforeTriggerMs = candidate;
      }
    }
  }

  int triggerAtMs;
  var isNightBefore = false;
  var isEscalatedSecondary = false;
  int? secondaryTriggerAtMs;

  if (nightBeforeTriggerMs != null) {
    triggerAtMs = nightBeforeTriggerMs;
    isNightBefore = true;
    secondaryTriggerAtMs = rawTrigger > nowMs + 5000 ? rawTrigger : null;
  } else if (rawTrigger > nowMs + 5000) {
    triggerAtMs = rawTrigger;
    if (rawSecondary != null && rawSecondary > triggerAtMs) {
      secondaryTriggerAtMs = rawSecondary;
    }
  } else if (rawSecondary != null && rawSecondary > nowMs + 5000) {
    triggerAtMs = rawSecondary;
    isEscalatedSecondary = true;
  } else {
    // Already inside the lead window: trigger soon (10s) if event still ahead
    triggerAtMs = eventAtMs > nowMs + 15000 ? nowMs + 10000 : eventAtMs;
  }

  final ruleEarlier =
      !isRuleChange && hasRuleChange && session.nextChangeMs <= triggerAtMs
          ? session.nextChangeMs
          : null;

  return ComputedAlarmTarget(
    eventAtMs: eventAtMs,
    triggerAtMs: triggerAtMs,
    isRuleChange: isRuleChange,
    isNightBefore: isNightBefore,
    isEscalatedSecondary: isEscalatedSecondary,
    ruleChangeEarlierMs: ruleEarlier,
    secondaryTriggerAtMs: secondaryTriggerAtMs,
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

  Future<bool> hasBluetoothConnectPermission() async {
    try {
      return await _methodChannel
              .invokeMethod<bool>('hasBluetoothConnectPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> requestBluetoothConnectPermission() async {
    try {
      return await _methodChannel
              .invokeMethod<bool>('requestBluetoothConnectPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> syncBtCarDisconnectConfig({
    required bool enabled,
    String? deviceName,
    required AppLang lang,
  }) async {
    final notifTitle = switch (lang) {
      AppLang.en => 'Did you just park?',
      AppLang.pt => 'Estacionou agora?',
      AppLang.es => '¿Estacionaste recién?',
    };
    final notifBody = switch (lang) {
      AppLang.en =>
        'Car Bluetooth disconnected. Tap to save your parking spot and rules.',
      AppLang.pt =>
        'Bluetooth do carro desconectado. Toque para salvar onde estacionou.',
      AppLang.es =>
        'Se desconectó el Bluetooth del auto. Tocá para guardar tu ubicación.',
    };
    try {
      return await _methodChannel.invokeMethod<bool>(
            'syncBtCarDisconnectConfig',
            <String, Object?>{
              'enabled': enabled,
              'deviceName': (deviceName ?? '').trim(),
              'notifTitle': notifTitle,
              'notifBody': notifBody,
            },
          ) ??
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
    int clockSkewMs = 0,
    bool showOngoing = true,
    AppLang lang = AppLang.es,
    AlarmTone alarmTone = AlarmTone.defaultTone,
    String? alarmToneUri,
    double alarmVolume = 0.85,
    int fadeInSeconds = 5,
    VibrationPattern vibrationPattern = VibrationPattern.rapidPulses,
    bool vibrationOnly = false,
    bool pauseMusicOnAlarm = true,
    DuringCallBehavior duringCallBehavior = DuringCallBehavior.vibrateOnly,
    int snoozeMinutes = 10,
    bool nightQuietModeEnabled = false,
    int nightQuietStartHour = 23,
    int nightQuietEndHour = 7,
    bool ttsEnabled = false,
    double ttsSpeechRate = 1.0,
    String? ttsVoiceName,
    bool ttsAudioDucking = true,
    TtsAudioChannel ttsAudioChannel = TtsAudioChannel.navigation,
    bool escalatedReminders = false,
    int secondaryLeadMin = 10,
    bool nightBeforeAlertEnabled = false,
    int nightBeforeAlertHour = 21,
  }) async {
    final tr = ParkingStrings(lang);
    final target = computeSessionAlarmTarget(
      session,
      nowMs: nowMs,
      escalatedReminders: escalatedReminders,
      secondaryLeadMin: secondaryLeadMin,
      nightBeforeAlertEnabled: nightBeforeAlertEnabled,
      nightBeforeAlertHour: nightBeforeAlertHour,
    );
    final isMetered = session.rule == RuleCode.meteredSimple ||
        session.rule == RuleCode.meteredProgressive;

    final addr = formatCabaAddress(session.street, session.altura);
    final locationLabel = addr.isNotEmpty
        ? addr
        : (session.barrio.isNotEmpty ? formatCabaBarrio(session.barrio) : 'CABA');

    final noteSuffix = session.note.isNotEmpty ? ' · ${session.note}' : '';

    (String, String) buildDeadlineCopy(
      int atTriggerMs,
      int eventAtMs,
      bool isRuleChange,
    ) {
      final leadLabel = fmtDuration(
        math.max(1, ((eventAtMs - atTriggerMs) / 60000).round()),
      );
      final eventTime = fmtArtHM(eventAtMs);
      if (isRuleChange) {
        final t = isMetered
            ? switch (lang) {
                AppLang.es => '🔔 En $leadLabel arranca Blinkay',
                AppLang.en => '🔔 Blinkay starts in $leadLabel',
                AppLang.pt => '🔔 Blinkay começa em $leadLabel',
              }
            : switch (lang) {
                AppLang.es => '🔔 En $leadLabel pasa a PROHIBIDO',
                AppLang.en => '🔔 Changes to NO PARKING in $leadLabel',
                AppLang.pt => '🔔 Passa a PROIBIDO em $leadLabel',
              };
        final b = switch (lang) {
          AppLang.es =>
            '$locationLabel · Cambio de regla a las $eventTime ART$noteSuffix.',
          AppLang.en =>
            '$locationLabel · Rule changes at $eventTime ART$noteSuffix.',
          AppLang.pt =>
            '$locationLabel · Regra muda às $eventTime ART$noteSuffix.',
        };
        return (t, b);
      }
      final t = isMetered
          ? switch (lang) {
              AppLang.es => '🔔 Tu estadía Blinkay vence en $leadLabel',
              AppLang.en => '🔔 Your Blinkay stay ends in $leadLabel',
              AppLang.pt => '🔔 Seu período Blinkay vence em $leadLabel',
            }
          : switch (lang) {
              AppLang.es => '🔔 Tu estadía finaliza en $leadLabel',
              AppLang.en => '🔔 Your stay ends in $leadLabel',
              AppLang.pt => '🔔 Sua permanência termina em $leadLabel',
            };
      final b = switch (lang) {
        AppLang.es =>
          '$locationLabel · Fin estimado $eventTime ART$noteSuffix.',
        AppLang.en =>
          '$locationLabel · Estimated end $eventTime ART$noteSuffix.',
        AppLang.pt =>
          '$locationLabel · Fim estimado $eventTime ART$noteSuffix.',
      };
      return (t, b);
    }

    final String title;
    final String body;
    final int triggerAtMs;
    final int secondaryTriggerAtMs;
    var secondaryTitle = '';
    var secondaryBody = '';

    if (target != null) {
      triggerAtMs = target.triggerAtMs;
      secondaryTriggerAtMs = target.secondaryTriggerAtMs ?? 0;
      final eventTime = fmtArtHM(target.eventAtMs);
      if (target.isCustomTime) {
        final triggerTime = fmtArtHM(triggerAtMs);
        title = switch (lang) {
          AppLang.es => '🔔 Alarma de estacionamiento ($triggerTime)',
          AppLang.en => '🔔 Parking alarm ($triggerTime)',
          AppLang.pt => '🔔 Alarme de estacionamento ($triggerTime)',
        };
        body = target.eventAtMs > triggerAtMs
            ? switch (lang) {
                AppLang.es =>
                  '$locationLabel · Salida prevista $eventTime ART$noteSuffix.',
                AppLang.en =>
                  '$locationLabel · Planned departure $eventTime ART$noteSuffix.',
                AppLang.pt =>
                  '$locationLabel · Saída prevista $eventTime ART$noteSuffix.',
              }
            : '$locationLabel$noteSuffix.';
      } else if (target.isNightBefore) {
        title = switch (lang) {
          AppLang.es => '🌙 Recordatorio nocturno · mañana $eventTime',
          AppLang.en => '🌙 Night-before reminder · tomorrow $eventTime',
          AppLang.pt => '🌙 Lembrete noturno · amanhã $eventTime',
        };
        final reason = target.isRuleChange
            ? (isMetered
                ? switch (lang) {
                    AppLang.es => 'arranca Blinkay',
                    AppLang.en => 'Blinkay starts',
                    AppLang.pt => 'Blinkay começa',
                  }
                : switch (lang) {
                    AppLang.es => 'pasa a PROHIBIDO',
                    AppLang.en => 'changes to NO PARKING',
                    AppLang.pt => 'passa a PROIBIDO',
                  })
            : switch (lang) {
                AppLang.es => 'finaliza tu estadía',
                AppLang.en => 'your stay ends',
                AppLang.pt => 'sua permanência termina',
              };
        body = switch (lang) {
          AppLang.es =>
            '$locationLabel · Mañana a las $eventTime ART ($reason)$noteSuffix.',
          AppLang.en =>
            '$locationLabel · Tomorrow at $eventTime ART ($reason)$noteSuffix.',
          AppLang.pt =>
            '$locationLabel · Amanhã às $eventTime ART ($reason)$noteSuffix.',
        };
        if (secondaryTriggerAtMs > 0) {
          final (secT, secB) = buildDeadlineCopy(
            secondaryTriggerAtMs,
            target.eventAtMs,
            target.isRuleChange,
          );
          secondaryTitle = secT;
          secondaryBody = secB;
        }
      } else {
        final (priT, priB) = buildDeadlineCopy(
          triggerAtMs,
          target.eventAtMs,
          target.isRuleChange,
        );
        title = priT;
        body = priB;
        if (secondaryTriggerAtMs > 0) {
          final (secT, secB) = buildDeadlineCopy(
            secondaryTriggerAtMs,
            target.eventAtMs,
            target.isRuleChange,
          );
          secondaryTitle = secT;
          secondaryBody = secB;
        }
      }
    } else {
      triggerAtMs = 0;
      secondaryTriggerAtMs = 0;
      title = switch (lang) {
        AppLang.es => 'Recordatorio de estacionamiento',
        AppLang.en => 'Parking reminder',
        AppLang.pt => 'Lembrete de estacionamento',
      };
      body = locationLabel;
    }

    final ongoingTitle = switch (lang) {
      AppLang.es => '🚗 Auto estacionado · $locationLabel',
      AppLang.en => '🚗 Parked car · $locationLabel',
      AppLang.pt => '🚗 Carro estacionado · $locationLabel',
    };
    final ongoingParts = <String>[
      switch (lang) {
        AppLang.es => 'Desde ${fmtArtHM(session.parkedAtMs)}',
        AppLang.en => 'Since ${fmtArtHM(session.parkedAtMs)}',
        AppLang.pt => 'Desde ${fmtArtHM(session.parkedAtMs)}',
      },
      if (target != null)
        target.isCustomTime
            ? switch (lang) {
                AppLang.es => 'Alarma fija ${fmtArtHM(target.triggerAtMs)}',
                AppLang.en => 'Fixed alarm ${fmtArtHM(target.triggerAtMs)}',
                AppLang.pt => 'Alarme fixo ${fmtArtHM(target.triggerAtMs)}',
              }
            : target.isRuleChange
                ? switch (lang) {
                    AppLang.es =>
                      'Aviso ${fmtArtHM(target.triggerAtMs)} (cambio ${fmtArtHM(target.eventAtMs)})',
                    AppLang.en =>
                      'Alert ${fmtArtHM(target.triggerAtMs)} (change ${fmtArtHM(target.eventAtMs)})',
                    AppLang.pt =>
                      'Aviso ${fmtArtHM(target.triggerAtMs)} (mudança ${fmtArtHM(target.eventAtMs)})',
                  }
                : switch (lang) {
                    AppLang.es =>
                      'Aviso ${fmtArtHM(target.triggerAtMs)} (fin ${fmtArtHM(target.eventAtMs)})',
                    AppLang.en =>
                      'Alert ${fmtArtHM(target.triggerAtMs)} (end ${fmtArtHM(target.eventAtMs)})',
                    AppLang.pt =>
                      'Aviso ${fmtArtHM(target.triggerAtMs)} (fim ${fmtArtHM(target.eventAtMs)})',
                  },
      if (session.note.isNotEmpty) session.note,
    ];

    final ttsText = '$title. $body'.replaceAll('🔔', '').replaceAll('🌙', '').trim();
    final secondaryTtsText = secondaryTitle.isNotEmpty
        ? '$secondaryTitle. $secondaryBody'.replaceAll('🔔', '').trim()
        : '';
    final markLeftLabel = tr.s('iLeftBtn');
    final openMapLabel = switch (lang) {
      AppLang.es => 'Abrir mapa',
      AppLang.en => 'Open map',
      AppLang.pt => 'Abrir mapa',
    };
    final openBlinkayLabel = tr.s('openBlinkay');
    final snoozeActionLabel = tr.s('snoozeActionLabel', {'mins': snoozeMinutes});

    final deviceTriggerAtMs =
        triggerAtMs > 0 ? math.max(1, triggerAtMs - clockSkewMs) : 0;
    final deviceSecondaryTriggerAtMs = secondaryTriggerAtMs > 0
        ? math.max(1, secondaryTriggerAtMs - clockSkewMs)
        : 0;

    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'scheduleParkingAlarm',
        <String, Object?>{
          'sessionId': session.id,
          'triggerAtMs': deviceTriggerAtMs,
          'title': title,
          'body': body,
          'secondaryTriggerAtMs': deviceSecondaryTriggerAtMs,
          'secondaryTitle': secondaryTitle,
          'secondaryBody': secondaryBody,
          'secondaryTtsText': secondaryTtsText,
          'ongoingTitle': ongoingTitle,
          'ongoingBody': ongoingParts.join(' · '),
          'soundEnabled': soundEnabled,
          'hapticEnabled': hapticEnabled,
          'alarmTone': alarmTone.value,
          'alarmToneUri': alarmToneUri,
          'alarmVolume': alarmVolume,
          'fadeInSeconds': fadeInSeconds,
          'vibrationPattern': vibrationPattern.value,
          'vibrationOnly': vibrationOnly,
          'pauseMusicOnAlarm': pauseMusicOnAlarm,
          'duringCallBehavior': duringCallBehavior.value,
          'snoozeMinutes': snoozeMinutes,
          'snoozeActionLabel': snoozeActionLabel,
          'nightQuietModeEnabled': nightQuietModeEnabled,
          'nightQuietStartHour': nightQuietStartHour,
          'nightQuietEndHour': nightQuietEndHour,
          'ttsEnabled': ttsEnabled,
          'ttsText': ttsText,
          'ttsLocale': lang.bcp47,
          'ttsSpeechRate': ttsSpeechRate,
          'ttsVoiceName': ttsVoiceName,
          'ttsAudioDucking': ttsAudioDucking,
          'ttsAudioChannel': ttsAudioChannel.key,
          'markLeftLabel': markLeftLabel,
          'openMapLabel': openMapLabel,
          'openBlinkayLabel': openBlinkayLabel,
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
          secondaryTriggerAtMs: target?.secondaryTriggerAtMs,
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
        secondaryTriggerAtMs: target?.secondaryTriggerAtMs,
        eventAtMs: target?.eventAtMs,
        eventIsRuleChange: target?.isRuleChange ?? false,
      );
    } on MissingPluginException {
      return AlarmScheduleOutcome(
        scheduled: false,
        exact: false,
        notificationPermissionGranted: false,
        triggerAtMs: target?.triggerAtMs,
        secondaryTriggerAtMs: target?.secondaryTriggerAtMs,
        eventAtMs: target?.eventAtMs,
        eventIsRuleChange: target?.isRuleChange ?? false,
      );
    } on PlatformException {
      return AlarmScheduleOutcome(
        scheduled: false,
        exact: false,
        notificationPermissionGranted: false,
        triggerAtMs: target?.triggerAtMs,
        secondaryTriggerAtMs: target?.secondaryTriggerAtMs,
        eventAtMs: target?.eventAtMs,
        eventIsRuleChange: target?.isRuleChange ?? false,
      );
    }
  }

  Future<bool> testAlarm({
    required AppLang lang,
    required bool soundEnabled,
    required bool hapticEnabled,
    required AlarmTone alarmTone,
    String? alarmToneUri,
    double alarmVolume = 0.85,
    int fadeInSeconds = 5,
    required VibrationPattern vibrationPattern,
    required bool vibrationOnly,
    bool pauseMusicOnAlarm = true,
    DuringCallBehavior duringCallBehavior = DuringCallBehavior.vibrateOnly,
    required bool ttsEnabled,
    double ttsSpeechRate = 1.0,
    String? ttsVoiceName,
    bool ttsAudioDucking = true,
    TtsAudioChannel ttsAudioChannel = TtsAudioChannel.navigation,
  }) async {
    final tr = ParkingStrings(lang);
    try {
      return await _methodChannel.invokeMethod<bool>(
            'testParkingAlarm',
            <String, Object?>{
              'title': tr.s('testAlarmNotifTitle'),
              'body': tr.s('testAlarmNotifBody'),
              'soundEnabled': soundEnabled,
              'hapticEnabled': hapticEnabled,
              'alarmTone': alarmTone.value,
              'alarmToneUri': alarmToneUri,
              'alarmVolume': alarmVolume,
              'fadeInSeconds': fadeInSeconds,
              'vibrationPattern': vibrationPattern.value,
              'vibrationOnly': vibrationOnly,
              'pauseMusicOnAlarm': pauseMusicOnAlarm,
              'duringCallBehavior': duringCallBehavior.value,
              'ttsEnabled': ttsEnabled,
              'ttsText': tr.s('testAlarmVoiceText'),
              'ttsLocale': lang.bcp47,
              'ttsSpeechRate': ttsSpeechRate,
              'ttsVoiceName': ttsVoiceName,
              'ttsAudioDucking': ttsAudioDucking,
              'ttsAudioChannel': ttsAudioChannel.key,
            },
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> stopTestAlarm() async {
    try {
      return await _methodChannel.invokeMethod<bool>('stopTestParkingAlarm') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<({String uri, String title})?> pickSystemRingtone({
    String? currentUri,
    String? title,
  }) async {
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'pickSystemRingtone',
        <String, Object?>{
          'currentUri': currentUri,
          'title': title,
        },
      );
      if (raw == null) return null;
      final uri = (raw['uri'] ?? '').toString().trim();
      final label = (raw['title'] ?? '').toString().trim();
      if (uri.isEmpty) return null;
      return (uri: uri, title: label.isEmpty ? uri : label);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<({String uri, String title})?> pickLocalAudioFile() async {
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'pickLocalAudioFile',
      );
      if (raw == null) return null;
      final uri = (raw['uri'] ?? '').toString().trim();
      final label = (raw['title'] ?? '').toString().trim();
      if (uri.isEmpty) return null;
      return (uri: uri, title: label.isEmpty ? uri : label);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<List<String>> listTtsVoices() async {
    try {
      final raw = await _methodChannel.invokeMethod<List<Object?>>(
        'listTtsVoices',
      );
      if (raw == null) return const [];
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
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

  Future<bool> setKeepScreenOn(bool enabled) async {
    try {
      return await _methodChannel.invokeMethod<bool>(
            'setKeepScreenOn',
            enabled,
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> isDeviceCharging() async {
    try {
      return await _methodChannel.invokeMethod<bool>('isDeviceCharging') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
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

  Future<bool> dialPhoneNumber(String number) async {
    final trimmed = number.trim();
    if (trimmed.isEmpty) return false;
    try {
      return await _methodChannel.invokeMethod<bool>(
            'dialPhoneNumber',
            <String, Object?>{'number': trimmed},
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
