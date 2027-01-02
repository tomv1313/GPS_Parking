import 'dart:convert';
import 'dart:math' as math;

import 'package:baquia_core/baquia_core.dart'
    show BaquiaClockSnapshot, BaquiaClockSource;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' as http_parser;

/// Official Buenos Aires (America/Argentina/Buenos_Aires, UTC-3) clock
/// anchored to a monotonic timer.
///
/// Sync priority:
///   1. `/api/time` JSON + HTTP `Date` header (online, sub-second accuracy)
///   2. GPS fix timestamp (offline fallback when Geolocation delivers a fresh fix)
///   3. Device clock projected to America/Argentina/Buenos_Aires (last resort, flagged as unsynced)
enum ClockSource {
  server,
  gps,
  device,
}

class ClockStatus {
  const ClockStatus({
    required this.source,
    required this.syncedAtMonotonicMs,
    required this.syncedEpochMs,
    required this.skewMs,
    required this.hasSignificantSkew,
  });

  final ClockSource source;
  final int syncedAtMonotonicMs;
  final int syncedEpochMs;

  /// `officialNowMs - deviceNowMs` at sync time.
  final int skewMs;

  /// `true` when `|skewMs| > 90_000` (90 seconds).
  final bool hasSignificantSkew;
}

class OfficialClockService {
  static const String defaultApiBaseUrl =
      'https://gps-parking-lhoazz2k7q-ue.a.run.app';

  OfficialClockService({
    String? apiBaseUrl,
    http.Client? httpClient,
    int Function()? monotonicNowMs,
    int Function()? wallClockNowMs,
    this.requestTimeout = const Duration(seconds: 6),
  })  : apiBaseUrl = (apiBaseUrl ??
                const String.fromEnvironment(
                  'PARKING_API_BASE_URL',
                  defaultValue: defaultApiBaseUrl,
                ))
            .trim(),
        _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _wallClockNowMs =
            wallClockNowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    if (monotonicNowMs != null) {
      _monotonicNowMs = monotonicNowMs;
    } else {
      final sw = Stopwatch()..start();
      _monotonicNowMs = () => sw.elapsedMilliseconds;
    }
    final initMono = _monotonicNowMs();
    final initWall = _wallClockNowMs();
    _anchorMonotonicMs = initMono;
    _anchorWallMs = initWall;
    _anchorEpochMs = initWall;
    _status = ClockStatus(
      source: ClockSource.device,
      syncedAtMonotonicMs: initMono,
      syncedEpochMs: initWall,
      skewMs: 0,
      hasSignificantSkew: false,
    );
  }

  static const int skewThresholdMs = 90000;
  static const int gpsResyncMinIntervalMs = 5 * 60000;
  static const int gpsSkewChangeThresholdMs = 15000;
  static const int minValidEpochMs = 1700000000000;
  static const int sleepDriftToleranceMs = 2000;

  final String apiBaseUrl;
  final http.Client _httpClient;
  final bool _ownsClient;
  late final int Function() _monotonicNowMs;
  final int Function() _wallClockNowMs;
  final Duration requestTimeout;

  late int _anchorMonotonicMs;
  late int _anchorWallMs;
  late int _anchorEpochMs;
  late ClockStatus _status;

  ClockStatus get status => _status;

  int getOfficialNowMs() {
    final nowWall = _wallClockNowMs();
    if (_status.source == ClockSource.device) {
      return nowWall;
    }
    final nowMono = _monotonicNowMs();
    final monoElapsed = math.max(0, nowMono - _anchorMonotonicMs);
    final wallElapsed = math.max(0, nowWall - _anchorWallMs);
    // On Android/iOS, Dart's Stopwatch (CLOCK_MONOTONIC) pauses during deep
    // sleep / screen lock while RTC wall time keeps advancing. When wall time
    // outpaces monotonic time, advance using wallElapsed (preserving skewMs)
    // and re-anchor so the displayed clock never freezes after waking up.
    if (wallElapsed > monoElapsed + sleepDriftToleranceMs) {
      final recoveredEpoch = _anchorEpochMs + wallElapsed;
      _anchorMonotonicMs = nowMono;
      _anchorWallMs = nowWall;
      _anchorEpochMs = recoveredEpoch;
      return recoveredEpoch;
    }
    return _anchorEpochMs + monoElapsed;
  }

  ClockStatus applyExternalSync(int epochMs, ClockSource source) {
    if (epochMs < minValidEpochMs) {
      return _status;
    }
    final nowMono = _monotonicNowMs();
    final nowWall = _wallClockNowMs();
    final skewMs = epochMs - nowWall;
    final hasSignificantSkew = skewMs.abs() > skewThresholdMs;

    _anchorMonotonicMs = nowMono;
    _anchorWallMs = nowWall;
    _anchorEpochMs = epochMs;

    // Keep internal anchor fresh, and preserve object identity if user-visible
    // fields didn't meaningfully change so UI listeners avoid redundant rebuilds.
    final sameVisible = _status.source == source &&
        _status.hasSignificantSkew == hasSignificantSkew &&
        (_status.skewMs - skewMs).abs() < 5000;

    if (sameVisible) {
      return _status;
    }

    _status = ClockStatus(
      source: source,
      syncedAtMonotonicMs: nowMono,
      syncedEpochMs: epochMs,
      skewMs: skewMs,
      hasSignificantSkew: hasSignificantSkew,
    );
    return _status;
  }

  Uri? _buildTimeUri() {
    if (apiBaseUrl.isEmpty) return null;
    final cleanBase = apiBaseUrl.endsWith('/')
        ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
        : apiBaseUrl;
    return Uri.tryParse('$cleanBase/api/time');
  }

  Future<ClockStatus> syncOfficialClock() async {
    final uri = _buildTimeUri();
    if (uri == null) return _status;

    final tReq = _monotonicNowMs();
    final tSendWall = _wallClockNowMs();
    try {
      final res = await _httpClient
          .get(uri, headers: const {'Cache-Control': 'no-store'})
          .timeout(requestTimeout);
      final elapsed = math.max(0, _monotonicNowMs() - tReq);
      final tRecvWall = tSendWall + elapsed;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        try {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic>) {
            final serverTimeMs = decoded['serverTimeMs'];
            if (serverTimeMs is num && serverTimeMs.isFinite) {
              final snap = BaquiaClockSnapshot.fromServerSample(
                clientSendMs: tSendWall,
                clientRecvMs: tRecvWall,
                serverNowMs: serverTimeMs.round(),
              );
              return applyExternalSync(
                tRecvWall + snap.offsetMs,
                ClockSource.server,
              );
            }
          }
        } catch (_) {
          // Fall through to HTTP Date header check.
        }
        final dateHdr = res.headers['date'];
        if (dateHdr != null && dateHdr.isNotEmpty) {
          try {
            final parsed = http_parser.parseHttpDate(dateHdr);
            final snap = BaquiaClockSnapshot.fromServerSample(
              clientSendMs: tSendWall,
              clientRecvMs: tRecvWall,
              serverNowMs: parsed.millisecondsSinceEpoch,
            );
            return applyExternalSync(
              tRecvWall + snap.offsetMs,
              ClockSource.server,
            );
          } catch (_) {
            // Ignore malformed Date header.
          }
        }
      }
    } catch (_) {
      // Offline or timeout: keep existing server/GPS sync or fall back cleanly.
    }
    return _status;
  }

  Future<ClockStatus> syncOfficialClockIfStale({
    int minIntervalMs = 30 * 60000,
  }) async {
    if (_status.source == ClockSource.server &&
        _monotonicNowMs() - _anchorMonotonicMs < minIntervalMs) {
      return _status;
    }
    return syncOfficialClock();
  }

  ClockStatus syncFromGpsTimestamp(int gpsEpochMs) {
    // Only adopt GPS timestamp if we haven't synced with server yet.
    if (_status.source == ClockSource.server) {
      return _status;
    }
    final nowWall = _wallClockNowMs();
    final merged = const BaquiaClockSnapshot.device().mergeGpsTimestamp(
      gpsEpochMs: gpsEpochMs,
      localEpochMs: nowWall,
    );
    if (merged.source != BaquiaClockSource.gps || gpsEpochMs < minValidEpochMs) {
      return _status;
    }
    if (_status.source == ClockSource.gps &&
        _monotonicNowMs() - _anchorMonotonicMs < gpsResyncMinIntervalMs &&
        (merged.offsetMs - _status.skewMs).abs() < gpsSkewChangeThresholdMs) {
      return _status;
    }
    return applyExternalSync(gpsEpochMs, ClockSource.gps);
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }
}
